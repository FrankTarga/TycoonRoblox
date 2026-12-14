--!strict
--[[
	CageManager.spec
	Cage Manager side panel (CageService):
	  1. Selling a caged dinosaur frees its slot, pays the sell price (plus any
	     pending income) and does not put the dinosaur back in the inventory.
	  2. Selling an empty or invalid slot is rejected.
	  3. "Equipar Melhores" swaps weaker caged dinosaurs for better inventory ones,
	     returning the replaced ones to the inventory with no loss or duplicate.
	  4. Caged dinosaurs that stay keep their pending income.
	  5. Capacity follows the cage level (CageConfig).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect
local beforeEach = TestFramework.beforeEach

--- A dinosaur item of the given species (built from its fossil).
local FOSSIL_OF = { TREX = "TREX_TOOTH", VELOCIRAPTOR = "RAPTOR_CLAW", TRICERATOPS = "TRICERATOPS_HORN", SPINOSAURUS = "SPINOSAURUS_SPINE" }
local function makeDino(dinoId: string): any
	local fossil = ItemUtils.createFossilItem(FOSSIL_OF[dinoId]) :: any
	fossil.IsCleaned = true
	local dna = ItemUtils.createEggItem(fossil) :: any
	return ItemUtils.createDinosaurItem(dna)
end

--- Every ItemUID the player owns (inventory + cage), with how many times each appears.
local function ownedUIDs(userId: number): { [string]: number }
	local data = DataService.getPlayerData(userId) :: any
	local seen = {}
	for _, item in data.Inventory do
		seen[item.ItemUID] = (seen[item.ItemUID] or 0) + 1
	end
	for _, cage in data.CageAssignments do
		if cage.DinosaurItemUID then
			seen[cage.DinosaurItemUID] = (seen[cage.DinosaurItemUID] or 0) + 1
		end
	end
	return seen
end

return function(CarryingService: any, CageService: any)
	local userId = 999070

	local function place(dino: any, slot: string)
		InventoryService.addItem(userId, dino)
		CarryingService.setCarriedItem(userId, dino.ItemUID)
		local ok = CageService.placeDinosaur(userId, slot)
		return ok
	end

	local function reset()
		DataService.removePlayerData(userId)
		DataService.initPlayerData({ UserId = userId, Name = "CageManagerPlayer" } :: any)
		CarryingService.clearCarriedItem(userId)
		CageService.resetPlayerCages(userId)
	end

	describe("Cage Manager - Selling from a cage", function()
		beforeEach(reset)

		it("should free the slot, pay the sell price and not return the dinosaur", function()
			local dino = makeDino("TREX")
			expect(place(dino, "CAGE_1")).toBe(true)
			local data = DataService.getPlayerData(userId) :: any
			local before = data.Money
			local price = ItemUtils.getDinosaurSellPrice(dino)

			local ok, paid = CageService.sellCagedDinosaur(userId, "CAGE_1")
			expect(ok).toBe(true)
			expect(paid).toBe(price)
			expect(data.Money).toBe(before + price)
			expect(data.CageAssignments.CAGE_1.DinosaurID).toBeNil()
			expect(InventoryService.hasItem(userId, dino.ItemUID)).toBe(false)
			expect(CageService.countDinosaurs(userId)).toBe(0)
		end)

		it("should also pay the income waiting in the slot", function()
			expect(place(makeDino("TREX"), "CAGE_1")).toBe(true)
			CageService.simulateElapsedTime(userId, "CAGE_1", EconomyConfig.IncomeTickInterval * 2)
			local pending = CageService.calculatePendingIncome(userId, "CAGE_1")
			expect(pending > 0).toBe(true)
			local data = DataService.getPlayerData(userId) :: any
			local before = data.Money
			local _, price = CageService.sellCagedDinosaur(userId, "CAGE_1")
			expect(data.Money).toBe(before + pending + price)
		end)

		it("should reject selling an empty or invalid slot", function()
			local data = DataService.getPlayerData(userId) :: any
			local before = data.Money
			expect((CageService.sellCagedDinosaur(userId, "CAGE_3"))).toBe(false)
			expect((CageService.sellCagedDinosaur(userId, "HACK"))).toBe(false)
			expect((CageService.sellCagedDinosaur(userId, 42))).toBe(false)
			expect(data.Money).toBe(before)
		end)
	end)

	describe("Cage Manager - Equipar Melhores", function()
		beforeEach(reset)

		it("should swap weaker caged dinosaurs for better inventory ones without loss or duplicates", function()
			local capacity = CageService.getCapacity(userId)

			-- Fill the cage with Spinosaurus (the weaker), keep 2 T-Rexes (the best) in the inventory
			local caged = {}
			for i = 1, capacity do
				local d = makeDino("SPINOSAURUS")
				expect(place(d, "CAGE_" .. i)).toBe(true)
				table.insert(caged, d)
			end
			local spino1, spino2 = makeDino("TREX"), makeDino("TREX")
			InventoryService.addItem(userId, spino1)
			InventoryService.addItem(userId, spino2)
			local totalBefore = 0
			for _ in ownedUIDs(userId) do totalBefore += 1 end

			local ok, result = CageService.equipBestDinosaurs(userId)
			expect(ok).toBe(true)
			expect(result.Added).toBe(2)
			expect(result.Removed).toBe(2)

			-- Both T-Rexes are caged now, the cage is still full
			expect(InventoryService.hasItem(userId, spino1.ItemUID)).toBe(false)
			expect(InventoryService.hasItem(userId, spino2.ItemUID)).toBe(false)
			expect(CageService.countDinosaurs(userId)).toBe(capacity)

			-- Two Spinosaurus went back to the inventory; nothing lost, nothing duplicated
			local seen = ownedUIDs(userId)
			local totalAfter = 0
			for _, n in seen do
				totalAfter += 1
				expect(n).toBe(1)
			end
			expect(totalAfter).toBe(totalBefore)
			local back = 0
			for _, d in caged do
				if InventoryService.hasItem(userId, d.ItemUID) then back += 1 end
			end
			expect(back).toBe(2)
		end)

		it("should keep the pending income of dinosaurs that stay caged", function()
			expect(place(makeDino("SPINOSAURUS"), "CAGE_1")).toBe(true)
			CageService.simulateElapsedTime(userId, "CAGE_1", EconomyConfig.IncomeTickInterval * 3)
			local pending = CageService.calculatePendingIncome(userId, "CAGE_1")
			InventoryService.addItem(userId, makeDino("TREX"))

			local ok = CageService.equipBestDinosaurs(userId)
			expect(ok).toBe(true)
			expect(CageService.calculatePendingIncome(userId, "CAGE_1")).toBe(pending)
			expect(CageService.countDinosaurs(userId)).toBe(2)
		end)

		it("should do nothing when the best dinosaurs are already caged", function()
			expect(place(makeDino("SPINOSAURUS"), "CAGE_1")).toBe(true)
			local _, result = CageService.equipBestDinosaurs(userId)
			expect(result.Added).toBe(0)
			expect(result.Removed).toBe(0)
		end)
	end)

	describe("Cage Manager - Capacity", function()
		beforeEach(reset)

		it("should follow the cage level, not the legacy ExtraCageSlots", function()
			local data = DataService.getPlayerData(userId) :: any
			expect(CageService.getCapacity(userId)).toBe(6)
			data.PlotData.ExtraCageSlots = 5 -- old "+1 slot" purchases are ignored
			expect(CageService.getCapacity(userId)).toBe(6)
			data.CageLevel = 2
			expect(CageService.getCapacity(userId)).toBe(9)
			local state = CageService.getManagerState(userId)
			expect(state.Capacity).toBe(9)
			expect(state.CageLevel).toBe(2)
			expect(state.UpgradeCost).toBe(require(ReplicatedStorage.Configurations.CageConfig).getTier(3).Cost)
			expect(state.NextCapacity).toBe(12)
		end)
	end)
end
