--!strict
--[[
	ItemUtils
	Shared utility functions for creating and validating items.
	Used by both server services and client controllers.
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types         = require(ReplicatedStorage.Modules.Types)
local FossilConfig  = require(ReplicatedStorage.Configurations.FossilConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local MachineConfig = require(ReplicatedStorage.Configurations.MachineConfig)
local RarityConfig  = require(ReplicatedStorage.Configurations.RarityConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)

local ItemUtils = {}

--- Generates a unique item identifier.
function ItemUtils.generateUID(): string
	return HttpService:GenerateGUID(false)
end

----------------------------------------------------------------------
-- Item creation
----------------------------------------------------------------------

--- Size tier name of an item (Medium for items saved before variants existed).
function ItemUtils.getSizeTier(item: Types.ItemData): string
	return VariantConfig.getSize(item.SizeTier).Name
end

--- Skin tier name of an item (Normal for items saved before variants existed).
function ItemUtils.getSkinTier(item: Types.ItemData): string
	return VariantConfig.getSkin(item.SkinTier).Name
end

--- Fills in missing / unknown variants (Medium, Normal). Returns true if it changed the item.
function ItemUtils.migrateVariants(item: any): boolean
	if typeof(item) ~= "table" then return false end
	local changed = false
	if typeof(item.SizeTier) ~= "string" or not VariantConfig.Sizes[item.SizeTier] then
		item.SizeTier = VariantConfig.DefaultSize
		changed = true
	end
	if typeof(item.SkinTier) ~= "string" or not VariantConfig.Skins[item.SkinTier] then
		item.SkinTier = VariantConfig.DefaultSkin
		changed = true
	end
	if item.Favorite ~= nil and item.Favorite ~= true then
		item.Favorite = nil
		changed = true
	end
	-- a species' rarity can be retuned (roster rework): saved items follow their species
	-- (an egg keeps the HatchSeconds it was made with)
	local species = if typeof(item.DinosaurID) == "string" then DinosaurConfig.getDinosaur(item.DinosaurID) else nil
	if species and item.Rarity ~= species.Rarity then
		item.Rarity = species.Rarity
		changed = true
	end
	return changed
end

--- Creates a new Fossil item from a FossilID. `variants` = { SizeTier, SkinTier } rolled
--- by DiggingService; without it the fossil is Medium / Normal.
function ItemUtils.createFossilItem(fossilID: string, variants: { SizeTier: string?, SkinTier: string? }?): Types.ItemData?
	local fossilInfo = FossilConfig.getFossil(fossilID)
	if not fossilInfo then
		warn("[ItemUtils] Unknown FossilID:", fossilID)
		return nil
	end

	return {
		ItemUID    = ItemUtils.generateUID(),
		ItemType   = "Fossil",
		ConfigID   = fossilID,
		DinosaurID = fossilInfo.DinosaurID,
		Rarity     = fossilInfo.Rarity,
		Quality    = 0,
		IsCleaned  = false,
		ObtainedAt = os.time(),
		SizeTier   = VariantConfig.getSize(variants and variants.SizeTier).Name,
		SkinTier   = VariantConfig.getSkin(variants and variants.SkinTier).Name,
	}
end

--- Creates an Egg item from a cleaned fossil (the DNA Extractor's output). The egg keeps
--- the fossil's species, rarity, size and skin; its hatch time is fixed now (HatchConfig).
function ItemUtils.createEggItem(fossilItem: Types.ItemData): Types.ItemData?
	if fossilItem.ItemType ~= "Fossil" then
		warn("[ItemUtils] Cannot create an egg from a non-fossil item")
		return nil
	end
	local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
	local size = ItemUtils.getSizeTier(fossilItem)
	return {
		ItemUID    = ItemUtils.generateUID(),
		ItemType   = "Egg",
		ConfigID   = fossilItem.DinosaurID .. "_EGG",
		DinosaurID = fossilItem.DinosaurID,
		Rarity     = fossilItem.Rarity,
		Quality    = fossilItem.Quality,
		IsCleaned  = false,
		ObtainedAt = os.time(),
		SizeTier   = size,
		SkinTier   = ItemUtils.getSkinTier(fossilItem),
		ZoneID     = fossilItem.ZoneID,
		HatchSeconds = HatchConfig.getHatchSeconds(size, fossilItem.Rarity),
	}
end

--- Turns an old save's DNA item into an Egg (same UID, species and variants). Returns
--- true if it changed the item.
function ItemUtils.migrateDNAToEgg(item: any): boolean
	if typeof(item) ~= "table" or item.ItemType ~= "DNA" then return false end
	local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
	item.ItemType = "Egg"
	item.ConfigID = tostring(item.DinosaurID) .. "_EGG"
	item.HatchSeconds = HatchConfig.getHatchSeconds(ItemUtils.getSizeTier(item), item.Rarity)
	return true
end

--- XP bonus of the zone an item came from (ZoneConfig XPMultiplier; 1 when unknown).
function ItemUtils.getZoneXPMultiplier(item: Types.ItemData?): number
	local zoneId = item and item.ZoneID
	if not zoneId then return 1 end
	local zone = require(ReplicatedStorage.Configurations.ZoneConfig).getZone(zoneId) :: any
	return if zone and zone.XPMultiplier then zone.XPMultiplier else 1
end

--- Creates a Dinosaur item from a hatched Egg (or an old save's DNA item).
function ItemUtils.createDinosaurItem(dnaItem: Types.ItemData): Types.ItemData?
	if dnaItem.ItemType ~= "Egg" and dnaItem.ItemType ~= "DNA" then
		warn("[ItemUtils] Cannot create a dinosaur from a non-egg item")
		return nil
	end

	local dinoInfo = DinosaurConfig.getDinosaur(dnaItem.DinosaurID)
	if not dinoInfo then
		warn("[ItemUtils] Unknown DinosaurID:", dnaItem.DinosaurID)
		return nil
	end

	return {
		ItemUID    = ItemUtils.generateUID(),
		ItemType   = "Dinosaur",
		ConfigID   = dnaItem.DinosaurID,
		DinosaurID = dnaItem.DinosaurID,
		Rarity     = dnaItem.Rarity,
		Quality    = dnaItem.Quality,
		IsCleaned  = false,
		ObtainedAt = os.time(),
		SizeTier   = ItemUtils.getSizeTier(dnaItem),
		SkinTier   = ItemUtils.getSkinTier(dnaItem),
	}
end

----------------------------------------------------------------------
-- Compatibility checks
----------------------------------------------------------------------

--- Checks if an item is compatible with a given machine.
function ItemUtils.isCompatibleWithMachine(item: Types.ItemData, machineID: string): boolean
	local machineInfo = MachineConfig.getMachine(machineID)
	if not machineInfo then return false end

	-- Check item type matches what the machine accepts
	if item.ItemType ~= machineInfo.AcceptedItemType then
		return false
	end

	-- Check cleaning requirement
	if machineInfo.RequiresCleanedInput and not item.IsCleaned then
		return false
	end

	return true
end

--- Checks if an item can be placed in a cage: a dinosaur (takes a slot) or an egg
--- (hatches there, takes no slot).
function ItemUtils.canPlaceInCage(item: Types.ItemData): boolean
	return item.ItemType == "Dinosaur" or item.ItemType == "Egg"
end

--- A boss reward (egg or dinosaur): never traded, sold or merged.
function ItemUtils.isBoss(item: Types.ItemData): boolean
	return item.DinosaurID ~= nil and DinosaurConfig.isBoss(item.DinosaurID)
end

--- Eggs and boss rewards never leave their owner (no trade, no sale).
function ItemUtils.isTradeable(item: Types.ItemData): boolean
	return item.ItemType ~= "Egg" and not ItemUtils.isBoss(item)
end

--- The egg a player wins from a boss (Medium / Normal; no fossil behind it).
function ItemUtils.createBossEgg(dinosaurID: string): Types.ItemData?
	local info = DinosaurConfig.Bosses[dinosaurID]
	if not info then return nil end
	local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
	return {
		ItemUID    = ItemUtils.generateUID(),
		ItemType   = "Egg",
		ConfigID   = dinosaurID .. "_EGG",
		DinosaurID = dinosaurID,
		Rarity     = info.Rarity,
		Quality    = 100,
		IsCleaned  = false,
		ObtainedAt = os.time(),
		SizeTier   = VariantConfig.DefaultSize,
		SkinTier   = VariantConfig.DefaultSkin,
		HatchSeconds = HatchConfig.getHatchSeconds(VariantConfig.DefaultSize, info.Rarity),
	}
end

----------------------------------------------------------------------
-- Display helpers
----------------------------------------------------------------------

--- The species / fossil name alone (no size or skin).
function ItemUtils.getBaseName(item: Types.ItemData): string
	if item.ItemType == "Fossil" then
		local info = FossilConfig.getFossil(item.ConfigID)
		return if info then info.Name else "Unknown Fossil"

	elseif item.ItemType == "Egg" or item.ItemType == "DNA" then
		local dinoInfo = DinosaurConfig.getDinosaur(item.DinosaurID)
		return if dinoInfo then (dinoInfo.Name .. " Egg") else "Unknown Egg"

	elseif item.ItemType == "Dinosaur" then
		local dinoInfo = DinosaurConfig.getDinosaur(item.ConfigID)
		return if dinoInfo then dinoInfo.Name else "Unknown Dinosaur"
	end

	return "Unknown Item"
end

--- Size and skin words for a name: "Colossal Gold" (Medium and Normal are left out).
function ItemUtils.getVariantPrefix(item: Types.ItemData): string
	local words = {}
	local size = VariantConfig.getSize(item.SizeTier)
	local skin = VariantConfig.getSkin(item.SkinTier)
	if size.Name ~= VariantConfig.DefaultSize then
		table.insert(words, size.DisplayName)
	end
	if skin.Name ~= VariantConfig.DefaultSkin then
		table.insert(words, skin.DisplayName)
	end
	return table.concat(words, " ")
end

--- Returns the human-readable display name for any item, with its size and skin:
--- "Colossal Gold T-Rex Tooth", "Large Tyrannosaurus Rex". A fossil not cleaned yet
--- is marked "(Dirty)": "T-Rex Tooth (Dirty)" → "T-Rex Tooth" after the bench.
function ItemUtils.getDisplayName(item: Types.ItemData): string
	local prefix = ItemUtils.getVariantPrefix(item)
	local name = ItemUtils.getBaseName(item)
	if item.ItemType == "Fossil" and not item.IsCleaned then
		name ..= " (Dirty)"
	end
	return if prefix ~= "" then prefix .. " " .. name else name
end

--- "[Colossal] [Prismatic]" (the skin tag only when it is not Normal).
function ItemUtils.getVariantTags(item: Types.ItemData): string
	local size = VariantConfig.getSize(item.SizeTier)
	local skin = VariantConfig.getSkin(item.SkinTier)
	local tags = "[" .. size.DisplayName .. "]"
	if skin.Name ~= VariantConfig.DefaultSkin then
		tags ..= " [" .. skin.DisplayName .. "]"
	end
	return tags
end

--- A find worth announcing to the whole server: size Titanic/Colossal or skin
--- Prismatic (VariantConfig.Announce*).
function ItemUtils.isAnnounceWorthy(item: Types.ItemData): boolean
	return VariantConfig.getSize(item.SizeTier).Order >= VariantConfig.AnnounceMinSizeOrder
		or VariantConfig.getSkin(item.SkinTier).Order >= VariantConfig.AnnounceMinSkinOrder
end

--- How exciting a find is, 0 (plain) … ~10, for the reveal's suspense and effects.
function ItemUtils.getHypeLevel(item: Types.ItemData): number
	local rarity = RarityConfig.getRarity(item.Rarity)
	return (VariantConfig.getSize(item.SizeTier).Order - 1)
		+ (VariantConfig.getSkin(item.SkinTier).Order - 1) * 1.5
		+ (if rarity then rarity.Order - 1 else 0)
end

--- Size × skin multiplier ("×37.5"); 1.25 for an item without variants (Medium).
function ItemUtils.getVariantMultiplier(item: Types.ItemData): number
	return VariantConfig.getMultiplier(item)
end

--- 3D scale of the item's size tier (1 = Medium).
function ItemUtils.getVariantScale(item: Types.ItemData): number
	return VariantConfig.getSize(item.SizeTier).Scale
end

--- Price the Tool Shop pays for a fossil (0 for anything else).
-- Fossil value × rarity multiplier × cleaning bonus (1 + Quality%) × size × skin × FossilSellMultiplier.
function ItemUtils.getSellPrice(item: Types.ItemData): number
	if item.ItemType ~= "Fossil" then return 0 end
	local fossilInfo = FossilConfig.getFossil(item.ConfigID)
	local rarityInfo = RarityConfig.getRarity(item.Rarity)
	local base = if fossilInfo then fossilInfo.Value else 5
	local rarityMultiplier = if rarityInfo then rarityInfo.ValueMultiplier else 1
	local cleanBonus = if item.IsCleaned then 1 + math.clamp(item.Quality, 0, 100) / 100 else 1
	local variant = VariantConfig.getMultiplier(item)
	return math.max(1, math.floor(base * rarityMultiplier * cleanBonus * variant * EconomyConfig.FossilSellMultiplier))
end

--- The Fossil Buyer's ticked boxes: sets of rarity, size tier and skin tier names.
export type SellFilter = {
	Rarity: { [string]: boolean },
	Size: { [string]: boolean },
	Skin: { [string]: boolean },
}

--- True if "Sell selected" sells this item: an unstarred fossil that has one of the ticked
--- values in every group with a tick (a group without ticks accepts anything). With
--- nothing ticked at all, nothing matches.
function ItemUtils.matchesSellFilter(item: Types.ItemData, filter: SellFilter): boolean
	if item.ItemType ~= "Fossil" or item.Favorite then return false end
	if not (next(filter.Rarity) or next(filter.Size) or next(filter.Skin)) then return false end
	return (next(filter.Rarity) == nil or filter.Rarity[item.Rarity] == true)
		and (next(filter.Size) == nil or filter.Size[ItemUtils.getSizeTier(item)] == true)
		and (next(filter.Skin) == nil or filter.Skin[ItemUtils.getSkinTier(item)] == true)
end

----------------------------------------------------------------------
-- Fossil cleaning (bench minigame) — shared by CleaningService and CleaningController
----------------------------------------------------------------------

ItemUtils.Cleaning = {
	Chunks = 8,             -- DirtChunk_1 … DirtChunk_8 on every dirty fossil
	BaseTotalHP = 14,       -- all 8 crusts of a Common fossil: 14 strokes with a Basic Brush
	StrokesPerSecond = 2,   -- a steady scrubbing pace (used for ExpectedCleanTime)
	MinTimeFactor = 0.45,   -- the server accepts a finish after this share of ExpectedCleanTime
	MinAllowedFloor = 0.6,  -- … and never sooner than this many seconds
	-- … but never holds a finished bench longer than this: crusts wear by distance scrubbed,
	-- so a fast hand finishes hard rock long before ExpectedCleanTime and would sit waiting
	MaxAllowedTime = 1.5,
}

export type CleaningStats = {
	TotalDirtHP: number,         -- HP of all 8 crusts together
	ChunkHP: number,             -- HP of one crust
	StrokePower: number,         -- HP one full stroke removes (CleanPower × BrushRadius)
	Strokes: number,             -- full strokes needed to clean the fossil
	ExpectedCleanTime: number,   -- seconds of steady scrubbing
	MinAllowedTime: number,      -- seconds the server waits before accepting the finish
	BrushRadius: number,
	DirtResistance: number,
	RecommendedBrushTier: number,
	BrushTier: number,
	TooHard: boolean,            -- brush Tier below the rarity's RecommendedBrushTier
}

--- Pure: how hard a fossil is to clean with a brush.
--- Crust HP grows with the fossil's rarity (RarityConfig.DirtResistance); each stroke
--- removes CleanPower × BrushRadius HP (EquipmentConfig).
function ItemUtils.getCleaningStats(fossilItem: Types.ItemData, brushInfo: any?): CleaningStats
	local c = ItemUtils.Cleaning
	local rarity = RarityConfig.getRarity(fossilItem.Rarity) :: any
	local resistance = if rarity and rarity.DirtResistance then rarity.DirtResistance else 1
	local recommended = if rarity and rarity.RecommendedBrushTier then rarity.RecommendedBrushTier else 1
	local power = if brushInfo and brushInfo.CleanPower then brushInfo.CleanPower else 1
	local radius = if brushInfo and brushInfo.BrushRadius then brushInfo.BrushRadius else 1
	local tier = if brushInfo and brushInfo.Tier then brushInfo.Tier else 1

	local total = c.BaseTotalHP * resistance
	local strokePower = math.max(0.01, power * radius)
	local strokes = total / strokePower
	local expected = strokes / c.StrokesPerSecond
	return {
		TotalDirtHP = total,
		ChunkHP = total / c.Chunks,
		StrokePower = strokePower,
		Strokes = strokes,
		ExpectedCleanTime = expected,
		MinAllowedTime = math.clamp(expected * c.MinTimeFactor, c.MinAllowedFloor, c.MaxAllowedTime),
		BrushRadius = radius,
		DirtResistance = resistance,
		RecommendedBrushTier = recommended,
		BrushTier = tier,
		TooHard = tier < recommended,
	}
end

--- Base money a species makes per income tick, before size and skin:
--- BaseIncome × EconomyConfig.GlobalIncomeMultiplier (the species' BaseIncome already
--- reflects its rarity; RarityConfig.IncomeMultiplier is not applied).
function ItemUtils.getSpeciesIncomePerTick(dinosaurID: string): number
	local dinoInfo = DinosaurConfig.getDinosaur(dinosaurID)
	if not dinoInfo then return 0 end
	return dinoInfo.BaseIncome * EconomyConfig.GlobalIncomeMultiplier
end

--- Money a caged dinosaur makes every EconomyConfig.IncomeTickInterval seconds (what
--- CageService pays): BaseIncome × Global (2) × size × skin. 0 for non-dinosaurs.
function ItemUtils.getDinosaurIncomePerTick(item: Types.ItemData): number
	if item.ItemType ~= "Dinosaur" then return 0 end
	return ItemUtils.getSpeciesIncomePerTick(item.DinosaurID) * VariantConfig.getMultiplier(item)
end

--- Money per second the item's dinosaur makes in a cage, for a fossil, egg or dinosaur
--- (species × size × skin, the number the Cage Manager shows). 0 if it has no species.
function ItemUtils.getPotentialIncomePerSecond(item: Types.ItemData): number
	if not item.DinosaurID then return 0 end
	return ItemUtils.getSpeciesIncomePerTick(item.DinosaurID) * VariantConfig.getMultiplier(item)
		/ EconomyConfig.IncomeTickInterval
end

--- Money per second a caged dinosaur makes (getDinosaurIncomePerTick / tick interval).
function ItemUtils.getDinosaurIncomePerSecond(item: Types.ItemData): number
	return ItemUtils.getDinosaurIncomePerTick(item) / EconomyConfig.IncomeTickInterval
end

--- Price the Cage Manager pays for a dinosaur:
--- BaseIncome × rarity ValueMultiplier × size × skin × EconomyConfig.DinosaurSellMultiplier.
function ItemUtils.getDinosaurSellPrice(item: Types.ItemData): number
	if item.ItemType ~= "Dinosaur" then return 0 end
	local dinoInfo = DinosaurConfig.getDinosaur(item.DinosaurID)
	local rarityInfo = RarityConfig.getRarity(item.Rarity)
	local base = if dinoInfo then dinoInfo.BaseIncome else 10
	local rarityMultiplier = if rarityInfo then rarityInfo.ValueMultiplier else 1
	local variant = VariantConfig.getMultiplier(item)
	return math.max(1, math.floor(base * rarityMultiplier * variant * EconomyConfig.DinosaurSellMultiplier))
end

--- "$1,875" style money text.
function ItemUtils.formatMoney(amount: number): string
	local whole = math.floor(amount + 0.5)
	local text = tostring(whole)
	while true do
		local formatted, n = string.gsub(text, "^(-?%d+)(%d%d%d)", "%1,%2")
		text = formatted
		if n == 0 then break end
	end
	return "$" .. text
end

--- Money per second as text: "$1,875/s" (one decimal under $10).
function ItemUtils.formatIncomePerSecond(perSecond: number): string
	if perSecond < 10 then
		return string.format("$%.1f/s", perSecond)
	end
	return ItemUtils.formatMoney(perSecond) .. "/s"
end

--- Returns the rarity color for an item.
function ItemUtils.getRarityColor(item: Types.ItemData): Color3
	local rarityInfo = RarityConfig.getRarity(item.Rarity)
	return if rarityInfo then rarityInfo.Color else Color3.fromRGB(180, 180, 180)
end

----------------------------------------------------------------------
-- Inventory helpers
----------------------------------------------------------------------

--- Finds an item in an inventory list by its UID. Returns item and index.
function ItemUtils.findItemByUID(inventory: { Types.ItemData }, itemUID: string): (Types.ItemData?, number?)
	for i, item in inventory do
		if item.ItemUID == itemUID then
			return item, i
		end
	end
	return nil, nil
end

--- Filters inventory by item type.
function ItemUtils.filterByType(inventory: { Types.ItemData }, itemType: string): { Types.ItemData }
	local result: { Types.ItemData } = {}
	for _, item in inventory do
		if item.ItemType == itemType then
			table.insert(result, item)
		end
	end
	return result
end

return ItemUtils

