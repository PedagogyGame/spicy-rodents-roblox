--!strict
-- The gopher burrows as data (BRIEF_ADDENDUM D53; Shared/World/BurrowLayout over data/burrows.json and the owner's kit
-- in data/art/burrow_modules.json, compiled to generated/Burrows.luau and appended to the Registry by Shared/Data).
--   compiled: four to six networks on the sites the owner named (lawns, the park, under a big tree's roots, a pebble
--   garden, the beach dunes: the sand mouths on the beach), the same when built again, every piece of his kit used
--   (Straight, Curve, YJunction, RootWiggle; CozyNest, Pantry, Hangout; MeadowMound, RootsideEntrance,
--   PebbleGardenEntrance, SandDuneExit), BurrowLayout.check clean on the game's ground: every socket joined, every
--   mouth on the ground with a way to the nest, the bore holding the section, earth over every deep piece, no two
--   pieces in each other
--   the routes: Registry records on the enclosed-run contract (kind tunnel, origin burrow, the squirrel's own pace),
--   ids 9601-9699 and clear of every other route, valid as a set; each network one space
--   the scale: 3 studs a metre, the bore 4.6 wide and 4.4 high against the squirrel's 1.6 x 1.7; along every run the
--   tunnel camera's eye (Client/Camera/CameraRig: 0.55 over the head) has room each side and overhead
--   clear of the town: every piece's footprint, door and gopher spot off every road, path, lot, pad, venue and collider
--   (tests/lib/WoodsWorld's world), every traffic lane, the storm drains' carves, the balloon pads, the player homes,
--   the hollow trees; nothing of the baked town in a carve; inside the game's world clamp
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Balloon = require("@shared/Rides/Balloon")
local BurrowLayout = require("@shared/World/BurrowLayout")
local Data = require("@shared/Data")
local Enclosure = require("@shared/Routes/Enclosure")
local Height = require("@shared/World/Height")
local PlayerHomes = require("@shared/World/PlayerHomes")
local SewerLayout = require("@shared/World/SewerLayout")
local BakedWorld = require("@tests/lib/BakedWorld")
local BurrowWorld = require("@tests/lib/BurrowWorld")
local WoodsWorld = require("@tests/lib/WoodsWorld")
local Build = require("../../tools/bake/burrows/Build")

local KIT = {
	"Straight",
	"Curve",
	"YJunction",
	"RootWiggle",
	"CozyNest",
	"Pantry",
	"Hangout",
	"MeadowMound",
	"RootsideEntrance",
	"PebbleGardenEntrance",
	"SandDuneExit",
}
local CLEAR = 3 -- studs from a piece's footprint (its bounds grown a stud), a door or a spot to anything on the list
local SEWER_CLEAR = 10
local PAD_CLEAR = 30
local SPU = 2.5 -- data/hollows.json: studs per design unit

-- the level corners of a piece's bounds (world), grown by `pad`
local function corners(p: BurrowLayout.Piece, pad: number): { { number } }
	local f = p.frame
	local c, s = math.cos(f[4]), math.sin(f[4])
	local out = {}
	for _, q in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } } do
		local lx = p.centre[1] + q[1] * (p.size[1] / 2 + pad)
		local lz = p.centre[3] + q[2] * (p.size[3] / 2 + pad)
		table.insert(out, { f[1] + lx * c + lz * s, f[3] - lx * s + lz * c })
	end
	return out
end

local function inPoly(poly: { { number } }, x: number, z: number): boolean
	local inside = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
		j = i
	end
	return inside
end

-- distance from a point to a segment
local function segDist(x: number, z: number, ax: number, az: number, bx: number, bz: number): number
	local vx, vz = bx - ax, bz - az
	local l2 = vx * vx + vz * vz
	local u = if l2 > 0 then math.clamp(((x - ax) * vx + (z - az) * vz) / l2, 0, 1) else 0
	return math.sqrt((ax + vx * u - x) ^ 2 + (az + vz * u - z) ^ 2)
end

-- the level distance from a convex footprint to a point (0 inside)
local function polyDist(poly: { { number } }, x: number, z: number): number
	if inPoly(poly, x, z) then
		return 0
	end
	local d = math.huge
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		d = math.min(d, segDist(x, z, a[1], a[2], b[1], b[2]))
	end
	return d
end

-- the level distance from a footprint to an axis-aligned rectangle (0 when they meet)
local function polyRectDist(poly: { { number } }, x0: number, z0: number, x1: number, z1: number): number
	local rect = { { x0, z0 }, { x1, z0 }, { x1, z1 }, { x0, z1 } }
	local d = math.huge
	for _, q in poly do
		d = math.min(d, polyDist(rect, q[1], q[2]))
	end
	for _, q in rect do
		d = math.min(d, polyDist(poly, q[1], q[2]))
	end
	return d
end

-- the level distance from a footprint to a WoodsPlan item
local function itemDist(poly: { { number } }, it: any): number
	if it.shape == "rect" then
		return polyRectDist(poly, it.x0, it.z0, it.x1, it.z1)
	elseif it.shape == "seg" then
		local d = math.huge
		for i = 1, #poly do
			local a, b = poly[i], poly[i % #poly + 1]
			-- (segment to segment: the ends of each against the other)
			d = math.min(
				d,
				segDist(it.ax, it.az, a[1], a[2], b[1], b[2]),
				segDist(it.bx, it.bz, a[1], a[2], b[1], b[2]),
				segDist(a[1], a[2], it.ax, it.az, it.bx, it.bz),
				segDist(b[1], b[2], it.ax, it.az, it.bx, it.bz)
			)
		end
		if inPoly(poly, it.ax, it.az) then
			d = 0
		end
		return d - it.r
	end
	return polyDist(poly, it.ax, it.az) - it.r
end

return function(t)
	local data = Data.default()
	local layout = BurrowLayout.default() :: BurrowLayout.Layout
	local reg = data:routes()
	local doc = serde.decode("json", fs.readFile("data/burrows.json"))
	local art = BurrowWorld.art()

	t.test(
		"compiled: five networks on the owner's sites, every piece of his kit, check() clean on the ground",
		function()
			t.truthy(layout ~= nil, "generated/Burrows.luau is compiled and Shared/Data has it")
			t.truthy(#layout.networks >= 4 and #layout.networks <= 6, "four to six networks")
			local sites: { [string]: boolean } = {}
			local gophers = 0
			for _, n in layout.networks do
				sites[n.site] = true
				gophers += n.gophers
				t.truthy(n.gophers >= 2 and n.gophers <= 4, `{n.id}: two to four gophers`)
				t.eq(n.space, `burrow.{n.id}`)
			end
			for _, s in { "lawn", "roots", "pebbles", "dunes" } do
				t.truthy(sites[s], `a network on site {s}`)
			end
			t.truthy(gophers <= 16, `{gophers} gophers in all (the budget: 16)`)
			local used: { [string]: number } = {}
			for _, p in layout.pieces do
				used[p.module] = (used[p.module] or 0) + 1
			end
			for _, k in KIT do
				t.truthy((used[k] or 0) >= 1, `the kit's {k} is used`)
			end
			-- the sand mouths on the beach, the others not
			for _, m in layout.mouths do
				local net = layout.network(m.net) :: BurrowLayout.Network
				t.eq(m.module == "SandDuneExit", net.site == "dunes", `{m.id}: {m.module} on {net.site}`)
			end
			BurrowWorld.withGround(function()
				local ground = function(x: number, z: number): number
					return Height.at(x, z)
				end
				local errs = BurrowLayout.check(layout.data, art.modules, ground)
				t.eq(#errs, 0, table.concat(errs, "\n"))
				-- built the same again (tools/compile check holds generated/ to it)
				local again = BurrowLayout.build(doc, art.modules, { ground = ground })
				t.eq(#again.pieces, #layout.pieces)
				t.eq(#again.routes, #layout.routes)
				t.eq(#again.carves, #layout.carves)
				t.deepEq(again.mouths, layout.data.mouths)
			end)
		end
	)

	t.test("routes: enclosed tunnels at the squirrel's own pace, ids 9601-9699, one space a network", function()
		local seen: { [string]: boolean } = {}
		local recs = {}
		for _, r in layout.routes do
			t.truthy(r.id >= 9601 and r.id <= 9699, tostring(r.id))
			local route = reg:get(r.id) :: any
			t.truthy(route ~= nil, `route {r.id} is in the Registry`)
			t.eq(route.kind, Enclosure.KIND)
			t.eq(route.origin, "burrow")
			t.eq(route.speedMult, 1, "the squirrel's own pace")
			t.eq(route.flags.treeTravel, false)
			t.eq(#Enclosure.validate(r.enclosure, r.kind), 0)
			t.eq(Enclosure.zone(route), layout.spaceOf(r.id))
			seen[Enclosure.zone(route) :: string] = true
			table.insert(recs, r)
		end
		local setErrs = Enclosure.validateSet(recs)
		t.eq(#setErrs, 0, table.concat(setErrs, "\n"))
		for _, n in layout.networks do
			t.truthy(seen[n.space], `{n.id} has its runs`)
		end
		local counts: { [number]: number } = {}
		for _, r in reg:all() do
			counts[r.id] = (counts[r.id] or 0) + 1
			if r.origin ~= "burrow" then
				t.truthy(r.id < 9601 or r.id > 9699, `route {r.id} ({r.origin}) in the burrow range`)
			end
		end
		for id, n in counts do
			t.eq(n, 1, `route id {id} once`)
		end
	end)

	t.test("every mouth: two or more a network, on the ground, a way in to the nest", function()
		BurrowWorld.withGround(function()
			for _, n in layout.networks do
				local ms = layout.mouthsOf(n.id)
				t.truthy(#ms >= 2, `{n.id}: two mouths or more`)
				for _, m in ms do
					t.near(Height.at(m.x, m.z), m.y, BurrowLayout.C.mouthLevel, `{m.id}: its floor on the ground`)
					t.near(Height.at(m.door[1], m.door[3]), m.door[2], 0.05, `{m.id}: the door on the ground`)
					local path = layout.pathIn(m.id)
					t.truthy(#path >= 2, `{m.id}: a way in`)
					local last = path[#path]
					t.near(last[1], n.nest[1], 0.01)
					t.near(last[3], n.nest[3], 0.01)
					for i, q in path do
						if i > 1 then
							t.eq(layout.contains(q[1], q[2] + 0.5, q[3]), n.space, `{m.id}: the way in stays in`)
						end
					end
				end
			end
		end)
	end)

	t.test("the scale: 3 studs a metre; the bore holds the body and the tunnel camera's eye", function()
		t.eq(doc.scale, 3)
		t.eq(art.studsPerMetre, 3)
		local st = art.modules.Straight
		t.truthy(st.clearance.width >= 4.5, "the bore 4.6 wide at mid height")
		t.truthy(st.clearance.ceiling >= 4.4, "and 4.4 high inside")
		t.truthy(st.clearance.width >= 2.5 * Enclosure.BODY.width, "room to turn: over twice the body's width")
		t.truthy(BurrowLayout.C.width >= Enclosure.BODY.width and BurrowLayout.C.height >= Enclosure.BODY.height)
		-- along every run, from the eye (0.55 over the head: CameraRig.tunnelPoint) the lining is clear each side and
		-- overhead (in the rooms' and the junctions' middles too)
		local baked = BurrowWorld.build(layout)
		local EYE = Enclosure.BODY.height + 0.55
		local worst = math.huge
		for _, r in layout.routes do
			local route = reg:get(r.id) :: any
			for i = 0, 40 do
				local q = reg:pointAt(route, i / 40)
				local ex, ey, ez = q.x, q.y + EYE, q.z
				local up = baked.raycast(ex, ey, ez, 0, 3, 0)
				local over = if up then up * 3 else 3
				if over < 0.5 then
					print(
						r.id,
						i / 40,
						q.x,
						q.y,
						q.z,
						over,
						(select(2, baked.raycast(ex, ey, ez, 0, 3, 0)) :: any).path
					)
				end
				t.truthy(over >= 0.5, `{r.id} t {i / 40}: room over the eye ({over})`)
				for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					local hit = baked.raycast(ex, ey, ez, d[1] * 3, 0, d[2] * 3)
					local dist = if hit then hit * 3 else 3
					worst = math.min(worst, dist)
				end
			end
		end
		print(`      the nearest lining to the tunnel camera's eye, level: {math.floor(worst * 100) / 100} studs`)
		t.truthy(worst >= 1.0, "a stud or more round the eye everywhere")
	end)

	t.test("clear of the town: roads, paths, lots, pads, venues, lanes, the drains, the balloon pads, homes", function()
		local ctx = WoodsWorld.new()
		local d = ctx.data
		local lanes: { { number } } = {}
		for _, l in d:lanes() do
			local p = l.path
			if p and p.axis == "z" then
				table.insert(lanes, { p.coord, p.start, p.coord, p["end"] })
			elseif p and p.axis == "x" then
				table.insert(lanes, { p.start, p.coord, p["end"], p.coord })
			end
		end
		t.truthy(#lanes > 0)
		local hollows: { { any } } = {}
		for _, h in (d:hollows() :: any).hollows or d:hollows() do
			table.insert(hollows, { h.x * SPU, h.z * SPU, 25, `hollow {h.id}` })
		end
		local sewers = SewerLayout.default() :: any
		local clamp = Height.worldClamp()
		for _, p in layout.pieces do
			local poly = corners(p, 1.0)
			-- the town's list (districts are zones a network may lie in; trees: a big tree's roots are a site; the
			-- sky lift's cable is overhead)
			for _, it in ctx.world.items do
				if string.sub(it.what, 1, 5) == "zone " or it.tree or it.what == "ride cable" then
					continue
				end
				local dd = itemDist(poly, it)
				t.truthy(dd >= CLEAR, `{p.id}: {it.what} {math.floor(dd * 10) / 10} studs off`)
			end
			for _, l in lanes do
				local dd = itemDist(poly, { shape = "seg", ax = l[1], az = l[2], bx = l[3], bz = l[4], r = 3 })
				t.truthy(dd >= CLEAR, `{p.id}: a traffic lane {math.floor(dd)} studs off`)
			end
			for _, b in sewers.carveBoxes() do
				local dd = polyRectDist(poly, b.x0, b.z0, b.x1, b.z1)
				t.truthy(dd >= SEWER_CLEAR, `{p.id}: a storm drain's carve {math.floor(dd)} studs off`)
			end
			for _, s in Balloon.STATIONS do
				t.truthy(polyDist(poly, s.x, s.z) >= PAD_CLEAR, `{p.id}: the balloon pad {s.id}`)
			end
			for _, h in PlayerHomes.HOMES do
				local dd = polyRectDist(poly, h.x - h.hw, h.z - h.hd, h.x + h.hw, h.z + h.hd)
				t.truthy(dd >= CLEAR, `{p.id}: the player home {h.lot}`)
			end
			for _, h in hollows do
				t.truthy(polyDist(poly, h[1], h[2]) >= h[3], `{p.id}: {h[4]}`)
			end
			for _, q in poly do
				t.truthy(
					q[1] >= clamp.minX and q[1] <= clamp.maxX and q[2] >= clamp.minZ and q[2] <= clamp.maxZ,
					`{p.id}: inside the world clamp`
				)
			end
		end
		-- the doors and the gophers' spots in front of the mouths too
		for _, m in layout.mouths do
			for _, q in { m.door, table.unpack(m.spots) } do
				local dot = {
					{ q[1] - 1.5, q[3] - 1.5 },
					{ q[1] + 1.5, q[3] - 1.5 },
					{ q[1] + 1.5, q[3] + 1.5 },
					{
						q[1] - 1.5,
						q[3] + 1.5,
					},
				}
				for _, it in ctx.world.items do
					if string.sub(it.what, 1, 5) == "zone " or it.tree or it.what == "ride cable" then
						continue
					end
					t.truthy(itemDist(dot, it) >= CLEAR, `{m.id}: a spot near {it.what}`)
				end
			end
		end
		Height.configure(nil)
	end)

	t.test(
		"the baked town: nothing colliding or seen in a carve or a hump (every bake but the far backdrop)",
		function()
			local files = {}
			for _, f in fs.readDir("build") do
				-- (the far backdrop and the editor's ground plate are scenery and a plate under everything: not the town)
				if
					string.sub(f, -5) == ".rbxm"
					and f ~= "Burrows.rbxm"
					and f ~= "Backdrop.rbxm"
					and f ~= "EditorGround.rbxm"
				then
					table.insert(files, f)
				end
			end
			table.sort(files)
			t.truthy(table.find(files, "Town.rbxm") ~= nil, "build/Town.rbxm (lune run tools/bake/main.luau)")
			local boxes = {}
			for _, b in layout.carveBoxes() do
				table.insert(boxes, b)
			end
			for _, b in layout.humpBoxes() do
				table.insert(boxes, b)
			end
			for _, f in files do
				local world = BakedWorld.load(`build/{f}`)
				for _, b in boxes do
					local cf = Build.cframe(roblox, b.cf)
					local rv, uv, zv = cf.RightVector, cf.UpVector, -cf.LookVector
					local ax = { rv.X, rv.Y, rv.Z }
					local ay = { uv.X, uv.Y, uv.Z }
					local az = { zv.X, zv.Y, zv.Z }
					local over = world.overlapBox(
						b.cf[1],
						b.cf[2],
						b.cf[3],
						{ ax, ay, az },
						{ b.size[1] / 2, b.size[2] / 2, b.size[3] / 2 },
						function(p: BakedWorld.Part): boolean
							-- (a tree's drawn bark mesh is a box round its whole root flare, which reaches under the lawn: the
							-- roots are a site; its colliding trunk and boughs still count)
							local treeArt = string.match(p.path, "^Props%.Tree_%d+%.Bark$") ~= nil
							return p.collide or (p.visible and not treeArt)
						end
					)
					for _, p in over do
						t.truthy(false, `{f}: {p.path} in the burrow box of {b.piece}`)
					end
				end
			end
		end
	)
end
