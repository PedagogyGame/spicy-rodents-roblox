--!strict
-- tools/review/emptiness: how bare a stretch of the world is (owner D52: "some of the areas are a little bit too
-- empty, like around across the bridge in the new town"). A grid of CELL-stud cells over a rectangle; a cell is
-- land when it is not river water (World/Height) and not under a building's footprint; a land cell is EMPTY when no
-- visible thing stands within RADIUS studs of its centre. A thing is any visible part rising more than RISE studs
-- over the ground under it (furniture, trees, lamps, walls, cars), so plates, roads, paint and the paving do not
-- count. Reads the baked rbxm files.
-- Usage (repo root): lune run tools/review/emptiness.luau [--box x0 z0 x1 z1] [--cell 10] [--radius 15]
--   [--files a.rbxm,...] [--json build/review/emptiness.json] (then tools/review/emptiness_map.py for a picture)
-- Default box: the Quay's east bank, the new town across the stone bridge (x 2290..2875, z -610..1105).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Height = require("../../src/shared/World/Height")
Height.configure(require("../../generated/TerrainExtensions") :: any)

local box = { 2290, -610, 2875, 1105 }
local CELL, RADIUS, RISE = 10, 15, 0.6
local files: { string }? = nil
local out = "build/review/emptiness.json"
do
	local a = process.args
	local i = 1
	while i <= #a do
		local k = a[i]
		if k == "--box" then
			box = {
				assert(tonumber(a[i + 1])),
				assert(tonumber(a[i + 2])),
				assert(tonumber(a[i + 3])),
				assert(tonumber(a[i + 4])),
			}
			i += 4
		elseif k == "--cell" then
			CELL = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--radius" then
			RADIUS = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--files" then
			files = string.split(a[i + 1], ",")
			i += 1
		elseif k == "--json" then
			out = a[i + 1]
			i += 1
		else
			error("unknown argument: " .. k)
		end
		i += 1
	end
end
if not files then
	local found = {}
	for _, name in fs.readDir("build") do
		if name == "Town.rbxm" or name == "Attractions.rbxm" or string.match(name, "^Expansion_.*%.rbxm$") then
			table.insert(found, "build/" .. name)
		end
	end
	table.sort(found)
	files = found
end

-- world AABB of a part
local function aabb(p: any): ({ number }, { number })
	local cf, s = p.CFrame, p.Size
	local x, y, z = cf.XVector, cf.YVector, cf.ZVector
	local h = {
		(math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z) / 2,
		(math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z) / 2,
		(math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z) / 2,
	}
	local c = cf.Position
	return { c.X - h[1], c.Y - h[2], c.Z - h[3] }, { c.X + h[1], c.Y + h[2], c.Z + h[3] }
end

-- the ground under a point: the terrain, or the bridge deck
local function groundAt(x: number, z: number): number
	local deck = Height.riverDeckAt(x, z)
	local g = Height.at(x, z)
	return if deck and deck > g then deck else g
end

-- things (risen parts) and building footprints, bucketed by cell
local things: { [string]: { { number } } } = {}
local buildings: { { number } } = {}
local function bucket(lo: { number }, hi: { number })
	for i = math.floor((lo[1] - RADIUS) / CELL), math.floor((hi[1] + RADIUS) / CELL) do
		for k = math.floor((lo[3] - RADIUS) / CELL), math.floor((hi[3] + RADIUS) / CELL) do
			local key = `{i},{k}`
			local l = things[key]
			if not l then
				l = {}
				things[key] = l
			end
			table.insert(l, { lo[1], lo[3], hi[1], hi[3] })
		end
	end
end
local counted = 0
local rects: { { number } } = {} -- the things in the box, for the map (x0, z0, x1, z1)
for _, path in assert(files) do
	for _, root in roblox.deserializeModel(fs.readFile(path)) do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency < 0.95 then
				local lo, hi = aabb(d)
				if
					hi[1] >= box[1] - RADIUS
					and lo[1] <= box[3] + RADIUS
					and hi[3] >= box[2] - RADIUS
					and lo[3] <= box[4] + RADIUS
				then
					local cx, cz = (lo[1] + hi[1]) / 2, (lo[3] + hi[3]) / 2
					-- the size limit keeps the district's 1.7 km plates and the river's walls out of "things"
					local spread = math.max(hi[1] - lo[1], hi[3] - lo[3])
					if hi[2] - groundAt(cx, cz) > RISE and spread < 160 then
						bucket(lo, hi)
						counted += 1
						if cx >= box[1] and cx <= box[3] and cz >= box[2] and cz <= box[4] then
							table.insert(rects, { lo[1], lo[3], hi[1], hi[3] })
						end
					end
				end
			end
		end
		-- a lot with a building: its body (the first big colliding part over 8 st tall) is a footprint
		for _, m in root:GetDescendants() do
			if m:IsA("Model") and m.Parent and m.Parent.Name == "Lots" then
				local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
				for _, d in m:GetDescendants() do
					if d:IsA("BasePart") and d.CanCollide and d.Transparency < 0.95 then
						local a, b = aabb(d)
						if b[2] - a[2] > 8 and math.max(b[1] - a[1], b[3] - a[3]) < 300 then
							for j = 1, 3 do
								lo[j] = math.min(lo[j], a[j])
								hi[j] = math.max(hi[j], b[j])
							end
						end
					end
				end
				if lo[1] < math.huge then
					table.insert(buildings, { lo[1], lo[3], hi[1], hi[3] })
				end
			end
		end
	end
end

local land, empty, inBuilding, water = 0, 0, 0, 0
local grid = {}
local nx, nz = math.floor((box[3] - box[1]) / CELL), math.floor((box[4] - box[2]) / CELL)
for i = 0, nx - 1 do
	for k = 0, nz - 1 do
		local x, z = box[1] + (i + 0.5) * CELL, box[2] + (k + 0.5) * CELL
		local state = "empty"
		if Height.insideRiverWater(x, z) then
			state = "water"
			water += 1
		else
			for _, b in buildings do
				if x >= b[1] and x <= b[3] and z >= b[2] and z <= b[4] then
					state = "building"
					inBuilding += 1
					break
				end
			end
		end
		if state == "empty" then
			land += 1
			local l = things[`{math.floor(x / CELL)},{math.floor(z / CELL)}`]
			if l then
				for _, t in l do
					local dx = math.max(t[1] - x, 0, x - t[3])
					local dz = math.max(t[2] - z, 0, z - t[4])
					if dx * dx + dz * dz <= RADIUS * RADIUS then
						state = "near"
						break
					end
				end
			end
			if state == "empty" then
				empty += 1
			end
		end
		table.insert(grid, state)
	end
end
local dir = string.match(out, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(
	out,
	serde.encode("json", {
		box = box,
		cell = CELL,
		radius = RADIUS,
		nx = nx,
		nz = nz,
		grid = grid,
		land = land,
		empty = empty,
		things = rects,
		buildings = buildings,
	}, false)
)
print(
	string.format(
		"emptiness: box x %g..%g z %g..%g, %d-st cells: %d land (%d water, %d under buildings); %d empty "
			.. "(nothing over %.1f st within %g st) = %.1f %%; %d things counted",
		box[1],
		box[3],
		box[2],
		box[4],
		CELL,
		land,
		water,
		inBuilding,
		empty,
		RISE,
		RADIUS,
		100 * empty / math.max(land, 1),
		counted
	)
)
