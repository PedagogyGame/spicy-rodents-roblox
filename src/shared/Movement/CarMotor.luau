--!strict
-- ReplicatedStorage.Shared.Movement.CarMotor
-- Kinematic arcade motor for every player-driven vehicle (BUILD_PLAN §1.4, D10, §4.4 #5): car,
-- cart, pickup and SUV (motor "car"), bike (motor "bike": balance-free, leans into turns) and the
-- jet ski (motor "jetski": rides the water surface, stops at the shore). Parameter sets come from
-- Vehicles/VehicleKinds. Bicycle model: yaw rate = speed * tan(steer) / wheelbase; throttle accelerates, the
-- opposite pedal brakes then reverses, Space is the handbrake; coasting drag. Ground and roof via
-- world.groundAt(x, z, refY); walls via world.blocked (the car stops and rebounds slightly).
-- The feel is Vehicles/Handling's (owner D46, "improve the handling of all vehicles"): the input is shaped (a stick
-- drives as the keys do), the pedal eases in, acceleration tapers toward the top speed, a stop settles and waits a
-- moment before reversing; the wheel moves as a share of a lock that narrows with speed (sharp at a crawl, calm at
-- the top), slows at speed and straightens itself when let go; the yaw rate follows the wheels with a short lag;
-- the travel follows the heading at the kind's slide rate (the handbrake slides, never more than SLIP_MAX: no
-- spin-out); bikes lean into the turn. Top speeds, and so the envelope, are as before.
-- AI traffic keeps Traffic/LaneMath (Track B); this motor is for player vehicles.
-- Interface: new(kind, x, y, z, yaw?), idleInput(), step(state, input, dt, world) -> state, events,
--            serialize, deserialize, envelope(prev, next, dt), corners(state) (logical box, studs)
-- Pure; studs; yaw is the HTML yaw (0 faces +Z). No side effects on require.

local VehicleKinds = require("../Vehicles/VehicleKinds")
local Handling = require("../Vehicles/Handling")

export type State = {
	kind: string,
	x: number,
	y: number,
	z: number,
	yaw: number,
	speed: number, -- signed, along the travel (studs/s)
	steer: number, -- current wheel angle (rad)
	vy: number,
	lean: number, -- bikes: visual lean (rad; negative leans right, Handling.leanTarget)
	grounded: boolean,
	clock: number,
	-- D46 handling
	wheel: number, -- the wheel as a share of the lock, -1 (left) to 1 (right)
	yawRate: number, -- rad/s, following the wheels
	travel: number, -- HTML yaw of the way it moves (the heading less the slip)
	pedal: number, -- the eased throttle (-1 brake/reverse to 1)
	wait: number, -- s left at rest before the held pedal reverses the way it goes
}

export type Input = {
	throttle: number, -- W/S: +1 forward, -1 back
	steer: number, -- D/A: +1 right, -1 left
	handbrake: boolean,
	pedals: boolean?, -- the throttle is a gamepad trigger (Controllers/Vehicle.pedals), not the stick (Handling.shape)
}

export type World = {
	groundAt: (x: number, z: number, refY: number) -> number,
	waterAt: ((x: number, z: number) -> number?)?, -- water surface height, nil on land
	blocked: ((x: number, z: number, y: number, radius: number) -> boolean)?,
	clamp: { minX: number, maxX: number, minZ: number, maxZ: number }?,
}

export type Event = { kind: string }

local CarMotor = {}

local GRAVITY = 75
local H = Handling.C

function CarMotor.new(kindId: string, x: number, y: number, z: number, yaw: number?): State
	VehicleKinds.kind(kindId)
	return {
		kind = kindId,
		x = x,
		y = y,
		z = z,
		yaw = yaw or 0,
		speed = 0,
		steer = 0,
		vy = 0,
		lean = 0,
		grounded = true,
		clock = 0,
		wheel = 0,
		yawRate = 0,
		travel = yaw or 0,
		pedal = 0,
		wait = 0,
	}
end

function CarMotor.idleInput(): Input
	return { throttle = 0, steer = 0, handbrake = false }
end

local function approach(v: number, target: number, rate: number): number
	if v < target then
		return math.min(target, v + rate)
	end
	return math.max(target, v - rate)
end

-- the speed for one substep of pedal `t` (Handling: taper, soft stop, the wait before reversing, rolling drag)
local function longitudinal(s: State, t: number, handbrake: boolean, h: number, k: VehicleKinds.Kind)
	if handbrake then
		s.speed = approach(s.speed, 0, k.brake * H.HANDBRAKE_BRAKE * h)
		s.wait = 0
	elseif t ~= 0 and s.speed * t < 0 then
		-- the opposite pedal brakes, and once stopped waits a moment before going the other way
		s.speed = approach(s.speed, 0, Handling.brakeAt(k, s.speed) * math.abs(t) * h)
		s.wait = H.REVERSE_WAIT
	elseif t ~= 0 and s.speed == 0 and s.wait > 0 then
		s.wait = math.max(0, s.wait - h)
	elseif t > 0 then
		s.speed = math.min(k.maxSpeed, s.speed + Handling.accelAt(k, s.speed, false) * t * h)
	elseif t < 0 then
		s.speed = math.max(-k.reverseSpeed, s.speed + Handling.accelAt(k, s.speed, true) * t * h)
	else
		s.wait = 0
		s.speed = approach(s.speed, 0, Handling.dragAt(k, s.speed) * h)
	end
end

local function substep(
	s: State,
	throttle: number,
	steer: number,
	handbrake: boolean,
	h: number,
	world: World,
	k: VehicleKinds.Kind,
	events: { Event }
)
	-- longitudinal
	s.pedal = Handling.pedal(s.pedal, throttle, h)
	longitudinal(s, s.pedal, handbrake, h, k)
	-- steering: the wheel as a share of a lock that narrows with speed; back to the centre on its own when let go
	local lock = Handling.lockAt(k, s.speed, handbrake)
	local centring = (steer - s.wheel) * s.wheel < 0
	s.wheel = approach(s.wheel, steer, Handling.wheelRate(k, s.speed, centring) * h)
	-- HTML yaw grows to the left (+X is yaw pi/2), so steering right (+1) lowers the yaw
	s.steer = -s.wheel * lock
	s.yawRate = Handling.yawFollow(s.yawRate, s.speed * math.tan(s.steer) / k.wheelbase, h)
	s.yaw += s.yawRate * h
	-- the travel follows the heading (a slide that scrubs speed; never past SLIP_MAX)
	local slip = Handling.slipStep(s.yaw - s.travel, Handling.slideRate(k, handbrake, s.speed), h)
	if slip ~= 0 then
		s.speed = approach(s.speed, 0, k.brake * H.SCRUB * math.abs(math.sin(slip)) * h)
	end
	s.travel = s.yaw - slip
	if k.motor == "bike" then
		s.lean = approach(s.lean, Handling.leanTarget(s.yawRate, s.speed), 2 * h)
	end
	-- planar move with wall stop
	local ox, oz = s.x, s.z
	local nx = s.x + math.sin(s.travel) * s.speed * h
	local nz = s.z + math.cos(s.travel) * s.speed * h
	local radius = k.size[1] * 0.5
	local blocked = world.blocked
	if blocked and blocked(nx, nz, s.y, radius) then
		if math.abs(s.speed) > 8 then
			table.insert(events, { kind = "bump" })
		end
		s.speed = -s.speed * 0.2
		s.travel = s.yaw -- (a wall ends a slide)
		nx, nz = ox, oz
	end
	-- surface: water for the jet ski, ground for the rest
	local half = k.size[2] * 0.5
	if k.motor == "jetski" then
		local waterAt = world.waterAt
		local w = if waterAt then waterAt(nx, nz) else nil
		if w == nil then
			-- shore: the jet ski stays on the water
			if math.abs(s.speed) > 2 then
				table.insert(events, { kind = "shore" })
			end
			s.speed = 0
			s.travel = s.yaw
			nx, nz = ox, oz
			w = if waterAt then waterAt(ox, oz) else nil
		end
		s.x, s.z = nx, nz
		s.y = (w or s.y - half) + half * 0.6
		s.vy, s.grounded = 0, true
	else
		s.x, s.z = nx, nz
		local ground = world.groundAt(s.x, s.z, s.y - half) + half
		s.vy -= GRAVITY * h
		s.y += s.vy * h
		if s.y <= ground then
			if not s.grounded and s.vy < -20 then
				table.insert(events, { kind = "land" })
			end
			s.y, s.vy, s.grounded = ground, 0, true
		elseif s.grounded and s.y - ground < 1.2 then
			s.y, s.vy = ground, 0 -- follow the road down a slope
		else
			s.grounded = false
		end
	end
	local cl = world.clamp
	if cl then
		s.x = math.clamp(s.x, cl.minX, cl.maxX)
		s.z = math.clamp(s.z, cl.minZ, cl.maxZ)
	end
	s.clock += h
end

function CarMotor.step(s: State, input: Input, dt: number, world: World): (State, { Event })
	local events: { Event } = {}
	local k = VehicleKinds.kind(s.kind)
	local frameDt = math.min(dt, 0.1)
	local steps = math.clamp(math.ceil(frameDt * 60 - 1e-9), 1, 6)
	-- the input as the motor takes it (Handling.shape: a stick drives as the keys do)
	local throttle, steer = Handling.shape(input.throttle, input.steer, input.pedals)
	for _ = 1, steps do
		substep(s, throttle, steer, input.handbrake, frameDt / steps, world, k, events)
	end
	return s, events
end

function CarMotor.serialize(s: State): { [string]: any }
	return table.clone(s) :: any
end

function CarMotor.deserialize(t: { [string]: any }): State
	local s = CarMotor.new(t.kind or "car", t.x or 0, t.y or 0, t.z or 0, t.yaw)
	s.speed = t.speed or 0
	s.steer = t.steer or 0
	s.vy = t.vy or 0
	s.lean = t.lean or 0
	s.grounded = if t.grounded == nil then true else t.grounded
	s.clock = t.clock or 0
	s.wheel = t.wheel or 0
	s.yawRate = t.yawRate or 0
	s.travel = t.travel or s.yaw
	s.pedal = t.pedal or 0
	s.wait = t.wait or 0
	return s
end

-- envelope(prev, next, dt): the validator's check: speed within the kind's top speed (+10 %) and
-- the planar step within that speed * dt (+0.5 st).
function CarMotor.envelope(prev: State, nxt: State, dt: number): (boolean, string?)
	local k = VehicleKinds.kind(prev.kind)
	local cap = k.maxSpeed * 1.1
	if math.abs(nxt.speed) > cap + 1e-6 then
		return false, "speed"
	end
	local dx, dz = nxt.x - prev.x, nxt.z - prev.z
	if math.sqrt(dx * dx + dz * dz) > cap * dt + 0.5 then
		return false, "step"
	end
	return true, nil
end

-- corners(state): the logical box's four ground corners (studs), front-left first, clockwise.
function CarMotor.corners(s: State): { { number } }
	local k = VehicleKinds.kind(s.kind)
	local hw, hl = k.size[1] * 0.5, k.size[3] * 0.5
	local fx, fz = math.sin(s.yaw), math.cos(s.yaw)
	local rx, rz = -fz, fx -- right of the heading in the HTML convention
	local out = {}
	for _, c in { { -1, 1 }, { 1, 1 }, { 1, -1 }, { -1, -1 } } do
		table.insert(out, { s.x + rx * hw * c[1] + fx * hl * c[2], s.z + rz * hw * c[1] + fz * hl * c[2] })
	end
	return out
end

return CarMotor
