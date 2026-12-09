--!strict
--[[
	EventService
	Which timed events are active (EventConfig, UTC clock) and what they change:
	getSkinBoost / getLuckBonus / getDigSpeed are read by DiggingService.

	The active list is published on ReplicatedStorage as the attribute "ActiveEvents"
	(JSON: { [ID] = endsAt }) plus "NextMeteorShower" (os.time), checked every 5 s;
	EventController shows the banner, the countdown and the meteors.
	When an event starts, everyone gets a notice (ProgressNotice).
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EventConfig = require(ReplicatedStorage.Configurations.EventConfig)

local EventService = {}

local active: { [string]: number } = {}
local forced: { [string]: number } = {} -- test/admin: ID → ends at

--- TEST/ADMIN HOOK: runs an event for `seconds` (0 ends it).
function EventService.forceEvent(id: string, seconds: number)
	if seconds <= 0 then
		forced[id] = nil
	else
		forced[id] = os.time() + seconds
	end
	EventService.refresh()
end

local function computeActive(): { [string]: number }
	local now = os.time()
	local result = EventConfig.getActive(now)
	for id, endsAt in forced do
		if endsAt > now then
			result[id] = math.max(result[id] or 0, endsAt)
		else
			forced[id] = nil
		end
	end
	return result
end

function EventService.isActive(id: string): boolean
	return active[id] ~= nil
end

local function each(field: string, combine: (number, number) -> number, start: number): number
	local value = start
	for id in active do
		local info: any = EventConfig.Events[id]
		if info and info[field] then
			value = combine(value, info[field])
		end
	end
	return value
end

--- × weight of non-Normal skins when digging.
function EventService.getSkinBoost(): number
	return each("SkinBoost", function(a, b) return a * b end, 1)
end

--- + dig luck.
function EventService.getLuckBonus(): number
	return each("LuckBonus", function(a, b) return a + b end, 0)
end

--- Dig cooldown is divided by this.
function EventService.getDigSpeed(): number
	return each("DigSpeed", function(a, b) return a * b end, 1)
end

function EventService.refresh()
	local now = os.time()
	local nextActive = computeActive()
	for id in nextActive do
		if not active[id] then
			local info = EventConfig.Events[id]
			if info then
				local events = ReplicatedStorage:FindFirstChild("RemoteEvents")
				local notice = events and events:FindFirstChild("ProgressNotice") :: RemoteEvent?
				if notice then
					notice:FireAllClients({
						Kind = "Event",
						Title = info.Icon .. " " .. info.Name,
						Text = info.Description .. "!",
					})
				end
				print("[EventService] Event started:", id)
			end
		end
	end
	active = nextActive
	ReplicatedStorage:SetAttribute("ActiveEvents", HttpService:JSONEncode(active))
	ReplicatedStorage:SetAttribute("NextMeteorShower", EventConfig.nextMeteorShower(now))
end

function EventService.init()
	-- avoid announcing events already running when the server starts
	active = computeActive()
	EventService.refresh()
	task.spawn(function()
		while true do
			task.wait(5)
			EventService.refresh()
		end
	end)
	print("[EventService] Initialized.")
end

return EventService
