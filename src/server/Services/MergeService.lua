--!strict
--[[
	MergeService
	The public Merge Station (Fusão / Evolução) in the central hub. Any player merges
	3 dinosaurs of the same species from their inventory into 1; its size and skin are
	rolled when the merge starts, with the chances of MergeConfig.getOdds.

	- The station is any Workspace instance tagged "MergeMachine" (Workspace.MergeStation,
	  saved in the place, can be edited in Studio). If the place has none,
	  the default station (MapBuild/MergeStation: steampunk expedition workshop) is built
	  in the hub (between the plaza and the Tool Shop), clearing the decorative trees under it.
	- Prompts: "MergeOpenPrompt" (E) opens the window on the client; "MergeCollectPrompt"
	  (F) collects the player's ready dinosaur (handled here on the server).
	- Every player has their own state, saved in PlayerData.MachineStates.MergeMachine,
	  so everyone can use the one station at the same time:
	    Idle → startMerge → Processing (inputs consumed, timer from StartTime +
	    ProcessingTime, keeps running offline) → OutputReady → collectMerge → Idle
	- Anti-duplication: the 3 ItemUIDs must be distinct strings, all in the player's
	  inventory, all dinosaurs, all one species; nothing is removed until every check passes,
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
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)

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

--- What the client sees of a player's merge (no UIDs it does not need). The rolled
--- result is only sent once the merge is done.
function MergeService.getClientState(userId: number): any
	local state = getState(userId)
	local result = if state.State == MachineConfig.States.OutputReady then state.PendingOutputItem else nil
	local remaining = 0
	if state.State == MachineConfig.States.Processing then
		remaining = math.max(0, (state.StartTime or os.time()) + (state.ProcessingTime or 0) - os.time())
	end
	local dino = state.InputDinosaurID and DinosaurConfig.getDinosaur(state.InputDinosaurID)
	return {
		State = state.State,
		Remaining = remaining,
		ProcessingTime = state.ProcessingTime,
		DinosaurID = state.InputDinosaurID,
		DinosaurName = if dino then dino.Name else nil,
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

--- The fee for merging these dinosaurs: by the most valuable one (0 when fees are off).
function MergeService.getFee(items: { Types.ItemData }): number
	if not MergeConfig.FeeEnabled then return 0 end
	local price = 0
	for _, item in items do
		price = math.max(price, ItemUtils.getDinosaurSellPrice(item))
	end
	return math.floor(price * MergeConfig.FeeShare)
end

--- Checks a merge request against the player's inventory without changing anything.
--- Returns the 3 items and the chances of the result, or nil and a reason.
function MergeService.validate(userId: number, itemUIDs: any, mode: any): ({ Types.ItemData }?, string?, MergeConfig.Odds?)
	if typeof(itemUIDs) ~= "table" then
		return nil, "Select 3 dinosaurs of the same species"
	end
	local count = 0
	for _ in itemUIDs do
		count += 1
	end
	if count ~= MergeConfig.InputCount or #itemUIDs ~= MergeConfig.InputCount then
		return nil, "Select exactly 3 dinosaurs of the same species"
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
		if ItemUtils.isBoss(item) then
			return nil, "Boss dinosaurs cannot be merged"
		end
		table.insert(items, item)
	end

	for i = 2, #items do
		if items[i].DinosaurID ~= items[1].DinosaurID then
			return nil, "The 3 dinosaurs must be the same species"
		end
	end

	local modeName = if mode == "Size" or mode == "Skin" then mode else "Auto"
	local odds, reason = MergeConfig.getOdds(items, modeName)
	if not odds then
		return nil, reason
	end
	return items, nil, odds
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
			progress:FireClient(player, { Kind = "Info", Title = "Merge ready!", Text = "Collect it at the Merge Machine (F)" })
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
	-- the result is rolled here and saved, so rejoining never rolls it again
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

	local items, reason, odds = MergeService.validate(userId, itemUIDs, mode)
	if not items or not odds then
		return false, reason or "Invalid merge"
	end

	local fee = MergeService.getFee(items)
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
	local rng = Random.new()
	local newSize = MergeConfig.pickTier(odds.Size, rng:NextNumber())
	local newSkin = MergeConfig.pickTier(odds.Skin, rng:NextNumber())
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
		MergeMode = odds.Mode,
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
	print(string.format("[MergeService] Player %d merging 3 %s → %s (fee $%d)",
		userId, first.DinosaurID, ItemUtils.getDisplayName(result), fee))
	return true, "Merge started!"
end

local function awardXP(userId: number, data: Types.PlayerData)
	data.XP += require(ReplicatedStorage.Configurations.UpgradeConfig).scaleXP(data, EconomyConfig.XPPerMerge)
	local player = Players:GetPlayerByUserId(userId)
	if player and xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, data.XP)
	end
	if EconomyConfig.syncLevel(data) then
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
	if data.Statistics then -- NPC missions ("merge 3 times")
		data.Statistics.TotalMerges = (data.Statistics.TotalMerges or 0) + 1
	end
	fireState(userId)
	require(script.Parent.AnnounceService).rareFind(userId, item, "Merge")
	print(string.format("[MergeService] Player %d collected %s.", userId, ItemUtils.getDisplayName(item)))
	return true, ItemUtils.getDisplayName(item) .. " collected!", item
end

-------------------------------------------------------------------------
-- DEFAULT STATION (steampunk expedition workshop, MapBuild/MergeStation)
-------------------------------------------------------------------------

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

--- Fallback when the place has no station: the same model as Workspace.MergeStation
--- (MapBuild/MergeStation), at the default spot in the hub.
local function buildDefaultStation(): Model
	clearFootprint()
	local builder = require(ServerScriptService.MapBuild.MergeStation)
	local m = builder.build(DEFAULT_CFRAME)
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
