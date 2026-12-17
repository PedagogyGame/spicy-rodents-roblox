--!strict
-- tools/bake/newtown/Plan: where the new town's street life stands (owner D52: "some of the areas are a little bit too
-- empty, like around across the bridge in the new town"). The new town is the Quay's east bank, across the stone
-- bridge (x 2290..2875, z -610..1105): a cobbled bank with the quay row (quay_bldg_e_*) facing the river, the market
-- row (quay_bldg_m_*), the market square, the clock tower, the galleria and its lawn. Before this bake it was 83 %
-- bare (tools/review/emptiness.luau). Pure: numbers only, no Instances (tools/bake/newtown/Build makes them), so
-- tests/unit/newtown.spec.luau holds the plan without baking.
--   items    things that stand (trees, lamps, benches, bins, planters, flower beds, bike racks with bikes, cafe
--            sets, parked cars, signs, a gazebo, a playground, picnic tables, hedges, garden fences), each
--            { kind, x, z, yaw, r, y (the ground top under it), v (a variant 0..1), ... }; yaw is the Roblox yaw that
--            turns the item's front (local -Z) to face its way. An item is only placed where `free` says so: on land
--            (off the river wall), clear of every building (and a door's way in), stall, the clock tower, the
--            fountain, the willows, the bunting masts, the bridge's ramp and the dock, and of what is already placed.
--   patches  ground laid over the bank's cobbles where it was flat and bare: the riverside flagstones, Quay Street's
--            asphalt with its parking bays, the cycle track, two pocket greens with worn paths, a gravel boules
--            court, garden paths, the playground's sand: { name, x0, x1, z0, z1 (or a, b, w for a strip), top,
--            color, material }. Each top stands LIFT over the ground it lies on (two surfaces closer than that
--            flicker from across the river; tools/review/zfight_scan).
-- Every coordinate is a world stud (+Z the game's north, +X the game's west; the river runs along z).
-- Interface: plan() -> NewTownPlan; groundTop(x, z) -> number; edge(z) -> x of the east river wall's land side;
--   SITES (the obstacles), GROUNDS, BOX, LIFT, colours

local Height = require("../../../src/shared/World/Height")
local TerrainExtensions = require("../../../generated/TerrainExtensions")

Height.configure(TerrainExtensions :: any)

local Plan = {}

Plan.BOX = table.freeze({ 2225, -612, 2875, 1105 }) -- x0, z0, x1, z1 (from the river wall)
Plan.LIFT = 0.12 -- a laid surface's top over the top it lies on
Plan.FILL_STEP = 48 -- studs: the grid the last pass fills what is still bare on
Plan.FILL_CLEAR = 32 -- studs: a grid point this far from every thing is bare

-- the ground tops already baked (Town.Lots: quay_district_ground, quay_grass_east, quay_market_square,
-- galleria_plaza, galleria_promenade_path); the highest over a point wins
Plan.GROUNDS = table.freeze({
	{ id = "bank", x0 = 2230, x1 = 2875, z0 = -610, z1 = 1107.5, top = 20.1 },
	{ id = "lawn", x0 = 2687.5, x1 = 2872.5, z0 = 205, z1 = 1062.5, top = 20.24 },
	{ id = "market", x0 = 2437.5, x1 = 2737.5, z0 = -115, z1 = 185, top = 20.28 },
	{ id = "galleria_plaza", x0 = 2652.5, x1 = 2862.5, z0 = 585, z1 = 1037.5, top = 20.28 },
	{ id = "promenade", x0 = 2662.5, x1 = 2682.5, z0 = 170, z1 = 595, top = 20.32 },
})

-- colours (RGB)
Plan.C = table.freeze({
	flag = { 158, 152, 144 }, -- the riverside flagstones
	asphalt = { 84, 86, 90 },
	kerb = { 176, 172, 164 },
	paint = { 236, 236, 228 },
	cycle = { 64, 140, 86 }, -- the cycle lane's green
	grass = { 104, 138, 70 },
	dirt = { 128, 104, 76 },
	gravel = { 172, 162, 142 },
	sand = { 214, 196, 152 },
	brick = { 152, 96, 76 },
})

-- the things already standing that new things keep off: rectangles (x0, x1, z0, z1, margin) and circles
-- (x, z, r). Building extents are their colliding parts (build/Town.rbxm); a door adds its way in.
type Rect = { x0: number, x1: number, z0: number, z1: number, m: number, id: string }
type Circle = { x: number, z: number, r: number, id: string }
type Building = { id: string, x0: number, x1: number, z0: number, z1: number, door: { number } }

local BUILDINGS: { Building } = {
	{ id = "quay_bldg_e_00", x0 = 2359, x1 = 2390, z0 = -438, z1 = -392, door = { 2359, -415, -1, 0 } },
	{ id = "quay_bldg_e_01", x0 = 2361, x1 = 2398, z0 = -379, z1 = -341, door = { 2362, -360, -1, 0 } },
	{ id = "quay_bldg_e_02", x0 = 2369, x1 = 2400, z0 = -326, z1 = -284, door = { 2369, -305, -1, 0 } },
	{ id = "quay_bldg_e_03", x0 = 2356, x1 = 2393, z0 = -273, z1 = -227, door = { 2357, -250, -1, 0 } },
	{ id = "quay_bldg_e_04", x0 = 2364, x1 = 2395, z0 = 136, z1 = 174, door = { 2364, 155, -1, 0 } },
	{ id = "quay_bldg_e_05", x0 = 2366, x1 = 2403, z0 = 189, z1 = 231, door = { 2367, 210, -1, 0 } },
	{ id = "quay_bldg_e_06", x0 = 2359, x1 = 2390, z0 = 242, z1 = 288, door = { 2359, 265, -1, 0 } },
	{ id = "quay_bldg_e_07", x0 = 2361, x1 = 2398, z0 = 301, z1 = 339, door = { 2362, 320, -1, 0 } },
	{ id = "quay_bldg_e_08", x0 = 2369, x1 = 2400, z0 = 354, z1 = 396, door = { 2369, 375, -1, 0 } },
	{ id = "quay_bldg_e_09", x0 = 2356, x1 = 2393, z0 = 407, z1 = 453, door = { 2357, 430, -1, 0 } },
	{ id = "quay_bldg_e_10", x0 = 2364, x1 = 2395, z0 = 466, z1 = 504, door = { 2364, 485, -1, 0 } },
	{ id = "quay_bldg_e_11", x0 = 2366, x1 = 2403, z0 = 519, z1 = 561, door = { 2367, 540, -1, 0 } },
	{ id = "quay_bldg_m_00", x0 = 2501, x1 = 2539, z0 = -426, z1 = -395, door = { 2520, -426, 0, -1 } },
	{ id = "quay_bldg_m_01", x0 = 2559, x1 = 2601, z0 = -313, z1 = -276, door = { 2580, -276, 0, 1 } },
	{ id = "quay_bldg_m_02", x0 = 2497, x1 = 2543, z0 = -196, z1 = -165, door = { 2520, -196, 0, -1 } },
	{ id = "quay_bldg_m_03", x0 = 2561, x1 = 2599, z0 = 210, z1 = 246, door = { 2580, 246, 0, 1 } },
	{ id = "quay_bldg_m_04", x0 = 2499, x1 = 2541, z0 = 326, z1 = 358, door = { 2520, 326, 0, -1 } },
	{ id = "quay_bldg_m_05", x0 = 2557, x1 = 2603, z0 = 440, z1 = 476, door = { 2580, 476, 0, 1 } },
	{ id = "quay_bldg_m_06", x0 = 2501, x1 = 2539, z0 = 556, z1 = 588, door = { 2520, 556, 0, -1 } },
	{ id = "quay_bldg_m_07", x0 = 2559, x1 = 2601, z0 = 670, z1 = 706, door = { 2580, 706, 0, 1 } },
	{ id = "galleria_building", x0 = 2658, x1 = 2852, z0 = 709, z1 = 980, door = { 2755, 709, 0, -1 } },
}
Plan.BUILDINGS = BUILDINGS

local RECTS: { Rect } = {
	{ id = "quay_clock_tower", x0 = 2609.2, x1 = 2645.8, z0 = 69.2, z1 = 105.8, m = 3 },
	{ id = "quay_market_stall_0", x0 = 2482.9, x1 = 2497.1, z0 = -61.6, z1 = -52.6, m = 5 },
	{ id = "quay_market_stall_1", x0 = 2517.9, x1 = 2532.1, z0 = -61.6, z1 = -52.6, m = 5 },
	{ id = "quay_market_stall_2", x0 = 2552.9, x1 = 2567.1, z0 = -61.6, z1 = -52.6, m = 5 },
	{ id = "quay_market_stall_3", x0 = 2477.9, x1 = 2492.1, z0 = 100.4, z1 = 110.4, m = 5 },
	{ id = "quay_market_stall_4", x0 = 2510.4, x1 = 2524.6, z0 = 100.4, z1 = 110.4, m = 5 },
	{ id = "quay_sign_market", x0 = 2425.4, x1 = 2445.4, z0 = 49.5, z1 = 50.5, m = 2 },
	{ id = "galleria_coin_fountain", x0 = 2735, x1 = 2775, z0 = 610, z1 = 650, m = 3 },
	-- the stone bridge's east ramp and abutment (the cycle lane itself is BikeLane's), and the dock's way up
	{ id = "quay_stone_bridge", x0 = 2262, x1 = 2394, z0 = -24, z1 = 24, m = 0 },
	{ id = "quay_dock_2", x0 = 2236, x1 = 2310, z0 = 698, z1 = 752, m = 0 },
}
for _, b in BUILDINGS do
	table.insert(RECTS, { id = b.id, x0 = b.x0, x1 = b.x1, z0 = b.z0, z1 = b.z1, m = 2 })
	-- a door's way in: 12 wide, 10 out
	local d = b.door
	local cx, cz = d[1] + d[3] * 5, d[2] + d[4] * 5
	local hx, hz = if d[3] ~= 0 then 5 else 6, if d[4] ~= 0 then 5 else 6
	table.insert(RECTS, { id = b.id .. "_door", x0 = cx - hx, x1 = cx + hx, z0 = cz - hz, z1 = cz + hz, m = 0 })
end

local CIRCLES: { Circle } = {
	{ id = "quay_willow_2", x = 2510, z = 197, r = 22 },
	{ id = "quay_willow_3", x = 2770, z = 130, r = 22 },
	{ id = "quay_willow_4", x = 2735, z = 480, r = 22 },
	{ id = "quay_willow_5", x = 2537, z = 925, r = 22 },
	{ id = "Tree_1304", x = 2471, z = -536, r = 16 },
	{ id = "Tree_1311", x = 2544, z = -535, r = 16 },
	{ id = "Tree_1318", x = 2622, z = -534, r = 16 },
	{ id = "Tree_1325", x = 2695, z = -535, r = 16 },
}

-- the east river wall's land side at z (the coping stands to about here)
function Plan.edge(z: number): number
	local S = Height.STUDS_PER_UNIT
	return (Height.riverCenterU(z / S) + Height.RIVER.halfWidth) * S
end
-- the bunting masts along the quay (Town.Props.Wire_*): one every 100 studs, 17.5 in from the wall
for k = -4, 8 do
	if k ~= 0 then
		local z = k * 100 + (if k < 0 then -50 else 50)
		table.insert(CIRCLES, { id = `Mast{z}`, x = Plan.edge(z) + 17.5, z = z, r = 2 })
	end
end
Plan.SITES = table.freeze({ rects = RECTS, circles = CIRCLES })

-- the two pocket greens this bake lays (x0, x1, z0, z1)
Plan.GREENS = table.freeze({
	south = { 2445, 2866, -602, -468 },
	north = { 2330, 2646, 728, 1098 },
})
Plan.GRATE = 3.4 -- a street tree's grate, square

-- is (x, z) on grass: a green of this bake's or the galleria's lawn (where the galleria's plaza is not over it)?
function Plan.onGrass(x: number, z: number): boolean
	for _, g in Plan.GREENS do
		if x >= g[1] and x <= g[2] and z >= g[3] and z <= g[4] then
			return true
		end
	end
	return x >= 2687.5 and x <= 2872.5 and z >= 205 and z <= 1062.5 and not (z >= 585 and z <= 1037.5)
end

-- the top of the baked ground at (x, z)
function Plan.groundTop(x: number, z: number): number
	local top = Height.at(x, z)
	for _, g in Plan.GROUNDS do
		if x >= g.x0 and x <= g.x1 and z >= g.z0 and z <= g.z1 and g.top > top then
			top = g.top
		end
	end
	return top
end

export type Item = { [string]: any }
export type Patch = { [string]: any }
export type NewTownPlan = {
	items: { Item },
	patches: { Patch },
	dropped: { [string]: number }, -- kind -> how many a site refused
	reasons: { [string]: number }, -- "kind:what was in the way" -> how many
	refused: { Item }, -- { kind, x, z, why }
	counts: { [string]: number },
}

function Plan.plan(): NewTownPlan
	local items: { Item } = {}
	local patches: { Patch } = {}
	local dropped: { [string]: number } = {}
	local reasons: { [string]: number } = {}
	local refused: { Item } = {}
	local counts: { [string]: number } = {}
	local keepOff: { Rect } = {} -- laid ground standing things keep off (the street, the gardens, the court)
	local paths: { { number } } = {} -- laid strips standing things keep off: ax, az, bx, bz, half width
	-- the cycle lane from the bridge's foot to the track (BikeLane)
	table.insert(keepOff, { id = "cyclelane", x0 = 2386, x1 = 2430, z0 = -17.1, z1 = -10.7, m = 0.5 })
	local seed = 52052
	local function rnd(): number
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
	local function facing(fx: number, fz: number): number
		return math.atan2(-fx, -fz)
	end

	-- is a circle of radius r at (x, z) free? (false and what is in the way)
	local function free(x: number, z: number, r: number): (boolean, string)
		local b = Plan.BOX
		if x - r < b[1] or x + r > b[3] or z - r < b[2] or z + r > b[4] then
			return false, "box"
		end
		if x - r < Plan.edge(z) + 5 then
			return false, "river"
		end
		for _, list in { RECTS, keepOff } do
			for _, q in list do
				local m = q.m + r
				if x > q.x0 - m and x < q.x1 + m and z > q.z0 - m and z < q.z1 + m then
					return false, q.id
				end
			end
		end
		for _, c in CIRCLES do
			if (x - c.x) ^ 2 + (z - c.z) ^ 2 < (c.r + r) ^ 2 then
				return false, c.id
			end
		end
		for _, s in paths do
			local ux, uz = s[3] - s[1], s[4] - s[2]
			local l2 = ux * ux + uz * uz
			local t = math.clamp(((x - s[1]) * ux + (z - s[2]) * uz) / l2, 0, 1)
			if (x - s[1] - ux * t) ^ 2 + (z - s[2] - uz * t) ^ 2 < (s[5] + r) ^ 2 then
				return false, "path"
			end
		end
		for _, it in items do
			if (x - it.x) ^ 2 + (z - it.z) ^ 2 < (it.r + r) ^ 2 then
				return false, it.kind
			end
		end
		return true, ""
	end
	local function put(kind: string, x: number, z: number, yaw: number, r: number, extra: { [string]: any }?): Item?
		local ok, why = free(x, z, r)
		if not ok then
			dropped[kind] = (dropped[kind] or 0) + 1
			local key = `{kind}:{string.gsub(why, "[%d_]+$", "")}`
			reasons[key] = (reasons[key] or 0) + 1
			table.insert(refused, { kind = kind, x = x, z = z, why = why })
			return nil
		end
		local it: Item = { kind = kind, x = x, z = z, yaw = yaw, r = r, y = Plan.groundTop(x, z), v = rnd() }
		if extra then
			for k, v in extra do
				it[k] = v
			end
		end
		table.insert(items, it)
		counts[kind] = (counts[kind] or 0) + 1
		return it
	end
	local function rect(name: string, x0: number, x1: number, z0: number, z1: number, on: number, color, material)
		local p: Patch = {
			name = name,
			x0 = x0,
			x1 = x1,
			z0 = z0,
			z1 = z1,
			top = on + Plan.LIFT,
			color = color,
			material = material,
		}
		table.insert(patches, p)
		return p
	end
	-- a straight strip from a to b, w wide
	local function strip(name: string, a: { number }, b: { number }, w: number, top: number, color, material)
		local p: Patch = { name = name, a = a, b = b, w = w, top = top, color = color, material = material }
		table.insert(patches, p)
		if w > 1 then
			table.insert(paths, { a[1], a[2], b[1], b[2], w / 2 + 0.5 })
		end
		return p
	end
	-- a tree: its trunk keeps clear of things (r), its crown of other trees' crowns
	local function tree(x: number, z: number, size: number?, onGrass: boolean?)
		local s = size or (0.85 + rnd() * 0.35)
		for _, it in items do
			if it.kind == "tree" and (x - it.x) ^ 2 + (z - it.z) ^ 2 < (5 * (s + it.size)) ^ 2 then
				dropped.tree = (dropped.tree or 0) + 1
				return nil
			end
		end
		-- (its crown, 4.3 * s round and the second one 2.6 * s off it, clear of the walls)
		for _, b in BUILDINGS do
			local m = 7.5 * s
			if x > b.x0 - m and x < b.x1 + m and z > b.z0 - m and z < b.z1 + m then
				dropped.tree = (dropped.tree or 0) + 1
				reasons["tree:crown"] = (reasons["tree:crown"] or 0) + 1
				return nil
			end
		end
		-- a tree grate (on paving only) lies LIFT over the highest ground under its corners
		local grate = not onGrass
		local top = -math.huge
		for _, c in { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
			local cx, cz = x + c[1] * Plan.GRATE / 2, z + c[2] * Plan.GRATE / 2
			if Plan.onGrass(cx, cz) then
				grate = false
			end
			top = math.max(top, Plan.groundTop(cx, cz))
		end
		return put("tree", x, z, rnd() * math.pi * 2, 2.2, {
			size = s,
			grate = grate,
			grateTop = if grate then top + Plan.LIFT else nil,
		})
	end
	local C = Plan.C

	-- 1. The riverside promenade: flagstones 21..30 in from the river wall, following it; benches looking over the
	-- water with a bin by every other, lamps, and a row of street trees with flower planters between them, each
	-- between the bunting's wires (the masts stand every 100 at 17.5 in, their wires run inland at y 27..35)
	do
		local spans = { { -604, -26 }, { 26, 1100 } }
		for _, sp in spans do
			local z = sp[1]
			while z < sp[2] - 1 do
				local z1 = math.min(z + 50, sp[2])
				strip(
					"Flagstones",
					{ Plan.edge(z) + 25.5, z },
					{ Plan.edge(z1) + 25.5, z1 },
					9,
					20.1 + Plan.LIFT,
					C.flag,
					"Pavement"
				)
				z = z1
			end
		end
		for k = -6, 10 do
			for _, off in { 25, 75 } do
				local z = k * 100 + off
				local e = Plan.edge(z)
				-- bench at the water (back to the town), a bin beside every other one
				if rnd() < 0.85 then
					local b = put("bench", e + 9, z, facing(-1, 0), 3)
					if b and off == 25 then
						put("bin", e + 9, z + 4.2, 0, 1)
					end
				end
				tree(e + 40, z)
			end
			local zl = k * 100 + 50
			put("lamp", Plan.edge(zl) + 12.5, zl + 3, facing(-1, 0), 1.2)
			put("planter", Plan.edge(zl) + 40, zl, rnd() * math.pi, 2.5)
		end
	end

	-- 2. Quay Street, behind the quay row: asphalt from the south green to the north green, kerbs, a two-way cycle
	-- track on its east side (the bridge's cycle lane comes in at its middle: BikeLane), parking bays on its west
	-- side with a few cars, street trees and lamps along the market side
	local STREET = { x0 = 2407, x1 = 2436, z0 = -498, z1 = 612 }
	Plan.STREET = STREET
	Plan.TRACK = { x0 = 2428.6, x1 = 2434.6, line = 0.3 } -- the cycle track and its white edge line on the west
	do
		rect("QuayStreet", STREET.x0, STREET.x1, STREET.z0, STREET.z1, 20.1, C.asphalt, "Asphalt")
		local streetTop = 20.1 + Plan.LIFT
		table.insert(
			keepOff,
			{ id = "street", x0 = STREET.x0, x1 = STREET.x1, z0 = STREET.z0, z1 = STREET.z1, m = 0.5 }
		)
		-- bays: 9 wide (x 2408..2417), 16 long, a white line at each end
		local bays = { -480, -462, -444, -330, -312, 240, 258, 276, 430, 448, 560, 578 }
		local cars =
			{ [-480] = true, [-444] = true, [-312] = true, [258] = true, [276] = true, [448] = true, [578] = true }
		for _, zc in bays do
			for _, e in { -8, 8 } do
				strip(
					"BayLine",
					{ 2408, zc + e },
					{ 2417, zc + e },
					0.3,
					streetTop + Plan.LIFT,
					C.paint,
					"SmoothPlastic"
				)
			end
			if cars[zc] then
				table.insert(items, {
					kind = "car",
					x = 2412.5,
					z = zc,
					yaw = if rnd() < 0.5 then 0 else math.pi,
					r = 8,
					y = streetTop,
					v = rnd(),
				})
				counts.car = (counts.car or 0) + 1
			end
		end
		for z = -470, 600, 54 do
			if math.abs(z) > 34 and math.abs(z - 50) > 10 then
				tree(2441, z)
			end
		end
		for z = -490, 600, 80 do
			if math.abs(z) > 30 then
				put("lamp", 2438.6, z + 27, facing(-1, 0), 1.2)
			end
		end
		-- bike racks where the cycle lane comes off the bridge, and by the shops
		put("rack", 2441, -50, facing(-1, 0), 4, { bikes = 3 })
		put("rack", 2441, 34, facing(-1, 0), 4, { bikes = 2 })
		put("rack", 2441, 405, facing(-1, 0), 4, { bikes = 2 })
		put("sign", 2438, -26, facing(0, -1), 1, { text = "QUAY STREET", sub = "cycle route" })
	end

	-- 3. The market square: benches round the clock tower, a cafe terrace by the stalls, big planters at the
	-- corners, flower beds, lamps, bins and a bike rack
	do
		local tx, tz = 2627.5, 87.5
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			put("bench", tx + d[1] * 27, tz + d[2] * 27, facing(-d[1], -d[2]), 3)
		end
		for i, p in { { 2585, 10 }, { 2598, 26 }, { 2572, 30 }, { 2600, 4 }, { 2560, 14 } } do
			put("cafe", p[1], p[2], rnd() * math.pi, 4, { parasol = i % 2 == 1 })
		end
		for _, p in { { 2449, -104 }, { 2726, -104 }, { 2726, 174 }, { 2449, 174 } } do
			put("planter", p[1], p[2], 0, 4, { big = true })
		end
		for _, p in { { 2680, 10 }, { 2680, 140 }, { 2470, 30 } } do
			put("bed", p[1], p[2], 0, 6, { w = 10, d = 6 })
		end
		for _, p in { { 2444, -110 }, { 2731, -110 }, { 2731, 180 }, { 2590, 180 }, { 2590, -110 } } do
			put("lamp", p[1], p[2], facing(0, 1), 1.2)
		end
		for _, p in { { 2505, -40 }, { 2545, -40 }, { 2500, 90 }, { 2650, 60 } } do
			put("bin", p[1], p[2], 0, 1)
		end
		put("rack", 2700, 60, facing(-1, 0), 4, { bikes = 2 })
		-- a boules court on the square's east side, two benches by it
		rect("BoulesCourt", 2690, 2726, -70, -56, 20.28, C.gravel, "Pebble")
		table.insert(keepOff, { id = "boules", x0 = 2690, x1 = 2726, z0 = -70, z1 = -56, m = 0.5 })
		put("bench", 2700, -78, facing(0, 1), 3)
		put("bench", 2716, -78, facing(0, 1), 3)
	end

	-- 4. The market row: each house a front garden at its door (a picket fence with a gate, flower beds, a brick
	-- path), a hedge along its back, a bench and a planter at its side
	do
		for _, b in BUILDINGS do
			if string.find(b.id, "^quay_bldg_m_") then
				local d = b.door
				local sz = d[4] -- the door's side (+1 north, -1 south)
				local depth = 10
				local zf = if sz > 0 then b.z1 else b.z0 -- the front wall
				local zo = zf + sz * depth -- the fence line
				local x0, x1 = b.x0 + 2, b.x1 - 2
				table.insert(items, {
					kind = "garden",
					x = (x0 + x1) / 2,
					z = (zf + zo) / 2,
					yaw = 0,
					r = 0,
					y = Plan.groundTop(d[1], zo),
					v = rnd(),
					x0 = x0,
					x1 = x1,
					zf = zf,
					zo = zo,
					gate = d[1],
				})
				counts.garden = (counts.garden or 0) + 1
				local z0, z1 = math.min(zf, zo), math.max(zf, zo)
				table.insert(keepOff, { id = b.id .. "_garden", x0 = x0, x1 = x1, z0 = z0, z1 = z1, m = 1 })
				rect(
					"GardenPath",
					d[1] - 1.6,
					d[1] + 1.6,
					z0 + 0.2,
					z1 - 0.2,
					Plan.groundTop(d[1], zo),
					C.brick,
					"Brick"
				)
				-- the hedge behind
				local zb = (if sz > 0 then b.z0 else b.z1) - sz * 6.5
				put("hedge", (b.x0 + b.x1) / 2, zb, 0, 2, { w = b.x1 - b.x0 - 4, d = 2, h = 3 })
				-- a bench and a planter at the side, facing the street
				put("bench", b.x0 - 9, (b.z0 + b.z1) / 2, facing(-1, 0), 3)
				put("planter", b.x1 + 8, zo + sz * 6, 0, 2.5)
				tree(b.x1 + 14, (b.z0 + b.z1) / 2 - sz * 10)
			end
		end
	end

	-- 5. The galleria side: lamps, benches and trees along the promenade path, a park on the lawn with a gazebo,
	-- benches round the fountain, a cafe terrace and planters at the galleria's door, a bike rack
	do
		for z = 200, 580, 120 do
			put("lamp", 2658.5, z, facing(1, 0), 1.2)
			put("lamp", 2686.5, z + 60, facing(-1, 0), 1.2)
		end
		for z = 230, 560, 60 do
			put("bench", 2656, z, facing(1, 0), 3)
			tree(2646, z + 30)
		end
		for z = 260, 560, 120 do
			put("bench", 2692, z, facing(-1, 0), 3)
		end
		-- the park on the lawn
		put("gazebo", 2795, 340, 0, 12)
		for _, a in { 0.5, 2.2, 3.9 } do
			put("bench", 2795 + math.cos(a) * 21, 340 + math.sin(a) * 21, facing(-math.cos(a), -math.sin(a)), 3)
		end
		for _, p in
			{
				{ 2720, 240 },
				{ 2850, 232 },
				{ 2860, 300 },
				{ 2845, 420 },
				{ 2780, 425 },
				{ 2712, 560 },
				{ 2800, 560 },
				{ 2858, 545 },
				{ 2760, 265 },
				{ 2725, 360 },
			}
		do
			tree(p[1], p[2], 0.95 + rnd() * 0.4, true)
		end
		put("picnic", 2830, 480, rnd(), 4)
		put("picnic", 2810, 505, rnd(), 4)
		put("bed", 2752, 405, 0, 6, { w = 12, d = 6 })
		put("bed", 2840, 360, math.pi / 2, 6, { w = 10, d = 5 })
		-- the fountain
		for _, a in { 0.3, 1.9, 3.5, 5.1 } do
			put("bench", 2755 + math.cos(a) * 29, 630 + math.sin(a) * 29, facing(-math.cos(a), -math.sin(a)), 3)
		end
		-- the galleria's door
		put("planter", 2742, 702, 0, 3, { big = true })
		put("planter", 2768, 702, 0, 3, { big = true })
		for _, p in { { 2690, 670 }, { 2702, 688 }, { 2714, 668 }, { 2800, 670 }, { 2814, 688 }, { 2826, 668 } } do
			put("cafe", p[1], p[2], rnd() * math.pi, 4, { parasol = true })
		end
		put("rack", 2672, 640, facing(1, 0), 4, { bikes = 3 })
		for _, p in { { 2660, 596 }, { 2856, 596 }, { 2660, 700 }, { 2856, 700 } } do
			put("lamp", p[1], p[2], facing(0, 1), 1.2)
		end
		-- behind the galleria
		for x = 2672, 2852, 45 do
			tree(x, 1048, 1.0, true)
			put("bench", x + 22, 1040, facing(0, -1), 3)
		end
	end

	-- 6. The east avenue: a flagstone walk from the square's corner to the lawn, an avenue of trees with benches
	do
		strip("AvenueWalk", { 2804, -458 }, { 2804, 204 }, 8, 20.1 + Plan.LIFT, C.flag, "Pavement")
		for z = -440, 190, 38 do
			tree(2793, z)
			tree(2815, z + 19)
		end
		for z = -420, 190, 76 do
			put("bench", 2796.8, z + 9, facing(1, 0), 2.5)
			put("bench", 2811.2, z + 28, facing(-1, 0), 2.5)
		end
		for z = -400, 190, 114 do
			put("lamp", 2798, z, facing(1, 0), 1.2)
		end
		-- between the avenue and the market row
		for _, p in { { 2660, -330 }, { 2700, -380 }, { 2740, -300 }, { 2660, -170 }, { 2720, -200 }, { 2750, -150 } } do
			tree(p[1], p[2])
		end
		put("bed", 2700, -260, 0, 7, { w = 12, d = 7 })
		put("bench", 2688, -272, facing(0, 1), 3)
		put("bench", 2712, -272, facing(0, 1), 3)
		for _, p in { { 2460, -300 }, { 2470, -240 }, { 2610, -200 }, { 2620, -380 }, { 2460, -400 } } do
			tree(p[1], p[2])
		end
		put("rack", 2490, -150, facing(0, -1), 4, { bikes = 2 })
	end

	-- 7. The south green: grass with a worn path across it, a playground, picnic tables under the old trees,
	-- benches and lamps
	do
		local g = Plan.GREENS.south
		rect("SouthGreen", g[1], g[2], g[3], g[4], 20.1, C.grass, "Grass")
		strip("SouthPath", { 2448, -470 }, { 2864, -600 }, 3.6, 20.1 + 2 * Plan.LIFT, C.dirt, "Ground")
		strip("SouthPath", { 2560, -470 }, { 2600, -600 }, 3, 20.1 + 2 * Plan.LIFT, C.dirt, "Ground")
		rect("PlaySand", 2742, 2802, -506, -476, 20.1 + Plan.LIFT, C.sand, "Sand")
		put("swing", 2756, -491, 0, 6)
		put("slide", 2786, -492, math.pi / 2, 6)
		put("bench", 2772, -514, facing(0, 1), 3)
		put("bench", 2815, -490, facing(-1, 0), 3)
		for _, p in { { 2500, -560 }, { 2585, -580 }, { 2660, -575 } } do
			put("picnic", p[1], p[2], rnd(), 4)
		end
		for _, p in { { 2840, -540 }, { 2730, -585 }, { 2500, -490 }, { 2640, -490 } } do
			tree(p[1], p[2], nil, true)
		end
		for x = 2470, 2860, 130 do
			put("lamp", x, -463, facing(0, -1), 1.2)
		end
		put("bin", 2770, -520, 0, 1)
		put("bin", 2595, -470, 0, 1)
	end

	-- 8. The north green: grass with two worn paths crossing, picnic tables, benches, trees, flower beds, lamps
	do
		local g = Plan.GREENS.north
		rect("NorthGreen", g[1], g[2], g[3], g[4], 20.1, C.grass, "Grass")
		strip("NorthPath", { 2334, 732 }, { 2642, 1094 }, 3.6, 20.1 + 2 * Plan.LIFT, C.dirt, "Ground")
		strip("NorthPath", { 2334, 1094 }, { 2642, 732 }, 3.6, 20.1 + 2 * Plan.LIFT, C.dirt, "Ground")
		local function onPath(x: number, z: number): boolean
			for _, s in { { { 2334, 732 }, { 2642, 1094 } }, { { 2334, 1094 }, { 2642, 732 } } } do
				local ax, az, bx, bz = s[1][1], s[1][2], s[2][1], s[2][2]
				local ux, uz = bx - ax, bz - az
				local l = math.sqrt(ux * ux + uz * uz)
				local d = math.abs((x - ax) * uz - (z - az) * ux) / l
				if d < 7 then
					return true
				end
			end
			return false
		end
		for _, p in
			{
				{ 2360, 800 },
				{ 2400, 1060 },
				{ 2440, 760 },
				{ 2600, 790 },
				{ 2620, 1000 },
				{ 2560, 1070 },
				{ 2380, 930 },
				{ 2600, 900 },
				{ 2470, 1010 },
				{ 2350, 1010 },
				{ 2520, 760 },
				{ 2445, 870 },
			}
		do
			if not onPath(p[1], p[2]) then
				tree(p[1], p[2], 0.95 + rnd() * 0.4, true)
			end
		end
		for _, p in { { 2480, 940 }, { 2470, 860 }, { 2400, 960 } } do
			put("picnic", p[1], p[2], rnd(), 4)
		end
		for _, t in { 0.2, 0.4, 0.62, 0.8 } do
			local x, z = 2334 + 308 * t, 732 + 362 * t
			put("bench", x + 6, z - 5, facing(-0.76, 0.65), 3)
			local x2, z2 = 2334 + 308 * t, 1094 - 362 * t
			put("bench", x2 - 6, z2 - 5, facing(0.76, 0.65), 3)
		end
		for _, p in { { 2545, 830 }, { 2400, 850 }, { 2610, 960 } } do
			put("bed", p[1], p[2], rnd() * 0.6, 6, { w = 10, d = 5 })
		end
		for _, p in { { 2340, 740 }, { 2636, 740 }, { 2340, 1086 }, { 2636, 1086 }, { 2500, 913 } } do
			put("lamp", p[1] + (if p[1] < 2500 then 6 else -6), p[2], 0, 1.2)
		end
		put("bin", 2515, 913, 0, 1)
		put("bin", 2375, 745, 0, 1)
		put("bin", 2600, 1085, 0, 1)
		-- between the street's north end and the green
		put("rack", 2441, 640, facing(-1, 0), 4, { bikes = 2 })
		for _, p in { { 2470, 650 }, { 2520, 690 }, { 2630, 660 }, { 2460, 710 } } do
			tree(p[1], p[2])
		end
		put("sign", 2438, 606, facing(0, -1), 1, { text = "NORTH GREEN", sub = "park" })
	end

	-- 9. The quay row's cafes and shops (doors on the riverside): cafe tables at THE TEA ROOM, COPPER KETTLE, WILLOW
	-- BAKERY and THE OLD ANCHOR, flower planters either side of every door
	do
		local cafes = { quay_bldg_e_01 = true, quay_bldg_e_08 = true, quay_bldg_e_11 = true, quay_bldg_e_09 = true }
		for _, b in BUILDINGS do
			if string.find(b.id, "^quay_bldg_e_") then
				local d = b.door
				put("planter", b.x0 - 4.2, d[2] - 8.5, 0, 1.6, { small = true })
				put("planter", b.x0 - 4.2, d[2] + 8.5, 0, 1.6, { small = true })
				if cafes[b.id] then
					for _, dz in { -15, 15 } do
						put("cafe", d[1] - 11, d[2] + dz, rnd() * math.pi, 3.6, { parasol = true })
					end
					put("cafe", d[1] - 22, d[2] + 9, rnd() * math.pi, 3.6, { parasol = false })
				end
			end
		end
	end

	-- 10. Finger posts at the bridge's foot
	put("sign", 2400, 30, facing(-1, 0), 1, { text = "MARKET SQUARE", sub = "GALLERIA" })

	-- 11. What is still bare (no thing within FILL_CLEAR): a tree on a jittered grid, every third with a bench under
	-- it; the market square's middle stays open (the stalls and the clock tower stand in it)
	do
		local k = 0
		for gx = Plan.BOX[1] + 20, Plan.BOX[3] - 8, Plan.FILL_STEP do
			for gz = Plan.BOX[2] + 10, Plan.BOX[4] - 8, Plan.FILL_STEP do
				local x, z = gx + (rnd() - 0.5) * 12, gz + (rnd() - 0.5) * 12
				local open = not (x > 2450 and x < 2725 and z > -100 and z < 170)
				for _, it in items do
					if (x - it.x) ^ 2 + (z - it.z) ^ 2 < Plan.FILL_CLEAR ^ 2 then
						open = false
						break
					end
				end
				if open then
					local grass = Plan.onGrass(x, z)
					local t = tree(x, z, 0.9 + rnd() * 0.45, grass)
					if t then
						k += 1
						if k % 3 == 0 then
							local a = rnd() * math.pi * 2
							put(
								"bench",
								x + math.cos(a) * 5.5,
								z + math.sin(a) * 5.5,
								facing(math.cos(a), math.sin(a)),
								3
							)
						end
					end
				end
			end
		end
	end

	return { items = items, patches = patches, dropped = dropped, reasons = reasons, refused = refused, counts = counts }
end

return Plan
