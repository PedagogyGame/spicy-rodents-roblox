--!strict
-- tools/bake/balloon: Lune bake of the hot air balloon ride's scenery (owner D48: the seven landing stations, the two
-- wild trees, the balloon's and the bird's greybox templates) into build/Expansion_Balloon.rbxm, mapped to
-- Workspace.Expansion.Balloon by the default, ci and build project files ($path optional; the rbxm is gitignored,
-- like the others: run this before an owner build). Outside the town bake. What is inside: tools/bake/balloon/
-- Bake.luau's header.
-- Usage (repo root): lune run tools/bake/balloon.luau [--out build/Expansion_Balloon.rbxm]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Bake = require("./balloon/Bake")

local out = "build/Expansion_Balloon.rbxm"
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
local names = {}
for name in report.models do
	table.insert(names, name)
end
table.sort(names)
for _, name in names do
	print(`balloon: {name}: {report.models[name]} parts`)
end
local bytes = roblox.serializeModel({ folder })
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(out, bytes)
local took = string.format("%.2f", os.clock() - t0)
print(`balloon: {report.total} parts -> {out} ({#bytes} bytes) in {took} s`)
