--!strict
--[[
	BossService
	Boss fights (BossConfig). The server owns hearts, boss health, the attack schedule and
	the result; the client only draws (BossController) and sends "Hit" / "Leave".

	A fight happens in a private arena far from the map, built at runtime (one slot per
	fighting player). Attacks are warned on the floor and checked against the player's
	position when they land; after three of them the boss is tired and can be hit with the
	shovel. Nothing about a running fight is saved. The first win gives the boss egg
	(saved in PlayerData.BossWins together with the egg).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BossConfig = require(ReplicatedStorage.Configurations.BossConfig)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local QuestConfig = require(ReplicatedStorage.Configurations.QuestConfig)

local BossService = {}

local DataService = nil
local InventoryService = nil

local ARENA_ORIGIN = Vector3.new(-800, 150, -800)
local ARENA_SPACING = 200
local INTRO_SECONDS = 3
local PAUSE_SECONDS = 0.9
local SAFE_SECONDS = 1.5
local EDGE_MARGIN = 10 -- the boss's middle never gets closer than this to the rim
local SHOVEL_NAME = "BossShovel"

type Fight = {
	Player: Player,
	Character: Model,
	Boss: BossConfig.BossInfo,
	Slot: number,
	Arena: Model,
	Center: Vector3, -- on the floor, middle of the pit
	Pos: Vector3, -- where the boss stands (floor)
	Dir: Vector3, -- where it faces (flat unit vector)
	Health: number,
	Damage: number, -- health one hit takes (from the player's Dig Power)
	Hearts: number,
	Tired: boolean,
	HitsLeft: number,
	LastHit: number,
	SafeUntil: number,
	Over: boolean,
}

local fights: { [Player]: Fight } = {}
local retryAt: { [number]: number } = {}

-------------------------------------------------------------------------
-- REWARD
-------------------------------------------------------------------------

--- Gives the boss egg, once per player. The flag and the egg live in the same saved
--- table, so they are kept or lost together. True only when the egg was given now.
function BossService.grantReward(userId: number, bossId: string): boolean
	local data = DataService and DataService.getPlayerData(userId) :: any
	local boss = BossConfig.get(bossId)
	if not data or not boss then return false end
	data.BossWins = data.BossWins or {}
	if data.BossWins[bossId] then return false end
	data.BossWins[bossId] = true
	local egg = ItemUtils.createBossEgg(boss.DinosaurID)
	if not egg or not InventoryService.addItem(userId, egg) then
		data.BossWins[bossId] = nil
		return false
	end
	task.spawn(DataService.savePlayerData, userId)
	return true
end

-------------------------------------------------------------------------
-- ARENA
-------------------------------------------------------------------------

local function part(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--- A round dig pit: sand floor, a rim of toy rocks, giant ribs and an invisible wall.
local function buildArena(center: Vector3, radius: number, theme: BossConfig.Theme): Model
	local arena = Instance.new("Model")
	arena.Name = "BossArena"

	local floor = part(arena, Vector3.new(4, radius * 2 + 6, radius * 2 + 6),
		CFrame.new(center - Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), theme.Floor)
	floor.Shape = Enum.PartType.Cylinder
	arena.PrimaryPart = floor
	local pit = part(arena, Vector3.new(0.1, radius * 1.1, radius * 1.1),
		CFrame.new(center + Vector3.new(0, 0.02, 0)) * CFrame.Angles(0, 0, math.pi / 2), theme.Pit)
	pit.Shape = Enum.PartType.Cylinder
	pit.CanCollide = false

	local segments = 32
	local width = 2 * math.pi * (radius + 1) / segments + 0.6
	local random = Random.new(7)
	for i = 1, segments do
		local angle = i / segments * math.pi * 2
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local base = CFrame.lookAt(center + out * (radius + 2), center)
		local height = random:NextInteger(3, 7) * 1.2
		part(arena, Vector3.new(width, height, 4), base * CFrame.new(0, height / 2, 0),
			if i % 2 == 0 then theme.RockA else theme.RockB)
		local wall = part(arena, Vector3.new(width, 40, 2),
			CFrame.lookAt(center + out * (radius + 0.5), center) * CFrame.new(0, 20, 0), Color3.new(1, 1, 1))
		wall.Transparency = 1
		wall.CanQuery = false
		-- giant bone ribs around the pit
		if i % 4 == 0 then
			local ivory = theme.Ribs
			local foot = CFrame.lookAt(center + out * (radius + 5), center)
			part(arena, Vector3.new(2, 14, 2), foot * CFrame.new(0, 7, 0), ivory)
			part(arena, Vector3.new(2, 9, 2), foot * CFrame.new(0, 17, -2.6) * CFrame.Angles(math.rad(-35), 0, 0), ivory)
		end
	end
	return arena
end

local function freeSlot(): number
	local slot = 1
	while true do
		local used = false
		for _, fight in fights do
			if fight.Slot == slot then used = true break end
		end
		if not used then return slot end
		slot += 1
	end
end

-------------------------------------------------------------------------
-- PLAYER
-------------------------------------------------------------------------

local function send(fight: Fight, kind: string, payload: any)
	local folder = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local remote = folder and folder:FindFirstChild("BossFight") :: RemoteEvent?
	if remote then remote:FireClient(fight.Player, kind, payload) end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function spawnCFrame(fight: Fight): CFrame
	local spot = fight.Center + Vector3.new(0, 3.5, fight.Boss.ArenaRadius * 0.65)
	return CFrame.lookAt(spot, Vector3.new(fight.Center.X, spot.Y, fight.Center.Z))
end

--- Next to the boss's NPC, facing them.
local function sendToNpc(player: Player, npcId: string)
	local folder = workspace:FindFirstChild("Npcs")
	local npc = folder and folder:FindFirstChild(npcId)
	local character = player.Character
	if not npc or not npc:IsA("Model") or not character then return end
	local pivot = npc:GetPivot()
	local spot = pivot.Position + pivot.LookVector * 6 + Vector3.new(0, 3.5, 0)
	pcall(function() player:RequestStreamAroundAsync(spot) end)
	character:PivotTo(CFrame.lookAt(spot, Vector3.new(pivot.Position.X, spot.Y, pivot.Position.Z)))
end

--- The player's shovel in the right hand (cosmetic; not DigShovel, which plays the dig pose).
local function giveShovel(player: Player)
	local character = player.Character
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) :: BasePart?
	local data = DataService.getPlayerData(player.UserId) :: any
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local shovels = assets and assets:FindFirstChild("Shovels")
	if not character or not hand or not data or not shovels then return end
	local template = shovels:FindFirstChild(data.Equipment.ActiveShovel) or shovels:FindFirstChild("BASIC_SHOVEL")
	if not template then return end
	local model = template:Clone()
	model.Name = SHOVEL_NAME
	local handle = model:FindFirstChild("Handle") :: BasePart?
	if not handle then model:Destroy() return end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
		end
	end
	local weld = Instance.new("Weld")
	weld.Name = "BossGrip"
	weld.Part0 = hand
	weld.Part1 = handle
	-- blade forward, so the overhead swing (BossController) lands it first
	weld.C0 = CFrame.new(0, -hand.Size.Y / 2, 0) * CFrame.Angles(math.pi / 2, 0, 0)
	weld.C1 = CFrame.new(0, tonumber(template:GetAttribute("GripY")) or 0, 0)
	weld.Parent = handle
	model.Parent = character
end

local function removeShovel(player: Player)
	local shovel = player.Character and player.Character:FindFirstChild(SHOVEL_NAME)
	if shovel then shovel:Destroy() end
end

-------------------------------------------------------------------------
-- FIGHT
-------------------------------------------------------------------------

--- Ends the fight once: result to the client, reward or retry wait, back to the NPC.
local function finish(fight: Fight, won: boolean, escaped: boolean?)
	if fight.Over then return end
	fight.Over = true
	fight.Tired = false
	local player = fight.Player
	local rewarded = false
	if won then
		rewarded = BossService.grantReward(player.UserId, fight.Boss.BossID)
	else
		retryAt[player.UserId] = os.time() + fight.Boss.RetrySeconds
	end
	send(fight, "End", { Won = won, Rewarded = rewarded, Escaped = escaped == true, RetrySeconds = fight.Boss.RetrySeconds })

	task.spawn(function()
		local alive = player.Character == fight.Character
			and fight.Character:FindFirstChildOfClass("Humanoid") ~= nil
			and (fight.Character:FindFirstChildOfClass("Humanoid") :: Humanoid).Health > 0
		if won then task.wait(3) end
		if player.Parent == Players then
			if alive and player.Character == fight.Character then
				removeShovel(player)
				sendToNpc(player, fight.Boss.NpcID)
			else
				-- died in the fight: bring the new character back to the NPC
				local character = player.Character
				if not character or character == fight.Character then
					character = player.CharacterAdded:Wait()
				end
				task.wait(0.6) -- after the normal spawn placement
				sendToNpc(player, fight.Boss.NpcID)
			end
		end
		fight.Arena:Destroy()
		if fights[player] == fight then fights[player] = nil end
	end)
end

--- One heart lost.
local function hurt(fight: Fight)
	fight.Hearts -= 1
	fight.SafeUntil = os.clock() + SAFE_SECONDS
	send(fight, "Hurt", { Hearts = fight.Hearts })
	if fight.Hearts <= 0 then finish(fight, false) end
end

--- Death, respawn, leaving the pit (teleport menu, portal, visit) or falling under it.
local function guard(fight: Fight)
	local character = fight.Player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = rootOf(fight.Player)
	if character ~= fight.Character or not humanoid or humanoid.Health <= 0 or not root then
		finish(fight, false)
		return
	end
	local offset = root.Position - fight.Center
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > fight.Boss.ArenaRadius + 15 or offset.Y > 80 then
		finish(fight, false)
	elseif offset.Y < -12 then
		(fight.Character :: Model):PivotTo(spawnCFrame(fight))
		hurt(fight)
	end
end

--- Waits while watching the player. False once the fight is over.
local function pause(fight: Fight, seconds: number, stopEarly: (() -> boolean)?): boolean
	local untilTime = os.clock() + seconds
	while not fight.Over and os.clock() < untilTime do
		if stopEarly and stopEarly() then break end
		guard(fight)
		task.wait(0.05)
	end
	return not fight.Over
end

local function playerXZ(fight: Fight): (number, number)
	local root = rootOf(fight.Player)
	local position = if root then root.Position else fight.Center
	return position.X, position.Z
end

--- Keeps a floor point inside the part of the pit the boss can stand on.
local function clampToPit(fight: Fight, point: Vector3): Vector3
	local offset = Vector3.new(point.X - fight.Center.X, 0, point.Z - fight.Center.Z)
	local limit = fight.Boss.ArenaRadius - EDGE_MARGIN
	if offset.Magnitude > limit then offset = offset.Unit * limit end
	return fight.Center + offset
end

local function directionTo(fight: Fight, point: Vector3): Vector3
	local flat = Vector3.new(point.X - fight.Pos.X, 0, point.Z - fight.Pos.Z)
	return if flat.Magnitude > 0.5 then flat.Unit else fight.Dir
end

local function playerPoint(fight: Fight): Vector3
	local x, z = playerXZ(fight)
	return Vector3.new(x, fight.Center.Y, z)
end

--- Walks (or just turns) the boss and waits for it. False once the fight is over.
local function move(fight: Fight, target: Vector3, facing: Vector3, seconds: number): boolean
	fight.Pos, fight.Dir = target, facing
	send(fight, "Move", { Position = target, Dir = facing, Seconds = seconds })
	return pause(fight, seconds)
end

--- Walks up to `gap` studs from the player, facing them.
local function approach(fight: Fight, gap: number): boolean
	local goal = playerPoint(fight)
	local facing = directionTo(fight, goal)
	local distance = Vector3.new(goal.X - fight.Pos.X, 0, goal.Z - fight.Pos.Z).Magnitude
	local target = clampToPit(fight, fight.Pos + facing * math.max(0, distance - gap))
	local seconds = math.clamp((target - fight.Pos).Magnitude / fight.Boss.WalkSpeed, 0.25, 2)
	return move(fight, target, facing, seconds)
end

--- How far the boss can run along `facing` before reaching the rim.
local function runway(fight: Fight, facing: Vector3): number
	local offset = fight.Pos - fight.Center
	local limit = fight.Boss.ArenaRadius - EDGE_MARGIN
	local b = offset:Dot(facing)
	return math.max(0, -b + math.sqrt(math.max(0, b * b - offset:Dot(offset) + limit * limit)))
end

--- Warns the shapes, waits, and takes a heart from a player still inside. A `dash` moves
--- the boss there as the attack lands.
local function strike(fight: Fight, attack: string, shapes: { any }, telegraph: number, dash: Vector3?): boolean
	send(fight, "Attack", { Attack = attack, Shapes = shapes, HitAt = workspace:GetServerTimeNow() + telegraph,
		Dash = dash, DashSeconds = fight.Boss.DashSeconds })
	-- a short grace for the player's movement to reach the server
	if not pause(fight, telegraph + 0.1) then return false end
	local x, z = playerXZ(fight)
	if os.clock() >= fight.SafeUntil and BossConfig.isInside(shapes, x, z, 1) then
		hurt(fight)
	end
	if dash then
		fight.Pos = dash
		return pause(fight, fight.Boss.DashSeconds)
	end
	return not fight.Over
end

local function stomp(fight: Fight, telegraph: number): boolean
	if not approach(fight, 10) then return false end
	return strike(fight, "Stomp", { { Kind = "Circle", X = fight.Pos.X, Z = fight.Pos.Z, R = fight.Boss.StompRadius } }, telegraph)
end

--- Two passes: runs at the player, turns around and runs at them again.
local function charge(fight: Fight, telegraph: number): boolean
	for pass = 1, 2 do
		local facing = directionTo(fight, playerPoint(fight))
		if not move(fight, fight.Pos, facing, 0.25) then return false end
		local travel = runway(fight, facing)
		local shapes = { { Kind = "Box", X = fight.Pos.X, Z = fight.Pos.Z, DX = facing.X, DZ = facing.Z,
			Length = travel + EDGE_MARGIN, Width = fight.Boss.LaneWidth } }
		local seconds = if pass == 1 then telegraph else math.max(0.9, telegraph - 0.3)
		if not strike(fight, "Charge", shapes, seconds, fight.Pos + facing * travel) then return false end
	end
	return pause(fight, PAUSE_SECONDS)
end

--- Roars from near the middle: one bone on the player, the others around the pit.
local function boneRain(fight: Fight, telegraph: number, random: Random): boolean
	local boss, center = fight.Boss, fight.Center
	local target = fight.Pos:Lerp(center, 0.5)
	if not move(fight, target, directionTo(fight, playerPoint(fight)), 0.8) then return false end
	local x, z = playerXZ(fight)
	local shapes = { { Kind = "Circle", X = x, Z = z, R = boss.BoneRadius } }
	for i = 2, boss.BoneCount do
		local angle = random:NextNumber(0, math.pi * 2)
		local distance = random:NextNumber(boss.BodyRadius, boss.ArenaRadius - boss.BoneRadius)
		shapes[i] = { Kind = "Circle", X = center.X + math.cos(angle) * distance,
			Z = center.Z + math.sin(angle) * distance, R = boss.BoneRadius }
	end
	return strike(fight, "BoneRain", shapes, telegraph)
end

local function run(fight: Fight)
	local boss = fight.Boss
	local random = Random.new()
	local cycle = 0
	if not pause(fight, INTRO_SECONDS) then return end
	while not fight.Over and cycle < boss.Rounds do
		local telegraph = math.max(boss.MinTelegraph, boss.Telegraph - cycle * boss.TelegraphStep)
		if not stomp(fight, telegraph) or not pause(fight, PAUSE_SECONDS) then return end
		if not charge(fight, telegraph) then return end
		if not boneRain(fight, telegraph, random) or not pause(fight, PAUSE_SECONDS) then return end
		-- comes close before collapsing, so the player can reach it
		if not approach(fight, 16) then return end
		fight.Tired = true
		fight.HitsLeft = boss.HitsPerTired
		send(fight, "Tired", { Seconds = boss.TiredSeconds, Round = cycle + 1, Rounds = boss.Rounds,
			Position = fight.Pos, Dir = fight.Dir })
		if not pause(fight, boss.TiredSeconds, function() return fight.HitsLeft <= 0 end) then return end
		fight.Tired = false
		send(fight, "Recover", {})
		if not pause(fight, PAUSE_SECONDS) then return end
		cycle += 1
	end
	finish(fight, false, true) -- out of rounds: the boss gets away (no-op if already over)
end
--- A shovel hit reported by the client; checked here.
function BossService.hit(player: Player)
	local fight = fights[player]
	local root = rootOf(player)
	if not fight or fight.Over or not fight.Tired or fight.HitsLeft <= 0 or not root then return end
	local now = os.clock()
	if now - fight.LastHit < fight.Boss.HitCooldown * 0.8 then return end -- network jitter
	if not BossConfig.isInReach(fight.Boss, fight.Pos.X, fight.Pos.Z, fight.Dir.X, fight.Dir.Z,
		root.Position.X, root.Position.Z) then return end
	fight.LastHit = now
	fight.HitsLeft -= 1
	fight.Health = math.max(0, fight.Health - fight.Damage)
	send(fight, "Damaged", { Health = fight.Health, Damage = fight.Damage })
	if fight.Health <= 0 then finish(fight, true) end
end

--- Starts the NPC's boss fight for a player who asked for it. → ok, message
function BossService.start(player: Player, npcId: string): (boolean, string)
	local boss = BossConfig.getByNpc(npcId)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not boss or not data then return false, "No boss here" end
	if not BossConfig.isUnlocked(data, boss) then return false, "Finish all my missions first" end
	local mission = data.NpcQuests[boss.NpcID]
	if mission.Step == QuestConfig.chainLength(boss.NpcID) and not mission.Accepted then
		return false, "Accept the mission first"
	end
	if BossConfig.isBeaten(data, boss) then return false, "You already beat it!" end
	if fights[player] then return false, "You are already fighting" end
	local wait = (retryAt[player.UserId] or 0) - os.time()
	if wait > 0 then return false, string.format("Rest first! %ds", wait) end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 or not rootOf(player) then
		return false, "Try again in a moment"
	end

	local slot = freeSlot()
	local center = ARENA_ORIGIN + Vector3.new(0, 0, -(slot - 1) * ARENA_SPACING)
	local arena = buildArena(center, boss.ArenaRadius, boss.Theme)
	local fight: Fight = {
		Player = player, Character = character, Boss = boss, Slot = slot, Arena = arena, Center = center, Pos = center, Dir = Vector3.new(0, 0, 1),
		Health = boss.Health, Damage = BossConfig.getHitDamage(data, boss), Hearts = boss.Hearts, Tired = false, HitsLeft = 0, LastHit = 0, SafeUntil = 0, Over = false,
	}
	fights[player] = fight -- before anything yields: one fight per player

	arena.ModelStreamingMode = Enum.ModelStreamingMode.PersistentPerPlayer
	local folder = workspace:FindFirstChild("BossArenas")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "BossArenas"
		folder.Parent = workspace
	end
	arena.Parent = folder
	arena:AddPersistentPlayer(player)

	task.spawn(function()
		humanoid:UnequipTools()
		humanoid.Sit = false
		pcall(function() player:RequestStreamAroundAsync(center) end)
		if player.Parent ~= Players or player.Character ~= character then
			finish(fight, false)
			return
		end
		character:PivotTo(spawnCFrame(fight))
		giveShovel(player)
		send(fight, "Start", { BossID = boss.BossID, Center = center, Health = fight.Health, Hearts = fight.Hearts, Damage = fight.Damage })
		run(fight)
	end)
	return true, "Fight!"
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function BossService.init()
	DataService = require(ServerScriptService.Services.DataService)
	InventoryService = require(ServerScriptService.Services.InventoryService)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local input = events and events:WaitForChild("BossInput", 5) :: RemoteEvent?
	if input then
		input.OnServerEvent:Connect(function(player: Player, action: any)
			if action == "Hit" then
				BossService.hit(player)
			elseif action == "Leave" then
				local fight = fights[player]
				if fight then finish(fight, false) end
			end
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		local fight = fights[player]
		if fight then
			fight.Over = true
			fight.Arena:Destroy()
			fights[player] = nil
		end
		-- the retry wait is kept: rejoining the same server does not skip it
	end)

	print("[BossService] Initialized.")
end

return BossService
