--!strict
--[[
	Shop.spec
	Tests for the public Tool Shop (ShopService).

	Verifies that:
	  1. The world has a Tool Shop with a "Browse Tools" prompt.
	  2. Only positions next to the shop count as "at the shop" (buying is refused elsewhere).
	  3. Buying through the shop charges the price, adds the tool and equips it.
	  4. Selling fossils pays ItemUtils.getSellPrice, puts down a carried fossil and
	     never sells anything that is not a fossil.

	Uses a stand-in player (no Player instance), so the distance check of
	ShopService.buy itself is skipped; the distance rule is tested through isNearShop.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework    = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils        = require(ReplicatedStorage.Modules.ItemUtils)
local EquipmentConfig  = require(ReplicatedStorage.Configurations.EquipmentConfig)
local DataService      = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local describe   = TestFramework.describe
local it         = TestFramework.it
local expect     = TestFramework.expect
local beforeEach = TestFramework.beforeEach
local afterEach  = TestFramework.afterEach

local BUYER = { UserId = 999060, Name = "ShopBuyer" }

return function(ShopService: any, CarryingService: any)

	describe("ShopService - Public Tool Shop", function()
		beforeEach(function()
			CarryingService.clearCarriedItem(BUYER.UserId)
			DataService.removePlayerData(BUYER.UserId)
			DataService.initPlayerData(BUYER :: any)
		end)

		afterEach(function()
			CarryingService.clearCarriedItem(BUYER.UserId)
			DataService.removePlayerData(BUYER.UserId)
		end)

		it("should have a Tool Shop in the world with a Browse prompt", function()
			local shops = ShopService.getShops()
			expect(#shops >= 1).toBe(true)
			local prompt = shops[1]:FindFirstChild("ShopPrompt", true)
			expect(prompt).toNotBeNil()
			expect(prompt:IsA("ProximityPrompt")).toBe(true)
		end)

		it("should only count positions next to the shop as at the shop", function()
			local pivot = ShopService.getShops()[1]:GetPivot().Position
			expect(ShopService.isNearShop(pivot + Vector3.new(-8, 3, 0))).toBe(true)
			expect(ShopService.isNearShop(pivot + Vector3.new(0, 0, 200))).toBe(false)
		end)

		it("should buy a tool through the shop, charging the price and equipping it", function()
			local data = DataService.getPlayerData(BUYER.UserId)
			local price = (EquipmentConfig.getEquipment("IRON_SHOVEL") :: any).Cost
			data.Money = price + 750
			data.Level = 5

			local success = ShopService.buy(BUYER.UserId, "IRON_SHOVEL")
			expect(success).toBe(true)
			expect(data.Money).toBe(750)
			expect(table.find(data.Equipment.OwnedEquipment, "IRON_SHOVEL")).toNotBeNil()
			expect(data.Equipment.ActiveShovel).toBe("IRON_SHOVEL")

			-- Buying the same tool again is refused and costs nothing.
			local again = ShopService.buy(BUYER.UserId, "IRON_SHOVEL")
			expect(again).toBe(false)
			expect(data.Money).toBe(750)
		end)

		it("should sell fossils for the shown price, drop a carried one and keep non-fossils", function()
			local data = DataService.getPlayerData(BUYER.UserId)
			local startMoney = data.Money

			local clean = ItemUtils.createFossilItem("TREX_TOOTH")
			local dirty = ItemUtils.createFossilItem("TREX_TOOTH")
			assert(clean and dirty, "could not create fossils")
			clean.IsCleaned = true
			clean.Quality = 80
			local dna = ItemUtils.createEggItem(clean)
			assert(dna, "could not create DNA")
			InventoryService.addItem(BUYER.UserId, clean)
			InventoryService.addItem(BUYER.UserId, dirty)
			InventoryService.addItem(BUYER.UserId, dna)
			CarryingService.setCarriedItem(BUYER.UserId, clean.ItemUID)

			-- A cleaned fossil is worth more than a dirty one.
			local cleanPrice = ItemUtils.getSellPrice(clean)
			local dirtyPrice = ItemUtils.getSellPrice(dirty)
			expect(cleanPrice > dirtyPrice).toBe(true)

			local success, _, earned = ShopService.sell(BUYER.UserId, { clean.ItemUID, dirty.ItemUID, dna.ItemUID })
			expect(success).toBe(true)
			expect(earned).toBe(cleanPrice + dirtyPrice)
			expect(data.Money).toBe(startMoney + cleanPrice + dirtyPrice)
			expect(InventoryService.hasItem(BUYER.UserId, clean.ItemUID)).toBe(false)
			expect(InventoryService.hasItem(BUYER.UserId, dirty.ItemUID)).toBe(false)
			expect(InventoryService.hasItem(BUYER.UserId, dna.ItemUID)).toBe(true)
			expect(CarryingService.getCarriedUID(BUYER.UserId)).toBeNil()

			-- Selling again finds nothing and pays nothing.
			local again = ShopService.sell(BUYER.UserId, { clean.ItemUID })
			expect(again).toBe(false)
			expect(data.Money).toBe(startMoney + cleanPrice + dirtyPrice)
		end)

		it("should never sell a starred fossil, and only sell what the ticks match", function()
			local data = DataService.getPlayerData(BUYER.UserId)
			local startMoney = data.Money

			local starred = ItemUtils.createFossilItem("TREX_TOOTH", { SkinTier = "Gold" })
			local plain = ItemUtils.createFossilItem("TREX_TOOTH")
			assert(starred and plain, "could not create fossils")
			InventoryService.addItem(BUYER.UserId, starred)
			InventoryService.addItem(BUYER.UserId, plain)
			expect(InventoryService.setFavorite(BUYER.UserId, starred.ItemUID, true)).toBe(true)

			local ticks = { Rarity = {}, Size = {}, Skin = {} } :: any
			expect(ItemUtils.matchesSellFilter(plain, ticks)).toBe(false) -- nothing ticked
			ticks.Skin.Gold = true
			expect(ItemUtils.matchesSellFilter(plain, ticks)).toBe(false)
			ticks.Skin.Normal = true
			expect(ItemUtils.matchesSellFilter(plain, ticks)).toBe(true)
			expect(ItemUtils.matchesSellFilter(starred, ticks)).toBe(false)

			local success, _, earned = ShopService.sell(BUYER.UserId, { starred.ItemUID, plain.ItemUID })
			expect(success).toBe(true)
			expect(earned).toBe(ItemUtils.getSellPrice(plain))
			expect(data.Money).toBe(startMoney + ItemUtils.getSellPrice(plain))
			expect(InventoryService.hasItem(BUYER.UserId, starred.ItemUID)).toBe(true)

			InventoryService.setFavorite(BUYER.UserId, starred.ItemUID, false)
			expect((ShopService.sell(BUYER.UserId, { starred.ItemUID }))).toBe(true)
			expect(InventoryService.hasItem(BUYER.UserId, starred.ItemUID)).toBe(false)
		end)
	end)

end
