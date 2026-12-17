--!strict
-- tools/bake/newtown: Lune bake of the new town's street life across the stone bridge (owner D52: trees, lamps,
-- benches, bins, planters, flower beds, bike racks with bikes, cafe tables, parked cars, signs, front gardens,
-- hedges, a gazebo, a playground, picnic tables, laid ground, and the cycle lane over the bridge) into
-- build/Expansion_NewTown.rbxm, mapped to Workspace.Expansion.NewTown by the default, ci and build project files
-- ($path optional; the rbxm is gitignored like the others: run this before an owner build). Outside the town bake:
-- the town's 27,000-part budget is untouched. What is inside: tools/bake/newtown/Build.luau's header.
-- Usage (repo root): lune run tools/bake/newtown.luau [--out build/Expansion_NewTown.rbxm]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Build = require("./newtown/Build")

local out = "build/Expansion_NewTown.rbxm"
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
local folder, report = Build.build(roblox)
local kinds = {}
for kind, n in report.counts do
	table.insert(kinds, `{kind} {n}`)
end
table.sort(kinds)
print(`newtown: {table.concat(kinds, ", ")}`)
local bytes = roblox.serializeModel({ folder })
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(out, bytes)
local took = string.format("%.2f", os.clock() - t0)
print(`newtown: {report.parts} parts (budget {report.budget}) -> {out} ({#bytes} bytes) in {took} s`)
