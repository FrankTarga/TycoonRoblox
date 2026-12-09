--!strict
--[[
	TradeService
	Player-to-player trades of inventory items (fossils, DNA, dinosaurs), all on the server.

	Flow:
	  1. TradeRequest(targetUserId): invites a player (TradeInvite event to them). One open
	     invite per pair, expires after INVITE_TTL; a player is in at most one trade.
	  2. TradeRespond(fromUserId, accept): opens the trade for both.
	  3. TradeSetOffer(itemUIDs): each side puts up to MAX_ITEMS of their own items.
	     Every change to either offer clears both "ready" flags (no last-second swaps).
	  4. TradeSetReady(true) from both: a CONFIRM_SECONDS countdown starts; any change or
	     un-ready cancels it. When it ends the trade runs.
	  5. Execution re-checks that every item is still owned, then moves them atomically
	     (all removed first, then all added). Anything wrong → nothing moves.
	TradeCancel() or leaving the server ends the trade.

	Clients get TradeUpdated(state) — both offers with item data, ready flags, countdown
	end time — or TradeUpdated(nil) when the trade closes, plus a ProgressNotice.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local TradeService = {}

local MAX_ITEMS = 8
local INVITE_TTL = 30
local CONFIRM_SECONDS = 5

type Side = { UserId: number, Offer: { string }, Ready: boolean }
type Trade = { Id: number, A: Side, B: Side, ConfirmAt: number?, Closed: boolean }

local DataService = nil
local InventoryService = nil

local updatedRemote: RemoteEvent? = nil
local inviteRemote: RemoteEvent? = nil
local noticeRemote: RemoteEvent? = nil

local nextId = 0
local tradesByUser: { [number]: Trade } = {}
local invites: { [string]: number } = {} -- "from:to" → expires at (os.clock)

local function notice(userId: number, text: string, isError: boolean?)
	local player = Players:GetPlayerByUserId(userId)
	if player and noticeRemote then
		noticeRemote:FireClient(player, { Kind = if isError then "Error" else "Trade", Title = "Troca", Text = text })
	end
end

local function sides(trade: Trade, userId: number): (Side, Side)
	if trade.A.UserId == userId then
		return trade.A, trade.B
	end
	return trade.B, trade.A
end

local function offerItems(side: Side): { any }
	local list = {}
	for _, uid in side.Offer do
		local item = InventoryService.getItem(side.UserId, uid)
		if item then
			table.insert(list, item)
		end
	end
	return list
end

local function stateFor(trade: Trade, userId: number): any
	local me, other = sides(trade, userId)
	local otherPlayer = Players:GetPlayerByUserId(other.UserId)
	return {
		Id = trade.Id,
		OtherUserId = other.UserId,
		OtherName = if otherPlayer then otherPlayer.DisplayName else "?",
		MyOffer = offerItems(me),
		TheirOffer = offerItems(other),
		MyReady = me.Ready,
		TheirReady = other.Ready,
		ConfirmAt = trade.ConfirmAt,
		MaxItems = MAX_ITEMS,
	}
end

local function push(trade: Trade)
	if not updatedRemote then return end
	for _, side in { trade.A, trade.B } do
		local player = Players:GetPlayerByUserId(side.UserId)
		if player then
			updatedRemote:FireClient(player, if trade.Closed then nil else stateFor(trade, side.UserId))
		end
	end
end

local function close(trade: Trade, reason: string?, isError: boolean?)
	if trade.Closed then return end
	trade.Closed = true
	trade.ConfirmAt = nil
	for _, side in { trade.A, trade.B } do
		if tradesByUser[side.UserId] == trade then
			tradesByUser[side.UserId] = nil
		end
		if reason then notice(side.UserId, reason, isError) end
	end
	push(trade)
end

--- Clears both ready flags and stops a countdown (after any change).
local function unready(trade: Trade)
	trade.A.Ready = false
	trade.B.Ready = false
	trade.ConfirmAt = nil
end

--- Moves the items. Everything is re-checked first; nothing moves if anything is wrong.
function TradeService.execute(trade: Trade): (boolean, string)
	local dataA = DataService.getPlayerData(trade.A.UserId)
	local dataB = DataService.getPlayerData(trade.B.UserId)
	if not dataA or not dataB then
		return false, "Dados de jogador indisponíveis"
	end
	for _, side in { trade.A, trade.B } do
		for _, uid in side.Offer do
			if not InventoryService.getItem(side.UserId, uid) then
				return false, "Um item não está mais disponível"
			end
		end
	end
	if #trade.A.Offer == 0 and #trade.B.Offer == 0 then
		return false, "A troca está vazia"
	end
	local fromA: { Types.ItemData } = {}
	local fromB: { Types.ItemData } = {}
	for _, uid in trade.A.Offer do
		local item = InventoryService.removeItem(trade.A.UserId, uid)
		if item then table.insert(fromA, item) end
	end
	for _, uid in trade.B.Offer do
		local item = InventoryService.removeItem(trade.B.UserId, uid)
		if item then table.insert(fromB, item) end
	end
	for _, item in fromA do
		InventoryService.addItem(trade.B.UserId, item)
	end
	for _, item in fromB do
		InventoryService.addItem(trade.A.UserId, item)
	end
	print(string.format("[TradeService] Trade #%d done: %d → %d (%d items), %d → %d (%d items)",
		trade.Id, trade.A.UserId, trade.B.UserId, #fromA, trade.B.UserId, trade.A.UserId, #fromB))
	return true, "Troca concluída!"
end

-------------------------------------------------------------------------
-- PUBLIC API (also used by the remotes)
-------------------------------------------------------------------------

function TradeService.request(fromId: number, toId: any): (boolean, string)
	if typeof(toId) ~= "number" or toId == fromId then
		return false, "Jogador inválido"
	end
	local target = Players:GetPlayerByUserId(toId)
	local from = Players:GetPlayerByUserId(fromId)
	if not target or not from then
		return false, "Jogador não está no servidor"
	end
	if tradesByUser[fromId] then
		return false, "Você já está em uma troca"
	end
	if tradesByUser[toId] then
		return false, target.DisplayName .. " já está em uma troca"
	end
	invites[fromId .. ":" .. toId] = os.clock() + INVITE_TTL
	if inviteRemote then
		inviteRemote:FireClient(target, { FromUserId = fromId, FromName = from.DisplayName, ExpiresIn = INVITE_TTL })
	end
	return true, "Pedido de troca enviado para " .. target.DisplayName
end

function TradeService.respond(toId: number, fromId: any, accept: any): (boolean, string)
	if typeof(fromId) ~= "number" then return false, "Pedido inválido" end
	local key = fromId .. ":" .. toId
	local expires = invites[key]
	invites[key] = nil
	if not expires or os.clock() > expires then
		return false, "O pedido expirou"
	end
	if accept ~= true then
		notice(fromId, "Seu pedido de troca foi recusado")
		return true, "Pedido recusado"
	end
	if tradesByUser[fromId] or tradesByUser[toId] then
		return false, "Alguém já está em outra troca"
	end
	if not Players:GetPlayerByUserId(fromId) then
		return false, "Jogador saiu do servidor"
	end
	nextId += 1
	local trade: Trade = {
		Id = nextId,
		A = { UserId = fromId, Offer = {}, Ready = false },
		B = { UserId = toId, Offer = {}, Ready = false },
		ConfirmAt = nil,
		Closed = false,
	}
	tradesByUser[fromId] = trade
	tradesByUser[toId] = trade
	push(trade)
	return true, "Troca aberta"
end

function TradeService.setOffer(userId: number, uids: any): (boolean, string)
	local trade = tradesByUser[userId]
	if not trade then return false, "Você não está em uma troca" end
	if typeof(uids) ~= "table" then return false, "Oferta inválida" end
	local offer: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, uid in uids do
		if typeof(uid) ~= "string" or seen[uid] then continue end
		if not InventoryService.getItem(userId, uid) then
			return false, "Item não encontrado"
		end
		seen[uid] = true
		table.insert(offer, uid)
		if #offer > MAX_ITEMS then
			return false, string.format("No máximo %d itens", MAX_ITEMS)
		end
	end
	local me = sides(trade, userId)
	me.Offer = offer
	local wasReady = trade.A.Ready or trade.B.Ready
	unready(trade)
	push(trade)
	if wasReady then
		local _, other = sides(trade, userId)
		notice(other.UserId, "⚠️ A oferta mudou! Confira antes de confirmar.")
	end
	return true, "Oferta atualizada"
end

function TradeService.setReady(userId: number, ready: any): (boolean, string)
	local trade = tradesByUser[userId]
	if not trade then return false, "Você não está em uma troca" end
	local me, other = sides(trade, userId)
	me.Ready = ready == true
	if not me.Ready then
		trade.ConfirmAt = nil
	elseif other.Ready then
		local confirmAt = os.time() + CONFIRM_SECONDS
		trade.ConfirmAt = confirmAt
		task.delay(CONFIRM_SECONDS, function()
			-- still the same countdown, nobody changed anything
			if trade.Closed or trade.ConfirmAt ~= confirmAt or not (trade.A.Ready and trade.B.Ready) then
				return
			end
			local ok, message = TradeService.execute(trade)
			close(trade, message, not ok)
		end)
	end
	push(trade)
	return true, if me.Ready then "Pronto" else "Não pronto"
end

function TradeService.cancel(userId: number): (boolean, string)
	local trade = tradesByUser[userId]
	if not trade then return false, "Você não está em uma troca" end
	local player = Players:GetPlayerByUserId(userId)
	close(trade, (if player then player.DisplayName else "Um jogador") .. " cancelou a troca", true)
	return true, "Troca cancelada"
end

--- The trade a player is in (tests / other services).
function TradeService.getTrade(userId: number): Trade?
	return tradesByUser[userId]
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function TradeService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	if events then
		updatedRemote = events:WaitForChild("TradeUpdated", 5) :: RemoteEvent?
		inviteRemote = events:WaitForChild("TradeInvite", 5) :: RemoteEvent?
		noticeRemote = events:WaitForChild("ProgressNotice", 5) :: RemoteEvent?
	end
	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local function bind(name: string, fn: (Player, ...any) -> (boolean, string))
		local remote = functions and functions:WaitForChild(name, 5) :: RemoteFunction?
		if remote then
			remote.OnServerInvoke = function(player: Player, ...)
				local ok, success, message = pcall(fn, player, ...)
				if not ok then
					warn("[TradeService]", name, success)
					return { Success = false, Message = "Erro na troca" }
				end
				return { Success = success, Message = message }
			end
		end
	end
	bind("TradeRequest", function(p, target) return TradeService.request(p.UserId, target) end)
	bind("TradeRespond", function(p, from, accept) return TradeService.respond(p.UserId, from, accept) end)
	bind("TradeSetOffer", function(p, uids) return TradeService.setOffer(p.UserId, uids) end)
	bind("TradeSetReady", function(p, ready) return TradeService.setReady(p.UserId, ready) end)
	bind("TradeCancel", function(p) return TradeService.cancel(p.UserId) end)

	-- an item leaving the inventory (sold, placed, used) leaves the offer too
	InventoryService.onChanged(function(userId: number)
		local trade = tradesByUser[userId]
		if not trade or trade.Closed or trade.ConfirmAt then return end
		local me = sides(trade, userId)
		local kept = {}
		for _, uid in me.Offer do
			if InventoryService.getItem(userId, uid) then table.insert(kept, uid) end
		end
		if #kept ~= #me.Offer then
			me.Offer = kept
			unready(trade)
			push(trade)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		local trade = tradesByUser[player.UserId]
		if trade then
			close(trade, player.DisplayName .. " saiu do servidor", true)
		end
		for key in invites do
			local a, b = string.match(key, "^(%d+):(%d+)$")
			if tonumber(a) == player.UserId or tonumber(b) == player.UserId then
				invites[key] = nil
			end
		end
	end)

	print("[TradeService] Initialized.")
end

return TradeService
