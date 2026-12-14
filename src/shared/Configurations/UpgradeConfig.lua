--!strict
--[[
	UpgradeConfig
	Park Upgrades: permanent upgrades bought with money at the "Park Upgrades" console on
	every plot (ParkUpgradeService / ParkUpgradeController). Saved per player in
	PlayerData.ParkUpgrades ({ [UpgradeID] = level }, 0 = none).

	Price of the next level = BaseCost × CostGrowth ^ (current level): a money sink with no
	practical end, each level costing 60% more than the last.

	Effects (read by the services through the helpers below):
	  DIG_SPEED  dig time × 0.96 per level (DiggingService; never below 1 s)
	  LUCK       fossil RARITY luck × (1 + 4% per level) (DiggingService.rollFossil only:
	             Colossal / Prismatic are not affected, see VariantConfig.MaxTopTierChance)
	  INCOME     cage income × (1 + 6% per level) (CageService)
	  STORAGE    + $1 500 cage income cap and + 15 min offline income per level
	  XP         all XP gained × (1 + 5% per level)
]]

local UpgradeConfig = {}

export type UpgradeInfo = {
	ID: string,
	Name: string,
	Icon: string,
	Order: number,
	MaxLevel: number,
	BaseCost: number,
	Description: string,
	Color: Color3,
}

UpgradeConfig.CostGrowth = 1.6

UpgradeConfig.Upgrades = {
	DIG_SPEED = {
		ID = "DIG_SPEED", Name = "Dig Accelerator", Icon = "⛏️", Order = 1,
		MaxLevel = 25, BaseCost = 300,
		Description = "Shorter wait between digs",
		Color = Color3.fromRGB(240, 170, 60),
	},
	LUCK = {
		ID = "LUCK", Name = "Fossil Radar", Icon = "📡", Order = 2,
		MaxLevel = 25, BaseCost = 500,
		Description = "Rarer fossils (Rare to Mythic)",
		Color = Color3.fromRGB(90, 220, 120),
	},
	INCOME = {
		ID = "INCOME", Name = "Park Hype", Icon = "🎟️", Order = 3,
		MaxLevel = 50, BaseCost = 750,
		Description = "More income from every caged dinosaur",
		Color = Color3.fromRGB(110, 235, 80),
	},
	STORAGE = {
		ID = "STORAGE", Name = "Collection Vault", Icon = "🏦", Order = 4,
		MaxLevel = 20, BaseCost = 400,
		Description = "Bigger cage income cap and longer offline income",
		Color = Color3.fromRGB(80, 170, 255),
	},
	XP = {
		ID = "XP", Name = "Explorer Training", Icon = "🎓", Order = 5,
		MaxLevel = 25, BaseCost = 400,
		Description = "More XP from everything",
		Color = Color3.fromRGB(190, 120, 255),
	},
} :: { [string]: UpgradeInfo }

-- Effect sizes
UpgradeConfig.DigCooldownFactor = 0.96   -- per level (multiplied)
UpgradeConfig.LuckPerLevel = 0.04        -- + fraction of rarity luck
UpgradeConfig.IncomePerLevel = 0.06      -- + fraction of cage income
UpgradeConfig.StoragePerLevel = 1500     -- + $ cage income cap
UpgradeConfig.OfflinePerLevel = 15 * 60  -- + seconds of offline income
UpgradeConfig.XPPerLevel = 0.05          -- + fraction of XP

--- Upgrades in display order.
function UpgradeConfig.list(): { UpgradeInfo }
	local list = {}
	for _, info in UpgradeConfig.Upgrades do
		table.insert(list, info)
	end
	table.sort(list, function(a, b) return a.Order < b.Order end)
	return list
end

--- The player's level of an upgrade (0 for none / old saves).
function UpgradeConfig.getLevel(data: any, id: string): number
	local levels = data and data.ParkUpgrades
	local level = if typeof(levels) == "table" then levels[id] else nil
	return if typeof(level) == "number" then level else 0
end

--- Price of the next level, or nil at max.
function UpgradeConfig.getCost(id: string, level: number): number?
	local info = UpgradeConfig.Upgrades[id]
	if not info or level >= info.MaxLevel then return nil end
	return math.floor(info.BaseCost * UpgradeConfig.CostGrowth ^ level)
end

-------------------------------------------------------------------------
-- EFFECTS (by level, and for a player's data)
-------------------------------------------------------------------------

function UpgradeConfig.digCooldownMultiplier(level: number): number
	return UpgradeConfig.DigCooldownFactor ^ level
end

function UpgradeConfig.luckMultiplier(level: number): number
	return 1 + UpgradeConfig.LuckPerLevel * level
end

function UpgradeConfig.incomeMultiplier(level: number): number
	return 1 + UpgradeConfig.IncomePerLevel * level
end

function UpgradeConfig.storageBonus(level: number): number
	return UpgradeConfig.StoragePerLevel * level
end

function UpgradeConfig.offlineBonus(level: number): number
	return UpgradeConfig.OfflinePerLevel * level
end

function UpgradeConfig.xpMultiplier(level: number): number
	return 1 + UpgradeConfig.XPPerLevel * level
end

--- × XP from the timed events running now (EventConfig XPMultiplier, e.g. Meteor Shower 2×).
--- Read from ReplicatedStorage's "ActiveEvents" attribute, set by EventService.
function UpgradeConfig.eventXPMultiplier(): number
	local raw = game:GetService("ReplicatedStorage"):GetAttribute("ActiveEvents")
	if typeof(raw) ~= "string" or raw == "" then return 1 end
	local ok, active = pcall(function()
		return game:GetService("HttpService"):JSONDecode(raw)
	end)
	if not ok or typeof(active) ~= "table" then return 1 end
	local EventConfig = require(script.Parent.EventConfig)
	local multiplier = 1
	for id in active do
		local info: any = EventConfig.Events[id]
		if info and info.XPMultiplier then
			multiplier *= info.XPMultiplier
		end
	end
	return multiplier
end

--- XP actually gained from `amount`: the XP upgrade, any XP event and finished NPC chains.
function UpgradeConfig.scaleXP(data: any, amount: number): number
	local QuestConfig = require(script.Parent.QuestConfig) -- here: QuestConfig uses this module too
	return math.floor(amount * UpgradeConfig.xpMultiplier(UpgradeConfig.getLevel(data, "XP")) * UpgradeConfig.eventXPMultiplier()
		* QuestConfig.chainMultiplier(data) + 0.5)
end

--- Short text of an upgrade's effect at `level` (for the console window).
function UpgradeConfig.describe(id: string, level: number): string
	if id == "DIG_SPEED" then
		return string.format("-%d%% dig time", math.floor((1 - UpgradeConfig.digCooldownMultiplier(level)) * 100 + 0.5))
	elseif id == "LUCK" then
		return string.format("+%d%% rarity luck", math.floor(UpgradeConfig.LuckPerLevel * level * 100 + 0.5))
	elseif id == "INCOME" then
		return string.format("+%d%% income", math.floor(UpgradeConfig.IncomePerLevel * level * 100 + 0.5))
	elseif id == "STORAGE" then
		return string.format("+$%d cap · +%d min offline", UpgradeConfig.storageBonus(level), UpgradeConfig.offlineBonus(level) // 60)
	elseif id == "XP" then
		return string.format("+%d%% XP", math.floor(UpgradeConfig.XPPerLevel * level * 100 + 0.5))
	end
	return ""
end

return UpgradeConfig
