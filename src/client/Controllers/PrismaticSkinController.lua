--!strict
--[[
	PrismaticSkinController
	Rainbow colour cycle for models with the Prismatic skin (tagged "PrismaticSkin" by
	VisualUtils.applySkin on the server: caged dinosaurs and items held in the hand).
	Client-only, nothing replicates. Each part's hue is offset by its height, so a
	rainbow band slides along the model. Models farther than MAX_DISTANCE are skipped.
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PrismaticSkinController = {}

local TAG = "PrismaticSkin"
local MAX_DISTANCE = 160
local UPDATE_INTERVAL = 1 / 20 -- seconds
local CYCLE_SPEED = 0.18 -- hue turns per second

local models: { [Model]: { BasePart } } = {}

local function collect(model: Model): { BasePart }
	local parts = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.99 and d:GetAttribute("BaseColor") ~= nil then
			table.insert(parts, d)
		end
	end
	return parts
end

local function added(instance: Instance)
	if instance:IsA("Model") then
		-- wait a frame so all of the model's parts have arrived
		task.defer(function()
			if instance.Parent then
				models[instance] = collect(instance)
			end
		end)
	end
end

function PrismaticSkinController.init()
	for _, instance in CollectionService:GetTagged(TAG) do
		added(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(added)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(instance)
		models[instance :: Model] = nil
	end)

	local since = 0
	RunService.RenderStepped:Connect(function(dt)
		since += dt
		if since < UPDATE_INTERVAL then return end
		since = 0
		local camera = Workspace.CurrentCamera
		if not camera then return end
		local eye = camera.CFrame.Position
		local t = os.clock() * CYCLE_SPEED
		for model, parts in models do
			if not model.Parent then
				models[model] = nil
				continue
			end
			local first = parts[1]
			if first and first.Parent and (first.Position - eye).Magnitude < MAX_DISTANCE then
				for _, part in parts do
					local hue = (t + part.Position.Y * 0.06 + part.Position.X * 0.02) % 1
					part.Color = Color3.fromHSV(hue, 0.6, 1)
				end
			end
		end
	end)
end

return PrismaticSkinController
