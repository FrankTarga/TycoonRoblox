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
NpcConfig.BubbleSeconds = 5
NpcConfig.LockedGreeting = "Unlock the %s first!"

NpcConfig.Npcs = {
	{
		NpcID = "PROF_CROC", Name = "Prof. Croc", Title = "Paleontologist", ZoneID = "BEGINNER_SITE",
		-- at the camp's front, clear of the wheelbarrow, jeep and dirt mounds
		Position = Vector3.new(2, 0, 49), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(205, 180, 120),
		Lines = {
			"Welcome, young digger! Every fossil hides a dinosaur.",
			"Dig a mound, then brush your fossil clean at the Cleaning Station.",
			"Clean fossils go to the DNA Extractor, and the DNA goes to the Incubator.",
			"Put your dinosaurs in the cage: they earn money even while you dig.",
			"Rarer and bigger dinosaurs earn more. Keep digging!",
		},
	},
	{
		NpcID = "MAYA", Name = "Maya", Title = "Desert Explorer", ZoneID = "DESERT_CANYON",
		-- just inside the barrier, beside the unlock console (talkable from outside it)
		Position = Vector3.new(-57.1, 0, 83.7), Facing = Vector3.new(0.965, 0, -0.262),
		Color = Color3.fromRGB(230, 120, 50),
		Lines = {
			"The canyon wind uncovers new bones every day.",
			"Desert species earn more than the ones back at camp.",
			"Rare fossils are hard to find. A better shovel helps!",
		},
	},
	{
		NpcID = "DR_FROST", Name = "Dr. Frost", Title = "Glaciologist", ZoneID = "FROZEN_TUNDRA",
		-- beside the entrance arch, just inside the barrier (talkable from outside it)
		Position = Vector3.new(7, 0, 124), Facing = Vector3.new(0, 0, -1),
		Color = Color3.fromRGB(150, 210, 245),
		Lines = {
			"Careful. The ice keeps its secrets well.",
			"Frozen fossils are rare, but worth the patience.",
			"Three identical dinosaurs make a bigger one at the Merge Station.",
		},
	},
	{
		NpcID = "IGNIS", Name = "Ignis", Title = "Volcanologist", ZoneID = "VOLCANIC_RIDGE",
		-- just inside the barrier, beside the unlock console (talkable from outside it)
		Position = Vector3.new(59.7, 0, 71.9), Facing = Vector3.new(-0.965, 0, -0.262),
		Color = Color3.fromRGB(255, 90, 40),
		Lines = {
			"Feel that heat? The best fossils are right here!",
			"Volcanic dinosaurs are the top earners in any park.",
			"Fill your cage with your best dinosaurs and watch the money roll in!",
		},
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
