--!strict
--[[
	ZoneAreaConfig
	Where each locked area is: its gate (on the arch already in the map) and the ground
	that may only be walked once the zone is unlocked. UnlockService builds the brick
	barriers from it and sends locked players back out; positions are flat (Y ignored).

	World 1: a disc around the dig site, closed by a brick wall through the arch.
	World 2: a whole island beyond the gate on its bridge (the lagoon: the neck north of
	the hub). Regions include the water around, so swimming past a gate does not work.
]]

local ZoneAreaConfig = {}

export type Area = {
	ZoneID: string,
	Gate: Vector3,          -- centre of the arch, on the ground
	Into: Vector3,          -- flat unit vector: direction of travel into the area
	Center: Vector3?,       -- World 1: centre of the walled disc
	BridgeHalfWidth: number?, -- World 2 bridge gates: how far the wall goes to each side
}

local function flat(x: number, z: number): Vector3
	return Vector3.new(x, 0, z)
end

ZoneAreaConfig.ArchHalfWidth = 4.5 -- MapBuild: Kit.arch(width = 9)
-- the locked disc is this much inside the wall, so a player leaning on it is never moved
ZoneAreaConfig.DiscInset = 2

ZoneAreaConfig.Areas = {
	DESERT_CANYON = { ZoneID = "DESERT_CANYON", Gate = flat(-55, 81), Into = flat(-1, 0.3).Unit, Center = flat(-84, 84) },
	FROZEN_TUNDRA = { ZoneID = "FROZEN_TUNDRA", Gate = flat(0, 120), Into = flat(0, 1), Center = flat(0, 150) },
	VOLCANIC_RIDGE = { ZoneID = "VOLCANIC_RIDGE", Gate = flat(55, 81), Into = flat(1, 0.3).Unit, Center = flat(85, 85) },
	CORAL_LAGOON = { ZoneID = "CORAL_LAGOON", Gate = flat(700, 40), Into = flat(0, 1) },
	SKYREACH_CLIFFS = { ZoneID = "SKYREACH_CLIFFS", Gate = flat(611.42, 120.52), Into = flat(-0.932, 0.363).Unit, BridgeHalfWidth = 8.5 },
	ABYSSAL_TRENCH = { ZoneID = "ABYSSAL_TRENCH", Gate = flat(778.33, 116.53), Into = flat(0.932, 0.363).Unit, BridgeHalfWidth = 8.5 },
	LEVIATHANS_REACH = { ZoneID = "LEVIATHANS_REACH", Gate = flat(700, 191.06), Into = flat(0, 1), BridgeHalfWidth = 8.5 },
} :: { [string]: Area }

-- true when (x, z) is more than one stud past the area's gate line
local function pastGate(area: Area, x: number, z: number): boolean
	return (x - area.Gate.X) * area.Into.X + (z - area.Gate.Z) * area.Into.Z > 1
end

local function leviathan(x: number, z: number): boolean
	return (z > 192 and x > 640 and x < 760) or (z > 246 and x > 590 and x < 810)
end

--- Is this position inside the locked ground of `zoneId`?
function ZoneAreaConfig.isInside(zoneId: string, position: Vector3): boolean
	local area = ZoneAreaConfig.Areas[zoneId]
	if not area then return false end
	local x, z = position.X, position.Z
	local center = area.Center
	if center then
		local radius = (area.Gate - center).Magnitude - ZoneAreaConfig.DiscInset
		return (x - center.X) ^ 2 + (z - center.Z) ^ 2 < radius * radius
	end
	if zoneId == "LEVIATHANS_REACH" then
		return leviathan(x, z)
	elseif zoneId == "CORAL_LAGOON" then
		return x > 645 and x < 770 and pastGate(area, x, z) and not leviathan(x, z)
	elseif zoneId == "SKYREACH_CLIFFS" then
		-- the western island (World 1, around the origin, is far west of x = 440)
		-- (its southern tip reaches x = 628, south of the gate line)
		return z > -60 and z < 260 and x > 440
			and (x < 600 or (z < 100 and x < 632) or (x <= 645 and pastGate(area, x, z)))
	elseif zoneId == "ABYSSAL_TRENCH" then
		return z > -60 and z < 260 and x < 980
			and (x > 800 or (z < 100 and x > 772) or (x >= 770 and pastGate(area, x, z)))
	end
	return false
end

--- Where a locked player is put back: in front of the gate, facing it.
function ZoneAreaConfig.getOutside(zoneId: string): CFrame?
	local area = ZoneAreaConfig.Areas[zoneId]
	if not area then return nil end
	local at = area.Gate - area.Into * 7
	return CFrame.lookAt(at, at + area.Into)
end

return ZoneAreaConfig
