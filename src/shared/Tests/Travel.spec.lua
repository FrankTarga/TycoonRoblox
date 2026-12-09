--!strict
--[[
	Travel.spec
	Tests for travelling to the dig site (TravelService, teleport menu).

	Verifies that:
	  1. The step-on teleport pads are gone (plots and dig site).
	  2. Players arrive within reach of the Beginner dig area.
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

	describe("TravelService - Dig site travel", function()
		it("should not build teleport pads", function()
			local plots = workspace:FindFirstChild("Plots")
			expect(plots).toBeTruthy()
			for _, plot in (plots :: Instance):GetChildren() do
				expect(plot:FindFirstChild("DigPortal")).toBeFalsy()
			end
			local folder = workspace:FindFirstChild("TravelPads")
			expect(folder and folder:FindFirstChild("PlotPortal")).toBeFalsy()
		end)

		it("should land players inside the Beginner dig area", function()
			local arrival = TravelService.getDigArrival()
			expect(arrival).toBeTruthy()
			local arrivalPos = (arrival :: CFrame).Position

			-- Inside the Beginner dig area (its mounds move around, see MoundService).
			local spot = (workspace:FindFirstChild("DigZones") :: Instance):FindFirstChild("BeginnerExcavationSpot") :: Model
			local area = spot:GetAttribute("AreaRadius")
			expect(typeof(area)).toBe("number")
			expect(flatDistance(arrivalPos, spot:GetPivot().Position) < area).toBe(true)
		end)
	end)
end
