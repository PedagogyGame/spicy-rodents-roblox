--!strict
-- tests/lib/TreeFit: every tree's climbing routes against the wood that is drawn for them (BRIEF_ADDENDUM D56, owner
-- 2026-12-19: "make the branches, on some trees work better ... make sure the mechanics work for the trees"; climbing
-- a trunk the squirrel sank into the bark, a squirrel stuck in a fork). Pure Lune over Shared/Data; studs.
--
-- THE DRAWN WOOD, per tree, as tubes (centre line, radius) and boxes:
--   * the town's route-true trees (the 95 harvested, the D32 reshaped with their grown boughs, the planted P2 with its
--     own Model): data/art/tree_wood.json (tools/blender/trees/export_wood.py replays treegen.py's planning of the
--     uploaded Models: trunk, leader, boughs hung under their feet lines, decor limbs, roots, side branches); a planted
--     copy without a Model of its own (P1, P3) wears its source's, moved;
--   * the woods (D34) and the climbs (D35): their Models are built round the template by tools/blender/trees/grove.py's
--     rules, so the wood is those rules: the trunk tube scale x max(0.8, r (1 - 0.48 t)), each bough a tube hung under
--     its feet line, scale x the species' boughR (WOODS_BOUGH, from grove.py SPECIES) from its start to its tip; a
--     climb's trunk is what its own bake draws (CLIMB_DRAWN: a plain cylinder, Lookout Hill's conifers'
--     max(0.3, 0.06 w), the sky lift's oaks and apples max(0.3, 0.06 crown), the crown's middle of the seeded range);
--   * the hollow trees' outsides: their shells' skin pieces (Shared/World/HollowLayout: the staves past the bark, D47);
--   * the branch-nook spurs: Client/World/BranchNookArt's four pieces under the feet line.
-- WHERE THE SQUIRREL IS DRAWN: on a bough, its feet as Client SquirrelVisual draws them (Routes/Motion.visualPose, and
-- on a bough's first fifth SquirrelVisual.junctionT's point on the bough's own top line); up a trunk, the feet point
-- with the paws gripping (visualPose less the pad SquirrelVisual pulls back), all round the trunk (BEARINGS).
-- WHAT IS MEASURED (TreeFit.check(fit) -> Report; every number in studs):
--   per walk (a bough, bridge, lookout or spur; nooks and hangouts for the wood they run into only):
--     deep     how far the body (BODY over the feet) is inside wood that is not the walk's own bough (another bough,
--              the trunk past the fork, a leader, a side branch, another tree), the most, and `deepRun`, the length
--              walked with it over C.deep
--     float    how far the feet stand over the walk's own bark (+) or in it (-) (`floatRun`: walked over C.float,
--              `sinkRun`: walked under -C.float); a feet point over no wood of its own counts as floating
--     pastTip  how far the walk goes on past the wood under it, at its end
--     steep    walked at more than C.upright degrees (past the fork): run straight up, level-bodied
--     house / wire / tree   walked inside a building's box (World/Colliders), within C.wire of a wire, in another
--              tree's wood
--     crossings  forks where two walks of the tree pass within C.cross of each other inside the trunk's wood
--   per trunk climb:
--     climb    the drawn bark's radius less where the paws are (+: the body sinks into the bark, -: it floats), as the
--              mean round the trunk at each height: `climbWorst` the worst height, `climbRun` the height climbed with it
--              over C.climb; `climbRound` the worst single bearing (a leaning trunk's bark is an ellipse level)
--     forkBlock  the share of the climb (heights x bearings) where the paws are inside a bough's or the leader's wood
--     fork / forkRun  on the stretch drawn at the fork (TreeFit.forkT: Motion's clearance fifth, or until the bough is
--              clear of the trunk), how deep the drawn body is in any wood, and the length with it over C.deep
--   a tree's `score`: the studs of its routes that fail (deepRun + floatRun + sinkRun + pastTip + steep + house + wire
--     + tree + forkRun runs, the climbRun, 2 per crossing): TreeFit.rank orders the trees worst first.
-- Interface: TreeFit.build(data, opts?) -> Fit; TreeFit.check(fit) -> Report; TreeFit.rank(report) -> { TreeRep };
--   TreeFit.C; TreeFit.stashes(fit) -> { StashRep } (the knot-holes against the bark they sit in)
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Colliders = require("@shared/World/Colliders")
local Height = require("@shared/World/Height")
local Motion = require("@shared/Routes/Motion")
local SquirrelVisual = require("@shared/Movement/SquirrelVisual")
local BranchNooks = require("@shared/World/BranchNooks")

local TreeFit = {}

TreeFit.C = table.freeze({
	deep = 0.5, -- X: a body this far inside wood not its own fails
	float = 0.5, -- Y: feet this far over (or in) their own bark fail
	climb = 0.3, -- Z: the climb's paws this far off the drawn bark (mean round the trunk) fail
	body = 0.6, -- the body's middle over the feet (the probe for wood in the way)
	upright = 75, -- degrees: a stretch steeper than this is run straight up, level-bodied (the harvest's boughs leave at 54)
	wire = 0.5, -- a walk's feet this near a wire's line run through it
	cross = 1.2, -- Motion.C.autoSwitchGap (st 0.48): two walks this near switch on their own
	fanGap = 1.5, -- studs: walks leaving a trunk this near each other leave it at one spot (D57)
	fanOut = 0.19, -- a walk's way out of the trunk: its start -> its point at this t, level (rebuildCanopyForks)
	step = 0.5, -- studs between the points measured along a walk
	climbStep = 1.0, -- studs of height between the climb's rings
	bearings = 16,
	cell = 6,
})
local C = TreeFit.C

-- tools/blender/trees/grove.py SPECIES boughR (studs at scale 1: where a bough leaves, at its tip)
TreeFit.WOODS_BOUGH = table.freeze({
	oak = { 2.8, 1.0 },
	elm = { 2.6, 0.9 },
	beech = { 2.8, 1.0 },
	white_oak = { 1.25, 0.5 },
	pin_oak = { 1.0, 0.45 },
	walnut = { 1.15, 0.5 },
	hickory = { 1.0, 0.45 },
	chestnut = { 1.25, 0.5 },
	hazel = { 0.6, 0.3 },
	white_pine = { 0.55, 0.25 },
	spruce = { 0.5, 0.22 },
	fir = { 0.45, 0.2 },
	red_pine = { 0.55, 0.25 },
})

type V = { x: number, y: number, z: number }
export type Seg = {
	ax: number,
	ay: number,
	az: number,
	bx: number,
	by: number,
	bz: number,
	ra: number,
	rb: number,
	tree: number,
	limb: string, -- "trunk", "route<id>", "leader", "root", "decor", "side", "spur<id>", "climb"
	kind: string,
}
export type Box = {
	cx: number,
	cy: number,
	cz: number,
	xv: { number },
	yv: { number },
	zv: { number },
	h: { number },
	tree: number,
}
export type Tree = {
	n: number,
	label: string,
	source: string, -- "art" | "art copy" | "woods" | "climb"
	trunk: number,
	walks: { number }, -- the bough, bridge and lookout routes (its canopy forks) and spurs
	crooks: { number }, -- nooks and hangouts
	hollow: string?,
	segs: { number },
	boxes: { number },
	art: string?, -- "v2", "v1 (held)", "grove", "bake"
	drawnTop: number?, -- a climb's: the top of the trunk its bake draws (over it the climb is in the crown)
}
export type Fit = {
	data: any,
	reg: any,
	world: any,
	trees: { Tree },
	segs: { Seg },
	boxes: { Box },
	grid: { [string]: { number } },
	boxGrid: { [string]: { number } },
	wires: { [string]: { { number } } },
	colliders: any,
	treeOf: { [number]: number }, -- route id -> tree
	nooks: any,
}

local function key(x: number, y: number, z: number): string
	return `{x},{y},{z}`
end

local function cellOf(v: number): number
	return math.floor(v / C.cell)
end

local function addSeg(fit: Fit, s: Seg): number
	table.insert(fit.segs, s)
	local i = #fit.segs
	local pad = math.max(s.ra, s.rb) + 1.5
	for cx = cellOf(math.min(s.ax, s.bx) - pad), cellOf(math.max(s.ax, s.bx) + pad) do
		for cy = cellOf(math.min(s.ay, s.by) - pad), cellOf(math.max(s.ay, s.by) + pad) do
			for cz = cellOf(math.min(s.az, s.bz) - pad), cellOf(math.max(s.az, s.bz) + pad) do
				local k = key(cx, cy, cz)
				local cell = fit.grid[k]
				if not cell then
					cell = {}
					fit.grid[k] = cell
				end
				table.insert(cell, i)
			end
		end
	end
	return i
end

local function addBox(fit: Fit, b: Box): number
	table.insert(fit.boxes, b)
	local i = #fit.boxes
	local r = math.sqrt(b.h[1] ^ 2 + b.h[2] ^ 2 + b.h[3] ^ 2) + 1.5
	for cx = cellOf(b.cx - r), cellOf(b.cx + r) do
		for cy = cellOf(b.cy - r), cellOf(b.cy + r) do
			for cz = cellOf(b.cz - r), cellOf(b.cz + r) do
				local k = key(cx, cy, cz)
				local cell = fit.boxGrid[k]
				if not cell then
					cell = {}
					fit.boxGrid[k] = cell
				end
				table.insert(cell, i)
			end
		end
	end
	return i
end

-- a tube's signed distance at p (a cone between two balls, taken along the axis)
local function sdSeg(s: Seg, px: number, py: number, pz: number): number
	local abx, aby, abz = s.bx - s.ax, s.by - s.ay, s.bz - s.az
	local apx, apy, apz = px - s.ax, py - s.ay, pz - s.az
	local l2 = abx * abx + aby * aby + abz * abz
	local t = if l2 > 1e-12 then math.clamp((apx * abx + apy * aby + apz * abz) / l2, 0, 1) else 0
	local dx, dy, dz = apx - abx * t, apy - aby * t, apz - abz * t
	return math.sqrt(dx * dx + dy * dy + dz * dz) - (s.ra + (s.rb - s.ra) * t)
end

local function sdBox(b: Box, px: number, py: number, pz: number): number
	local dx, dy, dz = px - b.cx, py - b.cy, pz - b.cz
	local q1 = math.abs(dx * b.xv[1] + dy * b.xv[2] + dz * b.xv[3]) - b.h[1]
	local q2 = math.abs(dx * b.yv[1] + dy * b.yv[2] + dz * b.yv[3]) - b.h[2]
	local q3 = math.abs(dx * b.zv[1] + dy * b.zv[2] + dz * b.zv[3]) - b.h[3]
	local o = math.sqrt(math.max(q1, 0) ^ 2 + math.max(q2, 0) ^ 2 + math.max(q3, 0) ^ 2)
	return o + math.min(math.max(q1, q2, q3), 0)
end

-- the nearest wood at p that `want(seg)` accepts: (signed distance, seg index or nil); boxes count as `boxTree`'s
local function sdAt(
	fit: Fit,
	px: number,
	py: number,
	pz: number,
	want: (Seg) -> boolean,
	boxTree: number?
): (number, number?)
	local k = key(cellOf(px), cellOf(py), cellOf(pz))
	local best, bi = 1.5, nil
	local cell = fit.grid[k]
	if cell then
		for _, i in cell do
			local s = fit.segs[i]
			if want(s) then
				local d = sdSeg(s, px, py, pz)
				if d < best then
					best, bi = d, i
				end
			end
		end
	end
	if boxTree then
		local bc = fit.boxGrid[k]
		if bc then
			for _, i in bc do
				local b = fit.boxes[i]
				if b.tree == boxTree then
					local d = sdBox(b, px, py, pz)
					if d < best then
						best, bi = d, nil
					end
				end
			end
		end
	end
	return best, bi
end

-- TreeFit.woodAt(fit, tree, x, y, z, own): the nearest drawn wood at a point that is not the limb `own` (any tree's
-- tubes but the nooks' spurs, which are laid over the walks, the tree's own hollow shell): (signed distance, what)
-- (D57: where a bough's walk is clear of the others)
function TreeFit.woodAt(fit: Fit, tree: Tree, x: number, y: number, z: number, own: string): (number, string?)
	local d, si = sdAt(fit, x, y, z, function(s: Seg): boolean
		return s.limb ~= own and s.kind ~= "spur"
	end, tree.n)
	return d, if si then fit.segs[si].limb else nil
end

-- a polyline tube (points and radii) as segs
local function addTube(fit: Fit, tree: Tree, limb: string, kind: string, pts: { { number } }, rs: { number })
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		table.insert(
			tree.segs,
			addSeg(fit, {
				ax = a[1],
				ay = a[2],
				az = a[3],
				bx = b[1],
				by = b[2],
				bz = b[3],
				ra = rs[i],
				rb = rs[i + 1],
				tree = tree.n,
				limb = limb,
				kind = kind,
			})
		)
	end
end

-- the unit "up" square to a direction, in its vertical plane (treegen perp_up)
local function perpUp(tx: number, ty: number, tz: number): (number, number, number)
	local l = math.sqrt(tx * tx + ty * ty + tz * tz)
	if l < 1e-9 then
		return 0, 1, 0
	end
	tx, ty, tz = tx / l, ty / l, tz / l
	local ux, uy, uz = -ty * tx, 1 - ty * ty, -ty * tz
	local ul = math.sqrt(ux * ux + uy * uy + uz * uz)
	if ul < 1e-6 then
		return 1, 0, 0
	end
	return ux / ul, uy / ul, uz / ul
end

local function liftOf(route: any): number
	return route.visualOffset
		or (if route.kind == "lookout" then Motion.C.visualLookoutLift else Motion.C.visualBranchLift)
end

-- a bough hung under its feet line (grove.py, treegen.py): radius r0 at its start to r1 at its tip
local function hungTube(fit: Fit, tree: Tree, route: any, r0: number, r1: number, limb: string, kind: string)
	local reg = fit.reg
	local n = math.max(4, math.ceil(route.length / 1.5))
	local lift = liftOf(route)
	local pts, rs = {}, {}
	for i = 0, n do
		local u = i / n
		local p = reg:pointAt(route, u)
		local tg = reg:tangentAt(route, math.clamp(u, 0.001, 0.999))
		local ux, uy, uz = perpUp(tg.x, tg.y, tg.z)
		local r = r0 + (r1 - r0) * u
		table.insert(pts, { p.x - ux * r, p.y + lift - uy * r, p.z - uz * r })
		table.insert(rs, r)
	end
	addTube(fit, tree, limb, kind, pts, rs)
end

-- the climbs' trunks as their own bakes draw them (tools/bake/skylift/Approach conifer, Countryside tree): radius,
-- bottom and top over the ground; nil for a climb this file does not know
function TreeFit.climbDrawn(cl: any): { r: number, top: number }?
	if cl.label == "LOOKOUT CONIFER" then
		-- (the climb is 0.75 h tall: h = height / 0.75; w = 2 reach)
		local h = cl.climb.trunk.height / 0.75
		local w = 2 * (cl.reach or 4)
		return { r = math.max(0.3, w * 0.06), top = h * 0.22 + 1 }
	elseif cl.label == "HEDGEROW OAK" then
		-- h 18-24, crown 12-16 (seeded in the bake's order): the middle of each
		return { r = math.max(0.3, 14 * 0.06), top = 21 * 0.6 + 0.3 }
	elseif cl.label == "ORCHARD APPLE" then
		return { r = math.max(0.3, 7.75 * 0.06), top = 10 * 0.6 + 0.3 }
	end
	return nil
end

-- TreeFit.build(data, opts?): the drawn wood of every tree. opts.wood: the decoded tree_wood.json (default the file);
-- opts.only: a set of labels or trunk ids to build (default all)
function TreeFit.build(data: any, opts: { wood: any?, skipWoods: boolean? }?): Fit
	local o = opts or {}
	local reg = data:routes()
	reg:loadAll()
	local fit: Fit = {
		data = data,
		reg = reg,
		world = { registry = reg },
		trees = {},
		segs = {},
		boxes = {},
		grid = {},
		boxGrid = {},
		wires = {},
		colliders = Colliders.fromData(data),
		treeOf = {},
		nooks = BranchNooks.new(data:module("BranchNooks") :: any),
	}
	local forksOf: { [number]: { number } } = {}
	-- (the world SquirrelVisual reads: the registry, and the canopy forks by branch for junctionT)
	local forkOf: { [number]: any } = {}
	for _, rec in data:forks() do
		for _, f in rec.forks do
			forkOf[f.branch] = { trunk = rec.trunk, branch = f.branch }
		end
	end
	fit.world.graph = {
		forkOf = function(_self: any, id: number): any
			return forkOf[id]
		end,
	}
	for _, rec in data:forks() do
		local list = forksOf[rec.trunk] or {}
		for _, f in rec.forks do
			table.insert(list, f.branch)
		end
		forksOf[rec.trunk] = list
	end
	local hollowOf: { [number]: any } = {}
	for _, h in (data:module("HollowTrees") :: any).hollows or {} do
		if h.trunk then
			hollowOf[h.trunk] = h
		end
	end
	local function newTree(label: string, source: string, trunk: number, art: string?): Tree
		local tree: Tree = {
			n = #fit.trees + 1,
			label = label,
			source = source,
			trunk = trunk,
			walks = {},
			crooks = {},
			segs = {},
			boxes = {},
			art = art,
		}
		table.insert(fit.trees, tree)
		fit.treeOf[trunk] = tree.n
		for _, b in forksOf[trunk] or {} do
			local r = reg:get(b)
			if r and r.kind ~= "trunk" then
				table.insert(tree.walks, b)
				fit.treeOf[b] = tree.n
			end
		end
		for _, p in fit.nooks:tree(trunk) do
			fit.treeOf[p.route] = tree.n
			if p.kind == "spur" then
				table.insert(tree.walks, p.route)
			else
				table.insert(tree.crooks, p.route)
			end
		end
		local h = hollowOf[trunk]
		if h then
			tree.hollow = h.id
			for _, pc in h.parts or {} do
				if pc.skin then
					local xv, yv = pc.xv, pc.yv
					local zv = {
						xv[2] * yv[3] - xv[3] * yv[2],
						xv[3] * yv[1] - xv[1] * yv[3],
						xv[1] * yv[2] - xv[2] * yv[1],
					}
					table.insert(
						tree.boxes,
						addBox(fit, {
							cx = pc.p[1],
							cy = pc.p[2],
							cz = pc.p[3],
							xv = xv,
							yv = yv,
							zv = zv,
							h = { pc.size[1] / 2, pc.size[2] / 2, pc.size[3] / 2 },
							tree = tree.n,
						})
					)
				end
			end
		end
		return tree
	end
	local function addSpurs(tree: Tree)
		-- (Client/World/BranchNookArt buildSpur: four straight pieces, each top on the feet line at its ends)
		local BC = BranchNooks.C
		for _, id in tree.walks do
			local r = reg:get(id)
			if r and r.origin == "branchNook" then
				local cuts = { 0, 0.25, 0.5, 0.75, 1 }
				for k = 1, 4 do
					local rad = 0.8 + (0.4 - 0.8) * (cuts[k] + cuts[k + 1]) / 2
					local a = reg:pointAt(r, cuts[k])
					local b = reg:pointAt(r, cuts[k + 1])
					addTube(fit, tree, `spur{id}`, "spur", {
						{ a.x, a.y + BC.lift - rad, a.z },
						{ b.x, b.y + BC.lift - rad, b.z },
					}, { rad, rad })
				end
			end
		end
	end

	-- the route-true town trees
	local wood = o.wood or serde.decode("json", fs.readFile("data/art/tree_wood.json"))
	local held: { [number]: boolean } = {}
	if fs.isFile("data/art/trees_v2.json") then
		for _, t in serde.decode("json", fs.readFile("data/art/trees_v2.json")).trees do
			if not t.assetId or t.assetId == "" then
				held[t.trunkRoute] = true
			end
		end
	end
	local woodOf: { [number]: any } = {}
	for _, w in wood.trees do
		woodOf[w.trunkRoute] = w
		local tree = newTree(w.label, "art", w.trunkRoute, if held[w.trunkRoute] then "v1 (held)" else "v2")
		for _, lb in w.limbs do
			local limb = if lb.route and lb.kind ~= "trunk" then `route{lb.route}` else lb.kind
			addTube(fit, tree, limb, lb.kind, lb.c, lb.r)
		end
		for _, lb in w.sides do
			addTube(fit, tree, "side", "side", lb.c, lb.r)
		end
		addSpurs(tree)
	end
	-- the planted copies that wear their source's Model, moved
	local shapes = data:module("TreeShapes") :: any
	for _, tr in shapes.trees or {} do
		if tr.kind == "planted" and not woodOf[tr.trunk] and tr.source and woodOf[tr.source] then
			local src = woodOf[tr.source]
			local d = tr.offset
			local tree = newTree(tr.label, "art copy", tr.trunk, "v2")
			-- (the copy's bough for a source bough: the one whose first point is the source's moved)
			local copyOf: { [number]: number } = {}
			for _, id in tree.walks do
				local r = reg:get(id)
				if r then
					local p = r.points[1]
					for _, lb in src.limbs do
						if lb.route and lb.kind ~= "trunk" then
							local sr = reg:get(lb.route)
							if sr then
								local q = sr.points[1]
								if
									math.abs(q.x + d[1] - p.x) < 0.01
									and math.abs(q.y + d[2] - p.y) < 0.01
									and math.abs(q.z + d[3] - p.z) < 0.01
									and math.abs(sr.length - r.length) < 0.01
								then
									copyOf[lb.route] = id
								end
							end
						end
					end
				end
			end
			local function moved(c: { { number } }): { { number } }
				local out = {}
				for i, p in c do
					out[i] = { p[1] + d[1], p[2] + d[2], p[3] + d[3] }
				end
				return out
			end
			for _, lb in src.limbs do
				local limb = lb.kind
				if lb.route and lb.kind ~= "trunk" then
					limb = if copyOf[lb.route] then `route{copyOf[lb.route]}` else "decor"
				end
				addTube(fit, tree, limb, lb.kind, moved(lb.c), lb.r)
			end
			for _, lb in src.sides do
				addTube(fit, tree, "side", "side", moved(lb.c), lb.r)
			end
			addSpurs(tree)
		end
	end
	-- the woods and the climbs
	if not o.skipWoods then
		local woods = data:woods()
		local woodsDoc = serde.decode("json", fs.readFile("data/woods.json"))
		local placed = (shapes.woods or {}).trees or {}
		for _, wt in woods.trees do
			local trunk = reg:get(wt.trunk)
			if trunk then
				local tree
				if wt.climb then
					local cl = (shapes.woods or {}).climbs[wt.index]
					local drawn = TreeFit.climbDrawn(cl)
					tree = newTree(`{wt.label} {wt.index}`, "climb", wt.trunk, "bake")
					if drawn then
						local f = reg:pointAt(trunk, 0)
						local g = Height.at(f.x, f.z)
						addTube(fit, tree, "trunk", "trunk", {
							{ f.x, g - 0.8, f.z },
							{ f.x, g + drawn.top, f.z },
						}, { drawn.r, drawn.r })
						tree.drawnTop = g + drawn.top
					end
				else
					local kind = woodsDoc.kinds[wt.kind]
					local scale = placed[wt.index].scale
					tree = newTree(`{wt.label} {wt.index}`, "woods", wt.trunk, "grove")
					-- the trunk: scale x max(0.8, r (1 - 0.48 t)) (grove.py MIN_R) along its route, from 3 under the ground
					local r0 = kind.climb.trunk.radius
					local pts, rs = {}, {}
					local f0 = reg:pointAt(trunk, 0)
					table.insert(pts, { f0.x, f0.y - 3 * scale, f0.z })
					table.insert(rs, scale * math.max(0.8, r0))
					local n = math.max(6, math.ceil(trunk.length / 3))
					for i = 0, n do
						local t = i / n
						local p = reg:pointAt(trunk, t)
						table.insert(pts, { p.x, p.y, p.z })
						table.insert(rs, scale * math.max(0.8, r0 * (1 - 0.48 * t)))
					end
					addTube(fit, tree, "trunk", "trunk", pts, rs)
					local br = TreeFit.WOODS_BOUGH[kind.species] or { 1, 0.45 }
					for _, id in tree.walks do
						local r = reg:get(id)
						if r and r.origin ~= "branchNook" then
							hungTube(fit, tree, r, br[1] * scale, br[2] * scale, `route{id}`, r.kind)
						end
					end
				end
				addSpurs(tree)
			end
		end
	end
	-- the wires (kind wire), sampled every stud
	for _, r in reg:all() do
		if r.kind == "wire" then
			local n = math.max(2, math.ceil(r.length))
			for i = 0, n do
				local p = reg:pointAt(r, i / n)
				local k = key(cellOf(p.x), cellOf(p.y), cellOf(p.z))
				local cell = fit.wires[k]
				if not cell then
					cell = {}
					fit.wires[k] = cell
				end
				table.insert(cell, { p.x, p.y, p.z, r.id })
			end
		end
	end
	return fit
end

-- the wire nearest p within a cell or so: (distance, route id)
local function nearWire(fit: Fit, p: V): (number, number?)
	local best, bid = math.huge, nil
	local cx, cy, cz = cellOf(p.x), cellOf(p.y), cellOf(p.z)
	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				local cell = fit.wires[key(cx + dx, cy + dy, cz + dz)]
				if cell then
					for _, w in cell do
						local d = math.sqrt((w[1] - p.x) ^ 2 + (w[2] - p.y) ^ 2 + (w[3] - p.z) ^ 2)
						if d < best then
							best, bid = d, w[4]
						end
					end
				end
			end
		end
	end
	return best, bid
end

-- where SquirrelVisual draws the feet on a bough at t (Motion.visualPose; on the first fifth junctionT's point)
function TreeFit.drawnFeet(fit: Fit, route: any, t: number): V
	local reg = fit.reg
	local p = reg:pointAt(route, t)
	local jt = SquirrelVisual.junctionT(fit.world :: any, route, t)
	if jt then
		local q = reg:pointAt(route, jt)
		return { x = q.x, y = q.y + liftOf(route), z = q.z }
	end
	local v = Motion.visualPose(fit.world :: any, route, t, p)
	return { x = v.x, y = v.y, z = v.z }
end

-- where SquirrelVisual draws the paws up a trunk at t, the body facing in from bearing (nx, nz), gripping
function TreeFit.drawnPaws(fit: Fit, route: any, t: number, nx: number, nz: number): V
	local p = fit.reg:pointAt(route, t)
	local v = Motion.visualPose(fit.world :: any, route, t, p, nx, nz)
	local pull = if route.flags.fixedSurfaceZ or route.flags.isPole
		then Motion.C.visualTrunkFixedPad - SquirrelVisual.params.poleGap
		else Motion.C.visualTrunkPad - SquirrelVisual.params.barkGap
	return { x = v.x - nx * pull, y = v.y, z = v.z - nz * pull }
end

export type WalkRep = {
	route: number,
	name: string,
	kind: string,
	length: number,
	deep: number,
	deepRun: number,
	deepWhat: string?,
	float: number,
	sink: number,
	floatRun: number,
	sinkRun: number,
	pastTip: number,
	steep: number,
	maxSlope: number,
	house: number,
	houseId: string?,
	wire: number,
	tree: number,
	treeWhat: string?,
	crook: boolean,
	fork: number, -- at the fork (the stretch drawn at the fork, forkT): how deep the drawn body is in wood
	forkRun: number,
	uprightRun: number, -- the longest stretch run straight up (over C.upright), in one piece
}
export type TreeRep = {
	tree: Tree,
	walks: { WalkRep },
	crossings: { { number } },
	climbWorst: number,
	climbFloat: number,
	climbRound: number,
	climbRun: number,
	climbAt: number,
	forkBlock: number,
	score: number,
}
export type Report = { trees: { TreeRep } }

local function slopeDeg(a: V, b: V): number
	local h = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
	return math.deg(math.atan2(math.abs(b.y - a.y), h))
end

-- the t up to which a walk is drawn at its fork rather than at the motor's own pose: Motion.visualPose's clearance
-- stretch, or SquirrelVisual's (junctionT) when the bough is clear of the trunk later
local function forkT(fit: Fit, route: any): number
	local T = Motion.C.visualClearanceT
	if route.kind ~= "branch" or not route.trunkClearance then
		return 0
	end
	local reg = fit.reg
	local start = reg:pointAt(route, 0)
	local need = route.trunkClearance
	for i = 1, 60 do
		local t = i / 100
		local p = reg:pointAt(route, t)
		if math.sqrt((p.x - start.x) ^ 2 + (p.z - start.z) ^ 2) >= need then
			return math.max(T, t)
		end
	end
	return math.max(T, 0.6)
end
TreeFit.forkT = forkT

local function checkWalk(fit: Fit, tree: Tree, route: any, crook: boolean): WalkRep
	local reg = fit.reg
	local L = route.length
	local n = math.max(4, math.ceil(L / C.step))
	local ds = L / n
	local own = `route{route.id}`
	if route.origin == "branchNook" then
		own = `spur{route.id}`
	end
	local hasOwn = false
	for _, i in tree.segs do
		if fit.segs[i].limb == own then
			hasOwn = true
			break
		end
	end
	local rep: WalkRep = {
		route = route.id,
		name = route.name,
		kind = route.kind,
		length = L,
		deep = 0,
		deepRun = 0,
		float = 0,
		sink = 0,
		floatRun = 0,
		sinkRun = 0,
		pastTip = 0,
		steep = 0,
		maxSlope = 0,
		house = 0,
		wire = 0,
		tree = 0,
		crook = crook,
		fork = 0,
		forkRun = 0,
		uprightRun = 0,
	}
	local tj = forkT(fit, route)
	local upRun = 0
	local tailFloat = 0
	local notOwn = function(s: Seg): boolean
		return s.limb ~= own
	end
	local onlyOwn = function(s: Seg): boolean
		return s.limb == own
	end
	local prevP: V? = nil
	for i = 0, n do
		local t = i / n
		local f = TreeFit.drawnFeet(fit, route, t)
		local by = f.y + C.body
		local atFork = t < tj
		-- wood in the way: anything but the walk's own bough (for a spur or a crook, its parent near its start too)
		local d, si = sdAt(fit, f.x, by, f.z, notOwn, tree.n)
		local d2, si2 = sdAt(fit, f.x, f.y + 0.25, f.z, notOwn, tree.n)
		if d2 < d then
			d, si = d2, si2
		end
		if si and route.origin == "branchNook" and t * L < 2.0 and fit.segs[si].tree == tree.n then
			d = 1.5
		end
		-- the walk's own bark under the feet (+: over it, -: in it)
		local o = 0
		if hasOwn and not crook then
			o = sdAt(fit, f.x, f.y, f.z, onlyOwn, nil)
		end
		if atFork then
			-- at the fork: how deep the drawn body is in any wood (its own bough's included: drawn under it)
			local deepest = math.max(-d, -o)
			rep.fork = math.max(rep.fork, deepest)
			if deepest > C.deep then
				rep.forkRun += ds
			end
		else
			if -d > rep.deep then
				rep.deep = -d
				rep.deepWhat = if si
					then `{fit.segs[si].limb} of {fit.trees[fit.segs[si].tree].label}`
					else "the hollow's shell"
			end
			if -d > C.deep then
				rep.deepRun += ds
			end
			if si and d < 0 and fit.segs[si].tree ~= tree.n then
				rep.tree += ds
				rep.treeWhat = fit.trees[fit.segs[si].tree].label
			end
			if hasOwn and not crook then
				rep.float = math.max(rep.float, o)
				rep.sink = math.max(rep.sink, -o)
				if o > C.float then
					rep.floatRun += ds
					tailFloat += ds
				else
					tailFloat = 0
				end
				if o < -C.float then
					rep.sinkRun += ds
				end
			end
			-- steep: the route's own line, past the fork
			local p = reg:pointAt(route, t)
			if prevP then
				local s = slopeDeg(prevP, p)
				rep.maxSlope = math.max(rep.maxSlope, s)
				if s > C.upright then
					rep.steep += ds
					upRun += ds
					rep.uprightRun = math.max(rep.uprightRun, upRun)
				else
					upRun = 0
				end
			end
			prevP = p
		end
		-- buildings and wires
		local box = Colliders.pointIn(fit.colliders, f.x, f.z, by, 0)
		if box then
			rep.house += ds
			rep.houseId = box.id
		end
		local wd = nearWire(fit, { x = f.x, y = by, z = f.z })
		if wd < C.wire then
			rep.wire += ds
		end
	end
	rep.pastTip = if hasOwn and not crook then tailFloat else 0
	-- (the trailing float is counted as past the tip, not twice)
	rep.floatRun -= rep.pastTip
	return rep
end

-- TreeFit.fans(fit): the spots where several walks leave a tree's trunk together (BRIEF_ADDENDUM D57, owner
-- 2026-12-22: "where they all leave the same exact spot, like 8 branches or so ... it means you run right through the
-- branch"): per tree, its walks (the boughs and grown boughs, not the nooks' spurs) whose starts lie within C.fanGap of
-- one another, chained, as { tree, ids, least } (least: the smallest angle, degrees, between two of them on their
-- way out, level); spots of one walk are not listed
export type Fan = { tree: Tree, ids: { number }, least: number }
function TreeFit.fans(fit: Fit): { Fan }
	local reg = fit.reg
	local out: { Fan } = {}
	for _, tree in fit.trees do
		local walks = {}
		for _, id in tree.walks do
			local r = reg:get(id)
			if r and r.kind == "branch" and r.origin ~= "branchNook" then
				local p = r.points[1]
				local q = reg:pointAt(r, C.fanOut)
				table.insert(walks, { id = id, p = p, bearing = math.deg(math.atan2(q.x - p.x, q.z - p.z)) })
			end
		end
		local group: { [number]: number } = {}
		for i in walks do
			group[i] = i
		end
		local function root(i: number): number
			while group[i] ~= i do
				i = group[i]
			end
			return i
		end
		for i, a in walks do
			for j = i + 1, #walks do
				local b = walks[j]
				if math.sqrt((a.p.x - b.p.x) ^ 2 + (a.p.y - b.p.y) ^ 2 + (a.p.z - b.p.z) ^ 2) < C.fanGap then
					group[root(j)] = root(i)
				end
			end
		end
		local byRoot: { [number]: { number } } = {}
		for i in walks do
			local k = root(i)
			byRoot[k] = byRoot[k] or {}
			table.insert(byRoot[k], i)
		end
		for _, members in byRoot do
			if #members > 1 then
				local ids, least = {}, 360
				for x, i in members do
					table.insert(ids, walks[i].id)
					for y = x + 1, #members do
						local db = math.abs((walks[members[y]].bearing - walks[i].bearing + 180) % 360 - 180)
						least = math.min(least, db)
					end
				end
				table.sort(ids)
				table.insert(out, { tree = tree, ids = ids, least = least })
			end
		end
	end
	table.sort(out, function(a, b)
		if #a.ids ~= #b.ids then
			return #a.ids > #b.ids
		end
		return a.ids[1] < b.ids[1]
	end)
	return out
end

-- TreeFit.insidePoints(fit, tree, reg, route): where a walk's feet line runs inside its trunk's drawn wood (C.cross:
-- past its first stud, 0.3 or more inside), every half stud; reg is the registry the route is in
function TreeFit.insidePoints(fit: Fit, tree: Tree, reg: any, r: any): { V }
	local trunkOnly = function(s: Seg): boolean
		return s.tree == tree.n and s.limb == "trunk"
	end
	local pts = {}
	local n = math.max(4, math.ceil(r.length / 0.5))
	for i = 0, n do
		local p = reg:pointAt(r, i / n)
		if i / n * r.length > 1.0 then
			local d = sdAt(fit, p.x, p.y + liftOf(r), p.z, trunkOnly, nil)
			if d < -0.3 then
				table.insert(pts, { x = p.x, y = p.y + liftOf(r), z = p.z })
			end
		end
	end
	return pts
end

-- forks where two walks of the tree come within C.cross inside the trunk's wood (past their first stud)
local function crossings(fit: Fit, tree: Tree): { { number } }
	local reg = fit.reg
	local out = {}
	local inside: { [number]: { V } } = {}
	for _, id in tree.walks do
		local r = reg:get(id)
		if r and r.origin ~= "branchNook" then
			inside[id] = TreeFit.insidePoints(fit, tree, reg, r)
		end
	end
	local ids = {}
	for id in inside do
		table.insert(ids, id)
	end
	table.sort(ids)
	for a = 1, #ids do
		for b = a + 1, #ids do
			local ra, rb = reg:get(ids[a]), reg:get(ids[b])
			local pa, pb = ra.points[1], rb.points[1]
			if math.sqrt((pa.x - pb.x) ^ 2 + (pa.y - pb.y) ^ 2 + (pa.z - pb.z) ^ 2) < 1.5 then
				continue -- (two walks of one fork: they leave together, by design)
			end
			local best = math.huge
			for _, p in inside[ids[a]] do
				for _, q in inside[ids[b]] do
					local d = math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2)
					if d < best then
						best = d
					end
				end
			end
			if best < C.cross then
				table.insert(out, { ids[a], ids[b], math.floor(best * 100 + 0.5) / 100 })
			end
		end
	end
	return out
end

local function checkClimb(fit: Fit, tree: Tree, rep: TreeRep)
	local reg = fit.reg
	local trunk = reg:get(tree.trunk)
	if trunk == nil then
		return
	end
	local L = trunk.length
	local n = math.max(3, math.ceil(L / C.climbStep))
	local own = function(s: Seg): boolean
		return s.tree == tree.n and (s.limb == "trunk" or s.limb == "root")
	end
	local others = function(s: Seg): boolean
		return s.tree == tree.n and s.limb ~= "trunk" and s.limb ~= "root" and s.kind ~= "side"
	end
	local blocked, total = 0, 0
	local g0 = reg:pointAt(trunk, 0)
	local ground = Height.at(g0.x, g0.z)
	local ang0 = 0.1 -- (the bearings start off the axes)
	for i = 0, n do
		local t = i / n
		local p = reg:pointAt(trunk, t)
		-- (the lowest 2.5 studs are the root flare: the squirrel mounts there, nose not yet up; a climb over the trunk
		-- its bake draws is up in the crown)
		if p.y - ground >= 2.5 and p.y <= (tree.drawnTop or math.huge) then
			local sum, worst, nw = 0, -math.huge, 0
			for k = 0, C.bearings - 1 do
				local a = 2 * math.pi * k / C.bearings
				local nx, nz = math.sin(ang0 + a), math.cos(ang0 + a)
				local paws = TreeFit.drawnPaws(fit, trunk, t, nx, nz)
				local d = sdAt(fit, paws.x, paws.y, paws.z, own, tree.n)
				-- (no drawn trunk within reach: a climb up into a crown the bake draws without one; not measured)
				if d < 1.5 then
					local m = -d
					sum += m
					nw += 1
					worst = math.max(worst, m)
					local o = sdAt(fit, paws.x + nx * 0.4, paws.y, paws.z + nz * 0.4, others, nil)
					if o < -C.deep then
						blocked += 1
					end
					total += 1
				end
			end
			if nw > 0 then
				local mean = sum / nw
				if mean > rep.climbWorst then
					rep.climbWorst = mean
					rep.climbAt = t
				end
				rep.climbFloat = math.max(rep.climbFloat, -mean)
				rep.climbRound = math.max(rep.climbRound, worst)
				if math.abs(mean) > C.climb then
					rep.climbRun += L / n
				end
			end
		end
	end
	rep.forkBlock = if total > 0 then blocked / total else 0
end

function TreeFit.checkTree(fit: Fit, tree: Tree): TreeRep
	local rep: TreeRep = {
		tree = tree,
		walks = {},
		crossings = {},
		climbWorst = 0,
		climbFloat = 0,
		climbRound = 0,
		climbRun = 0,
		climbAt = 0,
		forkBlock = 0,
		score = 0,
	}
	for _, id in tree.walks do
		local r = fit.reg:get(id)
		if r then
			table.insert(rep.walks, checkWalk(fit, tree, r, false))
		end
	end
	for _, id in tree.crooks do
		local r = fit.reg:get(id)
		if r then
			table.insert(rep.walks, checkWalk(fit, tree, r, true))
		end
	end
	rep.crossings = crossings(fit, tree)
	checkClimb(fit, tree, rep)
	local s = rep.climbRun + 2 * #rep.crossings
	for _, w in rep.walks do
		s += w.deepRun + w.floatRun + w.sinkRun + w.pastTip + w.steep + w.house + w.wire + w.tree + w.forkRun
	end
	rep.score = math.floor(s * 100 + 0.5) / 100
	return rep
end

function TreeFit.check(fit: Fit): Report
	local out = {}
	for _, tree in fit.trees do
		table.insert(out, TreeFit.checkTree(fit, tree))
	end
	return { trees = out }
end

function TreeFit.rank(report: Report): { TreeRep }
	local list = table.clone(report.trees)
	table.sort(list, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.tree.n < b.tree.n
	end)
	return list
end

-- the branch nooks' knot-holes (stashes) against the wood they are drawn in: `gap` the hole's middle off the bark
-- (+ in the air), `onRoute` how near the feet are drawn to it along the tree's walks (TreeFit.drawnFeet)
export type StashRep = { route: number, trunk: number, gap: number, onRoute: number }
function TreeFit.stashes(fit: Fit): { StashRep }
	local out = {}
	local reg = fit.reg
	for _, p in fit.nooks.places do
		if p.stash then
			local tn = fit.treeOf[p.trunk]
			local h = p.stash
			local gap = math.huge
			if tn then
				gap = sdAt(fit, h[1], h[2], h[3], function(s: Seg): boolean
					return s.tree == tn and s.kind ~= "side"
				end, tn)
			end
			local near = math.huge
			local tree = if tn then fit.trees[tn] else nil
			if tree then
				-- (where the feet are drawn along every walk of the tree: a hole there is under the paws)
				for _, id in tree.walks do
					local r = reg:get(id)
					if r then
						local n = math.max(4, math.ceil(r.length / C.step))
						for i = 0, n do
							local f = TreeFit.drawnFeet(fit, r, i / n)
							near = math.min(near, math.sqrt((f.x - h[1]) ^ 2 + (f.y - h[2]) ^ 2 + (f.z - h[3]) ^ 2))
						end
					end
				end
			end
			table.insert(out, { route = p.route, trunk = p.trunk, gap = gap, onRoute = near })
		end
	end
	return out
end

return TreeFit
