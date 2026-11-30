--!strict
-- ServerScriptService.Server.WorldGen.Builders.Interior
-- Interior builder (BUILD_PLAN §3.4, §4.4 #7): an interior template from data/interiors/*.json placed
-- inside the real shell of its house (worldgen_core §16: nobody teleports). Rooms are fractional
-- rects of the footprint; the Shell builds the floor, exterior walls with the front and back
-- openings, partitions, server-owned doors, room volumes and the room graph; Builders/Furnish dresses
-- every room for its purpose (the template's own furniture keeps its name, Furniture_<id>, its hide
-- type and a place as near its template spot as the doors allow; the room's recipe adds the rest:
-- floors, wall linings, a ceiling, lights, curtains, pictures). This also adds the hide spots
-- (behind/under/inside), the defender spawn, the burglar entry and the squirrel-route sockets (template
-- routes are W3), then the gable roof on top.
-- Every house has a desk with a computer (the home computer, Shared/World/PlayerHomes): the study's or the den's,
-- else one added to the bedroom (DESK_ROOM).
-- The same assembly fits out every other building (owner D44, Builders/Fitout): a template made for the building
-- (rooms may name their own `kind`), with `Options` for what differs from the FRB homes: the furnishing set
-- (`building`, `tones`), a flat roof at the eave, the floor drawn as the stone plinth, the shop sign, and whether a
-- house's desk computer is added.
-- Interface: build(ctx) (ctx.interior is the template); fit(ctx, tpl, opts); DESK_ROOM. Pure.

local Building = require("./Building")
local Facade = require("./Facade")
local Furnish = require("./Furnish")
local Shell = require("./Shell")
local Spec = require("../Spec")

local Interior = {}

Interior.DESK_ROOM = "bedroom" -- where a house without a study or a den has its desk computer

-- One colour set per home (Furniture.TONES).
local TONES: { [string]: string } = {
	frb_victorian = "victorian",
	frb_bungalow = "bungalow",
	frb_brick = "brick",
	frb_cottage = "cottage",
}

export type Options = {
	building: string, -- Furnish's building ("house": pendant lights and curtains; anything else: panels and blinds)
	tones: string, -- Furniture.TONES
	plinth: boolean, -- the floor is the stone plinth (Shell.Layout.plinth), its top at floorTop (default PLINTH_TOP)
	homeDesk: boolean, -- a house without a study or a den gets the desk computer in its DESK_ROOM
	floorTop: number?, -- above the seat (with plinth)
	deskRoom: string?, -- where homeDesk puts the desk (default DESK_ROOM)
}

Interior.DOOR_MIN = 6.5 -- studs: the lowest a raised floor's street door gets (Building.DOOR_MIN)
Interior.PLINTH_TOP = 0.6 -- the fitted-out floors' least height: a plinth one step high (the way in is one step up)

local function assemble(ctx: Spec.LotCtx, tpl: any, o: Options)
	local W, D, spu = ctx.W, ctx.D, Spec.SPU
	local function mx(fx: number): number
		return (fx - 0.5) * W
	end
	local function mz(fz: number): number
		return -(fz - 0.5) * D
	end
	local rooms: { Shell.Room } = {}
	for _, r in tpl.rooms do
		table.insert(rooms, {
			id = r.id,
			name = r.name,
			x0 = mx(r.rect[1]),
			x1 = mx(r.rect[2]),
			z0 = mz(r.rect[4]),
			z1 = mz(r.rect[3]),
			kind = r.kind or Furnish.roomKind("house", r.id),
		})
	end
	local doors: { Shell.Door } = {}
	for _, d in tpl.doors do
		table.insert(
			doors,
			{ id = d.id, a = d.a, b = d.b, x = mx(d.at[1]), z = mz(d.at[2]), w = d.width * spu, lockable = d.lockable }
		)
	end
	local eave, peak, _kind, alongX = Building.heights(ctx)
	local gable = peak > eave + 0.05
	local floorTop = if o.plinth then o.floorTop or Interior.PLINTH_TOP else (tpl.floorU or 0.13) * spu
	local thick = tpl.wallU * spu
	-- a flat roof is a slab whose top is the eave (where the solid body's top was: roofs are landed on); the FRB
	-- homes' gables only. A fitted-out building's walls rise to the eave round the slab (Shell.Layout.roofInset).
	local wallH = if gable or o.plinth then eave else eave - 0.6
	-- (a raised floor keeps the door's head near where Building.door had it, under the shop bands and hoods)
	local doorH = math.min(tpl.doorHeightU * spu, wallH - floorTop - 0.8)
	if o.plinth then
		doorH = math.min(doorH, math.max(Interior.DOOR_MIN, tpl.doorHeightU * spu + 0.6 - floorTop))
		-- and under the ceiling (a low building: the storage units)
		local partH = if gable then wallH - floorTop else wallH - 0.6 - floorTop
		doorH = math.min(doorH, partH - 0.8)
	end
	local layout: Shell.Layout = {
		rooms = rooms,
		doors = doors,
		wallH = wallH,
		partH = if gable then wallH - floorTop else wallH - 0.6 - floorTop,
		doorH = doorH,
		thick = thick,
		floorTop = floorTop,
		roof = if gable then "none" else "flat",
		extras = {},
		plinth = o.plinth,
		roofInset = o.plinth,
		-- the windows where Building.plan draws them on a solid body (the street sees the same building)
		windowSpan = if o.plinth then { 0.6, eave - 0.6 } else nil,
	}

	-- the rooms are laid out first: the room graph needs to know where the hide spots end up
	local pins: { [string]: { Furnish.Pin } } = {}
	for _, f in tpl.furniture do
		pins[f.room] = pins[f.room] or {}
		table.insert(pins[f.room], {
			id = "Furniture_" .. f.id,
			kind = Furnish.KIT_KIND[f.kit] or "bookshelf",
			x = mx(f.at[1]),
			z = mz(f.at[2]),
			hide = f.hide,
			w = if f.kit == "counter" then math.clamp(f.size[1] * spu, 8, 12) else nil,
			seats = if f.kit == "table" then 6 else nil,
		})
	end
	local infoRooms = {}
	local hasDesk = false
	for _, r in rooms do
		table.insert(infoRooms, { id = r.id, kind = r.kind :: string, x0 = r.x0, x1 = r.x1, z0 = r.z0, z1 = r.z1 })
		hasDesk = hasDesk or r.kind == "study" or r.kind == "den"
	end
	-- every home has a desk computer (owner D30: a player withdraws Spicy Stock Options at their home computer;
	-- Shared/World/PlayerHomes): a house without a study or a den gets the desk in its bedroom
	-- the rooms the desk computer may go in, the first where it fits (a fitted-out home tries the others in turn)
	local deskRooms: { { string }? } = { nil }
	if o.homeDesk and not hasDesk then
		deskRooms = { { o.deskRoom or Interior.DESK_ROOM, "B" } }
		if o.plinth then
			for _, r in { "bedroom", "living", "kitchen" } do
				table.insert(deskRooms, { r, "corner" })
			end
		end
	end
	local function furnish(desk: { string }?): Furnish.Plan
		return Furnish.plan(ctx, {
			building = o.building,
			tones = o.tones,
			rooms = infoRooms,
			doors = doors,
			thick = thick,
			partition = math.max(thick * 0.6, 0.3),
			floorTop = floorTop,
			ceiling = math.min(Furnish.CEILING, layout.partH - 0.5),
			doorH = doorH,
			grid = Shell.grid(ctx, layout),
			pins = pins,
			discs = {},
			extra = if desk then { [desk[1]] = { { kind = "desk", pref = desk[2] } } } else nil,
			retry = true,
		})
	end
	local plan = furnish(deskRooms[1])
	for k = 2, #deskRooms do
		local placed = false
		for _, res in plan.layouts do
			for _, pc in res.placed do
				placed = placed or pc.kind == "desk"
			end
		end
		if placed then
			break
		end
		plan = furnish(deskRooms[k])
	end
	local hides = Furnish.hideSpots(plan)
	for _, h in hides do
		table.insert(
			layout.extras,
			{ id = "hide_" .. string.sub(h.id, 11), kind = "hide", room = h.room, x = h.x, z = h.z }
		)
	end

	Shell.build(ctx, layout)
	if gable then
		Building.roof(ctx, eave, peak, alongX)
		Building.dress(ctx, eave, peak, false, false)
	else
		-- the parapet and coping round the roof slab (Shell's Roof is the deck), as Building.plan draws them
		Building.dress(ctx, eave, peak, true, false)
		Facade.flatRoof(ctx, eave, Facade.style(ctx), false)
	end
	Furnish.emit(ctx, plan)
	for _, h in hides do
		ctx.list:extra({
			kind = "Attachment",
			part = "Nav",
			name = "Hide_" .. string.sub(h.id, 11),
			offset = { h.x, 0, h.z },
			attrs = { HideType = h.hide, Room = h.room } :: Spec.Attrs,
		})
	end
	local ds = tpl.defenderSpawn
	ctx.list:extra({
		kind = "Attachment",
		part = "Nav",
		name = "DefenderSpawn",
		offset = { mx(ds.at[1]), 0, mz(ds.at[2]) },
		attrs = { Room = ds.room },
	})
	for i, r in tpl.squirrelRoutes do
		ctx.list:extra({
			kind = "Attachment",
			part = "Nav",
			name = `SquirrelRoute{i}`,
			offset = { 0, 0, 0 },
			attrs = { RouteKind = r.kind, Slot = r.slot or "", Room = r.room or "", Template = "W3" } :: Spec.Attrs,
		})
	end
	ctx.attributes.Interior = tpl.id
	ctx.attributes.BurglarEntry = tpl.burglarEntry.door
	ctx.attributes.RemodelSlots = table.concat(tpl.remodelSlots, ",")
	ctx.attributes.Enterable = true
	ctx.attributes.EaveY = eave
	ctx.attributes.PeakY = peak
	ctx.attributes.Roof = if gable then "gable" else "flat"
	ctx.attributes.FurnishSkipped = table.concat(plan.skipped, ",")
	ctx.attributes.FurnishUnreached = #plan.unreached
end

function Interior.build(ctx: Spec.LotCtx)
	local tpl = ctx.interior :: any
	assemble(ctx, tpl, { building = "house", tones = TONES[tpl.id] or "bungalow", plinth = false, homeDesk = true })
end

-- Fits a building out with a template made for it (Builders/Fitout).
function Interior.fit(ctx: Spec.LotCtx, tpl: any, o: Options)
	assemble(ctx, tpl, o)
end

return Interior
