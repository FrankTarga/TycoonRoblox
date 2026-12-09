--!strict
--[[
	MachineStatusController
	Shows the state of the DNA Extractor and Incubator in the player's own plot:
	  - Processing: a progress bar with the seconds left ("Extracting DNA  12s").
	  - DNA Extractor OutputReady: a bouncing "!" (DNA ready to collect with F).
	The server publishes the state as attributes on each machine
	(PlotService.setMachineStatus): MachineState, EndsAt (os.time), Duration.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MachineStatusController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local MACHINES = {
	DNAExtractor = { Label = "Extracting DNA", ShowReady = true },
	Incubator = { Label = "Incubating", ShowReady = false },
}

type Display = {
	Machine: Instance,
	Info: { Label: string, ShowReady: boolean },
	Gui: BillboardGui,
	Panel: Frame,
	Text: TextLabel,
	Fill: Frame,
	Ready: TextLabel,
	Part: BasePart,
	WorldOffset: Vector3,
}

local displays: { [Instance]: Display } = {}
-- Every tagged machine we know of. With StreamingEnabled a machine can exist before its
-- parts do (or lose them when they stream out), so its billboard is (re)built lazily.
local tracked: { [Instance]: { Label: string, ShowReady: boolean } } = {}
local folder: Folder? = nil

local function isMine(machine: Instance): boolean
	local plots = workspace:FindFirstChild("Plots")
	if not plots or not machine:IsDescendantOf(plots) then return false end
	local plot = machine
	while plot.Parent and plot.Parent ~= plots do
		plot = plot.Parent
	end
	return plot:GetAttribute("OwnerUserId") == player.UserId
end

local function getAnchorPart(machine: Instance): BasePart?
	if machine:IsA("BasePart") then return machine end
	if machine:IsA("Model") then
		return machine.PrimaryPart or machine:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

--- Offset from the anchor part to just above the machine's top.
local function getTopOffset(machine: Instance, part: BasePart): Vector3
	local cf, size
	if machine:IsA("Model") then
		cf, size = machine:GetBoundingBox()
	else
		cf, size = part.CFrame, part.Size
	end
	local top = Vector3.new(cf.X, cf.Y + size.Y / 2, cf.Z)
	return top - part.Position
end

local function createDisplay(machine: Instance, info: { Label: string, ShowReady: boolean })
	local part = getAnchorPart(machine)
	if not part or not folder then return end
	local offset = getTopOffset(machine, part)

	local gui = Instance.new("BillboardGui")
	gui.Name = machine.Name .. "Status"
	gui.Adornee = part
	gui.Size = UDim2.fromOffset(170, 110)
	local worldOffset = offset + Vector3.new(0, 2.2, 0)
	-- StudsOffsetWorldSpace is applied in the adornee's orientation, not the world's.
	gui.StudsOffsetWorldSpace = part.CFrame:VectorToObjectSpace(worldOffset)
	gui.MaxDistance = 70
	gui.AlwaysOnTop = true
	gui.ResetOnSpawn = false
	gui.Parent = folder

	-- Progress panel
	local panel = Instance.new("Frame")
	panel.Name = "Progress"
	panel.AnchorPoint = Vector2.new(0.5, 1)
	panel.Position = UDim2.fromScale(0.5, 1)
	panel.Size = UDim2.fromOffset(170, 40)
	panel.BackgroundColor3 = Color3.fromRGB(25, 28, 35)
	panel.BackgroundTransparency = 0.15
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromOffset(8, 3)
	text.Size = UDim2.new(1, -16, 0, 18)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 13
	text.TextColor3 = Color3.fromRGB(240, 240, 240)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.Parent = panel

	local track = Instance.new("Frame")
	track.Position = UDim2.new(0, 8, 1, -14)
	track.Size = UDim2.new(1, -16, 0, 8)
	track.BackgroundColor3 = Color3.fromRGB(50, 56, 70)
	track.BorderSizePixel = 0
	track.Parent = panel
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(80, 200, 255)
	fill.BorderSizePixel = 0
	fill.Parent = track
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	-- "!" when ready
	local ready = Instance.new("TextLabel")
	ready.Name = "Ready"
	ready.AnchorPoint = Vector2.new(0.5, 1)
	ready.Position = UDim2.fromScale(0.5, 1)
	ready.Size = UDim2.fromOffset(80, 110)
	ready.BackgroundTransparency = 1
	ready.Font = Enum.Font.FredokaOne
	ready.TextScaled = true
	ready.Text = "!"
	ready.TextColor3 = Color3.fromRGB(255, 215, 60)
	ready.TextStrokeColor3 = Color3.fromRGB(60, 40, 0)
	ready.TextStrokeTransparency = 0
	ready.Visible = false
	ready.Parent = gui

	displays[machine] = {
		Machine = machine,
		Info = info,
		Gui = gui,
		Panel = panel,
		Text = text,
		Fill = fill,
		Ready = ready,
		Part = part,
		WorldOffset = worldOffset,
	}
end

local function removeDisplay(machine: Instance)
	local display = displays[machine]
	if display then
		display.Gui:Destroy()
		displays[machine] = nil
	end
end

local function update()
	local now = workspace:GetServerTimeNow()
	for machine, info in tracked do
		local display = displays[machine]
		if display and not (display.Gui.Adornee and display.Gui.Adornee:IsDescendantOf(workspace)) then
			removeDisplay(machine) -- its part streamed out; rebuild when it is back
			display = nil
		end
		if not display and isMine(machine) then
			createDisplay(machine, info)
		end
	end
	for machine, display in displays do
		if not machine.Parent or not isMine(machine) then
			display.Gui.Enabled = false
			continue
		end
		display.Gui.Enabled = true

		local state = machine:GetAttribute("MachineState")
		local endsAt = machine:GetAttribute("EndsAt")
		local duration = machine:GetAttribute("Duration")
		-- Dual DNA Extractor: slot 2 (MachineState2 / EndsAt2 / Duration2). Ready wins;
		-- otherwise the bar follows the slot that finishes first.
		local busy = 0
		if machine:GetAttribute("Slots") == 2 then
			local state2 = machine:GetAttribute("MachineState2")
			local endsAt2 = machine:GetAttribute("EndsAt2")
			busy = (if state == "Processing" then 1 else 0) + (if state2 == "Processing" then 1 else 0)
			if state2 == "OutputReady" then
				state = "OutputReady"
			elseif state ~= "OutputReady" and state2 == "Processing" and typeof(endsAt2) == "number"
				and (state ~= "Processing" or typeof(endsAt) ~= "number" or endsAt2 < endsAt) then
				state, endsAt, duration = state2, endsAt2, machine:GetAttribute("Duration2")
			end
		end

		if state == "Processing" and typeof(endsAt) == "number" and endsAt > 0 then
			local total = if typeof(duration) == "number" and duration > 0 then duration else 1
			local remaining = math.max(0, endsAt - now)
			display.Panel.Visible = true
			display.Ready.Visible = false
			display.Fill.Size = UDim2.fromScale(math.clamp(1 - remaining / total, 0, 1), 1)
			local label = if busy == 2 then display.Info.Label .. " ×2" else display.Info.Label
			display.Text.Text = if remaining > 0
				then string.format("%s  %ds", label, math.ceil(remaining))
				else label .. "  …"
		elseif state == "OutputReady" and display.Info.ShowReady then
			display.Panel.Visible = false
			display.Ready.Visible = true
			-- Gentle bounce
			local bounce = Vector3.new(0, math.sin(os.clock() * 4) * 0.3, 0)
			display.Gui.StudsOffsetWorldSpace = display.Part.CFrame:VectorToObjectSpace(display.WorldOffset + bounce)
		else
			display.Panel.Visible = false
			display.Ready.Visible = false
		end
	end
end

function MachineStatusController.init()
	local f = Instance.new("Folder")
	f.Name = "MachineStatus"
	f.Parent = playerGui
	folder = f

	for tag, info in MACHINES do
		local function track(machine: Instance)
			if machine:IsDescendantOf(workspace) then
				tracked[machine] = info
			end
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(track)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(function(machine)
			tracked[machine] = nil
			removeDisplay(machine)
		end)
		for _, machine in CollectionService:GetTagged(tag) do
			track(machine)
		end
	end

	RunService.RenderStepped:Connect(update)
	print("[MachineStatusController] Initialized.")
end

return MachineStatusController
