--!strict
-- tools/bake/yards: Lune bake of the yards' garden things (owner D52: flower clumps, planters, low hedges, birdbaths,
-- hose reels, a few gnomes) into build/Expansion_Yards.rbxm, mapped to Workspace.Expansion.Yards by the default, ci
-- and build project files ($path optional; the rbxm is gitignored, like the others: run this before an owner build).
-- Outside the town bake. Where things stand: Shared/World/Yards; what they are: tools/bake/yards/Bake.luau's header.
-- (The yards' ground itself, the mown stripes, beds and worn paths, is boot terrain: WorldGen/WorldTerrain.)
-- Usage (repo root): lune run tools/bake/yards.luau [--out build/Expansion_Yards.rbxm]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Bake = require("./yards/Bake")

local out = "build/Expansion_Yards.rbxm"
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--out" then
		out = process.args[i + 1]
		i += 1
	else
		error("unknown argument: " .. a)
	end
	i += 1
end

local t0 = os.clock()
local folder, report = Bake.build(roblox)
local kinds = {}
for kind, n in report.props do
	table.insert(kinds, `{n} {kind}`)
end
table.sort(kinds)
local yards, waters, waterParts = 0, 0, 0
for name, n in report.models do
	if string.sub(name, 1, 6) == "Water_" then
		waters += 1
		waterParts += n
	else
		yards += 1
	end
end
print(`yards: {yards} yards; {table.concat(kinds, ", ")}; {waters} waters (pools, pond, brook: {waterParts} parts)`)
local bytes = roblox.serializeModel({ folder })
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(out, bytes)
local took = string.format("%.2f", os.clock() - t0)
print(`yards: {report.total} parts -> {out} ({#bytes} bytes) in {took} s`)
