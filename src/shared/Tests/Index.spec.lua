--!strict
--[[
	Index.spec
	Dinosaur Index: first cage placement discovers the species and pays the reward
	once; DiscoveredDinosaurs persists and migrates.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect
local beforeEach = TestFramework.beforeEach

local function makeTRex()
	local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
	if not fossil then return nil end
	fossil.IsCleaned = true
	local dna = ItemUtils.createDNAItem(fossil)
	return if dna then ItemUtils.createDinosaurItem(dna) else nil
end

return function(CarryingService: any, CageService: any)
	describe("Dinosaur Index - Discovery", function()
		local userId = 999060

		beforeEach(function()
			DataService.removePlayerData(userId)
			DataService.initPlayerData({ UserId = userId, Name = "IndexPlayer" } :: any)
			CarryingService.clearCarriedItem(userId)
			CageService.resetPlayerCages(userId)
		end)

		local function place(slot: string): boolean
			local dino = makeTRex()
			if not dino then return false end
			InventoryService.addItem(userId, dino)
			CarryingService.setCarriedItem(userId, dino.ItemUID)
			local ok = CageService.placeDinosaur(userId, slot)
			return ok
		end

		it("should discover the species and pay the reward on first placement", function()
			local data = DataService.getPlayerData(userId) :: any
			local before = data.Money
			expect(data.DiscoveredDinosaurs.TREX).toBeNil()
			expect(place("CAGE_1")).toBe(true)
			expect(data.DiscoveredDinosaurs.TREX).toBe(true)
			expect(data.Money).toBe(before + DinosaurConfig.getDiscoveryReward("TREX"))
		end)

		it("should not pay again when the same species is placed a second time", function()
			local data = DataService.getPlayerData(userId) :: any
			expect(place("CAGE_1")).toBe(true)
			local afterFirst = data.Money
			expect(place("CAGE_2")).toBe(true)
			expect(data.Money).toBe(afterFirst)
			local again, reward = CageService.registerDiscovery(userId, "TREX")
			expect(again).toBe(false)
			expect(reward).toBe(0)
		end)
	end)

	describe("Dinosaur Index - Persistence", function()
		it("should give old profiles an empty DiscoveredDinosaurs", function()
			local migrated = DataService.validateAndMigrate({ Money = 50 }) :: any
			expect(typeof(migrated.DiscoveredDinosaurs)).toBe("table")
			expect(next(migrated.DiscoveredDinosaurs)).toBeNil()
		end)

		it("should keep saved discoveries and drop invalid entries", function()
			local migrated = DataService.validateAndMigrate({
				DiscoveredDinosaurs = { TREX = true, VELOCIRAPTOR = "yes", [1] = true },
			}) :: any
			expect(migrated.DiscoveredDinosaurs.TREX).toBe(true)
			expect(migrated.DiscoveredDinosaurs.VELOCIRAPTOR).toBeNil()
			expect(migrated.DiscoveredDinosaurs[1]).toBeNil()
		end)
	end)
end
