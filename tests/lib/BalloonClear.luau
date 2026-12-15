--!strict
-- tests/lib/BalloonClear: everything the hot air balloon could meet (owner D48), as a conservative height map: the
-- highest top of anything standing over each CELL x CELL square of the world, and the terrain (World/Height,
-- configured as the game configures it). What stands:
--   * every BasePart of the baked models in build/ (the town, the attractions, the expansion's bakes; not the
--     editor's ground plate, the backdrop beyond the clamp or the streamed interiors), visible or not, by its box;
--   * the trees drawn at runtime: the town's tree meshes (data/art/tree_meshes.json, each piece's box turned any
--     way), the D34 woods (their kind's height and crown x scale, from their foot), the D35 climbs and the hollow
--     trees (a trunk HOLLOW_TOP tall at the design's x, z x SPU);
--   * the balloon bake itself (tools/bake/balloon: the stations' kit and the wild trees), passed in: a part with the
--     attribute BalloonPad (a landing pad) is left out: the basket stands on it.
--   BalloonClear.new(extra?) -> Map   (extra: a Folder of parts to add, e.g. the balloon bake built in memory)
--   map:top(x, z, radius) -> top, what    the highest thing within `radius` (studs, plan) of (x, z): -inf when none
--   map:ground(x, z, radius) -> number    the highest terrain within `radius`
-- Pure Lune (@lune/roblox for loading); studs. Needs build/Town.rbxm (lune run tools/bake/main.luau).
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Height = require("@shared/World/Height")

local BalloonClear = {}

BalloonClear.CELL = 8
BalloonClear.HOLLOW_TOP = 90
BalloonClear.SPU = 2.5
BalloonClear.SKIP = table.freeze({
	["EditorGround.rbxm"] = true,
	["Backdrop.rbxm"] = true,
	["Interiors.rbxm"] = true,
	["Expansion_Balloon.rbxm"] = true, -- (passed in as `extra`, built from the code under test)
})

export type Map = {
	cells: { [number]: number },
	what: { [number]: string },
	top: (self: Map, x: number, z: number, radius: number) -> (number, string),
	ground: (self: Map, x: number, z: number, radius: number) -> number,
	files: { string },
}

local function key(i: number, k: number): number
	return (i + 4096) * 8192 + (k + 4096)
end

function BalloonClear.new(extra: any?): Map
	Height.configure(require("../../generated/TerrainExtensions") :: any)
	local C = BalloonClear.CELL
	local cells: { [number]: number } = {}
	local what: { [number]: string } = {}
	local function put(x0: number, x1: number, z0: number, z1: number, top: number, label: string)
		for i = math.floor(x0 / C), math.floor(x1 / C) do
			for k = math.floor(z0 / C), math.floor(z1 / C) do
				local kk = key(i, k)
				local had = cells[kk]
				if had == nil or top > had then
					cells[kk] = top
					what[kk] = label
				end
			end
		end
	end
	local function addPart(d: any, label: string)
		if d:GetAttribute("BalloonPad") then
			return
		end
		local cf, s = d.CFrame, d.Size
		local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
		local hx, hy, hz = s.X / 2, s.Y / 2, s.Z / 2
		local ex = math.abs(r.X) * hx + math.abs(u.X) * hy + math.abs(l.X) * hz
		local ey = math.abs(r.Y) * hx + math.abs(u.Y) * hy + math.abs(l.Y) * hz
		local ez = math.abs(r.Z) * hx + math.abs(u.Z) * hy + math.abs(l.Z) * hz
		local p = cf.Position
		put(p.X - ex, p.X + ex, p.Z - ez, p.Z + ez, p.Y + ey, label)
	end
	local files: { string } = {}
	assert(fs.isFile("build/Town.rbxm"), "build/Town.rbxm (lune run tools/bake/main.luau)")
	for _, f in fs.readDir("build") do
		if string.sub(f, -5) == ".rbxm" and not BalloonClear.SKIP[f] then
			table.insert(files, f)
			for _, root in roblox.deserializeModel(fs.readFile("build/" .. f)) do
				for _, d in root:GetDescendants() do
					if d:IsA("BasePart") then
						addPart(d, `{f}:{d:GetFullName()}`)
					end
				end
			end
		end
	end
	table.sort(files)
	if extra then
		for _, d in extra:GetDescendants() do
			if d:IsA("BasePart") then
				addPart(d, `balloon bake:{d:GetFullName()}`)
			end
		end
	end
	-- the town's tree meshes (runtime art over the baked trees)
	if fs.isFile("data/art/tree_meshes.json") then
		local doc = serde.decode("json", fs.readFile("data/art/tree_meshes.json"))
		for _, tr in doc.trees do
			for _, p in tr.parts do
				local cx, cy, cz = tr.pivot[1] + p.offset[1], tr.pivot[2] + p.offset[2], tr.pivot[3] + p.offset[3]
				local half = math.sqrt(p.size[1] ^ 2 + p.size[2] ^ 2 + p.size[3] ^ 2) / 2
				local foot = Height.at(tr.pivot[1], tr.pivot[3])
				put(cx - half, cx + half, cz - half, cz + half, math.max(cy, foot + cy) + half, `tree mesh {tr.label}`)
			end
		end
	end
	-- the woods and climbs (Server/Assets/WoodsArt; tools/bake/skylift's conifers)
	local ts = require("../../generated/TreeShapes") :: any
	local woods = ts.woods
	if woods then
		for _, t in woods.trees do
			local k = woods.kinds[t.kind]
			local reach = k.crown * t.scale
			local foot = math.max(t.y, Height.at(t.x, t.z))
			put(t.x - reach, t.x + reach, t.z - reach, t.z + reach, foot + k.height * t.scale, `woods {t.kind}`)
		end
		for _, c in woods.climbs do
			local reach = math.max(c.reach or 8, 4)
			local h = (c.climb and c.climb.trunk and c.climb.trunk.height or 20) * 1.3
			put(c.x - reach, c.x + reach, c.z - reach, c.z + reach, c.y + h, `climb {c.label}`)
		end
	end
	local hollows = require("../../generated/Hollows") :: any
	for _, h in hollows.hollows do
		-- (data/hollows.json keeps the design's x, z in HTML units: World/HollowLayout.C.spu studs each)
		local hx, hz = h.x * BalloonClear.SPU, h.z * BalloonClear.SPU
		put(hx - 10, hx + 10, hz - 10, hz + 10, Height.at(hx, hz) + BalloonClear.HOLLOW_TOP, `hollow {h.id}`)
	end

	local map = {
		cells = cells,
		what = what,
		files = files,
	} :: any
	function map.top(self: Map, x: number, z: number, radius: number): (number, string)
		local best, label = -math.huge, ""
		local r = radius + C * 0.7072
		for i = math.floor((x - radius) / C), math.floor((x + radius) / C) do
			for k = math.floor((z - radius) / C), math.floor((z + radius) / C) do
				local cx, cz = (i + 0.5) * C, (k + 0.5) * C
				if (cx - x) ^ 2 + (cz - z) ^ 2 <= r * r then
					local kk = key(i, k)
					local v = self.cells[kk]
					if v and v > best then
						best, label = v, self.what[kk]
					end
				end
			end
		end
		return best, label
	end
	function map.ground(_self: Map, x: number, z: number, radius: number): number
		local best = Height.at(x, z)
		local step = math.max(2, radius / 4)
		local rr = 0
		while rr <= radius + 1e-9 do
			local n = math.max(1, math.floor(2 * math.pi * rr / step))
			for a = 0, n - 1 do
				local th = 2 * math.pi * a / n
				best = math.max(best, Height.at(x + rr * math.cos(th), z + rr * math.sin(th)))
			end
			rr += step
		end
		return best
	end
	return map :: Map
end

return BalloonClear
