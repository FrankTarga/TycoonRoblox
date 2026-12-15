--!strict
--[[
	QuestConfig
	NPC missions: each zone NPC (NpcConfig) gives a chain of 6 missions, one at a time; the last
	one is beating the NPC's boss (BossConfig).
	The player talks to the NPC to accept a mission and comes back to turn it in when every
	objective is done (QuestService). A mission can have several objectives; each one's
	progress is read from PlayerData, so counts include everything done since the start
	of the game (lifetime Statistics) and "have in the cage" goals look at the cage now.
	Saves store PlayerData.NpcQuests[NpcID] = { Step, Accepted }: append new missions at
	the end of a chain, never reorder.
]]

local QuestConfig = {}

export type Objective = {
	Text: string,
	Target: number,
	Progress: (data: any) -> number,
}

export type Quest = {
	Title: string,
	Reward: number, -- money
	XP: number,     -- ×UpgradeConfig.scaleXP, then capped like every bonus (EconomyConfig.capBonusXP)
	Objectives: { Objective },
	Boss: string?,  -- BossID: the chain's last mission, won by beating that boss
}

-------------------------------------------------------------------------
-- Progress readers
-------------------------------------------------------------------------

local function stat(name: string): (data: any) -> number
	return function(data: any): number
		return if data.Statistics then (data.Statistics[name] or 0) else 0
	end
end

local function zoneDigs(zoneId: string): (data: any) -> number
	return function(data: any): number
		local digs = data.Statistics and data.Statistics.ZoneDigs
		return if typeof(digs) == "table" then (digs[zoneId] or 0) else 0
	end
end

--- The dinosaur items in the player's cage.
local function cagedItems(data: any): { any }
	local list = {}
	for _, cage in data.CageAssignments or {} do
		if typeof(cage) == "table" and typeof(cage.DinosaurItem) == "table" then
			table.insert(list, cage.DinosaurItem)
		end
	end
	return list
end

local function occupiedCages(data: any): number
	return #cagedItems(data)
end

--- 1 when a caged dinosaur passes `test`, else 0.
local function cagedWith(test: (item: any) -> boolean): (data: any) -> number
	return function(data: any): number
		for _, item in cagedItems(data) do
			if test(item) then return 1 end
		end
		return 0
	end
end

local function species(...: string): (data: any) -> number
	local ids = { ... }
	return cagedWith(function(item: any): boolean
		return table.find(ids, item.DinosaurID or item.ConfigID) ~= nil
	end)
end

local function sizeAtLeast(name: string): (item: any) -> boolean
	local VariantConfig = require(script.Parent.VariantConfig)
	local min = VariantConfig.getSize(name).Order
	return function(item: any): boolean
		return VariantConfig.getSize(item.SizeTier).Order >= min
	end
end

local function skinAtLeast(name: string): (item: any) -> boolean
	local VariantConfig = require(script.Parent.VariantConfig)
	local min = VariantConfig.getSkin(name).Order
	return function(item: any): boolean
		return VariantConfig.getSkin(item.SkinTier).Order >= min
	end
end

--- How many caged dinosaurs are species that drop in this area.
local function cagedFrom(zoneId: string): (data: any) -> number
	local ZoneConfig = require(script.Parent.ZoneConfig)
	local FossilConfig = require(script.Parent.FossilConfig)
	local ids: { [string]: boolean } = {}
	for _, fossilId in ZoneConfig.Zones[zoneId].AvailableFossils do
		local fossil = FossilConfig.getFossil(fossilId)
		if fossil then ids[fossil.DinosaurID] = true end
	end
	return function(data: any): number
		local n = 0
		for _, item in cagedItems(data) do
			if ids[item.DinosaurID or item.ConfigID] then n += 1 end
		end
		return n
	end
end

local function unlocked(zoneId: string): (data: any) -> number
	return function(data: any): number
		return if table.find(data.UnlockedZones or {}, zoneId) then 1 else 0
	end
end

--- Bought any tool beyond the starting two, or upgraded a machine once.
local function betterGear(data: any): number
	local owned = data.Equipment and data.Equipment.OwnedEquipment or {}
	if #owned > 2 then return 1 end
	for _, level in data.MachineUpgrades or {} do
		if typeof(level) == "number" and level >= 1 then return 1 end
	end
	return 0
end

local function cageLevel(data: any): number
	return data.CageLevel or 1
end

--- Every NPC whose whole chain is done multiplies cage income and XP by this, forever
--- (the chains stack: 2 done = ×1.1025). Derived from the saved NpcQuests steps.
QuestConfig.ChainBonus = 1.05

--- How many NPC chains the player has finished.
function QuestConfig.completedChains(data: any): number
	local count = 0
	for npcId, chain in QuestConfig.Chains do
		local state = data and data.NpcQuests and data.NpcQuests[npcId]
		-- the boss mission is extra: the bonus comes with the missions before it
		if state and (state.Step or 1) > QuestConfig.regularLength(npcId) then
			count += 1
		end
	end
	return count
end

--- The × on cage income and XP from the finished chains (1 = none).
function QuestConfig.chainMultiplier(data: any): number
	return QuestConfig.ChainBonus ^ QuestConfig.completedChains(data)
end

--- What the cage pays per second (with the Park Hype upgrade), like the leaderboard.
function QuestConfig.incomePerSecond(data: any): number
	local ItemUtils = require(script.Parent.Parent.Modules.ItemUtils)
	local UpgradeConfig = require(script.Parent.UpgradeConfig)
	local total = 0
	for _, item in cagedItems(data) do
		total += ItemUtils.getDinosaurIncomePerSecond(item)
	end
	return math.floor(total * UpgradeConfig.incomeMultiplier(UpgradeConfig.getLevel(data, "INCOME"))
		* QuestConfig.chainMultiplier(data))
end

local function objective(text: string, target: number, progress: (data: any) -> number): Objective
	return { Text = text, Target = target, Progress = progress }
end

--- The chain's last mission: beat the NPC's boss.
local function bossFight(bossId: string, bossName: string, reward: number, xp: number): Quest
	return { Title = "Boss Fight", Reward = reward, XP = xp, Boss = bossId, Objectives = {
		objective("Fight the Boss: " .. bossName, 1, function(data: any): number
			return if data.BossWins and data.BossWins[bossId] then 1 else 0
		end),
	} }
end

-------------------------------------------------------------------------
-- Chains (NpcID → missions in order)
-------------------------------------------------------------------------

QuestConfig.Chains = {
	PROF_CROC = {
		{ Title = "First Steps", Reward = 150, XP = 150, Objectives = {
			objective("Dig 3 fossils in the Beginner Site", 3, zoneDigs("BEGINNER_SITE")),
			objective("Clean 3 fossils", 3, stat("TotalFossilsCleaned")),
		} },
		{ Title = "Life in the Park", Reward = 300, XP = 250, Objectives = {
			objective("Make 2 eggs at the DNA Extractor", 2, stat("TotalDNAExtracted")),
			objective("Hatch 2 eggs", 2, stat("TotalDinosaursHatched")),
			objective("Have 2 dinosaurs in your cage", 2, occupiedCages),
		} },
		{ Title = "Better Gear", Reward = 500, XP = 350, Objectives = {
			objective("Buy a new tool or upgrade a machine", 1, betterGear),
		} },
		{ Title = "Variant Hunter", Reward = 900, XP = 500, Objectives = {
			objective("Cage a Large+ or Silver+ dinosaur", 1, cagedWith(function(item: any): boolean
				return sizeAtLeast("Large")(item) or skinAtLeast("Silver")(item)
			end)),
		} },
		{ Title = "Genetic Experiment", Reward = 1800, XP = 800, Objectives = {
			objective("Merge at the Merge Station", 1, stat("TotalMerges")),
			objective("Unlock the Desert Canyon", 1, unlocked("DESERT_CANYON")),
		} },
		bossFight("BONE_REX", "Bone Rex", 2500, 1000),
	},
	MAYA = {
		{ Title = "Scorching Sands", Reward = 2500, XP = 1000, Objectives = {
			objective("Dig 8 fossils in the Desert Canyon", 8, zoneDigs("DESERT_CANYON")),
		} },
		{ Title = "Agile Predator", Reward = 4000, XP = 1400, Objectives = {
			objective("Cage a Velociraptor or Oviraptor", 1, species("VELOCIRAPTOR", "OVIRAPTOR")),
		} },
		{ Title = "Golden Relic", Reward = 7500, XP = 2000, Objectives = {
			objective("Cage a Gold+ dinosaur", 1, cagedWith(skinAtLeast("Gold"))),
		} },
		{ Title = "Growing Park", Reward = 12000, XP = 2800, Objectives = {
			objective("Upgrade your cage to level 2", 2, cageLevel),
			objective("Earn $120/s", 120, QuestConfig.incomePerSecond),
		} },
		{ Title = "The Scythe Claw", Reward = 22000, XP = 4000, Objectives = {
			objective("Cage a Therizinosaurus", 1, species("THERIZINOSAURUS")),
		} },
		bossFight("DUNE_PHANTOM", "Dune Phantom", 30000, 5000),
	},
	DR_FROST = {
		{ Title = "Glacial Dig", Reward = 8000, XP = 1500, Objectives = {
			objective("Dig 15 fossils in the Frozen Tundra", 15, zoneDigs("FROZEN_TUNDRA")),
		} },
		{ Title = "Tough Ice", Reward = 12000, XP = 2000, Objectives = {
			objective("Clean 10 Uncommon+ fossils", 10, stat("UncommonPlusCleaned")),
		} },
		{ Title = "Arctic Eyes and Horns", Reward = 18000, XP = 2500, Objectives = {
			objective("Cage a Troodon or Pachyrhinosaurus", 1, species("TROODON", "PACHYRHINOSAURUS")),
		} },
		{ Title = "Special Orders", Reward = 25000, XP = 3200, Objectives = {
			objective("Make 3 deliveries to the Dino Trader", 3, stat("TotalDeliveries")),
			objective("Cage a Giant+ dinosaur", 1, cagedWith(sizeAtLeast("Giant"))),
		} },
		{ Title = "Polar Predator", Reward = 40000, XP = 4500, Objectives = {
			objective("Cage a Nanuqsaurus", 1, species("NANUQSAURUS")),
		} },
		bossFight("FROST_TITAN", "Frost Titan", 60000, 6000),
	},
	IGNIS = {
		{ Title = "Walking on Ash", Reward = 55000, XP = 5500, Objectives = {
			objective("Dig 25 fossils in the Volcanic Ridge", 25, zoneDigs("VOLCANIC_RIDGE")),
		} },
		{ Title = "Crystal Shine", Reward = 80000, XP = 7000, Objectives = {
			objective("Cage a Diamond+ dinosaur", 1, cagedWith(skinAtLeast("Diamond"))),
		} },
		{ Title = "The Horned Hunter", Reward = 120000, XP = 9000, Objectives = {
			objective("Cage a Carnotaurus", 1, species("CARNOTAURUS")),
		} },
		{ Title = "Colossal Proportions", Reward = 180000, XP = 12000, Objectives = {
			objective("Cage a Titanic+ dinosaur", 1, cagedWith(sizeAtLeast("Titanic"))),
			objective("Earn $1,500/s", 1500, QuestConfig.incomePerSecond),
		} },
		{ Title = "The Tyrant King", Reward = 300000, XP = 18000, Objectives = {
			objective("Cage a Tyrannosaurus Rex", 1, species("TREX")),
		} },
		bossFight("MAGMA_HORN", "Magma Horn", 400000, 22000),
	},
	-- ===== World 2 (rewards continue from the Volcanic Ridge's; targets are a first guess) =====
	CAPT_CORAL = {
		{ Title = "Into the Lagoon", Reward = 200000, XP = 20000, Objectives = {
			objective("Dig 10 fossils in the Coral Lagoon", 10, zoneDigs("CORAL_LAGOON")),
		} },
		{ Title = "Wings Over Water", Reward = 250000, XP = 22000, Objectives = {
			objective("Cage a Pterodactylus or Rhamphorhynchus", 1, species("PTERODACTYLUS", "RHAMPHORHYNCHUS")),
		} },
		{ Title = "Shell Collector", Reward = 300000, XP = 25000, Objectives = {
			objective("Cage an Archelon", 1, species("ARCHELON")),
			objective("Clean 15 Uncommon+ fossils", 15, stat("UncommonPlusCleaned")),
		} },
		{ Title = "A Bigger Pen", Reward = 450000, XP = 28000, Objectives = {
			objective("Upgrade your cage to level 5", 5, cageLevel),
			objective("Earn $3,000/s", 3000, QuestConfig.incomePerSecond),
		} },
		{ Title = "The Long Neck", Reward = 700000, XP = 34000, Objectives = {
			objective("Cage a Plesiosaurus", 1, species("PLESIOSAURUS")),
		} },
		bossFight("REEF_TYRANT", "Reef Tyrant", 1000000, 42000),
	},
	DR_GALE = {
		{ Title = "Cliffside Dig", Reward = 600000, XP = 38000, Objectives = {
			objective("Dig 15 fossils in the Skyreach Cliffs", 15, zoneDigs("SKYREACH_CLIFFS")),
		} },
		{ Title = "Crest and Keel", Reward = 800000, XP = 42000, Objectives = {
			objective("Cage a Tapejara or Nyctosaurus", 1, species("TAPEJARA", "NYCTOSAURUS")),
		} },
		{ Title = "Toothed Flyer", Reward = 1000000, XP = 46000, Objectives = {
			objective("Cage a Hesperornis", 1, species("HESPERORNIS")),
			objective("Have 3 Skyreach dinosaurs in your cage", 3, cagedFrom("SKYREACH_CLIFFS")),
		} },
		{ Title = "Sky Pen", Reward = 1400000, XP = 52000, Objectives = {
			objective("Upgrade your cage to level 6", 6, cageLevel),
			objective("Earn $6,000/s", 6000, QuestConfig.incomePerSecond),
		} },
		{ Title = "Giant of the Cliffs", Reward = 2200000, XP = 60000, Objectives = {
			objective("Cage a Hatzegopteryx", 1, species("HATZEGOPTERYX")),
		} },
		bossFight("STORM_WING", "Storm Wing", 3000000, 72000),
	},
	ABYSSA = {
		{ Title = "Into the Dark", Reward = 1500000, XP = 65000, Objectives = {
			objective("Dig 20 fossils in the Abyssal Trench", 20, zoneDigs("ABYSSAL_TRENCH")),
		} },
		{ Title = "Armored Jaws", Reward = 2000000, XP = 70000, Objectives = {
			objective("Cage a Dunkleosteus", 1, species("DUNKLEOSTEUS")),
		} },
		{ Title = "Deep Elite", Reward = 2500000, XP = 76000, Objectives = {
			objective("Cage a Titanic+ dinosaur", 1, cagedWith(sizeAtLeast("Titanic"))),
			objective("Earn $12,000/s", 12000, QuestConfig.incomePerSecond),
		} },
		{ Title = "Bus-Sized Swimmer", Reward = 3500000, XP = 84000, Objectives = {
			objective("Cage a Shonisaurus", 1, species("SHONISAURUS")),
		} },
		{ Title = "Monster of the Deep", Reward = 5000000, XP = 95000, Objectives = {
			objective("Cage a Kronosaurus", 1, species("KRONOSAURUS")),
		} },
		bossFight("ABYSS_MAW", "Abyss Maw", 7000000, 115000),
	},
	ADMIRAL_TIDE = {
		{ Title = "The Last Frontier", Reward = 4000000, XP = 100000, Objectives = {
			objective("Dig 25 fossils in Leviathan's Reach", 25, zoneDigs("LEVIATHANS_REACH")),
		} },
		{ Title = "Ram and Roar", Reward = 5000000, XP = 110000, Objectives = {
			objective("Cage a Tylosaurus or Liopleurodon", 1, species("TYLOSAURUS", "LIOPLEURODON")),
		} },
		{ Title = "Ancient Whale", Reward = 6000000, XP = 120000, Objectives = {
			objective("Cage a Basilosaurus", 1, species("BASILOSAURUS")),
			objective("Cage a Diamond+ dinosaur", 1, cagedWith(skinAtLeast("Diamond"))),
		} },
		{ Title = "Rulers of Sea and Sky", Reward = 8000000, XP = 135000, Objectives = {
			objective("Cage a Deinosuchus or Quetzalcoatlus", 1, species("DEINOSUCHUS", "QUETZALCOATLUS")),
			objective("Earn $30,000/s", 30000, QuestConfig.incomePerSecond),
		} },
		{ Title = "The Megalodon", Reward = 15000000, XP = 160000, Objectives = {
			objective("Cage a Megalodon", 1, species("MEGALODON")),
		} },
		bossFight("LEVIATHAN_KING", "Leviathan King", 20000000, 190000),
	},
} :: { [string]: { Quest } }

--- NPCs with missions, in the order the tracker lists them.
QuestConfig.NpcOrder = { "PROF_CROC", "MAYA", "DR_FROST", "IGNIS", "CAPT_CORAL", "DR_GALE", "ABYSSA", "ADMIRAL_TIDE" }

function QuestConfig.getQuest(npcId: string, step: number): Quest?
	local chain = QuestConfig.Chains[npcId]
	return if chain then chain[step] else nil
end

function QuestConfig.chainLength(npcId: string): number
	local chain = QuestConfig.Chains[npcId]
	return if chain then #chain else 0
end

--- Missions before the boss fight.
function QuestConfig.regularLength(npcId: string): number
	local chain = QuestConfig.Chains[npcId]
	if not chain then return 0 end
	return if chain[#chain].Boss then #chain - 1 else #chain
end

--- Each objective's { Text, Current (capped), Target }, and whether all are done.
function QuestConfig.evaluate(quest: Quest, data: any): ({ { Text: string, Current: number, Target: number } }, boolean)
	local rows = {}
	local done = true
	for _, o in quest.Objectives do
		local current = math.min(math.floor(o.Progress(data)), o.Target)
		if current < o.Target then done = false end
		table.insert(rows, { Text = o.Text, Current = current, Target = o.Target })
	end
	return rows, done
end

return QuestConfig
