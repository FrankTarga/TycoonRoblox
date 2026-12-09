--!strict
--[[
	FriendController
	"Convidar" side button (under the Índice button): opens Roblox's invite dialog
	(SocialService:PromptGameInvite) and shows the current friends bonus
	(+10% income per friend in the server, max +50%: FriendService on the server,
	read from the player's "FriendCount" attribute).
	After the player's own rare find (RareAnnouncement) it suggests inviting friends
	once per session.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local EconomyConfig = require(ReplicatedStorage.Configurations.EconomyConfig)
local UIKit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIKit"))

local FriendController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local OUTLINE = Color3.fromRGB(20, 20, 30)
local GREEN = Color3.fromRGB(60, 190, 90)

local bonusLabel: TextLabel? = nil
local suggested = false

local function canInvite(): boolean
	local ok, result = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	return ok and result == true
end

function FriendController.invite()
	task.spawn(function()
		if canInvite() then
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end
	end)
end

local function refresh()
	local label = bonusLabel
	if not label then return end
	local n = player:GetAttribute("FriendCount")
	local count = math.min(if typeof(n) == "number" then n else 0, EconomyConfig.MaxFriendBonus)
	local percent = math.floor(count * EconomyConfig.FriendBonusPerFriend * 100 + 0.5)
	label.Text = if count > 0 then string.format("+%d%%", percent) else "+10%"
	label.BackgroundColor3 = if count > 0 then GREEN else Color3.fromRGB(70, 75, 90)
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "FriendGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local button = Instance.new("TextButton")
	button.Name = "InviteButton"
	button.AutoButtonColor = true
	button.Text = ""
	button.Position = UDim2.fromOffset(16, 300)
	button.Size = UDim2.fromOffset(74, 74)
	button.BackgroundColor3 = GREEN
	button.BorderSizePixel = 0
	button.Parent = gui
	UIKit.corner(button, 14)
	UIKit.stroke(button, OUTLINE, 3)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 220, 180))
	gradient.Rotation = 90
	gradient.Parent = button

	local icon = Instance.new("TextLabel")
	icon.BackgroundTransparency = 1
	icon.Position = UDim2.fromScale(0, 0.04)
	icon.Size = UDim2.fromScale(1, 0.56)
	icon.Font = Enum.Font.GothamBold
	icon.TextScaled = true
	icon.Text = "👥"
	icon.Parent = button

	local caption = Instance.new("TextLabel")
	caption.BackgroundTransparency = 1
	caption.Position = UDim2.fromScale(0.05, 0.62)
	caption.Size = UDim2.fromScale(0.9, 0.32)
	caption.Font = Enum.Font.FredokaOne
	caption.TextScaled = true
	caption.TextColor3 = Color3.new(1, 1, 1)
	caption.Text = "Convidar"
	caption.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = OUTLINE
	stroke.Parent = caption

	-- current bonus, a badge on the corner ("+10%" = what one friend gives)
	local badge = Instance.new("TextLabel")
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, -3, 0, 3)
	badge.Size = UDim2.fromOffset(38, 18)
	badge.ZIndex = 3
	badge.Font = Enum.Font.FredokaOne
	badge.TextScaled = true
	badge.TextColor3 = Color3.new(1, 1, 1)
	badge.Parent = button
	UIKit.corner(badge, 8)
	UIKit.stroke(badge, OUTLINE, 2)
	bonusLabel = badge

	local hint = UIKit.label(button, "Amigos no servidor: +10% de renda cada", 11, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	hint.Visible = false
	hint.BackgroundTransparency = 0.2
	hint.BackgroundColor3 = Color3.fromRGB(20, 22, 30)
	hint.Position = UDim2.new(1, 8, 0.5, -12)
	hint.Size = UDim2.fromOffset(240, 24)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	UIKit.corner(hint, 6)
	button.MouseEnter:Connect(function() hint.Visible = true end)
	button.MouseLeave:Connect(function() hint.Visible = false end)

	button.Activated:Connect(FriendController.invite)
end

function FriendController.init()
	build()
	refresh()
	player:GetAttributeChangedSignal("FriendCount"):Connect(refresh)

	-- After your own rare find: a good moment to bring friends (once per session)
	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local rare = events and events:WaitForChild("RareAnnouncement", 10) :: RemoteEvent?
	if rare then
		rare.OnClientEvent:Connect(function(data)
			if suggested or typeof(data) ~= "table" or data.UserId ~= player.UserId then return end
			suggested = true
			task.delay(7, FriendController.invite)
		end)
	end
	print("[FriendController] Initialized.")
end

return FriendController
