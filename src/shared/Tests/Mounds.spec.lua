--!strict
--[[
	Mounds.spec
	Tests for the dirt mounds scattered around each dig zone (MapBuild/Zones.buildMounds).

	Verifies that:
	  1. Every spot in Workspace.DigZones keeps its DigPit and has 5–8 DirtMound_* models.
	  2. Each mound's prompt is a copy of the DigPit's (same name, key, hold time and reach),
	     so ExcavationController / PromptUIController handle it with no extra code.
	  3. DiggingService resolves a mound to its spot's ZoneID (same drops and rules).
	  4. Mounds never block the player (no collision).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)

local describe = TestFramework.describe
local it       = TestFramework.it
local expect   = TestFramework.expect

local SPOTS = { "BeginnerExcavationSpot", "DesertCanyonSpot", "FrozenTundraSpot", "VolcanicRidgeSpot" }

local function moundsOf(spot: Instance): { Model }
	local list = {}
	for _, child in spot:GetChildren() do
		if child:IsA("Model") and child.Name:match("^DirtMound_") then
			table.insert(list, child)
		end
	end
	return list
end

return function(DiggingService: any)

	describe("Dig zones - Dirt mounds", function()
		it("should keep the DigPit and add 5 to 8 mounds in every zone", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			expect(zones).toBeTruthy()
			for _, name in SPOTS do
				local spot = zones:FindFirstChild(name) :: Instance
				expect(spot).toBeTruthy()
				expect(spot:FindFirstChild("DigPit")).toBeTruthy()
				local count = #moundsOf(spot)
				expect(count >= 5 and count <= 8).toBe(true)
			end
		end)

		it("should give every mound the same dig prompt as the DigPit", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				local spot = zones:FindFirstChild(name) :: Instance
				local pitPrompt = (spot:FindFirstChild("DigPit") :: Instance):FindFirstChild("ExcavatePrompt") :: ProximityPrompt
				for _, mound in moundsOf(spot) do
					local main = mound.PrimaryPart
					expect(main).toBeTruthy()
					local prompt = (main :: BasePart):FindFirstChild("ExcavatePrompt") :: ProximityPrompt?
					expect(prompt).toBeTruthy()
					local p = prompt :: ProximityPrompt
					expect(p.KeyboardKeyCode).toBe(pitPrompt.KeyboardKeyCode)
					expect(p.HoldDuration).toBe(pitPrompt.HoldDuration)
					expect(p.MaxActivationDistance).toBe(pitPrompt.MaxActivationDistance)
					expect(p.ActionText).toBe(pitPrompt.ActionText)
				end
			end
		end)

		it("should resolve each mound to its zone's ZoneID", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				local spot = zones:FindFirstChild(name) :: Instance
				for _, mound in moundsOf(spot) do
					expect(DiggingService.getZoneIdOf(mound.PrimaryPart)).toBe(spot:GetAttribute("ZoneID"))
				end
			end
		end)

		it("should not let mounds block players", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				for _, mound in moundsOf(zones:FindFirstChild(name) :: Instance) do
					for _, d in mound:GetDescendants() do
						if d:IsA("BasePart") then
							expect(d.CanCollide).toBe(false)
						end
					end
				end
			end
		end)
	end)
end
