--!strict
--[[
	PromptUIController
	Draws every ProximityPrompt in the world with a compact custom look instead of
	Roblox's default (which is large and covers the machines): a small dark pill with
	the key on the left and the action on the right.
	  - Hold prompts fill the key cap while the key is held.
	  - The pill is also a button (tap on touch screens, or click): press and hold it to use the prompt.
	  - Several prompts on the same part stack upwards.
	Only the look changes: the prompts, their keys and the server logic stay the same.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local PromptUIController = {}

local player = Players.LocalPlayer

local HEIGHT = 30
local KEY_SIZE = 22
local PADDING = 6
local FONT = Enum.Font.GothamBold
local TEXT_SIZE = 14
local BG = Color3.fromRGB(22, 26, 32)
local ACCENT = Color3.fromRGB(255, 205, 70)

-- Prompt → its gui; adornee → prompts currently shown on it (for stacking)
local shown: { [ProximityPrompt]: BillboardGui } = {}
local stacks: { [Instance]: { ProximityPrompt } } = {}

local KEY_NAMES: { [string]: string } = {
	ButtonX = "X", ButtonY = "Y", ButtonA = "A", ButtonB = "B",
}

local function keyLabel(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Touch then
		return "●"
	elseif inputType == Enum.ProximityPromptInputType.Gamepad then
		local name = prompt.GamepadKeyCode.Name
		return KEY_NAMES[name] or name
	end
	local name = prompt.KeyboardKeyCode.Name
	return if #name <= 2 then name else name:sub(1, 3)
end

local function adorneeOf(prompt: ProximityPrompt): Instance?
	local parent = prompt.Parent
	if parent and (parent:IsA("BasePart") or parent:IsA("Attachment")) then
		return parent
	elseif parent and parent:IsA("Model") then
		return parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function restack(adornee: Instance)
	local list = stacks[adornee]
	if not list then return end
	for i, prompt in list do
		local gui = shown[prompt]
		if gui then
			-- SizeOffset moves the board by fractions of its own size: one row per prompt.
			gui.SizeOffset = Vector2.new(0, (i - 1) * 1.15)
		end
	end
end

local function build(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): BillboardGui
	local text = prompt.ActionText
	local textWidth = TextService:GetTextSize(text, TEXT_SIZE, FONT, Vector2.new(400, HEIGHT)).X
	local width = PADDING + KEY_SIZE + PADDING + textWidth + PADDING + 4

	local gui = Instance.new("BillboardGui")
	gui.Name = "Prompt_" .. prompt.Name
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Size = UDim2.fromOffset(width, HEIGHT)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 1.5, 0)
	gui.Active = true -- the pill can be pressed with a tap or a click as well as the key
	gui.Adornee = adorneeOf(prompt)

	local pill = Instance.new("TextButton")
	pill.Name = "Pill"
	pill.AutoButtonColor = false
	pill.Text = ""
	pill.Size = UDim2.fromScale(1, 1)
	pill.BackgroundColor3 = BG
	pill.BackgroundTransparency = 0.15
	pill.BorderSizePixel = 0
	pill.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, HEIGHT // 2)
	corner.Parent = pill
	local stroke = Instance.new("UIStroke")
	stroke.Color = ACCENT
	stroke.Transparency = 0.55
	stroke.Thickness = 1.5
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = pill

	local key = Instance.new("Frame")
	key.Name = "Key"
	key.Size = UDim2.fromOffset(KEY_SIZE, KEY_SIZE)
	key.Position = UDim2.new(0, PADDING, 0.5, -KEY_SIZE // 2)
	key.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
	key.BorderSizePixel = 0
	key.ClipsDescendants = true
	key.Parent = pill
	local keyCorner = Instance.new("UICorner")
	keyCorner.CornerRadius = UDim.new(0, 6)
	keyCorner.Parent = key

	-- Fills from the bottom while a hold prompt is being held.
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.fromScale(1, 0)
	fill.BackgroundColor3 = ACCENT
	fill.BorderSizePixel = 0
	fill.Parent = key

	local keyText = Instance.new("TextLabel")
	keyText.BackgroundTransparency = 1
	keyText.Size = UDim2.fromScale(1, 1)
	keyText.Font = Enum.Font.GothamBlack
	keyText.TextSize = 13
	keyText.TextColor3 = BG
	keyText.Text = keyLabel(prompt, inputType)
	keyText.ZIndex = 2
	keyText.Parent = key

	local action = Instance.new("TextLabel")
	action.Name = "Action"
	action.BackgroundTransparency = 1
	action.Position = UDim2.new(0, PADDING + KEY_SIZE + PADDING, 0, 0)
	action.Size = UDim2.new(1, -(PADDING + KEY_SIZE + PADDING), 1, 0)
	action.Font = FONT
	action.TextSize = TEXT_SIZE
	action.TextColor3 = Color3.fromRGB(255, 255, 255)
	action.TextXAlignment = Enum.TextXAlignment.Left
	action.Text = text
	action.Parent = pill

	-- Touch: hold the pill like the prompt's button.
	pill.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			prompt:InputHoldBegin()
		end
	end)
	pill.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			prompt:InputHoldEnd()
		end
	end)

	local holdTween: Tween? = nil
	local connections = {
		prompt.PromptButtonHoldBegan:Connect(function()
			if prompt.HoldDuration > 0 then
				fill.Size = UDim2.fromScale(1, 0)
				holdTween = TweenService:Create(fill, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
				;(holdTween :: Tween):Play()
			end
		end),
		prompt.PromptButtonHoldEnded:Connect(function()
			if holdTween then
				holdTween:Cancel()
				holdTween = nil
			end
			fill.Size = UDim2.fromScale(1, 0)
		end),
		prompt.Triggered:Connect(function()
			-- Quick flash so the press reads even without a hold.
			pill.BackgroundColor3 = ACCENT
			TweenService:Create(pill, TweenInfo.new(0.25), { BackgroundColor3 = BG }):Play()
		end),
	}
	gui.Destroying:Connect(function()
		for _, c in connections do
			c:Disconnect()
		end
	end)

	gui.Parent = player:WaitForChild("PlayerGui")
	return gui
end

local function hide(prompt: ProximityPrompt)
	local gui = shown[prompt]
	if not gui then return end
	shown[prompt] = nil
	gui:Destroy()
	for adornee, list in stacks do
		local i = table.find(list, prompt)
		if i then
			table.remove(list, i)
			if #list == 0 then
				stacks[adornee] = nil
			else
				restack(adornee)
			end
		end
	end
end

local function show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	hide(prompt)
	local adornee = adorneeOf(prompt)
	if not adornee then return end
	shown[prompt] = build(prompt, inputType)
	local list = stacks[adornee] or {}
	stacks[adornee] = list
	table.insert(list, prompt)
	restack(adornee)
end

local function useCustomStyle(inst: Instance)
	if inst:IsA("ProximityPrompt") then
		inst.Style = Enum.ProximityPromptStyle.Custom
	end
end

function PromptUIController.init()
	for _, d in workspace:GetDescendants() do
		useCustomStyle(d)
	end
	workspace.DescendantAdded:Connect(useCustomStyle)

	ProximityPromptService.PromptShown:Connect(show)
	ProximityPromptService.PromptHidden:Connect(hide)

	print("[PromptUIController] Initialized.")
end

return PromptUIController
