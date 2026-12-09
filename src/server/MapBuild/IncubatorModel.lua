--!strict
--[[
	MapBuild.IncubatorModel — the Dinosaur Incubator in the Merge Station's steampunk style
	(same kit as MapBuild.DNAExtractorModel): cobblestone platform, wooden pillars, canvas
	roof with lanterns and a framed sign, and a big brass/copper glass chamber with a
	dinosaur egg (white with green spots) on a straw nest, warmed by heat lamps and two
	amber tubs, plus a brass control desk.

	IncubatorModel.build() returns a new Model "IncubatorMachine" (not parented).
	Local −Z is the front (the console side), the pivot is the ground point under the centre.

	Names the scripts use:
	  MachineBase           PrimaryPart (the platform); reach is measured from it
	  Console               holds IncubatorInsertPrompt (E)
	  Egg                   the egg, with EggSpot parts on its shell
	  IncubatorCore         neon ring under the nest (colour = state), with EggWarmth sparkles
	Attribute: MachineID = "INCUBATOR".
]]

local DNAExtractorModel = require(script.Parent:WaitForChild("DNAExtractorModel")) :: any
local Kit = DNAExtractorModel.Kit

local IncubatorModel = {}

local C = Kit.Colors
local BASE_H = Kit.BASE_H
local AMBER = Color3.fromRGB(255, 170, 60)
local EGG_WHITE = Color3.fromRGB(245, 245, 240)
local EGG_GREEN = Color3.fromRGB(52, 200, 20)
local STRAW = Color3.fromRGB(214, 176, 92)

IncubatorModel.CoreColors = {
	Idle = Color3.fromRGB(120, 95, 60),
	Processing = AMBER,
}

--- An ellipsoid part (SpecialMesh sphere) of `size` at `cf`.
local function ellipsoid(b: any, name: string, size: Vector3, cf: CFrame, color: Color3, opts: { [string]: any }?): Part
	local o: { [string]: any } = { CanCollide = false, CastShadow = false }
	for k, v in opts or {} do o[k] = v end
	local p = Kit.part(b, name, size, cf, color, Enum.Material.SmoothPlastic, o)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

--- The egg: white ellipsoid with green spots, centred at `centre`, radii (rx, ry, rx).
local function egg(b: any, centre: Vector3, rx: number, ry: number)
	local shell = ellipsoid(b, "Egg", Vector3.new(rx * 2, ry * 2, rx * 2), CFrame.new(centre), EGG_WHITE, { Reflectance = 0.05 })
	-- Spots: flat green ellipses on the shell surface (direction from the centre, size)
	local spots = {
		{ Vector3.new(0.35, 0.05, -1), 1.15 },
		{ Vector3.new(-0.9, -0.45, -0.4), 0.75 },
		{ Vector3.new(0.8, -0.6, 0.3), 0.8 },
		{ Vector3.new(-0.3, 0.75, -0.55), 0.55 },
		{ Vector3.new(-0.2, 0.1, 1), 1.0 },
		{ Vector3.new(0.95, 0.4, -0.1), 0.6 },
		{ Vector3.new(-0.95, 0.3, 0.5), 0.65 },
		{ Vector3.new(0.4, 0.8, 0.5), 0.5 },
	}
	for _, s in spots do
		local d = (s[1] :: Vector3).Unit
		-- point on the ellipsoid along d, and its outward normal
		local k = 1 / math.sqrt((d.X / rx) ^ 2 + (d.Y / ry) ^ 2 + (d.Z / rx) ^ 2)
		local surface = centre + d * k
		local normal = Vector3.new(d.X / rx ^ 2, d.Y / ry ^ 2, d.Z / rx ^ 2).Unit
		local size = s[2] :: number
		ellipsoid(b, "EggSpot", Vector3.new(size, size * 1.2, 0.16),
			CFrame.lookAt(surface - normal * 0.05, surface + normal), EGG_GREEN)
	end
	return shell
end

function IncubatorModel.build(): Model
	local model = Instance.new("Model")
	model.Name = "IncubatorMachine"
	local b = Kit.newBuilder(model)

	local platform = Kit.base(b, 9.5, 8.5)
	Kit.roof(b, 3.9, -2.9, 3.0, "DINO INCUBATOR", "DNA → Dinosaur")

	-- Chamber: copper base, wide glass dome, brass bands, copper lid with a chimney
	local x, z = 0, 1.3
	local y0 = BASE_H
	Kit.disc(b, "ChamberBase", 0.9, 4.6, Vector3.new(x, y0 + 0.45, z), C.COPPER, Enum.Material.Metal)
	Kit.disc(b, "ChamberRing", 0.25, 4.9, Vector3.new(x, y0 + 0.85, z), C.BRASS, Enum.Material.Metal, { CanCollide = false })
	for k = 0, 9 do
		local a = k / 10 * math.pi * 2
		Kit.part(b, "Rivet", Vector3.new(0.25, 0.25, 0.25), CFrame.new(x + math.cos(a) * 2.3, y0 + 0.45, z + math.sin(a) * 2.3), C.BRASS, Enum.Material.Metal, { Shape = Enum.PartType.Ball, CanCollide = false })
	end
	local core = Kit.disc(b, "IncubatorCore", 0.15, 3.2, Vector3.new(x, y0 + 0.98, z), IncubatorModel.CoreColors.Idle, Enum.Material.Neon, { CanCollide = false, CanQuery = false })
	local glassBottom, glassTop = y0 + 0.9, y0 + 5.2
	Kit.disc(b, "Chamber", glassTop - glassBottom, 3.8, Vector3.new(x, (glassBottom + glassTop) / 2, z),
		Color3.fromRGB(255, 225, 170), Enum.Material.SmoothPlastic, { Transparency = 0.72, Reflectance = 0.1, CastShadow = false })
	for _, y in { glassBottom + 1.6, glassBottom + 3.2 } do
		Kit.disc(b, "ChamberBand", 0.18, 4.0, Vector3.new(x, y, z), C.BRASS, Enum.Material.Metal, { CanCollide = false })
	end
	Kit.disc(b, "ChamberLid", 0.7, 4.4, Vector3.new(x, glassTop + 0.35, z), C.COPPER, Enum.Material.Metal)
	Kit.disc(b, "ChamberLidRing", 0.2, 4.7, Vector3.new(x, glassTop + 0.05, z), C.BRASS, Enum.Material.Metal, { CanCollide = false })
	Kit.disc(b, "ChamberDome", 0.45, 2.6, Vector3.new(x, glassTop + 0.9, z), C.BRASS, Enum.Material.Metal)
	Kit.disc(b, "Chimney", 1.0, 0.5, Vector3.new(x + 0.8, glassTop + 1.5, z + 0.4), C.COPPER, Enum.Material.Metal)
	Kit.disc(b, "ChimneyCap", 0.15, 0.75, Vector3.new(x + 0.8, glassTop + 2.05, z + 0.4), C.BRASS, Enum.Material.Metal, { CanCollide = false })

	-- Heat lamp hanging from the lid, glowing on the egg
	local lampY = glassTop - 0.45
	Kit.disc(b, "HeatLampShade", 0.35, 1.2, Vector3.new(x, lampY, z), C.BRASS, Enum.Material.Metal, { CanCollide = false, CanQuery = false })
	local bulb = Kit.part(b, "HeatLamp", Vector3.new(0.55, 0.55, 0.55), CFrame.new(x, lampY - 0.3, z), AMBER, Enum.Material.Neon, { Shape = Enum.PartType.Ball, CanCollide = false, CanQuery = false })
	local light = Instance.new("PointLight")
	light.Name = "HeatLight"
	light.Color = AMBER
	light.Range = 8
	light.Brightness = 0.6
	light.Parent = bulb

	-- Straw nest with the egg
	Kit.disc(b, "Nest", 0.45, 2.6, Vector3.new(x, glassBottom + 0.3, z), STRAW, Enum.Material.Fabric, { CanCollide = false, CanQuery = false })
	for k = 0, 11 do
		local a = k / 12 * math.pi * 2
		local at = Vector3.new(x + math.cos(a) * 1.15, glassBottom + 0.55, z + math.sin(a) * 1.15)
		Kit.part(b, "Straw", Vector3.new(0.12, 0.12, 0.9), CFrame.lookAt(at, at + Vector3.new(-math.sin(a), 0.25, math.cos(a))),
			if k % 2 == 0 then STRAW else Color3.fromRGB(176, 140, 70), Enum.Material.Fabric, { CanCollide = false, CanQuery = false })
	end
	local shell = egg(b, Vector3.new(x, glassBottom + 1.75, z), 1.05, 1.35)
	shell:SetAttribute("IsEgg", true)

	local warmth = Instance.new("ParticleEmitter")
	warmth.Name = "EggWarmth"
	warmth.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	warmth.Color = ColorSequence.new(Color3.fromRGB(255, 210, 130))
	warmth.LightEmission = 0.7
	warmth.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.05) })
	warmth.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	warmth.Lifetime = NumberRange.new(1.4, 2)
	warmth.Speed = NumberRange.new(1, 1.8)
	warmth.SpreadAngle = Vector2.new(30, 30)
	warmth.EmissionDirection = Enum.NormalId.Top
	warmth.Rate = 10
	warmth.Enabled = false
	warmth.Parent = core

	-- Amber tubs piped into the chamber, and the console
	Kit.tub(b, -3.0, -1.2, x, z, AMBER)
	Kit.tub(b, 3.0, -1.2, x, z, AMBER)
	Kit.console(b, -2.3, 3.4, function(body: BasePart)
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "IncubatorInsertPrompt"
		prompt.ActionText = "Insert DNA"
		prompt.ObjectText = "Dinosaur Incubator"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = body
	end, AMBER)

	model.PrimaryPart = platform
	model.WorldPivot = CFrame.new()
	model:SetAttribute("MachineID", "INCUBATOR")
	return model
end

return IncubatorModel
