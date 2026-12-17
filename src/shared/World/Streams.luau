--!strict
-- ReplicatedStorage.Shared.World.Streams
-- The little streams off the Willow River (BRIEF_ADDENDUM D54, docs/design/d54_streams_and_water.md): A Willow Mouth
-- (the river's north end to the sea), B Dune Brook (to Cedar Marsh), C Sycamore Run (Cedar Marsh to Sycamore Pond),
-- D Southwood Brook (the river's south end to Fern Pond), the ponds (Weir Pool, Cedar Marsh, Sycamore Pond, Fern
-- Pond), the culverts that keep Marina Road and Chapel Street on top, the stone footings the end walls stand on, and
-- the footbridges and stepping stones people cross by. Authored in data/streams.json (STUDS, world space), compiled
-- by tools/compile (lib/Streams: `build` here) into generated/TerrainExtensions.streams, so World/Height.configure
-- picks it up wherever the D32 ground is configured: one layout for the terrain writer (WorldGen/WorldTerrain,
-- WorldGen/BackdropTerrain), the ground every motor and walker stands on (World/Height.at is the carved bed), the
-- walkers' closed ground (World/Ground.surfaceKind "water"), the props bake (tools/bake/streams) and the specs.
-- The shapes, in plan:
--   * a stream is a polyline of points { x, z, water, half } (half: the water's half width there); its water stands
--     level from one point to the next (a drop at a point is a riffle or a little fall), `depth` under it;
--   * a pond is an ellipse (cx, cz, rx, rz) of level water `depth` deep;
--   * the bed is flat to `depth` under the water up to `depth` inside the edge, then rises 1:1 to the water's edge and
--     on up the bank at BANK a stud until it meets the ground (a cut: it only ever lowers the ground);
--   * a stream with `levee` raises its banks to LEVEE_UP over the water (B's leat along the quay's foot, where the
--     meadow lies lower than the water); never inside any water;
--   * a culvert's rectangle keeps the ground as it is (the road and pavements on top); the stream runs on each side;
--   * a wall's rectangle raises the ground to its `top` (the stone footings closing the river's ends), last of all.
-- Interface: build(doc) -> Compiled (compile time: checks and derived numbers); new(compiled) -> Layout;
--   sample(L, x, z, h) -> (ground, water?) (the ground at (x, z) given the ground without the streams, h, and the
--   water's surface where it stands over that ground); cut(L, x, z, h) -> ground; waterAt(L, x, z, h) -> number?;
--   wet(L, x, z) -> boolean (inside a channel or pond rim, ground aside); deckAt(L, x, z) -> number? (a footbridge's
--   or a stepping-stone line's walking height); materialAt(L, x, z, h, water?) -> string? (bed and bank material);
--   featureAt(L, x, z) -> (kind?, id?); bounds(L) -> rect; polyline helpers: length(points), at(points, s);
--   BANK, LEVEE_UP, LEVEE_RUN, REACH, CELL
-- Pure; studs. No side effects on require.

local Streams = {}

Streams.BANK = 0.8 -- studs the bank rises a stud out from the water's edge
Streams.LEVEE_UP = 0.45 -- a levee's top over the water
Streams.LEVEE_RUN = 3 -- studs of level levee top past the water's edge
Streams.LEVEE_FALL = 0.5 -- and its outer slope, studs down a stud out
Streams.REACH = 14 -- studs past a channel's edge a bank can still cut (5.5 st banks at BANK)
Streams.CELL = 64 -- the lookup grid
Streams.WET_RIM = 1 -- studs past the water's edge a column still counts as wet (the terrain's 4-st columns)

export type Point = { x: number, z: number, water: number, half: number }
export type Stream = {
	id: string,
	name: string,
	from: string,
	to: string,
	depth: number,
	levee: boolean,
	bed: string,
	bank: string,
	sandFrom: number?, -- from this point on, the bed and banks are wet sand (the beach)
	points: { Point },
	length: number,
}
export type Pond = {
	id: string,
	name: string,
	kind: string,
	cx: number,
	cz: number,
	rx: number,
	rz: number,
	water: number,
	depth: number,
	bed: string,
	bank: string,
	levee: boolean,
}
export type Rect = { id: string, x0: number, z0: number, x1: number, z1: number }
export type Culvert = Rect & { stream: string, road: string }
export type Wall = Rect & { top: number }
export type Crossing = {
	id: string,
	stream: string,
	kind: string, -- "bridge" | "stones" | "boardwalk"
	ax: number,
	az: number,
	bx: number,
	bz: number,
	half: number, -- the walking width's half
	ya: number, -- walking height at a and b (a bridge's deck; the stones' tops)
	yb: number,
	water: number, -- the water it crosses
}
export type Compiled = {
	streams: { Stream },
	ponds: { Pond },
	culverts: { Culvert },
	walls: { Wall },
	crossings: { Crossing },
	bounds: { minX: number, maxX: number, minZ: number, maxZ: number },
}

type Seg = { s: Stream, i: number }
export type Layout = {
	c: Compiled,
	cells: { [number]: { any } }, -- grid key -> features (Seg | Pond | Culvert | Wall | Crossing records)
	culverts: { Culvert },
	walls: { Wall },
}

local function key(ix: number, iz: number): number
	return (ix + 4096) * 8192 + (iz + 4096)
end

function Streams.length(points: { Point }): number
	local L = 0
	for i = 2, #points do
		L += math.sqrt((points[i].x - points[i - 1].x) ^ 2 + (points[i].z - points[i - 1].z) ^ 2)
	end
	return L
end

-- the point s studs along a polyline (clamped), and the segment it is on
function Streams.at(points: { Point }, s: number): (number, number, number)
	local acc = 0
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local l = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
		if s <= acc + l or i == #points then
			local t = if l > 0 then math.clamp((s - acc) / l, 0, 1) else 0
			return a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, i - 1
		end
		acc += l
	end
	return points[1].x, points[1].z, 1
end

-- build(doc): the authored file (schema-checked by tools/compile) as the compiled table. `ground(x, z)`: the ground
-- without the streams (a crossing's ends stand on it). Errors name what is wrong.
function Streams.build(doc: any, ground: (number, number) -> number): Compiled
	local out: Compiled = {
		streams = {},
		ponds = {},
		culverts = {},
		walls = {},
		crossings = {},
		bounds = { minX = math.huge, maxX = -math.huge, minZ = math.huge, maxZ = -math.huge },
	}
	local function grow(x0: number, z0: number, x1: number, z1: number)
		local b = out.bounds
		b.minX, b.maxX = math.min(b.minX, x0), math.max(b.maxX, x1)
		b.minZ, b.maxZ = math.min(b.minZ, z0), math.max(b.maxZ, z1)
	end
	local byId: { [string]: Stream } = {}
	for _, s in doc.streams do
		local pts: { Point } = {}
		for _, p in s.points do
			table.insert(pts, { x = p[1], z = p[2], water = p[3], half = (p[4] or s.width) / 2 })
		end
		assert(#pts >= 2, `stream {s.id}: fewer than two points`)
		local st: Stream = {
			id = s.id,
			name = s.name,
			from = s.from,
			to = s.to,
			depth = s.depth,
			levee = s.levee == true,
			bed = s.bed or "Pebble",
			bank = s.bank or "Mud",
			sandFrom = s.sandFrom,
			points = pts,
			length = Streams.length(pts),
		}
		for _, p in pts do
			grow(
				p.x - p.half - Streams.REACH,
				p.z - p.half - Streams.REACH,
				p.x + p.half + Streams.REACH,
				p.z + p.half + Streams.REACH
			)
		end
		assert(byId[st.id] == nil, `stream {st.id} twice`)
		byId[st.id] = st
		table.insert(out.streams, st)
	end
	for _, p in doc.ponds do
		local pond: Pond = {
			id = p.id,
			name = p.name,
			kind = p.kind,
			cx = p.centre[1],
			cz = p.centre[2],
			rx = p.half[1],
			rz = p.half[2],
			water = p.water,
			depth = p.depth,
			bed = p.bed or "Mud",
			bank = p.bank or "Mud",
			levee = p.levee == true,
		}
		grow(
			pond.cx - pond.rx - Streams.REACH,
			pond.cz - pond.rz - Streams.REACH,
			pond.cx + pond.rx + Streams.REACH,
			pond.cz + pond.rz + Streams.REACH
		)
		table.insert(out.ponds, pond)
	end
	for _, c in doc.culverts do
		assert(byId[c.stream], `culvert {c.id}: no stream {c.stream}`)
		table.insert(out.culverts, {
			id = c.id,
			stream = c.stream,
			road = c.road,
			x0 = c.rect[1],
			z0 = c.rect[2],
			x1 = c.rect[3],
			z1 = c.rect[4],
		})
	end
	for _, w in doc.walls do
		table.insert(
			out.walls,
			{ id = w.id, x0 = w.rect[1], z0 = w.rect[2], x1 = w.rect[3], z1 = w.rect[4], top = w.top }
		)
		grow(w.rect[1], w.rect[2], w.rect[3], w.rect[4])
	end
	for _, c in doc.crossings do
		local s = byId[c.stream]
		local ax, az, bx, bz, water
		if c.a and c.b then
			ax, az, bx, bz = c.a[1], c.a[2], c.b[1], c.b[2]
			water = c.water
		else
			-- across the stream at `at`: square to its nearest segment, out to `reach` past its water each side
			assert(s ~= nil, `crossing {c.id}: no stream {c.stream}`)
			local best, bi, bt = math.huge, 1, 0
			for i = 1, #s.points - 1 do
				local p, q = s.points[i], s.points[i + 1]
				local dx, dz = q.x - p.x, q.z - p.z
				local t = math.clamp(((c.at[1] - p.x) * dx + (c.at[2] - p.z) * dz) / (dx * dx + dz * dz), 0, 1)
				local d = (p.x + dx * t - c.at[1]) ^ 2 + (p.z + dz * t - c.at[2]) ^ 2
				if d < best then
					best, bi, bt = d, i, t
				end
			end
			local p, q = s.points[bi], s.points[bi + 1]
			local dx, dz = q.x - p.x, q.z - p.z
			local l = math.sqrt(dx * dx + dz * dz)
			local cx, cz = p.x + dx * bt, p.z + dz * bt
			local half = p.half + (q.half - p.half) * bt + (c.reach or 7)
			ax, az = cx - dz / l * half, cz + dx / l * half
			bx, bz = cx + dz / l * half, cz - dx / l * half
			water = p.water
		end
		local ya, yb
		if c.kind == "stones" then
			ya, yb = water + c.lift, water + c.lift
		elseif c.kind == "boardwalk" then
			-- (a plank walk over the marsh: on the banks at each end, never lower than `lift` over the water)
			ya = math.max(ground(ax, az), water) + c.lift
			yb = math.max(ground(bx, bz), water) + c.lift
		else
			ya = ground(ax, az) + c.lift
			yb = ground(bx, bz) + c.lift
		end
		table.insert(out.crossings, {
			id = c.id,
			stream = c.stream,
			kind = c.kind,
			ax = ax,
			az = az,
			bx = bx,
			bz = bz,
			half = c.width / 2,
			ya = ya,
			yb = yb,
			water = water,
		})
	end
	return out
end

-- (the features each grid cell's ground can be cut, raised or crossed by)
local function index(L: Layout, f: any, x0: number, z0: number, x1: number, z1: number)
	local C = Streams.CELL
	for ix = math.floor(x0 / C), math.floor(x1 / C) do
		for iz = math.floor(z0 / C), math.floor(z1 / C) do
			local k = key(ix, iz)
			local list = L.cells[k]
			if list == nil then
				list = {}
				L.cells[k] = list
			end
			table.insert(list, f)
		end
	end
end

function Streams.new(c: Compiled): Layout
	local L: Layout = { c = c, cells = {}, culverts = c.culverts, walls = c.walls }
	local R = Streams.REACH + Streams.LEVEE_RUN + 4
	for _, s in c.streams do
		for i = 1, #s.points - 1 do
			local a, b = s.points[i], s.points[i + 1]
			local h = math.max(a.half, b.half) + R
			index(
				L,
				{ tag = "seg", s = s, i = i },
				math.min(a.x, b.x) - h,
				math.min(a.z, b.z) - h,
				math.max(a.x, b.x) + h,
				math.max(a.z, b.z) + h
			)
		end
	end
	for _, p in c.ponds do
		index(L, { tag = "pond", p = p }, p.cx - p.rx - R, p.cz - p.rz - R, p.cx + p.rx + R, p.cz + p.rz + R)
	end
	for _, w in c.walls do
		index(L, { tag = "wall", w = w }, w.x0, w.z0, w.x1, w.z1)
	end
	for _, k in c.culverts do
		index(L, { tag = "culvert", k = k }, k.x0, k.z0, k.x1, k.z1)
	end
	for _, x in c.crossings do
		local h = x.half + 1
		index(
			L,
			{ tag = "cross", x = x },
			math.min(x.ax, x.bx) - h,
			math.min(x.az, x.bz) - h,
			math.max(x.ax, x.bx) + h,
			math.max(x.az, x.bz) + h
		)
	end
	return L
end

local function inRect(r: Rect, x: number, z: number): boolean
	return x >= r.x0 and x <= r.x1 and z >= r.z0 and z <= r.z1
end

-- signed distance from a channel's edge (negative inside), its water, depth, and the feature
-- (segment: distance to the centreline less the half width there; the water level of the segment's first point)
-- (and whether (x, z) lies past the segment's downstream end, where the next segment's water takes over: a drop in
-- the water at a point stands square across the stream there, not round the end of the reach above it)
local function segEdge(s: Stream, i: number, x: number, z: number): (number, number, boolean)
	local a, b = s.points[i], s.points[i + 1]
	local dx, dz = b.x - a.x, b.z - a.z
	local ll = dx * dx + dz * dz
	local raw = if ll > 0 then ((x - a.x) * dx + (z - a.z) * dz) / ll else 0
	local t = math.clamp(raw, 0, 1)
	local px, pz = a.x + dx * t, a.z + dz * t
	local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
	-- (before the segment's upstream end, round the bend, the water above the drop stands: its bed is that deep)
	local w = if raw < 0 and i > 1 then s.points[i - 1].water else a.water
	return d - (a.half + (b.half - a.half) * t), w, raw > 1 and i < #s.points - 1
end

local function pondEdge(p: Pond, x: number, z: number): number
	local dx, dz = x - p.cx, z - p.cz
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 1e-6 then
		return -math.min(p.rx, p.rz)
	end
	local c, s = dx / d, dz / d
	local r = 1 / math.sqrt((c / p.rx) ^ 2 + (s / p.rz) ^ 2)
	return d - r
end

-- the bed's profile at `e` studs from the water's edge (negative inside)
local function profile(e: number, water: number, depth: number): number
	if e <= -depth then
		return water - depth
	elseif e <= 0 then
		return water + e
	end
	return water + e * Streams.BANK
end

-- sample(L, x, z, h): the ground with the streams and the water standing over it (nil: dry)
function Streams.sample(L: Layout, x: number, z: number, h: number): (number, number?)
	local C = Streams.CELL
	local list = L.cells[key(math.floor(x / C), math.floor(z / C))]
	if list == nil then
		return h, nil
	end
	for _, f in list do
		if f.tag == "culvert" and inRect(f.k, x, z) then
			return h, nil
		end
	end
	local cut = h
	local water: number? = nil
	local inside = false
	local levee = -math.huge
	for _, f in list do
		local e, w, depth, lev
		local past = false
		if f.tag == "seg" then
			e, w, past = segEdge(f.s, f.i, x, z)
			depth, lev = f.s.depth, f.s.levee
		elseif f.tag == "pond" then
			e = pondEdge(f.p, x, z)
			w, depth, lev = f.p.water, f.p.depth, f.p.levee
		end
		if e and w and depth then
			local bed = profile(e, w, depth)
			if bed < cut then
				cut = bed
			end
			if e <= Streams.WET_RIM and not past then
				if e < 0 then
					inside = true
				end
				if water == nil or w > (water :: number) then
					water = w
				end
			end
			if lev and e >= 0 then
				local top = w + Streams.LEVEE_UP - math.max(0, e - Streams.LEVEE_RUN) * Streams.LEVEE_FALL
				if top > levee then
					levee = top
				end
			end
		end
	end
	if not inside and levee > cut then
		cut = levee
	end
	for _, f in list do
		if f.tag == "wall" and inRect(f.w, x, z) and cut < f.w.top then
			cut = f.w.top
			water = nil
		end
	end
	if water and cut >= water - 0.02 then
		water = nil
	end
	return cut, water
end

function Streams.cut(L: Layout, x: number, z: number, h: number): number
	return (Streams.sample(L, x, z, h))
end

function Streams.waterAt(L: Layout, x: number, z: number, h: number): number?
	local _, w = Streams.sample(L, x, z, h)
	return w
end

-- wet(L, x, z): inside a channel or a pond (the water's edge, not the rim), whatever the ground; culverts are dry
function Streams.wet(L: Layout, x: number, z: number): boolean
	local kind = Streams.featureAt(L, x, z)
	return kind == "stream" or kind == "pond"
end

-- featureAt(L, x, z) -> (kind, id): "culvert", "wall", "stream", "pond" or nil, and the feature's id (inside the water)
function Streams.featureAt(L: Layout, x: number, z: number): (string?, string?)
	local C = Streams.CELL
	local list = L.cells[key(math.floor(x / C), math.floor(z / C))]
	if list == nil then
		return nil, nil
	end
	for _, f in list do
		if f.tag == "culvert" and inRect(f.k, x, z) then
			return "culvert", f.k.id
		elseif f.tag == "wall" and inRect(f.w, x, z) then
			return "wall", f.w.id
		end
	end
	for _, f in list do
		if f.tag == "seg" then
			local e = segEdge(f.s, f.i, x, z)
			if e < 0 then
				return "stream", f.s.id
			end
		elseif f.tag == "pond" then
			if pondEdge(f.p, x, z) < 0 then
				return "pond", f.p.id
			end
		end
	end
	return nil, nil
end

-- near(L, x, z, margin) -> boolean: within `margin` studs of a stream's or pond's water's edge, or in it (a culvert's
-- rectangle is not: its road is on top), whatever the ground (World/WalkWay's closed ground, the banks' edges included)
function Streams.near(L: Layout, x: number, z: number, margin: number): boolean
	local C = Streams.CELL
	local list = L.cells[key(math.floor(x / C), math.floor(z / C))]
	if list == nil then
		return false
	end
	for _, f in list do
		if f.tag == "culvert" and inRect(f.k, x, z) then
			return false
		end
	end
	for _, f in list do
		if f.tag == "seg" then
			if (segEdge(f.s, f.i, x, z)) < margin then
				return true
			end
		elseif f.tag == "pond" then
			if pondEdge(f.p, x, z) < margin then
				return true
			end
		end
	end
	return false
end

-- deckAt(L, x, z): the walking height of a footbridge, a boardwalk or a line of stepping stones over (x, z)
function Streams.deckAt(L: Layout, x: number, z: number): number?
	local C = Streams.CELL
	local list = L.cells[key(math.floor(x / C), math.floor(z / C))]
	if list == nil then
		return nil
	end
	local best: number? = nil
	for _, f in list do
		if f.tag == "cross" then
			local c: Crossing = f.x
			local dx, dz = c.bx - c.ax, c.bz - c.az
			local ll = dx * dx + dz * dz
			local t = ((x - c.ax) * dx + (z - c.az) * dz) / ll
			if t >= 0 and t <= 1 then
				local across = math.abs((x - c.ax) * dz - (z - c.az) * dx) / math.sqrt(ll)
				if across <= c.half then
					local y = c.ya + (c.yb - c.ya) * t
					if best == nil or y > (best :: number) then
						best = y
					end
				end
			end
		end
	end
	return best
end

-- materialAt(L, x, z, h, water): the bed under water (the feature's bed, sand on the beach), its wet banks within
-- 3 studs over the water, nil elsewhere
function Streams.materialAt(L: Layout, x: number, z: number, h: number, water: number?): string?
	local C = Streams.CELL
	local list = L.cells[key(math.floor(x / C), math.floor(z / C))]
	if list == nil then
		return nil
	end
	local best: string? = nil
	local bestE = math.huge
	for _, f in list do
		if f.tag == "culvert" and inRect(f.k, x, z) then
			return nil
		elseif f.tag == "wall" and inRect(f.w, x, z) then
			return "Cobblestone"
		end
	end
	for _, f in list do
		local e, w, bed, bank
		if f.tag == "seg" then
			e, w = segEdge(f.s, f.i, x, z)
			local s: Stream = f.s
			local sandy = s.sandFrom ~= nil and f.i >= (s.sandFrom :: number)
			bed = if sandy then "Sand" else s.bed
			bank = if sandy then "Sand" else s.bank
		elseif f.tag == "pond" then
			e = pondEdge(f.p, x, z)
			w, bed, bank = f.p.water, f.p.bed, f.p.bank
		end
		if e and w and e < bestE then
			if water ~= nil or e < 0 then
				best, bestE = bed, e
			elseif h - w <= 3 and e <= 6 then
				best, bestE = bank, e
			end
		end
	end
	return best
end

-- distance(c, x, z) -> (studs, id): how far (x, z) is from the nearest water's edge of any stream or pond (negative
-- inside), and which (brute force over the compiled table: the specs' clearances)
function Streams.distance(c: Compiled, x: number, z: number): (number, string)
	local best, id = math.huge, ""
	for _, s in c.streams do
		for i = 1, #s.points - 1 do
			local e = segEdge(s, i, x, z)
			if e < best then
				best, id = e, s.id
			end
		end
	end
	for _, p in c.ponds do
		local e = pondEdge(p, x, z)
		if e < best then
			best, id = e, p.id
		end
	end
	return best, id
end

-- boxDistance(c, cx, cz, hw, hd) -> (studs, id): the same from an axis-aligned box (centre, half sizes), sampled round
-- its edge every 4 studs and its corners (0 or less: the box reaches the water)
function Streams.boxDistance(c: Compiled, cx: number, cz: number, hw: number, hd: number): (number, string)
	local best, id = math.huge, ""
	local function try(x: number, z: number)
		local d, i = Streams.distance(c, x, z)
		if d < best then
			best, id = d, i
		end
	end
	local nx, nz = math.max(1, math.ceil(2 * hw / 4)), math.max(1, math.ceil(2 * hd / 4))
	for k = 0, nx do
		local x = cx - hw + 2 * hw * k / nx
		try(x, cz - hd)
		try(x, cz + hd)
	end
	for k = 0, nz do
		local z = cz - hd + 2 * hd * k / nz
		try(cx - hw, z)
		try(cx + hw, z)
	end
	try(cx, cz)
	return best, id
end

-- culvertMouths(c) -> { Mouth }: where each stream goes into its culvert and comes out (the rectangle's edge along the
-- stream), the face's outward direction (upstream at the inlet, downstream at the outlet), the water's half width and
-- level there and the stream's depth (tools/bake/streams stands a headwall on each; World/WalkWay boxes it)
export type Mouth = {
	culvert: string,
	k: number,
	x: number,
	z: number,
	fx: number,
	fz: number,
	half: number,
	water: number,
	depth: number,
}
Streams.HEADWALL = 1.2 -- the headwall's thickness, standing just inside the culvert's rectangle
function Streams.culvertMouths(c: Compiled): { Mouth }
	local out: { Mouth } = {}
	for _, k in c.culverts do
		for _, s in c.streams do
			if s.id ~= k.stream then
				continue
			end
			local inside, n, d = false, 0, 0
			while d <= s.length do
				local x, z, i = Streams.at(s.points, d)
				local now = x >= k.x0 and x <= k.x1 and z >= k.z0 and z <= k.z1
				if now ~= inside then
					n += 1
					local p, q = s.points[i], s.points[i + 1]
					local dx, dz = q.x - p.x, q.z - p.z
					local l = math.sqrt(dx * dx + dz * dz)
					local ux, uz = dx / l, dz / l
					table.insert(out, {
						culvert = k.id,
						k = n,
						x = x,
						z = z,
						fx = if now then -ux else ux,
						fz = if now then -uz else uz,
						half = p.half,
						water = p.water,
						depth = s.depth,
					})
					inside = now
				end
				d += 0.5
			end
		end
	end
	return out
end

function Streams.bounds(L: Layout): { minX: number, maxX: number, minZ: number, maxZ: number }
	return L.c.bounds
end

return Streams
