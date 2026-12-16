--!strict
-- ReplicatedStorage.Shared.Rides.Balloon
-- The hot air balloon ride's one source of truth (owner D48: "7 landing stations ... The balloon flies from one
-- station to the next on its own and lands at each one ... a no-control ride, like the sky lift"; D48 amendment:
-- "only stay docked for 5 min, then leave on its own, just solo with the pilot, if no riders join, voyage should be
-- smooth gentle"; second amendment: two balloons on the one loop). Pure: no Instances, no engine calls, no side
-- effects on require. Every bake, the server and the client read the ride from this module and from nothing else.
--
-- THE CONTRACT
--   * Studs, seconds, radians. Yaw is Roblox's: CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0). The balloon's own
--     frame (data/art/balloon.json): origin the centre of the basket floor, +Y up, +Z the basket's FRONT, so the
--     front faces world (sin yaw, 0, cos yaw). pose() is that frame in the world: x, y, z, yaw, then a small sway
--     as pitch (about the balloon's X) and roll (about its Z): CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) *
--     CFrame.Angles(pitch, 0, roll).
--   * The clock: t = workspace:GetServerTimeNow() - ReplicatedStorage:GetAttribute(EPOCH_ATTRIBUTE) (the server
--     writes it once; the sky lift's pattern). No pose is ever sent: every screen draws both balloons from t.
--   * The loop: STATIONS in loop order, a leg from each to the next and from the last back to the first. Loop time
--     sigma in [0, period()): leg i starts at legs()[i].start landed at station i for DWELL seconds (the 5 minutes),
--     lifts off at .liftOff whether or not anyone boarded, and touches down at station i + 1 at .land (= the next
--     leg's start). Balloon b (1..BALLOONS) is at loop time (t + (b - 1) * period() / BALLOONS) % period(): balloon 2
--     is half a loop ahead of balloon 1, so they are never landed at one station nor on one leg together.
--   * A leg's flight, all eased (speeds, and so the path, have no corners; acceleration and jerk stay small):
--     climb straight up from the pad (vertical speed eased up to CLIMB_SPEED and back to 0 at the leg's cruise
--     height); BLEND studs below cruise the drift starts: along the straight line from pad to pad bowed sideways
--     by a gentle arc (DRIFT of the leg, at most DRIFT_MAX), speed eased up to the leg's cruise speed (CRUISE_SPEED
--     MIN..MAX) and down to 0 over the next pad; the descent starts so that it is BLEND below cruise exactly when the
--     drift ends, and eases to 0 at touchdown (DESCENT_SPEED). Yaw turns from the station's landed yaw to the next
--     station's, eased over the flight. Sway grows with height over the ground left behind and ahead: over a pad
--     level blended from the `from` pad's to the `to` pad's as the drift goes (padLevel), so it is 0 on either pad
--     and comes in through the climb and goes through the descent even between pads far apart in height: SWAY
--     radians, slow (SWAY_PERIODS).
--   * Riders: SEATS places per balloon (sockets.riders), standing; the pilot at sockets.pilot; the burner flame at
--     sockets.burner. Sockets come from the art (generated BalloonArt, data/art/balloon.json) and default to the
--     greybox's (SOCKETS) while the art has none. A rider boards while the balloon is landed at the station, rides
--     one leg, and is set down at the next station at setDownSpot(station, seat) after .land.
--   * Landed, the basket floor (the frame's origin) stands SKIDS over the pad's top (the basket's skids under it).
--   * Stations: pad centre (x, z), pad top y (PAD_RADIUS round, its top max(ground) + PAD_LIFT), landed yaw (the
--     balloon's front toward the attendant, the sign and the way people come), a wild tree (data/art/balloon.json
--     trees wild_a, wild_b) at two of them treeDistance(tree) from the pad, its narrowest side (TREES.face) to the
--     pad: the envelope's descent column stays clear of its canopy.
-- Interface (pure; tables returned are frozen and shared):
--   CONSTANTS above and below; STATIONS; LOOP_ORDER_NOTE
--   build(stations?) -> Model (specs: a loop over edited stations); use(Model?) (nil: the default loop)
--   period() -> seconds of one loop; legs() -> { Leg }; legOf(sigma) -> index, Leg; sigmaOf(b, t) -> loop time
--   pose(b, t) -> x, y, z, yaw, pitch, roll (pitch, roll: the envelope's sway); velocity(b, t) -> vx, vy, vz (studs/s,
--   finite differences); airborne(b, t) -> 0..1 (the sway's share: 0 on a pad)
--   phase(b, t) -> "landed" | "climb" | "cruise" | "descend", leg index
--   stationAt(b, t) -> station index? (landed there now); landedAt(station, t) -> balloon? (which one is landed)
--   toLiftOff(b, t) -> seconds? (landed: until it lifts off); toLanding(b, t) -> seconds? (flying: until touchdown)
--   ride(b, t) -> from, to, liftOffT, landT (the leg of the dwell or flight balloon b is in now, absolute clock times)
--   highWindow(b, t) -> fromT, toT (that leg's cruise: the climb's end to the descent's start, absolute clock times)
--   ahead(b, t, dists) -> { {x, y, z} } (where balloon b will be, for each ground distance in `dists` further along
--     its flight, the landing pad past touchdown: Client/Rides/BalloonView streams the ground there in ahead of it)
--   nextBalloon(station, t) -> balloon, seconds (the sooner of the two to be landed here; 0 when one is)
--   sockets() -> { pilot, riders, burner } (balloon frame, studs; pilot and riders { x, y, z, yaw }); seatWorld(b, k,
--   t) -> x, y, z, yaw (rider k's feet; the body's yaw); setDownSpot(station, k) -> x, y, z, yaw (a body's yaw,
--   facing out);
--   attendantSpot(station) -> x, y, z, yaw (the figure's frame, +Z its face: toward the basket);
--   signSpot(station) -> x, y, z, yaw; flagSpot(station) -> x, y, z; treeSpot(station) -> (x, z, yaw)? (the tree's
--   frame: its local TREES[tree].face direction points at the pad); treeDistance(tree) -> studs
--   CRUISE_MIN, CRUISE_MAX (the lowest and highest cruise heights, basket floor, world Y); groundTrack() -> { {
--     from, to, cruiseY, points = { {x, z} } } } (each leg's ground track every TRACK_STEP studs, pad to pad: for the
--     far scenery's lane to check the view from up there); legWaypoints(i) -> { {x, z} }
--   clock(serverNow, epoch) -> t; rideTag(b, k) -> "balloon<b>/<k>" (a rider's Ride attribute); parseRide(value) ->
--     (b?, k?); isBalloonRide(value) -> boolean; burning(b, t) -> boolean (a burst is on: BURN_*); burnLevel(b, t)
--     -> 0..1 (eased); burnsOf(leg) -> { { from, to } } (seconds from lift-off)

local Data = require("../Data")

local Balloon = {}

export type Station = {
	id: string,
	name: string, -- the sign's name
	area: string, -- the brief's area (D48)
	x: number,
	z: number,
	y: number, -- the pad's top
	yaw: number, -- the landed balloon's front faces (sin yaw, cos yaw): the attendant's side
	tree: string?, -- "wild_a" | "wild_b"
	treeBearing: number?, -- radians: the tree trunk stands at (x + d sin b, z + d cos b), d = TREE_DISTANCE
}
export type Leg = {
	index: number,
	from: number,
	to: number,
	start: number, -- loop time it lands at `from` (the dwell starts)
	liftOff: number, -- start + DWELL
	land: number, -- touchdown at `to`
	cruiseY: number,
	speed: number, -- cruise speed over the ground
	distance: number, -- pad to pad, plan
	bow: number, -- sideways bow of the track (studs at the middle; signed: + to the right of travel)
	climbT: number, -- seconds of the climb
	descentT: number,
	driftAt: number, -- seconds after lift-off the drift starts
	driftT: number, -- its seconds
	descentAt: number, -- seconds after lift-off the descent starts
	flight: number, -- seconds lift-off to touchdown
	yawFrom: number,
	yawTurn: number, -- radians turned over the flight (the wrapped difference)
}
export type Model = { stations: { Station }, legs: { Leg }, period: number, cruiseMin: number, cruiseMax: number }

Balloon.RIDE_ID = "balloon"
Balloon.EPOCH_ATTRIBUTE = "BalloonEpoch"
Balloon.BALLOONS = 2
Balloon.SEATS = 4
Balloon.DWELL = 300 -- owner, D48 amendment: "only stay docked for 5 min"
Balloon.CRUISE_SPEED_MIN = 10 -- studs/s over the ground (the amendment: "smooth gentle")
Balloon.CRUISE_SPEED_MAX = 14
-- seconds of drift a leg aims at: speed = clamp(distance / this, MIN, MAX). Low enough that every leg but the
-- shortest cruises at the brief's top speed: the flights stay near the owner's 2-4 minutes (the long ones are named in
-- LONG_LEGS) and the loop near 63 minutes.
Balloon.LEG_TARGET = 100
Balloon.DRIFT_RAMP = 30 -- seconds the drift speed takes to ease up (and down)
Balloon.CLIMB_SPEED = 3.5 -- studs/s up
Balloon.CLIMB_RAMP = 10
Balloon.DESCENT_SPEED = 3 -- studs/s down
Balloon.DESCENT_RAMP = 12
Balloon.BLEND = 30 -- studs under cruise where the drift starts (climbing) and ends (descending)
Balloon.DRIFT = 0.04 -- of a leg's length: the sideways bow of its track
Balloon.DRIFT_MAX = 60
Balloon.SWAY = math.rad(1.2) -- the basket's slight sway at full height
Balloon.SWAY_PERIODS = table.freeze({ 11.3, 8.7 }) -- seconds (pitch, roll)
Balloon.SWAY_RISE = 25 -- studs over the pad where the sway is full
Balloon.PAD_RADIUS = 12
Balloon.PAD_LIFT = 0.25 -- the pad's top over the highest ground under it (at least)
Balloon.COLUMN = 16 -- studs round a pad's axis kept clear from the pad's top to cruise (the envelope and margin)
-- The wild trees (data/art/balloon.json trees: the art lane's measures). The brief put their trunks 25-35 studs from
-- the pad; the art's canopies reach 45-65 studs from the trunk (leaves hanging to 7 studs over the ground), so a
-- pad that near would be under the crown. Each tree instead turns its narrowest side to the pad (face: the local
-- direction, as a yaw, that points at the pad: its pieces' boxes reach at most `reach` that way) and stands
-- treeDistance = reach + ENVELOPE_RADIUS + TREE_MARGIN from the pad's axis: the envelope comes down clear of every
-- leaf (tests/unit/balloon_clearance.spec measures the art's pieces).
Balloon.TREES = table.freeze({
	wild_a = table.freeze({ face = -math.pi / 2, reach = 46 }), -- local -X: 45.8 (+X 65.3, +Z 51.6, -Z 64.3)
	wild_b = table.freeze({ face = 0, reach = 45 }), -- local +Z: 44.7 (+X 53.7, -X 46.4, -Z 45.3)
})
Balloon.TREE_MARGIN = 6
Balloon.TREE_OPEN = 18 -- the greybox tree (no art): nothing of it nearer the pad's axis than this
Balloon.ATTENDANT_R = 10 -- the attendant stands on the pad's rim, in front of the basket
Balloon.SET_DOWN_R = 7.5 -- riders are set down on the pad, behind the basket
Balloon.SIGN_R = 18
Balloon.FLAG_R = 22 -- (its flag flies over the envelope's reach: clear of COLUMN)
Balloon.TRACK_STEP = 50
-- the greybox's dimensions and sockets (balloon frame); the art's (generated BalloonArt) win when it has them
Balloon.HEIGHT = 34 -- basket floor to the envelope's crown
Balloon.ENVELOPE_RADIUS = 12.2 -- (the art's 12.18)
Balloon.BASKET_RADIUS = 3.25 -- (the art's 3.21)
Balloon.SKIDS = 0.67 -- the basket floor over the ground it stands on (the art's groundY: its skids' underside)
Balloon.BASKET_HEIGHT = 3.6
-- { x, y, z, yaw }: a body there is CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) in the balloon's frame (its
-- LookVector the way it faces: yaw pi faces the front); the side places look out over the sides (the art's). Spaced
-- for a townsperson (2.49 studs across the arms): no two bodies, the pilot or the basket's wall meet
-- (tests/unit/balloon_places.spec).
Balloon.SOCKETS = table.freeze({
	pilot = table.freeze({ 0, 0, -1.85, math.pi }),
	riders = table.freeze({
		table.freeze({ -1.6, 0, 0, math.pi / 2 }),
		table.freeze({ 1.6, 0, 0, -math.pi / 2 }),
		table.freeze({ -1.45, 0, 2.05, math.pi }),
		table.freeze({ 1.45, 0, 2.05, math.pi }),
	}),
	burner = table.freeze({ 0, 8.1, 0 }),
})

-- The seven stations, in loop order (short legs round the map: the park, the beach, the off-road field, the meadow
-- below the Quay, the estates, Lookout Hill, the west meadow). Each spot was chosen against the town's data (roads,
-- paths, lots, pads, venues, hollow trees, lanes, every tree's crown; tests/unit/balloon_stations.spec) and the pad's
-- top is the ground's highest under it plus PAD_LIFT (on Lookout Hill's slope the pad is a plinth).
Balloon.STATIONS = table.freeze({
	table.freeze({
		id = "north_park",
		name = "NORTH PARK",
		area = "North Park",
		x = -400,
		z = 1045,
		y = 11.75,
		yaw = 2.776,
		tree = "wild_a",
		treeBearing = 0, -- the tree north of the pad
	} :: Station),
	table.freeze({
		id = "kite_beach",
		name = "KITE BEACH",
		area = "the kite beach",
		x = 1240,
		z = 1290,
		y = 3.8,
		yaw = -2.376,
	} :: Station),
	table.freeze({
		id = "back_field",
		name = "BACK FIELD",
		area = "the off-road district",
		x = 3290,
		z = 640,
		y = 44.25,
		yaw = -1.763,
	} :: Station),
	table.freeze({
		id = "quay_meadow",
		name = "QUAY MEADOW",
		area = "the meadow south of Bellwether Quay",
		x = 2450,
		z = -800,
		y = 11.2,
		yaw = -1.255,
	} :: Station),
	table.freeze({
		id = "estates",
		name = "ESTATES LAWN",
		area = "the South Estates grounds between the two mansions",
		x = -20,
		z = -1120,
		y = 3.05,
		yaw = 0.018,
	} :: Station),
	table.freeze({
		id = "lookout",
		name = "LOOKOUT HILL",
		area = "Lookout Hill, behind the Lookout near the sky lift's summit",
		x = -1060,
		z = -1795,
		y = 105.65,
		yaw = 0.533,
	} :: Station),
	table.freeze({
		id = "west_meadow",
		name = "WEST MEADOW",
		area = "the open land past the Westside houses",
		x = -1550,
		z = 0,
		y = 7.85,
		yaw = 1.571,
		tree = "wild_b",
		treeBearing = -math.pi / 2, -- the tree west of the pad
	} :: Station),
}) :: { Station }

-- Each leg's cruise height (basket floor, world Y): the highest thing within the balloon's reach of its track plus a
-- margin (tests/unit/balloon_clearance.spec holds every sample of every leg to it against the baked world).
Balloon.CRUISE = table.freeze({ 165, 120, 190, 210, 180, 180, 170 })
-- The legs whose flights run over 4 minutes at the top cruise speed, and why (tests/unit/balloon_path.spec): every
-- other leg lands within 240 s of lift-off.
Balloon.LONG_LEGS = table.freeze({
	[3] = "BACK FIELD to QUAY MEADOW: 1,667 studs, but its cruise (190) clears the off-road pines by only 13.7, so it "
		.. "climbs and descends far (about 242 s)",
	[4] = "QUAY MEADOW to ESTATES LAWN: the longest leg, 2,491 studs at 14 studs/s over the estate oaks (about 326 s)",
})

local function smooth01(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- Distance moved after tau seconds of a move of length L at cruise speed v with an eased ramp of T seconds at each
-- end (speed v * smoothstep): total time L / v + T. Continuous speed and acceleration.
local function eased(L: number, v: number, T: number, tau: number): number
	local total = L / v + T
	if tau <= 0 then
		return 0
	elseif tau >= total then
		return L
	end
	local function up(t: number): number
		local u = t / T
		return v * T * (u * u * u - u * u * u * u / 2)
	end
	if tau < T then
		return up(tau)
	elseif tau > total - T then
		return L - up(total - tau)
	end
	return v * T / 2 + v * (tau - T)
end

local function easedTime(L: number, v: number, T: number): number
	return L / v + T
end

-- the time at which an eased move has gone `d` (bisection; monotonic)
local function timeAt(L: number, v: number, T: number, d: number): number
	local lo, hi = 0, easedTime(L, v, T)
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if eased(L, v, T, mid) < d then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

function Balloon.build(stations: { Station }?, cruise: { number }?): Model
	local st = stations or Balloon.STATIONS
	local cr = cruise or Balloon.CRUISE
	local n = #st
	assert(n >= 2 and #cr == n, "balloon: a cruise height per leg")
	local legs: { Leg } = {}
	local t = 0
	local lo, hi = math.huge, -math.huge
	for i = 1, n do
		local a, b = st[i], st[i % n + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local dist = math.sqrt(dx * dx + dz * dz)
		local v = math.clamp(dist / Balloon.LEG_TARGET, Balloon.CRUISE_SPEED_MIN, Balloon.CRUISE_SPEED_MAX)
		assert(dist >= v * Balloon.DRIFT_RAMP, "balloon: a leg shorter than its ramps")
		local Y = cr[i]
		local up, down = Y - a.y - Balloon.SKIDS, Y - b.y - Balloon.SKIDS
		assert(up >= Balloon.BLEND + Balloon.CLIMB_SPEED * Balloon.CLIMB_RAMP, "balloon: cruise too low over " .. a.id)
		assert(
			down >= Balloon.BLEND + Balloon.DESCENT_SPEED * Balloon.DESCENT_RAMP,
			"balloon: cruise too low over " .. b.id
		)
		local climbT = easedTime(up, Balloon.CLIMB_SPEED, Balloon.CLIMB_RAMP)
		local descentT = easedTime(down, Balloon.DESCENT_SPEED, Balloon.DESCENT_RAMP)
		local driftAt = timeAt(up, Balloon.CLIMB_SPEED, Balloon.CLIMB_RAMP, up - Balloon.BLEND)
		local driftT = easedTime(dist, v, Balloon.DRIFT_RAMP)
		local toBlend = timeAt(down, Balloon.DESCENT_SPEED, Balloon.DESCENT_RAMP, Balloon.BLEND)
		local descentAt = driftAt + driftT - toBlend
		assert(descentAt >= climbT, "balloon: a leg too short to reach its cruise height")
		local flight = descentAt + descentT
		local bow = math.min(Balloon.DRIFT * dist, Balloon.DRIFT_MAX) * (if i % 2 == 0 then -1 else 1)
		local leg: Leg = {
			index = i,
			from = i,
			to = i % n + 1,
			start = t,
			liftOff = t + Balloon.DWELL,
			land = t + Balloon.DWELL + flight,
			cruiseY = Y,
			speed = v,
			distance = dist,
			bow = bow,
			climbT = climbT,
			descentT = descentT,
			driftAt = driftAt,
			driftT = driftT,
			descentAt = descentAt,
			flight = flight,
			yawFrom = a.yaw,
			yawTurn = wrap(b.yaw - a.yaw),
		}
		table.insert(legs, table.freeze(leg) :: any)
		t = leg.land
		lo, hi = math.min(lo, Y), math.max(hi, Y)
	end
	return { stations = st, legs = legs, period = t, cruiseMin = lo, cruiseMax = hi }
end

local defaultModel: Model? = nil
local function M(): Model
	if defaultModel == nil then
		defaultModel = Balloon.build()
	end
	return defaultModel :: Model
end

-- A loop over other stations (specs); nil goes back to the default.
function Balloon.use(model: Model?)
	defaultModel = model
end

function Balloon.period(): number
	return M().period
end

function Balloon.legs(): { Leg }
	return M().legs
end

function Balloon.stations(): { Station }
	return M().stations
end

function Balloon.legOf(sigma: number): (number, Leg)
	local m = M()
	local s = sigma % m.period
	local legs = m.legs
	local lo, hi = 1, #legs
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if legs[mid].start <= s then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo, legs[lo]
end

function Balloon.sigmaOf(b: number, t: number): number
	local P = M().period
	return (t + (b - 1) * P / Balloon.BALLOONS) % P
end

-- position on a leg tau seconds after lift-off (before: on the `from` pad; after: on the `to` pad), and the share of
-- the drift done (0..1)
local function flightAt(m: Model, leg: Leg, tau: number): (number, number, number, number, number)
	local a, b = m.stations[leg.from], m.stations[leg.to]
	-- (the basket floor stands SKIDS over the pad's top)
	local ya, yb = a.y + Balloon.SKIDS, b.y + Balloon.SKIDS
	local y
	if tau < leg.descentAt then
		y = ya + eased(leg.cruiseY - ya, Balloon.CLIMB_SPEED, Balloon.CLIMB_RAMP, tau)
	else
		y = leg.cruiseY - eased(leg.cruiseY - yb, Balloon.DESCENT_SPEED, Balloon.DESCENT_RAMP, tau - leg.descentAt)
	end
	local d = eased(leg.distance, leg.speed, Balloon.DRIFT_RAMP, tau - leg.driftAt)
	local u = d / leg.distance
	local dx, dz = (b.x - a.x) / leg.distance, (b.z - a.z) / leg.distance
	local side = leg.bow * math.sin(math.pi * u)
	-- right of travel: (-dz, dx)
	local x = a.x + (b.x - a.x) * u - dz * side
	local z = a.z + (b.z - a.z) * u + dx * side
	-- the yaw turns over the whole flight, smootherstep (zero rate and turning acceleration at both ends)
	local f = math.clamp(tau / leg.flight, 0, 1)
	local e = f * f * f * (f * (f * 6 - 15) + 10)
	return x, y, z, leg.yawFrom + leg.yawTurn * e, u
end

-- The height of the basket floor over the pad level under the flight: the `from` pad's top blended into the `to`
-- pad's by the drift's share done (eased), so 0 landed on either pad and continuous everywhere (the nearer or the
-- higher pad alone would hold the sway off for the whole climb or descent between pads of different heights).
local function padLevel(m: Model, leg: Leg, u: number): number
	local a, c = m.stations[leg.from], m.stations[leg.to]
	return a.y + (c.y - a.y) * smooth01(u)
end

function Balloon.pose(b: number, t: number): (number, number, number, number, number, number)
	local m = M()
	local sigma = Balloon.sigmaOf(b, t)
	local _, leg = Balloon.legOf(sigma)
	local tau = sigma - leg.liftOff
	local x, y, z, yaw, u = flightAt(m, leg, tau)
	if tau <= 0 then
		return x, y, z, yaw, 0, 0
	end
	-- the sway grows with height over the pad level (padLevel: nothing on either pad), slow and small
	local over = y - padLevel(m, leg, u) - Balloon.SKIDS
	local k = smooth01(over / Balloon.SWAY_RISE) * Balloon.SWAY
	local P = Balloon.SWAY_PERIODS
	local pitch = k * math.sin(2 * math.pi * t / P[1] + b)
	local roll = k * math.sin(2 * math.pi * t / P[2] + 2 * b)
	return x, y, z, yaw, pitch, roll
end

-- How far balloon b is into its free flight at t, 0..1: 0 on (and just over) a pad, 1 from SWAY_RISE studs over the
-- pad level (padLevel) up (the sway, the breathing and the basket's swing scale with it: Shared/Rides/BalloonRig).
function Balloon.airborne(b: number, t: number): number
	local m = M()
	local sigma = Balloon.sigmaOf(b, t)
	local _, leg = Balloon.legOf(sigma)
	local tau = sigma - leg.liftOff
	if tau <= 0 then
		return 0
	end
	local _, y, _, _, u = flightAt(m, leg, tau)
	return smooth01((y - padLevel(m, leg, u) - Balloon.SKIDS) / Balloon.SWAY_RISE)
end

function Balloon.velocity(b: number, t: number): (number, number, number)
	local h = 0.05
	local x0, y0, z0 = Balloon.pose(b, t - h)
	local x1, y1, z1 = Balloon.pose(b, t + h)
	return (x1 - x0) / (2 * h), (y1 - y0) / (2 * h), (z1 - z0) / (2 * h)
end

function Balloon.phase(b: number, t: number): (string, number)
	local sigma = Balloon.sigmaOf(b, t)
	local i, leg = Balloon.legOf(sigma)
	local tau = sigma - leg.liftOff
	if tau < 0 then
		return "landed", i
	elseif tau < leg.driftAt then
		return "climb", i
	elseif tau < leg.descentAt then
		return "cruise", i
	end
	return "descend", i
end

function Balloon.stationAt(b: number, t: number): number?
	local phase, i = Balloon.phase(b, t)
	return if phase == "landed" then i else nil
end

function Balloon.landedAt(station: number, t: number): number?
	for b = 1, Balloon.BALLOONS do
		if Balloon.stationAt(b, t) == station then
			return b
		end
	end
	return nil
end

-- The leg balloon b is in now (its dwell at `from` or its flight to `to`): the absolute clock times of its lift-off
-- and of its touchdown.
function Balloon.ride(b: number, t: number): (number, number, number, number)
	local sigma = Balloon.sigmaOf(b, t)
	local _, leg = Balloon.legOf(sigma)
	local base = t - (sigma - leg.start)
	return leg.from, leg.to, base + Balloon.DWELL, base + Balloon.DWELL + leg.flight
end

-- The high part of the leg balloon b is in now: from the end of its climb (cruise height) to the start of its
-- descent, absolute clock times (Shared/Rides/BalloonBirds flies its flocks only then: never near the ground).
function Balloon.highWindow(b: number, t: number): (number, number)
	local sigma = Balloon.sigmaOf(b, t)
	local _, leg = Balloon.legOf(sigma)
	local lift = t - (sigma - leg.liftOff)
	return lift + leg.climbT, lift + leg.descentAt
end

-- Where balloon b will be, for each ground distance d in `dists` (ascending) further along its flight from where it
-- is at t: the first point of its flight (sampled every AHEAD_STEP seconds) at least d from here; past touchdown, its
-- landing spot. Landed (before lift-off), from the pad it lifts off from.
Balloon.AHEAD_STEP = 1
function Balloon.ahead(b: number, t: number, dists: { number }): { { number } }
	local x0, _, z0 = Balloon.pose(b, t)
	local _, _, _, landT = Balloon.ride(b, t)
	local out: { { number } } = {}
	local i = 1
	local s = t
	while i <= #dists do
		s = math.min(s + Balloon.AHEAD_STEP, landT)
		local x, y, z = Balloon.pose(b, s)
		local d = math.sqrt((x - x0) ^ 2 + (z - z0) ^ 2)
		while i <= #dists and (d >= dists[i] or s >= landT) do
			table.insert(out, { x, y, z })
			i += 1
		end
	end
	return out
end

function Balloon.toLiftOff(b: number, t: number): number?
	local _, _, liftT = Balloon.ride(b, t)
	return if t < liftT then liftT - t else nil
end

function Balloon.toLanding(b: number, t: number): number?
	local _, _, liftT, landT = Balloon.ride(b, t)
	return if t >= liftT then landT - t else nil
end

-- The sooner of the balloons to be landed at `station`: (balloon, 0) while one is; else the next to land and when.
function Balloon.nextBalloon(station: number, t: number): (number, number)
	local m = M()
	local landed = Balloon.landedAt(station, t)
	if landed then
		return landed, 0
	end
	local P = m.period
	local arrive = m.legs[station].start -- loop time a balloon lands here
	local best, bestS = 1, math.huge
	for b = 1, Balloon.BALLOONS do
		local s = (arrive - Balloon.sigmaOf(b, t)) % P
		if s < bestS then
			best, bestS = b, s
		end
	end
	return best, bestS
end

local artSockets: any = nil
function Balloon.sockets(): { pilot: { number }, riders: { { number } }, burner: { number } }
	if artSockets == nil then
		local art = Data.default():module("BalloonArt") :: any
		local s = art and art.balloon and art.balloon.sockets
		local good = type(s) == "table"
			and type(s.pilot) == "table"
			and #s.pilot == 4
			and type(s.burner) == "table"
			and type(s.riders) == "table"
			and #s.riders == Balloon.SEATS
		if good then
			for _, r in s.riders do
				good = good and type(r) == "table" and #r == 4
			end
		end
		artSockets = if good then s else Balloon.SOCKETS
	end
	return artSockets
end

local function toWorld(
	x: number,
	y: number,
	z: number,
	yaw: number,
	lx: number,
	ly: number,
	lz: number
): (number, number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	return x + lx * c + lz * s, y + ly, z - lx * s + lz * c
end

-- Rider k's feet (its socket) in the world on balloon b at t (the sway left out: the client draws it on the
-- basket, the server's copy is for perception only) and the body's yaw there (the basket's yaw + the socket's: the
-- front places face the front, the side places look out over the sides).
function Balloon.seatWorld(b: number, k: number, t: number): (number, number, number, number)
	local x, y, z, yaw = Balloon.pose(b, t)
	local p = Balloon.sockets().riders[k]
	assert(p ~= nil, "balloon: seat 1..SEATS")
	local wx, wy, wz = toWorld(x, y, z, yaw, p[1], p[2], p[3])
	return wx, wy, wz, yaw + p[4]
end

local function station(i: number): Station
	local s = M().stations[i]
	assert(s ~= nil, "balloon: no station " .. tostring(i))
	return s
end

-- Where seat k's rider is set down at station i: on the pad behind the basket, apart from each other, facing out.
function Balloon.setDownSpot(i: number, k: number): (number, number, number, number)
	local s = station(i)
	local bearing = s.yaw + math.pi + (k - (Balloon.SEATS + 1) / 2) * 0.42
	local r = Balloon.SET_DOWN_R
	-- (a body's yaw: its front is its CFrame's -Z, so bearing + pi looks out along the bearing)
	return s.x + r * math.sin(bearing), s.y, s.z + r * math.cos(bearing), bearing + math.pi
end

-- The attendant stands on the pad's rim in front of the basket, facing it.
function Balloon.attendantSpot(i: number): (number, number, number, number)
	local s = station(i)
	local r = Balloon.ATTENDANT_R
	return s.x + r * math.sin(s.yaw), s.y, s.z + r * math.cos(s.yaw), s.yaw + math.pi
end

-- The sign stands off the pad, front left (its face toward the way people come: the front); the ticket stand and its
-- flag off to the right.
-- y is the pad's top (the bake stands them on the ground).
function Balloon.signSpot(i: number): (number, number, number, number)
	local s = station(i)
	local bearing = s.yaw + 0.55
	local r = Balloon.SIGN_R
	return s.x + r * math.sin(bearing), s.y, s.z + r * math.cos(bearing), s.yaw
end

function Balloon.flagSpot(i: number): (number, number, number)
	local s = station(i)
	local bearing = s.yaw - 1.4
	local r = Balloon.FLAG_R
	return s.x + r * math.sin(bearing), s.y, s.z + r * math.cos(bearing)
end

-- The pad's axis to a wild tree's trunk.
function Balloon.treeDistance(tree: string): number
	local spec = Balloon.TREES[tree]
	assert(spec ~= nil, "balloon: no wild tree " .. tree)
	return spec.reach + Balloon.ENVELOPE_RADIUS + Balloon.TREE_MARGIN
end

-- Station i's wild tree: its trunk's foot (x, z) and yaw (CFrame.Angles(0, yaw, 0)), turned so its local
-- direction `face` (TREES) points at the pad.
function Balloon.treeSpot(i: number): (number?, number?, number?)
	local s = station(i)
	if s.tree == nil or s.treeBearing == nil then
		return nil, nil, nil
	end
	local b = s.treeBearing :: number
	local d = Balloon.treeDistance(s.tree :: string)
	-- local direction phi (vector (sin phi, cos phi)) maps to world bearing yaw + phi; the pad is at bearing b + pi
	return s.x + d * math.sin(b), s.z + d * math.cos(b), b + math.pi - Balloon.TREES[s.tree :: string].face
end

Balloon.CRUISE_MIN = 0
Balloon.CRUISE_MAX = 0
do
	local lo, hi = math.huge, -math.huge
	for _, y in Balloon.CRUISE do
		lo, hi = math.min(lo, y), math.max(hi, y)
	end
	Balloon.CRUISE_MIN, Balloon.CRUISE_MAX = lo, hi
end

-- Leg i's ground track, pad to pad, a point every TRACK_STEP studs or so (the bow included).
function Balloon.legWaypoints(i: number): { { number } }
	local m = M()
	local leg = m.legs[i]
	assert(leg ~= nil, "balloon: no leg " .. tostring(i))
	local out: { { number } } = {}
	local steps = math.max(2, math.ceil(leg.distance / Balloon.TRACK_STEP))
	local a, b = m.stations[leg.from], m.stations[leg.to]
	local dx, dz = (b.x - a.x) / leg.distance, (b.z - a.z) / leg.distance
	for k = 0, steps do
		local u = k / steps
		local side = leg.bow * math.sin(math.pi * u)
		table.insert(out, { a.x + (b.x - a.x) * u - dz * side, a.z + (b.z - a.z) * u + dx * side })
	end
	return out
end

function Balloon.groundTrack(): { { from: string, to: string, cruiseY: number, points: { { number } } } }
	local m = M()
	local out = {}
	for i, leg in m.legs do
		table.insert(out, {
			from = m.stations[leg.from].id,
			to = m.stations[leg.to].id,
			cruiseY = leg.cruiseY,
			points = Balloon.legWaypoints(i),
		})
	end
	return out
end

function Balloon.clock(serverNow: number, epoch: number): number
	return serverNow - epoch
end

-- The body attribute Ride of a balloon rider: "balloon<b>/<k>" (the sky lift's is "<cabin>/<seat>", which this
-- never matches, so Client/Rides/SkyLiftView leaves balloon riders alone; Client/Animation/AnimationDriver stands them).
function Balloon.rideTag(b: number, k: number): string
	return `{Balloon.RIDE_ID}{b}/{k}`
end

function Balloon.parseRide(value: any): (number?, number?)
	if type(value) ~= "string" then
		return nil, nil
	end
	local a, c = string.match(value, "^" .. Balloon.RIDE_ID .. "(%d+)/(%d+)$")
	local b, k = tonumber(a), tonumber(c)
	if b == nil or k == nil or b < 1 or b > Balloon.BALLOONS or k < 1 or k > Balloon.SEATS then
		return nil, nil
	end
	return b, k
end

-- Whether a Ride attribute is a balloon's (its rider stands)
function Balloon.isBalloonRide(value: any): boolean
	return type(value) == "string" and string.sub(value, 1, #Balloon.RIDE_ID) == Balloon.RIDE_ID
end

-- The burner (Shared/Rides/BalloonRig: the flame, its light; Client/Rides/BalloonView: the whoosh, the pilot's arm).
-- It fires in bursts (each leg's `burns`, seconds from lift-off, made by build()): two to heat the envelope in the
-- last BURN_PRE seconds on the pad, the long one through lift-off, BURN_LIFT_ON of every BURN_LIFT_EVERY for the
-- first BURN_LIFT seconds of the climb ("more at lift-off"), BURN_ON of every BURN_EVERY for the rest of it, one
-- CRUISE_BURN_ON burst every CRUISE_BURN_EVERY at cruise (holding height), one DESCENT_BURN_ON burst every
-- DESCENT_BURN_EVERY coming down (checking the sink) and none in the last DESCENT_QUIET seconds before touchdown.
-- burnLevel eases each burst in over BURN_ATTACK and out over BURN_RELEASE (no light pops on or off).
Balloon.BURN_PRE = 8
Balloon.BURN_LIFT = 20
Balloon.BURN_LIFT_ON = 4
Balloon.BURN_LIFT_EVERY = 6
Balloon.BURN_ON = 2.5
Balloon.BURN_EVERY = 7
Balloon.CRUISE_BURN_ON = 1.8
Balloon.CRUISE_BURN_EVERY = 20
Balloon.DESCENT_BURN_ON = 1.2
Balloon.DESCENT_BURN_EVERY = 25
Balloon.DESCENT_QUIET = 20
Balloon.BURN_ATTACK = 0.25
Balloon.BURN_RELEASE = 0.45

-- A leg's bursts, { { from, to } } in seconds from its lift-off, in order and apart.
function Balloon.burnsOf(leg: Leg): { { number } }
	local out: { { number } } = {}
	local function add(a: number, b: number)
		table.insert(out, { a, b })
	end
	add(-Balloon.BURN_PRE + 0.5, -Balloon.BURN_PRE + 3.5)
	-- (the last burst on the pad runs on into the climb's first)
	add(-3, Balloon.BURN_LIFT_ON)
	local s = Balloon.BURN_LIFT_EVERY
	while s < Balloon.BURN_LIFT do
		add(s, s + Balloon.BURN_LIFT_ON)
		s += Balloon.BURN_LIFT_EVERY
	end
	s = math.max(s, Balloon.BURN_LIFT + 2)
	while s + Balloon.BURN_ON <= leg.climbT do
		add(s, s + Balloon.BURN_ON)
		s += Balloon.BURN_EVERY
	end
	s = math.max(s, leg.climbT + 6)
	while s + Balloon.CRUISE_BURN_ON <= leg.descentAt - 4 do
		add(s, s + Balloon.CRUISE_BURN_ON)
		s += Balloon.CRUISE_BURN_EVERY
	end
	s = leg.descentAt + 10
	while s + Balloon.DESCENT_BURN_ON <= leg.flight - Balloon.DESCENT_QUIET do
		add(s, s + Balloon.DESCENT_BURN_ON)
		s += Balloon.DESCENT_BURN_EVERY
	end
	return out
end

local burnCache: { [Leg]: { { number } } } = setmetatable({}, { __mode = "k" }) :: any
local function burns(leg: Leg): { { number } }
	local list = burnCache[leg]
	if list == nil then
		list = Balloon.burnsOf(leg)
		burnCache[leg] = list
	end
	return list :: { { number } }
end

-- The burst balloon b is in at t, or the last one before it: (from, to) seconds from lift-off and tau (t from
-- lift-off), or nil when no burst has begun on this leg yet.
local function burstAt(b: number, t: number): (number?, number?, number)
	local sigma = Balloon.sigmaOf(b, t)
	local _, leg = Balloon.legOf(sigma)
	local tau = sigma - leg.liftOff
	local list = burns(leg)
	local found: { number }? = nil
	for _, w in list do
		if w[1] <= tau then
			found = w
		else
			break
		end
	end
	if found == nil then
		return nil, nil, tau
	end
	return found[1], found[2], tau
end

function Balloon.burning(b: number, t: number): boolean
	local a, e, tau = burstAt(b, t)
	return a ~= nil and tau < (e :: number)
end

-- The burner's strength 0..1 at t: eased in at the start of a burst and out after its end.
function Balloon.burnLevel(b: number, t: number): number
	local a, e, tau = burstAt(b, t)
	if a == nil then
		return 0
	end
	local up = smooth01((tau - a) / Balloon.BURN_ATTACK)
	if tau < (e :: number) then
		return up
	end
	-- (how far it had come up when it ended: a burst shorter than the attack)
	local top = smooth01(((e :: number) - a) / Balloon.BURN_ATTACK)
	return top * (1 - smooth01((tau - (e :: number)) / Balloon.BURN_RELEASE))
end

return Balloon
