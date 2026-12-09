--!strict
--[[
	IncubatorService
	Authoritative server service for the Dinosaur Incubator machine.

	State Machine (per player):
	  Idle → (insertItem) → Processing → (timer completes / forceComplete) → Auto-collect to Inventory → Idle

	Key Rules (from PROJECT_CONTEXT.txt §8 & §28):
	  1. Only DNA items are accepted.
	  2. The DNA item is consumed from carrying state and inventory on insertion.
	  3. AutoCollectOutput = true: When incubation finishes, the dinosaur is automatically
	     added directly to the player's inventory (no manual collection step required).
	  4. The machine resets to Idle immediately after auto-collecting.
	  5. Machine must be Idle before accepting a new DNA item.
	  6. Awards EconomyConfig.XPPerIncubation upon successful incubation.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")

-- Shared modules & configs
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local MachineConfig = require(ReplicatedStorage.Configurations.MachineConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local IncubatorService = {}

-- Service dependencies (injected in init)
local DataService = nil
local InventoryService = nil
local CarryingService = nil
local PlotService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local requestUseMachineRemote: RemoteEvent? = nil
local machineStateUpdatedRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil

-- Constants
local MACHINE_ID = "INCUBATOR"
local MAX_INTERACTION_DISTANCE = 16
local MACHINE_TAG = "Incubator"

-- Machine state lives in PlayerData.MachineStates[MACHINE_ID] so it is saved
-- and restored on rejoin (StartTime uses os.time(), valid across servers).
export type IncubatorState = Types.MachineStateData

-- Active processing timers (runtime only): UserId → thread
local processingTasks: { [number]: thread } = {}

-------------------------------------------------------------------------
-- INTERNAL HELPERS
-------------------------------------------------------------------------

local function getDefaultState(): IncubatorState
	return { State = MachineConfig.States.Idle }
end

--- Returns the player's persisted machine state (a detached default if data isn't loaded).
local function getState(userId: number): IncubatorState
	local data = DataService and DataService.getPlayerData(userId)
	if not data then
		return getDefaultState()
	end
	local state = data.MachineStates[MACHINE_ID]
	if not state then
		state = getDefaultState()
		data.MachineStates[MACHINE_ID] = state
	end
	return state
end

local function setState(userId: number, state: IncubatorState)
	local data = DataService and DataService.getPlayerData(userId)
	if data then
		data.MachineStates[MACHINE_ID] = state
	end
end

local function cancelTimer(userId: number)
	if processingTasks[userId] then
		task.cancel(processingTasks[userId])
		processingTasks[userId] = nil
	end
end

local function fireStateUpdate(userId: number, completedDino: Types.ItemData?)
	-- Timer bar above the Incubator in the plot (MachineStatusController on the client)
	if PlotService then
		PlotService.setMachineStatus(userId, "Incubator", getState(userId))
		-- MapBuild.IncubatorModel: the ring under the nest glows amber and sparkles while incubating
		local machine = PlotService.findStructure(userId, "Incubator")
		local core = if machine then machine:FindFirstChild("IncubatorCore", true) else nil
		if core and core:IsA("BasePart") then
			local busy = getState(userId).State == MachineConfig.States.Processing
			core.Color = if busy then Color3.fromRGB(255, 170, 60) else Color3.fromRGB(120, 95, 60)
			local warmth = core:FindFirstChild("EggWarmth")
			if warmth and warmth:IsA("ParticleEmitter") then
				warmth.Enabled = busy
			end
		end
	end

	if not machineStateUpdatedRemote then return end
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	local state = getState(userId)
	machineStateUpdatedRemote:FireClient(player, {
		MachineID = MACHINE_ID,
		State = state.State,
		InputDinosaurID = state.InputDinosaurID,
		InputRarity = state.InputRarity,
		StartTime = state.StartTime,
		ProcessingTime = state.ProcessingTime or MachineConfig.Machines[MACHINE_ID].BaseProcessingTime,
		HasOutput = false,
		CompletedDinosaurID = if completedDino then completedDino.DinosaurID else nil,
		CompletedDinosaurName = if completedDino then ItemUtils.getDisplayName(completedDino) else nil,
	})
end

local function fireXPUpdate(userId: number, data: Types.PlayerData)
	data.XP += require(ReplicatedStorage.Configurations.UpgradeConfig).scaleXP(data, EconomyConfig.XPPerIncubation)
	data.Statistics.TotalDinosaursIncubated += 1
	-- level first: also when the player is not in the server (offline incubation)
	local leveled = EconomyConfig.syncLevel(data)

	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	if xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, data.XP)
	end
	if leveled then
		if levelUpdatedRemote then
			levelUpdatedRemote:FireClient(player, data.Level)
		end
		print(string.format("[IncubatorService] Player %d leveled up to Level %d!", userId, data.Level))
	end
end

-------------------------------------------------------------------------
-- PUBLIC API — MACHINE STATE
-------------------------------------------------------------------------

--- Returns the current IncubatorState for a player.
function IncubatorService.getMachineState(userId: number): IncubatorState
	return getState(userId)
end

--- (TEST HELPER) Wipes the machine back to Idle, discarding anything inside it.
function IncubatorService.resetMachine(userId: number)
	cancelTimer(userId)
	setState(userId, getDefaultState())
end

--- Completes processing: creates the dinosaur, adds it to inventory, awards XP, and resets to Idle.
function IncubatorService.completeProcessing(userId: number): (boolean, any)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then
		return false, "Machine is not processing"
	end

	-- Cancel any scheduled task
	cancelTimer(userId)

	-- Build DNA representation to generate dinosaur
	local dnaProxy: Types.ItemData = {
		ItemUID = state.InputItemUID or ItemUtils.generateUID(),
		ItemType = "DNA",
		ConfigID = (state.InputDinosaurID or "TREX") .. "_DNA",
		DinosaurID = state.InputDinosaurID or "TREX",
		Rarity = state.InputRarity or "Common",
		Quality = state.InputQuality or 80,
		IsCleaned = false,
		ObtainedAt = os.time(),
		SizeTier = state.InputSizeTier,
		SkinTier = state.InputSkinTier,
	}

	local dinoItem = ItemUtils.createDinosaurItem(dnaProxy)
	if not dinoItem then
		-- Keep the machine Processing so the DNA is not silently destroyed.
		warn("[IncubatorService] Failed to create Dinosaur item for player", userId)
		return false, "Failed to create dinosaur item"
	end

	-- Auto-collect to inventory
	local added = InventoryService.addItem(userId, dinoItem)
	if not added then
		warn("[IncubatorService] Failed to add incubated dinosaur to inventory for player", userId)
		return false, "Failed to add dinosaur to inventory"
	end

	-- Award XP & update stats
	local data = DataService.getPlayerData(userId)
	if data then
		fireXPUpdate(userId, data)
	end

	-- Reset machine to Idle
	setState(userId, getDefaultState())
	fireStateUpdate(userId, dinoItem)

	print(string.format("[IncubatorService] Player %d successfully incubated %s (%s, UID: %s)",
		userId, dinoItem.DinosaurID, dinoItem.Rarity, dinoItem.ItemUID))

	return true, dinoItem
end

--- Starts (or resumes) the completion timer for a Processing incubator.
local function scheduleCompletion(userId: number)
	cancelTimer(userId)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then return end

	local duration = state.ProcessingTime or MachineConfig.Machines[MACHINE_ID].BaseProcessingTime
	local remaining = (state.StartTime or os.time()) + duration - os.time()

	if remaining <= 0 then
		IncubatorService.completeProcessing(userId)
	else
		processingTasks[userId] = task.delay(remaining, function()
			processingTasks[userId] = nil
			IncubatorService.completeProcessing(userId)
		end)
	end
end

--- TEST HOOK: Forces incubation to complete immediately, bypassing the timer.
-- Safe no-op if the machine is not currently Processing.
function IncubatorService.forceCompleteProcessing(userId: number)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then
		return
	end
	IncubatorService.completeProcessing(userId)
end

-------------------------------------------------------------------------
-- PUBLIC API — GAMEPLAY OPERATIONS
-------------------------------------------------------------------------

--- Validates and inserts the player's currently carried DNA into the Dinosaur Incubator.
function IncubatorService.insertItem(userId: number, machine: Instance?): (boolean, string?)
	if not CarryingService or not InventoryService or not DataService then
		return false, "Services unavailable"
	end

	-- 1. Validate that the player is carrying an item
	local item = CarryingService.getCarriedItem(userId)
	if not item then
		return false, "No item is being carried"
	end

	-- 2. Validate item compatibility with Dinosaur Incubator
	if not ItemUtils.isCompatibleWithMachine(item, MACHINE_ID) then
		return false, "Incubator only accepts DNA items"
	end

	-- 3. Validate machine is Idle (and that player data is loaded)
	if not DataService.getPlayerData(userId) then
		return false, "Player data not loaded"
	end
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Idle then
		return false, "Machine is not Idle"
	end

	-- 4. The incubator must be the one in this player's plot, and within reach.
	-- (machine is nil only in unit tests; the remote handler always passes one)
	if machine then
		local _, reason = PlotService.validateInteraction(userId, machine, "Incubator", MAX_INTERACTION_DISTANCE)
		if reason then
			return false, reason
		end
	end

	-- 5. Consume the DNA from inventory and carrying state
	local consumed = CarryingService.consumeCarriedItem(userId)
	if not consumed then
		return false, "Failed to consume carried item"
	end

	-- 6. Transition to Processing
	local machineInfo = MachineConfig.getMachine(MACHINE_ID)
	local processingTime = if machineInfo then machineInfo.BaseProcessingTime else 30
	local ownerData = DataService.getPlayerData(userId)
	local upgrades = if ownerData then (ownerData :: any).MachineUpgrades else nil
	processingTime = MachineConfig.getUpgradedTime(processingTime, if upgrades then upgrades[MACHINE_ID] else 0)
	-- A new player's first run ever is much shorter (first minutes feel fast)
	if ownerData and ownerData.Statistics.TotalDinosaursIncubated == 0 then
		local EconomyConfig = require(game:GetService("ReplicatedStorage").Configurations.EconomyConfig)
		processingTime = math.max(2, math.floor(processingTime * EconomyConfig.OnboardingMachineTimeFactor))
	end

	state.State = MachineConfig.States.Processing
	state.InputItemUID = consumed.ItemUID
	state.InputDinosaurID = consumed.DinosaurID
	state.InputRarity = consumed.Rarity
	state.InputQuality = consumed.Quality
	state.InputSizeTier = ItemUtils.getSizeTier(consumed)
	state.InputSkinTier = ItemUtils.getSkinTier(consumed)
	state.StartTime = os.time()
	state.ProcessingTime = processingTime

	fireStateUpdate(userId)

	print(string.format("[IncubatorService] Player %d started incubation — %s (%s), %.0fs",
		userId, consumed.DinosaurID, consumed.Rarity, processingTime))

	-- 7. Schedule auto-completion after incubation time
	scheduleCompletion(userId)

	return true, "Processing started"
end

-------------------------------------------------------------------------
-- WORLD — PROMPTS
-------------------------------------------------------------------------

local function attachPromptsToMachine(machine: Instance)
	local basePart: BasePart? = nil
	if machine:IsA("BasePart") then
		basePart = machine
	elseif machine:IsA("Model") then
		basePart = machine.PrimaryPart or machine:FindFirstChildWhichIsA("BasePart")
	end
	if not basePart then return end

	-- Insert prompt if none exists anywhere in the model (a builder may have placed one
	-- on another part, e.g. CryoTank; adding a second one would duplicate the prompt)
	if not machine:FindFirstChild("IncubatorInsertPrompt", true) then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "IncubatorInsertPrompt"
		prompt.ActionText = "Insert DNA"
		prompt.ObjectText = "Dinosaur Incubator"
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = basePart
	end
end

-- Incubators are built per player by PlotService (one in each plot); this only adds prompts.

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function IncubatorService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	PlotService = require(ServerScriptService.Services.PlotService)

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		requestUseMachineRemote   = remoteEventsFolder:WaitForChild("RequestUseMachine", 5) :: RemoteEvent?
		machineStateUpdatedRemote = remoteEventsFolder:WaitForChild("MachineStateUpdated", 5) :: RemoteEvent?
		xpUpdatedRemote           = remoteEventsFolder:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote        = remoteEventsFolder:WaitForChild("LevelUpdated", 5) :: RemoteEvent?

		if requestUseMachineRemote then
			requestUseMachineRemote.OnServerEvent:Connect(function(player: Player, machineInst: any, machineIDArg: any)
				if typeof(machineIDArg) ~= "string" or machineIDArg ~= MACHINE_ID then return end
				-- Always require the machine: a nil instance would skip the ownership check.
				local success, result
				if typeof(machineInst) == "Instance" then
					success, result = IncubatorService.insertItem(player.UserId, machineInst)
				else
					success, result = false, "Invalid structure"
				end
				if not success and machineStateUpdatedRemote then
					machineStateUpdatedRemote:FireClient(player, {
						MachineID = MACHINE_ID,
						Error = tostring(result),
					})
				end
			end)
		end
	end

	-- Incubators (and the template in ServerStorage) get prompts as they appear
	CollectionService:GetInstanceAddedSignal(MACHINE_TAG):Connect(function(m)
		attachPromptsToMachine(m)
	end)
	for _, m in CollectionService:GetTagged(MACHINE_TAG) do
		attachPromptsToMachine(m)
	end

	-- Resume (or finish) an in-progress incubation after the player rejoins.
	DataService.onPlayerDataLoaded(function(userId: number)
		local state = getState(userId)
		if state.State == MachineConfig.States.Processing then
			scheduleCompletion(userId)
		end
		fireStateUpdate(userId)
	end)

	-- On leave, stop the timer only. The saved state keeps the DNA safe.
	Players.PlayerRemoving:Connect(function(player)
		cancelTimer(player.UserId)
	end)

	print("[IncubatorService] Initialized.")
end

return IncubatorService
