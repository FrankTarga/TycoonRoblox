--!strict
--[[
	DNAExtractorService
	Authoritative server service for the DNA Extractor machine.

	State Machine (per player):
	  Idle → (insertItem) → Processing → (timer completes) → OutputReady → (collectDNA) → Idle

	Key Rules (from PROJECT_CONTEXT.txt §8):
	  1. Only cleaned fossils are accepted.
	  2. The fossil is consumed from carrying state and inventory on insertion.
	  3. The fossil appears visually INSIDE the machine (future 3D phase).
	  4. DNA appears physically at the machine output on completion.
	  5. DNA does NOT automatically enter the inventory — player must manually collect it.
	  6. Machine must be Idle before accepting a new fossil.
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

local DNAExtractorService = {}

-- Service dependencies (injected in init)
local DataService = nil
local InventoryService = nil
local CarryingService = nil
local PlotService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local requestUseMachineRemote: RemoteEvent? = nil
local requestCollectOutputRemote: RemoteEvent? = nil
local machineStateUpdatedRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil

-- Constants
local MACHINE_ID = "DNA_EXTRACTOR"
local MAX_INTERACTION_DISTANCE = 16
local MACHINE_TAG = "DNAExtractor"

-- Machine state lives in PlayerData.MachineStates[MACHINE_ID] so it is saved
-- and restored on rejoin (StartTime uses os.time(), valid across servers).
export type ExtractorState = Types.MachineStateData

-- Active processing timers (runtime only): UserId → thread
local processingTasks: { [number]: thread } = {}

-------------------------------------------------------------------------
-- INTERNAL HELPERS
-------------------------------------------------------------------------

local function getDefaultState(): ExtractorState
	return { State = MachineConfig.States.Idle }
end

--- Returns the player's persisted machine state (a detached default if data isn't loaded).
local function getState(userId: number): ExtractorState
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

local function setState(userId: number, state: ExtractorState)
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

local function fireStateUpdate(userId: number)
	-- Timer bar / "!" above the DNA Extractor in the plot (MachineStatusController on the client)
	if PlotService then
		PlotService.setMachineStatus(userId, "DNAExtractor", getState(userId))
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
		HasOutput = state.PendingOutputItem ~= nil,
	})
end

local function fireXPUpdate(userId: number, data: Types.PlayerData, item: Types.ItemData?)
	data.XP += require(ReplicatedStorage.Configurations.UpgradeConfig).scaleXP(data,
		EconomyConfig.XPPerExtraction * require(ReplicatedStorage.Modules.ItemUtils).getZoneXPMultiplier(item))
	data.Statistics.TotalDNAExtracted += 1
	-- level first: also when the player is not in the server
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
		print(string.format("[DNAExtractorService] Player %d leveled up to Level %d!", userId, data.Level))
	end
end

-------------------------------------------------------------------------
-- PUBLIC API — MACHINE STATE
-------------------------------------------------------------------------

--- Returns the current ExtractorState for a player (read-only snapshot).
function DNAExtractorService.getMachineState(userId: number): ExtractorState
	return getState(userId)
end

--- (TEST HELPER) Wipes the machine back to Idle, discarding anything inside it.
function DNAExtractorService.resetMachine(userId: number)
	cancelTimer(userId)
	setState(userId, getDefaultState())
end

--- Moves a Processing machine to OutputReady, building the DNA from the saved input.
local function finishProcessing(userId: number)
	cancelTimer(userId)

	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then return end

	local dnaItem = ItemUtils.createDNAItem({
		ItemUID = state.InputItemUID or ItemUtils.generateUID(),
		ItemType = "Fossil",
		ConfigID = "",
		DinosaurID = state.InputDinosaurID or "TREX",
		Rarity = state.InputRarity or "Common",
		Quality = state.InputQuality or 80,
		IsCleaned = true,
		ObtainedAt = os.time(),
		SizeTier = state.InputSizeTier,
		SkinTier = state.InputSkinTier,
	})
	if not dnaItem then
		-- Keep the machine Processing so the input is not silently destroyed.
		warn("[DNAExtractorService] Failed to create DNA item for player", userId)
		return
	end

	state.State = MachineConfig.States.OutputReady
	state.PendingOutputItem = dnaItem
	state.StartTime = nil

	fireStateUpdate(userId)
	print(string.format("[DNAExtractorService] Player %d extraction complete — DNA ready for collection!", userId))
end

--- Starts (or resumes) the completion timer for a Processing machine.
local function scheduleCompletion(userId: number)
	cancelTimer(userId)
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Processing then return end

	local duration = state.ProcessingTime or MachineConfig.Machines[MACHINE_ID].BaseProcessingTime
	local remaining = (state.StartTime or os.time()) + duration - os.time()

	if remaining <= 0 then
		finishProcessing(userId)
	else
		processingTasks[userId] = task.delay(remaining, function()
			processingTasks[userId] = nil
			finishProcessing(userId)
		end)
	end
end

--- TEST HOOK: Forces the machine directly into OutputReady, bypassing the timer.
function DNAExtractorService.forceCompleteProcessing(userId: number)
	finishProcessing(userId)
end

-------------------------------------------------------------------------
-- PUBLIC API — GAMEPLAY OPERATIONS
-------------------------------------------------------------------------

--- Validates and inserts the player's currently carried fossil into the DNA Extractor.
function DNAExtractorService.insertItem(userId: number, machine: Instance?): (boolean, string?)
	if not CarryingService or not InventoryService or not DataService then
		return false, "Services unavailable"
	end

	-- 1. Validate that the player is carrying an item
	local item = CarryingService.getCarriedItem(userId)
	if not item then
		return false, "No item is being carried"
	end

	-- 2. Validate item compatibility with DNA Extractor
	if not ItemUtils.isCompatibleWithMachine(item, MACHINE_ID) then
		if item.ItemType == "Fossil" and not item.IsCleaned then
			return false, "Fossil must be cleaned before DNA extraction"
		end
		return false, "DNA Extractor only accepts cleaned fossils"
	end

	-- 3. Validate machine is Idle (and that player data is loaded)
	if not DataService.getPlayerData(userId) then
		return false, "Player data not loaded"
	end
	local state = getState(userId)
	if state.State ~= MachineConfig.States.Idle then
		return false, "Machine is not Idle"
	end

	-- 4. The machine must be the one in this player's plot, and within reach.
	-- (machine is nil only in unit tests; the remote handler always passes one)
	if machine then
		local _, reason = PlotService.validateInteraction(userId, machine, "DNAExtractor", MAX_INTERACTION_DISTANCE)
		if reason then
			return false, reason
		end
	end

	-- 5. Consume the fossil from inventory and carrying state
	local consumed = CarryingService.consumeCarriedItem(userId)
	if not consumed then
		return false, "Failed to consume carried item"
	end

	-- 6. Transition to Processing
	local machineInfo = MachineConfig.getMachine(MACHINE_ID)
	local processingTime = if machineInfo then machineInfo.BaseProcessingTime else 15
	local ownerData = DataService.getPlayerData(userId)
	local upgrades = if ownerData then (ownerData :: any).MachineUpgrades else nil
	processingTime = MachineConfig.getUpgradedTime(processingTime, if upgrades then upgrades[MACHINE_ID] else 0)
	-- A new player's first run ever is much shorter (first minutes feel fast)
	if ownerData and ownerData.Statistics.TotalDNAExtracted == 0 then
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
	state.PendingOutputItem = nil

	fireStateUpdate(userId)

	print(string.format("[DNAExtractorService] Player %d started extraction — %s (%s), %.0fs",
		userId, consumed.DinosaurID, consumed.Rarity, processingTime))

	-- 7. Schedule completion after processing time
	scheduleCompletion(userId)

	return true, "Processing started"
end

--- Authoritatively collects the pending DNA output from the DNA Extractor.
-- The player must manually walk up and collect — DNA is NEVER auto-added to inventory.
function DNAExtractorService.collectDNA(userId: number, machine: Instance?): (boolean, any)
	local state = getState(userId)

	if state.State ~= MachineConfig.States.OutputReady or not state.PendingOutputItem then
		return false, "No DNA available to collect"
	end

	-- The machine must be the one in this player's plot, and within reach.
	if machine then
		local _, reason = PlotService.validateInteraction(userId, machine, "DNAExtractor", MAX_INTERACTION_DISTANCE)
		if reason then
			return false, reason
		end
	end

	-- Extract the pending DNA
	local dnaItem = state.PendingOutputItem :: Types.ItemData

	-- Add to player inventory
	local added = InventoryService.addItem(userId, dnaItem)
	if not added then
		return false, "Could not add DNA to inventory"
	end

	-- Award XP
	local data = DataService.getPlayerData(userId)
	if data then
		fireXPUpdate(userId, data, dnaItem)
	end

	-- Reset machine to Idle
	setState(userId, getDefaultState())
	fireStateUpdate(userId)

	print(string.format("[DNAExtractorService] Player %d collected %s DNA (UID: %s)",
		userId, dnaItem.DinosaurID, dnaItem.ItemUID))

	return true, dnaItem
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

	-- Reuse prompts a builder already placed anywhere in the model (e.g. on MachineBody /
	-- OutputTray) instead of adding duplicates. Each action gets its own key: prompts that
	-- share a key on Exclusivity OnePerButton hide each other, so only one could be used.
	local insertPrompt = machine:FindFirstChild("ExtractorInsertPrompt", true) :: ProximityPrompt?
	if not insertPrompt then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ExtractorInsertPrompt"
		prompt.ActionText = "Insert Fossil"
		prompt.ObjectText = "DNA Extractor"
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = basePart
		insertPrompt = prompt
	end

	-- Collect prompt is always visible; the service validates state.
	local collectPrompt = machine:FindFirstChild("ExtractorCollectPrompt", true) :: ProximityPrompt?
	if not collectPrompt then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ExtractorCollectPrompt"
		prompt.ActionText = "Collect DNA"
		prompt.ObjectText = "DNA Extractor"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = basePart
		collectPrompt = prompt
	end

	if insertPrompt and collectPrompt then
		insertPrompt.KeyboardKeyCode = Enum.KeyCode.E
		insertPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		collectPrompt.KeyboardKeyCode = Enum.KeyCode.F
		collectPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
		collectPrompt.Enabled = true
	end
end

-- Machines are built per player by PlotService (one in each plot); this only adds prompts.

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function DNAExtractorService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	PlotService = require(ServerScriptService.Services.PlotService)

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		requestUseMachineRemote    = remoteEventsFolder:WaitForChild("RequestUseMachine", 5) :: RemoteEvent?
		requestCollectOutputRemote = remoteEventsFolder:WaitForChild("RequestCollectOutput", 5) :: RemoteEvent?
		machineStateUpdatedRemote  = remoteEventsFolder:WaitForChild("MachineStateUpdated", 5) :: RemoteEvent?
		xpUpdatedRemote            = remoteEventsFolder:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote         = remoteEventsFolder:WaitForChild("LevelUpdated", 5) :: RemoteEvent?

		if requestUseMachineRemote then
			requestUseMachineRemote.OnServerEvent:Connect(function(player: Player, machineInst: any, machineIDArg: any)
				if typeof(machineIDArg) ~= "string" or machineIDArg ~= MACHINE_ID then return end
				-- Always require the machine: a nil instance would skip the ownership check.
				local success, result
				if typeof(machineInst) == "Instance" then
					success, result = DNAExtractorService.insertItem(player.UserId, machineInst)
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

		if requestCollectOutputRemote then
			requestCollectOutputRemote.OnServerEvent:Connect(function(player: Player, machineInst: any, machineIDArg: any)
				if typeof(machineIDArg) ~= "string" or machineIDArg ~= MACHINE_ID then return end
				local success, result
				if typeof(machineInst) == "Instance" then
					success, result = DNAExtractorService.collectDNA(player.UserId, machineInst)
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

	-- Machines (and the template in ServerStorage) get prompts as they appear
	CollectionService:GetInstanceAddedSignal(MACHINE_TAG):Connect(function(m)
		attachPromptsToMachine(m)
	end)
	for _, m in CollectionService:GetTagged(MACHINE_TAG) do
		attachPromptsToMachine(m)
	end

	-- Resume an in-progress extraction after the player rejoins.
	DataService.onPlayerDataLoaded(function(userId: number)
		local state = getState(userId)
		if state.State == MachineConfig.States.Processing then
			scheduleCompletion(userId)
		end
		fireStateUpdate(userId)
	end)

	-- On leave, stop the timer only. The saved state keeps the fossil/DNA safe.
	Players.PlayerRemoving:Connect(function(player)
		cancelTimer(player.UserId)
	end)

	print("[DNAExtractorService] Initialized.")
end

return DNAExtractorService

