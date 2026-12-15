--!strict
--[[
	Types
	Shared type definitions used across client and server.
	Defines the data shapes for items, player data, cages, machines, and statistics.
]]

local Types = {}

----------------------------------------------------------------------
-- Item instance (a single item in a player's inventory)
----------------------------------------------------------------------
export type ItemData = {
	ItemUID: string,       -- Unique instance identifier (GUID)
	ItemType: string,      -- "Fossil" | "Egg" | "Dinosaur" ("DNA" only in old saves: migrated to "Egg")
	ConfigID: string,      -- References FossilConfig, DinosaurConfig key, etc.
	DinosaurID: string,    -- Which dinosaur this item relates to
	Rarity: string,        -- Rarity level name
	Quality: number,       -- 0–100, improved by cleaning
	IsCleaned: boolean,    -- Whether the fossil has been cleaned
	ObtainedAt: number,    -- os.time() timestamp
	SizeTier: string?,     -- VariantConfig.Sizes key (nil in old saves = "Medium")
	SkinTier: string?,     -- VariantConfig.Skins key (nil in old saves = "Normal")
	ZoneID: string?,       -- zone the fossil was dug in (kept on its egg); sets the zone XP bonus
	HatchSeconds: number?, -- eggs: hatch time, fixed when the egg is made (HatchConfig)
	Favorite: boolean?,    -- fossils: starred at the Fossil Buyer, never sold or delivered (nil = not starred)
}

----------------------------------------------------------------------
-- Egg hatching in the cage (PlayerData.CageEggs)
----------------------------------------------------------------------
export type CageEggData = {
	Item: ItemData,    -- the Egg item (ItemType "Egg", with HatchSeconds)
	StartTime: number, -- os.time() when it was placed in the cage
	Spot: { X: number, Z: number }?, -- where it was clicked, in the CageFloor's local space (nil: old saves, row at the back)
}

----------------------------------------------------------------------
-- Cage assignment
----------------------------------------------------------------------
export type CageData = {
	CageID: string,
	DinosaurItemUID: string?,  -- nil if cage is empty
	DinosaurID: string?,       -- nil if cage is empty
	DinosaurItem: ItemData?,   -- full item, persisted so retrieval keeps rarity/quality
	AccumulatedIncome: number,
	LastCollectionTime: number, -- os.time() timestamp
}

----------------------------------------------------------------------
-- Machine state (for persistence and recovery)
----------------------------------------------------------------------
export type MachineStateData = {
	State: string,              -- "Idle" | "Processing" | "OutputReady"
	InputItemUID: string?,      -- UID of item placed in machine
	InputDinosaurID: string?,
	InputRarity: string?,
	InputQuality: number?,
	InputSizeTier: string?,
	InputSkinTier: string?,
	MergeInputUIDs: { string }?, -- Merge Station: the 3 dinosaurs consumed
	MergeMode: string?,          -- Merge Station: "Size" | "Skin"
	StartTime: number?,         -- os.time() when processing started (survives rejoin)
	ProcessingTime: number?,    -- seconds, captured at insertion
	PendingOutputItem: ItemData?, -- output waiting for manual collection
}

----------------------------------------------------------------------
-- Plot data
----------------------------------------------------------------------
export type PlotData = {
	ExpansionLevel: number,
	CageCount: number,       -- legacy, ignored (one cage per plot)
	ExtraCageSlots: number,  -- legacy, ignored (old "+1 slot" purchases; capacity now comes from CageLevel)
}

----------------------------------------------------------------------
-- Player statistics
----------------------------------------------------------------------
export type PlayerStatistics = {
	TotalFossilsExcavated: number,
	TotalFossilsCleaned: number,
	TotalDNAExtracted: number,
	TotalDinosaursHatched: number,    -- eggs opened (was TotalDinosaursIncubated)
	TotalMoneyEarned: number,
	ZoneDigs: { [string]: number },   -- ZoneID → fossils dug there (NPC missions)
	UncommonPlusCleaned: number,      -- fossils of rarity Uncommon or better cleaned
	TotalMerges: number,              -- merged dinosaurs collected at the Merge Station
	TotalDeliveries: number,          -- Fossil Delivery orders handed in
}

--- One NPC's mission chain (QuestConfig.Chains[NpcID]): Step = the mission offered or
--- in progress (past the end = chain finished), Accepted = taken from the NPC.
export type NpcQuestState = { Step: number, Accepted: boolean }
-- Fossil Delivery (DeliveryService): the open order (FossilID nil = waiting until NextAt)
export type DeliveryState = { FossilID: string?, ZoneID: string?, Count: number, NextAt: number, Accepted: boolean? }

----------------------------------------------------------------------
-- Full player data (persisted to DataStore)
----------------------------------------------------------------------
export type PlayerData = {
	Money: number,
	Level: number,
	XP: number,
	Inventory: { ItemData },
	Equipment: {
		ActiveShovel: string,       -- EquipmentID
		ActiveBrush: string,        -- EquipmentID
		OwnedEquipment: { string }, -- List of EquipmentIDs
	},
	UnlockedZones: { string },      -- List of ZoneIDs
	PlotData: PlotData,
	CageAssignments: { [string]: CageData }, -- CageID → CageData
	CageLevel: number,                             -- cage upgrade level 1…CageConfig.MaxLevel (capacity + skin)
	CageEggs: { CageEggData },                     -- eggs hatching in the cage (no slot, no income; EggService)
	MachineStates: { [string]: MachineStateData }, -- MachineID → state
	MachineUpgrades: { [string]: number },         -- MachineID → speed upgrade level (0 = none)
	ParkUpgrades: { [string]: number },            -- Park Upgrades console: UpgradeID → level (UpgradeConfig)
	QuestIndex: number,                            -- legacy (old automatic mission chain), ignored
	Delivery: DeliveryState,                       -- Fossil Delivery side quest
	NpcQuests: { [string]: NpcQuestState },        -- NPC missions: NpcID → step + accepted (QuestService)
	BossWins: { [string]: boolean },               -- BossID → true once beaten (reward given, BossService)
	DigPower: number,                              -- farmed on the AFK dig spot, added to boss hits (TrainingService)
	DiscoveredDinosaurs: { [string]: boolean },    -- Dinosaur Index: DinosaurID → true once first placed in a cage (reward paid)
	DiscoveredFossils: { [string]: boolean },      -- FossilID → true once dug (the first dig of each gets the big reveal)
	IndexAlbum: { [string]: any },                 -- Variant Album: DinosaurID → { Sizes, Skins, Claimed } (AlbumConfig)
	Daily: { LastClaimDay: number, Streak: number }, -- daily reward: UTC day index of the last claim, days in a row
	LastSeen: number,                              -- os.time() of the last save (0 = never)
	RedeemedCodes: { [string]: boolean },          -- promo codes already used
	Onboarding: { Done: boolean, Digs: number },   -- first-minutes boosts (new players only)
	Statistics: PlayerStatistics,
}

----------------------------------------------------------------------
-- Default player data factory
----------------------------------------------------------------------
function Types.getDefaultPlayerData(): PlayerData
	return {
		Money = 100,
		Level = 1,
		XP = 0,
		Inventory = {},
		Equipment = {
			ActiveShovel = "BASIC_SHOVEL",
			ActiveBrush = "BASIC_BRUSH",
			OwnedEquipment = { "BASIC_SHOVEL", "BASIC_BRUSH" },
		},
		UnlockedZones = { "BEGINNER_SITE" },
		PlotData = {
			ExpansionLevel = 1,
			CageCount = 1,
			ExtraCageSlots = 0,
		},
		CageAssignments = {},
		CageLevel = 1,
		CageEggs = {},
		MachineStates = {},
		MachineUpgrades = { DNA_EXTRACTOR = 0 },
		ParkUpgrades = {},
		QuestIndex = 1,
		NpcQuests = {},
		BossWins = {},
		DigPower = 0,
		Delivery = { Count = 0, NextAt = 0 },
		DiscoveredDinosaurs = {},
		DiscoveredFossils = {},
		IndexAlbum = {},
		Daily ={ LastClaimDay = 0, Streak = 0 },
		LastSeen = 0,
		RedeemedCodes = {},
		Onboarding = { Done = false, Digs = 0 },
		Statistics = {
			TotalFossilsExcavated = 0,
			TotalFossilsCleaned = 0,
			TotalDNAExtracted = 0,
			TotalDinosaursHatched = 0,
			TotalMoneyEarned = 0,
			ZoneDigs = {},
			UncommonPlusCleaned = 0,
			TotalMerges = 0,
			TotalDeliveries = 0,
		},
	}
end

return Types

