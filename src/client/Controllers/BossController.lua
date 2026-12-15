--!strict
--[[
	BossController
	Client side of the boss fights (server: BossService, data: BossConfig). Draws the boss,
	the floor warnings, the health bar and hearts, and swings the shovel. The server decides
	every hit; this only sends "Hit" and "Leave" (BossInput).
	Attack input (Input Action System): left click anywhere, F, gamepad X, or the HIT button (touch).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local BossConfig = require(ReplicatedStorage.Configurations.BossConfig)
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)

local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))

local BossController = {}

local player = Players.LocalPlayer
local RED = Color3.fromRGB(235, 60, 45)
local CAMERA_MIN_ZOOM = 24
local IMPACT_AT = 0.22 -- seconds into the swing when the blade lands
local SWING_SECONDS = 0.46
local GREEN = Color3.fromRGB(90, 230, 90)

-- the swing: { time, shoulder, elbow, wrist, waist } in degrees
local SWING_KEYS = {
	{ 0, 0, 0, 0, 0 },
	{ 0.14, 165, 35, 20, 14 }, -- raised over the head
	{ IMPACT_AT, 55, 10, -65, -32 }, -- slammed down
	{ 0.3, 45, 10, -70, -35 },
	{ SWING_SECONDS, 10, 5, -10, -5 },
}

type Piece = { Part: BasePart, Offset: CFrame }

type View = {
	Info: BossConfig.BossInfo,
	Center: Vector3,
	Folder: Folder,
	Model: Model?,
	Pieces: { Piece },
	Facing: Vector3,
	TargetFacing: Vector3,
	Position: Vector3, -- where the boss is drawn (floor)
	From: Vector3,
	To: Vector3,
	MoveStart: number,
	MoveSeconds: number,
	Dashing: boolean,
	Stride: number, -- 0 standing .. 1 walking
	Phase: number,
	Tired: boolean,
	RearUntil: number,
	HurtAt: number,
	SlamAt: number,
	DiedAt: number?,
	Reach: { BasePart }, -- the green ring shown while it can be hit
	SwingAt: number?,
	Struck: boolean,
	Gui: ScreenGui,
	Bar: Frame,
	BarText: TextLabel,
	Hearts: TextLabel,
	Message: TextLabel,
	Context: InputContext,
	Connections: { RBXScriptConnection },
	OldMinZoom: number,
	LastSwing: number,
}

local view: View? = nil
local inputRemote: RemoteEvent? = nil

local function send(action: string)
	if inputRemote then inputRemote:FireServer(action) end
end

local function newPart(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.Neon
	p.Parent = parent
	return p
end

local function cleanup()
	local v = view
	if not v then return end
	view = nil
	for _, connection in v.Connections do
		connection:Disconnect()
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then humanoid.CameraOffset = Vector3.zero end
	v.Context:Destroy()
	v.Gui:Destroy()
	v.Folder:Destroy()
	player.CameraMinZoomDistance = v.OldMinZoom
end

local function say(v: View, text: string, color: Color3?)
	v.Message.Text = text
	v.Message.TextColor3 = color or UIKit.Colors.Text
	local scale = v.Message:FindFirstChildOfClass("UIScale") :: UIScale?
	if scale then
		scale.Scale = 1.4
		TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
end

-------------------------------------------------------------------------
-- BOSS MODEL
-------------------------------------------------------------------------

--- Half size of a piece along the model's axes (the meshes themselves may be turned).
local function extents(piece: Piece): Vector3
	local size, r = piece.Part.Size, piece.Offset.Rotation
	local x, y, z = r.RightVector, r.UpVector, r.LookVector
	return Vector3.new(
		math.abs(x.X) * size.X + math.abs(y.X) * size.Y + math.abs(z.X) * size.Z,
		math.abs(x.Y) * size.X + math.abs(y.Y) * size.Y + math.abs(z.Y) * size.Z,
		math.abs(x.Z) * size.X + math.abs(y.Z) * size.Y + math.abs(z.Z) * size.Z) / 2
end

--- Turns a model-space offset around the point `at`.
local function around(at: Vector3, turn: CFrame, offset: CFrame): CFrame
	return CFrame.new(at) * turn * CFrame.new(-at) * offset
end

--- Moves and poses the boss: walks and dashes, swings its legs, tail and head, rears up
--- before an attack, shakes when hit, droops when tired and falls when beaten.
local function pose(v: View, delta: number)
	local model = v.Model
	if not model then return end
	local now = os.clock()

	local k = math.clamp((now - v.MoveStart) / v.MoveSeconds, 0, 1)
	local position = v.From:Lerp(v.To, if v.Dashing then k * k else k * k * (3 - 2 * k))
	local speed = (position - v.Position).Magnitude / math.max(delta, 1 / 240)
	v.Position = position
	v.Facing = v.Facing:Lerp(v.TargetFacing, math.min(1, delta * 8))
	local facing = if v.Facing.Magnitude > 1e-2 then v.Facing.Unit else v.TargetFacing

	v.Stride += (math.clamp(speed / 12, 0, 1) - v.Stride) * math.min(1, delta * 10)
	v.Phase += delta * (if v.Dashing and k < 1 then 18 else 9)
	local step = math.sin(v.Phase) * v.Stride

	local pitch, roll, lift = 0, 0, 0
	local jaw = 0.08 + 0.08 * math.sin(now * 2)
	local headTurn = CFrame.Angles(0.06 * math.sin(now * 1.7), 0.16 * math.sin(now * 0.9), 0)
	local tailSway = 0.22 * math.sin(now * 2.2) + 0.3 * step
	lift = math.abs(math.cos(v.Phase)) * 0.9 * v.Stride + 0.2 * math.sin(now * 2.4)
	roll = 0.05 * step
	if v.Dashing and k < 1 then
		pitch, jaw = -0.2, 0.6
	elseif v.Tired then
		pitch, jaw = -0.16 + 0.015 * math.sin(now * 7), 0.35
		headTurn = CFrame.Angles(-0.25, 0.08 * math.sin(now * 3), 0)
		tailSway = 0.08 * math.sin(now * 1.5)
		lift = -0.5
	elseif now < v.RearUntil then
		pitch, jaw = 0.16, 0.6
		headTurn = CFrame.Angles(0.22, 0.1 * math.sin(now * 25), 0) -- roaring
	end
	-- the body drops when an attack lands
	local slam = 1 - (now - v.SlamAt) / 0.3
	if slam > 0 and slam <= 1 then
		pitch -= 0.22 * slam
		lift -= 1.4 * slam
	end
	-- a jolt when the shovel connects
	local hurt = 1 - (now - v.HurtAt) / 0.35
	if hurt > 0 and hurt <= 1 then
		roll += math.sin(now * 45) * 0.12 * hurt
		pitch += 0.12 * hurt
		jaw += 0.4 * hurt
		headTurn *= CFrame.Angles(0.3 * hurt, 0, 0)
	end
	local died = v.DiedAt
	if died then
		local fall = math.clamp((now - died) / 0.9, 0, 1)
		fall *= fall
		pitch, roll, lift, jaw = -0.1 * fall, 1.35 * fall, 1.2 * fall, 0.6
	end

	local at = position + Vector3.new(0, lift, 0)
	local base = CFrame.lookAt(at, at + facing) * CFrame.Angles(pitch, 0, roll)

	local headHinge: Vector3? = nil
	for _, piece in v.Pieces do
		if piece.Part.Name == "Head" then
			headHinge = piece.Offset.Position + Vector3.new(0, 0, extents(piece).Z)
			break
		end
	end

	for _, piece in v.Pieces do
		local offset = piece.Offset
		local name = piece.Part.Name
		local half = extents(piece)
		if name == "Jaw" then
			-- opens around its back-top edge
			offset = around(offset.Position + Vector3.new(0, half.Y, half.Z), CFrame.Angles(-jaw, 0, 0), offset)
		end
		if (name == "Head" or name == "Jaw") and headHinge then
			offset = around(headHinge, headTurn, offset)
		elseif name == "Tail" then
			offset = around(offset.Position - Vector3.new(0, 0, half.Z), CFrame.Angles(0, tailSway, 0), offset)
		elseif name == "LeftLeg" or name == "RightLeg" then
			local side = if name == "LeftLeg" then 1 else -1
			offset = around(offset.Position + Vector3.new(0, half.Y, 0), CFrame.Angles(0.55 * step * side, 0, 0), offset)
		elseif name == "LeftArm" or name == "RightArm" then
			local side = if name == "LeftArm" then 1 else -1
			if v.Info.Flyer then
				-- wings beat around the shoulder
				local inner = if offset.Position.X > 0 then -1 else 1
				local beat = 0.18 * math.sin(now * 3) + 0.25 * step + (if now < v.RearUntil then 0.45 * math.abs(math.sin(now * 14)) else 0)
				if v.Tired or v.DiedAt then beat = -0.3 end
				offset = around(offset.Position + Vector3.new(inner * half.X, 0, 0), CFrame.Angles(0, 0, -inner * beat), offset)
			elseif v.Info.Quadruped then
				-- front legs walk against the back ones
				offset = around(offset.Position + Vector3.new(0, half.Y, 0), CFrame.Angles(-0.45 * step * side, 0, 0), offset)
			else
				local claw = 0.25 * math.sin(now * 5 + side) + (if now < v.RearUntil then 0.6 else 0)
				offset = around(offset.Position + Vector3.new(0, half.Y, half.Z), CFrame.Angles(claw, 0, 0), offset)
			end
		end
		piece.Part.CFrame = base * offset
	end
end
local function buildModel(v: View)
	local model = DinoModels.clone(v.Info.DinosaurID, v.Info.ModelLength)
	if not model then return end
	model:PivotTo(CFrame.new())
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			-- the head's mesh turns are kept: offsets from the pivot (at the origin)
			table.insert(v.Pieces, { Part = d, Offset = d.CFrame })
			if d.Name == "Head" or d.Name == "Body" then
				local light = Instance.new("PointLight")
				light.Color = v.Info.Theme.Glow
				light.Brightness = 3
				light.Range = 16
				light.Parent = d
			end
		end
	end
	model.Parent = v.Folder
	v.Model = model
end

-------------------------------------------------------------------------
-- ATTACKS
-------------------------------------------------------------------------

--- The red warning of one shape on the floor, filling until it lands.
local function warn(v: View, shape: any, seconds: number)
	local y = v.Center.Y
	local outline: Part, fill: Part
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Linear)
	if shape.Kind == "Circle" then
		local at = CFrame.new(shape.X, y + 0.12, shape.Z) * CFrame.Angles(0, 0, math.pi / 2)
		outline = newPart(v.Folder, Vector3.new(0.1, shape.R * 2, shape.R * 2), at, RED)
		fill = newPart(v.Folder, Vector3.new(0.14, 1, 1), at, RED)
		outline.Shape, fill.Shape = Enum.PartType.Cylinder, Enum.PartType.Cylinder
		TweenService:Create(fill, info, { Size = Vector3.new(0.14, shape.R * 2, shape.R * 2) }):Play()
	else
		local from = Vector3.new(shape.X, y + 0.12, shape.Z)
		local direction = Vector3.new(shape.DX, 0, shape.DZ)
		local start = CFrame.lookAt(from, from + direction)
		outline = newPart(v.Folder, Vector3.new(shape.Width, 0.1, shape.Length), start * CFrame.new(0, 0, -shape.Length / 2), RED)
		fill = newPart(v.Folder, Vector3.new(shape.Width, 0.14, 0.1), start, RED)
		TweenService:Create(fill, info, {
			Size = Vector3.new(shape.Width, 0.14, shape.Length),
			CFrame = start * CFrame.new(0, 0, -shape.Length / 2),
		}):Play()
	end
	outline.Transparency = 0.75
	fill.Transparency = 0.45
	Debris:AddItem(outline, seconds)
	Debris:AddItem(fill, seconds)
end

--- Sends the boss to `target` over `seconds` (a dash accelerates and leans in).
local function moveBoss(v: View, target: Vector3, seconds: number, dashing: boolean)
	v.From, v.To = v.Position, target
	v.MoveStart, v.MoveSeconds = os.clock(), math.max(0.05, seconds)
	v.Dashing = dashing
end

local function shake(power: number)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end
	task.spawn(function()
		for i = 6, 1, -1 do
			local amount = power * i / 6
			humanoid.CameraOffset = Vector3.new((math.random() - 0.5) * amount, (math.random() - 0.5) * amount, 0)
			task.wait(0.03)
		end
		humanoid.CameraOffset = Vector3.zero
	end)
end

local function dust(v: View, position: Vector3, size: Vector3)
	local puff = newPart(v.Folder, size, CFrame.new(position), Color3.fromRGB(214, 186, 140), Enum.Material.SmoothPlastic)
	puff.Shape = Enum.PartType.Ball
	puff.Transparency = 0.2
	TweenService:Create(puff, TweenInfo.new(0.4), { Size = size * 2.5, Transparency = 1 }):Play()
	Debris:AddItem(puff, 0.45)
end

--- What lands: a dust flash on every shape and falling bones for the Bone Rain.
local function impact(v: View, attack: string, shapes: { any })
	for _, shape in shapes do
		local position, size
		if shape.Kind == "Circle" then
			position = Vector3.new(shape.X, v.Center.Y + 0.4, shape.Z)
			size = Vector3.new(shape.R * 1.6, 0.8, shape.R * 1.6)
		else
			local direction = Vector3.new(shape.DX, 0, shape.DZ)
			position = Vector3.new(shape.X, v.Center.Y + 0.4, shape.Z) + direction * shape.Length / 2
			size = Vector3.new(shape.Width, 0.8, shape.Length)
		end
		local cf = if shape.Kind == "Box" then CFrame.lookAt(position, position + Vector3.new(shape.DX, 0, shape.DZ))
			else CFrame.new(position)
		local flash = newPart(v.Folder, size, cf, Color3.fromRGB(214, 186, 140), Enum.Material.SmoothPlastic)
		flash.Transparency = 0.2
		TweenService:Create(flash, TweenInfo.new(0.4), { Size = size + Vector3.new(2, 2, 2), Transparency = 1 }):Play()
		Debris:AddItem(flash, 0.45)
		if attack == "BoneRain" then
			local bone = newPart(v.Folder, Vector3.new(1.6, 6, 1.6), CFrame.new(position + Vector3.new(0, 14, 0))
				* CFrame.Angles(math.random() - 0.5, math.random() * 6, math.random() - 0.5), v.Info.Theme.Ribs, Enum.Material.SmoothPlastic)
			TweenService:Create(bone, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ CFrame = bone.CFrame - Vector3.new(0, 12, 0) }):Play()
			Debris:AddItem(bone, 0.8)
		end
	end
	if attack == "Stomp" then
		for i = 1, 10 do
			local angle = i / 10 * math.pi * 2
			dust(v, v.To + Vector3.new(math.cos(angle) * 7, 1, math.sin(angle) * 7), Vector3.new(3, 3, 3))
		end
		shake(1.6)
	end
end

local function onAttack(v: View, payload: any)
	local seconds = math.max(0.2, (tonumber(payload.HitAt) or 0) - workspace:GetServerTimeNow())
	local shapes = payload.Shapes
	if typeof(shapes) ~= "table" then return end
	v.RearUntil = os.clock() + seconds
	say(v, if payload.Attack == "Stomp" then "STOMP! Run away!"
		elseif payload.Attack == "Charge" then "CHARGE! Step aside!"
		else v.Info.Theme.Rain .. "! Keep moving!", Color3.fromRGB(255, 190, 90))
	for _, shape in shapes do
		warn(v, shape, seconds)
	end
	task.delay(seconds, function()
		if view ~= v then return end
		if typeof(payload.Dash) == "Vector3" then
			local length = tonumber(payload.DashSeconds) or 0.4
			moveBoss(v, payload.Dash, length, true)
			local from = v.From
			for i = 0, 4 do
				task.delay(length * i / 4, function()
					if view == v then dust(v, from:Lerp(payload.Dash, i / 4) + Vector3.new(0, 1, 0), Vector3.new(3, 3, 3)) end
				end)
			end
			shake(1)
		else
			v.SlamAt = os.clock()
		end
		impact(v, tostring(payload.Attack), shapes)
	end)
end

--- The green outline on the floor: stand inside it to hit the tired boss.
local function showReach(v: View, position: Vector3?, facing: Vector3?)
	for _, p in v.Reach do
		p:Destroy()
	end
	table.clear(v.Reach)
	if not position or not facing then return end
	local radius, half = v.Info.HitRadius, v.Info.ModelLength / 2
	local at = position + Vector3.new(0, 0.1, 0)
	for _, side in { -1, 1 } do
		local disc = newPart(v.Folder, Vector3.new(0.08, radius * 2, radius * 2),
			CFrame.new(at + facing * half * side) * CFrame.Angles(0, 0, math.pi / 2), GREEN)
		disc.Shape = Enum.PartType.Cylinder
		table.insert(v.Reach, disc)
	end
	table.insert(v.Reach, newPart(v.Folder, Vector3.new(radius * 2, 0.1, half * 2), CFrame.lookAt(at, at + facing), GREEN))
	for _, p in v.Reach do
		p.Transparency = 0.82
	end
end
-------------------------------------------------------------------------
-- SHOVEL AND HUD
-------------------------------------------------------------------------

local function inReach(v: View): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return false end
	local facing = v.TargetFacing
	return BossConfig.isInReach(v.Info, v.To.X, v.To.Z, facing.X, facing.Z, root.Position.X, root.Position.Z)
end

local function swing()
	local v = view
	if not v or os.clock() - v.LastSwing < v.Info.HitCooldown then return end
	v.LastSwing = os.clock()
	v.SwingAt, v.Struck = os.clock(), false
	-- face the boss while swinging
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local half = v.Info.ModelLength / 2
		local along = math.clamp((root.Position - v.To):Dot(v.TargetFacing), -half, half)
		local point = v.To + v.TargetFacing * along
		local look = Vector3.new(point.X, root.Position.Y, point.Z)
		if (look - root.Position).Magnitude > 1 then root.CFrame = CFrame.lookAt(root.Position, look) end
	end
end

--- The blade lands: ask the server for the hit.
local function strikeNow(v: View)
	send("Hit")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local tip = root.CFrame:PointToWorldSpace(Vector3.new(0, 0, -5))
	dust(v, Vector3.new(tip.X, v.Center.Y + 0.5, tip.Z), Vector3.new(1.6, 1.6, 1.6))
	if v.Tired and not inReach(v) then say(v, "Get closer!", UIKit.Colors.Gold) end
end

local ARM_JOINTS = {
	{ "RightUpperArm", "RightShoulder" }, { "RightLowerArm", "RightElbow" }, { "RightHand", "RightWrist" }, { "UpperTorso", "Waist" },
}

--- Poses the arm and torso for the current swing (after the Animator, so ours wins).
local function animateSwing(v: View)
	local began = v.SwingAt
	local character = player.Character
	if not began or not character then return end
	local t = os.clock() - began
	local done = t >= SWING_SECONDS

	local from, to = SWING_KEYS[1], SWING_KEYS[#SWING_KEYS]
	for i = 1, #SWING_KEYS - 1 do
		if t >= SWING_KEYS[i][1] and t <= SWING_KEYS[i + 1][1] then
			from, to = SWING_KEYS[i], SWING_KEYS[i + 1]
			break
		end
	end
	local k = math.clamp((t - from[1]) / math.max(0.01, to[1] - from[1]), 0, 1)
	local weight = math.clamp(math.min(t / 0.06, (SWING_SECONDS - t) / 0.12), 0, 1)

	for i, names in ARM_JOINTS do
		local part = character:FindFirstChild(names[1])
		local joint: any = part and part:FindFirstChild(names[2])
		if joint then
			local angle = from[i + 1] + (to[i + 1] - from[i + 1]) * k
			joint.Transform = if done then CFrame.identity
				else joint.Transform:Lerp(CFrame.Angles(math.rad(angle), 0, 0), weight)
		end
	end

	if not v.Struck and t >= IMPACT_AT then
		v.Struck = true
		strikeNow(v)
	end
	if done then v.SwingAt = nil end
end

--- A damage number popping out of the boss.
local function damageNumber(v: View, amount: number)
	local anchor = newPart(v.Folder, Vector3.one, CFrame.new(v.To + Vector3.new(math.random(-4, 4), 10, math.random(-4, 4))), RED)
	anchor.Transparency = 1
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromOffset(160, 50)
	board.AlwaysOnTop = true
	board.Parent = anchor
	local text = UIKit.label(board, "-" .. amount, 34, UIKit.Colors.Gold, UIKit.Theme.Font)
	text.Size = UDim2.fromScale(1, 1)
	text.TextXAlignment = Enum.TextXAlignment.Center
	UIKit.textStroke(text, 3)
	TweenService:Create(anchor, TweenInfo.new(0.7), { CFrame = anchor.CFrame + Vector3.new(0, 5, 0) }):Play()
	Debris:AddItem(anchor, 0.75)
end
local function buildGui(info: BossConfig.BossInfo): (ScreenGui, Frame, TextLabel, TextLabel, TextLabel, TextButton, TextButton)
	local gui = Instance.new("ScreenGui")
	gui.Name = "BossGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")

	local compact = UIKit.isCompact()
	local top = Instance.new("Frame")
	top.AnchorPoint = Vector2.new(0.5, 0)
	top.Position = UDim2.new(0.5, 0, 0, if compact then 44 else 70)
	top.Size = UDim2.fromOffset(if compact then 260 else 420, 52)
	top.BackgroundTransparency = 1
	top.Parent = gui
	local name = UIKit.label(top, "💀 " .. info.Name, 22, UIKit.Colors.Text, UIKit.Theme.Font)
	name.Size = UDim2.new(1, 0, 0, 24)
	name.TextXAlignment = Enum.TextXAlignment.Center
	UIKit.textStroke(name, 2)
	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(0, 28)
	back.Size = UDim2.new(1, 0, 0, 20)
	back.BackgroundColor3 = UIKit.Colors.Panel
	back.Parent = top
	UIKit.corner(back, 8)
	UIKit.stroke(back, UIKit.Theme.Outline, 3)
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundColor3 = RED
	bar.BorderSizePixel = 0
	bar.Parent = back
	UIKit.corner(bar, 8)
	local barText = UIKit.label(back, "", 14, UIKit.Colors.Text, UIKit.Theme.Font)
	barText.Size = UDim2.fromScale(1, 1)
	barText.TextXAlignment = Enum.TextXAlignment.Center
	barText.ZIndex = 3
	UIKit.textStroke(barText, 2)

	local hearts = UIKit.label(gui, "", 30, UIKit.Colors.Text, UIKit.Theme.Font)
	hearts.AnchorPoint = Vector2.new(0.5, 0)
	hearts.Position = UDim2.new(0.5, 0, 0, if compact then 98 else 124)
	hearts.Size = UDim2.fromOffset(200, 34)
	hearts.TextXAlignment = Enum.TextXAlignment.Center

	local message = UIKit.label(gui, "", if compact then 24 else 34, UIKit.Colors.Text, UIKit.Theme.Font)
	message.AnchorPoint = Vector2.new(0.5, 0.5)
	message.Position = UDim2.fromScale(0.5, 0.3)
	message.Size = UDim2.new(0.8, 0, 0, 44)
	message.TextXAlignment = Enum.TextXAlignment.Center
	UIKit.textStroke(message, 3)
	local scale = Instance.new("UIScale")
	scale.Parent = message

	local hit = UIKit.button(gui, "⛏️ HIT", UIKit.Colors.Gold)
	hit.TextSize = 24
	hit.AnchorPoint = Vector2.new(1, 1)
	hit.Position = UDim2.new(1, -26, 1, if compact then -130 else -170)
	hit.Size = UDim2.fromOffset(110, 90)
	UIKit.pressFeedback(hit)

	local leave = UIKit.button(gui, "LEAVE", UIKit.Colors.Disabled)
	leave.TextSize = 16
	leave.AnchorPoint = Vector2.new(0.5, 1)
	leave.Position = UDim2.new(0.5, 0, 1, -96)
	leave.Size = UDim2.fromOffset(100, 32)

	return gui, bar, barText, hearts, message, hit, leave
end

local function heartsText(n: number, total: number): string
	return string.rep("❤️", math.max(0, n)) .. string.rep("🖤", math.max(0, total - n))
end

local function start(payload: any)
	cleanup()
	local info = BossConfig.get(tostring(payload.BossID))
	if not info or typeof(payload.Center) ~= "Vector3" then return end

	local folder = Instance.new("Folder")
	folder.Name = "BossFightView"
	folder.Parent = workspace

	local gui, bar, barText, hearts, message, hit, leave = buildGui(info)
	barText.Text = string.format("%d / %d  ·  your hit: %d", info.Health, info.Health, tonumber(payload.Damage) or 0)
	hearts.Text = heartsText(tonumber(payload.Hearts) or info.Hearts, info.Hearts)

	local context = Instance.new("InputContext")
	context.Name = "BossFight"
	local action = Instance.new("InputAction")
	action.Name = "BossHit"
	action.Parent = context
	for _, key in { Enum.KeyCode.MouseLeftButton, Enum.KeyCode.F, Enum.KeyCode.ButtonX } do
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = action
	end
	local touch = Instance.new("InputBinding")
	touch.UIButton = hit
	touch.Parent = action
	action.Pressed:Connect(swing)
	context.Parent = gui

	local facing = Vector3.new(0, 0, 1) -- the player starts on the +Z side
	local v: View = {
		Info = info, Center = payload.Center, Folder = folder, Model = nil, Pieces = {},
		Facing = facing, TargetFacing = facing, Tired = false, RearUntil = 0,
		Position = payload.Center, From = payload.Center, To = payload.Center, MoveStart = 0, MoveSeconds = 1,
		Dashing = false, Stride = 0, Phase = 0, HurtAt = 0, SlamAt = 0, DiedAt = nil, Reach = {}, SwingAt = nil, Struck = false,
		Gui = gui, Bar = bar, BarText = barText, Hearts = hearts, Message = message, Context = context,
		Connections = {}, OldMinZoom = player.CameraMinZoomDistance, LastSwing = 0,
	}
	view = v
	leave.Activated:Connect(function() send("Leave") end)
	buildModel(v)
	table.insert(v.Connections, RunService.RenderStepped:Connect(function(delta)
		pose(v, delta)
	end))
	table.insert(v.Connections, RunService.PreSimulation:Connect(function()
		animateSwing(v)
	end))
	player.CameraMinZoomDistance = math.min(CAMERA_MIN_ZOOM, player.CameraMaxZoomDistance)
	say(v, "Dodge the red zones!", UIKit.Colors.Gold)
end

local function onFight(kind: string, payload: any)
	if typeof(payload) ~= "table" then return end
	if kind == "Start" then
		start(payload)
		return
	end
	local v = view
	if not v then return end
	if kind == "Attack" then
		onAttack(v, payload)
	elseif kind == "Move" then
		if typeof(payload.Position) ~= "Vector3" or typeof(payload.Dir) ~= "Vector3" then return end
		v.TargetFacing = payload.Dir
		moveBoss(v, payload.Position, tonumber(payload.Seconds) or 0.3, false)
	elseif kind == "Tired" then
		v.Tired = true
		showReach(v, payload.Position, payload.Dir)
		say(v, string.format("IT'S TIRED! Click to hit! (round %d/%d)", tonumber(payload.Round) or 1, tonumber(payload.Rounds) or 1),
			UIKit.Colors.Money)
	elseif kind == "Recover" then
		v.Tired = false
		showReach(v, nil, nil)
		say(v, "It's getting up...")
	elseif kind == "Damaged" then
		local share = math.clamp((tonumber(payload.Health) or 0) / v.Info.Health, 0, 1)
		TweenService:Create(v.Bar, TweenInfo.new(0.2), { Size = UDim2.fromScale(share, 1) }):Play()
		v.BarText.Text = string.format("%d / %d", tonumber(payload.Health) or 0, v.Info.Health)
		v.HurtAt = os.clock()
		damageNumber(v, tonumber(payload.Damage) or 0)
		shake(0.9)
		local flash = Instance.new("Highlight")
		flash.FillColor = Color3.new(1, 1, 1)
		flash.FillTransparency = 0.35
		flash.OutlineTransparency = 1
		flash.Parent = v.Model
		Debris:AddItem(flash, 0.12)
	elseif kind == "Hurt" then
		v.Hearts.Text = heartsText(tonumber(payload.Hearts) or 0, v.Info.Hearts)
		say(v, "Ouch!", RED)
	elseif kind == "End" then
		v.Tired = false
		if payload.Won then v.DiedAt = os.clock() end
		showReach(v, nil, nil)
		v.Context.Enabled = false
		if payload.Won then
			say(v, if payload.Rewarded then "VICTORY! You got the " .. v.Info.Name .. " Egg!" else "VICTORY!", UIKit.Colors.Gold)
			task.delay(3, function()
				if view == v then cleanup() end
			end)
		else
			say(v, if payload.Escaped then "It got away! AFK dig for more power"
				else string.format("Defeated... try again in %ds", tonumber(payload.RetrySeconds) or 30), RED)
			task.delay(1.5, function()
				if view == v then cleanup() end
			end)
		end
	end
end

--- The "⚔️ Dig Power" banner while the player is on the AFK dig spot (TrainingService).
local function watchTraining()
	local gui = Instance.new("ScreenGui")
	gui.Name = "DigPowerGui"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")
	local banner = UIKit.label(gui, "", 24, UIKit.Colors.Gold, UIKit.Theme.Font)
	banner.AnchorPoint = Vector2.new(0.5, 1)
	banner.Position = UDim2.new(0.5, 0, 1, -130)
	banner.Size = UDim2.fromOffset(420, 34)
	banner.TextXAlignment = Enum.TextXAlignment.Center
	UIKit.textStroke(banner, 3)
	local function refresh()
		local rate = tonumber(player:GetAttribute("DigRate")) or 0
		gui.Enabled = rate > 0
		banner.Text = string.format("⚔️ Dig Power %d  (+%d/s)", tonumber(player:GetAttribute("DigPower")) or 0, rate)
	end
	player:GetAttributeChangedSignal("DigRate"):Connect(refresh)
	player:GetAttributeChangedSignal("DigPower"):Connect(refresh)
	refresh()
end

function BossController.init()
	task.spawn(watchTraining)
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
		inputRemote = remotes:WaitForChild("BossInput", 10) :: RemoteEvent?
		local fight = remotes:WaitForChild("BossFight", 10) :: RemoteEvent?
		if fight then fight.OnClientEvent:Connect(onFight) end
	end)
	print("[BossController] Initialized.")
end

return BossController
