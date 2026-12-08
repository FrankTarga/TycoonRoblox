--!strict
--[[
	InventoryUIController
	The Inventory window and the "Carrying" bar.

	- Inventory button (top-left) or [G] opens the window.
	- Tabs: All, Fossils, DNA, Dinosaurs, Tools.
	- Clicking an item carries it (the server attaches it to the hand); clicking
	  the carried item again puts it away. Each item says where it goes next.
	- Tools tab equips owned shovels and brushes.
	- The Carrying bar (bottom) shows the carried item, the next step, and a
	  "Put away" button ([Q]).

	Carrying, equipping and inventory contents are all decided by the server.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local InventoryUIController = {}

local TOGGLE_KEY = Enum.KeyCode.G
local PUT_AWAY_KEY = Enum.KeyCode.Q
local WIDTH, HEIGHT = 620, 450
local TABS = { "All", "Fossils", "DNA", "Dinosaurs", "Tools" }
local TYPE_FOR_TAB = { Fossils = "Fossil", DNA = "DNA", Dinosaurs = "Dinosaur" }
local TYPE_ORDER = { Fossil = 1, DNA = 2, Dinosaur = 3 }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local CarryController = nil
local HUDController = nil
local ShopController = nil
local SellController = nil

local window: UIKit.Window? = nil
local grid: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local tabButtons: { [string]: TextButton } = {}
local currentTab = "All"

local carryBar: Frame? = nil
local carryTitle: TextLabel? = nil
local carryHint: TextLabel? = nil
local carryStripe: Frame? = nil

-------------------------------------------------------------------------
-- ITEM TEXT
-------------------------------------------------------------------------

--- Short "where does this go next" text for a card, and a longer one for the Carrying bar.
local function nextStep(item: Types.ItemData): (string, string)
	if item.ItemType == "Fossil" then
		if item.IsCleaned then
			return "→ DNA Extractor", "Put it in your DNA Extractor"
		end
		return "→ Cleaning Station", "Clean it at your Cleaning Station"
	elseif item.ItemType == "DNA" then
		return "→ Incubator", "Put it in your Incubator"
	elseif item.ItemType == "Dinosaur" then
		return "→ Cage", "Place it in one of your cages"
	end
	return "", ""
end

local function detailText(item: Types.ItemData): string
	local parts = { item.Rarity }
	if item.ItemType == "Fossil" then
		table.insert(parts, if item.IsCleaned then "Clean" else "Dirty")
	end
	if item.IsCleaned or item.ItemType ~= "Fossil" then
		table.insert(parts, string.format("Quality %d%%", item.Quality))
	end
	return table.concat(parts, " · ")
end

-------------------------------------------------------------------------
-- CARRYING BAR
-------------------------------------------------------------------------

local function refreshCarryBar()
	if not carryBar or not carryTitle or not carryHint or not carryStripe then return end
	local item = if CarryController then CarryController.getCarriedItem() else nil
	if not item then
		carryBar.Visible = false
		return
	end
	local _, hint = nextStep(item)
	carryTitle.Text = "Carrying: " .. ItemUtils.getDisplayName(item)
	carryTitle.TextColor3 = ItemUtils.getRarityColor(item)
	carryHint.Text = hint
	carryStripe.BackgroundColor3 = ItemUtils.getRarityColor(item)
	carryBar.Visible = true
end

local function buildCarryBar(gui: ScreenGui)
	local bar = Instance.new("Frame")
	bar.Name = "CarryBar"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -24)
	bar.Size = UDim2.fromOffset(440, 58)
	bar.BackgroundColor3 = UIKit.Colors.Panel
	bar.BackgroundTransparency = 0.1
	bar.BorderSizePixel = 0
	bar.Visible = false
	bar.Parent = gui
	UIKit.corner(bar, 10)
	UIKit.stroke(bar)

	local stripe = Instance.new("Frame")
	stripe.Name = "RarityStripe"
	stripe.Position = UDim2.fromOffset(8, 8)
	stripe.Size = UDim2.new(0, 6, 1, -16)
	stripe.BorderSizePixel = 0
	stripe.Parent = bar
	UIKit.corner(stripe, 3)

	local title = UIKit.label(bar, "", 15, UIKit.Colors.Text, Enum.Font.GothamBold)
	title.Position = UDim2.fromOffset(22, 8)
	title.Size = UDim2.new(1, -150, 0, 22)

	local hint = UIKit.label(bar, "", 12, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	hint.Position = UDim2.fromOffset(22, 30)
	hint.Size = UDim2.new(1, -150, 0, 18)

	local putAway = UIKit.button(bar, "Put away [Q]", UIKit.Colors.Disabled)
	putAway.Name = "PutAway"
	putAway.Position = UDim2.new(1, -122, 0.5, -16)
	putAway.Size = UDim2.fromOffset(112, 32)
	putAway.Activated:Connect(function()
		if CarryController then
			CarryController.dropItem()
		end
	end)

	carryBar, carryTitle, carryHint, carryStripe = bar, title, hint, stripe
end

-------------------------------------------------------------------------
-- INVENTORY WINDOW
-------------------------------------------------------------------------

local function clearGrid()
	if not grid then return end
	for _, child in grid:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function makeCard(order: number, highlighted: boolean, accent: Color3): TextButton
	local card = Instance.new("TextButton")
	card.Text = ""
	card.AutoButtonColor = true
	card.LayoutOrder = order
	card.BackgroundColor3 = if highlighted then UIKit.Colors.CardHighlight else UIKit.Colors.Card
	card.BorderSizePixel = 0
	card.Parent = grid
	UIKit.corner(card, 8)
	UIKit.stroke(card, accent, if highlighted then 2.5 else 1.5)
	return card
end

local function addCardText(card: Instance, title: string, titleColor: Color3, line1: string, line2: string)
	local name = UIKit.label(card, title, 13, titleColor, Enum.Font.GothamBold)
	name.Position = UDim2.fromOffset(8, 6)
	name.Size = UDim2.new(1, -16, 0, 32)
	name.TextWrapped = true
	name.TextTruncate = Enum.TextTruncate.None
	name.TextYAlignment = Enum.TextYAlignment.Top

	local l1 = UIKit.label(card, line1, 11, UIKit.Colors.SubText)
	l1.Position = UDim2.fromOffset(8, 40)
	l1.Size = UDim2.new(1, -16, 0, 14)

	local l2 = UIKit.label(card, line2, 11, UIKit.Colors.Gold, Enum.Font.GothamMedium)
	l2.Position = UDim2.fromOffset(8, 56)
	l2.Size = UDim2.new(1, -16, 0, 14)
end

local function addCardFooter(card: Instance, text: string, color: Color3)
	local footer = UIKit.label(card, text, 12, UIKit.Colors.Text, Enum.Font.GothamBold)
	footer.BackgroundTransparency = 0
	footer.BackgroundColor3 = color
	footer.TextXAlignment = Enum.TextXAlignment.Center
	footer.Position = UDim2.new(0, 8, 1, -30)
	footer.Size = UDim2.new(1, -16, 0, 24)
	UIKit.corner(footer, 6)
end

local function renderItems()
	local items = if InventoryController then InventoryController.getInventory() else {}
	local wantedType = TYPE_FOR_TAB[currentTab]
	local carriedUID = if CarryController then CarryController.getCarriedUID() else nil

	local shown = {}
	for _, item in items do
		if not wantedType or item.ItemType == wantedType then
			table.insert(shown, item)
		end
	end
	table.sort(shown, function(a, b)
		local ta, tb = TYPE_ORDER[a.ItemType] or 9, TYPE_ORDER[b.ItemType] or 9
		if ta ~= tb then return ta < tb end
		return (a.ObtainedAt or 0) > (b.ObtainedAt or 0)
	end)

	for i, item in shown do
		local carried = item.ItemUID == carriedUID
		local rarityColor = ItemUtils.getRarityColor(item)
		local card = makeCard(i, carried, rarityColor)
		card.Name = item.ItemUID
		local short = nextStep(item)
		addCardText(card, ItemUtils.getDisplayName(item), rarityColor, detailText(item), short)
		addCardFooter(card, if carried then "Carrying ✓" else "Carry", if carried then UIKit.Colors.Buy else UIKit.Colors.Disabled)
		card.Activated:Connect(function()
			if InventoryController then
				InventoryController.selectItem(item.ItemUID)
			end
		end)
	end

	if emptyLabel then
		emptyLabel.Visible = #shown == 0
		emptyLabel.Text = if #items == 0
			then "No items yet. Dig at an excavation site to find fossils!"
			else "Nothing here yet."
	end
	if window then
		window.HeaderRight.Text = string.format("%d item%s", #items, if #items == 1 then "" else "s")
	end
end

local function equip(info: EquipmentConfig.EquipmentInfo)
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild("EquipItem") :: RemoteFunction? else nil
	if not remote then return end
	local ok, result = pcall(function()
		return remote:InvokeServer(info.EquipmentID)
	end)
	if ok and typeof(result) == "table" then
		PlayerState.apply(result)
		if HUDController then
			if result.Success then
				HUDController.notify(info.Name .. " equipped", UIKit.Colors.Money)
			else
				HUDController.notify(tostring(result.Message), UIKit.Colors.Danger)
			end
		end
	end
end

local function renderTools()
	local order = 0
	for _, equipType in { "Shovel", "Brush" } do
		for _, info in EquipmentConfig.getEquipmentByType(equipType) do
			if PlayerState.owns(info.EquipmentID) then
				order += 1
				local equipped = PlayerState.isEquipped(info.EquipmentID)
				local card = makeCard(order, equipped, if equipped then UIKit.Colors.Buy else UIKit.Colors.Stroke)
				card.Name = info.EquipmentID
				addCardText(card, info.Name, UIKit.Colors.Text,
					string.format("%s · Tier %d", info.Type, info.Tier),
					string.format("Speed x%.1f", info.SpeedMultiplier))
				addCardFooter(card, if equipped then "Equipped ✓" else "Equip", if equipped then UIKit.Colors.Buy else UIKit.Colors.Equip)
				card.Activated:Connect(function()
					if not PlayerState.isEquipped(info.EquipmentID) then
						equip(info)
					end
				end)
			end
		end
	end

	-- Hint card pointing to the shop
	order += 1
	local hint = makeCard(order, false, UIKit.Colors.Gold)
	hint.AutoButtonColor = false
	addCardText(hint, "Want better tools?", UIKit.Colors.Gold, "Visit the Tool Shop", "next to the spawn")

	if emptyLabel then
		emptyLabel.Visible = false
	end
	if window then
		window.HeaderRight.Text = "$" .. PlayerState.Money
	end
end

local function render()
	if not window or not window.Gui.Enabled then return end
	clearGrid()
	for name, button in tabButtons do
		button.BackgroundColor3 = if name == currentTab then UIKit.Colors.Equip else UIKit.Colors.Card
	end
	if currentTab == "Tools" then
		renderTools()
	else
		renderItems()
	end
end

local function buildWindow()
	local w = UIKit.window(playerGui, "InventoryGui", "INVENTORY", WIDTH, HEIGHT)
	window = w
	w.HeaderRight.TextColor3 = UIKit.Colors.SubText

	local tabs = Instance.new("Frame")
	tabs.Name = "Tabs"
	tabs.BackgroundTransparency = 1
	tabs.Size = UDim2.new(1, 0, 0, 30)
	tabs.Parent = w.Body

	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabs

	for i, name in TABS do
		local b = UIKit.button(tabs, name, UIKit.Colors.Card)
		b.Name = name
		b.LayoutOrder = i
		b.Size = UDim2.fromOffset(100, 30)
		b.Activated:Connect(function()
			currentTab = name
			render()
		end)
		tabButtons[name] = b
	end

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Items"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 40)
	scroll.Size = UDim2.new(1, 0, 1, -40)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.Parent = w.Body
	grid = scroll

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 3)
	padding.PaddingLeft = UDim.new(0, 3)
	padding.Parent = scroll

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(136, 112)
	gridLayout.CellPadding = UDim2.fromOffset(8, 8)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = scroll

	local empty = UIKit.label(w.Body, "", 14, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	empty.Name = "Empty"
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.Position = UDim2.fromOffset(0, 120)
	empty.Size = UDim2.new(1, 0, 0, 30)
	empty.Visible = false
	emptyLabel = empty

	w.Close.Activated:Connect(function()
		InventoryUIController.close()
	end)

	return w
end

local function buildToggleButton(gui: ScreenGui)
	-- Sits under the HUD stats panel (top-left).
	local toggle = UIKit.button(gui, "Inventory  [G]", UIKit.Colors.Panel)
	toggle.Name = "InventoryButton"
	toggle.Position = UDim2.fromOffset(16, 134)
	toggle.Size = UDim2.fromOffset(240, 36)
	toggle.TextSize = 15
	toggle.BackgroundTransparency = 0.15
	UIKit.stroke(toggle)
	toggle.Activated:Connect(function()
		InventoryUIController.toggle()
	end)
end

-------------------------------------------------------------------------
-- OPEN / CLOSE
-------------------------------------------------------------------------

function InventoryUIController.isOpen(): boolean
	return window ~= nil and window.Gui.Enabled
end

function InventoryUIController.open()
	if not window then return end
	if ShopController then
		ShopController.close()
	end
	if SellController then
		SellController.close()
	end
	window.Gui.Enabled = true
	render()
end

function InventoryUIController.close()
	if window then
		window.Gui.Enabled = false
	end
end

function InventoryUIController.toggle()
	if InventoryUIController.isOpen() then
		InventoryUIController.close()
	else
		InventoryUIController.open()
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function InventoryUIController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	CarryController = require(script.Parent:WaitForChild("CarryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	ShopController = require(script.Parent:WaitForChild("ShopController"))
	SellController = require(script.Parent:WaitForChild("SellController"))

	PlayerState.start()

	-- Always-visible parts (toggle button, carrying bar)
	local hudGui = Instance.new("ScreenGui")
	hudGui.Name = "InventoryHUD"
	hudGui.ResetOnSpawn = false
	hudGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	hudGui.Parent = playerGui
	buildToggleButton(hudGui)
	buildCarryBar(hudGui)

	buildWindow()

	InventoryController.InventoryChanged:Connect(render)
	CarryController.CarriedItemChanged:Connect(function()
		refreshCarryBar()
		render()
	end)
	PlayerState.Changed:Connect(function()
		if currentTab == "Tools" then
			render()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then return end
		if input.KeyCode == TOGGLE_KEY then
			InventoryUIController.toggle()
		elseif input.KeyCode == PUT_AWAY_KEY and CarryController.isCarrying() then
			CarryController.dropItem()
		end
	end)

	refreshCarryBar()
	print("[InventoryUIController] Initialized.")
end

return InventoryUIController
