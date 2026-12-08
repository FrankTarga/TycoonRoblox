--!strict
--[[
	CarryHintController
	The inventory itself is Roblox's own Backpack and hotbar (BackpackService on the
	server turns every item into a Tool). This controller only adds a small bar above
	the hotbar while an item is held, saying what it is and where it goes next.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))

local CarryHintController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local CarryController = nil
local bar: Frame? = nil
local title: TextLabel? = nil
local hint: TextLabel? = nil
local stripe: Frame? = nil

local function nextStep(item: Types.ItemData): string
	if item.ItemType == "Fossil" then
		return if item.IsCleaned then "Next: put it in your DNA Extractor" else "Next: clean it at your Cleaning Station"
	elseif item.ItemType == "DNA" then
		return "Next: put it in your Incubator"
	elseif item.ItemType == "Dinosaur" then
		return "Next: place it in one of your cages"
	end
	return ""
end

local function refresh()
	if not bar or not title or not hint or not stripe then return end
	local item = if CarryController then CarryController.getCarriedItem() else nil
	if not item then
		bar.Visible = false
		return
	end
	local color = ItemUtils.getRarityColor(item)
	title.Text = string.format("%s  [%s]", ItemUtils.getDisplayName(item), item.Rarity)
	title.TextColor3 = color
	hint.Text = nextStep(item)
	stripe.BackgroundColor3 = color
	bar.Visible = true
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CarryHint"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- Sits just above Roblox's hotbar.
	local frame = Instance.new("Frame")
	frame.Name = "Bar"
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -92)
	frame.Size = UDim2.fromOffset(380, 48)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BackgroundTransparency = 0.15
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	UIKit.corner(frame, 10)
	UIKit.stroke(frame)

	local s = Instance.new("Frame")
	s.Position = UDim2.fromOffset(8, 8)
	s.Size = UDim2.new(0, 5, 1, -16)
	s.BorderSizePixel = 0
	s.Parent = frame
	UIKit.corner(s, 3)

	local t = UIKit.label(frame, "", 14, UIKit.Colors.Text, Enum.Font.GothamBold)
	t.Position = UDim2.fromOffset(20, 5)
	t.Size = UDim2.new(1, -28, 0, 20)

	local h = UIKit.label(frame, "", 12, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	h.Position = UDim2.fromOffset(20, 25)
	h.Size = UDim2.new(1, -28, 0, 16)

	bar, title, hint, stripe = frame, t, h, s
end

function CarryHintController.init()
	CarryController = require(script.Parent:WaitForChild("CarryController"))

	-- Make sure Roblox's Backpack/hotbar is shown (it is the inventory).
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	end)

	build()
	CarryController.CarriedItemChanged:Connect(refresh)
	refresh()

	print("[CarryHintController] Initialized.")
end

return CarryHintController
