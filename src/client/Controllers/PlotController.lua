--!strict
--[[
	PlotController
	Hides the ProximityPrompts of structures in other players' plots, so a player only
	sees "Insert Fossil", "Place Dinosaur" etc. on their own machines and cages.

	This is presentation only: the server rejects any use of another player's structures.
	Plot ownership comes from the OwnerUserId attribute on each Workspace.Plots model.
]]

local Players = game:GetService("Players")

local PlotController = {}

local player = Players.LocalPlayer

-- Prompts this controller disabled (weak keys: destroyed prompts are dropped).
local hiddenPrompts: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function isForeignPlot(plot: Instance): boolean
	local owner = plot:GetAttribute("OwnerUserId")
	return typeof(owner) == "number" and owner ~= 0 and owner ~= player.UserId
end

local function applyToPrompt(prompt: ProximityPrompt, plot: Instance)
	if isForeignPlot(plot) then
		if prompt.Enabled then
			prompt.Enabled = false
			hiddenPrompts[prompt] = true
		end
	elseif hiddenPrompts[prompt] then
		-- Only re-enable prompts this controller hid; never touch ones the server disabled.
		prompt.Enabled = true
		hiddenPrompts[prompt] = nil
	end
end

local function watchPlot(plot: Instance)
	if not plot:IsA("Model") or plot:GetAttribute("PlotID") == nil then return end

	local function applyAll()
		for _, d in plot:GetDescendants() do
			if d:IsA("ProximityPrompt") then
				applyToPrompt(d, plot)
			end
		end
	end

	plot.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			applyToPrompt(d, plot)
		end
	end)
	plot:GetAttributeChangedSignal("OwnerUserId"):Connect(applyAll)
	applyAll()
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
	end)

	print("[PlotController] Initialized.")
end

return PlotController
