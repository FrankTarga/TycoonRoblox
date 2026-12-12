--!strict
--[[
	NpcConfig
	The four humanoid NPCs, one per dig zone. Their models are AI-generated MeshPart
	models in ReplicatedStorage.Assets.Npcs.<NpcID> (only in the place file): pivot at the
	feet, facing −Z, parts Head, Torso, LeftArm/RightArm, LeftLeg/RightLeg, Hat or Hair,
	Accessory; attribute SourceAssetId = the published model.

	NpcService (server) clones each one into Workspace.Npcs at server start (nothing is
	saved in the map). Its spot: the marker Workspace.NpcSpots.<NpcID> if the map has one
	(drag and turn it in Studio; its front face is the way the NPC looks), else Position /
	Facing below. NpcController (client) adds the name tag, the
	lock marker and the speech bubble. A zone NPC is locked for a player until the zone is
	in their UnlockedZones: it only says LockedGreeting.
]]

local NpcConfig = {}

export type NpcInfo = {
	NpcID: string,
	Name: string,
	Title: string,
	ZoneID: string,
	Position: Vector3, -- feet, X/Z (Y comes from the ground below); fallback when the
	Facing: Vector3,   -- the way the NPC looks;                    map has no marker
	Color: Color3,     -- name tag accent, the NPC's main colour
	Lines: { string },
}

NpcConfig.TalkDistance = 10
NpcConfig.BubbleSeconds = 3
-- %s = the zone's name; kept short like every line below (one glance to read)
NpcConfig.LockedGreeting = "Unlock %s first!"

NpcConfig.Npcs = {
	{
		NpcID = "PROF_CROC", Name = "Prof. Croc", Title = "Paleontologist", ZoneID = "BEGINNER_SITE",
		-- at the camp's front, clear of the wheelbarrow, jeep and dirt mounds
		Position = Vector3.new(2, 0, 49), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(205, 180, 120),
		Lines = {
			"Welcome, digger!",
			"Dig, clean, hatch!",
			"Caged dinos earn cash.",
		},
	},
	{
		NpcID = "MAYA", Name = "Maya", Title = "Desert Explorer", ZoneID = "DESERT_CANYON",
		-- just inside the barrier, beside the unlock console (talkable from outside it)
		Position = Vector3.new(-57.1, 0, 83.7), Facing = Vector3.new(0.965, 0, -0.262),
		Color = Color3.fromRGB(230, 120, 50),
		Lines = {
			"Welcome to the canyon!",
			"Better shovel, rarer bones.",
		},
	},
	{
		NpcID = "DR_FROST", Name = "Dr. Frost", Title = "Glaciologist", ZoneID = "FROZEN_TUNDRA",
		-- beside the entrance arch, just inside the barrier (talkable from outside it)
		Position = Vector3.new(7, 0, 124), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(150, 210, 245),
		Lines = {
			"Stay warm out here.",
			"Merge 3 for a bigger one.",
		},
	},
	{
		NpcID = "IGNIS", Name = "Ignis", Title = "Volcanologist", ZoneID = "VOLCANIC_RIDGE",
		-- just inside the barrier, beside the unlock console (talkable from outside it)
		Position = Vector3.new(59.7, 0, 71.9), Facing = Vector3.new(-0.965, 0, -0.262),
		Color = Color3.fromRGB(255, 90, 40),
		Lines = {
			"Feel that heat?",
			"Volcanic dinos earn the most!",
		},
	},
	-- World 2: no models yet (NpcService warns and skips an NPC without one). Positions are
	-- first guesses next to each area's unlock console on the island; a Workspace.NpcSpots marker overrides them.
	{
		NpcID = "CAPT_CORAL", Name = "Captain Coral", Title = "Sea Explorer", ZoneID = "CORAL_LAGOON",
		Position = Vector3.new(705, 0, 33), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(40, 190, 210),
		Lines = { "Smell that salt air?", "Wings above, giants below!" },
	},
	{
		NpcID = "DR_GALE", Name = "Dr. Gale", Title = "Pterosaur Expert", ZoneID = "SKYREACH_CLIFFS",
		Position = Vector3.new(640, 0, 79.5), Facing = Vector3.new(0.75, 0, -0.66),
		Color = Color3.fromRGB(190, 205, 235),
		Lines = { "Mind the wind up here!", "Look up. Way up." },
	},
	{
		NpcID = "ABYSSA", Name = "Abyssa", Title = "Deep-Sea Diver", ZoneID = "ABYSSAL_TRENCH",
		Position = Vector3.new(760, 0, 79.5), Facing = Vector3.new(-0.75, 0, -0.66),
		Color = Color3.fromRGB(60, 90, 190),
		Lines = { "It gets dark down there.", "Big teeth, bigger bones." },
	},
	{
		NpcID = "ADMIRAL_TIDE", Name = "Admiral Tide", Title = "Leviathan Hunter", ZoneID = "LEVIATHANS_REACH",
		Position = Vector3.new(705, 0, 136), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(30, 140, 150),
		Lines = { "The Megalodon waits.", "Only the bold dig here." },
	},
} :: { NpcInfo }

function NpcConfig.getNpc(npcId: string): NpcInfo?
	for _, npc in NpcConfig.Npcs do
		if npc.NpcID == npcId then
			return npc
		end
	end
	return nil
end

return NpcConfig
