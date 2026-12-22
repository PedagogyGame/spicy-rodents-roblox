--!strict
-- ReplicatedStorage.Shared.World.TreeFixes
-- The D56 tree fixes (BRIEF_ADDENDUM D56, owner 2026-12-19: "make the branches, on some trees work better, you can
-- lower or raise or remove at will, but dont alter most of them, polish lightly most of them and make sure the
-- mechanics work for the trees"; climbing a trunk the squirrel sank into the bark, a squirrel stuck in a fork).
-- data/tree_fit.json names the few harvested walks that change and why; tools/compile (lib/TreeFixes) applies the
-- rules here to the harvest's routes and canopy forks before the modules built over them (the hollow trees, the tree
-- shapes, the branch nooks) and writes generated/TreeFixes.luau; Shared/Data applies the same to the harvest's chunks
-- and forks as it loads them. The harvest's own chunks (generated/Routes_*, Forks) stay exactly as harvested (the v5.4
-- goldens are read from them), so every rail user (the squirrel, the town's AI, the validator, the bake) sees one set.
--   RAISE  a bough that leaves the trunk's axis and climbs inside the trunk's bark before it comes out (v5.4's villa,
--          estate and shop trees: up to 17 studs inside, crossing the forks above it; the squirrel taking it was
--          drawn in the wood, "stuck in a fork") starts again where it comes out: on the trunk's sample at the height
--          its feet line leaves the bark (TreeFixes.exitT), straight out to that point and on along its own control
--          points from there. Its canopy fork moves with it (the harvest's rule: the trunk sample nearest the start,
--          the outward level to 0.19 along it). The drawn bough is where it was: the part dropped was inside the bark.
--          D57 (owner 2026-12-22: "where they all leave the same exact spot, like 8 branches or so so often ... you run
--          right through the branch"): v5.4 hung every bough of a harvested tree off one point, so 3 to 9 walks left
--          the trunk together; an entry's `height` puts its fork on the trunk sample nearest that height instead
--          (tools/review/tree_fit_spread.luau staggers a tree's forks up its trunk, each near where its walk comes out
--          of the bark), C.lead studs back along the bough's own line inside the bark when the fork is off that
--          height, and the bough's own points past the bark kept (its crook, the hook at its tip).
--   DROP   a walk the tree does not carry well (one that runs straight up the trunk's side for many studs, which the
--          squirrel can only run level-bodied): it leaves the registry and its fork; the drawn bough stays, as wood.
--   KEEP   a walk the check would fault that is left as it is on purpose, with the reason (data/tree_fit.json: five
--          street trees' upright boughs, which the computer's squirrels use on their way down to cross the roads, D21).
--   BARK   a trunk whose drawn outside is not the climb's taper carries `bark` (Routes/Motion.barkRadius): the hollow
--          trees, whose staves stand past the bark (owner D47: 15 % roomier inside), measured round their shells here.
-- Pure: no engine calls. Studs, world space, y up. No side effects on require.
-- THE INTERFACE
--   TreeFixes.exitT(reg, route, trunk) -> t        where a bough's feet line leaves the trunk's drawn bark (or its top)
--   TreeFixes.raise(reg, route, trunk, height?) -> (record fields { points, length, sampleCount }, fork entry)
--   TreeFixes.hollowBark(reg, trunk, hollow) -> { number }?   a hollow tree's drawn outside along its climb
--   TreeFixes.patchRecords(records, fixes) -> records   (Shared/Data: a harvest chunk with the fixes applied)
--   TreeFixes.drawnWood(records, fixes) -> { { id, samples } }   the harvest's own lines of the boughs raised or
--                                                       dropped (the drawn boughs hang under them: the branch nooks'
--                                                       knot-holes keep clear of that wood)
--   TreeFixes.patchForks(forks, fixes) -> forks
--   TreeFixes.C
-- Fixes (compiled): { drop { id }, raised { RouteRecord } (the raised walks, whole), raisedForks { { trunk, branch, t,
--   height, origin, outward, trunkClearance } } (theirs), bark { { trunk, bark { number } } } }. (Not `routes` and
--   `forks`: the compiler's branch-nook pass takes any module's `routes` and `forks` as more of the town's.)

local Curve = require("../Routes/Curve")
local Motion = require("../Routes/Motion")
local Registry = require("../Routes/Registry")

local TreeFixes = {}

TreeFixes.C = table.freeze({
	spu = 2.5, -- studs per HTML unit (Config/Units)
	gap = 0.3, -- studs outside the drawn bark the feet line counts as out (SquirrelVisual.params.collarGap)
	overTop = 1.5, -- or over the trunk's top by this many of its top radii (SquirrelVisual.params.collarTop)
	forkOut = 0.19, -- the fork's outward: start -> getPointAt(0.19), level (rebuildCanopyForks)
	barkSteps = 16, -- a hollow tree's `bark`: radii at t = 0, 1/16, .. 1
	bearings = 24,
	resample = 3, -- studs between a raised bough's points past where it comes out
	lead = 0.5, -- studs back along its line inside the bark: a raised bough's point before it comes out (D57)
	leadMin = 0.3, -- studs: a fork this far off the height where its bough comes out has that point
	find = 200, -- steps along a bough to find where its own points are
	barkMin = 0.05, -- studs past the taper before a trunk carries its own bark
})
local C = TreeFixes.C

type V3 = { x: number, y: number, z: number }

local function r4(v: number): number
	return math.floor(v * 10000 + 0.5) / 10000
end

local function arr(p: V3): { number }
	return { r4(p.x), r4(p.y), r4(p.z) }
end

-- the trunk sample nearest a height, and its t
local function trunkAt(reg: any, trunk: any, y: number): (V3, number)
	local samples = reg:samples(trunk)
	local best, bd = 1, math.huge
	for i, s in samples do
		local d = math.abs(s.y - y)
		if d < bd then
			best, bd = i, d
		end
	end
	return samples[best], (best - 1) / math.max(#samples - 1, 1)
end

local function liftOf(route: any): number
	return route.visualOffset or Motion.C.visualBranchLift
end

-- exitT(reg, route, trunk): the first t at which the feet line (the route + its lift) is C.gap outside the trunk's drawn
-- bark at that height (Routes/Motion.barkRadius), or well over the trunk's top; 1 when it never is
function TreeFixes.exitT(reg: any, route: any, trunk: any): number
	local samples = reg:samples(trunk)
	local top = samples[#samples].y
	local lift = liftOf(route)
	local n = math.max(8, math.ceil(route.length / 0.25))
	for i = 0, n do
		local t = i / n
		local p = reg:pointAt(route, t)
		local y = p.y + lift
		-- (the drawn trunk ends in a cap and its leader over the route's top: well over it is out)
		if y > top + C.overTop * Motion.barkRadius(trunk, 1) then
			return t
		end
		local a, ta = trunkAt(reg, trunk, y)
		if math.sqrt((p.x - a.x) ^ 2 + (p.z - a.z) ^ 2) >= Motion.barkRadius(trunk, ta) + C.gap then
			return t
		end
	end
	return 1
end

-- raise(reg, route, trunk, height?): the bough started again where it comes out of the bark: its points, length and
-- sample count (studs), and its canopy fork by the harvest's rule. Its fork is the trunk sample nearest `height` (D57:
-- the forks of a tree staggered up its trunk), by default the one level with where it comes out
function TreeFixes.raise(reg: any, route: any, trunk: any, height: number?): ({ [string]: any }, { [string]: any })
	local te = TreeFixes.exitT(reg, route, trunk)
	local e = reg:pointAt(route, te)
	local a, ta = trunkAt(reg, trunk, height or e.y)
	local pts: { { number } } = { { a.x, a.y, a.z } }
	-- (a fork off its own height: a point C.lead studs back along the bough's line inside the bark, between the fork's
	-- height and where it comes out, so the bough leaves the bark on its own line and the turn from the fork is inside
	-- the trunk)
	local total = route.length
	if math.abs(a.y - e.y) > C.leadMin and te * total > C.lead + 0.5 then
		local b = reg:pointAt(route, te - C.lead / total)
		if (b.y - a.y) * (e.y - b.y) > 0 then
			table.insert(pts, arr(b))
		end
	end
	table.insert(pts, arr(e))
	-- on along the bough's own curve from there: its own points past the bark (D57: a bough's crook or the hook at its
	-- tip kept), and between them points every C.resample studs (a centripetal Catmull-Rom through them keeps to the
	-- drawn bough), its last point its own
	local sExit = te * total
	local at: { number } = {}
	for k = 2, #route.points - 1 do
		local q = route.points[k]
		local best, bd = 0, math.huge
		for i = 0, C.find do
			local p = reg:pointAt(route, i / C.find)
			local dd = (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2
			if dd < bd then
				best, bd = i / C.find * total, dd
			end
		end
		if best - sExit >= C.resample * 0.5 and total - best >= C.resample * 0.5 then
			table.insert(at, best)
		end
	end
	local n = math.max(2, math.ceil((total - sExit) / C.resample))
	for i = 1, n do
		local s = sExit + (total - sExit) * i / n
		local free = s - sExit >= C.resample * 0.5
		for _, m in at do
			if math.abs(m - s) < C.resample * 0.5 and i < n then
				free = false
			end
		end
		if free then
			table.insert(at, s)
		end
	end
	table.sort(at)
	for _, s in at do
		table.insert(pts, arr(reg:pointAt(route, math.clamp(s / total, 0, 1))))
	end
	local vecs = {}
	for i, p in pts do
		vecs[i] = Curve.vec3(p[1], p[2], p[3])
	end
	local nc = Curve.new(vecs)
	local length = nc:getLength()
	local o = nc:getPointAt(0)
	local ahead = nc:getPointAt(C.forkOut)
	local ox, oz = ahead.x - o.x, ahead.z - o.z
	local l = math.sqrt(ox * ox + oz * oz)
	if l < 1e-9 then
		ox, oz, l = 0, 1, 1
	end
	local rec = {
		points = pts,
		length = r4(length),
		sampleCount = Curve.sampleSteps(length / C.spu) + 1,
	}
	local fork = {
		branch = route.id,
		t = ta,
		height = a.y,
		origin = { o.x, o.y, o.z },
		outward = { ox / l, 0, oz / l },
		trunkClearance = route.trunkClearance,
	}
	return rec, fork
end

-- a box piece's signed distance (HollowLayout Piece: p, xv, yv, size)
local function sdPiece(pc: any, x: number, y: number, z: number): number
	local xv, yv = pc.xv, pc.yv
	local zv = { xv[2] * yv[3] - xv[3] * yv[2], xv[3] * yv[1] - xv[1] * yv[3], xv[1] * yv[2] - xv[2] * yv[1] }
	local dx, dy, dz = x - pc.p[1], y - pc.p[2], z - pc.p[3]
	local q1 = math.abs(dx * xv[1] + dy * xv[2] + dz * xv[3]) - pc.size[1] / 2
	local q2 = math.abs(dx * yv[1] + dy * yv[2] + dz * yv[3]) - pc.size[2] / 2
	local q3 = math.abs(dx * zv[1] + dy * zv[2] + dz * zv[3]) - pc.size[3] / 2
	local out = math.sqrt(math.max(q1, 0) ^ 2 + math.max(q2, 0) ^ 2 + math.max(q3, 0) ^ 2)
	return out + math.min(math.max(q1, q2, q3), 0)
end

-- hollowBark(reg, trunk, hollow): where the outside of a hollow tree is, along its climb: at each step the mean round
-- the trunk of the outermost of its bark (the taper) and its shell's skin (the staves past the bark: HollowLayout's
-- pieces marked skin); nil when the skin nowhere stands C.barkMin past the bark
function TreeFixes.hollowBark(reg: any, trunk: any, hollow: any): { number }?
	local skin = {}
	for _, pc in hollow.parts or {} do
		if pc.skin then
			table.insert(skin, pc)
		end
	end
	if #skin == 0 then
		return nil
	end
	local out: { number } = {}
	local any = false
	for i = 0, C.barkSteps do
		local t = i / C.barkSteps
		local p = reg:pointAt(trunk, t)
		local base = Motion.barkRadius(trunk, t)
		-- the skin near this height
		local near = {}
		for _, pc in skin do
			local reach = math.max(pc.size[1], pc.size[2], pc.size[3])
			if math.abs(pc.p[2] - p.y) <= reach then
				table.insert(near, pc)
			end
		end
		local sum = 0
		for k = 0, C.bearings - 1 do
			local ang = 2 * math.pi * k / C.bearings
			local dx, dz = math.sin(ang), math.cos(ang)
			-- march out from the taper until clear of every skin piece
			local r = base
			for _ = 1, 60 do
				local inside = false
				for _, pc in near do
					if sdPiece(pc, p.x + dx * r, p.y, p.z + dz * r) < 0 then
						inside = true
						break
					end
				end
				if not inside then
					break
				end
				r += 0.02
			end
			sum += r
		end
		local mean = sum / C.bearings
		if mean > base + C.barkMin then
			any = true
		end
		table.insert(out, r4(math.max(mean, base)))
	end
	return if any then out else nil
end

-- patchRecords(records, fixes): a chunk of route records with the fixes applied (a new list; the dropped left out, the
-- raised replaced by their records, a trunk's `bark` set); records the fixes do not name are the same tables
-- drawnWood(records, fixes): where the drawn boughs whose walks the fixes raise or drop still are: each one's line as
-- harvested (records: the harvest's own), whole (the drawn bough is thick where it leaves the trunk), as { id, samples }
-- (D57: the branch nooks keep their knot-holes clear of that wood)
function TreeFixes.drawnWood(records: { any }, fixes: any?): { { id: number, samples: { V3 } } }
	if fixes == nil then
		return {}
	end
	local moved: { [number]: boolean } = {}
	for _, id in fixes.drop or {} do
		moved[id] = true
	end
	for _, r in fixes.raised or {} do
		moved[r.id] = true
	end
	local recs = {}
	for _, r in records do
		if moved[r.id] then
			table.insert(recs, r)
		end
	end
	local reg = Registry.fromRecords(recs)
	local out = {}
	for _, r in recs do
		table.insert(out, { id = r.id, samples = reg:samples(reg:get(r.id)) })
	end
	return out
end

function TreeFixes.patchRecords(records: { any }, fixes: any?): { any }
	if fixes == nil then
		return records
	end
	local drop: { [number]: boolean } = {}
	for _, id in fixes.drop or {} do
		drop[id] = true
	end
	local byId: { [number]: any } = {}
	for _, r in fixes.raised or {} do
		byId[r.id] = r
	end
	local barkOf: { [number]: { number } } = {}
	for _, b in fixes.bark or {} do
		barkOf[b.trunk] = b.bark
	end
	local out = table.create(#records)
	for _, r in records do
		if drop[r.id] then
			continue
		end
		local rep = byId[r.id]
		if rep then
			table.insert(out, rep)
		elseif barkOf[r.id] then
			local c = table.clone(r)
			c.bark = barkOf[r.id]
			table.insert(out, c)
		else
			table.insert(out, r)
		end
	end
	return out
end

-- patchForks(forks, fixes): the canopy forks with the fixes applied (the dropped walks' forks gone, the raised walks'
-- replaced; a new list of new records where anything changed)
function TreeFixes.patchForks(forks: { any }, fixes: any?): { any }
	if fixes == nil then
		return forks
	end
	local drop: { [number]: boolean } = {}
	for _, id in fixes.drop or {} do
		drop[id] = true
	end
	local byBranch: { [number]: any } = {}
	for _, f in fixes.raisedForks or {} do
		byBranch[f.branch] = f
	end
	local out = table.create(#forks)
	for _, rec in forks do
		local changed = false
		local list = {}
		for _, f in rec.forks do
			if drop[f.branch] then
				changed = true
			elseif byBranch[f.branch] then
				changed = true
				local nf = byBranch[f.branch]
				table.insert(list, {
					branch = nf.branch,
					t = nf.t,
					height = nf.height,
					origin = nf.origin,
					outward = nf.outward,
					trunkClearance = nf.trunkClearance,
				})
			else
				table.insert(list, f)
			end
		end
		table.insert(out, if changed then { trunk = rec.trunk, forks = list } else rec)
	end
	return out
end

return TreeFixes
