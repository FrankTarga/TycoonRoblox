--!strict
--[[
	TutorialController
	Draws the first-cycle tutorial (TutorialService sets the player attribute
	"TutorialStep"): a banner with what to do and a golden trail with an arrow over the
	place to go. Presentation only.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local TutorialController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local ATTRIBUTE = "TutorialStep"
local GOLD = Color3.fromRGB(255, 214, 60)
local DONE_SECONDS = 8

-- {Tap} / {tap} become "Tap" on touch screens and "Click" elsewhere
local TEXTS: { [string]: string } = {
	Dig = "1/5  Dig up a fossil! Follow the arrow to a dirt mound.",
	Clean = "2/5  {Tap} your fossil in the bar below, then clean it at your Cleaning Station.",
	Extract = "3/5  Hold the clean fossil and use your DNA Extractor.",
	Extracting = "3/5  Your egg is being made... wait at the DNA Extractor.",
	Collect = "3/5  Your egg is ready! Take it from the DNA Extractor.",
	Place = "4/5  Hold the egg, then {tap} the floor of your cage.",
	Hatching = "5/5  Your egg is hatching! Dig more fossils while you wait.",
	Open = "5/5  It is ready! {Tap} the Eggs button and open your egg.",
	Done = "🎉 Your first dinosaur! It now earns money for your park.",
}

-- structure of the player's own plot each step points to
local TARGET_TAGS: { [string]: string } = {
	Clean = "CleaningStation",
	Extract = "DNAExtractor",
	Extracting = "DNAExtractor",
	Collect = "DNAExtractor",
	Place = "DinosaurCage",
}

local banner: TextLabel? = nil
local beam: Beam? = nil
local fromAttachment: Attachment? = nil
local toAttachment: Attachment? = nil
local marker: BillboardGui? = nil

local function ownPlotModel(tag: string): PVInstance?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then return nil end
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("PVInstance") and inst:IsDescendantOf(plots) then
			local plot: Instance = inst
			while plot.Parent and plot.Parent ~= plots do
				plot = plot.Parent
			end
			if plot:GetAttribute("OwnerUserId") == player.UserId then
				return inst
			end
		end
	end
	return nil
end

--- The nearest of the player's own dirt mounds in the first area.
local function nearestMound(from: Vector3): PVInstance?
	local digZones = workspace:FindFirstChild("DigZones")
	if not digZones then return nil end
	local best: PVInstance? = nil
	local bestDistance = math.huge
	for _, key in string.split(tostring(player:GetAttribute("ActiveMounds") or ""), ",") do
		local parts = string.split(key, "/")
		local spot = digZones:FindFirstChild(parts[1])
		local mound = spot and parts[2] and spot:FindFirstChild(parts[2])
		if spot and mound and mound:IsA("PVInstance") and spot:GetAttribute("ZoneID") == "BEGINNER_SITE" then
			local distance = (mound:GetPivot().Position - from).Magnitude
			if distance < bestDistance then
				best, bestDistance = mound, distance
			end
		end
	end
	return best
end

local function rootPart(): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function update()
	local step = player:GetAttribute(ATTRIBUTE)
	local root = rootPart()
	local target: PVInstance? = nil
	if typeof(step) == "string" and root then
		if step == "Dig" or step == "Hatching" then
			target = nearestMound(root.Position)
		elseif TARGET_TAGS[step] then
			target = ownPlotModel(TARGET_TAGS[step])
		end
	end

	local from, to, line, arrow = fromAttachment, toAttachment, beam, marker
	if not (from and to and line and arrow) then return end
	if not target or not root then
		line.Enabled = false
		arrow.Enabled = false
		return
	end
	local position = target:GetPivot().Position
	from.Parent = root
	to.WorldPosition = position + Vector3.new(0, 2, 0)
	line.Enabled = (position - root.Position).Magnitude > 10
	arrow.Enabled = true
end

local function showStep()
	local label = banner
	if not label then return end
	local step = player:GetAttribute(ATTRIBUTE)
	local text = if typeof(step) == "string" then TEXTS[step] else nil
	if not text then
		label.Visible = false
		return
	end
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local verb = if touch then "Tap" else "Click"
	label.Text = (string.gsub(string.gsub(text, "{Tap}", verb), "{tap}", string.lower(verb)))
	label.Visible = true
	if step == "Done" then
		task.delay(DONE_SECONDS, function()
			if player:GetAttribute(ATTRIBUTE) == "Done" then label.Visible = false end
		end)
	end
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local label = Instance.new("TextLabel")
	label.Name = "Banner"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.BackgroundColor3 = UIKit.Colors.Panel
	label.BackgroundTransparency = 0.1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = UIKit.Theme.Font
	label.TextWrapped = true
	label.Visible = false
	label.Parent = gui
	UIKit.corner(label, 12)
	local stroke = Instance.new("UIStroke")
	stroke.Color = GOLD
	stroke.Thickness = 3
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = label
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = label
	UIKit.watchCompact(function(compact)
		label.Position = UDim2.new(0.5, 0, 0, if compact then 90 else 84)
		label.Size = UDim2.fromOffset(if compact then 300 else 480, if compact then 46 else 56)
		label.TextSize = if compact then 15 else 20
	end)
	banner = label

	local from = Instance.new("Attachment")
	from.Name = "TutorialFrom"
	local to = Instance.new("Attachment")
	to.Name = "TutorialTo"
	to.Parent = workspace.Terrain
	local line = Instance.new("Beam")
	line.Name = "TutorialBeam"
	line.Attachment0 = from
	line.Attachment1 = to
	line.Color = ColorSequence.new(GOLD)
	line.Transparency = NumberSequence.new(0.25)
	line.Width0 = 0.7
	line.Width1 = 0.7
	line.FaceCamera = true
	line.LightInfluence = 0
	line.Segments = 12
	line.CurveSize0 = 0
	line.CurveSize1 = 0
	line.Enabled = false
	line.Parent = workspace.Terrain
	fromAttachment, toAttachment, beam = from, to, line

	local arrow = Instance.new("BillboardGui")
	arrow.Name = "TutorialArrow"
	arrow.Adornee = to
	arrow.Size = UDim2.fromOffset(48, 48)
	arrow.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	arrow.AlwaysOnTop = true
	arrow.Enabled = false
	arrow.ResetOnSpawn = false
	arrow.Parent = playerGui
	local glyph = Instance.new("TextLabel")
	glyph.BackgroundTransparency = 1
	glyph.Size = UDim2.fromScale(1, 1)
	glyph.Font = Enum.Font.GothamBold
	glyph.TextScaled = true
	glyph.Text = "⬇️"
	glyph.Parent = arrow
	marker = arrow
end

function TutorialController.init()
	build()
	player:GetAttributeChangedSignal(ATTRIBUTE):Connect(showStep)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(showStep)
	showStep()
	task.spawn(function()
		while true do
			update()
			task.wait(0.5)
		end
	end)
	print("[TutorialController] Initialized.")
end

return TutorialController
