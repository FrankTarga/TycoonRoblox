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
local AlbumConfig = require(ReplicatedStorage.Configurations.AlbumConfig)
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
	local dna = ItemUtils.createEggItem(fossil)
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
			-- discovery reward + the Variant Album reward for its first size/skin
			local variantMoney = AlbumConfig.getReward("Variant", DinosaurConfig.getDinosaur("TREX").BaseIncome, 0)
			expect(data.Money).toBe(before + DinosaurConfig.getDiscoveryReward("TREX") + variantMoney)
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

	describe("Dinosaur Index - Variant Album", function()
		local userId = 999061

		beforeEach(function()
			DataService.removePlayerData(userId)
			DataService.initPlayerData({ UserId = userId, Name = "AlbumPlayer" } :: any)
		end)

		local function dino(size: string, skin: string): any
			return { ItemType = "Dinosaur", DinosaurID = "TREX", ConfigID = "TREX", SizeTier = size, SkinTier = skin }
		end

		it("should record a new size or skin once and pay a small reward", function()
			local data = DataService.getPlayerData(userId) :: any
			local before = data.Money
			expect(CageService.registerVariant(userId, dino("Small", "Normal"))).toBe(true)
			expect(data.IndexAlbum.TREX.Sizes.Small).toBe(true)
			expect(data.IndexAlbum.TREX.Skins.Normal).toBe(true)
			expect(data.Money > before).toBe(true)
			local after = data.Money
			expect(CageService.registerVariant(userId, dino("Small", "Normal"))).toBe(false)
			expect(data.Money).toBe(after)
		end)

		it("should complete the rows and master the species only once, with every variant", function()
			local data = DataService.getPlayerData(userId) :: any
			for i, size in AlbumConfig.Sizes do
				CageService.registerVariant(userId, dino(size, AlbumConfig.Skins[math.min(i, #AlbumConfig.Skins - 1)]))
			end
			local entry = data.IndexAlbum.TREX
			expect(entry.Claimed.Sizes).toBe(true)
			expect(entry.Claimed.Skins).toBeNil()
			expect(AlbumConfig.incomeMultiplier(data, "TREX")).toBe(1)
			CageService.registerVariant(userId, dino("Small", AlbumConfig.Skins[#AlbumConfig.Skins]))
			expect(entry.Claimed.Skins).toBe(true)
			expect(entry.Claimed.Master).toBe(true)
			expect(AlbumConfig.incomeMultiplier(data, "TREX")).toBe(1 + AlbumConfig.MasteryIncomeBonus)
			local money = data.Money
			expect(CageService.registerVariant(userId, dino("Colossal", "Prismatic"))).toBe(false)
			expect(data.Money).toBe(money)
		end)

		it("should give old profiles an empty, clean album", function()
			local migrated = DataService.validateAndMigrate({ IndexAlbum = { TREX = { Sizes = { Small = true, Bad = "x" } }, [1] = {} } }) :: any
			expect(migrated.IndexAlbum.TREX.Sizes.Small).toBe(true)
			expect(migrated.IndexAlbum.TREX.Sizes.Bad).toBeNil()
			expect(typeof(migrated.IndexAlbum.TREX.Claimed)).toBe("table")
			expect(migrated.IndexAlbum[1]).toBeNil()
		end)
	end)

	describe("Dinosaur Index - Zones", function()
		local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
		local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)

		it("should list every species under some zone (the total the Index counts)", function()
			for id in DinosaurConfig.Dinosaurs do
				local found = false
				for _, zone in ZoneConfig.Zones do
					for _, fossilId in zone.AvailableFossils do
						local f = FossilConfig.getFossil(fossilId)
						if f and f.DinosaurID == id then found = true end
					end
				end
				expect(found).toBe(true)
			end
		end)

		it("should show 7 species under the Beginner Excavation Site", function()
			local seen = {}
			local count = 0
			for _, fossilId in (ZoneConfig.getZone("BEGINNER_SITE") :: any).AvailableFossils do
				local f = FossilConfig.getFossil(fossilId)
				if f and not seen[f.DinosaurID] then
					seen[f.DinosaurID] = true
					count += 1
				end
			end
			expect(count).toBe(7)
			for _, id in { "IGUANODON", "MAIASAURA", "PARASAUROLOPHUS", "PACHYCEPHALOSAURUS", "KENTROSAURUS", "STEGOSAURUS", "DILOPHOSAURUS" } do
				expect(seen[id]).toBe(true)
			end
		end)

		it("should pay a discovery reward for each new species", function()
			for _, id in { "STEGOSAURUS", "PARASAUROLOPHUS", "DILOPHOSAURUS", "PACHYCEPHALOSAURUS" } do
				expect(DinosaurConfig.getDiscoveryReward(id)).toBeGreaterThan(0)
			end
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
