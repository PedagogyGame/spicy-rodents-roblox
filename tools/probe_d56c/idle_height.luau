--!strict
-- tools/probe_d56c/idle_height: how low the drawn body sits while a held squirrel pauses on open ground, through the
-- real layers (Animation/Liveliness with its idle repertoire, and the Spicy Rodent's Animation/Creep, by
-- AnimationDriver.heroLayers) over the Idle clip's first frame (tests/lib/IdlePerchRig), the actions chosen as the
-- game chooses them (no action forced). Run in any tree whose Liveliness has frame(st, sample, dt), so a release's
-- source can be compared with the branch's (the rig file is the same clip either way).
-- Numbers, studs over the feet point: hips' joint, chest's joint, the back's top (max over spine joints) and the
-- lowest toe; the share of frames the hips are more than 0.05 / 0.1 under the clip's own frame.
-- Usage: lune run tools/probe_d56c/idle_height.luau [seconds]
local process = require("@lune/process")
local Liveliness = require("@client/Animation/Liveliness")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local Rig = require("@tests/lib/IdlePerchRig")

type M3 = { number }
local function mul(a: M3, b: M3): M3
	local c = table.create(9, 0)
	for r = 0, 2 do
		for k = 0, 2 do
			c[r * 3 + k + 1] = a[r * 3 + 1] * b[k + 1] + a[r * 3 + 2] * b[3 + k + 1] + a[r * 3 + 3] * b[6 + k + 1]
		end
	end
	return c
end
local function apply(m: M3, v: { number }): { number }
	return {
		m[1] * v[1] + m[2] * v[2] + m[3] * v[3],
		m[4] * v[1] + m[5] * v[2] + m[6] * v[3],
		m[7] * v[1] + m[8] * v[2] + m[9] * v[3],
	}
end
local function angles(rx: number, ry: number, rz: number): M3
	local cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
	return mul(
		mul({ 1, 0, 0, 0, cx, -sx, 0, sx, cx }, { cy, 0, sy, 0, 1, 0, -sy, 0, cy }),
		{ cz, -sz, 0, sz, cz, 0, 0, 0, 1 }
	)
end
local REST: { [string]: any } = {}
for _, b in Rig :: any do
	REST[b.name] = b
end
local function fk(layers: { [string]: { number } }): { [string]: { number } }
	local W: { [string]: { R: M3, p: { number } } } = {}
	local out = {}
	for _, b in Rig :: any do
		local R, t = b.R, { b.t[1], b.t[2], b.t[3] }
		local l = layers[b.name]
		if l then
			if #l >= 6 then
				local o = apply(R, { l[4], l[5], l[6] })
				t = { t[1] + o[1], t[2] + o[2], t[3] + o[3] }
			end
			R = mul(R, angles(l[1], l[2], l[3]))
		end
		local Rw, p
		if b.parent == nil then
			Rw, p = R, { b.head[1] + t[1], b.head[2] + t[2], b.head[3] + t[3] }
		else
			local P = W[b.parent]
			local ph = REST[b.parent].head
			local d = apply(P.R, { b.head[1] - ph[1], b.head[2] - ph[2], b.head[3] - ph[3] })
			local o = apply(P.R, t)
			Rw, p = mul(P.R, R), { P.p[1] + d[1] + o[1], P.p[2] + d[2] + o[2], P.p[3] + d[3] + o[3] }
		end
		W[b.name] = { R = Rw, p = p }
		local seg = apply(Rw, { b.tail[1] - b.head[1], b.tail[2] - b.head[2], b.tail[3] - b.head[3] })
		out[b.name] = p
		out[b.name .. ":tip"] = { p[1] + seg[1], p[2] + seg[2], p[3] + seg[3] }
	end
	return out
end

local seconds = tonumber(process.args[1]) or 600
local clip = fk({})
local clipHips = clip.Hips[2]
print(string.format("clip's first frame alone: hips %.3f chest %.3f", clipHips, clip.Chest[2]))
local TOES = { "FrontL_Toe", "FrontR_Toe", "BackL_Toe", "BackR_Toe" }
for _, rig in { "rodent", "squirrel" } do
	for _, seed in { 3.7, 41.2, 77.9 } do
		local st = Liveliness.new(seed, rig)
		local dt = 1 / 60
		local now = 1000 + seed
		local n, hipsSum, hipsMin, chestMin, backSum, toeMin, under5, under10 =
			0, 0, math.huge, math.huge, 0, math.huge, 0, 0
		local riseMin = math.huge
		for _ = 1, math.floor(seconds / dt) do
			now += dt
			local sample: any = {
				x = 0,
				y = 0,
				z = 0,
				pitch = 0,
				yaw = 0,
				roll = 0,
				speed = 0,
				mode = "ground",
				time = now,
				perch = "ground",
				stance = 1,
			}
			local live = if Liveliness.frame(st, sample, dt) then st else nil
			local layers = AnimationDriver.heroLayers(rig, now, seed, live)
			local r = layers.Root
			if r and r[5] then
				riseMin = math.min(riseMin, r[5])
			end
			local W = fk(layers)
			local hips = W.Hips[2]
			local back = math.max(W.Hips[2], W.Spine1[2], W.Spine2[2], W.Spine3 and W.Spine3[2] or -1, W.Chest[2])
			local low = math.huge
			for _, toe in TOES do
				low = math.min(low, W[toe][2], W[toe .. ":tip"][2])
			end
			n += 1
			hipsSum += hips
			backSum += back
			hipsMin = math.min(hipsMin, hips)
			chestMin = math.min(chestMin, W.Chest[2])
			toeMin = math.min(toeMin, low)
			if hips < clipHips - 0.05 then
				under5 += 1
			end
			if hips < clipHips - 0.1 then
				under10 += 1
			end
		end
		print(
			string.format(
				"%-8s seed %5.1f  hips mean %.3f min %.3f | back top mean %.3f | chest min %.3f | toe min %+.3f | Root rise min %+.3f | hips >0.05 under clip %4.1f%%  >0.10 %4.1f%%",
				rig,
				seed,
				hipsSum / n,
				hipsMin,
				backSum / n,
				chestMin,
				toeMin,
				riseMin,
				100 * under5 / n,
				100 * under10 / n
			)
		)
	end
end
