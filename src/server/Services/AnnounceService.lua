--!strict
--[[
	AnnounceService
	Tells everyone in the server when a player gets something rare (ItemUtils.isAnnounceWorthy:
	size Titanic/Colossal or skin Prismatic): RemoteEvent RareAnnouncement to
	all clients, which show a banner, play a sound and light up the finder
	(RevealController). Used by DiggingService (a dig) and MergeService (a merge result).
	firstDiscovery: a player's first dig of a Rare+ fossil type (Source "FirstDiscovery").
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local Types = require(ReplicatedStorage.Modules.Types)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)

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

--- Rarity Order (RarityConfig) from which a player's first dig of a fossil type is told
--- to the whole server: Rare and up ("Fulano discovered a MYTHIC fossil!").
AnnounceService.FirstDiscoveryMinOrder = 3

--- Announces a player's first dig of a fossil type if its rarity is high enough.
--- Returns true if it was announced (the caller then skips rareFind: one banner).
function AnnounceService.firstDiscovery(userId: number, item: Types.ItemData): boolean
	local rarity = RarityConfig.getRarity(item.Rarity)
	if not rarity or rarity.Order < AnnounceService.FirstDiscoveryMinOrder then
		return false
	end
	local player = Players:GetPlayerByUserId(userId)
	if not player or not remote then
		return true
	end
	remote:FireAllClients({
		UserId = userId,
		PlayerName = player.DisplayName,
		ItemName = ItemUtils.getDisplayName(item),
		ItemType = item.ItemType,
		Rarity = item.Rarity,
		SizeTier = ItemUtils.getSizeTier(item),
		SkinTier = ItemUtils.getSkinTier(item),
		Source = "FirstDiscovery",
	})
	print(string.format("[AnnounceService] %s first discovery: %s (%s)", player.Name, ItemUtils.getDisplayName(item), item.Rarity))
	return true
end

function AnnounceService.init()
	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	remote = events and events:WaitForChild("RareAnnouncement", 5) :: RemoteEvent?
	print("[AnnounceService] Initialized.")
end

return AnnounceService
