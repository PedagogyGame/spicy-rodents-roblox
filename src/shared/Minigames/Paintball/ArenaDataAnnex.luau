--!strict
-- ReplicatedStorage.Shared.Minigames.Paintball.ArenaDataAnnex
-- THE SECOND BUILDING (decision D46): the Channel 7 annex, an office block north of the TV station, built from
-- the owner's gametemplate.org plan (ArenaDataAnnexCells: its rooms, corridors, doorways, atrium and two stair
-- cores, cell by cell) in the arena's own language, and joined to the station by four enclosed walkways.
-- OWNED BY THE ARENA LANE. ArenaDataPlan.build() calls add() after the station, so the station's boxes keep
-- their order; the station's north wall is cut for the walkways from BRIDGES.
--
-- THE PLACE. The template's 18 x 10 grid of CELL-stud cells (2.56 m at its own 3.571 studs a metre) lies with its
-- long bar along the station's north face and its stem running north: column c spans x (c - 9) * CELL to
-- (c - 8) * CELL, row r spans z SOUTH - (r + 1) * CELL to SOUTH - r * CELL. The bar (rows 0-3) is 164.5 studs
-- across, the stem (rows 4-9, columns 6-11) 54.8, the whole 91.4 deep. The ground storey is level with the
-- station's (y 0), five storeys of Arena.FLOOR_HEIGHT (the template's ten 5-metre levels would stand 140 studs
-- beside a 70-stud station and blow the part budget: five of them were taken, see ArenaDataAnnexCells), roofed at
-- Arena.HEIGHT like the station.
-- THE PLAN IS ITS OWN MIRROR: every solid at (x, z) has a twin at (-x, z) (the template's own bilateral symmetry,
-- made exact), so the west team's way into the annex is the east team's, mirrored.
--
-- THE LANGUAGE. A wall is 1 thick on a grid line between two rooms (a doorway DOOR_WIDTH wide in the middle of a
-- cell's edge where the template has one, under a lintel at ArenaDataPlan.DOOR); outer walls stand outside the
-- grid, a stair core's walls outside the core. A cell the template leaves to a service pocket or riser is one solid
-- box. Floors are two layers (the ceiling below, the floor on top); the atrium (the template's, columns 7-10 of
-- rows 4-5) is open from the first floor to a glass roof, behind a parapet of low cover (Arena.COVER_HEIGHT: a
-- crouched body behind it is hidden from across the atrium, a standing eye sees over) with a gap to drop through.
-- (The station's rails are its own; the contract's rail rules are the station's.)
-- THE STAIR CORES are the template's two (columns 3-5 and 12-14 of row 2): a switchback of straight flights in two
-- strips inside its walls like the station's (RUN studs, 28 steps of half a stud, a landing at each end), the doorway on each storey
-- at its landing's end (both ends on the ground). In the rooms: at each inner corner of a room in turn a desk (low
-- cover, Arena.COVER_HEIGHT), a filing cabinet (tall) or a desk the other way round, never in a doorway's way; a
-- strip light in the larger rooms.
-- THE WALKWAYS (BRIDGES): on the first and third floors (every other floor), a mirror pair on each, enclosed
-- (floor, walls with a band of glass, roof): from a doorway in the station's north wall to one in the annex's south
-- wall. Nothing else opens: the combined volume (the station, VOLUMES) is sealed, and nobody gets in but through the
-- station's gate.
-- Pure. Interface: add(plan, LOOK) (appends to the plan's lists), VOLUMES (the annex's and the walkways' air, as
--   Arena.Room), FOOT (the plinth's outline), BRIDGES, CELL, SOUTH, RUN, DOOR_WIDTH, BRIDGE_HEIGHT, NAME, colX(c),
--   rowZ(r), cellAt(storey, x, z) -> the plan's cell there ("." outside the grid)

local Arena = require("./Arena")
local Cells = require("./ArenaDataAnnexCells")

local Annex = {}

export type Sign = {
	box: number,
	face: string,
	text: string,
	tone: string,
	at: { number }?,
	w: number?,
	h: number?,
	bg: string?,
}
export type Lamp = { box: number, range: number, brightness: number, tone: string }
export type Flight = { f: number, side: number, dir: number, z: number, x: number?, reach: number? }
export type Doorway = { level: number, ax: number, az: number, bx: number, bz: number }
-- what add() writes into (ArenaDataPlan.Plan has all of these)
export type Into = {
	boxes: { number },
	kinds: { number },
	looks: { number },
	ramps: { Arena.Ramp },
	flights: { Flight },
	doorways: { Doorway },
	signs: { Sign },
	lamps: { Lamp },
}
export type Bridge = {
	level: number,
	side: number, -- -1 west, 1 east
	x0: number, -- the walkway's air, x0..x1 across
	x1: number,
	z0: number, -- from the annex's south wall
	z1: number, -- to the station's north wall
	door: number, -- the middle of its doorway in the station's north wall (x)
	annexDoor: number, -- and of the one in the annex's south wall
}

Annex.CELL = Cells.CELL
Annex.SOUTH = -79 -- z of the annex grid's face towards the station (its outer wall is z -79 .. -78)
Annex.RUN = 3 * Cells.CELL - 9 -- a flight: the core's length less a 4.5-stud landing at each end
Annex.DOOR_WIDTH = 6
Annex.BRIDGE_HEIGHT = 10 -- the walkway's air, floor to roof
Annex.NAME = "WBLW 7 ANNEX"
local DOOR = 8 -- ArenaDataPlan.DOOR (pinned equal by the arena spec)
local C = Cells.CELL
local H = Arena.FLOOR_HEIGHT
local FLOORS = Arena.FLOORS
local COLS, ROWS = Cells.COLS, Cells.ROWS
local MID = COLS // 2 -- the axis is the west edge of this column

function Annex.colX(c: number): number
	return (c - MID) * C
end

function Annex.rowZ(r: number): number
	return Annex.SOUTH - r * C
end

-- the walkways: first and third floors, a pair of mirror twins on each. (Placed where the station's first floor
-- is open along its north wall and the third floor's tape shelving leaves a gap; the annex's end is in the room of
-- the bar's seventh column.)
local bridges: { Bridge } = {}
for _, level in { 1, 3 } do
	for _, side in { -1, 1 } do
		table.insert(bridges, {
			level = level,
			side = side,
			x0 = math.min(side * 19.5, side * 28.5),
			x1 = math.max(side * 19.5, side * 28.5),
			z0 = Annex.SOUTH + 1,
			z1 = -Arena.HALF - 1,
			door = side * 24.5,
			annexDoor = side * 23,
		})
	end
end
Annex.BRIDGES = table.freeze(bridges)

-- the air of the combined volume beyond the station: the bar, the stem, the four walkways
do
	local volumes: { Arena.Room } = {
		{
			minX = Annex.colX(0),
			minY = 0,
			minZ = Annex.rowZ(4),
			maxX = Annex.colX(COLS),
			maxY = Arena.HEIGHT,
			maxZ = Annex.rowZ(0),
		},
		{
			minX = Annex.colX(6),
			minY = 0,
			minZ = Annex.rowZ(ROWS),
			maxX = Annex.colX(12),
			maxY = Arena.HEIGHT,
			maxZ = Annex.rowZ(4),
		},
	}
	for _, b in bridges do
		-- (through the two walls it joins, so that a body in either doorway is in the volume)
		table.insert(volumes, {
			minX = b.x0,
			minY = b.level * H,
			minZ = b.z0 - 1,
			maxX = b.x1,
			maxY = b.level * H + Annex.BRIDGE_HEIGHT,
			maxZ = b.z1 + 1,
		})
	end
	Annex.VOLUMES = table.freeze(volumes)
end

-- THE FOOT: the plinth the annex stands on, from its ground storey down to the ground, a stud and a half round its
-- outer walls: the bar's and the stem's { x0, z0, x1, z1 } in the arena frame. tools/games/paintball/arena/PartList
-- draws it; World/WalkWay boxes it for the town's walkers (it is outside the venue's footprint).
Annex.FOOT = table.freeze({
	table.freeze({ Annex.colX(0) - 1.5, Annex.rowZ(4) - 1.5, Annex.colX(COLS) + 1.5, Annex.SOUTH + 1.5 }),
	table.freeze({ Annex.colX(6) - 1.5, Annex.rowZ(ROWS) - 1.5, Annex.colX(12) + 1.5, Annex.rowZ(4) - 1.5 }),
})

local function cellOf(storey: number, c: number, r: number): string
	local s = Cells.storeys[storey + 1]
	if s == nil or c < 0 or c >= COLS or r < 0 or r >= ROWS then
		return "."
	end
	return string.sub(s.rows[r + 1], c + 1, c + 1)
end

function Annex.cellAt(storey: number, x: number, z: number): string
	return cellOf(storey, math.floor(x / C + MID), math.floor((Annex.SOUTH - z) / C))
end

local function isRoom(ch: string): boolean
	return ch ~= "." and ch ~= "~" and ch ~= "#" and ch ~= "1" and ch ~= "2"
end

-- The cores: '1' (west) and '2' (east), three cells of row 2 each. Even flights climb in the far strip (from the
-- station) towards +x in the west core, odd ones in the near strip back; the east core is the mirror.
local CORE_ROW = 2
local CORE_COLS = { 3, 12 } -- the first column of each
local function coreDir(core: number, f: number): number
	local d = if f % 2 == 0 then 1 else -1
	return if core == 1 then d else -d
end
-- the end (-1 west, 1 east) of a core that a storey's landing is at: the head of the flight that arrives there
local function landingEnd(core: number, storey: number): number
	return coreDir(core, storey - 1)
end

function Annex.add(plan: Into, LOOK: { [string]: number })
	local KIND = Arena.KIND
	local COVER = Arena.COVER_HEIGHT
	local boxes, kinds, looks = plan.boxes, plan.kinds, plan.looks
	local TOP = FLOORS * H
	local X, Z = Annex.colX, Annex.rowZ
	local E = 1e-9
	local function raw(
		kind: number,
		look: string,
		x0: number,
		y0: number,
		z0: number,
		x1: number,
		y1: number,
		z1: number
	): number
		table.insert(boxes, math.min(x0, x1))
		table.insert(boxes, math.min(y0, y1))
		table.insert(boxes, math.min(z0, z1))
		table.insert(boxes, math.max(x0, x1))
		table.insert(boxes, math.max(y0, y1))
		table.insert(boxes, math.max(z0, z1))
		table.insert(kinds, kind)
		table.insert(looks, LOOK[look] or error(`ArenaDataAnnex: no look {look}`))
		return #kinds
	end
	-- a box west of the axis and its mirror twin (both indices); a box across the axis must be its own twin
	local function twin(
		kind: number,
		look: string,
		x0: number,
		y0: number,
		z0: number,
		x1: number,
		y1: number,
		z1: number
	): (number, number)
		local lo, hi = math.min(x0, x1), math.max(x0, x1)
		if hi <= E then
			return raw(kind, look, lo, y0, z0, hi, y1, z1), raw(kind, look, -hi, y0, z0, -lo, y1, z1)
		end
		assert(math.abs(lo + hi) < 1e-6, "ArenaDataAnnex: a box across the axis is its own twin")
		local i = raw(kind, look, lo, y0, z0, hi, y1, z1)
		return i, i
	end
	local function lamp(box: number, range: number, brightness: number, tone: string)
		table.insert(plan.lamps, { box = box, range = range, brightness = brightness, tone = tone })
	end
	-- a doorway's two waypoints, and the mirror's (once for one on the axis)
	local function doorway(level: number, ax: number, az: number, bx: number, bz: number)
		table.insert(plan.doorways, { level = level, ax = ax, az = az, bx = bx, bz = bz })
		if not (math.abs(ax + bx) < E and math.abs(az - bz) < E) then
			table.insert(plan.doorways, { level = level, ax = -ax, az = az, bx = -bx, bz = bz })
		end
	end
	local function ceilingOf(storey: number): number
		return if storey == FLOORS - 1 then H else H - 1
	end

	-- FLOORS AND ROOF. Rectangles of the cells `take` accepts, found on the west half (columns 0..MID-1) row by
	-- row and grown down: one that reaches the axis is drawn across it (its own twin), the others with their twins.
	local function slabs(storey: number, take: (ch: string) -> boolean, look: string, y0: number, y1: number)
		local used: { [number]: boolean } = {}
		for r = 0, ROWS - 1 do
			local c = 0
			while c < MID do
				if used[r * 100 + c] or not take(cellOf(storey, c, r)) then
					c += 1
					continue
				end
				local c1 = c
				while c1 + 1 < MID and not used[r * 100 + c1 + 1] and take(cellOf(storey, c1 + 1, r)) do
					c1 += 1
				end
				local r1 = r
				while r1 + 1 < ROWS do
					local ok = true
					for k = c, c1 do
						if used[(r1 + 1) * 100 + k] or not take(cellOf(storey, k, r1 + 1)) then
							ok = false
							break
						end
					end
					if not ok then
						break
					end
					r1 += 1
				end
				for rr = r, r1 do
					for k = c, c1 do
						used[rr * 100 + k] = true
					end
				end
				local x0 = X(c)
				local x1 = if c1 == MID - 1 then -x0 else X(c1 + 1)
				twin(KIND.slab, look, x0, y0, Z(r1 + 1), x1, y1, Z(r))
				c = c1 + 1
			end
		end
	end
	local FLOOR = 0.4
	local function inside(ch: string): boolean
		return ch ~= "."
	end
	slabs(0, inside, "floor0", -1, 0)
	for storey = 1, FLOORS - 1 do
		local y = storey * H
		local function floored(ch: string): boolean
			return inside(ch) and ch ~= "~" and ch ~= "1" and ch ~= "2"
		end
		slabs(storey, floored, `ceiling{storey - 1}`, y - 1, y - FLOOR)
		slabs(storey, floored, `floor{storey}`, y - FLOOR, y)
	end
	local function roofed(ch: string): boolean
		return inside(ch) and ch ~= "~"
	end
	slabs(FLOORS - 1, roofed, `ceiling{FLOORS - 1}`, TOP, TOP + 1 - FLOOR)
	slabs(FLOORS - 1, roofed, "roof", TOP + 1 - FLOOR, TOP + 1)
	slabs(FLOORS - 1, function(ch: string): boolean
		return ch == "~"
	end, "skylight", TOP, TOP + 1)

	-- THE WALLS, storey by storey. Every cell edge between two different things is one of: "outer" (a room and the
	-- outside: the wall stands outside), "wall" (two rooms: on the line; a doorway where the template has one),
	-- "core" (a core and a room: the wall stands inside the core, from the slab's underside so that no seam shows
	-- between storeys; a doorway at the landing's end), "parapet" (a floor and the atrium: low cover on the floor's
	-- side, cut round any wall that meets it). A run of edges of one kind along one grid line is one wall with its
	-- doorways. `out` is the side of the line the wall stands on: -1 the first cell's (west, or towards the
	-- station), 1 the second's, 0 on the line.
	type Edge = { kind: string, out: number, door: boolean }
	type Run = { kind: string, out: number, from: number, to: number, doors: { number } }
	local nameBox: number? = nil
	for storey = 0, FLOORS - 1 do
		local y = storey * H
		local top = y + ceilingOf(storey)
		local first = #kinds + 1 -- this storey's boxes start here (the parapets are cut round them)
		local parapets: { { number } } = {} -- { x0, z0, x1, z1 } of each, before it is cut
		local doors: { [string]: boolean } = {}
		for _, d in Cells.storeys[storey + 1].doors do
			doors[d] = true
		end
		-- the edge between cell a (west, or nearer the station) and cell b, a vertical one when `across`
		local function edge(a: string, b: string, key: string, across: boolean, bc: number): Edge?
			if a == b or a == "#" or b == "#" then
				return nil -- one room, or a solid cell (its own wall)
			end
			if a == "." or b == "." then
				return { kind = "outer", out = if a == "." then -1 else 1, door = false }
			end
			if a == "~" or b == "~" then
				return { kind = "parapet", out = if a == "~" then 1 else -1, door = false }
			end
			local core = if a == "1" or a == "2" then a elseif b == "1" or b == "2" then b else nil
			if core ~= nil then
				local n = if core == "1" then 1 else 2
				-- a doorway in the core's end walls only: the west one (b is the core's first column), the east one
				-- (a is its last)
				local atEnd = 0
				if across and b == core and bc == CORE_COLS[n] then
					atEnd = -1
				elseif across and a == core and bc == CORE_COLS[n] + 3 then
					atEnd = 1
				end
				local open = atEnd ~= 0 and (storey == 0 or atEnd == landingEnd(n, storey))
				return { kind = "core", out = if a == core then -1 else 1, door = open }
			end
			return { kind = "wall", out = 0, door = doors[key] == true }
		end
		-- dir 1: walls along x, on the grid lines between rows; dir 2: along z, between columns
		for dir = 1, 2 do
			local lines = if dir == 1 then ROWS else COLS
			local along = if dir == 1 then COLS else ROWS
			-- (along z, only the lines west of the axis and the axis itself: the mirror makes the east's)
			local last = if dir == 1 then lines else MID
			for line = 0, last do
				local runs: { Run } = {}
				for k = 0, along - 1 do
					local e: Edge?
					if dir == 1 then
						e = edge(cellOf(storey, k, line - 1), cellOf(storey, k, line), `{k} {line - 1} S`, false, k)
					else
						e = edge(cellOf(storey, line - 1, k), cellOf(storey, line, k), `{line - 1} {k} E`, true, line)
					end
					if e == nil then
						continue
					end
					local run = runs[#runs]
					if run ~= nil and run.kind == e.kind and run.out == e.out and run.to == k then
						run.to = k + 1
					else
						run = { kind = e.kind, out = e.out, from = k, to = k + 1, doors = {} }
						table.insert(runs, run)
					end
					if e.door then
						table.insert(run.doors, k)
					end
				end
				local c = if dir == 1 then Z(line) else X(line)
				local function at(k: number): number
					return if dir == 1 then X(k) else Z(k)
				end
				for _, run in runs do
					local p0, p1 = math.min(at(run.from), at(run.to)), math.max(at(run.from), at(run.to))
					-- across the line: towards a row of higher index is towards -z
					local s = if dir == 1 then -run.out else run.out
					local w0, w1
					if run.kind == "wall" then
						w0, w1 = c - 0.5, c + 0.5
					else
						local thick = if run.kind == "parapet" then 0.5 else 1
						w0, w1 = math.min(c, c + s * thick), math.max(c, c + s * thick)
					end
					if run.kind == "parapet" then
						if dir == 1 then
							table.insert(parapets, { p0, w0, p1, w1 })
						else
							table.insert(parapets, { w0, p0, w1, p1 })
						end
						continue
					end
					-- a wall along x covers the corners it meets: a wall's by half a stud, an outer wall's by its
					-- thickness where the corner is convex (the outside on both sides); a core's stands inside it
					if dir == 1 and run.kind ~= "core" then
						local function grow(k: number): number
							if run.kind == "outer" then
								local inLine = if run.out == -1 then line - 1 else line
								return if cellOf(storey, k, inLine) == "." then 1 else 0
							end
							return 0.5
						end
						p0 -= grow(run.from - 1)
						p1 += grow(run.to)
					end
					local look = if run.kind == "outer"
						then "shell"
						elseif run.kind == "core" then "core"
						else `wall{storey}`
					local function piece(a: number, b: number, h0: number, h1: number): number?
						if b - a < 1e-6 then
							return nil
						end
						local x0, x1, z0, z1
						if dir == 1 then
							x0, x1, z0, z1 = a, b, w0, w1
						else
							x0, x1, z0, z1 = w0, w1, a, b
						end
						if x0 >= -E and x1 > E then
							return nil -- east of the axis: made as a west one's twin
						end
						return (twin(KIND.wall, look, x0, h0, z0, x1, h1, z1))
					end
					local h0 = if run.kind == "outer" or (run.kind == "core" and storey > 0) then y - 1 else y
					local h1 = if run.kind == "outer" then (if storey == FLOORS - 1 then TOP + 1 else top) else top
					local centres: { number } = {}
					for _, k in run.doors do
						table.insert(centres, (at(k) + at(k + 1)) / 2)
					end
					if dir == 1 and line == 0 and run.kind == "outer" then
						for _, br in bridges do
							if br.level == storey then
								table.insert(centres, br.annexDoor)
							end
						end
					end
					table.sort(centres)
					local cursor = p0
					local half = Annex.DOOR_WIDTH / 2
					local named = storey == FLOORS - 1 and dir == 2 and line == 0
					for _, m in centres do
						local i = piece(cursor, m - half, h0, h1)
						if named and nameBox == nil then
							nameBox = i
						end
						piece(m - half, m + half, y + DOOR, h1)
						if h0 < y then
							piece(m - half, m + half, h0, y) -- the threshold over the slab's edge
						end
						-- a waypoint either side (the mirror's made with it; one on the axis once)
						local off = 2.6 + (w1 - w0) / 2
						local mid = (w0 + w1) / 2
						if dir == 1 and m < E then
							doorway(storey, m, mid + off, m, mid - off)
						elseif dir == 2 then
							doorway(storey, mid - off, m, mid + off, m)
						end
						cursor = m + half
					end
					local i = piece(cursor, p1, h0, h1)
					if named and nameBox == nil then
						nameBox = i
					end
				end
			end
		end
		-- the solid cells (service pockets and risers): one box each, floor to ceiling
		for r = 0, ROWS - 1 do
			for c = 0, MID - 1 do
				if cellOf(storey, c, r) == "#" then
					twin(KIND.wall, "core", X(c), y, Z(r + 1), X(c + 1), top, Z(r))
				end
			end
		end
		-- the parapets round the atrium: low cover, cut round every wall of the storey that stands in their way, with
		-- a gap to drop through in the middle of a long side (the far side on odd storeys, the near on even ones)
		local last = #kinds
		for _, p in parapets do
			local alongX = p[3] - p[1] > p[4] - p[2]
			local lo, hi = if alongX then p[1] else p[2], if alongX then p[3] else p[4]
			local cuts: { { number } } = {}
			for i = first, last do
				local k = (i - 1) * 6
				local bx0, bz0, bx1, bz1 = boxes[k + 1], boxes[k + 3], boxes[k + 4], boxes[k + 6]
				if bx0 < p[3] - E and bx1 > p[1] + E and bz0 < p[4] - E and bz1 > p[2] + E then
					table.insert(cuts, if alongX then { bx0, bx1 } else { bz0, bz1 })
				end
			end
			if alongX then
				local far = p[2] < (Z(4) + Z(6)) / 2
				if far == (storey % 2 == 1) then
					local m = (lo + hi) / 2
					table.insert(cuts, { m - 2, m + 2 })
				end
			end
			table.sort(cuts, function(u: { number }, v: { number }): boolean
				return u[1] < v[1]
			end)
			local cursor = lo
			local function emit(a: number, b: number)
				if b - a < 1 then
					return
				end
				local x0, z0, x1, z1 = p[1], p[2], p[3], p[4]
				if alongX then
					x0, x1 = a, b
				else
					z0, z1 = a, b
				end
				if x0 >= -E and x1 > E then
					return -- the twin of a west one
				end
				twin(KIND.cover, "parapet", x0, y, z0, x1, y + COVER, z1)
			end
			for _, cut in cuts do
				emit(cursor, cut[1])
				cursor = math.max(cursor, cut[2])
			end
			emit(cursor, hi)
		end
	end

	-- THE STAIR CORES (written for the west one; the east is its mirror)
	local RUN = Annex.RUN
	local STEPS = 28
	-- (inside the core's walls: they stand a stud inside its cells)
	local zFar, zMid, zNear = Z(CORE_ROW + 1) + 1, (Z(CORE_ROW + 1) + Z(CORE_ROW)) / 2, Z(CORE_ROW) - 1
	local x0, x1 = X(CORE_COLS[1]) + 1, X(CORE_COLS[1] + 3) - 1
	local cx = (x0 + x1) / 2
	local reach = (RUN / 2 + (x1 - x0) / 2) / 2 -- from the middle of the core to the middle of a landing
	for f = 0, FLOORS - 2 do
		local dir = coreDir(1, f)
		local za, zb = if f % 2 == 0 then zFar else zMid, if f % 2 == 0 then zMid else zNear
		local y0, y1 = f * H, (f + 1) * H
		table.insert(
			plan.ramps,
			{ minX = cx - RUN / 2, minZ = za, maxX = cx + RUN / 2, maxZ = zb, y0 = y0, y1 = y1, axis = "x", dir = dir }
		)
		table.insert(plan.ramps, {
			minX = -cx - RUN / 2,
			minZ = za,
			maxX = -cx + RUN / 2,
			maxZ = zb,
			y0 = y0,
			y1 = y1,
			axis = "x",
			dir = -dir,
		})
		table.insert(plan.flights, { f = f, side = -1, dir = dir, z = (za + zb) / 2, x = cx, reach = reach })
		table.insert(plan.flights, { f = f, side = 1, dir = -dir, z = (za + zb) / 2, x = -cx, reach = reach })
		local run, rise = RUN / STEPS, H / STEPS
		for k = if f == 0 then 1 else 0, STEPS - 1 do
			-- step k from the low end: its top is the ramp's height where the step begins; the ground flight is
			-- solid down to the floor, the others are slabs in the air
			local xa = cx - dir * RUN / 2 + dir * run * k
			local stepTop = y0 + k * rise
			-- (held inside the ramp's own rectangle, against the sums' rounding)
			local a0 = math.max(math.min(xa, xa + dir * run), cx - RUN / 2)
			local a1 = math.min(math.max(xa, xa + dir * run), cx + RUN / 2)
			twin(KIND.step, "step", a0, if f == 0 then 0 else stepTop - 1, za, a1, stepTop, zb)
		end
		-- the landing at the head, across both strips: the foot of the next flight too
		local la, lb = cx + dir * RUN / 2, if dir > 0 then x1 else x0
		twin(KIND.slab, "landing", la, y1 - 1, zFar, lb, y1, zNear)
	end
	-- a bulkhead light in each core on every storey, high over the end its doorway is at
	for storey = 0, FLOORS - 1 do
		local e = if storey == 0 then -1 else landingEnd(1, storey)
		local wx = if e < 0 then x0 else x1
		local a, b =
			twin(KIND.prop, "bulkhead", wx, storey * H + 9.2, zMid - 1.2, wx - e * 0.3, storey * H + 10.2, zMid + 1.2)
		lamp(a, 28, 1.0, "cold")
		lamp(b, 28, 1.0, "cold")
	end

	local fittings = 0
	-- THE ROOMS' FURNITURE: at each inner corner of a room (a grid point whose four cells are all that room), in
	-- turn a desk, a bank of filing cabinets (tall, 6 long), a desk the other way round, cabinets the other way round;
	-- one on the axis is a desk across it. A desk is 5 by
	-- 3: wider than a crouched body every way, so it hides one from straight out whichever face it is behind. A
	-- strip fitting under the ceiling of each room of six cells or more, one in three of them still working.
	for storey = 0, FLOORS - 1 do
		local y = storey * H
		local n = 0
		local lit: { [string]: boolean } = {}
		local size: { [string]: number } = {}
		for r = 0, ROWS - 1 do
			for c = 0, COLS - 1 do
				local ch = cellOf(storey, c, r)
				if isRoom(ch) then
					size[ch] = (size[ch] or 0) + 1
				end
			end
		end
		for r = 1, ROWS - 1 do
			for c = 1, MID do
				local ch = cellOf(storey, c, r)
				if
					not isRoom(ch)
					or cellOf(storey, c - 1, r) ~= ch
					or cellOf(storey, c, r - 1) ~= ch
					or cellOf(storey, c - 1, r - 1) ~= ch
				then
					continue
				end
				local px, pz = X(c), Z(r)
				if c == MID then
					twin(KIND.cover, "desk", -2.5, y, pz - 1.5, 2.5, y + COVER, pz + 1.5)
					continue
				end
				n += 1
				local pick = n % 4
				if pick == 1 then
					twin(KIND.cover, "desk", px - 2.5, y, pz - 1.5, px + 2.5, y + COVER, pz + 1.5)
				elseif pick == 2 then
					twin(KIND.prop, "cabinet", px - 1, y, pz - 3, px + 1, y + 7, pz + 3)
				elseif pick == 3 then
					twin(KIND.cover, "desk", px - 1.5, y, pz - 2.5, px + 1.5, y + COVER, pz + 2.5)
				else
					twin(KIND.prop, "cabinet", px - 3, y, pz - 1, px + 3, y + 7, pz + 1)
				end
				if not lit[ch] and (size[ch] or 0) >= 6 then
					-- (abandoned like the station: one fitting in three still works, dimly; the rest are dead)
					lit[ch] = true
					fittings += 1
					local ceiling = y + ceilingOf(storey)
					local working = fittings % 3 == 1
					local a, b = twin(
						KIND.prop,
						if working then "ceiling_light" else "ceiling_dead",
						px - 3,
						ceiling - 0.4,
						pz - 0.4,
						px + 3,
						ceiling,
						pz + 0.4
					)
					if working then
						local tone = if storey % 2 == 0 then "tired" else "cold"
						lamp(a, 30, 0.9, tone)
						lamp(b, 30, 0.9, tone)
					end
				end
			end
		end
	end

	-- THE WALKWAYS: a floor, walls on it with a band of glass, a roof on them; a strip light inside; a waypoint either
	-- side of the station's doorway (the annex's is with its wall's)
	for _, b in bridges do
		if b.side > 0 then
			continue -- made as the west one's twin
		end
		local y = b.level * H
		local roof = y + Annex.BRIDGE_HEIGHT
		twin(KIND.slab, `floor{b.level}`, b.x0 - 1, y - 1, b.z0, b.x1 + 1, y, b.z1)
		twin(KIND.slab, "roof", b.x0 - 1, roof, b.z0, b.x1 + 1, roof + 1, b.z1)
		for _, w in { { b.x0 - 1, b.x0 }, { b.x1, b.x1 + 1 } } do
			twin(KIND.wall, "shell", w[1], y, b.z0, w[2], y + 3, b.z1)
			twin(KIND.wall, "glass", w[1], y + 3, b.z0, w[2], y + 7, b.z1)
			twin(KIND.wall, "shell", w[1], y + 7, b.z0, w[2], roof, b.z1)
		end
		local mx, mz = (b.x0 + b.x1) / 2, (b.z0 + b.z1) / 2
		local l1, l2 = twin(KIND.prop, "ceiling_light", mx - 0.4, roof - 0.4, mz - 3, mx + 0.4, roof, mz + 3)
		lamp(l1, 20, 0.8, "cold")
		lamp(l2, 20, 0.8, "cold")
		doorway(b.level, b.door, -Arena.HALF + 2.6, b.door, -Arena.HALF - 3.6)
	end

	-- THE NAME, on the annex's west and east walls under the roof
	if nameBox ~= nil then
		local i = nameBox :: number
		local k = (i - 1) * 6
		local nx0, z0, z1 = boxes[k + 1], boxes[k + 3], boxes[k + 6]
		local y, zc = TOP - 3, (z0 + z1) / 2
		table.insert(
			plan.signs,
			{ box = i, face = "-x", text = Annex.NAME, tone = "white", at = { nx0, y, zc }, w = 30, h = 4 }
		)
		table.insert(
			plan.signs,
			{ box = i + 1, face = "+x", text = Annex.NAME, tone = "white", at = { -nx0, y, zc }, w = 30, h = 4 }
		)
	end
end

return Annex
