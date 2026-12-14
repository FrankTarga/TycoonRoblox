--!strict
--[[
	TestRunner (Server)
	Executes automated unit test specifications in Roblox Studio.
	Runs during development / Play Solo when RunTests is true (or automatically in Studio).
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local function runAllSuites()
	print("\n=======================================================")
	print("       DINOSAUR FOSSIL TYCOON — TEST SUITE RUNNER")
	print("=======================================================")

	local TestsFolder = ReplicatedStorage:WaitForChild("Tests", 10) :: Folder?
	if not TestsFolder then
		warn("[TestRunner] Tests folder not found in ReplicatedStorage!")
		return
	end

	local TestFramework = require(TestsFolder:WaitForChild("TestFramework"))
	local CarryingService = require(ServerScriptService.Services.CarryingService)
	local CleaningService = require(ServerScriptService.Services.CleaningService)
	local DNAExtractorService = require(ServerScriptService.Services.DNAExtractorService)
	local EggService = require(ServerScriptService.Services.EggService)
	local CageService = require(ServerScriptService.Services.CageService)
	local ProgressionService = require(ServerScriptService.Services.ProgressionService)
	local PlotService = require(ServerScriptService.Services.PlotService)
	local ShopService = require(ServerScriptService.Services.ShopService)
	local TravelService = require(ServerScriptService.Services.TravelService)

	-- Register spec files
	local itemUtilsSpec     = require(TestsFolder:WaitForChild("ItemUtils.spec"))
	local inventorySpec     = require(TestsFolder:WaitForChild("Inventory.spec"))
	local carryingSpec      = require(TestsFolder:WaitForChild("Carrying.spec"))
	local cleaningSpec      = require(TestsFolder:WaitForChild("Cleaning.spec"))
	local dnaExtractorSpec  = require(TestsFolder:WaitForChild("DNAExtractor.spec"))
	local eggsSpec          = require(TestsFolder:WaitForChild("Eggs.spec"))
	local cageSpec          = require(TestsFolder:WaitForChild("Cage.spec"))
	local progressionSpec   = require(TestsFolder:WaitForChild("Progression.spec"))
	local persistenceSpec   = require(TestsFolder:WaitForChild("Persistence.spec"))
	local expansionSpec     = require(TestsFolder:WaitForChild("Expansion.spec"))
	local plotSpec          = require(TestsFolder:WaitForChild("Plot.spec"))
	local shopSpec          = require(TestsFolder:WaitForChild("Shop.spec"))
	local travelSpec        = require(TestsFolder:WaitForChild("Travel.spec"))
	local indexSpec         = require(TestsFolder:WaitForChild("Index.spec"))
	local cageManagerSpec   = require(TestsFolder:WaitForChild("CageManager.spec"))
	local moundsSpec        = require(TestsFolder:WaitForChild("Mounds.spec"))
	local cageUpgradeSpec   = require(TestsFolder:WaitForChild("CageUpgrade.spec"))
	local npcQuestsSpec     = require(TestsFolder:WaitForChild("NpcQuests.spec"))
	local rewardsSpec       = require(TestsFolder:WaitForChild("Rewards.spec"))
	local mergeSpec         = require(TestsFolder:WaitForChild("Merge.spec"))
	local deliverySpec      = require(TestsFolder:WaitForChild("Delivery.spec"))
	local DiggingService    = require(ServerScriptService.Services.DiggingService)
	local MoundService      = require(ServerScriptService.Services.MoundService)

	TestFramework.clear()

	itemUtilsSpec()
	inventorySpec()
	carryingSpec(CarryingService)
	cleaningSpec(CarryingService, CleaningService)
	dnaExtractorSpec(CarryingService, DNAExtractorService)
	eggsSpec(CarryingService, EggService) -- eggs: extractor output, hatching in the cage, migration
	cageSpec(CarryingService, CageService)
	progressionSpec(ProgressionService)
	persistenceSpec()
	expansionSpec()
	plotSpec(PlotService, CarryingService, DNAExtractorService, CleaningService, CageService)
	shopSpec(ShopService, CarryingService)
	travelSpec(TravelService) -- teleport pads
	indexSpec(CarryingService, CageService) -- Dinosaur Index
	cageManagerSpec(CarryingService, CageService) -- Cage Manager panel
	cageUpgradeSpec(CarryingService, CageService) -- cage levels, capacity limit, migration
	moundsSpec(DiggingService, MoundService) -- dirt mounds in the dig zones
	npcQuestsSpec(require(ServerScriptService.Services.QuestService), require(ServerScriptService.Services.DataService)) -- NPC missions
	rewardsSpec(require(ServerScriptService.Services.RewardService)) -- promo code that gives a dinosaur
	mergeSpec() -- Merge Station: chances, items taken and given once
	deliverySpec() -- Fossil Delivery: items taken and paid once, migration
	require(TestsFolder:WaitForChild("Boss.spec"))(require(ServerScriptService.Services.BossService)) -- boss reward

	local results = TestFramework.runAll()

	local totalTests = 0
	local totalPassed = 0
	local totalFailed = 0

	for _, suite in results do
		local suiteTag = if suite.Passed then "[PASS]" else "[FAIL]"
		print(string.format("%s %s (%.3fs)", suiteTag, suite.Name, suite.Duration))

		for _, test in suite.Tests do
			totalTests += 1
			if test.Passed then
				totalPassed += 1
				print(string.format("   ✔ %s (%.4fs)", test.Name, test.Duration))
			else
				totalFailed += 1
				warn(string.format("   ✖ %s (%.4fs)\n     Error: %s", test.Name, test.Duration, test.ErrorMessage or "Unknown error"))
			end
		end
	end

	print("=======================================================")
	if totalFailed == 0 then
		print(string.format("SUMMARY: %d passed, %d failed (Total: %d) — 100%% SUCCESS", totalPassed, totalFailed, totalTests))
		workspace:SetAttribute("TestResults", "PASSED")
	else
		warn(string.format("SUMMARY: %d passed, %d failed (Total: %d) — FAILURES DETECTED", totalPassed, totalFailed, totalTests))
		workspace:SetAttribute("TestResults", "FAILED")
	end
	print("=======================================================\n")
end

-- Run in Studio automatically or if workspace has attribute RunTests = true
if RunService:IsStudio() then
	task.delay(1.0, function()
		runAllSuites()
	end)
end

