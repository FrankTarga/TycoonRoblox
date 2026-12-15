--!strict
--[[
	BackpackController
	The inventory window ("🎒 Backpack"), a sorted view, and the game's own hotbar (it
	replaces Roblox's, which wrote long names): the first HOTBAR_SLOTS items as squares
	with a picture and the rarity colour, keys 1-9 and gamepad L1/R1, "+N" for the rest.

	  - A Backpack button in the left side column (with the item count) and the B key open it.
	  - Three tabs: 🦴 Fossils, 🦖 Dinosaurs, 🥚 Eggs, each with its count. Cards are sorted
	    by rarity (best first), then size/skin; dirty fossils show "DIRTY", clean ones "CLEAN".
	  - Clicking a card holds that item (RequestCarryItem, through CarryController);
	    clicking the held item again puts it away. The held card has a green outline.

	The items are Tools in the player's Backpack (BackpackService on the server). Holding
	goes through CarryingService.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local BackpackController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local BROWN = Color3.fromRGB(196, 128, 58) -- backpack button
local HELD = Color3.fromRGB(90, 235, 110)

type Tab = { Id: string, Icon: string, Name: string, Empty: string }
local TABS: { Tab } = {
	{ Id = "Fossil", Icon = "🦴", Name = "Fossils", Empty = "No fossils yet. Dig the dirt mounds in an excavation zone!" },
	{ Id = "Dinosaur", Icon = "🦖", Name = "Dinosaurs", Empty = "No dinosaurs yet. Hatch eggs in your cage!" },
	{ Id = "Egg", Icon = "🥚", Name = "Eggs", Empty = "No eggs yet. Put a clean fossil in your DNA Extractor!" },
}

local InventoryController = nil
local CarryController = nil

local window: UIKit.Window? = nil
local grid: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local tabButtons: { [string]: TextButton } = {}
local countBadge: TextLabel? = nil
local currentTab = "Fossil"

local HOTBAR_SLOTS = 9
local SLOT = 64
local hotbar: Frame? = nil

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function rarityOrder(item: any): number
	local info = RarityConfig.getRarity(item.Rarity)
	return if info then info.Order else 0
end

--- Best first: what it earns, then rarity, skin, size and name.
local function sortItems(items: { any })
	table.sort(items, function(a, b)
		local ia, ib = ItemUtils.getPotentialIncomePerSecond(a), ItemUtils.getPotentialIncomePerSecond(b)
		if ia ~= ib then return ia > ib end
		local ra, rb = rarityOrder(a), rarityOrder(b)
		if ra ~= rb then return ra > rb end
		local sa, sb = VariantConfig.getSkin(a.SkinTier).Order, VariantConfig.getSkin(b.SkinTier).Order
		if sa ~= sb then return sa > sb end
		local za, zb = VariantConfig.getSize(a.SizeTier).Order, VariantConfig.getSize(b.SizeTier).Order
		if za ~= zb then return za > zb end
		return ItemUtils.getDisplayName(a) < ItemUtils.getDisplayName(b)
	end)
end

local function speciesIcon(item: any): string?
	local id = if item.ItemType == "Dinosaur" then item.ConfigID else item.DinosaurID
	local info = id and DinosaurConfig.getDinosaur(id)
	if info and info.Icon and info.Icon ~= "" and info.Icon ~= "rbxassetid://0" then
		return info.Icon
	end
	return nil
end

local function itemsOf(kind: string): { any }
	if not InventoryController then return {} end
	if kind == "Fossil" then return InventoryController.getFossils() end
	if kind == "Dinosaur" then return InventoryController.getDinosaurs() end
	return InventoryController.getEggs()
end

--- Fossils and eggs show their species' picture too, with a small kind mark.
local DIRTY_TINT = Color3.fromRGB(165, 130, 95)
local BADGES = { Fossil = "🦴", Egg = "🥚" }

local function speciesPicture(parent: Instance, item: any, image: string): ImageLabel
	local pic = Instance.new("ImageLabel")
	pic.BackgroundTransparency = 1
	pic.Image = image
	pic.ScaleType = Enum.ScaleType.Fit
	if item.ItemType == "Fossil" and not item.IsCleaned then
		pic.ImageColor3 = DIRTY_TINT
	end
	pic.Parent = parent
	local mark = BADGES[item.ItemType]
	if mark then
		local badge = UIKit.label(pic, mark, 14, UIKit.Colors.Text, Enum.Font.GothamBold)
		badge.Name = "Kind"
		badge.TextScaled = true
		badge.TextXAlignment = Enum.TextXAlignment.Center
		badge.AnchorPoint = Vector2.new(1, 1)
		badge.Position = UDim2.fromScale(1.08, 1.05)
		badge.Size = UDim2.fromScale(0.45, 0.45)
	end
	return pic
end

-------------------------------------------------------------------------
-- CARDS
-------------------------------------------------------------------------

local function makeCard(parent: Instance, item: any, order: number, held: boolean)
	local color = ItemUtils.getRarityColor(item)

	local card = Instance.new("TextButton")
	card.Name = "Item_" .. tostring(item.ItemUID)
	card.Text = ""
	card.AutoButtonColor = true
	card.LayoutOrder = order
	card.BackgroundColor3 = UIKit.Colors.Card
	card.BorderSizePixel = 0
	card.Parent = parent
	UIKit.corner(card, 10)
	UIKit.stroke(card, if held then HELD else UIKit.Colors.Stroke, if held then 3.5 else 2)

	-- rarity stripe on top
	local stripe = Instance.new("Frame")
	stripe.BackgroundColor3 = color
	stripe.BorderSizePixel = 0
	stripe.Position = UDim2.fromOffset(6, 5)
	stripe.Size = UDim2.new(1, -12, 0, 5)
	stripe.Parent = card
	UIKit.corner(stripe, 3)

	-- picture: species icon if there is one, else an emoji
	local image = speciesIcon(item)
	if image then
		local pic = speciesPicture(card, item, image)
		pic.AnchorPoint = Vector2.new(0.5, 0)
		pic.Position = UDim2.new(0.5, 0, 0, 14)
		pic.Size = UDim2.fromOffset(56, 56)
		pic.Parent = card
	else
		local emoji = if item.ItemType == "Fossil" then "🦴" elseif item.ItemType == "Egg" then "🥚" else "🦖"
		local icon = UIKit.label(card, emoji, 14, UIKit.Colors.Text, Enum.Font.GothamBold)
		icon.TextScaled = true
		icon.TextXAlignment = Enum.TextXAlignment.Center
		icon.AnchorPoint = Vector2.new(0.5, 0)
		icon.Position = UDim2.new(0.5, 0, 0, 14)
		icon.Size = UDim2.fromOffset(52, 52)
	end

	-- dirty / clean badge for fossils
	if item.ItemType == "Fossil" then
		local badge = UIKit.label(card, if item.IsCleaned then "CLEAN" else "DIRTY", 11,
			if item.IsCleaned then UIKit.Colors.Money else Color3.fromRGB(230, 170, 90), Enum.Font.GothamBlack)
		badge.TextXAlignment = Enum.TextXAlignment.Right
		badge.Position = UDim2.new(0, 6, 0, 14)
		badge.Size = UDim2.new(1, -12, 0, 14)
	end
	if held then
		local tag = UIKit.label(card, "HOLDING", 11, HELD, Enum.Font.GothamBlack)
		tag.Position = UDim2.fromOffset(8, 14)
		tag.Size = UDim2.new(1, -16, 0, 14)
	end

	-- name without "(Dirty)": the badge already says it
	local nameText = ItemUtils.getBaseName(item)
	local prefix = ItemUtils.getVariantPrefix(item)
	if prefix ~= "" then nameText = prefix .. " " .. nameText end
	local name = UIKit.label(card, nameText, 13, UIKit.Colors.Text, Enum.Font.GothamBold)
	name.TextWrapped = true
	name.TextXAlignment = Enum.TextXAlignment.Center
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Position = UDim2.fromOffset(4, 74)
	name.Size = UDim2.new(1, -8, 0, 32)

	local rarity = UIKit.label(card, tostring(item.Rarity), 12, color, Enum.Font.GothamBlack)
	rarity.TextXAlignment = Enum.TextXAlignment.Center
	rarity.Position = UDim2.fromOffset(4, 108)
	rarity.Size = UDim2.new(1, -8, 0, 16)

	local income = UIKit.label(card, ItemUtils.formatIncomePerSecond(ItemUtils.getPotentialIncomePerSecond(item)), 15,
		UIKit.Colors.Money, Enum.Font.GothamBlack)
	income.Name = "Income"
	income.TextXAlignment = Enum.TextXAlignment.Center
	income.Position = UDim2.fromOffset(4, 125)
	income.Size = UDim2.new(1, -8, 0, 18)

	card.Activated:Connect(function()
		if not CarryController then return end
		if CarryController.getCarriedUID() == item.ItemUID then
			CarryController.dropItem()
		else
			CarryController.carryItem(item.ItemUID)
		end
	end)
end

-------------------------------------------------------------------------
-- REFRESH
-------------------------------------------------------------------------

local function refreshCounts()
	local total = 0
	for _, tab in TABS do
		local n = #itemsOf(tab.Id)
		total += n
		local b = tabButtons[tab.Id]
		if b then
			UIKit.setButton(b, string.format("%s %s (%d)", tab.Icon, tab.Name, n),
				if tab.Id == currentTab then UIKit.Colors.Equip else UIKit.Colors.Disabled, true)
		end
	end
	if countBadge then
		countBadge.Text = tostring(total)
		countBadge.Visible = total > 0
	end
	if window then
		window.HeaderRight.Text = string.format("%d items", total)
	end
end

local function refresh()
	refreshCounts()
	local w, scroll = window, grid
	if not w or not scroll or not w.Gui.Enabled then return end
	for _, child in scroll:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local items = itemsOf(currentTab)
	sortItems(items)
	local heldUID = if CarryController then CarryController.getCarriedUID() else nil
	for i, item in items do
		makeCard(scroll, item, i, item.ItemUID == heldUID)
	end
	if emptyLabel then
		emptyLabel.Visible = #items == 0
		for _, tab in TABS do
			if tab.Id == currentTab then emptyLabel.Text = tab.Empty end
		end
	end
	scroll.CanvasPosition = Vector2.zero
end

function BackpackController.toggle()
	local w = window
	if not w then return end
	w.Gui.Enabled = not w.Gui.Enabled
	if w.Gui.Enabled then refresh() end
end

-------------------------------------------------------------------------
-- HOTBAR
-------------------------------------------------------------------------

local function toggleHold(itemUID: string)
	if not CarryController then return end
	if CarryController.getCarriedUID() == itemUID then
		CarryController.dropItem()
	else
		CarryController.carryItem(itemUID)
	end
end

local function hotbarItems(): { any }
	return if InventoryController then InventoryController.getInventory() else {}
end

local function slotButton(order: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = "Slot" .. order
	b.Text = ""
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(SLOT, SLOT)
	b.BackgroundColor3 = UIKit.Colors.Panel
	b.BackgroundTransparency = 0.2
	b.BorderSizePixel = 0
	b.Parent = hotbar
	UIKit.corner(b, 8)
	return b
end

local function renderHotbar()
	local frame = hotbar
	if not frame then return end
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local items = hotbarItems()
	local heldUID = if CarryController then CarryController.getCarriedUID() else nil

	for i = 1, math.min(#items, HOTBAR_SLOTS) do
		local item = items[i]
		local held = item.ItemUID == heldUID
		local b = slotButton(i)
		if held then b.BackgroundColor3 = Color3.fromRGB(52, 96, 66) end
		UIKit.stroke(b, if held then HELD else ItemUtils.getRarityColor(item), if held then 4 else 2.5)

		local image = speciesIcon(item)
		if image then
			local pic = speciesPicture(b, item, image)
			pic.Position = UDim2.fromOffset(5, 5)
			pic.Size = UDim2.new(1, -10, 1, -10)
			pic.Parent = b
		else
			local emoji = if item.ItemType == "Fossil" then "🦴" elseif item.ItemType == "Egg" then "🥚" else "🦖"
			local icon = UIKit.label(b, emoji, 14, UIKit.Colors.Text, Enum.Font.GothamBold)
			icon.TextScaled = true
			icon.TextXAlignment = Enum.TextXAlignment.Center
			icon.Position = UDim2.fromOffset(10, 8)
			icon.Size = UDim2.new(1, -20, 1, -20)
		end

		local number = UIKit.label(b, tostring(i), 11, UIKit.Colors.SubText, Enum.Font.GothamBold)
		number.Position = UDim2.fromOffset(4, 1)
		number.Size = UDim2.fromOffset(12, 14)
		if item.ItemType == "Fossil" and item.IsCleaned then
			local clean = UIKit.label(b, "✨", 12, UIKit.Colors.Text, Enum.Font.GothamBold)
			clean.TextXAlignment = Enum.TextXAlignment.Right
			clean.Position = UDim2.new(1, -20, 0, 1)
			clean.Size = UDim2.fromOffset(17, 15)
		end
		-- a special skin, else a special size, in its colour
		local size = VariantConfig.getSize(item.SizeTier)
		local skin = VariantConfig.getSkin(item.SkinTier)
		local variant = if skin.Name ~= VariantConfig.DefaultSkin then skin
			elseif size.Name ~= VariantConfig.DefaultSize then size
			else nil
		if variant then
			local tag = UIKit.label(b, variant.DisplayName, 10, variant.Color, Enum.Font.GothamBlack)
			tag.TextXAlignment = Enum.TextXAlignment.Center
			tag.TextStrokeTransparency = 0.2
			tag.Position = UDim2.new(0, 2, 1, -26)
			tag.Size = UDim2.new(1, -4, 0, 12)
		end
		local earns = UIKit.label(b, ItemUtils.formatIncomePerSecond(ItemUtils.getPotentialIncomePerSecond(item)), 12,
			UIKit.Colors.Money, Enum.Font.GothamBlack)
		earns.Name = "Income"
		earns.TextXAlignment = Enum.TextXAlignment.Center
		earns.TextStrokeTransparency = 0.2
		earns.Position = UDim2.new(0, 2, 1, -14)
		earns.Size = UDim2.new(1, -4, 0, 13)

		b.Activated:Connect(function()
			toggleHold(item.ItemUID)
		end)
	end

	if #items > HOTBAR_SLOTS then
		local more = slotButton(HOTBAR_SLOTS + 1)
		UIKit.stroke(more, UIKit.Colors.Stroke, 2)
		local t = UIKit.label(more, "+" .. (#items - HOTBAR_SLOTS), 18, UIKit.Colors.Text, UIKit.Theme.Font)
		t.TextXAlignment = Enum.TextXAlignment.Center
		t.Size = UDim2.fromScale(1, 1)
		more.Activated:Connect(BackpackController.toggle)
	end
end

local function buildHotbar()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Hotbar"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 2
	gui.Parent = playerGui

	local frame = Instance.new("Frame")
	frame.Name = "Slots"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -10)
	frame.Size = UDim2.fromOffset(0, SLOT)
	frame.AutomaticSize = Enum.AutomaticSize.X
	frame.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	-- smaller on narrow screens, so it stays clear of the money and level block
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		scale.Scale = math.clamp(gui.AbsoluteSize.X / 1400, if UIKit.isCompact() then 0.75 else 0.65, 1)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	UIKit.watchCompact(fit)
	hotbar = frame
end

--- Keys 1-9 pick a slot; L1/R1 walk the slots (and past the end, hands free).
local function onHotbarInput(key: Enum.KeyCode)
	local items = hotbarItems()
	local count = math.min(#items, HOTBAR_SLOTS)
	local digits = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five,
		Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine }
	local slot = table.find(digits, key)
	if slot then
		if slot <= count then toggleHold(items[slot].ItemUID) end
		return
	end
	local step = if key == Enum.KeyCode.ButtonR1 then 1 elseif key == Enum.KeyCode.ButtonL1 then -1 else 0
	if step == 0 or count == 0 or not CarryController then return end
	local current = 0
	for i = 1, count do
		if items[i].ItemUID == CarryController.getCarriedUID() then current = i end
	end
	local nextSlot = (current + step) % (count + 1)
	if nextSlot == 0 then
		CarryController.dropItem()
	else
		CarryController.carryItem(items[nextSlot].ItemUID)
	end
end

-------------------------------------------------------------------------
-- BUILD
-------------------------------------------------------------------------

local function build()
	local w = UIKit.window(playerGui, "BackpackGui", "🎒 BACKPACK", 600, 480)
	window = w
	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)

	-- tabs
	local tabRow = Instance.new("Frame")
	tabRow.Name = "Tabs"
	tabRow.BackgroundTransparency = 1
	tabRow.Size = UDim2.new(1, 0, 0, 42)
	tabRow.Parent = w.Body
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = tabRow
	for i, tab in TABS do
		local b = UIKit.button(tabRow, tab.Name, UIKit.Colors.Disabled)
		b.Name = "Tab_" .. tab.Id
		b.LayoutOrder = i
		b.Size = UDim2.new(1 / 3, -6, 1, 0)
		b.TextSize = 17
		b.Activated:Connect(function()
			currentTab = tab.Id
			refresh()
		end)
		tabButtons[tab.Id] = b
	end

	local hint = UIKit.label(w.Body, "Click an item to hold it · click it again to put it away · [B] opens the backpack", 12, UIKit.Colors.SubText, Enum.Font.GothamBold)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	hint.Position = UDim2.fromOffset(0, 46)
	hint.Size = UDim2.new(1, 0, 0, 16)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Items"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 66)
	scroll.Size = UDim2.new(1, 0, 1, -66)
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
	scroll.Parent = w.Body
	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(122, 148)
	gridLayout.CellPadding = UDim2.fromOffset(8, 8)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = scroll
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = scroll
	grid = scroll

	local empty = UIKit.label(w.Body, "", 16, UIKit.Colors.SubText, Enum.Font.GothamBold)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.TextWrapped = true
	empty.Position = UDim2.fromOffset(20, 140)
	empty.Size = UDim2.new(1, -40, 0, 60)
	empty.Visible = false
	emptyLabel = empty

	-- Backpack button in the left column, under Teleport
	local button = UIKit.sideButton("BackpackButton", "🎒", "Backpack", BROWN, "Left", 5)
	local badge = UIKit.label(button, "0", 16, UIKit.Colors.Text, UIKit.Theme.Font)
	badge.Name = "Count"
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = UIKit.Colors.Danger
	badge.TextXAlignment = Enum.TextXAlignment.Center
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	badge.Position = UDim2.new(1, -4, 0, 4)
	badge.Size = UDim2.fromOffset(34, 24)
	badge.Visible = false
	UIKit.corner(badge, 12)
	UIKit.stroke(badge)
	countBadge = badge
	button.Activated:Connect(BackpackController.toggle)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function BackpackController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	CarryController = require(script.Parent:WaitForChild("CarryController"))

	-- Roblox's own hotbar is off: the game draws its own (buildHotbar).
	task.spawn(function()
		for _ = 1, 10 do
			local ok = pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			end)
			if ok then break end
			task.wait(0.5)
		end
	end)

	build()
	buildHotbar()
	InventoryController.InventoryChanged:Connect(refresh)
	CarryController.CarriedItemChanged:Connect(refresh)
	InventoryController.InventoryChanged:Connect(renderHotbar)
	CarryController.CarriedItemChanged:Connect(renderHotbar)
	refresh()
	renderHotbar()

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.B then
			BackpackController.toggle()
		else
			onHotbarInput(input.KeyCode)
		end
	end)

	print("[BackpackController] Initialized.")
end

return BackpackController
