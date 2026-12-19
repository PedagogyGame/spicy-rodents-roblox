--!strict
-- tools/ground/lib/Measure: where a squirrel's paws are against the terrain surface the engine draws (owner D56: "the
-- squirrels levelness in the grass"). Library for tools/ground/standing.luau and tests/unit/ground_standing.spec.luau.
--
-- The drawn surface (surfaceAt) is modelled from the voxels the server writes at boot, the way the writers encode
-- them: WorldGen/TerrainBake fills each 4-stud column to its height less SURFACE_BIAS (half a voxel), and the engine
-- draws (and its rays meet) a column whose topmost solid voxel has occupancy o at that voxel's centre + 4 o (measured:
-- tools/cloud/tasks/terrain_calib.luau), so a column's surface is the height written for it (column() / columnSurface()
-- round trip, pinned by the spec). Between column centres (4n + 2) the surface is the bilinear blend of the four
-- columns about the point (as tools/review draws the boot terrain). What the column holds:
--   * World/Height.at (the town, the D32 patches, the building sites, the D54 streams' beds and banks);
--   * the North Park pond's and the old-town brook's dips (WorldGen/WaterTerrain: WaterSpots.carveAt's bed, where it
--     is dry);
--   * the D53 burrow humps (Server/World/BurrowService: FillBlock Grass over each ramp: the box's top over every
--     column whose centre the box covers).
-- (Attraction and storm-drain carves are under buildings and roads: not ground a squirrel stands on in the open.)
--
-- What each mover stands on, before and after D56:
--   held   the player's squirrel (Client/World/ClientWorld: its ground ray meets the drawn surface at the feet point).
--          before: level at the ground under the feet point; after: Movement/GroundPose under all four paws, with
--          SquirrelVisual's rise (never lowered below the feet point's ground)
--   ai     a computer squirrel (the server stands it on its ground: World/Height before D56, World/DrawnGround over it
--          since; Client/Animation/AnimationDriver's probe lifts it onto the ground its ray meets, within
--          FIX_MIN..FIX_MAX, CLEARANCE over it). before: level; after: the probe's GroundPose fit
-- Each sample puts a body at a point heading a random way and measures every paw against the drawn surface under it
-- (studs; + over it, - into it), and the slope along the body the drawn body does not follow (radians).
-- Pure but for reading generated data and, for pavement, build/Town.rbxm (Lune).

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local Yards = require("@shared/World/Yards")
local Town = require("@shared/World/Town")
local WaterSpots = require("@shared/World/WaterSpots")
local BurrowLayout = require("@shared/World/BurrowLayout")
local GroundPose = require("@shared/Movement/GroundPose")
local DrawnGround = require("@shared/World/DrawnGround")

local Measure = {}

Measure.RES = 4
Measure.BIAS = 2 -- WorldGen/TerrainBake.SURFACE_BIAS (RES / 2)
-- Client/Animation/AnimationDriver's probe
Measure.PROBE = { fixMin = -0.75, fixMax = 1.4, clearance = 0.04 }

-- One dry column's occupancies from floorY up (ny voxels), as WorldGen/TerrainBake writes them.
function Measure.column(h: number, floorY: number, ny: number): { number }
	local out = table.create(ny, 0)
	for j = 1, ny do
		local yb = floorY + (j - 1) * Measure.RES
		local occ = (h - Measure.BIAS - yb) / Measure.RES
		out[j] = if occ > 1 then 1 elseif occ > 0 then occ else 0
	end
	return out
end

-- Where the engine draws a column (its topmost solid voxel's centre + RES x its occupancy), nil when empty.
function Measure.columnSurface(occs: { number }, floorY: number): number?
	for j = #occs, 1, -1 do
		if occs[j] > 0 then
			local yb = floorY + (j - 1) * Measure.RES
			return yb + Measure.RES / 2 + Measure.RES * occs[j]
		end
	end
	return nil
end

export type World = {
	columnAt: (x: number, z: number) -> number, -- the height written for the column whose centre is (x, z)
	surfaceAt: (x: number, z: number) -> number, -- the drawn surface
	analyticAt: (x: number, z: number) -> number, -- World/Height: what the server stood a computer body on until D56
	drawnAt: (x: number, z: number) -> number, -- World/DrawnGround over Height: what it stands one on since D56
	humps: { any },
	spots: { any },
}

local function obox(b: any): (any, number, number, number)
	local cf = b.cf
	local CF = roblox.CFrame
	local c = CF.new(cf[1], cf[2], cf[3])
		* CF.Angles(0, cf[4], 0)
		* CF.Angles(-(cf[5] or 0), 0, 0)
		* CF.Angles(0, 0, cf[6] or 0)
	return c, b.size[1] / 2, b.size[2] / 2, b.size[3] / 2
end

-- The top of an oriented box over (x, z), nil where the box does not cover it (FillBlock's earth).
local function boxTop(c: any, hx: number, hy: number, hz: number, x: number, z: number): number?
	-- the highest point of the box on the vertical line through (x, z): sample the line through the box
	local up = c.UpVector
	if math.abs(up.Y) < 0.2 then
		return nil
	end
	-- top face plane: n . (p - q) = 0, q = centre + n * hy (n the up vector, pointing up)
	local n = if up.Y > 0 then up else -up
	local q = c.Position + n * hy
	local y = q.Y - (n.X * (x - q.X) + n.Z * (z - q.Z)) / n.Y
	local l = c:PointToObjectSpace(roblox.Vector3.new(x, y, z))
	if math.abs(l.X) <= hx + 1e-6 and math.abs(l.Z) <= hz + 1e-6 then
		return y
	end
	return nil
end

-- The world as the boot writes it (Height configured from generated/TerrainExtensions by the caller): every column
-- holds World/DrawnGround over World/Height (the dips' dry beds; a wet dip's bed too, the humps' tops).
function Measure.world(): World
	local drawn = DrawnGround.new()
	local humps = {}
	local layout = BurrowLayout.default()
	if layout then
		for _, b in layout.humpBoxes() do
			local c, hx, hy, hz = obox(b)
			table.insert(humps, { c = c, hx = hx, hy = hy, hz = hz, box = b })
		end
	end
	local cache: { [number]: number } = {}
	local function columnAt(x: number, z: number): number
		local key = math.floor(x) * 100003 + math.floor(z)
		local known = cache[key]
		if known then
			return known
		end
		local h = drawn.at(x, z, Height.at(x, z))
		cache[key] = h
		return h
	end
	local function surfaceAt(x: number, z: number): number
		local R = Measure.RES
		local x0 = math.floor((x - R / 2) / R) * R + R / 2
		local z0 = math.floor((z - R / 2) / R) * R + R / 2
		local tx, tz = (x - x0) / R, (z - z0) / R
		local a, b = columnAt(x0, z0), columnAt(x0 + R, z0)
		local c, d = columnAt(x0, z0 + R), columnAt(x0 + R, z0 + R)
		return (a * (1 - tx) + b * tx) * (1 - tz) + (c * (1 - tx) + d * tx) * tz
	end
	return {
		columnAt = columnAt,
		surfaceAt = surfaceAt,
		analyticAt = Height.at,
		drawnAt = function(x: number, z: number): number
			return drawn.at(x, z, Height.at(x, z))
		end,
		humps = humps,
		spots = WaterSpots.spots(),
	}
end

-- an oriented box's top over (x, z) by the engine's own CFrame (the spec checks World/DrawnGround.boxTop against it)
function Measure.boxTop(b: any, x: number, z: number): number?
	local c, hx, hy, hz = obox(b)
	return boxTop(c, hx, hy, hz, x, z)
end

-- the town's sidewalk and road segments (build/Town.rbxm, Town.Roads Seg*): their top over (x, z), or nil
function Measure.pavement(path: string?): ((x: number, z: number) -> number?)?
	local file = path or "build/Town.rbxm"
	if not fs.isFile(file) then
		return nil
	end
	local model = roblox.deserializeModel(fs.readFile(file))[1]
	local roads = model:FindFirstChild("Roads")
	if roads == nil then
		return nil
	end
	local CELL = 32
	local grid: { [number]: { any } } = {}
	for _, d in roads:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide and string.sub(d.Name, 1, 3) == "Seg" then
			local c = d.CFrame
			local s = d.Size
			local rad = math.sqrt(s.X * s.X + s.Z * s.Z) / 2
			local p = c.Position
			for gx = math.floor((p.X - rad) / CELL), math.floor((p.X + rad) / CELL) do
				for gz = math.floor((p.Z - rad) / CELL), math.floor((p.Z + rad) / CELL) do
					local k = gx * 100003 + gz
					grid[k] = grid[k] or {}
					table.insert(grid[k], { c = c, hx = s.X / 2, hy = s.Y / 2, hz = s.Z / 2 })
				end
			end
		end
	end
	return function(x: number, z: number): number?
		local list = grid[math.floor(x / CELL) * 100003 + math.floor(z / CELL)]
		if list == nil then
			return nil
		end
		local best: number? = nil
		for _, b in list do
			local top = boxTop(b.c, b.hx, b.hy, b.hz, x, z)
			if top and (best == nil or top > best) then
				best = top
			end
		end
		return best
	end
end

-- a small deterministic generator (the samples are the same every run)
function Measure.rng(seed: number): (number, number) -> number
	local s = seed % 2147483647
	return function(a: number, b: number): number
		s = (s * 48271) % 2147483647
		return a + (b - a) * (s / 2147483647)
	end
end

export type Sample = { x: number, z: number, yaw: number }

-- The sample points by category: lawn, yard paint, slope, stream bank, burrow mound, pond bank, pavement.
function Measure.samples(w: World, pave: ((x: number, z: number) -> number?)?, per: number?): { [string]: { Sample } }
	local n = per or 400
	local rnd = Measure.rng(56)
	local data = Data.default()
	local town = Town.fromData(data)
	local lots = {}
	for _, lot in data:lots() do
		table.insert(lots, lot)
	end
	local out: { [string]: { Sample } } = {}
	local function add(cat: string, x: number, z: number)
		local list = out[cat] or {}
		out[cat] = list
		if #list < n then
			table.insert(list, { x = x, z = z, yaw = rnd(-math.pi, math.pi) })
		end
	end
	local function dry(x: number, z: number): boolean
		return Height.streamWater(x, z) == nil
			and not Height.insideRiverWater(x, z)
			and town:pavementAt(x, z) == nil
			and (pave == nil or pave(x, z) == nil)
	end
	-- lawns: the open lots (Yards.OPEN), on the grass
	local open = {}
	for _, lot in lots do
		if Yards.OPEN[lot.type] and lot.footprint and lot.type ~= "district_ground" then
			table.insert(open, lot)
		end
	end
	local yards = Yards.fromData(data, require("../../../generated/Roads") :: any)
	local tries = 0
	while (out.lawn == nil or #out.lawn < n) and tries < n * 40 and #open > 0 do
		tries += 1
		local lot = open[math.clamp(math.floor(rnd(1, #open + 1)), 1, #open)]
		local x = lot.x + rnd(-0.45, 0.45) * lot.footprint.w
		local z = lot.z + rnd(-0.45, 0.45) * lot.footprint.d
		if dry(x, z) then
			add("lawn", x, z)
		end
	end
	-- the yards' painted ground (World/Yards: stripes, beds, worn paths, shade, patches)
	tries = 0
	while (out["yard paint"] == nil or #out["yard paint"] < n) and tries < n * 60 do
		tries += 1
		local y = yards.yards[math.clamp(math.floor(rnd(1, #yards.yards + 1)), 1, #yards.yards)]
		local x, z = rnd(y.x0, y.x1), rnd(y.z0, y.z1)
		local hx = y.house
		local inHouse = x >= hx[1] and x <= hx[2] and z >= hx[3] and z <= hx[4]
		if not inHouse and Yards.material(yards, x, z) ~= nil and dry(x, z) then
			add("yard paint", x, z)
		end
	end
	-- slopes, the streams' banks: anywhere in the town's rectangle
	local clamp = Height.worldClamp()
	tries = 0
	while
		(out.slope == nil or #out.slope < n or out["stream bank"] == nil or #out["stream bank"] < n)
		and tries < n * 400
	do
		tries += 1
		local x, z = rnd(clamp.minX, clamp.maxX), rnd(clamp.minZ, clamp.maxZ)
		if dry(x, z) then
			local gx = (w.surfaceAt(x + 0.5, z) - w.surfaceAt(x - 0.5, z))
			local gz = (w.surfaceAt(x, z + 0.5) - w.surfaceAt(x, z - 0.5))
			local slope = math.sqrt(gx * gx + gz * gz)
			local cut = Height.natural(x, z) - Height.at(x, z)
			if cut > 0.2 and slope > 0.05 then
				add("stream bank", x, z)
			elseif slope >= 0.15 and slope <= 1.2 then
				add("slope", x, z)
			end
		end
	end
	-- the burrow humps (D53): over each box's footprint
	for _, b in w.humps do
		for _ = 1, math.ceil(n / math.max(#w.humps, 1)) + 1 do
			local l = roblox.Vector3.new(rnd(-b.hx, b.hx), b.hy, rnd(-b.hz, b.hz))
			local p = b.c:PointToWorldSpace(l)
			if dry(p.X, p.Z) then
				add("burrow mound", p.X, p.Z)
			end
		end
	end
	-- the pond's and the brook's dry banks (D54)
	for _, s in w.spots do
		local r = s.rect
		for _ = 1, n * 6 do
			local x, z = rnd(r.minX, r.maxX), rnd(r.minZ, r.maxZ)
			local bed, top = WaterSpots.carveAt(s, x, z)
			if bed and (top == nil or top <= bed) and dry(x, z) then
				add("pond bank", x, z)
			end
		end
	end
	-- pavement: the sidewalks' and roads' segments
	if pave then
		local strips = town.strips
		tries = 0
		while (out.pavement == nil or #out.pavement < n) and tries < n * 20 do
			tries += 1
			local s = strips[math.clamp(math.floor(rnd(1, #strips + 1)), 1, #strips)]
			local along = rnd(s.min, s.max)
			local across = s.coord + rnd(-s.half, s.half) * 0.8
			local x, z = if s.axis == "x" then along else across, if s.axis == "x" then across else along
			if pave(x, z) then
				local list = out.pavement or {}
				out.pavement = list
				if #list < n then
					table.insert(list, { x = x, z = z, yaw = rnd(-math.pi, math.pi) })
				end
			end
		end
	end
	return out
end

export type Stats = {
	n: number,
	meanAbs: number, -- mean over the samples of the worst paw's |error| (studs)
	p95: number,
	maxInto: number, -- the deepest any paw goes into the surface (studs, >= 0)
	maxOver: number, -- the furthest any paw stands over it
	tiltMean: number, -- radians of slope along the body the drawn body does not follow (mean)
	tiltMax: number,
}

local function stats(worst: { number }, into: number, over: number, tilts: { number }): Stats
	table.sort(worst)
	local n = #worst
	local sum = 0
	for _, v in worst do
		sum += v
	end
	local ts = 0
	local tmax = 0
	for _, v in tilts do
		ts += v
		tmax = math.max(tmax, v)
	end
	return {
		n = n,
		meanAbs = if n > 0 then sum / n else 0,
		p95 = if n > 0 then worst[math.max(1, math.ceil(n * 0.95))] else 0,
		maxInto = into,
		maxOver = over,
		tiltMean = if n > 0 then ts / n else 0,
		tiltMax = tmax,
	}
end

-- The paws of a body at feet height `feet` with attitude (pitch, roll), against `ground`.
local function paws(
	ground: (x: number, z: number) -> number,
	s: Sample,
	feet: number,
	pitch: number,
	roll: number
): ({ number }, number)
	local at = GroundPose.paws(s.x, s.z, s.yaw)
	local errs = table.create(4, 0)
	for i, p in GroundPose.drawnPaws(s.x, feet, s.z, s.yaw, pitch, roll) do
		errs[i] = p[2] - ground(p[1], p[3])
	end
	-- the slope along the body the drawn body does not follow
	local fore = (ground(at[3][1], at[3][2]) + ground(at[4][1], at[4][2])) / 2
	local hind = (ground(at[1][1], at[1][2]) + ground(at[2][1], at[2][2])) / 2
	local slope = math.atan2(fore - hind, GroundPose.PAWS.fore)
	return errs, math.abs(slope - pitch)
end

-- One mover's errors over a category's samples. `mover`: "held" or "ai"; `after`: the D56 pose.
function Measure.measure(
	w: World,
	pave: ((x: number, z: number) -> number?)?,
	list: { Sample },
	mover: string,
	after: boolean
): Stats
	local worst, tilts = {}, {}
	local into, over = 0, 0
	-- what the engine meets: the pavement's parts where they are, else the drawn terrain
	local function ground(x: number, z: number): number
		local p = if pave then pave(x, z) else nil
		local t = w.surfaceAt(x, z)
		return if p and p > t then p else t
	end
	local function groundAt(x: number, z: number, _refY: number): number
		return ground(x, z)
	end
	for _, s in list do
		local g = ground(s.x, s.z)
		local feet, pitch, roll = g, 0, 0
		if mover == "ai" then
			-- the server stands it on World/Height (with the pavement where there is pavement); the probe lifts it
			-- onto the ground its ray meets when that is in reach
			local p = if pave then pave(s.x, s.z) else nil
			local a = if after then w.drawnAt(s.x, s.z) else w.analyticAt(s.x, s.z)
			local server = if p and p > a then p else a
			local lift = g + Measure.PROBE.clearance - server
			feet = if lift >= Measure.PROBE.fixMin and lift <= Measure.PROBE.fixMax
				then g + Measure.PROBE.clearance
				else server
			if after and feet ~= server then
				local f, pp, rr = GroundPose.fit(groundAt, s.x, g, s.z, s.yaw)
				feet, pitch, roll = f + Measure.PROBE.clearance, pp, rr
			end
		elseif after then
			local f, pp, rr = GroundPose.fit(groundAt, s.x, g, s.z, s.yaw)
			feet = g + math.clamp(f - g, 0, GroundPose.C.step)
			pitch, roll = pp, rr
		end
		local errs, tilt = paws(ground, s, feet, pitch, roll)
		local w0 = 0
		for _, e in errs do
			w0 = math.max(w0, math.abs(e))
			into = math.max(into, -e)
			over = math.max(over, e)
		end
		table.insert(worst, w0)
		table.insert(tilts, tilt)
	end
	return stats(worst, into, over, tilts)
end

-- how far the server's ground is from the drawn surface over a category (people, gophers, and every computer body
-- before the client's probe): mean and max |difference|, before (World/Height) and after (World/DrawnGround)
function Measure.analytic(w: World, list: { Sample }): (number, number, number, number)
	local sum, max, sum2, max2 = 0, 0, 0, 0
	for _, s in list do
		local t = w.surfaceAt(s.x, s.z)
		local d = math.abs(w.analyticAt(s.x, s.z) - t)
		local d2 = math.abs(w.drawnAt(s.x, s.z) - t)
		sum += d
		max = math.max(max, d)
		sum2 += d2
		max2 = math.max(max2, d2)
	end
	local n = math.max(#list, 1)
	return sum / n, max, sum2 / n, max2
end

Measure.CATEGORIES = { "lawn", "yard paint", "slope", "stream bank", "burrow mound", "pond bank", "pavement" }

return Measure
