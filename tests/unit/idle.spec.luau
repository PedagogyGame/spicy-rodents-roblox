--!strict
-- tests/unit/idle.spec.luau
-- Client/Animation/Idle and what Animation/Liveliness draws of it (owner D55: the Spicy Rodent's pause, "more
-- varied, smooth, and extensive ... not jerky or weird when on a branch or phone line"). What is pinned: where a
-- body stands picks the context; the picker chooses by the context's weights, never the same action twice
-- running, and never a big move (groom, stretch, scratch) on a narrow perch; a long pause runs through the whole
-- repertoire with pauses of the stated lengths between; every channel and every joint moves with bounded speed
-- and acceleration, through the moments the body starts and stops moving and its footing changes; the breath never
-- stops; on a wire the paws stay on the line (measured through the rig's own bones at the Idle clip's first frame,
-- tests/lib/IdlePerchRig) whatever the layer does, the body stays aligned along it and the tail over it; the Spicy Rodent's jerks
-- and shudders are calmed on a perch; the driver holds the Idle clip at its first frame there; a body not held by
-- this client finds the route under its feet.

local AnimationDriver = require("@client/Animation/AnimationDriver")
local Creep = require("@client/Animation/Creep")
local Idle = require("@client/Animation/Idle")
local Liveliness = require("@client/Animation/Liveliness")
local Squirrel = require("@client/Controllers/Squirrel")
local ClientWorld = require("@client/World/ClientWorld")
local Registry = require("@shared/Routes/Registry")
local SpatialIndex = require("@shared/Routes/SpatialIndex")
local Rig = require("@tests/lib/IdlePerchRig")

local CH = Idle.CH
local NARROW_CONTEXTS = { "branch", "wire", "roof" }
local CONTEXTS = { "ground", "branch", "wire", "roof", "hollow", "trunk", "stalk" }

local function input(over: { [string]: any }?): Liveliness.Input
	local i: Liveliness.Input = { speed = 0, yawRate = 0, vy = 0, mode = "ground" }
	if over then
		for k, v in over do
			(i :: any)[k] = v
		end
	end
	return i
end

local function allowed(context: string, rig: string?): { [string]: boolean }
	local out = {}
	for _, a in Idle.ACTIONS do
		if Idle.weight(context, a, rig) > 0 then
			out[a] = true
		end
	end
	return out
end

-- A pause of `seconds` in `context` at `hz` frames a second, the body starting to move for `moveFor` seconds every
-- `moveEvery` (0: never). Calls each(t, st, standing) after every frame.
local function pause(
	st: Idle.State,
	context: string?,
	seconds: number,
	hz: number,
	each: ((t: number, st: Idle.State, standing: boolean) -> ())?,
	moveEvery: number?,
	moveFor: number?
)
	local dt = 1 / hz
	for i = 1, math.floor(seconds * hz + 0.5) do
		local t = i * dt
		local standing = true
		if moveEvery and moveEvery > 0 then
			standing = (t % moveEvery) >= (moveFor or 0)
		end
		Idle.step(st, dt, standing, context, nil, 5000 + t)
		if each then
			each(t, st, standing)
		end
	end
end

-- Forward kinematics of the rig's back and legs (tests/lib/IdlePerchRig): the clip's transform at the Idle clip's
-- first frame, the layer multiplied on as the engine does (Bone.Transform = clip * CFrame.new(offset) *
-- CFrame.Angles(rx, ry, rz)). Returns each bone's joint and the end of its segment, in the model's frame.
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
	local X = { 1, 0, 0, 0, cx, -sx, 0, sx, cx }
	local Y = { cy, 0, sy, 0, 1, 0, -sy, 0, cy }
	local Z = { cz, -sz, 0, sz, cz, 0, 0, 0, 1 }
	return mul(mul(X, Y), Z)
end
local REST: { [string]: any } = {}
for _, b in Rig do
	REST[b.name] = b
end
local function fk(layers: Liveliness.Pose): { [string]: { joint: { number }, tip: { number } } }
	local W: { [string]: { R: M3, p: { number } } } = {}
	local out = {}
	for _, b in Rig do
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
		out[b.name] = { joint = p, tip = { p[1] + seg[1], p[2] + seg[2], p[3] + seg[3] } }
	end
	return out
end

local LEGS = { "FrontL", "FrontR", "BackL", "BackR" }

return function(t: any)
	t.test("where a body stands picks the context", function()
		t.eq(Idle.contextOf("air"), nil)
		t.eq(Idle.contextOf("air", "wire"), nil, "nothing to stand on in the air")
		t.eq(Idle.contextOf("trunk"), "trunk")
		t.eq(Idle.contextOf("ground"), "ground")
		t.eq(Idle.contextOf("rail", "wire"), "wire")
		t.eq(Idle.contextOf("rail", "fence"), "wire")
		t.eq(Idle.contextOf("rail", "branch"), "branch")
		t.eq(Idle.contextOf("rail", "bridge"), "branch")
		t.eq(Idle.contextOf("rail", "lookout"), "branch")
		t.eq(Idle.contextOf("rail", "roof"), "roof")
		t.eq(Idle.contextOf("rail", "tunnel"), "hollow")
		t.eq(Idle.contextOf("rail", "branch", true), "hollow", "a route inside a hollow tree")
		t.eq(Idle.contextOf("rail"), "branch", "a rail of no known kind is taken as narrow")
		t.eq(Idle.contextOf("ground", "wire"), "wire", "a body not held here, found standing on a wire")
		-- the held body: its controller's word, and a branch nook is a branch
		t.eq(Squirrel.perchOf("rail", { kind = "wire" }), "wire")
		t.eq(Squirrel.perchOf("ground", nil), "ground")
		t.eq(Squirrel.perchOf("ground", nil, false, true), "branch", "sat in a branch nook")
		t.eq(Squirrel.perchOf("air", nil, false, true), nil)
		for _, c in NARROW_CONTEXTS do
			t.truthy(Idle.NARROW[c] >= 0.5, `{c} is narrow`)
		end
		for _, c in { "ground", "hollow", "trunk", "stalk" } do
			t.eq(Idle.NARROW[c], 0, `{c} is not`)
		end
	end)

	t.test("the picker: by the context's weights, never the same twice running, nothing big on a perch", function()
		for _, rig in { "squirrel", "rodent" } do
			for _, context in CONTEXTS do
				local can = allowed(context, rig)
				for _, prev in { nil :: string?, "look", "flick", "freeze", "groom" } do
					local counts: { [string]: number } = {}
					local total = 0
					for _, a in Idle.ACTIONS do
						if a ~= prev then
							total += Idle.weight(context, a, rig)
						end
					end
					local draws = 20000
					for i = 0, draws - 1 do
						local a = Idle.pick(context, prev, (i + 0.5) / draws, rig) :: string
						t.truthy(a ~= nil, `{context}: something`)
						t.truthy(a ~= prev, `{context}: never {prev} after {prev}`)
						t.truthy(can[a], `{context}: {a} is allowed there`)
						if (Idle.NARROW[context] or 0) >= 0.5 then
							t.falsy(Idle.BIG[a], `{context}: no {a} on a narrow perch`)
						end
						counts[a] = (counts[a] or 0) + 1
					end
					for a in can do
						if a ~= prev then
							local want = Idle.weight(context, a, rig) / total
							t.near((counts[a] or 0) / draws, want, 0.002, `{rig} {context}: {a} chosen in proportion`)
						end
					end
				end
			end
		end
		for _, c in NARROW_CONTEXTS do
			for a in Idle.BIG do
				t.eq(Idle.weight(c, a), 0, `{a} is never chosen on a {c}`)
			end
		end
		t.eq(Idle.pick("nowhere", nil, 0.5), nil, "a context with nothing in it picks nothing")
		t.eq(Idle.pick("ground", nil, 0), "look")
		t.truthy(Idle.pick("ground", nil, 0.999999) ~= nil)
		-- the Spicy Rodent is the more watchful
		t.truthy(Idle.weight("ground", "freeze", "rodent") > Idle.weight("ground", "freeze", "squirrel"))
		t.truthy(Idle.weight("ground", "groom", "rodent") < Idle.weight("ground", "groom", "squirrel"))
	end)

	t.test("a long pause runs through the repertoire, no repeats, with pauses of the stated length between", function()
		for _, rig in { "squirrel", "rodent" } do
			for _, context in CONTEXTS do
				local st = Idle.new(31, rig)
				local starts: { string } = {}
				local wasAction: string? = nil
				local endedAt: number? = nil
				local firstAt: number? = nil
				local narrow = (Idle.NARROW[context] or 0) > 0.3
				local range = if narrow then Idle.HOLD.narrow else Idle.HOLD.open
				local dt = 1 / 60
				pause(st, context, 900, 60, function(now, s)
					if s.action ~= wasAction then
						if s.action then
							table.insert(starts, s.action)
							firstAt = firstAt or now
							if endedAt then
								local gap = now - endedAt
								t.truthy(
									gap >= range[1] - dt - 1e-9 and gap <= range[2] + dt + 1e-9,
									`{context}: a pause of {gap} s`
								)
							end
						else
							endedAt = now
						end
						wasAction = s.action
					end
				end)
				local can = allowed(context, rig)
				local seen: { [string]: number } = {}
				for i, a in starts do
					t.truthy(can[a], `{rig} {context}: {a}`)
					if i > 1 then
						t.truthy(a ~= starts[i - 1], `{rig} {context}: {a} twice running`)
					end
					seen[a] = (seen[a] or 0) + 1
				end
				for a in can do
					t.truthy((seen[a] or 0) > 0, `{rig} {context}: {a} turns up in a long pause`)
				end
				t.truthy(#starts > 150, `{rig} {context}: {#starts} actions in 15 minutes`)
				local f = firstAt :: number
				t.truthy(
					f >= Idle.HOLD.first[1] - dt and f <= Idle.HOLD.first[2] + dt,
					`the first comes {f} s after the stop`
				)
			end
		end
		-- the same pause, the same draws: two clients that see the same stop agree
		local a, b = Idle.new(9), Idle.new(9)
		local seqA, seqB = {}, {}
		local lastA: string?, lastB: string? = nil, nil
		pause(a, "ground", 60, 60, function(_now, s)
			if s.action and s.action ~= lastA then
				table.insert(seqA, s.action)
			end
			lastA = s.action
		end)
		pause(b, "ground", 60, 144, function(_now, s)
			if s.action and s.action ~= lastB then
				table.insert(seqB, s.action)
			end
			lastB = s.action
		end)
		t.truthy(#seqA > 5)
		for i = 1, 5 do
			t.eq(seqA[i], seqB[i], `action {i} at 60 and at 144 frames a second`)
		end
	end)

	t.test(
		"every channel eases: bounded speed and acceleration, through starts, stops and a change of footing",
		function()
			-- per channel: the most it may move a second, and its speed change a second (channel units)
			local function bound(i: number): (number, number)
				if i == CH.earL or i == CH.earR then
					return 12, 400
				elseif i == CH.crouch or i == CH.pawL or i == CH.pawR or i == CH.hindL or i == CH.hindR then
					return 0.6, 12
				elseif i == CH.shift or i == CH.sit or i == CH.arch then
					return 0.5, 8
				elseif i == CH.flick or i == CH.sniff or i == CH.groom or i == CH.buzz then
					-- (how much of a wave or a quiver shows: each starts and ends at rest by itself)
					return 12, 400
				end
				return 3, 40
			end
			local names = {}
			for name, i in CH do
				names[i] = name
			end
			for _, context in { "ground", "wire", "hollow" } do
				local st = Idle.new(5)
				local dt = 1 / 240
				local last = table.create(#Idle.OMEGA, 0)
				local worstV, worstA = 0, 0
				local whyV, whyA = "", ""
				local footing = context
				-- moving now and then (anything it was doing is dropped), and on the ground the footing changes to a
				-- wire for a while (a big move under way is let go)
				for i = 1, 240 * 240 do
					local now = i * dt
					local standing = (now % 11) >= 0.7
					if context == "ground" then
						footing = if (now % 37) < 20 then "ground" else "wire"
					end
					Idle.step(st, dt, standing, footing, nil, 7000 + now)
					for c = 1, #Idle.OMEGA do
						local maxV, maxA = bound(c)
						local v = st.V[c]
						local a = if i > 1 then (v - last[c]) / dt else 0
						last[c] = v
						if math.abs(v) / maxV > worstV then
							worstV, whyV = math.abs(v) / maxV, `{names[c]} {v}/s at {now} s ({st.action})`
						end
						if math.abs(a) / maxA > worstA then
							worstA, whyA = math.abs(a) / maxA, `{names[c]} {a}/s2 at {now} s ({st.action})`
						end
					end
				end
				print(`      {context}: speed {worstV} of its bound ({whyV}); acceleration {worstA} ({whyA})`)
				t.truthy(worstV <= 1 and worstA <= 1, `{context}: {whyV}; {whyA}`)
				t.truthy(worstV > 0.2 and worstA > 0.1, `{context}: (it does move)`)
			end
			-- the tail's swish is zero and still at both ends of its wave, so it never starts or stops with a step
			local st = Idle.new(5)
			Idle.play(st, "flick")
			st.X[CH.flick] = 1
			for i = 1, 8 do
				st.flickT = 0
				t.eq(Idle.flick(st, i), 0)
				st.flickT = Idle.FLICK_WAVE + (i - 1) * Idle.FLICK_PASS
				t.near(Idle.flick(st, i), 0, 1e-12)
			end
			-- back at rest once it moves: exact zeros, and nothing to draw
			pause(st, "ground", 5, 60)
			pause(st, "ground", 10, 60, nil, 1, 1)
			t.truthy(Idle.quiet(st), "quiet once it has been moving a while")
			for c = 1, #Idle.OMEGA do
				t.eq(st.X[c], 0)
			end
		end
	)

	t.test(
		"what is drawn: every joint eases, the breath never stops, the perch's adjustments come in gently",
		function()
			-- radians (studs for the root's drop) a second, and a second squared, by bone
			local function bound(bone: string): (number, number)
				if bone == "EarL" or bone == "EarR" then
					return 14, 450
				elseif string.sub(bone, 1, 4) == "Tail" then
					return 2.5, 60
				elseif bone == "Head" or bone == "Neck" or bone == "Jaw" then
					return 3, 70
				elseif string.find(bone, "_") then
					return 5, 120
				end
				return 1, 25
			end
			for _, rig in { "squirrel", "rodent" } do
				for _, case in
					{
						{ mode = "ground" },
						{ mode = "rail", perch = "wire" },
						{ mode = "rail", perch = "branch" },
						{ mode = "rail", perch = "hollow" },
					}
				do
					local st = Liveliness.new(17, rig)
					local dt = 1 / 240
					local prev: { [string]: { number } } = {}
					local prevV: { [string]: { number } } = {}
					local breathLow, breathHigh = math.huge, -math.huge
					local rest = 0
					local worstV, worstA, whyV, whyA = 0, 0, "", ""
					for i = 1, 240 * 150 do
						local now = i * dt
						-- it stands, and every 13 s ambles a few steps (gently: the motion's own answers stay small)
						local phase = now % 13
						local speed = if phase < 1.2 then 2.5 * math.sin(math.pi * phase / 1.2) ^ 2 else 0
						local pose = Liveliness.step(
							st,
							input({
								speed = speed,
								pace = speed,
								mode = case.mode,
								perch = case.perch,
								time = 100 + now,
							}),
							dt
						)
						for bone, r in pose do
							local maxV, maxA = bound(bone)
							local p = prev[bone]
							local pv = prevV[bone]
							if p == nil then
								p = { r[1], r[2], r[3], r[5] or 0 }
								prev[bone] = p
								pv = { 0, 0, 0, 0 }
								prevV[bone] = pv
							end
							for k = 1, 4 do
								local v = if k == 4 then r[5] or 0 else r[k]
								local vel = (v - p[k]) / dt
								local acc = (vel - pv[k]) / dt
								if i > 2 then
									if math.abs(vel) / maxV > worstV then
										worstV = math.abs(vel) / maxV
										whyV = `{bone}[{k}] {vel}/s at {now} s ({st.idle.action})`
									end
									if math.abs(acc) / maxA > worstA then
										worstA = math.abs(acc) / maxA
										whyA = `{bone}[{k}] {acc}/s2 at {now} s ({st.idle.action})`
									end
								end
								p[k], pv[k] = v, vel
							end
						end
						-- (a bone the layer stops writing goes back to the clip: it must already be there)
						for bone, p in prev do
							if pose[bone] == nil then
								for k = 1, 4 do
									if math.abs(p[k]) >= 1e-3 then
										t.truthy(false, `{bone} left at {p[k]} at {now} s`)
									end
									p[k] = 0
									prevV[bone][k] = 0
								end
							end
						end
						if rig == "squirrel" and speed == 0 and phase > 3 then
							local b = pose.Spine2[1] - st.idle.X[CH.arch] * -0.25
							breathLow, breathHigh = math.min(breathLow, b), math.max(breathHigh, b)
							rest += 1
						end
					end
					local label = `{rig} {case.perch or case.mode}`
					print(`      {label}: speed {worstV} of its bound ({whyV}); acceleration {worstA} ({whyA})`)
					t.truthy(worstV <= 1 and worstA <= 1, `{label}: {whyV}; {whyA}`)
					if rig == "squirrel" then
						t.truthy(breathHigh - breathLow > 0.006, `{label}: it breathes all through`)
					end
					t.truthy(rest > 0 or rig == "rodent")
				end
			end
		end
	)

	t.test("on a wire the paws stay on the line and the body along it, whatever it does", function()
		-- the rig at the Idle clip's first frame, without the layer: paws set wide (what the owner saw)
		local bare = fk({})
		t.truthy(math.abs(bare.BackL_Toe.tip[1]) > 0.2, "the Idle clip's hind paws are a fifth of a stud out")
		t.truthy(math.abs(bare.Tail8.tip[1]) > 0.5, "and its tail leans half a stud to one side")
		local function check(pose: Liveliness.Pose, why: string): number
			local W = fk(pose)
			local worst = 0
			for _, leg in LEGS do
				local toe = W[`{leg}_Toe`]
				local rest = bare[`{leg}_Toe`]
				for _, p in { { toe.joint, rest.joint }, { toe.tip, rest.tip } } do
					local at, was = p[1], p[2]
					worst = math.max(worst, math.abs(at[1]))
					-- the wire is drawn 0.15 studs thick, its top at the feet point
					t.truthy(math.abs(at[1]) <= 0.07, `{why}: {leg} {at[1]} studs off the line`)
					t.truthy(at[2] - was[2] >= -0.03 and at[2] - was[2] <= 0.04, `{why}: {leg} up {at[2] - was[2]}`)
					t.truthy(math.abs(at[3] - was[3]) <= 0.05, `{why}: {leg} along the line {at[3] - was[3]}`)
				end
			end
			-- aligned along the line: the root never turns, the back does not either
			local root = pose.Root
			t.truthy(root == nil or root[2] == 0, `{why}: the root turns`)
			local yaw = 0
			for _, b in { "Hips", "Spine1", "Spine2", "Spine3", "Chest" } do
				local r = pose[b]
				yaw += if r then r[2] else 0
			end
			t.truthy(math.abs(yaw) <= 0.01, `{why}: the back turns {yaw}`)
			-- and the tail is carried over the line, swinging a little either side of it (never left hanging off
			-- to one side as the clip holds it)
			local tip = W.Tail8.tip[1]
			t.truthy(math.abs(tip) <= 0.3, `{why}: the tail's tip {tip} studs off the line`)
			return worst
		end
		for _, rig in { "squirrel", "rodent" } do
			local st = Liveliness.new(23, rig)
			local dt = 1 / 60
			local now = 0
			local function frames(seconds: number, each: ((pose: Liveliness.Pose) -> ())?)
				for _ = 1, math.floor(seconds / dt + 0.5) do
					now += dt
					local pose =
						Liveliness.step(st, input({ mode = "rail", perch = "wire", stance = 1, time = 200 + now }), dt)
					if each then
						each(pose)
					end
				end
			end
			frames(2.5)
			local worst = 0
			local seen: { [string]: boolean } = {}
			-- every action a wire allows, at its fullest and on the way in and out ...
			for _, action in Idle.ACTIONS do
				if Idle.weight("wire", action) > 0 then
					Idle.play(st.idle, action)
					st.idle.length = Idle.LENGTH[action][2]
					frames(Idle.LENGTH[action][2] + 0.8, function(pose)
						if st.idle.action then
							seen[st.idle.action] = true
						end
						worst = math.max(worst, check(pose, `{rig} {action}`))
					end)
				end
			end
			-- ... and a minute of it choosing its own
			frames(60, function(pose)
				worst = math.max(worst, check(pose, `{rig} on its own`))
			end)
			for _, action in Idle.ACTIONS do
				t.eq(seen[action] == true, Idle.weight("wire", action) > 0, `{action} on a wire`)
			end
			t.truthy(worst > 0.02, `(the paws are where the line is: {worst} studs either side at most)`)
		end
		-- a branch draws them in most of the way; open ground leaves them where the clip puts them
		local st = Liveliness.new(23)
		local pose: Liveliness.Pose = {}
		for i = 1, 180 do
			pose = Liveliness.step(st, input({ mode = "rail", perch = "branch", stance = 1, time = i / 60 }), 1 / 60)
		end
		local branch = fk(pose)
		t.truthy(math.abs(branch.BackL_Toe.tip[1]) < 0.1 and math.abs(branch.BackL_Toe.tip[1]) > 0.04)
		st = Liveliness.new(23)
		for i = 1, 180 do
			pose = Liveliness.step(st, input({ mode = "ground", stance = 1, time = i / 60 }), 1 / 60)
		end
		t.truthy(pose.BackL_Upper == nil or math.abs(pose.BackL_Upper[3]) < 1e-9, "on the ground the paws stay wide")
	end)

	t.test("onto a wire: it lands, the Idle clip comes in, the paws come onto the line without a snap", function()
		local st = Liveliness.new(3, "rodent")
		local dt = 1 / 240
		local last: number? = nil
		local lastV = 0
		local worstV, worstA = 0, 0
		local firstAction: number? = nil
		for i = 1, 240 * 4 do
			local now = i * dt
			local air = now < 0.5
			-- the Idle clip crosses in over HERO.fade once it stands (heroTracks); the body rolls a little with the
			-- wire's sag as it settles
			local stance = math.clamp((now - 0.7) / AnimationDriver.HERO.fade, 0, 1)
			local speed = if air then 12 elseif now < 0.7 then 12 * (0.7 - now) / 0.2 else 0
			local pose = Liveliness.step(
				st,
				input({
					speed = speed,
					pace = speed,
					vy = if air then -8 else 0,
					mode = if air then "air" else "rail",
					perch = if air then nil else "wire",
					stance = stance,
					roll = if air then 0 else 0.06 * math.sin(now * 3),
					time = now,
				}),
				dt
			)
			local up = pose.BackL_Upper
			local z = if up then up[3] else 0
			if last then
				local v = (z - last) / dt
				worstV = math.max(worstV, math.abs(v))
				worstA = math.max(worstA, math.abs(v - lastV) / dt)
				lastV = v
			end
			last = z
			if firstAction == nil and st.idle.action then
				firstAction = now
			end
		end
		-- the hind leg's swing in comes with the clip's own cross-fade (eased at its ends), never faster
		local A = Liveliness.P.perch.adduct.hind[3]
		t.truthy(worstV <= 1.55 * A / AnimationDriver.HERO.fade, `the paws come in at {worstV} rad/s`)
		t.truthy(worstA < 400, `({worstA} rad/s2 as the fade starts and ends)`)
		-- and nothing of the repertoire starts until it has settled
		t.truthy(firstAction ~= nil and (firstAction :: number) > 1.2, `the first action at {firstAction} s`)
	end)

	t.test("the Spicy Rodent's twitches are calmed on a perch at rest, and are as they were elsewhere", function()
		for _, now in { 10, 33.3, 71.9, 123.4 } do
			t.deepEq(Creep.pose(now, 7, 0.6), Creep.pose(now, 7, 0.6, 0), "no hush: Creep as it was")
		end
		local loud, quiet = 0, 0
		local whipLoud, whipQuiet = 0, 0
		for i = 1, 60 * 300 do
			local now = i / 60
			local a, b = Creep.pose(now, 7), Creep.pose(now, 7, 1, 1)
			loud, quiet = math.max(loud, math.abs(a.spine)), math.max(quiet, math.abs(b.spine))
			whipLoud, whipQuiet = math.max(whipLoud, math.abs(a.tail[4])), math.max(whipQuiet, math.abs(b.tail[4]))
		end
		t.truthy(quiet <= loud * (1 - Creep.HUSH.shudder) + 1e-9 and loud > 0.03, `shudder {quiet} against {loud}`)
		t.truthy(whipQuiet <= whipLoud * (1 - Creep.HUSH.whip) + 1e-9, `whip {whipQuiet} against {whipLoud}`)
		-- Liveliness says how settled it is: a perch, standing
		local st = Liveliness.new(5, "rodent")
		for i = 1, 600 do
			Liveliness.step(st, input({ mode = "rail", perch = "wire", time = i / 60 }), 1 / 60)
		end
		t.truthy(Liveliness.hush(st) > 0.98)
		t.near(Liveliness.twitch(st), 1 - Liveliness.P.perch.calmSnap, 0.02, "most of a head jerk is taken out")
		local ground = Liveliness.new(5, "rodent")
		for i = 1, 600 do
			Liveliness.step(ground, input({ time = i / 60 }), 1 / 60)
		end
		t.eq(Liveliness.hush(ground), 0)
		t.near(Liveliness.twitch(ground), 1, 1e-9, "on open ground it jerks as it did")
		-- heroLayers passes it on
		local now = 55.5
		local layers = AnimationDriver.heroLayers("rodent", now, 5, st)
		local creep = Creep.pose(now, 5, Liveliness.twitch(st), Liveliness.hush(st))
		t.near(layers.Jaw[1], -creep.jaw, 1e-12)
	end)

	t.test("the driver holds the Idle clip at its first frame on a narrow perch", function()
		t.eq(AnimationDriver.perched("wire"), true)
		t.eq(AnimationDriver.perched("branch"), true)
		t.eq(AnimationDriver.perched("roof"), true)
		t.eq(AnimationDriver.perched("ground"), false)
		t.eq(AnimationDriver.perched("hollow"), false)
		t.eq(AnimationDriver.perched(nil), false)
		t.eq(AnimationDriver.heroRate("Idle", 0, nil, 3, nil, true), 0, "it starts there and stays")
		t.eq(AnimationDriver.heroRate("Idle", 0, nil, 3, nil, false), 1)
		t.eq(AnimationDriver.heroRate("Idle", 0, nil, 3), 1)
		t.eq(AnimationDriver.heroIdle(0, 3, true), 0)
		t.eq(AnimationDriver.heroIdle(2.99, 3, true), 0, "(the loop closes on the first frame)")
		t.eq(AnimationDriver.heroIdle(1.4, 3, true), 1, "one that came onto a perch mid-loop plays on to its end")
		t.eq(AnimationDriver.heroIdle(1.4, 3, false), 1)
		t.eq(AnimationDriver.heroIdle(0, 3, false), 1)
		-- the sample carries where it pauses and how much of the Idle clip shows; the controller's word wins
		local cf = {
			X = 0,
			Y = 0,
			Z = 0,
			ToOrientation = function(_self)
				return 0, 0, 0
			end,
		}
		local s = AnimationDriver.liveSample(cf, 0, "ground", nil, 1, false, "wire", 0.5)
		t.eq(s.perch, "wire")
		t.eq(s.stance, 0.5)
		local held = AnimationDriver.liveSample(
			cf,
			0,
			"rail",
			{ moveSpeed = 0, cadence = 0, climb = 0, perch = "roof" },
			1,
			false,
			"wire"
		)
		t.eq(held.perch, "roof")
	end)

	t.test("a body not held here: the route under its feet", function()
		local records = {
			{
				id = 1,
				name = "a phone line",
				kind = "wire",
				points = { { 0, 20, 0 }, { 0, 20, -40 } },
				length = 40,
				surfaceRadius = 0.1,
			},
			{
				id = 2,
				name = "an oak",
				kind = "trunk",
				points = { { 30, 0, 0 }, { 30, 30, 0 } },
				length = 30,
				surfaceRadius = 2,
			},
			{
				id = 3,
				name = "a bough",
				kind = "branch",
				points = { { 60, 10, 0 }, { 60, 10, -20 } },
				length = 20,
				surfaceRadius = 0.5,
			},
		}
		local registry = Registry.fromRecords(records :: any, 1)
		local rail = { registry = registry, index = SpatialIndex.build(registry) }
		local kind, hollow = ClientWorld.perchOn(rail, nil, 0, 20.08, -10)
		t.eq(kind, "wire")
		t.eq(hollow, false)
		t.eq(ClientWorld.perchOn(rail, nil, 0, 20.55, -10), "wire", "where the server draws a body on a wire")
		t.eq(ClientWorld.perchOn(rail, nil, 1.5, 20.08, -10), nil, "beside the line")
		t.eq(ClientWorld.perchOn(rail, nil, 0, 18, -10), nil, "under it")
		t.eq(ClientWorld.perchOn(rail, nil, 30, 5, 0), nil, "a trunk is not stood on")
		t.eq(ClientWorld.perchOn(rail, nil, 60, 11.25, -5), "branch")
		local _, inside = ClientWorld.perchOn(rail, function(id: number): string?
			return if id == 3 then "hollow.H1" else nil
		end, 60, 11.25, -5)
		t.eq(inside, true)
		t.eq(ClientWorld.perchOn(nil, nil, 0, 20.08, -10), nil, "no rail world yet")
	end)
end
