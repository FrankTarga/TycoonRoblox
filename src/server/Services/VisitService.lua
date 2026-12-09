--!strict
--[[
	VisitService
	Visiting other players' parks:
	  - RemoteFunction VisitPlot(targetUserId) teleports the caller to that player's plot
	    (SpawnPad); targetUserId = own id / nil goes home. 3 s cooldown.
	  - Every plot's sign shows its income: "@name's PARK · $x/s" (refreshed every 5 s),
	    and the plot Model carries the attribute "IncomePerSecond" for the client list.
	  - The owner is told when someone visits ("Fulano está visitando seu parque!").
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local VisitService = {}

local COOLDOWN = 3

local DataService = nil
local PlotService = nil
local LeaderboardService = nil

local lastVisit: { [number]: number } = {}

--- Teleports `player` to the plot of `targetUserId` (or home). Returns ok, message.
function VisitService.visit(player: Player, targetUserId: any): (boolean, string)
	local now = os.clock()
	if now - (lastVisit[player.UserId] or 0) < COOLDOWN then
		return false, "Aguarde um instante"
	end
	local character = player.Character
	if not character then return false, "Sem personagem" end

	local targetId = if typeof(targetUserId) == "number" then targetUserId else player.UserId
	local plot = PlotService.getPlot(targetId)
	if not plot then
		return false, "Esse jogador não tem um parque"
	end
	lastVisit[player.UserId] = now
	local pad = plot:FindFirstChild("SpawnPad") :: BasePart?
	local target = if pad then pad.Position else plot:GetPivot().Position
	character:PivotTo(CFrame.new(target + Vector3.new(math.random(-3, 3), 4, math.random(-3, 3))))

	if targetId ~= player.UserId then
		local owner = Players:GetPlayerByUserId(targetId)
		local events = ReplicatedStorage:FindFirstChild("RemoteEvents")
		local notice = events and events:FindFirstChild("ProgressNotice") :: RemoteEvent?
		if owner and notice then
			notice:FireClient(owner, { Kind = "Visit", Title = "Visita!", Text = player.DisplayName .. " está visitando seu parque! 👀" })
		end
		return true, "Visitando o parque de " .. (if owner then owner.DisplayName else "um jogador")
	end
	return true, "De volta ao seu parque"
end

local function refreshSigns()
	for _, player in Players:GetPlayers() do
		local plot = PlotService.getPlot(player.UserId)
		local data = DataService.getPlayerData(player.UserId)
		if plot and data then
			local income = LeaderboardService.getIncomeScore(data)
			plot:SetAttribute("IncomePerSecond", income)
			local sign = plot:FindFirstChild("OwnerSign", true)
			local status = sign and sign:FindFirstChild("StatusLabel", true) :: TextLabel?
			if status then
				status.Text = string.format("@%s's PARK · %s/s", player.Name, ItemUtils.formatMoney(income))
			end
		end
	end
end

function VisitService.init()
	DataService = require(ServerScriptService.Services.DataService)
	PlotService = require(ServerScriptService.Services.PlotService)
	LeaderboardService = require(ServerScriptService.Services.LeaderboardService)

	local functions = ReplicatedStorage:WaitForChild("RemoteFunctions", 10)
	local remote = functions and functions:WaitForChild("VisitPlot", 5) :: RemoteFunction?
	if remote then
		remote.OnServerInvoke = function(player: Player, targetUserId: any)
			local ok, message = VisitService.visit(player, targetUserId)
			return { Success = ok, Message = message }
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		lastVisit[player.UserId] = nil
	end)
	task.spawn(function()
		while true do
			pcall(refreshSigns)
			task.wait(5)
		end
	end)
	print("[VisitService] Initialized.")
end

return VisitService
