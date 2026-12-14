--!strict
--[[
	ShopService
	The public Tool Shop, where every player buys shovels and brushes.

	- The shop is any Workspace instance tagged "ToolShop". If the place has none,
	  a default shop is built near the spawn so the game always has one.
	- The shop's ProximityPrompts only open windows on the client:
	  "ShopPrompt" (E) the tool shop, "SellPrompt" (F) the fossil buyer.
	- Buying tools and selling fossils are only allowed next to a shop (checked on the server).
	  Equipping an owned tool works anywhere (from the inventory).
	- Prices, levels and ownership are checked by ProgressionService; fossil prices come
	  from ItemUtils.getSellPrice (the client shows the same price).

	RemoteFunctions (client → server), all return a ShopResult:
	  BuyEquipment(equipmentId)
	  EquipItem(equipmentId)
	  SellFossils({ itemUID })
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ShopService = {}

local SHOP_TAG = "ToolShop"
local SHOP_PROMPT_NAME = "ShopPrompt"
local SELL_PROMPT_NAME = "SellPrompt"
local MAX_SELL_BATCH = 200
local SHOP_REACH = 20 -- studs from the shop's pivot where buying is allowed

-- Where the default shop is built: east of the spawn, its counter facing the central path.
local DEFAULT_SHOP_CFRAME = CFrame.new(24, 0, 14) * CFrame.Angles(0, math.pi / 2, 0)

export type ShopResult = {
	Success: boolean,
	Message: string,
	Money: number?,
	Equipment: any?,
	Earned: number?,
}

-- Service dependencies
local DataService = nil
local ProgressionService = nil
local InventoryService = nil
local CarryingService = nil

-------------------------------------------------------------------------
-- DEFAULT SHOP BUILDER
-------------------------------------------------------------------------

local WOOD = Color3.fromRGB(120, 82, 52)
local WOOD_LIGHT = Color3.fromRGB(176, 132, 88)

local function makePart(parent: Instance, name: string, size: Vector3, localCFrame: CFrame, color: Color3, material: Enum.Material, canCollide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = DEFAULT_SHOP_CFRAME * localCFrame
	p.Color = color
	p.Material = material
	p.CanCollide = if canCollide == nil then true else canCollide
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function addShovelDisplay(parent: Instance, x: number, metal: Color3, material: Enum.Material)
	makePart(parent, "ShovelHandle", Vector3.new(0.25, 3.2, 0.25), CFrame.new(x, 4.3, 5), WOOD, Enum.Material.Wood, false)
	makePart(parent, "ShovelBlade", Vector3.new(1, 1.3, 0.15), CFrame.new(x, 2.3, 5), metal, material, false)
end

local function addBrushDisplay(parent: Instance, x: number, head: Color3, material: Enum.Material)
	makePart(parent, "BrushHandle", Vector3.new(0.22, 1.8, 0.22), CFrame.new(x, 4, 5), WOOD_LIGHT, Enum.Material.Wood, false)
	makePart(parent, "BrushHead", Vector3.new(1.1, 0.5, 0.35), CFrame.new(x, 2.9, 5), head, material, false)
	makePart(parent, "BrushBristles", Vector3.new(1, 0.4, 0.3), CFrame.new(x, 2.45, 5), Color3.fromRGB(235, 225, 200), Enum.Material.Fabric, false)
end

local function buildDefaultShop(): Model
	local shop = Instance.new("Model")
	shop.Name = "ToolShop"

	-- Floor, walls and roof (local -Z is the open front)
	makePart(shop, "Floor", Vector3.new(16, 0.4, 12), CFrame.new(0, 0.2, 0), WOOD_LIGHT, Enum.Material.WoodPlanks)
	makePart(shop, "BackWall", Vector3.new(16, 9, 0.8), CFrame.new(0, 4.5, 5.6), WOOD, Enum.Material.WoodPlanks)
	makePart(shop, "LeftWall", Vector3.new(0.8, 9, 12), CFrame.new(-7.6, 4.5, 0), WOOD, Enum.Material.WoodPlanks)
	makePart(shop, "RightWall", Vector3.new(0.8, 9, 12), CFrame.new(7.6, 4.5, 0), WOOD, Enum.Material.WoodPlanks)
	makePart(shop, "Roof", Vector3.new(18, 0.8, 14), CFrame.new(0, 9.4, -0.5), Color3.fromRGB(150, 45, 40), Enum.Material.Slate)

	-- Striped awning over the front
	local segments = 6
	local width = 16 / segments
	for i = 0, segments - 1 do
		local color = if i % 2 == 0 then Color3.fromRGB(205, 60, 50) else Color3.fromRGB(245, 240, 225)
		makePart(shop, "Awning", Vector3.new(width, 1.2, 0.3), CFrame.new(-8 + width * (i + 0.5), 8.4, -7.3), color, Enum.Material.Fabric, false)
	end

	-- Counter (the prompt lives on its top)
	makePart(shop, "Counter", Vector3.new(12, 3, 1.6), CFrame.new(0, 1.5, -3.5), WOOD, Enum.Material.WoodPlanks)
	local counterTop = makePart(shop, "CounterTop", Vector3.new(12.6, 0.3, 2), CFrame.new(0, 3.15, -3.5), WOOD_LIGHT, Enum.Material.Wood)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = SHOP_PROMPT_NAME
	prompt.ActionText = "Browse Tools"
	prompt.ObjectText = "Tool Shop"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = counterTop

	local sellPrompt = Instance.new("ProximityPrompt")
	sellPrompt.Name = SELL_PROMPT_NAME
	sellPrompt.ActionText = "Sell Fossils"
	sellPrompt.ObjectText = "Fossil Buyer"
	sellPrompt.KeyboardKeyCode = Enum.KeyCode.F
	sellPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	sellPrompt.HoldDuration = 0
	sellPrompt.MaxActivationDistance = 10
	sellPrompt.RequiresLineOfSight = false
	sellPrompt.Parent = counterTop

	-- "We buy fossils" board on the counter front
	local sellBoard = makePart(shop, "SellBoard", Vector3.new(4.4, 1.4, 0.2), CFrame.new(3.6, 1.6, -4.4), Color3.fromRGB(40, 32, 26), Enum.Material.Wood, false)
	local sellGui = Instance.new("SurfaceGui")
	sellGui.Face = Enum.NormalId.Front
	sellGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sellGui.PixelsPerStud = 50
	sellGui.LightInfluence = 0
	sellGui.Parent = sellBoard
	local sellText = Instance.new("TextLabel")
	sellText.BackgroundTransparency = 1
	sellText.Size = UDim2.fromScale(1, 1)
	sellText.Font = Enum.Font.FredokaOne
	sellText.TextScaled = true
	sellText.TextColor3 = Color3.fromRGB(120, 230, 130)
	sellText.Text = "WE BUY FOSSILS"
	sellText.Parent = sellGui

	-- Tools on the back wall: shovels on the left, brushes on the right (by tier)
	addShovelDisplay(shop, -6.4, Color3.fromRGB(130, 130, 130), Enum.Material.Metal)
	addShovelDisplay(shop, -4.9, Color3.fromRGB(205, 210, 220), Enum.Material.DiamondPlate)
	addShovelDisplay(shop, -3.4, Color3.fromRGB(255, 196, 50), Enum.Material.Foil)
	addShovelDisplay(shop, -1.9, Color3.fromRGB(35, 25, 45), Enum.Material.Glass)
	addBrushDisplay(shop, 1.9, Color3.fromRGB(110, 75, 45), Enum.Material.Wood)
	addBrushDisplay(shop, 3.4, Color3.fromRGB(70, 120, 200), Enum.Material.SmoothPlastic)
	addBrushDisplay(shop, 4.9, Color3.fromRGB(120, 225, 255), Enum.Material.Glass)
	addBrushDisplay(shop, 6.4, Color3.fromRGB(235, 140, 30), Enum.Material.Glass)

	-- Sign above the awning
	local sign = makePart(shop, "Sign", Vector3.new(12, 2.6, 0.4), CFrame.new(0, 11.2, -5.5), Color3.fromRGB(40, 32, 26), Enum.Material.Wood, false)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Parent = sign

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0.62, 0)
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 210, 90)
	title.Text = "TOOL SHOP"
	title.Parent = gui

	local subtitle = Instance.new("TextLabel")
	subtitle.BackgroundTransparency = 1
	subtitle.Position = UDim2.new(0, 0, 0.6, 0)
	subtitle.Size = UDim2.new(1, 0, 0.34, 0)
	subtitle.Font = Enum.Font.GothamBold
	subtitle.TextScaled = true
	subtitle.TextColor3 = Color3.fromRGB(245, 240, 225)
	subtitle.Text = "Shovels & Brushes"
	subtitle.Parent = gui

	-- Path from the central walkway to the counter
	local path = Instance.new("Part")
	path.Name = "ShopPath"
	path.Anchored = true
	path.Size = Vector3.new(16, 0.15, 4)
	path.Position = Vector3.new(10, 0.08, 14)
	path.Color = Color3.fromRGB(239, 223, 192)
	path.Material = Enum.Material.Cobblestone
	path.Parent = shop

	shop.WorldPivot = DEFAULT_SHOP_CFRAME
	CollectionService:AddTag(shop, SHOP_TAG)
	shop.Parent = workspace
	return shop
end

-------------------------------------------------------------------------
-- PUBLIC API
-------------------------------------------------------------------------

--- Returns every shop in the world.
function ShopService.getShops(): { Instance }
	local shops = {}
	for _, shop in CollectionService:GetTagged(SHOP_TAG) do
		if shop:IsDescendantOf(workspace) then
			table.insert(shops, shop)
		end
	end
	return shops
end

--- True if a world position is close enough to a shop to buy there.
function ShopService.isNearShop(position: Vector3): boolean
	for _, shop in ShopService.getShops() do
		local pivot = if shop:IsA("PVInstance") then shop:GetPivot().Position else nil
		if pivot and (pivot - position).Magnitude <= SHOP_REACH then
			return true
		end
	end
	return false
end

--- True if the player is standing at a shop. Server-side callers without a Player
--- instance (tests) count as at the shop.
local function isPlayerAtShop(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	if not player then return true end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	return root ~= nil and ShopService.isNearShop(root.Position)
end

--- Buys a tool (only at the shop).
function ShopService.buy(userId: number, equipmentId: string): (boolean, string)
	if not isPlayerAtShop(userId) then
		return false, "Visit the Tool Shop to buy tools"
	end

	local success, message = ProgressionService.buyEquipment(userId, equipmentId)
	return success, message or ""
end

--- Sells fossils from the inventory (only at the shop). A carried fossil is put down first.
-- Starred fossils and anything that is not a fossil are skipped and kept.
-- Returns success, message, money earned.
function ShopService.sell(userId: number, itemUIDs: { string }): (boolean, string, number)
	if not isPlayerAtShop(userId) then
		return false, "Visit the Tool Shop to sell fossils", 0
	end

	local earned, sold = 0, 0
	for _, uid in itemUIDs do
		local item = InventoryService.getItem(userId, uid)
		if item and item.ItemType == "Fossil" and not item.Favorite then
			if CarryingService.getCarriedUID(userId) == uid then
				CarryingService.clearCarriedItem(userId)
			end
			local success, amount = ProgressionService.sellFossil(userId, uid)
			if success and typeof(amount) == "number" then
				earned += amount
				sold += 1
			end
		end
	end

	if sold == 0 then
		return false, "No fossils to sell", 0
	end
	return true, string.format("Sold %d fossil%s for $%d", sold, if sold == 1 then "" else "s", earned), earned
end

--- Equips an owned tool (allowed anywhere).
function ShopService.equip(userId: number, equipmentId: string): (boolean, string)
	local success, message = ProgressionService.equipItem(userId, equipmentId)
	return success, message or ""
end

local function makeResult(userId: number, success: boolean, message: string): ShopResult
	local data = DataService.getPlayerData(userId)
	return {
		Success = success,
		Message = message,
		Money = if data then data.Money else nil,
		Equipment = if data then data.Equipment else nil,
	}
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function ShopService.init()
	DataService = require(ServerScriptService.Services.DataService)
	ProgressionService = require(ServerScriptService.Services.ProgressionService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)

	if #ShopService.getShops() == 0 then
		buildDefaultShop()
		print("[ShopService] No ToolShop in the place; built the default shop.")
	end

	local remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10) :: Folder?
	if remoteFunctions then
		local buyRemote = remoteFunctions:WaitForChild("BuyEquipment", 5) :: RemoteFunction?
		local equipRemote = remoteFunctions:WaitForChild("EquipItem", 5) :: RemoteFunction?

		if buyRemote then
			buyRemote.OnServerInvoke = function(player: Player, equipmentId: any): ShopResult
				if typeof(equipmentId) ~= "string" then
					return makeResult(player.UserId, false, "Invalid tool")
				end
				local success, message = ShopService.buy(player.UserId, equipmentId)
				return makeResult(player.UserId, success, message)
			end
		end

		local sellRemote = remoteFunctions:WaitForChild("SellFossils", 5) :: RemoteFunction?
		if sellRemote then
			sellRemote.OnServerInvoke = function(player: Player, itemUIDs: any): ShopResult
				if typeof(itemUIDs) ~= "table" or #itemUIDs > MAX_SELL_BATCH then
					return makeResult(player.UserId, false, "Invalid request")
				end
				local uids: { string } = {}
				for _, uid in itemUIDs do
					if typeof(uid) == "string" then
						table.insert(uids, uid)
					end
				end
				local success, message, earned = ShopService.sell(player.UserId, uids)
				local result = makeResult(player.UserId, success, message)
				result.Earned = earned
				return result
			end
		end

		-- the Fossil Buyer's star
		local favoriteRemote =remoteFunctions:WaitForChild("SetFossilFavorite", 5) :: RemoteFunction?
		if favoriteRemote then
			favoriteRemote.OnServerInvoke = function(player: Player, itemUID: any, favorite: any): ShopResult
				if typeof(itemUID) ~= "string" or typeof(favorite) ~= "boolean" then
					return makeResult(player.UserId, false, "Invalid request")
				end
				local success = InventoryService.setFavorite(player.UserId, itemUID, favorite)
				return makeResult(player.UserId, success, if success then "" else "Fossil not found")
			end
		end

		if equipRemote then
			equipRemote.OnServerInvoke = function(player: Player, equipmentId: any): ShopResult
				if typeof(equipmentId) ~= "string" then
					return makeResult(player.UserId, false, "Invalid tool")
				end
				local success, message = ShopService.equip(player.UserId, equipmentId)
				return makeResult(player.UserId, success, message)
			end
		end
	end

	print("[ShopService] Initialized.")
end

return ShopService
