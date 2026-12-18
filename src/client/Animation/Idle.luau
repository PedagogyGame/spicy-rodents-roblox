--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Animation.Idle
-- What a squirrel (and the Spicy Rodent, which shares the rig) does with itself while it pauses (owner D55,
-- 2026-12-18: "make the spicy rodent pause visuals of the squirrels minor movements a bit more varied, smooth,
-- and extensive ... i just want the squirrel not to act to jerky or weird when on a branch or phone line").
-- A repertoire of small actions, one at a time with a pause of random length between them, each chosen at
-- random by where the body stands (`context`), never the same one twice running:
--   look     one to three glances, the head leading and the neck, then the chest, coming round after it
--   ear      one or both ears flick, once to three times
--   flick    a swish that runs from the root of the tail to its tip
--   curl     the tail curls up slowly over the back, holds, and lets go
--   sniff    the nose dips and quivers, the ears come forward
--   shift    the weight goes over onto one side and back (on a perch: a balance shift, the tail the other way)
--   groom    a quick face wash: it sits back a little, one fore paw comes up, the head dips to it and strokes
--   peer     a crouch, the neck reaching forward and down to one side, held, and up again
--   stretch  front low, back hollow, fore paws reaching ahead, head up and a yawn
--   scratch  weight onto one side, the other hind paw comes up and scratches, the head tilted to it
--   freeze   alert: head up, ears pricked, tail stiff, the breath held shallow; then it relaxes with a sink
-- The big ones (groom, stretch, scratch) are never chosen on a narrow perch (a branch, a wire, a fence, a
-- roof's ridge or edge): the body would swing off the line. On a perch the turns are smaller too.
-- Smooth by construction: an action only sets targets, and those are themselves eased (smoothstep edges, no
-- steps); what is drawn follows them on critically damped springs (no overshoot), so it lags a little, never
-- jumps, and the next action takes over from wherever the last one left the body instead of from rest. The
-- quick things (a sniff, a scratch, the strokes of a wash, a tail flick) are oscillators or waves whose size
-- rides on a spring, so they come and go without a step either. When the body moves the action is dropped and
-- every spring goes back to rest from where it is.
-- Liveliness turns the channels into joint offsets (Animation/Liveliness: the head, ears, back, tail and legs),
-- with the perch's own adjustments (paws on the line, a balance sway against the head and tail).
-- Pure Luau, no engine; one state per body, no tables made per frame. Draws are a hash of the body's seed and
-- the half second of server time the pause began, so two clients that see the same stop mostly agree.
-- Interface: new(seed, rig?) -> State; step(state, dt, standing, context?, narrow?, time?, stalk?);
--   reset(state); contextOf(mode, kind?, hollow?) -> context?; pick(context, prev?, r, rig?) -> action?; weight(context,
--   action, rig?) -> number; play(state, action) (tests and previews: start one now); quiet(state) -> boolean;
--   flick(state, segment) -> rad; ACTIONS, BIG, WEIGHTS, NARROW, LENGTH, HOLD, CH (channel indices), OMEGA.

local Idle = {}

Idle.ACTIONS =
	{ "look", "ear", "flick", "curl", "sniff", "shift", "groom", "peer", "stretch", "scratch", "freeze" } :: { string }

-- the moves that lift paws or swing the body far from where it stands: never on a narrow perch
Idle.BIG = { groom = true, stretch = true, scratch = true } :: { [string]: boolean }

-- How often each action is chosen, by context (0: never there). `stalk` is a body crouched to creep: it keeps
-- still and watchful.
Idle.WEIGHTS = {
	ground = {
		look = 3,
		ear = 2,
		flick = 2,
		curl = 1.4,
		sniff = 2,
		shift = 1.4,
		groom = 1.2,
		peer = 1,
		stretch = 0.7,
		scratch = 0.7,
		freeze = 0.8,
	},
	branch = { look = 3, ear = 2, flick = 1.8, curl = 1.5, sniff = 1.8, shift = 1, peer = 1.3, freeze = 0.9 },
	wire = { look = 2.5, ear = 2, flick = 1.4, curl = 1.5, sniff = 1.4, shift = 1.2, peer = 1, freeze = 1 },
	roof = { look = 3, ear = 2, flick = 1.8, curl = 1.2, sniff = 1.5, shift = 1, peer = 1.6, freeze = 1 },
	hollow = {
		look = 2.5,
		ear = 2.5,
		flick = 1,
		curl = 1.5,
		sniff = 2.5,
		shift = 1,
		groom = 1.4,
		peer = 0.8,
		scratch = 0.8,
		freeze = 0.6,
	},
	trunk = { look = 2, ear = 2, flick = 1.5, sniff = 1.5, freeze = 1 },
	stalk = { look = 2, ear = 2, sniff = 1.5, peer = 1.2, freeze = 1.5 },
} :: { [string]: { [string]: number } }

-- the Spicy Rodent's own leaning: more watchful (freeze, peer, sniff, look), less fastidious
Idle.RIG = {
	rodent = { freeze = 1.6, peer = 1.5, sniff = 1.3, look = 1.2, groom = 0.6, curl = 0.7 },
} :: { [string]: { [string]: number } }

-- how narrow each context's footing is (0 open ground .. 1 a wire): the perch adjustments go by it
Idle.NARROW = { ground = 0, hollow = 0, trunk = 0, stalk = 0, branch = 0.75, roof = 0.85, wire = 1 } :: {
	[string]: number,
}

-- seconds each action lasts: { shortest, longest }
Idle.LENGTH = {
	look = { 1.6, 3.6 },
	ear = { 0.6, 1.1 },
	flick = { 0.75, 0.95 },
	curl = { 2.2, 4 },
	sniff = { 0.9, 1.8 },
	shift = { 1.8, 3.2 },
	groom = { 1.8, 2.8 },
	peer = { 1.8, 3.2 },
	stretch = { 1.9, 2.6 },
	scratch = { 1.2, 2 },
	freeze = { 1.6, 3.2 },
} :: { [string]: { number } }

-- seconds of pause between two actions: { shortest, longest } (the first after a stop: `first`)
Idle.HOLD = {
	open = { 0.3, 1.8 },
	narrow = { 0.6, 2.4 },
	first = { 0.4, 1.2 },
	-- an action the body's new footing no longer allows is let go, and this long passes before the next
	dropped = 0.5,
}

-- seconds over which an action is let go when the body moves off (or its footing no longer allows it): its
-- targets ease back to rest (smoothstep) from wherever they were, never in one step
Idle.RELEASE = 0.3

Idle.NARROW_RATE = 5 -- 1/s: how fast a change of footing changes how far the moves go
Idle.SUBSTEP = 1 / 120 -- seconds: the springs are solved over substeps no longer than this
Idle.FLICK_WAVE = 0.42 -- seconds the swish takes to pass one segment
Idle.FLICK_PASS = 0.04 -- and from one segment to the next
Idle.HZ = { sniff = 6.5, groom = 3.2, scratch = 6 }

-- The channels (indices into State.X, the values drawn; V their velocities; T their targets). Radians unless
-- said. The gaze has three followers: the head (quick), the neck and the chest (slower), so the head leads.
Idle.CH = {
	yawHead = 1, -- + left
	yawNeck = 2,
	yawChest = 3,
	pitchHead = 4, -- + nose up
	pitchNeck = 5,
	roll = 6, -- the head cocked, + left side down
	earL = 7, -- 0..1 a flick
	earR = 8,
	earBack = 9, -- + laid back, - pricked forward
	sniff = 10, -- 0..1 how much of the quiver shows
	crouch = 11, -- studs, + up
	peer = 12, -- 0..1 the neck reaching forward and down
	sit = 13, -- root pitch, + nose up (sitting back), - front low
	arch = 14, -- + the back rounds, - it hollows
	shift = 15, -- root roll, + left side down
	curl = 16, -- 0..1 the tail curled up over the back
	side = 17, -- the tail leaning to one side, + left
	lift = 18, -- the tail raised (-) or let down (+), at its root
	flick = 19, -- 0..1 how much of the swish shows
	pawL = 20, -- studs a fore paw comes up
	pawR = 21,
	hindL = 22, -- studs a hind paw comes up
	hindR = 23,
	buzz = 24, -- 0..1 the scratch
	reach = 25, -- 0..1 the fore legs reaching ahead
	jaw = 26, -- 0..1 a yawn
	hush = 27, -- 0..1 how much of the breath is held back (a freeze)
	groom = 28, -- 0..1 the strokes of a wash
}
local N = 28
local C = Idle.CH

-- natural frequency (rad/s) of each channel's spring (all critically damped)
Idle.OMEGA = {
	14, -- yawHead
	6, -- yawNeck
	3.5, -- yawChest
	12, -- pitchHead
	6, -- pitchNeck
	8, -- roll
	30, -- earL
	30, -- earR
	10, -- earBack
	10, -- sniff
	6, -- crouch
	6, -- peer
	6, -- sit
	6, -- arch
	5, -- shift
	4, -- curl
	5, -- side
	6, -- lift
	14, -- flick
	10, -- pawL
	10, -- pawR
	10, -- hindL
	10, -- hindR
	12, -- buzz
	6, -- reach
	8, -- jaw
	3, -- hush
	10, -- groom
} :: { number }

export type State = {
	seed: number,
	rig: string,
	phase: string, -- "off" (moving, or nowhere to stand) | "hold" (a pause) | "act"
	context: string?,
	narrow: number,
	stalk: boolean,
	action: string?,
	prev: string?, -- the last action finished (never chosen next)
	t: number, -- seconds into the action
	length: number,
	hold: number, -- seconds of the pause left
	anchor: number,
	count: number,
	r: { number }, -- the action's own random numbers
	restYaw: number, -- where the head rests after a look
	restPitch: number,
	flickT: number, -- seconds into the tail's swish
	flickSign: number,
	flickSize: number,
	sniffPhase: number,
	groomPhase: number,
	scratchPhase: number,
	still: boolean, -- everything at rest (all exact zeros): nothing to draw
	fade: number, -- seconds left of letting the action go (0: none)
	fadeGaze: boolean, -- and the head's resting place with it (the body moved off)
	X: { number },
	V: { number },
	T: { number },
}

-- A hash of (slot, salt, seed) in [0, 1) (Animation/Creep's).
local function rnd(slot: number, salt: number, seed: number): number
	local x = math.sin(slot * 127.1 + salt * 311.7 + seed * 74.7) * 43758.5453
	return x - math.floor(x)
end

local function smooth(x: number): number
	local k = math.clamp(x, 0, 1)
	return k * k * (3 - 2 * k)
end

-- 0 at the ends of [0, length], 1 between `rise` seconds in and `fall` seconds before the end (smoothstep edges)
local function held(t: number, length: number, rise: number, fall: number): number
	return smooth(t / rise) * smooth((length - t) / fall)
end

-- a smooth bump of height 1 centred at `at`, `width` seconds wide (sin^2), 0 outside
local function bump(t: number, at: number, width: number): number
	local u = (t - at) / width + 0.5
	if u <= 0 or u >= 1 then
		return 0
	end
	local s = math.sin(math.pi * u)
	return s * s
end

function Idle.new(seed: number, rig: string?): State
	return {
		seed = seed,
		rig = rig or "squirrel",
		phase = "off",
		context = nil,
		narrow = 0,
		stalk = false,
		action = nil,
		prev = nil,
		t = 0,
		length = 1,
		hold = 0,
		anchor = 0,
		count = 0,
		r = table.create(6, 0),
		restYaw = 0,
		restPitch = 0,
		flickT = Idle.FLICK_WAVE + 8 * Idle.FLICK_PASS,
		flickSign = 1,
		flickSize = 0,
		sniffPhase = 0,
		groomPhase = 0,
		scratchPhase = 0,
		still = true,
		fade = 0,
		fadeGaze = false,
		X = table.create(N, 0),
		V = table.create(N, 0),
		T = table.create(N, 0),
	}
end

-- Back to rest at once (a body put somewhere, or one that comes back into view): no action, every spring still.
function Idle.reset(st: State)
	st.phase, st.action, st.t, st.hold = "off", nil, 0, 0
	st.restYaw, st.restPitch = 0, 0
	st.fade, st.fadeGaze = 0, false
	st.flickT = Idle.FLICK_WAVE + 8 * Idle.FLICK_PASS
	for i = 1, N do
		st.X[i], st.V[i], st.T[i] = 0, 0, 0
	end
	st.still = true
end

-- Where a body pauses, for the repertoire: from what the body is doing (Liveliness's mode: "ground" | "rail" |
-- "trunk" | "air") and, on a rail, the route's kind (Routes/Registry.KINDS) and whether it is inside a hollow
-- tree. nil: nothing to stand on (in the air). A rail of no known kind is taken as a branch (narrow: safe).
function Idle.contextOf(mode: string, kind: string?, hollow: boolean?): string?
	if mode == "air" then
		return nil
	elseif mode == "trunk" then
		return "trunk"
	elseif hollow then
		return "hollow"
	elseif mode == "ground" and kind == nil then
		return "ground"
	end
	if kind == "wire" or kind == "fence" then
		return "wire"
	elseif kind == "roof" then
		return "roof"
	elseif kind == "tunnel" then
		return "hollow"
	elseif kind == "trampoline" then
		return "ground"
	elseif kind == "trunk" then
		return "trunk"
	end
	return "branch"
end

-- How often `action` is chosen in `context` (by a body of RigSpec `rig`): 0 never.
function Idle.weight(context: string, action: string, rig: string?): number
	local row = Idle.WEIGHTS[context]
	local w = if row then row[action] or 0 else 0
	local lean = if rig then Idle.RIG[rig] else nil
	return w * (if lean then lean[action] or 1 else 1)
end

-- The action a draw `r` in [0, 1) picks in `context`, never `prev` (weighted, in the order of ACTIONS); nil
-- when the context allows none.
function Idle.pick(context: string, prev: string?, r: number, rig: string?): string?
	local total = 0
	for _, a in Idle.ACTIONS do
		if a ~= prev then
			total += Idle.weight(context, a, rig)
		end
	end
	if total <= 0 then
		return nil
	end
	local x = math.clamp(r, 0, 1 - 1e-9) * total
	local last: string? = nil
	for _, a in Idle.ACTIONS do
		if a ~= prev then
			local w = Idle.weight(context, a, rig)
			if w > 0 then
				last = a
				if x < w then
					return a
				end
				x -= w
			end
		end
	end
	return last
end

local function draw(st: State, salt: number): number
	return rnd(st.anchor + st.count * 1.618, salt, st.seed)
end

local function holdFor(st: State, range: { number }): number
	return range[1] + (range[2] - range[1]) * draw(st, 9)
end

local function begin(st: State, action: string)
	st.action = action
	st.phase = "act"
	st.t = 0
	st.fade = 0
	for i = 1, 6 do
		st.r[i] = draw(st, i)
	end
	local len = Idle.LENGTH[action]
	st.length = len[1] + (len[2] - len[1]) * draw(st, 8)
	st.count += 1
	if action == "flick" and st.flickT >= Idle.FLICK_WAVE + 8 * Idle.FLICK_PASS then
		-- (a swish still running finishes first: it is never restarted from its middle)
		st.flickT = 0
		st.flickSign = if st.r[1] < 0.5 then -1 else 1
		st.flickSize = 0.75 + 0.25 * st.r[2]
	end
end

-- Start `action` now (whatever the context allows): for tests and the offline preview.
function Idle.play(st: State, action: string)
	begin(st, action)
end

local function finish(st: State, range: { number })
	st.prev = st.action
	st.action = nil
	st.phase = "hold"
	st.hold = holdFor(st, range)
	st.count += 1
end

-- Let the action go (it runs on while its targets ease to rest over RELEASE), and with `gaze` the head's resting
-- place too.
local function letGo(st: State, gaze: boolean)
	if st.action then
		st.prev = st.action
	end
	if st.action or (gaze and (st.restYaw ~= 0 or st.restPitch ~= 0)) or st.fade > 0 then
		st.fade = if st.fade > 0 then st.fade else Idle.RELEASE
		st.fadeGaze = st.fadeGaze or gaze
	end
end

-- The targets at this moment of the current action (T, all channels).
local function targets(st: State)
	local T = st.T
	for i = 1, N do
		T[i] = 0
	end
	local yaw, pitch = st.restYaw, st.restPitch
	local action = st.action
	local nar = st.narrow
	-- how far a turn of the head goes: less on a perch, less on a trunk
	local turn = (1 - 0.3 * nar) * (if st.context == "trunk" then 0.6 else 1)
	local up = if st.context == "hollow" then 0.1 else 0 -- inside a hollow tree it looks up the shaft
	if action then
		local t, L, r = st.t, st.length, st.r
		local side = if r[2] < 0.5 then -1 else 1
		if action == "look" then
			-- one to three glances, each to a new place: the eyes go first (the gaze target eases there, over a fifth
			-- of a second and longer the further it goes) and the head, neck and chest follow on their own springs
			local n = 1 + math.floor(r[1] * 2.999)
			local seg = L / n
			local gy, gp = yaw, pitch
			local lastYaw, lastPitch = yaw, pitch
			local s = side
			for i = 1, n do
				local amp = (0.22 + 0.33 * (if i % 2 == 1 then r[3] else r[4])) * turn
				local ny = s * amp
				local np = (((if i == 2 then r[6] else r[5]) - 0.45) * 0.24 + up) * (1 - 0.3 * nar)
				local k = smooth((t - (i - 1) * seg) / (0.2 + 0.32 * math.abs(ny - lastYaw)))
				gy += (ny - gy) * k
				gp += (np - gp) * k
				lastYaw, lastPitch = ny, np
				if (if i == 2 then r[5] else r[6]) < 0.75 then
					s = -s -- (mostly the other way next)
				end
			end
			-- and back toward where it rests, over the last quarter second
			local back = smooth((t - (L - 0.3)) / 0.3)
			local restY, restP = 0.3 * lastYaw, 0.3 * lastPitch
			yaw = gy + (restY - gy) * back
			pitch = gp + (restP - gp) * back
			T[C.roll] = 0.12 * yaw * (1 - 0.4 * nar)
			T[C.earBack] = -0.2 * held(t, L, 0.2, 0.3)
		elseif action == "ear" then
			local n = 1 + math.floor(r[1] * 2.999)
			local which = r[2]
			local e = 0
			for k = 0, n - 1 do
				if 0.3 + k * 0.26 <= L then -- (a flick that would not end inside the action is not begun)
					e += bump(t, 0.2 + k * 0.26, 0.2)
				end
			end
			e *= 0.8 + 0.2 * r[3]
			if which < 0.4 then
				T[C.earL] = e
			elseif which < 0.8 then
				T[C.earR] = e
			else
				T[C.earL], T[C.earR] = e, 0.8 * e
			end
		elseif action == "flick" then
			T[C.flick] = held(t, L, 0.12, 0.15)
		elseif action == "curl" then
			local k = held(t, L, 0.45 * L, 0.35 * L) * (0.6 + 0.4 * r[1])
			T[C.curl] = k
			T[C.side] = side * 0.1 * k
		elseif action == "sniff" then
			local k = held(t, L, 0.18, 0.3)
			T[C.sniff] = k * (0.7 + 0.3 * r[1])
			pitch += (-0.07 + up) * k
			yaw += side * 0.08 * r[3] * k * turn
			T[C.earBack] = -0.25 * k
		elseif action == "shift" then
			local k = held(t, L, 0.4 * L, 0.35 * L)
			T[C.shift] = side * (0.04 - 0.015 * nar) * k
			yaw += side * 0.08 * k * turn
			T[C.side] = -side * 0.08 * k
		elseif action == "groom" then
			local k = held(t, L, 0.3, 0.35)
			T[C.sit] = 0.1 * k
			T[if side > 0 then C.pawL else C.pawR] = 0.11 * k
			T[if side > 0 then C.pawR else C.pawL] = 0.03 * k
			T[C.groom] = held(t, L, 0.45, 0.4)
			yaw += side * 0.18 * k
			pitch += -0.18 * k
			T[C.roll] = side * 0.14 * k
			T[C.earBack] = 0.6 * k
		elseif action == "peer" then
			local k = held(t, L, 0.4, 0.4)
			T[C.crouch] = -0.05 * (1 - 0.3 * nar) * k
			T[C.peer] = k
			-- it watches something, the head moving a little with it
			local drift = 0.05 * math.sin(2 * math.pi * (t / L) * (1 + r[3])) * k
			yaw += (side * (0.15 + 0.07 * nar) * turn + drift) * k
			pitch += (if nar > 0.3 then -0.2 else -0.1) * k
			T[C.roll] = side * 0.08 * k
			T[C.earBack] = -0.3 * k
			T[C.lift] = 0.06 * k
		elseif action == "stretch" then
			local k = held(t, L, 0.45 * L, 0.3 * L)
			T[C.sit] = -0.12 * k
			T[C.arch] = -0.12 * k
			T[C.reach] = k
			pitch += 0.22 * k
			T[C.jaw] = bump(t, 0.55 * L, 0.5 * L)
			T[C.lift] = -0.25 * k
			T[C.earBack] = 0.5 * k
		elseif action == "scratch" then
			local k = held(t, L, 0.3, 0.3)
			T[C.sit] = 0.05 * k
			T[if side > 0 then C.hindL else C.hindR] = 0.07 * k
			T[C.buzz] = held(t, L, 0.4, 0.35)
			T[C.roll] = side * 0.18 * k
			yaw += side * 0.16 * k
			pitch += -0.06 * k
			T[C.shift] = -side * 0.03 * k
			T[C.earBack] = 0.5 * k
		elseif action == "freeze" then
			-- alert, quickly but not with a jerk; held; then it lets go with a breath out and a small sink
			local a = smooth(t / 0.25) * smooth((0.7 * L - t) / (0.25 * L))
			yaw += side * 0.12 * a * turn
			pitch += (0.13 + 0.5 * up) * a
			T[C.earBack] = -0.7 * a
			T[C.crouch] = 0.03 * a - 0.02 * bump(t, 0.8 * L, 0.35 * L)
			T[C.curl] = 0.25 * a
			T[C.lift] = -0.1 * a
			T[C.hush] = 0.55 * a
		end
	end
	T[C.yawHead], T[C.yawNeck], T[C.yawChest] = yaw, yaw, yaw
	T[C.pitchHead], T[C.pitchNeck] = pitch, pitch
	if st.fade > 0 then
		-- being let go: everything eases back toward rest (and the head toward where it rests, unless that goes too)
		local g = smooth(st.fade / Idle.RELEASE)
		for i = 1, N do
			T[i] *= g
		end
		if not st.fadeGaze then
			local ry, rp = st.restYaw * (1 - g), st.restPitch * (1 - g)
			T[C.yawHead] += ry
			T[C.yawNeck] += ry
			T[C.yawChest] += ry
			T[C.pitchHead] += rp
			T[C.pitchNeck] += rp
		end
	end
end

-- One frame of a pausing body: `standing` whether it is standing still (the repertoire stops at once when it
-- moves), `context` where it stands (contextOf; nil: nowhere), `narrow` how narrow the footing is (0..1;
-- NARROW[context] when not given), `time` the server's clock (the draws), `stalk` crouched to creep.
function Idle.step(
	st: State,
	dt: number,
	standing: boolean,
	context: string?,
	narrow: number?,
	time: number?,
	stalk: boolean?
)
	if dt <= 0 or dt ~= dt then
		return
	end
	local where = if context and stalk and context ~= "trunk" then "stalk" else context
	-- (how narrow it is comes in eased: a change of footing never changes the size of a move in one step)
	local narrowTo = narrow or (if context then Idle.NARROW[context] or 0 else 0)
	st.narrow += (narrowTo - st.narrow) * (1 - math.exp(-dt * Idle.NARROW_RATE))
	st.stalk = stalk == true
	local range = if st.narrow > 0.3 then Idle.HOLD.narrow else Idle.HOLD.open
	if not standing or where == nil then
		if st.phase ~= "off" then
			st.phase = "off"
			letGo(st, true)
		end
		if st.still then
			st.context = where
			return
		end
	elseif st.phase == "off" then
		st.phase = "hold"
		-- (the draws: the half second the pause began, so two clients seeing the same stop agree)
		st.anchor = if time then math.floor(time * 2) else st.anchor + 17
		st.count = 0
		st.hold = holdFor(st, Idle.HOLD.first)
	end
	if where ~= st.context then
		st.context = where
		if st.phase == "act" and st.action and (where == nil or Idle.weight(where, st.action, st.rig) <= 0) then
			-- the new footing does not allow it: let it go, from where it is
			letGo(st, false)
			st.phase = "hold"
			st.hold = Idle.HOLD.dropped
		end
	end
	st.still = false
	local n = math.max(1, math.ceil(dt / Idle.SUBSTEP - 1e-9))
	local h = dt / n
	local X, V, T, W = st.X, st.V, st.T, Idle.OMEGA
	local HZ = Idle.HZ
	for _ = 1, n do
		if st.fade > 0 then
			st.fade -= h
			if st.action then
				-- (it runs on as it fades: what it was doing slows to rest, it does not stop dead)
				st.t = math.min(st.t + h, st.length)
			end
			if st.fade <= 0 then
				st.fade = 0
				st.action = nil
				if st.fadeGaze then
					st.restYaw, st.restPitch = 0, 0
				end
				st.fadeGaze = false
			end
		end
		if st.phase == "hold" then
			st.hold -= h
			if st.hold <= 0 and where and st.fade <= 0 then
				local next = Idle.pick(where, st.prev, draw(st, 7), st.rig)
				if next then
					begin(st, next)
				else
					st.hold = holdFor(st, range)
				end
			end
		elseif st.phase == "act" then
			st.t += h
			if st.t >= st.length then
				if st.action == "look" then
					-- it keeps looking a little that way (where the look's own target ended: no step in it)
					st.restYaw, st.restPitch = T[C.yawHead], T[C.pitchHead]
				end
				finish(st, range)
			end
		end
		if st.flickT < Idle.FLICK_WAVE + 8 * Idle.FLICK_PASS then
			st.flickT += h
		end
		st.sniffPhase = (st.sniffPhase + h * 2 * math.pi * HZ.sniff) % (2 * math.pi)
		st.groomPhase = (st.groomPhase + h * 2 * math.pi * HZ.groom) % (2 * math.pi)
		st.scratchPhase = (st.scratchPhase + h * 2 * math.pi * HZ.scratch) % (2 * math.pi)
		targets(st)
		-- each channel's spring, solved exactly over the substep (critically damped)
		for i = 1, N do
			local w = W[i]
			local e = math.exp(-w * h)
			local x = X[i] - T[i]
			local v = V[i]
			X[i] = T[i] + e * ((1 + w * h) * x + h * v)
			V[i] = e * (-w * w * h * x + (1 - w * h) * v)
		end
	end
	if st.phase == "off" then
		-- back at rest: zeros exactly, and nothing to do until it pauses again
		local rest = st.flickT >= Idle.FLICK_WAVE + 8 * Idle.FLICK_PASS and st.fade <= 0
		for i = 1, N do
			if math.abs(X[i]) > 1e-5 or math.abs(V[i]) > 1e-4 then
				rest = false
				break
			end
		end
		if rest then
			for i = 1, N do
				X[i], V[i] = 0, 0
			end
			st.still = true
		end
	end
end

-- Whether there is nothing to draw (the body has not paused, or every spring has come back to rest).
function Idle.quiet(st: State): boolean
	return st.still
end

-- The tail's swish at segment i (1 at the root .. 8), radians of yaw (each segment turns on the one before:
-- about 0.37 rad at the tip in all): a wave that passes from the root to the tip, one way and back (zero, and
-- still, at both its ends), its size on the flick channel's spring.
function Idle.flick(st: State, i: number): number
	local u = (st.flickT - (i - 1) * Idle.FLICK_PASS) / Idle.FLICK_WAVE
	if u <= 0 or u >= 1 then
		return 0
	end
	return st.flickSign
		* st.flickSize
		* (0.012 + 0.0075 * i)
		* st.X[C.flick]
		* math.sin(2 * math.pi * u)
		* math.sin(math.pi * u)
end

return Idle
