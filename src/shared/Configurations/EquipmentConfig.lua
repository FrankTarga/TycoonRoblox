--!strict
--[[
	EquipmentConfig
	Tools and equipment definitions (shovels, brushes).
	Includes tier, speed multipliers, luck bonuses, and unlock requirements.
]]

local EquipmentConfig = {}

export type EquipmentInfo = {
	EquipmentID: string,
	Name: string,
	Type: string,            -- "Shovel" | "Brush"
	Tier: number,
	SpeedMultiplier: number, -- Multiplier on excavation/cleaning speed
	LuckBonus: number,       -- Additive luck bonus
	DigSeconds: number?,     -- Shovels: how long one dig is held (there is no wait after it)
	CleanPower: number?,     -- Brushes: crust HP removed per stroke on the cleaning bench
	BrushRadius: number?,    -- Brushes: reach of the bristles on the bench (also multiplies the stroke)
	BrushColor: Color3?,     -- Brushes: handle colour of the 3D model
	Cost: number,
	RequiredLevel: number,
	Icon: string,
	Description: string,
}

-- Digging pose: the generated R15 dig animation (one full cycle is ~9 s, so it plays
-- sped up) and the shovel models in ReplicatedStorage.Assets.Shovels.<EquipmentID>
-- (one MeshPart "Handle", attribute GripY = where the right hand holds the shaft).
EquipmentConfig.DigAnimationId = "rbxassetid://136213642967452"
EquipmentConfig.DigAnimationSpeed = 2.2

EquipmentConfig.Equipment = {
	---------- Shovels ----------
	BASIC_SHOVEL = {
		EquipmentID = "BASIC_SHOVEL",
		Name = "Basic Shovel",
		Type = "Shovel",
		Tier = 1,
		SpeedMultiplier = 1.0,
		LuckBonus = 0,
		DigSeconds = 3,
		Cost = 0,
		RequiredLevel = 1,
		Icon = "rbxassetid://0",
		Description = "A simple shovel for basic excavation.",
	},
	IRON_SHOVEL = {
		EquipmentID = "IRON_SHOVEL",
		Name = "Iron Shovel",
		Type = "Shovel",
		Tier = 2,
		SpeedMultiplier = 1.4,
		LuckBonus = 5,
		DigSeconds = 2.5,
		Cost = 1200,
		RequiredLevel = 2,
		Icon = "rbxassetid://0",
		Description = "A sturdy iron shovel that digs faster with higher luck.",
	},
	GOLDEN_SHOVEL = {
		EquipmentID = "GOLDEN_SHOVEL",
		Name = "Golden Shovel",
		Type = "Shovel",
		Tier = 3,
		SpeedMultiplier = 1.8,
		LuckBonus = 15,
		DigSeconds = 2,
		Cost = 6000,
		RequiredLevel = 5,
		Icon = "rbxassetid://0",
		Description = "A lavish golden shovel with exceptional speed and luck.",
	},
	OBSIDIAN_SHOVEL = {
		EquipmentID = "OBSIDIAN_SHOVEL",
		Name = "Obsidian Shovel",
		Type = "Shovel",
		Tier = 4,
		SpeedMultiplier = 2.3,
		LuckBonus = 30,
		DigSeconds = 1.5,
		Cost = 75000,
		RequiredLevel = 10,
		Icon = "rbxassetid://0",
		Description = "Forged from volcanic glass. The fastest digs and the best luck for rare fossils.",
	},

	---------- Brushes ----------
	BASIC_BRUSH = {
		EquipmentID = "BASIC_BRUSH",
		Name = "Basic Brush",
		Type = "Brush",
		Tier = 1,
		SpeedMultiplier = 1.0,
		LuckBonus = 0,
		CleanPower = 1.0,
		BrushRadius = 1.0,
		BrushColor = Color3.fromRGB(150, 98, 52),
		Cost = 0,
		RequiredLevel = 1,
		Icon = "rbxassetid://0",
		Description = "A simple brush for cleaning fossils.",
	},
	FINE_BRUSH = {
		EquipmentID = "FINE_BRUSH",
		Name = "Fine Brush",
		Type = "Brush",
		Tier = 2,
		SpeedMultiplier = 1.3,
		LuckBonus = 5,
		CleanPower = 2.2,
		BrushRadius = 1.3,
		BrushColor = Color3.fromRGB(40, 120, 220),
		Cost = 900,
		RequiredLevel = 2,
		Icon = "rbxassetid://0",
		Description = "A delicate fine brush that cleans faster and improves fossil quality.",
	},
	DIAMOND_BRUSH = {
		EquipmentID = "DIAMOND_BRUSH",
		Name = "Diamond Brush",
		Type = "Brush",
		Tier = 3,
		SpeedMultiplier = 1.7,
		LuckBonus = 15,
		CleanPower = 5.5,
		BrushRadius = 1.8,
		BrushColor = Color3.fromRGB(70, 220, 235),
		Cost = 4500,
		RequiredLevel = 5,
		Icon = "rbxassetid://0",
		Description = "A masterwork brush with diamond-coated bristles for pristine fossil restoration.",
	},
	AMBER_BRUSH = {
		EquipmentID = "AMBER_BRUSH",
		Name = "Amber Brush",
		Type = "Brush",
		Tier = 4,
		SpeedMultiplier = 2.2,
		LuckBonus = 30,
		CleanPower = 9.0,
		BrushRadius = 2.2,
		BrushColor = Color3.fromRGB(235, 140, 30),
		Cost = 60000,
		RequiredLevel = 10,
		Icon = "rbxassetid://0",
		Description = "Ancient amber with golden bristles. Cuts through even the hardest Mythic crust.",
	},
} :: { [string]: EquipmentInfo }

EquipmentConfig.MinDigSeconds = 1

--- How long one dig takes with this shovel. `factor` shortens it (Dig Accelerator
--- upgrade, a new player's first digs); an event's dig speed divides it.
function EquipmentConfig.getDigSeconds(shovelId: string, factor: number?, eventSpeed: number?): number
	local shovel = EquipmentConfig.Equipment[shovelId]
	local base = (shovel and shovel.DigSeconds) or EquipmentConfig.Equipment.BASIC_SHOVEL.DigSeconds :: number
	return math.max(EquipmentConfig.MinDigSeconds, base * (factor or 1) / (eventSpeed or 1))
end

--- Returns a single equipment definition by ID, or nil.
function EquipmentConfig.getEquipment(equipmentID: string): EquipmentInfo?
	return EquipmentConfig.Equipment[equipmentID]
end

--- Returns all equipment of a given type, sorted by tier (ascending).
function EquipmentConfig.getEquipmentByType(equipType: string): { EquipmentInfo }
	local result: { EquipmentInfo } = {}
	for _, equip in EquipmentConfig.Equipment do
		if equip.Type == equipType then
			table.insert(result, equip)
		end
	end
	table.sort(result, function(a, b)
		return a.Tier < b.Tier
	end)
	return result
end

--- Returns all equipment available at a given level, sorted by tier.
function EquipmentConfig.getAvailableEquipment(playerLevel: number): { EquipmentInfo }
	local result: { EquipmentInfo } = {}
	for _, equip in EquipmentConfig.Equipment do
		if equip.RequiredLevel <= playerLevel then
			table.insert(result, equip)
		end
	end
	table.sort(result, function(a, b)
		return a.Tier < b.Tier
	end)
	return result
end

return EquipmentConfig

