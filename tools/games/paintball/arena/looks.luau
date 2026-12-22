--!strict
-- tools/games/paintball/arena/looks: what the paintball arena's bake is made of, by material (decision D57: the look).
--   lune run tools/games/paintball/arena/looks.luau
-- Prints the part count of the bake's lists (solids, dressing, and the extra parts that only dress the inside), the
-- SurfaceGuis' labels, and for every material the number of parts and the square studs of their faces, largest
-- first, so a flat SmoothPlastic hall shows up as the top line.
local ArenaData = require("../../../../src/shared/Minigames/Paintball/ArenaData")
local PartList = require("./PartList")

local plan = ArenaData.plan()
local solids = PartList.solids(plan)
local dressing = PartList.dressing(nil)
local byMaterial: { [string]: { parts: number, area: number } } = {}
local labels = 0
local function count(list: { PartList.Part })
	for _, p in list do
		if (p.transparency or 0) >= 1 then
			continue
		end
		local w, h, d = p.x1 - p.x0, p.y1 - p.y0, p.d1 - p.d0
		local m = byMaterial[p.material] or { parts = 0, area = 0 }
		m.parts += 1
		m.area += 2 * (w * h + w * d + h * d)
		byMaterial[p.material] = m
		labels += #(p.signs or {})
	end
end
count(solids)
count(dressing)
local rows = {}
for name, m in byMaterial do
	table.insert(rows, { name = name, parts = m.parts, area = m.area })
end
table.sort(rows, function(a, b)
	return a.area > b.area
end)
local total = 0
for _, r in rows do
	total += r.area
end
for _, r in rows do
	print(string.format("%-14s %5d parts %9.0f sq studs %5.1f%%", r.name, r.parts, r.area, 100 * r.area / total))
end
print(`solids {#solids}, dressing {#dressing}: {#solids + #dressing} parts; {labels} labels on SurfaceGuis`)
