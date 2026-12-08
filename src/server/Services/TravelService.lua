--!strict
--[[
	TravelService
	Teleport pads that cut the walk between the plots and the excavation area.

	  - "To Dig Site" pad (DigPortal) in the front corner of every plot: step on it to
	    arrive in front of the Beginner Excavation Site.
	  - "To My Plot" pad (PlotPortal) next to the Beginner Excavation Site: step on it to
	    arrive on the green collect pad of your own plot (which also collects cage income).

	Pads are built at runtime (like the default Tool Shop). Each player has a short
	cooldown so arriving never bounces them straight back.
]]

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local TravelService = {}

local PlotService = nil

local DIG_PORTAL_NAME = "DigPortal"
local PLOT_PORTAL_NAME = "PlotPortal"
local PAD_DIAMETER = 6
local PAD_COLOR = Color3.fromRGB(150, 95, 255)
local COOLDOWN = 2

-- DigPortal position on a plot, relative to the PlotFloor (local X sideways, local -Z = front).
local DIG_PORTAL_OFFSET = Vector3.new(17, 0, -19)
-- PlotPortal position relative to the Beginner Excavation Site.
local PLOT_PORTAL_OFFSET = Vector3.new(-14, 0, 0)
-- Where players arrive at the dig site, relative to the Beginner Excavation Site.
local DIG_ARRIVAL_OFFSET = Vector3.new(0, 0, -7)

local lastTravel: { [number]: number } = {}

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function getBeginnerSpot(): PVInstance?
	local zones = workspace:FindFirstChild("DigZones")
	local spot = if zones then zones:FindFirstChild("BeginnerExcavationSpot") else nil
	if spot and spot:IsA("PVInstance") then
		return spot
	end
	return nil
end

local function getPlayerFromHit(hit: BasePart): Player?
	local character = hit:FindFirstAncestorOfClass("Model")
	if not character then return nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then return nil end
	return Players:GetPlayerFromCharacter(character)
end

--- True (and starts the cooldown) if the player may travel now.
local function claimTravel(player: Player): boolean
	local now = os.clock()
	local last = lastTravel[player.UserId]
	if last and now - last < COOLDOWN then
		return false
	end
	lastTravel[player.UserId] = now
	return true
end

local function buildPad(name: string, position: Vector3, title: string, subtitle: string): BasePart
	local pad = Instance.new("Part")
	pad.Name = name
	pad.Shape = Enum.PartType.Cylinder
	pad.Size = Vector3.new(0.4, PAD_DIAMETER, PAD_DIAMETER)
	-- Cylinder axis is X: turn it so the flat side faces up.
	pad.CFrame = CFrame.new(position + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	pad.Anchored = true
	pad.CanCollide = false
	pad.CanTouch = true
	pad.CastShadow = false
	pad.Material = Enum.Material.Neon
	pad.Color = PAD_COLOR
	pad.Transparency = 0.2

	local board = Instance.new("BillboardGui")
	board.Name = "PortalLabel"
	board.Size = UDim2.fromScale(6, 1.8)
	-- StudsOffsetWorldSpace is applied in the pad's own orientation (the cylinder is
	-- turned on its side), so convert "2.6 studs up" into the pad's space.
	board.StudsOffsetWorldSpace = pad.CFrame:VectorToObjectSpace(Vector3.new(0, 2.6, 0))
	board.LightInfluence = 0
	board.MaxDistance = 120
	board.Parent = pad

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Size = UDim2.fromScale(1, 0.62)
	titleLabel.Font = Enum.Font.FredokaOne
	titleLabel.TextScaled = true
	titleLabel.TextColor3 = Color3.fromRGB(225, 205, 255)
	titleLabel.TextStrokeTransparency = 0.2
	titleLabel.Text = title
	titleLabel.Parent = board

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.Name = "Subtitle"
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Position = UDim2.fromScale(0, 0.62)
	subtitleLabel.Size = UDim2.fromScale(1, 0.38)
	subtitleLabel.Font = Enum.Font.GothamBold
	subtitleLabel.TextScaled = true
	subtitleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	subtitleLabel.TextStrokeTransparency = 0.3
	subtitleLabel.Text = subtitle
	subtitleLabel.Parent = board

	return pad
end

-------------------------------------------------------------------------
-- PUBLIC API
-------------------------------------------------------------------------

--- Where players arrive at the dig site: in front of the Beginner Excavation Site, facing it.
function TravelService.getDigArrival(): CFrame?
	local spot = getBeginnerSpot()
	if not spot then return nil end
	local spotPos = spot:GetPivot().Position
	local arrival = Vector3.new(spotPos.X, 0, spotPos.Z) + DIG_ARRIVAL_OFFSET
	return CFrame.lookAt(arrival + Vector3.new(0, 4, 0), Vector3.new(spotPos.X, 4, spotPos.Z))
end

function TravelService.sendToDigSite(player: Player): boolean
	local character = player.Character
	local arrival = TravelService.getDigArrival()
	if not character or not arrival then return false end
	character:PivotTo(arrival)
	return true
end

function TravelService.sendToPlot(player: Player): boolean
	return PlotService.teleportToOwnPlot(player)
end

--- Builds the DigPortal of one plot (once).
local function setupPlotPortal(plot: Instance)
	if plot:FindFirstChild(DIG_PORTAL_NAME) then return end
	local floor = plot:FindFirstChild("PlotFloor")
	if not floor or not floor:IsA("BasePart") then return end

	local top = floor.Position.Y + floor.Size.Y / 2
	local spot = (floor.CFrame * CFrame.new(DIG_PORTAL_OFFSET)).Position
	local pad = buildPad(DIG_PORTAL_NAME, Vector3.new(spot.X, top, spot.Z), "Dig Site", "Step here to travel")
	pad.Parent = plot

	pad.Touched:Connect(function(hit: BasePart)
		local player = getPlayerFromHit(hit)
		if player and claimTravel(player) then
			TravelService.sendToDigSite(player)
		end
	end)
end

--- Builds the PlotPortal at the dig site (once).
local function setupDigSitePortal()
	-- Own folder: DiggingService treats every child of DigZones as a dig spot.
	local folder = workspace:FindFirstChild("TravelPads")
	local spot = getBeginnerSpot()
	if not spot or (folder and folder:FindFirstChild(PLOT_PORTAL_NAME)) then return end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "TravelPads"
		folder.Parent = workspace
	end

	local spotPos = spot:GetPivot().Position
	local pad = buildPad(PLOT_PORTAL_NAME, Vector3.new(spotPos.X, 0, spotPos.Z) + PLOT_PORTAL_OFFSET,
		"My Plot", "Step here to go home")
	pad.Parent = folder

	pad.Touched:Connect(function(hit: BasePart)
		local player = getPlayerFromHit(hit)
		if player and claimTravel(player) then
			TravelService.sendToPlot(player)
		end
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function TravelService.init()
	PlotService = require(ServerScriptService.Services.PlotService)

	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in plots:GetChildren() do
			setupPlotPortal(plot)
		end
	end
	setupDigSitePortal()

	Players.PlayerRemoving:Connect(function(player)
		lastTravel[player.UserId] = nil
	end)

	print("[TravelService] Initialized.")
end

return TravelService
