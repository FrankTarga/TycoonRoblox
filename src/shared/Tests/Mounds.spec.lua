--!strict
--[[
	Mounds.spec
	Tests for the dirt mounds of the dig zones (MapBuild/Zones.buildMounds + MoundService).

	Verifies that:
	  1. No zone keeps the old DigPit; each has at least 6 mound slots (active + pooled).
	  2. At most 4 mounds are active (in Workspace.DigZones) per zone.
	  3. Each mound has the standard dig prompt (name, key, hold time and reach),
	     so ExcavationController / PromptUIController handle it with no extra code.
	  4. DiggingService resolves a mound to its spot's ZoneID (same drops and rules).
	  5. Mounds never block the player (no collision).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local TestFramework = require(ReplicatedStorage.Tests.TestFramework)

local describe = TestFramework.describe
local it       = TestFramework.it
local expect   = TestFramework.expect

local SPOTS = { "BeginnerExcavationSpot", "DesertCanyonSpot", "FrozenTundraSpot", "VolcanicRidgeSpot" }

local function moundsIn(container: Instance?): { Model }
	local list = {}
	if not container then return list end
	for _, child in container:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("DigMound") == true then
			table.insert(list, child)
		end
	end
	return list
end

local function pooled(spotName: string): { Model }
	local root = ServerStorage:FindFirstChild("MoundPool")
	return moundsIn(if root then root:FindFirstChild(spotName) else nil)
end

--- Every slot of a zone, active or pooled.
local function allSlots(spot: Instance): { Model }
	local list = moundsIn(spot)
	for _, m in pooled(spot.Name) do
		table.insert(list, m)
	end
	return list
end

return function(DiggingService: any, MoundService: any)
	MoundService.init() -- no-op if Main already ran it

	describe("Dig zones - Dirt mounds", function()
		it("should have no old dig pit and at least 6 mound slots in every zone", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			expect(zones).toBeTruthy()
			for _, name in SPOTS do
				local spot = zones:FindFirstChild(name) :: Instance
				expect(spot).toBeTruthy()
				expect(spot:FindFirstChild("DigPit")).toBeNil()
				expect(#allSlots(spot) >= 6).toBe(true)
			end
		end)

		it("should keep at most 4 active mounds per zone", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				local active = #moundsIn(zones:FindFirstChild(name))
				expect(active >= 1 and active <= MoundService.ACTIVE_PER_ZONE).toBe(true)
			end
		end)

		it("should give every mound the standard dig prompt", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				for _, mound in allSlots(zones:FindFirstChild(name) :: Instance) do
					local main = mound.PrimaryPart
					expect(main).toBeTruthy()
					local prompt = (main :: BasePart):FindFirstChild("ExcavatePrompt") :: ProximityPrompt?
					expect(prompt).toBeTruthy()
					local p = prompt :: ProximityPrompt
					expect(p.KeyboardKeyCode).toBe(Enum.KeyCode.E)
					expect(p.HoldDuration).toBe(1)
					expect(p.MaxActivationDistance).toBe(10)
					expect(p.ActionText).toBe("Excavate Fossil")
				end
			end
		end)

		it("should resolve each active mound to its zone's ZoneID", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				local spot = zones:FindFirstChild(name) :: Instance
				for _, mound in moundsIn(spot) do
					expect(DiggingService.getZoneIdOf(mound.PrimaryPart)).toBe(spot:GetAttribute("ZoneID"))
				end
			end
		end)

		it("should not let mounds block players", function()
			local zones = workspace:FindFirstChild("DigZones") :: Instance
			for _, name in SPOTS do
				for _, mound in allSlots(zones:FindFirstChild(name) :: Instance) do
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
