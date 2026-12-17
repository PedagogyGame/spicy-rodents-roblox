--!strict
-- The town and nature ambience above ground (owner D50; Shared/Audio/Ambience, played by Client/World/TownAmbience).
-- Here, the pure part: every cue a licensed library sound with its title and length, recorded in
-- docs/AUDIO_BUDGET.md; the volume ceiling well under the game's effects and music; which layers play at which clock
-- hours (the neighbourhood by day, quieter in the evening, nearly silent late at night; birdsong by day with the dawn
-- chorus strongest round sunrise; crickets and frogs from dusk through the night) and in which places, measured on
-- the real town's data (the houses, the parks, the river, the beach, the roads); the state (silent underground and in
-- a minigame, lower indoors, fading high up, ducked under the balloon's burner); the gaps between one-shots; and that
-- nothing depends on how long the day is in real seconds (D49).
-- The engine on a fake engine (a handful of Sounds reused, what plays over whole stretches of the day, silence in a
-- drain or a game, the muffle indoors, stop()) is in tests/isolated/town_ambience.luau, run in its own Lune process
-- (tests/lib/Isolated says why); each of its cases is reported here as its own test.
local fs = require("@lune/fs")
local Ambience = require("@shared/Audio/Ambience")
local Clock = require("@shared/Time/Clock")
local Data = require("@shared/Data")
local DayCurve = require("@shared/Time/DayCurve")
local LoungeClassic = require("@shared/Attractions/LoungeClassic")
local SkyLiftSounds = require("@shared/Rides/SkyLiftSounds")
local NutMeter = require("@client/UI/NutMeter")
local Isolated = require("@tests/lib/Isolated")

type Zone = Ambience.Zone

local S = 2.5 -- studs per HTML unit

local STREET: Zone = { houses = 1, green = 0.3, water = 0, road = 0.4 }
local PARK: Zone = { houses = 0, green = 1, water = 0.2, road = 0 }
local SHORE: Zone = { houses = 0, green = 0, water = 1, road = 0 }
local MAIN_ROAD: Zone = { houses = 0.2, green = 0, water = 0, road = 1 }
local NOWHERE: Zone = { houses = 0, green = 0, water = 0, road = 0 }

local function layer(levels: { [string]: number }, name: string): number
	local sum = 0
	for cue, v in levels do
		if Ambience.CUES[cue].layer == name then
			sum += v
		end
	end
	return sum
end

local function full(cue: string, hour: number, zone: Zone): number
	return Ambience.levels(hour, zone, {})[cue]
end

return function(t)
	t.test("every cue: a ProSoundEffects library id with its title and length, and a sane shape", function()
		local n = 0
		for _, name in Ambience.ORDER do
			local c = Ambience.CUES[name]
			n += 1
			t.truthy(c.layer == "town" or c.layer == "nature", `{name}: layer`)
			t.truthy(c.kind == "bed" or c.kind == "shot", `{name}: kind`)
			t.truthy(#c.ids >= 1 and #c.ids == #c.titles and #c.ids == #c.lengths, `{name}: ids, titles, lengths`)
			for i, id in c.ids do
				t.truthy(string.match(id, "^rbxassetid://%d+$") ~= nil, `{name}: {id}`)
				t.truthy(c.lengths[i] > 0 and #c.titles[i] > 0, `{name}: title and length`)
			end
			t.truthy(c.volume > 0 and c.volume <= Ambience.CEILING, `{name}: volume {c.volume} under the ceiling`)
			t.truthy(#c.hours >= 1, `{name}: hours`)
			for _, p in c.hours do
				t.truthy(p[1] >= 0 and p[1] < 24 and p[2] >= 0 and p[2] <= 1, `{name}: an hour point`)
			end
			t.truthy(type(c.when) == "string" and #c.when > 0, `{name}: when, in words`)
			if c.kind == "shot" then
				local gap = c.gap :: { number }
				local dist = c.dist :: { number }
				-- long, varied gaps: at least 14 s, and the longest at least twice the shortest
				t.truthy(gap ~= nil and gap[1] >= 14 and gap[2] >= 2 * gap[1], `{name}: gap {gap and gap[1]}`)
				-- placed round the listener, never in the ear
				t.truthy(dist ~= nil and dist[1] >= 20 and dist[2] > dist[1], `{name}: distance`)
				t.truthy(c.near ~= nil and table.find(Ambience.CLASSES, c.near) ~= nil, `{name}: placed by {c.near}`)
				if c.window then
					local w = c.window :: { number }
					t.truthy(w[1] > 0 and w[2] >= w[1], `{name}: window`)
					for _, len in c.lengths do
						t.truthy(w[2] <= len, `{name}: a stretch fits in its clip`)
					end
				else
					for _, len in c.lengths do
						t.truthy(len <= 15, `{name}: a whole clip played is short`)
					end
				end
			end
		end
		-- the owner's list (D50): a lawn mower, a dog, kids, a door, wind chimes, far traffic; birdsong, the dawn
		-- chorus, wind in the leaves, crickets, frogs, gulls, waves
		for _, cue in
			{
				"town.mower",
				"town.dog",
				"town.kids",
				"town.carDoor",
				"town.frontDoor",
				"town.chimes",
				"town.traffic",
				"nature.birds",
				"nature.dawn",
				"nature.wind",
				"nature.crickets",
				"nature.frogs",
				"nature.gulls",
				"nature.waves",
			}
		do
			t.truthy(Ambience.CUES[cue] ~= nil, cue)
		end
		t.truthy(n >= 14, `{n} cues`)
		-- a handful of beds (each one Sound, reused)
		local beds = 0
		for _, c in Ambience.CUES do
			if c.kind == "bed" then
				beds += 1
			end
		end
		t.truthy(beds <= 6, `{beds} beds`)
	end)

	t.test("docs/AUDIO_BUDGET.md lists every ambience sound with its library title and length", function()
		local doc = fs.readFile("docs/AUDIO_BUDGET.md")
		for name, c in Ambience.CUES do
			t.truthy(string.find(doc, "`" .. name .. "`", 1, true) ~= nil, `{name} is in the doc`)
			for i, id in c.ids do
				local num = string.match(id, "%d+") :: string
				t.truthy(string.find(doc, num, 1, true) ~= nil, `{name}: {num}`)
				t.truthy(string.find(doc, c.titles[i], 1, true) ~= nil, `{name}: "{c.titles[i]}"`)
			end
		end
		t.truthy(string.find(doc, tostring(Ambience.CEILING), 1, true) ~= nil, "the ceiling is in the doc")
	end)

	t.test("the ceiling: well under the game's effects and music", function()
		-- the lounge's jazz, the sky lift's sounds, the paintball and nut-pick effects (all heard close)
		t.truthy(Ambience.CEILING * 2 <= LoungeClassic.JAZZ_VOLUME, "under half the jazz")
		for cue, v in SkyLiftSounds.VOLUME do
			t.truthy(Ambience.CEILING < v, `under the sky lift's {cue} ({v})`)
		end
		t.truthy(Ambience.CEILING * 2 <= NutMeter.PICK_SOUND.volume, "under half the nut pick")
		-- never above it, however full the place
		local everything: Zone = { houses = 1, green = 1, water = 1, road = 1 }
		for h = 0, 23.75, 0.25 do
			for _, v in Ambience.levels(h, everything, {}) do
				t.truthy(v <= Ambience.CEILING + 1e-12, `{v} at {h}`)
			end
		end
	end)

	t.test("curves wrap round midnight and hold between their points", function()
		local pts = { { 22, 1 }, { 2, 0 } }
		t.near(Ambience.curve(pts, 22), 1)
		t.near(Ambience.curve(pts, 0), 0.5)
		t.near(Ambience.curve(pts, 2), 0)
		t.near(Ambience.curve(pts, 12), 0.5) -- 2 -> 22 is the long way round
		t.near(Ambience.curve({ { 5, 0.7 } }, 17), 0.7)
		t.near(Ambience.curve(pts, 24 + 22), 1)
	end)

	t.test("the neighbourhood: by day, quieter in the evening, nearly silent late at night", function()
		local noon = layer(Ambience.levels(12, STREET, {}), "town")
		local evening = layer(Ambience.levels(20.5, STREET, {}), "town")
		local late = layer(Ambience.levels(3, STREET, {}), "town")
		t.truthy(noon > 0, "noon")
		t.truthy(evening < 0.8 * noon, `evening {evening} quieter than noon {noon}`)
		t.truthy(late < 0.15 * noon, `03:00 {late} nearly silent (noon {noon})`)
		-- each sound in its hours
		t.truthy(full("town.mower", 12, STREET) > 0, "a mower at noon")
		t.eq(full("town.mower", 7, STREET), 0, "no mower at 07:00")
		t.eq(full("town.mower", 21, STREET), 0, "no mower at 21:00")
		t.truthy(full("town.kids", 15, STREET) > 0, "kids at 15:00")
		t.eq(full("town.kids", 22, STREET), 0, "no kids at 22:00")
		t.eq(full("town.frontDoor", 3, STREET), 0, "no front doors at 03:00")
		t.truthy(full("town.dog", 11, STREET) > full("town.dog", 21.5, STREET), "the dog less in the evening")
		t.truthy(full("town.chimes", 3, STREET) < 0.5 * full("town.chimes", 13, STREET), "chimes soft at night")
		-- the far traffic hum: by the main roads only
		t.truthy(full("town.traffic", 12, MAIN_ROAD) > 0, "traffic by a main road")
		t.eq(full("town.traffic", 12, PARK), 0, "no traffic in the park")
		t.truthy(full("town.traffic", 3, MAIN_ROAD) < 0.1 * full("town.traffic", 12, MAIN_ROAD), "a trace at 03:00")
		-- away from the houses, no neighbourhood one-shots
		for _, cue in { "town.mower", "town.dog", "town.frontDoor", "town.chimes" } do
			t.eq(full(cue, 12, SHORE), 0, `{cue} not on the shore`)
		end
	end)

	t.test("nature: birdsong by day, the dawn chorus strongest round sunrise, crickets and frogs at night", function()
		-- sunrise is DayCurve's 05:00 to 06:30
		local dawn = full("nature.dawn", 6, PARK)
		t.truthy(dawn > 0, "the chorus at 06:00")
		t.truthy(dawn > full("nature.dawn", 10, PARK), "the chorus stronger at dawn than mid-morning")
		t.eq(full("nature.dawn", 13, PARK), 0, "no chorus at 13:00")
		t.eq(full("nature.dawn", 2, PARK), 0, "no chorus at 02:00")
		t.truthy(full("nature.birds", 6.5, PARK) >= full("nature.birds", 13, PARK), "birds most in the morning")
		t.truthy(full("nature.birds", 13, PARK) > 0, "birds at 13:00")
		t.eq(full("nature.birds", 23, PARK), 0, "no birds at 23:00")
		-- dusk through the night
		t.eq(full("nature.crickets", 12, PARK), 0, "no crickets at noon")
		for _, h in { 20, 23, 1, 4 } do
			t.truthy(full("nature.crickets", h, PARK) > 0, `crickets at {h}`)
			t.truthy(full("nature.crickets", h, STREET) > 0, `crickets among the houses at {h}`)
		end
		t.truthy(full("nature.frogs", 22, SHORE) > 0, "frogs by the water at 22:00")
		t.eq(full("nature.frogs", 12, SHORE), 0, "no frogs at noon")
		t.eq(full("nature.frogs", 22, MAIN_ROAD), 0, "no frogs on the main road")
		t.truthy(full("nature.owl", 1, PARK) > 0 and full("nature.owl", 13, PARK) == 0, "an owl only at night")
		-- the shore
		t.truthy(full("nature.gulls", 12, SHORE) > 0, "gulls by the water")
		t.eq(full("nature.gulls", 12, STREET), 0, "no gulls among the houses")
		t.eq(full("nature.gulls", 23, SHORE), 0, "no gulls at night")
		t.truthy(full("nature.waves", 3, SHORE) > 0 and full("nature.waves", 12, SHORE) > 0, "waves any hour")
		t.eq(full("nature.waves", 12, STREET), 0, "no waves among the houses")
		-- wind in the leaves: a soft bed everywhere, louder by the trees
		t.truthy(full("nature.wind", 12, NOWHERE) > 0, "wind in the open")
		t.truthy(full("nature.wind", 12, PARK) > 1.5 * full("nature.wind", 12, NOWHERE), "more by the trees")
		t.truthy(full("nature.gust", 12, PARK) > 0 and full("nature.gust", 12, NOWHERE) == 0, "gusts by the trees")
	end)

	t.test(
		"the state: silent underground and in a game, lower indoors, fading high up, ducked by the burner",
		function()
			local out = Ambience.levels(12, STREET, {})
			for _, st in { { underground = true }, { minigame = true }, { underground = true, indoor = 1 } } do
				for cue, v in Ambience.levels(12, STREET, st :: any) do
					t.eq(v, 0, `{cue} silent`)
				end
			end
			local inside = Ambience.levels(12, STREET, { indoor = 1 })
			local high = Ambience.levels(12, STREET, { altitude = 400 })
			local roof = Ambience.levels(12, STREET, { altitude = 20 })
			local ducked = Ambience.levels(12, STREET, { duck = true })
			for cue, v in out do
				t.near(inside[cue], v * Ambience.INDOOR_GAIN, 1e-12, `{cue} indoors`)
				t.truthy(high[cue] <= v * 0.15 + 1e-12, `{cue} from a balloon`)
				t.near(roof[cue], v, 1e-12, `{cue} on a roof`)
				t.near(ducked[cue], v * Ambience.DUCK, 1e-12, `{cue} under the burner`)
			end
			t.truthy(Ambience.MUFFLE.high < 0 and Ambience.MUFFLE.mid < 0, "muffled indoors")
		end
	)

	t.test("the gaps: long and varied, longer as a layer fades", function()
		for name, c in Ambience.CUES do
			if c.kind == "shot" then
				local gap = c.gap :: { number }
				t.near(Ambience.nextGap(c, 1, 0), gap[1], 1e-9, `{name} shortest`)
				t.truthy(Ambience.nextGap(c, 1, 0.999) < gap[2] + 1e-9, `{name} longest`)
				t.truthy(Ambience.nextGap(c, 0.1, 0.5) > Ambience.nextGap(c, 1, 0.5), `{name} stretched when faint`)
				t.truthy(Ambience.nextGap(c, 0.01, 0.999) <= gap[2] / Ambience.MIN_GAP_TARGET + 1e-9, `{name} capped`)
			end
		end
	end)

	t.test("the places, on the real town: houses, parks, the river, the beach, the roads", function()
		local map = Ambience.newMap(Ambience.sources(Data.default()))
		for _, c in Ambience.CLASSES do
			t.truthy(map.count[c] > 0, `{c}: {map.count[c]} points`)
		end
		local function zone(x: number, z: number): Zone
			return Ambience.zoneAt(map, x, z)
		end
		-- the westside's row of homes (x -365 u), between the old town's outer homes (-150 u, -150 u)
		t.truthy(zone(-365 * S, 0).houses > 0.7, "among the westside's homes")
		t.truthy(zone(-250, -250).houses > 0.4, "among the outer homes")
		-- the north park, its pond
		local park = zone(-50 * S, 362 * S)
		t.truthy(park.green > 0.9 and park.houses < 0.1, "the north park")
		t.truthy(park.water > 0, "the park's pond")
		-- the river at the quay, the long beach north of the town
		t.truthy(zone(800 * S, 100 * S).water > 0.9, "the quay by the river")
		t.truthy(zone(0, 1300).water > 0.9 and zone(0, 1300).houses == 0, "the beach")
		-- the main north-south street (x 0)
		t.truthy(zone(0, 300).road > 0.9, "on the main street")
		-- away from it all: the off-road field
		local field = zone(1500 * S, 100 * S)
		t.truthy(field.houses == 0 and field.road == 0 and field.water == 0, "the off-road field")
		-- in the middle of the residential grid there is no water or beach
		t.eq(zone(-250, -250).water, 0, "no water among the homes")
		-- where shots are placed: a home's point within the distance asked, or the nearest moved out to it
		local hx, hz = Ambience.near(map, "houses", -250, -250, 45, 220, 0.5, 0.5)
		t.truthy(hx ~= nil and hz ~= nil, "a home near")
		local d = math.sqrt(((hx :: number) + 250) ^ 2 + ((hz :: number) + 250) ^ 2)
		t.truthy(d >= 45 - 1e-6 and d <= 440, `a home {d} studs off`)
		local wx, wz = Ambience.near(map, "water", 0, 1300, 40, 150, 0.2, 0.7)
		t.truthy(wx ~= nil and (wz :: number) > 1300, "gulls over the sea, north of the beach")
		t.eq(Ambience.near(map, "water", -250, -250, 40, 150, 0.2, 0.7), nil, "no water near the homes")
		-- a positional bed heard from the middle of its places
		local cx, cz = Ambience.centre(map, "road", 0, 300)
		t.truthy(cx ~= nil and math.abs(cx :: number) < 30, `the road heard from the road ({cx}, {cz})`)
		t.eq(Ambience.centre(map, "water", -250, -250), nil, "no water to hear among the homes")
	end)

	t.test("keyed to the clock hour, not to real seconds: a 720 s day and the 1014 s day sound the same", function()
		for _, frac in { 0.05, 0.25, 0.33, 0.5, 0.71, 0.9 } do
			local a = Clock.new({
				serverTime = function()
					return frac * 720
				end,
				epoch = 0,
				realSecondsPerDay = 720,
			})
			local b = Clock.new({
				serverTime = function()
					return frac * 1014
				end,
				epoch = 0,
				realSecondsPerDay = 1014,
			})
			local ha, hb = a:game().hour, b:game().hour
			t.near(ha, hb, 1e-9, `the same hour at {frac}`)
			t.near(ha, DayCurve.hourAt(frac), 1e-9)
			local la, lb = Ambience.levels(ha, STREET, {}), Ambience.levels(hb, STREET, {})
			for cue, v in la do
				t.near(v, lb[cue], 1e-12, `{cue} at {frac}`)
			end
		end
	end)

	Isolated.register(t, "tests/isolated/town_ambience")
end
