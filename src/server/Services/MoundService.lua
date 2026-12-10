--!strict
--[[
	MoundService
	Per-player dirt mounds: every player has their own active mounds in each dig zone,
	so a mound someone else digs never disappears for you.

	The place holds a set of mound "slots" per zone (DirtMound_* models inside each
	Workspace.DigZones spot, built by MapBuild/Zones.buildMounds). They all stay in the
	world. For each player the server picks ACTIVE_PER_ZONE random slots per zone and
	publishes them in the player attribute "ActiveMounds" ("<SpotName>/<MoundName>,…");
	ExcavationController shows only those (the others are hidden on that client) and
	DiggingService only accepts a dig on one of the player's active mounds.

	When a player digs a mound (DiggingService calls consume after a successful dig) it
	leaves their set right away (no second dig), and VANISH_DELAY later it disappears from
	their screen; a moment after that another slot, never the one just dug, becomes active
	for them somewhere else in the same zone.
]]

local Players = game:GetService("Players")

local MoundService = {}

local ACTIVE_PER_ZONE = 4
local VANISH_DELAY = 1.2 -- seconds the dug mound stays (sinking on the digger's screen)
local RESPAWN_MIN, RESPAWN_MAX = 5, 9 -- seconds until a new mound appears in that zone
local ATTRIBUTE = "ActiveMounds"

local rng = Random.new()
local ready = false

type PlayerMounds = {
	Active: { [Model]: boolean }, -- diggable now
	Shown: { [Model]: boolean },  -- on the player's screen (active + the one sinking)
}
local states: { [number]: PlayerMounds } = {}

local function isMound(inst: Instance?): boolean
	return inst ~= nil and inst:IsA("Model") and inst:GetAttribute("DigMound") == true
end

local function slotsIn(spot: Instance): { Model }
	local list = {}
	for _, child in spot:GetChildren() do
		if isMound(child) then
			table.insert(list, child :: Model)
		end
	end
	return list
end

local function spots(): { Instance }
	local digZones = workspace:FindFirstChild("DigZones")
	return if digZones then digZones:GetChildren() else {}
end

local function keyOf(mound: Model): string
	return (if mound.Parent then mound.Parent.Name else "?") .. "/" .. mound.Name
end

local function publish(userId: number)
	local state = states[userId]
	local player = Players:GetPlayerByUserId(userId)
	if not state or not player then return end
	local keys = {}
	for mound in state.Shown do
		table.insert(keys, keyOf(mound))
	end
	table.sort(keys)
	player:SetAttribute(ATTRIBUTE, table.concat(keys, ","))
end

local function activeCount(state: PlayerMounds, spot: Instance): number
	local n = 0
	for mound in state.Active do
		if mound.Parent == spot then n += 1 end
	end
	return n
end

--- Makes one more slot of `spot` (not shown, not `except`) active for the player.
local function spawnOne(state: PlayerMounds, spot: Instance, except: Model?)
	if activeCount(state, spot) >= ACTIVE_PER_ZONE then return end
	local choices = {}
	for _, m in slotsIn(spot) do
		if m ~= except and not state.Shown[m] then
			table.insert(choices, m)
		end
	end
	if #choices == 0 and except and not state.Shown[except] then
		choices = { except } -- only one free slot in this zone
	end
	if #choices == 0 then return end
	local mound = choices[rng:NextInteger(1, #choices)]
	state.Active[mound] = true
	state.Shown[mound] = true
end

--- The player's mound state (picked on first use: ACTIVE_PER_ZONE random slots per zone).
local function stateOf(userId: number): PlayerMounds
	local state = states[userId]
	if state then return state end
	state = { Active = {}, Shown = {} }
	states[userId] = state
	for _, spot in spots() do
		for _ = 1, ACTIVE_PER_ZONE do
			spawnOne(state, spot, nil)
		end
	end
	publish(userId)
	return state
end

--- The mound a dig prompt's part belongs to, if it is one of the player's active mounds.
--- Without a userId (old callers) any mound slot in DigZones counts.
function MoundService.getAvailableMound(part: Instance, userId: number?): Model?
	local mound = part.Parent
	local digZones = workspace:FindFirstChild("DigZones")
	if not mound or not isMound(mound) or not digZones or not mound:IsDescendantOf(digZones) then
		return nil
	end
	if userId and not stateOf(userId).Active[mound :: Model] then
		return nil
	end
	return mound :: Model
end

--- Called after a successful dig on `part` by `userId`: that mound leaves the player's
--- set (it vanishes from their screen a moment later) and another appears for them.
function MoundService.consume(part: Instance, userId: number?)
	if not userId then return end
	local mound = MoundService.getAvailableMound(part, userId)
	if not mound then return end
	local state = stateOf(userId)
	local spot = mound.Parent :: Instance
	state.Active[mound] = nil
	task.delay(VANISH_DELAY, function()
		if states[userId] ~= state then return end
		if not state.Active[mound] then
			state.Shown[mound] = nil
			publish(userId)
		end
	end)
	task.delay(VANISH_DELAY + rng:NextNumber(RESPAWN_MIN, RESPAWN_MAX), function()
		if states[userId] ~= state then return end
		spawnOne(state, spot, mound)
		publish(userId)
	end)
end

--- The player's active mounds in a spot (tests / debugging).
function MoundService.getActive(userId: number, spotName: string): { Model }
	local list = {}
	for mound in stateOf(userId).Active do
		if mound.Parent and mound.Parent.Name == spotName then
			table.insert(list, mound)
		end
	end
	return list
end

--- Forgets a player's mounds (tests; also done when they leave).
function MoundService.reset(userId: number)
	states[userId] = nil
end

function MoundService.init()
	if ready then return end
	ready = true
	if not workspace:FindFirstChild("DigZones") then
		warn("[MoundService] Workspace.DigZones not found.")
		return
	end
	for _, spot in spots() do
		for _, mound in slotsIn(spot) do
			mound:SetAttribute("Dug", nil) -- legacy shared state
			-- with streaming, a client gets a whole mound at once (so it can hide it)
			mound.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		end
	end
	Players.PlayerAdded:Connect(function(player)
		stateOf(player.UserId)
	end)
	for _, player in Players:GetPlayers() do
		stateOf(player.UserId)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player.UserId] = nil
	end)
	print("[MoundService] Initialized (per-player mounds).")
end

MoundService.ACTIVE_PER_ZONE = ACTIVE_PER_ZONE
MoundService.ATTRIBUTE = ATTRIBUTE

return MoundService
