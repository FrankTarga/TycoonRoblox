--!strict
--[[
	TutorialController
	Draws the first-cycle tutorial (TutorialService sets the player attribute
	"TutorialStep"): a banner with what to do, golden arrows flowing along the ground from the
	player to the place to go, and a pulsing ring with a bouncing arrow over it. Presentation only.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local TutorialController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local ATTRIBUTE = "TutorialStep"
local GOLD = Color3.fromRGB(255, 214, 60)
local BRIGHT = Color3.fromRGB(255, 244, 170)

-- the path of arrows
local SPACING = 4 -- studs between arrows
local SPEED = 11 -- studs per second they flow towards the target
local MAX_ARROWS = 28
local START_GAP = 3 -- none under the player's feet
local HIDE_WITHIN = 10 -- hidden when this close to the target

-- {Tap} / {tap} become "Tap" on touch screens and "Click" elsewhere
local TEXTS: { [string]: string } = {
	Dig = "1/6  Dig up a fossil",
	Clean = "2/6  Hold your fossil and clean it",
	Extract = "3/6  Take it to the DNA Extractor",
	Extracting = "3/6  Making your egg...",
	Collect = "3/6  Take your egg",
	Place = "4/6  {Tap} your cage floor to place it",
	Hatching = "5/6  Hatching... keep digging",
	Open = "5/6  Open your egg in Eggs",
	Croc = "6/6  Talk to Prof. Croc",
	-- "Done" has no text: the banner leaves and the mission tracker takes its place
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
type Arrow = { Parts: { Part }, Offsets: { CFrame } }

local arrows: { Arrow } = {}
local pathFolder: Folder? = nil
local ring: Part? = nil
local toAttachment: Attachment? = nil
local marker: BillboardGui? = nil
local goal: Vector3? = nil -- where the current step points to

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
		elseif step == "Croc" then
			local npcs = workspace:FindFirstChild("Npcs")
			target = npcs and npcs:FindFirstChild("PROF_CROC") :: PVInstance?
		elseif TARGET_TAGS[step] then
			target = ownPlotModel(TARGET_TAGS[step])
		end
	end

	goal = if target then target:GetPivot().Position else nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

--- Height of the floor under a point of the path.
local function floorAt(point: Vector3, fallback: number): number
	local hit = workspace:Raycast(point + Vector3.new(0, 6, 0), Vector3.new(0, -40, 0), rayParams)
	return if hit then hit.Position.Y else fallback
end

local function hideArrow(arrow: Arrow)
	for _, part in arrow.Parts do
		part.Transparency = 1
	end
end

--- Every frame: flows the arrows along the floor and animates the marker on the target.
local function animate()
	local folder, disc, to, over = pathFolder, ring, toAttachment, marker
	if not (folder and disc and to and over) then return end
	local root = rootPart()
	local target = goal
	if not target or not root then
		for _, arrow in arrows do
			hideArrow(arrow)
		end
		disc.Transparency = 1
		over.Enabled = false
		return
	end

	local excluded: { Instance } = { folder }
	for _, other in Players:GetPlayers() do
		if other.Character then table.insert(excluded, other.Character) end
	end
	rayParams.FilterDescendantsInstances = excluded

	local now = os.clock()
	local feet = root.Position.Y - 3
	local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
	local length = flat.Magnitude
	local direction = if length > 0.1 then flat.Unit else Vector3.zAxis
	local shown = length > HIDE_WITHIN

	for i, arrow in arrows do
		local d = START_GAP + (now * SPEED) % SPACING + (i - 1) * SPACING
		if not shown or d > length - 3 then
			hideArrow(arrow)
			continue
		end
		local along = Vector3.new(root.Position.X, 0, root.Position.Z) + direction * d
		local guess = feet + (target.Y - feet) * d / length
		local y = floorAt(Vector3.new(along.X, math.max(guess, feet), along.Z), guess)
		local at = Vector3.new(along.X, y + 0.25, along.Z)
		local ahead = at + direction
		-- a bright wave runs through the arrows towards the target
		local wave = math.max(0, math.sin(d * 0.35 - now * 8)) ^ 3
		local base = CFrame.lookAt(at + Vector3.new(0, wave * 0.35, 0), ahead + Vector3.new(0, wave * 0.35, 0))
		-- fades in at the player and out at the target
		local fade = math.clamp(math.min((d - START_GAP) / 4, (length - 3 - d) / 5), 0, 1)
		for n, part in arrow.Parts do
			part.CFrame = base * arrow.Offsets[n]
			part.Color = GOLD:Lerp(BRIGHT, wave)
			part.Transparency = 1 - fade * (0.75 + 0.25 * wave)
		end
	end

	-- ring on the floor and bouncing arrow over the target
	local floorY = floorAt(Vector3.new(target.X, math.max(target.Y, feet), target.Z), feet)
	local pulse = (now * 0.9) % 1
	local size = 4 + pulse * 6
	disc.Size = Vector3.new(0.1, size, size)
	disc.CFrame = CFrame.new(target.X, floorY + 0.15, target.Z) * CFrame.Angles(0, 0, math.pi / 2)
	disc.Transparency = 0.35 + pulse * 0.65
	to.WorldPosition = target + Vector3.new(0, 2, 0)
	over.Enabled = true
	over.StudsOffsetWorldSpace = Vector3.new(0, 5 + math.abs(math.sin(now * 3.5)) * 1.8, 0)
end

local function neon(parent: Instance, size: Vector3): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = GOLD
	part.Size = size
	part.Transparency = 1
	part.Parent = parent
	return part
end

--- The arrows (">" shapes made of two bars, pointing along -Z) and the target ring.
local function buildPath()
	local folder = Instance.new("Folder")
	folder.Name = "TutorialPath"
	folder.Parent = workspace
	local tip = Vector3.new(0, 0, -0.9)
	for i = 1, MAX_ARROWS do
		local arrow: Arrow = { Parts = {}, Offsets = {} }
		for _, side in { -1, 1 } do
			local back = Vector3.new(1.25 * side, 0, 0.45)
			table.insert(arrow.Parts, neon(folder, Vector3.new(0.55, 0.18, (back - tip).Magnitude + 0.3)))
			table.insert(arrow.Offsets, CFrame.lookAt((tip + back) / 2, tip))
		end
		arrows[i] = arrow
	end
	local disc = neon(folder, Vector3.new(0.1, 4, 4))
	disc.Shape = Enum.PartType.Cylinder
	pathFolder, ring = folder, disc
end
--- The banner shares the top bar with the quest tracker: it waits while the banner is up.
local function showBanner(visible: boolean)
	if banner then banner.Visible = visible end
	local tracker = playerGui:FindFirstChild("QuestTrackerGui")
	if tracker and tracker:IsA("ScreenGui") then
		tracker.Enabled = not visible
	end
end

local function showStep()
	local label = banner
	if not label then return end
	local step = player:GetAttribute(ATTRIBUTE)
	local text = if typeof(step) == "string" then TEXTS[step] else nil
	if not text then
		showBanner(false)
		return
	end
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local verb = if touch then "Tap" else "Click"
	label.Text = (string.gsub(string.gsub(text, "{Tap}", verb), "{tap}", string.lower(verb)))
	showBanner(true)
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local label = Instance.new("TextLabel")
	label.Name = "Banner"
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
	-- it lives in the free part of Roblox's top bar, so it never covers the game
	gui.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.new(1, -16, 0, 38)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(360, 38)
	limit.Parent = label
	UIKit.watchCompact(function(compact)
		label.TextSize = if compact then 14 else 17
	end)
	banner = label

	buildPath()
	local to = Instance.new("Attachment")
	to.Name = "TutorialTo"
	to.Parent = workspace.Terrain
	toAttachment = to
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
	RunService.RenderStepped:Connect(animate)
	print("[TutorialController] Initialized.")
end

return TutorialController
