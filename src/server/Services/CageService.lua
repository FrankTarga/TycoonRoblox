--!strict
--[[
	CageService
	Authoritative server service for dinosaur cages and passive income generation.

	Responsibilities:
	  1. Validates dinosaur placement into cages (ownership, item type, cage occupancy).
	  2. Consumes dinosaur from carrying and inventory on placement.
	  3. Calculates passive income based on dinosaur BaseIncome and elapsed time intervals.
	  4. Caps accumulated income per slot (EconomyConfig.IncomeCapSeconds, at least MaxAccumulatedIncome).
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
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)
local QuestConfig = require(ReplicatedStorage.Configurations.QuestConfig)
local AlbumConfig = require(ReplicatedStorage.Configurations.AlbumConfig)
local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)
local CageSkins = require(script.Parent.CageSkins)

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

-- Eggs: placed where the player clicks the cage floor (placeEggAt)
local EGG_CLICK_MESSAGE = "Click the cage floor to place your egg"
local EGG_CLICK_REACH = 30   -- studs from the character to the clicked point
local EGG_FLOOR_MARGIN = 2.2 -- keep eggs this far inside the floor's edges (the fence)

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

--- Adds XP (scaled by the XP upgrade) and levels up. `bonus` = a one-time big reward
--- (discovery, milestone): capped by EconomyConfig.capBonusXP. Returns the XP given.
local function fireXPUpdate(userId: number, data: Types.PlayerData, amount: number, bonus: boolean?): number
	local given = UpgradeConfig.scaleXP(data, amount)
	if bonus then
		given = EconomyConfig.capBonusXP(data, given)
	end
	data.XP += given
	-- level first: also when the player is not in the server
	local leveled = EconomyConfig.syncLevel(data)

	local player = Players:GetPlayerByUserId(userId)
	if not player then return given end

	if xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, data.XP)
	end

	if leveled then
		if levelUpdatedRemote then
			levelUpdatedRemote:FireClient(player, data.Level)
		end
		print(string.format("[CageService] Player %d reached Level %d!", userId, data.Level))
	end
	return given
end

local function fireMoneyUpdate(userId: number, data: Types.PlayerData)
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	if moneyUpdatedRemote then
		moneyUpdatedRemote:FireClient(player, data.Money)
	end
end

-- dollars collected that have not made a whole XP yet (per session)
local incomeXPRemainder: { [number]: number } = {}
-- XP that income may still give, refilling with time (per session)
local incomeXPAllowance: { [number]: { Amount: number, At: number } } = {}

--- Cage income collected also gives a little XP (EconomyConfig: 1 per IncomePerXP
--- dollars, limited to a share of the level per minute).
local function awardIncomeXP(userId: number, data: Types.PlayerData, amount: number)
	if amount <= 0 then return end
	local perMinute = EconomyConfig.getIncomeXPPerMinute(data.Level)
	local now = os.clock()
	local allowance = incomeXPAllowance[userId]
	if not allowance then
		allowance = { Amount = perMinute * EconomyConfig.IncomeXPStartMinutes, At = now }
		incomeXPAllowance[userId] = allowance
	end
	allowance.Amount = math.min(perMinute * EconomyConfig.IncomeXPSavedMinutes,
		allowance.Amount + (now - allowance.At) / 60 * perMinute)
	allowance.At = now

	local dollars = (incomeXPRemainder[userId] or 0) + amount
	local xp = math.floor(dollars / EconomyConfig.IncomePerXP)
	incomeXPRemainder[userId] = dollars - xp * EconomyConfig.IncomePerXP
	xp = math.min(xp, math.floor(allowance.Amount)) -- what is over the limit is lost
	if xp > 0 then
		allowance.Amount -= xp
		fireXPUpdate(userId, data, xp)
	end
end
local function fireIndexUpdate(userId: number, data: Types.PlayerData, newDinosaurId: string?, reward: number?)
	local player = Players:GetPlayerByUserId(userId)
	if player and indexUpdatedRemote then
		indexUpdatedRemote:FireClient(player, data.DiscoveredDinosaurs, newDinosaurId, reward, data.IndexAlbum)
	end
end

--- Dinosaur Index: records a species the first time it goes into a cage and pays its
--- one-time discovery reward (DinosaurConfig.getDiscoveryReward). Idempotent per
--- DinosaurID: a species already in DiscoveredDinosaurs is never paid again.
--- Returns whether this call discovered it, and the reward paid.
function CageService.registerDiscovery(userId: number, dinosaurId: string): (boolean, number)
	local data = DataService and DataService.getPlayerData(userId)
	-- boss rewards are not part of the Index
	if not data or not DinosaurConfig.getDinosaur(dinosaurId) or DinosaurConfig.isBoss(dinosaurId) then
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
	-- fireXPUpdate scales by the XP upgrade itself (pass the unscaled amount) and caps
	-- the bonus at about one level (EconomyConfig.capBonusXP)
	local xp = fireXPUpdate(userId, data, DinosaurConfig.getDiscoveryXP(dinosaurId), true)
	fireIndexUpdate(userId, data, dinosaurId, reward)
	local player = Players:GetPlayerByUserId(userId)
	if player and QuestService then
		local dino = DinosaurConfig.getDinosaur(dinosaurId)
		QuestService.notice(player, "Discovery", "New Dinosaur Discovered!",
			string.format("%s  +$%d  ·  +%d XP", if dino then dino.Name else dinosaurId, reward, xp))
	end
	print(string.format("[CageService] Player %d discovered %s (+$%d, +%d XP).", userId, dinosaurId, reward, xp))

	-- Index milestones: every N species, and a zone whose whole pool is now discovered
	local found = 0
	for _ in data.DiscoveredDinosaurs do found += 1 end
	if found % EconomyConfig.IndexMilestoneEvery == 0 then
		local milestoneXP = fireXPUpdate(userId, data, EconomyConfig.IndexMilestoneXP, true)
		if player and QuestService then
			QuestService.notice(player, "Discovery", string.format("%d species discovered!", found),
				string.format("Index milestone  ·  +%d XP", milestoneXP))
		end
	end
	local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
	local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
	for zoneId, zone in ZoneConfig.Zones do
		local bonus = EconomyConfig.IndexZoneCompleteXP[zoneId]
		local inZone, complete = false, true
		for _, fossilId in zone.AvailableFossils do
			local fossil = FossilConfig.Fossils[fossilId]
			local id = fossil and fossil.DinosaurID
			if id == dinosaurId then inZone = true end
			if id and not data.DiscoveredDinosaurs[id] then complete = false end
		end
		-- only when this discovery is the one that completes it (so it pays once)
		if bonus and inZone and complete then
			local zoneXP = fireXPUpdate(userId, data, bonus, true)
			if player and QuestService then
				QuestService.notice(player, "Discovery", zone.Name .. " complete!",
					string.format("Every species found  ·  +%d XP", zoneXP))
			end
		end
	end
	return true, reward
end

--- Variant Album (AlbumConfig): records the size and skin of a dinosaur put in a cage.
--- Pays a small reward for each new variant, a big one for a full row (all sizes / all
--- skins) and Species Mastery (+income forever, Roblox badge) when both rows are full.
--- Each reward is paid once (Claimed). Returns whether anything new was recorded.
function CageService.registerVariant(userId: number, item: any): boolean
	local data = DataService and DataService.getPlayerData(userId)
	local dinosaurId = item and item.DinosaurID
	local dino = dinosaurId and DinosaurConfig.getDinosaur(dinosaurId)
	if not data or not dino or DinosaurConfig.isBoss(dinosaurId) then return false end
	local size = item.SizeTier or VariantConfig.DefaultSize
	local skin = item.SkinTier or VariantConfig.DefaultSkin
	if not VariantConfig.Sizes[size] or not VariantConfig.Skins[skin] then return false end

	data.IndexAlbum = data.IndexAlbum or {}
	local entry = data.IndexAlbum[dinosaurId]
	if not entry then
		entry = { Sizes = {}, Skins = {}, Claimed = {} }
		data.IndexAlbum[dinosaurId] = entry
	end
	local newSize = not entry.Sizes[size]
	local newSkin = not entry.Skins[skin]
	if not newSize and not newSkin then return false end
	entry.Sizes[size] = true
	entry.Skins[skin] = true

	local player = Players:GetPlayerByUserId(userId)
	local discoveryXP = DinosaurConfig.getDiscoveryXP(dinosaurId)
	local function pay(kind: string, title: string, what: string)
		local money, xp = AlbumConfig.getReward(kind, dino.BaseIncome, discoveryXP)
		data.Money += money
		data.Statistics.TotalMoneyEarned += money
		local given = fireXPUpdate(userId, data, xp, kind ~= "Variant")
		if player and QuestService then
			QuestService.notice(player, "Discovery", title, string.format("%s  ·  +$%d  ·  +%d XP", what, money, given))
		end
	end

	local found = {}
	if newSize then table.insert(found, VariantConfig.getSize(size).DisplayName) end
	if newSkin then table.insert(found, VariantConfig.getSkin(skin).DisplayName) end
	pay("Variant", "New variant!", dino.Name .. ": " .. table.concat(found, " + "))

	if not entry.Claimed.Sizes and AlbumConfig.isSizesComplete(entry) then
		entry.Claimed.Sizes = true
		pay("Sizes", "Size row complete!", dino.Name .. ": every size")
	end
	if not entry.Claimed.Skins and AlbumConfig.isSkinsComplete(entry) then
		entry.Claimed.Skins = true
		pay("Skins", "Skin row complete!", dino.Name .. ": every skin")
	end
	if not entry.Claimed.Master and entry.Claimed.Sizes and entry.Claimed.Skins then
		entry.Claimed.Master = true
		pay("Master", "👑 Species Mastered!",
			string.format("%s  ·  +%d%% income forever", dino.Name, math.floor(AlbumConfig.MasteryIncomeBonus * 100)))
		local badgeId = AlbumConfig.BadgeIds[dinosaurId] or 0
		if player and badgeId > 0 then
			task.spawn(function()
				local ok, err = pcall(function()
					game:GetService("BadgeService"):AwardBadge(userId, badgeId)
				end)
				if not ok then warn("[CageService] Badge failed:", err) end
			end)
		end
	end

	fireMoneyUpdate(userId, data)
	fireIndexUpdate(userId, data, nil, nil)
	return true
end

local function fireCageUpdate(userId: number, cage: Types.CageData, pendingIncome: number)
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end
	-- read by the client to say "Cage limit reached" before asking the server
	player:SetAttribute("CageCount", CageService.countDinosaurs(userId))

	if cageUpdatedRemote then
		cageUpdatedRemote:FireClient(player, {
			CageID = cage.CageID,
			DinosaurID = cage.DinosaurID,
			DinosaurItemUID = cage.DinosaurItemUID,
			PendingIncome = pendingIncome,
			LastCollectionTime = cage.LastCollectionTime,
			Count = CageService.countDinosaurs(userId),
			Capacity = CageService.getCapacity(userId),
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

--- How many dinosaurs the player's cage holds: the capacity of their cage level
--- (CageConfig; PlayerData.CageLevel, 1 for old saves).
function CageService.getCapacity(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	return CageConfig.getCapacity(CageConfig.getLevel(data))
end

--- Highest slot number holding a dinosaur (0 if the cage is empty).
local function highestOccupiedSlot(data: any): number
	local highest = 0
	for cageId, cage in (data and data.CageAssignments) or {} do
		if cage.DinosaurID then
			highest = math.max(highest, slotIndex(cageId))
		end
	end
	return highest
end

--- Slots laid out in the cage: the capacity, or more when an old save holds
--- dinosaurs in slots past it (they are kept, never removed).
local function layoutSize(userId: number): number
	local data = DataService and DataService.getPlayerData(userId)
	return math.max(CageService.getCapacity(userId), highestOccupiedSlot(data))
end

--- Where slot `index` stands inside the cage: 5 columns, 2+ rows (more rows once
--- extra slots are bought) over the cage floor.
--- The cage's own box (oriented like its pivot), without the dinosaur visuals parented
--- to it: Model:GetBoundingBox() counted them, so a huge dinosaur made the "cage"
--- bigger and the slots and wander area spread out past the fence.
local function cageBounds(cageInstance: Instance): (CFrame?, Vector3?)
	if cageInstance:IsA("BasePart") then
		return cageInstance.CFrame, cageInstance.Size
	elseif not cageInstance:IsA("Model") then
		return nil, nil
	end
	local orientation = cageInstance:GetPivot().Rotation
	local minV, maxV = Vector3.one * math.huge, -Vector3.one * math.huge
	local function add(p: BasePart)
		local half = p.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local v = orientation:PointToObjectSpace(p.CFrame:PointToWorldSpace(Vector3.new(sx * half.X, sy * half.Y, sz * half.Z)))
					minV, maxV = minV:Min(v), maxV:Max(v)
				end
			end
		end
	end
	for _, child in cageInstance:GetChildren() do
		-- (the upgrade console in front of the gate, UnlockService, is not part of the pen;
		-- nor are the dinosaurs and eggs shown in it)
		if string.sub(child.Name, 1, 19) ~= "CageDinosaurVisual_" and string.sub(child.Name, 1, 14) ~= "CageEggVisual_"
			and child.Name ~= "UpgradeButton" then
			if child:IsA("BasePart") then add(child) end
			for _, d in child:GetDescendants() do
				if d:IsA("BasePart") then add(d) end
			end
		end
	end
	if minV.X == math.huge then
		return cageInstance:GetBoundingBox()
	end
	return orientation + orientation:PointToWorldSpace((minV + maxV) / 2), maxV - minV
end

local function slotPosition(cageInstance: Instance, index: number, capacity: number?): Vector3?
	local cf, size = cageBounds(cageInstance)
	if not cf or not size then
		return nil
	end
	local columns = 5
	local rows = math.max(2, math.ceil((capacity or CageConfig.getCapacity(1)) / columns))
	local col = (index - 1) % columns
	local row = math.floor((index - 1) / columns) % rows
	local x = (col - (columns - 1) / 2) * (size.X * 0.8 / columns)
	local z = (row - (rows - 1) / 2) * (size.Z * 0.9 / rows)
	return (cf * CFrame.new(x, -size.Y / 2, z)).Position
end

--- Height of the walkable floor under `pos` inside the cage: the first solid, roughly
--- flat surface found going down (dinosaurs, characters and see-through parts are
--- skipped). Falls back to `pos.Y`.
local function floorBelow(cageInstance: Instance, pos: Vector3, top: number): number
	local exclude: { Instance } = {}
	for _, child in cageInstance:GetChildren() do
		if string.sub(child.Name, 1, 19) == "CageDinosaurVisual_" or string.sub(child.Name, 1, 14) == "CageEggVisual_" then
			table.insert(exclude, child)
		end
	end
	for _, p in Players:GetPlayers() do
		if p.Character then table.insert(exclude, p.Character) end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	local origin = Vector3.new(pos.X, top + 4, pos.Z)
	for _ = 1, 6 do
		local hit = workspace:Raycast(origin, Vector3.new(0, -(top - pos.Y + 30), 0), params)
		if not hit then break end
		local inst = hit.Instance
		local solid = inst:IsA("Terrain") or (inst:IsA("BasePart") and inst.CanCollide and inst.Transparency < 0.9)
		if solid and hit.Normal.Y > 0.6 then
			return hit.Position.Y
		end
		table.insert(exclude, inst)
		params.FilterDescendantsInstances = exclude
	end
	return pos.Y
end

local function spawnCageVisual(userId: number, cageId: string, dino: Types.ItemData, cageInstance: Instance?)
	destroyCageVisual(userId, cageId)
	if not cageInstance then return end

	local base = slotPosition(cageInstance, slotIndex(cageId), layoutSize(userId))
	if not base then return end

	-- The species model (ReplicatedStorage.Assets.Dinosaurs), facing the cage gate;
	-- a coloured block if there is none. Clients animate models tagged CageDinosaur.
	local index = slotIndex(cageId)
	local facing = cageInstance:GetPivot().Rotation * CFrame.Angles(0, math.rad((index * 47) % 120 - 60), 0)
	local boundsCf, boundsSize = cageBounds(cageInstance)
	if not boundsCf or not boundsSize then return end
	local cageCf: CFrame, cageSize: Vector3 = boundsCf, boundsSize
	-- Species length × the size tier's cage scale, capped by the tier's CageFit (a
	-- fraction of the cage's shorter side): small tiers stay inside the fence, Titanic
	-- fills it and a Colossal spills out of it. Dinosaur parts never collide nor take
	-- clicks/prompt raycasts (DinoModels), so the machines next to the cage stay usable.
	local sizeInfo = VariantConfig.getSize(dino.SizeTier)
	local maxLength = math.max(4, math.min(cageSize.X, cageSize.Z) * sizeInfo.CageFit)
	local length = math.min((DinoModels.CageLength[dino.DinosaurID] or 6) * sizeInfo.CageScale, maxLength)
	local model = DinoModels.clone(dino.DinosaurID, length)
	local part: BasePart
	local floorY = floorBelow(cageInstance, base, cageCf.Y + cageSize.Y / 2)
	if model and model.PrimaryPart then
		VisualUtils.applyItemVariants(model, dino, { scale = false })
		-- Where it may stand: its pivot stays far enough from the fence that the body,
		-- turned any way, is inside the cage (reach = farthest box corner from the pivot,
		-- on the ground plane). One bigger than the cage stands at the cage's centre, so
		-- it overflows evenly on every side instead of onto the path or the next plot.
		model:PivotTo(CFrame.new(base.X, floorY, base.Z) * facing)
		local pivotPos = model:GetPivot().Position
		local boxCf, boxSize = model:GetBoundingBox()
		local reach = 1.5
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local corner = boxCf:PointToWorldSpace(Vector3.new(sx * boxSize.X / 2, 0, sz * boxSize.Z / 2))
				reach = math.max(reach, (Vector3.new(corner.X, 0, corner.Z) - Vector3.new(pivotPos.X, 0, pivotPos.Z)).Magnitude)
			end
		end
		local areaHalf = Vector3.new(math.max(0, cageSize.X / 2 - reach), 0, math.max(0, cageSize.Z / 2 - reach))
		local rel = cageCf:PointToObjectSpace(base)
		local home = cageCf:PointToWorldSpace(Vector3.new(math.clamp(rel.X, -areaHalf.X, areaHalf.X), rel.Y, math.clamp(rel.Z, -areaHalf.Z, areaHalf.Z)))
		if (Vector3.new(home.X, 0, home.Z) - Vector3.new(base.X, 0, base.Z)).Magnitude > 0.05 then
			floorY = floorBelow(cageInstance, Vector3.new(home.X, base.Y, home.Z), cageCf.Y + cageSize.Y / 2)
		end
		-- Stand the model on the floor: lift it so its lowest point touches floorY
		-- (whatever its pivot), then remember that lift for the client animation.
		model:PivotTo(CFrame.new(home.X, floorY, home.Z) * facing)
		boxCf, boxSize = model:GetBoundingBox()
		local lift = floorY - (boxCf.Y - boxSize.Y / 2)
		model:PivotTo(model:GetPivot() + Vector3.new(0, lift, 0))
		part = model.PrimaryPart
		model:SetAttribute("Home", model:GetPivot().Position)
		model:SetAttribute("FootLift", lift)
		model:SetAttribute("Roam", 2.6)
		-- Area it may wander in (CageDinoAnimator clamps its walk targets to it)
		model:SetAttribute("AreaCFrame", cageCf)
		model:SetAttribute("AreaHalf", areaHalf)
		CollectionService:AddTag(model, "CageDinosaur")
	else
		model = Instance.new("Model")
		local block = Instance.new("Part")
		block.Name = "DinoBody"
		block.Size = Vector3.new(3, 3, 4)
		block.Position = Vector3.new(base.X, floorY + 1.5, base.Z)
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
	billboard.Size = UDim2.new(0, 230, 0, 44)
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
	-- "[Colossal] [Prismático] Tyrannosaurus Rex — $25/s" / "[Common]"
	local size = VariantConfig.getSize(dino.SizeTier)
	local skin = VariantConfig.getSkin(dino.SkinTier)
	local function tag(text: string, color: Color3): string
		return string.format('<font color="#%s">[%s]</font>', color:ToHex(), text)
	end
	local tags = tag(size.DisplayName, size.Color)
	if skin.Name ~= VariantConfig.DefaultSkin then
		tags ..= " " .. tag(skin.DisplayName, skin.Color)
	end
	label.RichText = true
	label.TextWrapped = true
	label.Text = string.format("%s %s — %s\n%s", tags, ItemUtils.getBaseName(dino),
		ItemUtils.formatIncomePerSecond(ItemUtils.getDinosaurIncomePerSecond(dino)
			* UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(DataService.getPlayerData(userId), "INCOME"))
			* QuestConfig.chainMultiplier(DataService.getPlayerData(userId))),
		tag(dino.Rarity, ItemUtils.getRarityColor(dino)))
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

-- Eggs hatching in the cage (PlayerData.CageEggs, EggService): userId → their models
local eggVisualModels: { [number]: { Model } } = {}

local EGG_TAG = "CageEgg"

--- Shows the player's hatching eggs in their cage: a row along the back of the pen,
--- each egg its size's model with its skin (EggVisuals). Attributes EggUID and EndsAt
--- (os.time when it hatches) drive the countdown over it (EggController on clients).
function CageService.syncEggVisuals(userId: number)
	for _, m in eggVisualModels[userId] or {} do
		m:Destroy()
	end
	eggVisualModels[userId] = nil
	local data = DataService and DataService.getPlayerData(userId)
	local structure = PlotService and PlotService.findStructure(userId, "Cage")
	if not data or not structure then return end
	local eggs = (data :: any).CageEggs or {}
	if #eggs == 0 then return end
	local cf, size = cageBounds(structure)
	if not cf or not size then return end
	local EggVisuals = require(ReplicatedStorage.Modules.EggVisuals)
	local list = {}
	local floor = structure:FindFirstChild("CageFloor")
	-- old saves (no Spot) keep the row along the back of the pen
	local rowCount = 0
	for _, entry in eggs do
		if not entry.Spot then rowCount += 1 end
	end
	local rowIndex = 0
	for i, entry in eggs do
		local item = entry.Item
		local model = EggVisuals.build(item)
		model.Name = "CageEggVisual_" .. tostring(item.ItemUID)
		local spot: CFrame
		if entry.Spot and floor and floor:IsA("BasePart") then
			-- where the player clicked the floor (CageFloor local X/Z)
			spot = floor.CFrame * CFrame.new(entry.Spot.X, 0, entry.Spot.Z)
		else
			-- spread across the back of the pen (local +Z), inside the fence
			rowIndex += 1
			local x = if rowCount == 1 then 0 else (rowIndex - 1) / (rowCount - 1) - 0.5
			spot = cf * CFrame.new(x * size.X * 0.7, -size.Y / 2, size.Z * 0.32)
		end
		local floorY = floorBelow(structure, spot.Position, cf.Y + size.Y / 2)
		model:PivotTo(CFrame.new(spot.X, floorY, spot.Z) * cf.Rotation * CFrame.Angles(0, math.rad((i * 53) % 60 - 30), 0))
		model:SetAttribute("EggUID", item.ItemUID)
		local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
		model:SetAttribute("EndsAt", HatchConfig.getFinishTime(entry.StartTime, item.HatchSeconds or 0))
		model:SetAttribute("OwnerUserId", userId)
		local _, box = model:GetBoundingBox()
		local billboard = Instance.new("BillboardGui")
		billboard.Name = "EggTimer"
		billboard.Size = UDim2.fromOffset(110, 30)
		billboard.StudsOffsetWorldSpace = Vector3.new(0, box.Y + 0.9, 0)
		billboard.MaxDistance = 45
		billboard.LightInfluence = 0
		billboard.Adornee = model.PrimaryPart
		local label = Instance.new("TextLabel")
		label.Name = "Time"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 0.35
		label.BackgroundColor3 = Color3.fromRGB(20, 22, 32)
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.Text = "🥚"
		label.Parent = billboard
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = label
		billboard.Parent = model
		CollectionService:AddTag(model, EGG_TAG)
		model.Parent = structure
		table.insert(list, model)
	end
	eggVisualModels[userId] = list
end

--- Destroys a player's cage visuals only. Saved cage data is untouched.
local function clearPlayerVisuals(userId: number)
	if cageVisualModels[userId] then
		for _, m in cageVisualModels[userId] do
			m:Destroy()
		end
		cageVisualModels[userId] = nil
	end
	for _, m in eggVisualModels[userId] or {} do
		m:Destroy()
	end
	eggVisualModels[userId] = nil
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

--- First empty slot id while the cage holds fewer than `limit` dinosaurs, else nil.
--- (With count < limit, the first empty slot is always at most limit.)
local function freeSlotWithin(userId: number, limit: number): string?
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return nil end
	if CageService.countDinosaurs(userId) >= limit then return nil end
	local assignments = data.CageAssignments or {}
	for i = 1, limit do
		local slot = assignments["CAGE_" .. i]
		if not slot or slot.DinosaurID == nil then
			return "CAGE_" .. i
		end
	end
	return nil
end

--- True when the cage can take one more dinosaur (count below the capacity).
function CageService.hasRoom(userId: number): boolean
	return CageService.countDinosaurs(userId) < CageService.getCapacity(userId)
end

--- First empty slot id ("CAGE_1" … "CAGE_<capacity>"), or nil when the cage is at
--- (or, for old saves, over) its capacity.
function CageService.findFreeSlot(userId: number): string?
	return freeSlotWithin(userId, CageService.getCapacity(userId))
end

--- A collection's payout with the friends-in-server bonus (FriendService: +10% each, max +50%).
local function withFriendBonus(userId: number, amount: number): number
	local FriendService = require(script.Parent.FriendService)
	return math.floor(amount * FriendService.getIncomeMultiplier(userId))
end

--- What the dinosaur in a cage pays every IncomeTickInterval, with its owner's bonuses
--- (0 for an empty cage).
local function cageIncomePerTick(userId: number, cage: Types.CageData): number
	if not cage.DinosaurID then
		return 0
	end

	-- BaseIncome × Global (2×) × size × skin, per tick
	local item: any = cage.DinosaurItem
	if not item then
		local dinoInfo = DinosaurConfig.getDinosaur(cage.DinosaurID)
		item = { ItemType = "Dinosaur", DinosaurID = cage.DinosaurID, Rarity = if dinoInfo then dinoInfo.Rarity else "Common" }
	end
	-- × Park Upgrade "Park Hype"
	-- × Species Mastery (Variant Album: +25% for a species with every size and skin)
	local owner = DataService.getPlayerData(userId)
	return ItemUtils.getDinosaurIncomePerTick(item)
		* UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(owner, "INCOME"))
		* AlbumConfig.incomeMultiplier(owner, cage.DinosaurID)
		* QuestConfig.chainMultiplier(owner)
end

--- Income waiting in a cage, with its fraction of a dollar (not capped).
local function rawPendingIncome(userId: number, cageId: string): number
	local cage = getOrCreateCageData(userId, cageId)
	if not cage or not cage.DinosaurID then
		return 0
	end
	local perTick = cageIncomePerTick(userId, cage)

	-- Paid in small steps (EconomyConfig.IncomeStepSeconds, 1 s) at the same rate as one
	-- perTick every IncomeTickInterval, so the money visibly climbs every second.
	-- AccumulatedIncome holds the fraction of a dollar left over from the last collection.
	local now = os.time()
	local elapsed = math.max(0, now - cage.LastCollectionTime)
	local step = EconomyConfig.IncomeStepSeconds
	local paidSeconds = math.floor(elapsed / step) * step
	return cage.AccumulatedIncome + paidSeconds * perTick / EconomyConfig.IncomeTickInterval
end

--- A cage's income cap: IncomeCapSeconds of its dinosaur's income, at least
--- MaxAccumulatedIncome, + the "Collection Vault" upgrade.
local function incomeCap(userId: number, cageId: string): number
	local cage = getOrCreateCageData(userId, cageId)
	local perSecond = if cage then cageIncomePerTick(userId, cage) / EconomyConfig.IncomeTickInterval else 0
	return math.max(EconomyConfig.MaxAccumulatedIncome, math.floor(perSecond * EconomyConfig.IncomeCapSeconds))
		+ UpgradeConfig.storageBonus(UpgradeConfig.getLevel(DataService.getPlayerData(userId), "STORAGE"))
end

--- Calculates current pending income for a given cage (whole dollars, capped).
function CageService.calculatePendingIncome(userId: number, cageId: string): number
	local raw = rawPendingIncome(userId, cageId)
	return math.clamp(math.floor(raw), 0, incomeCap(userId, cageId))
end

--- After paying a cage's pending income: restart its clock and keep the fraction of a
--- dollar that was not paid (nothing is lost between collections; dropped at the cap).
local function settleCollected(userId: number, cageId: string, cage: Types.CageData)
	local raw = rawPendingIncome(userId, cageId)
	cage.AccumulatedIncome = if raw < incomeCap(userId, cageId) then raw - math.floor(raw) else 0
	cage.LastCollectionTime = os.time()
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

--- Places the egg the player holds where they clicked their cage floor (RequestPlaceEgg).
--- The point must be on the CageFloor of a cage in their own plot and within reach; it
--- is kept (CageFloor local X/Z, pulled inside the fence) so the egg shows right there.
--- cageInstance nil = unit tests: no position.
function CageService.placeEggAt(userId: number, cageInstance: Instance?, worldPos: any): (boolean, string)
	if not CarryingService or not DataService then return false, "Services unavailable" end
	local carried = CarryingService.getCarriedItem(userId)
	if not carried or carried.ItemType ~= "Egg" then
		return false, "Hold an egg to place it"
	end
	local spot: { X: number, Z: number }? = nil
	if cageInstance then
		if typeof(worldPos) ~= "Vector3" or worldPos ~= worldPos then return false, EGG_CLICK_MESSAGE end
		if not PlotService then return false, "Services unavailable" end
		local structure, reason = PlotService.resolveOwnedStructure(userId, cageInstance, "Cage")
		if not structure then return false, reason or "Invalid structure" end
		local floor = structure:FindFirstChild("CageFloor")
		if not floor or not floor:IsA("BasePart") then return false, "Cage floor not found" end
		local p = floor.CFrame:PointToObjectSpace(worldPos)
		local halfX, halfZ = floor.Size.X / 2, floor.Size.Z / 2
		if math.abs(p.X) > halfX or math.abs(p.Z) > halfZ or p.Y < -1 or p.Y > 5 then
			return false, EGG_CLICK_MESSAGE
		end
		local player = Players:GetPlayerByUserId(userId)
		local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - worldPos).Magnitude > EGG_CLICK_REACH then
			return false, "Too far away"
		end
		local mx, mz = math.max(0, halfX - EGG_FLOOR_MARGIN), math.max(0, halfZ - EGG_FLOOR_MARGIN)
		spot = { X = math.clamp(p.X, -mx, mx), Z = math.clamp(p.Z, -mz, mz) }
	end
	return require(script.Parent.EggService).placeCarriedEgg(userId, spot)
end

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
		return false, "Only dinosaurs and eggs can be placed in cages"
	end

	-- 2b. An egg is placed by clicking the cage floor (placeEggAt), not by the prompt.
	-- (cageInstance is nil only in unit tests.)
	if carried.ItemType == "Egg" then
		if cageInstance then
			return false, EGG_CLICK_MESSAGE
		end
		return CageService.placeEggAt(userId, nil, nil)
	end

	-- 3. The cage must be in this player's plot and within reach. The plot has one
	-- cage holding its level's capacity (CageConfig); the first free slot is used.
	-- (cageInstance is nil only in unit tests, which name the slot directly.)
	local structure: Instance? = nil
	if cageInstance then
		local resolvedId, reason
		structure, resolvedId, reason = resolveCage(userId, cageInstance)
		if not structure or not resolvedId then
			return false, reason
		end
	end

	-- 3b. Capacity, on every path: never more dinosaurs than the cage level allows
	if not CageService.hasRoom(userId) then
		return false, CageConfig.LimitMessage
	end
	if cageInstance then
		local freeSlot = CageService.findFreeSlot(userId)
		if not freeSlot then
			return false, CageConfig.LimitMessage
		end
		cageId = freeSlot
	elseif slotIndex(cageId) > CageService.getCapacity(userId) then
		return false, CageConfig.LimitMessage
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
		CageService.registerVariant(userId, consumed)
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

	-- Authoritatively add money and update stats (friends in the server boost it)
	pending = withFriendBonus(userId, pending)
	data.Money += pending
	data.Statistics.TotalMoneyEarned += pending
	awardIncomeXP(userId, data, pending)

	-- Restart the clock, keeping the unpaid fraction of a dollar
	settleCollected(userId, cageId, cage)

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
				settleCollected(userId, cageId, cage)
				fireCageUpdate(userId, cage, 0)
			end
		end
	end

	if total > 0 then
		total = withFriendBonus(userId, total)
		data.Money += total
		data.Statistics.TotalMoneyEarned += total
		awardIncomeXP(userId, data, total)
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
			pending = withFriendBonus(userId, pending)
			data.Money += pending
			data.Statistics.TotalMoneyEarned += pending
			awardIncomeXP(userId, data, pending)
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
-- CAGE MANAGER (side panel): sell from a slot, equip the best dinosaurs
-------------------------------------------------------------------------

--- The full item in a slot (rebuilt for saves made before DinosaurItem was stored).
local function cagedItem(cage: Types.CageData): Types.ItemData?
	if not cage.DinosaurID then return nil end
	return cage.DinosaurItem or {
		ItemUID = cage.DinosaurItemUID or ItemUtils.generateUID(),
		ItemType = "Dinosaur",
		ConfigID = cage.DinosaurID,
		DinosaurID = cage.DinosaurID,
		Rarity = (DinosaurConfig.getDinosaur(cage.DinosaurID) or { Rarity = "Common" }).Rarity,
		Quality = 80,
		IsCleaned = false,
		ObtainedAt = os.time(),
	}
end

local function isSlotId(cageId: any): boolean
	return typeof(cageId) == "string" and string.match(cageId, "^CAGE_%d+$") ~= nil
end

--- Pays the income waiting in one slot (so a dinosaur leaving it loses nothing).
local function payPending(userId: number, data: Types.PlayerData, cageId: string): number
	local pending = CageService.calculatePendingIncome(userId, cageId)
	if pending > 0 then
		pending = withFriendBonus(userId, pending)
		data.Money += pending
		data.Statistics.TotalMoneyEarned += pending
		awardIncomeXP(userId, data, pending)
	end
	return pending
end

local function clearSlot(userId: number, cage: Types.CageData)
	cage.DinosaurID = nil
	cage.DinosaurItemUID = nil
	cage.DinosaurItem = nil
	cage.AccumulatedIncome = 0
	cage.LastCollectionTime = os.time()
	destroyCageVisual(userId, cage.CageID)
end

--- Puts a dinosaur (already taken out of the inventory) into an empty slot:
--- saves it, shows it in the cage and registers it in the Dinosaur Index.
local function fillSlot(userId: number, cage: Types.CageData, item: Types.ItemData)
	cage.DinosaurID = item.DinosaurID
	cage.DinosaurItemUID = item.ItemUID
	cage.DinosaurItem = item
	cage.AccumulatedIncome = 0
	cage.LastCollectionTime = os.time()
	CageService.registerDiscovery(userId, item.DinosaurID)
	CageService.registerVariant(userId, item)
	spawnCageVisual(userId, cage.CageID, item, PlotService and PlotService.findStructure(userId, "Cage"))
end

--- Sells the dinosaur in a slot of the player's own cage (the slot data is per
--- player, so only the owner can reach it). Pays the slot's pending income first,
--- then the sell price (ItemUtils.getDinosaurSellPrice). Returns ok and the price.
function CageService.sellCagedDinosaur(userId: number, cageId: any): (boolean, any)
	if not DataService then return false, "Services unavailable" end
	if not isSlotId(cageId) then return false, "Invalid cage" end
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	local cage = data.CageAssignments and data.CageAssignments[cageId]
	if not cage or not cage.DinosaurID then
		return false, "No dinosaur in this cage"
	end
	local item = cagedItem(cage)
	if not item then return false, "No dinosaur in this cage" end
	if ItemUtils.isBoss(item) then return false, "Boss dinosaurs cannot be sold" end

	payPending(userId, data, cageId)
	local price = ItemUtils.getDinosaurSellPrice(item)
	clearSlot(userId, cage)
	data.Money += price
	data.Statistics.TotalMoneyEarned += price

	fireMoneyUpdate(userId, data)
	fireCageUpdate(userId, cage, 0)
	print(string.format("[CageService] Player %d sold %s from %s for $%d.", userId, item.DinosaurID, cageId, price))
	return true, price
end

--- Order used by "Equipar Melhores": most money per second first; on a tie, a
--- dinosaur already caged stays (keeps its pending income), then higher quality.
local function better(a: { Item: Types.ItemData, CageID: string? }, b: { Item: Types.ItemData, CageID: string? }): boolean
	local ia, ib = ItemUtils.getDinosaurIncomePerSecond(a.Item), ItemUtils.getDinosaurIncomePerSecond(b.Item)
	if ia ~= ib then return ia > ib end
	if (a.CageID ~= nil) ~= (b.CageID ~= nil) then return a.CageID ~= nil end
	if a.Item.Quality ~= b.Item.Quality then return a.Item.Quality > b.Item.Quality end
	return a.Item.ItemUID < b.Item.ItemUID
end

--- Fills the cage with the player's best earners among caged + inventory dinosaurs.
--- Caged dinosaurs that stay keep their pending income; the ones pushed out get
--- their income paid and go back to the inventory; inventory dinosaurs that make
--- the cut move into free slots (and count for the Dinosaur Index).
--- Returns ok and { Added = n, Removed = n }.
function CageService.equipBestDinosaurs(userId: number): (boolean, any)
	if not DataService or not InventoryService then return false, "Services unavailable" end
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	data.CageAssignments = data.CageAssignments or {}
	-- How many may stay caged: the capacity, or the current count when an old save is
	-- over it (swapping in better dinosaurs never shrinks a cage that is over its limit,
	-- and never grows it past either number).
	local capacity = math.max(CageService.getCapacity(userId), CageService.countDinosaurs(userId))

	local candidates: { { Item: Types.ItemData, CageID: string? } } = {}
	for cageId, cage in data.CageAssignments do
		local item = cagedItem(cage)
		if item then
			table.insert(candidates, { Item = item, CageID = cageId })
		end
	end
	for _, item in data.Inventory do
		if item.ItemType == "Dinosaur" and DinosaurConfig.getDinosaur(item.DinosaurID) then
			table.insert(candidates, { Item = item, CageID = nil })
		end
	end
	table.sort(candidates, better)

	local keep: { [string]: boolean } = {}
	for i = 1, math.min(capacity, #candidates) do
		keep[candidates[i].Item.ItemUID] = true
	end

	-- 1. Weaker caged dinosaurs go back to the inventory
	local removed, added = 0, 0
	for cageId, cage in data.CageAssignments do
		local item = cagedItem(cage)
		if item and not keep[item.ItemUID] then
			payPending(userId, data, cageId)
			clearSlot(userId, cage)
			keep[item.ItemUID] = nil
			InventoryService.addItem(userId, item)
			removed += 1
			fireCageUpdate(userId, cage, 0)
		end
	end

	-- 2. The best inventory dinosaurs move into the free slots
	for _, entry in candidates do
		if entry.CageID == nil and keep[entry.Item.ItemUID] then
			-- the same limit as placing by hand (never past `capacity` above)
			local slot = freeSlotWithin(userId, capacity)
			if not slot then break end
			if CarryingService and CarryingService.getCarriedUID(userId) == entry.Item.ItemUID then
				CarryingService.clearCarriedItem(userId)
			end
			local item = InventoryService.removeItem(userId, entry.Item.ItemUID)
			if item then
				local cage = getOrCreateCageData(userId, slot)
				if cage then
					fillSlot(userId, cage, item)
					added += 1
					fireCageUpdate(userId, cage, 0)
				else
					InventoryService.addItem(userId, item) -- never lose it
				end
			end
		end
	end

	fireMoneyUpdate(userId, data)
	print(string.format("[CageService] Player %d equipped best dinosaurs (+%d / -%d).", userId, added, removed))
	return true, { Added = added, Removed = removed }
end

--- Called after the cage level changes (and on load): dress the cage in its level's
--- skin, re-spread the dinosaurs over the grid and tell the client the new capacity.
--- Caged dinosaurs are only re-drawn, never removed.
function CageService.onCapacityChanged(userId: number)
	local data = DataService and DataService.getPlayerData(userId)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		player:SetAttribute("CageCapacity", CageService.getCapacity(userId))
		player:SetAttribute("CageLevel", CageConfig.getLevel(data))
		player:SetAttribute("CageCount", CageService.countDinosaurs(userId))
	end
	if not data or not PlotService then return end
	local structure = PlotService.findStructure(userId, "Cage")
	CageSkins.apply(structure, CageConfig.getLevel(data))
	for cageId, cage in data.CageAssignments do
		local item = cagedItem(cage)
		if item then
			spawnCageVisual(userId, cageId, item, structure)
		end
	end
	CageService.syncEggVisuals(userId)
	local any = data.CageAssignments["CAGE_1"] or getOrCreateCageData(userId, "CAGE_1")
	if any then
		fireCageUpdate(userId, any, CageService.calculatePendingIncome(userId, any.CageID))
	end
end

--- Buys the next cage level (CageConfig.Tiers): one level at a time, charging that
--- level's Cost; capacity and skin change together. Returns ok, message.
function CageService.upgradeCage(userId: number): (boolean, string)
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return false, "Player data not found" end
	local level = CageConfig.getLevel(data)
	local nextTier = CageConfig.getNextTier(level)
	if not nextTier then
		return false, "Your cage is at max level"
	end
	if data.Money < nextTier.Cost then
		return false, "Not enough money"
	end

	data.Money -= nextTier.Cost
	data.CageLevel = nextTier.Level
	fireMoneyUpdate(userId, data)
	CageService.onCapacityChanged(userId)

	print(string.format("[CageService] Player %d upgraded the cage to level %d for $%d.", userId, nextTier.Level, nextTier.Cost))
	return true, string.format("Cage upgraded to Level %d: %s (%d dinosaurs)", nextTier.Level, nextTier.Name, nextTier.Capacity)
end

--- Snapshot the Cage Manager panel draws.
function CageService.getManagerState(userId: number): any
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return nil end
	local capacity = CageService.getCapacity(userId)
	local level = CageConfig.getLevel(data)
	local tier = CageConfig.getTier(level)
	local nextTier = CageConfig.getNextTier(level)
	local cages = {}
	for cageId, cage in data.CageAssignments or {} do
		local item = cagedItem(cage)
		if item then
			table.insert(cages, {
				CageID = cageId,
				Slot = slotIndex(cageId),
				DinosaurID = item.DinosaurID,
				Name = ItemUtils.getDisplayName(item),
				Rarity = item.Rarity,
				Quality = item.Quality,
				SizeTier = ItemUtils.getSizeTier(item),
				SkinTier = ItemUtils.getSkinTier(item),
				IncomePerSecond = ItemUtils.getDinosaurIncomePerSecond(item)
					* UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(data, "INCOME"))
					* QuestConfig.chainMultiplier(data),
				SellPrice = if ItemUtils.isBoss(item) then 0 else ItemUtils.getDinosaurSellPrice(item),
				Boss = ItemUtils.isBoss(item),
				Pending = CageService.calculatePendingIncome(userId, cageId),
			})
		end
	end
	-- best earners first (the panel lists them in this order); same income → slot order
	table.sort(cages, function(a, b)
		if a.IncomePerSecond ~= b.IncomePerSecond then
			return a.IncomePerSecond > b.IncomePerSecond
		end
		return a.Slot < b.Slot
	end)
	local inventoryDinos = 0
	for _, item in data.Inventory do
		if item.ItemType == "Dinosaur" then inventoryDinos += 1 end
	end
	return {
		Count = #cages,
		Capacity = capacity,
		CageLevel = level,
		MaxLevel = CageConfig.MaxLevel,
		CageName = tier.Name,
		CanUpgrade = nextTier ~= nil,
		UpgradeCost = if nextTier then nextTier.Cost else nil,
		NextCapacity = if nextTier then nextTier.Capacity else nil,
		NextSkin = if nextTier then CageConfig.Skins[nextTier.Skin].DisplayName else nil,
		Money = data.Money,
		Cages = cages,
		InventoryDinosaurs = inventoryDinos,
	}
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

	-- income is collected on the plot's pad, not at the cage (templates saved earlier
	-- may still carry the old prompt)
	local old = basePart:FindFirstChild("CageCollectPrompt")
	if old then old:Destroy() end

	if not basePart:FindFirstChild("CagePlacementPrompt") then
		local placePrompt = Instance.new("ProximityPrompt")
		placePrompt.Name = "CagePlacementPrompt"
		placePrompt.ActionText = "Place Dinosaur"
		placePrompt.ObjectText = "Dinosaur Cage"
		placePrompt.HoldDuration = 0.5
		placePrompt.MaxActivationDistance = 12
		placePrompt.RequiresLineOfSight = false
		placePrompt.Parent = basePart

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
	local retrievePrompt = basePart:FindFirstChild("CageRetrievePrompt") :: ProximityPrompt?
	if placePrompt then
		placePrompt.KeyboardKeyCode = Enum.KeyCode.E
		placePrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	end
	if retrievePrompt then
		retrievePrompt.KeyboardKeyCode = Enum.KeyCode.R
		retrievePrompt.GamepadKeyCode = Enum.KeyCode.ButtonB
		-- No client handler or remote calls CageService.retrieveDinosaur yet, so this
		-- prompt would do nothing. Keep it hidden until retrieval is wired up.
		retrievePrompt.Enabled = false
	end
end

-- Each plot gets one cage from PlotService; its capacity comes from the cage level (CageConfig).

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
				local multiplier = require(script.Parent.FriendService).getIncomeMultiplier(owner)
				if amount then amount.Text = "$" .. math.floor(total * multiplier) end
				if hint then
					local friends = if multiplier > 1 then string.format(" (+%d%% friends)", math.floor((multiplier - 1) * 100 + 0.5)) else ""
					hint.Text = (if total > 0 then "Step here to collect" else "Dinosaur income appears here") .. friends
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

		-- Eggs: the client raycasts the click on the cage floor (a held Tool stops
		-- ClickDetectors) and sends the cage and the point; placeEggAt checks both.
		local placeEggRemote = remoteEventsFolder:WaitForChild("RequestPlaceEgg", 5) :: RemoteEvent?
		if placeEggRemote then
			local lastEggClick: { [number]: number } = {}
			Players.PlayerRemoving:Connect(function(p: Player) lastEggClick[p.UserId] = nil end)
			placeEggRemote.OnServerEvent:Connect(function(player: Player, cageInst: any, pos: any)
				local now = os.clock()
				if now - (lastEggClick[player.UserId] or 0) < 0.3 then return end
				lastEggClick[player.UserId] = now
				if typeof(cageInst) ~= "Instance" then
					fireCageError(player, "Invalid structure")
					return
				end
				local success, result = CageService.placeEggAt(player.UserId, cageInst, pos)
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

	-- Cage Manager panel: every call returns { Success, Message, State }.
	local remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	if remoteFunctions then
		local lastCall: { [number]: number } = {}
		local function bind(name: string, action: (player: Player, arg: any) -> (boolean, string))
			local remote = remoteFunctions:WaitForChild(name, 5) :: RemoteFunction?
			if not remote then return end
			remote.OnServerInvoke = function(player: Player, arg: any)
				local now = os.clock()
				if name ~= "GetCageManager" then
					if now - (lastCall[player.UserId] or 0) < 0.3 then
						return { Success = false, Message = "Too fast", State = CageService.getManagerState(player.UserId) }
					end
					lastCall[player.UserId] = now
				end
				local ok, message = action(player, arg)
				return { Success = ok, Message = message, State = CageService.getManagerState(player.UserId) }
			end
		end
		bind("GetCageManager", function()
			return true, ""
		end)
		bind("SellCagedDinosaur", function(player, cageId)
			local ok, result = CageService.sellCagedDinosaur(player.UserId, cageId)
			if ok then
				return true, string.format("Dinosaur sold for $%d", result)
			end
			return false, tostring(result)
		end)
		bind("EquipBestDinosaurs", function(player)
			local ok, result = CageService.equipBestDinosaurs(player.UserId)
			if not ok then return false, tostring(result) end
			if result.Added == 0 and result.Removed == 0 then
				return true, "Your best dinosaurs are already in the cage"
			end
			return true, string.format("%d dinosaur(s) placed in the cage", result.Added)
		end)
		bind("UpgradeCage", function(player)
			return CageService.upgradeCage(player.UserId)
		end)
		Players.PlayerRemoving:Connect(function(player)
			lastCall[player.UserId] = nil
		end)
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
		-- Old saves (from the "+1 slot" system) may hold more dinosaurs than their cage
		-- level allows: they all stay caged and earning (layoutSize spreads them out);
		-- placing is blocked until the count drops below the capacity.
		for cageId, cage in data.CageAssignments do
			if cage.DinosaurID then
				-- (their models are spawned by onCapacityChanged below, after the skin)
				-- Profiles from before the Index: species already caged count as discovered
				-- (registerDiscovery pays each one once, then never again).
				CageService.registerDiscovery(userId, cage.DinosaurID)
				-- ...and their variants fill the Variant Album
				if cage.DinosaurItem then
					CageService.registerVariant(userId, cage.DinosaurItem)
				end
			end
		end
		-- Initial Index sync (the client also reads it from PlayerDataLoaded)
		fireIndexUpdate(userId, data, nil, nil)
		-- skin of the cage level + CageCapacity / CageLevel attributes for the client
		CageService.onCapacityChanged(userId)
	end)

	-- On leave, only remove visuals. The cage data stays in PlayerData and is saved.
	Players.PlayerRemoving:Connect(function(player)
		clearPlayerVisuals(player.UserId)
		lastPadTouch[player.UserId] = nil
		incomeXPRemainder[player.UserId] = nil
		incomeXPAllowance[player.UserId] = nil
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

