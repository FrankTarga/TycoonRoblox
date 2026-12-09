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
-- The time shrinks by the same factor each level, from BaseProcessingTime at level 0 down to
-- FastestTime at MaxLevel: DNA Extractor 15 → 12 → 10 → 8 → … → 2 s, Incubator 30 → 23 → 17 → … → 2 s.
-- Price of level n+1 = BaseCost × CostGrowth^n: $150, $263, $459 … $23 000 (≈ $53 000 in all).
MachineConfig.Upgrades = {
	MaxLevel = 10,
	FastestTime = 2,
	BaseCost = 150,
	CostGrowth = 1.75,
}

-- Dual DNA Extractor: once the DNA Extractor's speed is maxed (MaxLevel), the same console
-- sells a second fossil slot for this price; the machine is rebuilt with two tanks.
-- Owned = PlayerData.MachineUpgrades[DualExtractorKey] == 2. Slot 2's state is saved in
-- PlayerData.MachineStates[SecondSlotStateKey].
MachineConfig.DualExtractorCost = 35000
MachineConfig.DualExtractorKey = "DNA_EXTRACTOR_SLOTS"
MachineConfig.SecondSlotStateKey = "DNA_EXTRACTOR_2"

--- How many fossil slots a player's DNA Extractor has (1, or 2 once bought).
function MachineConfig.getExtractorSlots(data: any): number
	local upgrades = if typeof(data) == "table" then data.MachineUpgrades else nil
	return if typeof(upgrades) == "table" and upgrades[MachineConfig.DualExtractorKey] == 2 then 2 else 1
end

--- Highest upgrade level a machine can reach.
function MachineConfig.getMaxUpgradeLevel(): number
	return MachineConfig.Upgrades.MaxLevel
end

--- Processing time after applying a machine's upgrade level.
function MachineConfig.getUpgradedTime(baseTime: number, upgradeLevel: number?): number
	local u = MachineConfig.Upgrades
	local level = math.clamp(upgradeLevel or 0, 0, u.MaxLevel)
	if baseTime <= u.FastestTime then
		return math.max(1, baseTime)
	end
	local t = baseTime * (u.FastestTime / baseTime) ^ (level / u.MaxLevel)
	return math.max(u.FastestTime, math.floor(t + 0.5))
end

--- Price of the next upgrade level, or nil at max level.
function MachineConfig.getUpgradeCost(currentLevel: number): number?
	local u = MachineConfig.Upgrades
	if currentLevel >= u.MaxLevel then
		return nil
	end
	return math.floor(u.BaseCost * u.CostGrowth ^ currentLevel)
end

--- Returns a single machine definition by ID, or nil.
function MachineConfig.getMachine(machineID: string): MachineInfo?
	return MachineConfig.Machines[machineID]
end

return MachineConfig

