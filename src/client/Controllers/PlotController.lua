--!strict
--[[
	PlotController
	Decides which ProximityPrompts of the plots this player sees, so the machines are not
	covered in prompts:
	  - Prompts on other players' plots are hidden.
	  - On the player's own plot each action prompt only shows when it can be used:
	      CleanPrompt             holding a fossil that is not clean yet
	      ExtractorInsertPrompt   holding a clean fossil, extractor idle
	      ExtractorCollectPrompt  extractor has an egg ready
	      CagePlacementPrompt     holding a dinosaur or an egg ("Place Egg")
	      CageCollectPrompt       the cage has income waiting (shown on the collect pad)
	It also highlights the physical buttons under the mouse (machine upgrades, tag
	UpgradeButton, and zone unlock consoles, tag UnlockButton), and presses them through
	RequestMachineUpgrade / RequestZoneUnlock when the click comes while a tool is held.

	This is presentation only: the server validates every action.
	Plot ownership comes from the OwnerUserId attribute on each Workspace.Plots model.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local PlotController = {}

local player = Players.LocalPlayer

local REFRESH_INTERVAL = 0.2

-- Prompts this controller disabled on foreign plots (weak keys: destroyed prompts are dropped).
local hiddenPrompts: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local watchedPlots: { Model } = {}

local function isForeignPlot(plot: Instance): boolean
	local owner = plot:GetAttribute("OwnerUserId")
	return typeof(owner) == "number" and owner ~= 0 and owner ~= player.UserId
end

local function heldItem(): (string?, boolean)
	local character = player.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	if not tool then return nil, false end
	local itemType = tool:GetAttribute("ItemType")
	return if typeof(itemType) == "string" then itemType else nil, tool:GetAttribute("IsCleaned") == true
end

local function machineState(prompt: ProximityPrompt): string?
	local node: Instance? = prompt.Parent
	while node and node ~= workspace do
		local state = node:GetAttribute("MachineState")
		if typeof(state) == "string" then return state end
		node = node.Parent
	end
	return nil
end

--- The nearest ancestor's value of attribute `name` (nil if none has it).
local function machineAttribute(prompt: ProximityPrompt, name: string): any
	local node: Instance? = prompt.Parent
	while node and node ~= workspace do
		local value = node:GetAttribute(name)
		if value ~= nil then return value end
		node = node.Parent
	end
	return nil
end

local function incomeWaiting(plot: Instance): boolean
	local pad = plot:FindFirstChild("SpawnPad")
	local board = if pad then pad:FindFirstChild("IncomeDisplay") else nil
	local amount = if board then board:FindFirstChild("Amount") else nil
	return amount ~= nil and amount:IsA("TextLabel") and amount.Text ~= "$0"
end

--- Whether an action prompt on the player's own plot is useful right now
--- (nil: not an action prompt, leave it as the server set it).
local RULES: { [string]: (prompt: ProximityPrompt, plot: Instance) -> boolean } = {
	CleanPrompt = function()
		local itemType, cleaned = heldItem()
		return itemType == "Fossil" and not cleaned
	end,
	-- The extractor may have 2 slots: CanInsert / HasOutput cover both (MachineState = slot 1)
	ExtractorInsertPrompt = function(prompt)
		local itemType, cleaned = heldItem()
		local canInsert = machineAttribute(prompt, "CanInsert")
		local free = if canInsert ~= nil then canInsert == true else machineState(prompt) == "Idle"
		return itemType == "Fossil" and cleaned and free
	end,
	ExtractorCollectPrompt = function(prompt)
		local hasOutput = machineAttribute(prompt, "HasOutput")
		return if hasOutput ~= nil then hasOutput == true else machineState(prompt) == "OutputReady"
	end,
	CagePlacementPrompt = function(prompt)
		local itemType = heldItem()
		-- an egg goes in the cage too (it hatches there)
		local wanted = if itemType == "Egg" then "Place Egg" else "Place Dinosaur"
		if prompt.ActionText ~= wanted then prompt.ActionText = wanted end
		return itemType == "Dinosaur" or itemType == "Egg"
	end,
	CageCollectPrompt = function(_, plot)
		return incomeWaiting(plot)
	end,
}

local function applyToPrompt(prompt: ProximityPrompt, plot: Instance)
	if isForeignPlot(plot) then
		if prompt.Enabled then
			prompt.Enabled = false
			hiddenPrompts[prompt] = true
		end
		return
	end

	local rule = RULES[prompt.Name]
	if rule then
		hiddenPrompts[prompt] = nil
		local wanted = rule(prompt, plot)
		if prompt.Enabled ~= wanted then
			prompt.Enabled = wanted
		end
	elseif hiddenPrompts[prompt] then
		-- Only re-enable prompts this controller hid; never touch ones the server disabled.
		prompt.Enabled = true
		hiddenPrompts[prompt] = nil
	end
end

local function applyPlot(plot: Instance)
	for _, d in plot:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			applyToPrompt(d, plot)
		end
	end
end

local function watchPlot(plot: Instance)
	if not plot:IsA("Model") or plot:GetAttribute("PlotID") == nil then return end
	table.insert(watchedPlots, plot)

	plot.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			applyToPrompt(d, plot)
		end
	end)
	plot:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
		applyPlot(plot)
	end)
	applyPlot(plot)
end

-------------------------------------------------------------------------
-- PHYSICAL BUTTONS (hover highlight, clicks while holding a tool)
-- ClickDetectors stop firing while a Tool is equipped, and players usually hold an
-- item, so the button under the mouse is found by raycast and pressed through
-- RequestMachineUpgrade (the server validates it like a normal click).
-------------------------------------------------------------------------

local hoverHighlight: Highlight? = nil
local hovered: Instance? = nil

local function ownPlotOf(inst: Instance): boolean
	local plot = inst:FindFirstAncestorWhichIsA("Model")
	while plot and plot:GetAttribute("PlotID") == nil do
		plot = plot.Parent and plot.Parent:FindFirstAncestorWhichIsA("Model")
	end
	return plot ~= nil and not isForeignPlot(plot)
end

local function buttonAt(ray: Ray): Instance?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 60, params)
	if not hit then return nil end
	local node: Instance? = hit.Instance
	while node and node ~= workspace do
		if CollectionService:HasTag(node, "UpgradeButton") then
			-- Disabled = the cage console at the max level (nothing left to buy)
			return if ownPlotOf(node) and node:GetAttribute("Disabled") ~= true then node else nil
		elseif CollectionService:HasTag(node, "UnlockButton") then
			-- Zone unlock consoles are shared; hide them once the zone is unlocked.
			local unlocked = string.split(tostring(player:GetAttribute("UnlockedZones") or ""), ",")
			return if table.find(unlocked, node:GetAttribute("ZoneID")) then nil else node
		end
		node = node.Parent
	end
	return nil
end

local function setHovered(button: Instance?)
	if button == hovered then return end
	hovered = button
	if not hoverHighlight then
		local h = Instance.new("Highlight")
		h.Name = "UpgradeButtonHover"
		h.FillColor = Color3.fromRGB(255, 255, 255)
		h.FillTransparency = 0.85
		h.OutlineColor = Color3.fromRGB(255, 220, 90)
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		hoverHighlight = h
	end
	local h = hoverHighlight :: Highlight
	h.Adornee = button
	h.Parent = if button then button else nil
end

local function setupUpgradeButtons()
	local remotes = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local upgradeRemote = if remotes then remotes:WaitForChild("RequestMachineUpgrade", 5) else nil
	local unlockRemote = if remotes then remotes:WaitForChild("RequestZoneUnlock", 5) else nil

	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		if camera and UserInputService.MouseEnabled then
			local mouse = UserInputService:GetMouseLocation() -- viewport space
			setHovered(buttonAt(camera:ViewportPointToRay(mouse.X, mouse.Y)))
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then return end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		-- Without a tool the ClickDetector handles the click; only step in when one is held.
		local character = player.Character
		if not character or not character:FindFirstChildOfClass("Tool") then return end
		local camera = workspace.CurrentCamera
		if not camera then return end
		local button = buttonAt(camera:ScreenPointToRay(input.Position.X, input.Position.Y)) -- GUI space
		if not button then return end
		local remote = if CollectionService:HasTag(button, "UnlockButton") then unlockRemote else upgradeRemote
		if remote and remote:IsA("RemoteEvent") then
			remote:FireServer(button)
		end
	end)
end

function PlotController.init()
	task.spawn(function()
		local plots = workspace:WaitForChild("Plots", 30)
		if not plots then
			warn("[PlotController] Workspace.Plots not found.")
			return
		end
		plots.ChildAdded:Connect(watchPlot)
		for _, plot in plots:GetChildren() do
			watchPlot(plot)
		end

		-- What the player holds and the machine states change often: re-check a few times a second.
		while true do
			task.wait(REFRESH_INTERVAL)
			for _, plot in watchedPlots do
				if plot.Parent then
					applyPlot(plot)
				end
			end
		end
	end)

	task.spawn(setupUpgradeButtons)

	print("[PlotController] Initialized.")
end

return PlotController
