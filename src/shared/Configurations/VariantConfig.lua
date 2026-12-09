--!strict
--[[
	VariantConfig
	Item variants rolled on the server when a fossil is dug up (DiggingService) and
	carried unchanged Fossil → DNA → Dinosaur → cage (ItemData.SizeTier / SkinTier):

	  Size: changes the drop chance, the income/sell multiplier and the 3D scale.
	  Skin: a special finish on the 3D model and an income/sell multiplier.

	The two multiply each other:
	  income per tick = BaseIncome × EconomyConfig.GlobalIncomeMultiplier
	                    × Size.IncomeMultiplier × Skin.IncomeMultiplier
	Luck (the dig's luck multiplier, ≥ 1 with good zones/shovels) favours the rarer tiers
	the same way it favours rarer fossils.
	Items saved before this update have no variants: they read as Medium / Normal.
]]

local VariantConfig = {}

export type SizeInfo = {
	Name: string,             -- key, saved in ItemData.SizeTier
	DisplayName: string,      -- shown in the UI
	Order: number,            -- 1 = most common
	Weight: number,           -- base drop chance (all sizes add up to 100)
	IncomeMultiplier: number, -- income and sell price
	Scale: number,            -- 3D scale of the fossil / dinosaur
	CageScale: number,        -- scale of the dinosaur shown in the cage
	CageFit: number,          -- its max length, as a fraction of the cage's shorter side
	                          -- (> 1: it spills out of the fence; dinosaurs never collide,
	                          -- block clicks or prompts, so machines stay usable)
	Color: Color3,            -- tag colour in the UI
}

export type SkinInfo = {
	Name: string,
	DisplayName: string,
	Order: number,
	Weight: number,
	IncomeMultiplier: number,
	Color: Color3,            -- the finish's colour (and the UI tag)
	Material: Enum.Material?, -- nil = keep the model's own look
	Reflectance: number,
	Transparency: number,
	Blend: number,            -- how much of the original colour is replaced (0..1)
	Sparkles: boolean,        -- particles around the model
	Light: boolean,           -- a soft point light
	Animated: boolean,        -- colour cycles on the client (CollectionService tag "PrismaticSkin")
}

VariantConfig.DefaultSize = "Medium"
VariantConfig.DefaultSkin = "Normal"

-- Finds at or above these Orders are announced to the whole server (AnnounceService):
-- Titanic/Colossal, Diamond/Prismatic, Legendary/Mythic.
VariantConfig.AnnounceMinSizeOrder = 5
VariantConfig.AnnounceMinSkinOrder = 4
VariantConfig.AnnounceMinRarityOrder = 5

VariantConfig.Sizes = {
	Small    = { Name = "Small",    DisplayName = "Small",    Order = 1, Weight = 35, IncomeMultiplier = 1.0,  Scale = 0.85, CageScale = 0.85, CageFit = 0.35, Color = Color3.fromRGB(170, 170, 170) },
	-- Colossal went 5% → 1%: the 4 points went to Medium (+2) and Large (+2)
	Medium   = { Name = "Medium",   DisplayName = "Medium",   Order = 2, Weight = 27, IncomeMultiplier = 1.25, Scale = 1.0,  CageScale = 1.0,  CageFit = 0.4,  Color = Color3.fromRGB(200, 200, 200) },
	Large    = { Name = "Large",    DisplayName = "Large",    Order = 3, Weight = 18, IncomeMultiplier = 1.6,  Scale = 1.25, CageScale = 1.3,  CageFit = 0.5,  Color = Color3.fromRGB(90, 200, 90) },
	Giant    = { Name = "Giant",    DisplayName = "Giant",    Order = 4, Weight = 11, IncomeMultiplier = 2.2,  Scale = 1.55, CageScale = 1.7,  CageFit = 0.65, Color = Color3.fromRGB(70, 150, 255) },
	Titanic  = { Name = "Titanic",  DisplayName = "Titanic",  Order = 5, Weight = 8,  IncomeMultiplier = 3.2,  Scale = 1.9,  CageScale = 2.6,  CageFit = 1.0,  Color = Color3.fromRGB(180, 80, 255) },
	-- Colossal: so big it breaks out of the cage, on purpose
	Colossal = { Name = "Colossal", DisplayName = "Colossal", Order = 6, Weight = 1,  IncomeMultiplier = 5.0,  Scale = 2.35, CageScale = 4.5,  CageFit = 1.7,  Color = Color3.fromRGB(255, 70, 70) },
} :: { [string]: SizeInfo }

VariantConfig.Skins = {
	Normal = {
		Name = "Normal", DisplayName = "Normal", Order = 1, Weight = 52, IncomeMultiplier = 1.0,
		Color = Color3.fromRGB(220, 220, 220), Material = nil, Reflectance = 0, Transparency = 0, Blend = 0,
		Sparkles = false, Light = false, Animated = false,
	},
	Silver = {
		-- Prismatic went 5% → 1%: the 4 points went to Silver (+2) and Gold (+2)
		Name = "Silver", DisplayName = "Silver", Order = 2, Weight = 22, IncomeMultiplier = 1.5,
		Color = Color3.fromRGB(205, 212, 222), Material = Enum.Material.Foil, Reflectance = 0.25, Transparency = 0, Blend = 0.8,
		Sparkles = true, Light = false, Animated = false,
	},
	Gold = {
		Name = "Gold", DisplayName = "Gold", Order = 3, Weight = 16, IncomeMultiplier = 2.5,
		Color = Color3.fromRGB(255, 196, 46), Material = Enum.Material.Foil, Reflectance = 0.3, Transparency = 0, Blend = 0.85,
		Sparkles = true, Light = true, Animated = false,
	},
	Diamond = {
		Name = "Diamond", DisplayName = "Diamond", Order = 4, Weight = 9, IncomeMultiplier = 4.0,
		Color = Color3.fromRGB(110, 230, 255), Material = Enum.Material.Glass, Reflectance = 0.35, Transparency = 0.15, Blend = 0.9,
		Sparkles = true, Light = true, Animated = false,
	},
	Prismatic = {
		Name = "Prismatic", DisplayName = "Prismatic", Order = 5, Weight = 1, IncomeMultiplier = 7.5,
		Color = Color3.fromRGB(255, 120, 230), Material = Enum.Material.SmoothPlastic, Reflectance = 0.2, Transparency = 0, Blend = 1,
		Sparkles = true, Light = true, Animated = true,
	},
} :: { [string]: SkinInfo }

local function ordered<T>(map: { [string]: T }): { T }
	local list = {}
	for _, info in map do
		table.insert(list, info)
	end
	table.sort(list, function(a: any, b: any)
		return a.Order < b.Order
	end)
	return list
end

VariantConfig.SizeOrder = ordered(VariantConfig.Sizes)
VariantConfig.SkinOrder = ordered(VariantConfig.Skins)

--- Size info for a tier name; unknown / missing names read as Medium.
function VariantConfig.getSize(name: string?): SizeInfo
	return (name and VariantConfig.Sizes[name]) or VariantConfig.Sizes[VariantConfig.DefaultSize]
end

--- Skin info for a tier name; unknown / missing names read as Normal.
function VariantConfig.getSkin(name: string?): SkinInfo
	return (name and VariantConfig.Skins[name]) or VariantConfig.Skins[VariantConfig.DefaultSkin]
end

--- Drop weights after luck: every tier above the first gains (luck − 1) × Order × 0.25
--- of its weight (luck 1 = the base chances).
function VariantConfig.getWeights(list: { any }, luck: number): { [string]: number }
	local bonus = math.max(0, (luck or 1) - 1)
	local weights = {}
	for _, info in list do
		local factor = if info.Order > 1 then 1 + bonus * info.Order * 0.25 else 1
		weights[info.Name] = info.Weight * factor
	end
	return weights
end

--- The top tier (Colossal / Prismatic) never rolls above this, whatever the luck
--- (zone, shovel, events, upgrades). Luck still lifts it from its base 1% up to here.
--- Players get more of them by merging (3 × the tier below → 1).
VariantConfig.MaxTopTierChance = 0.025

--- Final roll weights: luck, then the event boost, then the top-tier cap.
function VariantConfig.getRollWeights(list: { any }, luck: number, boost: number?): { [string]: number }
	local weights = VariantConfig.getWeights(list, luck)
	-- boost (events): every tier above the first weighs boost× more
	if boost and boost ~= 1 then
		for _, info in list do
			if info.Order > 1 then
				weights[info.Name] *= boost
			end
		end
	end
	local top = list[#list].Name
	local rest = 0
	for name, w in weights do
		if name ~= top then
			rest += w
		end
	end
	local cap = VariantConfig.MaxTopTierChance
	-- top / (rest + top) ≤ cap  ⇔  top ≤ rest × cap / (1 − cap)
	weights[top] = math.min(weights[top], rest * cap / (1 - cap))
	return weights
end

local function roll(list: { any }, luck: number, rng: Random?, boost: number?): string
	local weights = VariantConfig.getRollWeights(list, luck, boost)
	local total = 0
	for _, w in weights do
		total += w
	end
	local pick = (rng or Random.new()):NextNumber(0, total)
	for _, info in list do
		pick -= weights[info.Name]
		if pick <= 0 then
			return info.Name
		end
	end
	return list[#list].Name
end

--- Server only: rolls a size tier name.
function VariantConfig.rollSize(luck: number, rng: Random?): string
	return roll(VariantConfig.SizeOrder, luck, rng)
end

--- Server only: rolls a skin tier name.
--- boost (events such as the Prismatic Weekend): non-Normal skins weigh boost× more.
function VariantConfig.rollSkin(luck: number, rng: Random?, boost: number?): string
	return roll(VariantConfig.SkinOrder, luck, rng, boost)
end

--- Size × skin multiplier of an item (1.25 for an item without variants).
function VariantConfig.getMultiplier(item: any): number
	return VariantConfig.getSize(item.SizeTier).IncomeMultiplier * VariantConfig.getSkin(item.SkinTier).IncomeMultiplier
end

return VariantConfig
