--!strict
--[[
	VisitController
	"Visitar" side button: a window listing every player in the server with their park's
	income per second (plot attribute "IncomePerSecond", set by VisitService), richest
	first, each with a "VISITAR" button; plus "MEU PARQUE" to go home.
	Teleports go through RemoteFunction VisitPlot (server: VisitService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local VisitController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local OUTLINE = Color3.fromRGB(20, 20, 30)
local TEAL = Color3.fromRGB(40, 170, 190)

local HUDController = nil
local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local busy = false

local function plotOf(userId: number): Model?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then return nil end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == userId then
			return plot :: Model
		end
	end
	return nil
end

local function visit(userId: number?)
	if busy then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = folder and folder:FindFirstChild("VisitPlot") :: RemoteFunction?
	if not remote then return end
	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(userId)
	end)
	busy = false
	if ok and typeof(result) == "table" and HUDController then
		HUDController.notify(tostring(result.Message), if result.Success then UIKit.Colors.Money else UIKit.Colors.Danger)
		if result.Success and window then
			window.Gui.Enabled = false
		end
	end
end

local function refresh()
	local scroll = list
	if not scroll then return end
	for _, child in scroll:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	local rows = {}
	for _, p in Players:GetPlayers() do
		local plot = plotOf(p.UserId)
		local income = if plot then plot:GetAttribute("IncomePerSecond") else nil
		table.insert(rows, { Player = p, Income = if typeof(income) == "number" then income else 0, HasPlot = plot ~= nil })
	end
	table.sort(rows, function(a, b) return a.Income > b.Income end)
	for i, row in rows do
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(1, -8, 0, 56)
		frame.BackgroundColor3 = if row.Player == player then UIKit.Colors.CardHighlight else UIKit.Colors.Card
		frame.LayoutOrder = i
		frame.Parent = scroll
		UIKit.corner(frame, 10)
		UIKit.stroke(frame)
		local avatar = Instance.new("ImageLabel")
		avatar.BackgroundTransparency = 1
		avatar.Position = UDim2.fromOffset(6, 6)
		avatar.Size = UDim2.fromOffset(44, 44)
		avatar.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", row.Player.UserId)
		avatar.Parent = frame
		UIKit.corner(avatar, 22)
		local name = UIKit.label(frame, string.format("#%d  %s", i, row.Player.DisplayName), 16, UIKit.Colors.Text, Enum.Font.FredokaOne)
		name.Position = UDim2.fromOffset(58, 6)
		name.Size = UDim2.new(1, -200, 0, 22)
		local income = UIKit.label(frame, ItemUtils.formatMoney(row.Income) .. "/s", 14, UIKit.Colors.Money, Enum.Font.GothamBold)
		income.Position = UDim2.fromOffset(58, 30)
		income.Size = UDim2.new(1, -200, 0, 20)
		local mine = row.Player == player
		local button = UIKit.button(frame, if mine then "MEU PARQUE" else "VISITAR", if mine then UIKit.Colors.Equip else TEAL)
		button.Font = Enum.Font.FredokaOne
		button.TextSize = 15
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
		button.Size = UDim2.fromOffset(120, 38)
		if not row.HasPlot then
			UIKit.setButton(button, "SEM PARQUE", UIKit.Colors.Disabled, false)
		end
		local userId = row.Player.UserId
		button.Activated:Connect(function()
			if row.HasPlot then visit(userId) end
		end)
	end
end

function VisitController.open()
	if not window then return end
	window.Gui.Enabled = not window.Gui.Enabled
	if window.Gui.Enabled then refresh() end
end

local function build()
	local w = UIKit.window(playerGui, "VisitGui", "🏞️ VISITAR PARQUES", 440, 420)
	window = w
	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
	scroll.Parent = w.Body
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll
	list = scroll
	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)

	-- side button (left column, third row)
	local gui = Instance.new("ScreenGui")
	gui.Name = "VisitSideGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	gui.Parent = playerGui
	local button = Instance.new("TextButton")
	button.Name = "VisitButton"
	button.Text = ""
	button.Position = UDim2.fromOffset(16, 382)
	button.Size = UDim2.fromOffset(74, 74)
	button.BackgroundColor3 = TEAL
	button.BorderSizePixel = 0
	button.Parent = gui
	UIKit.corner(button, 14)
	UIKit.stroke(button, OUTLINE, 3)
	local icon = Instance.new("TextLabel")
	icon.BackgroundTransparency = 1
	icon.Position = UDim2.fromScale(0, 0.04)
	icon.Size = UDim2.fromScale(1, 0.56)
	icon.Font = Enum.Font.GothamBold
	icon.TextScaled = true
	icon.Text = "🏞️"
	icon.Parent = button
	local caption = Instance.new("TextLabel")
	caption.BackgroundTransparency = 1
	caption.Position = UDim2.fromScale(0.05, 0.62)
	caption.Size = UDim2.fromScale(0.9, 0.32)
	caption.Font = Enum.Font.FredokaOne
	caption.TextScaled = true
	caption.TextColor3 = Color3.new(1, 1, 1)
	caption.Text = "Visitar"
	caption.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = OUTLINE
	stroke.Parent = caption
	button.Activated:Connect(VisitController.open)
end

function VisitController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	build()
	-- keep the list current while open
	task.spawn(function()
		while true do
			task.wait(5)
			if window and window.Gui.Enabled then refresh() end
		end
	end)
	print("[VisitController] Initialized.")
end

return VisitController
