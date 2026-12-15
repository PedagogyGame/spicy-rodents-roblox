--!strict
-- ReplicatedStorage.Shared.Rides.BalloonBirds
-- The birds that fly past a balloon while the local player rides it (owner D48: "every so often a flock of birds
-- flies past"). Pure: when each flock comes and where every bird is; Client/Rides/BalloonView draws them (only for
-- its own rider, at most one flock alive, anchored parts that collide, query and touch nothing, one BulkMoveTo a
-- frame) and destroys them when the flock has passed.
--   * The schedule is seeded from the clock per leg (seedFor(balloon, liftOff)): every screen in the same basket sees
--     the same flocks at the same moments. The first comes GAP_MIN..GAP_MAX seconds after lift-off, then one every
--     GAP_MIN..GAP_MAX seconds while there is DURATION left before touchdown; DURATION < GAP_MIN, so a flock is
--     always gone before the next one comes (never two alive).
--   * A flock: COUNT_MIN..COUNT_MAX birds in a loose V, on a smooth arc round the basket (radius RADIUS_MIN..
--     RADIUS_MAX, every bird within RANGE_MIN..RANGE_MAX of the basket's axis in plan the whole time), sweeping
--     SWEEP_MIN..SWEEP_MAX radians at an even pace, its height eased from RISE_FROM to RISE_TO over the basket floor.
--     Each bird beats its wings (FLAP radians at FLAP_HZ, its own phase).
-- Interface: seedFor(b, liftOff) -> integer; schedule(seed, liftOff, land) -> { Flock }; at(flocks, t) -> Flock?;
--   bird(flock, j, t) -> dx, dy, dz, yaw (relative to the basket floor's centre, world axes; yaw Roblox's: the bird's
--   +Z faces (sin yaw, cos yaw)); wing(flock, j, t) -> radians (the wings' lift: + up); constants below.
-- Pure. No side effects on require.

local BalloonBirds = {}

BalloonBirds.GAP_MIN = 40
BalloonBirds.GAP_MAX = 70
BalloonBirds.COUNT_MIN = 4
BalloonBirds.COUNT_MAX = 6
BalloonBirds.RANGE_MIN = 15 -- every bird's distance from the basket (plan), the whole pass
BalloonBirds.RANGE_MAX = 40
BalloonBirds.SPREAD = 4 -- the V's half width and depth (a bird's offset from the flock's line)
BalloonBirds.RADIUS_MIN = BalloonBirds.RANGE_MIN + BalloonBirds.SPREAD
BalloonBirds.RADIUS_MAX = BalloonBirds.RANGE_MAX - BalloonBirds.SPREAD - 1 -- (the V's depth adds a little)
BalloonBirds.SWEEP_MIN = math.rad(110)
BalloonBirds.SWEEP_MAX = math.rad(160)
BalloonBirds.DURATION = 16 -- seconds a flock takes to pass
BalloonBirds.RISE_MIN = -6 -- studs over the basket floor (start and end heights picked in this range)
BalloonBirds.RISE_MAX = 14
BalloonBirds.FLAP = math.rad(38)
BalloonBirds.FLAP_HZ = 2.6

export type Flock = {
	at: number, -- ride clock: the flock appears
	duration: number,
	count: number,
	radius: number,
	theta0: number, -- the start bearing round the basket
	sweep: number, -- signed: + anticlockwise seen from above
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

function BalloonBirds.schedule(seed: number, liftOff: number, land: number): { Flock }
	local r = rng(seed)
	local out: { Flock } = {}
	local t = liftOff + lerp(BalloonBirds.GAP_MIN, BalloonBirds.GAP_MAX, r())
	while t + BalloonBirds.DURATION <= land do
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
		local sweep = lerp(BalloonBirds.SWEEP_MIN, BalloonBirds.SWEEP_MAX, r())
		table.insert(out, {
			at = t,
			duration = BalloonBirds.DURATION,
			count = count,
			radius = lerp(BalloonBirds.RADIUS_MIN, BalloonBirds.RADIUS_MAX, r()),
			theta0 = r() * 2 * math.pi,
			sweep = if r() < 0.5 then -sweep else sweep,
			riseFrom = lerp(BalloonBirds.RISE_MIN, BalloonBirds.RISE_MAX, r()),
			riseTo = lerp(BalloonBirds.RISE_MIN, BalloonBirds.RISE_MAX, r()),
			offsets = offsets,
			phases = phases,
		})
		t += BalloonBirds.DURATION + lerp(BalloonBirds.GAP_MIN, BalloonBirds.GAP_MAX, r())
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

-- Bird j of a flock at t: its offset from the basket floor's centre (world axes) and its yaw.
function BalloonBirds.bird(f: Flock, j: number, t: number): (number, number, number, number)
	local u = math.clamp((t - f.at) / f.duration, 0, 1)
	local th = f.theta0 + f.sweep * u
	local dir = if f.sweep >= 0 then 1 else -1
	-- on the circle: radial (cos th, sin th) in (x, z); the way along it (the tangent) and across it (outward)
	local cx, cz = f.radius * math.cos(th), f.radius * math.sin(th)
	local tx, tz = -math.sin(th) * dir, math.cos(th) * dir
	local ox, oz = math.cos(th), math.sin(th)
	local o = f.offsets[j]
	local x = cx + ox * o[1] + tx * o[2]
	local z = cz + oz * o[1] + tz * o[2]
	local e = u * u * (3 - 2 * u)
	local y = lerp(f.riseFrom, f.riseTo, e) + math.abs(o[1]) * 0.3
	return x, y, z, math.atan2(tx, tz)
end

function BalloonBirds.wing(f: Flock, j: number, t: number): number
	return BalloonBirds.FLAP * math.sin(2 * math.pi * BalloonBirds.FLAP_HZ * t + f.phases[j])
end

return BalloonBirds
