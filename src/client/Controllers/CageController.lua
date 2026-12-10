--!strict
--[[
	CageController
	Client-side controller for dinosaur cages and passive income collection.

	Handles:
	  1. CagePlacementPrompt: Validates carried dinosaur and fires RequestPlaceDinosaur.
	     Eggs: a click on the player's own cage floor while holding one fires
	     RequestPlaceEgg(cage, point); a ring on the floor shows the spot.
	  2. CageCollectPrompt: Fires RequestCollectIncome.
	  3. Listens to CageUpdated and MoneyUpdated events to provide player feedback.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)

local CageController = {}

local player = Players.LocalPlayer
local CarryController = nil

local requestPlaceDinosaurRemote: RemoteEvent? = nil
local requestCollectIncomeRemote: RemoteEvent? = nil
local cageUpdatedRemote: RemoteEvent? = nil
local moneyUpdatedRemote: RemoteEvent? = nil

local pendingRequest = false
local HUDController = nil

local LIMIT_MESSAGE = CageConfig.LimitMessage
local DANGER = Color3.fromRGB(255, 90, 80)

--- Failures (e.g. "Cage limit reached") show as a red toast; successes only in the log.
local function showCageFeedback(success: boolean, msg: string)
	local prefix = if success then "[Cage OK]" else "[Cage INFO]"
	print(string.format("%s %s", prefix, msg))
	if not success and HUDController and HUDController.notify then
		HUDController.notify(msg, DANGER)
	end
end

--- True when the server says the cage is at (or over) its capacity. The server checks
--- again (CageService.placeDinosaur); this only answers without a round trip.
local function cageIsFull(): boolean
	local count = player:GetAttribute("CageCount")
	local capacity = player:GetAttribute("CageCapacity")
	return typeof(count) == "number" and typeof(capacity) == "number" and count >= capacity
end

local function onPromptTriggered(prompt: ProximityPrompt, triggeredPlayer: Player)
	if triggeredPlayer ~= player then return end
	if pendingRequest then return end

	-- The prompt sits on a part of the cage; the cage itself carries the CageID.
	local cage: Instance? = prompt.Parent
	while cage and cage:GetAttribute("CageID") == nil do
		cage = cage.Parent
	end
	if not cage then return end

	local cageId = cage:GetAttribute("CageID")

	-- -----------------------------------------------------------
	-- Place Dinosaur
	-- -----------------------------------------------------------
	if prompt.Name == "CagePlacementPrompt" then
		if not CarryController then return end

		local carried = CarryController.getCarriedItem()
		if not carried then
			showCageFeedback(false, "Pick up a dinosaur from your inventory first.")
			return
		end

		if carried.ItemType == "Egg" then
			showCageFeedback(false, "Click the cage floor to place your egg.")
			return
		end

		if carried.ItemType ~= "Dinosaur" then
			showCageFeedback(false, "Only dinosaurs can be placed inside cages.")
			return
		end

		if cageIsFull() then
			showCageFeedback(false, LIMIT_MESSAGE)
			return
		end

		pendingRequest = true
		if requestPlaceDinosaurRemote then
			requestPlaceDinosaurRemote:FireServer(cage, cageId)
		end
		task.delay(1.5, function() pendingRequest = false end)

	-- -----------------------------------------------------------
	-- Collect Income
	-- -----------------------------------------------------------
	elseif prompt.Name == "CageCollectPrompt" then
		pendingRequest = true
		if requestCollectIncomeRemote then
			requestCollectIncomeRemote:FireServer(cage, cageId)
		end
		task.delay(1.5, function() pendingRequest = false end)
	end
end

-------------------------------------------------------------------------
-- EGGS: click the cage floor while holding an egg
-- ClickDetectors don't fire while a Tool is held, so the click is raycast here and
-- sent as RequestPlaceEgg(cage, point); the server checks the cage, the floor and reach.
-- A ring on the floor shows where the egg will go.
-------------------------------------------------------------------------

local EGG_RAY_LENGTH = 120
local MARKER_COLOR = Color3.fromRGB(255, 230, 120)

local requestPlaceEggRemote: RemoteEvent? = nil
local marker: BasePart? = nil

local function holdingEgg(): boolean
	local character = player.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	return tool ~= nil and tool:GetAttribute("ItemType") == "Egg"
end

local function isOwnCage(cage: Instance): boolean
	local plot: Instance? = cage.Parent
	while plot and plot ~= workspace and plot:GetAttribute("OwnerUserId") == nil do
		plot = plot.Parent
	end
	return plot ~= nil and plot ~= workspace and plot:GetAttribute("OwnerUserId") == player.UserId
end

--- The player's own cage and the floor point under a screen ray (nil, nil if the ray
--- does not land on the floor of their cage).
local function cageFloorAt(ray: Ray): (Instance?, Vector3?)
	local exclude: { Instance } = CollectionService:GetTagged("CageEgg")
	if player.Character then table.insert(exclude, player.Character) end
	if marker then table.insert(exclude, marker) end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local hit = workspace:Raycast(ray.Origin, ray.Direction.Unit * EGG_RAY_LENGTH, params)
	if not hit then return nil, nil end
	local cage: Instance? = hit.Instance
	while cage and cage ~= workspace and cage:GetAttribute("CageID") == nil do
		cage = cage.Parent
	end
	if not cage or cage == workspace or not isOwnCage(cage) then return nil, nil end
	local floor = cage:FindFirstChild("CageFloor")
	if not floor or not floor:IsA("BasePart") then return nil, nil end
	-- on the floor (or something lying on it), inside its edges; not the fence or the gate
	local p = floor.CFrame:PointToObjectSpace(hit.Position)
	if hit.Normal.Y < 0.6 or math.abs(p.X) > floor.Size.X / 2 or math.abs(p.Z) > floor.Size.Z / 2 or p.Y > 5 then
		return nil, nil
	end
	-- the point on the floor's top under the click
	local top = floor.CFrame * CFrame.new(p.X, floor.Size.Y / 2, p.Z)
	return cage, top.Position
end

local function showMarker(pos: Vector3?)
	if not pos then
		if marker then marker.Parent = nil end
		return
	end
	if not marker then
		local m = Instance.new("Part")
		m.Name = "EggPlaceMarker"
		m.Shape = Enum.PartType.Cylinder
		m.Size = Vector3.new(0.1, 3, 3)
		m.Anchored = true
		m.CanCollide = false
		m.CanQuery = false
		m.CanTouch = false
		m.CastShadow = false
		m.Material = Enum.Material.Neon
		m.Color = MARKER_COLOR
		m.Transparency = 0.45
		marker = m
	end
	local m = marker :: BasePart
	m.CFrame = CFrame.new(pos + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.rad(90))
	m.Parent = workspace
end

local function setupEggPlacement()
	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		if not camera or not UserInputService.MouseEnabled or not holdingEgg() then
			showMarker(nil)
			return
		end
		local mouse = UserInputService:GetMouseLocation() -- viewport space
		local _, pos = cageFloorAt(camera:ViewportPointToRay(mouse.X, mouse.Y))
		showMarker(pos)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then return end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if not holdingEgg() or pendingRequest then return end
		local camera = workspace.CurrentCamera
		if not camera then return end
		local cage, pos = cageFloorAt(camera:ScreenPointToRay(input.Position.X, input.Position.Y)) -- GUI space
		if not cage or not pos then return end
		pendingRequest = true
		if requestPlaceEggRemote then
			requestPlaceEggRemote:FireServer(cage, pos)
		end
		task.delay(0.6, function() pendingRequest = false end)
	end)
end

local function onCageUpdated(payload: any)
	if typeof(payload) ~= "table" then return end
	if payload.Error then
		showCageFeedback(false, tostring(payload.Error))
		pendingRequest = false
		return
	end
	if payload.DinosaurID then
		showCageFeedback(true, string.format("%s is in your cage (%s/%s).", tostring(payload.DinosaurID), tostring(payload.Count), tostring(payload.Capacity)))
	else
		showCageFeedback(true, string.format("Cage slot %s is now empty.", tostring(payload.CageID)))
	end
end

local function onMoneyUpdated(newMoney: any)
	if typeof(newMoney) == "number" then
		print(string.format("[Economy] Current Balance: $%d", newMoney))
	end
end

function CageController.init()
	local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	CarryController = require(script.Parent:WaitForChild("CarryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))

	if remoteEvents then
		requestPlaceDinosaurRemote = remoteEvents:WaitForChild("RequestPlaceDinosaur", 5) :: RemoteEvent?
		requestPlaceEggRemote      = remoteEvents:WaitForChild("RequestPlaceEgg", 5) :: RemoteEvent?
		requestCollectIncomeRemote = remoteEvents:WaitForChild("RequestCollectIncome", 5) :: RemoteEvent?
		cageUpdatedRemote          = remoteEvents:WaitForChild("CageUpdated", 5) :: RemoteEvent?
		moneyUpdatedRemote         = remoteEvents:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?

		if cageUpdatedRemote then
			cageUpdatedRemote.OnClientEvent:Connect(onCageUpdated)
		end
		if moneyUpdatedRemote then
			moneyUpdatedRemote.OnClientEvent:Connect(onMoneyUpdated)
		end
	end

	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)
	setupEggPlacement()

	print("[CageController] Initialized.")
end

return CageController

