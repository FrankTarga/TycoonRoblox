--!strict
--[[
	Cleaning.spec
	Fossil cleaning on the bench (CleaningService + ItemUtils.getCleaningStats).
	Verifies that:
	  1. Only a carried, dirty fossil with a brush equipped opens the bench.
	  2. Finishing too early (before MinAllowedTime) is refused and the session stays open.
	  3. Finishing after MinAllowedTime cleans the fossil (Quality 70–100) and awards XP.
	  4. Rarer fossils need many more strokes and much more time than Common ones.
	  5. Better brushes (Basic → Fine → Diamond) cut strokes and time on the same fossil.
	  6. The server refuses a rare fossil finished in the time of a common one.
	  7. Cancelling keeps the fossil dirty and in the inventory.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect
local beforeEach = TestFramework.beforeEach

local BASIC = EquipmentConfig.getEquipment("BASIC_BRUSH")
local FINE = EquipmentConfig.getEquipment("FINE_BRUSH")
local DIAMOND = EquipmentConfig.getEquipment("DIAMOND_BRUSH")

local function fossilOf(rarity: string): any
	local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
	fossil.Rarity = rarity
	return fossil
end

return function(CarryingService: any, CleaningService: any)
	describe("CleaningService - Bench session", function()
		local testUserId = 999004

		beforeEach(function()
			DataService.removePlayerData(testUserId)
			DataService.initPlayerData({ UserId = testUserId, Name = "CleanerPlayer" } :: any)
			CarryingService.clearCarriedItem(testUserId)
			CleaningService.cancelCleaning(testUserId)
		end)

		local function carry(item: any)
			InventoryService.addItem(testUserId, item)
			CarryingService.setCarriedItem(testUserId, item.ItemUID)
		end

		it("should reject opening the bench while carrying nothing", function()
			local ok, reason = CleaningService.startCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("No item is being carried")
		end)

		it("should reject a non-fossil item (DNA)", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(ItemUtils.createDNAItem(fossil))
			local ok, reason = CleaningService.startCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("Only fossils can be cleaned")
		end)

		it("should reject a fossil that is already clean", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			fossil.IsCleaned = true
			carry(fossil)
			local ok, reason = CleaningService.startCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("Fossil is already cleaned")
		end)

		it("should reject cleaning without a brush equipped", function()
			carry(ItemUtils.createFossilItem("TREX_TOOTH"))
			local data = DataService.getPlayerData(testUserId) :: any
			data.Equipment.ActiveBrush = ""
			local ok, reason = CleaningService.startCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("No brush equipped")
		end)

		it("should open a session with the fossil's cleaning stats", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(fossil)
			local ok, info = CleaningService.startCleaning(testUserId)
			expect(ok).toBe(true)
			expect(info.ItemUID).toBe(fossil.ItemUID)
			expect(info.BrushID).toBe("BASIC_BRUSH")
			local session = CleaningService.getSession(testUserId)
			expect(session).toNotBeNil()
			expect(session.MinAllowedDuration).toBe(info.Stats.MinAllowedTime)
		end)

		it("should refuse to finish before MinAllowedTime and keep the session open", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(fossil)
			CleaningService.startCleaning(testUserId)
			local ok, reason, retryIn = CleaningService.finishCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("Cleaned too fast")
			expect((retryIn :: number) > 0).toBe(true)
			expect(fossil.IsCleaned).toBe(false)
			expect(CleaningService.getSession(testUserId)).toNotBeNil()
		end)

		it("should clean the fossil after MinAllowedTime, setting Quality and awarding XP", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(fossil)
			local data = DataService.getPlayerData(testUserId) :: any
			local startXP = data.XP
			local _, info = CleaningService.startCleaning(testUserId)
			CleaningService.simulateElapsed(testUserId, info.Stats.MinAllowedTime + 0.1)

			local ok, item = CleaningService.finishCleaning(testUserId)
			expect(ok).toBe(true)
			expect(item.IsCleaned).toBe(true)
			expect(item.Quality >= 70 and item.Quality <= 100).toBe(true)
			local inInventory = InventoryService.getItem(testUserId, fossil.ItemUID) :: any
			expect(inInventory.IsCleaned).toBe(true)
			expect(data.XP).toBe(startXP + EconomyConfig.XPPerCleaning)
			expect(CleaningService.getSession(testUserId)).toBeNil()
		end)

		it("should refuse to finish a Rare fossil in the time of a Common one", function()
			local commonTime = ItemUtils.getCleaningStats(fossilOf("Common"), BASIC).MinAllowedTime
			local rare = fossilOf("Rare")
			carry(rare)
			CleaningService.startCleaning(testUserId)
			CleaningService.simulateElapsed(testUserId, commonTime + 0.1)
			local ok, reason = CleaningService.finishCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("Cleaned too fast")
			expect(rare.IsCleaned).toBe(false)
		end)

		it("should refuse to finish with no open session", function()
			local ok, reason = CleaningService.finishCleaning(testUserId)
			expect(ok).toBe(false)
			expect(reason).toBe("No cleaning in progress")
		end)

		it("should refuse to finish if the fossil on the bench was swapped", function()
			local first = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(first)
			CleaningService.startCleaning(testUserId)
			local second = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(second)
			CleaningService.simulateElapsed(testUserId, 999)
			local ok = CleaningService.finishCleaning(testUserId)
			expect(ok).toBe(false)
			expect(second.IsCleaned).toBe(false)
		end)

		it("should keep the fossil dirty and owned after cancelling", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			carry(fossil)
			CleaningService.startCleaning(testUserId)
			CleaningService.cancelCleaning(testUserId)
			expect(CleaningService.getSession(testUserId)).toBeNil()
			expect(InventoryService.hasItem(testUserId, fossil.ItemUID)).toBe(true)
			expect(fossil.IsCleaned).toBe(false)
		end)
	end)

	describe("Cleaning stats - Rarity × Brush", function()
		it("should make Rare and Epic crusts far harder than Common with the same brush", function()
			local common = ItemUtils.getCleaningStats(fossilOf("Common"), BASIC)
			local rare = ItemUtils.getCleaningStats(fossilOf("Rare"), BASIC)
			local epic = ItemUtils.getCleaningStats(fossilOf("Epic"), BASIC)
			expect(rare.TotalDirtHP > common.TotalDirtHP * 3).toBe(true)
			expect(epic.TotalDirtHP > common.TotalDirtHP * 5).toBe(true)
			expect(rare.MinAllowedTime > common.MinAllowedTime * 3).toBe(true)
			expect(epic.Strokes > rare.Strokes).toBe(true)
		end)

		it("should match the target times with the Basic Brush", function()
			local common = ItemUtils.getCleaningStats(fossilOf("Common"), BASIC)
			local rare = ItemUtils.getCleaningStats(fossilOf("Rare"), BASIC)
			expect(common.Strokes >= 12 and common.Strokes <= 16).toBe(true)
			expect(common.ExpectedCleanTime >= 6 and common.ExpectedCleanTime <= 8).toBe(true)
			expect(rare.ExpectedCleanTime >= 20 and rare.ExpectedCleanTime <= 25).toBe(true)
		end)

		it("should cut strokes and time as the brush improves (Basic → Fine → Diamond)", function()
			local fossil = fossilOf("Rare")
			local basic = ItemUtils.getCleaningStats(fossil, BASIC)
			local fine = ItemUtils.getCleaningStats(fossil, FINE)
			local diamond = ItemUtils.getCleaningStats(fossil, DIAMOND)
			expect(fine.Strokes < basic.Strokes / 2).toBe(true)
			expect(diamond.Strokes < fine.Strokes / 2).toBe(true)
			expect(fine.ExpectedCleanTime < basic.ExpectedCleanTime).toBe(true)
			expect(diamond.ExpectedCleanTime < fine.ExpectedCleanTime).toBe(true)
			-- same crust: the ratio of times follows the brushes' stroke power
			local ratio = basic.ExpectedCleanTime / diamond.ExpectedCleanTime
			expect(math.abs(ratio - diamond.StrokePower / basic.StrokePower) < 1e-6).toBe(true)
		end)

		it("should keep Legendary fast with the Diamond Brush", function()
			local legendary = ItemUtils.getCleaningStats(fossilOf("Legendary"), DIAMOND)
			expect(legendary.ExpectedCleanTime >= 4 and legendary.ExpectedCleanTime <= 7).toBe(true)
		end)

		it("should warn when the brush is below the rarity's recommended tier", function()
			expect(ItemUtils.getCleaningStats(fossilOf("Common"), BASIC).TooHard).toBe(false)
			expect(ItemUtils.getCleaningStats(fossilOf("Rare"), BASIC).TooHard).toBe(true)
			expect(ItemUtils.getCleaningStats(fossilOf("Rare"), FINE).TooHard).toBe(false)
			expect(ItemUtils.getCleaningStats(fossilOf("Epic"), FINE).TooHard).toBe(true)
			expect(ItemUtils.getCleaningStats(fossilOf("Epic"), DIAMOND).TooHard).toBe(false)
		end)
	end)
end
