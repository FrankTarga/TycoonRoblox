--!strict
--[[
	NextStepHighlightController
	While the player holds an item, outlines where it goes next in their own plot:
	  dirty fossil  → Cleaning Station
	  clean fossil  → DNA Extractor
	  egg           → the cage (it hatches there)
	  dinosaur      → every empty cage
	Client-only Highlights (never replicated). Refreshed when the held item changes and
	twice a second (cages fill up, machines stream in and out).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Modules.Types)
local CageConfig = require(ReplicatedStorage.Configurations.CageConfig)

local NextStepHighlightController = {}

local player = Players.LocalPlayer

local HIGHLIGHT_NAME = "NextStepHighlight"
local OUTLINE_COLOR = Color3.fromRGB(255, 220, 70)
local REFRESH_INTERVAL = 0.5

local CarryController = nil
local active: { [Instance]: Highlight } = {}

local function isMine(inst: Instance): boolean
	local plots = workspace:FindFirstChild("Plots")
	if not plots or not inst:IsDescendantOf(plots) then return false end
	local plot = inst
	while plot.Parent and plot.Parent ~= plots do
		plot = plot.Parent
	end
	return plot:GetAttribute("OwnerUserId") == player.UserId
end

--- True while the cage still has a free spot (capacity: the CageCapacity attribute
--- the server sets from the cage level, CageConfig).
local function isEmptyCage(cage: Instance): boolean
	local count = 0
	for _, child in cage:GetChildren() do
		if string.sub(child.Name, 1, 19) == "CageDinosaurVisual_" then
			count += 1
		end
	end
	local capacity = Players.LocalPlayer:GetAttribute("CageCapacity")
	return count < (if typeof(capacity) == "number" then capacity else CageConfig.getCapacity(1))
end

--- Tag of the structure the item goes into next, if any.
local function targetTag(item: Types.ItemData): string?
	if item.ItemType == "Fossil" then
		return if item.IsCleaned then "DNAExtractor" else "CleaningStation"
	elseif item.ItemType == "Dinosaur" or item.ItemType == "Egg" then
		return "DinosaurCage"
	end
	return nil
end

local function findTargets(): { Instance }
	local item = if CarryController then CarryController.getCarriedItem() else nil
	local tag = if item then targetTag(item) else nil
	local targets = {}
	if not tag then return targets end
	for _, inst in CollectionService:GetTagged(tag) do
		-- (an egg needs no free slot)
		if isMine(inst) and (tag ~= "DinosaurCage" or (item :: any).ItemType == "Egg" or isEmptyCage(inst)) then
			table.insert(targets, inst)
		end
	end
	return targets
end

local function refresh()
	local wanted: { [Instance]: boolean } = {}
	for _, target in findTargets() do
		wanted[target] = true
		if not active[target] or not active[target].Parent then
			local highlight = Instance.new("Highlight")
			highlight.Name = HIGHLIGHT_NAME
			highlight.Adornee = target
			highlight.FillColor = OUTLINE_COLOR
			highlight.FillTransparency = 0.85
			highlight.OutlineColor = OUTLINE_COLOR
			highlight.OutlineTransparency = 0
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded
			highlight.Parent = target
			active[target] = highlight
		end
	end
	for target, highlight in active do
		if not wanted[target] then
			highlight:Destroy()
			active[target] = nil
		end
	end
end

function NextStepHighlightController.init()
	CarryController = require(script.Parent:WaitForChild("CarryController"))
	CarryController.CarriedItemChanged:Connect(refresh)

	task.spawn(function()
		while true do
			task.wait(REFRESH_INTERVAL)
			refresh()
		end
	end)

	print("[NextStepHighlightController] Initialized.")
end

return NextStepHighlightController
