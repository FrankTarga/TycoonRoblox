--!strict
--[[
	TradeController
	Trading UI (server: TradeService, which validates everything):
	  - "Trocar" side button: list of players in the server, "ASK TO TRADE" on each.
	  - Invite popup: "<Fulano> quer trocar com você" — Aceitar / Recusar (30 s).
	  - Trade window: my items (click to add/remove from my offer), my offer and their
	    offer with names, tags and value, PRONTO / cancel. When both are ready a 5 s
	    countdown runs; any change to an offer clears "ready" on both sides and the
	    other player is warned (anti-scam).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local TradeController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local OUTLINE = Color3.fromRGB(20, 20, 30)
local PINK = Color3.fromRGB(220, 90, 150)

local HUDController = nil
local InventoryController = nil

local sideGui: ScreenGui? = nil
local pickWindow: UIKit.Window? = nil
local pickList: ScrollingFrame? = nil
local tradeWindow: UIKit.Window? = nil
local columns: { [string]: ScrollingFrame } = {}
local readyButton: TextButton? = nil
local statusLabel: TextLabel? = nil
local state: any = nil
local busy = false

local function call(name: string, ...: any): any
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = folder and folder:FindFirstChild(name) :: RemoteFunction?
	if not remote or busy then return nil end
	busy = true
	local args = table.pack(...)
	local ok, result = pcall(function()
		return remote:InvokeServer(table.unpack(args, 1, args.n))
	end)
	busy = false
	if ok and typeof(result) == "table" then
		if result.Success == false and HUDController then
			HUDController.notify(tostring(result.Message), UIKit.Colors.Danger)
		end
		return result
	end
	return nil
end

local function notify(text: string, good: boolean)
	if HUDController then
		HUDController.notify(text, if good then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

local function clear(frame: Instance)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") and not child:IsA("UIListLayout") then child:Destroy() end
	end
end

local function scroll(parent: Instance, position: UDim2, size: UDim2): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
	s.BorderSizePixel = 0
	s.Position = position
	s.Size = size
	s.ScrollBarThickness = 6
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new()
	s.Parent = parent
	UIKit.corner(s, 8)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = s
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 4)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = s
	return s
end

--- One item row: name (rarity colour), size/skin tags and value.
local function itemRow(parent: Instance, item: any, order: number, onClick: (() -> ())?, highlight: boolean?)
	local row = Instance.new("TextButton")
	row.AutoButtonColor = onClick ~= nil
	row.Text = ""
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, 40)
	row.BackgroundColor3 = if highlight then UIKit.Colors.CardHighlight else UIKit.Colors.Card
	row.Parent = parent
	UIKit.corner(row, 6)
	local name = UIKit.label(row, ItemUtils.getDisplayName(item), 13, ItemUtils.getRarityColor(item), Enum.Font.GothamBold)
	name.Position = UDim2.fromOffset(8, 2)
	name.Size = UDim2.new(1, -16, 0, 20)
	local tags = ItemUtils.getVariantTags(item)
	local value = ItemUtils.getSellPrice(item)
	local info = UIKit.label(row, string.format("%s · %s · worth %s", item.ItemType, tostring(tags), ItemUtils.formatMoney(value)), 11, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	info.Position = UDim2.fromOffset(8, 21)
	info.Size = UDim2.new(1, -16, 0, 16)
	if onClick then
		row.Activated:Connect(onClick)
	end
end

local function offerValue(items: { any }): number
	local total = 0
	for _, item in items do
		total += ItemUtils.getSellPrice(item)
	end
	return total
end

-------------------------------------------------------------------------
-- TRADE WINDOW
-------------------------------------------------------------------------

local function myOfferUIDs(): { string }
	local uids = {}
	if state then
		for _, item in state.MyOffer do
			table.insert(uids, item.ItemUID)
		end
	end
	return uids
end

local function toggleOffer(uid: string)
	local uids = myOfferUIDs()
	local index = table.find(uids, uid)
	if index then
		table.remove(uids, index)
	else
		if state and #uids >= state.MaxItems then
			notify(string.format("At most %d items", state.MaxItems), false)
			return
		end
		table.insert(uids, uid)
	end
	call("TradeSetOffer", uids)
end

local function render()
	local w = tradeWindow
	if not w then return end
	if not state then
		w.Gui.Enabled = false
		return
	end
	w.Gui.Enabled = true
	w.HeaderRight.Text = "with " .. tostring(state.OtherName)

	local offered: { [string]: boolean } = {}
	for _, item in state.MyOffer do offered[item.ItemUID] = true end

	local mine = columns.Mine
	clear(mine)
	for i, item in InventoryController.getInventory() do
		if ItemUtils.isTradeable(item) then -- eggs never leave their owner
			itemRow(mine, item, i, function() toggleOffer(item.ItemUID) end, offered[item.ItemUID])
		end
	end

	local my = columns.MyOffer
	clear(my)
	for i, item in state.MyOffer do
		itemRow(my, item, i, function() toggleOffer(item.ItemUID) end, true)
	end
	local their = columns.TheirOffer
	clear(their)
	for i, item in state.TheirOffer do
		itemRow(their, item, i, nil, false)
	end

	local myTitle = my.Parent and my.Parent:FindFirstChild("MyOfferTitle") :: TextLabel?
	if myTitle then
		myTitle.Text = string.format("Your offer (%s)%s", ItemUtils.formatMoney(offerValue(state.MyOffer)), if state.MyReady then " ✔" else "")
	end
	local theirTitle = their.Parent and their.Parent:FindFirstChild("TheirOfferTitle") :: TextLabel?
	if theirTitle then
		theirTitle.Text = string.format("%s's offer (%s)%s", tostring(state.OtherName), ItemUtils.formatMoney(offerValue(state.TheirOffer)), if state.TheirReady then " ✔" else "")
	end

	if readyButton then
		if state.MyReady then
			UIKit.setButton(readyButton, "UNREADY", UIKit.Colors.Disabled, true)
		else
			UIKit.setButton(readyButton, "READY", UIKit.Colors.Buy, true)
		end
	end
	if statusLabel then
		if state.ConfirmAt then
			-- Same synced clock as the server; never shows more than the 10 s cap
			local left = math.clamp(math.ceil(state.ConfirmAt - workspace:GetServerTimeNow()), 0, 10)
			statusLabel.Text = string.format("Confirming in %ds… check the items!", left)
			statusLabel.TextColor3 = UIKit.Colors.Gold
		elseif state.MyReady and not state.TheirReady then
			statusLabel.Text = "Waiting for " .. tostring(state.OtherName) .. " to be ready"
			statusLabel.TextColor3 = UIKit.Colors.SubText
		elseif state.TheirReady then
			statusLabel.Text = tostring(state.OtherName) .. " is ready"
			statusLabel.TextColor3 = UIKit.Colors.Money
		else
			statusLabel.Text = "Click your items to offer them. Any change resets READY."
			statusLabel.TextColor3 = UIKit.Colors.SubText
		end
	end
end

local function buildTradeWindow()
	local w = UIKit.window(playerGui, "TradeGui", "🤝 TRADE", 860, 470)
	tradeWindow = w
	w.Gui.Enabled = false
	local colW = 1 / 3
	local titles = { { "Mine", "Your items (click to offer)" }, { "MyOffer", "Your offer" }, { "TheirOffer", "Their offer" } }
	for i, t in titles do
		local title = UIKit.label(w.Body, t[2], 14, UIKit.Colors.Gold, Enum.Font.FredokaOne)
		title.Name = t[1] .. "Title"
		title.Position = UDim2.new(colW * (i - 1), 4, 0, 0)
		title.Size = UDim2.new(colW, -8, 0, 22)
		columns[t[1]] = scroll(w.Body, UDim2.new(colW * (i - 1), 4, 0, 26), UDim2.new(colW, -8, 1, -96))
	end
	local status = UIKit.label(w.Body, "", 13, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	status.Position = UDim2.new(0, 4, 1, -64)
	status.Size = UDim2.new(1, -8, 0, 18)
	statusLabel = status
	local ready = UIKit.button(w.Body, "READY", UIKit.Colors.Buy)
	ready.Font = Enum.Font.FredokaOne
	ready.TextSize = 18
	ready.Position = UDim2.new(0.5, -210, 1, -42)
	ready.Size = UDim2.fromOffset(240, 40)
	ready.Activated:Connect(function()
		if state then call("TradeSetReady", not state.MyReady) end
	end)
	readyButton = ready
	local cancel = UIKit.button(w.Body, "CANCEL TRADE", UIKit.Colors.Danger)
	cancel.Font = Enum.Font.FredokaOne
	cancel.TextSize = 16
	cancel.Position = UDim2.new(0.5, 40, 1, -42)
	cancel.Size = UDim2.fromOffset(170, 40)
	cancel.Activated:Connect(function() call("TradeCancel") end)
	w.Close.Activated:Connect(function() call("TradeCancel") end)
end

-------------------------------------------------------------------------
-- PLAYER PICKER + INVITES
-------------------------------------------------------------------------

local function refreshPicker()
	local list = pickList
	if not list then return end
	clear(list)
	local n = 0
	for _, p in Players:GetPlayers() do
		if p ~= player then
			n += 1
			local row = Instance.new("Frame")
			row.LayoutOrder = n
			row.Size = UDim2.new(1, 0, 0, 48)
			row.BackgroundColor3 = UIKit.Colors.Card
			row.Parent = list
			UIKit.corner(row, 8)
			local name = UIKit.label(row, p.DisplayName, 16, UIKit.Colors.Text, Enum.Font.FredokaOne)
			name.Position = UDim2.fromOffset(10, 0)
			name.Size = UDim2.new(1, -160, 1, 0)
			local ask = UIKit.button(row, "ASK TO TRADE", PINK)
			ask.Font = Enum.Font.FredokaOne
			ask.TextSize = 14
			ask.AnchorPoint = Vector2.new(1, 0.5)
			ask.Position = UDim2.new(1, -6, 0.5, 0)
			ask.Size = UDim2.fromOffset(130, 36)
			local userId = p.UserId
			ask.Activated:Connect(function()
				local result = call("TradeRequest", userId)
				if result and result.Success then
					notify(tostring(result.Message), true)
					if pickWindow then pickWindow.Gui.Enabled = false end
				end
			end)
		end
	end
	if n == 0 then
		local empty = UIKit.label(list, "No other players in the server. Invite friends!", 14, UIKit.Colors.SubText)
		empty.Size = UDim2.new(1, 0, 0, 30)
	end
end

local function showInvite(data: any)
	if typeof(data) ~= "table" or not sideGui then return end
	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, 150)
	card.Size = UDim2.fromOffset(380, 110)
	card.BackgroundColor3 = UIKit.Colors.Panel
	card.Parent = sideGui
	UIKit.corner(card, 12)
	UIKit.stroke(card, PINK, 3)
	local text = UIKit.label(card, string.format("🤝 %s wants to trade with you!", tostring(data.FromName)), 16, UIKit.Colors.Text, Enum.Font.FredokaOne)
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.Position = UDim2.fromOffset(10, 8)
	text.Size = UDim2.new(1, -20, 0, 30)
	local accept = UIKit.button(card, "ACCEPT", UIKit.Colors.Buy)
	accept.Position = UDim2.new(0, 20, 1, -56)
	accept.Size = UDim2.new(0.5, -30, 0, 42)
	local decline = UIKit.button(card, "DECLINE", UIKit.Colors.Danger)
	decline.Position = UDim2.new(0.5, 10, 1, -56)
	decline.Size = UDim2.new(0.5, -30, 0, 42)
	local from = data.FromUserId
	accept.Activated:Connect(function()
		card:Destroy()
		call("TradeRespond", from, true)
	end)
	decline.Activated:Connect(function()
		card:Destroy()
		call("TradeRespond", from, false)
	end)
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = card
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(tonumber(data.ExpiresIn) or 30, function()
		if card.Parent then card:Destroy() end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function TradeController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))

	local gui = Instance.new("ScreenGui")
	gui.Name = "TradeSideGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 7
	gui.Parent = playerGui
	sideGui = gui

	-- in the right column's Social menu
	local social = UIKit.sideMenu("SocialButton", "👥", "Social", Color3.fromRGB(70, 190, 90), "Right", 3)
	local button = UIKit.menuButton(social, "TradeButton", "🤝", "Trade", PINK, 3)

	local w = UIKit.window(playerGui, "TradePickGui", "🤝 TRADE WITH…", 420, 380)
	pickWindow = w
	pickList = scroll(w.Body, UDim2.new(), UDim2.fromScale(1, 1))
	w.Close.Activated:Connect(function() w.Gui.Enabled = false end)
	button.Activated:Connect(function()
		w.Gui.Enabled = not w.Gui.Enabled
		if w.Gui.Enabled then refreshPicker() end
	end)

	buildTradeWindow()

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local updated = events and events:WaitForChild("TradeUpdated", 10) :: RemoteEvent?
	if updated then
		updated.OnClientEvent:Connect(function(newState)
			state = if typeof(newState) == "table" then newState else nil
			render()
		end)
	end
	local invite = events and events:WaitForChild("TradeInvite", 10) :: RemoteEvent?
	if invite then
		invite.OnClientEvent:Connect(showInvite)
	end
	InventoryController.InventoryChanged:Connect(function()
		if state then render() end
	end)
	-- countdown text
	task.spawn(function()
		while true do
			task.wait(0.5)
			if state and state.ConfirmAt then render() end
		end
	end)

	print("[TradeController] Initialized.")
end

return TradeController
