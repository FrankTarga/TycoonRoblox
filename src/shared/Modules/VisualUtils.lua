--!strict
--[[
	VisualUtils
	Shows an item's variants on a 3D model (fossil in the hand, dinosaur in the hand or
	in the cage): applyItemVariants(model, item, options)
	  - scale: Model:ScaleTo by the size tier (VariantConfig.Sizes[...].Scale);
	  - skin: the skin's colour / material / reflectance on every visible part, plus
	    sparkles and a soft light. Prismatic models are tagged "PrismaticSkin" and their
	    colours cycle on the client (PrismaticSkinController).
	Parts named DirtChunk_* / Pebble (the crusts of a dirty fossil) and eyes keep their look.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)

local VisualUtils = {}

VisualUtils.PrismaticTag = "PrismaticSkin"

local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local function keepsLook(part: BasePart): boolean
	if part.Transparency >= 0.99 then return true end
	local name = string.lower(part.Name)
	return string.find(name, "dirtchunk") ~= nil
		or string.find(name, "pebble") ~= nil
		or string.find(name, "eye") ~= nil
		or string.find(name, "pupil") ~= nil
end

--- The biggest visible part (where the sparkles and the light go).
local function mainPart(model: Model): BasePart?
	local best, bestVolume = model.PrimaryPart, -1
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.99 then
			local volume = d.Size.X * d.Size.Y * d.Size.Z
			if volume > bestVolume then
				best, bestVolume = d, volume
			end
		end
	end
	return best
end

local function rainbow(): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 0.7, 1)),
		ColorSequenceKeypoint.new(0.25, Color3.fromHSV(0.15, 0.7, 1)),
		ColorSequenceKeypoint.new(0.5, Color3.fromHSV(0.4, 0.7, 1)),
		ColorSequenceKeypoint.new(0.75, Color3.fromHSV(0.6, 0.7, 1)),
		ColorSequenceKeypoint.new(1, Color3.fromHSV(0.83, 0.7, 1)),
	})
end

--- Applies a skin tier to a model (no-op for Normal).
function VisualUtils.applySkin(model: Model, skinName: string?)
	local skin = VariantConfig.getSkin(skinName)
	model:SetAttribute("SkinTier", skin.Name)
	if skin.Name == VariantConfig.DefaultSkin then
		return
	end

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and not keepsLook(d) then
			d:SetAttribute("BaseColor", d.Color)
			d.Color = d.Color:Lerp(skin.Color, skin.Blend)
			if skin.Material then
				d.Material = skin.Material
			end
			d.Reflectance = skin.Reflectance
			d.Transparency = math.max(d.Transparency, skin.Transparency)
			if d:IsA("MeshPart") and skin.Blend >= 0.8 then
				d.TextureID = "" -- the finish replaces the texture
			end
		elseif d:IsA("SurfaceAppearance") or d:IsA("Decal") or d:IsA("Texture") then
			local parent = d.Parent
			if parent and parent:IsA("BasePart") and not keepsLook(parent) and skin.Blend >= 0.8 then
				d:Destroy()
			end
		end
	end

	local anchor = mainPart(model)
	if not anchor then return end
	local _, size = model:GetBoundingBox()
	local span = math.max(size.X, size.Y, size.Z)

	if skin.Sparkles then
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Name = "SkinSparkles"
		sparkles.Texture = SPARKLE_TEXTURE
		sparkles.Color = if skin.Animated then rainbow() else ColorSequence.new(skin.Color)
		sparkles.LightEmission = 1
		sparkles.LightInfluence = 0
		sparkles.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.3, math.clamp(span * 0.06, 0.12, 0.8)),
			NumberSequenceKeypoint.new(1, 0),
		})
		sparkles.Transparency = NumberSequence.new(0.15)
		sparkles.Lifetime = NumberRange.new(0.8, 1.5)
		sparkles.Speed = NumberRange.new(0.3, 1.2)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Rate = (if skin.Name == "Silver" then 3 elseif skin.Name == "Gold" then 6 else 9) * math.clamp(span / 4, 0.6, 3)
		sparkles.Shape = Enum.ParticleEmitterShape.Box
		sparkles.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		sparkles.Parent = anchor
	end

	if skin.Light then
		local light = Instance.new("PointLight")
		light.Name = "SkinLight"
		light.Color = skin.Color
		light.Brightness = if skin.Animated then 1.2 else 0.8
		light.Range = math.clamp(span * 1.2, 4, 18)
		light.Shadows = false
		light.Parent = anchor
	end

	if skin.Animated then
		CollectionService:AddTag(model, VisualUtils.PrismaticTag)
	end
end

--- Scales a model by an item's size tier (relative to its current scale).
function VisualUtils.applySize(model: Model, sizeName: string?)
	local size = VariantConfig.getSize(sizeName)
	model:SetAttribute("SizeTier", size.Name)
	if size.Scale ~= 1 then
		model:ScaleTo(model:GetScale() * size.Scale)
	end
end

--- Shows an item's size and skin on a model. options.scale = false skips the size
--- (when the caller already sized the model, e.g. the cage).
function VisualUtils.applyItemVariants(model: Model, item: any, options: { scale: boolean? }?)
	if not (options and options.scale == false) then
		VisualUtils.applySize(model, item.SizeTier)
	else
		model:SetAttribute("SizeTier", VariantConfig.getSize(item.SizeTier).Name)
	end
	VisualUtils.applySkin(model, item.SkinTier)
end

return VisualUtils
