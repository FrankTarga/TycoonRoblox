--!strict
--[[
	DinoTraderController
	The Dino Trader window at the market tent ("Sell Dinosaurs" prompt, F).
	Lists the hatched dinosaurs in the backpack (not the caged ones) with the price the
	trader pays (ItemUtils.getDinosaurSellPrice, the same formula the server uses) and
	what each one would earn in a cage, and sells one or all through the SellDinosaurs
	RemoteFunction (DinoTraderService). Closes when the player walks away.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Modules.Types)
local ItemUtils = require(ReplicatedStorage.Modules.ItemUtils)
local UI = script.Parent.Parent:WaitForChild("UI")
local UIKit = require(UI:WaitForChild("UIKit"))
local PlayerState = require(UI:WaitForChild("PlayerState"))

local DinoTraderController = {}

local PROMPT_NAME = "DinoSellPrompt"
local CLOSE_DISTANCE = 18
local WIDTH, HEIGHT = 560, 440
local ROW_HEIGHT = 52

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local InventoryController = nil
local HUDController = nil

local window: UIKit.Window? = nil
local list: ScrollingFrame? = nil
local emptyLabel: TextLabel? = nil
local sellAllButton: TextButton? = nil
local counterPart: BasePart? = nil
local busy = false

local function getDinosaurs(): { Types.ItemData }
	local dinos = if InventoryController then InventoryController.getDinosaurs() else {}
	table.sort(dinos, function(a, b)
		return ItemUtils.getDinosaurSellPrice(a) > ItemUtils.getDinosaurSellPrice(b)
	end)
	return dinos
end

local function sell(uids: { string })
	if busy or #uids == 0 then return end
	local folder = ReplicatedStorage:FindFirstChild("RemoteFunctions")
	local remote = if folder then folder:FindFirstChild("SellDinosaurs") :: RemoteFunction? else nil
	if not remote then return end

	busy = true
	local ok, result = pcall(function()
		return remote:InvokeServer(uids)
	end)
	busy = false

	if not ok or typeof(result) ~= "table" then
		if HUDController then
			HUDController.notify("The Dino Trader is busy, try again.", UIKit.Colors.Danger)
		end
		return
	end
	PlayerState.apply(result)
	if not result.Success and HUDController then
		HUDController.notify(tostring(result.Message), UIKit.Colors.Danger)
	end
end

local function render()
	if not window or not window.Gui.Enabled or not list then return end
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local dinos = getDinosaurs()
	local total = 0
	for i, item in dinos do
		local price = ItemUtils.getDinosaurSellPrice(item)
		total += price

		local row = Instance.new("Frame")
		row.Name = item.ItemUID
		row.LayoutOrder = i
		row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
		row.BackgroundColor3 = UIKit.Colors.Card
		row.BorderSizePixel = 0
		row.Parent = list
		UIKit.corner(row, 8)

		local stripe = Instance.new("Frame")
		stripe.Position = UDim2.fromOffset(8, 8)
		stripe.Size = UDim2.new(0, 5, 1, -16)
		stripe.BorderSizePixel = 0
		stripe.BackgroundColor3 = ItemUtils.getRarityColor(item)
		stripe.Parent = row
		UIKit.corner(stripe, 3)

		local name = UIKit.label(row, ItemUtils.getDisplayName(item), 14, UIKit.Colors.Text, Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(22, 7)
		name.Size = UDim2.new(1, -150, 0, 20)

		local detail = string.format("%s · earns %s in a cage", tostring(item.Rarity),
			ItemUtils.formatIncomePerSecond(ItemUtils.getDinosaurIncomePerSecond(item)))
		local info = UIKit.label(row, detail, 11, UIKit.Colors.SubText)
		info.Position = UDim2.fromOffset(22, 27)
		info.Size = UDim2.new(1, -150, 0, 16)

		local button = UIKit.button(row, "Sell " .. ItemUtils.formatMoney(price), UIKit.Colors.Buy)
		button.Position = UDim2.new(1, -120, 0.5, -16)
		button.Size = UDim2.fromOffset(108, 32)
		button.Activated:Connect(function()
			sell({ item.ItemUID })
		end)
	end

	if emptyLabel then
		emptyLabel.Visible = #dinos == 0
	end
	if sellAllButton then
		if #dinos > 0 then
			UIKit.setButton(sellAllButton, string.format("Sell all (%d) for %s", #dinos, ItemUtils.formatMoney(total)), UIKit.Colors.Buy, true)
		else
			UIKit.setButton(sellAllButton, "Nothing to sell", UIKit.Colors.Disabled, false)
		end
	end
	window.HeaderRight.Text = "$" .. PlayerState.Money
end

local function build()
	local w = UIKit.window(playerGui, "DinoTraderGui", "DINO TRADER", WIDTH, HEIGHT)
	window = w

	local tip = UIKit.label(w.Body, "I buy hatched dinosaurs from your backpack. Caged ones keep earning money, so keep your best!", 12, UIKit.Colors.SubText)
	tip.Size = UDim2.new(1, 0, 0, 32)
	tip.TextWrapped = true
	tip.TextTruncate = Enum.TextTruncate.None

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Dinosaurs"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 38)
	scroll.Size = UDim2.new(1, 0, 1, -86)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = w.Body
	list = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local empty = UIKit.label(w.Body, "No dinosaurs in your backpack. Hatch some at the Incubator!", 14, UIKit.Colors.SubText, Enum.Font.GothamMedium)
	empty.TextXAlignment = Enum.TextXAlignment.Center
	empty.Position = UDim2.fromOffset(0, 120)
	empty.Size = UDim2.new(1, 0, 0, 30)
	empty.Visible = false
	emptyLabel = empty

	local sellAll = UIKit.button(w.Body, "", UIKit.Colors.Buy)
	sellAll.Name = "SellAll"
	sellAll.TextSize = 15
	sellAll.Position = UDim2.new(0, 0, 1, -40)
	sellAll.Size = UDim2.new(1, 0, 0, 40)
	sellAll.Activated:Connect(function()
		if not sellAll.Active then return end
		local uids = {}
		for _, item in getDinosaurs() do
			table.insert(uids, item.ItemUID)
		end
		sell(uids)
	end)
	sellAllButton = sellAll

	w.Close.Activated:Connect(function()
		DinoTraderController.close()
	end)
end

function DinoTraderController.close()
	if window then
		window.Gui.Enabled = false
	end
	counterPart = nil
end

function DinoTraderController.open(part: BasePart)
	if not window then return end
	counterPart = part
	window.Gui.Enabled = true
	render()

	task.spawn(function()
		while counterPart == part and window and window.Gui.Enabled do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if not root or (root.Position - part.Position).Magnitude > CLOSE_DISTANCE then
				DinoTraderController.close()
				break
			end
			task.wait(0.3)
		end
	end)
end

function DinoTraderController.init()
	InventoryController = require(script.Parent:WaitForChild("InventoryController"))
	HUDController = require(script.Parent:WaitForChild("HUDController"))

	PlayerState.start()
	build()
	InventoryController.InventoryChanged:Connect(render)
	PlayerState.Changed:Connect(render)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name ~= PROMPT_NAME then return end
		local part = prompt.Parent
		if part and part:IsA("BasePart") then
			DinoTraderController.open(part)
		end
	end)

	print("[DinoTraderController] Initialized.")
end

return DinoTraderController
