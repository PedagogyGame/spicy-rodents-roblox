--!strict
-- D54 streams, the terrain (World/Streams through World/Height and World/WaterColumns; data/streams.json,
-- docs/design/d54_streams_and_water.md): every stream is whole and joins its source and its ending; the water is
-- 0.8 to 1.5 st deep and as wide as the design; the culverts leave the roads as they were; the river's ends are closed
-- (no water face stands over lower ground anywhere along them: the check runs over every wet terrain column of the
-- river, the streams and the ponds, as the boot terrain writes them); the streams keep clear of the buildings, the
-- players' homes, the balloon pads, the burrows, the storm drains and the cemetery.
local Height = require("@shared/World/Height")
local Backdrop = require("@shared/World/Backdrop")
local Streams = require("@shared/World/Streams")
local WaterColumns = require("@shared/World/WaterColumns")
local Data = require("@shared/Data")
local Colliders = require("@shared/World/Colliders")
local PlayerHomes = require("@shared/World/PlayerHomes")
local Balloon = require("@shared/Rides/Balloon")
local BurrowLayout = require("@shared/World/BurrowLayout")
local SewerLayout = require("@shared/World/SewerLayout")
local Ground = require("@shared/World/Ground")

local ext = require("../../generated/TerrainExtensions") :: any

return function(t)
	Height.configure(ext)
	Backdrop.reset()
	local L = Height.streams() :: Streams.Layout
	local c = ext.streams :: Streams.Compiled

	t.test("the four streams and four ponds are on the configured ground", function()
		t.truthy(L ~= nil, "Height.configure(TerrainExtensions) carries the streams")
		local ids = {}
		for _, s in c.streams do
			ids[s.id] = s.name
		end
		t.eq(ids.A, "Willow Mouth")
		t.eq(ids.B, "Dune Brook")
		t.eq(ids.C, "Sycamore Run")
		t.eq(ids.D, "Southwood Brook")
		t.eq(#c.ponds, 4)
		-- (the design's endings: C ends at Sycamore Pond, no option E)
		local ends = {}
		for _, s in c.streams do
			ends[s.id] = s.from .. ">" .. s.to
		end
		t.eq(ends.A, "weir_pool>sea")
		t.eq(ends.B, "river_north>cedar_marsh")
		t.eq(ends.C, "cedar_marsh>sycamore_pond")
		t.eq(ends.D, "river_south>fern_pond")
	end)

	t.test(
		"every stream is continuous: water all along its line but in its culvert, joined to its source and end",
		function()
			local ponds = {}
			for _, p in c.ponds do
				ponds[p.id] = p
			end
			for _, s in c.streams do
				local dry, n = 0, 0
				for d = 0, s.length, 2 do
					local x, z = Streams.at(s.points, d)
					if Streams.featureAt(L, x, z) ~= "culvert" then
						n += 1
						local _, w = WaterColumns.at(x, z)
						if w == nil then
							dry += 1
						end
					end
				end
				t.eq(dry, 0, `{s.id}: dry points along its line (of {n})`)
				-- a pond source or ending holds the end point, and the water carries on into it
				for _, e in { { s.from, s.points[1] }, { s.to, s.points[#s.points] } } do
					local p = ponds[e[1]]
					if p then
						local q = e[2]
						t.truthy(((q.x - p.cx) / p.rx) ^ 2 + ((q.z - p.cz) / p.rz) ^ 2 < 1, `{s.id} joins {p.id}`)
						t.truthy(math.abs(q.water - p.water) <= 0.1, `{s.id}'s water meets {p.id}'s`)
					end
				end
				if s.to == "sea" then
					local q = s.points[#s.points]
					t.truthy(q.z > Backdrop.shoreZ(q.x), `{s.id} reaches past the waterline`)
					t.eq(q.water, Backdrop.SEA_Y, `{s.id} meets the sea at its level`)
				end
			end
			-- the falls at the river's ends: A from Weir Pool under Willow Falls, B and D at the footings
			t.truthy(
				ponds.weir_pool.cz - ponds.weir_pool.rz >= c.walls[1].z1,
				"Weir Pool lies at the north footing's foot"
			)
		end
	)

	t.test("depth 0.8 to 1.5 st and the design's widths (6 to 9, A opening to 14 at the beach)", function()
		for _, s in c.streams do
			local lo, hi = math.huge, -math.huge
			local wlo, whi = math.huge, -math.huge
			for d = 4, s.length - 4, 3 do
				local x, z, i = Streams.at(s.points, d)
				if Streams.featureAt(L, x, z) == "stream" then
					local h, w = WaterColumns.at(x, z)
					if w then
						lo, hi = math.min(lo, w - h), math.max(hi, w - h)
					end
					-- the wet width square across the line (World/Height's own water, every half stud)
					local a, b = s.points[i], s.points[i + 1]
					local dx, dz = b.x - a.x, b.z - a.z
					local l = math.sqrt(dx * dx + dz * dz)
					local nx, nz = -dz / l, dx / l
					local span = 0
					for o = -12, 12, 0.5 do
						if Height.streamWater(x + nx * o, z + nz * o) then
							span += 0.5
						end
					end
					-- (only where nothing else lies alongside: a pond, a junction)
					local px, pz = x + nx * 9, z + nz * 9
					local qx, qz = x - nx * 9, z - nz * 9
					if Streams.featureAt(L, px, pz) == nil and Streams.featureAt(L, qx, qz) == nil then
						wlo, whi = math.min(wlo, span), math.max(whi, span)
					end
				end
			end
			t.truthy(lo >= 0.8 - 1e-6 and hi <= 1.5 + 1e-6, `{s.id}: depth {lo}..{hi}`)
			t.truthy(wlo >= 5.5 and whi <= 15, `{s.id}: width {wlo}..{whi}`)
		end
		for _, p in c.ponds do
			local lo, hi = math.huge, -math.huge
			for i = -8, 8 do
				for j = -8, 8 do
					local u, v = i / 10, j / 10
					if u * u + v * v < 0.6 then
						local h, w = WaterColumns.at(p.cx + p.rx * u, p.cz + p.rz * v)
						t.truthy(w ~= nil, `{p.id}: wet inside`)
						if w then
							lo, hi = math.min(lo, w - h), math.max(hi, w - h)
						end
					end
				end
			end
			t.truthy(lo >= 0.8 - 1e-6 and hi <= 1.5 + 1e-6, `{p.id}: depth {lo}..{hi}`)
		end
	end)

	t.test("culverts: the roads and pavements over them stand exactly where they stood", function()
		local plain = table.clone(ext)
		plain.streams = nil
		local roads = Data.default():module("Expansion") :: any
		local byId = {}
		for _, r in roads.streets do
			byId[r.id] = r
		end
		for _, k in c.culverts do
			t.truthy(byId[k.road] ~= nil, `{k.id}: its road {k.road} exists`)
			local before = {}
			Height.configure(plain)
			for x = k.x0, k.x1, 2 do
				for z = k.z0, k.z1, 2 do
					table.insert(before, Height.at(x, z))
				end
			end
			Height.configure(ext)
			local i, worst = 0, 0
			for x = k.x0, k.x1, 2 do
				for z = k.z0, k.z1, 2 do
					i += 1
					worst = math.max(worst, math.abs(Height.at(x, z) - before[i]))
					t.eq(Height.streamWater(x, z), nil, `{k.id}: no water over the road at ({x}, {z})`)
				end
			end
			t.eq(worst, 0, `{k.id}: the ground under {k.road}`)
			-- the road's whole carriageway and pavements lie inside the culvert
			local r = byId[k.road]
			-- (a sidewalk's offset is its centre line's off the road's)
			local reach = math.max(r.width / 2, if r.sidewalk then r.sidewalk.offset + r.sidewalk.width / 2 else 0)
			if r.axis == "z" then
				t.truthy(k.x0 <= r.coord - reach and k.x1 >= r.coord + reach, `{k.id} spans {k.road}`)
			else
				t.truthy(k.z0 <= r.coord - reach and k.z1 >= r.coord + reach, `{k.id} spans {k.road}`)
			end
		end
	end)

	t.test("no water face stands over lower ground: the river's ends closed, the streams within their banks", function()
		local b = c.bounds
		local cache: { [number]: { any } } = {}
		local function col(x: number, z: number): (number, number?, string?)
			local k = x * 65536 + z
			local v = cache[k]
			if v == nil then
				local h, w, kind = WaterColumns.at(x, z)
				v = { h, w, kind }
				cache[k] = v
			end
			return v[1], v[2], v[3]
		end
		-- the riffles and falls: a drop in a stream's water at a point (a face no taller than the drop is the riffle)
		local drops = {}
		for _, s in c.streams do
			for i = 2, #s.points do
				local drop = s.points[i - 1].water - s.points[i].water
				if drop > 0.02 then
					table.insert(drops, { x = s.points[i].x, z = s.points[i].z, r = s.points[i].half + 6, drop = drop })
				end
			end
		end
		local function atRiffle(x: number, z: number, face: number): boolean
			for _, d in drops do
				if (x - d.x) ^ 2 + (z - d.z) ^ 2 <= d.r * d.r and face <= d.drop + 0.05 then
					return true
				end
			end
			return false
		end
		local R, S = Height.RIVER, Height.STUDS_PER_UNIT
		local riverFaces, faces, wet = {}, {}, 0
		for x = WaterColumns.centre(b.minX), b.maxX, 4 do
			for z = WaterColumns.centre(b.minZ), b.maxZ, 4 do
				local _, w, kind = col(x, z)
				if w and kind ~= "sea" then
					wet += 1
					for _, o in { { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 } } do
						local h2, w2 = col(x + o[1], z + o[2])
						if w2 == nil and h2 < w - 0.05 then
							local face = w - h2
							if kind == "river" then
								table.insert(riverFaces, `({x + o[1]}, {z + o[2]}) {face}`)
							elseif not atRiffle(x, z, face) then
								table.insert(faces, `{kind} ({x}, {z}) over ({x + o[1]}, {z + o[2]}): {face}`)
							end
						end
					end
				end
			end
		end
		t.truthy(wet > 20000, `wet columns checked: {wet}`)
		t.eq(#riverFaces, 0, "the river's water over lower ground: " .. table.concat(riverFaces, "; "))
		t.eq(#faces, 0, "a stream's or pond's water over lower ground: " .. table.concat(faces, "; "))
		-- and both ends in particular: the column past each end, across the whole channel, is ground above the water
		for _, zEnd in { R.zMax * S + 2.5, R.zMin * S - 4 } do
			local cx = Height.riverCenterU(zEnd / S) * S
			for x = WaterColumns.centre(cx - R.halfWidth * S), cx + R.halfWidth * S, 4 do
				local h, w = col(x, WaterColumns.centre(zEnd))
				t.eq(w, nil, `past the river's end at ({x}, {zEnd})`)
				t.truthy(h >= Height.WATER_Y + 0.5, `the end footing at ({x}, {zEnd}): {h}`)
			end
		end
	end)

	t.test(
		"clearances (to the water's edge): buildings, homes, balloon pads, burrows, storm drains, cemetery",
		function()
			local data = Data.default()
			local col = Colliders.fromData(data)
			for _, box in col.boxes do
				local d = Streams.boxDistance(c, box.cx, box.cz, box.hw, box.hd)
				t.truthy(d >= 54, `building {box.id}: {d} st`)
			end
			local exp = data:module("Expansion") :: any
			for _, v in exp.venues do
				if v.position and v.footprint then
					local r = math.max(v.footprint.w, v.footprint.d) / 2
					local d = Streams.boxDistance(c, v.position.x, v.position.z, r, r)
					t.truthy(d >= 54, `venue {v.id} ({v.status}): {d} st`)
				end
			end
			for _, h in PlayerHomes.HOMES do
				local lot = data:lot(h.lot)
				local d = Streams.distance(c, lot.x, lot.z)
				t.truthy(d >= 900, `home {h.lot}: {d} st`)
			end
			for _, s in Balloon.STATIONS do
				local d = Streams.distance(c, s.x, s.z)
				t.truthy(d >= (if s.id == "kite_beach" then 60 else 250), `balloon pad {s.id}: {d} st`)
			end
			local burrows = BurrowLayout.default()
			t.truthy(burrows ~= nil, "the burrows")
			if burrows then
				for _, m in burrows.mouths do
					local d = Streams.distance(c, m.x, m.z)
					t.truthy(d >= (if m.net == "kite_dunes" then 30 else 200), `burrow mouth {m.id}: {d} st`)
				end
			end
			local sewers = SewerLayout.default()
			t.truthy(sewers ~= nil, "the storm drains")
			if sewers then
				for _, m in sewers.mouths do
					local d = Streams.distance(c, m.x, m.z)
					t.truthy(d >= 300, `storm drain mouth {m.id}: {d} st`)
				end
			end
			local cem = data:lot("north_cedar_rest_cemetery")
			t.truthy(cem ~= nil, "the cemetery")
			if cem and cem.footprint then
				local d = Streams.boxDistance(c, cem.x, cem.z, cem.footprint.w / 2, cem.footprint.d / 2)
				t.truthy(d >= 30, `the cemetery: {d} st`)
			end
		end
	)

	t.test("the ground knows the water and the crossings: kind, deck heights, walkers' decks over the water", function()
		for _, s in c.streams do
			local mid = s.points[math.max(2, #s.points // 2)]
			t.eq(Ground.surfaceKind(mid.x, mid.z), "water", `{s.id} mid`)
		end
		for _, x in c.crossings do
			local mx, mz = (x.ax + x.bx) / 2, (x.az + x.bz) / 2
			local deck = Height.streamDeckAt(mx, mz)
			t.truthy(deck ~= nil, `{x.id}: a deck over the water`)
			t.truthy((deck :: number) > x.water + 0.2, `{x.id}: above the water`)
			t.eq(Ground.surfaceKind(mx, mz), "deck", `{x.id}: a deck`)
			t.truthy(Ground.groundAt(mx, mz, (deck :: number) + 1) >= (deck :: number) - 1e-9, `{x.id}: stood on`)
		end
	end)
end
