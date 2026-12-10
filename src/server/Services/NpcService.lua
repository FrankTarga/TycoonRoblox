--!strict
--[[
	NpcService
	Spawns the zone NPCs (NpcConfig) at server start: clones each model from
	ReplicatedStorage.Assets.Npcs.<NpcID> into Workspace.Npcs, standing on the ground.
	Its spot is the marker Workspace.NpcSpots.<NpcID> (a translucent box placed by hand in
	Studio: its position, and its front face is where the NPC looks), or NpcConfig's
	Position / Facing when there is no marker. The markers are removed at runtime. Nothing is saved in the map, so a
	publish never duplicates them. Each gets a "Talk" ProximityPrompt; the dialogue,
	name tag and lock marker are client-side (NpcController), since they are cosmetic
	and per player (a zone NPC is locked until the player unlocks its zone).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcConfig = require(ReplicatedStorage.Configurations.NpcConfig)

local NpcService = {}

local FOLDER_NAME = "Npcs"
local MARKERS_NAME = "NpcSpots"

--- Ground height under (x, z): the first hit going down, ignoring characters and NPCs.
local function groundY(x: number, z: number, ignore: { Instance }): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = true
	local hit = workspace:Raycast(Vector3.new(x, 80, z), Vector3.new(0, -200, 0), params)
	return if hit then hit.Position.Y else 0
end

--- Where an NPC stands: its marker in Workspace.NpcSpots (position and front face, set
--- by hand in Studio) or, without one, NpcConfig's Position / Facing. Returns the X/Z
--- spot and the flat direction it looks.
local function spotOf(npc: NpcConfig.NpcInfo, markers: Instance?): (Vector3, Vector3)
	local marker = if markers then markers:FindFirstChild(npc.NpcID) else nil
	if marker and marker:IsA("BasePart") then
		local look = marker.CFrame.LookVector * Vector3.new(1, 0, 1)
		return marker.Position, if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
	end
	return npc.Position, (npc.Facing * Vector3.new(1, 0, 1)).Unit
end

local function spawnNpc(folder: Folder, npc: NpcConfig.NpcInfo, templates: Instance, markers: Instance?)
	local template = templates:FindFirstChild(npc.NpcID)
	if not template or not template:IsA("Model") then
		warn("[NpcService] ReplicatedStorage.Assets.Npcs." .. npc.NpcID .. " is missing.")
		return
	end
	local model = template:Clone()
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end

	local spot, facing = spotOf(npc, markers)
	local ignore: { Instance } = { folder }
	if markers then table.insert(ignore, markers) end
	local y = groundY(spot.X, spot.Z, ignore)
	local feet = Vector3.new(spot.X, y, spot.Z)
	model:PivotTo(CFrame.lookAt(feet, feet + facing))
	model.Name = npc.NpcID
	-- with streaming on, the client gets the whole model at once (name tag sizing)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("NpcID", npc.NpcID)
	model:SetAttribute("ZoneID", npc.ZoneID)

	local anchorPart = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if anchorPart then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TalkPrompt"
		prompt.ActionText = "Talk"
		prompt.ObjectText = npc.Name
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = NpcConfig.TalkDistance
		prompt.RequiresLineOfSight = false
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.Parent = anchorPart
	end
	model.Parent = folder
end

function NpcService.init()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then existing:Destroy() end -- never two sets (e.g. one left in the map)
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME

	-- the markers are only for placing the NPCs in Studio: read them, then remove them
	local markers = workspace:FindFirstChild(MARKERS_NAME)
	if markers then markers.Parent = nil end

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local templates = assets and assets:FindFirstChild("Npcs")
	if not templates then
		warn("[NpcService] ReplicatedStorage.Assets.Npcs is missing; no NPCs spawned.")
		if markers then markers:Destroy() end
		return
	end
	folder.Parent = workspace
	for _, npc in NpcConfig.Npcs do
		spawnNpc(folder, npc, templates, markers)
	end
	if markers then markers:Destroy() end
	print(string.format("[NpcService] Initialized (%d NPCs).", #folder:GetChildren()))
end

return NpcService
