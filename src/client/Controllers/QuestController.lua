--!strict
--[[
	QuestController
	  - Mission card under the HUD stats: current mission, progress bar, reward.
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

local card: Frame? = nil
local header: TextLabel? = nil
local titleLabel: TextLabel? = nil
local progressLabel: TextLabel? = nil
local fill: Frame? = nil
local bannerHolder: Frame? = nil

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "QuestGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- Mission card, right under the HUD stats panel (16, 16, 240 × 110)
	local frame = Instance.new("Frame")
	frame.Name = "MissionCard"
	frame.Position = UDim2.fromOffset(16, 134)
	frame.Size = UDim2.fromOffset(240, 74)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BackgroundTransparency = 0.15
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	UIKit.corner(frame, 10)
	UIKit.stroke(frame)

	local h = UIKit.label(frame, "MISSION", 11, UIKit.Colors.Gold, Enum.Font.GothamBold)
	h.Position = UDim2.fromOffset(10, 6)
	h.Size = UDim2.new(1, -20, 0, 14)

	local t = UIKit.label(frame, "", 13, UIKit.Colors.Text, Enum.Font.GothamBold)
	t.Position = UDim2.fromOffset(10, 21)
	t.Size = UDim2.new(1, -20, 0, 18)

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(10, 45)
	track.Size = UDim2.new(1, -20, 0, 8)
	track.BackgroundColor3 = UIKit.Colors.Card
	track.BorderSizePixel = 0
	track.Parent = frame
	UIKit.corner(track, 4)

	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(0, 1)
	f.BackgroundColor3 = UIKit.Colors.Gold
	f.BorderSizePixel = 0
	f.Parent = track
	UIKit.corner(f, 4)

	local p = UIKit.label(frame, "", 11, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	p.Position = UDim2.fromOffset(10, 56)
	p.Size = UDim2.new(1, -20, 0, 14)

	-- Banner area (top centre)
	local holder = Instance.new("Frame")
	holder.Name = "Banners"
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.new(0.5, 0, 0, 90)
	holder.Size = UDim2.fromOffset(460, 90)
	holder.BackgroundTransparency = 1
	holder.Parent = gui

	card, header, titleLabel, progressLabel, fill, bannerHolder = frame, h, t, p, f, holder
end

local function updateCard(payload: any)
	if not card or not header or not titleLabel or not progressLabel or not fill then return end
	if typeof(payload) ~= "table" then return end
	card.Visible = true
	if payload.Done then
		header.Text = "MISSIONS"
		titleLabel.Text = "All missions complete!"
		progressLabel.Text = "Keep growing your park"
		fill.Size = UDim2.fromScale(1, 1)
		return
	end
	header.Text = string.format("MISSION %d/%d", payload.Index or 0, payload.Total or 0)
	titleLabel.Text = tostring(payload.Title or "")
	local current, target = tonumber(payload.Current) or 0, math.max(1, tonumber(payload.Target) or 1)
	progressLabel.Text = string.format("%d / %d   ·   Reward $%d", current, target, tonumber(payload.Reward) or 0)
	TweenService:Create(fill, TweenInfo.new(0.3), { Size = UDim2.fromScale(math.clamp(current / target, 0, 1), 1) }):Play()
end

local function showBanner(titleText: string, subText: string, color: Color3)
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
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.Parent = holder
	UIKit.corner(frame, 14)
	UIKit.stroke(frame, color, 2)

	local big = Instance.new("TextLabel")
	big.BackgroundTransparency = 1
	big.Position = UDim2.fromScale(0, 0.06)
	big.Size = UDim2.fromScale(1, 0.5)
	big.Font = Enum.Font.FredokaOne
	big.TextScaled = true
	big.TextColor3 = color
	big.Text = titleText
	big.Parent = frame

	local small = Instance.new("TextLabel")
	small.BackgroundTransparency = 1
	small.Position = UDim2.new(0, 12, 0.58, 0)
	small.Size = UDim2.new(1, -24, 0.32, 0)
	small.Font = Enum.Font.GothamBold
	small.TextScaled = true
	small.TextColor3 = UIKit.Colors.Text
	small.Text = subText
	small.Parent = frame

	-- Pop in, hold, fade out
	TweenService:Create(frame, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(1, 1),
	}):Play()
	task.delay(3, function()
		if not frame.Parent then return end
		local info = TweenInfo.new(0.5)
		TweenService:Create(frame, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(big, info, { TextTransparency = 1 }):Play()
		TweenService:Create(small, info, { TextTransparency = 1 }):Play()
		task.delay(0.6, function()
			frame:Destroy()
		end)
	end)
end

local function onNotice(notice: any)
	if typeof(notice) ~= "table" then return end
	local kind, title, text = notice.Kind, tostring(notice.Title or ""), tostring(notice.Text or "")
	if kind == "LevelUp" then
		showBanner(title, text, UIKit.Colors.Gold)
	elseif kind == "Quest" then
		showBanner(title, text, UIKit.Colors.Money)
	elseif kind == "Discovery" then
		-- Dinosaur Index: a species was placed in a cage for the first time
		showBanner(title, text, Color3.fromRGB(80, 170, 255))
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
