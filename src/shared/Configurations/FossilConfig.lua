--!strict
--[[
	FossilConfig
	Centralized fossil definitions.
	Each fossil maps to a DinosaurID — a single fossil part is enough
	to identify a dinosaur and generate its corresponding DNA.
]]

local FossilConfig = {}

export type FossilInfo = {
	FossilID: string,
	Name: string,
	Rarity: string,       -- Must match a key in RarityConfig.Rarities
	DinosaurID: string,    -- Which dinosaur this fossil produces DNA for
	Value: number,         -- Base sell value
	Icon: string,          -- Asset ID for UI
	ModelName: string,     -- Name of the 3D model in Assets
	Description: string,
}

FossilConfig.Fossils = {
	TREX_TOOTH = {
		FossilID = "TREX_TOOTH",
		Name = "T-Rex Tooth",
		Rarity = "Common",
		DinosaurID = "TREX",
		Value = 5,
		Icon = "rbxassetid://0",
		ModelName = "TRexToothModel",
		Description = "A massive fossilized tooth from a Tyrannosaurus Rex.",
	},
	RAPTOR_CLAW = {
		FossilID = "RAPTOR_CLAW",
		Name = "Velociraptor Claw",
		Rarity = "Uncommon",
		DinosaurID = "VELOCIRAPTOR",
		Value = 15,
		Icon = "rbxassetid://0",
		ModelName = "RaptorClawModel",
		Description = "A sickle-shaped predatory claw from a nimble Velociraptor.",
	},
	TRICERATOPS_HORN = {
		FossilID = "TRICERATOPS_HORN",
		Name = "Triceratops Horn",
		Rarity = "Rare",
		DinosaurID = "TRICERATOPS",
		Value = 35,
		Icon = "rbxassetid://0",
		ModelName = "TriceratopsHornModel",
		Description = "A formidable brow horn preserved from a giant Triceratops.",
	},
	SPINOSAURUS_SPINE = {
		FossilID = "SPINOSAURUS_SPINE",
		Name = "Spinosaurus Neural Spine",
		Rarity = "Epic",
		DinosaurID = "SPINOSAURUS",
		Value = 80,
		Icon = "rbxassetid://0",
		ModelName = "SpinosaurusSpineModel",
		Description = "An immense vertebral sail spine from an amphibious super-predator.",
	},
	STEGOSAURUS_PLATE = {
		FossilID = "STEGOSAURUS_PLATE",
		Name = "Stegosaurus Plate",
		Rarity = "Common",
		DinosaurID = "STEGOSAURUS",
		Value = 6,
		Icon = "rbxassetid://0",
		ModelName = "StegosaurusPlateModel",
		Description = "A broad back plate etched with grooves where blood vessels ran.",
	},
	PARASAUROLOPHUS_CREST = {
		FossilID = "PARASAUROLOPHUS_CREST",
		Name = "Parasaurolophus Crest",
		Rarity = "Common",
		DinosaurID = "PARASAUROLOPHUS",
		Value = 7,
		Icon = "rbxassetid://0",
		ModelName = "ParasaurolophusCrestModel",
		Description = "A long, hollow skull crest curving backwards like a horn.",
	},
	DILOPHOSAURUS_CREST = {
		FossilID = "DILOPHOSAURUS_CREST",
		Name = "Dilophosaurus Double Crest",
		Rarity = "Uncommon",
		DinosaurID = "DILOPHOSAURUS",
		Value = 18,
		Icon = "rbxassetid://0",
		ModelName = "DilophosaurusCrestModel",
		Description = "A skull fragment topped by two thin, parallel bony crests.",
	},
	PACHYCEPHALOSAURUS_DOME = {
		FossilID = "PACHYCEPHALOSAURUS_DOME",
		Name = "Pachycephalosaurus Skull Dome",
		Rarity = "Rare",
		DinosaurID = "PACHYCEPHALOSAURUS",
		Value = 32,
		Icon = "rbxassetid://0",
		ModelName = "PachycephalosaurusDomeModel",
		Description = "A thick bony dome ringed with knobs, built for head-butting.",
	},
	PROTOCERATOPS_FRILL = {
		FossilID = "PROTOCERATOPS_FRILL",
		Name = "Protoceratops Frill",
		Rarity = "Common",
		DinosaurID = "PROTOCERATOPS",
		Value = 8,
		Icon = "rbxassetid://0",
		ModelName = "ProtoceratopsFrillModel",
		Description = "A fan-shaped neck frill of thin bone with a scalloped edge.",
	},
	OVIRAPTOR_BEAK = {
		FossilID = "OVIRAPTOR_BEAK",
		Name = "Oviraptor Beak",
		Rarity = "Uncommon",
		DinosaurID = "OVIRAPTOR",
		Value = 22,
		Icon = "rbxassetid://0",
		ModelName = "OviraptorBeakModel",
		Description = "A short, deep toothless beak topped by a rounded crest.",
	},
	CARNOTAURUS_HORN = {
		FossilID = "CARNOTAURUS_HORN",
		Name = "Carnotaurus Horn",
		Rarity = "Rare",
		DinosaurID = "CARNOTAURUS",
		Value = 38,
		Icon = "rbxassetid://0",
		ModelName = "CarnotaurusHornModel",
		Description = "A thick, stubby brow horn from a horned desert hunter.",
	},
	PACHYRHINOSAURUS_BOSS = {
		FossilID = "PACHYRHINOSAURUS_BOSS",
		Name = "Pachyrhinosaurus Nose Boss",
		Rarity = "Uncommon",
		DinosaurID = "PACHYRHINOSAURUS",
		Value = 26,
		Icon = "rbxassetid://0",
		ModelName = "PachyrhinosaurusBossModel",
		Description = "A thick, flat pad of bone from the snout, built for shoving rivals.",
	},
	TROODON_SKULL = {
		FossilID = "TROODON_SKULL",
		Name = "Troodon Skull",
		Rarity = "Rare",
		DinosaurID = "TROODON",
		Value = 45,
		Icon = "rbxassetid://0",
		ModelName = "TroodonSkullModel",
		Description = "A slender skull with huge eye sockets for hunting in the polar dark.",
	},
	NANUQSAURUS_FANG = {
		FossilID = "NANUQSAURUS_FANG",
		Name = "Nanuqsaurus Fang",
		Rarity = "Epic",
		DinosaurID = "NANUQSAURUS",
		Value = 70,
		Icon = "rbxassetid://0",
		ModelName = "NanuqsaurusFangModel",
		Description = "A pair of serrated fangs still set in a piece of frozen jawbone.",
	},
	ANKYLOSAURUS_CLUB = {
		FossilID = "ANKYLOSAURUS_CLUB",
		Name = "Ankylosaurus Tail Club",
		Rarity = "Uncommon",
		DinosaurID = "ANKYLOSAURUS",
		Value = 20,
		Icon = "rbxassetid://0",
		ModelName = "AnkylosaurusClubModel",
		Description = "A heavy knob of fused bone from an armoured tail.",
	},
	PTERANODON_CREST = {
		FossilID = "PTERANODON_CREST",
		Name = "Pteranodon Crest",
		Rarity = "Rare",
		DinosaurID = "PTERANODON",
		Value = 40,
		Icon = "rbxassetid://0",
		ModelName = "PteranodonCrestModel",
		Description = "A long, thin head crest from a soaring Pteranodon.",
	},
	BRACHIOSAURUS_VERTEBRA = {
		FossilID = "BRACHIOSAURUS_VERTEBRA",
		Name = "Brachiosaurus Neck Vertebra",
		Rarity = "Legendary",
		DinosaurID = "BRACHIOSAURUS",
		Value = 150,
		Icon = "rbxassetid://0",
		ModelName = "BrachiosaurusVertebraModel",
		Description = "A colossal neck bone from one of the tallest animals ever.",
	},
	MOSASAURUS_JAW = {
		FossilID = "MOSASAURUS_JAW",
		Name = "Mosasaurus Jaw",
		Rarity = "Mythic",
		DinosaurID = "MOSASAURUS",
		Value = 300,
		Icon = "rbxassetid://0",
		ModelName = "MosasaurusJawModel",
		Description = "A fearsome jawbone lined with conical teeth.",
	},
	-- Volcanic Ridge species
	KENTROSAURUS_SPIKE = {
		FossilID = "KENTROSAURUS_SPIKE",
		Name = "Kentrosaurus Spike",
		Rarity = "Uncommon",
		DinosaurID = "KENTROSAURUS",
		Value = 28,
		Icon = "rbxassetid://0",
		ModelName = "KentrosaurusSpikeModel",
		Description = "A long shoulder spike, scorched black at the base by ancient lava.",
	},
	ALLOSAURUS_SKULL = {
		FossilID = "ALLOSAURUS_SKULL",
		Name = "Allosaurus Skull",
		Rarity = "Rare",
		DinosaurID = "ALLOSAURUS",
		Value = 50,
		Icon = "rbxassetid://0",
		ModelName = "AllosaurusSkullModel",
		Description = "A big-jawed hunter's skull with two little horns above the eyes.",
	},
	THERIZINOSAURUS_CLAW = {
		FossilID = "THERIZINOSAURUS_CLAW",
		Name = "Therizinosaurus Claw",
		Rarity = "Epic",
		DinosaurID = "THERIZINOSAURUS",
		Value = 85,
		Icon = "rbxassetid://0",
		ModelName = "TherizinosaurusClawModel",
		Description = "A scythe-shaped claw longer than your arm, from a gentle plant-eater.",
	},
	GIGANOTOSAURUS_FEMUR = {
		FossilID = "GIGANOTOSAURUS_FEMUR",
		Name = "Giganotosaurus Femur",
		Rarity = "Legendary",
		DinosaurID = "GIGANOTOSAURUS",
		Value = 170,
		Icon = "rbxassetid://0",
		ModelName = "GiganotosaurusFemurModel",
		Description = "The thigh bone of one of the largest hunters that ever walked.",
	},
	-- Beginner Excavation Site
	IGUANODON_THUMB = {
		FossilID = "IGUANODON_THUMB",
		Name = "Iguanodon Thumb Spike",
		Rarity = "Common",
		DinosaurID = "IGUANODON",
		Value = 7,
		Icon = "rbxassetid://0",
		ModelName = "IguanodonThumbModel",
		Description = "A cone-shaped thumb spike, once mistaken for a nose horn.",
	},
	MAIASAURA_EGG = {
		FossilID = "MAIASAURA_EGG",
		Name = "Maiasaura Egg",
		Rarity = "Uncommon",
		DinosaurID = "MAIASAURA",
		Value = 16,
		Icon = "rbxassetid://0",
		ModelName = "MaiasauraEggModel",
		Description = "A round fossil egg from a nest that a mother dinosaur guarded.",
	},
	-- Desert Canyon
	GALLIMIMUS_FOOT = {
		FossilID = "GALLIMIMUS_FOOT",
		Name = "Gallimimus Foot",
		Rarity = "Common",
		DinosaurID = "GALLIMIMUS",
		Value = 9,
		Icon = "rbxassetid://0",
		ModelName = "GallimimusFootModel",
		Description = "A light three-toed foot built for sprinting over sand.",
	},
	OURANOSAURUS_SAIL = {
		FossilID = "OURANOSAURUS_SAIL",
		Name = "Ouranosaurus Sail Spine",
		Rarity = "Rare",
		DinosaurID = "OURANOSAURUS",
		Value = 40,
		Icon = "rbxassetid://0",
		ModelName = "OuranosaurusSailModel",
		Description = "A row of tall back spines that once held up a desert sail.",
	},
	-- Frozen Tundra
	EDMONTOSAURUS_TEETH = {
		FossilID = "EDMONTOSAURUS_TEETH",
		Name = "Edmontosaurus Tooth Battery",
		Rarity = "Uncommon",
		DinosaurID = "EDMONTOSAURUS",
		Value = 27,
		Icon = "rbxassetid://0",
		ModelName = "EdmontosaurusTeethModel",
		Description = "A block of jaw packed with rows of grinding teeth.",
	},
	CRYOLOPHOSAURUS_CREST = {
		FossilID = "CRYOLOPHOSAURUS_CREST",
		Name = "Cryolophosaurus Crest",
		Rarity = "Epic",
		DinosaurID = "CRYOLOPHOSAURUS",
		Value = 72,
		Icon = "rbxassetid://0",
		ModelName = "CryolophosaurusCrestModel",
		Description = "A wavy bony crest that sat across the top of the skull.",
	},
} :: { [string]: FossilInfo }

--- Returns a single fossil definition by ID, or nil.
function FossilConfig.getFossil(fossilID: string): FossilInfo?
	return FossilConfig.Fossils[fossilID]
end

--- Returns all fossils that produce DNA for the given dinosaur.
function FossilConfig.getFossilsByDinosaur(dinosaurID: string): { FossilInfo }
	local result: { FossilInfo } = {}
	for _, fossil in FossilConfig.Fossils do
		if fossil.DinosaurID == dinosaurID then
			table.insert(result, fossil)
		end
	end
	return result
end

--- Returns all fossils of a given rarity.
function FossilConfig.getFossilsByRarity(rarity: string): { FossilInfo }
	local result: { FossilInfo } = {}
	for _, fossil in FossilConfig.Fossils do
		if fossil.Rarity == rarity then
			table.insert(result, fossil)
		end
	end
	return result
end

--- Returns a flat list of all FossilIDs.
function FossilConfig.getAllFossilIDs(): { string }
	local ids: { string } = {}
	for id in FossilConfig.Fossils do
		table.insert(ids, id)
	end
	return ids
end

return FossilConfig

