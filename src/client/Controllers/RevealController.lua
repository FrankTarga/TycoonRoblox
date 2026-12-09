--!strict
--[[
	RevealController
	Two "show it off" moments:

	  1. Dig reveal (ExcavationResult): a card pops up with the fossil still under its
	     crust, shaking — longer and harder the rarer it is (ItemUtils.getHypeLevel) —
	     then a flash and the fossil's name, rarity, size, skin and multiplier, with stars
	     flying out and a sound. Reveals queue up if several arrive.
	  2. Rare find announcement (RareAnnouncement, sent to everyone by AnnounceService):
	     a banner at the top of the screen ("🌈 Fulano encontrou um … COLOSSAL PRISMÁTICO!"),
	     a sound, and a pillar of light over the finder visible across the map.

	Client-only visuals: nothing here changes the game state.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local FossilAssets = require(ReplicatedStorage.Modules.FossilAssets)
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local RarityConfig = require(ReplicatedStorage.Configurations.RarityConfig)

local RevealController = {}

local PING = "rbxasset://sounds/electronicpingshort.wav"
local WHOOSH = "rbxasset://sounds/swoosh.wav"

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local gui: ScreenGui? = nil
local revealQueue: { any } = {}
local revealing = false
local bannerQueue: { any } = {}
local bannering = false

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function play(id: string, volume: number, speed: number)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Parent = SoundService
	s:Play()
	s.Ended:Once(function() s:Destroy() end)
	task.delay(4, function() if s.Parent then s:Destroy() end end)
end

local function tween(obj: Instance, time: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local t = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color
	l.Font = font
	l.RichText = true
	l.TextWrapped = true
	l.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Parent = l
	return l
end

--- "[Colossal] [Prismatic] [Rare]" with each tag in its colour.
local function tagsText(item: any): string
	local size = VariantConfig.getSize(item.SizeTier)
	local skin = VariantConfig.getSkin(item.SkinTier)
	local rarity = RarityConfig.getRarity(item.Rarity)
	local parts = {}
	if rarity then
		table.insert(parts, string.format('<font color="#%s">%s</font>', rarity.Color:ToHex(), item.Rarity))
	end
	table.insert(parts, string.format('<font color="#%s">%s</font>', size.Color:ToHex(), size.DisplayName))
	table.insert(parts, string.format('<font color="#%s">%s</font>', skin.Color:ToHex(), skin.DisplayName))
	return table.concat(parts, " · ")
end

local function mainColor(item: any): Color3
	local skin = VariantConfig.getSkin(item.SkinTier)
	if skin.Name ~= VariantConfig.DefaultSkin then return skin.Color end
	local size = VariantConfig.getSize(item.SizeTier)
	if size.Order >= 3 then return size.Color end
	return ItemUtils.getRarityColor(item)
end

-------------------------------------------------------------------------
-- 1. DIG REVEAL
-------------------------------------------------------------------------

local function burstStars(parent: GuiObject, color: Color3, count: number)
	for i = 1, count do
		local star = label(parent, "✦", math.random(16, 30), if i % 3 == 0 then Color3.new(1, 1, 1) else color, Enum.Font.GothamBold)
		star.AnchorPoint = Vector2.new(0.5, 0.5)
		star.Position = UDim2.fromScale(0.5, 0.4)
		star.Size = UDim2.fromOffset(40, 40)
		star.ZIndex = 6
		local angle = math.random() * math.pi * 2
		local dist = math.random(120, 230)
		tween(star, 0.9, {
			Position = UDim2.new(0.5, math.cos(angle) * dist, 0.4, math.sin(angle) * dist),
			TextTransparency = 1,
			Rotation = math.random(-180, 180),
		})
		local stroke = star:FindFirstChildOfClass("UIStroke")
		if stroke then tween(stroke, 0.9, { Transparency = 1 }) end
		task.delay(1, function() star:Destroy() end)
	end
end

local function reveal(item: any)
	if not gui then return end
	local hype = ItemUtils.getHypeLevel(item)
	local color = mainColor(item)
	local suspense = math.clamp(0.3 + hype * 0.07, 0.3, 1.1)

	local card = Instance.new("Frame")
	card.Name = "RevealCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.56) -- below the rare-find banner
	card.Size = UDim2.fromOffset(320, 360)
	card.BackgroundColor3 = Color3.fromRGB(22, 26, 34)
	card.BackgroundTransparency = 0.05
	card.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(120, 120, 130)
	stroke.Parent = card
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = card

	-- the fossil, still dirty
	local view = Instance.new("ViewportFrame")
	view.BackgroundTransparency = 1
	view.Position = UDim2.fromOffset(20, 20)
	view.Size = UDim2.new(1, -40, 0, 200)
	view.Parent = card
	local model = FossilAssets.getDirtyFossil(item.ConfigID, item.Rarity)
	model:PivotTo(CFrame.new())
	model.Parent = view
	local cf, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	cam.Parent = view
	view.CurrentCamera = cam
	local baseCam = CFrame.lookAt(cf.Position + Vector3.new(0.6, 0.4, -1).Unit * reach * 1.7, cf.Position)
	cam.CFrame = baseCam

	local question = label(card, "?", 54, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	question.Position = UDim2.fromOffset(0, 230)
	question.Size = UDim2.new(1, 0, 0, 60)

	play(WHOOSH, 0.5, 1)
	tween(scale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back)

	-- suspense: shake harder and harder, the border warming up to the find's colour
	local started = os.clock()
	local shake = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / suspense
		local amp = 0.02 + t * (0.05 + hype * 0.012)
		cam.CFrame = baseCam * CFrame.Angles((math.random() - 0.5) * amp, (math.random() - 0.5) * amp, (math.random() - 0.5) * amp * 2)
		stroke.Color = Color3.fromRGB(120, 120, 130):Lerp(color, math.clamp(t, 0, 1))
		question.TextSize = 54 + math.sin(os.clock() * 20) * 4 * t
	end)
	local ticks = math.max(1, math.floor(suspense / 0.15))
	for i = 1, ticks do
		play(PING, 0.25, 0.7 + i * 0.08)
		task.wait(suspense / ticks)
	end
	shake:Disconnect()
	cam.CFrame = baseCam

	-- reveal: flash, the skin's finish on the bone, the name and tags
	local flash = Instance.new("Frame")
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.Size = UDim2.fromScale(1, 1)
	flash.ZIndex = 5
	flash.Parent = card
	local flashCorner = corner:Clone()
	flashCorner.Parent = flash
	tween(flash, 0.5, { BackgroundTransparency = 1 })
	task.delay(0.55, function() flash:Destroy() end)
	VisualUtils.applySkin(model, item.SkinTier)
	question:Destroy()
	burstStars(card, color, math.clamp(8 + math.floor(hype * 3), 8, 30))
	play(PING, 0.6, if ItemUtils.isAnnounceWorthy(item) then 1.6 else 1.25)
	if ItemUtils.isAnnounceWorthy(item) then
		task.delay(0.15, play, PING, 0.6, 2)
	end
	stroke.Color = color
	stroke.Thickness = 3 + math.min(hype, 6) * 0.5

	local name = label(card, ItemUtils.getDisplayName(item), 20, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	name.Position = UDim2.fromOffset(10, 226)
	name.Size = UDim2.new(1, -20, 0, 50)
	local tags = label(card, tagsText(item), 15, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	tags.Position = UDim2.fromOffset(10, 280)
	tags.Size = UDim2.new(1, -20, 0, 24)
	local bonus = VariantConfig.getMultiplier(item)
	local multi = label(card, string.format("Valor %s", "×" .. (string.gsub(string.format("%.2f", bonus), "%.?0+$", ""))), 14, Color3.fromRGB(120, 235, 140), Enum.Font.GothamBold)
	multi.Position = UDim2.fromOffset(10, 310)
	multi.Size = UDim2.new(1, -20, 0, 22)

	-- a short turn of the bone, then away
	local turnStart = os.clock()
	local turn = RunService.RenderStepped:Connect(function()
		cam.CFrame = CFrame.new(cf.Position) * CFrame.Angles(0, (os.clock() - turnStart) * 0.8, 0) * (CFrame.new(cf.Position):Inverse() * baseCam)
	end)
	task.wait(1.1 + math.min(hype, 8) * 0.08)
	tween(scale, 0.18, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	task.wait(0.2)
	turn:Disconnect()
	card:Destroy()
end

local function pumpReveals()
	if revealing then return end
	revealing = true
	task.spawn(function()
		while #revealQueue > 0 do
			local item = table.remove(revealQueue, 1)
			local ok, err = pcall(reveal, item)
			if not ok then warn("[RevealController] reveal failed:", err) end
		end
		revealing = false
	end)
end

-------------------------------------------------------------------------
-- 2. RARE FIND ANNOUNCEMENT
-------------------------------------------------------------------------

--- A pillar of light over the finder, visible across the map.
local function lightPillar(userId: number, color: Color3, rainbow: boolean)
	local finder = Players:GetPlayerByUserId(userId)
	local character = finder and finder.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local beam = Instance.new("Part")
	beam.Name = "RareFindPillar"
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Shape = Enum.PartType.Cylinder
	beam.Material = Enum.Material.Neon
	beam.Color = color
	beam.Transparency = 0.3
	beam.Size = Vector3.new(120, 3, 3)
	beam.CFrame = CFrame.new(root.Position + Vector3.new(0, 57, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	beam.Parent = Workspace
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 40
	light.Brightness = 3
	light.Parent = beam
	local started = os.clock()
	local follow = RunService.RenderStepped:Connect(function()
		if root.Parent then
			beam.CFrame = CFrame.new(root.Position + Vector3.new(0, 57, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		end
		if rainbow then
			beam.Color = Color3.fromHSV((os.clock() * 0.4) % 1, 0.7, 1)
			light.Color = beam.Color
		end
		local t = os.clock() - started
		beam.Size = Vector3.new(120, 3 + math.sin(t * 6) * 0.6, 3 + math.sin(t * 6) * 0.6)
	end)
	task.delay(6, function()
		tween(beam, 1.2, { Transparency = 1 })
		tween(light, 1.2, { Brightness = 0 })
		task.wait(1.3)
		follow:Disconnect()
		beam:Destroy()
	end)
end

local function banner(data: any)
	if not gui then return end
	local item = { SizeTier = data.SizeTier, SkinTier = data.SkinTier, Rarity = data.Rarity }
	local color = mainColor(item)
	local rainbow = VariantConfig.getSkin(data.SkinTier).Animated
	local icon = if rainbow then "🌈" elseif data.Source == "Merge" then "🧬" else "🦖"
	local verb = if data.Source == "Merge" then "created" else "found"
	local mine = data.UserId == player.UserId

	local frame = Instance.new("Frame")
	frame.Name = "RareBanner"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, -90)
	frame.Size = UDim2.fromOffset(620, 64)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
	frame.BackgroundTransparency = 0.1
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = color
	stroke.Parent = frame
	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(620, 64)
	sizeConstraint.Parent = frame
	frame.Size = UDim2.new(0.9, 0, 0, 64)

	local text = label(frame, string.format('%s <b>%s</b> %s <font color="#%s"><b>%s</b></font>!',
		icon, if mine then "You" else tostring(data.PlayerName), verb, color:ToHex(), string.upper(tostring(data.ItemName))),
		18, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	text.Size = UDim2.new(1, -24, 1, 0)
	text.Position = UDim2.fromOffset(12, 0)

	play(PING, 0.7, 1.8)
	task.delay(0.12, play, PING, 0.6, 2.2)
	lightPillar(data.UserId, color, rainbow)

	tween(frame, 0.45, { Position = UDim2.new(0.5, 0, 0, 132) }, Enum.EasingStyle.Back) -- under the mission line
	local started = os.clock()
	local glow = RunService.RenderStepped:Connect(function()
		if rainbow then
			stroke.Color = Color3.fromHSV((os.clock() * 0.5) % 1, 0.7, 1)
		else
			stroke.Transparency = 0.3 + math.sin((os.clock() - started) * 6) * 0.3
		end
	end)
	task.wait(5)
	tween(frame, 0.35, { Position = UDim2.new(0.5, 0, 0, -90) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	task.wait(0.4)
	glow:Disconnect()
	frame:Destroy()
end

local function pumpBanners()
	if bannering then return end
	bannering = true
	task.spawn(function()
		while #bannerQueue > 0 do
			local data = table.remove(bannerQueue, 1)
			local ok, err = pcall(banner, data)
			if not ok then warn("[RevealController] banner failed:", err) end
		end
		bannering = false
	end)
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function RevealController.init()
	local screen = Instance.new("ScreenGui")
	screen.Name = "RevealGui"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 20
	screen.IgnoreGuiInset = true
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Parent = playerGui
	gui = screen

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local digRemote = events and events:WaitForChild("ExcavationResult", 10) :: RemoteEvent?
	if digRemote then
		digRemote.OnClientEvent:Connect(function(result)
			if typeof(result) == "table" and result.Success and typeof(result.FossilItem) == "table" then
				table.insert(revealQueue, result.FossilItem)
				pumpReveals()
			end
		end)
	end
	local rareRemote = events and events:WaitForChild("RareAnnouncement", 10) :: RemoteEvent?
	if rareRemote then
		rareRemote.OnClientEvent:Connect(function(data)
			if typeof(data) == "table" then
				table.insert(bannerQueue, data)
				pumpBanners()
			end
		end)
	end

	print("[RevealController] Initialized.")
end

return RevealController
