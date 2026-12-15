--!strict
--[[
	DataService
	Player data cache in memory + safe persistence via DataStoreService.

	Safety rules:
	  1. All reads/writes go through UpdateAsync (never SetAsync), so a save never
	     blindly overwrites what is stored.
	  2. Session lock: while a server has a player's data loaded, the stored record
	     carries that server's JobId. Another server will not load (or overwrite) it
	     until the lock is released or goes stale (server crashed).
	  3. If loading fails, the player is NOT given default data that could later be
	     saved over their real progress. loadPlayerData returns nil and the caller
	     kicks the player (in Studio it falls back to an unsaved default session).
	  4. Only sessions that were loaded from the DataStore are ever saved.

	Stored record format (v2):
	  { Data = PlayerData, Session = { JobId, PlaceId, Time }?, Version = 2 }
	Legacy v1 records (plain PlayerData) are migrated on load.
]]

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)

local DataService = {}

-- Constants
local DATA_STORE_NAME = "DinoTycoon_PlayerData_v2"
local KEY_PREFIX = "Player_"
local RECORD_VERSION = 2
local AUTO_SAVE_INTERVAL = 120      -- seconds; also refreshes the session lock
local SESSION_STALE_AFTER = 600     -- a lock older than this is considered abandoned
local loadAttempts = 5              -- tries while another server holds the lock
local loadRetryDelay = 6
local SAVE_ATTEMPTS = 3

-- In-memory session cache: UserId -> PlayerData
local playerDataCache: { [number]: Types.PlayerData } = {}

-- UserIds whose cached data came from the DataStore and may be saved back.
local persistentSessions: { [number]: boolean } = {}

-- UserIds currently being saved (prevents overlapping saves for the same player).
local savingInProgress: { [number]: boolean } = {}

-- Callbacks run after a player's data is loaded (used by services to restore state).
local loadedCallbacks: { (userId: number, data: Types.PlayerData) -> () } = {}

-- DataStore reference (real or mock)
local dataStore: any = nil
local storeResolved = false

-------------------------------------------------------------------------
-- DATASTORE ACCESS
-------------------------------------------------------------------------

local function getStore(): any
	if dataStore or storeResolved then
		return dataStore
	end
	storeResolved = true

	local success, result = pcall(function()
		return DataStoreService:GetDataStore(DATA_STORE_NAME)
	end)

	if success and result then
		dataStore = result
	else
		warn("[DataService] DataStore unavailable (offline mode / API access disabled). Progress will NOT be saved.")
	end

	return dataStore
end

local function getJobId(): string
	-- In Studio JobId is an empty string; use a stable placeholder so the lock still works.
	return if game.JobId ~= "" then game.JobId else "STUDIO"
end

local function isOwnSession(session: any): boolean
	return typeof(session) == "table" and session.JobId == getJobId()
end

local function isSessionActive(session: any): boolean
	return typeof(session) == "table"
		and typeof(session.Time) == "number"
		and (os.time() - session.Time) < SESSION_STALE_AFTER
end

--- Allows unit tests to inject a mock DataStore object (must implement UpdateAsync).
function DataService.setMockDataStore(mock: any)
	dataStore = mock
	storeResolved = true
end

--- TEST HOOK: removes an injected mock so the real DataStore is used again.
function DataService.clearMockDataStore()
	dataStore = nil
	storeResolved = false
end

--- TEST HOOK: shortens load retries so tests don't wait ~24 seconds.
function DataService.setLoadRetryPolicy(attempts: number, delaySeconds: number)
	loadAttempts = attempts
	loadRetryDelay = delaySeconds
end

--- Returns this server's session id as written in the lock (used by tests).
function DataService.getSessionJobId(): string
	return getJobId()
end

-------------------------------------------------------------------------
-- SCHEMA VALIDATION & MIGRATION
-------------------------------------------------------------------------

--- Validates raw player data and fills in any missing fields with defaults.
function DataService.validateAndMigrate(raw: any): Types.PlayerData
	local default = Types.getDefaultPlayerData()

	if typeof(raw) ~= "table" then
		return default
	end

	-- Core attributes
	raw.Money = if typeof(raw.Money) == "number" then raw.Money else default.Money
	raw.Level = if typeof(raw.Level) == "number" then raw.Level else default.Level
	raw.XP    = if typeof(raw.XP) == "number" then raw.XP else default.XP
	-- Saves where the level fell behind the XP (it used to rise one level per award,
	-- and not at all for XP earned while offline) get the level their XP reaches.
	EconomyConfig.syncLevel(raw)

	-- Inventory
	if typeof(raw.Inventory) ~= "table" then
		raw.Inventory = default.Inventory
	end

	-- Equipment
	if typeof(raw.Equipment) ~= "table" then
		raw.Equipment = default.Equipment
	else
		raw.Equipment.ActiveShovel = raw.Equipment.ActiveShovel or default.Equipment.ActiveShovel
		raw.Equipment.ActiveBrush  = raw.Equipment.ActiveBrush or default.Equipment.ActiveBrush
		raw.Equipment.OwnedEquipment = raw.Equipment.OwnedEquipment or default.Equipment.OwnedEquipment
	end

	-- Unlocked Zones
	if typeof(raw.UnlockedZones) ~= "table" then
		raw.UnlockedZones = default.UnlockedZones
	end

	-- Plot Data
	if typeof(raw.PlotData) ~= "table" then
		raw.PlotData = default.PlotData
	else
		raw.PlotData.ExpansionLevel = raw.PlotData.ExpansionLevel or default.PlotData.ExpansionLevel
		raw.PlotData.CageCount = raw.PlotData.CageCount or default.PlotData.CageCount
		if typeof(raw.PlotData.ExtraCageSlots) ~= "number" then
			raw.PlotData.ExtraCageSlots = 0
		end
	end

	-- Cage Assignments
	if typeof(raw.CageAssignments) ~= "table" then
		raw.CageAssignments = default.CageAssignments
	end

	-- Machine States
	if typeof(raw.MachineStates) ~= "table" then
		raw.MachineStates = default.MachineStates
	end

	-- Item variants (size / skin): items saved before them read as Medium / Normal
	for _, item in raw.Inventory do
		ItemUtils.migrateVariants(item)
	end
	if typeof(raw.CageAssignments) == "table" then
		for _, cage in raw.CageAssignments do
			if typeof(cage) == "table" and typeof(cage.DinosaurItem) == "table" then
				ItemUtils.migrateVariants(cage.DinosaurItem)
			end
		end
	end
	for _, machine in raw.MachineStates do
		if typeof(machine) == "table" then
			if typeof(machine.PendingOutputItem) == "table" then
				ItemUtils.migrateVariants(machine.PendingOutputItem)
			end
			if machine.InputItemUID ~= nil then
				machine.InputSizeTier = VariantConfig.getSize(machine.InputSizeTier).Name
				machine.InputSkinTier = VariantConfig.getSkin(machine.InputSkinTier).Name
			end
			-- the species' current rarity (see ItemUtils.migrateVariants)
			local species = if typeof(machine.InputDinosaurID) == "string" then DinosaurConfig.getDinosaur(machine.InputDinosaurID) else nil
			if species then machine.InputRarity = species.Rarity end
		end
	end

	-- Eggs (HatchConfig): DNA became eggs and the Incubator is gone.
	--   DNA in the backpack or waiting in the DNA Extractor → an Egg with the same variant;
	--   a DNA in the Incubator → an egg already hatching in the cage, ready when the
	--   incubation would have ended (the time left is kept). Over the egg limit: all kept.
	do
		local eggs = {}
		if typeof(raw.CageEggs) == "table" then
			for _, entry in raw.CageEggs do
				if typeof(entry) == "table" and typeof(entry.Item) == "table" and typeof(entry.StartTime) == "number" then
					ItemUtils.migrateDNAToEgg(entry.Item)
					ItemUtils.migrateVariants(entry.Item)
					if entry.Item.ItemType == "Egg" then
						if typeof(entry.Item.HatchSeconds) ~= "number" then
							entry.Item.HatchSeconds = HatchConfig.getHatchSeconds(entry.Item.SizeTier, entry.Item.Rarity)
						end
						local spot = entry.Spot
						local validSpot = typeof(spot) == "table" and typeof(spot.X) == "number" and typeof(spot.Z) == "number"
							and spot.X == spot.X and spot.Z == spot.Z and math.abs(spot.X) < 200 and math.abs(spot.Z) < 200
						table.insert(eggs, { Item = entry.Item, StartTime = entry.StartTime,
							Spot = if validSpot then { X = spot.X, Z = spot.Z } else nil })
					end
				end
			end
		end
		raw.CageEggs = eggs
		for _, item in raw.Inventory do
			ItemUtils.migrateDNAToEgg(item)
			if typeof(item) == "table" and item.ItemType == "Egg" and typeof(item.HatchSeconds) ~= "number" then
				item.HatchSeconds = HatchConfig.getHatchSeconds(ItemUtils.getSizeTier(item), item.Rarity)
			end
		end
		for _, machine in raw.MachineStates do
			if typeof(machine) == "table" and typeof(machine.PendingOutputItem) == "table" then
				ItemUtils.migrateDNAToEgg(machine.PendingOutputItem)
			end
		end
		local incubator = raw.MachineStates.INCUBATOR
		if typeof(incubator) == "table" and incubator.State == "Processing" and typeof(incubator.InputDinosaurID) == "string" then
			local egg: any = {
				ItemUID = if typeof(incubator.InputItemUID) == "string" then incubator.InputItemUID else ItemUtils.generateUID(),
				ItemType = "DNA",
				ConfigID = incubator.InputDinosaurID .. "_DNA",
				DinosaurID = incubator.InputDinosaurID,
				Rarity = if typeof(incubator.InputRarity) == "string" then incubator.InputRarity else "Common",
				Quality = if typeof(incubator.InputQuality) == "number" then incubator.InputQuality else 80,
				IsCleaned = false,
				ObtainedAt = os.time(),
				SizeTier = incubator.InputSizeTier,
				SkinTier = incubator.InputSkinTier,
			}
			ItemUtils.migrateVariants(egg)
			ItemUtils.migrateDNAToEgg(egg)
			local endsAt = (if typeof(incubator.StartTime) == "number" then incubator.StartTime else os.time())
				+ (if typeof(incubator.ProcessingTime) == "number" then incubator.ProcessingTime else 0)
			-- ready at the same moment the incubation would have finished
			table.insert(raw.CageEggs, { Item = egg, StartTime = endsAt - egg.HatchSeconds })
		end
		raw.MachineStates.INCUBATOR = nil
		if typeof(raw.MachineUpgrades) == "table" then
			raw.MachineUpgrades.INCUBATOR = nil -- the Incubator's speed levels (no refund)
		end
	end

	-- Cage level (CageConfig): 1…MaxLevel; saves from before cage levels start at 1.
	-- Their caged dinosaurs are kept even past the new capacity (CageService).
	raw.CageLevel = CageConfig.sanitizeLevel(raw.CageLevel)

	-- Park Upgrades (UpgradeConfig): keep only numeric levels
	if typeof(raw.ParkUpgrades) ~= "table" then
		raw.ParkUpgrades = {}
	else
		for id, level in raw.ParkUpgrades do
			if typeof(level) ~= "number" then
				raw.ParkUpgrades[id] = nil
			end
		end
	end

	-- Machine speed upgrades
	if typeof(raw.MachineUpgrades) ~= "table" then
		raw.MachineUpgrades = default.MachineUpgrades
	else
		for machineId, level in default.MachineUpgrades do
			if typeof(raw.MachineUpgrades[machineId]) ~= "number" then
				raw.MachineUpgrades[machineId] = level
			end
		end
	end

	-- Missions
	if typeof(raw.QuestIndex) ~= "number" then
		raw.QuestIndex = default.QuestIndex
	end
	-- NPC missions: NpcID → { Step >= 1, Accepted }
	do
		local clean = {}
		if typeof(raw.NpcQuests) == "table" then
			for npcId, state in raw.NpcQuests do
				if typeof(npcId) == "string" and typeof(state) == "table" and typeof(state.Step) == "number" then
					clean[npcId] = { Step = math.max(1, math.floor(state.Step)), Accepted = state.Accepted == true }
				end
			end
		end
		raw.NpcQuests = clean
	end

	-- Boss fights already won: BossID → true
	do
		local clean = {}
		if typeof(raw.BossWins) == "table" then
			for bossId, won in raw.BossWins do
				if typeof(bossId) == "string" and won == true then clean[bossId] = true end
			end
		end
		raw.BossWins = clean
	end

	-- Dig Power farmed for the bosses: a finite number ≥ 0
	do
		local power = raw.DigPower
		raw.DigPower = if typeof(power) == "number" and power == power then math.clamp(power, 0, 1e9) else 0
	end

	-- Fossil Delivery: a known fossil and area or no order; the wait never exceeds one cooldown
	do
		local DeliveryConfig = require(ReplicatedStorage.Configurations.DeliveryConfig)
		local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
		local d = if typeof(raw.Delivery) == "table" then raw.Delivery else {}
		local nextAt = if typeof(d.NextAt) == "number" then d.NextAt else 0
		local clean: any = { Count = 0, NextAt = math.clamp(nextAt, 0, os.time() + DeliveryConfig.Cooldown) }
		if typeof(d.FossilID) == "string" and FossilConfig.getFossil(d.FossilID)
			and typeof(d.ZoneID) == "string" and DeliveryConfig.ZonePay[d.ZoneID] and typeof(d.Count) == "number" then
			clean.FossilID = d.FossilID
			clean.ZoneID = d.ZoneID
			clean.Count = math.clamp(math.floor(d.Count), 1, 3)
			clean.Accepted = d.Accepted == true
		end
		raw.Delivery = clean
	end

	-- Dinosaur Index: keep only DinosaurID (string) → true entries; older profiles get {}.
	if typeof(raw.DiscoveredDinosaurs) ~= "table" then
		raw.DiscoveredDinosaurs = default.DiscoveredDinosaurs
	else
		local clean = {}
		for dinoId, found in raw.DiscoveredDinosaurs do
			if typeof(dinoId) == "string" and found == true then
				clean[dinoId] = true
			end
		end
		raw.DiscoveredDinosaurs = clean
	end

	-- Fossils already dug (first-discovery reveal). Older profiles have none: seed them
	-- from what the player clearly found before (species in the Index, items they own),
	-- so veterans don't get a "first discovery" for a fossil they dug long ago.
	if typeof(raw.DiscoveredFossils) ~= "table" then
		local found = {}
		local knownDinos: { [string]: boolean } = {}
		for dinoId in raw.DiscoveredDinosaurs do knownDinos[dinoId] = true end
		for _, item in raw.Inventory or {} do
			if typeof(item) == "table" then
				if item.ItemType == "Fossil" and typeof(item.ConfigID) == "string" then
					found[item.ConfigID] = true
				elseif item.ItemType == "DNA" and typeof(item.DinosaurID) == "string" then
					knownDinos[item.DinosaurID] = true
				elseif item.ItemType == "Dinosaur" and typeof(item.ConfigID) == "string" then
					knownDinos[item.ConfigID] = true
				end
			end
		end
		for fossilId, info in FossilConfig.Fossils do
			if knownDinos[info.DinosaurID] then found[fossilId] = true end
		end
		raw.DiscoveredFossils = found
	else
		local clean = {}
		for fossilId, isFound in raw.DiscoveredFossils do
			if typeof(fossilId) == "string" and isFound == true then
				clean[fossilId] = true
			end
		end
		raw.DiscoveredFossils = clean
	end

	-- Variant Album: DinosaurID → { Sizes, Skins, Claimed } (string → true sets only).
	-- Older profiles get {}; CageService fills it from the dinosaurs already caged.
	do
		local function cleanSet(set: any): { [string]: boolean }
			local out = {}
			if typeof(set) == "table" then
				for key, on in set do
					if typeof(key) == "string" and on == true then out[key] = true end
				end
			end
			return out
		end
		local album = {}
		if typeof(raw.IndexAlbum) == "table" then
			for dinoId, entry in raw.IndexAlbum do
				if typeof(dinoId) == "string" and typeof(entry) == "table" then
					album[dinoId] = { Sizes = cleanSet(entry.Sizes), Skins = cleanSet(entry.Skins), Claimed = cleanSet(entry.Claimed) }
				end
			end
		end
		raw.IndexAlbum = album
	end

	-- Daily reward streak
	if typeof(raw.Daily) ~= "table" then
		raw.Daily = default.Daily
	else
		raw.Daily.LastClaimDay = if typeof(raw.Daily.LastClaimDay) == "number" then raw.Daily.LastClaimDay else 0
		raw.Daily.Streak = if typeof(raw.Daily.Streak) == "number" then raw.Daily.Streak else 0
	end
	-- Last save time (0 = never)
	if typeof(raw.LastSeen) ~= "number" then
		raw.LastSeen = default.LastSeen
	end
	-- Promo codes already redeemed: CODE → true
	if typeof(raw.RedeemedCodes) ~= "table" then
		raw.RedeemedCodes = default.RedeemedCodes
	end
	-- First-minutes boosts used (Onboarding.Digs = boosted digs done)
	if typeof(raw.Onboarding) ~= "table" then
		-- Profiles from before onboarding existed are not new players
		raw.Onboarding = { Done = (raw.Statistics and (raw.Statistics.TotalFossilsExcavated or 0) > 0) or false, Digs = 0 }
	else
		raw.Onboarding.Done = raw.Onboarding.Done == true
		raw.Onboarding.Digs = if typeof(raw.Onboarding.Digs) == "number" then raw.Onboarding.Digs else 0
	end
	-- Trade history (most recent last) is not stored; nothing to migrate.

	-- Statistics
	if typeof(raw.Statistics) ~= "table" then
		raw.Statistics = default.Statistics
	else
		raw.Statistics.TotalFossilsExcavated = raw.Statistics.TotalFossilsExcavated or 0
		raw.Statistics.TotalFossilsCleaned = raw.Statistics.TotalFossilsCleaned or 0
		raw.Statistics.TotalDNAExtracted = raw.Statistics.TotalDNAExtracted or 0
		-- renamed: dinosaurs from the old Incubator count as hatched
		if typeof(raw.Statistics.TotalDinosaursHatched) ~= "number" then
			raw.Statistics.TotalDinosaursHatched = if typeof(raw.Statistics.TotalDinosaursIncubated) == "number"
				then raw.Statistics.TotalDinosaursIncubated else 0
		end
		raw.Statistics.TotalDinosaursIncubated = nil
		raw.Statistics.TotalMoneyEarned = raw.Statistics.TotalMoneyEarned or 0
		local digs = {}
		if typeof(raw.Statistics.ZoneDigs) == "table" then
			for zoneId, n in raw.Statistics.ZoneDigs do
				if typeof(zoneId) == "string" and typeof(n) == "number" then digs[zoneId] = n end
			end
		end
		raw.Statistics.ZoneDigs = digs
		raw.Statistics.UncommonPlusCleaned = if typeof(raw.Statistics.UncommonPlusCleaned) == "number" then raw.Statistics.UncommonPlusCleaned else 0
		raw.Statistics.TotalMerges = if typeof(raw.Statistics.TotalMerges) == "number" then raw.Statistics.TotalMerges else 0
		raw.Statistics.TotalDeliveries = if typeof(raw.Statistics.TotalDeliveries) == "number" then raw.Statistics.TotalDeliveries else 0
	end

	return raw :: Types.PlayerData
end

--- Splits a stored record into (playerData?, session?). Handles legacy v1 records.
local function unpackRecord(record: any): (any, any)
	if typeof(record) ~= "table" then
		return nil, nil
	end
	if record.Version == RECORD_VERSION then
		return record.Data, record.Session
	end
	-- Legacy v1: the record itself is the PlayerData, with no session lock.
	return record, nil
end

-------------------------------------------------------------------------
-- CACHE & LIFECYCLE
-------------------------------------------------------------------------

--- Retrieves player data from the in-memory cache (nil while loading or after leaving).
function DataService.getPlayerData(userId: number): Types.PlayerData?
	return playerDataCache[userId]
end

--- Sets or updates player data in the in-memory cache.
function DataService.setPlayerData(userId: number, data: Types.PlayerData)
	playerDataCache[userId] = data
end

--- Creates an in-memory default session that is never saved. Used by unit tests.
function DataService.initPlayerData(player: any): Types.PlayerData
	local uid = if typeof(player) == "Instance" then player.UserId else (player.UserId or 0)
	local data = Types.getDefaultPlayerData()
	playerDataCache[uid] = data
	persistentSessions[uid] = nil
	return data
end

--- Removes player data from the in-memory cache.
function DataService.removePlayerData(userId: number)
	playerDataCache[userId] = nil
	persistentSessions[userId] = nil
end

--- Returns the entire session cache (read-only reference).
function DataService.getAllPlayerData(): { [number]: Types.PlayerData }
	return playerDataCache
end

--- Returns true if this player's data will be saved to the DataStore.
function DataService.isPersistent(userId: number): boolean
	return persistentSessions[userId] == true
end

--- Registers a callback that runs after a player's data has been loaded.
function DataService.onPlayerDataLoaded(callback: (userId: number, data: Types.PlayerData) -> ())
	table.insert(loadedCallbacks, callback)
end

local function runLoadedCallbacks(userId: number, data: Types.PlayerData)
	for _, callback in loadedCallbacks do
		local ok, err = pcall(callback, userId, data)
		if not ok then
			warn("[DataService] onPlayerDataLoaded callback failed:", err)
		end
	end
end

-------------------------------------------------------------------------
-- PERSISTENCE — LOAD
-------------------------------------------------------------------------

--- Tries once to load and lock a player's record.
-- Returns ("ok", data) | ("locked", nil) | ("error", message)
local function tryLoad(store: any, key: string): (string, any)
	local outcome = "ok"
	local loadedData: any = nil

	local success, err = pcall(function()
		store:UpdateAsync(key, function(record: any)
			local data, session = unpackRecord(record)

			if session and not isOwnSession(session) and isSessionActive(session) then
				outcome = "locked"
				return nil -- cancel write; another server owns this data
			end

			loadedData = DataService.validateAndMigrate(data)
			return {
				Version = RECORD_VERSION,
				Data = loadedData,
				Session = { JobId = getJobId(), PlaceId = game.PlaceId, Time = os.time() },
			}
		end)
	end)

	if not success then
		return "error", tostring(err)
	end
	return outcome, loadedData
end

--- True for the error Studio gives when DataStore access is turned off in Game Settings.
local function isApiAccessDisabled(message: string): boolean
	return string.find(message, "StudioAccessToApisNotAllowed", 1, true) ~= nil
		or string.find(message, "API access is not enabled", 1, true) ~= nil
end

--- Loads a player's data (with session lock) and caches it.
-- Returns nil if the data could not be loaded safely; the caller should kick the player.
-- In Studio, a failed load falls back to an unsaved default session so development can continue.
function DataService.loadPlayerData(userId: number): Types.PlayerData?
	local store = getStore()
	local key = KEY_PREFIX .. tostring(userId)

	-- Studio only: Workspace attribute FreshSave = play as a new player; the real save
	-- is neither read nor written
	if RunService:IsStudio() and workspace:GetAttribute("FreshSave") and game:GetService("Players"):GetPlayerByUserId(userId) then
		warn(string.format("[DataService] FreshSave: player %d plays with new data that will NOT be saved.", userId))
		local data = Types.getDefaultPlayerData()
		playerDataCache[userId] = data
		persistentSessions[userId] = nil
		runLoadedCallbacks(userId, data)
		return data
	end

	if not store then
		-- No DataStore at all (offline): play with defaults, never save.
		local data = Types.getDefaultPlayerData()
		playerDataCache[userId] = data
		persistentSessions[userId] = nil
		runLoadedCallbacks(userId, data)
		return data
	end

	local lastProblem = "unknown"
	for attempt = 1, loadAttempts do
		local outcome, result = tryLoad(store, key)

		if outcome == "ok" then
			playerDataCache[userId] = result
			persistentSessions[userId] = true
			print(string.format("[DataService] Loaded data for player %d.", userId))
			runLoadedCallbacks(userId, result)
			return result
		end

		lastProblem = if outcome == "locked" then "session locked by another server" else tostring(result)
		warn(string.format("[DataService] Load attempt %d/%d for player %d failed: %s",
			attempt, loadAttempts, userId, lastProblem))

		-- Studio without "Enable Studio Access to API Services": retrying can never work,
		-- so go straight to the Studio fallback instead of waiting through every attempt.
		if outcome == "error" and isApiAccessDisabled(lastProblem) then
			break
		end

		if attempt < loadAttempts then
			task.wait(loadRetryDelay)
		end
	end

	if RunService:IsStudio() then
		warn(string.format("[DataService] Studio fallback: player %d gets default data that will NOT be saved.", userId))
		local data = Types.getDefaultPlayerData()
		playerDataCache[userId] = data
		persistentSessions[userId] = nil
		runLoadedCallbacks(userId, data)
		return data
	end

	warn(string.format("[DataService] Giving up loading player %d: %s", userId, lastProblem))
	return nil
end

-------------------------------------------------------------------------
-- PERSISTENCE — SAVE
-------------------------------------------------------------------------

--- Saves a player's cached data. If releaseSession is true, the session lock is cleared
-- so another server can load the player immediately (use on leave / shutdown).
-- Returns false if nothing was saved (not loaded from the store, lock lost, or DataStore error).
function DataService.savePlayerData(userId: number, releaseSession: boolean?): boolean
	-- Wait for any save already running for this player
	while savingInProgress[userId] do
		task.wait()
	end

	local data = playerDataCache[userId]
	if not data or not persistentSessions[userId] then
		return false
	end

	local store = getStore()
	if not store then return false end

	-- When the player was last seen (the welcome-back message on the next join)
	data.LastSeen = os.time()

	savingInProgress[userId] = true

	local key = KEY_PREFIX .. tostring(userId)
	local lockLost = false
	local success = false
	local err: any = nil

	for attempt = 1, SAVE_ATTEMPTS do
		lockLost = false
		success, err = pcall(function()
			store:UpdateAsync(key, function(record: any)
				local _, session = unpackRecord(record)
				if session and not isOwnSession(session) and isSessionActive(session) then
					lockLost = true
					return nil -- another server took over; never overwrite its data
				end

				return {
					Version = RECORD_VERSION,
					Data = data,
					Session = if releaseSession
						then nil
						else { JobId = getJobId(), PlaceId = game.PlaceId, Time = os.time() },
				}
			end)
		end)

		if success or lockLost then
			break
		end
		if attempt < SAVE_ATTEMPTS then
			task.wait(1)
		end
	end

	savingInProgress[userId] = nil

	if lockLost then
		warn(string.format("[DataService] Player %d is locked by another server; this server will stop saving them.", userId))
		persistentSessions[userId] = nil
		return false
	end

	if not success then
		warn(string.format("[DataService] Failed to save player %d after %d attempts: %s",
			userId, SAVE_ATTEMPTS, tostring(err)))
		return false
	end

	if releaseSession then
		-- Lock released: this server must not save this session again.
		persistentSessions[userId] = nil
	end
	return true
end

--- Saves every cached player in parallel and waits for all saves to finish.
function DataService.saveAllPlayers(releaseSessions: boolean?)
	local pending = 0
	for userId, _ in playerDataCache do
		pending += 1
		task.spawn(function()
			DataService.savePlayerData(userId, releaseSessions)
			pending -= 1
		end)
	end
	while pending > 0 do
		task.wait()
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION & AUTO-SAVE
-------------------------------------------------------------------------

function DataService.init()
	task.spawn(function()
		while true do
			task.wait(AUTO_SAVE_INTERVAL)
			DataService.saveAllPlayers(false)
		end
	end)

	print("[DataService] Initialized (UpdateAsync + session lock).")
end

return DataService
