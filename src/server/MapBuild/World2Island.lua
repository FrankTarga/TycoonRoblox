--!nocheck
--[[
	World 2 island in "studded blocky low-poly" style (toy bricks with studs, like the brick dinosaurs).

	Everything is made in Blender (blender/brick_island.py):
	  * Assets.World2Island  - 63 terrain chunks (4-stud bricks), already placed in world coordinates (place file only)
	  * Assets.World2Pieces  - scenery pieces (palms, tents, arches, nests, crystals, bone ribs, ...), one MeshPart each,
	                           placed at the origin; World2IslandData.Placements says where they go
	The bricks are visual only (no collision, no query). Walking is the Terrain floor at Y = 0 (World2.buildTerrain, from
	Data.Land), plus invisible collision blocks for the raised cliffs, the bridge decks and the bridge rails (Data.Boxes).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(script.Parent.World2IslandData)

local Island = {}

local LIGHTS = {
	TORCH = { Color3.fromRGB(255, 150, 60), 16, 1.4 },
	LAMP = { Color3.fromRGB(130, 235, 240), 22, 1.2 },
	CRYSTAL_B = { Color3.fromRGB(80, 150, 255), 14, 1.6 },
	CRYSTAL_G = { Color3.fromRGB(70, 240, 140), 14, 1.6 },
	CRYSTAL_P = { Color3.fromRGB(180, 110, 255), 14, 1.6 },
}

--- Clones the chunks, collision blocks and scenery into `parent` (e.g. Workspace.Map.World2).
function Island.build(parent: Instance)
	for _, name in { "Island", "IslandCollision", "Scenery" } do
		local old = parent:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local chunksTemplate = assets and assets:FindFirstChild("World2Island")
	local piecesTemplate = assets and assets:FindFirstChild("World2Pieces")
	if not (chunksTemplate and piecesTemplate) then
		warn("[MapBuild] Assets.World2Island / Assets.World2Pieces are missing: the brick island was skipped.")
		return
	end

	local visual = Instance.new("Folder")
	visual.Name = "Island"
	local count = 0
	for _, chunk in chunksTemplate:GetChildren() do
		chunk:Clone().Parent = visual
		count += 1
		if count % 20 == 0 then
			task.wait()
		end
	end
	visual.Parent = parent

	local collision = Instance.new("Folder")
	collision.Name = "IslandCollision"
	for i, b in Data.Boxes do
		local x0, z0, x1, z1, top, bottom = b[1], b[2], b[3], b[4], b[5], b[6]
		local p = Instance.new("Part")
		p.Name = "Block"
		p.Anchored = true
		p.Transparency = 1
		p.CanTouch = false
		p.CanQuery = false
		p.Size = Vector3.new(x1 - x0, top - bottom, z1 - z0)
		p.CFrame = CFrame.new((x0 + x1) / 2, (top + bottom) / 2, (z0 + z1) / 2)
		p.Parent = collision
		if i % 100 == 0 then
			task.wait()
		end
	end
	collision.Parent = parent

	local scenery = Instance.new("Folder")
	scenery.Name = "Scenery"
	local placed, lit = 0, 0
	for i, pl in Data.Placements do
		local name, x, y, z, yaw = pl[1], pl[2], pl[3], pl[4], pl[5]
		local tpl = piecesTemplate:FindFirstChild(name)
		if tpl then
			local p = tpl:Clone()
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0) * tpl.CFrame
			p.Parent = scenery
			placed += 1
			local light = LIGHTS[name]
			if light and (name == "TORCH" or name == "LAMP" or placed % 2 == 0) then
				local l = Instance.new("PointLight")
				l.Color, l.Range, l.Brightness = light[1], light[2], light[3]
				l.Shadows = false
				l.Parent = p
				lit += 1
			end
		else
			warn("[MapBuild] Missing scenery piece " .. name)
		end
		if i % 40 == 0 then
			task.wait()
		end
	end
	scenery.Parent = parent
	print(("[MapBuild] World 2 studded island built (%d chunks, %d collision blocks, %d scenery pieces, %d lights)."):format(count, #Data.Boxes, placed, lit))
end

return Island
