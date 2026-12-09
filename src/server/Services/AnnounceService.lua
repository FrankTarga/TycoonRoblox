--!strict
--[[
	AnnounceService
	Tells everyone in the server when a player gets something rare (ItemUtils.isAnnounceWorthy:
	size Titânico+, skin Diamante+ or rarity Lendário+): RemoteEvent RareAnnouncement to
	all clients, which show a banner, play a sound and light up the finder
	(RevealController). Used by DiggingService (a dig) and MergeService (a merge result).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local Types = require(ReplicatedStorage.Modules.Types)

local AnnounceService = {}

local remote: RemoteEvent? = nil

--- Announces `item` to everyone if it is rare enough. `source` = "Dig" | "Merge".
--- Returns true if it was announced.
function AnnounceService.rareFind(userId: number, item: Types.ItemData, source: string): boolean
	if not ItemUtils.isAnnounceWorthy(item) then
		return false
	end
	local player = Players:GetPlayerByUserId(userId)
	if not player or not remote then
		return true -- worthy, but nobody to tell (tests)
	end
	remote:FireAllClients({
		UserId = userId,
		PlayerName = player.DisplayName,
		ItemName = ItemUtils.getDisplayName(item),
		ItemType = item.ItemType,
		Rarity = item.Rarity,
		SizeTier = ItemUtils.getSizeTier(item),
		SkinTier = ItemUtils.getSkinTier(item),
		Source = source,
	})
	print(string.format("[AnnounceService] %s: %s (%s)", player.Name, ItemUtils.getDisplayName(item), source))
	return true
end

function AnnounceService.init()
	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	remote = events and events:WaitForChild("RareAnnouncement", 5) :: RemoteEvent?
	print("[AnnounceService] Initialized.")
end

return AnnounceService
