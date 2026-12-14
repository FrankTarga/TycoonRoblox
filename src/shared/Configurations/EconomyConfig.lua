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
-- A cage slot holds at most IncomeCapSeconds of its dinosaur's income before it must be
-- collected, and never less than MaxAccumulatedIncome (+ the Collection Vault bonus). A
-- flat cap alone filled in seconds with World 2 dinosaurs.
EconomyConfig.MaxAccumulatedIncome = 10000
EconomyConfig.IncomeCapSeconds     = 20 * 60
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
-- The first OnboardingDigs digs have their dig time × OnboardingDigCooldownFactor and the
-- very first fossil is at least Large and Silver. The DNA Extractor's first run ever
-- takes × OnboardingMachineTimeFactor of its time.
EconomyConfig.OnboardingDigs = 5
EconomyConfig.OnboardingDigCooldownFactor = 0.5
EconomyConfig.OnboardingMachineTimeFactor = 0.25

---------- One-time finds ----------
-- The player's dig with this number (lifetime count, saved) finds this size and skin.
-- The count never goes back, so each one happens once.
EconomyConfig.GuaranteedDigs = {
	[35] = { SizeTier = "Titanic", SkinTier = "Prismatic" },
}

--- The guaranteed find of the next dig, or nil. `digsDone` = digs before this one.
function EconomyConfig.getGuaranteedDig(digsDone: number): { SizeTier: string, SkinTier: string }?
	return EconomyConfig.GuaranteedDigs[digsDone + 1]
end

---------- XP Rewards ----------
-- About double the first rebalance (it felt stuck). A dig also scales with the fossil's
-- rarity and size (getExcavationXP): a Common Small = 20, a Rare Giant = 54, a Mythic
-- Colossal = 300. With the zone XPMultiplier (ZoneConfig) it comes to about 20 digs per
-- level in every area, before upgrades (the last area gave a level every 5 digs).
EconomyConfig.XPPerExcavation     = 20 -- base, × XPRarityMultiplier × XPSizeMultiplier
EconomyConfig.XPPerCleaning       = 10
EconomyConfig.XPPerExtraction     = 30
EconomyConfig.XPPerHatch          = 40 -- opening a hatched egg (EggService)
EconomyConfig.XPPerDinosaurPlaced = 15 -- repeatable (swap dinosaurs in and out), so kept low
EconomyConfig.XPPerMerge          = 40 -- collecting a dinosaur from the Merge Station
-- Cage income collected also gives a little XP (CageService): 1 XP per IncomePerXP
-- dollars, but never faster than IncomeXPLevelSharePerMinute of the current level's XP.
-- Late cages earn $30k/s, so a flat rate alone gave levels for just collecting.
EconomyConfig.IncomePerXP = 100
EconomyConfig.IncomeXPLevelSharePerMinute = 0.03 -- ~12% of a level in 4 minutes
EconomyConfig.IncomeXPSavedMinutes = 5 -- unused allowance piles up to this long
EconomyConfig.IncomeXPStartMinutes = 1 -- allowance when joining
EconomyConfig.XPRarityMultiplier = {
	Common = 1, Uncommon = 1.3, Rare = 1.8, Epic = 2.5, Legendary = 3.5, Mythic = 5,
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
-- level 2 = 300, 3 ≈ 850, 5 = 2 400, 8 ≈ 5 560 (Desert), 10 = 8 100 (Obsidian/Amber
-- tools), 20 ≈ 24 850 (Frozen Tundra), 32 ≈ 51 780 (Volcanic Ridge). Aim: a level about every 3–5
-- minutes, each with a Level Reward (RewardConfig.getLevelReward). Was 150 × ^1.7 (level 5
-- ≈ 1 580: the first levels went by in a minute or two), 150 × ^1.8 and ^2 before that.
-- This one is steeper early and about the same from level 18 on.
-- syncLevel never lowers a level, so old saves only move up.
EconomyConfig.BaseXPToLevel    = 300
EconomyConfig.XPCurveExponent  = 1.5
EconomyConfig.MaxLevel         = 100
-- Level-up rewards: RewardConfig.getLevelReward (money + fossils, bigger every 5 / 10 levels)
---------- Costs ----------
EconomyConfig.PlotExpansionBaseCost   = 500
EconomyConfig.PlotExpansionScaling    = 2.0
EconomyConfig.CageBaseCost            = 200 -- legacy: plots now have one big cage
-- Each plot has a single cage; its slots are the CageAssignments keys "CAGE_1" … "CAGE_<n>".
-- Capacity, upgrade prices and skins: CageConfig (PlayerData.CageLevel).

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
	CORAL_LAGOON = 16000, SKYREACH_CLIFFS = 20000, ABYSSAL_TRENCH = 26000, LEVIATHANS_REACH = 34000,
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

--- XP income may give per minute at `level` (the last level uses the one before it).
function EconomyConfig.getIncomeXPPerMinute(level: number): number
	local l = math.clamp(level, 1, EconomyConfig.MaxLevel - 1)
	local span = EconomyConfig.getXPForLevel(l + 1) - EconomyConfig.getXPForLevel(l)
	return span * EconomyConfig.IncomeXPLevelSharePerMinute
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

--- One-time bonuses (species discovery, Index milestones, album rows, missions) often
--- arrive together: caging a new species can pay a discovery, a milestone, an album
--- row and two missions within seconds. They share one budget: everything paid within
--- BonusWindowSeconds of the first one adds up to at most BonusBudgetLevels × the XP
--- of the level the player was on when the burst started. So a burst is worth about
--- one level, never a 2 → 6 jump.
EconomyConfig.BonusWindowSeconds = 15
EconomyConfig.BonusBudgetLevels = 1

-- per PlayerData table (weak keys: nothing is saved, it ends with the session)
local bonusWindows: { [any]: { Ends: number, Left: number } } = setmetatable({}, { __mode = "k" }) :: any

--- Most XP a one-time bonus may give right now (see above); takes it from the budget.
--- `now` is only passed by the tests.
function EconomyConfig.capBonusXP(data: any, xp: number, now: number?): number
	local clock = now or os.clock()
	local window = bonusWindows[data]
	if not window or clock > window.Ends then
		local level = data.Level or 1
		local levelXP = EconomyConfig.getXPForLevel(level + 1) - EconomyConfig.getXPForLevel(level)
		window = { Ends = clock + EconomyConfig.BonusWindowSeconds, Left = math.floor(levelXP * EconomyConfig.BonusBudgetLevels) }
		bonusWindows[data] = window
	end
	local given = math.clamp(math.floor(xp), 0, window.Left)
	window.Left -= given
	return given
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

--- Returns the cost of expanding the plot to the next expansion level.
function EconomyConfig.getPlotExpansionCost(currentExpansionLevel: number): number
	return math.floor(
		EconomyConfig.PlotExpansionBaseCost * (EconomyConfig.PlotExpansionScaling ^ (currentExpansionLevel - 1))
	)
end

return EconomyConfig

