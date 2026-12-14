--!strict
--[[
	SellController
	The Fossil Buyer window at the Tool Shop counter ("Sell Fossils" prompt, F).
	Lists the player's fossils with the price the shop pays (ItemUtils.getSellPrice,
	the same formula the server uses) and sells one or all of them through the
	SellFossils RemoteFunction. Closes when the player walks away.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local SellController = {}

local SELL_PROMPT_NAME = "SellPrompt"
local CLOSE_DISTANCE = 18
local WIDTH, HEIGHT = 560, 440
local ROW_HEIGHT = 52

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local HUDController = nil
local ShopController = nil

local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local sellAllButton: TextButton? = nil
local sellCommonsButton: TextButton? = nil
local counterPart: BasePart? = nil
local busy = false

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

--- Common fossils without a special skin or a big size (those are worth keeping).
local function plainCommons(): { Types.ItemData }
	local list = {}
	for _, item in getFossils() do
		local size = VariantConfig.getSize(ItemUtils.getSizeTier(item))
		if item.Rarity == "Common" and ItemUtils.getSkinTier(item) == VariantConfig.DefaultSkin
			and size.Order <= VariantConfig.getSize(VariantConfig.DefaultSize).Order then
			table.insert(list, item)
		end
	end
	return list
end

local function sell(uids: { string })
	if busy or #uids == 0 then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild("SellFossils") :: RemoteFunction? else nil
	if not remote then return end

	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(uids)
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

-------------------------------------------------------------------------
-- RENDERING
-------------------------------------------------------------------------

local function render()
	if not window or not window.Gui.Enabled or not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local fossils = getFossils()
	local total = 0
	for i, item in fossils do
		local price = ItemUtils.getSellPrice(item)
		total += price

		local row = Instance.new("Frame")
		row.Name = item.ItemUID
		row.LayoutOrder = i
		row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
		row.BackgroundColor3 = UIKit.Colors.Card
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
		name.Size = UDim2.new(1, -150, 0, 20)

		local detail = if item.IsCleaned
			then string.format("%s · Clean · Quality %d%%", item.Rarity, item.Quality)
			else string.format("%s · Dirty (clean it to sell for more)", item.Rarity)
		local info = UIKit.label(row, detail, 11, UIKit.Colors.SubText)
		info.Position = UDim2.fromOffset(22, 27)
		info.Size = UDim2.new(1, -150, 0, 16)

		local button = UIKit.button(row, "Sell $" .. price, UIKit.Colors.Buy)
		button.Position = UDim2.new(1, -120, 0.5, -16)
		button.Size = UDim2.fromOffset(108, 32)
		button.Activated:Connect(function()
			sell({ item.ItemUID })
		end)
	end

	if emptyLabel then
		emptyLabel.Visible = #fossils == 0
	end
	if sellAllButton then
		if #fossils > 0 then
			UIKit.setButton(sellAllButton, string.format("Sell all (%d) for $%d", #fossils, total), UIKit.Colors.Buy, true)
		else
			UIKit.setButton(sellAllButton, "Nothing to sell", UIKit.Colors.Disabled, false)
		end
	end
	if sellCommonsButton then
		local commons = plainCommons()
		local sum = 0
		for _, item in commons do
			sum += ItemUtils.getSellPrice(item)
		end
		if #commons > 0 then
			UIKit.setButton(sellCommonsButton, string.format("Sell Commons (%d) for $%d", #commons, sum), UIKit.Colors.Equip, true)
		else
			UIKit.setButton(sellCommonsButton, "No plain Commons", UIKit.Colors.Disabled, false)
		end
	end
	window.HeaderRight.Text = "$" .. PlayerState.Money
end

local function build()
	local w = UIKit.window(playerGui, "FossilSellGui", "FOSSIL BUYER", WIDTH, HEIGHT)
	window = w

	local tip = UIKit.label(w.Body, "Clean fossils sell for more. Dinosaurs earn money forever, so keep your rarest finds!", 12, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 32)
	tip.TextWrapped = true
	tip.TextTruncate = Enum.TextTruncate.None

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Fossils"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 38)
	scroll.Size = UDim2.new(1, 0, 1, -86)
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
	empty.Size = UDim2.new(1, 0, 0, 30)
	empty.Visible = false
	emptyLabel = empty

	local sellAll = UIKit.button(w.Body, "", UIKit.Colors.Buy)
	sellAll.Name = "SellAll"
	sellAll.TextSize = 15
	sellAll.Position = UDim2.new(0, 0, 1, -40)
	sellAll.Size = UDim2.new(0.5, -4, 0, 40)
	sellAll.Activated:Connect(function()
		if not sellAll.Active then return end
		local uids = {}
		for _, item in getFossils() do
			table.insert(uids, item.ItemUID)
		end
		sell(uids)
	end)
	sellAllButton = sellAll

	local commons = UIKit.button(w.Body, "", UIKit.Colors.Equip)
	commons.Name = "SellCommons"
	commons.TextSize = 15
	commons.Position = UDim2.new(0.5, 4, 1, -40)
	commons.Size = UDim2.new(0.5, -4, 0, 40)
	commons.Activated:Connect(function()
		if not commons.Active then return end
		local uids = {}
		for _, item in plainCommons() do
			table.insert(uids, item.ItemUID)
		end
		sell(uids)
	end)
	sellCommonsButton = commons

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
