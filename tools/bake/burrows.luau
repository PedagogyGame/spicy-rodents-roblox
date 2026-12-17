--!strict
-- tools/bake/burrows: Lune bake of the gopher burrows (BRIEF_ADDENDUM D53) into build/Burrows.rbxm, mapped to
-- Workspace.Burrows by the default, ci and build project files ($path optional). The town bake is full (27,000 parts),
-- so the burrows are their own bake. Built only from the compiled layout (Shared/World/BurrowLayout over
-- generated/Burrows: lune run tools/compile/main.luau compile) and the owner's uploaded pieces
-- (data/art/burrow_modules.json: tools/blender/burrows). tools/bake/burrows/Build says what is in it; the terrain is
-- carved at boot by Server/World/BurrowService from BurrowLayout.carveBoxes() and humpBoxes(), not here.
-- Usage (repo root): lune run tools/bake/burrows.luau [--out build/Burrows.rbxm]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Build = require("./burrows/Build")
local BurrowLayout = require("../../src/shared/World/BurrowLayout")

local out = "build/Burrows.rbxm"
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
local layout = BurrowLayout.new(require("../../generated/Burrows") :: any)
local art = if fs.isFile("data/art/burrow_modules.json")
	then serde.decode("json", fs.readFile("data/art/burrow_modules.json"))
	else nil
local root, report = Build.build(roblox, layout, art)
local bytes = roblox.serializeModel({ root })
if not fs.isDir("build") then
	fs.writeDir("build")
end
fs.writeFile(out, bytes)
local per = {}
for id, n in report.networks do
	table.insert(per, `{id} {n}`)
end
table.sort(per)
print(
	`burrows: {report.parts} parts ({table.concat(per, ", ")}), {report.slots} art slots, {report.lights} lights`
		.. (if art then "" else " (no data/art/burrow_modules.json: slots without asset ids)")
)
print(`burrows: -> {out} ({#bytes} bytes) in {string.format("%.2f", os.clock() - t0)} s`)
