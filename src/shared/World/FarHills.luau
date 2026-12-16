--!strict
-- ReplicatedStorage.Shared.World.FarHills
-- The far distance seen from the hot air balloon (BRIEF_ADDENDUM D48 amendment, owner: "full distance will need to
-- be rendered carefully, including sunsets and sunrises, etc, rolling hills distances, not drawn yet"). Pure
-- numbers, shared by tools/bake/backdrop.luau (which draws them as WedgePart triangles), the specs and the review.
--   Hills     rolling country from the land mesh's outer edge (World/Backdrop.mesh) out to the horizon on the three
--             land sides: rings round the mesh rectangle (rounded at the corners), alternately a row of hill crests
--             and a valley, each crest row higher than the last, the last one (RIM) a range of blue far hills taller
--             than any eye in the balloon's cruise band (RIM_MIN), so no line of sight from the air runs past the land
--             to the end of the world. Ring 0 is the mesh's own boundary nodes (same positions and heights), and the
--             rings are joined by a zipper triangulation, so the hills meet the land mesh and each other with no gap
--             and no T-junction. Near the coast the rows fall to a beach under the ocean plane; the rim runs into
--             the sea as a headland.
--   Underlay  a coarse sheet under the town's terrain (the land mesh's undrawn cells): every node ENOUGH st under
--             the lowest ground round it and under every carve passed in (the storm drains), so it never shows
--             while the terrain is there; it fills the ground in when a client has not streamed the terrain in
--             (StreamingTargetRadius 1,024 st; the balloon sees 2-20 km of it).
--   OCEAN     the ocean plane's extent: far enough that the sea reaches the horizon from 300 st up.
-- Needs World/Height configured (as World/Backdrop does). Builds lazily; caches against Backdrop.mesh().
-- Interface: RINGS, RIM_MIN, OCEAN, ENOUGH; coastShift(k, side) -> studs; rings() -> { Ring }; mesh() -> Mesh; heightAt(x, z) -> number?;
--   landAt(x, z) -> number (the land mesh inside its grid, the hills beyond, the sea floor past both);
--   inMesh(x, z) -> boolean; underlay(carves?) -> Mesh; carvesOf(layout?) -> { Carve } (World/SewerLayout's
--   carveBoxes as underlay takes them: the bake's and the client's underlay are the same sheet);
--   sampler(mesh) -> (x, z) -> number? (the height of a mesh's surface, nil off it: Shared/World/FarTown stands the
--   far houses and trees down to the underlay with it); wedgeFits(a, b, c, limit) -> boolean (a triangle drawn as
--   the bake's two WedgeParts stays within `limit` st on every axis)
-- No side effects on require.

local Backdrop = require("./Backdrop")

local FarHills = {}

export type Node = { x: number, z: number, y: number, u: number }
export type Ring = { offset: number, nodes: { Node } }
export type Tri = { a: number, b: number, c: number, band: number }
export type Mesh = { verts: { Node }, tris: { Tri } }

-- offset beyond the land mesh's rectangle, crest amplitude over the trend, node spacing along the ring, crest?
FarHills.RINGS = table.freeze({
	table.freeze({ offset = 1300, amp = 80, step = 1400, crest = true }), -- the upland behind the foothills
	table.freeze({ offset = 2800, amp = 18, step = 1600, crest = false }),
	table.freeze({ offset = 4300, amp = 160, step = 1800, crest = true }),
	table.freeze({ offset = 6100, amp = 26, step = 2000, crest = false }),
	table.freeze({ offset = 8100, amp = 260, step = 2200, crest = true }),
	table.freeze({ offset = 10500, amp = 40, step = 2400, crest = false }),
	table.freeze({ offset = 13500, amp = 520, step = 2400, crest = true }), -- the rim
})
FarHills.RIM_MIN = 430 -- studs: the rim's lowest crest (an eye at 300 st sees it above the horizon)
FarHills.ENOUGH = 12 -- studs: the underlay under the lowest ground round each node
FarHills.CARVE_CLEAR = 6 -- studs: and under the floor of any carve near it
FarHills.COAST_Z = table.freeze({ 1440, 1520, 1760 }) -- the coastal rows (the land mesh's own)
-- the ocean plane (Persistent tiles at Backdrop.OCEAN_Y): 30 km from every eye over the town to its far edge
-- (and, beyond the land mesh's x range, from SIDE_FROM_Z: under the far coast's bays)
FarHills.OCEAN = table.freeze({ minX = -32800, maxX = 35200, maxZ = 31600, sideFromZ = 1000 })

type Cache = { key: any, rings: { Ring }, mesh: Mesh, buckets: { [number]: { number } } }
local cache: Cache? = nil

local function smooth01(t: number): number
	return Backdrop.smooth01(t)
end

local function trend(offset: number): number
	return 34 + 0.0055 * offset
end

-- slow wave along a ring (arc length s, ring index k): 0..1
local function along(s: number, k: number): number
	return 0.5 + 0.3 * math.sin(s / 2300 + k * 1.7) + 0.2 * math.sin(s / 970 + k * 0.6 + 0.4)
end

-- The far coast wanders (bays and points) ring to ring: the shoreline of ring k on the west (side -1) or east (+1)
-- side lies this far north of World/Backdrop.shoreZ. Ring 0 is the land mesh's own coast.
function FarHills.coastShift(k: number, side: number): number
	if k <= 0 then
		return 0
	end
	return math.floor(300 * math.sin(k * 2.3 + (if side < 0 then 0.4 else 1.9)) + 0.5)
end

local function ringHeight(k: number, x: number, z: number, s: number, w: number): number
	local r = FarHills.RINGS[k]
	local n = along(s, k)
	local base = trend(r.offset)
	local isRim = k == #FarHills.RINGS
	local h = if r.crest then base + r.amp * (0.55 + 0.45 * n) else base + r.amp * n
	if isRim then
		h = math.max(h, FarHills.RIM_MIN + 40 * n)
		-- the rim runs into the sea as a headland: full height to the beach row, a cliff under the water
		if z > 1700 + w then
			return Backdrop.SEA_Y - 16
		elseif z > 1480 + w then
			return h * 0.45
		end
		return h
	end
	-- the rows settle to a beach toward the coast (the land mesh's coastal rows have the same shape)
	local inland = smooth01((1440 + w - z) / 1600)
	h = trend(0) + (h - trend(0)) * inland
	local t = z - (Backdrop.shoreZ(x) + w)
	local m = smooth01((t + 110) / 110)
	if m > 0 then
		h += (Backdrop.coastProfile(t) - 3 - h) * m
	end
	return h
end

local function meshRect(): (number, number, number, number, Backdrop.Mesh)
	local m = Backdrop.mesh()
	return m.xs[1], m.xs[#m.xs], m.zs[1], m.zs[#m.zs], m
end

-- Ring 0: the land mesh's outer boundary nodes, coast (west) round to coast (east).
local function ring0(): Ring
	local mx0, mx1, mz0, zTop, m = meshRect()
	local nodes: { Node } = {}
	local nx, nz = #m.xs, #m.zs
	for k = nz, 2, -1 do
		table.insert(nodes, { x = mx0, z = m.zs[k], y = m.h[1][k], u = (zTop - m.zs[k]) / (zTop - mz0) })
	end
	table.insert(nodes, { x = mx0, z = mz0, y = m.h[1][1], u = 1.25 })
	for i = 2, nx - 1 do
		table.insert(nodes, { x = m.xs[i], z = mz0, y = m.h[i][1], u = 1.5 + (m.xs[i] - mx0) / (mx1 - mx0) })
	end
	table.insert(nodes, { x = mx1, z = mz0, y = m.h[nx][1], u = 2.75 })
	for k = 2, nz do
		table.insert(nodes, { x = mx1, z = m.zs[k], y = m.h[nx][k], u = 3 + (m.zs[k] - mz0) / (zTop - mz0) })
	end
	return { offset = 0, nodes = nodes }
end

local function ringK(k: number): Ring
	local mx0, mx1, mz0, zTop = meshRect()
	local r = FarHills.RINGS[k]
	local o, step = r.offset, r.step
	local nodes: { Node } = {}
	local s = 0 -- arc length so far (for the wave along the ring)
	local px: number?, pz: number? = nil, nil
	local w = 0
	local function add(x: number, z: number, u: number)
		if px then
			s += math.sqrt((x - (px :: number)) ^ 2 + (z - (pz :: number)) ^ 2)
		end
		px, pz = x, z
		table.insert(nodes, { x = x, z = z, y = ringHeight(k, x, z, s, w), u = u })
	end
	-- the side rows from the coast down to the corner: the coastal rows (moved by the ring's coast shift), then
	-- even steps
	local function sideZs(shift: number): { number }
		local zs = { 1760 + shift, 1520 + shift, 1440 + shift }
		local from = 1440 + shift
		local n = math.max(1, math.ceil((from - mz0) / step))
		for j = 1, n do
			table.insert(zs, from - (from - mz0) * j / n)
		end
		return zs
	end
	w = FarHills.coastShift(k, -1)
	for _, z in sideZs(w) do
		add(mx0 - o, z, (zTop - z) / (zTop - mz0))
	end
	local arc = o * math.pi / 2
	local na = math.max(1, math.ceil(arc / step))
	for j = 1, na - 1 do
		local th = math.pi + (math.pi / 2) * j / na
		add(mx0 + o * math.cos(th), mz0 + o * math.sin(th), 1 + 0.5 * j / na)
	end
	local ns = math.max(1, math.ceil((mx1 - mx0) / step))
	for j = 0, ns do
		local x = mx0 + (mx1 - mx0) * j / ns
		add(x, mz0 - o, 1.5 + j / ns)
	end
	for j = 1, na - 1 do
		local th = 1.5 * math.pi + (math.pi / 2) * j / na
		add(mx1 + o * math.cos(th), mz0 + o * math.sin(th), 2.5 + 0.5 * j / na)
	end
	w = FarHills.coastShift(k, 1)
	local east = sideZs(w)
	for j = #east, 1, -1 do
		local z = east[j]
		add(mx1 + o, z, 3 + (z - mz0) / (zTop - mz0))
	end
	return { offset = o, nodes = nodes }
end

local BUCKET = 2000

local function build(): Cache
	local m = Backdrop.mesh()
	local c = cache
	if c and c.key == m then
		return c
	end
	local rings = { ring0() }
	for k = 1, #FarHills.RINGS do
		table.insert(rings, ringK(k))
	end
	local verts: { Node } = {}
	local tris: { Tri } = {}
	local base: { number } = {}
	for k, r in rings do
		base[k] = #verts
		for _, n in r.nodes do
			table.insert(verts, n)
		end
	end
	-- zipper between consecutive rings, advancing along u
	for k = 1, #rings - 1 do
		local A, B = rings[k].nodes, rings[k + 1].nodes
		local ia, ib = 1, 1
		while ia < #A or ib < #B do
			local advanceA
			if ia >= #A then
				advanceA = false
			elseif ib >= #B then
				advanceA = true
			else
				advanceA = A[ia + 1].u <= B[ib + 1].u
			end
			if advanceA then
				table.insert(tris, { a = base[k] + ia, b = base[k + 1] + ib, c = base[k] + ia + 1, band = k - 1 })
				ia += 1
			else
				table.insert(tris, { a = base[k] + ia, b = base[k + 1] + ib, c = base[k + 1] + ib + 1, band = k - 1 })
				ib += 1
			end
		end
	end
	local buckets: { [number]: { number } } = {}
	for ti, t in tris do
		local a, b, cc = verts[t.a], verts[t.b], verts[t.c]
		local i0 = math.floor(math.min(a.x, b.x, cc.x) / BUCKET)
		local i1 = math.floor(math.max(a.x, b.x, cc.x) / BUCKET)
		local k0 = math.floor(math.min(a.z, b.z, cc.z) / BUCKET)
		local k1 = math.floor(math.max(a.z, b.z, cc.z) / BUCKET)
		for i = i0, i1 do
			for kk = k0, k1 do
				local key = i * 100000 + kk
				local list = buckets[key]
				if not list then
					list = {}
					buckets[key] = list
				end
				table.insert(list, ti)
			end
		end
	end
	local out: Cache = { key = m, rings = rings, mesh = { verts = verts, tris = tris }, buckets = buckets }
	cache = out
	return out
end

function FarHills.rings(): { Ring }
	return build().rings
end

function FarHills.mesh(): Mesh
	return build().mesh
end

function FarHills.inMesh(x: number, z: number): boolean
	local mx0, mx1, mz0, zTop = meshRect()
	return x >= mx0 and x <= mx1 and z >= mz0 and z <= zTop
end

-- Height of the hills' triangulated surface at (x, z), nil off it.
function FarHills.heightAt(x: number, z: number): number?
	local c = build()
	local list = c.buckets[math.floor(x / BUCKET) * 100000 + math.floor(z / BUCKET)]
	if not list then
		return nil
	end
	local v = c.mesh.verts
	for _, ti in list do
		local t = c.mesh.tris[ti]
		local a, b, cc = v[t.a], v[t.b], v[t.c]
		local det = (b.z - cc.z) * (a.x - cc.x) + (cc.x - b.x) * (a.z - cc.z)
		if math.abs(det) > 1e-9 then
			local l1 = ((b.z - cc.z) * (x - cc.x) + (cc.x - b.x) * (z - cc.z)) / det
			local l2 = ((cc.z - a.z) * (x - cc.x) + (a.x - cc.x) * (z - cc.z)) / det
			local l3 = 1 - l1 - l2
			if l1 >= -1e-7 and l2 >= -1e-7 and l3 >= -1e-7 then
				return l1 * a.y + l2 * b.y + l3 * cc.y
			end
		end
	end
	return nil
end

-- The drawn land at (x, z): the land mesh inside its grid, the hills beyond, else the sea floor.
function FarHills.landAt(x: number, z: number): number
	if FarHills.inMesh(x, z) then
		return Backdrop.meshHeight(x, z)
	end
	return FarHills.heightAt(x, z) or (Backdrop.SEA_Y - 16)
end

-- Would the bake's two WedgeParts for triangle (a, b, c) stay within `limit` st on every axis? (The bake's triangle():
-- the longest edge is the wedges' depth split at the foot of the opposite corner's altitude.)
function FarHills.wedgeFits(a: Vector3, b: Vector3, c: Vector3, limit: number): boolean
	local ab, ac, bc = (b - a).Magnitude, (c - a).Magnitude, (c - b).Magnitude
	-- name the longest edge p-q and the far corner r
	local p, q, r = b, c, a
	if ab >= ac and ab >= bc then
		p, q, r = a, b, c
	elseif ac >= ab and ac >= bc then
		p, q, r = a, c, b
	end
	local pq = q - p
	local len = pq.Magnitude
	if len < 1e-6 then
		return true
	end
	local dir = pq / len
	local d1 = (r - p):Dot(dir)
	local foot = p + dir * d1
	local height = (r - foot).Magnitude
	return height <= limit and d1 <= limit and len - d1 <= limit
end

export type Carve = { x0: number, x1: number, y0: number, z0: number, z1: number }

-- The sheet under the town's terrain: the land mesh's undrawn cells (inside the clamp grown by MESH_INSET, coast
-- rows included). Nodes on the drawn cells' edge keep the mesh's own heights (no seam with the land mesh); every
-- other node is ENOUGH under the lowest ground (World/Backdrop.groundAt, which is World/Height inside the clamp)
-- within one cell of it and CARVE_CLEAR under the floor of every carve there.
function FarHills.underlay(carves: { Carve }?): Mesh
	local m = Backdrop.mesh()
	local list: { Carve } = carves or {}
	local verts: { Node } = {}
	local index: { [number]: number } = {}
	local tris: { Tri } = {}
	local nx, nz = #m.xs, #m.zs
	local function drawnAround(i: number, k: number): boolean
		for di = -1, 0 do
			for dk = -1, 0 do
				local ci, ck = i + di, k + dk
				if ci >= 1 and ci < nx and ck >= 1 and ck < nz and m.drawn(ci, ck) then
					return true
				end
			end
		end
		return false
	end
	local function node(i: number, k: number): number
		local key = i * 1000 + k
		local found = index[key]
		if found then
			return found
		end
		local x, z = m.xs[i], m.zs[k]
		local y
		if drawnAround(i, k) then
			y = m.h[i][k]
		else
			local xa, xb = m.xs[math.max(1, i - 1)], m.xs[math.min(nx, i + 1)]
			local za, zb = m.zs[math.max(1, k - 1)], m.zs[math.min(nz, k + 1)]
			local lo = math.huge
			local sx = math.max(1, math.ceil((xb - xa) / 40))
			local sz = math.max(1, math.ceil((zb - za) / 40))
			for a = 0, sx do
				for b = 0, sz do
					lo = math.min(lo, Backdrop.groundAt(xa + (xb - xa) * a / sx, za + (zb - za) * b / sz))
				end
			end
			y = lo - FarHills.ENOUGH
			for _, cv in list do
				if cv.x1 >= xa and cv.x0 <= xb and cv.z1 >= za and cv.z0 <= zb then
					y = math.min(y, cv.y0 - FarHills.CARVE_CLEAR)
				end
			end
		end
		table.insert(verts, { x = x, z = z, y = y, u = 0 })
		index[key] = #verts
		return #verts
	end
	for i = 1, nx - 1 do
		for k = 1, nz - 1 do
			if not m.drawn(i, k) then
				local a, b, c, d = node(i, k), node(i + 1, k), node(i + 1, k + 1), node(i, k + 1)
				if m.diag(i, k) then
					table.insert(tris, { a = a, b = b, c = c, band = 0 })
					table.insert(tris, { a = a, b = c, c = d, band = 0 })
				else
					table.insert(tris, { a = a, b = b, c = d, band = 0 })
					table.insert(tris, { a = b, b = c, c = d, band = 0 })
				end
			end
		end
	end
	return { verts = verts, tris = tris }
end

-- The storm drains' carves (a World/SewerLayout's carveBoxes) as underlay takes them; none without a layout.
function FarHills.carvesOf(layout: any?): { Carve }
	local out: { Carve } = {}
	if layout then
		for _, b in layout.carveBoxes() do
			table.insert(out, { x0 = b.x0, x1 = b.x1, y0 = b.y0, z0 = b.z0, z1 = b.z1 })
		end
	end
	return out
end

-- The height of a mesh's triangle surface at (x, z), nil where no triangle covers it (each triangle's plane through
-- its three corners, as the bake draws it). Triangles are kept in SAMPLE_BUCKET-stud columns for the lookup.
local SAMPLE_BUCKET = 400
type SampleTri = {
	ax: number,
	az: number,
	ay: number,
	bx: number,
	bz: number,
	by: number,
	cx: number,
	cz: number,
	cy: number,
	den: number,
}
function FarHills.sampler(mesh: Mesh): (number, number) -> number?
	local cols: { [number]: { SampleTri } } = {}
	local function key(i: number, k: number): number
		return i * 100003 + k
	end
	for _, t in mesh.tris do
		local a, b, c = mesh.verts[t.a], mesh.verts[t.b], mesh.verts[t.c]
		local den = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if math.abs(den) > 1e-9 then
			local rec: SampleTri =
				{ ax = a.x, az = a.z, ay = a.y, bx = b.x, bz = b.z, by = b.y, cx = c.x, cz = c.z, cy = c.y, den = den }
			local i0 = math.floor(math.min(a.x, b.x, c.x) / SAMPLE_BUCKET)
			local i1 = math.floor(math.max(a.x, b.x, c.x) / SAMPLE_BUCKET)
			local k0 = math.floor(math.min(a.z, b.z, c.z) / SAMPLE_BUCKET)
			local k1 = math.floor(math.max(a.z, b.z, c.z) / SAMPLE_BUCKET)
			for i = i0, i1 do
				for k = k0, k1 do
					local list = cols[key(i, k)]
					if list == nil then
						list = {}
						cols[key(i, k)] = list
					end
					table.insert(list, rec)
				end
			end
		end
	end
	return function(x: number, z: number): number?
		local list = cols[key(math.floor(x / SAMPLE_BUCKET), math.floor(z / SAMPLE_BUCKET))]
		if list == nil then
			return nil
		end
		for _, r in list do
			local l1 = ((r.bz - r.cz) * (x - r.cx) + (r.cx - r.bx) * (z - r.cz)) / r.den
			local l2 = ((r.cz - r.az) * (x - r.cx) + (r.ax - r.cx) * (z - r.cz)) / r.den
			local l3 = 1 - l1 - l2
			if l1 >= -1e-9 and l2 >= -1e-9 and l3 >= -1e-9 then
				return l1 * r.ay + l2 * r.by + l3 * r.cy
			end
		end
		return nil
	end
end

return FarHills
