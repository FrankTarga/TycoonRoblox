--!strict
--[[
	QuestService
	  - Mission chain (QuestConfig): checks the current mission of every loaded player once
	    a second, pays its reward when the goal is reached and moves to the next one.
	    Progress is sent to the client (QuestUpdated) whenever it changes.
	  - Level-up rewards: when a player's level goes up (any service can level them up),
	    grants RewardConfig.getLevelReward(level) (money, plus fossils on even levels and
	    every 5/10) and tells the client what the new level gave and unlocked.
	  - ProgressNotice: generic server → client message used for level ups, finished
	    missions and purchase feedback (also used by UnlockService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local QuestConfig = require(ReplicatedStorage.Configurations.QuestConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)
local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)
local RewardConfig = require(ReplicatedStorage.Configurations.RewardConfig)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local QuestService = {}

local DataService = nil

local CHECK_INTERVAL = 1

local lastSent: { [number]: string } = {}   -- userId → last QuestUpdated payload key
local seenLevel: { [number]: number } = {}  -- userId → level at last check

local function getRemote(name: string): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local remote = if folder then folder:FindFirstChild(name) else nil
	return if remote and remote:IsA("RemoteEvent") then remote else nil
end

local function fireMoney(player: Player, money: number)
	local remote = getRemote("MoneyUpdated")
	if remote then
		remote:FireClient(player, money)
	end
end

-------------------------------------------------------------------------
-- NOTICES
-------------------------------------------------------------------------

--- Sends a message to the player. kind: "LevelUp" | "Quest" | "Info" | "Error".
function QuestService.notice(player: Player, kind: string, title: string, text: string?)
	local remote = getRemote("ProgressNotice")
	if remote then
		remote:FireClient(player, { Kind = kind, Title = title, Text = text or "" })
	end
end

-------------------------------------------------------------------------
-- LEVEL-UP REWARDS
-------------------------------------------------------------------------

--- What reaching `level` unlocks, as readable names.
local function unlocksAt(level: number): { string }
	local names = {}
	for _, zone in ZoneConfig.Zones do
		if zone.RequiredLevel == level then
			table.insert(names, zone.Name)
		end
	end
	for _, equipment in EquipmentConfig.Equipment do
		if equipment.RequiredLevel == level then
			table.insert(names, equipment.Name)
		end
	end
	table.sort(names)
	return names
end

local function rewardLevels(player: Player, data: any, fromLevel: number, toLevel: number)
	local RewardService = require(ServerScriptService.Services.RewardService)
	for level = fromLevel + 1, toLevel do
		-- the Level Reward: money, and fossils on even levels / every 5 and 10
		local reward = RewardConfig.getLevelReward(level)
		local _, fossils = RewardService.grant(player.UserId, reward)
		local text = "+" .. RewardConfig.describe({ Money = reward.Money })
		for _, item in fossils do
			text ..= "  ·  " .. ItemUtils.getDisplayName(item)
		end
		local unlocks = unlocksAt(level)
		if #unlocks > 0 then
			text ..= "  ·  Unlocked: " .. table.concat(unlocks, ", ")
		end
		QuestService.notice(player, "LevelUp", string.format("Level %d!", level), text)
	end
	fireMoney(player, data.Money)
end

-------------------------------------------------------------------------
-- MISSIONS
-------------------------------------------------------------------------

local function sendQuest(player: Player, data: any)
	local quest = QuestConfig.getQuest(data.QuestIndex)
	local payload
	if quest then
		local current = math.min(quest.Progress(data), quest.Target)
		payload = {
			Index = data.QuestIndex,
			Total = #QuestConfig.Quests,
			Title = quest.Title,
			Current = current,
			Target = quest.Target,
			Reward = quest.Reward,
			XP = UpgradeConfig.scaleXP(data, quest.XP or 0), -- shown on the mission card
		}
	else
		payload = { Index = data.QuestIndex, Total = #QuestConfig.Quests, Done = true }
	end

	local key = string.format("%s|%s|%s", tostring(payload.Index), tostring(payload.Current), tostring(payload.Done))
	if lastSent[player.UserId] == key then return end
	lastSent[player.UserId] = key

	local remote = getRemote("QuestUpdated")
	if remote then
		remote:FireClient(player, payload)
	end
end

--- Completes every mission whose goal is already met (in order) and pays them.
function QuestService.check(player: Player)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return end

	-- Level ups since the last check
	local previous = seenLevel[player.UserId]
	if previous and data.Level > previous then
		rewardLevels(player, data, previous, data.Level)
	end
	seenLevel[player.UserId] = data.Level

	local paid = false
	local leveled = false
	while true do
		local quest = QuestConfig.getQuest(data.QuestIndex)
		if not quest or quest.Progress(data) < quest.Target then break end
		data.Money += quest.Reward
		-- a one-time bonus: shares the burst budget with discoveries (EconomyConfig.capBonusXP)
		local xp = EconomyConfig.capBonusXP(data, UpgradeConfig.scaleXP(data, quest.XP or 0))
		data.XP = (data.XP or 0) + xp
		-- level now, so a "Reach level N" mission right after can complete in this loop
		if EconomyConfig.syncLevel(data) then leveled = true end
		data.QuestIndex += 1
		paid = true
		QuestService.notice(player, "Quest", "Mission complete!", string.format("%s  ·  +$%d  ·  +%d XP", quest.Title, quest.Reward, xp))
	end
	if paid then
		fireMoney(player, data.Money)
		local xpRemote = getRemote("XPUpdated")
		if xpRemote then xpRemote:FireClient(player, data.XP) end
		if leveled then
			local levelRemote = getRemote("LevelUpdated")
			if levelRemote then levelRemote:FireClient(player, data.Level) end
		end
	end

	sendQuest(player, data)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function QuestService.init()
	DataService = require(ServerScriptService.Services.DataService)

	Players.PlayerRemoving:Connect(function(player)
		lastSent[player.UserId] = nil
		seenLevel[player.UserId] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(QuestService.check, player)
				if not ok then
					warn("[QuestService] Check failed:", err)
				end
			end
		end
	end)

	print("[QuestService] Initialized.")
end

return QuestService
