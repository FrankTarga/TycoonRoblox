--!strict
--[[
	QuestService
	  - NPC missions (QuestConfig.Chains): talking to a zone NPC (its "TalkPrompt") sends
	    the player a dialog (NpcDialog): offer, progress, ready to turn in, or done. The
	    client answers with RemoteFunction NpcQuestAction(npcId, "Accept" | "Claim"),
	    checked here (zone open, near the NPC, mission state). Turning in pays money + XP
	    (bonus-capped). Accepted missions and their progress go to the tracker
	    (QuestUpdated) whenever they change.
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
local NpcConfig = require(ReplicatedStorage.Configurations.NpcConfig)
local BossConfig = require(ReplicatedStorage.Configurations.BossConfig)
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

--- Fires a RemoteEvent to a player (skipped for the specs' stand-in players).
local function fire(player: Player, name: string, ...: any)
	if typeof(player) ~= "Instance" then return end
	local remote = getRemote(name)
	if remote then
		remote:FireClient(player, ...)
	end
end

local function fireMoney(player: Player, money: number)
	fire(player, "MoneyUpdated", money)
end

-------------------------------------------------------------------------
-- NOTICES
-------------------------------------------------------------------------

--- Sends a message to the player. kind: "LevelUp" | "Quest" | "Info" | "Error".
function QuestService.notice(player: Player, kind: string, title: string, text: string?)
	fire(player, "ProgressNotice", { Kind = kind, Title = title, Text = text or "" })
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

--- The player's state for one NPC's chain (created on first use).
local function stateOf(data: any, npcId: string): { Step: number, Accepted: boolean }
	data.NpcQuests = data.NpcQuests or {}
	local state = data.NpcQuests[npcId]
	if not state then
		state = { Step = 1, Accepted = false }
		data.NpcQuests[npcId] = state
	end
	return state
end

local function zoneOpen(data: any, zoneId: string): boolean
	local zone = ZoneConfig.getZone(zoneId)
	if zone and zone.UnlockCost <= 0 then return true end
	return table.find(data.UnlockedZones or {}, zoneId) ~= nil
end

--- What a mission looks like on the client (dialog and tracker).
local function questView(data: any, npcId: string, quest: QuestConfig.Quest): any
	local rows, done = QuestConfig.evaluate(quest, data)
	local npc = NpcConfig.getNpc(npcId)
	local state = stateOf(data, npcId)
	return {
		NpcID = npcId,
		NpcName = if npc then npc.Name else npcId,
		Step = state.Step,
		Total = QuestConfig.chainLength(npcId),
		Title = quest.Title,
		Objectives = rows,
		Complete = done,
		Reward = quest.Reward,
		XP = UpgradeConfig.scaleXP(data, quest.XP or 0), -- before the bonus cap
	}
end

--- The dialog for talking to `npcId`: Mode "Locked" | "Offer" | "Progress" | "Ready" | "Done".
function QuestService.getDialog(data: any, npcId: string): any
	local npc = NpcConfig.getNpc(npcId)
	if not npc then return nil end
	if not zoneOpen(data, npc.ZoneID) then
		return { NpcID = npcId, Mode = "Locked" }
	end
	local state = stateOf(data, npcId)
	local quest = QuestConfig.getQuest(npcId, state.Step)
	if not quest then
		return { NpcID = npcId, Mode = "Done" }
	end
	local view = questView(data, npcId, quest)
	view.Mode = if not state.Accepted then "Offer" elseif view.Complete then "Ready" else "Progress"
	-- the boss mission: once accepted, the NPC offers the fight until it is won
	local boss = if quest.Boss then BossConfig.get(quest.Boss) else nil
	if boss and view.Mode == "Progress" then
		view.Mode = "Boss"
		view.BossName = boss.Name
		view.Power = BossConfig.getDigPower(data)
		view.NeededPower = BossConfig.getNeededPower(boss)
	end
	return view
end
--- Tracker payload: every accepted mission, in NPC order.
local function sendQuests(player: Player, data: any)
	local list = {}
	local keyParts = {}
	for _, npcId in QuestConfig.NpcOrder do
		local state = data.NpcQuests and data.NpcQuests[npcId]
		local quest = if state and state.Accepted then QuestConfig.getQuest(npcId, state.Step) else nil
		if quest then
			local view = questView(data, npcId, quest)
			table.insert(list, view)
			local counts = {}
			for _, row in view.Objectives do table.insert(counts, tostring(row.Current)) end
			table.insert(keyParts, npcId .. state.Step .. ":" .. table.concat(counts, ","))
		end
	end
	-- marks over the NPCs: "!" = a mission to accept, "?" = one to turn in
	local marks = {}
	for _, npc in NpcConfig.Npcs do
		local dialog = QuestService.getDialog(data, npc.NpcID)
		local mark = if not dialog then nil elseif dialog.Mode == "Offer" or dialog.Mode == "Boss" then "!" elseif dialog.Mode == "Ready" then "?" else nil
		if mark then
			marks[npc.NpcID] = mark
			table.insert(keyParts, npc.NpcID .. mark)
		end
	end
	local key = table.concat(keyParts, "|")
	if lastSent[player.UserId] == key then return end
	lastSent[player.UserId] = key

	fire(player, "QuestUpdated", { Quests = list, Marks = marks })
end

local function nearNpc(player: Player, npcId: string): boolean
	local folder = workspace:FindFirstChild("Npcs")
	local model = folder and folder:FindFirstChild(npcId)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not model or not model:IsA("Model") or not root then return false end
	return (model:GetPivot().Position - root.Position).Magnitude <= NpcConfig.TalkDistance + 8
end

--- Accepts the NPC's current mission. → ok, message
function QuestService.accept(player: Player, npcId: string): (boolean, string)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return false, "Data not loaded" end
	local dialog = QuestService.getDialog(data, npcId)
	if not dialog or dialog.Mode ~= "Offer" then return false, "Nothing to accept" end
	stateOf(data, npcId).Accepted = true
	lastSent[player.UserId] = nil
	sendQuests(player, data)
	return true, "Mission accepted!"
end

--- Turns in the NPC's finished mission: pays it and moves to the next. → ok, message
function QuestService.claim(player: Player, npcId: string): (boolean, string)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return false, "Data not loaded" end
	local dialog = QuestService.getDialog(data, npcId)
	if not dialog or dialog.Mode ~= "Ready" then return false, "Mission not finished yet" end
	local state = stateOf(data, npcId)
	local quest = QuestConfig.getQuest(npcId, state.Step) :: QuestConfig.Quest
	-- XP as the dialog showed it (a chain's last mission does not boost itself)
	local scaledXP = UpgradeConfig.scaleXP(data, quest.XP or 0)
	-- step first, so a repeated request can never pay twice
	state.Step += 1
	state.Accepted = false

	data.Money += quest.Reward
	data.Statistics.TotalMoneyEarned = (data.Statistics.TotalMoneyEarned or 0) + quest.Reward
	-- a one-time bonus: shares the burst budget with discoveries (EconomyConfig.capBonusXP)
	local xp = EconomyConfig.capBonusXP(data, scaledXP)
	data.XP = (data.XP or 0) + xp
	local leveled = EconomyConfig.syncLevel(data)

	fireMoney(player, data.Money)
	fire(player, "XPUpdated", data.XP)
	if leveled then
		fire(player, "LevelUpdated", data.Level)
	end
	QuestService.notice(player, "Quest", "Mission complete!",
		string.format("%s  ·  +%s  ·  +%d XP", quest.Title, ItemUtils.formatMoney(quest.Reward), xp))
	-- the last regular mission: the chain bonus, and the boss mission opens
	if state.Step == QuestConfig.regularLength(npcId) + 1 then
		QuestService.notice(player, "Quest", "All missions done!", string.format(
			"Money and XP ×%.2f forever (total ×%.2f)", QuestConfig.ChainBonus, QuestConfig.chainMultiplier(data)))
		local boss = BossConfig.getByNpc(npcId)
		if boss then
			QuestService.notice(player, "Quest", "Boss unlocked!", "Come back to fight the " .. boss.Name)
		end
	end
	lastSent[player.UserId] = nil
	sendQuests(player, data)
	return true, "Mission complete!"
end

--- The player's active multipliers, for the HUD (attributes "MoneyBoost" / "XPBoost"):
--- money = Park Hype × finished NPC chains × friends; XP = XP upgrade × event × chains.
local function publishBoosts(player: Player)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return end
	local FriendService = require(script.Parent.FriendService)
	local chains = QuestConfig.chainMultiplier(data)
	player:SetAttribute("MoneyBoost", UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(data, "INCOME"))
		* chains * FriendService.getIncomeMultiplier(player.UserId))
	player:SetAttribute("XPBoost", UpgradeConfig.xpMultiplier(UpgradeConfig.getLevel(data, "XP"))
		* UpgradeConfig.eventXPMultiplier() * chains)
end

--- Level rewards and the tracker, once a second.
function QuestService.check(player: Player)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return end

	-- Level ups since the last check
	local previous = seenLevel[player.UserId]
	if previous and data.Level > previous then
		rewardLevels(player, data, previous, data.Level)
	end
	seenLevel[player.UserId] = data.Level

	sendQuests(player, data)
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

	-- Talking to an NPC (prompts made by NpcService) → the dialog for this player
	local function hookPrompt(prompt: Instance)
		if not prompt:IsA("ProximityPrompt") or prompt.Name ~= "TalkPrompt" then return end
		local model = prompt:FindFirstAncestorWhichIsA("Model")
		local npcId = if model then tostring(model:GetAttribute("NpcID") or model.Name) else ""
		prompt.Triggered:Connect(function(player: Player)
			local data = DataService.getPlayerData(player.UserId)
			local dialog = if data then QuestService.getDialog(data, npcId) else nil
			local remote = getRemote("NpcDialog")
			if dialog and remote then remote:FireClient(player, dialog) end
		end)
	end
	task.spawn(function()
		local folder = workspace:WaitForChild("Npcs", 60)
		if not folder then return end
		folder.DescendantAdded:Connect(hookPrompt)
		for _, d in folder:GetDescendants() do hookPrompt(d) end
	end)

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local action = functions and functions:WaitForChild("NpcQuestAction", 5) :: RemoteFunction?
	if action then
		action.OnServerInvoke = function(player: Player, npcId: any, kind: any)
			if typeof(npcId) ~= "string" or not NpcConfig.getNpc(npcId) then
				return { Success = false, Message = "Unknown NPC" }
			end
			if not nearNpc(player, npcId) then
				return { Success = false, Message = "Walk closer to talk" }
			end
			local ok, message
			if kind == "Accept" then
				ok, message = QuestService.accept(player, npcId)
			elseif kind == "Claim" then
				ok, message = QuestService.claim(player, npcId)
			elseif kind == "Boss" then
				local BossService = require(script.Parent.BossService)
				ok, message = BossService.start(player, npcId)
				-- no dialog back: the fight starts (or the NPC says why not)
				return { Success = ok, Message = message }
			else
				return { Success = false, Message = "Unknown action" }
			end
			local data = DataService.getPlayerData(player.UserId)
			return { Success = ok, Message = message, Dialog = if data then QuestService.getDialog(data, npcId) else nil }
		end
	end

	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(QuestService.check, player)
				pcall(publishBoosts, player)
				if not ok then
					warn("[QuestService] Check failed:", err)
				end
			end
		end
	end)

	print("[QuestService] Initialized.")
end

return QuestService
