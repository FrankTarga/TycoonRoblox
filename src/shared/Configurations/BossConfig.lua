--!strict
--[[
	BossConfig
	Boss fights: the last mission of each NPC's chain (QuestConfig.Chains) is beating that NPC's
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
	Quadruped: boolean?,      -- its arms are front legs
	Flyer: boolean?,          -- its arms are wings
	Theme: Theme,
}

export type Theme = {
	Floor: Color3, Pit: Color3, RockA: Color3, RockB: Color3,
	Ribs: Color3,     -- the giant ribs around the pit and the falling shapes
	Glow: Color3,     -- light on the boss
	Rain: string,     -- name of the falling attack
}

local rgb = Color3.fromRGB

BossConfig.Bosses = {
	BONE_REX = {
		BossID = "BONE_REX",
		Theme = { Floor = rgb(196, 160, 112), Pit = rgb(172, 134, 90), RockA = rgb(128, 92, 62), RockB = rgb(148, 108, 72),
			Ribs = rgb(232, 218, 180), Glow = rgb(255, 130, 30), Rain = "BONE RAIN" },
		NpcID = "PROF_CROC",
		DinosaurID = "BONE_REX",
		Name = "Bone Rex",
		-- 4 rounds × 3 hits: needs about 377 Dig Power (6.5 minutes with the Basic Shovel)
		Health = 4644,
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

--- A later boss: the Bone Rex's rules with its own look, size and strength.
--- `needed` = Dig Power to win within the rounds (Health follows from it).
local function addBoss(id: string, npcId: string, name: string, needed: number, length: number, telegraph: number,
	theme: Theme, extra: { Quadruped: boolean?, Flyer: boolean? }?)
	local boss = table.clone(BossConfig.Bosses.BONE_REX)
	boss.BossID, boss.DinosaurID, boss.NpcID, boss.Name = id, id, npcId, name
	boss.Health = (needed + BossConfig.BaseHit) * boss.HitsPerTired * boss.Rounds
	boss.ModelLength = length
	boss.Telegraph, boss.MinTelegraph = telegraph, telegraph - 0.45
	boss.Theme = theme
	boss.Quadruped = extra and extra.Quadruped
	boss.Flyer = extra and extra.Flyer
	BossConfig.Bosses[id] = boss
end

addBoss("DUNE_PHANTOM", "MAYA", "Dune Phantom", 1040, 28, 1.55, {
	Floor = rgb(226, 188, 112), Pit = rgb(204, 160, 88), RockA = rgb(184, 118, 70), RockB = rgb(208, 142, 82),
	Ribs = rgb(240, 232, 208), Glow = rgb(40, 232, 214), Rain = "RELIC RAIN" })
addBoss("FROST_TITAN", "DR_FROST", "Frost Titan", 2340, 28, 1.5, {
	Floor = rgb(226, 240, 250), Pit = rgb(188, 218, 240), RockA = rgb(120, 170, 214), RockB = rgb(160, 204, 236),
	Ribs = rgb(170, 224, 248), Glow = rgb(120, 230, 255), Rain = "ICE RAIN" }, { Quadruped = true })
addBoss("MAGMA_HORN", "IGNIS", "Magma Horn", 4550, 29, 1.45, {
	Floor = rgb(74, 58, 60), Pit = rgb(110, 52, 40), RockA = rgb(40, 32, 36), RockB = rgb(62, 46, 48),
	Ribs = rgb(255, 120, 24), Glow = rgb(255, 110, 16), Rain = "METEOR RAIN" })
addBoss("REEF_TYRANT", "CAPT_CORAL", "Reef Tyrant", 7800, 30, 1.45, {
	Floor = rgb(236, 220, 170), Pit = rgb(120, 200, 190), RockA = rgb(232, 110, 120), RockB = rgb(244, 156, 110),
	Ribs = rgb(255, 160, 60), Glow = rgb(60, 220, 200), Rain = "CORAL RAIN" }, { Quadruped = true })
addBoss("STORM_WING", "DR_GALE", "Storm Wing", 12350, 24, 1.4, {
	Floor = rgb(172, 184, 204), Pit = rgb(140, 154, 182), RockA = rgb(90, 98, 130), RockB = rgb(116, 124, 156),
	Ribs = rgb(255, 222, 70), Glow = rgb(140, 200, 255), Rain = "LIGHTNING" }, { Flyer = true })
addBoss("ABYSS_MAW", "ABYSSA", "Abyss Maw", 18200, 30, 1.4, {
	Floor = rgb(56, 64, 96), Pit = rgb(36, 42, 70), RockA = rgb(24, 28, 50), RockB = rgb(44, 52, 84),
	Ribs = rgb(60, 240, 200), Glow = rgb(90, 255, 210), Rain = "DEPTH BOMBS" })
addBoss("LEVIATHAN_KING", "ADMIRAL_TIDE", "Leviathan King", 26000, 34, 1.35, {
	Floor = rgb(40, 110, 150), Pit = rgb(24, 80, 122), RockA = rgb(16, 56, 90), RockB = rgb(34, 120, 140),
	Ribs = rgb(255, 198, 46), Glow = rgb(255, 214, 90), Rain = "TRIDENT RAIN" })
function BossConfig.get(bossId: string): BossInfo?
	return BossConfig.Bosses[bossId]
end

function BossConfig.getByNpc(npcId: string): BossInfo?
	for _, boss in BossConfig.Bosses do
		if boss.NpcID == npcId then return boss end
	end
	return nil
end

--- Every mission before the boss fight is claimed.
function BossConfig.isUnlocked(data: any, boss: BossInfo): boolean
	local state = data and data.NpcQuests and data.NpcQuests[boss.NpcID]
	-- the boss mission (the chain's last) has been reached
	return state ~= nil and (state.Step or 1) >= QuestConfig.chainLength(boss.NpcID)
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
