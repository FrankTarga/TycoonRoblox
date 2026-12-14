--!strict
--[[
	ItemUtils.spec
	Unit tests for Item creation, identification, and machine compatibility.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local TREX_RARITY = (require(ReplicatedStorage.Configurations.DinosaurConfig).getDinosaur("TREX") :: any).Rarity

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

return function()
	describe("One-time dig finds", function()
		local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

		it("should give a Titanic Prismatic fossil on the 35th dig and on no other", function()
			local found = {}
			for digsDone = 0, 500 do
				if EconomyConfig.getGuaranteedDig(digsDone) then
					table.insert(found, digsDone + 1)
				end
			end
			expect(#found).toBe(1)
			expect(found[1]).toBe(35)

			local gift = EconomyConfig.getGuaranteedDig(34) :: any
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH", gift)
			expect(fossil).toNotBeNil()
			if fossil then
				expect(fossil.SizeTier).toBe("Titanic")
				expect(fossil.SkinTier).toBe("Prismatic")
			end
		end)
	end)
	describe("ItemUtils - Item Creation", function()
		it("should create a valid Fossil item from FossilID", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			expect(fossil).toNotBeNil()
			if fossil then
				expect(fossil.ItemType).toBe("Fossil")
				expect(fossil.ConfigID).toBe("TREX_TOOTH")
				expect(fossil.DinosaurID).toBe("TREX")
				expect(fossil.Rarity).toBe(TREX_RARITY)
				expect(fossil.IsCleaned).toBe(false)
				expect(fossil.Quality).toBe(0)
				expect(typeof(fossil.ItemUID)).toBe("string")
				expect(string.len(fossil.ItemUID)).toBeGreaterThan(0)
			end
		end)

		it("should create every fossil in FossilConfig with a matching DNA and a sell price", function()
			local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
			for fossilId, info in FossilConfig.Fossils do
				local fossil = ItemUtils.createFossilItem(fossilId)
				expect(fossil).toNotBeNil()
				if fossil then
					expect(fossil.DinosaurID).toBe(info.DinosaurID)
					expect(fossil.Rarity).toBe(info.Rarity)
					expect(ItemUtils.getSellPrice(fossil)).toBeGreaterThan(0)
					fossil.IsCleaned = true
					local dna = ItemUtils.createEggItem(fossil)
					expect(dna).toNotBeNil()
					if dna then
						expect(dna.ConfigID).toBe(info.DinosaurID .. "_EGG")
					end
				end
			end
		end)

		it("should fail gracefully for unknown FossilID", function()
			local fossil = ItemUtils.createFossilItem("UNKNOWN_FOSSIL_123")
			expect(fossil).toBeNil()
		end)

		it("should create a valid Egg item from a fossil item", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			expect(fossil).toNotBeNil()
			if fossil then
				local dna = ItemUtils.createEggItem(fossil)
				expect(dna).toNotBeNil()
				if dna then
					expect(dna.ItemType).toBe("Egg")
					expect(dna.DinosaurID).toBe("TREX")
					expect(dna.ConfigID).toBe("TREX_EGG")
					-- the hatch time is fixed now: 40 × size × rarity (HatchConfig)
					expect(dna.HatchSeconds).toBe(require(game:GetService("ReplicatedStorage").Configurations.HatchConfig).getHatchSeconds(dna.SizeTier, TREX_RARITY))
					expect(dna.Rarity).toBe(TREX_RARITY)
					expect(typeof(dna.ItemUID)).toBe("string")
					expect(dna.ItemUID).toNotBe(fossil.ItemUID)
				end
			end
		end)

		it("should create a valid Dinosaur item from an Egg item", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				local dna = ItemUtils.createEggItem(fossil)
				if dna then
					local dino = ItemUtils.createDinosaurItem(dna)
					expect(dino).toNotBeNil()
					if dino then
						expect(dino.ItemType).toBe("Dinosaur")
						expect(dino.DinosaurID).toBe("TREX")
						expect(dino.ConfigID).toBe("TREX")
						expect(dino.Rarity).toBe(TREX_RARITY)
					end
				end
			end
		end)
	end)

	describe("ItemUtils - Machine & Cage Compatibility", function()
		it("should reject uncleaned fossils in DNA Extractor", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			expect(fossil).toNotBeNil()
			if fossil then
				expect(fossil.IsCleaned).toBe(false)
				local compatible = ItemUtils.isCompatibleWithMachine(fossil, "DNA_EXTRACTOR")
				expect(compatible).toBe(false)
			end
		end)

		it("should accept cleaned fossils in DNA Extractor", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				fossil.IsCleaned = true
				local compatible = ItemUtils.isCompatibleWithMachine(fossil, "DNA_EXTRACTOR")
				expect(compatible).toBe(true)
			end
		end)

		it("should only allow dinosaurs and eggs to be placed in cages", function()
			local fossil = ItemUtils.createFossilItem("TREX_TOOTH")
			if fossil then
				expect(ItemUtils.canPlaceInCage(fossil)).toBe(false)
				local dna = ItemUtils.createEggItem(fossil)
				if dna then
					expect(ItemUtils.canPlaceInCage(dna)).toBe(true) -- an egg hatches in the cage
					local dino = ItemUtils.createDinosaurItem(dna)
					if dino then
						expect(ItemUtils.canPlaceInCage(dino)).toBe(true)
					end
				end
			end
		end)
	end)
end

