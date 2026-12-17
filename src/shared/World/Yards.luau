--!strict
-- ReplicatedStorage.Shared.World.Yards
-- The town's lawns and yards (owner D52: "grass and yards more realistic ... Terrain.Decoration stays off"): what the
-- boot terrain's surface is made of column by column, and where the few garden props stand. No new parts in the town
-- bake: the ground is terrain paint (WorldGen/WorldTerrain asks material() for every 4-stud column), the props are
-- their own streamed bake (tools/bake/yards.luau -> Workspace.Expansion.Yards).
--   Ground (most specific first; nil = the plain Grass of before; road paint still wins over all of it):
--     tree foot     bare earth (Ground) within TRUNK_BARE of a tree's trunk, darker LeafyGrass in its shade
--                   (SHADE_PER x the trunk's radius, SHADE_MIN..SHADE_MAX, ragged)
--     yards         round every house (YARD studs past its footprint): a mulched flower bed (Mud) BED deep along
--                   the door side (out of the porch's way), a worn path (Ground) from the door out across the lawn
--                   and, on one side of most houses, a trail round the house to the back; the door side and the
--                   sides mown in STRIPE-wide stripes (Grass / LeafyGrass); the back garden patchy (LeafyGrass
--                   tufts, a few bare spots)
--     fences        uncut grass (LeafyGrass) FENCE_EDGE either side of a fence; inside a yard a border bed (Mud) on
--                   the house's side
--     paths         worn earth (Ground) PATH_EDGE along a footpath's edges; a ragged uncut verge (LeafyGrass)
--                   along the sidewalks
--     everywhere    large soft LeafyGrass patches and a few dry spots (Ground) so the town's grass is not one flat
--                   green (PATCH)
--   Props (bare yards only, never east of EAST_LIMIT: the new town across the bridge is another lane's): flower
--     clumps on the bed, a pair of planters by the door, low hedges down the sides of the door-side lawn, a birdbath
--     and a hose reel in the back garden, now and then a garden gnome. Each keeps CLEAR of roads, lots, houses,
--     trees, poles and fences.
-- Interface:
--   Yards.build(input) -> Layout        input { lots, roads (as generated/Roads), posts = { {x, z, r} }? (trunks and
--                                       poles), fences = { { {x, z} } }?, doors = { [lotId]: {x, z} }? (front doors),
--                                       solids = { {x0, x1, z0, z1} }? (what stands in the town: props keep clear) }
--   Yards.fromTown(town, heightAt?, solids?) -> (doors, solids)   from the town as baked (Workspace.Town / Town.rbxm)
--   Yards.fromData(data, roads, town?, heightAt?) -> Layout   from Shared/Data (lots, the trunk and fence routes) and
--                                       the town (its doors; with heightAt, what stands in it)
--   Yards.material(layout, x, z) -> string?   "LeafyGrass" | "Ground" | "Mud" | nil (plain Grass)
--   Yards.props(layout) -> { Prop }    Prop { yard, kind, x, z, yaw, x0, x1, z0, z1 (its plan box), len?, variant }
--   Yards.yards(layout) -> { Yard };  Yards.COLOURS (terrain colours the town sets for the new materials)
-- Pure; studs, world axes (a lot's footprint w along X, d along Z whatever its facing).

local WalkWay = require("./WalkWay")

local Yards = {}

Yards.CELL = 64
Yards.YARD = 34 -- studs of yard past a house's footprint
Yards.BED = 4.5 -- the flower bed's depth along the door side
Yards.PORCH_HALF = 8.5 -- half the porch's width (no bed under it; the planters stand out in front)
Yards.PORCH_OUT = 6.5 -- how far a porch reaches past the wall
Yards.BED_RETURN = 8 -- how far the bed runs back along each side wall
Yards.DOOR_HALF = 2.4 -- half the worn path from the door
Yards.TRAIL = { 4, 7.5 } -- the side trail round the house: from, to (studs past the side wall)
Yards.STRIPE = 8 -- mown stripe width (two terrain columns)
Yards.TRUNK_BARE = 2.5 -- bare earth past a trunk's radius
Yards.SHADE_PER = 5
Yards.SHADE_MIN = 9
Yards.SHADE_MAX = 18
Yards.TREE_MIN_R = 1.5 -- a post this thick is a tree (thinner: a telephone pole)
Yards.FENCE_EDGE = 3.5
Yards.PATH_EDGE = 2.5
Yards.VERGE = 3
Yards.PATCH = table.freeze({ scale = 70, leafy = 0.2, dryScale = 23, dry = -0.53 })
Yards.CLEAR = 1.5 -- studs a prop keeps from roads, lots, houses, trunks, poles and fences
Yards.SOLID_CLEAR = 0.5 -- studs a prop keeps from anything standing in the town as baked (input.solids)
Yards.EAST_LIMIT = 1700 -- studs: no props east of here (the Quay and the new town over the bridge)
Yards.HOUSES = table.freeze({ house = true, guesthouse = true })
-- lots whose presence means the yard is already furnished (no gnome, birdbath or hose there)
Yards.FURNISHED = table.freeze({
	garden = true,
	backyard_prop = true,
	backyard_pool = true,
	playground = true,
	community_garden = true,
})
-- lots that are ground, not things standing (a prop may stand on them)
Yards.OPEN = table.freeze({
	district_ground = true,
	park = true,
	lawn = true,
	estate_parcel = true,
	cemetery = true,
	sports_field = true,
})
-- the new terrain materials' colours (WorldTerrain MATERIAL_COLORS; Grass stays #8a9f63, Ground #8c7a5d, Mud #6f6450)
Yards.COLOURS = table.freeze({ LeafyGrass = "7a9458" })
-- each prop's plan half size (studs)
Yards.SIZE = table.freeze({
	flowers = 0.8,
	planter = 1.0,
	birdbath = 1.3,
	hose = 1.5,
	gnome = 0.6,
	hedge = 1.2, -- half thickness; its length is the prop's own
})

export type Yard = {
	id: string,
	x: number,
	z: number,
	fx: number,
	fz: number,
	sx: number,
	sz: number,
	hd: number, -- half depth along the facing
	hw: number, -- half width across it
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	seed: number,
	phase: number,
	trail: number, -- 0 none, else the side (+1 / -1 along s) the trail goes round
	furnished: boolean,
	props: boolean,
	house: { number }, -- the house's footprint { x0, x1, z0, z1 }
	door: number, -- the front door's offset across the house (along s) from its centre
}

export type Prop = {
	yard: string,
	kind: string,
	x: number,
	z: number,
	yaw: number,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	len: number?,
	variant: number,
}

type Feature = { kind: string, [string]: any }

export type Layout = {
	cells: { [number]: { Feature } },
	yards: { Yard },
	boxes: { { number } }, -- obstacles for props: { x0, x1, z0, z1, pad } (the yards' houses are in their yards)
	segs: { { number } }, -- obstacle segments: { ax, az, bx, bz, half }
	posts: { { number } },
}

local FACING: { [string]: { number } } = {
	["+Z"] = { 0, 1 },
	["-Z"] = { 0, -1 },
	["+X"] = { 1, 0 },
	["-X"] = { -1, 0 },
}

local function hash(s: string): number
	local h = 2166136261
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end

local function key(i: number, k: number): number
	return (i + 2048) * 4096 + (k + 2048)
end

local function insert(cells: { [number]: { Feature } }, f: Feature, x0: number, x1: number, z0: number, z1: number)
	local C = Yards.CELL
	for i = math.floor(x0 / C), math.floor(x1 / C) do
		for k = math.floor(z0 / C), math.floor(z1 / C) do
			local kk = key(i, k)
			local list = cells[kk]
			if list == nil then
				list = {}
				cells[kk] = list
			end
			table.insert(list, f)
		end
	end
end

-- distance from (x, z) to the segment a-b
local function segDist(x: number, z: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local l2 = dx * dx + dz * dz
	local t = if l2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / l2, 0, 1) else 0
	local px, pz = ax + dx * t, az + dz * t
	return math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
end

-- the signed side of (x, z) from the line a-b (positive: left of a->b)
local function sideOf(x: number, z: number, ax: number, az: number, bx: number, bz: number): number
	return (bx - ax) * (z - az) - (bz - az) * (x - ax)
end

-- road rectangles (axis roads) and segments (free ones), studs
local function roadShapes(roads: { any }): ({ any }, { any })
	local rects, segs = {}, {}
	for _, r in roads do
		local hw = (r.width or 0) / 2
		if r.axis == "x" or r.axis == "z" then
			local a, b = math.min(r.start, r["end"]), math.max(r.start, r["end"])
			if r.axis == "x" then
				table.insert(rects, { kind = r.kind, x0 = a, x1 = b, z0 = r.coord - hw, z1 = r.coord + hw })
			else
				table.insert(rects, { kind = r.kind, x0 = r.coord - hw, x1 = r.coord + hw, z0 = a, z1 = b })
			end
		elseif type(r.start) == "table" and type(r["end"]) == "table" then
			table.insert(
				segs,
				{ kind = r.kind, ax = r.start[1], az = r.start[2], bx = r["end"][1], bz = r["end"][2], half = hw }
			)
		end
	end
	return rects, segs
end

local function lotBox(lot: any): { number }?
	local fp = lot.footprint
	if not fp or not fp.w or not fp.d then
		return nil
	end
	local w, d = math.max(fp.w, 0.5), math.max(fp.d, 0.5)
	return { lot.x - w / 2, lot.x + w / 2, lot.z - d / 2, lot.z + d / 2 }
end

function Yards.build(input: { [string]: any }): Layout
	local cells: { [number]: { Feature } } = {}
	local yards: { Yard } = {}
	local boxes: { { number } } = {}
	local segs: { { number } } = {}
	local Y = Yards.YARD
	local rects, free = roadShapes(input.roads or {})
	local yardOf: { [any]: boolean } = {}
	local doors: { [string]: { number } } = input.doors or {}
	-- yards
	for _, lot in input.lots or {} do
		if not Yards.HOUSES[lot.type] or string.sub(lot.id, 1, 7) == "estate_" then
			continue
		end
		local f = FACING[lot.facing or "+Z"] or FACING["+Z"]
		local fp = lot.footprint
		if not fp then
			continue
		end
		local hx, hz = fp.w / 2, fp.d / 2
		local fx, fz = f[1], f[2]
		local sx, sz = -fz, fx
		local hd = math.abs(fx) * hx + math.abs(fz) * hz
		local hw = math.abs(sx) * hx + math.abs(sz) * hz
		local seed = hash(lot.id)
		local yard: Yard = {
			id = lot.id,
			x = lot.x,
			z = lot.z,
			fx = fx,
			fz = fz,
			sx = sx,
			sz = sz,
			hd = hd,
			hw = hw,
			x0 = lot.x - hx - Y,
			x1 = lot.x + hx + Y,
			z0 = lot.z - hz - Y,
			z1 = lot.z + hz + Y,
			seed = seed,
			phase = (seed % 8),
			trail = if seed % 4 == 0 then 0 elseif seed % 2 == 0 then 1 else -1,
			furnished = false,
			props = lot.x < Yards.EAST_LIMIT,
			house = { lot.x - hx, lot.x + hx, lot.z - hz, lot.z + hz },
			door = 0,
		}
		local door = doors[lot.id]
		if door then
			yard.door = math.clamp((door[1] - lot.x) * sx + (door[2] - lot.z) * sz, -hw + 3, hw - 3)
		end
		yardOf[lot] = true
		table.insert(yards, yard)
		insert(cells, { kind = "yard", yard = yard }, yard.x0, yard.x1, yard.z0, yard.z1)
	end
	-- furnished yards, and the lots as obstacles for props
	for _, lot in input.lots or {} do
		local box = lotBox(lot)
		if box == nil then
			continue
		end
		if Yards.FURNISHED[lot.type] then
			for _, y in yards do
				if lot.x >= y.x0 and lot.x <= y.x1 and lot.z >= y.z0 and lot.z <= y.z1 then
					y.furnished = true
				end
			end
		end
		if not Yards.OPEN[lot.type] and not yardOf[lot] then
			table.insert(boxes, { box[1], box[2], box[3], box[4], Yards.CLEAR })
		end
	end
	-- what stands in the town as baked (walls, steps, porch posts, fences): props keep SOLID_CLEAR of it
	for _, b in input.solids or {} do
		table.insert(boxes, { b[1], b[2], b[3], b[4], Yards.SOLID_CLEAR })
	end
	-- trees: bare foot and shade; every post is an obstacle
	local posts: { { number } } = {}
	for _, p in input.posts or input.trees or {} do
		table.insert(posts, p)
		local r = p[3] or 1
		if r >= Yards.TREE_MIN_R then
			local shade = math.clamp(r * Yards.SHADE_PER, Yards.SHADE_MIN, Yards.SHADE_MAX)
			insert(
				cells,
				{ kind = "tree", x = p[1], z = p[2], bare = r + Yards.TRUNK_BARE, shade = shade },
				p[1] - shade - 2,
				p[1] + shade + 2,
				p[2] - shade - 2,
				p[2] + shade + 2
			)
		end
	end
	-- fences
	for _, line in input.fences or {} do
		for k = 1, #line - 1 do
			local a, b = line[k], line[k + 1]
			local e = Yards.FENCE_EDGE + 1
			insert(
				cells,
				{ kind = "fence", ax = a[1], az = a[2], bx = b[1], bz = b[2] },
				math.min(a[1], b[1]) - e,
				math.max(a[1], b[1]) + e,
				math.min(a[2], b[2]) - e,
				math.max(a[2], b[2]) + e
			)
			table.insert(segs, { a[1], a[2], b[1], b[2], 0.6 })
		end
	end
	-- roads: footpath edges, sidewalk verges; every road an obstacle
	for _, r in rects do
		table.insert(boxes, { r.x0, r.x1, r.z0, r.z1, Yards.CLEAR })
		local e = if r.kind == "path" then Yards.PATH_EDGE elseif r.kind == "concrete" then Yards.VERGE else 0
		if e > 0 then
			insert(cells, {
				kind = if r.kind == "path" then "pathEdge" else "verge",
				x0 = r.x0,
				x1 = r.x1,
				z0 = r.z0,
				z1 = r.z1,
				e = e,
			}, r.x0 - e - 1, r.x1 + e + 1, r.z0 - e - 1, r.z1 + e + 1)
		end
	end
	for _, s in free do
		table.insert(segs, { s.ax, s.az, s.bx, s.bz, s.half })
	end
	return { cells = cells, yards = yards, boxes = boxes, segs = segs, posts = posts }
end

-- What the town as baked says (Workspace.Town in the engine, build/Town.rbxm's root in Lune): every house's front
-- door { x, z } (its Door_front part) and, when `solids` is asked for, the plan box { x0, x1, z0, z1 } of every part
-- that stands up off the ground (STAND over the terrain, its bottom under REACH_UP) and is smaller than SOLID_MAX across: walls, steps, porch
-- posts, fences, hydrants. The trees' mesh parts are left out (their trunks are posts).
Yards.STAND = 0.3
Yards.SOLID_MAX = 120
Yards.REACH_UP = 5 -- studs: a part whose bottom is higher than this over the ground (eaves, signs) is over the props
function Yards.fromTown(
	town: any,
	heightAt: ((number, number) -> number)?,
	solids: boolean?
): ({ [string]: { number } }, { { number } })
	local doors: { [string]: { number } } = {}
	local boxes: { { number } } = {}
	local lots = town and town:FindFirstChild("Lots")
	if lots then
		for _, m in lots:GetChildren() do
			local d = m:FindFirstChild("Door_front", true)
			if d and d:IsA("BasePart") then
				local p = d.CFrame.Position
				doors[m.Name] = { p.X, p.Z }
			end
		end
	end
	if solids and town and heightAt then
		for _, d in town:GetDescendants() do
			if not d:IsA("BasePart") or d.Transparency >= 1 then
				continue
			end
			local m = d.Parent
			if m and string.sub(m.Name, 1, 5) == "Tree_" then
				continue
			end
			local cf, sz = d.CFrame, d.Size
			local hx, hy, hz = sz.X / 2, sz.Y / 2, sz.Z / 2
			local ex = math.abs(cf.XVector.X) * hx + math.abs(cf.YVector.X) * hy + math.abs(cf.ZVector.X) * hz
			local ey = math.abs(cf.XVector.Y) * hx + math.abs(cf.YVector.Y) * hy + math.abs(cf.ZVector.Y) * hz
			local ez = math.abs(cf.XVector.Z) * hx + math.abs(cf.YVector.Z) * hy + math.abs(cf.ZVector.Z) * hz
			if ex * 2 > Yards.SOLID_MAX or ez * 2 > Yards.SOLID_MAX then
				continue
			end
			local c = cf.Position
			local g = heightAt(c.X, c.Z)
			if c.Y + ey > g + Yards.STAND and c.Y - ey < g + Yards.REACH_UP then
				table.insert(boxes, { c.X - ex, c.X + ex, c.Z - ez, c.Z + ez })
			end
		end
	end
	return doors, boxes
end

-- From Shared/Data: the lots, the trunks (WalkWay.posts) and the fence routes; `town` the town as baked (front
-- doors; with `solids`, what stands in it: fromTown).
function Yards.fromData(data: any, roads: { any }, town: any?, heightAt: ((number, number) -> number)?): Layout
	local lots = {}
	for _, lot in data:lots() do
		table.insert(lots, lot)
	end
	local fences = {}
	local ok, registry = pcall(function()
		return data:routes()
	end)
	if ok and registry then
		for _, r in registry:all() do
			if r.kind == "fence" and r.points and #r.points >= 2 then
				local line = {}
				for _, p in r.points do
					table.insert(line, { p.x, p.z })
				end
				table.insert(fences, line)
			end
		end
	end
	for _, lot in lots do
		if lot.type == "fence_run" and lot.footprint then
			local b = lotBox(lot)
			if b then
				local x0, x1, z0, z1 = b[1], b[2], b[3], b[4]
				if x1 - x0 >= z1 - z0 then
					table.insert(fences, { { x0, lot.z }, { x1, lot.z } })
				else
					table.insert(fences, { { lot.x, z0 }, { lot.x, z1 } })
				end
			end
		end
	end
	local doors, solids = Yards.fromTown(town, heightAt, heightAt ~= nil)
	return Yards.build({
		lots = lots,
		roads = roads,
		posts = WalkWay.posts(data),
		fences = fences,
		doors = doors,
		solids = solids,
	})
end

function Yards.yards(layout: Layout): { Yard }
	return layout.yards
end

local noise = math.noise

-- a yard's own say: nil when (x, z) is not in its yard
local function yardMaterial(y: Yard, x: number, z: number): (string?, boolean)
	local dx, dz = x - y.x, z - y.z
	local u = dx * y.fx + dz * y.fz
	local v = dx * y.sx + dz * y.sz
	local du, dv = math.abs(u) - y.hd, math.abs(v) - y.hw -- (past the door/back wall, past the side walls)
	if du <= 0 and dv <= 0 then
		return nil, true -- under the house
	end
	if math.max(du, dv) > Yards.YARD then
		return nil, false
	end
	local jitter = noise(x / 7, z / 7, (y.seed % 97) / 13) * 1.6
	if u > y.hd then
		-- the door side
		local out = u - y.hd
		local off = math.abs(v - y.door)
		if off <= Yards.DOOR_HALF + jitter * 0.5 then
			return "Ground", true -- the worn path from the door
		end
		if out <= Yards.BED + jitter and off >= Yards.DOOR_HALF + 1 and math.abs(v) <= y.hw + 0.5 then
			return "Mud", true -- the flower bed along the front (its middle under the porch)
		end
	elseif u > y.hd - Yards.BED_RETURN and math.abs(v) > y.hw and math.abs(v) - y.hw <= Yards.BED + jitter * 0.5 then
		return "Mud", true -- the bed turning the front corners
	end
	-- the trail round one side to the back
	if y.trail ~= 0 then
		local sv = v * y.trail - y.hw
		if
			sv >= Yards.TRAIL[1] + jitter * 0.4
			and sv <= Yards.TRAIL[2] + jitter * 0.4
			and u >= -y.hd - 8
			and u <= y.hd + 3
		then
			return "Ground", true
		end
	end
	if u < -y.hd then
		-- the back garden: patchy
		local n = noise(x / 19, z / 19, (y.seed % 89) / 7 + 0.5)
		if n > 0.16 then
			return "LeafyGrass", true
		elseif n < -0.42 then
			return "Ground", true
		end
		return nil, true
	end
	-- the door side and the sides: mown stripes across the lawn (running out from the house)
	local band = math.floor((v + y.phase) / Yards.STRIPE)
	return if band % 2 == 0 then "LeafyGrass" else nil, true
end

function Yards.material(layout: Layout, x: number, z: number): string?
	local C = Yards.CELL
	local list = layout.cells[key(math.floor(x / C), math.floor(z / C))]
	local shade, fence, edge, verge = false, false, false, false
	local yard: Yard? = nil
	local fenceBed: Feature? = nil
	if list then
		for _, f in list do
			local kind = f.kind
			if kind == "tree" then
				local d = math.sqrt((x - f.x) ^ 2 + (z - f.z) ^ 2)
				if d <= f.bare then
					return "Ground"
				end
				if d <= f.shade + noise(x / 6, z / 6, 3.3) * 3 then
					shade = true
				end
			elseif kind == "yard" then
				if x >= f.yard.x0 and x <= f.yard.x1 and z >= f.yard.z0 and z <= f.yard.z1 then
					yard = f.yard
				end
			elseif kind == "fence" then
				local d = segDist(x, z, f.ax, f.az, f.bx, f.bz)
				if d <= Yards.FENCE_EDGE then
					fence = true
					if d <= 3 and fenceBed == nil then
						fenceBed = f -- (inside a yard: a border bed on the house's side)
					end
				end
			elseif kind == "pathEdge" or kind == "verge" then
				local ox = math.max(f.x0 - x, 0, x - f.x1)
				local oz = math.max(f.z0 - z, 0, z - f.z1)
				local o = math.max(ox, oz)
				if o > 0 and o <= f.e then
					if kind == "pathEdge" then
						edge = true
					elseif noise(x / 23, z / 23, 7.7) > -0.1 then
						verge = true
					end
				end
			end
		end
	end
	if yard then
		local fb = fenceBed
		if fb then
			local sHouse = sideOf(yard.x, yard.z, fb.ax, fb.az, fb.bx, fb.bz)
			local sHere = sideOf(x, z, fb.ax, fb.az, fb.bx, fb.bz)
			if sHouse * sHere > 0 then
				return "Mud"
			end
		end
		local m, inside = yardMaterial(yard, x, z)
		if m == "Mud" or m == "Ground" then
			return m
		end
		if fence or shade then
			return "LeafyGrass"
		end
		if inside then
			return m
		end
	end
	if fence or shade then
		return "LeafyGrass"
	end
	if edge then
		return "Ground"
	end
	if verge then
		return "LeafyGrass"
	end
	local p = Yards.PATCH
	local n = noise(x / p.scale, z / p.scale, 0.37)
	if n > p.leafy then
		return "LeafyGrass"
	end
	if n < 0 and noise(x / p.dryScale, z / p.dryScale, 4.71) < p.dry then
		return "Ground"
	end
	return nil
end

-- ------------------------------------------------------------------------------------------------ props

-- distance between the segment a-b and the box (0 when they touch)
local function segBoxDist(
	ax: number,
	az: number,
	bx: number,
	bz: number,
	x0: number,
	x1: number,
	z0: number,
	z1: number
): number
	-- Liang-Barsky: does the segment cross the box?
	local t0, t1 = 0, 1
	local dx, dz = bx - ax, bz - az
	local crosses = true
	for _, e in { { -dx, ax - x0 }, { dx, x1 - ax }, { -dz, az - z0 }, { dz, z1 - az } } do
		local pp, q = e[1], e[2]
		if pp == 0 then
			if q < 0 then
				crosses = false
				break
			end
		else
			local r = q / pp
			if pp < 0 then
				t0 = math.max(t0, r)
			else
				t1 = math.min(t1, r)
			end
			if t0 > t1 then
				crosses = false
				break
			end
		end
	end
	if crosses then
		return 0
	end
	local best = math.huge
	for _, c in { { x0, z0 }, { x1, z0 }, { x0, z1 }, { x1, z1 } } do
		best = math.min(best, segDist(c[1], c[2], ax, az, bx, bz))
	end
	for _, c in { { ax, az }, { bx, bz } } do
		local ox = math.max(x0 - c[1], 0, c[1] - x1)
		local oz = math.max(z0 - c[2], 0, c[2] - z1)
		best = math.min(best, math.sqrt(ox * ox + oz * oz))
	end
	return best
end

local function boxHits(layout: Layout, x0: number, x1: number, z0: number, z1: number, pad: number): boolean
	for _, b in layout.boxes do
		local bp = b[5] or pad
		if x1 + bp > b[1] and x0 - bp < b[2] and z1 + bp > b[3] and z0 - bp < b[4] then
			return true
		end
	end
	local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
	local reach = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2) / 2
	for _, p in layout.posts do
		if math.abs(p[1] - cx) <= reach + p[3] + pad and math.abs(p[2] - cz) <= reach + p[3] + pad then
			-- nearest point of the box to the post
			local nx = math.clamp(p[1], x0, x1)
			local nz = math.clamp(p[2], z0, z1)
			if math.sqrt((p[1] - nx) ^ 2 + (p[2] - nz) ^ 2) < p[3] + pad then
				return true
			end
		end
	end
	for _, s in layout.segs do
		if segBoxDist(s[1], s[2], s[3], s[4], x0, x1, z0, z1) < s[5] + pad then
			return true
		end
	end
	return false
end

-- a point in a yard's frame (u out of the door, v across) -> world
local function at(y: Yard, u: number, v: number): (number, number)
	return y.x + y.fx * u + y.sx * v, y.z + y.fz * u + y.sz * v
end

-- world yaw (Roblox, about +Y) that turns a model's -Z front to face along (dx, dz)
local function yawToward(dx: number, dz: number): number
	return math.atan2(-dx, -dz)
end

-- may a prop whose plan box is x0..x1, z0..z1 stand in yard y (CLEAR of everything, and of the props so far)?
local function fits(
	layout: Layout,
	y: Yard,
	out: { Prop },
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	byWall: boolean?
): boolean
	if boxHits(layout, x0, x1, z0, z1, Yards.CLEAR) then
		return false
	end
	-- the houses: its own yard's house, by its walls, may be nearer than CLEAR (never inside)
	for _, o in layout.yards do
		local b = o.house
		local pad = if o == y and byWall then 0.5 else Yards.CLEAR
		if x1 + pad > b[1] and x0 - pad < b[2] and z1 + pad > b[3] and z0 - pad < b[4] then
			return false
		end
	end
	for _, p in out do
		if x1 + 0.4 > p.x0 and x0 - 0.4 < p.x1 and z1 + 0.4 > p.z0 and z0 - 0.4 < p.z1 then
			return false
		end
	end
	return true
end

local function tryProp(
	layout: Layout,
	out: { Prop },
	y: Yard,
	kind: string,
	x: number,
	z: number,
	yaw: number,
	variant: number,
	byWall: boolean?
): boolean
	local h = Yards.SIZE[kind] or 1
	local x0, x1, z0, z1 = x - h, x + h, z - h, z + h
	if not fits(layout, y, out, x0, x1, z0, z1, byWall) then
		return false
	end
	table.insert(
		out,
		{ yard = y.id, kind = kind, x = x, z = z, yaw = yaw, x0 = x0, x1 = x1, z0 = z0, z1 = z1, variant = variant }
	)
	return true
end

function Yards.props(layout: Layout): { Prop }
	local out: { Prop } = {}
	for _, y in layout.yards do
		if not y.props then
			continue
		end
		local s = y.seed
		local facingYaw = yawToward(y.fx, y.fz)
		-- flower clumps along the bed, both sides of the porch
		local bedU = y.hd + Yards.BED * 0.5
		local k = 0
		for _, sgn in { -1, 1 } do
			local v = y.door + sgn * (Yards.PORCH_HALF + 1.2)
			while v * sgn <= y.hw - 1.2 do
				local x, z = at(y, bedU, v)
				if tryProp(layout, out, y, "flowers", x, z, facingYaw, (s // 7 + k) % 5, true) then
					k += 1
				end
				v += sgn * 3.2
			end
		end
		-- planters either side of the worn path, out past the porch
		for _, sgn in { -1, 1 } do
			local x, z = at(y, y.hd + Yards.PORCH_OUT + 1.5, y.door + sgn * (Yards.DOOR_HALF + 2.2))
			tryProp(layout, out, y, "planter", x, z, facingYaw, (s // 3) % 3, true)
		end
		-- low hedges down the sides of the door-side lawn
		for _, sgn in { -1, 1 } do
			local v = sgn * (y.hw + 2)
			local u0, u1 = y.hd + 3, y.hd + 3 + 18
			-- shorten from the far end until it clears
			while u1 - u0 >= 8 do
				local ax, az = at(y, u0, v)
				local bx, bz = at(y, u1, v)
				local h = Yards.SIZE.hedge
				local x0, x1 = math.min(ax, bx) - h, math.max(ax, bx) + h
				local z0, z1 = math.min(az, bz) - h, math.max(az, bz) + h
				if fits(layout, y, out, x0, x1, z0, z1, false) then
					table.insert(out, {
						yard = y.id,
						kind = "hedge",
						x = (ax + bx) / 2,
						z = (az + bz) / 2,
						yaw = yawToward(bx - ax, bz - az),
						x0 = x0,
						x1 = x1,
						z0 = z0,
						z1 = z1,
						len = u1 - u0,
						variant = 0,
					})
					break
				end
				u1 -= 4
			end
		end
		if y.furnished then
			continue
		end
		-- the back garden: a birdbath out in the lawn, a hose reel by the back corner, sometimes a gnome
		local side = if y.trail ~= 0 then y.trail else 1
		for _, spot in { { -y.hd - 14, side * (y.hw * 0.3) }, { -y.hd - 10, -side * (y.hw * 0.4) }, { -y.hd - 18, 0 } } do
			local x, z = at(y, spot[1], spot[2])
			if tryProp(layout, out, y, "birdbath", x, z, 0, 0) then
				break
			end
		end
		for _, sg in { side, -side } do
			-- against the side wall, facing out (its coil of hose lies on the lawn in front of it)
			local x, z = at(y, -y.hd + 2.5, sg * (y.hw + Yards.SIZE.hose + 0.6))
			if tryProp(layout, out, y, "hose", x, z, yawToward(sg * y.sx, sg * y.sz), 0, true) then
				break
			end
		end
		if s % 3 == 0 then
			-- by the bed's end, looking out at the street
			local x, z = at(y, y.hd + Yards.BED + 1.2, -side * (y.hw - 1.5))
			tryProp(layout, out, y, "gnome", x, z, facingYaw, s % 2, true)
		end
	end
	return out
end

return Yards
