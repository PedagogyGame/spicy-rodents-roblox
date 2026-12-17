--!strict
-- ReplicatedStorage.Shared.Wildlife.GopherRules
-- The burrow gophers' rules (BRIEF_ADDENDUM D53: "i want a gopher or groundhog in the game, npc"; "make the gophers
-- always scatter, always just faster than the squirrel. but squirrels can traverse them"). Pure: the server's brains
-- (Server/Wildlife/GopherService) and the client's drawing (Client/World/GopherView) read the same numbers and the
-- same legs, so the gopher a player sees is where the server says it is. Studs, seconds, the game clock's hour.
--   * Who: C.perNetwork of them live in each network of Shared/World/BurrowLayout (the network's `gophers`, 2 to 4),
--     each with that network as its home and the nest (the CozyNest's bed, else the Pantry) as its bed. Never a body
--     a player can hold: no actor, no slot, no route of their own.
--   * Day and night (Shared/Time/Clock's hour): by day (C.dayFrom to C.dayTo) a gopher is out C.outByDay of the
--     time, at night C.outByNight: out(seed, hour, day) decides it per gopher per C.periodHours, the same on every
--     machine. Out, it idles, chatters and digs at the spots in front of its network's mouths (BurrowLayout mouths'
--     `spots`) and now and then moves to another; home, it lies in the nest.
--   * Scatter: whenever any squirrel (the Spicy Rodent too) or any person comes within C.scatterRadius of a gopher
--     that is out (or on its way out past its mouth), it runs for a mouth of its own network and in to its nest,
--     always. It picks the mouth it reaches first by the widest margin over every threat (pickMouth), and runs at
--     fleeSpeed: C.margin over the fastest a squirrel runs anywhere (SquirrelMotor.runCap on the ground, a burrow
--     route's own cap inside: Motion.routeSpeed), boosted (the chili's rush) when any threat near it is. So no squirrel
--     ever catches one; a squirrel can follow it in (the burrows are its routes too) and never reaches it.
--   * It never harms anyone: no bite, no push, no collision (it is drawn on the clients only).
--   * Legs: every move is a leg the server publishes in a few attributes (LEG kinds below; the mouth, the spot, the
--     start, the server time it began and its speed) and both sides turn into the same polyline (legPoints) and the
--     same point at any time (pointAt). The ways in and out are the layout's (pathIn: the mouth to the nest).
-- Interface: C; ACTS; fleeSpeed(boosted) -> st/s; walkSpeed() -> st/s; isDay(hour) -> boolean;
--   out(seed, hour, day) -> boolean; homeSlot(nest, index) -> {x, y, z}; legPoints(layout, kind, mouthId, spot, from,
--   index) -> { {x, y, z} }; lengthOf(points) -> number; pointAt(points, dist) -> (x, y, z, dx, dz);
--   pickMouth(layout, net, x, z, threats, gopherSpeed, threatSpeed) -> (Mouth?, margin); threatened(x, y, z, threats,
--   radius) -> boolean; act(seed, n) -> string; hash(...) -> [0, 1)
-- No side effects on require.

local Motion = require("../Routes/Motion")
local SquirrelMotor = require("../Movement/SquirrelMotor")

local GopherRules = {}

GopherRules.C = {
	margin = 1.10, -- the gopher runs this much faster than the fastest squirrel (the owner: "always just faster")
	walk = 9.0, -- st/s, going out and home unhurried (a squirrel walks 18)
	scatterRadius = 24, -- studs: a squirrel or a person this near a gopher that is out sends it home
	dayFrom = 6.5, -- the clock hours of the gophers' day
	dayTo = 19.5,
	outByDay = 0.8, -- the share of the time a gopher is out by day
	outByNight = 0.1, -- and at night (mostly home)
	periodHours = 2, -- out or home is decided afresh every this many game hours
	tick = 0.3, -- s between the server's looks (brains are cheap: a few gophers, no pathing)
	actMin = 3, -- s an act (idle, chatter, dig) lasts at least
	actMax = 8,
	hopChance = 0.3, -- after an act, the chance it moves to another spot of the same mouth instead
	nestRing = 1.6, -- studs: the gophers lie round the nest's bed this far apart
	drawRadius = 220, -- studs from the camera: a gopher farther than this is not posed (the client)
}

-- what a gopher does at a spot (GopherClips names), and in its nest
GopherRules.ACTS = { "Idle", "Chatter", "Dig" }

-- the leg kinds (the server's attribute Leg)
GopherRules.LEG = { home = "home", out = "out", stay = "stay", hop = "hop", back = "in" }

-- a deterministic hash of numbers in [0, 1)
function GopherRules.hash(...: number): number
	local h = 2166136261
	for _, v in { ... } do
		local n = math.floor(v * 1000 + 0.5) % 4294967296
		for _ = 1, 4 do
			h = bit32.bxor(h, n % 256)
			h = (h * 16777619) % 4294967296
			n = n // 256
		end
	end
	return (h % 1000003) / 1000003
end

-- the fastest a squirrel runs: on the ground (a sprint, boosted by the chili) or on a burrow route (speedMult 1)
function GopherRules.squirrelTop(boosted: boolean): number
	local ground = SquirrelMotor.runCap(boosted)
	local route = Motion.routeSpeed(
		{ flags = { treeTravel = false }, speedMult = 1, sprintMult = 1 } :: any,
		true,
		false,
		boosted
	)
	return math.max(ground, route)
end

-- the gopher's run: just faster than that, always
function GopherRules.fleeSpeed(boosted: boolean): number
	return GopherRules.squirrelTop(boosted) * GopherRules.C.margin
end

function GopherRules.walkSpeed(): number
	return GopherRules.C.walk
end

function GopherRules.isDay(hour: number): boolean
	return hour >= GopherRules.C.dayFrom and hour < GopherRules.C.dayTo
end

-- is the gopher with this seed out at that hour of that day (decided per C.periodHours, the same everywhere)
function GopherRules.out(seed: number, hour: number, day: number): boolean
	local C = GopherRules.C
	local period = math.floor(hour / C.periodHours)
	local share = if GopherRules.isDay(hour) then C.outByDay else C.outByNight
	return GopherRules.hash(seed, day, period) < share
end

-- the act for the n-th stay of a gopher
function GopherRules.act(seed: number, n: number): string
	local i = 1 + math.floor(GopherRules.hash(seed, n, 7) * #GopherRules.ACTS)
	return GopherRules.ACTS[math.clamp(i, 1, #GopherRules.ACTS)]
end

-- where the index-th gopher of a network lies in the nest
function GopherRules.homeSlot(nest: { number }, index: number): { number }
	local a = index * 2.4
	local r = if index == 0 then 0 else GopherRules.C.nestRing
	return { nest[1] + math.cos(a) * r, nest[2], nest[3] + math.sin(a) * r }
end

local function reversed(pts: { { number } }): { { number } }
	local out: { { number } } = {}
	for i = #pts, 1, -1 do
		table.insert(out, pts[i])
	end
	return out
end

-- The polyline of a leg (world studs). kind "out": from the nest's slot along the way in reversed, out of the mouth to
-- its door and on to spot `spot`; "in": from `from` to the door, in at the mouth and along the way in to the nest's
-- slot; "hop": from `from` to spot `spot` of that mouth. `index` the gopher's place in the nest.
function GopherRules.legPoints(
	layout: any,
	kind: string,
	mouthId: string,
	spot: number,
	from: { number }?,
	index: number
): { { number } }
	local m = layout.mouth(mouthId)
	if m == nil then
		return {}
	end
	local net = layout.network(m.net)
	local slot = GopherRules.homeSlot(net.nest, index)
	local path = layout.pathIn(mouthId)
	local spotAt = m.spots[math.clamp(spot, 1, #m.spots)]
	local out: { { number } } = {}
	if kind == GopherRules.LEG.out then
		table.insert(out, slot)
		for _, q in reversed(path) do
			table.insert(out, q)
		end
		table.insert(out, m.door)
		table.insert(out, spotAt)
	elseif kind == GopherRules.LEG.back then
		if from then
			table.insert(out, from)
		end
		-- (a gopher still inside, on its way out, turns back along the way it came: no door to cross)
		local inside = from ~= nil and layout.contains(from[1], from[2] + 0.5, from[3]) ~= nil
		if not inside then
			table.insert(out, m.door)
			for _, q in path do
				table.insert(out, q)
			end
		else
			-- from the nearest point of the way in
			local best, bi = math.huge, 1
			local f = from :: { number }
			for i, q in path do
				local d = (q[1] - f[1]) ^ 2 + (q[2] - f[2]) ^ 2 + (q[3] - f[3]) ^ 2
				if d < best then
					best, bi = d, i
				end
			end
			for i = bi, #path do
				table.insert(out, path[i])
			end
		end
		table.insert(out, slot)
	elseif kind == GopherRules.LEG.hop then
		if from then
			table.insert(out, from)
		end
		table.insert(out, spotAt)
	end
	return out
end

function GopherRules.lengthOf(pts: { { number } }): number
	local l = 0
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		l += math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2)
	end
	return l
end

-- the point `dist` studs along a polyline, and the level heading there (unit; 0, 1 when there is none)
function GopherRules.pointAt(pts: { { number } }, dist: number): (number, number, number, number, number)
	if #pts == 0 then
		return 0, 0, 0, 0, 1
	end
	local left = math.max(dist, 0)
	local hx, hz = 0, 1
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local l = math.sqrt(dx * dx + dy * dy + dz * dz)
		local lv = math.sqrt(dx * dx + dz * dz)
		if lv > 1e-6 then
			hx, hz = dx / lv, dz / lv
		end
		if left <= l and l > 1e-9 then
			local u = left / l
			return a[1] + dx * u, a[2] + dy * u, a[3] + dz * u, hx, hz
		end
		left -= l
	end
	local e = pts[#pts]
	return e[1], e[2], e[3], hx, hz
end

export type Threat = { x: number, y: number, z: number, boosted: boolean? }

-- is any threat within `radius` of the point (level; a body on a bough far overhead counts as well: a gopher bolts)
function GopherRules.threatened(x: number, _y: number, z: number, threats: { Threat }, radius: number): boolean
	local r2 = radius * radius
	for _, t in threats do
		if (t.x - x) ^ 2 + (t.z - z) ^ 2 <= r2 then
			return true
		end
	end
	return false
end

-- The mouth of network `net` a gopher at (x, z) runs for: the one it reaches first by the widest margin over every
-- threat (its time to the door against each threat's, at their speeds). Returns the mouth and that margin (s; >= 0:
-- no threat gets there first).
function GopherRules.pickMouth(
	layout: any,
	net: string,
	x: number,
	z: number,
	threats: { Threat },
	gopherSpeed: number,
	threatSpeed: number
): (any?, number)
	local best, bestMargin = nil, -math.huge
	for _, m in layout.mouthsOf(net) do
		local d = m.door
		local mine = math.sqrt((d[1] - x) ^ 2 + (d[3] - z) ^ 2) / gopherSpeed
		local theirs = math.huge
		for _, t in threats do
			theirs = math.min(theirs, math.sqrt((d[1] - t.x) ^ 2 + (d[3] - t.z) ^ 2) / threatSpeed)
		end
		local margin = theirs - mine
		if margin > bestMargin + 1e-6 then
			best, bestMargin = m, margin
		end
	end
	return best, bestMargin
end

return GopherRules
