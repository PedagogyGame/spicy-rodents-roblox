--!strict
-- tools/bake/streams/Bake: builds Workspace.Expansion.Streams (BRIEF_ADDENDUM D54, the little streams off the river;
-- docs/design/d54_streams_and_water.md §2, §4) in memory, from Shared/World/Streams (generated/TerrainExtensions.streams:
-- where every stream, pond, culvert, footing and crossing is) and the ground World/Height gives with them.
-- tools/bake/streams.luau writes it to build/Expansion_Streams.rbxm, mapped to Workspace.Expansion.Streams by the
-- default, ci and build project files ($path optional; gitignored like the other bakes). Outside the town bake: the
-- town's 27,000-part budget is untouched. Plain parts and the engine's own particle texture only: no uploads.
-- Contents of the root Folder "Streams" (attributes Parts, PartBudget):
--   EndWall_North     the stone end wall on the river's north footing (WalkWay.END_WALL_UP over the water), its two
--                     sluices (pillars, sill, lintel) and Willow Falls (5.9 st, into Weir Pool) and Leat Falls (3.5 st,
--                     into B's leat) as white water sheets with a foam ring and a little mist
--   EndWall_South     the sluice in the south footing and Mill Falls (2.4 st, into D), short wall either side
--   Culvert_<id>      a stone headwall where the stream goes under the road and where it comes out, each with its
--                     dark pipe mouth and two wing walls
--   Crossing_<id>     a plank footbridge (deck, stringers; posts and hand rails), stepping stones, the marsh's plank walk
--   Stream_<id>_<k>   one stretch of a stream (STRETCH studs): rocks by the water every ROCK_GAP studs or so, reed
--                     clumps, white foam over each riffle (and a water sheet over the taller ones), B's leat walls
--   Pond_<id>         reeds, lily pads, rocks; Sycamore Pond's little dock; ferns round Fern Pond and in Fern Dell
-- Collision: only what is walked on collides (the end walls and their sluices' sills and lintels, the headwalls, the
-- bridges' decks, the stepping stones, the plank walk, the dock, B's leat walls); everything else neither collides nor
-- is queried. Each Model streams in whole (Atomic).
-- Interface: build(roblox) -> (Folder, report { models = { [name]: parts }, total, kinds = { [kind]: n } }); BUDGET;
--   STRETCH; ROCK_GAP; COLOURS

local Height = require("../../../src/shared/World/Height")
local Streams = require("../../../src/shared/World/Streams")
local WalkWay = require("../../../src/shared/World/WalkWay")
local TerrainExtensions = require("../../../generated/TerrainExtensions")

Height.configure(TerrainExtensions :: any)

local Bake = {}

Bake.BUDGET = 960 -- parts (the design's estimate; its cap is 1,200)
Bake.STRETCH = 220 -- studs of stream a Model holds
Bake.ROCK_GAP = 22 -- studs between rocks, give or take JITTER
Bake.JITTER = 6
Bake.REED_GAP = 90 -- studs between reed clumps along a stream
Bake.SINK = 0.3

Bake.COLOURS = table.freeze({
	stone = { 150, 146, 136 },
	stoneDark = { 128, 124, 116 },
	coping = { 196, 190, 176 },
	rock = { 126, 122, 114 },
	mossy = { 104, 112, 86 },
	reed = { 92, 118, 62 },
	reedPale = { 128, 136, 74 },
	reedDark = { 74, 96, 52 },
	reedHead = { 98, 74, 50 },
	lily = { 72, 114, 62 },
	bloom = { 238, 222, 228 },
	fern = { 70, 110, 58 },
	plank = { 134, 102, 72 },
	post = { 98, 74, 54 },
	foam = { 240, 244, 244 },
	sheet = { 214, 232, 236 },
	pipe = { 28, 30, 32 },
})

type Lib = any
type Report = { models: { [string]: number }, total: number, kinds: { [string]: number } }

-- a steady pseudo-random number in [0, 1) from a few numbers (the same bake every time)
local function hash(a: number, b: number, c: number?): number
	local v = math.sin(a * 12.9898 + b * 78.233 + (c or 0) * 37.719) * 43758.5453
	return v - math.floor(v)
end

local function rgb(lib: Lib, c: { number }): any
	return lib.Color3.fromRGB(c[1], c[2], c[3])
end

local function new(lib: Lib, report: Report, model: any, kind: string)
	return function(
		name: string,
		size: { number },
		cf: any,
		color: { number },
		material: string,
		solid: boolean,
		shape: string?,
		transparency: number?
	): any
		local p = lib.Instance.new("Part")
		p.Name = name
		if shape == "Cylinder" then
			p.Shape = lib.Enum.PartType.Cylinder
		elseif shape == "Ball" then
			p.Shape = lib.Enum.PartType.Ball
		end
		p.Size = lib.Vector3.new(math.max(size[1], 0.05), math.max(size[2], 0.05), math.max(size[3], 0.05))
		p.CFrame = cf
		p.Color = rgb(lib, color)
		p.Material = (lib.Enum.Material :: any)[material]
		p.Anchored = true
		p.CanCollide = solid
		p.CanQuery = solid
		p.CanTouch = false
		p.CastShadow = solid
		p.Transparency = transparency or 0
		p.TopSurface = lib.Enum.SurfaceType.Smooth
		p.BottomSurface = lib.Enum.SurfaceType.Smooth
		p.Parent = model
		report.total += 1
		report.models[model.Name] = (report.models[model.Name] or 0) + 1
		report.kinds[kind] = (report.kinds[kind] or 0) + 1
		return p
	end
end

-- an ellipsoid (a sphere mesh scaled to the part): rocks, reed heads
local function rounded(p: any, lib: Lib): any
	local m = lib.Instance.new("SpecialMesh")
	m.MeshType = lib.Enum.MeshType.Sphere
	m.Parent = p
	return p
end

local function mist(lib: Lib, part: any)
	local att = lib.Instance.new("Attachment")
	att.Name = "Mist"
	att.Parent = part
	local pe = lib.Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
	pe.Color = lib.ColorSequence.new(lib.Color3.fromRGB(240, 246, 248))
	pe.Transparency = lib.NumberSequence.new(0.82)
	pe.Size = lib.NumberSequence.new(2.2)
	pe.Lifetime = lib.NumberRange.new(1.2, 2)
	pe.Rate = 3
	pe.Speed = lib.NumberRange.new(0.6, 1.2)
	pe.SpreadAngle = lib.Vector2.new(40, 40)
	pe.Parent = att
end

-- a frame at (x, y, z) whose -Z looks along (dx, dz)
local function along(lib: Lib, x: number, y: number, z: number, dx: number, dz: number): any
	return lib.CFrame.lookAt(lib.Vector3.new(x, y, z), lib.Vector3.new(x + dx, y, z + dz))
end

local function ground(x: number, z: number): number
	return Height.at(x, z)
end

local function model(lib: Lib, folder: any, name: string): any
	local m = lib.Instance.new("Model")
	m.Name = name
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Atomic
	m.Parent = folder
	return m
end

-- A clump of reeds standing at (x, z) on ground or water `y0` (3 stems and a head)
local function reeds(make: any, lib: Lib, x: number, y0: number, z: number, k: number, tag: string)
	local C = Bake.COLOURS
	local colours = { C.reed, C.reedPale, C.reedDark }
	for i = 1, 3 do
		local a = (i + hash(x, z, i)) * 2.1
		local h = 2.6 + 1.8 * hash(z, x, i + k)
		local ox, oz = math.cos(a) * 0.45, math.sin(a) * 0.45
		local cf = lib.CFrame.new(x + ox, y0 + h / 2 - 0.3, z + oz)
			* lib.CFrame.Angles(0.08 * math.sin(a), a, 0.08 * math.cos(a))
		make(`{tag}_Reed{i}`, { 0.22, h, 0.22 }, cf, colours[i], "Grass", false)
	end
end

local function rock(make: any, lib: Lib, x: number, z: number, y: number, k: number, tag: string, mossy: boolean?)
	local C = Bake.COLOURS
	local s = 1.4 + 1.4 * hash(x, z, k)
	local p = make(
		`{tag}_Rock`,
		{ s * 1.3, s * 0.7, s },
		lib.CFrame.new(x, y + s * 0.15, z) * lib.CFrame.Angles(0, hash(z, x, k) * 6.28, 0),
		if mossy then C.mossy else C.rock,
		"Slate",
		false
	)
	rounded(p, lib)
end

-- the end walls, their sluices and falls
local function endWalls(lib: Lib, folder: any, report: Report, L: Streams.Layout)
	local C = Bake.COLOURS
	local top = Height.WATER_Y + WalkWay.END_WALL_UP
	local bed = Height.RIVER.bedY * Height.STUDS_PER_UNIT - 0.5
	-- the sluices: x of each, the water they fall into, and which face (+1: north, -1: south)
	local sluices: { { any } } = {}
	for _, s in L.c.streams do
		if s.from == "river_north" or s.from == "river_south" then
			table.insert(sluices, { s.from, s.points[1].x, s.points[1].water, s.points[1].half })
		end
	end
	for _, p in L.c.ponds do
		if p.id == "weir_pool" then
			table.insert(sluices, { "river_north", p.cx, p.water, 4 })
		end
	end
	for _, w in L.c.walls do
		local north = w.id == "river_north_end"
		local m = model(lib, folder, if north then "EndWall_North" else "EndWall_South")
		local make = new(lib, report, m, "endwall")
		local face = if north then w.z1 else w.z0
		local out = if north then 1 else -1
		local zc = (w.z0 + w.z1) / 2
		local depth = w.z1 - w.z0
		-- the openings along this wall
		local gaps: { { number } } = {}
		for _, sl in sluices do
			if sl[1] == (if north then "river_north" else "river_south") then
				table.insert(gaps, { sl[2], sl[3], sl[4] })
			end
		end
		table.sort(gaps, function(a, b)
			return a[1] < b[1]
		end)
		-- the wall's runs between the openings (the south wall: only near its sluice, the ground is high elsewhere)
		local runs: { { number } } = {}
		local x0 = w.x0
		for _, g in gaps do
			local gw = g[3] + 1
			table.insert(runs, { x0, g[1] - gw - 1.5 })
			x0 = g[1] + gw + 1.5
		end
		table.insert(runs, { x0, w.x1 })
		for i, r in runs do
			local a, b = r[1], r[2]
			if not north then
				-- (south: 24 studs either side of the sluice)
				if i == 1 then
					a = math.max(a, b - 24)
				else
					b = math.min(b, a + 24)
				end
			end
			if b - a > 1 then
				local pieces = math.max(1, math.ceil((b - a) / 70))
				for k = 1, pieces do
					local pa, pb = a + (b - a) * (k - 1) / pieces, a + (b - a) * k / pieces
					local cx = (pa + pb) / 2
					make(
						`Wall{i}_{k}`,
						{ pb - pa + 0.02, top - bed, depth },
						lib.CFrame.new(cx, (top + bed) / 2, zc),
						if k % 2 == 0 then C.stone else C.stoneDark,
						"Cobblestone",
						true
					)
					make(
						`Coping{i}_{k}`,
						{ pb - pa + 0.02, 0.5, depth + 0.8 },
						lib.CFrame.new(cx, top + 0.25, zc + out * 0.4),
						C.coping,
						"Concrete",
						true
					)
				end
			end
		end
		for gi, g in gaps do
			local gx, water, half = g[1], g[2], g[3]
			local gw = half + 1
			-- pillars, the sill the water runs over (at the river's surface), the lintel over the opening
			for _, side in { -1, 1 } do
				make(
					`Sluice{gi}_Pillar{side}`,
					{ 3, top + 1.5 - bed, depth + 1 },
					lib.CFrame.new(gx + side * (gw + 1.5), (top + 1.5 + bed) / 2, zc + out * 0.5),
					C.coping,
					"Concrete",
					true
				)
			end
			make(
				`Sluice{gi}_Sill`,
				{ 2 * gw, Height.WATER_Y - 0.15 - bed, depth },
				lib.CFrame.new(gx, (Height.WATER_Y - 0.15 + bed) / 2, zc),
				C.stoneDark,
				"Cobblestone",
				true
			)
			make(
				`Sluice{gi}_Lintel`,
				{ 2 * gw + 6, 1.2, depth + 1 },
				lib.CFrame.new(gx, top + 1.5 - 0.6, zc + out * 0.5),
				C.coping,
				"Concrete",
				true
			)
			-- the fall: a white sheet down the wall's outer face to the water below, foam at its foot, a little mist
			local drop = Height.WATER_Y - water
			local sheet = make(
				`Sluice{gi}_Fall`,
				{ 2 * gw - 0.4, drop + 0.2, 0.3 },
				lib.CFrame.new(gx, water + drop / 2, face + out * 0.25),
				C.sheet,
				"Glass",
				false,
				nil,
				0.35
			)
			mist(lib, sheet)
			make(
				`Sluice{gi}_Foam`,
				{ 0.12, 2 * gw + 3, 2 * gw + 3 },
				lib.CFrame.new(gx, water + 0.05, face + out * (gw * 0.6 + 0.6)) * lib.CFrame.Angles(0, 0, math.pi / 2),
				C.foam,
				"SmoothPlastic",
				false,
				"Cylinder",
				0.3
			)
		end
	end
end

-- the culverts' headwalls where each stream goes under its road and comes out
local function culverts(lib: Lib, folder: any, report: Report, L: Streams.Layout)
	local C = Bake.COLOURS
	for _, k in L.c.culverts do
		local s: Streams.Stream? = nil
		for _, st in L.c.streams do
			if st.id == k.stream then
				s = st
			end
		end
		if s == nil then
			continue
		end
		local m = model(lib, folder, `Culvert_{k.id}`)
		local make = new(lib, report, m, "culvert")
		-- where the stream crosses the rectangle's edge: a step into it and a step out of it
		local inside = false
		local mouths = 0
		local d = 0
		while d <= s.length do
			local x, z, i = Streams.at(s.points, d)
			local now = x >= k.x0 and x <= k.x1 and z >= k.z0 and z <= k.z1
			if now ~= inside then
				mouths += 1
				local p, q = s.points[i], s.points[i + 1]
				local dx, dz = q.x - p.x, q.z - p.z
				local l = math.sqrt(dx * dx + dz * dz)
				local ux, uz = dx / l, dz / l
				-- (the face looks out of the culvert: downstream at the outlet, upstream at the inlet)
				local fx, fz = if now then -ux else ux, if now then -uz else uz
				local water = p.water
				local bedY = water - s.depth - 0.4
				local topY = math.max(ground(x + fx * 0.5, z + fz * 0.5), ground(x - fx * 2, z - fz * 2)) + 0.3
				local span = 2 * p.half + 5
				local cf = along(lib, x - fx * 0.6, (topY + bedY) / 2, z - fz * 0.6, fx, fz)
				make(`Mouth{mouths}_Headwall`, { span, topY - bedY, 1.2 }, cf, C.stone, "Cobblestone", true)
				-- (the pipe's mouth on the headwall's face, its top under the headwall's)
				local pd = math.max(1.5, math.min(2 * p.half - 1.6, topY - bedY - 0.8))
				make(
					`Mouth{mouths}_Pipe`,
					{ 0.3, pd, pd },
					along(lib, x + fx * 0.05, bedY + 0.3 + pd / 2, z + fz * 0.05, fx, fz)
						* lib.CFrame.Angles(0, math.pi / 2, 0),
					C.pipe,
					"SmoothPlastic",
					false,
					"Cylinder"
				)
				for _, side in { -1, 1 } do
					local wx, wz = x + fx * 2.2 + uz * side * (p.half + 1.2), z + fz * 2.2 - ux * side * (p.half + 1.2)
					make(
						`Mouth{mouths}_Wing{side}`,
						{ 0.9, topY - bedY - 0.4, 4 },
						along(lib, wx, (topY + bedY) / 2 - 0.2, wz, fx, fz) * lib.CFrame.Angles(0, side * 0.35, 0),
						C.stoneDark,
						"Cobblestone",
						false
					)
				end
				inside = now
			end
			d += 0.5
		end
	end
end

-- the crossings: footbridges, stepping stones, the marsh's plank walk
local function crossings(lib: Lib, folder: any, report: Report, L: Streams.Layout)
	local C = Bake.COLOURS
	for _, x in L.c.crossings do
		local m = model(lib, folder, `Crossing_{x.id}`)
		local make = new(lib, report, m, x.kind)
		local dx, dz = x.bx - x.ax, x.bz - x.az
		local len = math.sqrt(dx * dx + dz * dz)
		local ux, uz = dx / len, dz / len
		if x.kind == "stones" then
			-- a stone every STEP over the water (and one on each wet edge), its top the crossing's walking height
			local step = 2.3
			local n = 0
			local t = 0
			while t <= len do
				local px, pz = x.ax + ux * t, x.az + uz * t
				local g, w = Height.streamSample(px, pz)
				if w or Height.streamDeckAt(px, pz) and g < x.ya - 0.2 then
					n += 1
					local top = x.ya
					local bot = g - 0.5
					local wob = (hash(px, pz) - 0.5) * 0.5
					make(
						`Stone{n}`,
						{ top - bot, 1.9 + 0.3 * hash(pz, px), 1.9 + 0.3 * hash(px, pz, 2) },
						lib.CFrame.new(px + uz * wob, (top + bot) / 2, pz - ux * wob)
							* lib.CFrame.Angles(0, 0, math.pi / 2),
						C.stoneDark,
						"Slate",
						true,
						"Cylinder"
					)
				end
				t += step
			end
		else
			-- a deck from end to end at the crossing's heights, stringers under it, posts and hand rails (a bridge)
			local mx, mz = (x.ax + x.bx) / 2, (x.az + x.bz) / 2
			local my = (x.ya + x.yb) / 2
			local pitch = math.atan2(x.yb - x.ya, len)
			local base = along(lib, mx, my, mz, ux, uz) * lib.CFrame.Angles(pitch, 0, 0)
			local w = x.half * 2
			local pieces = if x.kind == "boardwalk" then math.max(1, math.ceil(len / 12)) else 1
			for k = 1, pieces do
				local c = ((k - 0.5) / pieces - 0.5) * len / math.cos(pitch)
				make(
					`Deck{k}`,
					{ w, 0.4, len / math.cos(pitch) / pieces + 0.02 },
					base * lib.CFrame.new(0, -0.2, -c),
					C.plank,
					"WoodPlanks",
					true
				)
			end
			for _, side in { -1, 1 } do
				make(
					`Stringer{side}`,
					{ 0.4, 0.6, len / math.cos(pitch) },
					base * lib.CFrame.new(side * (x.half - 0.4), -0.7, 0),
					C.post,
					"Wood",
					false
				)
			end
			if x.kind == "bridge" then
				for _, side in { -1, 1 } do
					make(
						`Rail{side}`,
						{ 0.25, 0.25, len / math.cos(pitch) - 1 },
						base * lib.CFrame.new(side * (x.half - 0.15), 1.05, 0),
						C.plank,
						"WoodPlanks",
						false
					)
					for _, e in { -1, 1 } do
						make(
							`Post{side}_{e}`,
							{ 0.35, 1.3, 0.35 },
							base * lib.CFrame.new(side * (x.half - 0.15), 0.45, e * (len / math.cos(pitch) / 2 - 0.6)),
							C.post,
							"Wood",
							false
						)
					end
				end
			else
				-- the plank walk's posts into the marsh's mud, every other piece
				for k = 1, pieces, 2 do
					local c = ((k - 0.5) / pieces - 0.5) * len
					local px, pz = mx + ux * c, mz + uz * c
					local py = x.ya + (x.yb - x.ya) * (0.5 + c / len)
					local g = ground(px, pz)
					make(
						`Post{k}`,
						{ 0.5, py - g + 0.6, 0.5 },
						lib.CFrame.new(px, (py + g) / 2 - 0.5, pz),
						C.post,
						"Wood",
						false
					)
				end
			end
		end
	end
end

local function nearCrossing(L: Streams.Layout, x: number, z: number, r: number): boolean
	for _, c in L.c.crossings do
		local dx, dz = c.bx - c.ax, c.bz - c.az
		local ll = dx * dx + dz * dz
		local t = math.clamp(((x - c.ax) * dx + (z - c.az) * dz) / ll, 0, 1)
		if (c.ax + dx * t - x) ^ 2 + (c.az + dz * t - z) ^ 2 < r * r then
			return true
		end
	end
	for _, k in L.c.culverts do
		if x > k.x0 - r and x < k.x1 + r and z > k.z0 - r and z < k.z1 + r then
			return true
		end
	end
	for _, w in L.c.walls do
		if x > w.x0 - r and x < w.x1 + r and z > w.z0 - r and z < w.z1 + r then
			return true
		end
	end
	return false
end

-- along each stream: rocks, reeds, the riffles' foam, B's leat walls
local function streams(lib: Lib, folder: any, report: Report, L: Streams.Layout)
	local C = Bake.COLOURS
	for _, s in L.c.streams do
		local stretches: { any } = {}
		local function stretch(d: number): any
			local k = math.floor(d / Bake.STRETCH) + 1
			local m = stretches[k]
			if m == nil then
				m = model(lib, folder, `Stream_{s.id}_{k}`)
				stretches[k] = m
			end
			return m
		end
		-- rocks and reeds
		local d, n = 4, 0
		local nextReed = Bake.REED_GAP * 0.4
		while d < s.length - 4 do
			n += 1
			local x, z, i = Streams.at(s.points, d)
			local p, q = s.points[i], s.points[i + 1]
			local dx, dz = q.x - p.x, q.z - p.z
			local l = math.sqrt(dx * dx + dz * dz)
			local nx, nz = -dz / l, dx / l
			local side = if n % 2 == 0 then 1 else -1
			local off = p.half + 0.4 + 1.2 * hash(x, z)
			local rx, rz = x + nx * side * off, z + nz * side * off
			if not nearCrossing(L, rx, rz, 7) and Streams.featureAt(L, rx, rz) ~= "pond" then
				local make = new(lib, report, stretch(d), "rock")
				local dell = s.id == "D" and i >= 15 and i <= 18
				rock(make, lib, rx, rz, ground(rx, rz) - Bake.SINK, n, `R{n}`, dell)
			end
			if d >= nextReed then
				nextReed += Bake.REED_GAP * (0.8 + 0.4 * hash(z, x))
				local ex = p.half + 0.6
				local qx, qz = x - nx * side * ex, z - nz * side * ex
				if not nearCrossing(L, qx, qz, 7) and Streams.featureAt(L, qx, qz) ~= "pond" then
					local make = new(lib, report, stretch(d), "reeds")
					reeds(make, lib, qx, ground(qx, qz), qz, n, `Reeds{n}`)
				end
			end
			d += Bake.ROCK_GAP + (hash(d, n) - 0.5) * 2 * Bake.JITTER
		end
		-- the riffles and little falls: a drop in the water at a point (a water sheet over the taller ones)
		local acc = 0
		for i = 2, #s.points do
			local a, b = s.points[i - 1], s.points[i]
			acc += math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
			local drop = a.water - b.water
			if drop >= 0.15 and Streams.featureAt(L, b.x, b.z) == "stream" then
				local make = new(lib, report, stretch(acc), "riffle")
				local dx, dz = b.x - a.x, b.z - a.z
				make(
					`Riffle{i}_Foam`,
					{ 2 * b.half + 0.6, 0.1, 2.4 },
					along(lib, b.x + dx * 0.01, b.water + 0.06, b.z + dz * 0.01, dx, dz),
					C.foam,
					"SmoothPlastic",
					false,
					nil,
					0.3
				)
				if drop >= 0.3 then
					make(
						`Riffle{i}_Sheet`,
						{ 2 * b.half, 0.15, drop / math.sin(0.6) },
						along(lib, b.x, b.water + drop / 2, b.z, dx, dz) * lib.CFrame.Angles(-0.6, 0, 0),
						C.sheet,
						"Glass",
						false,
						nil,
						0.45
					)
				end
			end
		end
		-- B's leat along the quay's foot: low stone walls on both sides over its levee banks
		if s.levee then
			local make = new(lib, report, stretch(0), "leat")
			for i = 1, math.min(2, #s.points - 1) do
				local a, b = s.points[i], s.points[i + 1]
				local dx, dz = b.x - a.x, b.z - a.z
				local l = math.sqrt(dx * dx + dz * dz)
				local nx, nz = -dz / l, dx / l
				local bedY = a.water - s.depth - 0.3
				local topY = a.water + Streams.LEVEE_UP + 0.45
				for _, side in { -1, 1 } do
					local o = a.half + 0.6
					make(
						`Leat{i}_{side}`,
						{ 1.2, topY - bedY, l + 1 },
						along(
							lib,
							(a.x + b.x) / 2 + nx * side * o,
							(topY + bedY) / 2,
							(a.z + b.z) / 2 + nz * side * o,
							dx,
							dz
						),
						C.stone,
						"Cobblestone",
						true
					)
				end
			end
		end
	end
end

-- the ponds and the marsh: reeds, lily pads, rocks; the dock; the ferns
local function ponds(lib: Lib, folder: any, report: Report, L: Streams.Layout)
	local C = Bake.COLOURS
	local plan = {
		weir_pool = { reeds = 10, lilies = 0, rocks = 6, ferns = 0 },
		cedar_marsh = { reeds = 36, lilies = 18, rocks = 0, ferns = 0 },
		sycamore_pond = { reeds = 14, lilies = 12, rocks = 4, ferns = 0 },
		fern_pond = { reeds = 14, lilies = 8, rocks = 8, ferns = 16 },
	}
	for _, p in L.c.ponds do
		local pl = plan[p.id] or { reeds = 8, lilies = 0, rocks = 0, ferns = 0 }
		local m = model(lib, folder, `Pond_{p.id}`)
		local function at(u: number, r: number): (number, number)
			return p.cx + math.cos(u) * p.rx * r, p.cz + math.sin(u) * p.rz * r
		end
		for k = 1, pl.reeds do
			local u = (k + hash(k, p.cx)) / pl.reeds * 2 * math.pi
			-- the marsh is reeds through and through; a pond's ring them
			local r = if p.kind == "marsh" then 0.35 + 0.65 * hash(p.cz, k) else 0.97 + 0.08 * hash(k, p.cz)
			local x, z = at(u, r)
			if not nearCrossing(L, x, z, 4) then
				local g, w = Height.streamSample(x, z)
				reeds(new(lib, report, m, "reeds"), lib, x, if w then math.max(g, w - 0.6) else g, z, k, `Reeds{k}`)
			end
		end
		for k = 1, pl.lilies do
			local u = hash(k, p.cz, 3) * 2 * math.pi
			local x, z = at(u, 0.25 + 0.55 * hash(p.cx, k, 4))
			if not nearCrossing(L, x, z, 4) then
				local make = new(lib, report, m, "lily")
				local s = 1.6 + 1.0 * hash(x, z)
				make(
					`Lily{k}`,
					{ 0.08, s, s },
					lib.CFrame.new(x, p.water + 0.04, z) * lib.CFrame.Angles(0, 0, math.pi / 2),
					C.lily,
					"Grass",
					false,
					"Cylinder"
				)
				if k % 3 == 0 then
					make(
						`Lily{k}_Bloom`,
						{ 0.5, 0.35, 0.5 },
						lib.CFrame.new(x + 0.3, p.water + 0.2, z),
						C.bloom,
						"SmoothPlastic",
						false,
						"Ball"
					)
				end
			end
		end
		for k = 1, pl.rocks do
			local u = (k + 0.5 * hash(p.cx, k)) / pl.rocks * 2 * math.pi
			local x, z = at(u, 1.04 + 0.06 * hash(k, p.cx))
			rock(new(lib, report, m, "rock"), lib, x, z, ground(x, z) - Bake.SINK, k, `R{k}`, p.id == "fern_pond")
		end
		for k = 1, pl.ferns do
			local u = (k + hash(k, p.cz, 7)) / pl.ferns * 2 * math.pi
			local x, z = at(u, 1.15 + 0.15 * hash(p.cz, k, 8))
			local make = new(lib, report, m, "fern")
			local g = ground(x, z)
			for f = 1, 2 do
				make(
					`Fern{k}_{f}`,
					{ 0.15, 1.8, 1.0 },
					lib.CFrame.new(x, g + 0.5, z) * lib.CFrame.Angles(0, f * 1.6 + k, 0.55),
					C.fern,
					"Grass",
					false
				)
			end
		end
		if p.id == "sycamore_pond" then
			-- the little dock on the park side (the pond's south rim): a deck on posts over the water
			local make = new(lib, report, m, "dock")
			local x, z = p.cx + 6, p.cz - p.rz + 6
			local top = math.max(ground(x, p.cz - p.rz - 4), p.water) + 0.6
			make("Dock_Deck", { 5, 0.4, 14 }, lib.CFrame.new(x, top - 0.2, z), C.plank, "WoodPlanks", true)
			for _, o in { { -2.2, 5.5 }, { 2.2, 5.5 }, { -2.2, -1 }, { 2.2, -1 } } do
				local px, pz = x + o[1], z + o[2]
				local g = ground(px, pz)
				make(
					`Dock_Post{o[1]}_{o[2]}`,
					{ 0.5, top - g + 0.5, 0.5 },
					lib.CFrame.new(px, (top + g) / 2 - 0.25, pz),
					C.post,
					"Wood",
					false
				)
			end
		end
	end
end

function Bake.build(lib: Lib): (any, Report)
	local L = Height.streams()
	assert(L ~= nil, "no streams in generated/TerrainExtensions (data/streams.json)")
	local folder = lib.Instance.new("Folder")
	folder.Name = "Streams"
	local report: Report = { models = {}, total = 0, kinds = {} }
	endWalls(lib, folder, report, L)
	culverts(lib, folder, report, L)
	crossings(lib, folder, report, L)
	streams(lib, folder, report, L)
	ponds(lib, folder, report, L)
	folder:SetAttribute("Parts", report.total)
	folder:SetAttribute("PartBudget", Bake.BUDGET)
	return folder, report
end

return Bake
