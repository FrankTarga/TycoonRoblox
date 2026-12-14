--!strict
--[[
	DigAnimator
	The digging motion, computed every frame for every character that holds a "DigShovel"
	(DiggingService welds it to the HumanoidRootPart while its owner holds a dig prompt).

	The shovel follows a scoop loop (plunge, lever, lift, toss), the arms are solved so
	both hands stay on the shaft, the torso leans with it and the knees bend with the feet
	planted. Each client poses the characters it sees (joint Transforms do not replicate),
	for any body scale.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local DigAnimator = {}

local SHOVEL_NAME = "DigShovel"
local BLEND_SECONDS = 0.18

-- One key of the loop, in the root's space (-Z forward). Tip = the blade's point (y above
-- the ground), Dir = from the tip up the shaft, Roll = blade turned to dump the dirt,
-- Lean / Yaw = torso in degrees, Crouch in studs, Time = seconds to reach the next key.
type Key = { Tip: Vector3, Dir: Vector3, Roll: number, Lean: number, Yaw: number, Crouch: number, Time: number }

local KEYS: { Key } = {
	-- raised, ready to plunge
	{ Tip = Vector3.new(0.3, 1.2, -2.2), Dir = Vector3.new(0, 0.82, 0.57), Roll = 0, Lean = 20, Yaw = 0, Crouch = 0.2, Time = 0.2 },
	-- blade in the dirt
	{ Tip = Vector3.new(0.3, -0.25, -2.5), Dir = Vector3.new(0, 0.86, 0.5), Roll = 0, Lean = 36, Yaw = 0, Crouch = 0.6, Time = 0.22 },
	-- levering the handle down
	{ Tip = Vector3.new(0.4, 0.15, -2.8), Dir = Vector3.new(0, 0.6, 0.8), Roll = 0, Lean = 34, Yaw = 0, Crouch = 0.6, Time = 0.24 },
	-- lifting the dirt
	{ Tip = Vector3.new(0.8, 1.4, -2.6), Dir = Vector3.new(-0.2, 0.45, 0.87), Roll = 0, Lean = 20, Yaw = -10, Crouch = 0.3, Time = 0.2 },
	-- tossing it to the side
	{ Tip = Vector3.new(2.0, 2.0, -2.0), Dir = Vector3.new(-0.62, 0.2, 0.76), Roll = -80, Lean = 14, Yaw = -28, Crouch = 0.2, Time = 0.34 },
}
local PLUNGE_KEY, TOSS_KEY = 2, 5

local LOOP = 0
for _, key in KEYS do
	LOOP += key.Time
end

type Joint = { Instance: any, A0: CFrame, A1: CFrame }
type Limb = { Root: Joint, Mid: Joint, End: Joint }
type Digger = {
	Character: Model,
	Root: BasePart,
	Shovel: Model,
	Weld: Weld,
	Length: number,
	Ground: number, -- y of the ground in root space
	Hip: Joint,
	Waist: Joint,
	Arms: { Limb }, -- right, left
	Legs: { Limb }, -- right, left
	Feet: { CFrame }, -- where the ankles stay, in root space
	Dirt: ParticleEmitter,
	DirtPoint: Attachment,
	Time: number,
	LastKey: number,
}

local diggers: { [Model]: Digger } = {}

local function joint(character: Model, partName: string, jointName: string): Joint?
	local part = character:FindFirstChild(partName)
	local j: any = part and part:FindFirstChild(jointName)
	if not j then return nil end
	if j:IsA("Motor6D") then
		return { Instance = j, A0 = j.C0, A1 = j.C1 }
	elseif j:IsA("AnimationConstraint") and j.Attachment0 and j.Attachment1 then
		return { Instance = j, A0 = j.Attachment0.CFrame, A1 = j.Attachment1.CFrame }
	end
	return nil
end

local function limb(character: Model, side: string, names: { { string } }): Limb?
	local a = joint(character, side .. names[1][1], side .. names[1][2])
	local b = joint(character, side .. names[2][1], side .. names[2][2])
	local c = joint(character, side .. names[3][1], side .. names[3][2])
	if a and b and c then
		return { Root = a, Mid = b, End = c }
	end
	return nil
end

local ARM = { { "UpperArm", "Shoulder" }, { "LowerArm", "Elbow" }, { "Hand", "Wrist" } }
local LEG = { { "UpperLeg", "Hip" }, { "LowerLeg", "Knee" }, { "Foot", "Ankle" } }

--- Rotation that turns unit vector `a` into unit vector `b`.
local function between(a: Vector3, b: Vector3): CFrame
	local axis = a:Cross(b)
	local dot = math.clamp(a:Dot(b), -1, 1)
	if axis.Magnitude < 1e-5 then
		return if dot > 0 then CFrame.identity else CFrame.fromAxisAngle(Vector3.xAxis, math.pi)
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

local function set(j: Joint, transform: CFrame, weight: number)
	j.Instance.Transform = j.Instance.Transform:Lerp(transform, weight)
end

--- Two-bone IK. `frame` = world CFrame of the limb's root joint on its parent part,
--- `effector` = the point to place, in the end joint's frame, `target` in world space,
--- `pole` = where the elbow / knee should point. `sign` = bend direction (+1 elbow,
--- -1 knee). Returns the two rotations.
local function solve(l: Limb, frame: CFrame, effector: CFrame, target: Vector3, pole: Vector3, sign: number): (CFrame, CFrame)
	local upper = (l.Root.A1:Inverse() * l.Mid.A0).Position
	local toEnd = l.Mid.A1:Inverse() * l.End.A0 * effector
	local lower = toEnd.Position
	local wanted = (target - frame.Position).Magnitude

	-- bend the middle joint until the end is as far from the root as the target
	local low, high = 0, 2.6
	for _ = 1, 14 do
		local mid = (low + high) / 2
		if (upper + CFrame.Angles(sign * mid, 0, 0) * lower).Magnitude > wanted then
			low = mid
		else
			high = mid
		end
	end
	local bend = CFrame.Angles(sign * low, 0, 0)
	local reach = upper + bend * lower

	local direction = frame:VectorToObjectSpace(target - frame.Position).Unit
	local swing = between(reach.Unit, direction)
	-- turn around the root-to-target line so the elbow / knee faces the pole
	local elbow = swing * upper
	local towards = frame:VectorToObjectSpace(pole)
	local a = elbow - direction * elbow:Dot(direction)
	local b = towards - direction * towards:Dot(direction)
	local twist = CFrame.identity
	if a.Magnitude > 1e-4 and b.Magnitude > 1e-4 then
		a, b = a.Unit, b.Unit
		twist = CFrame.fromAxisAngle(direction, math.atan2(direction:Dot(a:Cross(b)), a:Dot(b)))
	end
	return twist * swing, bend
end

--- The pose `t` seconds into the loop.
local function sample(t: number): (Key, number)
	t %= LOOP
	for i, key in KEYS do
		if t <= key.Time then
			local nextKey = KEYS[i % #KEYS + 1]
			local k = t / key.Time
			k = if i == 1 then k * k else k * k * (3 - 2 * k) -- the plunge speeds up
			return {
				Tip = key.Tip:Lerp(nextKey.Tip, k),
				Dir = key.Dir:Lerp(nextKey.Dir, k).Unit,
				Roll = key.Roll + (nextKey.Roll - key.Roll) * k,
				Lean = key.Lean + (nextKey.Lean - key.Lean) * k,
				Yaw = key.Yaw + (nextKey.Yaw - key.Yaw) * k,
				Crouch = key.Crouch + (nextKey.Crouch - key.Crouch) * k,
				Time = key.Time,
			}, i
		end
		t -= key.Time
	end
	return KEYS[1], 1
end

local function pose(d: Digger, dt: number)
	d.Time += dt
	local key, index = sample(d.Time)
	local weight = math.clamp(d.Time / BLEND_SECONDS, 0, 1)
	local root = d.Root.CFrame

	-- the shovel
	local tip = Vector3.new(key.Tip.X, d.Ground + key.Tip.Y, key.Tip.Z)
	local up = key.Dir.Unit
	local right = (Vector3.xAxis - up * up.X).Unit
	local shovel = CFrame.fromMatrix(tip + up * (d.Length / 2), right, up)
	d.Weld.C0 = shovel * CFrame.Angles(0, math.rad(key.Roll), 0)

	-- torso: crouch, lean and turn, shared by hips and waist
	local lean, yaw = math.rad(key.Lean), math.rad(key.Yaw)
	local hip = CFrame.new(0, -key.Crouch, 0) * CFrame.Angles(-lean * 0.4, yaw * 0.4, 0)
	local waist = CFrame.Angles(-lean * 0.6, yaw * 0.6, 0)
	set(d.Hip, hip, weight)
	set(d.Waist, waist, weight)
	local lower = root * d.Hip.A0 * d.Hip.Instance.Transform * d.Hip.A1:Inverse()
	local upper = lower * d.Waist.A0 * d.Waist.Instance.Transform * d.Waist.A1:Inverse()

	-- hands: right on the top grip, left halfway down the shaft
	local grips = {
		root:PointToWorldSpace(tip + up * (d.Length - 0.25)),
		root:PointToWorldSpace(tip + up * (d.Length * 0.52)),
	}
	for i, arm in d.Arms do
		local side = if i == 1 then 1 else -1
		local frame = upper * arm.Root.A0
		local effector = arm.End.A1:Inverse() -- the middle of the hand
		local swing, bend = solve(arm, frame, effector, grips[i], root:VectorToWorldSpace(Vector3.new(side, -0.5, 0.6)), 1)
		set(arm.Root, swing, weight)
		set(arm.Mid, bend, weight)
		set(arm.End, CFrame.identity, weight)
	end

	-- feet stay where they stood; the knees take the crouch
	for i, leg in d.Legs do
		local frame = lower * leg.Root.A0
		local ankle = root * d.Feet[i]
		local swing, bend = solve(leg, frame, CFrame.identity, ankle.Position, root.LookVector, -1)
		set(leg.Root, swing, weight)
		set(leg.Mid, bend, weight)
		-- keep the sole flat
		local thigh = frame * swing * leg.Root.A1:Inverse()
		local shin = thigh * leg.Mid.A0 * bend * leg.Mid.A1:Inverse()
		local atAnkle = shin * leg.End.A0
		set(leg.End, atAnkle.Rotation:Inverse() * ankle.Rotation, weight)
	end

	-- dirt: a puff when the blade goes in, a throw at the toss
	d.DirtPoint.WorldPosition = root:PointToWorldSpace(tip + up * 0.3)
	if index ~= d.LastKey then
		d.LastKey = index
		if index == PLUNGE_KEY then
			d.Dirt:Emit(5)
		elseif index == TOSS_KEY then
			d.Dirt:Emit(14)
		end
	end
end

local function dirtEmitter(root: BasePart): (ParticleEmitter, Attachment)
	local point = Instance.new("Attachment")
	point.Name = "DigDirt"
	point.Parent = root
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(Color3.fromRGB(126, 92, 60), Color3.fromRGB(170, 130, 88))
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.12) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.8, 0), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.4, 0.7)
	e.Speed = NumberRange.new(5, 10)
	e.SpreadAngle = Vector2.new(35, 35)
	e.Acceleration = Vector3.new(0, -40, 0)
	e.EmissionDirection = Enum.NormalId.Top
	e.Rotation = NumberRange.new(0, 360)
	e.Rate = 0
	e.Parent = point
	return e, point
end

local function stop(character: Model)
	local d = diggers[character]
	if not d then return end
	diggers[character] = nil
	-- joints no running animation keys would keep the last digging pose
	for _, limbs in { d.Arms, d.Legs } do
		for _, l in limbs do
			l.Root.Instance.Transform = CFrame.identity
			l.Mid.Instance.Transform = CFrame.identity
			l.End.Instance.Transform = CFrame.identity
		end
	end
	d.Hip.Instance.Transform = CFrame.identity
	d.Waist.Instance.Transform = CFrame.identity
	local point = d.DirtPoint
	d.Dirt.Enabled = false
	task.delay(0.8, function() point:Destroy() end)
end

local function start(character: Model, shovel: Instance)
	if not shovel:IsA("Model") then return end
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local handle = shovel:WaitForChild("Handle", 2) :: BasePart?
	if not root or not humanoid or not handle then return end
	local weld = handle:WaitForChild("Weld", 2) :: Weld?
	if not weld or weld.Part0 ~= root or shovel.Parent ~= character then return end -- R6 keeps it in the hand

	local hip = joint(character, "LowerTorso", "Root")
	local waist = joint(character, "UpperTorso", "Waist")
	local rightArm, leftArm = limb(character, "Right", ARM), limb(character, "Left", ARM)
	local rightLeg, leftLeg = limb(character, "Right", LEG), limb(character, "Left", LEG)
	if not (hip and waist and rightArm and leftArm and rightLeg and leftLeg) then return end

	-- where each ankle stands with the body at rest
	local lower = hip.A0 * hip.A1:Inverse()
	local feet = {}
	for i, leg in { rightLeg, leftLeg } do
		feet[i] = lower * leg.Root.A0 * leg.Root.A1:Inverse() * leg.Mid.A0 * leg.Mid.A1:Inverse() * leg.End.A0
	end

	stop(character)
	local dirt, point = dirtEmitter(root)
	diggers[character] = {
		Character = character,
		Root = root,
		Shovel = shovel,
		Weld = weld,
		Length = handle.Size.Y,
		Ground = -(humanoid.HipHeight + root.Size.Y / 2),
		Hip = hip,
		Waist = waist,
		Arms = { rightArm, leftArm },
		Legs = { rightLeg, leftLeg },
		Feet = feet,
		Dirt = dirt,
		DirtPoint = point,
		Time = 0,
		LastKey = 0,
	}
end

local function watch(character: Model)
	character.ChildAdded:Connect(function(child)
		if child.Name == SHOVEL_NAME then
			task.spawn(start, character, child)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		local d = diggers[character]
		if d and d.Shovel == child then
			stop(character)
		end
	end)
	local held = character:FindFirstChild(SHOVEL_NAME)
	if held then task.spawn(start, character, held) end
end

function DigAnimator.init()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(watch)
		if player.Character then watch(player.Character) end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end

	-- after the Animator has written this frame's pose, so ours wins
	RunService.PreSimulation:Connect(function(dt: number)
		for character, d in diggers do
			if not character.Parent or d.Shovel.Parent ~= character then
				stop(character)
			else
				pose(d, dt)
			end
		end
	end)
end

return DigAnimator
