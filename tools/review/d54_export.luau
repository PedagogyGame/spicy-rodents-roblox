--!strict
-- tools/review/d54_export: one review scene per D54 eye-level view (tools/review/views_d54.json), in the scene format
-- tools/review/render.py reads, for tools/review/d54_render.py: the boot terrain as the server writes it round the
-- view (Shared/World/WaterColumns: a fine grid over the view's `window`, a coarse one round it) with each column's
-- water surface (`waterTop`: the river's, a stream's or pond's, the sea's; render.py's own flat river sheet is left
-- off), the streams' props (build/Expansion_Streams.rbxm) and the baked town, attractions and backdrop parts near it.
-- Usage (repo root): lune run tools/review/d54_export.luau [--views tools/review/views_d54.json] [--out build/review/d54]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Height = require("../../src/shared/World/Height")
local Backdrop = require("../../src/shared/World/Backdrop")
local WaterColumns = require("../../src/shared/World/WaterColumns")
local Streams = require("../../src/shared/World/Streams")

local viewsPath = "tools/review/views_d54.json"
local out = "build/review/d54"
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--views" then
		viewsPath = process.args[i + 1]
		i += 1
	elseif a == "--out" then
		out = process.args[i + 1]
		i += 1
	else
		error("unknown argument: " .. a)
	end
	i += 1
end

Height.configure(require("../../generated/TerrainExtensions") :: any)
Backdrop.reset()
local L = Height.streams() :: Streams.Layout

local function r4(n: number): number
	return math.floor(n * 1e4 + 0.5) / 1e4
end
local function r2(n: number): number
	return math.floor(n * 100 + 0.5) / 100
end
local function rgb(c: any): { number }
	return { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }
end
local function shapeOf(p: any): string
	if p.ClassName == "Part" then
		return p.Shape.Name
	elseif p.ClassName == "WedgePart" then
		return "Wedge"
	end
	return "Box"
end

local sources: { { any } } = {}
for _, f in
	{
		{ "streams", "build/Expansion_Streams.rbxm" },
		{ "town", "build/Town.rbxm" },
		{ "town", "build/Attractions.rbxm" },
		{ "town", "build/Backdrop.rbxm" },
		{ "town", "build/Expansion_Yards.rbxm" },
	}
do
	if fs.isFile(f[2]) then
		local list = {}
		for _, root in roblox.deserializeModel(fs.readFile(f[2])) do
			for _, d in root:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 0.95 then
					table.insert(list, d)
				end
			end
		end
		table.insert(sources, { f[1], list })
	else
		print(`d54 export: {f[2]} missing, left out`)
	end
end

local LETTER = { Pebble = "b", Mud = "m", Sand = "s", Cobblestone = "k" }
local COLOURS = {
	g = { 138, 159, 99 },
	m = { 111, 100, 80 },
	s = { 216, 201, 163 },
	b = { 141, 135, 123 },
	k = { 150, 146, 136 },
}

local function grid(x0: number, x1: number, z0: number, z1: number, st: number): any
	x0, z0 = math.floor(x0 / st) * st, math.floor(z0 / st) * st
	x1, z1 = math.ceil(x1 / st) * st, math.ceil(z1 / st) * st
	local nx, nz = (x1 - x0) // st, (z1 - z0) // st
	local hs = table.create(nx * nz)
	local tops = table.create(nx * nz)
	local mats = table.create(nz)
	local flags = table.create(nz)
	for k = 0, nz - 1 do
		local z = z0 + (k + 0.5) * st
		local mrow = table.create(nx)
		for c = 0, nx - 1 do
			local x = x0 + (c + 0.5) * st
			local h, w = WaterColumns.at(x, z)
			table.insert(hs, r2(h))
			table.insert(tops, if w then r2(w) else -1000)
			local m = Streams.materialAt(L, x, z, h, w)
			local letter = if m then LETTER[m] or "g" else "g"
			if
				letter == "g" and (Height.extensionMaterial(x, z) == "Sand" or (z > Backdrop.NORTH_FROM_Z and h < 3.2))
			then
				letter = "s"
			end
			if Height.insideRiverWater(x, z) then
				letter = "m"
			end
			mrow[c + 1] = letter
		end
		mats[k + 1] = table.concat(mrow)
		flags[k + 1] = string.rep("0", nx)
	end
	return {
		x0 = x0,
		z0 = z0,
		step = st,
		nx = nx,
		nz = nz,
		heights = hs,
		materials = table.concat(mats),
		water = table.concat(flags),
		waterTop = tops,
	}
end

local cfg = serde.decode("json", fs.readFile(viewsPath))
if not fs.isDir(out) then
	fs.writeDir(out)
end
for _, v in cfg.views do
	local t0 = os.clock()
	local w = v.window
	local cx, cz = (w[1] + w[3]) / 2, (w[2] + w[4]) / 2
	local reach = (v.partReach or 700) :: number
	local parts = {}
	for _, src in sources do
		for _, p in src[2] do
			local c = p.CFrame.Position
			local s = p.Size
			local r = math.max(s.X, s.Y, s.Z) / 2
			if math.abs(c.X - cx) - r < reach and math.abs(c.Z - cz) - r < reach then
				local cf = p.CFrame
				local x, y, z = cf.XVector, cf.YVector, cf.ZVector
				table.insert(parts, {
					g = src[1],
					p = p:GetFullName(),
					s = shapeOf(p),
					size = { r4(s.X), r4(s.Y), r4(s.Z) },
					pos = { r4(c.X), r4(c.Y), r4(c.Z) },
					rot = { r4(x.X), r4(y.X), r4(z.X), r4(x.Y), r4(y.Y), r4(z.Y), r4(x.Z), r4(y.Z), r4(z.Z) },
					c = rgb(p.Color),
					t = r2(p.Transparency),
					m = p.Material.Name,
				})
			end
		end
	end
	local far = (v.farReach or 1400) :: number
	local scene = {
		version = 1,
		units = "studs, Roblox axes (Y up, -Z forward)",
		parts = parts,
		beams = {},
		models = {},
		terrain = {
			waterY = Height.WATER_Y,
			colors = COLOURS,
			fine = grid(w[1], w[3], w[2], w[4], v.step or 2),
			coarse = grid(cx - far, cx + far, cz - far, cz + far, 16),
		},
	}
	fs.writeFile(`{out}/scene_{v.name}.json`, serde.encode("json", scene, false))
	print(string.format("d54 export: %s: %d parts in %.1f s", v.name, #parts, os.clock() - t0))
end
