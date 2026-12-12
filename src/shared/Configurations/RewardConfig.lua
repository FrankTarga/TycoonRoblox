--!strict
--[[
	RewardConfig
	Rewards granted by RewardService: the daily reward (7-day streak cycle), promo codes
	and the Level Rewards (getLevelReward, paid by QuestService on each level up).

	A reward is { Money: number?, Fossil: { Count, MinSize?, Skin? }? }:
	  Money: dollars, scaled by level for daily rewards (× (1 + (Level − 1) × DailyMoneyPerLevel));
	  Fossil: dirty fossils from the zones the player has unlocked, with a rolled size
	  (at least MinSize) and skin (Skin forces it).
]]

local RewardConfig = {}

export type Reward = {
	Money: number?,
	Fossil: { Count: number, MinSize: string?, Skin: string? }?,
	Dinosaur: { DinosaurID: string, SizeTier: string, SkinTier: string }?, -- a finished dinosaur, straight to the backpack
}

-- Day 1 … 7 of the streak; after day 7 the cycle starts again (the streak keeps counting).
RewardConfig.Daily = {
	{ Money = 250 },
	{ Money = 500 },
	{ Fossil = { Count = 1, MinSize = "Large" } },
	{ Money = 1500 },
	{ Fossil = { Count = 2 } },
	{ Money = 4000 },
	{ Fossil = { Count = 1, MinSize = "Large", Skin = "Gold" } },
} :: { Reward }

RewardConfig.DailyMoneyPerLevel = 0.15
RewardConfig.DayLength = 86400 -- seconds; days start at 00:00 UTC

-- Promo codes (case-insensitive). Expires = os.time() after which it stops working (optional).
-- Add new ones here and announce them on social media / Discord.
RewardConfig.Codes = {
	DINO100 = { Reward = { Money = 100 } },
	FOSSIL = { Reward = { Fossil = { Count = 1, MinSize = "Large" } } },
	LANCAMENTO = { Reward = { Money = 1000, Fossil = { Count = 1, Skin = "Silver" } } },
	ANAMARCHETE = { Reward = { Dinosaur = { DinosaurID = "TREX", SizeTier = "Titanic", SkinTier = "Prismatic" } } },
} :: { [string]: { Reward: Reward, Expires: number? } }

-- Level Rewards: every level pays something, so there is always a next goal a few
-- minutes away (the HUD shows "Next: Lv N → …"). Money = Level × LevelMoneyPerLevel
-- (× 3 every 5 levels, × 5 every 10), plus fossils:
--   even level      → 1 fossil, Large+
--   every 5 levels  → 2 fossils, Large+, Gold
--   every 10 levels → 3 fossils, Giant+, Diamond
RewardConfig.LevelMoneyPerLevel = 50

--- The reward for reaching `level` (2 and up).
function RewardConfig.getLevelReward(level: number): Reward
	local money = level * RewardConfig.LevelMoneyPerLevel
	if level % 10 == 0 then
		return { Money = money * 5, Fossil = { Count = 3, MinSize = "Giant", Skin = "Diamond" } }
	elseif level % 5 == 0 then
		return { Money = money * 3, Fossil = { Count = 2, MinSize = "Large", Skin = "Gold" } }
	elseif level % 2 == 0 then
		return { Money = money, Fossil = { Count = 1, MinSize = "Large" } }
	end
	return { Money = money }
end

--- A level whose reward is a big one (shown with a chest on the HUD).
function RewardConfig.isBigLevelReward(level: number): boolean
	return level % 5 == 0
end

-- Welcome back: shown when the player was away at least this long (seconds)
RewardConfig.WelcomeBackAfter = 120

--- "$1,500 + 2 fossils (Large+, Gold)" — for the UI.
function RewardConfig.describe(reward: Reward, money: number?): string
	local parts = {}
	local amount = money or reward.Money
	if amount and amount > 0 then
		local text = tostring(math.floor(amount))
		while true do
			local formatted, n = string.gsub(text, "^(-?%d+)(%d%d%d)", "%1,%2")
			text = formatted
			if n == 0 then break end
		end
		table.insert(parts, "$" .. text)
	end
	local fossil = reward.Fossil
	if fossil then
		local extras = {}
		if fossil.MinSize then
			local names = { Small = "Small", Medium = "Medium", Large = "Large", Giant = "Giant", Titanic = "Titanic", Colossal = "Colossal" }
			table.insert(extras, (names[fossil.MinSize] or fossil.MinSize) .. "+")
		end
		if fossil.Skin then
			local names = { Silver = "Silver", Gold = "Gold", Diamond = "Diamond", Prismatic = "Prismatic" }
			table.insert(extras, names[fossil.Skin] or fossil.Skin)
		end
		local what = if fossil.Count == 1 then "1 fossil" else fossil.Count .. " fossils"
		table.insert(parts, what .. (if #extras > 0 then " (" .. table.concat(extras, ", ") .. ")" else ""))
	end
	local dino = reward.Dinosaur
	if dino then
		table.insert(parts, string.format("1 %s %s %s", dino.SizeTier, dino.SkinTier, dino.DinosaurID))
	end
	return table.concat(parts, " + ")
end

return RewardConfig
