--!strict
-- tools/blender/trees/dump_fixes.luau: the D56/D57 tree fixes (generated/TreeFixes.luau: Shared/World/TreeFixes over
-- data/tree_fit.json) as the harvest's JSON shapes, in HTML units, for the Blender trees (fixes.py merges them into
-- treegen's data, so a tree is drawn round the walks the game has: D57, the boughs leave the trunk staggered where
-- their walks do, not fanned from the crown point):
--   lune run tools/blender/trees/dump_fixes.luau [generated/TreeFixes.luau] [build/tree_fixes/fixes.json]
-- Writes the dropped walks' ids, the raised walks whole (id, name, kind, points, surfaceRadius, trunkClearance,
-- visualOffset, length: units; sampleCount), their samples (the game's sampleCount arc-length points, units) and
-- their canopy forks (trunk, branch, t, height and origin in units).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Curve = require("../../../src/shared/Routes/Curve")

local src = process.args[1] or "generated/TreeFixes.luau"
local out = process.args[2] or "build/tree_fixes/fixes.json"
local SPU = 2.5
local compiled = luau.load(fs.readFile(src), { debugName = src })()
local function u(v: number): number
	return math.floor(v / SPU * 1e6 + 0.5) / 1e6
end
local routes, samples, forks = {}, {}, {}
for _, r in compiled.raised or {} do
	local pts, vecs = {}, {}
	for i, p in r.points do
		pts[i] = { u(p[1]), u(p[2]), u(p[3]) }
		vecs[i] = Curve.vec3(p[1], p[2], p[3])
	end
	table.insert(routes, {
		id = r.id,
		name = r.name,
		kind = r.kind,
		points = pts,
		surfaceRadius = u(r.surfaceRadius),
		trunkClearance = if r.trunkClearance then u(r.trunkClearance) else nil,
		visualOffset = if r.visualOffset then u(r.visualOffset) else nil,
		length = u(r.length),
		sampleCount = r.sampleCount,
	})
	local s = {}
	for i, p in Curve.new(vecs):getSpacedPoints(r.sampleCount - 1) do
		s[i] = { u(p.x), u(p.y), u(p.z) }
	end
	table.insert(samples, { r.id, s })
end
for _, f in compiled.raisedForks or {} do
	table.insert(forks, {
		trunk = f.trunk,
		branch = f.branch,
		t = f.t,
		height = u(f.height),
		origin = { u(f.origin[1]), u(f.origin[2]), u(f.origin[3]) },
		outward = f.outward,
	})
end
local dir = string.match(out, "^(.*)/[^/]+$")
if dir then
	fs.writeDir(dir)
end
fs.writeFile(
	out,
	serde.encode("json", {
		["$schema"] = "tree fixes for the Blender trees (HTML units)",
		drop = compiled.drop or {},
		routes = routes,
		samples = samples,
		forks = forks,
	}, true)
)
print(`{#routes} raised walks, {#(compiled.drop or {})} dropped -> {out}`)
