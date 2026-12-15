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
	-- World 2: seas and skies
	NOTHOSAURUS = {
		DinosaurID = "NOTHOSAURUS",
		Name = "Nothosaurus",
		Rarity = "Common",
		BaseIncome = 90,
		IncubationTime = 30,
		ModelName = "NothosaurusModel",
		Icon = "rbxthumb://type=Asset&id=74817189179590&w=150&h=150",
		Description = "Fish-trapping shoreline swimmer with a long, tooth-lined snout.",
	},
	PLACODUS = {
		DinosaurID = "PLACODUS",
		Name = "Placodus",
		Rarity = "Common",
		BaseIncome = 95,
		IncubationTime = 30,
		ModelName = "PlacodusModel",
		Icon = "rbxthumb://type=Asset&id=74261247173162&w=150&h=150",
		Description = "A stocky shellfish-cracker that paddles through warm shallows.",
	},
	PTERODACTYLUS = {
		DinosaurID = "PTERODACTYLUS",
		Name = "Pterodactylus",
		Rarity = "Common",
		BaseIncome = 100,
		IncubationTime = 30,
		ModelName = "PterodactylusModel",
		Icon = "rbxthumb://type=Asset&id=86713635319100&w=150&h=150",
		Description = "A small flying reptile that glides over the lagoon.",
	},
	ICHTHYOSAURUS = {
		DinosaurID = "ICHTHYOSAURUS",
		Name = "Ichthyosaurus",
		Rarity = "Uncommon",
		BaseIncome = 140,
		IncubationTime = 40,
		ModelName = "IchthyosaurusModel",
		Icon = "rbxthumb://type=Asset&id=90182862868207&w=150&h=150",
		Description = "A dolphin-shaped swimmer built for speed.",
	},
	RHAMPHORHYNCHUS = {
		DinosaurID = "RHAMPHORHYNCHUS",
		Name = "Rhamphorhynchus",
		Rarity = "Uncommon",
		BaseIncome = 145,
		IncubationTime = 40,
		ModelName = "RhamphorhynchusModel",
		Icon = "rbxthumb://type=Asset&id=79200581497489&w=150&h=150",
		Description = "A long-tailed flyer that steers with a diamond rudder.",
	},
	ARCHELON = {
		DinosaurID = "ARCHELON",
		Name = "Archelon",
		Rarity = "Rare",
		BaseIncome = 210,
		IncubationTime = 50,
		ModelName = "ArchelonModel",
		Icon = "rbxthumb://type=Asset&id=78999129344726&w=150&h=150",
		Description = "The biggest sea turtle ever, with a leathery shell.",
	},
	PLESIOSAURUS = {
		DinosaurID = "PLESIOSAURUS",
		Name = "Plesiosaurus",
		Rarity = "Epic",
		BaseIncome = 320,
		IncubationTime = 75,
		ModelName = "PlesiosaurusModel",
		Icon = "rbxthumb://type=Asset&id=75439071421194&w=150&h=150",
		Description = "A long-necked swimmer, the legend of the lagoon.",
	},
	DIMORPHODON = {
		DinosaurID = "DIMORPHODON",
		Name = "Dimorphodon",
		Rarity = "Common",
		BaseIncome = 140,
		IncubationTime = 30,
		ModelName = "DimorphodonModel",
		Icon = "rbxthumb://type=Asset&id=118986213728587&w=150&h=150",
		Description = "A puffin-faced flyer with two kinds of teeth.",
	},
	TAPEJARA = {
		DinosaurID = "TAPEJARA",
		Name = "Tapejara",
		Rarity = "Common",
		BaseIncome = 150,
		IncubationTime = 30,
		ModelName = "TapejaraModel",
		Icon = "rbxthumb://type=Asset&id=74642371084275&w=150&h=150",
		Description = "A flyer with a huge sail-like head crest.",
	},
	NYCTOSAURUS = {
		DinosaurID = "NYCTOSAURUS",
		Name = "Nyctosaurus",
		Rarity = "Uncommon",
		BaseIncome = 215,
		IncubationTime = 40,
		ModelName = "NyctosaurusModel",
		Icon = "rbxthumb://type=Asset&id=74520712006258&w=150&h=150",
		Description = "A toothless glider with an antler-like crest.",
	},
	ANHANGUERA = {
		DinosaurID = "ANHANGUERA",
		Name = "Anhanguera",
		Rarity = "Uncommon",
		BaseIncome = 225,
		IncubationTime = 40,
		ModelName = "AnhangueraModel",
		Icon = "rbxthumb://type=Asset&id=97294363415325&w=150&h=150",
		Description = "A fish-snatching flyer with a spoon-tipped beak.",
	},
	TROPEOGNATHUS = {
		DinosaurID = "TROPEOGNATHUS",
		Name = "Tropeognathus",
		Rarity = "Rare",
		BaseIncome = 325,
		IncubationTime = 50,
		ModelName = "TropeognathusModel",
		Icon = "rbxthumb://type=Asset&id=74485626043256&w=150&h=150",
		Description = "A huge flyer with a keel on its snout and chin.",
	},
	HESPERORNIS = {
		DinosaurID = "HESPERORNIS",
		Name = "Hesperornis",
		Rarity = "Rare",
		BaseIncome = 335,
		IncubationTime = 50,
		ModelName = "HesperornisModel",
		Icon = "rbxthumb://type=Asset&id=130808617185592&w=150&h=150",
		Description = "A wingless diving bird with teeth in its beak.",
	},
	HATZEGOPTERYX = {
		DinosaurID = "HATZEGOPTERYX",
		Name = "Hatzegopteryx",
		Rarity = "Epic",
		BaseIncome = 490,
		IncubationTime = 75,
		ModelName = "HatzegopteryxModel",
		Icon = "rbxthumb://type=Asset&id=98536679163705&w=150&h=150",
		Description = "A giant of the cliffs, as tall as a giraffe.",
	},
	OPHTHALMOSAURUS = {
		DinosaurID = "OPHTHALMOSAURUS",
		Name = "Ophthalmosaurus",
		Rarity = "Common",
		BaseIncome = 210,
		IncubationTime = 30,
		ModelName = "OphthalmosaurusModel",
		Icon = "rbxthumb://type=Asset&id=136287978461361&w=150&h=150",
		Description = "A deep-diving swimmer with enormous eyes.",
	},
	XIPHACTINUS = {
		DinosaurID = "XIPHACTINUS",
		Name = "Xiphactinus",
		Rarity = "Uncommon",
		BaseIncome = 320,
		IncubationTime = 40,
		ModelName = "XiphactinusModel",
		Icon = "rbxthumb://type=Asset&id=81358208018352&w=150&h=150",
		Description = "A giant bulldog-faced fish with long fangs.",
	},
	METRIORHYNCHUS = {
		DinosaurID = "METRIORHYNCHUS",
		Name = "Metriorhynchus",
		Rarity = "Uncommon",
		BaseIncome = 330,
		IncubationTime = 40,
		ModelName = "MetriorhynchusModel",
		Icon = "rbxthumb://type=Asset&id=76282417263287&w=150&h=150",
		Description = "A sea crocodile with flippers and a tail fin.",
	},
	DUNKLEOSTEUS = {
		DinosaurID = "DUNKLEOSTEUS",
		Name = "Dunkleosteus",
		Rarity = "Rare",
		BaseIncome = 480,
		IncubationTime = 50,
		ModelName = "DunkleosteusModel",
		Icon = "rbxthumb://type=Asset&id=98894389678353&w=150&h=150",
		Description = "An armored fish with a bite like shears.",
	},
	ELASMOSAURUS = {
		DinosaurID = "ELASMOSAURUS",
		Name = "Elasmosaurus",
		Rarity = "Rare",
		BaseIncome = 495,
		IncubationTime = 50,
		ModelName = "ElasmosaurusModel",
		Icon = "rbxthumb://type=Asset&id=122251614459820&w=150&h=150",
		Description = "A swimmer whose neck is longer than the rest of its body.",
	},
	SHONISAURUS = {
		DinosaurID = "SHONISAURUS",
		Name = "Shonisaurus",
		Rarity = "Epic",
		BaseIncome = 735,
		IncubationTime = 75,
		ModelName = "ShonisaurusModel",
		Icon = "rbxthumb://type=Asset&id=130695982960967&w=150&h=150",
		Description = "A bus-sized ichthyosaur from the deep.",
	},
	KRONOSAURUS = {
		DinosaurID = "KRONOSAURUS",
		Name = "Kronosaurus",
		Rarity = "Legendary",
		BaseIncome = 1260,
		IncubationTime = 100,
		ModelName = "KronosaurusModel",
		Icon = "rbxthumb://type=Asset&id=91129450209615&w=150&h=150",
		Description = "A short-necked sea monster with a huge head.",
	},
	PLATECARPUS = {
		DinosaurID = "PLATECARPUS",
		Name = "Platecarpus",
		Rarity = "Uncommon",
		BaseIncome = 480,
		IncubationTime = 40,
		ModelName = "PlatecarpusModel",
		Icon = "rbxthumb://type=Asset&id=116062066228450&w=150&h=150",
		Description = "A slim, fast mosasaur with a long tail.",
	},
	TYLOSAURUS = {
		DinosaurID = "TYLOSAURUS",
		Name = "Tylosaurus",
		Rarity = "Rare",
		BaseIncome = 740,
		IncubationTime = 50,
		ModelName = "TylosaurusModel",
		Icon = "rbxthumb://type=Asset&id=85170490078180&w=150&h=150",
		Description = "A giant sea lizard with a bony ram on its snout.",
	},
	LIOPLEURODON = {
		DinosaurID = "LIOPLEURODON",
		Name = "Liopleurodon",
		Rarity = "Epic",
		BaseIncome = 1120,
		IncubationTime = 75,
		ModelName = "LiopleurodonModel",
		Icon = "rbxthumb://type=Asset&id=138305484692286&w=150&h=150",
		Description = "A short-necked ocean hunter with four strong flippers.",
	},
	BASILOSAURUS = {
		DinosaurID = "BASILOSAURUS",
		Name = "Basilosaurus",
		Rarity = "Epic",
		BaseIncome = 1150,
		IncubationTime = 75,
		ModelName = "BasilosaurusModel",
		Icon = "rbxthumb://type=Asset&id=85233804942720&w=150&h=150",
		Description = "A snake-long ancient whale that ruled warm seas.",
	},
	DEINOSUCHUS = {
		DinosaurID = "DEINOSUCHUS",
		Name = "Deinosuchus",
		Rarity = "Legendary",
		BaseIncome = 1920,
		IncubationTime = 100,
		ModelName = "DeinosuchusModel",
		Icon = "rbxthumb://type=Asset&id=118967904778685&w=150&h=150",
		Description = "A crocodile bigger than a bus that hunted dinosaurs.",
	},
	QUETZALCOATLUS = {
		DinosaurID = "QUETZALCOATLUS",
		Name = "Quetzalcoatlus",
		Rarity = "Legendary",
		BaseIncome = 1980,
		IncubationTime = 100,
		ModelName = "QuetzalcoatlusModel",
		Icon = "rbxthumb://type=Asset&id=106652241976024&w=150&h=150",
		Description = "The biggest flying animal ever, as wide as a plane.",
	},
	MEGALODON = {
		DinosaurID = "MEGALODON",
		Name = "Megalodon",
		Rarity = "Mythic",
		BaseIncome = 3200,
		IncubationTime = 120,
		ModelName = "MegalodonModel",
		Icon = "rbxthumb://type=Asset&id=112602165377112&w=150&h=150",
		Description = "The monster shark of the deep, the king of the seas.",
	},
} :: { [string]: DinosaurInfo }

--- Boss rewards (BossConfig). Kept out of Dinosaurs on purpose: they have no fossil, so
--- they stay out of the Index, the Variant Album and every loop over the roster. They
--- cannot be traded, sold or merged (ItemUtils.isBoss).
DinosaurConfig.Bosses = {
	BONE_REX = {
		DinosaurID = "BONE_REX",
		Name = "Bone Rex",
		Rarity = "Legendary",
		-- per income tick, like every species; above the best Beginner Site dinosaur (35)
		BaseIncome = 40,
		IncubationTime = 0,
		ModelName = "BoneRexModel",
		Icon = "rbxthumb://type=Asset&id=73478616198502&w=150&h=150",
		Description = "A living skeleton dug up by Prof. Croc. Beat it to get its egg.",
	},
	-- one boss per NPC; each earns more than the best species of its NPC's area and rivals
	-- the most basic species two areas further on
	DUNE_PHANTOM = {
		DinosaurID = "DUNE_PHANTOM",
		Name = "Dune Phantom",
		Rarity = "Legendary",
		BaseIncome = 55,
		IncubationTime = 0,
		ModelName = "DunePhantomModel",
		Icon = "rbxthumb://type=Asset&id=90002479238347&w=150&h=150",
		Description = "A mummified hunter that wakes in Maya's canyon. Beat it to get its egg.",
	},
	FROST_TITAN = {
		DinosaurID = "FROST_TITAN",
		Name = "Frost Titan",
		Rarity = "Legendary",
		BaseIncome = 135,
		IncubationTime = 0,
		ModelName = "FrostTitanModel",
		Icon = "rbxthumb://type=Asset&id=128759338259315&w=150&h=150",
		Description = "A horned giant grown over with ice. Beat it to get its egg.",
	},
	MAGMA_HORN = {
		DinosaurID = "MAGMA_HORN",
		Name = "Magma Horn",
		Rarity = "Legendary",
		BaseIncome = 280,
		IncubationTime = 0,
		ModelName = "MagmaHornModel",
		Icon = "rbxthumb://type=Asset&id=107940221153770&w=150&h=150",
		Description = "A basalt predator with lava in its veins. Beat it to get its egg.",
	},
	REEF_TYRANT = {
		DinosaurID = "REEF_TYRANT",
		Name = "Reef Tyrant",
		Rarity = "Legendary",
		BaseIncome = 360,
		IncubationTime = 0,
		ModelName = "ReefTyrantModel",
		Icon = "rbxthumb://type=Asset&id=72945857551417&w=150&h=150",
		Description = "A sea-croc giant crowned with coral. Beat it to get its egg.",
	},
	STORM_WING = {
		DinosaurID = "STORM_WING",
		Name = "Storm Wing",
		Rarity = "Legendary",
		BaseIncome = 550,
		IncubationTime = 0,
		ModelName = "StormWingModel",
		Icon = "rbxthumb://type=Asset&id=75564454656927&w=150&h=150",
		Description = "The pterosaur that rides the cliff storms. Beat it to get its egg.",
	},
	ABYSS_MAW = {
		DinosaurID = "ABYSS_MAW",
		Name = "Abyss Maw",
		Rarity = "Legendary",
		BaseIncome = 1400,
		IncubationTime = 0,
		ModelName = "AbyssMawModel",
		Icon = "rbxthumb://type=Asset&id=115885441083924&w=150&h=150",
		Description = "An armoured jaw from the bottom of the trench. Beat it to get its egg.",
	},
	LEVIATHAN_KING = {
		DinosaurID = "LEVIATHAN_KING",
		Name = "Leviathan King",
		Rarity = "Legendary",
		BaseIncome = 3600,
		IncubationTime = 0,
		ModelName = "LeviathanKingModel",
		Icon = "rbxthumb://type=Asset&id=99885694121365&w=150&h=150",
		Description = "The crowned king of the deep. Beat it to get its egg.",
	},
} :: { [string]: DinosaurInfo }

function DinosaurConfig.isBoss(dinosaurID: string): boolean
	return DinosaurConfig.Bosses[dinosaurID] ~= nil
end

--- Returns a single dinosaur definition by ID (boss rewards included), or nil.
function DinosaurConfig.getDinosaur(dinosaurID: string): DinosaurInfo?
	return DinosaurConfig.Dinosaurs[dinosaurID] or DinosaurConfig.Bosses[dinosaurID]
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

