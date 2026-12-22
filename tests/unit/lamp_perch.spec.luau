--!strict
-- A light post's top (owner D57, 2026-12-22: "fix the light post, climving up and then turning horizontal on top"):
-- Movement/SquirrelVisual's perch over the compiled climbs (Shared/World/LampPosts: the climb's `perch`), the real motor
-- and the drawn pose frame by frame, on open ground at each post's foot (no bake needed). Until D57 the body stayed in
-- the climbing pose at the top, on end in the air beside the finial with its whole body over the post.
--   * which tops can be stood on: the street lamps' ball finial, the kit lamps' finial; not a porch light's lantern or
--     the forecourt's globe; no tree trunk and no other route carries a perch;
--   * W up a post from each side: nose up the post, then over the top: the drawn feet on the finial's top over the axis,
--     level, looking along the arm (unless it is behind) or the way it came up, still (no stride in place); never in
--     the post on the way; no drawn jump, pitch or heading pop on any frame;
--   * S from the top: back over the edge and down the bark, nose up, to the foot; Q lets go;
--   * Space from the top: off it without a flip or a cut; A/D and W from the top: onto the arm, level, eased;
--   * a tree trunk's top is drawn as before (the climbing pose).
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local LampPosts = require("@shared/World/LampPosts")
local RailWorld = require("@shared/Movement/RailWorld")
local Registry = require("@shared/Routes/Registry")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local SquirrelVisual = require("@shared/Movement/SquirrelVisual")
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local P = SquirrelVisual.params

local function shortest(a: number): number
	return math.atan2(math.sin(a), math.cos(a))
end

-- the drawn feet, pose and cut, and how far the motor's own point moved in the frame
type Frame = { x: number, y: number, z: number, pitch: number, yaw: number, snapped: boolean, travel: number }

return function(t)
	local d = Data.default()
	local rail = RailWorld.build(d)
	local reg = rail.registry
	local compiled = d:module("LampPosts") :: any
	local doc = serde.decode("json", fs.readFile("data/lamp_posts.json"))
	local postOf: { [string]: any } = {}
	for _, p in doc.posts do
		postOf[p.id] = p
	end

	-- a motor world of the real routes over flat ground at `ground`
	local function worldAt(ground: number): SquirrelMotor.World
		return {
			registry = rail.registry,
			index = rail.index,
			graph = rail.graph,
			trampolines = rail.trampolines,
			groundAt = function()
				return ground
			end,
		} :: any
	end

	t.test("the tops that can be stood on: the lamps' finials, not a lantern or a globe; no other route", function()
		local counts = { plan = 0, kit = 0, none = 0 }
		for _, p in compiled.posts do
			local post = postOf[p.id]
			local climb = reg:get(p.climb) :: Registry.Route
			local top = reg:pointAt(climb, 1).y
			local name = string.match(post.path, "[^/]+$") :: string
			if string.sub(name, 1, 5) == "Post_" then
				counts.plan += 1
				t.near(top + (climb.perch :: number), post.top + LampPosts.C.perchTops.plan, 1e-3, p.id)
			elseif name == "Post" then
				counts.kit += 1
				t.near(top + (climb.perch :: number), post.top + LampPosts.C.perchTops.kit, 1e-3, p.id)
			else
				counts.none += 1
				t.eq(climb.perch, nil, `{p.id}: something sits on its top`)
			end
		end
		print(`      perches: {counts.plan} street lamps, {counts.kit} kit lamps; {counts.none} posts without one`)
		t.truthy(counts.plan >= 140 and counts.kit >= 10 and counts.none == 4, "every kind found")
		for _, r in reg:all() do
			if r.origin ~= "lampPost" then
				t.eq(r.perch, nil, `{r.name}: a perch`)
			end
		end
		-- the shares: the feet are at the top before they go in over it; all three reach 1
		local rise, over = SquirrelVisual.perchShares(P.perchOver)
		t.near(over, 0, 1e-12)
		t.truthy(rise > 0.95, `risen {rise} when going over`)
		local _, _, tip0 = SquirrelVisual.perchShares(P.perchTip)
		t.near(tip0, 0, 1e-12)
		local tip
		rise, over, tip = SquirrelVisual.perchShares(1)
		t.truthy(rise == 1 and over == 1 and tip == 1)
	end)

	-- one post of each kind (and the porch light, which keeps the climbing pose)
	local picks: { any } = {}
	local wanted = {
		{ "street lamp with an arm", "^town:rd_" },
		{ "Chapel Street (no arm)", "^attractions:xs_chapel" },
		{ "Bowl Lane kit lamp", "^bowl_lane:" },
		{ "Lift Road kit lamp", "^skylift:" },
		{ "porch light (a lantern on top)", "porch_light$" },
	}
	for _, wnt in wanted do
		for _, p in compiled.posts do
			if string.match(p.id, wnt[2]) then
				table.insert(picks, { label = wnt[1], routes = p, post = postOf[p.id] })
				break
			end
		end
	end

	-- drive(post, side, script): the motor and the drawn pose at 60 Hz from beside the post (side: radians round it),
	-- the camera looking at the post; script(f, s) -> input or nil to stop. Returns the frames drawn.
	local function drive(pick: any, side: number, script: (f: number, s: SquirrelMotor.State, inp: any) -> any?)
		local post = pick.post
		local foot = reg:pointAt(reg:get(pick.routes.climb) :: Registry.Route, 0)
		local w = worldAt(foot.y)
		local dx, dz = math.sin(side), math.cos(side)
		local s = SquirrelMotor.new(post.x + dx * 1.6, foot.y, post.z + dz * 1.6)
		s.yaw = side + math.pi
		local v = SquirrelVisual.new()
		local frames: { Frame } = {}
		for f = 1, 60 * 12 do
			local inp = SquirrelMotor.idleInput(math.atan2(dx, dz))
			local got = script(f, s, inp)
			if got == nil then
				break
			end
			local x0, y0, z0 = s.x, s.y, s.z
			SquirrelMotor.step(s, got, 1 / 60, w)
			local snapped = SquirrelVisual.frame(v, s, w, 1 / 60)
			table.insert(frames, {
				x = v.x,
				y = v.y,
				z = v.z,
				pitch = v.pitch,
				yaw = v.yaw or 0,
				snapped = snapped,
				travel = math.sqrt((s.x - x0) ^ 2 + (s.y - y0) ^ 2 + (s.z - z0) ^ 2),
			})
		end
		return frames, s, v
	end

	-- smooth: no drawn jump, pitch or heading pop on any frame after the first. The drawn move is counted beyond what the
	-- motor's own point travelled in the frame and the frame before (the drawn point trails it), so a climb, a leap and
	-- a fall count only what the drawing adds
	local function smoothly(frames: { Frame }, what: string, yawMax: number?, moveMax: number?)
		local worstMove, worstPitch, worstYaw = 0, 0, 0
		for i = 3, #frames do
			local a, b = frames[i - 1], frames[i]
			t.falsy(b.snapped, `{what}: cut at frame {i}`)
			local moved = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2)
			worstMove = math.max(worstMove, moved - math.max(b.travel, a.travel))
			worstPitch = math.max(worstPitch, math.abs(b.pitch - a.pitch))
			worstYaw = math.max(worstYaw, math.abs(shortest(b.yaw - a.yaw)))
		end
		-- (12 studs a second beyond the motor's own pace, 18 going down off a top: the motor does not wait while the body
		-- comes back over the edge; the pitch no quicker than a trunk's mount, whose first frame
		-- turns 0.83 rad x (1 - exp(-16 / 60)) = 0.19 rad; the heading never turns going over the top; off a post a
		-- leap turns it round in the air as off any trunk, 0.73 rad in its first frame: yawMax)
		print(
			string.format(
				"      %s: drawn move %.3f st, pitch %.3f, yaw %.3f rad a frame at worst",
				what,
				worstMove,
				worstPitch,
				worstYaw
			)
		)
		t.truthy(worstMove < (moveMax or 0.2), `{what}: drawn move {worstMove} studs in a frame beyond the motor's`)
		t.truthy(worstPitch < 0.25, `{what}: pitch {worstPitch} rad in a frame`)
		t.truthy(worstYaw < (yawMax or 0.01), `{what}: heading {worstYaw} rad in a frame`)
		return worstMove, worstPitch, worstYaw
	end

	-- never in the post: wherever the drawn feet are under the post's drawn top, they are outside its bark
	local function outsidePost(frames: { Frame }, post: any, what: string)
		for i, fr in frames do
			local out = math.sqrt((fr.x - post.x) ^ 2 + (fr.z - post.z) ^ 2)
			if fr.y < post.top - 0.02 then
				t.truthy(
					out >= post.radius - 0.02,
					`{what}: frame {i} feet {out} from the axis, {post.top - fr.y} under the top`
				)
			end
		end
	end

	t.test("W up a post from each side: nose up the post, then over the top and standing on it, level", function()
		Height.configure(d:module("TerrainExtensions"))
		local report = {}
		for _, pick in picks do
			local climb = reg:get(pick.routes.climb) :: Registry.Route
			local top = reg:pointAt(climb, 1)
			for q = 0, 3 do
				local side = q * math.pi / 2 + 0.3
				local what = `{pick.label} from {q * 90 + 17} deg`
				local upAt: number? = nil
				local frames, s, v = drive(pick, side, function(f, st, inp)
					inp.fw = 1
					if st.routeId == climb.id and st.railT >= 1 then
						upAt = upAt or f
						if f > (upAt :: number) + 60 then
							return nil
						end
					end
					return inp
				end)
				t.eq(s.routeId, climb.id, `{what}: on the climb`)
				t.truthy(upAt ~= nil, `{what}: up to the top`)
				smoothly(frames, what)
				outsidePost(frames, pick.post, what)
				-- half way up: nose up the post, the feet on its bark
				local mid = frames[math.floor((upAt or #frames) / 2) + 10]
				-- (a short post's middle is still under the full grip's height: SquirrelVisual.trunkPitch)
				local gripped = mid.y - reg:pointAt(climb, 0).y > P.gripHigh + 0.5
				t.truthy(mid.pitch > (if gripped then 1.5 else 1.1), `{what}: nose up mid-climb ({mid.pitch})`)
				local midOut = math.sqrt((mid.x - top.x) ^ 2 + (mid.z - top.z) ^ 2)
				-- (while it still leans, its feet stand off the bark by the fore paws' reach: SquirrelVisual.foreReach)
				local reach = pick.post.radius + 0.2 + P.foreReach * math.max(math.cos(mid.pitch), 0)
				t.truthy(midOut < reach, `{what}: on the bark mid-climb ({midOut})`)
				local fin = frames[#frames]
				if climb.perch == nil then
					-- a lantern over the top: still in the climbing pose, under it
					t.near(v.perch, 0, 1e-12)
					t.truthy(fin.pitch > 1.1, `{what}: the climbing pose under the lantern ({fin.pitch})`)
					continue
				end
				-- a second later: on the top
				t.near(v.perch, 1, 1e-12, what)
				t.truthy(math.abs(fin.pitch) < 0.01, `{what}: level on the top ({fin.pitch})`)
				t.truthy(math.sqrt((fin.x - top.x) ^ 2 + (fin.z - top.z) ^ 2) < 0.02, `{what}: over the axis`)
				t.near(fin.y, top.y + (climb.perch :: number), 0.02, `{what}: feet on the finial's top`)
				t.eq(v.moveSpeed, 0, `{what}: still with W held`)
				t.eq(v.cadence, 0)
				t.truthy(v.climb < 0.01, `{what}: no climb pose`)
				-- looking the way it came up, over the far side (its heading never turned on the way over)
				local came = SquirrelVisual.trunkYaw(s.trunkNormalX, s.trunkNormalZ)
				t.truthy(math.abs(shortest(fin.yaw - came)) < 0.01, `{what}: heading {fin.yaw}, want {came}`)
				-- how long it took to come over: the perch at its pace
				local overAt = #frames
				for i = #frames, 1, -1 do
					if math.abs(frames[i].pitch) > 0.05 then
						overAt = i + 1
						break
					end
				end
				table.insert(report, `{pick.label}: level {(overAt - (upAt :: number)) / 60} s after the top`)
			end
		end
		Height.configure(nil)
		print("      " .. table.concat(report, "; ", 1, math.min(#report, 6)))
	end)

	t.test("from the top: S back over the edge and down the bark to the foot, Q lets go", function()
		Height.configure(d:module("TerrainExtensions"))
		for _, pick in picks do
			local climb = reg:get(pick.routes.climb) :: Registry.Route
			if climb.perch == nil then
				continue
			end
			local phase, at = "up", 0
			local downFrames: { Frame } = {}
			local frames, s = drive(pick, 0.3, function(f, st, inp)
				if phase == "up" then
					inp.fw = 1
					if st.railT >= 1 then
						phase, at = "sit", f
					end
				elseif phase == "sit" then
					if f > at + 45 then
						phase, at = "down", f
					end
				elseif phase == "down" then
					inp.fw = -1
					if st.railT <= 0 then
						phase = "drop"
					end
				elseif phase == "drop" then
					inp.drop = true
					phase = "falling"
				elseif phase == "falling" then
					if st.grounded then
						return nil
					end
				end
				return inp
			end)
			for i = at, #frames do
				table.insert(downFrames, frames[i])
			end
			t.eq(phase, "falling", `{pick.label}: down and off`)
			t.truthy(s.grounded and s.routeId == nil, `{pick.label}: on the ground`)
			smoothly(frames, `{pick.label} up, down and off`, nil, 0.3)
			outsidePost(frames, pick.post, `{pick.label} down`)
			-- half a second down: nose up again, on the bark
			local fr = downFrames[30]
			t.truthy(fr.pitch > 1.5, `{pick.label}: nose up going down ({fr.pitch})`)
			local out = math.sqrt((fr.x - pick.post.x) ^ 2 + (fr.z - pick.post.z) ^ 2)
			t.truthy(out < pick.post.radius + 0.2, `{pick.label}: on the bark going down ({out})`)
		end
		Height.configure(nil)
	end)

	t.test("from the top: a leap goes off without a flip or a cut; A/D and W take the arm, level", function()
		Height.configure(d:module("TerrainExtensions"))
		for _, pick in picks do
			local climb = reg:get(pick.routes.climb) :: Registry.Route
			if climb.perch == nil then
				continue
			end
			-- Space
			local phase, at = "up", 0
			local frames, s = drive(pick, 0.3, function(f, st, inp)
				if phase == "up" then
					inp.fw = 1
					if st.railT >= 1 then
						phase, at = "sit", f
					end
				elseif phase == "sit" then
					if f > at + 45 then
						phase, at = "leap", f
						inp.leap = true
					end
				elseif phase == "leap" then
					if st.grounded or (st.routeId ~= nil and f > at + 5) then
						return nil
					end
				end
				return inp
			end)
			t.eq(phase, "leap", pick.label)
			t.truthy(s.routeId == nil or s.grounded or s.routeId ~= climb.id, `{pick.label}: off the top`)
			smoothly(frames, `{pick.label} leap`, 0.8)
			local worst = 0
			for i = at, math.min(at + 20, #frames) do
				worst = math.max(worst, math.abs(frames[i].pitch))
			end
			t.truthy(worst < 0.05, `{pick.label}: no flip leaving the top ({worst} rad)`)
			-- A/D and W onto the arm
			local armId = pick.routes.arm
			if armId == nil then
				continue
			end
			local fork = rail.graph:forkOf(armId) :: any
			local view = math.atan2(-fork.outward.z, fork.outward.x) -- the arm off to the right
			phase = "up"
			local onArm = 0
			local frames2, s2 = drive(pick, 0.3, function(f, st, inp)
				if phase == "up" then
					inp.fw = 1
					if st.railT >= 1 then
						phase, at = "sit", f
					end
				elseif phase == "sit" then
					if f > at + 45 then
						phase = "pick"
					end
				elseif phase == "pick" then
					inp.cameraYaw = view
					if st.pendingFork == armId then
						phase, at = "go", f
					else
						inp.choose = 1
					end
				elseif phase == "go" then
					-- (from the top W has nothing to pass: a step down, then W up past the fork takes it, as on a tree)
					inp.cameraYaw = view
					inp.fw = if f < at + 15 then -1 else 1
					if st.routeId == armId then
						onArm += 1
						if onArm > 30 then
							return nil
						end
					elseif f > at + 120 then
						return nil
					end
				end
				return inp
			end)
			t.eq(s2.routeId, armId, `{pick.label}: onto the arm from the top`)
			-- (smooth until the fork is taken; the bough's own mount is drawn as on any tree)
			local before: { Frame } = {}
			for i = 1, at + 14 do
				table.insert(before, frames2[i])
			end
			smoothly(before, `{pick.label} off the top to the fork`)
			local fin = frames2[#frames2]
			t.truthy(math.abs(fin.pitch) < 0.05, `{pick.label}: level on the arm ({fin.pitch})`)
		end
		Height.configure(nil)
	end)

	t.test("a tree trunk's top is drawn as before: the climbing pose", function()
		Height.configure(d:module("TerrainExtensions"))
		local checked = 0
		for _, r in reg:all() do
			if r.kind ~= "trunk" or r.origin == "lampPost" or r.enclosure ~= nil then
				continue
			end
			local foot = reg:pointAt(r, 0)
			local w = worldAt(foot.y)
			local s = SquirrelMotor.new(foot.x, foot.y, foot.z)
			s.routeId, s.railT, s.railDir = r.id, 0.999, 1
			s.trunkNormalX, s.trunkNormalZ = 0, 1
			local p = reg:pointAt(r, 0.999)
			s.x, s.y, s.z = p.x, p.y, p.z
			s.grounded = false
			local v = SquirrelVisual.new()
			for _ = 1, 30 do
				SquirrelVisual.frame(v, s, w, 1 / 60)
			end
			t.eq(v.perch, 0, r.name)
			t.eq(SquirrelVisual.perchTarget(r, 1), 0, r.name)
			if p.y - Height.at(p.x, p.z) > 3 then
				t.near(v.pitch, P.trunkPitchHigh, 1e-6, `{r.name}: nose up at its top`)
			end
			checked += 1
			if checked >= 40 then
				break
			end
		end
		Height.configure(nil)
		t.truthy(checked >= 40, `{checked} trunks`)
	end)
end
