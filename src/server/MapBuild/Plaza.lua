--!nocheck
--[[
	MapBuild.Plaza — central plaza (T-Rex skeleton statue), the Tool Shop & Fossil Buyer,
	a decorative museum, market stalls, lamps, bridges over the river and the two
	"coming soon" lots. Edit-time only; see Kit.lua for how to run it.

	The Tool Shop keeps what ShopService needs: tag "ToolShop", a "ShopPrompt" (E) and a
	"SellPrompt" (F) within SHOP_REACH (20 studs) of the model's pivot. With a tagged
	shop in the place, ShopService no longer builds its default one.
]]

local CollectionService = game:GetService("CollectionService")

local Kit = require(script.Parent.Kit)
local C = Kit.Colors
local Mat = Enum.Material

local Plaza = {}

local function prompt(parent: BasePart, name: string, action: string, object: string, key: Enum.KeyCode, pad: Enum.KeyCode)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = action
	p.ObjectText = object
	p.KeyboardKeyCode = key
	p.GamepadKeyCode = pad
	p.HoldDuration = 0
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.Parent = parent
	return p
end

--- Simple house: stone base, plank walls, gable roof. cf at ground centre, front −Z.
local function house(m: Instance, cf: CFrame, w: number, d: number, h: number, wall: Color3, roof: Color3)
	Kit.part(m, "Foundation", Vector3.new(w + 1, 1, d + 1), cf * CFrame.new(0, 0.5, 0), C.StoneDark, Mat.Cobblestone)
	Kit.part(m, "BackWall", Vector3.new(w, h, 0.8), cf * CFrame.new(0, 1 + h / 2, d / 2 - 0.4), wall, Mat.WoodPlanks)
	for _, sx in { -1, 1 } do
		Kit.part(m, "SideWall", Vector3.new(0.8, h, d), cf * CFrame.new(sx * (w / 2 - 0.4), 1 + h / 2, 0), wall, Mat.WoodPlanks)
		Kit.part(m, "Gable", Vector3.new(0.8, 4, d), cf * CFrame.new(sx * (w / 2 - 0.4), 1 + h + 2, 0), wall, Mat.WoodPlanks)
		Kit.part(m, "CornerBeam", Vector3.new(1.2, h + 1, 1.2), cf * CFrame.new(sx * w / 2, 1 + h / 2, -d / 2), C.WoodDark, Mat.Wood)
		Kit.part(m, "CornerBeam", Vector3.new(1.2, h + 1, 1.2), cf * CFrame.new(sx * w / 2, 1 + h / 2, d / 2), C.WoodDark, Mat.Wood)
	end
	-- front wall: door gap in the middle, windows either side
	for _, sx in { -1, 1 } do
		Kit.part(m, "FrontWall", Vector3.new(w / 2 - 2.5, h, 0.8), cf * CFrame.new(sx * (w / 4 + 1.25), 1 + h / 2, -d / 2 + 0.4), wall, Mat.WoodPlanks)
		Kit.part(m, "Window", Vector3.new(4, 3, 0.3), cf * CFrame.new(sx * (w / 4 + 1.25), 1 + h * 0.55, -d / 2 - 0.1),
			Color3.fromRGB(160, 210, 230), Mat.Glass, { Transparency = 0.35 })
		Kit.part(m, "WindowFrame", Vector3.new(4.6, 0.4, 0.5), cf * CFrame.new(sx * (w / 4 + 1.25), 1 + h * 0.55 - 1.7, -d / 2 - 0.2), C.WoodDark, Mat.Wood)
	end
	Kit.part(m, "DoorTop", Vector3.new(5, h - 7, 0.8), cf * CFrame.new(0, 1 + 7 + (h - 7) / 2, -d / 2 + 0.4), wall, Mat.WoodPlanks)
	Kit.part(m, "Door", Vector3.new(4.4, 7, 0.3), cf * CFrame.new(0, 4.5, -d / 2 + 0.6), C.WoodDark, Mat.WoodPlanks)
	Kit.part(m, "Floor", Vector3.new(w - 1, 0.3, d - 1), cf * CFrame.new(0, 1.15, 0), C.WoodLight, Mat.WoodPlanks)
	-- gable roof (ridge along X)
	Kit.wedge(m, "Roof", Vector3.new(w + 2.4, 4.4, d / 2 + 1.4), cf * CFrame.new(0, 1 + h + 2.2, -d / 4 - 0.7), roof, Mat.Slate)
	Kit.wedge(m, "Roof", Vector3.new(w + 2.4, 4.4, d / 2 + 1.4), cf * CFrame.new(0, 1 + h + 2.2, d / 4 + 0.7) * CFrame.Angles(0, math.pi, 0), roof, Mat.Slate)
	Kit.part(m, "Ridge", Vector3.new(w + 2.6, 0.6, 0.8), cf * CFrame.new(0, 1 + h + 4.4, 0), C.WoodDark, Mat.Wood)
	Kit.part(m, "Chimney", Vector3.new(2, 5, 2), cf * CFrame.new(w / 2 - 3, 1 + h + 4, d / 4), C.StoneDark, Mat.Cobblestone)
end

local function buildShop(): Model
	local old = workspace:FindFirstChild("ToolShop")
	if old then old:Destroy() end

	local m = Instance.new("Model")
	m.Name = "ToolShop"
	local cf = Kit.ShopCFrame
	local w, d, h = 22, 12, 10
	local body = cf * CFrame.new(0, 0, 4) -- building behind the porch
	house(m, body, w, d, h, C.Wood, Color3.fromRGB(150, 60, 45))

	-- Porch: deck, posts, striped awning
	Kit.part(m, "Porch", Vector3.new(w + 1, 0.8, 8), cf * CFrame.new(0, 0.4, -6), C.WoodLight, Mat.WoodPlanks)
	for _, x in { -w / 2, -w / 6, w / 6, w / 2 } do
		Kit.cyl(m, "PorchPost", 8, 0.8, cf * CFrame.new(x, 4.6, -9.5), C.WoodDark, Mat.Wood)
	end
	for i = 0, 7 do
		local sw = (w + 2) / 8
		Kit.part(m, "Awning", Vector3.new(sw, 0.3, 9), cf * CFrame.new(-(w + 2) / 2 + sw * (i + 0.5), 9.2, -6) * CFrame.Angles(math.rad(-10), 0, 0),
			if i % 2 == 0 then Color3.fromRGB(196, 58, 50) else Color3.fromRGB(245, 238, 222), Mat.Fabric)
	end

	-- Tool counter (E) — left, and Fossil Buyer counter (F) — right
	local function counter(x: number, label: string, labelColor: Color3)
		Kit.part(m, "Counter", Vector3.new(8, 3, 1.6), cf * CFrame.new(x, 2.3, -8.2), C.Wood, Mat.WoodPlanks)
		local top = Kit.part(m, "CounterTop", Vector3.new(8.6, 0.3, 2.2), cf * CFrame.new(x, 3.95, -8.2), C.WoodLight, Mat.Wood)
		local board = Kit.part(m, "CounterSign", Vector3.new(6.5, 1.3, 0.2), cf * CFrame.new(x, 2.4, -9.1), Color3.fromRGB(40, 32, 26), Mat.Wood, { CanCollide = false })
		Kit.sign(board, Enum.NormalId.Front, label, labelColor, nil, true)
		return top
	end
	local toolTop = counter(-5.5, "TOOLS", C.Gold)
	toolTop.Name = "ToolCounterTop"
	prompt(toolTop, "ShopPrompt", "Browse Tools", "Tool Shop", Enum.KeyCode.E, Enum.KeyCode.ButtonX)
	local sellTop = counter(5.5, "WE BUY FOSSILS", Color3.fromRGB(120, 230, 130))
	sellTop.Name = "SellCounterTop"
	prompt(sellTop, "SellPrompt", "Sell Fossils", "Fossil Buyer", Enum.KeyCode.F, Enum.KeyCode.ButtonY)

	-- Wares on the counters: shovels and brushes, a fossil skull to sell
	for i, col in { Color3.fromRGB(130, 130, 130), Color3.fromRGB(205, 210, 220), C.Gold } do
		local x = -8 + i * 1.4
		Kit.part(m, "ShovelHandle", Vector3.new(0.25, 3, 0.25), cf * CFrame.new(x, 5.6, -7.6) * CFrame.Angles(0, 0, math.rad(8)), C.WoodDark, Mat.Wood, { CanCollide = false })
		Kit.part(m, "ShovelBlade", Vector3.new(0.9, 1.2, 0.15), cf * CFrame.new(x - 0.15, 4.5, -7.6), col, Mat.Metal, { CanCollide = false })
	end
	Kit.part(m, "Fossil", Vector3.new(1.6, 1.2, 2.4), cf * CFrame.new(6.5, 4.7, -8.2) * CFrame.Angles(0, math.rad(30), 0), C.Bone, Mat.Slate, { CanCollide = false })
	Kit.part(m, "Fossil", Vector3.new(0.6, 0.6, 2), cf * CFrame.new(3.8, 4.4, -8.2) * CFrame.Angles(0, math.rad(-20), math.rad(90)), C.Bone, Mat.Slate, { CanCollide = false })

	-- Glowing sign over the awning
	local sign = Kit.part(m, "Sign", Vector3.new(18, 3.4, 0.6), cf * CFrame.new(0, 12.6, -2.3), Color3.fromRGB(40, 30, 24), Mat.Wood)
	Kit.part(m, "SignTrim", Vector3.new(18.8, 4.2, 0.3), cf * CFrame.new(0, 12.6, -2.05), C.Gold, Mat.Neon)
	local gui = Kit.sign(sign, Enum.NormalId.Front, "TOOL SHOP & FOSSIL BUYER", C.Gold, nil, true)
	gui.PixelsPerStud = 50

	-- Lanterns on the outer posts, props around
	for _, x in { -w / 2, w / 2 } do
		local lantern = Kit.part(m, "Lantern", Vector3.new(0.9, 1.2, 0.9), cf * CFrame.new(x, 7.2, -10.3), Color3.fromRGB(255, 200, 120), Mat.Neon, { CanCollide = false })
		Kit.light(lantern, Color3.fromRGB(255, 190, 120), 16, 1.2)
	end
	Kit.crate(m, cf * CFrame.new(-w / 2 - 2.5, 0, -6))
	Kit.crate(m, cf * CFrame.new(-w / 2 - 2.5, 2.5, -6) * CFrame.Angles(0, 0.4, 0), 2)
	Kit.barrel(m, (cf * CFrame.new(w / 2 + 2.5, 0, -5)).Position)
	Kit.barrel(m, (cf * CFrame.new(w / 2 + 2.5, 0, -2)).Position)
	-- Pickaxe rack on the side wall
	for i = 0, 2 do
		Kit.part(m, "RackTool", Vector3.new(0.3, 4, 0.3), cf * CFrame.new(w / 2 + 0.7, 3, 2 + i * 1.5) * CFrame.Angles(0, 0, math.rad(-12)), C.WoodDark, Mat.Wood, { CanCollide = false })
	end

	m.WorldPivot = cf
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(m, "ToolShop")
	m.Parent = workspace
	return m
end

local function buildMuseum(parent: Instance)
	local m = Instance.new("Model")
	m.Name = "FossilMuseum"
	local cf = Kit.MuseumCFrame
	house(m, cf, 18, 14, 9, Color3.fromRGB(214, 196, 160), Color3.fromRGB(60, 110, 150))
	-- columns and steps
	for _, x in { -7, -2.5, 2.5, 7 } do
		Kit.cyl(m, "Column", 9, 1.2, cf * CFrame.new(x, 5.5, -8.5), Color3.fromRGB(236, 230, 214), Mat.Marble)
	end
	Kit.part(m, "Portico", Vector3.new(19, 1, 4), cf * CFrame.new(0, 10.5, -8.5), Color3.fromRGB(236, 230, 214), Mat.Marble)
	Kit.part(m, "Step", Vector3.new(18, 0.6, 3), cf * CFrame.new(0, 0.3, -9.5), C.Stone, Mat.Slate)
	local sign = Kit.part(m, "Sign", Vector3.new(12, 2.2, 0.4), cf * CFrame.new(0, 12.2, -9), Color3.fromRGB(40, 60, 80), Mat.Wood)
	Kit.sign(sign, Enum.NormalId.Front, "FOSSIL MUSEUM", Color3.fromRGB(220, 240, 255), nil, true)
	-- a small skeleton on display out front
	Kit.skeleton(m, cf * CFrame.new(0, 0.2, -16) * CFrame.Angles(0, math.pi / 2, 0), 0.45, false)
	m.WorldPivot = cf
	m.Parent = parent
end

local function buildStatue(parent: Instance)
	local m = Instance.new("Model")
	m.Name = "TRexStatue"
	local base = CFrame.new(Kit.Plaza)
	Kit.cyl(m, "Pedestal", 1.2, 15, base * CFrame.new(0, 0.6, 0), C.StoneDark, Mat.Cobblestone)
	Kit.cyl(m, "Pedestal", 1.6, 12, base * CFrame.new(0, 2, 0), C.Stone, Mat.Slate)
	Kit.cyl(m, "Pedestal", 1.4, 10, base * CFrame.new(0, 3.5, 0), Color3.fromRGB(190, 184, 172), Mat.Marble)
	Kit.cyl(m, "Moss", 0.2, 10.4, base * CFrame.new(0, 4.25, 0), C.Leaf, Mat.Grass)
	local plaque = Kit.part(m, "Plaque", Vector3.new(6, 1.6, 0.3), base * CFrame.new(0, 2.1, -6.05), Color3.fromRGB(150, 110, 50), Mat.Metal)
	Kit.sign(plaque, Enum.NormalId.Front, "T-REX · KING OF FOSSIL ISLAND", Color3.fromRGB(255, 230, 160))
	-- standing skeleton, facing the plots (−Z)
	if not Kit.trex(m, base * CFrame.new(0, 4.3, 0), 9, Color3.fromRGB(226, 212, 180)) then
		Kit.skeleton(m, base * CFrame.new(0, 4.3, 1.5), 1.25, true)
	end
	-- spotlights
	for _, a in { 45, 135, 225, 315 } do
		local r = math.rad(a)
		local spot = Kit.part(m, "Spotlight", Vector3.new(0.8, 0.5, 0.8), base * CFrame.new(math.cos(r) * 6.6, 1.45, math.sin(r) * 6.6), C.Gold, Mat.Neon, { CanCollide = false })
		local light = Instance.new("SpotLight")
		light.Angle = 50
		light.Range = 22
		light.Brightness = 1.4
		light.Face = Enum.NormalId.Top
		light.Color = Color3.fromRGB(255, 225, 170)
		light.Parent = spot
	end
	m.Parent = parent
end

local function buildStall(parent: Instance, cf: CFrame, stripe: Color3, goods: Color3)
	local m = Instance.new("Model")
	m.Name = "MarketStall"
	Kit.part(m, "Table", Vector3.new(7, 2.6, 3), cf * CFrame.new(0, 1.3, 0), C.Wood, Mat.WoodPlanks)
	Kit.canopy(m, cf * CFrame.new(0, 0, 0.5), Vector3.new(8, 6, 5), Color3.fromRGB(245, 238, 222), stripe)
	for i = -2, 2 do
		Kit.ball(m, "Goods", 0.9, (cf * CFrame.new(i * 1.2, 3, 0)).Position, goods:Lerp(Color3.new(1, 1, 1), (i + 2) * 0.05), Mat.SmoothPlastic, { CanCollide = false })
	end
	Kit.crate(m, cf * CFrame.new(4.6, 0, 1.4), 1.8)
	m.Parent = parent
end

--- Wooden footbridge along `dir` (flat, with rails) centred at `pos`.
local function bridge(parent: Instance, pos: Vector3, yaw: number, length: number, width: number)
	local m = Instance.new("Model")
	m.Name = "Bridge"
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	local n = math.floor(length / 1.2)
	for i = 0, n - 1 do
		local t = (i + 0.5) / n
		local z = -length / 2 + t * length
		local y = 0.6 + math.sin(t * math.pi) * 1.4
		Kit.part(m, "Plank", Vector3.new(width, 0.4, 1.1), cf * CFrame.new(0, y, z), if i % 2 == 0 then C.WoodLight else C.Wood, Mat.WoodPlanks)
	end
	for _, sx in { -1, 1 } do
		local pts = {}
		for i = 0, 4 do
			local t = i / 4
			local p = (cf * CFrame.new(sx * (width / 2 + 0.2), 0.6 + math.sin(t * math.pi) * 1.4, -length / 2 + t * length)).Position
			table.insert(pts, p)
			Kit.part(m, "Post", Vector3.new(0.5, 3, 0.5), CFrame.new(p + Vector3.new(0, 1.3, 0)), C.WoodDark, Mat.Wood)
		end
		for i = 1, #pts - 1 do
			Kit.beam(m, "Rail", pts[i] + Vector3.new(0, 2.6, 0), pts[i + 1] + Vector3.new(0, 2.6, 0), 0.35, 0.35, C.WoodDark, Mat.Wood)
		end
	end
	m.Parent = parent
end

local function buildLot(parent: Instance, center: Vector3, facing: number)
	local m = Instance.new("Model")
	m.Name = "ComingSoonLot"
	local hx, hz = 25, 24
	local corners = {
		center + Vector3.new(-hx, 0, -hz), center + Vector3.new(hx, 0, -hz),
		center + Vector3.new(hx, 0, hz), center + Vector3.new(-hx, 0, hz),
	}
	-- fence on all sides but the one facing the plaza (gate gap there)
	for i = 1, 4 do
		local a, b = corners[i], corners[i % 4 + 1]
		local mid = (a + b) / 2
		local towardsPlaza = (mid - center).Unit:Dot(Vector3.new(facing, 0, 0)) > 0.9
		if towardsPlaza then
			Kit.fence(m, a, a:Lerp(b, 0.4))
			Kit.fence(m, a:Lerp(b, 0.6), b)
		else
			Kit.fence(m, a, b)
		end
	end
	local gate = center + Vector3.new(facing * (hx + 1), 0, 0)
	local post = Kit.part(m, "SignPost", Vector3.new(0.6, 7, 0.6), CFrame.new(gate + Vector3.new(0, 3.5, 8)), C.WoodDark, Mat.Wood)
	local board = Kit.part(m, "SignBoard", Vector3.new(0.4, 3, 9), CFrame.new(gate + Vector3.new(0, 6.5, 8)), C.Wood, Mat.WoodPlanks)
	Kit.sign(board, if facing > 0 then Enum.NormalId.Right else Enum.NormalId.Left, "COMING SOON", C.Gold)
	-- construction bits
	local rng = Random.new(math.floor(center.X))
	for i = 1, 4 do
		Kit.crate(m, CFrame.new(center + Vector3.new(rng:NextNumber(-15, 15), 0, rng:NextNumber(-15, 15))) * CFrame.Angles(0, rng:NextNumber(0, 3), 0), rng:NextNumber(2, 3))
	end
	for i = 1, 5 do
		local p = center + Vector3.new(facing * (hx - 4), 0, -10 + i * 4)
		Kit.part(m, "Cone", Vector3.new(1, 1.6, 1), CFrame.new(p + Vector3.new(0, 0.8, 0)), Color3.fromRGB(255, 130, 40), Mat.SmoothPlastic)
	end
	Kit.part(m, "PlankPile", Vector3.new(6, 1, 3), CFrame.new(center + Vector3.new(-6, 0.5, 10)), C.WoodLight, Mat.WoodPlanks)
	m.Parent = parent
end

function Plaza.build()
	local map = Kit.folder(workspace, "Map")
	-- The old flat dressing (loose parts directly in Map) is replaced by the new map
	for _, c in map:GetChildren() do
		if c:IsA("BasePart") then c:Destroy() end
	end
	local folder = Kit.fresh(map, "Plaza")

	buildShop()
	buildMuseum(folder)
	buildStatue(folder)
	task.wait()

	-- Lamps on the plaza rim (between the path openings), benches facing the statue
	for k = 0, 7 do
		local a = math.rad(22.5 + k * 45)
		Kit.lamp(folder, Kit.Plaza + Vector3.new(math.cos(a) * 21, 0, math.sin(a) * 21))
	end
	for _, deg in { 45, 135, 225, 315 } do
		local a = math.rad(deg)
		local p = Kit.Plaza + Vector3.new(math.cos(a) * 14, 0, math.sin(a) * 14)
		Kit.bench(folder, CFrame.lookAt(p, Kit.Plaza) * CFrame.Angles(0, math.pi, 0))
		-- planter behind each bench
		local q = Kit.Plaza + Vector3.new(math.cos(a) * 18, 0, math.sin(a) * 18)
		Kit.cyl(folder, "Planter", 1.4, 4.5, CFrame.new(q + Vector3.new(0, 0.7, 0)), C.StoneDark, Mat.Cobblestone)
		Kit.bush(folder, q + Vector3.new(0, 1, 0), 0.9, Random.new(deg))
	end

	-- Market stalls at the south side of the plaza, facing the statue
	buildStall(folder, CFrame.new(-13, 0, -7) * CFrame.Angles(0, math.rad(-25), 0), Color3.fromRGB(60, 120, 200), Color3.fromRGB(230, 80, 60))
	buildStall(folder, CFrame.new(13, 0, -7) * CFrame.Angles(0, math.rad(25), 0), Color3.fromRGB(230, 170, 40), Color3.fromRGB(240, 200, 60))
	buildStall(folder, CFrame.new(-20, 0, 24) * CFrame.Angles(0, math.rad(-130), 0), Color3.fromRGB(80, 170, 90), Color3.fromRGB(150, 90, 200))
	buildStall(folder, CFrame.new(20, 0, 24) * CFrame.Angles(0, math.rad(130), 0), Color3.fromRGB(200, 60, 60), Color3.fromRGB(110, 200, 120))
	task.wait()

	-- Bridges where paths cross the river
	local bridges = Kit.fresh(map, "Bridges")
	for _, path in Kit.Paths do
		for i = 1, #Kit.River - 1 do
			local a, b, c, d = path.a, path.b, Kit.River[i], Kit.River[i + 1]
			-- segment intersection
			local r, s = b - a, d - c
			local den = r.X * s.Y - r.Y * s.X
			if math.abs(den) > 1e-6 then
				local t = ((c - a).X * s.Y - (c - a).Y * s.X) / den
				local u = ((c - a).X * r.Y - (c - a).Y * r.X) / den
				if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
					local hit = a + r * t
					bridge(bridges, Vector3.new(hit.X, 0, hit.Y), math.atan2(r.X, r.Y), 22, path.w)
				end
			end
		end
	end
	-- the road along the plots ends at the river: a bridge out to the coast there too
	bridge(bridges, Vector3.new(130, 0, Kit.RoadZ), math.pi / 2, 22, 8)

	-- Coming-soon lots
	local lots = Kit.fresh(map, "Lots")
	for _, lot in Kit.Lots do
		buildLot(lots, lot, if lot.X < 0 then 1 else -1)
	end

	-- Spawn on the south side of the plaza, out of the statue's way
	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn then
		spawn.Position = Vector3.new(0, 0.6, -8)
		spawn.Size = Vector3.new(6, 1, 6)
		spawn.Material = Mat.Slate
		spawn.Color = Color3.fromRGB(120, 116, 110)
		local decal = spawn:FindFirstChildOfClass("Decal")
		if decal then decal.Transparency = 0.6 end
	end

	print("[MapBuild] Plaza built.")
end

return Plaza
