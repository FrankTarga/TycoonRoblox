--!strict
--[[
	Main Client Script
	Bootstraps all client-side systems for Dinosaur Fossil Tycoon.

	Responsibilities:
	  1. Wait for server remotes.
	  2. Receive initial player data.
	  3. Initialize client controllers.
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

print("[Client] Dinosaur Fossil Tycoon — initializing...")

-------------------------------------------------------------------------
-- 1. WAIT FOR REMOTES
-------------------------------------------------------------------------
local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 30) :: Folder?
local remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 30) :: Folder?

if not remoteEvents then
	warn("[Client] Timed out waiting for RemoteEvents!")
	return
end

if not remoteFunctions then
	warn("[Client] Timed out waiting for RemoteFunctions!")
	return
end

print("[Client] Remotes found.")

-------------------------------------------------------------------------
-- 2. RECEIVE INITIAL PLAYER DATA
-------------------------------------------------------------------------
local playerData = nil
local dataReceived = false

local playerDataLoaded = remoteEvents:WaitForChild("PlayerDataLoaded") :: RemoteEvent

playerDataLoaded.OnClientEvent:Connect(function(data)
	playerData = data
	dataReceived = true
	print("[Client] Received player data — Money:", data.Money, "Level:", data.Level)
end)

-- Also support requesting data if the event was missed
local getPlayerDataFunc = remoteFunctions:FindFirstChild("GetPlayerData") :: RemoteFunction?
if getPlayerDataFunc and not dataReceived then
	task.delay(3, function()
		if not dataReceived then
			print("[Client] Requesting player data via RemoteFunction...")
			local data = getPlayerDataFunc:InvokeServer()
			if data and not dataReceived then
				playerData = data
				dataReceived = true
				print("[Client] Received player data (fallback) — Money:", data.Money)
			end
		end
	end)
end

-------------------------------------------------------------------------
-- 3. LISTEN FOR DATA & ECONOMY UPDATES
-------------------------------------------------------------------------
local inventoryUpdated = remoteEvents:WaitForChild("InventoryUpdated") :: RemoteEvent
inventoryUpdated.OnClientEvent:Connect(function(newInventory)
	if playerData then
		playerData.Inventory = newInventory
	end
	-- Future: update Inventory UI
end)

local moneyUpdated = remoteEvents:WaitForChild("MoneyUpdated") :: RemoteEvent
moneyUpdated.OnClientEvent:Connect(function(newMoney: number)
	if playerData then
		playerData.Money = newMoney
	end
	-- Future: update Money UI
end)

local xpUpdated = remoteEvents:WaitForChild("XPUpdated") :: RemoteEvent
xpUpdated.OnClientEvent:Connect(function(newXP: number)
	if playerData then
		playerData.XP = newXP
	end
	-- Future: update XP UI
end)

local levelUpdated = remoteEvents:WaitForChild("LevelUpdated") :: RemoteEvent
levelUpdated.OnClientEvent:Connect(function(newLevel: number)
	if playerData then
		playerData.Level = newLevel
	end
	-- Future: update Level UI
end)

-------------------------------------------------------------------------
-- 4. INITIALIZE CONTROLLERS
-------------------------------------------------------------------------
local Controllers = script.Parent:WaitForChild("Controllers")

local CarryController = require(Controllers:WaitForChild("CarryController"))
local InventoryController = require(Controllers:WaitForChild("InventoryController"))
local ExcavationController = require(Controllers:WaitForChild("ExcavationController"))
local CleaningController = require(Controllers:WaitForChild("CleaningController"))
local MachineController = require(Controllers:WaitForChild("MachineController"))
local CageController = require(Controllers:WaitForChild("CageController"))
local HUDController = require(Controllers:WaitForChild("HUDController"))
local PlotController = require(Controllers:WaitForChild("PlotController"))
local CarryHintController = require(Controllers:WaitForChild("CarryHintController"))
local MachineStatusController = require(Controllers:WaitForChild("MachineStatusController"))
local NextStepHighlightController = require(Controllers:WaitForChild("NextStepHighlightController"))
local QuestController = require(Controllers:WaitForChild("QuestController"))
local ShopController = require(Controllers:WaitForChild("ShopController"))
local SellController = require(Controllers:WaitForChild("SellController"))
local CageDinoAnimator = require(Controllers:WaitForChild("CageDinoAnimator"))
local PromptUIController = require(Controllers:WaitForChild("PromptUIController"))
local ZoneBarrierController = require(Controllers:WaitForChild("ZoneBarrierController"))
local IndexController = require(Controllers:WaitForChild("IndexController"))
local CageManagerController = require(Controllers:WaitForChild("CageManagerController"))
local PrismaticSkinController = require(Controllers:WaitForChild("PrismaticSkinController"))
local MergeController = require(Controllers:WaitForChild("MergeController"))
local RevealController = require(Controllers:WaitForChild("RevealController"))
local FriendController = require(Controllers:WaitForChild("FriendController"))
local RewardsController = require(Controllers:WaitForChild("RewardsController"))
local EventController = require(Controllers:WaitForChild("EventController"))
local VisitController = require(Controllers:WaitForChild("VisitController"))
local TradeController = require(Controllers:WaitForChild("TradeController"))
local TeleportController = require(Controllers:WaitForChild("TeleportController"))
local ParkUpgradeController = require(Controllers:WaitForChild("ParkUpgradeController"))
local BackpackController = require(Controllers:WaitForChild("BackpackController"))
local ShopZoneController = require(Controllers:WaitForChild("ShopZoneController"))
local NpcController = require(Controllers:WaitForChild("NpcController"))
local DinoTraderController = require(Controllers:WaitForChild("DinoTraderController"))
local EggController = require(Controllers:WaitForChild("EggController"))
local FootstepController = require(Controllers:WaitForChild("FootstepController"))
local TutorialController = require(Controllers:WaitForChild("TutorialController"))

PromptUIController.init()
PlotController.init()
CarryController.init()
InventoryController.init()
ExcavationController.init()
require(Controllers:WaitForChild("DigAnimator")).init() -- the digging motion
CleaningController.init()
MachineController.init()
CageController.init()
HUDController.init()
CarryHintController.init()
MachineStatusController.init()
NextStepHighlightController.init()
QuestController.init()
ShopController.init()
SellController.init()
CageDinoAnimator.init()
ZoneBarrierController.init()
IndexController.init()
CageManagerController.init()
PrismaticSkinController.init()
MergeController.init()
RevealController.init()
FriendController.init()
RewardsController.init()
EventController.init()
VisitController.init()
TradeController.init()
TeleportController.init()
ParkUpgradeController.init()
BackpackController.init()
ShopZoneController.init()
NpcController.init()
DinoTraderController.init()
EggController.init()
FootstepController.init()
TutorialController.init()
require(Controllers:WaitForChild("BossController")).init() -- NPC boss fights

-- Controllers to be hooked in future phases:
-- local UIController = require(Controllers.UIController)

print("[Client] Dinosaur Fossil Tycoon — ready!")
