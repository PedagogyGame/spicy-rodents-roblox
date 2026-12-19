--!strict
-- tools/ground/lib/IdlePlaces: where to stand a pausing squirrel for tools/ground/idle.luau and its spec: lawns and the
-- yards' painted ground (tools/ground/lib/Measure's samples), the grass under the town's wires and under boughs that
-- come down within 2.5 studs of it, the grass beside fences (0.4 to 1.5 studs off the line), the grass at a kerb (just
-- off a sidewalk's edge), and pavement. Each point has a heading. Pure Lune.

local Height = require("@shared/World/Height")
local Data = require("@shared/Data")
local Town = require("@shared/World/Town")
local Measure = require("./Measure")

local IdlePlaces = {}

IdlePlaces.CATEGORIES =
	{ "lawn", "yard paint", "under wire", "under bough", "by fence", "kerb grass", "pavement" } :: { string }

export type Place = { x: number, z: number, yaw: number }

-- the ground a body stands on (the drawn terrain, the pavement's parts where they are)
function IdlePlaces.groundAt(
	w: Measure.World,
	pave: ((x: number, z: number) -> number?)?
): (x: number, z: number, refY: number) -> number
	return function(x: number, z: number, _refY: number): number
		local t = w.surfaceAt(x, z)
		local p = if pave then pave(x, z) else nil
		return if p and p > t then p else t
	end
end

function IdlePlaces.build(
	w: Measure.World,
	pave: ((x: number, z: number) -> number?)?,
	probe: any,
	per: number
): { [string]: { Place } }
	local rnd = Measure.rng(55)
	local samples = Measure.samples(w, pave, per)
	local out: { [string]: { Place } } = {
		lawn = samples.lawn or {},
		["yard paint"] = samples["yard paint"] or {},
		pavement = samples.pavement or {},
	}
	local town = Town.fromData(Data.default())
	local function grass(x: number, z: number): boolean
		return Height.streamWater(x, z) == nil
			and not Height.insideRiverWater(x, z)
			and town:pavementAt(x, z) == nil
			and (pave == nil or pave(x, z) == nil)
	end
	local function add(cat: string, x: number, z: number)
		local list = out[cat] or {}
		out[cat] = list
		if #list < per and grass(x, z) then
			table.insert(list, { x = x, z = z, yaw = rnd(-math.pi, math.pi) })
		end
	end
	local reg = probe.rail.registry
	local routes = reg:all()
	for _ = 1, per * 60 do
		local r = routes[math.clamp(math.floor(rnd(1, #routes + 1)), 1, #routes)]
		if r.kind ~= "wire" and r.kind ~= "branch" and r.kind ~= "fence" then
			continue
		end
		local p = reg:pointAt(r, rnd(0.05, 0.95))
		local g = w.surfaceAt(p.x, p.z)
		if r.kind == "wire" then
			add("under wire", p.x + rnd(-0.3, 0.3), p.z + rnd(-0.3, 0.3))
		elseif r.kind == "branch" and p.y - g < 2.5 and p.y - g > -0.5 then
			add("under bough", p.x + rnd(-0.3, 0.3), p.z + rnd(-0.3, 0.3))
		elseif r.kind == "fence" then
			local tan = reg:tangentAt(r, 0.5)
			local l = math.sqrt(tan.x * tan.x + tan.z * tan.z)
			if l > 1e-6 then
				local side = if rnd(0, 1) < 0.5 then -1 else 1
				local off = rnd(0.4, 1.5) * side
				add("by fence", p.x - tan.z / l * off, p.z + tan.x / l * off)
			end
		end
	end
	-- the grass just off a sidewalk's edge
	for _ = 1, per * 20 do
		local strips = town:sidewalks()
		local s = strips[math.clamp(math.floor(rnd(1, #strips + 1)), 1, #strips)]
		local along = rnd(s.min, s.max)
		local across = s.coord + (if rnd(0, 1) < 0.5 then -1 else 1) * (s.half + rnd(0.3, 1.2))
		add("kerb grass", if s.axis == "x" then along else across, if s.axis == "x" then across else along)
	end
	return out
end

return IdlePlaces
