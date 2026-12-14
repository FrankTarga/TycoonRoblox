--!strict
--[[
	FootstepController
	Toy-brick footsteps for every player: one short plastic clack per step, with a small
	random pitch so it never sounds like a loop. Roblox's own looped "Running" sound is
	muted. Presentation only.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local FootstepController = {}

local STEP_SOUND = "rbxassetid://9117573402" -- Pro Sound Effects: hollow plastic hit (0.4 s)
local VOLUME = 0.18
local PITCH_MIN, PITCH_MAX = 0.75, 0.9 -- below 1: a duller, deeper tap
local HIGH_CUT = -30 -- dB taken off the high frequencies (the sharp part of the hit)
local STRIDE = 4.6 -- studs per step (about 3.5 steps a second at walk speed)
local MIN_SPEED = 2

local localPlayer = Players.LocalPlayer
local rng = Random.new()

type Walker = { Root: BasePart, Humanoid: Humanoid, Sound: Sound, Distance: number }
local walkers: { [Player]: Walker } = {}

local function mute(sound: Sound)
	sound.Volume = 0
	sound:GetPropertyChangedSignal("Volume"):Connect(function()
		if sound.Volume ~= 0 then sound.Volume = 0 end
	end)
end

local function addCharacter(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not root or not humanoid or player.Character ~= character then return end

	-- the default looped steps (added by Roblox's RbxCharacterSounds, maybe later)
	local function check(child: Instance)
		if child.Name == "Running" and child:IsA("Sound") then mute(child) end
	end
	root.ChildAdded:Connect(check)
	for _, child in root:GetChildren() do
		check(child)
	end

	local sound = Instance.new("Sound")
	sound.Name = "BrickStep"
	sound.SoundId = STEP_SOUND
	sound.Volume = VOLUME
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = 60
	sound.Parent = root
	local soften = Instance.new("EqualizerSoundEffect")
	soften.HighGain = HIGH_CUT
	soften.MidGain = -6
	soften.LowGain = 0
	soften.Parent = sound
	walkers[player] = { Root = root, Humanoid = humanoid, Sound = sound, Distance = 0 }
end

local function step(dt: number)
	for player, walker in walkers do
		local root, humanoid = walker.Root, walker.Humanoid
		if not root.Parent or humanoid.Health <= 0 then continue end
		local velocity = root.AssemblyLinearVelocity
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		-- other players' floor is not reliably known here: a steady height will do
		local grounded = if player == localPlayer
			then humanoid.FloorMaterial ~= Enum.Material.Air
			else math.abs(velocity.Y) < 2
		if speed < MIN_SPEED or not grounded or humanoid.Sit or humanoid:GetState() == Enum.HumanoidStateType.Swimming then
			walker.Distance = STRIDE * 0.6 -- the first step sounds soon after starting
			continue
		end
		walker.Distance += speed * dt
		if walker.Distance >= STRIDE then
			walker.Distance %= STRIDE
			walker.Sound.PlaybackSpeed = rng:NextNumber(PITCH_MIN, PITCH_MAX)
			walker.Sound:Play()
		end
	end
end

local function addPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		addCharacter(player, character)
	end)
	if player.Character then
		task.spawn(addCharacter, player, player.Character)
	end
end

function FootstepController.init()
	Players.PlayerAdded:Connect(addPlayer)
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		walkers[player] = nil
	end)
	RunService.Heartbeat:Connect(step)
	print("[FootstepController] Initialized.")
end

return FootstepController
