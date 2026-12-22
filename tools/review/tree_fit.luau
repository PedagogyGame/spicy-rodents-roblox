--!strict
-- tools/review/tree_fit.luau: every tree's climbing routes against its drawn wood, worst first (D56; tests/lib/TreeFit
-- is the check, tests/unit/tree_fit.spec.luau holds its limits). Prints a table and writes the numbers.
-- Usage (repo root): lune run tools/review/tree_fit.luau [--top N] [--out build/review/tree_fit.json] [--walks]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Data = require("../../src/shared/Data")
local Height = require("../../src/shared/World/Height")
local TreeFit = require("../../tests/lib/TreeFit")

local top, out, walks = 25, "build/review/tree_fit.json", false
for i, a in process.args do
	if a == "--top" then
		top = tonumber(process.args[i + 1]) or top
	elseif a == "--out" then
		out = process.args[i + 1]
	elseif a == "--walks" then
		walks = true
	end
end

Height.configure(require("../../generated/TerrainExtensions") :: any)

local t0 = os.clock()
local fit = TreeFit.build(Data.default())
local report = TreeFit.check(fit)
local ranked = TreeFit.rank(report)
local function r2(v: number): number
	return math.floor(v * 100 + 0.5) / 100
end

local totals = {
	trees = #ranked,
	failing = 0,
	walks = 0,
	deepRun = 0,
	floatRun = 0,
	sinkRun = 0,
	pastTip = 0,
	steep = 0,
	house = 0,
	wire = 0,
	tree = 0,
	forkRun = 0,
	worstFork = 0,
	crossings = 0,
	climbRun = 0,
	worstDeep = 0,
	worstFloat = 0,
	worstClimb = 0,
	worstClimbFloat = 0,
	score = 0,
}
local rows = {}
for _, r in ranked do
	if r.score > 0 then
		totals.failing += 1
	end
	totals.score += r.score
	totals.crossings += #r.crossings
	totals.climbRun += r.climbRun
	totals.worstClimb = math.max(totals.worstClimb, r.climbWorst)
	totals.worstClimbFloat = math.max(totals.worstClimbFloat, r.climbFloat)
	local wl = {}
	for _, w in r.walks do
		totals.walks += 1
		for _, k in { "deepRun", "floatRun", "sinkRun", "pastTip", "steep", "house", "wire", "tree", "forkRun" } do
			(totals :: any)[k] += (w :: any)[k]
		end
		totals.worstDeep = math.max(totals.worstDeep, w.deep)
		totals.worstFork = math.max(totals.worstFork, w.fork)
		if not w.crook then
			totals.worstFloat = math.max(totals.worstFloat, w.float, w.sink)
		end
		table.insert(wl, {
			route = w.route,
			name = w.name,
			kind = w.kind,
			crook = w.crook,
			length = r2(w.length),
			deep = r2(w.deep),
			deepRun = r2(w.deepRun),
			deepWhat = w.deepWhat,
			float = r2(w.float),
			sink = r2(w.sink),
			floatRun = r2(w.floatRun),
			sinkRun = r2(w.sinkRun),
			pastTip = r2(w.pastTip),
			steep = r2(w.steep),
			maxSlope = r2(w.maxSlope),
			house = r2(w.house),
			houseId = w.houseId,
			wire = r2(w.wire),
			tree = r2(w.tree),
			treeWhat = w.treeWhat,
			fork = r2(w.fork),
			forkRun = r2(w.forkRun),
		})
	end
	table.insert(rows, {
		label = r.tree.label,
		source = r.tree.source,
		art = r.tree.art,
		trunk = r.tree.trunk,
		hollow = r.tree.hollow,
		score = r.score,
		climbWorst = r2(r.climbWorst),
		climbAt = r2(r.climbAt),
		climbFloat = r2(r.climbFloat),
		climbRound = r2(r.climbRound),
		climbRun = r2(r.climbRun),
		forkBlock = r2(r.forkBlock),
		crossings = r.crossings,
		walks = wl,
	})
end
for k, v in totals :: any do
	if type(v) == "number" then
		(totals :: any)[k] = r2(v)
	end
end
local stashes = TreeFit.stashes(fit)
local st = { count = #stashes, floating = 0, buried = 0, onRoute = 0, worstGap = 0, worstBury = 0 }
for _, s in stashes do
	if s.gap > 0.3 then
		st.floating += 1
	end
	if s.gap < -0.45 then
		st.buried += 1
	end
	if s.onRoute < 0.9 then
		st.onRoute += 1
	end
	st.worstGap = math.max(st.worstGap, r2(s.gap))
	st.worstBury = math.max(st.worstBury, r2(-s.gap))
end

print(
	string.format(
		"%d trees in %.1f s; failing %d; score %.1f studs",
		#ranked,
		os.clock() - t0,
		totals.failing,
		totals.score
	)
)
print(
	string.format(
		"walks %d: at the fork in wood %.1f st (worst %.2f); in wood %.1f st (worst %.2f), floating %.1f, sunk %.1f (worst %.2f), past tip %.1f, steep %.1f, house %.1f, wire %.1f, other tree %.1f; crossings in trunks %d",
		totals.walks,
		totals.forkRun,
		totals.worstFork,
		totals.deepRun,
		totals.worstDeep,
		totals.floatRun,
		totals.sinkRun,
		totals.worstFloat,
		totals.pastTip,
		totals.steep,
		totals.house,
		totals.wire,
		totals.tree,
		totals.crossings
	)
)
print(
	string.format(
		"climbs: off the bark %.1f st of height; worst sink %.2f, worst float %.2f",
		totals.climbRun,
		totals.worstClimb,
		totals.worstClimbFloat
	)
)
print(
	string.format(
		"stashes %d: floating %d (worst %.2f), buried %d (worst %.2f), on a walk %d",
		st.count,
		st.floating,
		st.worstGap,
		st.buried,
		st.worstBury,
		st.onRoute
	)
)
-- the spots where several walks leave a trunk together (D57): a fan is three or more; two make a pair
local fans = TreeFit.fans(fit)
local fanRows = {}
local fan = { spots = #fans, fans = 0, biggest = 0, walks = 0, trees = 0, pairs = 0, leastPair = 360 }
local fanTrees: { [number]: boolean } = {}
for _, f in fans do
	fan.walks += #f.ids
	fan.biggest = math.max(fan.biggest, #f.ids)
	if #f.ids >= 3 then
		fan.fans += 1
		fanTrees[f.tree.n] = true
	else
		fan.pairs += 1
		fan.leastPair = math.min(fan.leastPair, math.floor(f.least))
	end
	table.insert(fanRows, { tree = f.tree.label, trunk = f.tree.trunk, ids = f.ids, least = math.floor(f.least) })
end
for _ in fanTrees do
	fan.trees += 1
end
print(
	string.format(
		"fans (3+ walks leaving a trunk at one spot): %d on %d trees, biggest %d; pairs %d (least %d degrees apart); walks sharing a spot %d",
		fan.fans,
		fan.trees,
		fan.biggest,
		fan.pairs,
		fan.leastPair,
		fan.walks
	)
)
for i, f in fanRows do
	if i > 10 or #f.ids < 3 then
		break
	end
	print(`  {f.tree} ({f.trunk}): {#f.ids} walks {table.concat(f.ids, " ")}`)
end
print("")
print(
	"rank score  tree                              src        art        trunk  climb(sink/float/round/run) fork  crossings  walks failing"
)
for i, r in rows do
	if i > top then
		break
	end
	local bad = {}
	for _, w in r.walks do
		local why = {}
		if w.deepRun > 0 then
			table.insert(why, `in wood {w.deepRun}st ({w.deep}: {w.deepWhat})`)
		end
		if w.forkRun > 0 then
			table.insert(why, `fork {w.forkRun}st ({w.fork})`)
		end
		if w.floatRun > 0 then
			table.insert(why, `float {w.floatRun}st ({w.float})`)
		end
		if w.sinkRun > 0 then
			table.insert(why, `sunk {w.sinkRun}st ({w.sink})`)
		end
		if w.pastTip > 0 then
			table.insert(why, `past tip {w.pastTip}`)
		end
		if w.steep > 0 then
			table.insert(why, `steep {w.steep}st ({w.maxSlope} deg)`)
		end
		if w.house > 0 then
			table.insert(why, `house {w.house}st {w.houseId}`)
		end
		if w.wire > 0 then
			table.insert(why, `wire {w.wire}st`)
		end
		if w.tree > 0 then
			table.insert(why, `tree {w.tree}st {w.treeWhat}`)
		end
		if #why > 0 then
			table.insert(bad, `{w.route}: {table.concat(why, ", ")}`)
		end
	end
	print(
		string.format(
			"%4d %6.1f  %-33s %-10s %-10s %5d  %5.2f %5.2f %5.2f %5.1f  %4.2f  %d  %d",
			i,
			r.score,
			string.sub(r.label .. (if r.hollow then ` ({r.hollow})` else ""), 1, 33),
			r.source,
			r.art or "",
			r.trunk,
			r.climbWorst,
			r.climbFloat,
			r.climbRound,
			r.climbRun,
			r.forkBlock,
			#r.crossings,
			#bad
		)
	)
	if walks then
		for _, b in bad do
			print("            " .. b)
		end
		for _, c in r.crossings do
			print(string.format("            crossing %d x %d (%.2f st apart inside the trunk)", c[1], c[2], c[3]))
		end
	end
end
fs.writeDir(string.match(out, "^(.*)/[^/]+$") or ".")
fs.writeFile(
	out,
	serde.encode("json", { totals = totals, stashes = st, fans = fan, fanSpots = fanRows, trees = rows }, true)
)
print(`-> {out}`)
