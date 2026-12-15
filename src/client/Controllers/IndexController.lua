--!strict
--[[
	IndexController
	Dinosaur Index ("Índice de Dinossauros"): a collection book of every species.

	  - Side button on the left of the HUD (under the mission card) with a "!" badge
	    while there is a discovery the player has not looked at yet. It opens/closes
	    the window.
	  - Window: blue header with the title and a red X; a column of zones (ZoneConfig,
	    sorted by required level) with a banner and that zone's progress; a grid of
	    cards coloured by rarity (RarityConfig), showing the 3D model in colour once
	    discovered and a black silhouette with "???" until then; a detail panel for the
	    selected species (model, name, rarity, passive income, discovery reward and
	    whether it was received); and a footer with the overall progress.
	  - Variant Album in the detail panel: a chip per size (Small … Colossal) and per
	    skin (Normal … Prismatic), lit once that variant was caged, the reward of each
	    full row and the Species Mastery (+income, badge). Cards show "n/11" and a 👑
	    when mastered. Data: PlayerData.IndexAlbum (IndexUpdated's 5th argument).

	A species is discovered the first time the player puts it in a cage. The server
	(CageService.registerDiscovery) decides that and pays the one-time reward; this
	controller only shows PlayerData.DiscoveredDinosaurs, received with
	PlayerDataLoaded and IndexUpdated.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local AlbumConfig = require(ReplicatedStorage.Configurations.AlbumConfig)

local IndexController = {}

local player = Players.LocalPlayer

local WIDTH, HEIGHT = 940, 600
local PANEL_W = 280
local BLUE = Color3.fromRGB(40, 125, 255)
local BLUE_DARK = Color3.fromRGB(18, 60, 140)
local OUTLINE = Color3.fromRGB(12, 18, 32)
local RECEIVED = Color3.fromRGB(85, 230, 110)
local LOCKED = Color3.fromRGB(150, 158, 172)

local ZONE_COLORS: { [string]: Color3 } = {
	BEGINNER_SITE = Color3.fromRGB(120, 170, 70),
	DESERT_CANYON = Color3.fromRGB(230, 150, 60),
	FROZEN_TUNDRA = Color3.fromRGB(90, 190, 240),
	VOLCANIC_RIDGE = Color3.fromRGB(220, 75, 55),
	CORAL_LAGOON = Color3.fromRGB(40, 190, 200),
	SKYREACH_CLIFFS = Color3.fromRGB(150, 175, 225),
	ABYSSAL_TRENCH = Color3.fromRGB(60, 90, 190),
	LEVIATHANS_REACH = Color3.fromRGB(30, 160, 140),
}

-- State
local discovered: { [string]: boolean } = {}
local album: { [string]: any } = {} -- Variant Album (PlayerData.IndexAlbum)
local hasNews = false
local selectedZone: string? = nil
local selectedDino: string? = nil

-- UI references (built once)
local gui: ScreenGui? = nil
local badge: Frame? = nil
local zoneList: Frame? = nil
local grid: ScrollingFrame? = nil
local detail: { [string]: any } = {}
local footerFill: Frame? = nil
local footerText: TextLabel? = nil

-------------------------------------------------------------------------
-- DATA HELPERS
-------------------------------------------------------------------------

type ZoneEntry = { Zone: ZoneConfig.ZoneInfo, Dinosaurs: { string } }

--- Zones sorted by level, each with the species it introduces (the first zone whose
--- fossil pool contains one of that species' fossils).
local function buildZoneEntries(): { ZoneEntry }
	local zones: { ZoneConfig.ZoneInfo } = {}
	for _, zone in ZoneConfig.Zones do
		table.insert(zones, zone)
	end
	table.sort(zones, function(a, b)
		if a.RequiredLevel ~= b.RequiredLevel then
			return a.RequiredLevel < b.RequiredLevel
		end
		return a.ZoneID < b.ZoneID
	end)

	local placed: { [string]: boolean } = {}
	local entries: { ZoneEntry } = {}
	for _, zone in zones do
		local list: { string } = {}
		for _, fossilId in zone.AvailableFossils do
			local fossil = FossilConfig.Fossils[fossilId]
			local dinoId = if fossil then fossil.DinosaurID else nil
			if dinoId and not placed[dinoId] and DinosaurConfig.getDinosaur(dinoId) then
				placed[dinoId] = true
				table.insert(list, dinoId)
			end
		end
		-- best earner first, so the page answers "which one is best"
		table.sort(list, function(a, b)
			local ia, ib = ItemUtils.getSpeciesIncomePerTick(a), ItemUtils.getSpeciesIncomePerTick(b)
			if ia ~= ib then return ia > ib end
			return a < b
		end)
		table.insert(entries, { Zone = zone, Dinosaurs = list })
	end

	-- Species no zone drops yet still belong in the book: add them to the last zone.
	local leftovers: { string } = {}
	for dinoId in DinosaurConfig.Dinosaurs do
		if not placed[dinoId] then
			table.insert(leftovers, dinoId)
		end
	end
	table.sort(leftovers)
	if #entries > 0 then
		for _, dinoId in leftovers do
			table.insert(entries[#entries].Dinosaurs, dinoId)
		end
	end
	return entries
end

local zoneEntries = buildZoneEntries()

local function totalSpecies(): number
	local n = 0
	for _ in DinosaurConfig.Dinosaurs do
		n += 1
	end
	return n
end

local function countDiscovered(list: { string }?): number
	local n = 0
	if list then
		for _, id in list do
			if discovered[id] then n += 1 end
		end
	else
		for id in DinosaurConfig.Dinosaurs do
			if discovered[id] then n += 1 end
		end
	end
	return n
end

local function rarityColor(rarity: string): Color3
	local info = RarityConfig.getRarity(rarity)
	return if info then info.Color else Color3.fromRGB(180, 180, 180)
end

-------------------------------------------------------------------------
-- 3D PREVIEW
-------------------------------------------------------------------------

--- Fills a ViewportFrame with the species model, seen from the front-left.
--- Undiscovered species render as a flat black silhouette (ImageColor3 = black).
local function setPreview(viewport: ViewportFrame, dinoId: string, isDiscovered: boolean)
	viewport:ClearAllChildren()
	local model = DinoModels.clone(dinoId, 6)
	if model then
		model:PivotTo(CFrame.new())
		model.Parent = viewport
		local cf, size = model:GetBoundingBox()
		local reach = math.max(size.X, size.Y, size.Z)
		local camera = Instance.new("Camera")
		camera.FieldOfView = 40
		-- Heads point towards −Z: look from the front-left, a little above.
		local eye = cf.Position + Vector3.new(-0.75, 0.45, -1).Unit * reach * 1.55
		camera.CFrame = CFrame.lookAt(eye, cf.Position)
		camera.Parent = viewport
		viewport.CurrentCamera = camera
	end
	viewport.Ambient = Color3.fromRGB(170, 170, 170)
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-1, -1.5, -0.6)
	viewport.ImageColor3 = if isDiscovered then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
	viewport.ImageTransparency = if isDiscovered then 0 else 0.15
end

-------------------------------------------------------------------------
-- UI BUILDING
-------------------------------------------------------------------------

local function textStroke(label: TextLabel, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = OUTLINE
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = label
end

local function progressBar(parent: Instance, position: UDim2, size: UDim2): (Frame, Frame, TextLabel)
	local track = Instance.new("Frame")
	track.Position = position
	track.Size = size
	track.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
	track.BorderSizePixel = 0
	track.Parent = parent
	UIKit.corner(track, 6)
	UIKit.stroke(track, OUTLINE, 1.5)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = RECEIVED
	fill.BorderSizePixel = 0
	fill.Parent = track
	UIKit.corner(fill, 6)

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBlack
	text.TextScaled = true
	text.TextColor3 = Color3.new(1, 1, 1)
	text.ZIndex = 2
	text.Parent = track
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 2)
	pad.Parent = text
	textStroke(text, 1.5)
	return track, fill, text
end

local refresh: () -> ()
local showAlbum: (string?, any?) -> ()

local function buildSideButton()
	local button = UIKit.sideButton("IndexButton", "📖", "Index", Color3.fromRGB(30, 190, 245), "Left", 1)

	local b = Instance.new("Frame")
	b.Name = "Badge"
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.new(1, -4, 0, 4)
	b.Size = UDim2.fromOffset(24, 24)
	b.BackgroundColor3 = Color3.fromRGB(235, 50, 50)
	b.BorderSizePixel = 0
	b.Visible = false
	b.Parent = button
	UIKit.corner(b, 12)
	UIKit.stroke(b, Color3.new(1, 1, 1), 2)
	local mark = Instance.new("TextLabel")
	mark.BackgroundTransparency = 1
	mark.Size = UDim2.fromScale(1, 1)
	mark.Font = Enum.Font.GothamBlack
	mark.TextScaled = true
	mark.TextColor3 = Color3.new(1, 1, 1)
	mark.Text = "!"
	mark.Parent = b
	badge = b

	button.Activated:Connect(function()
		IndexController.toggle()
	end)
end

local function buildWindow(parent: Instance): ScreenGui
	local screen = Instance.new("ScreenGui")
	screen.Name = "DinosaurIndexGui"
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = 6
	screen.Enabled = false
	screen.Parent = parent

	local frame = Instance.new("Frame")
	frame.Name = "Window"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BorderSizePixel = 0
	frame.Parent = screen
	UIKit.corner(frame, 16)
	UIKit.stroke(frame, OUTLINE, 3)

	-- Same fit-to-screen scale as UIKit.window (phones)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local camera = workspace.CurrentCamera
		if not camera then return end
		-- the gui's own area (below Roblox's top bar), not the whole viewport
		local area = screen.AbsoluteSize
		if area.X <= 1 or area.Y <= 1 then area = camera.ViewportSize end
		scale.Scale = math.min(1, (area.X - 24) / WIDTH, (area.Y - 8) / HEIGHT)
	end
	fit()
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	-- Header
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 56)
	header.BackgroundColor3 = BLUE
	header.BorderSizePixel = 0
	header.Parent = frame
	UIKit.corner(header, 16)
	local headerGradient = Instance.new("UIGradient")
	headerGradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 175, 225))
	headerGradient.Rotation = 90
	headerGradient.Parent = header
	-- square off the header's bottom corners
	local headerBottom = Instance.new("Frame")
	headerBottom.Position = UDim2.new(0, 0, 1, -16)
	headerBottom.Size = UDim2.new(1, 0, 0, 16)
	headerBottom.BackgroundColor3 = BLUE_DARK
	headerBottom.BorderSizePixel = 0
	headerBottom.Parent = header

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(20, 6)
	title.Size = UDim2.new(1, -90, 0, 42)
	title.Font = Enum.Font.FredokaOne
	title.TextSize = 32
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = "Dinosaur Index"
	title.Parent = header
	textStroke(title, 3)

	local close = UIKit.button(header, "X", UIKit.Colors.Danger)
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -12, 0, 8)
	close.Size = UDim2.fromOffset(40, 40)
	close.Font = Enum.Font.GothamBlack
	close.TextSize = 22
	UIKit.stroke(close, OUTLINE, 2.5)
	close.Activated:Connect(function()
		IndexController.close()
	end)

	-- Left: zones
	local zones = Instance.new("ScrollingFrame")
	zones.Name = "Zones"
	zones.Position = UDim2.fromOffset(14, 68)
	zones.Size = UDim2.fromOffset(196, HEIGHT - 68 - 58)
	zones.BackgroundTransparency = 1
	zones.BorderSizePixel = 0
	zones.ScrollBarThickness = 4
	zones.AutomaticCanvasSize = Enum.AutomaticSize.Y
	zones.CanvasSize = UDim2.new()
	zones.Parent = frame
	local zoneLayout = Instance.new("UIListLayout")
	zoneLayout.Padding = UDim.new(0, 8)
	zoneLayout.SortOrder = Enum.SortOrder.LayoutOrder
	zoneLayout.Parent = zones
	zoneList = zones

	-- Centre: card grid
	local cards = Instance.new("ScrollingFrame")
	cards.Name = "Grid"
	cards.Position = UDim2.fromOffset(222, 68)
	cards.Size = UDim2.fromOffset(WIDTH - 222 - PANEL_W - 26, HEIGHT - 68 - 58)
	cards.BackgroundColor3 = Color3.fromRGB(32, 37, 48)
	cards.BorderSizePixel = 0
	cards.ScrollBarThickness = 5
	cards.AutomaticCanvasSize = Enum.AutomaticSize.Y
	cards.CanvasSize = UDim2.new()
	cards.Parent = frame
	UIKit.corner(cards, 12)
	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(122, 150)
	gridLayout.CellPadding = UDim2.fromOffset(10, 10)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gridLayout.Parent = cards
	local gridPad = Instance.new("UIPadding")
	gridPad.PaddingTop = UDim.new(0, 10)
	gridPad.PaddingBottom = UDim.new(0, 10)
	gridPad.Parent = cards
	grid = cards

	-- Right: detail panel
	local panel = Instance.new("Frame")
	panel.Name = "Detail"
	panel.Position = UDim2.new(1, -PANEL_W - 14, 0, 68)
	panel.Size = UDim2.fromOffset(PANEL_W, HEIGHT - 68 - 58)
	panel.BackgroundColor3 = UIKit.Colors.Card
	panel.BorderSizePixel = 0
	panel.Parent = frame
	UIKit.corner(panel, 12)
	UIKit.stroke(panel, OUTLINE, 2)

	local art = Instance.new("ViewportFrame")
	art.Name = "Art"
	art.Position = UDim2.fromOffset(10, 10)
	art.Size = UDim2.new(1, -20, 0, 118)
	art.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
	art.BorderSizePixel = 0
	art.Parent = panel
	UIKit.corner(art, 10)
	detail.Art = art

	local name = UIKit.label(panel, "???", 20, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	name.Position = UDim2.fromOffset(12, 132)
	name.Size = UDim2.new(1, -24, 0, 26)
	name.TextXAlignment = Enum.TextXAlignment.Center
	detail.Name = name

	local rarity = UIKit.label(panel, "", 14, UIKit.Colors.SubText, Enum.Font.GothamBold)
	rarity.Position = UDim2.fromOffset(12, 158)
	rarity.Size = UDim2.new(1, -24, 0, 18)
	rarity.TextXAlignment = Enum.TextXAlignment.Center
	detail.Rarity = rarity

	local income = UIKit.label(panel, "", 14, UIKit.Colors.Money, Enum.Font.GothamBold)
	income.Position = UDim2.fromOffset(12, 178)
	income.Size = UDim2.new(1, -24, 0, 18)
	income.TextXAlignment = Enum.TextXAlignment.Center
	income.TextScaled = true
	detail.Income = income

	-- Variant Album: a row of size chips and a row of skin chips
	local albumBox = Instance.new("Frame")
	albumBox.Name = "Album"
	albumBox.Position = UDim2.fromOffset(10, 202)
	albumBox.Size = UDim2.new(1, -20, 0, 160)
	albumBox.BackgroundColor3 = Color3.fromRGB(26, 31, 40)
	albumBox.BorderSizePixel = 0
	albumBox.Parent = panel
	UIKit.corner(albumBox, 10)
	UIKit.stroke(albumBox, Color3.fromRGB(150, 110, 255), 1.5)

	local albumTitle = UIKit.label(albumBox, "Variant Album", 14, Color3.fromRGB(200, 170, 255), Enum.Font.GothamBlack)
	albumTitle.Position = UDim2.fromOffset(8, 4)
	albumTitle.Size = UDim2.new(1, -16, 0, 18)
	albumTitle.TextXAlignment = Enum.TextXAlignment.Center
	detail.AlbumTitle = albumTitle

	local SHORT = {
		Small = "SML", Medium = "MED", Large = "LRG", Giant = "GNT", Titanic = "TTN", Colossal = "COL",
		Normal = "NRM", Silver = "SLV", Gold = "GLD", Diamond = "DIA", Prismatic = "PRS",
	}
	local function chipRow(y: number, labelText: string, names: { string }): (TextLabel, { [string]: TextLabel })
		local label = UIKit.label(albumBox, labelText, 12, UIKit.Colors.SubText, Enum.Font.GothamBold)
		label.Position = UDim2.fromOffset(8, y)
		label.Size = UDim2.new(1, -16, 0, 15)
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextScaled = true
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Position = UDim2.fromOffset(8, y + 17)
		row.Size = UDim2.new(1, -16, 0, 26)
		row.Parent = albumBox
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, 4)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = row
		local chips: { [string]: TextLabel } = {}
		local width = (PANEL_W - 36 - (#names - 1) * 4) / #names
		for i, n in names do
			local chip = Instance.new("TextLabel")
			chip.Name = n
			chip.LayoutOrder = i
			chip.Size = UDim2.fromOffset(width, 26)
			chip.BorderSizePixel = 0
			chip.Font = Enum.Font.GothamBlack
			chip.TextSize = 12
			chip.Text = SHORT[n] or n
			chip.Parent = row
			UIKit.corner(chip, 6)
			UIKit.stroke(chip, OUTLINE, 1.5)
			textStroke(chip, 1)
			chips[n] = chip
		end
		return label, chips
	end
	detail.SizesLabel, detail.SizeChips = chipRow(24, "Sizes", AlbumConfig.Sizes)
	detail.SkinsLabel, detail.SkinChips = chipRow(70, "Skins", AlbumConfig.Skins)

	local mastery = Instance.new("TextLabel")
	mastery.Name = "Mastery"
	mastery.Position = UDim2.fromOffset(8, 118)
	mastery.Size = UDim2.new(1, -16, 0, 34)
	mastery.BackgroundColor3 = LOCKED
	mastery.BorderSizePixel = 0
	mastery.Font = Enum.Font.GothamBlack
	mastery.TextScaled = true
	mastery.TextColor3 = Color3.new(1, 1, 1)
	mastery.Parent = albumBox
	UIKit.corner(mastery, 8)
	UIKit.stroke(mastery, OUTLINE, 2)
	textStroke(mastery, 1.2)
	local masteryPad = Instance.new("UIPadding")
	masteryPad.PaddingLeft = UDim.new(0, 6)
	masteryPad.PaddingRight = UDim.new(0, 6)
	masteryPad.PaddingTop = UDim.new(0, 3)
	masteryPad.PaddingBottom = UDim.new(0, 3)
	masteryPad.Parent = mastery
	detail.Mastery = mastery

	local rewardBox = Instance.new("Frame")
	rewardBox.Name = "RewardBox"
	rewardBox.Position = UDim2.new(0, 10, 1, -100)
	rewardBox.Size = UDim2.new(1, -20, 0, 90)
	rewardBox.BackgroundColor3 = Color3.fromRGB(26, 31, 40)
	rewardBox.BorderSizePixel = 0
	rewardBox.Parent = panel
	UIKit.corner(rewardBox, 10)
	UIKit.stroke(rewardBox, UIKit.Colors.Gold, 1.5)

	local rewardTitle = UIKit.label(rewardBox, "Discovery Reward", 14, UIKit.Colors.Gold, Enum.Font.GothamBlack)
	rewardTitle.Position = UDim2.fromOffset(8, 4)
	rewardTitle.Size = UDim2.new(1, -16, 0, 16)
	rewardTitle.TextXAlignment = Enum.TextXAlignment.Center

	local rewardValue = UIKit.label(rewardBox, "+$0", 34, UIKit.Colors.Money, Enum.Font.FredokaOne)
	rewardValue.Position = UDim2.fromOffset(8, 20)
	rewardValue.Size = UDim2.new(1, -16, 0, 30)
	rewardValue.TextXAlignment = Enum.TextXAlignment.Center
	rewardValue.TextScaled = true -- money and XP on one line
	detail.RewardValue = rewardValue

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.AnchorPoint = Vector2.new(0.5, 0)
	status.Position = UDim2.new(0.5, 0, 0, 54)
	status.Size = UDim2.new(1, -40, 0, 28)
	status.BackgroundColor3 = LOCKED
	status.BorderSizePixel = 0
	status.Font = Enum.Font.GothamBlack
	status.TextSize = 18
	status.TextColor3 = Color3.new(1, 1, 1)
	status.Text = "LOCKED"
	status.Parent = rewardBox
	UIKit.corner(status, 8)
	UIKit.stroke(status, OUTLINE, 2)
	textStroke(status, 1.5)
	detail.Status = status

	-- Footer: overall progress
	local _, fill, text = progressBar(frame, UDim2.new(0, 14, 1, -44), UDim2.new(1, -28, 0, 30))
	footerFill = fill
	footerText = text

	return screen
end

-------------------------------------------------------------------------
-- REFRESH
-------------------------------------------------------------------------

--- Variant Album of a species: sizes/skins caged so far and its row rewards.
local function albumCount(dinoId: string): (number, number)
	local entry = album[dinoId]
	local have = if entry then AlbumConfig.count(entry.Sizes, AlbumConfig.Sizes) + AlbumConfig.count(entry.Skins, AlbumConfig.Skins) else 0
	return have, #AlbumConfig.Sizes + #AlbumConfig.Skins
end

local function isMastered(dinoId: string): boolean
	local entry = album[dinoId]
	return entry ~= nil and entry.Claimed ~= nil and entry.Claimed.Master == true
end

function showAlbum(dinoId: string?, dino: any?)
	local entry = if dinoId then album[dinoId] else nil
	local sizes = if entry then entry.Sizes or {} else {}
	local skins = if entry then entry.Skins or {} else {}
	local claimed = if entry then entry.Claimed or {} else {}
	for name, chip in detail.SizeChips do
		local on = sizes[name] == true
		chip.BackgroundColor3 = if on then VariantConfig.getSize(name).Color else Color3.fromRGB(45, 50, 62)
		chip.TextColor3 = if on then Color3.new(1, 1, 1) else Color3.fromRGB(120, 126, 140)
	end
	for name, chip in detail.SkinChips do
		local on = skins[name] == true
		chip.BackgroundColor3 = if on then VariantConfig.getSkin(name).Color else Color3.fromRGB(45, 50, 62)
		chip.TextColor3 = if on then Color3.new(1, 1, 1) else Color3.fromRGB(120, 126, 140)
	end
	if not dinoId or not dino then
		detail.AlbumTitle.Text = "Variant Album"
		detail.SizesLabel.Text = "Sizes"
		detail.SkinsLabel.Text = "Skins"
		detail.Mastery.Text = ""
		return
	end
	local have, total = albumCount(dinoId)
	detail.AlbumTitle.Text = string.format("Variant Album  %d/%d", have, total)
	local xp = DinosaurConfig.getDiscoveryXP(dinoId)
	local function rowText(title: string, kind: string, n: number, of: number, done: boolean): string
		local money = AlbumConfig.getReward(kind, dino.BaseIncome, xp)
		return string.format("%s %d/%d  ·  %s", title, n, of, if done then "✅ claimed" else "full row: " .. ItemUtils.formatMoney(money))
	end
	detail.SizesLabel.Text = rowText("Sizes", "Sizes", AlbumConfig.count(sizes, AlbumConfig.Sizes), #AlbumConfig.Sizes, claimed.Sizes == true)
	detail.SkinsLabel.Text = rowText("Skins", "Skins", AlbumConfig.count(skins, AlbumConfig.Skins), #AlbumConfig.Skins, claimed.Skins == true)
	local bonus = math.floor(AlbumConfig.MasteryIncomeBonus * 100)
	if claimed.Master then
		detail.Mastery.Text = string.format("👑 MASTERED  ·  +%d%% income", bonus)
		detail.Mastery.BackgroundColor3 = UIKit.Colors.Gold
	else
		detail.Mastery.Text = string.format("👑 Both rows = Mastery: +%d%% income + badge", bonus)
		detail.Mastery.BackgroundColor3 = Color3.fromRGB(70, 60, 110)
	end
end

local function showDetail(dinoId: string?)
	selectedDino = dinoId
	local dino = if dinoId then DinosaurConfig.getDinosaur(dinoId) else nil
	if not dino or not dinoId then
		detail.Name.Text = "???"
		detail.Rarity.Text = ""
		detail.Income.Text = ""
		detail.RewardValue.Text = ""
		detail.Art:ClearAllChildren()
		showAlbum(nil, nil)
		return
	end
	local isFound = discovered[dinoId] == true
	setPreview(detail.Art, dinoId, isFound)
	detail.Name.Text = if isFound then dino.Name else "???"
	detail.Rarity.Text = dino.Rarity
	detail.Rarity.TextColor3 = rarityColor(dino.Rarity)
	-- base income (2× buff included) for a Pequeno / Normal one, up to ×37.5
	-- for a Colossal Prismatic
	local perSecond = ItemUtils.getSpeciesIncomePerTick(dinoId) / EconomyConfig.IncomeTickInterval
	local best = VariantConfig.Sizes.Colossal.IncomeMultiplier * VariantConfig.Skins.Prismatic.IncomeMultiplier
	-- shown before discovery too: it is what makes a species worth hunting
	detail.Income.Text = string.format("Earns %s (up to %s)", ItemUtils.formatIncomePerSecond(perSecond), ItemUtils.formatIncomePerSecond(perSecond * best))
	detail.RewardValue.Text = string.format("+$%d  ⭐%d XP", DinosaurConfig.getDiscoveryReward(dinoId), DinosaurConfig.getDiscoveryXP(dinoId))
	detail.Status.Text = if isFound then "CLAIMED" else "LOCKED"
	detail.Status.BackgroundColor3 = if isFound then RECEIVED else LOCKED
	showAlbum(dinoId, dino)
end

local function buildCard(dinoId: string, order: number)
	local dino = DinosaurConfig.getDinosaur(dinoId)
	if not dino or not grid then return end
	local isFound = discovered[dinoId] == true
	local color = rarityColor(dino.Rarity)

	local card = Instance.new("TextButton")
	card.Name = dinoId
	card.LayoutOrder = order
	card.AutoButtonColor = true
	card.Text = ""
	card.BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.35)
	card.BorderSizePixel = 0
	card.Parent = grid
	UIKit.corner(card, 12)
	UIKit.stroke(card, if selectedDino == dinoId then Color3.new(1, 1, 1) else OUTLINE, if selectedDino == dinoId then 3 else 2)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(140, 140, 140))
	gradient.Rotation = 90
	gradient.Parent = card

	local nameLabel = Instance.new("TextLabel")
	nameLabel.BackgroundTransparency = 1
	nameLabel.Position = UDim2.fromOffset(6, 4)
	nameLabel.Size = UDim2.new(1, -12, 0, 22)
	nameLabel.Font = Enum.Font.FredokaOne
	nameLabel.TextScaled = true
	nameLabel.TextColor3 = Color3.new(1, 1, 1)
	nameLabel.Text = if isFound then dino.Name else "???"
	nameLabel.Parent = card
	textStroke(nameLabel, 1.5)

	local viewport = Instance.new("ViewportFrame")
	viewport.BackgroundTransparency = 1
	viewport.Position = UDim2.fromOffset(4, 26)
	viewport.Size = UDim2.new(1, -8, 1, -50)
	viewport.Parent = card
	setPreview(viewport, dinoId, isFound)

	local rarityLabel = Instance.new("TextLabel")
	rarityLabel.BackgroundTransparency = 1
	rarityLabel.Position = UDim2.new(0, 6, 1, -22)
	rarityLabel.Size = UDim2.new(1, -12, 0, 18)
	rarityLabel.Font = Enum.Font.GothamBlack
	rarityLabel.TextScaled = true
	rarityLabel.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
	rarityLabel.Text = string.format("%s · %s", dino.Rarity,
		ItemUtils.formatIncomePerSecond(ItemUtils.getSpeciesIncomePerTick(dinoId) / EconomyConfig.IncomeTickInterval))
	rarityLabel.Parent = card
	textStroke(rarityLabel, 1.5)

	-- Variant Album progress (top-right corner) and the mastery crown
	if isFound then
		local have, total = albumCount(dinoId)
		local count = Instance.new("TextLabel")
		count.Name = "AlbumCount"
		count.AnchorPoint = Vector2.new(1, 0)
		count.Position = UDim2.new(1, -4, 0, 26)
		count.Size = UDim2.fromOffset(40, 16)
		count.BackgroundColor3 = if isMastered(dinoId) then UIKit.Colors.Gold else Color3.fromRGB(90, 70, 160)
		count.BorderSizePixel = 0
		count.Font = Enum.Font.GothamBlack
		count.TextScaled = true
		count.TextColor3 = Color3.new(1, 1, 1)
		count.Text = if isMastered(dinoId) then "👑" else string.format("%d/%d", have, total)
		count.ZIndex = 3
		count.Parent = card
		UIKit.corner(count, 6)
		textStroke(count, 1)
	end

	card.Activated:Connect(function()
		showDetail(dinoId)
		refresh()
	end)
end

local function buildZoneTab(entry: ZoneEntry, order: number)
	if not zoneList then return end
	local zone = entry.Zone
	local isSelected = selectedZone == zone.ZoneID
	local color = ZONE_COLORS[zone.ZoneID] or BLUE

	local tab = Instance.new("TextButton")
	tab.Name = zone.ZoneID
	tab.LayoutOrder = order
	tab.AutoButtonColor = true
	tab.Text = ""
	tab.Size = UDim2.new(1, -6, 0, 88)
	tab.BackgroundColor3 = color
	tab.BorderSizePixel = 0
	tab.Parent = zoneList
	UIKit.corner(tab, 12)
	UIKit.stroke(tab, if isSelected then Color3.new(1, 1, 1) else OUTLINE, if isSelected then 3 else 2)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(110, 110, 110))
	gradient.Rotation = 90
	gradient.Parent = tab

	local name = Instance.new("TextLabel")
	name.BackgroundTransparency = 1
	name.Position = UDim2.fromOffset(10, 8)
	name.Size = UDim2.new(1, -20, 0, 26)
	name.Font = Enum.Font.FredokaOne
	name.TextScaled = true
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextColor3 = Color3.new(1, 1, 1)
	name.Text = zone.Name
	name.Parent = tab
	textStroke(name, 2)

	local levelText = Instance.new("TextLabel")
	levelText.BackgroundTransparency = 1
	levelText.Position = UDim2.fromOffset(10, 34)
	levelText.Size = UDim2.new(1, -20, 0, 16)
	levelText.Font = Enum.Font.GothamBold
	levelText.TextScaled = true
	levelText.TextXAlignment = Enum.TextXAlignment.Left
	levelText.TextColor3 = Color3.new(1, 1, 1)
	levelText.Text = string.format("Level %d", zone.RequiredLevel)
	levelText.Parent = tab
	textStroke(levelText, 1)

	local found = countDiscovered(entry.Dinosaurs)
	local _, fill, text = progressBar(tab, UDim2.new(0, 10, 1, -28), UDim2.new(1, -20, 0, 20))
	fill.Size = UDim2.fromScale(if #entry.Dinosaurs > 0 then found / #entry.Dinosaurs else 0, 1)
	text.Text = string.format("%d/%d", found, #entry.Dinosaurs)

	tab.Activated:Connect(function()
		selectedZone = zone.ZoneID
		selectedDino = entry.Dinosaurs[1]
		refresh()
	end)
end

function refresh()
	if not gui or not gui.Enabled then return end
	if not selectedZone and zoneEntries[1] then
		selectedZone = zoneEntries[1].Zone.ZoneID
	end

	if zoneList then
		for _, child in zoneList:GetChildren() do
			if child:IsA("GuiButton") then child:Destroy() end
		end
	end
	if grid then
		for _, child in grid:GetChildren() do
			if child:IsA("GuiButton") then child:Destroy() end
		end
	end

	local current: ZoneEntry? = nil
	for i, entry in zoneEntries do
		buildZoneTab(entry, i)
		if entry.Zone.ZoneID == selectedZone then
			current = entry
		end
	end
	if current then
		if not selectedDino or not table.find(current.Dinosaurs, selectedDino) then
			selectedDino = current.Dinosaurs[1]
		end
		for i, dinoId in current.Dinosaurs do
			buildCard(dinoId, i)
		end
	end
	showDetail(selectedDino)

	local total = totalSpecies()
	local found = countDiscovered(nil)
	if footerFill then
		TweenService:Create(footerFill, TweenInfo.new(0.3), { Size = UDim2.fromScale(if total > 0 then found / total else 0, 1) }):Play()
	end
	if footerText then
		footerText.Text = string.format("Unlocked: %d/%d", found, total)
	end
end

-------------------------------------------------------------------------
-- PUBLIC
-------------------------------------------------------------------------

local function setBadge(on: boolean)
	hasNews = on
	if badge then
		badge.Visible = on
	end
end

function IndexController.open()
	if not gui then return end
	gui.Enabled = true
	setBadge(false)
	refresh()
end

function IndexController.close()
	if gui then
		gui.Enabled = false
	end
end

function IndexController.toggle()
	if gui and gui.Enabled then
		IndexController.close()
	else
		IndexController.open()
	end
end

--- Replaces the known discoveries (from PlayerDataLoaded / IndexUpdated) and, when
--- given, the Variant Album.
local function setDiscovered(map: any, newDinosaurId: any?, newAlbum: any?)
	if typeof(map) ~= "table" then return end
	if typeof(newAlbum) == "table" then
		album = newAlbum
	end
	local clean: { [string]: boolean } = {}
	for id, found in map do
		if typeof(id) == "string" and found == true then
			clean[id] = true
		end
	end
	discovered = clean
	if typeof(newDinosaurId) == "string" then
		-- Jump the book to the new species and flag the side button.
		for _, entry in zoneEntries do
			if table.find(entry.Dinosaurs, newDinosaurId) then
				selectedZone = entry.Zone.ZoneID
			end
		end
		selectedDino = newDinosaurId
		if not (gui and gui.Enabled) then
			setBadge(true)
		end
	end
	refresh()
end

function IndexController.init()
	local playerGui = player:WaitForChild("PlayerGui")

	buildSideButton()

	gui = buildWindow(playerGui)

	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	if remotes then
		local loaded = remotes:FindFirstChild("PlayerDataLoaded") :: RemoteEvent?
		if loaded then
			loaded.OnClientEvent:Connect(function(data: any)
				if typeof(data) == "table" then
					setDiscovered(data.DiscoveredDinosaurs or {}, nil, data.IndexAlbum)
				end
			end)
		end
		local updated = remotes:WaitForChild("IndexUpdated", 5) :: RemoteEvent?
		if updated then
			updated.OnClientEvent:Connect(function(map: any, newDinosaurId: any?, _reward: any?, newAlbum: any?)
				setDiscovered(map, newDinosaurId, newAlbum)
			end)
		end
	end

	-- In case both events fired before this controller was listening
	task.spawn(function()
		local functions = ReplicatedStorage:FindFirstChild("RemoteFunctions")
		local getData = if functions then functions:FindFirstChild("GetPlayerData") else nil
		if getData and getData:IsA("RemoteFunction") then
			local ok, data = pcall(function()
				return getData:InvokeServer()
			end)
			if ok and typeof(data) == "table" and next(discovered) == nil then
				setDiscovered(data.DiscoveredDinosaurs or {}, nil, data.IndexAlbum)
			end
		end
	end)

	print("[IndexController] Initialized.")
end

return IndexController
