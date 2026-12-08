--!strict
--[[
	Shop.spec
	Tests for the public Tool Shop (ShopService).

	Verifies that:
	  1. The world has a Tool Shop with a "Browse Tools" prompt.
	  2. Only positions next to the shop count as "at the shop" (buying is refused elsewhere).
	  3. Buying through the shop charges the price, adds the tool and equips it.

	Uses a stand-in player (no Player instance), so the distance check of
	ShopService.buy itself is skipped; the distance rule is tested through isNearShop.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local DataService   = require(ServerScriptService.Services.DataService)

local describe   = TestFramework.describe
local it         = TestFramework.it
local expect     = TestFramework.expect
local beforeEach = TestFramework.beforeEach
local afterEach  = TestFramework.afterEach

local BUYER = { UserId = 999060, Name = "ShopBuyer" }

return function(ShopService: any)

	describe("ShopService - Public Tool Shop", function()
		beforeEach(function()
			DataService.removePlayerData(BUYER.UserId)
			DataService.initPlayerData(BUYER :: any)
		end)

		afterEach(function()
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
			data.Money = 1000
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
	end)

end
