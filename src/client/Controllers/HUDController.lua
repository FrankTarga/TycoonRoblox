--!strict
--[[
	HUDController
	Client-side head-up display (HUD) for Dinosaur Fossil Tycoon.

	Displays in real-time:
	  1. Currency balance ($).
	  2. Player Level and XP progress bar, and under it the next Level Reward
	     ("🎁 Lv 6: $300 + 1 fossil (Large+)  ·  🔓 …"): there is always a goal in sight.
	  3. Equipped shovel and brush names, and the active money / XP multipliers
	     (attributes "MoneyBoost" / "XPBoost", set by QuestService).
	  4. Floating on-screen notification messages for actions, discoveries, and leveling up.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local RewardConfig = require(ReplicatedStorage.Configurations.RewardConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local HUDController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local screenGui: ScreenGui? = nil
local moneyLabel: TextLabel? = nil
local levelLabel: TextLabel? = nil
local xpFill: Frame? = nil
local toolLabel: TextLabel? = nil
local nextRewardLabel: TextLabel? = nil
local notificationContainer: Frame? = nil
local refreshBoosts: (() -> ())? = nil

local currentMoney = 100
local currentLevel = 1
local currentXP = 0
local activeShovel = "BASIC_SHOVEL"
local activeBrush = "BASIC_BRUSH"

-------------------------------------------------------------------------
-- UI BUILDER (Procedural Roblox GUI)
-------------------------------------------------------------------------

local MONEY_SIZE = 46

local function outlined(parent: Instance, name: string, text: string, font: Enum.Font, color: Color3, thickness: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Font = font
	l.Text = text
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	UIKit.textStroke(l, thickness)
	return l
end

local function buildHUD()
	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "TycoonHUD"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui

	-- Stats block (bottom-left): tools, level + XP bar, and the big money counter
	local statsFrame = Instance.new("Frame")
	statsFrame.Name = "StatsFrame"
	statsFrame.AnchorPoint = Vector2.new(0, 1)
	statsFrame.Position = UDim2.new(0, 16, 1, -14)
	statsFrame.Size = UDim2.fromOffset(420, 164) -- layoutStats sets it
	statsFrame.BackgroundTransparency = 1
	statsFrame.Parent = screenGui

	toolLabel = outlined(statsFrame, "ToolLabel", "", UIKit.Theme.Font, Color3.fromRGB(225, 232, 245), 1.5)
	toolLabel.Position = UDim2.fromOffset(4, 0)
	toolLabel.Size = UDim2.new(1, -4, 0, 20)
	toolLabel.TextSize = 16

	-- level: star badge + "Level N" + XP bar
	local star = Instance.new("TextLabel")
	star.Name = "LevelStar"
	star.BackgroundTransparency = 1
	star.Position = UDim2.fromOffset(0, 22)
	star.Size = UDim2.fromOffset(36, 36)
	star.Font = Enum.Font.GothamBold
	star.TextScaled = true
	star.Text = "⭐"
	star.Parent = statsFrame

	levelLabel = outlined(statsFrame, "LevelLabel", "Level 1", UIKit.Theme.MoneyFont, Color3.new(1, 1, 1), 2.5)
	levelLabel.Position = UDim2.fromOffset(40, 24)
	levelLabel.Size = UDim2.fromOffset(170, 32)
	levelLabel.TextSize = 28

	-- the XP bar starts 14 px after the end of the "Level N" text, so it never covers it
	local xpBg = Instance.new("Frame")
	xpBg.Name = "XPBarBg"
	xpBg.Position = UDim2.fromOffset(160, 30)
	xpBg.Size = UDim2.fromOffset(180, 20)
	xpBg.BackgroundColor3 = Color3.fromRGB(30, 36, 60)
	xpBg.BorderSizePixel = 0
	xpBg.Parent = statsFrame
	UIKit.corner(xpBg, 10)
	UIKit.stroke(xpBg, UIKit.Theme.Outline, 3)
	local label = levelLabel :: TextLabel
	local function placeXPBar()
		local textEnd = 40 + math.max(label.TextBounds.X, 90)
		xpBg.Position = UDim2.fromOffset(math.ceil(textEnd) + 14, xpBg.Position.Y.Offset)
	end
	label:GetPropertyChangedSignal("TextBounds"):Connect(placeXPBar)
	placeXPBar()

	xpFill = Instance.new("Frame")
	xpFill.Name = "XPFill"
	xpFill.Size = UDim2.new(0, 0, 1, 0)
	xpFill.BackgroundColor3 = Color3.fromRGB(60, 190, 255)
	xpFill.BorderSizePixel = 0
	xpFill.Parent = xpBg
	UIKit.corner(xpFill, 10)
	UIKit.gradient(xpFill, 0.35)

	local xpText = outlined(xpBg, "XPText", "", UIKit.Theme.Font, Color3.new(1, 1, 1), 1.5)
	xpText.Size = UDim2.fromScale(1, 1)
	xpText.TextXAlignment = Enum.TextXAlignment.Center
	xpText.TextSize = 14
	xpText.ZIndex = 2

	-- the next goal, always in sight: what the next level gives and unlocks
	nextRewardLabel = outlined(statsFrame, "NextReward", "", UIKit.Theme.Font, Color3.fromRGB(255, 220, 120), 1.5)
	nextRewardLabel.Position = UDim2.fromOffset(42, 52)
	nextRewardLabel.Size = UDim2.new(1, -42, 0, 16)
	nextRewardLabel.TextSize = 13
	nextRewardLabel.TextTruncate = Enum.TextTruncate.AtEnd

	-- active multipliers, spelled out: "ACTIVE BOOSTS  [Money x1.05]  [XP x1.05]"
	local boosts = Instance.new("Frame")
	boosts.Name = "Boosts"
	boosts.BackgroundTransparency = 1
	boosts.Size = UDim2.new(1, -4, 0, 26)
	boosts.Visible = false
	boosts.Parent = statsFrame
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Padding = UDim.new(0, 8)
	row.Parent = boosts

	local caption = outlined(boosts, "Caption", "ACTIVE BOOSTS", UIKit.Theme.Font, Color3.fromRGB(255, 255, 255), 1.5)
	caption.LayoutOrder = 1
	caption.AutomaticSize = Enum.AutomaticSize.X
	caption.Size = UDim2.fromOffset(0, 26)
	caption.TextSize = 14

	local function badge(order: number, name: string, color: Color3): TextLabel
		local b = outlined(boosts, name, "", UIKit.Theme.MoneyFont, Color3.new(1, 1, 1), 2)
		b.LayoutOrder = order
		b.AutomaticSize = Enum.AutomaticSize.X
		b.Size = UDim2.fromOffset(0, 26)
		b.TextSize = 18
		b.TextXAlignment = Enum.TextXAlignment.Center
		b.BackgroundTransparency = 0
		b.BackgroundColor3 = color
		UIKit.corner(b, 8)
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 8)
		padding.PaddingRight = UDim.new(0, 8)
		padding.Parent = b
		return b
	end
	local moneyBoost = badge(2, "MoneyBoost", Color3.fromRGB(34, 135, 60))
	local xpBoost = badge(3, "XPBoost", Color3.fromRGB(32, 105, 190))

	-- money: bill icon + big green number
	local bills = Instance.new("TextLabel")
	bills.Name = "MoneyIcon"
	bills.BackgroundTransparency = 1
	bills.Position = UDim2.fromOffset(0, 66)
	bills.Size = UDim2.fromOffset(54, 54)
	bills.Font = Enum.Font.GothamBold
	bills.TextScaled = true
	bills.Text = "💵"
	bills.Parent = statsFrame

	moneyLabel = outlined(statsFrame, "MoneyLabel", "$100", UIKit.Theme.MoneyFont, UIKit.Colors.Money, 3.5)
	moneyLabel.Position = UDim2.fromOffset(60, 66)
	moneyLabel.Size = UDim2.new(1, -60, 0, 56)
	moneyLabel.TextSize = MONEY_SIZE

	-- rows spaced out (tighter on phones); the boosts row takes room only while shown
	local function layoutStats()
		local compact = UIKit.isCompact()
		local gap = if compact then 2 else 12
		local y = 20 + gap -- under the tool names
		star.Position = UDim2.fromOffset(0, y)
		levelLabel.Position = UDim2.fromOffset(40, y + 2)
		xpBg.Position = UDim2.fromOffset(xpBg.Position.X.Offset, y + 8)
		nextRewardLabel.Position = UDim2.fromOffset(42, y + 32)
		y += 48 + gap
		if boosts.Visible then
			boosts.Position = UDim2.fromOffset(4, y)
			y += 26 + gap
		end
		bills.Position = UDim2.fromOffset(0, y)
		moneyLabel.Position = UDim2.fromOffset(60, y)
		statsFrame.Size = UDim2.fromOffset(420, y + 58)
	end

	refreshBoosts = function()
		local function show(badgeLabel: TextLabel, text: string, value: number)
			badgeLabel.Visible = value > 1.001
			badgeLabel.Text = string.format("%s x%s", text, (string.format("%.2f", value):gsub("0$", "")))
		end
		local money = tonumber(player:GetAttribute("MoneyBoost")) or 1
		local xp = tonumber(player:GetAttribute("XPBoost")) or 1
		show(moneyBoost, "💵 Money", money)
		show(xpBoost, "⭐ XP", xp)
		boosts.Visible = money > 1.001 or xp > 1.001
		layoutStats()
	end

	-- phones: the bottom-left corner belongs to the walking stick, so the block goes to the top
	local statsScale = Instance.new("UIScale")
	statsScale.Parent = statsFrame

	-- Notification container (top-center, under the mission line)
	notificationContainer = Instance.new("Frame")
	notificationContainer.Name = "Notifications"
	notificationContainer.AnchorPoint = Vector2.new(0.5, 0)
	notificationContainer.Size = UDim2.new(0, 560, 0, 140)
	notificationContainer.Position = UDim2.new(0.5, 0, 0, 132)
	notificationContainer.BackgroundTransparency = 1
	notificationContainer.Parent = screenGui

	-- Stack toasts instead of drawing them on top of each other
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.Padding = UDim.new(0, 2)
	toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	toastLayout.Parent = notificationContainer

	local toasts = notificationContainer :: Frame
	UIKit.watchCompact(function(compact)
		statsFrame.AnchorPoint = Vector2.new(0, if compact then 0 else 1)
		statsFrame.Position = if compact then UDim2.fromOffset(12, 2) else UDim2.new(0, 16, 1, -14)
		statsScale.Scale = if compact then 0.65 else 1
		if refreshBoosts then refreshBoosts() end
		toasts.Position = UDim2.new(0.5, 0, 0, if compact then 140 else 148)
	end)
end

--- Short money format for the big counter: $950, $12.5K, $3.2M, $8.7B, $1.1T.
local function shortMoney(n: number): string
	local units = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
	for _, u in units do
		if n >= u[1] * 10 or (n >= u[1] and u[2] ~= "K") then
			local v = n / u[1]
			local s = if v >= 100 then string.format("%d", math.floor(v)) else string.format("%.1f", math.floor(v * 10) / 10)
			return "$" .. s:gsub("%.0$", "") .. u[2]
		end
	end
	return string.format("$%d", math.floor(n))
end

-------------------------------------------------------------------------
-- UPDATE HELPERS
-------------------------------------------------------------------------

local function updateHUD()
	if moneyLabel then
		moneyLabel.Text = shortMoney(currentMoney)
	end

	-- the level the XP reaches, even if a LevelUpdated is late or missed
	currentLevel = math.max(currentLevel, EconomyConfig.getLevelForXP(currentXP))
	local nextLevel = currentLevel + 1
	local neededXP = EconomyConfig.getXPForLevel(nextLevel)
	local prevLevelXP = EconomyConfig.getXPForLevel(currentLevel)
	local progress = 0

	if neededXP > prevLevelXP then
		progress = math.clamp((currentXP - prevLevelXP) / (neededXP - prevLevelXP), 0, 1)
	end

	if levelLabel then
		levelLabel.Text = string.format("Level %d", currentLevel)
	end

	if xpFill then
		xpFill.Size = UDim2.new(progress, 0, 1, 0)
		local xpText = xpFill.Parent and xpFill.Parent:FindFirstChild("XPText") :: TextLabel?
		if xpText then
			xpText.Text = string.format("%d / %d XP", currentXP, neededXP)
		end
	end

	if nextRewardLabel then
		local reward = RewardConfig.getLevelReward(nextLevel)
		local unlocks = {}
		for _, zone in ZoneConfig.Zones do
			if zone.RequiredLevel == nextLevel then table.insert(unlocks, zone.Name) end
		end
		for _, equipment in EquipmentConfig.Equipment do
			if equipment.RequiredLevel == nextLevel then table.insert(unlocks, equipment.Name) end
		end
		table.sort(unlocks)
		local text = string.format("%s Lv %d: %s", if RewardConfig.isBigLevelReward(nextLevel) then "🧰" else "🎁",
			nextLevel, RewardConfig.describe(reward))
		if #unlocks > 0 then
			text ..= "  ·  🔓 " .. table.concat(unlocks, ", ")
		end
		nextRewardLabel.Text = text
	end

	if toolLabel then
		local shovelInfo = EquipmentConfig.getEquipment(activeShovel)
		local brushInfo = EquipmentConfig.getEquipment(activeBrush)
		local sName = if shovelInfo then shovelInfo.Name else activeShovel
		local bName = if brushInfo then brushInfo.Name else activeBrush
		toolLabel.Text = string.format("⛏️ %s   🖌️ %s", sName, bName)
	end
end

--- "+$X" that floats up next to the balance and fades, while the balance pulses.
local function showMoneyGain(amount: number)
	local label = moneyLabel
	local gui = screenGui
	if not label or not gui then return end

	-- Pulse the balance
	label.TextSize = MONEY_SIZE + 8
	TweenService:Create(label, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		TextSize = MONEY_SIZE,
	}):Play()

	-- Floating gain, placed just right of the balance text (in the HUD ScreenGui's space)
	local start = label.AbsolutePosition - gui.AbsolutePosition
	local popup = Instance.new("TextLabel")
	popup.Name = "MoneyGain"
	popup.BackgroundTransparency = 1
	popup.Size = UDim2.fromOffset(200, 34)
	popup.Position = UDim2.fromOffset(start.X + label.TextBounds.X + 14, start.Y + 8)
	popup.Font = UIKit.Theme.MoneyFont
	popup.TextSize = 30
	popup.TextXAlignment = Enum.TextXAlignment.Left
	popup.TextColor3 = Color3.fromRGB(150, 255, 110)
	popup.TextStrokeColor3 = UIKit.Theme.Outline
	popup.TextStrokeTransparency = 0
	popup.Text = "+" .. shortMoney(amount)
	popup.ZIndex = 10
	popup.Parent = gui

	local rise = TweenService:Create(popup, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = popup.Position - UDim2.fromOffset(0, 36),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	rise.Completed:Connect(function()
		popup:Destroy()
	end)
	rise:Play()
end

--- Displays an on-screen toast notification.
function HUDController.notify(text: string, color: Color3?)
	if not notificationContainer then return end

	-- chunky outlined text, no box (like the mission line)
	local toast = Instance.new("TextLabel")
	toast.Size = UDim2.new(1, 0, 0, 30)
	toast.BackgroundTransparency = 1
	toast.TextColor3 = color or Color3.fromRGB(255, 255, 255)
	toast.TextSize = 24
	toast.Font = UIKit.Theme.Font
	toast.Text = text
	toast.TextTruncate = Enum.TextTruncate.AtEnd
	toast.Parent = notificationContainer
	local stroke = Instance.new("UIStroke")
	stroke.Color = UIKit.Theme.Outline
	stroke.Thickness = 2.5
	stroke.Parent = toast

	task.delay(3.0, function()
		local info = TweenInfo.new(0.5)
		TweenService:Create(stroke, info, { Transparency = 1 }):Play()
		local fade = TweenService:Create(toast, info, {
			TextTransparency = 1,
		})
		fade:Play()
		fade.Completed:Connect(function()
			toast:Destroy()
		end)
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function HUDController.init()
	local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?

	buildHUD()
	updateHUD()
	for _, name in { "MoneyBoost", "XPBoost" } do
		player:GetAttributeChangedSignal(name):Connect(function()
			if refreshBoosts then refreshBoosts() end
		end)
	end

	if remoteEvents then
		local moneyRemote = remoteEvents:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?
		local xpRemote    = remoteEvents:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		local levelRemote = remoteEvents:WaitForChild("LevelUpdated", 5) :: RemoteEvent?
		local equipRemote = remoteEvents:WaitForChild("EquipmentUpdated", 5) :: RemoteEvent?
		local initRemote  = remoteEvents:WaitForChild("PlayerDataLoaded", 5) :: RemoteEvent?

		if initRemote then
			initRemote.OnClientEvent:Connect(function(data: any)
				if typeof(data) == "table" then
					currentMoney = data.Money or currentMoney
					currentLevel = data.Level or currentLevel
					currentXP = data.XP or currentXP
					if data.Equipment then
						activeShovel = data.Equipment.ActiveShovel or activeShovel
						activeBrush = data.Equipment.ActiveBrush or activeBrush
					end
					updateHUD()
				end
			end)
		end

		if moneyRemote then
			moneyRemote.OnClientEvent:Connect(function(newMoney: number)
				if typeof(newMoney) == "number" then
					local diff = newMoney - currentMoney
					currentMoney = newMoney
					updateHUD()
					if diff > 0 then
						showMoneyGain(diff)
					end
				end
			end)
		end

		if xpRemote then
			xpRemote.OnClientEvent:Connect(function(newXP: number)
				if typeof(newXP) == "number" then
					currentXP = newXP
					updateHUD()
				end
			end)
		end

		if levelRemote then
			levelRemote.OnClientEvent:Connect(function(newLevel: number)
				if typeof(newLevel) == "number" then
					currentLevel = newLevel
					updateHUD()
					HUDController.notify(string.format("🎉 LEVEL UP! You reached Level %d!", newLevel), Color3.fromRGB(255, 215, 0))
				end
			end)
		end

		if equipRemote then
			equipRemote.OnClientEvent:Connect(function(equipData: any)
				if typeof(equipData) == "table" then
					activeShovel = equipData.ActiveShovel or activeShovel
					activeBrush = equipData.ActiveBrush or activeBrush
					updateHUD()
				end
			end)
		end
	end

	print("[HUDController] Initialized.")
end

return HUDController

