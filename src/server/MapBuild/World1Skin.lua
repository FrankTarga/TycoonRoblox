--!nocheck
--[[
	MapBuild.World1Skin - World 1's ground in the same studded-brick style as World 2: a skin of brick chunks laid just
	above the Terrain (visual only: CanCollide / CanQuery / CanTouch off, so walking, mounds and raycasts keep using the
	Terrain). Cells under plots, plaza, roads and buildings are left open. The meshes come from
	blender/brick_world1.py (`Assets.World1Island`, 165 chunks) and the scenery pieces (`Assets.World1Pieces`) are used by
	Kit.brick. Edit-time only: Workspace.Map.Island1 is saved with the place. Run after Terrain/Zones/Plaza.
]]

local Kit = require(script.Parent.Kit)

local World1Skin = {}

function World1Skin.build()
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local src = assets and assets:FindFirstChild("World1Island")
	if not src then
		warn("[MapBuild] Assets.World1Island is missing: no ground skin.")
		return
	end
	local map = Kit.folder(workspace, "Map")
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
	print(string.format("[MapBuild] World 1 studded ground built (%d chunks).", #folder:GetChildren()))
end

return World1Skin