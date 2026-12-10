--!strict
--[[
	QuestConfig
	The mission chain shown in the HUD. One mission at a time, in order; each pays its
	Reward when its goal is reached. Progress is read from PlayerData, so missions keep
	working after a rejoin and need no extra bookkeeping. The chain runs from the first
	dig to the Volcanic Ridge and a complete Index; new missions appended at the end
	reach players who had finished the old chain (QuestIndex just points past it).
]]

local QuestConfig = {}

export type Quest = {
	Title: string,
	Reward: number,
	XP: number, -- big on purpose: missions are the main XP boost early on (×UpgradeConfig.scaleXP)
	Target: number,
	Progress: (data: any) -> number,
}

local function stat(name: string): (data: any) -> number
	return function(data: any): number
		return if data.Statistics then (data.Statistics[name] or 0) else 0
	end
end

local function occupiedCages(data: any): number
	local count = 0
	for _, cage in data.CageAssignments or {} do
		if cage.DinosaurItem or cage.DinosaurID then
			count += 1
		end
	end
	return count
end

local function owns(equipmentId: string): (data: any) -> number
	return function(data: any): number
		local owned = data.Equipment and data.Equipment.OwnedEquipment or {}
		return if table.find(owned, equipmentId) then 1 else 0
	end
end

local function unlocked(zoneId: string): (data: any) -> number
	return function(data: any): number
		return if table.find(data.UnlockedZones or {}, zoneId) then 1 else 0
	end
end

local function level(data: any): number
	return data.Level or 1
end

--- The species a zone can drop (unique DinosaurIDs of its fossil pool).
local function zoneSpecies(zoneId: string): { string }
	local ZoneConfig = require(script.Parent.ZoneConfig)
	local FossilConfig = require(script.Parent.FossilConfig)
	local zone = ZoneConfig.getZone(zoneId)
	local list: { string } = {}
	for _, fossilId in (if zone then zone.AvailableFossils else {}) do
		local fossil = FossilConfig.Fossils[fossilId]
		if fossil and not table.find(list, fossil.DinosaurID) then
			table.insert(list, fossil.DinosaurID)
		end
	end
	return list
end

--- Species of `zoneId` already in the Index (discovered = placed in a cage once).
local function discoveredIn(zoneId: string): (data: any) -> number
	local species = zoneSpecies(zoneId)
	return function(data: any): number
		local n = 0
		for _, id in species do
			if data.DiscoveredDinosaurs and data.DiscoveredDinosaurs[id] then n += 1 end
		end
		return n
	end
end

local function totalDiscovered(data: any): number
	local n = 0
	for _ in data.DiscoveredDinosaurs or {} do n += 1 end
	return n
end

local function parkUpgradeLevels(data: any): number
	local n = 0
	for _, level in data.ParkUpgrades or {} do
		if typeof(level) == "number" then n += level end
	end
	return n
end

local function allSpeciesCount(): number
	local n = 0
	for _ in require(script.Parent.DinosaurConfig).Dinosaurs do n += 1 end
	return n
end

local function bestUpgrade(data: any): number
	local best = 0
	for _, level in data.MachineUpgrades or {} do
		best = math.max(best, level)
	end
	return best
end

QuestConfig.Quests = {
	-- The first eight pay half the XP they used to (they made levels 1–5 fly by).
	{ Title = "Dig up your first fossil", Reward = 50, XP = 50, Target = 1, Progress = stat("TotalFossilsExcavated") },
	{ Title = "Clean a fossil at your Cleaning Station", Reward = 50, XP = 50, Target = 1, Progress = stat("TotalFossilsCleaned") },
	{ Title = "Extract DNA from a fossil", Reward = 75, XP = 75, Target = 1, Progress = stat("TotalDNAExtracted") },
	{ Title = "Hatch a dinosaur in the Incubator", Reward = 100, XP = 100, Target = 1, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Put a dinosaur in your cage", Reward = 100, XP = 100, Target = 1, Progress = occupiedCages },
	{ Title = "Earn $200 (dinosaurs and sales)", Reward = 100, XP = 125, Target = 200, Progress = stat("TotalMoneyEarned") },
	{ Title = "Have 2 dinosaurs in your cage", Reward = 150, XP = 150, Target = 2, Progress = occupiedCages },
	{ Title = "Upgrade a machine (R at a machine)", Reward = 150, XP = 175, Target = 1, Progress = bestUpgrade },
	-- The rest of the chain keeps the player in the Beginner site until the Desert
	-- Canyon opens at level 8 (see ZoneConfig).
	{ Title = "Buy the Iron Shovel at the Tool Shop", Reward = 200, XP = 500, Target = 1, Progress = owns("IRON_SHOVEL") },
	{ Title = "Fill your cage (4 dinosaurs)", Reward = 250, XP = 600, Target = 4, Progress = occupiedCages },
	{ Title = "Hatch 10 dinosaurs", Reward = 300, XP = 800, Target = 10, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Reach level 5", Reward = 400, XP = 1000, Target = 5, Progress = level },
	-- (was "Buy a cage slot": the cage now grows by levels, CageConfig; the first costs $20,000)
	{ Title = "Fill your cage (6 dinosaurs)", Reward = 500, XP = 1200, Target = 6, Progress = occupiedCages },
	{ Title = "Reach level 8", Reward = 600, XP = 1500, Target = 8, Progress = level },
	{ Title = "Unlock the Desert Canyon", Reward = 800, XP = 2000, Target = 1, Progress = unlocked("DESERT_CANYON") },
	-- After the Desert: goals up to the Volcanic Ridge, so there is always a next step.
	{ Title = "Discover 3 Desert Canyon species (cage them)", Reward = 1000, XP = 3000, Target = 3, Progress = discoveredIn("DESERT_CANYON") },
	{ Title = "Buy the Golden Shovel at the Tool Shop", Reward = 1200, XP = 3000, Target = 1, Progress = owns("GOLDEN_SHOVEL") },
	{ Title = "Hatch 25 dinosaurs", Reward = 1500, XP = 3500, Target = 25, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Buy 5 Park Upgrade levels", Reward = 1500, XP = 3500, Target = 5, Progress = parkUpgradeLevels },
	{ Title = "Discover every Desert Canyon species", Reward = 2500, XP = 5000, Target = #zoneSpecies("DESERT_CANYON"), Progress = discoveredIn("DESERT_CANYON") },
	{ Title = "Reach level 14", Reward = 3000, XP = 5000, Target = 14, Progress = level },
	{ Title = "Earn $50,000 in total", Reward = 3000, XP = 5000, Target = 50000, Progress = stat("TotalMoneyEarned") },
	{ Title = "Reach level 18", Reward = 4000, XP = 6000, Target = 18, Progress = level },
	{ Title = "Unlock the Frozen Tundra", Reward = 5000, XP = 6000, Target = 1, Progress = unlocked("FROZEN_TUNDRA") },
	{ Title = "Discover 4 Frozen Tundra species (cage them)", Reward = 6000, XP = 7000, Target = 4, Progress = discoveredIn("FROZEN_TUNDRA") },
	{ Title = "Hatch 75 dinosaurs", Reward = 7000, XP = 7000, Target = 75, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Reach level 25", Reward = 8000, XP = 8000, Target = 25, Progress = level },
	{ Title = "Unlock the Volcanic Ridge", Reward = 10000, XP = 8000, Target = 1, Progress = unlocked("VOLCANIC_RIDGE") },
	{ Title = "Discover 4 Volcanic Ridge species (cage them)", Reward = 12000, XP = 10000, Target = 4, Progress = discoveredIn("VOLCANIC_RIDGE") },
	{ Title = "Complete the Dinosaur Index", Reward = 25000, XP = 15000, Target = allSpeciesCount(), Progress = totalDiscovered },
} :: { Quest }

function QuestConfig.getQuest(index: number): Quest?
	return QuestConfig.Quests[index]
end

return QuestConfig
