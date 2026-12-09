--!strict
--[[
	FriendService
	Playing with friends pays: each of a player's Roblox friends in the same server adds
	FriendBonusPerFriend (+10%) to the cage income they collect, up to MaxFriendBonus
	friends (+50%). The count is kept on the player as the attribute "FriendCount"
	(the client shows the bonus next to the invite button).
	CageService multiplies what a collection pays by getIncomeMultiplier.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)

local FriendService = {}

-- "a:b" (a < b) → are friends (Player:IsFriendsWith yields, so results are cached)
local friendship: { [string]: boolean } = {}
local counts: { [number]: number } = {}

local function pairKey(a: number, b: number): string
	return if a < b then a .. ":" .. b else b .. ":" .. a
end

local function areFriends(a: Player, b: Player): boolean
	local key = pairKey(a.UserId, b.UserId)
	local cached = friendship[key]
	if cached ~= nil then return cached end
	local ok, result = pcall(function()
		return a:IsFriendsWith(b.UserId)
	end)
	local value = ok and result == true
	friendship[key] = value
	return value
end

local function recount()
	local players = Players:GetPlayers()
	for _, p in players do
		local n = 0
		for _, other in players do
			if other ~= p and other.Parent and areFriends(p, other) then
				n += 1
			end
		end
		counts[p.UserId] = n
		if p.Parent then
			p:SetAttribute("FriendCount", n)
		end
	end
end

--- Friends of this player in the server.
function FriendService.getFriendCount(userId: number): number
	return counts[userId] or 0
end

--- What a cage collection is multiplied by: 1 + 10% per friend here (max +50%).
function FriendService.getIncomeMultiplier(userId: number): number
	local n = math.min(FriendService.getFriendCount(userId), EconomyConfig.MaxFriendBonus)
	return 1 + n * EconomyConfig.FriendBonusPerFriend
end

--- TEST HOOK: sets a player's friend count directly.
function FriendService.setFriendCount(userId: number, n: number)
	counts[userId] = n
end

function FriendService.init()
	Players.PlayerAdded:Connect(function()
		task.spawn(recount)
	end)
	Players.PlayerRemoving:Connect(function(player)
		counts[player.UserId] = nil
		for key in friendship do
			local a, b = string.match(key, "^(%d+):(%d+)$")
			if tonumber(a) == player.UserId or tonumber(b) == player.UserId then
				friendship[key] = nil
			end
		end
		task.defer(recount)
	end)
	task.spawn(recount)
	print("[FriendService] Initialized.")
end

return FriendService
