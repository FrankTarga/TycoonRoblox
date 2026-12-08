--!strict
--[[
	CarryingService
	Authoritative server service for the item a player is carrying.

	Key Rules:
	  1. The inventory is shown in Roblox's own Backpack/hotbar: BackpackService mirrors
	     every inventory item as a Tool (attribute ItemUID).
	  2. Carrying an item = holding its Tool. Equipping a Tool from the hotbar carries it;
	     unequipping puts it away. setCarriedItem / clearCarriedItem equip or unequip
	     the matching Tool, so both paths stay in step.
	  3. Items remain safely in the player's inventory while being carried.
	  4. Items are ONLY removed from inventory upon successful placement into a machine or cage.
	  5. The server strictly validates item ownership and placement compatibility.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

-- Shared modules & configs
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local CarryingService = {}

-- Server service dependencies
local DataService = nil
local InventoryService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local requestCarryItemRemote: RemoteEvent? = nil
local carryStateChangedRemote: RemoteEvent? = nil

-- Active carrying state: UserId -> ItemUID
local activeCarriedItems: { [number]: string } = {}

-------------------------------------------------------------------------
-- TOOL HELPERS
-------------------------------------------------------------------------

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

--- Finds the Tool that mirrors an inventory item (in the Backpack or held).
local function findTool(player: Player, itemUID: string): Tool?
	for _, container in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		if container then
			for _, child in container:GetChildren() do
				if child:IsA("Tool") and child:GetAttribute("ItemUID") == itemUID then
					return child
				end
			end
		end
	end
	return nil
end

--- The item Tool the character is holding, if any.
local function getHeldItemTool(player: Player): Tool?
	local character = player.Character
	if not character then return nil end
	for _, child in character:GetChildren() do
		if child:IsA("Tool") and child:GetAttribute("ItemUID") ~= nil then
			return child
		end
	end
	return nil
end

local function fireCarryState(userId: number, itemUID: string?, item: Types.ItemData?)
	local player = Players:GetPlayerByUserId(userId)
	if player and carryStateChangedRemote then
		carryStateChangedRemote:FireClient(player, {
			ItemUID = itemUID,
			ItemData = item,
		})
	end
end

-------------------------------------------------------------------------
-- CORE CARRYING OPERATIONS
-------------------------------------------------------------------------

--- Checks whether a player is currently carrying an item.
function CarryingService.isCarrying(userId: number): boolean
	return activeCarriedItems[userId] ~= nil
end

--- Retrieves the ItemUID of the item currently being carried by a player.
function CarryingService.getCarriedUID(userId: number): string?
	return activeCarriedItems[userId]
end

--- Retrieves the full ItemData of the item currently being carried by a player.
function CarryingService.getCarriedItem(userId: number): Types.ItemData?
	local uid = activeCarriedItems[userId]
	if not uid or not InventoryService then return nil end
	return InventoryService.getItem(userId, uid)
end

--- Clears the carried item without removing it from inventory (puts the Tool away).
function CarryingService.clearCarriedItem(userId: number): boolean
	activeCarriedItems[userId] = nil

	local player = Players:GetPlayerByUserId(userId)
	if player then
		local humanoid = getHumanoid(player)
		if humanoid and getHeldItemTool(player) then
			humanoid:UnequipTools()
		end
	end

	fireCarryState(userId, nil, nil)
	return true
end

--- Sets the carried item after validating ownership, and holds its Tool.
-- Passing nil or an empty string puts the current item away.
function CarryingService.setCarriedItem(userId: number, itemUID: string?): (boolean, string?)
	if itemUID == nil or itemUID == "" then
		CarryingService.clearCarriedItem(userId)
		return true, "Item unequipped"
	end

	if not InventoryService then
		return false, "InventoryService not available"
	end

	-- 1. Validate that the player actually owns this item
	local item = InventoryService.getItem(userId, itemUID)
	if not item then
		warn(string.format("[CarryingService] Player %d attempted to carry unowned item: %s", userId, tostring(itemUID)))
		return false, "You do not own this item"
	end

	-- 2. Update carried state
	activeCarriedItems[userId] = itemUID

	-- 3. Hold the matching Tool (if the player has a character and it is not already held)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		local tool = findTool(player, itemUID)
		local humanoid = getHumanoid(player)
		if tool and humanoid and tool.Parent ~= player.Character then
			humanoid:EquipTool(tool)
		end
	end

	fireCarryState(userId, itemUID, item)
	return true, "Item equipped"
end

--- Consumes the currently carried item (placing it into a machine or cage).
-- Clears the carried state first, then removes the item (its Tool goes with it).
function CarryingService.consumeCarriedItem(userId: number): Types.ItemData?
	local itemUID = activeCarriedItems[userId]
	if not itemUID or not InventoryService then
		return nil
	end

	activeCarriedItems[userId] = nil
	local removedItem = InventoryService.removeItem(userId, itemUID)
	fireCarryState(userId, nil, nil)

	return removedItem
end

-------------------------------------------------------------------------
-- PLACEMENT VALIDATION
-------------------------------------------------------------------------

--- Validates whether the carried item can be placed into the specified machine.
function CarryingService.validateMachinePlacement(userId: number, machineID: string): (boolean, string?)
	local item = CarryingService.getCarriedItem(userId)
	if not item then
		return false, "No item being carried"
	end

	if not ItemUtils.isCompatibleWithMachine(item, machineID) then
		if item.ItemType == "Fossil" and not item.IsCleaned then
			return false, "Fossil must be cleaned before DNA extraction"
		end
		return false, "Item is not compatible with this machine"
	end

	return true, "Compatible"
end

--- Validates whether the carried item can be placed into a cage.
function CarryingService.validateCagePlacement(userId: number): (boolean, string?)
	local item = CarryingService.getCarriedItem(userId)
	if not item then
		return false, "No item being carried"
	end

	if not ItemUtils.canPlaceInCage(item) then
		return false, "Only living dinosaurs can be placed in cages"
	end

	return true, "Compatible"
end

-------------------------------------------------------------------------
-- TOOL EVENTS (called by BackpackService for every item Tool it creates)
-------------------------------------------------------------------------

--- Hotbar equip → carry the item; unequip → put it away.
function CarryingService.bindTool(player: Player, tool: Tool, itemUID: string)
	tool.Equipped:Connect(function()
		if activeCarriedItems[player.UserId] ~= itemUID then
			CarryingService.setCarriedItem(player.UserId, itemUID)
		end
	end)
	tool.Unequipped:Connect(function()
		if activeCarriedItems[player.UserId] == itemUID then
			CarryingService.clearCarriedItem(player.UserId)
		end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION & NETWORKING
-------------------------------------------------------------------------

function CarryingService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		requestCarryItemRemote = remoteEventsFolder:WaitForChild("RequestCarryItem", 5) :: RemoteEvent?
		carryStateChangedRemote = remoteEventsFolder:WaitForChild("CarryStateChanged", 5) :: RemoteEvent?

		if requestCarryItemRemote then
			requestCarryItemRemote.OnServerEvent:Connect(function(player: Player, itemUID: any)
				if typeof(itemUID) ~= "string" and itemUID ~= nil then
					return
				end
				CarryingService.setCarriedItem(player.UserId, itemUID)
			end)
		end
	end

	-- Respawning empties the Backpack, so nothing is carried on a new character.
	Players.PlayerRemoving:Connect(function(player)
		activeCarriedItems[player.UserId] = nil
	end)
	local function watchPlayer(player: Player)
		player.CharacterRemoving:Connect(function()
			if activeCarriedItems[player.UserId] then
				activeCarriedItems[player.UserId] = nil
				fireCarryState(player.UserId, nil, nil)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end

	print("[CarryingService] Initialized.")
end

return CarryingService
