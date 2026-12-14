--!strict
--[[
	SellController
	The Fossil Buyer window at the Tool Shop counter ("Sell Fossils" prompt, F).
	Lists the player's fossils with the price the shop pays (ItemUtils.getSellPrice,
	the same formula the server uses) and sells through the SellFossils
	RemoteFunction: one fossil, the ones matching the ticked boxes on the right
	(ItemUtils.matchesSellFilter; ticks last for the session) or all of them.
	The star on a row (SetFossilFavorite, saved on the item) keeps a fossil from
	ever being sold. Closes when the player walks away.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local SellController = {}

local SELL_PROMPT_NAME = "SellPrompt"
local CLOSE_DISTANCE = 18
local WIDTH, HEIGHT = 820, 480
local ROW_HEIGHT = 52 -- one fossil in the list
local FILTER_WIDTH = 264
local MAX_SELL_BATCH = 200 -- the server's limit per request (ShopService)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local HUDController = nil
local ShopController = nil

local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local sellAllButton: TextButton? = nil
local sellSelectedButton: TextButton? = nil
local counterPart: BasePart? = nil
local busy = false
local filter: ItemUtils.SellFilter = { Rarity = {}, Size = {}, Skin = {} }
local checkboxes: { { Box: TextButton, Group: { [string]: boolean }, Value: string } } = {}

-------------------------------------------------------------------------
-- SELLING
-------------------------------------------------------------------------

local function getFossils(): { Types.ItemData }
	local fossils = if InventoryController then InventoryController.getFossils() else {}
	-- Most valuable first
	table.sort(fossils, function(a, b)
		return ItemUtils.getSellPrice(a) > ItemUtils.getSellPrice(b)
	end)
	return fossils
end

--- Calls a shop RemoteFunction and shows its failure, one request at a time.
local function request(remoteName: string, ...: any)
	if busy then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild(remoteName) :: RemoteFunction? else nil
	if not remote then return end

	local args = table.pack(...)
	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(table.unpack(args, 1, args.n))
	end)
	busy = false

	if not ok or typeof(result) ~= "table" then
		if HUDController then
			HUDController.notify("The fossil buyer is busy, try again.", UIKit.Colors.Danger)
		end
		return
	end
	PlayerState.apply(result)
	-- A successful sale already shows "+$N Earned!" from the money update.
	if not result.Success and HUDController then
		HUDController.notify(tostring(result.Message), UIKit.Colors.Danger)
	end
end

local function sell(items: { Types.ItemData })
	local uids = {}
	for i = 1, math.min(#items, MAX_SELL_BATCH) do
		table.insert(uids, items[i].ItemUID)
	end
	if #uids > 0 then
		request("SellFossils", uids)
	end
end

--- The fossils "Sell selected" sells (matching) and the ones "Sell all" sells (unstarred).
local function sellable(): ({ Types.ItemData }, { Types.ItemData })
	local matching, unstarred = {}, {}
	for _, item in getFossils() do
		if ItemUtils.matchesSellFilter(item, filter) then
			table.insert(matching, item)
		end
		if not item.Favorite then
			table.insert(unstarred, item)
		end
	end
	return matching, unstarred
end

local function totalPrice(items: { Types.ItemData }): number
	local total = 0
	for _, item in items do
		total += ItemUtils.getSellPrice(item)
	end
	return total
end

-------------------------------------------------------------------------
-- RENDERING
-------------------------------------------------------------------------

local function render()
	if not window or not window.Gui.Enabled or not list then return end
	local scrolled = list.CanvasPosition
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local fossils = getFossils()
	for i, item in fossils do
		local price = ItemUtils.getSellPrice(item)
		local selected = ItemUtils.matchesSellFilter(item, filter)

		local row = Instance.new("Frame")
		row.Name = item.ItemUID
		-- what "Sell selected" would sell goes on top, highlighted
		row.LayoutOrder = if selected then i else #fossils + i
		row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
		row.BackgroundColor3 = if selected then UIKit.Colors.CardHighlight else UIKit.Colors.Card
		row.BorderSizePixel = 0
		row.Parent = list
		UIKit.corner(row, 8)

		local stripe = Instance.new("Frame")
		stripe.Position = UDim2.fromOffset(8, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BorderSizePixel = 0
		stripe.BackgroundColor3 = ItemUtils.getRarityColor(item)
		stripe.Parent = row
		UIKit.corner(stripe, 3)

		local name = UIKit.label(row, ItemUtils.getDisplayName(item), 14, UIKit.Colors.Text, Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(22, 7)
		name.Size = UDim2.new(1, -190, 0, 20)

		local detail = if item.IsCleaned
			then string.format("%s · Clean · Quality %d%%", item.Rarity, item.Quality)
			else string.format("%s · Dirty (clean it to sell for more)", item.Rarity)
		local info = UIKit.label(row, detail, 11, UIKit.Colors.SubText)
		info.Position = UDim2.fromOffset(22, 27)
		info.Size = UDim2.new(1, -190, 0, 16)

		local favorite = item.Favorite == true
		local star = UIKit.button(row, "★", if favorite then UIKit.Colors.Gold else UIKit.Colors.Disabled)
		star.Name = "Star"
		star.TextSize = 20
		star.TextColor3 = if favorite then UIKit.Colors.Text else UIKit.Colors.SubText
		star.Position = UDim2.new(1, -160, 0.5, -16)
		star.Size = UDim2.fromOffset(32, 32)
		star.Activated:Connect(function()
			request("SetFossilFavorite", item.ItemUID, not favorite)
		end)

		local button = UIKit.button(row, "", UIKit.Colors.Buy)
		UIKit.setButton(button, if favorite then "Kept" else "Sell $" .. price, UIKit.Colors.Buy, not favorite)
		button.Position = UDim2.new(1, -120, 0.5, -16)
		button.Size = UDim2.fromOffset(108, 32)
		button.Activated:Connect(function()
			if button.Active then
				sell({ item })
			end
		end)
	end
	list.CanvasPosition = scrolled

	for _, check in checkboxes do
		local ticked = check.Group[check.Value] == true
		check.Box.Text = if ticked then "✓" else ""
		check.Box.BackgroundColor3 = if ticked then UIKit.Colors.Buy else UIKit.Colors.Card
	end

	local matching, unstarred = sellable()
	if emptyLabel then
		emptyLabel.Visible = #fossils == 0
	end
	if sellSelectedButton then
		if #matching > 0 then
			UIKit.setButton(sellSelectedButton, string.format("Sell selected (%d) for $%d", #matching, totalPrice(matching)), UIKit.Colors.Buy, true)
		else
			local ticked = next(filter.Rarity) or next(filter.Size) or next(filter.Skin)
			UIKit.setButton(sellSelectedButton, if ticked then "No fossils match" else "Tick what to sell", UIKit.Colors.Disabled, false)
		end
	end
	if sellAllButton then
		if #unstarred > 0 then
			UIKit.setButton(sellAllButton, string.format("Sell all unstarred (%d) for $%d", #unstarred, totalPrice(unstarred)), UIKit.Colors.Equip, true)
		else
			UIKit.setButton(sellAllButton, "Nothing to sell", UIKit.Colors.Disabled, false)
		end
	end
	window.HeaderRight.Text = "$" .. PlayerState.Money
end

--- The tick boxes on the right: rarity, size and skin, two per line.
local function buildFilter(parent: Frame)
	local panel = Instance.new("Frame")
	panel.Name = "Filter"
	panel.BackgroundTransparency = 1
	panel.Position = UDim2.new(1, -FILTER_WIDTH, 0, 38)
	panel.Size = UDim2.new(0, FILTER_WIDTH, 1, -86)
	panel.Parent = parent

	local y = 0
	local function group(title: string, ticks: { [string]: boolean }, entries: { { Value: string, Text: string, Color: Color3 } })
		local header = UIKit.label(panel, title, 16, UIKit.Colors.Gold, UIKit.Theme.Font)
		header.Position = UDim2.fromOffset(0, y)
		header.Size = UDim2.new(1, 0, 0, 20)
		y += 22
		for i, entry in entries do
			local column = (i - 1) % 2
			local line = math.floor((i - 1) / 2)

			local hit = Instance.new("TextButton")
			hit.Name = entry.Value
			hit.BackgroundTransparency = 1
			hit.Text = ""
			hit.Position = UDim2.new(0.5 * column, 0, 0, y + line * 25)
			hit.Size = UDim2.new(0.5, -4, 0, 24)
			hit.Parent = panel

			local box = UIKit.button(hit, "", UIKit.Colors.Card)
			box.Position = UDim2.fromOffset(2, 2)
			box.Size = UDim2.fromOffset(20, 20)
			box.TextSize = 15

			local text = UIKit.label(hit, entry.Text, 13, entry.Color)
			text.Position = UDim2.fromOffset(30, 0)
			text.Size = UDim2.new(1, -30, 1, 0)

			local function toggle()
				ticks[entry.Value] = if ticks[entry.Value] then nil else true
				render()
			end
			hit.Activated:Connect(toggle)
			box.Activated:Connect(toggle)
			table.insert(checkboxes, { Box = box, Group = ticks, Value = entry.Value })
		end
		y += math.ceil(#entries / 2) * 25 + 8
	end

	local rarities = {}
	for _, info in RarityConfig.getSortedRarities() do
		table.insert(rarities, { Value = info.Name, Text = info.Name, Color = info.Color })
	end
	local sizes = {}
	for _, info in VariantConfig.SizeOrder do
		table.insert(sizes, { Value = info.Name, Text = info.DisplayName, Color = info.Color })
	end
	local skins = {}
	for _, info in VariantConfig.SkinOrder do
		table.insert(skins, { Value = info.Name, Text = info.DisplayName, Color = info.Color })
	end
	group("RARITY", filter.Rarity, rarities)
	group("SIZE", filter.Size, sizes)
	group("SKIN", filter.Skin, skins)
end

local function build()
	local w = UIKit.window(playerGui, "FossilSellGui", "FOSSIL BUYER", WIDTH, HEIGHT)
	window = w

	local tip = UIKit.label(w.Body, "Tick on the right what to sell (an empty group means any). ★ a fossil to keep it: starred ones are never sold.", 12, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 32)
	tip.TextWrapped = true
	tip.TextTruncate = Enum.TextTruncate.None

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Fossils"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 38)
	scroll.Size = UDim2.new(1, -FILTER_WIDTH - 12, 1, -86)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = w.Body
	list = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local empty = UIKit.label(w.Body, "No fossils to sell. Dig at an excavation site!", 14, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.Position = UDim2.fromOffset(0, 120)
	empty.Size = UDim2.new(1, -FILTER_WIDTH - 12, 0, 30)
	empty.Visible = false
	emptyLabel = empty

	buildFilter(w.Body)

	local sellAll = UIKit.button(w.Body, "", UIKit.Colors.Equip)
	sellAll.Name = "SellAll"
	sellAll.TextSize = 15
	sellAll.Position = UDim2.new(0, 0, 1, -40)
	sellAll.Size = UDim2.new(0.5, -4, 0, 40)
	sellAll.Activated:Connect(function()
		if not sellAll.Active then return end
		local _, unstarred = sellable()
		sell(unstarred)
	end)
	sellAllButton = sellAll

	local sellSelected = UIKit.button(w.Body, "", UIKit.Colors.Buy)
	sellSelected.Name = "SellSelected"
	sellSelected.TextSize = 15
	sellSelected.Position = UDim2.new(0.5, 4, 1, -40)
	sellSelected.Size = UDim2.new(0.5, -4, 0, 40)
	sellSelected.Activated:Connect(function()
		if not sellSelected.Active then return end
		local matching = sellable()
		sell(matching)
	end)
	sellSelectedButton = sellSelected

	w.Close.Activated:Connect(function()
		SellController.close()
	end)
end

-------------------------------------------------------------------------
-- OPEN / CLOSE
-------------------------------------------------------------------------

function SellController.close()
	if window then
		window.Gui.Enabled = false
	end
	counterPart = nil
end

function SellController.open(part: BasePart)
	if not window then return end
	if ShopController then ShopController.close() end

	counterPart = part
	window.Gui.Enabled = true
	render()

	task.spawn(function()
		while counterPart == part and window and window.Gui.Enabled do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not root or (root.Position - part.Position).Magnitude > CLOSE_DISTANCE then
				SellController.close()
				break
			end
			task.wait(0.3)
		end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function SellController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	ShopController = require(script.Parent:WaitForChild("ShopController"))

	PlayerState.start()
	build()
	InventoryController.InventoryChanged:Connect(render)
	PlayerState.Changed:Connect(render)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name ~= SELL_PROMPT_NAME then return end
		local part = prompt.Parent
		if part and part:IsA("BasePart") then
			SellController.open(part)
		end
	end)

	print("[SellController] Initialized.")
end

return SellController
