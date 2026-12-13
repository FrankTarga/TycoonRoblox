--!strict
--[[
	TravelService
	Travel between the plots and the dig zones through the teleport menu (the step-on
	Dig Site / My Plot pads were removed to free the plot's side for the machines).

	Teleport menu (side button "Teleport", TeleportController): RemoteFunction
	TeleportTo("PLOT" | ZoneID) → { Success, Message }. Zones only if the player has
	unlocked them (PlayerData.UnlockedZones); they arrive inside the zone's fence, on
	the side facing the hub.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local TravelService = {}

local PlotService = nil
local DataService = nil
local QuestService = nil

local MENU_COOLDOWN = 2
local ZONE_ARRIVAL_INSET = 8 -- studs from the zone's centre, towards the hub
local lastMenuTeleport: { [number]: number } = {}

-- Where players arrive at the dig site, relative to the Beginner Excavation Site.
local DIG_ARRIVAL_OFFSET = Vector3.new(0, 0, -7)

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function getBeginnerSpot(): PVInstance?
	local zones = workspace:FindFirstChild("DigZones")
	local spot = if zones then zones:FindFirstChild("BeginnerExcavationSpot") else nil
	if spot and spot:IsA("PVInstance") then
		return spot
	end
	return nil
end

-------------------------------------------------------------------------
-- PUBLIC API
-------------------------------------------------------------------------

--- Where players arrive at the dig site: in front of the Beginner Excavation Site, facing it.
function TravelService.getDigArrival(): CFrame?
	local spot = getBeginnerSpot()
	if not spot then return nil end
	local spotPos = spot:GetPivot().Position
	local arrival = Vector3.new(spotPos.X, 0, spotPos.Z) + DIG_ARRIVAL_OFFSET
	return CFrame.lookAt(arrival + Vector3.new(0, 4, 0), Vector3.new(spotPos.X, 4, spotPos.Z))
end

function TravelService.sendToDigSite(player: Player): boolean
	local character = player.Character
	local arrival = TravelService.getDigArrival()
	if not character or not arrival then return false end
	character:PivotTo(arrival)
	return true
end

function TravelService.sendToPlot(player: Player): boolean
	return PlotService.teleportToOwnPlot(player)
end

--- The dig spot (Workspace.DigZones child) of a zone.
local function getZoneSpot(zoneId: string): PVInstance?
	local zones = workspace:FindFirstChild("DigZones")
	if not zones then return nil end
	for _, spot in zones:GetChildren() do
		if spot:GetAttribute("ZoneID") == zoneId and spot:IsA("PVInstance") then
			return spot
		end
	end
	return nil
end

--- Where the teleport menu drops a player in a zone: inside its fence, a few studs
--- from the centre towards the hub, standing on the ground, facing the centre.
function TravelService.getZoneArrival(zoneId: string): CFrame?
	if zoneId == "BEGINNER_SITE" then
		local beginner = TravelService.getDigArrival()
		if beginner then return beginner end
	end
	local spot = getZoneSpot(zoneId)
	if not spot then return nil end
	local centre = spot:GetPivot().Position
	local flat = Vector3.new(centre.X, 0, centre.Z)
	local zone = ZoneConfig.getZone(zoneId)
	local world = if zone then ZoneConfig.Worlds[ZoneConfig.getWorldOf(zone)] else nil
	local hub = if world then Vector3.new(world.Hub.X, 0, world.Hub.Z) else Vector3.zero
	local fromHub = flat - hub
	local toHub = if fromHub.Magnitude > 1 then -fromHub.Unit else Vector3.new(0, 0, -1)
	local radius = spot:GetAttribute("AreaRadius")
	local inset = if typeof(radius) == "number" then math.min(ZONE_ARRIVAL_INSET, radius * 0.5) else ZONE_ARRIVAL_INSET
	-- ground height: terrain and World 1's brick ground only (a sign post or mound must not lift the arrival)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain, workspace:FindFirstChild("Island1Collision", true) }
	-- solid parts (sign, rocks) to keep out of: try a few spots around the hub side
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	local characters = {}
	for _, p in Players:GetPlayers() do
		if p.Character then table.insert(characters, p.Character) end
	end
	table.insert(characters, workspace:FindFirstChild("Island1Collision", true))
	overlap.FilterDescendantsInstances = characters
	local first: CFrame? = nil
	for _, degrees in { 0, 35, -35, 70, -70, 110, -110, 180 } do
		local dir = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(toHub)
		local point = flat + dir * inset
		local hit = workspace:Raycast(point + Vector3.new(0, 200, 0), Vector3.new(0, -400, 0), params)
		local y = if hit then hit.Position.Y else centre.Y
		local at = Vector3.new(point.X, y + 4, point.Z)
		local cf = CFrame.lookAt(at, Vector3.new(centre.X, at.Y, centre.Z))
		first = first or cf
		local blocked = false
		for _, part in workspace:GetPartBoundsInBox(cf, Vector3.new(4, 6, 4), overlap) do
			if part.CanCollide and part ~= workspace.Terrain then
				blocked = true
				break
			end
		end
		if not blocked then
			return cf
		end
	end
	return first
end

--- Teleport menu: "PLOT" (home) or a ZoneID the player has unlocked.
function TravelService.teleportTo(player: Player, target: any): (boolean, string)
	if typeof(target) ~= "string" then
		return false, "Unknown destination"
	end
	local now = os.clock()
	if now - (lastMenuTeleport[player.UserId] or 0) < MENU_COOLDOWN then
		return false, "Please wait a moment"
	end
	local character = player.Character
	if not character then
		return false, "No character"
	end

	if target == "PLOT" then
		if not TravelService.sendToPlot(player) then
			return false, "You have no park yet"
		end
		lastMenuTeleport[player.UserId] = now
		return true, "Back to your park"
	end

	local zone = ZoneConfig.getZone(target)
	if not zone then
		return false, "Unknown destination"
	end
	local data = DataService.getPlayerData(player.UserId)
	if not data or not table.find(data.UnlockedZones, target) then
		return false, zone.Name .. " is locked"
	end
	local arrival = TravelService.getZoneArrival(target)
	if not arrival then
		return false, "Zone not found"
	end
	lastMenuTeleport[player.UserId] = now
	character:PivotTo(arrival)
	return true, "Welcome to " .. zone.Name
end

-------------------------------------------------------------------------
-- WORLD PORTALS — models tagged "WorldPortal" (MapBuild.World2): attribute World = the
-- world the portal stands in, ToWorld = where it leads; child "Pad" gets the prompt,
-- child "Arrival" is where players land. World 2 needs ZoneConfig.canEnterWorld.
-------------------------------------------------------------------------

local PORTAL_REACH = 25

--- Where players land when they arrive in `world` through its portal.
function TravelService.getWorldArrival(world: number): CFrame?
	for _, portal in CollectionService:GetTagged("WorldPortal") do
		if portal:GetAttribute("World") == world then
			local arrival = portal:FindFirstChild("Arrival")
			if arrival and arrival:IsA("BasePart") then
				return arrival.CFrame
			end
		end
	end
	return nil
end

function TravelService.enterWorld(player: Player, world: any): (boolean, string)
	if typeof(world) ~= "number" then
		return false, "Unknown destination"
	end
	local now = os.clock()
	if now - (lastMenuTeleport[player.UserId] or 0) < MENU_COOLDOWN then
		return false, "Please wait a moment"
	end
	local character = player.Character
	local data = DataService.getPlayerData(player.UserId)
	if not character or not data then
		return false, "No character"
	end
	local ok, why = ZoneConfig.canEnterWorld(world, data.UnlockedZones, data.Level)
	if not ok then
		return false, why or "Not yet"
	end
	local arrival = TravelService.getWorldArrival(world)
	if not arrival then
		return false, "The portal is not ready"
	end
	lastMenuTeleport[player.UserId] = now
	character:PivotTo(arrival + Vector3.new(0, 3, 0))
	local info = ZoneConfig.Worlds[world]
	return true, "Welcome to " .. (if info then info.Name else "the new world")
end

local function setupPortal(portal: Instance)
	local pad = portal:FindFirstChild("Pad")
	if not (pad and pad:IsA("BasePart")) or pad:FindFirstChildOfClass("ProximityPrompt") then
		return
	end
	local toWorld = portal:GetAttribute("ToWorld")
	local info = if typeof(toWorld) == "number" then ZoneConfig.Worlds[toWorld] else nil
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Enter portal"
	prompt.ObjectText = if info then info.Name else "Portal"
	prompt.HoldDuration = 0.8
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = pad
	prompt.Triggered:Connect(function(player: Player)
		local root = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if not root or (root.Position - pad.Position).Magnitude > PORTAL_REACH then
			return
		end
		local ok, message = TravelService.enterWorld(player, toWorld)
		if QuestService then
			QuestService.notice(player, if ok then "Info" else "Error", if ok then message else "Portal closed", if ok then "" else message)
		end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function TravelService.init()
	PlotService = require(ServerScriptService.Services.PlotService)
	DataService = require(ServerScriptService.Services.DataService)
	QuestService = require(ServerScriptService.Services.QuestService)

	CollectionService:GetInstanceAddedSignal("WorldPortal"):Connect(setupPortal)
	for _, portal in CollectionService:GetTagged("WorldPortal") do
		setupPortal(portal)
	end

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local remote = functions and functions:WaitForChild("TeleportTo", 5) :: RemoteFunction?
	if remote then
		remote.OnServerInvoke = function(player: Player, target: any)
			local ok, message = TravelService.teleportTo(player, target)
			return { Success = ok, Message = message }
		end
	end


	Players.PlayerRemoving:Connect(function(player)
		lastMenuTeleport[player.UserId] = nil
	end)

	print("[TravelService] Initialized.")
end

return TravelService
