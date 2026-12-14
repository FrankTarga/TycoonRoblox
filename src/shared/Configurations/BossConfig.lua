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

export type BossInfo = {
	BossID: string,
	NpcID: string,
	DinosaurID: string,
	Name: string,
	Health: number,           -- hits to win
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
	Reach: number,            -- how far past the body the shovel reaches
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
		Health = 9,
		Hearts = 3,
		Telegraph = 1.6,
		TelegraphStep = 0.2,
		MinTelegraph = 1.1,
		TiredSeconds = 5,
		HitsPerTired = 3,
		HitCooldown = 0.35,
		RetrySeconds = 30,
		ModelLength = 26,
		BodyRadius = 7,
		Reach = 7,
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
