--!strict
-- tools/bake/yards/Bake: builds Workspace.Expansion.Yards (owner D52, the yards made more lived-in) in memory, from
-- Shared/World/Yards.props (where each thing stands: the town's lots, roads, trunks and fences; no prop in the new
-- town over the bridge). tools/bake/yards.luau writes it to build/Expansion_Yards.rbxm, mapped by the default, ci and
-- build project files ($path optional; gitignored like the other bakes). Outside the town bake: the town's
-- 27,000-part budget is untouched. Contents of the root Folder "Yards" (attribute Parts):
--   Yard_<lot id>  (Atomic: a yard streams in whole) one per house with anything in its yard, attribute Yard:
--     Flowers_<n>   a clump on the bed by the door: Leaves (a low green mound) and Bloom (a ball of colour)
--     Planter_<n>   a terracotta box (Pot, solid) with a clipped shrub (Shrub) either side of the worn path
--     Hedge_<n>     a low clipped hedge (HEDGE_H tall, solid) down a side of the door-side lawn, in pieces no
--                   longer than HEDGE_PIECE that each sit on their own ground
--     Birdbath      a stone pedestal and bowl (solid) with a still pool of water
--     HoseReel      a green reel on its stand by the back corner of the house
--     Gnome         a small garden gnome (sage coat, terracotta hat, white beard) by the bed's end, in some yards
--   Water_<lot id> (Atomic, D54) the pools' tiles, walls and lane lines, the pond's rocks and lily pads, the brook's
--     stepping stones and its culvert into the storm drain (tools/bake/yards/Water; shapes from World/WaterSpots)
--   Small things (flowers, the hose reel, the gnome) collide with nothing; the planters, hedges and birdbaths are solid
--   (a squirrel may climb them; the town's walkers step past: none stands on a walk, a road or a door's path).
-- Needs build/Town.rbxm (lune run tools/bake/main.luau): the houses' front doors and everything standing in the town.
-- Interface: build(roblox) -> (Folder, report { models = { [name]: parts }, total, props = { [kind]: n } });
--   HEDGE_H, HEDGE_PIECE, COLOURS, FLOWERS

local fs = require("@lune/fs")

local Data = require("../../../src/shared/Data")
local Height = require("../../../src/shared/World/Height")
local Yards = require("../../../src/shared/World/Yards")
local TerrainExtensions = require("../../../generated/TerrainExtensions")
local Roads = require("../../../generated/Roads")
local WaterLook = require("../../../src/shared/World/WaterLook")
local Water = require("./Water")

Height.configure(TerrainExtensions :: any)

local Bake = {}

Bake.TOWN = "build/Town.rbxm" -- the town as baked: the front doors, and what stands (props keep clear of it)
Bake.HEDGE_H = 2.2
Bake.HEDGE_PIECE = 8
Bake.SINK = 0.3 -- studs every base sits into the ground (terrain is smoothed between columns)

Bake.COLOURS = table.freeze({
	leaves = { 74, 112, 58 },
	hedge = { 62, 96, 50 },
	hedgeTop = { 76, 112, 58 },
	pot = { 176, 96, 66 },
	shrub = { 66, 104, 54 },
	stone = { 196, 192, 180 },
	water = WaterLook.hex(WaterLook.DAY.color), -- D54: the birdbaths take the water's day colour
	reel = { 54, 116, 64 },
	stand = { 70, 74, 70 },
	coat = { 112, 136, 104 },
	hat = { 170, 90, 66 },
	skin = { 226, 190, 160 },
	beard = { 236, 232, 222 },
})
-- the blooms: deep red, warm yellow, lavender, white, soft pink
Bake.FLOWERS = table.freeze({
	{ 188, 52, 62 },
	{ 232, 196, 72 },
	{ 156, 128, 196 },
	{ 238, 234, 226 },
	{ 226, 142, 168 },
})

type Lib = any

local function rgb(lib: Lib, c: { number }): any
	return lib.Color3.fromRGB(c[1], c[2], c[3])
end

local function part(
	lib: Lib,
	parent: any,
	name: string,
	size: { number },
	cf: any,
	color: { number },
	material: string,
	solid: boolean,
	shape: string?
): any
	local p = lib.Instance.new("Part")
	p.Name = name
	if shape == "Cylinder" then
		p.Shape = lib.Enum.PartType.Cylinder
	elseif shape == "Ball" then
		p.Shape = lib.Enum.PartType.Ball
	end
	p.Size = lib.Vector3.new(size[1], size[2], size[3])
	p.CFrame = cf
	p.Color = rgb(lib, color)
	p.Material = (lib.Enum.Material :: any)[material]
	p.Anchored = true
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.TopSurface = lib.Enum.SurfaceType.Smooth
	p.BottomSurface = lib.Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- an ellipsoid: a Part with a sphere mesh scaled to its size
local function ellipsoid(
	lib: Lib,
	parent: any,
	name: string,
	size: { number },
	cf: any,
	color: { number },
	material: string
): any
	local p = part(lib, parent, name, size, cf, color, material, false)
	local m = lib.Instance.new("SpecialMesh")
	m.MeshType = lib.Enum.MeshType.Sphere
	m.Parent = p
	return p
end

-- an upright cylinder (a Cylinder's axis is its local X: turned a quarter about Z)
local function upright(lib: Lib, at: any, d: number, h: number): (any, { number })
	return at * lib.CFrame.Angles(0, 0, math.pi / 2), { h, d, d }
end

local function ground(x: number, z: number, r: number): number
	-- the lowest of the centre and four points round it: nothing floats on a slope
	local y = Height.at(x, z)
	for _, o in { { r, 0 }, { -r, 0 }, { 0, r }, { 0, -r } } do
		y = math.min(y, Height.at(x + o[1], z + o[2]))
	end
	return y - Bake.SINK
end

local function flowers(lib: Lib, m: any, p: Yards.Prop, n: number)
	local C = Bake.COLOURS
	local g = ground(p.x, p.z, 0.7)
	local base = lib.CFrame.new(p.x, g, p.z) * lib.CFrame.Angles(0, p.yaw, 0)
	ellipsoid(lib, m, `Flowers_{n}_Leaves`, { 1.7, 1.0, 1.5 }, base * lib.CFrame.new(0, 0.55, 0), C.leaves, "Grass")
	local bloom = Bake.FLOWERS[(p.variant % #Bake.FLOWERS) + 1]
	ellipsoid(
		lib,
		m,
		`Flowers_{n}_Bloom`,
		{ 1.3, 0.7, 1.2 },
		base * lib.CFrame.new(0.1, 1.05, -0.05),
		bloom,
		"SmoothPlastic"
	)
end

local function planter(lib: Lib, m: any, p: Yards.Prop, n: number)
	local C = Bake.COLOURS
	local g = ground(p.x, p.z, 0.9)
	local base = lib.CFrame.new(p.x, g, p.z) * lib.CFrame.Angles(0, p.yaw, 0)
	part(lib, m, `Planter_{n}_Pot`, { 1.8, 1.7, 1.8 }, base * lib.CFrame.new(0, 0.85, 0), C.pot, "Slate", true)
	part(
		lib,
		m,
		`Planter_{n}_Shrub`,
		{ 1.9, 1.9, 1.9 },
		base * lib.CFrame.new(0, 2.4, 0),
		C.shrub,
		"Grass",
		false,
		"Ball"
	)
end

local function hedge(lib: Lib, m: any, p: Yards.Prop, n: number): number
	local C = Bake.COLOURS
	local len = p.len or 8
	local pieces = math.max(1, math.ceil(len / Bake.HEDGE_PIECE))
	local piece = len / pieces
	-- the hedge's axis: yaw turns -Z onto it
	local dx, dz = -math.sin(p.yaw), -math.cos(p.yaw)
	local t = Yards.SIZE.hedge * 2
	for k = 1, pieces do
		local c = (k - 0.5) * piece - len / 2
		local x, z = p.x + dx * c, p.z + dz * c
		local g = math.min(
			Height.at(x + dx * piece / 2, z + dz * piece / 2),
			Height.at(x - dx * piece / 2, z - dz * piece / 2),
			Height.at(x, z)
		) - Bake.SINK
		local cf = lib.CFrame.new(x, g + Bake.HEDGE_H / 2, z) * lib.CFrame.Angles(0, p.yaw, 0)
		part(
			lib,
			m,
			`Hedge_{n}_{k}`,
			{ t, Bake.HEDGE_H, piece + 0.05 },
			cf,
			if k % 2 == 0 then C.hedgeTop else C.hedge,
			"Grass",
			true
		)
	end
	return pieces
end

local function birdbath(lib: Lib, m: any, p: Yards.Prop)
	local C = Bake.COLOURS
	local g = ground(p.x, p.z, 0.8)
	local base = lib.CFrame.new(p.x, g, p.z)
	local cf, size = upright(lib, base * lib.CFrame.new(0, 0.25, 0), 1.5, 0.5)
	part(lib, m, "Birdbath_Foot", size, cf, C.stone, "Concrete", true, "Cylinder")
	cf, size = upright(lib, base * lib.CFrame.new(0, 1.5, 0), 0.7, 2.2)
	part(lib, m, "Birdbath_Stem", size, cf, C.stone, "Concrete", true, "Cylinder")
	cf, size = upright(lib, base * lib.CFrame.new(0, 2.8, 0), 2.6, 0.45)
	part(lib, m, "Birdbath_Bowl", size, cf, C.stone, "Concrete", true, "Cylinder")
	cf, size = upright(lib, base * lib.CFrame.new(0, 3.04, 0), 2.1, 0.06)
	part(lib, m, "Birdbath_Water", size, cf, C.water, "Glass", false, "Cylinder")
end

local function hoseReel(lib: Lib, m: any, p: Yards.Prop)
	local C = Bake.COLOURS
	local g = ground(p.x, p.z, 0.8)
	local base = lib.CFrame.new(p.x, g, p.z) * lib.CFrame.Angles(0, p.yaw, 0)
	part(lib, m, "HoseReel_Stand", { 1.3, 1.6, 0.3 }, base * lib.CFrame.new(0, 0.8, 0.45), C.stand, "Metal", false)
	-- the reel's axle runs across the stand (local X), the hose wound round it
	part(
		lib,
		m,
		"HoseReel_Reel",
		{ 0.9, 1.5, 1.5 },
		base * lib.CFrame.new(0, 1.15, -0.1),
		C.reel,
		"SmoothPlastic",
		false,
		"Cylinder"
	)
	-- a loop of hose lying on the grass in front of it
	local cf, size = upright(lib, base * lib.CFrame.new(0.15, 0.36, -0.85), 1.1, 0.12)
	part(lib, m, "HoseReel_Coil", size, cf, C.reel, "SmoothPlastic", false, "Cylinder")
end

local function gnome(lib: Lib, m: any, p: Yards.Prop)
	local C = Bake.COLOURS
	local g = ground(p.x, p.z, 0.5)
	local base = lib.CFrame.new(p.x, g, p.z) * lib.CFrame.Angles(0, p.yaw, 0)
	local cf, size = upright(lib, base * lib.CFrame.new(0, 0.6, 0), 0.9, 1.0)
	part(lib, m, "Gnome_Coat", size, cf, C.coat, "SmoothPlastic", false, "Cylinder")
	ellipsoid(
		lib,
		m,
		"Gnome_Beard",
		{ 0.62, 0.6, 0.36 },
		base * lib.CFrame.new(0, 1.12, -0.3),
		C.beard,
		"SmoothPlastic"
	)
	ellipsoid(lib, m, "Gnome_Head", { 0.6, 0.6, 0.6 }, base * lib.CFrame.new(0, 1.38, -0.05), C.skin, "SmoothPlastic")
	ellipsoid(lib, m, "Gnome_Hat", { 0.62, 1.0, 0.62 }, base * lib.CFrame.new(0, 1.85, 0.02), C.hat, "SmoothPlastic")
end

function Bake.build(lib: Lib): (any, { [string]: any })
	assert(fs.isFile(Bake.TOWN), `yards: {Bake.TOWN} missing (lune run tools/bake/main.luau first)`)
	local town = lib.deserializeModel(fs.readFile(Bake.TOWN))[1]
	local layout = Yards.fromData(Data.default(), Roads :: any, town, Height.at)
	local props = Yards.props(layout)
	local folder = lib.Instance.new("Folder")
	folder.Name = "Yards"
	local models: { [string]: any } = {}
	local counts: { [string]: number } = {}
	local report = { models = {} :: { [string]: number }, total = 0, props = counts }
	local index: { [string]: { [string]: number } } = {}
	for _, p in props do
		local m = models[p.yard]
		if m == nil then
			m = lib.Instance.new("Model")
			m.Name = `Yard_{p.yard}`
			m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Atomic
			m:SetAttribute("Yard", p.yard)
			m.Parent = folder
			models[p.yard] = m
			index[p.yard] = {}
		end
		local seen = index[p.yard]
		seen[p.kind] = (seen[p.kind] or 0) + 1
		local n = seen[p.kind]
		if p.kind == "flowers" then
			flowers(lib, m, p, n)
		elseif p.kind == "planter" then
			planter(lib, m, p, n)
		elseif p.kind == "hedge" then
			hedge(lib, m, p, n)
		elseif p.kind == "birdbath" then
			birdbath(lib, m, p)
		elseif p.kind == "hose" then
			hoseReel(lib, m, p)
		elseif p.kind == "gnome" then
			gnome(lib, m, p)
		end
		counts[p.kind] = (counts[p.kind] or 0) + 1
	end
	for id, m in models do
		local n = 0
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				n += 1
			end
		end
		report.models[`Yard_{id}`] = n
		report.total += n
	end
	-- the pools, the pond and the brook (D54)
	local water = Water.build(lib, folder)
	for name, n in water.models do
		report.models[name] = n
	end
	report.total += water.total
	folder:SetAttribute("Parts", report.total)
	return folder, report
end

return Bake
