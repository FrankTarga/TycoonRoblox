--!strict
--[[
	BackpackService
	Shows the inventory in Roblox's own Backpack and hotbar.

	Every item in PlayerData.Inventory (fossils, eggs, dinosaurs) is mirrored as a Tool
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
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local FossilAssets = require(ReplicatedStorage.Modules.FossilAssets)

local BackpackService = {}

local HELD_FOSSIL_LENGTH = 1.5 -- studs: fossils are scaled to this size in the hand

--- Hotbar picture of an item: the species icon for dinosaurs (when one is set).
local function iconOf(item: Types.ItemData): string
	if item.ItemType == "Dinosaur" and item.DinosaurID then
		local info = DinosaurConfig.getDinosaur(item.DinosaurID)
		if info and info.Icon ~= "" and info.Icon ~= "rbxassetid://0" then
			return info.Icon
		end
	end
	return ""
end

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
	elseif item.ItemType == "Egg" then
		return "Place it in your cage to hatch"
	elseif item.ItemType == "Dinosaur" then
		return "Place it in your cage"
	end
	return ""
end

local function tooltipText(item: Types.ItemData): string
	local state = ""
	if item.ItemType == "Fossil" then
		state = if item.IsCleaned then string.format(" · Clean %d%%", item.Quality) else " · Dirty"
	end
	-- size / skin and their combined multiplier: "Rare · Colossal Ouro ×12.5 · Dirty — …"
	local variant = ""
	local prefix = ItemUtils.getVariantPrefix(item)
	if prefix ~= "" then
		variant = string.format(" · %s ×%s", prefix, (string.gsub(string.format("%.2f", VariantConfig.getMultiplier(item)), "%.?0+$", "")))
	end
	local income = ""
	if item.ItemType == "Dinosaur" then
		income = " · " .. ItemUtils.formatIncomePerSecond(ItemUtils.getDinosaurIncomePerSecond(item))
	elseif item.ItemType == "Egg" and typeof(item.HatchSeconds) == "number" then
		local s = math.floor(item.HatchSeconds)
		income = string.format(" · hatches in %s", if s >= 60 then string.format("%dm %02ds", s // 60, s % 60) else s .. "s")
	end
	return string.format("%s%s%s%s — %s", item.Rarity, variant, state, income, nextStepText(item))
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
	-- a dinosaur is held as a small copy of its species model
	local dinoModel = if item.ItemType == "Dinosaur" and item.DinosaurID then DinoModels.clone(item.DinosaurID, 2.6) else nil
	if dinoModel then
		VisualUtils.applyItemVariants(dinoModel, item) -- size scale + skin finish
	end
	-- a fossil is held as its bone: under its crusts until it is cleaned
	local fossilModel: Model? = nil
	if item.ItemType == "Fossil" then
		fossilModel = if item.IsCleaned then FossilAssets.getCleanFossil(item.ConfigID) else FossilAssets.getDirtyFossil(item.ConfigID, item.Rarity)
		local length = fossilModel and fossilModel:GetAttribute("Length")
		if fossilModel and fossilModel.PrimaryPart and typeof(length) == "number" and length > 0 then
			fossilModel:ScaleTo(HELD_FOSSIL_LENGTH / length)
		end
		if fossilModel then
			VisualUtils.applyItemVariants(fossilModel, item) -- size scale + skin finish (crusts keep their dirt)
		end
	end

	-- an egg is held as a small copy of its egg (size model + skin finish, EggVisuals)
	local eggModel: Model? = nil
	if item.ItemType == "Egg" then
		local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
		eggModel = require(ReplicatedStorage.Modules.EggVisuals).build(item, HatchConfig.HeldScale)
	end

	if dinoModel or fossilModel or eggModel or (custom and custom:IsA("Model")) then
		handle.Transparency = 1
		local model = dinoModel or fossilModel or eggModel or (custom :: Model):Clone()
		if eggModel then
			-- centred on the hand (the egg's pivot is its bottom)
			local _, box = eggModel:GetBoundingBox()
			model:PivotTo(handle.CFrame * CFrame.new(0, -box.Y / 2, 0))
		else
			model:PivotTo(if dinoModel then handle.CFrame * CFrame.new(0, -0.4, 0) else handle.CFrame)
		end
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
	tool.TextureId = iconOf(item)
	tool:SetAttribute("ItemType", item.ItemType)
	tool:SetAttribute("Rarity", item.Rarity)
	tool:SetAttribute("IsCleaned", item.IsCleaned == true)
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
		-- A fossil that was just cleaned: rebuild its Tool so the hand shows the clean bone
		-- (and keep holding it if it was held).
		if tool and item.ItemType == "Fossil" and tool:GetAttribute("IsCleaned") ~= (item.IsCleaned == true) then
			local wasHeld = tool.Parent == player.Character
			existing[item.ItemUID] = nil
			tool:Destroy()
			local fresh = createTool(player, item)
			updateTool(fresh, item)
			fresh.Parent = backpack
			if wasHeld then
				task.defer(CarryingService.setCarriedItem, player.UserId, item.ItemUID)
			end
			tool = nil
		elseif tool then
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
