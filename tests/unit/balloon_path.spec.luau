--!strict
-- Shared/Rides/Balloon (owner D48 and its two amendments): the loop's timetable (seven stations, 5 minutes landed at
-- each, lift-off on the clock whoever is aboard), a smooth gentle flight on every leg (cruise 10-14 studs/s, climb
-- and descent within 2-4 studs/s, continuous velocity, acceleration and jerk bounded, the yaw eased, the sway small
-- and slow), two balloons half a loop apart (never landed at one station together, never on one leg together, a
-- minimum separation along the whole loop), the "next balloon" count, the exports for the far scenery's lane
-- (CRUISE_MIN, CRUISE_MAX, groundTrack, legWaypoints), the rider's Ride attribute and the burner's schedule
-- (its bursts' shape: tests/unit/balloon_rig.spec).
local Balloon = require("@shared/Rides/Balloon")

local A_MAX = 0.9 -- studs/s^2: the most any leg accelerates (the drift and climb ramps together: about 0.8)
local J_MAX = 0.3 -- studs/s^3: the most jerk (the ramps' peaks: about 0.21)
local YAW_RATE_MAX = 0.05 -- rad/s
local SEPARATION = 400 -- studs: the two balloons never come nearer than this

local function pos(b: number, t: number): (number, number, number)
	local x, y, z = Balloon.pose(b, t)
	return x, y, z
end

return function(t)
	t.test("seven stations in loop order, a leg from each to the next and back to the first", function()
		local st = Balloon.STATIONS
		t.eq(#st, 7)
		local ids = {}
		for _, s in st do
			table.insert(ids, s.id)
		end
		t.eq(table.concat(ids, ","), "north_park,kite_beach,back_field,quay_meadow,estates,lookout,west_meadow")
		local legs = Balloon.legs()
		t.eq(#legs, 7)
		for i, leg in legs do
			t.eq(leg.from, i)
			t.eq(leg.to, i % 7 + 1)
		end
		-- short legs round the map: no leg longer than 2600 studs
		for _, leg in legs do
			t.truthy(leg.distance < 2600)
		end
	end)

	t.test("landed exactly DWELL (300 s) at every station, lift-off on the clock, the loop adds up", function()
		t.eq(Balloon.DWELL, 300)
		local legs = Balloon.legs()
		local sum = 0
		for i, leg in legs do
			t.near(leg.liftOff - leg.start, 300, 1e-9)
			t.near(leg.start, sum, 1e-6)
			sum = leg.land
			local s = Balloon.STATIONS[i]
			-- the whole dwell: landed, on the pad's centre, its top (the skids under the floor), no sway
			for k = 0, 30 do
				local tt = leg.start + k * 299.9 / 30
				local phase, li = Balloon.phase(1, tt)
				t.eq(phase, "landed")
				t.eq(li, i)
				local x, y, z, _, pitch, roll = Balloon.pose(1, tt)
				t.near(x, s.x, 1e-6)
				t.near(z, s.z, 1e-6)
				t.near(y, s.y + Balloon.SKIDS, 1e-6)
				t.eq(pitch, 0)
				t.eq(roll, 0)
			end
			-- a moment after: climbing (nobody waits for riders)
			t.eq((Balloon.phase(1, leg.liftOff + 1)), "climb")
		end
		t.near(Balloon.period(), sum, 1e-6)
	end)

	t.test("every leg: gentle speeds, flights of 2..4 minutes (the long ones named, and not much longer)", function()
		local long = 0
		for i, leg in Balloon.legs() do
			t.truthy(leg.speed >= Balloon.CRUISE_SPEED_MIN - 1e-9 and leg.speed <= Balloon.CRUISE_SPEED_MAX + 1e-9)
			-- (the speed is never held under the brief's top for a leg that runs long)
			if leg.flight > 240 then
				long += 1
				t.truthy(Balloon.LONG_LEGS[i] ~= nil, `leg {i}: {leg.flight} s and not named in LONG_LEGS`)
				t.near(leg.speed, Balloon.CRUISE_SPEED_MAX, 1e-9)
				t.truthy(leg.flight <= 330, `leg {i}: {leg.flight} s`)
			else
				t.truthy(leg.flight >= 120, `leg {i}: {leg.flight} s`)
			end
			local maxH, maxUp, maxDown = 0, 0, 0
			local tt = leg.liftOff
			while tt <= leg.land do
				local vx, vy, vz = Balloon.velocity(1, tt)
				maxH = math.max(maxH, math.sqrt(vx * vx + vz * vz))
				maxUp = math.max(maxUp, vy)
				maxDown = math.max(maxDown, -vy)
				tt += 0.5
			end
			t.truthy(maxH <= Balloon.CRUISE_SPEED_MAX * 1.02)
			t.truthy(maxH >= Balloon.CRUISE_SPEED_MIN * 0.98)
			t.truthy(maxUp <= Balloon.CLIMB_SPEED + 1e-3)
			t.truthy(maxDown <= Balloon.DESCENT_SPEED + 1e-3)
		end
		t.truthy(long <= 2, "at most two legs over 4 minutes")
		for i in Balloon.LONG_LEGS do
			t.truthy(Balloon.legs()[i].flight > 240, `leg {i} is named long but is not`)
		end
		t.truthy(Balloon.period() <= 3810, `the loop: {Balloon.period()} s`)
		t.truthy(Balloon.CLIMB_SPEED >= 2 and Balloon.CLIMB_SPEED <= 4)
		t.truthy(Balloon.DESCENT_SPEED >= 2 and Balloon.DESCENT_SPEED <= 4)
	end)

	t.test("every leg: continuous velocity, acceleration and jerk bounded, the yaw eased", function()
		local h = 0.25
		for _, leg in Balloon.legs() do
			local worstA, worstJ, worstYaw = 0, 0, 0
			local prevA: { number }? = nil
			local tt = leg.liftOff - 2
			while tt <= leg.land + 2 do
				-- second differences of the position (the sway turns the basket, it does not move it)
				local x0, y0, z0 = pos(1, tt - h)
				local x1, y1, z1 = pos(1, tt)
				local x2, y2, z2 = pos(1, tt + h)
				local a = {
					(x2 - 2 * x1 + x0) / (h * h),
					(y2 - 2 * y1 + y0) / (h * h),
					(z2 - 2 * z1 + z0) / (h * h),
				}
				local am = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2)
				worstA = math.max(worstA, am)
				if prevA then
					local pa = prevA :: { number }
					local j = math.sqrt((a[1] - pa[1]) ^ 2 + (a[2] - pa[2]) ^ 2 + (a[3] - pa[3]) ^ 2) / h
					worstJ = math.max(worstJ, j)
				end
				prevA = a
				local _, _, _, ya = Balloon.pose(1, tt)
				local _, _, _, yb = Balloon.pose(1, tt + h)
				local dy = (yb - ya + math.pi) % (2 * math.pi) - math.pi
				worstYaw = math.max(worstYaw, math.abs(dy) / h)
				tt += h
			end
			t.truthy(worstA <= A_MAX)
			t.truthy(worstJ <= J_MAX)
			t.truthy(worstYaw <= YAW_RATE_MAX)
		end
	end)

	t.test("the sway is small and slow, and nothing on the pad", function()
		t.truthy(Balloon.SWAY <= math.rad(2))
		for _, p in Balloon.SWAY_PERIODS do
			t.truthy(p >= 6)
		end
		local leg = Balloon.legs()[3]
		local worst = 0
		for k = 0, 400 do
			local _, _, _, _, pitch, roll = Balloon.pose(1, leg.liftOff + k * leg.flight / 400)
			worst = math.max(worst, math.abs(pitch), math.abs(roll))
		end
		t.truthy(worst <= Balloon.SWAY + 1e-9)
		local _, _, _, _, p0, r0 = Balloon.pose(1, leg.land + 0.01)
		t.eq(p0, 0)
		t.eq(r0, 0)
	end)

	t.test("the sway comes in by height over the pad near it, even between pads far apart in height", function()
		-- (the review's V9: over the higher of two pads the balloon rose 100 studs off Estates Lawn and came down 100
		-- onto West Meadow rigid). On every leg: wherever the basket stands more than SWAY_RISE + 1 over the pad it is
		-- nearer (plan), it is free (airborne near 1); airborne is 0 on both pads and never jumps.
		local st = Balloon.stations()
		for i, leg in Balloon.legs() do
			local a, c = st[leg.from], st[leg.to]
			local rigid, prev, worstStep = 0, nil :: number?, 0
			local tau = 0
			while tau <= leg.flight do
				local tt = leg.liftOff + tau
				local x, y, z = Balloon.pose(1, tt)
				local da = (x - a.x) ^ 2 + (z - a.z) ^ 2
				local dc = (x - c.x) ^ 2 + (z - c.z) ^ 2
				local near = if da < dc then a else c
				local k = Balloon.airborne(1, tt)
				if y - near.y - Balloon.SKIDS > Balloon.SWAY_RISE + 1 and k < 0.95 then
					rigid += 0.1
				end
				if prev then
					worstStep = math.max(worstStep, math.abs(k - (prev :: number)))
				end
				prev = k
				tau += 0.1
			end
			t.eq(rigid, 0, `leg {i}: seconds rigid high over the nearer pad`)
			t.truthy(worstStep < 0.03, `leg {i}: airborne steps {worstStep}`)
			t.eq(Balloon.airborne(1, leg.liftOff), 0)
			t.eq(Balloon.airborne(1, leg.land), 0)
		end
	end)

	t.test("two balloons half a loop apart: never landed at one station, never on one leg, always apart", function()
		t.eq(Balloon.BALLOONS, 2)
		local P = Balloon.period()
		local worst = math.huge
		local tt = 0
		while tt < P do
			local x1, y1, z1 = pos(1, tt)
			local x2, y2, z2 = pos(2, tt)
			-- balloon 2 is balloon 1 half a loop on
			local xh, yh, zh = pos(1, tt + P / 2)
			t.near(x2, xh, 1e-6)
			t.near(y2, yh, 1e-6)
			t.near(z2, zh, 1e-6)
			worst = math.min(worst, math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2 + (z1 - z2) ^ 2))
			local _, l1 = Balloon.phase(1, tt)
			local _, l2 = Balloon.phase(2, tt)
			t.truthy(l1 ~= l2)
			local s1, s2 = Balloon.stationAt(1, tt), Balloon.stationAt(2, tt)
			t.truthy(s1 == nil or s1 ~= s2)
			tt += 1
		end
		t.truthy(worst >= SEPARATION)
		-- (a station's dwell is far shorter than half a loop, so the other is always elsewhere)
		t.truthy(Balloon.DWELL < P / 2)
	end)

	t.test("landedAt and nextBalloon: the sooner of the two, 0 while one is landed", function()
		local legs = Balloon.legs()
		for i = 1, #Balloon.STATIONS do
			local arrive = legs[i].start
			-- balloon 1 lands here at loop time `arrive`
			t.eq(Balloon.landedAt(i, arrive + 10), 1)
			local b, s = Balloon.nextBalloon(i, arrive + 10)
			t.eq(b, 1)
			t.eq(s, 0)
			-- just after it lifts off, the next one here is balloon 2, half a loop less the dwell away... or less
			local after = arrive + Balloon.DWELL + 1
			local nb, wait = Balloon.nextBalloon(i, after)
			t.eq(Balloon.landedAt(i, after), nil)
			t.eq(nb, 2)
			t.near(wait, Balloon.period() / 2 - Balloon.DWELL - 1, 1e-6)
			-- and it counts down
			local _, wait2 = Balloon.nextBalloon(i, after + 30)
			t.near(wait - wait2, 30, 1e-6)
			t.eq(Balloon.landedAt(i, after + wait + 1), 2)
		end
	end)

	t.test("ride, toLiftOff and toLanding agree with the legs", function()
		local leg = Balloon.legs()[2]
		local from, to, liftT, landT = Balloon.ride(1, leg.start + 100)
		t.eq(from, 2)
		t.eq(to, 3)
		t.near(liftT, leg.liftOff, 1e-6)
		t.near(landT, leg.land, 1e-6)
		t.near(Balloon.toLiftOff(1, leg.start + 100) :: number, 200, 1e-6)
		t.eq(Balloon.toLanding(1, leg.start + 100), nil)
		t.near(Balloon.toLanding(1, leg.liftOff + 10) :: number, leg.flight - 10, 1e-6)
		t.eq(Balloon.toLiftOff(1, leg.liftOff + 10), nil)
		-- a later loop: the same, shifted by the period
		local P = Balloon.period()
		local f2, _, l2 = Balloon.ride(1, leg.start + 100 + 3 * P)
		t.eq(f2, 2)
		t.near(l2, leg.liftOff + 3 * P, 1e-6)
	end)

	t.test("the exports for the far scenery: CRUISE_MIN, CRUISE_MAX, groundTrack, legWaypoints", function()
		local lo, hi = math.huge, -math.huge
		for _, leg in Balloon.legs() do
			lo, hi = math.min(lo, leg.cruiseY), math.max(hi, leg.cruiseY)
		end
		t.eq(Balloon.CRUISE_MIN, lo)
		t.eq(Balloon.CRUISE_MAX, hi)
		local track = Balloon.groundTrack()
		t.eq(#track, 7)
		for i, leg in track do
			local a, b = Balloon.STATIONS[i], Balloon.STATIONS[i % 7 + 1]
			t.eq(leg.from, a.id)
			t.eq(leg.to, b.id)
			local pts = leg.points
			t.near(pts[1][1], a.x, 1e-6)
			t.near(pts[1][2], a.z, 1e-6)
			t.near(pts[#pts][1], b.x, 1e-6)
			t.near(pts[#pts][2], b.z, 1e-6)
			for k = 2, #pts do
				local d = math.sqrt((pts[k][1] - pts[k - 1][1]) ^ 2 + (pts[k][2] - pts[k - 1][2]) ^ 2)
				t.truthy(d <= Balloon.TRACK_STEP * 1.1)
			end
			-- the balloon really flies over its waypoints (mid-flight, at cruise)
			local l = Balloon.legs()[i]
			local mid = l.liftOff + l.driftAt + l.driftT / 2
			local x, _, z = Balloon.pose(1, mid)
			local best = math.huge
			for _, p in pts do
				best = math.min(best, math.sqrt((p[1] - x) ^ 2 + (p[2] - z) ^ 2))
			end
			t.truthy(best <= Balloon.TRACK_STEP)
		end
	end)

	t.test("the Ride attribute names the balloon and never reads as a sky lift seat", function()
		t.eq(Balloon.rideTag(2, 3), "balloon2/3")
		local b, k = Balloon.parseRide("balloon2/3")
		t.eq(b, 2)
		t.eq(k, 3)
		t.eq((Balloon.parseRide("2/3")), nil)
		t.eq((Balloon.parseRide("balloon3/1")), nil)
		t.eq((Balloon.parseRide("balloon1/5")), nil)
		t.eq(string.match("balloon1/2", "^(%d+)/(%d+)$"), nil) -- (Client/Rides/SkyLiftView.parseRide's pattern)
		t.eq(Balloon.isBalloonRide("balloon1/2"), true)
		t.eq(Balloon.isBalloonRide("3/2"), false)
		t.eq(Balloon.isBalloonRide(nil), false)
	end)

	t.test("the burner burns climbing and now and then at cruise; on the pad only to heat for lift-off", function()
		for _, leg in Balloon.legs() do
			local burnsClimbing, burnsCruising = false, false
			local tt = leg.start
			while tt < leg.land do
				local phase = Balloon.phase(1, tt)
				local on = Balloon.burning(1, tt)
				local tau = tt - leg.liftOff
				if phase == "landed" and tau < -Balloon.BURN_PRE then
					t.eq(on, false)
				elseif phase == "descend" and tau > leg.flight - Balloon.DESCENT_QUIET then
					t.eq(on, false)
				elseif phase == "climb" and on then
					burnsClimbing = true
				elseif phase == "cruise" and on then
					burnsCruising = true
				end
				tt += 0.5
			end
			t.truthy(burnsClimbing)
			t.truthy(burnsCruising)
			-- the bursts are in order and apart (a release before the next attack)
			local list = Balloon.burnsOf(leg)
			for i = 2, #list do
				t.truthy(list[i][1] - list[i - 1][2] >= Balloon.BURN_RELEASE)
			end
		end
	end)

	t.test("the stations' furniture: set-down spots apart on the pad, the attendant on the rim", function()
		for i, s in Balloon.STATIONS do
			local spots = {}
			for k = 1, Balloon.SEATS do
				local x, y, z = Balloon.setDownSpot(i, k)
				t.near(y, s.y, 1e-9)
				local r = math.sqrt((x - s.x) ^ 2 + (z - s.z) ^ 2)
				t.truthy(r <= Balloon.PAD_RADIUS - 2 and r > Balloon.BASKET_RADIUS + 2)
				for _, o in spots do
					t.truthy(math.sqrt((o[1] - x) ^ 2 + (o[2] - z) ^ 2) >= 2.5)
				end
				table.insert(spots, { x, z })
			end
			local ax, _, az = Balloon.attendantSpot(i)
			local r = math.sqrt((ax - s.x) ^ 2 + (az - s.z) ^ 2)
			t.truthy(r <= Balloon.PAD_RADIUS and r > Balloon.BASKET_RADIUS + 4)
		end
	end)

	t.test("ahead: points further along the flight at the distances asked; the landing pad past touchdown", function()
		for i, leg in Balloon.legs() do
			for _, tau in { 5, leg.flight * 0.3, leg.flight * 0.6, leg.flight - 30, leg.flight - 2 } do
				local t0 = leg.liftOff + tau
				local x0, _, z0 = Balloon.pose(1, t0)
				local pts = Balloon.ahead(1, t0, { 600, 900 })
				t.eq(#pts, 2)
				local s = Balloon.STATIONS[leg.to]
				local prev = 0
				for k, p in pts do
					local d = math.sqrt((p[1] - x0) ^ 2 + (p[3] - z0) ^ 2)
					local atPad = math.abs(p[1] - s.x) < 1 and math.abs(p[3] - s.z) < 1
					t.truthy(
						(d >= ({ 600, 900 })[k] and d < ({ 600, 900 })[k] + 20) or atPad,
						`leg {i} tau {tau}: point {k} at {d}`
					)
					t.truthy(d >= prev - 1e-6, "in order")
					prev = d
				end
			end
		end
	end)
end
