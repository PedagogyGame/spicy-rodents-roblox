--!strict
-- ServerScriptService.Server.WorldGen.Builders.Shell
-- Enterable shells for W1 (BUILD_PLAN §3.4, §4.4 #7): floor, exterior walls with door openings,
-- partition walls between adjacent rooms (openings where a door sits), door leaves with a prompt
-- placeholder, room-name volumes and the nav anchor with one Attachment per room-graph node.
-- A doorway is a real opening and its leaf never collides (attributes Auto, Motion "swing" | "slide",
-- SlideSign, SlideRun; the lot carries AutoDoors = how many): each client opens the leaves near it as a
-- body comes up (Shared/World/DoorMotion, Client/Render/DoorView). WorldGen/EnterCheck walks a body
-- from every exterior door to every room on the plan.
-- Shared by Builders/Interior (FRB houses) and Builders/Programme (Hospital, PoliceStation).
-- Exterior doors get their surround, steps and canopy from Builders/Facade; interior leaves a knob.
--   avoid(ctx, layout) -> door openings per exterior face; grid(ctx, layout) -> the window grid (pure)
-- Interface: build(ctx, layout) -> Built { grid (the window grid), partition (thickness) } where layout = { rooms, doors, wallH, partH, doorH, thick, floorTop,
--   roof = "flat" | "none", extras = { { id, kind, room, x, z } } } in model-local studs
--   (rooms: { id, name, x0, x1, z0, z1, exterior? }; doors: { id, a, b, x, z, w, lockable }).
-- Pure (adds PartSpecs/ExtraSpecs to ctx.list).

local Building = require("./Building")
local Facade = require("./Facade")
local RoomGraph = require("../RoomGraph")
local Spec = require("../Spec")

local Shell = {}

local EPS = 1e-3
local PARTITION = { 236, 233, 224 }
local FLOOR = { 160, 152, 140 }
local DOOR = { 120, 86, 60 }

export type Room = {
	id: string,
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	exterior: boolean?,
	kind: string?, -- what the room is for (Builders/Furnish.roomKind); baked as RoomKind
}
export type Door = { id: string, a: string, b: string, x: number, z: number, w: number, lockable: boolean }
export type Layout = {
	rooms: { Room },
	doors: { Door },
	wallH: number,
	partH: number,
	doorH: number,
	thick: number,
	floorTop: number, -- above the seat
	roof: string,
	extras: { { id: string, kind: string, room: string, x: number, z: number } },
	windows: string?, -- "bands" (ribbon windows, hospital) or nil (window grid)
	plainFront: boolean?, -- the building draws its own front entrance surrounds (hospital)
	roofInset: boolean?, -- a flat roof slab sits inside the walls, its top at wallH (the walls' faces reach the eave)
	windowSpan: { number }?, -- { base, top } of the window grid above the seat (default floorTop, wallH)
	plinth: boolean?, -- the floor is the building's stone plinth, from the seat up to floorTop under the whole footprint
	-- (Builders/Fitout: one part for both, where Building.dress draws a plinth and Shell a floor)
	-- a storey above the ground floor (Builders/Condo): no floor, outer walls, roof or windows here (the building
	-- draws its slab, and its ground storey the shell), only what stands inside on floorTop
	upper: boolean?,
	links: { Door }?, -- room-graph links that are no doorway (a storey's stairs, to "outside": the floor below)
}

-- What Shell.build hands back to the interior dressing (Builders/Furnish).
export type Built = { grid: { Facade.Win }, partition: number }

-- One straight wall along local X (axis "x", at mz = fixed) or local Z (axis "z", at mx = fixed), from
-- `a` to `b`, with openings { c, w } (door centre and width along the wall) and a lintel over each.
local function wall(
	ctx: Spec.LotCtx,
	name: string,
	axis: string,
	fixed: number,
	a: number,
	b: number,
	gaps: { Facade.Gap },
	y0: number,
	h: number,
	doorH: number,
	t: number,
	color: { number }
)
	table.sort(gaps, function(g1, g2)
		return g1.c < g2.c
	end)
	local pieces: { { number } } = {}
	local cur = a
	for _, g in gaps do
		local g0, g1 = g.c - g.w / 2, g.c + g.w / 2
		if g0 > cur + EPS then
			table.insert(pieces, { cur, g0, 0, h })
		end
		if h > doorH + EPS then
			table.insert(pieces, { math.max(g0, a), math.min(g1, b), doorH, h }) -- lintel
		end
		cur = math.max(cur, g1)
	end
	if b > cur + EPS then
		table.insert(pieces, { cur, b, 0, h })
	end
	for i, p in pieces do
		local len, mid = p[2] - p[1], (p[1] + p[2]) / 2
		local ph, py = p[4] - p[3], y0 + (p[3] + p[4]) / 2
		local opts = { color = color, material = if ctx.palette then ctx.palette.material else nil, role = "Wall" }
		if axis == "x" then
			ctx.list:add(ctx.frame, `{name}_{i}`, mid, py, fixed, len, ph, t, opts)
		else
			ctx.list:add(ctx.frame, `{name}_{i}`, fixed, py, mid, t, ph, len, opts)
		end
	end
end

-- How a leaf opens (Shared/World/DoorMotion; each client moves the doors near its camera): it swings
-- about its hinge edge, or, when it is wide and the wall beside it is long enough to take it, slides
-- along the wall into it (`sign` along the leaf's local X, `run` studs).
export type Motion = { kind: string, sign: number, run: number }

-- A leaf wider than this slides: a 10 to 22 st leaf swinging through a room reads as a barn gate, and
-- the hospital's and the station's doors are that wide. House doors (4.5 to 6.5 st) swing.
Shell.SLIDE_MIN = 7

local function doorLeaf(
	ctx: Spec.LotCtx,
	d: Door,
	axis: string,
	y0: number,
	doorH: number,
	t: number,
	interior: boolean,
	motion: Motion
)
	local attrs: Spec.Attrs = {
		DoorId = d.id,
		ServerOwned = true,
		Lockable = d.lockable,
		Open = false,
		Locked = false,
		RoomA = d.a,
		RoomB = d.b,
		-- an auto door: it opens for whoever comes near and never stops a body
		Auto = true,
		Motion = motion.kind,
		SlideSign = motion.sign,
		SlideRun = motion.run,
	}
	local name = "Door_" .. d.id
	local leafT = math.max(t * 0.5, 0.2)
	-- size along the wall in local X so the part's local Z is the door normal (DoorReach, Doors).
	-- The doorway is a real opening in the wall and the leaf does not collide (owner 2026-11-11:
	-- "rooms cannot be entered yet"): a kinematic body tests walls with an overlap query, so a solid
	-- leaf was a wall until a server door service that does not exist opened it.
	ctx.list:add(ctx.frame, name, d.x, y0 + doorH / 2, d.z, d.w, doorH, leafT, {
		yaw = if axis == "z" then math.pi / 2 else 0,
		color = if ctx.palette then ctx.palette.door else DOOR,
		material = "Wood",
		canCollide = false,
		castShadow = true,
		role = "Door",
		attrs = attrs,
	})
	ctx.list:extra({
		kind = "Prompt",
		part = name,
		name = "Prompt",
		action = "Open",
		offset = { 0, 0, 0 },
		attrs = { Placeholder = true } :: Spec.Attrs,
	})
	if interior then
		-- one round knob through the leaf serves both rooms; it turns with the door (Doors.followers)
		local off = d.w / 2 - 0.6 -- toward the leaf's free edge (its local +X; the hinge is on -X)
		local kx, kz = d.x + off, d.z
		if axis == "z" then
			kx, kz = d.x, d.z - off
		end
		local opts: Spec.Opts = {
			shape = "Ball",
			color = { 182, 154, 83 },
			material = "Metal",
			canCollide = false,
			canQuery = false,
			castShadow = false,
			role = "Trim",
			attrs = { DoorOf = d.id } :: Spec.Attrs,
		}
		if motion.kind == "slide" then
			-- a sliding leaf has a flat pull, thinner than the wall it runs into: a round knob would
			-- travel along the wall as a brass bump on both of its faces
			opts.shape = nil
			opts.yaw = if axis == "z" then math.pi / 2 else 0
			ctx.list:add(ctx.frame, name .. "_Knob", kx, y0 + 3.9, kz, 0.24, 1.5, leafT + 0.1, opts)
		else
			ctx.list:add(ctx.frame, name .. "_Knob", kx, y0 + 3.5, kz, 0.56, 0.56, 0.56, opts)
		end
	end
end

-- Door openings on each exterior face ("F", "B", "L", "R"): what the windows keep clear of.
function Shell.avoid(ctx: Spec.LotCtx, L: Layout): { [string]: { Facade.Gap } }
	local W, D, t = ctx.W, ctx.D, L.thick
	local out: { [string]: { Facade.Gap } } = { F = {}, B = {}, L = {}, R = {} }
	for _, d in L.doors do
		local gap = { c = d.x, w = d.w, top = L.floorTop + L.doorH }
		if math.abs(d.z + D / 2) <= t + EPS then
			table.insert(out.F, gap)
		elseif math.abs(d.z - D / 2) <= t + EPS then
			table.insert(out.B, gap)
		elseif math.abs(d.x + W / 2) <= t + EPS then
			gap.c = d.z
			table.insert(out.L, gap)
		elseif math.abs(d.x - W / 2) <= t + EPS then
			gap.c = d.z
			table.insert(out.R, gap)
		end
	end
	return out
end

-- The window grid Shell.build will draw on the exterior walls (none for ribbon windows). Pure: the
-- interior dressing reads it before the shell is built.
function Shell.grid(ctx: Spec.LotCtx, L: Layout): { Facade.Win }
	if L.windows == "bands" then
		return {}
	end
	local span = L.windowSpan or { L.floorTop, L.wallH }
	return Facade.windowGrid(ctx, span[1], span[2], Shell.avoid(ctx, L), Facade.style(ctx), nil)
end

function Shell.build(ctx: Spec.LotCtx, L: Layout): Built
	local W, D, t = ctx.W, ctx.D, L.thick
	local pal = Building.look(ctx)
	local WALL = pal.wall
	local y0 = L.floorTop
	-- (an upper storey has no floor here: Builders/Condo draws its slab)
	if L.plinth and not L.upper then
		ctx.list:add(ctx.frame, "Floor", 0, y0 / 2, 0, W, y0, D, {
			color = Building.PLINTH,
			role = "Floor",
			material = "Concrete",
			castShadow = false,
		})
	elseif not L.upper then
		ctx.list:add(
			ctx.frame,
			"Floor",
			0,
			y0 - 0.2,
			0,
			W,
			0.4,
			D,
			{ color = FLOOR, role = "Floor", material = "Concrete" }
		)
	end

	-- doors onto each wall line
	local function gapsOn(axis: string, fixed: number, tol: number, a: number, b: number): { Facade.Gap }
		local out = {}
		for _, d in L.doors do
			local onLine = if axis == "x" then math.abs(d.z - fixed) <= tol else math.abs(d.x - fixed) <= tol
			local along = if axis == "x" then d.x else d.z
			if onLine and along >= a - EPS and along <= b + EPS then
				table.insert(out, { c = along, w = d.w, top = y0 + L.doorH })
			end
		end
		return out
	end

	-- exterior walls, inside the footprint
	local h = L.wallH
	local avoid = Shell.avoid(ctx, L)
	local grid: { Facade.Win } = {}
	if not L.upper then
		wall(
			ctx,
			"WallFront",
			"x",
			-D / 2 + t / 2,
			-W / 2,
			W / 2,
			gapsOn("x", -D / 2, t + EPS, -W / 2, W / 2),
			y0,
			h - y0,
			L.doorH,
			t,
			WALL
		)
		wall(
			ctx,
			"WallBack",
			"x",
			D / 2 - t / 2,
			-W / 2,
			W / 2,
			gapsOn("x", D / 2, t + EPS, -W / 2, W / 2),
			y0,
			h - y0,
			L.doorH,
			t,
			WALL
		)
		wall(
			ctx,
			"WallLeft",
			"z",
			-W / 2 + t / 2,
			-D / 2 + t,
			D / 2 - t,
			gapsOn("z", -W / 2, t + EPS, -D / 2, D / 2),
			y0,
			h - y0,
			L.doorH,
			t,
			WALL
		)
		wall(
			ctx,
			"WallRight",
			"z",
			W / 2 - t / 2,
			-D / 2 + t,
			D / 2 - t,
			gapsOn("z", W / 2, t + EPS, -D / 2, D / 2),
			y0,
			h - y0,
			L.doorH,
			t,
			WALL
		)
		if L.roof == "flat" and L.roofInset then
			ctx.list:add(ctx.frame, "Roof", 0, h - 0.3, 0, W - 2 * t, 0.6, D - 2 * t, {
				color = pal.roof,
				material = pal.roofMaterial,
				role = "Roof",
			})
		elseif L.roof == "flat" then
			ctx.list:add(
				ctx.frame,
				"Roof",
				0,
				h + 0.3,
				0,
				W,
				0.6,
				D,
				{ color = pal.roof, material = pal.roofMaterial, role = "Roof" }
			)
		end
		-- windows on the exterior walls, clear of the door openings; plinth, cornice, chimney
		if L.windows == "bands" then
			Building.bands(ctx, y0, h, avoid)
		else
			local span = L.windowSpan or { y0, h }
			grid = Building.windows(ctx, span[1], span[2], avoid)
		end
	end

	-- what follows stands inside the shell (Spec.PartSpec.inside), but the exterior doors and their surrounds
	local wasInside = ctx.list.inside
	ctx.list.inside = true
	-- partitions between adjacent interior rooms
	local inner: { Room } = {}
	for _, r in L.rooms do
		if not r.exterior then
			table.insert(inner, r)
		end
	end
	local pt = math.max(t * 0.6, 0.3)
	local n = 0
	for i = 1, #inner do
		local A = inner[i]
		for j = i + 1, #inner do
			local B = inner[j]
			-- shared vertical edge (constant x)
			for _, pair in { { A.x1, B.x0 }, { A.x0, B.x1 } } do
				if math.abs(pair[1] - pair[2]) <= EPS then
					local z0, z1 = math.max(A.z0, B.z0), math.min(A.z1, B.z1)
					if z1 - z0 > EPS and math.abs(pair[1]) < W / 2 - t then
						n += 1
						local zz0, zz1 = math.max(z0, -D / 2 + t), math.min(z1, D / 2 - t)
						wall(
							ctx,
							`Part{n}`,
							"z",
							pair[1],
							zz0,
							zz1,
							gapsOn("z", pair[1], EPS, zz0, zz1),
							y0,
							L.partH,
							L.doorH,
							pt,
							PARTITION
						)
					end
				end
			end
			-- shared horizontal edge (constant z)
			for _, pair in { { A.z1, B.z0 }, { A.z0, B.z1 } } do
				if math.abs(pair[1] - pair[2]) <= EPS then
					local x0, x1 = math.max(A.x0, B.x0), math.min(A.x1, B.x1)
					if x1 - x0 > EPS and math.abs(pair[1]) < D / 2 - t then
						n += 1
						local xx0, xx1 = math.max(x0, -W / 2 + t), math.min(x1, W / 2 - t)
						wall(
							ctx,
							`Part{n}`,
							"x",
							pair[1],
							xx0,
							xx1,
							gapsOn("x", pair[1], EPS, xx0, xx1),
							y0,
							L.partH,
							L.doorH,
							pt,
							PARTITION
						)
					end
				end
			end
		end
	end

	-- door leaves on their wall line. They never collide and each client opens the ones near it
	-- (Shared/World/DoorMotion, Client/Render/DoorView); Doors.luau can still pose one from the server.
	local placed: { { d: Door, dd: Door, axis: string, exterior: boolean, lo: number, hi: number } } = {}
	local roomById: { [string]: Room } = {}
	for _, r in L.rooms do
		roomById[r.id] = r
	end
	for _, d in L.doors do
		local onX = math.abs(math.abs(d.z) - D / 2) <= t + EPS
		local onZ = math.abs(math.abs(d.x) - W / 2) <= t + EPS
		local axis = "x"
		local dd = table.clone(d)
		-- the stretch of wall the doorway is cut in (along the wall)
		local lo, hi = -W / 2, W / 2
		if onX then
			dd.z = if d.z < 0 then -D / 2 + t / 2 else D / 2 - t / 2
		elseif onZ then
			axis = "z"
			dd.x = if d.x < 0 then -W / 2 + t / 2 else W / 2 - t / 2
			lo, hi = -D / 2 + t, D / 2 - t
		else
			-- interior door: on the shared edge of its two rooms
			local A, B = roomById[d.a], roomById[d.b]
			if A and (math.abs(d.x - A.x0) <= EPS or math.abs(d.x - A.x1) <= EPS) then
				axis = "z"
			end
			if A and B then
				if axis == "z" then
					lo, hi = math.max(A.z0, B.z0, -D / 2 + t), math.min(A.z1, B.z1, D / 2 - t)
				else
					lo, hi = math.max(A.x0, B.x0, -W / 2 + t), math.min(A.x1, B.x1, W / 2 - t)
				end
			end
		end
		table.insert(placed, { d = d, dd = dd, axis = axis, exterior = onX or onZ, lo = lo, hi = hi })
	end
	for _, pl in placed do
		local d, dd, axis, exterior = pl.d, pl.dd, pl.axis, pl.exterior
		local onX = exterior and axis == "x"
		-- room for the leaf to slide: the wall beside the doorway, as far as its end or the next doorway
		local along = if axis == "x" then dd.x else dd.z
		local fixed = if axis == "x" then dd.z else dd.x
		local lo, hi = pl.lo, pl.hi
		for _, o in placed do
			if o ~= pl and o.axis == axis then
				local oFixed = if axis == "x" then o.dd.z else o.dd.x
				local oAlong = if axis == "x" then o.dd.x else o.dd.z
				if math.abs(oFixed - fixed) <= t + EPS then
					if oAlong > along then
						hi = math.min(hi, oAlong - o.d.w / 2)
					else
						lo = math.max(lo, oAlong + o.d.w / 2)
					end
				end
			end
		end
		local runHi, runLo = hi - (along + d.w / 2), (along - d.w / 2) - lo
		local motion: Motion = { kind = "swing", sign = 1, run = 0 }
		if d.w > Shell.SLIDE_MIN and math.max(runHi, runLo) >= d.w + 0.2 then
			-- toward the longer stretch of wall; the leaf's local +X is model +X on an x wall and model
			-- -Z on a z wall (it is turned a quarter there)
			local dir = if runHi >= runLo then 1 else -1
			motion = { kind = "slide", sign = dir * (if axis == "x" then 1 else -1), run = d.w }
		end
		ctx.list.inside = not exterior
		doorLeaf(ctx, dd, axis, y0, L.doorH, if exterior then t else pt, not exterior, motion)
		ctx.list.inside = true
		if exterior then
			ctx.list.inside = wasInside
			-- the way in from outside: surround, knob and panels, steps down to the ground, and over the
			-- main entrance the style's canopy
			local face = if onX then (if d.z < 0 then "F" else "B") else (if d.x < 0 then "L" else "R")
			local leafT = math.max(t * 0.5, 0.2)
			Facade.entrance(ctx, {
				name = "Door_" .. d.id,
				doorId = d.id,
				face = face,
				c = if onX then d.x else d.z,
				w = d.w,
				h = L.doorH,
				y0 = y0,
				proud = -(t - leafT) / 2,
				wallTop = h,
				surround = not (L.plainFront and face == "F"),
				canopy = face == "F" and not L.plainFront,
				slide = motion.kind == "slide",
				fitSteps = L.plinth,
			}, Facade.style(ctx))
			ctx.list.inside = true
		end
	end
	ctx.attributes.AutoDoors = #placed

	-- room-name volumes (non-solid, queryable)
	for _, r in L.rooms do
		local hgt = if r.exterior then 4 else L.partH
		ctx.list:add(
			ctx.frame,
			"Room_" .. r.id,
			(r.x0 + r.x1) / 2,
			y0 + hgt / 2,
			(r.z0 + r.z1) / 2,
			r.x1 - r.x0,
			hgt,
			r.z1 - r.z0,
			{
				canCollide = false,
				transparency = 1,
				canQuery = true,
				role = "Room",
				color = { 255, 255, 255 },
				attrs = { RoomId = r.id, RoomName = r.name, Exterior = r.exterior == true, RoomKind = r.kind or "" } :: Spec.Attrs,
			}
		)
	end

	-- nav anchor: one Attachment per room-graph node (room centres, door midpoints, extras)
	local rooms = {}
	for _, r in L.rooms do
		table.insert(rooms, { id = r.id, rect = { r.x0, r.x1, r.z0, r.z1 }, exterior = r.exterior })
	end
	local doors = {}
	for _, d in L.doors do
		table.insert(doors, { id = d.id, a = d.a, b = d.b, at = { d.x, d.z } })
	end
	local NO_LINKS: { Door } = {}
	for _, d in L.links or NO_LINKS do
		table.insert(doors, { id = d.id, a = d.a, b = d.b, at = { d.x, d.z } })
	end
	local extras = {}
	for _, e in L.extras do
		table.insert(extras, { id = e.id, kind = e.kind, room = e.room, at = { e.x, e.z } })
	end
	local graph = RoomGraph.build(rooms, doors, extras)
	ctx.list:add(ctx.frame, "Nav", 0, y0 + 1, 0, 0.2, 0.2, 0.2, {
		canCollide = false,
		transparency = 1,
		role = "Anchor",
		attrs = { NavNodes = #graph.nodes, NavUnreached = #RoomGraph.unreached(graph, "outside") } :: Spec.Attrs,
	})
	for _, node in graph.nodes do
		if node.id ~= "outside" then
			ctx.list:extra({
				kind = "Attachment",
				part = "Nav",
				name = node.id,
				offset = { node.x, 0, node.z },
				attrs = { Kind = node.kind, Links = table.concat(graph.links[node.id], ",") } :: Spec.Attrs,
			})
		end
	end
	ctx.list.inside = wasInside
	return { grid = grid, partition = pt }
end

-- Lot-local programme rect [x0, x1, z0, z1] in HTML units (lz toward the front) -> model-local studs.
function Shell.fromLot(rect: { number }): (number, number, number, number)
	local s = Spec.SPU
	return rect[1] * s, rect[2] * s, -rect[4] * s, -rect[3] * s
end

return Shell
