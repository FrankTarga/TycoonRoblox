--!strict
--[[
	LeaderboardService
	Rankings that give players something to chase and show off:

	  - leaderstats (Roblox player list, "this server"): Income/s and Index.
	  - Global boards in OrderedDataStores (one integer score per player, keyed by UserId):
	      Income   — cage income per second (no friend bonus)
	      Colossal — Colossal-size items owned (inventory + cages)
	      Index    — species discovered in the Dinosaur Index
	    Written every WRITE_INTERVAL and when the player leaves.
	  - A board in the hub (opposite the Merge Station, facing the plaza) with four panels:
	    the server's top income now, and the global top 10 of each board (refreshed every
	    READ_INTERVAL). Text is built on the server and replicates.

	The Income store can also be registered in Creator Hub as the experience's Active
	leaderboard (Friends / Global tabs in the player list): "Leaderboard_Income_v2".
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)

local LeaderboardService = {}

local WRITE_INTERVAL = 120
local READ_INTERVAL = 120
local STATS_INTERVAL = 5
local TOP = 10

local BOARD_POSITION = Vector3.new(44, 0, 38) -- hub, mirrors the Merge Station (−44, 0, 38)
local BOARD_CFRAME = CFrame.lookAt(BOARD_POSITION, Vector3.new(0, 0, 10))

local BOARDS = {
	{ Key = "Income", Store = "Leaderboard_Income_v2", Title = "💰 GLOBAL INCOME", Format = function(v: number) return ItemUtils.formatMoney(v) .. "/s" end },
	{ Key = "Colossal", Store = "Leaderboard_Colossal_v2", Title = "🔴 COLOSSALS", Format = function(v: number) return tostring(v) end },
	{ Key = "Index", Store = "Leaderboard_Index_v2", Title = "📖 INDEX", Format = function(v: number) return tostring(v) .. " species" end },
}

local DataService = nil
local stores: { [string]: any } = {}
local names: { [number]: string } = {}
local panels: { [string]: TextLabel } = {}

-------------------------------------------------------------------------
-- SCORES
-------------------------------------------------------------------------

--- Cage income per second (whole dollars, no friend bonus).
function LeaderboardService.getIncomeScore(data: Types.PlayerData): number
	local total = 0
	for _, cage in data.CageAssignments do
		local item = (cage :: any).DinosaurItem
		if typeof(item) == "table" then
			total += ItemUtils.getDinosaurIncomePerSecond(item)
		end
	end
	-- × Park Upgrade "Park Hype" × finished NPC chains (what the cages really pay)
	local UpgradeConfig = require(game:GetService("ReplicatedStorage").Configurations.UpgradeConfig)
	local QuestConfig = require(game:GetService("ReplicatedStorage").Configurations.QuestConfig)
	return math.floor(total * UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(data, "INCOME"))
		* QuestConfig.chainMultiplier(data))
end

--- Colossal-size items owned (inventory and cages).
function LeaderboardService.getColossalScore(data: Types.PlayerData): number
	local n = 0
	for _, item in data.Inventory do
		if ItemUtils.getSizeTier(item) == "Colossal" then n += 1 end
	end
	for _, cage in data.CageAssignments do
		local item = (cage :: any).DinosaurItem
		if typeof(item) == "table" and ItemUtils.getSizeTier(item) == "Colossal" then n += 1 end
	end
	return n
end

function LeaderboardService.getIndexScore(data: Types.PlayerData): number
	local n = 0
	for _ in data.DiscoveredDinosaurs do n += 1 end
	return n
end

local function scores(data: Types.PlayerData): { [string]: number }
	return {
		Income = LeaderboardService.getIncomeScore(data),
		Colossal = LeaderboardService.getColossalScore(data),
		Index = LeaderboardService.getIndexScore(data),
	}
end

-------------------------------------------------------------------------
-- DATASTORE
-------------------------------------------------------------------------

local function getStore(name: string): any
	if stores[name] == nil then
		local ok, store = pcall(function()
			return DataStoreService:GetOrderedDataStore(name)
		end)
		stores[name] = if ok then store else false
	end
	return stores[name] or nil
end

local function writeScores(userId: number)
	if not DataService.isPersistent(userId) then return end
	local data = DataService.getPlayerData(userId)
	if not data then return end
	local s = scores(data)
	for _, board in BOARDS do
		local store = getStore(board.Store)
		if store then
			local value = math.max(0, math.floor(s[board.Key] or 0))
			pcall(function()
				store:UpdateAsync(tostring(userId), function(old)
					return if old == value then nil else value
				end)
			end)
		end
	end
end

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then return cached end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
		return player.DisplayName
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local result = if ok and typeof(name) == "string" then name else "???"
	names[userId] = result
	return result
end

-------------------------------------------------------------------------
-- BOARD (hub)
-------------------------------------------------------------------------

local MEDALS = { "🥇", "🥈", "🥉" }

local function renderLines(title: string, rows: { { Name: string, Value: string } }): string
	local lines = { string.format('<font size="30"><b>%s</b></font>', title), "" }
	if #rows == 0 then
		table.insert(lines, '<font color="#9AA5B8">No data yet</font>')
	end
	for i, row in rows do
		local rank = MEDALS[i] or (tostring(i) .. ".")
		table.insert(lines, string.format('%s <b>%s</b>  <font color="#FFD25A">%s</font>', rank, row.Name, row.Value))
	end
	return table.concat(lines, "\n")
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = BOARD_CFRAME * cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--- The board's label for a panel key, made if the panel has none.
local function panelLabel(screen: BasePart): TextLabel
	local gui = screen:FindFirstChildOfClass("SurfaceGui")
	if not gui then
		gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Parent = screen
	end
	local label = gui:FindFirstChildOfClass("TextLabel")
	if not label then
		label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, -40, 1, -40)
		label.Position = UDim2.fromOffset(20, 20)
		label.Font = Enum.Font.FredokaOne
		label.TextSize = 24
		label.TextColor3 = Color3.new(1, 1, 1)
		label.RichText = true
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.Parent = gui
	end
	return label :: TextLabel
end

local PANEL_KEYS = { "Server", "Income", "Colossal", "Index" }
local function panelTitles(): { string }
	return { "⭐ SERVER TOP", BOARDS[1].Title, BOARDS[2].Title, BOARDS[3].Title }
end

--- Builds the hub board, or uses the one placed in the map (Workspace.Leaderboards with
--- Panel_Server / Panel_Income / Panel_Colossal / Panel_Index), so it can be moved and
--- restyled in Studio.
local function buildBoard()
	local existing = workspace:FindFirstChild("Leaderboards")
	if existing then
		local titles = panelTitles()
		for i, key in PANEL_KEYS do
			local screen = existing:FindFirstChild("Panel_" .. key, true)
			if screen and screen:IsA("BasePart") then
				local label = panelLabel(screen)
				label.Text = renderLines(titles[i], {})
				panels[key] = label
			end
		end
		return
	end
	local model = Instance.new("Model")
	model.Name = "Leaderboards"

	local titles = { "⭐ SERVER TOP", BOARDS[1].Title, BOARDS[2].Title, BOARDS[3].Title }
	local keys = { "Server", "Income", "Colossal", "Index" }
	local width = 11
	for i = 1, 4 do
		local x = (i - 2.5) * (width + 1)
		local screen = part(model, "Panel_" .. keys[i], Vector3.new(width, 14, 0.6), CFrame.new(x, 10, 0), Color3.fromRGB(22, 26, 36), Enum.Material.SmoothPlastic)
		part(model, "Frame_" .. keys[i], Vector3.new(width + 0.8, 14.8, 0.4), CFrame.new(x, 10, 0.3), Color3.fromRGB(255, 190, 60), Enum.Material.Neon)
		part(model, "Post_" .. keys[i], Vector3.new(1, 3, 1), CFrame.new(x, 1.5, 0.3), Color3.fromRGB(90, 70, 50), Enum.Material.Wood)
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Parent = screen
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, -40, 1, -40)
		label.Position = UDim2.fromOffset(20, 20)
		label.Font = Enum.Font.FredokaOne
		label.TextSize = 24
		label.TextColor3 = Color3.new(1, 1, 1)
		label.RichText = true
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.Text = renderLines(titles[i], {})
		label.Parent = gui
		panels[keys[i]] = label
	end
	-- the panels face local −Z (toward the plaza); the SurfaceGui Front face is −Z too
	model.Parent = workspace
end

local function refreshServerPanel()
	local label = panels.Server
	if not label then return end
	local rows = {}
	for _, player in Players:GetPlayers() do
		local data = DataService.getPlayerData(player.UserId)
		if data then
			table.insert(rows, { Score = LeaderboardService.getIncomeScore(data), Name = player.DisplayName })
		end
	end
	table.sort(rows, function(a, b) return a.Score > b.Score end)
	local lines = {}
	for i = 1, math.min(#rows, TOP) do
		lines[i] = { Name = rows[i].Name, Value = ItemUtils.formatMoney(rows[i].Score) .. "/s" }
	end
	label.Text = renderLines("⭐ SERVER TOP", lines)
end

local function refreshGlobal()
	for _, board in BOARDS do
		local store = getStore(board.Store)
		local label = panels[board.Key]
		if store and label then
			local ok, page = pcall(function()
				return store:GetSortedAsync(false, TOP):GetCurrentPage()
			end)
			if ok and page then
				local rows = {}
				for _, entry in page do
					local userId = tonumber(entry.key)
					if userId then
						table.insert(rows, { Name = nameOf(userId), Value = board.Format(entry.value) })
					end
				end
				label.Text = renderLines(board.Title, rows)
			end
		end
	end
end

-------------------------------------------------------------------------
-- LEADERSTATS
-------------------------------------------------------------------------

local function ensureStats(player: Player): (IntValue?, IntValue?)
	local folder = player:FindFirstChild("leaderstats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		local income = Instance.new("IntValue")
		income.Name = "Income/s"
		income.Parent = folder
		local index = Instance.new("IntValue")
		index.Name = "Index"
		index.Parent = folder
		folder.Parent = player
	end
	return folder:FindFirstChild("Income/s") :: IntValue?, folder:FindFirstChild("Index") :: IntValue?
end

local function updateStats(player: Player)
	local data = DataService.getPlayerData(player.UserId)
	if not data then return end
	local income, index = ensureStats(player)
	if income then income.Value = LeaderboardService.getIncomeScore(data) end
	if index then index.Value = LeaderboardService.getIndexScore(data) end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function LeaderboardService.init()
	DataService = require(ServerScriptService.Services.DataService)

	Players.PlayerAdded:Connect(function(player)
		ensureStats(player)
	end)
	for _, player in Players:GetPlayers() do
		ensureStats(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		-- data is still cached while DataService saves it
		task.spawn(writeScores, player.UserId)
	end)

	buildBoard()

	-- leaderstats + server panel
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				updateStats(player)
			end
			refreshServerPanel()
			task.wait(STATS_INTERVAL)
		end
	end)
	-- global scores
	task.spawn(function()
		task.wait(15)
		while true do
			for _, player in Players:GetPlayers() do
				writeScores(player.UserId)
				task.wait(0.5)
			end
			refreshGlobal()
			task.wait(math.min(WRITE_INTERVAL, READ_INTERVAL))
		end
	end)

	print("[LeaderboardService] Initialized.")
end

--- Studio tool: builds the hub board into the place (run once in Edit mode, then save).
LeaderboardService.buildBoard = buildBoard

return LeaderboardService
