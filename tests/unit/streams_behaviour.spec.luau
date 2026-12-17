--!strict
-- D54 streams, how things behave by them (docs/design/d54_streams_and_water.md §3; BRIEF_ADDENDUM D54):
--   * a squirrel wades in a stream (its ground looks through a stream's water to the bed: ClientWorld.throughWater),
--     head above the water, and is never sent back to a bank by it; the river and the sea still send it back
--     (Movement/Recovery.waterFall), and the server's validator takes the sea's return as it takes the river's;
--   * the townsfolk cross a stream only at its footbridges, stepping stones and the marsh's plank walk (WalkWay);
--   * the traffic's roads over the culverts are dry road;
--   * water hurts the Spicy Rodent and infected squirrels only (Combat/WaterHarm, Server/Combat/WaterHarmService):
--     15 on going in, once a dip (no second hit on the return to the bank), 10 a second while in.
local Height = require("@shared/World/Height")
local Backdrop = require("@shared/World/Backdrop")
local Streams = require("@shared/World/Streams")
local Ground = require("@shared/World/Ground")
local WalkWay = require("@shared/World/WalkWay")
local Data = require("@shared/Data")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local Recovery = require("@shared/Movement/Recovery")
local WaterHarm = require("@shared/Combat/WaterHarm")
local Tunables = require("@shared/Config/Tunables")
local ClientWorld = require("@client/World/ClientWorld")
local RailWorld = require("@shared/Movement/RailWorld")
local WaterHarmService = require("@server/Combat/WaterHarmService")

local ext = require("../../generated/TerrainExtensions") :: any

return function(t)
	Height.configure(ext)
	Backdrop.reset()
	local L = Height.streams() :: Streams.Layout
	local c = L.c

	-- the client's ground as ClientWorld finds it over this terrain: the first surface down, terrain water included,
	-- looked through where throughWater says so
	local function clientGround(x: number, z: number, refY: number): number
		local h = Ground.groundAt(x, z, refY)
		local water: number? = nil
		if Height.insideRiverWater(x, z) then
			water = Height.WATER_Y
		else
			water = Height.streamWater(x, z)
			if water == nil and z > Backdrop.shoreZ(x) then
				local g = Backdrop.groundAt(x, z)
				if g < Backdrop.SEA_Y then
					h, water = g, Backdrop.SEA_Y
				end
			end
		end
		if water and water > h and not ClientWorld.throughWater(true, x, z) then
			return water
		end
		return h
	end
	local rails = RailWorld.empty()
	local world = {
		registry = rails.registry,
		index = rails.index,
		graph = rails.graph,
		trampolines = rails.trampolines,
		groundAt = clientGround,
		clamp = Height.worldClamp(),
	}

	-- walk the motor from (x0, z0) toward (x1, z1) for `secs`; the lowest feet, the deepest the head went under (studs
	-- of water over the body's top, 1.7 st: <= 0 is head above), whether a recovery fired, where it ended
	local function walk(x0: number, z0: number, x1: number, z1: number, secs: number)
		local s = SquirrelMotor.new(x0, clientGround(x0, z0, 50), z0)
		local dx, dz = x1 - x0, z1 - z0
		local inp = SquirrelMotor.idleInput(math.atan2(-dx, -dz))
		inp.fw = 1
		local lowest, under, fired = math.huge, -math.huge, false
		for _ = 1, math.floor(secs * 60) do
			SquirrelMotor.step(s, inp, 1 / 60, world :: any)
			local w = Height.streamWater(s.x, s.z)
			if w and s.grounded then
				lowest = math.min(lowest, s.y - w)
				under = math.max(under, w - (s.y + 1.7))
			end
			if Recovery.waterFall(s.x, s.y, s.z) then
				fired = true
				break
			end
		end
		return lowest, under, fired, s
	end

	t.test("a squirrel wades across each stream, head above the water, and is never sent back by it", function()
		for _, s in c.streams do
			local i = math.max(2, #s.points // 2)
			local a, b = s.points[i], s.points[i + 1]
			-- (a third of the way along the reach: clear of the crossings, which stand a walker on their decks)
			local mx, mz = a.x + (b.x - a.x) * 0.3, a.z + (b.z - a.z) * 0.3
			t.eq(Streams.featureAt(L, mx, mz), "stream", `{s.id} at ({mx}, {mz})`)
			t.eq(Height.streamDeckAt(mx, mz), nil, `{s.id}: no crossing here`)
			local dx, dz = b.x - a.x, b.z - a.z
			local l = math.sqrt(dx * dx + dz * dz)
			local nx, nz = -dz / l, dx / l
			local off = a.half + 10
			local lowest, under, fired, st =
				walk(mx - nx * off, mz - nz * off, mx + nx * off, mz + nz * off, 2 * off / 15 + 2)
			t.truthy(not fired, `{s.id}: no recovery in a stream`)
			t.truthy(lowest <= -0.8, `{s.id}: the feet went down to the bed ({lowest} under the water)`)
			t.truthy(under <= 0, `{s.id}: head above the water ({under})`)
			local across = (st.x - mx) * nx + (st.z - mz) * nz
			t.truthy(across > a.half, `{s.id}: out on the far bank ({across})`)
		end
	end)

	t.test("the river and the sea still send a squirrel back to the bank; a stream and its ponds never do", function()
		-- off the quay into the river
		local R, S = Height.RIVER, Height.STUDS_PER_UNIT
		local cx = Height.riverCenterU(100) * S
		local qx = cx + (R.halfWidth + 3) * S
		local _, _, fired, st = walk(qx, 100 * S, cx, 100 * S, 6)
		t.truthy(fired, "into the river")
		local rx, ry = Recovery.waterFall(st.x, st.y, st.z)
		t.truthy(rx ~= nil and math.abs((ry :: number) - Recovery.QUAY_Y) < 1e-6, "back on the quay")
		-- down the beach into the sea (west of the creek's mouth)
		local bx = 1500
		local shore = Backdrop.shoreZ(bx)
		local _, _, firedSea, sea = walk(bx, shore - 30, bx, shore + 40, 8)
		t.truthy(firedSea, "into the sea")
		local sx, sy, sz = Recovery.waterFall(sea.x, sea.y, sea.z)
		t.truthy(sx ~= nil and (sz :: number) < shore and (sy :: number) >= Backdrop.SEA_Y, "back up the beach")
		t.eq(Recovery.waterFall(bx, Backdrop.groundAt(bx, shore - 20), shore - 20), nil, "dry beach")
		for _, p in c.ponds do
			local h = Height.at(p.cx, p.cz)
			t.eq(Recovery.waterFall(p.cx, h, p.cz), nil, `{p.id}: no recovery`)
		end
		-- the server takes the sea's return as it takes the river's (MoveValidator, Recovery.riverEntry)
		local ex, ey, ez =
			Recovery.riverEntry({ x = bx, y = 0.5, z = shore - 1, vy = 0, onRail = false }, sx, sy, sz, 0.3, 15, 30, 1)
		t.truthy(ex ~= nil and ey ~= nil and ez ~= nil and (ez :: number) > shore, "the sea's landing is believed")
		local fx = Recovery.riverEntry(
			{ x = bx, y = 0.5, z = shore - 200, vy = 0, onRail = false },
			sx,
			sy,
			sz,
			0.3,
			15,
			30,
			1
		)
		t.eq(fx, nil, "but not from too far away")
	end)

	t.test("townsfolk cross the streams only by their crossings", function()
		local data = Data.default()
		local way = WalkWay.new({ data = data })
		t.truthy(#WalkWay.crossingLinks() == #c.crossings, "a link per crossing")
		for _, s in c.streams do
			local i = math.max(2, #s.points // 2)
			local a, b = s.points[i], s.points[i + 1]
			local mx, mz = (a.x + b.x) / 2, (a.z + b.z) / 2
			local dx, dz = b.x - a.x, b.z - a.z
			local l = math.sqrt(dx * dx + dz * dz)
			local nx, nz = -dz / l, dx / l
			local off = a.half + 16
			local x0, z0, x1, z1 = mx - nx * off, mz - nz * off, mx + nx * off, mz + nz * off
			t.truthy(not WalkWay.clear(way, x0, z0, x1, z1), `{s.id}: no straight walk through the water`)
			local pts = WalkWay.find(way, x0, z0, x1, z1, { maxNodes = 60000, maxLength = 4000 })
			t.truthy(pts ~= nil, `{s.id}: a way to the far bank, by a crossing`)
			if pts then
				local px, pz = x0, z0
				for _, p in pts do
					local n = math.max(1, math.ceil(math.sqrt((p[1] - px) ^ 2 + (p[2] - pz) ^ 2)))
					for k = 0, n do
						local x, z = px + (p[1] - px) * k / n, pz + (p[2] - pz) * k / n
						if Height.streamWater(x, z) then
							t.truthy(Height.streamDeckAt(x, z) ~= nil, `{s.id}: wet only on a crossing at ({x}, {z})`)
						end
					end
					px, pz = p[1], p[2]
				end
			end
		end
		-- each crossing itself: a way over it
		for _, x in c.crossings do
			local dx, dz = x.bx - x.ax, x.bz - x.az
			local l = math.sqrt(dx * dx + dz * dz)
			local o = WalkWay.CROSS_OUT + 2
			local pts = WalkWay.find(
				way,
				x.ax - dx / l * o,
				x.az - dz / l * o,
				x.bx + dx / l * o,
				x.bz + dz / l * o,
				{ maxNodes = 20000 }
			)
			t.truthy(pts ~= nil, `{x.id}: a way over it`)
		end
	end)

	t.test(
		"a walker on a crossing's link stands on its deck, on the game's ground and on plain ground alike",
		function()
			-- (AI/TownAI's ground: WalkWay.deckAt over the walker's own ground; the decks are the town data's, so on the v5.4
			-- ground the town's specs run on, which has no streams carved, a walker still walks up onto the deck's top)
			local data = Data.default()
			for _, mode in { "game", "plain" } do
				local was = Height.configured()
				Height.configure(if mode == "game" then ext else nil)
				local way = WalkWay.new({ data = data })
				for _, l in WalkWay.crossingLinks(data) do
					local n = math.ceil(math.sqrt((l[3] - l[1]) ^ 2 + (l[4] - l[2]) ^ 2) / 0.25)
					local prev: number? = nil
					local worst = 0
					for k = 0, n do
						local x, z = l[1] + (l[3] - l[1]) * k / n, l[2] + (l[4] - l[2]) * k / n
						local y = WalkWay.deckAt(way, x, z, Height.at(x, z))
						local deck = Streams.deckAt(L, x, z)
						if deck then
							t.truthy(y >= deck - 1e-9, `{mode}: on the deck at ({x}, {z})`)
						end
						if prev then
							worst = math.max(worst, math.abs(y - (prev :: number)))
						end
						prev = y
					end
					t.truthy(
						worst <= 0.4,
						`{mode}: no step up or down along the link from ({l[1]}, {l[2]}): {worst} st a quarter stud`
					)
				end
				Height.configure(was)
			end
			Height.configure(ext)
		end
	)

	t.test("the roads over the culverts are dry road: the traffic is untouched", function()
		local exp = Data.default():module("Expansion") :: any
		local roads = {}
		for _, r in exp.streets do
			roads[r.id] = r
		end
		for _, k in c.culverts do
			local r = roads[k.road]
			for u = r.start, r["end"], 2 do
				for _, off in { -r.width / 2 + 1, 0, r.width / 2 - 1 } do
					local x, z = if r.axis == "z" then r.coord + off else u, if r.axis == "z" then u else r.coord + off
					t.truthy(Ground.surfaceKind(x, z) == "terrain", `{k.road} at ({x}, {z}) is dry`)
				end
			end
		end
	end)

	t.test("water hurts the Spicy Rodent and infected squirrels: 15 going in, once a dip, 10 a second in it", function()
		local P = WaterHarm.params()
		t.eq(P.entry, 15)
		t.eq(P.perSecond, 10)
		t.eq(Tunables.get("rodent.maxHealth"), 100)
		t.truthy(WaterHarm.hurts({ species = "squirrel", variant = "spicy" }), "the Spicy Rodent")
		t.truthy(WaterHarm.hurts({ species = "rodent", variant = "x" }), "a rodent body")
		t.truthy(WaterHarm.hurts({ species = "squirrel", variant = "grey", infected = true }), "an infected squirrel")
		t.truthy(not WaterHarm.hurts({ species = "squirrel", variant = "grey" }), "never an ordinary squirrel")
		t.truthy(not WaterHarm.hurts({ species = "human", variant = "x", infected = true }), "never a person")
		t.truthy(not WaterHarm.hurts({ species = "deer", variant = "x" }), "never an animal")
		-- the rules: one entry hit, whole points a second, the grace
		local st = WaterHarm.new()
		local d, entered, puff = WaterHarm.step(st, true, 0, 0.1, P)
		t.eq(d, 15)
		t.truthy(entered and puff, "the entry's hit and puff")
		local total = 0
		for k = 1, 20 do
			total += (WaterHarm.step(st, true, k * 0.1, 0.1, P))
		end
		t.eq(total, 20, "two seconds in it")
		-- out and straight back (a splash at the edge, the return to the bank): no second entry hit
		WaterHarm.step(st, false, 2.1, 0.1, P)
		t.eq((WaterHarm.step(st, true, 2.2, 0.1, P)), 0)
		WaterHarm.step(st, false, 2.3, 0.1, P)
		t.eq((WaterHarm.step(st, true, 2.3 + P.grace + 0.2, 0.1, P)), 15, "a new dip after the grace")
		-- the client's river recovery: a landing it never saw in the water is one dip, the quay after it dry
		local r = WaterHarm.new()
		t.eq((WaterHarm.step(r, false, 0, 0.1, P, true)), 15)
		t.eq((WaterHarm.step(r, false, 0.1, 0.1, P)), 0)
		t.eq((WaterHarm.step(r, true, 0.2, 0.1, P)), 0, "seen in the water after the landing: the same dip")
	end)

	t.test("the server's water: every kind found, and only the hurt bodies hurt", function()
		local W = WaterHarm.world({
			lots = Data.default():lots(),
			parts = function(x: number, _y: number, z: number): boolean
				return x == 5000 and z == -5000
			end,
		})
		local R, S = Height.RIVER, Height.STUDS_PER_UNIT
		t.eq(WaterHarm.inWater(W, Height.riverCenterU(0) * S, R.bedY * S, 0), "river")
		local sx = 1500
		local sz = Backdrop.shoreZ(sx) + 10
		t.eq(WaterHarm.inWater(W, sx, Backdrop.groundAt(sx, sz), sz), "sea")
		for _, s in c.streams do
			local p = s.points[2]
			t.eq(WaterHarm.inWater(W, p.x, Height.at(p.x, p.z), p.z), "stream", s.id)
			t.eq(WaterHarm.inWater(W, p.x, p.water + 4, p.z), nil, `{s.id}: over it is not in it`)
		end
		-- (a water lot's plate lies level at the lowest ground of its footprint: feet on it, and a stud over it)
		for _, l in W.lots do
			local x, z = (l.x0 + l.x1) / 2, (l.z0 + l.z1) / 2
			t.eq(WaterHarm.inWater(W, x, l.level, z), "pool")
			t.eq(WaterHarm.inWater(W, x, l.level + 3, z), nil, "over a pool is not in it")
		end
		t.truthy(#W.lots >= 4, `the water lots: {#W.lots}`)
		t.eq(WaterHarm.inWater(W, 5000, 0, -5000), "part")
		t.eq(WaterHarm.inWater(W, 0, Height.at(0, 0), 0), nil, "dry ground")
		-- the service: four bodies standing in stream B, one splashing back from the river
		local b = c.streams[2].points[3]
		local y = Height.at(b.x, b.z)
		local hurt: { [string]: number } = {}
		local landings = 0
		local svc = WaterHarmService.new({
			world = W,
			bodies = function(): { any }
				return {
					{ id = "rodent", species = "squirrel", variant = "spicy", x = b.x, y = y, z = b.z },
					{ id = "sick", species = "squirrel", variant = "grey", infected = true, x = b.x, y = y, z = b.z },
					{ id = "plain", species = "squirrel", variant = "grey", x = b.x, y = y, z = b.z },
					{ id = "person", species = "human", variant = "x", x = b.x, y = y, z = b.z },
					{ id = "quay", species = "squirrel", variant = "spicy", x = 0, y = 50, z = 0, landings = landings },
				}
			end,
			hurt = function(id: any, amount: number, _entered: boolean)
				hurt[id] = (hurt[id] or 0) + amount
			end,
		})
		for k = 1, 30 do
			if k == 10 then
				landings = 1
			end
			svc:step(0.1, k * 0.1)
		end
		t.eq(hurt.rodent, 15 + 29, "the rodent: in, then 2.9 s at 10 a second")
		t.eq(hurt.sick, 15 + 29, "the infected squirrel too")
		t.eq(hurt.plain, nil, "never an ordinary squirrel")
		t.eq(hurt.person, nil, "never a person")
		t.eq(hurt.quay, 15, "the river's landing: one hit, none on the quay")
	end)
end
