--!strict
--[[
	EggController
	The "Growing Eggs" window: the eggs hatching in the player's cage (EggService), in the
	same side-panel style as the Cage Manager (bottom right, ">" tab to close it).
	  - Header: "Eggs n/6" and GROW ALL (opens every egg that is ready; grey when none is).
	  - One row per egg: the egg itself (its size model and skin, EggVisuals, in a
	    ViewportFrame), its name, and a progress bar with the time left, or OPEN when ready.
	  - Opened from the 🥚 Eggs side button; opening it closes the Cage Manager and back.
	Also keeps the countdown over every egg in the cages up to date (models tagged
	"CageEgg", attribute EndsAt = os.time when it hatches; CageService.syncEggVisuals).
	Everything is checked again on the server (RemoteFunctions GetEggs / OpenEgg / OpenAllEggs).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local EggVisuals = require(ReplicatedStorage.Modules.EggVisuals)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))

local EggController = {}

local player = Players.LocalPlayer

local PANEL_W, PANEL_H = 370, 430
local ROW_H = 74
local TOP_MARGIN = 12
local DEFAULT_BOTTOM = 16 + 44 + 12 -- the event pill (EventController) plus a gap
local OUTLINE = Color3.fromRGB(12, 18, 32)
local WOOD = Color3.fromRGB(205, 160, 110)
local YELLOW = Color3.fromRGB(255, 200, 40)
local GREEN = Color3.fromRGB(70, 210, 70)
local CREAM = Color3.fromRGB(250, 240, 215)
local SLIDE = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local HUDController = nil

local panel: Frame? = nil
local list: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local growAll: TextButton? = nil
local emptyLabel: TextLabel? = nil
local eggButton: TextButton? = nil
local isOpen = false
local panelBottom = DEFAULT_BOTTOM
local fitPanel: (() -> ())? = nil
local busy = false

local state: any = nil
local bars: { { Fill: Frame, Text: TextLabel, StartTime: number, EndsAt: number, Total: number } } = {}

--- The server's clock, with fractions: the bars move every frame, not once a second.
local function now(): number
	return Workspace:GetServerTimeNow()
end

local function timeText(seconds: number): string
	seconds = math.max(0, math.ceil(seconds))
	if seconds >= 3600 then
		return string.format("%dh %02dm", seconds // 3600, (seconds % 3600) // 60)
	elseif seconds >= 60 then
		return string.format("%dm %02ds", seconds // 60, seconds % 60)
	end
	return seconds .. "s"
end

local function updateBar(bar: typeof(bars[1]), t: number)
	-- the bar follows the hatch progress, so it runs faster at night
	bar.Fill.Size = UDim2.fromScale(math.clamp(HatchConfig.getProgress(bar.StartTime, t) / bar.Total, 0, 1), 1)
	bar.Text.Text = timeText(bar.EndsAt - t)
end

local function stroke(parent: Instance, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = OUTLINE
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = parent
end

local function chunkyButton(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Text = text
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.Parent = parent
	UIKit.corner(b, 10)
	UIKit.stroke(b, OUTLINE, 3)
	UIKit.gradient(b, 0.3)
	stroke(b, 2)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = b
	return b
end

-------------------------------------------------------------------------
-- SERVER CALLS
-------------------------------------------------------------------------

local render: () -> ()

local function apply(result: any)
	if typeof(result) ~= "table" then return end
	if typeof(result.State) == "table" then
		state = result.State
		render()
	end
	if result.Message and result.Message ~= "" and HUDController then
		HUDController.notify(tostring(result.Message), if result.Success then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

local function call(name: string, arg: any?)
	if busy and name ~= "GetEggs" then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local fn = folder and folder:FindFirstChild(name) :: RemoteFunction?
	if not fn then return end
	if name ~= "GetEggs" then busy = true end
	task.spawn(function()
		local ok, result = pcall(function()
			return fn:InvokeServer(arg)
		end)
		if name ~= "GetEggs" then busy = false end
		if ok and typeof(result) == "table" then
			if name == "GetEggs" then result.Message = nil end
			apply(result)
		end
	end)
end

-------------------------------------------------------------------------
-- ROWS
-------------------------------------------------------------------------

--- The egg in a ViewportFrame (its own camera looking at it).
local function eggPicture(parent: Instance, egg: any)
	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(8, 7)
	holder.Size = UDim2.fromOffset(ROW_H - 14, ROW_H - 14)
	holder.BackgroundColor3 = Color3.fromRGB(70, 74, 88)
	holder.BorderSizePixel = 0
	holder.Parent = parent
	UIKit.corner(holder, 8)
	local glow = Instance.new("UIGradient")
	glow.Color = ColorSequence.new(Color3.fromRGB(120, 125, 140), Color3.fromRGB(55, 58, 70))
	glow.Rotation = 90
	glow.Parent = holder

	local view = Instance.new("ViewportFrame")
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(200, 200, 200)
	view.LightColor = Color3.new(1, 1, 1)
	view.LightDirection = Vector3.new(-1, -1, -1)
	view.Parent = holder
	local model = EggVisuals.build({ SizeTier = egg.SizeTier, SkinTier = egg.SkinTier })
	model.Parent = view
	local cf, size = model:GetBoundingBox()
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	local distance = math.max(size.X, size.Y, size.Z) / (2 * math.tan(math.rad(15))) * 1.15
	camera.CFrame = CFrame.lookAt(cf.Position + Vector3.new(0, size.Y * 0.15, -distance), cf.Position)
	camera.Parent = view
	view.CurrentCamera = camera
end

local function buildRow(egg: any, order: number)
	local frame = list
	if not frame then return end
	local row = Instance.new("Frame")
	row.Name = egg.UID
	row.LayoutOrder = order
	row.Size = UDim2.new(1, -10, 0, ROW_H)
	row.BackgroundColor3 = Color3.fromRGB(46, 50, 62)
	row.BorderSizePixel = 0
	row.Parent = frame
	UIKit.corner(row, 10)
	UIKit.stroke(row, OUTLINE, 2)

	eggPicture(row, egg)

	local name = UIKit.label(row, tostring(egg.Name), 14, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	name.Position = UDim2.fromOffset(ROW_H + 2, 8)
	name.Size = UDim2.new(1, -ROW_H - 12, 0, 18)

	local startTime = tonumber(egg.StartTime) or 0
	local endsAt = HatchConfig.getFinishTime(startTime, tonumber(egg.HatchSeconds) or 0) -- nights shorten it
	if egg.Ready or now() >= endsAt then
		local open = chunkyButton(row, "OPEN", GREEN)
		open.AnchorPoint = Vector2.new(0, 1)
		open.Position = UDim2.new(0, ROW_H + 2, 1, -8)
		open.Size = UDim2.new(1, -ROW_H - 12, 0, 36)
		UIKit.pressFeedback(open)
		open.Activated:Connect(function()
			call("OpenEgg", egg.UID)
		end)
	else
		local track = Instance.new("Frame")
		track.AnchorPoint = Vector2.new(0, 1)
		track.Position = UDim2.new(0, ROW_H + 2, 1, -10)
		track.Size = UDim2.new(1, -ROW_H - 12, 0, 30)
		track.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
		track.BorderSizePixel = 0
		track.Parent = row
		UIKit.corner(track, 6)
		UIKit.stroke(track, OUTLINE, 2)
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(0, 1)
		fill.BackgroundColor3 = GREEN
		fill.BorderSizePixel = 0
		fill.Parent = track
		UIKit.corner(fill, 6)
		local text = Instance.new("TextLabel")
		text.BackgroundTransparency = 1
		text.Size = UDim2.fromScale(1, 1)
		text.Font = Enum.Font.FredokaOne
		text.TextScaled = true
		text.TextColor3 = Color3.new(1, 1, 1)
		text.ZIndex = 2
		text.Parent = track
		stroke(text, 2)
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 4)
		pad.Parent = text
		local bar = { Fill = fill, Text = text, StartTime = startTime, EndsAt = endsAt, Total = math.max(1, tonumber(egg.HatchSeconds) or 1) }
		table.insert(bars, bar)
		updateBar(bar, now()) -- no empty frame when the list is rebuilt
	end
end

function render()
	if not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	bars = {}
	local eggs = if state and typeof(state.Eggs) == "table" then state.Eggs else {}
	local ready = 0
	for i, egg in eggs do
		buildRow(egg, i)
		if egg.Ready then ready += 1 end
	end
	if emptyLabel then
		emptyLabel.Visible = #eggs == 0
		local inBackpack = if state then tonumber(state.InBackpack) or 0 else 0
		emptyLabel.Text = if inBackpack > 0
			then string.format("You have %d egg%s in your backpack. Hold %s and click your cage floor to hatch!", inBackpack, if inBackpack == 1 then "" else "s", if inBackpack == 1 then "it" else "them")
			else "No eggs yet. Put a clean fossil in your DNA Extractor to make one!"
	end
	if countLabel then
		countLabel.Text = string.format("Eggs %d/%d", if state then tonumber(state.Count) or 0 else 0, if state then tonumber(state.Max) or 6 else 6)
	end
	if growAll then
		growAll.Text = if ready > 0 then string.format("Grow All (%d)", ready) else "Grow All"
		growAll.BackgroundColor3 = if ready > 0 then YELLOW else UIKit.Colors.Disabled
		growAll.Active = ready > 0
		growAll.AutoButtonColor = ready > 0
	end
	if eggButton then
		local badge = eggButton:FindFirstChild("ReadyBadge") :: TextLabel?
		if badge then
			badge.Visible = ready > 0
			badge.Text = tostring(ready)
		end
	end
end

-------------------------------------------------------------------------
-- OPEN / CLOSE
-------------------------------------------------------------------------

local function closeCageManager()
	local module = script.Parent:FindFirstChild("CageManagerController")
	if module then
		local ok, cm = pcall(require, module)
		if ok and cm and cm.close and cm.isOpen and cm.isOpen() then cm.close() end
	end
end

function EggController.isOpen(): boolean
	return isOpen
end

function EggController.open()
	if not panel then return end
	closeCageManager()
	isOpen = true
	panel.Visible = true
	if fitPanel then fitPanel() end
	TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, -12, 1, -panelBottom) }):Play()
	local column = eggButton and eggButton.Parent
	if column and column:IsA("GuiObject") then column.Visible = false end
	call("GetEggs")
end

function EggController.close()
	if not panel then return end
	isOpen = false
	local tween = TweenService:Create(panel, SLIDE, { Position = UDim2.new(1, PANEL_W + 60, 1, -panelBottom) })
	tween:Play()
	tween.Completed:Once(function()
		if not isOpen and panel then panel.Visible = false end
	end)
	local column = eggButton and eggButton.Parent
	if column and column:IsA("GuiObject") then column.Visible = true end
end

function EggController.toggle()
	if isOpen then EggController.close() else EggController.open() end
end

-------------------------------------------------------------------------
-- BUILD
-------------------------------------------------------------------------

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "EggsGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 4
	gui.Parent = player:WaitForChild("PlayerGui")

	local button = UIKit.sideButton("EggsButton", "🥚", "Eggs", Color3.fromRGB(255, 190, 60), "Right", 5)
	button.Activated:Connect(EggController.toggle)
	eggButton = button
	-- how many eggs are ready to open
	local badge = Instance.new("TextLabel")
	badge.Name = "ReadyBadge"
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, -2, 0, 2)
	badge.Size = UDim2.fromOffset(26, 26)
	badge.BackgroundColor3 = GREEN
	badge.TextColor3 = Color3.new(1, 1, 1)
	badge.Font = Enum.Font.FredokaOne
	badge.TextScaled = true
	badge.Visible = false
	badge.ZIndex = 5
	badge.Parent = button
	UIKit.corner(badge, 13)
	UIKit.stroke(badge, OUTLINE, 2)

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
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

	-- same fit as the Cage Manager: between the top of the screen and the event pill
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
	local collapse = chunkyButton(frame, ">", Color3.fromRGB(225, 40, 45))
	collapse.AnchorPoint = Vector2.new(1, 0.5)
	collapse.Position = UDim2.new(0, -8, 0.5, 0)
	collapse.Size = UDim2.fromOffset(42, 46)
	collapse.Activated:Connect(EggController.close)

	-- header: title + count, Grow All
	local header = Instance.new("Frame")
	header.Size = UDim2.new(1, 0, 0, 60)
	header.BackgroundColor3 = WOOD
	header.BorderSizePixel = 0
	header.Parent = frame
	UIKit.corner(header, 12)
	UIKit.gradient(header, 0.2)

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(14, 6)
	title.Size = UDim2.new(0.55, -14, 0, 30)
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = "Growing Eggs"
	title.Parent = header
	stroke(title, 2.5)

	local count = Instance.new("TextLabel")
	count.BackgroundTransparency = 1
	count.Position = UDim2.fromOffset(14, 36)
	count.Size = UDim2.new(0.55, -14, 0, 18)
	count.Font = Enum.Font.GothamBold
	count.TextScaled = true
	count.TextXAlignment = Enum.TextXAlignment.Left
	count.TextColor3 = CREAM
	count.Text = "Eggs 0/6"
	count.Parent = header
	stroke(count, 1.5)
	countLabel = count

	local grow = chunkyButton(header, "Grow All", YELLOW)
	grow.AnchorPoint = Vector2.new(1, 0.5)
	grow.Position = UDim2.new(1, -10, 0.5, 0)
	grow.Size = UDim2.fromOffset(140, 42)
	UIKit.pressFeedback(grow)
	grow.Activated:Connect(function()
		if grow.Active then call("OpenAllEggs") end
	end)
	growAll = grow

	-- the list
	local scroll = Instance.new("ScrollingFrame")
	scroll.Position = UDim2.fromOffset(8, 68)
	scroll.Size = UDim2.new(1, -16, 1, -76)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = scroll
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 4)
	pad.Parent = scroll
	list = scroll

	local empty = UIKit.label(frame, "", 14, UIKit.Colors.SubText, Enum.Font.GothamBold)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.TextWrapped = true
	empty.TextTruncate = Enum.TextTruncate.None
	empty.Position = UDim2.fromOffset(20, 120)
	empty.Size = UDim2.new(1, -40, 0, 80)
	empty.Visible = false
	emptyLabel = empty
end

-------------------------------------------------------------------------
-- TICK: finished eggs and the countdowns over the eggs in the cages
-------------------------------------------------------------------------

local function tick()
	local t = now()
	local anyFinished = false
	for _, bar in bars do
		if bar.EndsAt <= t then anyFinished = true end
	end
	if anyFinished and isOpen then
		call("GetEggs") -- the server flips it to ready (and pushes EggsUpdated)
	end

	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for _, egg in CollectionService:GetTagged("CageEgg") do
		local endsAt = egg:GetAttribute("EndsAt")
		local gui = egg:FindFirstChild("EggTimer")
		local label = gui and gui:FindFirstChild("Time") :: TextLabel?
		if label and typeof(endsAt) == "number" and egg:IsA("Model") and (egg:GetPivot().Position - eye).Magnitude < 60 then
			local left = endsAt - t
			label.Text = if left <= 0 then "READY!" else "🥚 " .. timeText(left)
			label.TextColor3 = if left <= 0 then GREEN else Color3.new(1, 1, 1)
		end
	end
end

function EggController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	build()

	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
	local updated = remotes:WaitForChild("EggsUpdated", 10) :: RemoteEvent?
	if updated then
		updated.OnClientEvent:Connect(function(newState: any)
			if typeof(newState) ~= "table" then return end
			state = newState
			render()
		end)
	end
	call("GetEggs")

	RunService.RenderStepped:Connect(function()
		if not isOpen then return end
		local t = now()
		for _, bar in bars do
			updateBar(bar, t)
		end
	end)

	task.spawn(function()
		while true do
			tick()
			task.wait(0.5)
		end
	end)
	print("[EggController] Initialized.")
end

return EggController
