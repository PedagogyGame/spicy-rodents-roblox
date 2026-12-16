--!strict
-- Shared/Rides/BalloonRig (BRIEF_ADDENDUM D48 third amendment: "the ropes and animation of the balloon mechanics and
-- combustion"): the wires always on the mouth's hem (never a gap, never a stretch), the envelope's slow sway and
-- breathing with the basket a late pendulum under it and nothing jerky, a soft touchdown that settles and a gentle
-- lift-off, the burner's bursts (more at lift-off, holding height at cruise, none in the last seconds coming down,
-- none on the pad but to heat for lift-off), the flame and the light following them, the rider's eye over the rim,
-- and the rig's measures agreeing with the art (data/art/balloon.json).
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Balloon = require("@shared/Rides/Balloon")
local BalloonRig = require("@shared/Rides/BalloonRig")

local STEP = 0.5
local TILT_RATE = math.rad(1) -- rad/s: the most any part of it turns
local TILT_ACCEL = math.rad(1) -- rad/s^2
local EYE = 4.7 -- tools/bake/balloon/Bake.EYE: a standing rider's eye over the basket floor

local function piece(name: string): any
	local doc = serde.decode("json", fs.readFile("data/art/balloon.json"))
	for _, p in doc.balloon.pieces do
		if p.name == name then
			return p
		end
	end
	return nil
end

local function dist(a: { number }, b: { number }): number
	return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

-- every sample of balloon 1 over a whole loop
local function eachSample(fn: (t: number, leg: any, tau: number) -> ())
	for _, leg in Balloon.legs() do
		local tt = leg.start
		while tt < leg.land do
			fn(tt, leg, tt - leg.liftOff)
			tt += STEP
		end
	end
end

return function(t)
	t.test("the rig agrees with the art: the wires' ends, the mouth and the flame's foot", function()
		local cables = piece("cables")
		t.truthy(cables ~= nil)
		local cx, cy, cz = cables.pos[1], cables.pos[2], cables.pos[3]
		local hx, hy, hz = cables.size[1] / 2 + 0.1, cables.size[2] / 2 + 0.1, cables.size[3] / 2 + 0.1
		local wires = BalloonRig.cablesRest()
		t.eq(#wires, 16)
		for _, w in wires do
			for _, p in { w.bottom, w.top } do
				t.truthy(math.abs(p[1] - cx) <= hx and math.abs(p[2] - cy) <= hy and math.abs(p[3] - cz) <= hz)
			end
			-- each top on the mouth's hem, each foot on a corner of the load frame
			t.near(math.sqrt(w.top[1] ^ 2 + w.top[3] ^ 2), BalloonRig.MOUTH_R, 1e-9)
			t.near(math.abs(w.bottom[1]), BalloonRig.FRAME_H, 1e-9)
		end
		-- the mouth: the skirt's top, under the envelope's skin
		local env = piece("envelope")
		t.truthy(math.abs((env.pos[2] - env.size[2] / 2) - BalloonRig.MOUTH[2]) < 0.3)
		local flame = piece("flame")
		t.near(flame.pos[2] - flame.size[2] / 2, BalloonRig.FLAME_FOOT, 0.1)
		t.near(BalloonRig.FLAME_FOOT, Balloon.sockets().burner[2], 0.15)
	end)

	t.test("the groups: the envelope's skins breathe, the skirt sways with them, the rest rides the basket", function()
		t.eq(select(1, BalloonRig.groupOf("envelope", "envelope")), "envelope")
		t.eq(select(2, BalloonRig.groupOf("x", "envelope_inner")), true)
		t.eq(select(2, BalloonRig.groupOf("x", "skirt")), false)
		t.eq(select(1, BalloonRig.groupOf("x", "skirt")), "envelope")
		t.eq(select(1, BalloonRig.groupOf("Gore3")), "envelope")
		for _, name in { "cables", "burner", "basket", "rim", "tanks", "sandbags", "flame" } do
			t.eq(select(1, BalloonRig.groupOf("x", name)), "basket")
		end
		-- the bake's attributes win
		t.eq(select(1, BalloonRig.groupOf("Gore3", nil, "basket")), "basket")
	end)

	t.test("the wires stay on the mouth's hem all round the loop: no gap, no stretch", function()
		local worstGap, worstStretch = 0, 0
		local rest = BalloonRig.cablesRest()
		eachSample(function(tt)
			local f = BalloonRig.frames(1, tt)
			local now = BalloonRig.cables(1, tt)
			for i, w in rest do
				-- the art's wire is rigid with the basket: where its top is against where the hem is
				local x, y, z = BalloonRig.point(f.basket, w.top[1], w.top[2], w.top[3])
				worstGap = math.max(worstGap, dist({ x, y, z }, now[i].top))
				local L0 = dist(w.bottom, w.top)
				worstStretch = math.max(worstStretch, math.abs(dist(now[i].bottom, now[i].top) - L0))
			end
		end)
		t.truthy(worstGap <= BalloonRig.CABLE_SLACK)
		t.truthy(worstStretch <= BalloonRig.CABLE_SLACK)
		-- but they do move with the sway (the envelope is not glued to the basket)
		t.truthy(worstGap > 0.005)
	end)

	t.test("nothing jerky: every tilt slow and smooth; the basket swings late under the envelope", function()
		local h = 0.1
		local worstRate, worstAccel = 0, 0
		eachSample(function(tt)
			local a = { BalloonRig.tilts(1, tt - h) }
			local b = { BalloonRig.tilts(1, tt) }
			local c = { BalloonRig.tilts(1, tt + h) }
			for i = 1, 6 do
				worstRate = math.max(worstRate, math.abs(c[i] - a[i]) / (2 * h))
				worstAccel = math.max(worstAccel, math.abs(c[i] - 2 * b[i] + a[i]) / (h * h))
			end
		end)
		t.truthy(worstRate <= TILT_RATE)
		t.truthy(worstAccel <= TILT_ACCEL)
		-- in flight, the basket's tilt is the envelope's LAG seconds before
		local leg = Balloon.legs()[2]
		local mid = leg.liftOff + leg.flight / 2
		for k = 0, 20 do
			local tt = mid + k
			local _, _, bp, br = BalloonRig.tilts(1, tt)
			local ep, er = BalloonRig.tilts(1, tt - BalloonRig.LAG)
			t.near(bp, ep, 1e-6)
			t.near(br, er, 1e-6)
		end
	end)

	t.test("the envelope breathes in the air only, a few thousandths of its width, slowly", function()
		local seenBreath = 0
		eachSample(function(tt, _, tau)
			local sx, sy = BalloonRig.breath(1, tt)
			t.truthy(math.abs(sx - 1) <= BalloonRig.BREATH + 1e-12)
			t.near(sy - 1, (sx - 1) / 2, 1e-12)
			if tau < 0 then
				t.eq(sx, 1)
			end
			seenBreath = math.max(seenBreath, math.abs(sx - 1))
		end)
		t.truthy(seenBreath > BalloonRig.BREATH / 2)
		t.truthy(BalloonRig.BREATH_PERIOD >= 8)
	end)

	t.test("touchdown settles softly and lift-off is gentle: small nods, nothing at either moment", function()
		for _, leg in Balloon.legs() do
			-- at touchdown, at lift-off: everything upright and still
			for _, tt in { leg.start, leg.liftOff } do
				local ep, er, bp, br, sp, sr = BalloonRig.tilts(1, tt)
				for _, a in { ep, er, bp, br, sp, sr } do
					t.truthy(math.abs(a) < math.rad(0.05))
				end
			end
			-- the settle: a nod under a degree, gone by SETTLE.done; the basket stands on the pad
			local most = 0
			local u = 0
			while u < BalloonRig.SETTLE.done + 2 do
				local _, _, bp, br, sp, sr = BalloonRig.tilts(1, leg.start + u)
				t.eq(bp, 0)
				t.eq(br, 0)
				most = math.max(most, math.abs(sp), math.abs(sr))
				if u >= BalloonRig.SETTLE.done then
					t.eq(sp, 0)
					t.eq(sr, 0)
				end
				u += 0.1
			end
			t.truthy(most > math.rad(0.3) and most <= math.rad(1))
			-- well into the dwell the basket floor is the pad's (SKIDS over its top), upright
			local s = Balloon.stations()[leg.from]
			local f = BalloonRig.frames(1, leg.start + 60)
			t.near(f.basket[2], s.y + Balloon.SKIDS, 1e-9)
			t.near(f.basket[8], 1, 1e-12)
		end
	end)

	t.test("the burner: more at lift-off, bursts climbing and holding height, none in the last seconds down", function()
		for _, leg in Balloon.legs() do
			local liftOn, liftN, climbOn, climbN = 0, 0, 0, 0
			local cruise, landedOn = false, false
			local prev = 0
			local worstStep = 0
			local tt = leg.start
			local dt = 1 / 60
			while tt < leg.land do
				local tau = tt - leg.liftOff
				local on = Balloon.burning(1, tt)
				local level = Balloon.burnLevel(1, tt)
				local fine = tau > -10 and tau < 30
				if fine and tau - dt > -10 then
					worstStep = math.max(worstStep, math.abs(level - prev))
				end
				prev = level
				t.truthy(level >= 0 and level <= 1)
				if tau < -Balloon.BURN_PRE then
					t.eq(on, false)
					t.eq(level, 0)
				elseif tau < 0 then
					landedOn = landedOn or on
				elseif tau < Balloon.BURN_LIFT then
					liftN += 1
					liftOn += if on then 1 else 0
				elseif tau < leg.climbT then
					climbN += 1
					climbOn += if on then 1 else 0
				elseif tau < leg.descentAt then
					cruise = cruise or on
				elseif tau > leg.flight - Balloon.DESCENT_QUIET then
					t.eq(on, false)
					t.truthy(level <= 1e-9 or tau < leg.flight - Balloon.DESCENT_QUIET + Balloon.BURN_RELEASE)
				end
				tt += if fine then dt else 0.25
			end
			t.truthy(landedOn)
			t.truthy(cruise)
			t.truthy(liftOn / liftN >= 0.6)
			t.truthy(climbN == 0 or climbOn / climbN < liftOn / liftN)
			t.truthy(climbOn > 0)
			-- eased in and out (a frame's change at 60 fps, where it was sampled finely)
			t.truthy(worstStep <= 1.5 / Balloon.BURN_ATTACK / 60 * 1.05)
		end
	end)

	t.test("the flame and the light follow the bursts, flickering a little", function()
		local leg = Balloon.legs()[1]
		local seenFull = false
		local tt = leg.liftOff - 10
		while tt < leg.liftOff + 30 do
			local f = BalloonRig.flame(1, tt)
			local light = BalloonRig.light(1, tt)
			local level = Balloon.burnLevel(1, tt)
			t.eq(f.on, level > 0.02)
			t.truthy(light >= 0 and light <= 1)
			if f.on then
				t.truthy(f.length >= 0.5 and f.length <= 1.1)
				t.truthy(f.width >= 0.7 and f.width <= 1.1)
			else
				t.eq(f.transparency, 1)
			end
			if level >= 0.999 then
				seenFull = true
				t.truthy(f.transparency <= BalloonRig.FLAME_SHOWN + 1e-9)
				t.truthy(light >= 0.75)
			end
			if level == 0 then
				-- (between bursts: the pilot lights in the air, nothing on the pad)
				t.near(light, BalloonRig.PILOT_LIGHT * Balloon.airborne(1, tt), 1e-12)
			end
			tt += 1 / 30
		end
		t.truthy(seenFull)
		-- the light reaches the envelope's inside from the flame, and the riders
		t.truthy(BalloonRig.GLOW_RANGE >= 22)
	end)

	t.test("at night the basket is never dark in the air, and the envelope glows from outside in a burst", function()
		-- (the review's V5: the light was off 82% of the time aloft, and the envelope's outer faces never catch it)
		for _, leg in Balloon.legs() do
			local tt = leg.liftOff
			while tt < leg.land do
				local k = Balloon.airborne(1, tt)
				local light = BalloonRig.light(1, tt)
				t.truthy(light >= BalloonRig.PILOT_LIGHT * k - 1e-12)
				if k >= 1 then
					t.truthy(light >= BalloonRig.PILOT_LIGHT - 1e-12)
				end
				tt += 0.5
			end
			-- on the pad between the heating bursts: dark
			t.eq(BalloonRig.light(1, leg.start + 30), 0)
		end
		t.truthy(BalloonRig.PILOT_LIGHT >= 0.08 and BalloonRig.PILOT_LIGHT <= 0.2)
		-- night by Lighting.ClockTime: day at noon and through the morning and afternoon, night at midnight
		t.eq(BalloonRig.night(12), 0)
		t.eq(BalloonRig.night(8), 0)
		t.eq(BalloonRig.night(16.5), 0)
		t.eq(BalloonRig.night(0), 1)
		t.eq(BalloonRig.night(21), 1)
		t.eq(BalloonRig.night(4), 1)
		local prev = BalloonRig.night(0)
		for k = 1, 24 * 60 do
			local v = BalloonRig.night(k / 60)
			t.truthy(math.abs(v - prev) < 0.05, "night jumps")
			prev = v
		end
		-- the glow skin: never drawn by day, faint at night between bursts, about 0.8 in a full burst
		t.eq(BalloonRig.skin(1, 0), 1)
		t.eq(BalloonRig.skin(0, 1), 1)
		t.near(BalloonRig.skin(1, 1), 1 - BalloonRig.SKIN_GLOW, 1e-12)
		t.truthy(BalloonRig.skin(1, 1) >= 0.75 and BalloonRig.skin(1, 1) <= 0.85)
		t.truthy(BalloonRig.skin(BalloonRig.PILOT_LIGHT, 1) > 0.97)
		t.truthy(BalloonRig.SKIN_SCALE > 1 and BalloonRig.SKIN_SCALE < 1.01)
	end)

	t.test(
		"the rider's view: the eye over the rim, the envelope and flame overhead, the pilot in the basket",
		function()
			local basket = piece("basket")
			local rimTop = basket.pos[2] + basket.size[2] / 2 + 0.3 -- the padded rim on the wall's top
			t.truthy(EYE - rimTop >= 0.8)
			for _, r in Balloon.sockets().riders do
				local radial = math.sqrt(r[1] ^ 2 + r[3] ^ 2)
				-- level out over the rim (the rim's inner edge no higher than 10 degrees under the eye's horizon)
				local wall = Balloon.BASKET_RADIUS - radial
				t.truthy(wall > 0.5)
				-- the mouth overhead within an easy look up (under 80 degrees)
				local up = BalloonRig.MOUTH[2] - EYE
				t.truthy(math.deg(math.atan2(up, radial + BalloonRig.MOUTH_R)) < 80)
				-- the pilot apart from every rider
				local p = Balloon.sockets().pilot
				t.truthy(math.sqrt((r[1] - p[1]) ^ 2 + (r[3] - p[3]) ^ 2) >= 1.2)
			end
		end
	)
end
