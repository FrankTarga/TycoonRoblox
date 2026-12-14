--!strict
--[[
	CageConfig
	The plot's one dinosaur cage: its upgrade levels and their skins.

	Saved per player in PlayerData.CageLevel (1 … MaxLevel; old saves migrate to 1).
	Each upgrade raises the level by one (no skipping), charges the next level's Cost and
	changes the capacity and the skin together (CageService.upgradeCage).

	Capacity never removes dinosaurs: a cage holding more than its capacity (saves from
	the old "+1 slot" system) keeps them all, it only stops new ones going in
	("Cage limit reached") until the count is below the capacity again.

	Skins are applied to the cage model in the player's plot by CageSkins (server):
	recoloured floor / fence / pond, and props reused from ServerStorage.MapAssets.
]]

local CageConfig = {}

export type CageTier = {
	Level: number,
	Cost: number,      -- price of reaching this level (0 for level 1)
	Capacity: number,  -- dinosaurs the cage holds at this level
	Skin: string,      -- key in CageConfig.Skins
	Name: string,      -- shown in the Cage Manager and on the cage sign
}

export type SurfaceStyle = { Color: Color3, Material: Enum.Material, Transparency: number? }

export type CageSkin = {
	ID: string,
	DisplayName: string,
	Sign: string,
	-- nil = keep the colours the map builder gave the cage (Default skin)
	Floor: SurfaceStyle?,
	Dirt: SurfaceStyle?,
	Pond: SurfaceStyle?,
	Wood: SurfaceStyle?,   -- posts, rails, gate pillars and beam
	Metal: SurfaceStyle?,  -- bars, caps, gate doors, water trough
	Food: SurfaceStyle?,
	-- props cloned from ServerStorage.MapAssets.<Folder> into the cage corners; the
	-- builder's default plants are hidden while a skin with props is on
	Props: { Folder: string, Height: number, Recolor: SurfaceStyle? }?,
}

CageConfig.LimitMessage = "Cage limit reached"
CageConfig.MaxLevel = 6

CageConfig.Tiers = {
	{ Level = 1, Cost = 0,      Capacity = 6,  Skin = "DEFAULT", Name = "Dino Pen" },
	{ Level = 2, Cost = 40000,  Capacity = 9,  Skin = "DESERT",  Name = "Canyon Pen" },
	{ Level = 3, Cost = 200000, Capacity = 12, Skin = "TUNDRA",  Name = "Frozen Pen" },
	{ Level = 4, Cost = 600000, Capacity = 15, Skin = "VOLCANO", Name = "Volcano Pen" },
	-- World 2
	{ Level = 5, Cost = 4000000, Capacity = 18, Skin = "LAGOON", Name = "Lagoon Pen" },
	{ Level = 6, Cost = 12000000, Capacity = 21, Skin = "SKY",    Name = "Skyreach Pen" },
} :: { CageTier }

CageConfig.Skins = {
	DEFAULT = {
		ID = "DEFAULT", DisplayName = "Default", Sign = "DINO PEN",
	},
	-- Area 2 (Desert Canyon)
	DESERT = {
		ID = "DESERT", DisplayName = "Desert Canyon", Sign = "CANYON PEN",
		Floor = { Color = Color3.fromRGB(222, 190, 132), Material = Enum.Material.Sand },
		Dirt = { Color = Color3.fromRGB(196, 120, 72), Material = Enum.Material.Sandstone },
		Pond = { Color = Color3.fromRGB(70, 170, 200), Material = Enum.Material.Glass, Transparency = 0.2 },
		Wood = { Color = Color3.fromRGB(176, 104, 62), Material = Enum.Material.Sandstone },
		Metal = { Color = Color3.fromRGB(150, 96, 58), Material = Enum.Material.Metal },
		Food = { Color = Color3.fromRGB(196, 170, 90), Material = Enum.Material.Grass },
		Props = { Folder = "Cactus", Height = 7 },
	},
	TUNDRA = {
		ID = "TUNDRA", DisplayName = "Frozen Tundra", Sign = "FROZEN PEN",
		Floor = { Color = Color3.fromRGB(236, 244, 250), Material = Enum.Material.Snow },
		Dirt = { Color = Color3.fromRGB(180, 214, 238), Material = Enum.Material.Ice },
		Pond = { Color = Color3.fromRGB(150, 210, 240), Material = Enum.Material.Ice, Transparency = 0.1 },
		Wood = { Color = Color3.fromRGB(96, 110, 128), Material = Enum.Material.WoodPlanks },
		Metal = { Color = Color3.fromRGB(170, 200, 225), Material = Enum.Material.Metal },
		Food = { Color = Color3.fromRGB(110, 150, 110), Material = Enum.Material.Grass },
		Props = { Folder = "SnowPines", Height = 9 },
	},
	VOLCANO = {
		ID = "VOLCANO", DisplayName = "Volcanic Ridge", Sign = "VOLCANO PEN",
		Floor = { Color = Color3.fromRGB(58, 50, 50), Material = Enum.Material.Basalt },
		Dirt = { Color = Color3.fromRGB(110, 40, 30), Material = Enum.Material.CrackedLava },
		Pond = { Color = Color3.fromRGB(255, 110, 30), Material = Enum.Material.Neon, Transparency = 0 },
		Wood = { Color = Color3.fromRGB(40, 36, 38), Material = Enum.Material.Basalt },
		Metal = { Color = Color3.fromRGB(200, 70, 30), Material = Enum.Material.Metal },
		Food = { Color = Color3.fromRGB(120, 110, 60), Material = Enum.Material.Grass },
		Props = { Folder = "Rocks", Height = 4,
			Recolor = { Color = Color3.fromRGB(50, 44, 46), Material = Enum.Material.Basalt } },
	},
	-- World 2 (no props: they would need new MapAssets folders)
	LAGOON = {
		ID = "LAGOON", DisplayName = "Coral Lagoon", Sign = "LAGOON PEN",
		Floor = { Color = Color3.fromRGB(238, 222, 170), Material = Enum.Material.Sand },
		Dirt = { Color = Color3.fromRGB(120, 200, 190), Material = Enum.Material.Sand },
		Pond = { Color = Color3.fromRGB(40, 190, 210), Material = Enum.Material.Glass, Transparency = 0.2 },
		Wood = { Color = Color3.fromRGB(232, 130, 120), Material = Enum.Material.Marble },
		Metal = { Color = Color3.fromRGB(70, 170, 190), Material = Enum.Material.Metal },
		Food = { Color = Color3.fromRGB(80, 170, 120), Material = Enum.Material.Grass },
	},
	SKY = {
		ID = "SKY", DisplayName = "Skyreach Cliffs", Sign = "SKYREACH PEN",
		Floor = { Color = Color3.fromRGB(160, 170, 182), Material = Enum.Material.Slate },
		Dirt = { Color = Color3.fromRGB(190, 200, 212), Material = Enum.Material.Limestone },
		Pond = { Color = Color3.fromRGB(120, 190, 235), Material = Enum.Material.Glass, Transparency = 0.15 },
		Wood = { Color = Color3.fromRGB(226, 230, 238), Material = Enum.Material.Marble },
		Metal = { Color = Color3.fromRGB(110, 130, 160), Material = Enum.Material.Metal },
		Food = { Color = Color3.fromRGB(120, 160, 110), Material = Enum.Material.Grass },
	},
} :: { [string]: CageSkin }

--- A valid cage level from any saved value (old saves, bad types → 1).
function CageConfig.sanitizeLevel(raw: any): number
	if typeof(raw) ~= "number" or raw ~= raw then
		return 1
	end
	return math.clamp(math.floor(raw), 1, CageConfig.MaxLevel)
end

--- The player's cage level (1 for old saves).
function CageConfig.getLevel(data: any): number
	return CageConfig.sanitizeLevel(data and data.CageLevel)
end

function CageConfig.getTier(level: number): CageTier
	return CageConfig.Tiers[CageConfig.sanitizeLevel(level)]
end

function CageConfig.getCapacity(level: number): number
	return CageConfig.getTier(level).Capacity
end

function CageConfig.getSkin(level: number): CageSkin
	return CageConfig.Skins[CageConfig.getTier(level).Skin] or CageConfig.Skins.DEFAULT
end

--- The next tier after `level`, or nil at the max level.
function CageConfig.getNextTier(level: number): CageTier?
	if level >= CageConfig.MaxLevel then return nil end
	return CageConfig.Tiers[CageConfig.sanitizeLevel(level) + 1]
end

--- Price of the next upgrade from `level`, or nil at the max level.
function CageConfig.getUpgradeCost(level: number): number?
	local nextTier = CageConfig.getNextTier(level)
	return if nextTier then nextTier.Cost else nil
end

return CageConfig
