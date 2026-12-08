--!strict
--[[
	ShopController
	The Tool Shop window. Opens from the shop's "Browse Tools" prompt and lists every
	shovel and brush with its price, level and stats. Buying and equipping are sent
	to the server (BuyEquipment / EquipItem), which checks money, level, ownership and
	that the player is at the shop. The window closes when the player walks away.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local ShopController = {}

local SHOP_PROMPT_NAME = "ShopPrompt"
local CLOSE_DISTANCE = 18 -- studs from the counter
local WIDTH, HEIGHT = 620, 440
local CARD_HEIGHT = 96

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local HUDController = nil
local InventoryUIController = nil
local SellController = nil
local window: UIKit.Window? = nil
local shopPart: BasePart? = nil
local busy = false

type Card = { Button: TextButton, Info: EquipmentConfig.EquipmentInfo }
local cards: { Card } = {}

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function notify(text: string, ok: boolean)
	if HUDController then
		HUDController.notify(text, if ok then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

local function statsText(info: EquipmentConfig.EquipmentInfo): string
	if info.Type == "Shovel" then
		return string.format("Dig speed x%.1f  ·  Luck +%d", info.SpeedMultiplier, info.LuckBonus)
	end
	return string.format("Clean speed x%.1f  ·  Quality %s", info.SpeedMultiplier, string.rep("★", info.Tier))
end

local function getRemote(name: string): RemoteFunction?
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	return if folder then folder:FindFirstChild(name) :: RemoteFunction? else nil
end

-------------------------------------------------------------------------
-- RENDERING
-------------------------------------------------------------------------

local function refreshCard(card: Card)
	local info = card.Info
	local button = card.Button
	if PlayerState.isEquipped(info.EquipmentID) then
		UIKit.setButton(button, "Equipped", UIKit.Colors.Disabled, false)
	elseif PlayerState.owns(info.EquipmentID) then
		UIKit.setButton(button, "Equip", UIKit.Colors.Equip, true)
	elseif PlayerState.Level < info.RequiredLevel then
		UIKit.setButton(button, "Level " .. info.RequiredLevel, UIKit.Colors.Disabled, false)
	elseif PlayerState.Money < info.Cost then
		UIKit.setButton(button, "$" .. info.Cost, UIKit.Colors.Disabled, false)
		button.TextColor3 = UIKit.Colors.Danger
	else
		UIKit.setButton(button, "Buy $" .. info.Cost, UIKit.Colors.Buy, true)
	end
end

local function refresh()
	if not window then return end
	window.HeaderRight.Text = "$" .. PlayerState.Money
	for _, card in cards do
		refreshCard(card)
	end
end

local function onCardAction(info: EquipmentConfig.EquipmentInfo)
	if busy then return end
	local buying = not PlayerState.owns(info.EquipmentID)
	if not buying and PlayerState.isEquipped(info.EquipmentID) then return end

	local remote = getRemote(if buying then "BuyEquipment" else "EquipItem")
	if not remote then return end

	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(info.EquipmentID)
	end)
	busy = false

	if not ok or typeof(result) ~= "table" then
		notify("The shop is busy, try again.", false)
		return
	end

	PlayerState.apply(result)
	if result.Success then
		notify(if buying then ("Bought " .. info.Name .. "!") else (info.Name .. " equipped"), true)
	else
		notify(tostring(result.Message), false)
	end
	refresh()
end

local function buildCard(parent: Instance, info: EquipmentConfig.EquipmentInfo, order: number)
	local card = Instance.new("Frame")
	card.Name = info.EquipmentID
	card.LayoutOrder = order
	card.Size = UDim2.new(1, 0, 0, CARD_HEIGHT)
	card.BackgroundColor3 = UIKit.Colors.Card
	card.BorderSizePixel = 0
	card.Parent = parent
	UIKit.corner(card, 8)

	local name = UIKit.label(card, info.Name, 15, UIKit.Colors.Text, Enum.Font.GothamBold)
	name.Position = UDim2.fromOffset(12, 8)
	name.Size = UDim2.new(1, -24, 0, 20)

	local stats = UIKit.label(card, statsText(info), 12, UIKit.Colors.Gold, Enum.Font.GothamMedium)
	stats.Position = UDim2.fromOffset(12, 30)
	stats.Size = UDim2.new(1, -24, 0, 16)

	local desc = UIKit.label(card, info.Description, 11, UIKit.Colors.SubText)
	desc.Position = UDim2.fromOffset(12, 50)
	desc.Size = UDim2.new(1, -134, 0, 38)
	desc.TextWrapped = true
	desc.TextTruncate = Enum.TextTruncate.None
	desc.TextYAlignment = Enum.TextYAlignment.Top

	local button = UIKit.button(card, "", UIKit.Colors.Buy)
	button.Name = "Action"
	button.Position = UDim2.new(1, -118, 1, -42)
	button.Size = UDim2.fromOffset(106, 32)
	button.Activated:Connect(function()
		if button.Active then
			onCardAction(info)
		end
	end)

	table.insert(cards, { Button = button, Info = info })
end

local function buildColumn(body: Instance, title: string, equipType: string, xScale: number)
	local column = Instance.new("Frame")
	column.Name = equipType .. "Column"
	column.BackgroundTransparency = 1
	column.Position = UDim2.new(xScale, if xScale > 0 then 6 else 0, 0, 26)
	column.Size = UDim2.new(0.5, -6, 1, -26)
	column.Parent = body

	local header = UIKit.label(column, title, 13, UIKit.Colors.SubText, Enum.Font.GothamBold)
	header.Size = UDim2.new(1, 0, 0, 20)

	local list = Instance.new("Frame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(0, 24)
	list.Size = UDim2.new(1, 0, 1, -24)
	list.Parent = column

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	for i, info in EquipmentConfig.getEquipmentByType(equipType) do
		buildCard(list, info, i)
	end
end

local function build()
	local w = UIKit.window(playerGui, "ToolShopGui", "TOOL SHOP", WIDTH, HEIGHT)
	window = w

	local tagline = UIKit.label(w.Body, "Better tools dig faster, find rarer fossils and clean them better.", 12, UIKit.Colors.SubText)
	tagline.Size = UDim2.new(1, 0, 0, 18)

	buildColumn(w.Body, "SHOVELS", "Shovel", 0)
	buildColumn(w.Body, "BRUSHES", "Brush", 0.5)

	w.Close.Activated:Connect(function()
		ShopController.close()
	end)
end

-------------------------------------------------------------------------
-- OPEN / CLOSE
-------------------------------------------------------------------------

function ShopController.isOpen(): boolean
	return window ~= nil and window.Gui.Enabled
end

function ShopController.close()
	if window then
		window.Gui.Enabled = false
	end
	shopPart = nil
end

function ShopController.open(part: BasePart)
	if not window then return end
	if InventoryUIController then
		InventoryUIController.close()
	end
	if SellController then
		SellController.close()
	end
	shopPart = part
	refresh()
	window.Gui.Enabled = true

	-- Close when the player walks away from the counter.
	task.spawn(function()
		while shopPart == part and window and window.Gui.Enabled do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not root or (root.Position - part.Position).Magnitude > CLOSE_DISTANCE then
				ShopController.close()
				break
			end
			task.wait(0.3)
		end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function ShopController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	InventoryUIController = require(script.Parent:WaitForChild("InventoryUIController"))
	SellController = require(script.Parent:WaitForChild("SellController"))

	PlayerState.start()
	build()
	PlayerState.Changed:Connect(refresh)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name ~= SHOP_PROMPT_NAME then return end
		local part = prompt.Parent
		if part and part:IsA("BasePart") then
			ShopController.open(part)
		end
	end)

	print("[ShopController] Initialized.")
end

return ShopController
