--!nocheck
--[[
	MapBuild.World2 — the World 2 island (seas and skies), 700 studs east of World 1, and the
	two portals between the worlds. "Studded blocky low-poly": toy bricks with studs, made in Blender.

	  World2.build()        everything below, in order
	  World2.buildTerrain() the sea and the Terrain floor (rectangles from World2IslandData.Land)
	  World2.buildMap()     brick island + scenery (World2Island), hub plaza, gates, dig spots + dirt mounds, portals

	Layout (hub H = (700, 10); north = +Z, like World 1):
	  hub + Coral Lagoon (700, 86) in the middle, Skyreach Cliffs (564, 139) west, Abyssal Trench (836, 139) east,
	  Leviathan's Reach (700, 251) north over the bone bridge; wooden bridges join the islands, a pier goes south.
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
local Island = require(script.Parent.World2Island)
local Data = require(script.Parent.World2IslandData)
local C = Kit.Colors
local Mat = Enum.Material
local T = workspace.Terrain

-- A plain FillBlock only makes whole voxels, and a voxel row that ends at 0 shows its surface
-- at Y = 2 (checked with raycasts). World 1's ground is half-filled voxels (surface exactly 0),
-- so after the fills smoothTop() halves every top row.
local World2 = {}

World2.Hub = Vector3.new(700, 0, 10)
local HUB = World2.Hub

local ZONES = {
	{ Id = "CORAL_LAGOON", Spot = "CoralLagoonSpot", Pos = Vector3.new(700, 0, 86),
		Accent = Color3.fromRGB(40, 200, 210), Gate = "CORAL LAGOON · LV 40", GateMat = Mat.Wood },
	{ Id = "SKYREACH_CLIFFS", Spot = "SkyreachCliffsSpot", Pos = Vector3.new(564, 0, 139), Bridge = "B_CORAL_SKY",
		Accent = Color3.fromRGB(200, 215, 245), Gate = "SKYREACH CLIFFS · LV 50", GateMat = Mat.Marble },
	{ Id = "ABYSSAL_TRENCH", Spot = "AbyssalTrenchSpot", Pos = Vector3.new(836, 0, 139), Bridge = "B_CORAL_TRENCH",
		Accent = Color3.fromRGB(70, 120, 230), Gate = "ABYSSAL TRENCH · LV 60", GateMat = Mat.Slate },
	{ Id = "LEVIATHANS_REACH", Spot = "LeviathansReachSpot", Pos = Vector3.new(700, 0, 251), Bridge = "B_CORAL_LEV",
		Accent = Color3.fromRGB(40, 200, 170), Gate = "LEVIATHAN'S REACH · LV 70", GateMat = Mat.Slate },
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
-- Terrain: the sea, and a flat floor under every land brick
-------------------------------------------------------------------------
--- Halves the top voxel of every column whose top row is the ground row (voxel row −4…0),
--- so the visible surface is at Y = 0 like World 1. Only touches the island's box.
function World2.smoothTop()
	local minX, maxX, minZ, maxZ = 432, 960, -48, 388
	for cx = minX, maxX - 1, 64 do
		for cz = minZ, maxZ - 1, 64 do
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
	T:FillBlock(CFrame.new(696, 18, 170), Vector3.new(528, 104, 436), Enum.Material.Air)
	T:FillBlock(CFrame.new(696, -34, 170), Vector3.new(528, 4, 436), Enum.Material.Sand)
	T:FillBlock(CFrame.new(696, -19, 170), Vector3.new(528, 26, 436), Enum.Material.Water)
end

function World2.buildTerrain()
	World2.clearTerrain()
	task.wait()
	for i, r in Data.Land do
		local x0, z0, x1, z1, y = r[1], r[2], r[3], r[4], r[5]
		local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
		local nearHub = (Vector2.new(cx, cz) - Vector2.new(HUB.X, HUB.Z)).Magnitude < 24
		T:FillBlock(CFrame.new(cx, (y - 24) / 2, cz), Vector3.new(x1 - x0, y + 24, z1 - z0), if nearHub then Mat.Grass else Mat.Sand)
		if i % 40 == 0 then
			task.wait()
		end
	end
	task.wait()
	World2.smoothTop()
	print("[MapBuild] World 2 terrain built.")
end

-------------------------------------------------------------------------
-- Gates (arches with the level) at the bridge landings
-------------------------------------------------------------------------

local function gate(parent, z, pos: Vector3, dir: Vector3)
	local cf = CFrame.lookAt(pos, pos + dir)
	local arch = Kit.arch(parent, cf, 9, z.Gate, C.Wood, z.GateMat)
	for _, sx in { -1, 1 } do
		local crack = Kit.part(arch, "Glow", Vector3.new(0.3, 7, 0.3), cf * CFrame.new(sx * 4.5, 4.5, -0.75), z.Accent, Mat.Neon, { CanCollide = false })
		Kit.light(crack, z.Accent, 10, 1)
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
	-- always rebuilt, so a moved island takes its spot (and mounds) along
	local old = digZones:FindFirstChild(z.Spot)
	if old then
		old:Destroy()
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
	Island.build(root)
	hub(Kit.fresh(root, "Hub"))
	task.wait()

	-- gates: the lagoon's at the neck towards the hub, the others where each bridge lands
	local gates = Kit.fresh(root, "Gates")
	gate(gates, ZONES[1], Vector3.new(700, 0, 40), Vector3.new(0, 0, 1))
	for _, z in ZONES do
		local g = z.Bridge and Data.Gates[z.Bridge]
		if g then
			gate(gates, z, Vector3.new(g.x, 0, g.z), Vector3.new(g.dx, 0, g.dz))
		end
	end
	task.wait()

	-- dig spots, then their mounds (after the scenery, so they avoid it)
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