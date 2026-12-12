--!nocheck
--[[
	MapBuild.Nature — trees, palms, bushes, rocks and flowers on the open grass.
	Only places things where a downward ray hits flat grass near Y = 0, and away from
	plots, paths, zones, the river and buildings (Kit.isFree). Deterministic (fixed seed).
	Run after Terrain, Plaza and Zones. Edit-time only; see Kit.lua.
]]

local Kit = require(script.Parent.Kit)

local Nature = {}

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include

local function grassAt(x: number, z: number): boolean
	params.FilterDescendantsInstances = { workspace.Terrain }
	local hit = workspace:Raycast(Vector3.new(x, 120, z), Vector3.new(0, -200, 0), params)
	return hit ~= nil
		and (hit.Material == Enum.Material.Grass or hit.Material == Enum.Material.LeafyGrass)
		and math.abs(hit.Position.Y) < 1.5 -- the open ground is at Y = 0
		and hit.Normal.Y > 0.95
end

local function sandAt(x: number, z: number): boolean
	params.FilterDescendantsInstances = { workspace.Terrain }
	local hit = workspace:Raycast(Vector3.new(x, 120, z), Vector3.new(0, -200, 0), params)
	-- beach only (mesa tops are sand too, but high up)
	return hit ~= nil and hit.Material == Enum.Material.Sand and hit.Position.Y > -3 and hit.Position.Y < 1.5
end

function Nature.build()
	local map = Kit.folder(workspace, "Map")
	local folder = Kit.fresh(map, "Nature")
	local trees = Kit.fresh(folder, "Trees")
	local small = Kit.fresh(folder, "Bushes")
	local rocks = Kit.fresh(folder, "Rocks")
	local flowers = Kit.fresh(folder, "Flowers")
	local rng = Random.new(2026)

	local placed = {}
	local function spaced(x, z, d)
		for _, p in placed do
			if (p - Vector2.new(x, z)).Magnitude < d then return false end
		end
		return true
	end

	-- Trees: denser near the island edge and between areas, a ring of them around the plots
	local count, tries = 0, 0
	while count < 230 and tries < 6000 do
		tries += 1
		local x, z = rng:NextNumber(-205, 205), rng:NextNumber(-104, 212)
		if Kit.isFree(x, z, 4) and grassAt(x, z) and spaced(x, z, 9) then
			table.insert(placed, Vector2.new(x, z))
			local edge = math.max(math.abs(x) / 205, (z < 45) and (-z + 45) / 167 or (z - 45) / 167)
			if rng:NextNumber() < 0.4 + edge * 0.3 then
				Kit.pine(trees, Vector3.new(x, 0, z), rng:NextNumber(0.9, 1.5), false)
			else
				Kit.tree(trees, Vector3.new(x, 0, z), rng:NextNumber(0.85, 1.4), rng)
			end
			count += 1
			if count % 40 == 0 then task.wait() end
		end
	end

	-- Palms on the beach
	local palms, ptries = 0, 0
	while palms < 34 and ptries < 4000 do
		ptries += 1
		local x, z = rng:NextNumber(-238, 238), rng:NextNumber(-155, 245)
		if sandAt(x, z) and spaced(x, z, 12) and Kit.isFree(x, z, 2) then
			table.insert(placed, Vector2.new(x, z))
			Kit.palm(trees, Vector3.new(x, -1.5, z), rng:NextNumber(0.8, 1.2), rng)
			palms += 1
		end
	end
	task.wait()

	-- Bushes, rocks and flower patches
	for i = 1, 170 do
		local x, z = rng:NextNumber(-205, 205), rng:NextNumber(-122, 212)
		if Kit.isFree(x, z, 1) and grassAt(x, z) then
			Kit.bush(small, Vector3.new(x, 0, z), rng:NextNumber(0.7, 1.3), rng)
		end
	end
	task.wait()
	for i = 1, 90 do
		local x, z = rng:NextNumber(-205, 205), rng:NextNumber(-122, 212)
		if Kit.isFree(x, z, 1) and grassAt(x, z) then
			Kit.rock(rocks, Vector3.new(x, 0, z), rng:NextNumber(1.2, 4), nil, nil, rng)
		end
	end
	task.wait()
	local palette = { Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 120, 160), Color3.fromRGB(240, 240, 255), Color3.fromRGB(170, 120, 255) }
	for i = 1, 70 do
		local x, z = rng:NextNumber(-200, 200), rng:NextNumber(-120, 205)
		if Kit.isFree(x, z, 0) and grassAt(x, z) then
			local ci = rng:NextInteger(1, #palette)
			local col = palette[ci]
			if not Kit.brick(flowers, ({ "FLOWER_Y", "FLOWER_P", "FLOWER_W", "FLOWER_V" })[ci], Vector3.new(x, 0, z), rng:NextNumber(0, 6.28), 1.2, nil) then
				for k = 1, 5 do
					Kit.ball(flowers, "Flower", rng:NextNumber(0.45, 0.7), Vector3.new(x + rng:NextNumber(-1.5, 1.5), 0.35, z + rng:NextNumber(-1.5, 1.5)), col, Enum.Material.SmoothPlastic, { CanCollide = false, CastShadow = false })
				end
			end
		end
	end

	-- Low fences along the road in front of the plots (between the plot entrances)
	local fences = Kit.fresh(folder, "RoadFences")
	for _, seg in { { -124, -96 }, { -84, -36 }, { -24, -4 }, { 4, 24 }, { 36, 84 }, { 96, 124 } } do
		Kit.fence(fences, Vector3.new(seg[1], 0, Kit.RoadZ + 5), Vector3.new(seg[2], 0, Kit.RoadZ + 5))
	end
	for x = -110, 110, 20 do
		if math.abs(x) > 8 then
			Kit.lamp(fences, Vector3.new(x, 0, Kit.RoadZ + 7))
		end
	end

	print(string.format("[MapBuild] Nature built: %d trees, %d palms.", count, palms))
end

return Nature
