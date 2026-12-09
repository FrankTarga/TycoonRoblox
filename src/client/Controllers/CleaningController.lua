--!strict
--[[
	CleaningController
	The cleaning bench minigame (PC mouse and mobile touch).

	  1. Holding a dirty fossil, the player uses the CleanPrompt of their own Cleaning
	     Station. The server opens a session (StartCleaning) and sends the fossil,
	     its rarity, the equipped brush and the cleaning stats
	     (ItemUtils.getCleaningStats: crust HP, stroke power, brush radius…).
	  2. The bench: a blueprint-grid lab mat with the dirty fossil (8 crusts,
	     DirtChunk_1 … DirtChunk_8, coloured by rarity) in a ViewportFrame and the 3D
	     model of the equipped brush following the cursor / finger, tilting with the
	     movement. Top: green progress bar, instruction and a red X (cancel: the
	     fossil is kept, still dirty). A warning shows when the crust is too hard for
	     the brush (brush Tier below the rarity's RecommendedBrushTier).
	  3. Scrubbing: only movement cleans. While pressed, the distance the pointer
	     travels counts as strokes (one stroke = 35% of the bench height); each stroke
	     removes StrokePower HP from the crust under the bristles. Crusts shrink and
	     fade as they wear; at 0 HP a crust pops with a sparkle and a floating
	     "Limpo!". Dust and sparks (2D effects: particles do not render inside a
	     ViewportFrame) fly from the bristle tip, with a soft brushing sound.
	  4. At 100% a shine sweeps over the clean bone and the client calls
	     FinishCleaning. The server checks the session and the minimum time (too fast
	     → it answers RetryIn and the client finishes a moment later), marks the
	     fossil clean and keeps it in the player's hand.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local FossilAssets = require(ReplicatedStorage.Modules.FossilAssets)
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)

local CleaningController = {}

local player = Players.LocalPlayer
local CarryController = nil
local HUDController = nil

local WIDTH, HEIGHT = 760, 560
local AUTO_FINISH_AT = 0.95 -- progress at which the remaining crust falls off on its own
local OUTLINE = Color3.fromRGB(12, 18, 32)
local GREEN = Color3.fromRGB(70, 235, 110)
local BLUEPRINT = Color3.fromRGB(20, 58, 96)
local STROKE_SHARE = 0.35       -- one stroke = this share of the bench height
local REACH_SHARE = 0.12        -- bristle reach (× BrushRadius) as a share of the bench height
local SURFACE_Y = 0.35          -- height of the bristle tip while scrubbing (studs)
local HOVER_Y = 1.1             -- … while not pressing

local SOUND_BRUSH = "rbxasset://sounds/swoosh.wav"
local SOUND_POP = "rbxasset://sounds/electronicpingshort.wav"

local remoteFunctions: Instance? = nil

-- UI
local gui: ScreenGui? = nil
local benchArea: Frame? = nil
local viewport: ViewportFrame? = nil
local overlay: Frame? = nil
local progressFill: Frame? = nil
local progressText: TextLabel? = nil
local instruction: TextLabel? = nil
local warning: TextLabel? = nil
local footer: TextLabel? = nil

-- Session state
type Chunk = { Part: BasePart, HP: number, Base: Vector3, Cleared: boolean }
local session: any = nil
local stats: any = nil
local chunks: { Chunk } = {}
local fossilModel: Model? = nil
local brushModel: Model? = nil
local camera: Camera? = nil
local isOpen = false
local pressing = false
local finished = false
local pointer: Vector2? = nil      -- pointer position inside the viewport (pixels)
local lastPointer: Vector2? = nil
local tilt = Vector2.zero          -- smoothed movement direction (pixels/frame)
local lastDust = 0
local lastSound = 0
local renderConnection: RBXScriptConnection? = nil
local mouseIconWas = true
local isPending = false

-------------------------------------------------------------------------
-- SMALL HELPERS
-------------------------------------------------------------------------

local function notify(message: string, ok: boolean)
	if HUDController and HUDController.notify then
		HUDController.notify(message, if ok then UIKit.Colors.Money else UIKit.Colors.Danger)
	else
		print("[Cleaning]", message)
	end
end

local function playSound(id: string, volume: number, speed: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	SoundService:PlayLocalSound(s)
	task.delay(2, function() s:Destroy() end)
end

local function textStroke(label: Instance, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = OUTLINE
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = label
end

-------------------------------------------------------------------------
-- CAMERA MATH (the ViewportFrame camera has no ViewportSize of its own)
-------------------------------------------------------------------------

local function viewSize(): Vector2
	return if viewport then viewport.AbsoluteSize else Vector2.new(1, 1)
end

--- Ray from the viewport camera through a pixel of the viewport.
local function pixelRay(p: Vector2): (Vector3, Vector3)
	local cam = camera :: Camera
	local size = viewSize()
	local nx = (p.X / size.X) * 2 - 1
	local ny = 1 - (p.Y / size.Y) * 2
	local t = math.tan(math.rad(cam.FieldOfView) / 2)
	local aspect = size.X / size.Y
	local cf = cam.CFrame
	local dir = (cf.LookVector + cf.RightVector * nx * t * aspect + cf.UpVector * ny * t).Unit
	return cf.Position, dir
end

--- Pixel (inside the viewport) where a world point is drawn.
local function worldToPixel(pos: Vector3): Vector2?
	local cam = camera :: Camera
	local rel = cam.CFrame:PointToObjectSpace(pos)
	if rel.Z >= 0 then return nil end
	local size = viewSize()
	local t = math.tan(math.rad(cam.FieldOfView) / 2)
	local nx = (rel.X / -rel.Z) / (t * (size.X / size.Y))
	local ny = (rel.Y / -rel.Z) / t
	return Vector2.new((nx + 1) / 2 * size.X, (1 - ny) / 2 * size.Y)
end

--- Where the pointer meets the horizontal plane at height y.
local function pointOnPlane(p: Vector2, y: number): Vector3
	local origin, dir = pixelRay(p)
	if math.abs(dir.Y) < 1e-4 then return origin + dir * 5 end
	local t = (y - origin.Y) / dir.Y
	return origin + dir * math.max(0, t)
end

-------------------------------------------------------------------------
-- 2D EFFECTS (over the viewport)
-------------------------------------------------------------------------

local function dust(at: Vector2, rarityColor: Color3)
	if not overlay then return end
	for i = 1, 3 do
		local d = Instance.new("Frame")
		local size = math.random(4, 9)
		d.Size = UDim2.fromOffset(size, size)
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.Position = UDim2.fromOffset(at.X, at.Y)
		d.BackgroundColor3 = if i == 3 then rarityColor else Color3.fromRGB(250, 248, 240)
		d.BorderSizePixel = 0
		d.Parent = overlay
		UIKit.corner(d, 8)
		local angle = math.random() * math.pi * 2
		local dist = math.random(18, 46)
		TweenService:Create(d, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(at.X + math.cos(angle) * dist, at.Y + math.sin(angle) * dist - 12),
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(2, 2),
		}):Play()
		task.delay(0.5, function() d:Destroy() end)
	end
	-- a spark
	local s = Instance.new("TextLabel")
	s.BackgroundTransparency = 1
	s.AnchorPoint = Vector2.new(0.5, 0.5)
	s.Position = UDim2.fromOffset(at.X + math.random(-10, 10), at.Y + math.random(-10, 10))
	s.Size = UDim2.fromOffset(14, 14)
	s.Font = Enum.Font.GothamBlack
	s.TextScaled = true
	s.Text = "✦"
	s.TextColor3 = Color3.fromRGB(255, 240, 150)
	s.Parent = overlay
	TweenService:Create(s, TweenInfo.new(0.35), { TextTransparency = 1, Rotation = 90 }):Play()
	task.delay(0.4, function() s:Destroy() end)
end

local function popText(at: Vector2)
	if not overlay then return end
	local star = Instance.new("TextLabel")
	star.BackgroundTransparency = 1
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromOffset(at.X, at.Y)
	star.Size = UDim2.fromOffset(20, 20)
	star.Font = Enum.Font.GothamBlack
	star.TextScaled = true
	star.Text = "✦"
	star.TextColor3 = Color3.fromRGB(255, 255, 210)
	star.Parent = overlay
	TweenService:Create(star, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(70, 70), TextTransparency = 1, Rotation = 120 }):Play()

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromOffset(at.X, at.Y - 10)
	label.Size = UDim2.fromOffset(110, 30)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = "Limpo!"
	label.TextColor3 = GREEN
	label.Parent = overlay
	textStroke(label, 2)
	TweenService:Create(label, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(at.X, at.Y - 70),
		TextTransparency = 1,
	}):Play()
	task.delay(1, function()
		star:Destroy()
		label:Destroy()
	end)
end

local function shine()
	local area = benchArea
	if not area then return end
	local band = Instance.new("Frame")
	band.Size = UDim2.fromScale(0.35, 1.6)
	band.AnchorPoint = Vector2.new(0.5, 0.5)
	band.Position = UDim2.fromScale(-0.3, 0.5)
	band.Rotation = 20
	band.BackgroundColor3 = Color3.new(1, 1, 1)
	band.BorderSizePixel = 0
	band.ZIndex = 5
	band.Parent = area
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Parent = band
	TweenService:Create(band, TweenInfo.new(0.9, Enum.EasingStyle.Sine), { Position = UDim2.fromScale(1.3, 0.5) }):Play()
	task.delay(1, function() band:Destroy() end)
	-- stars around the bone
	if fossilModel then
		local cf, size = fossilModel:GetBoundingBox()
		for i = 1, 6 do
			task.delay(i * 0.1, function()
				local p = worldToPixel(cf.Position + Vector3.new((i / 6 - 0.5) * size.X, size.Y * 0.4, 0))
				if p and isOpen then
					popText(p)
				end
			end)
		end
	end
end

-------------------------------------------------------------------------
-- PROGRESS
-------------------------------------------------------------------------

local function progress(): number
	if not stats or #chunks == 0 then return 0 end
	local removed = 0
	for _, c in chunks do
		removed += stats.ChunkHP - math.max(0, c.HP)
	end
	return math.clamp(removed / stats.TotalDirtHP, 0, 1)
end

local function updateProgress()
	local p = progress()
	if progressFill then
		progressFill.Size = UDim2.fromScale(p, 1)
	end
	if progressText then
		progressText.Text = string.format("%d%%", math.floor(p * 100 + 0.5))
	end
end

-------------------------------------------------------------------------
-- FINISH / CLOSE
-------------------------------------------------------------------------

local function teardownScene()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if viewport then viewport:ClearAllChildren() end
	if overlay then overlay:ClearAllChildren() end
	fossilModel, brushModel, camera = nil, nil, nil
	chunks = {}
end

function CleaningController.close(cancel: boolean?)
	if not isOpen then return end
	isOpen = false
	pressing = false
	if gui then gui.Enabled = false end
	UserInputService.MouseIconEnabled = mouseIconWas
	teardownScene()
	if cancel and remoteFunctions then
		local cancelRemote = remoteFunctions:FindFirstChild("CancelCleaning") :: RemoteFunction?
		if cancelRemote then
			task.spawn(function()
				pcall(function() cancelRemote:InvokeServer() end)
			end)
		end
	end
	session, stats = nil, nil
end

local function finishWithServer()
	local finishRemote = remoteFunctions and remoteFunctions:FindFirstChild("FinishCleaning") :: RemoteFunction?
	if not finishRemote then
		CleaningController.close(true)
		return
	end
	if instruction then instruction.Text = "Finalizando..." end
	for _ = 1, 4 do
		local ok, result = pcall(function()
			return finishRemote:InvokeServer()
		end)
		if not isOpen then return end
		if ok and typeof(result) == "table" then
			if result.Success then
				local quality = if result.Item then result.Item.Quality else 0
				if instruction then
					instruction.Text = string.format("Fossil cleaned! Quality %d%% — take it to the DNA Extractor", quality)
					instruction.TextColor3 = GREEN
				end
				notify(string.format("Fossil cleaned! Quality %d%%", quality), true)
				task.delay(0.5, function()
					CleaningController.close(false)
				end)
				return
			elseif typeof(result.RetryIn) == "number" then
				task.wait(result.RetryIn + 0.15)
			else
				notify(tostring(result.Reason or "Could not clean it"), false)
				task.delay(1.2, function() CleaningController.close(false) end)
				return
			end
		else
			task.wait(0.5)
		end
	end
	notify("Could not finish cleaning", false)
	CleaningController.close(true)
end

-------------------------------------------------------------------------
-- SCRUBBING
-------------------------------------------------------------------------

local function rarityColor(): Color3
	local info = RarityConfig.getRarity(session and session.Rarity or "Common") :: any
	return if info and info.DirtColor then info.DirtColor else Color3.fromRGB(150, 110, 70)
end

local function wear(c: Chunk)
	local ratio = math.clamp(c.HP / stats.ChunkHP, 0, 1)
	c.Part.Size = c.Base * (0.4 + 0.6 * ratio)
	c.Part.Transparency = (1 - ratio) * 0.5
	for _, pebble in c.Part:GetChildren() do
		if pebble:IsA("BasePart") then
			pebble.Transparency = if ratio < 0.55 then 1 else 0
		end
	end
end

local function clearChunk(c: Chunk)
	c.Cleared = true
	local at = worldToPixel(c.Part.Position)
	local part = c.Part
	TweenService:Create(part, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
		Size = Vector3.new(0.05, 0.05, 0.05),
		Transparency = 1,
	}):Play()
	task.delay(0.3, function() part:Destroy() end)
	if at then popText(at) end
	playSound(SOUND_POP, 0.6, 1.2 + math.random() * 0.2)
end

--- Applies one frame of movement: distance → strokes → HP off the crust under the bristles.
local function scrub(from: Vector2, to: Vector2)
	if finished or not stats then return end
	local h = viewSize().Y
	local dist = (to - from).Magnitude
	if dist <= 0 or dist > h * 0.5 then return end -- no movement / a jump is not a stroke

	local reach = h * REACH_SHARE * stats.BrushRadius
	local best: Chunk? = nil
	local bestDist = math.huge
	for _, c in chunks do
		if not c.Cleared then
			local p = worldToPixel(c.Part.Position)
			if p then
				local d = (p - to).Magnitude
				if d < reach and d < bestDist then
					best, bestDist = c, d
				end
			end
		end
	end
	if not best then return end

	local strokes = dist / (h * STROKE_SHARE)
	best.HP -= strokes * stats.StrokePower
	if best.HP <= 0 then
		clearChunk(best)
	else
		wear(best)
	end

	local now = os.clock()
	if now - lastDust > 0.05 then
		lastDust = now
		dust(to, rarityColor())
	end
	if now - lastSound > 0.22 then
		lastSound = now
		playSound(SOUND_BRUSH, 0.25, 0.9 + math.random() * 0.4)
	end
	-- last specks: from 95% the rest falls off by itself (no hunting tiny bits)
	if progress() >= AUTO_FINISH_AT then
		for _, c in chunks do
			if not c.Cleared then
				c.HP = 0
				clearChunk(c)
			end
		end
	end
	updateProgress()

	-- all crusts gone?
	for _, c in chunks do
		if not c.Cleared then return end
	end
	finished = true
	pressing = false
	if instruction then instruction.Text = "Revealing the fossil..." end
	shine()
	task.delay(0.3, function()
		if isOpen then finishWithServer() end
	end)
end

local function onRender()
	if not isOpen or not brushModel or not camera then return end
	local p = pointer or viewSize() / 2
	local y = if pressing then SURFACE_Y else HOVER_Y
	local at = pointOnPlane(p, y)
	if lastPointer then
		tilt = tilt:Lerp(p - lastPointer, 0.25)
	end
	lastPointer = p
	-- lean the handle against the movement (bristles trail behind)
	local lean = math.clamp(tilt.Magnitude * 2.2, 0, 30)
	local dir = if tilt.Magnitude > 0.01 then tilt.Unit else Vector2.zero
	local cam = camera.CFrame
	local moveWorld = (cam.RightVector * dir.X - Vector3.new(cam.LookVector.X, 0, cam.LookVector.Z).Unit * dir.Y)
	local axis = Vector3.yAxis:Cross(moveWorld)
	local rot = if axis.Magnitude > 1e-3 then CFrame.fromAxisAngle(axis.Unit, math.rad(lean)) else CFrame.identity
	brushModel:PivotTo(CFrame.new(at) * rot * CFrame.Angles(0, math.rad(25), 0))
end

-------------------------------------------------------------------------
-- BUILD UI
-------------------------------------------------------------------------

local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "CleaningBenchGui"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = 8
	screen.Enabled = false
	screen.Parent = player:WaitForChild("PlayerGui")
	gui = screen

	local dim = Instance.new("Frame")
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dim.Active = true
	dim.Parent = screen

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BorderSizePixel = 0
	frame.Parent = screen
	UIKit.corner(frame, 14)
	UIKit.stroke(frame, OUTLINE, 3)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		-- the ScreenGui's own size (the viewport minus the top bar), not the camera's
		local v = screen.AbsoluteSize
		if v.Y <= 0 then return end
		scale.Scale = math.min(1, (v.X - 16) / WIDTH, (v.Y - 16) / HEIGHT)
	end
	fit()
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

	-- Top: progress bar + percentage
	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(16, 14)
	track.Size = UDim2.new(1, -86, 0, 30)
	track.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
	track.BorderSizePixel = 0
	track.Parent = frame
	UIKit.corner(track, 8)
	UIKit.stroke(track, OUTLINE, 2)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = GREEN
	fill.BorderSizePixel = 0
	fill.Parent = track
	UIKit.corner(fill, 8)
	local glow = Instance.new("UIGradient")
	glow.Color = ColorSequence.new(Color3.fromRGB(180, 255, 190), Color3.fromRGB(40, 200, 90))
	glow.Rotation = 90
	glow.Parent = fill
	progressFill = fill
	local pct = Instance.new("TextLabel")
	pct.BackgroundTransparency = 1
	pct.Size = UDim2.fromScale(1, 1)
	pct.Font = Enum.Font.FredokaOne
	pct.TextSize = 20
	pct.TextColor3 = Color3.new(1, 1, 1)
	pct.Text = "0%"
	pct.ZIndex = 2
	pct.Parent = track
	textStroke(pct, 2)
	progressText = pct

	local close = UIKit.button(frame, "X", UIKit.Colors.Danger)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -14, 0, 10)
	close.Size = UDim2.fromOffset(44, 40)
	close.Font = Enum.Font.GothamBlack
	close.TextSize = 22
	UIKit.stroke(close, OUTLINE, 2.5)
	close.Activated:Connect(function()
		CleaningController.close(true)
	end)

	local text = UIKit.label(frame, "Hold the brush and scrub to clean the fossil", 17, UIKit.Colors.Text, Enum.Font.GothamBold)
	text.Position = UDim2.fromOffset(16, 50)
	text.Size = UDim2.new(1, -32, 0, 22)
	text.TextXAlignment = Enum.TextXAlignment.Center
	instruction = text

	local warn = UIKit.label(frame, "⚠️ This crust is too hard for your brush! Upgrade at the Tool Shop.", 15, Color3.fromRGB(255, 190, 60), Enum.Font.GothamBlack)
	warn.Position = UDim2.fromOffset(16, 74)
	warn.Size = UDim2.new(1, -32, 0, 20)
	warn.TextXAlignment = Enum.TextXAlignment.Center
	warn.Visible = false
	warning = warn

	-- Bench: blueprint grid behind a transparent ViewportFrame
	local area = Instance.new("Frame")
	area.Name = "Bench"
	area.Position = UDim2.fromOffset(16, 100)
	area.Size = UDim2.new(1, -32, 1, -140)
	area.BackgroundColor3 = BLUEPRINT
	area.BorderSizePixel = 0
	area.ClipsDescendants = true
	area.Parent = frame
	UIKit.corner(area, 12)
	UIKit.stroke(area, Color3.fromRGB(90, 170, 220), 2)
	local shade = Instance.new("UIGradient")
	shade.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(160, 200, 190))
	shade.Rotation = 90
	shade.Parent = area
	for i = 1, 40 do
		local v = Instance.new("Frame")
		v.BorderSizePixel = 0
		v.BackgroundColor3 = Color3.fromRGB(140, 220, 255)
		v.BackgroundTransparency = if i % 4 == 0 then 0.7 else 0.88
		v.Position = UDim2.fromOffset(i * 36, 0)
		v.Size = UDim2.new(0, 1, 1, 0)
		v.Parent = area
	end
	for i = 1, 24 do
		local hLine = Instance.new("Frame")
		hLine.BorderSizePixel = 0
		hLine.BackgroundColor3 = Color3.fromRGB(140, 255, 210)
		hLine.BackgroundTransparency = if i % 4 == 0 then 0.7 else 0.88
		hLine.Position = UDim2.fromOffset(0, i * 36)
		hLine.Size = UDim2.new(1, 0, 0, 1)
		hLine.Parent = area
	end
	benchArea = area

	local vp = Instance.new("ViewportFrame")
	vp.Name = "Scene"
	vp.BackgroundTransparency = 1
	vp.Size = UDim2.fromScale(1, 1)
	vp.Active = true
	vp.Ambient = Color3.fromRGB(150, 150, 160)
	vp.LightColor = Color3.fromRGB(255, 250, 240)
	vp.LightDirection = Vector3.new(-0.6, -1, -0.4)
	vp.ZIndex = 2
	vp.Parent = area
	viewport = vp

	local fx = Instance.new("Frame")
	fx.Name = "Effects"
	fx.BackgroundTransparency = 1
	fx.Size = UDim2.fromScale(1, 1)
	fx.ZIndex = 3
	fx.Parent = area
	overlay = fx

	local foot = UIKit.label(frame, "", 13, UIKit.Colors.SubText, Enum.Font.GothamBold)
	foot.Position = UDim2.new(0, 16, 1, -34)
	foot.Size = UDim2.new(1, -32, 0, 22)
	foot.TextXAlignment = Enum.TextXAlignment.Center
	footer = foot

	-- Pointer: press on the bench, move anywhere, release anywhere
	vp.InputBegan:Connect(function(input)
		if not isOpen or finished then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			pressing = true
			local p = Vector2.new(input.Position.X, input.Position.Y) - vp.AbsolutePosition
			pointer = p
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not isOpen then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local p = Vector2.new(input.Position.X, input.Position.Y) - vp.AbsolutePosition
			local prev = pointer
			pointer = p
			if pressing and prev then
				scrub(prev, p)
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			pressing = false
		end
	end)
end

-------------------------------------------------------------------------
-- OPEN
-------------------------------------------------------------------------

local function open(data: any)
	if not gui or not viewport then return end
	teardownScene()
	session = data
	stats = data.Stats
	finished = false
	pressing = false
	pointer, lastPointer = nil, nil
	tilt = Vector2.zero

	-- Fossil, lying along X in the middle of the mat
	local model = FossilAssets.getDirtyFossil(data.FossilID, data.Rarity)
	-- the skin's finish on the bone (the camera fits the model, so no size scale here;
	-- particles do not render in a ViewportFrame)
	VisualUtils.applySkin(model, data.SkinTier)
	model:PivotTo(CFrame.Angles(0, 0, math.rad(-90)))
	local cf = model:GetBoundingBox()
	model:PivotTo(CFrame.new(-cf.Position) * CFrame.Angles(0, 0, math.rad(-90)))
	model.Parent = viewport
	fossilModel = model
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and string.sub(part.Name, 1, 10) == "DirtChunk_" then
			table.insert(chunks, { Part = part, HP = stats.ChunkHP, Base = part.Size, Cleared = false })
		end
	end

	-- Brush, scaled to the bone
	local brush = FossilAssets.getBrush(data.BrushID)
	local length = model:GetAttribute("Length")
	brush:ScaleTo(if typeof(length) == "number" then math.clamp(length / 3, 0.6, 1.2) else 0.9)
	brush.Parent = viewport
	brushModel = brush

	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	local _, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Z, 2)
	cam.CFrame = CFrame.lookAt(Vector3.new(0, reach * 1.55, reach * 1.2), Vector3.new(0, 0, 0))
	cam.Parent = viewport
	viewport.CurrentCamera = cam
	camera = cam

	-- HUD texts
	local brushInfo = EquipmentConfig.getEquipment(data.BrushID)
	if warning then warning.Visible = stats.TooHard == true end
	if instruction then
		instruction.Text = "Hold the brush and scrub to clean the fossil"
		instruction.TextColor3 = UIKit.Colors.Text
	end
	if footer then
		footer.Text = string.format("%s · %s crust (x%.1f) · Brush: %s · ~%d strokes",
			ItemUtils.getDisplayName({ ItemType = "Fossil", ConfigID = data.FossilID, SizeTier = data.SizeTier, SkinTier = data.SkinTier } :: any),
			data.Rarity, stats.DirtResistance, if brushInfo then brushInfo.Name else data.BrushID,
			math.ceil(stats.Strokes))
	end
	updateProgress()

	isOpen = true
	gui.Enabled = true
	mouseIconWas = UserInputService.MouseIconEnabled
	UserInputService.MouseIconEnabled = false
	renderConnection = RunService.RenderStepped:Connect(onRender)
end

-------------------------------------------------------------------------
-- PROMPT
-------------------------------------------------------------------------

local function onPromptTriggered(prompt: ProximityPrompt, triggeredPlayer: Player)
	if triggeredPlayer ~= player or prompt.Name ~= "CleanPrompt" then return end
	if isOpen or isPending then return end
	local station = prompt.Parent
	if not station or not CarryController then return end

	-- Client pre-check for instant feedback (the server checks again)
	local carried = CarryController.getCarriedItem()
	if not carried or carried.ItemType ~= "Fossil" then
		notify("Hold a dirty fossil to clean it", false)
		return
	end
	if carried.IsCleaned then
		notify("This fossil is already clean — take it to the DNA Extractor", false)
		return
	end

	local startRemote = remoteFunctions and remoteFunctions:FindFirstChild("StartCleaning") :: RemoteFunction?
	if not startRemote then return end
	isPending = true
	local ok, result = pcall(function()
		return startRemote:InvokeServer(station)
	end)
	isPending = false
	if ok and typeof(result) == "table" and result.Success and result.Session then
		open(result.Session)
	else
		notify(if ok and typeof(result) == "table" then tostring(result.Reason) else "Could not open the bench", false)
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function CleaningController.init()
	CarryController = require(script.Parent:WaitForChild("CarryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	build()

	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)
	player.CharacterRemoving:Connect(function()
		CleaningController.close(true)
	end)

	print("[CleaningController] Initialized.")
end

return CleaningController
