--!strict
--[[
	PromptUIController
	Every ProximityPrompt uses Roblox's own default look (key, object name and action,
	with the built-in hold ring and tap button on touch screens).
	Earlier this controller drew a custom pill instead; prompts saved with Style Custom
	(in the place or made by a service) are switched back to Default here.
]]

local PromptUIController = {}

local function useDefaultStyle(inst: Instance)
	if inst:IsA("ProximityPrompt") then
		inst.Style = Enum.ProximityPromptStyle.Default
	end
end

function PromptUIController.init()
	for _, d in workspace:GetDescendants() do
		useDefaultStyle(d)
	end
	workspace.DescendantAdded:Connect(useDefaultStyle)

	print("[PromptUIController] Initialized.")
end

return PromptUIController
