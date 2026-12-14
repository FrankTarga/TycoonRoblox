--!strict
--[[
	Eggs.spec
	Eggs replace the Incubator (HatchConfig, ItemUtils.createEggItem, EggService,
	DNAExtractorService egg limit, DataService migration).

	Verifies that:
	  1. Hatch time = 40 × size × rarity, fixed on the egg when it is made.
	  2. The egg keeps the fossil's species, rarity, size and skin.
	  3. Opening: not before it hatches; then the dinosaur goes to the inventory once,
	     with the hatch XP, TotalDinosaursHatched and the Index discovery (once).
	  4. Grow All opens only the ready eggs.
	  8. Day and night: night counts NightSpeed times for hatching, across cycles.
	  5. The DNA Extractor refuses a fossil at 6 eggs (backpack + cage + slots).
	  6. Eggs cannot be traded nor sold to the Dino Trader.
	  7. Migration: DNA → egg with the same variant; a DNA in the Incubator → an egg
	     hatching in the cage with its time left kept; more than 6 are all kept;
	     TotalDinosaursIncubated → TotalDinosaursHatched.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect
local beforeEach = TestFramework.beforeEach

local function makeEgg(fossilId: string, size: string?, skin: string?): any
	local fossil = ItemUtils.createFossilItem(fossilId, { SizeTier = size, SkinTier = skin }) :: any
	fossil.IsCleaned = true
	fossil.Quality = 90
	return ItemUtils.createEggItem(fossil)
end

return function(CarryingService: any, EggService: any)
	local userId = 999077

	local function fresh(): any
		DataService.removePlayerData(userId)
		local data = DataService.initPlayerData({ UserId = userId, Name = "EggPlayer" } :: any)
		CarryingService.clearCarriedItem(userId)
		return data
	end

	--- Puts an egg in the player's hand and into the cage (as a click on the floor does).
	local function placeEgg(egg: any): boolean
		InventoryService.addItem(userId, egg)
		CarryingService.setCarriedItem(userId, egg.ItemUID)
		return (EggService.placeCarriedEgg(userId))
	end

	describe("Eggs - Hatch time and item", function()
		it("hatch time is 40 × size × rarity", function()
			expect(HatchConfig.getHatchSeconds("Small", "Common")).toBe(40)
			expect(HatchConfig.getHatchSeconds("Medium", "Rare")).toBe(80)
			expect(HatchConfig.getHatchSeconds("Colossal", "Mythic")).toBe(480)
			expect(HatchConfig.getHatchSeconds("Giant", "Epic")).toBe(176)
		end)

		it("the egg keeps the fossil's species, rarity, size and skin", function()
			local egg = makeEgg("TREX_TOOTH", "Titanic", "Gold")
			expect(egg.ItemType).toBe("Egg")
			expect(egg.DinosaurID).toBe("TREX")
			expect(egg.SizeTier).toBe("Titanic")
			expect(egg.SkinTier).toBe("Gold")
			expect(egg.HatchSeconds).toBe(HatchConfig.getHatchSeconds("Titanic", egg.Rarity))
			local dino = ItemUtils.createDinosaurItem(egg) :: any
			expect(dino.SizeTier).toBe("Titanic")
			expect(dino.SkinTier).toBe("Gold")
		end)
	end)

	describe("Eggs - Day and night", function()
		local day, night, speed = HatchConfig.DaySeconds, HatchConfig.NightSeconds, HatchConfig.NightSpeed
		local cycle = day + night
		local noon = cycle * 1000000 -- the start of a day

		it("alternates day and night", function()
			expect((HatchConfig.getPhase(noon))).toBe(false)
			expect((HatchConfig.getPhase(noon + day - 1))).toBe(false)
			expect((HatchConfig.getPhase(noon + day))).toBe(true)
			expect((HatchConfig.getPhase(noon + cycle - 1))).toBe(true)
			expect((HatchConfig.getPhase(noon + cycle))).toBe(false)
		end)

		it("hatches at the normal speed by day and faster by night", function()
			expect(HatchConfig.getFinishTime(noon, 100)).toBe(noon + 100)
			expect(HatchConfig.getFinishTime(noon + day, speed * 10)).toBe(noon + day + 10)
			-- 40 s of day left, the other 80 done in the night
			expect(HatchConfig.getFinishTime(noon + day - 40, 40 + speed * 10)).toBe(noon + day + 10)
			-- 10 s of night left, the rest at day speed again
			expect(HatchConfig.getFinishTime(noon + cycle - 10, speed * 10 + 120)).toBe(noon + cycle + 120)
		end)

		it("is ready exactly at the finish time", function()
			local start = noon + day - 40
			local finish = HatchConfig.getFinishTime(start, 200)
			expect(HatchConfig.isReady(start, 200, finish - 1)).toBe(false)
			expect(HatchConfig.isReady(start, 200, finish)).toBe(true)
			expect(HatchConfig.getProgress(start, finish) >= 200).toBe(true)
		end)
	end)

	describe("Eggs - Hatching in the cage", function()
		beforeEach(function()
			fresh()
		end)

		it("cannot be opened before it hatches", function()
			local egg = makeEgg("TREX_TOOTH")
			expect(placeEgg(egg)).toBe(true)
			local ok = EggService.open(userId, egg.ItemUID)
			expect(ok).toBe(false)
			local data = DataService.getPlayerData(userId) :: any
			expect(#data.CageEggs).toBe(1)
		end)

		it("opening gives the dinosaur once, with XP, the hatch count and the discovery", function()
			local data = DataService.getPlayerData(userId) :: any
			local egg = makeEgg("TREX_TOOTH")
			placeEgg(egg)
			EggService.finishAll(userId)
			local xp, hatched, money = data.XP, data.Statistics.TotalDinosaursHatched, data.Money
			expect(data.DiscoveredDinosaurs.TREX).toBeNil()

			local ok = EggService.open(userId, egg.ItemUID)
			expect(ok).toBe(true)
			expect(#data.CageEggs).toBe(0)
			local dinos = ItemUtils.filterByType(data.Inventory, "Dinosaur")
			expect(#dinos).toBe(1)
			expect(dinos[1].DinosaurID).toBe("TREX")
			expect(data.Statistics.TotalDinosaursHatched).toBe(hatched + 1)
			expect(data.XP > xp).toBe(true)
			expect(data.DiscoveredDinosaurs.TREX).toBe(true)
			expect(data.Money > money).toBe(true) -- the discovery reward

			-- a second open of the same egg gives nothing
			local again = EggService.open(userId, egg.ItemUID)
			expect(again).toBe(false)
			expect(#ItemUtils.filterByType(data.Inventory, "Dinosaur")).toBe(1)

			-- a second egg of the same species pays no second discovery
			local egg2 = makeEgg("TREX_TOOTH")
			placeEgg(egg2)
			EggService.finishAll(userId)
			local before = data.Money
			EggService.open(userId, egg2.ItemUID)
			expect(data.Money).toBe(before)
		end)

		it("Grow All opens only the ready eggs", function()
			local data = DataService.getPlayerData(userId) :: any
			local a, b = makeEgg("TREX_TOOTH"), makeEgg("STEGOSAURUS_PLATE")
			placeEgg(a)
			EggService.finishAll(userId) -- a is ready
			placeEgg(b)                  -- b just started
			local ok = EggService.openAll(userId)
			expect(ok).toBe(true)
			expect(#data.CageEggs).toBe(1)
			expect(data.CageEggs[1].Item.ItemUID).toBe(b.ItemUID)
		end)
	end)

	describe("Eggs - Limit, trade and sale", function()
		beforeEach(function()
			fresh()
		end)

		it("the DNA Extractor refuses a fossil at 6 eggs", function()
			local DNAExtractorService = require(ServerScriptService.Services.DNAExtractorService)
			DNAExtractorService.resetMachine(userId)
			local data = DataService.getPlayerData(userId) :: any
			for i = 1, 3 do InventoryService.addItem(userId, makeEgg("TREX_TOOTH")) end
			for i = 1, 3 do table.insert(data.CageEggs, { Item = makeEgg("TREX_TOOTH"), StartTime = os.time() }) end
			expect(HatchConfig.countEggs(data)).toBe(6)
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH") :: any
			fossil.IsCleaned = true
			InventoryService.addItem(userId, fossil)
			CarryingService.setCarriedItem(userId, fossil.ItemUID)
			local ok, reason = DNAExtractorService.insertItem(userId)
			expect(ok).toBe(false)
			expect(reason).toBe(HatchConfig.LimitMessage)
			-- the fossil is still there
			expect(InventoryService.getItem(userId, fossil.ItemUID)).toNotBeNil()
			-- with 5 eggs it is accepted (and the slot counts as the 6th)
			table.remove(data.CageEggs)
			CarryingService.setCarriedItem(userId, fossil.ItemUID)
			expect((DNAExtractorService.insertItem(userId))).toBe(true)
			expect(HatchConfig.countEggs(data)).toBe(6)
			DNAExtractorService.resetMachine(userId)
		end)

		it("eggs cannot be traded nor sold to the Dino Trader", function()
			local egg = makeEgg("TREX_TOOTH")
			expect(ItemUtils.isTradeable(egg)).toBe(false)
			InventoryService.addItem(userId, egg)
			local DinoTraderService = require(ServerScriptService.Services.DinoTraderService)
			local ok = DinoTraderService.sell(userId, { egg.ItemUID })
			expect(ok).toBe(false)
			expect(InventoryService.getItem(userId, egg.ItemUID)).toNotBeNil()
		end)
	end)

	describe("Eggs - Migration of old saves", function()
		it("turns DNA, extractor output and the Incubator into eggs", function()
			local raw = Types.getDefaultPlayerData() :: any
			raw.Statistics.TotalDinosaursHatched = nil
			raw.Statistics.TotalDinosaursIncubated = 7
			raw.CageEggs = nil
			raw.Inventory = {
				{ ItemUID = "dna-1", ItemType = "DNA", ConfigID = "TREX_DNA", DinosaurID = "TREX", Rarity = "Common", Quality = 80,
					IsCleaned = false, ObtainedAt = 0, SizeTier = "Large", SkinTier = "Gold" },
			}
			raw.MachineStates = {
				DNA_EXTRACTOR = { State = "OutputReady", PendingOutputItem = { ItemUID = "dna-2", ItemType = "DNA", ConfigID = "TREX_DNA",
					DinosaurID = "TREX", Rarity = "Common", Quality = 80, IsCleaned = false, ObtainedAt = 0, SizeTier = "Small", SkinTier = "Silver" } },
				INCUBATOR = { State = "Processing", InputItemUID = "dna-3", InputDinosaurID = "TREX", InputRarity = "Common",
					InputQuality = 80, InputSizeTier = "Medium", InputSkinTier = "Prismatic", StartTime = os.time() - 10, ProcessingTime = 30 },
			}
			raw.MachineUpgrades = { DNA_EXTRACTOR = 2, INCUBATOR = 4 }
			local data = DataService.validateAndMigrate(raw) :: any

			expect(data.Inventory[1].ItemType).toBe("Egg")
			expect(data.Inventory[1].SkinTier).toBe("Gold")
			expect(data.Inventory[1].SizeTier).toBe("Large")
			expect(data.Inventory[1].ItemUID).toBe("dna-1")
			expect(data.MachineStates.DNA_EXTRACTOR.PendingOutputItem.ItemType).toBe("Egg")
			expect(data.MachineStates.INCUBATOR).toBeNil()
			expect(data.MachineUpgrades.INCUBATOR).toBeNil()
			expect(#data.CageEggs).toBe(1)
			local entry = data.CageEggs[1]
			expect(entry.Item.SkinTier).toBe("Prismatic")
			-- ready when the incubation would have ended (20 s left)
			local left = entry.StartTime + entry.Item.HatchSeconds - os.time()
			expect(left >= 19 and left <= 21).toBe(true)
			expect(data.Statistics.TotalDinosaursHatched).toBe(7)
			expect(data.Statistics.TotalDinosaursIncubated).toBeNil()
		end)

		it("keeps the floor spot of a placed egg and drops a broken one", function()
			fresh()
			local egg = makeEgg("TREX_TOOTH")
			InventoryService.addItem(userId, egg)
			CarryingService.setCarriedItem(userId, egg.ItemUID)
			expect((EggService.placeCarriedEgg(userId, { X = 3.5, Z = -2 }))).toBe(true)
			local data = DataService.getPlayerData(userId) :: any
			expect(data.CageEggs[1].Spot.X).toBe(3.5)
			expect(data.CageEggs[1].Spot.Z).toBe(-2)

			local raw = Types.getDefaultPlayerData() :: any
			raw.CageEggs = {
				{ Item = makeEgg("TREX_TOOTH"), StartTime = os.time(), Spot = { X = 1, Z = 2 } },
				{ Item = makeEgg("TREX_TOOTH"), StartTime = os.time(), Spot = { X = "a", Z = 0 } },
				{ Item = makeEgg("TREX_TOOTH"), StartTime = os.time(), Spot = { X = 0 / 0, Z = 0 } },
				{ Item = makeEgg("TREX_TOOTH"), StartTime = os.time() },
			}
			local migrated = DataService.validateAndMigrate(raw) :: any
			expect(#migrated.CageEggs).toBe(4) -- no egg is lost
			expect(migrated.CageEggs[1].Spot.X).toBe(1)
			expect(migrated.CageEggs[1].Spot.Z).toBe(2)
			expect(migrated.CageEggs[2].Spot).toBeNil()
			expect(migrated.CageEggs[3].Spot).toBeNil()
			expect(migrated.CageEggs[4].Spot).toBeNil()
		end)

		it("keeps every egg of a save over the limit", function()
			local raw = Types.getDefaultPlayerData() :: any
			raw.Inventory = {}
			for i = 1, 8 do
				table.insert(raw.Inventory, { ItemUID = "d" .. i, ItemType = "DNA", ConfigID = "TREX_DNA", DinosaurID = "TREX",
					Rarity = "Common", Quality = 80, IsCleaned = false, ObtainedAt = 0 })
			end
			local data = DataService.validateAndMigrate(raw) :: any
			expect(#ItemUtils.filterByType(data.Inventory, "Egg")).toBe(8)
			expect(HatchConfig.countEggs(data) >= HatchConfig.MaxEggs).toBe(true)
		end)
	end)

	-- leave nothing behind
	describe("Eggs - Cleanup", function()
		it("removes the test player", function()
			DataService.removePlayerData(userId)
			expect(EconomyConfig.XPPerHatch > 0).toBe(true)
		end)
	end)
end
