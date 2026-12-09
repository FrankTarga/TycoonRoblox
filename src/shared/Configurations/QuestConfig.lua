--!strict
--[[
	QuestConfig
	The mission chain shown in the HUD. One mission at a time, in order; each pays its
	Reward when its goal is reached. Progress is read from PlayerData, so missions keep
	working after a rejoin and need no extra bookkeeping.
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

local function extraSlots(data: any): number
	return if data.PlotData then (data.PlotData.ExtraCageSlots or 0) else 0
end

local function bestUpgrade(data: any): number
	local best = 0
	for _, level in data.MachineUpgrades or {} do
		best = math.max(best, level)
	end
	return best
end

QuestConfig.Quests = {
	{ Title = "Dig up your first fossil", Reward = 50, XP = 100, Target = 1, Progress = stat("TotalFossilsExcavated") },
	{ Title = "Clean a fossil at your Cleaning Station", Reward = 50, XP = 100, Target = 1, Progress = stat("TotalFossilsCleaned") },
	{ Title = "Extract DNA from a fossil", Reward = 75, XP = 150, Target = 1, Progress = stat("TotalDNAExtracted") },
	{ Title = "Hatch a dinosaur in the Incubator", Reward = 100, XP = 200, Target = 1, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Put a dinosaur in your cage", Reward = 100, XP = 200, Target = 1, Progress = occupiedCages },
	{ Title = "Earn $200 (dinosaurs and sales)", Reward = 100, XP = 250, Target = 200, Progress = stat("TotalMoneyEarned") },
	{ Title = "Have 2 dinosaurs in your cage", Reward = 150, XP = 300, Target = 2, Progress = occupiedCages },
	{ Title = "Upgrade a machine (R at a machine)", Reward = 150, XP = 350, Target = 1, Progress = bestUpgrade },
	-- The rest of the chain keeps the player in the Beginner site until the Desert
	-- Canyon opens at level 8 (see ZoneConfig).
	{ Title = "Buy the Iron Shovel at the Tool Shop", Reward = 200, XP = 500, Target = 1, Progress = owns("IRON_SHOVEL") },
	{ Title = "Fill your cage (4 dinosaurs)", Reward = 250, XP = 600, Target = 4, Progress = occupiedCages },
	{ Title = "Hatch 10 dinosaurs", Reward = 300, XP = 800, Target = 10, Progress = stat("TotalDinosaursIncubated") },
	{ Title = "Reach level 5", Reward = 400, XP = 1000, Target = 5, Progress = level },
	{ Title = "Buy a cage slot (Cage Manager)", Reward = 500, XP = 1200, Target = 1, Progress = extraSlots },
	{ Title = "Reach level 8", Reward = 600, XP = 1500, Target = 8, Progress = level },
	{ Title = "Unlock the Desert Canyon", Reward = 800, XP = 2000, Target = 1, Progress = unlocked("DESERT_CANYON") },
} :: { Quest }

function QuestConfig.getQuest(index: number): Quest?
	return QuestConfig.Quests[index]
end

return QuestConfig
