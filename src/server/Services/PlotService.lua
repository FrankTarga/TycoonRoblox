--!strict
--[[
	PlotService
	Gives each player a personal plot and builds their private structures in it.

	World layout (built in Studio):
	  Workspace.Plots.<PlotN>  Model with attribute PlotID, containing:
	    PlotFloor               floor the structures stand on
	    DNAExtractorAnchor      where the DNA Extractor goes
	    IncubatorAnchor         where the Incubator goes
	    CleaningStationAnchor   where the Cleaning Station goes
	    CagesAnchor             centre of the row of cages
	    SpawnPad                where the owner spawns
	    SignBoard.OwnerSign     BillboardGui (OwnerNameLabel, StatusLabel, AvatarFrame)

	Structure templates come from ServerStorage.PlotTemplates (one model per structure).
	If a template is missing, the old shared model in Workspace (Machines, Cages,
	CleaningStations) is moved there, and failing that a placeholder part is built.

	Only the plot's owner can use its structures. Excavation zones (and the tool shop)
	are public and live outside the plots.

	Plot ownership is exposed as the OwnerUserId attribute on the plot Model (0 = free),
	which also lets clients hide prompts on other players' plots.
]]

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local PlotService = {}

local PLOTS_FOLDER_NAME = "Plots"
local TEMPLATES_FOLDER_NAME = "PlotTemplates"
local STRUCTURES_FOLDER_NAME = "Structures"
local OWNER_ATTRIBUTE = "OwnerUserId"
local CAGE_GAP = 2 -- studs between cages in the row

export type StructureKind = "DNAExtractor" | "Incubator" | "CleaningStation" | "Cage"

type StructureSpec = {
	Kind: StructureKind,
	Tag: string,
	TemplateName: string,
	Anchor: string,
	Legacy: { string }, -- path under Workspace of the old shared model
	Placeholder: { Size: Vector3, Color: Color3, Material: Enum.Material, Attributes: { [string]: any } },
}

local STRUCTURES: { StructureSpec } = {
	{
		Kind = "DNAExtractor",
		Tag = "DNAExtractor",
		TemplateName = "DNAExtractorMachine",
		Anchor = "DNAExtractorAnchor",
		Legacy = { "Machines", "DNAExtractorMachine" },
		Placeholder = { Size = Vector3.new(5, 4, 4), Color = Color3.fromRGB(0, 120, 180), Material = Enum.Material.Metal,
			Attributes = { MachineID = "DNA_EXTRACTOR" } },
	},
	{
		Kind = "Incubator",
		Tag = "Incubator",
		TemplateName = "IncubatorMachine",
		Anchor = "IncubatorAnchor",
		Legacy = { "Machines", "IncubatorMachine" },
		Placeholder = { Size = Vector3.new(6, 5, 5), Color = Color3.fromRGB(0, 180, 120), Material = Enum.Material.Glass,
			Attributes = { MachineID = "INCUBATOR" } },
	},
	{
		Kind = "CleaningStation",
		Tag = "CleaningStation",
		TemplateName = "BeginnerCleaningStation",
		Anchor = "CleaningStationAnchor",
		Legacy = { "CleaningStations", "BeginnerCleaningStation" },
		Placeholder = { Size = Vector3.new(5, 2, 4), Color = Color3.fromRGB(130, 95, 60), Material = Enum.Material.WoodPlanks,
			Attributes = {} },
	},
	{
		Kind = "Cage",
		Tag = "DinosaurCage",
		TemplateName = "StarterCage",
		Anchor = "CagesAnchor",
		Legacy = { "Cages", "StarterCage" },
		Placeholder = { Size = Vector3.new(14, 6, 14), Color = Color3.fromRGB(110, 110, 110), Material = Enum.Material.Metal,
			Attributes = { CageID = "CAGE_1" } },
	},
}

local specsByKind: { [string]: StructureSpec } = {}
for _, spec in STRUCTURES do
	specsByKind[spec.Kind] = spec
end

local templates: { [string]: Instance } = {}   -- Kind → template
local dualExtractorTemplate: Instance? = nil      -- DNA Extractor with 2 tanks
local plotsByOwner: { [number]: Model } = {}    -- UserId → plot
local spawnConnections: { [number]: RBXScriptConnection } = {}

local DataService = nil -- set in init

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function getPlotsFolder(): Instance?
	return workspace:FindFirstChild(PLOTS_FOLDER_NAME)
end

local function getPlots(): { Model }
	local result = {}
	local folder = getPlotsFolder()
	if not folder then return result end
	for _, child in folder:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("PlotID") ~= nil then
			table.insert(result, child)
		end
	end
	table.sort(result, function(a, b) return a.Name < b.Name end)
	return result
end

local function getFloorTop(plot: Model): number
	local floor = plot:FindFirstChild("PlotFloor") :: BasePart?
	if floor then
		return floor.Position.Y + floor.Size.Y / 2
	end
	local cf, size = plot:GetBoundingBox()
	return cf.Y - size.Y / 2
end

local function getBounds(inst: Instance): (CFrame, Vector3)
	if inst:IsA("Model") then
		return inst:GetBoundingBox()
	end
	local part = inst :: BasePart
	return part.CFrame, part.Size
end

--- Only the yaw of an anchor (plots are rotated around Y only).
local function getYaw(anchor: BasePart): CFrame
	local look = anchor.CFrame.LookVector
	return CFrame.Angles(0, math.atan2(-look.X, -look.Z), 0)
end

--- Moves a structure so it stands on the floor, centred on the anchor (shifted `sideOffset`
-- studs along the anchor's right side), turned with the anchor. Templates are built facing
-- an unrotated anchor, so a rotated plot gets its structures rotated the same way.
local function placeOnFloor(structure: PVInstance, template: PVInstance, anchor: BasePart, sideOffset: number, floorTop: number)
	local yaw = getYaw(anchor)
	local templatePivot = template:GetPivot()
	structure:PivotTo(CFrame.new(templatePivot.Position) * yaw * templatePivot.Rotation)

	local pivot = structure:GetPivot()
	local bboxCf, size = getBounds(structure)
	local pivotAboveBottom = pivot.Y - (bboxCf.Y - size.Y / 2)
	local centreOffset = Vector3.new(bboxCf.X - pivot.X, 0, bboxCf.Z - pivot.Z)
	local spot = anchor.Position + yaw.RightVector * sideOffset
	local target = Vector3.new(spot.X, floorTop + pivotAboveBottom, spot.Z) - centreOffset
	structure:PivotTo(CFrame.new(target) * pivot.Rotation)
end

local function buildPlaceholder(spec: StructureSpec): Instance
	local part = Instance.new("Part")
	part.Name = spec.TemplateName
	part.Size = spec.Placeholder.Size
	part.Color = spec.Placeholder.Color
	part.Material = spec.Placeholder.Material
	part.Anchored = true
	for key, value in spec.Placeholder.Attributes do
		part:SetAttribute(key, value)
	end
	return part
end

--- Finds (or creates) the template for each structure kind and keeps it in ServerStorage.
local function loadTemplates()
	local folder = ServerStorage:FindFirstChild(TEMPLATES_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = TEMPLATES_FOLDER_NAME
		folder.Parent = ServerStorage
	end

	for _, spec in STRUCTURES do
		local template = folder:FindFirstChild(spec.TemplateName)

		if not template then
			-- Old layout: a single shared model placed in the world. Use it as the template.
			local legacyParent = workspace:FindFirstChild(spec.Legacy[1])
			local legacy = legacyParent and legacyParent:FindFirstChild(spec.Legacy[2])
			if legacy then
				legacy.Parent = folder
				template = legacy
				if legacyParent and #legacyParent:GetChildren() == 0 then
					legacyParent:Destroy()
				end
			end
		end

		if not template then
			template = buildPlaceholder(spec)
			template.Parent = folder
			warn(string.format("[PlotService] No template for %s; using a placeholder part.", spec.TemplateName))
		end

		CollectionService:AddTag(template, spec.Tag)
		templates[spec.Kind] = template
	end

	-- The DNA Extractor is built in code (MapBuild.DNAExtractorModel, Merge Station style):
	-- one template with 1 tank, one with 2 (Dual DNA Extractor).
	local ok, builder = pcall(function()
		return require(script.Parent.Parent:WaitForChild("MapBuild"):WaitForChild("DNAExtractorModel")) :: any
	end)
	if ok and builder then
		local old = folder:FindFirstChild("DNAExtractorMachine")
		if old then old:Destroy() end
		local dualOld = folder:FindFirstChild("DNAExtractorMachineDual")
		if dualOld then dualOld:Destroy() end
		for _, slots in { 1, 2 } do
			local model = builder.build(slots)
			if slots == 2 then model.Name = "DNAExtractorMachineDual" end
			model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			CollectionService:AddTag(model, "DNAExtractor")
			model.Parent = folder
			if slots == 1 then templates.DNAExtractor = model else dualExtractorTemplate = model end
		end
	else
		warn("[PlotService] DNAExtractorModel failed; keeping the old extractor template.", builder)
	end

	-- The Incubator too (MapBuild.IncubatorModel, same style, with a dinosaur egg inside).
	local okInc, incBuilder = pcall(function()
		return require(script.Parent.Parent:WaitForChild("MapBuild"):WaitForChild("IncubatorModel")) :: any
	end)
	if okInc and incBuilder then
		local old = folder:FindFirstChild("IncubatorMachine")
		if old then old:Destroy() end
		local model = incBuilder.build()
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		CollectionService:AddTag(model, "Incubator")
		model.Parent = folder
		templates.Incubator = model
	else
		warn("[PlotService] IncubatorModel failed; keeping the old incubator template.", incBuilder)
	end
end

-- Where the machines stand on every plot, relative to the PlotFloor (local X sideways,
-- local −Z = front, where the spawn pad is), and the way their front faces. The DNA
-- Extractor and the Incubator stand along the +X side facing the middle, the Incubator
-- next to the cages (the step before them). The anchors in the place are moved here.
local ANCHOR_LAYOUT: { [string]: { Position: Vector3, Facing: Vector3 } } = {
	DNAExtractorAnchor = { Position = Vector3.new(19.5, 0, -16.6), Facing = Vector3.new(-1, 0, 0) },
	IncubatorAnchor = { Position = Vector3.new(19.5, 0, -4.3), Facing = Vector3.new(-1, 0, 0) },
}

local function applyLayout(plot: Model)
	local floor = plot:FindFirstChild("PlotFloor")
	if not floor or not floor:IsA("BasePart") then return end
	for name, spot in ANCHOR_LAYOUT do
		local anchor = plot:FindFirstChild(name)
		if anchor and anchor:IsA("BasePart") then
			local y = floor.CFrame:PointToObjectSpace(anchor.Position).Y
			local at = floor.CFrame:PointToWorldSpace(Vector3.new(spot.Position.X, y, spot.Position.Z))
			anchor.CFrame = CFrame.lookAt(at, at + floor.CFrame:VectorToWorldSpace(spot.Facing))
		end
	end
end

--- Fossil slots of the owner's DNA Extractor (1 until the Dual DNA Extractor is bought).
local function extractorSlots(userId: number?): number
	local data = if userId and DataService then DataService.getPlayerData(userId) else nil
	return require(game:GetService("ReplicatedStorage").Configurations.MachineConfig).getExtractorSlots(data)
end

--- Shows the owner on the plot sign. `owner` is a Player or a { UserId, Name, DisplayName? } stand-in.
local function setSign(plot: Model, owner: any?)
	local sign = plot:FindFirstChild("OwnerSign", true)
	if not sign then return end

	local nameLabel = sign:FindFirstChild("OwnerNameLabel", true) :: TextLabel?
	local statusLabel = sign:FindFirstChild("StatusLabel", true) :: TextLabel?
	local avatar = sign:FindFirstChild("AvatarFrame", true) :: ImageLabel?

	if owner then
		local name = tostring(owner.Name)
		if nameLabel then nameLabel.Text = tostring(owner.DisplayName or name) end
		if statusLabel then statusLabel.Text = "@" .. name .. "'s PARK" end
		if avatar then
			avatar.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", owner.UserId)
			avatar.Visible = owner.UserId > 0
		end
	else
		if nameLabel then nameLabel.Text = "" end
		if statusLabel then statusLabel.Text = "UNCLAIMED PLOT" end
		if avatar then
			avatar.Image = ""
			avatar.Visible = false
		end
	end
end

local function getStructuresFolder(plot: Model): Folder
	local folder = plot:FindFirstChild(STRUCTURES_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = STRUCTURES_FOLDER_NAME
		folder.Parent = plot
	end
	return folder :: Folder
end

local function spawnStructure(plot: Model, kind: StructureKind): Instance?
	local spec = specsByKind[kind]
	local template = templates[kind]
	if kind == "DNAExtractor" and dualExtractorTemplate then
		local owner = plot:GetAttribute(OWNER_ATTRIBUTE)
		if typeof(owner) == "number" and extractorSlots(owner) >= 2 then
			template = dualExtractorTemplate
		end
	end
	local anchor = plot:FindFirstChild(spec.Anchor) :: BasePart?
	if not template or not anchor then
		warn(string.format("[PlotService] %s is missing %s; cannot place %s.", plot.Name, spec.Anchor, kind))
		return nil
	end

	local clone = template:Clone() :: PVInstance
	if clone:IsA("Model") then
		-- Stream the machine as one piece so clients never see half of it (status billboards
		-- are placed from its bounding box).
		clone.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end
	placeOnFloor(clone, template :: PVInstance, anchor, 0, getFloorTop(plot))
	-- Parent last: services attach prompts when the tagged instance enters Workspace.
	clone.Parent = getStructuresFolder(plot)
	return clone
end

--- Rebuilds the player's DNA Extractor when its model does not match the slots they own
--- (after buying the Dual DNA Extractor, or once their data has loaded). Returns the
--- machine in the plot (new or unchanged).
function PlotService.syncExtractor(userId: number): Instance?
	local plot = plotsByOwner[userId]
	if not plot then return nil end
	local current = PlotService.findStructure(userId, "DNAExtractor")
	local wanted = extractorSlots(userId)
	if current and (current:GetAttribute("Slots") or 1) == wanted then
		return current
	end
	if wanted >= 2 and not dualExtractorTemplate then
		return current
	end
	if current then current:Destroy() end
	return spawnStructure(plot, "DNAExtractor")
end

--- Width of one cage plus the gap, along X.
local function getCageSpacing(): number
	local template = templates.Cage
	if not template then return 16 end
	local _, size = getBounds(template)
	return size.X + CAGE_GAP
end

--- Side offsets (along the anchor's right side) of a row of `count` cages centred on the anchor.
local function getCageOffsets(count: number): { number }
	local offsets = {}
	local spacing = getCageSpacing()
	for i = 1, count do
		table.insert(offsets, (i - (count + 1) / 2) * spacing)
	end
	return offsets
end

local function teleportToPlot(player: Player, plot: Model)
	local character = player.Character
	if not character then return end
	local pad = plot:FindFirstChild("SpawnPad") :: BasePart?
	local target = if pad then pad.Position else plot:GetPivot().Position
	character:PivotTo(CFrame.new(target + Vector3.new(0, 4, 0)))
end

-------------------------------------------------------------------------
-- PUBLIC API — QUERIES
-------------------------------------------------------------------------

--- Sends a player to the SpawnPad of their own plot. Returns false if they have none.
function PlotService.teleportToOwnPlot(player: Player): boolean
	local plot = PlotService.getPlot(player.UserId)
	if not plot or not player.Character then return false end
	teleportToPlot(player, plot)
	return true
end

--- Returns the plot owned by a player, if any.
function PlotService.getPlot(userId: number): Model?
	return plotsByOwner[userId]
end

--- Returns the plot Model an instance belongs to, if any.
function PlotService.getPlotOf(inst: Instance): Model?
	local current: Instance? = inst
	while current do
		if current:IsA("Model") and current:GetAttribute("PlotID") ~= nil then
			return current
		end
		current = current.Parent
	end
	return nil
end

--- Returns the UserId owning the plot an instance belongs to (nil if public or unowned).
function PlotService.getOwnerOf(inst: Instance): number?
	local plot = PlotService.getPlotOf(inst)
	if not plot then return nil end
	local owner = plot:GetAttribute(OWNER_ATTRIBUTE)
	if typeof(owner) == "number" and owner ~= 0 then
		return owner
	end
	return nil
end

--- True if the instance is inside the given player's plot.
function PlotService.isOwnedBy(userId: number, inst: Instance): boolean
	return PlotService.getOwnerOf(inst) == userId
end

--- Returns the structure of the given kind that contains `inst` (the instance itself or an ancestor).
function PlotService.getStructureOf(inst: Instance, kind: StructureKind): Instance?
	local tag = specsByKind[kind].Tag
	local current: Instance? = inst
	while current and current ~= workspace do
		if CollectionService:HasTag(current, tag) then
			return current
		end
		current = current.Parent
	end
	return nil
end

--- Resolves an instance sent by a client to a structure of `kind` in that player's own plot.
-- Returns (structure, nil) or (nil, reason).
function PlotService.resolveOwnedStructure(userId: number, inst: any, kind: StructureKind): (Instance?, string?)
	if typeof(inst) ~= "Instance" or not inst:IsDescendantOf(workspace) then
		return nil, "Invalid structure"
	end
	local structure = PlotService.getStructureOf(inst, kind)
	if not structure then
		return nil, "Invalid structure"
	end
	if not PlotService.isOwnedBy(userId, structure) then
		return nil, "This belongs to another player's plot"
	end
	return structure, nil
end

--- True if the player's character is within `maxDistance` studs of the structure
-- (also true when there is no character to measure, e.g. in unit tests).
function PlotService.isWithinReach(userId: number, structure: Instance, maxDistance: number): boolean
	local position: Vector3? = nil
	if structure:IsA("BasePart") then
		position = structure.Position
	elseif structure:IsA("Model") then
		local primary = structure.PrimaryPart or structure:FindFirstChildWhichIsA("BasePart")
		position = if primary then primary.Position else structure:GetPivot().Position
	end
	local player = Players:GetPlayerByUserId(userId)
	local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not position or not root then
		return true
	end
	return (root.Position - position).Magnitude <= maxDistance
end

--- Resolves a structure sent by a client and checks ownership and reach in one go.
-- Returns (structure, nil) or (nil, reason).
function PlotService.validateInteraction(userId: number, inst: any, kind: StructureKind, maxDistance: number): (Instance?, string?)
	local structure, reason = PlotService.resolveOwnedStructure(userId, inst, kind)
	if not structure then
		return nil, reason
	end
	if not PlotService.isWithinReach(userId, structure, maxDistance) then
		return nil, "Too far away"
	end
	return structure, nil
end

--- Returns the player's structure of a kind; for cages, pass the CageID.
function PlotService.findStructure(userId: number, kind: StructureKind, cageId: string?): Instance?
	local plot = plotsByOwner[userId]
	if not plot then return nil end
	local folder = plot:FindFirstChild(STRUCTURES_FOLDER_NAME)
	if not folder then return nil end
	local tag = specsByKind[kind].Tag
	for _, child in folder:GetChildren() do
		if CollectionService:HasTag(child, tag) and (cageId == nil or child:GetAttribute("CageID") == cageId) then
			return child
		end
	end
	return nil
end

--- Publishes a machine's state on its structure as attributes, which the client
--- MachineStatusController turns into a timer bar or a "!" (ready to collect):
---   MachineState ("Idle" | "Processing" | "OutputReady"), EndsAt (os.time when
---   processing ends, 0 if not processing), Duration (seconds).
--- `suffix` ("" or "2") picks the slot of a Dual DNA Extractor: slot 2 uses
--- MachineState2 / EndsAt2 / Duration2.
function PlotService.setMachineStatus(userId: number, kind: StructureKind, state: any, suffix: string?)
	local machine = PlotService.findStructure(userId, kind)
	if not machine or typeof(state) ~= "table" then return end
	local s = suffix or ""
	local processing = state.State == "Processing" and typeof(state.StartTime) == "number"
	local duration = if typeof(state.ProcessingTime) == "number" then state.ProcessingTime else 0
	machine:SetAttribute("MachineState" .. s, state.State)
	machine:SetAttribute("Duration" .. s, duration)
	machine:SetAttribute("EndsAt" .. s, if processing then state.StartTime + duration else 0)
end

--- How many cages fit side by side on a plot floor.
function PlotService.getCageCapacity(): number
	local plots = getPlots()
	local floor = plots[1] and plots[1]:FindFirstChild("PlotFloor") :: BasePart?
	if not floor then return 1 end
	return math.max(1, math.floor((floor.Size.X - CAGE_GAP) / getCageSpacing()))
end

-------------------------------------------------------------------------
-- PUBLIC API — ASSIGNMENT
-------------------------------------------------------------------------

--- Makes sure the player's plot has its cage. Each plot has exactly one big cage
-- (capacity from the cage level, CageConfig); PlotData.CageCount is legacy and ignored.
function PlotService.syncCages(userId: number)
	local plot = plotsByOwner[userId]
	if not plot then return end

	local count = 1
	local offsets = getCageOffsets(count)
	local anchor = plot:FindFirstChild(specsByKind.Cage.Anchor) :: BasePart?
	if not anchor then return end
	local template = templates.Cage :: PVInstance

	for i = 1, count do
		local cageId = "CAGE_" .. i
		local cage = PlotService.findStructure(userId, "Cage", cageId) :: PVInstance?
		if cage then
			placeOnFloor(cage, template, anchor, offsets[i], getFloorTop(plot))
		else
			local clone = template:Clone() :: PVInstance
			clone.Name = "Cage" .. i
			clone:SetAttribute("CageID", cageId)
			placeOnFloor(clone, template, anchor, offsets[i], getFloorTop(plot))
			clone.Parent = getStructuresFolder(plot)
		end
	end
end

--- Gives a player the first free plot and builds their structures there.
-- `player` may be a Player or a stand-in table { UserId, Name, DisplayName } (tests).
-- Returns nil if every plot is taken.
function PlotService.assignPlot(player: any): Model?
	local userId = player.UserId
	if plotsByOwner[userId] then
		return plotsByOwner[userId]
	end

	local plot: Model? = nil
	for _, candidate in getPlots() do
		local owner = candidate:GetAttribute(OWNER_ATTRIBUTE)
		if owner == nil or owner == 0 then
			plot = candidate
			break
		end
	end
	if not plot then
		warn(string.format("[PlotService] No free plot for player %d.", userId))
		return nil
	end

	-- Ownership is set before any structure is parented, so clients see it when prompts appear.
	plot:SetAttribute(OWNER_ATTRIBUTE, userId)
	plotsByOwner[userId] = plot
	setSign(plot, player)

	spawnStructure(plot, "DNAExtractor")
	spawnStructure(plot, "Incubator")
	spawnStructure(plot, "CleaningStation")
	PlotService.syncCages(userId)

	if typeof(player) == "Instance" and player:IsA("Player") then
		spawnConnections[userId] = player.CharacterAdded:Connect(function(character)
			character:WaitForChild("HumanoidRootPart", 5)
			task.wait() -- let the default spawn finish before moving the character
			teleportToPlot(player, plot)
		end)
		teleportToPlot(player, plot)
	end

	print(string.format("[PlotService] Assigned %s to player %d.", plot.Name, userId))
	return plot
end

--- Frees a player's plot: removes their structures and resets the sign.
function PlotService.releasePlot(userId: number)
	local plot = plotsByOwner[userId]
	if not plot then return end

	plotsByOwner[userId] = nil
	if spawnConnections[userId] then
		spawnConnections[userId]:Disconnect()
		spawnConnections[userId] = nil
	end

	local folder = plot:FindFirstChild(STRUCTURES_FOLDER_NAME)
	if folder then
		folder:Destroy()
	end
	setSign(plot, nil)
	plot:SetAttribute(OWNER_ATTRIBUTE, 0)

	print(string.format("[PlotService] Released %s (player %d).", plot.Name, userId))
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function PlotService.init()
	DataService = require(script.Parent.DataService)
	loadTemplates()

	-- Registered before CageService's callback (init order), so extra cages exist
	-- before caged dinosaurs are put back in them.
	DataService.onPlayerDataLoaded(function(userId: number)
		PlotService.syncCages(userId)
	end)

	for _, plot in getPlots() do
		plot:SetAttribute(OWNER_ATTRIBUTE, 0)
		setSign(plot, nil)
		applyLayout(plot)
		local leftover = plot:FindFirstChild(STRUCTURES_FOLDER_NAME)
		if leftover then leftover:Destroy() end
	end

	Players.PlayerRemoving:Connect(function(player)
		-- Main releases the plot after saving; this only drops the respawn hook early.
		if spawnConnections[player.UserId] then
			spawnConnections[player.UserId]:Disconnect()
			spawnConnections[player.UserId] = nil
		end
	end)

	print(string.format("[PlotService] Initialized (%d plots, cage capacity %d).", #getPlots(), PlotService.getCageCapacity()))
end

return PlotService
