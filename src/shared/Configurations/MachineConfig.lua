--!strict
--[[
	MachineConfig
	Definitions for plot machines (DNA Extractor, Incubator).
	Controls accepted item types, processing times, and output behavior.
]]

local MachineConfig = {}

export type MachineInfo = {
	MachineID: string,
	Name: string,
	AcceptedItemType: string,     -- "Fossil" | "DNA"
	OutputItemType: string,       -- "DNA" | "Dinosaur"
	BaseProcessingTime: number,   -- Seconds
	RequiresCleanedInput: boolean,
	AutoCollectOutput: boolean,   -- false = player must manually collect
	Description: string,
}

MachineConfig.Machines = {
	DNA_EXTRACTOR = {
		MachineID = "DNA_EXTRACTOR",
		Name = "DNA Extractor",
		AcceptedItemType = "Fossil",
		OutputItemType = "DNA",
		BaseProcessingTime = 15,
		RequiresCleanedInput = true,  -- Fossil must be cleaned first
		AutoCollectOutput = false,    -- Player must manually collect DNA
		Description = "Extracts dinosaur DNA from cleaned fossils.",
	},
	INCUBATOR = {
		MachineID = "INCUBATOR",
		Name = "Dinosaur Incubator",
		AcceptedItemType = "DNA",
		OutputItemType = "Dinosaur",
		BaseProcessingTime = 30,
		RequiresCleanedInput = false,
		AutoCollectOutput = true,     -- Dinosaur goes to inventory automatically
		Description = "Incubates dinosaur DNA into a living dinosaur.",
	},
} :: { [string]: MachineInfo }

-- Machine state constants
MachineConfig.States = {
	Idle        = "Idle",
	Processing  = "Processing",
	OutputReady = "OutputReady",  -- Used by DNA Extractor (manual collection)
	Completed   = "Completed",   -- Used by Incubator (auto-collect)
}

-- Speed upgrades, bought with the round button on the console beside the machine (UnlockService). Level 0 = not upgraded.
-- TimeMultipliers[level + 1] scales the processing time; Costs[level + 1] is the price of the next level.
MachineConfig.Upgrades = {
	TimeMultipliers = { 1, 0.8, 0.6, 0.45 },
	Costs = { 150, 400, 900 },
}

--- Highest upgrade level a machine can reach.
function MachineConfig.getMaxUpgradeLevel(): number
	return #MachineConfig.Upgrades.TimeMultipliers - 1
end

--- Processing time after applying a machine's upgrade level.
function MachineConfig.getUpgradedTime(baseTime: number, upgradeLevel: number?): number
	local level = math.clamp(upgradeLevel or 0, 0, MachineConfig.getMaxUpgradeLevel())
	return math.max(1, math.floor(baseTime * MachineConfig.Upgrades.TimeMultipliers[level + 1] + 0.5))
end

--- Price of the next upgrade level, or nil at max level.
function MachineConfig.getUpgradeCost(currentLevel: number): number?
	return MachineConfig.Upgrades.Costs[currentLevel + 1]
end

--- Returns a single machine definition by ID, or nil.
function MachineConfig.getMachine(machineID: string): MachineInfo?
	return MachineConfig.Machines[machineID]
end

return MachineConfig

