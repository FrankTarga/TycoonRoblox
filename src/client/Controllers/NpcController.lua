--!strict
--[[
	NpcController
	Client side of the zone NPCs (server: NpcService, data: NpcConfig).
	  - A name tag over each NPC: name and title in its colour.
	  - Locked zone NPCs (zone not in the player's UnlockedZones attribute, mirrored by
	    UnlockService): the tag turns grey with a 🔒 marker, the prompt says "Locked" and
	    talking only gives the short "Unlock the <zone> first!" greeting.
	  - Talking (the "Talk" prompt) shows the NPC's next line in a small speech bubble
	    for a few seconds (the lines are kept short on purpose).
	Everything here is cosmetic; the NPCs hold no game state.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local NpcConfig = require(ReplicatedStorage.Configurations.NpcConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local NpcController = {}

local player = Players.LocalPlayer
local OUTLINE = Color3.fromRGB(16, 18, 30)
local LOCKED_GREY = Color3.fromRGB(150, 155, 165)

type NpcView = {
	Model: Model,
	Info: NpcConfig.NpcInfo,
	Tag: BillboardGui,
	NameLabel: TextLabel,
	TitleLabel: TextLabel,
	Bubble: BillboardGui,
	BubbleText: TextLabel,
	Prompt: ProximityPrompt?,
	NextLine: number,
	BubbleStamp: number,
}

local views: { [Model]: NpcView } = {}

local function isUnlocked(zoneId: string): boolean
	local zone = ZoneConfig.getZone(zoneId)
	if zone and zone.UnlockCost <= 0 then return true end
	local unlocked = string.split(tostring(player:GetAttribute("UnlockedZones") or ""), ",")
	return table.find(unlocked, zoneId) ~= nil
end

local function stroke(parent: Instance, thickness: number, mode: Enum.ApplyStrokeMode)
	local s = Instance.new("UIStroke")
	s.Color = OUTLINE
	s.Thickness = thickness
	s.ApplyStrokeMode = mode
	s.Parent = parent
end

local function label(parent: Instance, font: Enum.Font, pos: UDim2, size: UDim2, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos
	l.Size = size
	l.Font = font
	l.TextScaled = true
	l.TextColor3 = color
	l.Parent = parent
	stroke(l, 2, Enum.ApplyStrokeMode.Contextual)
	return l
end

local function applyLock(view: NpcView)
	local unlocked = isUnlocked(view.Info.ZoneID)
	if unlocked then
		view.NameLabel.Text = view.Info.Name
		view.NameLabel.TextColor3 = Color3.new(1, 1, 1)
		view.TitleLabel.Text = view.Info.Title
		view.TitleLabel.TextColor3 = view.Info.Color
	else
		view.NameLabel.Text = "🔒 " .. view.Info.Name
		view.NameLabel.TextColor3 = LOCKED_GREY
		view.TitleLabel.Text = "Locked"
		view.TitleLabel.TextColor3 = LOCKED_GREY
	end
	if view.Prompt then
		view.Prompt.ActionText = if unlocked then "Talk" else "Locked"
	end
end

local function say(view: NpcView, text: string)
	view.BubbleText.Text = text
	view.Bubble.Enabled = true
	local frame = view.Bubble:FindFirstChild("Frame") :: Frame?
	if frame then
		local scale = frame:FindFirstChildOfClass("UIScale") :: UIScale?
		if scale then
			scale.Scale = 0.6
			TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end
	local stamp = os.clock()
	view.BubbleStamp = stamp
	task.delay(NpcConfig.BubbleSeconds, function()
		if view.BubbleStamp == stamp then
			view.Bubble.Enabled = false
		end
	end)
end

local function talk(view: NpcView)
	if not isUnlocked(view.Info.ZoneID) then
		local zone = ZoneConfig.getZone(view.Info.ZoneID)
		say(view, string.format(NpcConfig.LockedGreeting, if zone then zone.Name else "zone"))
		return
	end
	local lines = view.Info.Lines
	if #lines == 0 then return end
	say(view, lines[view.NextLine])
	view.NextLine = view.NextLine % #lines + 1
end

local function setup(model: Instance)
	if not model:IsA("Model") or views[model] then return end
	local info = NpcConfig.getNpc(tostring(model:GetAttribute("NpcID") or model.Name))
	if not info then return end
	local torso = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if not torso then return end
	-- (a model streamed out and back in comes with the old gui still on it)
	for _, old in model:GetChildren() do
		if old.Name == "NpcTag" or old.Name == "NpcBubble" then old:Destroy() end
	end
	local cf, size = model:GetBoundingBox()
	local top = cf.Position.Y + size.Y / 2 - torso.Position.Y

	-- Name tag
	local tag = Instance.new("BillboardGui")
	tag.Name = "NpcTag"
	tag.Adornee = torso
	tag.Size = UDim2.fromOffset(220, 56)
	tag.StudsOffset = Vector3.new(0, top + 1.4, 0)
	tag.MaxDistance = 90
	tag.LightInfluence = 0
	tag.AlwaysOnTop = false
	tag.Parent = model
	local nameLabel = label(tag, Enum.Font.FredokaOne, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.6), Color3.new(1, 1, 1))
	local titleLabel = label(tag, Enum.Font.GothamBold, UDim2.fromScale(0.1, 0.6), UDim2.fromScale(0.8, 0.38), info.Color)

	-- Speech bubble (above the tag)
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "NpcBubble"
	bubble.Adornee = torso
	bubble.Size = UDim2.fromOffset(200, 48) -- short lines (NpcConfig)
	bubble.StudsOffset = Vector3.new(0, top + 3.1, 0)
	bubble.MaxDistance = 60
	bubble.LightInfluence = 0
	bubble.Enabled = false
	bubble.Parent = model
	local frame = Instance.new("Frame")
	frame.Name = "Frame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	frame.BorderSizePixel = 0
	frame.Parent = bubble
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = frame
	stroke(frame, 3, Enum.ApplyStrokeMode.Border)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = frame
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextWrapped = true
	text.TextColor3 = Color3.fromRGB(30, 34, 48)
	text.Parent = frame

	local view: NpcView = {
		Model = model,
		Info = info,
		Tag = tag,
		NameLabel = nameLabel,
		TitleLabel = titleLabel,
		Bubble = bubble,
		BubbleText = text,
		Prompt = model:FindFirstChild("TalkPrompt", true) :: ProximityPrompt?,
		NextLine = 1,
		BubbleStamp = 0,
	}
	views[model] = view
	applyLock(view)

	local function hook(prompt: ProximityPrompt)
		view.Prompt = prompt
		applyLock(view)
		prompt.Triggered:Connect(function()
			talk(view)
		end)
	end
	if view.Prompt then
		hook(view.Prompt)
	else
		model.DescendantAdded:Connect(function(d)
			if d:IsA("ProximityPrompt") and d.Name == "TalkPrompt" then hook(d) end
		end)
	end
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then views[model] = nil end
	end)
end

function NpcController.init()
	task.spawn(function()
		local folder = workspace:WaitForChild("Npcs", 60)
		if not folder then
			warn("[NpcController] Workspace.Npcs not found.")
			return
		end
		folder.ChildAdded:Connect(setup)
		for _, model in folder:GetChildren() do
			setup(model)
		end
	end)
	player:GetAttributeChangedSignal("UnlockedZones"):Connect(function()
		for _, view in views do
			applyLock(view)
		end
	end)
	print("[NpcController] Initialized.")
end

return NpcController
