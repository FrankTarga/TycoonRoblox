--!strict
--[[
	CageManagerController
	Side panel to manage the player's cage without walking to it (quality of life;
	placing with E at the cage and the collect pad still work as before).

	  - Paw button on the right edge of the screen. It slides the panel in from the
	    right; the red ">" tab on the panel's left edge slides it back out.
	  - Header: "X/Y Active · Lv N" (dinosaurs caged / cage capacity / cage level) and
	    "⬆ LV n · m SLOTS [$price]", which buys the next cage level (CageConfig;
	    CageService.upgradeCage via UpgradeCage): more slots and a new skin.
	    The same upgrade is sold by the console in front of the pen (UnlockService).
	  - "Equip Best" (bottom of the panel, with a backpack-count badge): the server fills
	    the cage with the best earners among the caged and inventory dinosaurs
	    (CageService.equipBestDinosaurs).
	  - The panel sits above the event pill ("Meteors in …") and scales down to fit.
	  - One row per caged dinosaur: model on a rarity-coloured tile, name, money per
	    second, and a red "Vender" button (press twice: the first press asks to confirm).
	    Empty slots show as "Empty Slot" at the end.

	The server decides everything; every call returns { Success, Message, State } and
	the panel redraws from State (CageService.getManagerState).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)

local CageManagerController = {}

local player = Players.LocalPlayer

local PANEL_W, PANEL_H = 370, 430
local ROW_H = 74
local EQUIP_H = 52           -- Equip Best button height
local EQUIP_LIP = 5          -- its darker 3D edge showing below it
local BOTTOM_AREA = 10 + EQUIP_H + EQUIP_LIP + 4 + 22 + 4 -- margin, button, lip, gap, status line, gap
local TOP_MARGIN = 12
local DEFAULT_BOTTOM = 16 + 44 + 12 -- the event pill (EventController) plus a gap
local OUTLINE = Color3.fromRGB(12, 18, 32)
local ORANGE = Color3.fromRGB(255, 140, 40)
local RED = Color3.fromRGB(225, 40, 45)
local GREEN = Color3.fromRGB(60, 190, 80)
local GREEN_DARK = Color3.fromRGB(30, 110, 45)
local WOOD = Color3.fromRGB(205, 160, 110)
local SLIDE = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local remotes: Folder? = nil
local screen: ScreenGui? = nil
local panel: Frame? = nil
local pawButton: TextButton? = nil
local countLabel: TextLabel? = nil
local buyButton: TextButton? = nil
local equipBadge: TextLabel? = nil
local panelBottom = DEFAULT_BOTTOM -- px kept free under the panel (the event pill)
local list: ScrollingFrame? = nil
local statusLabel: TextLabel? = nil

local fitPanel: (() -> ())? = nil
local isOpen = false
local busy = false
local state: any = nil
local pendingRefresh = false

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

--- 950 → "950", 12_500 → "12.5K", 3_400_000 → "3.4M" …
local function short(n: number): string
	local units = { "", "K", "M", "B", "T", "Qa" }
	local i = 1
	while math.abs(n) >= 1000 and i < #units do
		n /= 1000
		i += 1
	end
	if i == 1 then
		return tostring(math.floor(n))
	end
	local text = string.format("%.1f", n):gsub("%.0$", "")
	return text .. units[i]
end

local function perSecond(n: number): string
	if n >= 100 then
		return "$" .. short(n) .. "/s"
	end
	return (string.format("$%.2f", n):gsub("0$", ""):gsub("%.0$", "")) .. "/s"
end

local function rarityColor(rarity: string): Color3
	local info = RarityConfig.getRarity(rarity)
	return if info then info.Color else Color3.fromRGB(170, 170, 170)
end

local function textStroke(label: TextLabel | TextButton, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = OUTLINE
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = label
end

local function gradient(parent: Instance, bottom: Color3)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(Color3.new(1, 1, 1), bottom)
	g.Rotation = 90
	g.Parent = parent
end

local function chunkyButton(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.Parent = parent
	UIKit.corner(b, 8)
	UIKit.stroke(b, OUTLINE, 2.5)
	gradient(b, Color3.fromRGB(170, 170, 170))
	textStroke(b, 1.5)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 5)
	pad.PaddingBottom = UDim.new(0, 5)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = b
	return b
end

local function setPreview(viewport: ViewportFrame, dinoId: string, skinTier: string?)
	viewport:ClearAllChildren()
	local model = DinoModels.clone(dinoId, 6)
	if not model then return end
	VisualUtils.applySkin(model, skinTier) -- the finish (particles don't show in viewports)
	model:PivotTo(CFrame.new())
	model.Parent = viewport
	local cf, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	camera.CFrame = CFrame.lookAt(cf.Position + Vector3.new(-0.75, 0.45, -1).Unit * reach * 1.5, cf.Position)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	viewport.Ambient = Color3.fromRGB(170, 170, 170)
	viewport.LightDirection = Vector3.new(-1, -1.5, -0.6)
end

local function showStatus(text: string, ok: boolean)
	local label = statusLabel
	if not label or text == "" then return end
	label.Text = text
	label.TextColor3 = if ok then UIKit.Colors.Money else UIKit.Colors.Danger
	label.TextTransparency = 0
	local stamp = os.clock()
	label:SetAttribute("Stamp", stamp)
	task.delay(2.5, function()
		if label:GetAttribute("Stamp") == stamp then
			TweenService:Create(label, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		end
	end)
end

-------------------------------------------------------------------------
-- DRAWING
-------------------------------------------------------------------------

local call: (name: string, arg: any?) -> ()

local function buildRow(entry: any, order: number)
	if not list then return end
	local color = rarityColor(entry.Rarity)

	local row = Instance.new("Frame")
	row.Name = entry.CageID
	row.LayoutOrder = order
	row.Size = UDim2.new(1, -10, 0, ROW_H)
	row.BackgroundColor3 = Color3.fromRGB(58, 62, 74)
	row.BorderSizePixel = 0
	row.Parent = list
	UIKit.corner(row, 10)
	UIKit.stroke(row, OUTLINE, 2)
	gradient(row, Color3.fromRGB(150, 150, 150))

	local tile = Instance.new("Frame")
	tile.Position = UDim2.fromOffset(8, 8)
	tile.Size = UDim2.fromOffset(ROW_H - 16, ROW_H - 16)
	tile.BackgroundColor3 = color
	tile.BorderSizePixel = 0
	tile.Parent = row
	UIKit.corner(tile, 8)
	UIKit.stroke(tile, OUTLINE, 1.5)
	gradient(tile, Color3.fromRGB(90, 90, 90))

	local viewport = Instance.new("ViewportFrame")
	viewport.BackgroundTransparency = 1
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.Parent = tile
	setPreview(viewport, entry.DinosaurID, entry.SkinTier)

	local name = Instance.new("TextLabel")
	name.BackgroundTransparency = 1
	name.Position = UDim2.fromOffset(ROW_H, 5)
	name.Size = UDim2.new(1, -(ROW_H + 112), 0, 22)
	name.Font = Enum.Font.FredokaOne
	name.TextScaled = true
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextColor3 = Color3.new(1, 1, 1)
	name.Text = entry.Name
	name.Parent = row
	textStroke(name, 1.5)

	-- the number that ranks the dinosaur, big; its size and skin below
	local earns = Instance.new("TextLabel")
	earns.BackgroundTransparency = 1
	earns.Position = UDim2.fromOffset(ROW_H, 28)
	earns.Size = UDim2.new(1, -(ROW_H + 112), 0, 24)
	earns.Font = Enum.Font.FredokaOne
	earns.TextScaled = true
	earns.TextXAlignment = Enum.TextXAlignment.Left
	earns.TextColor3 = UIKit.Colors.Money
	earns.Text = perSecond(entry.IncomePerSecond)
	earns.Parent = row
	textStroke(earns, 1.5)

	local income = Instance.new("TextLabel")
	income.BackgroundTransparency = 1
	income.Position = UDim2.fromOffset(ROW_H, 55)
	income.Size = UDim2.new(1, -(ROW_H + 112), 0, 14)
	income.Font = Enum.Font.GothamBold
	income.TextScaled = true
	income.TextXAlignment = Enum.TextXAlignment.Left
	income.TextColor3 = Color3.fromRGB(200, 205, 215)
	-- "Colossal ×5 · Prismatic ×7.5"
	local size = VariantConfig.getSize(entry.SizeTier)
	local skin = VariantConfig.getSkin(entry.SkinTier)
	local function mult(n: number): string
		return "×" .. (string.gsub(string.format("%.2f", n), "%.?0+$", ""))
	end
	income.RichText = true
	income.Text = string.format('<font color="#%s">%s %s</font> · <font color="#%s">%s %s</font>',
		size.Color:ToHex(), size.DisplayName, mult(size.IncomeMultiplier),
		skin.Color:ToHex(), skin.DisplayName, mult(skin.IncomeMultiplier))
	income.Parent = row

	local sell = chunkyButton(row, string.format("Sell $%s", short(entry.SellPrice)), RED)
	sell.AnchorPoint = Vector2.new(1, 0.5)
	sell.Position = UDim2.new(1, -8, 0.5, 0)
	sell.Size = UDim2.fromOffset(100, 46)
	sell.Visible = not entry.Boss -- boss rewards are never sold

	-- Two presses: the first only arms the button for a moment.
	local armedAt = 0
	sell.Activated:Connect(function()
		if os.clock() - armedAt < 2.5 then
			armedAt = 0
			call("SellCagedDinosaur", entry.CageID)
			return
		end
		armedAt = os.clock()
		sell.Text = "Confirm?"
		sell.BackgroundColor3 = Color3.fromRGB(240, 170, 30)
		local stamp = armedAt
		task.delay(2.5, function()
			if armedAt == stamp and sell.Parent then
				sell.Text = string.format("Sell $%s", short(entry.SellPrice))
				sell.BackgroundColor3 = RED
			end
		end)
	end)
end

local function buildEmptyRow(order: number)
	if not list then return end
	local row = Instance.new("Frame")
	row.Name = "Empty"
	row.LayoutOrder = order
	row.Size = UDim2.new(1, -10, 0, 40)
	row.BackgroundColor3 = Color3.fromRGB(40, 44, 54)
	row.BackgroundTransparency = 0.25
	row.BorderSizePixel = 0
	row.Parent = list
	UIKit.corner(row, 10)
	UIKit.stroke(row, Color3.fromRGB(80, 86, 100), 1.5)
	local text = UIKit.label(row, "Empty Slot", 16, UIKit.Colors.SubText, Enum.Font.GothamBold)
	text.Size = UDim2.fromScale(1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Center
end

local function render()
	if not state or not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	local ranked = table.clone(state.Cages)
	table.sort(ranked, function(a, b)
		if a.IncomePerSecond ~= b.IncomePerSecond then return a.IncomePerSecond > b.IncomePerSecond end
		return a.CageID < b.CageID
	end)
	for i, entry in ranked do
		buildRow(entry, i)
	end
	for i = state.Count + 1, state.Capacity do
		buildEmptyRow(1000 + i)
	end

	if countLabel then
		countLabel.Text = string.format("%d/%d Active · Lv %d", state.Count, state.Capacity, state.CageLevel or 1)
	end
	if buyButton then
		if state.CanUpgrade then
			-- e.g. "⬆ LV 2 · 9 SLOTS [$20K]"
			buyButton.Text = string.format("⬆ LV %d · %d SLOTS [$%s]", (state.CageLevel or 1) + 1, state.NextCapacity, short(state.UpgradeCost))
			buyButton.BackgroundColor3 = if state.Money >= state.UpgradeCost then RED else Color3.fromRGB(120, 60, 60)
		else
			buyButton.Text = "MAX LEVEL"
			buyButton.BackgroundColor3 = UIKit.Colors.Disabled
		end
	end
	if equipBadge then
		equipBadge.Visible = state.InventoryDinosaurs > 0
		equipBadge.Text = string.format("%d in backpack", state.InventoryDinosaurs)
	end
end

function call(name: string, arg: any?)
	if busy or not remotes then return end
	local remote = remotes:FindFirstChild(name) :: RemoteFunction?
	if not remote then return end
	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(arg)
	end)
	busy = false
	if ok and typeof(result) == "table" then
		if result.State then
			state = result.State
			render()
		end
		if name ~= "GetCageManager" then
			showStatus(tostring(result.Message or ""), result.Success == true)
		end
	end
end

local function refreshSoon()
	if not isOpen or pendingRefresh then return end
	pendingRefresh = true
	task.delay(0.25, function()
		pendingRefresh = false
		if isOpen then call("GetCageManager") end
	end)
end

-------------------------------------------------------------------------
-- OPEN / CLOSE
-------------------------------------------------------------------------

function CageManagerController.isOpen(): boolean
	return isOpen
end

function CageManagerController.open()
	if not panel then return end
	-- the Growing Eggs window opens in the same place: close it first
	local eggs = script.Parent:FindFirstChild("EggController")
	if eggs then
		local ok, ec = pcall(require, eggs)
		if ok and ec and ec.isOpen and ec.isOpen() then ec.close() end
	end
	isOpen = true
	panel.Visible = true
	if fitPanel then fitPanel() end
	TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, -12, 1, -panelBottom) }):Play()
	-- the panel slides over the right column: hide the whole column meanwhile
	local column = pawButton and pawButton.Parent
	if column and column:IsA("GuiObject") then column.Visible = false end
	call("GetCageManager")
end

function CageManagerController.close()
	if not panel then return end
	isOpen = false
	local tween = TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, PANEL_W + 60, 1, -panelBottom) })
	tween:Play()
	tween.Completed:Once(function()
		if not isOpen and panel then panel.Visible = false end
	end)
	local column = pawButton and pawButton.Parent
	if column and column:IsA("GuiObject") then column.Visible = true end
end

function CageManagerController.toggle()
	if isOpen then CageManagerController.close() else CageManagerController.open() end
end

-------------------------------------------------------------------------
-- BUILD
-------------------------------------------------------------------------

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CageManagerGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")
	screen = gui

	-- Paw button (top of the right column)
	local paw = UIKit.sideButton("CageManagerButton", "🐾", "Cages", ORANGE, "Right", 1)
	paw.Activated:Connect(CageManagerController.toggle)
	pawButton = paw

	-- Panel (starts off-screen to the right)
	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	-- anchored bottom-right, sitting just above the event pill ("Meteors in …")
	frame.AnchorPoint = Vector2.new(1, 1)
	frame.Position = UDim2.new(1, PANEL_W + 60, 1, -panelBottom)
	frame.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
	frame.BackgroundColor3 = Color3.fromRGB(34, 37, 46)
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	UIKit.corner(frame, 12)
	UIKit.stroke(frame, OUTLINE, 3)
	panel = frame

	-- Fit between the top of the screen and the event pill (scaled down on small
	-- screens, e.g. phones); the UIScale shrinks it towards its bottom-right anchor.
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local watchedPill: GuiObject? = nil
	local function fit()
		local screenSize = gui.AbsoluteSize
		if screenSize.Y <= 0 then return end
		local bottom = DEFAULT_BOTTOM
		local eventGui = player.PlayerGui:FindFirstChild("EventGui")
		local pill = if eventGui then eventGui:FindFirstChild("EventPill") :: GuiObject? else nil
		if pill then
			if pill ~= watchedPill then
				watchedPill = pill
				pill:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
				pill:GetPropertyChangedSignal("Visible"):Connect(fit)
			end
			if pill.Visible and pill.AbsolutePosition.Y > screenSize.Y / 2 then
				bottom = math.max(bottom, screenSize.Y - pill.AbsolutePosition.Y + 12)
			end
		end
		panelBottom = bottom
		scale.Scale = math.clamp(math.min((screenSize.Y - bottom - TOP_MARGIN) / PANEL_H, (screenSize.X - 80) / (PANEL_W + 50)), 0.3, 1)
		frame.Position = UDim2.new(1, if isOpen then -12 else PANEL_W + 60, 1, -panelBottom)
	end
	fitPanel = fit
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	task.defer(fit)

	-- ">" collapse tab on the left edge
	local collapse = chunkyButton(frame, ">", RED)
	collapse.Name = "Collapse"
	collapse.AnchorPoint = Vector2.new(1, 0.5)
	collapse.Position = UDim2.new(0, -8, 0.5, 0)
	collapse.Size = UDim2.fromOffset(42, 46)
	collapse.Font = Enum.Font.GothamBlack
	collapse.Activated:Connect(CageManagerController.close)

	-- Header: count + buy slot
	local header = Instance.new("Frame")
	header.Size = UDim2.new(1, 0, 0, 60)
	header.BackgroundColor3 = WOOD
	header.BorderSizePixel = 0
	header.Parent = frame
	UIKit.corner(header, 12)
	gradient(header, Color3.fromRGB(190, 170, 150))

	local count = Instance.new("TextLabel")
	count.BackgroundTransparency = 1
	count.Position = UDim2.fromOffset(14, 12)
	count.Size = UDim2.new(0.45, -14, 0, 36)
	count.Font = Enum.Font.FredokaOne
	count.TextScaled = true
	count.TextXAlignment = Enum.TextXAlignment.Left
	count.TextColor3 = Color3.new(1, 1, 1)
	count.Text = "0/10 Active"
	count.Parent = header
	textStroke(count, 2.5)
	countLabel = count

	local buy = chunkyButton(header, "⬆ UPGRADE", RED)
	buy.AnchorPoint = Vector2.new(1, 0.5)
	buy.Position = UDim2.new(1, -10, 0.5, 0)
	buy.Size = UDim2.new(0.55, -14, 0, 42)
	buy.Activated:Connect(function()
		if state and state.CanUpgrade then
			call("UpgradeCage")
		end
	end)
	buyButton = buy

	-- Equip best: at the bottom of the panel, a chunky green button on a darker lip
	-- (its 3D edge) with a star, the name and a badge with the backpack count.
	local lip = Instance.new("Frame")
	lip.Name = "EquipBestLip"
	lip.Position = UDim2.new(0, 10, 1, -10 - EQUIP_H)
	lip.Size = UDim2.new(1, -20, 0, EQUIP_H)
	lip.BackgroundColor3 = GREEN_DARK
	lip.BorderSizePixel = 0
	lip.Parent = frame
	UIKit.corner(lip, 12)
	UIKit.stroke(lip, OUTLINE, 3)

	local equip = Instance.new("TextButton")
	equip.Name = "EquipBest"
	equip.AutoButtonColor = true
	equip.Text = ""
	equip.BackgroundColor3 = GREEN
	equip.BorderSizePixel = 0
	equip.Position = UDim2.new(0, 10, 1, -10 - EQUIP_H - EQUIP_LIP)
	equip.Size = UDim2.new(1, -20, 0, EQUIP_H)
	equip.ZIndex = 2
	equip.Parent = frame
	UIKit.corner(equip, 12)
	UIKit.stroke(equip, OUTLINE, 3)
	UIKit.gradient(equip, 0.3)

	-- soft shine on the top half
	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.Position = UDim2.fromOffset(6, 4)
	shine.Size = UDim2.new(1, -12, 0.42, 0)
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BackgroundTransparency = 0.82
	shine.BorderSizePixel = 0
	shine.ZIndex = 2
	shine.Parent = equip
	UIKit.corner(shine, 8)

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.ZIndex = 3
	content.Parent = equip
	local contentPad = Instance.new("UIPadding")
	contentPad.PaddingLeft = UDim.new(0, 12)
	contentPad.PaddingRight = UDim.new(0, 10)
	contentPad.PaddingTop = UDim.new(0, 7)
	contentPad.PaddingBottom = UDim.new(0, 7)
	contentPad.Parent = content
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.Padding = UDim.new(0, 8)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = content

	local star = Instance.new("TextLabel")
	star.Name = "Star"
	star.LayoutOrder = 1
	star.BackgroundTransparency = 1
	star.Size = UDim2.new(0, 30, 1, 0)
	star.Font = Enum.Font.GothamBold
	star.TextScaled = true
	star.Text = "⭐"
	star.ZIndex = 3
	star.Parent = content

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.LayoutOrder = 2
	title.BackgroundTransparency = 1
	title.AutomaticSize = Enum.AutomaticSize.X
	title.Size = UDim2.new(0, 0, 1, 0)
	title.Font = UIKit.Theme.Font
	title.TextSize = 28
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = "Equip Best"
	title.ZIndex = 3
	title.Parent = content
	UIKit.textStroke(title, 2.5)

	local badge = Instance.new("TextLabel")
	badge.Name = "Badge"
	badge.LayoutOrder = 3
	badge.AutomaticSize = Enum.AutomaticSize.X
	badge.Size = UDim2.new(0, 0, 0, 24)
	badge.BackgroundColor3 = Color3.fromRGB(255, 205, 50)
	badge.BorderSizePixel = 0
	badge.Font = UIKit.Theme.Font
	badge.TextSize = 15
	badge.TextColor3 = Color3.new(1, 1, 1)
	badge.Text = ""
	badge.Visible = false
	badge.ZIndex = 3
	badge.Parent = content
	UIKit.corner(badge, 12)
	UIKit.stroke(badge, OUTLINE, 2)
	UIKit.textStroke(badge, 1.5)
	local badgePad = Instance.new("UIPadding")
	badgePad.PaddingLeft = UDim.new(0, 8)
	badgePad.PaddingRight = UDim.new(0, 8)
	badgePad.Parent = badge
	equipBadge = badge

	UIKit.pressFeedback(equip, lip)
	equip.Activated:Connect(function()
		call("EquipBestDinosaurs")
	end)

	-- Rows (between the header and the bottom area: status line + Equip Best)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "List"
	scroll.Position = UDim2.fromOffset(8, 68)
	scroll.Size = UDim2.new(1, -16, 1, -(68 + BOTTOM_AREA))
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
	scroll.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = scroll
	local listPad = Instance.new("UIPadding")
	listPad.PaddingTop = UDim.new(0, 4)
	listPad.PaddingBottom = UDim.new(0, 4)
	listPad.Parent = scroll
	list = scroll

	local status = UIKit.label(frame, "", 14, UIKit.Colors.Money, Enum.Font.GothamBold)
	status.Position = UDim2.new(0, 10, 1, -(BOTTOM_AREA - 2))
	status.Size = UDim2.new(1, -20, 0, 22)
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.TextTransparency = 1
	statusLabel = status
end

function CageManagerController.init()
	build()
	remotes = ReplicatedStorage:WaitForChild("RemoteFunctions", 10) :: Folder?

	-- Redraw while open whenever the cage, inventory or balance changes.
	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	if events then
		for _, name in { "CageUpdated", "InventoryUpdated", "MoneyUpdated", "PlotUpdated" } do
			local remote = events:FindFirstChild(name) :: RemoteEvent?
			if remote then
				remote.OnClientEvent:Connect(refreshSoon)
			end
		end
	end

	print("[CageManagerController] Initialized.")
end

return CageManagerController
