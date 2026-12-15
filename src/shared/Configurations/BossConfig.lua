--!strict
--[[
	BossConfig
	Boss fights: finishing every mission of an NPC (QuestConfig.Chains) unlocks that NPC's
	boss. The first win gives its egg (DinosaurConfig.Bosses); it is fought only until won.
	Server: BossService (rules). Client: BossController (drawing and input).

	Floor attacks are described as shapes in world XZ, used by the server to decide hits
	and by the client to draw the warnings:
	  { Kind = "Circle", X, Z, R }
	  { Kind = "Box", X, Z, DX, DZ, Length, Width }  -- starts at (X, Z), runs along (DX, DZ)
]]

local QuestConfig = require(script.Parent.QuestConfig)

local BossConfig = {}

-- Dig Power (PlayerData.DigPower): farmed by standing on the plot's AFK dig spot
-- (TrainingService), never spent. It is added to every shovel hit on a boss.
BossConfig.PowerPerSecond = {
	BASIC_SHOVEL = 1,
	IRON_SHOVEL = 2,
	GOLDEN_SHOVEL = 4,
	OBSIDIAN_SHOVEL = 8,
} :: { [string]: number }
BossConfig.BaseHit = 10
BossConfig.MaxHitShare = 1 / 6 -- one hit never takes more than this share of a boss
BossConfig.MaxDigPower = 1e9

function BossConfig.getPowerPerSecond(shovelId: string?): number
	return BossConfig.PowerPerSecond[shovelId or ""] or BossConfig.PowerPerSecond.BASIC_SHOVEL
end

export type BossInfo = {
	BossID: string,
	NpcID: string,
	DinosaurID: string,
	Name: string,
	Health: number,
	Rounds: number,           -- tired windows before the boss gets away
	Hearts: number,           -- attacks the player can take
	Telegraph: number,        -- seconds of warning on the first cycle
	TelegraphStep: number,    -- seconds less per cycle
	MinTelegraph: number,
	TiredSeconds: number,
	HitsPerTired: number,
	HitCooldown: number,
	RetrySeconds: number,
	ModelLength: number,      -- studs, head to tail, in the arena
	BodyRadius: number,
	HitRadius: number,        -- the shovel lands this far from the boss's head-to-tail line
	WalkSpeed: number,
	DashSeconds: number,      -- how long one Charge pass takes
	StompRadius: number,
	LaneWidth: number,
	BoneRadius: number,
	BoneCount: number,
	ArenaRadius: number,
}

BossConfig.Bosses = {
	BONE_REX = {
		BossID = "BONE_REX",
		NpcID = "PROF_CROC",
		DinosaurID = "BONE_REX",
		Name = "Bone Rex",
		-- 4 rounds × 3 hits: needs about 290 Dig Power (5 minutes with the Basic Shovel)
		Health = 3600,
		Rounds = 4,
		Hearts = 3,
		Telegraph = 1.6,
		TelegraphStep = 0.2,
		MinTelegraph = 1.1,
		TiredSeconds = 6,
		HitsPerTired = 3,
		HitCooldown = 0.45,
		RetrySeconds = 30,
		ModelLength = 26,
		BodyRadius = 7,
		HitRadius = 13,
		WalkSpeed = 20,
		DashSeconds = 0.4,
		StompRadius = 16,
		LaneWidth = 10,
		BoneRadius = 6,
		BoneCount = 5,
		ArenaRadius = 42,
	},
} :: { [string]: BossInfo }

function BossConfig.get(bossId: string): BossInfo?
	return BossConfig.Bosses[bossId]
end

function BossConfig.getByNpc(npcId: string): BossInfo?
	for _, boss in BossConfig.Bosses do
		if boss.NpcID == npcId then return boss end
	end
	return nil
end

--- Every mission of the boss's NPC is claimed.
function BossConfig.isUnlocked(data: any, boss: BossInfo): boolean
	local state = data and data.NpcQuests and data.NpcQuests[boss.NpcID]
	return state ~= nil and (state.Step or 1) > QuestConfig.chainLength(boss.NpcID)
end

function BossConfig.isBeaten(data: any, boss: BossInfo): boolean
	return data ~= nil and data.BossWins ~= nil and data.BossWins[boss.BossID] == true
end

function BossConfig.getDigPower(data: any): number
	return math.floor((data and data.DigPower) or 0)
end

--- Health one shovel hit takes from the boss.
function BossConfig.getHitDamage(data: any, boss: BossInfo): number
	return math.min(BossConfig.BaseHit + BossConfig.getDigPower(data), math.ceil(boss.Health * BossConfig.MaxHitShare))
end

--- Dig Power needed to win within the boss's rounds.
function BossConfig.getNeededPower(boss: BossInfo): number
	return math.max(0, math.ceil(boss.Health / (boss.HitsPerTired * boss.Rounds)) - BossConfig.BaseHit)
end

--- True if a shovel at (x, z) reaches the boss standing at (bx, bz), facing (dx, dz).
function BossConfig.isInReach(boss: BossInfo, bx: number, bz: number, dx: number, dz: number, x: number, z: number): boolean
	local half = boss.ModelLength / 2
	local along = math.clamp((x - bx) * dx + (z - bz) * dz, -half, half)
	return (x - bx - dx * along) ^ 2 + (z - bz - dz * along) ^ 2 <= boss.HitRadius ^ 2
end

--- True if the point is inside any shape, each shrunk by `margin` studs.
function BossConfig.isInside(shapes: { any }, x: number, z: number, margin: number): boolean
	for _, s in shapes do
		if s.Kind == "Circle" then
			local r = s.R - margin
			if (x - s.X) ^ 2 + (z - s.Z) ^ 2 <= r * r then return true end
		elseif s.Kind == "Box" then
			local ox, oz = x - s.X, z - s.Z
			local along = ox * s.DX + oz * s.DZ
			local side = math.abs(ox * -s.DZ + oz * s.DX)
			if along >= 0 and along <= s.Length - margin and side <= s.Width / 2 - margin then return true end
		end
	end
	return false
end

return BossConfig
