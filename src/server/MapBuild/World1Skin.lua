--!nocheck
--[[
	MapBuild.World1Skin - World 1's ground in the same studded-brick style as World 2. It replaces the old Terrain:
	brick chunks (`Assets.World1Island`, visual only) over invisible collision blocks (`Workspace.Map.Island1Collision`),
	then the land Terrain under them is removed (water and the sea bed stay). Also dresses the first area as an
	excavation site (rope grid, dirt piles, tools). Meshes and data: blender/brick_world1.py. Edit-time only; the result
	is saved with the place. To rebuild the Terrain first use Terrain.build() and then run this again.
]]

local Kit = require(script.Parent.Kit)
local Data = require(script.Parent.World1SkinData)

local T = workspace.Terrain
local World1Skin = {}

local function chunks(map)
	local src = game:GetService("ReplicatedStorage").Assets.World1Island
	local folder = Kit.fresh(map, "Island1")
	for i, chunk in src:GetChildren() do
		local p = chunk:Clone()
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Parent = folder
		if i % 40 == 0 then
			task.wait()
		end
	end
	return folder
end

local function collision(map)
	local folder = Kit.fresh(map, "Island1Collision")
	for i, b in Data.Boxes do
		local x0, z0, x1, z1, top, bottom = b[1], b[2], b[3], b[4], b[5], b[6]
		local p = Instance.new("Part")
		p.Name = "Ground"
		p.Size = Vector3.new(x1 - x0, top - bottom, z1 - z0)
		p.CFrame = CFrame.new((x0 + x1) / 2, (top + bottom) / 2, (z0 + z1) / 2)
		p.Anchored = true
		p.Transparency = 1
		p.CastShadow = false
		p.CanTouch = false
		p.Parent = folder
		if i % 500 == 0 then
			task.wait()
		end
	end
end

--- Removes the solid Terrain (not water) of every 4-stud column that has brick ground, from the sea bed up.
function World1Skin.removeTerrain()
	local land = {}
	for _, b in Data.Boxes do
		for x = math.floor(b[1] / 4), math.ceil(b[3] / 4) - 1 do
			for z = math.floor(b[2] / 4), math.ceil(b[4] / 4) - 1 do
				land[x .. ":" .. z] = true
			end
		end
	end
	T.Decoration = false
	for cx = -216, 263, 64 do
		for cz = -104, 275, 64 do
			local region = Region3.new(Vector3.new(cx, -8, cz), Vector3.new(cx + 64, 96, cz + 64)):ExpandToGrid(4)
			local mats, occ = T:ReadVoxels(region, 4)
			local size = mats.Size
			local org = region.CFrame.Position - region.Size / 2
			for ix = 1, size.X do
				local vx = math.floor((org.X + (ix - 0.5) * 4) / 4)
				for iz = 1, size.Z do
					local vz = math.floor((org.Z + (iz - 0.5) * 4) / 4)
					if land[vx .. ":" .. vz] then
						for iy = 1, size.Y do
							if mats[ix][iy][iz] ~= Enum.Material.Water then
								mats[ix][iy][iz] = Enum.Material.Air
								occ[ix][iy][iz] = 0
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

--- The first area as an excavation site: a rope grid over the dig ground, spoil heaps and tools around it.
--- Skips any spot where something already stands.
local function dressing(parent)
	local folder = Kit.fresh(parent, "ExcavationDressing")
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { folder, parent, workspace.Map.Island1Collision, T }
	local function free(x, z, r)
		for _, part in workspace:GetPartBoundsInBox(CFrame.new(x, 2.5, z), Vector3.new(r * 2, 3.6, r * 2), overlap) do
			if part.CanCollide or part.Transparency < 0.9 then
				return false
			end
		end
		return true
	end
	local function place(name, x, z, yaw, f, r)
		if r == 0 or free(x, z, r) then
			Kit.brick(folder, name, Vector3.new(x, 0, z), yaw, f or 1, nil)
		end
	end
	-- grid of 10-stud squares (low, no collision)
	for _, z in { 47, 57, 67, 77 } do
		for _, x in { -10, 0, 10 } do
			place("ROPE", x, z, 0, 1, 0)
		end
	end
	for _, x in { -15, -5, 5, 15 } do
		for _, z in { 52, 62, 72 } do
			place("ROPE", x, z, math.pi / 2, 1, 0)
		end
	end
	for _, s in { { -24, 48, 1.1 }, { 24, 52, 0.9 }, { -23, 74, 0.8 }, { 23, 78, 1.2 }, { -18, 86, 0.9 }, { 18, 38, 1 }, { -19, 38, 0.8 } } do
		place("DIRT_PILE", s[1], s[2], s[1] + s[2], s[3], 2.5)
	end
	for _, s in { { -20, 56 }, { 21, 66 }, { -12, 82 }, { 12, 41 } } do
		place("SHOVEL", s[1], s[2], s[2], 1, 1)
		place("BUCKET", s[1] + 2.5, s[2] + 1.5, 0, 1, 1.2)
	end
end

function World1Skin.build()
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	if not (assets and assets:FindFirstChild("World1Island")) then
		warn("[MapBuild] Assets.World1Island is missing: the old ground stays.")
		return
	end
	local map = Kit.folder(workspace, "Map")
	local island = chunks(map)
	collision(map)
	World1Skin.removeTerrain()
	dressing(map)
	print(string.format("[MapBuild] World 1 studded ground built (%d chunks, %d ground blocks).", #island:GetChildren(), #Data.Boxes))
end

return World1Skin