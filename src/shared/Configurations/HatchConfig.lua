--!strict
--[[
	HatchConfig
	Eggs: the DNA Extractor turns a cleaned fossil into an Egg item (same species, size,
	skin and rarity as the fossil). The player places it in the cage, where it hatches
	from the moment it is placed (offline too). Opening a ready egg gives the dinosaur.

	  - Hatch time is fixed when the egg is created and depends only on its size and
	    rarity: BaseSeconds × SizeFactor × RarityFactor (no level, no upgrades, no cap).
	  - MaxEggs: eggs a player may have at once (backpack + cage + eggs waiting in the
	    DNA Extractor). Old saves over it keep every egg; new ones wait until under it.
	  - Looks: the finish of each skin over the egg model (Normal = the model as is).
	    The shell is a see-through copy of the egg laid over it, so the spots show through.
	Eggs cannot be traded nor sold, do not take cage slots and earn no income.

	Day and night: the clock alternates DaySeconds of day and NightSeconds of night, and
	eggs hatch NightSpeed times faster at night. The cycle is a function of the time
	alone (os.time), the same on every server and offline: nothing about it is saved.
]]

local HatchConfig = {}

HatchConfig.BaseSeconds = 40

HatchConfig.SizeFactor = {
	Small = 1,
	Medium = 1.25,
	Large = 1.5,
	Giant = 2,
	Titanic = 2.5,
	Colossal = 3,
} :: { [string]: number }

HatchConfig.RarityFactor = {
	Common = 1,
	Uncommon = 1.25,
	Rare = 1.6,
	Epic = 2.2,
	Legendary = 3,
	Mythic = 4,
} :: { [string]: number }

HatchConfig.MaxEggs = 6
HatchConfig.LimitMessage = "Egg limit reached (6). Hatch your eggs first!"

HatchConfig.DaySeconds = 4 * 60
HatchConfig.NightSeconds = 4 * 60
HatchConfig.NightSpeed = 8

-- Egg height in studs per size tier (the models in ReplicatedStorage.Assets.Eggs are
-- scaled to it in the cage; in the hand every egg is smaller, HeldScale).
HatchConfig.CageHeight = {
	Small = 1.4,
	Medium = 1.8,
	Large = 2.3,
	Giant = 3,
	Titanic = 3.8,
	Colossal = 4.8,
} :: { [string]: number }
HatchConfig.HeldScale = 0.55

export type EggLook = {
	Color: Color3,
	Material: Enum.Material,
	Transparency: number, -- of the shell over the egg
	Reflectance: number,
	Iridescent: boolean?, -- colours cycle (PrismaticSkinController)
	Sparkles: boolean?,
}

-- Skin → finish over the egg. Skins not listed (Normal) keep the model's own colours.
HatchConfig.Looks = {
	Silver = { Color = Color3.fromRGB(215, 222, 232), Material = Enum.Material.Foil, Transparency = 0.45, Reflectance = 0.35, Sparkles = true },
	Gold = { Color = Color3.fromRGB(255, 200, 50), Material = Enum.Material.Foil, Transparency = 0.4, Reflectance = 0.35, Sparkles = true },
	Diamond = { Color = Color3.fromRGB(120, 230, 255), Material = Enum.Material.Glass, Transparency = 0.45, Reflectance = 0.45, Sparkles = true },
	Prismatic = { Color = Color3.fromRGB(255, 120, 230), Material = Enum.Material.ForceField, Transparency = 0, Reflectance = 0, Iridescent = true, Sparkles = true },
} :: { [string]: EggLook }

--- Seconds an egg of this size and rarity takes to hatch (unknown names count as 1).
function HatchConfig.getHatchSeconds(sizeTier: string?, rarity: string?): number
	local size = HatchConfig.SizeFactor[sizeTier or "Medium"] or 1
	local rare = HatchConfig.RarityFactor[rarity or "Common"] or 1
	return math.floor(HatchConfig.BaseSeconds * size * rare + 0.5)
end

--- Eggs the player has: in the backpack, in the cage, and waiting in the DNA Extractor
--- (a slot extracting or holding an egg to collect will become one).
function HatchConfig.countEggs(data: any): number
	if typeof(data) ~= "table" then return 0 end
	local n = 0
	for _, item in data.Inventory or {} do
		if typeof(item) == "table" and item.ItemType == "Egg" then n += 1 end
	end
	for _ in data.CageEggs or {} do n += 1 end
	for _, key in { "DNA_EXTRACTOR", "DNA_EXTRACTOR_2" } do
		local state = data.MachineStates and data.MachineStates[key]
		if typeof(state) == "table" and (state.State == "Processing" or state.State == "OutputReady") then
			n += 1
		end
	end
	return n
end

--- Whether it is night at `t` (os.time), and the seconds until it changes.
function HatchConfig.getPhase(t: number): (boolean, number)
	local cycle = HatchConfig.DaySeconds + HatchConfig.NightSeconds
	local at = t % cycle
	if at < HatchConfig.DaySeconds then
		return false, HatchConfig.DaySeconds - at
	end
	return true, cycle - at
end

-- Hatch progress counted from time 0: one per second by day, NightSpeed by night.
local function progressAt(t: number): number
	local day, night = HatchConfig.DaySeconds, HatchConfig.NightSeconds
	local cycle = day + night
	local at = t % cycle
	local inCycle = if at < day then at else day + (at - day) * HatchConfig.NightSpeed
	return (t // cycle) * (day + night * HatchConfig.NightSpeed) + inCycle
end

--- Hatch seconds an egg placed at `startTime` has gathered by `now` (night counts more).
function HatchConfig.getProgress(startTime: number, now: number?): number
	return progressAt(now or os.time()) - progressAt(startTime)
end

--- When (os.time) the egg placed at `startTime` hatches.
function HatchConfig.getFinishTime(startTime: number, hatchSeconds: number): number
	local day, night = HatchConfig.DaySeconds, HatchConfig.NightSeconds
	local perCycle = day + night * HatchConfig.NightSpeed
	local target = progressAt(startTime) + hatchSeconds
	local rest = target % perCycle
	local at = if rest <= day then rest else day + (rest - day) / HatchConfig.NightSpeed
	return math.ceil((target // perCycle) * (day + night) + at - 1e-6)
end

--- True when the egg placed at `startTime` (os.time) has hatched by `now`.
function HatchConfig.isReady(startTime: number, hatchSeconds: number, now: number?): boolean
	return (now or os.time()) >= HatchConfig.getFinishTime(startTime, hatchSeconds)
end
return HatchConfig
