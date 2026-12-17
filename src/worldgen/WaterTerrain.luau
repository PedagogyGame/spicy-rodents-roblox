--!strict
-- ServerScriptService.Server.WorldGen.WaterTerrain (the write is engine only: Lune cannot write voxels)
-- The town's small terrain waters (BRIEF_ADDENDUM D54, docs/design/d54_streams_and_water.md §5): the North Park pond
-- and the old-town brook were blue glass sheets on the grass; here they become terrain water in a dip. After
-- WorldTerrain and BackdropTerrain (Server/Boot/Game), each spot of World/WaterSpots is read back from the terrain,
-- the columns it changes are rewritten (the ground lowered to WaterSpots.carveAt's top, water up to its surface,
-- the bed Mud under water, a lowered bank keeping its own surface material) and the rest is written back as it was.
-- The fill follows WorldGen/TerrainBake's rule (the drawn surface lands on the height: solid fill to the height
-- less half a voxel; water to its surface with no bias), so the pond's and the brook's edges meet the ground the
-- town bake and the props stand on. The look of the water is the one terrain water look (World/WaterLook).
-- Interface: write(terrain) -> { seconds, spots, columns }; column(bed, water?, y0, ny, ground, bedMaterial, water,
--   air) -> (materials, occupancies) (pure: one column's voxels from y0 up, ny voxels)
-- No side effects on require.

local Import = require("./Import")
local Height = Import.shared("World/Height") :: typeof(require("../shared/World/Height"))
local WaterSpots = Import.shared("World/WaterSpots") :: typeof(require("../shared/World/WaterSpots"))

local WaterTerrain = {}

local RES = 4
local SURFACE_BIAS = RES / 2 -- WorldGen/TerrainBake.SURFACE_BIAS

-- One column's voxels from y0 (a multiple of RES) up: solid `ground` to `bed`, water to `water` (or none), air over.
function WaterTerrain.column(
	bed: number,
	water: number?,
	y0: number,
	ny: number,
	ground: any,
	bedMaterial: any,
	waterMaterial: any,
	air: any
): ({ any }, { number })
	local mats, occs = table.create(ny), table.create(ny)
	local surface = if water and water > bed then bedMaterial else ground
	for j = 1, ny do
		local yb = y0 + (j - 1) * RES
		local occ = (bed - SURFACE_BIAS - yb) / RES
		if occ >= 0.5 then
			mats[j], occs[j] = if occ >= 1.5 then ground else surface, math.min(occ, 1)
		elseif water and water > yb then
			mats[j], occs[j] = waterMaterial, math.min((water - yb) / RES, 1)
		elseif occ > 0 then
			mats[j], occs[j] = surface, occ
		else
			mats[j], occs[j] = air, 0
		end
	end
	return mats, occs
end

function WaterTerrain.write(terrain: Terrain): { [string]: any }
	local t0 = os.clock()
	Height.configure(Import.generated("TerrainExtensions"))
	WaterSpots.reset()
	local stats = { seconds = 0, spots = 0, columns = 0 }
	local water, air, mud = Enum.Material.Water, Enum.Material.Air, Enum.Material.Mud
	for _, s in WaterSpots.spots() do
		local r = s.rect
		local x0, x1 = math.floor(r.minX / RES) * RES, math.ceil(r.maxX / RES) * RES
		local z0, z1 = math.floor(r.minZ / RES) * RES, math.ceil(r.maxZ / RES) * RES
		local lo, hi = math.huge, -math.huge
		for x = x0, x1, RES do
			for z = z0, z1, RES do
				local h = Height.at(x, z)
				lo, hi = math.min(lo, h), math.max(hi, h)
			end
		end
		local y0 = math.floor((lo - s.depth - 3 * RES) / RES) * RES
		local y1 = math.ceil((hi + 2 * RES) / RES) * RES
		local region = Region3.new(Vector3.new(x0, y0, z0), Vector3.new(x1, y1, z1))
		local mats, occs = terrain:ReadVoxels(region, RES)
		local nx, ny, nz = #mats, #mats[1], #mats[1][1]
		for i = 1, nx do
			local x = x0 + (i - 0.5) * RES
			for k = 1, nz do
				local z = z0 + (k - 0.5) * RES
				local bed, top = WaterSpots.carveAt(s, x, z)
				if bed then
					-- the column's own surface material (its highest solid voxel): grass, a yard's patch, a path
					local ground: any = Enum.Material.Grass
					for j = ny, 1, -1 do
						local m = mats[i][j][k]
						if m ~= air and m ~= water and occs[i][j][k] > 0 then
							ground = m
							break
						end
					end
					local cm, co = WaterTerrain.column(bed, top, y0, ny, ground, mud, water, air)
					for j = 1, ny do
						mats[i][j][k] = cm[j]
						occs[i][j][k] = co[j]
					end
					stats.columns += 1
				end
			end
		end
		terrain:WriteVoxels(region, RES, mats, occs)
		stats.spots += 1
	end
	stats.seconds = os.clock() - t0
	return stats
end

return WaterTerrain
