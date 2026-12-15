--!strict
--[[
	EggService
	Eggs hatching in the cage (replaces the Dinosaur Incubator).

	  - The DNA Extractor makes Egg items (ItemUtils.createEggItem: same species, rarity,
	    size and skin as the fossil; HatchSeconds fixed then, HatchConfig).
	  - placeCarriedEgg: the egg in the player's hand goes into PlayerData.CageEggs with
	    StartTime = now and Spot = where the player clicked the cage floor (the player
	    clicks the floor holding the egg; CageService.placeEggAt checks the click first).
	    Eggs take no cage slot and earn nothing. Hatching runs on os.time, so it goes on
	    while the player is offline; there is no cap.
	  - open(uid) / openAll(): a ready egg becomes its dinosaur in the inventory. Only then
	    are the hatch XP (EconomyConfig.XPPerHatch), Statistics.TotalDinosaursHatched and
	    the Index discovery (CageService.registerDiscovery, once per species) paid.
	  - Eggs are limited (HatchConfig.MaxEggs, checked by the DNA Extractor) and cannot be
	    traded or sold (TradeService / shops only take other items).

	Client: RemoteFunctions GetEggs / OpenEgg(uid) / OpenAllEggs → { Success, Message, State },
	and RemoteEvent EggsUpdated(State) whenever the eggs change or one becomes ready.
	State = { Eggs = { { UID, Name, DinosaurID, Rarity, SizeTier, SkinTier, StartTime,
	HatchSeconds, Ready } }, Count, Max, InBackpack, Now }.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)

local EggService = {}

local DataService = nil
local InventoryService = nil
local CarryingService = nil
local CageService = nil

local CHECK_INTERVAL = 1
local readySeen: { [number]: number } = {} -- userId → ready eggs at the last push

local function remoteEvent(name: string): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local r = folder and folder:FindFirstChild(name)
	return if r and r:IsA("RemoteEvent") then r else nil
end

local function eggsOf(data: any): { any }
	data.CageEggs = data.CageEggs or {}
	return data.CageEggs
end

local function readyCount(data: any, now: number): number
	local n = 0
	for _, entry in eggsOf(data) do
		if HatchConfig.isReady(entry.StartTime, entry.Item.HatchSeconds or 0, now) then n += 1 end
	end
	return n
end

--- What the "Growing Eggs" window shows.
function EggService.getState(userId: number): any
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return nil end
	local now = os.time()
	local list = {}
	for _, entry in eggsOf(data) do
		local item = entry.Item
		table.insert(list, {
			UID = item.ItemUID,
			Name = ItemUtils.getDisplayName(item),
			DinosaurID = item.DinosaurID,
			Rarity = item.Rarity,
			SizeTier = ItemUtils.getSizeTier(item),
			SkinTier = ItemUtils.getSkinTier(item),
			StartTime = entry.StartTime,
			HatchSeconds = item.HatchSeconds or 0,
			Ready = HatchConfig.isReady(entry.StartTime, item.HatchSeconds or 0, now),
		})
	end
	-- soonest first (ready ones on top)
	table.sort(list, function(a, b)
		return HatchConfig.getFinishTime(a.StartTime, a.HatchSeconds) < HatchConfig.getFinishTime(b.StartTime, b.HatchSeconds)
	end)
	local inBackpack = 0
	for _, item in data.Inventory do
		if item.ItemType == "Egg" then inBackpack += 1 end
	end
	return {
		Eggs = list,
		Count = HatchConfig.countEggs(data),
		Max = HatchConfig.MaxEggs,
		InBackpack = inBackpack,
		Now = now,
	}
end

local function push(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	local remote = remoteEvent("EggsUpdated")
	local state = EggService.getState(userId)
	if player and remote and state then
		remote:FireClient(player, state)
	end
	local data = DataService and DataService.getPlayerData(userId)
	if data then readySeen[userId] = readyCount(data, os.time()) end
end

--- Puts the egg the player is holding in their cage; it starts hatching now.
--- `spot`: where on the cage floor (CageFloor local X/Z, checked by CageService.placeEggAt).
function EggService.placeCarriedEgg(userId: number, spot: { X: number, Z: number }?): (boolean, string)
	if not CarryingService or not DataService then return false, "Services unavailable" end
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	local carried = CarryingService.getCarriedItem(userId)
	if not carried or carried.ItemType ~= "Egg" then
		return false, "Hold an egg to place it"
	end
	local egg = CarryingService.consumeCarriedItem(userId)
	if not egg then return false, "Failed to take the egg" end
	if typeof(egg.HatchSeconds) ~= "number" then
		egg.HatchSeconds = HatchConfig.getHatchSeconds(ItemUtils.getSizeTier(egg), egg.Rarity)
	end
	table.insert(eggsOf(data), { Item = egg, StartTime = os.time(), Spot = spot })
	if CageService then CageService.syncEggVisuals(userId) end
	push(userId)
	print(string.format("[EggService] Player %d placed a %s in the cage (%ds).", userId, ItemUtils.getDisplayName(egg), egg.HatchSeconds))
	return true, "Egg placed! It hatches in the cage"
end

--- Hatch XP and stats for one opened egg (also when the player is offline).
local function rewardHatch(userId: number, data: any)
	data.XP += UpgradeConfig.scaleXP(data, EconomyConfig.XPPerHatch)
	data.Statistics.TotalDinosaursHatched = (data.Statistics.TotalDinosaursHatched or 0) + 1
	local leveled = EconomyConfig.syncLevel(data)
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end
	local xpRemote = remoteEvent("XPUpdated")
	if xpRemote then xpRemote:FireClient(player, data.XP) end
	if leveled then
		local levelRemote = remoteEvent("LevelUpdated")
		if levelRemote then levelRemote:FireClient(player, data.Level) end
	end
end

--- Opens one ready egg: its dinosaur goes to the inventory. Returns ok, message, dinosaur.
local function openOne(userId: number, data: any, uid: string): (boolean, string, any)
	local eggs = eggsOf(data)
	local index: number? = nil
	for i, entry in eggs do
		if entry.Item.ItemUID == uid then index = i break end
	end
	if not index then return false, "Egg not found", nil end
	local entry = eggs[index]
	if not HatchConfig.isReady(entry.StartTime, entry.Item.HatchSeconds or 0) then
		return false, "This egg has not hatched yet", nil
	end
	local dino = ItemUtils.createDinosaurItem(entry.Item)
	if not dino then return false, "Could not hatch this egg", nil end
	-- take the egg out first, so a repeated request can never give the dinosaur twice
	table.remove(eggs, index)
	if not InventoryService.addItem(userId, dino) then
		table.insert(eggs, index, entry)
		return false, "Could not add the dinosaur to your inventory", nil
	end
	rewardHatch(userId, data)
	-- Dinosaur Index: the first of a species pays its discovery reward (once)
	if CageService and dino.DinosaurID then
		CageService.registerDiscovery(userId, dino.DinosaurID)
	end
	local earns = ItemUtils.formatIncomePerSecond(ItemUtils.getPotentialIncomePerSecond(dino))
	return true, string.format("%s hatched! Earns %s", ItemUtils.getDisplayName(dino), earns), dino
end

function EggService.open(userId: number, uid: any): (boolean, string)
	if typeof(uid) ~= "string" then return false, "Invalid egg" end
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	local ok, message = openOne(userId, data, uid)
	if ok and CageService then CageService.syncEggVisuals(userId) end
	push(userId)
	return ok, message
end

--- "Grow All": opens every egg that has hatched. Returns ok, message.
function EggService.openAll(userId: number): (boolean, string)
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return false, "Player data not loaded" end
	local now = os.time()
	local uids = {}
	for _, entry in eggsOf(data) do
		if HatchConfig.isReady(entry.StartTime, entry.Item.HatchSeconds or 0, now) then
			table.insert(uids, entry.Item.ItemUID)
		end
	end
	if #uids == 0 then return false, "No egg is ready yet" end
	local opened = 0
	for _, uid in uids do
		if (openOne(userId, data, uid)) then opened += 1 end
	end
	if CageService then CageService.syncEggVisuals(userId) end
	push(userId)
	if opened == 0 then return false, "Could not open the eggs" end
	return true, string.format("%d egg%s hatched!", opened, if opened == 1 then "" else "s")
end

--- TEST HOOK: makes every egg in the cage ready now.
function EggService.finishAll(userId: number)
	local data = DataService and DataService.getPlayerData(userId)
	if not data then return end
	for _, entry in eggsOf(data) do
		entry.StartTime = os.time() - (entry.Item.HatchSeconds or 0)
	end
end

function EggService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	CageService = require(ServerScriptService.Services.CageService)

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	if functions then
		local lastCall: { [number]: number } = {}
		local function bind(name: string, action: (player: Player, arg: any) -> (boolean, string))
			local remote = functions:WaitForChild(name, 5) :: RemoteFunction?
			if not remote then return end
			remote.OnServerInvoke = function(player: Player, arg: any)
				if name ~= "GetEggs" then
					local now = os.clock()
					if now - (lastCall[player.UserId] or 0) < 0.25 then
						return { Success = false, Message = "Too fast", State = EggService.getState(player.UserId) }
					end
					lastCall[player.UserId] = now
				end
				local ok, message = action(player, arg)
				return { Success = ok, Message = message, State = EggService.getState(player.UserId) }
			end
		end
		bind("GetEggs", function() return true, "" end)
		bind("OpenEgg", function(player, uid) return EggService.open(player.UserId, uid) end)
		bind("OpenAllEggs", function(player) return EggService.openAll(player.UserId) end)
		Players.PlayerRemoving:Connect(function(player)
			lastCall[player.UserId] = nil
			readySeen[player.UserId] = nil
		end)
	end

	DataService.onPlayerDataLoaded(function(userId: number)
		push(userId)
	end)
	-- the backpack count changes as eggs are collected or placed
	InventoryService.onChanged(function(userId: number)
		push(userId)
	end)

	-- tell the client when an egg becomes ready (the window flips it to OPEN)
	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			local now = os.time()
			for _, player in Players:GetPlayers() do
				local data = DataService.getPlayerData(player.UserId)
				if data and readyCount(data, now) ~= (readySeen[player.UserId] or 0) then
					push(player.UserId)
				end
			end
		end
	end)

	print("[EggService] Initialized.")
end

return EggService
