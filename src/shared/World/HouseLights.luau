--!strict
-- ReplicatedStorage.Shared.World.HouseLights
-- When each building's lights are on (owner D49: "an extra organicness to when the lights come on in different
-- houses"). Every lot has its own evening, from a stable hash of its id, the same on every client and every server:
--   * on at dusk: between EVENING_ON[1] and EVENING_ON[2] clock hours (17:45 to 21:00), weighted toward sunset (a
--     triangular spread whose peak is EVENING_PEAK, 18:30, as DayCurve's sunset begins);
--   * off at night: most between 22:30 and 01:30 (OFF_EARLY, peak 23:30), OFF_LATE_SHARE of them (night owls, OFF_LATE)
--     between 01:30 and 03:30;
--   * EARLY_SHARE of the houses are early risers: on again between 05:30 and 07:00 and off after sunrise (06:45 to
--     08:15, and never less than 25 minutes after they came on);
--   * each day moves a house's moments by up to DAY_JITTER either way (never out of the windows above): one evening
--     is not exactly the last;
--   * a house is groups of lights (its quarters about the lot's centre, by storey: groupOf): each comes on its own few
--     minutes after the house (up to GROUP_ON) and goes off its own few minutes before or after it (GROUP_OFF), so a
--     house lights room by room, never all at once;
--   * the buildings that never sleep (ALWAYS: the hospital, the police station, the fuel stations) come on at dusk
--     with the rest and stay on until the morning.
-- Everything is in clock hours (Shared/Time/Clock's game().hour, through Time/DayCurve), so the lights follow the
-- day however long it is in real time. Pure: no services, no clock of its own.
-- Interface: unit(text, salt) -> [0, 1); evening(lot, day, kind?) -> (on, off) (off may pass 24: after midnight);
--   morning(lot, day, kind?) -> (on, off)?; groupOf(dx, dz, storey?) -> key; groupDelay(lot, key) -> (on, off) hours;
--   dayPlan(lot, day, kind?) -> DayPlan; group(lot, key) -> Group; litAt(plan, group?, hour) -> boolean;
--   lit(lot, key, day, hour, kind?) -> boolean; lotLit(lot, day, hour, kind?) -> boolean (the house as a whole);
--   withResident(lit, resident?, group?, nowDays) -> boolean; RESIDENTS, AWAY, SETTLE, SETTLE_SPREAD, EVENING_ON,
--   EVENING_PEAK, OFF_EARLY, OFF_LATE, OFF_LATE_SHARE, EARLY_SHARE, EARLY_ON, EARLY_OFF, EARLY_MIN, DAY_JITTER,
--   GROUP_ON, GROUP_OFF, ALWAYS

local HouseLights = {}

-- Who is in (owner D49: the townsfolk stay home more; Server/Actors/ActorsRuntime writes it, Client/Render/TownLights
-- reads it): a Folder RESIDENTS in ReplicatedStorage with one number attribute per home that has a resident, named
-- after its lot id: the game day (Clock: days and fraction, linear) the resident came in, or AWAY while they are out.
-- A home whose resident is out is dark; one they have just come into lights up room by room from then on.
HouseLights.RESIDENTS = "TownHomes"
HouseLights.AWAY = -1
-- hours after the resident comes in before a group's lights come on: SETTLE and that group's own minutes (at most
-- SETTLE_SPREAD of them), so the hall lights first and the rest follow
HouseLights.SETTLE = 0.03
HouseLights.SETTLE_SPREAD = 0.3

HouseLights.EVENING_ON = { 17.75, 21.0 } -- clock hours: the first and last a house comes on
HouseLights.EVENING_PEAK = 18.5 -- the most likely moment (DayCurve sunset: 18:30 to 19:45); half are on by about 19:00
HouseLights.OFF_EARLY = { 22.5, 25.5, 23.5 } -- off: from, to, peak (25.5 = 01:30 the next morning)
HouseLights.OFF_LATE = { 25.5, 27.5, 25.75 } -- the night owls' off
HouseLights.OFF_LATE_SHARE = 0.16 -- the share of houses that stay up late
HouseLights.EARLY_SHARE = 0.24 -- the share of houses with an early riser
HouseLights.EARLY_ON = { 5.5, 7.0 }
HouseLights.EARLY_OFF = { 6.75, 8.25 }
HouseLights.EARLY_MIN = 0.4 -- hours an early light is on at least
HouseLights.DAY_JITTER = 0.2 -- hours either way, day to day
HouseLights.GROUP_ON = 0.42 -- hours: a group comes on up to this after its house (25 clock minutes)
HouseLights.GROUP_OFF = 0.3 -- hours: and goes off up to this either side of the house
HouseLights.ALWAYS = table.freeze({
	hospital = true,
	police_station = true,
	reception = true,
	waiting_room = true,
	triage_bay = true,
	treatment_ward = true,
	supply_room = true,
	gas_station = true,
	gas_canopy = true,
}) :: { [string]: boolean }

-- a * b mod 2^32, exact in doubles (16-bit halves)
local function mul32(a: number, b: number): number
	local al, ah = a % 65536, a // 65536
	local bl, bh = b % 65536, b // 65536
	return (((ah * bl + al * bh) % 65536) * 65536 + al * bl) % 4294967296
end

-- A stable number in [0, 1) from a text and a salt (FNV-1a, then a murmur finish: the same in every Luau). Pure.
function HouseLights.unit(text: string, salt: number): number
	local h = 2166136261
	for i = 1, #text do
		h = mul32(bit32.bxor(h, string.byte(text, i)), 16777619)
	end
	h = bit32.bxor(h, mul32(math.floor(salt) % 4294967296, 2654435761))
	-- (a final mix: neighbouring ids and salts land far apart)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 2246822507)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 3266489909)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h / 4294967296
end

-- A triangular spread over [a, b] peaking at c, from a uniform u. Pure.
local function tri(u: number, a: number, b: number, c: number): number
	local f = (c - a) / (b - a)
	if u < f then
		return a + math.sqrt(u * (b - a) * (c - a))
	end
	return b - math.sqrt((1 - u) * (b - a) * (b - c))
end

local function jitter(lot: string, day: number, salt: number): number
	return (HouseLights.unit(lot, salt + day * 7919) * 2 - 1) * HouseLights.DAY_JITTER
end

-- evening(lot, day, kind?): the clock hours this lot's lights come on on the evening of `day` and go off (past 24: after
-- midnight, on the next day's clock). `kind` is the lot's type (ALWAYS: off only in the morning). Pure.
function HouseLights.evening(lot: string, day: number, kind: string?): (number, number)
	local on0 =
		tri(HouseLights.unit(lot, 1), HouseLights.EVENING_ON[1], HouseLights.EVENING_ON[2], HouseLights.EVENING_PEAK)
	local on = math.clamp(on0 + jitter(lot, day, 2), HouseLights.EVENING_ON[1], HouseLights.EVENING_ON[2])
	if kind and HouseLights.ALWAYS[kind] then
		return on, 24 + HouseLights.EARLY_OFF[1] + HouseLights.unit(lot, 9) * 0.75
	end
	local w = if HouseLights.unit(lot, 3) < HouseLights.OFF_LATE_SHARE
		then HouseLights.OFF_LATE
		else HouseLights.OFF_EARLY
	local off0 = tri(HouseLights.unit(lot, 4), w[1], w[2], w[3])
	return on, math.clamp(off0 + jitter(lot, day, 5), w[1], w[2])
end

-- morning(lot, day, kind?): an early riser's lights on the morning of `day` (on, off), or nil. Pure.
function HouseLights.morning(lot: string, day: number, kind: string?): (number?, number?)
	if (kind and HouseLights.ALWAYS[kind]) or HouseLights.unit(lot, 6) >= HouseLights.EARLY_SHARE then
		return nil, nil
	end
	local on = HouseLights.EARLY_ON[1] + HouseLights.unit(lot, 7) * (HouseLights.EARLY_ON[2] - HouseLights.EARLY_ON[1])
	on = math.clamp(on + jitter(lot, day, 8) * 0.5, HouseLights.EARLY_ON[1], HouseLights.EARLY_ON[2])
	local off = HouseLights.EARLY_OFF[1]
		+ HouseLights.unit(lot, 10) * (HouseLights.EARLY_OFF[2] - HouseLights.EARLY_OFF[1])
	return on, math.max(off, on + HouseLights.EARLY_MIN)
end

-- groupOf(dx, dz, storey?): the group a light belongs to, from where it stands about its lot's centre (dx, dz studs)
-- and its storey (1 when nil): a quarter of the house on one floor. Pure.
function HouseLights.groupOf(dx: number, dz: number, storey: number?): string
	return `{if dx >= 0 then "E" else "W"}{if dz >= 0 then "S" else "N"}{storey or 1}`
end

-- groupDelay(lot, key): hours after its house a group comes on (0 .. GROUP_ON) and how far from its house's off it
-- goes off (-GROUP_OFF .. GROUP_OFF). The first group of a house (in its own order) comes on with the house. Pure.
function HouseLights.groupDelay(lot: string, key: string): (number, number)
	local on = HouseLights.unit(lot .. "/" .. key, 11) * HouseLights.GROUP_ON
	local off = (HouseLights.unit(lot .. "/" .. key, 12) * 2 - 1) * HouseLights.GROUP_OFF
	return on, off
end

-- Is clock `hour` inside [on, off)?
local function within(hour: number, on: number, off: number): boolean
	return hour >= on and hour < off
end

-- One lot's moments around one day (what lit and lotLit read; a client keeps one a lot and makes it again when the day
-- turns): this evening, the evening before (its lights may still be on after midnight) and this morning's early riser.
export type DayPlan = {
	day: number,
	on: number,
	off: number,
	pOn: number, -- the evening before, on this day's clock less 24
	pOff: number,
	mOn: number?,
	mOff: number?,
}

-- One group's own minutes: groupDelay's two, and whether it is one of the early riser's rooms.
export type Group = { on: number, off: number, early: boolean }

function HouseLights.dayPlan(lot: string, day: number, kind: string?): DayPlan
	local on, off = HouseLights.evening(lot, day, kind)
	local pOn, pOff = HouseLights.evening(lot, day - 1, kind)
	local mOn, mOff = HouseLights.morning(lot, day, kind)
	return { day = day, on = on, off = off, pOn = pOn - 24, pOff = pOff - 24, mOn = mOn, mOff = mOff }
end

function HouseLights.group(lot: string, key: string): Group
	local on, off = HouseLights.groupDelay(lot, key)
	-- (the early riser's few rooms: about half the groups)
	return { on = on, off = off, early = HouseLights.unit(lot .. "/" .. key, 13) < 0.5 }
end

-- litAt(plan, group, hour): is the group on at clock `hour` of the plan's day? (group nil: the house as a whole) Pure.
function HouseLights.litAt(p: DayPlan, g: Group?, hour: number): boolean
	local dOn, dOff = if g then g.on else 0, if g then g.off else 0
	if within(hour, p.on + dOn, p.off + dOff) or within(hour, p.pOn + dOn, p.pOff + dOff) then
		return true
	end
	local mOn, mOff = p.mOn, p.mOff
	if mOn and mOff and (g == nil or g.early) then
		return within(hour, mOn + dOn * 0.5, mOff + dOff * 0.5)
	end
	return false
end

-- lit(lot, key, day, hour, kind?): is group `key` of `lot` on at clock `hour` of `day`? Pure.
function HouseLights.lit(lot: string, key: string, day: number, hour: number, kind: string?): boolean
	return HouseLights.litAt(HouseLights.dayPlan(lot, day, kind), HouseLights.group(lot, key), hour)
end

-- lotLit(lot, day, hour, kind?): is the lot lit as a whole (the house's own moments, without its groups' minutes)?
-- For a whole building seen from afar (Client/Render/FarTown). Pure.
function HouseLights.lotLit(lot: string, day: number, hour: number, kind: string?): boolean
	return HouseLights.litAt(HouseLights.dayPlan(lot, day, kind), nil, hour)
end

-- withResident(lit, resident, group?, nowDays): a scheduled light `lit` with its home's resident considered
-- (RESIDENTS): no resident known, as scheduled; the resident out (AWAY), dark; in, as scheduled once they have been in
-- for SETTLE and the group's own minutes (at most SETTLE_SPREAD). `nowDays` is the game clock's day and fraction. Pure.
function HouseLights.withResident(lit: boolean, resident: number?, g: Group?, nowDays: number): boolean
	if not lit or resident == nil then
		return lit
	end
	if resident < 0 then
		return false
	end
	local need = HouseLights.SETTLE + (if g then math.min(g.on, HouseLights.SETTLE_SPREAD) else 0)
	return (nowDays - resident) * 24 >= need
end

return HouseLights
