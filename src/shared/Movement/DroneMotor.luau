--!strict
-- ReplicatedStorage.Shared.Movement.DroneMotor
-- The police drone's flight motor (BUILD_PLAN §1.4, §1.5 Devices, §4.4 #5; spike S11's test drone
-- folded in): camera-relative WASD on the level, up/down, boost so the far view covers 2 km in
-- seconds; a minimum clearance over ground and roofs, a ceiling. The client drives it; the server validates with
-- envelope.
-- Flight feel (owner D46, "improve the handling of all vehicles, including police drone"):
--   * inertial, eased: each axis of the velocity follows its target on a critically damped spring (`spring`, solved
--     exactly over the step, so it is the same at any frame rate): no jolt as it sets off, no overshoot as it stops;
--     slowing down is quicker (`brake`) than speeding up (`accel`).
--   * a still hover: let go, it settles and stops dead (no creep), holding its altitude.
--   * vertical speed clamped: Shift speeds the climb only `climbBoost` (it was the full boost, 160 st/s straight up);
--     a descent eases into the clearance and a climb into the ceiling (CUSHION) instead of hitting them.
--   * gentle altitude-follow: flying lower than `follow` over the ground, it keeps the height over the ground it had
--     when the pilot let go of up/down (sampled under it and `lookAhead` seconds ahead, so it rises before a roof
--     rather than being shoved up at its edge); higher than that it holds its altitude.
--   * the nose eases round to the camera (`yawRate`); it banks into turns and pitches with its acceleration and speed
--     (pitch, roll: visual only, `tilt`).
-- Interface: params(), new(x, y, z, yaw?), idleInput(camYaw?), step(state, input, dt, world, p?)
--            -> state, events; serialize, deserialize, envelope(prev, next, dt, p?); spring(v, a, target, w, h)
--            -> (v, a, displacement); tilt(state, p?) -> (pitch, roll) targets
-- Pure; studs; HTML yaw. No side effects on require.

export type Params = {
	speed: number, -- studs/s cruise
	boost: number, -- multiplier with Shift (horizontal)
	vertical: number, -- studs/s up/down
	climbBoost: number, -- multiplier with Shift on the vertical (D46: clamped)
	accel: number, -- 1/s: the velocity spring's rate speeding up
	brake: number, -- 1/s: and slowing down
	ceiling: number, -- absolute studs
	clearance: number, -- minimum height over the ground below
	follow: number, -- studs: below this height over the ground it keeps that height as it flies
	followRate: number, -- 1/s
	lookAhead: number, -- s of travel ahead it looks for rising ground
	yawRate: number, -- 1/s: the nose follows the camera
	bankMax: number, -- rad: the most it pitches or rolls
	bankPerAccel: number, -- rad per stud/s^2 of acceleration
	tiltPerSpeed: number, -- rad of forward pitch at cruise speed
	tiltRate: number, -- 1/s: the pitch and roll follow their targets
}

export type State = {
	x: number,
	y: number,
	z: number,
	vx: number,
	vy: number,
	vz: number,
	yaw: number,
	clock: number,
	-- D46
	ax: number, -- the velocity springs' rates of change (studs/s^2)
	ay: number,
	az: number,
	pitch: number, -- visual (rad, CFrame.Angles(pitch, 0, roll) on the yawed frame: negative pitch noses down,
	roll: number, -- negative roll banks right)
	hold: number?, -- the height over the ground it keeps (nil while the pilot climbs or descends)
}

export type Input = {
	fw: number,
	side: number,
	up: number, -- +1 Space/E, -1 Ctrl/Q
	boost: boolean,
	cameraYaw: number,
}

export type World = {
	groundAt: (x: number, z: number, refY: number) -> number,
	clamp: { minX: number, maxX: number, minZ: number, maxZ: number }?,
}

local DroneMotor = {}

local DEFAULT: Params = table.freeze({
	speed = 60,
	boost = 4,
	vertical = 40,
	climbBoost = 1.5,
	accel = 5,
	brake = 8,
	ceiling = 900,
	clearance = 4,
	follow = 40,
	followRate = 1.5,
	lookAhead = 1.2,
	yawRate = 6,
	bankMax = 0.3,
	bankPerAccel = 0.004,
	tiltPerSpeed = 0.08,
	tiltRate = 8,
})

DroneMotor.CUSHION = 10 -- studs over the clearance (under the ceiling) where a descent (climb) eases off
DroneMotor.CUSHION_MIN = 0.15 -- the least share of the vertical speed kept in the cushion (it still arrives)
DroneMotor.FOLLOW_MOVING = 4 -- studs/s: slower than this it hovers at its altitude (no bob over passing cars)
DroneMotor.SETTLE_V = 0.05 -- studs/s: let go and slower than this, it stops dead ...
DroneMotor.SETTLE_A = 0.2 -- ... once its spring is this calm (studs/s^2)

function DroneMotor.params(): Params
	return DEFAULT
end

function DroneMotor.new(x: number, y: number, z: number, yaw: number?): State
	return {
		x = x,
		y = y,
		z = z,
		vx = 0,
		vy = 0,
		vz = 0,
		yaw = yaw or 0,
		clock = 0,
		ax = 0,
		ay = 0,
		az = 0,
		pitch = 0,
		roll = 0,
		hold = nil,
	}
end

function DroneMotor.idleInput(cameraYaw: number?): Input
	return { fw = 0, side = 0, up = 0, boost = false, cameraYaw = cameraYaw or 0 }
end

local function wrap(a: number): number
	a = (a + math.pi) % (2 * math.pi)
	if a <= 0 then
		a += 2 * math.pi
	end
	return a - math.pi
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- spring(v, a, target, w, h): one axis of the velocity, v (rate of change a) following `target` on a critically
-- damped spring of rate w for h seconds, solved exactly: the new velocity, its rate of change and the distance
-- covered. From rest a step of target eases in and settles with no overshoot. Pure
function DroneMotor.spring(v: number, a: number, target: number, w: number, h: number): (number, number, number)
	local x0 = v - target
	local c = a + w * x0
	local e = math.exp(-w * h)
	local nv = target + (x0 + c * h) * e
	local na = (a - w * c * h) * e
	local disp = target * h + x0 * (1 - e) / w + c * (1 - e * (1 + w * h)) / (w * w)
	return nv, na, disp
end

-- tilt(state, p?): the pitch and roll the drone leans toward (rad): nose down as it speeds up and as it flies
-- forward, banked into a turn (the sideways acceleration), each within bankMax. Pure
function DroneMotor.tilt(s: State, p: Params?): (number, number)
	local P = p or DEFAULT
	local fx, fz = math.sin(s.yaw), math.cos(s.yaw)
	local rx, rz = -fz, fx -- right of the heading (HTML)
	local af, ar = s.ax * fx + s.az * fz, s.ax * rx + s.az * rz
	local vf, vr = s.vx * fx + s.vz * fz, s.vx * rx + s.vz * rz
	local m = P.bankMax
	local pitch = -(af * P.bankPerAccel + math.clamp(vf / P.speed, -1.5, 1.5) * P.tiltPerSpeed)
	local roll = -(ar * P.bankPerAccel + math.clamp(vr / P.speed, -1.5, 1.5) * P.tiltPerSpeed * 0.5)
	return math.clamp(pitch, -m, m), math.clamp(roll, -m, m)
end

function DroneMotor.step(s: State, input: Input, dt: number, world: World, p: Params?): (State, { { kind: string } })
	local P = p or DEFAULT
	local h = math.min(dt, 0.1)
	local c = input.cameraYaw
	local dx = -math.sin(c) * input.fw + math.cos(c) * input.side
	local dz = -math.cos(c) * input.fw - math.sin(c) * input.side
	local l = math.sqrt(dx * dx + dz * dz)
	if l > 1 then
		dx, dz = dx / l, dz / l
	end
	local mult = if input.boost then P.boost else 1
	local tx, tz = dx * P.speed * mult, dz * P.speed * mult
	local up = math.clamp(input.up, -1, 1)
	local vmax = P.vertical * (if input.boost then P.climbBoost else 1)
	-- the ground under it, and ahead of it (high enough to see a roof it is about to meet)
	local g0 = world.groundAt(s.x, s.z, s.y)
	local hv = math.sqrt(s.vx * s.vx + s.vz * s.vz)
	local ahead = g0
	if hv > 1 then
		local t = P.lookAhead
		ahead = world.groundAt(s.x + s.vx * t, s.z + s.vz * t, s.y + vmax * t)
	end
	local floor = g0 + P.clearance
	local ty = 0
	if up ~= 0 then
		s.hold = nil
		ty = up * vmax
		local room = if up < 0 then s.y - floor else P.ceiling - s.y
		ty *= math.max(DroneMotor.CUSHION_MIN, smooth(room / DroneMotor.CUSHION))
	else
		local hold: number = s.hold or math.max(P.clearance, s.y - g0)
		s.hold = hold
		if hold <= P.follow and hv > DroneMotor.FOLLOW_MOVING then
			local want = math.max(g0, ahead) + hold
			ty = math.clamp((want - s.y) * P.followRate, -P.vertical * 0.5, P.vertical)
		end
	end
	-- rising ground ahead lifts it whatever the pilot does (it rises before a roof, not at its edge)
	if ahead > g0 + 0.5 then
		local lift = ahead + P.clearance + 2 - s.y
		if lift > 0 then
			ty = math.max(ty, math.min(vmax, lift * P.followRate * 2))
		end
	end
	-- the springs: quicker slowing down than speeding up
	local wH = if tx * tx + tz * tz < s.vx * s.vx + s.vz * s.vz then P.brake else P.accel
	local wV = if math.abs(ty) < math.abs(s.vy) then P.brake else P.accel
	local mx, my, mz = 0, 0, 0
	s.vx, s.ax, mx = DroneMotor.spring(s.vx, s.ax, tx, wH, h)
	s.vz, s.az, mz = DroneMotor.spring(s.vz, s.az, tz, wH, h)
	s.vy, s.ay, my = DroneMotor.spring(s.vy, s.ay, ty, wV, h)
	-- the caps (the envelope's): never faster than the boost across or the boosted climb up and down
	local capH, capV = P.speed * P.boost, P.vertical * P.climbBoost
	local sp = math.sqrt(s.vx * s.vx + s.vz * s.vz)
	if sp > capH then
		s.vx, s.vz = s.vx * capH / sp, s.vz * capH / sp
	end
	local md = math.sqrt(mx * mx + mz * mz)
	if md > capH * h then
		mx, mz = mx * capH * h / md, mz * capH * h / md
	end
	s.vy = math.clamp(s.vy, -capV, capV)
	my = math.clamp(my, -capV * h, capV * h)
	-- let go and nearly still: it stops dead (a steady hover, no creep)
	if dx == 0 and dz == 0 and ty == 0 then
		local calm = math.abs(s.ax) + math.abs(s.ay) + math.abs(s.az) < DroneMotor.SETTLE_A
		if calm and math.abs(s.vx) + math.abs(s.vy) + math.abs(s.vz) < DroneMotor.SETTLE_V then
			s.vx, s.vy, s.vz, s.ax, s.ay, s.az = 0, 0, 0, 0, 0, 0
			mx, my, mz = 0, 0, 0
		end
	end
	s.x += mx
	s.y += my
	s.z += mz
	local events = {}
	-- the hard floor is where it now is (moved across, the ground under it may be a roof the look-ahead missed)
	if mx ~= 0 or mz ~= 0 then
		floor = world.groundAt(s.x, s.z, s.y) + P.clearance
	end
	if s.y < floor then
		s.y = floor
		s.vy, s.ay = math.max(0, s.vy), math.max(0, s.ay)
	elseif s.y > P.ceiling then
		s.y = P.ceiling
		s.vy, s.ay = math.min(0, s.vy), math.min(0, s.ay)
		table.insert(events, { kind = "ceiling" })
	end
	local cl = world.clamp
	if cl then
		s.x = math.clamp(s.x, cl.minX, cl.maxX)
		s.z = math.clamp(s.z, cl.minZ, cl.maxZ)
	end
	-- the nose eases round to the camera (yaw of the camera's forward)
	local face = math.atan2(-math.sin(c), -math.cos(c))
	s.yaw = wrap(s.yaw + wrap(face - s.yaw) * (1 - math.exp(-P.yawRate * h)))
	-- it banks and pitches toward its tilt
	local pt, rt = DroneMotor.tilt(s, P)
	local k = 1 - math.exp(-P.tiltRate * h)
	s.pitch += (pt - s.pitch) * k
	s.roll += (rt - s.roll) * k
	s.clock += h
	return s, events
end

function DroneMotor.serialize(s: State): { [string]: any }
	return table.clone(s) :: any
end

function DroneMotor.deserialize(t: { [string]: any }): State
	local s = DroneMotor.new(t.x or 0, t.y or 0, t.z or 0, t.yaw)
	s.vx, s.vy, s.vz, s.clock = t.vx or 0, t.vy or 0, t.vz or 0, t.clock or 0
	s.ax, s.ay, s.az = t.ax or 0, t.ay or 0, t.az or 0
	s.pitch, s.roll, s.hold = t.pitch or 0, t.roll or 0, t.hold
	return s
end

-- envelope(prev, next, dt, p?): the validator's check: across within the boosted speed, up and down within the
-- boosted climb (D46: climbBoost, no longer the full boost), under the ceiling; each +10 % and 0.5 st.
function DroneMotor.envelope(prev: State, nxt: State, dt: number, p: Params?): (boolean, string?)
	local P = p or DEFAULT
	local cap = P.speed * P.boost * 1.1
	local dx, dy, dz = nxt.x - prev.x, nxt.y - prev.y, nxt.z - prev.z
	if math.sqrt(dx * dx + dz * dz) > cap * dt + 0.5 then
		return false, "step"
	end
	if math.abs(dy) > P.vertical * P.climbBoost * 1.1 * dt + 0.5 then
		return false, "climb"
	end
	if nxt.y > P.ceiling + 1e-6 then
		return false, "ceiling"
	end
	return true, nil
end

return DroneMotor
