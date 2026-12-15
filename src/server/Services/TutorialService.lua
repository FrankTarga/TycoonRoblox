--!strict
--[[
	TutorialService
	Guides a new player through the first cycle: dig, clean, extract the egg, place it,
	open it, then talk to Prof. Croc (the first mission takes over from there). The step
	comes from what the player already has (nothing new is saved) and is published in the
	player attribute "TutorialStep"; TutorialController draws it.
	The cycle is only for players who never hatched or owned a dinosaur; "Croc" is for
	anyone who has not accepted his first mission yet.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)
local MachineConfig = require(ReplicatedStorage.Configurations.MachineConfig)

local TutorialService = {}

local ATTRIBUTE = "TutorialStep"
local INTERVAL = 0.5

local DataService = require(script.Parent.DataService)

local active: { [Player]: boolean } = {}
local newcomer: { [Player]: boolean } = {} -- still to go through the first cycle

local function isNewPlayer(data: any): boolean
	if (data.Statistics.TotalDinosaursHatched or 0) > 0 then return false end
	if next(data.DiscoveredDinosaurs) ~= nil then return false end
	-- the cage slots exist from the start: only a dinosaur in one counts
	for _, cage in data.CageAssignments do
		if cage.DinosaurID then return false end
	end
	for _, item in data.Inventory do
		if item.ItemType == "Dinosaur" then return false end
	end
	return true
end

--- The step to show a new player, from the furthest point of the cycle they reached.
function TutorialService.getStep(data: any, now: number): string
	local hatching = false
	for _, entry in data.CageEggs or {} do
		if HatchConfig.isReady(entry.StartTime, entry.Item.HatchSeconds or 0, now) then
			return "Open"
		end
		hatching = true
	end
	local dirty, clean = false, false
	for _, item in data.Inventory do
		if item.ItemType == "Egg" then
			return "Place"
		elseif item.ItemType == "Fossil" then
			if item.IsCleaned then clean = true else dirty = true end
		end
	end
	if hatching then return "Hatching" end
	local extracting = false
	for _, key in { "DNA_EXTRACTOR", "DNA_EXTRACTOR_2" } do
		local state = data.MachineStates[key]
		if state and state.State == MachineConfig.States.OutputReady then return "Collect" end
		if state and state.State == MachineConfig.States.Processing then extracting = true end
	end
	if extracting then return "Extracting" end
	if clean then return "Extract" end
	if dirty then return "Clean" end
	return "Dig"
end

--- True once Prof. Croc's first mission was accepted (the state alone is not enough:
--- it is created by just opening his dialog).
local function metCroc(data: any): boolean
	local state = data.NpcQuests and data.NpcQuests.PROF_CROC
	return state ~= nil and (state.Accepted or state.Step > 1)
end

local function update(player: Player)
	local data = DataService.getPlayerData(player.UserId)
	if not data then return end
	if active[player] == nil then
		newcomer[player] = isNewPlayer(data)
		active[player] = newcomer[player] or not metCroc(data)
	end
	if not active[player] then return end
	-- a newcomer finishes the cycle even if they already talked to him on the way
	if newcomer[player] and (data.Statistics.TotalDinosaursHatched or 0) == 0 then
		player:SetAttribute(ATTRIBUTE, TutorialService.getStep(data, os.time()))
	elseif metCroc(data) then
		active[player] = false
		player:SetAttribute(ATTRIBUTE, "Done")
	else
		player:SetAttribute(ATTRIBUTE, "Croc")
	end
end

function TutorialService.init()
	Players.PlayerRemoving:Connect(function(player)
		active[player] = nil
		newcomer[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			for _, player in Players:GetPlayers() do
				update(player)
			end
		end
	end)
	print("[TutorialService] Initialized.")
end

return TutorialService
