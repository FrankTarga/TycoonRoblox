--!strict
--[[
	RarityConfig
	Centralized rarity level definitions.
	Used by excavation, fossil, and dinosaur systems.
]]

local RarityConfig = {}

export type RarityInfo = {
	Name: string,
	Order: number,
	Color: Color3,
	Weight: number,           -- Base drop weight (higher = more common)
	ValueMultiplier: number,  -- Multiplier applied to item sell value
	IncomeMultiplier: number, -- Multiplier applied to dinosaur income
	-- Fossil cleaning (ItemUtils.getCleaningStats)
	DirtResistance: number,       -- multiplies the HP of the 8 dirt crusts on the bench
	RecommendedBrushTier: number, -- below this brush Tier the bench shows the "too hard" warning
	DirtColor: Color3,            -- look of the crust on the bench and in the hand
	DirtMaterial: Enum.Material,
}

RarityConfig.Rarities = {
	Common = {
		Name = "Common",
		Order = 1,
		Color = Color3.fromRGB(180, 180, 180),
		Weight = 50,
		ValueMultiplier = 1.0,
		IncomeMultiplier = 1.0,
		DirtResistance = 1.0, -- soft brown soil
		RecommendedBrushTier = 1,
		DirtColor = Color3.fromRGB(112, 78, 48),
		DirtMaterial = Enum.Material.Ground,
	},
	Uncommon = {
		Name = "Uncommon",
		Order = 2,
		Color = Color3.fromRGB(30, 200, 30),
		Weight = 25,
		ValueMultiplier = 1.5,
		IncomeMultiplier = 1.5,
		DirtResistance = 1.8, -- packed ochre sediment
		RecommendedBrushTier = 1,
		DirtColor = Color3.fromRGB(176, 132, 64),
		DirtMaterial = Enum.Material.Sand,
	},
	Rare = {
		Name = "Rare",
		Order = 3,
		Color = Color3.fromRGB(30, 100, 255),
		Weight = 12,
		ValueMultiplier = 2.5,
		IncomeMultiplier = 2.5,
		DirtResistance = 3.2, -- hard orange sandstone
		RecommendedBrushTier = 2,
		DirtColor = Color3.fromRGB(205, 112, 52),
		DirtMaterial = Enum.Material.Sandstone,
	},
	Epic = {
		Name = "Epic",
		Order = 4,
		Color = Color3.fromRGB(160, 30, 255),
		Weight = 5,
		ValueMultiplier = 5.0,
		IncomeMultiplier = 5.0,
		DirtResistance = 5.5, -- dark grey limestone
		RecommendedBrushTier = 3,
		DirtColor = Color3.fromRGB(88, 90, 98),
		DirtMaterial = Enum.Material.Limestone,
	},
	Legendary = {
		Name = "Legendary",
		Order = 5,
		Color = Color3.fromRGB(255, 180, 0),
		Weight = 2,
		ValueMultiplier = 10.0,
		IncomeMultiplier = 10.0,
		DirtResistance = 9.0, -- obsidian / crystallised rock
		RecommendedBrushTier = 3,
		DirtColor = Color3.fromRGB(38, 30, 52),
		DirtMaterial = Enum.Material.Glass,
	},
	Mythic = {
		Name = "Mythic",
		Order = 6,
		Color = Color3.fromRGB(255, 50, 50),
		Weight = 0.5,
		ValueMultiplier = 25.0,
		IncomeMultiplier = 25.0,
		DirtResistance = 14.0, -- ultra-dense ancient amber
		RecommendedBrushTier = 3,
		DirtColor = Color3.fromRGB(255, 160, 40),
		DirtMaterial = Enum.Material.Glass,
	},
} :: { [string]: RarityInfo }

--- Returns rarities sorted by Order (ascending).
function RarityConfig.getSortedRarities(): { RarityInfo }
	local sorted: { RarityInfo } = {}
	for _, info in RarityConfig.Rarities do
		table.insert(sorted, info)
	end
	table.sort(sorted, function(a, b)
		return a.Order < b.Order
	end)
	return sorted
end

--- Returns the RarityInfo for a given rarity name, or nil.
function RarityConfig.getRarity(name: string): RarityInfo?
	return RarityConfig.Rarities[name]
end

return RarityConfig

