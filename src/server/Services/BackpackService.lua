--!strict
--[[
	BackpackService
	Shows the inventory in Roblox's own Backpack and hotbar.

	Every item in PlayerData.Inventory (fossils, DNA, dinosaurs) is mirrored as a Tool
	in the player's Backpack, with attribute ItemUID. The inventory in PlayerData stays
	the source of truth: Tools are rebuilt from it whenever it changes, when data loads
	and after a respawn (Roblox empties the Backpack on respawn).

	Holding a Tool = carrying the item (CarryingService.bindTool). Tools cannot be dropped.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local BackpackService = {}

local DataService = nil
local InventoryService = nil
local CarryingService = nil

-------------------------------------------------------------------------
-- TOOL LOOK
-------------------------------------------------------------------------

--- Where the item goes next (shown as the hotbar tooltip).
local function nextStepText(item: Types.ItemData): string
	if item.ItemType == "Fossil" then
		return if item.IsCleaned then "Put it in your DNA Extractor" else "Clean it at your Cleaning Station"
	elseif item.ItemType == "DNA" then
		return "Put it in your Incubator"
	elseif item.ItemType == "Dinosaur" then
		return "Place it in one of your cages"
	end
	return ""
end

local function tooltipText(item: Types.ItemData): string
	local state = ""
	if item.ItemType == "Fossil" then
		state = if item.IsCleaned then string.format(" · Clean %d%%", item.Quality) else " · Dirty"
	end
	return string.format("%s%s — %s", item.Rarity, state, nextStepText(item))
end

--- Builds the Handle (what the player holds): the item's model from
--- ReplicatedStorage.Assets.Items[ConfigID] if there is one, otherwise a coloured block.
local function buildHandle(item: Types.ItemData): BasePart
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.8, 0.8, 0.8)
	handle.CanCollide = false
	handle.Massless = true
	handle.CastShadow = false
	handle.Material = Enum.Material.SmoothPlastic

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local items = if assets then assets:FindFirstChild("Items") else nil
	local custom = if items then items:FindFirstChild(item.ConfigID) else nil

	if custom and custom:IsA("Model") then
		handle.Transparency = 1
		local model = custom:Clone()
		model:PivotTo(handle.CFrame)
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
				part.CanCollide = false
				part.Massless = true
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = handle
				weld.Part1 = part
				weld.Parent = part
			end
		end
		model.Parent = handle
	else
		handle.Color = ItemUtils.getRarityColor(item)
	end
	return handle
end

local function createTool(player: Player, item: Types.ItemData): Tool
	local tool = Instance.new("Tool")
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.Grip = CFrame.new(0, 0, -0.6)
	tool:SetAttribute("ItemUID", item.ItemUID)
	buildHandle(item).Parent = tool
	CarryingService.bindTool(player, tool, item.ItemUID)
	return tool
end

local function updateTool(tool: Tool, item: Types.ItemData)
	tool.Name = ItemUtils.getDisplayName(item)
	tool.ToolTip = tooltipText(item)
	tool:SetAttribute("ItemType", item.ItemType)
	tool:SetAttribute("Rarity", item.Rarity)
end

-------------------------------------------------------------------------
-- SYNC
-------------------------------------------------------------------------

--- Puts a freshly obtained item straight into the player's hands, unless they are
--- already holding something (or are dead).
local function equipIfHandsEmpty(player: Player, itemUID: string)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not humanoid or humanoid.Health <= 0 then return end
	if character:FindFirstChildOfClass("Tool") or CarryingService.isCarrying(player.UserId) then return end
	CarryingService.setCarriedItem(player.UserId, itemUID)
end

--- Makes the player's item Tools match their inventory: adds missing ones (in inventory
--- order, so the hotbar follows it), updates names, removes Tools of items that are gone.
--- With autoEquip, a newly added item is put in the player's hands if they are empty.
function BackpackService.sync(player: Player, autoEquip: boolean?)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local data = DataService.getPlayerData(player.UserId)
	if not backpack or not data then return end

	local existing: { [string]: Tool } = {}
	for _, container in { backpack, player.Character } do
		if container then
			for _, child in container:GetChildren() do
				local uid = child:GetAttribute("ItemUID")
				if child:IsA("Tool") and typeof(uid) == "string" then
					if existing[uid] then
						child:Destroy() -- duplicate
					else
						existing[uid] = child
					end
				end
			end
		end
	end

	local newestUID: string? = nil
	for _, item in data.Inventory do
		local tool = existing[item.ItemUID]
		if tool then
			existing[item.ItemUID] = nil
			updateTool(tool, item)
		else
			local newTool = createTool(player, item)
			updateTool(newTool, item)
			newTool.Parent = backpack
			newestUID = item.ItemUID
		end
	end

	-- Whatever is left belongs to items no longer in the inventory.
	for _, tool in existing do
		tool:Destroy()
	end

	if autoEquip and newestUID then
		equipIfHandsEmpty(player, newestUID)
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function BackpackService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)

	InventoryService.onChanged(function(userId: number)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			BackpackService.sync(player, true)
		end
	end)

	DataService.onPlayerDataLoaded(function(userId: number)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			player:WaitForChild("Backpack", 10)
			BackpackService.sync(player)
		end
	end)

	-- Roblox empties the Backpack on respawn: rebuild it for the new character.
	local function watchPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			player:WaitForChild("Backpack", 10)
			task.defer(BackpackService.sync, player)
		end)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end

	print("[BackpackService] Initialized.")
end

return BackpackService
