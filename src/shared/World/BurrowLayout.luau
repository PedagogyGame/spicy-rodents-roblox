--!strict
-- ReplicatedStorage.Shared.World.BurrowLayout
-- The gopher burrows (BRIEF_ADDENDUM D53: "make the underground tunnels and rooms of all styles and variieties around
-- the map and big enough for the squirrels and for the players view ... squirrels can traverse them"). A few networks
-- around the map, each one space of enclosed runs on the landed contract (Shared/Routes/Enclosure, kind "tunnel",
-- as the storm drains are: Shared/World/SewerLayout); nothing here is a mechanic of its own. data/burrows.json is
-- authored: each network a tree of the owner's pieces (docs/reference/sea_shack/burrows_v2), every piece joined to
-- its parent socket to socket as his CONNECTION_GUIDE says; tools/compile (lib/Burrows) calls BurrowLayout.build on it
-- with the pieces' geometry (data/art/burrow_modules.json: tools/blender/burrows) and writes generated/Burrows.luau;
-- Shared/Data appends its route records to the Registry; everything else reads this module.
-- Pure: no engine calls. Studs, world space, y up. No side effects on require.
--
-- THE INTERFACE
--   BurrowLayout.build(doc, modules, opts?) -> Compiled   the compiler only (opts.ground(x, z): the ground's height)
--   BurrowLayout.check(compiled, modules, ground) -> { string }   what must hold of a compiled layout (the compile's
--                                invariants and the specs): sockets, reachability, clearance, depth, mouths on the ground
--   BurrowLayout.new(compiled) -> Layout        a layout over a compiled table (generated/Burrows.luau)
--   BurrowLayout.default() -> Layout?           over Shared/Data's "Burrows" module (nil when not compiled)
--   BurrowLayout.C                              the fixed numbers below
-- Layout (world studs):
--   networks, pieces, mouths, routes, carves, humps, lining   the compiled lists (read-only)
--   network(id) -> Network?; mouth(id) -> Mouth?; mouthsOf(net) -> { Mouth }
--   nearestMouth(x, z, maxDist?, net?) -> (Mouth?, number)   level distance to the mouth point
--   spaceOf(routeId) -> string?   "burrow.<network>" for a burrow route, nil for any other
--   contains(x, y, z) -> string?  the space whose hollow holds the point (a tunnel's bore, a room, an entrance's
--                                 passage): the server's "underground" test, the client's "inside" test
--   carveBoxes() -> { OBox }      the terrain to clear at boot (oriented boxes: FillBlock Air), after `humps`
--   humpBoxes() -> { OBox }       the earth laid over a ramp where it comes up out of the ground behind a mound
--                                 (FillBlock Ground, before the carve), so no tube shows above the grass
--   pathIn(mouthId) -> { {x, y, z} }   the way from a mouth point to its network's nest (the gophers' run home)
--   pieceAt(x, y, z) -> Piece?    the piece whose hollow holds the point
--
-- WHAT THE COMPILED TABLE HOLDS
--   networks   id, name, site (lawn, park, roots, pebbles, dunes), space ("burrow.<id>"), floorY (the level the deep
--              pieces lie on), gophers (how many live there), nest {x, y, z} (the home room's bed: CozyNest, else the
--              Pantry), homePiece, mouths (ids), routes (ids), centre {x, z}, radius (level, every piece inside)
--   pieces     id ("<net>.<piece>"), net, module, kind (Tunnel, Ramp, Headquarters, Entrance), frame {x, y, z, yaw}
--              (the module's floor centre; yaw radians about +Y as CFrame.Angles(0, yaw, 0)), drop (a ramp's fall
--              toward its local +Z), size and centre of its mesh bounds (local), lines (its route lines, world)
--   mouths     id ("<net>.<piece>"), net, piece, module, the mouth point x, y (the floor), z, out {x, z} (level, unit),
--              route, t, name, door {x, y, z} (in front of the mound, on the ground), spots { {x, y, z} } (where a
--              gopher idles, chatters and digs by day, on the ground in front of the mouth)
--   routes     Registry route records (BurrowLayout.C.idBase ...): kind "tunnel", origin "burrow", speedMult 1 (the
--              squirrel's own pace), flags autoGrabExcluded, an `enclosure` record: id = the network's space, a
--              "ground" mouth at each entrance end (walk in, run out onto the grass), end links and forks at each
--              Y junction (from the stem the left branch is straight on and the right one a fork, picked anywhere
--              along the run; from a branch the stem is straight on and the other branch a fork), a room's far end
--              a dead end (S turns back), width and height of the bore (C.width, C.height)
--   carves     oriented boxes {cf = {x, y, z, yaw, pitch, roll}, size = {x, y, z}, piece}: each piece's hollow and
--              C.carveMargin (a room one box, a bore boxes C.carveStep long along its lines)
--   humps      oriented boxes the same, the earth over ramps that come up out of the ground (stepped layers)
--   lining     per piece the collision and camera parts the bake makes: { piece, parts = { {cf, size, role} } }
--              (role floor, wall, roof): the camera's walls (Client/Camera/CameraRig rays stop on them), invisible on
--              the client once the owner's art is drawn (Client/World/BurrowArt), the fallback look until then
--   paths      [mouth id] = the polyline from the mouth point in to the nest
--
-- NOTES
--   * Scale: data/burrows.json `scale` (3 studs a metre of the owner's kit). Every bore is 4.6 wide at mid height and
--     4.4 high inside (the export's clearance survey); the squirrel is 1.6 x 1.7 (Enclosure.BODY) and the tunnel
--     camera sits 3.2 behind and 0.55 over its head, kept 0.2 under the roof (Client/Camera/CameraRig.tunnelPoint):
--     the eye at about 1.6-2.4 over the floor, inside the bore with room to turn round (a 3.2 square).
--   * Depth: a network's deep pieces lie on its floorY; each entrance comes down to it through sloped straights
--     (Ramp30-45: the owner's Straight sheared, 3 to 4.5 studs over its 9). The first ramp behind a mound is
--     shallow: the earth humps cover its back.
--   * A piece joins its parent socket to socket ("on": [parent, socket], "socket": its own; 1-based): its socket on
--     the parent's, facing it. Every socket of every piece is joined (check).

local Curve = require("../Routes/Curve")

local BurrowLayout = {}

BurrowLayout.C = {
	idBase = 9601, -- the first route id (data/burrows.json routeIds says the range)
	width = 3.4, -- the section the enclosure gives the body (studs): within the bore's 4.6 with room to turn
	height = 3.6, -- headroom (the bore is 4.4 high inside)
	reach = 2.4, -- a mouth's reach and rise (the mound's floor sits on the grass within C.mouthLevel)
	rise = 1.6,
	mouthLevel = 0.9, -- the ground at a mouth point within this of its floor
	moundFloat = 1.6, -- the ground under a mound's skirt within this below its floor (and C.moundBury above)
	moundBury = 2.4,
	cover = 2.0, -- earth over every deep piece's outer top
	boreHalf = 2.33, -- the bore's half width inside
	boreTop = 4.45, -- its roof inside
	carveMargin = 1.0, -- carve this far beyond the bore (the terrain's voxels round off)
	carveStep = 3.0, -- carve and lining boxes along a line at most this long
	-- the lining (studs from a bore's line, or a room's origin): floor, wall and roof thickness; a bore's arch (the owner's
	-- is 4.7 wide at the floor, 4.3 at 2 studs up and 1.5 at 4.3: low walls at `wall` up to `low`, a panel leaning in
	-- from {panel[1], panel[2]} to {panel[3], panel[4]}, a roof `roofHalf` each side at `roof`); a room's octagon of walls
	-- `room` from its origin (the domes are 4.1 to 6 round at 2 studs up), its roof at `roomRoof`
	lining = {
		floor = 0.8,
		wall = 0.6,
		roof = 0.6,
		arch = { floorHalf = 2.6, wall = 2.35, low = 1.8, panel = { 2.3, 1.8, 1.25, 4.0 }, roof = 4.3, roofHalf = 1.4 },
		room = 4.0,
		roomRoof = 4.6,
	},
	liningStep = 9.5, -- a lining run at most this long
	bendMerge = 0.25, -- and off its chord at most this much
	sample = 1.5, -- route control points at most this far apart (the curve stays on the line)
	doorOut = 5.2, -- the door: this far out of the mouth point (in front of the mound's skirt)
	spots = { { 8.5, 0 }, { 7.5, -3.5 }, { 7.5, 3.5 }, { 11, 1.5 } }, -- {out, side} from the mouth point
	hollowPad = 0.3, -- contains(): this beyond the bore
	overlapSlack = 0.8, -- two pieces' bounds may meet this far inside each other (their skirts and rounded shells)
}

local C = BurrowLayout.C

export type Vec3 = Curve.Vec3
export type OBox = { cf: { number }, size: { number }, piece: string } -- cf {x, y, z, yaw, pitch, roll}
export type Piece = {
	id: string,
	net: string,
	module: string,
	kind: string,
	frame: { number },
	drop: number,
	centre: { number },
	size: { number },
	lines: { { { number } } },
}
export type Mouth = {
	id: string,
	net: string,
	piece: string,
	module: string,
	name: string,
	x: number,
	y: number,
	z: number,
	out: { x: number, z: number },
	route: number,
	t: number,
	door: { number },
	spots: { { number } },
}
export type Network = {
	id: string,
	name: string,
	site: string,
	space: string,
	floorY: number,
	gophers: number,
	nest: { number },
	homePiece: string,
	mouths: { string },
	routes: { number },
	centre: { number },
	radius: number,
}
export type Lining = { piece: string, parts: { { cf: { number }, size: { number }, role: string } } }
export type Compiled = {
	scale: number,
	networks: { Network },
	pieces: { Piece },
	mouths: { Mouth },
	routes: { any },
	carves: { OBox },
	humps: { OBox },
	lining: { Lining },
	paths: { [string]: { { number } } },
}
export type Layout = {
	data: Compiled,
	networks: { Network },
	pieces: { Piece },
	mouths: { Mouth },
	routes: { any },
	carves: { OBox },
	humps: { OBox },
	lining: { Lining },
	network: (id: string) -> Network?,
	mouth: (id: string) -> Mouth?,
	mouthsOf: (net: string) -> { Mouth },
	nearestMouth: (x: number, z: number, maxDist: number?, net: string?) -> (Mouth?, number),
	spaceOf: (routeId: number) -> string?,
	contains: (x: number, y: number, z: number) -> string?,
	pieceAt: (x: number, y: number, z: number) -> Piece?,
	carveBoxes: () -> { OBox },
	humpBoxes: () -> { OBox },
	pathIn: (mouthId: string) -> { { number } },
}

local function r4(n: number): number
	return math.floor(n * 1e4 + 0.5) / 1e4 + 0
end

-- the world point of a module-local point in a frame {x, y, z, yaw}
local function toWorld(f: { number }, lx: number, ly: number, lz: number): (number, number, number)
	local c, s = math.cos(f[4]), math.sin(f[4])
	return f[1] + lx * c + lz * s, f[2] + ly, f[3] - lx * s + lz * c
end

-- the module-local point of a world point
local function toLocal(f: { number }, x: number, y: number, z: number): (number, number, number)
	local c, s = math.cos(f[4]), math.sin(f[4])
	local dx, dz = x - f[1], z - f[3]
	return dx * c - dz * s, y - f[2], dx * s + dz * c
end

local function rotDir(yaw: number, x: number, z: number): (number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	return x * c + z * s, -x * s + z * c
end

-- heading of a level direction: the yaw that turns +Z onto it
local function heading(x: number, z: number): number
	return math.atan2(x, z)
end

local function dist3(a: { number }, b: { number }): number
	return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

-- a polyline with no point closer than 0.05 to the last, and none farther than `step` from the next
local function resample(pts: { { number } }, step: number): { { number } }
	local out: { { number } } = {}
	for _, p in pts do
		local last = out[#out]
		if last == nil then
			table.insert(out, { p[1], p[2], p[3] })
		elseif dist3(last, p) > 0.05 then
			local d = dist3(last, p)
			local n = math.ceil(d / step)
			local ax, ay, az = last[1], last[2], last[3]
			for i = 1, n do
				local u = i / n
				table.insert(out, { ax + (p[1] - ax) * u, ay + (p[2] - ay) * u, az + (p[3] - az) * u })
			end
		end
	end
	return out
end

-- the module's kind from its category in data/art/burrow_modules.json
local function kindOf(m: any): string
	return m.category
end

-- the local polylines of a piece's ends: { a = endpoint, b = endpoint, pts } in module coordinates. Endpoints:
-- "S<i>" a socket, "M" the mouth, "N" a room's far end, "C" a junction's centre.
type Seg = { a: string, b: string, pts: { { number } } }
local function segmentsOf(m: any): { Seg }
	local kind = kindOf(m)
	local routes: { { { number } } } = m.routes
	if kind == "Entrance" then
		return { { a = "M", b = "S1", pts = routes[1] } }
	end
	if #m.sockets == 1 then
		return { { a = "S1", b = "N", pts = routes[1] } }
	end
	if #m.sockets == 3 then
		-- the Y: socket 1 the stem, the centre the second point the first two lines share
		local r1, r2 = routes[1], routes[2]
		local centre = r1[2]
		local stem = { r1[1], centre }
		local b2: { { number } } = {}
		for i = 2, #r1 do
			table.insert(b2, r1[i])
		end
		local b3: { { number } } = {}
		for i = 2, #r2 do
			table.insert(b3, r2[i])
		end
		return { { a = "S1", b = "C", pts = stem }, { a = "C", b = "S2", pts = b2 }, { a = "C", b = "S3", pts = b3 } }
	end
	return { { a = "S1", b = "S2", pts = routes[1] } }
end

export type BuildOptions = { ground: ((x: number, z: number) -> number)? }

-- build(doc, modules, opts?): data/burrows.json and data/art/burrow_modules.json's `modules` -> the compiled table.
-- Errors (with the network and piece) on an unknown module, a missing parent or a socket out of range.
function BurrowLayout.build(doc: any, modules: { [string]: any }, opts: BuildOptions?): Compiled
	local ground: (x: number, z: number) -> number = function(_x: number, _z: number): number
		return 0
	end
	if opts and opts.ground then
		ground = opts.ground
	end
	local idBase = if doc.routeIds then doc.routeIds[1] else C.idBase
	local nextId = idBase
	local compiled: Compiled = {
		scale = doc.scale,
		networks = {},
		pieces = {},
		mouths = {},
		routes = {},
		carves = {},
		humps = {},
		lining = {},
		paths = {},
	}
	for _, net in doc.networks do
		local space = "burrow." .. net.id
		-- place the pieces
		type Placed = { id: string, def: any, m: any, frame: { number }, sockets: { { number } } }
		local placed: { [string]: Placed } = {}
		local order: { Placed } = {}
		for _, pd in net.pieces do
			local m = modules[pd.module]
			assert(m, `BurrowLayout: {net.id}.{pd.id}: unknown module {pd.module}`)
			assert(placed[pd.id] == nil, `BurrowLayout: {net.id}.{pd.id}: the id is used twice`)
			local frame: { number }
			if pd.on then
				local parent = placed[pd.on[1]]
				assert(parent, `BurrowLayout: {net.id}.{pd.id}: parent {pd.on[1]} is not placed before it`)
				local ps = parent.sockets[pd.on[2]]
				assert(ps, `BurrowLayout: {net.id}.{pd.id}: parent {pd.on[1]} has no socket {pd.on[2]}`)
				local own = m.sockets[pd.socket or 1]
				assert(own, `BurrowLayout: {net.id}.{pd.id}: {pd.module} has no socket {pd.socket or 1}`)
				-- the yaw that turns its socket's outward onto the parent's, reversed
				local yaw = heading(-ps[4], -ps[5]) - heading(own.outward[1], own.outward[3])
				yaw = math.round(yaw / (math.pi / 4)) * (math.pi / 4)
				local ox, oz = rotDir(yaw, own.at[1], own.at[3])
				frame = { ps[1] - ox, ps[2] - own.at[2], ps[3] - oz, yaw }
			else
				frame = { pd.at[1], net.floorY + (pd.dy or 0), pd.at[2], math.rad(pd.yaw or 0) }
			end
			local sockets: { { number } } = {}
			for _, s in m.sockets do
				local x, y, z = toWorld(frame, s.at[1], s.at[2], s.at[3])
				local ox, oz = rotDir(frame[4], s.outward[1], s.outward[3])
				table.insert(sockets, { x, y, z, ox, oz })
			end
			local p: Placed = { id = pd.id, def = pd, m = m, frame = frame, sockets = sockets }
			placed[pd.id] = p
			table.insert(order, p)
		end
		-- joins: every socket meets exactly one other, facing it
		local joinOf: { [string]: string } = {}
		for i, a in order do
			for si, sa in a.sockets do
				for j = i + 1, #order do
					local b = order[j]
					for sj, sb in b.sockets do
						local d = math.sqrt((sa[1] - sb[1]) ^ 2 + (sa[2] - sb[2]) ^ 2 + (sa[3] - sb[3]) ^ 2)
						if d < 0.05 and sa[4] * sb[4] + sa[5] * sb[5] < -0.99 then
							local ka, kb = `{a.id}#{si}`, `{b.id}#{sj}`
							assert(
								joinOf[ka] == nil and joinOf[kb] == nil,
								`BurrowLayout: {net.id}: three sockets meet at {ka}`
							)
							joinOf[ka] = kb
							joinOf[kb] = ka
						end
					end
				end
			end
		end
		-- the pieces' records, their segments in world space
		type WSeg = { a: string, b: string, pts: { { number } } }
		local segs: { WSeg } = {}
		local homePiece: Placed? = nil
		for _, p in order do
			local m = p.m
			local lines: { { { number } } } = {}
			for _, s in segmentsOf(m) do
				local pts: { { number } } = {}
				for _, q in s.pts do
					local x, y, z = toWorld(p.frame, q[1], q[2], q[3])
					table.insert(pts, { r4(x), r4(y), r4(z) })
				end
				local function key(e: string): string
					if string.sub(e, 1, 1) == "S" then
						local k = `{p.id}#{string.sub(e, 2)}`
						local other = joinOf[k]
						-- a joined socket is one node: the smaller of the two keys
						if other and other < k then
							return other
						end
						return k
					end
					return `{e}:{p.id}`
				end
				table.insert(segs, { a = key(s.a), b = key(s.b), pts = pts })
				table.insert(lines, pts)
			end
			local b = m.bounds
			table.insert(compiled.pieces, {
				id = `{net.id}.{p.id}`,
				net = net.id,
				module = p.def.module,
				kind = kindOf(m),
				frame = { r4(p.frame[1]), r4(p.frame[2]), r4(p.frame[3]), r4(p.frame[4]) },
				drop = m.drop or 0,
				centre = { r4((b[1][1] + b[2][1]) / 2), r4((b[1][2] + b[2][2]) / 2), r4((b[1][3] + b[2][3]) / 2) },
				size = { r4(b[2][1] - b[1][1]), r4(b[2][2] - b[1][2]), r4(b[2][3] - b[1][3]) },
				lines = lines,
			})
			if homePiece == nil and p.def.module == "CozyNest" then
				homePiece = p
			end
		end
		if homePiece == nil then
			for _, p in order do
				if p.def.module == "Pantry" then
					homePiece = p
					break
				end
			end
		end
		assert(homePiece, `BurrowLayout: {net.id}: no CozyNest or Pantry for the gophers' home`)
		local home = homePiece :: Placed
		-- the runs: from every end (mouth, room end, junction centre) along the segments to the next end
		local function isEnd(k: string): boolean
			local c = string.sub(k, 1, 2)
			return c == "M:" or c == "N:" or c == "C:"
		end
		local touching: { [string]: { number } } = {}
		for i, s in segs do
			touching[s.a] = touching[s.a] or {}
			table.insert(touching[s.a], i)
			touching[s.b] = touching[s.b] or {}
			table.insert(touching[s.b], i)
		end
		type Arm = { from: string, to: string, pts: { { number } }, id: number, length: number }
		local arms: { Arm } = {}
		local used: { [number]: boolean } = {}
		local ends: { string } = {}
		for k in touching do
			if isEnd(k) then
				table.insert(ends, k)
			end
		end
		-- mouths first, then room ends, then junctions: a run starts at its mouth or its dead end
		local rank = { ["M:"] = 1, ["N:"] = 2, ["C:"] = 3 }
		table.sort(ends, function(a: string, b: string): boolean
			local ra, rb = rank[string.sub(a, 1, 2)], rank[string.sub(b, 1, 2)]
			if ra ~= rb then
				return ra < rb
			end
			return a < b
		end)
		for _, e in ends do
			for _, si in touching[e] do
				if used[si] then
					continue
				end
				local pts: { { number } } = {}
				local at = e
				local cur = si
				while true do
					used[cur] = true
					local s = segs[cur]
					local forward = s.a == at
					local n = #s.pts
					for i = 1, n do
						table.insert(pts, if forward then s.pts[i] else s.pts[n + 1 - i])
					end
					at = if forward then s.b else s.a
					if isEnd(at) then
						break
					end
					local nextSeg: number? = nil
					local here: { number } = touching[at] or {}
					for _, sj in here do
						if not used[sj] then
							nextSeg = sj
						end
					end
					assert(nextSeg, `BurrowLayout: {net.id}: the run from {e} stops at the open socket {at}`)
					cur = nextSeg :: number
				end
				local line = resample(pts, C.sample)
				table.insert(arms, { from = e, to = at, pts = line, id = 0, length = 0 })
			end
		end
		for _, s in segs do
			assert(
				string.sub(s.a, 1, 2) ~= "" and touching[s.a] ~= nil,
				`BurrowLayout: {net.id}: a segment with no ends`
			)
		end
		-- open sockets: a socket key that is not joined
		for _, p in order do
			for si in p.sockets do
				assert(joinOf[`{p.id}#{si}`], `BurrowLayout: {net.id}.{p.id}: socket {si} is joined to nothing`)
			end
		end
		-- route records
		local netRec: Network = {
			id = net.id,
			name = net.name,
			site = net.site,
			space = space,
			floorY = net.floorY,
			gophers = net.gophers,
			nest = {},
			homePiece = `{net.id}.{home.id}`,
			mouths = {},
			routes = {},
			centre = {},
			radius = 0,
		}
		local curves: { [number]: any } = {}
		for _, a in arms do
			a.id = nextId
			nextId += 1
			local vecs = {}
			for i, q in a.pts do
				vecs[i] = Curve.vec3(q[1], q[2], q[3])
			end
			local curve = Curve.new(vecs)
			curves[a.id] = curve
			a.length = curve:getLength()
			table.insert(netRec.routes, a.id)
		end
		-- the links at each junction centre: the arms that meet there
		local function endT(a: Arm, k: string): number
			return if a.to == k then 1 else 0
		end
		local function away(a: Arm, k: string): number
			return if endT(a, k) == 1 then -1 else 1
		end
		-- the run's direction leaving centre k along arm a (level)
		local function leaving(a: Arm, k: string): (number, number)
			local p0, p1
			if a.from == k then
				p0, p1 = a.pts[1], a.pts[math.min(3, #a.pts)]
			else
				p0, p1 = a.pts[#a.pts], a.pts[math.max(1, #a.pts - 2)]
			end
			local dx, dz = p1[1] - p0[1], p1[3] - p0[3]
			local l = math.sqrt(dx * dx + dz * dz)
			return dx / l, dz / l
		end
		type Links = { atStart: any?, atEnd: any?, forks: { any } }
		local links: { [number]: Links } = {}
		for _, a in arms do
			links[a.id] = { forks = {} }
		end
		local function nameOfEnd(k: string): string
			local c = string.sub(k, 1, 1)
			local pid = string.match(k, ":(.*)$") or k
			if c == "M" then
				return "mouth " .. pid
			elseif c == "N" then
				return "room " .. pid
			end
			return "junction " .. pid
		end
		local function farEnd(a: Arm, k: string): string
			return if a.from == k then a.to else a.from
		end
		for _, e in ends do
			if string.sub(e, 1, 2) ~= "C:" then
				continue
			end
			local meet: { Arm } = {}
			for _, a in arms do
				if a.from == e or a.to == e then
					table.insert(meet, a)
				end
			end
			assert(#meet == 3, `BurrowLayout: {net.id}: junction {e} meets {#meet} runs`)
			for _, a in meet do
				-- coming in along a, its heading into the centre is minus its leaving direction
				local ix, iz = leaving(a, e)
				ix, iz = -ix, -iz
				local best: Arm? = nil
				local bestDot = -math.huge
				local others: { Arm } = {}
				for _, b in meet do
					if b ~= a then
						table.insert(others, b)
					end
				end
				-- straight on: the other run most nearly ahead (the first by id on a tie: the stem's left branch)
				table.sort(others, function(x: Arm, y: Arm): boolean
					return x.id < y.id
				end)
				for _, b in others do
					local bx, bz = leaving(b, e)
					local d = ix * bx + iz * bz
					if d > bestDot + 1e-3 then
						best, bestDot = b, d
					end
				end
				local straight = best :: Arm
				local rec = links[a.id]
				local link = { route = straight.id, t = endT(straight, e), dir = away(straight, e) }
				if endT(a, e) == 1 then
					rec.atEnd = link
				else
					rec.atStart = link
				end
				for _, b in others do
					if b ~= straight then
						table.insert(rec.forks, {
							t = endT(a, e),
							route = b.id,
							toT = endT(b, e),
							dir = away(b, e),
							name = nameOfEnd(farEnd(b, e)),
							window = r4(a.length),
						})
					end
				end
			end
		end
		-- mouths
		local mouthByPiece: { [string]: Mouth } = {}
		for _, a in arms do
			local mouthRecs = {}
			for _, side in { 0, 1 } do
				local k = if side == 0 then a.from else a.to
				if string.sub(k, 1, 2) ~= "M:" then
					continue
				end
				local pid = string.sub(k, 3)
				local p = placed[pid]
				local q = if side == 0 then a.pts[1] else a.pts[#a.pts]
				local q2 = if side == 0 then a.pts[math.min(3, #a.pts)] else a.pts[math.max(1, #a.pts - 2)]
				local ox, oz = q[1] - q2[1], q[3] - q2[3]
				local ol = math.sqrt(ox * ox + oz * oz)
				ox, oz = ox / ol, oz / ol
				local name = net.name .. " · " .. (p.def.name or p.def.module)
				table.insert(mouthRecs, {
					t = side,
					opens = "ground",
					out = { r4(ox), 0, r4(oz) },
					reach = C.reach,
					rise = C.rise,
					name = name,
				})
				local sx, sz = -oz, ox
				local spots: { { number } } = {}
				for _, sp in C.spots do
					local x, z = q[1] + ox * sp[1] + sx * sp[2], q[3] + oz * sp[1] + sz * sp[2]
					table.insert(spots, { r4(x), r4(ground(x, z)), r4(z) })
				end
				local dx, dz = q[1] + ox * C.doorOut, q[3] + oz * C.doorOut
				local mouth: Mouth = {
					id = `{net.id}.{pid}`,
					net = net.id,
					piece = `{net.id}.{pid}`,
					module = p.def.module,
					name = name,
					x = q[1],
					y = q[2],
					z = q[3],
					out = { x = r4(ox), z = r4(oz) },
					route = a.id,
					t = side,
					door = { r4(dx), r4(ground(dx, dz)), r4(dz) },
					spots = spots,
				}
				mouthByPiece[pid] = mouth
			end
			local enclosure: { [string]: any } = {
				id = space,
				mouths = mouthRecs,
				width = C.width,
				height = C.height,
			}
			local l = links[a.id]
			enclosure.atStart = l.atStart
			enclosure.atEnd = l.atEnd
			if #l.forks > 0 then
				enclosure.forks = l.forks
			end
			local pts = {}
			for i, q in a.pts do
				pts[i] = { q[1], q[2], q[3] }
			end
			table.insert(compiled.routes, {
				id = a.id,
				name = `{net.name}: {nameOfEnd(a.from)} to {nameOfEnd(a.to)}`,
				kind = "tunnel",
				speedMult = 1,
				sprintMult = 1,
				surfaceRadius = 0,
				visualOffset = 0,
				length = r4(a.length),
				sampleCount = Curve.sampleSteps(a.length / 2.5) + 1,
				points = pts,
				origin = "burrow",
				generator = "burrow:" .. net.id,
				flags = {
					autoGrabExcluded = true,
					isPole = false,
					isGiant = false,
					fixedSurfaceZ = false,
					treeTravel = false,
				},
				enclosure = enclosure,
			})
		end
		for _, p in order do
			local m = mouthByPiece[p.id]
			if m then
				table.insert(compiled.mouths, m)
				table.insert(netRec.mouths, m.id)
			end
		end
		-- the nest and the way in from each mouth (over the runs: a breadth-first walk from the nest's end)
		local nx, ny, nz = toWorld(home.frame, home.m.nest[1], home.m.nest[2], home.m.nest[3])
		netRec.nest = { r4(nx), r4(ny), r4(nz) }
		local nestKey = `N:{home.id}`
		local back: { [string]: { arm: Arm, from: string }? } = { [nestKey] = nil }
		local seen: { [string]: boolean } = { [nestKey] = true }
		local queue = { nestKey }
		while #queue > 0 do
			local k = table.remove(queue, 1) :: string
			for _, a in arms do
				local other: string? = if a.from == k then a.to elseif a.to == k then a.from else nil
				if other and not seen[other] then
					seen[other] = true
					back[other] = { arm = a, from = k }
					table.insert(queue, other)
				end
			end
		end
		for _, mid in netRec.mouths do
			local pid = string.sub(mid, #net.id + 2)
			local k = `M:{pid}`
			assert(seen[k], `BurrowLayout: {net.id}: mouth {pid} does not reach the nest`)
			local path: { { number } } = {}
			while k ~= nestKey do
				local step = back[k] :: { arm: Arm, from: string }
				local a = step.arm
				local n = #a.pts
				local forward = a.from == k
				for i = 1, n do
					local q = if forward then a.pts[i] else a.pts[n + 1 - i]
					local last = path[#path]
					if last == nil or dist3(last, q) > 0.05 then
						table.insert(path, q)
					end
				end
				k = step.from
			end
			table.insert(path, netRec.nest)
			compiled.paths[mid] = path
		end
		-- the extent
		local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
		for _, p in order do
			local half = math.max(p.m.bounds[2][1] - p.m.bounds[1][1], p.m.bounds[2][3] - p.m.bounds[1][3]) / 2
			minX, maxX = math.min(minX, p.frame[1] - half), math.max(maxX, p.frame[1] + half)
			minZ, maxZ = math.min(minZ, p.frame[3] - half), math.max(maxZ, p.frame[3] + half)
		end
		netRec.centre = { r4((minX + maxX) / 2), r4((minZ + maxZ) / 2) }
		netRec.radius = r4(math.sqrt((maxX - minX) ^ 2 + (maxZ - minZ) ^ 2) / 2)
		table.insert(compiled.networks, netRec)
	end
	-- carves, humps and lining from the placed pieces
	for _, p in compiled.pieces do
		BurrowLayout._dig(compiled, p, ground)
	end
	return compiled
end

-- A box in the frame of the line from a to b (world): Z along the line (pitched with it), Y its up, X across. The
-- box's centre is at (lx, ly) across and up from the line's midpoint, `size` {x, y, z} (z: the line's length and
-- `extend` at each end), turned `roll` radians about the line. Returns cf {x, y, z, yaw, pitch, roll} and size.
-- (Engine: CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(-pitch, 0, 0) * CFrame.Angles(0, 0, roll).)
local function boxIn(
	a: { number },
	b: { number },
	lx: number,
	ly: number,
	sx: number,
	sy: number,
	extend: number,
	roll: number
): ({ number }, { number })
	local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
	local level = math.max(math.sqrt(dx * dx + dz * dz), 1e-9)
	local len = math.sqrt(level * level + dy * dy)
	local yaw = heading(dx, dz)
	local pitch = math.atan2(dy, level)
	local ux, uz = dx / level, dz / level
	-- X across = (cos yaw, 0, -sin yaw); Y up = (-sin pitch * u, cos pitch)
	local xx, xz = math.cos(yaw), -math.sin(yaw)
	local yl, yy = -math.sin(pitch), math.cos(pitch)
	local cx = (a[1] + b[1]) / 2 + xx * lx + ux * yl * ly
	local cy = (a[2] + b[2]) / 2 + yy * ly
	local cz = (a[3] + b[3]) / 2 + xz * lx + uz * yl * ly
	return { r4(cx), r4(cy), r4(cz), r4(yaw), r4(pitch), r4(roll) }, { r4(sx), r4(sy), r4(len + extend * 2) }
end
BurrowLayout.boxIn = boxIn

-- a line's points merged into runs no longer than `step` that bend less than C.bendMerge (a straight is one run)
local function runsOf(line: { { number } }, step: number): { { number } }
	local pts = resample(line, 0.5)
	local out: { { number } } = { pts[1] }
	local i = 1
	while i < #pts do
		local a = pts[i]
		local j = i + 1
		while j < #pts do
			-- can the run go on to j + 1 and stay within step and C.bendMerge off the chord?
			local b = pts[j + 1]
			if dist3(a, b) > step then
				break
			end
			local ok = true
			for k = i + 1, j do
				local q = pts[k]
				local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
				local l2 = dx * dx + dy * dy + dz * dz
				local u = ((q[1] - a[1]) * dx + (q[2] - a[2]) * dy + (q[3] - a[3]) * dz) / l2
				local px, py, pz = a[1] + dx * u, a[2] + dy * u, a[3] + dz * u
				if math.sqrt((q[1] - px) ^ 2 + (q[2] - py) ^ 2 + (q[3] - pz) ^ 2) > C.bendMerge then
					ok = false
					break
				end
			end
			if not ok then
				break
			end
			j += 1
		end
		table.insert(out, pts[j])
		i = j
	end
	return out
end

-- the carve, humps and lining of one placed piece
function BurrowLayout._dig(compiled: Compiled, p: Piece, ground: (x: number, z: number) -> number)
	local L = C.lining
	local lining: Lining = { piece = p.id, parts = {} }
	local function part(cf: { number }, size: { number }, role: string)
		table.insert(lining.parts, { cf = cf, size = size, role = role })
	end
	local f = p.frame
	if p.kind == "Headquarters" then
		-- a room: a dome round the module's origin. Its hollow (the carve) is a box inside its bounds; the lining a
		-- floor, a roof and an octagon of walls C.lining.room in from the origin, a side left open where a run
		-- goes through it
		local hx, hz = p.size[1] / 2 - 0.9, p.size[3] / 2 - 0.9
		local wx, _, wz = toWorld(f, p.centre[1], 0, p.centre[3])
		table.insert(compiled.carves, {
			cf = { r4(wx), r4(f[2] + 2.4), r4(wz), r4(f[4]), 0, 0 },
			size = { r4(hx * 2 + 2 * C.carveMargin), 5.4 + C.carveMargin * 2, r4(hz * 2 + 2 * C.carveMargin) },
			piece = p.id,
		})
		local ox, _, oz = toWorld(f, 0, 0, 0)
		local r = L.room
		part({ r4(ox), r4(f[2] - L.floor / 2), r4(oz), r4(f[4]), 0, 0 }, { r * 2 + 1, L.floor, r * 2 + 1 }, "floor")
		part(
			{ r4(ox), r4(f[2] + L.roomRoof + L.roof / 2), r4(oz), r4(f[4]), 0, 0 },
			{ r * 2 + 1, L.roof, r * 2 + 1 },
			"roof"
		)
		local open: { [number]: boolean } = {}
		for _, line in p.lines do
			for _, q in { line[1], line[#line] } do
				local lx, _, lz = toLocal(f, q[1], q[2], q[3])
				if math.sqrt(lx * lx + lz * lz) > r - 0.5 then
					local k = math.round(heading(lx, lz) / (math.pi / 4)) % 8
					open[k] = true
				end
			end
		end
		local side = 2 * r * math.tan(math.pi / 8) + L.wall
		for k = 0, 7 do
			if open[k] then
				continue
			end
			local th = k * math.pi / 4
			local lx, lz = math.sin(th) * (r + L.wall / 2), math.cos(th) * (r + L.wall / 2)
			local x, _, z = toWorld(f, lx, 0, lz)
			part(
				{ r4(x), r4(f[2] + L.roomRoof / 2), r4(z), r4(f[4] + th), 0, 0 },
				{ r4(side), L.roomRoof, L.wall },
				"wall"
			)
		end
		table.insert(compiled.lining, lining)
		return
	end
	-- a bore: boxes along its lines (an entrance's passage, a tunnel, a ramp, a junction's three arms), shaped to the
	-- owner's arch: a floor, low walls, two leaning panels and a narrow roof (C.lining.arch); a junction's runs from its
	-- centre have no walls (the three arms open into each other there)
	local centreOfY: { number }? = nil
	if #p.lines == 3 then
		centreOfY = p.lines[1][#p.lines[1]]
	end
	local entrance = p.kind == "Entrance"
	local arch = L.arch
	local lean = math.atan2(arch.panel[1] - arch.panel[3], arch.panel[4] - arch.panel[2])
	local panelLen = math.sqrt((arch.panel[1] - arch.panel[3]) ^ 2 + (arch.panel[4] - arch.panel[2]) ^ 2)
	for _, line in p.lines do
		local carvePts = resample(line, C.carveStep)
		for i = 2, #carvePts do
			local a, b = carvePts[i - 1], carvePts[i]
			-- the carve: the bore and the margin; an entrance's starts at its floor (the grass in front stays)
			local cy0 = if entrance then 0.05 else -1.1
			local cy1 = C.boreTop + C.carveMargin
			local cf, size = boxIn(a, b, 0, (cy0 + cy1) / 2, (C.boreHalf + C.carveMargin) * 2, cy1 - cy0, 0.5, 0)
			table.insert(compiled.carves, { cf = cf, size = size, piece = p.id })
			-- the earth over a stretch that comes up out of the ground (a ramp behind a mound)
			if p.kind == "Ramp" or p.kind == "Tunnel" then
				local top = math.max(a[2], b[2]) + p.centre[2] + p.size[2] / 2
				local mx, mz = (a[1] + b[1]) / 2, (a[3] + b[3]) / 2
				local g = math.min(ground(a[1], a[3]), ground(b[1], b[3]), ground(mx, mz))
				if top + 1.0 > g then
					local over = top - math.max(a[2], b[2])
					for _, layer in { { 4.8, -1.0 }, { 3.8, 0.6 }, { 2.8, 1.4 } } do
						local y0, y1 = -1.0, over + layer[2]
						local hcf, hsize = boxIn(a, b, 0, (y0 + y1) / 2, layer[1] * 2, y1 - y0, 0.6, 0)
						table.insert(compiled.humps, { cf = hcf, size = hsize, piece = p.id })
					end
				end
			end
		end
		for _, run in { runsOf(line, C.liningStep) } do
			for i = 2, #run do
				local a, b = run[i - 1], run[i]
				local fcf, fsize = boxIn(a, b, 0, -L.floor / 2, arch.floorHalf * 2, L.floor, 0.15, 0)
				part(fcf, fsize, "floor")
				local nearCentre = false
				if centreOfY then
					local cy = centreOfY :: { number }
					nearCentre = dist3(a, cy) < 1 or dist3(b, cy) < 1
				end
				if not nearCentre then
					for _, sgn in { 1, -1 } do
						local wcf, wsize =
							boxIn(a, b, sgn * (arch.wall + L.wall / 2), arch.low / 2, L.wall, arch.low, 0.15, 0)
						part(wcf, wsize, "wall")
						-- the leaning panel from (panel[1], panel[2]) to (panel[3], panel[4]), its outer face on that line
						local mx = (arch.panel[1] + arch.panel[3]) / 2 + math.cos(lean) * L.wall / 2
						local my = (arch.panel[2] + arch.panel[4]) / 2 + math.sin(lean) * L.wall / 2
						local pcf, psize = boxIn(a, b, sgn * mx, my, L.wall, panelLen + 0.3, 0.15, sgn * lean)
						part(pcf, psize, "wall")
					end
				end
				local rcf, rsize = boxIn(a, b, 0, arch.roof + L.roof / 2, arch.roofHalf * 2, L.roof, 0.15, 0)
				part(rcf, rsize, "roof")
			end
		end
	end
	table.insert(compiled.lining, lining)
end

-- the floor of a piece's bore under a world point: the nearest point of its lines (level), and how far off it is
local function nearestOnLines(p: Piece, x: number, z: number): (number, number)
	local best, floor = math.huge, 0
	for _, line in p.lines do
		for i = 2, #line do
			local a, b = line[i - 1], line[i]
			local dx, dz = b[1] - a[1], b[3] - a[3]
			local l2 = dx * dx + dz * dz
			local u = if l2 > 1e-9 then math.clamp(((x - a[1]) * dx + (z - a[3]) * dz) / l2, 0, 1) else 0
			local px, pz = a[1] + dx * u, a[3] + dz * u
			local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
			if d < best then
				best, floor = d, a[2] + (b[2] - a[2]) * u
			end
		end
	end
	return best, floor
end

-- does piece p's hollow hold the point
local function inPiece(p: Piece, x: number, y: number, z: number): boolean
	if p.kind == "Headquarters" then
		local lx, ly, lz = toLocal(p.frame, x, y, z)
		return math.abs(lx - p.centre[1]) <= p.size[1] / 2 - 0.9
			and math.abs(lz - p.centre[3]) <= p.size[3] / 2 - 0.9
			and ly >= -0.6
			and ly <= C.boreTop + 0.6
	end
	local d, floor = nearestOnLines(p, x, z)
	return d <= C.boreHalf + C.hollowPad and y >= floor - 0.6 and y <= floor + C.boreTop + 0.6
end

-- check(compiled, modules, ground): what must hold (empty when all of it does). The compile's invariants and the
-- specs (tests/unit/burrows_layout.spec.luau) read the same list.
function BurrowLayout.check(
	compiled: Compiled,
	modules: { [string]: any },
	ground: (x: number, z: number) -> number
): { string }
	local errs: { string } = {}
	local byId: { [string]: Piece } = {}
	for _, p in compiled.pieces do
		byId[p.id] = p
	end
	-- the body clears every piece's lines (the export's sweep) and the bore gives the enclosure's section
	for _, p in compiled.pieces do
		local m = modules[p.module]
		for _, b in m.clearance.body do
			if not b.clear then
				table.insert(errs, `{p.id}: the body does not clear {p.module}'s route {b.route}`)
			end
		end
		if m.clearance.width < C.width + 0.6 or m.clearance.ceiling < C.height + 0.6 then
			table.insert(errs, `{p.id}: {p.module}'s bore is narrower than the section and the camera need`)
		end
	end
	-- the deep pieces lie under C.cover of earth; the mounds stand on the ground
	for _, p in compiled.pieces do
		if p.kind == "Entrance" or p.kind == "Ramp" then
			continue
		end
		local top = p.frame[2] + p.centre[2] + p.size[2] / 2
		local hx, hz = p.size[1] / 2, p.size[3] / 2
		for _, s in { { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local x, _, z = toWorld(p.frame, p.centre[1] + s[1] * hx, 0, p.centre[3] + s[2] * hz)
			local g = ground(x, z)
			if g < top + C.cover then
				table.insert(errs, string.format("%s: %.2f of earth over it at (%.1f, %.1f)", p.id, g - top, x, z))
				break
			end
		end
	end
	for _, m in compiled.mouths do
		local g = ground(m.x, m.z)
		if math.abs(g - m.y) > C.mouthLevel then
			table.insert(errs, string.format("%s: the mouth's floor %.2f, the ground %.2f", m.id, m.y, g))
		end
		local p = byId[m.piece]
		local hx, hz = p.size[1] / 2, p.size[3] / 2
		for _, s in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
			local x, _, z = toWorld(p.frame, p.centre[1] + s[1] * hx, 0, p.centre[3] + s[2] * hz)
			local g2 = ground(x, z)
			if g2 < m.y - C.moundFloat or g2 > m.y + C.moundBury then
				table.insert(errs, string.format("%s: the mound's corner on ground %.2f (floor %.2f)", m.id, g2, m.y))
			end
		end
	end
	-- every network: two mouths or more, each one reaching the nest (build asserts the way in), a space per network
	local spaces: { [string]: boolean } = {}
	for _, n in compiled.networks do
		if #n.mouths < 2 then
			table.insert(errs, `{n.id}: fewer than two mouths (in at one, out at another)`)
		end
		if spaces[n.space] then
			table.insert(errs, `{n.id}: the space {n.space} twice`)
		end
		spaces[n.space] = true
		for _, mid in n.mouths do
			if compiled.paths[mid] == nil then
				table.insert(errs, `{mid}: no way in to the nest`)
			end
		end
	end
	-- no two networks' pieces overlap (level), and no two pieces of one network share a hollow beyond their joins
	for i, a in compiled.pieces do
		for j = i + 1, #compiled.pieces do
			local b = compiled.pieces[j]
			if a.net ~= b.net then
				local d = math.sqrt((a.frame[1] - b.frame[1]) ^ 2 + (a.frame[3] - b.frame[3]) ^ 2)
				if d < 30 then
					table.insert(errs, `{a.id} and {b.id}: two networks within 30 studs`)
				end
			end
		end
	end
	-- no two pieces of a network that are not joined overlap (their bounds, level, C.overlapSlack inside, where their
	-- heights meet): the owner's meshes never run into each other
	local function cornersOf(p: Piece): { { number } }
		local out: { { number } } = {}
		local s = C.overlapSlack
		for _, sg in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } } do
			local x, _, z = toWorld(
				p.frame,
				p.centre[1] + sg[1] * (p.size[1] / 2 - s),
				0,
				p.centre[3] + sg[2] * (p.size[3] / 2 - s)
			)
			table.insert(out, { x, z })
		end
		return out
	end
	local function separated(a: { { number } }, b: { { number } }): boolean
		for _, shape in { a, b } do
			for i = 1, 4 do
				local p, q = shape[i], shape[i % 4 + 1]
				local nx, nz = q[2] - p[2], p[1] - q[1]
				local amin, amax, bmin, bmax = math.huge, -math.huge, math.huge, -math.huge
				for _, v in a do
					local d = nx * v[1] + nz * v[2]
					amin, amax = math.min(amin, d), math.max(amax, d)
				end
				for _, v in b do
					local d = nx * v[1] + nz * v[2]
					bmin, bmax = math.min(bmin, d), math.max(bmax, d)
				end
				if amax < bmin or bmax < amin then
					return true
				end
			end
		end
		return false
	end
	local function joined(a: Piece, b: Piece): boolean
		for _, la in a.lines do
			for _, ea in { la[1], la[#la] } do
				for _, lb in b.lines do
					for _, eb in { lb[1], lb[#lb] } do
						if dist3(ea, eb) < 0.05 then
							return true
						end
					end
				end
			end
		end
		return false
	end
	for i, a in compiled.pieces do
		local ca = cornersOf(a)
		local ay0, ay1 = a.frame[2] + a.centre[2] - a.size[2] / 2, a.frame[2] + a.centre[2] + a.size[2] / 2
		for j = i + 1, #compiled.pieces do
			local b = compiled.pieces[j]
			if b.net ~= a.net or joined(a, b) then
				continue
			end
			local by0, by1 = b.frame[2] + b.centre[2] - b.size[2] / 2, b.frame[2] + b.centre[2] + b.size[2] / 2
			if ay1 > by0 and by1 > ay0 and not separated(ca, cornersOf(b)) then
				table.insert(errs, `{a.id} and {b.id} overlap`)
			end
		end
	end
	-- the pieces' bores do not cross each other (a point of one piece's line is in no other piece of the same network
	-- except at its joined ends)
	for _, a in compiled.pieces do
		for _, line in a.lines do
			for i = 2, #line - 1 do
				local q = line[i]
				for _, b in compiled.pieces do
					if b ~= a and b.net == a.net and inPiece(b, q[1], q[2] + 1, q[3]) then
						-- near b's own ends (a join) is fine
						local nearJoin = false
						for _, bl in b.lines do
							for _, e in { bl[1], bl[#bl] } do
								if dist3(e, q) < 5.5 then
									nearJoin = true
								end
							end
						end
						if not nearJoin then
							table.insert(errs, `{a.id} runs through {b.id}`)
						end
					end
				end
			end
		end
	end
	return errs
end

function BurrowLayout.new(compiled: Compiled): Layout
	local layout = {} :: Layout
	layout.data = compiled
	layout.networks = compiled.networks
	layout.pieces = compiled.pieces
	layout.mouths = compiled.mouths
	layout.routes = compiled.routes
	layout.carves = compiled.carves
	layout.humps = compiled.humps
	layout.lining = compiled.lining
	local netById: { [string]: Network } = {}
	for _, n in compiled.networks do
		netById[n.id] = n
	end
	local mouthById: { [string]: Mouth } = {}
	for _, m in compiled.mouths do
		mouthById[m.id] = m
	end
	local spaceByRoute: { [number]: string } = {}
	for _, n in compiled.networks do
		for _, r in n.routes do
			spaceByRoute[r] = n.space
		end
	end
	-- a level grid of the pieces for contains (each piece in every 32-stud cell its extent touches)
	local CELL = 32
	local grid: { [number]: { Piece } } = {}
	local function cellKey(i: number, j: number): number
		return (i + 4096) * 8192 + (j + 4096)
	end
	for _, p in compiled.pieces do
		local half = math.sqrt(p.size[1] ^ 2 + p.size[3] ^ 2) / 2 + 1
		local x, _, z = toWorld(p.frame, p.centre[1], 0, p.centre[3])
		for i = math.floor((x - half) / CELL), math.floor((x + half) / CELL) do
			for j = math.floor((z - half) / CELL), math.floor((z + half) / CELL) do
				local k = cellKey(i, j)
				grid[k] = grid[k] or {}
				table.insert(grid[k], p)
			end
		end
	end
	function layout.network(id: string): Network?
		return netById[id]
	end
	function layout.mouth(id: string): Mouth?
		return mouthById[id]
	end
	function layout.mouthsOf(net: string): { Mouth }
		local out: { Mouth } = {}
		for _, m in compiled.mouths do
			if m.net == net then
				table.insert(out, m)
			end
		end
		return out
	end
	function layout.nearestMouth(x: number, z: number, maxDist: number?, net: string?): (Mouth?, number)
		local best: Mouth? = nil
		local bestD = maxDist or math.huge
		for _, m in compiled.mouths do
			if net == nil or m.net == net then
				local d = math.sqrt((m.x - x) ^ 2 + (m.z - z) ^ 2)
				if d <= bestD then
					best, bestD = m, d
				end
			end
		end
		return best, if best then bestD else math.huge
	end
	function layout.spaceOf(routeId: number): string?
		return spaceByRoute[routeId]
	end
	function layout.pieceAt(x: number, y: number, z: number): Piece?
		local cell = grid[cellKey(math.floor(x / CELL), math.floor(z / CELL))]
		if cell == nil then
			return nil
		end
		for _, p in cell do
			if inPiece(p, x, y, z) then
				return p
			end
		end
		return nil
	end
	function layout.contains(x: number, y: number, z: number): string?
		local p = layout.pieceAt(x, y, z)
		if p == nil then
			return nil
		end
		local n = netById[p.net]
		return if n then n.space else nil
	end
	function layout.carveBoxes(): { OBox }
		return table.clone(compiled.carves)
	end
	function layout.humpBoxes(): { OBox }
		return table.clone(compiled.humps)
	end
	function layout.pathIn(mouthId: string): { { number } }
		return compiled.paths[mouthId] or {}
	end
	return layout
end

-- default(): the layout over the compiled data (Shared/Data's "Burrows" module), nil when it has not been compiled.
local cached: Layout? = nil
function BurrowLayout.default(): Layout?
	if cached then
		return cached
	end
	local Data = (require :: any)("../Data")
	local d = Data.default()
	if not d:has("Burrows") then
		return nil
	end
	cached = BurrowLayout.new(d:module("Burrows") :: any)
	return cached
end

return BurrowLayout
