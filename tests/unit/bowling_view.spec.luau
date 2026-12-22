--!strict
-- The bowling point of view (D57, owner: "work on the ... bowling point of view"), through Minigames/Bowling/Shots
-- with the alley's real measures (Attractions/AlleyLayout, tools/bake/alley/Lanes: the score monitor over each
-- foul line, the masking unit) and a bowler's body as boxes (an ordinary R15 of 5.3 studs and a tall one of 6):
--   * aiming, from every lane and stand: the foul line mark, the target arrow and every pin are in view, over the
--     bowler's head and shoulders, on a landscape screen, a phone held sideways and a phone held upright;
--   * the throw, for fast, slow, hooked and gutter balls: the ride starts exactly where the aiming camera stood,
--     goes smoothly (no lurch in speed or turn), keeps the ball in view, never comes near the bowler's body, the
--     monitor, the masking unit, the ceiling, the floor or a neighbour's lane, and comes to rest on the pins just
--     after the ball arrives (no cut);
--   * a tall screen gets a wider view so the lane is as wide across; a landscape one is as designed.
local AlleyLayout = require("@shared/Attractions/AlleyLayout")
local Approach = require("@shared/Minigames/Bowling/Approach")
local BallPath = require("@shared/Minigames/Bowling/BallPath")
local PinModel = require("@shared/Minigames/Bowling/PinModel")
local RollScript = require("@shared/Minigames/Bowling/RollScript")
local Shots = require("@shared/Minigames/Bowling/Shots")

type V = { x: number, y: number, d: number }
type Box = { x0: number, x1: number, y0: number, y1: number, d0: number, d1: number, what: string }

local SCREENS = { { "16:9", 16 / 9 }, { "a phone sideways", 19.5 / 9 }, { "a phone upright", 9 / 19.5 } }

-- BowlingClient.bodyX (client code): the ball in the right hand on the line, the body clear of the ball return.
local function bodyX(lane: number, offset: number): number
	local x = AlleyLayout.laneX(lane) + offset * (AlleyLayout.LANE_W / 2 - 0.5) - 0.35
	local px = AlleyLayout.pairX(AlleyLayout.pairOf(lane))
	local clear = AlleyLayout.HOOD_W / 2 + 1.05
	if math.abs(x - px) < clear then
		x = px + (if AlleyLayout.sideOf(lane) < 0 then -clear else clear)
	end
	return x - AlleyLayout.laneX(lane)
end

-- A bowler's body at (x, d): head, and torso with the arms at its sides; scale 1 is 5.3 studs tall.
local function body(x: number, d: number, scale: number, reach: number): { Box }
	return {
		{ what = "head", x0 = x - 0.6, x1 = x + 0.6, y0 = 4.0 * scale, y1 = 5.3 * scale, d0 = d - 0.6, d1 = d + 0.6 },
		{
			what = "shoulders",
			x0 = x - 2,
			x1 = x + 2,
			y0 = 1.9 * scale,
			y1 = 4.6 * scale,
			d0 = d - 0.6,
			d1 = d + reach,
		},
	}
end

-- The score monitor over the foul line (tools/bake/alley/Lanes scoreboards: 5.4 x 3.1 at y 9.6, d -3.5, tilted).
local MONITOR: Box = { what = "score monitor", x0 = -2.75, x1 = 2.75, y0 = 8.0, y1 = 11.2, d0 = -3.95, d1 = -3.0 }

-- Does the segment a-b pass through box b (slab test)?
local function hits(a: V, b: V, box: Box): boolean
	local t0, t1 = 0, 1
	for _, ax in { { a.x, b.x, box.x0, box.x1 }, { a.y, b.y, box.y0, box.y1 }, { a.d, b.d, box.d0, box.d1 } } do
		local p, q, lo, hi = ax[1], ax[2], ax[3], ax[4]
		local dv = q - p
		if math.abs(dv) < 1e-9 then
			if p < lo or p > hi then
				return false
			end
		else
			local u0, u1 = (lo - p) / dv, (hi - p) / dv
			if u0 > u1 then
				u0, u1 = u1, u0
			end
			t0, t1 = math.max(t0, u0), math.min(t1, u1)
			if t0 > t1 then
				return false
			end
		end
	end
	return true
end

-- How far point p is outside box (0 inside).
local function outside(p: V, box: Box): number
	local dx = math.max(box.x0 - p.x, 0, p.x - box.x1)
	local dy = math.max(box.y0 - p.y, 0, p.y - box.y1)
	local dd = math.max(box.d0 - p.d, 0, p.d - box.d1)
	return math.sqrt(dx * dx + dy * dy + dd * dd)
end

local function eyeOf(s: Shots.Shot): V
	return { x = s.ex, y = s.ey, d = s.ed }
end

local function unit(x: number, y: number, d: number): (number, number, number)
	local m = math.sqrt(x * x + y * y + d * d)
	return x / m, y / m, d / m
end

-- Where p is on the screen of shot s with aspect: the horizontal and vertical angles from the middle, as shares
-- of the half field of view (inside the picture while both are under 1).
local function onScreen(s: Shots.Shot, aspect: number, p: V): (number, number)
	local fx, fy, fd = unit(s.lx - s.ex, s.ly - s.ey, s.ld - s.ed)
	-- right = forward x up; (x, y, d) is right-handed with d down the lane and x to the right: right = (fd, 0, -fx)
	local rx, rd = unit(fd, 0, -fx)
	local ux, uy, ud = fy * rd, fd * rx - fx * rd, -fy * rx -- up = forward x right
	local vx, vy, vd = p.x - s.ex, p.y - s.ey, p.d - s.ed
	local z = vx * fx + vy * fy + vd * fd
	if z <= 0 then
		return math.huge, math.huge
	end
	local h, v = (vx * rx + vd * rd) / z, (vx * ux + vy * uy + vd * ud) / z
	local vfov = math.rad(Shots.fovFor(s.fov, aspect))
	local tv = math.tan(vfov / 2)
	return math.abs(h) / (tv * aspect), math.abs(v) / tv
end

local function pins(): { V }
	local out = {}
	for n = 1, 10 do
		local x, d = AlleyLayout.pinLocal(1, n)
		x -= AlleyLayout.laneX(1)
		table.insert(out, { x = x, y = AlleyLayout.PIN_H, d = d })
		table.insert(out, { x = x, y = AlleyLayout.PIN_H * 0.5, d = d })
	end
	return out
end

local THROWS: { { any } } = {
	{ { offset = 0.165, angle = 0, power = 0.7, spin = 0 }, 3, "pocket" },
	{ { offset = 0, angle = 0, power = 0.7, spin = 0 }, 2, "dead centre" },
	{ { offset = 1, angle = 0.1, power = 0.7, spin = 0 }, 1, "gutter right" },
	{ { offset = -1, angle = -0.1, power = 0, spin = 0 }, 1, "slow gutter left" },
	{ { offset = 0.6, angle = 0.012, power = 1, spin = -1 }, 5, "fast hook" },
	{ { offset = -0.9, angle = 0.03, power = 0.1, spin = 1 }, 6, "slow hook" },
	{ { offset = 1, angle = -0.02, power = 1, spin = -1 }, 7, "fast hook from the right edge" },
}

return function(t)
	t.test("aiming: the foul line mark, the arrow and every pin in view over the bowler, on every screen", function()
		local rack = pins()
		local worst = 0
		for lane = 1, AlleyLayout.LANES do
			for k = -4, 4 do
				local offset = k / 4
				for _, target in { -1.5, 0, 1.5 } do
					local rx = BallPath.releaseX(offset)
					local angle = math.atan((target - rx) / (AlleyLayout.ARROWS_D - BallPath.RELEASE_D))
					local bx = bodyX(lane, offset)
					local s = Shots.aim(offset, angle, bx)
					local what = `lane {lane} stand {offset} target {target}`
					local eye = eyeOf(s)
					t.truthy(math.abs(s.ex) <= Shots.EDGE, `{what}: over its own lane ({s.ex})`)
					t.truthy(
						s.ed >= AlleyLayout.APPROACH_D and s.ed < AlleyLayout.FOUL_D - 5,
						`{what}: on the approach`
					)
					for _, m in body(bx, Approach.START_D, 1, 0.6) do
						t.truthy(outside(eye, m) > 1, `{what}: clear of the bowler's {m.what}`)
					end
					t.truthy(outside(eye, MONITOR) > 1, `{what}: clear of the monitor`)
					local mark = { x = rx, y = 0, d = -0.25 }
					local arrow = { x = target, y = 0, d = AlleyLayout.arrowsD(target) }
					local seen: { { any } } = { { "the foul line mark", mark, 1 }, { "the arrow", arrow, 1.13 } }
					for i, p in rack do
						table.insert(seen, { `pin point {i}`, p, 1.13 })
					end
					for _, sp in seen do
						local name, p, scale = sp[1], sp[2], sp[3]
						-- an ordinary bowler never hides it; a six-stud one never hides the arrow or a pin
						for _, m in body(bx, Approach.START_D, scale, 0.6) do
							t.truthy(not hits(eye, p, m), `{what}: {name} behind the bowler's {m.what} (x{scale})`)
						end
						t.truthy(not hits(eye, p, MONITOR), `{what}: {name} behind the monitor`)
						for _, sc in SCREENS do
							local h, v = onScreen(s, sc[2], p)
							worst = math.max(worst, h, v)
							t.truthy(h < 0.92 and v < 0.92, `{what}: {name} on {sc[1]} ({h}, {v})`)
						end
					end
				end
			end
		end
		print(`      the furthest out a mark or pin is drawn: {string.format("%.2f", worst)} of the half view`)
		-- between balls: the same place, looking at the deck
		local a, b = Shots.aim(0.3, 0.01, 0.1), Shots.between(0.3, 0.01, 0.1)
		t.truthy(a.ex == b.ex and a.ey == b.ey and a.ed == b.ed and b.ld > 45 and b.phase == "between")
	end)

	t.test(
		"the throw: from the aiming place, smoothly behind the ball, clear of the bowler and the room, at rest on the pins",
		function()
			local worstStep, worstJerk, worstTurn, worstTurnJerk = 0, 0, 0, 0
			for _, th in THROWS do
				local params, seed, name = th[1], th[2], th[3]
				local s = RollScript.build(params, PinModel.fullRack(), seed)
				for _, lane in { 1, 2, 9, 18 } do
					local bx = bodyX(lane, params.offset)
					local from = Shots.aim(params.offset, params.angle, bx)
					local what = `{name} on lane {lane}`
					local first = Shots.roll(s, 0, from)
					t.truthy(
						math.abs(first.ex - from.ex) + math.abs(first.ey - from.ey) + math.abs(first.ed - from.ed)
							< 1e-9,
						`{what}: the ride starts where the aiming camera stands`
					)
					t.truthy(
						math.abs(first.lx - from.lx) + math.abs(first.ly - from.ly) + math.abs(first.ld - from.ld)
							< 1e-9,
						`{what}: and looks where it looked`
					)
					local bowler = body(bx, Approach.SLIDE_D, 1.13, 2.0)
					local speed = BallPath.speedOf(params.power)
					local settled, done = Shots.settleTime(s), Shots.doneTime(s)
					local prev, prevStep, prevDir, prevTurn = nil :: V?, nil :: V?, nil :: V?, nil :: number?
					local tt = 0
					while tt <= done + 0.1 do
						local shot = Shots.roll(s, tt, from)
						local eye = eyeOf(shot)
						local at = `{what} at {string.format("%.2f", tt)} s`
						for _, m in bowler do
							t.truthy(outside(eye, m) > 0.6, `{at}: clear of the bowler's {m.what} ({outside(eye, m)})`)
						end
						t.truthy(outside(eye, MONITOR) > 0.5, `{at}: clear of the monitor`)
						t.truthy(math.abs(shot.ex) <= Shots.EDGE, `{at}: over its own lane`)
						t.truthy(
							shot.ey >= 1.5 and shot.ey <= AlleyLayout.CEILING_Y - 1,
							`{at}: off the floor and ceiling`
						)
						t.truthy(shot.ed < AlleyLayout.MACHINE_D0 - 2, `{at}: short of the masking unit`)
						t.truthy(
							shot.ey < AlleyLayout.MASK_BOTTOM or shot.ed < AlleyLayout.MACHINE_D0 - 12,
							`{at}: under the masking unit near the pins`
						)
						if shot.phase == "follow" and tt < s.tImpact - Shots.SETTLE then
							local bxx, by, bd = RollScript.ball(s, tt)
							if bxx and bd > 2 then
								for _, sc in SCREENS do
									local h, v = onScreen(shot, sc[2], { x = bxx, y = by, d = bd })
									t.truthy(h < 0.9 and v < 0.9, `{at}: the ball on {sc[1]} ({h}, {v})`)
								end
							end
						elseif shot.phase ~= "follow" or tt >= s.tImpact then
							for _, sc in SCREENS do
								local h, v = onScreen(shot, sc[2], { x = 0, y = 0.7, d = AlleyLayout.HEAD_D })
								t.truthy(h < 0.85 and v < 0.85, `{at}: the head pin on {sc[1]} ({h}, {v})`)
							end
						end
						-- smooth: the eye's step a frame, the change in it, the turn of the view and its change
						local dx, dy, dd = unit(shot.lx - shot.ex, shot.ly - shot.ey, shot.ld - shot.ed)
						local dir = { x = dx, y = dy, d = dd }
						if prev and shot.phase ~= "done" then
							local step = { x = eye.x - prev.x, y = eye.y - prev.y, d = eye.d - prev.d }
							local len = math.sqrt(step.x ^ 2 + step.y ^ 2 + step.d ^ 2)
							worstStep = math.max(worstStep, len / (speed / 60))
							t.truthy(len <= speed / 60 * 2 + 0.02, `{at}: a step of {len}`)
							if prevStep then
								local j = math.sqrt(
									(step.x - prevStep.x) ^ 2 + (step.y - prevStep.y) ^ 2 + (step.d - prevStep.d) ^ 2
								)
								worstJerk = math.max(worstJerk, j)
								-- (taking up a fast ball's pace, about 200 studs/s/s, smoothed again by the camera's glide)
								t.truthy(j < 0.07, `{at}: a lurch of {j} studs a frame`)
							end
							prevStep = step
							if prevDir then
								local turn =
									math.acos(math.clamp(dx * prevDir.x + dy * prevDir.y + dd * prevDir.d, -1, 1))
								worstTurn = math.max(worstTurn, turn)
								t.truthy(turn < 0.02, `{at}: a turn of {turn} rad a frame`)
								if prevTurn then
									worstTurnJerk = math.max(worstTurnJerk, math.abs(turn - prevTurn))
								end
								prevTurn = turn
							end
						end
						if tt >= settled + 1 / 30 and shot.phase == "pins" and prev then
							t.truthy(eye.x == prev.x and eye.d == prev.d and eye.y == prev.y, `{at}: at rest`)
						end
						prev, prevDir = eye, dir
						tt += 1 / 60
					end
					-- at rest on the pins just after the ball gets there, without a cut
					local before = Shots.roll(s, settled - 1 / 60, from)
					local after = Shots.roll(s, settled, from)
					local gap =
						math.sqrt((before.ex - after.ex) ^ 2 + (before.ey - after.ey) ^ 2 + (before.ed - after.ed) ^ 2)
					t.truthy(
						before.phase == "follow" and after.phase == "pins" and gap < 0.01,
						`{what}: settles ({gap})`
					)
				end
			end
			print(
				string.format(
					"      at worst a frame: the eye %.2f x the ball's pace, a lurch of %.3f studs, a turn of %.4f rad (its change %.4f)",
					worstStep,
					worstJerk,
					worstTurn,
					worstTurnJerk
				)
			)
			-- a pinfall with no ball (a developer's test roll): the pin shot from the start
			local fake = RollScript.fake(PinModel.fullRack(), 5)
			t.eq(Shots.roll(fake, 0).phase, "pins")
			t.eq(Shots.roll(fake, Shots.doneTime(fake)).phase, "done")
		end
	)

	t.test("a phone held upright sees the lane as wide across; a landscape screen is as designed", function()
		for _, fov in { Shots.FOV.aim, Shots.FOV.follow, Shots.FOV.pins } do
			t.eq(Shots.fovFor(fov, 16 / 9), fov)
			t.eq(Shots.fovFor(fov, 19.5 / 9), fov)
			for _, aspect in { 9 / 16, 9 / 19.5, 3 / 4 } do
				local v = Shots.fovFor(fov, aspect)
				local h = 2 * math.deg(math.atan(math.tan(math.rad(v / 2)) * aspect))
				t.truthy(v >= fov and v <= Shots.MAX_FOV, `{fov} at {aspect}: {v}`)
				t.truthy(h >= Shots.MIN_HFOV - 1e-6 or v == Shots.MAX_FOV, `{fov} at {aspect}: {h} across`)
			end
		end
		t.eq(Shots.fovFor(50, 0.01), Shots.MAX_FOV)
	end)
end
