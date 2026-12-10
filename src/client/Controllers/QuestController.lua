--!strict
--[[
	QuestController
	  - Mission tracker (top centre): the NPC missions the player accepted, as a nested
	    cascade: the "QUESTS" header folds the list, each mission line folds its
	    objectives. Hidden while no mission is accepted.
	  - Big banner for level ups and finished missions.
	  - Short toasts (HUDController.notify) for purchase feedback.
	Driven by the server: QuestUpdated (mission + progress) and ProgressNotice.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))

local QuestController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local HUDController = nil

local tracker: Frame? = nil
local bannerHolder: Frame? = nil

-- Tracker state (this session): the whole list folded, and each mission's objectives folded
local trackerOpen = true
local folded: { [string]: boolean } = {} -- NpcID → objectives hidden
local lastQuests: { any } = {}

local TRACKER_W = 330
local ROW_DARK = Color3.fromRGB(22, 28, 52)

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "QuestGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- Mission tracker (top centre): a "QUESTS" header that folds the whole list, then
	-- one row per accepted NPC mission that folds its objectives (a nested cascade).
	local frame = Instance.new("Frame")
	frame.Name = "QuestTracker"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, 6)
	frame.Size = UDim2.fromOffset(TRACKER_W, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 3)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = frame

	-- Banner area (top centre, under the mission line)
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
	UIKit.corner(b, 8)
	UIKit.stroke(b, UIKit.Theme.Outline, 2)
	return b
end

local function renderTracker()
	local frame = tracker
	if not frame then return end
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local quests = lastQuests
	frame.Visible = #quests > 0
	if #quests == 0 then return end

	local ready = 0
	for _, q in quests do
		if q.Complete then ready += 1 end
	end

	-- header: folds the whole list
	local head = row(frame, 0, 30, UIKit.Colors.Panel, 0.15)
	local headText = UIKit.label(head, string.format("📜 QUESTS (%d)%s", #quests, if ready > 0 then string.format("  ·  %d ready!", ready) else ""),
		17, UIKit.Colors.Gold, UIKit.Theme.Font)
	headText.Position = UDim2.fromOffset(10, 0)
	headText.Size = UDim2.new(1, -40, 1, 0)
	local headArrow = UIKit.label(head, if trackerOpen then "▾" else "▸", 18, UIKit.Colors.Text, UIKit.Theme.Font)
	headArrow.TextXAlignment = Enum.TextXAlignment.Right
	headArrow.AnchorPoint = Vector2.new(1, 0)
	headArrow.Position = UDim2.new(1, -10, 0, 0)
	headArrow.Size = UDim2.new(0, 24, 1, 0)
	head.Activated:Connect(function()
		trackerOpen = not trackerOpen
		renderTracker()
	end)
	if not trackerOpen then return end

	local order = 1
	for _, q in quests do
		local npcId = tostring(q.NpcID)
		local isFolded = folded[npcId] == true
		local objectives = if typeof(q.Objectives) == "table" then q.Objectives else {}

		-- mission line: folds its objectives
		local line = row(frame, order, 26, ROW_DARK, 0.2)
		order += 1
		local title = UIKit.label(line, string.format("%s %s · %s", if isFolded then "▸" else "▾", tostring(q.NpcName), tostring(q.Title)),
			14, if q.Complete then UIKit.Colors.Money else UIKit.Colors.Text, UIKit.Theme.Font)
		title.Position = UDim2.fromOffset(10, 0)
		title.Size = UDim2.new(1, -110, 1, 0)
		local doneCount = 0
		for _, o in objectives do
			if (tonumber(o.Current) or 0) >= (tonumber(o.Target) or 1) then doneCount += 1 end
		end
		local status = UIKit.label(line, if q.Complete then "✅ Turn in" else string.format("%d/%d", doneCount, #objectives),
			13, if q.Complete then UIKit.Colors.Money else UIKit.Colors.SubText, UIKit.Theme.Font)
		status.TextXAlignment = Enum.TextXAlignment.Right
		status.AnchorPoint = Vector2.new(1, 0)
		status.Position = UDim2.new(1, -10, 0, 0)
		status.Size = UDim2.fromOffset(96, 26)
		line.Activated:Connect(function()
			folded[npcId] = not isFolded
			renderTracker()
		end)

		if not isFolded then
			if q.Complete then
				local hint = row(frame, order, 20, ROW_DARK, 0.45)
				order += 1
				hint.Active = false
				local t = UIKit.label(hint, "Talk to " .. tostring(q.NpcName) .. " to claim", 12, UIKit.Colors.Money)
				t.Position = UDim2.fromOffset(26, 0)
				t.Size = UDim2.new(1, -36, 1, 0)
			else
				for _, o in objectives do
					local current, target = tonumber(o.Current) or 0, math.max(1, tonumber(o.Target) or 1)
					local done = current >= target
					local sub = row(frame, order, 20, ROW_DARK, 0.45)
					order += 1
					sub.Active = false
					local t = UIKit.label(sub, (if done then "✓ " else "• ") .. tostring(o.Text), 12,
						if done then UIKit.Colors.Money else UIKit.Colors.SubText)
					t.Position = UDim2.fromOffset(26, 0)
					t.Size = UDim2.new(1, -110, 1, 0)
					local c = UIKit.label(sub, string.format("%d/%d", current, target), 12,
						if done then UIKit.Colors.Money else UIKit.Colors.Text)
					c.TextXAlignment = Enum.TextXAlignment.Right
					c.AnchorPoint = Vector2.new(1, 0)
					c.Position = UDim2.new(1, -10, 0, 0)
					c.Size = UDim2.fromOffset(80, 20)
				end
			end
		end
	end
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

	print("[QuestController] Initialized.")
end

return QuestController
