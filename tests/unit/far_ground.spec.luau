--!strict
-- The far town and the woods over streamed-out ground (the D48 ride review, F1 and F2: from the balloon, a client
-- that has not streamed the terrain in sees the backdrop's underlay 12-40 st under the real ground, and the far
-- houses and trees stood on the real ground floated over it; the 295 woods trees had no far stand-in at all).
--   * World/FarHills.sampler gives the underlay's own surface (as the bake draws it), nil off it; carvesOf passes a
--     sewer layout's carves as underlay takes them (the bake's and the client's sheet are the same);
--   * Shared/World/FarTown.plan reaches every body down to SINK under the underlay at its centre and corners (the
--     roof, the bands and the body's top unchanged), and crowns' trunks likewise;
--   * FarTown.woods: one far tree per woods tree Server/Assets/WoodsArt builds (named as its Model), a trunk and one
--     ellipsoid (two for a pine) inside the kind's leaves' box, its trunk down under the underlay.
local Height = require("@shared/World/Height")
local Backdrop = require("@shared/World/Backdrop")
local FarHills = require("@shared/World/FarHills")
local FarTown = require("@shared/World/FarTown")
local SewerLayout = require("@shared/World/SewerLayout")
local Data = require("@shared/Data")
local WoodsArt = require("@server/Assets/WoodsArt")
local Lots = require("../../generated/Lots")
local TreeArt = require("../../generated/TreeArt")

return function(t)
	local ext = require("../../generated/TerrainExtensions") :: any
	local function case(name: string, fn: () -> ())
		t.test(name, function()
			Height.configure(ext)
			Backdrop.reset()
			local ok, err = pcall(fn)
			Backdrop.reset()
			Height.configure(nil)
			if not ok then
				error(err, 0)
			end
		end)
	end

	local function brute(u: FarHills.Mesh, x: number, z: number): number?
		for _, tr in u.tris do
			local a, b, c = u.verts[tr.a], u.verts[tr.b], u.verts[tr.c]
			local det = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
			local l1 = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / det
			local l2 = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / det
			local l3 = 1 - l1 - l2
			if l1 >= -1e-9 and l2 >= -1e-9 and l3 >= -1e-9 then
				return l1 * a.y + l2 * b.y + l3 * c.y
			end
		end
		return nil
	end

	case("the underlay's sampler is its surface (and nil off it); carvesOf passes the sewer carves", function()
		t.eq(#FarHills.carvesOf(nil), 0)
		local layout = SewerLayout.default() :: any
		local carves = FarHills.carvesOf(layout)
		t.eq(#carves, #layout.carveBoxes())
		local u = FarHills.underlay(carves)
		local under = FarHills.sampler(u)
		for _, v in u.verts do
			t.near(under(v.x, v.z) :: number, v.y, 1e-6, `at the node ({v.x}, {v.z})`)
		end
		local c = Backdrop.clamp()
		local on, off = 0, 0
		for x = c.minX - 300, c.maxX + 300, 97 do
			for z = c.minZ - 300, 2000, 97 do
				local a, b = under(x, z), brute(u, x, z)
				t.eq(a == nil, b == nil, `covered at ({x}, {z})`)
				if a and b then
					t.near(a, b, 1e-6)
					on += 1
				else
					off += 1
				end
			end
		end
		t.truthy(on > 1000 and off > 100, `{on} on, {off} off`)
	end)

	t.test(
		"plan: with an underlay the body reaches SINK under it at its centre and corners; nothing else moves",
		function()
			local box =
				{ lot = "h1", cx = 100, cy = 12, cz = -50, sx = 30, sy = 16, sz = 20, color = { 200, 190, 170 } }
			local lots = { h1 = { id = "h1", type = "house", facing = "yaw 20 deg" } }
			local plain = FarTown.plan({ box }, lots)
			-- a sloping sheet 15..35 st under the box's floor
			local function under(x: number, z: number): number?
				return 4 - 25 - (x - 100) * 0.5 - (z + 50) * 0.2
			end
			local deep = FarTown.plan({ box }, lots, under)
			t.eq(#deep, #plain)
			local lowest = math.huge
			for _, dx in { -15, 15 } do
				for _, dz in { -10, 10 } do
					lowest = math.min(lowest, under(100 + dx, -50 + dz) :: number)
				end
			end
			for i, p in deep do
				local q = plain[i]
				t.eq(p.name, q.name)
				if p.name == "Body" then
					t.near(p.y - p.sy / 2, lowest - FarTown.SINK + 0.02 - 0.02, 0.05, "the foot under the underlay")
					t.near(p.y + p.sy / 2, q.y + q.sy / 2, 1e-9, "the body's top unchanged")
				else
					t.deepEq({ p.x, p.y, p.z, p.sx, p.sy, p.sz, p.yaw }, { q.x, q.y, q.z, q.sx, q.sy, q.sz, q.yaw })
				end
			end
			-- an underlay above the floor (never, but) leaves the body as it was; none there: as without one
			local high = FarTown.plan({ box }, lots, function()
				return 100
			end)
			local none = FarTown.plan({ box }, lots, function()
				return nil
			end)
			for i, p in plain do
				t.eq(high[i].sy, p.sy)
				t.eq(none[i].sy, p.sy)
			end
		end
	)

	case("the real town over the real underlay: no far house or town tree floats over it", function()
		local under = FarHills.sampler(FarHills.underlay(FarHills.carvesOf(SewerLayout.default())))
		local boxes, byId = {}, {}
		for _, lot in Lots :: any do
			if type(lot.x) == "number" and lot.footprint then
				byId[lot.id] = lot
				local sx, sz = lot.footprint.w * 0.6, lot.footprint.d * 0.6
				local g = Height.at(lot.x, lot.z) -- (stood on the terrain, as the Skyline's boxes are)
				table.insert(
					boxes,
					{ lot = lot.id, cx = lot.x, cy = g + 8, cz = lot.z, sx = sx, sy = 16, sz = sz, color = { 1, 1, 1 } }
				)
			end
		end
		local covered, worst = 0, -math.huge
		for _, p in FarTown.plan(boxes, byId, under) do
			if p.name == "Body" then
				local b = nil
				for _, x in boxes do
					if x.lot == p.lot then
						b = x
					end
				end
				assert(b, p.lot)
				local foot = p.y - p.sy / 2
				for _, pt in { { 0, 0 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
					local u = under(b.cx + pt[1] * b.sx / 2, b.cz + pt[2] * b.sz / 2)
					if u then
						covered += 1
						worst = math.max(worst, foot - u)
					end
				end
			end
		end
		print(
			`      {covered} body corners over the underlay; the highest foot {string.format("%.2f", worst)} st over it`
		)
		t.truthy(covered > 200, `{covered} corners over the underlay`)
		t.truthy(worst <= -FarTown.SINK + 0.05, `a foot {worst} over the underlay`)
		local trees, low = 0, -math.huge
		for _, c in FarTown.crowns(TreeArt :: any, under) do
			local u = under(c.x, c.z)
			if u then
				trees += 1
				low = math.max(low, c.trunkBase - u)
			end
			t.truthy(c.trunkTop > c.trunkBase, "a trunk")
		end
		t.truthy(trees > 50, `{trees} town trees over the underlay`)
		t.truthy(low <= -FarTown.SINK + 1e-6, `a trunk's foot {low} over the underlay`)
	end)

	case("woods: a far tree for every woods tree, inside its leaves, its trunk down under the underlay", function()
		local d = Data.default()
		local shapes = d:module("TreeShapes") :: any
		local under = FarHills.sampler(FarHills.underlay(FarHills.carvesOf(SewerLayout.default())))
		local far = FarTown.woods(shapes, d:woods(), under)
		local real, kinds = WoodsArt.trees(d)
		t.eq(#far, #real)
		t.truthy(#far >= 250, `{#far} woods trees`)
		local byName: { [string]: any } = {}
		for _, w in far do
			t.eq(byName[w.tree], nil, `{w.tree} once`)
			byName[w.tree] = w
		end
		local overUnder, parts = 0, 0
		for _, tr in real do
			local w = byName[`Tree_W{tr.index}`]
			t.truthy(w ~= nil, `a far tree for Tree_W{tr.index}`)
			local k = kinds[tr.kind]
			local box = (k.art :: any).leaves
			t.truthy(box ~= nil, `{tr.kind}: its leaves' box compiled`)
			local s = tr.scale
			t.eq(#w.blobs, if k.family == "pine" then 2 else 1, tr.kind)
			parts += 1 + #w.blobs
			-- every blob inside the leaves' box (turned and scaled onto the tree); the box's half width as a radius
			local reach = math.max(box.size[1], box.size[3]) / 2 * s
			local y0 = tr.y + (box.center[2] - box.size[2] / 2) * s
			local y1 = tr.y + (box.center[2] + box.size[2] / 2) * s
			local cx = tr.x + (box.center[1] * math.cos(tr.yaw) + box.center[3] * math.sin(tr.yaw)) * s
			local cz = tr.z + (-box.center[1] * math.sin(tr.yaw) + box.center[3] * math.cos(tr.yaw)) * s
			for _, b in w.blobs do
				t.truthy(b[5] > 2 and b[4] > 2, "a blob has a size")
				t.truthy(
					b[2] - b[5] / 2 >= y0 - 1e-6 and b[2] + b[5] / 2 <= y1 + 1e-6,
					`{w.tree} blob within the leaves' height`
				)
				local off = math.sqrt((b[1] - cx) ^ 2 + (b[3] - cz) ^ 2)
				t.truthy(off + b[4] / 2 <= reach + 1e-6, `{w.tree} blob within the leaves' width`)
			end
			-- the trunk: on the tree's foot, up into the lowest blob, down to the ground or under the underlay
			t.eq(w.tx, tr.x)
			t.eq(w.tz, tr.z)
			local lowest = w.blobs[1]
			t.truthy(w.trunkTop >= lowest[2] - lowest[5] / 2, `{w.tree} trunk reaches its crown`)
			t.truthy(w.trunkBase <= tr.y + 1e-9, `{w.tree} trunk from its foot`)
			local u = under(tr.x, tr.z)
			if u then
				overUnder += 1
				t.truthy(w.trunkBase <= u - FarTown.SINK + 1e-9, `{w.tree} trunk under the underlay`)
			end
		end
		print(`      {#far} woods far trees, {parts} parts; {overUnder} over the underlay`)
		t.truthy(parts <= 3 * #far, "at most three parts a tree")
		t.truthy(overUnder > 100, `{overUnder} woods trees over the underlay`)
	end)
end
