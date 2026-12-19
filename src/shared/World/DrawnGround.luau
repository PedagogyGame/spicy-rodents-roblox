--!strict
-- ReplicatedStorage.Shared.World.DrawnGround
-- The terrain as the boot draws it where it is not World/Height (owner D56: "make sure the mechanics work for the trees
-- and grass etc"). World/Height is the ground the terrain is written from, and the ground the server stands every
-- computer body on (AI/TownAI's groundAt: people, computer squirrels, the fox, the deer). Two later writes change the
-- terrain where Height does not know it:
--   * the North Park pond and the old-town brook (D54, WorldGen/WaterTerrain): their dips are cut below Height
--     (WaterSpots.carveAt's bed), up to 2.9 studs on the dry banks; a body stood on Height there floated over the bank;
--   * the burrow humps (D53, Server/World/BurrowService): earth FillBlock'd over each ramp where it comes up behind a
--     mound, up to 6 studs over Height; a body stood on Height there walked inside the hump.
-- (tools/ground/standing.luau measured both; the client's probe, Client/Animation/AnimationDriver, only reaches
-- -0.75..+1.4 studs.) at(x, z, h) is the drawn ground over a ground of `h` (Height.at, or anything already on it): the
-- dip's bed where it is dry and lower, a hump's top where it is higher, blended across the hump's edge from column
-- centre to column centre as the voxels hold it. Where the dips hold water the bed is returned too (the walkers keep
-- out of the water: World/WalkWay).
-- Interface: new(opts?) -> Drawn; Drawn.at(x, z, h) -> number; Drawn.hump(x, z) -> number?; default() -> Drawn;
--   reset(); boxTop(box, x, z) -> number? (pure: an oriented box's top over (x, z), as BurrowService fills it)
-- Box: { cf = { x, y, z, yaw, pitch, roll }, size = { x, y, z } } (World/BurrowLayout's: CFrame.new(x, y, z) *
-- Angles(0, yaw, 0) * Angles(-pitch, 0, 0) * Angles(0, 0, roll)). Pure; no engine calls. No side effects on require.

local WaterSpots = require("./WaterSpots")
local BurrowLayout = require("./BurrowLayout")

local DrawnGround = {}

local CELL = 32
local RES = 4 -- the terrain's voxel (WorldGen/TerrainBake)

export type Drawn = {
	at: (x: number, z: number, h: number) -> number,
	hump: (x: number, z: number) -> number?,
}

type Box = { cf: { number }, size: { number } }
type Prepared = {
	cx: number,
	cy: number,
	cz: number,
	-- the box's axes in world space (columns of its rotation): right, up, back
	ax: { number },
	ay: { number },
	az: { number },
	hx: number,
	hy: number,
	hz: number,
}

local function matmul(a: { number }, b: { number }): { number }
	-- row-major 3x3
	local out = table.create(9, 0)
	for r = 0, 2 do
		for c = 0, 2 do
			local s = 0
			for k = 0, 2 do
				s += a[r * 3 + k + 1] * b[k * 3 + c + 1]
			end
			out[r * 3 + c + 1] = s
		end
	end
	return out
end

local function prepare(b: Box): Prepared
	local cf = b.cf
	local yaw, pitch, roll = cf[4] or 0, -(cf[5] or 0), cf[6] or 0
	local cy, sy = math.cos(yaw), math.sin(yaw)
	local cp, sp = math.cos(pitch), math.sin(pitch)
	local cr, sr = math.cos(roll), math.sin(roll)
	local ry = { cy, 0, sy, 0, 1, 0, -sy, 0, cy }
	local rx = { 1, 0, 0, 0, cp, -sp, 0, sp, cp }
	local rz = { cr, -sr, 0, sr, cr, 0, 0, 0, 1 }
	local m = matmul(matmul(ry, rx), rz)
	return {
		cx = cf[1],
		cy = cf[2],
		cz = cf[3],
		ax = { m[1], m[4], m[7] },
		ay = { m[2], m[5], m[8] },
		az = { m[3], m[6], m[9] },
		hx = b.size[1] / 2,
		hy = b.size[2] / 2,
		hz = b.size[3] / 2,
	}
end

local function preparedTop(p: Prepared, x: number, z: number): number?
	-- the face whose normal points most up is the top: the up axis, or whichever axis is steeper
	local n, h = p.ay, p.hy
	if math.abs(p.ax[2]) > math.abs(n[2]) then
		n, h = p.ax, p.hx
	end
	if math.abs(p.az[2]) > math.abs(n[2]) then
		n, h = p.az, p.hz
	end
	if math.abs(n[2]) < 0.2 then
		return nil
	end
	local s = if n[2] > 0 then 1 else -1
	local nx, ny, nz = n[1] * s, n[2] * s, n[3] * s
	local qx, qy, qz = p.cx + nx * h, p.cy + ny * h, p.cz + nz * h
	local y = qy - (nx * (x - qx) + nz * (z - qz)) / ny
	-- inside the box's footprint (its local coordinates of the point on the top face)
	local dx, dy, dz = x - p.cx, y - p.cy, z - p.cz
	local lx = dx * p.ax[1] + dy * p.ax[2] + dz * p.ax[3]
	local ly = dx * p.ay[1] + dy * p.ay[2] + dz * p.ay[3]
	local lz = dx * p.az[1] + dy * p.az[2] + dz * p.az[3]
	local eps = 1e-6
	if math.abs(lx) <= p.hx + eps and math.abs(ly) <= p.hy + eps and math.abs(lz) <= p.hz + eps then
		return y
	end
	return nil
end

function DrawnGround.boxTop(b: Box, x: number, z: number): number?
	return preparedTop(prepare(b), x, z)
end

-- opts: humps (World/BurrowLayout's humpBoxes(); the default layout's when nil), spots (World/WaterSpots.spots()
-- when nil; {} for none)
type Opts = { humps: { Box }?, spots: { any }? }

function DrawnGround.new(opts: Opts?): Drawn
	local o: Opts = opts or {}
	local boxes: { Box } = o.humps
		or (function(): { Box }
			local ok, layout = pcall(BurrowLayout.default)
			return if ok and layout then (layout :: any).humpBoxes() else {}
		end)()
	local grid: { [number]: { Prepared } } = {}
	for _, b in boxes do
		local p = prepare(b)
		local r = math.sqrt(p.hx * p.hx + p.hy * p.hy + p.hz * p.hz)
		for gx = math.floor((p.cx - r) / CELL), math.floor((p.cx + r) / CELL) do
			for gz = math.floor((p.cz - r) / CELL), math.floor((p.cz + r) / CELL) do
				local k = gx * 65536 + gz
				local list = grid[k]
				if list == nil then
					list = {}
					grid[k] = list
				end
				table.insert(list, p)
			end
		end
	end
	local spots: { any } = o.spots or WaterSpots.spots()
	local function hump(x: number, z: number): number?
		local list = grid[math.floor(x / CELL) * 65536 + math.floor(z / CELL)]
		if list == nil then
			return nil
		end
		local best: number? = nil
		for _, p in list do
			local top = preparedTop(p, x, z)
			if top and (best == nil or top > best) then
				best = top
			end
		end
		return best
	end
	local function at(x: number, z: number, h: number): number
		for _, s in spots do
			local r = s.rect
			if x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ then
				local bed = WaterSpots.carveAt(s, x, z)
				if bed and bed < h then
					h = bed
				end
			end
		end
		-- the humps as the voxels hold them: FillBlock fills the 4-stud columns whose centres the box covers, and the
		-- surface blends from column centre to column centre (a hump's edge is a slope four studs wide, not a wall)
		if grid[math.floor(x / CELL) * 65536 + math.floor(z / CELL)] == nil then
			return h
		end
		local x0 = math.floor((x - RES / 2) / RES) * RES + RES / 2
		local z0 = math.floor((z - RES / 2) / RES) * RES + RES / 2
		local tx, tz = (x - x0) / RES, (z - z0) / RES
		local function col(cx: number, cz: number): number
			local top = hump(cx, cz)
			return if top and top > h then top else h
		end
		local a, b = col(x0, z0), col(x0 + RES, z0)
		local c, d = col(x0, z0 + RES), col(x0 + RES, z0 + RES)
		return (a * (1 - tx) + b * tx) * (1 - tz) + (c * (1 - tx) + d * tx) * tz
	end
	return { at = at, hump = hump }
end

local cached: Drawn? = nil

-- the town's own (the compiled burrows, the water spots of the configured World/Height)
function DrawnGround.default(): Drawn
	if cached == nil then
		cached = DrawnGround.new()
	end
	return cached :: Drawn
end

-- forget the default (World/Height configured again)
function DrawnGround.reset()
	cached = nil
end

return DrawnGround
