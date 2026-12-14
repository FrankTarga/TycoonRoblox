--!strict
--[[
	Progression.spec
	Unit tests for Phase 8 — Economy and Progression.

	Verifies that:
	  1. Buying equipment validates level and funds, deducts money, and adds to OwnedEquipment.
	  2. Rejects buying unknown, already-owned, under-leveled, or unaffordable equipment.
	  3. Equipping tools sets ActiveShovel or ActiveBrush for owned items and rejects unowned items.
	  4. Unlocking excavation zones validates level and funds, deducts money, and adds to UnlockedZones.
	  5. Rejects unlocking unknown, already-unlocked, under-leveled, or unaffordable zones.
	  6. Expanding plot validates funds, deducts money, and increments ExpansionLevel.
	  7. Purchasing cages validates funds, deducts money, and increments CageCount.
	  8. Selling fossils removes item from inventory and awards cash based on FossilSellMultiplier.
	  9. Each level costs more XP than the last; one-time bonuses arriving together share a
	     budget of one level (EconomyConfig.capBonusXP).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework   = require(ReplicatedStorage.Tests.TestFramework)
local Types           = require(ReplicatedStorage.Modules.Types)
local ItemUtils       = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig   = require(ReplicatedStorage.Configurations.EconomyConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local ZoneConfig      = require(ReplicatedStorage.Configurations.ZoneConfig)
local CageConfig      = require(ReplicatedStorage.Configurations.CageConfig)
local DataService     = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe   = TestFramework.describe
local it         = TestFramework.it
local expect     = TestFramework.expect
local beforeEach = TestFramework.beforeEach

return function(ProgressionService: any)

	-- =========================================================
	-- SUITE 1: Equipment Purchase & Equipping
	-- =========================================================
	describe("ProgressionService - Equipment Shop", function()
		local userId = 999030

		beforeEach(function()
			DataService.removePlayerData(userId)
			local data = DataService.initPlayerData({ UserId = userId, Name = "ProgPlayer1" } :: any)
			data.Money = (EquipmentConfig.getEquipment("IRON_SHOVEL") :: any).Cost + 300
			data.Level = 2
		end)

		it("should reject purchasing unknown equipment", function()
			local success, reason = ProgressionService.buyEquipment(userId, "NON_EXISTENT_TOOL")
			expect(success).toBe(false)
			expect(reason).toBe("Equipment not found")
		end)

		it("should reject purchasing already owned equipment", function()
			local success, reason = ProgressionService.buyEquipment(userId, "BASIC_SHOVEL")
			expect(success).toBe(false)
			expect(reason).toBe("Equipment already owned")
		end)

		it("should reject purchasing if player level is insufficient", function()
			-- GOLDEN_SHOVEL requires Level 5, player is Level 2
			local success, reason = ProgressionService.buyEquipment(userId, "GOLDEN_SHOVEL")
			expect(success).toBe(false)
			expect(reason).toBe("Level requirement not met")
		end)

		it("should reject purchasing if player has insufficient funds", function()
			local data = DataService.getPlayerData(userId)
			if data then data.Money = (EquipmentConfig.getEquipment("IRON_SHOVEL") :: any).Cost - 1 end
			local success, reason = ProgressionService.buyEquipment(userId, "IRON_SHOVEL")
			expect(success).toBe(false)
			expect(reason).toBe("Insufficient funds")
		end)

		it("should buy equipment, deduct money, add to OwnedEquipment, and equip it", function()
			local data = DataService.getPlayerData(userId)
			local startMoney = if data then data.Money else 500

			local success, _ = ProgressionService.buyEquipment(userId, "IRON_SHOVEL")
			expect(success).toBe(true)

			if data then
				expect(data.Money).toBe(startMoney - (EquipmentConfig.getEquipment("IRON_SHOVEL") :: any).Cost)
				expect(table.find(data.Equipment.OwnedEquipment, "IRON_SHOVEL")).toNotBeNil()
				expect(data.Equipment.ActiveShovel).toBe("IRON_SHOVEL")
			end
		end)

		it("should allow equipping an owned equipment and reject unowned equipment", function()
			local s1, r1 = ProgressionService.equipItem(userId, "DIAMOND_BRUSH")
			expect(s1).toBe(false)
			expect(r1).toBe("Equipment not owned")

			local s2, _ = ProgressionService.equipItem(userId, "BASIC_BRUSH")
			expect(s2).toBe(true)

			local data = DataService.getPlayerData(userId)
			if data then
				expect(data.Equipment.ActiveBrush).toBe("BASIC_BRUSH")
			end
		end)
	end)

	-- =========================================================
	-- SUITE 2: Excavation Zones & Plot Expansion
	-- =========================================================
	describe("ProgressionService - Zones & Plot Expansion", function()
		local userId = 999031

		beforeEach(function()
			DataService.removePlayerData(userId)
			local data = DataService.initPlayerData({ UserId = userId, Name = "ProgPlayer2" } :: any)
			data.Money = (ZoneConfig.getZone("DESERT_CANYON") :: any).UnlockCost + 1000
			data.Level = 8 -- DESERT_CANYON needs level 8
		end)

		it("should reject unlocking unknown zone", function()
			local success, reason = ProgressionService.unlockZone(userId, "UNKNOWN_ZONE")
			expect(success).toBe(false)
			expect(reason).toBe("Zone not found")
		end)

		it("should reject unlocking already unlocked zone", function()
			local success, reason = ProgressionService.unlockZone(userId, "BEGINNER_SITE")
			expect(success).toBe(false)
			expect(reason).toBe("Zone already unlocked")
		end)

		it("should reject unlocking zone if player lacks funds", function()
			local data = DataService.getPlayerData(userId)
			if data then data.Money = (ZoneConfig.getZone("DESERT_CANYON") :: any).UnlockCost - 1 end
			local success, reason = ProgressionService.unlockZone(userId, "DESERT_CANYON")
			expect(success).toBe(false)
			expect(reason).toBe("Insufficient funds")
		end)

		it("should refuse a World 2 area until the required areas are unlocked, without charging", function()
			local data = DataService.getPlayerData(userId) :: any
			data.Money = 10 ^ 10
			data.Level = 100
			local ok, reason = ProgressionService.unlockZone(userId, "CORAL_LAGOON")
			expect(ok).toBe(false)
			expect(reason ~= nil and string.find(reason, "first") ~= nil).toBe(true)
			expect(data.Money).toBe(10 ^ 10)
			expect(table.find(data.UnlockedZones, "CORAL_LAGOON")).toBeNil()

			local before = #data.UnlockedZones
			for _, id in (ZoneConfig.getZone("CORAL_LAGOON") :: any).RequiresZones do
				if not table.find(data.UnlockedZones, id) then table.insert(data.UnlockedZones, id) end
			end
			expect(ProgressionService.unlockZone(userId, "CORAL_LAGOON")).toBe(true)
			expect(data.Money).toBe(10 ^ 10 - (ZoneConfig.getZone("CORAL_LAGOON") :: any).UnlockCost)
			expect(#data.UnlockedZones > before).toBe(true)
		end)

		it("should unlock zone, deduct money, and add to UnlockedZones", function()
			local data = DataService.getPlayerData(userId)
			local startMoney = if data then data.Money else 5000

			local success, _ = ProgressionService.unlockZone(userId, "DESERT_CANYON")
			expect(success).toBe(true)

			if data then
				expect(data.Money).toBe(startMoney - (ZoneConfig.getZone("DESERT_CANYON") :: any).UnlockCost)
				expect(table.find(data.UnlockedZones, "DESERT_CANYON")).toNotBeNil()
			end
		end)

		it("should expand plot, deducting scaled cost and incrementing ExpansionLevel", function()
			local data = DataService.getPlayerData(userId)
			local cost = EconomyConfig.getPlotExpansionCost(1) -- Base cost: 500
			local startMoney = if data then data.Money else 0

			local success, _ = ProgressionService.expandPlot(userId)
			expect(success).toBe(true)

			if data then
				expect(data.Money).toBe(startMoney - cost)
				expect(data.PlotData.ExpansionLevel).toBe(2)
			end
		end)

		it("should buy the next cage level through the RequestBuyCage alias", function()
			local data = DataService.getPlayerData(userId) :: any
			data.CageLevel = 1
			data.Money = require(ReplicatedStorage.Configurations.CageConfig).getTier(2).Cost + 5

			local success, _ = ProgressionService.buyCage(userId)
			expect(success).toBe(true)
			expect(data.Money).toBe(5)
			expect(data.CageLevel).toBe(2)
			data.CageLevel = 1
		end)

		it("should reject a cage upgrade without funds or past the max level", function()
			local data = DataService.getPlayerData(userId) :: any
			data.CageLevel = 1
			data.Money = 0
			local poor = ProgressionService.buyCage(userId)
			expect(poor).toBe(false)
			expect(data.CageLevel).toBe(1)

			data.Money = 10 ^ 9
			data.CageLevel = CageConfig.MaxLevel
			local full, reason = ProgressionService.buyCage(userId)
			expect(full).toBe(false)
			expect(reason).toBe("Your cage is at max level")
			expect(data.Money).toBe(10 ^ 9)
			data.CageLevel = 1
		end)

		it("should sell a fossil from inventory for cash", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				InventoryService.addItem(userId, fossil)

				local data = DataService.getPlayerData(userId)
				local startMoney = if data then data.Money else 1000

				local success, earned = ProgressionService.sellFossil(userId, fossil.ItemUID)
				expect(success).toBe(true)

				-- Fossil removed from inventory
				expect(InventoryService.hasItem(userId, fossil.ItemUID)).toBe(false)

				-- Cash awarded
				if data then
					expect(data.Money).toBeGreaterThan(startMoney)
				end
			end
		end)
	end)

	-- =========================================================
	-- SUITE: Leveling curve and the shared bonus-XP budget
	-- =========================================================
	describe("EconomyConfig - Leveling", function()
		it("should make every level cost more XP than the one before", function()
			local previousGap = 0
			for level = 1, 40 do
				local gap = EconomyConfig.getXPForLevel(level + 1) - EconomyConfig.getXPForLevel(level)
				expect(gap).toBeGreaterThan(previousGap)
				previousGap = gap
			end
			expect(EconomyConfig.getXPForLevel(2)).toBe(300)
			expect(EconomyConfig.getXPForLevel(5)).toBe(2400)
		end)

		it("should cap a burst of bonuses (discovery + milestone + missions) at one level", function()
			local data = { Level = 4, XP = EconomyConfig.getXPForLevel(4) }
			local levelXP = EconomyConfig.getXPForLevel(5) - EconomyConfig.getXPForLevel(4)
			local t = 1000
			local total = 0
			-- a Legendary discovery, an Index milestone and two missions, seconds apart
			for i, xp in { 6000, 2000, 1000, 1200 } do
				total += EconomyConfig.capBonusXP(data, xp, t + i)
			end
			expect(total).toBe(levelXP)
			data.XP += total
			EconomyConfig.syncLevel(data)
			expect(data.Level).toBe(5)
		end)

		it("should give a new budget once the burst window is over", function()
			local data = { Level = 3, XP = EconomyConfig.getXPForLevel(3) }
			local levelXP = EconomyConfig.getXPForLevel(4) - EconomyConfig.getXPForLevel(3)
			expect(EconomyConfig.capBonusXP(data, 99999, 50)).toBe(levelXP)
			expect(EconomyConfig.capBonusXP(data, 99999, 51)).toBe(0)
			expect(EconomyConfig.capBonusXP(data, 100, 50 + EconomyConfig.BonusWindowSeconds + 1)).toBe(100)
		end)
	end)

end

