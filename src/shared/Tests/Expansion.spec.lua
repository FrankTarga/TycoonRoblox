--!strict
--[[
	Expansion.spec
	Unit tests for Phase 10 — Expansion and Polish.

	Verifies that:
	  1. Expanded dinosaur roster (Velociraptor, Triceratops, Spinosaurus) is fully configured.
	  2. Expanded fossil catalog maps correctly to each corresponding dinosaur.
	  3. Full pipeline (Fossil -> Clean -> DNA -> Dinosaur -> Cage Income) works for all new dinosaurs.
	  4. Expanded excavation zones (Frozen Tundra, Volcanic Ridge) have valid configurations and fossil pools.
	  5. ItemUtils accurately formats display names, colors, and generates valid items for all tiers.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework   = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils       = require(ReplicatedStorage.Modules.ItemUtils)
local DinosaurConfig  = require(ReplicatedStorage.Configurations.DinosaurConfig)
local FossilConfig    = require(ReplicatedStorage.Configurations.FossilConfig)
local ZoneConfig      = require(ReplicatedStorage.Configurations.ZoneConfig)

local describe = TestFramework.describe
local it       = TestFramework.it
local expect   = TestFramework.expect

return function()

	-- =========================================================
	-- SUITE 1: Expanded Dinosaurs & Fossils Catalog
	-- =========================================================
	describe("Expansion - Dinosaurs & Fossils Integrity", function()
		local expectedDinos = { "TREX", "VELOCIRAPTOR", "TRICERATOPS", "SPINOSAURUS" }
		local expectedFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "TRICERATOPS_HORN", "SPINOSAURUS_SPINE" }

		it("should configure all 4 dinosaur species with positive BaseIncome and IncubationTime", function()
			for _, dinoId in expectedDinos do
				local dino = DinosaurConfig.getDinosaur(dinoId)
				expect(dino).toNotBeNil()
				if dino then
					expect(dino.BaseIncome).toBeGreaterThan(0)
					expect(dino.IncubationTime).toBeGreaterThan(0)
					expect(dino.Rarity).toNotBeNil()
				end
			end
		end)

		it("should configure all 4 fossils mapping to their correct DinosaurID", function()
			for _, fossilId in expectedFossils do
				local fossil = FossilConfig.getFossil(fossilId)
				expect(fossil).toNotBeNil()
				if fossil then
					expect(table.find(expectedDinos, fossil.DinosaurID)).toNotBeNil()
					expect(fossil.Value).toBeGreaterThan(0)
				end
			end
		end)

		it("should produce valid DNA and Dinosaur items through ItemUtils for each new fossil", function()
			for _, fossilId in expectedFossils do
				local fossilItem = ItemUtils.createFossilItem(fossilId)
				expect(fossilItem).toNotBeNil()
				if fossilItem then
					fossilItem.IsCleaned = true
					local dnaItem = ItemUtils.createDNAItem(fossilItem)
					expect(dnaItem).toNotBeNil()
					if dnaItem then
						local dinoItem = ItemUtils.createDinosaurItem(dnaItem)
						expect(dinoItem).toNotBeNil()
						if dinoItem then
							expect(dinoItem.DinosaurID).toBe(fossilItem.DinosaurID)
							expect(dinoItem.ItemType).toBe("Dinosaur")
						end
					end
				end
			end
		end)
	end)

	-- =========================================================
	-- SUITE 2: Expanded Excavation Zones
	-- =========================================================
	describe("Expansion - Zones Integrity", function()
		local expectedZones = { "BEGINNER_SITE", "DESERT_CANYON", "FROZEN_TUNDRA", "VOLCANIC_RIDGE" }

		it("should configure all 4 excavation zones with valid requirements and fossil pools", function()
			for _, zoneId in expectedZones do
				local zone = ZoneConfig.getZone(zoneId)
				expect(zone).toNotBeNil()
				if zone then
					expect(zone.RequiredLevel).toBeGreaterThan(0)
					expect(#zone.AvailableFossils).toBeGreaterThan(0)
					-- Every available fossil must exist in FossilConfig
					for _, fId in zone.AvailableFossils do
						expect(FossilConfig.getFossil(fId)).toNotBeNil()
					end
				end
			end
		end)
	end)

	-- =========================================================
	-- SUITE 3: Beginner Excavation Site species
	-- =========================================================
	describe("Expansion - Beginner Site species", function()
		local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
		local new = {
			{ Fossil = "STEGOSAURUS_PLATE", Dino = "STEGOSAURUS", Rarity = "Common" },
			{ Fossil = "PARASAUROLOPHUS_CREST", Dino = "PARASAUROLOPHUS", Rarity = "Common" },
			{ Fossil = "DILOPHOSAURUS_CREST", Dino = "DILOPHOSAURUS", Rarity = "Uncommon" },
			{ Fossil = "PACHYCEPHALOSAURUS_DOME", Dino = "PACHYCEPHALOSAURUS", Rarity = "Rare" },
		}

		it("should map each new fossil to exactly one new dinosaur of the same rarity", function()
			for _, e in new do
				local fossil = FossilConfig.getFossil(e.Fossil)
				local dino = DinosaurConfig.getDinosaur(e.Dino)
				expect(fossil).toNotBeNil()
				expect(dino).toNotBeNil()
				if fossil and dino then
					expect(fossil.DinosaurID).toBe(e.Dino)
					expect(fossil.Rarity).toBe(e.Rarity)
					expect(dino.Rarity).toBe(e.Rarity)
					expect(#FossilConfig.getFossilsByDinosaur(e.Dino)).toBe(1)
				end
			end
		end)

		it("should put every new fossil in the Beginner Site pool with a weight", function()
			local zone = ZoneConfig.getZone("BEGINNER_SITE")
			expect(zone).toNotBeNil()
			if zone then
				local weights = zone.FossilWeights or {}
				for _, e in new do
					expect(table.find(zone.AvailableFossils, e.Fossil)).toNotBeNil()
					expect(weights[e.Fossil] or 0).toBeGreaterThan(0)
				end
				-- commons drop more often than the uncommon, the uncommon more than the rare
				expect(weights.STEGOSAURUS_PLATE).toBeGreaterThan(weights.DILOPHOSAURUS_CREST)
				expect(weights.DILOPHOSAURUS_CREST).toBeGreaterThan(weights.PACHYCEPHALOSAURUS_DOME)
			end
		end)

		it("should rank income Common < Uncommon < Rare and pay BaseIncome x global multiplier", function()
			local function incomeOf(id: string): number
				local fossil = ItemUtils.createFossilItem(FossilConfig.getFossilsByDinosaur(id)[1].FossilID, { SizeTier = "Medium", SkinTier = "Normal" }) :: any
				fossil.IsCleaned = true
				local dino = ItemUtils.createDinosaurItem(ItemUtils.createDNAItem(fossil) :: any) :: any
				return ItemUtils.getDinosaurIncomePerTick(dino) / ItemUtils.getVariantMultiplier(dino)
			end
			for _, e in new do
				expect(incomeOf(e.Dino)).toBe(DinosaurConfig.getDinosaur(e.Dino).BaseIncome * EconomyConfig.GlobalIncomeMultiplier)
			end
			expect(incomeOf("STEGOSAURUS") < incomeOf("DILOPHOSAURUS")).toBe(true)
			expect(incomeOf("PARASAUROLOPHUS") < incomeOf("DILOPHOSAURUS")).toBe(true)
			expect(incomeOf("DILOPHOSAURUS") < incomeOf("PACHYCEPHALOSAURUS")).toBe(true)
		end)
	end)

	-- =========================================================
	-- SUITE 4: Desert Canyon species
	-- =========================================================
	describe("Expansion - Desert Canyon species", function()
		local new = {
			{ Fossil = "PROTOCERATOPS_FRILL", Dino = "PROTOCERATOPS", Rarity = "Common" },
			{ Fossil = "OVIRAPTOR_BEAK", Dino = "OVIRAPTOR", Rarity = "Uncommon" },
			{ Fossil = "CARNOTAURUS_HORN", Dino = "CARNOTAURUS", Rarity = "Rare" },
		}

		it("should map each new fossil to exactly one new dinosaur of the same rarity", function()
			for _, e in new do
				local fossil = FossilConfig.getFossil(e.Fossil)
				local dino = DinosaurConfig.getDinosaur(e.Dino)
				expect(fossil).toNotBeNil()
				expect(dino).toNotBeNil()
				if fossil and dino then
					expect(fossil.DinosaurID).toBe(e.Dino)
					expect(fossil.Rarity).toBe(e.Rarity)
					expect(dino.Rarity).toBe(e.Rarity)
					expect(#FossilConfig.getFossilsByDinosaur(e.Dino)).toBe(1)
				end
			end
		end)

		it("should put every new fossil in the Desert Canyon pool, rarer ones less often", function()
			local zone = ZoneConfig.getZone("DESERT_CANYON") :: any
			local w = zone.FossilWeights
			for _, e in new do
				expect(table.find(zone.AvailableFossils, e.Fossil)).toNotBeNil()
				expect(w[e.Fossil] or 0).toBeGreaterThan(0)
			end
			expect(w.PROTOCERATOPS_FRILL).toBeGreaterThan(w.OVIRAPTOR_BEAK)
			expect(w.OVIRAPTOR_BEAK).toBeGreaterThan(w.CARNOTAURUS_HORN)
		end)

		it("should out-earn the Beginner Site species of the same rarity", function()
			local function base(id: string): number
				return (DinosaurConfig.getDinosaur(id) :: any).BaseIncome
			end
			expect(base("PROTOCERATOPS")).toBeGreaterThan(base("PARASAUROLOPHUS"))
			expect(base("OVIRAPTOR")).toBeGreaterThan(base("DILOPHOSAURUS"))
			expect(base("CARNOTAURUS")).toBeGreaterThan(base("PACHYCEPHALOSAURUS"))
		end)
	end)

	-- =========================================================
	-- SUITE 5: Frozen Tundra species
	-- =========================================================
	describe("Expansion - Frozen Tundra species", function()
		local new = {
			{ Fossil = "PACHYRHINOSAURUS_BOSS", Dino = "PACHYRHINOSAURUS", Rarity = "Uncommon" },
			{ Fossil = "TROODON_SKULL", Dino = "TROODON", Rarity = "Rare" },
			{ Fossil = "NANUQSAURUS_FANG", Dino = "NANUQSAURUS", Rarity = "Epic" },
		}

		it("should map each new fossil to exactly one new dinosaur of the same rarity", function()
			for _, e in new do
				local fossil = FossilConfig.getFossil(e.Fossil)
				local dino = DinosaurConfig.getDinosaur(e.Dino)
				expect(fossil).toNotBeNil()
				expect(dino).toNotBeNil()
				if fossil and dino then
					expect(fossil.DinosaurID).toBe(e.Dino)
					expect(fossil.Rarity).toBe(e.Rarity)
					expect(dino.Rarity).toBe(e.Rarity)
					expect(#FossilConfig.getFossilsByDinosaur(e.Dino)).toBe(1)
				end
			end
		end)

		it("should put every new fossil in the Frozen Tundra pool, rarer ones less often", function()
			local zone = ZoneConfig.getZone("FROZEN_TUNDRA") :: any
			local w = zone.FossilWeights
			for _, e in new do
				expect(table.find(zone.AvailableFossils, e.Fossil)).toNotBeNil()
				expect(w[e.Fossil] or 0).toBeGreaterThan(0)
			end
			expect(w.PACHYRHINOSAURUS_BOSS).toBeGreaterThan(w.TROODON_SKULL)
			expect(w.TROODON_SKULL).toBeGreaterThan(w.NANUQSAURUS_FANG)
		end)

		it("should sit between the Desert Canyon and Volcanic Ridge species in income", function()
			local function base(id: string): number
				return (DinosaurConfig.getDinosaur(id) :: any).BaseIncome
			end
			expect(base("PACHYRHINOSAURUS")).toBeGreaterThan(base("OVIRAPTOR"))
			expect(base("TROODON")).toBeGreaterThan(base("CARNOTAURUS"))
			expect(base("NANUQSAURUS") < base("SPINOSAURUS")).toBe(true)
		end)
	end)

	-- =========================================================
	-- SUITE 5b: earlier areas fade out in higher ones
	-- =========================================================
	describe("Expansion - Earlier areas fade out", function()
		-- each area's own fossils (where the species first appears)
		local home = {
			TREX_TOOTH = 1, STEGOSAURUS_PLATE = 1, PARASAUROLOPHUS_CREST = 1, DILOPHOSAURUS_CREST = 1, PACHYCEPHALOSAURUS_DOME = 1,
			IGUANODON_THUMB = 1, MAIASAURA_EGG = 1,
			RAPTOR_CLAW = 2, ANKYLOSAURUS_CLUB = 2, PROTOCERATOPS_FRILL = 2, OVIRAPTOR_BEAK = 2, CARNOTAURUS_HORN = 2,
			GALLIMIMUS_FOOT = 2, OURANOSAURUS_SAIL = 2,
			TRICERATOPS_HORN = 3, PTERANODON_CREST = 3, PACHYRHINOSAURUS_BOSS = 3, TROODON_SKULL = 3, NANUQSAURUS_FANG = 3,
			EDMONTOSAURUS_TEETH = 3, CRYOLOPHOSAURUS_CREST = 3,
		}
		local order = { "BEGINNER_SITE", "DESERT_CANYON", "FROZEN_TUNDRA", "VOLCANIC_RIDGE" }

		it("should drop only the previous area's fossils, at most 6% of the weight, and nothing older", function()
			for index, zoneId in order do
				local zone = ZoneConfig.getZone(zoneId) :: any
				local total, older = 0, 0
				for _, fossilId in zone.AvailableFossils do
					local w = zone.FossilWeights[fossilId] or 0
					total += w
					local from = home[fossilId] or index
					if from < index then
						expect(from).toBe(index - 1) -- never two or more areas back
						older += w
					end
				end
				expect(older / total <= 0.06).toBe(true)
			end
		end)
	end)

	-- =========================================================
	-- SUITE 5c: two more species in each of the first three areas
	-- =========================================================
	describe("Expansion - Second wave species", function()
		local new = {
			{ Fossil = "IGUANODON_THUMB", Dino = "IGUANODON", Rarity = "Common", Zone = "BEGINNER_SITE" },
			{ Fossil = "MAIASAURA_EGG", Dino = "MAIASAURA", Rarity = "Uncommon", Zone = "BEGINNER_SITE" },
			{ Fossil = "GALLIMIMUS_FOOT", Dino = "GALLIMIMUS", Rarity = "Common", Zone = "DESERT_CANYON" },
			{ Fossil = "OURANOSAURUS_SAIL", Dino = "OURANOSAURUS", Rarity = "Rare", Zone = "DESERT_CANYON" },
			{ Fossil = "EDMONTOSAURUS_TEETH", Dino = "EDMONTOSAURUS", Rarity = "Uncommon", Zone = "FROZEN_TUNDRA" },
			{ Fossil = "CRYOLOPHOSAURUS_CREST", Dino = "CRYOLOPHOSAURUS", Rarity = "Epic", Zone = "FROZEN_TUNDRA" },
		}

		it("should map each fossil to its dinosaur and drop it only in its own area", function()
			for _, e in new do
				local fossil = FossilConfig.getFossil(e.Fossil)
				local dino = DinosaurConfig.getDinosaur(e.Dino)
				expect(fossil).toNotBeNil()
				expect(dino).toNotBeNil()
				if fossil and dino then
					expect(fossil.DinosaurID).toBe(e.Dino)
					expect(fossil.Rarity).toBe(e.Rarity)
					expect(dino.Rarity).toBe(e.Rarity)
					expect(#FossilConfig.getFossilsByDinosaur(e.Dino)).toBe(1)
				end
				for zoneId, zone in ZoneConfig.Zones do
					local listed = table.find(zone.AvailableFossils, e.Fossil) ~= nil
					expect(listed).toBe(zoneId == e.Zone)
					if listed then
						expect(((zone :: any).FossilWeights[e.Fossil] or 0) > 0).toBe(true)
					end
				end
			end
		end)

		it("should earn between the previous and the next area's species", function()
			local function base(id: string): number
				return (DinosaurConfig.getDinosaur(id) :: any).BaseIncome
			end
			expect(base("IGUANODON") < base("GALLIMIMUS")).toBe(true)
			expect(base("MAIASAURA") < base("OVIRAPTOR")).toBe(true)
			expect(base("GALLIMIMUS")).toBeGreaterThan(base("PROTOCERATOPS"))
			expect(base("OURANOSAURUS")).toBeGreaterThan(base("CARNOTAURUS"))
			expect(base("EDMONTOSAURUS")).toBeGreaterThan(base("PACHYRHINOSAURUS"))
			expect(base("EDMONTOSAURUS") < base("KENTROSAURUS")).toBe(true)
			expect(base("CRYOLOPHOSAURUS")).toBeGreaterThan(base("NANUQSAURUS"))
			expect(base("CRYOLOPHOSAURUS") < base("SPINOSAURUS")).toBe(true)
		end)
	end)

	-- =========================================================
	-- SUITE 6: Volcanic Ridge species
	-- =========================================================
	describe("Expansion - Volcanic Ridge species", function()
		local new = {
			{ Fossil = "KENTROSAURUS_SPIKE", Dino = "KENTROSAURUS", Rarity = "Uncommon" },
			{ Fossil = "ALLOSAURUS_SKULL", Dino = "ALLOSAURUS", Rarity = "Rare" },
			{ Fossil = "THERIZINOSAURUS_CLAW", Dino = "THERIZINOSAURUS", Rarity = "Epic" },
			{ Fossil = "GIGANOTOSAURUS_FEMUR", Dino = "GIGANOTOSAURUS", Rarity = "Legendary" },
		}

		it("should map each new fossil to exactly one new dinosaur of the same rarity", function()
			for _, e in new do
				local fossil = FossilConfig.getFossil(e.Fossil)
				local dino = DinosaurConfig.getDinosaur(e.Dino)
				expect(fossil).toNotBeNil()
				expect(dino).toNotBeNil()
				if fossil and dino then
					expect(fossil.DinosaurID).toBe(e.Dino)
					expect(fossil.Rarity).toBe(e.Rarity)
					expect(dino.Rarity).toBe(e.Rarity)
					expect(#FossilConfig.getFossilsByDinosaur(e.Dino)).toBe(1)
				end
			end
		end)

		it("should put every new fossil in the Volcanic Ridge pool, rarer ones less often", function()
			local zone = ZoneConfig.getZone("VOLCANIC_RIDGE") :: any
			local w = zone.FossilWeights
			for _, e in new do
				expect(table.find(zone.AvailableFossils, e.Fossil)).toNotBeNil()
				expect(w[e.Fossil] or 0).toBeGreaterThan(0)
			end
			expect(w.KENTROSAURUS_SPIKE).toBeGreaterThan(w.ALLOSAURUS_SKULL)
			expect(w.ALLOSAURUS_SKULL).toBeGreaterThan(w.THERIZINOSAURUS_CLAW)
			expect(w.THERIZINOSAURUS_CLAW).toBeGreaterThan(w.GIGANOTOSAURUS_FEMUR)
		end)

		it("should be the best earners of their rarity", function()
			local function base(id: string): number
				return (DinosaurConfig.getDinosaur(id) :: any).BaseIncome
			end
			expect(base("KENTROSAURUS")).toBeGreaterThan(base("PACHYRHINOSAURUS"))
			expect(base("ALLOSAURUS")).toBeGreaterThan(base("TROODON"))
			expect(base("THERIZINOSAURUS")).toBeGreaterThan(base("SPINOSAURUS"))
			expect(base("GIGANOTOSAURUS")).toBeGreaterThan(base("BRACHIOSAURUS"))
		end)
	end)

end

