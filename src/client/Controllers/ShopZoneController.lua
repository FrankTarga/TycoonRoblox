--!strict
--[[
	ShopZoneController
	A glowing circle on the ground in front of each shop counter (Tool Shop "ShopPrompt"
	and Fossil Buyer "SellPrompt"). Walking into the circle opens that shop's window
	once; it opens again only after leaving the circle and coming back. The prompts
	keep working as before (E / F / tap).

	The circles are client-only parts (nothing is added to the place). The front of a
	counter is the side facing away from the middle of its shop model.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ShopZoneController = {}

local player = Players.LocalPlayer

local RADIUS = 4.5          -- circle radius (studs); the two counters are 11 studs apart
local FORWARD = 5.5         -- circle centre, studs in front of the counter
local HEIGHT_TOLERANCE = 7  -- the player must be roughly on the circle's level
local SEGMENTS = 36         -- ring pieces
local YELLOW = Color3.fromRGB(255, 225, 40)

local PROMPTS: { [string]: string } = {
	ShopPrompt = "ShopController",
	SellPrompt = "SellController",
	DinoSellPrompt = "DinoTraderController", -- Dino Trader tent
}

type Zone = {
	Prompt: ProximityPrompt,
	Counter: BasePart,
	Center: Vector3,
	Folder: Model,
	Inside: boolean,
	Controller: string,
}

local zones: { [ProximityPrompt]: Zone } = {}
local controllers: { [string]: any } = {}

local function flatPart(parent: Instance, size: Vector3, cf: CFrame, color: Color3, transparency: number, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Transparency = transparency
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--- Ground height under `pos`, ignoring the shop and characters.
local function groundY(pos: Vector3, ignore: { Instance }): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = true
	local hit = workspace:Raycast(pos + Vector3.new(0, 15, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position.Y else pos.Y - 3
end

local function buildCircle(center: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "ShopZoneCircle"
	-- translucent fill
	flatPart(model, Vector3.new(0.05, RADIUS * 2, RADIUS * 2),
		CFrame.new(center + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		YELLOW, 0.82, Enum.Material.SmoothPlastic).Shape = Enum.PartType.Cylinder
	-- the ring: short flat segments around the edge
	local segLength = 2 * math.pi * RADIUS / SEGMENTS + 0.08
	for i = 0, SEGMENTS - 1 do
		local angle = i / SEGMENTS * math.pi * 2
		local pos = center + Vector3.new(math.cos(angle) * RADIUS, 0.1, math.sin(angle) * RADIUS)
		local cf = CFrame.lookAt(pos, pos + Vector3.new(-math.sin(angle), 0, math.cos(angle)))
		flatPart(model, Vector3.new(0.35, 0.08, segLength), cf, YELLOW, 0, Enum.Material.Neon)
	end
	model.Parent = workspace
	return model
end

local function addZone(prompt: ProximityPrompt)
	if zones[prompt] then return end
	local controllerName = PROMPTS[prompt.Name]
	local counter = prompt.Parent
	if not controllerName or not counter or not counter:IsA("BasePart") then return end

	-- front = along the counter's look axis, away from the shop's middle
	local shop = counter:FindFirstAncestorWhichIsA("Model")
	local look = counter.CFrame.LookVector
	local axis = Vector3.new(look.X, 0, look.Z)
	axis = if axis.Magnitude > 1e-3 then axis.Unit else Vector3.new(0, 0, -1)
	if shop then
		local middle = shop:GetBoundingBox().Position
		local away = Vector3.new(counter.Position.X - middle.X, 0, counter.Position.Z - middle.Z)
		if away:Dot(axis) < 0 then axis = -axis end
	end
	local flat = counter.Position + axis * FORWARD
	local ignore: { Instance } = { shop or counter }
	if player.Character then table.insert(ignore, player.Character) end
	local center = Vector3.new(flat.X, groundY(flat, ignore), flat.Z)

	local zone: Zone = {
		Prompt = prompt,
		Counter = counter,
		Center = center,
		Folder = buildCircle(center),
		Inside = false,
		Controller = controllerName,
	}
	zones[prompt] = zone
	prompt.AncestryChanged:Connect(function()
		if not prompt:IsDescendantOf(workspace) then
			zone.Folder:Destroy()
			zones[prompt] = nil
		end
	end)
end

local function controller(name: string): any
	if not controllers[name] then
		local module = script.Parent:FindFirstChild(name)
		if module and module:IsA("ModuleScript") then
			controllers[name] = require(module) :: any
		end
	end
	return controllers[name]
end

local function check()
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	for _, zone in zones do
		local inside = false
		if root then
			local offset = root.Position - zone.Center
			inside = Vector3.new(offset.X, 0, offset.Z).Magnitude <= RADIUS and math.abs(offset.Y) <= HEIGHT_TOLERANCE
		end
		if inside and not zone.Inside and zone.Prompt.Enabled then
			local c = controller(zone.Controller)
			if c and c.open then
				c.open(zone.Counter)
			end
		end
		zone.Inside = inside
	end
end

function ShopZoneController.init()
	for _, d in workspace:GetDescendants() do
		if d:IsA("ProximityPrompt") then addZone(d) end
	end
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			task.defer(addZone, d) -- wait for the prompt's parent to be set up
		end
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.15 then return end
		acc = 0
		check()
	end)

	print("[ShopZoneController] Initialized.")
end

return ShopZoneController
