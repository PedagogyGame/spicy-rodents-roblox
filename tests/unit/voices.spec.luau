--!strict
-- Townspeople's lines spoken aloud (owner D51 amendment: "Want spoken voices", "use api if possible"; Shared/Speech/
-- Voices, played by Client/World/TownVoices with Roblox's text-to-speech, no uploads). Here, the pure part: a person
-- always has the same voice, pitch and speed (from their id), spread over the natural English voices, the police and
-- the hospital people their own; a frightened line a bit higher and faster, a hurt one lower and slower, a calm one as
-- the person is, the situation found from the line's text when the body does not carry it; the words spoken are the
-- bubble's (nothing added; capitals said as words; Roblox's 300-character limit); the volume over distance gone by the
-- bubbles' 80 studs; who gets one of the few voices (nearest first, two at once, the rest dropped); and requests kept
-- under Roblox's limits, backing off and giving up on failure.
-- The engine on a fake engine (the rig made once and reused, the emitter on the speaker's head, two at once nearest
-- first, out of range / own body / stale / another room in a minigame silent, failures silent, stop()) is in
-- tests/isolated/town_voices.luau, run in its own Lune process; each of its cases is reported here as its own test.
-- How it sounds (the level beside the ambience, the voices, the 3D) only Studio can tell.
local Voices = require("@shared/Speech/Voices")
local Lines = require("@shared/Speech/Lines")
local Ambience = require("@shared/Audio/Ambience")
local Tunables = require("@shared/Config/Tunables")
local Isolated = require("@tests/lib/Isolated")

local function ids(n: number): { string }
	local out = {}
	for i = 1, n do
		table.insert(out, `human_{i}`)
	end
	return out
end

return function(t)
	t.test("a person always sounds the same: the voice, pitch and speed come from their id", function()
		for _, id in { "human_1", "human_42", "squirrel_7", "" } do
			t.deepEq(Voices.person(id), Voices.person(id), id)
			t.eq(Voices.hash(id), Voices.hash(id))
		end
		t.eq(Voices.hash("human_12"), Voices.hash("human_12"))
		t.truthy(Voices.hash("human_12") ~= Voices.hash("human_13"))
		for _, id in ids(200) do
			local h = Voices.hash(id)
			t.truthy(h >= 0 and h < 2 ^ 32 and h == math.floor(h), `{id}: {h} is a 32-bit whole number`)
		end
	end)

	t.test(
		"the town's voices are spread over the eight natural English voices, never the retro or host ones",
		function()
			local count: { [string]: number } = {}
			local pitches: { [number]: boolean } = {}
			local n = 800
			for _, id in ids(n) do
				local p = Voices.person(id, "townsperson")
				t.eq(p.kind, "town")
				count[p.voiceId] = (count[p.voiceId] or 0) + 1
				t.truthy(p.pitch >= -1.5 and p.pitch <= 1.5, `{id} pitch {p.pitch}`)
				t.truthy(p.speed >= 0.92 - 1e-9 and p.speed <= 1.08 + 1e-9, `{id} speed {p.speed}`)
				pitches[p.pitch] = true
			end
			for _, v in Voices.VOICE_SETS.town do
				local c = count[v] or 0
				t.truthy(c >= n / 8 * 0.6 and c <= n / 8 * 1.4, `voice {v} is {c} of {n}`)
			end
			for v in count do
				t.truthy(table.find(Voices.VOICE_SETS.town, v) ~= nil, `voice {v} is not a town voice`)
			end
			for _, set in Voices.VOICE_SETS do
				for _, v in set do
					local n2 = tonumber(v)
					t.truthy(n2 ~= nil and n2 >= 1 and n2 <= 8, `{v}: only the British, US and Australian voices 1-8`)
				end
			end
			local distinct = 0
			for _ in pitches do
				distinct += 1
			end
			t.truthy(distinct >= 30, `people's pitches differ ({distinct} distinct)`)
			-- neighbours are not alike
			local same = 0
			for i = 1, 100 do
				local a, b = Voices.person(`human_{i}`), Voices.person(`human_{i + 1}`)
				if a.voiceId == b.voiceId and a.pitch == b.pitch then
					same += 1
				end
			end
			t.truthy(same <= 3, `{same} of 100 neighbours sound alike`)
		end
	)

	t.test("the police and the hospital people keep their own voices, with a narrower spread", function()
		t.eq(Voices.kindOf("police"), "police")
		t.eq(Voices.kindOf("hospitalStaff"), "medic")
		t.eq(Voices.kindOf("ambulanceCrew"), "medic")
		t.eq(Voices.kindOf("townsperson"), "town")
		t.eq(Voices.kindOf("shopWorker"), "town")
		t.eq(Voices.kindOf(nil), "town")
		t.eq(Voices.kindOf(42), "town")
		for _, kind in { "police", "medic" } do
			local variant = if kind == "police" then "police" else "hospitalStaff"
			local used: { [string]: boolean } = {}
			for _, id in ids(200) do
				local p = Voices.person(id, variant)
				t.eq(p.kind, kind)
				t.truthy(table.find(Voices.VOICE_SETS[kind], p.voiceId) ~= nil)
				t.truthy(math.abs(p.pitch) <= Voices.SPREAD[kind].pitch + 1e-9)
				used[p.voiceId] = true
			end
			for _, v in Voices.VOICE_SETS[kind] do
				t.truthy(used[v], `{kind} voice {v} is used`)
			end
		end
	end)

	t.test("every situation of Speech/Lines has a colour, and every line's situation is found from its text", function()
		for _, s in Lines.SITUATIONS do
			local mood = Voices.MOOD_OF[s]
			t.truthy(mood ~= nil and Voices.MOOD[mood] ~= nil, `situation {s} has no mood in Voices.MOOD_OF`)
		end
		for s in Voices.MOOD_OF do
			t.truthy(table.find(Lines.SITUATIONS, s) ~= nil, `Voices.MOOD_OF names {s}, which Lines does not have`)
		end
		for _, s in Lines.SITUATIONS do
			for _, line in Lines.of(s) do
				local found = Voices.situationOf(line)
				t.truthy(found ~= nil, `"{line}" is not found`)
				-- a line in two groups would be coloured by the first: both must agree
				t.eq(Voices.MOOD_OF[found :: string], Voices.MOOD_OF[s], `"{line}" ({s}, found as {found})`)
				t.eq(Voices.moodOf(nil, line), Voices.MOOD_OF[s])
			end
		end
		t.eq(Voices.situationOf("Something no one in town says"), nil)
		t.eq(Voices.situationOf(nil), nil)
		t.eq(Voices.moodOf(nil, "Something no one in town says"), "calm")
		-- the owner's frightened lines (D51) are frightened
		for _, line in { Lines.THE_LINE, "Oh no, it's that squirrel!", "Everybody run!", "It's going to get us all!" } do
			t.eq(Voices.moodOf(nil, line), "frightened", line)
		end
		t.eq(Voices.moodOf(nil, "Aw, a squirrel."), "calm")
		t.eq(Voices.moodOf(nil, "I don't feel so good..."), "hurt")
		-- the body's own situation, when a server writes one, comes first
		t.eq(Voices.moodOf("nurse", Lines.THE_LINE), "calm")
		t.eq(Voices.moodOf("notASituation", Lines.THE_LINE), "frightened", "an unknown one falls back on the text")
	end)

	t.test("frightened lines a bit higher and faster, hurt ones lower and slower, calm as the person is", function()
		for _, id in ids(60) do
			local calm = Voices.voice(id, "townsperson", "squirrelNear", "Aw, a squirrel.")
			local scared = Voices.voice(id, "townsperson", nil, Lines.THE_LINE)
			local hurt = Voices.voice(id, "townsperson", nil, "I need a doctor!")
			local alert = Voices.voice(id, "townsperson", nil, "Give them some room!")
			local p = Voices.person(id, "townsperson")
			t.eq(calm.voiceId, p.voiceId)
			t.eq(scared.voiceId, p.voiceId, "the same voice whatever the situation")
			t.near(calm.pitch, p.pitch, 1e-9)
			t.near(calm.speed, p.speed, 1e-9)
			t.near(scared.pitch - calm.pitch, Voices.MOOD.frightened.pitch, 0.051)
			t.truthy(scared.speed > calm.speed and scared.speed <= calm.speed * 1.2, `{scared.speed} vs {calm.speed}`)
			t.truthy(alert.pitch > calm.pitch and alert.pitch < scared.pitch)
			t.truthy(hurt.pitch < calm.pitch and hurt.speed < calm.speed)
			t.eq(scared.mood, "frightened")
			t.eq(scared.situation, "spotting")
			t.eq(calm.situation, "squirrelNear")
			for _, l in { calm, scared, hurt, alert } do
				t.truthy(l.pitch >= -12 and l.pitch <= 12 and l.speed >= 0.5 and l.speed <= 2)
				t.eq(l.volume, Voices.LEVEL)
			end
		end
		-- staff stay level: half the colour
		for _, id in ids(30) do
			local calm = Voices.voice(id, "police", "stakeout", "It went down the drain!")
			local base = Voices.person(id, "police")
			t.near(calm.pitch - base.pitch, Voices.MOOD.alert.pitch * Voices.STAFF_MOOD, 0.051)
		end
	end)

	t.test(
		"the words spoken are the bubble's: nothing added, capitals said as words, at most 300 characters",
		function()
			t.eq(Voices.spoken("What is WRONG with that squirrel?!"), "What is wrong with that squirrel?!")
			t.eq(Voices.spoken("Why is it RED?!"), "Why is it red?!")
			t.eq(Voices.spoken("I am NOT following it down there."), "I am not following it down there.")
			t.eq(
				Voices.spoken("I told you about those squirrels!"),
				"I told you about those squirrels!",
				"a lone I stays"
			)
			t.eq(Voices.spoken("  Oh   my!  "), "Oh my!")
			for _, line in Lines.all() do
				local said = Voices.spoken(line)
				t.eq(string.lower(said), string.lower(line), `"{line}" is spoken word for word`)
				t.truthy(#said <= Voices.MAX_TEXT)
			end
			local long = string.rep("squirrel ", 60)
			local said = Voices.spoken(long)
			t.truthy(#said <= 300 and #said > 280, `cut to {#said}`)
			t.truthy(string.sub(said, -8) == "squirrel", "cut at a word")
			t.eq(Voices.MAX_TEXT, 300)
		end
	)

	t.test("the voice fades out by the bubbles' 80 studs", function()
		t.eq(Voices.RANGE, Tunables.get("speech.rangeSt"))
		t.eq(Voices.attenuation(0), 1)
		t.eq(Voices.attenuation(10), 1)
		t.eq(Voices.attenuation(Voices.RANGE), 0)
		t.eq(Voices.attenuation(200), 0)
		local a35 = Voices.attenuation(35)
		t.truthy(a35 > 0.4 and a35 < 0.7, `half-ish at 35 studs ({a35})`)
		local last = 1
		for d = 0, 100, 0.5 do
			local a = Voices.attenuation(d)
			t.truthy(a <= last + 1e-12 and a >= 0 and a <= 1, `monotone at {d}`)
			last = a
		end
		local n = 0
		for k, v in Voices.CURVE do
			n += 1
			t.truthy(k >= 0 and v >= 0 and v <= 1)
		end
		t.truthy(n >= 2 and n <= 400, "AudioEmitter:SetDistanceAttenuation takes up to 400 points")
	end)

	t.test("the level sits above the town ambience and under the effects; two voices of a pool of four", function()
		-- (the audio API's unit gain is taken as a legacy Sound at its default 0.5; Studio's ear has the last word)
		local asSound = Voices.LEVEL * 0.5
		t.truthy(asSound > Ambience.CEILING, `{asSound} over the ambience's {Ambience.CEILING}`)
		t.truthy(asSound < 0.2, `{asSound} under the effects' 0.2`)
		t.truthy(Voices.LEVEL > 0 and Voices.LEVEL <= 3, "AudioTextToSpeech.Volume is 0 to 3")
		t.eq(Voices.MAX_SPEAKING, 2)
		t.eq(Voices.POOL, 4)
	end)

	t.test(
		"a line is spoken only when fresh, in range, not the player's own body, and in a game only from the room",
		function()
			t.truthy(Voices.fresh(100, 100))
			t.truthy(Voices.fresh(101, 100))
			t.truthy(not Voices.fresh(100 + Voices.FRESH + 0.01, 100), "a body that streamed in mid-line is not voiced")
			t.truthy(Voices.fresh(100, 101.5), "the client's clock trails a little")
			t.truthy(not Voices.fresh(100, 110))
			t.truthy(not Voices.fresh(100, nil))
			t.truthy(not Voices.fresh(100, 0 / 0))
			t.truthy(Voices.hearable({ dist = 40 }))
			t.truthy(Voices.hearable({ dist = 80 }))
			t.truthy(not Voices.hearable({ dist = 80.5 }))
			t.truthy(not Voices.hearable({ dist = 50, range = 40 }))
			t.truthy(not Voices.hearable({ dist = 5, mine = true }), "never the body this player drives")
			t.truthy(not Voices.hearable({ dist = 0 / 0 }))
			t.truthy(Voices.hearable({ dist = 30, inGame = true, across = 25, up = 2 }), "the same room")
			t.truthy(not Voices.hearable({ dist = 30, inGame = true, across = 60, up = 0 }), "out in the street")
			t.truthy(not Voices.hearable({ dist = 30, inGame = true, across = 10, up = 20 }), "another floor")
			t.truthy(not Voices.hearable({ dist = 30, inGame = true }), "no body to measure from")
		end
	)

	t.test("who gets a voice: nearest first, two at once, the rest dropped; their own voice; a cached one", function()
		local function free(n: number): { Voices.Slot }
			local out = {}
			for i = 1, n do
				out[i] = { busy = false, body = nil, dist = 0, key = nil, used = 0 }
			end
			return out
		end
		-- three at once into four free voices: the two nearest
		local plan = Voices.assign(free(4), {
			{ body = "far", dist = 60, key = "a" },
			{ body = "near", dist = 10, key = "b" },
			{ body = "mid", dist = 30, key = "c" },
		})
		t.truthy(plan[2] ~= nil and plan[3] ~= nil and plan[1] == nil, "far is dropped")
		t.truthy(plan[2] ~= plan[3])
		-- two busy: a line from a little nearer is dropped; one from much nearer takes the farthest voice
		local slots = free(4)
		slots[1] = { busy = true, body = "a", dist = 30, key = "x", used = 1 }
		slots[3] = { busy = true, body = "b", dist = 70, key = "y", used = 2 }
		t.deepEq(Voices.assign(slots, { { body = "c", dist = 65, key = "z" } }), {}, "not nearer by the margin")
		t.deepEq(Voices.assign(slots, { { body = "c", dist = 20, key = "z" } }), { [1] = 3 }, "the farthest is cut")
		-- the same person again takes their own voice, even when two are busy
		t.deepEq(Voices.assign(slots, { { body = "b", dist = 70, key = "w" } }), { [1] = 3 })
		-- a free voice that already holds this line is chosen (no request); else the one used longest ago
		local cache = free(4)
		cache[1].used, cache[2].used, cache[3].used, cache[4].used = 5, 2, 9, 3
		cache[3].key = "same"
		t.deepEq(Voices.assign(cache, { { body = "p", dist = 5, key = "same" } }), { [1] = 3 })
		t.deepEq(Voices.assign(cache, { { body = "p", dist = 5, key = "new" } }), { [1] = 2 })
		-- one line per person per pass
		local twice =
			Voices.assign(free(4), { { body = "p", dist = 5, key = "1" }, { body = "p", dist = 6, key = "2" } })
		t.truthy(twice[1] ~= nil and twice[2] == nil)
		-- never more than MAX_SPEAKING busy after a pass, whatever comes
		for n = 1, 8 do
			local wants = {}
			for i = 1, n do
				table.insert(wants, { body = `b{i}`, dist = i * 7, key = `k{i}` })
			end
			local given = 0
			for _ in Voices.assign(free(4), wants) do
				given += 1
			end
			t.eq(given, math.min(n, 2), `{n} lines at once`)
		end
	end)

	t.test("requests stay under Roblox's limits, back off after a failure and stop after five in a row", function()
		t.truthy(Voices.RATE <= 6, "6 a minute per player is the experience's whole allowance")
		t.truthy(Voices.PER_SECOND < 4, "4 a second per user is the client's limit")
		local g = Voices.gate()
		local made = 0
		for i = 1, 10 do
			if Voices.open(g, 0.01 * i) then
				Voices.spend(g, 0.01 * i)
				made += 1
			end
		end
		t.eq(made, Voices.BURST, "a burst, then none")
		-- over ten minutes of a line every second: about RATE a minute
		g = Voices.gate()
		made = 0
		for s = 0, 600 do
			if Voices.open(g, s) then
				Voices.spend(g, s)
				made += 1
			end
		end
		t.truthy(made <= Voices.RATE * 10 + Voices.BURST + 1, `{made} in ten minutes`)
		t.truthy(made >= Voices.RATE * 10 - 1, `{made} in ten minutes`)
		t.eq(g.requests, made)
		-- in any one second, never more than PER_SECOND
		g = Voices.gate()
		g.tokens = 100
		local times: { number } = {}
		for i = 0, 200 do
			local now = i * 0.05
			if Voices.open(g, now) then
				Voices.spend(g, now)
				g.tokens = 100
				table.insert(times, now)
			end
		end
		for i = Voices.PER_SECOND + 1, #times do
			t.truthy(times[i] - times[i - Voices.PER_SECOND] >= 1 - 1e-9, "a sliding second")
		end
		-- failures: quiet for a while, longer each time, then off
		g = Voices.gate()
		Voices.result(g, 0, false)
		t.truthy(not Voices.open(g, 10))
		t.truthy(Voices.open(g, Voices.BACKOFF[1] + 0.1))
		Voices.result(g, 20, true)
		t.eq(g.fails, 0, "a success clears the count")
		for i = 1, Voices.GIVE_UP - 1 do
			Voices.result(g, 100 * i, false)
			t.truthy(not g.off)
		end
		Voices.result(g, 1000, false)
		t.truthy(g.off, "five failures in a row: no voices this session")
		t.truthy(not Voices.open(g, 1e9))
	end)

	t.test("a line's length is estimated when the engine has not said", function()
		local short = Voices.estimate("Oh my!", 1)
		local long = Voices.estimate("Did that squirrel just go into the sewer?", 1)
		t.truthy(short > 0.5 and short < 2, `{short}`)
		t.truthy(long > short and long < 5, `{long}`)
		t.truthy(Voices.estimate("Oh my!", 1.14) < short, "faster is shorter")
	end)

	Isolated.register(t, "tests/isolated/town_voices")
end
