--!nocheck
--[[
	MapBuild.Kit
	Edit-time helpers for the map builders in this folder (never required by the game).
	Run a builder from the Studio command bar / MCP in the Edit datamodel:
	    local f = game.ServerScriptService.MapBuild:Clone()
	    require(f.Terrain).build()
	(clone first: Studio caches required modules, and Rojo updates the original.)

	Layout (north = +Z, studs):
	  Plots 1–4 at x −90/−30/30/90, z −50 (unchanged)   Road in front at z −17
	  Central plaza at (0, 10), r 24                    Tool Shop east of it
	  A1 Beginner (0, 62)  A2 Desert (−85, 85)  A4 Volcanic (85, 85)  A3 Frozen (0, 150)
	  "Coming soon" lots at (±165, 5); river on the +X (volcano) side, beside Plot4.
	  Note: looking north (+Z) in Roblox, screen-right is −X.
]]

local Kit = {}

Kit.Plaza = Vector3.new(0, 0, 10)
Kit.PlazaRadius = 24
Kit.Zones = {
	BeginnerExcavationSpot = Vector3.new(0, 0, 62),
	-- Seen from the plots looking north (+Z), screen-right is −X: desert right, volcano left
	DesertCanyonSpot = Vector3.new(-85, 0, 85),
	VolcanicRidgeSpot = Vector3.new(85, 0, 85),
	FrozenTundraSpot = Vector3.new(0, 0, 150),
}
Kit.ShopCFrame = CFrame.new(-46, 0, 10) * CFrame.Angles(0, -math.pi / 2, 0) -- front faces +X (the plaza)
Kit.MuseumCFrame = CFrame.new(44, 0, 30) * CFrame.Angles(0, math.pi / 2, 0) -- front faces −X
Kit.Lots = { Vector3.new(-165, 0, 5), Vector3.new(165, 0, 5) }
Kit.RoadZ = -17

-- River centreline (x, z), north to south, ending in the sea (the volcano side)
Kit.River = {
	Vector2.new(160, 72), Vector2.new(144, 45), Vector2.new(131, 20), Vector2.new(128, -10),
	Vector2.new(128, -60), Vector2.new(132, -95), Vector2.new(138, -130),
}

-- Paths (x, z pairs) painted on the terrain and used to keep trees off them
Kit.Paths = {
	{ a = Vector2.new(-124, Kit.RoadZ), b = Vector2.new(124, Kit.RoadZ), w = 8 },  -- road along the plots
	{ a = Vector2.new(0, -14), b = Vector2.new(0, -21), w = 8 },                   -- plaza ↔ road
	{ a = Vector2.new(-90, -21), b = Vector2.new(-90, -26), w = 6 },
	{ a = Vector2.new(-30, -21), b = Vector2.new(-30, -26), w = 6 },
	{ a = Vector2.new(30, -21), b = Vector2.new(30, -26), w = 6 },
	{ a = Vector2.new(90, -21), b = Vector2.new(90, -26), w = 6 },
	{ a = Vector2.new(0, 32), b = Vector2.new(0, 44), w = 8 },                     -- plaza ↔ A1
	{ a = Vector2.new(20, 70), b = Vector2.new(64, 82), w = 7 },                   -- A1 ↔ A2
	{ a = Vector2.new(-20, 70), b = Vector2.new(-64, 82), w = 7 },                 -- A1 ↔ A4
	{ a = Vector2.new(0, 84), b = Vector2.new(0, 128), w = 7 },                    -- A1 ↔ A3
	{ a = Vector2.new(-22, 10), b = Vector2.new(-38, 10), w = 7 },                 -- plaza ↔ shop
	{ a = Vector2.new(22, 8), b = Vector2.new(139, 5), w = 7 },                    -- plaza ↔ east lot (bridge)
	{ a = Vector2.new(-20, -6), b = Vector2.new(-139, 0), w = 7 },                 -- plaza ↔ west lot
}

Kit.Colors = {
	Wood = Color3.fromRGB(120, 82, 50),
	WoodDark = Color3.fromRGB(86, 58, 38),
	WoodLight = Color3.fromRGB(176, 136, 92),
	Canvas = Color3.fromRGB(226, 211, 170),
	Bone = Color3.fromRGB(236, 226, 200),
	Stone = Color3.fromRGB(150, 146, 138),
	StoneDark = Color3.fromRGB(105, 102, 98),
	Leaf = Color3.fromRGB(76, 160, 66),
	LeafDark = Color3.fromRGB(52, 122, 58),
	Trunk = Color3.fromRGB(110, 76, 48),
	Sandstone = Color3.fromRGB(205, 120, 70),
	Basalt = Color3.fromRGB(48, 44, 46),
	Lava = Color3.fromRGB(255, 110, 30),
	Ice = Color3.fromRGB(170, 225, 255),
	Snow = Color3.fromRGB(242, 248, 255),
	Metal = Color3.fromRGB(90, 96, 104),
	Gold = Color3.fromRGB(255, 205, 80),
}

-------------------------------------------------------------------------
-- Instances
-------------------------------------------------------------------------

function Kit.folder(parent: Instance, name: string): Instance
	local f = parent:FindFirstChild(name)
	if not f then
		f = Instance.new("Folder")
		f.Name = name
		f.Parent = parent
	end
	return f
end

--- Replaces a child folder/model with an empty one.
function Kit.fresh(parent: Instance, name: string, className: string?): Instance
	local old = parent:FindFirstChild(name)
	if old then old:Destroy() end
	local f = Instance.new(className or "Folder")
	f.Name = name
	f.Parent = parent
	return f
end

function Kit.part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): BasePart
	local className = extra and extra.ClassName or "Part"
	local p = Instance.new(className)
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if extra then
		for k, v in extra do
			if k ~= "ClassName" then
				p[k] = v
			end
		end
	end
	p.Parent = parent
	return p
end

function Kit.wedge(parent, name, size, cf, color, material, extra)
	local e = extra or {}
	e.ClassName = "WedgePart"
	return Kit.part(parent, name, size, cf, color, material, e)
end

--- Upright cylinder centred at `cf` (its Y axis is the cylinder axis).
function Kit.cyl(parent, name, height: number, diameter: number, cf: CFrame, color, material, extra)
	local e = extra or {}
	e.Shape = Enum.PartType.Cylinder
	return Kit.part(parent, name, Vector3.new(height, diameter, diameter), cf * CFrame.Angles(0, 0, math.pi / 2), color, material, e)
end

function Kit.ball(parent, name, diameter: number, pos: Vector3, color, material, extra)
	local e = extra or {}
	e.Shape = Enum.PartType.Ball
	return Kit.part(parent, name, Vector3.new(diameter, diameter, diameter), CFrame.new(pos), color, material, e)
end

--- Cylinder (rod) between two points.
function Kit.rod(parent, name, a: Vector3, b: Vector3, diameter: number, color, material, extra)
	local len = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0)
	local e = extra or {}
	e.Shape = Enum.PartType.Cylinder
	return Kit.part(parent, name, Vector3.new(len, diameter, diameter), cf, color, material, e)
end

--- Block between two points (beams, planks, rails).
function Kit.beam(parent, name, a: Vector3, b: Vector3, w: number, h: number, color, material, extra)
	local len = (b - a).Magnitude
	return Kit.part(parent, name, Vector3.new(w, h, len), CFrame.lookAt((a + b) / 2, b), color, material, extra)
end

function Kit.light(part: BasePart, color: Color3, range: number, brightness: number?)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness or 1.5
	l.Shadows = false
	l.Parent = part
	return l
end

--- Text painted on a face of a part.
function Kit.sign(part: BasePart, face: Enum.NormalId, text: string, color: Color3?, font: Enum.Font?, glow: boolean?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = if glow then 0 else 1
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.92, 0.86)
	label.Position = UDim2.fromScale(0.04, 0.07)
	label.Font = font or Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color or Color3.fromRGB(255, 230, 170)
	label.TextStrokeTransparency = 0.6
	label.Text = text
	label.Parent = gui
	return gui
end

-------------------------------------------------------------------------
-- Props
-------------------------------------------------------------------------

-------------------------------------------------------------------------
-- Community models: ServerStorage.MapAssets.<Category> holds script-free models
-- (pivot at the bottom centre, unrotated). When a category exists, the prop
-- helpers below use a random model from it; otherwise they build a procedural one.
-- Categories: Trees, Pines, SnowPines, Palms, Rocks, Cactus, TRex.
-------------------------------------------------------------------------

local assetRng = Random.new(77)

function Kit.assetList(category: string): { Model }?
	local root = game:GetService("ServerStorage"):FindFirstChild("MapAssets")
	local folder = root and root:FindFirstChild(category)
	local list = folder and folder:GetChildren()
	return if list and #list > 0 then list else nil
end

--- Clone a random model of a category, scaled to `height`, standing at pos with a yaw.
function Kit.asset(category: string, parent, pos: Vector3, height: number, rng: Random?, yaw: number?, pick: string?): Model?
	local list = Kit.assetList(category)
	if not list then
		return nil
	end
	local r = rng or assetRng
	local src = list[r:NextInteger(1, #list)]
	if pick then
		src = list[1].Parent:FindFirstChild(pick) or src
	end
	local m = src:Clone()
	local _, size = m:GetBoundingBox()
	m:ScaleTo(m:GetScale() * height / size.Y)
	m:PivotTo(CFrame.new(pos) * CFrame.Angles(0, yaw or r:NextNumber(0, math.pi * 2), 0))
	m.Parent = parent
	return m
end

--- Brick-style scenery (studded, like World 2): clones `ReplicatedStorage.Assets.World1Pieces.<name>` (made by
--- blender/brick_world1.py) scaled by `f`, standing on `pos`. `collide` = { width, height } of an invisible solid
--- (design size, scaled by f) or nil. Returns nil when the templates are missing, so callers fall back to Parts.
function Kit.brick(parent, name: string, pos: Vector3, yaw: number, f: number, collide: { number }?)
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("World1Pieces")
	local tpl = folder and folder:FindFirstChild(name)
	if not tpl then
		return nil
	end
	local m = Instance.new("Model")
	m.Name = name
	local p = tpl:Clone()
	p.Size = tpl.Size * f
	local base = CFrame.new(pos + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, yaw, 0)
	p.CFrame = base * CFrame.new(tpl.Position * f) * CFrame.Angles(0, math.pi, 0)
	p.Anchored = true
	p.Parent = m
	if collide then
		local w, h = collide[1] * f, collide[2] * f
		local c = Instance.new("Part")
		c.Name = "Collider"
		c.Size = Vector3.new(w, h, w)
		c.CFrame = base * CFrame.new(0, h / 2, 0)
		c.Anchored = true
		c.Transparency = 1
		c.CanQuery = false
		c.CanTouch = false
		c.Parent = m
	end
	m.Parent = parent
	return m
end

local function spin(pos: Vector3): number
	return (pos.X * 12.9898 + pos.Z * 78.233) % 6.2832
end
function Kit.tree(parent, pos: Vector3, scale: number, rng: Random)
	local brick = Kit.brick(parent, "TREE", pos, spin(pos), scale * 0.75, { 2.6, 12 })
	if brick then
		return brick
	end
	local a = Kit.asset("Trees", parent, pos, 15 * scale * rng:NextNumber(0.9, 1.1), rng)
	if a then
		return a
	end
	local m = Instance.new("Model")
	m.Name = "Tree"
	local h = 7 * scale
	Kit.cyl(m, "Trunk", h, 1.3 * scale, CFrame.new(pos + Vector3.new(0, h / 2, 0)), Kit.Colors.Trunk, Enum.Material.Wood)
	local leaf = if rng:NextNumber() < 0.5 then Kit.Colors.Leaf else Kit.Colors.LeafDark
	for i = 1, 3 do
		local off = Vector3.new(rng:NextNumber(-1.6, 1.6), rng:NextNumber(-0.6, 1.2), rng:NextNumber(-1.6, 1.6)) * scale
		local d = rng:NextNumber(5, 7) * scale
		Kit.ball(m, "Leaves", d, pos + Vector3.new(0, h + 1.2 * scale, 0) + off,
			leaf:Lerp(Color3.new(1, 1, 0.6), rng:NextNumber(0, 0.12)), Enum.Material.Grass, { CanCollide = false })
	end
	m.Parent = parent
	return m
end

function Kit.pine(parent, pos: Vector3, scale: number, snowy: boolean?)
	local brick = Kit.brick(parent, "PINE", pos, spin(pos), scale * 0.6, { 2.6, 14 })
	if brick then
		return brick
	end
	local a = Kit.asset(if snowy then "SnowPines" else "Pines", parent, pos, 15 * scale * assetRng:NextNumber(0.9, 1.15))
	if a then
		return a
	end
	local m = Instance.new("Model")
	m.Name = "Pine"
	Kit.cyl(m, "Trunk", 3 * scale, 1 * scale, CFrame.new(pos + Vector3.new(0, 1.5 * scale, 0)), Kit.Colors.Trunk, Enum.Material.Wood)
	-- Tiers of square needles, each smaller and turned 45° (a stylised cone)
	for i = 0, 2 do
		local r = (5.5 - i * 1.5) * scale
		local y = (3 + i * 2.6) * scale
		Kit.part(m, "Needles", Vector3.new(r, 3.4 * scale, r),
			CFrame.new(pos + Vector3.new(0, y + 1.7 * scale, 0)) * CFrame.Angles(0, math.rad(45 * i), 0),
			if snowy then Color3.fromRGB(70, 110, 88) else Color3.fromRGB(44, 110, 62), Enum.Material.Grass, { CanCollide = false })
		if snowy then
			Kit.part(m, "Snow", Vector3.new(r * 0.75, 0.5 * scale, r * 0.75),
				CFrame.new(pos + Vector3.new(0, y + 3.3 * scale, 0)) * CFrame.Angles(0, math.rad(45 * i), 0),
				Kit.Colors.Snow, Enum.Material.Snow, { CanCollide = false })
		end
	end
	m.Parent = parent
	return m
end

function Kit.palm(parent, pos: Vector3, scale: number, rng: Random)
	local brick = Kit.brick(parent, "PALM", pos, spin(pos), scale * 0.9, { 2.4, 14 })
	if brick then
		return brick
	end
	local a = Kit.asset("Palms", parent, pos, 15 * scale, rng)
	if a then
		return a
	end
	local m = Instance.new("Model")
	m.Name = "Palm"
	local lean = Vector3.new(rng:NextNumber(-2, 2), 0, rng:NextNumber(-2, 2)) * scale
	local top = pos + Vector3.new(0, 11 * scale, 0) + lean
	Kit.rod(m, "Trunk", pos, top, 1 * scale, Color3.fromRGB(150, 112, 70), Enum.Material.Wood)
	for i = 1, 6 do
		local a = math.rad(i * 60 + rng:NextNumber(-10, 10))
		local tip = top + Vector3.new(math.cos(a) * 5.5, -2.2, math.sin(a) * 5.5) * scale
		Kit.beam(m, "Frond", top, tip, 1.8 * scale, 0.25, Color3.fromRGB(70, 150, 60), Enum.Material.Grass, { CanCollide = false })
	end
	m.Parent = parent
	return m
end

function Kit.rock(parent, pos: Vector3, size: number, color: Color3?, material: Enum.Material?, rng: Random)
	local brick = Kit.brick(parent, if size > 2.6 then "ROCK2" else "ROCK", pos, spin(pos), size * 0.2, { 6, 3.5 })
	if brick then
		return brick
	end
	local a = Kit.asset("Rocks", parent, pos - Vector3.new(0, size * 0.15, 0), size * rng:NextNumber(0.8, 1.1), rng)
	if a then
		local tint = color or Kit.Colors.Stone:Lerp(Color3.fromRGB(150, 150, 140), rng:NextNumber())
		for _, p in a:GetDescendants() do
			if p:IsA("BasePart") then
				p.Color = tint
				p.Material = material or Enum.Material.Slate
			end
		end
		a.Name = "Rock"
		return a
	end
	local s =Vector3.new(size * rng:NextNumber(0.8, 1.3), size * rng:NextNumber(0.5, 0.9), size * rng:NextNumber(0.8, 1.3))
	return Kit.part(parent, "Rock", s,
		CFrame.new(pos + Vector3.new(0, s.Y * 0.35, 0)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6.28), rng:NextNumber(-0.3, 0.3)),
		color or Kit.Colors.Stone, material or Enum.Material.Slate)
end

function Kit.bush(parent, pos: Vector3, scale: number, rng: Random)
	local brick = Kit.brick(parent, "BUSH", pos, spin(pos), scale * 0.7, nil)
	if brick then
		return brick
	end
	local m = Instance.new("Model")
	m.Name = "Bush"
	for i = 1, 3 do
		Kit.ball(m, "Leaves", rng:NextNumber(2.2, 3.2) * scale,
			pos + Vector3.new(rng:NextNumber(-1, 1) * scale, 1 * scale, rng:NextNumber(-1, 1) * scale),
			Kit.Colors.LeafDark:Lerp(Kit.Colors.Leaf, rng:NextNumber()), Enum.Material.Grass, { CanCollide = false })
	end
	m.Parent = parent
	return m
end

--- Wooden fence from a to b (ground level), posts every ~6 studs.
function Kit.fence(parent, a: Vector3, b: Vector3, color: Color3?)
	if game:GetService("ReplicatedStorage"):FindFirstChild("Assets") and game.ReplicatedStorage.Assets:FindFirstChild("World1Pieces") then
		local m = Instance.new("Model")
		m.Name = "Fence"
		local d = b - a
		local n = math.max(1, math.ceil(d.Magnitude / 8))
		local yaw = math.atan2(-d.Z, d.X)
		for i = 0, n - 1 do
			Kit.brick(m, "FENCE", a + d * ((i + 0.5) / n), yaw, d.Magnitude / n / 8, nil)
		end
		m.Parent = parent
		return m
	end
	local m = Instance.new("Model")
	m.Name = "Fence"
	local c = color or Kit.Colors.Wood
	local len = (b - a).Magnitude
	local n = math.max(1, math.floor(len / 6 + 0.5))
	for i = 0, n do
		local p = a:Lerp(b, i / n)
		Kit.part(m, "Post", Vector3.new(0.7, 3.2, 0.7), CFrame.new(p + Vector3.new(0, 1.6, 0)), c, Enum.Material.Wood)
	end
	Kit.beam(m, "Rail", a + Vector3.new(0, 2.5, 0), b + Vector3.new(0, 2.5, 0), 0.3, 0.45, c, Enum.Material.WoodPlanks)
	Kit.beam(m, "Rail", a + Vector3.new(0, 1.3, 0), b + Vector3.new(0, 1.3, 0), 0.3, 0.45, c, Enum.Material.WoodPlanks)
	m.Parent = parent
	return m
end

function Kit.lamp(parent, pos: Vector3, color: Color3?)
	local brick = Kit.brick(parent, "LAMP", pos, 0, 0.55, nil)
	if brick then
		brick.Name = "LampPost"
		local mesh = brick:FindFirstChildWhichIsA("MeshPart")
		if mesh then
			Kit.light(mesh, color or Color3.fromRGB(255, 200, 130), 18, 1.2)
		end
		return brick
	end
	local m = Instance.new("Model")
	m.Name = "LampPost"
	Kit.cyl(m, "Base", 0.6, 1.6, CFrame.new(pos + Vector3.new(0, 0.3, 0)), Kit.Colors.StoneDark, Enum.Material.Slate)
	Kit.cyl(m, "Pole", 8, 0.45, CFrame.new(pos + Vector3.new(0, 4.3, 0)), Color3.fromRGB(40, 40, 44), Enum.Material.Metal)
	Kit.part(m, "Cap", Vector3.new(1.6, 0.3, 1.6), CFrame.new(pos + Vector3.new(0, 9.6, 0)), Color3.fromRGB(40, 40, 44), Enum.Material.Metal)
	local bulb = Kit.part(m, "Lantern", Vector3.new(1.2, 1.3, 1.2), CFrame.new(pos + Vector3.new(0, 8.8, 0)),
		color or Color3.fromRGB(255, 214, 140), Enum.Material.Neon, { CanCollide = false })
	Kit.light(bulb, color or Color3.fromRGB(255, 200, 130), 18, 1.2)
	m.Parent = parent
	return m
end

function Kit.bench(parent, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "Bench"
	Kit.part(m, "Seat", Vector3.new(5, 0.35, 1.6), cf * CFrame.new(0, 1.4, 0), Kit.Colors.WoodLight, Enum.Material.WoodPlanks)
	Kit.part(m, "Back", Vector3.new(5, 1.3, 0.3), cf * CFrame.new(0, 2.3, 0.75) * CFrame.Angles(math.rad(-10), 0, 0), Kit.Colors.WoodLight, Enum.Material.WoodPlanks)
	for _, x in { -2.1, 2.1 } do
		Kit.part(m, "Leg", Vector3.new(0.35, 1.4, 1.5), cf * CFrame.new(x, 0.7, 0), Color3.fromRGB(45, 45, 50), Enum.Material.Metal)
	end
	m.Parent = parent
	return m
end

function Kit.crate(parent, cf: CFrame, size: number?)
	local s = size or 2.5
	local c = Kit.part(parent, "Crate", Vector3.new(s, s, s), cf * CFrame.new(0, s / 2, 0), Kit.Colors.WoodLight, Enum.Material.WoodPlanks)
	return c
end

function Kit.barrel(parent, pos: Vector3)
	return Kit.cyl(parent, "Barrel", 3, 2.2, CFrame.new(pos + Vector3.new(0, 1.5, 0)), Kit.Colors.Wood, Enum.Material.Wood)
end

--- Canvas A-frame tent; cf at the ground centre, the opening facing −Z.
function Kit.tent(parent, cf: CFrame, color: Color3?, size: Vector3?)
	local m = Instance.new("Model")
	m.Name = "Tent"
	local s = size or Vector3.new(7, 5, 8)
	local c = color or Kit.Colors.Canvas
	-- A wedge's tall face is its +Z side: turn each half so the tall faces meet at the ridge.
	Kit.wedge(m, "Side", Vector3.new(s.Z, s.Y, s.X / 2), cf * CFrame.new(-s.X / 4, s.Y / 2, 0) * CFrame.Angles(0, math.pi / 2, 0), c, Enum.Material.Fabric)
	Kit.wedge(m, "Side", Vector3.new(s.Z, s.Y, s.X / 2), cf * CFrame.new(s.X / 4, s.Y / 2, 0) * CFrame.Angles(0, -math.pi / 2, 0), c, Enum.Material.Fabric)
	Kit.cyl(m, "Pole", s.Y + 1, 0.3, cf * CFrame.new(0, (s.Y + 1) / 2, -s.Z / 2 - 0.2), Kit.Colors.WoodDark, Enum.Material.Wood)
	m.Parent = parent
	return m
end

--- Open canopy on four poles (market stall / work tent). cf at ground centre.
function Kit.canopy(parent, cf: CFrame, size: Vector3, color: Color3, stripe: Color3?)
	local m = Instance.new("Model")
	m.Name = "Canopy"
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.cyl(m, "Pole", size.Y, 0.35, cf * CFrame.new(sx * (size.X / 2 - 0.3), size.Y / 2, sz * (size.Z / 2 - 0.3)), Kit.Colors.WoodDark, Enum.Material.Wood)
		end
	end
	local n = if stripe then 6 else 1
	for i = 0, n - 1 do
		local w = size.X / n
		Kit.part(m, "Roof", Vector3.new(w, 0.3, size.Z + 1),
			cf * CFrame.new(-size.X / 2 + w * (i + 0.5), size.Y + 0.4, 0) * CFrame.Angles(math.rad(8), 0, 0),
			if stripe and i % 2 == 1 then stripe else color, Enum.Material.Fabric, { CanCollide = false })
	end
	m.Parent = parent
	return m
end

--- A bone: rod with knobbed ends.
function Kit.bone(parent, a: Vector3, b: Vector3, d: number, color: Color3?)
	local c = color or Kit.Colors.Bone
	Kit.rod(parent, "Bone", a, b, d, c, Enum.Material.SmoothPlastic)
	Kit.ball(parent, "BoneEnd", d * 1.6, a, c, Enum.Material.SmoothPlastic)
	Kit.ball(parent, "BoneEnd", d * 1.6, b, c, Enum.Material.SmoothPlastic)
end

--- Dinosaur skeleton lying down / standing, built from bones. cf at the hips, facing −Z.
function Kit.skeleton(parent, cf: CFrame, scale: number, standing: boolean?, color: Color3?)
	local m = Instance.new("Model")
	m.Name = "Skeleton"
	local c = color or Kit.Colors.Bone
	local function w(x, y, z) return (cf * CFrame.new(x * scale, y * scale, z * scale)).Position end
	local hipY = if standing then 7 else 1.2
	-- spine: hips → neck, then tail
	local spine = {}
	for i = 0, 6 do
		table.insert(spine, w(0, hipY + math.sin(i / 6 * math.pi) * 0.8 + (if standing then i * 0.35 else 0), -i * 1.3))
	end
	for i = 1, #spine - 1 do
		Kit.bone(m, spine[i], spine[i + 1], 0.45 * scale, c)
	end
	local tail = { spine[1] }
	for i = 1, 6 do
		table.insert(tail, w(math.sin(i * 0.5) * 0.6, hipY - i * (if standing then 0.9 else 0.1), i * 1.6))
	end
	for i = 1, #tail - 1 do
		Kit.bone(m, tail[i], tail[i + 1], (0.4 - i * 0.04) * scale, c)
	end
	-- ribs
	for i = 2, 5 do
		local p = spine[i]
		for _, side in { -1, 1 } do
			local mid = p + (cf.RightVector * side * 1.3 + Vector3.new(0, -1.2, 0)) * scale
			local tip = p + (cf.RightVector * side * 0.9 + Vector3.new(0, -2.4, 0)) * scale
			Kit.rod(m, "Rib", p, mid, 0.25 * scale, c)
			Kit.rod(m, "Rib", mid, tip, 0.22 * scale, c)
		end
	end
	-- skull
	local neck = spine[#spine]
	local skullPos = neck + (cf.LookVector * 1.8 + Vector3.new(0, 0.6, 0)) * scale
	Kit.part(m, "Skull", Vector3.new(1.8, 1.6, 3.2) * scale, CFrame.lookAt(skullPos, skullPos + cf.LookVector), c)
	Kit.part(m, "Jaw", Vector3.new(1.4, 0.5, 2.8) * scale,
		CFrame.lookAt(skullPos, skullPos + cf.LookVector) * CFrame.new(0, -1 * scale, -0.2 * scale) * CFrame.Angles(math.rad(-12), 0, 0), c)
	Kit.part(m, "Eye", Vector3.new(0.5, 0.5, 0.5) * scale,
		CFrame.lookAt(skullPos, skullPos + cf.LookVector) * CFrame.new(0.7 * scale, 0.3 * scale, -0.4 * scale), Color3.fromRGB(30, 26, 24))
	Kit.part(m, "Eye", Vector3.new(0.5, 0.5, 0.5) * scale,
		CFrame.lookAt(skullPos, skullPos + cf.LookVector) * CFrame.new(-0.7 * scale, 0.3 * scale, -0.4 * scale), Color3.fromRGB(30, 26, 24))
	-- legs
	if standing then
		for _, side in { -1, 1 } do
			local hip = spine[1] + cf.RightVector * side * 1 * scale
			local knee = hip + (cf.LookVector * 1.5 + Vector3.new(0, -3.5, 0)) * scale
			local foot = Vector3.new(knee.X, cf.Position.Y + 0.3 * scale, knee.Z) - cf.LookVector * 1 * scale
			Kit.bone(m, hip, knee, 0.6 * scale, c)
			Kit.bone(m, knee, foot, 0.5 * scale, c)
			Kit.part(m, "Foot", Vector3.new(1, 0.4, 2) * scale, CFrame.lookAt(foot, foot + cf.LookVector) * CFrame.new(0, 0, -0.6 * scale), c)
			local shoulder = spine[5] + (cf.RightVector * side * 0.8 + Vector3.new(0, -0.8, 0)) * scale
			Kit.bone(m, shoulder, shoulder + (cf.LookVector * 0.8 + Vector3.new(0, -1.2, 0)) * scale, 0.2 * scale, c)
		end
	else
		for _, i in { 1, 5 } do
			for _, side in { -1, 1 } do
				local a = spine[i] + cf.RightVector * side * 1 * scale
				Kit.bone(m, a, a + (cf.RightVector * side * 2.5 + cf.LookVector * 0.6 + Vector3.new(0, -0.6, 0)) * scale, 0.35 * scale, c)
			end
		end
	end
	m.Parent = parent
	return m
end

--- Cactus: community model if available, else a procedural one. pos on the ground.
function Kit.cactus(parent, pos: Vector3, height: number, rng: Random)
	if Kit.asset("Cactus", parent, pos, height, rng) then
		return
	end
	local green, mat = Color3.fromRGB(70, 140, 70), Enum.Material.Grass
	Kit.cyl(parent, "Cactus", height, 1.1, CFrame.new(pos + Vector3.new(0, height / 2, 0)), green, mat)
	if rng:NextNumber() < 0.7 then
		Kit.cyl(parent, "CactusArm", 1.8, 0.7, CFrame.new(pos + Vector3.new(0.8, height * 0.6, 0)), green, mat)
		Kit.cyl(parent, "CactusArm", 1.4, 0.7, CFrame.new(pos + Vector3.new(-0.8, height * 0.45, 0)), green, mat)
	end
end

--- Big T-Rex skeleton (MapAssets.TRex: our own generated mesh, asset 71572964707790,
--- head towards −Z of cf; the old Toolbox skeleton was removed after 4 of its meshes
--- were moderated); false when not available.
function Kit.trex(parent, cf: CFrame, height: number, color: Color3?): boolean
	local m = Kit.asset("TRex", parent, cf.Position, height, nil, 0)
	if not m then
		return false
	end
	m:PivotTo(cf)
	if color then
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") then
				p.Color = color
			end
		end
	end
	return true
end

--- Volcano geometry shared by Terrain (rock) and Zones (glowing lava, smoke).
function Kit.volcano(): (Vector3, { { Vector3 } })
	local a4 = Kit.Zones.VolcanicRidgeSpot
	local v = math.sign(a4.X)
	local top = Vector3.new(a4.X + 50 * v, 40, a4.Z + 45)
	local flows = {}
	for _, f in { 0.3, -0.5, 0.9 } do
		local dir = Vector2.new(-v * math.sin(f + math.pi / 4), -math.cos(f + math.pi / 4))
		local pts = {}
		for s = 0, 5 do
			local p = Vector2.new(top.X, top.Z) + dir * (10 + s * 8)
			table.insert(pts, Vector3.new(p.X, 44 - s * 7, p.Y))
		end
		table.insert(flows, pts)
	end
	return top, flows
end

--- Wooden gate arch with a name board; cf at ground centre, the passage along Z.
function Kit.arch(parent, cf: CFrame, width: number, text: string, color: Color3?, material: Enum.Material?)
	local m = Instance.new("Model")
	m.Name = "Arch"
	local c = color or Kit.Colors.Wood
	local mat = material or Enum.Material.Wood
	for _, sx in { -1, 1 } do
		Kit.part(m, "Pillar", Vector3.new(1.4, 10, 1.4), cf * CFrame.new(sx * width / 2, 5, 0), c, mat)
	end
	Kit.part(m, "Lintel", Vector3.new(width + 3, 1.2, 1.8), cf * CFrame.new(0, 10.4, 0), c, mat)
	local board = Kit.part(m, "Board", Vector3.new(width - 1, 2.2, 0.4), cf * CFrame.new(0, 8.6, -0.5), Kit.Colors.WoodDark, Enum.Material.WoodPlanks)
	Kit.sign(board, Enum.NormalId.Front, text)
	local back = Kit.part(m, "BoardBack", Vector3.new(width - 1, 2.2, 0.4), cf * CFrame.new(0, 8.6, 0.5), Kit.Colors.WoodDark, Enum.Material.WoodPlanks)
	Kit.sign(back, Enum.NormalId.Back, text)
	m.Parent = parent
	return m
end

-------------------------------------------------------------------------
-- Placement helpers
-------------------------------------------------------------------------

local function distToSegment(p: Vector2, a: Vector2, b: Vector2): number
	local ab = b - a
	local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
	return (p - (a + ab * t)).Magnitude
end
Kit.distToSegment = distToSegment

--- True if (x, z) is clear of plots, lots, plaza, zones, paths, river and shop.
function Kit.isFree(x: number, z: number, margin: number?): boolean
	local m = margin or 3
	local p = Vector2.new(x, z)
	-- plot row (+ the road in front)
	if x > -120 - m and x < 120 + m and z > -79 - m and z < -12 + m then return false end
	for _, lot in Kit.Lots do
		if math.abs(x - lot.X) < 28 + m and math.abs(z - lot.Z) < 27 + m then return false end
	end
	if (p - Vector2.new(Kit.Plaza.X, Kit.Plaza.Z)).Magnitude < Kit.PlazaRadius + 6 + m then return false end
	for _, pos in Kit.Zones do
		if (p - Vector2.new(pos.X, pos.Z)).Magnitude < 30 + m then return false end
	end
	if math.abs(x - Kit.ShopCFrame.X) < 16 + m and math.abs(z - Kit.ShopCFrame.Z) < 16 + m then return false end
	if math.abs(x - Kit.MuseumCFrame.X) < 14 + m and math.abs(z - Kit.MuseumCFrame.Z) < 14 + m then return false end
	for _, path in Kit.Paths do
		if distToSegment(p, path.a, path.b) < path.w / 2 + 2 + m then return false end
	end
	for i = 1, #Kit.River - 1 do
		if distToSegment(p, Kit.River[i], Kit.River[i + 1]) < 9 + m then return false end
	end
	return true
end

return Kit
