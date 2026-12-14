--!strict
--[[
	EventController
	Timed events on the client (server: EventService, ReplicatedStorage attributes
	"ActiveEvents" (JSON { ID = endsAt }) and "NextMeteorShower"):
	  - a pill at the top-right with each active event and its countdown, or the
	    countdown to the next meteor shower when nothing is running;
	  - during the Meteor Shower, glowing meteors fall around the player (visual only).
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local EventConfig = require(ReplicatedStorage.Configurations.EventConfig)

local EventController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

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
	label.TextSize = if color then 20 elseif soon then 22 else 16
	label.Text = table.concat(lines, "\n")
	label.Visible = #lines > 0
	-- the countdown alone is a small pill (longer in its last minute); running events
	-- need room for their text
	label.Size = if color then UDim2.fromOffset(540, 44 * math.max(1, #lines))
		else UDim2.fromOffset(if soon then 260 else 96, if soon then 40 else 28)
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
-- INITIALIZATION
-------------------------------------------------------------------------

function EventController.init()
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
