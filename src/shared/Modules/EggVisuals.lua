--!strict
--[[
	EggVisuals
	Builds the 3D egg of an Egg item, used in the cage (server), in the hand (Backpack
	tool, server) and in the "Growing Eggs" window (client ViewportFrame).

	  - Model: ReplicatedStorage.Assets.Eggs.<SizeTier> (one per size, pivot at the bottom
	    centre, height HatchConfig.CageHeight); a plain spotted egg made of parts if missing.
	  - Finish: HatchConfig.Looks[SkinTier]. Normal keeps the model's own colours; the other
	    skins lay a see-through shell (a copy of each mesh, slightly bigger, no texture) in
	    the skin's colour and material over the egg, so its spots still show. Prismatic's
	    shell is tagged "PrismaticSkin" and its colours cycle (PrismaticSkinController).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)

local EggVisuals = {}

local SHELL_SCALE = 1.04
local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local PRISMATIC_TAG = "PrismaticSkin"

local function settle(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
end

--- A plain cream egg with green spots, made of parts (when Assets.Eggs has no model).
local function fallbackEgg(height: number): Model
	local model = Instance.new("Model")
	local shell = Instance.new("Part")
	shell.Name = "Egg"
	shell.Shape = Enum.PartType.Ball
	shell.Size = Vector3.new(height * 0.78, height, height * 0.78)
	shell.CFrame = CFrame.new(0, height / 2, 0)
	shell.Color = Color3.fromRGB(245, 240, 225)
	shell.Material = Enum.Material.SmoothPlastic
	shell.Parent = model
	for i, at in { Vector3.new(0.3, 0.6, -0.33), Vector3.new(-0.32, 0.35, -0.25), Vector3.new(0.05, 0.8, 0.36) } do
		local spot = Instance.new("Part")
		spot.Name = "Spot" .. i
		spot.Shape = Enum.PartType.Ball
		spot.Size = Vector3.one * height * 0.26
		spot.CFrame = CFrame.new(at * height)
		spot.Color = Color3.fromRGB(70, 190, 60)
		spot.Material = Enum.Material.SmoothPlastic
		spot.Parent = model
	end
	model.PrimaryPart = shell
	shell.PivotOffset = shell.CFrame:ToObjectSpace(CFrame.new())
	return model
end

--- Lays the skin's shell over every visible part of the egg.
local function applyLook(model: Model, skinName: string)
	local look = HatchConfig.Looks[skinName]
	model:SetAttribute("SkinTier", skinName)
	if not look then return end
	local shells = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.99 then
			table.insert(shells, d)
		end
	end
	local biggest: BasePart? = nil
	for _, part in shells do
		local shell = part:Clone()
		for _, child in shell:GetChildren() do child:Destroy() end
		shell.Name = "Shell"
		shell.Size = part.Size * SHELL_SCALE
		shell.CFrame = part.CFrame
		if shell:IsA("MeshPart") then shell.TextureID = "" end
		shell.Color = look.Color
		shell.Material = look.Material
		shell.Transparency = look.Transparency
		shell.Reflectance = look.Reflectance
		shell.CastShadow = false
		if look.Iridescent then
			shell:SetAttribute("BaseColor", look.Color) -- PrismaticSkinController cycles it
		end
		shell.Parent = model
		if not biggest or part.Size.Magnitude > biggest.Size.Magnitude then biggest = part end
	end
	if look.Iridescent then
		CollectionService:AddTag(model, PRISMATIC_TAG)
	end
	if look.Sparkles and biggest then
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Name = "SkinSparkles"
		sparkles.Texture = SPARKLE_TEXTURE
		sparkles.Color = ColorSequence.new(look.Color)
		sparkles.LightEmission = 1
		sparkles.LightInfluence = 0
		local span = biggest.Size.Magnitude
		sparkles.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.3, math.clamp(span * 0.07, 0.1, 0.6)),
			NumberSequenceKeypoint.new(1, 0),
		})
		sparkles.Lifetime = NumberRange.new(0.8, 1.4)
		sparkles.Speed = NumberRange.new(0.2, 0.8)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Rate = 4
		sparkles.Shape = Enum.ParticleEmitterShape.Box
		sparkles.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		sparkles.Parent = biggest
	end
end

--- The egg model of `item` (an Egg item: SizeTier, SkinTier), its bottom centre at the
--- origin, anchored, never colliding. `scale` multiplies the cage height (e.g. HeldScale).
function EggVisuals.build(item: any, scale: number?): Model
	local size = VariantConfig.getSize(item and item.SizeTier).Name
	local skin = VariantConfig.getSkin(item and item.SkinTier).Name
	local height = (HatchConfig.CageHeight[size] or 1.8) * (scale or 1)

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local eggs = assets and assets:FindFirstChild("Eggs")
	local template = eggs and (eggs:FindFirstChild(size) or eggs:FindFirstChild("Medium"))
	local model: Model
	if template and template:IsA("Model") then
		model = template:Clone()
		local _, box = model:GetBoundingBox()
		if box.Y > 0 then
			model:ScaleTo(model:GetScale() * height / box.Y)
		end
	else
		model = fallbackEgg(height)
	end
	model.Name = "Egg_" .. size
	model:PivotTo(CFrame.new())
	applyLook(model, skin)
	settle(model)
	model:SetAttribute("SizeTier", size)
	return model
end

return EggVisuals
