--!strict
--[[
	DeliveryService
	Fossil Delivery (DeliveryConfig): each player has one order for cleaned fossils and
	hands it in at the Dino Trader tent (prompt "DeliverPrompt").

	- The order is saved in PlayerData.Delivery = { FossilID?, ZoneID?, Count, NextAt },
	  so rejoining never rolls another one and the wait keeps running offline.
	- deliver(): every check first; the fossils are taken (the least valuable ones), the
	  order is closed and only then the money and XP are paid, so it pays once.
	- The client gets DeliveryUpdated (what the tracker shows) whenever it changes, and
	  can ask with the RemoteFunction GetDelivery.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DeliveryConfig = require(ReplicatedStorage.Configurations.DeliveryConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
local FossilConfig = require(ReplicatedStorage.Configurations.FossilConfig)
local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)

local DeliveryService = {}

local PROMPT_NAME = "DeliverPrompt"

local DataService = nil
local InventoryService = nil
local CarryingService = nil
local DinoTraderService = nil

local rng = Random.new()

local function remoteEvent(name: string): RemoteEvent?
	local events = ReplicatedStorage:FindFirstChild("RemoteEvents")
	return if events then events:FindFirstChild(name) :: RemoteEvent? else nil
end

local function fire(userId: number, name: string, ...: any)
	local player = Players:GetPlayerByUserId(userId)
	local remote = remoteEvent(name)
	if player and remote then
		remote:FireClient(player, ...)
	end
end

--- A new order from one of the unlocked areas (half of the time the newest one).
local function roll(data: Types.PlayerData): Types.DeliveryState?
	local zones = {}
	for _, zoneID in data.UnlockedZones do
		if DeliveryConfig.ZonePay[zoneID] and ZoneConfig.getZone(zoneID) then
			table.insert(zones, zoneID)
		end
	end
	if #zones == 0 then return nil end
	local zoneID = if rng:NextNumber() < 0.5 then zones[#zones] else zones[rng:NextInteger(1, #zones)]
	local zone = ZoneConfig.getZone(zoneID) :: any

	local pool, total = {}, 0
	for _, fossilID in zone.AvailableFossils do
		local info = FossilConfig.getFossil(fossilID)
		if info and DeliveryConfig.Counts[info.Rarity] then
			local weight = (zone.FossilWeights and zone.FossilWeights[fossilID]) or 1
			total += weight
			table.insert(pool, { ID = fossilID, Weight = weight, Count = DeliveryConfig.Counts[info.Rarity] })
		end
	end
	if #pool == 0 then return nil end
	local pick = rng:NextNumber(0, total)
	local chosen = pool[#pool]
	for _, entry in pool do
		pick -= entry.Weight
		if pick <= 0 then
			chosen = entry
			break
		end
	end
	return { FossilID = chosen.ID, ZoneID = zoneID, Count = chosen.Count, NextAt = 0 }
end

--- The open order, making one if the wait is over; nil while waiting.
function DeliveryService.getOrder(userId: number): Types.DeliveryState?
	local data = DataService.getPlayerData(userId)
	if not data then return nil end
	local state = data.Delivery
	if state.FossilID then return state end
	if os.time() < state.NextAt then return nil end
	local order = roll(data)
	if order then data.Delivery = order end
	return order
end

--- The cleaned fossils of the order in the inventory, least valuable first.
local function matching(userId: number, fossilID: string): { Types.ItemData }
	local list = {}
	for _, item in InventoryService.getInventory(userId) do
		if item.ItemType == "Fossil" and item.IsCleaned and item.ConfigID == fossilID then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a, b)
		return ItemUtils.getSellPrice(a) < ItemUtils.getSellPrice(b)
	end)
	return list
end

local function payFor(zoneID: string, items: { Types.ItemData }): (number, number)
	local pay = DeliveryConfig.ZonePay[zoneID]
	local value = 0
	for _, item in items do
		value += ItemUtils.getSellPrice(item)
	end
	return pay.Money + value * DeliveryConfig.ValueMultiplier, pay.XP
end

--- What the tracker shows: the open order and how much of it the player has, or the wait.
function DeliveryService.getClientState(userId: number): any
	local order = DeliveryService.getOrder(userId)
	local data = DataService.getPlayerData(userId)
	if not data then return nil end
	if not order or not order.FossilID then
		return { ReadyIn = math.max(0, data.Delivery.NextAt - os.time()) }
	end
	local info = FossilConfig.getFossil(order.FossilID)
	local have = matching(userId, order.FossilID)
	local money, xp = payFor(order.ZoneID :: string, {})
	return {
		Name = if info then info.Name else order.FossilID,
		Have = math.min(#have, order.Count),
		Need = order.Count,
		Money = money,
		XP = xp,
	}
end

local function push(userId: number)
	if Players:GetPlayerByUserId(userId) then
		fire(userId, "DeliveryUpdated", DeliveryService.getClientState(userId))
	end
end

--- Hands in the order. Returns ok, a message and the money paid.
function DeliveryService.deliver(userId: number): (boolean, string, number)
	local data = DataService.getPlayerData(userId)
	if not data then return false, "Data not loaded", 0 end
	local player = Players:GetPlayerByUserId(userId)
	if player then -- calls without a Player (tests) count as at the tent
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or not DinoTraderService.isNear(root.Position) then
			return false, "Go to the Dino Trader to deliver", 0
		end
	end
	local order = DeliveryService.getOrder(userId)
	if not order or not order.FossilID then
		local wait = math.max(0, data.Delivery.NextAt - os.time())
		return false, string.format("Next order in %d:%02d", wait // 60, wait % 60), 0
	end
	local fossilID, zoneID, count = order.FossilID :: string, order.ZoneID :: string, order.Count
	local have = matching(userId, fossilID)
	if #have < count then
		local info = FossilConfig.getFossil(fossilID)
		return false, string.format("Bring %d cleaned %s (you have %d)", count, if info then info.Name else fossilID, #have), 0
	end

	local taken: { Types.ItemData } = {}
	for i = 1, count do
		local uid = have[i].ItemUID
		if CarryingService.getCarriedUID(userId) == uid then
			CarryingService.clearCarriedItem(userId)
		end
		local item = InventoryService.removeItem(userId, uid)
		if not item then
			for _, back in taken do
				InventoryService.addItem(userId, back)
			end
			return false, "Could not take the fossils", 0
		end
		table.insert(taken, item)
	end

	-- close the order before paying, so it can never pay twice
	data.Delivery = { Count = 0, NextAt = os.time() + DeliveryConfig.Cooldown }
	local money, xp = payFor(zoneID, taken)
	data.Money += money
	data.Statistics.TotalMoneyEarned += money
	data.XP += UpgradeConfig.scaleXP(data, xp)
	fire(userId, "MoneyUpdated", data.Money)
	fire(userId, "XPUpdated", data.XP)
	if EconomyConfig.syncLevel(data) then
		fire(userId, "LevelUpdated", data.Level)
	end
	push(userId)
	task.delay(DeliveryConfig.Cooldown + 1, push, userId) -- the next order appears by itself
	print(string.format("[DeliveryService] Player %d delivered %d %s for $%d", userId, count, fossilID, money))
	return true, "Delivered! +" .. ItemUtils.formatMoney(money), money
end

local function bindPrompt()
	local tent = workspace:FindFirstChild("DinoTrader")
	local sell = tent and tent:FindFirstChild("DinoSellPrompt", true)
	if not sell or not sell.Parent then
		warn("[DeliveryService] Dino Trader tent not found; no delivery prompt.")
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Deliver Fossils"
	prompt.ObjectText = "Fossil Delivery"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.UIOffset = Vector2.new(0, 80) -- below "Sell Dinosaurs"
	prompt.Parent = sell.Parent
	prompt.Triggered:Connect(function(player: Player)
		local ok, message = DeliveryService.deliver(player.UserId)
		fire(player.UserId, "ProgressNotice", { Kind = if ok then "Info" else "Error", Title = message })
	end)
end

function DeliveryService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)
	CarryingService = require(ServerScriptService.Services.CarryingService)
	DinoTraderService = require(ServerScriptService.Services.DinoTraderService)

	bindPrompt()
	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local remote = functions and functions:WaitForChild("GetDelivery", 5) :: RemoteFunction?
	if remote then
		remote.OnServerInvoke = function(player: Player)
			return DeliveryService.getClientState(player.UserId)
		end
	end
	InventoryService.onChanged(push)
	DataService.onPlayerDataLoaded(function(userId: number)
		push(userId)
		local data = DataService.getPlayerData(userId)
		if data and data.Delivery.NextAt > os.time() then
			task.delay(data.Delivery.NextAt - os.time() + 1, push, userId)
		end
	end)
	print("[DeliveryService] Initialized.")
end

return DeliveryService
