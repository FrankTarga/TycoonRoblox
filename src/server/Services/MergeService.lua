--!strict
--[[
	MergeService
	The public Merge Station (Fusão / Evolução) in the central hub. Any player merges
	3 identical dinosaurs from their inventory (same DinosaurID, SizeTier and SkinTier)
	into 1 dinosaur one tier higher in size or skin (MergeConfig).

	- The station is any Workspace instance tagged "MergeMachine" (Workspace.MergeStation,
	  saved in the place, can be edited in Studio). If the place has none,
	  the default Genetic Fusion Chamber is built in the hub (between the plaza and the
	  Tool Shop), clearing the decorative trees under it.
	- Prompts: "MergeOpenPrompt" (E) opens the window on the client; "MergeCollectPrompt"
	  (F) collects the player's ready dinosaur (handled here on the server).
	- Every player has their own state, saved in PlayerData.MachineStates.MergeMachine,
	  so everyone can use the one station at the same time:
	    Idle → startMerge → Processing (inputs consumed, timer from StartTime +
	    ProcessingTime, keeps running offline) → OutputReady → collectMerge → Idle
	- Anti-duplication: the 3 ItemUIDs must be distinct strings, all in the player's
	  inventory, all dinosaurs, all identical; nothing is removed until every check passes,
	  and a failed removal puts back what was already taken.
	- startMerge / collectMerge only work within 20 studs of a station (server check).
	  Calls without a Player instance (tests) count as at the station.

	RemoteFunctions (all return { Success, Message, State, Money }):
	  GetMergeState()  StartMerge({ uid, uid, uid }, mode)  CollectMerge()
	RemoteEvent MergeStateUpdated → the owner only: the client view of the state.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local MergeConfig = require(ReplicatedStorage.Configurations.MergeConfig)
local MachineConfig = require(ReplicatedStorage.Configurations.MachineConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local MergeService = {}

local OPEN_PROMPT_NAME = "MergeOpenPrompt"
local COLLECT_PROMPT_NAME = "MergeCollectPrompt"

-- Default station: in the hub between the central plaza (0, 10) and the Tool Shop
-- (−46, 10), north of the shop, its front (local −Z) facing the plaza.
local DEFAULT_POSITION = Vector3.new(-44, 0, 38)
local DEFAULT_CFRAME = CFrame.lookAt(DEFAULT_POSITION, Vector3.new(0, 0, 10))
local FOOTPRINT = Vector3.new(24, 30, 26) -- cleared of Map.Nature decor

export type MergeResult = {
	Success: boolean,
	Message: string,
	State: any?,
	Money: number?,
}

-- Service dependencies
local DataService = nil
local InventoryService = nil
local CarryingService = nil

local mergeStateRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil
local moneyUpdatedRemote: RemoteEvent? = nil

-- Runtime timers: UserId → thread
local timers: { [number]: thread } = {}
-- Requests in flight (a second StartMerge/CollectMerge while one runs is refused)
local busy: { [number]: boolean } = {}

-------------------------------------------------------------------------
-- STATE
-------------------------------------------------------------------------

local function defaultState(): Types.MachineStateData
	return { State = MachineConfig.States.Idle }
end

local function getState(userId: number): Types.MachineStateData
	local data = DataService and DataService.getPlayerData(userId)
	if not data then
		return defaultState()
	end
	local state = data.MachineStates[MergeConfig.MachineKey]
	if typeof(state) ~= "table" then
		state = defaultState()
		data.MachineStates[MergeConfig.MachineKey] = state
	end
	return state
end

local function setState(userId: number, state: Types.MachineStateData)
	local data = DataService and DataService.getPlayerData(userId)
	if data then
		data.MachineStates[MergeConfig.MachineKey] = state
	end
end

local function cancelTimer(userId: number)
	local thread = timers[userId]
	if thread then
		timers[userId] = nil
		if coroutine.status(thread) ~= "dead" then
			task.cancel(thread)
		end
	end
end

--- What the client sees of a player's merge (no UIDs it does not need).
function MergeService.getClientState(userId: number): any
	local state = getState(userId)
	local result = state.PendingOutputItem
	local remaining = 0
	if state.State == MachineConfig.States.Processing then
		remaining = math.max(0, (state.StartTime or os.time()) + (state.ProcessingTime or 0) - os.time())
	end
	return {
		State = state.State,
		Remaining = remaining,
		ProcessingTime = state.ProcessingTime,
		DinosaurID = state.InputDinosaurID,
		InputSizeTier = state.InputSizeTier,
		InputSkinTier = state.InputSkinTier,
		Mode = state.MergeMode,
		Result = if result then {
			DinosaurID = result.DinosaurID,
			SizeTier = result.SizeTier,
			SkinTier = result.SkinTier,
			Name = ItemUtils.getDisplayName(result),
		} else nil,
	}
end

local function fireState(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	if player and mergeStateRemote then
		mergeStateRemote:FireClient(player, MergeService.getClientState(userId))
	end
end

-------------------------------------------------------------------------
-- STATION LOCATION
-------------------------------------------------------------------------

--- Every Merge Station in the world.
function MergeService.getStations(): { Instance }
	local list = {}
	for _, station in CollectionService:GetTagged(MergeConfig.Tag) do
		if station:IsDescendantOf(workspace) then
			table.insert(list, station)
		end
	end
	return list
end

--- True if a world position is within reach (20 studs) of a Merge Station.
function MergeService.isNearStation(position: Vector3): boolean
	for _, station in MergeService.getStations() do
		local pivot = if station:IsA("PVInstance") then station:GetPivot().Position else nil
		if pivot and (pivot - position).Magnitude <= MergeConfig.Reach then
			return true
		end
	end
	return false
end

--- Server check: the player stands at a station. Calls without a Player (tests) pass.
local function isPlayerAtStation(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	if not player then return true end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	return root ~= nil and MergeService.isNearStation(root.Position)
end

-------------------------------------------------------------------------
-- RULES (pure, shared by the remote handlers and tests)
-------------------------------------------------------------------------

--- The fee for merging 3 × `item` (0 when fees are off).
function MergeService.getFee(item: Types.ItemData): number
	if not MergeConfig.FeeEnabled then return 0 end
	return math.floor(ItemUtils.getDinosaurSellPrice(item) * MergeConfig.FeeShare)
end

--- Checks a merge request against the player's inventory without changing anything.
--- Returns the 3 items and the result's size and skin, or nil and a reason.
function MergeService.validate(userId: number, itemUIDs: any, mode: any): ({ Types.ItemData }?, string?, string?, string?)
	if typeof(itemUIDs) ~= "table" then
		return nil, "Select 3 identical dinosaurs"
	end
	local count = 0
	for _ in itemUIDs do
		count += 1
	end
	if count ~= MergeConfig.InputCount or #itemUIDs ~= MergeConfig.InputCount then
		return nil, "Select exactly 3 identical dinosaurs"
	end

	local seen: { [string]: boolean } = {}
	local items: { Types.ItemData } = {}
	for i = 1, MergeConfig.InputCount do
		local uid = itemUIDs[i]
		if typeof(uid) ~= "string" then
			return nil, "Invalid dinosaur"
		end
		if seen[uid] then
			return nil, "The same dinosaur was selected twice"
		end
		seen[uid] = true
		local item = InventoryService.getItem(userId, uid)
		if not item then
			return nil, "That dinosaur is not in your inventory"
		end
		if item.ItemType ~= "Dinosaur" then
			return nil, "Only dinosaurs can be merged"
		end
		table.insert(items, item)
	end

	local key = MergeConfig.groupKey(items[1])
	for i = 2, #items do
		if MergeConfig.groupKey(items[i]) ~= key then
			return nil, "The 3 dinosaurs must be the same species, size and skin"
		end
	end

	local modeName = if mode == "Size" or mode == "Skin" then mode else "Auto"
	local size, skinOrReason = MergeConfig.getResultTiers(items[1], modeName)
	if not size then
		return nil, skinOrReason
	end
	return items, nil, size, skinOrReason
end

-------------------------------------------------------------------------
-- PROCESSING
-------------------------------------------------------------------------

local function finish(userId: number)
	cancelTimer(userId)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then return end
	state.State = MachineConfig.States.OutputReady
	fireState(userId)
	local player = Players:GetPlayerByUserId(userId)
	print(string.format("[MergeService] Player %d merge ready.", userId))
	if player then
		local notice = ReplicatedStorage:FindFirstChild("RemoteEvents")
		local progress = notice and notice:FindFirstChild("ProgressNotice") :: RemoteEvent?
		if progress then
			progress:FireClient(player, { Kind = "Info", Title = "Fusão pronta!", Text = "Colete na Máquina de Fusão (F)" })
		end
	end
end

--- Starts (or resumes after a rejoin) the timer of a Processing merge.
local function schedule(userId: number)
	cancelTimer(userId)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then return end
	local remaining = (state.StartTime or os.time()) + (state.ProcessingTime or 0) - os.time()
	if remaining <= 0 then
		finish(userId)
	else
		timers[userId] = task.delay(remaining, function()
			timers[userId] = nil
			finish(userId)
		end)
	end
end

--- TEST HOOK: completes a Processing merge now.
function MergeService.forceComplete(userId: number)
	finish(userId)
end

--- TEST HOOK: shifts a running merge's StartTime back (simulates waiting / being offline).
function MergeService.simulateElapsed(userId: number, seconds: number)
	local state = getState(userId)
	if state.StartTime then
		state.StartTime -= seconds
	end
end

--- TEST HOOK: re-runs the rejoin recovery (as DataService.onPlayerDataLoaded does).
function MergeService.resume(userId: number)
	schedule(userId)
end

--- TEST HOOK: back to Idle, discarding anything inside.
function MergeService.reset(userId: number)
	cancelTimer(userId)
	setState(userId, defaultState())
end

--- Merges 3 identical dinosaurs from the inventory. Returns ok and a message.
function MergeService.startMerge(userId: number, itemUIDs: any, mode: any): (boolean, string)
	if not DataService or not InventoryService then
		return false, "Services unavailable"
	end
	local data = DataService.getPlayerData(userId)
	if not data then
		return false, "Player data not loaded"
	end
	if not isPlayerAtStation(userId) then
		return false, "Go to the Merge Station to merge dinosaurs"
	end
	local state = getState(userId)
	if state.State == MachineConfig.States.Processing then
		return false, "A merge is already in progress"
	elseif state.State == MachineConfig.States.OutputReady then
		return false, "Collect your merged dinosaur first"
	end

	local items, reason, newSize, newSkin = MergeService.validate(userId, itemUIDs, mode)
	if not items or not newSize or not newSkin then
		return false, reason or "Invalid merge"
	end

	local fee = MergeService.getFee(items[1])
	if data.Money < fee then
		return false, string.format("You need $%d to merge", fee)
	end

	-- Every check passed: take the 3 dinosaurs out (a carried one is put down first).
	local removed: { Types.ItemData } = {}
	for _, item in items do
		if CarryingService and CarryingService.getCarriedUID(userId) == item.ItemUID then
			CarryingService.clearCarriedItem(userId)
		end
		local taken = InventoryService.removeItem(userId, item.ItemUID)
		if not taken then
			-- put back what was already taken; nothing is lost or duplicated
			for _, back in removed do
				InventoryService.addItem(userId, back)
			end
			return false, "Could not take the dinosaurs"
		end
		table.insert(removed, taken)
	end
	data.Money -= fee

	local first = removed[1]
	local quality = 0
	local uids = {}
	for _, item in removed do
		quality = math.max(quality, item.Quality or 0)
		table.insert(uids, item.ItemUID)
	end
	local result: Types.ItemData = {
		ItemUID = ItemUtils.generateUID(),
		ItemType = "Dinosaur",
		ConfigID = first.DinosaurID,
		DinosaurID = first.DinosaurID,
		Rarity = first.Rarity,
		Quality = quality,
		IsCleaned = false,
		ObtainedAt = os.time(),
		SizeTier = newSize,
		SkinTier = newSkin,
	}

	setState(userId, {
		State = MachineConfig.States.Processing,
		InputItemUID = first.ItemUID,
		InputDinosaurID = first.DinosaurID,
		InputRarity = first.Rarity,
		InputQuality = quality,
		InputSizeTier = ItemUtils.getSizeTier(first),
		InputSkinTier = ItemUtils.getSkinTier(first),
		MergeInputUIDs = uids,
		MergeMode = if newSize ~= ItemUtils.getSizeTier(first) then "Size" else "Skin",
		StartTime = os.time(),
		ProcessingTime = MergeConfig.getProcessingTime(first.DinosaurID),
		PendingOutputItem = result,
	})

	local player = Players:GetPlayerByUserId(userId)
	if fee > 0 and player and moneyUpdatedRemote then
		moneyUpdatedRemote:FireClient(player, data.Money)
	end
	schedule(userId)
	fireState(userId)
	print(string.format("[MergeService] Player %d merging 3× %s → %s (fee $%d)",
		userId, ItemUtils.getDisplayName(first), ItemUtils.getDisplayName(result), fee))
	return true, "Fusão iniciada!"
end

local function awardXP(userId: number, data: Types.PlayerData)
	data.XP += EconomyConfig.XPPerMerge
	local player = Players:GetPlayerByUserId(userId)
	if player and xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, data.XP)
	end
	local nextLevel = data.Level + 1
	if nextLevel <= EconomyConfig.MaxLevel and data.XP >= EconomyConfig.getXPForLevel(nextLevel) then
		data.Level = nextLevel
		if player and levelUpdatedRemote then
			levelUpdatedRemote:FireClient(player, data.Level)
		end
	end
end

--- Collects the merged dinosaur into the inventory (put in the hand if it is empty).
function MergeService.collectMerge(userId: number): (boolean, string, Types.ItemData?)
	if not DataService or not InventoryService then
		return false, "Services unavailable"
	end
	local data = DataService.getPlayerData(userId)
	if not data then
		return false, "Player data not loaded"
	end
	local state = getState(userId)
	if state.State ~= MachineConfig.States.OutputReady or not state.PendingOutputItem then
		if state.State == MachineConfig.States.Processing then
			return false, "The merge is not finished yet"
		end
		return false, "Nothing to collect"
	end
	if not isPlayerAtStation(userId) then
		return false, "Go to the Merge Station to collect"
	end

	local item = state.PendingOutputItem :: Types.ItemData
	-- Back to Idle first, so a repeated request can never give the dinosaur twice.
	setState(userId, defaultState())
	if not InventoryService.addItem(userId, item) then
		setState(userId, state)
		return false, "Could not add the dinosaur to your inventory"
	end
	awardXP(userId, data)
	fireState(userId)
	require(script.Parent.AnnounceService).rareFind(userId, item, "Merge")
	print(string.format("[MergeService] Player %d collected %s.", userId, ItemUtils.getDisplayName(item)))
	return true, ItemUtils.getDisplayName(item) .. " coletado!", item
end

-------------------------------------------------------------------------
-- DEFAULT STATION (Genetic Fusion Chamber)
-------------------------------------------------------------------------

local METAL = Color3.fromRGB(70, 78, 92)
local METAL_LIGHT = Color3.fromRGB(150, 160, 175)
local GLOW = Color3.fromRGB(80, 255, 200)

local function part(parent: Instance, name: string, size: Vector3, localCf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = DEFAULT_CFRAME * localCf
	p.Color = color
	p.Material = material
	if shape then p.Shape = shape end
	p.CanCollide = if collide == nil then true else collide
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--- A glowing tube between two local points.
local function tube(parent: Instance, a: Vector3, b: Vector3)
	local length = (b - a).Magnitude
	local p = Instance.new("Part")
	p.Name = "Tube"
	p.Anchored = true
	p.CanCollide = false
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(length, 0.5, 0.5)
	p.Material = Enum.Material.Neon
	p.Color = GLOW
	p.Transparency = 0.15
	-- Cylinders run along their X axis
	p.CFrame = DEFAULT_CFRAME * (CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0))
	p.Parent = parent
end

local function signText(parent: BasePart, face: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = parent
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.62)
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = GLOW
	title.Text = "FUSÃO / EVOLUÇÃO"
	title.Parent = gui
	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency = 1
	sub.Position = UDim2.fromScale(0, 0.6)
	sub.Size = UDim2.fromScale(1, 0.34)
	sub.Font = Enum.Font.GothamBold
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(235, 245, 255)
	sub.Text = "3 dinossauros iguais → 1 evoluído"
	sub.Parent = gui
end

local function prompt(parent: Instance, name: string, action: string, key: Enum.KeyCode, pad: Enum.KeyCode)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = "Máquina de Fusão"
	p.KeyboardKeyCode = key
	p.GamepadKeyCode = pad
	p.HoldDuration = 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Parent = parent
end

--- Removes the decorative trees / bushes / rocks (Workspace.Map.Nature) under the station.
local function clearFootprint()
	local map = workspace:FindFirstChild("Map")
	local nature = map and map:FindFirstChild("Nature")
	if not nature then return end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { nature }
	local hits = workspace:GetPartBoundsInBox(DEFAULT_CFRAME + Vector3.new(0, FOOTPRINT.Y / 2, 0), FOOTPRINT, params)
	local removed: { [Instance]: boolean } = {}
	for _, hit in hits do
		-- the whole prop: the outermost Model it belongs to, never a category
		-- folder (Map.Nature.Trees etc. — destroying that wiped every tree)
		local prop: Instance = hit
		local node: Instance? = hit.Parent
		while node and node ~= nature do
			if node:IsA("Model") then
				prop = node
			end
			node = node.Parent
		end
		if node == nature and not prop:IsA("Folder") and not removed[prop] then
			removed[prop] = true
			prop:Destroy()
		end
	end
end

local function buildDefaultStation(): Model
	clearFootprint()
	local m = Instance.new("Model")
	m.Name = "MergeStation"

	-- Raised platform (local −Z is the front, towards the plaza) with steps
	local base = part(m, "Platform", Vector3.new(22, 1.6, 20), CFrame.new(0, 0.8, 2), METAL, Enum.Material.DiamondPlate)
	part(m, "PlatformTrim", Vector3.new(22.6, 0.3, 20.6), CFrame.new(0, 1.65, 2), GLOW, Enum.Material.Neon, nil, false).Transparency = 0.4
	for i = 1, 3 do
		local h = 1.6 - (i - 1) * 0.53
		part(m, "Step", Vector3.new(10, h, 1.4), CFrame.new(0, h / 2, -8 - i * 1.4), METAL_LIGHT, Enum.Material.DiamondPlate)
	end

	-- Central capsule at the back: glass tube, rings and the energy core
	local capsuleCf = CFrame.new(0, 1.6, 6)
	part(m, "CapsuleBase", Vector3.new(1.2, 8, 8), capsuleCf * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.pi / 2), METAL_LIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
	part(m, "CapsuleGlass", Vector3.new(9, 6.4, 6.4), capsuleCf * CFrame.new(0, 5.7, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(170, 240, 255), Enum.Material.Glass, Enum.PartType.Cylinder, false).Transparency = 0.6
	for _, y in { 1.4, 10.3 } do
		part(m, "CapsuleRing", Vector3.new(0.6, 7.4, 7.4), capsuleCf * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.pi / 2), METAL, Enum.Material.Metal, Enum.PartType.Cylinder)
		part(m, "CapsuleRingGlow", Vector3.new(0.25, 7.6, 7.6), capsuleCf * CFrame.new(0, y + 0.35, 0) * CFrame.Angles(0, 0, math.pi / 2), GLOW, Enum.Material.Neon, Enum.PartType.Cylinder, false)
	end
	part(m, "CapsuleTop", Vector3.new(1.6, 8, 8), capsuleCf * CFrame.new(0, 11.2, 0) * CFrame.Angles(0, 0, math.pi / 2), METAL_LIGHT, Enum.Material.Metal, Enum.PartType.Cylinder)
	local core = part(m, "Core", Vector3.new(2.2, 2.2, 2.2), capsuleCf * CFrame.new(0, 9, 0), GLOW, Enum.Material.Neon, Enum.PartType.Ball, false)
	local light = Instance.new("PointLight")
	light.Color = GLOW
	light.Range = 18
	light.Brightness = 1.6
	light.Parent = core
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(GLOW)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.8, 1.4)
	sparks.Speed = NumberRange.new(1, 3)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Rate = 12
	sparks.Parent = core
	-- where the client shows the player's dinosaurs while they merge
	local anchor = part(m, "HologramAnchor", Vector3.new(1, 1, 1), capsuleCf * CFrame.new(0, 4.2, 0), GLOW, Enum.Material.SmoothPlastic, nil, false)
	anchor.Transparency = 1
	anchor.CanQuery = false

	-- 3 input pedestals in an arc in front of the capsule, piped to it
	local pedestals = { Vector3.new(-6.5, 0, -2), Vector3.new(0, 0, -4), Vector3.new(6.5, 0, -2) }
	for i, p in pedestals do
		local cf = CFrame.new(p + Vector3.new(0, 1.6, 0))
		part(m, "Pedestal" .. i, Vector3.new(2.6, 2.6, 2.6), cf * CFrame.new(0, 1.3, 0), METAL_LIGHT, Enum.Material.Metal)
		part(m, "PedestalPad" .. i, Vector3.new(0.3, 2.4, 2.4), cf * CFrame.new(0, 2.7, 0) * CFrame.Angles(0, 0, math.pi / 2), GLOW, Enum.Material.Neon, Enum.PartType.Cylinder, false)
		tube(m, p + Vector3.new(0, 4.1, 0), Vector3.new(0, 6.6, 6) + (p - Vector3.new(0, 0, 6)).Unit * 3.2)
	end

	-- Sign frame above the capsule
	part(m, "SignPostL", Vector3.new(0.8, 15, 0.8), CFrame.new(-6.2, 1.6 + 7.5, 9.2), METAL, Enum.Material.Metal)
	part(m, "SignPostR", Vector3.new(0.8, 15, 0.8), CFrame.new(6.2, 1.6 + 7.5, 9.2), METAL, Enum.Material.Metal)
	local sign = part(m, "Sign", Vector3.new(13.4, 3, 0.5), CFrame.new(0, 1.6 + 14, 9.2), Color3.fromRGB(20, 30, 40), Enum.Material.SmoothPlastic)
	signText(sign, Enum.NormalId.Front)
	signText(sign, Enum.NormalId.Back)

	-- Console at the top of the steps: the prompts live here
	local console = part(m, "Console", Vector3.new(4, 3, 1.6), CFrame.new(0, 1.6 + 1.5, -7), METAL, Enum.Material.Metal)
	local screen = part(m, "ConsoleScreen", Vector3.new(3.4, 1.6, 0.1), CFrame.new(0, 1.6 + 2.4, -7.85) * CFrame.Angles(math.rad(-15), 0, 0), GLOW, Enum.Material.Neon, nil, false)
	screen.Transparency = 0.2
	prompt(console, OPEN_PROMPT_NAME, "Abrir Fusão", Enum.KeyCode.E, Enum.KeyCode.ButtonX)
	prompt(console, COLLECT_PROMPT_NAME, "Coletar Dinossauro", Enum.KeyCode.F, Enum.KeyCode.ButtonY)

	m.PrimaryPart = base
	m.WorldPivot = DEFAULT_CFRAME
	CollectionService:AddTag(m, MergeConfig.Tag)
	m.Parent = workspace
	return m
end

-------------------------------------------------------------------------
-- REMOTES
-------------------------------------------------------------------------

local function makeResult(userId: number, success: boolean, message: string): MergeResult
	local data = DataService.getPlayerData(userId)
	return {
		Success = success,
		Message = message,
		State = MergeService.getClientState(userId),
		Money = if data then data.Money else nil,
	}
end

local function guarded(userId: number, fn: () -> (boolean, string)): (boolean, string)
	if busy[userId] then
		return false, "Please wait"
	end
	busy[userId] = true
	local ok, success, message = pcall(fn)
	busy[userId] = nil
	if not ok then
		warn("[MergeService] Request failed:", success)
		return false, "Merge failed"
	end
	return success, message
end

local function bindCollectPrompt(station: Instance)
	for _, d in station:GetDescendants() do
		if d:IsA("ProximityPrompt") and d.Name == COLLECT_PROMPT_NAME and not d:GetAttribute("MergeBound") then
			d:SetAttribute("MergeBound", true)
			d.Triggered:Connect(function(player: Player)
				local success, message = guarded(player.UserId, function()
					local ok, msg = MergeService.collectMerge(player.UserId)
					return ok, msg
				end)
				-- the client shows the result (MergeStateUpdated carries no message)
				local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
				local notice = folder and folder:FindFirstChild("ProgressNotice") :: RemoteEvent?
				if notice then
					notice:FireClient(player, { Kind = if success then "Info" else "Error", Title = message })
				end
			end)
		end
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function MergeService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)

	if #MergeService.getStations() == 0 then
		buildDefaultStation()
		print("[MergeService] No MergeMachine in the place; built the default Merge Station in the hub.")
	end
	for _, station in MergeService.getStations() do
		bindCollectPrompt(station)
	end
	CollectionService:GetInstanceAddedSignal(MergeConfig.Tag):Connect(function(station)
		task.defer(bindCollectPrompt, station)
	end)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if events then
		mergeStateRemote = events:WaitForChild("MergeStateUpdated", 5) :: RemoteEvent?
		xpUpdatedRemote = events:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote = events:WaitForChild("LevelUpdated", 5) :: RemoteEvent?
		moneyUpdatedRemote = events:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?
	end

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10) :: Folder?
	if functions then
		local getRemote = functions:WaitForChild("GetMergeState", 5) :: RemoteFunction?
		local startRemote = functions:WaitForChild("StartMerge", 5) :: RemoteFunction?
		local collectRemote = functions:WaitForChild("CollectMerge", 5) :: RemoteFunction?
		if getRemote then
			getRemote.OnServerInvoke = function(player: Player): MergeResult
				return makeResult(player.UserId, true, "")
			end
		end
		if startRemote then
			startRemote.OnServerInvoke = function(player: Player, itemUIDs: any, mode: any): MergeResult
				local success, message = guarded(player.UserId, function()
					return MergeService.startMerge(player.UserId, itemUIDs, mode)
				end)
				return makeResult(player.UserId, success, message)
			end
		end
		if collectRemote then
			collectRemote.OnServerInvoke = function(player: Player): MergeResult
				local success, message = guarded(player.UserId, function()
					local ok, msg = MergeService.collectMerge(player.UserId)
					return ok, msg
				end)
				return makeResult(player.UserId, success, message)
			end
		end
	end

	-- Resume a merge that was running when the player left (StartTime is os.time()).
	DataService.onPlayerDataLoaded(function(userId: number)
		schedule(userId)
		fireState(userId)
	end)
	Players.PlayerRemoving:Connect(function(player)
		cancelTimer(player.UserId)
		busy[player.UserId] = nil
	end)

	print("[MergeService] Initialized.")
end

--- Studio tool: builds the default station into the place (run once in Edit mode, then
--- save). A station placed in the map (tagged "MergeMachine") is used as it is.
MergeService.buildDefaultStation = buildDefaultStation

return MergeService
