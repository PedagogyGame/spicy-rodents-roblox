--!strict
-- ReplicatedStorage.Shared.Rides.BalloonBirds
-- The birds that fly past a balloon while the local player rides it (owner D48: "every so often a flock of birds
-- flies past"). Pure: when each flock comes and where every bird is; Client/Rides/BalloonView draws them (only for
-- its own rider, at most one flock alive, anchored parts that collide, query and touch nothing, one BulkMoveTo a
-- frame) and destroys them when the flock has passed.
--   * The schedule is seeded from the clock per leg (seedFor(balloon, liftOff)): every screen in the same basket sees
--     the same flocks at the same moments. Flocks come only while the balloon is high: within the leg's window
--     [from, to] (the caller's: Client/Rides/BalloonView passes the leg's cruise, from the climb's end to the
--     descent's start, so no bird ever skims the ground, the station kit or a wild tree's crown by a pad). The first
--     comes GAP_MIN..GAP_MAX seconds after lift-off (and not before the window opens), then one GAP_MIN..GAP_MAX
--     seconds after the last one came, while it can pass (DURATION) before the window closes; DURATION < GAP_MIN, so a
--     flock is always gone before the next one comes (never two alive).
--   * A flock: COUNT_MIN..COUNT_MAX birds in a loose V that flies PAST the basket on a straight line (in the
--     basket's frame, at an even pace, headed along it): in from FAR studs off, nearest the basket's axis at the
--     middle of the pass (its radius RADIUS_MIN..RADIUS_MAX off: every bird's nearest is within RANGE_MIN..RANGE_MAX
--     of the axis in plan, and none ever nearer than RANGE_MIN), out to FAR again; theta0 is the bearing of that
--     nearest point and sweep the bearing the line turns through end to end (signed: + anticlockwise seen from
--     above). Its height eases from riseFrom to riseTo over the basket floor. It fades in and out over its first and
--     last FADE seconds (far off by then: nothing pops). Each bird beats its wings (FLAP radians at FLAP_HZ, its own
--     phase).
-- Interface: seedFor(b, liftOff) -> integer; schedule(seed, liftOff, land, from?, to?) -> { Flock } (from, to: the
--   window flocks fly in, clock times; default lift-off and touchdown); at(flocks, t) -> Flock?; bird(flock, j, t) ->
--   dx, dy, dz, yaw (relative to the basket floor's centre, world axes; yaw Roblox's: the bird's +Z faces (sin yaw,
--   cos yaw)); radius(flock, t) -> studs (the flock's line from the basket's axis); shown(flock, t) -> 0..1 (its
--   fade); wing(flock, j, t) -> radians (the wings' lift: + up); constants below.
-- Pure. No side effects on require.

local BalloonBirds = {}

BalloonBirds.GAP_MIN = 40
BalloonBirds.GAP_MAX = 70
BalloonBirds.COUNT_MIN = 4
BalloonBirds.COUNT_MAX = 6
BalloonBirds.RANGE_MIN = 15 -- every bird's distance from the basket's axis (plan): never nearer, and its nearest
BalloonBirds.RANGE_MAX = 40 -- on the pass no further
BalloonBirds.SPREAD = 4 -- the V's half width and depth (a bird's offset from the flock's line)
BalloonBirds.RADIUS_MIN = BalloonBirds.RANGE_MIN + BalloonBirds.SPREAD
BalloonBirds.RADIUS_MAX = BalloonBirds.RANGE_MAX - BalloonBirds.SPREAD - 1 -- (the V's depth adds a little)
BalloonBirds.FAR = 120 -- studs off the basket's axis a pass starts and ends
BalloonBirds.FADE = 1.5 -- seconds a flock takes to fade in (and out)
BalloonBirds.DURATION = 24 -- seconds a flock takes to pass
BalloonBirds.RISE_MIN = -6 -- studs over the basket floor (start and end heights picked in this range)
BalloonBirds.RISE_MAX = 14
BalloonBirds.FLAP = math.rad(38)
BalloonBirds.FLAP_HZ = 2.6

export type Flock = {
	at: number, -- ride clock: the flock appears
	duration: number,
	count: number,
	radius: number,
	theta0: number, -- the bearing of the line's nearest point to the basket's axis
	sweep: number, -- the bearing turned end to end, signed: + anticlockwise seen from above (the way it flies)
	riseFrom: number,
	riseTo: number,
	offsets: { { number } }, -- each bird's { across, along } in the V
	phases: { number },
}

-- a small deterministic generator (an LCG): the same seed draws the same numbers on every screen
local function rng(seed: number): () -> number
	local s = math.floor(math.abs(seed)) % 2147483647
	if s == 0 then
		s = 1
	end
	return function(): number
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
end

function BalloonBirds.seedFor(b: number, liftOff: number): number
	return (math.floor(liftOff * 10 + 0.5) * 7919 + b * 104729) % 2147483646 + 1
end

local function lerp(a: number, b: number, u: number): number
	return a + (b - a) * u
end

function BalloonBirds.schedule(seed: number, liftOff: number, land: number, from: number?, to: number?): { Flock }
	local r = rng(seed)
	local out: { Flock } = {}
	local open = math.max(liftOff, from or liftOff)
	local close = math.min(land, to or land)
	local t = math.max(liftOff + lerp(BalloonBirds.GAP_MIN, BalloonBirds.GAP_MAX, r()), open)
	while t + BalloonBirds.DURATION <= close do
		local count = BalloonBirds.COUNT_MIN + math.floor(r() * (BalloonBirds.COUNT_MAX - BalloonBirds.COUNT_MIN + 1))
		count = math.min(count, BalloonBirds.COUNT_MAX)
		local offsets, phases = {}, {}
		for j = 1, count do
			-- the V: the leader at the point, the others alternately left and right, each further back
			local rank = j // 2
			local side = if j == 1 then 0 elseif j % 2 == 0 then -1 else 1
			local across = side * math.min(BalloonBirds.SPREAD, rank * 1.6)
			local along = -math.min(BalloonBirds.SPREAD, rank * 1.4)
			table.insert(offsets, { across, along })
			table.insert(phases, r() * 2 * math.pi)
		end
		local radius = lerp(BalloonBirds.RADIUS_MIN, BalloonBirds.RADIUS_MAX, r())
		local sweep = 2 * math.acos(radius / BalloonBirds.FAR)
		table.insert(out, {
			at = t,
			duration = BalloonBirds.DURATION,
			count = count,
			radius = radius,
			theta0 = r() * 2 * math.pi,
			sweep = if r() < 0.5 then -sweep else sweep,
			riseFrom = lerp(BalloonBirds.RISE_MIN, BalloonBirds.RISE_MAX, r()),
			riseTo = lerp(BalloonBirds.RISE_MIN, BalloonBirds.RISE_MAX, r()),
			offsets = offsets,
			phases = phases,
		})
		t += lerp(BalloonBirds.GAP_MIN, BalloonBirds.GAP_MAX, r())
	end
	return out
end

-- The flock alive at t (at most one), or nil.
function BalloonBirds.at(flocks: { Flock }, t: number): Flock?
	for _, f in flocks do
		if t >= f.at and t < f.at + f.duration then
			return f
		end
	end
	return nil
end

-- The flock's line at t: how far along it is from its nearest point (studs, - before, + after) and the line's half
-- length (from the nearest point out to FAR).
local function along(f: Flock, t: number): (number, number)
	local u = math.clamp((t - f.at) / f.duration, 0, 1)
	local half = math.sqrt(math.max(BalloonBirds.FAR ^ 2 - f.radius ^ 2, 0))
	return (2 * u - 1) * half, half
end

-- The flock's line from the basket's axis at t (plan studs): FAR at both ends of the pass, its radius at the middle.
function BalloonBirds.radius(f: Flock, t: number): number
	local d = along(f, t)
	return math.sqrt(f.radius * f.radius + d * d)
end

-- How much of the flock is shown at t (0: not at all, 1: all): faded in over its first FADE seconds, out over its last.
function BalloonBirds.shown(f: Flock, t: number): number
	local a = (t - f.at) / BalloonBirds.FADE
	local b = (f.at + f.duration - t) / BalloonBirds.FADE
	local v = math.clamp(math.min(a, b), 0, 1)
	return v * v * (3 - 2 * v)
end

-- Bird j of a flock at t: its offset from the basket floor's centre (world axes) and its yaw (the way it flies).
function BalloonBirds.bird(f: Flock, j: number, t: number): (number, number, number, number)
	local u = math.clamp((t - f.at) / f.duration, 0, 1)
	local d = along(f, t)
	local dir = if f.sweep >= 0 then 1 else -1
	-- the nearest point's bearing: out (cos th, sin th) in (x, z); the way it flies, square to it
	local ox, oz = math.cos(f.theta0), math.sin(f.theta0)
	local tx, tz = -oz * dir, ox * dir
	local o = f.offsets[j]
	-- (the V: across it outward, along it back from the leader)
	local x = ox * (f.radius + o[1]) + tx * (d + o[2])
	local z = oz * (f.radius + o[1]) + tz * (d + o[2])
	local e = u * u * (3 - 2 * u)
	local y = lerp(f.riseFrom, f.riseTo, e) + math.abs(o[1]) * 0.3
	return x, y, z, math.atan2(tx, tz)
end

function BalloonBirds.wing(f: Flock, j: number, t: number): number
	return BalloonBirds.FLAP * math.sin(2 * math.pi * BalloonBirds.FLAP_HZ * t + f.phases[j])
end

return BalloonBirds
