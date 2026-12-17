--!strict
-- tools/bake/streams: Lune bake of the little streams' props (BRIEF_ADDENDUM D54: the river's end walls, sluices and
-- falls, the culverts' headwalls, footbridges, stepping stones, the marsh's plank walk, rocks, reeds, lily pads, ferns,
-- riffle foam) into build/Expansion_Streams.rbxm, mapped to Workspace.Expansion.Streams by the default, ci and build
-- project files ($path optional; the rbxm is gitignored, like the others: run this before an owner build).
-- Outside the town bake. Where things stand: Shared/World/Streams; what they are: tools/bake/streams/Bake.luau's header.
-- (The streams' water, beds and banks are boot terrain: WorldGen/WorldTerrain and WorldGen/BackdropTerrain.)
-- Usage (repo root): lune run tools/bake/streams.luau [--out build/Expansion_Streams.rbxm]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Bake = require("./streams/Bake")

local out = "build/Expansion_Streams.rbxm"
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
for kind, n in report.kinds do
	table.insert(kinds, `{n} {kind}`)
end
table.sort(kinds)
local models = 0
for _ in report.models do
	models += 1
end
print(`streams: {models} models; {table.concat(kinds, ", ")}`)
if report.total > Bake.BUDGET then
	error(`streams: {report.total} parts, over the budget of {Bake.BUDGET}`)
end
local bytes = roblox.serializeModel({ folder })
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(out, bytes)
local took = string.format("%.2f", os.clock() - t0)
print(`streams: {report.total} parts (budget {Bake.BUDGET}) -> {out} ({#bytes} bytes) in {took} s`)
