--!strict
--[[
	Boss.spec
	Boss reward (BossService, BossConfig, DinosaurConfig.Bosses): the saved data and the
	items. The fight itself is checked by playing.

	Verifies that:
	  1. The egg is given once, also with the egg limit already reached.
	  2. It hatches into the boss dinosaur, which earns income.
	  3. The boss reward cannot be traded, sold or merged, and stays out of the Index.
	  4. Migration keeps only valid BossWins entries.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local QuestConfig = require(ReplicatedStorage.Configurations.QuestConfig)
local BossConfig = require(ReplicatedStorage.Configurations.BossConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local CageService = require(ServerScriptService.Services.CageService)
local MergeService = require(ServerScriptService.Services.MergeService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

return function(BossService: any)
	local userId = 999091

	local function fresh(): any
		DataService.removePlayerData(userId)
		return DataService.initPlayerData({ UserId = userId, Name = "BossPlayer" } :: any)
	end

	local function eggCount(data: any): number
		local n = 0
		for _, item in data.Inventory do
			if item.ItemType == "Egg" and item.DinosaurID == "BONE_REX" then n += 1 end
		end
		return n
	end

	describe("Boss reward", function()
		it("gives the egg only once", function()
			local data = fresh()
			expect(BossService.grantReward(userId, "BONE_REX")).toBe(true)
			expect(BossService.grantReward(userId, "BONE_REX")).toBe(false)
			expect(eggCount(data)).toBe(1)
			expect(data.BossWins.BONE_REX).toBe(true)
		end)

		it("is given even with the egg limit reached", function()
			local data = fresh()
			for _ = 1, HatchConfig.MaxEggs do
				local fossil = ItemUtils.createFossilItem("IGUANODON_THUMB") :: any
				fossil.IsCleaned = true
				InventoryService.addItem(userId, ItemUtils.createEggItem(fossil) :: any)
			end
			expect(BossService.grantReward(userId, "BONE_REX")).toBe(true)
			expect(eggCount(data)).toBe(1)
		end)

		it("hatches into the boss dinosaur, which earns and stays with its owner", function()
			local data = fresh()
			local egg = ItemUtils.createBossEgg("BONE_REX") :: any
			local dino = ItemUtils.createDinosaurItem(egg) :: any
			expect(dino.DinosaurID).toBe("BONE_REX")
			expect(ItemUtils.getDinosaurIncomePerSecond(dino)).toBeGreaterThan(0)
			expect(ItemUtils.isTradeable(dino)).toBe(false)
			local uids = {}
			for i = 1, 3 do
				local copy = table.clone(dino)
				copy.ItemUID = ItemUtils.generateUID()
				InventoryService.addItem(userId, copy)
				uids[i] = copy.ItemUID
			end
			local items = MergeService.validate(userId, uids, "Auto")
			expect(items).toBeNil()
			expect(#data.Inventory).toBe(3)
		end)

		it("every NPC's boss has its own egg and dinosaur", function()
			local data = fresh()
			for _, npcId in QuestConfig.NpcOrder do
				local boss = BossConfig.getByNpc(npcId) :: any
				local mission = QuestConfig.getQuest(npcId, QuestConfig.chainLength(npcId)) :: any
				expect(mission.Boss).toBe(boss.BossID)
				expect(DinosaurConfig.getDinosaur(boss.DinosaurID) ~= nil).toBe(true)
				expect(BossService.grantReward(userId, boss.BossID)).toBe(true)
			end
			local eggs = 0
			for _, item in data.Inventory do
				if item.ItemType == "Egg" then eggs += 1 end
			end
			expect(eggs).toBe(#QuestConfig.NpcOrder)
		end)

		it("is not part of the Index", function()
			local data = fresh()
			local money = data.Money
			expect((CageService.registerDiscovery(userId, "BONE_REX"))).toBe(false)
			expect(data.Money).toBe(money)
			expect(DinosaurConfig.Dinosaurs.BONE_REX).toBeNil()
		end)

		it("save migration keeps the Dig Power and drops junk", function()
			local raw = Types.getDefaultPlayerData() :: any
			raw.DigPower = 250
			expect((DataService.validateAndMigrate(raw) :: any).DigPower).toBe(250)
			raw.DigPower = -5
			expect((DataService.validateAndMigrate(raw) :: any).DigPower).toBe(0)
			raw.DigPower = "lots"
			expect((DataService.validateAndMigrate(raw) :: any).DigPower).toBe(0)
		end)

		it("save migration keeps only real wins", function()
			local raw = Types.getDefaultPlayerData() :: any
			raw.BossWins = { BONE_REX = true, OTHER = "yes", [3] = true }
			local migrated = DataService.validateAndMigrate(raw) :: any
			expect(migrated.BossWins.BONE_REX).toBe(true)
			expect(migrated.BossWins.OTHER).toBeNil()
			expect(migrated.BossWins[3]).toBeNil()
			DataService.removePlayerData(userId)
		end)
	end)
end
