--!strict
-- tools/review/far_view_export: the far view from the air, offline (D48 amendment: "full distance will need to be
-- rendered carefully, including sunsets and sunrises, etc, rolling hills distances"). Writes what
-- tools/review/far_view.py samples:
--   tris      every visible part of build/Backdrop.rbxm as world-space triangles (Block 12, WedgePart 8, Cylinder
--             as its box, Ball and Sphere-mesh ellipsoids as octahedra): x y z x y z x y z colour group
--   cards     the fog cards: centre, size, horizontal normal (toward the town), top and bottom y, layer
--   lights    night lights (Blink and NightLight parts): position, size, whether a fixed-size glow rides on them
--   terrain   the boot terrain the server writes (World/Height inside the clamp, World/Backdrop.groundAt in the
--             band and the north strip) on a STEP grid, and its water (sea and river) as a surface height
--   eyes      the eye points: centre, edge midpoints and corners of the world clamp at 60/120/180 st over the
--             ground under them (the balloon's cruise band, D48) and at 300 st above sea level (180 over the
--             town's highest ground)
-- Usage (repo root): lune run tools/review/far_view_export.luau [--rbxm build/Backdrop.rbxm] [--out build/far_view/scene.json]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Height = require("../../src/shared/World/Height")
local Backdrop = require("../../src/shared/World/Backdrop")

Height.configure(require("../../generated/TerrainExtensions"))
Backdrop.reset()

local rbxm, out = "build/Backdrop.rbxm", "build/far_view/scene.json"
do
	local i = 1
	while i <= #process.args do
		local a = process.args[i]
		if a == "--rbxm" then
			rbxm = process.args[i + 1]
			i += 1
		elseif a == "--out" then
			out = process.args[i + 1]
			i += 1
		else
			error("unknown argument: " .. a)
		end
		i += 1
	end
end

local Vector3 = roblox.Vector3
local STEP = 20

local function r1(n: number): number
	return math.floor(n * 10 + 0.5) / 10
end

local root = roblox.deserializeModel(fs.readFile(rbxm))[1]

local groups: { string } = {}
local groupIndex: { [string]: number } = {}
local function groupOf(p: any): number
	-- the child of Backdrop the part sits under (Land, Ranges, Ocean ...)
	local node = p
	while node.Parent and node.Parent ~= root do
		node = node.Parent
	end
	local g = node.Name
	if not groupIndex[g] then
		table.insert(groups, g)
		groupIndex[g] = #groups - 1
	end
	return groupIndex[g]
end

local tris: { number } = {}
local function push(a: any, b: any, c: any, col: number, g: number)
	for _, v in { a, b, c } do
		table.insert(tris, r1(v.X))
		table.insert(tris, r1(v.Y))
		table.insert(tris, r1(v.Z))
	end
	table.insert(tris, col)
	table.insert(tris, g)
end

local function colourOf(p: any): number
	local c = p.Color
	return math.floor(c.R * 255 + 0.5) * 65536 + math.floor(c.G * 255 + 0.5) * 256 + math.floor(c.B * 255 + 0.5)
end

local function box(p: any, col: number, g: number)
	local cf, s = p.CFrame, p.Size / 2
	local v = {}
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(v, (cf * Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)) :: any)
			end
		end
	end
	-- index = 1 + (sx>0)*4 + (sy>0)*2 + (sz>0)
	local faces = {
		{ 1, 2, 4, 3 },
		{ 5, 7, 8, 6 },
		{ 1, 5, 6, 2 },
		{ 3, 4, 8, 7 },
		{ 1, 3, 7, 5 },
		{ 2, 6, 8, 4 },
	}
	for _, f in faces do
		push(v[f[1]], v[f[2]], v[f[3]], col, g)
		push(v[f[1]], v[f[3]], v[f[4]], col, g)
	end
end

-- Roblox WedgePart: the full bottom and back (+Z) faces, the slope from the top back edge to the bottom front edge.
local function wedge(p: any, col: number, g: number)
	local cf, s = p.CFrame, p.Size / 2
	local function at(x: number, y: number, z: number): any
		return cf * Vector3.new(x * s.X, y * s.Y, z * s.Z)
	end
	local a0, a1 = at(-1, -1, -1), at(1, -1, -1) -- bottom front
	local b0, b1 = at(-1, -1, 1), at(1, -1, 1) -- bottom back
	local c0, c1 = at(-1, 1, 1), at(1, 1, 1) -- top back
	push(a0, b0, c0, col, g) -- side
	push(a1, c1, b1, col, g) -- side
	push(a0, a1, b1, col, g) -- bottom
	push(a0, b1, b0, col, g)
	push(b0, b1, c1, col, g) -- back
	push(b0, c1, c0, col, g)
	push(a0, c0, c1, col, g) -- slope
	push(a0, c1, a1, col, g)
end

local function octa(p: any, col: number, g: number)
	local cf, s = p.CFrame, p.Size / 2
	local px, nx = cf * Vector3.new(s.X, 0, 0), cf * Vector3.new(-s.X, 0, 0)
	local py, ny = cf * Vector3.new(0, s.Y, 0), cf * Vector3.new(0, -s.Y, 0)
	local pz, nz = cf * Vector3.new(0, 0, s.Z), cf * Vector3.new(0, 0, -s.Z)
	for _, a in { px, nx } do
		for _, b in { py, ny } do
			for _, c in { pz, nz } do
				push(a, b, c, col, g)
			end
		end
	end
end

local cards, lights = {}, {}
local parts = 0
for _, d in root:GetDescendants() do
	if d:IsA("BasePart") then
		parts += 1
		local cf = d.CFrame
		if d:FindFirstChildOfClass("SurfaceGui") then
			local look = cf.LookVector
			local half = d.Size.Y / 2
			table.insert(cards, {
				x = r1(cf.Position.X),
				z = r1(cf.Position.Z),
				w = r1(d.Size.X),
				nx = look.X,
				nz = look.Z,
				top = r1(cf.Position.Y + half),
				bottom = r1(cf.Position.Y - half),
				layer = d:GetAttribute("FogLayer") or 0,
			})
		elseif d.Transparency < 0.95 then
			local col, g = colourOf(d), groupOf(d)
			local mesh = d:FindFirstChildOfClass("SpecialMesh")
			if d.ClassName == "WedgePart" then
				wedge(d, col, g)
			elseif (mesh and mesh.MeshType.Name == "Sphere") or (d.ClassName == "Part" and d.Shape.Name == "Ball") then
				octa(d, col, g)
			else
				box(d, col, g)
			end
			if d:GetAttribute("Blink") or d:GetAttribute("NightLight") then
				local glow = d:FindFirstChildOfClass("BillboardGui")
				table.insert(lights, {
					name = d.Name,
					x = r1(cf.Position.X),
					y = r1(cf.Position.Y),
					z = r1(cf.Position.Z),
					size = r1(math.max(d.Size.X, d.Size.Y, d.Size.Z)),
					glowPx = if glow then glow.Size.X.Offset else 0,
				})
			end
		end
	end
end

-- terrain: the town (World/Height) and what BackdropTerrain writes around it
local c = Backdrop.clamp()
local B = Backdrop.BAND
local x0, x1 = math.floor((c.minX - B) / STEP) * STEP, math.ceil((c.maxX + B) / STEP) * STEP
local z0, z1 = math.floor((c.minZ - B) / STEP) * STEP, math.ceil(Backdrop.WATER_TO_Z / STEP) * STEP
local nx, nz = (x1 - x0) // STEP + 1, (z1 - z0) // STEP + 1
local th, tw = table.create(nx * nz), table.create(nx * nz)
for k = 0, nz - 1 do
	local z = z0 + k * STEP
	for i = 0, nx - 1 do
		local x = x0 + i * STEP
		local inBand = x >= c.minX - B and x <= c.maxX + B and z >= c.minZ - B
		local h = -1e4
		local w = -1e4
		if inBand then
			h = Backdrop.groundAt(x, z)
			if z >= Backdrop.NORTH_FROM_Z and h < Backdrop.SEA_Y then
				w = Backdrop.SEA_Y
			elseif Backdrop.outside(x, z) <= 0 and Height.insideRiverWater(x, z) then
				w = Height.WATER_Y
			end
		end
		table.insert(th, r1(h))
		table.insert(tw, r1(w))
	end
end

-- eye points: over the clamp's centre, edge midpoints and corners (inset 60 st), 60/120/180 st over the ground
local eyes = {}
local mx, mz = (c.minX + c.maxX) / 2, (c.minZ + c.maxZ) / 2
local spots = {
	{ "centre", Backdrop.CENTRE.x, Backdrop.CENTRE.z },
	{ "N", mx, c.maxZ - 260 },
	{ "S", mx, c.minZ + 60 },
	{ "W", c.minX + 60, mz },
	{ "E", c.maxX - 60, mz },
	{ "NW", c.minX + 60, c.maxZ - 260 },
	{ "NE", c.maxX - 60, c.maxZ - 260 },
	{ "SW", c.minX + 60, c.minZ + 60 },
	{ "SE", c.maxX - 60, c.minZ + 60 },
}
for _, s in spots do
	local g = math.max(Backdrop.groundAt(s[2], s[3]), Backdrop.SEA_Y)
	for _, up in { 60, 120, 180 } do
		table.insert(eyes, { name = `{s[1]}_{up}`, x = s[2], y = r1(g + up), z = s[3], ground = r1(g), up = up })
	end
	-- and at 300 st above sea level: 180 st over the highest ground of the town (the Lookout, about 115 st)
	table.insert(eyes, { name = `{s[1]}_300`, x = s[2], y = 300, z = s[3], ground = r1(g), up = 300 - g })
end

local dir = string.match(out, "^(.*)/[^/]*$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(
	out,
	serde.encode("json", {
		rbxm = rbxm,
		parts = parts,
		partCount = root:GetAttribute("PartCount"),
		groups = groups,
		tris = tris,
		cards = cards,
		lights = lights,
		clamp = { c.minX, c.maxX, c.minZ, c.maxZ },
		centre = { Backdrop.CENTRE.x, Backdrop.CENTRE.z },
		sunset = { Backdrop.SUNSET.x, Backdrop.SUNSET.z },
		terrain = { x0 = x0, z0 = z0, step = STEP, nx = nx, nz = nz, h = th, water = tw, band = B },
		streamingRadius = 1024,
		eyes = eyes,
	})
)
print(
	`far_view_export: {parts} parts -> {#tris // 11} triangles, {#cards} cards, {#lights} lights, terrain {nx}x{nz} -> {out}`
)
