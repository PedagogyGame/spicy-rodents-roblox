--!strict
-- ReplicatedStorage.Shared.Combat.WaterHarm
-- Water hurts the Spicy Rodent and infected squirrels (owner D54, 2026-12-17, verbatim: "if spicy squirrel or infected
-- squirrel gets in water, it does damage to spicy rodent"). Only those bodies (Actors/Species.feared: the "spicy"
-- variant, a body of species "rodent", an infected squirrel); never an ordinary squirrel, a person or an animal. Any
-- water: the river, the sea, the streams, the marsh and the ponds (terrain), the water lots (the pools, the ponds and
-- brooks the town data names), and the part-built water a caller finds (`parts`: the fountains, the birdbaths, the
-- sewer channels: Server/Combat/WaterHarmService indexes them in the engine by name).
--   * going in costs water.entryDamage once; every second in it costs water.damagePerSecond (whole points, the rest
--     carried); out of it for less than water.reentryGrace is the same dip (the river's and the sea's return to the
--     bank, a splash at the edge: no second entry hit);
--   * `splashed` counts as going in where the body was never seen in it: the client's own river recovery puts it on
--     the quay the frame it touches the water (Movement/MovementService's river landings), after which it is dry;
--   * a puff (the sizzle-and-steam) on going in and every water.puffEvery seconds while in it.
-- Interface: params() -> Params (Tunables water.*); hurts(body) -> boolean; new() -> State;
--   step(st, wet, now, dt, P, splashed?) -> (damage, entered, puff); world(opts) -> World;
--   inWater(W, x, y, z) -> kind? ("river" | "sea" | "stream" | "pool" | "part"); WATER_LOTS; LOT_LEVEL
-- Pure; studs. No side effects on require.

local Tunables = require("../Config/Tunables")
local Species = require("../Actors/Species")
local Height = require("../World/Height")
local Backdrop = require("../World/Backdrop")

local WaterHarm = {}

-- the town data's water lots (WorldGen/Builders/Ground: their water lies level at the lowest ground of the footprint)
WaterHarm.WATER_LOTS =
	table.freeze({ pond = true, stream = true, estate_pool = true, backyard_pool = true, fountain = true })
WaterHarm.LOT_LEVEL = 0.22 -- the water plate over the footprint's lowest ground (Builders/Ground)
WaterHarm.LOT_REACH = 1.0 -- feet this far over a water lot's plate are in it (a basin's floor, a pool's shallow end)

export type Params = {
	entry: number,
	perSecond: number,
	grace: number,
	wade: number,
	puffEvery: number,
}

function WaterHarm.params(): Params
	return {
		entry = Tunables.get("water.entryDamage"),
		perSecond = Tunables.get("water.damagePerSecond"),
		grace = Tunables.get("water.reentryGrace"),
		wade = Tunables.get("water.wadeAbove"),
		puffEvery = Tunables.get("water.puffEvery"),
	}
end

-- Is this a body water hurts? (anything with species, variant and infected)
function WaterHarm.hurts(body: { species: string?, variant: string?, infected: boolean?, [string]: any }): boolean
	return Species.feared(body)
end

export type State = {
	wet: boolean, -- in the water at the last step
	lastIn: number, -- the last time it was in the water (or splashed)
	acc: number, -- damage carried toward the next whole point
	puffAt: number, -- the last puff
}

function WaterHarm.new(): State
	return { wet = false, lastIn = -math.huge, acc = 0, puffAt = -math.huge }
end

-- step(st, wet, now, dt, P, splashed?) -> (damage, entered, puff): one look at a body (wet: in the water now)
function WaterHarm.step(
	st: State,
	wet: boolean,
	now: number,
	dt: number,
	P: Params,
	splashed: boolean?
): (number, boolean, boolean)
	local damage, entered, puff = 0, false, false
	local goingIn = (wet or splashed == true) and not st.wet
	if goingIn and now - st.lastIn > P.grace then
		damage += P.entry
		entered = true
		puff = true
		st.puffAt = now
	end
	if wet then
		if st.wet then
			st.acc += math.max(dt, 0) * P.perSecond
			local whole = math.floor(st.acc + 1e-9)
			if whole > 0 then
				damage += whole
				st.acc -= whole
			end
			if now - st.puffAt >= P.puffEvery then
				puff = true
				st.puffAt = now
			end
		end
		st.wet = true
		st.lastIn = now
	else
		if splashed then
			st.lastIn = now
		end
		st.wet = false
		st.acc = 0
	end
	return damage, entered, puff
end

type LotWater = { x0: number, z0: number, x1: number, z1: number, level: number }

export type World = {
	lots: { LotWater },
	parts: ((x: number, y: number, z: number) -> boolean)?,
	wade: number,
}

export type WorldOpts = {
	lots: { any }?, -- the town's lots (Shared/Data:lots()); the water ones are taken
	parts: ((x: number, y: number, z: number) -> boolean)?, -- part-built water at a point (the engine's index)
	wade: number?,
}

function WaterHarm.world(opts: WorldOpts): World
	local lots: { LotWater } = {}
	local list: { any } = opts.lots or {}
	for _, lot in list do
		local fp = lot.footprint
		if WaterHarm.WATER_LOTS[lot.type] and fp then
			local x0, x1 = lot.x - fp.w / 2, lot.x + fp.w / 2
			local z0, z1 = lot.z - fp.d / 2, lot.z + fp.d / 2
			local lo = math.huge
			for i = 0, 4 do
				for k = 0, 4 do
					lo = math.min(lo, Height.at(x0 + (x1 - x0) * i / 4, z0 + (z1 - z0) * k / 4))
				end
			end
			table.insert(lots, { x0 = x0, z0 = z0, x1 = x1, z1 = z1, level = lo + WaterHarm.LOT_LEVEL })
		end
	end
	return { lots = lots, parts = opts.parts, wade = opts.wade or Tunables.get("water.wadeAbove") }
end

-- inWater(W, x, y, z): the water the feet at (x, y, z) stand in (nil: none)
function WaterHarm.inWater(W: World, x: number, y: number, z: number): string?
	local wade = W.wade
	if Height.insideRiverWater(x, z) then
		if y <= Height.WATER_Y + wade then
			return "river"
		end
		return nil
	end
	-- the sea: past the waterline, over a floor under its surface
	if z > Backdrop.NORTH_FROM_Z and z > Backdrop.shoreZ(x) - 4 and y <= Backdrop.SEA_Y + wade then
		if Backdrop.groundAt(x, z) < Backdrop.SEA_Y - 0.02 then
			return "sea"
		end
	end
	local w = Height.streamWater(x, z)
	if w and y <= w + wade then
		return "stream"
	end
	for _, l in W.lots do
		if x >= l.x0 and x <= l.x1 and z >= l.z0 and z <= l.z1 and y <= l.level + WaterHarm.LOT_REACH then
			return "pool"
		end
	end
	local parts = W.parts
	if parts and parts(x, y, z) then
		return "part"
	end
	return nil
end

return WaterHarm
