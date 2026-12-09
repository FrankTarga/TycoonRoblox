--!strict
--[[
	RewardConfig
	Rewards granted by RewardService: the daily reward (7-day streak cycle) and promo codes.

	A reward is { Money: number?, Fossil: { Count, MinSize?, Skin? }? }:
	  Money: dollars, scaled by level for daily rewards (× (1 + (Level − 1) × DailyMoneyPerLevel));
	  Fossil: dirty fossils from the zones the player has unlocked, with a rolled size
	  (at least MinSize) and skin (Skin forces it).
]]

local RewardConfig = {}

export type Reward = {
	Money: number?,
	Fossil: { Count: number, MinSize: string?, Skin: string? }?,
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
} :: { [string]: { Reward: Reward, Expires: number? } }

-- Welcome back: shown when the player was away at least this long (seconds)
RewardConfig.WelcomeBackAfter = 120

--- "$1,500 + 2 fósseis (Grande+, Ouro)" — for the UI.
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
			local names = { Small = "Pequeno", Medium = "Médio", Large = "Grande", Giant = "Gigante", Titanic = "Titânico", Colossal = "Colossal" }
			table.insert(extras, (names[fossil.MinSize] or fossil.MinSize) .. "+")
		end
		if fossil.Skin then
			local names = { Silver = "Prata", Gold = "Ouro", Diamond = "Diamante", Prismatic = "Prismático" }
			table.insert(extras, names[fossil.Skin] or fossil.Skin)
		end
		local what = if fossil.Count == 1 then "1 fóssil" else fossil.Count .. " fósseis"
		table.insert(parts, what .. (if #extras > 0 then " (" .. table.concat(extras, ", ") .. ")" else ""))
	end
	return table.concat(parts, " + ")
end

return RewardConfig
