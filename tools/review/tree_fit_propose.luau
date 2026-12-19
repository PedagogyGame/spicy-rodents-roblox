--!strict
-- tools/review/tree_fit_propose.luau: the D56 tree fixes the rules in data/tree_fit.json (`rules`) would make, over the
-- harvest as harvested (generated/Routes_*, Forks): a bough whose feet line stays inside its trunk's drawn bark for
-- rules.raiseInside studs or rules.raiseShare of its length is raised (Shared/World/TreeFixes.raise); one that then
-- runs straight up (over rules.uprightDeg) for rules.dropUpright studs in one piece is dropped. Never on a hollow tree
-- whose mouths open onto a bough (H1, H2, H12); bridges and lookouts are left alone. data/tree_fit.json is written from
-- this by hand (each with its reason), with three more of the ESTATE OAK SOUTH 1's boughs (inside the mansion) and five
-- street trees' upright boughs kept as they are (`keep`: the computer's squirrels cross the roads by them, D21).
-- Usage (repo root): lune run tools/review/tree_fit_propose.luau   (-> build/review/tree_fix_proposal.json)
local Curve = require("../../src/shared/Routes/Curve")
local TreeFixes = require("../../src/shared/World/TreeFixes")
local Registry = require("../../src/shared/Routes/Registry")
local recs = {}
for _, n in { "Routes_01", "Routes_02", "Routes_03", "Routes_04" } do
	for _, r in require("../../generated/" .. n) :: any do
		table.insert(recs, r)
	end
end
local reg = Registry.fromRecords(recs, 2.5)
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local rules = serde.decode("json", fs.readFile("data/tree_fit.json")).rules
local skipTrunk = { [604] = true, [241] = true, [231] = true } -- hollows whose mouths link boughs
local function vertRun(pts: { { number } }, from: number): number
	local vecs = {}
	for i, p in pts do
		vecs[i] = Curve.vec3(p[1], p[2], p[3])
	end
	local c = Curve.new(vecs)
	local L = c:getLength()
	local n = math.ceil(L / 0.5)
	local run, best, prev = 0, 0, nil
	for i = 0, n do
		local p = c:getPointAt(i / n)
		if prev and i / n >= from then
			local h = math.sqrt((p.x - prev.x) ^ 2 + (p.z - prev.z) ^ 2)
			if math.deg(math.atan2(math.abs(p.y - prev.y), h)) > rules.uprightDeg then
				run += L / n
				best = math.max(best, run)
			else
				run = 0
			end
		end
		prev = p
	end
	return best
end
local raise, drop = {}, {}
local trees = {}
for _, rec in require("../../generated/Forks") :: any do
	local trunk = reg:get(rec.trunk)
	if not skipTrunk[rec.trunk] then
		for _, f in rec.forks do
			local r = reg:get(f.branch)
			if r and r.kind == "branch" then
				local te = TreeFixes.exitT(reg, r, trunk)
				local inside = te * r.length
				local pts = {}
				for i, p in r.points do
					pts[i] = { p.x, p.y, p.z }
				end
				local action = nil
				local why = ""
				local v
				if inside >= rules.raiseInside or te >= rules.raiseShare then
					local fixed = TreeFixes.raise(reg, r, trunk)
					v = vertRun(fixed.points, 0)
					if v >= rules.dropUpright then
						action = "drop"
						why = string.format(
							"inside the bark %.1f st (%.0f%%), then straight up %.1f st",
							inside,
							te * 100,
							v
						)
					else
						action = "raise"
						why = string.format("inside the bark %.1f st (%.0f%%) before it comes out", inside, te * 100)
					end
				else
					v = vertRun(pts, te)
					if v >= rules.dropUpright then
						action = "drop"
						why = string.format("straight up the trunk's side %.1f st", v)
					end
				end
				if action then
					local list = if action == "raise" then raise else drop
					table.insert(list, { id = r.id, trunk = rec.trunk, name = r.name, why = why })
					trees[trunk.name] = (trees[trunk.name] or 0) + 1
				end
			end
		end
	end
end
local nt = 0
for k, v in trees do
	nt += 1
	print(k, v)
end
print("raise", #raise, "drop", #drop, "trees", nt)
fs.writeDir("build/review")
fs.writeFile("build/review/tree_fix_proposal.json", serde.encode("json", { raise = raise, drop = drop }, true))
