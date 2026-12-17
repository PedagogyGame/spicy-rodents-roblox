--!strict
-- The town's existing water made better (BRIEF_ADDENDUM D54; docs/design/d54_streams_and_water.md §5 "Part-built
-- water and touches"), and its cost:
--   * pools read as pools: the town's water plate is the pool's clear blue water, level over a pale tiled floor, with
--     white tiled walls and the coping round it and dark blue lane lines down the floor (the yards bake);
--   * the North Park pond and the old-town brook are terrain water in a dip (World/WaterSpots, WorldGen/
--     WaterTerrain): the dips only lower the ground, keep to their lots (the brook's last leg to the storm-drain grate
--     beside it), hold their water, are at most WADE deep, touch nothing that stands in the town or the yards and
--     keep clear of the drains' carves; the brook runs downhill and ends at a headwall with a culvert into the drain;
--   * the galleria's coin fountain is a real fountain: the town's box is its water, a basin wall round it, two tiers,
--     a spray of particles with the engine's own texture, coins on the floor;
--   * the river: wet bands on both walls at the waterline, foam at every bridge pier in the water, flow flecks that
--     drift (tagged for Client/World/WaterView);
--   * the sewer water: murkier, over a dark silt bed, a slow drifting scum, splashes under the outlets, and quiet (the
--     D50 volumes);
--   * the cost: the town bake gains no part (its water lots keep one part each); the water look's parts (pools,
--     pond, brook, fountain) and the river's touches are counted in their streamed bakes.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local WaterSpots = require("@shared/World/WaterSpots")
local WaterLook = require("@shared/World/WaterLook")
local SewerLayout = require("@shared/World/SewerLayout")
local Yards = require("@shared/World/Yards")
local SewerAmbience = require("@client/World/SewerAmbience")
local WaterView = require("@client/World/WaterView")
local Palette = require("@worldgen/Palette")
local YardsBake = require("../../tools/bake/yards/Bake")
local NewTown = require("../../tools/bake/newtown/Build")
local RiverWater = require("../../tools/bake/newtown/Water")
local SewerBuild = require("../../tools/bake/sewers/Build")
local SewerWater = require("../../tools/bake/sewers/Water")
local Roads = require("../../generated/Roads")

local WATER_LOOK_BUDGET = 60 -- the design's "about 60 more" for pools, fountain and the glass-plate ponds
local RIVER_BUDGET = 115 -- the design's "river touches (about 115)"

local function halfExtents(part: any): (number, number, number)
	local cf, s = part.CFrame, part.Size
	local x, y, z = cf.XVector, cf.YVector, cf.ZVector
	return (math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z) / 2,
		(math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z) / 2,
		(math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z) / 2
end

local function partsOf(root: any): { any }
	local out = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(out, d)
		end
	end
	return out
end

local function rgb(p: any): { number }
	return { math.round(p.Color.R * 255), math.round(p.Color.G * 255), math.round(p.Color.B * 255) }
end

return function(t)
	Height.configure(require("../../generated/TerrainExtensions") :: any)
	WaterSpots.reset()
	local lots: { [string]: any } = {}
	for _, l in Data.default():lots() do
		lots[l.id] = l
	end
	local town = roblox.deserializeModel(fs.readFile("build/Town.rbxm"))[1]
	local townLots = town:FindFirstChild("Lots")
	local yards, yardsReport = YardsBake.build(roblox)
	local newTown = NewTown.build(roblox)
	local water = newTown:FindFirstChild("Water")

	t.test("pools: clear blue water over a pale tiled floor, white walls and coping, dark lane lines", function()
		local n = 0
		for id, lot in lots do
			if not WaterSpots.isPool(lot.type) then
				continue
			end
			n += 1
			local p = WaterSpots.pool(lot)
			local fp = lot.footprint
			local c = p.coping
			t.truthy(
				p.cx - p.w / 2 - c >= lot.x - fp.w / 2 and p.cx + p.w / 2 + c <= lot.x + fp.w / 2,
				`{id} in its lot (x)`
			)
			t.truthy(
				p.cz - p.d / 2 - c >= lot.z - fp.d / 2 and p.cz + p.d / 2 + c <= lot.z + fp.d / 2,
				`{id} in its lot (z)`
			)
			-- the floor over the ground everywhere under the pool, the water over the floor, the coping over the water
			for a = 0, 10 do
				for b = 0, 10 do
					local x = p.cx - p.w / 2 - c + (p.w + 2 * c) * a / 10
					local z = p.cz - p.d / 2 - c + (p.d + 2 * c) * b / 10
					t.truthy(Height.at(x, z) < p.floor, `{id}: the ground under the floor at {x}, {z}`)
				end
			end
			t.near(p.water - p.floor, WaterSpots.DEPTH, 1e-9)
			t.truthy(p.rim > p.water, "coping over the water")
			-- the town's plate is the water: one part, level at the water, clear blue glass
			local m = townLots:FindFirstChild(id)
			local ps = partsOf(m)
			t.eq(#ps, 1, `{id}: the town lot keeps one part`)
			local plate = ps[1]
			local _, hy = halfExtents(plate)
			t.near(plate.CFrame.Position.Y + hy, p.water, 1e-3, `{id} water level`)
			t.eq(plate.Material, roblox.Enum.Material.Glass)
			t.deepEq(rgb(plate), Palette.POOL_WATER)
			t.truthy(plate.Transparency > 0.3 and plate.Transparency < 0.6, "clear")
			local hx, _, hz = halfExtents(plate)
			t.near(hx * 2, p.w + 0.2, 1e-3)
			t.near(hz * 2, p.d + 0.2, 1e-3)
			-- the yards bake: floor, four walls, lane lines
			local y = yards:FindFirstChild(`Water_{id}`)
			t.truthy(y ~= nil and y.ModelStreamingMode == roblox.Enum.ModelStreamingMode.Atomic, `Water_{id}`)
			local floor = y:FindFirstChild("Floor")
			local _, fy = halfExtents(floor)
			t.near(floor.CFrame.Position.Y + fy, p.floor, 1e-3, "floor top")
			t.eq(floor.Material, roblox.Enum.Material.CeramicTiles)
			local walls, lanes = 0, 0
			for _, q in partsOf(y) do
				if string.sub(q.Name, 1, 5) == "Wall_" then
					walls += 1
					local _, wy = halfExtents(q)
					t.near(q.CFrame.Position.Y + wy, p.rim, 1e-3, "coping top")
					t.truthy(q.CanCollide and q.CanQuery, "the walls are solid (a squirrel climbs them)")
					t.eq(q.Material, roblox.Enum.Material.CeramicTiles)
				elseif string.sub(q.Name, 1, 9) == "LaneLine_" then
					lanes += 1
					local _, ly = halfExtents(q)
					local top = q.CFrame.Position.Y + ly
					t.truthy(top > p.floor and top < p.floor + 0.1, "a lane line on the floor, under the water")
					t.truthy(not q.CanCollide and not q.CanQuery)
				end
			end
			t.eq(walls, 4)
			t.eq(lanes, p.lanes)
			-- nothing of the town (but the lot's own plate) stands in the pool and its walls
			local x0, x1 = p.cx - p.w / 2 - c, p.cx + p.w / 2 + c
			local z0, z1 = p.cz - p.d / 2 - c, p.cz + p.d / 2 + c
			for _, q in partsOf(town) do
				if q ~= plate and q.Transparency < 1 then
					local qx, qy, qz = halfExtents(q)
					local o = q.CFrame.Position
					local meets = o.X + qx > x0 and o.X - qx < x1 and o.Z + qz > z0 and o.Z - qz < z1
					meets = meets and o.Y - qy < p.rim and o.Y + qy > p.ground.lo
					t.falsy(meets and qx < 60 and qz < 60, `{q:GetFullName()} in {id}'s pool`)
				end
			end
		end
		t.eq(n, 3, "the two estates' pools and the back-yard pool")
	end)

	-- every column a dip changes, its 4-stud square
	local function cellsOf(id: string): { { number } }
		return WaterSpots.cells(assert(WaterSpots.spot(id), id))
	end

	t.test("the pond and the brook: terrain water in a dip that only lowers, holds its water, wades", function()
		for _, id in { "north_pond", "outer_stream" } do
			local s = assert(WaterSpots.spot(id))
			local cells = cellsOf(id)
			local at: { [string]: { number } } = {}
			local wet = 0
			for _, c in cells do
				at[`{c[1]},{c[2]}`] = c
				local natural = Height.at(c[1], c[2])
				t.truthy(c[3] <= natural + 1e-9, `{id}: only lowers at {c[1]}, {c[2]}`)
				if c[4] > -1e9 then
					wet += 1
					t.truthy(c[4] - c[3] <= WaterSpots.WADE + 1e-9, `{id}: {c[4] - c[3]} deep`)
					t.truthy(c[4] - c[3] > 0.02)
				end
			end
			t.truthy(wet >= (if s.kind == "pond" then 100 else 50), `{id}: {wet} water columns`)
			-- holds its water: every neighbour of a water column is water at the same level or ground at or over it
			local bad = {}
			for _, c in cells do
				if c[4] > -1e9 then
					for _, o in { { -4, 0 }, { 4, 0 }, { 0, -4 }, { 0, 4 }, { -4, -4 }, { 4, 4 }, { -4, 4 }, { 4, -4 } } do
						local x, z = c[1] + o[1], c[2] + o[2]
						local nb = at[`{x},{z}`]
						if nb and nb[4] > -1e9 then
							if math.abs(nb[4] - c[4]) > 0.02 then
								table.insert(bad, `{x},{z} water step {nb[4] - c[4]}`)
							end
						else
							local top = if nb then nb[3] else Height.at(x, z)
							if top < c[4] - 0.05 then
								table.insert(bad, `{x},{z} ground {top} under the water {c[4]}`)
							end
						end
					end
				end
			end
			t.eq(table.concat(bad, "; ", 1, math.min(#bad, 5)), "", `{id}: {#bad} leaks`)
			-- the town's plate is an invisible placeholder now (the lot keeps one part)
			local ps = partsOf(townLots:FindFirstChild(id))
			t.eq(#ps, 1)
			t.truthy(ps[1].Transparency >= 1 and not ps[1].CanQuery and not ps[1].CanCollide, `{id} plate hidden`)
		end
	end)

	t.test("the dips keep to their lots and the brook's way to the grate, clear of roads, lots and drains", function()
		local B = WaterSpots.BROOK
		local grate = B.grate
		local last = B.points[#B.points]
		t.near(math.sqrt((last[1] - grate[1]) ^ 2 + (last[2] - grate[2]) ^ 2), B.endGap, 0.1, "ends by the grate")
		local spot = assert(WaterSpots.spot("outer_stream"))
		local pts = spot.points :: { { number } }
		t.truthy(pts[1][3] > pts[#pts][3], "the brook runs downhill to the grate")
		for i = 2, #pts do
			t.truthy(pts[i][3] <= pts[i - 1][3], "never uphill")
		end
		local carves = SewerLayout.new(require("../../generated/Sewers") :: any).carves
		local roads = {}
		for _, r in Roads :: any do
			if r.axis == "x" or r.axis == "z" then
				local a, b = math.min(r.start, r["end"]), math.max(r.start, r["end"])
				local hw = r.width / 2
				table.insert(
					roads,
					if r.axis == "x"
						then { a, b, r.coord - hw, r.coord + hw, r.id }
						else { r.coord - hw, r.coord + hw, a, b, r.id }
				)
			end
		end
		local OPEN = Yards.OPEN
		for _, id in { "north_pond", "outer_stream" } do
			local own = lots[id]
			local bad = {}
			for _, c in cellsOf(id) do
				local x0, x1, z0, z1 = c[1] - 2, c[1] + 2, c[2] - 2, c[2] + 2
				local inLot = x0 >= own.x - own.footprint.w / 2
					and x1 <= own.x + own.footprint.w / 2
					and z0 >= own.z - own.footprint.d / 2
					and z1 <= own.z + own.footprint.d / 2
				if not inLot then
					-- only the brook's last leg, toward the grate
					local toGrate = id == "outer_stream" and c[2] > own.z + own.footprint.d / 2 - 2
					if not toGrate or math.abs(c[1] - grate[1]) > 12 or c[2] > grate[2] - 6 then
						table.insert(bad, `{c[1]},{c[2]} outside {id}`)
					end
				end
				for _, r in roads do
					if x1 > r[1] and x0 < r[2] and z1 > r[3] and z0 < r[4] then
						table.insert(bad, `{c[1]},{c[2]} on {r[5]}`)
					end
				end
				for oid, l in lots do
					local fp = l.footprint
					if oid ~= id and fp and not OPEN[l.type] then
						if
							x1 > l.x - fp.w / 2
							and x0 < l.x + fp.w / 2
							and z1 > l.z - fp.d / 2
							and z0 < l.z + fp.d / 2
						then
							table.insert(bad, `{c[1]},{c[2]} on {oid}`)
						end
					end
				end
				-- a voxel clear of every carve of the drains near the surface (the grate's shaft)
				for _, b in carves do
					if b.y1 > c[3] - 8 and x1 + 4 > b.x0 and x0 - 4 < b.x1 and z1 + 4 > b.z0 and z0 - 4 < b.z1 then
						table.insert(bad, `{c[1]},{c[2]} by the drain's carve ({b.kind})`)
					end
				end
			end
			t.eq(table.concat(bad, "; ", 1, math.min(#bad, 5)), "", `{id}: {#bad} cells in the way`)
		end
	end)

	t.test("nothing of the town or the yards stands in a dip", function()
		local cells: { [string]: { number } } = {}
		for _, id in { "north_pond", "outer_stream" } do
			for _, c in cellsOf(id) do
				cells[`{c[1]},{c[2]}`] = c
			end
		end
		local bad = {}
		local function look(root: any, skip: (any) -> boolean)
			for _, p in partsOf(root) do
				if skip(p) or p.Transparency >= 1 then
					continue
				end
				local hx, hy, hz = halfExtents(p)
				local c = p.CFrame.Position
				if hx > 60 or hz > 60 then
					continue -- plates and grounds lie over the whole park; they are no thing standing
				end
				for x = math.floor((c.X - hx) / 4) * 4 + 2, c.X + hx, 4 do
					for z = math.floor((c.Z - hz) / 4) * 4 + 2, c.Z + hz, 4 do
						local cell = cells[`{x},{z}`]
						-- the cell's square meets the part's own footprint (not just its box round the world axes)
						local l = p.CFrame:PointToObjectSpace(roblox.Vector3.new(x, c.Y, z))
						local r = 2 * (math.abs(p.CFrame.XVector.X) + math.abs(p.CFrame.XVector.Z))
						local meets = math.abs(l.X) < p.Size.X / 2 + r and math.abs(l.Z) < p.Size.Z / 2 + r
						if cell and meets and c.Y - hy < Height.at(x, z) + 0.5 then
							table.insert(bad, `{p:GetFullName()} at {x}, {z}`)
						end
					end
				end
			end
		end
		look(town, function(p: any): boolean
			local m = p:FindFirstAncestorWhichIsA("Model")
			return m ~= nil and (m.Name == "north_pond" or m.Name == "outer_stream")
		end)
		look(yards, function(p: any): boolean
			local m = p:FindFirstAncestorWhichIsA("Model")
			return m ~= nil and string.sub(m.Name, 1, 6) == "Water_"
		end)
		t.eq(table.concat(bad, "; ", 1, math.min(#bad, 5)), "", `{#bad} things in a dip`)
	end)

	t.test(
		"the brook drains into storm drain 4 through a culvert in a headwall; the pond has rocks and lily pads",
		function()
			local b = yards:FindFirstChild("Water_outer_stream")
			t.truthy(b ~= nil, "the brook's model")
			t.truthy(b:FindFirstChild("Headwall") ~= nil and b:FindFirstChild("Culvert") ~= nil, "headwall and culvert")
			t.eq(b:GetAttribute("DrainsTo"), "P4.STREAM")
			local grate = WaterSpots.BROOK.grate
			local hw = b:FindFirstChild("Headwall")
			local hp = hw.CFrame.Position
			local d = math.sqrt((hp.X - grate[1]) ^ 2 + (hp.Z - grate[2]) ^ 2)
			t.truthy(d > 6 and d < 14, `the headwall {d} st from the grate`)
			local stones = 0
			for _, q in partsOf(b) do
				if string.sub(q.Name, 1, 10) == "StepStone_" then
					stones += 1
				end
			end
			t.eq(stones, 3, "stepping stones across")
			local p = yards:FindFirstChild("Water_north_pond")
			local pads = 0
			local pond = assert(WaterSpots.spot("north_pond"))
			for _, q in partsOf(p) do
				if string.sub(q.Name, 1, 8) == "LilyPad_" then
					pads += 1
					local _, hy = halfExtents(q)
					t.near(q.CFrame.Position.Y - hy, pond.water :: number, 0.05, "a pad on the water")
					local bed, w = WaterSpots.carveAt(pond, q.CFrame.Position.X, q.CFrame.Position.Z)
					t.truthy(bed ~= nil and w ~= nil, "over the water")
				end
			end
			t.truthy(pads >= 3, `{pads} lily pads`)
		end
	)

	t.test("the coin fountain: the town's box is its water; basin wall, tiers, spray, coins", function()
		local box = partsOf(townLots:FindFirstChild("galleria_coin_fountain"))
		t.eq(#box, 1, "the town lot keeps its one part")
		local b = box[1]
		t.eq(b.Material, roblox.Enum.Material.Glass)
		t.truthy(b.Transparency > 0.2 and b.Transparency < 0.6, "see-through water")
		t.truthy(b.CanCollide and b.CanQuery, "it still collides (World/Colliders' box, the walkers' wall)")
		t.near(b.Size.X, 39.75, 1e-3)
		local seat = b.CFrame.Position.Y - b.Size.Y / 2
		local F = WaterSpots.fountain(seat)
		t.near(b.CFrame.Position.Y + b.Size.Y / 2, F.water, 1e-3, "the box's top is the water")
		local f = water:FindFirstChild("Fountain")
		t.truthy(f ~= nil and f.ModelStreamingMode == roblox.Enum.ModelStreamingMode.Atomic, "the fountain's model")
		local walls, coins, emitters = 0, 0, 0
		for _, q in partsOf(f) do
			t.truthy(not q.CanCollide and not q.CanQuery and not q.CanTouch, q.Name)
			if string.sub(q.Name, 1, 5) == "Wall_" then
				walls += 1
				local _, hy = halfExtents(q)
				t.near(q.CFrame.Position.Y + hy, F.rim, 1e-3, "the basin's rim")
			elseif string.sub(q.Name, 1, 5) == "Coin_" then
				coins += 1
				t.truthy(q.CFrame.Position.Y < F.water - 1, "a coin under the water")
			end
		end
		for _, d in f:GetDescendants() do
			if d:IsA("ParticleEmitter") then
				emitters += 1
				t.truthy(string.sub(d.Texture, 1, 11) == "rbxasset://", "the engine's own texture: no upload")
				t.truthy(d.Parent:IsA("Attachment"), "on an attachment")
			end
		end
		t.eq(walls, 4)
		t.truthy(coins >= 6, `{coins} coins`)
		t.truthy(emitters >= 5, `{emitters} sprays (the jet, the arcs, the splash)`)
		for _, n in { "Floor", "Pedestal", "Bowl1", "Pool1", "Bowl2", "Pool2", "Spout", "Foam" } do
			t.truthy(f:FindFirstChild(n) ~= nil, n)
		end
		t.truthy(f:FindFirstChild("Spout").CFrame.Position.Y > F.water + 6, "the spout stands over the basin")
	end)

	t.test("the river: wet bands on both walls at the waterline, foam at the piers, drifting flecks", function()
		local rv = RiverWater.river()
		t.near(rv.water, Height.WATER_Y, 1e-9)
		local walls: { any } = {}
		for _, p in partsOf(townLots:FindFirstChild("quay_willow_river")) do
			if string.sub(p.Name, 1, 4) == "Wall" then
				table.insert(walls, p)
			end
		end
		local bands = water:FindFirstChild("RiverBands"):GetChildren()
		t.truthy(#bands >= 40, `{#bands} bands`)
		local sides = { W = 0, E = 0 }
		for _, band in bands do
			local side = string.sub(band.Name, 6, 6)
			sides[side] += 1
			local c = band.CFrame.Position
			local _, hy = halfExtents(band)
			t.truthy(c.Y - hy < rv.water and c.Y + hy > rv.water + 1, "across the waterline")
			t.truthy(c.Z > -610 + 60 and c.Z < 1107.5 - 60, "clear of the river's ends (the streams' work)")
			-- it sits into a wall of its side: the nearest wall's water face is within its thickness
			local best = math.huge
			for _, w in walls do
				if string.sub(w.Name, 5, 5) == side then
					local l = w.CFrame:PointToObjectSpace(c)
					if math.abs(l.Z) < w.Size.Z / 2 + 20 then
						best = math.min(best, math.abs(math.abs(l.X) - w.Size.X / 2))
					end
				end
			end
			t.truthy(best < 0.6, `{band.Name} at the wall's face ({best})`)
		end
		t.eq(sides.W, sides.E)
		t.eq(#rv.piers, 4, "the four piers in the water")
		for i = 1, #rv.piers do
			local m = water:FindFirstChild(`Pier_{i}`)
			t.truthy(m ~= nil and m:FindFirstChild("FoamS") and m:FindFirstChild("FoamN") and m:FindFirstChild("Wake"))
		end
		local drifting = 0
		for _, d in water:GetDescendants() do
			if d:IsA("Texture") then
				t.truthy(d:HasTag(WaterView.DRIFT_TAG), d:GetFullName())
				t.truthy(type(d:GetAttribute("DriftV")) == "number", "drift speed")
				t.truthy(string.sub(d.Texture, 1, 11) == "rbxasset://", "no upload")
				drifting += 1
			end
		end
		t.truthy(drifting >= 12, `{drifting} drifting textures`)
		for _, p in partsOf(water:FindFirstChild("RiverFlow")) do
			t.truthy(p.Transparency >= 1 and not p.CanQuery and not p.CanCollide, "an invisible sheet nothing meets")
			t.truthy(math.abs(p.CFrame.Position.Y - rv.water - RiverWater.FLOW.lift) < 1e-3, "just over the water")
		end
	end)

	t.test(
		"the sewer water: murkier over a silt bed, a drifting scum, splashes, and as quiet as D50 left it",
		function()
			local layout = SewerLayout.new(require("../../generated/Sewers") :: any)
			local root = SewerBuild.build(roblox, layout)
			local waters, scum, beds, splashes = 0, 0, 0, 0
			for _, d in root:GetDescendants() do
				if d:IsA("BasePart") and d.Name == "Water" then
					waters += 1
					t.deepEq(rgb(d), SewerWater.COLOUR)
					t.near(d.Transparency, SewerWater.TRANSPARENCY, 1e-6)
					t.near(d.Reflectance, SewerWater.REFLECTANCE, 1e-6)
					local s = d:FindFirstChild("Scum")
					if s and s:IsA("Texture") and s:HasTag(WaterView.DRIFT_TAG) then
						scum += 1
					end
				elseif d:IsA("BasePart") and d.Name == "ChannelBed" then
					beds += 1
					t.eq(d.Material, roblox.Enum.Material.Ground, "silt")
					t.truthy(rgb(d)[1] < 70, "dark")
				elseif d:IsA("ParticleEmitter") and d.Name == "Splash" then
					splashes += 1
					t.truthy(string.sub(d.Texture, 1, 11) == "rbxasset://", "no upload")
				elseif d:IsA("Sound") then
					t.truthy(false, `a sound in the drains' bake: {d:GetFullName()}`)
				end
			end
			t.truthy(waters >= 60, `{waters} water parts`)
			t.eq(scum, waters, "every water part drifts its scum")
			t.truthy(beds >= 60, `{beds} silt beds`)
			t.truthy(splashes >= 10, `{splashes} splashes under the outlets`)
			-- murkier and a bit more see-through than before (#4e6860 at 0.22), a little more shine (0.18)
			t.truthy(SewerWater.TRANSPARENCY > 0.22 and SewerWater.REFLECTANCE > 0.18)
			t.truthy(SewerWater.COLOUR[2] > SewerWater.COLOUR[3], "green")
			-- D50: the water's sounds stay where the owner put them
			t.near(SewerAmbience.VOLUME["sewer.trickle"], 0.08, 1e-12)
			t.near(SewerAmbience.VOLUME["sewer.riverHum"], 0.12, 1e-12)
			t.near(SewerAmbience.VOLUME["sewer.drip"], 0.5, 1e-12)
		end
	)

	t.test("the cost: no part in the town bake; the rest in the streamed bakes, within the design's budgets", function()
		local n = #partsOf(town)
		t.truthy(n <= 27000, `the town bake {n} parts`)
		for _, id in
			{
				"galleria_coin_fountain",
				"north_pond",
				"outer_stream",
				"core_backyard_pool",
				"estate_0_pool",
				"estate_1_pool",
			}
		do
			t.eq(#partsOf(townLots:FindFirstChild(id)), 1, `{id}: one part, as before`)
		end
		local yardsWater = 0
		for name, k in yardsReport.models do
			if string.sub(name, 1, 6) == "Water_" then
				yardsWater += k
			end
		end
		local fountain = #partsOf(water:FindFirstChild("Fountain"))
		local river = #partsOf(water) - fountain
		print(
			`      water look: {yardsWater} parts in the yards bake (pools, pond, brook) + {fountain} in the new town (the fountain) = {yardsWater + fountain}; river touches {river}; the town bake {n}`
		)
		t.truthy(yardsWater + fountain <= WATER_LOOK_BUDGET, `{yardsWater + fountain} parts for the water look`)
		t.truthy(river <= RIVER_BUDGET, `{river} parts for the river`)
		t.eq(water:GetAttribute("Parts"), #partsOf(water))
		t.truthy(newTown:GetAttribute("Parts") <= NewTown.BUDGET, "the new town within its budget")
		-- the birdbaths take the water's day colour
		local bird = 0
		for _, d in yards:GetDescendants() do
			if d:IsA("BasePart") and d.Name == "Birdbath_Water" then
				bird += 1
				t.deepEq(rgb(d), WaterLook.hex(WaterLook.DAY.color))
			end
		end
		t.truthy(bird > 0, "birdbaths")
	end)
end
