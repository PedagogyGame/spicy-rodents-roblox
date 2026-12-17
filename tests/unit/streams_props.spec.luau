--!strict
-- D54 streams, the props bake (tools/bake/streams -> Workspace.Expansion.Streams): within its part budget, only what
-- is walked on collides, the decks and stones stand where the ground says people and squirrels walk (World/Height's
-- streamDeckAt), the end walls close the river's ends over the water, the culverts' headwalls keep off the roads, no
-- prop stands in the town's own parts, and the bake is mapped by every project file outside the town bake.
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local Height = require("@shared/World/Height")
local Data = require("@shared/Data")
local Bake = require("../../tools/bake/streams/Bake")

local WALKED = { "Wall", "Coping", "Pillar", "Sill", "Lintel", "Headwall", "Deck", "Stone", "Leat", "Dock_Deck" }

local function walked(name: string): boolean
	for _, w in WALKED do
		if string.find(name, w, 1, true) then
			return true
		end
	end
	return false
end

return function(t)
	local folder, report = Bake.build(roblox)
	local L = Height.streams()

	t.test("within the part budget (about 960, test-enforced), every kind of prop there", function()
		t.truthy(report.total > 300 and report.total <= Bake.BUDGET, `{report.total} parts of {Bake.BUDGET}`)
		t.eq(folder:GetAttribute("Parts"), report.total)
		t.eq(folder:GetAttribute("PartBudget"), Bake.BUDGET)
		for _, kind in
			{
				"endwall",
				"culvert",
				"stones",
				"bridge",
				"boardwalk",
				"rock",
				"reeds",
				"lily",
				"riffle",
				"leat",
				"dock",
				"fern",
			}
		do
			t.truthy((report.kinds[kind] or 0) > 0, `some {kind}`)
		end
		for _, name in
			{ "EndWall_North", "EndWall_South", "Culvert_culvert_marina_road", "Culvert_culvert_chapel_street" }
		do
			t.truthy(folder:FindFirstChild(name) ~= nil, name)
		end
		for _, m in folder:GetChildren() do
			t.eq(m.ClassName, "Model")
			t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Atomic, `{m.Name} streams in whole`)
		end
	end)

	t.test("only what is walked on collides (and only that is queried)", function()
		local solid = 0
		for _, d in folder:GetDescendants() do
			if d:IsA("BasePart") then
				t.eq(d.CanCollide, walked(d.Name), `{d.Parent.Name}.{d.Name}`)
				t.eq(d.CanQuery, d.CanCollide, `{d.Parent.Name}.{d.Name} queried as it collides`)
				t.truthy(d.Anchored, `{d.Name} anchored`)
				if d.CanCollide then
					solid += 1
				end
			end
		end
		t.truthy(solid > 20 and solid < 200, `{solid} solid parts`)
	end)

	t.test("the decks and stones are where the walkers' and squirrels' ground says", function()
		for _, x in (L :: any).c.crossings do
			local m = folder:FindFirstChild(`Crossing_{x.id}`)
			t.truthy(m ~= nil, x.id)
			local n = 0
			for _, p in (m :: any):GetChildren() do
				if
					p:IsA("BasePart")
					and (string.find(p.Name, "Deck", 1, true) or string.find(p.Name, "Stone", 1, true))
				then
					n += 1
					local c = p.CFrame.Position
					-- the top: the deck's own top face, the stone's top (a cylinder stood on end: its length up)
					local top = if string.find(p.Name, "Stone", 1, true) then c.Y + p.Size.X / 2 else c.Y + 0.2
					local deck = Height.streamDeckAt(c.X, c.Z)
					t.truthy(deck ~= nil, `{x.id}.{p.Name}: on the crossing`)
					t.truthy(
						math.abs(top - (deck :: number)) <= 0.25,
						`{x.id}.{p.Name}: top {top}, the ground's deck {deck}`
					)
				end
			end
			t.truthy(n >= (if x.kind == "stones" then 3 else 1), `{x.id}: {n} decks or stones`)
		end
	end)

	t.test("the end walls close the river's ends over its water; the falls run through their sluices", function()
		local north = folder:FindFirstChild("EndWall_North") :: any
		local lo, hi, top = math.huge, -math.huge, -math.huge
		for _, p in north:GetChildren() do
			if p:IsA("BasePart") and string.find(p.Name, "Wall", 1, true) then
				lo = math.min(lo, p.CFrame.Position.X - p.Size.X / 2)
				hi = math.max(hi, p.CFrame.Position.X + p.Size.X / 2)
				top = math.max(top, p.CFrame.Position.Y + p.Size.Y / 2)
			end
		end
		local R, S = Height.RIVER, Height.STUDS_PER_UNIT
		local cx = Height.riverCenterU(R.zMax) * S
		t.truthy(lo <= cx - R.halfWidth * S and hi >= cx + R.halfWidth * S, `across the whole channel ({lo}..{hi})`)
		t.truthy(top >= Height.WATER_Y + 2, `over the water ({top})`)
		local falls = 0
		for _, m in { north, folder:FindFirstChild("EndWall_South") :: any } do
			for _, p in m:GetChildren() do
				if string.find(p.Name, "_Fall", 1, true) then
					falls += 1
					t.truthy(
						p.CFrame.Position.Y + p.Size.Y / 2 >= Height.WATER_Y - 0.01,
						`{p.Name} falls from the river's surface`
					)
				end
			end
		end
		t.eq(falls, 3, "Willow Falls, Leat Falls, Mill Falls")
	end)

	t.test("the culverts' headwalls stand off their roads' carriageways and pavements", function()
		local exp = Data.default():module("Expansion") :: any
		local roads = {}
		for _, r in exp.streets do
			roads[r.id] = r
		end
		for _, k in (L :: any).c.culverts do
			local r = roads[k.road]
			local reach = math.max(r.width / 2, if r.sidewalk then r.sidewalk.offset + r.sidewalk.width / 2 else 0)
			local m = folder:FindFirstChild(`Culvert_{k.id}`) :: any
			local walls = 0
			for _, p in m:GetChildren() do
				if string.find(p.Name, "Headwall", 1, true) then
					walls += 1
					local c = if r.axis == "z" then p.CFrame.Position.X else p.CFrame.Position.Z
					t.truthy(
						math.abs(c - r.coord) >= reach,
						`{k.id}.{p.Name}: {math.abs(c - r.coord)} off the road's line`
					)
				end
			end
			t.eq(walls, 2, `{k.id}: an inlet and an outlet`)
		end
	end)

	t.test("no prop stands in the town's parts; mapped by every project file; the town bake untouched", function()
		for _, f in { "default.project.json", "ci.project.json", "build.project.json" } do
			local doc = serde.decode("json", fs.readFile(f))
			t.eq(doc.tree.Workspace.Expansion.Streams["$path"].optional, "build/Expansion_Streams.rbxm", f)
		end
		if not fs.isFile("build/Town.rbxm") then
			print("      (build/Town.rbxm not baked: the clash check is skipped)")
			return
		end
		local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
		t.eq(town:FindFirstChild("Streams", true), nil)
		local C = 32
		local grid: { [number]: { { number } } } = {}
		local n = 0
		for _, d in town:GetDescendants() do
			if d:IsA("BasePart") and d.CanCollide then
				n += 1
				-- (the part's world-axis box from its rotation: a turned embankment wall is no wider than it is)
				local cf, s = d.CFrame, d.Size
				local c = cf.Position
				local rx, ry, rz = cf.XVector, cf.YVector, cf.ZVector
				local ex = math.abs(rx.X) * s.X / 2 + math.abs(ry.X) * s.Y / 2 + math.abs(rz.X) * s.Z / 2
				local ey = math.abs(rx.Y) * s.X / 2 + math.abs(ry.Y) * s.Y / 2 + math.abs(rz.Y) * s.Z / 2
				local ez = math.abs(rx.Z) * s.X / 2 + math.abs(ry.Z) * s.Y / 2 + math.abs(rz.Z) * s.Z / 2
				local box = { c.X - ex, c.X + ex, c.Y - ey, c.Y + ey, c.Z - ez, c.Z + ez }
				for i = math.floor(box[1] / C), math.floor(box[2] / C) do
					for k = math.floor(box[5] / C), math.floor(box[6] / C) do
						local key = i * 100000 + k
						grid[key] = grid[key] or {}
						table.insert(grid[key], box)
					end
				end
			end
		end
		t.truthy(n <= 27000, `the town bake {n} solid parts`)
		local clashes = {}
		for _, d in folder:GetDescendants() do
			if d:IsA("BasePart") then
				local c, s = d.CFrame.Position, d.Size
				local hx, hz = s.X / 2, s.Z / 2
				for i = math.floor((c.X - hx) / C), math.floor((c.X + hx) / C) do
					for k = math.floor((c.Z - hz) / C), math.floor((c.Z + hz) / C) do
						for _, b in grid[i * 100000 + k] or {} do
							if
								c.X + hx > b[1]
								and c.X - hx < b[2]
								and c.Z + hz > b[5]
								and c.Z - hz < b[6]
								and c.Y + s.Y / 2 > b[3]
								and c.Y - s.Y / 2 + 0.6 < b[4]
							then
								table.insert(clashes, `{d.Parent.Name}.{d.Name}`)
							end
						end
					end
				end
			end
		end
		t.eq(#clashes, 0, "props in the town's parts: " .. table.concat(clashes, ", "))
	end)
end
