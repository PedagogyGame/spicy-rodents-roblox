--!strict
-- The D56 tree fit (BRIEF_ADDENDUM D56, owner 2026-12-19: "make the branches, on some trees work better, you can lower
-- or raise or remove at will, but dont alter most of them, polish lightly most of them and make sure the mechanics work
-- for the trees"; climbing a trunk the squirrel sank into the bark, a squirrel stuck in a fork). Every tree of the
-- town (the 95 harvested and their D32 grown boughs, the planted copies, the D34 woods, the D35 climbs) against the
-- wood drawn for it (tests/lib/TreeFit: its header says what is measured and from which art):
--   * no walk deeper than X in wood past its fork, nor at its fork more than the fork's limit; no feet more than Y
--     over (or in) their own bark; no walk ending past the wood under it;
--   * every trunk climb puts the paws on the drawn bark within Z, round the trunk (the hollow trees' staves, the
--     climbs' own trunks: Routes/Motion.barkRadius);
--   * no walk through a building, nor run straight up for 12 studs (but the bridges to the wires), forks crossing
--     inside a trunk few;
--   * the knot-holes in the bark, none in the air or buried, none under the paws;
--   * the fixes few (data/tree_fit.json: D56's light polish), every harvested tree still with its boughs, the
--     hollows' ways out and the nooks' boughs still there;
--   * no fans (D57, owner 2026-12-22: "where they all leave the same exact spot, like 8 branches or so so often, i dont
--     like that, it means you run right through the branch"): never three walks leaving a trunk within 1.5 studs of
--     each other, two only on opposite sides; the walks staggered up the trunk (tools/review/tree_fit_spread.luau),
--     forks crossing inside a trunk fewer.
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local TreeFixes = require("@shared/World/TreeFixes")
local TreeFit = require("@tests/lib/TreeFit")

local X = 0.9 -- studs: a body past its fork at most this deep in wood not its own
local FORK = 1.2 -- studs: at its fork (the stretch drawn there)
local Y = 0.7 -- studs: feet at most this far over or into their own bark (float 0.5 is the check's own limit)
local Z = 0.3 -- studs: the climb's paws off the drawn bark, round the trunk, at most
local UPRIGHT = 12 -- studs run straight up in one piece, at most (a bridge to a wire excepted)

return function(t)
	Height.configure(require("../../generated/TerrainExtensions") :: any)
	local d = Data.default()
	local fit = TreeFit.build(d)
	local report = TreeFit.check(fit)
	local ranked = TreeFit.rank(report)
	local doc = serde.decode("json", fs.readFile("data/tree_fit.json"))

	t.test("every tree is measured: the harvested and planted with their art, the woods, the climbs", function()
		local by: { [string]: number } = {}
		for _, tree in fit.trees do
			by[tree.source] = (by[tree.source] or 0) + 1
		end
		t.eq(by.art, 96) -- 95 harvested and the planted P2 with its own Model
		t.eq(by["art copy"], 2)
		t.eq(by.woods, 295)
		t.truthy((by.climb or 0) >= 40, `{by.climb} climbs`)
		print(
			`      {#fit.trees} trees, {#fit.segs} tubes of wood; worst: {ranked[1].tree.label} {ranked[1].score} st, {ranked[2].tree.label} {ranked[2].score} st`
		)
	end)

	t.test("no walk deeper than X in wood, nor at its fork past the limit; feet on their own bark within Y", function()
		local deep, fork, float, sink, tip = 0, 0, 0, 0, 0
		for _, r in report.trees do
			for _, w in r.walks do
				t.truthy(w.deep <= X, `{r.tree.label} {w.route} {w.name}: {w.deep} st in wood ({w.deepWhat})`)
				t.truthy(w.fork <= FORK, `{r.tree.label} {w.route} {w.name}: {w.fork} st in wood at its fork`)
				if not w.crook then
					t.truthy(w.float <= Y, `{r.tree.label} {w.route} {w.name}: feet {w.float} st over the bark`)
					t.truthy(w.sink <= Y, `{r.tree.label} {w.route} {w.name}: feet {w.sink} st in the bark`)
					t.truthy(w.pastTip <= 0.5, `{r.tree.label} {w.route} {w.name}: {w.pastTip} st past the wood`)
				end
				deep, fork = math.max(deep, w.deep), math.max(fork, w.fork)
				if not w.crook then
					float, sink, tip = math.max(float, w.float), math.max(sink, w.sink), math.max(tip, w.pastTip)
				end
			end
		end
		print(
			`      worst: in wood {deep} st, at a fork {fork} st, feet over the bark {float} st, in it {sink} st, past a tip {tip} st`
		)
	end)

	t.test("every climb's paws on the drawn bark within Z, round the trunk", function()
		local worst, float = 0, 0
		for _, r in report.trees do
			t.truthy(r.climbWorst <= Z, `{r.tree.label}: the paws {r.climbWorst} st in the bark at t {r.climbAt}`)
			t.truthy(r.climbFloat <= Z, `{r.tree.label}: the paws {r.climbFloat} st off the bark`)
			worst, float = math.max(worst, r.climbWorst), math.max(float, r.climbFloat)
		end
		print(`      worst climb: {worst} st into the bark, {float} st off it`)
	end)

	t.test("the hollow trees' and the climbs' trunks carry their drawn bark; the rest the climb's taper", function()
		local fixes = d:module("TreeFixes") :: any
		t.truthy(#fixes.bark >= 6, `{#fixes.bark} hollow trunks with their staves' bark`)
		local reg = d:routes()
		for _, b in fixes.bark do
			local trunk = reg:get(b.trunk) :: any
			t.deepEq(trunk.bark, b.bark)
			t.eq(#b.bark, TreeFixes.C.barkSteps + 1)
		end
		local climbs = 0
		for _, tree in fit.trees do
			if tree.source == "climb" then
				local trunk = reg:get(tree.trunk) :: any
				t.truthy(trunk.bark ~= nil, `{tree.label}: its bake's trunk`)
				climbs += 1
			end
		end
		t.truthy(climbs >= 40, `{climbs} climbs`)
	end)

	t.test("no walk through a building or another tree; none run straight up for 12 studs but a bridge", function()
		-- (a walk data/tree_fit.json keeps as it is, with its reason: the street trees' upright boughs, D21)
		local kept: { [number]: boolean } = {}
		for _, e in doc.routes do
			if e.action == "keep" then
				kept[e.route] = true
			end
		end
		local wires, trees, crossings = 0, 0, 0
		for _, r in report.trees do
			for _, w in r.walks do
				t.eq(w.house, 0, `{r.tree.label} {w.route} {w.name}: {w.house} st in {w.houseId}`)
				if w.kind ~= "bridge" and not kept[w.route] then
					t.truthy(w.uprightRun < UPRIGHT, `{r.tree.label} {w.route} {w.name}: straight up {w.uprightRun} st`)
				end
				wires += w.wire
				trees += w.tree
			end
			crossings += #r.crossings
		end
		t.truthy(wires <= 2.5, `{wires} st by a wire`)
		t.truthy(trees <= 2, `{trees} st in another tree`)
		t.truthy(crossings <= 4, `{crossings} forks crossing inside a trunk`)
		print(`      {wires} st by a wire, {trees} st in another tree's wood, {crossings} crossings in a trunk`)
	end)

	t.test("the knot-holes: in the bark (none in the air, none buried), none under the paws", function()
		local list = TreeFit.stashes(fit)
		t.truthy(#list >= 700, `{#list} knot-holes`)
		local near = 0
		for _, s in list do
			t.truthy(s.gap <= 0.3, `nook {s.route}: its knot-hole {s.gap} st off the bark`)
			t.truthy(s.gap >= -0.75, `nook {s.route}: its knot-hole {-s.gap} st in the wood`)
			t.truthy(s.onRoute >= 0.3, `nook {s.route}: its knot-hole {s.onRoute} st from the paws`)
			if s.onRoute < 0.9 then
				near += 1
			end
		end
		t.truthy(near <= 8, `{near} knot-holes within 0.9 st of the paws`)
	end)

	t.test(
		"the fixes each have their reason, D56's few; the D57 spread drops few; every tree keeps its boughs",
		function()
			local trees: { [number]: boolean } = {}
			local d56Trees: { [number]: boolean } = {}
			local raised, dropped, kept, d56Dropped, d57Dropped = 0, 0, 0, 0, 0
			local d57DropsOf: { [number]: number } = {}
			for _, e in doc.routes do
				t.truthy(type(e.why) == "string" and #e.why > 10, `{e.route}: why`)
				if e.action == "keep" then
					kept += 1
					continue
				end
				trees[e.trunk] = true
				-- (D57 spread the fans of every harvested tree: its entries say so; the rest are D56's light polish)
				local d57 = string.find(e.why, "D57", 1, true) ~= nil
				if not d57 then
					d56Trees[e.trunk] = true
				end
				if e.action == "raise" then
					raised += 1
				elseif e.action == "drop" then
					dropped += 1
					if d57 then
						d57Dropped += 1
						d57DropsOf[e.trunk] = (d57DropsOf[e.trunk] or 0) + 1
					else
						d56Dropped += 1
					end
				end
			end
			local changed, d56Changed = 0, 0
			for _ in trees do
				changed += 1
			end
			for _ in d56Trees do
				d56Changed += 1
			end
			t.truthy(d56Changed <= 30, `{d56Changed} trees changed by D56`)
			t.truthy(d56Dropped <= 25, `{d56Dropped} boughs dropped by D56`)
			-- (D57: a walk whose drawn bough leaves in a fan with no free spot near it is dropped: few, at most 3 a tree)
			t.truthy(d57Dropped <= 30, `{d57Dropped} boughs dropped by the D57 spread`)
			for trunk, n in d57DropsOf do
				t.truthy(n <= 3, `trunk {trunk}: {n} boughs dropped by the spread`)
			end
			local reg = d:routes()
			local fixes = d:module("TreeFixes") :: any
			for _, id in fixes.drop do
				t.eq(reg:get(id), nil, `{id} dropped`)
			end
			local forksOf: { [number]: number } = {}
			for _, rec in d:forks() do
				forksOf[rec.trunk] = #rec.forks
				for _, f in rec.forks do
					t.truthy(reg:get(f.branch) ~= nil, `fork {rec.trunk} -> {f.branch}`)
				end
			end
			for trunk in trees do
				t.truthy((forksOf[trunk] or 0) >= 5, `trunk {trunk}: {forksOf[trunk]} boughs left`)
			end
			print(
				`      {changed} trees changed: {raised} boughs raised, {dropped} dropped ({d57Dropped} by the D57 spread); {kept} kept on purpose`
			)
		end
	)

	t.test(
		"a raised bough leaves its trunk where it comes out of the bark, on a trunk sample, its fork with it",
		function()
			local reg = d:routes()
			local fixes = d:module("TreeFixes") :: any
			local forkOf: { [number]: any } = {}
			for _, rec in d:forks() do
				for _, f in rec.forks do
					forkOf[f.branch] = { trunk = rec.trunk, f = f }
				end
			end
			for _, rec in fixes.raised do
				local r = reg:get(rec.id) :: any
				local fk = forkOf[rec.id]
				t.truthy(fk ~= nil, `{rec.id}: its fork`)
				local trunk = reg:get(fk.trunk) :: any
				local start = reg:pointAt(r, 0)
				local on = false
				for _, s in reg:samples(trunk) do
					if math.abs(s.x - start.x) + math.abs(s.y - start.y) + math.abs(s.z - start.z) < 1e-3 then
						on = true
					end
				end
				t.truthy(on, `{r.name}: starts on a sample of its trunk`)
				t.near(fk.f.height, start.y, 1e-3)
				t.truthy(TreeFixes.exitT(reg, r, trunk) * r.length <= 6, `{r.name}: out of the bark at once`)
			end
		end
	)

	t.test("no fans: never three walks leaving a trunk at one spot, two only on opposite sides (D57)", function()
		local pairs_ = 0
		for _, f in TreeFit.fans(fit) do
			t.truthy(
				#f.ids <= 2,
				`{f.tree.label} ({f.tree.trunk}): {#f.ids} walks leave at one spot ({table.concat(f.ids, " ")})`
			)
			t.truthy(
				f.least >= 60,
				`{f.tree.label}: walks {table.concat(f.ids, " ")} leave together {f.least} degrees apart`
			)
			pairs_ += 1
		end
		print(`      {pairs_} spots where two walks leave a trunk together, on opposite sides`)
	end)

	t.test("the hollows' ways out and perches, and every nook's bough, are still routes", function()
		local reg = d:routes()
		for _, h in (d:module("HollowTrees") :: any).hollows do
			for _, m in h.mouths or {} do
				if m.link then
					t.truthy(reg:get(m.link) ~= nil, `{h.id}: mouth link {m.link}`)
				end
			end
			for _, id in h.perches or {} do
				t.truthy(reg:get(id) ~= nil, `{h.id}: perch {id}`)
			end
		end
		for _, p in (d:module("BranchNooks") :: any).places do
			t.truthy(reg:get(p.parent) ~= nil, `nook {p.route}: its bough {p.parent}`)
			t.truthy(reg:get(p.route) ~= nil, `nook {p.route}`)
		end
	end)
end
