--!strict
--[[
	PlayerState
	Client copy of the player's money, level and tools, shared by the Tool Shop and
	Inventory windows. Kept current from the server's update events; read-only
	for display (the server decides every purchase).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerState = {}

PlayerState.Money = 0
PlayerState.Level = 1
PlayerState.Equipment = {
	ActiveShovel = "BASIC_SHOVEL",
	ActiveBrush = "BASIC_BRUSH",
	OwnedEquipment = { "BASIC_SHOVEL", "BASIC_BRUSH" },
} :: { ActiveShovel: string, ActiveBrush: string, OwnedEquipment: { string } }

local changedEvent = Instance.new("BindableEvent")
PlayerState.Changed = changedEvent.Event

local started = false

local function applyData(data: any)
	if typeof(data) ~= "table" then return end
	if typeof(data.Money) == "number" then PlayerState.Money = data.Money end
	if typeof(data.Level) == "number" then PlayerState.Level = data.Level end
	if typeof(data.Equipment) == "table" then PlayerState.Equipment = data.Equipment end
	changedEvent:Fire()
end

--- Applies a ShopResult ({ Success, Message, Money, Equipment }) from the server.
function PlayerState.apply(result: any)
	applyData(result)
end

function PlayerState.owns(equipmentId: string): boolean
	return table.find(PlayerState.Equipment.OwnedEquipment, equipmentId) ~= nil
end

function PlayerState.isEquipped(equipmentId: string): boolean
	return PlayerState.Equipment.ActiveShovel == equipmentId or PlayerState.Equipment.ActiveBrush == equipmentId
end

--- Starts listening to the server (safe to call more than once).
function PlayerState.start()
	if started then return end
	started = true

	local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	local remoteFunctions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10) :: Folder?
	if not remoteEvents then return end

	local function listen(name: string, handler: (any) -> ())
		local remote = remoteEvents:FindFirstChild(name) :: RemoteEvent?
		if remote then
			remote.OnClientEvent:Connect(handler)
		end
	end

	listen("PlayerDataLoaded", applyData)
	listen("MoneyUpdated", function(money)
		if typeof(money) == "number" then
			PlayerState.Money = money
			changedEvent:Fire()
		end
	end)
	listen("LevelUpdated", function(level)
		if typeof(level) == "number" then
			PlayerState.Level = level
			changedEvent:Fire()
		end
	end)
	listen("EquipmentUpdated", function(equipment)
		if typeof(equipment) == "table" then
			PlayerState.Equipment = equipment
			changedEvent:Fire()
		end
	end)

	-- In case the initial data arrived before we started listening.
	local getData = if remoteFunctions then remoteFunctions:FindFirstChild("GetPlayerData") :: RemoteFunction? else nil
	if getData then
		task.spawn(function()
			local ok, data = pcall(function()
				return getData:InvokeServer()
			end)
			if ok then
				applyData(data)
			end
		end)
	end
end

return PlayerState
