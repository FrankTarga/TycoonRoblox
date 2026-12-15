--!strict
--[[
	NpcController
	Client side of the zone NPCs (server: NpcService, data: NpcConfig).
	  - A name tag over each NPC: name and title in its colour.
	  - Locked zone NPCs (zone not in the player's UnlockedZones attribute, mirrored by
	    UnlockService): the tag turns grey with a 🔒 marker, the prompt says "Locked" and
	    talking only gives the short "Unlock the <zone> first!" greeting.
	  - Talking (the "Talk" prompt): the server answers with the NPC's mission dialog
	    (NpcDialog, QuestService). Offer → ACCEPT / LATER, in progress → the objectives,
	    finished → CLAIM. With no mission left the NPC says a short line in a speech bubble.
	  - A "!" (mission to accept) or "?" (mission to turn in) floats over the NPC
	    (QuestUpdated.Marks, see QuestController.onUpdate).
	Missions are checked and paid on the server; this only shows them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local NpcConfig = require(ReplicatedStorage.Configurations.NpcConfig)
local ZoneConfig = require(ReplicatedStorage.Configurations.ZoneConfig)

local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))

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
	Mark: BillboardGui,
	MarkText: TextLabel,
	NextLine: number,
	BubbleStamp: number,
}

local views: { [Model]: NpcView } = {}
local marks: { [string]: string } = {} -- NpcID → "!" | "?" (server)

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
	view.Mark.Enabled = false -- same spot as the bubble
	local stamp = os.clock()
	view.BubbleStamp = stamp
	task.delay(NpcConfig.BubbleSeconds, function()
		if view.BubbleStamp == stamp then
			view.Bubble.Enabled = false
			view.Mark.Enabled = view.MarkText.Text ~= ""
		end
	end)
end

local function sayLocked(view: NpcView)
	local zone = ZoneConfig.getZone(view.Info.ZoneID)
	say(view, string.format(NpcConfig.LockedGreeting, if zone then zone.Name else "zone"))
end

local function sayNextLine(view: NpcView)
	local lines = view.Info.Lines
	if #lines == 0 then return end
	say(view, lines[view.NextLine])
	view.NextLine = view.NextLine % #lines + 1
end

local function applyMark(view: NpcView)
	local mark = if isUnlocked(view.Info.ZoneID) then marks[view.Info.NpcID] else nil
	view.Mark.Enabled = mark ~= nil
	view.MarkText.Text = mark or ""
	view.MarkText.TextColor3 = if mark == "?" then UIKit.Colors.Money else UIKit.Colors.Gold
end

local function viewOf(npcId: string): NpcView?
	for _, view in views do
		if view.Info.NpcID == npcId then return view end
	end
	return nil
end

-------------------------------------------------------------------------
-- MISSION DIALOG (bottom centre)
-------------------------------------------------------------------------

local DIALOG_W = 420

--- Short money / count text: 1500 → "1,500"; 22000 → "22K"; 1500000 → "1.5M".
local function ItemFormat(n: number): string
	n = math.floor(n)
	if n >= 1e6 then return (string.gsub(string.format("%.1fM", n / 1e6), "%.0M", "M")) end
	if n >= 1e4 then return (string.gsub(string.format("%.1fK", n / 1e3), "%.0K", "K")) end
	local out = string.gsub(string.reverse(tostring(n)), "(%d%d%d)", "%1,")
	return (string.gsub(string.reverse(out), "^,", ""))
end
local dialogGui: ScreenGui? = nil
local dialogNpc: string? = nil
local busy = false

local function closeDialog()
	if dialogGui then dialogGui:Destroy() end
	dialogGui = nil
	dialogNpc = nil
end

local showDialog: (dialog: any) -> ()

local function act(npcId: string, kind: string)
	if busy then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local fn = folder and folder:FindFirstChild("NpcQuestAction") :: RemoteFunction?
	if not fn then return end
	busy = true
	local ok, result = pcall(function()
		return fn:InvokeServer(npcId, kind)
	end)
	busy = false
	if not ok or typeof(result) ~= "table" then return end
	if result.Dialog and result.Dialog.Mode ~= "Done" and result.Dialog.Mode ~= "Locked" then
		showDialog(result.Dialog)
	else
		closeDialog()
	end
	if not result.Success and result.Message then
		local view = viewOf(npcId)
		if view then say(view, tostring(result.Message)) end
	end
end

function showDialog(dialog: any)
	closeDialog()
	local npc = NpcConfig.getNpc(tostring(dialog.NpcID))
	if not npc then return end
	local mode = tostring(dialog.Mode)

	local gui = Instance.new("ScreenGui")
	gui.Name = "NpcDialogGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")
	dialogGui, dialogNpc = gui, npc.NpcID

	local objectives = if typeof(dialog.Objectives) == "table" then dialog.Objectives else {}
	local h = if mode == "Boss" then 196 else 132 + #objectives * 24 + 48
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -110)
	frame.Size = UDim2.fromOffset(DIALOG_W, h)
	frame.BackgroundColor3 = UIKit.Colors.Panel
	frame.BorderSizePixel = 0
	frame.Parent = gui
	UIKit.corner(frame, 14)
	UIKit.stroke(frame, UIKit.Theme.Outline, 4)
	local scale = Instance.new("UIScale")
	scale.Scale = 0.7
	scale.Parent = frame
	TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

	-- header band in the NPC's colour: name + mission number
	local band = Instance.new("Frame")
	band.Size = UDim2.new(1, 0, 0, 40)
	band.BackgroundColor3 = npc.Color
	band.BorderSizePixel = 0
	band.Parent = frame
	UIKit.corner(band, 14)
	UIKit.gradient(band, 0.35)
	local name = UIKit.label(band, npc.Name, 22, UIKit.Colors.Text, UIKit.Theme.Font)
	name.Position = UDim2.fromOffset(14, 0)
	name.Size = UDim2.new(0.6, 0, 1, 0)
	local step = UIKit.label(band, if mode == "Boss" then "BOSS FIGHT"
		else string.format("MISSION %d/%d", tonumber(dialog.Step) or 0, tonumber(dialog.Total) or 0), 16, UIKit.Colors.Text, UIKit.Theme.Font)
	step.TextXAlignment = Enum.TextXAlignment.Right
	step.AnchorPoint = Vector2.new(1, 0)
	step.Position = UDim2.new(1, -14, 0, 0)
	step.Size = UDim2.new(0.4, 0, 1, 0)

	local title = UIKit.label(frame, if mode == "Boss" then tostring(dialog.BossName or "") else tostring(dialog.Title or ""),
		24, UIKit.Colors.Gold, UIKit.Theme.Font)
	title.Position = UDim2.fromOffset(16, 46)
	title.Size = UDim2.new(1, -32, 0, 30)

	local y = 80
	for _, row in objectives do
		local current, target = tonumber(row.Current) or 0, tonumber(row.Target) or 1
		local done = current >= target
		local line = UIKit.label(frame, string.format("%s  %s", if done then "✅" else "▫️", tostring(row.Text)), 15,
			if done then UIKit.Colors.Money else UIKit.Colors.Text)
		line.Position = UDim2.fromOffset(18, y)
		line.Size = UDim2.new(1, -110, 0, 22)
		local count = UIKit.label(frame, string.format("%s / %s", ItemFormat(current), ItemFormat(target)), 15,
			if done then UIKit.Colors.Money else UIKit.Colors.SubText)
		count.TextXAlignment = Enum.TextXAlignment.Right
		count.AnchorPoint = Vector2.new(1, 0)
		count.Position = UDim2.new(1, -16, 0, y)
		count.Size = UDim2.fromOffset(90, 22)
		y += 24
	end

	local reward = UIKit.label(frame, if mode == "Boss" then "Reward:  🥚 " .. tostring(dialog.BossName or "") .. " Egg"
		else string.format("Reward:  💵 $%s   ⭐ %s XP", ItemFormat(tonumber(dialog.Reward) or 0), ItemFormat(tonumber(dialog.XP) or 0)), 16, UIKit.Colors.Text)
	reward.Position = UDim2.fromOffset(16, y + 6)
	reward.Size = UDim2.new(1, -32, 0, 24)

	if mode == "Boss" then
		local have, need = tonumber(dialog.Power) or 0, tonumber(dialog.NeededPower) or 0
		local power = UIKit.label(frame, string.format("%s  Dig Power: %s / %s%s", if have >= need then "✅" else "⚠️",
			ItemFormat(have), ItemFormat(need), if have >= need then "" else "  (AFK dig in your park)"), 15,
			if have >= need then UIKit.Colors.Money else UIKit.Colors.Gold)
		power.Position = UDim2.fromOffset(16, y + 32)
		power.Size = UDim2.new(1, -32, 0, 22)
	end

	-- buttons
	local function button(text: string, color: Color3, x: number, w: number, onClick: () -> ())
		local b = UIKit.button(frame, text, color)
		b.TextSize = 20
		b.AnchorPoint = Vector2.new(0.5, 1)
		b.Position = UDim2.new(0.5, x, 1, -12)
		b.Size = UDim2.fromOffset(w, 42)
		UIKit.pressFeedback(b)
		b.Activated:Connect(onClick)
	end
	local npcId = npc.NpcID
	if mode == "Boss" then
		button("FIGHT!", UIKit.Colors.Danger, -80, 150, function() act(npcId, "Boss") end)
		button("LATER", UIKit.Colors.Disabled, 80, 150, closeDialog)
	elseif mode == "Offer" then
		button("ACCEPT", UIKit.Colors.Buy, -80, 150, function() act(npcId, "Accept") end)
		button("LATER", UIKit.Colors.Disabled, 80, 150, closeDialog)
	elseif mode == "Ready" then
		button("CLAIM", UIKit.Colors.Gold, -80, 150, function() act(npcId, "Claim") end)
		button("LATER", UIKit.Colors.Disabled, 80, 150, closeDialog)
	else
		button("OK", UIKit.Colors.Equip, 0, 160, closeDialog)
	end
end

local function onDialog(dialog: any)
	if typeof(dialog) ~= "table" then return end
	local view = viewOf(tostring(dialog.NpcID))
	if dialog.Mode == "Locked" then
		if view then sayLocked(view) end
	elseif dialog.Mode == "Done" then
		if view then sayNextLine(view) end
	else
		showDialog(dialog)
	end
end

local function talk(view: NpcView)
	-- locked: answered here; otherwise the server sends the mission dialog (onDialog)
	if not isUnlocked(view.Info.ZoneID) then
		sayLocked(view)
	end
end

local function setup(model: Instance)
	if not model:IsA("Model") or views[model] then return end
	local info = NpcConfig.getNpc(tostring(model:GetAttribute("NpcID") or model.Name))
	if not info then return end
	local torso = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if not torso then return end
	-- (a model streamed out and back in comes with the old gui still on it)
	for _, old in model:GetChildren() do
		if old.Name == "NpcTag" or old.Name == "NpcBubble" or old.Name == "NpcMark" then old:Destroy() end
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

	-- Mission mark ("!" to accept, "?" to turn in), above the name tag; hidden while
	-- the speech bubble shows (same spot)
	local markGui = Instance.new("BillboardGui")
	markGui.Name = "NpcMark"
	markGui.Adornee = torso
	markGui.Size = UDim2.fromOffset(48, 56)
	markGui.StudsOffset = Vector3.new(0, top + 3.4, 0)
	markGui.MaxDistance = 120
	markGui.LightInfluence = 0
	markGui.Enabled = false
	markGui.Parent = model
	local markText = Instance.new("TextLabel")
	markText.BackgroundTransparency = 1
	markText.Size = UDim2.fromScale(1, 1)
	markText.Font = Enum.Font.FredokaOne
	markText.TextScaled = true
	markText.Parent = markGui
	stroke(markText, 3, Enum.ApplyStrokeMode.Contextual)

	local view: NpcView = {
		Model = model,
		Info = info,
		Tag = tag,
		NameLabel = nameLabel,
		TitleLabel = titleLabel,
		Bubble = bubble,
		BubbleText = text,
		Prompt = model:FindFirstChild("TalkPrompt", true) :: ProximityPrompt?,
		Mark = markGui,
		MarkText = markText,
		NextLine = 1,
		BubbleStamp = 0,
	}
	views[model] = view
	applyLock(view)
	applyMark(view)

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
			applyMark(view)
		end
	end)

	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
		local dialogRemote = remotes:WaitForChild("NpcDialog", 10) :: RemoteEvent?
		if dialogRemote then
			dialogRemote.OnClientEvent:Connect(onDialog)
		end
		local questRemote = remotes:WaitForChild("QuestUpdated", 10) :: RemoteEvent?
		if questRemote then
			questRemote.OnClientEvent:Connect(function(payload: any)
				if typeof(payload) ~= "table" or typeof(payload.Marks) ~= "table" then return end
				marks = payload.Marks
				for _, view in views do
					applyMark(view)
				end
			end)
		end
	end)

	-- the dialog closes when the player walks away from the NPC
	task.spawn(function()
		while true do
			task.wait(0.4)
			if dialogNpc then
				local view = viewOf(dialogNpc)
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not view or not root or (view.Model:GetPivot().Position - root.Position).Magnitude > NpcConfig.TalkDistance + 6 then
					closeDialog()
				end
			end
		end
	end)
	print("[NpcController] Initialized.")
end

return NpcController
