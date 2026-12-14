--!nocheck
--[[
	MapBuild.Plots — restyles the plot structures and the plots themselves, and sets the
	lighting. Plot composition (positions, anchors, sizes) is unchanged.

	ServerStorage.PlotTemplates:
	  - DNAExtractorMachine, BeginnerCleaningStation: every existing part
	    keeps its name, place and prompts; they are recoloured and decoration is added
	    (kept centred so PlotService.placeOnFloor still centres them on their anchors).
	  - StarterCage: rebuilt as one big pen (capacity and skin per player: CageConfig,
	    applied at runtime by Services/CageSkins, which reads the part names used here).
	    Tag DinosaurCage and CageID stay; its PrimaryPart is now "CageEntrance" at the front,
	    so CageService puts the prompts (and the reach check) where the player stands.
	All four keep their tag, attributes and get ModelStreamingMode.Atomic.
	Edit-time only; see Kit.lua.
]]

local Lighting = game:GetService("Lighting")
local ServerStorage = game:GetService("ServerStorage")

local Kit = require(script.Parent.Kit)
local C = Kit.Colors
local Mat = Enum.Material

local Plots = {}

local DECOR = "Decor" -- every added part lives in a "Decor" model inside the template

local function decor(template: Model): Model
	local old = template:FindFirstChild(DECOR)
	if old then old:Destroy() end
	local m = Instance.new("Model")
	m.Name = DECOR
	m.Parent = template
	return m
end

local function style(part: Instance?, color: Color3, material: Enum.Material?, extra: { [string]: any }?)
	if part and part:IsA("BasePart") then
		part.Color = color
		if material then part.Material = material end
		if extra then
			for k, v in extra do part[k] = v end
		end
	end
end

-------------------------------------------------------------------------
-- DNA Extractor: reactor with a glowing core and an output pipe
-------------------------------------------------------------------------

local function extractor(t: Model)
	local pivot = t:GetPivot()
	local d = decor(t)
	local steel, dark, glow = Color3.fromRGB(70, 82, 98), Color3.fromRGB(38, 42, 50), Color3.fromRGB(80, 255, 170)
	style(t:FindFirstChild("MachineBase"), dark, Mat.DiamondPlate)
	style(t:FindFirstChild("MachineBody"), steel, Mat.Metal)
	style(t:FindFirstChild("GlassChamber"), Color3.fromRGB(150, 240, 210), Mat.Glass, { Transparency = 0.35 })
	for _, tube in t:GetChildren() do
		if tube.Name == "NeonTube" then style(tube, glow, Mat.Neon) end
	end
	style(t:FindFirstChild("ControlPanel"), dark, Mat.Metal)
	style(t:FindFirstChild("OutputTray"), steel, Mat.DiamondPlate)
	style(t:FindFirstChild("TrayLip"), steel, Mat.Metal)

	local function at(x, y, z) return pivot * CFrame.new(x, y, z) end
	-- hazard stripes on the base
	for i = -2, 2 do
		Kit.part(d, "Stripe", Vector3.new(0.5, 0.05, 4.05), at(i * 1, 0.62, 0) * CFrame.Angles(0, math.rad(30), 0),
			if i % 2 == 0 then Color3.fromRGB(250, 200, 40) else Color3.fromRGB(30, 30, 30), Mat.SmoothPlastic, { CanCollide = false })
	end
	-- reactor on top: rings, glass cylinder, neon core
	Kit.cyl(d, "ReactorRing", 0.4, 3.8, at(0, 4.5, 0.2), dark, Mat.Metal)
	Kit.cyl(d, "ReactorGlass", 2.6, 3, at(0, 6, 0.2), Color3.fromRGB(150, 240, 210), Mat.Glass, { Transparency = 0.45, CanCollide = false })
	local core = Kit.cyl(d, "ReactorCore", 2.2, 1.2, at(0, 6, 0.2), glow, Mat.Neon, { CanCollide = false })
	Kit.light(core, glow, 12, 1.4)
	Kit.cyl(d, "ReactorCap", 0.5, 3.4, at(0, 7.5, 0.2), dark, Mat.Metal)
	Kit.cyl(d, "Vent", 0.8, 1.2, at(0, 8.1, 0.2), steel, Mat.Metal)
	-- output pipe from the reactor down to the tray
	Kit.rod(d, "Pipe", at(1.4, 6.6, 0.2).Position, at(3.1, 6.6, 0.2).Position, 0.6, steel, Mat.Metal, { CanCollide = false })
	Kit.rod(d, "Pipe", at(3.1, 6.6, 0.2).Position, at(3.1, 2.2, 0.2).Position, 0.6, steel, Mat.Metal, { CanCollide = false })
	Kit.ball(d, "PipeJoint", 0.8, at(3.1, 6.6, 0.2).Position, dark, Mat.Metal, { CanCollide = false })
	Kit.cyl(d, "PipeGlow", 0.3, 0.7, at(3.1, 4.2, 0.2), glow, Mat.Neon, { CanCollide = false })
	-- side pipes and a gauge (left side, keeps the model roughly centred)
	Kit.rod(d, "Pipe", at(-2.2, 1.2, -1.2).Position, at(-3, 1.2, -1.2).Position, 0.5, steel, Mat.Metal, { CanCollide = false })
	Kit.rod(d, "Pipe", at(-3, 1.2, -1.2).Position, at(-3, 4, -1.2).Position, 0.5, steel, Mat.Metal, { CanCollide = false })
	Kit.cyl(d, "Gauge", 0.2, 1, at(-3, 4.4, -1.2) * CFrame.Angles(math.rad(90), 0, 0), Color3.fromRGB(240, 240, 240), Mat.SmoothPlastic, { CanCollide = false })
end


-------------------------------------------------------------------------
-- Cleaning station: striped market stall ("CLEAN BONES") over the work table
-- Pivot = centre of the work surface; front (where the player stands) is −Z,
-- so +X is on the left of someone facing the stall.
-------------------------------------------------------------------------

local function cleaning(t: Model)
	local pivot = t:GetPivot()
	local d = decor(t)
	local floorY = -2.15 -- bottom of the table legs, relative to the work surface
	local function at(x, y, z) return pivot * CFrame.new(x, y, z) end
	local wood, darkWood, lightWood = Color3.fromRGB(126, 80, 46), Color3.fromRGB(92, 57, 33), Color3.fromRGB(158, 106, 62)
	local cream, green, white = Color3.fromRGB(233, 221, 180), Color3.fromRGB(139, 178, 108), Color3.fromRGB(244, 241, 226)
	local bone = Color3.fromRGB(240, 232, 208)
	local OUT = -floorY

	-- every part is scenery: no collision, and clicks and the prompt's sight pass through
	local function part(name, size, cf, color, material, extra)
		local e = extra or {}
		if e.CanCollide == nil then e.CanCollide = false end
		e.CanQuery = false
		e.CanTouch = false
		return Kit.part(d, name, size, cf, color, material or Mat.SmoothPlastic, e)
	end
	--- A blocky bone lying along cf's X axis.
	local function boneAt(cf: CFrame, length: number, thick: number)
		part("Bone", Vector3.new(length, thick, thick), cf, bone)
		for _, x in { -1, 1 } do
			for _, z in { -1, 1 } do
				part("BoneKnob", Vector3.new(thick * 1.3, thick * 1.15, thick * 1.1), cf * CFrame.new(x * length / 2, 0, z * thick * 0.55), bone)
			end
		end
	end

	-- the table (template parts) and the old lamp: only its light stays, for the night
	style(t:FindFirstChild("WorkSurface"), wood, Mat.WoodPlanks)
	for _, child in t:GetChildren() do
		if child.Name == "TableLeg" then style(child, darkWood, Mat.Wood) end
	end
	for _, name in { "LampPole", "LampArm", "LampHead", "BrushHandle", "BrushBristles", "FossilBit1" } do
		local old = t:FindFirstChild(name)
		if old and old:IsA("BasePart") then
			old.Transparency = 1
			old.CanCollide = false
			old.CanQuery = false
		end
	end
	for _, z in { -1.85, 1.85 } do
		part("Apron", Vector3.new(4.7, 0.45, 0.2), at(0, -0.5, z), darkWood, Mat.Wood)
	end

	-- rug, four posts and the back panel
	part("Rug", Vector3.new(6.8, 0.08, 5.6), at(0, floorY + 0.05, 0.1), Color3.fromRGB(181, 72, 60), Mat.Fabric)
	for _, x in { -3.55, 3.55 } do
		part("Post", Vector3.new(0.45, 7, 0.45), at(x, floorY + 3.5, -2.65), darkWood, Mat.Wood, { CanCollide = true })
		part("Post", Vector3.new(0.45, 8.1, 0.45), at(x, floorY + 4.05, 2.95), darkWood, Mat.Wood, { CanCollide = true })
	end
	part("BackPanel", Vector3.new(6.7, 5.8, 0.2), at(0, floorY + 2.9, 3.05), Color3.fromRGB(235, 219, 176))

	-- striped awning, sloping down to the front, with its hanging flap
	local frontTop, backTop = floorY + 7.1, floorY + 8.3
	local frontZ, backZ = -3.1, 3.4
	local slope = CFrame.lookAt(
		Vector3.new(0, (frontTop + backTop) / 2, (frontZ + backZ) / 2),
		Vector3.new(0, frontTop, frontZ))
	local depth = (Vector3.new(0, backTop, backZ) - Vector3.new(0, frontTop, frontZ)).Magnitude
	local stripes = { cream, green, white, cream, green, white, cream }
	local width = 1.14
	for i, color in stripes do
		local x = (i - (#stripes + 1) / 2) * width
		part("Awning", Vector3.new(width + 0.01, 0.3, depth), pivot * (slope + Vector3.new(x, 0, 0)), color, Mat.Fabric)
		part("Valance", Vector3.new(width + 0.01, 1, 0.2), at(x, frontTop - 0.45, frontZ), color, Mat.Fabric)
	end

	-- the sign on the front flap: "CLEAN BONES" and a pixel bone
	local signY, signZ = frontTop - 0.3, frontZ - 0.25
	part("SignBoard", Vector3.new(4.4, 1.9, 0.25), at(0, signY, signZ), wood, Mat.WoodPlanks)
	part("SignTrim", Vector3.new(4.6, 0.14, 0.3), at(0, signY + 1, signZ), darkWood, Mat.Wood)
	part("SignTrim", Vector3.new(4.6, 0.14, 0.3), at(0, signY - 1, signZ), darkWood, Mat.Wood)
	local text = part("SignText", Vector3.new(2.7, 1.75, 0.05), at(0.75, signY, signZ - 0.15), wood, nil, { Transparency = 1 })
	Kit.sign(text, Enum.NormalId.Front, "CLEAN\nBONES", Color3.fromRGB(255, 238, 205))
	boneAt(at(-1.3, signY, signZ - 0.2) * CFrame.Angles(0, 0, math.rad(-45)) * CFrame.Angles(math.rad(90), 0, 0), 1, 0.3)

	-- shelf on the back panel: a bone and two stone blocks
	local shelfY = floorY + 4
	part("Shelf", Vector3.new(4.6, 0.25, 0.9), at(0, shelfY, 2.55), darkWood, Mat.WoodPlanks)
	boneAt(at(1.2, shelfY + 0.32, 2.55), 1.2, 0.3)
	for _, x in { -0.5, -1.5 } do
		part("Stone", Vector3.new(0.65, 0.65, 0.65), at(x, shelfY + 0.45, 2.55) * CFrame.Angles(0, x * 0.5, 0), Color3.fromRGB(190, 182, 168), Mat.Slate)
	end

	-- on the table: the bone being cleaned, a brush and a water bucket
	boneAt(at(0.3, 0.55, 0.1) * CFrame.Angles(0, math.rad(20), 0), 1.9, 0.45)
	local brush = at(1.3, 0.42, -1.2) * CFrame.Angles(0, math.rad(-25), 0)
	part("Brush", Vector3.new(0.9, 0.18, 0.28), brush * CFrame.new(0.45, 0, 0), lightWood, Mat.Wood)
	part("BrushFerrule", Vector3.new(0.22, 0.22, 0.6), brush * CFrame.new(-0.1, 0, 0), Color3.fromRGB(150, 156, 166), Mat.Metal)
	part("BrushBristles", Vector3.new(0.45, 0.16, 0.6), brush * CFrame.new(-0.42, -0.02, 0), Color3.fromRGB(228, 196, 112), Mat.Fabric)
	local bucket = at(-1.55, 0.3, 0.7)
	local steel = Color3.fromRGB(146, 156, 170)
	Kit.cyl(d, "Bucket", 1.1, 1.25, bucket * CFrame.new(0, 0.55, 0), steel, Mat.Metal, { CanCollide = false, CanQuery = false })
	Kit.cyl(d, "BucketRim", 0.14, 1.38, bucket * CFrame.new(0, 1.1, 0), Color3.fromRGB(112, 120, 134), Mat.Metal, { CanCollide = false, CanQuery = false })
	Kit.cyl(d, "Water", 0.05, 1.12, bucket * CFrame.new(0, 1.19, 0), Color3.fromRGB(120, 196, 236), Mat.Glass, { CanCollide = false, CanQuery = false })
	for _, side in { -1, 1 } do
		part("Handle", Vector3.new(0.08, 0.7, 0.08), bucket * CFrame.new(side * 0.6, 1.4, 0) * CFrame.Angles(0, 0, math.rad(side * 25)), darkWood, Mat.Metal)
	end
	part("Handle", Vector3.new(0.95, 0.14, 0.14), bucket * CFrame.new(0, 1.72, 0), darkWood, Mat.Wood)

	-- crate of bones outside the left post
	local crate = at(4.55, floorY, -0.9)
	part("Crate", Vector3.new(1.5, 1.4, 1.5), crate * CFrame.new(0, 0.7, 0), lightWood, Mat.WoodPlanks, { CanCollide = true })
	for _, x in { -0.68, 0.68 } do
		for _, z in { -0.68, 0.68 } do
			part("CrateEdge", Vector3.new(0.18, 1.46, 0.18), crate * CFrame.new(x, 0.73, z), darkWood, Mat.Wood)
		end
	end
	for _, y in { 0.09, 1.37 } do
		part("CrateBand", Vector3.new(1.56, 0.16, 1.56), crate * CFrame.new(0, y, 0), darkWood, Mat.Wood)
	end
	boneAt(crate * CFrame.new(-0.3, 1.75, 0) * CFrame.Angles(0, 0, math.rad(105)), 1, 0.26)
	boneAt(crate * CFrame.new(0.35, 1.7, 0.2) * CFrame.Angles(0, 0, math.rad(70)), 1, 0.26)
	local label = part("CrateLabel", Vector3.new(1.05, 0.5, 0.06), crate * CFrame.new(0, 0.7, -0.79), Color3.fromRGB(236, 214, 164))
	Kit.sign(label, Enum.NormalId.Front, "BONES", darkWood)
end

--- Redresses only the Cleaning Station template (the other builders replace parts).
function Plots.buildCleaning()
	local templates = ServerStorage:FindFirstChild("PlotTemplates")
	cleaning(templates:FindFirstChild("BeginnerCleaningStation"))
end
-------------------------------------------------------------------------
-- The one big cage (10 dinosaurs)
-------------------------------------------------------------------------

local CAGE_W, CAGE_D, CAGE_H = 42, 20, 7

local function cage(old: Model): Model
	local pivot = old:GetPivot()
	local m = Instance.new("Model")
	m.Name = old.Name
	for k, v in old:GetAttributes() do m:SetAttribute(k, v) end
	for _, tag in old:GetTags() do m:AddTag(tag) end

	local function at(x, y, z) return pivot * CFrame.new(x, y, z) end
	local metal, wood = Color3.fromRGB(70, 82, 98), C.Wood
	-- natural ground inside: grass with dirt patches, a pond and plants
	local floor = Kit.part(m, "CageFloor", Vector3.new(CAGE_W, 0.5, CAGE_D), at(0, 0, 0), Color3.fromRGB(110, 160, 70), Mat.Grass)
	Kit.part(m, "Dirt", Vector3.new(14, 0.06, 7), at(-10, 0.28, 3) * CFrame.Angles(0, 0.3, 0), Color3.fromRGB(150, 118, 80), Mat.Ground, { CanCollide = false })
	Kit.part(m, "Dirt", Vector3.new(10, 0.06, 6), at(12, 0.28, -2) * CFrame.Angles(0, -0.4, 0), Color3.fromRGB(150, 118, 80), Mat.Ground, { CanCollide = false })
	Kit.cyl(m, "Pond", 0.1, 6, at(15, 0.3, 5.5), Color3.fromRGB(60, 150, 190), Mat.Glass, { Transparency = 0.2, CanCollide = false })
	-- fence: reinforced posts, wooden rails and metal bars, gate gap at the front
	local hx, hz = CAGE_W / 2, CAGE_D / 2
	local function post(x, z)
		Kit.part(m, "CagePost", Vector3.new(1, CAGE_H + 1, 1), at(x, (CAGE_H + 1) / 2 + 0.25, z), wood, Mat.Wood)
		Kit.part(m, "PostCap", Vector3.new(1.3, 0.4, 1.3), at(x, CAGE_H + 1.45, z), metal, Mat.Metal)
	end
	local function wall(x0, z0, x1, z1)
		local a, b = Vector3.new(x0, 0, z0), Vector3.new(x1, 0, z1)
		local len = (b - a).Magnitude
		local n = math.max(1, math.floor(len / 7 + 0.5))
		for i = 0, n do
			local p = a:Lerp(b, i / n)
			post(p.X, p.Z)
		end
		for _, y in { 1.6, CAGE_H - 0.6 } do
			Kit.beam(m, "Rail", (pivot * CFrame.new(a + Vector3.new(0, y, 0))).Position, (pivot * CFrame.new(b + Vector3.new(0, y, 0))).Position, 0.5, 0.6, wood, Mat.WoodPlanks)
		end
		local bars = math.floor(len / 1.4)
		for i = 1, bars - 1 do
			local p = a:Lerp(b, i / bars)
			Kit.part(m, "CageBar", Vector3.new(0.25, CAGE_H - 0.5, 0.25), at(p.X, (CAGE_H - 0.5) / 2 + 0.3, p.Z), metal, Mat.Metal)
		end
	end
	local gate = 4
	wall(-hx, -hz, -gate, -hz)
	wall(gate, -hz, hx, -hz)
	wall(-hx, hz, hx, hz)
	wall(-hx, -hz, -hx, hz)
	wall(hx, -hz, hx, hz)
	-- gate: open double doors and an arch with the sign
	for _, sx in { -1, 1 } do
		-- doors swung fully open, flat against the front fence (keeps the walkway clear)
		Kit.part(m, "GateDoor", Vector3.new(3.6, CAGE_H - 1, 0.4), at(sx * (gate + 2.2), (CAGE_H - 1) / 2 + 0.3, -hz - 0.6), metal, Mat.DiamondPlate)
		Kit.part(m, "GatePillar", Vector3.new(1.4, CAGE_H + 3, 1.4), at(sx * gate, (CAGE_H + 3) / 2, -hz), wood, Mat.Wood)
	end
	Kit.part(m, "GateBeam", Vector3.new(gate * 2 + 2, 1, 1.4), at(0, CAGE_H + 3, -hz), wood, Mat.Wood)
	local sign = Kit.part(m, "CageSign", Vector3.new(8, 1.8, 0.3), at(0, CAGE_H + 1.6, -hz - 0.8), C.WoodDark, Mat.WoodPlanks)
	-- No slot count: capacity differs per player (cage slots are bought)
	Kit.sign(sign, Enum.NormalId.Front, "DINO PEN", C.Gold)
	-- entrance deck in front of the gate: the cage's PrimaryPart (prompts + reach check)
	local entrance = Kit.part(m, "CageEntrance", Vector3.new(gate * 2, 0.4, 3), at(0, 0.05, -hz - 1.6), C.WoodLight, Mat.WoodPlanks)
	-- feeders, plants and rocks inside
	for _, x in { -14, 0 } do
		Kit.part(m, "Feeder", Vector3.new(4, 1, 1.6), at(x, 0.75, hz - 1.6), C.Wood, Mat.WoodPlanks)
		Kit.part(m, "Food", Vector3.new(3.6, 0.3, 1.2), at(x, 1.35, hz - 1.6), Color3.fromRGB(120, 170, 70), Mat.Grass, { CanCollide = false })
	end
	Kit.cyl(m, "WaterTrough", 1, 3, at(8, 0.75, hz - 1.8), metal, Mat.Metal)
	local rng = Random.new(7)
	for _, p in { Vector3.new(-19, 0, 8), Vector3.new(19, 0, -8), Vector3.new(-19, 0, -8), Vector3.new(18.5, 0, 8.5) } do
		Kit.bush(m, (pivot * CFrame.new(p)).Position, 1.1, rng)
	end
	Kit.tree(m, (pivot * CFrame.new(-17, 0.25, 7)).Position, 0.9, rng)
	Kit.tree(m, (pivot * CFrame.new(17, 0.25, -6.5)).Position, 0.8, rng)
	for _, p in { Vector3.new(-6, 0, 8), Vector3.new(11, 0, 8.5) } do
		Kit.rock(m, (pivot * CFrame.new(p)).Position, 2.2, nil, nil, rng)
	end

	m.PrimaryPart = entrance
	m.WorldPivot = pivot
	return m
end

-------------------------------------------------------------------------
-- Plots (recolour only) and lighting
-------------------------------------------------------------------------

local function restylePlots()
	local plots = workspace:FindFirstChild("Plots")
	if not plots then return end
	for _, plot in plots:GetChildren() do
		for _, p in plot:GetChildren() do
			if p.Name == "PlotFloor" then
				style(p, Color3.fromRGB(116, 170, 78), Mat.Grass)
			elseif p.Name == "FenceRail" then
				style(p, C.Wood, Mat.WoodPlanks)
			elseif p.Name == "FencePost" then
				style(p, C.WoodDark, Mat.Wood)
			elseif p.Name == "SpawnPad" then
				style(p, Color3.fromRGB(70, 230, 120), Mat.Neon)
				p:SetAttribute("BaseColor", p.Color) -- the collect flash returns to this
			elseif p.Name == "SpawnPadRing" then
				style(p, Color3.fromRGB(50, 60, 72), Mat.DiamondPlate)
			elseif p.Name == "SignBoard" then
				style(p, C.WoodDark, Mat.WoodPlanks)
			elseif p.Name == "SignPost" then
				style(p, C.Wood, Mat.Wood)
			elseif p:IsA("BasePart") and p.Name:match("Anchor$") then
				p.Transparency = 1 -- anchors are markers; structures stand on them
			end
		end
	end
end

-------------------------------------------------------------------------
-- Owner sign at the front of each plot: a framed board on two posts, readable from
-- both sides (the road and the park). PlotService and VisitService fill the labels
-- (StatusLabel, OwnerNameLabel, AvatarFrame, IncomeLabel) on both faces.
-------------------------------------------------------------------------

local function signFace(board: BasePart, face: Enum.NormalId, name: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50 -- 8 × 4.4 studs = 400 × 220
	gui.LightInfluence = 0.3 -- still readable at night

	local ink = Color3.fromRGB(78, 46, 24)
	local function rounded(parent: Instance, radius: number)
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, radius)
		c.Parent = parent
	end
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Position = UDim2.fromOffset(12, 12)
	panel.Size = UDim2.new(1, -24, 1, -24)
	panel.BackgroundColor3 = Color3.fromRGB(246, 232, 196)
	panel.BorderSizePixel = 0
	panel.Parent = gui
	rounded(panel, 18)

	local function text(labelName: string, x: number, y: number, w: number, h: number, color: Color3, value: string)
		local l = Instance.new("TextLabel")
		l.Name = labelName
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromOffset(x, y)
		l.Size = UDim2.fromOffset(w, h)
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = true
		l.TextColor3 = color
		l.Text = value
		l.Parent = panel
		return l
	end
	text("StatusLabel", 12, 10, 352, 54, ink, "UNCLAIMED PLOT")
	local line = Instance.new("Frame")
	line.Position = UDim2.fromOffset(24, 70)
	line.Size = UDim2.fromOffset(328, 4)
	line.BackgroundColor3 = Color3.fromRGB(190, 150, 100)
	line.BorderSizePixel = 0
	line.Parent = panel

	local avatar = Instance.new("ImageLabel")
	avatar.Name = "AvatarFrame"
	avatar.Position = UDim2.fromOffset(20, 84)
	avatar.Size = UDim2.fromOffset(100, 100)
	avatar.BackgroundColor3 = Color3.fromRGB(139, 178, 108)
	avatar.BorderSizePixel = 0
	avatar.Visible = false
	avatar.Parent = panel
	rounded(avatar, 50)

	text("OwnerNameLabel", 134, 88, 230, 42, ink, "")
	local income = text("IncomeLabel", 134, 136, 230, 46, Color3.new(1, 1, 1), "")
	income.BackgroundTransparency = 0
	income.BackgroundColor3 = Color3.fromRGB(62, 160, 82)
	income.Visible = false
	rounded(income, 12)
	gui.Parent = board
end

local function ownerSign(plot: Instance)
	local board = plot:FindFirstChild("SignBoard")
	local floor = plot:FindFirstChild("PlotFloor")
	if not board or not floor then return end
	local old = plot:FindFirstChild("SignDecor")
	if old then old:Destroy() end
	for _, child in board:GetChildren() do
		if child:IsA("BillboardGui") or child:IsA("SurfaceGui") then child:Destroy() end
	end
	local oldPost = plot:FindFirstChild("SignPost") -- the single middle post
	if oldPost then
		oldPost.Transparency = 1
		oldPost.CanCollide = false
		oldPost.CanQuery = false
	end

	local floorTop = floor.Position.Y + floor.Size.Y / 2
	local W, H = 8, 4.4
	board.Size = Vector3.new(W, H, 0.5)
	board.CFrame = CFrame.new(board.Position.X, floorTop + 7.2, board.Position.Z) * board.CFrame.Rotation
	style(board, Color3.fromRGB(92, 57, 33), Mat.WoodPlanks)

	local d = Instance.new("Model")
	d.Name = "SignDecor"
	d.Parent = plot
	local cf = board.CFrame
	local wood, gold = Color3.fromRGB(126, 80, 46), Color3.fromRGB(255, 200, 50)
	local function part(name, size, at, color, material, collide)
		return Kit.part(d, name, size, at, color, material or Mat.SmoothPlastic, { CanCollide = collide == true, CanTouch = false })
	end
	local top = 7.2 + H / 2
	for _, x in { -(W / 2 + 0.3), W / 2 + 0.3 } do
		local height = top + 0.3
		part("Post", Vector3.new(0.7, height, 0.7), cf * CFrame.new(x, height / 2 - 7.2, 0), wood, Mat.Wood, true)
		part("PostCap", Vector3.new(0.95, 0.35, 0.95), cf * CFrame.new(x, height - 7.2 + 0.17, 0), gold)
		Kit.cyl(d, "PostStud", 0.25, 0.5, cf * CFrame.new(x, height - 7.2 + 0.47, 0), gold, Mat.SmoothPlastic, { CanCollide = false })
	end
	-- a brick cornice with studs, and a sill under the board
	part("Cornice", Vector3.new(W + 0.2, 0.55, 0.85), cf * CFrame.new(0, H / 2 + 0.27, 0), Color3.fromRGB(139, 178, 108))
	for i = -3, 3 do
		Kit.cyl(d, "Stud", 0.22, 0.55, cf * CFrame.new(i * 1.1, H / 2 + 0.66, 0), Color3.fromRGB(139, 178, 108), Mat.SmoothPlastic, { CanCollide = false })
	end
	part("Sill", Vector3.new(W + 0.2, 0.35, 0.75), cf * CFrame.new(0, -H / 2 - 0.17, 0), wood, Mat.Wood)

	signFace(board, Enum.NormalId.Front, "OwnerSign")
	signFace(board, Enum.NormalId.Back, "OwnerSignBack")
end

--- Rebuilds only the owner signs of the plots.
function Plots.buildSigns()
	for _, plot in workspace.Plots:GetChildren() do
		ownerSign(plot)
	end
end

local function lighting()
	Lighting.ClockTime = 14.2
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(70, 70, 80)
	Lighting.OutdoorAmbient = Color3.fromRGB(140, 140, 150)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25
	local function effect(className: string): Instance
		local e = Lighting:FindFirstChildOfClass(className)
		if not e then
			e = Instance.new(className)
			e.Parent = Lighting
		end
		return e
	end
	local atm = effect("Atmosphere") :: Atmosphere
	atm.Density = 0.28
	atm.Offset = 0.15
	atm.Color = Color3.fromRGB(200, 222, 240)
	atm.Decay = Color3.fromRGB(110, 145, 175)
	atm.Glare = 0.15
	atm.Haze = 1.1
	local bloom = effect("BloomEffect") :: BloomEffect
	bloom.Intensity = 0.55
	bloom.Size = 24
	bloom.Threshold = 1.7
	local rays = effect("SunRaysEffect") :: SunRaysEffect
	rays.Intensity = 0.05
	rays.Spread = 0.6
	local cc = effect("ColorCorrectionEffect") :: ColorCorrectionEffect
	cc.Saturation = 0.12
	cc.Contrast = 0.06
	cc.Brightness = 0.02
	cc.TintColor = Color3.fromRGB(255, 251, 244)
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if dof then dof:Destroy() end -- it blurred the whole island
end

function Plots.build()
	local templates = ServerStorage:FindFirstChild("PlotTemplates")
	assert(templates, "ServerStorage.PlotTemplates is missing")
	extractor(templates:FindFirstChild("DNAExtractorMachine"))
	cleaning(templates:FindFirstChild("BeginnerCleaningStation"))
	local oldCage = templates:FindFirstChild("StarterCage")
	local newCage = cage(oldCage)
	oldCage:Destroy()
	newCage.Parent = templates
	for _, t in templates:GetChildren() do
		if t:IsA("Model") then
			t.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		end
	end
	restylePlots()
	Plots.buildSigns()
	lighting()
	print("[MapBuild] Plot templates, plots and lighting done.")
end

return Plots
