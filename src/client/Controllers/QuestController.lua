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

	-- Mission line (top centre): small gold "MISSION 1/15", the mission in compact
	-- outlined text, and a slim progress bar with the count and the reward.
	local frame = Instance.new("Frame")
	frame.Name = "MissionCard"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, 6)
	frame.Size = UDim2.fromOffset(460, 70)
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = gui

	local h = UIKit.label(frame, "MISSION", 13, UIKit.Colors.Gold, UIKit.Theme.Font)
	h.TextXAlignment = Enum.TextXAlignment.Center
	h.Position = UDim2.fromOffset(0, 0)
	h.Size = UDim2.new(1, 0, 0, 16)

	local t = UIKit.label(frame, "", 22, UIKit.Colors.Text, UIKit.Theme.Font)
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.Position = UDim2.fromOffset(0, 16)
	t.Size = UDim2.new(1, 0, 0, 28)
	local tStroke = t:FindFirstChildOfClass("UIStroke")
	if tStroke then tStroke.Thickness = 2.5 end

	local track = Instance.new("Frame")
	track.AnchorPoint = Vector2.new(0.5, 0)
	track.Position = UDim2.new(0.5, 0, 0, 48)
	track.Size = UDim2.fromOffset(200, 18)
	track.BackgroundColor3 = Color3.fromRGB(30, 36, 60)
	track.BorderSizePixel = 0
	track.Parent = frame
	UIKit.corner(track, 9)
	UIKit.stroke(track, UIKit.Theme.Outline, 2)

	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(0, 1)
	f.BackgroundColor3 = UIKit.Colors.Gold
	f.BorderSizePixel = 0
	f.Parent = track
	UIKit.corner(f, 9)
	UIKit.gradient(f, 0.3)

	local p = UIKit.label(track, "", 12, UIKit.Colors.Text, UIKit.Theme.Font)
	p.TextXAlignment = Enum.TextXAlignment.Center
	p.Size = UDim2.fromScale(1, 1)
	p.ZIndex = 2

	-- Banner area (top centre, under the mission line)
	local holder = Instance.new("Frame")
	holder.Name = "Banners"
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.Position = UDim2.new(0.5, 0, 0, 150)
	holder.Size = UDim2.fromOffset(480, 100)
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
	progressLabel.Text = string.format("%d / %d   ·   💵 $%d   ⭐ %d XP", current, target, tonumber(payload.Reward) or 0, tonumber(payload.XP) or 0)
	TweenService:Create(fill, TweenInfo.new(0.3), { Size = UDim2.fromScale(math.clamp(current / target, 0, 1), 1) }):Play()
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
