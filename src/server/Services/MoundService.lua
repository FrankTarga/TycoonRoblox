--!strict
--[[
	MoundService
	Rotates the dirt mounds of every dig zone (shared by everyone on the server).

	The place holds a set of mound "slots" per zone (DirtMound_* models inside each
	Workspace.DigZones spot, built by MapBuild/Zones.buildMounds). At start only
	ACTIVE_PER_ZONE random slots stay in the zone; the others wait in
	ServerStorage.MoundPool.<SpotName>, out of reach of clients and of DiggingService
	(which only accepts parts inside DigZones).

	When a mound is dug (DiggingService calls consume after a successful dig) it is
	marked Dug (prompt off, nobody else can dig it), vanishes after a short moment (so
	the client's sink/dust feedback can play), and a moment later another slot, never
	the one just dug, appears somewhere else in the same zone.
]]

local ServerStorage = game:GetService("ServerStorage")

local MoundService = {}

local ACTIVE_PER_ZONE = 4
local VANISH_DELAY = 1.2 -- seconds the dug mound stays (sinking on the digger's screen)
local RESPAWN_MIN, RESPAWN_MAX = 5, 9 -- seconds until a new mound appears in that zone
local POOL_NAME = "MoundPool"

local rng = Random.new()
local ready = false

local function poolOf(spot: Instance): Folder
	local root = ServerStorage:FindFirstChild(POOL_NAME)
	if not root then
		root = Instance.new("Folder")
		root.Name = POOL_NAME
		root.Parent = ServerStorage
	end
	local pool = root:FindFirstChild(spot.Name)
	if not pool then
		pool = Instance.new("Folder")
		pool.Name = spot.Name
		pool.Parent = root
	end
	return pool :: Folder
end

local function isMound(inst: Instance?): boolean
	return inst ~= nil and inst:IsA("Model") and inst:GetAttribute("DigMound") == true
end

local function setPrompt(mound: Model, enabled: boolean)
	for _, d in mound:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			d.Enabled = enabled
		end
	end
end

local function activeIn(spot: Instance): { Model }
	local list = {}
	for _, child in spot:GetChildren() do
		if isMound(child) then
			table.insert(list, child :: Model)
		end
	end
	return list
end

--- Brings one pooled slot (not `except`) back into the zone.
local function spawnOne(spot: Instance, except: Instance?)
	if #activeIn(spot) >= ACTIVE_PER_ZONE then return end
	local choices = {}
	for _, m in poolOf(spot):GetChildren() do
		if m ~= except and isMound(m) then
			table.insert(choices, m)
		end
	end
	if #choices == 0 and except and except.Parent == poolOf(spot) then
		choices = { except } -- only one slot in this zone
	end
	if #choices == 0 then return end
	local mound = choices[rng:NextInteger(1, #choices)] :: Model
	mound:SetAttribute("Dug", nil)
	setPrompt(mound, true)
	mound.Parent = spot
end

--- The mound model a dig prompt's part belongs to, if it is an active, undug mound.
function MoundService.getAvailableMound(part: Instance): Model?
	local mound = part.Parent
	local digZones = workspace:FindFirstChild("DigZones")
	if not mound or not isMound(mound) or not digZones or not mound:IsDescendantOf(digZones) then
		return nil
	end
	if mound:GetAttribute("Dug") then
		return nil
	end
	return mound :: Model
end

--- Called after a successful dig on `part`: the mound vanishes and another appears elsewhere.
function MoundService.consume(part: Instance)
	local mound = MoundService.getAvailableMound(part)
	if not mound then return end
	local spot = mound.Parent :: Instance
	mound:SetAttribute("Dug", true)
	setPrompt(mound, false)
	task.delay(VANISH_DELAY, function()
		if mound.Parent == spot then
			mound.Parent = poolOf(spot)
		end
	end)
	task.delay(VANISH_DELAY + rng:NextNumber(RESPAWN_MIN, RESPAWN_MAX), function()
		spawnOne(spot, mound)
	end)
end

--- Keeps ACTIVE_PER_ZONE random mounds in each zone and pools the rest. Safe to call twice.
function MoundService.init()
	if ready then return end
	ready = true
	local digZones = workspace:FindFirstChild("DigZones")
	if not digZones then
		warn("[MoundService] Workspace.DigZones not found.")
		return
	end
	for _, spot in digZones:GetChildren() do
		local mounds = activeIn(spot)
		-- shuffle, keep the first ACTIVE_PER_ZONE
		for i = #mounds, 2, -1 do
			local j = rng:NextInteger(1, i)
			mounds[i], mounds[j] = mounds[j], mounds[i]
		end
		for i, mound in mounds do
			mound:SetAttribute("Dug", nil)
			if i > ACTIVE_PER_ZONE then
				mound.Parent = poolOf(spot)
			end
		end
	end
	print("[MoundService] Initialized.")
end

MoundService.ACTIVE_PER_ZONE = ACTIVE_PER_ZONE

return MoundService
