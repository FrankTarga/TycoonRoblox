--!strict
--[[
	FootstepController
	No footstep sounds (owner's choice): mutes Roblox's looped "Running" sound on every
	character. Jumping and landing sounds are kept. Presentation only.
]]

local Players = game:GetService("Players")

local FootstepController = {}

local function mute(sound: Sound)
	sound.Volume = 0
	sound:GetPropertyChangedSignal("Volume"):Connect(function()
		if sound.Volume ~= 0 then sound.Volume = 0 end
	end)
end

local function addCharacter(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not root then return end
	-- Roblox's RbxCharacterSounds may add the sound later
	local function check(child: Instance)
		if child.Name == "Running" and child:IsA("Sound") then mute(child) end
	end
	root.ChildAdded:Connect(check)
	for _, child in root:GetChildren() do
		check(child)
	end
end

local function addPlayer(player: Player)
	player.CharacterAdded:Connect(addCharacter)
	if player.Character then
		task.spawn(addCharacter, player.Character)
	end
end

function FootstepController.init()
	Players.PlayerAdded:Connect(addPlayer)
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end
	print("[FootstepController] Initialized.")
end

return FootstepController
