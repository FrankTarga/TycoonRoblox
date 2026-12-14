--!strict
--[[
	MergeController
	The Merge Station (Fusão / Evolução) in the central hub, client side:

	  Window ("Open Merge" prompt, E):
	    - left: the player's dinosaurs grouped by species + size + skin, with a count
	      badge, a species filter and an "Only 3+" toggle; clicking a row puts one of
	      them in the next slot (another species starts over);
	    - right: 3 slots -> the best possible result, the chance of every size and skin
	      (MergeConfig.getOdds), the income range and the fee;
	    - Evolve Size / Evolve Skin, "Auto-Select 3", "MERGE (3 -> 1)";
	    - while the player's merge runs: its countdown; when ready: "COLLECT DINOSAUR".
	    Closes beyond MergeConfig.CloseDistance (18 studs) from the station.
	  In the world, only for this player: a progress bar and seconds above the station,
	  a yellow "!" when the merge is ready, and holograms of the 3 merging dinosaurs
	  turning inside the capsule.

	The server (MergeService) validates everything; this only previews with the same
	formulas (MergeConfig, ItemUtils).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local DinoModels = require(ReplicatedStorage.Modules.DinoModels)
local VisualUtils = require(ReplicatedStorage.Modules.VisualUtils)
local MergeConfig = require(ReplicatedStorage.Configurations.MergeConfig)
local VariantConfig = require(ReplicatedStorage.Configurations.VariantConfig)
local DinosaurConfig = require(ReplicatedStorage.Configurations.DinosaurConfig)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local MergeController = {}

local OPEN_PROMPT_NAME = "MergeOpenPrompt"
local WIDTH, HEIGHT = 840, 520
local LIST_WIDTH = 290
local GLOW = Color3.fromRGB(80, 255, 200)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local HUDController = nil

-- UI
local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local filterButton: TextButton? = nil
local onlyThreeButton: TextButton? = nil
local slotViews: { ViewportFrame } = {}
local slotLabels: { TextLabel } = {}
local resultView: ViewportFrame? = nil
local resultName: TextLabel? = nil
local incomeLabel: TextLabel? = nil
local feeLabel: TextLabel? = nil
local sizeOddsLabel: TextLabel? = nil
local skinOddsLabel: TextLabel? = nil
local sizeButton: TextButton? = nil
local skinButton: TextButton? = nil
local autoButton: TextButton? = nil
local fuseButton: TextButton? = nil
local statusLabel: TextLabel? = nil
local arrow: TextLabel? = nil

-- Selection
local selected: { string } = {}
local mode = "Size"
local speciesFilter: string? = nil -- nil = every species
local onlyThree = false
local busy = false
local openPart: BasePart? = nil

-- The player's merge (from MergeStateUpdated)
local mergeState: any = { State = "Idle" }
local endsAt = 0 -- os.clock() when the running merge ends

-- World feedback
local billboard: BillboardGui? = nil
local barFill: Frame? = nil
local barText: TextLabel? = nil
local bang: TextLabel? = nil
local holograms: { Model } = {}
local hologramKey = ""

-------------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------------

local function remoteFunction(name: string): RemoteFunction?
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	return if folder then folder:FindFirstChild(name) :: RemoteFunction? else nil
end

local function mult(n: number): string
	return "×" .. (string.gsub(string.format("%.2f", n), "%.?0+$", ""))
end

local function station(): Instance?
	for _, s in CollectionService:GetTagged(MergeConfig.Tag) do
		if s:IsDescendantOf(Workspace) then
			return s
		end
	end
	return nil
end

--- A preview of a dinosaur in a ViewportFrame (with its skin's finish).
local function setPreview(viewport: ViewportFrame, dinoId: string?, skinTier: string?, ghost: boolean?)
	viewport:ClearAllChildren()
	if not dinoId then return end
	local model = DinoModels.clone(dinoId, 6)
	if not model then return end
	VisualUtils.applySkin(model, skinTier)
	if ghost then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then d.Transparency = math.max(d.Transparency, 0.6) end
		end
	end
	model:PivotTo(CFrame.new())
	model.Parent = viewport
	local cf, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	camera.CFrame = CFrame.lookAt(cf.Position + Vector3.new(-0.75, 0.45, -1).Unit * reach * 1.55, cf.Position)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	viewport.Ambient = Color3.fromRGB(170, 170, 170)
	viewport.LightDirection = Vector3.new(-1, -1.5, -0.6)
end

type Group = { Key: string, Items: { Types.ItemData }, Sample: Types.ItemData }

--- The player's dinosaurs grouped by species + size + skin, best income first.
local function getGroups(): { Group }
	local byKey: { [string]: Group } = {}
	local order: { Group } = {}
	for _, item in (if InventoryController then InventoryController.getDinosaurs() else {}) do
		local key = MergeConfig.groupKey(item)
		local group = byKey[key]
		if not group then
			group = { Key = key, Items = {}, Sample = item }
			byKey[key] = group
			table.insert(order, group)
		end
		table.insert(group.Items, item)
	end
	table.sort(order, function(a, b)
		local ia, ib = ItemUtils.getDinosaurIncomePerSecond(a.Sample), ItemUtils.getDinosaurIncomePerSecond(b.Sample)
		if ia ~= ib then return ia > ib end
		return a.Key < b.Key
	end)
	return order
end

--- The selected items still in the inventory (drops the rest).
local function selectedItems(): { Types.ItemData }
	local items = {}
	local keep = {}
	for _, uid in selected do
		local item = InventoryController and InventoryController.getItem(uid)
		if item and item.ItemType == "Dinosaur" then
			table.insert(items, item)
			table.insert(keep, uid)
		end
	end
	selected = keep
	return items
end

local function notify(text: string, ok: boolean)
	if HUDController then
		HUDController.notify(text, if ok then UIKit.Colors.Money else UIKit.Colors.Danger)
	end
end

-------------------------------------------------------------------------
-- RENDERING
-------------------------------------------------------------------------

local render: () -> ()

local function selectedSpecies(): string?
	local items = selectedItems()
	return if items[1] then items[1].DinosaurID else nil
end

--- Puts one dinosaur of the row in the next slot (another species starts over; with
--- the slots full it replaces the last one).
local function pickFromGroup(group: Group)
	if selectedSpecies() ~= group.Sample.DinosaurID then
		selected = {}
	end
	for _, item in group.Items do
		if not table.find(selected, item.ItemUID) then
			local slot = math.min(#selected + 1, MergeConfig.InputCount)
			selected[slot] = item.ItemUID
			break
		end
	end
	render()
end

local function renderList()
	if not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local picked: { [string]: number } = {}
	for _, item in selectedItems() do
		local key = MergeConfig.groupKey(item)
		picked[key] = (picked[key] or 0) + 1
	end
	local groups = getGroups()
	local ofSpecies: { [string]: number } = {}
	for _, group in groups do
		local id = group.Sample.DinosaurID
		ofSpecies[id] = (ofSpecies[id] or 0) + #group.Items
	end

	local shown = 0
	for i, group in groups do
		local sample = group.Sample
		if speciesFilter and sample.DinosaurID ~= speciesFilter then continue end
		if onlyThree and ofSpecies[sample.DinosaurID] < MergeConfig.InputCount then continue end
		shown += 1

		local row = Instance.new("TextButton")
		row.Name = group.Key
		row.LayoutOrder = i
		row.AutoButtonColor = true
		row.Text = ""
		row.Size = UDim2.new(1, -8, 0, 50)
		row.BackgroundColor3 = if picked[group.Key] then UIKit.Colors.CardHighlight else UIKit.Colors.Card
		row.BorderSizePixel = 0
		row.Parent = list
		UIKit.corner(row, 8)

		local stripe = Instance.new("Frame")
		stripe.Position = UDim2.fromOffset(6, 7)
		stripe.Size = UDim2.new(0, 5, 1, -14)
		stripe.BorderSizePixel = 0
		stripe.BackgroundColor3 = ItemUtils.getRarityColor(sample)
		stripe.Parent = row
		UIKit.corner(stripe, 3)

		local name = UIKit.label(row, ItemUtils.getBaseName(sample), 13, UIKit.Colors.Text, Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(18, 5)
		name.Size = UDim2.new(1, -70, 0, 18)

		local size = VariantConfig.getSize(sample.SizeTier)
		local skin = VariantConfig.getSkin(sample.SkinTier)
		local tags = UIKit.label(row, "", 11, UIKit.Colors.SubText, Enum.Font.GothamMedium)
		tags.RichText = true
		tags.Text = string.format('<font color="#%s">%s</font> · <font color="#%s">%s</font> · %s',
			size.Color:ToHex(), size.DisplayName, skin.Color:ToHex(), skin.DisplayName,
			ItemUtils.formatIncomePerSecond(ItemUtils.getDinosaurIncomePerSecond(sample)))
		tags.Position = UDim2.fromOffset(18, 25)
		tags.Size = UDim2.new(1, -70, 0, 18)

		local count = if picked[group.Key] then string.format("%d/%d", picked[group.Key], #group.Items) else "x" .. #group.Items
		local badge = UIKit.label(row, count, 15, Color3.new(1, 1, 1), Enum.Font.FredokaOne)
		badge.TextXAlignment = Enum.TextXAlignment.Center
		badge.BackgroundTransparency = 0
		badge.BackgroundColor3 = if ofSpecies[sample.DinosaurID] >= MergeConfig.InputCount then UIKit.Colors.Buy else UIKit.Colors.Disabled
		badge.AnchorPoint = Vector2.new(1, 0.5)
		badge.Position = UDim2.new(1, -8, 0.5, 0)
		badge.Size = UDim2.fromOffset(44, 28)
		UIKit.corner(badge, 6)

		row.Activated:Connect(function()
			pickFromGroup(group)
		end)
	end
	if emptyLabel then
		emptyLabel.Visible = shown == 0
	end
end

--- "Size:  Large 33%  ·  Giant 67%", each tier in its colour.
local function oddsLine(title: string, chances: { any }, get: (string) -> any): string
	local parts = {}
	for _, entry in chances do
		local info = get(entry.Tier)
		table.insert(parts, string.format('<font color="#%s">%s %.0f%%</font>', info.Color:ToHex(), info.DisplayName, entry.Chance * 100))
	end
	return title .. ":  " .. table.concat(parts, "  ·  ")
end

local function processingText(): string
	return string.format("Merging 3 %s… %ds", tostring(mergeState.DinosaurName or "dinosaurs"),
		math.max(0, math.ceil(endsAt - os.clock())))
end

local function renderSlots()
	local items = selectedItems()
	local sample = items[1]
	for i = 1, MergeConfig.InputCount do
		local item = items[i]
		local view = slotViews[i]
		if view then
			setPreview(view, if item then item.DinosaurID else nil, if item then item.SkinTier else nil)
		end
		if slotLabels[i] then
			slotLabels[i].Text = if item then ItemUtils.getDisplayName(item) else ("Slot " .. i)
		end
	end

	-- Mode buttons: an axis whose best dinosaur is already at the top cannot be chosen
	local canSize, canSkin = true, true
	for _, item in items do
		canSize = canSize and MergeConfig.nextSize(item.SizeTier) ~= nil
		canSkin = canSkin and MergeConfig.nextSkin(item.SkinTier) ~= nil
	end
	if mode == "Size" and not canSize and canSkin then mode = "Skin" end
	if mode == "Skin" and not canSkin and canSize then mode = "Size" end
	if sizeButton then
		UIKit.setButton(sizeButton, "Evolve Size", if mode == "Size" then UIKit.Colors.Equip elseif canSize then UIKit.Colors.Card else UIKit.Colors.Disabled, canSize)
	end
	if skinButton then
		UIKit.setButton(skinButton, "Evolve Skin", if mode == "Skin" then UIKit.Colors.Equip elseif canSkin then UIKit.Colors.Card else UIKit.Colors.Disabled, canSkin)
	end

	-- Result: the chance of every size and skin, the best one as the preview
	local ready = #items == MergeConfig.InputCount
	local odds, reason = nil, nil
	if ready then
		odds, reason = MergeConfig.getOdds(items, mode)
	end
	local fee = 0
	if odds and sample then
		local low, high = table.clone(sample) :: any, table.clone(sample) :: any
		low.SizeTier, low.SkinTier = odds.Size[1].Tier, odds.Skin[1].Tier
		high.SizeTier, high.SkinTier = odds.Size[#odds.Size].Tier, odds.Skin[#odds.Skin].Tier
		if resultView then setPreview(resultView, high.DinosaurID, high.SkinTier) end
		if resultName then resultName.Text = ItemUtils.getBaseName(sample) end
		if sizeOddsLabel then sizeOddsLabel.Text = oddsLine("Size", odds.Size, VariantConfig.getSize) end
		if skinOddsLabel then skinOddsLabel.Text = oddsLine("Skin", odds.Skin, VariantConfig.getSkin) end
		if incomeLabel then
			local worst = ItemUtils.getDinosaurIncomePerSecond(low)
			local top = ItemUtils.getDinosaurIncomePerSecond(high)
			incomeLabel.Text = if top > worst
				then string.format("Income: %s to %s", ItemUtils.formatIncomePerSecond(worst), ItemUtils.formatIncomePerSecond(top))
				else "Income: " .. ItemUtils.formatIncomePerSecond(top)
		end
		if MergeConfig.FeeEnabled then
			local price = 0
			for _, item in items do price = math.max(price, ItemUtils.getDinosaurSellPrice(item)) end
			fee = math.floor(price * MergeConfig.FeeShare)
		end
	else
		if resultView then resultView:ClearAllChildren() end
		if resultName then
			resultName.Text = reason or "Pick 3 dinosaurs of the same species"
		end
		if sizeOddsLabel then sizeOddsLabel.Text = "" end
		if skinOddsLabel then skinOddsLabel.Text = "" end
		if incomeLabel then incomeLabel.Text = "" end
	end
	if feeLabel then
		feeLabel.Text = if fee > 0 then string.format("Fee: $%d · %ds", fee, MergeConfig.getProcessingTime(sample.DinosaurID)) else ""
		feeLabel.TextColor3 = if PlayerState.Money >= fee then UIKit.Colors.SubText else UIKit.Colors.Danger
	end

	-- Main button / status
	local state = mergeState.State
	if statusLabel then
		if state == "Processing" then
			statusLabel.Text = processingText()
		elseif state == "OutputReady" then
			statusLabel.Text = string.format("Ready: %s!", tostring(mergeState.Result and mergeState.Result.Name or ""))
		else
			statusLabel.Text = if #items > 0 and #items < MergeConfig.InputCount
				then string.format("%d more %s needed", MergeConfig.InputCount - #items, ItemUtils.getBaseName(sample))
				else ""
		end
	end
	if fuseButton then
		if state == "OutputReady" then
			UIKit.setButton(fuseButton, "COLLECT DINOSAUR", UIKit.Colors.Gold, not busy)
		elseif state == "Processing" then
			UIKit.setButton(fuseButton, "MERGING...", UIKit.Colors.Disabled, false)
		else
			local can = odds ~= nil and PlayerState.Money >= fee and not busy
			UIKit.setButton(fuseButton, "MERGE (3 → 1)", if can then UIKit.Colors.Buy else UIKit.Colors.Disabled, can)
		end
	end
end

render = function()
	if not window or not window.Gui.Enabled then return end
	renderList()
	renderSlots()
	window.HeaderRight.Text = "$" .. PlayerState.Money
	if filterButton then
		local dino = speciesFilter and DinosaurConfig.getDinosaur(speciesFilter)
		filterButton.Text = "Species: " .. (if dino then dino.Name else "All")
	end
	if onlyThreeButton then
		UIKit.setButton(onlyThreeButton, "Only 3+", if onlyThree then UIKit.Colors.Equip else UIKit.Colors.Card, true)
	end
end

-------------------------------------------------------------------------
-- ACTIONS
-------------------------------------------------------------------------

local function applyState(state: any)
	if typeof(state) ~= "table" then return end
	mergeState = state
	endsAt = os.clock() + (tonumber(state.Remaining) or 0)
end

local function invoke(name: string, ...: any): any
	local remote = remoteFunction(name)
	if not remote or busy then return nil end
	busy = true
	local args = table.pack(...)
	local ok, result = pcall(function()
		return remote:InvokeServer(table.unpack(args, 1, args.n))
	end)
	busy = false
	if not ok or typeof(result) ~= "table" then
		notify("The Merge Machine is busy, try again.", false)
		return nil
	end
	PlayerState.apply(result)
	applyState(result.State)
	return result
end

--- 3 identical dinosaurs if there are any; else the 3 weakest of a species, so the
--- best ones are never spent without being picked by hand.
local function autoSelect()
	local groups = getGroups()
	local function allowed(group: Group): boolean
		return speciesFilter == nil or group.Sample.DinosaurID == speciesFilter
	end
	for _, group in groups do
		if allowed(group) and #group.Items >= MergeConfig.InputCount and not MergeConfig.isMaxed(group.Sample) then
			selected = {}
			for i = 1, MergeConfig.InputCount do selected[i] = group.Items[i].ItemUID end
			render()
			return
		end
	end
	local bySpecies: { [string]: { string } } = {}
	for i = #groups, 1, -1 do -- weakest rows first
		local group = groups[i]
		if not allowed(group) or MergeConfig.isMaxed(group.Sample) then continue end
		local id = group.Sample.DinosaurID
		bySpecies[id] = bySpecies[id] or {}
		for _, item in group.Items do
			table.insert(bySpecies[id], item.ItemUID)
			if #bySpecies[id] == MergeConfig.InputCount then
				selected = bySpecies[id]
				render()
				return
			end
		end
	end
	notify("You need 3 dinosaurs of the same species.", false)
end

local function fuseOrCollect()
	if mergeState.State == "OutputReady" then
		local result = invoke("CollectMerge")
		if result then notify(result.Message, result.Success) end
	elseif mergeState.State == "Idle" or mergeState.State == nil then
		local uids = table.clone(selected)
		if #uids ~= MergeConfig.InputCount then return end
		local result = invoke("StartMerge", uids, mode)
		if result then
			notify(result.Message, result.Success)
			if result.Success then selected = {} end
		end
	end
	render()
end

-------------------------------------------------------------------------
-- WINDOW
-------------------------------------------------------------------------

local function slotBox(parent: Instance, x: number, y: number, size: number, title: string): (ViewportFrame, TextLabel)
	local box = Instance.new("Frame")
	box.Position = UDim2.fromOffset(x, y)
	box.Size = UDim2.fromOffset(size, size)
	box.BackgroundColor3 = UIKit.Colors.Card
	box.BorderSizePixel = 0
	box.Parent = parent
	UIKit.corner(box, 10)
	UIKit.stroke(box, GLOW, 1.5)
	local view = Instance.new("ViewportFrame")
	view.BackgroundTransparency = 1
	view.Size = UDim2.fromScale(1, 1)
	view.Parent = box
	local label = UIKit.label(parent, title, 11, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Position = UDim2.fromOffset(x - 10, y + size + 2)
	label.Size = UDim2.fromOffset(size + 20, 16)
	return view, label
end

local function build()
	local w = UIKit.window(playerGui, "MergeGui", "MERGE / EVOLVE", WIDTH, HEIGHT)
	window = w

	-- Left: grouped dinosaurs
	local left = Instance.new("Frame")
	left.BackgroundTransparency = 1
	left.Size = UDim2.new(0, LIST_WIDTH, 1, 0)
	left.Parent = w.Body

	local filter = UIKit.button(left, "Species: All", UIKit.Colors.Card)
	filter.Size = UDim2.new(1, -78, 0, 30)
	filter.Activated:Connect(function()
		-- cycles: all → each species → all
		local ids = {}
		for id in DinosaurConfig.Dinosaurs do table.insert(ids, id) end
		table.sort(ids)
		local index = if speciesFilter then table.find(ids, speciesFilter) else 0
		speciesFilter = ids[(index or 0) + 1]
		render()
	end)
	filterButton = filter

	local three = UIKit.button(left, "Only 3+", UIKit.Colors.Card)
	three.Position = UDim2.new(1, -72, 0, 0)
	three.Size = UDim2.fromOffset(64, 30)
	three.Activated:Connect(function()
		onlyThree = not onlyThree
		render()
	end)
	onlyThreeButton = three

	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 38)
	scroll.Size = UDim2.new(1, 0, 1, -38)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = left
	list = scroll
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local empty = UIKit.label(left, "No dinosaurs here. Hatch eggs in your cage!", 12, UIKit.Colors.SubText)
	empty.TextWrapped = true
	empty.TextTruncate = Enum.TextTruncate.None
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.Position = UDim2.fromOffset(10, 120)
	empty.Size = UDim2.new(1, -20, 0, 40)
	emptyLabel = empty

	-- Right: slots → result
	local right = Instance.new("Frame")
	right.BackgroundTransparency = 1
	right.Position = UDim2.fromOffset(LIST_WIDTH + 16, 0)
	right.Size = UDim2.new(1, -(LIST_WIDTH + 16), 1, 0)
	right.Parent = w.Body

	local tip = UIKit.label(right, "3 of a species become 1. 3 identical = sure next tier.", 12, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 18)

	local slot = 92
	for i = 1, MergeConfig.InputCount do
		local x = (i - 1) * (slot + 22)
		local view, label = slotBox(right, x, 30, slot, "Slot " .. i)
		slotViews[i] = view
		slotLabels[i] = label
		local clear = Instance.new("TextButton")
		clear.BackgroundTransparency = 1
		clear.Text = ""
		clear.Size = UDim2.fromScale(1, 1)
		clear.Parent = view.Parent
		clear.Activated:Connect(function()
			if selected[i] then
				table.remove(selected, i)
				render()
			end
		end)
		if i < MergeConfig.InputCount then
			local plus = UIKit.label(right, "+", 22, GLOW, Enum.Font.FredokaOne)
			plus.TextXAlignment = Enum.TextXAlignment.Center
			plus.Position = UDim2.fromOffset(x + slot, 30 + slot / 2 - 14)
			plus.Size = UDim2.fromOffset(22, 28)
		end
	end

	local arrowLabel = UIKit.label(right, "➜", 34, GLOW, Enum.Font.GothamBold)
	arrowLabel.TextXAlignment = Enum.TextXAlignment.Center
	arrowLabel.Position = UDim2.fromOffset(3 * (slot + 22) - 18, 30 + slot / 2 - 20)
	arrowLabel.Size = UDim2.fromOffset(40, 40)
	arrow = arrowLabel
	local sway = TweenService:Create(arrowLabel, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Position = arrowLabel.Position + UDim2.fromOffset(8, 0) })
	sway:Play()

	local resultSize = 120
	local rView = slotBox(right, 3 * (slot + 22) + 28, 16, resultSize, "Best result")
	resultView = rView

	local rName = UIKit.label(right, "", 16, UIKit.Colors.Gold, Enum.Font.FredokaOne)
	rName.TextXAlignment = Enum.TextXAlignment.Center
	rName.Position = UDim2.fromOffset(0, 158)
	rName.Size = UDim2.new(1, 0, 0, 22)
	resultName = rName

	local function line(y: number, height: number, textSize: number, color: Color3, font: Enum.Font): TextLabel
		local label = UIKit.label(right, "", textSize, color, font)
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.Position = UDim2.fromOffset(0, y)
		label.Size = UDim2.new(1, 0, 0, height)
		return label
	end
	local sizeOdds = line(182, 20, 13, UIKit.Colors.Text, Enum.Font.GothamBold)
	sizeOdds.RichText = true
	sizeOddsLabel = sizeOdds
	local skinOdds = line(202, 20, 13, UIKit.Colors.Text, Enum.Font.GothamBold)
	skinOdds.RichText = true
	skinOddsLabel = skinOdds
	incomeLabel = line(224, 20, 15, UIKit.Colors.Money, Enum.Font.GothamBold)
	feeLabel = line(244, 18, 12, UIKit.Colors.SubText, Enum.Font.GothamMedium)

	local sizeB = UIKit.button(right, "Evolve Size", UIKit.Colors.Equip)
	sizeB.TextSize = 15
	sizeB.Position = UDim2.fromOffset(0, 268)
	sizeB.Size = UDim2.new(0.5, -6, 0, 40)
	sizeB.Activated:Connect(function()
		if sizeB.Active then mode = "Size"; render() end
	end)
	sizeButton = sizeB

	local skinB = UIKit.button(right, "Evolve Skin", UIKit.Colors.Card)
	skinB.TextSize = 15
	skinB.Position = UDim2.new(0.5, 6, 0, 268)
	skinB.Size = UDim2.new(0.5, -6, 0, 40)
	skinB.Activated:Connect(function()
		if skinB.Active then mode = "Skin"; render() end
	end)
	skinButton = skinB

	local auto = UIKit.button(right, "Auto-Select 3", UIKit.Colors.Card)
	auto.TextSize = 14
	auto.Position = UDim2.fromOffset(0, 314)
	auto.Size = UDim2.new(1, 0, 0, 34)
	auto.Activated:Connect(autoSelect)
	autoButton = auto

	local status = UIKit.label(right, "", 13, UIKit.Colors.Gold, Enum.Font.GothamBold)
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.Position = UDim2.fromOffset(0, 354)
	status.Size = UDim2.new(1, 0, 0, 20)
	statusLabel = status

	local fuse = UIKit.button(right, "MERGE (3 → 1)", UIKit.Colors.Buy)
	fuse.Font = Enum.Font.FredokaOne
	fuse.TextSize = 22
	fuse.Position = UDim2.new(0, 0, 1, -56)
	fuse.Size = UDim2.new(1, 0, 0, 52)
	fuse.Activated:Connect(function()
		if fuse.Active then fuseOrCollect() end
	end)
	fuseButton = fuse

	w.Close.Activated:Connect(function()
		MergeController.close()
	end)
end

function MergeController.close()
	if window then window.Gui.Enabled = false end
	openPart = nil
end

function MergeController.open(part: BasePart)
	if not window then return end
	openPart = part
	window.Gui.Enabled = true
	local result = invoke("GetMergeState")
	if result then applyState(result.State) end
	render()
	task.spawn(function()
		while openPart == part and window and window.Gui.Enabled do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not root or (root.Position - part.Position).Magnitude > MergeConfig.CloseDistance then
				MergeController.close()
				break
			end
			task.wait(0.3)
		end
	end)
end

-------------------------------------------------------------------------
-- WORLD FEEDBACK (this player only)
-------------------------------------------------------------------------

local function anchorPart(): BasePart?
	local s = station()
	if not s then return nil end
	local anchor = s:FindFirstChild("HologramAnchor", true)
	if anchor and anchor:IsA("BasePart") then return anchor end
	return if s:IsA("Model") then s.PrimaryPart else (if s:IsA("BasePart") then s else nil)
end

local function buildBillboard(anchor: BasePart)
	local gui = Instance.new("BillboardGui")
	gui.Name = "MergeStatus"
	gui.Adornee = anchor
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(180, 70)
	gui.StudsOffset = Vector3.new(0, 11, 0)
	gui.MaxDistance = 120
	gui.ResetOnSpawn = false
	gui.Parent = playerGui

	local bg = Instance.new("Frame")
	bg.AnchorPoint = Vector2.new(0.5, 1)
	bg.Position = UDim2.fromScale(0.5, 1)
	bg.Size = UDim2.new(1, 0, 0, 24)
	bg.BackgroundColor3 = Color3.fromRGB(20, 24, 30)
	bg.BorderSizePixel = 0
	bg.Parent = gui
	UIKit.corner(bg, 8)
	UIKit.stroke(bg, GLOW, 1.5)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = GLOW
	fill.BorderSizePixel = 0
	fill.Parent = bg
	UIKit.corner(fill, 8)
	local text = UIKit.label(bg, "", 14, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.Size = UDim2.fromScale(1, 1)
	text.ZIndex = 2
	local exclaim = UIKit.label(gui, "!", 48, Color3.fromRGB(255, 220, 40), Enum.Font.FredokaOne)
	exclaim.TextXAlignment = Enum.TextXAlignment.Center
	exclaim.Size = UDim2.fromScale(1, 1)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Parent = exclaim

	billboard = gui
	barFill = fill
	barText = text
	bang = exclaim
end

local function clearHolograms()
	for _, m in holograms do m:Destroy() end
	holograms = {}
	hologramKey = ""
end

local function makeHolograms(anchor: BasePart)
	clearHolograms()
	local id = mergeState.DinosaurID
	if not id then return end
	for _ = 1, MergeConfig.InputCount do
		local model = DinoModels.clone(id, 2.2)
		if model then
			VisualUtils.applySkin(model, mergeState.InputSkinTier)
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") then
					d.Material = Enum.Material.ForceField
					d.Transparency = 0.15
				elseif d:IsA("ParticleEmitter") or d:IsA("Light") then
					d:Destroy()
				end
			end
			model.Name = "MergeHologram"
			model.Parent = Workspace
			table.insert(holograms, model)
		end
	end
	hologramKey = tostring(id) .. tostring(mergeState.InputSkinTier)
end

local function updateWorld()
	local anchor = anchorPart()
	if not anchor then return end
	if not billboard or billboard.Adornee ~= anchor then
		if billboard then billboard:Destroy() end
		buildBillboard(anchor)
	end
	local state = mergeState.State
	local processing = state == "Processing"
	local ready = state == "OutputReady"
	if billboard and barFill and barText and bang then
		billboard.Enabled = processing or ready
		barFill.Parent.Visible = processing
		bang.Visible = ready
		if processing then
			local total = math.max(1, tonumber(mergeState.ProcessingTime) or 1)
			local left = math.max(0, endsAt - os.clock())
			barFill.Size = UDim2.fromScale(math.clamp(1 - left / total, 0, 1), 1)
			barText.Text = string.format("Merge: %ds", math.ceil(left))
		elseif ready then
			bang.Position = UDim2.fromOffset(0, math.sin(os.clock() * 4) * 4)
		end
	end

	-- holograms turning in the capsule while this player's merge runs
	if processing then
		local key = tostring(mergeState.DinosaurID) .. tostring(mergeState.InputSkinTier)
		if key ~= hologramKey then makeHolograms(anchor) end
		local t = os.clock()
		for i, model in holograms do
			local angle = t * 1.2 + (i - 1) * (2 * math.pi / #holograms)
			local offset = Vector3.new(math.cos(angle) * 1.6, math.sin(t * 2 + i) * 0.25, math.sin(angle) * 1.6)
			model:PivotTo(CFrame.new(anchor.Position + offset) * CFrame.Angles(0, -angle, 0))
		end
	elseif #holograms > 0 then
		clearHolograms()
	end
end

-------------------------------------------------------------------------
-- INITIALIZATION
-------------------------------------------------------------------------

function MergeController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))

	PlayerState.start()
	build()
	InventoryController.InventoryChanged:Connect(render)
	PlayerState.Changed:Connect(render)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name ~= OPEN_PROMPT_NAME then return end
		local part = prompt.Parent
		if part and part:IsA("BasePart") then
			MergeController.open(part)
		end
	end)

	local events = ReplicatedStorage:WaitForChild("RemoteEvents", 10)
	local stateRemote = events and events:WaitForChild("MergeStateUpdated", 10) :: RemoteEvent?
	if stateRemote then
		stateRemote.OnClientEvent:Connect(function(state)
			applyState(state)
			render()
		end)
	end
	task.spawn(function()
		local result = invoke("GetMergeState")
		if result then applyState(result.State) end
	end)

	local since = 0
	RunService.RenderStepped:Connect(function(dt)
		updateWorld()
		since += dt
		-- the window's countdown
		if since >= 0.5 then
			since = 0
			if window and window.Gui.Enabled and mergeState.State == "Processing" and statusLabel then
				statusLabel.Text = processingText()
			end
		end
	end)

	print("[MergeController] Initialized.")
end

return MergeController
