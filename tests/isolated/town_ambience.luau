--!strict
-- tests/isolated/town_ambience.luau: cases for tests/unit/town_ambience.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Client/World/TownAmbience on the fake engine, on the real town's places (Shared/Audio/Ambience on the compiled
-- data), stepped every Ambience.TICK as its own thread would be, over long stretches of the clock: the handful of
-- Sounds made once and reused (no new one, however long it runs); what plays among the homes at noon and at 03:00, by
-- the river, in the park at dawn; every shot placed far round the listener and never louder than the ceiling; silent
-- within a second down a drain or in a minigame, and nothing played there; lower and muffled indoors; stop() leaves
-- nothing behind. Nothing here shows how it sounds: only Studio can.
-- Interface: return function(t) (the spec shape)
local roblox = require("@lune/roblox")
local Ambience = require("@shared/Audio/Ambience")
local Clock = require("@shared/Time/Clock")
local Data = require("@shared/Data")
local DayCurve = require("@shared/Time/DayCurve")
local TownAmbience = require("@client/World/TownAmbience")
local FakeEngine = require("@tests/lib/FakeEngine")

local V3 = roblox.Vector3
local S = 2.5
local TICK = Ambience.TICK

local map = Ambience.newMap(Ambience.sources(Data.default()))

-- the places listened from (studs)
local HOMES = V3.new(-365 * S, 12, 0) -- the westside's row of homes
local RIVER = V3.new(800 * S, 22, 100 * S) -- the quay
local PARK = V3.new(-50 * S, 12, 362 * S) -- the north park

type Rig = {
	handle: TownAmbience.Handle,
	holder: any,
	at: { v: any },
	clock: { hour: number },
	flags: { underground: boolean, minigame: boolean, indoor: boolean, duck: boolean },
	run: (seconds: number, hours: number?) -> (),
}

local function rig(at: any, hour: number): Rig
	local holder = FakeEngine.new("Folder", "Terrain")
	holder.Parent = workspace
	local where = { v = at }
	local clock = { hour = hour }
	local flags = { underground = false, minigame = false, indoor = false, duck = false }
	local handle = TownAmbience.start({
		current = function(): Model?
			return nil
		end,
		listener = function(): Vector3?
			return where.v
		end,
		hour = function(): number
			return clock.hour
		end,
		underground = function(): boolean
			return flags.underground
		end,
		minigame = function(): boolean
			return flags.minigame
		end,
		indoor = function(_body: Model?, _p: Vector3): boolean
			return flags.indoor
		end,
		duck = function(): boolean
			return flags.duck
		end,
		map = map,
		seed = 77,
		loop = false,
		parent = holder,
	})
	local r: Rig
	r = {
		handle = handle,
		holder = holder,
		at = where,
		clock = clock,
		flags = flags,
		-- `seconds` of real time in TICK steps; the clock moves `hours` over them (default: it stands)
		run = function(seconds: number, hours: number?)
			local n = math.ceil(seconds / TICK)
			local h0 = clock.hour
			for i = 1, n do
				if hours then
					clock.hour = (h0 + hours * i / n) % 24
				end
				handle.step(TICK)
			end
		end,
	}
	return r
end

-- every Sound the fake engine holds for the ambience
local function sounds(r: Rig): { any }
	local out = {}
	local function walk(inst: any)
		for _, d in inst:GetDescendants() do
			if d.ClassName == "Sound" then
				table.insert(out, d)
			end
		end
	end
	walk(game:GetService("SoundService"))
	walk(r.holder)
	return out
end

local function bed(name: string): string
	return `Ambience_{name}`
end

local function soundNamed(r: Rig, name: string): any
	for _, s in sounds(r) do
		if s.Name == name then
			return s
		end
	end
	return nil
end

local function total(counts: { [string]: number }, prefix: string): number
	local n = 0
	for cue, c in counts do
		if string.sub(cue, 1, #prefix) == prefix then
			n += c
		end
	end
	return n
end

return function(t)
	t.test("a handful of Sounds, made once and reused however long it runs", function()
		FakeEngine.with(function()
			local r = rig(HOMES, 6)
			local first = #sounds(r)
			local beds = 0
			for _, c in Ambience.CUES do
				if c.kind == "bed" then
					beds += 1
				end
			end
			t.eq(first, beds + TownAmbience.EMITTERS, "one Sound a bed and the shot voices")
			t.truthy(first <= 10, `{first} Sounds`)
			t.eq(r.handle.sounds(), first)
			-- a whole day in 40 real minutes, round the town
			for _, p in { HOMES, RIVER, PARK } do
				r.at.v = p
				r.run(800, 8)
			end
			t.eq(#sounds(r), first, "not one more Sound")
			-- every one through the ambience group, never above the ceiling
			local group = game:GetService("SoundService"):FindFirstChild(TownAmbience.GROUP)
			t.truthy(group ~= nil and group:FindFirstChild("Muffle") ~= nil, "the group and its muffle")
			for _, s in sounds(r) do
				t.eq(s.SoundGroup, group, `{s.Name} in the group`)
				t.truthy((s.Volume or 0) <= Ambience.CEILING + 1e-9, `{s.Name} {s.Volume}`)
			end
			local played = 0
			for _, s in sounds(r) do
				played += s.played or 0
			end
			t.truthy(played > 20, `{played} plays over the day`)
			r.handle.stop()
		end)
	end)

	t.test(
		"among the homes over three days at the real pace: the neighbourhood by day, nearly silent late at night",
		function()
			FakeEngine.with(function()
				local r = rig(HOMES, 0)
				local perDay = Clock.secondsPerDay()
				local byHour: { [number]: { [string]: number } } = {}
				local prev: { [string]: number } = {}
				local real = 0
				for _ = 1, math.ceil(3 * perDay / TICK) do
					real += TICK
					r.clock.hour = DayCurve.hourAt((real / perDay) % 1)
					r.handle.step(TICK)
					local now = r.handle.counts()
					local hb = math.floor(r.clock.hour)
					for cue, n in now do
						local d = n - (prev[cue] or 0)
						if d > 0 then
							byHour[hb] = byHour[hb] or {}
							byHour[hb][cue] = (byHour[hb][cue] or 0) + d
						end
					end
					prev = now
				end
				local function sum(prefix: string, from: number, to: number): number
					local n = 0
					for h, cues in byHour do
						local inside = if from <= to then h >= from and h <= to else h >= from or h <= to
						if inside then
							n += total(cues, prefix)
						end
					end
					return n
				end
				local day, late = sum("town.", 9, 17), sum("town.", 0, 4)
				t.truthy(day >= 6, `{day} neighbourhood sounds 09:00 to 18:00 over three days`)
				local evening = sum("town.", 20, 22)
				t.truthy(evening < day / 3, `{evening} in the evening (20:00 to 23:00) against {day} by day`)
				t.truthy(late <= 3, `{late} neighbourhood sounds 00:00 to 05:00 over three nights`)
				t.truthy(sum("nature.birds", 6, 18) >= 20, `{sum("nature.birds", 6, 18)} birdsongs by day`)
				t.eq(sum("nature.birds", 21, 3), 0, "no birdsong at night (21:00 to 04:00)")
				t.eq(sum("town.mower", 20, 7), 0, "no mower outside the day")
				t.eq(sum("town.kids", 21, 7), 0, "no kids outside the day")
				t.eq(sum("nature.owl", 6, 20), 0, "no owl by day")
				-- each shot placed far round the listener (never in the ear), at its distance or the nearest such place
				for _, e in r.handle.log() do
					local c = Ambience.CUES[e.cue]
					local dist = c.dist :: { number }
					local d = math.sqrt((e.x - HOMES.X) ^ 2 + (e.z - HOMES.Z) ^ 2)
					t.truthy(d >= dist[1] - 1e-6 and d <= 2 * dist[2] + 1e-6, `{e.cue} {d} studs off`)
					t.truthy(e.volume > 0 and e.volume <= Ambience.CEILING, `{e.cue} at {e.volume}`)
				end
				r.handle.stop()
			end)
		end
	)

	t.test("among the homes: the wind and no crickets at noon, the crickets at 03:00", function()
		FakeEngine.with(function()
			local r = rig(HOMES, 12)
			r.run(60)
			local playing = r.handle.playing()
			t.truthy(playing["nature.wind"], "the wind in the leaves")
			t.falsy(playing["nature.crickets"], "no crickets at noon")
			t.falsy(playing["nature.dawn"], "no dawn chorus at noon")
			t.falsy(playing["nature.waves"], "no waves among the homes")
			r.clock.hour = 3
			r.run(60)
			playing = r.handle.playing()
			t.truthy(playing["nature.crickets"], "crickets at 03:00")
			t.falsy(playing["town.traffic"], "no traffic hum away from the main roads")
			r.handle.stop()
		end)
	end)

	t.test("by the river: waves and gulls by day, frogs at night; dawn in the park", function()
		FakeEngine.with(function()
			local r = rig(RIVER, 12)
			r.run(900)
			t.truthy(r.handle.playing()["nature.waves"], "waves")
			t.truthy((r.handle.counts()["nature.gulls"] or 0) >= 5, "gulls")
			t.eq(total(r.handle.counts(), "town.mower"), 0, "no mower on the quay")
			r.clock.hour = 22
			r.run(120)
			t.truthy(r.handle.playing()["nature.frogs"], "frogs at 22:00")
			r.handle.stop()
			local p = rig(PARK, 6)
			p.run(120)
			t.truthy(p.handle.playing()["nature.dawn"], "the dawn chorus at 06:00")
			t.truthy(p.handle.levels()["nature.dawn"] > 0)
			p.handle.stop()
		end)
	end)

	t.test("silent within a second down a drain or in a minigame, nothing played there", function()
		FakeEngine.with(function()
			for _, which in { "underground", "minigame" } do
				local r = rig(HOMES, 12)
				r.run(60)
				t.truthy(next(r.handle.playing()) ~= nil, "something plays first");
				(r.flags :: any)[which] = true
				local before = total(r.handle.counts(), "")
				r.run(1.5)
				for _, s in sounds(r) do
					t.truthy(not s.Playing, `{which}: {s.Name} stopped`)
					if string.sub(s.Name, 1, 9) == "Ambience_" then
						t.near(s.Volume, 0, 1e-9, `{which}: {s.Name} silent`)
					end
				end
				r.run(900)
				t.eq(total(r.handle.counts(), ""), before, `{which}: nothing played in 15 minutes`)
				t.eq(next(r.handle.playing()), nil, `{which}: nothing playing`); -- and back
				(r.flags :: any)[which] = false
				r.run(60)
				t.truthy(r.handle.playing()["nature.wind"], `{which}: back above ground`)
				r.handle.stop()
			end
		end)
	end)

	t.test("the local player's InMinigame attribute silences it without being told", function()
		FakeEngine.with(function()
			local holder = FakeEngine.new("Folder", "Terrain")
			holder.Parent = workspace
			local handle = TownAmbience.start({
				current = function(): Model?
					return nil
				end,
				listener = function(): Vector3?
					return HOMES
				end,
				hour = function(): number
					return 12
				end,
				underground = function(): boolean
					return false
				end,
				indoor = function(): boolean
					return false
				end,
				duck = function(): boolean
					return false
				end,
				map = map,
				loop = false,
				parent = holder,
			})
			game:GetService("Players").LocalPlayer:SetAttribute("InMinigame", "pinball_1")
			for _ = 1, 10 do
				handle.step(TICK)
			end
			t.truthy(handle.state().minigame, "in a minigame")
			t.eq(next(handle.playing()), nil, "silent")
			game:GetService("Players").LocalPlayer:SetAttribute("InMinigame", nil)
			handle.stop()
		end)
	end)

	t.test("indoors: lower and muffled; out again: back", function()
		FakeEngine.with(function()
			local r = rig(HOMES, 12)
			r.run(60)
			local wind = soundNamed(r, bed("nature.wind"))
			local out = wind.Volume
			t.truthy(out > 0, "the wind outside")
			r.flags.indoor = true
			r.run(30)
			t.near(wind.Volume, out * Ambience.INDOOR_GAIN, 1e-3, "the wind indoors")
			local eq = game:GetService("SoundService"):FindFirstChild(TownAmbience.GROUP):FindFirstChild("Muffle")
			t.near(eq.HighGain, Ambience.MUFFLE.high, 0.05, "muffled")
			t.truthy(r.handle.state().indoor > 0.99)
			r.flags.indoor = false
			r.run(30)
			t.near(wind.Volume, out, 1e-3, "the wind outside again")
			t.near(eq.HighGain, 0, 0.05, "clear")
			-- ducked under the balloon's burner
			r.flags.duck = true
			r.run(30)
			t.near(wind.Volume, out * Ambience.DUCK, 1e-3, "ducked")
			r.handle.stop()
		end)
	end)

	t.test("a slow crossfade: the beds ease to a new place and a new hour, never jump", function()
		FakeEngine.with(function()
			local r = rig(HOMES, 12)
			r.run(60)
			local waves = soundNamed(r, bed("nature.waves"))
			t.near(waves.Volume or 0, 0, 1e-9, "no waves among the homes")
			r.at.v = RIVER
			r.handle.step(TICK)
			local one = waves.Volume or 0
			t.truthy(one < 0.25 * Ambience.CUES["nature.waves"].volume, `{one}: not at once`)
			r.run(30)
			t.near(waves.Volume, Ambience.CUES["nature.waves"].volume, 1e-3, "in full by the river")
			r.handle.stop()
		end)
	end)

	t.test("stop() leaves nothing behind", function()
		FakeEngine.with(function()
			local r = rig(HOMES, 12)
			r.run(120)
			r.handle.stop()
			t.eq(#sounds(r), 0, "no Sound left")
			t.eq(game:GetService("SoundService"):FindFirstChild(TownAmbience.GROUP), nil, "no group")
			t.eq(#r.holder:GetChildren(), 0, "no attachment")
			r.handle.step(TICK) -- (a late step does nothing)
		end)
	end)
end
