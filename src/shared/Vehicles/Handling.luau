--!strict
-- ReplicatedStorage.Shared.Vehicles.Handling
-- The feel of every player-driven vehicle (owner D46: "improve the handling of all vehicles"): the curves
-- Movement/CarMotor applies each substep, pure and in one place so the specs can hold each one.
--   * input: an analog stick (gamepad, the touch thumbstick) is mapped from its circle to the keyboard's square (a
--     diagonal push is full throttle and full steering, as W+D is), its dead zone is taken out (a push just past it
--     starts from 0, not with a jump) and the steering gets an expo curve (fine near the centre, full at the edge).
--     Keys give exactly -1, 0 or 1 through every curve, so a keyboard drives as before.
--   * pedals: the shaped throttle eases in (PEDAL up) and out, so a key press is a quick ramp, never a lurch.
--   * acceleration tapers toward the top speed (strong off the line, easing into the top); braking softens over the
--     last few studs a second (no jolt at the stop) and waits REVERSE_WAIT at rest before it reverses; coasting drag
--     is part rolling, part air (more at speed).
--   * steering: the wheel moves as a fraction of the lock, which narrows with speed so the sideways acceleration
--     stays under the kind's `grip` (sharp at a crawl, calm at the top: the old lock gave the patrol car 2.4 rad/s of
--     turn at 70 st/s, a twitch); the wheel turns slower at speed and returns to the centre on its own when the
--     steering is let go; the yaw rate follows the wheels with a short lag (weight, no twitch).
--   * slip: the way the vehicle travels follows its heading at the kind's `slide` rate (a hint of drift at speed),
--     slower with the handbrake (a controlled slide that scrubs speed), never more than SLIP_MAX apart (no spin-out).
--   * lean (bikes): into the turn, from the sideways acceleration.
-- Interface: C; square(fw, side) -> (fw, side); axis(x, expo) -> number; shape(throttle, steer, pedals?) -> (throttle, steer);
--   pedal(cur, target, h) -> number; accelAt(kind, speed, reverse) -> number; brakeAt(kind, speed) -> number;
--   dragAt(kind, speed) -> number; lockAt(kind, speed, handbrake) -> rad; wheelRate(kind, speed, centring) -> 1/s;
--   yawFollow(rate, target, h) -> number; slideRate(kind, handbrake, speed) -> 1/s; slipStep(slip, rate, h) -> rad;
--   leanTarget(yawRate, speed) -> rad; grip(kind) -> studs/s^2; wrap(a) -> rad in (-pi, pi]
-- Pure; studs; HTML yaw. No side effects on require.

local VehicleKinds = require("./VehicleKinds")

local Handling = {}

Handling.C = table.freeze({
	DEADZONE = 0.15, -- Input/InputMap.fromMoveVector's cut: an analog push past it starts from 0 here
	SATURATE = 0.95, -- and one this far out is full (a worn stick, a thumb not quite at the ring's edge)
	STEER_EXPO = 0.45, -- analog steering: y = (1 - e) x + e x^3 (keys: 1 stays 1)
	THROTTLE_EXPO = 0.2,
	PEDAL_UP = 6, -- 1/s: a pedal pressed reaches full in 1/6 s
	PEDAL_DOWN = 9, -- 1/s: and lets go a little quicker
	ACCEL_TAPER = 0.55, -- the push at the top speed is (1 - this) of the launch's
	REVERSE_ACCEL = 0.6, -- reversing pulls at this share of the forward push
	BRAKE_SOFT = 0.4, -- the last of a stop brakes at this share of the kind's brake ...
	BRAKE_SOFT_BELOW = 6, -- studs/s: ... easing in below this speed
	REVERSE_WAIT = 0.25, -- s at rest, brake held, before a stop becomes reversing (and the same into forward)
	DRAG_ROLL = 0.55, -- coasting drag at a crawl as a share of the kind's; all of it at the top speed
	GRIP = 80, -- studs/s^2: the sideways acceleration a kind without its own `grip` turns at
	LOCK_FLOOR = 0.08, -- the lock never narrows below this share of maxSteer (under every kind's grip lock at its top)
	STEER_SLOWDOWN = 0.45, -- the wheel turns this much slower at the top speed
	CENTRE = 1.3, -- let go, the wheel returns to the centre at this multiple of its turning rate
	YAW_FOLLOW = 12, -- 1/s: the yaw rate follows the wheels
	SLIDE = 10, -- 1/s: the travel follows the heading (a kind's `slide` overrides)
	SLIDE_HANDBRAKE = 2.2, -- 1/s with the handbrake on (cars, the jet ski)
	SLIDE_CRAWL = 2, -- studs/s: below this the travel is the heading (no slide at a crawl)
	SLIP_MAX = 0.55, -- rad: the most the travel ever lags the heading
	SCRUB = 0.6, -- a slide scrubs speed at this share of the brake times |sin slip|
	HANDBRAKE_LOCK = 1.45, -- the handbrake lets the wheels turn this much further (up to maxSteer)
	HANDBRAKE_BRAKE = 0.75, -- the handbrake's braking as a share of the brake
	LEAN = 0.02, -- bikes: rad of lean per stud/s^2 sideways
	LEAN_MAX = 0.5,
})
local C = Handling.C

-- (the curves read a kind's parameters)
type KindLike = VehicleKinds.Kind

-- wrap(a): the angle in (-pi, pi]
function Handling.wrap(a: number): number
	a = (a + math.pi) % (2 * math.pi)
	if a <= 0 then
		a += 2 * math.pi
	end
	return a - math.pi
end

-- square(fw, side): a stick's circle stretched to the keyboard's square (the push's length along its own direction,
-- so a full diagonal push is (1, 1) as W+D is; a push straight along an axis is unchanged). Clamped to [-1, 1].
function Handling.square(fw: number, side: number): (number, number)
	local m = math.max(math.abs(fw), math.abs(side))
	if m < 1e-6 then
		return 0, 0
	end
	local k = math.sqrt(fw * fw + side * side) / m
	return math.clamp(fw * k, -1, 1), math.clamp(side * k, -1, 1)
end

-- axis(x, expo): the dead zone taken out (|x| <= DEADZONE is 0, 1 stays 1, linear between) and the expo curve.
function Handling.axis(x: number, expo: number): number
	local a = math.abs(x)
	if a <= C.DEADZONE then
		return 0
	end
	a = math.min(1, (a - C.DEADZONE) / (C.SATURATE - C.DEADZONE))
	local y = (1 - expo) * a + expo * a * a * a
	return if x < 0 then -y else y
end

-- shape(throttle, steer, pedals?): the input as the motor takes it (square, dead zone, expo). Keys pass unchanged.
-- `pedals`: the throttle is a gamepad trigger, not the stick's other axis, so the two are not one push to square (the
-- steering would grow with how hard the trigger is pressed); each gets its own dead zone and curve.
function Handling.shape(throttle: number, steer: number, pedals: boolean?): (number, number)
	local fw, side = math.clamp(throttle, -1, 1), math.clamp(steer, -1, 1)
	if not pedals then
		fw, side = Handling.square(fw, side)
	end
	return Handling.axis(fw, C.THROTTLE_EXPO), Handling.axis(side, C.STEER_EXPO)
end

-- pedal(cur, target, h): the pedal eased toward the shaped throttle; a change of pedal (throttle to brake) lets the
-- old one go at once and presses the new one from 0.
function Handling.pedal(cur: number, target: number, h: number): number
	if cur * target < 0 then
		cur = 0
	end
	local rate = if math.abs(target) > math.abs(cur) then C.PEDAL_UP else C.PEDAL_DOWN
	local step = rate * h
	if cur < target then
		return math.min(target, cur + step)
	end
	return math.max(target, cur - step)
end

-- accelAt(kind, speed, reverse): studs/s^2 at full throttle at this speed: strongest off the line, tapering to
-- (1 - ACCEL_TAPER) of it at the top speed (forward) or the reverse speed.
function Handling.accelAt(k: KindLike, speed: number, reverse: boolean): number
	local top = if reverse then k.reverseSpeed else k.maxSpeed
	local base = if reverse then k.accel * C.REVERSE_ACCEL else k.accel
	local u = if top > 0 then math.clamp(math.abs(speed) / top, 0, 1) else 1
	return base * (1 - C.ACCEL_TAPER * u * u)
end

-- brakeAt(kind, speed): studs/s^2 of braking at full pedal: the kind's brake, easing to BRAKE_SOFT of it over the
-- last BRAKE_SOFT_BELOW studs a second (smoothstep), so a stop settles instead of snapping.
function Handling.brakeAt(k: KindLike, speed: number): number
	local u = math.clamp(math.abs(speed) / C.BRAKE_SOFT_BELOW, 0, 1)
	local e = u * u * (3 - 2 * u)
	return k.brake * (C.BRAKE_SOFT + (1 - C.BRAKE_SOFT) * e)
end

-- dragAt(kind, speed): coasting deceleration: DRAG_ROLL of the kind's drag at a crawl, all of it at the top speed.
function Handling.dragAt(k: KindLike, speed: number): number
	local u = math.clamp(math.abs(speed) / k.maxSpeed, 0, 1)
	return k.drag * (C.DRAG_ROLL + (1 - C.DRAG_ROLL) * u)
end

-- grip(kind): the sideways acceleration (studs/s^2) the kind turns at, at most
function Handling.grip(k: KindLike): number
	return k.grip or C.GRIP
end

-- lockAt(kind, speed, handbrake): the widest wheel angle (rad) at this speed: full lock at a crawl, narrowing so
-- speed^2 * tan(lock) / wheelbase (the sideways acceleration) stays at the kind's grip; never under LOCK_FLOOR of
-- maxSteer. The handbrake widens it by HANDBRAKE_LOCK (to maxSteer at most): the tighter turn of a slide.
function Handling.lockAt(k: KindLike, speed: number, handbrake: boolean): number
	local v = math.abs(speed)
	local lock = k.maxSteer
	if v > 1e-3 then
		lock = math.min(k.maxSteer, math.atan(k.wheelbase * Handling.grip(k) / (v * v)))
	end
	if handbrake and k.motor ~= "bike" then
		lock = math.min(k.maxSteer, lock * C.HANDBRAKE_LOCK)
	end
	return math.max(lock, k.maxSteer * C.LOCK_FLOOR)
end

-- wheelRate(kind, speed, centring): how fast the wheel (a share of the lock, -1 to 1) moves, per second: the kind's
-- steerRate over its lock, STEER_SLOWDOWN slower at the top speed, CENTRE times quicker going back to the centre.
function Handling.wheelRate(k: KindLike, speed: number, centring: boolean): number
	local u = math.clamp(math.abs(speed) / k.maxSpeed, 0, 1)
	local rate = k.steerRate / k.maxSteer * (1 - C.STEER_SLOWDOWN * u)
	return if centring then rate * C.CENTRE else rate
end

-- yawFollow(rate, target, h): the yaw rate eased toward the wheels' (first order, YAW_FOLLOW per second)
function Handling.yawFollow(rate: number, target: number, h: number): number
	return rate + (target - rate) * (1 - math.exp(-C.YAW_FOLLOW * h))
end

-- slideRate(kind, handbrake, speed): how fast (1/s) the travel turns after the heading: the kind's `slide` (or
-- SLIDE), SLIDE_HANDBRAKE with the handbrake on a car or the jet ski (bikes never slide), and at once (math.huge) at
-- a crawl.
function Handling.slideRate(k: KindLike, handbrake: boolean, speed: number): number
	if math.abs(speed) < C.SLIDE_CRAWL then
		return math.huge
	end
	local rate = k.slide or C.SLIDE
	if handbrake and k.motor ~= "bike" then
		rate = math.min(rate, C.SLIDE_HANDBRAKE)
	end
	return rate
end

-- slipStep(slip, rate, h): the heading-minus-travel angle after h seconds of following at `rate`, clamped to
-- SLIP_MAX (no spin-out).
function Handling.slipStep(slip: number, rate: number, h: number): number
	local s = if rate == math.huge then 0 else Handling.wrap(slip) * math.exp(-rate * h)
	return math.clamp(s, -C.SLIP_MAX, C.SLIP_MAX)
end

-- leanTarget(yawRate, speed): a bike's lean into the turn from its sideways acceleration (yawRate * speed), clamped
-- to LEAN_MAX. The sign is the roll the root takes (CFrame.Angles(0, 0, lean) on the vehicle's yawed frame, whose
-- local +X is its right): turning right (the HTML yaw falling, yawRate < 0) the lean is negative, the top to the
-- right, into the turn.
function Handling.leanTarget(yawRate: number, speed: number): number
	return math.clamp(yawRate * math.abs(speed) * C.LEAN, -C.LEAN_MAX, C.LEAN_MAX)
end

return Handling
