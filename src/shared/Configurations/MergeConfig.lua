--!strict
--[[
	MergeConfig
	The Merge Station in the central hub: 3 dinosaurs of the same species (any size and
	skin) become 1. The player chooses what to evolve (Size or Skin):

	  Evolved axis: a chance of one tier above the best of the 3, by how many of them
	    have that best tier (UpgradeChanceByBest); otherwise the tier of one of the 3,
	    at random.
	  Other axis: the tier of one of the 3, at random.

	So 3 identical dinosaurs always give the next tier, as before. The window shows every
	chance (getOdds), and the server rolls with the same table.
	Mode "Auto": Size, or Skin when the best size is already Colossal.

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
-- chance of going above the best tier, by how many of the 3 dinosaurs have it
MergeConfig.UpgradeChanceByBest = { [1] = 0.2, [2] = 0.5, [3] = 1 } :: { [number]: number }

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

export type Chance = { Tier: string, Chance: number }
export type Odds = { Mode: string, Size: { Chance }, Skin: { Chance } }

--- True if nothing can be evolved any more (Colossal + Prismatic).
function MergeConfig.isMaxed(item: any): boolean
	return MergeConfig.nextSize(item.SizeTier) == nil and MergeConfig.nextSkin(item.SkinTier) == nil
end

--- The best tier among `items` on one axis, and how many of them have it.
local function best(items: { any }, field: string, get: (string?) -> any): (string, number)
	local top, count = get(items[1][field]), 0
	for _, item in items do
		local info = get(item[field])
		if info.Order > top.Order then top = info end
	end
	for _, item in items do
		if get(item[field]).Order == top.Order then count += 1 end
	end
	return top.Name, count
end

--- The chances of one axis of 3 dinosaurs, lowest tier first. `evolve` adds the
--- chance of the tier above the best one.
local function axisOdds(items: { any }, field: string, get: (string?) -> any, order: { any }, evolve: boolean): { Chance }
	local upgrade, above = 0, nil
	if evolve then
		local top, count = best(items, field, get)
		above = nextOf(order, top)
		upgrade = if above then MergeConfig.UpgradeChanceByBest[count] or 0 else 0
	end
	local chances: { [string]: number } = {}
	for _, item in items do
		local name = get(item[field]).Name
		chances[name] = (chances[name] or 0) + (1 - upgrade) / #items
	end
	if above and upgrade > 0 then
		chances[above] = (chances[above] or 0) + upgrade
	end
	local list = {}
	for _, info in order do
		if (chances[info.Name] or 0) > 1e-9 then
			table.insert(list, { Tier = info.Name, Chance = chances[info.Name] })
		end
	end
	return list
end

--- Every possible result of merging `items` (3 of the same species) in `mode`
--- ("Size" | "Skin" | "Auto"), or nil and a reason.
function MergeConfig.getOdds(items: { any }, mode: string?): (Odds?, string?)
	local topSize = best(items, "SizeTier", VariantConfig.getSize)
	local topSkin = best(items, "SkinTier", VariantConfig.getSkin)
	local canSize = MergeConfig.nextSize(topSize) ~= nil
	local canSkin = MergeConfig.nextSkin(topSkin) ~= nil
	if not canSize and not canSkin then
		return nil, "Already at the max tier (Colossal + Prismatic)"
	end
	local used = mode
	if used ~= "Size" and used ~= "Skin" then
		used = if canSize then "Size" else "Skin"
	end
	if used == "Size" and not canSize then
		return nil, "Size is already Colossal: evolve the skin"
	elseif used == "Skin" and not canSkin then
		return nil, "Skin is already Prismatic: evolve the size"
	end
	return {
		Mode = used :: string,
		Size = axisOdds(items, "SizeTier", VariantConfig.getSize, VariantConfig.SizeOrder, used == "Size"),
		Skin = axisOdds(items, "SkinTier", VariantConfig.getSkin, VariantConfig.SkinOrder, used == "Skin"),
	}, nil
end

--- A tier of an odds list, for a roll in [0, 1).
function MergeConfig.pickTier(list: { Chance }, roll: number): string
	for _, entry in list do
		roll -= entry.Chance
		if roll < 0 then
			return entry.Tier
		end
	end
	return list[#list].Tier
end

--- Seconds a merge of this species takes.
function MergeConfig.getProcessingTime(dinosaurID: string): number
	local dino = DinosaurConfig.getDinosaur(dinosaurID)
	local rarity = if dino then dino.Rarity else "Common"
	return MergeConfig.ProcessingTime[rarity] or 30
end

--- Key of identical dinosaurs (one row of the window's list): "TREX|Small|Normal".
function MergeConfig.groupKey(item: any): string
	return string.format("%s|%s|%s", tostring(item.DinosaurID),
		VariantConfig.getSize(item.SizeTier).Name, VariantConfig.getSkin(item.SkinTier).Name)
end

return MergeConfig
