--!strict
--[[
	ZoneConfig
	Excavation zone definitions.
	Each zone has its own fossil pool, rarity modifiers, and unlock requirements.
]]

local ZoneConfig = {}

export type ZoneInfo = {
	ZoneID: string,
	Name: string,
	RequiredLevel: number,
	UnlockCost: number,
	AvailableFossils: { string },         -- List of FossilIDs available in this zone
	RarityMultipliers: { [string]: number }, -- Rarity name → weight multiplier
	LuckMultiplier: number,
	ExcavationCooldown: number,           -- Seconds between digs
	XPMultiplier: number,                 -- × XP for digging, cleaning and extracting this zone's fossils
	FossilWeights: { [string]: number }?, -- FossilID → base roll weight (replaces the rarity weight); each zone favours its new dinosaur
	Description: string,
}

ZoneConfig.Zones = {
	BEGINNER_SITE = {
		ZoneID = "BEGINNER_SITE",
		Name = "Beginner Excavation Site",
		RequiredLevel = 1,
		UnlockCost = 0,
		AvailableFossils = { "TREX_TOOTH", "STEGOSAURUS_PLATE", "PARASAUROLOPHUS_CREST", "DILOPHOSAURUS_CREST", "PACHYCEPHALOSAURUS_DOME" },
		FossilWeights = { TREX_TOOTH = 32, STEGOSAURUS_PLATE = 27, PARASAUROLOPHUS_CREST = 24, DILOPHOSAURUS_CREST = 12, PACHYCEPHALOSAURUS_DOME = 5 },
		RarityMultipliers = {
			Common    = 1.0,
			Uncommon  = 1.0,
			Rare      = 1.0,
			Epic      = 1.0,
			Legendary = 1.0,
			Mythic    = 1.0,
		},
		LuckMultiplier = 1.0,
		ExcavationCooldown = 5,
		XPMultiplier = 1,
		Description = "A basic excavation site for beginners. Simple fossils await.",
	},
	DESERT_CANYON = {
		ZoneID = "DESERT_CANYON",
		Name = "Desert Canyon",
		-- Levels/prices spread out so players enjoy each area (≈45 min, 3.5 h and 6.5 h of
		-- play with the XP curve in EconomyConfig); each price ≈ 10 min of the income a
		-- player is expected to have at that level.
		RequiredLevel = 8,
		UnlockCost = 4000,
		AvailableFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "ANKYLOSAURUS_CLUB", "PROTOCERATOPS_FRILL", "OVIRAPTOR_BEAK", "CARNOTAURUS_HORN" },
		FossilWeights = { RAPTOR_CLAW = 33, PROTOCERATOPS_FRILL = 22, ANKYLOSAURUS_CLUB = 17, OVIRAPTOR_BEAK = 12, TREX_TOOTH = 10, CARNOTAURUS_HORN = 6 },
		RarityMultipliers = {
			Common    = 0.8,
			Uncommon  = 1.4,
			Rare      = 1.5,
			Epic      = 1.2,
			Legendary = 1.0,
			Mythic    = 1.0,
		},
		LuckMultiplier = 1.25,
		ExcavationCooldown = 4,
		XPMultiplier = 1.5,
		Description = "An arid desert canyon where wind reveals ancient fossil deposits.",
	},
	FROZEN_TUNDRA = {
		ZoneID = "FROZEN_TUNDRA",
		Name = "Frozen Tundra",
		RequiredLevel = 18,
		UnlockCost = 15000,
		AvailableFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "TRICERATOPS_HORN", "ANKYLOSAURUS_CLUB", "PTERANODON_CREST", "PACHYRHINOSAURUS_BOSS", "TROODON_SKULL", "NANUQSAURUS_FANG" },
		FossilWeights = { TRICERATOPS_HORN = 34, PACHYRHINOSAURUS_BOSS = 20, PTERANODON_CREST = 15, TROODON_SKULL = 11, ANKYLOSAURUS_CLUB = 7, RAPTOR_CLAW = 6, TREX_TOOTH = 3, NANUQSAURUS_FANG = 4 },
		RarityMultipliers = {
			Common    = 0.6,
			Uncommon  = 1.2,
			Rare      = 2.0,
			Epic      = 1.5,
			Legendary = 1.2,
			Mythic    = 1.0,
		},
		LuckMultiplier = 1.5,
		ExcavationCooldown = 3.5,
		XPMultiplier = 2,
		Description = "A subzero glacial valley containing pristine permafrost specimens.",
	},
	VOLCANIC_RIDGE = {
		ZoneID = "VOLCANIC_RIDGE",
		Name = "Volcanic Ridge",
		RequiredLevel = 25,
		UnlockCost = 35000,
		AvailableFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "TRICERATOPS_HORN", "SPINOSAURUS_SPINE", "PTERANODON_CREST", "BRACHIOSAURUS_VERTEBRA", "MOSASAURUS_JAW",
			"KENTROSAURUS_SPIKE", "ALLOSAURUS_SKULL", "THERIZINOSAURUS_CLAW", "GIGANOTOSAURUS_FEMUR" },
		FossilWeights = { KENTROSAURUS_SPIKE = 22, SPINOSAURUS_SPINE = 20, ALLOSAURUS_SKULL = 16, TRICERATOPS_HORN = 10, PTERANODON_CREST = 8,
			THERIZINOSAURUS_CLAW = 8, BRACHIOSAURUS_VERTEBRA = 5, RAPTOR_CLAW = 4, GIGANOTOSAURUS_FEMUR = 3, TREX_TOOTH = 2, MOSASAURUS_JAW = 2 },
		RarityMultipliers = {
			Common    = 0.4,
			Uncommon  = 1.0,
			Rare      = 2.2,
			Epic      = 2.5,
			Legendary = 1.8,
			Mythic    = 1.5,
		},
		LuckMultiplier = 2.0,
		ExcavationCooldown = 3,
		XPMultiplier = 3,
		Description = "Magmatic thermal ridges yielding the most ferocious apex predators.",
	},
} :: { [string]: ZoneInfo }

--- Returns a single zone definition by ID, or nil.
function ZoneConfig.getZone(zoneID: string): ZoneInfo?
	return ZoneConfig.Zones[zoneID]
end

--- Returns all zones the player can access at a given level.
function ZoneConfig.getAvailableZones(playerLevel: number): { ZoneInfo }
	local result: { ZoneInfo } = {}
	for _, zone in ZoneConfig.Zones do
		if zone.RequiredLevel <= playerLevel then
			table.insert(result, zone)
		end
	end
	return result
end

--- Returns a flat list of all ZoneIDs.
function ZoneConfig.getAllZoneIDs(): { string }
	local ids: { string } = {}
	for id in ZoneConfig.Zones do
		table.insert(ids, id)
	end
	return ids
end

return ZoneConfig

