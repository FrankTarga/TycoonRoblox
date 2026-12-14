--!strict
--[[
	DinoTraderService
	The Dino Trader: a striped market tent next to the leaderboards where a merchant buys
	hatched dinosaurs from the player's backpack (not the caged ones; those are sold in
	the Cage Manager).

	- Built at server start into Workspace.DinoTrader (nothing is saved in the map). Its
	  spot is the marker Workspace.DinoTraderSpot (a translucent box the size of the deck,
	  moved by hand in Studio: the tent stands on its bottom face and the counter looks
	  out of its front face; removed at runtime), else DEFAULT_CFRAME.
	- The merchant model is ReplicatedStorage.Assets.Npcs.DINO_TRADER (pivot at the feet,
	  facing -Z), standing behind the counter. Missing → the tent works without him.
	- ProximityPrompt "DinoSellPrompt" (F) on the counter opens the window on the client
	  (DinoTraderController): tabs Sell and Delivery (DeliveryService).
	- RemoteFunction SellDinosaurs({ itemUID }) → { Success, Message, Money, Earned }.
	  Only next to the tent; only Dinosaur items in the inventory; a carried one is put
	  down first. Price = ItemUtils.getDinosaurSellPrice (same as the Cage Manager).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local DinoTraderService = {}

local MODEL_NAME = "DinoTrader"
local MARKER_NAME = "DinoTraderSpot"
local PROMPT_NAME = "DinoSellPrompt"
local REACH = 20 -- studs from the tent's pivot where selling is allowed
local MAX_BATCH = 200

-- East of the plaza, right of the leaderboards; the counter faces the plots road (-Z).
local DEFAULT_CFRAME = CFrame.new(30, 0, 14)

local WOOD = Color3.fromRGB(120, 82, 52)
local WOOD_LIGHT = Color3.fromRGB(176, 132, 88)
local CLOTH_A = Color3.fromRGB(70, 170, 90)   -- green stripes
local CLOTH_B = Color3.fromRGB(250, 236, 200) -- cream stripes

local DataService = nil
local InventoryService = nil
local CarryingService = nil

local tentPivot: CFrame? = nil

-------------------------------------------------------------------------
-- TENT
-------------------------------------------------------------------------

local function part(parent: Instance, base: CFrame, name: string, size: Vector3, localCf: CFrame, color: Color3,
	material: Enum.Material, collide: boolean?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = base * localCf
	p.Color = color
	p.Material = material
	p.CanCollide = if collide == nil then true else collide
	if shape then p.Shape = shape end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function signText(board: BasePart, face: Enum.NormalId, title: string, subtitle: string)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Parent = board
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 0.62)
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(255, 210, 90)
	t.Text = title
	t.Parent = gui
	local s = Instance.new("TextLabel")
	s.BackgroundTransparency = 1
	s.Position = UDim2.fromScale(0, 0.6)
	s.Size = UDim2.fromScale(1, 0.34)
	s.Font = Enum.Font.GothamBold
	s.TextScaled = true
	s.TextColor3 = Color3.fromRGB(245, 240, 225)
	s.Text = subtitle
	s.Parent = gui
end

--- Builds the tent at `base` (local -Z = the open front with the counter).
local function buildTent(base: CFrame): Model
	local tent = Instance.new("Model")
	tent.Name = MODEL_NAME

	-- wooden deck
	part(tent, base, "Deck", Vector3.new(14, 0.4, 11), CFrame.new(0, 0.2, 0), WOOD_LIGHT, Enum.Material.WoodPlanks)

	-- four poles
	for _, x in { -6.4, 6.4 } do
		for _, z in { -4.9, 4.9 } do
			part(tent, base, "Pole", Vector3.new(0.5, 9, 0.5), CFrame.new(x, 4.9, z), WOOD, Enum.Material.Wood)
		end
	end

	-- striped pitched canopy: two sloped halves made of alternating strips
	local strips = 7
	local width = 14.6 / strips
	for side = -1, 1, 2 do
		for i = 0, strips - 1 do
			local color = if i % 2 == 0 then CLOTH_A else CLOTH_B
			local x = -7.3 + width * (i + 0.5)
			local slope = CFrame.new(x, 10.4, side * 3) * CFrame.Angles(side * math.rad(28), 0, 0)
			part(tent, base, "Canopy", Vector3.new(width, 0.3, 6.9), slope, color, Enum.Material.Fabric, false)
		end
	end
	-- scalloped front valance
	for i = 0, strips - 1 do
		local color = if i % 2 == 0 then CLOTH_B else CLOTH_A
		part(tent, base, "Valance", Vector3.new(width, 1.1, 0.25), CFrame.new(-7.3 + width * (i + 0.5), 8.4, -6.2), color, Enum.Material.Fabric, false)
	end
	-- back cloth wall
	part(tent, base, "BackCloth", Vector3.new(13, 8, 0.25), CFrame.new(0, 4.6, 5.1), CLOTH_B, Enum.Material.Fabric)

	-- counter with the prompt on top
	part(tent, base, "Counter", Vector3.new(10, 3, 1.6), CFrame.new(0, 1.9, -3.4), WOOD, Enum.Material.WoodPlanks)
	local top = part(tent, base, "CounterTop", Vector3.new(10.6, 0.3, 2), CFrame.new(0, 3.55, -3.4), WOOD_LIGHT, Enum.Material.Wood)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Open Shop"
	prompt.ObjectText = "Dino Trader"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = top

	-- coin pile and a scale on the counter
	for i, offset in { Vector3.new(-3.4, 0, 0), Vector3.new(-2.9, 0, 0.4), Vector3.new(-3.1, 0.25, 0.15) } do
		part(tent, base, "Coins" .. i, Vector3.new(0.25, 0.9, 0.9), CFrame.new(Vector3.new(0, 3.85, -3.4) + offset) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 205, 60), Enum.Material.Metal, false, Enum.PartType.Cylinder)
	end
	part(tent, base, "Crate", Vector3.new(2, 2, 2), CFrame.new(5.2, 1.4, 3.2) * CFrame.Angles(0, math.rad(15), 0), WOOD, Enum.Material.WoodPlanks)
	part(tent, base, "Crate", Vector3.new(1.6, 1.6, 1.6), CFrame.new(5.0, 3.2, 3.3) * CFrame.Angles(0, math.rad(-10), 0), WOOD_LIGHT, Enum.Material.WoodPlanks)

	-- "WE BUY DINOSAURS" boards: on the counter front and above the valance
	local board = part(tent, base, "SellBoard", Vector3.new(6, 1.6, 0.2), CFrame.new(0, 2, -4.3), Color3.fromRGB(40, 32, 26), Enum.Material.Wood, false)
	signText(board, Enum.NormalId.Front, "WE BUY DINOSAURS", "Hatched dinos for cash")
	-- big sign standing on the canopy ridge (y ≈ 12)
	local sign = part(tent, base, "Sign", Vector3.new(8, 2.4, 0.3), CFrame.new(0, 13.3, 0), Color3.fromRGB(40, 32, 26), Enum.Material.Wood, false)
	signText(sign, Enum.NormalId.Front, "DINO TRADER", "Sell your dinosaurs")

	-- a little dinosaur on display beside the tent (left of the counter, clear of the poles)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local dinos = assets and assets:FindFirstChild("Dinosaurs")
	local display = dinos and dinos:FindFirstChild("TREX")
	if display and display:IsA("Model") then
		local d = display:Clone()
		d.Name = "DisplayDino"
		for _, x in d:GetDescendants() do
			if x:IsA("BasePart") then
				x.Anchored = true
				x.CanCollide = false
				x.CanQuery = false
			end
		end
		-- relative to its size (imported models carry their own scale factor), ~3.3 studs long
		local _, dsize = d:GetBoundingBox()
		local longest = math.max(dsize.X, dsize.Z)
		if longest > 0 then
			d:ScaleTo(d:GetScale() * 3.3 / longest)
		end
		d:PivotTo(base * CFrame.new(-8.8, 0, -3) * CFrame.Angles(0, math.rad(20), 0))
		d.Parent = tent
	end

	-- the merchant, behind the counter
	local npcs = assets and assets:FindFirstChild("Npcs")
	local merchant = npcs and npcs:FindFirstChild("DINO_TRADER")
	if merchant and merchant:IsA("Model") then
		local m = merchant:Clone()
		m.Name = "Merchant"
		for _, x in m:GetDescendants() do
			if x:IsA("BasePart") then
				x.Anchored = true
				x.CanCollide = false
				x.CanQuery = false
			end
		end
		m:PivotTo(base * CFrame.new(0, 0.4, -0.6)) -- just behind the counter, not through it
		m.Parent = tent
	end

	tent.WorldPivot = base
	tent.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	return tent
end

-------------------------------------------------------------------------
-- SELLING
-------------------------------------------------------------------------

function DinoTraderService.isNear(position: Vector3): boolean
	return tentPivot ~= nil and (tentPivot.Position - position).Magnitude <= REACH
end

--- True if the player stands at the tent. Callers without a Player (tests) count as there.
local function atTent(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	if not player then return true end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and DinoTraderService.isNear(root.Position)
end

--- Sells hatched dinosaurs from the inventory. Anything else is skipped and kept.
--- Returns success, message, money earned.
function DinoTraderService.sell(userId: number, itemUIDs: { string }): (boolean, string, number)
	if not atTent(userId) then
		return false, "Visit the Dino Trader to sell dinosaurs", 0
	end
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Data not loaded", 0 end

	local earned, sold = 0, 0
	for _, uid in itemUIDs do
		local item = InventoryService.getItem(userId, uid)
		if item and item.ItemType == "Dinosaur" and not ItemUtils.isBoss(item) then
			if CarryingService.getCarriedUID(userId) == uid then
				CarryingService.clearCarriedItem(userId)
			end
			local price = ItemUtils.getDinosaurSellPrice(item)
			-- remove first: the money is paid only for an item really taken
			if InventoryService.removeItem(userId, uid) then
				data.Money += price
				data.Statistics.TotalMoneyEarned += price
				earned += price
				sold += 1
			end
		end
	end
	if sold == 0 then
		return false, "No dinosaurs to sell", 0
	end
	local player = Players:GetPlayerByUserId(userId)
	local events = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local moneyRemote = events and events:FindFirstChild("MoneyUpdated") :: RemoteEvent?
	if player and moneyRemote then
		moneyRemote:FireClient(player, data.Money)
	end
	return true, string.format("Sold %d dinosaur%s for %s", sold, if sold == 1 then "" else "s", ItemUtils.formatMoney(earned)), earned
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function DinoTraderService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)

	local old = workspace:FindFirstChild(MODEL_NAME)
	if old then old:Destroy() end -- never two tents (e.g. one left in the map)

	local base = DEFAULT_CFRAME
	local marker = workspace:FindFirstChild(MARKER_NAME)
	if marker and marker:IsA("BasePart") then
		local look = marker.CFrame.LookVector * Vector3.new(1, 0, 1)
		-- the tent stands on the marker's bottom face
		local pos = Vector3.new(marker.Position.X, marker.Position.Y - marker.Size.Y / 2, marker.Position.Z)
		-- the tent's front is local -Z (its LookVector): turn it to look where the marker looks
		base = if look.Magnitude > 1e-3 then CFrame.lookAt(pos, pos + look.Unit) else CFrame.new(pos)
		marker:Destroy()
	end
	tentPivot = base
	buildTent(base).Parent = workspace

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local remote = functions and functions:WaitForChild("SellDinosaurs", 5) :: RemoteFunction?
	if remote then
		remote.OnServerInvoke = function(player: Player, itemUIDs: any)
			local uids: { string } = {}
			if typeof(itemUIDs) == "table" and #itemUIDs <= MAX_BATCH then
				for _, uid in itemUIDs do
					if typeof(uid) == "string" then table.insert(uids, uid) end
				end
			end
			local ok, message, earned = false, "Invalid request", 0
			if #uids > 0 then
				ok, message, earned = DinoTraderService.sell(player.UserId, uids)
			end
			local data = DataService.getPlayerData(player.UserId)
			return { Success = ok, Message = message, Money = if data then data.Money else nil, Earned = earned }
		end
	end
	print("[DinoTraderService] Initialized.")
end

return DinoTraderService
