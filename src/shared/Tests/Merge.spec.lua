--!strict
--[[
	Merge.spec
	Merge Station: 3 dinosaurs of one species (any size and skin) become 1.
	  1. The chances shown to the player add up to 100%, and 3 identical dinosaurs
	     always give the next tier.
	  2. Another species or a repeated dinosaur is refused and nothing is taken.
	  3. A merge takes the 3 once, rolls a result that the chances allow, hides it until
	     it is ready and hands it over once.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local MergeConfig = require(ReplicatedStorage.Configurations.MergeConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local MergeService = require(ServerScriptService.Services.MergeService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

local USER_ID = 990088

local function dinosaur(fossilId: string, size: string, skin: string): any
	local fossil = ItemUtils.createFossilItem(fossilId) :: any
	fossil.IsCleaned = true
	local item = ItemUtils.createDinosaurItem(ItemUtils.createEggItem(fossil) :: any) :: any
	item.SizeTier = size
	item.SkinTier = skin
	return item
end

local function fresh(items: { any }): any
	local data = Types.getDefaultPlayerData()
	data.Money = 10 ^ 9
	DataService.setPlayerData(USER_ID, data)
	MergeService.reset(USER_ID)
	for _, item in items do
		InventoryService.addItem(USER_ID, item)
	end
	return data
end

local function uids(items: { any }): { string }
	return { items[1].ItemUID, items[2].ItemUID, items[3].ItemUID }
end

local function chanceOf(list: { any }, tier: string): number
	for _, entry in list do
		if entry.Tier == tier then return entry.Chance end
	end
	return 0
end

local function total(list: { any }): number
	local sum = 0
	for _, entry in list do
		sum += entry.Chance
	end
	return math.floor(sum * 1000 + 0.5)
end

return function()
	describe("Merge - chances", function()
		it("3 identical dinosaurs always give the next tier of the chosen axis", function()
			local items = {}
			for i = 1, 3 do items[i] = { SizeTier = "Small", SkinTier = "Gold" } end
			local odds = MergeConfig.getOdds(items, "Size") :: any
			expect(chanceOf(odds.Size, "Medium")).toBe(1)
			expect(chanceOf(odds.Skin, "Gold")).toBe(1)
		end)

		it("a mix adds up to 100% and only the evolved axis can pass the best tier", function()
			local items = {
				{ SizeTier = "Large", SkinTier = "Gold" },
				{ SizeTier = "Large", SkinTier = "Normal" },
				{ SizeTier = "Small", SkinTier = "Normal" },
			}
			local odds = MergeConfig.getOdds(items, "Size") :: any
			expect(total(odds.Size)).toBe(1000)
			expect(total(odds.Skin)).toBe(1000)
			expect(chanceOf(odds.Size, "Giant")).toBe(MergeConfig.UpgradeChanceByBest[2])
			expect(chanceOf(odds.Skin, "Diamond")).toBe(0)
		end)

		it("a maxed axis cannot be evolved", function()
			local items = {
				{ SizeTier = "Colossal", SkinTier = "Normal" },
				{ SizeTier = "Small", SkinTier = "Normal" },
				{ SizeTier = "Small", SkinTier = "Normal" },
			}
			expect((MergeConfig.getOdds(items, "Size"))).toBeNil()
			expect((MergeConfig.getOdds(items, "Auto") :: any).Mode).toBe("Skin")
		end)
	end)

	describe("Merge - items", function()
		it("refuses another species or a repeated dinosaur and takes nothing", function()
			local items = {
				dinosaur("TREX_TOOTH", "Small", "Normal"),
				dinosaur("TREX_TOOTH", "Large", "Gold"),
				dinosaur("IGUANODON_THUMB", "Small", "Normal"),
			}
			local data = fresh(items)
			local money = data.Money
			expect((MergeService.startMerge(USER_ID, uids(items), "Size"))).toBe(false)
			expect((MergeService.startMerge(USER_ID, { items[1].ItemUID, items[1].ItemUID, items[2].ItemUID }, "Size"))).toBe(false)
			for _, item in items do
				expect(InventoryService.getItem(USER_ID, item.ItemUID) == nil).toBe(false)
			end
			expect(data.Money).toBe(money)
		end)

		it("takes the 3 once and gives back 1 dinosaur, once", function()
			local items = {
				dinosaur("TREX_TOOTH", "Small", "Normal"),
				dinosaur("TREX_TOOTH", "Large", "Gold"),
				dinosaur("TREX_TOOTH", "Small", "Silver"),
			}
			local odds = MergeConfig.getOdds(items, "Size") :: any
			local data = fresh(items)
			local money = data.Money
			local fee = MergeService.getFee(items)

			expect((MergeService.startMerge(USER_ID, uids(items), "Size"))).toBe(true)
			expect((MergeService.startMerge(USER_ID, uids(items), "Size"))).toBe(false)
			for _, item in items do
				expect(InventoryService.getItem(USER_ID, item.ItemUID)).toBeNil()
			end
			expect(data.Money).toBe(money - fee)
			expect(MergeService.getClientState(USER_ID).Result).toBeNil()

			MergeService.forceComplete(USER_ID)
			local ok, _, result = MergeService.collectMerge(USER_ID)
			expect(ok).toBe(true)
			expect(chanceOf(odds.Size, (result :: any).SizeTier) > 0).toBe(true)
			expect(chanceOf(odds.Skin, (result :: any).SkinTier) > 0).toBe(true)
			expect(InventoryService.getItem(USER_ID, (result :: any).ItemUID) == nil).toBe(false)
			expect((MergeService.collectMerge(USER_ID))).toBe(false)
			MergeService.reset(USER_ID)
		end)
	end)
end
