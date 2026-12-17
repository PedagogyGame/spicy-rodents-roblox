--!strict
-- The new town across the stone bridge (owner D52: "some of the areas are a little bit too empty, like around across
-- the bridge in the new town. I'd like to have like a bike lane next to the bridge too"): tools/bake/newtown, its own
-- bake (Workspace.Expansion.NewTown) outside the town's 27,000-part budget. Held here: what stands there and that each
-- thing stands on land clear of the buildings, doors, stalls, trees and the river; the part budget; that nothing but
-- the gazebo's deck collides, queries or touches and only the big things cast shadows (a phone's and the server's
-- cost); that no new face lies on another (the flicker scan, tools/review/ZFight, against the baked town too) and
-- nothing pokes into a building; the cycle lane on the bridge's road from Main Street to Quay Street's track, clear
-- of the tower plinths and the walkers' line; the laid ground over the ground it lies on; the project files and CI.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Bake = require("@worldgen/Bake")
local Factory = require("@worldgen/Factory")
local RoadSurface = require("@shared/World/RoadSurface")
local WalkWay = require("@shared/World/WalkWay")
local Roads = require("../../generated/Roads")
local BikeLane = require("../../tools/bake/newtown/BikeLane")
local Build = require("../../tools/bake/newtown/Build")
local Plan = require("../../tools/bake/newtown/Plan")
local ZFight = require("../../tools/review/ZFight")

local function aabb(p: any): { number }
	local cf, s = p.CFrame, p.Size
	local x, y, z = cf.XVector, cf.YVector, cf.ZVector
	local h = {
		(math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z) / 2,
		(math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z) / 2,
		(math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z) / 2,
	}
	local c = cf.Position
	return { c.X - h[1], c.Y - h[2], c.Z - h[3], c.X + h[1], c.Y + h[2], c.Z + h[3] }
end

return function(t)
	local plan = Plan.plan()
	local root, report = Build.build(roblox)
	local function parts(of: any): { any }
		local out = {}
		for _, d in of:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(out, d)
			end
		end
		return out
	end
	local all = parts(root)

	t.test(
		"street life on the east bank: trees, lamps, benches, bins, planters, beds, bikes, cafes, cars, gardens",
		function()
			local c = plan.counts
			local want = {
				tree = 150,
				bench = 80,
				lamp = 40,
				bin = 15,
				planter = 30,
				bed = 6,
				rack = 5,
				cafe = 15,
				car = 5,
				garden = 8,
				hedge = 8,
				sign = 2,
				gazebo = 1,
				picnic = 5,
				swing = 1,
				slide = 1,
			}
			for kind, n in want do
				t.truthy((c[kind] or 0) >= n, `{c[kind] or 0} {kind} (at least {n})`)
			end
			local bikes = 0
			for _, it in plan.items do
				if it.kind == "rack" then
					bikes += it.bikes or 0
				end
			end
			t.truthy(bikes >= 12, `{bikes} parked bikes`)
			-- the same plan every time
			local again = Plan.plan()
			t.eq(#again.items, #plan.items, "items")
			for i, it in plan.items do
				local b = again.items[i]
				t.truthy(b.kind == it.kind and b.x == it.x and b.z == it.z, `item {i} moved`)
			end
			print(`      {#plan.items} things, {#plan.patches} laid patches, {report.parts} parts`)
		end
	)

	t.test(
		"every thing stands on land, clear of the buildings, doors, stalls, willows, masts and each other",
		function()
			local bad = {}
			for _, it in plan.items do
				if it.kind ~= "garden" and it.kind ~= "car" then
					local where = `{it.kind} at {math.floor(it.x)}, {math.floor(it.z)}`
					if it.x - it.r < Plan.edge(it.z) + 5 then
						table.insert(bad, where .. " (river)")
					end
					for _, q in Plan.SITES.rects do
						local m = q.m + it.r - 1e-6
						if it.x > q.x0 - m and it.x < q.x1 + m and it.z > q.z0 - m and it.z < q.z1 + m then
							table.insert(bad, `{where} ({q.id})`)
						end
					end
					for _, c in Plan.SITES.circles do
						if (it.x - c.x) ^ 2 + (it.z - c.z) ^ 2 < (c.r + it.r) ^ 2 - 1e-6 then
							table.insert(bad, `{where} ({c.id})`)
						end
					end
				end
			end
			t.eq(table.concat(bad, "; ", 1, math.min(#bad, 8)), "", `{#bad} things in the way of something`)
		end
	)

	t.test("within its part budget; nothing but the gazebo's deck collides, queries or touches; few shadows", function()
		t.eq(root.Name, "NewTown")
		t.eq(root:GetAttribute("Parts"), #all)
		t.truthy(#all <= Build.BUDGET, `{#all} parts (budget {Build.BUDGET})`)
		t.eq(root:GetAttribute("PartBudget"), Build.BUDGET)
		local SHADOW = {
			Trunk = true,
			Crown = true,
			Crown2 = true,
			Body = true,
			Cabin = true,
			Roof = true,
			Hedge = true,
			RoofTop = true,
		}
		local bad, shadows = {}, 0
		for _, p in all do
			local deck = p.Name == "Deck" and p.Parent.Name == "Gazebo"
			if (p.CanCollide or p.CanQuery) ~= deck or p.CanTouch then
				table.insert(bad, p:GetFullName())
			end
			if p.CastShadow then
				shadows += 1
				if not SHADOW[p.Name] then
					table.insert(bad, p:GetFullName() .. " casts a shadow")
				end
			end
			t.truthy(p.Anchored, p.Name)
		end
		t.eq(table.concat(bad, "; ", 1, math.min(#bad, 8)), "", `{#bad} parts`)
		t.truthy(shadows < #all / 3, `{shadows} of {#all} cast shadows`)
		-- each thing of several parts is one Atomic model (it streams in whole); the lamps' heads are the town's
		local heads = 0
		for _, m in root:GetDescendants() do
			if m:IsA("Model") and m.Parent and m.Parent:IsA("Folder") and m.Name ~= "CycleLane" then
				t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Atomic, m:GetFullName())
			end
			if m:IsA("BasePart") and m.Name == "Head" and m:HasTag(Build.LAMP_TAG) then
				heads += 1
			end
		end
		t.eq(heads, plan.counts.lamp, "lamp heads tagged for the town's light pool")
	end)

	-- the baked town near the east bank and the bridge (in memory, as tools/bake/main.luau bakes it)
	local townParts: { any }? = nil
	local function town(): { any }
		if townParts == nil then
			local factory = Factory.new({
				Instance = roblox.Instance,
				Vector3 = roblox.Vector3,
				CFrame = roblox.CFrame,
				Color3 = roblox.Color3,
				Enum = roblox.Enum,
				UDim2 = roblox.UDim2,
				ColorSequence = roblox.ColorSequence,
			})
			local built = Bake.run(Bake.data(), factory)
			local out = {}
			for _, p in parts(built) do
				local b = aabb(p)
				if b[4] > 1690 and b[1] < 2890 and b[6] > -630 and b[3] < 1120 then
					table.insert(out, p)
				end
			end
			townParts = out
		end
		return townParts :: { any }
	end

	t.test("no new face lies on another (within 0.06 st), its own or the town's", function()
		local mine: { [any]: boolean } = {}
		for _, p in all do
			mine[p] = true
		end
		local list = table.clone(all)
		for _, p in town() do
			table.insert(list, p)
		end
		local bad = {}
		for _, pr in ZFight.scan(list, { tol = 0.06 }) do
			if mine[pr.a] or mine[pr.b] then
				table.insert(bad, `{pr.a:GetFullName()} <> {pr.b:GetFullName()} ({string.format("%.3f", pr.sep)})`)
			end
		end
		t.eq(table.concat(bad, "; ", 1, math.min(#bad, 6)), "", `{#bad} pairs`)
	end)

	t.test("nothing pokes into a building or anything else of the town that collides", function()
		local solid = {}
		for _, p in town() do
			if p.CanCollide then
				local b = aabb(p)
				if math.max(b[4] - b[1], b[6] - b[3]) < 300 then
					table.insert(solid, { b, p })
				end
			end
		end
		local bad = {}
		for _, p in all do
			-- (the water touches meet the town on purpose: the fountain's water is the town's box, the wet bands sit
			-- into the river walls, the foam round the piers' cutwaters; tests/unit/water_spots.spec holds them)
			if
				not (p:IsDescendantOf(root.Ground) or p:IsDescendantOf(root.CycleLane) or p:IsDescendantOf(root.Water))
			then
				local a = aabb(p)
				for _, s in solid do
					local b = s[1]
					if
						a[1] < b[4] - 0.05
						and a[4] > b[1] + 0.05
						and a[2] < b[5] - 0.05
						and a[5] > b[2] + 0.05
						and a[3] < b[6] - 0.05
						and a[6] > b[3] + 0.05
					then
						table.insert(bad, `{p:GetFullName()} in {s[2]:GetFullName()}`)
					end
				end
			end
		end
		t.eq(table.concat(bad, "; ", 1, math.min(#bad, 6)), "", `{#bad} overlaps`)
	end)

	t.test("the laid ground lies at least LIFT over every ground under it", function()
		local bad = {}
		for _, p in plan.patches do
			local pts: { { number } }
			if p.a then
				local a, b = p.a, p.b
				local dx, dz = b[1] - a[1], b[2] - a[2]
				local l = math.sqrt(dx * dx + dz * dz)
				local nx, nz = -dz / l * p.w / 2, dx / l * p.w / 2
				pts = {
					{ a[1] + nx, a[2] + nz },
					{ a[1] - nx, a[2] - nz },
					{ b[1] + nx, b[2] + nz },
					{ b[1] - nx, b[2] - nz },
					{ (a[1] + b[1]) / 2, (a[2] + b[2]) / 2 },
				}
			else
				pts = {
					{ p.x0, p.z0 },
					{ p.x1, p.z0 },
					{ p.x0, p.z1 },
					{ p.x1, p.z1 },
					{ (p.x0 + p.x1) / 2, (p.z0 + p.z1) / 2 },
				}
			end
			for _, q in pts do
				local under = Plan.groundTop(q[1], q[2])
				if p.top - under < Plan.LIFT - 1e-6 then
					table.insert(bad, `{p.name} at {math.floor(q[1])}, {math.floor(q[2])}: {p.top} over {under}`)
				end
			end
		end
		t.eq(table.concat(bad, "; ", 1, math.min(#bad, 6)), "", `{#bad} corners`)
	end)

	t.test(
		"the cycle lane: Main Street to Quay Street's track on the bridge's road, clear of the towers and walkers",
		function()
			local pieces = BikeLane.profile()
			t.eq(pieces[1].xa, BikeLane.X0)
			t.eq(pieces[#pieces].xb, BikeLane.X1)
			for i = 2, #pieces do
				t.truthy(pieces[i].xa - pieces[i - 1].xb < 0.31, `piece {i} follows on`)
			end
			-- the paint lies over the road everywhere along it, never on it (the road's rolled segments step up to 0.15
			-- at their joints, and the paint follows the higher)
			local surface = RoadSurface.new(Roads :: any)
			local lane = root.CycleLane
			local lo, hi = math.huge, -math.huge
			for _, p in lane.Lane:GetChildren() do
				for k = 1, 19 do
					for _, w in { -0.45, 0, 0.45 } do
						local at = p.CFrame * roblox.CFrame.new((k / 20 - 0.5) * p.Size.X, p.Size.Y / 2, w * p.Size.Z)
						local d = at.Y - assert(RoadSurface.topAt(surface, at.X, at.Z, 1e9))
						lo, hi = math.min(lo, d), math.max(hi, d)
					end
				end
			end
			t.truthy(lo > 0.08 and hi < 0.35, `the paint stands {lo}..{hi} over the road`)
			-- the towers' plinths stand out to z -17.15; the walkers keep to WalkWay.BRIDGE's line, the lamps the north side
			t.truthy(BikeLane.Z0 > -17.15, "clear of the tower plinths")
			local walkZ = (WalkWay :: any).BRIDGE and (WalkWay :: any).BRIDGE.walkZ or 12
			t.truthy(BikeLane.Z1 + BikeLane.KERB.w < walkZ - 2, `clear of the walkers' line (z {walkZ})`)
			t.truthy((lane:GetAttribute("Symbols") or 0) >= 25, `{lane:GetAttribute("Symbols")} bike symbols`)
			t.truthy((lane:GetAttribute("Posts") or 0) >= 50, `{lane:GetAttribute("Posts")} barrier posts`)
			-- on the bank: the connector meets the track, which runs Quay Street's length
			local track = lane.QuayStreetTrack
			local con, tr = track.Connector, track.Track
			local ca, ta = aabb(con), aabb(tr)
			t.truthy(math.abs(ca[4] - ta[1]) < 0.01, "the connector meets the track")
			t.truthy(ca[3] >= ta[3] and ca[6] <= ta[6], "inside the track's length")
			t.truthy(ta[6] - ta[3] > 1000, `{ta[6] - ta[3]} st of track`)
			t.truthy(math.abs(ca[5] - BikeLane.bankTop()) < 1e-3, "the connector at the lane's foot's height")
			for _, p in parts(lane) do
				t.truthy(not p.CanCollide and not p.CanQuery, p.Name)
			end
		end
	)

	t.test("mapped to Workspace.Expansion.NewTown by every project file and baked by CI", function()
		for _, f in { "default.project.json", "ci.project.json", "build.project.json" } do
			local doc = serde.decode("json", fs.readFile(f))
			t.eq(doc.tree.Workspace.Expansion.NewTown["$path"].optional, "build/Expansion_NewTown.rbxm", f)
		end
		t.truthy(string.find(fs.readFile("tools/ci.sh"), "lune run tools/bake/newtown.luau", 1, true) ~= nil, "ci.sh")
	end)
end
