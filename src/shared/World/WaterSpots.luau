--!strict
-- ReplicatedStorage.Shared.World.WaterSpots
-- Where the town's own small waters lie and how they are shaped (BRIEF_ADDENDUM D54; docs/design/
-- d54_streams_and_water.md §5 "Part-built water and touches"). Pure numbers from World/Height, so the town bake
-- (WorldGen/Builders/Ground: the water plates), the yards bake (tools/bake/yards/Water: the pools' tiles and walls,
-- the pond's and the brook's stones, the brook's culvert), the new town bake (tools/bake/newtown/Water: the coin
-- fountain), the boot terrain (WorldGen/WaterTerrain: the pond's and the brook's dips) and tests/unit/
-- water_spots.spec all read the same shapes.
--   * Pools (lot types estate_pool, backyard_pool): a level pool of POOL[type]'s inner size (a lane pool on the
--     estates, a family pool in the back yard) where the lot's ground is flattest, its long side along x or z. It
--     stands on its own walls (a raised terrace on a slope): the floor just over the highest ground under it, the
--     water DEPTH over the floor, the coping RIM over the water. The town's water plate (the lot's Greybox) is the
--     water itself, so the town bake keeps its part count; the yards bake draws the rest.
--   * Terrain waters: the North Park pond (lot north_pond) and the old-town brook (lot outer_stream) were blue glass
--     sheets on the grass; they are terrain water in a dip now. carveAt(spot, x, z) gives the ground's new top and
--     the water's surface for a column (nil: the column is left as it is). A dip only ever lowers the ground, stays
--     inside its lot (the brook's last leg runs out of it to the storm-drain grate beside it), holds its water (every
--     column next to water is water at the same level or dry ground over it) and is at most WADE deep, so a squirrel
--     (1.7 st) would keep its head above the water if it waded (the streams' rule).
--     The pond: an ellipse in the park's low west end, the water POND.under the lowest ground round its rim.
--     The brook: a little meandering channel along the stream lawn and up to the lawn grate by the stream (storm
--     drain 4, P4.STREAM at (-400, 265)): it ends BROOK.endGap short of the grate at a stone headwall with a culvert
--     pipe into the drain (tools/bake/yards/Water), clear of the drain's carved shaft.
--   * The galleria's coin fountain (lot galleria_coin_fountain): the town's 39.75 st box is its water now (it still
--     collides, as before); FOUNTAIN gives the basin and its tiers for the new town bake.
-- Interface: POOL, POOL_KEEP_OUT, DEPTH, RIM, COPING, WADE, POND, BROOK, FOUNTAIN, TERRAIN_LOTS; pool(lot) -> Pool;
--   isPool(type); spots() -> { Spot }; spot(id) -> Spot?; carveAt(spot, x, z) -> (bed?, water?); cells(spot) ->
--   { { x, z, bed, water? } } (4-stud column centres); fountain(seat) -> Fountain
-- No side effects on require (shapes are made on first ask, after World/Height is configured).

local Height = require("./Height")

local WaterSpots = {}

export type Pool = {
	lot: string,
	cx: number,
	cz: number,
	w: number, -- inner size along x
	d: number, -- inner size along z
	long: string, -- "x" | "z": the lanes run along this axis
	lanes: number, -- lane lines on the floor
	ground: { lo: number, hi: number }, -- the ground under the pool and its walls
	floor: number, -- top of the floor
	water: number, -- the water's surface (the town plate's top)
	rim: number, -- top of the coping
	coping: number, -- coping (wall) thickness
}

export type Spot = {
	id: string, -- the lot
	kind: string, -- "pond" | "brook"
	rect: { minX: number, maxX: number, minZ: number, maxZ: number }, -- every column carveAt may change lies in it
	-- pond
	cx: number?,
	cz: number?,
	ax: number?,
	az: number?,
	water: number?,
	-- brook
	points: { { number } }?, -- { x, z, water } upstream first
	halfWidth: number?,
	depth: number,
	bank: number,
}

WaterSpots.POOL = table.freeze({
	estate_pool = table.freeze({ long = 36, short = 16, lanes = 2, margin = 6 }),
	backyard_pool = table.freeze({ long = 20, short = 11, lanes = 1, margin = 4 }),
})
-- what crosses a pool lot and the pool keeps clear of (world x0, x1, z0, z1): the back yard's fence (the town's route
-- prop Fence_13 runs down x = 130 across the core back-yard pool's lot; tests/unit/water_spots.spec holds every pool
-- clear of the town's parts)
WaterSpots.POOL_KEEP_OUT = table.freeze({
	core_backyard_pool = table.freeze({ table.freeze({ 118, 131.5, -1e9, 1e9 }) }),
})
WaterSpots.DEPTH = 1.0 -- studs of water over a pool's floor (what shows through it)
WaterSpots.RIM = 0.3 -- the coping's top over the water
WaterSpots.COPING = 1.4 -- the walls' thickness (the coping's width)
WaterSpots.FLOOR_CLEAR = 0.05 -- a pool's floor over the highest ground under it
WaterSpots.WADE = 1.5 -- the deepest any dip's water may be
WaterSpots.TERRAIN_LOTS = table.freeze({ north_pond = true, outer_stream = true })

WaterSpots.POND = table.freeze({
	id = "north_pond",
	cx = -395,
	cz = 922,
	ax = 32,
	az = 22,
	depth = 1.4,
	under = 0.3, -- the water this far under the lowest ground round the rim
	bank = 0.5, -- studs the lowered bank rises per stud out from the water's edge
})

WaterSpots.BROOK = table.freeze({
	id = "outer_stream",
	-- upstream (the spring at the lawn's east end) first; the water falls 0.12 st on the way to the grate
	points = table.freeze({
		table.freeze({ -288, 221 }),
		table.freeze({ -305, 217 }),
		table.freeze({ -325, 213 }),
		table.freeze({ -345, 214 }),
		table.freeze({ -365, 211 }),
		table.freeze({ -383, 214 }),
		table.freeze({ -397, 222 }),
		table.freeze({ -402, 236 }),
		table.freeze({ -401, 248 }),
	}),
	waterFrom = -0.2,
	waterTo = -0.32,
	halfWidth = 4,
	depth = 0.9,
	bank = 0.5,
	grate = table.freeze({ -400, 265 }), -- storm drain 4's lawn grate by the stream (data/sewers.json P4.STREAM)
	endGap = 17, -- studs from the brook's last point to the grate (its dip keeps a voxel clear of the drain's carves)
})

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-------------------------------------------------------------------------------------------------- pools

function WaterSpots.isPool(t: string): boolean
	return WaterSpots.POOL[t] ~= nil
end

local poolCache: { [string]: Pool } = {}

function WaterSpots.pool(lot: any): Pool
	local cached = poolCache[lot.id]
	if cached then
		return cached
	end
	local spec = WaterSpots.POOL[lot.type]
	assert(spec, `WaterSpots.pool: {lot.id} is not a pool lot`)
	local fp = lot.footprint or { w = 2, d = 2 }
	local x0, x1 = lot.x - fp.w / 2, lot.x + fp.w / 2
	local z0, z1 = lot.z - fp.d / 2, lot.z + fp.d / 2
	local c = WaterSpots.COPING
	local best: { number }? = nil
	for _, along in { "x", "z" } do
		local w = if along == "x" then spec.long else spec.short
		local d = if along == "x" then spec.short else spec.long
		local ow, od = w + 2 * c, d + 2 * c
		local m = spec.margin
		local keep = WaterSpots.POOL_KEEP_OUT[lot.id] or {}
		if ow + 2 * m <= x1 - x0 and od + 2 * m <= z1 - z0 then
			local nx = math.floor((x1 - x0 - ow - 2 * m) / 2)
			local nz = math.floor((z1 - z0 - od - 2 * m) / 2)
			for i = 0, nx do
				for k = 0, nz do
					local cx = x0 + m + ow / 2 + i * 2
					local cz = z0 + m + od / 2 + k * 2
					local clear = true
					for _, r in keep do
						if
							cx + ow / 2 + 1 > r[1]
							and cx - ow / 2 - 1 < r[2]
							and cz + od / 2 + 1 > r[3]
							and cz - od / 2 - 1 < r[4]
						then
							clear = false
						end
					end
					if not clear then
						continue
					end
					local lo, hi = math.huge, -math.huge
					for a = 0, 8 do
						for b = 0, 4 do
							local h = Height.at(cx - ow / 2 + ow * a / 8, cz - od / 2 + od * b / 4)
							lo, hi = math.min(lo, h), math.max(hi, h)
						end
					end
					local off = (cx - lot.x) ^ 2 + (cz - lot.z) ^ 2
					-- the flattest spot; of two as flat (to 0.05 st), the one nearer the lot's middle
					local score = math.floor((hi - lo) / 0.05) * 1e7 + off
					if best == nil or score < best[1] then
						best = { score, cx, cz, w, d, lo, hi, if along == "x" then 1 else 2 }
					end
				end
			end
		end
	end
	local b = assert(best, `WaterSpots.pool: {lot.id} has no room for its pool`)
	local floor = b[7] + WaterSpots.FLOOR_CLEAR
	local water = floor + WaterSpots.DEPTH
	local p: Pool = {
		lot = lot.id,
		cx = b[2],
		cz = b[3],
		w = b[4],
		d = b[5],
		long = if b[8] == 1 then "x" else "z",
		lanes = spec.lanes,
		ground = { lo = b[6], hi = b[7] },
		floor = floor,
		water = water,
		rim = water + WaterSpots.RIM,
		coping = c,
	}
	poolCache[lot.id] = p
	return p
end

--------------------------------------------------------------------------------------- terrain waters

local spotsCache: { Spot }? = nil

local function pondSpot(): Spot
	local P = WaterSpots.POND
	-- the water under the lowest ground on and just outside the rim
	local low = math.huge
	for k = 0, 95 do
		local a = k / 96 * 2 * math.pi
		for _, r in { 1.0, 1.1, 1.25 } do
			low = math.min(low, Height.at(P.cx + math.cos(a) * P.ax * r, P.cz + math.sin(a) * P.az * r))
		end
	end
	local water = low - P.under
	-- the bank reaches the natural ground within (rise / bank) studs of the rim
	local high = -math.huge
	for k = 0, 95 do
		local a = k / 96 * 2 * math.pi
		high = math.max(high, Height.at(P.cx + math.cos(a) * P.ax, P.cz + math.sin(a) * P.az))
	end
	local reach = (high - water) / P.bank + 4
	return {
		id = P.id,
		kind = "pond",
		rect = {
			minX = P.cx - P.ax - reach,
			maxX = P.cx + P.ax + reach,
			minZ = P.cz - P.az - reach,
			maxZ = P.cz + P.az + reach,
		},
		cx = P.cx,
		cz = P.cz,
		ax = P.ax,
		az = P.az,
		water = water,
		depth = P.depth,
		bank = P.bank,
	}
end

local function brookSpot(): Spot
	local B = WaterSpots.BROOK
	local pts: { { number } } = {}
	local total = 0
	for i, p in B.points do
		if i > 1 then
			local q = B.points[i - 1]
			total += math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
		end
	end
	local run = 0
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for i, p in B.points do
		if i > 1 then
			local q = B.points[i - 1]
			run += math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
		end
		table.insert(pts, { p[1], p[2], B.waterFrom + (B.waterTo - B.waterFrom) * run / total })
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	local reach = B.halfWidth + 6
	return {
		id = B.id,
		kind = "brook",
		rect = { minX = minX - reach, maxX = maxX + reach, minZ = minZ - reach, maxZ = maxZ + reach },
		points = pts,
		halfWidth = B.halfWidth,
		depth = B.depth,
		bank = B.bank,
	}
end

function WaterSpots.spots(): { Spot }
	if spotsCache == nil then
		spotsCache = { pondSpot(), brookSpot() }
	end
	return spotsCache :: { Spot }
end

-- forget the shapes (World/Height configured again)
function WaterSpots.reset()
	spotsCache = nil
	table.clear(poolCache)
end

function WaterSpots.spot(id: string): Spot?
	for _, s in WaterSpots.spots() do
		if s.id == id then
			return s
		end
	end
	return nil
end

-- the nearest point of the brook's line: (distance, water level there)
local function nearest(pts: { { number } }, x: number, z: number): (number, number)
	local bestD, bestW = math.huge, pts[1][3]
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local l2 = dx * dx + dz * dz
		local t = if l2 > 0 then math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / l2, 0, 1) else 0
		local px, pz = a[1] + dx * t, a[2] + dz * t
		local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
		if d < bestD then
			bestD, bestW = d, a[3] + (b[3] - a[3]) * t
		end
	end
	return bestD, bestW
end

-- The ground's new top and the water's surface at (x, z) (studs), or nil where the column stays as it is.
function WaterSpots.carveAt(s: Spot, x: number, z: number): (number?, number?)
	local r = s.rect
	if x < r.minX or x > r.maxX or z < r.minZ or z > r.maxZ then
		return nil, nil
	end
	local natural = Height.at(x, z)
	local inside: number -- 0 on the centre line .. 1 at the water's edge (over 1: out on the bank)
	local water: number
	local edgeOut: number -- studs out from the water's edge (0 inside)
	if s.kind == "pond" then
		local ax, az = s.ax :: number, s.az :: number
		local dx, dz = (x - (s.cx :: number)) / ax, (z - (s.cz :: number)) / az
		inside = math.sqrt(dx * dx + dz * dz)
		water = s.water :: number
		edgeOut = math.max(0, inside - 1) * math.min(ax, az)
	else
		local d, w = nearest(s.points :: { { number } }, x, z)
		local hw = s.halfWidth :: number
		inside = d / hw
		water = w
		edgeOut = math.max(0, d - hw)
	end
	if inside < 1 then
		-- a level bottom in the middle, shelving up to the edge
		local target = water - s.depth * (1 - smooth((inside - 0.45) / 0.55))
		local bed = math.min(natural, target)
		if bed < water - 0.02 then
			return bed, water
		end
		return if bed < natural - 1e-6 then bed else nil, nil
	end
	-- the bank: lowered to a gentle slope up from just over the water, never raised
	local cap = water + 0.3 + s.bank * edgeOut
	if cap < natural - 1e-6 then
		return cap, nil
	end
	return nil, nil
end

-- every 4-stud terrain column (its centre) the spot changes, with the ground's new top and the water (if any)
function WaterSpots.cells(s: Spot): { { number } }
	local out: { { number } } = {}
	local r = s.rect
	local x0, x1 = math.floor(r.minX / 4) * 4, math.ceil(r.maxX / 4) * 4
	local z0, z1 = math.floor(r.minZ / 4) * 4, math.ceil(r.maxZ / 4) * 4
	for x = x0 + 2, x1 - 2, 4 do
		for z = z0 + 2, z1 - 2, 4 do
			local bed, water = WaterSpots.carveAt(s, x, z)
			if bed then
				table.insert(out, { x, z, bed, water or -math.huge })
			end
		end
	end
	return out
end

-------------------------------------------------------------------------------------------- fountain

export type Fountain = {
	x: number,
	z: number,
	half: number, -- the town box's half size (its water)
	seat: number, -- the box's bottom
	water: number, -- the box's top: the water's surface
	rim: number, -- the basin wall's top
	wall: number, -- the basin wall's thickness
	into: number, -- how far the wall reaches into the box (no face on the box's face)
	floor: number, -- the basin floor's top
	tiers: { { y: number, d: number, h: number } }, -- the bowls (centre height, diameter, thickness), low first
	top: number, -- the spout (the jet's foot)
}

WaterSpots.FOUNTAIN = table.freeze({
	id = "galleria_coin_fountain",
	x = 2755,
	z = 630,
	half = 39.75 / 2,
	height = 2.8, -- lot type fountain heightU 1.12 u
})

function WaterSpots.fountain(seat: number): Fountain
	local F = WaterSpots.FOUNTAIN
	local water = seat + F.height
	return {
		x = F.x,
		z = F.z,
		half = F.half,
		seat = seat,
		water = water,
		rim = water + 0.45,
		wall = 1.4,
		into = 0.15,
		floor = seat + 0.5,
		tiers = {
			{ y = water + 2.8, d = 12, h = 0.8 },
			{ y = water + 6.4, d = 5, h = 0.6 },
		},
		top = water + 7.3,
	}
end

return WaterSpots
