--!strict
-- Lawn probe (owner D56, "the squirrels levelness in the grass"): does the engine's ground ray meet the boot terrain on
-- the lawns and yards where tools/ground/lib/Measure says it is drawn? Writes the boot terrain as Boot/Game does
-- (WorldTerrain with the D52 yards' paint, WaterTerrain's dips, the burrows' humps and carves), then for points on
-- lawns at many heights (so every occupancy of the top voxel), on painted yard columns, on chunks written with
-- WriteVoxelChannels (the D54 streams) and on the humps, casts the client's ray (ClientWorld: colliding parts and
-- terrain, from 1.5 st over the ground) and reads the voxels around the point back (the engine's own occupancy: the
-- topmost solid voxel's centre + 4 x its occupancy, blended from column centre to column centre). Reports, per kind
-- of ground, ray - voxels and ray - World/Height over DrawnGround. A ray that leaves the voxels' surface on painted
-- or channel-written ground is a cause no Lune model can see. What a script cannot read is where the engine DRAWS
-- the terrain: compare the screenshots in Studio (docs: the D56 note in the commit).
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/ground_lawn_probe.luau --version <v> --place ci
local SSS = game:GetService("ServerScriptService")
local RS = game:GetService("ReplicatedStorage")
local server = SSS:FindFirstChild("Server") :: Instance
local worldGen = server:FindFirstChild("WorldGen") :: Instance
local shared = RS:FindFirstChild("Shared") :: Instance
local function req(parent: Instance, ...: string): any
	local at = parent
	for _, n in { ... } do
		at = at:FindFirstChild(n) or error(`missing {n} under {at:GetFullName()}`)
	end
	return (require :: any)(at)
end
local result: { [string]: any } = { suite = "ground_lawn_probe", placeVersion = game.PlaceVersion }
req(worldGen, "WorldTerrain").write(workspace.Terrain)
pcall(function()
	req(worldGen, "WaterTerrain").write(workspace.Terrain)
end)
pcall(function()
	local BurrowService = req(server, "World", "BurrowService")
	BurrowService.dig(workspace.Terrain, req(shared, "World", "BurrowLayout").default())
end)
task.wait(2) -- (terrain colliders are built after the write)
local Height = req(shared, "World", "Height")
local DrawnGround = req(shared, "World", "DrawnGround")
local Yards = req(shared, "World", "Yards")
local Data = req(shared, "Data")
local drawn = DrawnGround.default()

local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Exclude
ray.RespectCanCollide = true

local RES = 4
-- the engine's own surface from its voxels: the column centres about (x, z), blended
local function voxels(x: number, z: number): number?
	local x0 = math.floor((x - RES / 2) / RES) * RES
	local z0 = math.floor((z - RES / 2) / RES) * RES
	local h = Height.at(x, z)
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

local kinds: { [string]: { n: number, sumV: number, maxV: number, sumH: number, maxH: number, miss: number } } = {}
local function sample(kind: string, x: number, z: number)
	local k = kinds[kind]
	if k == nil then
		k = { n = 0, sumV = 0, maxV = 0, sumH = 0, maxH = 0, miss = 0 }
		kinds[kind] = k
	end
	local g = drawn.at(x, z, Height.at(x, z))
	local hit = workspace:Raycast(Vector3.new(x, g + 1.5, z), Vector3.new(0, -12, 0), ray)
	local v = voxels(x, z)
	if hit == nil or v == nil or not hit.Instance:IsA("Terrain") then
		k.miss += 1
		return
	end
	local y = hit.Position.Y
	k.n += 1
	k.sumV += math.abs(y - v)
	k.maxV = math.max(k.maxV, math.abs(y - v))
	k.sumH += math.abs(y - g)
	k.maxH = math.max(k.maxH, math.abs(y - g))
end

local data = Data.default()
local seed = 56
local function rnd(a: number, b: number): number
	seed = (seed * 48271) % 2147483647
	return a + (b - a) * seed / 2147483647
end
-- lawns at many heights: every occupancy of the top voxel comes round
for _, lot in data:lots() do
	if Yards.OPEN[lot.type] and lot.footprint and lot.type ~= "district_ground" then
		for _ = 1, 12 do
			sample("lawn", lot.x + rnd(-0.4, 0.4) * lot.footprint.w, lot.z + rnd(-0.4, 0.4) * lot.footprint.d)
		end
	end
end
local okYards, yards = pcall(function()
	return Yards.fromData(data, req(shared, "Generated", "Roads"))
end)
if okYards then
	for _, y in yards.yards do
		for _ = 1, 30 do
			local x, z = rnd(y.x0, y.x1), rnd(y.z0, y.z1)
			local m = Yards.material(yards, x, z)
			if m then
				sample(`yard {m}`, x, z)
			end
		end
	end
end
for x = -2400, 4200, 23 do
	for z = -1400, 1100, 29 do
		local s = Height.streams and Height.streams()
		if s and Height.natural(x, z) - Height.at(x, z) > 0.2 and Height.streamWater(x, z) == nil then
			sample("stream bank", x, z)
		end
	end
end
local layout = req(shared, "World", "BurrowLayout").default()
if layout then
	for _, b in layout.humpBoxes() do
		for _ = 1, 6 do
			sample("hump", b.cf[1] + rnd(-0.4, 0.4) * b.size[1], b.cf[3] + rnd(-0.4, 0.4) * b.size[3])
		end
	end
end

local out = {}
local failures = {}
for kind, k in kinds do
	out[kind] = {
		n = k.n,
		miss = k.miss,
		rayMinusVoxelsMean = if k.n > 0 then k.sumV / k.n else nil,
		rayMinusVoxelsMax = k.maxV,
		rayMinusDrawnGroundMean = if k.n > 0 then k.sumH / k.n else nil,
		rayMinusDrawnGroundMax = k.maxH,
	}
	if k.n > 0 and k.sumV / k.n > 0.05 then
		table.insert(failures, `{kind}: the ray is {k.sumV / k.n} st from the voxels' surface on average`)
	end
end
result.kinds = out
result.failures = failures
result.ok = #failures == 0
return result
