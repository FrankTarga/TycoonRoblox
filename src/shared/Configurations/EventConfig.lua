--!strict
--[[
	EventConfig
	Timed events (EventService decides which are active from the UTC clock):

	  PRISMATIC_WEEKEND — Saturday and Sunday (UTC): special skins (Silver … Prismatic)
	                      are twice as likely when digging.
	  METEOR_SHOWER     — every hour from minute 30 to 40 (UTC): 2× XP, +1 dig luck (bigger
	                      sizes and better skins) and digging 50% faster; meteors fall
	                      over the dig sites.

	Effects: SkinBoost (× weight of non-Normal skins), LuckBonus (+ dig luck),
	DigSpeed (dig cooldown ÷).
]]

local EventConfig = {}

export type EventInfo = {
	ID: string,
	Name: string,
	Description: string,
	Icon: string,
	Color: Color3,
	SkinBoost: number?,
	LuckBonus: number?,
	DigSpeed: number?,
	XPMultiplier: number?, -- × all XP gained while active (UpgradeConfig.scaleXP)
}

EventConfig.Events = {
	PRISMATIC_WEEKEND = {
		ID = "PRISMATIC_WEEKEND",
		Name = "Prismatic Weekend",
		Description = "Special skins 2× more common",
		Icon = "🌈",
		Color = Color3.fromRGB(255, 120, 220),
		SkinBoost = 2,
	},
	METEOR_SHOWER = {
		ID = "METEOR_SHOWER",
		Name = "Meteor Shower",
		Description = "2× XP, +1 luck and 50% faster digging",
		Icon = "☄️",
		Color = Color3.fromRGB(255, 140, 50),
		LuckBonus = 1,
		DigSpeed = 1.5,
		XPMultiplier = 2,
	},
} :: { [string]: EventInfo }

EventConfig.MeteorMinuteStart = 30
EventConfig.MeteorMinuteEnd = 40

--- Active events at time t (UTC): { [ID] = endsAt }.
function EventConfig.getActive(t: number): { [string]: number }
	local active: { [string]: number } = {}
	local date = os.date("!*t", t)
	-- wday: 1 = Sunday, 7 = Saturday
	if date.wday == 7 or date.wday == 1 then
		local daysLeft = if date.wday == 7 then 2 else 1
		local midnight = t - (date.hour * 3600 + date.min * 60 + date.sec)
		active.PRISMATIC_WEEKEND = midnight + daysLeft * 86400
	end
	if date.min >= EventConfig.MeteorMinuteStart and date.min < EventConfig.MeteorMinuteEnd then
		active.METEOR_SHOWER = t - (date.min * 60 + date.sec) + EventConfig.MeteorMinuteEnd * 60
	end
	return active
end

--- When the next meteor shower starts (for the countdown).
function EventConfig.nextMeteorShower(t: number): number
	local date = os.date("!*t", t)
	local hourStart = t - (date.min * 60 + date.sec)
	local start = hourStart + EventConfig.MeteorMinuteStart * 60
	if t >= start then
		start += 3600
	end
	return start
end

return EventConfig
