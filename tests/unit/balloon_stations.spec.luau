--!strict
-- The hot air balloon's seven stations against the town's data (owner D48: "open flat clear ground ... never on a
-- road, path, lot, pad, venue site, hollow tree, harvest patch or traffic lane"): each station's footprint (the pad,
-- the sign, the stand and flag, the attendant) is clear of every road and paving, door, lot, pad, path, venue, collider,
-- telephone wire, the sky lift's cable and every nut spot (WorldGen/WoodsPlan's world: tests/lib/WoodsWorld), of every
-- traffic lane (generated Lanes), of the hollow trees and their premium forage gardens (generated Hollows, design
-- units x SPU) and of every tree's crown (the woods, the climbs, the route trees); the pad is flat enough and its top
-- is the ground's highest under it plus PAD_LIFT (a plinth on Lookout Hill's slope); the stations are in their areas;
-- North Park's and West Meadow's wild trees stand beside their pads (Balloon.treeDistance: the art's canopy kept off
-- the descent, so further than the brief's 25-35 studs; tests/unit/balloon_clearance.spec proves the canopy clear)
-- on clear ground.
local Balloon = require("@shared/Rides/Balloon")
local Height = require("@shared/World/Height")
local WoodsWorld = require("@tests/lib/WoodsWorld")

local CLEAR = 6 -- studs between a station's footprint and anything on the list
local SPU = 2.5 -- data/hollows.json: studs per design unit
local FLAT = 1.5 -- studs: the ground's rise and fall under a pad (not Lookout Hill's)
local LOOKOUT_FLAT = 9 -- the hill's slope under its plinth

local function distItem(it: any, x: number, z: number): number
	if it.shape == "rect" then
		local dx = math.max(it.x0 - x, 0, x - it.x1)
		local dz = math.max(it.z0 - z, 0, z - it.z1)
		return math.sqrt(dx * dx + dz * dz)
	elseif it.shape == "seg" then
		local ax, az, bx, bz = it.ax, it.az, it.bx, it.bz
		local vx, vz = bx - ax, bz - az
		local l2 = vx * vx + vz * vz
		local u = if l2 > 0 then math.clamp(((x - ax) * vx + (z - az) * vz) / l2, 0, 1) else 0
		return math.sqrt((ax + vx * u - x) ^ 2 + (az + vz * u - z) ^ 2) - it.r
	end
	return math.sqrt((it.ax - x) ^ 2 + (it.az - z) ^ 2) - it.r
end

-- the station's footprint: circles (x, z, radius)
local function footprint(i: number): { { number } }
	local s = Balloon.STATIONS[i]
	local out = { { s.x, s.z, Balloon.PAD_RADIUS } }
	local sx, _, sz = Balloon.signSpot(i)
	table.insert(out, { sx, sz, 3.5 })
	local fx, _, fz = Balloon.flagSpot(i)
	table.insert(out, { fx, fz, 3 })
	local ax, _, az = Balloon.attendantSpot(i)
	table.insert(out, { ax, az, 1.5 })
	return out
end

return function(t)
	local ctx = WoodsWorld.new()
	local d = ctx.data
	local trees: { { any } } = {}
	local ts = d:module("TreeShapes") :: any
	for _, tr in ts.woods.trees do
		local k = ts.woods.kinds[tr.kind]
		table.insert(trees, { tr.x, tr.z, k.crown * tr.scale, `woods {tr.kind}` })
	end
	for _, rt in ctx.routeTrees do
		table.insert(trees, { rt[1], rt[2], rt[3], `route tree {rt[4]}` })
	end
	local hollows: { { any } } = {}
	for _, h in (d:hollows() :: any).hollows or d:hollows() do
		table.insert(hollows, { h.x * SPU, h.z * SPU, 25, `hollow {h.id}` })
		for _, g in h.premiumForage or {} do
			if type(g.x) == "number" and type(g.z) == "number" then
				table.insert(hollows, { g.x * SPU, g.z * SPU, 10, `garden {g.id}` })
			end
		end
	end
	local lanes: { { number } } = {}
	for _, l in d:lanes() do
		local p = l.path
		if p and p.axis == "z" then
			table.insert(lanes, { p.coord, p.start, p.coord, p["end"] })
		elseif p and p.axis == "x" then
			table.insert(lanes, { p.start, p.coord, p["end"], p.coord })
		end
	end

	t.test("every station's footprint is clear of roads, paths, lots, pads, venues, wires and the like", function()
		for i, s in Balloon.STATIONS do
			for _, c in footprint(i) do
				for _, it in ctx.world.items do
					if string.sub(it.what, 1, 5) == "zone " or it.tree then
						continue -- (zones are districts a station may stand in; trees are below)
					end
					local dd = distItem(it, c[1], c[2]) - c[3]
					t.truthy(dd >= CLEAR, `{s.id}: {it.what} {math.floor(dd)} studs off`)
				end
			end
		end
	end)

	t.test("clear of every traffic lane", function()
		t.truthy(#lanes > 0)
		for i, s in Balloon.STATIONS do
			for _, c in footprint(i) do
				for _, l in lanes do
					local it = { shape = "seg", ax = l[1], az = l[2], bx = l[3], bz = l[4], r = 3 }
					t.truthy(distItem(it, c[1], c[2]) - c[3] >= CLEAR, `{s.id}: a lane`)
				end
			end
		end
	end)

	t.test("clear of the hollow trees, their gardens and every tree's crown", function()
		t.truthy(#hollows >= 12)
		for i, s in Balloon.STATIONS do
			for _, c in footprint(i) do
				for _, h in hollows do
					local dd = math.sqrt((h[1] - c[1]) ^ 2 + (h[2] - c[2]) ^ 2) - h[3] - c[3]
					t.truthy(dd >= CLEAR, `{s.id}: {h[4]}`)
				end
				for _, tr in trees do
					local dd = math.sqrt((tr[1] - c[1]) ^ 2 + (tr[2] - c[2]) ^ 2) - tr[3] - c[3]
					t.truthy(dd >= 0, `{s.id}: {tr[4]} {math.floor(dd)}`)
				end
			end
		end
	end)

	t.test(
		"inside the world, out of the water, on flat enough ground; the pad's top is the ground's highest",
		function()
			local cl = Height.worldClamp()
			for _, s in Balloon.STATIONS do
				t.truthy(s.x > cl.minX + 50 and s.x < cl.maxX - 50 and s.z > cl.minZ + 50 and s.z < cl.maxZ - 50, s.id)
				local lo, hi = math.huge, -math.huge
				for rr = 0, Balloon.PAD_RADIUS, 1 do
					for a = 0, 63 do
						local th = a * math.pi / 32
						local x, z = s.x + rr * math.cos(th), s.z + rr * math.sin(th)
						t.truthy(not Height.insideRiverWater(x, z), s.id)
						local h = Height.at(x, z)
						lo, hi = math.min(lo, h), math.max(hi, h)
					end
				end
				t.truthy(hi - lo <= (if s.id == "lookout" then LOOKOUT_FLAT else FLAT), `{s.id}: {hi - lo}`)
				t.truthy(s.y >= hi + Balloon.PAD_LIFT - 0.05, `{s.id}: the pad under the ground`)
				t.truthy(s.y <= hi + Balloon.PAD_LIFT + 0.5, `{s.id}: the pad floats`)
			end
		end
	)

	t.test("in their areas (owner D48)", function()
		local function at(id: string): any
			for _, s in Balloon.STATIONS do
				if s.id == id then
					return s
				end
			end
			error(id)
		end
		-- North Park: the park north of the town's centre; the west meadow past the Westside houses (x < -1300);
		-- the estates' lawn south of the town between the mansions; the meadow south of Bellwether Quay; the kite
		-- beach by the north shore; Lookout Hill within 300 of the sky lift's summit; the off-road district east
		local np, wm, es, qm, kb, lo, bf =
			at("north_park"),
			at("west_meadow"),
			at("estates"),
			at("quay_meadow"),
			at("kite_beach"),
			at("lookout"),
			at("back_field")
		t.truthy(np.z > 900 and np.x > -600 and np.x < 300)
		t.truthy(wm.x < -1300)
		t.truthy(es.z < -1000 and math.abs(es.x) < 300)
		t.truthy(qm.x > 2000 and qm.z < -600)
		t.truthy(kb.z > 1200)
		t.truthy(bf.x > 3100)
		local ex = d:module("Expansion") :: any
		local summit = nil
		for _, v in ex.venues do
			if v.id == "f3_hilltop" then
				summit = v
			end
		end
		t.truthy(summit ~= nil)
		local sv = summit :: any
		t.truthy(math.sqrt((lo.x - sv.position.x) ^ 2 + (lo.z - sv.position.z) ^ 2) < 300)
	end)

	t.test("the wild trees: beside North Park's and West Meadow's pads, on clear ground", function()
		local seen: { [string]: boolean } = {}
		for i, s in Balloon.STATIONS do
			local tx, tz = Balloon.treeSpot(i)
			if s.tree then
				seen[s.tree :: string] = true
				t.truthy(tx ~= nil and tz ~= nil)
				local dd = math.sqrt(((tx :: number) - s.x) ^ 2 + ((tz :: number) - s.z) ^ 2)
				t.near(dd, Balloon.treeDistance(s.tree :: string), 1e-6)
				-- beside the pad: the canopy's near edge within a few studs of the envelope's reach
				t.truthy(dd <= Balloon.TREES[s.tree :: string].reach + Balloon.ENVELOPE_RADIUS + 10)
				for _, it in ctx.world.items do
					if string.sub(it.what, 1, 5) ~= "zone " and not it.tree then
						t.truthy(distItem(it, tx :: number, tz :: number) >= 8, `{s.tree}: {it.what}`)
					end
				end
				for _, tr in trees do
					local d2 = math.sqrt((tr[1] - (tx :: number)) ^ 2 + (tr[2] - (tz :: number)) ^ 2) - tr[3]
					t.truthy(d2 >= 0, `{s.tree}: {tr[4]}`)
				end
			else
				t.eq(tx, nil)
			end
		end
		t.eq(seen.wild_a, true)
		t.eq(seen.wild_b, true)
		t.eq(Balloon.STATIONS[1].tree, "wild_a")
		t.eq(Balloon.STATIONS[7].tree, "wild_b")
	end)
end
