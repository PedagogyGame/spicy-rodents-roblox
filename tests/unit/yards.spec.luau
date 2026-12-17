--!strict
-- Shared/World/Yards and tools/bake/yards (owner D52: "grass and yards more realistic ... Terrain.Decoration stays
-- off"): the ground rules on a made-up yard (the worn path from the door, the flower bed beside it and round the front
-- corners, mown stripes across the lawn, a patchy back garden, bare earth at a trunk and darker grass in its shade,
-- uncut grass by a fence and a border bed on the yard's side of it, soft patches everywhere else); then the real town
-- (generated data and build/Town.rbxm): every house's yard has its door, the share of each material, and the garden
-- things: clear of the roads, the lots, the houses, the trunks and everything standing in the town as baked, none east
-- of Yards.EAST_LIMIT (the new town over the bridge is another lane's), their bake (an Atomic model a yard, small
-- things not solid, standing on the ground) outside the town's 27,000-part budget.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local Yards = require("@shared/World/Yards")
local Bake = require("../../tools/bake/yards/Bake")

local function halfExtents(part: any): (number, number, number)
	local cf, s = part.CFrame, part.Size
	local x, y, z = cf.XVector, cf.YVector, cf.ZVector
	return (math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z) / 2,
		(math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z) / 2,
		(math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z) / 2
end

return function(t)
	Height.configure(require("../../generated/TerrainExtensions") :: any)

	-- a house 30 wide (x) and 24 deep (z) at the origin, its door 5 studs off centre on its +Z front; a tree; a fence
	-- across the front lawn's far side; a footpath far off
	local function sample(): Yards.Layout
		return Yards.build({
			lots = {
				{ id = "test_house", type = "house", x = 0, z = 0, footprint = { w = 30, d = 24 }, facing = "+Z" },
			},
			roads = {
				{ id = "rd_test", kind = "path", axis = "x", coord = -400, start = -40, ["end"] = 40, width = 5 },
			},
			posts = { { 200, 200, 2 } },
			fences = { { { -40, 40 }, { 40, 40 } } },
			doors = { test_house = { 5, 12 } },
		})
	end

	t.test(
		"a yard: the worn path from the door, the bed beside it and round the corners, under the house nothing",
		function()
			local L = sample()
			local y = L.yards[1]
			-- (a +Z front: across the house, s, runs along -X, so the door 5 studs to +X is at -5)
			t.near(y.door, -5, 1e-9)
			-- the path straight out from the door (5, 12) across the lawn
			for _, u in { 2, 8, 16, 22 } do
				t.eq(Yards.material(L, 5, 12 + u), "Ground", `the worn path {u} studs out`)
			end
			-- the bed along the front, either side of the path (its edge is ragged: well inside it)
			t.eq(Yards.material(L, -6, 13.5), "Mud")
			t.eq(Yards.material(L, 12, 13.5), "Mud")
			-- the bed turns the front corners onto the sides
			t.eq(Yards.material(L, -17, 8), "Mud")
			t.eq(Yards.material(L, 17, 8), "Mud")
			-- the house's own ground is left plain
			t.eq(Yards.material(L, -6, 0), nil)
		end
	)

	t.test("a yard: the lawn mown in stripes, the back garden patchy, never bed in the back", function()
		local L = sample()
		local y = L.yards[1]
		-- across the lawn 22 studs out (clear of the path and the bed): stripes of STRIPE, Grass and LeafyGrass in turn
		local runs = {}
		local last: string? = "start"
		for x = -40, 40, 1 do
			if math.abs(x - 5) < 5 then
				continue
			end
			local m = Yards.material(L, x, 12 + 22)
			t.truthy(m == nil or m == "LeafyGrass", `lawn at x {x}: {m}`)
			if m ~= last then
				table.insert(runs, x)
				last = m
			end
		end
		t.truthy(#runs >= 8, `the lawn changes stripe {#runs} times over 80 studs`)
		local band = Yards.STRIPE
		-- (v = -x here)
		t.eq(Yards.material(L, -(band * 2 + band / 2 - y.phase), 34), "LeafyGrass")
		t.eq(Yards.material(L, -(band * 3 + band / 2 - y.phase), 34), nil)
		-- the back garden: some tufts, some plain grass, no beds
		local leafy, plain = 0, 0
		for x = -40, 40, 4 do
			for z = -44, -14, 4 do
				local m = Yards.material(L, x, z)
				t.truthy(m ~= "Mud", `no bed in the back garden at {x}, {z}`)
				if m == "LeafyGrass" then
					leafy += 1
				elseif m == nil then
					plain += 1
				end
			end
		end
		t.truthy(leafy > 5 and plain > 5, `the back garden is patchy ({leafy} tufts, {plain} plain)`)
	end)

	t.test(
		"a tree: bare earth at its foot, darker grass in its shade; a fence: uncut grass, a border bed on the yard's side",
		function()
			local L = sample()
			t.eq(Yards.material(L, 201, 200), "Ground")
			t.eq(Yards.material(L, 200, 206.5), "LeafyGrass")
			-- the fence at z 40 is inside the yard (it reaches z 12 + YARD): a bed on the house's side, uncut grass beyond
			t.eq(Yards.material(L, -20, 38), "Mud")
			t.eq(Yards.material(L, -20, 42), "LeafyGrass")
			-- out of any yard the fence's edge is uncut grass on both sides
			local far = Yards.build({ lots = {}, roads = {}, fences = { { { 500, 0 }, { 560, 0 } } } })
			t.eq(Yards.material(far, 530, 2), "LeafyGrass")
			t.eq(Yards.material(far, 530, -2), "LeafyGrass")
			-- a footpath's edges are worn
			t.eq(Yards.material(L, 0, -400 + 2.5 + 1.5), "Ground")
		end
	)

	t.test("everywhere else: soft patches of darker grass and a few dry spots, most of it plain grass", function()
		local empty = Yards.build({ lots = {}, roads = {} })
		local n, leafy, dry = 0, 0, 0
		for x = -1400, 1400, 8 do
			for z = -1400, 1000, 8 do
				local m = Yards.material(empty, x, z)
				n += 1
				if m == "LeafyGrass" then
					leafy += 1
				elseif m == "Ground" then
					dry += 1
				else
					t.eq(m, nil)
				end
			end
		end
		t.truthy(leafy / n > 0.1 and leafy / n < 0.4, `darker patches {math.floor(leafy / n * 100)}%`)
		t.truthy(dry / n > 0.005 and dry / n < 0.05, `dry spots {math.floor(dry / n * 1000) / 10}%`)
	end)

	t.test("the town: every house's yard has its front door, and its ground has every kind", function()
		t.truthy(fs.isFile("build/Town.rbxm"), "build/Town.rbxm (lune run tools/bake/main.luau)")
		local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
		local L = Yards.fromData(Data.default(), require("../../generated/Roads") :: any, town)
		t.truthy(#L.yards >= 30, `{#L.yards} yards`)
		local doors, _ = Yards.fromTown(town, nil, false)
		for _, y in L.yards do
			t.truthy(doors[y.id] ~= nil, `{y.id} has its Door_front in the town`)
			t.truthy(math.abs(y.door) <= y.hw - 3 + 1e-9, `{y.id}'s door is on its front`)
			t.truthy(y.x < Height.RIVER.startX * Height.STUDS_PER_UNIT, `{y.id} is west of the river`)
		end
		local counts: { [string]: number } = {}
		local n = 0
		local P = Height.PLAYABLE_U
		local spu = Height.STUDS_PER_UNIT
		for x = P.minX * spu + 2, P.maxX * spu, 4 do
			for z = P.minZ * spu + 2, P.maxZ * spu, 4 do
				local m = Yards.material(L, x, z) or "Grass"
				counts[m] = (counts[m] or 0) + 1
				n += 1
			end
		end
		local function pct(m: string): number
			return (counts[m] or 0) / n * 100
		end
		print(
			string.format(
				"      town ground (4-stud columns): Grass %.1f%%, LeafyGrass %.1f%%, Ground %.1f%%, Mud %d columns",
				pct("Grass"),
				pct("LeafyGrass"),
				pct("Ground"),
				counts.Mud or 0
			)
		)
		t.truthy(pct("Grass") > 55, "most of the town is still plain grass")
		t.truthy(pct("LeafyGrass") > 15 and pct("LeafyGrass") < 40, "darker grass in patches, stripes and shade")
		t.truthy(pct("Ground") > 0.5 and pct("Ground") < 6, "worn paths, bare feet, dry spots: a little")
		t.truthy((counts.Mud or 0) >= #L.yards * 6, "a flower bed at every house")
	end)

	t.test("the garden things: in bare yards, clear of everything, never over the river", function()
		local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
		local L = Yards.fromData(Data.default(), require("../../generated/Roads") :: any, town, Height.at)
		local props = Yards.props(L)
		local kinds: { [string]: number } = {}
		local byYard: { [string]: Yards.Yard } = {}
		for _, y in L.yards do
			byYard[y.id] = y
		end
		for _, p in props do
			kinds[p.kind] = (kinds[p.kind] or 0) + 1
			local y = byYard[p.yard]
			t.truthy(y ~= nil, `{p.kind} in a known yard`)
			t.truthy(p.x < Yards.EAST_LIMIT, `{p.kind} of {p.yard} west of the Quay`)
			t.falsy(Height.insideRiverWater(p.x, p.z))
			-- inside its yard, never inside its house or any other
			t.truthy(
				p.x0 >= y.x0 and p.x1 <= y.x1 and p.z0 >= y.z0 and p.z1 <= y.z1,
				`{p.kind} of {p.yard} in its yard`
			)
			for _, o in L.yards do
				local b = o.house
				t.falsy(
					p.x1 > b[1] and p.x0 < b[2] and p.z1 > b[3] and p.z0 < b[4],
					`{p.kind} of {p.yard} inside {o.id}`
				)
			end
			-- clear of every road, lot and standing thing by its pad; of every trunk and pole
			for _, b in L.boxes do
				local pad = b[5] - 1e-6
				t.falsy(
					p.x1 + pad > b[1] and p.x0 - pad < b[2] and p.z1 + pad > b[3] and p.z0 - pad < b[4],
					`{p.kind} of {p.yard} at {math.floor(p.x)}, {math.floor(p.z)} clear of a box`
				)
			end
			for _, q in L.posts do
				local nx, nz = math.clamp(q[1], p.x0, p.x1), math.clamp(q[2], p.z0, p.z1)
				t.truthy(
					math.sqrt((q[1] - nx) ^ 2 + (q[2] - nz) ^ 2) >= q[3] + Yards.CLEAR - 1e-6,
					`{p.kind} clear of a trunk`
				)
			end
		end
		for _, k in { "flowers", "planter", "hedge", "birdbath", "hose", "gnome" } do
			t.truthy((kinds[k] or 0) > 0, `some {k} ({kinds[k] or 0})`)
		end
		-- the gnomes are a few, not a crowd
		t.truthy((kinds.gnome or 0) <= #L.yards // 2, `{kinds.gnome} gnomes for {#L.yards} yards`)
		-- the furnished yards (a garden plot, a pool, a mower) get no birdbath, hose or gnome
		for _, p in props do
			if byYard[p.yard].furnished then
				t.truthy(
					p.kind == "flowers" or p.kind == "planter" or p.kind == "hedge",
					`{p.kind} in furnished {p.yard}`
				)
			end
		end
	end)

	t.test(
		"the bake: an Atomic model a yard, small things not solid, standing on the ground, clear of the town",
		function()
			local folder, report = Bake.build(roblox)
			t.eq(folder.Name, "Yards")
			t.truthy(report.total > 300 and report.total < 1500, `{report.total} parts (outside the town bake)`)
			t.eq(folder:GetAttribute("Parts"), report.total)
			local SOLID = { Pot = true, Hedge = true, Foot = true, Stem = true, Bowl = true }
			local FOOT = { Pot = true, Hedge = true, Foot = true, Leaves = true, Coat = true, Stand = true }
			local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
			-- the town's standing parts by cell (not its trees: their trunks are posts, their crowns are overhead)
			local C = 32
			local grid: { [number]: { { number } } } = {}
			for _, d in town:GetDescendants() do
				if
					d:IsA("BasePart")
					and d.Transparency < 1
					and not (d.Parent and string.sub(d.Parent.Name, 1, 5) == "Tree_")
				then
					local hx, hy, hz = halfExtents(d)
					local c = d.CFrame.Position
					if hx < 200 and hz < 200 then
						for i = math.floor((c.X - hx) / C), math.floor((c.X + hx) / C) do
							for k = math.floor((c.Z - hz) / C), math.floor((c.Z + hz) / C) do
								local kk = i * 100000 + k
								grid[kk] = grid[kk] or {}
								table.insert(grid[kk], { c.X - hx, c.X + hx, c.Y - hy, c.Y + hy, c.Z - hz, c.Z + hz })
							end
						end
					end
				end
			end
			for _, m in folder:GetChildren() do
				t.truthy(m:IsA("Model"), `{m.Name} is a model`)
				t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Atomic)
				if string.sub(m.Name, 1, 6) == "Water_" and m:GetAttribute("Water") ~= nil then
					continue -- the pools, the pond and the brook (D54): tests/unit/water_spots.spec holds them
				end
				t.truthy(string.sub(m.Name, 1, 5) == "Yard_" and m:GetAttribute("Yard") ~= nil, m.Name)
				for _, p in m:GetDescendants() do
					if not p:IsA("BasePart") then
						continue
					end
					t.truthy(p.Anchored, `{m.Name}.{p.Name} anchored`)
					local role = if string.sub(p.Name, 1, 6) == "Hedge_"
						then "Hedge"
						else string.match(p.Name, "(%a+)$") or ""
					t.eq(p.CanCollide, SOLID[role] == true, `{m.Name}.{p.Name} solid only if a pot, hedge or birdbath`)
					local hx, hy, hz = halfExtents(p)
					local c = p.CFrame.Position
					local g = Height.at(c.X, c.Z)
					t.truthy(c.Y - hy > g - 1.2, `{m.Name}.{p.Name} not sunk ({c.Y - hy - g})`)
					if FOOT[role] then
						t.truthy(c.Y - hy < g + 0.3, `{m.Name}.{p.Name} stands on the ground ({c.Y - hy - g})`)
					end
					t.truthy(c.Y + hy < g + 4, `{m.Name}.{p.Name} is low (garden things, a low hedge)`)
					for i = math.floor((c.X - hx) / C), math.floor((c.X + hx) / C) do
						for k = math.floor((c.Z - hz) / C), math.floor((c.Z + hz) / C) do
							for _, b in grid[i * 100000 + k] or {} do
								local clash = c.X + hx > b[1]
									and c.X - hx < b[2]
									and c.Z + hz > b[5]
									and c.Z - hz < b[6]
									and c.Y + hy > b[3]
									and c.Y - hy + 0.6 < b[4]
								t.falsy(clash, `{m.Name}.{p.Name} clear of the town's parts`)
							end
						end
					end
				end
			end
		end
	)

	t.test("mapped to Workspace.Expansion.Yards by every project file; the town bake untouched", function()
		for _, f in { "default.project.json", "ci.project.json", "build.project.json" } do
			local doc = serde.decode("json", fs.readFile(f))
			t.eq(doc.tree.Workspace.Expansion.Yards["$path"].optional, "build/Expansion_Yards.rbxm", f)
		end
		local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
		t.eq(town:FindFirstChild("Yards", true), nil)
		local n = 0
		for _, d in town:GetDescendants() do
			if d:IsA("BasePart") then
				n += 1
			end
		end
		t.truthy(n <= 27000, `the town bake {n} parts (the yards add none)`)
	end)
end
