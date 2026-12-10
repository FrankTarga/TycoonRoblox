--!strict
--[[
	CageSkins
	Dresses the cage model in a player's plot with the skin of their cage level
	(CageConfig.Skins). Used by CageService on load and after each upgrade.

	  - Recolours the parts the map builder (MapBuild/Plots.lua) names: CageFloor, Dirt,
	    Pond, Food, the wooden fence (CagePost, Rail, GatePillar, GateBeam, Feeder) and the
	    metal (CageBar, PostCap, GateDoor, WaterTrough). The builder's own look is kept in
	    attributes on each part, so the Default skin puts it back.
	  - Props: clones models from ServerStorage.MapAssets.<Folder> into the cage corners
	    (folder "CageSkinProps") and hides the builder's plants (Bush, Birch1, Rock).
	  - Writes the skin's sign text on the CageSign and sets the cage attributes
	    CageLevel / CageSkin.
	Nothing here touches the caged dinosaurs (their models are "CageDinosaurVisual_*").
]]

local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)

local CageSkins = {}

local PROPS_FOLDER = "CageSkinProps"
local WOOD = { CagePost = true, Rail = true, GatePillar = true, GateBeam = true, Feeder = true }
local METAL = { CageBar = true, PostCap = true, GateDoor = true, WaterTrough = true }
local DEFAULT_PLANTS = { Bush = true, Birch1 = true, Rock = true }
-- Prop spots on the cage floor (floor-local X/Z), the builder's plant corners
local PROP_SPOTS = { Vector2.new(-18.5, 7.5), Vector2.new(18.5, -7.5), Vector2.new(-18.5, -7.5), Vector2.new(18.5, 7.5) }

local function remember(part: BasePart)
	if part:GetAttribute("SkinBaseColor") == nil then
		part:SetAttribute("SkinBaseColor", part.Color)
		part:SetAttribute("SkinBaseMaterial", part.Material.Name)
		part:SetAttribute("SkinBaseTransparency", part.Transparency)
	end
end

local function restore(part: BasePart)
	local color = part:GetAttribute("SkinBaseColor")
	if typeof(color) ~= "Color3" then return end
	part.Color = color
	local material = part:GetAttribute("SkinBaseMaterial")
	if typeof(material) == "string" then
		local ok, value = pcall(function() return (Enum.Material :: any)[material] end)
		if ok and value then part.Material = value end
	end
	local transparency = part:GetAttribute("SkinBaseTransparency")
	if typeof(transparency) == "number" then part.Transparency = transparency end
end

local function paint(part: BasePart, style: CageConfig.SurfaceStyle?)
	remember(part)
	if not style then
		restore(part)
		return
	end
	part.Color = style.Color
	part.Material = style.Material
	if style.Transparency then part.Transparency = style.Transparency end
end

local function styleFor(skin: CageConfig.CageSkin, name: string): (boolean, CageConfig.SurfaceStyle?)
	if name == "CageFloor" then return true, skin.Floor end
	if name == "Dirt" then return true, skin.Dirt end
	if name == "Pond" then return true, skin.Pond end
	if name == "Food" then return true, skin.Food end
	if WOOD[name] then return true, skin.Wood end
	if METAL[name] then return true, skin.Metal end
	return false, nil
end

local function setPlantsVisible(cage: Instance, visible: boolean)
	for _, child in cage:GetChildren() do
		if DEFAULT_PLANTS[child.Name] then
			local parts: { Instance } = child:GetDescendants()
			if child:IsA("BasePart") then table.insert(parts, child) end
			for _, d in parts do
				if d:IsA("BasePart") then
					if d:GetAttribute("SkinBaseTransparency") == nil then
						d:SetAttribute("SkinBaseTransparency", d.Transparency)
					end
					local base = d:GetAttribute("SkinBaseTransparency") :: number
					d.Transparency = if visible then base else 1
				elseif d:IsA("Decal") or d:IsA("Texture") then
					if d:GetAttribute("SkinBaseTransparency") == nil then
						d:SetAttribute("SkinBaseTransparency", d.Transparency)
					end
					d.Transparency = if visible then d:GetAttribute("SkinBaseTransparency") :: number else 1
				end
			end
		end
	end
end

--- Props from ServerStorage.MapAssets (reused, nothing new is created). Returns how many were placed.
local function placeProps(cage: Instance, floor: BasePart, skin: CageConfig.CageSkin): number
	local old = cage:FindFirstChild(PROPS_FOLDER)
	if old then old:Destroy() end
	local spec = skin.Props
	if not spec then return 0 end
	local mapAssets = ServerStorage:FindFirstChild("MapAssets")
	local source = mapAssets and mapAssets:FindFirstChild(spec.Folder)
	if not source then
		warn("[CageSkins] ServerStorage.MapAssets." .. spec.Folder .. " is missing; skin " .. skin.ID .. " has no props.")
		return 0
	end
	local models: { Instance } = {}
	for _, m in source:GetChildren() do
		if m:IsA("Model") or m:IsA("BasePart") then table.insert(models, m) end
	end
	if #models == 0 then return 0 end

	local folder = Instance.new("Folder")
	folder.Name = PROPS_FOLDER
	local top = floor.Size.Y / 2
	for i, spot in PROP_SPOTS do
		local template = models[(i - 1) % #models + 1]
		local prop = template:Clone()
		local model: Model
		if prop:IsA("Model") then
			model = prop
		else
			model = Instance.new("Model")
			prop.Parent = model
		end
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
				if spec.Recolor then
					d.Color = spec.Recolor.Color
					d.Material = spec.Recolor.Material
				end
			elseif d:IsA("Script") or d:IsA("LocalScript") then
				d:Destroy() -- free Creator Store models: never run their scripts
			end
		end
		local _, size = model:GetBoundingBox()
		if size.Y > 0 then
			pcall(function() model:ScaleTo(model:GetScale() * spec.Height / size.Y) end)
		end
		-- stand it on the floor: bounding box bottom at the floor top
		local turn = CFrame.Angles(0, math.rad(i * 77), 0)
		model:PivotTo(floor.CFrame * CFrame.new(spot.X, top, spot.Y) * turn)
		local boxCf, boxSize = model:GetBoundingBox()
		local floorTop = (floor.CFrame * CFrame.new(0, top, 0)).Y
		model:PivotTo(model:GetPivot() + Vector3.new(0, floorTop - (boxCf.Y - boxSize.Y / 2), 0))
		model.Name = "SkinProp"
		model.Parent = folder
	end
	folder.Parent = cage
	return #PROP_SPOTS
end

--- Applies the skin of cage `level` to a cage model. Safe to call again (idempotent).
function CageSkins.apply(cage: Instance?, level: number)
	if not cage then return end
	local tier = CageConfig.getTier(level)
	local skin = CageConfig.getSkin(level)

	for _, part in cage:GetDescendants() do
		if part:IsA("BasePart") and not part:FindFirstAncestor(PROPS_FOLDER) then
			local model = part:FindFirstAncestorWhichIsA("Model")
			local isDino = model and model ~= cage and string.sub(model.Name, 1, 19) == "CageDinosaurVisual_"
			if not isDino then
				local known, style = styleFor(skin, part.Name)
				if known then paint(part, style) end
			end
		end
	end

	local floor = cage:FindFirstChild("CageFloor")
	if floor and floor:IsA("BasePart") then
		local placed = placeProps(cage, floor, skin)
		setPlantsVisible(cage, placed == 0)
	end

	local sign = cage:FindFirstChild("CageSign")
	local gui = sign and sign:FindFirstChild("SignGui")
	local label = gui and gui:FindFirstChildWhichIsA("TextLabel")
	if label then
		label.Text = skin.Sign
	end

	cage:SetAttribute("CageLevel", tier.Level)
	cage:SetAttribute("CageSkin", skin.ID)
end

return CageSkins
