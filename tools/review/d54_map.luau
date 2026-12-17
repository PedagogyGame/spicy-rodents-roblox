--!strict
-- tools/review/d54_map: the D54 streams as built, from above (docs/renders/d54/built/streams_map_built.png). Samples
-- the boot terrain as the server writes it (Shared/World/WaterColumns: the ground, the river's, the streams' and the
-- sea's water), shades the ground by its slope, lays the roads, the buildings' boxes (World/Colliders) and the
-- streams' props (build/Expansion_Streams.rbxm: tools/bake/streams.luau) over it, and writes a raw RGB image (PPM)
-- and a JSON of labels; tools/review/d54_map.py turns them into the PNG with a legend. North up, east (+X, the river
-- side) on the LEFT, like the in-game map and the design's.
-- Usage (repo root): lune run tools/review/d54_map.luau [--out build/review/d54] [--res 2.5]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Height = require("../../src/shared/World/Height")
local Backdrop = require("../../src/shared/World/Backdrop")
local WaterColumns = require("../../src/shared/World/WaterColumns")
local Streams = require("../../src/shared/World/Streams")
local Colliders = require("../../src/shared/World/Colliders")
local Data = require("../../src/shared/Data")

local out = "build/review/d54"
local res = 2.5
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--out" then
		out = process.args[i + 1]
		i += 1
	elseif a == "--res" then
		res = tonumber(process.args[i + 1]) :: number
		i += 1
	else
		error("unknown argument: " .. a)
	end
	i += 1
end

Height.configure(require("../../generated/TerrainExtensions") :: any)
Backdrop.reset()
local L = Height.streams() :: Streams.Layout

-- the window: the river, the streams and a margin (studs)
local X0, X1, Z0, Z1 = -260, 2700, -1760, 1560
local W, H = math.floor((X1 - X0) / res), math.floor((Z1 - Z0) / res)
local img = buffer.create(W * H * 3)

local function put(px: number, py: number, r: number, g: number, b: number)
	if px < 0 or py < 0 or px >= W or py >= H then
		return
	end
	local o = (py * W + px) * 3
	buffer.writeu8(img, o, math.clamp(math.floor(r), 0, 255))
	buffer.writeu8(img, o + 1, math.clamp(math.floor(g), 0, 255))
	buffer.writeu8(img, o + 2, math.clamp(math.floor(b), 0, 255))
end
-- world -> pixel (east, +X, on the left; north, +Z, up)
local function pix(x: number, z: number): (number, number)
	return math.floor((X1 - x) / res), math.floor((Z1 - z) / res)
end

local t0 = os.clock()
local heights = table.create(W * H)
local wet = table.create(W * H)
for py = 0, H - 1 do
	local z = Z1 - (py + 0.5) * res
	for px = 0, W - 1 do
		local x = X1 - (px + 0.5) * res
		local h, w, kind = WaterColumns.at(x, z)
		heights[py * W + px + 1] = h
		wet[py * W + px + 1] = if w then (if kind == "stream" then 2 elseif kind == "river" then 3 else 1) else 0
	end
end
for py = 0, H - 1 do
	for px = 0, W - 1 do
		local k = py * W + px + 1
		local h = heights[k]
		local x = X1 - (px + 0.5) * res
		local z = Z1 - (py + 0.5) * res
		local wkind = wet[k]
		if wkind == 2 then
			put(px, py, 46, 128, 214) -- a stream or pond (drawn brighter than the river, as the design's)
		elseif wkind == 3 then
			put(px, py, 112, 168, 210)
		elseif wkind == 1 then
			put(px, py, 118, 172, 214)
		else
			-- hill shade from the slope toward the north-west light
			local hx = heights[py * W + math.min(px + 1, W - 1) + 1] - h
			local hz = heights[math.min(py + 1, H - 1) * W + px + 1] - h
			local shade = math.clamp(1 + (hx - hz) * 0.18, 0.7, 1.25)
			local mat = Streams.materialAt(L, x, z, h, nil)
			local r, g, b = 166, 190, 128
			if mat == "Mud" then
				r, g, b = 128, 116, 92
			elseif mat == "Sand" or Height.extensionMaterial(x, z) == "Sand" or (z > 1360 and h < 3.2) then
				r, g, b = 226, 214, 178
			elseif mat == "Cobblestone" then
				r, g, b = 150, 146, 136
			end
			put(px, py, r * shade, g * shade, b * shade)
		end
	end
end
print(string.format("d54 map: %d x %d px at %.1f st/px, terrain in %.1f s", W, H, res, os.clock() - t0))

local function rect(x0: number, z0: number, x1: number, z1: number, c: { number })
	local ax, ay = pix(math.max(x0, x1), math.max(z0, z1))
	local bx, by = pix(math.min(x0, x1), math.min(z0, z1))
	for py = ay, by do
		for px = ax, bx do
			put(px, py, c[1], c[2], c[3])
		end
	end
end
-- the roads (town and expansion), the buildings' boxes
local data = Data.default()
for _, r in data:roads() do
	if r.axis == "x" or r.axis == "z" then
		local a, b, hw = math.min(r.start, r["end"]), math.max(r.start, r["end"]), r.width / 2
		local col = if r.kind == "asphalt" then { 104, 104, 110 } else { 170, 168, 160 }
		if r.axis == "x" then
			rect(a, r.coord - hw, b, r.coord + hw, col)
		else
			rect(r.coord - hw, a, r.coord + hw, b, col)
		end
	end
end
local exp = data:module("Expansion") :: any
for _, r in exp.streets or {} do
	local a, b, hw = math.min(r.start, r["end"]), math.max(r.start, r["end"]), r.width / 2
	if r.axis == "x" then
		rect(a, r.coord - hw, b, r.coord + hw, { 104, 104, 110 })
	else
		rect(r.coord - hw, a, r.coord + hw, b, { 104, 104, 110 })
	end
end
for _, box in Colliders.fromData(data).boxes do
	rect(box.cx - box.hw, box.cz - box.hd, box.cx + box.hw, box.cz + box.hd, { 120, 112, 104 })
end
-- the streams' props, as baked
local labels = {}
if fs.isFile("build/Expansion_Streams.rbxm") then
	local root = roblox.deserializeModel(fs.readFile("build/Expansion_Streams.rbxm"))[1]
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide then
			local p, s = d.CFrame.Position, d.Size
			local cf = d.CFrame
			local ex = math.abs(cf.XVector.X) * s.X / 2
				+ math.abs(cf.YVector.X) * s.Y / 2
				+ math.abs(cf.ZVector.X) * s.Z / 2
			local ez = math.abs(cf.XVector.Z) * s.X / 2
				+ math.abs(cf.YVector.Z) * s.Y / 2
				+ math.abs(cf.ZVector.Z) * s.Z / 2
			local col = if string.find(d.Name, "Deck", 1, true)
				then { 140, 92, 46 }
				elseif string.find(d.Name, "Stone", 1, true) then { 70, 70, 74 }
				else { 72, 72, 76 }
			rect(p.X - ex, p.Z - ez, p.X + ex, p.Z + ez, col)
		end
	end
else
	print("d54 map: build/Expansion_Streams.rbxm missing (lune run tools/bake/streams.luau): props left out")
end
for _, s in L.c.streams do
	local along = ({ A = 0.55, B = 0.3, C = 0.62, D = 0.45 } :: any)[s.id] or 0.5
	local x, z = Streams.at(s.points, s.length * along)
	local px, py = pix(x, z)
	-- (north of a stream running east-west, beside one running north-south)
	local dy = if s.id == "A" or s.id == "D" then -8 else 14
	table.insert(
		labels,
		{ text = `{s.id} {s.name}  {math.floor(s.length + 0.5)} st`, x = px, y = py + dy, kind = "stream" }
	)
end
for _, p in L.c.ponds do
	local px, py = pix(p.cx, if p.id == "weir_pool" then p.cz + p.rz + 40 else p.cz - p.rz - 6)
	table.insert(labels, { text = p.name, x = px, y = py, kind = "pond" })
end
for _, c in L.c.crossings do
	local px, py = pix((c.ax + c.bx) / 2, (c.az + c.bz) / 2)
	table.insert(labels, { text = c.kind, x = px, y = py, kind = "crossing" })
end
for _, k in L.c.culverts do
	local px, py = pix((k.x0 + k.x1) / 2, (k.z0 + k.z1) / 2)
	table.insert(labels, { text = "culvert", x = px, y = py, kind = "culvert" })
end
do
	local px, py = pix(2160, 1100)
	table.insert(labels, { text = "end wall", x = px, y = py, kind = "wall" })
	px, py = pix(2108, -600)
	table.insert(labels, { text = "Willow River", x = px, y = py - 40, kind = "river" })
end
if not fs.isDir(out) then
	fs.writeDir(out)
end
fs.writeFile(`{out}/map.ppm`, `P6\n{W} {H}\n255\n` .. buffer.tostring(img))
fs.writeFile(
	`{out}/map.json`,
	serde.encode("json", { width = W, height = H, res = res, window = { X0, X1, Z0, Z1 }, labels = labels }, true)
)
print(string.format("d54 map: -> %s/map.ppm, map.json in %.1f s", out, os.clock() - t0))
