--!strict
--[[
	TeleportController
	"Teleport" side button (left column): a window with one card per destination:
	"My Park" first, then every excavation zone in level order. Unlocked zones have a
	GO button; locked ones are listed greyed out with a padlock, the level / price
	needed, and cannot be clicked.
	Unlocked = the player's "UnlockedZones" attribute (kept by UnlockService). Teleports
	go through RemoteFunction TeleportTo (server: TravelService checks the unlock too).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local TeleportController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local VIOLET = Color3.fromRGB(150, 95, 255) -- same as the teleport pads

local ZONE_ICONS: { [string]: string } = {
	BEGINNER_SITE = "⛏️",
	DESERT_CANYON = "🏜️",
	FROZEN_TUNDRA = "❄️",
	VOLCANIC_RIDGE = "🌋",
}

local HUDController = nil
local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local busy = false

local function unlockedZones(): { string }
	return string.split(tostring(player:GetAttribute("UnlockedZones") or ""), ",")
end

local function isUnlocked(zoneId: string): boolean
	-- the starting zone is always open, also before the attribute arrives
	return zoneId == "BEGINNER_SITE" or table.find(unlockedZones(), zoneId) ~= nil
end

local function go(target: string)
	if busy then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = folder and folder:FindFirstChild("TeleportTo") :: RemoteFunction?
	if not remote then return end
	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(target)
	end)
	busy = false
	if ok and typeof(result) == "table" then
		if HUDController then
			HUDController.notify(tostring(result.Message), if result.Success then UIKit.Colors.Money else UIKit.Colors.Danger)
		end
		if result.Success and window then
			window.Gui.Enabled = false
		end
	end
end

local function card(order: number, icon: string, title: string, subtitle: string, open: boolean, target: string)
	local scroll = list
	if not scroll then return end
	local frame = Instance.new("Frame")
	frame.Name = "Dest_" .. target
	frame.Size = UDim2.new(1, -8, 0, 64)
	frame.BackgroundColor3 = if open then UIKit.Colors.Card else Color3.fromRGB(52, 56, 70)
	frame.LayoutOrder = order
	frame.Parent = scroll
	UIKit.corner(frame, 10)
	UIKit.stroke(frame)

	local iconLabel = UIKit.label(frame, icon, 30, UIKit.Colors.Text, Enum.Font.GothamBold)
	iconLabel.TextXAlignment = Enum.TextXAlignment.Center
	iconLabel.Position = UDim2.fromOffset(6, 8)
	iconLabel.Size = UDim2.fromOffset(48, 48)
	if not open then iconLabel.TextTransparency = 0.5 end

	local name = UIKit.label(frame, title, 17, if open then UIKit.Colors.Text else UIKit.Colors.SubText, Enum.Font.FredokaOne)
	name.Position = UDim2.fromOffset(60, 8)
	name.Size = UDim2.new(1, -200, 0, 24)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	local sub = UIKit.label(frame, subtitle, 13, if open then UIKit.Colors.SubText else Color3.fromRGB(150, 155, 175), Enum.Font.GothamBold)
	sub.Position = UDim2.fromOffset(60, 34)
	sub.Size = UDim2.new(1, -200, 0, 20)
	sub.TextTruncate = Enum.TextTruncate.AtEnd

	if open then
		local button = UIKit.button(frame, "GO", VIOLET)
		button.Font = Enum.Font.FredokaOne
		button.TextSize = 17
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
		button.Size = UDim2.fromOffset(110, 40)
		button.Activated:Connect(function()
			go(target)
		end)
	else
		-- padlock badge in place of the button: not clickable
		local lock = Instance.new("Frame")
		lock.Name = "Locked"
		lock.AnchorPoint = Vector2.new(1, 0.5)
		lock.Position = UDim2.new(1, -8, 0.5, 0)
		lock.Size = UDim2.fromOffset(110, 40)
		lock.BackgroundColor3 = UIKit.Colors.Disabled
		lock.Parent = frame
		UIKit.corner(lock, 8)
		UIKit.stroke(lock)
		local text = UIKit.label(lock, "🔒 LOCKED", 15, UIKit.Colors.Text, Enum.Font.FredokaOne)
		text.TextXAlignment = Enum.TextXAlignment.Center
		text.Size = UDim2.fromScale(1, 1)
	end
end

local function refresh()
	local scroll = list
	if not scroll then return end
	for _, child in scroll:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end

	card(0, "🏠", "My Park", "Your plot and cage", true, "PLOT")

	local zones = {}
	for _, zone in ZoneConfig.Zones do
		table.insert(zones, zone)
	end
	table.sort(zones, function(a, b) return a.RequiredLevel < b.RequiredLevel end)
	for i, zone in zones do
		local open = isUnlocked(zone.ZoneID)
		local subtitle = if open
			then "Excavation zone"
			else string.format("Level %d · %s to unlock", zone.RequiredLevel, ItemUtils.formatMoney(zone.UnlockCost))
		card(i, ZONE_ICONS[zone.ZoneID] or "🦴", zone.Name, subtitle, open, zone.ZoneID)
	end
end

function TeleportController.open()
	if not window then return end
	window.Gui.Enabled = not window.Gui.Enabled
	if window.Gui.Enabled then refresh() end
end

local function build()
	local w = UIKit.window(playerGui, "TeleportGui", "🌀 TELEPORT", 440, 420)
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
	list = scroll
	w.Close.Activated:Connect(function()
		w.Gui.Enabled = false
	end)

	-- side button (left column, under Index / Daily / Codes)
	local button = UIKit.sideButton("TeleportButton", "🌀", "Teleport", VIOLET, "Left", 4)
	button.Activated:Connect(TeleportController.open)
end

function TeleportController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	build()
	-- a zone bought while the window is open unlocks its card right away
	player:GetAttributeChangedSignal("UnlockedZones"):Connect(function()
		if window and window.Gui.Enabled then refresh() end
	end)
	print("[TeleportController] Initialized.")
end

return TeleportController
