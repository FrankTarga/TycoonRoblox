--!strict
--[[
	Expansion.spec
	The dinosaur roster: species, fossils, areas and rarities.

	Verifies that:
	  1. The first dinosaur species are fully configured (income, rarity, fossil).
	  2. Every fossil leads through ItemUtils to its own dinosaur.
	  3. The 4 excavation zones have valid pools.
	  4. The roster: plant-eaters and lesser-known hunters in the first areas, Velociraptor
	     in area 2, Triceratops in area 3, T-Rex / Carnotaurus / Giganotosaurus only in the
	     last one; each species with one fossil of its own rarity, dropping in its own area.
	  5. Inside an area rarer species drop less often and earn more; a newer area's species
	     out-earn older areas' species of the same rarity.
	  6. Earlier areas fade out: only the previous area's fossils, at most 6% of the weight.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TestFramework   = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils       = require(ReplicatedStorage.Modules.ItemUtils)
local DinosaurConfig  = require(ReplicatedStorage.Configurations.DinosaurConfig)
local FossilConfig    = require(ReplicatedStorage.Configurations.FossilConfig)
local ZoneConfig      = require(ReplicatedStorage.Configurations.ZoneConfig)
local RarityConfig    = require(ReplicatedStorage.Configurations.RarityConfig)

local describe = TestFramework.describe
local it       = TestFramework.it
local expect   = TestFramework.expect

-- Area order and each area's own species (where they first appear)
local ORDER = { "BEGINNER_SITE", "DESERT_CANYON", "FROZEN_TUNDRA", "VOLCANIC_RIDGE",
	"CORAL_LAGOON", "SKYREACH_CLIFFS", "ABYSSAL_TRENCH", "LEVIATHANS_REACH" }
local ROSTER: { [string]: { { Fossil: string, Dino: string, Rarity: string } } } = {
	BEGINNER_SITE = {
		{ Fossil = "IGUANODON_THUMB", Dino = "IGUANODON", Rarity = "Common" },
		{ Fossil = "MAIASAURA_EGG", Dino = "MAIASAURA", Rarity = "Common" },
		{ Fossil = "PARASAUROLOPHUS_CREST", Dino = "PARASAUROLOPHUS", Rarity = "Common" },
		{ Fossil = "PACHYCEPHALOSAURUS_DOME", Dino = "PACHYCEPHALOSAURUS", Rarity = "Uncommon" },
		{ Fossil = "KENTROSAURUS_SPIKE", Dino = "KENTROSAURUS", Rarity = "Uncommon" },
		{ Fossil = "STEGOSAURUS_PLATE", Dino = "STEGOSAURUS", Rarity = "Rare" },
		{ Fossil = "DILOPHOSAURUS_CREST", Dino = "DILOPHOSAURUS", Rarity = "Epic" },
	},
	DESERT_CANYON = {
		{ Fossil = "GALLIMIMUS_FOOT", Dino = "GALLIMIMUS", Rarity = "Common" },
		{ Fossil = "PROTOCERATOPS_FRILL", Dino = "PROTOCERATOPS", Rarity = "Common" },
		{ Fossil = "OVIRAPTOR_BEAK", Dino = "OVIRAPTOR", Rarity = "Uncommon" },
		{ Fossil = "OURANOSAURUS_SAIL", Dino = "OURANOSAURUS", Rarity = "Uncommon" },
		{ Fossil = "ANKYLOSAURUS_CLUB", Dino = "ANKYLOSAURUS", Rarity = "Rare" },
		{ Fossil = "THERIZINOSAURUS_CLAW", Dino = "THERIZINOSAURUS", Rarity = "Rare" },
		{ Fossil = "RAPTOR_CLAW", Dino = "VELOCIRAPTOR", Rarity = "Epic" },
	},
	FROZEN_TUNDRA = {
		{ Fossil = "EDMONTOSAURUS_TEETH", Dino = "EDMONTOSAURUS", Rarity = "Common" },
		{ Fossil = "PACHYRHINOSAURUS_BOSS", Dino = "PACHYRHINOSAURUS", Rarity = "Uncommon" },
		{ Fossil = "TROODON_SKULL", Dino = "TROODON", Rarity = "Uncommon" },
		{ Fossil = "NANUQSAURUS_FANG", Dino = "NANUQSAURUS", Rarity = "Rare" },
		{ Fossil = "CRYOLOPHOSAURUS_CREST", Dino = "CRYOLOPHOSAURUS", Rarity = "Rare" },
		{ Fossil = "TRICERATOPS_HORN", Dino = "TRICERATOPS", Rarity = "Epic" },
		{ Fossil = "BRACHIOSAURUS_VERTEBRA", Dino = "BRACHIOSAURUS", Rarity = "Legendary" },
	},
	VOLCANIC_RIDGE = {
		{ Fossil = "PTERANODON_CREST", Dino = "PTERANODON", Rarity = "Uncommon" },
		{ Fossil = "ALLOSAURUS_SKULL", Dino = "ALLOSAURUS", Rarity = "Rare" },
		{ Fossil = "CARNOTAURUS_HORN", Dino = "CARNOTAURUS", Rarity = "Epic" },
		{ Fossil = "SPINOSAURUS_SPINE", Dino = "SPINOSAURUS", Rarity = "Epic" },
		{ Fossil = "MOSASAURUS_JAW", Dino = "MOSASAURUS", Rarity = "Legendary" },
		{ Fossil = "GIGANOTOSAURUS_FEMUR", Dino = "GIGANOTOSAURUS", Rarity = "Legendary" },
		{ Fossil = "TREX_TOOTH", Dino = "TREX", Rarity = "Mythic" },
	},
	-- World 2
	CORAL_LAGOON = {
		{ Fossil = "NOTHOSAURUS_JAW", Dino = "NOTHOSAURUS", Rarity = "Common" },
		{ Fossil = "PLACODUS_TOOTH_PLATE", Dino = "PLACODUS", Rarity = "Common" },
		{ Fossil = "PTERODACTYLUS_WING_FINGER", Dino = "PTERODACTYLUS", Rarity = "Common" },
		{ Fossil = "ICHTHYOSAURUS_PADDLE", Dino = "ICHTHYOSAURUS", Rarity = "Uncommon" },
		{ Fossil = "RHAMPHORHYNCHUS_TAIL_VANE", Dino = "RHAMPHORHYNCHUS", Rarity = "Uncommon" },
		{ Fossil = "ARCHELON_SHELL_PLATE", Dino = "ARCHELON", Rarity = "Rare" },
		{ Fossil = "PLESIOSAURUS_NECK_VERTEBRA", Dino = "PLESIOSAURUS", Rarity = "Epic" },
	},
	SKYREACH_CLIFFS = {
		{ Fossil = "DIMORPHODON_BEAK", Dino = "DIMORPHODON", Rarity = "Common" },
		{ Fossil = "TAPEJARA_CREST", Dino = "TAPEJARA", Rarity = "Common" },
		{ Fossil = "NYCTOSAURUS_CREST", Dino = "NYCTOSAURUS", Rarity = "Uncommon" },
		{ Fossil = "ANHANGUERA_JAW_TIP", Dino = "ANHANGUERA", Rarity = "Uncommon" },
		{ Fossil = "TROPEOGNATHUS_KEEL", Dino = "TROPEOGNATHUS", Rarity = "Rare" },
		{ Fossil = "HESPERORNIS_TOOTHED_BEAK", Dino = "HESPERORNIS", Rarity = "Rare" },
		{ Fossil = "HATZEGOPTERYX_SKULL", Dino = "HATZEGOPTERYX", Rarity = "Epic" },
	},
	ABYSSAL_TRENCH = {
		{ Fossil = "OPHTHALMOSAURUS_EYE_RING", Dino = "OPHTHALMOSAURUS", Rarity = "Common" },
		{ Fossil = "XIPHACTINUS_FANG", Dino = "XIPHACTINUS", Rarity = "Uncommon" },
		{ Fossil = "METRIORHYNCHUS_FLIPPER", Dino = "METRIORHYNCHUS", Rarity = "Uncommon" },
		{ Fossil = "DUNKLEOSTEUS_ARMOR_PLATE", Dino = "DUNKLEOSTEUS", Rarity = "Rare" },
		{ Fossil = "ELASMOSAURUS_NECK_BONE", Dino = "ELASMOSAURUS", Rarity = "Rare" },
		{ Fossil = "SHONISAURUS_RIB", Dino = "SHONISAURUS", Rarity = "Epic" },
		{ Fossil = "KRONOSAURUS_JAW", Dino = "KRONOSAURUS", Rarity = "Legendary" },
	},
	LEVIATHANS_REACH = {
		{ Fossil = "PLATECARPUS_PADDLE", Dino = "PLATECARPUS", Rarity = "Uncommon" },
		{ Fossil = "TYLOSAURUS_SNOUT", Dino = "TYLOSAURUS", Rarity = "Rare" },
		{ Fossil = "LIOPLEURODON_TOOTH", Dino = "LIOPLEURODON", Rarity = "Epic" },
		{ Fossil = "BASILOSAURUS_VERTEBRA", Dino = "BASILOSAURUS", Rarity = "Epic" },
		{ Fossil = "DEINOSUCHUS_SCUTE", Dino = "DEINOSUCHUS", Rarity = "Legendary" },
		{ Fossil = "QUETZALCOATLUS_WING_BONE", Dino = "QUETZALCOATLUS", Rarity = "Legendary" },
		{ Fossil = "MEGALODON_TOOTH", Dino = "MEGALODON", Rarity = "Mythic" },
	},
}

local function rarityOrder(name: string): number
	local r = RarityConfig.Rarities[name] :: any
	return if r then r.Order else 0
end

local function base(id: string): number
	return (DinosaurConfig.getDinosaur(id) :: any).BaseIncome
end

return function()

	describe("Expansion - Dinosaurs & Fossils Integrity", function()
		local expectedDinos = { "TREX", "VELOCIRAPTOR", "TRICERATOPS", "SPINOSAURUS" }
		local expectedFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "TRICERATOPS_HORN", "SPINOSAURUS_SPINE" }

		it("should configure the first 4 dinosaur species with positive BaseIncome and IncubationTime", function()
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

		it("should produce valid egg and dinosaur items through ItemUtils for each fossil", function()
			for _, fossilId in expectedFossils do
				local fossilItem = ItemUtils.createFossilItem(fossilId)
				expect(fossilItem).toNotBeNil()
				if fossilItem then
					fossilItem.IsCleaned = true
					local egg = ItemUtils.createEggItem(fossilItem)
					expect(egg).toNotBeNil()
					if egg then
						local dinoItem = ItemUtils.createDinosaurItem(egg)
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

	describe("Expansion - Zones Integrity", function()
		it("should configure all 4 excavation zones with valid requirements and fossil pools", function()
			for _, zoneId in ORDER do
				local zone = ZoneConfig.getZone(zoneId)
				expect(zone).toNotBeNil()
				if zone then
					expect(zone.RequiredLevel).toBeGreaterThan(0)
					expect(#zone.AvailableFossils).toBeGreaterThan(0)
					for _, fId in zone.AvailableFossils do
						expect(FossilConfig.getFossil(fId)).toNotBeNil()
						expect(((zone :: any).FossilWeights[fId] or 0) > 0).toBe(true)
					end
				end
			end
		end)
	end)

	describe("Expansion - Roster by area", function()
		it("should give every species one fossil of its rarity, dropping in its own area", function()
			local count = 0
			for _, zoneId in ORDER do
				local zone = ZoneConfig.getZone(zoneId) :: any
				for _, e in ROSTER[zoneId] do
					count += 1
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
					expect(table.find(zone.AvailableFossils, e.Fossil)).toNotBeNil()
				end
			end
			-- every species of the game is in the roster
			local all = 0
			for _ in DinosaurConfig.Dinosaurs do all += 1 end
			expect(count).toBe(all)
		end)

		it("should keep the apex predators for the last area only", function()
			for _, fossilId in { "TREX_TOOTH", "CARNOTAURUS_HORN", "GIGANOTOSAURUS_FEMUR" } do
				for zoneId, zone in ZoneConfig.Zones do
					expect(table.find(zone.AvailableFossils, fossilId) ~= nil).toBe(zoneId == "VOLCANIC_RIDGE")
				end
			end
		end)

		it("should drop rarer species less often and pay them more inside an area", function()
			for _, zoneId in ORDER do
				local w = (ZoneConfig.getZone(zoneId) :: any).FossilWeights
				for _, a in ROSTER[zoneId] do
					for _, b in ROSTER[zoneId] do
						if rarityOrder(a.Rarity) < rarityOrder(b.Rarity) then
							expect(w[a.Fossil] > w[b.Fossil]).toBe(true)
							expect(base(a.Dino) < base(b.Dino)).toBe(true)
						end
					end
				end
			end
		end)

		it("should make a newer area's species out-earn older ones of the same rarity", function()
			for i, older in ORDER do
				for j = i + 1, #ORDER do
					for _, a in ROSTER[older] do
						for _, b in ROSTER[ORDER[j]] do
							if a.Rarity == b.Rarity then
								expect(base(a.Dino) < base(b.Dino)).toBe(true)
							end
						end
					end
				end
			end
		end)
	end)

	describe("Expansion - Earlier areas fade out", function()
		it("should drop only the previous area's fossils, at most 6% of the weight, and nothing older", function()
			local home: { [string]: number } = {}
			for index, zoneId in ORDER do
				for _, e in ROSTER[zoneId] do home[e.Fossil] = index end
			end
			for index, zoneId in ORDER do
				local zone = ZoneConfig.getZone(zoneId) :: any
				local total, older = 0, 0
				for _, fossilId in zone.AvailableFossils do
					local w = zone.FossilWeights[fossilId] or 0
					total += w
					local from = home[fossilId] or index
					expect(from <= index).toBe(true) -- never a later area's species
					if from < index then
						expect(from).toBe(index - 1) -- never two or more areas back
						older += w
					end
				end
				expect(older / total <= 0.06).toBe(true)
			end
		end)
	end)

end
