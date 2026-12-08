--!strict
--[[
	Travel.spec
	Tests for the teleport pads between the plots and the dig site (TravelService).

	Verifies that:
	  1. Every plot has a "Dig Site" pad lying on its floor.
	  2. The dig site has a "My Plot" pad, kept out of DigZones (where every child is a dig spot).
	  3. Players arrive within reach of the Beginner dig prompt and away from both pads,
	     so arriving never teleports them straight back.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)

local describe = TestFramework.describe
local it       = TestFramework.it
local expect   = TestFramework.expect

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

return function(TravelService: any)

	describe("TravelService - Teleport pads", function()
		it("should put a Dig Site pad on every plot's floor", function()
			local plots = workspace:FindFirstChild("Plots")
			expect(plots).toBeTruthy()
			for _, plot in (plots :: Instance):GetChildren() do
				local pad = plot:FindFirstChild("DigPortal") :: BasePart?
				local floor = plot:FindFirstChild("PlotFloor") :: BasePart?
				expect(pad).toBeTruthy()
				expect(floor).toBeTruthy()
				local localPos = (floor :: BasePart).CFrame:PointToObjectSpace((pad :: BasePart).Position)
				expect(math.abs(localPos.X) < (floor :: BasePart).Size.X / 2).toBe(true)
				expect(math.abs(localPos.Z) < (floor :: BasePart).Size.Z / 2).toBe(true)
			end
		end)

		it("should put a My Plot pad at the dig site, outside DigZones", function()
			local folder = workspace:FindFirstChild("TravelPads")
			expect(folder).toBeTruthy()
			expect((folder :: Instance):FindFirstChild("PlotPortal")).toBeTruthy()
			local zones = workspace:FindFirstChild("DigZones")
			expect(zones and zones:FindFirstChild("PlotPortal")).toBeFalsy()
		end)

		it("should land players within reach of the dig prompt and off the pads", function()
			local arrival = TravelService.getDigArrival()
			expect(arrival).toBeTruthy()
			local arrivalPos = (arrival :: CFrame).Position

			local spot = (workspace:FindFirstChild("DigZones") :: Instance):FindFirstChild("BeginnerExcavationSpot") :: Instance
			local prompt = spot:FindFirstChildWhichIsA("ProximityPrompt", true) :: ProximityPrompt
			expect(prompt).toBeTruthy()
			local promptPart = prompt.Parent :: BasePart
			-- Root part settles about 1 stud below the arrival point.
			local rootPos = arrivalPos - Vector3.new(0, 1, 0)
			expect((rootPos - promptPart.Position).Magnitude < prompt.MaxActivationDistance).toBe(true)

			local portal = (workspace:FindFirstChild("TravelPads") :: Instance):FindFirstChild("PlotPortal") :: BasePart
			expect(flatDistance(arrivalPos, portal.Position) > portal.Size.Y / 2 + 3).toBe(true)
		end)
	end)
end
