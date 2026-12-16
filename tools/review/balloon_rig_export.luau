--!strict
-- tools/review/balloon_rig_export: the hot air balloon's mechanics, offline (BRIEF_ADDENDUM D48 third amendment: "the
-- ropes and animation of the balloon mechanics and combustion"). Samples Shared/Rides/BalloonRig for one balloon
-- over one whole loop and writes, per sample: the clock, the phase and leg, the path (Balloon.pose), the basket's and
-- the envelope's frames (x, y, z and the rotation, CFrame component order), the envelope's breath (sx, sy), the 16
-- wires' ends in the world and how far each top stands off the hem (the art's wire is rigid with the basket), the
-- flame (on, level, length, width, transparency), the light (0..1), and each rider's eye (Bake.EYE over its socket).
-- A summary per leg (the worst wire gap and stretch, the burner's duty in its parts) heads the file.
-- Usage (repo root): lune run tools/review/balloon_rig_export.luau [--step 0.5] [--balloon 1]
--   [--out build/review/balloon_rig.json]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Balloon = require("../../src/shared/Rides/Balloon")
local BalloonRig = require("../../src/shared/Rides/BalloonRig")

local EYE = 4.7 -- tools/bake/balloon/Bake.EYE

local step, b, out = 0.5, 1, "build/review/balloon_rig.json"
do
	local i = 1
	while i <= #process.args do
		local a = process.args[i]
		if a == "--step" then
			step = assert(tonumber(process.args[i + 1]), "--step: seconds")
			i += 1
		elseif a == "--balloon" then
			b = assert(tonumber(process.args[i + 1]), "--balloon: 1..BALLOONS")
			i += 1
		elseif a == "--out" then
			out = process.args[i + 1]
			i += 1
		else
			error("unknown argument: " .. a)
		end
		i += 1
	end
end

local function round(x: number): number
	return math.floor(x * 1e4 + 0.5) / 1e4
end

local function roundAll(list: { number }): { number }
	local r = {}
	for i, v in list do
		r[i] = round(v)
	end
	return r
end

local function dist(p: { number }, q: { number }): number
	return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
end

local rest = BalloonRig.cablesRest()
local samples = {}
local legs = {}
-- balloon b's loop time is offset from the clock: start the clock where its loop starts
local t0 = -((b - 1) * Balloon.period() / Balloon.BALLOONS)
for i, leg in Balloon.legs() do
	local sum = { leg = i, from = leg.from, to = leg.to, worstGap = 0, worstStretch = 0, burnSeconds = {} :: any }
	local burn = { landed = 0, climb = 0, cruise = 0, descend = 0 }
	local tt = t0 + leg.start
	while tt < t0 + leg.land do
		local phase = Balloon.phase(b, tt)
		local x, y, z, yaw = Balloon.pose(b, tt)
		local f = BalloonRig.frames(b, tt)
		local wires = BalloonRig.cables(b, tt)
		local list = {}
		for k, w in wires do
			local rx, ry, rz = BalloonRig.point(f.basket, rest[k].top[1], rest[k].top[2], rest[k].top[3])
			local gap = dist({ rx, ry, rz }, w.top)
			local stretch = dist(w.bottom, w.top) - dist(rest[k].bottom, rest[k].top)
			sum.worstGap = math.max(sum.worstGap, gap)
			sum.worstStretch = math.max(sum.worstStretch, math.abs(stretch))
			table.insert(list, { bottom = roundAll(w.bottom), top = roundAll(w.top), gap = round(gap) })
		end
		local eyes = {}
		for _, s in Balloon.sockets().riders do
			local ex, ey, ez = BalloonRig.point(f.basket, s[1], s[2] + EYE, s[3])
			table.insert(eyes, roundAll({ ex, ey, ez }))
		end
		local flame = BalloonRig.flame(b, tt)
		if Balloon.burning(b, tt) then
			burn[phase] += step
		end
		table.insert(samples, {
			t = round(tt),
			leg = i,
			phase = phase,
			path = roundAll({ x, y, z, yaw }),
			basket = roundAll(f.basket),
			envelope = roundAll(f.envelope),
			breath = roundAll({ f.sx, f.sy }),
			wires = list,
			flame = {
				on = flame.on,
				level = round(flame.level),
				length = round(flame.length),
				width = round(flame.width),
				transparency = round(flame.transparency),
			},
			light = round(BalloonRig.light(b, tt)),
			eyes = eyes,
		})
		tt += step
	end
	sum.burnSeconds = burn
	sum.worstGap = round(sum.worstGap)
	sum.worstStretch = round(sum.worstStretch)
	table.insert(legs, sum)
end

local doc = {
	balloon = b,
	step = step,
	period = Balloon.period(),
	cableSlack = BalloonRig.CABLE_SLACK,
	legs = legs,
	samples = samples,
}
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(out, serde.encode("json", doc, false))
for _, s in legs do
	print(
		`leg {s.leg} ({s.from} -> {s.to}): worst wire gap {s.worstGap}, stretch {s.worstStretch}; burning s: landed `
			.. `{s.burnSeconds.landed}, climb {s.burnSeconds.climb}, cruise {s.burnSeconds.cruise}, descend {s.burnSeconds.descend}`
	)
end
print(`balloon rig: {#samples} samples -> {out}`)
