--!strict
--[[
	ExcavationController
	Client-side controller for excavation interactions.
	
	Responsibilities:
	  1. Detects physical player interaction with excavation spots via ProximityPrompt.
	  2. Sends authoritative excavation requests to DiggingService.
	  3. Provides visual/audio/text feedback for excavation results and cooldowns.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")

local TweenService = game:GetService("TweenService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local EquipmentConfig = require(ReplicatedStorage.Configurations.EquipmentConfig)

local ExcavationController = {}

local player = Players.LocalPlayer
local requestExcavationRemote: RemoteEvent? = nil
local excavationResultRemote: RemoteEvent? = nil

local isRequestPending = false
local clientCooldownEnd = 0
local lastSpot: Instance? = nil -- the part sent with the last request

-------------------------------------------------------------------------
-- DIG ANIMATION (the shovel itself is put in the hand by the server, so
-- everyone sees it; the animation replicates from the local character)
-------------------------------------------------------------------------

local digTrack: AnimationTrack? = nil
local digTrackOwner: Humanoid? = nil
local digToken = 0

local function getDigTrack(): AnimationTrack?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then return nil end
	if digTrack and digTrackOwner == humanoid then return digTrack end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then return nil end
	local animation = Instance.new("Animation")
	animation.AnimationId = EquipmentConfig.DigAnimationId
	local ok, track = pcall(function() return animator:LoadAnimation(animation) end)
	if not ok then return nil end
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = true
	digTrack, digTrackOwner = track, humanoid
	return track
end

local function faceSpot(spot: Instance)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local target = if spot:IsA("BasePart") then spot.Position else nil
	if not (root and target) then return end
	local flat = Vector3.new(target.X, root.Position.Y, target.Z)
	if (flat - root.Position).Magnitude > 0.5 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

local function startDigging(prompt: ProximityPrompt)
	if os.clock() < clientCooldownEnd then return end
	local track = getDigTrack()
	if not track then return end
	digToken += 1
	if prompt.Parent then faceSpot(prompt.Parent) end
	if not track.IsPlaying then
		track:Play(0.15, 1, EquipmentConfig.DigAnimationSpeed)
	end
end

local function stopDigging(after: number)
	digToken += 1
	local token = digToken
	task.delay(after, function()
		if token == digToken and digTrack and digTrack.IsPlaying then
			digTrack:Stop(0.25)
		end
	end)
end

-------------------------------------------------------------------------
-- DIRT MOUNDS (local only: the mound you dug sinks and puffs dirt, then
-- rises back when your cooldown ends; other players see it unchanged)
-------------------------------------------------------------------------

local sunk: { [Model]: boolean } = {}

local function moundOf(spot: Instance?): Model?
	local m = spot and spot.Parent
	return if m and m:IsA("Model") and m:GetAttribute("DigMound") then m else nil
end

local function puff(mound: Model)
	local main = mound.PrimaryPart
	if not main then return end
	local dust = main:FindFirstChild("Dust") :: ParticleEmitter?
	local burst = Instance.new("ParticleEmitter")
	burst.Texture = "rbxasset://textures/particles/smoke_main.dds"
	burst.Color = if dust then dust.Color else ColorSequence.new(Color3.fromRGB(150, 112, 78))
	burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2.2) })
	burst.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	burst.Lifetime = NumberRange.new(0.6, 1.1)
	burst.Speed = NumberRange.new(4, 8)
	burst.SpreadAngle = Vector2.new(60, 60)
	burst.Acceleration = Vector3.new(0, -12, 0)
	burst.Rate = 0
	burst.Parent = main
	burst:Emit(24)
	task.delay(1.5, function() burst:Destroy() end)
end

local function sinkMound(mound: Model, restoreAfter: number)
	if sunk[mound] then return end
	sunk[mound] = true
	puff(mound)
	local originals: { [BasePart]: CFrame } = {}
	local down = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, p in mound:GetDescendants() do
		if p:IsA("BasePart") then
			originals[p] = p.CFrame
			TweenService:Create(p, down, { CFrame = p.CFrame - Vector3.new(0, 0.7, 0) }):Play()
		end
	end
	task.delay(math.max(1, restoreAfter), function()
		local up = TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		for p, cf in originals do
			if p.Parent then TweenService:Create(p, up, { CFrame = cf }):Play() end
		end
		sunk[mound] = nil
	end)
end

--- Mounds of zones the player has not unlocked stay visible but cannot be used.
local function refreshMoundPrompts()
	local zones = workspace:FindFirstChild("DigZones")
	if not zones then return end
	local unlocked = string.split(tostring(player:GetAttribute("UnlockedZones") or ""), ",")
	for _, spot in zones:GetChildren() do
		local open = table.find(unlocked, tostring(spot:GetAttribute("ZoneID"))) ~= nil
		for _, d in spot:GetDescendants() do
			if d:IsA("ProximityPrompt") and moundOf(d.Parent) then
				d.Enabled = open
			end
		end
	end
end

-------------------------------------------------------------------------
-- FEEDBACK HELPER
-------------------------------------------------------------------------

local function showExcavationFeedback(success: boolean, message: string, color: Color3?)
	local prefix = if success then "[Excavation SUCCESS]" else "[Excavation INFO]"
	local outputColor = color or (if success then Color3.fromRGB(80, 220, 100) else Color3.fromRGB(255, 120, 100))

	print(string.format("%s %s", prefix, message))

	-- Display in TextChatService if supported, or standard output
	-- Future phases will hook this directly to MachineUI / HUD
end

-------------------------------------------------------------------------
-- EXCAVATION INTERACTION
-------------------------------------------------------------------------

local function onPromptTriggered(prompt: ProximityPrompt, triggeredPlayer: Player)
	if triggeredPlayer ~= player then return end
	if prompt.Name ~= "ExcavatePrompt" then return end

	local spot = prompt.Parent
	if not spot then return end

	-- Check client-side cooldown to avoid spamming server
	local now = os.clock()
	if now < clientCooldownEnd then
		local remaining = math.ceil(clientCooldownEnd - now)
		showExcavationFeedback(false, string.format("Please wait %d seconds before excavating again.", remaining))
		return
	end

	if isRequestPending then
		return
	end

	isRequestPending = true
	lastSpot = spot
	stopDigging(1.6) -- keep digging a moment after the hold completes

	if requestExcavationRemote then
		requestExcavationRemote:FireServer(spot)
	else
		warn("[ExcavationController] RequestExcavation remote not available.")
		isRequestPending = false
	end
end

-------------------------------------------------------------------------
-- SERVER RESULT HANDLER
-------------------------------------------------------------------------

type ExcavationResultPayload = {
	Success: boolean,
	FossilItem: Types.ItemData?,
	Reason: string?,
	Cooldown: number?,
}

local function onExcavationResult(result: ExcavationResultPayload)
	isRequestPending = false

	if result.Success and result.FossilItem then
		local fossilName = ItemUtils.getDisplayName(result.FossilItem)
		local rarity = result.FossilItem.Rarity
		local rarityColor = ItemUtils.getRarityColor(result.FossilItem)

		if result.Cooldown then
			clientCooldownEnd = os.clock() + result.Cooldown
		end

		local mound = moundOf(lastSpot)
		if mound then
			sinkMound(mound, result.Cooldown or 3)
		end

		showExcavationFeedback(
			true,
			string.format("Discovered %s (%s)! Added to inventory.", fossilName, rarity),
			rarityColor
		)
	else
		local reason = result.Reason or "Excavation failed."
		if result.Cooldown then
			clientCooldownEnd = os.clock() + result.Cooldown
		end

		showExcavationFeedback(false, reason)
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function ExcavationController.init()
	local remoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents", 10) :: Folder?
	if not remoteEvents then
		warn("[ExcavationController] RemoteEvents folder not found!")
		return
	end

	requestExcavationRemote = remoteEvents:WaitForChild("RequestExcavation", 5) :: RemoteEvent?
	excavationResultRemote = remoteEvents:WaitForChild("ExcavationResult", 5) :: RemoteEvent?

	if excavationResultRemote then
		excavationResultRemote.OnClientEvent:Connect(onExcavationResult)
	end

	-- Listen globally to ProximityPrompt triggers
	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)

	-- Dig animation while the dig prompt is held
	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, who: Player)
		if who == player and prompt.Name == "ExcavatePrompt" then
			startDigging(prompt)
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt: ProximityPrompt, who: Player)
		-- released early: stop now (a completed hold already scheduled its own stop)
		if who == player and prompt.Name == "ExcavatePrompt" and not isRequestPending then
			stopDigging(0.1)
		end
	end)

	-- Mound prompts follow the zones the player has unlocked
	player:GetAttributeChangedSignal("UnlockedZones"):Connect(refreshMoundPrompts)
	local zones = workspace:FindFirstChild("DigZones")
	if zones then
		zones.DescendantAdded:Connect(function(d)
			if d:IsA("ProximityPrompt") then task.defer(refreshMoundPrompts) end
		end)
	end
	refreshMoundPrompts()

	print("[ExcavationController] Initialized.")
end

return ExcavationController

