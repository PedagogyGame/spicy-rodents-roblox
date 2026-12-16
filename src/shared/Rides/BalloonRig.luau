--!strict
-- ReplicatedStorage.Shared.Rides.BalloonRig
-- The hot air balloon's mechanics at any clock time (BRIEF_ADDENDUM D48 third amendment, owner: "make sure that the
-- view from riding in them is nice, sensible, aesthetic, even just as for the ropes and animation of the balloon
-- mechanics and combustion"). Pure: no Instances, no engine calls, no side effects on require. Client/Rides/
-- BalloonView draws from it every frame; tests/unit/balloon_rig.spec holds it to its promises; tools/review/
-- balloon_rig_export dumps it for an offline look.
--
-- THE MODEL
--   * Two rigid bodies hang together at the envelope's mouth M (MOUTH: the art's, tools/blender/balloon/balloon.py):
--     the ENVELOPE (envelope, envelope_inner, skirt) and the BASKET (basket, rim with its uprights, the burner on its
--     load frame, the tanks, the sandbags, the flying wires, the pilot, the riders, the flame). Both start from the
--     ride's path (Shared/Rides/Balloon.pose: the basket floor's centre and the heading, no sway) and turn about M:
--       whole    = T(path) * Ry(yaw) * Tilt(settle)            the touchdown's nod, about the basket floor
--       envelope = whole * T(M) * Tilt(envelope) * T(-M)       the slow sway (Balloon.pose's pitch, roll), the
--                                                              small sway it keeps landed, the touchdown's nod
--       basket   = whole * T(M) * Tilt(basket) * T(-M)         a pendulum under it: the envelope's flight sway
--                                                              LAG seconds late, nothing on the ground
--     Tilt(p, r) is CFrame.Angles(p, 0, r). The two differ by a fraction of a degree, so the wires (rigid with the
--     basket, as the art's mesh is) stay on the mouth's hem: their tops move off it by less than CABLE_SLACK (a
--     spec), never a gap and never a stretch worth the name.
--   * The envelope breathes: scaled by (sx, sy, sx) about M (BREATH of its width, half that in height, over
--     BREATH_PERIOD), in flight only (Balloon.airborne), so the mouth's ring moves by hundredths of a stud.
--   * The burner (Balloon.burnLevel's bursts): the flame's length and width (about its foot, the jets at FLAME_FOOT)
--     flicker round the burst's strength, its transparency follows it in, the light (0..1 of GLOW_BRIGHTNESS within
--     GLOW_RANGE: the envelope's inside, the riders' faces, at night too) with a little flicker. Between bursts in
--     flight the pilot lights keep PILOT_LIGHT of it (scaled by Balloon.airborne: the basket never sits dark in the
--     air at night).
--   * The glow from outside: a local light only lights faces turned to it, so the envelope's outer skin cannot catch
--     the burner's light. A glow skin (Client/Rides/BalloonView: a Neon copy of the envelope just outside it) shows
--     it instead, at skin(light, night) transparency: 1 by day, down to 1 - SKIN_GLOW at night in a full burst.
--     night(clockTime) reads Lighting.ClockTime (0 by day, 1 at night, eased through dusk and dawn).
--   * Frames are { x, y, z, R00, R01, R02, R10, R11, R12, R20, R21, R22 }: CFrame.new(table.unpack(f)) is the
--     CFrame (Roblox's component order).
-- Interface (pure): MOUTH, CABLE_SLACK, LAG, LANDED_SWAY, BREATH, BREATH_PERIOD, SETTLE, PILOT_LIGHT, SKIN_GLOW,
--   SKIN_COLOR, SKIN_SCALE (constants);
--   ENVELOPE_PARTS; groupOf(name, piece?, group?, breathe?) -> ("envelope" | "basket", breathes);
--   frames(b, t) -> { whole, envelope, basket: Frame, sx, sy }; basket(b, t) -> Frame; envelope(b, t) -> Frame;
--   tilts(b, t) -> ep, er, bp, br, sp, sr (envelope, basket, settle: radians); breath(b, t) -> sx, sy;
--   cablesRest() -> { { bottom = {x,y,z}, top = {x,y,z} } } (the 16 wires in the balloon's frame: bottom on the
--   basket's load frame, top on the envelope's mouth); cables(b, t) -> the same in the world (bottom by the basket's
--   frame, top by the envelope's); point(frame, x, y, z) -> x, y, z; flame(b, t) -> Flame; light(b, t) -> 0..1;
--   night(clockTime) -> 0..1; skin(light, night) -> the glow skin's transparency

local Balloon = require("./Balloon")

local BalloonRig = {}

export type Frame = { number }
export type Frames = { whole: Frame, envelope: Frame, basket: Frame, sx: number, sy: number }
export type Flame = {
	on: boolean, -- drawn at all
	level: number, -- the burst's strength 0..1
	length: number, -- of the art's flame (its foot stays at the jets)
	width: number,
	transparency: number,
}

-- the art's balloon (tools/blender/balloon/balloon.py: MOUTH_Y, MOUTH_R, FRAME_Y, FRAME_H, the wires' ends)
BalloonRig.MOUTH = table.freeze({ 0, 10.6, 0 })
BalloonRig.MOUTH_R = 2.58 -- the wires' tops: round the mouth's hem
BalloonRig.WIRE_TOP_Y = 10.58
BalloonRig.FRAME_Y = 7.6 -- the wires' feet: the karabiners over the load frame's corners
BalloonRig.FRAME_H = 2.1
BalloonRig.WIRES = 16
BalloonRig.CABLE_SLACK = 0.06 -- studs: the most a wire's top may stand off the hem (the hem's tube is 0.085 thick)
BalloonRig.FLAME_FOOT = 8.02 -- the flame's foot over the basket floor (the jets)

BalloonRig.LAG = 0.6 -- seconds the basket's swing trails the envelope's
BalloonRig.LANDED_SWAY = math.rad(0.3) -- the envelope's sway on the pad (the basket stands)
BalloonRig.LANDED_PERIODS = table.freeze({ 13.1, 9.7 })
BalloonRig.LANDED_RAMP = 8 -- seconds it takes to come in after touchdown (and go before lift-off)
BalloonRig.BREATH = 0.004 -- of the envelope's width
BalloonRig.BREATH_PERIOD = 14
-- touchdown: the whole balloon nods SETTLE.whole the way it was going and back, peaking SETTLE.wholeAt seconds
-- after; the envelope SETTLE.envelope more, later (it carries on a little after the basket stops); gone by
-- SETTLE.done
BalloonRig.SETTLE =
	table.freeze({ whole = math.rad(0.7), wholeAt = 1.8, envelope = math.rad(0.4), envelopeAt = 2.2, done = 9 })

-- the flame and the light
BalloonRig.FLAME_SHOWN = 0.12 -- its transparency at full burn
BalloonRig.FLICKER = 0.08 -- of its length
BalloonRig.GLOW_BRIGHTNESS = 5
BalloonRig.GLOW_RANGE = 26
BalloonRig.PILOT_LIGHT = 0.12 -- of the light, between bursts in flight (the pilot lights: always lit on a real one)
BalloonRig.SKIN_GLOW = 0.2 -- the glow skin's opacity at night in a full burst
BalloonRig.SKIN_COLOR = table.freeze({ 255, 168, 84 }) -- the flame's warm light through the fabric
BalloonRig.SKIN_SCALE = 1.003 -- the glow skin over the envelope (just outside it: no fighting)
-- Lighting.ClockTime: night from NIGHT_FROM (eased in over NIGHT_EASE before it) to DAY_FROM (eased out after it)
BalloonRig.NIGHT_FROM = 19.0
BalloonRig.DAY_FROM = 5.2
BalloonRig.NIGHT_EASE = 1.2

-- The envelope's parts (true: it breathes; false: it only sways with it): the art's pieces and the greybox's parts
-- (its Gore1..n breathe too). Everything else rides on the basket.
BalloonRig.ENVELOPE_PARTS = table.freeze({
	envelope = true,
	envelope_inner = true,
	skirt = false,
	Crown = true,
	Skirt = false,
	Throat = false,
})

-- Which group a part rides with ("envelope" | "basket") and whether it breathes: its Group / Breathe attributes when
-- it has them (the bake writes them), else by its piece's name (attribute Piece) or its own.
function BalloonRig.groupOf(name: string, piece: any, group: any, breathe: any): (string, boolean)
	if group == "envelope" or group == "basket" then
		return group, group == "envelope" and breathe == true
	end
	local key = if type(piece) == "string" then piece else name
	local b = BalloonRig.ENVELOPE_PARTS[key]
	if b ~= nil then
		return "envelope", b
	end
	if string.match(name, "^Gore%d+$") then
		return "envelope", true
	end
	return "basket", false
end

local function smooth01(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- 3x3 rotations as 9 numbers, row-major
local function mul(a: { number }, b: { number }): { number }
	return {
		a[1] * b[1] + a[2] * b[4] + a[3] * b[7],
		a[1] * b[2] + a[2] * b[5] + a[3] * b[8],
		a[1] * b[3] + a[2] * b[6] + a[3] * b[9],
		a[4] * b[1] + a[5] * b[4] + a[6] * b[7],
		a[4] * b[2] + a[5] * b[5] + a[6] * b[8],
		a[4] * b[3] + a[5] * b[6] + a[6] * b[9],
		a[7] * b[1] + a[8] * b[4] + a[9] * b[7],
		a[7] * b[2] + a[8] * b[5] + a[9] * b[8],
		a[7] * b[3] + a[8] * b[6] + a[9] * b[9],
	}
end

local function rotate(r: { number }, x: number, y: number, z: number): (number, number, number)
	return r[1] * x + r[2] * y + r[3] * z, r[4] * x + r[5] * y + r[6] * z, r[7] * x + r[8] * y + r[9] * z
end

local function yawR(a: number): { number }
	local c, s = math.cos(a), math.sin(a)
	return { c, 0, s, 0, 1, 0, -s, 0, c }
end

-- CFrame.Angles(p, 0, r) = Rx(p) * Rz(r)
local function tiltR(p: number, r: number): { number }
	local cp, sp = math.cos(p), math.sin(p)
	local cr, sr = math.cos(r), math.sin(r)
	local rx = { 1, 0, 0, 0, cp, -sp, 0, sp, cp }
	local rz = { cr, -sr, 0, sr, cr, 0, 0, 0, 1 }
	return mul(rx, rz)
end

local function frameOf(x: number, y: number, z: number, r: { number }): Frame
	return { x, y, z, r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9] }
end

local function rotOf(f: Frame): { number }
	return { f[4], f[5], f[6], f[7], f[8], f[9], f[10], f[11], f[12] }
end

function BalloonRig.point(f: Frame, x: number, y: number, z: number): (number, number, number)
	local rx, ry, rz = rotate(rotOf(f), x, y, z)
	return f[1] + rx, f[2] + ry, f[3] + rz
end

-- f * T(M) * Tilt(p, r) * T(-M)
local function aboutMouth(f: Frame, p: number, r: number): Frame
	local M = BalloonRig.MOUTH
	local t = tiltR(p, r)
	local mx, my, mz = rotate(t, M[1], M[2], M[3])
	-- the local offset M - t*M, then into f
	local ox, oy, oz = M[1] - mx, M[2] - my, M[3] - mz
	local x, y, z = BalloonRig.point(f, ox, oy, oz)
	return frameOf(x, y, z, mul(rotOf(f), t))
end

-- a single smooth nod: 0 at u = 0 (with no rate and no turning acceleration), 1 at u = at, fading to 0 by `done`
local function nod(u: number, at: number, done: number): number
	if u <= 0 or u >= done then
		return 0
	end
	local v = u / at
	return v * v * v * math.exp(3 * (1 - v)) * (1 - smooth01((u - (done - 3)) / 3))
end

-- The landed part of the loop: seconds since touchdown at `leg.from`, seconds to lift-off, the unit direction (local
-- to the balloon's landed heading) it came in from, as a tip toward it: (pitch share, roll share).
local function landedInfo(b: number, t: number): (number?, number, number, number)
	local sigma = Balloon.sigmaOf(b, t)
	local i, leg = Balloon.legOf(sigma)
	local tau = sigma - leg.liftOff
	if tau >= 0 then
		return nil, 0, 0, 0
	end
	local stations = Balloon.stations()
	local n = #stations
	local here = stations[leg.from]
	local prev = stations[(i - 2) % n + 1]
	local dx, dz = here.x - prev.x, here.z - prev.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d > 0 then
		dx, dz = dx / d, dz / d
	end
	-- into the landed frame (yaw = the station's): local = Ry(-yaw) * world
	local c, s = math.cos(here.yaw), math.sin(here.yaw)
	local lx, lz = dx * c - dz * s, dx * s + dz * c
	-- tipping the top toward (lx, lz): pitch +lz, roll -lx
	return sigma - leg.start, -tau, lz, -lx
end

function BalloonRig.tilts(b: number, t: number): (number, number, number, number, number, number)
	local _, _, _, _, ep, er = Balloon.pose(b, t)
	local _, _, _, _, bp, br = Balloon.pose(b, t - BalloonRig.LAG)
	local sp, sr = 0, 0
	local since, toLift, kp, kr = landedInfo(b, t)
	if since ~= nil then
		-- on the pad: the basket stands; the envelope keeps a small slow sway, eased in after touchdown and out
		-- before lift-off; the touchdown's nod
		bp, br = 0, 0
		local L = BalloonRig.LANDED_SWAY
			* smooth01(since / BalloonRig.LANDED_RAMP)
			* smooth01(toLift / BalloonRig.LANDED_RAMP)
		local P = BalloonRig.LANDED_PERIODS
		ep = L * math.sin(2 * math.pi * t / P[1] + 0.7 * b)
		er = L * math.sin(2 * math.pi * t / P[2] + 1.9 * b)
		local S = BalloonRig.SETTLE
		local w = S.whole * nod(since, S.wholeAt, S.done)
		local e = S.envelope * nod(since, S.envelopeAt, S.done)
		sp, sr = w * kp, w * kr
		ep += e * kp
		er += e * kr
	end
	return ep, er, bp, br, sp, sr
end

function BalloonRig.breath(b: number, t: number): (number, number)
	local k = Balloon.airborne(b, t)
	if k <= 0 then
		return 1, 1
	end
	local w = BalloonRig.BREATH * k * math.sin(2 * math.pi * t / BalloonRig.BREATH_PERIOD + 1.7 * b)
	return 1 + w, 1 + w / 2
end

function BalloonRig.frames(b: number, t: number): Frames
	local x, y, z, yaw = Balloon.pose(b, t)
	local ep, er, bp, br, sp, sr = BalloonRig.tilts(b, t)
	local whole = frameOf(x, y, z, mul(yawR(yaw), tiltR(sp, sr)))
	local sx, sy = BalloonRig.breath(b, t)
	return {
		whole = whole,
		envelope = aboutMouth(whole, ep, er),
		basket = aboutMouth(whole, bp, br),
		sx = sx,
		sy = sy,
	}
end

function BalloonRig.basket(b: number, t: number): Frame
	return BalloonRig.frames(b, t).basket
end

function BalloonRig.envelope(b: number, t: number): Frame
	return BalloonRig.frames(b, t).envelope
end

local rest: { { bottom: { number }, top: { number } } }? = nil
function BalloonRig.cablesRest(): { { bottom: { number }, top: { number } } }
	if rest == nil then
		local list = {}
		local h = BalloonRig.FRAME_H
		local corners = { { h, h }, { -h, h }, { -h, -h }, { h, -h } }
		for k = 0, BalloonRig.WIRES - 1 do
			local th = k / BalloonRig.WIRES * 2 * math.pi
			local cx, cz = math.cos(th), math.sin(th)
			-- (the art's: each wire runs to the corner whose direction is nearest its own)
			local best, bestDot = corners[1], -math.huge
			for _, c in corners do
				local d = c[1] * cx + c[2] * cz
				if d > bestDot then
					best, bestDot = c, d
				end
			end
			table.insert(
				list,
				table.freeze({
					bottom = table.freeze({ best[1], BalloonRig.FRAME_Y, best[2] }),
					top = table.freeze({ BalloonRig.MOUTH_R * cx, BalloonRig.WIRE_TOP_Y, BalloonRig.MOUTH_R * cz }),
				})
			)
		end
		rest = table.freeze(list)
	end
	return rest :: any
end

-- The wires in the world at t: each one's foot carried by the basket, its top by the envelope (breathing included).
function BalloonRig.cables(b: number, t: number): { { bottom: { number }, top: { number } } }
	local f = BalloonRig.frames(b, t)
	local M = BalloonRig.MOUTH
	local out = {}
	for _, w in BalloonRig.cablesRest() do
		local bx, by, bz = BalloonRig.point(f.basket, w.bottom[1], w.bottom[2], w.bottom[3])
		-- the hem breathes with the envelope (scaled about the mouth)
		local tx = M[1] + (w.top[1] - M[1]) * f.sx
		local ty = M[2] + (w.top[2] - M[2]) * f.sy
		local tz = M[3] + (w.top[3] - M[3]) * f.sx
		local ex, ey, ez = BalloonRig.point(f.envelope, tx, ty, tz)
		table.insert(out, { bottom = { bx, by, bz }, top = { ex, ey, ez } })
	end
	return out
end

-- a flicker in -1..1 (a few incommensurate waves; per balloon)
local function flicker(b: number, t: number, k: number): number
	return 0.5 * math.sin(2 * math.pi * 7.3 * t + b + k)
		+ 0.3 * math.sin(2 * math.pi * 11.9 * t + 2 * b + 2 * k)
		+ 0.2 * math.sin(2 * math.pi * 17.1 * t + 3 * b + 3 * k)
end

function BalloonRig.flame(b: number, t: number): Flame
	local level = Balloon.burnLevel(b, t)
	local on = level > 0.02
	if not on then
		return { on = false, level = level, length = 0, width = 0, transparency = 1 }
	end
	local f1, f2 = flicker(b, t, 0), flicker(b, t, 1.3)
	return {
		on = true,
		level = level,
		length = (0.55 + 0.45 * level) * (1 + BalloonRig.FLICKER * f1),
		width = (0.8 + 0.2 * level) * (1 + 0.05 * f2),
		transparency = 1 - (1 - BalloonRig.FLAME_SHOWN) * smooth01(level / 0.4),
	}
end

-- The burner's light 0..1 (of GLOW_BRIGHTNESS): the burst's strength with a little flicker; in flight never under
-- the pilot lights' PILOT_LIGHT (eased in with Balloon.airborne: none on the pad between bursts).
function BalloonRig.light(b: number, t: number): number
	local level = Balloon.burnLevel(b, t)
	local floor = BalloonRig.PILOT_LIGHT * Balloon.airborne(b, t)
	if level <= 0 then
		return floor
	end
	return math.max(math.clamp(level * (0.88 + 0.12 * flicker(b, t, 2.1)), 0, 1), floor)
end

-- How much it is night at a Lighting.ClockTime: 0 by day, 1 from NIGHT_FROM to DAY_FROM, eased between.
function BalloonRig.night(clockTime: number): number
	local h = clockTime % 24
	local E = BalloonRig.NIGHT_EASE
	if h >= 12 then
		return smooth01((h - (BalloonRig.NIGHT_FROM - E)) / E)
	end
	return smooth01(((BalloonRig.DAY_FROM + E) - h) / E)
end

-- The glow skin's transparency: 1 (not drawn) by day or with no light, down to 1 - SKIN_GLOW.
function BalloonRig.skin(light: number, night: number): number
	return 1 - BalloonRig.SKIN_GLOW * math.clamp(light, 0, 1) * math.clamp(night, 0, 1)
end

return BalloonRig
