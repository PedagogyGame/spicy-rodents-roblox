--!strict
-- ReplicatedStorage.Shared.World.WaterColumns
-- The boot terrain's columns as the server writes them (WorldGen/WorldTerrain, then WorldGen/BackdropTerrain over the
-- north strip), as numbers: the ground and the water's surface over it, for the writers themselves and for the specs
-- that hold the water to its banks (D54: no water face standing over lower ground at the river's ends or along a
-- stream). Needs World/Height configured with Generated.TerrainExtensions (and its streams).
--   * the river (World/Height.insideRiverWater): Height.WATER_Y over the river bed;
--   * a stream or pond (World/Streams through Height.streamSample): its water where it stands over the ground;
--   * the north strip from Backdrop.NORTH_FROM_Z: the coast (World/Backdrop.sample) under the sea's Backdrop.SEA_Y,
--     a stream's mouth cut into it, its water where higher.
-- Interface: at(x, z) -> (ground, water?, kind?) (kind: "river" | "stream" | "sea"); RES (the column pitch);
--   centre(v) -> the column centre nearest v; streamWaterTop(x, z) -> number? (what WorldTerrain's waterTopAt adds)
-- Pure; studs. No side effects on require.

local Height = require("./Height")
local Backdrop = require("./Backdrop")

local WaterColumns = {}

WaterColumns.RES = 4

function WaterColumns.centre(v: number): number
	return math.floor(v / WaterColumns.RES) * WaterColumns.RES + WaterColumns.RES / 2
end

-- the water WorldTerrain writes at (x, z): the river's, else a stream's or pond's (nil: dry)
function WaterColumns.townWater(x: number, z: number): (number?, string?)
	if Height.insideRiverWater(x, z) then
		return Height.WATER_Y, "river"
	end
	local w = Height.streamWater(x, z)
	if w then
		return w, "stream"
	end
	return nil, nil
end

local function northStrip(x: number, z: number): boolean
	if z < Backdrop.NORTH_FROM_Z then
		return false
	end
	local c = Backdrop.clamp()
	return x >= c.minX - Backdrop.BAND and x <= c.maxX + Backdrop.BAND and z <= Backdrop.WATER_TO_Z
end

-- the water BackdropTerrain writes in the north strip at (x, z) over its ground `h`: the sea, or a stream's mouth
-- where its water stands higher
function WaterColumns.stripWater(x: number, z: number, h: number): (number?, string?)
	local _, sw = Height.streamCut(x, z, h)
	local sea = Backdrop.SEA_Y
	if sw and sw > sea and sw > h then
		return sw, "stream"
	end
	if h < sea then
		return sea, "sea"
	end
	return nil, nil
end

function WaterColumns.at(x: number, z: number): (number, number?, string?)
	if northStrip(x, z) then
		local h = Backdrop.sample(x, z)
		local w, kind = WaterColumns.stripWater(x, z, h)
		return h, w, kind
	end
	local h = Height.at(x, z)
	local w, kind = WaterColumns.townWater(x, z)
	if w and w <= h then
		return h, nil, nil
	end
	return h, w, kind
end

return WaterColumns
