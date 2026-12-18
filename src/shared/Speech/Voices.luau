--!strict
-- ReplicatedStorage.Shared.Speech.Voices
-- How a townsperson's line sounds when it is spoken aloud (owner D51 amendment, 2026-12-17: "Want spoken voices",
-- "use api if possible"). Client/World/TownVoices speaks every line the server writes on a body (Say then SayAt,
-- Speech/SpeechRules) with Roblox's runtime text-to-speech (AudioTextToSpeech -> Wire -> AudioEmitter on the body),
-- no uploads; the bubble still shows. This module is the pure part: who sounds like what, how a line's situation
-- colours it, who gets one of the few voices, and how few requests are made.
--   * A person's voice: one of the natural English voices of the AudioTextToSpeech VoiceId list (creator-docs
--     audio/objects "List of artificial voices": 1 British male, 2 British female, 3 US male #1, 4 US female #1,
--     5 US male #2, 6 US female #2, 7 Australian male, 8 Australian female; never the retro 9 and 10 or the host 11)
--     picked by a hash of the body's ActorId, with a small pitch (semitones) and speed of their own from the same
--     hash: the same person always sounds the same, on every screen and every server. The police and the hospital
--     people keep their own sets and a narrower spread, and take a situation's colour by half (they stay level).
--   * A situation's colour (MOOD): frightened (spotting, fleeing, bitten, witness, jumped at) a bit faster and higher;
--     alert (a crowd at a scene, something overhead, a near miss) a little; hurt (the patient, the symptoms) a little
--     lower and slower; calm (the crew, the nurse, the cured, the friendly word) as the person is. The situation is
--     the body's SaySituation attribute when a server writes one (none does yet), else found from the line's text in
--     Speech/Lines (situationOf); a line from nowhere in Lines is calm.
--   * Who gets a voice (assign): at most MAX_SPEAKING at once out of a POOL reused; nearest first; a line that finds
--     every voice taken by someone nearer is dropped, never queued to be said late. The same person speaking again
--     takes their own voice; a much nearer line takes the farthest one's.
--   * Requests (gate): every new line is a text-to-speech request. Roblox allows 1 + 6 x players requests a minute per
--     experience and 4 a second per user (AudioTextToSpeech reference); this client keeps to RATE a minute with a
--     BURST and at most PER_SECOND in any second, waits after a failed one (BACKOFF) and gives up for the session after
--     GIVE_UP failures in a row. A line its voice has already loaded (the same person, the same words) is no request.
--   * The text spoken (spoken): the line as shown, words in capitals said as words (WRONG -> wrong), at most
--     MAX_TEXT (300) characters, Roblox's limit.
-- Interface: VOICE_SETS, KIND_OF, MOOD, MOOD_OF, STAFF_MOOD, SPREAD, ATTR_SITUATION, POOL, MAX_SPEAKING, CUT_MARGIN,
--   FRESH, LATE, RANGE, CURVE, LEVEL, MAX_TEXT, RATE, BURST, PER_SECOND, BACKOFF, GIVE_UP, NEAR_IN_GAME;
--   hash(s) -> 32-bit number; kindOf(variant) -> kind; person(id, variant?) -> Person; situationOf(text) -> string?;
--   moodOf(situation?, text) -> mood; voice(id, variant?, situation?, text) -> Line; key(line) -> string;
--   spoken(text) -> string; estimate(text, speed) -> seconds; attenuation(dist) -> volume (CURVE read the engine's way); fresh(now, sayAt) -> boolean;
--   hearable(Where) -> boolean; assign(slots, wants, max?, margin?) -> { [want index]: slot index };
--   gate() -> Gate; open(gate, now) -> boolean; spend(gate, now); result(gate, now, ok); T (the types, as values)
-- Pure: no engine, no clock of its own, no side effects on require.

local Lines = require("./Lines")

local Voices = {}

-- the voice sets by kind of person (AudioTextToSpeech.VoiceId strings)
Voices.VOICE_SETS = table.freeze({
	town = table.freeze({ "1", "2", "3", "4", "5", "6", "7", "8" }),
	police = table.freeze({ "3", "5", "4", "6" }), -- the US voices: level, official
	medic = table.freeze({ "2", "1", "4", "8" }), -- the hospital and the ambulance crew: calm, clear
}) :: { [string]: { string } }

-- the body's Variant attribute (Actors/Species human variants) -> the kind of voice
Voices.KIND_OF = table.freeze({
	police = "police",
	hospitalStaff = "medic",
	ambulanceCrew = "medic",
}) :: { [string]: string }

-- a person's own spread round the voice's natural pitch (semitones, +-) and speed (x, +-)
Voices.SPREAD = table.freeze({
	town = table.freeze({ pitch = 1.5, speed = 0.08 }),
	police = table.freeze({ pitch = 0.8, speed = 0.05 }),
	medic = table.freeze({ pitch = 0.8, speed = 0.05 }),
}) :: { [string]: { pitch: number, speed: number } }

-- a situation's colour: semitones added and a speed factor
Voices.MOOD = table.freeze({
	calm = table.freeze({ pitch = 0, speed = 1 }),
	alert = table.freeze({ pitch = 0.6, speed = 1.06 }),
	frightened = table.freeze({ pitch = 1.6, speed = 1.14 }),
	hurt = table.freeze({ pitch = -0.6, speed = 0.92 }),
}) :: { [string]: { pitch: number, speed: number } }

-- every situation of Speech/Lines and its colour (a new group must be given one: the spec checks)
Voices.MOOD_OF = table.freeze({
	spotting = "frightened",
	fleeing = "frightened",
	bitten = "frightened",
	witness = "frightened",
	jumpedAt = "frightened",
	bystander = "alert",
	rafters = "alert",
	drain = "alert",
	stakeout = "alert",
	overhead = "alert",
	overheadWire = "alert",
	overheadFence = "alert",
	overheadTree = "alert",
	overheadRoof = "alert",
	overheadWary = "alert",
	rideClose = "alert",
	bumped = "alert",
	patient = "hurt",
	symptoms = "hurt",
	crew = "calm",
	nurse = "calm",
	cured = "calm",
	helperCheck = "alert",
	helperCall = "alert",
	helperComfort = "calm",
	helperWave = "alert",
	helperStep = "calm",
	doctor = "calm",
	recovering = "calm",
	overheadUneasy = "calm",
	overheadReply = "calm",
	overheadLost = "calm",
	squirrelNear = "calm",
}) :: { [string]: string }

Voices.STAFF_MOOD = 0.5 -- the police and the hospital people take a situation's colour by this much

-- the body attribute a server may write next to Say with the line's situation (none does yet: the text tells)
Voices.ATTR_SITUATION = "SaySituation"

Voices.POOL = 4 -- voices made once and reused (AudioTextToSpeech + Wire + AudioEmitter each)
Voices.MAX_SPEAKING = 2 -- at once, loading or speaking
Voices.CUT_MARGIN = 12 -- studs: a new line takes a busy voice only from someone this much farther off
Voices.FRESH = 1.25 -- s: a line older than this when it reaches the client is not spoken (a body streamed in)
Voices.LATE = 1.5 -- s: and one whose speech is not ready this long after it arrived is dropped, not said late
Voices.RANGE = 80 -- studs (speech.rangeSt, the bubbles' range): no voice beyond, silent at it
-- the emitter's volume over distance (AudioEmitter:SetDistanceAttenuation: points joined by straight lines, flat
-- beyond the ends): full close by, half at about 35 studs, nothing at RANGE
Voices.CURVE = table.freeze({
	[0] = 1,
	[10] = 1,
	[25] = 0.72,
	[45] = 0.4,
	[65] = 0.14,
	[80] = 0,
}) :: { [number]: number }
-- AudioTextToSpeech.Volume. The audio API's unit gain (AudioPlayer and AudioTextToSpeech default to 1) is about a
-- legacy Sound at its default 0.5, so this is about Sound.Volume 0.16: above the town ambience (Audio/Ambience
-- CEILING 0.12), under the game's effects (0.2 to 0.7). One number for Studio's ear to settle.
Voices.LEVEL = 0.32
Voices.MAX_TEXT = 300 -- AudioTextToSpeech.Text's limit

-- requests (see the header)
Voices.RATE = 5 -- a minute, this client (the experience allows 6 a minute per player in it)
Voices.BURST = 3
Voices.PER_SECOND = 3 -- in any one second (Roblox allows 4 a second per user)
Voices.BACKOFF = table.freeze({ 15, 60, 240 }) -- s of quiet after the 1st, 2nd, 3rd+ failure in a row
Voices.GIVE_UP = 5 -- failures in a row: no voices for the rest of the session

-- in a minigame the listener hears only people this near their own body (the same room: the lane hall, the lounge)
Voices.NEAR_IN_GAME = table.freeze({ across = 40, up = 12 })

export type Person = { kind: string, voiceId: string, pitch: number, speed: number }
export type Line = {
	voiceId: string,
	pitch: number, -- AudioTextToSpeech.Pitch, semitones (-12 .. 12)
	speed: number, -- AudioTextToSpeech.Speed (0.5 .. 2)
	volume: number, -- AudioTextToSpeech.Volume
	text: string, -- what is spoken
	mood: string,
	situation: string?,
}
export type Slot = { busy: boolean, body: any?, dist: number, key: string?, used: number }
export type Want = { body: any, dist: number, key: string }
export type Where = {
	dist: number, -- studs from the listener (the camera)
	range: number?, -- default RANGE
	mine: boolean?, -- a body the local player drives
	inGame: boolean?, -- the listener is in a minigame
	across: number?, -- then: studs across from the listener's own body to the speaker
	up: number?, -- and up or down
}
export type Gate = {
	tokens: number,
	at: number?, -- when the tokens were last topped up
	recent: { number }, -- the times of the requests in the last second
	fails: number, -- failures in a row
	quietUntil: number,
	off: boolean,
	requests: number,
}

-- the types above as values, for modules that reach this one through Import.shared (typeof(Voices.T.Line))
Voices.T = ({} :: any) :: { Person: Person, Line: Line, Slot: Slot, Want: Want, Where: Where, Gate: Gate }

-- 32-bit multiply without losing bits to the double (each partial product stays under 2^53)
local function mul32(a: number, b: number): number
	local lo = a * bit32.band(b, 0xffff)
	local hi = (a * bit32.rshift(b, 16)) % 0x10000
	return (lo + hi * 0x10000) % 0x100000000
end

-- hash(s): FNV-1a over the bytes, then murmur3's finaliser (neighbouring ids, human_12 and human_13, land far apart)
function Voices.hash(s: string): number
	local h = 2166136261
	for i = 1, #s do
		h = mul32(bit32.bxor(h, string.byte(s, i)), 16777619)
	end
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85ebca6b)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xc2b2ae35)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h
end

function Voices.kindOf(variant: any): string
	return if type(variant) == "string" then Voices.KIND_OF[variant] or "town" else "town"
end

-- three independent fractions in [0, 1] from one hash (11 bits each, from different places in it)
local function fractions(h: number): (number, number, number)
	return bit32.band(h, 0x7ff) / 0x7ff, bit32.band(bit32.rshift(h, 11), 0x7ff) / 0x7ff, bit32.rshift(h, 22) / 0x3ff
end

local function round(x: number, step: number): number
	return math.floor(x / step + 0.5) * step
end

-- person(id, variant): the voice a person always has (id: the body's ActorId, or its name)
function Voices.person(id: string, variant: any?): Person
	local kind = Voices.kindOf(variant)
	local set = Voices.VOICE_SETS[kind]
	local spread = Voices.SPREAD[kind]
	local h = Voices.hash(id)
	local pick = h % #set
	local _, u2, u3 = fractions(Voices.hash(id .. "#voice"))
	return {
		kind = kind,
		voiceId = set[pick + 1],
		pitch = round((u2 * 2 - 1) * spread.pitch, 0.05),
		speed = round(1 + (u3 * 2 - 1) * spread.speed, 0.01),
	}
end

-- the line -> situation index of Speech/Lines (built once; the first group in SITUATIONS order wins)
local index: { [string]: string }? = nil
local function lineIndex(): { [string]: string }
	if index == nil then
		local out: { [string]: string } = {}
		for _, situation in Lines.SITUATIONS do
			for _, line in Lines.of(situation) do
				if out[line] == nil then
					out[line] = situation
				end
			end
		end
		index = out
	end
	return index :: { [string]: string }
end

function Voices.situationOf(text: any): string?
	if type(text) ~= "string" then
		return nil
	end
	return lineIndex()[text]
end

-- moodOf(situation, text): the situation's colour, else the one of the group the text is in, else calm
function Voices.moodOf(situation: any?, text: any): string
	if type(situation) == "string" and Voices.MOOD_OF[situation] then
		return Voices.MOOD_OF[situation]
	end
	local found = Voices.situationOf(text)
	return if found then Voices.MOOD_OF[found] or "calm" else "calm"
end

-- spoken(text): what the voice is given (capitals said as words, spaces tidied, at most MAX_TEXT characters)
function Voices.spoken(text: string): string
	local s = string.gsub(text, "%f[%a]%u%u%u+%f[%A]", string.lower)
	s = string.gsub(s, "%s+", " ")
	s = string.match(s, "^%s*(.-)%s*$") or ""
	if #s > Voices.MAX_TEXT then
		local cut = string.sub(s, 1, Voices.MAX_TEXT)
		local word = string.match(cut, "^(.*)%s%S*$")
		s = if word and #word > 0 then word else cut
	end
	return s
end

-- voice(id, variant, situation, text): everything the AudioTextToSpeech is set to for this line
function Voices.voice(id: string, variant: any?, situation: any?, text: string): Line
	local p = Voices.person(id, variant)
	local moodName = Voices.moodOf(situation, text)
	local mood = Voices.MOOD[moodName]
	local k = if p.kind == "town" then 1 else Voices.STAFF_MOOD
	local found = if type(situation) == "string" and Voices.MOOD_OF[situation] then situation else nil
	return {
		voiceId = p.voiceId,
		pitch = math.clamp(round(p.pitch + mood.pitch * k, 0.05), -12, 12),
		speed = math.clamp(round(p.speed * (1 + (mood.speed - 1) * k), 0.01), 0.5, 2),
		volume = Voices.LEVEL,
		text = Voices.spoken(text),
		mood = moodName,
		situation = found or Voices.situationOf(text),
	}
end

-- key(line): what a loaded voice holds (the same key needs no new request)
function Voices.key(line: Line): string
	return `{line.voiceId}|{line.pitch}|{line.speed}|{line.text}`
end

-- attenuation(dist): CURVE as the engine reads it (straight lines between points, flat beyond the ends)
function Voices.attenuation(dist: number): number
	local keys: { number } = {}
	for k in Voices.CURVE do
		table.insert(keys, k)
	end
	table.sort(keys)
	if dist <= keys[1] then
		return Voices.CURVE[keys[1]]
	end
	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if dist <= b then
			local va, vb = Voices.CURVE[a], Voices.CURVE[b]
			return va + (vb - va) * (dist - a) / (b - a)
		end
	end
	return Voices.CURVE[keys[#keys]]
end

-- estimate(text, speed): about how long a line takes to say (seconds), for when the engine has not told
-- (AudioTextToSpeech.TimeLength): a little over a third of a second a word, a pause per sentence break
function Voices.estimate(text: string, speed: number): number
	local words = 0
	for _ in string.gmatch(text, "%S+") do
		words += 1
	end
	local breaks = 0
	for _ in string.gmatch(text, "[%.!%?]+%s") do
		breaks += 1
	end
	return (0.35 + words * 0.36 + breaks * 0.25) / math.max(0.5, speed)
end

-- fresh(now, sayAt): a line just said (on the server clock, with the client's lag), worth saying aloud
function Voices.fresh(now: number, sayAt: any): boolean
	if type(sayAt) ~= "number" or sayAt ~= sayAt then
		return false
	end
	local age = now - sayAt
	return age >= -2 and age <= Voices.FRESH
end

-- hearable(where): within range, not the local player's own body, and in a minigame only from the same room
function Voices.hearable(w: Where): boolean
	if w.mine then
		return false
	end
	if not (w.dist == w.dist) or w.dist > (w.range or Voices.RANGE) then
		return false
	end
	if w.inGame then
		local across, up = w.across, w.up
		if across == nil or up == nil then
			return false
		end
		return across <= Voices.NEAR_IN_GAME.across and math.abs(up) <= Voices.NEAR_IN_GAME.up
	end
	return true
end

-- assign(slots, wants, max, margin): which voice each new line gets (want index -> slot index; a want left out is
-- dropped). Nearest want first. The same body's busy voice is its own to take; else a free voice (one that already
-- holds this key, else the one used longest ago) while fewer than `max` are busy; else the farthest busy voice if it
-- is more than `margin` farther off than this want; else nothing. Slots are not changed.
function Voices.assign(slots: { Slot }, wants: { Want }, max: number?, margin: number?): { [number]: number }
	local cap = max or Voices.MAX_SPEAKING
	local cut = margin or Voices.CUT_MARGIN
	local order: { number } = {}
	for i in wants do
		table.insert(order, i)
	end
	table.sort(order, function(a: number, b: number): boolean
		local da, db = wants[a].dist, wants[b].dist
		if da ~= db then
			return da < db
		end
		return a < b
	end)
	-- a working copy of who holds what
	local busy: { boolean } = {}
	local body: { any } = {}
	local dist: { number } = {}
	local fixed: { boolean } = {} -- given out in this pass
	local count = 0
	for i, s in slots do
		busy[i], body[i], dist[i], fixed[i] = s.busy, s.body, s.dist, false
		if s.busy then
			count += 1
		end
	end
	local out: { [number]: number } = {}
	local seen: { [any]: boolean } = {}
	for _, wi in order do
		local w = wants[wi]
		if seen[w.body] then
			continue -- (one line per person per pass: the nearest copy is it)
		end
		local chosen: number? = nil
		for i in slots do
			if busy[i] and body[i] == w.body and not fixed[i] then
				chosen = i
				break
			end
		end
		if chosen == nil and count < cap then
			local best: number? = nil
			for i, s in slots do
				if not busy[i] then
					if s.key == w.key then
						best = i
						break
					end
					if best == nil or s.used < slots[best :: number].used then
						best = i
					end
				end
			end
			if best then
				chosen = best
				count += 1
			end
		end
		if chosen == nil then
			local far: number? = nil
			for i in slots do
				if busy[i] and not fixed[i] and (far == nil or dist[i] > dist[far :: number]) then
					far = i
				end
			end
			if far and dist[far] > w.dist + cut then
				chosen = far
			end
		end
		if chosen then
			local c = chosen :: number
			busy[c], body[c], dist[c], fixed[c] = true, w.body, w.dist, true
			out[wi] = c
			seen[w.body] = true
		end
	end
	return out
end

-- the request gate
function Voices.gate(): Gate
	return {
		tokens = Voices.BURST,
		at = nil,
		recent = {},
		fails = 0,
		quietUntil = -math.huge,
		off = false,
		requests = 0,
	}
end

local function topUp(g: Gate, now: number)
	if g.at == nil then
		g.at = now
		return
	end
	local dt = math.max(0, now - (g.at :: number))
	g.tokens = math.min(Voices.BURST, g.tokens + dt * Voices.RATE / 60)
	g.at = now
end

-- open(gate, now): may a request be made now
function Voices.open(g: Gate, now: number): boolean
	if g.off or now < g.quietUntil then
		return false
	end
	local recent = g.recent
	while #recent > 0 and now - recent[1] >= 1 do
		table.remove(recent, 1)
	end
	if #recent >= Voices.PER_SECOND then
		return false
	end
	topUp(g, now)
	return g.tokens >= 1
end

-- spend(gate, now): a request is made
function Voices.spend(g: Gate, now: number)
	topUp(g, now)
	g.tokens = math.max(0, g.tokens - 1)
	table.insert(g.recent, now)
	g.requests += 1
end

-- result(gate, now, ok): how it went (a failure: quiet for a while; GIVE_UP in a row: off)
function Voices.result(g: Gate, now: number, ok: boolean)
	if ok then
		g.fails = 0
		return
	end
	g.fails += 1
	if g.fails >= Voices.GIVE_UP then
		g.off = true
		return
	end
	g.quietUntil = now + Voices.BACKOFF[math.min(g.fails, #Voices.BACKOFF)]
end

return Voices
