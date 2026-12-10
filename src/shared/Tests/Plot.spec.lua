--!strict
--[[
	Plot.spec
	Tests for PlotService and plot ownership of machines, stations and cages.

	Verifies that:
	  1. Two players get different plots, each with its own DNA Extractor, Incubator,
	     Cleaning Station and cage.
	  2. A player cannot use another player's DNA Extractor, Cleaning Station or cage,
	     and nothing is consumed when the attempt is rejected.
	  3. A player can use their own structures.
	  4. The CageID comes from the cage instance, not from the caller.
	  5. Each plot has one cage, holding up to its level's capacity (CageConfig).
	  6. Releasing a plot frees it and removes its structures.

	Uses two stand-in players (no Player instance) and two free plots in Workspace.Plots.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework    = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils        = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig    = require(ReplicatedStorage.Configurations.EconomyConfig)
local DataService      = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe   = TestFramework.describe
local it         = TestFramework.it
local expect     = TestFramework.expect
local beforeEach = TestFramework.beforeEach
local afterEach  = TestFramework.afterEach

local OWNER_A = { UserId = 999050, Name = "PlotOwnerA" }
local OWNER_B = { UserId = 999051, Name = "PlotOwnerB" }

local function carryCleanFossil(CarryingService: any, userId: number): string
	local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
	assert(fossil, "could not create fossil")
	fossil.IsCleaned = true
	fossil.Quality = 90
	InventoryService.addItem(userId, fossil)
	CarryingService.setCarriedItem(userId, fossil.ItemUID)
	return fossil.ItemUID
end

local function carryDinosaur(CarryingService: any, userId: number): string
	local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
	assert(fossil, "could not create fossil")
	fossil.IsCleaned = true
	local dna = ItemUtils.createDNAItem(fossil)
	assert(dna, "could not create DNA")
	local dino = ItemUtils.createDinosaurItem(dna)
	assert(dino, "could not create dinosaur")
	InventoryService.addItem(userId, dino)
	CarryingService.setCarriedItem(userId, dino.ItemUID)
	return dino.ItemUID
end

local function countCages(plot: Model): number
	local n = 0
	local folder = plot:FindFirstChild("Structures")
	if folder then
		for _, child in folder:GetChildren() do
			if child:GetAttribute("CageID") ~= nil then
				n += 1
			end
		end
	end
	return n
end

return function(PlotService: any, CarryingService: any, DNAExtractorService: any, CleaningService: any, CageService: any)

	describe("PlotService - Ownership of plot structures", function()
		local function reset()
			for _, owner in { OWNER_A, OWNER_B } do
				PlotService.releasePlot(owner.UserId)
				CarryingService.clearCarriedItem(owner.UserId)
				DNAExtractorService.resetMachine(owner.UserId)
				CageService.resetPlayerCages(owner.UserId)
				DataService.removePlayerData(owner.UserId)
			end
		end

		beforeEach(function()
			reset()
			for _, owner in { OWNER_A, OWNER_B } do
				DataService.initPlayerData(owner :: any)
				PlotService.assignPlot(owner)
			end
		end)

		afterEach(reset)

		it("should give each player a different plot with their own structures", function()
			local plotA = PlotService.getPlot(OWNER_A.UserId)
			local plotB = PlotService.getPlot(OWNER_B.UserId)
			expect(plotA).toNotBeNil()
			expect(plotB).toNotBeNil()
			expect(plotA).toNotBe(plotB)

			for _, kind in { "DNAExtractor", "Incubator", "CleaningStation" } do
				local mine = PlotService.findStructure(OWNER_A.UserId, kind)
				local theirs = PlotService.findStructure(OWNER_B.UserId, kind)
				expect(mine).toNotBeNil()
				expect(theirs).toNotBeNil()
				expect(mine).toNotBe(theirs)
				expect(mine:IsDescendantOf(plotA)).toBe(true)
				expect(PlotService.isOwnedBy(OWNER_A.UserId, mine)).toBe(true)
				expect(PlotService.isOwnedBy(OWNER_B.UserId, mine)).toBe(false)
			end
			expect(PlotService.findStructure(OWNER_A.UserId, "Cage", "CAGE_1")).toNotBeNil()
			expect(plotA:GetAttribute("OwnerUserId")).toBe(OWNER_A.UserId)
		end)

		it("should reject using another player's DNA Extractor without consuming the fossil", function()
			local extractorA = PlotService.findStructure(OWNER_A.UserId, "DNAExtractor")
			local uid = carryCleanFossil(CarryingService, OWNER_B.UserId)

			local success, reason = DNAExtractorService.insertItem(OWNER_B.UserId, extractorA)
			expect(success).toBe(false)
			expect(reason).toBe("This belongs to another player's plot")
			expect(InventoryService.getItem(OWNER_B.UserId, uid)).toNotBeNil()
			expect(DNAExtractorService.getMachineState(OWNER_B.UserId).State).toBe("Idle")
		end)

		it("should accept the player's own DNA Extractor (any part of it)", function()
			local extractorA = PlotService.findStructure(OWNER_A.UserId, "DNAExtractor")
			local part = if extractorA:IsA("BasePart") then extractorA else extractorA:FindFirstChildWhichIsA("BasePart", true)
			carryCleanFossil(CarryingService, OWNER_A.UserId)

			local success = DNAExtractorService.insertItem(OWNER_A.UserId, part)
			expect(success).toBe(true)
			expect(DNAExtractorService.getMachineState(OWNER_A.UserId).State).toBe("Processing")
		end)

		it("should reject cleaning at another player's Cleaning Station", function()
			local stationA = PlotService.findStructure(OWNER_A.UserId, "CleaningStation")
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			assert(fossil)
			InventoryService.addItem(OWNER_B.UserId, fossil)
			CarryingService.setCarriedItem(OWNER_B.UserId, fossil.ItemUID)

			local success, reason = CleaningService.startCleaning(OWNER_B.UserId, stationA)
			expect(success).toBe(false)
			expect(reason).toBe("This belongs to another player's plot")
			expect(fossil.IsCleaned).toBe(false)
		end)

		it("should reject placing a dinosaur in another player's cage", function()
			local cageA = PlotService.findStructure(OWNER_A.UserId, "Cage", "CAGE_1")
			local uid = carryDinosaur(CarryingService, OWNER_B.UserId)

			local success, reason = CageService.placeDinosaur(OWNER_B.UserId, "CAGE_1", cageA)
			expect(success).toBe(false)
			expect(reason).toBe("This belongs to another player's plot")
			expect(InventoryService.getItem(OWNER_B.UserId, uid)).toNotBeNil()
		end)

		it("should take the CageID from the cage, not from the caller", function()
			local cageA = PlotService.findStructure(OWNER_A.UserId, "Cage", "CAGE_1")
			carryDinosaur(CarryingService, OWNER_A.UserId)

			local success = CageService.placeDinosaur(OWNER_A.UserId, "CAGE_99", cageA)
			expect(success).toBe(true)
			local data = DataService.getPlayerData(OWNER_A.UserId)
			expect(data.CageAssignments.CAGE_1.DinosaurID).toBe("TREX")
			expect(data.CageAssignments.CAGE_99).toBeNil()
		end)

		it("should build exactly one cage per plot, whatever the legacy CageCount says", function()
			local data = DataService.getPlayerData(OWNER_A.UserId)
			local plotA = PlotService.getPlot(OWNER_A.UserId)
			expect(countCages(plotA)).toBe(1)

			data.PlotData.CageCount = 50
			PlotService.syncCages(OWNER_A.UserId)
			expect(countCages(plotA)).toBe(1)
		end)

		it("should hold up to the cage level's capacity in the one cage", function()
			local cageA = PlotService.findStructure(OWNER_A.UserId, "Cage", "CAGE_1")
			CageService.resetPlayerCages(OWNER_A.UserId)
			local capacity = CageService.getCapacity(OWNER_A.UserId)
			for _ = 1, capacity do
				carryDinosaur(CarryingService, OWNER_A.UserId)
				expect((CageService.placeDinosaur(OWNER_A.UserId, "CAGE_1", cageA))).toBe(true)
			end
			expect(CageService.countDinosaurs(OWNER_A.UserId)).toBe(capacity)

			carryDinosaur(CarryingService, OWNER_A.UserId)
			expect((CageService.placeDinosaur(OWNER_A.UserId, "CAGE_1", cageA))).toBe(false)
			expect(CageService.countDinosaurs(OWNER_A.UserId)).toBe(capacity)
			CageService.resetPlayerCages(OWNER_A.UserId)
		end)

		it("should free the plot and remove its structures on release", function()
			local plotA = PlotService.getPlot(OWNER_A.UserId)
			PlotService.releasePlot(OWNER_A.UserId)

			expect(PlotService.getPlot(OWNER_A.UserId)).toBeNil()
			expect(plotA:GetAttribute("OwnerUserId")).toBe(0)
			expect(plotA:FindFirstChild("Structures")).toBeNil()
			expect(PlotService.findStructure(OWNER_A.UserId, "DNAExtractor")).toBeNil()
		end)
	end)

end
