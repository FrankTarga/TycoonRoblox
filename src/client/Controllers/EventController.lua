--!strict
--[[
	EventController
	Timed events on the client (server: EventService, ReplicatedStorage attributes
	"ActiveEvents" (JSON { ID = endsAt }) and "NextMeteorShower"):
	  - a pill at the top-right with each active event and its countdown, or the
	    countdown to the next meteor shower when nothing is running;
	  - during the Meteor Shower, glowing meteors fall around the player (visual only);
	  - day and night (HatchConfig: eggs hatch faster at night): the sky darkens, a toast
	    announces it and the pill shows the time left of the night;
	  - while the Meteor Shower runs, the sky turns a soft orange and violet (day or night).
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local EventConfig = require(ReplicatedStorage.Configurations.EventConfig)
local HatchConfig = require(ReplicatedStorage.Configurations.HatchConfig)

local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local EventController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local HUDController = nil
local pill: TextLabel? = nil
local stroke: UIStroke? = nil

local function getActive(): { [string]: number }
	local raw = ReplicatedStorage:GetAttribute("ActiveEvents")
	if typeof(raw) ~= "string" then return {} end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return if ok and typeof(decoded) == "table" then decoded else {}
end

local function clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h = math.floor(seconds / 3600)
	local m = math.floor(seconds % 3600 / 60)
	local s = seconds % 60
	if h > 0 then return string.format("%dh%02dm", h, m) end
	return string.format("%d:%02d", m, s)
end

local function render()
	local label = pill
	if not label then return end
	local now = Workspace:GetServerTimeNow()
	local lines = {}
	local color: Color3? = nil
	local soon = false -- the shower starts within a minute
	for id, endsAt in getActive() do
		local info = EventConfig.Events[id]
		if info then
			table.insert(lines, string.format("%s <b>%s</b> · %s · %s", info.Icon, info.Name, info.Description, clock(endsAt - now)))
			color = color or info.Color
		end
	end
	if #lines == 0 then
		local nextShower = ReplicatedStorage:GetAttribute("NextMeteorShower")
		if typeof(nextShower) == "number" then
			soon = nextShower - now <= 60
			table.insert(lines, string.format(if soon then "☄️ Meteors in %s" else "☄️ %s", clock(nextShower - now)))
		end
	end
	-- at night: what is left of it, above the other lines
	local night, left = HatchConfig.getPhase(math.floor(now))
	if night then
		table.insert(lines, 1, string.format("🌙 Eggs %dx faster · %s", HatchConfig.NightSpeed, clock(left)))
	end
	label.TextSize = if color then 20 elseif soon then 22 else 16
	label.Text = table.concat(lines, "\n")
	label.Visible = #lines > 0
	-- the countdown alone is a small pill (longer in its last minute); running events
	-- need room for their text
	label.Size = if color then UDim2.fromOffset(540, 44 * math.max(1, #lines))
		else UDim2.fromOffset(if soon then 260 elseif night then 210 else 96,
			(if soon then 40 else 28) + (if night then 20 else 0))
	if stroke then
		stroke.Color = color or Color3.fromRGB(90, 100, 130)
	end
end

-------------------------------------------------------------------------
-- METEORS (visual only)
-------------------------------------------------------------------------

local function meteor()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local target = root.Position + Vector3.new(math.random(-90, 90), 0, math.random(-90, 90))
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local hit = Workspace:Raycast(target + Vector3.new(0, 150, 0), Vector3.new(0, -300, 0), params)
	local ground = if hit then hit.Position else target
	local start = ground + Vector3.new(math.random(-60, 60), 180, math.random(-60, 60))

	local rock = Instance.new("Part")
	rock.Name = "Meteor"
	rock.Shape = Enum.PartType.Ball
	rock.Size = Vector3.new(3, 3, 3)
	rock.Material = Enum.Material.Neon
	rock.Color = Color3.fromRGB(255, 140, 50)
	rock.Anchored = true
	rock.CanCollide = false
	rock.CanQuery = false
	rock.CanTouch = false
	rock.CastShadow = false
	rock.CFrame = CFrame.new(start)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.2, 0)
	a0.Parent = rock
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.2, 0)
	a1.Parent = rock
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.6
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(255, 80, 30))
	trail.Transparency = NumberSequence.new(0, 1)
	trail.LightEmission = 1
	trail.Parent = rock
	local light = Instance.new("PointLight")
	light.Color = rock.Color
	light.Range = 20
	light.Brightness = 2
	light.Parent = rock
	rock.Parent = Workspace

	local fall = TweenService:Create(rock, TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(ground) })
	fall:Play()
	fall.Completed:Once(function()
		-- impact flash
		local flash = Instance.new("Part")
		flash.Shape = Enum.PartType.Ball
		flash.Anchored = true
		flash.CanCollide = false
		flash.CanQuery = false
		flash.CanTouch = false
		flash.Material = Enum.Material.Neon
		flash.Color = Color3.fromRGB(255, 200, 90)
		flash.Size = Vector3.new(2, 2, 2)
		flash.CFrame = CFrame.new(ground)
		flash.Parent = Workspace
		TweenService:Create(flash, TweenInfo.new(0.5), { Size = Vector3.new(14, 14, 14), Transparency = 1 }):Play()
		task.delay(0.55, function() flash:Destroy() end)
		rock:Destroy()
	end)
end

-------------------------------------------------------------------------
-- DAY AND NIGHT (visual only; the hatch speed is HatchConfig's)
-------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")

local NIGHT_LOOK = {
	Lighting = { Brightness = 2, Ambient = Color3.fromRGB(110, 114, 150), OutdoorAmbient = Color3.fromRGB(125, 136, 180) },
	Atmosphere = { Color = Color3.fromRGB(62, 76, 120), Decay = Color3.fromRGB(20, 24, 52), Glare = 0 },
	ColorCorrectionEffect = { Brightness = -0.04, TintColor = Color3.fromRGB(188, 200, 255) },
}
local dayLook: { [string]: { [string]: any } } = {} -- the place's own values, read at start
local dayClock = 14.2

local function lightingTarget(className: string): Instance?
	return if className == "Lighting" then Lighting else Lighting:FindFirstChildOfClass(className)
end

-- Meteor Shower: each colour leans this far towards its meteor tone, so it keeps the
-- brightness of the day or the night underneath
local METEOR_MIX = 0.55
local METEOR_TONES = {
	Lighting = { Ambient = Color3.fromRGB(120, 76, 96), OutdoorAmbient = Color3.fromRGB(176, 112, 116) },
	Atmosphere = { Color = Color3.fromRGB(255, 154, 110), Decay = Color3.fromRGB(122, 58, 120) },
	ColorCorrectionEffect = { TintColor = Color3.fromRGB(255, 214, 196) },
}
local METEOR_NUMBERS = { Atmosphere = { Haze = 1.8, Glare = 0.4 } }
local METEOR_CLOCK = 17.3 -- by day the sun drops to a low, warm evening

local function showSky(night: boolean, meteors: boolean, seconds: number)
	local base = if night then NIGHT_LOOK else dayLook
	for className, dayValues in dayLook do
		local target = lightingTarget(className)
		if not target then continue end
		-- every property the night or the shower may change, back to the day value first
		local goal = table.clone(dayValues)
		for property, value in base[className] or {} do
			goal[property] = value
		end
		if meteors then
			for property, tone in METEOR_TONES[className] or {} do
				goal[property] = goal[property]:Lerp(tone, METEOR_MIX)
			end
			for property, value in METEOR_NUMBERS[className] or {} do
				goal[property] = value
			end
		end
		TweenService:Create(target, TweenInfo.new(seconds), goal):Play()
	end
	local clockTime = if night then 23.9 elseif meteors then METEOR_CLOCK else dayClock
	-- out of the night through the dawn, not backwards through the whole evening
	if not night and seconds > 0 and Lighting.ClockTime > 20 then Lighting.ClockTime = 4 end
	TweenService:Create(Lighting, TweenInfo.new(seconds), { ClockTime = clockTime }):Play()
end
local function startDayNight()
	dayClock = Lighting.ClockTime
	for _, look in { NIGHT_LOOK, METEOR_TONES, METEOR_NUMBERS } :: { any } do
		for className, values in look do
			local target = lightingTarget(className)
			if target then
				local current = dayLook[className] or {}
				for property in values do
					current[property] = (target :: any)[property]
				end
				dayLook[className] = current
			end
		end
	end
	local shownNight, shownMeteors = false, false -- the place opens in a plain day
	local first = true
	while true do
		local night = HatchConfig.getPhase(math.floor(Workspace:GetServerTimeNow()))
		local meteors = getActive().METEOR_SHOWER ~= nil
		if night ~= shownNight or meteors ~= shownMeteors then
			local nightfall = night and not shownNight
			shownNight, shownMeteors = night, meteors
			showSky(night, meteors, if first then 0 else 4) -- short: a night is only 30 s
			if nightfall and HUDController then
				HUDController.notify(string.format("🌙 Night falls! Eggs hatch %dx faster", HatchConfig.NightSpeed), Color3.fromRGB(150, 180, 255))
			end
		end
		first = false
		task.wait(1)
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function EventController.init()
	HUDController = require(script.Parent:WaitForChild("HUDController"))
	task.spawn(startDayNight)
	local gui = Instance.new("ScreenGui")
	gui.Name = "EventGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = playerGui

	-- bottom-right: dark translucent pill with chunky outlined text
	local label = Instance.new("TextLabel")
	label.Name = "EventPill"
	label.AnchorPoint = Vector2.new(1, 1)
	label.Position = UDim2.new(1, -16, 1, -16)
	label.Size = UDim2.fromOffset(360, 44)
	label.BackgroundColor3 = Color3.fromRGB(14, 16, 26)
	label.BackgroundTransparency = 0.35
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 24
	label.RichText = true
	label.TextWrapped = true
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = label
	local s = Instance.new("UIStroke")
	s.Thickness = 2.5
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Transparency = 0.2
	s.Parent = label
	pill = label
	-- phones: the jump button is bottom-right, so the pill goes under the right buttons
	local pillScale = Instance.new("UIScale")
	pillScale.Parent = label
	UIKit.watchCompact(function(compact)
		label.AnchorPoint = Vector2.new(1, if compact then 0 else 1)
		label.Position = if compact then UDim2.new(1, -12, 0, 108) else UDim2.new(1, -16, 1, -16)
		pillScale.Scale = if compact then 0.8 else 1
	end)
	stroke = s
	-- text outline (Contextual strokes the text, the Border one above the pill)
	local textOutline = Instance.new("UIStroke")
	textOutline.Thickness = 2
	textOutline.Color = Color3.fromRGB(10, 10, 16)
	textOutline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	textOutline.Parent = label

	task.spawn(function()
		while true do
			render()
			task.wait(1)
		end
	end)
	task.spawn(function()
		while true do
			if getActive().METEOR_SHOWER then
				meteor()
				task.wait(math.random(4, 12) / 10)
			else
				task.wait(2)
			end
		end
	end)
	print("[EventController] Initialized.")
end

return EventController
