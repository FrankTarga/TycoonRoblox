--!strict
--[[
	CageDinoAnimator
	Basic life for the dinosaurs inside cages (client-side only, nothing replicates):
	each one stands still for a few seconds, looking around and swaying its tail, then
	walks to a random spot near its place in the cage, turning towards it, with its legs
	swinging and its body bobbing.

	Works on models tagged "CageDinosaur" by CageService (species models from
	ReplicatedStorage.Assets.Dinosaurs, see DinoModels). Attributes: Home (Vector3, the
	ground point of its slot) and Roam (studs it may wander from Home). Body parts are
	found by name: Head, Tail, Arms, *Leg* (the rest moves with the body). Each limb
	rotates around the point of it nearest to the body.
	Only dinosaurs within ANIMATE_DISTANCE of the camera are animated.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CageDinoAnimator = {}

local TAG = "CageDinosaur"
local ANIMATE_DISTANCE = 140
local WALK_SPEED = 2.4 -- studs per second
local TURN_SPEED = 3 -- radians per second

type Limb = {
	part: BasePart,
	rest: CFrame, -- relative to the model pivot at rest
	joint: Vector3, -- in pivot space
	kind: string, -- "Body" | "Head" | "Tail" | "Arms" | "LegA" | "LegB"
}

type Dino = {
	model: Model,
	limbs: { Limb },
	parts: { BasePart },
	home: Vector3,
	roam: number,
	position: Vector3,
	yaw: number,
	target: Vector3?,
	idleUntil: number,
	clock: number, -- walk cycle
	seed: number,
	lookYaw: number,
	footLift: number, -- pivot height above the floor (set by CageService)
	area: CFrame?, -- cage box; targets are kept within areaHalf of it
	areaHalf: Vector3?,
}

local dinos: { [Model]: Dino } = {}
local rng = Random.new()

--- Point of the part's (pivot-space) box nearest to `towards`.
local function nearestPoint(rest: CFrame, size: Vector3, towards: Vector3): Vector3
	local localTowards = rest:PointToObjectSpace(towards)
	local half = size / 2
	local clamped = Vector3.new(
		math.clamp(localTowards.X, -half.X, half.X),
		math.clamp(localTowards.Y, -half.Y, half.Y),
		math.clamp(localTowards.Z, -half.Z, half.Z)
	)
	return rest:PointToWorldSpace(clamped)
end

--- Which way a limb moves. Legs are split in two groups that swing in opposite phase:
--- bipeds left/right; quadrupeds diagonal pairs (front-left with back-right).
local function kindOf(name: string): string
	local n = string.lower(name)
	if string.find(n, "head") then
		return "Head"
	elseif string.find(n, "tail") then
		return "Tail"
	elseif string.find(n, "arm") then
		return "Arms"
	elseif string.find(n, "leg") then
		local left = string.find(n, "left") ~= nil
		local back = string.find(n, "back") ~= nil
		return if left ~= back then "LegA" else "LegB"
	end
	return "Body"
end

local function yawOf(cf: CFrame): number
	local look = cf.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function setup(model: Model)
	if dinos[model] then
		return
	end
	local home = model:GetAttribute("Home")
	local roam = model:GetAttribute("Roam")
	local pivot = model:GetPivot()
	if typeof(home) ~= "Vector3" then
		home = pivot.Position
	end
	local body = model.PrimaryPart
	local bodyCenter = if body then pivot:PointToObjectSpace(body.Position) else Vector3.new(0, 2, 0)

	local limbs: { Limb } = {}
	local parts: { BasePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local rest = pivot:ToObjectSpace(d.CFrame)
			local kind = if d == body then "Body" else kindOf(d.Name)
			table.insert(limbs, {
				part = d,
				rest = rest,
				joint = if kind == "Body" then Vector3.zero else nearestPoint(rest, d.Size, bodyCenter),
				kind = kind,
			})
			table.insert(parts, d)
		end
	end
	if #limbs == 0 then
		return
	end

	dinos[model] = {
		model = model,
		limbs = limbs,
		parts = parts,
		home = home :: Vector3,
		roam = if typeof(roam) == "number" then roam else 2.5,
		position = (home :: Vector3),
		yaw = yawOf(pivot),
		target = nil,
		idleUntil = os.clock() + rng:NextNumber(0.5, 3),
		clock = 0,
		seed = rng:NextNumber(0, 100),
		lookYaw = 0,
		footLift = if typeof(model:GetAttribute("FootLift")) == "number" then model:GetAttribute("FootLift") :: number else 0,
		area = if typeof(model:GetAttribute("AreaCFrame")) == "CFrame" then model:GetAttribute("AreaCFrame") :: CFrame else nil,
		areaHalf = if typeof(model:GetAttribute("AreaHalf")) == "Vector3" then model:GetAttribute("AreaHalf") :: Vector3 else nil,
	}
end

--- Keeps a point inside the cage area (minus the fence margin).
local function clampToArea(dino: Dino, point: Vector3): Vector3
	local area, half = dino.area, dino.areaHalf
	if not area or not half then
		return point
	end
	local rel = area:PointToObjectSpace(point)
	local clamped = Vector3.new(math.clamp(rel.X, -half.X, half.X), rel.Y, math.clamp(rel.Z, -half.Z, half.Z))
	local world = area:PointToWorldSpace(clamped)
	return Vector3.new(world.X, point.Y, world.Z)
end

local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Exclude
floorParams.IgnoreWater = true

--- Floor height under a point (skipping dinosaurs, characters and see-through or
--- non-solid parts), or nil if nothing solid is found.
local function floorAt(point: Vector3): number?
	local exclude: { Instance } = {}
	for model in dinos do
		table.insert(exclude, model)
	end
	for _, p in game:GetService("Players"):GetPlayers() do
		if p.Character then table.insert(exclude, p.Character) end
	end
	floorParams.FilterDescendantsInstances = exclude
	local origin = point + Vector3.new(0, 12, 0)
	for _ = 1, 5 do
		local hit = Workspace:Raycast(origin, Vector3.new(0, -40, 0), floorParams)
		if not hit then return nil end
		local inst = hit.Instance
		local solid = inst:IsA("Terrain") or (inst:IsA("BasePart") and inst.CanCollide and inst.Transparency < 0.9)
		if solid and hit.Normal.Y > 0.6 then
			return hit.Position.Y
		end
		table.insert(exclude, inst)
		floorParams.FilterDescendantsInstances = exclude
	end
	return nil
end

local function rotateAbout(joint: Vector3, rotation: CFrame): CFrame
	return CFrame.new(joint) * rotation * CFrame.new(-joint)
end

local function step(dino: Dino, dt: number, now: number)
	-- Behaviour: idle a while, then walk to a random point near home
	local walking = false
	if dino.target then
		local offset = dino.target - dino.position
		local flat = Vector3.new(offset.X, 0, offset.Z)
		if flat.Magnitude < 0.15 then
			dino.target = nil
			dino.idleUntil = now + rng:NextNumber(2, 5)
		else
			local desired = math.atan2(-flat.X, -flat.Z)
			local diff = (desired - dino.yaw + math.pi) % (2 * math.pi) - math.pi
			dino.yaw += math.clamp(diff, -TURN_SPEED * dt, TURN_SPEED * dt)
			if math.abs(diff) < 0.6 then
				walking = true
				local stepLength = math.min(WALK_SPEED * dt, flat.Magnitude)
				local remaining = flat.Magnitude
				dino.position += flat.Unit * stepLength
				-- follow the floor height towards the target's
				local y = dino.position.Y + (dino.target.Y - dino.position.Y) * math.clamp(stepLength / remaining, 0, 1)
				dino.position = Vector3.new(dino.position.X, y, dino.position.Z)
			end
		end
	elseif now >= dino.idleUntil then
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = dino.roam * math.sqrt(rng:NextNumber())
		local target = clampToArea(dino, dino.home + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius))
		-- stand on the floor there (pivot = floor + the lift CageService measured)
		local floor = floorAt(target)
		if floor then
			target = Vector3.new(target.X, floor + dino.footLift, target.Z)
		end
		dino.target = target
	end

	if walking then
		dino.clock += dt * 7
	else
		-- settle the legs back to rest
		dino.clock = dino.clock + (math.round(dino.clock / math.pi) * math.pi - dino.clock) * math.min(1, dt * 6)
	end
	local t = now + dino.seed
	local swing = math.sin(dino.clock)
	local bob = if walking then math.abs(math.sin(dino.clock)) * 0.12 else math.sin(t * 2) * 0.03
	-- idle head: slowly looks left and right
	local lookTarget = if walking then 0 else math.sin(t * 0.5) * 0.35 + math.sin(t * 1.3) * 0.1
	dino.lookYaw += (lookTarget - dino.lookYaw) * math.min(1, dt * 3)

	local pivot = CFrame.new(dino.position) * CFrame.Angles(0, dino.yaw, 0) * CFrame.new(0, bob, 0)
	local cframes = table.create(#dino.limbs)
	for i, limb in dino.limbs do
		local anim: CFrame
		if limb.kind == "LegA" then
			anim = rotateAbout(limb.joint, CFrame.Angles(swing * 0.45, 0, 0))
		elseif limb.kind == "LegB" then
			anim = rotateAbout(limb.joint, CFrame.Angles(-swing * 0.45, 0, 0))
		elseif limb.kind == "Arms" then
			anim = rotateAbout(limb.joint, CFrame.Angles(math.sin(t * 3) * 0.12 + swing * 0.15, 0, 0))
		elseif limb.kind == "Tail" then
			local sway = math.sin(t * (if walking then 5 else 1.6)) * (if walking then 0.2 else 0.12)
			anim = rotateAbout(limb.joint, CFrame.Angles(math.sin(t * 1.1) * 0.04, sway, 0))
		elseif limb.kind == "Head" then
			anim = rotateAbout(limb.joint, CFrame.Angles(math.sin(t * 2.2) * 0.05 + (if walking then swing * 0.05 else 0), dino.lookYaw, 0))
		else
			anim = CFrame.identity
		end
		cframes[i] = pivot * anim * limb.rest
	end
	Workspace:BulkMoveTo(dino.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

function CageDinoAnimator.init()
	local function added(instance: Instance)
		if instance:IsA("Model") then
			-- wait a frame so all of the model's parts have arrived
			task.defer(setup, instance)
		end
	end
	for _, instance in CollectionService:GetTagged(TAG) do
		added(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(added)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(instance)
		dinos[instance :: Model] = nil
	end)

	RunService.RenderStepped:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local eye = camera.CFrame.Position
		local now = os.clock()
		dt = math.min(dt, 0.1)
		for model, dino in dinos do
			if not model.Parent then
				dinos[model] = nil
			elseif (dino.position - eye).Magnitude < ANIMATE_DISTANCE then
				step(dino, dt, now)
			end
		end
	end)
end

return CageDinoAnimator
