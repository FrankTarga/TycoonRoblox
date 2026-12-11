--!strict
--[[
	Persistence.spec
	Tests for DataService (UpdateAsync + session lock).

	Verifies that:
	  1. Missing fields are filled with defaults; existing progress is kept.
	  2. Save → reload round-trips the data (including machine and cage state).
	  3. Legacy v1 records (plain PlayerData) are migrated.
	  4. A record locked by another active server is NOT loaded and NOT overwritten.
	  5. A stale lock (crashed server) is taken over.
	  6. Saving with release clears the lock; later saves from this session are refused.
	  7. A failed load never produces a session that can be saved over the real data.
	  8. Sessions created with initPlayerData (tests/offline) are never saved.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils     = require(ReplicatedStorage.Modules.ItemUtils)
-- Require a clone so these tests get their own DataService instance (own cache,
-- store and retry policy). Swapping the store on the shared module would race with
-- real players loading in the same Play session and could save defaults over their data.
local DataService   = require(ServerScriptService.Services.DataService:Clone())

local describe   = TestFramework.describe
local it         = TestFramework.it
local expect     = TestFramework.expect
local beforeEach = TestFramework.beforeEach
local afterEach  = TestFramework.afterEach

local KEY_PREFIX = "Player_"

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = deepCopy(v)
	end
	return copy
end

-- In-memory mock DataStore. Copies values in and out, like real serialization.
local function createMockDataStore()
	local storage: { [string]: any } = {}
	local shouldFail = false

	local mock = {}

	function mock.UpdateAsync(_self: any, key: string, transform: (any) -> any)
		if shouldFail then error("DataStore error: simulated failure") end
		local result = transform(deepCopy(storage[key]))
		if result ~= nil then
			storage[key] = deepCopy(result)
		end
		return deepCopy(storage[key])
	end

	function mock.setFail(fail: boolean)
		shouldFail = fail
	end

	function mock.getRaw(key: string): any
		return storage[key]
	end

	function mock.setRaw(key: string, value: any)
		storage[key] = deepCopy(value)
	end

	return mock
end

return function()

	-- =========================================================
	-- SUITE 1: Schema Migration & Validation
	-- =========================================================
	describe("DataService - Schema Migration & Validation", function()
		it("should produce valid default data when given an empty table", function()
			local migrated = DataService.validateAndMigrate({})
			expect(migrated.Money).toBe(100)
			expect(migrated.Level).toBe(1)
			expect(migrated.XP).toBe(0)
			expect(migrated.Equipment.ActiveShovel).toBe("BASIC_SHOVEL")
			expect(migrated.PlotData.CageCount).toBe(1)
			expect(migrated.MachineStates).toNotBeNil()
			expect(migrated.Statistics.TotalMoneyEarned).toBe(0)
		end)

		it("should preserve existing progress while adding missing fields", function()
			local migrated = DataService.validateAndMigrate({ Money = 8500, Level = 7, XP = 320 })
			expect(migrated.Money).toBe(8500)
			expect(migrated.Level).toBe(7)
			expect(migrated.XP).toBe(320)
			expect(migrated.PlotData).toNotBeNil()
			expect(migrated.Statistics).toNotBeNil()
			expect(migrated.CageAssignments).toNotBeNil()
		end)
	end)

	-- =========================================================
	-- SUITE 2: Save, Load, Session Lock
	-- =========================================================
	describe("DataService - Save, Load and Session Lock", function()
		local userId = 999040
		local key = KEY_PREFIX .. tostring(userId)
		local mockStore: any = nil

		beforeEach(function()
			mockStore = createMockDataStore()
			DataService.setMockDataStore(mockStore)
			DataService.setLoadRetryPolicy(2, 0)
			DataService.removePlayerData(userId)
		end)

		afterEach(function()
			DataService.removePlayerData(userId)
			DataService.clearMockDataStore()
			DataService.setLoadRetryPolicy(5, 6)
		end)

		it("should give a first-time player default data and lock the session", function()
			local loaded = DataService.loadPlayerData(userId)
			expect(loaded).toNotBeNil()
			if loaded then
				expect(loaded.Money).toBe(100)
			end
			expect(DataService.isPersistent(userId)).toBe(true)

			local raw = mockStore.getRaw(key)
			expect(raw.Version).toBe(2)
			expect(raw.Session).toNotBeNil()
			expect(raw.Session.JobId).toBe(DataService.getSessionJobId())
		end)

		it("should save and restore money, items, machine and cage state", function()
			local data = DataService.loadPlayerData(userId)
			expect(data).toNotBeNil()
			if not data then return end

			data.Money = 4500
			data.Level = 4
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				table.insert(data.Inventory, fossil)
			end
			data.MachineStates.DNA_EXTRACTOR = {
				State = "Processing",
				InputDinosaurID = "TREX",
				InputRarity = "Common",
				InputQuality = 90,
				StartTime = os.time(),
				ProcessingTime = 15,
			}
			data.CageAssignments.CAGE_1 = {
				CageID = "CAGE_1",
				DinosaurID = "TREX",
				DinosaurItemUID = "DINO-1",
				DinosaurItem = {
					ItemUID = "DINO-1", ItemType = "Dinosaur", ConfigID = "TREX", DinosaurID = "TREX",
					Rarity = "Rare", Quality = 95, IsCleaned = false, ObtainedAt = os.time(),
				},
				AccumulatedIncome = 0,
				LastCollectionTime = os.time(),
			}

			expect(DataService.savePlayerData(userId, true)).toBe(true)
			DataService.removePlayerData(userId)

			local restored = DataService.loadPlayerData(userId)
			expect(restored).toNotBeNil()
			if not restored then return end
			expect(restored.Money).toBe(4500)
			expect(restored.Level).toBe(4)
			expect(#restored.Inventory).toBe(1)
			expect(restored.MachineStates.DNA_EXTRACTOR.State).toBe("Processing")
			expect(restored.MachineStates.DNA_EXTRACTOR.InputQuality).toBe(90)
			-- a saved item follows its species' current rarity (the roster can be retuned)
			local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
			expect(restored.CageAssignments.CAGE_1.DinosaurItem.Rarity).toBe((DinosaurConfig.getDinosaur("TREX") :: any).Rarity)
			expect(restored.MachineStates.DNA_EXTRACTOR.InputRarity).toBe((DinosaurConfig.getDinosaur("TREX") :: any).Rarity)
		end)

		it("should migrate a legacy v1 record (plain PlayerData)", function()
			mockStore.setRaw(key, { Money = 777, Level = 3, XP = 10 })
			local loaded = DataService.loadPlayerData(userId)
			expect(loaded).toNotBeNil()
			if loaded then
				expect(loaded.Money).toBe(777)
				expect(loaded.Level).toBe(3)
			end
			expect(mockStore.getRaw(key).Version).toBe(2)
			expect(mockStore.getRaw(key).Data.Money).toBe(777)
		end)

		it("should not load or overwrite data locked by another active server", function()
			mockStore.setRaw(key, {
				Version = 2,
				Data = { Money = 5000, Level = 9, XP = 0 },
				Session = { JobId = "OTHER_SERVER", PlaceId = 0, Time = os.time() },
			})

			-- In Studio this falls back to an unsaved session; live servers get nil (kick).
			DataService.loadPlayerData(userId)
			expect(DataService.isPersistent(userId)).toBe(false)

			-- Saving must do nothing
			expect(DataService.savePlayerData(userId, true)).toBe(false)
			local raw = mockStore.getRaw(key)
			expect(raw.Data.Money).toBe(5000)
			expect(raw.Session.JobId).toBe("OTHER_SERVER")
		end)

		it("should take over a stale lock left by a crashed server", function()
			mockStore.setRaw(key, {
				Version = 2,
				Data = { Money = 1234, Level = 2, XP = 0 },
				Session = { JobId = "DEAD_SERVER", PlaceId = 0, Time = os.time() - 100000 },
			})

			local loaded = DataService.loadPlayerData(userId)
			expect(loaded).toNotBeNil()
			if loaded then
				expect(loaded.Money).toBe(1234)
			end
			expect(DataService.isPersistent(userId)).toBe(true)
			expect(mockStore.getRaw(key).Session.JobId).toBe(DataService.getSessionJobId())
		end)

		it("should clear the lock on release and refuse further saves from that session", function()
			local data = DataService.loadPlayerData(userId)
			expect(DataService.savePlayerData(userId, true)).toBe(true)
			expect(mockStore.getRaw(key).Session).toBeNil()

			if data then data.Money = 1 end
			expect(DataService.savePlayerData(userId, false)).toBe(false)
			expect(mockStore.getRaw(key).Data.Money).toBe(100)
		end)

		it("should never save over real data after a failed load", function()
			mockStore.setRaw(key, { Version = 2, Data = { Money = 9999, Level = 10, XP = 0 } })
			mockStore.setFail(true)
			DataService.loadPlayerData(userId)
			expect(DataService.isPersistent(userId)).toBe(false)

			mockStore.setFail(false)
			expect(DataService.savePlayerData(userId, true)).toBe(false)
			expect(mockStore.getRaw(key).Data.Money).toBe(9999)
		end)

		it("should return false when a save fails, keeping the cache intact", function()
			DataService.loadPlayerData(userId)
			mockStore.setFail(true)
			expect(DataService.savePlayerData(userId, false)).toBe(false)
			expect(DataService.getPlayerData(userId)).toNotBeNil()
		end)

		it("should never save sessions created with initPlayerData", function()
			DataService.initPlayerData({ UserId = userId } :: any)
			expect(DataService.savePlayerData(userId, true)).toBe(false)
			expect(mockStore.getRaw(key)).toBeNil()
		end)
	end)

end
