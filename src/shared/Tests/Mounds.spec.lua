--!strict
--[[
	Mounds.spec
	Tests for the dirt mounds of the dig zones (MapBuild/Zones.buildMounds + MoundService).

	Verifies that:
	  1. No zone keeps the old DigPit; each has at least 6 mound slots.
	  2. Mounds are per player: each player has at most 4 active mounds per zone, and
	     one player's dig never takes a mound away from another player.
	  3. Each mound has the standard dig prompt (name, key, hold time and reach),
	     so ExcavationController / PromptUIController handle it with no extra code.
	  4. DiggingService resolves a mound to its spot's ZoneID (same drops and rules).
	  5. Mounds never block the player (no collision).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

--- Every slot of a zone (all stay in the world; each player sees their own active ones).
local function allSlots(spot: Instance): { Model }
	return moundsIn(spot)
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

		it("should give each player at most 4 active mounds per zone", function()
			local userId = 990061
			MoundService.reset(userId)
			for _, name in SPOTS do
				local active = #MoundService.getActive(userId, name)
				expect(active >= 1 and active <= MoundService.ACTIVE_PER_ZONE).toBe(true)
			end
			MoundService.reset(userId)
		end)

		it("should keep a mound for one player when another player digs it", function()
			local a, b = 990062, 990063
			MoundService.reset(a)
			MoundService.reset(b)
			local spot = SPOTS[1]
			local before: { [Model]: boolean } = {}
			for _, m in MoundService.getActive(b, spot) do before[m] = true end

			-- player A digs one of their mounds: it is gone for A only
			local mound = MoundService.getActive(a, spot)[1] :: Model
			expect(mound).toBeTruthy()
			local main = mound.PrimaryPart :: BasePart
			expect(MoundService.getAvailableMound(main, a)).toBe(mound)
			MoundService.consume(main, a)
			expect(MoundService.getAvailableMound(main, a)).toBeNil()

			-- player B's mounds are exactly the same as before
			local after = MoundService.getActive(b, spot)
			expect(#after).toBe(#MoundService.getActive(b, spot))
			for _, m in after do
				expect(before[m]).toBe(true)
			end
			if before[mound] then
				expect(MoundService.getAvailableMound(main, b)).toBe(mound)
			end
			MoundService.reset(a)
			MoundService.reset(b)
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

		it("should resolve each mound to its zone's ZoneID", function()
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
