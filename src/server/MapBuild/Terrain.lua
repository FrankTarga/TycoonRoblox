--!nocheck
--[[
	MapBuild.Terrain â€” island, beach, sea, river, paths and the ground of each zone.
	The grass surface is at Y = 0 (plot floors sit at 0.1). Clears all Terrain first.
	Edit-time only; see Kit.lua for how to run it.
]]

local Kit = require(script.Parent.Kit)

local T = workspace.Terrain
local M = Enum.Material

local Terrain = {}

-- Smooth terrain puts the surface of a fill that ends at Y = h at h + 2 (4-stud voxels),
-- so every fill is shifted down by 2: "top at 0" in this file is a surface at Y = 0.
local SHIFT = -2

local function block(x, z, sx, sz, y0, y1, mat, yaw)
	T:FillBlock(CFrame.new(x, (y0 + y1) / 2 + SHIFT, z) * CFrame.Angles(0, yaw or 0, 0), Vector3.new(sx, y1 - y0, sz), mat)
end

local function disc(x, z, r, y0, y1, mat)
	T:FillCylinder(CFrame.new(x, (y0 + y1) / 2 + SHIFT, z), y1 - y0, r, mat)
end

local function ball(pos: Vector3, r: number, mat)
	T:FillBall(pos + Vector3.new(0, SHIFT, 0), r, mat)
end

--- Rounded rectangle footprint (x0..x1, z0..z1, corner radius r) between y0 and y1.
local function roundRect(x0, x1, z0, z1, r, y0, y1, mat)
	block((x0 + x1) / 2, (z0 + z1) / 2, x1 - x0 - 2 * r, z1 - z0, y0, y1, mat)
	block((x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0 - 2 * r, y0, y1, mat)
	for _, cx in { x0 + r, x1 - r } do
		for _, cz in { z0 + r, z1 - r } do
			disc(cx, cz, r, y0, y1, mat)
		end
	end
end

--- Solid strip along a segment (used to carve: air, water).
local function strip(a: Vector2, b: Vector2, w: number, y0: number, y1: number, mat)
	local mid = (a + b) / 2
	local d = b - a
	local yaw = math.atan2(d.X, d.Y)
	block(mid.X, mid.Y, w, d.Magnitude + w * 0.6, y0, y1, mat, yaw)
end

-------------------------------------------------------------------------
-- Painting: changes only the material of the solid voxels near the ground
-- (Y −8..4), keeping their occupancy, so the surface height never changes.
-------------------------------------------------------------------------

local function paint(minX, maxX, minZ, maxZ, test: (number, number) -> boolean, mat)
	local region = Region3.new(Vector3.new(minX - 4, -8, minZ - 4), Vector3.new(maxX + 4, 4, maxZ + 4)):ExpandToGrid(4)
	local mats, occ = T:ReadVoxels(region, 4)
	local size = mats.Size
	local origin = region.CFrame.Position - region.Size / 2
	for ix = 1, size.X do
		local cx = origin.X + (ix - 0.5) * 4
		for iz = 1, size.Z do
			local cz = origin.Z + (iz - 0.5) * 4
			if test(cx, cz) then
				for iy = 1, size.Y do
					local m = mats[ix][iy][iz]
					if occ[ix][iy][iz] > 0 and m ~= M.Air and m ~= M.Water then
						mats[ix][iy][iz] = mat
					end
				end
			end
		end
	end
	T:WriteVoxels(region, 4, mats, occ)
end

local function paintDisc(x, z, r, mat)
	paint(x - r, x + r, z - r, z + r, function(cx, cz)
		return (cx - x) ^ 2 + (cz - z) ^ 2 <= r * r
	end, mat)
end

local function paintStrip(a: Vector2, b: Vector2, w: number, mat)
	paint(math.min(a.X, b.X) - w, math.max(a.X, b.X) + w, math.min(a.Y, b.Y) - w, math.max(a.Y, b.Y) + w, function(cx, cz)
		return Kit.distToSegment(Vector2.new(cx, cz), a, b) <= w / 2
	end, mat)
end

local function paintRect(x, z, sx, sz, yaw, mat)
	local r = math.max(sx, sz)
	local c, s = math.cos(yaw), math.sin(yaw)
	paint(x - r, x + r, z - r, z + r, function(cx, cz)
		local dx, dz = cx - x, cz - z
		local lx, lz = dx * c - dz * s, dx * s + dz * c
		return math.abs(lx) <= sx / 2 and math.abs(lz) <= sz / 2
	end, mat)
end

local function setColors()
	T:SetMaterialColor(M.Grass, Color3.fromRGB(92, 156, 64))
	T:SetMaterialColor(M.LeafyGrass, Color3.fromRGB(86, 150, 62))
	T:SetMaterialColor(M.Ground, Color3.fromRGB(176, 140, 98))
	T:SetMaterialColor(M.Mud, Color3.fromRGB(120, 92, 64))
	T:SetMaterialColor(M.Sand, Color3.fromRGB(232, 210, 160))
	T:SetMaterialColor(M.Sandstone, Kit.Colors.Sandstone)
	T:SetMaterialColor(M.Rock, Color3.fromRGB(128, 120, 110))
	T:SetMaterialColor(M.Basalt, Color3.fromRGB(52, 48, 50))
	T:SetMaterialColor(M.CrackedLava, Color3.fromRGB(255, 96, 32))
	T:SetMaterialColor(M.Snow, Color3.fromRGB(240, 246, 255))
	T:SetMaterialColor(M.Glacier, Color3.fromRGB(160, 214, 245))
	T:SetMaterialColor(M.Cobblestone, Color3.fromRGB(170, 162, 150))
	T:SetMaterialColor(M.Pavement, Color3.fromRGB(196, 188, 174))
	T.WaterColor = Color3.fromRGB(40, 150, 190)
	T.WaterTransparency = 0.35
	T.WaterReflectance = 0.6
	T.WaterWaveSize = 0.12
	T.WaterWaveSpeed = 8
	T.Decoration = true
	pcall(function() T.GrassLength = 0.35 end) -- short, tidy lawn (default blades hide the paths)
end

function Terrain.build()
	T:Clear()
	setColors()

	-- Sea and its sandy floor, in tiles (one huge fill is silently cut short)
	for tx = -2, 2 do
		for tz = -2, 2 do
			block(tx * 320, 45 + tz * 320, 320, 320, -40, -30, M.Sand)
			block(tx * 320, 45 + tz * 320, 320, 320, -30, -4, M.Water)
		end
		task.wait()
	end

	-- Beach rings (lower, wider) then the grass island on top
	roundRect(-246, 246, -141, 253, 70, -40, -7, M.Sand)
	roundRect(-230, 230, -125, 237, 60, -40, -2, M.Sand)
	task.wait()
	roundRect(-212, 212, -106, 218, 46, -40, 0, M.Grass)
	task.wait()

	-- Green cliffs on the volcano-side coast (concept: top-left)
	for _, c in { { 205, -20, 26 }, { 210, 40, 30 }, { 200, 150, 30 }, { 188, 200, 24 } } do
		ball(Vector3.new(c[1], -6, c[2]), c[3], M.Rock)
		ball(Vector3.new(c[1] + 4, 2, c[2]), c[3] * 0.7, M.Grass)
	end
	task.wait()

	-- ── 1. Geometry ────────────────────────────────────────────────────
	-- A2 Desert Canyon: layered sandstone cliffs on three sides
	-- Offsets below are written for a zone east of A1; `s` mirrors them to its real side.
	local a2 = Kit.Zones.DesertCanyonSpot
	local s = math.sign(a2.X)
	for _, c in {
		{ 40, -20, 22, 36, 18 }, { 44, 20, 26, 34, 22 }, { 22, 46, 34, 22, 20 }, { -8, 50, 26, 18, 14 },
		{ 70, 10, 40, 60, 30 }, { 60, 70, 46, 40, 26 }, { 90, 110, 60, 50, 34 }, { 70, -40, 34, 30, 16 },
		{ 30, -42, 26, 16, 12 },
	} do
		local x, z = a2.X + c[1] * s, a2.Z + c[2]
		local yaw = math.rad(((c[1] * 7) % 40 - 20) * s)
		block(x, z, c[3], c[4], -4, c[5], M.Sandstone, yaw)
		block(x, z, c[3] - 4, c[4] - 4, c[5], c[5] + 3, M.Sand, yaw)
		task.wait()
	end
	-- the fissure crossed by the rope bridge
	strip(Vector2.new(a2.X + 18 * s, a2.Z - 30), Vector2.new(a2.X + 26 * s, a2.Z + 30), 5, -14, 2, M.Air)

	-- A4 Volcanic Ridge: a volcano behind the field (towards the coast), basalt outcrops
	local a4 = Kit.Zones.VolcanicRidgeSpot
	local v = math.sign(a4.X)
	local vx, vz = a4.X + 50 * v, a4.Z + 45
	for i = 0, 7 do
		disc(vx, vz, 52 - i * 6, -4, 4 + i * 6, if i % 3 == 2 then M.Rock else M.Basalt)
		task.wait()
	end
	disc(vx, vz, 9, 30, 52, M.Air) -- crater
	disc(vx, vz, 9, 30, 40, M.CrackedLava)
	local _, flows = Kit.volcano()
	for _, pts in flows do -- lava down the cone, towards the field
		for _, p in pts do
			ball(Vector3.new(p.X, p.Y, p.Z), 3, M.CrackedLava)
		end
	end
	for _, c in { { -32, -26, 8 }, { -38, 8, 9 }, { -22, 34, 7 }, { 22, 36, 7 }, { 36, 24, 6 } } do
		ball(Vector3.new(a4.X - c[1] * v, -2, a4.Z + c[2]), c[3], M.Basalt)
	end
	task.wait()

	-- A3 Frozen Tundra: glacier walls and peaks behind
	local a3 = Kit.Zones.FrozenTundraSpot
	for _, c in { { -44, 10, 18, 12 }, { 44, 6, 18, 10 }, { -30, 42, 22, 16 }, { 30, 44, 22, 18 }, { 0, 58, 28, 22 }, { -60, 40, 22, 14 }, { 62, 36, 20, 12 } } do
		ball(Vector3.new(a3.X + c[1], c[4] - c[3], a3.Z + c[2]), c[3], M.Glacier)
		ball(Vector3.new(a3.X + c[1], c[4] - c[3] + 4, a3.Z + c[2] - 2), c[3] * 0.85, M.Snow)
		task.wait()
	end
	-- snowy mountains on the north edge
	for _, c in { { -70, 205, 40 }, { -10, 215, 46 }, { 50, 210, 42 }, { 110, 200, 34 } } do
		ball(Vector3.new(c[1], -8, c[2]), c[3], M.Rock)
		ball(Vector3.new(c[1], 4, c[2] - 4), c[3] * 0.72, M.Snow)
		task.wait()
	end

	-- River: carved channel, water just below the grass
	for i = 1, #Kit.River - 1 do
		strip(Kit.River[i], Kit.River[i + 1], 11, -9, 2, M.Air)
		strip(Kit.River[i], Kit.River[i + 1], 11, -12, -9, M.Mud)
		strip(Kit.River[i], Kit.River[i + 1], 11, -9, -1.5, M.Water)
	end
	disc(Kit.River[1].X, Kit.River[1].Y, 10, -9, 2, M.Air)
	disc(Kit.River[1].X, Kit.River[1].Y, 10, -9, -1.5, M.Water)
	task.wait()

	-- ── 2. Paint (material only, the ground stays at Y = 0) ─────────────
	for _, p in Kit.Paths do
		paintStrip(p.a, p.b, p.w, M.Ground)
	end
	paintDisc(Kit.Plaza.X, Kit.Plaza.Z, Kit.PlazaRadius, M.Cobblestone)
	paintDisc(Kit.Plaza.X, Kit.Plaza.Z, 11, M.Pavement)
	for _, lot in Kit.Lots do
		paintRect(lot.X, lot.Z, 50, 48, 0, M.Mud)
	end
	task.wait()

	local a1 = Kit.Zones.BeginnerExcavationSpot
	paintDisc(a1.X, a1.Z, 27, M.Ground)
	paintDisc(a1.X - 14, a1.Z + 8, 10, M.Mud)
	paintDisc(a1.X + 15, a1.Z - 6, 8, M.Mud)

	paintDisc(a2.X, a2.Z, 36, M.Sand)
	paintRect(a2.X - 30 * s, a2.Z - 4, 26, 12, math.rad(20 * s), M.Sand) -- mouth towards A1

	paintDisc(a4.X, a4.Z, 36, M.Basalt)
	paintRect(a4.X - 30 * v, a4.Z - 4, 26, 12, math.rad(20 * v), M.Basalt)
	for _, c in { { -14, 6, 0.4 }, { 8, -10, -0.7 }, { 18, 12, 1.1 }, { -6, -22, 0.2 }, { 24, -4, -1.3 } } do
		paintStrip(Vector2.new(a4.X + c[1], a4.Z + c[2]),
			Vector2.new(a4.X + c[1] + math.sin(c[3]) * 14, a4.Z + c[2] + math.cos(c[3]) * 14), 3, M.CrackedLava)
	end
	task.wait()

	paintDisc(a3.X, a3.Z, 40, M.Snow)
	paintStrip(Vector2.new(0, 108), Vector2.new(0, 128), 12, M.Snow)

	for i = 1, #Kit.River - 1 do
		paintStrip(Kit.River[i], Kit.River[i + 1], 17, M.Mud) -- banks (water cells are skipped)
	end
	task.wait()

	print("[MapBuild] Terrain built.")
end

return Terrain
