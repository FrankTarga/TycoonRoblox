--!strict
--[[
	MapBuild.MergeStation — the Merge Station model: a steampunk expedition workshop.

	MergeStation.build(origin) returns a new Model "MergeStation" (tag MergeMachine is
	added by the caller). `origin` is the ground point under the station's centre line,
	its local −Z the front (towards the plaza). Functional parts keep the names the
	scripts use:
	  - Platform        PrimaryPart; the model's pivot = its centre, upright (MergeService
	                    measures the 20-stud reach from it)
	  - Console         holds MergeOpenPrompt (E) and MergeCollectPrompt (F)
	  - HologramAnchor  inside the glass capsule; the client spins the dinosaurs there
	  - Pedestal1..3 / PedestalPad1..3  the three inputs
	Look: round cobblestone base with 3 wide steps and a low wooden fence (front left
	open), 4 wooden pillars with brass clamps holding an open canvas gable roof with two
	warm lanterns, a framed "MERGE & EVOLVE" sign on the ridge, a brass/copper glass
	capsule with a cyan energy helix and two smoking chimneys, three brass pedestals piped
	to the capsule with copper pipes, and a brass control desk with gauges and levers.

	Used by MergeService (fallback when the place has no station) and run at edit time to
	rebuild Workspace.MergeStation in place (see MergeStation.rebuild).
]]

local CollectionService = game:GetService("CollectionService")

local MergeStation = {}

local BRASS = Color3.fromHex("B8860B")
local COPPER = Color3.fromHex("8B5A2B")
local BRONZE = Color3.fromRGB(150, 105, 45)
local WOOD = Color3.fromRGB(122, 82, 48)
local WOOD_DARK = Color3.fromRGB(86, 56, 32)
local STONE = Color3.fromRGB(128, 124, 116)
local STONE_DARK = Color3.fromRGB(88, 86, 82)
local CANVAS = Color3.fromRGB(226, 207, 164)
local GLOW = Color3.fromRGB(60, 232, 220) -- cyan-turquoise energy
local LAMP = Color3.fromRGB(255, 190, 100)

local OPEN_PROMPT_NAME = "MergeOpenPrompt"
local COLLECT_PROMPT_NAME = "MergeCollectPrompt"

local PLATFORM_Y = 1.6 -- top of the stone base
local CAPSULE = Vector3.new(0, 0, 6) -- capsule centre (ground)
local ANCHOR_Y = 5.8 -- HologramAnchor height (same as the old station)

type Builder = {
	model: Model,
	origin: CFrame,
}

local function part(b: Builder, name: string, size: Vector3, localCf: CFrame, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = b.origin * localCf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts then
		for k, v in opts do
			(p :: any)[k] = v
		end
	end
	p.Parent = b.model
	return p
end

--- Upright cylinder (Roblox cylinders run along X): `height` tall, `diameter` wide.
local function disc(b: Builder, name: string, height: number, diameter: number, pos: Vector3, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local o = { Shape = Enum.PartType.Cylinder }
	for k, v in opts or {} do
		o[k] = v
	end
	return part(b, name, Vector3.new(height, diameter, diameter), CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2), color, material, o)
end

--- Horizontal cylinder from a to b (local points).
local function pipe(b: Builder, name: string, a: Vector3, c: Vector3, diameter: number, color: Color3, material: Enum.Material, opts: { [string]: any }?): Part
	local o = { Shape = Enum.PartType.Cylinder, CanCollide = false }
	for k, v in opts or {} do
		o[k] = v
	end
	return part(b, name, Vector3.new((c - a).Magnitude, diameter, diameter),
		CFrame.lookAt((a + c) / 2, c) * CFrame.Angles(0, math.pi / 2, 0), color, material, o)
end

local function prompt(parent: Instance, name: string, action: string, key: Enum.KeyCode, pad: Enum.KeyCode)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = "Merge Machine"
	p.KeyboardKeyCode = key
	p.GamepadKeyCode = pad
	p.HoldDuration = 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Parent = parent
end

local function signFace(board: BasePart, face: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.15
	gui.Parent = board
	-- padding keeps the text off the frame (the old sign clipped at the edges)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.06, 0)
	pad.PaddingRight = UDim.new(0.06, 0)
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
	label("MERGE & EVOLVE", 0, 0.6, GLOW, Enum.Font.FredokaOne)
	label("3 Same Dinosaurs → 1 Evolved", 0.64, 0.36, Color3.fromRGB(255, 236, 200), Enum.Font.GothamBold)
end

local function smoke(at: BasePart)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Smoke"
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(245, 245, 245))
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 2.2) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(1.6, 2.4)
	e.Rate = 3
	e.Speed = NumberRange.new(1.5, 2.5)
	e.SpreadAngle = Vector2.new(12, 12)
	e.Acceleration = Vector3.new(0.4, 0.6, 0)
	e.EmissionDirection = Enum.NormalId.Top
	e.Parent = at
end

-------------------------------------------------------------------------
-- PIECES
-------------------------------------------------------------------------

local function base(b: Builder): Part
	-- Round cobblestone platform (PrimaryPart) with a darker slate rim below its top
	local platform = disc(b, "Platform", PLATFORM_Y, 22, Vector3.new(0, PLATFORM_Y / 2, 2), STONE, Enum.Material.Cobblestone)
	-- pivot upright at the platform centre (the cylinder itself is turned on its side)
	platform.PivotOffset = CFrame.Angles(0, 0, -math.pi / 2)
	disc(b, "PlatformRim", 1.4, 22.8, Vector3.new(0, 0.7, 2), STONE_DARK, Enum.Material.Slate)

	-- 3 wide steps up to the open front (the first one reaches under the platform edge)
	local steps = { { h = PLATFORM_Y, z0 = -10, z1 = -6 }, { h = 1.07, z0 = -11.4, z1 = -10 }, { h = 0.53, z0 = -12.8, z1 = -11.4 } }
	for _, s in steps do
		part(b, "Step", Vector3.new(10, s.h, s.z1 - s.z0), CFrame.new(0, s.h / 2, (s.z0 + s.z1) / 2), STONE, Enum.Material.Cobblestone)
		part(b, "StepNosing", Vector3.new(10.2, 0.12, 0.3), CFrame.new(0, s.h + 0.02, s.z0 + 0.15), BRONZE, Enum.Material.Metal, { CanCollide = false })
	end

	-- Low wooden fence on the rim, open at the front (around the steps)
	local r = 10.4
	local posts: { [number]: Vector3 } = {}
	for i = 0, 11 do
		local deg = i * 30
		local a = math.rad(deg)
		local p = Vector3.new(math.cos(a) * r, PLATFORM_Y, 2 + math.sin(a) * r)
		-- front = local −Z (sin < 0); leave 240°..300° open
		if not (deg >= 240 and deg <= 300) then
			posts[i] = p
			part(b, "FencePost", Vector3.new(0.5, 2.4, 0.5), CFrame.new(p + Vector3.new(0, 1.2, 0)), WOOD_DARK, Enum.Material.Wood)
		end
	end
	for i = 0, 11 do
		local a, c = posts[i], posts[(i + 1) % 12]
		if a and c then
			for _, y in { 1.0, 1.9 } do
				local p0, p1 = a + Vector3.new(0, y, 0), c + Vector3.new(0, y, 0)
				part(b, "FenceRail", Vector3.new(0.25, 0.3, (p1 - p0).Magnitude), CFrame.lookAt((p0 + p1) / 2, p1), WOOD, Enum.Material.WoodPlanks)
			end
		end
	end
	return platform
end

local function roof(b: Builder)
	local px, zf, zb = 7.5, -4.5, 8.5 -- pillar x, front z, back z
	local top = 13.6
	for _, x in { -px, px } do
		for _, z in { zf, zb } do
			part(b, "Pillar", Vector3.new(1.2, top - PLATFORM_Y, 1.2), CFrame.new(x, (PLATFORM_Y + top) / 2, z), WOOD_DARK, Enum.Material.Wood)
			for _, y in { 3.0, 8.0, top - 0.6 } do
				part(b, "PillarClamp", Vector3.new(1.45, 0.4, 1.45), CFrame.new(x, y, z), BRASS, Enum.Material.Metal, { CanCollide = false })
			end
		end
		-- tie beam over each pair of pillars (front to back)
		part(b, "TieBeam", Vector3.new(0.7, 0.7, zb - zf + 1.6), CFrame.new(x, top + 0.35, (zf + zb) / 2), WOOD, Enum.Material.Wood)
	end
	-- eave beams and the ridge beam (left to right)
	local ridgeY, ridgeZ, eaveY = 16.2, 2, top + 0.35
	part(b, "EaveBeam", Vector3.new(2 * px + 2, 0.6, 0.6), CFrame.new(0, eaveY, zf), WOOD, Enum.Material.Wood)
	part(b, "EaveBeam", Vector3.new(2 * px + 2, 0.6, 0.6), CFrame.new(0, eaveY, zb), WOOD, Enum.Material.Wood)
	part(b, "RidgeBeam", Vector3.new(2 * px + 2.4, 0.7, 0.7), CFrame.new(0, ridgeY, ridgeZ), WOOD_DARK, Enum.Material.Wood)
	-- rafters from each eave up to the ridge
	for _, x in { -px, 0, px } do
		for _, z in { zf, zb } do
			local a, c = Vector3.new(x, eaveY, z), Vector3.new(x, ridgeY, ridgeZ)
			part(b, "Rafter", Vector3.new(0.4, 0.4, (c - a).Magnitude), CFrame.lookAt((a + c) / 2, c), WOOD, Enum.Material.Wood)
		end
	end
	-- canvas: two slopes with a small overhang past the eaves
	for _, z in { zf - 1.2, zb + 1.2 } do
		local a, c = Vector3.new(0, eaveY + 0.1 - 0.45, z), Vector3.new(0, ridgeY + 0.45, ridgeZ)
		part(b, "Canvas", Vector3.new(2 * px + 2.6, 0.2, (c - a).Magnitude),
			CFrame.lookAt((a + c) / 2, c) * CFrame.new(0, 0.3, 0), CANVAS, Enum.Material.Fabric, { CastShadow = true })
	end

	-- two hanging lanterns under the front eave
	for _, x in { -4.5, 4.5 } do
		local hookY = eaveY - 0.3
		part(b, "LanternChain", Vector3.new(0.12, 1.4, 0.12), CFrame.new(x, hookY - 0.7, zf), Color3.fromRGB(60, 50, 40), Enum.Material.Metal, { CanCollide = false })
		part(b, "Lantern", Vector3.new(0.9, 1.2, 0.9), CFrame.new(x, hookY - 2, zf), BRASS, Enum.Material.Metal, { CanCollide = false, Transparency = 0.55 })
		part(b, "LanternCap", Vector3.new(1.05, 0.25, 1.05), CFrame.new(x, hookY - 1.3, zf), COPPER, Enum.Material.Metal, { CanCollide = false })
		local flame = part(b, "LanternGlow", Vector3.new(0.55, 0.8, 0.55), CFrame.new(x, hookY - 2, zf), LAMP, Enum.Material.Neon, { CanCollide = false })
		local light = Instance.new("PointLight")
		light.Color = LAMP
		light.Range = 14
		light.Brightness = 1.1
		light.Shadows = true
		light.Parent = flame
	end

	-- framed sign standing on the ridge, readable from the plaza (front = local −Z)
	local signY = ridgeY + 2.4
	for _, x in { -5.5, 5.5 } do
		part(b, "SignPost", Vector3.new(0.35, 2.4, 0.35), CFrame.new(x, ridgeY + 0.9, ridgeZ), BRASS, Enum.Material.Metal)
	end
	local board = part(b, "Sign", Vector3.new(14, 3.4, 0.4), CFrame.new(0, signY, ridgeZ), WOOD_DARK, Enum.Material.WoodPlanks)
	for _, y in { -1.8, 1.8 } do
		part(b, "SignFrame", Vector3.new(14.6, 0.3, 0.55), CFrame.new(0, signY + y, ridgeZ), BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	for _, x in { -7.15, 7.15 } do
		part(b, "SignFrame", Vector3.new(0.3, 3.9, 0.55), CFrame.new(x, signY, ridgeZ), BRASS, Enum.Material.Metal, { CanCollide = false })
		part(b, "SignRivet", Vector3.new(0.45, 0.45, 0.45), CFrame.new(x, signY + 1.8, ridgeZ - 0.3), COPPER, Enum.Material.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
		part(b, "SignRivet", Vector3.new(0.45, 0.45, 0.45), CFrame.new(x, signY - 1.8, ridgeZ - 0.3), COPPER, Enum.Material.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	signFace(board, Enum.NormalId.Front)
	signFace(board, Enum.NormalId.Back)
end

local function capsule(b: Builder)
	local cx, cz = CAPSULE.X, CAPSULE.Z
	local y0 = PLATFORM_Y
	disc(b, "CapsuleBase", 1.1, 8.4, Vector3.new(cx, y0 + 0.55, cz), COPPER, Enum.Material.Metal)
	disc(b, "CapsuleRing", 0.35, 8.9, Vector3.new(cx, y0 + 1.0, cz), BRASS, Enum.Material.Metal, { CanCollide = false })
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		part(b, "Rivet", Vector3.new(0.35, 0.35, 0.35), CFrame.new(cx + math.cos(a) * 4.25, y0 + 0.55, cz + math.sin(a) * 4.25), BRASS, Enum.Material.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	local glassBottom, glassTop = y0 + 1.1, 10.4
	disc(b, "CapsuleGlass", glassTop - glassBottom, 7, Vector3.new(cx, (glassBottom + glassTop) / 2, cz),
		-- solid, so nobody walks into the hologram. Not Enum.Material.Glass: Glass hides
		-- every transparent part behind it (the ForceField holograms and the helix vanished)
		Color3.fromRGB(90, 220, 235), Enum.Material.SmoothPlastic, { Transparency = 0.7, Reflectance = 0.1, CastShadow = false })
	for _, y in { 4.4, 8.4 } do
		disc(b, "CapsuleBand", 0.25, 7.25, Vector3.new(cx, y, cz), BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	disc(b, "CapsuleTop", 1.2, 8, Vector3.new(cx, glassTop + 0.6, cz), COPPER, Enum.Material.Metal)
	disc(b, "CapsuleTopRing", 0.3, 8.5, Vector3.new(cx, glassTop + 0.15, cz), BRASS, Enum.Material.Metal, { CanCollide = false })
	disc(b, "CapsuleDome", 0.6, 5, Vector3.new(cx, glassTop + 1.5, cz), BRASS, Enum.Material.Metal)

	-- two little chimneys puffing white smoke
	for _, x in { -1.8, 1.8 } do
		disc(b, "Chimney", 2, 0.8, Vector3.new(cx + x, glassTop + 2.2, cz), COPPER, Enum.Material.Metal)
		disc(b, "ChimneyRim", 0.25, 1.05, Vector3.new(cx + x, glassTop + 3.2, cz), BRASS, Enum.Material.Metal, { CanCollide = false })
		local vent = part(b, "ChimneyVent", Vector3.new(0.5, 0.1, 0.5), CFrame.new(cx + x, glassTop + 3.3, cz), Color3.fromRGB(30, 30, 30), Enum.Material.SmoothPlastic, { CanCollide = false, Transparency = 1 })
		smoke(vent)
	end

	-- cyan energy helix around the hologram (centred on HologramAnchor)
	local turns, beads = 2.5, 30
	for i = 0, beads - 1 do
		local t = i / (beads - 1)
		local a = t * turns * math.pi * 2
		local y = glassBottom + 0.5 + t * (glassTop - glassBottom - 1)
		part(b, "Helix", Vector3.new(0.4, 0.4, 0.4), CFrame.new(cx + math.cos(a) * 2.9, y, cz + math.sin(a) * 2.9), GLOW, Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false, CastShadow = false, Transparency = 0.1 })
	end
	local core = part(b, "Core", Vector3.new(1.2, 1.2, 1.2), CFrame.new(cx, glassTop - 0.9, cz), GLOW, Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false })
	local light = Instance.new("PointLight")
	light.Color = GLOW
	light.Range = 16
	light.Brightness = 1.4
	light.Parent = core
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(GLOW)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(0.8, 1.4)
	sparks.Speed = NumberRange.new(1, 2.5)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Rate = 10
	sparks.Parent = core

	-- where the client shows the player's dinosaurs while they merge
	part(b, "HologramAnchor", Vector3.new(1, 1, 1), CFrame.new(cx, ANCHOR_Y, cz), GLOW, Enum.Material.SmoothPlastic,
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
end

local function pedestals(b: Builder)
	local spots = { Vector3.new(-6.5, 0, -2), Vector3.new(0, 0, -4), Vector3.new(6.5, 0, -2) }
	for i, p in spots do
		local y0 = PLATFORM_Y
		disc(b, "PedestalFoot", 0.35, 3.3, Vector3.new(p.X, y0 + 0.175, p.Z), COPPER, Enum.Material.Metal)
		disc(b, "Pedestal" .. i, 1.6, 2.8, Vector3.new(p.X, y0 + 0.8, p.Z), BRASS, Enum.Material.Metal)
		disc(b, "PedestalRing", 0.25, 3.0, Vector3.new(p.X, y0 + 1.45, p.Z), COPPER, Enum.Material.Metal, { CanCollide = false })
		disc(b, "PedestalPad" .. i, 0.2, 2.4, Vector3.new(p.X, y0 + 1.7, p.Z), GLOW, Enum.Material.Neon, { CanCollide = false })

		-- copper pipe along the floor to the capsule base, with a cyan energy line on top
		local from = Vector3.new(p.X, y0 + 0.3, p.Z)
		local to = Vector3.new(CAPSULE.X, y0 + 0.3, CAPSULE.Z)
		local dir = (to - from).Unit
		local a, c = from + dir * 1.5, to - dir * 4.1
		pipe(b, "Pipe", a, c, 0.6, COPPER, Enum.Material.Metal)
		pipe(b, "PipeGlow", a + Vector3.new(0, 0.32, 0), c + Vector3.new(0, 0.32, 0), 0.22, GLOW, Enum.Material.Neon, { CanQuery = false })
		for _, t in { 0.25, 0.75 } do
			local at = a:Lerp(c, t)
			part(b, "PipeClamp", Vector3.new(0.85, 0.85, 0.3), CFrame.lookAt(at, at + dir), BRASS, Enum.Material.Metal, { CanCollide = false })
		end
	end
end

local function console(b: Builder)
	local z = -7
	local y0 = PLATFORM_Y
	-- Console: same size/place as before, so the prompts sit where players expect them
	local body = part(b, "Console", Vector3.new(4, 3, 1.6), CFrame.new(0, y0 + 1.5, z), BRONZE, Enum.Material.Metal)
	part(b, "ConsoleTop", Vector3.new(4.5, 0.3, 2.0), CFrame.new(0, y0 + 3.15, z), WOOD_DARK, Enum.Material.Wood)
	part(b, "ConsoleTrim", Vector3.new(4.2, 0.25, 1.75), CFrame.new(0, y0 + 0.15, z), COPPER, Enum.Material.Metal, { CanCollide = false })
	-- slanted cyan screen on the front (faces the player at the steps)
	local screen = part(b, "ConsoleScreen", Vector3.new(2.4, 1.3, 0.1), CFrame.new(0, y0 + 2.2, z - 0.85) * CFrame.Angles(math.rad(-12), 0, 0), GLOW, Enum.Material.Neon, { CanCollide = false })
	screen.Transparency = 0.15
	part(b, "ScreenFrame", Vector3.new(2.7, 1.6, 0.08), CFrame.new(0, y0 + 2.2, z - 0.82) * CFrame.Angles(math.rad(-12), 0, 0), BRASS, Enum.Material.Metal, { CanCollide = false })
	-- two pressure gauges either side of the screen
	for _, x in { -1.6, 1.6 } do
		local at = CFrame.new(x, y0 + 2.3, z - 0.85)
		part(b, "Gauge", Vector3.new(0.18, 0.85, 0.85), at * CFrame.Angles(0, math.pi / 2, 0), BRASS, Enum.Material.Metal, { Shape = Enum.PartType.Cylinder, CanCollide = false })
		part(b, "GaugeFace", Vector3.new(0.05, 0.65, 0.65), at * CFrame.new(0, 0, -0.08) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(245, 238, 220), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Cylinder, CanCollide = false })
		part(b, "GaugeNeedle", Vector3.new(0.05, 0.28, 0.03), at * CFrame.new(0, 0.08, -0.13) * CFrame.Angles(0, 0, math.rad(if x < 0 then 35 else -50)), Color3.fromRGB(190, 30, 30), Enum.Material.SmoothPlastic, { CanCollide = false })
	end
	-- levers on top
	for i, x in { -1.4, -0.9, 1.4 } do
		local tilt = math.rad(if i == 2 then -25 else 25)
		local pivot = CFrame.new(x, y0 + 3.3, z + 0.3) * CFrame.Angles(tilt, 0, 0)
		part(b, "LeverBase", Vector3.new(0.35, 0.2, 0.5), CFrame.new(x, y0 + 3.35, z + 0.3), COPPER, Enum.Material.Metal, { CanCollide = false })
		part(b, "Lever", Vector3.new(0.12, 1.1, 0.12), pivot * CFrame.new(0, 0.55, 0), Color3.fromRGB(70, 70, 75), Enum.Material.Metal, { CanCollide = false })
		part(b, "LeverKnob", Vector3.new(0.32, 0.32, 0.32), pivot * CFrame.new(0, 1.1, 0), if i == 3 then GLOW else Color3.fromRGB(200, 40, 40), Enum.Material.SmoothPlastic, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	prompt(body, OPEN_PROMPT_NAME, "Open Merge", Enum.KeyCode.E, Enum.KeyCode.ButtonX)
	prompt(body, COLLECT_PROMPT_NAME, "Collect Dinosaur", Enum.KeyCode.F, Enum.KeyCode.ButtonY)
end

-------------------------------------------------------------------------
-- PUBLIC
-------------------------------------------------------------------------

--- Builds the station (not parented). `origin`: ground point, local −Z = front.
function MergeStation.build(origin: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "MergeStation"
	local b: Builder = { model = model, origin = origin }
	local platform = base(b)
	roof(b)
	capsule(b)
	pedestals(b)
	console(b)
	model.PrimaryPart = platform
	return model
end

--- The ground origin of an existing station: under its Platform's centre (the old and
--- new stations both centre the Platform 2 studs behind the origin).
function MergeStation.originOf(station: Model): CFrame
	local pivot = station:GetPivot()
	local flat = CFrame.new(pivot.Position) * CFrame.fromOrientation(0, select(2, pivot:ToOrientation()), 0)
	local platform = station:FindFirstChild("Platform")
	-- the platform's thickness is its smallest side (a box before, a turned cylinder now)
	local y = if platform and platform:IsA("BasePart")
		then platform.Position.Y - math.min(platform.Size.X, platform.Size.Y, platform.Size.Z) / 2
		else flat.Y - 0.8
	return CFrame.new(flat.X, y, flat.Z) * flat.Rotation * CFrame.new(0, 0, -2)
end

--- Edit-time: replaces Workspace.MergeStation with the new look at the same place,
--- keeping its tags and attributes.
function MergeStation.rebuild(): Model
	local old = workspace:FindFirstChild("MergeStation")
	assert(old and old:IsA("Model"), "Workspace.MergeStation is missing")
	local new = MergeStation.build(MergeStation.originOf(old))
	for _, tag in CollectionService:GetTags(old) do
		CollectionService:AddTag(new, tag)
	end
	for k, v in old:GetAttributes() do
		new:SetAttribute(k, v)
	end
	old:Destroy()
	new.Parent = workspace
	return new
end

return MergeStation
