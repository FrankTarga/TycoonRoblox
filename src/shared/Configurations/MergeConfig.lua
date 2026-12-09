--!strict
--[[
	MergeConfig
	The Merge Station (Fusão / Evolução) in the central hub: 3 identical dinosaurs (same
	DinosaurID, SizeTier and SkinTier) become 1 dinosaur one tier higher on the chosen axis.

	  Mode "Size": Small → Medium → Large → Giant → Titanic → Colossal (skin kept)
	  Mode "Skin": Normal → Silver → Gold → Diamond → Prismatic (size kept)
	  Mode "Auto": Size, or Skin when the size is already Colossal.
	Colossal + Prismatic cannot be merged any further.

	Shared by MergeService (server, authoritative) and MergeController (client preview).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)

local MergeConfig = {}

MergeConfig.MachineKey = "MergeMachine" -- PlayerData.MachineStates[MachineKey]
MergeConfig.Tag = "MergeMachine"        -- CollectionService tag of the public station
MergeConfig.InputCount = 3
MergeConfig.Reach = 20                  -- studs from the station's pivot (server check)
MergeConfig.CloseDistance = 18          -- the window closes beyond this (client)

-- Seconds a merge takes, by the species' rarity
MergeConfig.ProcessingTime = {
	Common = 15,
	Uncommon = 25,
	Rare = 40,
	Epic = 60,
	Legendary = 60,
	Mythic = 60,
} :: { [string]: number }

-- Money sink: fee = this share of ONE input's sell price (ItemUtils.getDinosaurSellPrice),
-- so it grows with the rarity, size and skin. Set FeeEnabled = false to make merges free.
MergeConfig.FeeEnabled = true
MergeConfig.FeeShare = 0.25

MergeConfig.Modes = { "Size", "Skin" }

local function nextOf(list: { any }, name: string): string?
	for i, info in list do
		if info.Name == name then
			local nextInfo = list[i + 1]
			return if nextInfo then nextInfo.Name else nil
		end
	end
	return nil
end

--- Next size tier name, or nil at Colossal.
function MergeConfig.nextSize(sizeTier: string?): string?
	return nextOf(VariantConfig.SizeOrder, VariantConfig.getSize(sizeTier).Name)
end

--- Next skin tier name, or nil at Prismatic.
function MergeConfig.nextSkin(skinTier: string?): string?
	return nextOf(VariantConfig.SkinOrder, VariantConfig.getSkin(skinTier).Name)
end

--- True if nothing can be evolved any more (Colossal + Prismatic).
function MergeConfig.isMaxed(item: any): boolean
	return MergeConfig.nextSize(item.SizeTier) == nil and MergeConfig.nextSkin(item.SkinTier) == nil
end

--- The tiers a merge of 3 × `item` gives in `mode` ("Size" | "Skin" | "Auto").
--- Returns sizeTier, skinTier, the mode actually used; or nil and a reason.
function MergeConfig.getResultTiers(item: any, mode: string?): (string?, string?, string?)
	local size = VariantConfig.getSize(item.SizeTier).Name
	local skin = VariantConfig.getSkin(item.SkinTier).Name
	local nextSize = MergeConfig.nextSize(size)
	local nextSkin = MergeConfig.nextSkin(skin)
	if not nextSize and not nextSkin then
		return nil, "Already at the max tier (Colossal + Prismático)", nil
	end
	if mode == "Size" then
		if not nextSize then return nil, "Size is already Colossal: evolve the skin", nil end
		return nextSize, skin, "Size"
	elseif mode == "Skin" then
		if not nextSkin then return nil, "Skin is already Prismático: evolve the size", nil end
		return size, nextSkin, "Skin"
	end
	-- Auto: the size first, the skin once the size is maxed
	if nextSize then
		return nextSize, skin, "Size"
	end
	return size, nextSkin, "Skin"
end

--- Seconds a merge of this species takes.
function MergeConfig.getProcessingTime(dinosaurID: string): number
	local dino = DinosaurConfig.getDinosaur(dinosaurID)
	local rarity = if dino then dino.Rarity else "Common"
	return MergeConfig.ProcessingTime[rarity] or 30
end

--- Grouping key of identical dinosaurs: "TREX|Small|Normal".
function MergeConfig.groupKey(item: any): string
	return string.format("%s|%s|%s", tostring(item.DinosaurID),
		VariantConfig.getSize(item.SizeTier).Name, VariantConfig.getSkin(item.SkinTier).Name)
end

return MergeConfig
