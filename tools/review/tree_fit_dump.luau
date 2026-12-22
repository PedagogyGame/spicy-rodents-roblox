--!strict
-- tools/review/tree_fit_dump.luau: what tools/review/tree_fit_render.py draws for a few trees (D56 before/after renders):
-- each tree's drawn wood (tests/lib/TreeFit's tubes), every walk's drawn feet with where the body is in wood, the
-- knot-holes, the climb's paws round the trunk at a few heights, and where each walk leaves the trunk (D57).
-- Usage (repo root): lune run tools/review/tree_fit_dump.luau OUT.json TRUNK [TRUNK ...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Data = require("../../src/shared/Data")
local Height = require("../../src/shared/World/Height")
local TreeFit = require("../../tests/lib/TreeFit")

Height.configure(require("../../generated/TerrainExtensions") :: any)

local out = process.args[1]
local want: { [number]: boolean } = {}
for i = 2, #process.args do
	want[tonumber(process.args[i]) :: number] = true
end

local fit = TreeFit.build(Data.default(), { skipWoods = true })
local reg = fit.reg
local function r2(v: number): number
	return math.floor(v * 100 + 0.5) / 100
end

local trees = {}
for _, tree in fit.trees do
	if want[tree.trunk] then
		local rep = TreeFit.checkTree(fit, tree)
		local wood = {}
		for _, i in tree.segs do
			local s = fit.segs[i]
			table.insert(
				wood,
				{ r2(s.ax), r2(s.ay), r2(s.az), r2(s.bx), r2(s.by), r2(s.bz), r2(s.ra), r2(s.rb), s.kind }
			)
		end
		local walks = {}
		for _, id in tree.walks do
			local r = reg:get(id)
			if r then
				local pts = {}
				local n = math.max(4, math.ceil(r.length / 0.5))
				local tj = TreeFit.forkT(fit, r)
				for i = 0, n do
					local t = i / n
					local f = TreeFit.drawnFeet(fit, r, t)
					table.insert(pts, { r2(f.x), r2(f.y), r2(f.z), if t < tj then 1 else 0 })
				end
				local w = nil
				for _, x in rep.walks do
					if x.route == id then
						w = x
					end
				end
				table.insert(walks, {
					id = id,
					kind = r.kind,
					pts = pts,
					-- (where it leaves the trunk: its fork on the trunk's axis, D57)
					start = { r2(r.points[1].x), r2(r.points[1].y), r2(r.points[1].z) },
					nook = r.origin == "branchNook",
					deep = if w then r2(w.deep) else 0,
					fork = if w then r2(w.fork) else 0,
					upright = if w then r2(w.uprightRun) else 0,
				})
			end
		end
		local trunk = reg:get(tree.trunk)
		local paws = {}
		if trunk then
			for k = 0, 7 do
				local a = 2 * math.pi * k / 8 + 0.1
				local line = {}
				for i = 0, 20 do
					local p = TreeFit.drawnPaws(fit, trunk, i / 20, math.sin(a), math.cos(a))
					table.insert(line, { r2(p.x), r2(p.y), r2(p.z) })
				end
				table.insert(paws, line)
			end
		end
		local holes = {}
		for _, s in TreeFit.stashes(fit) do
			if s.trunk == tree.trunk then
				for _, p in fit.nooks.places do
					if p.route == s.route and p.stash then
						table.insert(holes, { r2(p.stash[1]), r2(p.stash[2]), r2(p.stash[3]), r2(s.gap) })
					end
				end
			end
		end
		-- (the biggest spot where several walks leave the trunk together, D57)
		local fan = 1
		for _, f in TreeFit.fans(fit) do
			if f.tree == tree then
				fan = math.max(fan, #f.ids)
			end
		end
		table.insert(trees, {
			label = tree.label,
			fan = fan,
			trunk = tree.trunk,
			hollow = tree.hollow,
			art = tree.art,
			score = rep.score,
			climb = { r2(rep.climbWorst), r2(rep.climbFloat) },
			crossings = #rep.crossings,
			wood = wood,
			walks = walks,
			paws = paws,
			holes = holes,
		})
	end
end
fs.writeFile(out, serde.encode("json", { trees = trees }))
print(`{#trees} trees -> {out}`)
