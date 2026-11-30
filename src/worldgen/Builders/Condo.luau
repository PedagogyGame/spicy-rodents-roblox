--!strict
-- ServerScriptService.Server.WorldGen.Builders.Condo
-- The condominium (owner D45, 2026-11-30: "put a condominum in town, also make interior developed, match style of rest
-- of town and houses"): a low-rise brick block of STOREYS storeys under a slate gable, in the town's own house style
-- (Facade.style "condo": brick, lintels, quoins, the sash windows, a portico over the street door).
-- Inside, every storey is a hall down the middle (the lobby on the ground floor, with the residents' mailboxes; a
-- landing above) between four apartments, two each side, front and back. An apartment is its living room off the hall
-- and the bedroom beside it, both on the street (or the garden) side with its windows, and behind them the kitchen
-- and the shower room (toilet, basin, shower), each through its own door from the living room. The gable ends are
-- blind (the town's part budget: Facade.style "condo"). One straight flight of stairs climbs from each
-- storey to the next along the hall's wall, on alternate sides, so a body walks up through every storey.
-- What is drawn where:
--   * the town (server and clients): the shell of Builders/Shell (the stone floor, the outer walls with their windows
--     and the street door), each upper storey's floor slab and the stairs' treads (all a body stands on), the roof;
--   * the inside (BuildPlan.inside, streamed by Client/Render/InteriorView one storey at a time: Bake.interiors): the
--     partitions, the inner doors, the rooms' dressing (Builders/Furnish, the homes' house look: pendants, curtains,
--     a laptop on every bedside table), the ceilings, the stairs' stringers and rails.
-- The parts and extras of storey k >= 2 are named with Spec.storeyPrefix(k) in front (the checks read a storey at a
-- time: Spec.storeys; EnterCheck walks up the stairs). Attributes: Storeys, StoreyH, FloorTop, as a fitted-out
-- building's (Enterable, StreamedInterior, Interior, EaveY, PeakY, Roof).
-- Cost: about 360 town parts (walls, windows, roof, slabs, 34 treads) and about 770 inside parts a storey (no skirting
-- and no pictures: Furnish Info.lean).
-- Interface: STOREYS, CORE, STEP_RISE, TREAD; programme(W, D, k) -> rooms, doors (model-local, pure);
--   flight(f, H) -> { x0, x1, z0, z1, up, n } (pure); plan(ctx); stairs(ctx, k, flight, floorTop, H);
--   rails(ctx, flight, floorTop). Pure.

local Building = require("./Building")
local Fitout = require("./Fitout")
local Furnish = require("./Furnish")
local Shell = require("./Shell")
local Spec = require("../Spec")

local Condo = {}

Condo.STOREYS = 3
Condo.CORE = 8 -- studs: half the hall's width
Condo.STEP_RISE = 0.7 -- the most a stair's step rises (EnterCheck.STEP is 0.75)
Condo.TREAD = 1.2 -- a stair's going
Condo.STAIR_W = 4.2
Condo.STAIR_FROM = -6 -- the lower end of every flight (model-local z)
Condo.LIVING_W = 18 -- an apartment's living room across (from the hall)
Condo.BACK_D = 12 -- the depth of its kitchen and shower room (from the party wall)
Condo.BATH_W = 10
Condo.DOOR = 5 -- an inside door
Condo.FRONT = 7 -- the street door
Condo.SLAB = 0.8
Condo.TONES = { "brick", "cottage", "bungalow" }

local TREAD_WOOD = { 120, 86, 60 }
local SLAB = { 160, 152, 140 }
local RAIL = { 92, 66, 48 }

-- One straight flight from storey f to f + 1 against the hall's wall, on the right (+x) when f is odd (rising toward
-- +z) and on the left when it is even (rising toward -z): its footprint and which way it climbs.
function Condo.flight(f: number, H: number): { x0: number, x1: number, z0: number, z1: number, up: number, n: number }
	local n = math.ceil(H / Condo.STEP_RISE - 1e-6)
	local run = (n - 1) * Condo.TREAD
	local inner = Condo.CORE - 0.3
	local side = if f % 2 == 1 then 1 else -1
	local xa, xb = side * (inner - Condo.STAIR_W), side * inner
	return {
		x0 = math.min(xa, xb),
		x1 = math.max(xa, xb),
		z0 = Condo.STAIR_FROM,
		z1 = Condo.STAIR_FROM + run,
		up = if side == 1 then 1 else -1,
		n = n,
	}
end

-- The rooms and doors of storey k (model-local studs; Shell.Room, Shell.Door). Pure.
function Condo.programme(W: number, D: number, k: number): ({ Shell.Room }, { Shell.Door })
	local C, A = Condo.CORE, W / 2 - Condo.CORE
	local p = `s{k}_`
	local hall = p .. "hall"
	local rooms: { Shell.Room } = {
		{
			id = hall,
			name = if k == 1 then "Lobby" else "Landing",
			x0 = -C,
			x1 = C,
			z0 = -D / 2,
			z1 = D / 2,
			kind = if k == 1 then "condo_lobby" else "landing",
		},
	}
	local doors: { Shell.Door } = {}
	if k == 1 then
		table.insert(
			doors,
			{ id = "front", a = hall, b = "outside", x = 0, z = -D / 2, w = Condo.FRONT, lockable = true }
		)
	end
	local Lw, Bd, Bw, half = Condo.LIVING_W, Condo.BACK_D, Condo.BATH_W, D / 2
	local n = 0
	for _, sz in { -1, 1 } do
		for _, sx in { -1, 1 } do
			n += 1
			local a = `{p}a{n}_`
			-- (u: from the hall's wall outward; v: from the party wall toward the facade)
			local function rect(id: string, name: string, kind: string, u0: number, u1: number, v0: number, v1: number)
				local xa, xb = sx * (C + u0), sx * (C + u1)
				local za, zb = sz * v0, sz * v1
				table.insert(rooms, {
					id = a .. id,
					name = name,
					kind = kind,
					x0 = math.min(xa, xb),
					x1 = math.max(xa, xb),
					z0 = math.min(za, zb),
					z1 = math.max(za, zb),
				})
			end
			rect("living", "Living Room", "living_small", 0, Lw, Bd, half)
			rect("bedroom", "Bedroom", "bedroom", Lw, A, Bd, half)
			rect("bath", "Shower Room", "shower", 0, Bw, 0, Bd)
			rect("kitchen", "Kitchen", "kitchen_small", Bw, A, 0, Bd)
			local function door(id: string, b: string, u: number, v: number, lockable: boolean)
				table.insert(doors, {
					id = a .. id,
					a = if b == hall then hall else a .. "living",
					b = if b == hall then a .. "living" else a .. b,
					x = sx * (C + u),
					z = sz * v,
					w = Condo.DOOR,
					lockable = lockable,
				})
			end
			local mid = (Bd + half) / 2
			door("in", hall, 0, mid, true)
			door("bedroom", "bedroom", Lw, mid, true)
			door("bath", "bath", Bw / 2, Bd, true)
			door("kitchen", "kitchen", (Bw + Lw) / 2, Bd, false)
		end
	end
	return rooms, doors
end

-- The opening a flight climbs through (in the floor of the storey it reaches and the ceiling of the one it leaves).
local function hole(fl: { x0: number, x1: number, z0: number, z1: number }): { number }
	return { fl.x0 - 0.3, fl.x1 + 0.3, fl.z0, fl.z1 }
end

function Condo.plan(ctx: Spec.LotCtx)
	local W, D, S = ctx.W, ctx.D, Condo.STOREYS
	local eave, peak, _kind, alongX = Building.heights(ctx)
	local ft1 = Fitout.floorTop(ctx)
	local H = (eave - ft1) / S
	local t = 0.24 * Spec.SPU
	local pt = math.max(t * 0.6, 0.3)
	local partH = H - Condo.SLAB
	local ceiling = math.min(Furnish.CEILING, partH - 0.5)
	local doorH = math.min(3.5 * Spec.SPU, ceiling - 0.2)
	local list = ctx.list
	local flights = {}
	for f = 1, S - 1 do
		flights[f] = Condo.flight(f, H)
	end

	-- the ground storey's layout draws the shell (its windows cover every storey: Facade.windowGrid's floors)
	local layouts: { Shell.Layout } = {}
	for k = 1, S do
		local rooms, doors = Condo.programme(W, D, k)
		local links: { Shell.Door } = {}
		if k > 1 then
			local fl = flights[k - 1]
			links = {
				{
					id = `s{k}_stairs`,
					a = `s{k}_hall`,
					b = "outside",
					x = (fl.x0 + fl.x1) / 2,
					z = if fl.up == 1 then fl.z1 else fl.z0,
					w = Condo.STAIR_W,
					lockable = false,
				},
			}
		end
		layouts[k] = {
			rooms = rooms,
			doors = doors,
			wallH = eave,
			partH = partH,
			doorH = doorH,
			thick = t,
			floorTop = ft1 + (k - 1) * H,
			roof = "none",
			extras = {},
			plinth = k == 1,
			roofInset = false,
			windowSpan = { ft1, eave },
			upper = k > 1,
			links = links,
		}
	end
	local grid = Shell.grid(ctx, layouts[1])

	local doorsN, furnished, roomLights, skipped, unreached = 0, 0, 0, {}, 0
	for k = 1, S do
		local L = layouts[k]
		list.prefix = if k > 1 then Spec.storeyPrefix(k) else nil
		-- the stairs leaving this storey and the opening of the ones that reach it: kept clear of furniture
		local leave, reach = flights[k], flights[k - 1]
		local hall = `s{k}_hall`
		local pins: { [string]: { Furnish.Pin } } = { [hall] = {} }
		local floorHoles, ceilingHoles = {}, {}
		if leave then
			-- (and the floor at its foot)
			local z0 = if leave.up == 1 then leave.z0 - 2.5 else leave.z0
			local z1 = if leave.up == 1 then leave.z1 else leave.z1 + 2.5
			table.insert(pins[hall], {
				id = `Stairs_{k}`,
				kind = "stairs",
				x = (leave.x0 + leave.x1) / 2,
				z = (z0 + z1) / 2,
				fixed = true,
				sx = leave.x1 - leave.x0,
				sz = z1 - z0,
			})
			table.insert(ceilingHoles, hole(leave))
		end
		if reach then
			local h = hole(reach)
			table.insert(pins[hall], {
				id = `Stairwell_{k}`,
				kind = "stairs",
				x = (reach.x0 + reach.x1) / 2,
				z = (reach.z0 + reach.z1) / 2,
				fixed = true,
				sx = reach.x1 - reach.x0,
				sz = reach.z1 - reach.z0,
			})
			table.insert(floorHoles, h)
		end
		local infoRooms = {}
		for _, r in L.rooms do
			table.insert(infoRooms, { id = r.id, kind = r.kind :: string, x0 = r.x0, x1 = r.x1, z0 = r.z0, z1 = r.z1 })
		end
		local plan = Furnish.plan(ctx, {
			building = "house",
			tones = Condo.TONES[(k - 1) % #Condo.TONES + 1],
			rooms = infoRooms,
			doors = L.doors,
			thick = t,
			partition = pt,
			floorTop = L.floorTop,
			ceiling = ceiling,
			doorH = doorH,
			grid = grid,
			pins = pins,
			discs = {},
			retry = true,
			storey = k,
			lean = true,
			floorHoles = floorHoles,
			ceilingHoles = ceilingHoles,
		})
		if k > 1 then
			-- the storey's floor, cut round the stairwell: the town's (a body stands on it)
			local was = list.inside
			list.inside = false
			local slab = { -W / 2 + t, W / 2 - t, -D / 2 + t, D / 2 - t }
			for i, r in Furnish.carve(slab, floorHoles) do
				list:add(
					ctx.frame,
					if i == 1 then "Floor" else `Floor{i}`,
					(r[1] + r[2]) / 2,
					L.floorTop - Condo.SLAB / 2,
					(r[3] + r[4]) / 2,
					r[2] - r[1],
					Condo.SLAB,
					r[4] - r[3],
					{ color = SLAB, material = "Concrete", role = "Floor" }
				)
			end
			list.inside = was
		end
		Shell.build(ctx, L)
		doorsN += ctx.attributes.AutoDoors :: number
		if k == 1 then
			Building.roof(ctx, eave, peak, alongX)
			Building.dress(ctx, eave, peak, false, false)
		end
		Furnish.emit(ctx, plan)
		furnished += ctx.attributes.Furnished :: number
		roomLights += ctx.attributes.RoomLights :: number
		for _, s in plan.skipped do
			table.insert(skipped, s)
		end
		unreached += #plan.unreached
		if leave then
			Condo.stairs(ctx, k, leave, L.floorTop, H)
		end
		if reach then
			Condo.rails(ctx, reach, L.floorTop)
		end
	end
	list.prefix = nil

	Building.sign(ctx, ctx.params.sign or "HAZEL COURT", ft1 + 11.2, 16)
	local a = ctx.attributes
	a.AutoDoors = doorsN
	a.Furnished = furnished
	a.RoomLights = roomLights
	a.Interior = "condo"
	a.Enterable = true
	a.StreamedInterior = true
	a.EaveY = eave
	a.PeakY = peak
	a.Roof = "gable"
	a.Storeys = S
	a.StoreyH = H
	a.FloorTop = ft1
	a.FurnishSkipped = table.concat(skipped, ",")
	a.FurnishUnreached = unreached
end

-- A flight from storey k's floor (floorTop) to the next: its treads are the town's (a body stands on them: each rises
-- H / n, so every step is under EnterCheck.STEP); its stringer and handrail on the open side are the inside's.
function Condo.stairs(ctx: Spec.LotCtx, k: number, fl: any, floorTop: number, H: number)
	local list = ctx.list
	local rise = H / fl.n
	local cx, w = (fl.x0 + fl.x1) / 2, fl.x1 - fl.x0
	local was = list.inside
	list.inside = false
	for i = 1, fl.n - 1 do
		-- tread i: rises i steps, its going the i-th from the foot
		local za = if fl.up == 1 then fl.z0 + (i - 1) * Condo.TREAD else fl.z1 - i * Condo.TREAD
		local top = floorTop + i * rise
		list:add(ctx.frame, `Stair{k}_{i}`, cx, top - 0.25, za + Condo.TREAD / 2, w, 0.5, Condo.TREAD, {
			color = TREAD_WOOD,
			material = "Wood",
			role = "Stair",
			castShadow = false,
		})
	end
	list.inside = true
	-- the stringer and the handrail along the open (hall) side, sloping with the flight
	local open = if fl.up == 1 then fl.x0 else fl.x1
	local run = (fl.n - 1) * Condo.TREAD
	local slope = math.atan2((fl.n - 1) * rise, run)
	local len = math.sqrt(run * run + ((fl.n - 1) * rise) ^ 2)
	local midY = floorTop + (fl.n - 1) * rise / 2
	local midZ = (fl.z0 + fl.z1) / 2
	-- (a positive pitch lifts the +z end: a flight rising toward -z is pitched the other way)
	local pitch = if fl.up == 1 then -slope else slope
	list:add(ctx.frame, `StairString{k}`, open, midY - 0.6, midZ, 0.2, 1.0, len, {
		color = RAIL,
		material = "Wood",
		canCollide = false,
		canQuery = false,
		castShadow = false,
		pitch = pitch,
		role = "Trim",
	})
	list:add(ctx.frame, `StairRail{k}`, open, midY + 3.2, midZ, 0.2, 0.2, len, {
		color = RAIL,
		material = "Wood",
		canCollide = false,
		canQuery = false,
		castShadow = false,
		pitch = pitch,
		role = "Trim",
	})
	list.inside = was
end

-- The balustrade round the stairwell a flight comes up through, on the storey it reaches: along its open side and
-- across its lower end (the top end is the way off the stairs).
function Condo.rails(ctx: Spec.LotCtx, fl: any, floorTop: number)
	local list = ctx.list
	local was = list.inside
	list.inside = true
	local open = if fl.up == 1 then fl.x0 - 0.3 else fl.x1 + 0.3
	local opts: Spec.Opts = {
		color = RAIL,
		material = "Wood",
		canCollide = false,
		canQuery = false,
		castShadow = false,
		role = "Trim",
	}
	list:add(ctx.frame, "WellRail", open, floorTop + 3.2, (fl.z0 + fl.z1) / 2, 0.2, 0.2, fl.z1 - fl.z0, opts)
	list:add(ctx.frame, "WellPanel", open, floorTop + 1.6, (fl.z0 + fl.z1) / 2, 0.08, 3.0, fl.z1 - fl.z0, {
		color = { 236, 232, 222 },
		material = "SmoothPlastic",
		canCollide = false,
		canQuery = false,
		castShadow = false,
		role = "Trim",
	})
	local lowZ = if fl.up == 1 then fl.z0 else fl.z1
	local x0, x1 = fl.x0 - 0.3, fl.x1 + 0.3
	list:add(ctx.frame, "WellEnd", (x0 + x1) / 2, floorTop + 1.6, lowZ, x1 - x0, 3.0, 0.2, {
		color = { 236, 232, 222 },
		material = "SmoothPlastic",
		canCollide = false,
		canQuery = false,
		castShadow = false,
		role = "Trim",
	})
	list.inside = was
end

return Condo
