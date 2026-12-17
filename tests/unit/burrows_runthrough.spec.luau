--!strict
-- The gopher burrows run through on the real motor (BRIEF_ADDENDUM D53: "squirrels can traverse them"; Shared/World/
-- BurrowLayout on the enclosed-run contract, Shared/Routes/Enclosure): the routes as Shared/Data has them, the bake's
-- lining (tools/bake/burrows/Build) and the carved ground (tests/lib/BurrowWorld) loaded by tests/lib/BakedWorld, the
-- real SquirrelMotor driven with scripted keys (the view following the body, as the tunnel camera does), the game's
-- world clamp, and the envelope the server's MoveValidator applies to every frame.
--   in at every mouth by walking into it from its door on the grass (a "ground" mouth: no E, no jump)
--   out at every other mouth of its network: from every mouth, W held and A or D pressed as each junction comes up,
--   the body comes out of each of the others on its feet
--   a dead end (a room's far wall) stops the run; W with the view turned round runs back and out
--   nothing through walls: no frame of any run breaks the motor's envelope; the run stays in its network's space
local Data = require("@shared/Data")
local BurrowLayout = require("@shared/World/BurrowLayout")
local Height = require("@shared/World/Height")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local BakedWorld = require("@tests/lib/BakedWorld")
local BurrowWorld = require("@tests/lib/BurrowWorld")

type State = SquirrelMotor.State
type Mouth = BurrowLayout.Mouth

return function(t)
	local data = Data.default()
	local layout = BurrowLayout.default() :: BurrowLayout.Layout
	local baked = BurrowWorld.build(layout)
	local w = baked:motorWorld(data)
	local reg = w.registry

	-- the A/D presses tried at the junctions: none, then every one and every pair (a way crosses two junctions at most)
	local PICKS: { { number } } = { {} }
	for _, a in { -1, 1 } do
		table.insert(PICKS, { a })
		for _, b in { -1, 1 } do
			table.insert(PICKS, { a, b })
		end
	end

	type Run = {
		trace: BakedWorld.Trace,
		state: State,
		entered: boolean,
		outAt: Mouth?,
		deadEnds: number,
		turned: boolean,
		strayed: boolean, -- on a route of another space
	}

	-- From mouth `m`'s door on the grass, facing in, W held with the view following the body; picks[k] pressed (A -1,
	-- D +1) as the body comes onto the k-th run that has a fork. With `turnBack`, stopped on a run (a dead end) the
	-- view turns round once. Ends out on the grass (or after 30 s).
	local function run(m: Mouth, picks: { number }, turnBack: boolean?): Run
		local net = layout.network(m.net) :: BurrowLayout.Network
		local dx, dz = m.door[1], m.door[3]
		local s = SquirrelMotor.new(dx, baked.groundAt(dx, dz, m.door[2] + 1), dz)
		s.yaw = math.atan2(-m.out.x, -m.out.z)
		local entered, strayed, turned = false, false, false
		local lastRoute: number? = nil
		local k = 0
		local still = 0
		local turn = 0
		local px, pz = s.x, s.z
		local trace = BakedWorld.drive(w, s, 60 * 30, function(_f: number, st: State): SquirrelMotor.Input
			local fields: { [string]: any } = { fw = 1 }
			local yaw = st.yaw
			if st.routeId ~= lastRoute then
				lastRoute = st.routeId
				local r = if st.routeId then reg:get(st.routeId) :: any else nil
				if r and r.enclosure and r.enclosure.forks and #r.enclosure.forks > 0 then
					k += 1
					local pick = picks[k]
					if pick and pick ~= 0 then
						fields.choose = pick
					end
				end
			end
			if st.routeId and (st.x - px) ^ 2 + (st.z - pz) ^ 2 < 1e-6 then
				still += 1
			else
				still = 0
			end
			px, pz = st.x, st.z
			if turnBack and not turned and still >= 10 then
				turned, turn = true, 20
			end
			if turn > 0 then
				turn -= 1
				yaw += math.pi
			end
			return BakedWorld.keys(BakedWorld.cameraYawToward(math.sin(yaw), math.cos(yaw)), fields)
		end, {
			validator = true,
			stop = function(st: State, f: number)
				if st.routeId then
					if layout.spaceOf(st.routeId) == net.space then
						entered = true
					else
						strayed = true
					end
				end
				return f > 2 and entered and st.routeId == nil and st.grounded
			end,
		})
		local outAt: Mouth? = nil
		if entered and s.routeId == nil then
			local near, d = layout.nearestMouth(s.x, s.z, 8, m.net)
			if near and d <= 8 then
				outAt = near
			end
		end
		return {
			trace = trace,
			state = s,
			entered = entered,
			outAt = outAt,
			deadEnds = BakedWorld.count(trace, "railEnd"),
			turned = turned,
			strayed = strayed,
		}
	end

	local function withGame(fn: () -> ())
		BurrowWorld.withGround(function()
			-- the game's clamp, grown by the terrain extensions (Client/World/ClientWorld): the beach and the estates
			local ww: any = w
			ww.clamp = Height.worldClamp()
			fn()
		end)
	end

	t.test("in at every mouth by walking into it from its door on the grass", function()
		withGame(function()
			for _, m in layout.mouths do
				local r = run(m, {})
				t.truthy(r.entered, `{m.id}: walked in`)
				t.eq(r.trace.violations, 0, `{m.id}: inside the envelope`)
				t.falsy(r.strayed, `{m.id}: never on another space's route`)
			end
		end)
	end)

	t.test(
		"from every mouth, out of every other mouth of its network on its feet (W, A or D at the junctions)",
		function()
			withGame(function()
				for _, net in layout.networks do
					local mouths = layout.mouthsOf(net.id)
					for _, a in mouths do
						local reached: { [string]: boolean } = {}
						for _, picks in PICKS do
							local r = run(a, picks)
							local tag = `{a.id} [{table.concat(picks, ",")}]`
							t.eq(r.trace.violations, 0, `{tag}: inside the envelope`)
							t.falsy(r.strayed, `{tag}: stays in {net.space}`)
							if r.outAt then
								reached[(r.outAt :: Mouth).id] = true
								t.eq(BakedWorld.count(r.trace, "emerge"), 1, `{tag}: one emerge`)
							end
						end
						for _, b in mouths do
							if b.id ~= a.id then
								t.truthy(reached[b.id], `{a.id} -> {b.id}: a way through`)
							end
						end
					end
				end
			end)
		end
	)

	t.test("W alone ends at a room's far wall or out of a mouth; turned round, it runs back out", function()
		withGame(function()
			local deadEnds = 0
			for _, m in layout.mouths do
				local r = run(m, {})
				if r.outAt == nil then
					deadEnds += 1
					t.truthy(r.deadEnds >= 1, `{m.id}: stopped at a dead end`)
					local route = reg:get(r.state.routeId :: number) :: any
					t.truthy(route ~= nil and route.enclosure ~= nil, `{m.id}: on a burrow run`)
					t.truthy(r.state.railT <= 1e-3 or r.state.railT >= 1 - 1e-3, `{m.id}: at the end of its run`)
					local back = run(m, {}, true)
					t.truthy(back.turned, `{m.id}: turned round`)
					t.truthy(back.outAt ~= nil, `{m.id}: and out again`)
					t.eq(back.trace.violations, 0, `{m.id}: inside the envelope`)
				end
			end
			t.truthy(deadEnds >= 1, "some way ends at a room")
		end)
	end)
end
