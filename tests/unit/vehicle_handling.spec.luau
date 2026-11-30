--!strict
-- Owner D46, "improve the handling of all vehicles, including police drone": the curves of Shared/Vehicles/Handling
-- (pure), the player vehicles' motor (Movement/CarMotor) driven through them for every VehicleKinds kind, the gamepad
-- pedals (Controllers/Vehicle.pedals) and the drone's flight (Movement/DroneMotor: its springs, hover, clamped climb,
-- ground following, bank and yaw).
local Handling = require("@shared/Vehicles/Handling")
local VehicleKinds = require("@shared/Vehicles/VehicleKinds")
local CarMotor = require("@shared/Movement/CarMotor")
local DroneMotor = require("@shared/Movement/DroneMotor")
local Vehicle = require("@client/Controllers/Vehicle")

local C = Handling.C
local DT = 1 / 60

local flat = function(_x: number, _z: number, _r: number): number
	return 0
end

local function worldFor(): CarMotor.World
	return {
		groundAt = flat,
		waterAt = function(_x: number, _z: number): number?
			return 0
		end,
	}
end

local function drive(s: CarMotor.State, throttle: number, steer: number, handbrake: boolean, seconds: number)
	local w = worldFor()
	for _ = 1, math.floor(seconds * 60 + 0.5) do
		CarMotor.step(s, { throttle = throttle, steer = steer, handbrake = handbrake }, DT, w)
	end
end

-- a vehicle of kind `id` at speed `v` heading +Z
local function atSpeed(id: string, v: number): CarMotor.State
	local k = VehicleKinds.kind(id)
	local s = CarMotor.new(id, 0, k.size[2] / 2, 0, 0)
	s.speed, s.pedal = v, 1
	return s
end

return function(t)
	t.test("Handling.shape: keys pass unchanged; a stick's full diagonal is W+D; no jump past the dead zone", function()
		for _, fw in { -1, 0, 1 } do
			for _, side in { -1, 0, 1 } do
				local a, b = Handling.shape(fw, side)
				t.eq(a, fw, `keys throttle {fw},{side}`)
				t.eq(b, side, `keys steer {fw},{side}`)
			end
		end
		local h = math.sqrt(0.5)
		local a, b = Handling.shape(h, h)
		t.near(a, 1, 1e-9, "a full diagonal push: full throttle")
		t.near(b, 1, 1e-9, "and full steering")
		local fw, side = Handling.square(0.5, math.sqrt(3) / 2) -- 60 degrees off forward, full push
		t.near(side, 1, 1e-9, "the larger axis full")
		t.near(fw, 0.5 / (math.sqrt(3) / 2), 1e-9, "the other in proportion")
		t.eq(Handling.axis(C.DEADZONE, C.STEER_EXPO), 0, "the dead zone's edge is 0")
		t.truthy(Handling.axis(C.DEADZONE + 0.01, C.STEER_EXPO) < 0.02, "just past it: a hair, not a jump")
		local last = 0
		for i = 0, 100 do
			local x = i / 100
			local y = Handling.axis(x, C.STEER_EXPO)
			t.truthy(y >= last - 1e-12, `monotonic at {x}`)
			t.near(Handling.axis(-x, C.STEER_EXPO), -y, 1e-12, "odd")
			last = y
		end
		local mid = (0.6 - C.DEADZONE) / (C.SATURATE - C.DEADZONE)
		t.eq(Handling.axis(C.SATURATE, C.STEER_EXPO), 1, "full a little short of the ring's edge")
		t.truthy(Handling.axis(0.6, C.STEER_EXPO) < mid, "expo: finer than linear near the centre")
	end)

	t.test("Handling.pedal: a key is a short ramp, never a step; a change of pedal starts from 0", function()
		local p, n = 0, 0
		while p < 1 do
			local q = Handling.pedal(p, 1, DT)
			t.truthy(q - p <= C.PEDAL_UP * DT + 1e-12, "no faster than PEDAL_UP")
			p, n = q, n + 1
		end
		t.near(n * DT, 1 / C.PEDAL_UP, DT + 1e-9, "full after 1 / PEDAL_UP")
		t.eq(Handling.pedal(1, -1, DT), -C.PEDAL_UP * DT, "throttle to brake: let go, then pressed from 0")
		t.near(Handling.pedal(1, 0, DT), 1 - C.PEDAL_DOWN * DT, 1e-12, "let go")
	end)

	t.test("Handling: acceleration tapers into the top speed, a stop settles, drag rolls then grows", function()
		for _, id in VehicleKinds.list() do
			local k = VehicleKinds.kind(id)
			t.near(Handling.accelAt(k, 0, false), k.accel, 1e-12, `{id} launch`)
			t.near(Handling.accelAt(k, k.maxSpeed, false), k.accel * (1 - C.ACCEL_TAPER), 1e-12, `{id} at the top`)
			t.near(Handling.accelAt(k, -k.reverseSpeed, true), k.accel * C.REVERSE_ACCEL * (1 - C.ACCEL_TAPER), 1e-12)
			local last = math.huge
			for v = 0, k.maxSpeed, 1 do
				local a = Handling.accelAt(k, v, false)
				t.truthy(a <= last and a > 0, `{id} tapers at {v}`)
				last = a
			end
			t.near(Handling.brakeAt(k, 0), k.brake * C.BRAKE_SOFT, 1e-12, `{id} soft at the stop`)
			t.near(Handling.brakeAt(k, C.BRAKE_SOFT_BELOW), k.brake, 1e-12, `{id} full above the soft band`)
			t.near(Handling.dragAt(k, 0), k.drag * C.DRAG_ROLL, 1e-12)
			t.near(Handling.dragAt(k, k.maxSpeed), k.drag, 1e-12)
		end
	end)

	t.test("steering: sharp at a crawl, calm at the top (the sideways pull held to the kind's grip)", function()
		for _, id in VehicleKinds.list() do
			local k = VehicleKinds.kind(id)
			t.eq(Handling.lockAt(k, 0, false), k.maxSteer, `{id}: full lock at rest`)
			local last = math.huge
			for v = 0, k.maxSpeed, 0.5 do
				local lock = Handling.lockAt(k, v, false)
				t.truthy(lock <= last + 1e-12, `{id}: narrows with speed ({v})`)
				last = lock
				if lock < k.maxSteer - 1e-9 and lock > k.maxSteer * C.LOCK_FLOOR + 1e-9 then
					t.near(
						v * v * math.tan(lock) / k.wheelbase,
						Handling.grip(k),
						1e-6,
						`{id}: held to its grip at {v}`
					)
				end
			end
			-- the motor at the top speed, held full right: its turn settles at the grip's, far calmer than the old lock's
			local s = atSpeed(id, k.maxSpeed)
			local peak, pull = 0, 0
			for _ = 1, 60 do
				CarMotor.step(s, { throttle = 1, steer = 1, handbrake = false }, DT, worldFor())
				peak = math.max(peak, math.abs(s.yawRate))
				pull = math.max(pull, math.abs(s.yawRate * s.speed))
			end
			local frac = 1 -- the old motor's lock at the top: 40 % of maxSteer
			local old = k.maxSpeed * math.tan(k.maxSteer * (1 - 0.6 * (frac - 0.25) / 0.75)) / k.wheelbase
			print(
				string.format(
					"      %-9s top %2d st/s: turn %.2f rad/s at full lock (old %.2f); a crawl's turning circle %.1f st",
					id,
					k.maxSpeed,
					peak,
					old,
					k.wheelbase / math.tan(k.maxSteer)
				)
			)
			t.truthy(pull <= Handling.grip(k) * 1.02, `{id}: sideways pull within its grip ({pull} st/s^2)`)
			t.truthy(peak < old, `{id}: calmer than the old lock at the top`)
			-- handbrake: a car's wheels turn further (the slide's tighter turn); a bike's never
			local mid = k.maxSpeed * 0.8
			if k.motor == "bike" then
				t.eq(Handling.lockAt(k, mid, true), Handling.lockAt(k, mid, false), `{id}: no handbrake turn`)
			else
				t.truthy(Handling.lockAt(k, mid, true) > Handling.lockAt(k, mid, false), `{id}: handbrake turn`)
			end
		end
	end)

	t.test("CarMotor: no lurch off the line, a stop that settles, a moment at rest before it reverses", function()
		local k = VehicleKinds.kind("car")
		local s = atSpeed("car", 0)
		s.pedal = 0
		local w = worldFor()
		local prev, prevA = 0, 0
		for f = 1, 30 do
			CarMotor.step(s, { throttle = 1, steer = 0, handbrake = false }, DT, w)
			local a = (s.speed - prev) / DT
			t.truthy(a <= k.accel + 1e-6, "never more than the kind's push")
			if f <= 9 then
				t.truthy(a > prevA, `the push builds over the first frames ({f}: {a})`)
			end
			prev, prevA = s.speed, a
		end
		drive(s, 1, 0, false, 20)
		t.near(s.speed, k.maxSpeed, 1e-9, "reaches its top speed")
		-- S from the top: brakes, settles at 0 (gently over the last studs a second), waits, then reverses
		local stoppedAt, revAt, lastV = nil :: number?, nil :: number?, s.speed
		local maxEnd = 0
		for f = 1, 60 * 6 do
			CarMotor.step(s, { throttle = -1, steer = 0, handbrake = false }, DT, w)
			if s.speed >= 0 then
				t.truthy(s.speed <= lastV + 1e-9, "slows steadily")
				if lastV > 0 and lastV < 1 then
					maxEnd = math.max(maxEnd, (lastV - s.speed) / DT)
				end
			end
			if s.speed == 0 and stoppedAt == nil then
				stoppedAt = f
			end
			if s.speed < 0 and revAt == nil then
				revAt = f
			end
			lastV = s.speed
		end
		t.truthy(stoppedAt ~= nil and revAt ~= nil, "stopped, then reversed")
		local wait = ((revAt :: number) - (stoppedAt :: number) - 1) * DT
		print(
			string.format(
				"      the stop's last braking %.1f st/s^2 (full %d); %.2f s at rest before reversing",
				maxEnd,
				k.brake,
				wait
			)
		)
		t.truthy(maxEnd <= k.brake * 0.5, `the stop settles ({maxEnd})`)
		t.near(wait, C.REVERSE_WAIT, DT + 1e-9, "the wait before reversing")
		t.near(s.speed, -k.reverseSpeed, 1e-9, "reverses to its reverse speed")
		-- from rest, S reverses at once (no wait)
		local r = atSpeed("car", 0)
		r.pedal = 0
		drive(r, -1, 0, false, 0.3)
		t.truthy(r.speed < -1, `reverses from rest at once ({r.speed})`)
	end)

	t.test("CarMotor: let go of the steering and it straightens itself, the wheel back quicker than it went", function()
		for _, id in VehicleKinds.list() do
			local k = VehicleKinds.kind(id)
			local s = atSpeed(id, k.maxSpeed * 0.6)
			local w = worldFor()
			local inFrames = 0
			while s.wheel < 1 and inFrames < 600 do
				CarMotor.step(s, { throttle = 1, steer = 1, handbrake = false }, DT, w)
				inFrames += 1
			end
			drive(s, 1, 1, false, 0.5)
			local outFrames = 0
			while s.wheel > 0 and outFrames < 600 do
				CarMotor.step(s, { throttle = 1, steer = 0, handbrake = false }, DT, w)
				outFrames += 1
			end
			t.truthy(
				outFrames < inFrames,
				`{id}: back to the centre ({outFrames} frames) quicker than out ({inFrames})`
			)
			drive(s, 1, 0, false, 0.6)
			t.truthy(math.abs(s.yawRate) < 0.02, `{id}: the turn has stopped ({s.yawRate})`)
			local yaw = s.yaw
			drive(s, 1, 0, false, 1)
			t.truthy(math.abs(s.yaw - yaw) < 0.01, `{id}: and it runs straight ({s.yaw - yaw})`)
		end
	end)

	t.test("CarMotor: the handbrake slides and scrubs speed, but never spins it; grip comes back", function()
		for _, id in { "car", "ambulance", "pickup", "cart", "jetski" } do
			local k = VehicleKinds.kind(id)
			local s = atSpeed(id, k.maxSpeed)
			local w = worldFor()
			local most = 0
			for _ = 1, 60 do
				CarMotor.step(s, { throttle = 0, steer = 1, handbrake = true }, DT, w)
				local slip = math.abs(Handling.wrap(s.yaw - s.travel))
				t.truthy(slip <= C.SLIP_MAX + 1e-9, `{id}: slip within SLIP_MAX ({slip})`)
				most = math.max(most, slip)
			end
			t.truthy(most > 0.1, `{id}: it does slide ({most})`)
			drive(s, 1, 0, false, 1.2)
			local slip = math.abs(Handling.wrap(s.yaw - s.travel))
			t.truthy(slip < 0.02, `{id}: grip back, the slide gone ({slip})`)
			t.truthy(math.abs(s.yawRate) < 0.05, `{id}: no spin after ({s.yawRate})`)
			-- driving (no handbrake) at the top with full steering: only a hint of drift
			local d = atSpeed(id, k.maxSpeed)
			local hint = 0
			for _ = 1, 120 do
				CarMotor.step(d, { throttle = 1, steer = 1, handbrake = false }, DT, w)
				hint = math.max(hint, math.abs(Handling.wrap(d.yaw - d.travel)))
			end
			t.truthy(hint < most, `{id}: a hint of drift driving ({hint}), more with the handbrake ({most})`)
		end
	end)

	t.test("keyboard, gamepad and touch drive the same line", function()
		-- a lap: straight, a long right, a left, a stop; keys are the octant pushes, the stick the same on its circle
		local plan = { { 1, 0, 2 }, { 1, 1, 1.5 }, { 1, 0, 1 }, { 1, -1, 1 }, { 0, 0, 0.5 }, { -1, 0, 1 } }
		local length = 0
		local function lap(stick: boolean, jitter: number): CarMotor.State
			local s = atSpeed("car", 0)
			s.pedal = 0
			local seed = 7
			local w = worldFor()
			length = 0
			for _, leg in plan do
				for _ = 1, math.floor(leg[3] * 60) do
					local fw, side = leg[1], leg[2]
					if stick then
						local l = math.sqrt(fw * fw + side * side)
						if l > 0 then
							local a = math.atan2(side, fw)
							seed = (seed * 1103515245 + 12345) % 2147483648
							a += (seed / 2147483648 - 0.5) * 2 * jitter
							fw, side = math.cos(a), math.sin(a)
						end
					end
					CarMotor.step(s, { throttle = fw, steer = side, handbrake = false }, DT, w)
					length += math.abs(s.speed) * DT
				end
			end
			return s
		end
		local keys, pad, touch = lap(false, 0), lap(true, 0), lap(true, math.rad(4))
		local function gap(a: CarMotor.State, b: CarMotor.State): number
			return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
		end
		print(
			string.format(
				"      a %.0f st lap: the stick ends %.4f st from the keys; a shaky thumb %.1f st",
				length,
				gap(keys, pad),
				gap(keys, touch)
			)
		)
		t.truthy(gap(keys, pad) < 1e-6, "a stick at the keys' directions drives the keys' line")
		t.truthy(gap(keys, touch) < length * 0.05, "a thumb wobbling 4 degrees stays within 5 % of it")
		-- the gamepad's triggers are pedals: R2 gas, L2 brake and reverse; untouched, the stick
		t.eq(Vehicle.pedals(0.4, 0, 0), 0.4, "no trigger: the stick")
		t.eq(Vehicle.pedals(0, 0.75, 0), 0.75, "R2")
		t.eq(Vehicle.pedals(1, 0, 1), -1, "L2 over the stick")
		t.eq(Vehicle.pedals(-1, Vehicle.PEDAL_DEAD / 2, 0), -1, "a resting trigger is ignored")
		local _, pedalled = Vehicle.pedals(0, 0.5, 0)
		t.truthy(pedalled, "a trigger past the dead zone is the pedal")
		-- on the triggers, the stick's steering does not grow with how hard the gas is pressed
		local _, alone = Handling.shape(0, 0.5, true)
		for _, gas in { 0.3, 0.5, 1 } do
			local _, with = Handling.shape(gas, 0.5, true)
			t.near(with, alone, 1e-12, `steering at {gas} gas`)
		end
		local thr = Handling.shape(Vehicle.PEDAL_DEAD + 0.05, 0, true)
		t.truthy(thr > 0, "a trigger just past the dead zone moves the car")
	end)

	t.test("bikes lean into the turn: turning right the top goes right", function()
		for _, id in { "bike", "moped", "escooter" } do
			local k = VehicleKinds.kind(id)
			for _, side in { 1, -1 } do
				local s = atSpeed(id, k.maxSpeed * 0.7)
				drive(s, 1, side, false, 1)
				-- CFrame.Angles(0, 0, lean) on the yawed root: its up vector's local x is -sin(lean); local +X is the right
				local topRight = -math.sin(s.lean)
				t.truthy(
					topRight * side > 0,
					`{id}: leans into a turn to {side > 0 and "the right" or "the left"} ({s.lean})`
				)
				t.truthy(math.abs(s.lean) <= C.LEAN_MAX + 1e-9, `{id}: within LEAN_MAX`)
			end
		end
		t.truthy(Handling.leanTarget(-1, 10) < 0 and Handling.leanTarget(1, 10) > 0, "the pure sign")
	end)

	t.test("CarMotor: the envelope holds for every kind under any input (slides, handbrake, reversing)", function()
		local seed = 11
		local function rnd(): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return seed / 2147483648
		end
		for _, id in VehicleKinds.list() do
			local k = VehicleKinds.kind(id)
			local s = CarMotor.new(id, 0, k.size[2] / 2, 0, 0)
			local w = worldFor()
			local input = CarMotor.idleInput()
			for f = 1, 60 * 30 do
				if f % 20 == 1 then
					input.throttle = math.floor(rnd() * 3) - 1
					input.steer = (rnd() - 0.5) * 2.4
					input.handbrake = rnd() < 0.15
				end
				local prev = CarMotor.deserialize(CarMotor.serialize(s))
				CarMotor.step(s, input, if f % 97 == 0 then 0.05 else DT, w)
				local ok, why = CarMotor.envelope(prev, s, if f % 97 == 0 then 0.05 else DT)
				t.truthy(ok, `{id} envelope {why} at frame {f}`)
				t.truthy(math.abs(Handling.wrap(s.yaw - s.travel)) <= C.SLIP_MAX + 1e-9, `{id} slip`)
			end
			-- the state round-trips
			local copy = CarMotor.deserialize(CarMotor.serialize(s))
			for key, v in s :: any do
				t.eq((copy :: any)[key], v, `{id} serialize {key}`)
			end
		end
	end)

	t.test("DroneMotor.spring: exact (any frame rate the same), eased from rest, no overshoot", function()
		local function run(h: number, seconds: number): (number, number, number)
			local v, a, d = 0, 0, 0
			for _ = 1, math.floor(seconds / h + 0.5) do
				local m
				v, a, m = DroneMotor.spring(v, a, 60, 5, h)
				d += m
			end
			return v, a, d
		end
		local v1, a1, d1 = run(1 / 30, 2)
		local v2, a2, d2 = run(1 / 240, 2)
		t.near(v1, v2, 1e-9, "the same velocity at 30 and 240 fps")
		t.near(a1, a2, 1e-9)
		t.near(d1, d2, 1e-9, "and the same distance")
		local v, a = 0, 0
		local first = true
		for _ = 1, 240 do
			local nv
			nv, a = DroneMotor.spring(v, a, 60, 5, 1 / 60)
			t.truthy(nv >= v and nv <= 60 + 1e-9, "rises to the target, never past it")
			if first then
				t.truthy(nv < 60 * 0.01, `eased: the first frame is a gentle start ({nv})`)
				first = false
			end
			v = nv
		end
	end)

	local function flatAt(y: number): DroneMotor.World
		return {
			groundAt = function(_x: number, _z: number, _r: number): number
				return y
			end,
		}
	end

	local function fly(
		s: DroneMotor.State,
		input: DroneMotor.Input,
		seconds: number,
		world: DroneMotor.World,
		fps: number?
	)
		local h = 1 / (fps or 60)
		for _ = 1, math.floor(seconds / h + 0.5) do
			local prev = DroneMotor.deserialize(DroneMotor.serialize(s))
			DroneMotor.step(s, input, h, world)
			local ok, why = DroneMotor.envelope(prev, s, h)
			assert(ok, `drone envelope {why}`)
		end
	end

	t.test("drone: eases off and to a stop, then hovers dead still; the same at any frame rate", function()
		local p = DroneMotor.params()
		local s = DroneMotor.new(0, 30, 0, 0)
		local inp = DroneMotor.idleInput(math.pi) -- the camera looks along +Z
		inp.fw = 1
		local w = flatAt(0)
		local last, rising = 0, true
		for _ = 1, 120 do
			DroneMotor.step(s, inp, DT, w)
			rising = rising and s.vz >= last - 1e-9
			last = s.vz
		end
		t.truthy(rising and s.vz > p.speed * 0.95 and s.vz <= p.speed + 1e-9, `up to cruise smoothly ({s.vz})`)
		inp.fw = 0
		local z0, stopped = s.z, nil :: number?
		for f = 1, 60 * 4 do
			DroneMotor.step(s, inp, DT, w)
			if stopped == nil and s.vx == 0 and s.vy == 0 and s.vz == 0 then
				stopped = f
			end
		end
		print(string.format("      from cruise: stops dead in %.2f s over %.1f st", (stopped or 0) / 60, s.z - z0))
		t.truthy(stopped ~= nil and (stopped :: number) < 60 * 3, "stops dead")
		t.truthy(s.z - z0 < 20, `and within 20 studs ({s.z - z0})`)
		local x, y, z = s.x, s.y, s.z
		fly(s, inp, 5, w)
		t.eq(s.x, x, "no creep")
		t.eq(s.y, y, "no sink or rise")
		t.eq(s.z, z, "no creep")
		t.near(s.pitch, 0, 1e-3, "level when still")
		-- the same flight at 30 and 144 frames a second ends in the same place
		local a, b = DroneMotor.new(0, 30, 0, 0), DroneMotor.new(0, 30, 0, 0)
		local go = DroneMotor.idleInput(math.pi)
		go.fw, go.side = 1, 0.5
		fly(a, go, 1.5, w, 30)
		fly(b, go, 1.5, w, 144)
		go.fw, go.side = 0, 0
		fly(a, go, 2, w, 30)
		fly(b, go, 2, w, 144)
		local gap = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
		t.truthy(gap < 0.5, `30 vs 144 fps: {gap} studs apart`)
	end)

	t.test(
		"drone: the climb is clamped (Shift boosts it only climbBoost), and it eases into the floor and the ceiling",
		function()
			local p = DroneMotor.params()
			local s = DroneMotor.new(0, 50, 0, 0)
			local inp = DroneMotor.idleInput(math.pi)
			inp.up, inp.boost, inp.fw = 1, true, 1
			local topV, topH = 0, 0
			local w = flatAt(0)
			for _ = 1, 60 * 6 do
				DroneMotor.step(s, inp, DT, w)
				topV = math.max(topV, s.vy)
				topH = math.max(topH, math.sqrt(s.vx * s.vx + s.vz * s.vz))
			end
			print(
				string.format(
					"      boosted: across %.0f st/s, climbing %.0f st/s (was %d)",
					topH,
					topV,
					p.vertical * p.boost
				)
			)
			t.truthy(topV <= p.vertical * p.climbBoost + 1e-9, `climb clamped ({topV})`)
			t.truthy(topH > p.speed * p.boost * 0.95, "across, the full boost")
			-- down into the clearance: slower over the cushion, never under the floor
			local d = DroneMotor.new(0, 40, 0, 0)
			local down = DroneMotor.idleInput(math.pi)
			down.up = -1
			local slowest = math.huge
			for _ = 1, 60 * 4 do
				DroneMotor.step(d, down, DT, flatAt(10))
				t.truthy(d.y >= 10 + p.clearance - 1e-9, "never under the clearance")
				if d.y - (10 + p.clearance) < 1 and d.y > 10 + p.clearance then
					slowest = math.min(slowest, -d.vy)
				end
			end
			t.near(d.y, 10 + p.clearance, 1e-9, "it arrives")
			t.truthy(slowest < p.vertical * 0.5, `and comes in gently ({slowest} st/s over the last stud)`)
		end
	)

	t.test(
		"drone: over the ground it keeps its height, rising before a roof; hovering, a car under it is no bump",
		function()
			local p = DroneMotor.params()
			-- a 30-stud block from z = 150 to z = 250 ahead, flat ground elsewhere
			local function block(_x: number, z: number, refY: number): number
				if z >= 150 and z <= 250 and refY >= 30 - 1.5 then
					return 30
				end
				return 0
			end
			local w = { groundAt = block }
			local s = DroneMotor.new(0, 15, 0, 0)
			local inp = DroneMotor.idleInput(math.pi)
			inp.fw = 1
			local floorHits, jerk, lastVy = 0, 0, 0
			local atEdge = nil :: number?
			for _ = 1, 60 * 8 do
				local prevZ = s.z
				DroneMotor.step(s, inp, DT, w)
				if s.y <= block(s.x, s.z, s.y) + p.clearance + 1e-9 then
					floorHits += 1
				end
				if prevZ < 150 and s.z >= 150 then
					atEdge = s.y
				end
				jerk = math.max(jerk, math.abs(s.vy - lastVy) / DT)
				lastVy = s.vy
			end
			print(
				string.format(
					"      15 st up, a 30 st roof ahead: %.1f st up at its edge; hard floor %d frames; most vertical accel %.0f st/s^2; %.1f st up past it",
					atEdge or -1,
					floorHits,
					jerk,
					s.y
				)
			)
			t.truthy(atEdge ~= nil and (atEdge :: number) >= 30 + p.clearance, "already over the roof at its edge")
			t.eq(floorHits, 0, "never shoved up by the hard floor")
			t.truthy(s.z > 250 and math.abs(s.y - 15) < 3, `back to about 15 over the ground past it ({s.y})`)
			-- hovering: a car passing under (the ground a few studs higher for half a second) does not move it
			local h = DroneMotor.new(0, 12, 0, 0)
			local idle = DroneMotor.idleInput(math.pi)
			local clock = 0
			local car = {
				groundAt = function(_x: number, _z: number, _r: number): number
					return if clock > 1 and clock < 1.5 then 5 else 0
				end,
			}
			for _ = 1, 60 * 3 do
				clock += DT
				DroneMotor.step(h, idle, DT, car)
			end
			t.eq(h.y, 12, "hovering, it holds its altitude")
			-- drifting slowly (no look-ahead) over the edge of a ledge: on top of it the same frame, never inside it
			local ledge = {
				groundAt = function(_x: number, z: number, _r: number): number
					return if z >= 0.5 then 8 else 0
				end,
			}
			local e = DroneMotor.new(0, 5, 0.499, 0)
			e.vz = 0.6
			DroneMotor.step(e, DroneMotor.idleInput(math.pi), DT, ledge)
			t.truthy(e.z >= 0.5 and e.y >= 8 + p.clearance - 1e-9, `over the ledge, on top of it ({e.z}, {e.y})`)
			-- high up it holds its altitude across the block
			local hi = DroneMotor.new(0, 120, 0, 0)
			fly(hi, inp, 6, w)
			t.near(hi.y, 120, 1e-6, "high up, no follow")
		end
	)

	t.test("drone: banks into turns, noses down as it sets off, its nose eases round to the camera", function()
		local p = DroneMotor.params()
		local s = DroneMotor.new(0, 50, 0, 0)
		local inp = DroneMotor.idleInput(math.pi)
		inp.fw = 1
		local w = flatAt(0)
		DroneMotor.step(s, inp, DT, w)
		for _ = 1, 10 do
			DroneMotor.step(s, inp, DT, w)
		end
		t.truthy(s.pitch < 0, `noses down setting off ({s.pitch})`)
		fly(s, inp, 2, w)
		-- the camera swings right (its yaw falls): the drone turns right and banks right (negative roll)
		local most, least = 0, 0
		for _ = 1, 60 do
			inp.cameraYaw -= 1.2 * DT
			DroneMotor.step(s, inp, DT, w)
			most, least = math.max(most, s.roll), math.min(least, s.roll)
			t.truthy(math.abs(s.roll) <= p.bankMax + 1e-9 and math.abs(s.pitch) <= p.bankMax + 1e-9, "within bankMax")
		end
		t.truthy(least < -0.05 and most < 0.01, `banks into the right turn ({least}, {most})`)
		-- a 90-degree swing of the camera: the nose follows over a moment, not in one frame
		local y = DroneMotor.new(0, 50, 0, 0)
		local cam = DroneMotor.idleInput(math.pi)
		fly(y, cam, 0.5, w)
		local was = y.yaw
		cam.cameraYaw = math.pi / 2
		DroneMotor.step(y, cam, DT, w)
		t.truthy(math.abs(Handling.wrap(y.yaw - was)) < math.rad(15), "not in one frame")
		fly(y, cam, 1.5, w)
		local face = math.atan2(-math.sin(cam.cameraYaw), -math.cos(cam.cameraYaw))
		t.truthy(math.abs(Handling.wrap(y.yaw - face)) < math.rad(1), "there within a second or so")
	end)
end
