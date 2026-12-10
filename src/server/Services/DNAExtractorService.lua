--!strict
--[[
	DNAExtractorService
	Authoritative server service for the DNA Extractor machine.

	Turns a cleaned fossil into a dinosaur Egg (same species, size, skin and rarity; the
	egg hatches in the cage, EggService / HatchConfig).

	State Machine (per player, per slot):
	  Idle → (insertItem) → Processing → (timer completes) → OutputReady → (collectDNA) → Idle
	A fossil is refused while the player has HatchConfig.MaxEggs eggs (backpack + cage +
	extractor slots that will make one).

	Slots: every extractor has slot 1. After the last speed upgrade the player can buy the
	Dual DNA Extractor (UnlockService, MachineConfig.DualExtractorCost): a second slot and
	a model with two tanks (PlotService.syncExtractor). Slot 1's state is saved in
	PlayerData.MachineStates.DNA_EXTRACTOR, slot 2's in MachineStates.DNA_EXTRACTOR_2.
	  - Insert Fossil (E) fills the first Idle slot.
	  - Collect Egg (F) collects every slot that is ready.

	Key Rules:
	  1. Only cleaned fossils are accepted.
	  2. The fossil is consumed from carrying state and inventory on insertion.
	  3. The egg does NOT automatically enter the inventory — player must manually collect it.
	  4. A slot must be Idle before accepting a new fossil.

	World: the machine gets attributes MachineState / EndsAt / Duration (slot 1),
	MachineState2 / EndsAt2 / Duration2 (slot 2), CanInsert and HasOutput, and each tank's
	core shows its slot's state (colour, bubbles while extracting).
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

local CORE_COLORS = {
	Idle = Color3.fromRGB(70, 120, 120),
	Processing = Color3.fromRGB(60, 232, 220),
	OutputReady = Color3.fromRGB(90, 255, 120),
}

-- Machine state lives in PlayerData.MachineStates so it is saved and restored on rejoin
-- (StartTime uses os.time(), valid across servers).
export type ExtractorState = Types.MachineStateData

-- Active processing timers (runtime only): "userId#slot" → thread
local processingTasks: { [string]: thread } = {}

-------------------------------------------------------------------------
-- INTERNAL HELPERS
-------------------------------------------------------------------------

local function stateKey(slot: number): string
	return if slot == 2 then MachineConfig.SecondSlotStateKey else MACHINE_ID
end

local function timerKey(userId: number, slot: number): string
	return userId .. "#" .. slot
end

local function getDefaultState(): ExtractorState
	return { State = MachineConfig.States.Idle }
end

local function slotCount(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	return MachineConfig.getExtractorSlots(data)
end

--- Returns the player's persisted state of a slot (a detached default if data isn't loaded).
local function getState(userId: number, slot: number?): ExtractorState
	local data = DataService and DataService.getPlayerData(userId)
	if not data then
		return getDefaultState()
	end
	local key = stateKey(slot or 1)
	local state = data.MachineStates[key]
	if not state then
		state = getDefaultState()
		data.MachineStates[key] = state
	end
	return state
end

local function setState(userId: number, slot: number, state: ExtractorState)
	local data = DataService and DataService.getPlayerData(userId)
	if data then
		data.MachineStates[stateKey(slot)] = state
	end
end

local function cancelTimer(userId: number, slot: number)
	local key = timerKey(userId, slot)
	if processingTasks[key] then
		task.cancel(processingTasks[key])
		processingTasks[key] = nil
	end
end

--- Tank core colour, light and bubbles for one slot.
local function paintTank(machine: Instance, slot: number, state: string)
	local core = machine:FindFirstChild("TankCore" .. slot, true)
	if not core or not core:IsA("BasePart") then return end
	core.Color = (CORE_COLORS :: any)[state] or CORE_COLORS.Idle
	local light = core:FindFirstChild("CoreLight")
	if light and light:IsA("PointLight") then
		light.Color = core.Color
		light.Brightness = if state == "Idle" then 0.4 else 1.4
	end
	local bubbles = core:FindFirstChild("Bubbles" .. slot)
	if bubbles and bubbles:IsA("ParticleEmitter") then
		bubbles.Enabled = state == "Processing"
	end
end

--- Publishes every slot on the machine (attributes + tanks) and tells the client about `slot`.
local function fireStateUpdate(userId: number, slot: number?)
	local slots = slotCount(userId)
	if PlotService then
		local machine = PlotService.findStructure(userId, "DNAExtractor")
		local canInsert, hasOutput = false, false
		for s = 1, slots do
			local st = getState(userId, s)
			PlotService.setMachineStatus(userId, "DNAExtractor", st, if s == 1 then "" else tostring(s))
			canInsert = canInsert or st.State == MachineConfig.States.Idle
			hasOutput = hasOutput or st.State == MachineConfig.States.OutputReady
			if machine then paintTank(machine, s, st.State) end
		end
		if machine then
			machine:SetAttribute("CanInsert", canInsert)
			machine:SetAttribute("HasOutput", hasOutput)
		end
	end

	if not machineStateUpdatedRemote then return end
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	local state = getState(userId, slot or 1)
	machineStateUpdatedRemote:FireClient(player, {
		MachineID = MACHINE_ID,
		Slot = slot or 1,
		Slots = slots,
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
		EconomyConfig.XPPerExtraction * ItemUtils.getZoneXPMultiplier(item))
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

--- Returns the current state of a slot (default slot 1) for a player (read-only snapshot).
function DNAExtractorService.getMachineState(userId: number, slot: number?): ExtractorState
	return getState(userId, slot)
end

--- (TEST HELPER) Wipes every slot back to Idle, discarding anything inside.
function DNAExtractorService.resetMachine(userId: number)
	for slot = 1, 2 do
		cancelTimer(userId, slot)
		setState(userId, slot, getDefaultState())
	end
end

--- Moves a Processing slot to OutputReady, building the egg from the saved input.
local function finishProcessing(userId: number, slot: number)
	cancelTimer(userId, slot)

	local state = getState(userId, slot)
	if state.State ~= MachineConfig.States.Processing then return end

	local dnaItem = ItemUtils.createEggItem({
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
		ZoneID = (state :: any).InputZoneID,
	})
	if not dnaItem then
		-- Keep the slot Processing so the input is not silently destroyed.
		warn("[DNAExtractorService] Failed to create an egg for player", userId)
		return
	end

	state.State = MachineConfig.States.OutputReady
	state.PendingOutputItem = dnaItem
	state.StartTime = nil

	fireStateUpdate(userId, slot)
	print(string.format("[DNAExtractorService] Player %d slot %d extraction complete — egg ready!", userId, slot))
end

--- Starts (or resumes) the completion timer for a Processing slot.
local function scheduleCompletion(userId: number, slot: number)
	cancelTimer(userId, slot)
	local state = getState(userId, slot)
	if state.State ~= MachineConfig.States.Processing then return end

	local duration = state.ProcessingTime or MachineConfig.Machines[MACHINE_ID].BaseProcessingTime
	local remaining = (state.StartTime or os.time()) + duration - os.time()

	if remaining <= 0 then
		finishProcessing(userId, slot)
	else
		local key = timerKey(userId, slot)
		processingTasks[key] = task.delay(remaining, function()
			processingTasks[key] = nil
			finishProcessing(userId, slot)
		end)
	end
end

--- TEST HOOK: Forces a slot (default 1) directly into OutputReady, bypassing the timer.
function DNAExtractorService.forceCompleteProcessing(userId: number, slot: number?)
	finishProcessing(userId, slot or 1)
end

-------------------------------------------------------------------------
-- PUBLIC API — GAMEPLAY OPERATIONS
-------------------------------------------------------------------------

--- Validates and inserts the player's currently carried fossil into the first Idle slot.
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

	-- 3. Find a free slot (and check that player data is loaded)
	if not DataService.getPlayerData(userId) then
		return false, "Player data not loaded"
	end
	-- 3b. Egg limit: every slot in use will make an egg (old saves over it keep theirs)
	local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
	if HatchConfig.countEggs(DataService.getPlayerData(userId)) >= HatchConfig.MaxEggs then
		return false, HatchConfig.LimitMessage
	end
	local slot: number? = nil
	for s = 1, slotCount(userId) do
		if getState(userId, s).State == MachineConfig.States.Idle then
			slot = s
			break
		end
	end
	if not slot then
		return false, if slotCount(userId) > 1 then "Both slots are busy" else "Machine is not Idle"
	end
	local state = getState(userId, slot)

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
		processingTime = math.max(2, math.floor(processingTime * EconomyConfig.OnboardingMachineTimeFactor))
	end

	state.State = MachineConfig.States.Processing
	state.InputItemUID = consumed.ItemUID
	state.InputDinosaurID = consumed.DinosaurID
	state.InputRarity = consumed.Rarity
	state.InputQuality = consumed.Quality
	state.InputSizeTier = ItemUtils.getSizeTier(consumed)
	state.InputSkinTier = ItemUtils.getSkinTier(consumed)
	;(state :: any).InputZoneID = consumed.ZoneID -- the DNA keeps the zone XP bonus
	state.StartTime = os.time()
	state.ProcessingTime = processingTime
	state.PendingOutputItem = nil

	fireStateUpdate(userId, slot)

	print(string.format("[DNAExtractorService] Player %d started extraction in slot %d — %s (%s), %.0fs",
		userId, slot, consumed.DinosaurID, consumed.Rarity, processingTime))

	-- 7. Schedule completion after processing time
	scheduleCompletion(userId, slot)

	return true, "Processing started"
end

--- Authoritatively collects the egg of every ready slot.
-- The player must manually walk up and collect — the egg is NEVER auto-added to inventory.
-- Returns (true, first egg item) or (false, reason).
function DNAExtractorService.collectDNA(userId: number, machine: Instance?): (boolean, any)
	local ready: { number } = {}
	for s = 1, slotCount(userId) do
		local st = getState(userId, s)
		if st.State == MachineConfig.States.OutputReady and st.PendingOutputItem then
			table.insert(ready, s)
		end
	end
	if #ready == 0 then
		return false, "No egg to collect"
	end

	-- The machine must be the one in this player's plot, and within reach.
	if machine then
		local _, reason = PlotService.validateInteraction(userId, machine, "DNAExtractor", MAX_INTERACTION_DISTANCE)
		if reason then
			return false, reason
		end
	end

	local first: Types.ItemData? = nil
	for _, slot in ready do
		local state = getState(userId, slot)
		local dnaItem = state.PendingOutputItem :: Types.ItemData
		if not InventoryService.addItem(userId, dnaItem) then
			if first then break end
			return false, "Could not add the egg to your inventory"
		end
		first = first or dnaItem
		local data = DataService.getPlayerData(userId)
		if data then
			fireXPUpdate(userId, data, dnaItem)
		end
		setState(userId, slot, getDefaultState())
		fireStateUpdate(userId, slot)
		print(string.format("[DNAExtractorService] Player %d collected a %s egg from slot %d (UID: %s)",
			userId, dnaItem.DinosaurID, slot, dnaItem.ItemUID))
	end

	return true, first
end

--- Called after the Dual DNA Extractor is bought: rebuilds the model and publishes both slots.
function DNAExtractorService.onSlotsChanged(userId: number)
	if PlotService then
		PlotService.syncExtractor(userId)
	end
	fireStateUpdate(userId, 1)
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

	-- Reuse prompts a builder already placed anywhere in the model (DNAExtractorModel puts
	-- them on the Console) instead of adding duplicates. Each action gets its own key:
	-- prompts that share a key on Exclusivity OnePerButton hide each other.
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
		prompt.ActionText = "Collect Egg"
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

	-- A rebuilt machine (Dual bought) shows its owner's current slots right away
	if machine:IsDescendantOf(workspace) and PlotService then
		local owner = PlotService.getOwnerOf(machine)
		if owner then
			task.defer(fireStateUpdate, owner, 1)
		end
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

	-- Machines (and the templates in ServerStorage) get prompts as they appear
	CollectionService:GetInstanceAddedSignal(MACHINE_TAG):Connect(function(m)
		attachPromptsToMachine(m)
	end)
	for _, m in CollectionService:GetTagged(MACHINE_TAG) do
		attachPromptsToMachine(m)
	end

	-- After a rejoin: the right model (1 or 2 tanks), and resume in-progress extractions.
	DataService.onPlayerDataLoaded(function(userId: number)
		PlotService.syncExtractor(userId)
		for slot = 1, slotCount(userId) do
			if getState(userId, slot).State == MachineConfig.States.Processing then
				scheduleCompletion(userId, slot)
			end
		end
		fireStateUpdate(userId, 1)
	end)

	-- On leave, stop the timers only. The saved state keeps the fossils/DNA safe.
	Players.PlayerRemoving:Connect(function(player)
		for slot = 1, 2 do
			cancelTimer(player.UserId, slot)
		end
	end)

	print("[DNAExtractorService] Initialized.")
end

return DNAExtractorService
