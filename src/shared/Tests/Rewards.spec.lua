--!strict
--[[
	Rewards.spec
	Promo codes that give a finished dinosaur (RewardConfig.Codes.ANAMARCHETE).

	Verifies that:
	  1. The code puts one Titanic Prismatic T-Rex (a normal Dinosaur item) in the inventory,
	     whatever the case of the code, and registers the Index discovery.
	  2. A second use of the same code gives nothing more.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DataService = require(ServerScriptService.Services.DataService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

return function(RewardService: any)
	local userId = 999088

	describe("Rewards - Dinosaur promo code", function()
		it("gives a Titanic Prismatic T-Rex once", function()
			DataService.removePlayerData(userId)
			local data = DataService.initPlayerData({ UserId = userId, Name = "RewardPlayer" } :: any) :: any

			local ok = RewardService.redeemCode(userId, " AnaMarchete ")
			expect(ok).toBe(true)
			local dinos = ItemUtils.filterByType(data.Inventory, "Dinosaur")
			expect(#dinos).toBe(1)
			expect(dinos[1].DinosaurID).toBe("TREX")
			expect(dinos[1].SizeTier).toBe("Titanic")
			expect(dinos[1].SkinTier).toBe("Prismatic")
			expect(data.DiscoveredDinosaurs.TREX).toBe(true)

			local again = RewardService.redeemCode(userId, "anamarchete")
			expect(again).toBe(false)
			expect(#ItemUtils.filterByType(data.Inventory, "Dinosaur")).toBe(1)
			DataService.removePlayerData(userId)
		end)
	end)
end
