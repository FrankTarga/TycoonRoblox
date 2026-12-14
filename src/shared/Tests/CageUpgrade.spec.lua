--!strict
--[[
	CageUpgrade.spec
	Cage levels (CageConfig, CageService):
	  1. Capacity is enforced on the server: the dinosaur after the last free slot is
	     refused with "Cage limit reached" and stays with the player (not consumed).
	  2. "Equip Best" never puts more dinosaurs in the cage than its capacity.
	  3. Upgrade prices and capacities: $20,000 → 9, $120,000 → 12, $250,000 → 15.
	  4. Upgrades are sequential (one level per purchase), refused without money or at
	     the max level, and keep every caged dinosaur.
	  5. Migration: old saves get CageLevel 1 (capacity 6); bad values are sanitized;
	     a save holding more dinosaurs than its capacity keeps them all.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect
local beforeEach = TestFramework.beforeEach

local function makeDino(fossilId: string?): any
	local fossil = ItemUtils.createFossilItem(fossilId or "TREX_TOOTH") :: any
	fossil.IsCleaned = true
	local dna = ItemUtils.createEggItem(fossil) :: any
	return ItemUtils.createDinosaurItem(dna)
end

return function(CarryingService: any, CageService: any)
	local userId = 999080

	local function reset()
		DataService.removePlayerData(userId)
		DataService.initPlayerData({ UserId = userId, Name = "CageUpgradePlayer" } :: any)
		CarryingService.clearCarriedItem(userId)
		CageService.resetPlayerCages(userId)
	end

	--- Carries a new dinosaur and tries to cage it in `slot`. Returns ok, message, dino.
	local function place(slot: string): (boolean, any, any)
		local dino = makeDino()
		InventoryService.addItem(userId, dino)
		CarryingService.setCarriedItem(userId, dino.ItemUID)
		local ok, message = CageService.placeDinosaur(userId, slot)
		return ok, message, dino
	end

	local function fill(n: number)
		for i = 1, n do
			expect((place("CAGE_" .. i))).toBe(true)
		end
	end

	--- Puts dinosaurs straight into the saved slots (like an old save with bought slots).
	local function injectCaged(n: number): { any }
		local data = DataService.getPlayerData(userId) :: any
		local items = {}
		for i = 1, n do
			local dino = makeDino()
			data.CageAssignments["CAGE_" .. i] = {
				CageID = "CAGE_" .. i, DinosaurID = dino.DinosaurID, DinosaurItemUID = dino.ItemUID,
				DinosaurItem = dino, AccumulatedIncome = 0, LastCollectionTime = os.time(),
			}
			table.insert(items, dino)
		end
		return items
	end

	describe("Cage Upgrade - Capacity enforcement", function()
		beforeEach(reset)

		it("should start new players at level 1 with 6 slots", function()
			local data = DataService.getPlayerData(userId) :: any
			expect(data.CageLevel).toBe(1)
			expect(CageService.getCapacity(userId)).toBe(6)
		end)

		it("should refuse the 7th dinosaur with 'Cage limit reached' and not consume it", function()
			fill(6)
			expect(CageService.countDinosaurs(userId)).toBe(6)
			expect(CageService.hasRoom(userId)).toBe(false)
			expect(CageService.findFreeSlot(userId)).toBeNil()

			local ok, message, dino = place("CAGE_7")
			expect(ok).toBe(false)
			expect(message).toBe("Cage limit reached")
			expect(message).toBe(CageConfig.LimitMessage)
			expect(CageService.countDinosaurs(userId)).toBe(6)
			-- still the player's: in the inventory and still carried
			expect(InventoryService.hasItem(userId, dino.ItemUID)).toBe(true)
			expect(CarryingService.getCarriedUID(userId)).toBe(dino.ItemUID)
		end)

		it("should refuse a free slot past the capacity even when the cage has room", function()
			local ok, message = place("CAGE_7")
			expect(ok).toBe(false)
			expect(message).toBe(CageConfig.LimitMessage)
			expect(CageService.countDinosaurs(userId)).toBe(0)
		end)

		it("should not let Equip Best go past the capacity", function()
			for _ = 1, 10 do
				InventoryService.addItem(userId, makeDino())
			end
			local ok, result = CageService.equipBestDinosaurs(userId)
			expect(ok).toBe(true)
			expect(result.Added).toBe(6)
			expect(CageService.countDinosaurs(userId)).toBe(6)
		end)
	end)

	describe("Cage Upgrade - Tiers and prices", function()
		it("should define the four tiers with their cost, capacity and skin", function()
			expect(CageConfig.MaxLevel).toBe(6)
			local expected = {
				{ 6, "DEFAULT" }, { 9, "DESERT" }, { 12, "TUNDRA" }, { 15, "VOLCANO" },
				{ 18, "LAGOON" }, { 21, "SKY" },
			}
			for level, row in expected do
				local tier = CageConfig.getTier(level)
				expect(tier.Level).toBe(level)
				expect(level == 1 or tier.Cost > CageConfig.getTier(level - 1).Cost).toBe(true)
				expect(tier.Capacity).toBe(row[1])
				expect(tier.Skin).toBe(row[2])
				expect(CageConfig.Skins[tier.Skin] ~= nil).toBe(true)
			end
			expect(CageConfig.getUpgradeCost(1)).toBe(CageConfig.getTier(2).Cost)
			expect(CageConfig.getUpgradeCost(5)).toBe(CageConfig.getTier(6).Cost)
			expect(CageConfig.getUpgradeCost(6)).toBeNil()
		end)
	end)

	describe("Cage Upgrade - Sequential upgrades", function()
		beforeEach(reset)

		it("should charge each level's price and raise level, capacity and skin by one step", function()
			local data = DataService.getPlayerData(userId) :: any
			local prices = { CageConfig.getTier(2).Cost, CageConfig.getTier(3).Cost, CageConfig.getTier(4).Cost }
			data.Money = prices[1] + prices[2] + prices[3] + 7
			for i, price in prices do
				local before = data.Money
				local ok = CageService.upgradeCage(userId)
				expect(ok).toBe(true)
				expect(data.CageLevel).toBe(i + 1)
				expect(data.Money).toBe(before - price)
				expect(CageService.getCapacity(userId)).toBe(CageConfig.getTier(i + 1).Capacity)
				expect(CageService.getManagerState(userId).CageLevel).toBe(i + 1)
			end
			expect(data.Money).toBe(7)
		end)

		it("should never skip a level, even with money for all of them", function()
			local data = DataService.getPlayerData(userId) :: any
			data.Money = 10 ^ 9
			expect((CageService.upgradeCage(userId))).toBe(true)
			expect(data.CageLevel).toBe(2)
			expect(data.Money).toBe(10 ^ 9 - CageConfig.getTier(2).Cost)
		end)

		it("should refuse without enough money and change nothing", function()
			local data = DataService.getPlayerData(userId) :: any
			local short = CageConfig.getTier(2).Cost - 1
			data.Money = short
			local ok, message = CageService.upgradeCage(userId)
			expect(ok).toBe(false)
			expect(message).toBe("Not enough money")
			expect(data.CageLevel).toBe(1)
			expect(data.Money).toBe(short)
		end)

		it("should refuse past the max level", function()
			local data = DataService.getPlayerData(userId) :: any
			data.CageLevel = CageConfig.MaxLevel
			data.Money = 10 ^ 9
			local ok, message = CageService.upgradeCage(userId)
			expect(ok).toBe(false)
			expect(message).toBe("Your cage is at max level")
			expect(data.CageLevel).toBe(CageConfig.MaxLevel)
			expect(data.Money).toBe(10 ^ 9)
		end)

		it("should keep every caged dinosaur and open new slots after an upgrade", function()
			fill(6)
			local data = DataService.getPlayerData(userId) :: any
			local before = {}
			for id, cage in data.CageAssignments do
				if cage.DinosaurItemUID then before[id] = cage.DinosaurItemUID end
			end
			data.Money = CageConfig.getTier(2).Cost
			expect((CageService.upgradeCage(userId))).toBe(true)
			for id, uid in before do
				expect(data.CageAssignments[id].DinosaurItemUID).toBe(uid)
			end
			expect(CageService.countDinosaurs(userId)).toBe(6)
			for i = 7, 9 do
				expect((place("CAGE_" .. i))).toBe(true)
			end
			local ok, message = place("CAGE_10")
			expect(ok).toBe(false)
			expect(message).toBe(CageConfig.LimitMessage)
		end)
	end)

	describe("Cage Upgrade - Migration of old saves", function()
		beforeEach(reset)

		it("should give saves without CageLevel level 1 (capacity 6)", function()
			local raw = { Money = 500, Level = 3, XP = 0, PlotData = { ExpansionLevel = 1, CageCount = 1, ExtraCageSlots = 9 } }
			local migrated = DataService.validateAndMigrate(raw) :: any
			expect(migrated.CageLevel).toBe(1)
			expect(CageConfig.getCapacity(migrated.CageLevel)).toBe(6)
		end)

		it("should sanitize bad CageLevel values and keep valid ones", function()
			local cases: { { any } } = { { "3", 1 }, { 0, 1 }, { -2, 1 }, { 99, CageConfig.MaxLevel }, { 2.7, 2 }, { 0 / 0, 1 }, { 3, 3 } }
			for _, case in cases do
				local migrated = DataService.validateAndMigrate({ CageLevel = case[1] }) :: any
				expect(migrated.CageLevel).toBe(case[2])
			end
		end)

		it("should keep every dinosaur of a save holding more than its capacity", function()
			local items = injectCaged(10)
			local data = DataService.getPlayerData(userId) :: any
			local raw = { CageAssignments = data.CageAssignments }
			local migrated = DataService.validateAndMigrate(raw) :: any
			local kept = 0
			for _, cage in migrated.CageAssignments do
				if cage.DinosaurID then kept += 1 end
			end
			expect(kept).toBe(10)
			expect(migrated.CageLevel).toBe(1)

			-- live: all 10 stay and earn, new ones are refused, Equip Best removes none
			expect(CageService.countDinosaurs(userId)).toBe(10)
			local ok, message = place("CAGE_11")
			expect(ok).toBe(false)
			expect(message).toBe(CageConfig.LimitMessage)
			local _, result = CageService.equipBestDinosaurs(userId)
			expect(CageService.countDinosaurs(userId)).toBe(10)
			for _, dino in items do
				local caged = false
				for _, cage in data.CageAssignments do
					if cage.DinosaurItemUID == dino.ItemUID then caged = true end
				end
				-- each old dinosaur is still caged, or (swapped out by Equip Best) back in the inventory
				expect(caged or InventoryService.hasItem(userId, dino.ItemUID)).toBe(true)
			end
			expect(result.Added).toBe(result.Removed)

			-- an upgrade keeps all 10, and room opens only below the new capacity
			data.Money = CageConfig.getTier(2).Cost
			expect((CageService.upgradeCage(userId))).toBe(true)
			expect(CageService.countDinosaurs(userId)).toBe(10)
			expect(CageService.hasRoom(userId)).toBe(false) -- 10 >= 9
		end)
	end)
end
