--!strict
--[[
	Remotes
	Centralized remote event and function name definitions.
	The server creates these instances at startup; both sides reference them by name.
]]

local Remotes = {}

--- RemoteEvent names (fire-and-forget / one-way notifications)
Remotes.Events = {
	-- Excavation
	RequestExcavation = "RequestExcavation",  -- Client → Server
	ExcavationResult  = "ExcavationResult",   -- Server → Client

	-- Inventory
	InventoryUpdated = "InventoryUpdated",    -- Server → Client

	-- Carrying & Placement
	RequestCarryItem  = "RequestCarryItem",   -- Client → Server
	RequestPlaceItem  = "RequestPlaceItem",   -- Client → Server
	CarryStateChanged = "CarryStateChanged",  -- Server → Client

	-- Cleaning
	RequestCleanFossil = "RequestCleanFossil", -- Client → Server
	CleaningProgress   = "CleaningProgress",   -- Server → Client

	-- Machines (DNA Extractor & Incubator)
	RequestUseMachine    = "RequestUseMachine",    -- Client → Server
	RequestCollectOutput = "RequestCollectOutput",  -- Client → Server
	MachineStateUpdated  = "MachineStateUpdated",   -- Server → Client

	-- Cages
	RequestPlaceDinosaur = "RequestPlaceDinosaur", -- Client → Server
	RequestPlaceEgg      = "RequestPlaceEgg",      -- Client → Server (cage, clicked floor point: CageService.placeEggAt)
	CageUpdated          = "CageUpdated",          -- Server → Client

	-- Economy & Progression
	RequestCollectIncome = "RequestCollectIncome",  -- Client → Server
	RequestUnlockZone    = "RequestUnlockZone",     -- Client → Server
	RequestExpandPlot    = "RequestExpandPlot",     -- Client → Server
	RequestBuyCage       = "RequestBuyCage",        -- Client → Server
	RequestMachineUpgrade = "RequestMachineUpgrade", -- Client -> Server (UpgradeButton model; clicks while holding a tool)
	RequestZoneUnlock    = "RequestZoneUnlock",     -- Client -> Server (UnlockButton console; clicks while holding a tool)
	MoneyUpdated         = "MoneyUpdated",          -- Server → Client
	XPUpdated            = "XPUpdated",             -- Server → Client
	LevelUpdated         = "LevelUpdated",          -- Server → Client
	EquipmentUpdated     = "EquipmentUpdated",      -- Server → Client
	ZonesUpdated         = "ZonesUpdated",          -- Server → Client
	PlotUpdated          = "PlotUpdated",           -- Server → Client
	DeliveryUpdated      = "DeliveryUpdated",       -- Server → Client (the Fossil Delivery order, DeliveryService)
	QuestUpdated         = "QuestUpdated",          -- Server → Client ({ Quests }: accepted NPC missions + progress)
	NpcDialog            = "NpcDialog",             -- Server → Client (talked to an NPC: QuestService.getDialog)
	EggsUpdated          = "EggsUpdated",           -- Server → Client (eggs hatching in the cage: EggService.getState)
	ProgressNotice       = "ProgressNotice",        -- Server → Client (level up, mission done, purchase messages)
	IndexUpdated         = "IndexUpdated",          -- Server -> Client (Dinosaur Index: { [DinosaurID] = true }, NewDinosaurID?, Reward?)
	MergeStateUpdated    = "MergeStateUpdated",     -- Server -> Client (the player's own Merge Station state, see MergeService)
	RareAnnouncement     = "RareAnnouncement",      -- Server -> All clients (a rare find: AnnounceService)
	WelcomeBack          = "WelcomeBack",           -- Server -> Client ({ Away, Pending }: RewardService)
	TradeUpdated         = "TradeUpdated",          -- Server -> Client (trade state or nil: TradeService)
	TradeInvite          = "TradeInvite",           -- Server -> Client ({ FromUserId, FromName, ExpiresIn })

	-- Boss fights (BossService)
	BossFight = "BossFight",                        -- Server → Client (kind, payload)
	BossInput = "BossInput",                        -- Client → Server ("Hit" | "Leave")

	-- Player Data
	PlayerDataLoaded = "PlayerDataLoaded",          -- Server → Client (initial sync)
}

--- RemoteFunction names (request-response)
Remotes.Functions = {
	GetPlayerData  = "GetPlayerData",
	GetInventory   = "GetInventory",
	GetMachineState = "GetMachineState",

	-- Tool Shop (ShopService): all return { Success, Message, Money, Equipment, Earned? }
	BuyEquipment   = "BuyEquipment",   -- only next to the Tool Shop
	EquipItem      = "EquipItem",
	SellFossils    = "SellFossils",    -- { ItemUID }, only next to the Tool Shop
	SetFossilFavorite = "SetFossilFavorite", -- (ItemUID, boolean): star a fossil so it is never sold

	-- Cage Manager panel (CageService): all return { Success, Message, State }
	GetCageManager     = "GetCageManager",
	SellCagedDinosaur  = "SellCagedDinosaur",  -- CageID ("CAGE_n") of the player's own cage
	EquipBestDinosaurs = "EquipBestDinosaurs",
	UpgradeCage        = "UpgradeCage",        -- next cage level (CageConfig); same as RequestBuyCage

	-- Cleaning bench (CleaningService)
	StartCleaning  = "StartCleaning",   -- station → { Success, Reason?, Session? { ItemUID, FossilID, Rarity, BrushID, Stats } }
	FinishCleaning = "FinishCleaning",  -- → { Success, Reason?, RetryIn?, Item? }
	CancelCleaning = "CancelCleaning",  -- → { Success }

	-- Merge Station (MergeService), all return { Success, Message, State, Money? }
	GetMergeState = "GetMergeState",
	StartMerge    = "StartMerge",    -- ({ ItemUID, ItemUID, ItemUID }, "Size" | "Skin" | "Auto"), within 20 studs
	CollectMerge  = "CollectMerge",  -- within 20 studs

	-- Rewards (RewardService)
	GetDaily   = "GetDaily",    -- → { CanClaim, Day, Streak, NextIn, Rewards }
	ClaimDaily = "ClaimDaily",  -- → { Success, Message, Money, Daily }
	RedeemCode = "RedeemCode",  -- (code) → { Success, Message, Money, Daily }

	-- Visiting parks (VisitService)
	VisitPlot = "VisitPlot",    -- (targetUserId?) → { Success, Message }

	-- Teleport menu (TravelService): "PLOT" or an unlocked ZoneID → { Success, Message }
	TeleportTo = "TeleportTo",

	-- Park Upgrades (ParkUpgradeService): → { Success, Message?, Money, Levels }
	GetParkUpgrades = "GetParkUpgrades",
	BuyParkUpgrade  = "BuyParkUpgrade",   -- (UpgradeID)

	-- Eggs hatching in the cage (EggService): all → { Success, Message, State }
	GetEggs     = "GetEggs",
	OpenEgg     = "OpenEgg",      -- (egg ItemUID), a ready egg → its dinosaur in the inventory
	OpenAllEggs = "OpenAllEggs",  -- "Grow All": every ready egg

	-- Dino Trader tent (DinoTraderService): ({ ItemUID }) → { Success, Message, Money, Earned }
	SellDinosaurs = "SellDinosaurs",

	-- Fossil Delivery (DeliveryService): () → the order or the wait
	GetDelivery = "GetDelivery",
	DeliveryAction = "DeliveryAction", -- ("Accept" | "Deliver") → { Success, Message, Money, State }

	-- NPC missions (QuestService): (NpcID, "Accept" | "Claim") → { Success, Message, Dialog }
	NpcQuestAction = "NpcQuestAction",

	-- Trading (TradeService); all → { Success, Message }
	TradeRequest  = "TradeRequest",   -- (targetUserId)
	TradeRespond  = "TradeRespond",   -- (fromUserId, accept)
	TradeSetOffer = "TradeSetOffer",  -- ({ itemUID })
	TradeSetReady = "TradeSetReady",  -- (ready)
	TradeCancel   = "TradeCancel",    -- ()
}

return Remotes

