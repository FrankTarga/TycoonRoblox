--!strict
--[[
	UnlockService
	In-world purchases for the progression that had no interface:
	  - Machine speed upgrades: a physical console with a round button next to the DNA
	    Extractor and Incubator of each plot, clicked or tapped (ClickDetector, tag
	    UpgradeButton; MachineConfig.Upgrades, each level cuts the processing time).
	  - Zone unlocks: a force-field barrier around every locked dig zone with an unlock
	    console in front (tag UnlockButton; ProgressionService.unlockZone). Players see and
	    bump into a barrier only until they unlock that zone (client ZoneBarrierController).
	Button labels refresh every second; Money / Level / UnlockedZones are mirrored as
	player attributes for the client. Every purchase is validated on the server; the
	result is shown with QuestService.notice.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local MachineConfig = require(ReplicatedStorage.Configurations.MachineConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local UnlockService = {}

local DataService = nil
local PlotService = nil
local ProgressionService = nil
local QuestService = nil

local REACH = 14

-- Tag → (MachineID, structure kind, display name)
local MACHINES = {
	DNAExtractor = { MachineID = "DNA_EXTRACTOR", Name = "DNA Extractor" },
	Incubator = { MachineID = "INCUBATOR", Name = "Incubator" },
}

local REASONS = {
	["Insufficient funds"] = "Not enough money",
	["Level requirement not met"] = "Your level is too low",
	["Zone already unlocked"] = "Already unlocked",
}

local function getMoneyRemote(): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local remote = if folder then folder:FindFirstChild("MoneyUpdated") else nil
	return if remote and remote:IsA("RemoteEvent") then remote else nil
end

local function feedback(player: Player, ok: boolean, title: string, reason: string?)
	if QuestService then
		QuestService.notice(player, if ok then "Info" else "Error", title,
			if ok then "" else (REASONS[reason or ""] or reason or ""))
	end
end

-------------------------------------------------------------------------
-- MACHINE UPGRADES
-------------------------------------------------------------------------

--- Buys the next speed level for one of the player's machines.
function UnlockService.upgradeMachine(userId: number, machineId: string): (boolean, string?)
	local data = DataService.getPlayerData(userId) :: any
	if not data then return false, "Player data not found" end
	data.MachineUpgrades = data.MachineUpgrades or {}
	local level = data.MachineUpgrades[machineId] or 0
	local cost = MachineConfig.getUpgradeCost(level)
	if not cost then return false, "Already at max level" end
	if data.Money < cost then return false, "Insufficient funds" end

	data.Money -= cost
	data.MachineUpgrades[machineId] = level + 1

	local player = Players:GetPlayerByUserId(userId)
	local remote = getMoneyRemote()
	if player and remote then
		remote:FireClient(player, data.Money)
	end
	return true, nil
end

--- Buys the second DNA Extractor slot (only once the extractor's speed is maxed) and
--- rebuilds the machine with two tanks.
function UnlockService.buyDualExtractor(userId: number): (boolean, string?)
	local data = DataService.getPlayerData(userId) :: any
	if not data then return false, "Player data not found" end
	data.MachineUpgrades = data.MachineUpgrades or {}
	if MachineConfig.getExtractorSlots(data) >= 2 then return false, "Already owned" end
	if MachineConfig.getUpgradeCost(data.MachineUpgrades.DNA_EXTRACTOR or 0) then
		return false, "Max the DNA Extractor's speed first"
	end
	local cost = MachineConfig.DualExtractorCost
	if data.Money < cost then return false, "Insufficient funds" end

	data.Money -= cost
	data.MachineUpgrades[MachineConfig.DualExtractorKey] = 2

	local player = Players:GetPlayerByUserId(userId)
	local remote = getMoneyRemote()
	if player and remote then
		remote:FireClient(player, data.Money)
	end
	require(ServerScriptService.Services.DNAExtractorService).onSlotsChanged(userId)
	return true, nil
end

-- Physical upgrade button: a small console next to each machine with a big round button
-- the player clicks (or taps). The price and level are painted on the console's front.
local BUTTON_GREEN = Color3.fromRGB(70, 215, 100)
local BUTTON_RED = Color3.fromRGB(225, 85, 70)
local BUTTON_GREY = Color3.fromRGB(120, 124, 130)
local CONSOLE_COLOR = Color3.fromRGB(46, 54, 64)
local TRIM_COLOR = Color3.fromRGB(255, 196, 60)

type ButtonParts = {
	Model: Model,
	Button: BasePart,
	Title: TextLabel,
	Price: TextLabel,
	Detail: TextLabel,
	Rest: CFrame,
}

local machineButtons: { [Instance]: ButtonParts } = {}

local function newPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function newLabel(parent: Instance, name: string, pos: UDim2, size: UDim2, font: Enum.Font, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position = pos
	label.Size = size
	label.Font = font
	label.TextScaled = true
	label.TextColor3 = color
	label.Parent = parent
	return label
end

--- Where the console goes: in front of the machine (towards the plot's spawn pad),
--- at its right-hand corner, facing the player.
local function consoleFrame(machine: Model): CFrame
	local center, size = machine:GetBoundingBox()
	local plot = machine:FindFirstAncestorWhichIsA("Model")
	while plot and plot:GetAttribute("PlotID") == nil do
		plot = plot.Parent and plot.Parent:FindFirstAncestorWhichIsA("Model")
	end
	local pad = if plot then plot:FindFirstChild("SpawnPad") else nil
	local pivot = machine:GetPivot()

	-- The machine's own front: code-built machines (MapBuild.DNAExtractorModel /
	-- IncubatorModel) face their pivot's LookVector; others are picked by the axis
	-- closest to the plot's front (plot centre → pad).
	local codeBuilt = machine:FindFirstChild("Console") ~= nil
	local toPad = if codeBuilt then pivot.LookVector
		elseif pad and pad:IsA("BasePart") and plot
		then (pad.Position - plot:GetPivot().Position) * Vector3.new(1, 0, 1)
		else pivot.LookVector
	local axes = { pivot.LookVector, -pivot.LookVector, pivot.RightVector, -pivot.RightVector }
	local front, best = axes[1], -math.huge
	for _, axis in axes do
		local flat = (axis * Vector3.new(1, 0, 1)).Unit
		local d = flat:Dot(toPad.Unit)
		if d > best then
			front, best = flat, d
		end
	end
	local right = front:Cross(Vector3.yAxis).Unit
	local local_ = pivot:VectorToObjectSpace(front)
	local depth = if math.abs(local_.X) > math.abs(local_.Z) then size.X else size.Z
	local width = if math.abs(local_.X) > math.abs(local_.Z) then size.Z else size.X

	local floorY = center.Position.Y - size.Y / 2
	-- Code-built machines stand side by side: keep the console in front of their own span.
	local sideways = if codeBuilt then width / 2 - 1.4 else width / 2 + 0.4
	local spot = center.Position + front * (depth / 2 + (if codeBuilt then 1.2 else 1.6)) - right * sideways
	spot = Vector3.new(spot.X, floorY, spot.Z)
	-- Faces the player: its front (−Z) looks away from the machine.
	return CFrame.lookAt(spot, spot + front)
end

local function buildButton(machine: Model): ButtonParts
	local model = Instance.new("Model")
	model.Name = "UpgradeButton"
	local base = consoleFrame(machine)

	local H = 3
	local console = newPart(model, "Console", Vector3.new(2.2, H, 1.4), base * CFrame.new(0, H / 2, 0), CONSOLE_COLOR, Enum.Material.Metal)
	newPart(model, "Trim", Vector3.new(2.3, 0.2, 1.5), base * CFrame.new(0, H + 0.1, 0), TRIM_COLOR)
	newPart(model, "Foot", Vector3.new(2.5, 0.25, 1.7), base * CFrame.new(0, 0.125, 0), CONSOLE_COLOR, Enum.Material.Metal)

	-- Round button lying on top (cylinders run along X, so turn it upright).
	local bezel = newPart(model, "Bezel", Vector3.new(0.2, 1.6, 1.6), base * CFrame.new(0, H + 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(30, 34, 40), Enum.Material.Metal)
	bezel.Shape = Enum.PartType.Cylinder
	local rest = base * CFrame.new(0, H + 0.52, 0) * CFrame.Angles(0, 0, math.rad(90))
	local button = newPart(model, "Button", Vector3.new(0.35, 1.25, 1.25), rest, BUTTON_GREEN, Enum.Material.Neon)
	button.Shape = Enum.PartType.Cylinder

	-- Price and level painted on the front face.
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Label"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.2
	gui.Parent = console
	local title = newLabel(gui, "Title", UDim2.fromScale(0.08, 0.08), UDim2.fromScale(0.84, 0.2), Enum.Font.GothamBlack, TRIM_COLOR)
	title.Text = "SPEED UP"
	local price = newLabel(gui, "Price", UDim2.fromScale(0.06, 0.32), UDim2.fromScale(0.88, 0.32), Enum.Font.FredokaOne, BUTTON_GREEN)
	local detail = newLabel(gui, "Detail", UDim2.fromScale(0.08, 0.7), UDim2.fromScale(0.84, 0.2), Enum.Font.GothamBold, Color3.fromRGB(235, 240, 245))

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = d.Name == "Console" or d.Name == "Foot"
			d.CanQuery = true
		end
	end

	local click = Instance.new("ClickDetector")
	click.MaxActivationDistance = REACH
	click.Parent = model
	model.PrimaryPart = console
	CollectionService:AddTag(model, "UpgradeButton")
	model.Parent = machine

	return { Model = model, Button = button, Title = title, Price = price, Detail = detail, Rest = rest }
end

local function refreshMachineButton(machine: Instance, ui: ButtonParts)
	local info = MACHINES[machine:GetAttribute("MachineTag") :: string]
	if not info then return end
	local owner = PlotService.getOwnerOf(machine)
	local data = if owner then DataService.getPlayerData(owner) :: any else nil
	local level = if data and data.MachineUpgrades then (data.MachineUpgrades[info.MachineID] or 0) else 0
	local cost = MachineConfig.getUpgradeCost(level)
	ui.Title.Text = "SPEED UP"
	-- DNA Extractor at max speed: the console sells the second fossil slot
	if not cost and info.MachineID == "DNA_EXTRACTOR" then
		if MachineConfig.getExtractorSlots(data) < 2 then
			local canPay = data ~= nil and data.Money >= MachineConfig.DualExtractorCost
			local color = if canPay then BUTTON_GREEN else BUTTON_RED
			ui.Title.Text = "2 SLOTS"
			ui.Price.Text = "$" .. MachineConfig.DualExtractorCost
			ui.Price.TextColor3 = color
			ui.Button.Color = color
			ui.Detail.Text = "Dual Extractor · 2 fossils"
		else
			ui.Title.Text = "DUAL"
			ui.Price.Text = "MAX"
			ui.Price.TextColor3 = BUTTON_GREY
			ui.Button.Color = BUTTON_GREY
			ui.Detail.Text = string.format("Lv %d · %ds · 2 slots", level, MachineConfig.Upgrades.FastestTime)
		end
		ui.Model:SetAttribute("Level", level)
		return
	end
	if cost then
		local machineInfo = MachineConfig.getMachine(info.MachineID)
		local base = if machineInfo then machineInfo.BaseProcessingTime else 15
		local now = MachineConfig.getUpgradedTime(base, level)
		local nextTime = MachineConfig.getUpgradedTime(base, level + 1)
		local canPay = data ~= nil and data.Money >= cost
		local color = if canPay then BUTTON_GREEN else BUTTON_RED
		ui.Price.Text = "$" .. cost
		ui.Price.TextColor3 = color
		ui.Button.Color = color
		ui.Detail.Text = string.format("Lv %d → %d · %ds → %ds", level, level + 1, now, nextTime)
	else
		ui.Price.Text = "MAX"
		ui.Price.TextColor3 = BUTTON_GREY
		ui.Button.Color = BUTTON_GREY
		ui.Detail.Text = string.format("Lv %d · %ds (fastest)", level, MachineConfig.Upgrades.FastestTime)
	end
	ui.Model:SetAttribute("Level", level)
end

local function pressAnimation(ui: ButtonParts)
	ui.Button.CFrame = ui.Rest * CFrame.new(-0.15, 0, 0)
	task.delay(0.15, function()
		ui.Button.CFrame = ui.Rest
	end)
end

local busy: { [Player]: boolean } = {}

--- A press of a machine's upgrade button, from its ClickDetector or (while the player
--- holds a tool, which keeps ClickDetectors from firing) from RequestMachineUpgrade.
local function pressButton(player: Player, machine: Instance)
	local ui = machineButtons[machine]
	local info = MACHINES[machine:GetAttribute("MachineTag") :: string]
	if not ui or not info or busy[player] then return end
	busy[player] = true
	task.delay(0.3, function()
		busy[player] = nil
	end)

	local _, reason = PlotService.validateInteraction(player.UserId, machine, machine:GetAttribute("MachineTag"), REACH)
	if reason then
		feedback(player, false, "Can't upgrade", reason)
		return
	end
	pressAnimation(ui)
	-- Max speed DNA Extractor: the press buys the Dual DNA Extractor instead
	local data = DataService.getPlayerData(player.UserId) :: any
	local level = if data and data.MachineUpgrades then (data.MachineUpgrades[info.MachineID] or 0) else 0
	if info.MachineID == "DNA_EXTRACTOR" and not MachineConfig.getUpgradeCost(level) then
		local ok, why = UnlockService.buyDualExtractor(player.UserId)
		feedback(player, ok, if ok then "Dual DNA Extractor unlocked!" else "Can't buy", why)
		if ok then return end -- the machine (and this console) is rebuilt
		refreshMachineButton(machine, ui)
		return
	end
	local ok, why = UnlockService.upgradeMachine(player.UserId, info.MachineID)
	feedback(player, ok, if ok then info.Name .. " upgraded!" else "Can't upgrade", why)
	refreshMachineButton(machine, ui)
end

local function setupMachine(machine: Instance, tag: string)
	if machineButtons[machine] or not machine:IsDescendantOf(workspace) or not machine:IsA("Model") then return end
	machine:SetAttribute("MachineTag", tag)
	local ui = buildButton(machine)
	machineButtons[machine] = ui
	refreshMachineButton(machine, ui)

	local detector = ui.Model:FindFirstChildOfClass("ClickDetector") :: ClickDetector
	detector.MouseClick:Connect(function(player: Player)
		pressButton(player, machine)
	end)

	machine.AncestryChanged:Connect(function()
		if not machine:IsDescendantOf(workspace) then
			machineButtons[machine] = nil
		end
	end)
end

-------------------------------------------------------------------------
-- ZONES — a force-field barrier around every locked dig zone, with an unlock
-- console in front (facing the beginner camp). Built once for everyone in
-- Workspace.ZoneBarriers (DigZones only holds the spots). The parts do not
-- collide on the server; client ZoneBarrierController makes them solid and
-- visible only for players who have not unlocked that zone yet, and colours the
-- console from the player's Money / Level / UnlockedZones attributes.
-------------------------------------------------------------------------

local BARRIER_SEGMENTS = 64 -- the ring now encloses the whole zone (radius ≈ 30)
local BARRIER_HEIGHT = 9
local BARRIER_MARGIN = 3 -- studs between the outermost mound/sign and the ring
local ZONE_COLORS: { [string]: Color3 } = {
	DESERT_CANYON = Color3.fromRGB(255, 170, 70),
	FROZEN_TUNDRA = Color3.fromRGB(120, 210, 255),
	VOLCANIC_RIDGE = Color3.fromRGB(255, 90, 60),
}

local unlockButtons: { [Instance]: string } = {} -- console model → ZoneID

--- Mirrors what the barrier consoles need on each player (read by ZoneBarrierController).
local function refreshPlayerAttributes()
	for _, player in Players:GetPlayers() do
		local data = DataService.getPlayerData(player.UserId) :: any
		if data then
			player:SetAttribute("Money", data.Money)
			player:SetAttribute("Level", data.Level)
			player:SetAttribute("UnlockedZones", table.concat(data.UnlockedZones or {}, ","))
		end
	end
end

local function pressUnlock(player: Player, console: Instance)
	local zoneId = unlockButtons[console]
	local zone = if zoneId then ZoneConfig.getZone(zoneId) else nil
	if not zone or busy[player] then return end
	busy[player] = true
	task.delay(0.3, function()
		busy[player] = nil
	end)

	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local consolePart = (console :: Model).PrimaryPart
	if not root or not consolePart or (root.Position - consolePart.Position).Magnitude > REACH + 4 then
		feedback(player, false, "Can't unlock", "Too far away")
		return
	end

	local button = console:FindFirstChild("Button") :: BasePart?
	if button then
		local rest = button.CFrame
		button.CFrame = rest * CFrame.new(-0.15, 0, 0)
		task.delay(0.15, function()
			button.CFrame = rest
		end)
	end
	local ok, why = ProgressionService.unlockZone(player.UserId, zoneId :: string)
	if ok then
		refreshPlayerAttributes()
	end
	feedback(player, ok, if ok then zone.Name .. " unlocked!" else "Can't unlock", why)
end

local function buildBarrier(folder: Instance, spot: Instance, zone: ZoneConfig.ZoneInfo, campCenter: Vector3)
	-- The ring is centred on the spot's pivot and encloses the whole dig area: every
	-- dirt mound slot and the sign. MapBuild stores that radius in AreaRadius, since at
	-- runtime most slots wait in ServerStorage (MoundService); else measure the spot.
	local pivot = spot:GetPivot().Position
	local floorY = pivot.Y - 0.4
	local c = Vector3.new(pivot.X, floorY, pivot.Z)
	local reach = spot:GetAttribute("AreaRadius")
	if typeof(reach) ~= "number" then
		reach = 4
		for _, p in (if spot:IsA("BasePart") then { spot } else spot:GetDescendants()) do
			if p:IsA("BasePart") then
				local flat = (p.Position - c) * Vector3.new(1, 0, 1)
				reach = math.max(reach, flat.Magnitude + math.max(p.Size.X, p.Size.Z) / 2)
			end
		end
	end
	local radius = reach + BARRIER_MARGIN
	local color = ZONE_COLORS[zone.ZoneID] or Color3.fromRGB(255, 200, 80)

	-- Panels follow the terrain (zones are not flat), sinking a little into it.
	local groundParams = RaycastParams.new()
	groundParams.FilterType = Enum.RaycastFilterType.Include
	groundParams.FilterDescendantsInstances = { workspace.Terrain }
	local function groundY(x: number, z: number): number
		local hit = workspace:Raycast(Vector3.new(x, floorY + 40, z), Vector3.new(0, -80, 0), groundParams)
		return if hit then hit.Position.Y - 0.6 else floorY
	end

	local model = Instance.new("Model")
	model.Name = zone.ZoneID .. "Barrier"
	model:SetAttribute("ZoneID", zone.ZoneID)

	-- Force-field ring
	local wall = Instance.new("Model")
	wall.Name = "Wall"
	wall.Parent = model
	local segWidth = 2 * math.pi * radius / BARRIER_SEGMENTS + 0.15
	for i = 1, BARRIER_SEGMENTS do
		local a = (i - 0.5) / BARRIER_SEGMENTS * math.pi * 2
		local x, z = c.X + math.cos(a) * radius, c.Z + math.sin(a) * radius
		local y = groundY(x, z)
		local pos = Vector3.new(x, y + BARRIER_HEIGHT / 2, z)
		local panel = newPart(wall, "Panel", Vector3.new(segWidth, BARRIER_HEIGHT, 0.4), CFrame.lookAt(pos, Vector3.new(c.X, pos.Y, c.Z)), color, Enum.Material.ForceField)
		panel.Transparency = 0.2
		if i % 4 == 0 then
			local post = newPart(wall, "Post", Vector3.new(0.8, BARRIER_HEIGHT + 0.6, 0.8), CFrame.new(x, y + (BARRIER_HEIGHT + 0.6) / 2, z), CONSOLE_COLOR, Enum.Material.Metal)
			newPart(wall, "PostLight", Vector3.new(1, 0.4, 1), post.CFrame * CFrame.new(0, (BARRIER_HEIGHT + 0.6) / 2 + 0.2, 0), color, Enum.Material.Neon)
		end
	end

	-- Unlock console just outside the ring, facing the camp
	local toCamp = (campCenter - c) * Vector3.new(1, 0, 1)
	local front = if toCamp.Magnitude > 1 then toCamp.Unit else Vector3.new(0, 0, -1)
	local spotPos = c + front * (radius + 2.2)
	spotPos = Vector3.new(spotPos.X, groundY(spotPos.X, spotPos.Z) + 0.6, spotPos.Z)
	local base = CFrame.lookAt(spotPos, spotPos + front)

	local console = Instance.new("Model")
	console.Name = "UnlockConsole"
	local H = 3.4
	local body = newPart(console, "Console", Vector3.new(3, H, 1.6), base * CFrame.new(0, H / 2, 0), CONSOLE_COLOR, Enum.Material.Metal)
	newPart(console, "Trim", Vector3.new(3.1, 0.2, 1.7), base * CFrame.new(0, H + 0.1, 0), color)
	newPart(console, "Foot", Vector3.new(3.4, 0.25, 1.9), base * CFrame.new(0, 0.125, 0), CONSOLE_COLOR, Enum.Material.Metal)
	local bezel = newPart(console, "Bezel", Vector3.new(0.2, 1.8, 1.8), base * CFrame.new(0, H + 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(30, 34, 40), Enum.Material.Metal)
	bezel.Shape = Enum.PartType.Cylinder
	local button = newPart(console, "Button", Vector3.new(0.35, 1.45, 1.45), base * CFrame.new(0, H + 0.52, 0) * CFrame.Angles(0, 0, math.rad(90)), BUTTON_GREEN, Enum.Material.Neon)
	button.Shape = Enum.PartType.Cylinder

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Label"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.2
	gui.Parent = body
	local title = newLabel(gui, "Title", UDim2.fromScale(0.06, 0.06), UDim2.fromScale(0.88, 0.16), Enum.Font.GothamBlack, color)
	title.Text = "UNLOCK"
	local name = newLabel(gui, "ZoneName", UDim2.fromScale(0.06, 0.23), UDim2.fromScale(0.88, 0.14), Enum.Font.GothamBold, Color3.fromRGB(235, 240, 245))
	name.Text = zone.Name
	local price = newLabel(gui, "Price", UDim2.fromScale(0.06, 0.4), UDim2.fromScale(0.88, 0.3), Enum.Font.FredokaOne, BUTTON_GREEN)
	price.Text = "$" .. zone.UnlockCost
	local detail = newLabel(gui, "Detail", UDim2.fromScale(0.08, 0.73), UDim2.fromScale(0.84, 0.14), Enum.Font.GothamBold, Color3.fromRGB(235, 240, 245))
	detail.Text = string.format("Level %d", zone.RequiredLevel)

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false -- solid only on the clients of players who have not unlocked it
		end
	end
	for _, d in console:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = d.Name == "Console" or d.Name == "Foot"
		end
	end

	local click = Instance.new("ClickDetector")
	click.MaxActivationDistance = REACH
	click.Parent = console
	console.PrimaryPart = body
	console:SetAttribute("ZoneID", zone.ZoneID)
	console:SetAttribute("UnlockCost", zone.UnlockCost)
	console:SetAttribute("RequiredLevel", zone.RequiredLevel)
	console.Parent = model
	CollectionService:AddTag(console, "UnlockButton")
	unlockButtons[console] = zone.ZoneID
	click.MouseClick:Connect(function(player: Player)
		pressUnlock(player, console)
	end)

	CollectionService:AddTag(model, "ZoneBarrier")
	model.Parent = folder
end

local function setupZoneBarriers()
	local zones = workspace:FindFirstChild("DigZones")
	if not zones then return end
	local folder = workspace:FindFirstChild("ZoneBarriers")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ZoneBarriers"
		folder.Parent = workspace
	end

	-- The beginner camp, where the consoles face.
	local campCenter = Vector3.new(0, 0, 0)
	for _, spot in zones:GetChildren() do
		if spot:GetAttribute("ZoneID") == "BEGINNER_SITE" then
			campCenter = spot:GetPivot().Position
		end
	end

	for _, spot in zones:GetChildren() do
		local zoneId = spot:GetAttribute("ZoneID")
		if typeof(zoneId) ~= "string" then
			-- Models may keep the attribute on a child part
			for _, d in spot:GetDescendants() do
				local id = d:GetAttribute("ZoneID")
				if typeof(id) == "string" then
					zoneId = id
					break
				end
			end
		end
		local zone = if typeof(zoneId) == "string" then ZoneConfig.getZone(zoneId) else nil
		if zone and zone.UnlockCost > 0 and not folder:FindFirstChild(zone.ZoneID .. "Barrier") then
			buildBarrier(folder, spot, zone, campCenter)
		end
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function UnlockService.init()
	DataService = require(ServerScriptService.Services.DataService)
	PlotService = require(ServerScriptService.Services.PlotService)
	ProgressionService = require(ServerScriptService.Services.ProgressionService)
	QuestService = require(ServerScriptService.Services.QuestService)

	for tag in MACHINES do
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(machine)
			setupMachine(machine, tag)
		end)
		for _, machine in CollectionService:GetTagged(tag) do
			setupMachine(machine, tag)
		end
	end

	setupZoneBarriers()

	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local unlockRemote = if remotes then remotes:WaitForChild("RequestZoneUnlock", 5) else nil
	if unlockRemote and unlockRemote:IsA("RemoteEvent") then
		unlockRemote.OnServerEvent:Connect(function(player: Player, console: any)
			if typeof(console) == "Instance" and unlockButtons[console] then
				pressUnlock(player, console)
			end
		end)
	end
	local upgradeRemote = if remotes then remotes:WaitForChild("RequestMachineUpgrade", 5) else nil
	if upgradeRemote and upgradeRemote:IsA("RemoteEvent") then
		upgradeRemote.OnServerEvent:Connect(function(player: Player, button: any)
			if typeof(button) ~= "Instance" or not CollectionService:HasTag(button, "UpgradeButton") then return end
			local machine = button.Parent
			if machine then
				pressButton(player, machine)
			end
		end)
	end

	-- Keep prices and levels current for whoever owns each plot.
	task.spawn(function()
		while true do
			task.wait(1)
			for machine, ui in machineButtons do
				refreshMachineButton(machine, ui)
			end
			refreshPlayerAttributes()
		end
	end)

	print("[UnlockService] Initialized.")
end

return UnlockService
