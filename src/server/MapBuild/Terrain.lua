--!nocheck
--[[
	MapBuild.Terrain ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â island, beach, sea, river, paths and the ground of each zone.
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


-------------------------------------------------------------------------
-- Relief: smooth hills and mountains written voxel by voxel from a height
-- function, with partial occupancy at the surface (no lumps or loose voxels).
-- heightAt(x, z) -> surface Y or nil; matAt(x, y, z, h) -> material of a voxel.
-- Only adds ground (keeps the higher of old and new), and replaces sea water.
-------------------------------------------------------------------------

local function noise(x, z, scale, seed)
	return math.noise(x / scale, z / scale, seed or 0.37)
end

local function relief(minX, maxX, minZ, maxZ, maxH, heightAt, matAt)
	for cx = minX, maxX, 64 do
		for cz = minZ, maxZ, 64 do
			local region = Region3.new(Vector3.new(cx, -40, cz), Vector3.new(math.min(cx + 64, maxX), maxH + 8, math.min(cz + 64, maxZ))):ExpandToGrid(4)
			local mats, occ = T:ReadVoxels(region, 4)
			local size = mats.Size
			local org = region.CFrame.Position - region.Size / 2
			for ix = 1, size.X do
				local x = org.X + (ix - 0.5) * 4
				for iz = 1, size.Z do
					local z = org.Z + (iz - 0.5) * 4
					local h = heightAt(x, z)
					if h then
						for iy = 1, size.Y do
							local y0 = org.Y + (iy - 1) * 4
							local o = math.clamp((h + SHIFT - y0) / 4, 0, 1)
							if o > 0 then
								local old = mats[ix][iy][iz]
								if old == M.Water or o >= occ[ix][iy][iz] then
									occ[ix][iy][iz] = math.max(o, if old == M.Water then 0 else occ[ix][iy][iz])
									mats[ix][iy][iz] = matAt(x, y0 + 2, z, h)
								end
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

--- Height of a group of peaks { x, z, height, radius } (concave slopes, noisy ridges).
local function peaksHeight(list, x, z, rough)
	local best
	for _, p in list do
		local d = math.sqrt((x - p[1]) ^ 2 + (z - p[2]) ^ 2) / p[4]
		if d < 1 then
			local t = 1 - d
			local h = p[3] * t ^ 1.5 + noise(x, z, 14, p[1]) * rough * t
			if not best or h > best then
				best = h
			end
		end
	end
	return best
end

--- Bounds of a peak list (for the relief chunks).
local function peaksBounds(list)
	local x0, x1, z0, z1, h = math.huge, -math.huge, math.huge, -math.huge, 0
	for _, p in list do
		x0, x1 = math.min(x0, p[1] - p[4]), math.max(x1, p[1] + p[4])
		z0, z1 = math.min(z0, p[2] - p[4]), math.max(z1, p[2] + p[4])
		h = math.max(h, p[3] + 6)
	end
	return x0, x1, z0, z1, h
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
-- (Y Ã¢Ë†â€™8..4), keeping their occupancy, so the surface height never changes.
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
	T:SetMaterialColor(M.Slate, Color3.fromRGB(122, 124, 128))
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

	-- Ã¢â€â‚¬Ã¢â€â‚¬ 1. Geometry (smooth relief) Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
	-- Green cliffs on the volcano-side coast (concept: top-left)
	local cliffs = { { 226, -20, 24, 30 }, { 230, 40, 30, 32 }, { 222, 150, 30, 32 }, { 205, 200, 24, 28 } }
	local bx0, bx1, bz0, bz1, bh = peaksBounds(cliffs)
	relief(bx0, bx1, bz0, bz1, bh, function(x, z)
		return peaksHeight(cliffs, x, z, 3)
	end, function(x, y, z, h)
		-- grassy tops and gentle slopes, rock showing on the steep sides
		return if y > h - 5 + noise(x, z, 7, 1.9) * 3 then M.Grass else M.Slate
	end)

	-- A2 Desert Canyon: layered sandstone mesas on three sides
	-- Offsets below are written for a zone east of A1; `s` mirrors them to its real side.
	local a2 = Kit.Zones.DesertCanyonSpot
	local s = math.sign(a2.X)
	local mesas = {}
	for _, c in {
		{ 40, -20, 22, 36, 18 }, { 44, 20, 26, 34, 22 }, { 22, 46, 34, 22, 20 }, { -8, 50, 26, 18, 14 },
		{ 70, 10, 40, 60, 30 }, { 60, 70, 46, 40, 26 }, { 90, 110, 60, 50, 34 }, { 70, -40, 34, 30, 16 },
		{ 30, -42, 26, 16, 12 },
	} do
		table.insert(mesas, {
			x = a2.X + c[1] * s, z = a2.Z + c[2], sx = c[3], sz = c[4], h = c[5] + 3,
			yaw = math.rad(((c[1] * 7) % 40 - 20) * s),
		})
	end
	local function mesaHeight(x, z)
		local best
		for _, m in mesas do
			local dx, dz = x - m.x, z - m.z
			local c, sn = math.cos(m.yaw), math.sin(m.yaw)
			local lx, lz = dx * c - dz * sn, dx * sn + dz * c
			local e = math.max(math.abs(lx) - m.sx / 2, math.abs(lz) - m.sz / 2) + noise(x, z, 9, 3.1) * 3
			if e < 3 then
				local t = math.clamp((3 - e) / 6, 0, 1)
				local h = m.h * t ^ 0.55 + noise(x, z, 20, 5.7) * 1.5 * t
				if not best or h > best then
					best = h
				end
			end
		end
		return best
	end
	local mx0, mx1, mz0, mz1 = math.huge, -math.huge, math.huge, -math.huge
	for _, m in mesas do
		local r = math.max(m.sx, m.sz) * 0.75 + 6
		mx0, mx1 = math.min(mx0, m.x - r), math.max(mx1, m.x + r)
		mz0, mz1 = math.min(mz0, m.z - r), math.max(mz1, m.z + r)
	end
	relief(mx0, mx1, mz0, mz1, 44, mesaHeight, function(x, y, z, h)
		if y > h - 3 and h > 8 then
			return M.Sand
		end
		return if math.floor((y + noise(x, z, 16, 8.2) * 3) / 6) % 3 == 1 then M.Ground else M.Sandstone
	end)
	-- the fissure crossed by the rope bridge
	strip(Vector2.new(a2.X + 18 * s, a2.Z - 30), Vector2.new(a2.X + 26 * s, a2.Z + 30), 5, -14, 2, M.Air)

	-- A4 Volcanic Ridge: a volcano behind the field (towards the coast), basalt outcrops
	local a4 = Kit.Zones.VolcanicRidgeSpot
	local v = math.sign(a4.X)
	local top, flows = Kit.volcano()
	local vx, vz = top.X, top.Z
	local function nearFlow(x, z)
		local p = Vector2.new(x, z)
		for _, pts in flows do
			for i = 1, #pts - 1 do
				local w = 4.6 - i * 0.2 + noise(x, z, 5, 9.9) * 1.2
				if Kit.distToSegment(p, Vector2.new(pts[i].X, pts[i].Z), Vector2.new(pts[i + 1].X, pts[i + 1].Z)) < w then
					return true
				end
			end
		end
		return false
	end
	relief(vx - 64, vx + 64, vz - 64, vz + 64, 58, function(x, z)
		local d = math.sqrt((x - vx) ^ 2 + (z - vz) ^ 2)
		if d > 62 then
			return nil
		elseif d < 9 then
			return 40 + (d / 9) ^ 2 * 4 -- crater bowl, rim at 44
		end
		return 53 * (1 - d / 62) ^ 1.15 + noise(x, z, 11, 4.4) * 1.5 * math.min(1, (d - 9) / 8)
	end, function(x, y, z, h)
		local d = math.sqrt((x - vx) ^ 2 + (z - vz) ^ 2)
		if d < 9.5 or (y > h - 8 and nearFlow(x, z)) then
			return M.CrackedLava
		end
		return if math.floor((y + noise(x, z, 12, 2.2) * 4) / 9) % 3 == 2 then M.Rock else M.Basalt
	end)
	local outcrops = {}
	for _, c in { { -32, -26, 8 }, { -38, 8, 9 }, { -22, 34, 7 }, { 22, 36, 7 }, { 36, 24, 6 } } do
		table.insert(outcrops, { a4.X - c[1] * v, a4.Z + c[2], c[3] * 0.8, c[3] * 1.5 })
	end
	bx0, bx1, bz0, bz1, bh = peaksBounds(outcrops)
	relief(bx0, bx1, bz0, bz1, bh, function(x, z)
		return peaksHeight(outcrops, x, z, 1.5)
	end, function()
		return M.Basalt
	end)

	-- A3 Frozen Tundra: glacier walls behind the camp
	local a3 = Kit.Zones.FrozenTundraSpot
	local ice = {}
	for _, c in { { -44, 10, 18, 12 }, { 44, 6, 18, 10 }, { -30, 42, 22, 16 }, { 30, 44, 22, 18 }, { 0, 58, 28, 22 }, { -60, 40, 22, 14 }, { 62, 36, 20, 12 } } do
		table.insert(ice, { a3.X + c[1], a3.Z + c[2], c[4] + 4, c[3] * 1.25 })
	end
	bx0, bx1, bz0, bz1, bh = peaksBounds(ice)
	relief(bx0, bx1, bz0, bz1, bh, function(x, z)
		return peaksHeight(ice, x, z, 2)
	end, function(_, y, _, h)
		return if y > h - 3 then M.Snow else M.Glacier
	end)

	-- Snowy mountains on the north edge, rising from the sea
	local mountains = { { -120, 196, 40, 46 }, { -70, 208, 58, 54 }, { -10, 218, 74, 60 }, { 50, 212, 62, 54 }, { 110, 200, 46, 44 } }
	bx0, bx1, bz0, bz1, bh = peaksBounds(mountains)
	relief(bx0, bx1, bz0, bz1, bh, function(x, z)
		return peaksHeight(mountains, x, z, 5)
	end, function(x, y, z, h)
		if y > 30 + noise(x, z, 10, 6.6) * 7 or (h > 34 and y > h - 3) then
			return M.Snow
		end
		return M.Slate
	end)

	-- River: carved channel, water just below the grass
	for i = 1, #Kit.River - 1 do
		strip(Kit.River[i], Kit.River[i + 1], 11, -9, 2, M.Air)
		strip(Kit.River[i], Kit.River[i + 1], 11, -12, -9, M.Mud)
		strip(Kit.River[i], Kit.River[i + 1], 11, -9, -1.5, M.Water)
	end
	disc(Kit.River[1].X, Kit.River[1].Y, 10, -9, 2, M.Air)
	disc(Kit.River[1].X, Kit.River[1].Y, 10, -9, -1.5, M.Water)
	task.wait()

	-- Ã¢â€â‚¬Ã¢â€â‚¬ 2. Paint (material only, the ground stays at Y = 0) Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
	for _, p in Kit.Paths do
		paintStrip(p.a, p.b, p.w, M.Ground)
	end
	paintDisc(Kit.Plaza.X, Kit.Plaza.Z, Kit.PlazaRadius, M.Cobblestone)
	paintDisc(Kit.Plaza.X, Kit.Plaza.Z, 11, M.Pavement)
	for _, lot in Kit.Lots do
		paintRect(lot.X, lot.Z, 50, 48, 0, M.Mud)
	end
	-- Player plots: short grass, so the tall Grass decoration does not hide the machines.
	for _, x in { -90, -30, 30, 90 } do
		paintRect(x, -50, 54, 52, 0, M.LeafyGrass)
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
