--!strict
--[[
	CleaningService
	Authoritative server service for cleaning excavated fossils on the cleaning bench.

	Flow (the scrubbing itself is a client minigame, CleaningController):
	  1. StartCleaning (RemoteFunction, from the station's CleanPrompt): validates the
	     player's own station within reach, a carried dirty fossil and an equipped brush,
	     then opens a session CleaningSessions[userId] = { ItemUID, StartTime,
	     MinAllowedDuration, Station }. MinAllowedDuration comes from
	     ItemUtils.getCleaningStats(fossil, brush): harder crusts (rarity) and weaker
	     brushes need longer.
	  2. FinishCleaning (RemoteFunction, when the client has scrubbed all 8 crusts):
	     refused if there is no session, the fossil changed, the player walked away,
	     or less than MinAllowedDuration has passed (anti-exploit). Otherwise the fossil
	     gets IsCleaned = true and a Quality (70–100), XP is awarded and the inventory
	     is resynced (the clean fossil stays in the player's hand).
	  3. CancelCleaning closes the session; the fossil stays dirty and is not lost.

	It also publishes the fossil/brush models (FossilAssets) into ReplicatedStorage.Assets
	and adds the CleanPrompt to every Cleaning Station.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")

-- Shared modules & configs
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local FossilAssets = require(ReplicatedStorage.Modules.FossilAssets)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local CleaningService = {}

-- Server service dependencies
local DataService = nil
local InventoryService = nil
local CarryingService = nil
local PlotService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local cleaningProgressRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil

-- Constants
local MAX_INTERACTION_DISTANCE = 16
local CLEANING_STATION_TAG = "CleaningStation"

export type CleaningSession = {
	ItemUID: string,
	StartTime: number,
	MinAllowedDuration: number,
	Station: Instance?,
}

-- userId → open bench session
local CleaningSessions: { [number]: CleaningSession } = {}

-------------------------------------------------------------------------
-- STATS
-------------------------------------------------------------------------

local function getBrush(userId: number): any?
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return nil end
	return EquipmentConfig.getEquipment(data.Equipment.ActiveBrush)
end

--- Cleaning stats of a fossil with the player's equipped brush.
function CleaningService.getStats(userId: number, fossil: Types.ItemData): ItemUtils.CleaningStats
	return ItemUtils.getCleaningStats(fossil, getBrush(userId))
end

--- Seconds of steady scrubbing the carried fossil needs with the equipped brush
--- (a Common fossil if nothing is carried).
function CleaningService.getCleaningDuration(userId: number): number
	local carried = CarryingService and CarryingService.getCarriedItem(userId)
	local fossil = if carried and carried.ItemType == "Fossil" then carried else { Rarity = "Common" } :: any
	return CleaningService.getStats(userId, fossil).ExpectedCleanTime
end

-------------------------------------------------------------------------
-- VALIDATION
-------------------------------------------------------------------------

--- Validates whether the player can clean their currently held item.
function CleaningService.validateCleaning(userId: number, station: Instance?): (boolean, string?, Types.ItemData?)
	if not CarryingService or not DataService then
		return false, "Services unavailable", nil
	end

	-- 1. Check if carrying an item
	local item = CarryingService.getCarriedItem(userId)
	if not item then
		return false, "No item is being carried", nil
	end

	-- 2. Check that the item is a Fossil
	if item.ItemType ~= "Fossil" then
		return false, "Only fossils can be cleaned", nil
	end

	-- 3. Check that the fossil is not already cleaned
	if item.IsCleaned then
		return false, "Fossil is already cleaned", nil
	end

	-- 4. Check that player has a brush equipped
	local data = DataService.getPlayerData(userId)
	if not data then
		return false, "Player data not loaded", nil
	end

	local brushId = data.Equipment.ActiveBrush
	if not brushId or brushId == "" then
		return false, "No brush equipped", nil
	end

	local brushInfo = EquipmentConfig.getEquipment(brushId)
	if not brushInfo or brushInfo.Type ~= "Brush" then
		return false, "Equipped tool is not a brush", nil
	end

	-- 5. The station must be the one in this player's plot, and within reach.
	-- (station is nil only in unit tests; the remote handlers always pass one)
	if station then
		local _, reason = PlotService.validateInteraction(userId, station, "CleaningStation", MAX_INTERACTION_DISTANCE)
		if reason then
			return false, reason, nil
		end
	end

	return true, "Valid", item
end

-------------------------------------------------------------------------
-- SESSIONS
-------------------------------------------------------------------------

--- Opens the cleaning bench for the carried dirty fossil.
--- Returns ok and either the reason or what the bench needs:
--- { ItemUID, FossilID, Rarity, BrushID, Stats }.
function CleaningService.startCleaning(userId: number, station: Instance?): (boolean, any)
	local valid, reason, item = CleaningService.validateCleaning(userId, station)
	if not valid or not item then
		return false, reason
	end
	local brush = getBrush(userId)
	local stats = ItemUtils.getCleaningStats(item, brush)
	CleaningSessions[userId] = {
		ItemUID = item.ItemUID,
		StartTime = os.clock(),
		MinAllowedDuration = stats.MinAllowedTime,
		Station = station,
	}
	return true, {
		ItemUID = item.ItemUID,
		FossilID = item.ConfigID,
		Rarity = item.Rarity,
		SizeTier = ItemUtils.getSizeTier(item),
		SkinTier = ItemUtils.getSkinTier(item),
		BrushID = if brush then brush.EquipmentID else "BASIC_BRUSH",
		Stats = stats,
	}
end

function CleaningService.getSession(userId: number): CleaningSession?
	return CleaningSessions[userId]
end

function CleaningService.cancelCleaning(userId: number)
	CleaningSessions[userId] = nil
end

--- TEST HOOK: pretends the open session started `seconds` earlier.
function CleaningService.simulateElapsed(userId: number, seconds: number)
	local session = CleaningSessions[userId]
	if session then
		session.StartTime -= seconds
	end
end

--- Marks the fossil clean: Quality 70–100 (better brushes roll higher), XP, sync.
local function completeCleaning(userId: number, item: Types.ItemData): Types.ItemData
	local data = DataService.getPlayerData(userId)
	local brushInfo = getBrush(userId)
	local brushTier = if brushInfo then brushInfo.Tier else 1
	local qualityRoll = math.clamp(70 + (brushTier - 1) * 6 + math.random(0, 18), 70, 100)

	item.IsCleaned = true
	item.Quality = qualityRoll

	data.XP += require(ReplicatedStorage.Configurations.UpgradeConfig).scaleXP(data,
		EconomyConfig.XPPerCleaning * require(ReplicatedStorage.Modules.ItemUtils).getZoneXPMultiplier(item))
	if data.Statistics then
		data.Statistics.TotalFossilsCleaned = (data.Statistics.TotalFossilsCleaned or 0) + 1
		local rarity = require(ReplicatedStorage.Configurations.RarityConfig).Rarities[item.Rarity or ""]
		if rarity and rarity.Order >= 2 then -- Uncommon or better (NPC missions)
			data.Statistics.UncommonPlusCleaned = (data.Statistics.UncommonPlusCleaned or 0) + 1
		end
	end

	local player = Players:GetPlayerByUserId(userId)
	if player then
		if xpUpdatedRemote then
			xpUpdatedRemote:FireClient(player, data.XP)
		end

		-- Level up check
		if EconomyConfig.syncLevel(data) then
			if levelUpdatedRemote then
				levelUpdatedRemote:FireClient(player, data.Level)
			end
			print(string.format("[CleaningService] Player %s leveled up to Level %d!", player.Name, data.Level))
		end

		-- Refresh the inventory (client list and the item's hotbar Tool: now the clean
		-- bone) and keep the fossil in the player's hand.
		InventoryService.notifyChanged(userId)
		CarryingService.setCarriedItem(userId, item.ItemUID)

		if cleaningProgressRemote then
			cleaningProgressRemote:FireClient(player, {
				Status = "Completed",
				Progress = 100,
				Item = item,
			})
		end

		print(string.format("[CleaningService] Player %s cleaned %s (Quality: %d%%)",
			player.Name, ItemUtils.getDisplayName(item), qualityRoll))
	end
	return item
end

--- Finishes the open session. Returns ok and the cleaned item, or false, the reason
--- and (when it was too early) the seconds left before it would be accepted.
function CleaningService.finishCleaning(userId: number): (boolean, any, number?)
	local session = CleaningSessions[userId]
	if not session then
		return false, "No cleaning in progress"
	end

	-- Still the same dirty fossil, still at the station?
	local valid, reason, item = CleaningService.validateCleaning(userId, session.Station)
	if not valid or not item then
		CleaningSessions[userId] = nil
		return false, reason
	end
	if item.ItemUID ~= session.ItemUID then
		CleaningSessions[userId] = nil
		return false, "This is not the fossil on the bench"
	end

	local elapsed = os.clock() - session.StartTime
	if elapsed < session.MinAllowedDuration then
		-- The session stays open: the client may finish once enough time has passed.
		return false, "Cleaned too fast", session.MinAllowedDuration - elapsed
	end

	CleaningSessions[userId] = nil
	return true, completeCleaning(userId, item)
end

-------------------------------------------------------------------------
-- PROMPT & STATION ATTACHMENT
-------------------------------------------------------------------------

--- Attaches the "open the bench" ProximityPrompt to a cleaning station.
function CleaningService.attachPromptToStation(station: Instance)
	local parentPart: BasePart? = nil
	if station:IsA("BasePart") then
		parentPart = station
	elseif station:IsA("Model") then
		parentPart = station.PrimaryPart or station:FindFirstChildWhichIsA("BasePart")
	end

	if not parentPart then return end

	local prompt = parentPart:FindFirstChild("CleanPrompt") :: ProximityPrompt?
	if not prompt then
		local p = Instance.new("ProximityPrompt")
		p.Name = "CleanPrompt"
		p.MaxActivationDistance = 10
		p.RequiresLineOfSight = false
		p.Parent = parentPart
		prompt = p
	end
	assert(prompt)
	prompt.ActionText = "Clean Fossil"
	prompt.ObjectText = "Cleaning Bench"
	prompt.HoldDuration = 0
end

-------------------------------------------------------------------------
-- SERVICE INITIALIZATION
-------------------------------------------------------------------------

function CleaningService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	PlotService = require(ServerScriptService.Services.PlotService)

	-- Fossil (clean/dirty) and brush models for hands, bench and shop
	FossilAssets.publish()

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		cleaningProgressRemote = remoteEventsFolder:WaitForChild("CleaningProgress", 5) :: RemoteEvent?
		xpUpdatedRemote = remoteEventsFolder:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote = remoteEventsFolder:WaitForChild("LevelUpdated", 5) :: RemoteEvent?

		-- Legacy instant-clean request: no longer cleans (the bench must be used).
		local legacy = remoteEventsFolder:FindFirstChild("RequestCleanFossil") :: RemoteEvent?
		if legacy then
			legacy.OnServerEvent:Connect(function(player: Player)
				if cleaningProgressRemote then
					cleaningProgressRemote:FireClient(player, { Status = "Failed", Progress = 0, Reason = "Use the cleaning bench" })
				end
			end)
		end
	end

	local remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	if remoteFunctions then
		local startRemote = remoteFunctions:WaitForChild("StartCleaning", 5) :: RemoteFunction?
		local finishRemote = remoteFunctions:WaitForChild("FinishCleaning", 5) :: RemoteFunction?
		local cancelRemote = remoteFunctions:WaitForChild("CancelCleaning", 5) :: RemoteFunction?
		if startRemote then
			-- The station is required: a nil instance would skip the ownership check.
			startRemote.OnServerInvoke = function(player: Player, station: any)
				if typeof(station) ~= "Instance" then
					return { Success = false, Reason = "Invalid structure" }
				end
				local ok, result = CleaningService.startCleaning(player.UserId, station)
				if ok then
					return { Success = true, Session = result }
				end
				return { Success = false, Reason = tostring(result) }
			end
		end
		if finishRemote then
			finishRemote.OnServerInvoke = function(player: Player)
				local ok, result, retryIn = CleaningService.finishCleaning(player.UserId)
				if ok then
					return { Success = true, Item = result }
				end
				return { Success = false, Reason = tostring(result), RetryIn = retryIn }
			end
		end
		if cancelRemote then
			cancelRemote.OnServerInvoke = function(player: Player)
				CleaningService.cancelCleaning(player.UserId)
				return { Success = true }
			end
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		CleaningSessions[player.UserId] = nil
	end)

	-- Stations (and the template in ServerStorage) get prompts as they appear
	CollectionService:GetInstanceAddedSignal(CLEANING_STATION_TAG):Connect(function(station)
		CleaningService.attachPromptToStation(station)
	end)
	for _, station in CollectionService:GetTagged(CLEANING_STATION_TAG) do
		CleaningService.attachPromptToStation(station)
	end

	print("[CleaningService] Initialized.")
end

return CleaningService
