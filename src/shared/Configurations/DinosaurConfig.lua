--!strict
--[[
	DinosaurConfig
	Centralized dinosaur definitions.
	Each dinosaur has unique income, rarity, and incubation values.
]]

local DinosaurConfig = {}

export type DinosaurInfo = {
	DinosaurID: string,
	Name: string,
	Rarity: string,          -- Must match a key in RarityConfig.Rarities
	BaseIncome: number,      -- Income per collection cycle
	IncubationTime: number,  -- Seconds to incubate from DNA
	ModelName: string,       -- Legacy name; the model is ReplicatedStorage.Assets.Dinosaurs.<DinosaurID> (DinoModels)
	Icon: string,            -- Hotbar picture (thumbnail of the published model asset)
	Description: string,
}

DinosaurConfig.Dinosaurs = {
	TREX = {
		DinosaurID = "TREX",
		Name = "Tyrannosaurus Rex",
		Rarity = "Mythic",
		BaseIncome = 250,
		IncubationTime = 30,
		ModelName = "TRexModel",
		Icon = "rbxthumb://type=Asset&id=118316594436446&w=150&h=150",
		Description = "The king of dinosaurs, found only deep in the Volcanic Ridge.",
	},
	VELOCIRAPTOR = {
		DinosaurID = "VELOCIRAPTOR",
		Name = "Velociraptor",
		Rarity = "Epic",
		BaseIncome = 49,
		IncubationTime = 40,
		ModelName = "VelociraptorModel",
		Icon = "rbxthumb://type=Asset&id=133381944102675&w=150&h=150",
		Description = "A swift and cunning hunter with sharp claws.",
	},
	TRICERATOPS = {
		DinosaurID = "TRICERATOPS",
		Name = "Triceratops",
		Rarity = "Epic",
		BaseIncome = 70,
		IncubationTime = 50,
		ModelName = "TriceratopsModel",
		Icon = "rbxthumb://type=Asset&id=110648543388573&w=150&h=150",
		Description = "A mighty three-horned herbivore with strong crowd appeal.",
	},
	SPINOSAURUS = {
		DinosaurID = "SPINOSAURUS",
		Name = "Spinosaurus",
		Rarity = "Epic",
		BaseIncome = 90,
		IncubationTime = 75,
		ModelName = "SpinosaurusModel",
		Icon = "rbxthumb://type=Asset&id=97879438727570&w=150&h=150",
		Description = "An apex predatory leviathan with an imposing sail.",
	},
	STEGOSAURUS = {
		DinosaurID = "STEGOSAURUS",
		Name = "Stegosaurus",
		Rarity = "Rare",
		BaseIncome = 23,
		IncubationTime = 32,
		ModelName = "StegosaurusModel",
		Icon = "rbxthumb://type=Asset&id=132871669951212&w=150&h=150",
		Description = "A gentle giant with two rows of back plates and a spiked tail.",
	},
	PARASAUROLOPHUS = {
		DinosaurID = "PARASAUROLOPHUS",
		Name = "Parasaurolophus",
		Rarity = "Common",
		BaseIncome = 12,
		IncubationTime = 34,
		ModelName = "ParasaurolophusModel",
		Icon = "rbxthumb://type=Asset&id=125506228083111&w=150&h=150",
		Description = "A herbivore that trumpets through its long, curved head crest.",
	},
	DILOPHOSAURUS = {
		DinosaurID = "DILOPHOSAURUS",
		Name = "Dilophosaurus",
		Rarity = "Epic",
		BaseIncome = 35,
		IncubationTime = 42,
		ModelName = "DilophosaurusModel",
		Icon = "rbxthumb://type=Asset&id=115826746053336&w=150&h=150",
		Description = "A quick predator crowned with a pair of thin head crests.",
	},
	PACHYCEPHALOSAURUS = {
		DinosaurID = "PACHYCEPHALOSAURUS",
		Name = "Pachycephalosaurus",
		Rarity = "Uncommon",
		BaseIncome = 15,
		IncubationTime = 52,
		ModelName = "PachycephalosaurusModel",
		Icon = "rbxthumb://type=Asset&id=79970549862739&w=150&h=150",
		Description = "A head-butting dinosaur with a thick, knobbly skull dome.",
	},
	PROTOCERATOPS = {
		DinosaurID = "PROTOCERATOPS",
		Name = "Protoceratops",
		Rarity = "Common",
		BaseIncome = 15,
		IncubationTime = 36,
		ModelName = "ProtoceratopsModel",
		Icon = "rbxthumb://type=Asset&id=74419839465590&w=150&h=150",
		Description = "A sturdy little desert herbivore with a bony neck frill.",
	},
	OVIRAPTOR = {
		DinosaurID = "OVIRAPTOR",
		Name = "Oviraptor",
		Rarity = "Uncommon",
		BaseIncome = 21,
		IncubationTime = 46,
		ModelName = "OviraptorModel",
		Icon = "rbxthumb://type=Asset&id=125130959257735&w=150&h=150",
		Description = "A feathered nest-guarder with a toothless beak and a rounded crest.",
	},
	CARNOTAURUS = {
		DinosaurID = "CARNOTAURUS",
		Name = "Carnotaurus",
		Rarity = "Epic",
		BaseIncome = 88,
		IncubationTime = 54,
		ModelName = "CarnotaurusModel",
		Icon = "rbxthumb://type=Asset&id=77675415970211&w=150&h=150",
		Description = "A fast horned hunter of the canyons, with tiny arms and a big bite.",
	},
	PACHYRHINOSAURUS = {
		DinosaurID = "PACHYRHINOSAURUS",
		Name = "Pachyrhinosaurus",
		Rarity = "Uncommon",
		BaseIncome = 30,
		IncubationTime = 48,
		ModelName = "PachyrhinosaurusModel",
		Icon = "rbxthumb://type=Asset&id=84316140064104&w=150&h=150",
		Description = "A frost-hardy herd animal that rams through snow with its thick nose boss.",
	},
	TROODON = {
		DinosaurID = "TROODON",
		Name = "Troodon",
		Rarity = "Uncommon",
		BaseIncome = 31,
		IncubationTime = 58,
		ModelName = "TroodonModel",
		Icon = "rbxthumb://type=Asset&id=90469159738579&w=150&h=150",
		Description = "A clever, big-eyed hunter of the long polar night, wrapped in snowy feathers.",
	},
	NANUQSAURUS = {
		DinosaurID = "NANUQSAURUS",
		Name = "Nanuqsaurus",
		Rarity = "Rare",
		BaseIncome = 46,
		IncubationTime = 72,
		ModelName = "NanuqsaurusModel",
		Icon = "rbxthumb://type=Asset&id=87067465084642&w=150&h=150",
		Description = "The 'polar bear lizard': a fluffy arctic tyrannosaur ruling the frozen north.",
	},
	ANKYLOSAURUS = {
		DinosaurID = "ANKYLOSAURUS",
		Name = "Ankylosaurus",
		Rarity = "Rare",
		BaseIncome = 32,
		IncubationTime = 45,
		ModelName = "AnkylosaurusModel",
		Icon = "rbxthumb://type=Asset&id=80320368335093&w=150&h=150",
		Description = "A walking tank covered in armour, swinging a bony tail club.",
	},
	PTERANODON = {
		DinosaurID = "PTERANODON",
		Name = "Pteranodon",
		Rarity = "Uncommon",
		BaseIncome = 38,
		IncubationTime = 55,
		ModelName = "PteranodonModel",
		Icon = "rbxthumb://type=Asset&id=80956469222062&w=150&h=150",
		Description = "A crested flying reptile that rules the icy skies.",
	},
	BRACHIOSAURUS = {
		DinosaurID = "BRACHIOSAURUS",
		Name = "Brachiosaurus",
		Rarity = "Legendary",
		BaseIncome = 120,
		IncubationTime = 110,
		ModelName = "BrachiosaurusModel",
		Icon = "rbxthumb://type=Asset&id=115296055918435&w=150&h=150",
		Description = "A towering giant whose neck reaches above the treetops.",
	},
	MOSASAURUS = {
		DinosaurID = "MOSASAURUS",
		Name = "Mosasaurus",
		Rarity = "Legendary",
		BaseIncome = 150,
		IncubationTime = 150,
		ModelName = "MosasaurusModel",
		Icon = "rbxthumb://type=Asset&id=112163121842645&w=150&h=150",
		Description = "The terror of the ancient seas, with jaws full of teeth.",
	},
	-- Volcanic Ridge species: the strongest of each rarity
	KENTROSAURUS = {
		DinosaurID = "KENTROSAURUS",
		Name = "Kentrosaurus",
		Rarity = "Uncommon",
		BaseIncome = 16,
		IncubationTime = 50,
		ModelName = "KentrosaurusModel",
		Icon = "rbxthumb://type=Asset&id=81899210420152&w=150&h=150",
		Description = "A spiky plant-eater with lava-warm plates that glow in the dark.",
	},
	ALLOSAURUS = {
		DinosaurID = "ALLOSAURUS",
		Name = "Allosaurus",
		Rarity = "Rare",
		BaseIncome = 58,
		IncubationTime = 62,
		ModelName = "AllosaurusModel",
		Icon = "rbxthumb://type=Asset&id=95994273742926&w=150&h=150",
		Description = "A fierce horned hunter that stalks the smoking ridges.",
	},
	THERIZINOSAURUS = {
		DinosaurID = "THERIZINOSAURUS",
		Name = "Therizinosaurus",
		Rarity = "Rare",
		BaseIncome = 34,
		IncubationTime = 80,
		ModelName = "TherizinosaurusModel",
		Icon = "rbxthumb://type=Asset&id=137808776350874&w=150&h=150",
		Description = "A feathered giant with enormous scythe claws, used only to pick leaves.",
	},
	GIGANOTOSAURUS = {
		DinosaurID = "GIGANOTOSAURUS",
		Name = "Giganotosaurus",
		Rarity = "Legendary",
		BaseIncome = 155,
		IncubationTime = 125,
		ModelName = "GiganotosaurusModel",
		Icon = "rbxthumb://type=Asset&id=117291512889274&w=150&h=150",
		Description = "A colossal magma-striped predator, even longer than the T-Rex.",
	},
	-- More Beginner Excavation Site species
	IGUANODON = {
		DinosaurID = "IGUANODON",
		Name = "Iguanodon",
		Rarity = "Common",
		BaseIncome = 10,
		IncubationTime = 33,
		ModelName = "IguanodonModel",
		Icon = "rbxthumb://type=Asset&id=76058126653207&w=150&h=150",
		Description = "A friendly herbivore with a spiky thumb on each hand.",
	},
	MAIASAURA = {
		DinosaurID = "MAIASAURA",
		Name = "Maiasaura",
		Rarity = "Common",
		BaseIncome = 11,
		IncubationTime = 40,
		ModelName = "MaiasauraModel",
		Icon = "rbxthumb://type=Asset&id=98343238757543&w=150&h=150",
		Description = "The 'good mother lizard', a duck-billed dinosaur that cared for its nest.",
	},
	-- More Desert Canyon species
	GALLIMIMUS = {
		DinosaurID = "GALLIMIMUS",
		Name = "Gallimimus",
		Rarity = "Common",
		BaseIncome = 14,
		IncubationTime = 37,
		ModelName = "GallimimusModel",
		Icon = "rbxthumb://type=Asset&id=96884948336383&w=150&h=150",
		Description = "A speedy ostrich-like runner that races across the dunes in flocks.",
	},
	OURANOSAURUS = {
		DinosaurID = "OURANOSAURUS",
		Name = "Ouranosaurus",
		Rarity = "Uncommon",
		BaseIncome = 22,
		IncubationTime = 56,
		ModelName = "OuranosaurusModel",
		Icon = "rbxthumb://type=Asset&id=119383978655114&w=150&h=150",
		Description = "A sail-backed desert herbivore that used its sail to keep cool.",
	},
	-- More Frozen Tundra species
	EDMONTOSAURUS = {
		DinosaurID = "EDMONTOSAURUS",
		Name = "Edmontosaurus",
		Rarity = "Common",
		BaseIncome = 20,
		IncubationTime = 49,
		ModelName = "EdmontosaurusModel",
		Icon = "rbxthumb://type=Asset&id=117893464848559&w=150&h=150",
		Description = "A big herd hadrosaur that chews tough frozen plants with hundreds of teeth.",
	},
	CRYOLOPHOSAURUS = {
		DinosaurID = "CRYOLOPHOSAURUS",
		Name = "Cryolophosaurus",
		Rarity = "Rare",
		BaseIncome = 47,
		IncubationTime = 74,
		ModelName = "CryolophosaurusModel",
		Icon = "rbxthumb://type=Asset&id=82880705440144&w=150&h=150",
		Description = "The 'frozen crested lizard', an icy hunter with a curly crest.",
	},
} :: { [string]: DinosaurInfo }

--- Returns a single dinosaur definition by ID, or nil.
function DinosaurConfig.getDinosaur(dinosaurID: string): DinosaurInfo?
	return DinosaurConfig.Dinosaurs[dinosaurID]
end

--- Dinosaur Index: money paid once, the first time this species is placed in a cage.
function DinosaurConfig.getDiscoveryReward(dinosaurID: string): number
	local dino = DinosaurConfig.Dinosaurs[dinosaurID]
	if not dino then return 0 end
	local EconomyConfig = require(script.Parent.EconomyConfig)
	return math.floor(dino.BaseIncome * EconomyConfig.DiscoveryRewardMultiplier)
end

--- Dinosaur Index: XP paid once with the discovery reward (by rarity, before the XP upgrade).
function DinosaurConfig.getDiscoveryXP(dinosaurID: string): number
	local dino = DinosaurConfig.Dinosaurs[dinosaurID]
	if not dino then return 0 end
	local EconomyConfig = require(script.Parent.EconomyConfig)
	return EconomyConfig.DiscoveryXPByRarity[dino.Rarity] or 0
end

--- Returns all dinosaurs of a given rarity.
function DinosaurConfig.getDinosaursByRarity(rarity: string): { DinosaurInfo }
	local result: { DinosaurInfo } = {}
	for _, dino in DinosaurConfig.Dinosaurs do
		if dino.Rarity == rarity then
			table.insert(result, dino)
		end
	end
	return result
end

--- Returns a flat list of all DinosaurIDs.
function DinosaurConfig.getAllDinosaurIDs(): { string }
	local ids: { string } = {}
	for id in DinosaurConfig.Dinosaurs do
		table.insert(ids, id)
	end
	return ids
end

return DinosaurConfig

