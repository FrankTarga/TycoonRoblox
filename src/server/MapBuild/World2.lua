--!nocheck
--[[
	MapBuild.World2 — the World 2 island (seas and skies), 700 studs east of World 1, and the
	two portals between the worlds.

	  World2.build()        everything below, in order
	  World2.buildTerrain() sand beaches, the four area grounds, the hub, paths, rock spires
	  World2.buildMap()     hub plaza, area dressing, dig spots + dirt mounds, portals

	Layout (hub H = (700, 10); north = +Z, like World 1):
	  Coral Lagoon (700, 62)   Skyreach Cliffs (615, 95)   Abyssal Trench (785, 95)
	  Leviathan's Reach (700, 165); the return portal stands south of the hub.
	The World 1 portal stands east of the Volcanic Ridge's approach, near (100, 50).

	Dig spots are created in Workspace.DigZones (tag ExcavationSpot, attribute ZoneID) when
	they do not exist yet; their mounds come from Zones.buildMounds. TravelService makes each
	tagged "WorldPortal" model work (its "Pad" gets a ProximityPrompt; "Arrival" is where
	players land). Edit-time only; see Kit.lua for how to run it.
	NOTE: MapBuild.Terrain.build() clears ALL terrain, including this island: run
	World2.buildTerrain() again after it.
]]

local CollectionService = game:GetService("CollectionService")
local Kit = require(script.Parent.Kit)
local ZonesBuild = require(script.Parent.Zones)
local C = Kit.Colors
local Mat = Enum.Material
local T = workspace.Terrain

-- A plain FillCylinder/FillBlock only makes whole voxels, and a voxel row that ends at 0
-- shows its surface at Y = 2 (checked with raycasts). World 1's ground is half-filled
-- voxels (surface exactly 0), so after the fills smoothTop() halves every top row.
local SHIFT = 0
local World2 = {}

World2.Hub = Vector3.new(700, 0, 10)
local HUB = World2.Hub

local ZONES = {
	{ Id = "CORAL_LAGOON", Spot = "CoralLagoonSpot", Pos = Vector3.new(700, 0, 62), Ground = Mat.Sand,
		Accent = Color3.fromRGB(40, 200, 210), Gate = "CORAL LAGOON · LV 40", GateMat = Mat.Wood, Seed = 11 },
	{ Id = "SKYREACH_CLIFFS", Spot = "SkyreachCliffsSpot", Pos = Vector3.new(615, 0, 95), Ground = Mat.Limestone,
		Accent = Color3.fromRGB(200, 215, 245), Gate = "SKYREACH CLIFFS · LV 50", GateMat = Mat.Marble, Seed = 22 },
	{ Id = "ABYSSAL_TRENCH", Spot = "AbyssalTrenchSpot", Pos = Vector3.new(785, 0, 95), Ground = Mat.Slate,
		Accent = Color3.fromRGB(70, 120, 230), Gate = "ABYSSAL TRENCH · LV 60", GateMat = Mat.Slate, Seed = 33 },
	{ Id = "LEVIATHANS_REACH", Spot = "LeviathansReachSpot", Pos = Vector3.new(700, 0, 165), Ground = Mat.Rock,
		Accent = Color3.fromRGB(40, 200, 170), Gate = "LEVIATHAN'S REACH · LV 70", GateMat = Mat.Slate, Seed = 44 },
}
World2.Zones = ZONES

local PORTAL1_POS = Vector3.new(100, 0, 50)

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function towardHub(pos: Vector3): Vector3
	return (flat(HUB) - flat(pos)).Unit
end

-------------------------------------------------------------------------
-- Terrain
-------------------------------------------------------------------------

local function disc(x, z, r, y0, y1, mat)
	T:FillCylinder(CFrame.new(x, (y0 + y1) / 2 + SHIFT, z), y1 - y0, r, mat)
end

local function strip(a: Vector2, b: Vector2, w: number, y0: number, y1: number, mat)
	local mid, d = (a + b) / 2, b - a
	T:FillBlock(CFrame.new(mid.X, (y0 + y1) / 2 + SHIFT, mid.Y) * CFrame.Angles(0, math.atan2(d.X, d.Y), 0),
		Vector3.new(w, y1 - y0, d.Magnitude + w * 0.6), mat)
end

--- Halves the top voxel of every column whose top row is the ground row (voxel row −4…0),
--- so the visible surface is at Y = 0 like World 1. Only touches the island's box.
function World2.smoothTop()
	local minX, maxX, minZ, maxZ = 540, 860, -45, 225
	for cx = minX, maxX, 64 do
		for cz = minZ, maxZ, 64 do
			local region = Region3.new(Vector3.new(cx, -6, cz), Vector3.new(math.min(cx + 64, maxX), 6, math.min(cz + 64, maxZ))):ExpandToGrid(4)
			local mats, occ = T:ReadVoxels(region, 4)
			local size = mats.Size
			local org = region.CFrame.Position - region.Size / 2
			for iy = 1, size.Y do
				local y0 = org.Y + (iy - 1) * 4
				if y0 ~= -4 then continue end
				for ix = 1, size.X do
					for iz = 1, size.Z do
						local m = mats[ix][iy][iz]
						if m ~= Enum.Material.Air and m ~= Enum.Material.Water and occ[ix][iy][iz] >= 0.99 then
							local above = if iy < size.Y then mats[ix][iy + 1][iz] else Enum.Material.Air
							if above == Enum.Material.Air or above == Enum.Material.Water then
								occ[ix][iy][iz] = 0.5
							end
						end
					end
				end
			end
			T:WriteVoxels(region, 4, mats, occ)
			task.wait()
		end
	end
end

--- Back to open sea over the island's box (sand floor at −36…−32, water up to −6), so the
--- terrain can be rebuilt from scratch.
function World2.clearTerrain()
	T:FillBlock(CFrame.new(700, 18, 90), Vector3.new(330, 104, 280), Enum.Material.Air)
	T:FillBlock(CFrame.new(700, -34, 90), Vector3.new(330, 4, 280), Enum.Material.Sand)
	T:FillBlock(CFrame.new(700, -19, 90), Vector3.new(330, 26, 280), Enum.Material.Water)
end

function World2.buildTerrain()
	World2.clearTerrain()
	task.wait()
	-- beaches: a sand step from the sea up to the grass level
	for _, layer in { { 16, -3 }, { 6, 0 } } do
		for _, z in ZONES do
			disc(z.Pos.X, z.Pos.Z, 40 + layer[1], -24, layer[2], Mat.Sand)
		end
		disc(HUB.X, HUB.Z, 32 + layer[1], -24, layer[2], Mat.Sand)
	end
	task.wait()
	for _, z in ZONES do
		disc(z.Pos.X, z.Pos.Z, 40, -24, 0, z.Ground)
	end
	disc(HUB.X, HUB.Z, 30, -24, 0, Mat.Grass)
	-- paths: hub → the hub-side edge of the first three areas; Leviathan's Reach is reached
	-- from the far edge of the Coral Lagoon
	for i = 1, 3 do
		local z = ZONES[i]
		local edge = z.Pos + towardHub(z.Pos) * 30
		strip(Vector2.new(HUB.X, HUB.Z), Vector2.new(edge.X, edge.Z), 9, -24, 0, Mat.Cobblestone)
	end
	strip(Vector2.new(700, 92), Vector2.new(700, 135), 9, -24, 0, Mat.Cobblestone)
	task.wait()
	-- rock spires on the far side of each area
	for index, z in ZONES do
		local away = -towardHub(z.Pos)
		local count = if index == 2 then 9 else 6
		for i = 1, count do
			local ang = (i / count - 0.5) * math.rad(if index == 2 then 150 else 110)
			local dir = CFrame.Angles(0, ang, 0):VectorToWorldSpace(away)
			local p = z.Pos + dir * (35 + (i % 3) * 2)
			local h = if index == 2 then 14 + ((i * 7) % 5) * 5 else 6 + ((i * 5) % 4) * 3
			disc(p.X, p.Z, 3 + (i % 3), 0, h, if index == 2 then Mat.Limestone elseif index == 3 then Mat.Basalt else Mat.Rock)
		end
	end
	World2.smoothTop()
	print("[MapBuild] World 2 terrain built.")
end

-------------------------------------------------------------------------
-- Dressing helpers
-------------------------------------------------------------------------

--- A random point around an area, clear of the hub-side entrance.
local function ringPos(z, rng: Random, rMin: number, rMax: number): Vector3
	local hubDir = towardHub(z.Pos)
	for _ = 1, 40 do
		local a = rng:NextNumber(0, math.pi * 2)
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		if dir:Dot(hubDir) < math.cos(math.rad(40)) then
			return z.Pos + dir * rng:NextNumber(rMin, rMax)
		end
	end
	return z.Pos - hubDir * rMax
end

local function gate(parent, z)
	local hubDir = towardHub(z.Pos)
	local pos = z.Pos + hubDir * 40
	local cf = CFrame.lookAt(pos, pos - hubDir)
	local arch = Kit.arch(parent, cf, 9, z.Gate, C.Wood, z.GateMat)
	for _, sx in { -1, 1 } do
		local crack = Kit.part(arch, "Glow", Vector3.new(0.3, 7, 0.3), cf * CFrame.new(sx * 4.5, 4.5, -0.75), z.Accent, Mat.Neon, { CanCollide = false })
		Kit.light(crack, z.Accent, 10, 1)
	end
end

local function camp(parent, z, color: Color3)
	local away = -towardHub(z.Pos)
	local perp = Vector3.new(-away.Z, 0, away.X)
	local at = z.Pos + away * 19 + perp * 8
	Kit.tent(parent, CFrame.lookAt(at, z.Pos), Kit.Colors.Canvas, Vector3.new(7, 5, 8))
	Kit.canopy(parent, CFrame.lookAt(at + perp * -9, z.Pos), Vector3.new(8, 6, 6), color, Color3.fromRGB(245, 240, 225))
	Kit.crate(parent, CFrame.new(at + away * 5 + perp * 3))
	Kit.crate(parent, CFrame.new(at + away * 6 + perp * 1) * CFrame.Angles(0, 0.5, 0), 1.8)
	Kit.barrel(parent, at + away * 4 + perp * -3)
end

local function squash(parent, name, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, extra)
	local p = Kit.part(parent, name, size, cf, color, material, extra)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-------------------------------------------------------------------------
-- Area dressing
-------------------------------------------------------------------------

local function coral(folder, z)
	local rng = Random.new(z.Seed)
	gate(folder, z)
	camp(folder, z, Color3.fromRGB(40, 190, 210))
	for _ = 1, 14 do
		Kit.palm(folder, ringPos(z, rng, 33, 46), rng:NextNumber(0.9, 1.25), rng)
	end
	local cols = { Color3.fromRGB(255, 110, 150), Color3.fromRGB(255, 160, 70), Color3.fromRGB(190, 100, 230), Color3.fromRGB(80, 220, 200) }
	for _ = 1, 9 do
		local base = ringPos(z, rng, 34, 48)
		local col = cols[rng:NextInteger(1, #cols)]
		for _ = 1, rng:NextInteger(4, 6) do
			local h = rng:NextNumber(2.5, 5.5)
			local p = base + Vector3.new(rng:NextNumber(-2, 2), 0, rng:NextNumber(-2, 2))
			Kit.cyl(folder, "Coral", h, rng:NextNumber(0.7, 1.2), CFrame.new(p + Vector3.new(0, h / 2, 0)), col, Mat.SmoothPlastic)
			Kit.ball(folder, "CoralTip", 1.5, p + Vector3.new(0, h, 0), col:Lerp(Color3.new(1, 1, 1), 0.3), Mat.SmoothPlastic)
		end
	end
	for _ = 1, 8 do
		Kit.rock(folder, ringPos(z, rng, 33, 48), rng:NextNumber(2.5, 4.5), Color3.fromRGB(210, 196, 160), Mat.Sandstone, rng)
	end
	-- a short dock into the lagoon on the far side
	local away = -towardHub(z.Pos)
	local dockStart = z.Pos + away * 42
	Kit.beam(folder, "Dock", dockStart, dockStart + away * 26, 5, 0.5, C.WoodLight, Mat.WoodPlanks)
	for i = 0, 4 do
		local p = dockStart + away * (i * 6.5)
		for _, s in { -2.2, 2.2 } do
			Kit.cyl(folder, "DockPost", 4, 0.6, CFrame.new(p + Vector3.new(-away.Z * s, 1, away.X * s)), C.WoodDark, Mat.Wood)
		end
	end
end

local function cloud(parent, pos: Vector3, w: number, rng: Random)
	local m = Instance.new("Model")
	m.Name = "Cloud"
	for _ = 1, 4 do
		squash(m, "Puff", Vector3.new(w * rng:NextNumber(0.6, 1), w * 0.35, w * rng:NextNumber(0.5, 0.8)),
			CFrame.new(pos + Vector3.new(rng:NextNumber(-w * 0.5, w * 0.5), rng:NextNumber(-1, 1), rng:NextNumber(-w * 0.3, w * 0.3))),
			Color3.new(1, 1, 1), Mat.SmoothPlastic, { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 0.15 })
	end
	m.Parent = parent
end

local function skyreach(folder, z)
	local rng = Random.new(z.Seed)
	gate(folder, z)
	camp(folder, z, Color3.fromRGB(150, 190, 235))
	local away = -towardHub(z.Pos)
	local perp = Vector3.new(-away.Z, 0, away.X)
	-- wind banners
	for i = 1, 6 do
		local p = ringPos(z, rng, 33, 40)
		Kit.cyl(folder, "BannerPole", 12, 0.4, CFrame.new(p + Vector3.new(0, 6, 0)), C.WoodDark, Mat.Wood)
		Kit.part(folder, "Banner", Vector3.new(0.15, 3.2, 5), CFrame.new(p + Vector3.new(0, 10, 2.6)),
			if i % 2 == 0 then z.Accent else Color3.fromRGB(240, 120, 90), Mat.Fabric, { CanCollide = false })
	end
	-- giant nests with eggs
	for _, off in { Vector3.new(0, 0, 0), perp * 15 } do
		local c = z.Pos + away * 14 - perp * 6 + off
		for i = 1, 14 do
			local a = i / 14 * math.pi * 2
			Kit.rod(folder, "Twig", c + Vector3.new(math.cos(a) * 4.5, 0.5, math.sin(a) * 4.5),
				c + Vector3.new(math.cos(a + 0.5) * 5.5, 1.3, math.sin(a + 0.5) * 5.5), 0.45, C.WoodDark, Mat.Wood, { CanCollide = false })
		end
		for i = 1, 3 do
			local a = i * 2.1
			Kit.ball(folder, "NestEgg", 2.6, c + Vector3.new(math.cos(a) * 1.3, 1.5, math.sin(a) * 1.3), Color3.fromRGB(240, 232, 205), Mat.SmoothPlastic)
		end
	end
	-- lookout tower
	local t = z.Pos + away * 26 + perp * 12
	for _, sx in { -2.5, 2.5 } do
		for _, sz in { -2.5, 2.5 } do
			Kit.cyl(folder, "TowerLeg", 12, 0.7, CFrame.new(t + Vector3.new(sx, 6, sz)), C.WoodDark, Mat.Wood)
		end
	end
	Kit.part(folder, "TowerDeck", Vector3.new(7, 0.5, 7), CFrame.new(t + Vector3.new(0, 11.5, 0)), C.WoodLight, Mat.WoodPlanks)
	Kit.part(folder, "TowerRoof", Vector3.new(8, 0.4, 8), CFrame.new(t + Vector3.new(0, 16, 0)), Color3.fromRGB(190, 90, 70), Mat.Fabric)
	-- clouds
	for _ = 1, 10 do
		local p = z.Pos + Vector3.new(rng:NextNumber(-70, 70), rng:NextNumber(34, 70), rng:NextNumber(-70, 70))
		cloud(folder, p, rng:NextNumber(18, 34), rng)
	end
end

local function abyssal(folder, z)
	local rng = Random.new(z.Seed)
	gate(folder, z)
	camp(folder, z, Color3.fromRGB(60, 90, 190))
	-- glowing crystals
	for i = 1, 16 do
		local p = ringPos(z, rng, 32, 44)
		local h = rng:NextNumber(3, 7)
		local c = Kit.part(folder, "Crystal", Vector3.new(1.3, h, 1.3),
			CFrame.new(p + Vector3.new(0, h / 2, 0)) * CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, 6.28), rng:NextNumber(-0.25, 0.25)),
			Color3.fromRGB(70, 150, 255):Lerp(Color3.fromRGB(120, 90, 255), rng:NextNumber()), Mat.Neon)
		if i % 3 == 0 then
			Kit.light(c, Color3.fromRGB(80, 140, 255), 16, 1.2)
		end
	end
	-- kelp
	for _ = 1, 18 do
		local p = ringPos(z, rng, 31, 46)
		local h = rng:NextNumber(7, 13)
		local tip = p + Vector3.new(rng:NextNumber(-2, 2), h, rng:NextNumber(-2, 2))
		Kit.rod(folder, "Kelp", p, tip, 0.8, Color3.fromRGB(30, 110, 90), Mat.Grass, { CanCollide = false })
	end
	-- giant ribcage
	local away = -towardHub(z.Pos)
	local lateral = Vector3.new(-away.Z, 0, away.X)
	local base = z.Pos + away * 21 - lateral * 12
	for k = 0, 3 do
		local c = base + away * (k * 5)
		local prev
		for s = 0, 9 do
			local th = s / 9 * math.pi
			local p = c + lateral * (math.cos(th) * 9) + Vector3.new(0, math.sin(th) * 8, 0) + lateral * 9
			if prev then
				Kit.rod(folder, "Rib", prev, p, 1.1, C.Bone, Mat.SmoothPlastic)
			end
			prev = p
		end
	end
	Kit.rod(folder, "Spine", base + away * -2 + lateral * 9 + Vector3.new(0, 0.6, 0), base + away * 18 + lateral * 9 + Vector3.new(0, 0.6, 0), 1.6, C.Bone, Mat.SmoothPlastic)
	for _, a in { 0.7, 2.4 } do
		Kit.lamp(folder, z.Pos + towardHub(z.Pos) * 36 + Vector3.new(math.cos(a) * 7, 0, math.sin(a) * 7), Color3.fromRGB(110, 160, 255))
	end
end

local function leviathan(folder, z)
	local rng = Random.new(z.Seed)
	camp(folder, z, Color3.fromRGB(30, 140, 150))
	-- the Megalodon's jaws: an arch of teeth over the path, in the plane across it
	local hubDir = towardHub(z.Pos)
	local lateral = Vector3.new(-hubDir.Z, 0, hubDir.X)
	local c = z.Pos + hubDir * 40
	local centre = c + Vector3.new(0, 1, 0)
	for i = 0, 13 do
		local th = math.rad(12 + i / 13 * 156)
		local p = c + lateral * (math.cos(th) * 9) + Vector3.new(0, math.sin(th) * 9, 0)
		local inward = (centre - p).Unit
		Kit.part(folder, "Tooth", Vector3.new(1.5, 1.5, 4.6), CFrame.lookAt(p + inward * 2.3, centre), C.Bone, Mat.SmoothPlastic)
	end
	for _, s in { -1, 1 } do
		Kit.ball(folder, "JawEnd", 3.2, c + lateral * (s * 10), C.Bone, Mat.SmoothPlastic)
		local light = Kit.part(folder, "JawGlow", Vector3.new(0.6, 0.6, 0.6), CFrame.new(c + lateral * (s * 9.5) + Vector3.new(0, 4, 0)), z.Accent, Mat.Neon, { CanCollide = false })
		Kit.light(light, z.Accent, 14, 1)
	end
	-- a Basilosaurus skeleton on the far side, bone spires and teal lamps
	local away = -hubDir
	Kit.skeleton(folder, CFrame.lookAt(z.Pos + away * 36 + lateral * 6, z.Pos + away * 36 + lateral * 6 + lateral), 1.9, false)
	for _ = 1, 8 do
		local p = ringPos(z, rng, 32, 46)
		local h = rng:NextNumber(5, 11)
		Kit.part(folder, "Spire", Vector3.new(1.8, h, 1.8),
			CFrame.new(p + Vector3.new(0, h / 2, 0)) * CFrame.Angles(rng:NextNumber(-0.15, 0.15), 0, rng:NextNumber(-0.15, 0.15)), C.Bone, Mat.SmoothPlastic)
	end
	for _ = 1, 8 do
		Kit.rock(folder, ringPos(z, rng, 33, 47), rng:NextNumber(3, 5.5), Color3.fromRGB(70, 74, 80), Mat.Basalt, rng)
	end
end

-------------------------------------------------------------------------
-- Hub plaza
-------------------------------------------------------------------------

local function hub(folder)
	local rng = Random.new(7)
	Kit.cyl(folder, "PlazaFloor", 0.3, 36, CFrame.new(HUB.X, 0.15, HUB.Z), C.Stone, Mat.Cobblestone)
	Kit.cyl(folder, "PlazaRing", 0.4, 12, CFrame.new(HUB.X, 0.2, HUB.Z), Color3.fromRGB(40, 200, 210), Mat.Neon, { Transparency = 0.2 })
	Kit.cyl(folder, "PlazaCore", 0.5, 8, CFrame.new(HUB.X, 0.25, HUB.Z), C.StoneDark, Mat.Slate)
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2 + 0.4
		Kit.lamp(folder, HUB + Vector3.new(math.cos(a) * 16, 0, math.sin(a) * 16), Color3.fromRGB(110, 230, 235))
	end
	for _, a in { 2.2, 4.0 } do
		Kit.bench(folder, CFrame.new(HUB + Vector3.new(math.cos(a) * 11, 0, math.sin(a) * 11)) * CFrame.Angles(0, -a - math.pi / 2, 0))
	end
	-- welcome board
	local at = HUB + Vector3.new(-14, 0, 22)
	for _, sx in { -3.2, 3.2 } do
		Kit.part(folder, "BoardPost", Vector3.new(0.6, 6, 0.6), CFrame.new(at + Vector3.new(sx, 3, 0)), C.WoodDark, Mat.Wood)
	end
	local board = Kit.part(folder, "WelcomeBoard", Vector3.new(8, 3.4, 0.4), CFrame.new(at + Vector3.new(0, 5.6, 0)), C.WoodDark, Mat.WoodPlanks)
	Kit.sign(board, Enum.NormalId.Front, "WORLD 2\nSEAS & SKIES")
	Kit.sign(board, Enum.NormalId.Back, "WORLD 2\nSEAS & SKIES")
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		Kit.palm(folder, HUB + Vector3.new(math.cos(a) * rng:NextNumber(22, 28), 0, math.sin(a) * rng:NextNumber(22, 28)) * Vector3.new(1, 0, 0.6), rng:NextNumber(0.9, 1.2), rng)
	end
end

-------------------------------------------------------------------------
-- Portals
-------------------------------------------------------------------------

local function portal(parent, name: string, pos: Vector3, dir: Vector3, world: number, toWorld: number, title: string, color: Color3)
	local m = Instance.new("Model")
	m.Name = name
	local cf = CFrame.lookAt(pos, pos + dir)
	Kit.cyl(m, "Base", 0.6, 24, CFrame.new(pos + Vector3.new(0, 0.3, 0)), C.Stone, Mat.Cobblestone)
	for _, sx in { -1, 1 } do
		Kit.part(m, "Pillar", Vector3.new(2.6, 15, 2.6), cf * CFrame.new(sx * 7.5, 7.5, 0), C.StoneDark, Mat.Slate)
		local gem = Kit.ball(m, "Gem", 2.2, (cf * CFrame.new(sx * 7.5, 18.4, 0)).Position, color, Mat.Neon)
		Kit.light(gem, color, 18, 1.5)
	end
	local lintel = Kit.part(m, "Lintel", Vector3.new(19, 3, 2.6), cf * CFrame.new(0, 16.5, 0), C.StoneDark, Mat.Slate)
	Kit.sign(lintel, Enum.NormalId.Front, title, Color3.fromRGB(255, 255, 255), nil, true)
	Kit.sign(lintel, Enum.NormalId.Back, title, Color3.fromRGB(255, 255, 255), nil, true)
	for i = 1, 24 do
		local a = i / 24 * math.pi * 2
		Kit.part(m, "RingSegment", Vector3.new(1, 2.9, 1.2), cf * CFrame.new(math.cos(a) * 6, 7.5 + math.sin(a) * 6, 0) * CFrame.Angles(0, 0, a), color, Mat.Neon)
	end
	local surface = Kit.cyl(m, "Surface", 0.4, 11.4, cf * CFrame.new(0, 7.5, 0) * CFrame.Angles(math.pi / 2, 0, 0), color, Mat.Neon, { Transparency = 0.55, CanCollide = false, CanQuery = false })
	Kit.light(surface, color, 24, 2)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(color)
	sparks.Size = NumberSequence.new(0.6)
	sparks.Lifetime = NumberRange.new(1, 2)
	sparks.Rate = 18
	sparks.Speed = NumberRange.new(1, 3)
	sparks.SpreadAngle = Vector2.new(60, 60)
	sparks.LightEmission = 1
	sparks.Parent = surface
	-- the part that carries the prompt (TravelService) and the landing spot
	local pad = Kit.part(m, "Pad", Vector3.new(10, 12, 3), cf * CFrame.new(0, 6.5, 0), color, Mat.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false })
	local arrivalAt = pos + dir * 10 + Vector3.new(0, 0.5, 0)
	Kit.part(m, "Arrival", Vector3.new(2, 1, 2), CFrame.lookAt(arrivalAt, arrivalAt + dir * 10), color, Mat.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false })
	m.PrimaryPart = pad
	m:SetAttribute("World", world)
	m:SetAttribute("ToWorld", toWorld)
	CollectionService:AddTag(m, "WorldPortal")
	m.Parent = parent
	return m
end

local function groundY(x: number, z: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { T }
	local hit = workspace:Raycast(Vector3.new(x, 120, z), Vector3.new(0, -240, 0), params)
	return if hit then hit.Position.Y else 0
end

-------------------------------------------------------------------------
-- Dig spots
-------------------------------------------------------------------------

local function ensureSpot(z)
	local digZones = workspace:FindFirstChild("DigZones")
	assert(digZones, "Workspace.DigZones is missing")
	if digZones:FindFirstChild(z.Spot) then
		return
	end
	local spot = Instance.new("Model")
	spot.Name = z.Spot
	local bp = z.Pos + Vector3.new(5.5, 0, -5.5)
	local post = Kit.part(spot, "SignPost", Vector3.new(0.4, 5, 0.4), CFrame.new(bp.X, 2.5, bp.Z), Color3.fromRGB(90, 60, 35), Mat.Wood)
	post.Anchored = true
	local at = Vector3.new(bp.X, 4.6, bp.Z)
	Kit.part(spot, "SignBoard", Vector3.new(4.5, 1.6, 0.3), CFrame.lookAt(at, at + towardHub(z.Pos)), Color3.fromRGB(90, 60, 50), Mat.WoodPlanks)
	spot:SetAttribute("ZoneID", z.Id)
	spot.WorldPivot = CFrame.new(z.Pos.X, 0.4, z.Pos.Z)
	CollectionService:AddTag(spot, "ExcavationSpot")
	spot.Parent = digZones
end

-------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------

function World2.buildMap()
	local map = Kit.folder(workspace, "Map")
	local root = Kit.fresh(map, "World2")
	hub(Kit.fresh(root, "Hub"))
	task.wait()
	coral(Kit.fresh(root, "CoralLagoon"), ZONES[1])
	task.wait()
	skyreach(Kit.fresh(root, "SkyreachCliffs"), ZONES[2])
	task.wait()
	abyssal(Kit.fresh(root, "AbyssalTrench"), ZONES[3])
	task.wait()
	leviathan(Kit.fresh(root, "LeviathansReach"), ZONES[4])
	task.wait()

	-- dig spots, then their mounds (after the dressing, so they avoid it)
	local spotNames = {}
	for _, z in ZONES do
		ensureSpot(z)
		table.insert(spotNames, z.Spot)
	end
	ZonesBuild.buildMounds(spotNames)
	ZonesBuild.paintSigns()

	-- portals
	local portals = Kit.fresh(map, "Portals")
	local p1 = Vector3.new(PORTAL1_POS.X, groundY(PORTAL1_POS.X, PORTAL1_POS.Z), PORTAL1_POS.Z)
	local nature = map:FindFirstChild("Nature")
	if nature then
		for _, d in nature:GetDescendants() do
			if d:IsA("Model") and (flat(d:GetPivot().Position) - flat(p1)).Magnitude < 14 then
				d:Destroy()
			end
		end
	end
	portal(portals, "World1Portal", p1, Vector3.new(-1, 0, -0.4).Unit, 1, 2, "WORLD 2 · SEAS & SKIES", Color3.fromRGB(40, 210, 220))
	local p2 = HUB + Vector3.new(0, 0, -12)
	portal(portals, "World2Portal", Vector3.new(p2.X, groundY(p2.X, p2.Z), p2.Z), Vector3.new(0, 0, 1), 2, 1, "BACK TO WORLD 1", Color3.fromRGB(255, 190, 80))
	print("[MapBuild] World 2 map built.")
end

function World2.build()
	World2.buildTerrain()
	World2.buildMap()
end

return World2
