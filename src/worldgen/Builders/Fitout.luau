--!strict
-- ServerScriptService.Server.WorldGen.Builders.Fitout
-- An inside for every building (owner D44, 2026-11-30: "bring similar inside home aspect, as the finished ones,
-- throughout the map, for all houses please. Any other buildings also need an interior, even if just empty office
-- space or like empty basic classrooms or facilities, make sure to include bathrooms, for realism").
-- Every building lot that has no interior of its own (the four FRB homes, the hospital and the police station have
-- theirs) is fitted out here: a template in the shape of data/interiors (fractional rooms and doors) is made for the
-- lot's footprint and handed to Builders/Interior.fit, so the shell, the doors, the room graph, the dressing and the
-- checks (EnterCheck, InteriorCheck) are exactly the finished homes' own.
--   * Homes (house, guesthouse, the pocket house, the estate mansions): the four FRB arrangements, chosen by the lot
--     (living room, kitchen, bedroom, a hall, dining room, den, study or pantry), each with a bathroom carved into
--     its back row (a tub where it fits, else a shower), the desk computer of Builders/Interior kept; the mansions
--     get two of each.
--   * Shops and fuel stations: the shop floor (till, shelves), a back room and a restroom. Offices: the open office,
--     a meeting room and restrooms (a break room in a big one). Cafes, ice cream parlours and restaurants: the
--     dining room, a kitchen and restrooms. The chapel crypt: the chapel, a vestry and a restroom. The storage units:
--     store halls round an office, a break room and a restroom. The galleria: its six shops (the lots inside it) on
--     both sides of the atrium, with restrooms and store rooms at its ends.
-- Layouts are two rows deep (Fitout.rows): a front row (the street door opens into it, a door between neighbours)
-- and a back row (each room's door from the front room it shares most wall with), so every room is reached.
-- One storey: the buildings have a single floor (a two-storey look outside is one tall room inside).
-- The parts inside the shell are marked inside (Spec.PartSpec.inside) and the lot carries StreamedInterior: Plan moves
-- them into plan.inside, out of the town's part budget, and the clients build them near the building only
-- (Bake.interiors, Client/Render/InteriorView).
-- Interface: applies(ctx) -> boolean; programme(ctx) -> template; build(ctx); rows(W, D, front, back, frontFrac,
--   opts?) -> template (pure). Pure.

local Building = require("./Building")
local Facade = require("./Facade")
local Geometry = require("../Geometry")
local Import = require("../Import")
local Interior = require("./Interior")
local Spec = require("../Spec")
local Expansion = Import.generated("Expansion") :: { [string]: any }
local Lots = Import.generated("Lots") :: { any }
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))

local Fitout = {}

local SPU = Spec.SPU
Fitout.RESTROOM_MIN = 9.5 -- studs: the narrowest restroom or bathroom (toilet, basin and the way in)
Fitout.TUB_MIN = 12.5 -- studs: a bathroom at least this wide and deep has a tub, a narrower one a shower
Fitout.BACK_MIN = 9 -- studs: the shallowest back row
Fitout.DOOR_U = 2 -- HTML units: an inside door (5 st)
Fitout.FRONT_U = 2.6 -- HTML units: the street door (6.5 st, the FRB homes' front door)
Fitout.SMALL_HOME = 42 -- studs across: a home narrower than this has the smaller homes' four rooms
Fitout.TINY = 22 -- studs deep: a building shallower than this has one row of rooms

export type RoomDef = { id: string, name: string, kind: string, weight: number?, min: number? }

-- The lots that have food (generated/Expansion.foodBaseline): their insides are cafes.
local FOOD: { [string]: boolean } = {}
for _, f in (Expansion.foodBaseline or {}) :: { any } do
	FOOD[f.lot] = true
end

local HOME_TYPES = { house = true, guesthouse = true, shelter_house = true, estate_mansion = true }
local HOME_TONES = { "victorian", "bungalow", "brick", "cottage" }

-- A stable small number from a lot id (which arrangement a home gets).
local function pick(id: string, n: number): number
	local h = 0
	for i = 1, #id do
		h = (h * 31 + string.byte(id, i)) % 65521
	end
	return h % n + 1
end

-- Does this lot get a fitted-out interior? Every non-child building lot without one of its own.
function Fitout.applies(ctx: Spec.LotCtx): boolean
	return ctx.kit.category == "building"
		and ctx.interior == nil
		and ctx.building == nil
		and (ctx.kit.builder == "Building" or ctx.kit.builder == "House")
end

-- Splits [0, 1] across `defs` by weight, each at least its `min` studs of `len`: the cut points (fractions).
local function split(defs: { RoomDef }, len: number): { number }
	local fixed, weights = 0, 0
	for _, d in defs do
		weights += d.weight or 1
	end
	local share: { number } = {}
	-- a room whose weighted share is under its min takes its min; the rest share what is left
	local pinned: { [number]: boolean } = {}
	for _ = 1, #defs do
		local free = len - fixed
		local w = 0
		for i, d in defs do
			if not pinned[i] then
				w += d.weight or 1
			end
		end
		local changed = false
		for i, d in defs do
			if not pinned[i] and d.min and free * (d.weight or 1) / w < d.min then
				pinned[i] = true
				share[i] = d.min
				fixed += d.min
				changed = true
			end
		end
		if not changed then
			break
		end
	end
	local free, w = len - fixed, 0
	for i, d in defs do
		if not pinned[i] then
			w += d.weight or 1
		end
	end
	local cuts = { 0 }
	local at = 0
	for i, d in defs do
		local size = if pinned[i] then share[i] else free * (d.weight or 1) / math.max(w, 1e-6)
		at += size / len
		table.insert(cuts, if i == #defs then 1 else at)
	end
	return cuts
end

local function round(x: number): number
	return math.floor(x * 1e4 + 0.5) / 1e4
end

-- A two-row template for a W x D footprint (studs): `front` rooms across the street side (fz from 1 - frontFrac to
-- 1), `back` rooms behind them. The street door opens into the front room over the middle; each pair of front
-- neighbours shares a door; each back room has a door from the front room it shares most wall with.
function Fitout.rows(
	id: string,
	W: number,
	D: number,
	front: { RoomDef },
	back: { RoomDef },
	frontFrac: number
): { [string]: any }
	-- (no back row: one row the whole depth)
	local ff = if #back == 0 then 1 else math.clamp(frontFrac, 0.3, 1 - Fitout.BACK_MIN / D)
	local zMid = round(1 - ff)
	local rooms, doors = {}, {}
	local fc, bc = split(front, W), split(back, W)
	local frontRooms = {}
	for i, r in front do
		local rect = { round(fc[i]), round(fc[i + 1]), zMid, 1 }
		table.insert(rooms, { id = r.id, name = r.name, kind = r.kind, rect = rect })
		table.insert(frontRooms, { id = r.id, x0 = rect[1], x1 = rect[2] })
	end
	for i, r in back do
		table.insert(
			rooms,
			{ id = r.id, name = r.name, kind = r.kind, rect = { round(bc[i]), round(bc[i + 1]), 0, zMid } }
		)
	end
	-- the street door: over the middle of the front, or the middle of the front room there when that is too near a wall
	local half = Fitout.FRONT_U * SPU / 2 + 1.2
	for _, fr in frontRooms do
		if fr.x0 <= 0.5 and fr.x1 >= 0.5 then
			local at = 0.5
			if (at - fr.x0) * W < half or (fr.x1 - at) * W < half then
				at = (fr.x0 + fr.x1) / 2
			end
			table.insert(doors, {
				id = "front",
				a = fr.id,
				b = "outside",
				at = { round(at), 1 },
				width = Fitout.FRONT_U,
				lockable = true,
			})
			break
		end
	end
	-- (toward the back of the row: the front wall's stretch beside the street door stays free for furniture)
	-- (one row: toward the front, the back of both rooms stays free)
	local fzDoor = round(if #back == 0 then 1 - math.min(0.35, 7 / D) else zMid + math.min(ff * 0.35, 7 / D))
	for i = 1, #frontRooms - 1 do
		local a, b = frontRooms[i], frontRooms[i + 1]
		table.insert(doors, {
			id = `{a.id}_{b.id}`,
			a = a.id,
			b = b.id,
			at = { a.x1, fzDoor },
			width = Fitout.DOOR_U,
			lockable = false,
		})
	end
	for i, r in back do
		local x0, x1 = bc[i], bc[i + 1]
		local best, lo, hi = nil, 0, 0
		for _, fr in frontRooms do
			local o0, o1 = math.max(x0, fr.x0), math.min(x1, fr.x1)
			if o1 - o0 > hi - lo then
				best, lo, hi = fr, o0, o1
			end
		end
		if best then
			-- toward the end of the shared wall nearer the building's middle (the rest of the wall stays free for a
			-- bed, a counter or a desk), the door's width and a margin in from that end
			local inset = (Fitout.DOOR_U * SPU / 2 + 1.5) / W
			local at = (lo + hi) / 2
			if hi - lo > 4 * inset then
				at = if math.abs(lo - 0.5) < math.abs(hi - 0.5) then lo + inset else hi - inset
			end
			table.insert(doors, {
				id = `{best.id}_{r.id}`,
				a = best.id,
				b = r.id,
				at = { round(at), zMid },
				width = Fitout.DOOR_U,
				lockable = r.kind == "bath" or r.kind == "shower" or r.kind == "restroom" or r.kind == "bedroom",
			})
		end
	end
	return {
		id = id,
		wallU = 0.24,
		doorHeightU = 3.5,
		rooms = rooms,
		doors = doors,
		furniture = {},
		defenderSpawn = { room = front[1].id, at = { round((fc[1] + fc[2]) / 2), round(zMid + ff / 2) } },
		burglarEntry = { door = "front" },
		remodelSlots = {},
		squirrelRoutes = {},
	}
end

local function room(id: string, name: string, kind: string, weight: number?, min: number?): RoomDef
	return { id = id, name = name, kind = kind, weight = weight, min = min }
end

-- A bathroom of a home (a tub; Fitout.showers turns a small one into a shower room).
local function bathroom(id: string, weight: number): RoomDef
	return room(id, "Bathroom", "bath", weight, Fitout.RESTROOM_MIN)
end

-- A bathroom too small for a tub (TUB_MIN either way) has a shower instead.
function Fitout.showers(tpl: { [string]: any }, W: number, D: number)
	for _, r in tpl.rooms do
		if
			r.kind == "bath"
			and ((r.rect[2] - r.rect[1]) * W < Fitout.TUB_MIN or (r.rect[4] - r.rect[3]) * D < Fitout.TUB_MIN)
		then
			r.kind = "shower"
		end
	end
end

local function restroom(id: string, weight: number?): RoomDef
	return room(id, "Restroom", "restroom", weight or 0.2, Fitout.RESTROOM_MIN)
end

-- The template-furniture pins a home keeps from the FRB templates (their hide spots: behind the sofa, under the bed,
-- inside the wardrobe), at the same places in their rooms.
local function homePins(tpl: { [string]: any })
	local function rect(id: string): { number }?
		for _, r in tpl.rooms do
			if r.id == id then
				return r.rect
			end
		end
		return nil
	end
	local living, bedroom = rect("living"), rect("bedroom")
	if living then
		table.insert(tpl.furniture, {
			id = "sofa",
			room = "living",
			kit = "sofa",
			at = { round((living[1] + living[2]) / 2), round(living[3] + (living[4] - living[3]) * 0.3) },
			size = { 5, 1.6, 2 },
			hide = "behind",
		})
	end
	if bedroom then
		table.insert(tpl.furniture, {
			id = "bed",
			room = "bedroom",
			kit = "bed",
			-- (off the middle of the back wall: the rest of it takes the desk computer)
			at = {
				round(bedroom[1] + (bedroom[2] - bedroom[1]) * 0.62),
				round(bedroom[3] + (bedroom[4] - bedroom[3]) * 0.35),
			},
			size = { 4, 1.2, 6 },
			hide = "under",
		})
		table.insert(tpl.furniture, {
			id = "wardrobe",
			room = "bedroom",
			kit = "wardrobe",
			at = { round(bedroom[1] + 0.04), round(bedroom[3] + (bedroom[4] - bedroom[3]) * 0.6) },
			size = { 1.2, 4.2, 3 },
			hide = "inside",
		})
	end
end

-- A home: one of the four FRB arrangements (bungalow, cottage, brick, Victorian), each with its bathroom.
local function home(ctx: Spec.LotCtx): { [string]: any }
	local W, D, id = ctx.W, ctx.D, ctx.lot.id
	local tpl
	if W >= 120 then
		-- the estate mansions: two wings of rooms either side of the hall
		local bf = 0.45
		tpl = Fitout.rows(id, W, D, {
			room("study", "Study", "study", 0.18),
			room("living", "Living Room", "living", 0.26),
			room("hall", "Hall", "hall", 0.12),
			room("dining", "Dining Room", "dining", 0.22),
			room("den", "Den", "den", 0.22),
		}, {
			room("kitchen", "Kitchen", "kitchen", 0.22),
			bathroom("bath", 0.08),
			room("bedroom", "Bedroom", "bedroom", 0.2),
			room("bedroom2", "Second Bedroom", "bedroom", 0.2),
			bathroom("bath2", 0.08),
			room("bedroom3", "Guest Bedroom", "bedroom", 0.22),
		}, 1 - bf)
	elseif W < Fitout.SMALL_HOME then
		-- the smaller homes: living room and kitchen at the front, the bedroom and the bathroom behind, in one of four
		-- arrangements
		local v = pick(id, 4)
		local living = room("living", "Living Room", "living_small", 0.55)
		local kitchen = room("kitchen", "Kitchen", "kitchen_small", 0.45)
		-- (the pocket house, the shallowest, gives its bedroom more of the back so the desk computer fits beside the bed)
		local wide = ctx.lot.type == "shelter_house"
		local bed = room("bedroom", "Bedroom", "bedroom", if wide then 0.7 else 0.6)
		local bath = bathroom("bath", if wide then 0.3 else 0.4)
		local front = if v % 2 == 1 then { living, kitchen } else { kitchen, living }
		local back = if v <= 2 then { bed, bath } else { bath, bed }
		tpl = Fitout.rows(id, W, D, front, back, 0.52)
	else
		local v = pick(id, 4)
		local bw = math.max(0.2, Fitout.RESTROOM_MIN / W)
		if v == 1 then -- bungalow
			tpl = Fitout.rows(id, W, D, {
				room("living", "Living Room", "living", 0.6),
				room("kitchen", "Kitchen", "kitchen", 0.4),
			}, {
				room("bedroom", "Bedroom", "bedroom", 0.45),
				bathroom("bath", bw),
				room("den", "Den", "den", 0.35),
			}, 0.5)
		elseif v == 2 then -- cottage
			tpl = Fitout.rows(id, W, D, {
				room("living", "Living Room", "living", 0.55),
				room("kitchen", "Kitchen", "kitchen", 0.45),
			}, {
				room("bedroom", "Bedroom", "bedroom", 0.48),
				bathroom("bath", bw),
				room("pantry", "Pantry", "pantry", 0.3),
			}, 0.55)
		elseif v == 3 then -- brick: a hall between the living room and the kitchen
			if W >= 40 then
				tpl = Fitout.rows(id, W, D, {
					room("living", "Living Room", "living", 0.4),
					room("hall", "Hall", "hall", 0.2),
					room("kitchen", "Kitchen", "kitchen", 0.4),
				}, {
					room("bedroom", "Bedroom", "bedroom", 0.45),
					bathroom("bath", bw),
					room("study", "Study", "study", 0.35),
				}, 0.6)
			else
				tpl = Fitout.rows(id, W, D, {
					room("living", "Living Room", "living", 0.55),
					room("kitchen", "Kitchen", "kitchen", 0.45),
				}, {
					room("bedroom", "Bedroom", "bedroom", 0.45),
					bathroom("bath", bw),
					room("study", "Study", "study", 0.35),
				}, 0.6)
			end
		else -- Victorian: a hall between the living and the dining room, the kitchen and the bedroom behind
			if W >= 40 then
				tpl = Fitout.rows(id, W, D, {
					room("living", "Living Room", "living", 0.35),
					room("hall", "Hall", "hall", 0.3),
					room("dining", "Dining Room", "dining", 0.35),
				}, {
					room("kitchen", "Kitchen", "kitchen", 0.4),
					bathroom("bath", bw),
					room("bedroom", "Bedroom", "bedroom", 0.4),
				}, 0.55)
			else
				tpl = Fitout.rows(id, W, D, {
					room("living", "Living Room", "living", 0.55),
					room("kitchen", "Kitchen", "kitchen", 0.45),
				}, {
					room("bedroom", "Bedroom", "bedroom", 0.6),
					bathroom("bath", bw),
				}, 0.55)
			end
		end
	end
	Fitout.showers(tpl, W, D)
	homePins(tpl)
	return tpl
end

-- The galleria (mall): the atrium down the middle the whole depth, three shops on each side (its own lots inside it,
-- by name), restrooms in the front ends of the side rows and store rooms in the back ends.
local function galleria(ctx: Spec.LotCtx): { [string]: any }
	local W, D, f = ctx.W, ctx.D, ctx.frame
	local shops = {}
	for _, l in Lots do
		if l.type == "mall_shop" then
			local dx, dz = l.x - ctx.lot.x, l.z - ctx.lot.z
			local mx, mz = dx * f.c - dz * f.s, dx * f.s + dz * f.c
			if math.abs(mx) < W / 2 and math.abs(mz) < D / 2 then
				table.insert(shops, { lot = l, fx = mx / W + 0.5, fz = 0.5 - mz / D })
			end
		end
	end
	local a0, a1 = 0.5 - 32.5 / W, 0.5 + 32.5 / W
	local endF = 15 / D
	local rowF = (1 - 2 * endF) / 3
	local rooms = { { id = "atrium", name = "Atrium", kind = "foyer", rect = { round(a0), round(a1), 0, 1 } } }
	local doors = {
		{ id = "front", a = "atrium", b = "outside", at = { 0.5, 1 }, width = Fitout.FRONT_U, lockable = true },
	}
	for s, side in { { 0, a0, a0 }, { a1, 1, a1 } } do
		local x0, x1, wallX = round(side[1]), round(side[2]), round(side[3])
		local tag = if s == 1 then "l" else "r"
		table.insert(
			rooms,
			{ id = "restroom_" .. tag, name = "Restrooms", kind = "restroom", rect = { x0, x1, round(1 - endF), 1 } }
		)
		table.insert(
			rooms,
			{ id = "store_" .. tag, name = "Store Room", kind = "storeroom", rect = { x0, x1, 0, round(endF) } }
		)
		table.insert(doors, {
			id = "atrium_restroom_" .. tag,
			a = "atrium",
			b = "restroom_" .. tag,
			at = { wallX, round(1 - endF / 2) },
			width = Fitout.DOOR_U,
			lockable = true,
		})
		table.insert(doors, {
			id = "atrium_store_" .. tag,
			a = "atrium",
			b = "store_" .. tag,
			at = { wallX, round(endF / 2) },
			width = Fitout.DOOR_U,
			lockable = false,
		})
		for k = 1, 3 do
			local z0, z1 = round(endF + (k - 1) * rowF), round(endF + k * rowF)
			local name, kind, rid = "Shop", "shop", `shop_{tag}{k}`
			for _, sh in shops do
				if sh.fx >= side[1] and sh.fx <= side[2] and sh.fz >= z0 and sh.fz <= z1 then
					name = string.match(sh.lot.style or "", "^(.-)%s*%(") or name
					rid = "shop_" .. string.gsub(sh.lot.id, "^galleria_shop_", "")
					if FOOD[sh.lot.id] then
						kind = "cafe"
					end
				end
			end
			table.insert(rooms, { id = rid, name = name, kind = kind, rect = { x0, x1, z0, z1 } })
			table.insert(doors, {
				id = "atrium_" .. rid,
				a = "atrium",
				b = rid,
				at = { wallX, round((z0 + z1) / 2) },
				width = Fitout.DOOR_U,
				lockable = true,
			})
		end
	end
	return {
		id = ctx.lot.id,
		wallU = 0.24,
		doorHeightU = 3.5,
		rooms = rooms,
		doors = doors,
		furniture = {},
		defenderSpawn = { room = "atrium", at = { 0.5, 0.5 } },
		burglarEntry = { door = "front" },
		remodelSlots = {},
		squirrelRoutes = {},
	}
end

-- What a lot is fitted out as: its template and the furnishing set.
function Fitout.programme(ctx: Spec.LotCtx): ({ [string]: any }, Interior.Options)
	local t: string = ctx.lot.type
	local W, D, id = ctx.W, ctx.D, ctx.lot.id
	if HOME_TYPES[t] then
		return home(ctx),
			{
				building = "house",
				tones = HOME_TONES[pick(id, 4)],
				plinth = true,
				homeDesk = true,
				-- (a small home's bedroom has no room for it: the desk computer stands in the living room)
				deskRoom = if W < Fitout.SMALL_HOME and W < 120 then "living" else nil,
			}
	end
	local opts: Interior.Options = { building = t, tones = "bungalow", plinth = true, homeDesk = false }
	if t == "mall" then
		opts.tones = "cottage"
		return galleria(ctx), opts
	end
	local small = W < 40
	local back = math.max(Fitout.BACK_MIN, math.min(D * 0.38, 26))
	local ff = 1 - back / D
	local kind = if t == "restaurant"
			or t == "restaurant_icecream"
			or FOOD[id]
		then "cafe"
		elseif t == "shop" then "office"
		elseif t == "chapel_crypt" then "chapel"
		elseif t == "storage_units" then "storage"
		elseif t == "quay_building" then (if pick(id, 2) == 1 then "shop" else "office")
		else "shop"
	if kind == "cafe" then
		opts.tones = "brick"
		local name = if t == "restaurant_icecream" then "Ice Cream Parlour" else "Dining Room"
		if D < Fitout.TINY then
			-- the ice cream parlours: the parlour and its restroom side by side
			return Fitout.rows(id, W, D, { room("dining", name, "parlour", 0.6), restroom("restroom", 0.4) }, {}, 1),
				opts
		end
		local backs = { room("kitchen", "Kitchen", "galley", 0.6), restroom("restroom", 0.2) }
		if not small then
			table.insert(backs, restroom("restroom2", 0.2))
		end
		return Fitout.rows(id, W, D, { room("dining", name, "cafe") }, backs, ff), opts
	elseif kind == "office" then
		opts.tones = "police"
		local backs = { room("meeting", "Meeting Room", "meeting", 0.5), restroom("restroom", 0.2) }
		if W >= 60 then
			table.insert(backs, 1, room("break", "Break Room", "staff", 0.3))
			table.insert(backs, restroom("restroom2", 0.2))
		end
		return Fitout.rows(id, W, D, { room("office", "Office", "office") }, backs, ff), opts
	elseif kind == "chapel" then
		opts.tones = "victorian"
		return Fitout.rows(id, W, D, { room("chapel", "Chapel", "chapel") }, {
			room("vestry", "Vestry", "office", 0.6),
			restroom("restroom", 0.25),
		}, ff),
			opts
	elseif kind == "storage" then
		opts.tones = "police"
		return Fitout.rows(id, W, D, {
			room("units_w", "Storage Units", "storeroom", 0.4),
			room("office", "Office", "office", 0.2),
			room("units_e", "Storage Units", "storeroom", 0.4),
		}, {
			room("units_back_w", "Storage Units", "storeroom", 0.42),
			room("break", "Break Room", "staff", 0.12),
			restroom("restroom", 0.06),
			room("units_back_e", "Storage Units", "storeroom", 0.4),
		}, 0.55),
			opts
	end
	-- a shop or a fuel station's shop
	local backs = { room("back", "Back Room", "storeroom", 0.6), restroom("restroom", 0.25) }
	return Fitout.rows(id, W, D, { room("shop", "Shop", "shop") }, backs, ff), opts
end

-- The floor's height above the seat: the plinth's (Interior.PLINTH_TOP), or higher where the ground under the
-- building or on the way to its front door stands higher (a building is seated at the height of its centre, so on
-- a slope the ground comes up into it): FLOOR_CLEAR over the highest ground there, sampled every FLOOR_STEP studs.
Fitout.FLOOR_CLEAR = 0.2
Fitout.FLOOR_STEP = 1.5
function Fitout.floorTop(ctx: Spec.LotCtx): number
	local W, D, f = ctx.W, ctx.D, ctx.frame
	local top = -math.huge
	local nx, nz = math.ceil(W / Fitout.FLOOR_STEP), math.ceil((D + 4) / Fitout.FLOOR_STEP)
	for i = 0, nx do
		for j = 0, nz do
			local mx = -W / 2 + W * i / nx
			local mz = -D / 2 - 4 + (D + 4) * j / nz
			local x, _, z = Geometry.point(f, mx, 0, mz)
			top = math.max(top, Height.at(x, z))
		end
	end
	return math.max(Interior.PLINTH_TOP, top - ctx.seat + Fitout.FLOOR_CLEAR)
end

-- Fits the lot out (Builders/Interior.fit) and draws what Building.plan draws round a body that Interior does not:
-- the sign.
function Fitout.build(ctx: Spec.LotCtx)
	local tpl, opts = Fitout.programme(ctx)
	-- the street door as wide as Building.door made it (so the windows beside it stand where they stood); a home's
	-- no wider than a leaf that swings (Shell.SLIDE_MIN)
	for _, d in tpl.doors do
		if d.id == "front" then
			d.width = math.min(if opts.building == "house" then 2.8 else 3, ctx.W * 0.5 / SPU)
		end
	end
	local floorTop = Fitout.floorTop(ctx)
	opts.floorTop = floorTop
	ctx.attributes.FloorTop = floorTop
	Interior.fit(ctx, tpl, opts)
	local eave = Building.heights(ctx)
	local text = ctx.params.sign or ctx.kit.signText
	if text then
		local pal = Building.look(ctx)
		local style = Facade.style(ctx)
		local y = math.min(eave - 1.4, 4.4 * SPU)
		if pal.timber then
			y = math.min(eave * 0.51 - 1.55, 12)
		elseif style.display and eave >= 16 then
			y = math.min(eave - 2.6, 12.2)
			Facade.band(ctx, y, style)
		end
		Building.sign(ctx, text, y)
	end
	ctx.attributes.StreamedInterior = true
end

return Fitout
