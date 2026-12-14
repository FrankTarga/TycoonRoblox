--!strict
--[[
	DinoTraderController
	The Dino Trader window at the market tent ("Open Shop" prompt, F), with two tabs.
	Sell: lists the hatched dinosaurs in the backpack (not the caged ones) with the price the
	trader pays (ItemUtils.getDinosaurSellPrice, the same formula the server uses) and
	what each one would earn in a cage, and sells one or all through the SellDinosaurs
	RemoteFunction (DinoTraderService).
	Delivery: the Fossil Delivery order (DeliveryService): accept it, then hand it in
	here (RemoteFunction DeliveryAction). Closes when the player walks away.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local DinoTraderController = {}

local PROMPT_NAME = "DinoSellPrompt"
local CLOSE_DISTANCE = 18
local WIDTH, HEIGHT = 560, 440
local ROW_HEIGHT = 52

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local HUDController = nil

local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local sellAllButton: TextButton? = nil
local counterPart: BasePart? = nil
local busy = false

local tab = "Sell"
local sellPage: Frame? = nil
local deliveryPage: Frame? = nil
local sellTab: TextButton? = nil
local deliveryTab: TextButton? = nil

-- the order (DeliveryUpdated), or the wait until readyAt (os.clock)
local delivery: any = nil
local readyAt = 0
local orderTitle: TextLabel? = nil
local orderDetail: TextLabel? = nil
local orderReward: TextLabel? = nil
local orderButton: TextButton? = nil
local function getDinosaurs(): { Types.ItemData }
	local dinos: { Types.ItemData } = {}
	for _, item in if InventoryController then InventoryController.getDinosaurs() else {} do
		if not ItemUtils.isBoss(item) then table.insert(dinos, item) end
	end
	table.sort(dinos, function(a, b)
		return ItemUtils.getDinosaurSellPrice(a) > ItemUtils.getDinosaurSellPrice(b)
	end)
	return dinos
end

local function sell(uids: { string })
	if busy or #uids == 0 then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild("SellDinosaurs") :: RemoteFunction? else nil
	if not remote then return end

	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(uids)
	end)
	busy = false

	if not ok or typeof(result) ~= "table" then
		if HUDController then
			HUDController.notify("The Dino Trader is busy, try again.", UIKit.Colors.Danger)
		end
		return
	end
	PlayerState.apply(result)
	if not result.Success and HUDController then
		HUDController.notify(tostring(result.Message), UIKit.Colors.Danger)
	end
end

local function renderDelivery()
	local title, detail, reward, button = orderTitle, orderDetail, orderReward, orderButton
	if not title or not detail or not reward or not button then return end
	if not delivery then
		title.Text, detail.Text, reward.Text = "No order", "", ""
		UIKit.setButton(button, "Nothing to accept", UIKit.Colors.Disabled, false)
	elseif delivery.Name == nil then
		local left = math.max(0, math.ceil(readyAt - os.clock()))
		title.Text = "No order right now"
		detail.Text = "Come back for the next one. Hatch some eggs meanwhile!"
		reward.Text = ""
		UIKit.setButton(button, string.format("Next order in %d:%02d", left // 60, left % 60), UIKit.Colors.Disabled, false)
	else
		title.Text = string.format("Bring me %d %s", delivery.Need, delivery.Name)
		reward.Text = string.format("Reward: %s + %d XP (more for better fossils)", ItemUtils.formatMoney(delivery.Money), delivery.XP)
		if not delivery.Accepted then
			detail.Text = "The fossils must be cleaned."
			UIKit.setButton(button, "Accept", UIKit.Colors.Buy, not busy)
		else
			detail.Text = string.format("Cleaned in your backpack: %d/%d", delivery.Have, delivery.Need)
			local ready = delivery.Have >= delivery.Need
			UIKit.setButton(button, if ready then "Deliver" else "Clean the fossils first",
				if ready then UIKit.Colors.Gold else UIKit.Colors.Disabled, ready and not busy)
		end
	end
end

local function applyDelivery(state: any)
	if typeof(state) ~= "table" then return end
	delivery = state
	readyAt = os.clock() + (tonumber(state.ReadyIn) or 0)
	renderDelivery()
end

local function deliveryAction()
	if busy or not delivery or delivery.Name == nil then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild("DeliveryAction") :: RemoteFunction? else nil
	if not remote then return end
	local what = if delivery.Accepted then "Deliver" else "Accept"
	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(what)
	end)
	busy = false
	if not ok or typeof(result) ~= "table" then
		if HUDController then
			HUDController.notify("The Dino Trader is busy, try again.", UIKit.Colors.Danger)
		end
		renderDelivery()
		return
	end
	PlayerState.apply(result)
	applyDelivery(result.State)
	if HUDController then
		HUDController.notify(tostring(result.Message), if result.Success then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

local function showTab(name: string)
	tab = name
	if sellPage then sellPage.Visible = tab == "Sell" end
	if deliveryPage then deliveryPage.Visible = tab == "Delivery" end
	if sellTab then sellTab.BackgroundColor3 = if tab == "Sell" then UIKit.Colors.Equip else UIKit.Colors.Card end
	if deliveryTab then deliveryTab.BackgroundColor3 = if tab == "Delivery" then UIKit.Colors.Equip else UIKit.Colors.Card end
end

local function render()
	if not window or not window.Gui.Enabled or not list then return end	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local dinos = getDinosaurs()
	local total = 0
	for i, item in dinos do
		local price = ItemUtils.getDinosaurSellPrice(item)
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

		local detail = string.format("%s · earns %s in a cage", tostring(item.Rarity),
			ItemUtils.formatIncomePerSecond(ItemUtils.getDinosaurIncomePerSecond(item)))
		local info = UIKit.label(row, detail, 11, UIKit.Colors.SubText)
		info.Position = UDim2.fromOffset(22, 27)
		info.Size = UDim2.new(1, -150, 0, 16)

		local button = UIKit.button(row, "Sell " .. ItemUtils.formatMoney(price), UIKit.Colors.Buy)
		button.Position = UDim2.new(1, -120, 0.5, -16)
		button.Size = UDim2.fromOffset(108, 32)
		button.Activated:Connect(function()
			sell({ item.ItemUID })
		end)
	end

	if emptyLabel then
		emptyLabel.Visible = #dinos == 0
	end
	if sellAllButton then
		if #dinos > 0 then
			UIKit.setButton(sellAllButton, string.format("Sell all (%d) for %s", #dinos, ItemUtils.formatMoney(total)), UIKit.Colors.Buy, true)
		else
			UIKit.setButton(sellAllButton, "Nothing to sell", UIKit.Colors.Disabled, false)
		end
	end
	window.HeaderRight.Text = "$" .. PlayerState.Money
	renderDelivery()
end

local function build()
	local w = UIKit.window(playerGui, "DinoTraderGui", "DINO TRADER", WIDTH, HEIGHT)
	window = w

	local function tabButton(name: string, text: string, xScale: number, offset: number): TextButton
		local b = UIKit.button(w.Body, text, UIKit.Colors.Card)
		b.Name = name .. "Tab"
		b.TextSize = 15
		b.Position = UDim2.new(xScale, offset, 0, 0)
		b.Size = UDim2.new(0.5, -4, 0, 32)
		b.Activated:Connect(function()
			showTab(name)
			render()
		end)
		return b
	end
	sellTab = tabButton("Sell", "Sell", 0, 0)
	deliveryTab = tabButton("Delivery", "Delivery", 0.5, 4)

	local function page(name: string): Frame
		local f = Instance.new("Frame")
		f.Name = name .. "Page"
		f.BackgroundTransparency = 1
		f.Position = UDim2.fromOffset(0, 42)
		f.Size = UDim2.new(1, 0, 1, -42)
		f.Parent = w.Body
		return f
	end
	local sell_ = page("Sell")
	sellPage = sell_
	local order = page("Delivery")
	deliveryPage = order

	local function line(y: number, height: number, size: number, color: Color3, font: Enum.Font): TextLabel
		local l = UIKit.label(order, "", size, color, font)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextWrapped = true
		l.TextTruncate = Enum.TextTruncate.None
		l.Position = UDim2.fromOffset(0, y)
		l.Size = UDim2.new(1, 0, 0, height)
		return l
	end
	orderTitle = line(50, 34, 22, UIKit.Colors.Gold, UIKit.Theme.Font)
	orderDetail = line(96, 36, 14, UIKit.Colors.Text, Enum.Font.GothamMedium)
	orderReward = line(146, 26, 15, UIKit.Colors.Money, Enum.Font.GothamBold)
	local action = UIKit.button(order, "", UIKit.Colors.Buy)
	action.Name = "DeliveryAction"
	action.TextSize = 18
	action.Position = UDim2.new(0, 0, 1, -44)
	action.Size = UDim2.new(1, 0, 0, 44)
	action.Activated:Connect(function()
		if action.Active then deliveryAction() end
	end)
	orderButton = action

	local tip = UIKit.label(sell_, "I buy hatched dinosaurs from your backpack. Caged ones keep earning money, so keep your best!", 12, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 32)
	tip.TextWrapped = true
	tip.TextTruncate = Enum.TextTruncate.None

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Dinosaurs"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 38)
	scroll.Size = UDim2.new(1, 0, 1, -86)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = sell_
	list = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local empty = UIKit.label(sell_, "No dinosaurs in your backpack. Hatch eggs in your cage!", 14, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.Position = UDim2.fromOffset(0, 120)
	empty.Size = UDim2.new(1, 0, 0, 30)
	empty.Visible = false
	emptyLabel = empty

	local sellAll = UIKit.button(sell_, "", UIKit.Colors.Buy)
	sellAll.Name = "SellAll"
	sellAll.TextSize = 15
	sellAll.Position = UDim2.new(0, 0, 1, -40)
	sellAll.Size = UDim2.new(1, 0, 0, 40)
	sellAll.Activated:Connect(function()
		if not sellAll.Active then return end
		local uids = {}
		for _, item in getDinosaurs() do
			table.insert(uids, item.ItemUID)
		end
		sell(uids)
	end)
	sellAllButton = sellAll

	showTab(tab)

	w.Close.Activated:Connect(function()
		DinoTraderController.close()
	end)
end

function DinoTraderController.close()
	if window then
		window.Gui.Enabled = false
	end
	counterPart = nil
end

function DinoTraderController.open(part: BasePart)
	if not window then return end
	counterPart = part
	window.Gui.Enabled = true
	render()
	task.spawn(function()
		local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
		local get = if folder then folder:FindFirstChild("GetDelivery") :: RemoteFunction? else nil
		if get then
			local ok, state = pcall(function()
				return get:InvokeServer()
			end)
			if ok then applyDelivery(state) end
		end
	end)
	task.spawn(function()
		while counterPart == part and window and window.Gui.Enabled do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not root or (root.Position - part.Position).Magnitude > CLOSE_DISTANCE then
				DinoTraderController.close()
				break
			end
			task.wait(0.3)
			if delivery and delivery.Name == nil then
				renderDelivery() -- the countdown
				if os.clock() >= readyAt + 0.5 then -- over: ask for the new order
					local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
					local get = if folder then folder:FindFirstChild("GetDelivery") :: RemoteFunction? else nil
					local ok, state = pcall(function()
						return (get :: RemoteFunction):InvokeServer()
					end)
					if ok then applyDelivery(state) end
				end
			end
		end
	end)
end

function DinoTraderController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))

	PlayerState.start()
	build()
	InventoryController.InventoryChanged:Connect(render)
	PlayerState.Changed:Connect(render)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local updated = events and events:WaitForChild("DeliveryUpdated", 10) :: RemoteEvent?
	if updated then
		updated.OnClientEvent:Connect(applyDelivery)
	end

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name ~= PROMPT_NAME then return end
		local part = prompt.Parent
		if part and part:IsA("BasePart") then
			DinoTraderController.open(part)
		end
	end)

	print("[DinoTraderController] Initialized.")
end

return DinoTraderController
