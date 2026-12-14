--!strict
--[[
	DeliveryConfig
	Fossil Delivery, the side quest to do while eggs hatch: the Dino Trader asks for
	cleaned fossils of one kind, from an area the player has unlocked, and pays much more
	than they are worth. One order at a time; the next one comes Cooldown seconds after
	a delivery. Shared by DeliveryService (server) and the quest tracker.
]]

local DeliveryConfig = {}

DeliveryConfig.Cooldown = 5 * 60
-- how many fossils an order asks for, by rarity; other rarities are never asked
DeliveryConfig.Counts = { Common = 3, Uncommon = 2, Rare = 1 } :: { [string]: number }

-- money on top of the fossils' value, and XP, by the order's area
DeliveryConfig.ZonePay = {
	BEGINNER_SITE = { Money = 750, XP = 100 },
	DESERT_CANYON = { Money = 4000, XP = 200 },
	FROZEN_TUNDRA = { Money = 12000, XP = 350 },
	VOLCANIC_RIDGE = { Money = 35000, XP = 500 },
	CORAL_LAGOON = { Money = 60000, XP = 650 },
	SKYREACH_CLIFFS = { Money = 120000, XP = 800 },
	ABYSSAL_TRENCH = { Money = 240000, XP = 950 },
	LEVIATHANS_REACH = { Money = 480000, XP = 1100 },
} :: { [string]: { Money: number, XP: number } }
DeliveryConfig.ValueMultiplier = 3 -- × the sell price of the fossils handed over

return DeliveryConfig
