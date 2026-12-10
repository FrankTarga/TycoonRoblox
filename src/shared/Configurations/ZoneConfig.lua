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
		AvailableFossils = { "TREX_TOOTH", "STEGOSAURUS_PLATE", "PARASAUROLOPHUS_CREST", "DILOPHOSAURUS_CREST", "PACHYCEPHALOSAURUS_DOME", "IGUANODON_THUMB", "MAIASAURA_EGG" },
		FossilWeights = { TREX_TOOTH = 26, STEGOSAURUS_PLATE = 21, IGUANODON_THUMB = 18, PARASAUROLOPHUS_CREST = 15, DILOPHOSAURUS_CREST = 9, MAIASAURA_EGG = 7, PACHYCEPHALOSAURUS_DOME = 4 },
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
		UnlockCost = 7000,
		AvailableFossils = { "TREX_TOOTH", "RAPTOR_CLAW", "ANKYLOSAURUS_CLUB", "PROTOCERATOPS_FRILL", "OVIRAPTOR_BEAK", "CARNOTAURUS_HORN", "GALLIMIMUS_FOOT", "OURANOSAURUS_SAIL" },
		-- earlier areas fade out: the Beginner Site only via a rare T-Rex Tooth (3%)
		FossilWeights = { RAPTOR_CLAW = 27, PROTOCERATOPS_FRILL = 19, GALLIMIMUS_FOOT = 17, ANKYLOSAURUS_CLUB = 13, OVIRAPTOR_BEAK = 11,
			OURANOSAURUS_SAIL = 5, CARNOTAURUS_HORN = 5, TREX_TOOTH = 3 },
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
		RequiredLevel = 20,
		UnlockCost = 22000,
		-- no Beginner Site fossils; Desert Canyon ones are rare (5% together)
		AvailableFossils = { "RAPTOR_CLAW", "TRICERATOPS_HORN", "ANKYLOSAURUS_CLUB", "PTERANODON_CREST", "PACHYRHINOSAURUS_BOSS", "TROODON_SKULL", "NANUQSAURUS_FANG",
			"EDMONTOSAURUS_TEETH", "CRYOLOPHOSAURUS_CREST" },
		FossilWeights = { TRICERATOPS_HORN = 30, PACHYRHINOSAURUS_BOSS = 17, EDMONTOSAURUS_TEETH = 15, PTERANODON_CREST = 13, TROODON_SKULL = 10,
			CRYOLOPHOSAURUS_CREST = 5, NANUQSAURUS_FANG = 5, ANKYLOSAURUS_CLUB = 3, RAPTOR_CLAW = 2 },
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
		RequiredLevel = 32,
		UnlockCost = 42000,
		-- no Beginner Site or Desert Canyon fossils; Frozen Tundra ones are rare (6% together)
		AvailableFossils = { "TRICERATOPS_HORN", "SPINOSAURUS_SPINE", "PTERANODON_CREST", "BRACHIOSAURUS_VERTEBRA", "MOSASAURUS_JAW",
			"KENTROSAURUS_SPIKE", "ALLOSAURUS_SKULL", "THERIZINOSAURUS_CLAW", "GIGANOTOSAURUS_FEMUR" },
		FossilWeights = { KENTROSAURUS_SPIKE = 27, SPINOSAURUS_SPINE = 23, ALLOSAURUS_SKULL = 19, THERIZINOSAURUS_CLAW = 11, BRACHIOSAURUS_VERTEBRA = 7,
			GIGANOTOSAURUS_FEMUR = 4, MOSASAURUS_JAW = 3, TRICERATOPS_HORN = 3, PTERANODON_CREST = 3 },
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

