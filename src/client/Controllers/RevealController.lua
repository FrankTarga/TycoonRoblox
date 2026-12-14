--!strict
--[[
	RevealController
	Two "show it off" moments:

	  1. Dig reveal (ExcavationResult): a card pops up with the fossil still under its
	     crust, shaking — longer and harder the rarer it is (ItemUtils.getHypeLevel) —
	     then a flash and the fossil's name, rarity, size, skin and multiplier, with stars
	     flying out and a sound. Reveals queue up if several arrive.
	     Fast: ~1-1.5 s in all.
	  1b. First discovery (ExcavationResult.FirstDiscovery: the player's first dig of that
	     fossil type): full-screen moment — dimmed screen, the fossil trembles harder and
	     harder (longer for rarer), pings speeding up, then a white flash, boom + orchestral
	     sting, sun rays and a beam of light from the player in the rarity colour, and the
	     rarity in huge letters ("MYTHIC!", rainbow for Mythic).
	  2. Rare find announcement (RareAnnouncement, sent to everyone by AnnounceService):
	     a banner at the top of the screen ("🌈 Fulano found a … COLOSSAL PRISMATIC!", or
	     "🦴 Fulano found a MYTHIC fossil for the first time: …"), a sound, and a pillar of
	     light over the finder visible across the map. The finder's own first-discovery
	     banner waits until their reveal is over.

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
local BOOM = "rbxasset://sounds/impact_explosion_03.mp3"
local STING = "rbxassetid://1846884089" -- "Ransom 17" (APM Music, free): orchestral sting, first discovery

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
	local suspense = math.clamp(0.15 + hype * 0.04, 0.15, 0.6)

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

	play(WHOOSH, 0.5, 1.2)
	tween(scale, 0.15, { Scale = 1 }, Enum.EasingStyle.Back)

	-- suspense: shake harder and harder, the border warming up to the find's colour
	local started = os.clock()
	local shake = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / suspense
		local amp = 0.02 + t * (0.05 + hype * 0.012)
		cam.CFrame = baseCam * CFrame.Angles((math.random() - 0.5) * amp, (math.random() - 0.5) * amp, (math.random() - 0.5) * amp * 2)
		stroke.Color = Color3.fromRGB(120, 120, 130):Lerp(color, math.clamp(t, 0, 1))
		question.TextSize = 54 + math.sin(os.clock() * 20) * 4 * t
	end)
	local ticks = math.max(1, math.floor(suspense / 0.1))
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
	local multi = label(card, string.format("Value %s", "×" .. (string.gsub(string.format("%.2f", bonus), "%.?0+$", ""))), 14, Color3.fromRGB(120, 235, 140), Enum.Font.GothamBold)
	multi.Position = UDim2.fromOffset(10, 310)
	multi.Size = UDim2.new(1, -20, 0, 22)

	-- a short turn of the bone, then away
	local turnStart = os.clock()
	local turn = RunService.RenderStepped:Connect(function()
		cam.CFrame = CFrame.new(cf.Position) * CFrame.Angles(0, (os.clock() - turnStart) * 0.8, 0) * (CFrame.new(cf.Position):Inverse() * baseCam)
	end)
	task.wait(0.6 + math.min(hype, 8) * 0.05)
	tween(scale, 0.12, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	task.wait(0.13)
	turn:Disconnect()
	card:Destroy()
end

-------------------------------------------------------------------------
-- 1b. FIRST DISCOVERY (first dig of a fossil type): the big, recordable moment
-------------------------------------------------------------------------

local lightPillar: (number, Color3, boolean) -> () -- defined below (rare-find section)

--- Sun rays behind the card, in the rarity colour, slowly turning.
local function sunburst(parent: Instance, color: Color3, count: number): () -> ()
	local rays = {}
	for i = 1, count do
		local ray = Instance.new("Frame")
		ray.Name = "Ray"
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromOffset(46, 1400)
		ray.BackgroundColor3 = color
		ray.BorderSizePixel = 0
		ray.ZIndex = 2
		ray.BackgroundTransparency = 1
		ray.Parent = parent
		local fade = Instance.new("UIGradient")
		fade.Rotation = 90
		fade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
		fade.Parent = ray
		tween(ray, 0.35, { BackgroundTransparency = 0.25 })
		table.insert(rays, { Frame = ray, Base = (i / count) * 180 })
	end
	local started = os.clock()
	local spin = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		for _, r in rays do
			r.Frame.Rotation = r.Base + t * 18
		end
	end)
	return function()
		spin:Disconnect()
		for _, r in rays do r.Frame:Destroy() end
	end
end

local function firstReveal(item: any)
	if not gui then return end
	local rarity = RarityConfig.getRarity(item.Rarity)
	local order = if rarity then rarity.Order else 1
	local rarityColor = if rarity then rarity.Color else Color3.new(1, 1, 1)
	local rainbow = item.Rarity == "Mythic" or VariantConfig.getSkin(item.SkinTier).Animated == true
	local suspense = 1.4 + order * 0.25 -- Common 1.65 s … Mythic 2.9 s

	-- everything sits on a dimmed screen
	local layer = Instance.new("Frame")
	layer.Name = "FirstDiscovery"
	layer.Size = UDim2.fromScale(1, 1)
	layer.BackgroundColor3 = Color3.new(0, 0, 0)
	layer.BackgroundTransparency = 1
	layer.ZIndex = 1
	layer.Parent = gui
	tween(layer, 0.3, { BackgroundTransparency = 0.35 })

	local headline = label(layer, "NEW DISCOVERY!", 30, Color3.fromRGB(255, 225, 120), Enum.Font.FredokaOne)
	headline.AnchorPoint = Vector2.new(0.5, 0.5)
	headline.Position = UDim2.fromScale(0.5, 0.14)
	headline.Size = UDim2.fromOffset(600, 50)
	headline.ZIndex = 4
	headline.TextTransparency = 1
	tween(headline, 0.4, { TextTransparency = 0 })

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.52)
	card.Size = UDim2.fromOffset(380, 420)
	card.BackgroundColor3 = Color3.fromRGB(22, 26, 34)
	card.ZIndex = 3
	card.Parent = layer
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 18)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.fromRGB(120, 120, 130)
	stroke.Parent = card
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = card
	-- never bigger than the screen
	local screenFit = math.min(1, (gui.AbsoluteSize.Y - 40) / 520)

	local view = Instance.new("ViewportFrame")
	view.BackgroundTransparency = 1
	view.Position = UDim2.fromOffset(20, 20)
	view.Size = UDim2.new(1, -40, 0, 250)
	view.ZIndex = 3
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

	local question = label(card, "?", 64, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	question.Position = UDim2.fromOffset(0, 280)
	question.Size = UDim2.new(1, 0, 0, 70)
	question.ZIndex = 4

	play(WHOOSH, 0.6, 0.8)
	tween(scale, 0.3, { Scale = screenFit }, Enum.EasingStyle.Back)

	-- suspense: the fossil trembles harder and harder, the border heats up to the
	-- rarity colour, the pings speed up and climb
	local started = os.clock()
	local shake = RunService.RenderStepped:Connect(function()
		local t = math.clamp((os.clock() - started) / suspense, 0, 1)
		local amp = 0.02 + t * t * (0.12 + order * 0.03)
		cam.CFrame = baseCam * CFrame.Angles((math.random() - 0.5) * amp, (math.random() - 0.5) * amp, (math.random() - 0.5) * amp * 2)
		cam.FieldOfView = 40 - t * 8
		stroke.Color = Color3.fromRGB(120, 120, 130):Lerp(rarityColor, t)
		stroke.Thickness = 4 + t * 4 * (0.5 + 0.5 * math.sin(os.clock() * 30))
		question.TextSize = 64 + math.sin(os.clock() * 26) * 8 * t
		card.Position = UDim2.new(0.5, (math.random() - 0.5) * 10 * t * t, 0.52, (math.random() - 0.5) * 10 * t * t)
	end)
	local elapsed = 0
	local i = 0
	while elapsed < suspense do
		i += 1
		local gap = math.max(0.06, 0.28 * (1 - elapsed / suspense))
		play(PING, 0.3 + 0.3 * (elapsed / suspense), 0.6 + i * 0.07)
		task.wait(gap)
		elapsed = os.clock() - started
	end
	shake:Disconnect()
	cam.CFrame = baseCam
	cam.FieldOfView = 36
	card.Position = UDim2.fromScale(0.5, 0.52)

	-- THE moment: full-screen flash, boom + sting, sun rays, a beam of light from
	-- the player into the sky, the rarity in huge letters
	local flash = Instance.new("Frame")
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.Size = UDim2.fromScale(1, 1)
	flash.ZIndex = 10
	flash.Parent = layer
	tween(flash, 0.7, { BackgroundTransparency = 1 })
	task.delay(0.75, function() flash:Destroy() end)
	play(BOOM, 0.5, 0.75)
	play(STING, 0.7, 1)
	local stopRays = sunburst(layer, rarityColor, 6 + order * 2)
	lightPillar(player.UserId, rarityColor, rainbow)

	VisualUtils.applySkin(model, item.SkinTier)
	question:Destroy()
	scale.Scale = screenFit * 1.18
	tween(scale, 0.35, { Scale = screenFit }, Enum.EasingStyle.Back)
	burstStars(card, rarityColor, 14 + order * 5)
	stroke.Color = rarityColor
	stroke.Thickness = 6

	local big = label(layer, string.upper(tostring(item.Rarity)) .. "!", 64, rarityColor, Enum.Font.FredokaOne)
	big.AnchorPoint = Vector2.new(0.5, 0.5)
	big.Position = UDim2.fromScale(0.5, 0.14)
	big.Size = UDim2.fromOffset(700, 80)
	big.ZIndex = 5
	headline.Text = "FIRST DISCOVERY"
	headline.TextSize = 22
	headline.Position = UDim2.new(0.5, 0, 0.14, -48)
	local bigScale = Instance.new("UIScale")
	bigScale.Scale = 2.2
	bigScale.Parent = big
	tween(bigScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)

	local name = label(card, ItemUtils.getDisplayName(item), 24, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	name.Position = UDim2.fromOffset(10, 276)
	name.Size = UDim2.new(1, -20, 0, 56)
	name.ZIndex = 4
	local tags = label(card, tagsText(item), 16, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	tags.Position = UDim2.fromOffset(10, 334)
	tags.Size = UDim2.new(1, -20, 0, 24)
	tags.ZIndex = 4
	local bonus = VariantConfig.getMultiplier(item)
	local multi = label(card, string.format("Value ×%s", (string.gsub(string.format("%.2f", bonus), "%.?0+$", ""))), 15, Color3.fromRGB(120, 235, 140), Enum.Font.GothamBold)
	multi.Position = UDim2.fromOffset(10, 364)
	multi.Size = UDim2.new(1, -20, 0, 22)
	multi.ZIndex = 4

	-- the bone turns, the big word pulses (rainbow for Mythic / animated skins)
	local turnStart = os.clock()
	local turn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - turnStart
		cam.CFrame = CFrame.new(cf.Position) * CFrame.Angles(0, t * 0.9, 0) * (CFrame.new(cf.Position):Inverse() * baseCam)
		if rainbow then
			local c = Color3.fromHSV((os.clock() * 0.5) % 1, 0.65, 1)
			big.TextColor3 = c
			stroke.Color = c
		end
		big.Rotation = math.sin(t * 3) * 3
	end)
	task.wait(2.4 + order * 0.15)

	tween(scale, 0.18, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	tween(layer, 0.25, { BackgroundTransparency = 1 })
	tween(big, 0.2, { TextTransparency = 1 })
	tween(headline, 0.2, { TextTransparency = 1 })
	task.wait(0.25)
	turn:Disconnect()
	stopRays()
	layer:Destroy()
end

local function pumpReveals()
	if revealing then return end
	revealing = true
	task.spawn(function()
		while #revealQueue > 0 do
			local entry = table.remove(revealQueue, 1)
			local ok, err = pcall(if entry.First then firstReveal else reveal, entry.Item)
			if not ok then warn("[RevealController] reveal failed:", err) end
		end
		revealing = false
	end)
end

-------------------------------------------------------------------------
-- 2. RARE FIND ANNOUNCEMENT
-------------------------------------------------------------------------

--- A column of light over the finder, visible across the map: it slams down from the
--- sky (bright core inside two soft camera-facing glows), shock rings spread on the
--- ground, sparks rise and orbs spiral up around the player; then it thins away.
--- `rainbow` (Prismatic / Mythic) cycles the whole thing through the colours.
local activePillars: { [number]: () -> () } = {}

lightPillar = function(userId: number, color: Color3, rainbow: boolean)
	local finder = Players:GetPlayerByUserId(userId)
	local character = finder and finder.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local previous = activePillars[userId]
	if previous then previous() end

	local HEIGHT, DURATION, FADE = 160, 6, 1.2
	local folder = Instance.new("Folder")
	folder.Name = "RareFindPillar"
	folder.Parent = Workspace

	local function part(name: string, shape: Enum.PartType, size: Vector3, transparency: number): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = shape
		p.Material = Enum.Material.Neon
		p.Color = color
		p.Size = size
		p.Transparency = transparency
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = folder
		return p
	end

	local feet = root.Size.Y / 2 + 2.5
	local anchor = part("Anchor", Enum.PartType.Block, Vector3.new(1, 1, 1), 1)
	anchor.CFrame = CFrame.new(root.Position - Vector3.new(0, feet, 0))
	local function attach(y: number): Attachment
		local a = Instance.new("Attachment")
		a.Position = Vector3.new(0, y, 0)
		a.Parent = anchor
		return a
	end
	local bottom, top = attach(0), attach(HEIGHT)

	local function glow(width: number, alpha: number): Beam
		local b = Instance.new("Beam")
		b.Attachment0 = bottom
		b.Attachment1 = top
		b.FaceCamera = true
		b.LightEmission = 1
		b.LightInfluence = 0
		b.Segments = 20
		b.Width0 = 0
		b.Width1 = 0
		b.Color = ColorSequence.new(color)
		b.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, alpha),
			NumberSequenceKeypoint.new(0.45, alpha + (1 - alpha) * 0.3),
			NumberSequenceKeypoint.new(1, 1),
		})
		b.Parent = anchor
		return b
	end
	local inner, outer = glow(5, 0.35), glow(11, 0.72)

	local core = part("Core", Enum.PartType.Cylinder, Vector3.new(HEIGHT, 0.1, 0.1), 0.15)
	core.Color = color:Lerp(Color3.new(1, 1, 1), 0.65)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 45
	light.Brightness = 0
	light.Parent = anchor

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.3))
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) })
	sparks.Lifetime = NumberRange.new(1.2, 2.2)
	sparks.Speed = NumberRange.new(7, 14)
	sparks.SpreadAngle = Vector2.new(14, 14)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Rate = 45
	sparks.Parent = bottom

	-- three orbs with trails, spiralling up
	local orbs = {}
	for i = 1, 3 do
		local orb = part("Orb", Enum.PartType.Ball, Vector3.new(0.6, 0.6, 0.6), 0)
		orb.CFrame = anchor.CFrame
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Position, a1.Position = Vector3.new(0, 0.3, 0), Vector3.new(0, -0.3, 0)
		a0.Parent, a1.Parent = orb, orb
		local trail = Instance.new("Trail")
		trail.Attachment0, trail.Attachment1 = a0, a1
		trail.Color = ColorSequence.new(color)
		trail.LightEmission = 1
		trail.Lifetime = 0.45
		trail.Transparency = NumberSequence.new(0.1, 1)
		trail.Parent = orb
		orbs[i] = { Part = orb, Trail = trail }
	end

	-- shock rings on the ground
	local function ring()
		if not folder.Parent then return end
		local r = part("Ring", Enum.PartType.Cylinder, Vector3.new(0.15, 2, 2), 0.3)
		r.Color = core.Color:Lerp(anchor.Color, 0.6)
		r.CFrame = CFrame.new(anchor.Position + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		tween(r, 0.8, { Size = Vector3.new(0.15, 26, 26), Transparency = 1 }, Enum.EasingStyle.Quart)
		task.delay(0.85, function() r:Destroy() end)
	end

	local started = os.clock()
	local follow: RBXScriptConnection
	local function stop()
		activePillars[userId] = nil
		follow:Disconnect()
		folder:Destroy()
	end
	follow = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= DURATION + FADE then
			stop()
			return
		end
		if root.Parent then
			anchor.CFrame = CFrame.new(root.Position - Vector3.new(0, feet, 0))
		end
		if rainbow then
			local c = Color3.fromHSV((os.clock() * 0.4) % 1, 0.7, 1)
			anchor.Color = c
			core.Color = c:Lerp(Color3.new(1, 1, 1), 0.55)
			inner.Color, outer.Color = ColorSequence.new(c), ColorSequence.new(c)
			light.Color = c
			sparks.Color = ColorSequence.new(c)
			for i, orb in orbs do
				local own = Color3.fromHSV((os.clock() * 0.4 + i / 3) % 1, 0.75, 1)
				orb.Part.Color = own
				orb.Trail.Color = ColorSequence.new(own)
			end
		end

		-- 0 -> 1 as it arrives, back to 0 as it leaves
		local open = math.min(1, t / 0.35)
		local close = math.clamp((DURATION + FADE - t) / FADE, 0, 1)
		local strength = (1 - (1 - open) ^ 3) * close
		local pulse = 1 + math.sin(t * 7) * 0.1
		local burst = 1 + math.max(0, 1 - t / 0.6) * 1.2 -- a fat first hit

		inner.Width0, inner.Width1 = 4.5 * strength * pulse * burst, 3 * strength * pulse
		outer.Width0, outer.Width1 = 12 * strength * burst, 8 * strength
		local thick = math.max(0.05, 1.3 * strength * pulse * burst)
		local drop = HEIGHT * (1 - open) -- the core falls from the sky
		core.Size = Vector3.new(HEIGHT, thick, thick)
		core.CFrame = anchor.CFrame * CFrame.new(0, HEIGHT / 2 + drop, 0) * CFrame.Angles(0, 0, math.pi / 2)
		core.Transparency = 1 - 0.85 * close
		light.Brightness = 5 * strength
		sparks.Enabled = t < DURATION

		for i, orb in orbs do
			local phase = (t * 0.55 + i / 3) % 1
			local angle = t * 3.2 + i * math.pi * 2 / 3
			local radius = 3.6 - phase * 1.6
			orb.Part.Position = anchor.Position + Vector3.new(math.cos(angle) * radius, 0.3 + phase * 11, math.sin(angle) * radius)
			orb.Part.Transparency = 1 - close * math.min(1, (1 - phase) * 3)
		end
	end)
	activePillars[userId] = stop
	anchor.Color = color
	for _, delay in { 0.3, 0.7, 1.1, 3 } do
		task.delay(delay, ring)
	end
end
local function banner(data: any)
	if not gui then return end
	local item = { SizeTier = data.SizeTier, SkinTier = data.SkinTier, Rarity = data.Rarity }
	local first = data.Source == "FirstDiscovery"
	local rarityInfo = RarityConfig.getRarity(data.Rarity)
	-- a first discovery is about the rarity: its colour, rainbow for Mythic
	local color = if first and rarityInfo then rarityInfo.Color else mainColor(item)
	local rainbow = VariantConfig.getSkin(data.SkinTier).Animated or (first and data.Rarity == "Mythic")
	local icon = if first then "🦴" elseif rainbow then "🌈" elseif data.Source == "Merge" then "🧬" else "🦖"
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

	local message = if first
		then string.format('%s <b>%s</b> found a <font color="#%s"><b>%s</b></font> fossil for the first time: <b>%s</b>!',
			icon, if mine then "You" else tostring(data.PlayerName), color:ToHex(), string.upper(tostring(data.Rarity)), tostring(data.ItemName))
		else string.format('%s <b>%s</b> %s <font color="#%s"><b>%s</b></font>!',
			icon, if mine then "You" else tostring(data.PlayerName), verb, color:ToHex(), string.upper(tostring(data.ItemName)))
	local text = label(frame, message, 18, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	text.Size = UDim2.new(1, -24, 1, 0)
	text.Position = UDim2.fromOffset(12, 0)

	play(PING, 0.7, 1.8)
	task.delay(0.12, play, PING, 0.6, 2.2)
	-- the finder's own first-discovery reveal already lit the pillar
	if not (first and mine) then
		lightPillar(data.UserId, color, rainbow)
	end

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
			-- my own first discovery: don't spoil the reveal, show the banner after it
			if data.Source == "FirstDiscovery" and data.UserId == player.UserId then
				task.wait(0.2)
				while revealing do task.wait(0.1) end
			end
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
				table.insert(revealQueue, { Item = result.FossilItem, First = result.FirstDiscovery == true })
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
