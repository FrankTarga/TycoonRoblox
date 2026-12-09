--!strict
--[[
	ParkUpgradeController
	The "Park Upgrades" window, opened from the console on the plot (ProximityPrompt
	"ParkUpgradePrompt", built by ParkUpgradeService). One card per upgrade
	(UpgradeConfig): icon, name, level x / max, effect now → next level and a BUY button
	with the price (grey when the player cannot afford it, "MAX" at the last level).
	The header shows the player's money. Everything is checked again on the server
	(RemoteFunctions GetParkUpgrades / BuyParkUpgrade).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local ParkUpgradeController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local PROMPT_NAME = "ParkUpgradePrompt"

type Card = {
	Level: TextLabel,
	Effect: TextLabel,
	Button: TextButton,
}

local HUDController = nil
local window: UIKit.Window? = nil
local cards: { [string]: Card } = {}
local levels: { [string]: number } = {}
local money = 0
local busy = false

local function remote(name: string): RemoteFunction?
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	return folder and folder:FindFirstChild(name) :: RemoteFunction?
end

local function render()
	local w = window
	if not w then return end
	w.HeaderRight.Text = ItemUtils.formatMoney(money)
	for id, card in cards do
		local info = UpgradeConfig.Upgrades[id]
		local level = levels[id] or 0
		card.Level.Text = string.format("Lv %d / %d", level, info.MaxLevel)
		local cost = UpgradeConfig.getCost(id, level)
		if cost then
			card.Effect.Text = string.format("%s  →  %s",
				if level > 0 then UpgradeConfig.describe(id, level) else "None", UpgradeConfig.describe(id, level + 1))
			UIKit.setButton(card.Button, ItemUtils.formatMoney(cost), UIKit.Colors.Buy, money >= cost)
		else
			card.Effect.Text = UpgradeConfig.describe(id, level) .. "  (max)"
			UIKit.setButton(card.Button, "MAX", UIKit.Colors.Gold, false)
		end
	end
end

local function apply(result: any)
	if typeof(result) ~= "table" then return end
	if typeof(result.Money) == "number" then money = result.Money end
	if typeof(result.Levels) == "table" then levels = result.Levels end
	render()
end

local function buy(id: string)
	if busy then return end
	local level = levels[id] or 0
	local cost = UpgradeConfig.getCost(id, level)
	if not cost or money < cost then return end
	local fn = remote("BuyParkUpgrade")
	if not fn then return end
	busy = true
	local ok, result = pcall(function()
		return fn:InvokeServer(id)
	end)
	busy = false
	if ok and typeof(result) == "table" then
		apply(result)
		if HUDController then
			HUDController.notify(tostring(result.Message), if result.Success then UIKit.Colors.Money else UIKit.Colors.Danger)
		end
	end
end

function ParkUpgradeController.open()
	local w = window
	if not w then return end
	w.Gui.Enabled = true
	render()
	local fn = remote("GetParkUpgrades")
	if fn then
		task.spawn(function()
			local ok, result = pcall(function()
				return fn:InvokeServer()
			end)
			if ok then apply(result) end
		end)
	end
end

local function build()
	local w = UIKit.window(playerGui, "ParkUpgradesGui", "⬆️ PARK UPGRADES", 500, 460)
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
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 4)
	pad.Parent = scroll

	for _, info in UpgradeConfig.list() do
		local frame = Instance.new("Frame")
		frame.Name = "Upgrade_" .. info.ID
		frame.Size = UDim2.new(1, -8, 0, 74)
		frame.BackgroundColor3 = UIKit.Colors.Card
		frame.LayoutOrder = info.Order
		frame.Parent = scroll
		UIKit.corner(frame, 10)
		UIKit.stroke(frame)

		local icon = UIKit.label(frame, info.Icon, 30, UIKit.Colors.Text, Enum.Font.GothamBold)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		icon.Position = UDim2.fromOffset(6, 13)
		icon.Size = UDim2.fromOffset(48, 48)

		local name = UIKit.label(frame, info.Name, 17, info.Color, Enum.Font.FredokaOne)
		name.Position = UDim2.fromOffset(60, 6)
		name.Size = UDim2.new(1, -250, 0, 22)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local level = UIKit.label(frame, "", 14, UIKit.Colors.Gold, Enum.Font.FredokaOne)
		level.TextXAlignment = Enum.TextXAlignment.Right
		level.AnchorPoint = Vector2.new(1, 0)
		level.Position = UDim2.new(1, -140, 0, 8)
		level.Size = UDim2.fromOffset(84, 20)
		local desc = UIKit.label(frame, info.Description, 12, UIKit.Colors.SubText, Enum.Font.GothamBold)
		desc.Position = UDim2.fromOffset(60, 29)
		desc.Size = UDim2.new(1, -200, 0, 18)
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		local effect = UIKit.label(frame, "", 13, UIKit.Colors.Text, Enum.Font.GothamBold)
		effect.Position = UDim2.fromOffset(60, 49)
		effect.Size = UDim2.new(1, -200, 0, 18)
		effect.TextTruncate = Enum.TextTruncate.AtEnd

		local button = UIKit.button(frame, "", UIKit.Colors.Buy)
		button.Font = Enum.Font.FredokaOne
		button.TextSize = 16
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
		button.Size = UDim2.fromOffset(124, 42)
		local id = info.ID
		button.Activated:Connect(function()
			buy(id)
		end)

		cards[info.ID] = { Level = level, Effect = effect, Button = button }
	end

	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)
end

function ParkUpgradeController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	build()

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == PROMPT_NAME then
			ParkUpgradeController.open()
		end
	end)

	-- keep the money (and the BUY buttons) current while the window is open
	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local moneyRemote = events and events:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?
	if moneyRemote then
		moneyRemote.OnClientEvent:Connect(function(value: number)
			if typeof(value) == "number" then
				money = value
				if window and window.Gui.Enabled then render() end
			end
		end)
	end
	print("[ParkUpgradeController] Initialized.")
end

return ParkUpgradeController
