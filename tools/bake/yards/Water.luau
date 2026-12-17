--!strict
-- tools/bake/yards/Water: the town's pools, the North Park pond and the old-town brook, as the yards bake draws them
-- (BRIEF_ADDENDUM D54, docs/design/d54_streams_and_water.md §5; shapes from Shared/World/WaterSpots). One Atomic Model
-- "Water_<lot id>" in Workspace.Expansion.Yards per water (attribute Water: its kind). Outside the town bake (the
-- town's water plates are reused, so its part count is unchanged).
--   Pools (the estates' lane pools, the back-yard family pool): a pale tiled Floor under the town's water plate,
--     a white tiled Wall_* on each side (the coping, solid: a squirrel climbs it like a hedge), and dark blue
--     LaneLine_* tiles down the floor (the lane edge). On a slope the pool stands on its walls, a terrace.
--   The pond (terrain water in a dip, WorldGen/WaterTerrain): Rock_* on its edge, LilyPad_* on the water.
--   The brook (the same): StepStone_* across it, Rock_* by its spring, and at its end the Headwall with the Culvert's
--     dark mouth, where the brook runs into storm drain 4 under the lawn grate beside it.
-- Interface: build(lib, folder) -> report { models = { [name]: parts }, total }; COLOURS

local Data = require("../../../src/shared/Data")
local Height = require("../../../src/shared/World/Height")
local WaterSpots = require("../../../src/shared/World/WaterSpots")

local Water = {}

Water.COLOURS = table.freeze({
	poolFloor = { 214, 236, 238 }, -- pale tiles
	poolWall = { 238, 240, 236 }, -- white tiles and coping
	lane = { 34, 70, 142 }, -- dark blue lane tiles
	rock = { 118, 116, 104 },
	rockDark = { 92, 94, 84 },
	lily = { 82, 128, 64 },
	headwall = { 150, 144, 132 },
	culvert = { 28, 30, 30 },
})

type Lib = any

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
	p.Color = lib.Color3.fromRGB(color[1], color[2], color[3])
	p.Material = (lib.Enum.Material :: any)[material]
	p.Anchored = true
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = lib.Enum.SurfaceType.Smooth
	p.BottomSurface = lib.Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function model(lib: Lib, folder: any, id: string, kind: string): any
	local m = lib.Instance.new("Model")
	m.Name = `Water_{id}`
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Atomic
	m:SetAttribute("Water", kind)
	m.Parent = folder
	return m
end

-- the ground's top after the dips (WorldGen/WaterTerrain), else the town's ground
local function groundAt(spot: WaterSpots.Spot?, x: number, z: number): number
	if spot then
		local bed = WaterSpots.carveAt(spot, x, z)
		if bed then
			return bed
		end
	end
	return Height.at(x, z)
end

local function pool(lib: Lib, m: any, p: WaterSpots.Pool)
	local C = Water.COLOURS
	local CF = lib.CFrame
	local c = p.coping
	local bottom = p.ground.lo - 0.5 -- the walls and the floor go into the ground everywhere
	-- the floor (under the water plate), its top at p.floor
	part(
		lib,
		m,
		"Floor",
		{ p.w + 0.4, p.floor - bottom, p.d + 0.4 },
		CF.new(p.cx, (p.floor + bottom) / 2, p.cz),
		C.poolFloor,
		"CeramicTiles",
		false
	)
	-- the walls: the long sides run the whole length, the short ones fit between
	local ow, od = p.w + 2 * c, p.d + 2 * c
	local h = p.rim - bottom
	local y = (p.rim + bottom) / 2
	part(lib, m, "Wall_S", { ow, h, c }, CF.new(p.cx, y, p.cz - p.d / 2 - c / 2), C.poolWall, "CeramicTiles", true)
	part(lib, m, "Wall_N", { ow, h, c }, CF.new(p.cx, y, p.cz + p.d / 2 + c / 2), C.poolWall, "CeramicTiles", true)
	part(lib, m, "Wall_W", { c, h, p.d }, CF.new(p.cx - p.w / 2 - c / 2, y, p.cz), C.poolWall, "CeramicTiles", true)
	part(lib, m, "Wall_E", { c, h, p.d }, CF.new(p.cx + p.w / 2 + c / 2, y, p.cz), C.poolWall, "CeramicTiles", true)
	-- the lane edges: dark tiles down the floor, stopping short of the ends (as a lane's T would)
	local across = if p.long == "x" then p.d else p.w
	local along = (if p.long == "x" then p.w else p.d) - 3
	for i = 1, p.lanes do
		local off = -across / 2 + across * i / (p.lanes + 1)
		local cf = if p.long == "x"
			then CF.new(p.cx, p.floor + 0.01, p.cz + off)
			else CF.new(p.cx + off, p.floor + 0.01, p.cz)
		local size = if p.long == "x" then { along, 0.1, 0.5 } else { 0.5, 0.1, along }
		part(lib, m, `LaneLine_{i}`, size, cf, C.lane, "CeramicTiles", false)
	end
	m:SetAttribute("PoolWater", p.water)
end

local function pond(lib: Lib, m: any, s: WaterSpots.Spot)
	local C = Water.COLOURS
	local CF = lib.CFrame
	local cx, cz, ax, az = s.cx :: number, s.cz :: number, s.ax :: number, s.az :: number
	local water = s.water :: number
	-- rocks on the edge, half in the bank
	for i, a in { 0.35, 1.9, 3.3, 4.9 } do
		local x, z = cx + math.cos(a) * ax * 1.04, cz + math.sin(a) * az * 1.04
		local d = 2.2 + (i % 2) * 0.9
		local g = groundAt(s, x, z)
		part(
			lib,
			m,
			`Rock_{i}`,
			{ d * 1.3, d * 0.7, d },
			CF.new(x, g + d * 0.12, z) * CF.Angles(0, a, 0.12 * i),
			if i % 2 == 0 then C.rockDark else C.rock,
			"Slate",
			false
		)
	end
	-- lily pads on the still water near the shallow west end
	for i, o in { { -0.55, 0.2 }, { -0.62, -0.18 }, { -0.4, -0.35 } } do
		local x, z = cx + o[1] * ax, cz + o[2] * az
		part(
			lib,
			m,
			`LilyPad_{i}`,
			{ 0.08, 2.6 + i * 0.3, 2.6 + i * 0.3 },
			CF.new(x, water + 0.04, z) * CF.Angles(0, 0, math.pi / 2),
			C.lily,
			"Grass",
			false,
			"Cylinder"
		)
	end
	m:SetAttribute("PondWater", water)
end

local function brook(lib: Lib, m: any, s: WaterSpots.Spot)
	local C = Water.COLOURS
	local CF, V3 = lib.CFrame, lib.Vector3
	local pts = s.points :: { { number } }
	local hw = s.halfWidth :: number
	-- stepping stones across the middle of the lawn (between the 4th and 5th points)
	do
		local a, b = pts[4], pts[5]
		local mx, mz, w = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local l = math.sqrt(dx * dx + dz * dz)
		local nx, nz = -dz / l, dx / l -- across the brook
		for i, off in { -2.6, 0, 2.6 } do
			local x, z = mx + nx * off, mz + nz * off
			local bed = groundAt(s, x, z)
			local top = w + 0.25
			part(
				lib,
				m,
				`StepStone_{i}`,
				{ 2.2, top - bed + 0.2, 1.9 },
				CF.new(x, (top + bed - 0.2) / 2, z) * CF.Angles(0, 0.4 * i, 0),
				C.rock,
				"Slate",
				true
			)
		end
	end
	-- rocks at the spring (the brook's head)
	do
		local a, b = pts[1], pts[2]
		local dx, dz = a[1] - b[1], a[2] - b[2]
		local l = math.sqrt(dx * dx + dz * dz)
		for i, side in { -1, 1 } do
			local x = a[1] + dx / l * 3 + (-dz / l) * side * (hw + 0.8)
			local z = a[2] + dz / l * 3 + (dx / l) * side * (hw + 0.8)
			local g = groundAt(s, x, z)
			part(
				lib,
				m,
				`Rock_{i}`,
				{ 2.6, 1.6, 2.1 },
				CF.new(x, g + 0.35, z) * CF.Angles(0, 0.7 * i, 0),
				C.rockDark,
				"Slate",
				false
			)
		end
	end
	-- the headwall at the brook's end, with the culvert's mouth at the water: into storm drain 4 under the grate
	do
		local a, b = pts[#pts - 1], pts[#pts]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local l = math.sqrt(dx * dx + dz * dz)
		local ux, uz = dx / l, dz / l
		local t = 1.2
		local cx, cz = b[1] + ux * (hw + 0.6 + t / 2), b[2] + uz * (hw + 0.6 + t / 2)
		local w = b[3]
		local bottom = w - (s.depth + 0.8)
		local top = Height.at(cx, cz) + 0.7
		local look = CF.lookAt(V3.new(cx, (top + bottom) / 2, cz), V3.new(cx + ux, (top + bottom) / 2, cz + uz))
		part(lib, m, "Headwall", { 2 * hw + 4, top - bottom, t }, look, C.headwall, "Cobblestone", true)
		-- the pipe's mouth: a dark ring proud of the wall's brook face, its axis along the brook
		local mouth = CF.new(cx - ux * (t / 2 + 0.1), w + 0.2, cz - uz * (t / 2 + 0.1))
		part(
			lib,
			m,
			"Culvert",
			{ 0.5, 2.4, 2.4 },
			mouth * CF.Angles(0, math.atan2(-uz, ux), 0),
			C.culvert,
			"Metal",
			false,
			"Cylinder"
		)
		m:SetAttribute("DrainsTo", "P4.STREAM")
	end
	m:SetAttribute("BrookFrom", pts[1][3])
	m:SetAttribute("BrookTo", pts[#pts][3])
end

function Water.build(lib: Lib, folder: any): { models: { [string]: number }, total: number }
	local report = { models = {} :: { [string]: number }, total = 0 }
	local lots = table.clone(Data.default():lots() :: any)
	table.sort(lots, function(a: any, b: any)
		return a.id < b.id
	end)
	for _, lot in lots do
		if WaterSpots.isPool(lot.type) then
			pool(lib, model(lib, folder, lot.id, "pool"), WaterSpots.pool(lot))
		end
	end
	local p = WaterSpots.spot("north_pond")
	if p then
		pond(lib, model(lib, folder, p.id, "pond"), p)
	end
	local b = WaterSpots.spot("outer_stream")
	if b then
		brook(lib, model(lib, folder, b.id, "brook"), b)
	end
	for _, m in folder:GetChildren() do
		if string.sub(m.Name, 1, 6) == "Water_" then
			local n = 0
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") then
					n += 1
				end
			end
			report.models[m.Name] = n
			report.total += n
		end
	end
	return report
end

return Water
