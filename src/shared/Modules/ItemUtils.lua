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

local ItemUtils = {}

--- Generates a unique item identifier.
function ItemUtils.generateUID(): string
	return HttpService:GenerateGUID(false)
end

----------------------------------------------------------------------
-- Item creation
----------------------------------------------------------------------

--- Creates a new Fossil item from a FossilID.
function ItemUtils.createFossilItem(fossilID: string): Types.ItemData?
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
	}
end

--- Creates a DNA item from a cleaned fossil item.
function ItemUtils.createDNAItem(fossilItem: Types.ItemData): Types.ItemData?
	if fossilItem.ItemType ~= "Fossil" then
		warn("[ItemUtils] Cannot create DNA from non-fossil item")
		return nil
	end

	return {
		ItemUID    = ItemUtils.generateUID(),
		ItemType   = "DNA",
		ConfigID   = fossilItem.DinosaurID .. "_DNA",
		DinosaurID = fossilItem.DinosaurID,
		Rarity     = fossilItem.Rarity,
		Quality    = fossilItem.Quality,
		IsCleaned  = false,
		ObtainedAt = os.time(),
	}
end

--- Creates a Dinosaur item from a DNA item.
function ItemUtils.createDinosaurItem(dnaItem: Types.ItemData): Types.ItemData?
	if dnaItem.ItemType ~= "DNA" then
		warn("[ItemUtils] Cannot create dinosaur from non-DNA item")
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

--- Checks if a dinosaur item can be placed in a cage.
function ItemUtils.canPlaceInCage(item: Types.ItemData): boolean
	return item.ItemType == "Dinosaur"
end

----------------------------------------------------------------------
-- Display helpers
----------------------------------------------------------------------

--- Returns the human-readable display name for any item.
function ItemUtils.getDisplayName(item: Types.ItemData): string
	if item.ItemType == "Fossil" then
		local info = FossilConfig.getFossil(item.ConfigID)
		return if info then info.Name else "Unknown Fossil"

	elseif item.ItemType == "DNA" then
		local dinoInfo = DinosaurConfig.getDinosaur(item.DinosaurID)
		return if dinoInfo then (dinoInfo.Name .. " DNA") else "Unknown DNA"

	elseif item.ItemType == "Dinosaur" then
		local dinoInfo = DinosaurConfig.getDinosaur(item.ConfigID)
		return if dinoInfo then dinoInfo.Name else "Unknown Dinosaur"
	end

	return "Unknown Item"
end

--- Price the Tool Shop pays for a fossil (0 for anything else).
-- Fossil value × rarity multiplier × cleaning bonus (1 + Quality%) × FossilSellMultiplier.
function ItemUtils.getSellPrice(item: Types.ItemData): number
	if item.ItemType ~= "Fossil" then return 0 end
	local fossilInfo = FossilConfig.getFossil(item.ConfigID)
	local rarityInfo = RarityConfig.getRarity(item.Rarity)
	local base = if fossilInfo then fossilInfo.Value else 5
	local rarityMultiplier = if rarityInfo then rarityInfo.ValueMultiplier else 1
	local cleanBonus = if item.IsCleaned then 1 + math.clamp(item.Quality, 0, 100) / 100 else 1
	return math.max(1, math.floor(base * rarityMultiplier * cleanBonus * EconomyConfig.FossilSellMultiplier))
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
		MinAllowedTime = math.max(c.MinAllowedFloor, expected * c.MinTimeFactor),
		BrushRadius = radius,
		DirtResistance = resistance,
		RecommendedBrushTier = recommended,
		BrushTier = tier,
		TooHard = tier < recommended,
	}
end

--- Money per second a caged dinosaur makes (what CageService actually pays:
--- BaseIncome every EconomyConfig.IncomeTickInterval seconds). 0 for non-dinosaurs.
function ItemUtils.getDinosaurIncomePerSecond(item: Types.ItemData): number
	if item.ItemType ~= "Dinosaur" then return 0 end
	local dinoInfo = DinosaurConfig.getDinosaur(item.DinosaurID)
	if not dinoInfo then return 0 end
	return dinoInfo.BaseIncome / EconomyConfig.IncomeTickInterval
end

--- Price the Cage Manager pays for a dinosaur:
--- BaseIncome × rarity ValueMultiplier × EconomyConfig.DinosaurSellMultiplier.
function ItemUtils.getDinosaurSellPrice(item: Types.ItemData): number
	if item.ItemType ~= "Dinosaur" then return 0 end
	local dinoInfo = DinosaurConfig.getDinosaur(item.DinosaurID)
	local rarityInfo = RarityConfig.getRarity(item.Rarity)
	local base = if dinoInfo then dinoInfo.BaseIncome else 10
	local rarityMultiplier = if rarityInfo then rarityInfo.ValueMultiplier else 1
	return math.max(1, math.floor(base * rarityMultiplier * EconomyConfig.DinosaurSellMultiplier))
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

