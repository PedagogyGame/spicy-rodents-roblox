--!strict
-- ServerScriptService.Server.WorldGen.BackdropTerrain (engine only: Lune cannot write voxels)
-- The boot terrain beyond the town (BUILD_PLAN W6 #1, worldgen_districts_art §14.4, brief v2 §3 Backdrop): after
-- WorldGen/WorldTerrain, writes World/Backdrop's terrain rectangles with WorldGen/TerrainBake:
--   * the band BAND st beyond the world clamp on the south and both sides, continuous with World/Height at the
--     clamp edge and settling onto the backdrop's land mesh (Workspace.Backdrop.Land, which carries on beyond);
--   * the north strip from NORTH_FROM_Z: the long beach running down to the waterline, rocky where the coast
--     cuts the ridge's end, and the sandy sea floor under Terrain water out to WATER_TO_Z (beyond the shallows
--     the Persistent ocean plane of Workspace.Backdrop lies just under the water surface and carries on to the
--     horizon); D54: Willow Mouth's last reach and its sandy mouth cut into the beach (World/WaterColumns.stripWater,
--     shallow water: TerrainBake's shoreAt).
-- Also sets the water look: the day values of World/WaterLook (D54: colour #2f6667, transparency 0.45, reflectance
-- 0.45, wave size 0.08, wave speed 9; each client blends toward the night look by the clock hour, Client/World/
-- WaterView) and the Rock colour. D54 wet sand: the beach's sand within WET_SAND of the sea's surface (from just
-- under the water to a little above it) is painted Sandstone in the wet sand colour (WET_SAND_COLOR), a darker band
-- at the waterline that shows through the shallows. Called by Server/Boot/Game right after WorldTerrain.write.
-- Interface: write(terrain, opts?) -> { seconds, voxels, columns, rects }; WATER; ROCK_COLOR; WET_SAND;
--   WET_SAND_COLOR; isWetSand(h) -> boolean (pure)
-- No side effects on require.

local Import = require("./Import")
local TerrainBake = require("./TerrainBake")
local Height = Import.shared("World/Height") :: typeof(require("../shared/World/Height"))
local Backdrop = Import.shared("World/Backdrop") :: typeof(require("../shared/World/Backdrop"))
local WaterLook = Import.shared("World/WaterLook") :: typeof(require("../shared/World/WaterLook"))
local Streams = Import.shared("World/Streams") :: typeof(require("../shared/World/Streams"))
local WaterColumns = Import.shared("World/WaterColumns") :: typeof(require("../shared/World/WaterColumns"))

local BackdropTerrain = {}

BackdropTerrain.WATER = WaterLook.DAY
BackdropTerrain.ROCK_COLOR = "8c877c"
-- the wet band of the beach: sand from `below` under the sea's surface to `above` over it (studs)
BackdropTerrain.WET_SAND = table.freeze({ below = 2.5, above = 0.9 })
BackdropTerrain.WET_SAND_COLOR = "a8976f" -- the dry sand is #d8c9a3 (WorldTerrain)

function BackdropTerrain.isWetSand(h: number): boolean
	local sea = Backdrop.SEA_Y
	return h >= sea - BackdropTerrain.WET_SAND.below and h <= sea + BackdropTerrain.WET_SAND.above
end

function BackdropTerrain.write(terrain: Terrain, opts: { chunk: number? }?): { [string]: any }
	local o: { chunk: number? } = opts or {}
	local t0 = os.clock()
	Height.configure(Import.generated("TerrainExtensions"))
	Backdrop.reset()
	local w = BackdropTerrain.WATER
	pcall(function()
		terrain.WaterColor = Color3.fromHex(w.color)
		terrain.WaterReflectance = w.reflectance
		terrain.WaterTransparency = w.transparency
		terrain.WaterWaveSize = w.waveSize
		terrain.WaterWaveSpeed = w.waveSpeed
		terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromHex(BackdropTerrain.ROCK_COLOR))
		terrain:SetMaterialColor(Enum.Material.Sandstone, Color3.fromHex(BackdropTerrain.WET_SAND_COLOR))
	end)
	local materials: { [string]: Enum.Material } = {
		Sand = Enum.Material.Sand,
		Grass = Enum.Material.Grass,
		Rock = Enum.Material.Rock,
		Pebble = Enum.Material.Pebble,
		Mud = Enum.Material.Mud,
	}
	-- TerrainBake asks for a column's height and then its material: one sample serves both
	local lx, lz, lland, lt, ld = math.huge, math.huge, 0, 0, 0
	local lw, lkind = nil :: number?, nil :: string?
	local function heightAt(x: number, z: number): number
		local h, land, t, d = Backdrop.sample(x, z)
		lx, lz, lland, lt, ld = x, z, land, t, d
		lw, lkind = WaterColumns.stripWater(x, z, h)
		return h
	end
	local streams = Height.streams()
	local function materialAt(x: number, z: number, h: number): Enum.Material
		if x ~= lx or z ~= lz then
			heightAt(x, z)
		end
		local wet = if streams then Streams.materialAt(streams, x, z, h, if lkind == "stream" then lw else nil) else nil
		if wet and materials[wet] then
			return materials[wet]
		end
		local m = Backdrop.materialFor(x, z, h, lland, lt, ld)
		if m == "Sand" and BackdropTerrain.isWetSand(h) then
			return Enum.Material.Sandstone
		end
		return materials[m] or Enum.Material.Grass
	end
	local sea = Backdrop.SEA_Y
	local function waterTopAt(x: number, z: number): number?
		if x ~= lx or z ~= lz then
			heightAt(x, z)
		end
		-- (the sea everywhere in the strip, as before; a stream's water where it stands higher)
		return if lw and lw > sea then lw else sea
	end
	local function shoreAt(x: number, z: number): boolean
		if x ~= lx or z ~= lz then
			heightAt(x, z)
		end
		return lkind == "stream" -- (a stream's mouth; the sea's own shallows are written as they always were)
	end
	local stats = { seconds = 0, voxels = 0, columns = 0, rects = 0, maxTopY = -math.huge }
	for _, r in Backdrop.terrainRects() do
		local st = TerrainBake.write(terrain, {
			rect = { minX = r.minX, maxX = r.maxX, minZ = r.minZ, maxZ = r.maxZ },
			heightAt = heightAt,
			waterTopAt = if r.water then waterTopAt else nil,
			shoreAt = if r.water then shoreAt else nil,
			materialAt = materialAt,
			chunk = o.chunk,
		})
		stats.voxels += st.voxels
		stats.columns += st.columns
		stats.rects += 1
		stats.maxTopY = math.max(stats.maxTopY, st.maxTopY)
	end
	stats.seconds = os.clock() - t0
	return stats
end

return BackdropTerrain
