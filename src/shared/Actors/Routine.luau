--!strict
-- ReplicatedStorage.Shared.Actors.Routine
-- A townsperson's day (owner D49: "I'd like for them to stay in their houses more"): when each one is out of the house,
-- in clock hours (Shared/Time/Clock's game().hour), so it follows the day whatever its real length. Each person has a
-- way of living from a stable hash of their key (KINDS: early risers, homebodies, regulars, night owls) and each day
-- its own outings from the same hash and the day: one to three, each starting at a minute of its own (so nobody
-- leaves with the rest) and lasting an hour or a few. Together they make a modest daytime crowd that thins in the
-- evening and is nearly nobody at night (tests/unit/townsfolk_routine.spec holds the share out at each hour).
-- Interface: KINDS; kindOf(key) -> name; outings(key, day) -> { { from, to } } (clock hours; `to` may pass 24);
--   out(key, day, hour) -> boolean; share(keys, days, hour) -> 0..1 (the share of keys out at that hour, averaged)
-- Pure.

local HouseLights = require("../World/HouseLights")

local Routine = {}

-- An outing: starts uniformly in `start` (clock hours), lasts uniformly `dur` hours, happens on `p` of the days.
type Outing = { start: { number }, dur: { number }, p: number }
type Kind = { name: string, share: number, outings: { Outing } }

Routine.KINDS = {
	{
		name = "early",
		share = 0.15,
		outings = {
			{ start = { 5.75, 7.5 }, dur = { 2.5, 4.5 }, p = 0.95 },
			{ start = { 11.0, 14.0 }, dur = { 2.0, 4.0 }, p = 0.6 },
		},
	},
	{
		name = "homebody",
		share = 0.28,
		outings = {
			{ start = { 9.0, 13.0 }, dur = { 2.0, 4.0 }, p = 0.85 },
			{ start = { 15.0, 17.5 }, dur = { 1.5, 2.5 }, p = 0.35 },
		},
	},
	{
		name = "regular",
		share = 0.45,
		outings = {
			{ start = { 7.5, 10.0 }, dur = { 3.0, 5.5 }, p = 0.9 },
			{ start = { 13.0, 15.5 }, dur = { 2.5, 4.5 }, p = 0.7 },
			{ start = { 18.0, 19.5 }, dur = { 1.5, 2.5 }, p = 0.3 },
		},
	},
	{
		name = "nightowl",
		share = 0.12,
		outings = {
			{ start = { 11.0, 14.5 }, dur = { 2.5, 4.0 }, p = 0.8 },
			{ start = { 19.5, 22.0 }, dur = { 2.0, 4.0 }, p = 0.8 },
		},
	},
} :: { Kind }

local function kind(key: string): Kind
	local u = HouseLights.unit(key, 101)
	local acc = 0
	for _, k in Routine.KINDS do
		acc += k.share
		if u < acc then
			return k
		end
	end
	return Routine.KINDS[#Routine.KINDS]
end

function Routine.kindOf(key: string): string
	return kind(key).name
end

-- outings(key, day): the person's outings on `day` (clock hours from, to; to past 24 runs into the next day), in
-- order, none overlapping. Pure.
function Routine.outings(key: string, day: number): { { number } }
	local out: { { number } } = {}
	for i, o in kind(key).outings do
		local salt = 1000 + i * 17 + day * 131
		if HouseLights.unit(key, salt) < o.p then
			local from = o.start[1] + HouseLights.unit(key, salt + 1) * (o.start[2] - o.start[1])
			local len = o.dur[1] + HouseLights.unit(key, salt + 2) * (o.dur[2] - o.dur[1])
			local last = out[#out]
			if last and from < last[2] + 0.25 then
				-- (back home a quarter of an hour at least between two)
				from = last[2] + 0.25
			end
			table.insert(out, { from, from + len })
		end
	end
	return out
end

-- out(key, day, hour): is the person out at clock `hour` of `day`? (an outing of the day before may run past midnight)
function Routine.out(key: string, day: number, hour: number): boolean
	for _, o in Routine.outings(key, day) do
		if hour >= o[1] and hour < o[2] then
			return true
		end
	end
	for _, o in Routine.outings(key, day - 1) do
		if hour + 24 >= o[1] and hour + 24 < o[2] then
			return true
		end
	end
	return false
end

-- share(keys, days, hour): the share of `keys` out at `hour`, averaged over `days` (a list of day numbers). Pure.
function Routine.share(keys: { string }, days: { number }, hour: number): number
	local n, out = 0, 0
	for _, k in keys do
		for _, d in days do
			n += 1
			if Routine.out(k, d, hour) then
				out += 1
			end
		end
	end
	return if n > 0 then out / n else 0
end

return Routine
