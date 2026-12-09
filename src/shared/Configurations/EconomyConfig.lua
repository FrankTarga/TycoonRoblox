--!strict
--[[
	EconomyConfig
	Central balance values for the economy system.
	Money, XP, leveling, costs, and multipliers.
]]

local EconomyConfig = {}

---------- Starting Values ----------
EconomyConfig.StartingMoney = 100
EconomyConfig.StartingLevel = 1
EconomyConfig.StartingXP    = 0

---------- Passive Income ----------
EconomyConfig.IncomeTickInterval   = 15    -- Income values are "per 15 s" (a Medium T-Rex: $25 every 15 s)
-- …but they are paid in steps this long, at the same rate (the T-Rex above: ~$1.67 each
-- second), so the money board climbs every second. Earnings per minute are unchanged.
EconomyConfig.IncomeStepSeconds    = 1
EconomyConfig.MaxAccumulatedIncome = 10000 -- Max income a cage can accumulate before collection
-- Every dinosaur's income is multiplied by this (was 2; back to 1 to slow progression). Income per tick =
-- BaseIncome × this × size × skin (ItemUtils.getDinosaurIncomePerTick).
-- Sell prices and the Index discovery reward still use the plain BaseIncome.
EconomyConfig.GlobalIncomeMultiplier = 1

---------- Friends ----------
-- Each Roblox friend in the same server: +10% on collected cage income, up to 5 (+50%).
EconomyConfig.FriendBonusPerFriend = 0.10
EconomyConfig.MaxFriendBonus       = 5

---------- Offline ----------
-- Cages keep earning while the player is away, for at most this long (seconds).
EconomyConfig.OfflineIncomeMaxSeconds = 2 * 3600

---------- First minutes (new players) ----------
-- The first OnboardingDigs digs have their cooldown × OnboardingDigCooldownFactor and the
-- very first fossil is at least Large and Silver. A machine's first run ever (DNA
-- extractor, incubator) takes × OnboardingMachineTimeFactor of its time.
EconomyConfig.OnboardingDigs = 5
EconomyConfig.OnboardingDigCooldownFactor = 0.5
EconomyConfig.OnboardingMachineTimeFactor = 0.25

---------- XP Rewards ----------
-- About double the first rebalance (it felt stuck). A dig also scales with the fossil's
-- rarity and size (getExcavationXP): a Common Small = 20, a Rare Giant = 75, a Mythic
-- Colossal = 600.
EconomyConfig.XPPerExcavation     = 20 -- base, × XPRarityMultiplier × XPSizeMultiplier
EconomyConfig.XPPerCleaning       = 10
EconomyConfig.XPPerExtraction     = 30
EconomyConfig.XPPerIncubation     = 40
EconomyConfig.XPPerDinosaurPlaced = 15 -- repeatable (swap dinosaurs in and out), so kept low
EconomyConfig.XPPerMerge          = 40 -- collecting a dinosaur from the Merge Station
EconomyConfig.IncomePerXP         = 100 -- cage income collected: 1 XP per $100 (CageService)

EconomyConfig.XPRarityMultiplier = {
	Common = 1, Uncommon = 1.5, Rare = 2.5, Epic = 4, Legendary = 6, Mythic = 10,
} :: { [string]: number }
EconomyConfig.XPSizeMultiplier = {
	Small = 1, Medium = 1.1, Large = 1.25, Giant = 1.5, Titanic = 2, Colossal = 3,
} :: { [string]: number }

--- XP for digging up `fossil` (base × its rarity × its size multiplier).
function EconomyConfig.getExcavationXP(fossil: any): number
	local rarity = EconomyConfig.XPRarityMultiplier[fossil and fossil.Rarity or ""] or 1
	local size = EconomyConfig.XPSizeMultiplier[fossil and fossil.SizeTier or ""] or 1
	return math.floor(EconomyConfig.XPPerExcavation * rarity * size + 0.5)
end

---------- Leveling ----------
-- Total XP to reach a level = BaseXPToLevel × (Level−1)^XPCurveExponent:
-- level 2 = 150, 5 ≈ 1 820, 8 ≈ 4 980 (Desert), 18 ≈ 24 590 (Tundra), 25 ≈ 45 780 (Volcanic).
-- Softened from exponent 2 (8 = 7 350, 18 = 43 350, 25 = 86 400): players stayed too long
-- in each area. syncLevel never lowers a level, so old saves only move up.
EconomyConfig.BaseXPToLevel    = 150
EconomyConfig.XPCurveExponent  = 1.8
EconomyConfig.MaxLevel         = 100
EconomyConfig.LevelUpRewardPerLevel = 50 -- Reaching level N pays N × this ($100 at level 2)

---------- Costs ----------
EconomyConfig.PlotExpansionBaseCost   = 500
EconomyConfig.PlotExpansionScaling    = 2.0
EconomyConfig.CageBaseCost            = 200 -- legacy: plots now have one big cage
-- Each plot has a single cage that holds this many dinosaurs at once.
-- Its slots are the CageAssignments keys "CAGE_1" … "CAGE_<n>".
-- Starts small: growing the cage is a mid-term goal (was 10 slots free).
EconomyConfig.DinosaursPerCage        = 4
-- Cage Manager: extra slots bought for the same cage ("+1 JAULA").
-- Capacity = DinosaursPerCage + PlotData.ExtraCageSlots (at most MaxExtraCageSlots), max 20.
-- Price of the next slot = CageSlotBaseCost × CageSlotCostGrowth ^ (slots already bought):
-- $1 000, $1 300, $1 690 … the 16th ≈ $51 000.
EconomyConfig.MaxExtraCageSlots  = 16
EconomyConfig.CageSlotBaseCost   = 1000
EconomyConfig.CageSlotCostGrowth = 1.3

---------- Dinosaur selling (Cage Manager) ----------
-- Sell price = BaseIncome × rarity ValueMultiplier × this ($200 for a common T-Rex).
EconomyConfig.DinosaurSellMultiplier = 20

---------- Dinosaur Index ----------
-- One-time reward the first time a species is placed in a cage:
-- BaseIncome × this ($100 T-Rex, $180 Velociraptor, $300 Triceratops, $550 Spinosaurus).
EconomyConfig.DiscoveryRewardMultiplier = 10
-- ...and XP paid with it, by the species' rarity (×UpgradeConfig.scaleXP). A big
-- one-time boost so new species pull the player through the early levels.
EconomyConfig.DiscoveryXPByRarity = {
	Common = 1000, Uncommon = 1500, Rare = 2500, Epic = 4000, Legendary = 6000, Mythic = 10000,
} :: { [string]: number }
-- Index milestones (CageService.registerDiscovery), both × the XP upgrade:
--   every IndexMilestoneEvery species discovered → IndexMilestoneXP
--   every species a zone can drop discovered     → IndexZoneCompleteXP[ZoneID]
EconomyConfig.IndexMilestoneEvery = 5
EconomyConfig.IndexMilestoneXP = 2000
EconomyConfig.IndexZoneCompleteXP = {
	BEGINNER_SITE = 3000, DESERT_CANYON = 5000, FROZEN_TUNDRA = 8000, VOLCANIC_RIDGE = 12000,
} :: { [string]: number }

---------- Sell ----------
-- Sell price = fossil Value × rarity ValueMultiplier × (1 + Quality% if cleaned) × this.
-- A dirty common T-Rex Tooth sells for $10, a cleaned one (85%) for $18.
EconomyConfig.FossilSellMultiplier = 2

--- Returns the total XP required to reach the given level.
function EconomyConfig.getXPForLevel(level: number): number
	if level <= 1 then return 0 end
	return math.floor(
		EconomyConfig.BaseXPToLevel * ((level - 1) ^ EconomyConfig.XPCurveExponent)
	)
end

--- The level a total of `xp` reaches (1 … MaxLevel). The single source of truth for
--- the level: servers level players up to it and the HUD shows it.
function EconomyConfig.getLevelForXP(xp: number): number
	local level = 1
	while level < EconomyConfig.MaxLevel and xp >= EconomyConfig.getXPForLevel(level + 1) do
		level += 1
	end
	return level
end

--- Brings `data.Level` up to what its XP reaches (never lowers it: players who levelled
--- on the older, faster curve keep their level). Returns true if it went up.
function EconomyConfig.syncLevel(data: any): boolean
	local level = EconomyConfig.getLevelForXP(data.XP or 0)
	if level > (data.Level or 1) then
		data.Level = level
		return true
	end
	return false
end

--- Price of the next extra cage slot, given how many were already bought.
function EconomyConfig.getCageSlotCost(extraSlotsOwned: number): number
	return math.floor(EconomyConfig.CageSlotBaseCost * (EconomyConfig.CageSlotCostGrowth ^ extraSlotsOwned))
end

--- Returns the cost of expanding the plot to the next expansion level.
function EconomyConfig.getPlotExpansionCost(currentExpansionLevel: number): number
	return math.floor(
		EconomyConfig.PlotExpansionBaseCost * (EconomyConfig.PlotExpansionScaling ^ (currentExpansionLevel - 1))
	)
end

return EconomyConfig

