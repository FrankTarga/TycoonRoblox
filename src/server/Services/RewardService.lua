--!strict
--[[
	RewardService
	Retention rewards (RewardConfig):

	  - Daily reward: one claim per UTC day. Claiming on the day after the last claim
	    keeps the streak (day 1 … 7, then the cycle repeats); missing a day restarts it.
	  - Promo codes: each code once per player (PlayerData.RedeemedCodes), optional expiry.
	  - Welcome back: on join, if the player was away (PlayerData.LastSeen, written on every
	    save) the client is told how long and how much income waits in the cages.

	Rewards give money and/or dirty fossils (from the unlocked zones, with a rolled size of
	at least MinSize and an optional forced skin). Everything is decided on the server.

	RemoteFunctions: GetDaily() → status; ClaimDaily() → result; RedeemCode(code) → result.
	RemoteEvent WelcomeBack → { Away, Pending } (owner only).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local RewardConfig = require(ReplicatedStorage.Configurations.RewardConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local RewardService = {}

local DataService = nil
local InventoryService = nil

local moneyRemote: RemoteEvent? = nil
local welcomeRemote: RemoteEvent? = nil

-- Clock used for days (a test hook can shift it)
local clockOffset = 0
local function now(): number
	return os.time() + clockOffset
end

--- TEST HOOK: moves the reward clock by `seconds` (simulates days passing).
function RewardService.shiftClock(seconds: number)
	clockOffset += seconds
end

local function today(): number
	return math.floor(now() / RewardConfig.DayLength)
end

-------------------------------------------------------------------------
-- GRANTING
-------------------------------------------------------------------------

--- Fossils the player can dig (from their unlocked zones).
local function fossilPool(data: Types.PlayerData): { string }
	local pool: { string } = {}
	local seen = {}
	for _, zoneId in data.UnlockedZones do
		local zone = ZoneConfig.getZone(zoneId)
		if zone then
			for _, fossilId in zone.AvailableFossils do
				if not seen[fossilId] then
					seen[fossilId] = true
					table.insert(pool, fossilId)
				end
			end
		end
	end
	if #pool == 0 then
		table.insert(pool, "IGUANODON_THUMB")
	end
	return pool
end

--- Gives a reward. Returns the money actually paid and the fossils added.
function RewardService.grant(userId: number, reward: RewardConfig.Reward, money: number?): (number, { Types.ItemData })
	local data = DataService.getPlayerData(userId)
	if not data then return 0, {} end
	local paid = math.floor(money or reward.Money or 0)
	if paid > 0 then
		data.Money += paid
		data.Statistics.TotalMoneyEarned += paid
		local player = Players:GetPlayerByUserId(userId)
		if player and moneyRemote then
			moneyRemote:FireClient(player, data.Money)
		end
	end
	local fossils: { Types.ItemData } = {}
	local spec = reward.Fossil
	if spec then
		local pool = fossilPool(data)
		local rng = Random.new()
		for _ = 1, spec.Count do
			local size = VariantConfig.rollSize(1, rng)
			if spec.MinSize and VariantConfig.getSize(size).Order < VariantConfig.getSize(spec.MinSize).Order then
				size = spec.MinSize
			end
			local skin = spec.Skin or VariantConfig.rollSkin(1, rng)
			local item = ItemUtils.createFossilItem(pool[rng:NextInteger(1, #pool)], { SizeTier = size, SkinTier = skin })
			if item and InventoryService.addItem(userId, item) then
				table.insert(fossils, item)
				require(script.Parent.AnnounceService).rareFind(userId, item, "Reward")
			end
		end
	end
	-- a finished dinosaur (promo codes): built like a hatched one, so it is a normal item
	local dinoSpec = reward.Dinosaur
	if dinoSpec then
		local fossilInfo = FossilConfig.getFossilsByDinosaur(dinoSpec.DinosaurID)[1]
		local fossil = if fossilInfo then ItemUtils.createFossilItem(fossilInfo.FossilID, { SizeTier = dinoSpec.SizeTier, SkinTier = dinoSpec.SkinTier }) else nil
		if fossil then
			fossil.IsCleaned = true
			fossil.Quality = 100
			local egg = ItemUtils.createEggItem(fossil)
			local dino = if egg then ItemUtils.createDinosaurItem(egg) else nil
			if dino and InventoryService.addItem(userId, dino) then
				table.insert(fossils, dino)
				-- Dinosaur Index: the first of a species pays its discovery reward (once), as a hatch does
				require(script.Parent.CageService).registerDiscovery(userId, dinoSpec.DinosaurID)
			end
		end
	end
	return paid, fossils
end

local function describeGrant(paid: number, fossils: { Types.ItemData }): string
	local parts = {}
	if paid > 0 then
		table.insert(parts, ItemUtils.formatMoney(paid))
	end
	for _, item in fossils do
		table.insert(parts, ItemUtils.getDisplayName(item))
	end
	return table.concat(parts, " + ")
end

-------------------------------------------------------------------------
-- DAILY REWARD
-------------------------------------------------------------------------

--- Money of a daily reward for this player (scaled by level).
local function dailyMoney(data: Types.PlayerData, reward: RewardConfig.Reward): number
	return math.floor((reward.Money or 0) * (1 + (data.Level - 1) * RewardConfig.DailyMoneyPerLevel))
end

--- The daily reward status: which day of the cycle the next claim is, whether it can be
--- claimed now, seconds until the next one, and every day's reward text.
function RewardService.getDailyStatus(userId: number): any
	local data = DataService.getPlayerData(userId)
	if not data then return nil end
	local daily = data.Daily
	local day = today()
	local canClaim = daily.LastClaimDay ~= day
	-- the streak goes on if the last claim was yesterday (or today, already claimed)
	local continuing = daily.LastClaimDay == day - 1 or daily.LastClaimDay == day
	local streak = if continuing then daily.Streak else 0
	local nextStreak = if canClaim then streak + 1 else streak
	local cycleDay = ((nextStreak - 1) % #RewardConfig.Daily) + 1
	local rewards = {}
	for i, reward in RewardConfig.Daily do
		rewards[i] = RewardConfig.describe(reward, if reward.Money then dailyMoney(data, reward) else nil)
	end
	return {
		CanClaim = canClaim,
		Day = cycleDay,                       -- the day being (or just) claimed, 1..7
		Streak = streak,
		NextIn = (day + 1) * RewardConfig.DayLength - now(),
		Rewards = rewards,
	}
end

--- Claims today's reward. Returns ok, message.
function RewardService.claimDaily(userId: number): (boolean, string)
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	local daily = data.Daily
	local day = today()
	if daily.LastClaimDay == day then
		return false, "Already claimed today. Come back tomorrow!"
	end
	daily.Streak = if daily.LastClaimDay == day - 1 then daily.Streak + 1 else 1
	daily.LastClaimDay = day
	local cycleDay = ((daily.Streak - 1) % #RewardConfig.Daily) + 1
	local reward = RewardConfig.Daily[cycleDay]
	local paid, fossils = RewardService.grant(userId, reward, if reward.Money then dailyMoney(data, reward) else nil)
	return true, string.format("Day %d: %s", cycleDay, describeGrant(paid, fossils))
end

-------------------------------------------------------------------------
-- PROMO CODES
-------------------------------------------------------------------------

--- Redeems a promo code (case-insensitive, once per player). Returns ok, message.
function RewardService.redeemCode(userId: number, code: any): (boolean, string)
	if typeof(code) ~= "string" or #code > 40 then
		return false, "Invalid code"
	end
	local key = string.upper((string.gsub(code, "%s", "")))
	local entry = RewardConfig.Codes[key]
	if not entry then
		return false, "Invalid code"
	end
	if entry.Expires and now() > entry.Expires then
		return false, "This code has expired"
	end
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	if data.RedeemedCodes[key] then
		return false, "You already used this code"
	end
	data.RedeemedCodes[key] = true
	local paid, fossils = RewardService.grant(userId, entry.Reward)
	if entry.Reward.Dinosaur and #fossils == 0 then
		-- the dinosaur could not be added (backpack full): the code is not used up
		data.RedeemedCodes[key] = nil
		return false, "Your backpack is full. Make room and try again"
	end
	return true, "Code redeemed: " .. describeGrant(paid, fossils)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function RewardService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	if events then
		moneyRemote = events:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?
		welcomeRemote = events:WaitForChild("WelcomeBack", 5) :: RemoteEvent?
	end

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	if functions then
		local busy: { [number]: boolean } = {}
		local function guarded(player: Player, fn: () -> (boolean, string)): any
			if busy[player.UserId] then return { Success = false, Message = "Please wait" } end
			busy[player.UserId] = true
			local ok, success, message = pcall(fn)
			busy[player.UserId] = nil
			if not ok then
				warn("[RewardService]", success)
				return { Success = false, Message = "Try again" }
			end
			local data = DataService.getPlayerData(player.UserId)
			return {
				Success = success,
				Message = message,
				Money = if data then data.Money else nil,
				Daily = RewardService.getDailyStatus(player.UserId),
			}
		end
		local getDaily = functions:WaitForChild("GetDaily", 5) :: RemoteFunction?
		if getDaily then
			getDaily.OnServerInvoke = function(player: Player)
				return RewardService.getDailyStatus(player.UserId)
			end
		end
		local claim = functions:WaitForChild("ClaimDaily", 5) :: RemoteFunction?
		if claim then
			claim.OnServerInvoke = function(player: Player)
				return guarded(player, function()
					return RewardService.claimDaily(player.UserId)
				end)
			end
		end
		local redeem = functions:WaitForChild("RedeemCode", 5) :: RemoteFunction?
		if redeem then
			redeem.OnServerInvoke = function(player: Player, code: any)
				return guarded(player, function()
					return RewardService.redeemCode(player.UserId, code)
				end)
			end
		end
	end

	-- Welcome back: how long the player was away and the income waiting in their cages
	DataService.onPlayerDataLoaded(function(userId: number, data: Types.PlayerData)
		local lastSeen = data.LastSeen or 0
		local away = os.time() - lastSeen
		if lastSeen <= 0 then return end

		-- Offline income: cages keep earning while the player is away, but only for
		-- EconomyConfig.OfflineIncomeMaxSeconds (2 h). Time beyond that is skipped by
		-- moving each cage's clock forward.
		-- + Park Upgrade "Collection Vault" (15 min per level)
		local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)
		local excess = away - EconomyConfig.OfflineIncomeMaxSeconds
			- UpgradeConfig.offlineBonus(UpgradeConfig.getLevel(data, "STORAGE"))
		if excess > 0 then
			for _, cage in data.CageAssignments do
				if typeof(cage) == "table" and typeof(cage.LastCollectionTime) == "number" and cage.LastCollectionTime < lastSeen + excess then
					cage.LastCollectionTime = math.min(os.time(), cage.LastCollectionTime + excess)
				end
			end
		end

		if away < RewardConfig.WelcomeBackAfter then return end
		task.delay(3, function()
			local player = Players:GetPlayerByUserId(userId)
			if not player or not welcomeRemote then return end
			local CageService = require(script.Parent.CageService)
			local FriendService = require(script.Parent.FriendService)
			local pending = math.floor(CageService.getTotalPendingIncome(userId) * FriendService.getIncomeMultiplier(userId))
			welcomeRemote:FireClient(player, { Away = away, Pending = pending })
		end)
	end)

	print("[RewardService] Initialized.")
end

return RewardService
