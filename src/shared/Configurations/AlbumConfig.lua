--!strict
--[[
	AlbumConfig
	Variant Album of the Dinosaur Index: for every species, the sizes (Small … Colossal)
	and skins (Normal … Prismatic) the player has put in a cage. The Merge Station
	(3 of a species → a chance of a tier higher) is the way to fill the rare ones.

	Rewards (CageService.registerVariant, each paid once):
	  - every new size or skin of a species      → VariantMoney × BaseIncome + VariantXP
	  - all 6 sizes of a species (Sizes row)     → SizesRowMoney × BaseIncome + XP
	  - all 5 skins of a species (Skins row)     → SkinsRowMoney × BaseIncome + XP
	  - both rows = Species Mastery              → MasterMoney × BaseIncome + XP,
	    that species earns MasteryIncomeBonus more forever, and the Roblox badge in
	    BadgeIds[DinosaurID] (0 = no badge yet).

	Saved as PlayerData.IndexAlbum[DinosaurID] = { Sizes = { [size] = true },
	Skins = { [skin] = true }, Claimed = { Sizes = true?, Skins = true?, Master = true? } }.
]]

local AlbumConfig = {}

AlbumConfig.VariantMoney = 5
AlbumConfig.VariantXP = 60
AlbumConfig.SizesRowMoney = 150
AlbumConfig.SkinsRowMoney = 200
AlbumConfig.MasterMoney = 400
-- XP of the rows, as a share of the species' discovery XP (DinosaurConfig.getDiscoveryXP)
AlbumConfig.SizesRowXPShare = 0.5
AlbumConfig.SkinsRowXPShare = 0.75
AlbumConfig.MasterXPShare = 1.5
AlbumConfig.MasteryIncomeBonus = 0.25 -- +25% income for a mastered species

-- Roblox badge per mastered species. Create the badges on the Creator Dashboard
-- (Experience → Engagement → Badges) and paste each id here; 0 = not created yet.
AlbumConfig.BadgeIds = {
	TREX = 0, VELOCIRAPTOR = 0, TRICERATOPS = 0, SPINOSAURUS = 0,
	STEGOSAURUS = 0, PARASAUROLOPHUS = 0, DILOPHOSAURUS = 0, PACHYCEPHALOSAURUS = 0,
	PROTOCERATOPS = 0, OVIRAPTOR = 0, CARNOTAURUS = 0,
	PACHYRHINOSAURUS = 0, TROODON = 0, NANUQSAURUS = 0,
	ANKYLOSAURUS = 0, PTERANODON = 0, BRACHIOSAURUS = 0, MOSASAURUS = 0,
	ALLOSAURUS = 0, KENTROSAURUS = 0, THERIZINOSAURUS = 0, GIGANOTOSAURUS = 0,
	IGUANODON = 0, MAIASAURA = 0, GALLIMIMUS = 0, OURANOSAURUS = 0, EDMONTOSAURUS = 0, CRYOLOPHOSAURUS = 0,
	-- World 2
	NOTHOSAURUS = 0, PLACODUS = 0, PTERODACTYLUS = 0, ICHTHYOSAURUS = 0, RHAMPHORHYNCHUS = 0,
	ARCHELON = 0, PLESIOSAURUS = 0, DIMORPHODON = 0, TAPEJARA = 0, NYCTOSAURUS = 0,
	ANHANGUERA = 0, TROPEOGNATHUS = 0, HESPERORNIS = 0, HATZEGOPTERYX = 0, OPHTHALMOSAURUS = 0,
	XIPHACTINUS = 0, METRIORHYNCHUS = 0, DUNKLEOSTEUS = 0, ELASMOSAURUS = 0, SHONISAURUS = 0,
	KRONOSAURUS = 0, PLATECARPUS = 0, TYLOSAURUS = 0, LIOPLEURODON = 0, BASILOSAURUS = 0,
	DEINOSUCHUS = 0, QUETZALCOATLUS = 0, MEGALODON = 0,
} :: { [string]: number }

export type Entry = {
	Sizes: { [string]: boolean },
	Skins: { [string]: boolean },
	Claimed: { [string]: boolean },
}

local VariantConfig = require(script.Parent.VariantConfig)

local function names(list: { any }): { string }
	local out = {}
	for _, info in list do
		table.insert(out, info.Name)
	end
	return out
end

-- Size names in order (Small … Colossal) and skin names (Normal … Prismatic)
AlbumConfig.Sizes = names(VariantConfig.SizeOrder)
AlbumConfig.Skins = names(VariantConfig.SkinOrder)

function AlbumConfig.count(set: { [string]: boolean }?, names: { string }): number
	local n = 0
	if set then
		for _, name in names do
			if set[name] then n += 1 end
		end
	end
	return n
end

function AlbumConfig.isSizesComplete(entry: Entry?): boolean
	return entry ~= nil and AlbumConfig.count(entry.Sizes, AlbumConfig.Sizes) == #AlbumConfig.Sizes
end

function AlbumConfig.isSkinsComplete(entry: Entry?): boolean
	return entry ~= nil and AlbumConfig.count(entry.Skins, AlbumConfig.Skins) == #AlbumConfig.Skins
end

function AlbumConfig.isMastered(entry: Entry?): boolean
	return AlbumConfig.isSizesComplete(entry) and AlbumConfig.isSkinsComplete(entry)
end

--- Income multiplier of a species for a player (1 + bonus once mastered).
function AlbumConfig.incomeMultiplier(data: any, dinosaurId: string?): number
	local album = data and data.IndexAlbum
	local entry = album and dinosaurId and album[dinosaurId]
	return if entry and entry.Claimed and entry.Claimed.Master then 1 + AlbumConfig.MasteryIncomeBonus else 1
end

--- Money and XP (before the XP upgrade) of a reward: "Variant", "Sizes", "Skins" or "Master".
function AlbumConfig.getReward(kind: string, baseIncome: number, discoveryXP: number): (number, number)
	if kind == "Variant" then
		return math.floor(baseIncome * AlbumConfig.VariantMoney), AlbumConfig.VariantXP
	elseif kind == "Sizes" then
		return math.floor(baseIncome * AlbumConfig.SizesRowMoney), math.floor(discoveryXP * AlbumConfig.SizesRowXPShare)
	elseif kind == "Skins" then
		return math.floor(baseIncome * AlbumConfig.SkinsRowMoney), math.floor(discoveryXP * AlbumConfig.SkinsRowXPShare)
	elseif kind == "Master" then
		return math.floor(baseIncome * AlbumConfig.MasterMoney), math.floor(discoveryXP * AlbumConfig.MasterXPShare)
	end
	return 0, 0
end

return AlbumConfig
