--!strict
--[[
	RewardsController
	Retention UI (server: RewardService):
	  - "Diário" side button (with a "!" when today's reward is waiting) and the 7-day
	    window: each day's reward, the days already claimed, today's highlighted, and
	    "RESGATAR". It opens by itself on join when a reward is waiting.
	  - "Códigos" side button: a box to type a promo code.
	  - Welcome back: when the player returns after a while, a card with how long they
	    were away and the income their dinosaurs made (collect it on the green pad).
	Side buttons sit next to Índice / Convidar (left column).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local RewardsController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local OUTLINE = Color3.fromRGB(20, 20, 30)
local ORANGE = Color3.fromRGB(255, 150, 40)
local PURPLE = Color3.fromRGB(150, 90, 230)

local HUDController = nil

local sideGui: ScreenGui? = nil
local dailyBadge: TextLabel? = nil
local dailyWindow: UIKit.Window? = nil
local dayCards: { Frame } = {}
local claimButton: TextButton? = nil
local nextLabel: TextLabel? = nil
local codeWindow: UIKit.Window? = nil
local codeBox: TextBox? = nil
local status: any = nil
local busy = false

local function remote(name: string): RemoteFunction?
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	return if folder then folder:FindFirstChild(name) :: RemoteFunction? else nil
end

local function call(name: string, ...: any): any
	local r = remote(name)
	if not r or busy then return nil end
	busy = true
	local args = table.pack(...)
	local ok, result = pcall(function()
		return r:InvokeServer(table.unpack(args, 1, args.n))
	end)
	busy = false
	return if ok then result else nil
end

local function notify(text: string, ok: boolean)
	if HUDController then
		HUDController.notify(text, if ok then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

local function sideButton(name: string, emoji: string, caption: string, color: Color3, position: UDim2): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AutoButtonColor = true
	button.Text = ""
	button.Position = position
	button.Size = UDim2.fromOffset(74, 74)
	button.BackgroundColor3 = color
	button.BorderSizePixel = 0
	button.Parent = sideGui
	UIKit.corner(button, 14)
	UIKit.stroke(button, OUTLINE, 3)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 200, 210))
	gradient.Rotation = 90
	gradient.Parent = button
	local icon = Instance.new("TextLabel")
	icon.BackgroundTransparency = 1
	icon.Position = UDim2.fromScale(0, 0.04)
	icon.Size = UDim2.fromScale(1, 0.56)
	icon.Font = Enum.Font.GothamBold
	icon.TextScaled = true
	icon.Text = emoji
	icon.Parent = button
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.05, 0.62)
	label.Size = UDim2.fromScale(0.9, 0.32)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = caption
	label.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = OUTLINE
	stroke.Parent = label
	return button
end

local function formatDuration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local d = math.floor(seconds / 86400)
	local h = math.floor(seconds % 86400 / 3600)
	local m = math.floor(seconds % 3600 / 60)
	if d > 0 then return string.format("%dd %dh", d, h) end
	if h > 0 then return string.format("%dh %dm", h, m) end
	return string.format("%dm", math.max(1, m))
end

-------------------------------------------------------------------------
-- DAILY
-------------------------------------------------------------------------

local function renderDaily()
	if dailyBadge then
		dailyBadge.Visible = status ~= nil and status.CanClaim == true
	end
	if not dailyWindow or not status then return end
	for i, card in dayCards do
		local claimed = if status.CanClaim then i < status.Day else i <= status.Day
		local isToday = i == status.Day
		card.BackgroundColor3 = if isToday and status.CanClaim then Color3.fromRGB(60, 120, 70)
			elseif claimed then Color3.fromRGB(45, 50, 60) else UIKit.Colors.Card
		local reward = card:FindFirstChild("Reward") :: TextLabel?
		if reward then reward.Text = tostring(status.Rewards[i] or "") end
		local check = card:FindFirstChild("Check") :: TextLabel?
		if check then check.Visible = claimed end
		local stroke = card:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if isToday then UIKit.Colors.Gold else UIKit.Colors.Stroke
			stroke.Thickness = if isToday then 3 else 1.5
		end
	end
	if claimButton then
		if status.CanClaim then
			UIKit.setButton(claimButton, string.format("RESGATAR DIA %d", status.Day), UIKit.Colors.Buy, not busy)
		else
			UIKit.setButton(claimButton, "Já resgatado hoje", UIKit.Colors.Disabled, false)
		end
	end
	if nextLabel then
		nextLabel.Text = string.format("Sequência: %d dia(s) · próximo em %s · faltar um dia reinicia a sequência",
			status.Streak, formatDuration(status.NextIn or 0))
	end
	dailyWindow.HeaderRight.Text = "$" .. PlayerState.Money
end

local function refreshDaily()
	local result = call("GetDaily")
	if typeof(result) == "table" then
		status = result
	end
	renderDaily()
end

local function buildDaily()
	local w = UIKit.window(playerGui, "DailyGui", "🎁 RECOMPENSA DIÁRIA", 760, 330)
	dailyWindow = w
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, 170)
	row.Parent = w.Body
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = row
	for i = 1, 7 do
		local card = Instance.new("Frame")
		card.Name = "Day" .. i
		card.Size = UDim2.fromOffset(96, 160)
		card.BackgroundColor3 = UIKit.Colors.Card
		card.BorderSizePixel = 0
		card.LayoutOrder = i
		card.Parent = row
		UIKit.corner(card, 10)
		UIKit.stroke(card)
		local title = UIKit.label(card, "Dia " .. i, 16, UIKit.Colors.Gold, Enum.Font.FredokaOne)
		title.TextXAlignment = Enum.TextXAlignment.Center
		title.Size = UDim2.new(1, 0, 0, 28)
		local icon = UIKit.label(card, if i == 7 then "👑" elseif i == 3 or i == 5 then "🦴" else "💰", 30, Color3.new(1, 1, 1), Enum.Font.GothamBold)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		icon.Position = UDim2.fromOffset(0, 28)
		icon.Size = UDim2.new(1, 0, 0, 40)
		local reward = UIKit.label(card, "", 12, UIKit.Colors.Text, Enum.Font.GothamBold)
		reward.Name = "Reward"
		reward.TextWrapped = true
		reward.TextTruncate = Enum.TextTruncate.None
		reward.TextXAlignment = Enum.TextXAlignment.Center
		reward.TextYAlignment = Enum.TextYAlignment.Top
		reward.Position = UDim2.fromOffset(4, 72)
		reward.Size = UDim2.new(1, -8, 0, 64)
		local check = UIKit.label(card, "✔", 22, UIKit.Colors.Money, Enum.Font.GothamBold)
		check.Name = "Check"
		check.TextXAlignment = Enum.TextXAlignment.Center
		check.Position = UDim2.new(0, 0, 1, -26)
		check.Size = UDim2.new(1, 0, 0, 22)
		check.Visible = false
		dayCards[i] = card
	end
	local nl = UIKit.label(w.Body, "", 12, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	nl.TextXAlignment = Enum.TextXAlignment.Center
	nl.Position = UDim2.fromOffset(0, 176)
	nl.Size = UDim2.new(1, 0, 0, 18)
	nextLabel = nl
	local claim = UIKit.button(w.Body, "RESGATAR", UIKit.Colors.Buy)
	claim.Font = Enum.Font.FredokaOne
	claim.TextSize = 20
	claim.Position = UDim2.new(0.5, -150, 1, -48)
	claim.Size = UDim2.fromOffset(300, 46)
	claim.Activated:Connect(function()
		if not claim.Active then return end
		local result = call("ClaimDaily")
		if typeof(result) == "table" then
			PlayerState.apply(result)
			status = result.Daily or status
			notify(tostring(result.Message), result.Success == true)
		end
		renderDaily()
	end)
	claimButton = claim
	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)
end

function RewardsController.openDaily()
	if not dailyWindow then return end
	dailyWindow.Gui.Enabled = true
	refreshDaily()
end

-------------------------------------------------------------------------
-- CODES
-------------------------------------------------------------------------

local function buildCodes()
	local w = UIKit.window(playerGui, "CodesGui", "🎟️ CÓDIGOS", 420, 200)
	codeWindow = w
	local tip = UIKit.label(w.Body, "Digite um código das nossas redes sociais:", 13, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 20)
	local box = Instance.new("TextBox")
	box.PlaceholderText = "EX.: DINO100"
	box.Text = ""
	box.ClearTextOnFocus = false
	box.Font = Enum.Font.GothamBold
	box.TextSize = 18
	box.TextColor3 = UIKit.Colors.Text
	box.PlaceholderColor3 = UIKit.Colors.SubText
	box.BackgroundColor3 = UIKit.Colors.Card
	box.Position = UDim2.fromOffset(0, 28)
	box.Size = UDim2.new(1, 0, 0, 44)
	box.Parent = w.Body
	UIKit.corner(box, 8)
	UIKit.stroke(box)
	codeBox = box
	local redeem = UIKit.button(w.Body, "RESGATAR", PURPLE)
	redeem.Font = Enum.Font.FredokaOne
	redeem.TextSize = 18
	redeem.Position = UDim2.new(0, 0, 1, -44)
	redeem.Size = UDim2.new(1, 0, 0, 42)
	local function submit()
		local code = box.Text
		if code == "" then return end
		local result = call("RedeemCode", code)
		if typeof(result) == "table" then
			PlayerState.apply(result)
			notify(tostring(result.Message), result.Success == true)
			if result.Success then box.Text = "" end
		end
	end
	redeem.Activated:Connect(submit)
	box.FocusLost:Connect(function(enter)
		if enter then submit() end
	end)
	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)
end

-------------------------------------------------------------------------
-- WELCOME BACK
-------------------------------------------------------------------------

local function welcomeBack(data: any)
	if typeof(data) ~= "table" or not sideGui then return end
	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.45)
	card.Size = UDim2.fromOffset(400, 200)
	card.BackgroundColor3 = UIKit.Colors.Panel
	card.Parent = sideGui
	UIKit.corner(card, 14)
	UIKit.stroke(card, UIKit.Colors.Gold, 3)
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = card
	local title = UIKit.label(card, "Bem-vindo de volta!", 24, UIKit.Colors.Gold, Enum.Font.FredokaOne)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.Position = UDim2.fromOffset(0, 12)
	title.Size = UDim2.new(1, 0, 0, 30)
	local pending = tonumber(data.Pending) or 0
	local text = UIKit.label(card, "", 15, UIKit.Colors.Text, Enum.Font.GothamMedium)
	text.RichText = true
	text.TextWrapped = true
	text.TextTruncate = Enum.TextTruncate.None
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.Position = UDim2.fromOffset(16, 48)
	text.Size = UDim2.new(1, -32, 0, 80)
	text.Text = if pending > 0
		then string.format('Você ficou fora por <b>%s</b>.\nSeus dinossauros renderam <font color="#55E66E"><b>%s</b></font>!\nPise no pad verde do seu lote para coletar.',
			formatDuration(tonumber(data.Away) or 0), ItemUtils.formatMoney(pending))
		else string.format("Você ficou fora por <b>%s</b>.\nColoque dinossauros na jaula para render dinheiro mesmo offline!",
			formatDuration(tonumber(data.Away) or 0))
	local ok = UIKit.button(card, "BORA!", UIKit.Colors.Buy)
	ok.Font = Enum.Font.FredokaOne
	ok.TextSize = 18
	ok.Position = UDim2.new(0.5, -80, 1, -54)
	ok.Size = UDim2.fromOffset(160, 40)
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	ok.Activated:Connect(function()
		card:Destroy()
	end)
	task.delay(20, function()
		if card.Parent then card:Destroy() end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function RewardsController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	PlayerState.start()

	local gui = Instance.new("ScreenGui")
	gui.Name = "RewardsSideGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 6
	gui.Parent = playerGui
	sideGui = gui

	-- second column next to Índice (16, 218) and Convidar (16, 300)
	local daily = sideButton("DailyButton", "🎁", "Diário", ORANGE, UDim2.fromOffset(98, 218))
	daily.Activated:Connect(RewardsController.openDaily)
	local badge = UIKit.label(daily, "!", 20, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	badge.TextXAlignment = Enum.TextXAlignment.Center
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = UIKit.Colors.Danger
	badge.AnchorPoint = Vector2.new(0.5, 0.5)
	badge.Position = UDim2.new(1, -4, 0, 4)
	badge.Size = UDim2.fromOffset(26, 26)
	badge.Visible = false
	UIKit.corner(badge, 13)
	dailyBadge = badge

	local codes = sideButton("CodesButton", "🎟️", "Códigos", PURPLE, UDim2.fromOffset(98, 300))
	codes.Activated:Connect(function()
		if codeWindow then
			codeWindow.Gui.Enabled = not codeWindow.Gui.Enabled
			if codeWindow.Gui.Enabled and codeBox then codeBox:CaptureFocus() end
		end
	end)

	buildDaily()
	buildCodes()
	PlayerState.Changed:Connect(renderDaily)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local welcome = events and events:WaitForChild("WelcomeBack", 10) :: RemoteEvent?
	if welcome then
		welcome.OnClientEvent:Connect(welcomeBack)
	end

	-- On join: open the daily window if today's reward is waiting
	task.delay(5, function()
		refreshDaily()
		if status and status.CanClaim then
			RewardsController.openDaily()
		end
	end)
	-- keep the "!" fresh (a new day can start while playing)
	task.spawn(function()
		while true do
			task.wait(60)
			if not (dailyWindow and dailyWindow.Gui.Enabled) then refreshDaily() end
		end
	end)

	print("[RewardsController] Initialized.")
end

return RewardsController
