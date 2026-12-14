--!strict
--[[
	QuestController
	  - Mission tracker (top left, beside Roblox's buttons), kept small: a "QUESTS" header that folds the list and
	    one line per accepted mission. Only one mission is open at a time, showing what is
	    left to do; past MAX_LINES the rest hide behind "+N more". Hidden with no mission.
	  - Big banner for level ups and finished missions.
	  - Short toasts (HUDController.notify) for purchase feedback.
	  - The Fossil Delivery side quest, as its own line under the missions, and a "!"
	    over the Dino Trader while it has an order.
	Driven by the server: QuestUpdated (mission + progress) and ProgressNotice.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local ItemUtils = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ItemUtils"))

local QuestController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local HUDController = nil

local tracker: Frame? = nil
local bannerHolder: Frame? = nil

-- Tracker state (this session): the whole list folded, the one open mission (NpcID; nil =
-- the first unfinished one, "" = none) and whether the lines past MAX_LINES are shown
local trackerOpen = not UIKit.isCompact() -- starts folded on phones
local openNpc: string? = nil
local showAll = false
local lastQuests: { any } = {}
-- Fossil Delivery (DeliveryUpdated): the order, or the wait until readyAt (os.clock)
local delivery: any = nil
local deliveryReadyAt = 0
local deliveryOpen = false
local deliveryTimer: TextLabel? = nil

local TRACKER_W = 240
local HEAD_H, LINE_H, SUB_H = 22, 20, 16
local MAX_LINES = 3
local ROW_DARK = Color3.fromRGB(22, 28, 52)
local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "QuestGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- Mission tracker: a "QUESTS" header that folds the whole list, then one row per
	-- accepted NPC mission that opens its objectives. It sits in the free part of
	-- Roblox's top bar (right of the menu buttons), clear of the game's side buttons.
	local trackerGui = Instance.new("ScreenGui")
	trackerGui.Name = "QuestTrackerGui"
	trackerGui.ResetOnSpawn = false
	trackerGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	trackerGui.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	trackerGui.Parent = playerGui

	local frame = Instance.new("Frame")
	frame.Name = "QuestTracker"
	frame.Position = UDim2.fromOffset(24, 12)
	frame.Size = UDim2.fromOffset(TRACKER_W, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = trackerGui
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = frame

	-- Banner area (top centre)
	local holder = Instance.new("Frame")
	holder.Name = "Banners"
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.new(0.5, 0, 0, 150)
	holder.Size = UDim2.fromOffset(480, 100)
	holder.BackgroundTransparency = 1
	holder.Parent = gui

	tracker, bannerHolder = frame, holder
end

--- A clickable row of the tracker (header or mission line).
local function row(parent: Instance, order: number, height: number, color: Color3, transparency: number): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.Text = ""
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(TRACKER_W, height)
	b.BackgroundColor3 = color
	b.BackgroundTransparency = transparency
	b.BorderSizePixel = 0
	b.Parent = parent
	UIKit.corner(b, 6)
	UIKit.stroke(b, UIKit.Theme.Outline, 1.5)
	return b
end

--- A drawn arrow ("v", or "^" when `up`) at `right` pixels from the row's right edge: it
--- shows the row opens (the ▸ ▾ characters do not render in the game's fonts).
local function chevron(parent: Instance, right: number, up: boolean, color: Color3)
	local holder = Instance.new("Frame")
	holder.Name = "Chevron"
	holder.AnchorPoint = Vector2.new(1, 0.5)
	holder.Position = UDim2.new(1, -right, 0.5, 0)
	holder.Size = UDim2.fromOffset(12, 8)
	holder.BackgroundTransparency = 1
	holder.Parent = parent
	for side, x in { 3.8, 8.2 } do
		local arm = Instance.new("Frame")
		arm.AnchorPoint = Vector2.new(0.5, 0.5)
		arm.Position = UDim2.new(0, x, 0.5, 0)
		arm.Size = UDim2.fromOffset(7, 2)
		arm.Rotation = (if side == 1 then 45 else -45) * (if up then -1 else 1)
		arm.BackgroundColor3 = color
		arm.BorderSizePixel = 0
		arm.Parent = holder
	end
end

local renderTracker: () -> ()

local function waitText(): string
	local left = math.max(0, math.ceil(deliveryReadyAt - os.clock()))
	return string.format("%d:%02d", left // 60, left % 60)
end

--- The side quest line (and its two detail lines when open).
local function renderDelivery(frame: Frame, order: number)
	deliveryTimer = nil
	if not delivery then return end
	local waiting = delivery.Name == nil
	if not waiting and not delivery.Accepted then return end
	local ready = not waiting and delivery.Have >= delivery.Need

	local line = row(frame, order, LINE_H, ROW_DARK, 0.2)
	local title = UIKit.label(line, if waiting then "⏳ New delivery in" else string.format("Delivery · %d %s", delivery.Need, delivery.Name),
		12, if ready then UIKit.Colors.Money else UIKit.Colors.Gold, UIKit.Theme.Font)
	title.Position = UDim2.fromOffset(8, 0)
	title.Size = UDim2.new(1, -96, 1, 0)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local status = UIKit.label(line, if waiting then waitText() elseif ready then "Deliver!" else string.format("%d/%d", delivery.Have, delivery.Need),
		11, if ready then UIKit.Colors.Money else UIKit.Colors.SubText, UIKit.Theme.Font)
	status.TextXAlignment = Enum.TextXAlignment.Right
	status.AnchorPoint = Vector2.new(1, 0)
	status.Position = UDim2.new(1, -8, 0, 0)
	status.Size = UDim2.fromOffset(52, LINE_H)
	if waiting then
		deliveryTimer = status
		return
	end
	chevron(line, 66, deliveryOpen, UIKit.Colors.Text)
	line.Activated:Connect(function()
		deliveryOpen = not deliveryOpen
		renderTracker()
	end)
	if not deliveryOpen then return end
	for i, text in { "• Clean them, then go to the Dino Trader", "• Pays " .. ItemUtils.formatMoney(delivery.Money) .. "+ and " .. delivery.XP .. " XP" } do
		local sub = row(frame, order + i, SUB_H, ROW_DARK, 0.45)
		sub.Active = false
		local t = UIKit.label(sub, text, 11, UIKit.Colors.SubText)
		t.Position = UDim2.fromOffset(18, 0)
		t.Size = UDim2.new(1, -24, 1, 0)
		t.TextTruncate = Enum.TextTruncate.AtEnd
	end
end

function renderTracker()	local frame = tracker
	if not frame then return end
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local quests = lastQuests
	local accepted = delivery ~= nil and delivery.Accepted == true
	local waiting = delivery ~= nil and delivery.Name == nil -- the countdown to the next one
	frame.Visible = #quests > 0 or accepted or waiting
	if not frame.Visible then return end

	local ready = 0
	for _, q in quests do
		if q.Complete then ready += 1 end
	end

	-- header: folds the whole list
	local head = row(frame, 0, HEAD_H, UIKit.Colors.Panel, 0.15)
	local headText = UIKit.label(head, string.format("📜 QUESTS (%d)%s", #quests + (if accepted then 1 else 0), if ready > 0 then string.format("  ·  %d ready!", ready) else ""),
		13, UIKit.Colors.Gold, UIKit.Theme.Font)
	headText.Position = UDim2.fromOffset(8, 0)
	headText.Size = UDim2.new(1, -32, 1, 0)
	chevron(head, 8, trackerOpen, UIKit.Colors.Gold)
	head.Activated:Connect(function()
		trackerOpen = not trackerOpen
		renderTracker()
	end)
	if not trackerOpen then return end

	-- missions ready to turn in come first, so they are never hidden behind "+N more"
	local ordered = {}
	for _, complete in { true, false } do
		for _, q in quests do
			if (q.Complete == true) == complete then table.insert(ordered, q) end
		end
	end
	local open = openNpc
	if open == nil then
		for _, q in ordered do
			if not q.Complete then
				open = tostring(q.NpcID)
				break
			end
		end
	end

	local order = 1
	for index, q in ordered do
		if index > MAX_LINES and not showAll then break end
		local npcId = tostring(q.NpcID)
		local isOpen = open == npcId
		local objectives = if typeof(q.Objectives) == "table" then q.Objectives else {}

		-- mission line: opens its objectives (closing the other mission's)
		local line = row(frame, order, LINE_H, ROW_DARK, 0.2)
		order += 1
		local statusW = if q.Complete then 62 else 22
		chevron(line, statusW + 14, isOpen, UIKit.Colors.Text)
		local title = UIKit.label(line, string.format("%s · %s", tostring(q.NpcName), tostring(q.Title)),
			12, if q.Complete then UIKit.Colors.Money else UIKit.Colors.Text, UIKit.Theme.Font)
		title.Position = UDim2.fromOffset(8, 0)
		title.Size = UDim2.new(1, -(statusW + 38), 1, 0)
		title.TextTruncate = Enum.TextTruncate.AtEnd
		local doneCount = 0
		for _, o in objectives do
			if (tonumber(o.Current) or 0) >= (tonumber(o.Target) or 1) then doneCount += 1 end
		end
		local status = UIKit.label(line, if q.Complete then "✅ Turn in" else string.format("%d/%d", doneCount, #objectives),
			11, if q.Complete then UIKit.Colors.Money else UIKit.Colors.SubText, UIKit.Theme.Font)
		status.TextXAlignment = Enum.TextXAlignment.Right
		status.AnchorPoint = Vector2.new(1, 0)
		status.Position = UDim2.new(1, -8, 0, 0)
		status.Size = UDim2.fromOffset(statusW, LINE_H)
		line.Activated:Connect(function()
			openNpc = if isOpen then "" else npcId
			renderTracker()
		end)

		if isOpen then
			-- only what is left: finished objectives are counted on the mission line
			local left = {}
			if q.Complete then
				table.insert(left, { Text = "Talk to " .. tostring(q.NpcName) .. " to claim" })
			else
				for _, o in objectives do
					if (tonumber(o.Current) or 0) < (tonumber(o.Target) or 1) then table.insert(left, o) end
				end
			end
			for _, o in left do
				local sub = row(frame, order, SUB_H, ROW_DARK, 0.45)
				order += 1
				sub.Active = false
				local t = UIKit.label(sub, "• " .. tostring(o.Text), 11, UIKit.Colors.SubText)
				t.Position = UDim2.fromOffset(18, 0)
				t.Size = UDim2.new(1, -74, 1, 0)
				t.TextTruncate = Enum.TextTruncate.AtEnd
				if o.Target then
					local c = UIKit.label(sub, string.format("%d/%d", tonumber(o.Current) or 0, tonumber(o.Target) or 1), 11, UIKit.Colors.Text)
					c.TextXAlignment = Enum.TextXAlignment.Right
					c.AnchorPoint = Vector2.new(1, 0)
					c.Position = UDim2.new(1, -8, 0, 0)
					c.Size = UDim2.fromOffset(48, SUB_H)
				end
			end
		end
	end

	if #ordered > MAX_LINES then
		local more = row(frame, order, SUB_H, ROW_DARK, 0.2)
		local t = UIKit.label(more, if showAll then "show less" else string.format("+%d more", #ordered - MAX_LINES), 11, UIKit.Colors.SubText)
		t.Position = UDim2.fromOffset(8, 0)
		t.Size = UDim2.new(1, -16, 1, 0)
		t.TextXAlignment = Enum.TextXAlignment.Center
		chevron(more, 8, showAll, UIKit.Colors.SubText)
		more.Activated:Connect(function()
			showAll = not showAll
			renderTracker()
		end)
	end
	renderDelivery(frame, order + 1)
end
-- Over the Dino Trader: "!" while an order waits to be accepted, "?" when the accepted
-- one can be handed in
local TRADER_MARK_HEIGHT = 11 -- studs above the counter, clear of the tent's canopy
local traderMark: BillboardGui? = nil

local function updateTraderMark()
	local tent = workspace:FindFirstChild("DinoTrader")
	local counter = tent and tent:FindFirstChild("CounterTop")
	local gui = traderMark
	if not gui or not gui.Parent then
		gui = Instance.new("BillboardGui")
		gui.Name = "DeliveryMark"
		gui.Size = UDim2.fromOffset(170, 70)
		gui.MaxDistance = 250
		gui.ResetOnSpawn = false
		local mark = UIKit.label(gui, "!", 58, UIKit.Colors.Gold, UIKit.Theme.Font)
		mark.Name = "Mark"
		mark.TextXAlignment = Enum.TextXAlignment.Center
		mark.Size = UDim2.fromScale(1, 1)
		UIKit.textStroke(mark, 4)
		gui.Parent = playerGui
		traderMark = gui
		-- a gentle bob, so it catches the eye
		gui.StudsOffsetWorldSpace = Vector3.new(0, TRADER_MARK_HEIGHT, 0)
		TweenService:Create(gui, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ StudsOffsetWorldSpace = Vector3.new(0, TRADER_MARK_HEIGHT + 1, 0) }):Play()
	end
	-- the tent may stream in later
	gui.Adornee = counter :: BasePart?
	local offer = delivery ~= nil and delivery.Name ~= nil and not delivery.Accepted
	local ready = delivery ~= nil and delivery.Name ~= nil and delivery.Accepted and delivery.Have >= delivery.Need
	local waiting = delivery ~= nil and delivery.Name == nil
	gui.Enabled = counter ~= nil and (offer or ready or waiting)
	local label = gui:FindFirstChild("Mark") :: TextLabel?
	if label and gui.Enabled then
		label.Text = if waiting then "⏳ " .. waitText() elseif ready then "?" else "!"
		label.TextSize = if waiting then 30 else 58
		label.TextColor3 = if waiting then Color3.new(1, 1, 1) elseif ready then UIKit.Colors.Money else UIKit.Colors.Gold
	end
end
local function updateDelivery(state: any)
	if typeof(state) ~= "table" then return end
	delivery = state
	deliveryReadyAt = os.clock() + (tonumber(state.ReadyIn) or 0)
	renderTracker()
	updateTraderMark()
end

local function updateCard(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.Quests) ~= "table" then return end
	lastQuests = payload.Quests
	renderTracker()
end

-- Banners arrive together (level up + mission + discovery + milestone): show them in turn.
local bannerQueue: { { string | Color3 } } = {}
local bannerBusy = false
local showBanner: (string, string, Color3, number) -> ()

local function queueBanner(titleText: string, subText: string, color: Color3)
	table.insert(bannerQueue, { titleText, subText, color })
	if bannerBusy then return end
	bannerBusy = true
	task.spawn(function()
		while #bannerQueue > 0 do
			local entry = table.remove(bannerQueue, 1) :: any
			-- shorter when more are waiting
			local hold = if #bannerQueue > 0 then 2 else 3
			showBanner(entry[1], entry[2], entry[3], hold)
			task.wait(hold + 0.4)
		end
		bannerBusy = false
	end)
end

function showBanner(titleText: string, subText: string, color: Color3, hold: number)
	local holder = bannerHolder
	if not holder then return end
	for _, old in holder:GetChildren() do
		old:Destroy()
	end

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(0.8, 0.8)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BorderSizePixel = 0
	frame.Parent = holder
	UIKit.corner(frame, 14)
	UIKit.stroke(frame, UIKit.Theme.Outline, 4)
	-- coloured top half, like a title bar
	local band = Instance.new("Frame")
	band.Size = UDim2.fromScale(1, 0.56)
	band.BackgroundColor3 = color
	band.BorderSizePixel = 0
	band.Parent = frame
	UIKit.corner(band, 14)
	UIKit.gradient(band, 0.35)

	local big = Instance.new("TextLabel")
	big.BackgroundTransparency = 1
	big.Position = UDim2.fromScale(0.04, 0.06)
	big.Size = UDim2.fromScale(0.92, 0.46)
	big.Font = UIKit.Theme.Font
	big.TextScaled = true
	big.TextColor3 = Color3.new(1, 1, 1)
	big.Text = titleText
	big.ZIndex = 2
	big.Parent = frame
	UIKit.textStroke(big, 3)

	local small = Instance.new("TextLabel")
	small.BackgroundTransparency = 1
	small.Position = UDim2.new(0, 12, 0.6, 0)
	small.Size = UDim2.new(1, -24, 0.3, 0)
	small.Font = UIKit.Theme.Font
	small.TextScaled = true
	small.TextColor3 = UIKit.Colors.Text
	small.Text = subText
	small.Parent = frame
	UIKit.textStroke(small, 1.5)

	-- Pop in, hold, fade out
	TweenService:Create(frame, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(1, 1),
	}):Play()
	task.delay(hold, function()
		if not frame.Parent then return end
		-- shrink away (strokes and the colour band go with it)
		local out = TweenService:Create(frame, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
			Size = UDim2.fromScale(0, 0),
		})
		out.Completed:Connect(function()
			frame:Destroy()
		end)
		out:Play()
	end)
end

--- Server notices: big ones go to the banner queue, the rest to a HUD toast.
local function onNotice(notice: any)
	if typeof(notice) ~= "table" then return end
	local kind, title, text = notice.Kind, tostring(notice.Title or ""), tostring(notice.Text or "")
	if kind == "LevelUp" then
		queueBanner(title, text, UIKit.Colors.Gold)
	elseif kind == "Quest" then
		queueBanner(title, text, UIKit.Colors.Money)
	elseif kind == "Discovery" then
		-- Dinosaur Index: a species was placed in a cage for the first time, or a milestone
		queueBanner(title, text, Color3.fromRGB(80, 170, 255))
	elseif HUDController then
		local message = if text ~= "" then title .. " — " .. text else title
		HUDController.notify(message, if kind == "Error" then UIKit.Colors.Danger else UIKit.Colors.Money)
	end
end

function QuestController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	build()

	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
	local questRemote = remotes:WaitForChild("QuestUpdated", 10) :: RemoteEvent?
	local noticeRemote = remotes:WaitForChild("ProgressNotice", 10) :: RemoteEvent?
	if questRemote then
		questRemote.OnClientEvent:Connect(updateCard)
	end
	if noticeRemote then
		noticeRemote.OnClientEvent:Connect(onNotice)
	end

	local deliveryRemote = remotes:WaitForChild("DeliveryUpdated", 10) :: RemoteEvent?
	if deliveryRemote then
		deliveryRemote.OnClientEvent:Connect(updateDelivery)
	end
	task.spawn(function()
		local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
		local get = functions and functions:WaitForChild("GetDelivery", 10) :: RemoteFunction?
		local function fetch()
			if not get then return end
			local ok, state = pcall(function()
				return get:InvokeServer()
			end)
			if ok then updateDelivery(state) end
		end
		fetch()
		while true do
			task.wait(1)
			-- the countdown is over: ask for the new order (the server makes it on request)
			if delivery and delivery.Name == nil and os.clock() >= deliveryReadyAt + 0.5 then
				fetch()
			end
			updateTraderMark()
			if deliveryTimer and deliveryTimer.Parent then
				deliveryTimer.Text = waitText()
			end
		end
	end)

	print("[QuestController] Initialized.")
end

return QuestController
