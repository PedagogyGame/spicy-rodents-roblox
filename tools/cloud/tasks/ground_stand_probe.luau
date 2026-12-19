--!strict
-- Standing probe (owner D56, "the squirrels levelness in the grass"), in the real engine: where does the PLAYER's
-- squirrel stand on a lawn, a painted yard and a park, against what the engine holds there? Writes the boot terrain as
-- Boot/Game does (WorldTerrain with the D52 yards' paint, BackdropTerrain, WaterTerrain, the burrows' humps), then at
-- each spot reports:
--   * the terrain-only ray (Include Terrain) and its material and normal;
--   * the surface the voxels read back say (ReadVoxels: topmost solid voxel centre + 4 x occupancy, blended between
--     column centres) and the raw column from ReadVoxelChannels (SolidOccupancy, SolidMaterial, LiquidOccupancy);
--   * World/Height and DrawnGround;
--   * the client's own ground (Client/World/ClientWorld.get().groundAt: the colliding ray plus the town's plates);
--   * every part in a 1.5 x 4 x 1.5 box about the ground there (plates, decals, props), colliding or not;
--   * the real motor and drawn pose: Movement/SquirrelMotor stepped on ClientWorld at 60 fps (a run in, then 2 s of
--     no input), SquirrelVisual.frame each frame as Controllers/Squirrel calls it; the drawn feet point
--     (visual.y + visual.rise) and the four drawn paws (GroundPose.drawnPaws) against the terrain-only ray under each.
-- Also reads the terrain's own settings the engine applies (Decoration, GrassLength, MaterialService) and, for
-- reference, the same numbers on pavement (road centres, sidewalks).
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/ground_stand_probe.luau --version <v> --place ci
local SSS = game:GetService("ServerScriptService")
local RS = game:GetService("ReplicatedStorage")
local SP = game:GetService("StarterPlayer")
local server = SSS:FindFirstChild("Server") :: Instance
local worldGen = server:FindFirstChild("WorldGen") :: Instance
local shared = RS:FindFirstChild("Shared") :: Instance
local client = (SP:FindFirstChild("StarterPlayerScripts") :: Instance):FindFirstChild("Client") :: Instance
local function req(parent: Instance, ...: string): any
	local at = parent
	for _, n in { ... } do
		at = at:FindFirstChild(n) or error(`missing {n} under {at:GetFullName()}`)
	end
	return (require :: any)(at)
end
local result: { [string]: any } = { suite = "ground_stand_probe", placeVersion = game.PlaceVersion }
local notes: { string } = {}

-- the engine's terrain settings, as this server sees them
do
	local env: { [string]: any } = {}
	local t = workspace.Terrain
	for _, prop in { "Decoration", "GrassLength", "WaterWaveSize", "WaterTransparency" } do
		local ok, v = pcall(function()
			return (t :: any)[prop]
		end)
		env[prop] = if ok then tostring(v) else `unreadable: {v}`
	end
	local ms = game:GetService("MaterialService")
	local ok2, v2 = pcall(function()
		return (ms :: any).Use2022Materials
	end)
	env.Use2022Materials = if ok2 then tostring(v2) else `unreadable: {v2}`
	local variants = {}
	for _, d in ms:GetDescendants() do
		if d:IsA("MaterialVariant") then
			table.insert(variants, `{d.Name} base={d.BaseMaterial.Name}`)
		end
	end
	env.materialVariants = variants
	for _, m in { "Grass", "LeafyGrass", "Ground", "Mud" } do
		local okc, c = pcall(function()
			return t:GetMaterialColor((Enum.Material :: any)[m]):ToHex()
		end)
		env[`colour{m}`] = if okc then c else nil
	end
	result.terrainSettingsBeforeBoot = env
end

local t0 = os.clock()
req(worldGen, "WorldTerrain").write(workspace.Terrain)
pcall(function()
	req(worldGen, "WorldTerrain").colour(workspace.Terrain)
end)
local okB, errB = pcall(function()
	req(worldGen, "BackdropTerrain").write(workspace.Terrain)
end)
if not okB then
	table.insert(notes, `backdrop terrain: {errB}`)
end
local okW, errW = pcall(function()
	req(worldGen, "WaterTerrain").write(workspace.Terrain)
end)
if not okW then
	table.insert(notes, `water terrain: {errW}`)
end
local okH, errH = pcall(function()
	local BurrowService = req(server, "World", "BurrowService")
	BurrowService.dig(workspace.Terrain, req(shared, "World", "BurrowLayout").default())
end)
if not okH then
	table.insert(notes, `burrows: {errH}`)
end
local editor = workspace:FindFirstChild("EditorGround")
if editor then
	editor:Destroy()
end
task.wait(2)
result.terrainWriteSeconds = os.clock() - t0

local Height = req(shared, "World", "Height")
local okExt, ext = pcall(function()
	return req(shared, "Data").default():module("TerrainExtensions")
end)
if okExt and type(ext) == "table" and (ext :: any).worldClampU then
	Height.configure(ext)
end
local DrawnGround = req(shared, "World", "DrawnGround")
local Yards = req(shared, "World", "Yards")
local Data = req(shared, "Data")
local SquirrelMotor = req(shared, "Movement", "SquirrelMotor")
local SquirrelVisual = req(shared, "Movement", "SquirrelVisual")
local GroundPose = req(shared, "Movement", "GroundPose")
local RailWorld = req(shared, "Movement", "RailWorld")
local ClientWorld = req(client, "World", "ClientWorld")
local drawn = DrawnGround.default()
local world = ClientWorld.get()
local empty = RailWorld.empty()
local motorWorld = {
	registry = empty.registry,
	index = empty.index,
	graph = empty.graph,
	trampolines = empty.trampolines,
	groundAt = world.groundAt,
	blocked = world.blocked,
	blockedCore = world.blockedCore,
	blockedHalf = world.blockedHalf,
	wallsFrom = world.wallsFrom,
	clamp = world.clamp,
}

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }
terrainOnly.IgnoreWater = true
local function terrainRay(x: number, z: number, from: number): (number?, string?, number?)
	local hit = workspace:Raycast(Vector3.new(x, from, z), Vector3.new(0, -60, 0), terrainOnly)
	if hit == nil then
		return nil, nil, nil
	end
	return hit.Position.Y, hit.Material.Name, hit.Normal.Y
end

local RES = 4
local function voxels(x: number, z: number, h: number): number?
	local x0 = math.floor((x - RES / 2) / RES) * RES
	local z0 = math.floor((z - RES / 2) / RES) * RES
	local y0 = math.floor((h - 24) / RES) * RES
	local region = Region3.new(Vector3.new(x0, y0, z0), Vector3.new(x0 + 2 * RES, y0 + 48, z0 + 2 * RES))
	local mats, occs = workspace.Terrain:ReadVoxels(region, RES)
	local cols = {}
	for i = 1, 2 do
		for k = 1, 2 do
			local top: number? = nil
			for j = #occs[i], 1, -1 do
				local m = mats[i][j][k]
				if m ~= Enum.Material.Air and m ~= Enum.Material.Water and occs[i][j][k] > 0 then
					top = y0 + (j - 1) * RES + RES / 2 + RES * occs[i][j][k]
					break
				end
			end
			if top == nil then
				return nil
			end
			cols[(i - 1) * 2 + k] = top
		end
	end
	local tx, tz = (x - (x0 + RES / 2)) / RES, (z - (z0 + RES / 2)) / RES
	return (cols[1] * (1 - tx) + cols[3] * tx) * (1 - tz) + (cols[2] * (1 - tx) + cols[4] * tx) * tz
end

-- the column holding (x, z) from the channels: voxels from 2 below to 1 above the surface voxel
local function column(x: number, z: number, h: number): { string }
	local cx = math.floor(x / RES) * RES
	local cz = math.floor(z / RES) * RES
	local y0 = math.floor(h / RES) * RES - 2 * RES
	local out = {}
	local ok, ch = pcall(function()
		return workspace.Terrain:ReadVoxelChannels(
			Region3.new(Vector3.new(cx, y0, cz), Vector3.new(cx + RES, y0 + 4 * RES, cz + RES)),
			RES,
			{ "SolidMaterial", "SolidOccupancy", "LiquidOccupancy" }
		)
	end)
	if not ok then
		table.insert(out, `ReadVoxelChannels failed: {ch}`)
		return out
	end
	local sm, so, lo = (ch :: any).SolidMaterial, (ch :: any).SolidOccupancy, (ch :: any).LiquidOccupancy
	if sm == nil or so == nil or lo == nil or so[1] == nil then
		local keys = {}
		for key in ch :: any do
			table.insert(keys, tostring(key))
		end
		table.insert(out, `ReadVoxelChannels keys: {table.concat(keys, ",")}`)
		return out
	end
	for j = 1, #so[1] do
		table.insert(
			out,
			string.format(
				"y%d..%d %s %.3f liq %.3f",
				y0 + (j - 1) * RES,
				y0 + j * RES,
				sm[1][j][1].Name,
				so[1][j][1],
				lo[1][j][1]
			)
		)
	end
	return out
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = {}
overlap.RespectCanCollide = false
local function partsAt(x: number, z: number, g: number): { string }
	local out = {}
	for _, p in workspace:GetPartBoundsInBox(CFrame.new(x, g + 0.75, z), Vector3.new(1.5, 3.5, 1.5), overlap) do
		local top = p.Position.Y + p.Size.Y / 2 -- (axis-aligned parts; enough for plates and props)
		table.insert(
			out,
			string.format(
				"%s [%s %s] top %.2f (%+.2f) size %.2f,%.2f,%.2f T%.2f cc %s cq %s",
				p:GetFullName(),
				p.ClassName,
				p.Material.Name,
				top,
				top - g,
				p.Size.X,
				p.Size.Y,
				p.Size.Z,
				p.Transparency,
				tostring(p.CanCollide),
				tostring(p.CanQuery)
			)
		)
		if #out >= 6 then
			break
		end
	end
	return out
end

local DT = 1 / 60
-- the player's squirrel at (x, z): placed 4 studs back along `yaw`, runs in for 0.6 s, then no input for 2 s
local function stand(x: number, z: number, yaw: number): { [string]: any }
	local sx, sz = x - math.sin(yaw) * 3, z - math.cos(yaw) * 3
	local g0 = world.groundAt(sx, sz, Height.at(sx, sz) + 1)
	local state = SquirrelMotor.new(sx, g0, sz)
	state.yaw = yaw
	local visual = SquirrelVisual.new()
	local run = SquirrelMotor.idleInput(yaw + math.pi)
	run.fw = 1
	local idle = SquirrelMotor.idleInput(yaw + math.pi)
	for i = 1, 156 do
		local input = if i <= 36 then run else idle
		SquirrelMotor.step(state, input, DT, motorWorld :: any)
		SquirrelVisual.frame(visual, state, motorWorld :: any, DT, world.groundAt)
	end
	local feet = visual.y + visual.rise
	local paws = GroundPose.drawnPaws(visual.x, feet, visual.z, state.yaw, visual.tilt, visual.roll)
	local worst, worstOver = 0, 0
	local pawGap = {}
	for _, p in paws do
		local gy = terrainRay(p[1], p[3], p[2] + 1.5)
		if gy then
			local d = p[2] - gy -- + above the terrain, - into it
			table.insert(pawGap, math.floor(d * 1000 + 0.5) / 1000)
			worst = math.min(worst, d)
			worstOver = math.max(worstOver, d)
		end
	end
	local ty = terrainRay(visual.x, visual.z, feet + 1.5)
	return {
		grounded = state.grounded,
		motorY = state.y,
		at = { visual.x, visual.z },
		visualY = visual.y,
		rise = visual.rise,
		tilt = visual.tilt,
		roll = visual.roll,
		feet = feet,
		feetMinusTerrainRay = if ty then feet - ty else nil,
		pawMinusTerrain = pawGap,
		worstPawInto = worst,
		worstPawOver = worstOver,
	}
end

local function r3(v: number?): number?
	return if v then math.floor(v * 1000 + 0.5) / 1000 else nil
end

local spots: { { [string]: any } } = {}
local stats: { [string]: { [string]: any } } = {}
local function add(kind: string, s: { [string]: any })
	local k = stats[kind]
	if k == nil then
		k = { n = 0, miss = 0, rayVox = 0, rayH = 0, rayDrawn = 0, clientRay = 0, feet = 0, feetMax = 0, pawInto = 0 }
		stats[kind] = k
	end
	if s.miss then
		k.miss += 1
		return
	end
	k.n += 1
	k.rayVox = math.max(k.rayVox, math.abs(s.terrainRay - (s.voxels or s.terrainRay)))
	k.rayH = math.max(k.rayH, math.abs(s.terrainRay - s.height))
	k.rayDrawn = math.max(k.rayDrawn, math.abs(s.terrainRay - s.drawnGround))
	k.clientRay = math.max(k.clientRay, math.abs(s.clientGround - s.terrainRay))
	k.feet += s.stand.feetMinusTerrainRay or 0
	k.feetMax = math.max(k.feetMax, math.abs(s.stand.feetMinusTerrainRay or 0))
	k.pawInto = math.min(k.pawInto, s.stand.worstPawInto)
end

local seed = 5656
local function rnd(a: number, b: number): number
	seed = (seed * 48271) % 2147483647
	return a + (b - a) * seed / 2147483647
end

local function probe(kind: string, label: string, x: number, z: number, detail: boolean)
	local h = Height.at(x, z)
	local d = drawn.at(x, z, h)
	local ty, tmat, tny = terrainRay(x, z, d + 6)
	local s: { [string]: any } = { kind = kind, label = label, x = r3(x), z = r3(z) }
	if ty == nil then
		s.miss = true
		add(kind, s)
		return
	end
	s.height = h
	s.drawnGround = d
	s.terrainRay = ty
	s.terrainMaterial = tmat
	s.normalY = tny
	s.voxels = voxels(x, z, ty)
	s.clientGround = world.groundAt(x, z, ty + 0.5)
	s.stand = stand(x, z, rnd(0, 2 * math.pi))
	add(kind, s)
	if detail then
		table.insert(spots, {
			kind = kind,
			label = label,
			x = r3(x),
			z = r3(z),
			height = r3(h),
			drawnGround = r3(d),
			terrainRay = r3(ty),
			material = tmat,
			normalY = r3(tny),
			voxels = r3(s.voxels),
			clientGround = r3(s.clientGround),
			column = column(x, z, ty),
			parts = partsAt(x, z, ty),
			feet = r3(s.stand.feet),
			feetMinusTerrainRay = r3(s.stand.feetMinusTerrainRay),
			rise = r3(s.stand.rise),
			tilt = r3(s.stand.tilt),
			roll = r3(s.stand.roll),
			pawMinusTerrain = s.stand.pawMinusTerrain,
			grounded = s.stand.grounded,
		})
	end
end

local data = Data.default()
local lotCount: { [string]: number } = {}
for _, lot in data:lots() do
	if Yards.OPEN[lot.type] and lot.footprint then
		local n = lotCount[lot.type] or 0
		lotCount[lot.type] = n + 1
		local per = if lot.type == "district_ground" then 2 else 6
		for i = 1, per do
			probe(
				lot.type,
				`{lot.id or "?"}`,
				lot.x + rnd(-0.4, 0.4) * lot.footprint.w,
				lot.z + rnd(-0.4, 0.4) * lot.footprint.d,
				i == 1 and n < 4
			)
		end
	end
end
local okYards, layout = pcall(function()
	return req(worldGen, "WorldTerrain").yards(workspace:FindFirstChild("Town"))
end)
if okYards and layout then
	local shown: { [string]: number } = {}
	for _, y in Yards.yards(layout) do
		for _ = 1, 12 do
			local x, z = rnd(y.x0, y.x1), rnd(y.z0, y.z1)
			local m = Yards.material(layout, x, z)
			if m then
				local n = shown[m] or 0
				shown[m] = n + 1
				probe(`yard {m}`, y.id, x, z, n < 4)
			end
		end
	end
else
	table.insert(notes, `yards layout: {layout}`)
end
-- pavement for reference: the roads' centre lines and a sidewalk's width off them
local okRoads, roads = pcall(function()
	return req(shared, "Generated", "Roads")
end)
if okRoads and type(roads) == "table" then
	local n = 0
	for _, r in roads :: any do
		if type(r) == "table" and r.coord and r.start and r["end"] and n < 40 then
			n += 1
			local a = rnd(r.start, r["end"])
			-- the centre line, and the sidewalk at the edge of the road's width
			local off = if n % 2 == 0 then 0 else (r.width or 0) / 2 - 2.5
			local x, z = if r.axis == "z" then r.coord + off else a, if r.axis == "z" then a else r.coord + off
			probe(if off == 0 then "road centre" else "road edge", tostring(r.id or n), x, z, n <= 4)
		end
	end
	if n == 0 then
		table.insert(notes, "roads: no records with coord/from/to")
	end
end

local out = {}
for kind, k in stats do
	out[kind] = {
		n = k.n,
		miss = k.miss,
		maxAbsRayMinusVoxels = r3(k.rayVox),
		maxAbsRayMinusHeight = r3(k.rayH),
		maxAbsRayMinusDrawnGround = r3(k.rayDrawn),
		maxAbsClientGroundMinusTerrainRay = r3(k.clientRay),
		meanDrawnFeetMinusTerrainRay = if k.n > 0 then r3(k.feet / k.n) else nil,
		maxAbsDrawnFeetMinusTerrainRay = r3(k.feetMax),
		worstPawIntoTerrain = r3(k.pawInto),
	}
end
result.kinds = out
result.spots = spots
result.lotCount = lotCount
result.notes = notes
local env2: { [string]: any } = {}
for _, prop in { "Decoration", "GrassLength" } do
	local ok, v = pcall(function()
		return (workspace.Terrain :: any)[prop]
	end)
	env2[prop] = if ok then tostring(v) else `unreadable: {v}`
end
result.terrainSettingsAfterBoot = env2
result.ok = true
return result
