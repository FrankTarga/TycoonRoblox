--!strict
--[[
	ParkUpgradeService
	Park Upgrades (UpgradeConfig): permanent upgrades bought with money.

	  - A "Park Upgrades" console stands in the front-left corner of every plot (mirror of
	    the Dig Site pad), facing the spawn pad. Its ProximityPrompt "ParkUpgradePrompt"
	    opens the window on the client (ParkUpgradeController).
	  - RemoteFunction GetParkUpgrades() → { Success, Money, Levels }
	  - RemoteFunction BuyParkUpgrade(id) → { Success, Message, Money, Levels }
	    Checks the id, the max level and the money on the server; levels are saved in
	    PlayerData.ParkUpgrades.
	The effects are read by the services through UpgradeConfig (DiggingService, CageService,
	RewardService and every service that awards XP).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local UpgradeConfig = require(ReplicatedStorage.Configurations.UpgradeConfig)

local ParkUpgradeService = {}

local DataService = nil

local CONSOLE_NAME = "ParkUpgradesConsole"
local PROMPT_NAME = "ParkUpgradePrompt"
-- Position on the PlotFloor (local X sideways, local −Z = front): mirror of the Dig Site pad.
local CONSOLE_OFFSET = Vector3.new(-17, 0, -19)

local BODY = Color3.fromRGB(46, 54, 64)
local GOLD = Color3.fromRGB(255, 196, 60)
local GREEN = Color3.fromRGB(110, 235, 80)

local function levelsOf(data: any): { [string]: number }
	local levels = {}
	for id in UpgradeConfig.Upgrades do
		levels[id] = UpgradeConfig.getLevel(data, id)
	end
	return levels
end

--- Buys the next level of `id`. Returns ok, message.
function ParkUpgradeService.buy(userId: number, id: any): (boolean, string)
	local data = DataService.getPlayerData(userId) :: any
	if not data then return false, "Player data not found" end
	local info = if typeof(id) == "string" then UpgradeConfig.Upgrades[id] else nil
	if not info then return false, "Unknown upgrade" end
	data.ParkUpgrades = data.ParkUpgrades or {}
	local level = UpgradeConfig.getLevel(data, info.ID)
	local cost = UpgradeConfig.getCost(info.ID, level)
	if not cost then return false, info.Name .. " is at max level" end
	if data.Money < cost then return false, "Not enough money" end

	data.Money -= cost
	data.ParkUpgrades[info.ID] = level + 1

	local player = Players:GetPlayerByUserId(userId)
	local events = ReplicatedStorage:FindFirstChild("RemoteEvents")
	local moneyRemote = events and events:FindFirstChild("MoneyUpdated") :: RemoteEvent?
	if player and moneyRemote then
		moneyRemote:FireClient(player, data.Money)
	end
	print(string.format("[ParkUpgradeService] Player %d bought %s level %d for $%d", userId, info.ID, level + 1, cost))
	return true, string.format("%s → Level %d", info.Name, level + 1)
end

-------------------------------------------------------------------------
-- CONSOLE
-------------------------------------------------------------------------

local function newPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function label(gui: SurfaceGui, text: string, y: number, h: number, color: Color3, font: Enum.Font)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromScale(0.06, y)
	l.Size = UDim2.fromScale(0.88, h)
	l.Font = font
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = text
	l.Parent = gui
end

--- Builds the console on one plot (once).
local function buildConsole(plot: Instance)
	if plot:FindFirstChild(CONSOLE_NAME) then return end
	local floor = plot:FindFirstChild("PlotFloor")
	if not floor or not floor:IsA("BasePart") then return end
	local top = floor.Position.Y + floor.Size.Y / 2
	local spot = (floor.CFrame * CFrame.new(CONSOLE_OFFSET)).Position
	local centre = floor.CFrame * CFrame.new(0, 0, CONSOLE_OFFSET.Z)
	-- front (−Z) faces the plot's centre line, where the spawn pad is
	local base = CFrame.lookAt(Vector3.new(spot.X, top, spot.Z), Vector3.new(centre.X, top, centre.Z))

	local model = Instance.new("Model")
	model.Name = CONSOLE_NAME
	local H = 3.6
	newPart(model, "Foot", Vector3.new(4.4, 0.3, 2.4), base * CFrame.new(0, 0.15, 0), BODY, Enum.Material.Metal)
	local body = newPart(model, "Console", Vector3.new(4, H, 2), base * CFrame.new(0, H / 2, 0), BODY, Enum.Material.Metal)
	newPart(model, "Trim", Vector3.new(4.2, 0.25, 2.2), base * CFrame.new(0, H + 0.12, 0), GOLD, Enum.Material.Metal)
	-- slanted screen on top
	local screen = newPart(model, "Screen", Vector3.new(3.4, 1.8, 0.2),
		base * CFrame.new(0, H + 1.1, 0.2) * CFrame.Angles(math.rad(-20), 0, 0), Color3.fromRGB(20, 40, 30), Enum.Material.SmoothPlastic)
	local glow = newPart(model, "ScreenGlow", Vector3.new(3.1, 1.5, 0.05),
		base * CFrame.new(0, H + 1.1, 0.2) * CFrame.Angles(math.rad(-20), 0, 0) * CFrame.new(0, 0, -0.12), GREEN, Enum.Material.Neon)
	glow.Transparency = 0.6
	glow.CanCollide = false
	screen.CanCollide = false

	local face = Instance.new("SurfaceGui")
	face.Name = "Label"
	face.Face = Enum.NormalId.Front
	face.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	face.PixelsPerStud = 50
	face.LightInfluence = 0.2
	face.Parent = body
	label(face, "PARK", 0.1, 0.28, GOLD, Enum.Font.FredokaOne)
	label(face, "UPGRADES", 0.38, 0.28, GOLD, Enum.Font.FredokaOne)
	label(face, "⛏️ 📡 🎟️ 🏦 🎓", 0.72, 0.18, Color3.fromRGB(235, 240, 245), Enum.Font.GothamBold)

	local screenGui = Instance.new("SurfaceGui")
	screenGui.Face = Enum.NormalId.Front
	screenGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	screenGui.PixelsPerStud = 50
	screenGui.LightInfluence = 0
	screenGui.Parent = screen
	label(screenGui, "$ → ⬆️", 0.15, 0.7, GREEN, Enum.Font.FredokaOne)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Upgrades"
	prompt.ObjectText = "Park Upgrades"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = body

	model.PrimaryPart = body
	model.Parent = plot
end

-------------------------------------------------------------------------
-- INIT
-------------------------------------------------------------------------

function ParkUpgradeService.init()
	DataService = require(ServerScriptService.Services.DataService)

	local plots = workspace:FindFirstChild("Plots")
	if plots then
		for _, plot in plots:GetChildren() do
			buildConsole(plot)
		end
	end

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	if functions then
		local get = functions:WaitForChild("GetParkUpgrades", 5) :: RemoteFunction?
		if get then
			get.OnServerInvoke = function(player: Player)
				local data = DataService.getPlayerData(player.UserId)
				if not data then return { Success = false } end
				return { Success = true, Money = data.Money, Levels = levelsOf(data) }
			end
		end
		local buy = functions:WaitForChild("BuyParkUpgrade", 5) :: RemoteFunction?
		if buy then
			buy.OnServerInvoke = function(player: Player, id: any)
				local ok, message = ParkUpgradeService.buy(player.UserId, id)
				local data = DataService.getPlayerData(player.UserId)
				return {
					Success = ok,
					Message = message,
					Money = if data then data.Money else nil,
					Levels = if data then levelsOf(data) else nil,
				}
			end
		end
	end
	print("[ParkUpgradeService] Initialized.")
end

return ParkUpgradeService
