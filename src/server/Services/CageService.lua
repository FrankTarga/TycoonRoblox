--!strict
--[[
	CageService
	Authoritative server service for dinosaur cages and passive income generation.

	Responsibilities:
	  1. Validates dinosaur placement into cages (ownership, item type, cage occupancy).
	  2. Consumes dinosaur from carrying and inventory on placement.
	  3. Calculates passive income based on dinosaur BaseIncome and elapsed time intervals.
	  4. Caps accumulated income at EconomyConfig.MaxAccumulatedIncome.
	  5. Handles authoritative income collection and PlayerData updates.
	  6. Supports dinosaur retrieval back to player inventory.
	  7. Adds prompts to the cages PlotService builds in each player's plot; only the
	     plot owner can use them (the CageID is read from the cage, not the client).
	  8. Collect pad: the round SpawnPad at the front of each plot. When the owner steps
	     on it, the income of all their cages is collected; a board above it shows the
	     income waiting.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")

-- Shared modules & configs
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local CageService = {}

-- Service dependencies
local DataService = nil
local InventoryService = nil
local CarryingService = nil
local PlotService = nil
local QuestService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local requestPlaceDinosaurRemote: RemoteEvent? = nil
local requestCollectIncomeRemote: RemoteEvent? = nil
local cageUpdatedRemote: RemoteEvent? = nil
local moneyUpdatedRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil
local indexUpdatedRemote: RemoteEvent? = nil

-- Constants
local DEFAULT_CAGE_ID = "CAGE_1"
local MAX_INTERACTION_DISTANCE = 16
local CAGE_TAG = "DinosaurCage"

-- In-memory spawned visual models for dinosaurs inside cages
-- UserId -> { [CageID]: Model }
local cageVisualModels: { [number]: { [string]: Model } } = {}

-------------------------------------------------------------------------
-- INTERNAL HELPERS
-------------------------------------------------------------------------

local function getOrCreateCageData(userId: number, cageId: string): Types.CageData?
	local data = DataService.getPlayerData(userId)
	if not data then return nil end

	if not data.CageAssignments then
		data.CageAssignments = {}
	end

	if not data.CageAssignments[cageId] then
		data.CageAssignments[cageId] = {
			CageID = cageId,
			DinosaurItemUID = nil,
			DinosaurID = nil,
			AccumulatedIncome = 0,
			LastCollectionTime = os.time(),
		}
	end

	return data.CageAssignments[cageId]
end

local function fireXPUpdate(userId: number, data: Types.PlayerData, amount: number)
	data.XP += amount

	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	if xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, data.XP)
	end

	local nextLevel = data.Level + 1
	if nextLevel <= EconomyConfig.MaxLevel then
		local xpNeeded = EconomyConfig.getXPForLevel(nextLevel)
		if data.XP >= xpNeeded then
			data.Level = nextLevel
			if levelUpdatedRemote then
				levelUpdatedRemote:FireClient(player, data.Level)
			end
			print(string.format("[CageService] Player %d reached Level %d!", userId, nextLevel))
		end
	end
end

local function fireMoneyUpdate(userId: number, data: Types.PlayerData)
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	if moneyUpdatedRemote then
		moneyUpdatedRemote:FireClient(player, data.Money)
	end
end

local function fireIndexUpdate(userId: number, data: Types.PlayerData, newDinosaurId: string?, reward: number?)
	local player = Players:GetPlayerByUserId(userId)
	if player and indexUpdatedRemote then
		indexUpdatedRemote:FireClient(player, data.DiscoveredDinosaurs, newDinosaurId, reward)
	end
end

--- Dinosaur Index: records a species the first time it goes into a cage and pays its
--- one-time discovery reward (DinosaurConfig.getDiscoveryReward). Idempotent per
--- DinosaurID: a species already in DiscoveredDinosaurs is never paid again.
--- Returns whether this call discovered it, and the reward paid.
function CageService.registerDiscovery(userId: number, dinosaurId: string): (boolean, number)
	local data = DataService and DataService.getPlayerData(userId)
	if not data or not DinosaurConfig.getDinosaur(dinosaurId) then
		return false, 0
	end
	data.DiscoveredDinosaurs = data.DiscoveredDinosaurs or {}
	if data.DiscoveredDinosaurs[dinosaurId] then
		return false, 0
	end

	local reward = DinosaurConfig.getDiscoveryReward(dinosaurId)
	data.DiscoveredDinosaurs[dinosaurId] = true
	data.Money += reward

	fireMoneyUpdate(userId, data)
	fireIndexUpdate(userId, data, dinosaurId, reward)
	local player = Players:GetPlayerByUserId(userId)
	if player and QuestService then
		local dino = DinosaurConfig.getDinosaur(dinosaurId)
		QuestService.notice(player, "Discovery", "Novo Dinossauro Descoberto!",
			string.format("%s  +$%d", if dino then dino.Name else dinosaurId, reward))
	end
	print(string.format("[CageService] Player %d discovered %s (+$%d).", userId, dinosaurId, reward))
	return true, reward
end

local function fireCageUpdate(userId: number, cage: Types.CageData, pendingIncome: number)
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	if cageUpdatedRemote then
		cageUpdatedRemote:FireClient(player, {
			CageID = cage.CageID,
			DinosaurID = cage.DinosaurID,
			DinosaurItemUID = cage.DinosaurItemUID,
			PendingIncome = pendingIncome,
			LastCollectionTime = cage.LastCollectionTime,
			Count = CageService.countDinosaurs(userId),
			Capacity = EconomyConfig.DinosaursPerCage,
		})
	end
end

--- Resolves a cage instance sent by a client to (cage structure, CageID) in the player's own plot.
-- The CageID comes from the structure, never from the client.
local function resolveCage(userId: number, cageInstance: Instance): (Instance?, string?, string?)
	local structure, reason = PlotService.validateInteraction(userId, cageInstance, "Cage", MAX_INTERACTION_DISTANCE)
	if not structure then
		return nil, nil, reason
	end
	local cageId = structure:GetAttribute("CageID")
	if typeof(cageId) ~= "string" then
		return nil, nil, "Cage has no CageID"
	end
	return structure, cageId, nil
end

local function destroyCageVisual(userId: number, cageId: string)
	if cageVisualModels[userId] and cageVisualModels[userId][cageId] then
		cageVisualModels[userId][cageId]:Destroy()
		cageVisualModels[userId][cageId] = nil
	end
end

--- Slot number of a slot id ("CAGE_7" → 7).
local function slotIndex(cageId: string): number
	return tonumber(string.match(cageId, "(%d+)$")) or 1
end

--- Where slot `index` stands inside the cage: a 5 × 2 grid over the cage floor.
local function slotPosition(cageInstance: Instance, index: number): Vector3?
	local cf: CFrame, size: Vector3
	if cageInstance:IsA("Model") then
		cf, size = cageInstance:GetBoundingBox()
	elseif cageInstance:IsA("BasePart") then
		cf, size = cageInstance.CFrame, cageInstance.Size
	else
		return nil
	end
	local columns = 5
	local col = (index - 1) % columns
	local row = math.floor((index - 1) / columns) % 2
	local x = (col - (columns - 1) / 2) * (size.X * 0.8 / columns)
	local z = (row - 0.5) * (size.Z * 0.45)
	return (cf * CFrame.new(x, -size.Y / 2, z)).Position
end

local function spawnCageVisual(userId: number, cageId: string, dino: Types.ItemData, cageInstance: Instance?)
	destroyCageVisual(userId, cageId)
	if not cageInstance then return end

	local base = slotPosition(cageInstance, slotIndex(cageId))
	if not base then return end

	-- The species model (ReplicatedStorage.Assets.Dinosaurs), facing the cage gate;
	-- a coloured block if there is none. Clients animate models tagged CageDinosaur.
	local index = slotIndex(cageId)
	local facing = cageInstance:GetPivot().Rotation * CFrame.Angles(0, math.rad((index * 47) % 120 - 60), 0)
	local model = DinoModels.clone(dino.DinosaurID, DinoModels.CageLength[dino.DinosaurID] or 6)
	local part: BasePart
	if model and model.PrimaryPart then
		model:PivotTo(CFrame.new(base) * facing)
		part = model.PrimaryPart
		model:SetAttribute("Home", base)
		model:SetAttribute("Roam", 2.6)
		CollectionService:AddTag(model, "CageDinosaur")
	else
		model = Instance.new("Model")
		local block = Instance.new("Part")
		block.Name = "DinoBody"
		block.Size = Vector3.new(3, 3, 4)
		block.Position = base + Vector3.new(0, 1.7, 0)
		block.Anchored = true
		block.CanCollide = false
		block.Material = Enum.Material.SmoothPlastic
		block.Color = ItemUtils.getRarityColor(dino)
		block.Parent = model
		model.PrimaryPart = block
		part = block
	end
	assert(model)
	model.Name = "CageDinosaurVisual_" .. dino.DinosaurID
	local boxCf, modelSize = model:GetBoundingBox()
	local top = boxCf.Y + modelSize.Y / 2

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "DinoTag"
	billboard.Size = UDim2.new(0, 140, 0, 40)
	billboard.StudsOffset = Vector3.new(0, top - part.Position.Y + 1.5, 0)
	billboard.MaxDistance = 45 -- up to 10 of these per cage: only show them up close
	billboard.Adornee = part

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 0.5
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextSize = 13
	label.Font = Enum.Font.GothamBold
	label.Text = string.format("%s\n[%s]", ItemUtils.getDisplayName(dino), dino.Rarity)
	label.Parent = billboard
	billboard.Parent = part

	model.Parent = cageInstance

	if not cageVisualModels[userId] then
		cageVisualModels[userId] = {}
	end
	cageVisualModels[userId][cageId] = model
end

-------------------------------------------------------------------------
-- PUBLIC API — QUERIES & STATE
-------------------------------------------------------------------------

--- Returns cage data for a given player and cage ID.
function CageService.getCageData(userId: number, cageId: string): Types.CageData?
	return getOrCreateCageData(userId, cageId)
end

--- Destroys a player's cage visuals only. Saved cage data is untouched.
local function clearPlayerVisuals(userId: number)
	if cageVisualModels[userId] then
		for _, m in cageVisualModels[userId] do
			m:Destroy()
		end
		cageVisualModels[userId] = nil
	end
end

--- TEST HELPER: wipes all cage data AND visuals for a player.
-- Never call this from gameplay code (it deletes caged dinosaurs from the save).
function CageService.resetPlayerCages(userId: number)
	local data = DataService.getPlayerData(userId)
	if data then
		data.CageAssignments = {}
	end
	clearPlayerVisuals(userId)
end

--- Number of dinosaurs in the player's cage.
function CageService.countDinosaurs(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	if not data or not data.CageAssignments then return 0 end
	local count = 0
	for _, cage in data.CageAssignments do
		if cage.DinosaurID then
			count += 1
		end
	end
	return count
end

--- First empty slot id ("CAGE_1" … "CAGE_<DinosaursPerCage>"), or nil if the cage is full.
function CageService.findFreeSlot(userId: number): string?
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return nil end
	local assignments = data.CageAssignments or {}
	for i = 1, EconomyConfig.DinosaursPerCage do
		local slot = assignments["CAGE_" .. i]
		if not slot or slot.DinosaurID == nil then
			return "CAGE_" .. i
		end
	end
	return nil
end

--- Calculates current pending income for a given cage.
function CageService.calculatePendingIncome(userId: number, cageId: string): number
	local cage = getOrCreateCageData(userId, cageId)
	if not cage or not cage.DinosaurID then
		return 0
	end

	local dinoInfo = DinosaurConfig.getDinosaur(cage.DinosaurID)
	local baseIncome = if dinoInfo then dinoInfo.BaseIncome else 10

	local now = os.time()
	local elapsed = math.max(0, now - cage.LastCollectionTime)
	local intervals = math.floor(elapsed / EconomyConfig.IncomeTickInterval)

	local calculated = cage.AccumulatedIncome + (intervals * baseIncome)
	return math.clamp(calculated, 0, EconomyConfig.MaxAccumulatedIncome)
end

--- TEST HOOK: Simulates elapsed time by shifting LastCollectionTime backward.
function CageService.simulateElapsedTime(userId: number, cageId: string, seconds: number)
	local cage = getOrCreateCageData(userId, cageId)
	if cage then
		cage.LastCollectionTime -= seconds
	end
end

-------------------------------------------------------------------------
-- PUBLIC API — GAMEPLAY ACTIONS
-------------------------------------------------------------------------

--- Validates and places the player's carried dinosaur into the specified cage.
function CageService.placeDinosaur(userId: number, cageId: string, cageInstance: Instance?): (boolean, string?)
	if not CarryingService or not InventoryService or not DataService then
		return false, "Services unavailable"
	end

	-- 1. Validate carried item
	local carried = CarryingService.getCarriedItem(userId)
	if not carried then
		return false, "No item is being carried"
	end

	-- 2. Validate item type
	if not ItemUtils.canPlaceInCage(carried) then
		return false, "Only dinosaurs can be placed in cages"
	end

	-- 3. The cage must be in this player's plot and within reach. The plot has one
	-- cage with DinosaursPerCage slots; the first free slot is used.
	-- (cageInstance is nil only in unit tests, which name the slot directly.)
	local structure: Instance? = nil
	if cageInstance then
		local resolvedId, reason
		structure, resolvedId, reason = resolveCage(userId, cageInstance)
		if not structure or not resolvedId then
			return false, reason
		end
		local freeSlot = CageService.findFreeSlot(userId)
		if not freeSlot then
			return false, string.format("Your cage is full (%d/%d)", EconomyConfig.DinosaursPerCage, EconomyConfig.DinosaursPerCage)
		end
		cageId = freeSlot
	end

	-- 4. Validate cage data
	local cage = getOrCreateCageData(userId, cageId)
	if not cage then
		return false, "Cage not found or not owned"
	end

	-- 5. Check if the slot is already occupied
	if cage.DinosaurID ~= nil then
		return false, "Cage is already occupied"
	end

	-- 6. Consume dinosaur from carrying and inventory
	local consumed = CarryingService.consumeCarriedItem(userId)
	if not consumed then
		return false, "Failed to consume carried dinosaur"
	end

	-- 7. Assign dinosaur to cage
	cage.DinosaurID = consumed.DinosaurID
	cage.DinosaurItemUID = consumed.ItemUID
	cage.DinosaurItem = consumed -- persisted with PlayerData
	cage.AccumulatedIncome = 0
	cage.LastCollectionTime = os.time()

	-- 8. Award XP
	local data = DataService.getPlayerData(userId)
	if data then
		fireXPUpdate(userId, data, EconomyConfig.XPPerDinosaurPlaced)
	end

	-- 9. Dinosaur Index: first time this species is caged → discovered + one-time reward
	if consumed.DinosaurID then
		CageService.registerDiscovery(userId, consumed.DinosaurID)
	end

	-- 10. Spawn physical visual
	spawnCageVisual(userId, cageId, consumed, structure)

	-- 11. Notify client
	fireCageUpdate(userId, cage, 0)

	print(string.format("[CageService] Player %d placed %s into cage %s.", userId, consumed.DinosaurID, cageId))
	return true, "Dinosaur placed"
end

--- Collects passive income from an occupied cage.
function CageService.collectIncome(userId: number, cageId: string, cageInstance: Instance?): (boolean, any)
	-- The cage must be in this player's plot and within reach (nil only in unit tests).
	-- From the world, the cage's prompt collects every dinosaur in it.
	if cageInstance then
		local structure, resolvedId, reason = resolveCage(userId, cageInstance)
		if not structure or not resolvedId then
			return false, reason
		end
		local total = CageService.collectAllIncome(userId)
		if total <= 0 then
			return false, "No income to collect"
		end
		return true, total
	end

	local cage = getOrCreateCageData(userId, cageId)
	if not cage or not cage.DinosaurID then
		return false, "No income to collect"
	end

	local pending = CageService.calculatePendingIncome(userId, cageId)
	if pending <= 0 then
		return false, "No income to collect"
	end

	local data = DataService.getPlayerData(userId)
	if not data then
		return false, "Player data not loaded"
	end

	-- Authoritatively add money and update stats
	data.Money += pending
	data.Statistics.TotalMoneyEarned += pending

	-- Reset accumulated income and update collection time
	cage.AccumulatedIncome = 0
	cage.LastCollectionTime = os.time()

	fireMoneyUpdate(userId, data)
	fireCageUpdate(userId, cage, 0)

	print(string.format("[CageService] Player %d collected $%d from cage %s.", userId, pending, cageId))
	return true, pending
end

--- Total income waiting in all of a player's cages.
function CageService.getTotalPendingIncome(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	if not data or not data.CageAssignments then return 0 end
	local total = 0
	for cageId, cage in data.CageAssignments do
		if cage.DinosaurID then
			total += CageService.calculatePendingIncome(userId, cageId)
		end
	end
	return total
end

--- Collects the income of every cage at once (the plot's collect pad).
-- Returns the amount collected (0 if there was nothing).
function CageService.collectAllIncome(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	if not data or not data.CageAssignments then return 0 end

	local total = 0
	for cageId, cage in data.CageAssignments do
		if cage.DinosaurID then
			local pending = CageService.calculatePendingIncome(userId, cageId)
			if pending > 0 then
				total += pending
				cage.AccumulatedIncome = 0
				cage.LastCollectionTime = os.time()
				fireCageUpdate(userId, cage, 0)
			end
		end
	end

	if total > 0 then
		data.Money += total
		data.Statistics.TotalMoneyEarned += total
		fireMoneyUpdate(userId, data)
		print(string.format("[CageService] Player %d collected $%d from all cages.", userId, total))
	end
	return total
end

--- Retrieves a dinosaur from a cage, returning it to player inventory.
function CageService.retrieveDinosaur(userId: number, cageId: string, cageInstance: Instance?): (boolean, any)
	if cageInstance then
		local structure, resolvedId, reason = resolveCage(userId, cageInstance)
		if not structure or not resolvedId then
			return false, reason
		end
		cageId = resolvedId
	end

	local cage = getOrCreateCageData(userId, cageId)
	if not cage or not cage.DinosaurID then
		return false, "No dinosaur in cage"
	end

	-- 1. Collect any pending income first
	local pending = CageService.calculatePendingIncome(userId, cageId)
	if pending > 0 then
		local data = DataService.getPlayerData(userId)
		if data then
			data.Money += pending
			data.Statistics.TotalMoneyEarned += pending
			fireMoneyUpdate(userId, data)
		end
	end

	-- 2. Retrieve or reconstruct the dinosaur item
	local dinoItem: Types.ItemData? = nil
	if cage.DinosaurItem then
		dinoItem = cage.DinosaurItem
	else
		-- Fallback for saves made before DinosaurItem was stored
		dinoItem = {
			ItemUID = cage.DinosaurItemUID or ItemUtils.generateUID(),
			ItemType = "Dinosaur",
			ConfigID = cage.DinosaurID,
			DinosaurID = cage.DinosaurID,
			Rarity = "Common",
			Quality = 80,
			IsCleaned = false,
			ObtainedAt = os.time(),
		}
	end

	-- 3. Return to inventory
	if dinoItem then
		InventoryService.addItem(userId, dinoItem)
	end

	-- 4. Clear cage assignment
	cage.DinosaurID = nil
	cage.DinosaurItemUID = nil
	cage.DinosaurItem = nil
	cage.AccumulatedIncome = 0
	cage.LastCollectionTime = os.time()

	-- 5. Remove visual representation
	destroyCageVisual(userId, cageId)

	fireCageUpdate(userId, cage, 0)

	print(string.format("[CageService] Player %d retrieved dinosaur from cage %s.", userId, cageId))
	return true, dinoItem
end

-------------------------------------------------------------------------
-- WORLD PROVISION & PROMPTS
-------------------------------------------------------------------------

local function attachPromptsToCage(cage: Instance)
	local basePart: BasePart? = nil
	if cage:IsA("BasePart") then
		basePart = cage
	elseif cage:IsA("Model") then
		basePart = cage.PrimaryPart or cage:FindFirstChildWhichIsA("BasePart")
	end
	if not basePart then return end

	if not basePart:FindFirstChild("CagePlacementPrompt") then
		local placePrompt = Instance.new("ProximityPrompt")
		placePrompt.Name = "CagePlacementPrompt"
		placePrompt.ActionText = "Place Dinosaur"
		placePrompt.ObjectText = "Dinosaur Cage"
		placePrompt.HoldDuration = 0.5
		placePrompt.MaxActivationDistance = 12
		placePrompt.RequiresLineOfSight = false
		placePrompt.Parent = basePart

		local collectPrompt = Instance.new("ProximityPrompt")
		collectPrompt.Name = "CageCollectPrompt"
		collectPrompt.ActionText = "Collect Income"
		collectPrompt.ObjectText = "Dinosaur Cage"
		collectPrompt.HoldDuration = 0
		collectPrompt.MaxActivationDistance = 12
		collectPrompt.RequiresLineOfSight = false
		collectPrompt.Parent = basePart

		local retrievePrompt = Instance.new("ProximityPrompt")
		retrievePrompt.Name = "CageRetrievePrompt"
		retrievePrompt.ActionText = "Retrieve Dinosaur"
		retrievePrompt.ObjectText = "Dinosaur Cage"
		retrievePrompt.HoldDuration = 1.0
		retrievePrompt.MaxActivationDistance = 12
		retrievePrompt.RequiresLineOfSight = false
		retrievePrompt.Parent = basePart
	end

	-- One key per action: prompts sharing a key on Exclusivity OnePerButton hide each
	-- other, which left "Place Dinosaur" unreachable behind "Retrieve Dinosaur".
	local placePrompt = basePart:FindFirstChild("CagePlacementPrompt") :: ProximityPrompt?
	local collectPrompt = basePart:FindFirstChild("CageCollectPrompt") :: ProximityPrompt?
	local retrievePrompt = basePart:FindFirstChild("CageRetrievePrompt") :: ProximityPrompt?
	if placePrompt then
		placePrompt.KeyboardKeyCode = Enum.KeyCode.E
		placePrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	end
	if collectPrompt then
		collectPrompt.KeyboardKeyCode = Enum.KeyCode.F
		collectPrompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	end
	if retrievePrompt then
		retrievePrompt.KeyboardKeyCode = Enum.KeyCode.R
		retrievePrompt.GamepadKeyCode = Enum.KeyCode.ButtonB
		-- No client handler or remote calls CageService.retrieveDinosaur yet, so this
		-- prompt would do nothing. Keep it hidden until retrieval is wired up.
		retrievePrompt.Enabled = false
	end
end

-- Each plot gets one cage from PlotService; it holds EconomyConfig.DinosaursPerCage dinosaurs.

-------------------------------------------------------------------------
-- COLLECT PAD (the round SpawnPad at the front of each plot)
-- The owner collects the income of all their cages by stepping on it.
-- A board above it shows how much is waiting.
-------------------------------------------------------------------------

local PAD_NAME = "SpawnPad"
local PAD_DEBOUNCE = 1 -- seconds between collections per player
local PAD_FLASH_COLOR = Color3.fromRGB(255, 210, 70)
local lastPadTouch: { [number]: number } = {}

--- The face of a part that points up (the pad is a rotated cylinder).
local function getTopFace(part: BasePart): Enum.NormalId
	local best, bestY = Enum.NormalId.Top, -math.huge
	for _, face in Enum.NormalId:GetEnumItems() do
		local normal = face :: Enum.NormalId
		local y = part.CFrame:VectorToWorldSpace(Vector3.FromNormalId(normal)).Y
		if y > bestY then
			best, bestY = normal, y
		end
	end
	return best
end

local function flashPad(pad: BasePart)
	local original = pad:GetAttribute("BaseColor")
	if typeof(original) ~= "Color3" then
		original = pad.Color
		pad:SetAttribute("BaseColor", original)
	end
	pad.Color = PAD_FLASH_COLOR
	task.delay(0.4, function()
		pad.Color = original :: Color3
	end)
end

local function setupCollectPad(plot: Instance)
	local pad = plot:FindFirstChild(PAD_NAME)
	if not pad or not pad:IsA("BasePart") then return end
	if pad:FindFirstChild("IncomeDisplay") then return end

	-- "$" painted on top of the pad
	local icon = Instance.new("SurfaceGui")
	icon.Name = "CollectPadIcon"
	icon.Face = getTopFace(pad)
	icon.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	icon.PixelsPerStud = 40
	icon.LightInfluence = 0
	icon.Parent = pad
	local symbol = Instance.new("TextLabel")
	symbol.BackgroundTransparency = 1
	symbol.Size = UDim2.fromScale(1, 1)
	symbol.Font = Enum.Font.FredokaOne
	symbol.TextScaled = true
	symbol.Text = "$"
	symbol.TextColor3 = Color3.fromRGB(255, 255, 255)
	symbol.TextTransparency = 0.25
	symbol.Parent = icon

	-- Board above the pad with the income waiting
	local board = Instance.new("BillboardGui")
	board.Name = "IncomeDisplay"
	-- Sized in studs so it reads as a sign sitting right on top of the circle
	board.Size = UDim2.fromScale(6, 2.2)
	-- StudsOffsetWorldSpace is applied in the pad's own orientation (the pad is a cylinder
	-- turned on its side), so convert "2.5 studs up" into the pad's space.
	board.StudsOffsetWorldSpace = pad.CFrame:VectorToObjectSpace(Vector3.new(0, 2.5, 0))
	board.LightInfluence = 0
	board.MaxDistance = 120
	board.Enabled = false
	board.Parent = pad

	-- Dark panel so the text reads over the green circle
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Color3.fromRGB(20, 26, 22)
	panel.BackgroundTransparency = 0.2
	panel.BorderSizePixel = 0
	panel.ZIndex = 0
	panel.Parent = board
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0.2, 0)
	panelCorner.Parent = panel
	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = Color3.fromRGB(110, 235, 120)
	panelStroke.Thickness = 2
	panelStroke.Parent = panel

	local amount = Instance.new("TextLabel")
	amount.Name = "Amount"
	amount.BackgroundTransparency = 1
	amount.Position = UDim2.fromScale(0.05, 0.06)
	amount.Size = UDim2.new(0.9, 0, 0.56, 0)
	amount.Font = Enum.Font.FredokaOne
	amount.TextScaled = true
	amount.TextColor3 = Color3.fromRGB(110, 235, 120)
	amount.TextStrokeTransparency = 0.3
	amount.Text = "$0"
	amount.Parent = board

	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.BackgroundTransparency = 1
	hint.Position = UDim2.fromScale(0.05, 0.62)
	hint.Size = UDim2.new(0.9, 0, 0.28, 0)
	hint.Font = Enum.Font.GothamBold
	hint.TextScaled = true
	hint.TextColor3 = Color3.fromRGB(255, 255, 255)
	hint.TextStrokeTransparency = 0.4
	hint.Text = "Step here to collect"
	hint.Parent = board

	pad.Touched:Connect(function(hit: BasePart)
		local character = hit:FindFirstAncestorOfClass("Model")
		local player = if character then Players:GetPlayerFromCharacter(character) else nil
		if not player or plot:GetAttribute("OwnerUserId") ~= player.UserId then return end

		local now = os.clock()
		if (lastPadTouch[player.UserId] or 0) + PAD_DEBOUNCE > now then return end
		lastPadTouch[player.UserId] = now

		if CageService.collectAllIncome(player.UserId) > 0 then
			flashPad(pad)
		end
	end)
end

--- Updates every plot's board with its owner's waiting income.
local function refreshIncomeBoards(plots: Instance)
	for _, plot in plots:GetChildren() do
		local pad = plot:FindFirstChild(PAD_NAME)
		local board = if pad then pad:FindFirstChild("IncomeDisplay") :: BillboardGui? else nil
		if board then
			local owner = plot:GetAttribute("OwnerUserId")
			if typeof(owner) == "number" and owner ~= 0 and DataService.getPlayerData(owner) then
				local total = CageService.getTotalPendingIncome(owner)
				local amount = board:FindFirstChild("Amount") :: TextLabel?
				local hint = board:FindFirstChild("Hint") :: TextLabel?
				if amount then amount.Text = "$" .. total end
				if hint then
					hint.Text = if total > 0 then "Step here to collect" else "Dinosaur income appears here"
				end
				board.Enabled = true
			else
				board.Enabled = false
			end
		end
	end
end

--- Tells the client why a cage action failed.
local function fireCageError(player: Player, reason: string?)
	if cageUpdatedRemote then
		cageUpdatedRemote:FireClient(player, { Error = tostring(reason or "Action failed") })
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function CageService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	PlotService = require(ServerScriptService.Services.PlotService)
	QuestService = require(ServerScriptService.Services.QuestService)

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		requestPlaceDinosaurRemote = remoteEventsFolder:WaitForChild("RequestPlaceDinosaur", 5) :: RemoteEvent?
		requestCollectIncomeRemote = remoteEventsFolder:WaitForChild("RequestCollectIncome", 5) :: RemoteEvent?
		cageUpdatedRemote          = remoteEventsFolder:WaitForChild("CageUpdated", 5) :: RemoteEvent?
		moneyUpdatedRemote         = remoteEventsFolder:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?
		xpUpdatedRemote            = remoteEventsFolder:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote         = remoteEventsFolder:WaitForChild("LevelUpdated", 5) :: RemoteEvent?
		indexUpdatedRemote         = remoteEventsFolder:WaitForChild("IndexUpdated", 5) :: RemoteEvent?

		if requestPlaceDinosaurRemote then
			-- The cage instance is required (a nil one would skip the ownership check);
			-- the CageID is read from it, so the client's cageId argument is ignored.
			requestPlaceDinosaurRemote.OnServerEvent:Connect(function(player: Player, cageInst: any)
				if typeof(cageInst) ~= "Instance" then
					fireCageError(player, "Invalid structure")
					return
				end
				local success, result = CageService.placeDinosaur(player.UserId, DEFAULT_CAGE_ID, cageInst)
				if not success then fireCageError(player, result) end
			end)
		end

		if requestCollectIncomeRemote then
			requestCollectIncomeRemote.OnServerEvent:Connect(function(player: Player, cageInst: any)
				if typeof(cageInst) ~= "Instance" then
					fireCageError(player, "Invalid structure")
					return
				end
				local success, result = CageService.collectIncome(player.UserId, DEFAULT_CAGE_ID, cageInst)
				if not success then fireCageError(player, result) end
			end)
		end
	end

	-- Cages (and the template in ServerStorage) get prompts as they appear
	CollectionService:GetInstanceAddedSignal(CAGE_TAG):Connect(function(c)
		attachPromptsToCage(c)
	end)
	for _, c in CollectionService:GetTagged(CAGE_TAG) do
		attachPromptsToCage(c)
	end

	-- Rebuild cage visuals from saved data when a player's data finishes loading.
	DataService.onPlayerDataLoaded(function(userId: number, data: Types.PlayerData)
		for cageId, cage in data.CageAssignments do
			if cage.DinosaurID then
				local dino: Types.ItemData = cage.DinosaurItem or {
					ItemUID = cage.DinosaurItemUID or "",
					ItemType = "Dinosaur",
					ConfigID = cage.DinosaurID,
					DinosaurID = cage.DinosaurID,
					Rarity = "Common",
					Quality = 80,
					IsCleaned = false,
					ObtainedAt = os.time(),
				}
				-- All slots live in the plot's one cage
				spawnCageVisual(userId, cageId, dino, PlotService.findStructure(userId, "Cage"))
				-- Profiles from before the Index: species already caged count as discovered
				-- (registerDiscovery pays each one once, then never again).
				CageService.registerDiscovery(userId, cage.DinosaurID)
			end
		end
		-- Initial Index sync (the client also reads it from PlayerDataLoaded)
		fireIndexUpdate(userId, data, nil, nil)
	end)

	-- On leave, only remove visuals. The cage data stays in PlayerData and is saved.
	Players.PlayerRemoving:Connect(function(player)
		clearPlayerVisuals(player.UserId)
		lastPadTouch[player.UserId] = nil
	end)

	-- Collect pads: one per plot, plus a board refreshed every second.
	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in plots:GetChildren() do
			setupCollectPad(plot)
		end
		plots.ChildAdded:Connect(setupCollectPad)
		task.spawn(function()
			while true do
				refreshIncomeBoards(plots)
				task.wait(1)
			end
		end)
	end

	print("[CageService] Initialized.")
end

return CageService

