--!strict
-- ReplicatedStorage.Shared.Minigames.Bowling.Shots
-- The bowling camera's shots as pure numbers (the client turns them into a CFrame).
-- D57 (owner: "work on the bowling point of view"):
--   aim      over the bowler's right shoulder, high enough that the head and shoulders sit low on the left of the
--            screen and the foul line mark, the arrows and the whole rack are all in view over them; it looks at
--            the target arrow along the line of the throw, and it keeps under the score monitor that hangs over
--            the foul line.
--   follow   from the aiming place, one smooth move: it waits for the ball to leave the hand, then rides behind it
--            down the lane, over the bowler (never into the body) and under the score monitor, coming down low as
--            it goes and looking ahead of the ball so the pins stay in view.
--   settle   from SETTLE before the ball reaches the pins it eases to a low three-quarter view of the deck and
--            comes to rest there just after the impact (no cut): "pins", held through the pinfall.
--   done     tells the client to hand the camera back (or show the deck between balls): that is a cut, never a
--            swoop the length of the lane.
-- The shot is timed from the throw itself (RollScript), not from guessed timers, so a slow ball, a fast one and a
-- gutter ball all settle at the right moment. Every eye is inside the room, over its own lane (never over a
-- neighbour's or through a wall, the ceiling, the monitor or the masking unit).
-- fov is the vertical field of view for a landscape screen; fovFor(fov, aspect) widens it on a tall screen (a
-- phone held upright) so the lane never gets narrower than MIN_HFOV across.
-- Lane frame: x across from the lane centre (bowler's right +), d down-lane from the foul line, y up.
-- Pure; Lune-tested (tests/unit/bowling_aim.spec.luau, tests/unit/bowling_view.spec.luau).
-- Interface: aim(offset, angle, bodyX?) -> Shot; between(offset?, angle?, bodyX?) -> Shot (the pinsetter working,
--   your next ball to come); roll(script, t, from?) -> Shot { ex, ey, ed, lx, ly, ld, fov, phase "follow" |
--   "pins" | "done" } (from: the aim shot the throw left from); settleTime(script); doneTime(script);
--   fovFor(fov, aspect) -> fov; eyeHeight(ed) -> y (the follow's height over the lane at ed); constants below

local AlleyLayout = require("../../Attractions/AlleyLayout")
local BallPath = require("./BallPath")
local RollScript = require("./RollScript")

local Shots = {}

Shots.SETTLE = 0.6 -- the settle on the pins starts this long before the ball arrives
Shots.SETTLED = 0.3 -- and is at rest this long after
Shots.HOLD = 1.0 -- how long the pin shot stays after everything has stopped
Shots.SHOULDER = 1.6 -- the aiming eye: this far right of the body's middle (over the shoulder, the ball's side)
Shots.EDGE = AlleyLayout.LANE_W / 2 + AlleyLayout.GUTTER_W - 0.2 -- an eye never goes further out (its own lane)
Shots.AIM_EYE = { y = 8.0, d = -11 } -- over a 6-stud bowler's head, behind the monitor, short of the consoles
Shots.MONITOR = { y = 6.9, d0 = -5, d1 = 1 } -- the height the eye passes over the bowler and under the monitor
Shots.FOLLOW_Y = 3.3 -- riding down the lane (under the masking unit's bottom, MASK_BOTTOM)
Shots.LOW_BY = 15 -- down to FOLLOW_Y by here
Shots.EASE_OUT = 8 -- studs of ball travel over which the eye takes up the ball's pace
Shots.LOOK_AHEAD = 12 -- the follow looks this far ahead of the ball
Shots.PIN_EYE = { x = 1.7, y = 2.5, d = 49.5 } -- low, a little to the right, short of the masking unit
Shots.PIN_LOOK = { x = 0, y = 0.7, d = AlleyLayout.HEAD_D + 1.6 }
Shots.FOV = { aim = 50, follow = 55, pins = 42 }
Shots.MIN_HFOV = 36 -- degrees across, at the least (a phone held upright)
Shots.MAX_FOV = 80

export type Shot = {
	ex: number,
	ey: number,
	ed: number,
	lx: number,
	ly: number,
	ld: number,
	fov: number,
	phase: string,
}

-- smootherstep: no change of pace or of its rate at either end, so blends laid end to end never lurch
local function smooth(x: number): number
	local u = math.clamp(x, 0, 1)
	return u * u * u * (u * (u * 6 - 15) + 10)
end

local function lerp(a: number, b: number, u: number): number
	return a + (b - a) * u
end

-- The body's middle across the lane when nobody says (BowlingClient.bodyX: the ball in the right hand on the line).
local function bodyOf(offset: number): number
	return BallPath.releaseX(offset) - 0.35
end

-- Behind the bowler and over the right shoulder, looking at the target arrow along the line of the throw.
function Shots.aim(offset: number, angle: number, bodyX: number?): Shot
	local rx = BallPath.releaseX(offset)
	local ld = AlleyLayout.ARROWS_D
	return {
		ex = math.clamp((bodyX or bodyOf(offset)) + Shots.SHOULDER, -Shots.EDGE, Shots.EDGE),
		ey = Shots.AIM_EYE.y,
		ed = Shots.AIM_EYE.d,
		lx = math.clamp(rx + math.tan(angle) * (ld - BallPath.RELEASE_D), -AlleyLayout.LANE_W, AlleyLayout.LANE_W),
		ly = 0,
		ld = ld,
		fov = Shots.FOV.aim,
		phase = "aim",
	}
end

-- Between your two balls: the same place, looking at the deck while the pinsetter works.
function Shots.between(offset: number?, angle: number?, bodyX: number?): Shot
	local s = Shots.aim(offset or 0, angle or 0, bodyX)
	s.lx, s.ly, s.ld = 0, 0.4, AlleyLayout.HEAD_D - 6
	s.phase = "between"
	return s
end

function Shots.settleTime(script: RollScript.Script): number
	return math.max(0, script.tImpact + Shots.SETTLED)
end

function Shots.doneTime(script: RollScript.Script): number
	return math.max(script.tEnd, Shots.settleTime(script)) + Shots.HOLD
end

-- The follow's eye height at ed: down from the aiming height to pass over the bowler under the monitor, then
-- low along the lane.
function Shots.eyeHeight(ed: number): number
	local m = Shots.MONITOR
	local y = lerp(Shots.AIM_EYE.y, m.y, smooth((ed - Shots.AIM_EYE.d) / (m.d0 - Shots.AIM_EYE.d)))
	return lerp(y, Shots.FOLLOW_Y, smooth((ed - m.d1) / (Shots.LOW_BY - m.d1)))
end

local function pinShot(phase: string): Shot
	local e, l = Shots.PIN_EYE, Shots.PIN_LOOK
	return { ex = e.x, ey = e.y, ed = e.d, lx = l.x, ly = l.y, ld = l.d, fov = Shots.FOV.pins, phase = phase }
end

-- The ride behind the ball (from the aiming place), the ball at (bx, bd).
local function ride(from: Shot, bx: number, bd: number): Shot
	-- e: how far the ball has gone; the eye waits, takes up the ball's pace over EASE_OUT studs (its pace eased
	-- in by a smoothstep: no lurch at either end), then keeps the ball the same way ahead
	local e = math.max(0, bd - BallPath.RELEASE_D)
	local w = Shots.EASE_OUT
	local u0 = e / w
	local go = if u0 < 1 then w * (u0 ^ 3 - u0 ^ 4 / 2) else e - w / 2
	local ed = from.ed + go
	local u = smooth((ed - from.ed) / (Shots.LOW_BY - from.ed))
	local bxc = math.clamp(bx, -AlleyLayout.LANE_W / 2, AlleyLayout.LANE_W / 2)
	return {
		ex = math.clamp(lerp(from.ex, bxc * 0.6, u), -Shots.EDGE, Shots.EDGE),
		ey = Shots.eyeHeight(ed),
		ed = ed,
		lx = lerp(from.lx, bxc, smooth(e / 8)),
		ly = lerp(from.ly, 0.5, smooth(e / 8)),
		ld = math.max(from.ld, bd + Shots.LOOK_AHEAD),
		fov = lerp(from.fov, Shots.FOV.follow, smooth(e / 8)),
		phase = "follow",
	}
end

-- The shot t seconds into a throw. from: the aim shot it was thrown from (default: the throw's own line).
function Shots.roll(script: RollScript.Script, t: number, from: Shot?): Shot
	if t >= Shots.doneTime(script) then
		return pinShot("done")
	end
	local t1 = Shots.settleTime(script)
	local bx, _, bd = RollScript.ball(script, math.max(0, math.min(t, script.tImpact)))
	if bx == nil or t >= t1 then
		return pinShot("pins")
	end
	if t > script.tImpact then
		-- the ride's share after the ball meets the pins goes on as the ball came in, so the knock it takes from
		-- them never shakes the camera
		local px, _, pd = RollScript.ball(script, math.max(0, script.tImpact - 1 / 30))
		local k = (t - script.tImpact) * 30
		bx, bd = bx + (bx - (px :: number)) * k, bd + (bd - pd) * k
	end
	local p = script.params
	local start = from or Shots.aim(p and p.offset or 0, p and p.angle or 0)
	local f = ride(start, bx, bd)
	local t0 = script.tImpact - Shots.SETTLE
	local s = smooth((t - t0) / (t1 - t0))
	if s <= 0 then
		return f
	end
	-- settling: the ride eases into the pin shot, at rest by t1
	local pin = pinShot("pins")
	return {
		ex = lerp(f.ex, pin.ex, s),
		ey = lerp(f.ey, pin.ey, s),
		ed = lerp(f.ed, pin.ed, s),
		lx = lerp(f.lx, pin.lx, s),
		ly = lerp(f.ly, pin.ly, s),
		ld = lerp(f.ld, pin.ld, s),
		fov = lerp(f.fov, pin.fov, s),
		phase = "follow",
	}
end

-- The vertical field of view for a screen aspect (width / height): as designed on a landscape screen, wider on a
-- tall one so the lane is never narrower than MIN_HFOV across.
function Shots.fovFor(fov: number, aspect: number): number
	local a = math.max(aspect, 0.2)
	local need = 2 * math.deg(math.atan(math.tan(math.rad(Shots.MIN_HFOV / 2)) / a))
	return math.min(math.max(fov, need), Shots.MAX_FOV)
end

return Shots
