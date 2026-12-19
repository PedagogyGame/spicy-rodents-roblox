--!strict
-- tools/ground/idle: does a squirrel pausing on open ground pause as on the ground, or does D55's narrow-perch idle
-- (paws drawn in onto a line, the Idle clip held on its first frame) misfire there? For many points on lawns, yards'
-- painted ground, under the town's wires and low boughs, beside fences and on the grass at a kerb, against points
-- on pavement: where the held squirrel's motor ends up and the context its controller gives, the context the
-- animation driver gives any other body standing there, and the drawn body (hips, chest, lowest toe, paws' spread)
-- through the real layers for each context found (tools/ground/lib/IdleProbe).
-- Usage (repo root, after tools/bake/main.luau): lune run tools/ground/idle.luau [--per N]
local process = require("@lune/process")
local Height = require("@shared/World/Height")
local Measure = require("./lib/Measure")
local IdleProbe = require("./lib/IdleProbe")
local Places = require("./lib/IdlePlaces")

local per = 120
for i, a in process.args do
	if a == "--per" then
		per = tonumber(process.args[i + 1]) or per
	end
end

Height.configure(require("../../generated/TerrainExtensions") :: any)
local w = Measure.world()
local pave = Measure.pavement()
local probe = IdleProbe.world(Places.groundAt(w, pave))
local places = Places.build(w, pave, probe, per)

print("Where a squirrel pauses (counts of the context each gets)")
local seen: { [string]: boolean } = {}
for _, cat in Places.CATEGORIES do
	local list = places[cat]
	if list == nil then
		continue
	end
	local held, other = {}, {}
	for _, p in list do
		local wh = IdleProbe.where(probe, p.x, p.z, p.yaw)
		local hk = `{wh.heldPerch or "none"}{if wh.heldRoute then "(" .. wh.heldRoute .. ")" else ""}`
		local ok = `{wh.otherPerch or "none"}{if wh.otherKind then "(" .. wh.otherKind .. ")" else ""}`
		held[hk] = (held[hk] or 0) + 1
		other[ok] = (other[ok] or 0) + 1
		seen[wh.heldPerch or "ground"] = true
		seen[wh.otherPerch or "ground"] = true
	end
	local function line(t: { [string]: number }): string
		local parts = {}
		for k, v in t do
			table.insert(parts, `{k} {v}`)
		end
		table.sort(parts)
		return table.concat(parts, ", ")
	end
	print(string.format("%-12s n %3d | held: %s | others: %s", cat, #list, line(held), line(other)))
end

print("")
print(
	"The drawn body pausing, over the feet point (studs): hips min/mean, chest min, lowest toe, paws' spread min/mean"
)
for _, rig in { "squirrel", "rodent" } do
	for _, ctx in { "ground", "stalk", "hollow", "branch", "roof", "wire" } do
		local b = IdleProbe.pause(ctx, rig, 11, 3)
		print(
			string.format(
				"%-8s %-7s hips %.3f / %.3f  chest %.3f  toe %.3f  spread %.3f / %.3f%s",
				rig,
				ctx,
				b.hipsMin,
				b.hipsMean,
				b.chestMin,
				b.toeMin,
				b.spreadMin,
				b.spreadMean,
				if seen[ctx] then "" else "  (not met on the ground)"
			)
		)
	end
end
