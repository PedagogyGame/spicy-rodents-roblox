--!strict
-- tools/review/tree_fit_spread.luau: the D57 spread of the harvested trees' boughs (BRIEF_ADDENDUM D57, owner
-- 2026-12-22: "the branches, where they all leave the same exact spot, like 8 branches or so so often, i dont like
-- that, it means you run right through the branch"). v5.4 hung every bough of a harvested tree off one point of its
-- trunk (its crown point), so 5 to 9 walks left the trunk together, the drawn Models with them. Over the harvest as
-- harvested (generated/Routes_*, Forks), per harvested tree:
--   * only the walks in a fan move: those whose start, as D56 left it (its D56 raise, else as harvested), lies within
--     rules.gap of another walk's (the grown boughs' too); the rest stay as they are, and are stepped round;
--   * each bough's walk joins its drawn bough where its feet line comes out of the trunk's bark (TreeFixes.exitT);
--     a walk whose body then stays inside another drawn limb (tests/lib/TreeFit's wood: the other boughs, the
--     leader, decor limbs) for more than rules.buried studs past the bark runs through that limb: dropped;
--   * the walks' forks are staggered up the trunk: every fork on its own trunk sample, rules.gap studs or more from
--     every other walk's fork (the hollows' ways out, the kept upright boughs and the D32 grown boughs stay where
--     they are and are stepped round), each within rules.below under to rules.above over the height where its walk
--     comes out of the bark (a short step up or down onto the bough, which SquirrelVisual draws from the bark);
--   * two walks share a fork only as an opposite pair: rules.pairBearing degrees or more round the trunk, coming out
--     of the bark rules.pairApart studs or more apart;
--   * no fork puts its walk across another inside the trunk: their feet lines rules.cross apart or more there (the
--     check's crossings), the fixed walks' too;
--   * a walk with no such height in its reach is dropped ("crowded").
-- Writes build/review/tree_spread.json ({ entries, trees }); with --write, data/tree_fit.json's entries for the walks
-- it moves are replaced by these (a D56 raise it moves is marked "(D56 raised)" so a later run starts from it again;
-- the D56 keeps, drops and the raises it leaves stay). Run it over a compile of data/tree_fit.json as it stands (the
-- walks that stay are measured as compiled); compile again after --write.
-- Usage (repo root): lune run tools/review/tree_fit_spread.luau [--write] [--rule name=value ...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Data = require("../../src/shared/Data")
local Height = require("../../src/shared/World/Height")
local Motion = require("../../src/shared/Routes/Motion")
local Registry = require("../../src/shared/Routes/Registry")
local TreeFixes = require("../../src/shared/World/TreeFixes")
local TreeFit = require("../../tests/lib/TreeFit")

Height.configure(require("../../generated/TerrainExtensions") :: any)

local write = table.find(process.args, "--write") ~= nil
-- (in the why of a bough D56 had raised to where it comes out: D56's raise is what it goes back to unspread)
local D56_RAISED = "(D56 raised)"
local doc = serde.decode("json", fs.readFile("data/tree_fit.json"))
local R = {
	gap = 1.5, -- studs: between two forks on one trunk
	below = 4.5, -- studs: a fork's reach under where its walk comes out of the bark
	above = 2.5, -- studs: and over it
	spacingRef = 1.0, -- studs: trunk samples further apart than this widen the reach
	cross = 1.35, -- studs: two walks' feet lines nearer than this inside the trunk cross (TreeFit's C.cross + margin)
	pairBearing = 90, -- degrees: two walks round the trunk at least this far apart may share a fork
	pairApart = 2.9, -- studs: where they come out of the bark at least this far apart
	buried = 2.0, -- studs: a walk's body inside another drawn limb past the bark for longer runs through it
	clearDeep = 0.3, -- studs: how far inside that limb counts
}
-- (--rule name=value tries another value)
for i, a in process.args do
	if a == "--rule" then
		local k, v = string.match(process.args[i + 1] or "", "^(%w+)=([%d%.%-]+)$")
		assert(k and (R :: any)[k] ~= nil, "--rule name=value");
		(R :: any)[k] = tonumber(v)
	end
end

-- the harvest as harvested
local recs = {}
for _, n in { "Routes_01", "Routes_02", "Routes_03", "Routes_04" } do
	for _, r in require("../../generated/" .. n) :: any do
		table.insert(recs, r)
	end
end
local reg = Registry.fromRecords(recs, 2.5)
local recById: { [number]: any } = {}
for _, r in recs do
	recById[r.id] = r
end
local harvestForks = require("../../generated/Forks") :: any

-- the town as compiled now: the drawn wood, the grown boughs' forks, the hollows' ways out
local d = Data.default()
local fit = TreeFit.build(d, { skipWoods = true })
local treeOfTrunk: { [number]: any } = {}
for _, t in fit.trees do
	treeOfTrunk[t.trunk] = t
end
local fixed: { [number]: { { y: number, id: number, why: string } } } = {}
local function addFixed(trunk: number, y: number, id: number, why: string)
	fixed[trunk] = fixed[trunk] or {}
	table.insert(fixed[trunk], { y = y, id = id, why = why })
end
local linked: { [number]: boolean } = {}
for _, h in (d:module("HollowTrees") :: any).hollows or {} do
	for _, m in h.mouths or {} do
		if m.link then
			linked[m.link] = true
		end
	end
end
local cur = d:routes()
-- (where a walk that stays leaves its trunk: its start's height, which a fork's height need not be)
local function startY(id: number, height: number): number
	local r = cur:get(id)
	return if r then r.points[1].y else height
end
for _, rec in d:forks() do
	for _, f in rec.forks do
		local r = cur:get(f.branch)
		if r and r.kind == "branch" and r.origin == "treeShape" then
			addFixed(rec.trunk, startY(f.branch, f.height), f.branch, "grown")
		end
	end
end
local kept: { [number]: boolean } = {}
local droppedD56: { [number]: any } = {}
local raisedD56: { [number]: any } = {}
for _, e in doc.routes do
	local d57 = string.find(e.why or "", "D57", 1, true) ~= nil
	if e.action == "keep" then
		kept[e.route] = true
	elseif e.action == "drop" and not d57 then
		droppedD56[e.route] = e
	elseif e.action == "raise" and (not d57 or string.find(e.why, D56_RAISED, 1, true)) then
		raisedD56[e.route] = e
	end
end
local function r2(v: number): number
	return math.floor(v * 100 + 0.5) / 100
end

local entries = {}
local treeRows = {}
local totals = { trees = 0, walks = 0, spread = 0, dropped = 0, buried = 0, crowded = 0, paired = 0 }
for _, rec in harvestForks do
	local trunk = reg:get(rec.trunk)
	local tree = treeOfTrunk[rec.trunk]
	if not trunk or not tree or tree.source ~= "art" then
		continue
	end
	local samples = reg:samples(trunk)
	local lift = Motion.C.visualBranchLift
	-- where each walk leaves the trunk as D56 left it (its D56 raise, else as harvested), the grown boughs' too: a walk
	-- with another's start within rules.gap is in a fan and is spread; the rest stay as they are
	local starts: { { id: number, p: any } } = {}
	for _, f in rec.forks do
		local b = reg:get(f.branch)
		if b and b.kind == "branch" and not droppedD56[b.id] then
			local p = if raisedD56[b.id]
				then (function()
					local r = TreeFixes.raise(reg, b, trunk)
					return { x = r.points[1][1], y = r.points[1][2], z = r.points[1][3] }
				end)()
				else b.points[1]
			table.insert(starts, { id = b.id, p = p })
		end
	end
	for _, g in fixed[rec.trunk] or {} do
		local gr = cur:get(g.id)
		if gr then
			table.insert(starts, { id = g.id, p = gr.points[1] })
		end
	end
	local function inFan(id: number): boolean
		local mine = nil
		for _, x in starts do
			if x.id == id then
				mine = x.p
			end
		end
		for _, x in starts do
			if x.id ~= id and mine then
				local dd = math.sqrt((x.p.x - mine.x) ^ 2 + (x.p.y - mine.y) ^ 2 + (x.p.z - mine.z) ^ 2)
				if dd < R.gap then
					return true
				end
			end
		end
		return false
	end
	local movable = {}
	for _, f in rec.forks do
		local b = reg:get(f.branch)
		if not b or b.kind ~= "branch" or droppedD56[b.id] then
			continue
		end
		if kept[b.id] or linked[b.id] then
			addFixed(rec.trunk, startY(b.id, f.height), b.id, if kept[b.id] then "kept" else "hollow")
			continue
		end
		if not inFan(b.id) then
			addFixed(rec.trunk, startY(b.id, f.height), b.id, "apart")
			continue
		end
		-- where its feet line comes out of the bark, and how far on its body stays in other drawn wood
		local te = TreeFixes.exitT(reg, b, trunk)
		local e = reg:pointAt(b, te)
		local own = `route{b.id}`
		local L = b.length
		local step = 0.25 / L
		local lastIn = te
		local t = te
		while t <= 1 do
			local p = reg:pointAt(b, t)
			local worst = math.huge
			for _, up in { 0.25, TreeFit.C.body } do
				local dd = TreeFit.woodAt(fit, tree, p.x, p.y + (b.visualOffset or lift) + up, p.z, own)
				worst = math.min(worst, dd)
			end
			if worst < -R.clearDeep then
				lastIn = t
			elseif (t - lastIn) * L >= 1.5 then
				break
			end
			t += step
		end
		local buried = math.max(0, (lastIn - te) * L)
		-- the bearing round the trunk where it comes out
		local ta = samples[1]
		local bd = math.huge
		for _, s in samples do
			if math.abs(s.y - e.y) < bd then
				ta, bd = s, math.abs(s.y - e.y)
			end
		end
		local bearing = math.deg(math.atan2(e.x - ta.x, e.z - ta.z)) % 360
		table.insert(movable, {
			id = b.id,
			name = b.name,
			te = te,
			exitY = e.y,
			ex = e.x,
			ey = e.y,
			ez = e.z,
			inside = te * L,
			buried = buried,
			bearing = bearing,
			length = L,
		})
	end
	if #movable == 0 then
		continue
	end
	totals.trees += 1
	totals.walks += #movable
	table.sort(movable, function(a, b)
		if a.exitY ~= b.exitY then
			return a.exitY < b.exitY
		end
		return a.id < b.id
	end)
	local taken: { any } = {}
	for _, f in fixed[rec.trunk] or {} do
		local fr = cur:get(f.id)
		table.insert(taken, {
			y = f.y,
			id = f.id,
			start = fr.points[1],
			inside = TreeFit.insidePoints(fit, tree, cur, fr),
		})
	end
	local nFixed = #(fixed[rec.trunk] or {})
	-- the walks that run through another limb go first; the rest are slotted lowest exit first
	local keep, dropList = {}, {}
	for _, m in movable do
		if m.buried > R.buried then
			table.insert(dropList, { m = m, why = "buried" })
		else
			table.insert(keep, m)
		end
	end
	-- the reach of a fork round where its walk comes out: wider on a trunk sampled coarsely (the giants)
	local spacing = (samples[#samples].y - samples[1].y) / math.max(#samples - 1, 1)
	local k = math.max(1, spacing / R.spacingRef)
	local below, above = R.below * k, R.above * k
	-- two walks may share a fork when they leave the trunk on opposite sides: rules.pairBearing degrees or more round,
	-- where they come out of the bark rules.pairApart studs or more apart
	local function pairOK(m: any, o: any): boolean
		local db = math.abs((o.bearing - m.bearing + 180) % 360 - 180)
		local apart = math.sqrt((o.ex - m.ex) ^ 2 + (o.ey - m.ey) ^ 2 + (o.ez - m.ez) ^ 2)
		return db >= R.pairBearing and apart >= R.pairApart
	end
	-- (the walk raised to a fork at y: where it starts and where its feet line runs inside the trunk, TreeFit's
	-- crossings)
	local shapes: { [string]: any } = {}
	local function shape(m: any, y: number): any
		local key = `{m.id}@{y}`
		local got = shapes[key]
		if got then
			return got
		end
		local rec = TreeFixes.raise(reg, reg:get(m.id), trunk, y)
		local full = table.clone(recById[m.id])
		full.points, full.length, full.sampleCount = rec.points, rec.length, rec.sampleCount
		local one = Registry.fromRecords({ full }, 2.5)
		local r = one:get(m.id)
		got = {
			start = r.points[1],
			inside = TreeFit.insidePoints(fit, tree, one, r),
		}
		shapes[key] = got
		return got
	end
	local function dist(p: any, q: any): number
		return math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2)
	end
	-- two walks whose feet lines come within rules.cross inside the trunk (not the two of one fork)
	local function crosses(a: any, b: any): boolean
		if dist(a.start, b.start) < 1.5 then
			return false
		end
		for _, p in a.inside do
			for _, q in b.inside do
				if dist(p, q) < R.cross then
					return true
				end
			end
		end
		return false
	end
	-- may walk m have its fork at height y: every other fork, fixed or assigned, rules.gap or more away (or the one walk
	-- there its opposite pair), and no walk crossing its own inside the trunk
	local function fits(m: any, y: number): boolean
		local near = nil
		for _, o in taken do
			if o.id ~= m.id and math.abs(o.y - y) < R.gap then
				if near or not o.walk or math.abs(o.y - y) > 0.01 or not pairOK(m, o.walk) then
					return false
				end
				near = o
			end
		end
		local mine = shape(m, y)
		for _, o in taken do
			if o.id ~= m.id then
				local theirs = if o.walk then shape(o.walk, o.y) else o
				if crosses(mine, theirs) then
					return false
				end
			end
		end
		return true
	end
	local slotOf: { [number]: any } = {}
	-- (first each walk, lowest exit first, at the lowest height in its reach that fits: the forks in the order their
	-- walks come out)
	for _, m in keep do
		local placed = false
		local order = {}
		for _, s in samples do
			if s.y >= m.exitY - below and s.y <= m.exitY + above then
				table.insert(order, s.y)
			end
		end
		for _, y in order do
			if fits(m, y) then
				local slot = { y = y, id = m.id, walk = m }
				table.insert(taken, slot)
				slotOf[m.id] = slot
				placed = true
				break
			end
		end
		if not placed then
			table.insert(dropList, { m = m, why = "crowded" })
		end
	end
	-- then each fork as near where its walk comes out as the others allow (the highest first, twice over)
	for _ = 1, 2 do
		for i = #keep, 1, -1 do
			local m = keep[i]
			local slot = slotOf[m.id]
			if slot then
				local order = {}
				for _, s in samples do
					if s.y >= m.exitY - below and s.y <= m.exitY + above then
						table.insert(order, s.y)
					end
				end
				table.sort(order, function(a, b)
					return math.abs(a - m.exitY) < math.abs(b - m.exitY)
				end)
				for _, y in order do
					if math.abs(y - m.exitY) >= math.abs(slot.y - m.exitY) then
						break
					end
					if fits(m, y) then
						slot.y = y
						break
					end
				end
			end
		end
	end
	local atY: { [number]: number } = {}
	for _, m in keep do
		local slot = slotOf[m.id]
		if slot then
			m.forkY = slot.y
			atY[slot.y] = (atY[slot.y] or 0) + 1
		end
	end
	for _, n in atY do
		if n > 1 then
			totals.paired += n
		end
	end
	local row = { trunk = rec.trunk, label = tree.label, walks = #movable, fixed = nFixed, dropped = {}, forks = {} }
	for _, m in keep do
		if m.forkY then
			totals.spread += 1
			table.insert(entries, {
				route = m.id,
				trunk = rec.trunk,
				name = m.name,
				action = "raise",
				height = r2(m.forkY),
				why = string.format(
					"D57 spread%s: leaves the trunk where its drawn bough comes out of the bark (%.1f st in), its fork %+.1f st from there",
					if raisedD56[m.id] then " " .. D56_RAISED else "",
					m.inside,
					m.forkY - m.exitY
				),
			})
			table.insert(row.forks, { id = m.id, y = r2(m.forkY), exit = r2(m.exitY), bearing = math.floor(m.bearing) })
		end
	end
	for _, x in dropList do
		local m = x.m
		totals.dropped += 1
		if x.why == "buried" then
			totals.buried += 1
		else
			totals.crowded += 1
		end
		table.insert(entries, {
			route = m.id,
			trunk = rec.trunk,
			name = m.name,
			action = "drop",
			why = if x.why == "buried"
				then string.format(
					"D57 spread: its walk stays inside another drawn limb for %.1f st past the bark (the squirrel ran through it)",
					m.buried
				)
				else string.format(
					"D57 spread: its drawn bough leaves the trunk in a fan of %d; no fork free within %.1f st of where it comes out",
					#movable,
					R.below
				),
		})
		table.insert(row.dropped, { id = m.id, why = x.why, buried = r2(m.buried) })
	end
	table.insert(treeRows, row)
end
table.sort(entries, function(a, b)
	return a.route < b.route
end)
print(
	string.format(
		"%d harvested trees, %d walks: %d spread, %d dropped (%d through another limb, %d crowded), %d in opposite pairs",
		totals.trees,
		totals.walks,
		totals.spread,
		totals.dropped,
		totals.buried,
		totals.crowded,
		totals.paired
	)
)
local hist = {}
for _, r in treeRows do
	local left = r.walks - #r.dropped
	hist[left] = (hist[left] or 0) + 1
end
for k = 0, 30 do
	if hist[k] then
		print(`  {k} walks left (+ fixed): {hist[k]} trees`)
	end
end
fs.writeDir("build/review")
fs.writeFile(
	"build/review/tree_spread.json",
	serde.encode("json", { rules = R, totals = totals, entries = entries, trees = treeRows }, true)
)
print("-> build/review/tree_spread.json")
if write then
	local out = {}
	local moved: { [number]: boolean } = {}
	for _, e in entries do
		moved[e.route] = true
	end
	for _, e in doc.routes do
		local d57 = string.find(e.why or "", "D57", 1, true) ~= nil
		if e.action == "keep" or droppedD56[e.route] or (e.action == "raise" and not d57 and not moved[e.route]) then
			table.insert(out, e)
		elseif e.action == "raise" and d57 and raisedD56[e.route] and not moved[e.route] then
			error(`route {e.route}: D56's raise lost (restore it from git before spreading again)`)
		end
	end
	for _, e in entries do
		table.insert(out, e)
	end
	table.sort(out, function(a, b)
		return a.route < b.route
	end)
	doc.routes = out
	doc.spread = R
	fs.writeFile("data/tree_fit.json", serde.encode("json", doc, true))
	print(`-> data/tree_fit.json ({#out} routes)`)
end
