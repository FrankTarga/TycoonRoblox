--!strict
--[[
	Main Server Script
	Bootstraps all server-side systems for Dinosaur Fossil Tycoon.

	Responsibilities:
	  1. Create RemoteEvent / RemoteFunction instances.
	  2. Initialize server services.
	  3. Handle player join / leave lifecycle.
	  4. Handle server shutdown.
]]

local Players             = game:GetService("Players")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

-- Shared modules
local Remotes = require(ReplicatedStorage.Remotes)
local Types   = require(ReplicatedStorage.Modules.Types)

print("[Server] Dinosaur Fossil Tycoon — initializing...")

-- A little faster than Roblox's default 16, so moving around the plot feels snappier.
local WALK_SPEED = 20
game:GetService("StarterPlayer").CharacterWalkSpeed = WALK_SPEED
Players.PlayerAdded:Connect(function(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if humanoid then
			humanoid.WalkSpeed = WALK_SPEED
		end
	end)
end)

-------------------------------------------------------------------------
-- 1. CREATE REMOTE EVENTS & FUNCTIONS
-------------------------------------------------------------------------
local remoteEventsFolder = Instance.new("Folder")
remoteEventsFolder.Name = "RemoteEvents"
remoteEventsFolder.Parent = ReplicatedStorage

for _, eventName in Remotes.Events do
	local remote = Instance.new("RemoteEvent")
	remote.Name = eventName
	remote.Parent = remoteEventsFolder
end

local remoteFunctionsFolder = Instance.new("Folder")
remoteFunctionsFolder.Name = "RemoteFunctions"
remoteFunctionsFolder.Parent = ReplicatedStorage

for _, funcName in Remotes.Functions do
	local remoteFunc = Instance.new("RemoteFunction")
	remoteFunc.Name = funcName
	remoteFunc.Parent = remoteFunctionsFolder
end

print("[Server] Remotes created.")

-------------------------------------------------------------------------
-- 2. INITIALIZE SERVICES
-------------------------------------------------------------------------
local Services = ServerScriptService.Services

local DataService          = require(Services.DataService)
local InventoryService     = require(Services.InventoryService)
local PlotService          = require(Services.PlotService)
local DiggingService       = require(Services.DiggingService)
local CarryingService      = require(Services.CarryingService)
local BackpackService      = require(Services.BackpackService)
local CleaningService      = require(Services.CleaningService)
local DNAExtractorService  = require(Services.DNAExtractorService)
local EggService           = require(Services.EggService)
local CageService          = require(Services.CageService)
local ProgressionService   = require(Services.ProgressionService)
local ShopService          = require(Services.ShopService)
local TravelService        = require(Services.TravelService)
local QuestService         = require(Services.QuestService)
local UnlockService        = require(Services.UnlockService)
local MergeService         = require(Services.MergeService)
local AnnounceService      = require(Services.AnnounceService)
local FriendService        = require(Services.FriendService)
local RewardService        = require(Services.RewardService)
local LeaderboardService   = require(Services.LeaderboardService)
local EventService         = require(Services.EventService)
local VisitService         = require(Services.VisitService)
local TradeService         = require(Services.TradeService)
local MoundService         = require(Services.MoundService)
local ParkUpgradeService   = require(Services.ParkUpgradeService)
local NpcService           = require(Services.NpcService)
local DinoTraderService    = require(Services.DinoTraderService)
local DeliveryService      = require(Services.DeliveryService)
local TutorialService      = require(Services.TutorialService)
local BossService          = require(Services.BossService)

DataService.init()
InventoryService.init()
PlotService.init()
MoundService.init() -- before DiggingService: pick the active dirt mounds
DiggingService.init()
CarryingService.init()
BackpackService.init()
CleaningService.init()
DNAExtractorService.init()
CageService.init()
EggService.init() -- eggs hatching in the cage (after CageService: discovery, cage visuals)
ProgressionService.init()
ShopService.init()
TravelService.init()
QuestService.init()
UnlockService.init()
MergeService.init()
AnnounceService.init()
FriendService.init()
RewardService.init()
LeaderboardService.init()
EventService.init()
VisitService.init()
TradeService.init()
ParkUpgradeService.init()
NpcService.init()
DinoTraderService.init()
DeliveryService.init() -- Fossil Delivery, the Dino Trader's side quest
TutorialService.init() -- first-cycle guide for new players
BossService.init() -- NPC boss fights (BossConfig)
require(Services.TrainingService).init() -- AFK dig spot on the plots (Dig Power)

print("[Server] Services initialized.")

-------------------------------------------------------------------------
-- 3. PLAYER LIFECYCLE
-------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	print("[Server] Player joined:", player.Name, "(", player.UserId, ")")

	-- Every player needs their own plot (machines and cages are private).
	-- Set the place's Max Players to the number of plots so this never happens.
	if not PlotService.assignPlot(player) then
		player:Kick("This server has no free plot. Please join another server.")
		return
	end

	-- Load player session data from DataStore (session-locked, migrated & validated).
	-- Loading also restores cages and machines into the plot (onPlayerDataLoaded callbacks).
	local data = DataService.loadPlayerData(player.UserId)

	if not data then
		-- Never let a player in with blank data that could overwrite their real save.
		PlotService.releasePlot(player.UserId)
		player:Kick("We couldn't load your saved progress. Please rejoin in a moment.")
		return
	end

	-- Player left while their data was loading: release the lock right away.
	if player.Parent ~= Players then
		DataService.savePlayerData(player.UserId, true)
		DataService.removePlayerData(player.UserId)
		PlotService.releasePlot(player.UserId)
		return
	end

	-- Send initial data to client
	local playerDataLoaded = remoteEventsFolder:FindFirstChild("PlayerDataLoaded")
	if playerDataLoaded then
		(playerDataLoaded :: RemoteEvent):FireClient(player, data)
	end
	-- Dinosaur Index sync on login
	local indexUpdated = remoteEventsFolder:FindFirstChild("IndexUpdated")
	if indexUpdated then
		(indexUpdated :: RemoteEvent):FireClient(player, data.DiscoveredDinosaurs or {}, nil, nil, data.IndexAlbum or {})
	end

	print("[Server] Player initialized:", player.Name)
end

local function onPlayerRemoving(player: Player)
	print("[Server] Player leaving:", player.Name, "(", player.UserId, ")")

	-- Save progression and release the session lock. Services keep all persistent
	-- state (cages, machines) inside PlayerData, so nothing needs to be flushed first.
	DataService.savePlayerData(player.UserId, true)
	DataService.removePlayerData(player.UserId)
	PlotService.releasePlot(player.UserId)

	print("[Server] Player data saved & cleaned up:", player.Name)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

-- Handle players already in game (Studio testing / late-loading script)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

-------------------------------------------------------------------------
-- 4. REMOTE FUNCTION HANDLERS
-------------------------------------------------------------------------
local getPlayerDataRemote = remoteFunctionsFolder:FindFirstChild("GetPlayerData")
if getPlayerDataRemote then
	(getPlayerDataRemote :: RemoteFunction).OnServerInvoke = function(player: Player)
		return DataService.getPlayerData(player.UserId)
	end
end

local getInventoryRemote = remoteFunctionsFolder:FindFirstChild("GetInventory")
if getInventoryRemote then
	(getInventoryRemote :: RemoteFunction).OnServerInvoke = function(player: Player)
		return InventoryService.getInventory(player.UserId)
	end
end

-------------------------------------------------------------------------
-- 5. SERVER SHUTDOWN
-------------------------------------------------------------------------
game:BindToClose(function()
	print("[Server] Server shutting down — saving all player data...")
	DataService.saveAllPlayers(true)
	print("[Server] Shutdown complete.")
end)

print("[Server] Dinosaur Fossil Tycoon — ready!")
