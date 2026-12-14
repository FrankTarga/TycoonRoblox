--!strict
--[[
	TutorialService
	Guides a new player through the first cycle: dig, clean, extract the egg, place it,
	open it. The step comes from what the player already has (nothing new is saved) and
	is published in the player attribute "TutorialStep"; TutorialController draws it.
	Only players who never hatched or owned a dinosaur see it.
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

local function update(player: Player)
	local data = DataService.getPlayerData(player.UserId)
	if not data then return end
	if active[player] == nil then
		active[player] = isNewPlayer(data)
	end
	if not active[player] then return end
	if (data.Statistics.TotalDinosaursHatched or 0) > 0 then
		active[player] = false
		player:SetAttribute(ATTRIBUTE, "Done")
		return
	end
	player:SetAttribute(ATTRIBUTE, TutorialService.getStep(data, os.time()))
end

function TutorialService.init()
	Players.PlayerRemoving:Connect(function(player)
		active[player] = nil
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
