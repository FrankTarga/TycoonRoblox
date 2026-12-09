--!strict
--[[
	CageManagerController
	Side panel to manage the player's cage without walking to it (quality of life;
	placing with E at the cage and the collect pad still work as before).

	  - Paw button on the right edge of the screen. It slides the panel in from the
	    right; the red ">" tab on the panel's left edge slides it back out.
	  - Header: "X/Y Ativos" (dinosaurs caged / cage capacity) and "+1 JAULA [$price]",
	    which buys one more slot (ProgressionService.buyCage via BuyCageSlot).
	  - "Equipar Melhores": the server fills the cage with the best earners among
	    the caged and inventory dinosaurs (CageService.equipBestDinosaurs).
	  - One row per caged dinosaur: model on a rarity-coloured tile, name, money per
	    second, and a red "Vender" button (press twice: the first press asks to confirm).
	    Empty slots show as "Jaula Vazia" at the end.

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
local OUTLINE = Color3.fromRGB(12, 18, 32)
local ORANGE = Color3.fromRGB(255, 140, 40)
local RED = Color3.fromRGB(225, 40, 45)
local GREEN = Color3.fromRGB(60, 190, 80)
local WOOD = Color3.fromRGB(205, 160, 110)
local SLIDE = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local remotes: Folder? = nil
local screen: ScreenGui? = nil
local panel: Frame? = nil
local pawButton: TextButton? = nil
local countLabel: TextLabel? = nil
local buyButton: TextButton? = nil
local equipButton: TextButton? = nil
local list: ScrollingFrame? = nil
local statusLabel: TextLabel? = nil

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
	name.Position = UDim2.fromOffset(ROW_H, 10)
	name.Size = UDim2.new(1, -(ROW_H + 112), 0, 26)
	name.Font = Enum.Font.FredokaOne
	name.TextScaled = true
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextColor3 = Color3.new(1, 1, 1)
	name.Text = entry.Name
	name.Parent = row
	textStroke(name, 1.5)

	local income = Instance.new("TextLabel")
	income.BackgroundTransparency = 1
	income.Position = UDim2.fromOffset(ROW_H, 38)
	income.Size = UDim2.new(1, -(ROW_H + 112), 0, 20)
	income.Font = Enum.Font.GothamBold
	income.TextScaled = true
	income.TextXAlignment = Enum.TextXAlignment.Left
	income.TextColor3 = Color3.fromRGB(200, 205, 215)
	-- "(+$25/s) Colossal ×5 · Prismático ×7.5 = ×37.5"
	local size = VariantConfig.getSize(entry.SizeTier)
	local skin = VariantConfig.getSkin(entry.SkinTier)
	local function mult(n: number): string
		return "×" .. (string.gsub(string.format("%.2f", n), "%.?0+$", ""))
	end
	income.RichText = true
	income.Text = string.format('(%s)  <font color="#%s">%s %s</font> · <font color="#%s">%s %s</font> = <b>%s</b>',
		perSecond(entry.IncomePerSecond),
		size.Color:ToHex(), size.DisplayName, mult(size.IncomeMultiplier),
		skin.Color:ToHex(), skin.DisplayName, mult(skin.IncomeMultiplier),
		mult(size.IncomeMultiplier * skin.IncomeMultiplier))
	income.Parent = row

	local sell = chunkyButton(row, string.format("Vender $%s", short(entry.SellPrice)), RED)
	sell.AnchorPoint = Vector2.new(1, 0.5)
	sell.Position = UDim2.new(1, -8, 0.5, 0)
	sell.Size = UDim2.fromOffset(100, 46)

	-- Two presses: the first only arms the button for a moment.
	local armedAt = 0
	sell.Activated:Connect(function()
		if os.clock() - armedAt < 2.5 then
			armedAt = 0
			call("SellCagedDinosaur", entry.CageID)
			return
		end
		armedAt = os.clock()
		sell.Text = "Confirmar?"
		sell.BackgroundColor3 = Color3.fromRGB(240, 170, 30)
		local stamp = armedAt
		task.delay(2.5, function()
			if armedAt == stamp and sell.Parent then
				sell.Text = string.format("Vender $%s", short(entry.SellPrice))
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
	local text = UIKit.label(row, "Jaula Vazia", 16, UIKit.Colors.SubText, Enum.Font.GothamBold)
	text.Size = UDim2.fromScale(1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Center
end

local function render()
	if not state or not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	for i, entry in state.Cages do
		buildRow(entry, i)
	end
	for i = state.Count + 1, state.Capacity do
		buildEmptyRow(1000 + i)
	end

	if countLabel then
		countLabel.Text = string.format("%d/%d Ativos", state.Count, state.Capacity)
	end
	if buyButton then
		if state.CanBuySlot then
			buyButton.Text = string.format("+1 JAULA [$%s]", short(state.SlotCost))
			buyButton.BackgroundColor3 = if state.Money >= state.SlotCost then RED else Color3.fromRGB(120, 60, 60)
		else
			buyButton.Text = "JAULA MÁXIMA"
			buyButton.BackgroundColor3 = UIKit.Colors.Disabled
		end
	end
	if equipButton then
		equipButton.Text = if state.InventoryDinosaurs > 0
			then string.format("⭐ Equipar Melhores (%d na mochila)", state.InventoryDinosaurs)
			else "⭐ Equipar Melhores"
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

function CageManagerController.open()
	if not panel then return end
	isOpen = true
	panel.Visible = true
	TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, -12, 0.5, 0) }):Play()
	if pawButton then pawButton.Visible = false end
	call("GetCageManager")
end

function CageManagerController.close()
	if not panel then return end
	isOpen = false
	local tween = TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, PANEL_W + 60, 0.5, 0) })
	tween:Play()
	tween.Completed:Once(function()
		if not isOpen and panel then panel.Visible = false end
	end)
	if pawButton then pawButton.Visible = true end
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

	-- Paw button (right edge)
	local paw = Instance.new("TextButton")
	paw.Name = "CageManagerButton"
	paw.AnchorPoint = Vector2.new(1, 0.5)
	paw.Position = UDim2.new(1, -12, 0.5, 0)
	paw.Size = UDim2.fromOffset(68, 68)
	paw.BackgroundColor3 = ORANGE
	paw.BorderSizePixel = 0
	paw.AutoButtonColor = true
	paw.Font = Enum.Font.GothamBold
	paw.TextScaled = true
	paw.Text = "🐾"
	paw.Parent = gui
	UIKit.corner(paw, 10)
	UIKit.stroke(paw, OUTLINE, 3)
	gradient(paw, Color3.fromRGB(200, 120, 60))
	local pawPad = Instance.new("UIPadding")
	pawPad.PaddingTop = UDim.new(0, 10)
	pawPad.PaddingBottom = UDim.new(0, 10)
	pawPad.PaddingLeft = UDim.new(0, 10)
	pawPad.PaddingRight = UDim.new(0, 10)
	pawPad.Parent = paw
	paw.Activated:Connect(CageManagerController.toggle)
	pawButton = paw

	-- Panel (starts off-screen to the right)
	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(1, 0.5)
	frame.Position = UDim2.new(1, PANEL_W + 60, 0.5, 0)
	frame.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
	frame.BackgroundColor3 = Color3.fromRGB(34, 37, 46)
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	UIKit.corner(frame, 12)
	UIKit.stroke(frame, OUTLINE, 3)
	panel = frame

	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local camera = workspace.CurrentCamera
		if not camera then return end
		local v = camera.ViewportSize
		scale.Scale = math.min(1, (v.Y - 24) / PANEL_H, (v.X - 80) / (PANEL_W + 50))
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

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
	count.Text = "0/10 Ativos"
	count.Parent = header
	textStroke(count, 2.5)
	countLabel = count

	local buy = chunkyButton(header, "+1 JAULA", RED)
	buy.AnchorPoint = Vector2.new(1, 0.5)
	buy.Position = UDim2.new(1, -10, 0.5, 0)
	buy.Size = UDim2.new(0.55, -14, 0, 42)
	buy.Activated:Connect(function()
		if state and state.CanBuySlot then
			call("BuyCageSlot")
		end
	end)
	buyButton = buy

	-- Equip best
	local equip = chunkyButton(frame, "⭐ Equipar Melhores", GREEN)
	equip.Position = UDim2.fromOffset(10, 70)
	equip.Size = UDim2.new(1, -20, 0, 42)
	equip.Activated:Connect(function()
		call("EquipBestDinosaurs")
	end)
	equipButton = equip

	-- Rows
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "List"
	scroll.Position = UDim2.fromOffset(8, 120)
	scroll.Size = UDim2.new(1, -16, 1, -150)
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
	status.Position = UDim2.new(0, 10, 1, -28)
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
