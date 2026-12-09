--!strict
--[[
	UnlockService
	In-world purchases for the progression that had no interface:
	  - Machine speed upgrades: a physical console with a round button next to the DNA
	    Extractor and Incubator of each plot, clicked or tapped (ClickDetector, tag
	    UpgradeButton; MachineConfig.Upgrades, each level cuts the processing time).
	  - Zone unlocks: a prompt (key R) on every locked excavation zone
	    (ProgressionService.unlockZone).
	Button labels are refreshed every second for the plot's owner. Every purchase is
	validated on the server; the result is shown with QuestService.notice.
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

local PROMPT_KEY = Enum.KeyCode.R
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

local function anchorPart(inst: Instance): BasePart?
	if inst:IsA("BasePart") then return inst end
	if inst:IsA("Model") then
		return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function makePrompt(parent: BasePart, name: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.KeyboardKeyCode = PROMPT_KEY
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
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

	-- Pick the machine's own horizontal axis closest to the plot's front (plot centre → pad):
	-- all machines stand in a row facing the pad.
	local toPad = if pad and pad:IsA("BasePart") and plot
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
	local spot = center.Position + front * (depth / 2 + 1.6) - right * (width / 2 + 0.4)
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

	return { Model = model, Button = button, Price = price, Detail = detail, Rest = rest }
end

local function refreshMachineButton(machine: Instance, ui: ButtonParts)
	local info = MACHINES[machine:GetAttribute("MachineTag") :: string]
	if not info then return end
	local owner = PlotService.getOwnerOf(machine)
	local data = if owner then DataService.getPlayerData(owner) :: any else nil
	local level = if data and data.MachineUpgrades then (data.MachineUpgrades[info.MachineID] or 0) else 0
	local cost = MachineConfig.getUpgradeCost(level)
	if cost then
		local now = MachineConfig.Upgrades.TimeMultipliers[level + 1]
		local nextMult = MachineConfig.Upgrades.TimeMultipliers[level + 2]
		local canPay = data ~= nil and data.Money >= cost
		local color = if canPay then BUTTON_GREEN else BUTTON_RED
		ui.Price.Text = "$" .. cost
		ui.Price.TextColor3 = color
		ui.Button.Color = color
		ui.Detail.Text = string.format("Lv %d → %d · -%d%%", level, level + 1, math.floor((1 - nextMult / now) * 100 + 0.5))
	else
		ui.Price.Text = "MAX"
		ui.Price.TextColor3 = BUTTON_GREY
		ui.Button.Color = BUTTON_GREY
		ui.Detail.Text = string.format("Lv %d · fastest", level)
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
-- ZONES
-------------------------------------------------------------------------

local function setupZonePrompts()
	local zones = workspace:FindFirstChild("DigZones")
	if not zones then return end
	for _, spot in zones:GetChildren() do
		local zoneId = spot:GetAttribute("ZoneID")
		if typeof(zoneId) ~= "string" then
			-- Models keep the attribute on a child part
			for _, d in spot:GetDescendants() do
				local id = d:GetAttribute("ZoneID")
				if typeof(id) == "string" then
					zoneId = id
					break
				end
			end
		end
		local zone = if typeof(zoneId) == "string" then ZoneConfig.getZone(zoneId) else nil
		local digPrompt = spot:FindFirstChildWhichIsA("ProximityPrompt", true)
		local part = if digPrompt and digPrompt.Parent and digPrompt.Parent:IsA("BasePart") then digPrompt.Parent else anchorPart(spot)
		if zone and zone.UnlockCost > 0 and part and not part:FindFirstChild("UnlockPrompt") then
			local prompt = makePrompt(part :: BasePart, "UnlockPrompt")
			prompt.ObjectText = string.format("%s · Level %d", zone.Name, zone.RequiredLevel)
			prompt.ActionText = string.format("Unlock $%d", zone.UnlockCost)
			local zoneKey = zoneId :: string
			prompt.Triggered:Connect(function(player: Player)
				local ok, why = ProgressionService.unlockZone(player.UserId, zoneKey)
				feedback(player, ok, if ok then zone.Name .. " unlocked!" else "Can't unlock", why)
			end)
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

	setupZonePrompts()

	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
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
		end
	end)

	print("[UnlockService] Initialized.")
end

return UnlockService
