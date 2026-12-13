--!nocheck
--[[
	MapBuild.Zones — moves the 4 excavation spots to the new layout and dresses each zone.

	The spots stay direct children of Workspace.DigZones with their ZoneID, tag and sign;
	they are only moved (PivotTo). The old square DigPit and its border were removed
	(Zones.clearPits); digging happens only on the 5–8 DirtMound_* models that
	Zones.buildMounds() scatters inside each spot. All dressing goes to Workspace.Map.Zones, never
	into DigZones (every DigZones child is treated as a dig spot). TravelService places the
	PlotPortal and the arrival point relative to BeginnerExcavationSpot, so they follow it.
	Edit-time only; see Kit.lua for how to run it.
]]

local Kit = require(script.Parent.Kit)
local C = Kit.Colors
local Mat = Enum.Material

local Zones = {}

local function ground(p: Vector3): Vector3
	return Vector3.new(p.X, 0, p.Z)
end

--- Arch across a path, `dir` = direction of travel into the zone.
local function gate(parent, pos: Vector3, dir: Vector3, text: string, color: Color3, material: Enum.Material, glow: Color3?)
	local cf = CFrame.lookAt(pos, pos + dir)
	local arch = Kit.arch(parent, cf, 9, text, color, material)
	if glow then
		for _, sx in { -1, 1 } do
			local crack = Kit.part(arch, "Glow", Vector3.new(0.3, 7, 0.3), cf * CFrame.new(sx * 4.5, 4.5, -0.75), glow, Mat.Neon, { CanCollide = false })
			Kit.light(crack, glow, 10, 1)
		end
	end
	return arch
end

--- Decorative dig pit with bones half buried (no prompt).
local function bonePit(parent, pos: Vector3, rng: Random, canopyColor: Color3?)
	local m = Instance.new("Model")
	m.Name = "FossilPit"
	Kit.part(m, "PitFloor", Vector3.new(8, 0.3, 6), CFrame.new(pos + Vector3.new(0, 0.1, 0)), Color3.fromRGB(130, 98, 66), Mat.Mud)
	for _, e in { { 0, 3.2, 8.6, 0.6 }, { 0, -3.2, 8.6, 0.6 }, { 4.3, 0, 0.6, 6.4 }, { -4.3, 0, 0.6, 6.4 } } do
		Kit.part(m, "Plank", Vector3.new(e[3], 0.7, e[4]), CFrame.new(pos + Vector3.new(e[1], 0.35, e[2])), C.Wood, Mat.WoodPlanks)
	end
	for i = 1, 4 do
		local a = pos + Vector3.new(rng:NextNumber(-3, 3), 0.35, rng:NextNumber(-2, 2))
		Kit.bone(m, a, a + Vector3.new(rng:NextNumber(-2, 2), 0.1, rng:NextNumber(-1.5, 1.5)), 0.35)
	end
	Kit.part(m, "Skull", Vector3.new(1.4, 1, 2), CFrame.new(pos + Vector3.new(2, 0.6, -1)) * CFrame.Angles(0, 0.6, 0.2), C.Bone)
	if canopyColor then
		Kit.canopy(m, CFrame.new(pos), Vector3.new(9, 6, 7), canopyColor)
	end
	-- string grid on pegs
	for _, x in { -3, 0, 3 } do
		Kit.part(m, "String", Vector3.new(0.08, 0.08, 6), CFrame.new(pos + Vector3.new(x, 0.9, 0)), Color3.fromRGB(240, 240, 240), Mat.SmoothPlastic, { CanCollide = false })
	end
	m.Parent = parent
	return m
end

local function jeep(parent, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "ExpeditionJeep"
	local body = Color3.fromRGB(196, 176, 120)
	Kit.part(m, "Chassis", Vector3.new(5, 1.4, 9), cf * CFrame.new(0, 1.8, 0), body, Mat.Metal)
	Kit.part(m, "Hood", Vector3.new(4.8, 1, 3.2), cf * CFrame.new(0, 3, -2.8), body, Mat.Metal)
	Kit.part(m, "Windshield", Vector3.new(4.6, 1.8, 0.2), cf * CFrame.new(0, 3.9, -1.1), Color3.fromRGB(170, 210, 230), Mat.Glass, { Transparency = 0.4 })
	Kit.part(m, "Bed", Vector3.new(5, 1, 4), cf * CFrame.new(0, 3, 2.4), Color3.fromRGB(150, 130, 90), Mat.Metal)
	Kit.crate(m, cf * CFrame.new(-1, 3.5, 2.4), 1.8)
	Kit.crate(m, cf * CFrame.new(1.2, 3.5, 2.8) * CFrame.Angles(0, 0.3, 0), 1.5)
	for _, sx in { -1, 1 } do
		for _, sz in { -2.8, 2.8 } do
			Kit.part(m, "Wheel", Vector3.new(1, 2.4, 2.4), cf * CFrame.new(sx * 2.6, 1.2, sz), Color3.fromRGB(30, 30, 32), Mat.SmoothPlastic, { Shape = Enum.PartType.Cylinder })
		end
	end
	local lamp = Kit.part(m, "Headlight", Vector3.new(0.6, 0.6, 0.2), cf * CFrame.new(1.6, 2.4, -4.55), Color3.fromRGB(255, 240, 200), Mat.Neon)
	Kit.part(m, "Headlight", Vector3.new(0.6, 0.6, 0.2), cf * CFrame.new(-1.6, 2.4, -4.55), Color3.fromRGB(255, 240, 200), Mat.Neon)
	m.Parent = parent
	return m
end

local function wheelbarrow(parent, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "Wheelbarrow"
	Kit.part(m, "Tray", Vector3.new(2.4, 1, 3), cf * CFrame.new(0, 1.4, 0), Color3.fromRGB(60, 110, 160), Mat.Metal)
	Kit.part(m, "Dirt", Vector3.new(2.1, 0.3, 2.6), cf * CFrame.new(0, 1.95, 0), Color3.fromRGB(130, 98, 66), Mat.Ground)
	Kit.part(m, "Wheel", Vector3.new(0.5, 1.4, 1.4), cf * CFrame.new(0, 0.7, -1.8), Color3.fromRGB(30, 30, 32), Mat.SmoothPlastic, { Shape = Enum.PartType.Cylinder })
	for _, sx in { -0.9, 0.9 } do
		Kit.part(m, "Handle", Vector3.new(0.25, 0.25, 3), cf * CFrame.new(sx, 1.3, 2.2) * CFrame.Angles(math.rad(12), 0, 0), C.WoodDark, Mat.Wood)
	end
	m.Parent = parent
end

local function smoke(part: BasePart, color: Color3, rate: number, size: number)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Smoke"
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(color)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.5), NumberSequenceKeypoint.new(1, size * 2) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(3, 5)
	e.Rate = rate
	e.Speed = NumberRange.new(2, 4)
	e.SpreadAngle = Vector2.new(12, 12)
	e.RotSpeed = NumberRange.new(-20, 20)
	e.LightInfluence = 1
	e.Parent = part
end

--- Wooden fence ring around a zone with gaps where the paths come in.
local function ring(parent, center: Vector3, r: number, openings: { Vector3 }, color: Color3?)
	local n = 16
	for i = 0, n - 1 do
		local a0, a1 = (i / n) * math.pi * 2, ((i + 1) / n) * math.pi * 2
		local mid = Vector3.new(math.cos((a0 + a1) / 2), 0, math.sin((a0 + a1) / 2))
		local blocked = false
		for _, o in openings do
			if mid:Dot(o.Unit) > math.cos(math.rad(16)) then blocked = true end
		end
		if not blocked then
			Kit.fence(parent, center + Vector3.new(math.cos(a0) * r, 0, math.sin(a0) * r), center + Vector3.new(math.cos(a1) * r, 0, math.sin(a1) * r), color)
		end
	end
end

-------------------------------------------------------------------------
-- A1 Beginner camp
-------------------------------------------------------------------------

local function beginner(folder)
	local c = Kit.Zones.BeginnerExcavationSpot
	local rng = Random.new(11)
	local toA2 = (Kit.Zones.DesertCanyonSpot - c) * Vector3.new(1, 0, 1)
	local toA4 = (Kit.Zones.VolcanicRidgeSpot - c) * Vector3.new(1, 0, 1)
	local toA3 = (Kit.Zones.FrozenTundraSpot - c) * Vector3.new(1, 0, 1)
	ring(folder, c, 27, { Vector3.new(0, 0, -1), toA2, toA4, toA3 })
	gate(folder, Vector3.new(0, 0, c.Z - 26), Vector3.new(0, 0, 1), "EXCAVATION CAMP", C.Wood, Mat.Wood)

	Kit.tent(folder, CFrame.lookAt(c + Vector3.new(-18, 0, 13), c) , C.Canvas, Vector3.new(7, 5, 8))
	Kit.tent(folder, CFrame.lookAt(c + Vector3.new(-6, 0, 20), c), Color3.fromRGB(196, 170, 120), Vector3.new(6, 4.5, 7))
	Kit.tent(folder, CFrame.lookAt(c + Vector3.new(19, 0, 14), c), C.Canvas, Vector3.new(8, 5.5, 9))
	bonePit(folder, c + Vector3.new(19, 0, -2), rng, Color3.fromRGB(230, 220, 190))
	bonePit(folder, c + Vector3.new(-19, 0, -12), rng, Color3.fromRGB(220, 200, 160))
	jeep(folder, CFrame.new(c + Vector3.new(15, 0, -15)) * CFrame.Angles(0, math.rad(-35), 0))
	wheelbarrow(folder, CFrame.new(c + Vector3.new(8, 0, -11)) * CFrame.Angles(0, 0.8, 0))
	for i = 1, 5 do
		Kit.crate(folder, CFrame.new(c + Vector3.new(-23 + rng:NextNumber(-2, 2), 0, 2 + i * 1.8)) * CFrame.Angles(0, rng:NextNumber(0, 1), 0), rng:NextNumber(1.8, 2.6))
	end
	Kit.barrel(folder, c + Vector3.new(-21, 0, 12 - 16))
	-- flag pole
	local flagPos = c + Vector3.new(6, 0, 16)
	Kit.cyl(folder, "FlagPole", 12, 0.4, CFrame.new(flagPos + Vector3.new(0, 6, 0)), Color3.fromRGB(200, 200, 205), Mat.Metal)
	Kit.part(folder, "Flag", Vector3.new(0.15, 2.2, 3.4), CFrame.new(flagPos + Vector3.new(0, 10.8, 1.8)), Color3.fromRGB(200, 60, 50), Mat.Fabric, { CanCollide = false })
	-- a few lamps around the camp
	for _, off in { Vector3.new(-8, 0, -20), Vector3.new(8, 0, -20), Vector3.new(-22, 0, 4), Vector3.new(22, 0, 4) } do
		Kit.lamp(folder, c + off)
	end
end

-------------------------------------------------------------------------
-- A2 Desert Canyon
-------------------------------------------------------------------------

local function desert(folder)
	local c = Kit.Zones.DesertCanyonSpot
	local s = math.sign(c.X) -- −1: the canyon opens towards +X (A1)
	local rng = Random.new(22)
	-- cacti
	for i = 1, 14 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(12, 32)
		local p = c + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if (p - (c - Vector3.new(30 * s, 0, 4))).Magnitude > 10 then
			Kit.cactus(folder, p, rng:NextNumber(4, 7.5), rng)
		end
	end
	-- skeletons in the sand and against the cliffs
	if not Kit.trex(folder, CFrame.new(c + Vector3.new(-14 * s, -0.4, 18)) * CFrame.Angles(0, math.rad(150 * s), 0), 10, Color3.fromRGB(222, 206, 170)) then
		Kit.skeleton(folder, CFrame.new(c + Vector3.new(-14 * s, 0, 16)) * CFrame.Angles(0, math.rad(60), 0), 1.3, false)
	end
	Kit.skeleton(folder, CFrame.new(c + Vector3.new(8 * s, 0, -20)) * CFrame.Angles(0, math.rad(-20), math.rad(8)), 0.9, false)
	-- giant skull embedded in the cliff wall
	local skullPos = c + Vector3.new(30 * s, 9, 18)
	Kit.part(folder, "GiantSkull", Vector3.new(7, 6, 11), CFrame.lookAt(skullPos, c + Vector3.new(0, 6, 0)), C.Bone, Mat.Slate)
	Kit.part(folder, "GiantJaw", Vector3.new(5.5, 2, 9), CFrame.lookAt(skullPos + Vector3.new(0, -3.6, 0), c + Vector3.new(0, 2, 0)), C.Bone, Mat.Slate)
	for i = -2, 2 do -- ribs sticking out of the sand
		local base = c + Vector3.new(-6 * s + i * 2.2, 0, 26)
		Kit.rod(folder, "Rib", base, base + Vector3.new(0, 6 - math.abs(i), -2), 0.6, C.Bone)
	end
	-- rope bridge over the fissure
	local bridgePos = c + Vector3.new(22 * s, 0, 0)
	for i = -6, 6 do
		Kit.part(folder, "BridgePlank", Vector3.new(1.1, 0.3, 5), CFrame.new(bridgePos + Vector3.new(i * 1.2, 0.3 - math.cos(i / 6 * 1.2) * 0.6 + 0.6, 0)), C.WoodLight, Mat.WoodPlanks)
	end
	for _, sz in { -2.6, 2.6 } do
		Kit.beam(folder, "Rope", bridgePos + Vector3.new(-8, 2.5, sz), bridgePos + Vector3.new(8, 2.5, sz), 0.15, 0.15, Color3.fromRGB(190, 160, 110), Mat.Fabric)
		for _, sx in { -8, 8 } do
			Kit.part(folder, "BridgePost", Vector3.new(0.5, 3.5, 0.5), CFrame.new(bridgePos + Vector3.new(sx, 1.75, sz)), C.WoodDark, Mat.Wood)
		end
	end
	-- digging gear
	bonePit(folder, c + Vector3.new(-8 * s, 0, -10), rng, Color3.fromRGB(230, 200, 150))
	Kit.canopy(folder, CFrame.new(c + Vector3.new(14 * s, 0, -12)), Vector3.new(7, 5, 6), Color3.fromRGB(200, 120, 70))
	for i = 1, 3 do
		Kit.crate(folder, CFrame.new(c + Vector3.new(14 * s + i * 1.5, 0, -12)) * CFrame.Angles(0, i, 0), 2)
	end
	for i = 1, 8 do
		local p = c + Vector3.new(rng:NextNumber(-30, 30), 0, rng:NextNumber(-30, 30))
		if (p - c).Magnitude > 9 then
			Kit.rock(folder, p, rng:NextNumber(1.5, 3.5), C.Sandstone, Mat.Sandstone, rng)
		end
	end
	gate(folder, c - Vector3.new(30 * s, 0, 4), Vector3.new(s, 0, 0.3), "DESERT CANYON · LV 8", C.Sandstone, Mat.Sandstone)
end

-------------------------------------------------------------------------
-- A4 Volcanic Ridge
-------------------------------------------------------------------------

local function volcanic(folder)
	local c = Kit.Zones.VolcanicRidgeSpot
	local v = math.sign(c.X)
	local rng = Random.new(44)
	-- basalt columns
	for i = 1, 16 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(14, 32)
		local p = c + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if (p - (c - Vector3.new(30 * v, 0, 4))).Magnitude > 10 then
			local h = rng:NextNumber(3, 10)
			Kit.cyl(folder, "BasaltColumn", h, rng:NextNumber(2, 3.4), CFrame.new(p + Vector3.new(0, h / 2 - 0.3, 0)) * CFrame.Angles(0, rng:NextNumber(0, 1), 0), C.Basalt, Mat.Basalt)
		end
	end
	-- glowing lava pools and cracks
	for _, off in { Vector3.new(-12, 0, 10), Vector3.new(14, 0, -8), Vector3.new(6, 0, 18), Vector3.new(-16, 0, -14) } do
		local p = c + Vector3.new(off.X * v, 0, off.Z)
		local pool = Kit.cyl(folder, "LavaPool", 0.2, rng:NextNumber(4, 6.5), CFrame.new(p + Vector3.new(0, 0.12, 0)), C.Lava, Mat.Neon, { CanCollide = false })
		Kit.light(pool, Color3.fromRGB(255, 120, 40), 16, 2)
		Kit.cyl(folder, "PoolRim", 0.5, pool.Size.Y + 1.4, CFrame.new(p + Vector3.new(0, 0.05, 0)), C.Basalt, Mat.Basalt)
		local vent = Kit.part(folder, "Vent", Vector3.new(1, 0.2, 1), CFrame.new(p + Vector3.new(0, 0.3, 0)), C.Basalt, Mat.Basalt, { Transparency = 1, CanCollide = false })
		smoke(vent, Color3.fromRGB(90, 86, 84), 4, 3)
	end
	for i = 1, 10 do
		local a = c + Vector3.new(rng:NextNumber(-26, 26), 0.07, rng:NextNumber(-26, 26))
		if (a - c).Magnitude > 8 then
			local b = a + Vector3.new(rng:NextNumber(-7, 7), 0, rng:NextNumber(-7, 7))
			Kit.beam(folder, "LavaCrack", a, b, 0.6, 0.12, C.Lava, Mat.Neon, { CanCollide = false })
		end
	end
	-- obsidian shards and charred bones
	for i = 1, 10 do
		local p = c + Vector3.new(rng:NextNumber(-28, 28), 0, rng:NextNumber(-28, 28))
		if (p - c).Magnitude > 9 then
			Kit.part(folder, "Obsidian", Vector3.new(1, rng:NextNumber(2, 4.5), 1),
				CFrame.new(p + Vector3.new(0, 1, 0)) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 3), rng:NextNumber(-0.4, 0.4)),
				Color3.fromRGB(28, 20, 36), Mat.Glass, { Reflectance = 0.2 })
		end
	end
	Kit.skeleton(folder, CFrame.new(c + Vector3.new(-15 * v, 0, 20)) * CFrame.Angles(0, math.rad(200), 0), 1.1, false, Color3.fromRGB(70, 62, 58))
	-- the lava flows are CrackedLava terrain (Terrain.lua); light them, smoke from the crater
	local top, flows = Kit.volcano()
	local ground = RaycastParams.new()
	ground.FilterType = Enum.RaycastFilterType.Include
	ground.FilterDescendantsInstances = { workspace.Terrain }
	for _, pts in flows do
		for _, i in { 2, 4 } do
			local hit = workspace:Raycast(pts[i] + Vector3.new(0, 40, 0), Vector3.new(0, -100, 0), ground)
			local glow = Kit.part(folder, "LavaGlow", Vector3.new(1, 1, 1), CFrame.new((hit and hit.Position or pts[i]) + Vector3.new(0, 3, 0)),
				C.Lava, Mat.Neon, { Transparency = 1, CanCollide = false })
			Kit.light(glow, Color3.fromRGB(255, 110, 40), 24, 2)
		end
	end
	local crater = Kit.part(folder, "CraterGlow", Vector3.new(14, 1, 14), CFrame.new(top + Vector3.new(0, 1, 0)), C.Lava, Mat.Neon, { CanCollide = false })
	Kit.light(crater, Color3.fromRGB(255, 110, 40), 40, 3)
	smoke(crater, Color3.fromRGB(70, 66, 66), 8, 8)
	gate(folder, c - Vector3.new(30 * v, 0, 4), Vector3.new(v, 0, 0.3), "VOLCANIC RIDGE · LV 25", C.Basalt, Mat.Basalt, C.Lava)
end

-------------------------------------------------------------------------
-- A3 Frozen Tundra
-------------------------------------------------------------------------

local function frozen(folder)
	local c = Kit.Zones.FrozenTundraSpot
	local rng = Random.new(33)
	for i = 1, 18 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(16, 38)
		local p = c + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if math.abs(p.X - c.X) > 7 or p.Z > c.Z then
			Kit.pine(folder, p, rng:NextNumber(0.8, 1.4), true)
		end
	end
	-- ice crystal clusters
	for i = 1, 8 do
		local a = rng:NextNumber(0, math.pi * 2)
		local p = c + Vector3.new(math.cos(a) * rng:NextNumber(10, 26), 0, math.sin(a) * rng:NextNumber(10, 26))
		if math.abs(p.X - c.X) > 6 or p.Z > c.Z then
			for k = 1, 4 do
				local h = rng:NextNumber(2.5, 6)
				Kit.part(folder, "IceCrystal", Vector3.new(1.2, h, 1.2),
					CFrame.new(p + Vector3.new(rng:NextNumber(-1.5, 1.5), h / 2 - 0.4, rng:NextNumber(-1.5, 1.5))) * CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, 3), rng:NextNumber(-0.35, 0.35)),
					C.Ice, Mat.Glass, { Transparency = 0.25 })
			end
		end
	end
	-- ice blocks with fossils trapped inside
	for _, off in { Vector3.new(-14, 0, 8), Vector3.new(15, 0, 10), Vector3.new(-10, 0, -12) } do
		local p = c + off
		Kit.part(folder, "FossilBone", Vector3.new(0.7, 0.7, 3.2), CFrame.new(p + Vector3.new(0, 1.6, 0)) * CFrame.Angles(0.4, 0.8, 0.3), C.Bone)
		Kit.part(folder, "IceBlock", Vector3.new(4, 3.6, 4), CFrame.new(p + Vector3.new(0, 1.8, 0)) * CFrame.Angles(0, rng:NextNumber(0, 1), 0), C.Ice, Mat.Ice, { Transparency = 0.45 })
	end
	-- research hut
	local hut = Instance.new("Model")
	hut.Name = "ResearchHut"
	local hcf = CFrame.lookAt(c + Vector3.new(18, 0, 18), c)
	Kit.part(hut, "Base", Vector3.new(9, 0.6, 7), hcf * CFrame.new(0, 0.3, 0), C.StoneDark, Mat.Slate)
	Kit.part(hut, "Walls", Vector3.new(8, 5, 6), hcf * CFrame.new(0, 3.1, 0), Color3.fromRGB(196, 70, 60), Mat.WoodPlanks)
	Kit.part(hut, "Roof", Vector3.new(9.4, 1, 7.4), hcf * CFrame.new(0, 6.1, 0), C.Snow, Mat.Snow)
	Kit.part(hut, "Door", Vector3.new(2, 3.8, 0.2), hcf * CFrame.new(-1.5, 2.5, -3.05), C.WoodDark, Mat.Wood)
	local win = Kit.part(hut, "Window", Vector3.new(2, 1.4, 0.2), hcf * CFrame.new(2, 3.6, -3.05), Color3.fromRGB(255, 220, 150), Mat.Neon)
	Kit.light(win, Color3.fromRGB(255, 210, 150), 12, 1)
	Kit.cyl(hut, "Antenna", 5, 0.2, hcf * CFrame.new(3, 9, 2), C.Metal, Mat.Metal)
	Kit.ball(hut, "Dish", 1.4, (hcf * CFrame.new(3, 11.4, 2)).Position, C.Metal, Mat.Metal)
	hut.Parent = folder
	-- sled with crates
	local sled = CFrame.new(c + Vector3.new(-18, 0, -6)) * CFrame.Angles(0, 0.5, 0)
	Kit.part(folder, "Sled", Vector3.new(3, 0.4, 6), sled * CFrame.new(0, 0.6, 0), C.WoodLight, Mat.WoodPlanks)
	Kit.crate(folder, sled * CFrame.new(0, 0.8, -1), 2)
	Kit.crate(folder, sled * CFrame.new(0, 0.8, 1.4), 1.6)
	for _, off in { Vector3.new(-6, 0, -22), Vector3.new(6, 0, -22) } do
		Kit.lamp(folder, c + off, Color3.fromRGB(170, 220, 255))
	end
	gate(folder, c + Vector3.new(0, 0, -30), Vector3.new(0, 0, 1), "FROZEN TUNDRA · LV 18", C.Ice, Mat.Ice)
end

-------------------------------------------------------------------------
-- Dirt mounds: the dig spots, scattered over each zone
-------------------------------------------------------------------------
-- Each mound is a Model "DirtMound_<n>" inside the spot model (a DigZones child), so
-- DiggingService.getZoneIdOf finds the spot's ZoneID and the shared dig rules apply.
-- Its "Mound" part (the PrimaryPart) holds the ExcavatePrompt.

local MOUND_STYLES = {
	BEGINNER_SITE = {
		Colors = { Color3.fromHex("5C4028"), Color3.fromHex("6E4E32") },
		Materials = { Mat.Ground, Mat.Mud },
		Pebble = Color3.fromRGB(128, 118, 104), PebbleMaterial = Mat.Pebble,
		Dust = Color3.fromRGB(150, 112, 78),
	},
	DESERT_CANYON = {
		Colors = { Color3.fromHex("C87D4B"), Color3.fromHex("B5693A") },
		Materials = { Mat.Sand, Mat.Sandstone },
		Pebble = Color3.fromRGB(160, 92, 54), PebbleMaterial = Mat.Sandstone,
		Dust = Color3.fromRGB(226, 160, 106),
	},
	FROZEN_TUNDRA = {
		Colors = { Color3.fromHex("DCEBF7"), Color3.fromHex("9BB4C9") },
		Materials = { Mat.Snow, Mat.Glacier },
		Pebble = Color3.fromRGB(120, 136, 150), PebbleMaterial = Mat.Slate,
		Dust = Color3.fromRGB(232, 242, 255),
	},
	VOLCANIC_RIDGE = {
		Colors = { Color3.fromHex("363338"), Color3.fromHex("4A4348") },
		Materials = { Mat.Basalt, Mat.Slate },
		Pebble = Color3.fromRGB(70, 64, 68), PebbleMaterial = Mat.Basalt,
		Dust = Color3.fromRGB(96, 90, 92),
		Embers = Color3.fromRGB(255, 132, 52), -- a few warm pebbles
	},
	-- World 2 (MapBuild.World2)
	CORAL_LAGOON = {
		Colors = { Color3.fromHex("D9C58F"), Color3.fromHex("C9B27A") },
		Materials = { Mat.Sand, Mat.Sandstone },
		Pebble = Color3.fromRGB(235, 150, 150), PebbleMaterial = Mat.Pebble,
		Dust = Color3.fromRGB(236, 224, 184),
	},
	SKYREACH_CLIFFS = {
		Colors = { Color3.fromHex("A9B3C1"), Color3.fromHex("8D98A8") },
		Materials = { Mat.Limestone, Mat.Slate },
		Pebble = Color3.fromRGB(226, 228, 232), PebbleMaterial = Mat.Pebble,
		Dust = Color3.fromRGB(226, 232, 242),
	},
	ABYSSAL_TRENCH = {
		Colors = { Color3.fromHex("2B3A55"), Color3.fromHex("3A4C70") },
		Materials = { Mat.Slate, Mat.Basalt },
		Pebble = Color3.fromRGB(60, 78, 110), PebbleMaterial = Mat.Slate,
		Dust = Color3.fromRGB(110, 140, 200),
		Embers = Color3.fromRGB(70, 170, 255), -- a few glowing pebbles
	},
	LEVIATHANS_REACH = {
		Colors = { Color3.fromHex("5E5A52"), Color3.fromHex("75705F") },
		Materials = { Mat.Rock, Mat.Slate },
		Pebble = Color3.fromRGB(110, 106, 96), PebbleMaterial = Mat.Rock,
		Dust = Color3.fromRGB(150, 150, 140),
		Embers = Color3.fromRGB(60, 220, 180),
	},
}

-- Ring around each spot's centre where mounds may go, and how many slots to place.
-- Slots are the possible mound places: MoundService shows only 4 at a time per zone
-- and moves a dug mound to another slot, so more slots = more varied places.
local MOUND_LAYOUT = {
	-- Avoid: offsets from the spot kept clear of things built at runtime, which the
	-- overlap test cannot see: TravelService's "My Plot" pad (−14, 0) and the arrival point (0, −7).
	BeginnerExcavationSpot = { Title = "Beginner Excavation Site", MinR = 2, MaxR = 21, Count = 12, Seed = 101,
		Avoid = { { Vector2.new(-14, 0), 7.5 }, { Vector2.new(0, -7), 4.5 } } },
	DesertCanyonSpot = { Title = "Desert Canyon Site", MinR = 2, MaxR = 25, Count = 12, Seed = 202 },
	VolcanicRidgeSpot = { Title = "Volcanic Ridge Site", MinR = 2, MaxR = 25, Count = 12, Seed = 404 },
	FrozenTundraSpot = { Title = "Frozen Tundra Site", MinR = 2, MaxR = 26, Count = 12, Seed = 303 },
	-- World 2
	CoralLagoonSpot = { Title = "Coral Lagoon Site", MinR = 2, MaxR = 25, Count = 12, Seed = 505 },
	SkyreachCliffsSpot = { Title = "Skyreach Cliffs Site", MinR = 2, MaxR = 25, Count = 12, Seed = 606 },
	AbyssalTrenchSpot = { Title = "Abyssal Trench Site", MinR = 2, MaxR = 25, Count = 12, Seed = 707 },
	LeviathansReachSpot = { Title = "Leviathan's Reach Site", MinR = 2, MaxR = 25, Count = 12, Seed = 808 },
}
local MOUND_SPACING = 7.5 -- between two mounds
local MOUND_CLEARANCE = Vector3.new(7, 6, 7) -- box that must be free of props
-- Children of a spot that survive clearPits (the zone's name/level sign).
local KEEP_IN_SPOT = { SignBoard = true, SignPost = true }

local function moundPrompt(title: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ExcavatePrompt"
	prompt.ActionText = "Excavate Fossil"
	prompt.ObjectText = title
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 10
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	return prompt
end

local function dust(part: BasePart, color: Color3)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Dust"
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(color)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1.6) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(2, 3)
	e.Rate = 1.2
	e.Speed = NumberRange.new(0.3, 0.8)
	e.SpreadAngle = Vector2.new(35, 35)
	e.RotSpeed = NumberRange.new(-15, 15)
	e.LightInfluence = 1
	e.Parent = part
	-- a faint glint: "something is buried here"
	local g = Instance.new("ParticleEmitter")
	g.Name = "Glint"
	g.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	g.Color = ColorSequence.new(Color3.fromRGB(255, 240, 200))
	g.Size = NumberSequence.new(0.25)
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	g.Lifetime = NumberRange.new(0.8, 1.2)
	g.Rate = 0.6
	g.Speed = NumberRange.new(0.5, 1)
	g.LightEmission = 0.6
	g.Parent = part
end

--- Squashed sphere: a Part with a Sphere SpecialMesh fills its (non-uniform) size.
local function lump(parent, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): BasePart
	local p = Kit.part(parent, name, size, cf, color, material, { CanCollide = false, CanTouch = false })
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

--- One mound standing on the ground at `pos` (y = ground height).
local function dirtMound(spot: Instance, index: number, pos: Vector3, style, rng: Random, title: string): Model
	local m = Instance.new("Model")
	m.Name = "DirtMound_" .. index
	m:SetAttribute("DigMound", true)
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local base = CFrame.new(pos) * yaw
	local w, h, d = rng:NextNumber(4.2, 5.2), rng:NextNumber(1.4, 1.8), rng:NextNumber(3.6, 4.6)

	local mound = lump(m, "Mound", Vector3.new(w, h, d), base * CFrame.new(0, h * 0.28, 0), style.Colors[1], style.Materials[1])
	lump(m, "Lump", Vector3.new(w * 0.62, h * 0.95, d * 0.58), base * CFrame.new(w * 0.2, h * 0.36, -d * 0.12), style.Colors[2], style.Materials[2])
	lump(m, "Lump", Vector3.new(w * 0.5, h * 0.7, d * 0.5), base * CFrame.new(-w * 0.24, h * 0.2, d * 0.18), style.Colors[1]:Lerp(style.Colors[2], 0.5), style.Materials[1])

	-- pebbles around the rim
	for i = 1, rng:NextInteger(4, 6) do
		local a = rng:NextNumber(0, math.pi * 2)
		local s = rng:NextNumber(0.35, 0.75)
		local ember = style.Embers and i <= 2
		Kit.part(m, if ember then "Ember" else "Pebble", Vector3.new(s, s * 0.7, s * rng:NextNumber(0.8, 1.2)),
			base * CFrame.new(math.cos(a) * w * 0.5, s * 0.25, math.sin(a) * d * 0.5) * CFrame.Angles(rng:NextNumber(-0.5, 0.5), a, rng:NextNumber(-0.5, 0.5)),
			if ember then style.Embers else style.Pebble, if ember then Mat.Neon else style.PebbleMaterial,
			{ CanCollide = false, CanTouch = false, CanQuery = false })
	end
	-- bone shards poking out of the dirt
	for i = 1, rng:NextInteger(2, 3) do
		local a = rng:NextNumber(0, math.pi * 2)
		local len = rng:NextNumber(1.1, 1.6)
		local at = base * CFrame.new(math.cos(a) * w * 0.28, h * 0.55, math.sin(a) * d * 0.28)
		Kit.part(m, "BoneShard", Vector3.new(0.28, 0.28, len),
			at * CFrame.Angles(0, -a + math.pi / 2, 0) * CFrame.Angles(math.rad(rng:NextNumber(25, 45)), 0, 0),
			C.Bone, Mat.SmoothPlastic, { CanCollide = false, CanTouch = false, CanQuery = false })
	end

	dust(mound, style.Dust)
	moundPrompt(title).Parent = mound
	m.PrimaryPart = mound
	m.Parent = spot
	return m
end

local function groundAt(x: number, z: number): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain, workspace:FindFirstChild("Island1Collision", true) }
	return workspace:Raycast(Vector3.new(x, 60, z), Vector3.new(0, -120, 0), params)
end

-- Zone name and level painted on each spot's wooden SignBoard (both faces), instead
-- of a floating BillboardGui that covered the screen.
local SIGN_TEXT = {
	BEGINNER_SITE = { "BEGINNER SITE", "LV 1" },
	DESERT_CANYON = { "DESERT CANYON", "LV 8" },
	FROZEN_TUNDRA = { "FROZEN TUNDRA", "LV 18" },
	VOLCANIC_RIDGE = { "VOLCANIC RIDGE", "LV 25" },
	CORAL_LAGOON = { "CORAL LAGOON", "LV 40" },
	SKYREACH_CLIFFS = { "SKYREACH CLIFFS", "LV 50" },
	ABYSSAL_TRENCH = { "ABYSSAL TRENCH", "LV 60" },
	LEVIATHANS_REACH = { "LEVIATHAN'S REACH", "LV 70" },
}

function Zones.paintSigns()
	local digZones = workspace:FindFirstChild("DigZones")
	assert(digZones, "Workspace.DigZones is missing")
	for _, spot in digZones:GetChildren() do
		local board = spot:FindFirstChild("SignBoard")
		local text = SIGN_TEXT[spot:GetAttribute("ZoneID")]
		if not (board and board:IsA("BasePart") and text) then continue end
		for _, old in board:GetChildren() do
			if old:IsA("BillboardGui") or old:IsA("SurfaceGui") then old:Destroy() end
		end
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local gui = Instance.new("SurfaceGui")
			gui.Name = "ZoneSign" .. face.Name
			gui.Face = face
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.LightInfluence = 0.6
			gui.MaxDistance = 120
			gui.Parent = board
			local function label(t: string, y: number, h: number, color: Color3)
				local l = Instance.new("TextLabel")
				l.BackgroundTransparency = 1
				l.Position = UDim2.fromScale(0.05, y)
				l.Size = UDim2.fromScale(0.9, h)
				l.Font = Enum.Font.FredokaOne
				l.TextScaled = true
				l.TextColor3 = color
				l.Text = t
				local s = Instance.new("UIStroke")
				s.Color = Color3.fromRGB(60, 38, 20)
				s.Thickness = 2
				s.Parent = l
				l.Parent = gui
			end
			label(text[1], 0.1, 0.48, Color3.fromRGB(255, 244, 220))
			label(text[2], 0.6, 0.32, Color3.fromRGB(255, 205, 90))
		end
	end
	print("[MapBuild] Zone signs painted.")
end

--- Removes each spot's old square DigPit and its border/props, keeping the sign and
--- the mounds. The spot's pivot stays where the pit was (WorldPivot), so everything
--- placed relative to it (mounds, barrier, TravelService pads) does not move.
function Zones.clearPits()
	local digZones = workspace:FindFirstChild("DigZones")
	assert(digZones, "Workspace.DigZones is missing")
	for _, spot in digZones:GetChildren() do
		if not spot:IsA("Model") then continue end
		local pivot = spot:GetPivot()
		spot.PrimaryPart = nil
		spot.WorldPivot = pivot
		for _, child in spot:GetChildren() do
			if not KEEP_IN_SPOT[child.Name] and not child.Name:match("^DirtMound_") then
				child:Destroy()
			end
		end
	end
	print("[MapBuild] Old dig pits removed.")
end

--- (Re)builds the DirtMound_* models of every spot in Workspace.DigZones, or only of the
--- spots named in `only` (a list of spot names).
function Zones.buildMounds(only: { string }?)
	local digZones = workspace:FindFirstChild("DigZones")
	assert(digZones, "Workspace.DigZones is missing")
	for name, layout in MOUND_LAYOUT do
		if only and not table.find(only, name) then
			continue
		end
		local spot = digZones:FindFirstChild(name)
		local style = spot and MOUND_STYLES[spot:GetAttribute("ZoneID")]
		if not (spot and style) then
			warn("[MapBuild] No spot/style for mounds in " .. name)
			continue
		end
		for _, old in spot:GetChildren() do
			if old.Name:match("^DirtMound_") then old:Destroy() end
		end

		local center = spot:GetPivot().Position
		local rng = Random.new(layout.Seed)
		local overlap = OverlapParams.new()
		overlap.FilterType = Enum.RaycastFilterType.Exclude
		overlap.FilterDescendantsInstances = { workspace.Terrain }
		local placed: { Vector3 } = {}
		for _ = 1, 400 do
			if #placed >= layout.Count then break end
			local a = rng:NextNumber(0, math.pi * 2)
			local r = rng:NextNumber(layout.MinR, layout.MaxR)
			local x, z = center.X + math.cos(a) * r, center.Z + math.sin(a) * r
			local ok = true
			for _, p in placed do
				if (Vector2.new(p.X, p.Z) - Vector2.new(x, z)).Magnitude < MOUND_SPACING then ok = false break end
			end
			for _, avoid in layout.Avoid or {} do
				local p = Vector2.new(center.X, center.Z) + avoid[1]
				if (p - Vector2.new(x, z)).Magnitude < avoid[2] then ok = false end
			end
			if ok then
				for _, path in Kit.Paths do
					if Kit.distToSegment(Vector2.new(x, z), path.a, path.b) < path.w / 2 + 3 then ok = false break end
				end
			end
			local hit = ok and groundAt(x, z)
			if not hit or math.abs(hit.Position.Y - center.Y) > 1.6
				or hit.Material == Mat.Water or hit.Material == Mat.CrackedLava then
				ok = false
			end
			if ok then
				local box = CFrame.new(x, hit.Position.Y + MOUND_CLEARANCE.Y / 2 + 0.2, z)
				if #workspace:GetPartBoundsInBox(box, MOUND_CLEARANCE, overlap) > 0 then ok = false end
			end
			if ok then
				local pos = Vector3.new(x, hit.Position.Y, z)
				table.insert(placed, pos)
				dirtMound(spot, #placed, pos, style, rng, layout.Title)
			end
		end
		if #placed < 6 then
			warn(string.format("[MapBuild] Only %d mound slots fit in %s", #placed, name))
		end
		-- Radius of the whole dig area (every slot and the sign), for the locked-zone
		-- barrier: at runtime only some slots are in the zone (MoundService).
		local reach = 4
		for _, p in spot:GetDescendants() do
			if p:IsA("BasePart") then
				local flat = Vector3.new(p.Position.X - center.X, 0, p.Position.Z - center.Z)
				reach = math.max(reach, flat.Magnitude + math.max(p.Size.X, p.Size.Z) / 2)
			end
		end
		spot:SetAttribute("AreaRadius", math.ceil(reach * 10) / 10)
	end
	print("[MapBuild] Dirt mounds built.")
end

function Zones.build()
	-- 1. Move the spots (only their position changes)
	local digZones = workspace:FindFirstChild("DigZones")
	assert(digZones, "Workspace.DigZones is missing")
	for name, pos in Kit.Zones do
		local spot = digZones:FindFirstChild(name)
		if spot and spot:IsA("PVInstance") then
			local pivot = spot:GetPivot()
			spot:PivotTo(CFrame.new(pos.X, pivot.Y, pos.Z) * pivot.Rotation)
		else
			warn("[MapBuild] Missing dig spot " .. name)
		end
	end

	-- 2. Dressing
	local map = Kit.folder(workspace, "Map")
	local zones = Kit.fresh(map, "Zones")
	beginner(Kit.fresh(zones, "BeginnerCamp"))
	task.wait()
	desert(Kit.fresh(zones, "DesertCanyon"))
	task.wait()
	volcanic(Kit.fresh(zones, "VolcanicRidge"))
	task.wait()
	frozen(Kit.fresh(zones, "FrozenTundra"))
	task.wait()
	-- 3. Dirt mounds last, so they avoid the dressing placed above
	Zones.clearPits()
	Zones.buildMounds()
	Zones.paintSigns()
	print("[MapBuild] Zones built.")
end

return Zones
