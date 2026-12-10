--!nocheck
--[[
	MapBuild.Plots — restyles the plot structures and the plots themselves, and sets the
	lighting. Plot composition (positions, anchors, sizes) is unchanged.

	ServerStorage.PlotTemplates:
	  - DNAExtractorMachine, IncubatorMachine, BeginnerCleaningStation: every existing part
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
-- Incubator: glass capsule with a glowing egg
-------------------------------------------------------------------------

local function incubator(t: Model)
	local pivot = t:GetPivot()
	local d = decor(t)
	local steel, dark, glow = Color3.fromRGB(70, 82, 98), Color3.fromRGB(38, 42, 50), Color3.fromRGB(120, 200, 255)
	style(t:FindFirstChild("IncubatorBase"), dark, Mat.DiamondPlate)
	for _, leg in t:GetChildren() do
		if leg.Name == "SupportLeg" then style(leg, steel, Mat.Metal) end
	end
	style(t:FindFirstChild("CryoTank"), Color3.fromRGB(170, 225, 255), Mat.Glass, { Transparency = 0.55 })
	style(t:FindFirstChild("AmberRing"), glow, Mat.Neon)
	style(t:FindFirstChild("IncubatorTop"), steel, Mat.Metal)
	style(t:FindFirstChild("MonitorStand"), dark, Mat.Metal)
	style(t:FindFirstChild("MonitorScreen1"), Color3.fromRGB(80, 255, 170), Mat.Neon)
	style(t:FindFirstChild("MonitorScreen2"), glow, Mat.Neon)

	local function at(x, y, z) return pivot * CFrame.new(x, y, z) end
	-- egg inside the capsule
	local egg = Kit.part(d, "Egg", Vector3.new(1.5, 2, 1.5), at(0, 2.6, 0), Color3.fromRGB(240, 230, 200), Mat.SmoothPlastic, { Shape = Enum.PartType.Ball, CanCollide = false })
	Kit.part(d, "EggSpot", Vector3.new(0.5, 0.5, 0.2), at(0.3, 2.9, -0.7), Color3.fromRGB(120, 160, 90), Mat.SmoothPlastic, { CanCollide = false })
	local core = Kit.cyl(d, "Nest", 0.4, 2.2, at(0, 1.6, 0), glow, Mat.Neon, { CanCollide = false })
	Kit.light(core, glow, 12, 1.6)
	-- dome and top rings
	Kit.cyl(d, "TopRing", 0.3, 3.9, at(0, 4.3, 0), glow, Mat.Neon, { CanCollide = false })
	Kit.part(d, "Dome", Vector3.new(2.6, 1.4, 2.6), at(0, 5.9, 0), steel, Mat.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
	Kit.cyl(d, "Beacon", 0.6, 0.6, at(0, 6.7, 0), Color3.fromRGB(255, 120, 200), Mat.Neon, { CanCollide = false })
	-- cables to the monitor
	Kit.rod(d, "Cable", at(-1.6, 1.2, 0.8).Position, at(-2.5, 1, 0.8).Position, 0.25, dark, Mat.Rubber, { CanCollide = false })
	Kit.rod(d, "Cable", at(-1.6, 4.4, -0.6).Position, at(-2.5, 4.8, 0.6).Position, 0.25, dark, Mat.Rubber, { CanCollide = false })
	-- a matching pipe on the right keeps the model centred
	Kit.rod(d, "Pipe", at(2, 1, 0).Position, at(2.4, 1, 0).Position, 0.5, steel, Mat.Metal, { CanCollide = false })
	Kit.rod(d, "Pipe", at(2.4, 1, 0).Position, at(2.4, 4, 0).Position, 0.5, steel, Mat.Metal, { CanCollide = false })
end

-------------------------------------------------------------------------
-- Cleaning station: expedition lab tent over the work table
-------------------------------------------------------------------------

local function cleaning(t: Model)
	local pivot = t:GetPivot() -- centre of the work surface
	local d = decor(t)
	style(t:FindFirstChild("WorkSurface"), Color3.fromRGB(150, 110, 72), Mat.WoodPlanks)
	for _, leg in t:GetChildren() do
		if leg.Name == "TableLeg" then style(leg, C.WoodDark, Mat.Wood) end
	end
	local floorY = -2.15 -- bottom of the table legs, relative to the work surface
	local function at(x, y, z) return pivot * CFrame.new(x, y, z) end
	-- canvas tent over the table (open at the front)
	Kit.canopy(d, at(0, floorY, 0.2), Vector3.new(7.6, 7, 6), Kit.Colors.Canvas)
	Kit.part(d, "BackCloth", Vector3.new(7.4, 5.5, 0.2), at(0, floorY + 3.6, 3.1), Color3.fromRGB(210, 196, 156), Mat.Fabric, { CanCollide = false })
	-- rug and a shelf of finds against the back
	Kit.part(d, "Rug", Vector3.new(7, 0.08, 5.6), at(0, floorY + 0.05, 0.2), Color3.fromRGB(150, 70, 55), Mat.Fabric, { CanCollide = false })
	Kit.part(d, "Shelf", Vector3.new(5, 0.25, 0.9), at(0, floorY + 3.4, 2.6), C.WoodLight, Mat.WoodPlanks, { CanCollide = false })
	for i = -2, 2 do
		Kit.part(d, "Find", Vector3.new(0.7, 0.5, 0.5), at(i * 0.95, floorY + 3.8, 2.6) * CFrame.Angles(0, i * 0.4, 0),
			if i % 2 == 0 then C.Bone else Color3.fromRGB(196, 170, 130), Mat.Slate, { CanCollide = false })
	end
	Kit.part(d, "Magnifier", Vector3.new(0.9, 0.9, 0.1), at(-1.4, 0.8, 0.6) * CFrame.Angles(math.rad(-60), 0, 0), Color3.fromRGB(190, 230, 255), Mat.Glass, { Transparency = 0.4, CanCollide = false })
	Kit.crate(d, at(-2.8, floorY, 1.8), 1.4)
	Kit.crate(d, at(2.8, floorY, 1.8), 1.4)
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
	incubator(templates:FindFirstChild("IncubatorMachine"))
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
	lighting()
	print("[MapBuild] Plot templates, plots and lighting done.")
end

return Plots
