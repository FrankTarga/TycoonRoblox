--!strict
--[[
	MapBuild.DNAExtractorModel — the DNA Extractor in the Merge Station's steampunk style:
	a cobblestone platform with steps, wooden pillars with brass clamps under a canvas
	roof with lanterns and a framed sign, brass/copper glass tanks with a cyan DNA helix
	and bubbles, copper side tubs piped to the tanks, and a brass control desk.

	DNAExtractorModel.build(slots) returns a new Model "DNAExtractorMachine" (not parented)
	with 1 tank (the normal extractor) or 2 tanks (the Dual DNA Extractor bought after the
	last speed upgrade). Local −Z is the front (the console side), the pivot is the ground
	point under the centre. PlotService uses it as the plot template.

	Names the scripts use:
	  MachineBase     PrimaryPart (the platform); reach is measured from it
	  Console         holds ExtractorInsertPrompt (E) and ExtractorCollectPrompt (F)
	  Tank<i>         glass of slot i; TankCore<i> its neon core (colour = slot state),
	                  Bubbles<i> a ParticleEmitter on the core (on while extracting)
	Attributes: MachineID = "DNA_EXTRACTOR", Slots = 1 | 2.
]]

local DNAExtractorModel = {}

local BRASS = Color3.fromHex("B8860B")
local COPPER = Color3.fromHex("8B5A2B")
local BRONZE = Color3.fromRGB(150, 105, 45)
local WOOD = Color3.fromRGB(122, 82, 48)
local WOOD_DARK = Color3.fromRGB(86, 56, 32)
local STONE = Color3.fromRGB(128, 124, 116)
local STONE_DARK = Color3.fromRGB(88, 86, 82)
local CANVAS = Color3.fromRGB(226, 207, 164)
local GLOW = Color3.fromRGB(60, 232, 220)
local LAMP = Color3.fromRGB(255, 190, 100)

DNAExtractorModel.CoreColors = {
	Idle = Color3.fromRGB(70, 120, 120),
	Processing = GLOW,
	OutputReady = Color3.fromRGB(90, 255, 120),
}

local BASE_H = 0.8 -- platform top

type Builder = { model: Model }

local function part(b: Builder, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in opts or {} do
		(p :: any)[k] = v
	end
	p.Parent = b.model
	return p
end

--- Upright cylinder: `height` tall, `diameter` wide, centred at `pos`.
local function disc(b: Builder, name: string, height: number, diameter: number, pos: Vector3, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local o: { [string]: any } = { Shape = Enum.PartType.Cylinder }
	for k, v in opts or {} do o[k] = v end
	return part(b, name, Vector3.new(height, diameter, diameter), CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2), color, material, o)
end

local function pipe(b: Builder, name: string, a: Vector3, c: Vector3, diameter: number, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local o: { [string]: any } = { Shape = Enum.PartType.Cylinder, CanCollide = false }
	for k, v in opts or {} do o[k] = v end
	return part(b, name, Vector3.new((c - a).Magnitude, diameter, diameter),
		CFrame.lookAt((a + c) / 2, c) * CFrame.Angles(0, math.pi / 2, 0), color, material, o)
end

local function prompt(parent: Instance, name: string, action: string, key: Enum.KeyCode, pad: Enum.KeyCode, hold: number)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = "DNA Extractor"
	p.KeyboardKeyCode = key
	p.GamepadKeyCode = pad
	p.HoldDuration = hold
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.Parent = parent
end

local function signText(board: BasePart, face: Enum.NormalId, title: string, sub: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.15
	gui.Parent = board
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.05, 0)
	pad.PaddingRight = UDim.new(0.05, 0)
	pad.PaddingTop = UDim.new(0.08, 0)
	pad.PaddingBottom = UDim.new(0.08, 0)
	pad.Parent = gui
	local function label(text: string, y: number, h: number, color: Color3, font: Enum.Font)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromScale(0, y)
		l.Size = UDim2.fromScale(1, h)
		l.Font = font
		l.TextScaled = true
		l.TextColor3 = color
		l.Text = text
		local s = Instance.new("UIStroke")
		s.Color = Color3.fromRGB(40, 24, 12)
		s.Thickness = 3
		s.Parent = l
		l.Parent = gui
	end
	label(title, 0, 0.6, GLOW, Enum.Font.FredokaOne)
	label(sub, 0.64, 0.36, Color3.fromRGB(255, 236, 200), Enum.Font.GothamBold)
end

-------------------------------------------------------------------------
-- PIECES
-------------------------------------------------------------------------

--- Platform: a rounded slab (box + two end discs) `w` wide, `d` deep, with 2 steps.
local function base(b: Builder, w: number, d: number): Part
	local straight = math.max(0.01, w - d)
	local platform = part(b, "MachineBase", Vector3.new(straight, BASE_H, d), CFrame.new(0, BASE_H / 2, 0), STONE, Enum.Material.Cobblestone)
	part(b, "BaseRim", Vector3.new(straight, 0.5, d + 0.6), CFrame.new(0, 0.25, 0), STONE_DARK, Enum.Material.Slate)
	for _, sx in { -1, 1 } do
		disc(b, "BaseEnd", BASE_H, d, Vector3.new(sx * straight / 2, BASE_H / 2, 0), STONE, Enum.Material.Cobblestone)
		disc(b, "BaseEndRim", 0.5, d + 0.6, Vector3.new(sx * straight / 2, 0.25, 0), STONE_DARK, Enum.Material.Slate)
	end
	-- two steps at the front (−Z)
	local z0 = -d / 2
	part(b, "Step", Vector3.new(4.5, BASE_H * 0.5, 1.2), CFrame.new(0, BASE_H * 0.25, z0 - 0.5), STONE, Enum.Material.Cobblestone)
	return platform
end

local function roof(b: Builder, px: number, zf: number, zb: number, title: string, sub: string)
	local top = 8.6
	for _, x in { -px, px } do
		for _, z in { zf, zb } do
			part(b, "Pillar", Vector3.new(0.9, top - BASE_H, 0.9), CFrame.new(x, (BASE_H + top) / 2, z), WOOD_DARK, Enum.Material.Wood)
			for _, y in { 2.4, 5.4, top - 0.4 } do
				part(b, "PillarClamp", Vector3.new(1.1, 0.3, 1.1), CFrame.new(x, y, z), BRASS, Enum.Material.Metal, { CanCollide = false })
			end
		end
		part(b, "TieBeam", Vector3.new(0.55, 0.55, zb - zf + 1.2), CFrame.new(x, top + 0.28, (zf + zb) / 2), WOOD, Enum.Material.Wood)
	end
	for _, z in { zf, zb } do
		part(b, "EaveBeam", Vector3.new(2 * px + 1.4, 0.5, 0.5), CFrame.new(0, top + 0.28, z), WOOD, Enum.Material.Wood)
	end
	-- flat canvas roof, slightly tilted to the back, with a brass edge
	local roofCf = CFrame.new(0, top + 0.75, (zf + zb) / 2) * CFrame.Angles(math.rad(-4), 0, 0)
	part(b, "Canvas", Vector3.new(2 * px + 1.6, 0.3, zb - zf + 2.4), roofCf, CANVAS, Enum.Material.Fabric)
	part(b, "RoofEdge", Vector3.new(2 * px + 1.8, 0.18, 0.3), roofCf * CFrame.new(0, 0, -(zb - zf + 2.4) / 2), BRASS, Enum.Material.Metal, { CanCollide = false })

	-- lanterns under the front eave
	for _, x in { -px + 1.2, px - 1.2 } do
		local hookY = top
		part(b, "LanternChain", Vector3.new(0.1, 0.8, 0.1), CFrame.new(x, hookY - 0.4, zf), Color3.fromRGB(60, 50, 40), Enum.Material.Metal, { CanCollide = false })
		part(b, "Lantern", Vector3.new(0.7, 0.9, 0.7), CFrame.new(x, hookY - 1.25, zf), BRASS, Enum.Material.Metal, { CanCollide = false, Transparency = 0.55 })
		part(b, "LanternCap", Vector3.new(0.85, 0.2, 0.85), CFrame.new(x, hookY - 0.75, zf), COPPER, Enum.Material.Metal, { CanCollide = false })
		local flame = part(b, "LanternGlow", Vector3.new(0.42, 0.6, 0.42), CFrame.new(x, hookY - 1.25, zf), LAMP, Enum.Material.Neon, { CanCollide = false })
		local light = Instance.new("PointLight")
		light.Color = LAMP
		light.Range = 10
		light.Brightness = 1
		light.Parent = flame
	end

	-- framed sign on the roof's front edge
	local signY = top + 1.9
	local signZ = zf - 0.6
	local width = math.min(2 * px + 1, 11)
	local board = part(b, "Sign", Vector3.new(width, 1.9, 0.3), CFrame.new(0, signY, signZ), WOOD_DARK, Enum.Material.WoodPlanks)
	for _, y in { -1, 1 } do
		part(b, "SignFrame", Vector3.new(width + 0.4, 0.22, 0.4), CFrame.new(0, signY + y, signZ), BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	for _, x in { -(width / 2 + 0.1), width / 2 + 0.1 } do
		part(b, "SignFrame", Vector3.new(0.22, 2.2, 0.4), CFrame.new(x, signY, signZ), BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	signText(board, Enum.NormalId.Front, title, sub)
	signText(board, Enum.NormalId.Back, title, sub)
end

--- A tank for slot `i` centred at (x, z): glass `g` wide and `h` tall (the Dual uses two
--- slimmer, taller tanks so it keeps the normal extractor's size).
local function tank(b: Builder, i: number, x: number, z: number, g: number?, h: number?)
	local y0 = BASE_H
	local gw = g or 3.4
	local gh = h or 4.6
	local slim = gw < 3
	disc(b, "TankBase", 0.8, gw + 0.8, Vector3.new(x, y0 + 0.4, z), COPPER, Enum.Material.Metal)
	disc(b, "TankRing", 0.25, gw + 1.1, Vector3.new(x, y0 + 0.75, z), BRASS, Enum.Material.Metal, { CanCollide = false })
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		local r = (gw + 0.8) / 2
		part(b, "Rivet", Vector3.new(0.25, 0.25, 0.25), CFrame.new(x + math.cos(a) * r, y0 + 0.4, z + math.sin(a) * r), BRASS, Enum.Material.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	local glassBottom, glassTop = y0 + 0.8, y0 + 0.8 + gh
	-- not Enum.Material.Glass: it hides transparent parts behind it (the helix)
	disc(b, "Tank" .. i, glassTop - glassBottom, gw, Vector3.new(x, (glassBottom + glassTop) / 2, z),
		Color3.fromRGB(90, 220, 235), Enum.Material.SmoothPlastic, { Transparency = 0.7, Reflectance = 0.1, CastShadow = false })
	for _, f in { 0.33, 0.67 } do
		disc(b, "TankBand", 0.18, gw + 0.2, Vector3.new(x, glassBottom + gh * f, z), BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	disc(b, "TankTop", 0.7, gw + 0.6, Vector3.new(x, glassTop + 0.35, z), COPPER, Enum.Material.Metal)
	disc(b, "TankTopRing", 0.2, gw + 0.9, Vector3.new(x, glassTop + 0.05, z), BRASS, Enum.Material.Metal, { CanCollide = false })
	disc(b, "TankDome", 0.45, gw * 0.7, Vector3.new(x, glassTop + 0.9, z), BRASS, Enum.Material.Metal)
	if not slim then
		disc(b, "TankVent", 0.8, 0.5, Vector3.new(x, glassTop + 1.4, z), COPPER, Enum.Material.Metal)
	end
	local helixR = gw * 0.26
	-- DNA double helix inside the glass
	local turns, beads = 2, 16
	for strand = 0, 1 do
		for k = 0, beads - 1 do
			local t = k / (beads - 1)
			local a = t * turns * math.pi * 2 + strand * math.pi
			local y = glassBottom + 0.5 + t * (glassTop - glassBottom - 1.2)
			part(b, "Helix", Vector3.new(0.28, 0.28, 0.28), CFrame.new(x + math.cos(a) * helixR, y, z + math.sin(a) * helixR),
				if strand == 0 then GLOW else Color3.fromRGB(255, 120, 200), Enum.Material.Neon,
				{ Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false, CastShadow = false })
		end
	end
	local core = part(b, "TankCore" .. i, Vector3.new(0.9, 0.9, 0.9), CFrame.new(x, glassBottom + 0.6, z), DNAExtractorModel.CoreColors.Idle, Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false })
	local light = Instance.new("PointLight")
	light.Name = "CoreLight"
	light.Color = GLOW
	light.Range = 9
	light.Brightness = 0.8
	light.Parent = core
	local bubbles = Instance.new("ParticleEmitter")
	bubbles.Name = "Bubbles" .. i
	bubbles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	bubbles.Color = ColorSequence.new(Color3.fromRGB(140, 250, 255))
	bubbles.LightEmission = 0.8
	bubbles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0.1) })
	bubbles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 0.8) })
	bubbles.Lifetime = NumberRange.new(1.6, 2.2)
	bubbles.Speed = NumberRange.new(1.6, 2.4)
	bubbles.SpreadAngle = Vector2.new(15, 15)
	bubbles.EmissionDirection = Enum.NormalId.Top
	bubbles.Rate = 14
	bubbles.Enabled = false
	bubbles.Parent = core
end

--- Copper tub with cyan liquid at (x, z), piped to the tank at (tx, tz).
local function tub(b: Builder, x: number, z: number, tx: number, tz: number, liquid: Color3?)
	local y0 = BASE_H
	local glow = liquid or GLOW
	disc(b, "Tub", 1.4, 2.2, Vector3.new(x, y0 + 0.7, z), BRONZE, Enum.Material.Metal)
	disc(b, "TubRim", 0.2, 2.4, Vector3.new(x, y0 + 1.35, z), BRASS, Enum.Material.Metal, { CanCollide = false })
	disc(b, "TubLiquid", 0.1, 1.9, Vector3.new(x, y0 + 1.3, z), glow, Enum.Material.Neon, { CanCollide = false, Transparency = 0.15 })
	local from = Vector3.new(x, y0 + 0.35, z)
	local to = Vector3.new(tx, y0 + 0.35, tz)
	local dir = (to - from).Unit
	pipe(b, "Pipe", from + dir * 1.1, to - dir * 2.1, 0.4, COPPER, Enum.Material.Metal)
	pipe(b, "PipeGlow", from + dir * 1.1 + Vector3.new(0, 0.22, 0), to - dir * 2.1 + Vector3.new(0, 0.22, 0), 0.14, glow, Enum.Material.Neon, { CanQuery = false })
end

--- Brass control desk at depth `z`; `addPrompts(body)` puts the machine's prompts on it.
local function console(b: Builder, z: number, width: number, addPrompts: ((body: BasePart) -> ())?, screenColor: Color3?)
	local y0 = BASE_H
	local body = part(b, "Console", Vector3.new(width, 2.4, 1.3), CFrame.new(0, y0 + 1.2, z), BRONZE, Enum.Material.Metal)
	part(b, "ConsoleTop", Vector3.new(width + 0.4, 0.25, 1.6), CFrame.new(0, y0 + 2.53, z), WOOD_DARK, Enum.Material.Wood)
	part(b, "ConsoleTrim", Vector3.new(width + 0.2, 0.2, 1.45), CFrame.new(0, y0 + 0.1, z), COPPER, Enum.Material.Metal, { CanCollide = false })
	local screen = part(b, "ConsoleScreen", Vector3.new(width * 0.5, 1, 0.08), CFrame.new(0, y0 + 1.6, z - 0.68) * CFrame.Angles(math.rad(-12), 0, 0), screenColor or GLOW, Enum.Material.Neon, { CanCollide = false })
	screen.Transparency = 0.15
	part(b, "ScreenFrame", Vector3.new(width * 0.5 + 0.25, 1.25, 0.06), CFrame.new(0, y0 + 1.6, z - 0.66) * CFrame.Angles(math.rad(-12), 0, 0), BRASS, Enum.Material.Metal, { CanCollide = false })
	for _, sx in { -1, 1 } do
		local at = CFrame.new(sx * (width * 0.25 + 0.6), y0 + 1.7, z - 0.68)
		part(b, "Gauge", Vector3.new(0.15, 0.7, 0.7), at * CFrame.Angles(0, math.pi / 2, 0), BRASS, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder, CanCollide = false })
		part(b, "GaugeFace", Vector3.new(0.04, 0.55, 0.55), at * CFrame.new(0, 0, -0.07) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(245, 238, 220), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, CanCollide = false })
		part(b, "GaugeNeedle", Vector3.new(0.04, 0.22, 0.03), at * CFrame.new(0, 0.07, -0.11) * CFrame.Angles(0, 0, math.rad(if sx < 0 then 35 else -50)), Color3.fromRGB(190, 30, 30), Enum.Material.SmoothPlastic, { CanCollide = false })
	end
	for k, x in { -width * 0.3, width * 0.3 } do
		local tilt = math.rad(if k == 1 then 25 else -25)
		local pivot = CFrame.new(x, y0 + 2.65, z + 0.25) * CFrame.Angles(tilt, 0, 0)
		part(b, "LeverBase", Vector3.new(0.3, 0.18, 0.4), CFrame.new(x, y0 + 2.7, z + 0.25), COPPER, Enum.Material.Metal, { CanCollide = false })
		part(b, "Lever", Vector3.new(0.1, 0.9, 0.1), pivot * CFrame.new(0, 0.45, 0), Color3.fromRGB(70, 70, 75), Enum.Material.Metal, { CanCollide = false })
		part(b, "LeverKnob", Vector3.new(0.28, 0.28, 0.28), pivot * CFrame.new(0, 0.9, 0), if k == 2 then GLOW else Color3.fromRGB(200, 40, 40), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	if addPrompts then
		addPrompts(body)
	else
		prompt(body, "ExtractorInsertPrompt", "Insert Fossil", Enum.KeyCode.E, Enum.KeyCode.ButtonX, 0.5)
		prompt(body, "ExtractorCollectPrompt", "Collect DNA", Enum.KeyCode.F, Enum.KeyCode.ButtonY, 0)
	end
end

-------------------------------------------------------------------------
-- PUBLIC
-------------------------------------------------------------------------

--- Builds the extractor with `slots` tanks (1 or 2) at the origin (pivot = ground centre).
function DNAExtractorModel.build(slots: number): Model
	local dual = slots >= 2
	local model = Instance.new("Model")
	model.Name = "DNAExtractorMachine"
	local b: Builder = { model = model }

	-- Same footprint for both: the Dual has two slimmer, taller tanks side by side.
	local w, d = 9.5, 8.5
	local platform = base(b, w, d)
	local px = 3.9
	roof(b, px, -2.9, 3.0, if dual then "DUAL DNA EXTRACTOR" else "DNA EXTRACTOR",
		if dual then "2 Fossils at Once" else "Clean Fossil → DNA")

	local tankZ = 1.3
	if dual then
		-- Chamber A and Chamber B, joined at the top by a brass pipe with a steam vent
		local g, h = 2.5, 5.1
		tank(b, 1, -1.8, tankZ, g, h)
		tank(b, 2, 1.8, tankZ, g, h)
		local lidY = BASE_H + 0.8 + h + 0.55
		pipe(b, "BridgePipe", Vector3.new(-1.8, lidY, tankZ), Vector3.new(1.8, lidY, tankZ), 0.45, BRASS, Enum.Material.Metal)
		disc(b, "BridgeVent", 0.7, 0.5, Vector3.new(0, lidY + 0.45, tankZ), COPPER, Enum.Material.Metal)
		tub(b, -3.0, -1.6, -1.8, tankZ)
		tub(b, 3.0, -1.6, 1.8, tankZ)
	else
		tank(b, 1, 0, tankZ)
		tub(b, -3.0, -1.2, 0, tankZ)
		tub(b, 3.0, -1.2, 0, tankZ)
	end
	console(b, -2.3, 3.4)

	model.PrimaryPart = platform
	model.WorldPivot = CFrame.new()
	model:SetAttribute("MachineID", "DNA_EXTRACTOR")
	model:SetAttribute("Slots", if dual then 2 else 1)
	return model
end

-- Pieces shared with the other machines in this style (MapBuild.IncubatorModel).
DNAExtractorModel.Kit = {
	BASE_H = BASE_H,
	Colors = { BRASS = BRASS, COPPER = COPPER, BRONZE = BRONZE, WOOD = WOOD, WOOD_DARK = WOOD_DARK, STONE = STONE, CANVAS = CANVAS, GLOW = GLOW, LAMP = LAMP },
	newBuilder = function(model: Model): Builder return { model = model } end,
	part = part,
	disc = disc,
	pipe = pipe,
	base = base,
	roof = roof,
	tub = tub,
	console = console,
}

return DNAExtractorModel
