--!strict
--[[
	DiggingService
	Authoritative server service for excavation.
	
	Responsibilities:
	  1. Validates player excavation requests (distance, level, zone, dig time, shovel).
	  2. Rolls random fossil rewards based on zone pools, rarity weights, and luck.
	  3. Adds discovered fossils to the player's inventory via InventoryService.
	  4. Awards XP and tracks player excavation statistics.
	  5. Manages and auto-provisions physical excavation spots in Workspace.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")

-- Shared modules & configs
local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)

local DiggingService = {}

-- Server service dependencies
local DataService = nil
local InventoryService = nil

-- Remotes
local remoteEventsFolder: Folder? = nil
local requestExcavationRemote: RemoteEvent? = nil
local excavationResultRemote: RemoteEvent? = nil
local xpUpdatedRemote: RemoteEvent? = nil
local levelUpdatedRemote: RemoteEvent? = nil

-- Last dig per player: UserId -> os.clock() timestamp
local lastExcavationTimes: { [number]: number } = {}

-- Constants
local MAX_INTERACTION_DISTANCE = 16 -- Maximum studs between player and spot
local EXCAVATION_SPOT_TAG = "ExcavationSpot"
local DIG_TIME_MARGIN = 0.75
local DIG_SECONDS_ATTRIBUTE = "DigSeconds" -- the hold time the player's dig prompts use

-------------------------------------------------------------------------
-- INTERNAL HELPERS
-------------------------------------------------------------------------

--- Determines spot position from Part or Model.
local function getSpotPosition(spot: Instance): Vector3?
	if spot:IsA("BasePart") then
		return spot.Position
	elseif spot:IsA("Model") then
		local primary = spot.PrimaryPart or spot:FindFirstChildWhichIsA("BasePart")
		return if primary then primary.Position else nil
	end
	return nil
end

--- How long this player's dig takes now: the shovel, the Dig Accelerator upgrade, a
--- new player's first digs and event dig speed. No wait follows a dig.
local function getDigSeconds(playerData: any): number
	local EventService = require(script.Parent.EventService)
	local factor = UpgradeConfig.digCooldownMultiplier(UpgradeConfig.getLevel(playerData, "DIG_SPEED"))
	if playerData.Onboarding and not playerData.Onboarding.Done then
		factor *= EconomyConfig.OnboardingDigCooldownFactor
	end
	return EquipmentConfig.getDigSeconds(playerData.Equipment.ActiveShovel, factor, EventService.getDigSpeed())
end
--- The dig's luck multiplier (zone luck + shovel LuckBonus); 1 = base chances.
local function getLuck(zoneInfo: ZoneConfig.ZoneInfo, shovelInfo: EquipmentConfig.EquipmentInfo): number
	return math.max(0.1, zoneInfo.LuckMultiplier + (shovelInfo.LuckBonus * 0.1))
end

--- Server-authoritative random fossil selection based on zone pool, rarity weights, and luck.
local function rollFossil(zoneInfo: ZoneConfig.ZoneInfo, shovelInfo: EquipmentConfig.EquipmentInfo, rarityLuck: number?): string?
	local available = zoneInfo.AvailableFossils
	if #available == 0 then
		return nil
	end

	-- Calculate total effective luck (× the Fossil Radar upgrade)
	local luckMultiplier = getLuck(zoneInfo, shovelInfo) * (rarityLuck or 1)

	-- Build weighted candidate list
	local candidates: { { fossilId: string, weight: number } } = {}
	local totalWeight = 0

	for _, fossilId in available do
		local fossil = FossilConfig.getFossil(fossilId)
		if fossil then
			local rarity = RarityConfig.getRarity(fossil.Rarity)
			local zoneWeight = if zoneInfo.FossilWeights then zoneInfo.FossilWeights[fossilId] else nil
			local baseWeight = zoneWeight or (if rarity then rarity.Weight else 10)

			-- Apply zone rarity multiplier if defined (zone weights already include it)
			local zoneMultiplier = if zoneWeight == nil and zoneInfo.RarityMultipliers and zoneInfo.RarityMultipliers[fossil.Rarity]
				then zoneInfo.RarityMultipliers[fossil.Rarity]
				else 1.0

			-- Luck bonus increases chances of rarer items
			local order = if rarity then rarity.Order else 1
			local luckBonus = if order > 1 then (luckMultiplier - 1.0) * (order * 0.25) else 0
			local effectiveWeight = math.max(0.01, (baseWeight * zoneMultiplier) * (1.0 + luckBonus))

			table.insert(candidates, {
				fossilId = fossilId,
				weight = effectiveWeight,
			})
			totalWeight += effectiveWeight
		end
	end

	if totalWeight <= 0 or #candidates == 0 then
		-- Fallback to first available fossil
		return available[1]
	end

	-- Weighted random roll
	local roll = Random.new():NextNumber(0, totalWeight)
	local accumulated = 0

	for _, candidate in candidates do
		accumulated += candidate.weight
		if roll <= accumulated then
			return candidate.fossilId
		end
	end

	return candidates[#candidates].fossilId
end

--- The ZoneID of a dig spot. The client sends the part holding the prompt (a dirt
--- mound's "Mound" part), while the attribute sits on the spot model, so look upwards.
function DiggingService.getZoneIdOf(inst: Instance): string?
	local node: Instance? = inst
	while node and node ~= workspace do
		local id = node:GetAttribute("ZoneID")
		if typeof(id) == "string" and id ~= "" then
			return id
		end
		node = node.Parent
	end
	return nil
end

-------------------------------------------------------------------------
-- EXCAVATION REQUEST HANDLER
-------------------------------------------------------------------------

local function handleRequestExcavation(player: Player, spot: Instance)
	if not player or not spot then return end

	-- 1. Validate spot existence and location
	-- Only a real dig spot: something in Workspace.DigZones that holds the dig prompt
	-- (one of a spot's DirtMound_* mounds), never any other part.
	local digZones = workspace:FindFirstChild("DigZones")
	if typeof(spot) ~= "Instance" or not digZones or not spot:IsDescendantOf(digZones)
		or not spot:FindFirstChild("ExcavatePrompt") then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Invalid excavation spot.",
			})
		end
		return
	end

	-- Mounds are per player: only one of this player's active mounds can be dug
	local MoundService = require(script.Parent.MoundService)
	local onMound = spot.Parent ~= nil and spot.Parent:GetAttribute("DigMound") == true
	if onMound and not MoundService.getAvailableMound(spot, player.UserId) then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "This spot was already dug.",
			})
		end
		return
	end

	local spotPos = getSpotPosition(spot)
	if not spotPos then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Excavation spot has no physical position.",
			})
		end
		return
	end

	-- 2. Validate distance from player character
	local character = player.Character
	if not character then return end
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then return end

	local distance = (rootPart.Position - spotPos).Magnitude
	if distance > MAX_INTERACTION_DISTANCE then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Too far from excavation spot.",
			})
		end
		return
	end

	-- 3. Validate player data
	local playerData = DataService.getPlayerData(player.UserId)
	if not playerData then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Player data not loaded.",
			})
		end
		return
	end

	-- 4. Identify zone and validate player access
	local zoneId = DiggingService.getZoneIdOf(spot)
	if not zoneId then
		zoneId = "BEGINNER_SITE"
	end

	local zoneInfo = ZoneConfig.getZone(zoneId)
	if not zoneInfo then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Unknown excavation zone.",
			})
		end
		return
	end

	if not table.find(playerData.UnlockedZones, zoneId) then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Excavation zone is not unlocked.",
			})
		end
		return
	end

	-- Only the Beginner site is open without buying it, so the level matters there; a
	-- zone the player already unlocked stays open even if its RequiredLevel was raised.
	if zoneInfo.UnlockCost == 0 and playerData.Level < zoneInfo.RequiredLevel then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = string.format("Level %d required for this zone.", zoneInfo.RequiredLevel),
			})
		end
		return
	end

	-- 5. Validate shovel equipment
	local shovelId = playerData.Equipment.ActiveShovel
	local shovelInfo = EquipmentConfig.getEquipment(shovelId)
	if not shovelInfo or shovelInfo.Type ~= "Shovel" then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "No shovel equipped.",
			})
		end
		return
	end

	-- 6. Two digs can never come closer than the time one takes (the client holds that
	-- long before asking; the margin covers network jitter)
	local EventService = require(script.Parent.EventService)
	local onboarding = playerData.Onboarding
	local newPlayer = onboarding and not onboarding.Done
	local lastDig = lastExcavationTimes[player.UserId] or 0
	if os.clock() - lastDig < getDigSeconds(playerData) * DIG_TIME_MARGIN then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Digging too fast.",
			})
		end
		return
	end

	lastExcavationTimes[player.UserId] = os.clock()
	-- 7. Roll fossil reward
	-- Park Upgrade "Fossil Radar" lifts the rarity luck only (not size / skin)
	local chosenFossilId = rollFossil(zoneInfo, shovelInfo,
		UpgradeConfig.luckMultiplier(UpgradeConfig.getLevel(playerData, "LUCK")))
	if not chosenFossilId then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "No fossils available in this zone.",
			})
		end
		return
	end

	-- Size and skin are rolled here only (server), with the same luck as the fossil
	-- Events add luck (meteor shower) and boost special skins (prismatic weekend)
	local luck = getLuck(zoneInfo, shovelInfo) + EventService.getLuckBonus()
	local sizeTier = VariantConfig.rollSize(luck)
	local skinTier = VariantConfig.rollSkin(luck, nil, EventService.getSkinBoost())
	-- A new player's first fossil is at least Large and Silver: a great first reveal
	if newPlayer and onboarding.Digs == 0 then
		if VariantConfig.getSize(sizeTier).Order < VariantConfig.getSize("Large").Order then
			sizeTier = "Large"
		end
		if VariantConfig.getSkin(skinTier).Order < VariantConfig.getSkin("Silver").Order then
			skinTier = "Silver"
		end
	end
	-- One-time find (the 35th dig ever: Titanic Prismatic)
	local gift = EconomyConfig.getGuaranteedDig(playerData.Statistics.TotalFossilsExcavated)
	if gift then
		sizeTier, skinTier = gift.SizeTier, gift.SkinTier
	end
	local fossilItem = ItemUtils.createFossilItem(chosenFossilId, {
		SizeTier = sizeTier,
		SkinTier = skinTier,
	})
	if fossilItem then
		fossilItem.ZoneID = zoneInfo.ZoneID -- zone XP bonus for cleaning / extracting it later
	end
	if not fossilItem then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Failed to generate fossil item.",
			})
		end
		return
	end

	-- 8. Add fossil to player inventory
	local added = InventoryService.addItem(player.UserId, fossilItem)
	if not added then
		if excavationResultRemote then
			excavationResultRemote:FireClient(player, {
				Success = false,
				Reason = "Inventory is full or unavailable.",
			})
		end
		return
	end

	-- The dug mound vanishes for this player and a new one appears for them elsewhere
	if onMound then
		MoundService.consume(spot, player.UserId)
	end

	-- First time this player digs this fossil type: the client plays the big reveal
	playerData.DiscoveredFossils = playerData.DiscoveredFossils or {}
	local firstDiscovery = not playerData.DiscoveredFossils[fossilItem.ConfigID]
	playerData.DiscoveredFossils[fossilItem.ConfigID] = true

	-- 9. Award XP & update statistics
	-- more XP for rarer and bigger fossils, and in later zones (ZoneConfig XPMultiplier)
	local xpGained = UpgradeConfig.scaleXP(playerData, EconomyConfig.getExcavationXP(fossilItem) * ItemUtils.getZoneXPMultiplier(fossilItem))
	playerData.XP += xpGained
	playerData.Statistics.TotalFossilsExcavated += 1
	-- per zone, for the NPC missions ("dig 8 in the Desert Canyon")
	local zoneDigs = playerData.Statistics.ZoneDigs or {}
	playerData.Statistics.ZoneDigs = zoneDigs
	zoneDigs[zoneInfo.ZoneID] = (zoneDigs[zoneInfo.ZoneID] or 0) + 1
	if newPlayer then
		onboarding.Digs += 1
		if onboarding.Digs >= EconomyConfig.OnboardingDigs then
			onboarding.Done = true
		end
	end

	if xpUpdatedRemote then
		xpUpdatedRemote:FireClient(player, playerData.XP)
	end

	-- Check for level up
	if EconomyConfig.syncLevel(playerData) then
		if levelUpdatedRemote then
			levelUpdatedRemote:FireClient(player, playerData.Level)
		end
		print(string.format("[DiggingService] Player %s leveled up to Level %d!", player.Name, playerData.Level))
	end

	-- 10. Notify client of success
	if excavationResultRemote then
		excavationResultRemote:FireClient(player, {
			Success = true,
			FossilItem = fossilItem,
				XP = xpGained,
			FirstDiscovery = firstDiscovery,
		})
	end

	-- A first discovery of a Rare+ fossil, or a rare size/skin, is announced to the
	-- whole server (one banner, not two)
	local AnnounceService = require(script.Parent.AnnounceService)
	if not (firstDiscovery and AnnounceService.firstDiscovery(player.UserId, fossilItem)) then
		AnnounceService.rareFind(player.UserId, fossilItem, "Dig")
	end

	print(string.format("[DiggingService] Player %s excavated %s (%s) from %s",
		player.Name, fossilItem.ConfigID, fossilItem.Rarity, zoneInfo.Name))
end

-------------------------------------------------------------------------
-- PROXIMITY PROMPT & SPOT ATTACHMENT
-------------------------------------------------------------------------

--- Attaches an interaction ProximityPrompt to an excavation spot if not present.
function DiggingService.attachPromptToSpot(spot: Instance)
	-- Spots built from dirt mounds already carry their prompts (one per mound).
	for _, d in spot:GetDescendants() do
		if d:IsA("ProximityPrompt") and d.Name == "ExcavatePrompt" then return end
	end
	local parentPart: BasePart? = nil
	if spot:IsA("BasePart") then
		parentPart = spot
	elseif spot:IsA("Model") then
		parentPart = spot.PrimaryPart or spot:FindFirstChildWhichIsA("BasePart")
	end

	if not parentPart then return end

	local existingPrompt = parentPart:FindFirstChildWhichIsA("ProximityPrompt")
	if not existingPrompt then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ExcavatePrompt"
		prompt.ActionText = "Excavate Fossil"
		prompt.ObjectText = "Fossil Dig Spot"
		prompt.HoldDuration = 1.0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = parentPart
	end
end

--- Auto-provisions a default excavation spot in Workspace if none exists.
function DiggingService.setupDefaultSpots()
	local digZonesFolder = workspace:FindFirstChild("DigZones")
	if not digZonesFolder then
		digZonesFolder = Instance.new("Folder")
		digZonesFolder.Name = "DigZones"
		digZonesFolder.Parent = workspace
	end

	-- Check if any spots already exist in Workspace or tagged
	local taggedSpots = CollectionService:GetTagged(EXCAVATION_SPOT_TAG)
	local folderSpots = digZonesFolder:GetChildren()

	if #taggedSpots == 0 and #folderSpots == 0 then
		-- Create a default physical excavation spot for the MVP Beginner Site
		local spot = Instance.new("Part")
		spot.Name = "BeginnerExcavationSpot"
		spot.Size = Vector3.new(6, 0.8, 6)
		spot.Position = Vector3.new(0, 0.4, 16)
		spot.Anchored = true
		spot.CanCollide = true
		spot.Material = Enum.Material.Ground
		spot.Color = Color3.fromRGB(115, 80, 45)
		spot:SetAttribute("ZoneID", "BEGINNER_SITE")
		spot.Parent = digZonesFolder

		CollectionService:AddTag(spot, EXCAVATION_SPOT_TAG)
		DiggingService.attachPromptToSpot(spot)
		print("[DiggingService] Auto-provisioned default Beginner Excavation Spot at (0, 0.4, 16).")
	else
		-- Attach prompts to existing spots
		for _, spot in taggedSpots do
			DiggingService.attachPromptToSpot(spot)
		end
		for _, spot in folderSpots do
			if spot:IsA("BasePart") or spot:IsA("Model") then
				CollectionService:AddTag(spot, EXCAVATION_SPOT_TAG)
				DiggingService.attachPromptToSpot(spot)
			end
		end
	end
end

-------------------------------------------------------------------------
-- SHOVEL IN HAND (cosmetic: the equipped shovel's model is on the character while the
-- player holds a dig prompt; DigAnimator on each client moves it and poses the body).
-- Driven by the server's own prompt events, so there is no remote to abuse.
-------------------------------------------------------------------------

local SHOVEL_NAME = "DigShovel"
local shovelTokens: { [Player]: number } = {}

local function removeShovel(player: Player)
	local character = player.Character
	local old = character and character:FindFirstChild(SHOVEL_NAME)
	if old then old:Destroy() end
end

local function giveShovel(player: Player)
	local character = player.Character
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) :: BasePart?
	if not hand then return end
	local data = DataService and DataService.getPlayerData(player.UserId)
	local shovelId = data and data.Equipment.ActiveShovel or "BASIC_SHOVEL"
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local shovels = assets and assets:FindFirstChild("Shovels")
	local template = shovels and (shovels:FindFirstChild(shovelId) or shovels:FindFirstChild("BASIC_SHOVEL"))
	if not template then return end

	local current = character:FindFirstChild(SHOVEL_NAME)
	if current and current:GetAttribute("ShovelID") == template.Name then return end
	if current then current:Destroy() end

	local model = template:Clone()
	model.Name = SHOVEL_NAME
	model:SetAttribute("ShovelID", template.Name)
	local handle = model:FindFirstChild("Handle") :: BasePart?
	if not handle then model:Destroy() return end
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.Massless = true
		end
	end
	-- R15: welded to the root, and every client's DigAnimator moves it with the arms on the
	-- shaft. R6 just holds it like a Tool.
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local weld = Instance.new("Weld")
	if hand.Name == "RightHand" and root then
		weld.Part0 = root
		weld.C0 = CFrame.new(0.3, 0, -1.4) * CFrame.Angles(math.rad(35), 0, 0)
	else
		weld.Part0 = hand
		weld.C0 = CFrame.new(0, -hand.Size.Y / 2, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
		weld.C1 = CFrame.new(0, tonumber(template:GetAttribute("GripY")) or 0, 0)
	end
	weld.Part1 = handle
	weld.Parent = handle
	model.Parent = character
end

-- also used by the plot's AFK dig spot (TrainingService)
DiggingService.giveShovel = giveShovel
DiggingService.removeShovel = removeShovel

local function onHoldBegan(prompt: ProximityPrompt, player: Player)
	if prompt.Name ~= "ExcavatePrompt" then return end
	shovelTokens[player] = (shovelTokens[player] or 0) + 1
	giveShovel(player)
end

--- Put the shovel away a moment after the dig (the client keeps digging ~0.8 s).
local function putAway(player: Player, after: number)
	local token = (shovelTokens[player] or 0) + 1
	shovelTokens[player] = token
	task.delay(after, function()
		if shovelTokens[player] == token then
			removeShovel(player)
		end
	end)
end

-------------------------------------------------------------------------
-- SERVICE INITIALIZATION
-------------------------------------------------------------------------

function DiggingService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)

	remoteEventsFolder = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if remoteEventsFolder then
		requestExcavationRemote = remoteEventsFolder:WaitForChild("RequestExcavation", 5) :: RemoteEvent?
		excavationResultRemote = remoteEventsFolder:WaitForChild("ExcavationResult", 5) :: RemoteEvent?
		xpUpdatedRemote = remoteEventsFolder:WaitForChild("XPUpdated", 5) :: RemoteEvent?
		levelUpdatedRemote = remoteEventsFolder:WaitForChild("LevelUpdated", 5) :: RemoteEvent?

		if requestExcavationRemote then
			requestExcavationRemote.OnServerEvent:Connect(handleRequestExcavation)
		end
	end

	-- Listen for dynamically added excavation spots
	CollectionService:GetInstanceAddedSignal(EXCAVATION_SPOT_TAG):Connect(function(spot)
		DiggingService.attachPromptToSpot(spot)
	end)

	-- Auto-provision spots
	DiggingService.setupDefaultSpots()

	-- Shovel in hand while digging
	local ProximityPromptService = game:GetService("ProximityPromptService")
	ProximityPromptService.PromptButtonHoldBegan:Connect(onHoldBegan)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt, player)
		if prompt.Name == "ExcavatePrompt" then putAway(player, 1.0) end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
		if prompt.Name == "ExcavatePrompt" then putAway(player, 1.0) end
	end)

	-- Forget dig times when players leave
	Players.PlayerRemoving:Connect(function(player)
		lastExcavationTimes[player.UserId] = nil
		shovelTokens[player] = nil
	end)

	-- the dig time follows the shovel, upgrades and events (an unchanged value costs nothing)
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				local data = DataService.getPlayerData(player.UserId)
				if data then
					player:SetAttribute(DIG_SECONDS_ATTRIBUTE, getDigSeconds(data))
				end
			end
			task.wait(0.5)
		end
	end)

	print("[DiggingService] Initialized.")
end

return DiggingService

