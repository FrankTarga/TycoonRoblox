--!strict
--[[
	UIKit
	Small helpers so every window (Tool Shop, Inventory) shares one look:
	colors, rounded panels, labels, buttons, and a scale that keeps windows
	inside small (mobile) screens.
]]

local UIKit = {}

UIKit.Colors = {
	Panel = Color3.fromRGB(25, 28, 35),
	Card = Color3.fromRGB(38, 43, 54),
	CardHighlight = Color3.fromRGB(46, 70, 58),
	Stroke = Color3.fromRGB(58, 68, 90),
	Text = Color3.fromRGB(240, 240, 240),
	SubText = Color3.fromRGB(160, 175, 195),
	Money = Color3.fromRGB(85, 230, 110),
	Buy = Color3.fromRGB(46, 160, 80),
	Equip = Color3.fromRGB(50, 115, 210),
	Disabled = Color3.fromRGB(62, 66, 78),
	Danger = Color3.fromRGB(230, 90, 90),
	Gold = Color3.fromRGB(255, 210, 90),
}

function UIKit.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = parent
end

function UIKit.stroke(parent: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or UIKit.Colors.Stroke
	s.Thickness = thickness or 1.5
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

function UIKit.label(parent: Instance, text: string, size: number, color: Color3?, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color or UIKit.Colors.Text
	l.Font = font or Enum.Font.Gotham
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = parent
	return l
end

function UIKit.button(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Text = text
	b.TextSize = 13
	b.TextColor3 = UIKit.Colors.Text
	b.Font = Enum.Font.GothamBold
	b.Parent = parent
	UIKit.corner(b, 6)
	return b
end

--- Sets a button's look for an enabled or disabled action.
function UIKit.setButton(b: TextButton, text: string, color: Color3, enabled: boolean)
	b.Text = text
	b.BackgroundColor3 = color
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

--- Builds a centered window with a title, a right-aligned header text and a close button.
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
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	frame.Parent = gui
	UIKit.corner(frame, 12)
	UIKit.stroke(frame)

	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local camera = workspace.CurrentCamera
		if not camera then return end
		local viewport = camera.ViewportSize
		scale.Scale = math.min(1, (viewport.X - 24) / width, (viewport.Y - 24) / height)
	end
	fit()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	local titleLabel = UIKit.label(frame, title, 22, UIKit.Colors.Gold, Enum.Font.FredokaOne)
	titleLabel.Name = "Title"
	titleLabel.Position = UDim2.fromOffset(18, 10)
	titleLabel.Size = UDim2.new(0.5, 0, 0, 32)

	local headerRight = UIKit.label(frame, "", 18, UIKit.Colors.Money, Enum.Font.GothamBold)
	headerRight.Name = "HeaderRight"
	headerRight.TextXAlignment = Enum.TextXAlignment.Right
	headerRight.Position = UDim2.new(0.5, 0, 0, 10)
	headerRight.Size = UDim2.new(0.5, -62, 0, 32)

	local close = UIKit.button(frame, "X", UIKit.Colors.Danger)
	close.Name = "Close"
	close.Position = UDim2.new(1, -46, 0, 10)
	close.Size = UDim2.fromOffset(32, 32)
	close.TextSize = 16

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(14, 52)
	body.Size = UDim2.new(1, -28, 1, -64)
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

return UIKit
