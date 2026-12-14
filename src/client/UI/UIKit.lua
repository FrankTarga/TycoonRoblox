--!strict
--[[
	UIKit
	The game's one look: chunky simulator style — saturated fills, thick dark
	outlines, a light-to-dark gradient on buttons, and bold rounded text with a
	black outline. Every window, button and side button is made here, so the
	style can be changed in one place.

	  UIKit.Colors / UIKit.Theme   palette and fonts
	  UIKit.corner / stroke / textStroke / gradient
	  UIKit.label / button / setButton / window
	  UIKit.pressFeedback(btn, lip?)  hover grow + press sink
	  UIKit.sideButton(...)       the square buttons on the screen edges (sideMenu groups some):
	                               "Left"  = wide (icon + name), left column
	                               "Right" = square (icon + small name), right column
]]

local Players = game:GetService("Players")

local UIKit = {}

UIKit.Colors = {
	Panel = Color3.fromRGB(30, 40, 72),        -- window body (deep navy)
	Card = Color3.fromRGB(46, 60, 104),        -- cards inside windows
	CardHighlight = Color3.fromRGB(40, 110, 70),
	Stroke = Color3.fromRGB(16, 18, 30),       -- the dark outline everything uses
	Text = Color3.fromRGB(255, 255, 255),
	SubText = Color3.fromRGB(190, 205, 235),
	Money = Color3.fromRGB(110, 235, 80),
	Buy = Color3.fromRGB(60, 200, 70),
	Equip = Color3.fromRGB(40, 170, 245),
	Disabled = Color3.fromRGB(88, 96, 120),
	Danger = Color3.fromRGB(235, 60, 60),
	Gold = Color3.fromRGB(255, 215, 60),
	Header = Color3.fromRGB(45, 140, 245),     -- window title bar
}

UIKit.Theme = {
	Outline = UIKit.Colors.Stroke,
	Font = Enum.Font.FredokaOne,               -- titles, buttons, big text
	BodyFont = Enum.Font.GothamBold,           -- small text
	MoneyFont = Enum.Font.LuckiestGuy,         -- the money counter
}

function UIKit.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
end

--- Outline around a frame or button.
function UIKit.stroke(parent: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or UIKit.Colors.Stroke
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = parent
end

--- Black outline around a label's text (the chunky text look).
function UIKit.textStroke(label: TextLabel, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = UIKit.Theme.Outline
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = label
end

--- Top-lit gradient: the fill colour at the top, darker at the bottom.
function UIKit.gradient(parent: Instance, darken: number?)
	local d = 1 - (darken or 0.28)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(1, Color3.new(d, d, d)),
	})
	g.Rotation = 90
	g.Parent = parent
end

function UIKit.label(parent: Instance, text: string, size: number, color: Color3?, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color or UIKit.Colors.Text
	l.Font = font or UIKit.Theme.BodyFont
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = parent
	-- big text gets the black outline
	if size >= 16 then
		UIKit.textStroke(l, if size >= 24 then 2.5 else 1.5)
	end
	return l
end

function UIKit.button(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Text = text
	b.TextSize = 16
	b.TextColor3 = UIKit.Colors.Text
	b.Font = UIKit.Theme.Font
	b.TextStrokeColor3 = UIKit.Theme.Outline
	b.TextStrokeTransparency = 0.2
	b.Parent = parent
	UIKit.corner(b, 8)
	UIKit.stroke(b, UIKit.Theme.Outline, 2.5)
	UIKit.gradient(b)
	return b
end

--- Hover and press feedback: the button grows a little under the mouse and sinks
--- while held (a UIScale, so it never changes the layout). `lip`: an optional frame
--- drawn under the button as its 3D edge; the button slides down onto it when pressed.
function UIKit.pressFeedback(b: GuiButton, lip: GuiObject?)
	local TweenService = game:GetService("TweenService")
	local scale = Instance.new("UIScale")
	scale.Parent = b
	local rest = b.Position
	local depth = if lip then lip.Position.Y.Offset - rest.Y.Offset else 0
	local quick = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local hovering, holding = false, false
	local function update()
		local active = b.Active
		local target = if holding and active then 0.97 elseif hovering and active then 1.04 else 1
		TweenService:Create(scale, quick, { Scale = target }):Play()
		if lip then
			local down = if holding and active then depth * 0.7 else 0
			TweenService:Create(b, quick, { Position = rest + UDim2.fromOffset(0, down) }):Play()
		end
	end
	b.MouseEnter:Connect(function() hovering = true; update() end)
	b.MouseLeave:Connect(function() hovering = false; holding = false; update() end)
	b.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			holding = true
			update()
		end
	end)
	b.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			holding = false
			if input.UserInputType == Enum.UserInputType.Touch then hovering = false end
			update()
		end
	end)
end

--- Sets a button's look for an enabled or disabled action.
function UIKit.setButton(b: TextButton, text: string, color: Color3, enabled: boolean)
	b.Text = text
	b.BackgroundColor3 = if enabled then color else UIKit.Colors.Disabled
	b.Active = enabled
	b.AutoButtonColor = enabled
	b.TextColor3 = if enabled then UIKit.Colors.Text else UIKit.Colors.SubText
end

export type Window = {
	Gui: ScreenGui,
	Frame: Frame,
	Title: TextLabel,
	HeaderRight: TextLabel,
	Body: Frame,
	Close: TextButton,
}

--- Builds a centered window: navy body with a thick outline, a blue title bar with
--- the title and a right-aligned header text, and a red close button.
-- The window scales down to fit the screen (phones).
function UIKit.window(parentGui: Instance, name: string, title: string, width: number, height: number): Window
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	gui.DisplayOrder = 5
	gui.Parent = parentGui

	local frame = Instance.new("Frame")
	frame.Name = "Window"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(width, height)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BorderSizePixel = 0
	frame.Parent = gui
	UIKit.corner(frame, 14)
	UIKit.stroke(frame, UIKit.Theme.Outline, 4)

	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local camera = workspace.CurrentCamera
		if not camera then return end
		-- the gui's own area (below Roblox's top bar), not the whole viewport
		local area = gui.AbsoluteSize
		if area.X <= 1 or area.Y <= 1 then area = camera.ViewportSize end
		scale.Scale = math.min(1, (area.X - 24) / width, (area.Y - 8) / height)
	end
	fit()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

	-- title bar
	local bar = Instance.new("Frame")
	bar.Name = "TitleBar"
	bar.Size = UDim2.new(1, 0, 0, 50)
	bar.BackgroundColor3 = UIKit.Colors.Header
	bar.BorderSizePixel = 0
	bar.Parent = frame
	UIKit.corner(bar, 14)
	UIKit.gradient(bar, 0.35)
	-- square off the bar's bottom corners
	local fill = Instance.new("Frame")
	fill.Name = "BarBottom"
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.new(1, 0, 0, 14)
	fill.BackgroundColor3 = UIKit.Colors.Header
	fill.BorderSizePixel = 0
	fill.Parent = bar
	local fillShade = Instance.new("UIGradient")
	fillShade.Color = ColorSequence.new(Color3.new(0.65, 0.65, 0.65))
	fillShade.Parent = fill
	local line = Instance.new("Frame")
	line.Name = "BarLine"
	line.AnchorPoint = Vector2.new(0, 1)
	line.Position = UDim2.new(0, 0, 1, 2)
	line.Size = UDim2.new(1, 0, 0, 4)
	line.BackgroundColor3 = UIKit.Theme.Outline
	line.BorderSizePixel = 0
	line.Parent = bar

	local titleLabel = UIKit.label(frame, title, 26, UIKit.Colors.Text, UIKit.Theme.Font)
	titleLabel.Name = "Title"
	titleLabel.Position = UDim2.fromOffset(18, 7)
	titleLabel.Size = UDim2.new(0.55, 0, 0, 36)
	titleLabel.ZIndex = 2

	local headerRight = UIKit.label(frame, "", 22, UIKit.Colors.Money, UIKit.Theme.Font)
	headerRight.Name = "HeaderRight"
	headerRight.TextXAlignment = Enum.TextXAlignment.Right
	headerRight.Position = UDim2.new(0.5, 0, 0, 7)
	headerRight.Size = UDim2.new(0.5, -64, 0, 36)
	headerRight.ZIndex = 2

	local close = UIKit.button(frame, "X", UIKit.Colors.Danger)
	close.Name = "Close"
	close.Position = UDim2.new(1, -48, 0, 7)
	close.Size = UDim2.fromOffset(38, 36)
	close.TextSize = 22
	close.ZIndex = 2

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(14, 62)
	body.Size = UDim2.new(1, -28, 1, -74)
	body.Parent = frame

	return {
		Gui = gui,
		Frame = frame,
		Title = titleLabel,
		HeaderRight = headerRight,
		Body = body,
		Close = close,
	}
end

-------------------------------------------------------------------------
-- SIDE BUTTONS (screen edges)
-------------------------------------------------------------------------

local SIDE_SIZE = 66 -- side buttons are squares of this size

local COMPACT_HEIGHT = 500 -- shorter screens (phones held sideways) get their own layout

function UIKit.isCompact(): boolean
	local camera = workspace.CurrentCamera
	local y = if camera then camera.ViewportSize.Y else 0
	return y > 1 and y < COMPACT_HEIGHT
end

--- Calls apply(compact) now and whenever the screen size changes.
function UIKit.watchCompact(apply: (boolean) -> ())
	local connection: RBXScriptConnection? = nil
	-- the camera (and its size) may only be ready a moment after the game starts
	local function watch()
		if connection then connection:Disconnect() end
		local camera = workspace.CurrentCamera
		if camera then
			connection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				apply(UIKit.isCompact())
			end)
		end
		apply(UIKit.isCompact())
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	watch()
end
local sideColumns: { [string]: Frame } = {}
local flyouts: { [string]: Frame } = {} -- menu name → its row of buttons

local function column(side: string): Frame
	local existing = sideColumns[side]
	if existing and existing.Parent then
		return existing
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:FindFirstChild("SideButtons") :: ScreenGui?
	if not gui then
		local g = Instance.new("ScreenGui")
		g.Name = "SideButtons"
		g.ResetOnSpawn = false
		g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		g.DisplayOrder = 3
		g.Parent = playerGui
		gui = g
	end
	local f = Instance.new("Frame")
	f.Name = side .. "Column"
	f.BackgroundTransparency = 1
	f.AutomaticSize = Enum.AutomaticSize.Y
	if side == "Left" then
		f.AnchorPoint = Vector2.new(0, 0.5)
		f.Position = UDim2.new(0, 16, 0.5, -30)
		f.Size = UDim2.fromOffset(SIDE_SIZE, 0)
	else
		f.AnchorPoint = Vector2.new(1, 0.5)
		f.Position = UDim2.new(1, -14, 0.5, 0)
		f.Size = UDim2.fromOffset(SIDE_SIZE, 0)
	end
	f.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = if side == "Left" then Enum.HorizontalAlignment.Left else Enum.HorizontalAlignment.Right
	layout.Parent = f

	-- Tall screens: one column, centred, shrunk if needed so it stays above the bottom
	-- HUD. Phones: two buttons per column (bigger to tap), at the top: the right side
	-- at the very top, the left side under the stats block.
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = f
	local screen = gui :: ScreenGui
	local BOTTOM_RESERVED, TOP_MARGIN = 150, 10
	local COMPACT_SCALE = 0.7
	local function fit()
		if UIKit.isCompact() then
			local shown = 0
			for _, child in f:GetChildren() do
				if child:IsA("GuiObject") and child.Visible then shown += 1 end
			end
			local columns = math.max(1, math.ceil(shown / 2))
			layout.Wraps = true
			f.AutomaticSize = Enum.AutomaticSize.None
			f.Size = UDim2.fromOffset(columns * SIDE_SIZE + (columns - 1) * 10, SIDE_SIZE * 2 + 10)
			uiScale.Scale = COMPACT_SCALE
			f.AnchorPoint = Vector2.new(f.AnchorPoint.X, 0)
			f.Position = UDim2.new(f.Position.X.Scale, f.Position.X.Offset, 0, if side == "Left" then 108 else 2)
			return
		end
		layout.Wraps = false
		f.Size = UDim2.fromOffset(SIDE_SIZE, 0)
		f.AutomaticSize = Enum.AutomaticSize.Y
		f.AnchorPoint = Vector2.new(f.AnchorPoint.X, 0.5)
		-- the left column also clears the taller stats block (tools, level, boosts, money)
		local avail = screen.AbsoluteSize.Y - (if side == "Left" then 225 else BOTTOM_RESERVED) - TOP_MARGIN
		local content = layout.AbsoluteContentSize.Y / math.max(uiScale.Scale, 0.01)
		if avail <= 0 or content <= 0 then return end
		uiScale.Scale = math.clamp(avail / content, 0.5, 1)
		f.Position = UDim2.new(f.Position.X.Scale, f.Position.X.Offset, 0, TOP_MARGIN + avail / 2)
	end
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	f.ChildAdded:Connect(function(child)
		if child:IsA("GuiObject") then
			child:GetPropertyChangedSignal("Visible"):Connect(fit)
			task.defer(fit)
		end
	end)
	UIKit.watchCompact(function()
		task.defer(fit)
	end)
	sideColumns[side] = f
	return f
end

local function squareButton(parent: Instance, name: string, icon: string, caption: string, color: Color3, order: number): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AutoButtonColor = true
	b.Text = ""
	b.LayoutOrder = order
	b.Size = UDim2.fromOffset(SIDE_SIZE, SIDE_SIZE)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Parent = parent
	UIKit.corner(b, 10)
	UIKit.stroke(b, UIKit.Theme.Outline, 3)
	UIKit.gradient(b, 0.3)

	local iconLabel = Instance.new("TextLabel")
	iconLabel.Name = "Icon"
	iconLabel.BackgroundTransparency = 1
	iconLabel.Font = Enum.Font.GothamBold
	iconLabel.TextScaled = true
	iconLabel.Text = icon
	iconLabel.Position = UDim2.fromScale(0.1, 0.05)
	iconLabel.Size = UDim2.fromScale(0.8, 0.56)
	iconLabel.Parent = b

	local text = Instance.new("TextLabel")
	text.Name = "Caption"
	text.BackgroundTransparency = 1
	text.Font = UIKit.Theme.Font
	text.TextScaled = true
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Text = caption
	text.Position = UDim2.fromScale(0.04, 0.62)
	text.Size = UDim2.fromScale(0.92, 0.32)
	text.Parent = b
	UIKit.textStroke(text, 2)
	return b
end

--- A square side button (icon over a small name). side "Left" or "Right"; `order`
--- sorts the column. Badges can be parented to it (top-right corner = (1, 0)).
function UIKit.sideButton(name: string, icon: string, caption: string, color: Color3, side: string, order: number): TextButton
	return squareButton(column(side), name, icon, caption, color, order)
end

--- A side button that opens a row of buttons beside it (Social, More), to keep the
--- screen edges short. Returns the row; calling it again with the same name returns
--- the same one. Add entries with UIKit.menuButton.
function UIKit.sideMenu(name: string, icon: string, caption: string, color: Color3, side: string, order: number): Frame
	local existing = flyouts[name]
	if existing and existing.Parent then
		return existing
	end
	local opener = squareButton(column(side), name, icon, caption, color, order)
	local row = Instance.new("Frame")
	row.Name = "Menu"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(if side == "Left" then 0 else 1, 0.5)
	row.Position = if side == "Left" then UDim2.new(1, 10, 0.5, 0) else UDim2.new(0, -10, 0.5, 0)
	row.Size = UDim2.fromOffset(0, SIDE_SIZE)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Visible = false
	row.ZIndex = 10
	row.Parent = opener
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	flyouts[name] = row
	opener.Activated:Connect(function()
		local open = not row.Visible
		for _, other in flyouts do
			other.Visible = false
		end
		row.Visible = open
		opener.ZIndex = if open then 5 else 1 -- above the buttons the row covers
	end)
	return row
end

--- A button inside a side menu; clicking it closes the menu.
function UIKit.menuButton(menu: Frame, name: string, icon: string, caption: string, color: Color3, order: number): TextButton
	local b = squareButton(menu, name, icon, caption, color, order)
	b.Activated:Connect(function()
		menu.Visible = false
	end)
	return b
end
return UIKit
