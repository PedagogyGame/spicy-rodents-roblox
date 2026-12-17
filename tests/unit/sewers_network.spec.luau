--!strict
-- The storm drains grown into a network (BRIEF_ADDENDUM D50: drain 4 under the old town's north half and the park;
-- Shared/World/SewerLayout over data/sewers.json, the bake tools/bake/sewers built here in memory):
--   the layout: about three times the passage the three first drains had, three chambers, six more grates in more
--   neighbourhoods, brick drains and concrete culverts, gentle grades that dip and climb, two dead-end stubs
--   every passage enclosed: its axis, its bend rooms and its chambers' floors are the drain's volume (contains)
--   every grate reachable from every other of its drain through the links and forks, each landing where it is taken
--   no grate in a road lane, a building, a pond or a pool, a player's house or on a balloon pad
--   re-entry comes up at a new grate when the old ones are crowded
--   the squirrel's room: at every chamber's crossing, every bend and every dead end a body can turn
--   round in the bake (nothing that collides in a square bigger than its box)
--   the real motor through the real bake: grate to grate across the network, the arm picked at each chamber; into
--   a dead end, held there by W, back out by S
-- The carve against the town (no box through a building or a road, the cover over every passage) is the layout
-- spec's (sewers_layout), for every drain.
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Balloon = require("@shared/Rides/Balloon")
local Data = require("@shared/Data")
local Enclosure = require("@shared/Routes/Enclosure")
local Motion = require("@shared/Routes/Motion")
local PlayerHomes = require("@shared/World/PlayerHomes")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local SewerLayout = require("@shared/World/SewerLayout")
local Town = require("@shared/World/Town")
local BakedWorld = require("@tests/lib/BakedWorld")
local Build = require("../../tools/bake/sewers/Build")

type State = SquirrelMotor.State
type Mouth = SewerLayout.Mouth

-- the three first drains' runs before D50 (P1 corner to corner both ways, P2, P3), studs
local FIRST = 2 * 91.0 + 443.9 + 398.9

-- lot types a grate must not sit in: buildings, water, the yards' pools
local NOT_IN = {
	"house",
	"pond",
	"backyard_pool",
	"estate_pool",
	"stream",
	"river",
	"fountain",
	"shop",
	"restaurant",
	"restaurant_icecream",
	"condo",
	"mall",
	"mall_shop",
	"police_station",
	"hospital",
	"guesthouse",
	"shed",
	"gas_station",
	"quay_building",
	"estate_mansion",
	"treehouse",
	"doghouse",
	"backyard_doghouse",
	"shelter_house",
	"landmark_tower",
	"storage_units",
}

return function(t)
	local data = Data.default()
	local layout = SewerLayout.default() :: SewerLayout.Layout
	local reg = data:routes()
	local art = serde.decode("json", fs.readFile("data/art/sewer_modules.json"))
	local root = Build.build(roblox, layout, art)
	local baked = BakedWorld.fromModel(root)
	local w = baked:motorWorld(data)
	local p4 = layout.pipe("P4") :: SewerLayout.Pipe

	t.test(
		"drain 4: three times the passage, three chambers, six grates, drains and culverts, dips, dead ends",
		function()
			local total = 0
			for _, r in layout.routes do
				total += (reg:get(r.id) :: any).length
			end
			print(
				string.format(
					"      every run: %.0f studs (the first three drains' %.0f: x%.2f)",
					total,
					FIRST,
					total / FIRST
				)
			)
			t.truthy(total >= 3 * FIRST, `{total} studs of runs`)
			local chambers = 0
			for _, ch in layout.chambers do
				if ch.pipe == "P4" then
					chambers += 1
					t.truthy(ch.network, ch.id)
					t.eq(#ch.ports, 4, `{ch.id}: four arms`)
				end
			end
			t.eq(chambers, 3)
			t.eq(#p4.chambers, 3)
			t.eq(#layout.mouthsOf("P4"), 6)
			local kinds: { [string]: number } = {}
			local ends = 0
			local lo, hi = math.huge, -math.huge
			for _, pass in p4.passages do
				kinds[pass.section] = (kinds[pass.section] or 0) + 1
				if pass.to == "end" then
					ends += 1
				end
				-- gentle: no stretch steeper than 1 in 12
				for i = 1, #pass.points - 1 do
					local a, b = pass.points[i], pass.points[i + 1]
					local run = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
					lo, hi = math.min(lo, a.y, b.y), math.max(hi, a.y, b.y)
					if run > 1e-6 then
						t.truthy(math.abs(b.y - a.y) / run <= 1 / 12, `route {pass.route}: grade {(b.y - a.y) / run}`)
					end
				end
			end
			t.truthy((kinds.brick or 0) >= 4 and (kinds.dry or 0) >= 2, "brick drains and concrete culverts")
			t.eq(ends, 2, "two dead-end stubs")
			t.truthy(lo <= -12 and hi >= 0, `the walkway dips to {lo} and climbs to {hi}`)
			-- the trunk dips and humps (not one flat tube)
			for _, id in { 9331, 9332 } do
				local route = reg:get(id) :: any
				local ys = {}
				for i = 0, 40 do
					table.insert(ys, reg:pointAt(route, i / 40).y)
				end
				t.truthy(math.max(table.unpack(ys)) - math.min(table.unpack(ys)) >= 2, `route {id} rises and falls`)
			end
			-- the mouths in more neighbourhoods: every new grate at least 150 studs from every other grate
			local town = Town.fromData(data)
			local districts: { [string]: boolean } = {}
			for _, m in layout.mouthsOf("P4") do
				-- (the neighbourhood: the district of the nearest lot; a lawn between lots is the town's "street")
				local best, district = math.huge, "?"
				for _, lot in town.lots do
					local d = (lot.x - m.x) ^ 2 + (lot.z - m.z) ^ 2
					if d < best then
						best, district = d, lot.district
					end
				end
				districts[district] = true
				for _, o in layout.mouths do
					if o.id ~= m.id then
						t.truthy(math.sqrt((o.x - m.x) ^ 2 + (o.z - m.z) ^ 2) >= 150, `{m.id} and {o.id}`)
					end
				end
			end
			local n = 0
			for _ in districts do
				n += 1
			end
			t.truthy(n >= 3, `drain 4's grates in {n} districts`)
		end
	)

	t.test("every passage enclosed: its axis, its bend rooms and its chambers' floors are the drain's", function()
		for _, pipe in layout.pipes do
			for _, pass in pipe.passages do
				local pts = pass.points
				for i = 1, #pts - 1 do
					local a, b = pts[i], pts[i + 1]
					local len = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
					local n = math.max(1, math.ceil(len))
					for k = 0, n do
						local f = k / n
						local x, y, z = a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f
						for _, up in { 0.2, 2.0, 4.0 } do
							t.eq(
								layout.contains(x, y + up, z),
								pass.space,
								`route {pass.route} at ({x}, {y + up}, {z})`
							)
						end
					end
				end
				for _, bend in SewerLayout.bends(pass) do
					local s = layout.data.sections[pass.section]
					for _, q in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
						local x, z = bend.x + q[1] * (s.innerHalf - 0.2), bend.z + q[2] * (s.innerHalf - 0.2)
						t.eq(
							layout.contains(x, bend.y + 1, z),
							pass.space,
							`route {pass.route}'s bend room at ({x}, {z})`
						)
					end
				end
			end
		end
		for _, ch in layout.chambers do
			local inner = layout.data.sections.brick.innerHalf - 0.2
			for _, q in { { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
				local x, z = ch.x + q[1] * inner, ch.z + q[2] * inner
				t.eq(layout.contains(x, ch.y + 1, z), ch.space, `{ch.id} floor at ({x}, {z})`)
			end
		end
	end)

	t.test(
		"every grate reachable from every other of its drain: links and forks, each landing where it is taken",
		function()
			for _, pipe in layout.pipes do
				local inPipe: { [number]: boolean } = {}
				for _, id in pipe.routes do
					inPipe[id] = true
				end
				local next: { [number]: { number } } = {}
				for _, id in pipe.routes do
					local route = reg:get(id) :: any
					local spec = route.enclosure :: Enclosure.Spec
					local list = {}
					local function hop(fromT: number, to: number, toT: number, what: string)
						t.truthy(inPipe[to], `{id} {what} -> {to}: the same drain`)
						local p, q = reg:pointAt(route, fromT), reg:pointAt(reg:get(to) :: any, toT)
						local gap = math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2)
						t.truthy(gap < 0.01, `{id} {what} -> {to}: lands where it is taken ({gap})`)
						table.insert(list, to)
					end
					if spec.atStart then
						hop(0, spec.atStart.route, spec.atStart.t, "start")
					end
					if spec.atEnd then
						hop(1, spec.atEnd.route, spec.atEnd.t, "end")
					end
					for _, f in spec.forks or {} do
						hop(f.t, f.route, f.toT, "fork")
					end
					next[id] = list
				end
				-- from each grate's run, every run of the drain (and so every grate)
				for _, m in layout.mouthsOf(pipe.id) do
					local seen: { [number]: boolean } = { [m.route] = true }
					local queue = { m.route }
					while #queue > 0 do
						local id = table.remove(queue, 1) :: number
						for _, to in next[id] do
							if not seen[to] then
								seen[to] = true
								table.insert(queue, to)
							end
						end
					end
					for _, id in pipe.routes do
						t.truthy(seen[id], `{m.id} reaches route {id}`)
					end
					for _, o in layout.mouthsOf(pipe.id) do
						t.truthy(seen[o.route], `{m.id} reaches {o.id}`)
					end
				end
			end
		end
	)

	t.test("no grate in a road lane, a building, a pond or a pool, a player's house or on a balloon pad", function()
		local town = Town.fromData(data)
		local banned: { [string]: boolean } = {}
		for _, k in NOT_IN do
			banned[k] = true
		end
		for _, m in layout.mouthsOf("P4") do
			local o = m.opening
			local col = m.column
			-- the frame (the carve column's top) and the apron round it
			local pts = {}
			for _, x in { col.x0 - 0.8, (o.x0 + o.x1) / 2, col.x1 + 0.8 } do
				for _, z in { col.z0 - 0.8, (o.z0 + o.z1) / 2, col.z1 + 0.8 } do
					table.insert(pts, { x, z })
				end
			end
			for _, q in pts do
				local x, z = q[1], q[2]
				for _, s in town.strips do
					local inside = if s.axis == "z"
						then math.abs(x - s.coord) <= s.half and z >= s.min and z <= s.max
						else math.abs(z - s.coord) <= s.half and x >= s.min and x <= s.max
					t.truthy(not inside, `{m.id} at ({x}, {z}): on {s.id} ({s.kind})`)
				end
				for _, lot in town.lots do
					if banned[lot.type] then
						local inside = math.abs(x - lot.x) <= lot.hw and math.abs(z - lot.z) <= lot.hd
						t.truthy(not inside, `{m.id} at ({x}, {z}): in {lot.id} ({lot.type})`)
					end
				end
				for _, h in PlayerHomes.HOMES do
					local inside = math.abs(x - h.x) <= h.hw + 10 and math.abs(z - h.z) <= h.hd + 10
					t.truthy(not inside, `{m.id}: by {h.lot}, a player's house`)
				end
			end
			for _, s in Balloon.STATIONS do
				t.truthy(math.sqrt((s.x - m.x) ^ 2 + (s.z - m.z) ^ 2) >= 60, `{m.id}: off the {s.name} pad`)
			end
		end
	end)

	t.test("re-entry: drain 4's grates take the rodent up when the first drains' are crowded", function()
		local crowd = {}
		for _, m in layout.mouths do
			if m.pipe ~= "P4" then
				table.insert(crowd, { m.x + 3, m.z })
			end
		end
		local up = layout.reentryMouth(2000, 400, crowd) :: Mouth
		t.eq(up.pipe, "P4", "every first drain's grate crowded: up out of drain 4")
		t.eq(up.id, "P4.LAWN", "the one nearest the town centre")
		-- dying at each of drain 4's grates: up somewhere else, far enough away
		for _, m in layout.mouthsOf("P4") do
			local r = layout.reentryMouth(m.x, m.z, {}) :: Mouth
			t.truthy(r.id ~= m.id, m.id)
			t.truthy(math.sqrt((r.x - m.x) ^ 2 + (r.z - m.z) ^ 2) >= SewerLayout.C.reentryMin, `{m.id} -> {r.id}`)
		end
	end)

	t.test("room to turn round at every chamber, bend and dead end (the bake, nothing colliding)", function()
		local AXES = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
		local lift, height = 0.15, Enclosure.BODY.height
		local function room(x: number, y: number, z: number, half: number, what: string)
			local hits = baked.overlapBox(x, y + lift + height / 2, z, AXES, { half, height / 2, half }, function(p)
				return p.collide and string.find(p.path, ".Grate.", 1, true) == nil
			end)
			local names = {}
			for _, p in hits do
				table.insert(names, p.path)
			end
			t.eq(#hits, 0, `{what}: {table.concat(names, ", ")}`)
		end
		local n = 0
		for _, ch in layout.chambers do
			-- the crossing, and the middle of the floor
			room(ch.crossing.x, ch.y, ch.crossing.z, 1.2, `{ch.id}'s crossing`)
			room(ch.x, ch.y, ch.z, 1.2, `{ch.id}'s middle`)
			n += 1
		end
		for _, pass in p4.passages do
			for _, bend in SewerLayout.bends(pass) do
				-- the walkway's corner (the route turns there)
				local route = reg:get(pass.route) :: any
				local best, bq = math.huge, nil
				for i = 0, 2000 do
					local q = reg:pointAt(route, i / 2000)
					local d = (q.x - bend.x) ^ 2 + (q.z - bend.z) ^ 2
					if d < best and math.abs(q.y - bend.y) < 0.5 then
						best, bq = d, q
					end
				end
				local q = bq :: any
				room(q.x, q.y, q.z, 1.2, `route {pass.route}'s bend`)
				n += 1
			end
			if pass.to == "end" then
				local route = reg:get(pass.route) :: any
				local q = reg:pointAt(route, 1)
				room(q.x, q.y, q.z, 1.2, `route {pass.route}'s dead end`)
				n += 1
			end
		end
		t.truthy(n >= 3 + 4 + 2, `{n} places`)
	end)

	-- E at a grate, then W along the way with the view along the run; at each chamber the arm the path takes next
	-- is picked (A or D, on its side of the view) unless it is straight on
	local function journey(fromId: string, path: { number }, frames: number): (BakedWorld.Trace, State)
		local a = layout.mouth(fromId) :: Mouth
		local s = SquirrelMotor.new(a.x, baked.groundAt(a.x, a.z, a.y + 1), a.z)
		s.yaw = math.atan2(-a.out.x, -a.out.z)
		local cam = BakedWorld.cameraYawToward(-a.out.x, -a.out.z)
		local trace = BakedWorld.drive(w, s, frames, function(f: number, st: State): SquirrelMotor.Input
			if f == 1 then
				return BakedWorld.keys(cam, { grab = true })
			end
			local fields: { [string]: any } = { fw = 1 }
			if st.routeId then
				local route = reg:get(st.routeId) :: any
				local tan = reg:tangentAt(route, math.clamp(st.railT, 0.001, 0.999))
				local tx, tz = tan.x * st.railDir, tan.z * st.railDir
				if tx * tx + tz * tz > 0.09 then
					cam = BakedWorld.cameraYawToward(tx, tz)
				end
				local i = table.find(path, st.routeId)
				local want = if i then path[i + 1] else nil
				if want and st.selectedJunction ~= want then
					-- (pressed once the key would pick it: just past a chamber its side arms are still within reach
					-- behind, Enclosure.C.linkWindow, and one on the same side would be picked first)
					for _, side in { -1, 1 } do
						local e =
							Motion.chooseExit(w :: any, route, st.railT, st.railDir, cam, side, st.selectedJunction)
						if e and e.route == want then
							fields.choose = side
						end
					end
				end
			end
			return BakedWorld.keys(cam, fields)
		end, {
			validator = true,
			stop = function(st: State, f: number)
				return f > 2 and st.routeId == nil
			end,
		})
		return trace, s
	end

	t.test(
		"the real motor through the real bake: grate to grate across the network, an arm picked at each chamber",
		function()
			local trips = {
				-- the park by the bench, the trunk past the old town chamber, up the gardens drain
				{ "P4.PARK", { 9333, 9331, 9332, 9337 }, "P4.GARDEN" },
				{ "P4.GARDEN", { 9337, 9332, 9331, 9333 }, "P4.PARK" },
				-- the stream lawn to the trampoline lawn, a side arm at both ends of the culvert
				{ "P4.STREAM", { 9334, 9331, 9336 }, "P4.LAWN" },
				-- the playground to the stop-sign lawn
				{ "P4.PLAY", { 9335, 9332, 9338 }, "P4.CORNER" },
			}
			for _, trip in trips do
				local from, path, to = trip[1] :: string, trip[2] :: { number }, trip[3] :: string
				local trace, s = journey(from, path, 60 * 120)
				local b = layout.mouth(to) :: Mouth
				t.eq(BakedWorld.count(trace, "enter"), 1, `{from}: E goes in`)
				t.eq(BakedWorld.count(trace, "emerge"), 1, `{from} -> {to}: out`)
				t.eq(trace.violations, 0, `{from} -> {to}: the server accepts every frame`)
				for _, id in path do
					t.truthy(trace.routes[id] ~= nil, `{from} -> {to}: along route {id}`)
				end
				t.truthy(s.grounded and s.routeId == nil, `{to}: on its feet`)
				t.truthy(math.sqrt((s.x - b.x) ^ 2 + (s.z - b.z) ^ 2) < 1.0, `{from} -> {to}: out at {to}`)
				print(string.format("      %s -> %s: %.1f s", from, to, trace.seconds))
			end
		end
	)

	t.test("a dead end: W holds the body at its wall, S turns it back to the chamber", function()
		for _, trip in { { "P4.STREAM", { 9334, 9339 } }, { "P4.CORNER", { 9338, 9340 } } } do
			local from, path = trip[1] :: string, trip[2] :: { number }
			local stub = path[2]
			local trace, s = journey(from, path, 60 * 40)
			t.eq(trace.violations, 0, `{from}: the server accepts every frame`)
			t.eq(s.routeId, stub, `{from}: in the stub`)
			t.truthy(s.railT > 0.97, `{from}: at the wall ({s.railT})`)
			-- W on: stays there, in the drain
			local route = reg:get(stub) :: any
			local tan = reg:tangentAt(route, 0.99)
			local on = BakedWorld.cameraYawToward(tan.x, tan.z)
			local held = BakedWorld.drive(w, s, 60, function(): SquirrelMotor.Input
				return BakedWorld.keys(on, { fw = 1 })
			end, { validator = true })
			t.eq(s.routeId, stub, `{from}: W at the wall keeps it there`)
			t.eq(held.violations, 0)
			-- S: back along the stub toward the chamber
			local t0 = s.railT
			local back = BakedWorld.drive(w, s, 60, function(): SquirrelMotor.Input
				return BakedWorld.keys(on, { fw = -1 })
			end, { validator = true })
			t.eq(back.violations, 0)
			t.truthy(s.routeId == stub and s.railT < t0 - 0.2, `{from}: S turns back ({t0} -> {s.railT})`)
		end
	end)
end
