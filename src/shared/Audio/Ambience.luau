--!strict
-- ReplicatedStorage.Shared.Audio.Ambience
-- The town and nature ambience above ground (owner D50: "above ground sound should have neighborhood sounds, and
-- sutble ambient nature sounds"), as pure data and pure functions; Client/World/TownAmbience plays it.
-- Two layers, every sound from Roblox's licensed library (ProSoundEffects, creator 7462895450; docs/AUDIO_BUDGET.md
-- "Town and nature ambience" lists each with its library title and length; nothing uploaded, nothing synthesised):
--   * the neighbourhood: a distant lawn mower, a dog far off, kids playing in the distance, a car door, a front door,
--     wind chimes near houses (one-shots), and a far traffic hum near the main roads (a bed). By day; quieter in the
--     evening; nearly silent late at night.
--   * nature: birdsong by day (one-shots) with a dawn chorus round sunrise (a bed), wind in the leaves (a soft bed
--     everywhere, louder by parks and woods, and gusts there), crickets from dusk through the night, frogs by the water
--     and the parks at night, an owl now and then late at night, gulls and gentle waves by the river and the beach.
-- A BED is one looped sound whose level follows the hour and the place, eased slowly; a SHOT is a one-shot played now
-- and then at a plausible point round the listener (a house, a tree, the road, the water), far and soft, with a long,
-- varied gap after it; a long library clip is played as a random stretch of it (`window`), faded in and out.
-- Everything is keyed to the CLOCK HOUR (Shared/Time/Clock's game().hour, through Time/DayCurve), never to real
-- seconds, so the layers follow the day however long it is (D49: 1014 s); only the gaps between shots and the fades
-- are real seconds (pacing, not time of day).
-- The place is a Zone: four weights in [0, 1] round the listener (houses, green, water, road) from the lots, the
-- woods, the river, the beach and the asphalt roads (sources(data) -> newMap(sources) -> zoneAt(map, x, z)).
-- A cue's target at an hour and a place: curve(cue.hours, hour) * clamp(base + sum of its zone weights). Its volume:
-- target * cue.volume * gain(state), never above CEILING (well under the game's effects and music). The state:
-- underground (the storm drains) or in a minigame (and so the paintball arena: nobody outside a match is let into
-- it): silent; indoors: lower and muffled; high up (a tree top, the sky lift, a balloon): fading; under a balloon's
-- burner while riding: ducked.
-- Interface: CEILING, TICK, FADE, ZONE_EASE, INDOOR_EASE, CELL, RADIUS, SATURATE, INDOOR_GAIN, MUFFLE, HIGH, DUCK,
--   MIN_SHOT, CUES ({ [cue]: Cue }), ORDER (cue names, sorted); idTable() -> { [cue or "cue#n"]: id };
--   curve(points, hour) -> number; target(cue, hour, zone) -> number; gain(state) -> number;
--   levels(hour, zone, state) -> { [cue]: volume }; nextGap(cue, target, u) -> seconds;
--   sources(data) -> Sources; newMap(sources) -> Map; zoneAt(map, x, z) -> Zone; centre(map, class, x, z) -> (x, z)?
--   (where a positional bed is heard from); near(map, class, x, z, dmin, dmax, u1, u2) -> (x, z)? (a point of that
--   class at that distance, picked by u1; u2 for the fallback direction)
-- Pure; no side effects on require.

local Height = require("../World/Height")

local Ambience = {}

-- the loudest any ambience Sound is ever set (the game's effects play at 0.2 to 0.7, the lounge's jazz at 0.35)
Ambience.CEILING = 0.12
Ambience.TICK = 0.75 -- real seconds between looks (the engine does nothing between them)
Ambience.FADE = 8 -- real seconds for a bed to go from silent to its full level, or back (a slow crossfade)
Ambience.ZONE_EASE = 5 -- real seconds over which the place the layers follow catches up with the listener
Ambience.INDOOR_EASE = 1.5 -- real seconds for going in or out of a building
Ambience.CELL = 32 -- studs: the map's grid
-- studs round the listener that count for each kind of place, and the weighted count there that reads as "full"
-- (the town's homes stand 150 to 200 studs apart, so a street reads as "among the houses" well before the next one)
Ambience.RADIUS = table.freeze({ houses = 220, green = 140, water = 260, road = 140 })
Ambience.SATURATE = table.freeze({ houses = 2, green = 5, water = 8, road = 4 })
Ambience.INDOOR_GAIN = 0.3 -- what is left indoors (and muffled: MUFFLE)
Ambience.MUFFLE = table.freeze({ high = -20, mid = -8 }) -- dB on the ambience group's equaliser, fully indoors
-- altitude over the ground (studs): full below `from`, `floor` at `to` and above (a balloon, the sky lift)
Ambience.HIGH = table.freeze({ from = 40, to = 160, floor = 0.1 })
Ambience.DUCK = 0.5 -- under a balloon's burner, while riding
Ambience.MIN_SHOT = 0.06 -- a shot whose target is below this is not played (its timer waits)
Ambience.MIN_GAP_TARGET = 0.1 -- gaps stretch as the target falls (1 / target), up to 1 / this

export type Zone = {
	houses: number,
	green: number,
	water: number,
	road: number,
}
export type State = {
	underground: boolean?,
	minigame: boolean?,
	indoor: number?, -- 0 out of doors .. 1 inside
	altitude: number?, -- studs over the ground
	duck: boolean?,
}
export type Cue = {
	layer: string, -- "town" | "nature"
	kind: string, -- "bed" | "shot"
	ids: { string },
	titles: { string }, -- the library titles, as docs/AUDIO_BUDGET.md lists them
	lengths: { number }, -- seconds, from the library
	volume: number, -- Sound.Volume at full target
	hours: { { number } }, -- { hour, level } points round the clock (piecewise linear, wrapping at 24)
	zone: { [string]: number }, -- base and the weights of houses, green, water, road
	gap: { number }?, -- shots: real seconds between, at full target
	window: { number }?, -- shots: play a random stretch this many seconds long of a long clip
	near: string?, -- shots: where it is placed ("houses", "green", "water", "road"); beds: positional at the centre
	dist: { number }?, -- shots: studs from the listener
	lift: number?, -- shots: studs over the ground (birds in the trees, gulls in the air)
	pitch: { number }?, -- shots: PlaybackSpeed range
	when: string, -- in words, for the doc
}
export type Point = { x: number, z: number, w: number }
export type Sources = { houses: { Point }, green: { Point }, water: { Point }, road: { Point } }
export type Map = {
	cell: number,
	cells: { [number]: { [string]: { Point } } },
	count: { [string]: number },
}

local CLASSES = { "houses", "green", "water", "road" }
Ambience.CLASSES = table.freeze(CLASSES)

local function id(n: number): string
	return `rbxassetid://{n}`
end

-- stylua: ignore
local CUES: { [string]: Cue } = {
	-- the neighbourhood -------------------------------------------------------------------------------------------
	["town.traffic"] = {
		layer = "town", kind = "bed", near = "road",
		ids = { id(9112771314) }, titles = { "Distant City Traffic 2" }, lengths = { 46.0 },
		volume = 0.045,
		hours = { { 1, 0.05 }, { 4.5, 0.05 }, { 6.5, 0.6 }, { 8.5, 1 }, { 17.5, 1 }, { 20, 0.5 }, { 22.5, 0.15 } },
		zone = { road = 1 },
		when = "near the main roads (asphalt): all day, half by 20:00, a trace after 22:30",
	},
	["town.mower"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9117064122) }, titles = { "Neighborhood Dusk Distant Lawnmowers 1" }, lengths = { 58.0 },
		volume = 0.08, window = { 18, 34 }, gap = { 120, 300 }, dist = { 90, 200 }, lift = 2,
		hours = { { 8.8, 0 }, { 10, 1 }, { 16.5, 1 }, { 18.6, 0.35 }, { 19.5, 0 } },
		zone = { houses = 1, green = 0.3 },
		when = "among the houses, 10:00 to 16:30, fading out by 19:30",
	},
	["town.dog"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9112874053) }, titles = { "Small Town Ambience 1" }, lengths = { 36.0 },
		volume = 0.06, window = { 10, 20 }, gap = { 90, 240 }, dist = { 80, 180 }, lift = 2,
		hours = { { 6.5, 0 }, { 8, 1 }, { 19, 0.8 }, { 21, 0.3 }, { 22.5, 0 } },
		zone = { houses = 1 },
		when = "among the houses, 08:00 to 19:00, less into the evening, none after 22:30",
	},
	["town.dogNight"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9112834649) }, titles = { "Neighborhood Ambience 10" }, lengths = { 36.0 },
		volume = 0.05, window = { 10, 18 }, gap = { 150, 360 }, dist = { 100, 220 }, lift = 2,
		hours = { { 20.5, 0 }, { 21.5, 0.6 }, { 23, 0.4 }, { 1, 0.15 }, { 4.5, 0.1 }, { 5.5, 0 } },
		zone = { houses = 1 },
		when = "among the houses at night, rarely: most in the late evening",
	},
	["town.kids"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9114295857) }, titles = { "Elementary School Playground 1" }, lengths = { 34.8 },
		volume = 0.06, window = { 10, 22 }, gap = { 120, 300 }, dist = { 100, 220 }, lift = 2,
		hours = { { 8.5, 0 }, { 10, 1 }, { 17.5, 1 }, { 19.5, 0.3 }, { 20.25, 0 } },
		zone = { houses = 0.8, green = 0.4 },
		when = "among the houses and parks, 10:00 to 17:30, gone by 20:15",
	},
	["town.carDoor"] = {
		layer = "town", kind = "shot", near = "road",
		ids = { id(9113204104), id(9112958250) },
		titles = { "Audi Car Door Movement Opening Closing 1", "1965 Jaguar E- Type Car Passenger Door 1" },
		lengths = { 1.9, 2.9 },
		volume = 0.07, gap = { 40, 120 }, dist = { 50, 140 }, lift = 2, pitch = { 0.94, 1.06 },
		hours = { { 5, 0 }, { 7, 0.8 }, { 9, 1 }, { 18, 1 }, { 21, 0.6 }, { 23, 0.2 }, { 0.5, 0.05 } },
		zone = { houses = 0.6, road = 0.5 },
		when = "by the roads and houses, 07:00 to 21:00, rare after 23:00",
	},
	["town.frontDoor"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9118853543), id(9114136719) }, titles = { "Screen Door 2", "Door Hard Closes 4" },
		lengths = { 2.1, 2.3 },
		volume = 0.06, gap = { 45, 120 }, dist = { 45, 130 }, lift = 2, pitch = { 0.95, 1.05 },
		hours = { { 5.5, 0 }, { 7, 0.8 }, { 9, 1 }, { 19, 1 }, { 21.5, 0.4 }, { 23, 0.1 }, { 0.5, 0 } },
		zone = { houses = 1 },
		when = "among the houses, 07:00 to 21:30, rare after 23:00, none from 00:30 to 05:30",
	},
	["town.chimes"] = {
		layer = "town", kind = "shot", near = "houses",
		ids = { id(9120750051), id(9120749663) }, titles = { "Wind Chimes 1", "Wind Chime 2" }, lengths = { 24.3, 14.8 },
		volume = 0.05, window = { 6, 14 }, gap = { 60, 160 }, dist = { 35, 110 }, lift = 6,
		hours = { { 0, 0.15 }, { 5, 0.15 }, { 8, 0.8 }, { 13, 1 }, { 20, 0.8 }, { 22.5, 0.3 } },
		zone = { houses = 1 },
		when = "on porches among the houses, all day, softer late at night",
	},
	-- nature ------------------------------------------------------------------------------------------------------
	["nature.wind"] = {
		layer = "nature", kind = "bed",
		ids = { id(9116258071) }, titles = { "Leaves Rustle Wind Blowing Through Trees 1" }, lengths = { 75.8 },
		volume = 0.06,
		hours = { { 0, 1 } },
		zone = { base = 0.35, green = 0.65 },
		when = "everywhere, always: a soft bed, louder by parks and woods",
	},
	["nature.dawn"] = {
		layer = "nature", kind = "bed",
		ids = { id(9116971174) }, titles = { "Morning Forest Birds 1" }, lengths = { 36.0 },
		volume = 0.07,
		hours = { { 4.6, 0 }, { 5.3, 0.8 }, { 6, 1 }, { 7, 1 }, { 8, 0.35 }, { 9, 0 } },
		zone = { base = 0.5, green = 0.5, houses = 0.2 },
		when = "the dawn chorus: from 04:40, strongest 06:00 to 07:00, gone by 09:00",
	},
	["nature.birds"] = {
		layer = "nature", kind = "shot", near = "green",
		ids = { id(9112874946), id(9112742473), id(9113444270) },
		titles = { "Sonoma Morning Birds 1", "Asylum Birds 1", "Birds Doves Coo Fly By Wing Flaps Squeaks 2" },
		lengths = { 32.1, 36.0, 14.9 },
		volume = 0.07, window = { 5, 12 }, gap = { 14, 40 }, dist = { 25, 90 }, lift = 14, pitch = { 0.96, 1.04 },
		hours = { { 4.8, 0 }, { 5.8, 1 }, { 8, 1 }, { 12, 0.7 }, { 16, 0.8 }, { 18.5, 0.6 }, { 19.6, 0.1 }, { 20.3, 0 } },
		zone = { base = 0.3, green = 0.7, houses = 0.3 },
		when = "in the trees, 05:45 to 19:30, most in the morning",
	},
	["nature.gust"] = {
		layer = "nature", kind = "shot", near = "green",
		ids = { id(9114518779) }, titles = { "Foliage Rustle 3" }, lengths = { 11.6 },
		volume = 0.05, gap = { 20, 60 }, dist = { 20, 70 }, lift = 10, pitch = { 0.95, 1.05 },
		hours = { { 0, 1 } },
		zone = { green = 1 },
		when = "a breeze through the leaves by parks and woods, any hour",
	},
	["nature.crickets"] = {
		layer = "nature", kind = "bed",
		ids = { id(9112763735) }, titles = { "Crickets Canyon 1" }, lengths = { 36.0 },
		volume = 0.06,
		hours = { { 18.3, 0 }, { 19.8, 1 }, { 4.6, 1 }, { 5.8, 0 } },
		zone = { base = 0.55, green = 0.45 },
		when = "from dusk (18:20) through the night, gone by 05:50",
	},
	["nature.frogs"] = {
		layer = "nature", kind = "bed", near = "water",
		ids = { id(9112763273) }, titles = { "Crickets And Frogs 1" }, lengths = { 36.0 },
		volume = 0.05,
		hours = { { 18.6, 0 }, { 20, 1 }, { 2, 1 }, { 4, 0.4 }, { 5.2, 0 } },
		zone = { water = 0.8, green = 0.3 },
		when = "by the river, the ponds and the parks, 20:00 to 02:00, fading by 05:10",
	},
	["nature.owl"] = {
		layer = "nature", kind = "shot", near = "green",
		ids = { id(9112835631) }, titles = { "Night Ambience 1" }, lengths = { 36.0 },
		volume = 0.05, window = { 10, 20 }, gap = { 120, 300 }, dist = { 60, 160 }, lift = 16,
		hours = { { 21, 0 }, { 22, 1 }, { 4, 1 }, { 5, 0 } },
		zone = { green = 1 },
		when = "by parks and woods late at night, now and then",
	},
	["nature.gulls"] = {
		layer = "nature", kind = "shot", near = "water",
		ids = { id(9118858279), id(9118858265), id(9118858259) },
		titles = { "Seagull Squawks 1", "Seagull Squawks 2", "Seagull Squawks 3" }, lengths = { 6.0, 5.2, 3.5 },
		volume = 0.06, gap = { 15, 45 }, dist = { 40, 150 }, lift = 20, pitch = { 0.95, 1.05 },
		hours = { { 5.5, 0 }, { 6.5, 1 }, { 18.5, 1 }, { 20, 0 } },
		zone = { water = 1 },
		when = "over the river and the beach, 06:30 to 18:30",
	},
	["nature.waves"] = {
		layer = "nature", kind = "bed", near = "water",
		ids = { id(9120572601) }, titles = { "Water Lap Washing Up On Land 2" }, lengths = { 49.4 },
		volume = 0.07,
		hours = { { 0, 1 } },
		zone = { water = 1 },
		when = "by the river, the quay and the beach, any hour",
	},
}
Ambience.CUES = table.freeze(CUES)

local order: { string } = {}
for name in Ambience.CUES do
	table.insert(order, name)
end
table.sort(order)
Ambience.ORDER = table.freeze(order)

-- Every library id the layers use, as cue -> id (a cue with several sounds: "cue", "cue#2", ...), for the
-- no-silent-cue check (tests/unit/audio_cues.spec.luau).
function Ambience.idTable(): { [string]: string }
	local out: { [string]: string } = {}
	for name, c in Ambience.CUES do
		for i, v in c.ids do
			out[if i == 1 then name else `{name}#{i}`] = v
		end
	end
	return out
end

-- The level of a piecewise-linear curve over the clock (points { hour, level }, any order, wrapping round 24 h; a
-- single point is a constant).
function Ambience.curve(points: { { number } }, hour: number): number
	local n = #points
	if n == 0 then
		return 0
	elseif n == 1 then
		return points[1][2]
	end
	local h = hour % 24
	local sorted = table.clone(points)
	table.sort(sorted, function(a, b)
		return a[1] < b[1]
	end)
	-- the point at or before h (or the last one, from the day before), and the next
	local i = n
	for k = 1, n do
		if sorted[k][1] <= h then
			i = k
		end
	end
	local a, b = sorted[i], sorted[i % n + 1]
	local ah, bh = a[1], b[1]
	local span = (bh - ah) % 24
	if span <= 0 then
		return a[2]
	end
	local t = ((h - ah) % 24) / span
	return a[2] + (b[2] - a[2]) * t
end

local function clamp01(v: number): number
	return math.clamp(v, 0, 1)
end

-- A cue's target 0..1 at a clock hour and a place.
function Ambience.target(cue: Cue, hour: number, zone: Zone): number
	local z = cue.zone
	local place = z.base or 0
	for _, c in CLASSES do
		local w = z[c]
		if w then
			place += w * ((zone :: any)[c] or 0)
		end
	end
	return clamp01(Ambience.curve(cue.hours, hour)) * clamp01(place)
end

-- What the state leaves of every cue (0 silent .. 1).
function Ambience.gain(state: State): number
	if state.underground or state.minigame then
		return 0
	end
	local indoor = clamp01(state.indoor or 0)
	local g = 1 - indoor * (1 - Ambience.INDOOR_GAIN)
	local alt = state.altitude or 0
	local H = Ambience.HIGH
	if alt > H.from then
		local t = clamp01((alt - H.from) / (H.to - H.from))
		g *= 1 + (H.floor - 1) * t
	end
	if state.duck then
		g *= Ambience.DUCK
	end
	return g
end

-- The Sound.Volume of every cue at an hour, a place and a state (a shot's: the volume it is played at now).
function Ambience.levels(hour: number, zone: Zone, state: State): { [string]: number }
	local g = Ambience.gain(state)
	local out: { [string]: number } = {}
	for name, c in Ambience.CUES do
		out[name] = math.min(Ambience.CEILING, c.volume * Ambience.target(c, hour, zone) * g)
	end
	return out
end

-- Real seconds to the next shot of a cue at this target (u in [0, 1): the random draw). A low target stretches it.
function Ambience.nextGap(cue: Cue, target: number, u: number): number
	local gap = cue.gap or { 60, 120 }
	local base = gap[1] + (gap[2] - gap[1]) * u
	return base / math.max(target, Ambience.MIN_GAP_TARGET)
end

-- The places, from the compiled data (Shared/Data): houses, green (parks, gardens, lawns, the woods, a little for
-- every yard), water (the river, ponds, the docks, the shore north of the beach) and the asphalt roads. Studs.
local HOUSES: { [string]: number } = { house = 1, condo = 2, guesthouse = 1, estate_mansion = 1.5 }
-- green lots: weight per CELL of footprint
local GREEN: { [string]: number } = {
	park = 1.5,
	garden = 1,
	community_garden = 1,
	playground = 0.8,
	lawn = 0.8,
	cemetery = 1,
	sports_field = 0.6,
	pond = 1,
	estate_parcel = 0.6,
	shrub_cluster = 0.6,
	tree = 1,
}
local WATER: { [string]: number } = { pond = 1, stream = 0.6, dock = 1, river = 0 }
Ambience.HOUSE_TYPES = table.freeze(HOUSES)
Ambience.GREEN_TYPES = table.freeze(GREEN)

-- the points of a lot's footprint, one a CELL (at least its centre)
local function footprintPoints(lot: any, w: number, out: { Point })
	local fp = lot.footprint
	local fw, fd = 0, 0
	if fp then
		fw, fd = fp.w or 0, fp.d or 0
		if lot.facing == "+X" or lot.facing == "-X" then
			fw, fd = fd, fw
		end
	end
	local C = Ambience.CELL
	local nx, nz = math.max(1, math.floor(fw / C)), math.max(1, math.floor(fd / C))
	for i = 1, nx do
		for j = 1, nz do
			local x = lot.x - fw / 2 + (i - 0.5) * fw / nx
			local z = lot.z - fd / 2 + (j - 0.5) * fd / nz
			table.insert(out, { x = x, z = z, w = w })
		end
	end
end

function Ambience.sources(data: any): Sources
	local S = Height.STUDS_PER_UNIT
	local C = Ambience.CELL
	local out: Sources = { houses = {}, green = {}, water = {}, road = {} }
	for _, lot in data:lots() do
		if type(lot.x) == "number" and type(lot.z) == "number" then
			local t = lot.type
			if HOUSES[t] then
				table.insert(out.houses, { x = lot.x, z = lot.z, w = HOUSES[t] })
				-- a yard: a little green round every home
				table.insert(out.green, { x = lot.x, z = lot.z, w = 0.4 })
			end
			if GREEN[t] then
				footprintPoints(lot, GREEN[t], out.green)
			end
			if WATER[t] and WATER[t] > 0 then
				footprintPoints(lot, WATER[t], out.water)
			end
		end
	end
	-- the woods (D34/D35): a tree each
	local shapes = data:module("TreeShapes") :: any
	if shapes and shapes.woods and shapes.woods.trees then
		for _, t in shapes.woods.trees do
			if type(t.x) == "number" and type(t.z) == "number" then
				table.insert(out.green, { x = t.x, z = t.z, w = 1 })
			end
		end
	end
	-- the river (Height.RIVER, its water band) every CELL
	local R = Height.RIVER
	local x = R.startX * S
	while x <= R.endX * S do
		local z = R.zMin * S
		while z <= R.zMax * S do
			if Height.insideRiverWaterU(x / S, z / S) then
				table.insert(out.water, { x = x, z = z, w = 1 })
			end
			z += C
		end
		x += C
	end
	-- the sea along the north edge of the long beach (TerrainExtensions long_beach), a band either side of it
	local ext = data:module("TerrainExtensions") :: any
	if ext and ext.patches then
		for _, p in ext.patches do
			if p.shape == "beach" then
				local x0, x1, z1 = p.minX * S, p.maxX * S, p.maxZ * S
				local bx = x0
				while bx <= x1 do
					for k = -2, 2 do
						table.insert(out.water, { x = bx, z = z1 + k * C, w = 1 })
					end
					bx += C
				end
			end
		end
	end
	-- the asphalt roads, along their middles
	for _, r in data:roads() do
		if r.kind == "asphalt" and type(r.coord) == "number" then
			local a, b = math.min(r.start, r["end"]), math.max(r.start, r["end"])
			local p = a
			while p <= b do
				if r.axis == "z" then
					table.insert(out.road, { x = r.coord, z = p, w = 1 })
				else
					table.insert(out.road, { x = p, z = r.coord, w = 1 })
				end
				p += C
			end
		end
	end
	return out
end

local function key(cx: number, cz: number): number
	return (cx + 8192) * 16384 + (cz + 8192)
end

-- The places on a grid of CELL studs (each cell: its points by class).
function Ambience.newMap(sources: Sources): Map
	local cell = Ambience.CELL
	local map: Map = { cell = cell, cells = {}, count = {} }
	for _, c in CLASSES do
		local n = 0
		for _, p in (sources :: any)[c] :: { Point } do
			local k = key(math.floor(p.x / cell), math.floor(p.z / cell))
			local bucket = map.cells[k]
			if bucket == nil then
				bucket = {}
				map.cells[k] = bucket
			end
			local list = (bucket :: any)[c]
			if list == nil then
				list = {}
				(bucket :: any)[c] = list
			end
			table.insert(list, p)
			n += 1
		end
		map.count[c] = n
	end
	return map
end

-- The weights of each kind of place round (x, z): each point within RADIUS counts its weight times a falloff (1 at
-- the listener, 0 at the radius: 1 - (d / RADIUS)^2), and SATURATE of that reads as 1.
function Ambience.zoneAt(map: Map, x: number, z: number): Zone
	local out: Zone = { houses = 0, green = 0, water = 0, road = 0 }
	local cell = map.cell
	for _, c in CLASSES do
		local r = Ambience.RADIUS[c]
		local r2 = r * r
		local sum = 0
		local cx0, cx1 = math.floor((x - r) / cell), math.floor((x + r) / cell)
		local cz0, cz1 = math.floor((z - r) / cell), math.floor((z + r) / cell)
		for cx = cx0, cx1 do
			for cz = cz0, cz1 do
				local bucket = map.cells[key(cx, cz)]
				local list = bucket and (bucket :: any)[c]
				if list then
					for _, p in list :: { Point } do
						local d2 = (p.x - x) ^ 2 + (p.z - z) ^ 2
						if d2 < r2 then
							sum += p.w * (1 - d2 / r2)
						end
					end
				end
			end
		end
		(out :: any)[c] = math.min(1, sum / Ambience.SATURATE[c])
	end
	return out
end

-- The middle of the places of `class` round (x, z) (each point within RADIUS weighted as in zoneAt), where a bed of
-- that class is heard from; nil with none there.
function Ambience.centre(map: Map, class: string, x: number, z: number): (number?, number?)
	local cell = map.cell
	local r = Ambience.RADIUS[class]
	local r2 = r * r
	local sw, sx, sz = 0, 0, 0
	for cx = math.floor((x - r) / cell), math.floor((x + r) / cell) do
		for cz = math.floor((z - r) / cell), math.floor((z + r) / cell) do
			local bucket = map.cells[key(cx, cz)]
			local list = bucket and (bucket :: any)[class]
			if list then
				for _, p in list :: { Point } do
					local d2 = (p.x - x) ^ 2 + (p.z - z) ^ 2
					if d2 < r2 then
						local w = p.w * (1 - d2 / r2)
						sw += w
						sx += p.x * w
						sz += p.z * w
					end
				end
			end
		end
	end
	if sw <= 0 then
		return nil, nil
	end
	return sx / sw, sz / sw
end

-- A point of `class` between dmin and dmax studs from (x, z), the one u1 picks (u1, u2 in [0, 1)); with none there,
-- the nearest such point if it is within 2 * dmax, moved out to dmin; nil if there is nothing of that class near.
function Ambience.near(
	map: Map,
	class: string,
	x: number,
	z: number,
	dmin: number,
	dmax: number,
	u1: number,
	u2: number
): (number?, number?)
	local cell = map.cell
	local reach = dmax * 2
	local inRange: { Point } = {}
	local best: Point? = nil
	local bestD = math.huge
	local cx0, cx1 = math.floor((x - reach) / cell), math.floor((x + reach) / cell)
	local cz0, cz1 = math.floor((z - reach) / cell), math.floor((z + reach) / cell)
	for cx = cx0, cx1 do
		for cz = cz0, cz1 do
			local bucket = map.cells[key(cx, cz)]
			local list = bucket and (bucket :: any)[class]
			if list then
				for _, p in list :: { Point } do
					local d = math.sqrt((p.x - x) ^ 2 + (p.z - z) ^ 2)
					if d >= dmin and d <= dmax then
						table.insert(inRange, p)
					elseif d < bestD then
						best, bestD = p, d
					end
				end
			end
		end
	end
	if #inRange > 0 then
		-- (sorted so the pick does not hang on the grid's iteration order)
		table.sort(inRange, function(a, b)
			if a.x ~= b.x then
				return a.x < b.x
			end
			return a.z < b.z
		end)
		local p = inRange[math.clamp(math.floor(u1 * #inRange) + 1, 1, #inRange)]
		return p.x, p.z
	end
	if best == nil then
		return nil, nil
	end
	local b = best :: Point
	local dx, dz = b.x - x, b.z - z
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 1e-6 then
		local a = u2 * 2 * math.pi
		dx, dz, d = math.cos(a), math.sin(a), 1
	end
	if d < dmin then
		return x + dx / d * dmin, z + dz / d * dmin
	end
	return b.x, b.z
end

return Ambience
