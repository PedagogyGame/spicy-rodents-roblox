--!strict
-- tools/ground/standing: how a squirrel stands on the drawn terrain (owner D56), before and after its pose follows the
-- ground under its paws. For each kind of ground (lawn, yard paint, slope, stream bank, burrow mound, pond bank,
-- pavement) it puts bodies at sample points heading random ways and measures every paw against the surface the engine
-- draws there (tools/ground/lib/Measure: the voxels the boot writes, as the writers encode them), for the player's
-- squirrel (held) and a computer squirrel (ai); and how far the server's ground (World/Height) is from that surface.
-- Usage (repo root, after tools/bake/main.luau for the pavement): lune run tools/ground/standing.luau [--per N]
local process = require("@lune/process")
local Height = require("@shared/World/Height")
local Measure = require("./lib/Measure")

local per = 400
for i, a in process.args do
	if a == "--per" then
		per = tonumber(process.args[i + 1]) or per
	end
end

Height.configure(require("../../generated/TerrainExtensions") :: any)
local w = Measure.world()
local pave = Measure.pavement()
local samples = Measure.samples(w, pave, per)

local function f(v: number): string
	return string.format("%.3f", v)
end

print("Paws against the drawn surface (studs: the worst paw of each body; tilt: radians of slope not followed)")
print(
	string.format(
		"%-13s %-5s %5s | %-6s %-6s %-6s %-6s %-6s | %-6s %-6s %-6s %-6s %-6s",
		"ground",
		"who",
		"n",
		"mean",
		"p95",
		"into",
		"over",
		"tilt",
		"mean",
		"p95",
		"into",
		"over",
		"tilt"
	)
)
print(string.format("%-25s | %-38s | %s", "", "before (level at the feet point)", "after (on all four paws)"))
for _, cat in Measure.CATEGORIES do
	local list = samples[cat]
	if list == nil or #list == 0 then
		print(string.format("%-13s (no samples)", cat))
		continue
	end
	for _, who in { "held", "ai" } do
		local b = Measure.measure(w, pave, list, who, false)
		local a = Measure.measure(w, pave, list, who, true)
		print(
			string.format(
				"%-13s %-5s %5d | %-6s %-6s %-6s %-6s %-6s | %-6s %-6s %-6s %-6s %-6s",
				cat,
				who,
				b.n,
				f(b.meanAbs),
				f(b.p95),
				f(b.maxInto),
				f(b.maxOver),
				f(b.tiltMax),
				f(a.meanAbs),
				f(a.p95),
				f(a.maxInto),
				f(a.maxOver),
				f(a.tiltMax)
			)
		)
	end
end
print("")
print("The server's ground against the drawn surface at the feet point (people, gophers, computer bodies before the")
print("client's probe), |difference| in studs: World/Height (before) and World/DrawnGround over it (after)")
print(string.format("%-13s %-6s %-6s | %-6s %-6s", "ground", "mean", "max", "mean", "max"))
for _, cat in Measure.CATEGORIES do
	local list = samples[cat]
	if list and #list > 0 and cat ~= "pavement" then
		local mean, max, mean2, max2 = Measure.analytic(w, list)
		print(string.format("%-13s %-6s %-6s | %-6s %-6s", cat, f(mean), f(max), f(mean2), f(max2)))
	end
end
