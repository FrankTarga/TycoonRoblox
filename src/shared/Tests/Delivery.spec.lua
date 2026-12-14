--!strict
--[[
	Delivery.spec
	Fossil Delivery (DeliveryService):
	  1. Too few cleaned fossils: nothing is taken or paid.
	  2. A delivery takes the asked number (the least valuable), pays once and starts the wait.
	  3. Old saves get an empty order; a broken one is dropped and the wait is bounded.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DeliveryConfig = require(ReplicatedStorage.Configurations.DeliveryConfig)
local DataService = require(ServerScriptService.Services.DataService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local DeliveryService = require(ServerScriptService.Services.DeliveryService)

local describe = TestFramework.describe
local it = TestFramework.it
local expect = TestFramework.expect

local USER_ID = 990099
local FOSSIL = "IGUANODON_THUMB"

local function fresh(): any
	local data = Types.getDefaultPlayerData()
	data.Delivery = { FossilID = FOSSIL, ZoneID = "BEGINNER_SITE", Count = 2, NextAt = 0, Accepted = true }
	DataService.setPlayerData(USER_ID, data)
	return data
end

local function fossil(cleaned: boolean, skin: string): any
	local item = ItemUtils.createFossilItem(FOSSIL, { SizeTier = "Small", SkinTier = skin }) :: any
	item.IsCleaned = cleaned
	InventoryService.addItem(USER_ID, item)
	return item
end

local function has(item: any): boolean
	return InventoryService.getItem(USER_ID, item.ItemUID) ~= nil
end

return function()
	describe("Fossil Delivery", function()
		it("takes nothing and pays nothing without enough cleaned fossils", function()
			local data = fresh()
			local clean, dirty = fossil(true, "Normal"), fossil(false, "Normal")
			local money = data.Money
			expect((DeliveryService.deliver(USER_ID))).toBe(false)
			expect(has(clean)).toBe(true)
			expect(has(dirty)).toBe(true)
			expect(data.Money).toBe(money)
		end)

		it("cannot be handed in before it is accepted", function()
			local data = fresh()
			data.Delivery.Accepted = false
			local first, second = fossil(true, "Normal"), fossil(true, "Normal")
			local money = data.Money
			expect((DeliveryService.deliver(USER_ID))).toBe(false)
			expect(has(first)).toBe(true)
			expect(data.Money).toBe(money)

			expect((DeliveryService.accept(USER_ID))).toBe(true)
			expect((DeliveryService.accept(USER_ID))).toBe(false)
			expect((DeliveryService.deliver(USER_ID))).toBe(true)
			expect(has(second)).toBe(false)
		end)

		it("takes the least valuable ones, pays once and then waits", function()
			local data = fresh()
			local gold = fossil(true, "Gold")
			local first, second = fossil(true, "Normal"), fossil(true, "Normal")
			local money = data.Money
			local expected = DeliveryConfig.ZonePay.BEGINNER_SITE.Money
				+ (ItemUtils.getSellPrice(first) + ItemUtils.getSellPrice(second)) * DeliveryConfig.ValueMultiplier

			local ok, _, paid = DeliveryService.deliver(USER_ID)
			expect(ok).toBe(true)
			expect(paid).toBe(expected)
			expect(data.Statistics.TotalDeliveries).toBe(1) -- counted once, for the NPC missions
			expect(data.Money).toBe(money + expected)
			expect(has(gold)).toBe(true)
			expect(has(first)).toBe(false)
			expect(has(second)).toBe(false)

			fossil(true, "Normal")
			fossil(true, "Normal")
			expect((DeliveryService.deliver(USER_ID))).toBe(false)
			expect(data.Money).toBe(money + expected)
			expect(data.Statistics.TotalDeliveries).toBe(1)
			expect(DeliveryService.getOrder(USER_ID)).toBeNil()
		end)

		it("migrates old and broken saves", function()
			local old = DataService.validateAndMigrate({})
			expect(old.Delivery.NextAt).toBe(0)
			expect(old.Delivery.FossilID).toBeNil()

			local broken = DataService.validateAndMigrate({
				Delivery = { FossilID = "NOT_A_FOSSIL", ZoneID = "BEGINNER_SITE", Count = 2, NextAt = 10 ^ 12 },
			})
			expect(broken.Delivery.FossilID).toBeNil()
			expect(broken.Delivery.NextAt <= os.time() + DeliveryConfig.Cooldown).toBe(true)
		end)
	end)
end
