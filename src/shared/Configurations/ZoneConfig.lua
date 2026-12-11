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
		-- Roster: plant-eaters and lesser-known hunters first, the famous apex predators
		-- (T-Rex, Carnotaurus, Giganotosaurus…) only in the last area.
		AvailableFossils = { "IGUANODON_THUMB", "MAIASAURA_EGG", "PARASAUROLOPHUS_CREST", "PACHYCEPHALOSAURUS_DOME", "KENTROSAURUS_SPIKE",
			"STEGOSAURUS_PLATE", "DILOPHOSAURUS_CREST" },
		FossilWeights = { IGUANODON_THUMB = 26, MAIASAURA_EGG = 22, PARASAUROLOPHUS_CREST = 19, PACHYCEPHALOSAURUS_DOME = 13, KENTROSAURUS_SPIKE = 10,
			STEGOSAURUS_PLATE = 7, DILOPHOSAURUS_CREST = 3 },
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
		AvailableFossils = { "GALLIMIMUS_FOOT", "PROTOCERATOPS_FRILL", "OVIRAPTOR_BEAK", "OURANOSAURUS_SAIL", "ANKYLOSAURUS_CLUB",
			"THERIZINOSAURUS_CLAW", "RAPTOR_CLAW", "STEGOSAURUS_PLATE", "PACHYCEPHALOSAURUS_DOME" },
		-- earlier areas fade out: the Beginner Site only via Stegosaurus / Pachycephalosaurus (4%)
		FossilWeights = { GALLIMIMUS_FOOT = 26, PROTOCERATOPS_FRILL = 22, OVIRAPTOR_BEAK = 16, OURANOSAURUS_SAIL = 13, ANKYLOSAURUS_CLUB = 9,
			THERIZINOSAURUS_CLAW = 6, RAPTOR_CLAW = 4, STEGOSAURUS_PLATE = 2, PACHYCEPHALOSAURUS_DOME = 2 },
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
		AvailableFossils = { "EDMONTOSAURUS_TEETH", "PACHYRHINOSAURUS_BOSS", "TROODON_SKULL", "NANUQSAURUS_FANG", "CRYOLOPHOSAURUS_CREST",
			"TRICERATOPS_HORN", "BRACHIOSAURUS_VERTEBRA", "ANKYLOSAURUS_CLUB", "THERIZINOSAURUS_CLAW" },
		FossilWeights = { EDMONTOSAURUS_TEETH = 30, PACHYRHINOSAURUS_BOSS = 20, TROODON_SKULL = 17, NANUQSAURUS_FANG = 11, CRYOLOPHOSAURUS_CREST = 9,
			TRICERATOPS_HORN = 6, BRACHIOSAURUS_VERTEBRA = 2, ANKYLOSAURUS_CLUB = 3, THERIZINOSAURUS_CLAW = 2 },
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
		AvailableFossils = { "PTERANODON_CREST", "ALLOSAURUS_SKULL", "CARNOTAURUS_HORN", "SPINOSAURUS_SPINE", "MOSASAURUS_JAW",
			"GIGANOTOSAURUS_FEMUR", "TREX_TOOTH", "CRYOLOPHOSAURUS_CREST", "NANUQSAURUS_FANG" },
		FossilWeights = { PTERANODON_CREST = 32, ALLOSAURUS_SKULL = 24, SPINOSAURUS_SPINE = 13, CARNOTAURUS_HORN = 12, MOSASAURUS_JAW = 6,
			GIGANOTOSAURUS_FEMUR = 5, TREX_TOOTH = 2, CRYOLOPHOSAURUS_CREST = 3, NANUQSAURUS_FANG = 3 },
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

