--!strict
--[[
	NpcQuests.spec
	NPC missions (QuestConfig.Chains + QuestService):
	  1. Every NPC has 5 missions and a boss fight, with objectives that read real PlayerData.
	  2. Dialog modes: Locked (zone closed), Offer, Progress, Ready, Done.
	  3. Accept → Ready → Claim pays money once, moves to the next mission, caps the XP.
	  4. Counts read lifetime statistics; "in the cage" goals read the cage.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types = require(ReplicatedStorage.Modules.Types)
local QuestConfig = require(ReplicatedStorage.Configurations.QuestConfig)
local NpcConfig = require(ReplicatedStorage.Configurations.NpcConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

return function(QuestService: any, DataService: any)
	local TEST_ID = 990077

	local function fresh(): any
		local data = Types.getDefaultPlayerData()
		DataService.setPlayerData(TEST_ID, data)
		return data
	end

	-- a stand-in Player: QuestService only reads UserId (remotes ignore it in tests)
	local fakePlayer = { UserId = TEST_ID } :: any

	describe("NPC missions - config", function()
		it("every NPC has 5 missions and a boss fight", function()
			for _, npc in NpcConfig.Npcs do
				expect(QuestConfig.chainLength(npc.NpcID)).toBe(6)
				expect(QuestConfig.regularLength(npc.NpcID)).toBe(5)
			end
		end)

		it("every objective reads a new player's data without errors and starts unfinished", function()
			local data = Types.getDefaultPlayerData()
			for _, npcId in QuestConfig.NpcOrder do
				for step = 1, QuestConfig.chainLength(npcId) do
					local quest = QuestConfig.getQuest(npcId, step) :: any
					local rows, done = QuestConfig.evaluate(quest, data)
					expect(#rows > 0).toBe(true)
					expect(done).toBe(false)
				end
			end
		end)

		it("dig counts are per zone", function()
			local data = Types.getDefaultPlayerData()
			data.Statistics.ZoneDigs = { DESERT_CANYON = 8, BEGINNER_SITE = 1 }
			local _, desertDone = QuestConfig.evaluate(QuestConfig.getQuest("MAYA", 1) :: any, data)
			expect(desertDone).toBe(true)
			local _, tundraDone = QuestConfig.evaluate(QuestConfig.getQuest("DR_FROST", 1) :: any, data)
			expect(tundraDone).toBe(false)
		end)

		it("delivery and area cage goals read the saved data", function()
			local data = Types.getDefaultPlayerData()
			data.Statistics.TotalDeliveries = 3
			data.CageAssignments.CAGE_1 = { DinosaurItem = { DinosaurID = "DIMORPHODON", SizeTier = "Giant", SkinTier = "Normal" } }
			expect((select(2, QuestConfig.evaluate(QuestConfig.getQuest("DR_FROST", 4) :: any, data)))).toBe(true)

			data.CageAssignments.CAGE_2 = { DinosaurItem = { DinosaurID = "HESPERORNIS", SizeTier = "Small", SkinTier = "Normal" } }
			data.CageAssignments.CAGE_3 = { DinosaurItem = { DinosaurID = "TREX", SizeTier = "Small", SkinTier = "Normal" } }
			local gale = QuestConfig.getQuest("DR_GALE", 3) :: any
			expect((select(2, QuestConfig.evaluate(gale, data)))).toBe(false) -- only 2 from the Cliffs
			data.CageAssignments.CAGE_4 = { DinosaurItem = { DinosaurID = "TAPEJARA", SizeTier = "Small", SkinTier = "Normal" } }
			expect((select(2, QuestConfig.evaluate(gale, data)))).toBe(true)
		end)

		it("cage goals look at species and variants in the cage", function()
			local data = Types.getDefaultPlayerData()
			local quest = QuestConfig.getQuest("MAYA", 2) :: any -- Velociraptor or Oviraptor
			expect((select(2, QuestConfig.evaluate(quest, data)))).toBe(false)
			data.CageAssignments.CAGE_1 = { DinosaurItem = { DinosaurID = "OVIRAPTOR", ConfigID = "OVIRAPTOR", SizeTier = "Small", SkinTier = "Normal" } }
			expect((select(2, QuestConfig.evaluate(quest, data)))).toBe(true)

			local gold = QuestConfig.getQuest("MAYA", 3) :: any -- Gold+ skin
			expect((select(2, QuestConfig.evaluate(gold, data)))).toBe(false)
			data.CageAssignments.CAGE_2 = { DinosaurItem = { DinosaurID = "TREX", ConfigID = "TREX", SizeTier = "Small", SkinTier = "Diamond" } }
			expect((select(2, QuestConfig.evaluate(gold, data)))).toBe(true)
		end)
	end)

	describe("NPC missions - finished chain bonus", function()
		local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)

		it("each finished chain multiplies cage income and XP by 1.05, unfinished ones do not", function()
			local data = fresh()
			data.CageAssignments.CAGE_1 = { DinosaurItem = { ItemType = "Dinosaur", DinosaurID = "TREX", ConfigID = "TREX",
				Rarity = "Mythic", SizeTier = "Colossal", SkinTier = "Prismatic" } }
			local baseIncome = QuestConfig.incomePerSecond(data)
			local baseXP = UpgradeConfig.scaleXP(data, 1000)

			data.NpcQuests = { PROF_CROC = { Step = QuestConfig.regularLength("PROF_CROC"), Accepted = true } }
			expect(QuestConfig.completedChains(data)).toBe(0)
			expect(QuestConfig.chainMultiplier(data)).toBe(1)

			data.NpcQuests.PROF_CROC = { Step = QuestConfig.regularLength("PROF_CROC") + 1, Accepted = false }
			expect(QuestConfig.completedChains(data)).toBe(1)
			expect(QuestConfig.chainMultiplier(data)).toBe(QuestConfig.ChainBonus)
			expect(UpgradeConfig.scaleXP(data, 1000)).toBe(math.floor(baseXP * QuestConfig.ChainBonus + 0.5))
			local boosted = QuestConfig.incomePerSecond(data)
			expect(math.abs(boosted - baseIncome * QuestConfig.ChainBonus) <= 2).toBe(true)

			data.NpcQuests.MAYA = { Step = QuestConfig.regularLength("MAYA") + 1, Accepted = false }
			expect(QuestConfig.chainMultiplier(data)).toBe(QuestConfig.ChainBonus ^ 2)
		end)
	end)
	describe("NPC missions - accept and claim", function()
		it("a closed zone's NPC is Locked; the Beginner NPC offers mission 1", function()
			local data = fresh()
			expect(QuestService.getDialog(data, "MAYA").Mode).toBe("Locked")
			local dialog = QuestService.getDialog(data, "PROF_CROC")
			expect(dialog.Mode).toBe("Offer")
			expect(dialog.Step).toBe(1)
		end)

		it("claiming needs an accepted, finished mission", function()
			local data = fresh()
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(false)
			expect((QuestService.accept(fakePlayer, "PROF_CROC"))).toBe(true)
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Progress")
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(false)
		end)

		it("claim pays once, moves to the next mission and caps the XP", function()
			local data = fresh()
			QuestService.accept(fakePlayer, "PROF_CROC")
			data.Statistics.ZoneDigs = { BEGINNER_SITE = 3 }
			data.Statistics.TotalFossilsCleaned = 3
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Ready")

			local money = data.Money
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(true)
			expect(data.Money).toBe(money + 150)
			expect(data.NpcQuests.PROF_CROC.Step).toBe(2)
			expect(data.NpcQuests.PROF_CROC.Accepted).toBe(false)
			-- a second claim pays nothing
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(false)
			expect(data.Money).toBe(money + 150)
			-- XP never exceeds one level's worth from bonuses in a burst
			expect(data.XP <= EconomyConfig.getXPForLevel(2)).toBe(true)
		end)

		it("the last mission is the boss: offered, fought, turned in, then Done", function()
			local data = fresh()
			data.NpcQuests.PROF_CROC = { Step = 6, Accepted = false }
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Offer")
			expect((QuestService.accept(fakePlayer, "PROF_CROC"))).toBe(true)
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Boss")
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(false)
			data.BossWins = { BONE_REX = true }
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Ready")
			local money = data.Money
			expect((QuestService.claim(fakePlayer, "PROF_CROC"))).toBe(true)
			expect(data.Money).toBe(money + 2500)
			expect(QuestService.getDialog(data, "PROF_CROC").Mode).toBe("Done")
		end)

		it("save migration keeps valid NPC states and drops junk", function()
			local raw = Types.getDefaultPlayerData() :: any
			raw.NpcQuests = { MAYA = { Step = 3, Accepted = true }, BAD = "x", PROF_CROC = { Step = 0 } }
			raw.Statistics.ZoneDigs = nil
			local migrated = DataService.validateAndMigrate(raw) :: any
			expect(migrated.NpcQuests.MAYA.Step).toBe(3)
			expect(migrated.NpcQuests.MAYA.Accepted).toBe(true)
			expect(migrated.NpcQuests.BAD).toBeNil()
			expect(migrated.NpcQuests.PROF_CROC.Step).toBe(1)
			expect(typeof(migrated.Statistics.ZoneDigs)).toBe("table")
			expect(migrated.Statistics.TotalMerges).toBe(0)
			expect(migrated.Statistics.TotalDeliveries).toBe(0)
			DataService.removePlayerData(TEST_ID)
		end)
	end)
end
