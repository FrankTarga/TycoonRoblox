--!strict
--[[
	ZoneBarrierController
	Each locked dig zone has a force-field barrier with an unlock console (built by
	UnlockService (ZoneGates) in Workspace.ZoneBarriers, tag ZoneBarrier; the console is tagged
	UnlockButton). The server builds them without collision because unlocks are per
	player; this controller, for the local player only:
	  - zone still locked: the wall is solid and visible, the console's button and
	    price turn green when the player can pay and has the level, red otherwise
	    (the detail line says what is missing);
	  - zone unlocked: the whole barrier disappears and stops colliding / being clicked.
	It reads the Money, Level and UnlockedZones attributes UnlockService keeps on the player.
	The server still validates every unlock and every dig.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local ZoneBarrierController = {}

local player = Players.LocalPlayer

local GREEN = Color3.fromRGB(70, 215, 100)
local RED = Color3.fromRGB(225, 85, 70)
local WHITE = Color3.fromRGB(235, 240, 245)

local function unlockedZones(): { string }
	return string.split(tostring(player:GetAttribute("UnlockedZones") or ""), ",")
end

local function setOpen(barrier: Instance, open: boolean)
	for _, d in barrier:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = if open then 1 else 0
			d.CanQuery = not open
			if d:GetAttribute("Solid") then
				d.CanCollide = not open
			end
		elseif d:IsA("SurfaceGui") then
			d.Enabled = not open
		elseif d:IsA("ClickDetector") then
			d.MaxActivationDistance = if open then 0 else 14
		end
	end
end

local function refreshConsole(console: Instance)
	local body = console:FindFirstChild("Console")
	local label = if body then body:FindFirstChild("Label") else nil
	local price = if label then label:FindFirstChild("Price") :: TextLabel? else nil
	local detail = if label then label:FindFirstChild("Detail") :: TextLabel? else nil
	local button = console:FindFirstChild("Button") :: BasePart?

	local cost = tonumber(console:GetAttribute("UnlockCost")) or 0
	local needLevel = tonumber(console:GetAttribute("RequiredLevel")) or 1
	local money = tonumber(player:GetAttribute("Money")) or 0
	local level = tonumber(player:GetAttribute("Level")) or 1

	local levelOk = level >= needLevel
	local canBuy = levelOk and money >= cost
	local color = if canBuy then GREEN else RED
	if price then price.TextColor3 = if levelOk and money < cost then RED else (if canBuy then GREEN else WHITE) end
	if button then button.Color = color end
	if detail then
		if not levelOk then
			detail.Text = string.format("Needs Level %d", needLevel)
			detail.TextColor3 = RED
		else
			detail.Text = string.format("Level %d ✓", needLevel)
			detail.TextColor3 = WHITE
		end
	end
end

local function refresh()
	local unlocked = unlockedZones()
	for _, barrier in CollectionService:GetTagged("ZoneBarrier") do
		local zoneId = barrier:GetAttribute("ZoneID")
		local open = table.find(unlocked, zoneId) ~= nil
		setOpen(barrier, open)
		if not open then
			for _, console in barrier:GetChildren() do
				if CollectionService:HasTag(console, "UnlockButton") then
					refreshConsole(console)
				end
			end
		end
	end
end

function ZoneBarrierController.init()
	for _, name in { "Money", "Level", "UnlockedZones" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	local queued = false
	local function queueRefresh()
		if queued then return end
		queued = true
		task.defer(function()
			queued = false
			refresh()
		end)
	end
	-- barriers are Persistent models, but a piece that still arrives later must be
	-- made solid (or hidden) too
	local function watch(barrier: Instance)
		barrier.DescendantAdded:Connect(queueRefresh)
		queueRefresh()
	end
	CollectionService:GetInstanceAddedSignal("ZoneBarrier"):Connect(watch)
	for _, barrier in CollectionService:GetTagged("ZoneBarrier") do
		watch(barrier)
	end
	refresh()

	print("[ZoneBarrierController] Initialized.")
end

return ZoneBarrierController
