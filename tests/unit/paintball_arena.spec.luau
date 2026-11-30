--!strict
-- The paintball arena as data (checklist PB-5; decision D3): WBLW Channel 7 as ArenaData.build() returns it, with
-- the annex north of it and the walkways that join the two (decision D46).
-- The contract's own spec (paintball_contract.spec.luau) runs Arena.check on it and pins the bones every lane
-- relies on; this spec is the arena lane's: the fast ball test and walking surface give the reference's
-- answers, the building is the same for both teams, a ball never leaves it, low cover is low cover, the stairs
-- are stairs, the spawn rooms cannot be camped, and what can be seen from where is what was meant.
local Arena = require("@shared/Minigames/Paintball/Arena")
local ArenaData = require("@shared/Minigames/Paintball/ArenaData")
local ArenaDataAnnex = require("@shared/Minigames/Paintball/ArenaDataAnnex")
local ArenaDataAnnexCells = require("@shared/Minigames/Paintball/ArenaDataAnnexCells")
local ArenaDataGreybox = require("@shared/Minigames/Paintball/ArenaDataGreybox")
local ArenaDataPlan = require("@shared/Minigames/Paintball/ArenaDataPlan")
local ArenaGrid = require("@shared/Minigames/Paintball/ArenaGrid")
local Body = require("@shared/Minigames/Paintball/Body")
local Contract = require("@shared/Minigames/Paintball/Contract")
local Hit = require("@shared/Minigames/Paintball/Hit")
local LowCover = require("../../tools/games/paintball/arena/LowCover")
local NavBuild = require("../../tools/games/paintball/arena/NavBuild")

local R = Contract.Rules
local H = Arena.FLOOR_HEIGHT
local KIND = Arena.KIND

-- a small generator of its own, so the cases are the same every run
local function random(seed: number): () -> number
	local s = seed
	return function(): number
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

return function(t)
	local arena = ArenaData.build()
	local plan = ArenaData.plan()
	local boxes, kinds = arena.boxes, arena.kinds
	local n = #kinds
	local P = ArenaData.POINTS

	local function box(i: number): (number, number, number, number, number, number)
		local k = (i - 1) * 6
		return boxes[k + 1], boxes[k + 2], boxes[k + 3], boxes[k + 4], boxes[k + 5], boxes[k + 6]
	end
	-- is the line between two points clear, each raised by its own height above the feet?
	local function sees(
		a: { x: number, y: number, z: number },
		ah: number,
		b: { x: number, y: number, z: number },
		bh: number
	): boolean
		return arena.sweep(a.x, a.y + ah, a.z, b.x, b.y + bh, b.z) == nil
	end

	t.test("the building: Arena.check passes, five storeys of it, the same every call, built quickly", function()
		local ok, problems = Arena.check(arena, R.teamMax)
		t.truthy(ok, table.concat(problems, "; "))
		t.eq(#boxes, n * 6)
		t.eq(#plan.looks, n)
		-- (the station some 1,880, the annex and its walkways some 1,000: D46)
		t.truthy(n > 2500 and n < 3200, `{n} boxes`)
		local again = ArenaData.build()
		t.deepEq(again.boxes, arena.boxes)
		t.deepEq(again.kinds, arena.kinds)
		t.deepEq(again.nodes, arena.nodes)
		t.deepEq(again.links, arena.links)
		t.deepEq(again.spawns, arena.spawns)
		t.truthy(again.nodes ~= arena.nodes and again.nodes[1] ~= arena.nodes[1], "a fresh copy each call")
		-- a later build is a copy over the one grid: under 10 ms even on a slow machine
		local t0 = os.clock()
		for _ = 1, 5 do
			ArenaData.build()
		end
		t.truthy((os.clock() - t0) / 5 < 0.02, "a build after the first is a copy")
		-- every storey has its floor, its rails, its low cover and its tall pieces
		local low, rails, tall = {}, {}, {}
		for i = 1, n do
			local _, y0, _, _, y1, _ = box(i)
			local level = math.floor(y0 / H + 0.01)
			if kinds[i] == KIND.cover then
				low[level] = (low[level] or 0) + 1
			elseif kinds[i] == KIND.rail then
				rails[level] = (rails[level] or 0) + 1
			elseif
				(kinds[i] == KIND.prop or kinds[i] == KIND.pillar)
				and y0 - level * H < 1.01
				and y1 - y0 >= Arena.HEADROOM
			then
				tall[level] = (tall[level] or 0) + 1
			end
		end
		for level = 0, Arena.FLOORS - 1 do
			t.truthy((low[level] or 0) >= 12, `storey {level} has {low[level]} low pieces`)
			t.truthy((low[level] or 0) + (tall[level] or 0) >= 25, `storey {level}: about 25 pieces of cover`)
			if level >= 1 then
				t.truthy((rails[level] or 0) >= 4, `storey {level} has rails on all four sides of the atrium`)
			end
		end
		-- every look is a name the bake knows, and the stand-in is still there for whoever needs its geometry
		for i = 1, n do
			t.truthy(ArenaDataPlan.LOOKS[plan.looks[i]] ~= nil, `box {i} has a look`)
		end
		local okGrey = Arena.check(ArenaDataGreybox.build(), R.teamMax)
		t.truthy(okGrey, "the greybox stand-in still passes the check")
	end)

	t.test("the grid's ball test gives the reference's answer on thousands of segments (PB-5)", function()
		local rnd = random(20261113)
		local checked, hits = 0, 0
		local function same(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number)
			local s, nx, ny, nz, index = arena.sweep(x0, y0, z0, x1, y1, z1)
			local rs, rx, ry, rz, rindex = Arena.sweepBoxes(boxes, x0, y0, z0, x1, y1, z1)
			if s ~= rs or nx ~= rx or ny ~= ry or nz ~= rz or index ~= rindex then
				t.eq(
					{ s :: any, nx, ny, nz, index },
					{ rs :: any, rx, ry, rz, rindex },
					`segment ({x0}, {y0}, {z0}) to ({x1}, {y1}, {z1})`
				)
			end
			checked += 1
			if s ~= nil then
				hits += 1
			end
		end
		local function point(): (number, number, number)
			return rnd() * 126 - 63, rnd() * 74 - 2, rnd() * 126 - 63
		end
		-- anywhere to anywhere, in and round the volume
		for _ = 1, 1500 do
			local x0, y0, z0 = point()
			local x1, y1, z1 = point()
			same(x0, y0, z0, x1, y1, z1)
		end
		-- a ball's step: a stud or two, mostly level, from a point in the air
		for _ = 1, 3000 do
			local x0, y0, z0 = point()
			local yaw, pitch, len = rnd() * 2 * math.pi, (rnd() - 0.5) * 0.8, 0.3 + rnd() * 3.2
			local dx, dy, dz = Body.look(yaw, pitch)
			same(x0, y0, z0, x0 + dx * len, y0 + dy * len, z0 + dz * len)
		end
		-- a look: level, at eye height on a storey, tens of studs long
		for _ = 1, 1500 do
			local level = math.floor(rnd() * 5)
			local x0, z0 = rnd() * 118 - 59, rnd() * 118 - 59
			local x1, z1 = rnd() * 118 - 59, rnd() * 118 - 59
			same(x0, level * H + Arena.EYE, z0, x1, level * H + Arena.CHEST, z1)
		end
		-- along the axes on whole and half studs: along faces, edges and the grid's own planes
		for _ = 1, 1500 do
			local x0, y0, z0 =
				math.floor(rnd() * 240 - 120) / 2, math.floor(rnd() * 144) / 2, math.floor(rnd() * 240 - 120) / 2
			local axis, len = math.floor(rnd() * 3), math.floor(rnd() * 80 - 40) / 2
			same(
				x0,
				y0,
				z0,
				x0 + (if axis == 0 then len else 0),
				y0 + (if axis == 1 then len else 0),
				z0 + (if axis == 2 then len else 0)
			)
		end
		-- along the faces of the boxes themselves, corner to corner and edge to edge
		for _ = 1, 1000 do
			local i = 1 + math.floor(rnd() * n)
			local x0, y0, z0, x1, y1, z1 = box(i)
			local pick = math.floor(rnd() * 4)
			if pick == 0 then
				same(x0, y0, z0, x1, y1, z1)
			elseif pick == 1 then
				same(x0, y1, z0 - 3, x0, y1, z1 + 3)
			elseif pick == 2 then
				same(x0 - 2, y0, z1, x1 + 2, y0, z1)
			else
				same(x1, y0 - 1, z1, x1, y1 + 1, z1)
			end
		end
		-- points (a segment of no length), in the open and inside things
		for _ = 1, 1000 do
			local x0, y0, z0 = point()
			same(x0, y0, z0, x0, y0, z0)
		end
		-- from the lobby and from far outside, towards the building
		for _ = 1, 500 do
			local x1, y1, z1 = point()
			same(rnd() * 200 - 100, rnd() * 20, 60 + rnd() * 60, x1, y1, z1)
			same(rnd() * 400 - 200, rnd() * 200 - 50, rnd() * 400 - 200, x1, y1, z1)
		end
		t.truthy(checked >= 10000, `{checked} segments`)
		t.truthy(hits > 3000 and hits < checked - 2000, `{hits} of them hit something: both answers are well tried`)
	end)

	t.test("a segment without end, of absurd length or of no number: the reference's answer, at once", function()
		local inf, nan = math.huge, 0 / 0
		local cases: { { number } } = {
			{ 0, 20, 0, inf, 20, 0 },
			{ 0, 20, 0, -inf, 20, 0 },
			{ 0, 3, 0, 0, inf, 0 },
			{ -1e12, 20, 3, 1e12, 20, 3 },
			{ 1e12, 5, -1e12, -1e12, 5, 1e12 },
			{ 0, 1e12, 0, 0, -1e12, 0 },
			{ 5e11, 20, 0, 6e11, 20, 0 }, -- wholly beyond the grid along its longest axis
			{ -6e11, 20, 0, -5e11, 21, 1 },
			{ nan, 20, 0, 10, 20, 0 },
			{ 0, 20, 0, 10, nan, 0 },
			{ inf, 20, 0, -inf, 20, 0 },
			{ 1e308, 1e308, 0, 1e308, 1e308, 1 }, -- finite, but the sum is not
		}
		local t0 = os.clock()
		for _, c in cases do
			local s, nx, ny, nz, index = arena.sweep(c[1], c[2], c[3], c[4], c[5], c[6])
			local rs, rx, ry, rz, rindex = Arena.sweepBoxes(boxes, c[1], c[2], c[3], c[4], c[5], c[6])
			local same = (s == rs or (s ~= s and rs ~= rs)) and nx == rx and ny == ry and nz == rz and index == rindex
			t.truthy(same, `({table.concat(c :: any, ", ")}): {s} box {index}, the reference {rs} box {rindex}`)
		end
		t.truthy(os.clock() - t0 < 1, `{os.clock() - t0} s for {#cases} segments`)
		-- the walking surface too
		for _, p in { { nan, 20, 0 }, { 0, nan, 0 }, { inf, 0, 0 }, { 0, inf, 0 }, { -inf, -inf, -inf } } do
			t.eq(arena.ground(p[1], p[2], p[3]), Arena.groundAt(boxes, arena.ramps, p[1], p[2], p[3]))
		end
	end)

	t.test("the grid's walking surface gives the reference's answer on thousands of points", function()
		local rnd = random(771)
		local found = 0
		local function same(x: number, y: number, z: number)
			local g, r = arena.ground(x, y, z), Arena.groundAt(boxes, arena.ramps, x, y, z)
			if g ~= r then
				t.eq(g, r, `ground at ({x}, {y}, {z})`)
			end
			if g ~= nil then
				found += 1
			end
		end
		for _ = 1, 6000 do
			same(rnd() * 130 - 65, rnd() * 76 - 3, rnd() * 130 - 65)
		end
		for _ = 1, 3000 do
			same(
				math.floor(rnd() * 248 - 124) / 2,
				math.floor(rnd() * 5) * H + rnd() * 2,
				math.floor(rnd() * 248 - 124) / 2
			)
		end
		-- on the stairs, where a ramp and its steps and the floors below all lie under a point
		for _, r in arena.ramps do
			for _ = 1, 300 do
				local x = r.minX - 1 + rnd() * (r.maxX - r.minX + 2)
				local z = r.minZ - 1 + rnd() * (r.maxZ - r.minZ + 2)
				same(x, r.y0 + rnd() * (r.y1 - r.y0 + 2) - 1, z)
			end
		end
		t.truthy(found > 8000)
		local _, _, stats = ArenaGrid.new(plan.boxes, plan.ramps)
		t.truthy(stats.cells > 10000 and stats.entries / n < 60, "the grid is fine and its lists are short")
	end)

	t.test("a box appended to an arena's list is a wall from then on (the reference answers)", function()
		local a = ArenaData.build()
		local y = 2 * H
		t.eq((a.sweep(40, y + 3, 33, 40, y + 3, 49)), nil, "open floor in the south-east room")
		t.eq(a.ground(40, y + 1, 40), y)
		for _, v in { 38, y, 39, 42, y + 5, 41 } do
			table.insert(a.boxes, v)
		end
		table.insert(a.kinds, KIND.wall)
		local s, _, _, nz, index = a.sweep(40, y + 3, 33, 40, y + 3, 49)
		t.near(s :: number, 0.375, 1e-9)
		t.eq(nz, -1)
		t.eq(index, #a.kinds)
		t.eq(a.ground(40, y + 4, 40), y + 5)
		t.eq((arena.sweep(40, y + 3, 33, 40, y + 3, 49)), nil, "and no other arena has it")
	end)

	t.test("the west team's building is the east team's, turned half round", function()
		local function key(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): string
			return string.format("%.3f %.3f %.3f %.3f %.3f %.3f", x0, y0, z0, x1, y1, z1)
		end
		local have: { [string]: number } = {}
		for i = 1, n do
			local k = key(box(i))
			have[k] = (have[k] or 0) + 1
		end
		-- (the south wall of the ground floor is cut for the gate and the lobby's windows, the north one is
		-- whole: the same solid, so the outer walls are compared by what a ball meets instead)
		local missing = 0
		for i = 1, n do
			local x0, y0, z0, x1, y1, z1 = box(i)
			local outer = math.max(math.abs(x0), math.abs(x1), math.abs(z0), math.abs(z1)) > Arena.HALF
			if not outer and have[key(-x1, y0, -z1, -x0, y1, -z0)] == nil then
				missing += 1
				t.truthy(missing > 3, `box {i} has no twin: {key(x0, y0, z0, x1, y1, z1)}`)
			end
		end
		t.eq(missing, 0)
		-- (a ball through a walkway's doorway in the north wall has no twin through the south wall: D46)
		local function throughWalkway(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): boolean
			for _, zw in { -Arena.HALF, Arena.HALF } do
				if (z0 - zw) * (z1 - zw) < 0 then
					local u = (zw - z0) / (z1 - z0)
					local x, y = x0 + (x1 - x0) * u, y0 + (y1 - y0) * u
					for _, b in ArenaDataAnnex.BRIDGES do
						if
							math.abs(math.abs(x) - math.abs(b.door)) <= 3.5
							and y >= b.level * H - 1
							and y <= b.level * H + 9
						then
							return true
						end
					end
				end
			end
			return false
		end
		local rnd = random(5)
		for _ = 1, 3000 do
			local x0, y0, z0 = rnd() * 120 - 60, rnd() * 70, rnd() * 120 - 60
			local x1, y1, z1 = rnd() * 124 - 62, rnd() * 72 - 1, rnd() * 124 - 62
			if throughWalkway(x0, y0, z0, x1, y1, z1) then
				continue
			end
			local s, nx, ny, nz = arena.sweep(x0, y0, z0, x1, y1, z1)
			local ts, tx, ty, tz = arena.sweep(-x0, y0, -z0, -x1, y1, -z1)
			if s == nil or ts == nil then
				t.eq(s, ts)
			else
				t.near(s, ts, 1e-9)
				t.deepEq({ nx, ny, nz }, { -tx, ty, -tz })
			end
		end
		-- the rooms, the spawn points and the stairs too
		for i, sp in arena.spawns[1] do
			local twin = arena.spawns[2][i]
			t.near(twin.x, -sp.x, 1e-9)
			t.near(twin.z, -sp.z, 1e-9)
			t.eq(twin.y, sp.y)
		end
		for i = 1, #arena.ramps, 2 do
			local a, b = arena.ramps[i], arena.ramps[i + 1]
			if NavBuild.northOf(a.maxZ) then
				-- the annex's: mirrored in x
				t.deepEq(
					{ b.minX, b.maxX, b.minZ, b.maxZ, b.y0, b.y1, b.dir },
					{ -a.maxX, -a.minX, a.minZ, a.maxZ, a.y0, a.y1, -a.dir }
				)
			else
				t.deepEq(
					{ b.minX, b.maxX, b.minZ, b.maxZ, b.y0, b.y1, b.dir },
					{ -a.maxX, -a.minX, -a.maxZ, -a.minZ, a.y0, a.y1, -a.dir }
				)
			end
		end
	end)

	t.test(
		"D46: the annex is its own mirror, in the volume, from the owner's plan; the walkways go both ways",
		function()
			local function key(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): string
				return string.format("%.3f %.3f %.3f %.3f %.3f %.3f", x0, y0, z0, x1, y1, z1)
			end
			-- the volumes the contract lists are the annex's and the walkways'
			t.eq(#Arena.VOLUMES, 1 + #ArenaDataAnnex.VOLUMES)
			for i, v in ArenaDataAnnex.VOLUMES do
				local w = Arena.VOLUMES[i + 1]
				for _, f in { "minX", "minY", "minZ", "maxX", "maxY", "maxZ" } do
					t.near((v :: any)[f], (w :: any)[f], 1e-6, `volume {i + 1} {f}`)
				end
			end
			t.near(Arena.EXTENT, -ArenaDataAnnex.rowZ(ArenaDataAnnexCells.ROWS) + 1, 1e-6)
			-- the owner's grid in studs: 2.56 m at the template's own 3.571 studs a metre
			t.near(ArenaDataAnnex.CELL, 2.56 * ArenaDataAnnexCells.STUDS_PER_M, 0.01)
			t.eq(#ArenaDataAnnexCells.storeys, Arena.FLOORS)
			-- every box north of the station is mirrored in x, and the annex has its share of the boxes
			local have: { [string]: boolean } = {}
			local north = 0
			for i = 1, n do
				have[key(box(i))] = true
			end
			for i = 1, n do
				local x0, y0, z0, x1, y1, z1 = box(i)
				if z1 <= -Arena.HALF - 1 + 1e-6 then
					north += 1
					t.truthy(have[key(-x1, y0, z0, -x0, y1, z1)], `annex box {i} has a mirror twin`)
					t.truthy(
						Arena.inVolume((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2, 2),
						`annex box {i} is in the volume`
					)
				end
			end
			t.truthy(north > 800 and north < 1300, `{north} boxes in the annex and the walkways`)
			-- the stem's far end is the farthest the volume reaches
			t.truthy(Arena.inVolume(0, 1, -Arena.EXTENT + 1.5) and not Arena.inVolume(0, 1, -Arena.EXTENT - 0.5))
			t.falsy(Arena.inVolume(-24, 5, -70), "under a walkway is outside")
			t.truthy(Arena.inVolume(-24, 15, -70) and Arena.inVolume(24, 45, -70), "a walkway is inside")
			-- each walkway: a doorway in the station's north wall on its storey, none on the others, and a body walks it
			-- both ways, station to annex and back
			for _, b in ArenaDataAnnex.BRIDGES do
				local y = b.level * H
				for level = 0, Arena.FLOORS - 1 do
					-- (from just inside the wall: the second floor's equipment cases stand a stud and a half off it)
					local shut =
						arena.sweep(b.door, level * H + 3, -Arena.HALF + 0.5, b.door, level * H + 3, -Arena.HALF - 2)
					t.eq(shut == nil, level % 2 == 1, `storey {level}: the north wall at x {b.door}`)
				end
				local route = {
					{ b.door, -Arena.HALF + 3 },
					{ b.door, (b.z0 + b.z1) / 2 },
					{ b.annexDoor, (b.z0 + b.z1) / 2 },
					{ b.annexDoor, ArenaDataAnnex.SOUTH - 4 },
				}
				for i = 1, #route - 1 do
					local p, q = route[i], route[i + 1]
					t.truthy(
						NavBuild.walkable(arena.sweep, arena.ground, p[1], y, p[2], q[1], y, q[2]),
						`walkway {b.door} on {b.level}, leg {i}`
					)
					t.truthy(
						NavBuild.walkable(arena.sweep, arena.ground, q[1], y, q[2], p[1], y, p[2]),
						`and back, leg {i}`
					)
				end
				-- enclosed: from the middle of it, a ball any way but along it stops on the walkway itself
				local mx, mz = (b.x0 + b.x1) / 2, (b.z0 + b.z1) / 2
				for _, d in { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 1, 1, 0.3 }, { -1, -1, -0.2 } } do
					local s = arena.sweep(mx, y + 4, mz, mx + d[1] * 50, y + 4 + d[2] * 50, mz + d[3] * 50)
					t.truthy(s ~= nil and s * 50 < 8, `a ball from walkway {b.door} on {b.level} stops on its own wall`)
				end
			end
			-- the walkways are on every other floor: the first and the third
			local levels: { [number]: number } = {}
			for _, b in ArenaDataAnnex.BRIDGES do
				levels[b.level] = (levels[b.level] or 0) + 1
			end
			t.deepEq(levels, { [1] = 2, [3] = 2 })
		end
	)

	t.test("the volume is sealed: a ball never leaves it, by the gate, the windows, the shutter or the roof", function()
		local rnd = random(99)
		local tried = 0
		while tried < 4000 do
			local x, y, z = rnd() * 118 - 59, 0.5 + rnd() * 69, rnd() * 118 - 59
			if tried % 2 == 1 then
				-- (every other one in the annex or a walkway: the volume is sealed as one, D46)
				local v = Arena.VOLUMES[2 + math.floor(rnd() * (#Arena.VOLUMES - 1))]
				x = v.minX + 0.5 + rnd() * (v.maxX - v.minX - 1)
				y = v.minY + 0.5 + rnd() * (v.maxY - v.minY - 1)
				z = v.minZ + 0.5 + rnd() * (v.maxZ - v.minZ - 1)
			end
			if arena.sweep(x, y, z, x, y, z) == nil then
				tried += 1
				local yaw, pitch = rnd() * 2 * math.pi, (rnd() - 0.5) * 3
				local dx, dy, dz = Body.look(yaw, pitch)
				local s = arena.sweep(x, y, z, x + dx * 400, y + dy * 400, z + dz * 400)
				t.truthy(s ~= nil, `a ball from ({x}, {y}, {z}) flies out of the building`)
			end
		end
		-- the lobby looks in through glass, which is a wall to a ball; the gate is shut
		local s, _, _, nz, index = arena.sweep(28, 5, 50, 28, 5, 70)
		t.near(s :: number, 0.5, 1e-9)
		t.eq(nz, -1)
		t.eq(ArenaDataPlan.LOOKS[plan.looks[index]], "glass")
		local _, _, _, _, gate = arena.sweep(0, 3, 50, 0, 3, 70)
		t.eq(ArenaDataPlan.LOOKS[plan.looks[gate]], "gate")
		local _, _, _, _, shutter = arena.sweep(57, 4, -25, 70, 4, -25)
		t.eq(ArenaDataPlan.LOOKS[plan.looks[shutter]], "shutter")
		-- the way out is a room inside, behind the gate, and the lobby point is outside on the lobby's floor
		t.eq(#arena.exits, 1)
		local exit = arena.exits[1]
		t.truthy(exit.maxZ <= Arena.HALF and exit.minZ > 50 and exit.minY == 0)
		t.truthy(Arena.inRoom(exit, Arena.GATE.x, 1, Arena.HALF - 1), "it is the alcove behind the gate")
		-- only the back of the alcove: a body that backs into it for cover is still in the match, a few strides in
		-- (its mouth is at z 55), and only a walk to the gate itself leaves
		t.near(exit.minZ, Arena.HALF - ArenaDataPlan.EXIT_DEPTH, 1e-9)
		for _, z in { 55, 55.5, 56.5, 57.9 } do
			t.falsy(Arena.inRoom(exit, 0, 0.1, z), `a body at z = {z} in the alcove is still in the match`)
		end
		-- and it does not look like its twin in the north: EXIT, lit green, over its mouth; NO EXIT over the other
		local words: { [string]: boolean } = {}
		local lit = false
		for _, sign in plan.signs do
			local k = (sign.box - 1) * 6
			local zc = (boxes[k + 3] + boxes[k + 6]) / 2
			if math.abs(zc) > 54 and math.abs(zc) < 56 and math.abs(boxes[k + 1]) <= 3 then
				words[`{if zc > 0 then "south" else "north"} {sign.text}`] = true
				for _, l in plan.lamps do
					lit = lit or (l.box == sign.box and zc > 0 and l.tone == "exit")
				end
			end
		end
		t.truthy(words["south EXIT"] and words["north NO EXIT"] and lit, "EXIT, lit, over the way out's alcove")
		t.falsy(Arena.inVolume(arena.lobby.x, arena.lobby.y + 1, arena.lobby.z))
		t.truthy(arena.lobby.z > Arena.HALF + 2 and arena.lobby.z < 90)
	end)

	t.test(
		"PB-5, PB-9: low cover is rail height on what it stands on; nothing is the wrong height to stand by",
		function()
			for i = 1, n do
				local x0, y0, z0, x1, y1, z1 = box(i)
				local kind = kinds[i]
				if kind == KIND.cover or kind == KIND.rail then
					local height = if kind == KIND.rail then Arena.RAIL_HEIGHT else Arena.COVER_HEIGHT
					t.near(y1 - y0, height, 1e-9, `low piece {i} is rail or cover height`)
					-- it stands on a floor or a riser: the walking surface beside it is its foot
					local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
					local foot = arena.ground(cx, y0, cz)
					t.eq(foot, y0, `low piece {i} stands on the walking surface`)
				end
			end
			-- and nothing solid stands on a low piece or hangs over it lower than headroom: what lies on a console, a
			-- planter or a desk is paint, so a ball aimed just over low cover flies over all of it (a piece that
			-- carries something is a prop, not low cover)
			local e = 1e-6
			for i = 1, n do
				if kinds[i] ~= KIND.cover and kinds[i] ~= KIND.rail then
					continue
				end
				local x0, y0, z0, x1, y1, z1 = box(i)
				local clear = y0 + Arena.HEADROOM
				for j = 1, n do
					local a0, b0, c0, a1, b1, c1 = box(j)
					if
						j ~= i
						and a0 < x1 - e
						and a1 > x0 + e
						and c0 < z1 - e
						and c1 > z0 + e
						and b0 < clear
						and b1 > y1 + e
					then
						t.eq(
							`box {j} ({ArenaDataPlan.LOOKS[plan.looks[j]]})`,
							nil,
							`over low piece {i} ({ArenaDataPlan.LOOKS[plan.looks[i]]}) at ({x0}, {y0}, {z0})`
						)
					end
				end
			end
			-- beside every cover spot of the graph: a level ball at a crouched eye is stopped, at a standing eye
			-- it flies over low cover and is stopped by tall cover
			local lows, talls = 0, 0
			for i, c in arena.cover do
				local node = arena.nodes[c.node]
				local x1, z1 = node.x + c.nx * 3.6, node.z + c.nz * 3.6
				local crouched = arena.sweep(node.x, node.y + Body.CROUCH_EYE, node.z, x1, node.y + Body.CROUCH_EYE, z1)
				local standing = arena.sweep(node.x, node.y + Body.STAND_EYE, node.z, x1, node.y + Body.STAND_EYE, z1)
				t.truthy(crouched ~= nil, `cover {i}: a crouched body there is behind something`)
				if c.low then
					lows += 1
					t.eq(standing, nil, `cover {i} is low: a standing eye sees over it`)
					-- and a crouched body there is not tagged by a level ball from the far side, a standing one is
					local fx, fz = node.x + c.nx * 8, node.z + c.nz * 8
					local y = node.y + math.max(Arena.RAIL_HEIGHT, Arena.COVER_HEIGHT) + 0.3
					if arena.sweep(fx, y, fz, node.x, y, node.z) == nil then
						t.eq((Hit.body(arena.sweep, fx, y, fz, node.x, y, node.z, node.x, node.y, node.z, 1)), nil)
						t.truthy(Hit.body(arena.sweep, fx, y, fz, node.x, y, node.z, node.x, node.y, node.z, 0) ~= nil)
					end
				else
					talls += 1
					t.truthy(standing ~= nil, `cover {i} is tall: it hides a standing body`)
				end
			end
			t.truthy(lows >= 60 and talls >= 40, `{lows} low spots and {talls} tall ones`)
		end
	)

	t.test(
		"PB-5, PB-9: low cover hides a crouched body from a standing shooter on its storey, by the ball test",
		function()
			-- every low spot of the graph, a crouched body on it, standing shooters straight out on its sheltered side 5
			-- to 30 studs away, aiming all over the near half of its hit shape (tools/games/paintball/arena/LowCover)
			local function exposed(sweep: Arena.Sweep, ground: Arena.Ground): (number, number, number, number)
				local spots, tagged, aims, lowest = 0, 0, 0, math.huge
				for _, c in arena.cover do
					if c.low then
						local node = arena.nodes[c.node]
						spots += 1
						local tags, tried, low = LowCover.probe(sweep, ground, node.x, node.y, node.z, c.nx, c.nz)
						aims += tried
						lowest = math.min(lowest, low)
						if tags > 0 then
							tagged += 1
						end
					end
				end
				return spots, tagged, aims, lowest
			end
			-- the rooms' low cover is Arena.COVER_HEIGHT (settled at the join: at RAIL_HEIGHT, 0.04 over the crouched
			-- crown, 86 of 130 low spots were tagged over their cover); the real arena is held to it
			t.truthy(Arena.COVER_HEIGHT >= LowCover.ENOUGH)
			local spots, tagged, aims = exposed(arena.sweep, arena.ground)
			t.truthy(spots >= 60 and aims >= 10000, `{spots} low spots, {aims} aims`)
			t.eq(tagged, 0, `{tagged} of {spots} low spots: a crouched body there is tagged over its cover`)
		end
	)

	t.test(
		"PB-5: at the atrium rails a crouched crown is not wholly hidden: it shows from across the atrium, to a hair-thin aim",
		function()
			-- (the review: the rails stay at RAIL_HEIGHT so that a standing eye sees down into the atrium, and a
			-- crouched body pressed against one is NOT wholly hidden, as the contract had said. Measured here so a
			-- later change to the hit shape or the rails shows at once: crouched bodies against every rail, standing
			-- shooters straight out on the same storey 5 to 50 studs away)
			local dists = { 5, 8, 12, 18, 25, 30, 35, 40, 45, 50 }
			local spots, near, far = 0, 0, 0
			local was = LowCover.DISTANCES
			for i, kind in kinds do
				if kind == Arena.KIND.rail then
					local k = (i - 1) * 6
					local x0, y0, z0, x1, _, z1 =
						boxes[k + 1], boxes[k + 2], boxes[k + 3], boxes[k + 4], boxes[k + 5], boxes[k + 6]
					local alongX = (x1 - x0) > (z1 - z0)
					for _, f in { 0.2, 0.5, 0.8 } do
						for _, side in { -1, 1 } do
							local x, z, nx, nz
							if alongX then
								x = x0 + (x1 - x0) * f
								z = if side < 0 then z0 - Body.RADIUS - 0.05 else z1 + Body.RADIUS + 0.05
								nx, nz = 0, -side
							else
								z = z0 + (z1 - z0) * f
								x = if side < 0 then x0 - Body.RADIUS - 0.05 else x1 + Body.RADIUS + 0.05
								nx, nz = -side, 0
							end
							local g = arena.ground(x, y0 + 0.5, z)
							if g ~= nil and math.abs(g - y0) < 0.6 then
								spots += 1
								for _, d in dists do
									LowCover.DISTANCES = { d }
									if LowCover.probe(arena.sweep, arena.ground, x, g, z, nx, nz) > 0 then
										if d <= 25 then
											near += 1
										else
											far += 1
										end
									end
								end
							end
						end
					end
				end
			end
			LowCover.DISTANCES = was
			print(
				`      rail spots {spots}: tagged from 25 studs or nearer {near}, from further {far} (spot x distance)`
			)
			-- (measured at the review's hit shape: 108 spots; 8 spot-and-distance pairs tag from 25 studs or nearer,
			-- 94 from further, nearly all from the gallery across the atrium; flown with real balls the aim that
			-- tags is 0.02 studs tall against a standing body's 1.06 at the same rail. If this grows, lower
			-- Body.CROUCH_MULT a little rather than raise the rails, which hides the atrium from a standing eye)
			t.truthy(spots >= 100, `{spots} rail spots`)
			t.truthy(near <= 10, `{near}: from the near side of the atrium a crouched crown is all but hidden`)
			t.truthy(far <= 100, `{far}: from across it, it shows, a hair`)
		end
	)

	t.test("the stairs are stairs: two flights a storey, steps under every ramp, headroom all the way", function()
		-- (two cores in the station and two in the annex, D46)
		t.eq(#arena.ramps, 4 * (Arena.FLOORS - 1))
		local steps = 0
		for i = 1, n do
			if kinds[i] == KIND.step then
				steps += 1
				local x0, _, z0, x1, y1, z1 = box(i)
				-- under exactly one ramp, and never above its surface
				local under = 0
				for _, r in arena.ramps do
					local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
					local h = Arena.rampHeight(r, cx, cz)
					if h ~= nil and y1 <= r.y1 + 1e-9 and y1 >= r.y0 - 1e-9 then
						under += 1
						for _, x in { x0, x1 } do
							local at = Arena.rampHeight(r, x, cz) :: number
							t.truthy(y1 <= at + 1e-9, `step {i} rises above its ramp`)
						end
						t.truthy(h - y1 <= 0.5 + 1e-9, `step {i} is no more than half a stud under the ramp`)
					end
				end
				t.eq(under, 1, `step {i} lies under one ramp`)
			end
		end
		t.truthy(steps >= 200)
		for i, r in arena.ramps do
			t.eq(r.y1 - r.y0, H)
			t.eq(r.axis, "x")
			local run = r.maxX - r.minX
			t.truthy(run >= 18 and run <= 24, "a flight is neither a ladder nor a ramp")
			local zc = (r.minZ + r.maxZ) / 2
			-- walked from the foot to the head a quarter stud at a time: the floor rises smoothly, the head
			-- has room, and a ball flying down the flight's middle meets nothing
			local last = r.y0
			local from, to = if r.dir > 0 then r.minX - 2 else r.maxX + 2, if r.dir > 0 then r.maxX + 2 else r.minX - 2
			for k = 0, 100 do
				local x = from + (to - from) * k / 100
				local g = arena.ground(x, last, zc) :: number
				t.truthy(g ~= nil and g >= last - 1e-9 and g - last <= 0.35, `ramp {i} at x = {x}`)
				t.eq((arena.sweep(x, g + 0.1, zc, x, g + Arena.HEADROOM, zc)), nil, `headroom on ramp {i} at x = {x}`)
				last = g
			end
			t.near(last, r.y1, 1e-9)
			-- the landing at its head is a floor, with the next flight's foot beside it
			t.eq(arena.ground(to, r.y1, zc), r.y1)
		end
		-- climbing one core from the ground to the top storey: four flights, three turns on a landing (the
		-- station's north core, and the annex's west one)
		for _, core in { "north", "annex" } do
			local feet: { [number]: Arena.NavNode } = {}
			local heads: { [number]: Arena.NavNode } = {}
			for _, l in arena.links do
				local a, b = arena.nodes[l.a], arena.nodes[l.b]
				local ours = if core == "north" then a.z < 0 and a.z > -Arena.HALF else a.z < -Arena.HALF and a.x < 0
				if l.kind == "stair" and ours then
					feet[a.floor], heads[b.floor] = a, b
				end
			end
			for f = 1, Arena.FLOORS - 2 do
				local gap = math.sqrt((feet[f].x - heads[f].x) ^ 2 + (feet[f].z - heads[f].z) ^ 2)
				t.truthy(gap <= 4.01, `the {core} core's turn on storey {f} is {gap} studs`)
			end
		end
	end)

	t.test("the spawn rooms cannot be camped (decision 18)", function()
		local mid = Arena.SPAWN_FLOOR * H
		for team = 1, 2 do
			local room = arena.spawnRooms[team]
			local other = arena.spawns[3 - team]
			t.eq(#arena.spawns[team], R.teamMax)
			-- no spawn point sees an enemy spawn point, eye to eye or eye to chest
			for _, sp in arena.spawns[team] do
				for _, foe in other do
					t.falsy(sees(sp, Arena.EYE, foe, Arena.EYE))
					t.falsy(sees(sp, Arena.EYE, foe, Arena.CHEST))
				end
			end
			-- nobody outside sees anybody inside the room proper: from every node of the graph outside it,
			-- at a standing and at a crouched eye, to the head, chest and shins of a body on every spawn point
			local outs: { Arena.NavNode } = {}
			for _, l in arena.links do
				local a, b = arena.nodes[l.a], arena.nodes[l.b]
				if a.team == team and b.team == 0 then
					table.insert(outs, b)
				end
				t.falsy(b.team == team and a.team == 0, "a way out is written from the inside to the outside")
			end
			t.eq(#outs, 2, `team {team}'s room has one link across each of its two doorways`)
			for _, node in arena.nodes do
				if node.team ~= team then
					for _, sp in arena.spawns[team] do
						for _, eye in { Body.STAND_EYE, Body.CROUCH_EYE } do
							for _, h in { 0.5, Arena.CHEST, Body.STAND_TOP - 0.2 } do
								t.falsy(sees(node, eye, sp, h), `node {node.id} sees into team {team}'s room`)
							end
						end
					end
				end
			end
			-- the two ways out are far apart, on opposite sides of the room, and nobody sees both of them
			local a, b = outs[1], outs[2]
			t.truthy(math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) >= Arena.EXIT_APART)
			t.truthy((a.z - room.minZ) * (b.z - room.minZ) < 0 or (a.z < room.minZ) ~= (b.z < room.minZ))
			t.falsy(sees(a, Arena.EYE, b, Arena.EYE))
			local both = 0
			for _, node in arena.nodes do
				if node.team == 0 and node.id ~= a.id and node.id ~= b.id then
					if sees(node, Arena.EYE, a, Arena.CHEST) and sees(node, Arena.EYE, b, Arena.CHEST) then
						both += 1
					end
				end
			end
			t.eq(both, 0, `{both} nodes watch both of team {team}'s doors at once`)
			-- each way out has more than one way on from it, and cover within a few strides
			for _, out in outs do
				local ways = 0
				for _, l in arena.links do
					if
						(l.a == out.id and arena.nodes[l.b].team == 0) or (l.b == out.id and arena.nodes[l.a].team == 0)
					then
						ways += 1
					end
				end
				t.truthy(ways >= 2, `the way out at ({out.x}, {out.z}) leads on {ways} ways`)
				local near = math.huge
				for _, c in arena.cover do
					local node = arena.nodes[c.node]
					if node.floor == Arena.SPAWN_FLOOR then
						near = math.min(near, math.sqrt((node.x - out.x) ^ 2 + (node.z - out.z) ^ 2))
					end
				end
				t.truthy(near <= 16, `cover {near} studs from the way out at ({out.x}, {out.z})`)
			end
			-- the curtains fill the doorways: thin, door height, and the wall is solid either side of each
			for _, c in arena.curtains[team] do
				t.eq(c.minY, mid)
				t.eq(c.maxY, mid + Arena.HEADROOM)
				local alongX = (c.maxX - c.minX) > (c.maxZ - c.minZ)
				t.truthy(alongX and c.maxZ - c.minZ == 1 and c.maxX - c.minX == 5)
				local z = (c.minZ + c.maxZ) / 2
				t.truthy(
					arena.sweep(c.minX - 0.5, mid + 3, z, c.minX - 0.5, mid + 3, z) ~= nil or c.minX <= -Arena.HALF
				)
				t.truthy(arena.sweep(c.maxX + 0.5, mid + 3, z, c.maxX + 0.5, mid + 3, z) ~= nil or c.maxX >= Arena.HALF)
				t.truthy(
					arena.sweep(c.minX + 2.5, mid + Arena.HEADROOM + 2, z, c.minX + 2.5, mid + 12, z) ~= nil,
					"a lintel over it"
				)
			end
		end
	end)

	t.test("every doorway is open: nothing stands in it, across four studs of its width, to door height", function()
		t.truthy(#plan.doorways >= 100, `{#plan.doorways} doorways`)
		for i, d in plan.doorways do
			local y = d.level * H
			local dx, dz = d.bx - d.ax, d.bz - d.az
			local len = math.sqrt(dx * dx + dz * dz)
			t.truthy(len >= 5, "the two points stand clear of the wall, one either side")
			local px, pz = -dz / len, dx / len
			for _, off in { -1.9, -1, 0, 1, 1.9 } do
				for _, h in { 0.3, Arena.CHEST, Arena.HEADROOM - 0.1, ArenaDataPlan.DOOR - 0.1 } do
					local ax, az = d.ax + px * off, d.az + pz * off
					local bx, bz = d.bx + px * off, d.bz + pz * off
					if arena.sweep(ax, y + h, az, bx, y + h, bz) ~= nil then
						t.eq(
							true,
							false,
							`doorway {i} on storey {d.level} at ({d.ax}, {d.az}) is blocked {off} off its middle`
						)
					end
				end
			end
			-- and it is a doorway: a lintel over it, a floor under both points
			local mx, mz = (d.ax + d.bx) / 2, (d.az + d.bz) / 2
			t.truthy(
				arena.sweep(mx, y + ArenaDataPlan.DOOR + 0.5, mz, mx, y + ArenaDataPlan.DOOR + 0.5, mz) ~= nil
					or d.level % 2 == 0
			)
			t.eq(arena.ground(d.ax, y, d.az), y)
			t.eq(arena.ground(d.bx, y, d.bz), y)
		end
	end)

	t.test("what is seen from where: the atrium joins the storeys, the walls part the rooms", function()
		local stand, crouch = Body.STAND_EYE, Body.CROUCH_EYE
		-- (from, its height, to, its height, open?)
		local function line(from: string, fh: number, to: string, th: number, open: boolean)
			local a, b = (P :: any)[from], (P :: any)[to]
			t.truthy(a ~= nil and b ~= nil, `{from} and {to} are named places`)
			t.eq(sees(a, fh, b, th), open, `{from} to {to}`)
			t.eq(sees(b, th, a, fh), open, `{to} to {from}`)
		end
		-- every named place is somewhere a body stands
		for name, p in P :: { [string]: { x: number, y: number, z: number } } do
			t.eq(arena.ground(p.x, p.y, p.z), p.y, `{name} is on the floor`)
			t.eq((arena.sweep(p.x, p.y + 0.2, p.z, p.x, p.y + Arena.HEADROOM, p.z)), nil, `{name} is in the open`)
		end
		-- across the atrium on a storey: standing bodies see each other, crouched ones do not
		line("gallery_east_2", stand, "gallery_west_2", stand, true)
		line("gallery_east_2", crouch, "gallery_west_2", crouch, false)
		line("gallery_east_2", stand, "gallery_west_2", crouch, false)
		line("gallery_east_1", stand, "gallery_west_1", stand, true)
		line("gallery_north_2", stand, "gallery_south_2", stand, true)
		-- between storeys: from the rail you see the far gallery one storey down, and its heads see you
		line("rail_east_4", stand, "gallery_west_3", stand, true)
		line("rail_east_2", stand, "gallery_west_1", stand, true)
		line("rail_east_1", stand, "atrium_floor_west", Arena.CHEST, true)
		-- but not two storeys down (your own rail is in the way), and not the floor at your feet
		line("rail_east_4", stand, "gallery_west_2", 0.5, false)
		line("rail_east_1", stand, "atrium_floor_east", Arena.CHEST, false)
		-- step back from the rail and the storey below is gone
		line("gallery_east_4", stand, "gallery_west_3", 0.5, false)
		-- the atrium floor sees up the whole height of it, and the glass roof is over it
		t.truthy(sees(P.atrium_floor, 1, { x = P.atrium_floor.x, y = Arena.HEIGHT - 0.5, z = P.atrium_floor.z }, 0))
		line("atrium_floor", stand, "gallery_west_4", stand, false)
		-- rooms are rooms
		line("studio_a", stand, "studio_b", stand, false)
		line("studio_a", stand, "gallery_north_2", stand, false)
		line("west_exit_north", stand, "west_exit_south", stand, false)
		line("west_exit_north", stand, "east_exit_south", stand, false)
		line("west_exit_south", stand, "gallery_east_2", stand, false)
		line("newsroom", stand, "news_set", stand, false)
		line("office", stand, "gallery_west_4", stand, false)
		line("tape_library", stand, "master_control", stand, false)
		line("reception", stand, "atrium_floor", stand, false)
		-- master control looks out over the concourse and the atrium through its windows, standing only
		line("master_control_window", stand, "gallery_east_3", stand, true)
		line("master_control_window", crouch, "gallery_east_3", stand, false)
		line("master_control", stand, "gallery_east_3", stand, false)
		-- a stair core: shut off from the gallery on the first floor, open over a parapet on the second
		line("north_landing_1", stand, "gallery_north_1", stand, false)
		line("north_landing_2", stand, "gallery_north_2", stand, true)
		line("north_landing_2", crouch, "gallery_north_2", crouch, false)
		-- inside a core you see the flight you are about to climb, and the ground hall sees the first flight
		t.truthy(sees(P.north_landing_2, stand, { x = 0, y = 2.5 * H, z = -28 }, stand))
		line("north_stair_foot", stand, "atrium_floor", stand, true)
		-- the long look down the ground floor's aisle, from the atrium to the dock's east wall
		line("atrium_floor_aisle", 2, "dock_wall_east", 2, true)
		-- the lobby's windows look onto the atrium's floor past the south core (glass stops a ball, not the eye)
		local glass = { x = 28, y = 0, z = Arena.HALF - 0.1 }
		t.truthy(
			sees(glass, stand, P.atrium_floor_east, stand),
			"from inside the lobby's east window to the atrium floor"
		)
		t.truthy(sees({ x = -28, y = 0, z = Arena.HALF - 0.1 }, stand, { x = -13, y = 0, z = 7 }, stand))
		-- and straight up the concourse each window is as wide as, to its far end the building's length away:
		-- from anywhere along the glass
		for _, side in { -1, 1 } do
			for x = ArenaDataPlan.WINDOW[1] + 2, ArenaDataPlan.WINDOW[2] - 2, 2 do
				t.truthy(
					sees({ x = side * x, y = 0, z = Arena.HALF - 0.1 }, stand, { x = side * 23, y = 0, z = -28 }, stand),
					`from the window at x = {side * x} up the concourse`
				)
			end
		end
		-- the glass is where the plan's WINDOW says, and it is glass from sill to head
		for _, side in { -1, 1 } do
			for _, x in { ArenaDataPlan.WINDOW[1] + 0.1, ArenaDataPlan.WINDOW[2] - 0.1 } do
				for _, y in { ArenaDataPlan.WINDOW[3] + 0.1, ArenaDataPlan.WINDOW[4] - 0.1 } do
					local _, _, _, _, index = arena.sweep(side * x, y, 50, side * x, y, 70)
					t.eq(ArenaDataPlan.LOOKS[plan.looks[index]], "glass")
				end
			end
		end
	end)
end
