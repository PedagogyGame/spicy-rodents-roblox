--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Animation.Liveliness
-- The life a clip cannot give (owner 2026-11-11, of the squirrel seen from behind: "rigid, unalive").
-- A clip plays the same way whatever the body is doing; an animal answers its own movement. This is a
-- layer of small joint offsets on top of whatever clip a hero squirrel (or the Spicy Rodent) is playing,
-- made from how its root moves:
--   * a turn: the spine bends into it while the pelvis counter-turns (a C about the middle of the body, so
--     the paws stay near where the clip put them), the shoulders bank into it more the faster the body
--     goes, the head turns into it first and stays level, and the tail is left behind: it keeps pointing
--     where the body came from, the bend runs from its root to its tip, and it springs back past the
--     middle when the turn ends;
--   * a stop: the body dips nose-down over its fore paws (which fold to stay on the ground), the back
--     rounds, the tail is thrown up and over and settles with an overshoot; a start does the reverse, less;
--   * a leap: the body pitches along its flight (nose up rising, nose down falling), the back stretches on
--     the way up, the tail trails the fall; the landing squashes it (the root drops, all four legs fold,
--     the back rounds) and the tail whips down and recovers;
--   * a slope or a kerb: the body pitches with the ground it is running over (by what its root does not already show:
--     a held squirrel's root lies along the ground under its paws, owner D56);
--   * at speed the tail streams: a ripple runs down it, wider the faster the body goes;
--   * breathing, which quickens after a sprint and when out of fumes, and never stops;
--   * standing still (owner D55), the repertoire of Animation/Idle, for the squirrel and the Spicy Rodent alike:
--     look-arounds led by the head, ear twitches, tail flicks and slow curls, sniffing, weight shifts, a quick
--     face wash, crouch-and-peer, a stretch, a scratch, an alert freeze; chosen by where it stands. On a narrow
--     perch (a branch, a wire, a fence, a roof's ridge: `narrow`) the paws are drawn in onto the line
--     (P.perch.adduct, measured on the built rig over the Idle clip's first frame, which AnimationDriver holds
--     there on a perch), the body sways a little to balance against what the head and tail do, and the tail
--     counters the head. The Spicy Rodent also has its own twitches (Animation/Creep); the two layers are
--     joint offsets that add (onto); twitch() says how much of a head jerk shows, and hush() how much of the
--     rest is calmed on a perch.
-- Unlike Creep this has state: every answer is a damped spring, so it lags, overshoots and settles. The
-- springs are solved exactly over substeps of a fixed length and what comes in is taken in a straight
-- line between frames, so the motion does not depend on the frame rate. Every angle is bounded (LIMIT): no
-- input can fold the body. Nothing here moves the body: it never feeds back into the motor.
-- Pure Luau (no engine; Lune-tested). Angles are radians on the rig's own axes (bones rest unrotated: +X
-- right, +Y up, -Z ahead): rx + lifts the nose of a bone that points ahead and lowers a tail segment, ry +
-- turns to the left, rz + rolls the left side down.
-- Interface: new(seed, rig?) -> State; observe(state, sample, dt) -> Input (the root's pose -> rates);
--   step(state, input, dt) -> Pose; frame(state, sample, dt) -> Pose? (observe then step; nil when far);
--   onto(layers, pose) -> layers (adds a pose onto another layer's); twitch(state) -> 0..1; hush(state) -> 0..1;
--   Pose = { [bone] = { rx, ry, rz } or { rx, ry, rz, tx, ty, tz } } (only Root carries an offset, studs:
--   Bone.Transform = clip pose * CFrame.new(tx, ty, tz) * CFrame.Angles(rx, ry, rz)); P, LIMIT, RANGE.

local Idle = require("./Idle")

local Liveliness = {}

-- What a driver reads off a body each frame: the root's pose as CFrame:ToOrientation() gives it.
export type Sample = {
	x: number,
	y: number,
	z: number,
	pitch: number, -- nose up
	yaw: number, -- + to the left
	roll: number, -- + left side down
	speed: number, -- studs/s the animation is told (the motor's own speed for a held body)
	mode: string, -- "ground" | "trunk" | "rail" | "air"
	stalk: boolean?,
	winded: boolean?, -- out of fumes
	coarse: boolean?, -- the pose arrives in steps (a body the server moves): everything is smoothed longer
	time: number?, -- the server's clock (what the idle repertoire draws on)
	far: boolean?, -- too far from the camera to see any of this
	perch: string?, -- where it stands, for the idle repertoire (Idle.contextOf); from the mode when not given
	narrow: number?, -- how narrow its footing is, 0..1 (Idle.NARROW[perch] when not given)
	stance: number?, -- how much of the Idle clip shows, 0..1 (its track's weight; from the speed when not given)
}

export type Input = {
	speed: number, -- studs/s the animation is told
	pace: number?, -- studs/s the body is seen to move over its surface (speed, when not given)
	yawRate: number, -- rad/s, + to the left
	vy: number, -- studs/s, + up
	mode: string,
	pitch: number?, -- the drawn root's nose-up pitch and roll: the head stays level against them, and a
	roll: number?, -- body standing on end (on a trunk) does not answer turns
	landed: number?, -- it landed this frame, this fast (studs/s); found from mode and vy when not given
	stalk: boolean?,
	winded: boolean?,
	coarse: boolean?,
	time: number?,
	perch: string?,
	narrow: number?,
	stance: number?,
}

export type Pose = { [string]: { number } }

export type State = {
	seed: number,
	calm: boolean, -- the ordinary squirrel: a resting breath (the rodent has Creep's)
	live: boolean,
	clock: number,
	-- observe: the last root pose
	seen: boolean,
	ox: number,
	oy: number,
	oz: number,
	oyaw: number,
	input: Input,
	-- the last raw input (inputs are taken in a straight line across the substeps of a frame)
	inYaw: number,
	inPace: number,
	inVy: number,
	mode: string,
	-- what comes in for a body that moves in steps, smoothed once before the rest (see P.smooth.steps)
	preYaw: number,
	prePace: number,
	preVy: number,
	-- smoothed input
	w: number, -- yaw rate
	wHead: number, -- yaw rate, smoothed less (the head goes first)
	pace: number,
	accel: number, -- studs/s^2 along the heading
	vy: number,
	speed: number, -- told speed, smoothed (twitch, effort)
	-- springs: value and velocity
	bend: number,
	bendV: number,
	head: number,
	headV: number,
	lean: number,
	leanV: number,
	tilt: number,
	tiltV: number,
	flight: number,
	flightV: number,
	dip: number,
	dipV: number,
	heave: number,
	heaveV: number,
	arch: number,
	archV: number,
	-- the tail: per segment, what reaches it of the turn and of the lift, and its two springs
	tailTurn: { number },
	tailLift: { number },
	tailYaw: { number },
	tailYawV: { number },
	tailPitch: { number },
	tailPitchV: { number },
	-- slow things
	air: number, -- 0 on a surface .. 1 in the air (eased)
	sinceAir: number, -- seconds on a surface since it was last in the air
	still: number, -- 0 moving .. 1 standing (eased)
	effort: number, -- 0 rested .. 1 out of breath
	-- the pause: the idle repertoire (Animation/Idle), how narrow the footing is and how much of the Idle clip
	-- shows (both eased)
	idle: Idle.State,
	narrowW: number,
	stanceW: number,
	settled: number, -- 0 moving .. 1 standing, on a critically damped spring (the perch's balance comes in by it)
	settledV: number,
	breath: number, -- phase, radians
	ripple: number, -- phase, radians
	-- output: one array per bone, reused
	bones: { [string]: { number } },
	pose: Pose,
}

Liveliness.RANGE = 90 -- studs from the camera: beyond this a squirrel is a few pixels and gets none of it

-- Tuning (studs, seconds, radians). `omega` is a spring's natural frequency in rad/s and `zeta` its
-- damping (1 = no overshoot); `gain` turns what drives it into its target and `max` is where that target
-- levels off (softly: max * tanh(x / max)).
Liveliness.P = {
	rate = 240, -- substeps per second
	maxDt = 0.1, -- a longer frame is taken as this (a hitch never throws the springs)
	teleport = 200, -- studs/s: a root that moves faster than this was put there, it did not travel
	sprint = 33, -- studs/s: "a sprint" below (SquirrelMotor.params.sprint)
	-- seconds of smoothing of what comes in: { a body drawn every frame, a body the server moves in steps }.
	-- A body moved ten times a second stands still for five frames and jumps on the sixth: its rates are
	-- smoothed once more before these (`steps`), so that the jumps do not come through as a shiver.
	smooth = {
		yaw = { 0.04, 0.22 },
		head = { 0.018, 0.22 },
		pace = { 0.03, 0.2 },
		accel = { 0.05, 0.25 },
		vy = { 0.04, 0.2 },
		steps = 0.15,
	},
	-- a turn (yaw rate, rad/s). A quarter turn of the mouse in 0.3 s is 5.1 rad/s at its peak.
	turn = {
		-- nose-up pitch (rad) from which the answer to a turn fades, and where it is gone (on a trunk)
		levelFrom = 0.5,
		levelTo = 1.1,
		bend = { gain = 0.1, max = 0.55, omega = 22, zeta = 0.7 }, -- chest against pelvis, about Y
		hips = 0.35, -- the share of the bend the pelvis takes, the other way
		share = { 0.2, 0.25, 0.3, 0.25 }, -- Spine1, Spine2, Spine3, Chest
		head = { gain = 0.07, max = 0.34, omega = 38, zeta = 0.8 }, -- neck and head, on top of the chest
		-- the shoulders' bank on top of the drawn body's lean; `slow` is the share of it at a standstill
		lean = { gain = 0.03, max = 0.22, omega = 16, zeta = 0.65, slow = 0.35 },
		keepLevel = 0.8, -- the share of the body's roll the head takes back
	},
	-- speeding up and slowing down (studs/s^2 along the heading). A stop from a sprint peaks near -200.
	brake = {
		dip = { gain = 0.0009, down = 0.17, up = 0.06, omega = 14, zeta = 0.33 }, -- root pitch, nose down
		arch = { gain = 0.0017, max = 0.3, omega = 16, zeta = 0.45 }, -- the back rounds
		heave = { gain = 0.00028, max = 0.05 }, -- and the body sinks, studs
		headLevel = 0.7, -- the share of the dip the head takes back
		rail = 0.6, -- how much of it shows on a branch or a wire, and on a trunk
		trunk = 0.3,
	},
	-- the ground under a running body: the root pitches with the slope it is seen to climb or descend
	tilt = {
		share = 0.85, -- of the slope
		max = 0.45,
		minPace = 6, -- studs/s under which a slope is read as if at this pace (a creep does not rear)
		-- seconds after a landing from which the ground is read again, and by which it is read in full
		-- (the drawn body eases down onto the ground for a fifth of a second: that is not a slope)
		afterAir = { 0.25, 0.5 },
		omega = 14,
		zeta = 0.9,
	},
	-- the flight of a leap: the root pitches along it, nose up rising and nose down falling
	flight = {
		share = 0.5, -- of the flight's angle
		max = 0.32,
		minPace = 10,
		omega = 20,
		zeta = 0.8,
		headLevel = 0.5, -- the share the head takes back (it looks where it is going)
	},
	-- a landing (impact, studs/s; a full leap comes down at 31, the pounce's hop at 7)
	land = {
		cap = 40,
		heave = 0.1, -- studs/s of sink per studs/s of impact
		arch = 0.09, -- rad/s of rounding per studs/s
		tail = 0.05, -- rad/s the tail is thrown down, per studs/s
		omega = 16, -- (the drawn body is still easing down for a tenth of a second after the motor lands)
		zeta = 0.45,
		min = -0.14, -- the lowest the root is pushed, studs
		max = 0.04,
		stretch = 0.14, -- the back hollows by this while rising at 30 studs/s
	},
	-- the tail. Segment 1 is at the hips. `pass` is the time a movement of the root takes to reach the
	-- next segment (the bend runs down the tail).
	tail = {
		pass = 0.02,
		omegaRoot = 12, -- side to side: it catches up a quarter of a second late and swings once past
		omegaTip = 7,
		liftOmegaRoot = 11, -- up and down: a throw hangs and comes back past rest
		liftOmegaTip = 7,
		zeta = 0.25,
		-- left behind in a turn: seconds of lag per segment at the root and at the tip (the angle is the
		-- lag times the yaw rate), and where a segment stops
		lagRoot = 0.011,
		lagTip = 0.024,
		yawMax = 0.2,
		-- thrown up by braking (rad over the whole tail per studs/s^2), dragged low by a start
		brake = 0.0065,
		brakeMax = 1.0,
		start = 0.0008,
		startMax = 0.16,
		-- in the air it trails: a little low behind a rise, high behind a fall (rad over the whole tail
		-- per studs/s, and at most)
		rise = 0.006,
		riseMax = 0.16,
		fall = 0.014,
		fallMax = 0.4,
		liftShare = { 0.3, 0.22, 0.15, 0.11, 0.08, 0.06, 0.05, 0.03 },
		-- the ripple of a tail streaming at speed: rad per segment at the tip at a sprint, its frequency
		-- (Hz) at rest and at a sprint, the phase from one segment to the next, and its share in pitch
		ripple = 0.075,
		rippleFrom = 8, -- studs/s: no ripple below
		rippleHz = { 2.1, 3.3 },
		rippleStep = 0.75,
		ripplePitch = 0.45,
	},
	-- breathing: a calm breath and a pant (Hz; radians of rise of the back), how long a sprint takes to
	-- leave it out of breath and how long it takes to get it back (s), and how much shows at a run
	breath = {
		calmHz = 1.15,
		pantHz = 3.4,
		calm = 0.014,
		pant = 0.06,
		tire = 3.2,
		recover = 7,
		windedRate = 2.5, -- 1/s toward out of breath while winded
		sprintAbove = 26, -- studs/s
		runShare = 0.35,
		runFrom = 2,
		runTo = 14,
		heave = 0.012, -- studs the body rises with a pant
	},
	-- standing still: the idle repertoire (Animation/Idle) and how its channels reach the bones
	idle = {
		still = 0.6, -- studs/s under which it stands
		settle = 1.6, -- 1/s `still` comes in after a stop
		leave = 9, -- 1/s it goes when it moves
		from = 0.6, -- the repertoire begins once `still` is past this (about half a second after a stop)
		stance = 0.15, -- seconds the Idle clip takes to come in or go (AnimationDriver.HERO.fade), when not told
		chest = 0.15, -- the share of a look the chest takes (none on a perch: it would carry the fore paws)
		neck = 0.5, -- and the neck (the head takes the rest, and leads)
		neckPitch = 0.4,
		peerNeck = 0.16, -- a peer: the neck reaches forward and down, the head comes up to look
		peerHead = 0.1,
		roll = 0.3, -- the share of the head's cock the neck takes
		sniff = 0.03, -- rad of the nose's quiver
		groom = 0.05, -- rad of the head's strokes in a wash, and the share the paw moves with them
		groomPaw = 0.2,
		scratch = 0.018, -- studs the scratching paw moves, and rad of the head's shake with it
		scratchHead = 0.015,
		ear = { -0.2, 0.42 }, -- an ear flick: rx (it tips forward) and rz (out), at full
		earBack = 0.35, -- rx of both ears laid back (+) or pricked (-) at full
		jaw = 0.22, -- rad the jaw drops in a yawn
		reach = { 0.3, -0.15, -0.15 }, -- the stretch: fore Upper, Foot, Toe rx (the paws reach ahead, soles flat)
		raiseMax = 0.16, -- studs a paw is raised at most
		-- the tail (segments 1 at the root .. 8; each turns on the one before, so they add up toward the tip): how
		-- a curl raises each (0.9 rad over the whole tail at full), how a lean to one side spreads along it (1.2
		-- per radian of lean), how a lift spreads, and the slow drift that never quite stops while it stands
		-- (rad per segment at the tip, Hz)
		curl = { 0.02, 0.04, 0.07, 0.1, 0.13, 0.16, 0.18, 0.2 },
		side = { 0.05, 0.08, 0.11, 0.14, 0.17, 0.2, 0.22, 0.23 },
		lift = { 0.5, 0.3, 0.15, 0.05, 0, 0, 0, 0 },
		drift = 0.012,
		driftHz = 0.21,
	},
	-- a narrow perch (Animation/Idle NARROW: a branch, a wire, a fence, a roof's ridge)
	perch = {
		rate = 5, -- 1/s the perch's adjustments come in (and go)
		settle = 4, -- rad/s: the spring by which the balance comes in once it stands, and goes when it moves
		-- the paws drawn in onto the line, at full, for the LEFT legs (the right ones mirror: ry and rz change
		-- sign): Upper { rx, ry, rz }, Lower rx, Foot rz, Toe rx. Solved on the built rig (build_hero.py's
		-- exported Idle clip at its first frame) for the fore paws 0.03 and the hind 0.045 studs either side of
		-- the line, their height and reach as they were; in a straight line between, they stay on the surface
		-- (within a hundredth of a stud). The left legs are on the rig's -X side, so +rz brings them in.
		adduct = {
			fore = { 0.0232, 0.2466, 0.4031, -0.0847, 0.1357, 0.0357 },
			hind = { -0.1355, -0.3005, 0.0876, 0.0956, 0.0337, -0.0792 },
		},
		-- and the tail brought round over the line: the Idle clip's first frame holds it leaning a full half stud
		-- to the left at the tip; these (ry per segment, at full) bring it back over the back (solved on the same
		-- frame: every joint of it within a hundredth of a stud of the line, the tip 0.07 studs higher)
		tail = { 0.2271, 0.177, 0.0829, 0.0054, -0.0534, -0.0523, -0.0353, -0.0013 },
		-- the balance: a slow sway (rad of roll at the feet, Hz) and a lean against the head's turn and the
		-- tail's lean, all of it about the line the paws hold
		sway = 0.012,
		swayHz = 0.23,
		counterHead = 0.06,
		counterTail = 0.12,
		balance = 0.05, -- rad of roll at most
		tailCounter = 0.35, -- the tail leans against the head's turn by this share of it
		calmSnap = 0.8, -- the share of the Spicy Rodent's head jerks taken out on a perch at rest
	},
	-- the Spicy Rodent's head jerks while it runs: all of one up to `from` studs/s (a run), `least` of one at `to`
	twitch = { from = 18, to = 33, least = 0.5 },
	-- legs: radians about X of Upper, Lower, Foot and Toe per stud a paw must come up toward the body to
	-- stay on the ground (measured on the built rig at its standing pose; the sum is 0, so the sole stays
	-- flat), and how far a paw is folded or let down at most
	fold = {
		fore = { -3.1, 5.0, 2.5, -4.4 },
		hind = { -0.04, -0.89, 2.77, -1.84 },
		max = 0.14,
		min = -0.03,
		dead = 0.003, -- studs under which the legs are left alone
		knee = 0.01, -- studs over which a fold eases into its limit
		rate = 14, -- 1/s the legs take the ground again after a landing
		-- studs a paw goes down per radian of nose-up pitch of the root, the pelvis and the four spine
		-- bones (the rig's own lengths: the fore paws are 0.585 ahead of the hind toes, which are under
		-- the root)
		foreRoot = 0.585,
		foreHips = 0.985,
		foreSpine = { 0.765, 0.545, 0.345, 0.145 },
		hindHips = 0.4,
	},
}

-- What no input can exceed, per bone: { rx, ry, rz } (and the root's drop and rise, studs).
Liveliness.LIMIT = {
	root = { 0.45, 0, 0.08 },
	rootDown = 0.15,
	rootUp = 0.05,
	hips = { 0.2, 0.2, 0 },
	spine = { 0.14, 0.17, 0.07 },
	neck = { 0.3, 0.5, 0.3 },
	ear = { 0.5, 0, 0.5 },
	tail = { 0.5, 0.3, 0 }, -- a tail segment is raised by at most the first, and lowered by tailDown
	tailDown = 0.24,
	leg = { 0.7, 0.35, 0.45 },
	jaw = { 0.3, 0, 0 },
}

local P = Liveliness.P
local CH = Idle.CH
local REST = table.create(#Idle.OMEGA, 0) -- (the idle's channels all at rest)
local LIMIT = Liveliness.LIMIT
local TAIL = 8
local SPINE = { "Spine1", "Spine2", "Spine3", "Chest" }
local LEGS = {
	{ "FrontL_Upper", "FrontL_Lower", "FrontL_Foot", "FrontL_Toe" },
	{ "FrontR_Upper", "FrontR_Lower", "FrontR_Foot", "FrontR_Toe" },
	{ "BackL_Upper", "BackL_Lower", "BackL_Foot", "BackL_Toe" },
	{ "BackR_Upper", "BackR_Lower", "BackR_Foot", "BackR_Toe" },
}
-- The share of a breath each spine bone takes: the back rises between the hips and the chest. They sum to
-- 0 (the chest ends level) and so do they weighted by P.fold.foreSpine (the fore paws stay at their height).
local BREATH = { -0.516, 0.6, 0.4, -0.484 }
local TAILS: { string } = {}
for i = 1, TAIL do
	TAILS[i] = `Tail{i}`
end

local function zeros(n: number): { number }
	return table.create(n, 0)
end

-- scratch: the tail segments' spring coefficients and lags for the frame being solved
local SA, SB, SC, SD, LAG = zeros(TAIL), zeros(TAIL), zeros(TAIL), zeros(TAIL), zeros(TAIL)
local PA, PB, PC, PD = zeros(TAIL), zeros(TAIL), zeros(TAIL), zeros(TAIL)

function Liveliness.new(seed: number, rig: string?): State
	return {
		seed = seed,
		calm = rig ~= "rodent",
		live = false,
		clock = 0,
		seen = false,
		ox = 0,
		oy = 0,
		oz = 0,
		oyaw = 0,
		input = { speed = 0, yawRate = 0, vy = 0, mode = "ground" },
		inYaw = 0,
		inPace = 0,
		inVy = 0,
		mode = "ground",
		preYaw = 0,
		prePace = 0,
		preVy = 0,
		w = 0,
		wHead = 0,
		pace = 0,
		accel = 0,
		vy = 0,
		speed = 0,
		bend = 0,
		bendV = 0,
		head = 0,
		headV = 0,
		lean = 0,
		leanV = 0,
		tilt = 0,
		tiltV = 0,
		flight = 0,
		flightV = 0,
		dip = 0,
		dipV = 0,
		heave = 0,
		heaveV = 0,
		arch = 0,
		archV = 0,
		tailTurn = zeros(TAIL),
		tailLift = zeros(TAIL),
		tailYaw = zeros(TAIL),
		tailYawV = zeros(TAIL),
		tailPitch = zeros(TAIL),
		tailPitchV = zeros(TAIL),
		air = 0,
		sinceAir = 1,
		still = 0,
		effort = 0,
		idle = Idle.new(seed, rig),
		narrowW = 0,
		stanceW = 0,
		settled = 0,
		settledV = 0,
		breath = seed % 6.283,
		ripple = (seed * 1.7) % 6.283,
		bones = {},
		pose = {},
	}
end

-- A hash of (slot, salt, seed) in [0, 1) (Animation/Creep's).
local function rnd(slot: number, salt: number, seed: number): number
	local x = math.sin(slot * 127.1 + salt * 311.7 + seed * 74.7) * 43758.5453
	return x - math.floor(x)
end

local function smooth(a: number, b: number, x: number): number
	local k = math.clamp((x - a) / (b - a), 0, 1)
	return k * k * (3 - 2 * k)
end

-- x, levelling off at +-max
local function soft(x: number, max: number): number
	return max * math.tanh(x / max)
end

-- x less a dead band d either side of 0: nothing inside it, and out of it by a curve that turns no corner
-- (x - 1.5 d beyond 2 d)
local function dead(x: number, d: number): number
	local a = math.abs(x)
	if a <= d then
		return 0
	end
	local y = if a < 2 * d then (a - d) * (a - d) / (2 * d) else a - 1.5 * d
	return if x < 0 then -y else y
end

-- x held between lo and hi, with a rounded knee `k` wide at each end (it never turns a corner: a limit reached
-- slowly is not a jolt); never more than k / 4 from the plain clamp
local function knee(x: number, lo: number, hi: number, k: number): number
	if x > hi - k then
		if x >= hi + k then
			return hi
		end
		local d = x - (hi - k)
		return x - d * d / (4 * k)
	elseif x < lo + k then
		if x <= lo - k then
			return lo
		end
		local d = (lo + k) - x
		return x + d * d / (4 * k)
	end
	return x
end

-- 0 outside [a, a + d]; inside, up in `rise` seconds, held, down in `fall` seconds.
local function held(t: number, a: number, d: number, rise: number, fall: number): number
	local u = t - a
	if u <= 0 or u >= d then
		return 0
	end
	if u < rise then
		return smooth(0, rise, u)
	elseif u > d - fall then
		return smooth(0, fall, d - u)
	end
	return 1
end

-- A damped spring toward a target that holds still for h seconds, solved exactly:
--   x' = target + a * (x - target) + b * v;  v' = c * (x - target) + d * v
local function spring(omega: number, zeta: number, h: number): (number, number, number, number)
	local e = math.exp(-zeta * omega * h)
	if zeta >= 1 then
		e = math.exp(-omega * h)
		return e * (1 + omega * h), e * h, -e * omega * omega * h, e * (1 - omega * h)
	end
	local wd = omega * math.sqrt(1 - zeta * zeta)
	local c, s = math.cos(wd * h), math.sin(wd * h)
	local k = zeta * omega / wd
	return e * (c + k * s), e * s / wd, -e * omega * omega * s / wd, e * (c - k * s)
end

local function wrap(a: number): number
	return math.atan2(math.sin(a), math.cos(a))
end

-- The rates step() wants, from the root's pose this frame and last: how fast it turns, climbs and covers
-- its surface. A root that was put somewhere (a teleport, a recovery, a body that comes back into view)
-- has no rate that frame.
function Liveliness.observe(st: State, s: Sample, dt: number): Input
	local input = st.input
	local yawRate, vy, pace = 0, 0, s.speed
	if st.seen and dt > 0 then
		local dx, dy, dz = s.x - st.ox, s.y - st.oy, s.z - st.oz
		local moved = math.sqrt(dx * dx + dy * dy + dz * dz)
		if moved <= P.teleport * dt then
			yawRate = wrap(s.yaw - st.oyaw) / dt
			vy = dy / dt
			-- over the ground, the distance covered along it; on a trunk or a rail, along that
			pace = (if s.mode == "ground" or s.mode == "air" then math.sqrt(dx * dx + dz * dz) else moved) / dt
		else
			st.live = false -- the springs start again from rest
		end
	end
	st.seen = true
	st.ox, st.oy, st.oz, st.oyaw = s.x, s.y, s.z, s.yaw
	input.speed = s.speed
	input.pace = pace
	input.yawRate = yawRate
	input.vy = vy
	input.mode = s.mode
	input.pitch = s.pitch
	input.roll = s.roll
	input.landed = nil
	input.stalk = s.stalk
	input.winded = s.winded
	input.coarse = s.coarse
	input.time = s.time
	input.perch = s.perch
	input.narrow = s.narrow
	input.stance = s.stance
	return input
end

local function rest(st: State, input: Input)
	st.live = true
	st.inYaw, st.inPace, st.inVy = input.yawRate, input.pace or input.speed, input.vy
	st.mode = input.mode
	st.preYaw, st.prePace, st.preVy = input.yawRate, st.inPace, input.vy
	st.w, st.wHead, st.pace, st.accel, st.vy = input.yawRate, input.yawRate, st.inPace, 0, input.vy
	st.speed = input.speed
	st.bend, st.bendV, st.head, st.headV, st.lean, st.leanV = 0, 0, 0, 0, 0, 0
	st.tilt, st.tiltV, st.flight, st.flightV, st.dip, st.dipV = 0, 0, 0, 0, 0, 0
	st.heave, st.heaveV, st.arch, st.archV = 0, 0, 0, 0
	for i = 1, TAIL do
		st.tailTurn[i], st.tailLift[i] = 0, 0
		st.tailYaw[i], st.tailYawV[i], st.tailPitch[i], st.tailPitchV[i] = 0, 0, 0, 0
	end
	st.air = if input.mode == "air" then 1 else 0
	st.sinceAir = if input.mode == "air" then 0 else 1
	Idle.reset(st.idle)
end

local function set(st: State, name: string, limit: { number }, rx: number, ry: number, rz: number): { number }
	local b = st.bones[name]
	if b == nil then
		b = { 0, 0, 0 }
		st.bones[name] = b
	end
	b[1] = math.clamp(rx, -limit[1], limit[1])
	b[2] = math.clamp(ry, -limit[2], limit[2])
	b[3] = math.clamp(rz, -limit[3], limit[3])
	st.pose[name] = b
	return b
end

-- One frame: the joint offsets for a body that moves as `input` says, dt seconds after the last call.
-- The table returned is the state's own (read it, do not keep it).
function Liveliness.step(st: State, input: Input, dt: number): Pose
	if dt <= 0 then
		return st.pose
	end
	dt = math.min(dt, P.maxDt)
	if input.yawRate ~= input.yawRate or input.vy ~= input.vy or input.speed ~= input.speed then
		return st.pose -- (a root with no pose this frame)
	end
	if not st.live then
		rest(st, input)
	end
	st.clock += dt
	local mode = input.mode
	local coarse = if input.coarse then 2 else 1
	local S = P.smooth
	local rawPace = input.pace or input.speed

	-- a landing: the body comes down and the surface stops it
	local landed = input.landed
	if landed == nil and st.mode == "air" and mode ~= "air" then
		landed = math.max(-st.vy, 0)
	end
	if landed and landed > 0 then
		local hit = math.min(landed, P.land.cap)
		st.heaveV -= hit * P.land.heave
		st.archV += hit * P.land.arch
		for i = 1, TAIL do
			st.tailPitchV[i] += hit * P.land.tail * P.tail.liftShare[i] * TAIL
		end
	end
	-- a change of mode is sharp (a leap leaves the ground at once): what comes in is not eased across it
	if st.mode ~= mode then
		st.inYaw, st.inPace, st.inVy = input.yawRate, rawPace, input.vy
	end
	st.mode = mode

	-- how much of each answer this body gives: a body standing on end does not answer turns; braking
	-- shows less on a rail and little on a trunk; in the air nothing is braced against a surface
	local level = 1 - smooth(P.turn.levelFrom, P.turn.levelTo, math.abs(input.pitch or 0))
	-- the root's own pitch on the ground: the slope it already shows (a trunk's nose-up is never this)
	local groundPitch = if mode == "ground" then math.clamp(input.pitch or 0, -P.tilt.max, P.tilt.max) else 0
	local onGround = mode == "ground"
	local inAir = mode == "air"
	local braced = if onGround then 1 elseif mode == "rail" then P.brake.rail elseif inAir then 0 else P.brake.trunk
	local leanSpeed = P.turn.lean.slow + (1 - P.turn.lean.slow) * math.clamp(rawPace / P.sprint, 0, 1.2)
	st.sinceAir = if inAir then 0 else st.sinceAir + dt
	local settled = smooth(P.tilt.afterAir[1], P.tilt.afterAir[2], st.sinceAir)

	local streamingWas = smooth(P.tail.rippleFrom, P.sprint, st.pace)
	local n = math.clamp(math.ceil(dt * P.rate - 1e-9), 1, math.ceil(P.maxDt * P.rate))
	local h = dt / n
	local kYaw = 1 - math.exp(-h / S.yaw[coarse])
	local kHead = 1 - math.exp(-h / S.head[coarse])
	local kPace = 1 - math.exp(-h / S.pace[coarse])
	local kAccel = 1 - math.exp(-h / S.accel[coarse])
	local kVy = 1 - math.exp(-h / S.vy[coarse])
	local kSteps = if input.coarse then 1 - math.exp(-h / S.steps) else 1
	local kPass = 1 - math.exp(-h / P.tail.pass)
	local T, B, K = P.turn, P.brake, P.tail
	local ba, bb, bc, bd = spring(T.bend.omega, T.bend.zeta, h)
	local ha, hb, hc, hd = spring(T.head.omega, T.head.zeta, h)
	local la, lb, lc, ld = spring(T.lean.omega, T.lean.zeta, h)
	local ta, tb, tc, td = spring(P.tilt.omega, P.tilt.zeta, h)
	local fa, fb, fc, fd = spring(P.flight.omega, P.flight.zeta, h)
	local da, db, dc, dd = spring(B.dip.omega, B.dip.zeta, h)
	local va, vb, vc, vd = spring(P.land.omega, P.land.zeta, h)
	local aa, ab, ac, ad = spring(B.arch.omega, B.arch.zeta, h)
	for i = 1, TAIL do
		local f = (i - 1) / (TAIL - 1)
		SA[i], SB[i], SC[i], SD[i] = spring(K.omegaRoot + (K.omegaTip - K.omegaRoot) * f, K.zeta, h)
		PA[i], PB[i], PC[i], PD[i] = spring(K.liftOmegaRoot + (K.liftOmegaTip - K.liftOmegaRoot) * f, K.zeta, h)
		LAG[i] = K.lagRoot + (K.lagTip - K.lagRoot) * f
	end
	local yaw0, pace0, vy0 = st.inYaw, st.inPace, st.inVy
	local tailYaw, tailYawV, tailPitch, tailPitchV = st.tailYaw, st.tailYawV, st.tailPitch, st.tailPitchV
	local tailTurn, tailLift = st.tailTurn, st.tailLift

	for j = 1, n do
		local u = j / n
		local yawRate = yaw0 + (input.yawRate - yaw0) * u
		local paceIn = pace0 + (rawPace - pace0) * u
		local vyIn = vy0 + (input.vy - vy0) * u
		st.preYaw += (yawRate - st.preYaw) * kSteps
		st.prePace += (paceIn - st.prePace) * kSteps
		st.preVy += (vyIn - st.preVy) * kSteps
		yawRate, paceIn, vyIn = st.preYaw, st.prePace, st.preVy
		-- what comes in, smoothed
		st.w += (yawRate - st.w) * kYaw
		st.wHead += (yawRate - st.wHead) * kHead
		local before = st.pace
		st.pace += (paceIn - st.pace) * kPace
		st.accel += ((st.pace - before) / h - st.accel) * kAccel
		st.vy += (vyIn - st.vy) * kVy
		local w = st.w * level
		local accel = st.accel * braced
		local slowing = math.max(-accel, 0)

		-- the turn
		local x = st.bend - soft(T.bend.gain * w, T.bend.max)
		st.bend, st.bendV = st.bend - x + ba * x + bb * st.bendV, bc * x + bd * st.bendV
		x = st.head - soft(T.head.gain * st.wHead * level, T.head.max)
		st.head, st.headV = st.head - x + ha * x + hb * st.headV, hc * x + hd * st.headV
		x = st.lean - soft(T.lean.gain * w * leanSpeed, T.lean.max)
		st.lean, st.leanV = st.lean - x + la * x + lb * st.leanV, lc * x + ld * st.leanV

		-- along its path: the slope under it (not while a landing is still arriving), or its flight
		local slope, flight = 0, 0
		if inAir then
			flight = math.clamp(
				P.flight.share * math.atan2(st.vy, math.max(st.pace, P.flight.minPace)),
				-P.flight.max,
				P.flight.max
			)
		elseif onGround then
			-- (only what the drawn root does not already show: a held squirrel's root lies along the ground under
			-- its paws, owner D56, Movement/GroundPose; a body the server moves is drawn level and takes it all)
			slope = settled
				* math.clamp(
					P.tilt.share * (math.atan2(st.vy, math.max(st.pace, P.tilt.minPace)) - groundPitch),
					-P.tilt.max,
					P.tilt.max
				)
		end
		x = st.tilt - slope
		st.tilt, st.tiltV = st.tilt - x + ta * x + tb * st.tiltV, tc * x + td * st.tiltV
		x = st.flight - flight
		st.flight, st.flightV = st.flight - x + fa * x + fb * st.flightV, fc * x + fd * st.flightV

		-- braking and starting
		x = st.dip - math.clamp(B.dip.gain * accel, -B.dip.down, B.dip.up)
		st.dip, st.dipV = st.dip - x + da * x + db * st.dipV, dc * x + dd * st.dipV
		x = st.heave + soft(B.heave.gain * slowing, B.heave.max)
		st.heave, st.heaveV = st.heave - x + va * x + vb * st.heaveV, vc * x + vd * st.heaveV
		local stretch = if inAir then P.land.stretch * math.clamp(st.vy / 30, 0, 1) else 0
		x = st.arch - (soft(B.arch.gain * slowing, B.arch.max) - stretch)
		st.arch, st.archV = st.arch - x + aa * x + ab * st.archV, ac * x + ad * st.archV

		-- the tail: what the root does reaches segment after segment, and each answers on its own spring
		local lift = if accel < 0 then soft(K.brake * slowing, K.brakeMax) else -math.min(K.start * accel, K.startMax)
		if inAir then
			lift += if st.vy > 0 then -math.min(K.rise * st.vy, K.riseMax) else math.min(-K.fall * st.vy, K.fallMax)
		end
		local turnIn, liftIn = w, lift
		for i = 1, TAIL do
			tailTurn[i] += (turnIn - tailTurn[i]) * kPass
			tailLift[i] += (liftIn - tailLift[i]) * kPass
			turnIn, liftIn = tailTurn[i], tailLift[i]
			local sa, sb, sc, sd = SA[i], SB[i], SC[i], SD[i]
			x = tailYaw[i] + soft(LAG[i] * turnIn, K.yawMax)
			tailYaw[i], tailYawV[i] = tailYaw[i] - x + sa * x + sb * tailYawV[i], sc * x + sd * tailYawV[i]
			x = tailPitch[i] + liftIn * K.liftShare[i] -- (a raised segment has a negative rx)
			tailPitch[i], tailPitchV[i] =
				tailPitch[i] - x + PA[i] * x + PB[i] * tailPitchV[i], PC[i] * x + PD[i] * tailPitchV[i]
		end
	end
	st.inYaw, st.inPace, st.inVy = input.yawRate, rawPace, input.vy
	st.heave = math.clamp(st.heave, P.land.min, P.land.max)

	-- slow things, once a frame (each is an exact exponential or a straight line in time)
	st.speed += (input.speed - st.speed) * (1 - math.exp(-dt / 0.1))
	st.air += ((if inAir then 1 else 0) - st.air) * (1 - math.exp(-dt * P.fold.rate))
	local standing = input.speed < P.idle.still and rawPace < P.idle.still * 3 and not inAir
	st.still = if standing
		then st.still + (1 - st.still) * (1 - math.exp(-dt * P.idle.settle))
		else st.still * math.exp(-dt * P.idle.leave)
	local Br = P.breath
	local effortWas = st.effort
	if input.winded then
		st.effort += (1 - st.effort) * (1 - math.exp(-dt * Br.windedRate))
	elseif input.speed > Br.sprintAbove then
		st.effort = math.min(1, st.effort + dt / Br.tire)
	else
		st.effort = math.max(0, st.effort - dt / Br.recover)
	end
	-- (the phases move at the mean of the frame's two rates, so they do not depend on its length)
	local effort = 0.5 * (effortWas + st.effort)
	st.breath = (st.breath + dt * 2 * math.pi * (Br.calmHz + (Br.pantHz - Br.calmHz) * effort)) % (2 * math.pi)
	local streaming = smooth(K.rippleFrom, P.sprint, st.pace)
	local stream = 0.5 * (streamingWas + streaming)
	st.ripple = (st.ripple + dt * 2 * math.pi * (K.rippleHz[1] + (K.rippleHz[2] - K.rippleHz[1]) * stream))
		% (200 * math.pi)

	-- the pause: where it stands, how narrow that is, how much of the Idle clip shows, and the repertoire
	local context = if inAir then nil else input.perch or Idle.contextOf(mode)
	local narrowTo = if context then input.narrow or Idle.NARROW[context] or 0 else 0
	st.narrowW += (narrowTo - st.narrowW) * (1 - math.exp(-dt * P.perch.rate))
	if input.stance then
		st.stanceW = math.clamp(input.stance, 0, 1)
	else
		-- (as heroClip and heroTracks would have it: Idle below HERO.still, crossing in a straight line)
		local idling = input.speed < 0.5 and mode ~= "air" and mode ~= "trunk" and not input.stalk
		local step = dt / P.idle.stance
		st.stanceW = math.clamp(st.stanceW + (if idling then step else -step), 0, 1)
	end
	local idle = st.idle
	Idle.step(idle, dt, standing and st.still > P.idle.from, context, st.narrowW, input.time, input.stalk)
	do
		-- (exact over the frame: x' = x + e((1 + wh)(x0 - x) ...), the target held)
		local w, x = P.perch.settle, st.settled - (if standing then 1 else 0)
		local e = math.exp(-w * dt)
		st.settled, st.settledV =
			st.settled - x + e * ((1 + w * dt) * x + dt * st.settledV),
			e * (-w * w * dt * x + (1 - w * dt) * st.settledV)
	end

	-- the pose --------------------------------------------------------------------------------------------
	table.clear(st.pose)
	local I = P.idle
	local on = not Idle.quiet(idle)
	local X = idle.X
	local Xon = if on then X else REST -- (what the idle adds: nothing while it is quiet)
	local bend, lean, arch, tilt = st.bend, st.lean, st.arch + Xon[CH.arch], st.tilt
	-- what pitches the body over its own paws: the dip of a stop, what is left of a flight's pitch, and the
	-- idle's sitting back (or going down in front, in a stretch)
	local dip = st.dip + st.flight + Xon[CH.sit]
	-- breathing: the back rises behind the shoulders, the chest takes it back (the fore paws stay), the
	-- head and the root of the tail nod with a pant. A freeze holds some of it back; it never stops.
	local shows = 1 - (1 - Br.runShare) * smooth(Br.runFrom, Br.runTo, st.pace)
	local depth = ((if st.calm then Br.calm else 0) + (Br.pant - (if st.calm then Br.calm else 0)) * st.effort)
		* shows
		* (1 - Xon[CH.hush])
	local breath = depth * (math.sin(st.breath) + 0.25 * math.sin(2 * st.breath))
	local pant = breath * st.effort
	local rise = st.heave + Br.heave * st.effort * shows * math.sin(st.breath) + Xon[CH.crouch]

	-- the balance on a perch: a slow sway, and a lean against the head's turn and the tail's lean, about the
	-- line the paws hold (the root is at the feet)
	local perch = st.narrowW * math.clamp(st.settled, 0, 1)
	local balance = 0
	if perch > 1e-4 then
		local Pp = P.perch
		balance = perch
			* soft(
				Pp.sway * math.sin(st.clock * 2 * math.pi * Pp.swayHz + st.seed)
					- Pp.counterHead * Xon[CH.yawHead]
					- Pp.counterTail * Xon[CH.side],
				Pp.balance
			)
	end
	local root = set(st, "Root", LIMIT.root, tilt + dip, 0, Xon[CH.shift] + balance)
	root[4], root[5], root[6] = 0, math.clamp(rise, -LIMIT.rootDown, LIMIT.rootUp), 0
	local hipsPitch = 0.5 * arch
	set(st, "Hips", LIMIT.hips, hipsPitch, -T.hips * bend, 0)
	local chestPitch = hipsPitch
	local foreDown = P.fold.foreRoot * dip + P.fold.foreHips * hipsPitch
	-- a look: the head leads, the neck comes round after it, and on open ground the chest a little after that
	local chestLook = I.chest * (1 - st.narrowW) * Xon[CH.yawChest]
	for i, name in SPINE do
		local turn = if i == 3 then 0.4 * chestLook elseif i == 4 then 0.6 * chestLook else 0
		local b = set(st, name, LIMIT.spine, -0.25 * arch + BREATH[i] * breath, bend * T.share[i] + turn, lean * 0.25)
		chestPitch += b[1]
		foreDown += P.fold.foreSpine[i] * b[1]
	end

	-- the head: into the turn ahead of the chest; level against the body's roll, the dip and the flight
	local roll = ((input.roll or 0) * level + lean) * T.keepLevel
	local nod = -B.headLevel * (st.dip + chestPitch) - P.flight.headLevel * st.flight - 0.3 * pant
	local look = st.head
	local neckYaw, headYaw, neckPitch, headPitch, neckRoll, headRoll = 0, 0, 0, 0, 0, 0
	if on then
		neckYaw = I.neck * X[CH.yawNeck]
		headYaw = X[CH.yawHead] - neckYaw - chestLook
		local reach = X[CH.peer]
		neckPitch = I.neckPitch * X[CH.pitchNeck] - I.peerNeck * reach
		headPitch = X[CH.pitchHead]
			- I.neckPitch * X[CH.pitchNeck]
			+ I.peerHead * reach
			+ I.sniff * X[CH.sniff] * math.sin(idle.sniffPhase)
			+ I.groom * X[CH.groom] * math.sin(idle.groomPhase)
		neckRoll = I.roll * X[CH.roll]
		headRoll = (1 - I.roll) * X[CH.roll] + I.scratchHead * X[CH.buzz] * math.sin(idle.scratchPhase)
	end
	set(st, "Neck", LIMIT.neck, 0.4 * nod + neckPitch, 0.4 * look + neckYaw, -0.4 * roll + neckRoll)
	set(st, "Head", LIMIT.neck, 0.6 * nod + headPitch, 0.6 * look + headYaw, -0.6 * roll + headRoll)
	if on then
		local back = I.earBack * X[CH.earBack]
		local eL, eR = X[CH.earL], X[CH.earR]
		set(st, "EarL", LIMIT.ear, I.ear[1] * eL + back, 0, I.ear[2] * eL)
		set(st, "EarR", LIMIT.ear, I.ear[1] * eR + back, 0, -I.ear[2] * eR)
		if X[CH.jaw] > 1e-4 then
			set(st, "Jaw", LIMIT.jaw, -I.jaw * X[CH.jaw], 0, 0)
		end
	end

	-- on a perch the paws come in onto the line and the tail round over it, with the Idle clip (eased at both ends
	-- of its straight-line fade)
	local grounded = 1 - st.air
	local tuck = st.narrowW * smooth(0, 1, st.stanceW) * grounded

	-- the tail: the springs, the ripple of a tail streaming at speed, and the idle's flicks, curls and leans
	-- (on a perch it leans against the head's turn), and a slow drift that never quite stops while it stands
	local curl, sideways, lift = Xon[CH.curl], Xon[CH.side], Xon[CH.lift]
	sideways -= P.perch.tailCounter * perch * Xon[CH.yawHead]
	local drift = I.drift * math.clamp(st.settled, 0, 1) * math.sin(st.clock * 2 * math.pi * I.driftHz + 1.3 * st.seed)
	for i = 1, TAIL do
		local f = i / TAIL
		local grow = f * math.sqrt(f)
		local phase = st.ripple - K.rippleStep * i
		local wave = K.ripple * streaming * grow
		local rx = tailPitch[i] + wave * K.ripplePitch * math.sin(phase * 1.31 + st.seed)
		local ry = tailYaw[i] + wave * (math.sin(phase) + 0.4 * math.sin(phase * 1.62 + st.seed))
		if i == 1 then
			rx += 0.5 * pant
		end
		if on then
			rx += -curl * I.curl[i] + lift * I.lift[i]
			ry += sideways * I.side[i] + Idle.flick(idle, i)
		end
		ry += P.perch.tail[i] * tuck
		ry += drift * f
		local b = set(st, TAILS[i], LIMIT.tail, math.min(rx, LIMIT.tailDown), ry, 0)
		b[1] = math.min(b[1], LIMIT.tailDown)
	end

	-- the legs keep the paws on the surface: whatever the offsets above do to the height of the shoulders
	-- and hips over it, the legs fold (or let down) by as much. Not in the air. On top: a paw raised (a wash, a
	-- scratch), the fore paws reaching ahead (a stretch), and on a perch the paws drawn in onto the line.
	local F = P.fold
	-- (the limits and the dead band are rounded off: a paw that reaches one does not stop with a jolt)
	local fore = knee(-(root[5] + foreDown) * grounded, F.min, F.max, F.knee)
	local hind = knee(-(root[5] + F.hindHips * hipsPitch) * grounded, F.min, F.max, F.knee)
	fore = dead(fore, F.dead)
	hind = dead(hind, F.dead)
	local reach = Xon[CH.reach]
	local A = P.perch.adduct
	for i, leg in LEGS do
		local front = i <= 2
		local left = i % 2 == 1
		local s = if front then fore else hind
		local raise = 0
		if on then
			if front then
				raise = X[if left then CH.pawL else CH.pawR]
				raise *= 1 + I.groomPaw * X[CH.groom] * math.sin(idle.groomPhase + 0.6)
			else
				local up = X[if left then CH.hindL else CH.hindR]
				raise = up + I.scratch * X[CH.buzz] * math.clamp(up / 0.07, 0, 1) * math.sin(idle.scratchPhase)
			end
			raise = math.clamp(raise, 0, I.raiseMax)
		end
		local stretch = if front then reach else 0
		if s ~= 0 or raise ~= 0 or tuck > 1e-4 or stretch > 1e-4 then
			local k = if front then F.fore else F.hind
			-- the sole stays flat: the toes take back the pitch the body above them was given
			-- (taken in over the first hundredth of a stud of a fold, so it never comes or goes with a step)
			local flat = -(dip + (if front then chestPitch else hipsPitch)) * grounded * smooth(0, 0.01, math.abs(s))
			local a = if front then A.fore else A.hind
			local m = if left then 1 else -1
			local u = s + raise
			local r = I.reach
			set(st, leg[1], LIMIT.leg, k[1] * u + r[1] * stretch + a[1] * tuck, m * a[2] * tuck, m * a[3] * tuck)
			set(st, leg[2], LIMIT.leg, k[2] * u + a[4] * tuck, 0, 0)
			set(st, leg[3], LIMIT.leg, k[3] * u + r[2] * stretch, 0, m * a[5] * tuck)
			set(st, leg[4], LIMIT.leg, k[4] * u + flat + r[3] * stretch + a[6] * tuck, 0, 0)
		end
	end
	return st.pose
end

-- observe, then step: what a driver calls with the root's pose each frame. A body too far to be seen gets
-- nothing (nil), and starts from rest when it comes near again.
function Liveliness.frame(st: State, s: Sample, dt: number): Pose?
	if s.far then
		st.seen, st.live, st.accel = false, false, 0
		return nil
	end
	return Liveliness.manner(st, Liveliness.step(st, Liveliness.observe(st, s, dt), dt))
end

-- Five ways of running (owner 2026-11-11: "add dynamic and variety to the squirrels run, making it about
-- 5 different ways, sometimes"). Most of the time a squirrel runs plainly; now and then, for a few seconds,
-- it runs in one of four other manners, eased in and out, on top of the clip and the springs above:
--   flag     the tail carried high in an arc over the back
--   stream   stretched out low: the tail straight out behind, the head down along the line of the back
--   weave    the back and tail swing from side to side, the head held on the line of travel
--   kink     the tail in a loose S that ripples as it goes, one ear back
-- Which and when is a hash of the body's seed and the time slot (Animation/Creep's way), so it needs no
-- state and every client sees the same squirrel do the same thing. Only on the ground, and only at a run.
Liveliness.MANNER = {
	every = 4.2, -- seconds per slot
	plain = 0.42, -- the share of slots run plainly
	ease = 0.5, -- seconds in and out
	from = 12, -- studs/s where a manner begins to show
	full = 20, -- and where it shows in full
}
Liveliness.MANNERS = { "plain", "flag", "stream", "weave", "kink" }

-- Which manner a slot holds: 1 = plain, 2..5 as MANNERS.
function Liveliness.mannerOf(seed: number, slot: number): number
	local M = Liveliness.MANNER
	local r = rnd(slot, 90, seed)
	if r < M.plain then
		return 1
	end
	return 2 + math.min(3, math.floor((r - M.plain) / (1 - M.plain) * 4))
end

local function nudge(pose: Pose, name: string, limit: { number }, rx: number, ry: number, rz: number)
	local b = pose[name]
	if b == nil then
		b = { 0, 0, 0 }
		pose[name] = b
	end
	b[1] = math.clamp(b[1] + rx, -limit[1], limit[1])
	b[2] = math.clamp(b[2] + ry, -limit[2], limit[2])
	b[3] = math.clamp(b[3] + rz, -limit[3], limit[3])
end

function Liveliness.manner(st: State, pose: Pose): Pose
	local M = Liveliness.MANNER
	if st.mode ~= "ground" or st.speed <= M.from then
		return pose
	end
	local t = st.clock + (st.seed % 97)
	local slot = math.floor(t / M.every)
	local which = Liveliness.mannerOf(st.seed, slot)
	if which == 1 then
		return pose
	end
	local k = held(t, slot * M.every, M.every, M.ease, M.ease) * smooth(M.from, M.full, st.speed)
	if k <= 0 then
		return pose
	end
	if which == 2 then
		for i = 1, TAIL do
			nudge(pose, TAILS[i], LIMIT.tail, -k * (0.2 - 0.012 * i), 0, 0)
		end
		nudge(pose, "Head", LIMIT.neck, -0.06 * k, 0, 0)
	elseif which == 3 then
		for i = 1, TAIL do
			nudge(pose, TAILS[i], LIMIT.tail, k * 0.07, 0, 0)
		end
		nudge(pose, "Neck", LIMIT.neck, 0.08 * k, 0, 0)
		nudge(pose, "Head", LIMIT.neck, 0.07 * k, 0, 0)
	elseif which == 4 then
		local swing = math.sin(t * 2 * math.pi * 2.1)
		for i, name in SPINE do
			nudge(pose, name, { 0.3, 0.3, 0.3 }, 0, k * 0.035 * swing * (if i <= 2 then -1 else 1), 0)
		end
		for i = 1, TAIL do
			nudge(pose, TAILS[i], LIMIT.tail, 0, -k * 0.06 * math.sin(t * 2 * math.pi * 2.1 - 0.45 * i), 0)
		end
		nudge(pose, "Head", LIMIT.neck, 0, -0.05 * k * swing, 0)
	else
		for i = 1, TAIL do
			nudge(pose, TAILS[i], LIMIT.tail, 0, k * 0.11 * math.sin(1.3 * i - t * 2 * math.pi * 1.4), 0)
		end
		nudge(pose, "EarL", LIMIT.ear, -0.14 * k, 0, 0.2 * k)
	end
	return pose
end

-- How much of one of the Spicy Rodent's head jerks (Animation/Creep's snap) shows now: all of it standing,
-- stalking and at a walk, less at a sprint, where the head is already thrown about by the run, and little while
-- it stands on a narrow perch (owner D55: not jerky on a branch or a phone line).
function Liveliness.twitch(st: State): number
	local W = P.twitch
	return (1 - (1 - W.least) * smooth(W.from, W.to, st.speed)) * (1 - P.perch.calmSnap * Liveliness.hush(st))
end

-- How settled on a narrow perch the body is, 0..1 (Animation/Creep calms its shudder and tail whips by it).
function Liveliness.hush(st: State): number
	return st.narrowW * math.clamp(st.settled, 0, 1)
end

-- Add a pose onto another layer's joint offsets ({ [bone] = { rx, ry, rz } }, changed in place and
-- returned; the pose itself when there is nothing under it). Small angles on the same axes add.
function Liveliness.onto(layers: Pose, pose: Pose?): Pose
	if pose == nil then
		return layers
	end
	if next(layers) == nil then
		return pose
	end
	for name, r in pose do
		local under = layers[name]
		if under == nil then
			layers[name] = table.clone(r)
		else
			for k, v in r do
				under[k] = (under[k] or 0) + v
			end
		end
	end
	return layers
end

return Liveliness
