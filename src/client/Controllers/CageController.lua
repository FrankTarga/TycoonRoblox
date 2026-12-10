--!strict
--[[
	CageController
	Client-side controller for dinosaur cages and passive income collection.

	Handles:
	  1. CagePlacementPrompt: Validates carried dinosaur and fires RequestPlaceDinosaur.
	  2. CageCollectPrompt: Fires RequestCollectIncome.
	  3. Listens to CageUpdated and MoneyUpdated events to provide player feedback.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")

local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)

local CageController = {}

local player = Players.LocalPlayer
local CarryController = nil

local requestPlaceDinosaurRemote: RemoteEvent? = nil
local requestCollectIncomeRemote: RemoteEvent? = nil
local cageUpdatedRemote: RemoteEvent? = nil
local moneyUpdatedRemote: RemoteEvent? = nil

local pendingRequest = false
local HUDController = nil

local LIMIT_MESSAGE = CageConfig.LimitMessage
local DANGER = Color3.fromRGB(255, 90, 80)

--- Failures (e.g. "Cage limit reached") show as a red toast; successes only in the log.
local function showCageFeedback(success: boolean, msg: string)
	local prefix = if success then "[Cage OK]" else "[Cage INFO]"
	print(string.format("%s %s", prefix, msg))
	if not success and HUDController and HUDController.notify then
		HUDController.notify(msg, DANGER)
	end
end

--- True when the server says the cage is at (or over) its capacity. The server checks
--- again (CageService.placeDinosaur); this only answers without a round trip.
local function cageIsFull(): boolean
	local count = player:GetAttribute("CageCount")
	local capacity = player:GetAttribute("CageCapacity")
	return typeof(count) == "number" and typeof(capacity) == "number" and count >= capacity
end

local function onPromptTriggered(prompt: ProximityPrompt, triggeredPlayer: Player)
	if triggeredPlayer ~= player then return end
	if pendingRequest then return end

	-- The prompt sits on a part of the cage; the cage itself carries the CageID.
	local cage: Instance? = prompt.Parent
	while cage and cage:GetAttribute("CageID") == nil do
		cage = cage.Parent
	end
	if not cage then return end

	local cageId = cage:GetAttribute("CageID")

	-- -----------------------------------------------------------
	-- Place Dinosaur
	-- -----------------------------------------------------------
	if prompt.Name == "CagePlacementPrompt" then
		if not CarryController then return end

		local carried = CarryController.getCarriedItem()
		if not carried then
			showCageFeedback(false, "Pick up a dinosaur or an egg from your inventory first.")
			return
		end

		if carried.ItemType ~= "Dinosaur" and carried.ItemType ~= "Egg" then
			showCageFeedback(false, "Only dinosaurs and eggs can be placed inside cages.")
			return
		end

		-- eggs take no slot: only dinosaurs check the capacity
		if carried.ItemType == "Dinosaur" and cageIsFull() then
			showCageFeedback(false, LIMIT_MESSAGE)
			return
		end

		pendingRequest = true
		if requestPlaceDinosaurRemote then
			requestPlaceDinosaurRemote:FireServer(cage, cageId)
		end
		task.delay(1.5, function() pendingRequest = false end)

	-- -----------------------------------------------------------
	-- Collect Income
	-- -----------------------------------------------------------
	elseif prompt.Name == "CageCollectPrompt" then
		pendingRequest = true
		if requestCollectIncomeRemote then
			requestCollectIncomeRemote:FireServer(cage, cageId)
		end
		task.delay(1.5, function() pendingRequest = false end)
	end
end

local function onCageUpdated(payload: any)
	if typeof(payload) ~= "table" then return end
	if payload.Error then
		showCageFeedback(false, tostring(payload.Error))
		pendingRequest = false
		return
	end
	if payload.DinosaurID then
		showCageFeedback(true, string.format("%s is in your cage (%s/%s).", tostring(payload.DinosaurID), tostring(payload.Count), tostring(payload.Capacity)))
	else
		showCageFeedback(true, string.format("Cage slot %s is now empty.", tostring(payload.CageID)))
	end
end

local function onMoneyUpdated(newMoney: any)
	if typeof(newMoney) == "number" then
		print(string.format("[Economy] Current Balance: $%d", newMoney))
	end
end

function CageController.init()
	local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	CarryController = require(script.Parent:WaitForChild("CarryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))

	if remoteEvents then
		requestPlaceDinosaurRemote = remoteEvents:WaitForChild("RequestPlaceDinosaur", 5) :: RemoteEvent?
		requestCollectIncomeRemote = remoteEvents:WaitForChild("RequestCollectIncome", 5) :: RemoteEvent?
		cageUpdatedRemote          = remoteEvents:WaitForChild("CageUpdated", 5) :: RemoteEvent?
		moneyUpdatedRemote         = remoteEvents:WaitForChild("MoneyUpdated", 5) :: RemoteEvent?

		if cageUpdatedRemote then
			cageUpdatedRemote.OnClientEvent:Connect(onCageUpdated)
		end
		if moneyUpdatedRemote then
			moneyUpdatedRemote.OnClientEvent:Connect(onMoneyUpdated)
		end
	end

	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)

	print("[CageController] Initialized.")
end

return CageController

