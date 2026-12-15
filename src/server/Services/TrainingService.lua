--!strict
--[[
	TrainingService
	The AFK dig spot on every plot (where the Cleaning Station used to be). Standing still
	on your own spot digs on its own (the DigShovel, posed by DigAnimator) and adds Dig
	Power every second, faster with a better shovel (BossConfig.PowerPerSecond). Only while
	in the game. Dig Power is saved in PlayerData.DigPower and only boss fights use it.

	Player attributes for the client: DigPower (total) and DigRate (per second, 0 when not
	digging).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BossConfig = require(ReplicatedStorage.Configurations.BossConfig)

local TrainingService = {}

local DataService = nil
local DiggingService = nil
local PlotService = nil

local SPOT_NAME = "TrainingSpot"
-- on the PlotFloor (local X sideways, local −Z = front)
local SPOT_OFFSET = Vector3.new(-14, 0, -9)
local HALF_SIZE = 4
local TICK = 0.5

local digging: { [Player]: boolean } = {}

local DIRT = Color3.fromRGB(128, 90, 56)
local DARK_DIRT = Color3.fromRGB(100, 68, 42)
local WOOD = Color3.fromRGB(150, 104, 60)

local function newPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--- Builds the dig spot on one plot (once): a square of loose dirt, clumps and a sign.
local function buildSpot(plot: Instance)
	if plot:FindFirstChild(SPOT_NAME) then return end
	local floor = plot:FindFirstChild("PlotFloor")
	if not floor or not floor:IsA("BasePart") then return end
	local base = floor.CFrame * CFrame.new(SPOT_OFFSET.X, floor.Size.Y / 2, SPOT_OFFSET.Z)

	local model = Instance.new("Model")
	model.Name = SPOT_NAME
	local pad = newPart(model, "Pad", Vector3.new(HALF_SIZE * 2, 0.3, HALF_SIZE * 2), base * CFrame.new(0, 0.15, 0), DIRT)
	pad.CanCollide = false
	model.PrimaryPart = pad

	local random = Random.new(11)
	for i = 1, 14 do
		local angle = i / 14 * math.pi * 2
		local size = random:NextNumber(0.8, 1.6)
		local clump = newPart(model, "Clump", Vector3.new(size, size * 0.7, size),
			base * CFrame.new(math.cos(angle) * (HALF_SIZE - 0.3), size * 0.35, math.sin(angle) * (HALF_SIZE - 0.3))
				* CFrame.Angles(0, random:NextNumber(0, math.pi), 0), if i % 2 == 0 then DARK_DIRT else DIRT)
		clump.CanCollide = false
	end

	for _, x in { -2.4, 2.4 } do
		newPart(model, "SignPost", Vector3.new(0.4, 5, 0.4), base * CFrame.new(x, 2.5, HALF_SIZE + 0.6), WOOD)
	end
	local board = newPart(model, "SignBoard", Vector3.new(6.4, 2.2, 0.3), base * CFrame.new(0, 5.2, HALF_SIZE + 0.6), WOOD)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0.2
	gui.Parent = board
	local function label(text: string, y: number, h: number, color: Color3, font: Enum.Font)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromScale(0.04, y)
		l.Size = UDim2.fromScale(0.92, h)
		l.Font = font
		l.TextScaled = true
		l.TextColor3 = color
		l.Text = text
		l.Parent = gui
	end
	label("⛏️ AFK DIG", 0.06, 0.52, Color3.fromRGB(255, 214, 80), Enum.Font.FredokaOne)
	label("Stand here to get stronger for bosses", 0.62, 0.3, Color3.new(1, 1, 1), Enum.Font.GothamBold)

	model.Parent = plot
end

--- Standing (not walking through) on the player's own spot.
local function isOnSpot(player: Player): boolean
	local plot = PlotService.getPlot(player.UserId)
	local spot = plot and plot:FindFirstChild(SPOT_NAME)
	local pad = spot and spot:FindFirstChild("Pad") :: BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not pad or not humanoid or humanoid.Health <= 0 or not root then return false end
	local offset = pad.CFrame:PointToObjectSpace(root.Position)
	local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
	return math.abs(offset.X) <= HALF_SIZE and math.abs(offset.Z) <= HALF_SIZE
		and math.abs(offset.Y) < 8 and speed < 2
end

local function tick_(player: Player)
	local data = DataService.getPlayerData(player.UserId) :: any
	if not data then return end
	local rate = 0
	if isOnSpot(player) then
		rate = BossConfig.getPowerPerSecond(data.Equipment.ActiveShovel)
		data.DigPower = math.min(BossConfig.MaxDigPower, (data.DigPower or 0) + rate * TICK)
		DiggingService.giveShovel(player) -- does nothing while it is already in hand
		digging[player] = true
	elseif digging[player] then
		digging[player] = nil
		DiggingService.removeShovel(player)
	end
	player:SetAttribute("DigPower", BossConfig.getDigPower(data))
	player:SetAttribute("DigRate", rate)
end

function TrainingService.init()
	DataService = require(ServerScriptService.Services.DataService)
	DiggingService = require(ServerScriptService.Services.DiggingService)
	PlotService = require(ServerScriptService.Services.PlotService)

	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in plots:GetChildren() do
			buildSpot(plot)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		digging[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(tick_, player)
				if not ok then warn("[TrainingService]", err) end
			end
		end
	end)

	print("[TrainingService] Initialized.")
end

return TrainingService
