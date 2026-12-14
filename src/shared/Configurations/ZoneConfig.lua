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
	World: number?,                       -- 1 (default) or 2, see ZoneConfig.Worlds
	RequiresZones: { string }?,           -- zones the player must have unlocked first (besides level and money)
}

export type WorldInfo = {
	Name: string,
	Hub: Vector3,   -- centre of the world's ground: the teleport menu drops players a few studs from a zone's centre towards it
	Camp: Vector3?, -- where the unlock consoles face (nil: the Beginner Excavation Site)
}

-- World 1 sits around the origin; World 2 (seas and skies) is an island 700 studs east,
-- laid out like World 1 (see MapBuild.Kit.Zones).
ZoneConfig.Worlds = {
	[1] = { Name = "World 1", Hub = Vector3.new(0, 0, 0) },
	[2] = { Name = "World 2 · Seas & Skies", Hub = Vector3.new(700, 0, 10), Camp = Vector3.new(700, 0, 10) },
} :: { [number]: WorldInfo }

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
		-- play with the XP curve in EconomyConfig).
		-- Unlock prices: about 5-10 min (World 1) or 15-40 min (World 2) of what a good cage
		-- of the area before earns (~$90, $250, $700, $2k, $4k, $8k, $15k per second).
		RequiredLevel = 8,
		UnlockCost = 15000,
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
		UnlockCost = 75000,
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
		UnlockCost = 250000,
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
	-- ================= WORLD 2 — seas and skies (reached by the portal on the Volcanic Ridge) =================
	-- Same shape as World 1: each area drops its own species plus at most 6% from the one before it;
	-- the first area asks for the whole of World 1. Levels and prices are a first guess, to tune by playing.
	CORAL_LAGOON = {
		ZoneID = "CORAL_LAGOON",
		Name = "Coral Lagoon",
		World = 2,
		RequiredLevel = 40,
		UnlockCost = 1500000,
		RequiresZones = { "BEGINNER_SITE", "DESERT_CANYON", "FROZEN_TUNDRA", "VOLCANIC_RIDGE" },
		AvailableFossils = { "NOTHOSAURUS_JAW", "PLACODUS_TOOTH_PLATE", "PTERODACTYLUS_WING_FINGER", "ICHTHYOSAURUS_PADDLE",
			"RHAMPHORHYNCHUS_TAIL_VANE", "ARCHELON_SHELL_PLATE", "PLESIOSAURUS_NECK_VERTEBRA" },
		FossilWeights = { NOTHOSAURUS_JAW = 26, PLACODUS_TOOTH_PLATE = 22, PTERODACTYLUS_WING_FINGER = 19, ICHTHYOSAURUS_PADDLE = 13,
			RHAMPHORHYNCHUS_TAIL_VANE = 10, ARCHELON_SHELL_PLATE = 7, PLESIOSAURUS_NECK_VERTEBRA = 3 },
		RarityMultipliers = { Common = 0.35, Uncommon = 1.0, Rare = 2.2, Epic = 2.6, Legendary = 2.0, Mythic = 1.6 },
		LuckMultiplier = 2.5,
		ExcavationCooldown = 2.8,
		XPMultiplier = 4,
		Description = "A warm shallow lagoon where flyers glide over reef and shore.",
	},
	SKYREACH_CLIFFS = {
		ZoneID = "SKYREACH_CLIFFS",
		Name = "Skyreach Cliffs",
		World = 2,
		RequiredLevel = 50,
		UnlockCost = 4000000,
		RequiresZones = { "CORAL_LAGOON" },
		AvailableFossils = { "DIMORPHODON_BEAK", "TAPEJARA_CREST", "NYCTOSAURUS_CREST", "ANHANGUERA_JAW_TIP", "TROPEOGNATHUS_KEEL",
			"HESPERORNIS_TOOTHED_BEAK", "HATZEGOPTERYX_SKULL", "ARCHELON_SHELL_PLATE", "ICHTHYOSAURUS_PADDLE" },
		-- earlier area fades out: Archelon and Ichthyosaurus (4%)
		FossilWeights = { DIMORPHODON_BEAK = 26, TAPEJARA_CREST = 22, NYCTOSAURUS_CREST = 16, ANHANGUERA_JAW_TIP = 13, TROPEOGNATHUS_KEEL = 9,
			HESPERORNIS_TOOTHED_BEAK = 6, HATZEGOPTERYX_SKULL = 4, ARCHELON_SHELL_PLATE = 2, ICHTHYOSAURUS_PADDLE = 2 },
		RarityMultipliers = { Common = 0.3, Uncommon = 0.9, Rare = 2.2, Epic = 2.8, Legendary = 2.2, Mythic = 1.7 },
		LuckMultiplier = 3.0,
		ExcavationCooldown = 2.6,
		XPMultiplier = 5,
		Description = "Wind-swept sea cliffs where giant flyers nested above the waves.",
	},
	ABYSSAL_TRENCH = {
		ZoneID = "ABYSSAL_TRENCH",
		Name = "Abyssal Trench",
		World = 2,
		RequiredLevel = 60,
		UnlockCost = 10000000,
		RequiresZones = { "SKYREACH_CLIFFS" },
		AvailableFossils = { "OPHTHALMOSAURUS_EYE_RING", "XIPHACTINUS_FANG", "METRIORHYNCHUS_FLIPPER", "DUNKLEOSTEUS_ARMOR_PLATE",
			"ELASMOSAURUS_NECK_BONE", "SHONISAURUS_RIB", "KRONOSAURUS_JAW", "TROPEOGNATHUS_KEEL", "HESPERORNIS_TOOTHED_BEAK" },
		-- earlier area fades out: Tropeognathus and Hesperornis (5%)
		FossilWeights = { OPHTHALMOSAURUS_EYE_RING = 30, XIPHACTINUS_FANG = 20, METRIORHYNCHUS_FLIPPER = 17, DUNKLEOSTEUS_ARMOR_PLATE = 11,
			ELASMOSAURUS_NECK_BONE = 9, SHONISAURUS_RIB = 6, KRONOSAURUS_JAW = 2, TROPEOGNATHUS_KEEL = 3, HESPERORNIS_TOOTHED_BEAK = 2 },
		RarityMultipliers = { Common = 0.25, Uncommon = 0.8, Rare = 2.2, Epic = 3.0, Legendary = 2.4, Mythic = 1.8 },
		LuckMultiplier = 3.5,
		ExcavationCooldown = 2.4,
		XPMultiplier = 6.5,
		Description = "A lightless ocean trench where sea monsters hunt in the dark.",
	},
	LEVIATHANS_REACH = {
		ZoneID = "LEVIATHANS_REACH",
		Name = "Leviathan's Reach",
		World = 2,
		RequiredLevel = 70,
		UnlockCost = 25000000,
		RequiresZones = { "ABYSSAL_TRENCH" },
		AvailableFossils = { "PLATECARPUS_PADDLE", "TYLOSAURUS_SNOUT", "LIOPLEURODON_TOOTH", "BASILOSAURUS_VERTEBRA", "DEINOSUCHUS_SCUTE",
			"QUETZALCOATLUS_WING_BONE", "MEGALODON_TOOTH", "DUNKLEOSTEUS_ARMOR_PLATE", "ELASMOSAURUS_NECK_BONE" },
		-- earlier area fades out: Dunkleosteus and Elasmosaurus (6%)
		FossilWeights = { PLATECARPUS_PADDLE = 32, TYLOSAURUS_SNOUT = 24, LIOPLEURODON_TOOTH = 13, BASILOSAURUS_VERTEBRA = 12, DEINOSUCHUS_SCUTE = 6,
			QUETZALCOATLUS_WING_BONE = 5, MEGALODON_TOOTH = 2, DUNKLEOSTEUS_ARMOR_PLATE = 3, ELASMOSAURUS_NECK_BONE = 3 },
		RarityMultipliers = { Common = 0.2, Uncommon = 0.7, Rare = 2.2, Epic = 3.2, Legendary = 2.6, Mythic = 2.0 },
		LuckMultiplier = 4.0,
		ExcavationCooldown = 2.2,
		XPMultiplier = 8,
		Description = "The deepest waters and the highest storms, ruled by the greatest hunters of sea and sky.",
	},
} :: { [string]: ZoneInfo }

--- Returns a single zone definition by ID, or nil.
function ZoneConfig.getZone(zoneID: string): ZoneInfo?
	return ZoneConfig.Zones[zoneID]
end

--- The world (1 or 2) a zone belongs to.
function ZoneConfig.getWorldOf(zone: ZoneInfo): number
	return zone.World or 1
end

--- Whether a player may enter `world` (the portal and the teleport menu). World 1 is always
--- open. World 2 needs every World 1 zone unlocked and the level of its first area.
--- Returns ok, reason (a short text for the player when not ok).
function ZoneConfig.canEnterWorld(world: number, unlockedZones: { string }, level: number): (boolean, string?)
	if world <= 1 then return true, nil end
	local firstLevel = math.huge
	for _, zone in ZoneConfig.Zones do
		local zoneWorld = zone.World or 1
		if zoneWorld < world and zone.UnlockCost > 0 and not table.find(unlockedZones, zone.ZoneID) then
			return false, "Unlock every area of World 1 first"
		end
		if zoneWorld == world then
			firstLevel = math.min(firstLevel, zone.RequiredLevel)
		end
	end
	if level < firstLevel then
		return false, string.format("Reach level %d first", firstLevel)
	end
	return true, nil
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

