--!strict
--[[
	UnlockService
	In-world purchase prompts (key R) for the progression that had no interface:
	  - Machine speed upgrades: on the DNA Extractor and Incubator of each plot
	    (MachineConfig.Upgrades; each level cuts the processing time).
	  - Zone unlocks: on every locked excavation zone (ProgressionService.unlockZone).
	Prompt texts are refreshed every second for the plot's owner. Every purchase is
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

local machinePrompts: { [Instance]: ProximityPrompt } = {}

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
	prompt.UIOffset = Vector2.new(0, 60) -- below the machine's other prompts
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

local function refreshMachinePrompt(machine: Instance, prompt: ProximityPrompt)
	local info = MACHINES[machine:GetAttribute("MachineTag") :: string]
	if not info then return end
	local owner = PlotService.getOwnerOf(machine)
	local data = if owner then DataService.getPlayerData(owner) :: any else nil
	local level = if data and data.MachineUpgrades then (data.MachineUpgrades[info.MachineID] or 0) else 0
	local cost = MachineConfig.getUpgradeCost(level)
	prompt.ObjectText = string.format("%s · Speed Lv %d", info.Name, level)
	if cost then
		local now = MachineConfig.Upgrades.TimeMultipliers[level + 1]
		local nextMult = MachineConfig.Upgrades.TimeMultipliers[level + 2]
		prompt.ActionText = string.format("Upgrade $%d (-%d%% time)", cost, math.floor((1 - nextMult / now) * 100 + 0.5))
		prompt.Enabled = true
	else
		prompt.ActionText = "Max speed"
		prompt.Enabled = false
	end
end

local function setupMachine(machine: Instance, tag: string)
	if machinePrompts[machine] or not machine:IsDescendantOf(workspace) then return end
	local part = anchorPart(machine)
	if not part then return end
	machine:SetAttribute("MachineTag", tag)
	local prompt = makePrompt(part, "UpgradePrompt")
	machinePrompts[machine] = prompt
	refreshMachinePrompt(machine, prompt)

	prompt.Triggered:Connect(function(player: Player)
		local info = MACHINES[tag]
		local _, reason = PlotService.validateInteraction(player.UserId, machine, tag, REACH)
		if reason then
			feedback(player, false, "Can't upgrade", reason)
			return
		end
		local ok, why = UnlockService.upgradeMachine(player.UserId, info.MachineID)
		feedback(player, ok, if ok then info.Name .. " upgraded!" else "Can't upgrade", why)
		refreshMachinePrompt(machine, prompt)
	end)

	machine.AncestryChanged:Connect(function()
		if not machine:IsDescendantOf(workspace) then
			machinePrompts[machine] = nil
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
			prompt.UIOffset = Vector2.new(0, 0)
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

	-- Keep prices and levels current for whoever owns each plot.
	task.spawn(function()
		while true do
			task.wait(1)
			for machine, prompt in machinePrompts do
				refreshMachinePrompt(machine, prompt)
			end
		end
	end)

	print("[UnlockService] Initialized.")
end

return UnlockService
