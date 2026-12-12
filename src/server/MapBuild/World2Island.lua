--[[
	World 2 island in toy-brick style (the same look as the brick dinosaurs).

	The bricks are MeshParts made in Blender (blender/brick_island.py, 4-stud cells with a stud on top):
	ReplicatedStorage.Assets.World2Island holds the chunks already placed in world coordinates (place file only).
	They are purely visual. The Terrain floor at Y = 0 still carries the walking, the sea and the dig spots; the raised
	cliffs, reefs and spires get invisible collision boxes from World2IslandData.Boxes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(script.Parent.World2IslandData)

local Island = {}

--- Clones the brick chunks and the collision boxes into `parent` (e.g. Workspace.Map.World2).
function Island.build(parent: Instance)
	for _, name in { "Island", "IslandCollision" } do
		local old = parent:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild("World2Island")
	if not template then
		warn("[MapBuild] Assets.World2Island is missing: the brick island was skipped.")
		return
	end

	local visual = Instance.new("Folder")
	visual.Name = "Island"
	local count = 0
	for _, chunk in template:GetChildren() do
		local copy = chunk:Clone()
		copy.Parent = visual
		count += 1
		if count % 20 == 0 then
			task.wait()
		end
	end
	visual.Parent = parent

	local collision = Instance.new("Folder")
	collision.Name = "IslandCollision"
	for i, b in Data.Boxes do
		local x0, z0, x1, z1, top = b[1], b[2], b[3], b[4], b[5]
		local p = Instance.new("Part")
		p.Name = "Block"
		p.Anchored = true
		p.Transparency = 1
		p.CanTouch = false
		p.CanQuery = false
		p.Size = Vector3.new(x1 - x0, top + 4, z1 - z0)
		p.CFrame = CFrame.new((x0 + x1) / 2, (top - 4) / 2, (z0 + z1) / 2)
		p.Parent = collision
		if i % 100 == 0 then
			task.wait()
		end
	end
	collision.Parent = parent
	print(("[MapBuild] World 2 brick island built (%d chunks, %d collision blocks)."):format(count, #Data.Boxes))
end

return Island
