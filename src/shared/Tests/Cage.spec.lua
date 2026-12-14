--!strict
--[[
	Cage.spec
	Unit tests for Phase 7 — Dinosaurs and Cages.

	Verifies that:
	  1. Only Dinosaur items may be placed into a cage.
	  2. Fossils and carried-nothing are rejected; an egg goes in without taking a slot.
	  3. Placing a dinosaur consumes it from carrying state and inventory.
	  4. Cage assignment records the placed dinosaur (DinosaurID, ItemUID, LastCollectionTime).
	  5. Placing a dinosaur awards EconomyConfig.XPPerDinosaurPlaced (10 XP).
	  6. Placing into an already occupied cage is rejected.
	  7. Empty cages do not generate income.
	  8. Occupied cages accumulate passive income over time based on BaseIncome.
	  9. Accumulated income stops at the cap: IncomeCapSeconds of income, at least MaxAccumulatedIncome.
	  10. Collecting income adds money to PlayerData, updates statistics, and resets accumulated balance.
	  11. Collecting from an empty cage or zero-balance cage is rejected.
	  12. Retrieving a dinosaur clears the cage, deposits dinosaur back into inventory, and collects pending income.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types         = require(ReplicatedStorage.Modules.Types)
local ItemUtils     = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DataService   = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe    = TestFramework.describe
local it          = TestFramework.it
local expect      = TestFramework.expect
local beforeEach  = TestFramework.beforeEach

-- Helper to create a Dinosaur item
--- Records the dinosaur's size and skin in the Variant Album, so placing it pays no album reward.
local function markVariantSeen(userId: number, dino: any)
	local data = DataService.getPlayerData(userId) :: any
	if not data then return end
	data.IndexAlbum = data.IndexAlbum or {}
	local entry = data.IndexAlbum[dino.DinosaurID] or { Sizes = {}, Skins = {}, Claimed = {} }
	entry.Sizes[dino.SizeTier or VariantConfig.DefaultSize] = true
	entry.Skins[dino.SkinTier or VariantConfig.DefaultSkin] = true
	data.IndexAlbum[dino.DinosaurID] = entry
end

local function makeDinosaur(dinoID: string): Types.ItemData?
	local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
	if not fossil then return nil end
	fossil.IsCleaned = true
	local dna = ItemUtils.createEggItem(fossil)
	if not dna then return nil end
	return ItemUtils.createDinosaurItem(dna)
end

return function(CarryingService: any, CageService: any)

	-- =========================================================
	-- SUITE 1: Cage Placement Validation
	-- =========================================================
	describe("CageService - Placement Validation", function()
		local userId = 999020
		local cageId = "CAGE_1"

		beforeEach(function()
			DataService.removePlayerData(userId)
			DataService.initPlayerData({ UserId = userId, Name = "CagePlayer1" } :: any)
			CarryingService.clearCarriedItem(userId)
			CageService.resetPlayerCages(userId)
		end)

		it("should reject placement when player is carrying nothing", function()
			local success, reason = CageService.placeDinosaur(userId, cageId)
			expect(success).toBe(false)
			expect(reason).toBe("No item is being carried")
		end)

		it("should reject placement of a Fossil item", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				InventoryService.addItem(userId, fossil)
				CarryingService.setCarriedItem(userId, fossil.ItemUID)

				local success, reason = CageService.placeDinosaur(userId, cageId)
				expect(success).toBe(false)
				expect(reason).toBe("Only dinosaurs and eggs can be placed in cages")
			end
		end)

		it("should take an egg into the cage without using a slot", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				fossil.IsCleaned = true
				local egg = ItemUtils.createEggItem(fossil)
				if egg then
					InventoryService.addItem(userId, egg)
					CarryingService.setCarriedItem(userId, egg.ItemUID)

					local success = CageService.placeDinosaur(userId, cageId)
					expect(success).toBe(true)
					expect(InventoryService.getItem(userId, egg.ItemUID)).toBeNil()
					expect(CageService.countDinosaurs(userId)).toBe(0) -- eggs take no slot
					local data = DataService.getPlayerData(userId) :: any
					expect(#data.CageEggs).toBe(1)
					data.CageEggs = {}
				end
			end
		end)

		it("should accept placing a dinosaur, consuming it from inventory and awarding 25 XP", function()
			local dino = makeDinosaur("TREX")
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)

				local dataBefore = DataService.getPlayerData(userId)
				local startXP = if dataBefore then dataBefore.XP else 0
				-- already discovered, so only the placement XP counts (not the Index reward)
				if dataBefore then
					dataBefore.DiscoveredDinosaurs = dataBefore.DiscoveredDinosaurs or {}
					dataBefore.DiscoveredDinosaurs.TREX = true
					markVariantSeen(userId, dino)
				end

				local success, _ = CageService.placeDinosaur(userId, cageId)
				expect(success).toBe(true)

				-- Dinosaur must be consumed from inventory and carrying
				expect(InventoryService.hasItem(userId, dino.ItemUID)).toBe(false)
				expect(CarryingService.isCarrying(userId)).toBe(false)

				-- Cage assignment must record the dinosaur
				local cage = CageService.getCageData(userId, cageId)
				expect(cage).toNotBeNil()
				if cage then
					expect(cage.DinosaurID).toBe("TREX")
					expect(cage.DinosaurItemUID).toBe(dino.ItemUID)
				end

				-- XP awarded
				local dataAfter = DataService.getPlayerData(userId)
				if dataAfter then
					expect(dataAfter.XP).toBe(startXP + EconomyConfig.XPPerDinosaurPlaced)
				end
			end
		end)

		it("should reject placement if cage is already occupied", function()
			local dino1 = makeDinosaur("TREX")
			if dino1 then
				InventoryService.addItem(userId, dino1)
				CarryingService.setCarriedItem(userId, dino1.ItemUID)
				local s1, _ = CageService.placeDinosaur(userId, cageId)
				expect(s1).toBe(true)

				-- Try placing second dinosaur into the same cage
				local dino2 = makeDinosaur("TREX")
				if dino2 then
					InventoryService.addItem(userId, dino2)
					CarryingService.setCarriedItem(userId, dino2.ItemUID)

					local s2, reason = CageService.placeDinosaur(userId, cageId)
					expect(s2).toBe(false)
					expect(reason).toBe("Cage is already occupied")

					-- Second dinosaur remains safely in inventory
					expect(InventoryService.hasItem(userId, dino2.ItemUID)).toBe(true)
				end
			end
		end)
	end)

	-- =========================================================
	-- SUITE 2: Passive Income Generation & Collection
	-- =========================================================
	describe("CageService - Passive Income & Collection", function()
		local userId = 999021
		local cageId = "CAGE_1"

		beforeEach(function()
			DataService.removePlayerData(userId)
			DataService.initPlayerData({ UserId = userId, Name = "CagePlayer2" } :: any)
			CarryingService.clearCarriedItem(userId)
			CageService.resetPlayerCages(userId)
		end)

		it("should accumulate 0 income for an empty cage", function()
			local income = CageService.calculatePendingIncome(userId, cageId)
			expect(income).toBe(0)
		end)

		it("should accumulate passive income based on dinosaur BaseIncome and elapsed intervals", function()
			local dino = makeDinosaur("TREX")
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)
				CageService.placeDinosaur(userId, cageId)

				local dinoInfo = DinosaurConfig.getDinosaur("TREX")
				local baseIncome = if dinoInfo then dinoInfo.BaseIncome else 10

				-- Simulate 2 elapsed intervals (e.g. 120 seconds if interval is 60)
				CageService.simulateElapsedTime(userId, cageId, EconomyConfig.IncomeTickInterval * 2)

				local pending = CageService.calculatePendingIncome(userId, cageId)
				-- BaseIncome × 2 (global buff) × size × skin, per tick
				expect(pending).toBe(math.floor(2 * ItemUtils.getDinosaurIncomePerTick(dino)))
			end
		end)

		it("should cap accumulated income at IncomeCapSeconds of the dinosaur's income", function()
			local dino = makeDinosaur("TREX")
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)
				CageService.placeDinosaur(userId, cageId)

				-- Simulate a huge amount of time (10,000 intervals)
				CageService.simulateElapsedTime(userId, cageId, EconomyConfig.IncomeTickInterval * 10000)

				local pending = CageService.calculatePendingIncome(userId, cageId)
				local capped = math.floor(ItemUtils.getDinosaurIncomePerSecond(dino) * EconomyConfig.IncomeCapSeconds)
				expect(pending).toBe(math.max(EconomyConfig.MaxAccumulatedIncome, capped))

				-- collecting pays exactly the cap once, never the whole time away
				local data = DataService.getPlayerData(userId) :: any
				local before = data.Money
				expect((CageService.collectIncome(userId, cageId))).toBe(true)
				expect(data.Money - before).toBe(pending)
				expect(CageService.calculatePendingIncome(userId, cageId)).toBe(0)
			end
		end)

		it("should never cap a slow earner below MaxAccumulatedIncome", function()
			local fossil = ItemUtils.createFossilItem("IGUANODON_THUMB") :: any
			local dino = ItemUtils.createDinosaurItem(ItemUtils.createEggItem(fossil) :: any)
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)
				CageService.placeDinosaur(userId, cageId)
				CageService.simulateElapsedTime(userId, cageId, EconomyConfig.IncomeTickInterval * 10000)
				expect(CageService.calculatePendingIncome(userId, cageId)).toBe(EconomyConfig.MaxAccumulatedIncome)
			end
		end)

		it("should reject collection if there is no income to collect", function()
			local success, reason = CageService.collectIncome(userId, cageId)
			expect(success).toBe(false)
			expect(reason).toBe("No income to collect")
		end)

		it("should collect income, add to PlayerData.Money, and reset accumulated balance", function()
			local dino = makeDinosaur("TREX")
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)
				markVariantSeen(userId, dino) -- no album reward in the money count
				CageService.placeDinosaur(userId, cageId)

				local dinoInfo = DinosaurConfig.getDinosaur("TREX")
				local baseIncome = if dinoInfo then dinoInfo.BaseIncome else 10

				-- Simulate 3 intervals
				CageService.simulateElapsedTime(userId, cageId, EconomyConfig.IncomeTickInterval * 3)
				local expectedGain = math.floor(3 * ItemUtils.getDinosaurIncomePerTick(dino))

				local data = DataService.getPlayerData(userId)
				local startMoney = if data then data.Money else 0

				local success, collected = CageService.collectIncome(userId, cageId)
				expect(success).toBe(true)
				expect(collected).toBe(expectedGain)

				if data then
					expect(data.Money).toBe(startMoney + expectedGain)
					expect(data.Statistics.TotalMoneyEarned).toBe(expectedGain)
				end

				-- Balance should now be 0
				local pendingAfter = CageService.calculatePendingIncome(userId, cageId)
				expect(pendingAfter).toBe(0)
			end
		end)

		it("should allow retrieving a dinosaur, returning it to inventory and collecting pending income", function()
			local dino = makeDinosaur("TREX")
			if dino then
				InventoryService.addItem(userId, dino)
				CarryingService.setCarriedItem(userId, dino.ItemUID)
				CageService.placeDinosaur(userId, cageId)

				-- Simulate some income
				CageService.simulateElapsedTime(userId, cageId, EconomyConfig.IncomeTickInterval * 1)

				local data = DataService.getPlayerData(userId)
				local startMoney = if data then data.Money else 0

				local success, returnedDino = CageService.retrieveDinosaur(userId, cageId)
				expect(success).toBe(true)
				expect(returnedDino).toNotBeNil()

				if returnedDino then
					expect(returnedDino.ItemType).toBe("Dinosaur")
					expect(returnedDino.DinosaurID).toBe("TREX")
					-- Dinosaur is back in inventory
					expect(InventoryService.hasItem(userId, returnedDino.ItemUID)).toBe(true)
				end

				-- Cage is empty now
				local cage = CageService.getCageData(userId, cageId)
				if cage then
					expect(cage.DinosaurID).toBeNil()
					expect(cage.DinosaurItemUID).toBeNil()
				end

				-- Pending income was collected
				if data then
					expect(data.Money).toBeGreaterThan(startMoney)
				end
			end
		end)
	end)

end

