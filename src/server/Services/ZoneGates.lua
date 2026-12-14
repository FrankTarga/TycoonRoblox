--!strict
--[[
	ZoneGates
	The toy-brick barriers of the locked areas (ZoneAreaConfig), built at server start by
	UnlockService: a brick palisade and a padlocked gate under the arch of the map.
	Parts marked with the attribute "Solid" are invisible colliders; the client
	(ZoneBarrierController) makes them solid only for players who have not unlocked the
	zone, and hides everything for those who have. Nothing collides on the server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ZoneAreaConfig = require(ReplicatedStorage.Configurations.ZoneAreaConfig)

local ZoneGates = {}

-- collision height: far above a jump from anything next to the wall (the arch's sign
-- and lintel, 11 studs up, were a step over a lower one)
local WALL_HEIGHT = 30
local BRICK = 5        -- length of a wall brick

-- brick shades (three per theme, like the brick island's palette) and the accent
local THEMES: { [string]: { Shades: { Color3 }, Post: Color3, Accent: Color3, Glow: boolean? } } = {
	DESERT_CANYON = { Shades = { Color3.fromRGB(226, 164, 92), Color3.fromRGB(208, 142, 76), Color3.fromRGB(240, 184, 112) }, Post = Color3.fromRGB(150, 92, 52), Accent = Color3.fromRGB(255, 170, 70) },
	FROZEN_TUNDRA = { Shades = { Color3.fromRGB(176, 222, 246), Color3.fromRGB(146, 200, 236), Color3.fromRGB(232, 244, 252) }, Post = Color3.fromRGB(84, 132, 180), Accent = Color3.fromRGB(120, 210, 255) },
	VOLCANIC_RIDGE = { Shades = { Color3.fromRGB(74, 66, 70), Color3.fromRGB(58, 50, 54), Color3.fromRGB(94, 82, 84) }, Post = Color3.fromRGB(40, 34, 36), Accent = Color3.fromRGB(255, 100, 45), Glow = true },
	CORAL_LAGOON = { Shades = { Color3.fromRGB(240, 134, 122), Color3.fromRGB(222, 108, 104), Color3.fromRGB(250, 164, 146) }, Post = Color3.fromRGB(40, 150, 160), Accent = Color3.fromRGB(60, 210, 220) },
	SKYREACH_CLIFFS = { Shades = { Color3.fromRGB(228, 234, 244), Color3.fromRGB(196, 208, 228), Color3.fromRGB(246, 248, 252) }, Post = Color3.fromRGB(104, 128, 166), Accent = Color3.fromRGB(150, 200, 255), Glow = true },
	ABYSSAL_TRENCH = { Shades = { Color3.fromRGB(62, 86, 160), Color3.fromRGB(46, 66, 132), Color3.fromRGB(82, 110, 188) }, Post = Color3.fromRGB(28, 40, 88), Accent = Color3.fromRGB(90, 150, 255), Glow = true },
	LEVIATHANS_REACH = { Shades = { Color3.fromRGB(44, 150, 138), Color3.fromRGB(34, 122, 118), Color3.fromRGB(62, 176, 156) }, Post = Color3.fromRGB(228, 218, 190), Accent = Color3.fromRGB(70, 230, 190), Glow = true },
}

local GOLD = Color3.fromRGB(255, 200, 50)

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false -- only matters while not solid: clicks pass an open barrier
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- a toy-brick stud standing on top of the point `cf`
local function stud(parent: Instance, cf: CFrame, color: Color3)
	local s = part(parent, "Stud", Vector3.new(0.35, 0.9, 0.9), cf * CFrame.new(0, 0.17, 0) * CFrame.Angles(0, 0, math.pi / 2), color)
	s.Shape = Enum.PartType.Cylinder
	s.CastShadow = false
end

local function collider(parent: Instance, width: number, cf: CFrame)
	local c = part(parent, "Collider", Vector3.new(width, WALL_HEIGHT, 1), cf * CFrame.new(0, WALL_HEIGHT / 2 - 0.5, 0), Color3.new(1, 1, 1))
	c.Transparency = 1
	c:SetAttribute("Solid", true)
end

local function post(parent: Instance, at: Vector3, height: number, theme)
	part(parent, "Post", Vector3.new(1.6, height, 1.6), CFrame.new(at + Vector3.new(0, height / 2 - 0.4, 0)), theme.Post)
	local cap = part(parent, "Cap", Vector3.new(1.9, 0.6, 1.9), CFrame.new(at + Vector3.new(0, height - 0.1, 0)), theme.Accent,
		if theme.Glow then Enum.Material.Neon else nil)
	stud(parent, cap.CFrame * CFrame.new(0, 0.3, 0), theme.Accent)
end

--- Brick palisade through `points` (each on the ground): four courses of bricks with
--- studs, posts, a rail on top and an invisible collider per stretch.
local function wallThrough(parent: Instance, points: { Vector3 }, theme)
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local along = (b - a) * Vector3.new(1, 0, 1)
		local length = along.Magnitude
		if length < 0.2 then continue end
		local y = math.min(a.Y, b.Y)
		local mid = Vector3.new((a.X + b.X) / 2, y, (a.Z + b.Z) / 2)
		local cf = CFrame.lookAt(mid, mid + Vector3.new(-along.Z, 0, along.X))
		local function shadeOf(course: number): Color3
			return theme.Shades[((i + course) % 3) + 1]
		end
		part(parent, "Brick", Vector3.new(length + 0.15, 2.4, 1.4), cf * CFrame.new(0, 0.8, 0), shadeOf(0))
		local top
		for course = 1, 3 do
			-- every other course a little shorter, so the joints read as bricks
			top = part(parent, "Brick", Vector3.new(length + (if course % 2 == 1 then -0.1 else 0.15), 2, 1.4),
				cf * CFrame.new(0, 1 + course * 2, 0), shadeOf(course))
		end
		for _, side in { -0.25, 0.25 } do
			stud(parent, top.CFrame * CFrame.new(length * side, 1, 0), top.Color)
		end
		part(parent, "Rail", Vector3.new(length + 0.15, 0.8, 0.8), cf * CFrame.new(0, 9.8, 0), shadeOf(0))
		collider(parent, length + 0.4, cf)
		if i % 2 == 1 and i > 1 then
			post(parent, Vector3.new(a.X, y, a.Z), 11.4, theme)
		end
	end
end

--- The padlocked gate under the arch; `cf` on the ground at its centre, looking the way
--- a player walks in (so +Z is the side they come from).
local function gate(parent: Instance, cf: CFrame, theme)
	local width = ZoneAreaConfig.ArchHalfWidth * 2
	for i = -2, 2 do
		local bar = part(parent, "Bar", Vector3.new(0.7, 7, 0.7), cf * CFrame.new(i * 1.55, 3.4, 0), theme.Post)
		stud(parent, bar.CFrame * CFrame.new(0, 3.5, 0), theme.Accent)
	end
	for i, y in { 1.6, 5.4 } do
		part(parent, "Beam", Vector3.new(width - 1.2, 1, 1), cf * CFrame.new(0, y, 0), theme.Shades[i])
	end
	-- the padlock, on the side the player comes from
	local front = cf * CFrame.new(0, 3.3, 0.75)
	part(parent, "LockBody", Vector3.new(2.4, 1.9, 0.7), front, GOLD)
	for _, x in { -0.75, 0.75 } do
		part(parent, "Shackle", Vector3.new(0.4, 1.2, 0.4), front * CFrame.new(x, 1.4, 0), Color3.fromRGB(200, 204, 214))
	end
	part(parent, "Shackle", Vector3.new(1.9, 0.4, 0.4), front * CFrame.new(0, 2.1, 0), Color3.fromRGB(200, 204, 214))
	part(parent, "Keyhole", Vector3.new(0.4, 0.8, 0.1), front * CFrame.new(0, -0.1, 0.38), Color3.fromRGB(60, 44, 20))
	for _, x in { -0.7, 0.7 } do
		stud(parent, front * CFrame.new(x, 0.95, 0), GOLD)
	end
	collider(parent, width, cf)
end

local function groundParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local include: { Instance } = { workspace.Terrain }
	for _, name in { "Island1Collision", "IslandCollision" } do
		local found = workspace:FindFirstChild(name, true)
		if found then table.insert(include, found) end
	end
	params.FilterDescendantsInstances = include
	return params
end

--- Ground height near `at`, or nil over the water (or nothing).
local function groundAt(params: RaycastParams, at: Vector3): number?
	local hit = workspace:Raycast(Vector3.new(at.X, 20, at.Z), Vector3.new(0, -60, 0), params)
	if not hit or hit.Material == Enum.Material.Water or hit.Position.Y < -6 then
		return nil
	end
	return hit.Position.Y
end

--- Fills `wall` (a Model) with the barrier of the zone's area. Returns the CFrame for
--- the unlock console (on the ground beside the gate, its front towards the player),
--- or nil when the zone has no area.
function ZoneGates.build(wall: Instance, zoneId: string): CFrame?
	local area = ZoneAreaConfig.Areas[zoneId]
	local theme = THEMES[zoneId]
	if not area or not theme then return nil end
	local params = groundParams()
	local half = ZoneAreaConfig.ArchHalfWidth
	local gateY = groundAt(params, area.Gate) or 0
	local origin = area.Gate + Vector3.new(0, gateY, 0)
	local cf = CFrame.lookAt(origin, origin + area.Into)
	local right = cf.RightVector
	gate(wall, cf, theme)

	local function onGround(at: Vector3): Vector3
		return Vector3.new(at.X, groundAt(params, at) or gateY, at.Z)
	end
	local pillarRight = area.Gate + right * half
	local pillarLeft = area.Gate - right * half
	post(wall, onGround(pillarRight), 9.4, theme) -- under the arch's lintel
	post(wall, onGround(pillarLeft), 9.4, theme)

	local center = area.Center
	if center then
		-- World 1: from one pillar all the way round the dig site to the other
		local function polar(p: Vector3): (number, number)
			local d = p - center
			return math.atan2(d.Z, d.X), d.Magnitude
		end
		local fromAngle, fromRadius = polar(pillarRight)
		local toAngle, toRadius = polar(pillarLeft)
		local sweep = (toAngle - fromAngle) % (math.pi * 2)
		if sweep < math.pi then sweep -= math.pi * 2 end -- the long way round
		local steps = math.ceil(math.abs(sweep) * fromRadius / BRICK)
		local points = {}
		for i = 0, steps do
			local t = i / steps
			local angle = fromAngle + sweep * t
			local radius = fromRadius + (toRadius - fromRadius) * t
			table.insert(points, onGround(center + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)))
		end
		wallThrough(wall, points, theme)
	else
		-- World 2: straight out from each pillar, to the bridge's rail or to the shore
		for _, sign in { -1, 1 } do
			local start = area.Gate + right * (half * sign)
			local points = { onGround(start) }
			local bridge = area.BridgeHalfWidth
			if bridge then
				local finish = area.Gate + right * (bridge * sign)
				table.insert(points, Vector3.new(finish.X, gateY, finish.Z))
			else
				for i = 1, 14 do
					local at = start + right * (sign * BRICK * i)
					local y = groundAt(params, at)
					if not y then break end
					table.insert(points, Vector3.new(at.X, y, at.Z))
				end
				post(wall, points[#points], 11.4, theme)
			end
			wallThrough(wall, points, theme)
		end
	end

	-- the console stands beside the gate, on the side the player comes from
	local side = if area.BridgeHalfWidth then 5 else 8
	local at = area.Gate - area.Into * 3 + right * side
	local y = groundAt(params, at) or gateY
	local position = Vector3.new(at.X, y, at.Z)
	return CFrame.lookAt(position, position - area.Into)
end

return ZoneGates
