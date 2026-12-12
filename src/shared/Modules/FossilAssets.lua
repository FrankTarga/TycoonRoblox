--!strict
--[[
	FossilAssets
	Stylised low-poly models for the cleaning system, built from parts in code so they
	live in the repository:

	  Assets.Items.<FossilID>         clean fossil (polished ivory bone). BackpackService
	                                  holds it once the fossil is clean.
	  Assets.DirtyFossils.<FossilID>  the same bone under 8 crusts DirtChunk_1 … DirtChunk_8
	                                  (removed one by one on the cleaning bench).
	  Assets.Equipment.<BrushID>      archaeology brush: tier-coloured handle, metal ferrule,
	  Assets.Items.<BrushID>          dense bristles, Attachment "BristleTip" at the tip.

	FossilAssets.publish() (server, at start) puts any missing one into
	ReplicatedStorage.Assets; a model already there (made by hand in Studio) is kept.
	The get* functions return a copy from Assets, or build one if it is missing.

	All models are Anchored, non-colliding, with a centred PrimaryPart ("Core"; for
	brushes "Tip", at the bristle tip).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)

local FossilAssets = {}

local IVORY = Color3.fromRGB(238, 226, 198)
local IVORY_DARK = Color3.fromRGB(204, 186, 150)
local ROOT = Color3.fromRGB(168, 136, 96)
local GROOVE = Color3.fromRGB(176, 156, 118)

-------------------------------------------------------------------------
-- PART HELPERS
-------------------------------------------------------------------------

local function newPart(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

--- A cylinder standing along the Y axis of `cf`.
local function upCylinder(model: Model, name: string, length: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material?): Part
	return newPart(model, name, Vector3.new(length, diameter, diameter), cf * CFrame.Angles(0, 0, math.rad(90)), color, material, Enum.PartType.Cylinder)
end

--- A bending, tapering chain of segments growing along +Y from `cf` (round
--- segments with balls at the joints, or flat blocks). Returns the CFrame at its end.
local function chain(model: Model, name: string, cf: CFrame, segments: number, segLength: number,
	r0: number, r1: number, bend: number, color: Color3, flat: number?): CFrame
	local current = cf
	for i = 1, segments do
		local t = (i - 1) / math.max(1, segments - 1)
		local d = (r0 + (r1 - r0) * t) * 2
		current = current * CFrame.Angles(0, 0, bend)
		local mid = current * CFrame.new(0, segLength / 2, 0)
		if flat then
			newPart(model, name, Vector3.new(d, segLength * 1.08, flat), mid, color)
		else
			upCylinder(model, name, segLength * 1.1, d, mid, color)
			newPart(model, name .. "Joint", Vector3.new(d, d, d), current, color, nil, Enum.PartType.Ball)
		end
		current = current * CFrame.new(0, segLength, 0)
	end
	return current
end

local function finish(model: Model): Model
	local cf, size = model:GetBoundingBox()
	local core = newPart(model, "Core", Vector3.new(0.2, 0.2, 0.2), CFrame.new(cf.Position), IVORY)
	core.Transparency = 1
	model.PrimaryPart = core
	model:SetAttribute("Length", math.max(size.X, size.Y, size.Z))
	return model
end

-------------------------------------------------------------------------
-- CLEAN FOSSILS (bone grows along +Y)
-------------------------------------------------------------------------

local BUILDERS: { [string]: (model: Model) -> () } = {}

-- Curved conical tooth with a darker root and a serrated back edge.
BUILDERS.TREX_TOOTH = function(model)
	local base = CFrame.new(0, -1.1, 0)
	upCylinder(model, "Root", 0.55, 0.62, base * CFrame.new(0, 0.1, 0), ROOT)
	upCylinder(model, "RootTip", 0.3, 0.44, base * CFrame.new(0, -0.25, 0), ROOT)
	newPart(model, "Collar", Vector3.new(0.72, 0.72, 0.72), base * CFrame.new(0, 0.38, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	local tip = chain(model, "Crown", base * CFrame.new(0, 0.38, 0), 6, 0.34, 0.34, 0.07, math.rad(-7), IVORY)
	newPart(model, "Tip", Vector3.new(0.14, 0.14, 0.14), tip, IVORY, nil, Enum.PartType.Ball)
	-- serrations along the back edge
	local edge = base * CFrame.new(0, 0.38, 0)
	for i = 1, 6 do
		edge = edge * CFrame.Angles(0, 0, math.rad(-7)) * CFrame.new(0, 0.34, 0)
		local r = 0.34 + (0.07 - 0.34) * ((i - 1) / 5)
		newPart(model, "Serration", Vector3.new(0.06, 0.22, 0.1), edge * CFrame.new(-r * 0.92, -0.17, 0), GROOVE)
	end
end

-- Sickle-shaped claw on a knuckle.
BUILDERS.RAPTOR_CLAW = function(model)
	local base = CFrame.new(0.3, -1.0, 0)
	newPart(model, "Knuckle", Vector3.new(0.78, 0.78, 0.78), base, IVORY_DARK, nil, Enum.PartType.Ball)
	upCylinder(model, "Phalanx", 0.6, 0.5, base * CFrame.new(0, -0.35, 0), ROOT)
	local tip = chain(model, "Blade", base * CFrame.new(0, 0.2, 0), 7, 0.3, 0.3, 0.05, math.rad(17), IVORY, 0.3)
	newPart(model, "Tip", Vector3.new(0.1, 0.12, 0.12), tip, IVORY, nil, Enum.PartType.Ball)
	-- keratin groove along the side
	local groove = base * CFrame.new(0, 0.2, 0)
	for _ = 1, 6 do
		groove = groove * CFrame.Angles(0, 0, math.rad(17)) * CFrame.new(0, 0.3, 0)
		newPart(model, "Groove", Vector3.new(0.05, 0.28, 0.32), groove * CFrame.new(0, -0.15, 0), GROOVE)
	end
end

-- Big brow horn: wide rough base, long tapering curved cone with growth rings.
BUILDERS.TRICERATOPS_HORN = function(model)
	local base = CFrame.new(0, -1.25, 0)
	upCylinder(model, "Base", 0.35, 1.35, base, ROOT)
	for i = 1, 7 do
		local a = math.rad(i * 51)
		newPart(model, "BaseRock", Vector3.new(0.34, 0.34, 0.34), base * CFrame.new(math.cos(a) * 0.62, 0.05, math.sin(a) * 0.62), IVORY_DARK, nil, Enum.PartType.Ball)
	end
	local tip = chain(model, "Horn", base * CFrame.new(0, 0.15, 0), 7, 0.36, 0.58, 0.08, math.rad(-5), IVORY)
	newPart(model, "Tip", Vector3.new(0.16, 0.16, 0.16), tip, IVORY, nil, Enum.PartType.Ball)
	-- growth rings
	local ring = base * CFrame.new(0, 0.15, 0)
	for i = 1, 5 do
		ring = ring * CFrame.Angles(0, 0, math.rad(-5)) * CFrame.new(0, 0.36, 0)
		local d = (0.58 + (0.08 - 0.58) * (i / 6)) * 2 + 0.04
		upCylinder(model, "Ring", 0.05, d, ring, GROOVE)
	end
end

-- Neural spine: vertebra at the bottom, tall flat blade above with ridges.
BUILDERS.SPINOSAURUS_SPINE = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Centrum", Vector3.new(0.8, 0.62, 0.62), base * CFrame.Angles(0, math.rad(90), 0), ROOT, nil, Enum.PartType.Cylinder)
	newPart(model, "ProcessL", Vector3.new(0.55, 0.16, 0.2), base * CFrame.new(-0.5, 0.15, 0) * CFrame.Angles(0, 0, math.rad(20)), IVORY_DARK)
	newPart(model, "ProcessR", Vector3.new(0.55, 0.16, 0.2), base * CFrame.new(0.5, 0.15, 0) * CFrame.Angles(0, 0, math.rad(-20)), IVORY_DARK)
	local tip = chain(model, "Blade", base * CFrame.new(0, 0.3, 0), 7, 0.38, 0.3, 0.1, math.rad(-3), IVORY, 0.16)
	newPart(model, "Tip", Vector3.new(0.22, 0.12, 0.16), tip, IVORY)
	-- ridges along the blade
	local ridge = base * CFrame.new(0, 0.3, 0)
	for i = 1, 6 do
		ridge = ridge * CFrame.Angles(0, 0, math.rad(-3)) * CFrame.new(0, 0.38, 0)
		local w = (0.3 + (0.1 - 0.3) * (i / 7)) * 2
		newPart(model, "Ridge", Vector3.new(w * 0.15, 0.36, 0.2), ridge * CFrame.new(0, -0.19, 0), GROOVE)
	end
end

-- Stegosaurus plate: a tall pentagonal plate (stacked tapering slabs) on a root,
-- with grooves where the blood vessels ran.
BUILDERS.STEGOSAURUS_PLATE = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Root", Vector3.new(1.1, 0.3, 0.34), base, ROOT)
	local widths = { 1.25, 1.45, 1.4, 1.2, 0.9, 0.55, 0.25 }
	for i, w in widths do
		newPart(model, "Plate", Vector3.new(w, 0.4, 0.16), base * CFrame.new(0, 0.1 + (i - 0.5) * 0.38, 0), if i % 2 == 0 then IVORY else IVORY_DARK:Lerp(IVORY, 0.6))
	end
	newPart(model, "Tip", Vector3.new(0.14, 0.14, 0.14), base * CFrame.new(0, 2.82, 0), IVORY, nil, Enum.PartType.Ball)
	-- vessel grooves fanning up from the root, on both faces
	for i = -2, 2 do
		for _, z in { -0.09, 0.09 } do
			newPart(model, "Groove", Vector3.new(0.05, 1.5 - math.abs(i) * 0.25, 0.03),
				base * CFrame.new(i * 0.2, 0.95, z) * CFrame.Angles(0, 0, math.rad(-i * 10)), GROOVE)
		end
	end
end

-- Parasaurolophus crest: a long hollow tube sweeping back from a skull piece.
BUILDERS.PARASAUROLOPHUS_CREST = function(model)
	local base = CFrame.new(0.5, -1.2, 0)
	newPart(model, "Skull", Vector3.new(0.8, 0.55, 0.6), base, ROOT)
	newPart(model, "Orbit", Vector3.new(0.24, 0.24, 0.64), base * CFrame.new(-0.12, 0.05, 0), GROOVE)
	local tip = chain(model, "Crest", base * CFrame.new(0, 0.28, 0), 8, 0.36, 0.2, 0.15, math.rad(10), IVORY)
	newPart(model, "Tip", Vector3.new(0.32, 0.32, 0.32), tip, IVORY_DARK, nil, Enum.PartType.Ball)
	-- the hollow tube's opening at the end
	newPart(model, "Opening", Vector3.new(0.18, 0.18, 0.18), tip * CFrame.new(0, 0.1, 0), ROOT, nil, Enum.PartType.Ball)
end

-- Dilophosaurus double crest: a snout bone with two thin parallel arched crests.
BUILDERS.DILOPHOSAURUS_CREST = function(model)
	local base = CFrame.new(0, -0.9, 0)
	newPart(model, "Snout", Vector3.new(2.2, 0.5, 0.6), base, ROOT)
	newPart(model, "Nostril", Vector3.new(0.3, 0.22, 0.64), base * CFrame.new(0.8, 0.02, 0), GROOVE)
	for _, z in { -0.18, 0.18 } do
		-- each crest: an arch of flat segments rising from the snout
		for i = 1, 7 do
			local t = (i - 1) / 6
			local x = -0.9 + t * 1.6
			local h = math.sin(t * math.pi) * 1.3 + 0.25
			newPart(model, "Crest", Vector3.new(0.3, h, 0.08), base * CFrame.new(x, 0.25 + h / 2, z), if i % 2 == 0 then IVORY else IVORY_DARK)
		end
	end
end

-- Pachycephalosaurus dome: a thick round skull cap ringed with knobs.
BUILDERS.PACHYCEPHALOSAURUS_DOME = function(model)
	local base = CFrame.new(0, -0.8, 0)
	newPart(model, "Jaw", Vector3.new(1.3, 0.45, 1.0), base, ROOT)
	newPart(model, "Dome", Vector3.new(1.7, 1.5, 1.5), base * CFrame.new(0, 0.75, 0), IVORY, nil, Enum.PartType.Ball)
	newPart(model, "DomeCap", Vector3.new(1.1, 0.8, 1.0), base * CFrame.new(0, 1.35, 0), IVORY_DARK:Lerp(IVORY, 0.5), nil, Enum.PartType.Ball)
	for i = 1, 9 do
		local a = math.rad(i * 40)
		newPart(model, "Knob", Vector3.new(0.24, 0.24, 0.24), base * CFrame.new(math.cos(a) * 0.82, 0.45, math.sin(a) * 0.72), GROOVE, nil, Enum.PartType.Ball)
	end
	for i = 1, 4 do
		newPart(model, "Spike", Vector3.new(0.12, 0.32, 0.12), base * CFrame.new(-0.75, 0.1, (i - 2.5) * 0.24) * CFrame.Angles(0, 0, math.rad(40)), IVORY_DARK)
	end
end

-- Protoceratops frill: a fan of thin bone rays rising from a neck piece, with a
-- scalloped rim of knobs.
BUILDERS.PROTOCERATOPS_FRILL = function(model)
	local base = CFrame.new(0, -1.2, 0)
	newPart(model, "Neck", Vector3.new(0.9, 0.45, 0.5), base, ROOT)
	for i = -3, 3 do
		local a = math.rad(i * 17)
		local len = 2.2 - math.abs(i) * 0.12
		local ray = base * CFrame.Angles(0, 0, a) * CFrame.new(0, 0.2 + len / 2, 0)
		newPart(model, "Ray", Vector3.new(0.42, len, 0.12), ray, if i % 2 == 0 then IVORY else IVORY_DARK:Lerp(IVORY, 0.5))
		newPart(model, "Rim", Vector3.new(0.3, 0.3, 0.2), ray * CFrame.new(0, len / 2, 0), GROOVE, nil, Enum.PartType.Ball)
	end
	-- the two holes (fenestrae) of the frill
	for _, x in { -0.45, 0.45 } do
		newPart(model, "Hole", Vector3.new(0.4, 0.55, 0.16), base * CFrame.new(x, 1.3, 0), ROOT, nil, Enum.PartType.Ball)
	end
end

-- Oviraptor beak: a short, deep hooked beak under a rounded crest.
BUILDERS.OVIRAPTOR_BEAK = function(model)
	local base = CFrame.new(0, -0.9, 0)
	newPart(model, "Skull", Vector3.new(1.1, 0.8, 0.8), base, ROOT)
	newPart(model, "Orbit", Vector3.new(0.3, 0.3, 0.84), base * CFrame.new(-0.2, 0.1, 0), GROOVE)
	-- the beak: a hook of tapering blocks curving down at the front
	local beak = base * CFrame.new(0.55, -0.05, 0)
	for i = 1, 4 do
		beak = beak * CFrame.Angles(0, 0, math.rad(-18)) * CFrame.new(0.28, 0, 0)
		local h = 0.62 - i * 0.12
		newPart(model, "Beak", Vector3.new(0.34, h, 0.6 - i * 0.08), beak, IVORY)
	end
	-- rounded crest on top
	newPart(model, "Crest", Vector3.new(0.9, 1.3, 0.22), base * CFrame.new(0.1, 0.95, 0), IVORY, nil, Enum.PartType.Cylinder)
	newPart(model, "CrestRim", Vector3.new(1, 0.16, 0.26), base * CFrame.new(0.1, 1.55, 0), IVORY_DARK)
	newPart(model, "Jaw", Vector3.new(0.9, 0.25, 0.6), base * CFrame.new(0.2, -0.5, 0), IVORY_DARK)
end

-- Carnotaurus horn: a thick, stubby horn on a slab of brow bone.
BUILDERS.CARNOTAURUS_HORN = function(model)
	local base = CFrame.new(0, -1.1, 0)
	newPart(model, "Brow", Vector3.new(1.6, 0.5, 1), base, ROOT)
	for i = 1, 5 do
		local a = math.rad(i * 72)
		newPart(model, "BrowKnob", Vector3.new(0.28, 0.28, 0.28), base * CFrame.new(math.cos(a) * 0.6, 0.18, math.sin(a) * 0.35), IVORY_DARK, nil, Enum.PartType.Ball)
	end
	local tip = chain(model, "Horn", base * CFrame.new(0, 0.25, 0), 5, 0.36, 0.52, 0.18, math.rad(12), IVORY)
	newPart(model, "Tip", Vector3.new(0.3, 0.3, 0.3), tip, IVORY, nil, Enum.PartType.Ball)
	local ring = base * CFrame.new(0, 0.25, 0)
	for i = 1, 3 do
		ring = ring * CFrame.Angles(0, 0, math.rad(12)) * CFrame.new(0, 0.36, 0)
		upCylinder(model, "Ring", 0.05, (0.52 + (0.18 - 0.52) * (i / 5)) * 2 + 0.04, ring, GROOVE)
	end
end

-- Pachyrhinosaurus nose boss: a thick, flat, rugged pad of bone on a snout, with two
-- small curved horns from the frill edge.
BUILDERS.PACHYRHINOSAURUS_BOSS = function(model)
	local base = CFrame.new(0, -0.9, 0)
	newPart(model, "Snout", Vector3.new(1.8, 0.6, 0.9), base, ROOT)
	newPart(model, "Boss", Vector3.new(1.4, 0.55, 1.1), base * CFrame.new(0.1, 0.55, 0), IVORY)
	newPart(model, "BossTop", Vector3.new(1.1, 0.3, 0.9), base * CFrame.new(0.1, 0.9, 0), IVORY_DARK:Lerp(IVORY, 0.5))
	-- rugged texture on top of the boss
	for i = 1, 8 do
		local a = math.rad(i * 45)
		newPart(model, "Rugosity", Vector3.new(0.22, 0.18, 0.22), base * CFrame.new(0.1 + math.cos(a) * 0.45, 1.05, math.sin(a) * 0.35), GROOVE, nil, Enum.PartType.Ball)
	end
	-- two little horns curving up from the back edge
	for _, z in { -0.35, 0.35 } do
		local tip = chain(model, "Horn", base * CFrame.new(-0.8, 0.3, z), 3, 0.3, 0.13, 0.05, math.rad(20), IVORY)
		newPart(model, "HornTip", Vector3.new(0.1, 0.1, 0.1), tip, IVORY, nil, Enum.PartType.Ball)
	end
end

-- Troodon skull: a slender, low skull with very large round eye sockets.
BUILDERS.TROODON_SKULL = function(model)
	local base = CFrame.new(0, -0.6, 0)
	newPart(model, "Cranium", Vector3.new(1.0, 0.85, 0.8), base * CFrame.new(-0.4, 0.1, 0), IVORY, nil, Enum.PartType.Ball)
	-- long, narrowing snout
	for i = 1, 4 do
		local h = 0.55 - i * 0.08
		newPart(model, "Snout", Vector3.new(0.4, h, 0.5 - i * 0.07), base * CFrame.new(-0.05 + i * 0.36, -0.05 - i * 0.03, 0), if i % 2 == 0 then IVORY else IVORY_DARK)
	end
	-- the big eye sockets on both sides
	for _, z in { -0.36, 0.36 } do
		newPart(model, "EyeSocket", Vector3.new(0.5, 0.5, 0.14), base * CFrame.new(-0.2, 0.18, z), ROOT, nil, Enum.PartType.Ball)
		newPart(model, "EyeRim", Vector3.new(0.6, 0.6, 0.08), base * CFrame.new(-0.2, 0.18, z * 0.92), IVORY_DARK, nil, Enum.PartType.Ball)
	end
	-- little teeth along the jaw
	for i = 1, 5 do
		newPart(model, "Tooth", Vector3.new(0.07, 0.16, 0.07), base * CFrame.new(0.05 + i * 0.28, -0.36 - i * 0.02, 0.15), IVORY)
		newPart(model, "Tooth", Vector3.new(0.07, 0.16, 0.07), base * CFrame.new(0.05 + i * 0.28, -0.36 - i * 0.02, -0.15), IVORY)
	end
end

-- Nanuqsaurus fang: two long serrated fangs still set in a chunk of jawbone.
BUILDERS.NANUQSAURUS_FANG = function(model)
	local base = CFrame.new(0, -1.25, 0)
	newPart(model, "Jaw", Vector3.new(1.7, 0.5, 0.7), base, ROOT)
	for i = 1, 4 do
		newPart(model, "Socket", Vector3.new(0.22, 0.12, 0.3), base * CFrame.new(-0.6 + i * 0.3, 0.26, 0), GROOVE)
	end
	for idx, x in { -0.3, 0.35 } do
		local tip = chain(model, "Fang", base * CFrame.new(x, 0.25, 0), 6, 0.36, 0.3, 0.06, math.rad(-6 - idx * 2), IVORY)
		newPart(model, "Tip", Vector3.new(0.12, 0.12, 0.12), tip, IVORY, nil, Enum.PartType.Ball)
		-- serrations on the back edge
		local edge = base * CFrame.new(x, 0.25, 0)
		for k = 1, 5 do
			edge = edge * CFrame.Angles(0, 0, math.rad(-6 - idx * 2)) * CFrame.new(0, 0.36, 0)
			local r = 0.3 + (0.06 - 0.3) * ((k - 1) / 5)
			newPart(model, "Serration", Vector3.new(0.06, 0.2, 0.1), edge * CFrame.new(-r * 0.92, -0.18, 0), GROOVE)
		end
	end
end

-- Tail club: short handle of fused vertebrae ending in a big two-lobed knob.
BUILDERS.ANKYLOSAURUS_CLUB = function(model)
	local base = CFrame.new(0, -1.3, 0)
	for i = 0, 3 do
		upCylinder(model, "Vertebra", 0.28, 0.42 - i * 0.03, base * CFrame.new(0, i * 0.32, 0), if i % 2 == 0 then IVORY_DARK else IVORY)
	end
	local knob = base * CFrame.new(0, 1.55, 0)
	newPart(model, "KnobL", Vector3.new(1, 0.95, 0.9), knob * CFrame.new(-0.32, 0, 0), IVORY, nil, Enum.PartType.Ball)
	newPart(model, "KnobR", Vector3.new(1, 0.95, 0.9), knob * CFrame.new(0.32, 0, 0), IVORY, nil, Enum.PartType.Ball)
	newPart(model, "KnobTop", Vector3.new(0.7, 0.6, 0.7), knob * CFrame.new(0, 0.42, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	for i = 1, 5 do
		local a = math.rad(i * 72)
		newPart(model, "Osteoderm", Vector3.new(0.18, 0.18, 0.18), knob * CFrame.new(math.cos(a) * 0.62, -0.1, math.sin(a) * 0.4), GROOVE, nil, Enum.PartType.Ball)
	end
end

-- Pteranodon crest: a long thin blade sweeping back from a skull piece.
BUILDERS.PTERANODON_CREST = function(model)
	local base = CFrame.new(0, -1.2, 0)
	newPart(model, "Skull", Vector3.new(0.7, 0.5, 0.55), base, ROOT)
	newPart(model, "Socket", Vector3.new(0.22, 0.22, 0.6), base * CFrame.new(0.15, 0.02, 0), GROOVE)
	local tip = chain(model, "Crest", base * CFrame.new(0, 0.25, 0), 8, 0.33, 0.28, 0.05, math.rad(-9), IVORY, 0.1)
	newPart(model, "Tip", Vector3.new(0.1, 0.1, 0.1), tip, IVORY, nil, Enum.PartType.Ball)
end

-- Neck vertebra: wide spool body with side processes and a forked spine on top.
BUILDERS.BRACHIOSAURUS_VERTEBRA = function(model)
	local base = CFrame.new(0, -0.6, 0)
	newPart(model, "Centrum", Vector3.new(1.6, 0.8, 0.8), base, IVORY, nil, Enum.PartType.Cylinder)
	newPart(model, "CapA", Vector3.new(0.2, 1, 1), base * CFrame.new(-0.85, 0, 0), IVORY_DARK, nil, Enum.PartType.Cylinder)
	newPart(model, "CapB", Vector3.new(0.2, 1, 1), base * CFrame.new(0.85, 0, 0), IVORY_DARK, nil, Enum.PartType.Cylinder)
	newPart(model, "ProcessL", Vector3.new(0.18, 0.7, 0.18), base * CFrame.new(0, 0, -0.6) * CFrame.Angles(math.rad(-50), 0, 0), ROOT)
	newPart(model, "ProcessR", Vector3.new(0.18, 0.7, 0.18), base * CFrame.new(0, 0, 0.6) * CFrame.Angles(math.rad(50), 0, 0), ROOT)
	upCylinder(model, "Arch", 0.5, 0.45, base * CFrame.new(0, 0.6, 0), IVORY)
	local fork = base * CFrame.new(0, 0.85, 0)
	chain(model, "SpineA", fork * CFrame.new(0, 0, -0.12), 3, 0.3, 0.12, 0.06, math.rad(12), IVORY)
	chain(model, "SpineB", fork * CFrame.new(0, 0, 0.12), 3, 0.3, 0.12, 0.06, math.rad(-12), IVORY)
end

-- Mosasaurus jaw: long curved jawbone with a row of conical teeth.
BUILDERS.MOSASAURUS_JAW = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Hinge", Vector3.new(0.6, 0.6, 0.5), base, ROOT, nil, Enum.PartType.Ball)
	local jaw = base
	for i = 1, 7 do
		jaw = jaw * CFrame.Angles(0, 0, math.rad(-4)) * CFrame.new(0, 0.34, 0)
		local w = 0.42 - i * 0.03
		newPart(model, "Jaw", Vector3.new(w, 0.36, 0.3), jaw * CFrame.new(0, -0.17, 0), IVORY)
		if i > 1 then
			newPart(model, "Tooth", Vector3.new(0.1, 0.26, 0.1), jaw * CFrame.new(w / 2 + 0.08, -0.17, 0) * CFrame.Angles(0, 0, math.rad(-80)), IVORY_DARK)
		end
	end
	newPart(model, "Tip", Vector3.new(0.2, 0.2, 0.22), jaw, IVORY, nil, Enum.PartType.Ball)
end

-- Kentrosaurus spike: a long, slightly curved shoulder spike on a scorched bony base.
BUILDERS.KENTROSAURUS_SPIKE = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Base", Vector3.new(1.0, 0.45, 0.8), base, Color3.fromRGB(70, 58, 50))
	newPart(model, "Collar", Vector3.new(0.8, 0.3, 0.65), base * CFrame.new(0, 0.3, 0), ROOT)
	local tip = chain(model, "Spike", base * CFrame.new(0, 0.4, 0), 6, 0.38, 0.28, 0.04, math.rad(-5), IVORY)
	newPart(model, "Tip", Vector3.new(0.09, 0.09, 0.09), tip, IVORY, nil, Enum.PartType.Ball)
	-- growth ridges along the spike
	local ring = base * CFrame.new(0, 0.4, 0)
	for k = 1, 4 do
		ring = ring * CFrame.Angles(0, 0, math.rad(-5)) * CFrame.new(0, 0.38, 0)
		newPart(model, "Ridge", Vector3.new(0.5 - k * 0.07, 0.06, 0.5 - k * 0.07), ring, GROOVE, nil, Enum.PartType.Cylinder)
	end
end

-- Allosaurus skull: a long, deep skull with big window openings and two little brow horns.
BUILDERS.ALLOSAURUS_SKULL = function(model)
	local base = CFrame.new(0, -0.6, 0)
	newPart(model, "Cranium", Vector3.new(1.0, 0.95, 0.85), base * CFrame.new(-0.6, 0.1, 0), IVORY)
	for i = 1, 4 do
		local h = 0.85 - i * 0.1
		newPart(model, "Snout", Vector3.new(0.42, h, 0.7 - i * 0.07), base * CFrame.new(-0.15 + i * 0.4, 0.05 - i * 0.03, 0), if i % 2 == 0 then IVORY else IVORY_DARK)
	end
	-- skull windows (dark openings) on both sides
	for _, z in { -0.36, 0.36 } do
		newPart(model, "Window", Vector3.new(0.38, 0.32, 0.08), base * CFrame.new(-0.55, 0.15, z * 1.15), ROOT, nil, Enum.PartType.Ball)
		newPart(model, "Window", Vector3.new(0.5, 0.26, 0.08), base * CFrame.new(0.25, 0.08, z * 0.95), ROOT, nil, Enum.PartType.Ball)
		-- brow horn
		newPart(model, "BrowHorn", Vector3.new(0.18, 0.32, 0.16), base * CFrame.new(-0.35, 0.68, z * 0.6) * CFrame.Angles(0, 0, math.rad(-20)), IVORY_DARK)
	end
	-- lower jaw and teeth
	newPart(model, "Jaw", Vector3.new(1.9, 0.22, 0.55), base * CFrame.new(0.1, -0.5, 0), IVORY_DARK)
	for i = 1, 6 do
		for _, z in { -0.22, 0.22 } do
			newPart(model, "Tooth", Vector3.new(0.08, 0.2, 0.08), base * CFrame.new(-0.4 + i * 0.27, -0.32, z), IVORY)
		end
	end
end

-- Therizinosaurus claw: three huge scythe claws on a short hand bone.
BUILDERS.THERIZINOSAURUS_CLAW = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Hand", Vector3.new(1.1, 0.45, 0.7), base, ROOT)
	for idx, x in { -0.35, 0, 0.35 } do
		local length = if idx == 2 then 0.42 else 0.34
		newPart(model, "Knuckle", Vector3.new(0.3, 0.3, 0.3), base * CFrame.new(x, 0.25, 0), IVORY_DARK, nil, Enum.PartType.Ball)
		local tip = chain(model, "Claw", base * CFrame.new(x, 0.3, 0), 7, length, 0.15, 0.03, math.rad(-9), IVORY, 0.16)
		newPart(model, "Tip", Vector3.new(0.07, 0.07, 0.07), tip, IVORY, nil, Enum.PartType.Ball)
	end
end

-- Giganotosaurus femur: a massive thigh bone with a ball head and a knee at the bottom.
BUILDERS.GIGANOTOSAURUS_FEMUR = function(model)
	upCylinder(model, "Shaft", 2.4, 0.55, CFrame.new(0, 0, 0), IVORY)
	upCylinder(model, "ShaftRidge", 2.0, 0.62, CFrame.new(0.05, 0, 0), IVORY_DARK)
	newPart(model, "Head", Vector3.new(0.75, 0.75, 0.75), CFrame.new(-0.35, 1.35, 0), IVORY, nil, Enum.PartType.Ball)
	newPart(model, "Neck", Vector3.new(0.55, 0.4, 0.5), CFrame.new(-0.15, 1.2, 0) * CFrame.Angles(0, 0, math.rad(35)), IVORY_DARK)
	newPart(model, "Trochanter", Vector3.new(0.4, 0.5, 0.45), CFrame.new(0.3, 1.15, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	for _, z in { -0.22, 0.22 } do
		newPart(model, "Condyle", Vector3.new(0.55, 0.5, 0.42), CFrame.new(0, -1.3, z), IVORY, nil, Enum.PartType.Ball)
	end
	newPart(model, "Groove", Vector3.new(0.5, 0.12, 0.12), CFrame.new(0, -1.25, 0), GROOVE)
end

-- Iguanodon thumb spike: a sharp cone on a short thumb bone.
BUILDERS.IGUANODON_THUMB = function(model)
	local base = CFrame.new(0, -1.1, 0)
	newPart(model, "Bone", Vector3.new(0.7, 0.5, 0.55), base, ROOT)
	newPart(model, "Knuckle", Vector3.new(0.55, 0.45, 0.5), base * CFrame.new(0, 0.4, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	local tip = chain(model, "Spike", base * CFrame.new(0, 0.5, 0), 5, 0.36, 0.26, 0.04, math.rad(-4), IVORY)
	newPart(model, "Tip", Vector3.new(0.09, 0.09, 0.09), tip, IVORY, nil, Enum.PartType.Ball)
end

-- Maiasaura egg: a round speckled egg half sunk in a nest of rock.
BUILDERS.MAIASAURA_EGG = function(model)
	newPart(model, "Nest", Vector3.new(1.9, 0.45, 1.6), CFrame.new(0, -0.85, 0), ROOT)
	newPart(model, "Egg", Vector3.new(1.15, 1.45, 1.15), CFrame.new(0, 0, 0), IVORY, nil, Enum.PartType.Ball)
	for i = 1, 9 do
		local a = math.rad(i * 40)
		local y = -0.35 + (i % 3) * 0.3
		newPart(model, "Speckle", Vector3.new(0.14, 0.14, 0.14), CFrame.new(math.cos(a) * 0.55, y, math.sin(a) * 0.55), GROOVE, nil, Enum.PartType.Ball)
	end
	newPart(model, "Crack", Vector3.new(0.05, 0.5, 0.06), CFrame.new(0.2, 0.35, -0.56) * CFrame.Angles(0, 0, math.rad(25)), ROOT)
end

-- Gallimimus foot: three long, slim toes spreading from a light ankle bone.
BUILDERS.GALLIMIMUS_FOOT = function(model)
	local base = CFrame.new(0, -1.2, 0)
	upCylinder(model, "Ankle", 1.4, 0.3, base * CFrame.new(0, 0.9, 0), IVORY)
	newPart(model, "Heel", Vector3.new(0.45, 0.4, 0.45), base * CFrame.new(0, 0.2, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	for _, angle in { -32, 0, 32 } do
		local toe = base * CFrame.new(0, 0.15, 0) * CFrame.Angles(math.rad(angle), 0, math.rad(-80))
		local tip = chain(model, "Toe", toe, 3, 0.3, 0.09, 0.05, math.rad(4), IVORY)
		newPart(model, "Claw", Vector3.new(0.08, 0.16, 0.08), tip, IVORY_DARK)
	end
end

-- Ouranosaurus sail: a row of tall flat spines on a strip of back vertebrae.
BUILDERS.OURANOSAURUS_SAIL = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Backbone", Vector3.new(2.4, 0.3, 0.45), base, ROOT)
	for i = 1, 7 do
		local x = -1.05 + (i - 1) * 0.35
		local height = 1.2 + math.sin((i - 1) / 6 * math.pi) * 1.3
		newPart(model, "Vertebra", Vector3.new(0.3, 0.28, 0.4), base * CFrame.new(x, 0.25, 0), IVORY_DARK, nil, Enum.PartType.Ball)
		newPart(model, "Spine", Vector3.new(0.18, height, 0.12), base * CFrame.new(x, 0.3 + height / 2, 0), IVORY)
	end
end

-- Edmontosaurus tooth battery: a jaw block packed with rows of small grinding teeth.
BUILDERS.EDMONTOSAURUS_TEETH = function(model)
	local base = CFrame.new(0, -0.7, 0)
	newPart(model, "Jaw", Vector3.new(2.0, 0.7, 0.6), base, ROOT)
	newPart(model, "Beak", Vector3.new(0.5, 0.5, 0.55), base * CFrame.new(-1.15, -0.05, 0), IVORY_DARK)
	for row = 0, 2 do
		for i = 0, 7 do
			newPart(model, "Tooth", Vector3.new(0.18, 0.28, 0.14), base * CFrame.new(-0.7 + i * 0.22, 0.48 + row * 0.02, -0.18 + row * 0.18), if (i + row) % 2 == 0 then IVORY else IVORY_DARK)
		end
	end
end

-- Cryolophosaurus crest: a wavy, fan-shaped crest on a piece of skull roof.
BUILDERS.CRYOLOPHOSAURUS_CREST = function(model)
	local base = CFrame.new(0, -0.9, 0)
	newPart(model, "SkullRoof", Vector3.new(1.9, 0.4, 0.8), base, ROOT)
	for i = 1, 6 do
		local x = -0.75 + (i - 1) * 0.3
		local h = 0.6 + math.sin((i - 1) / 5 * math.pi) * 0.7
		newPart(model, "Crest", Vector3.new(0.26, h, 0.1), base * CFrame.new(x, 0.2 + h / 2, 0) * CFrame.Angles(0, 0, math.rad((i - 3.5) * -6)), IVORY)
		newPart(model, "Ridge", Vector3.new(0.06, h * 0.8, 0.12), base * CFrame.new(x + 0.13, 0.2 + h / 2, 0), GROOVE)
	end
end

-------------------------------------------------------------------------
-- WORLD 2 (seas and skies)
-------------------------------------------------------------------------

-- A jaw bar along +X with a row of conical teeth underneath; shared by the long-snouted species.
local function toothedBar(model: Model, y: number, length: number, thick: number, teeth: number, toothLen: number, big: boolean?)
	newPart(model, "Jaw", Vector3.new(length, thick, thick * 0.8), CFrame.new(0, y, 0), IVORY)
	newPart(model, "Tip", Vector3.new(thick * 1.15, thick * 1.15, thick * 0.95), CFrame.new(-length / 2, y, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	for i = 1, teeth do
		local x = -length / 2 + 0.25 + (i - 1) * ((length - 0.5) / math.max(1, teeth - 1))
		local w = if big then 0.22 else 0.1
		for _, z in { -thick * 0.32, thick * 0.32 } do
			newPart(model, "Tooth", Vector3.new(w, toothLen, w), CFrame.new(x, y - thick / 2 - toothLen / 2 + 0.03, z), IVORY_DARK)
		end
	end
end

BUILDERS.NOTHOSAURUS_JAW = function(model)
	toothedBar(model, 0, 2.4, 0.34, 9, 0.2)
	newPart(model, "Hinge", Vector3.new(0.5, 0.5, 0.45), CFrame.new(1.25, 0.04, 0), ROOT, nil, Enum.PartType.Ball)
end

BUILDERS.PLACODUS_TOOTH_PLATE = function(model)
	newPart(model, "Palate", Vector3.new(1.6, 0.4, 1.1), CFrame.new(0, -0.3, 0), ROOT)
	for i = 0, 2 do
		for j = 0, 1 do
			newPart(model, "Crusher", Vector3.new(0.46, 0.34, 0.46), CFrame.new(-0.5 + i * 0.5, -0.02, -0.28 + j * 0.56), IVORY, nil, Enum.PartType.Ball)
		end
	end
	newPart(model, "Front", Vector3.new(0.32, 0.5, 0.7), CFrame.new(-0.9, 0.05, 0), IVORY_DARK)
end

BUILDERS.PTERODACTYLUS_WING_FINGER = function(model)
	newPart(model, "Knuckle", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, -1.2, 0), ROOT, nil, Enum.PartType.Ball)
	local tip = chain(model, "Finger", CFrame.new(0, -1.1, 0), 9, 0.27, 0.12, 0.04, math.rad(2.5), IVORY)
	newPart(model, "Tip", Vector3.new(0.08, 0.08, 0.08), tip, IVORY, nil, Enum.PartType.Ball)
end

BUILDERS.ICHTHYOSAURUS_PADDLE = function(model)
	newPart(model, "Humerus", Vector3.new(0.5, 0.5, 0.35), CFrame.new(0, -1.1, 0), ROOT, nil, Enum.PartType.Cylinder)
	for row = 0, 4 do
		local n = 3 - math.floor(row / 2)
		for i = 1, n do
			local x = (i - (n + 1) / 2) * 0.42
			newPart(model, "Phalanx", Vector3.new(0.34, 0.2, 0.12), CFrame.new(x, -0.7 + row * 0.5, 0), if (row + i) % 2 == 0 then IVORY else IVORY_DARK)
		end
	end
end

BUILDERS.RHAMPHORHYNCHUS_TAIL_VANE = function(model)
	local base = CFrame.new(0, -1.3, 0)
	local tip = chain(model, "Tail", base, 6, 0.28, 0.07, 0.05, math.rad(1), IVORY)
	newPart(model, "Vane", Vector3.new(0.8, 0.8, 0.08), tip * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(45)), IVORY_DARK)
	newPart(model, "VaneRib", Vector3.new(0.05, 1.1, 0.1), tip * CFrame.new(0, 0.4, 0), GROOVE)
end

BUILDERS.ARCHELON_SHELL_PLATE = function(model)
	newPart(model, "Plate", Vector3.new(1.9, 0.3, 1.6), CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(15), math.rad(90)), IVORY)
	for i = -1, 1 do
		newPart(model, "Rib", Vector3.new(1.7, 0.12, 0.18), CFrame.new(0.19, 0, i * 0.45) * CFrame.Angles(0, math.rad(15), math.rad(90)), GROOVE)
	end
	newPart(model, "Rim", Vector3.new(1.95, 0.2, 0.2), CFrame.new(0, 0.8, 0), IVORY_DARK)
end

local function vertebra(model: Model, length: number, radius: number, spine: number)
	newPart(model, "Centrum", Vector3.new(length, radius * 2, radius * 2), CFrame.new(0, 0, 0) * CFrame.Angles(0, 0, math.rad(90)), IVORY, nil, Enum.PartType.Cylinder)
	newPart(model, "CapA", Vector3.new(0.18, radius * 2.4, radius * 2.4), CFrame.new(0, length / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), IVORY_DARK, nil, Enum.PartType.Cylinder)
	newPart(model, "CapB", Vector3.new(0.18, radius * 2.4, radius * 2.4), CFrame.new(0, -length / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), IVORY_DARK, nil, Enum.PartType.Cylinder)
	newPart(model, "Arch", Vector3.new(radius * 1.2, length * 0.7, radius * 1.1), CFrame.new(radius * 0.9, 0, 0), IVORY)
	newPart(model, "Spine", Vector3.new(spine, radius * 0.35, radius * 0.3), CFrame.new(radius * 0.9 + spine / 2, 0, 0), IVORY_DARK)
	for _, z in { -1, 1 } do
		newPart(model, "Process", Vector3.new(radius * 0.4, length * 0.5, radius * 1.4), CFrame.new(0, 0, z * radius * 1.4), ROOT)
	end
end

BUILDERS.PLESIOSAURUS_NECK_VERTEBRA = function(model) vertebra(model, 1.5, 0.45, 0.9) end
BUILDERS.ELASMOSAURUS_NECK_BONE = function(model) vertebra(model, 2.3, 0.3, 0.7) end
BUILDERS.BASILOSAURUS_VERTEBRA = function(model) vertebra(model, 2.2, 0.62, 1.0) end

BUILDERS.DIMORPHODON_BEAK = function(model)
	newPart(model, "Upper", Vector3.new(1.7, 0.85, 0.5), CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(-5)), IVORY)
	newPart(model, "Lower", Vector3.new(1.3, 0.34, 0.42), CFrame.new(0.15, -0.5, 0), ROOT)
	newPart(model, "Hook", Vector3.new(0.35, 0.5, 0.36), CFrame.new(-0.95, -0.15, 0), IVORY_DARK)
	for i = 0, 4 do
		newPart(model, "Tooth", Vector3.new(0.08, 0.22, 0.08), CFrame.new(-0.6 + i * 0.28, -0.4, 0.15), IVORY_DARK)
	end
end

BUILDERS.TAPEJARA_CREST = function(model)
	newPart(model, "SkullRoof", Vector3.new(1.4, 0.35, 0.6), CFrame.new(0, -1.0, 0), ROOT)
	for i = 1, 5 do
		local x = -0.55 + (i - 1) * 0.28
		local h = 1.0 + math.sin((i - 1) / 4 * math.pi) * 0.7
		newPart(model, "Fan", Vector3.new(0.3, h, 0.08), CFrame.new(x, -0.8 + h / 2, 0), IVORY)
	end
	newPart(model, "Rim", Vector3.new(1.4, 0.08, 0.1), CFrame.new(0.0, 0.95, 0), GROOVE)
end

BUILDERS.NYCTOSAURUS_CREST = function(model)
	newPart(model, "Skull", Vector3.new(0.8, 0.4, 0.5), CFrame.new(0, -1.2, 0), ROOT)
	local a = chain(model, "Main", CFrame.new(0, -1.0, 0), 7, 0.33, 0.1, 0.04, math.rad(-3), IVORY)
	local fork = CFrame.new(0, -0.1, 0)
	local b = chain(model, "Fork", fork, 4, 0.28, 0.07, 0.03, math.rad(-14), IVORY)
	local c = chain(model, "Tine", CFrame.new(0, 0.55, 0), 3, 0.25, 0.06, 0.03, math.rad(15), IVORY)
	newPart(model, "TipA", Vector3.new(0.08, 0.08, 0.08), a, IVORY, nil, Enum.PartType.Ball)
	newPart(model, "TipB", Vector3.new(0.08, 0.08, 0.08), b, IVORY, nil, Enum.PartType.Ball)
	newPart(model, "TipC", Vector3.new(0.08, 0.08, 0.08), c, IVORY, nil, Enum.PartType.Ball)
end

BUILDERS.ANHANGUERA_JAW_TIP = function(model)
	newPart(model, "Shaft", Vector3.new(0.4, 1.5, 0.34), CFrame.new(0, -0.5, 0), IVORY)
	newPart(model, "Spoon", Vector3.new(0.95, 0.7, 0.5), CFrame.new(0, 0.5, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	for i = 0, 3 do
		newPart(model, "Fang", Vector3.new(0.12, 0.5, 0.12), CFrame.new(-0.4 + (i % 2) * 0.8, 0.55 - math.floor(i / 2) * 0.55, 0.22), IVORY_DARK)
		newPart(model, "Fang", Vector3.new(0.12, 0.5, 0.12), CFrame.new(-0.4 + (i % 2) * 0.8, 0.55 - math.floor(i / 2) * 0.55, -0.22), IVORY_DARK)
	end
end

BUILDERS.TROPEOGNATHUS_KEEL = function(model)
	newPart(model, "Snout", Vector3.new(1.9, 0.5, 0.55), CFrame.new(0, -0.7, 0), ROOT)
	newPart(model, "Keel", Vector3.new(0.12, 1.5, 1.2), CFrame.new(-0.4, 0.1, 0) * CFrame.Angles(0, 0, math.rad(12)), IVORY)
	newPart(model, "KeelEdge", Vector3.new(0.18, 1.55, 0.14), CFrame.new(-0.52, 0.1, 0) * CFrame.Angles(0, 0, math.rad(12)), IVORY_DARK)
	newPart(model, "Rosette", Vector3.new(0.7, 0.5, 0.6), CFrame.new(-0.9, -0.7, 0), IVORY_DARK, nil, Enum.PartType.Ball)
end

BUILDERS.HESPERORNIS_TOOTHED_BEAK = function(model)
	newPart(model, "Upper", Vector3.new(1.9, 0.4, 0.5), CFrame.new(0, 0.12, 0), IVORY)
	newPart(model, "Lower", Vector3.new(1.7, 0.3, 0.42), CFrame.new(0.1, -0.28, 0), ROOT)
	newPart(model, "Hook", Vector3.new(0.3, 0.5, 0.4), CFrame.new(-1.0, 0.02, 0), IVORY_DARK)
	for i = 0, 6 do
		for _, z in { -0.18, 0.18 } do
			newPart(model, "Tooth", Vector3.new(0.07, 0.2, 0.07), CFrame.new(-0.7 + i * 0.22, -0.02, z), IVORY_DARK)
		end
	end
end

BUILDERS.HATZEGOPTERYX_SKULL = function(model)
	newPart(model, "Cranium", Vector3.new(1.2, 1.0, 0.9), CFrame.new(0.6, 0.1, 0), IVORY)
	newPart(model, "Beak", Vector3.new(1.8, 0.7, 0.7), CFrame.new(-0.7, -0.05, 0), IVORY_DARK)
	newPart(model, "Tip", Vector3.new(0.45, 0.8, 0.6), CFrame.new(-1.65, -0.1, 0), IVORY, nil, Enum.PartType.Ball)
	newPart(model, "Crest", Vector3.new(0.9, 0.35, 0.18), CFrame.new(0.7, 0.75, 0), ROOT)
	for _, z in { -0.46, 0.46 } do
		newPart(model, "EyeSocket", Vector3.new(0.4, 0.4, 0.1), CFrame.new(0.3, 0.2, z), GROOVE, nil, Enum.PartType.Ball)
	end
end

BUILDERS.OPHTHALMOSAURUS_EYE_RING = function(model)
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		newPart(model, "Ossicle", Vector3.new(0.34, 0.5, 0.22), CFrame.new(math.cos(a) * 0.95, math.sin(a) * 0.95, 0) * CFrame.Angles(0, 0, a), if i % 2 == 0 then IVORY else IVORY_DARK)
	end
	newPart(model, "Bridge", Vector3.new(0.3, 0.2, 0.3), CFrame.new(0, -1.15, 0), ROOT)
end

BUILDERS.XIPHACTINUS_FANG = function(model)
	newPart(model, "Socket", Vector3.new(0.7, 0.5, 0.6), CFrame.new(0, -1.2, 0), ROOT, nil, Enum.PartType.Ball)
	local tip = chain(model, "Fang", CFrame.new(0, -1.0, 0), 7, 0.34, 0.26, 0.03, math.rad(-3.5), IVORY)
	newPart(model, "Tip", Vector3.new(0.07, 0.07, 0.07), tip, IVORY, nil, Enum.PartType.Ball)
	for k = 1, 3 do
		newPart(model, "Ridge", Vector3.new(0.5 - k * 0.1, 0.05, 0.5 - k * 0.1), CFrame.new(-0.03 * k, -1.0 + k * 0.5, 0), GROOVE, nil, Enum.PartType.Cylinder)
	end
end

local function paddle(model: Model, fingers: number, long: number)
	newPart(model, "Humerus", Vector3.new(0.6, 0.9, 0.4), CFrame.new(0, -1.0, 0), ROOT)
	newPart(model, "Wrist", Vector3.new(0.9, 0.35, 0.3), CFrame.new(0, -0.45, 0), IVORY_DARK)
	for i = 1, fingers do
		local x = (i - (fingers + 1) / 2) * (1.6 / fingers)
		local len = long * (1 - math.abs(x) * 0.25)
		newPart(model, "Finger", Vector3.new(0.14, len, 0.12), CFrame.new(x, -0.3 + len / 2, 0) * CFrame.Angles(0, 0, math.rad(-x * 14)), IVORY)
		newPart(model, "FingerTip", Vector3.new(0.18, 0.18, 0.14), CFrame.new(x - x * 0.1, -0.3 + len, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	end
end

BUILDERS.METRIORHYNCHUS_FLIPPER = function(model)
	newPart(model, "Humerus", Vector3.new(0.5, 1.2, 0.4), CFrame.new(0, -0.7, 0), ROOT)
	newPart(model, "Blade", Vector3.new(0.5, 1.3, 0.14), CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(6)), IVORY)
	newPart(model, "Spine", Vector3.new(0.12, 1.4, 0.2), CFrame.new(0.05, 0.5, 0), GROOVE)
end
BUILDERS.PLATECARPUS_PADDLE = function(model) paddle(model, 5, 1.5) end

BUILDERS.DUNKLEOSTEUS_ARMOR_PLATE = function(model)
	newPart(model, "Plate", Vector3.new(1.7, 0.4, 1.3), CFrame.new(0, 0, 0) * CFrame.Angles(math.rad(90), 0, 0), IVORY)
	newPart(model, "Ridge", Vector3.new(0.28, 0.2, 1.4), CFrame.new(0, 0, 0.18) * CFrame.Angles(math.rad(90), 0, 0), IVORY_DARK)
	for i = 0, 5 do
		newPart(model, "Bump", Vector3.new(0.22, 0.22, 0.22), CFrame.new(-0.6 + (i % 3) * 0.6, -0.55 + math.floor(i / 3) * 1.1, 0.22), GROOVE, nil, Enum.PartType.Ball)
	end
end

BUILDERS.SHONISAURUS_RIB = function(model)
	local tip = chain(model, "Rib", CFrame.new(-0.6, -1.3, 0), 9, 0.3, 0.13, 0.05, math.rad(6), IVORY)
	newPart(model, "Head", Vector3.new(0.4, 0.34, 0.34), CFrame.new(-0.6, -1.3, 0), ROOT, nil, Enum.PartType.Ball)
	newPart(model, "Tip", Vector3.new(0.09, 0.09, 0.09), tip, IVORY, nil, Enum.PartType.Ball)
end

BUILDERS.KRONOSAURUS_JAW = function(model)
	toothedBar(model, 0, 2.5, 0.62, 6, 0.46, true)
	newPart(model, "Hinge", Vector3.new(0.75, 0.75, 0.6), CFrame.new(1.3, 0.05, 0), ROOT, nil, Enum.PartType.Ball)
end

BUILDERS.TYLOSAURUS_SNOUT = function(model)
	newPart(model, "Snout", Vector3.new(2.3, 0.5, 0.45), CFrame.new(0.1, 0, 0), IVORY)
	newPart(model, "Rostrum", Vector3.new(0.7, 0.4, 0.34), CFrame.new(-1.35, 0.02, 0), IVORY_DARK)
	newPart(model, "Nostril", Vector3.new(0.3, 0.14, 0.5), CFrame.new(0.7, 0.2, 0), GROOVE)
	for i = 0, 6 do
		for _, z in { -0.14, 0.14 } do
			newPart(model, "Tooth", Vector3.new(0.1, 0.28, 0.1), CFrame.new(-0.9 + i * 0.3, -0.36, z), IVORY_DARK)
		end
	end
end

BUILDERS.LIOPLEURODON_TOOTH = function(model)
	local base = CFrame.new(0, -1.2, 0)
	upCylinder(model, "Root", 0.5, 0.8, base * CFrame.new(0, -0.05, 0), ROOT)
	local tip = chain(model, "Crown", base * CFrame.new(0, 0.2, 0), 6, 0.36, 0.42, 0.07, math.rad(-4), IVORY)
	newPart(model, "Tip", Vector3.new(0.14, 0.14, 0.14), tip, IVORY, nil, Enum.PartType.Ball)
	for k = 0, 3 do
		newPart(model, "Flute", Vector3.new(0.06, 1.4 - k * 0.1, 0.06), base * CFrame.new(-0.3 + k * 0.2, 0.9, 0.38), GROOVE)
	end
end

BUILDERS.DEINOSUCHUS_SCUTE = function(model)
	newPart(model, "Scute", Vector3.new(1.7, 0.3, 1.7), CFrame.new(0, 0, 0) * CFrame.Angles(math.rad(90), 0, 0), IVORY_DARK)
	newPart(model, "Keel", Vector3.new(0.3, 0.45, 1.5), CFrame.new(0, 0, 0.2) * CFrame.Angles(math.rad(90), 0, 0), IVORY)
	for i = 0, 3 do
		newPart(model, "Pit", Vector3.new(0.26, 0.26, 0.1), CFrame.new(-0.55 + (i % 2) * 1.1, -0.55 + math.floor(i / 2) * 1.1, 0.2), GROOVE, nil, Enum.PartType.Ball)
	end
end

BUILDERS.QUETZALCOATLUS_WING_BONE = function(model)
	upCylinder(model, "Shaft", 2.5, 0.34, CFrame.new(), IVORY)
	newPart(model, "Shaft2", Vector3.new(0.2, 2.5, 0.2), CFrame.new(0.14, 0, 0), IVORY_DARK)
	newPart(model, "EndA", Vector3.new(0.6, 0.6, 0.6), CFrame.new(0, 1.3, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	newPart(model, "EndB", Vector3.new(0.6, 0.6, 0.6), CFrame.new(0, -1.3, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	newPart(model, "Crest", Vector3.new(0.3, 0.6, 0.12), CFrame.new(-0.2, 0.8, 0), ROOT)
end

-- Megalodon tooth: a big flat triangle with a fine serrated edge and a dark root.
BUILDERS.MEGALODON_TOOTH = function(model)
	local base = CFrame.new(0, -1.3, 0)
	newPart(model, "Root", Vector3.new(1.5, 0.5, 0.5), base * CFrame.new(0, 0.1, 0), ROOT)
	newPart(model, "RootNotch", Vector3.new(0.3, 0.3, 0.52), base * CFrame.new(0, -0.1, 0), GROOVE)
	local cf = base * CFrame.new(0, 0.35, 0)
	for i = 1, 7 do
		local w = 1.5 - (i - 1) * 0.2
		cf = cf * CFrame.new(0, 0.3, 0)
		newPart(model, "Crown", Vector3.new(w, 0.34, 0.26), cf, IVORY)
		newPart(model, "SerrationL", Vector3.new(0.07, 0.3, 0.3), cf * CFrame.new(-w / 2, 0, 0), GROOVE)
		newPart(model, "SerrationR", Vector3.new(0.07, 0.3, 0.3), cf * CFrame.new(w / 2, 0, 0), GROOVE)
	end
	newPart(model, "Tip", Vector3.new(0.14, 0.2, 0.2), cf * CFrame.new(0, 0.25, 0), IVORY, nil, Enum.PartType.Ball)
end

--- A generic bone for fossils without a builder (new FossilConfig entries).
local function genericBone(model: Model)
	upCylinder(model, "Shaft", 1.8, 0.4, CFrame.new(), IVORY)
	newPart(model, "EndA", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 0.95, 0), IVORY_DARK, nil, Enum.PartType.Ball)
	newPart(model, "EndB", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, -0.95, 0), IVORY_DARK, nil, Enum.PartType.Ball)
end

function FossilAssets.buildCleanFossil(fossilId: string): Model
	local model = Instance.new("Model")
	model.Name = fossilId
	local builder = BUILDERS[fossilId] or genericBone
	builder(model)
	model:SetAttribute("Kind", "CleanFossil")
	return finish(model)
end

-------------------------------------------------------------------------
-- DIRTY FOSSILS
-------------------------------------------------------------------------

--- Colours and material of the crust for a rarity (RarityConfig.DirtColor/DirtMaterial).
function FossilAssets.applyDirtLook(model: Model, rarity: string)
	local info = RarityConfig.getRarity(rarity) :: any
	local color = if info and info.DirtColor then info.DirtColor else Color3.fromRGB(112, 78, 48)
	local material = if info and info.DirtMaterial then info.DirtMaterial else Enum.Material.Ground
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and string.sub(part.Name, 1, 10) == "DirtChunk_" then
			local index = part:GetAttribute("ChunkIndex") or 1
			-- a little variation between crusts
			local shade = 0.9 + ((index * 37) % 20) / 100
			part.Color = Color3.new(math.min(1, color.R * shade), math.min(1, color.G * shade), math.min(1, color.B * shade))
			part.Material = material
			part.Reflectance = if material == Enum.Material.Glass then 0.15 else 0
			part.Transparency = if rarity == "Mythic" then 0.12 else 0
		end
	end
end

--- The clean bone covered by DirtChunk_1 … DirtChunk_8, spread from the bottom to
--- the top of the bone, alternating sides.
function FossilAssets.buildDirtyFossil(fossilId: string, rarity: string?): Model
	local model = FossilAssets.buildCleanFossil(fossilId)
	model:SetAttribute("Kind", "DirtyFossil")
	local bones: { BasePart } = {}
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "Core" then
			table.insert(bones, part)
		end
	end
	local cf, size = model:GetBoundingBox()
	local bottom = cf.Position.Y - size.Y / 2
	local count = 8
	for i = 1, count do
		local y = bottom + size.Y * ((i - 0.5) / count)
		-- centre of the bone at this height
		local sum, n, thick = Vector3.zero, 0, 0.3
		for _, b in bones do
			if math.abs(b.Position.Y - y) < size.Y / count then
				sum += b.Position
				n += 1
				thick = math.max(thick, math.min(b.Size.Y, b.Size.Z, b.Size.X))
			end
		end
		local center = if n > 0 then sum / n else Vector3.new(cf.Position.X, y, cf.Position.Z)
		local side = if i % 2 == 0 then 1 else -1
		local d = math.max(thick * 1.7, size.Y / count * 1.45)
		local chunk = newPart(model, "DirtChunk_" .. i, Vector3.new(d, d, d),
			CFrame.new(center.X + side * 0.06, y, center.Z + side * 0.05), Color3.new(0.4, 0.3, 0.2), Enum.Material.Ground, Enum.PartType.Ball)
		chunk:SetAttribute("ChunkIndex", i)
		chunk:SetAttribute("BaseSize", chunk.Size)
		-- a couple of pebbles stuck to the crust (decor, removed with it)
		for k = 1, 2 do
			local a = math.rad(i * 70 + k * 140)
			local pebble = newPart(model, "Pebble", Vector3.new(d * 0.32, d * 0.32, d * 0.32),
				chunk.CFrame * CFrame.new(math.cos(a) * d * 0.42, (k - 1.5) * d * 0.3, math.sin(a) * d * 0.42), IVORY_DARK, Enum.Material.Slate, Enum.PartType.Ball)
			pebble.Parent = chunk
		end
	end
	FossilAssets.applyDirtLook(model, rarity or (FossilConfig.getFossil(fossilId) or { Rarity = "Common" } :: any).Rarity)
	return model
end

-------------------------------------------------------------------------
-- BRUSHES (bristles at the bottom, PrimaryPart "Tip" at the bristle tip)
-------------------------------------------------------------------------

function FossilAssets.buildBrush(brushId: string): Model
	local info = EquipmentConfig.getEquipment(brushId) :: any
	local tier = if info then info.Tier else 1
	local handleColor = if info and info.BrushColor then info.BrushColor else Color3.fromRGB(150, 98, 52)
	local model = Instance.new("Model")
	model.Name = brushId

	local tip = newPart(model, "Tip", Vector3.new(0.1, 0.1, 0.1), CFrame.new(), handleColor)
	tip.Transparency = 1
	local attach = Instance.new("Attachment")
	attach.Name = "BristleTip"
	attach.Parent = tip

	-- bristles: a dense block plus loose tufts
	local bristleColor = if tier >= 4 then Color3.fromRGB(255, 205, 90) elseif tier >= 3 then Color3.fromRGB(245, 245, 250) elseif tier == 2 then Color3.fromRGB(60, 50, 45) else Color3.fromRGB(232, 205, 150)
	newPart(model, "Bristles", Vector3.new(0.5, 0.55, 0.2), CFrame.new(0, 0.3, 0), bristleColor, Enum.Material.Fabric)
	for i = -2, 2 do
		newPart(model, "Tuft", Vector3.new(0.07, 0.62, 0.07), CFrame.new(i * 0.1, 0.28, 0.08), bristleColor, Enum.Material.Fabric)
		newPart(model, "Tuft", Vector3.new(0.07, 0.6, 0.07), CFrame.new(i * 0.1 + 0.05, 0.29, -0.08), bristleColor, Enum.Material.Fabric)
	end

	-- metal ferrule
	local metal = if tier >= 4 then Color3.fromRGB(240, 195, 80) elseif tier >= 3 then Color3.fromRGB(200, 210, 225) else Color3.fromRGB(170, 170, 175)
	newPart(model, "Ferrule", Vector3.new(0.56, 0.3, 0.26), CFrame.new(0, 0.7, 0), metal, Enum.Material.Metal)
	newPart(model, "FerruleRim", Vector3.new(0.6, 0.06, 0.3), CFrame.new(0, 0.56, 0), metal, Enum.Material.Metal)
	upCylinder(model, "Neck", 0.25, 0.3, CFrame.new(0, 0.95, 0), metal, Enum.Material.Metal)

	-- ergonomic handle: thick grip, waist, rounded end
	upCylinder(model, "Handle", 1.1, 0.32, CFrame.new(0, 1.6, 0), handleColor)
	upCylinder(model, "Grip", 0.5, 0.36, CFrame.new(0, 1.45, 0), handleColor:Lerp(Color3.new(0, 0, 0), 0.25), Enum.Material.Fabric)
	newPart(model, "End", Vector3.new(0.34, 0.34, 0.34), CFrame.new(0, 2.15, 0), handleColor, nil, Enum.PartType.Ball)
	if tier >= 4 then
		-- a drop of amber with a fossil inside
		local amber = newPart(model, "Gem", Vector3.new(0.34, 0.42, 0.34), CFrame.new(0, 2.38, 0), Color3.fromRGB(255, 150, 30), Enum.Material.Glass, Enum.PartType.Ball)
		amber.Transparency = 0.25
		newPart(model, "GemCore", Vector3.new(0.1, 0.16, 0.06), CFrame.new(0, 2.38, 0), Color3.fromRGB(70, 40, 20), Enum.Material.SmoothPlastic)
		upCylinder(model, "Band", 0.06, 0.37, CFrame.new(0, 1.9, 0), Color3.fromRGB(255, 210, 90), Enum.Material.Metal)
	elseif tier >= 3 then
		newPart(model, "Gem", Vector3.new(0.22, 0.22, 0.22), CFrame.new(0, 2.32, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), Color3.fromRGB(120, 240, 255), Enum.Material.Neon)
	elseif tier == 2 then
		upCylinder(model, "Band", 0.06, 0.37, CFrame.new(0, 1.9, 0), Color3.fromRGB(255, 210, 90), Enum.Material.Metal)
	end

	model.PrimaryPart = tip
	model:SetAttribute("Kind", "Brush")
	return model
end

-------------------------------------------------------------------------
-- LOOKUP & PUBLISH
-------------------------------------------------------------------------

local function folder(parent: Instance, name: string): Instance
	local f = parent:FindFirstChild(name)
	if not f then
		f = Instance.new("Folder")
		f.Name = name
		f.Parent = parent
	end
	return f
end

local function fromAssets(sub: string, id: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local f = if assets then assets:FindFirstChild(sub) else nil
	local m = if f then f:FindFirstChild(id) else nil
	if m and m:IsA("Model") then
		return m:Clone()
	end
	return nil
end

--- A copy of the dirty fossil for this fossil and rarity.
function FossilAssets.getDirtyFossil(fossilId: string, rarity: string): Model
	local model = fromAssets("DirtyFossils", fossilId) or FossilAssets.buildDirtyFossil(fossilId, rarity)
	FossilAssets.applyDirtLook(model, rarity)
	return model
end

function FossilAssets.getCleanFossil(fossilId: string): Model
	return fromAssets("Items", fossilId) or FossilAssets.buildCleanFossil(fossilId)
end

function FossilAssets.getBrush(brushId: string): Model
	return fromAssets("Equipment", brushId) or FossilAssets.buildBrush(brushId)
end

--- Server: fills ReplicatedStorage.Assets with every missing fossil/brush model.
function FossilAssets.publish()
	local assets = folder(ReplicatedStorage, "Assets")
	local items = folder(assets, "Items")
	local dirty = folder(assets, "DirtyFossils")
	local equipment = folder(assets, "Equipment")
	for fossilId, info in FossilConfig.Fossils do
		if not items:FindFirstChild(fossilId) then
			FossilAssets.buildCleanFossil(fossilId).Parent = items
		end
		if not dirty:FindFirstChild(fossilId) then
			FossilAssets.buildDirtyFossil(fossilId, info.Rarity).Parent = dirty
		end
	end
	for _, brush in EquipmentConfig.getEquipmentByType("Brush") do
		if not equipment:FindFirstChild(brush.EquipmentID) then
			FossilAssets.buildBrush(brush.EquipmentID).Parent = equipment
		end
		if not items:FindFirstChild(brush.EquipmentID) then
			FossilAssets.buildBrush(brush.EquipmentID).Parent = items
		end
	end
end

return FossilAssets
