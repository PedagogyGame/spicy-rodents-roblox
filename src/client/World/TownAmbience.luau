--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.TownAmbience
-- The town and nature ambience above ground, on this client only (owner D50; what plays when and where is the pure
-- Shared/Audio/Ambience, the sounds and their library titles are in docs/AUDIO_BUDGET.md). Cheap by design:
--   * a handful of Sound instances, made once and reused: one per BED (Ambience.CUES kind "bed": a looped sound,
--     started when its level rises above nothing and stopped when it falls back) and EMITTERS one-shot voices on
--     Attachments, each re-aimed, re-pointed and replayed for every SHOT. A positional bed (traffic, frogs, waves) is
--     heard from the middle of its places round the listener (Ambience.centre); the others are plain beds;
--   * one look every Ambience.TICK seconds on its own thread (task.wait): the clock hour, the place (Ambience.zoneAt on
--     a grid made once from the compiled data), the state; nothing per frame and no walk over the map;
--   * every ambience Sound is routed through one SoundGroup (GROUP) with an equaliser that muffles it indoors: the one
--     knob a volume setting can turn (the game has no sound settings yet; Roblox's own volume applies as ever).
-- The state: underground (ctx.underground: Main passes the storm drains' World/SewerAmbience handle; without it the
-- body's point in Shared/World/SewerLayout) or in a minigame (the local player's InMinigame attribute; the paintball
-- arena is only ever entered through one): silent within a second; indoors (the body in THE GILDED ACORN, or
-- something over the head with walls on PROBE.sides of the four sides within PROBE.side studs: a house, a shop, the
-- mall, a hollow tree): lower and muffled; high over the ground (the body's height over Shared/World/Height): fading;
-- riding a balloon while its burner fires (Shared/Rides/Balloon.burning on Client/Rides/BalloonView's clock): ducked.
-- The hour is Shared/Time/Clock's (Clock.fromEngine():game().hour), never real seconds; until the server publishes
-- its clock, FALLBACK_HOUR.
-- Interface: EMITTERS, GROUP, ROLLOFF, BED_ROLLOFF, FADE_IN, FADE_OUT, PROBE, FALLBACK_HOUR;
--   start(ctx) -> Handle; ctx = { current: () -> Model?, underground: (() -> boolean)?, minigame: (() -> boolean)?,
--   hour: (() -> number)?, indoor: ((body: Model?, at: Vector3) -> boolean)?, duck: (() -> boolean)?,
--   listener: (() -> Vector3?)? (default the body's root, else the camera), map: Ambience.Map?, seed: number?,
--   loop: boolean? (default true: its own thread every TICK; false: the caller steps it), parent: Instance? (the
--   emitters' attachments; default workspace.Terrain) }
--   Handle = { step(dt), hour() -> number, zone() -> Zone, state() -> State, levels() -> { [cue]: volume },
--   counts() -> { [cue]: shots played }, log() -> { { cue, id, x, y, z, volume } }, playing() -> { [cue]: true },
--   sounds() -> number (Sound instances made), stop() }
-- No side effects on require.

local Import = require("../Import")
local Ambience = Import.shared("Audio/Ambience") :: typeof(require("../../shared/Audio/Ambience"))
local Clock = Import.shared("Time/Clock") :: typeof(require("../../shared/Time/Clock"))
local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local SewerLayout = Import.shared("World/SewerLayout") :: typeof(require("../../shared/World/SewerLayout"))
local Balloon = Import.shared("Rides/Balloon") :: typeof(require("../../shared/Rides/Balloon"))
local LoungeClassic =
	Import.shared("Attractions/LoungeClassic") :: typeof(require("../../shared/Attractions/LoungeClassic"))
local Rng = Import.shared("Util/Rng") :: typeof(require("../../shared/Util/Rng"))
local BalloonView = require("../Rides/BalloonView")

type Zone = typeof(Ambience.zoneAt((nil :: any) :: any, 0, 0))
type Map = typeof(Ambience.newMap((nil :: any) :: any))
type State = {
	underground: boolean?,
	minigame: boolean?,
	indoor: number?,
	altitude: number?,
	duck: boolean?,
}

local TownAmbience = {}

TownAmbience.EMITTERS = 3 -- one-shot voices (a shot waits for a free one)
TownAmbience.GROUP = "TownAmbience" -- the SoundGroup in SoundService every ambience Sound plays through
-- a shot is heard over a long linear roll-off (direction and a little distance, never close in the ear)
TownAmbience.ROLLOFF = table.freeze({ min = 40, max = 360 })
-- a positional bed: full level anywhere near its places, the direction from where they are
TownAmbience.BED_ROLLOFF = table.freeze({ min = 150, max = 700 })
TownAmbience.FADE_IN = 1.5 -- s: a stretch of a long clip fades in over this
TownAmbience.FADE_OUT = 2.5 -- s: and out over this
TownAmbience.SILENCE = 1 -- s: how fast the beds go when the state silences them (down a drain, into a game)
TownAmbience.PROBE = table.freeze({ up = 60, side = 40, sides = 3, lift = 1.5 })
TownAmbience.FALLBACK_HOUR = 8 -- until the server publishes its clock: the morning a server usually opens on (D49)

export type Context = {
	current: () -> Model?,
	underground: (() -> boolean)?,
	minigame: (() -> boolean)?,
	hour: (() -> number)?,
	indoor: ((body: Model?, at: Vector3) -> boolean)?,
	duck: (() -> boolean)?,
	listener: (() -> Vector3?)?,
	map: Map?,
	seed: number?,
	loop: boolean?,
	parent: Instance?,
}

export type Handle = {
	step: (dt: number) -> (),
	hour: () -> number,
	zone: () -> Zone,
	state: () -> State,
	levels: () -> { [string]: number },
	counts: () -> { [string]: number },
	log: () -> { { cue: string, id: string, x: number, y: number, z: number, volume: number } },
	playing: () -> { [string]: boolean },
	sounds: () -> number,
	stop: () -> (),
}

type Emitter = {
	at: Attachment,
	sound: Sound,
	cue: string?,
	fadeAt: number, -- when its stretch starts fading out
	stopAt: number,
	fading: boolean,
}

local function rootOf(body: Model?): BasePart?
	if body == nil then
		return nil
	end
	local root = body:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return body.PrimaryPart
end

-- The engine's clock hour (Clock.fromEngine reads the attributes the server published: Server/Boot/DayClock).
local function engineHour(): number
	local rs = game:GetService("ReplicatedStorage")
	if type(rs:GetAttribute("ClockEpoch")) ~= "number" then
		return TownAmbience.FALLBACK_HOUR
	end
	return Clock.fromEngine():game().hour
end

-- Something overhead and walls round: indoors (a house, a shop, the mall, a hollow tree).
local function probeIndoor(body: Model?, at: Vector3): boolean
	local P = TownAmbience.PROBE
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = {}
	if body then
		table.insert(skip, body)
	end
	local cam = workspace.CurrentCamera
	if cam then
		table.insert(skip, cam)
	end
	params.FilterDescendantsInstances = skip
	params.IgnoreWater = true
	if workspace:Raycast(at, Vector3.new(0, P.up, 0), params) == nil then
		return false
	end
	local walls = 0
	for _, d in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		if workspace:Raycast(at, d * P.side, params) then
			walls += 1
		end
	end
	return walls >= P.sides
end

local function fadeTo(sound: Sound, volume: number, seconds: number)
	local ok = pcall(function()
		local tween = game:GetService("TweenService"):Create(
			sound,
			TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ Volume = volume }
		)
		tween:Play()
	end)
	if not ok then
		sound.Volume = volume
	end
end

function TownAmbience.start(ctx: Context): Handle
	local SoundService = game:GetService("SoundService")
	local rng = Rng.new(ctx.seed or 5050)
	local alive = true
	local made = 0
	local now = 0

	-- the group and its muffle
	local group = Instance.new("SoundGroup")
	group.Name = TownAmbience.GROUP
	group.Volume = 1
	local eq = Instance.new("EqualizerSoundEffect")
	eq.Name = "Muffle"
	eq.LowGain = 0
	eq.MidGain = 0
	eq.HighGain = 0
	eq.Parent = group
	group.Parent = SoundService

	local attachParent: Instance = ctx.parent or workspace.Terrain
	local owned: { Instance } = { group }
	local function newSound(name: string, parent: Instance): Sound
		local s = Instance.new("Sound")
		s.Name = name
		s.Volume = 0
		s.SoundGroup = group
		s.Parent = parent
		made += 1
		return s
	end
	local function newAttachment(name: string): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		a.Parent = attachParent
		table.insert(owned, a)
		return a
	end

	-- the beds
	local beds: { [string]: { sound: Sound, at: Attachment?, pos: Vector3?, level: number } } = {}
	for _, name in Ambience.ORDER do
		local c = Ambience.CUES[name]
		if c.kind == "bed" then
			local at: Attachment? = nil
			local parent: Instance = SoundService
			if c.near then
				at = newAttachment(`Ambience_{name}`)
				parent = at :: Attachment
			end
			local s = newSound(`Ambience_{name}`, parent)
			s.SoundId = c.ids[1]
			s.Looped = true
			if at then
				s.RollOffMode = Enum.RollOffMode.Linear
				s.RollOffMinDistance = TownAmbience.BED_ROLLOFF.min
				s.RollOffMaxDistance = TownAmbience.BED_ROLLOFF.max
			else
				table.insert(owned, s)
			end
			beds[name] = { sound = s, at = at, pos = nil, level = 0 }
		end
	end

	-- the one-shot voices
	local emitters: { Emitter } = {}
	for i = 1, TownAmbience.EMITTERS do
		local at = newAttachment(`AmbienceShot{i}`)
		local s = newSound(`AmbienceShot{i}`, at)
		s.Looped = false
		s.RollOffMode = Enum.RollOffMode.Linear
		s.RollOffMinDistance = TownAmbience.ROLLOFF.min
		s.RollOffMaxDistance = TownAmbience.ROLLOFF.max
		table.insert(emitters, { at = at, sound = s, cue = nil, fadeAt = 0, stopAt = 0, fading = false })
	end

	-- each shot's first turn comes a while in (not everything at once on joining)
	local timers: { [string]: number } = {}
	local armed: { [string]: boolean } = {}
	for _, name in Ambience.ORDER do
		local c = Ambience.CUES[name]
		if c.kind == "shot" then
			local gap = c.gap or { 60, 120 }
			timers[name] = gap[1] * rng.range(0.05, 0.3)
		end
	end

	local map: Map? = ctx.map
	local mapTried = ctx.map ~= nil
	local zone: Zone = { houses = 0, green = 0, water = 0, road = 0 }
	local zoneSet = false
	local state: State = { underground = false, minigame = false, indoor = 0, altitude = 0, duck = false }
	local hour = TownAmbience.FALLBACK_HOUR
	local levels: { [string]: number } = {}
	local counts: { [string]: number } = {}
	local log: { { cue: string, id: string, x: number, y: number, z: number, volume: number } } = {}
	local sewerLayout: any = nil
	local sewerTried = false

	local function listener(body: Model?): Vector3?
		if ctx.listener then
			return ctx.listener()
		end
		local root = rootOf(body)
		if root then
			return root.Position
		end
		local cam = workspace.CurrentCamera
		return if cam then cam.CFrame.Position else nil
	end

	local function underground(body: Model?, at: Vector3): boolean
		if ctx.underground then
			return ctx.underground()
		end
		if body == nil then
			return false
		end
		if not sewerTried then
			sewerTried = true
			local ok, l = pcall(SewerLayout.default)
			sewerLayout = if ok then l else nil
		end
		return sewerLayout ~= nil and sewerLayout.contains(at.X, at.Y, at.Z) ~= nil
	end

	local function inMinigame(): boolean
		if ctx.minigame then
			return ctx.minigame()
		end
		local player = game:GetService("Players").LocalPlayer
		return player ~= nil and player:GetAttribute("InMinigame") ~= nil
	end

	local function ducked(body: Model?): boolean
		if ctx.duck then
			return ctx.duck()
		end
		local b = BalloonView.rideOf(body)
		local t = BalloonView.clock()
		return b ~= nil and t ~= nil and Balloon.burning(b, t)
	end

	local function stopEmitter(e: Emitter)
		if e.sound.Playing then
			e.sound:Stop()
		end
		e.cue = nil
		e.fading = false
	end

	local function shoot(name: string, at: Vector3, target: number, gain: number): boolean
		local free: Emitter? = nil
		for _, e in emitters do
			if e.cue == nil then
				free = e
				break
			end
		end
		if free == nil then
			return false
		end
		local e = free :: Emitter
		local c = Ambience.CUES[name]
		local which = rng.int(1, #c.ids)
		local dist = c.dist or { 60, 150 }
		local px, pz = nil, nil
		if map then
			px, pz = Ambience.near(map, c.near or "houses", at.X, at.Z, dist[1], dist[2], rng.next(), rng.next())
		end
		if px == nil or pz == nil then
			local a = rng.range(0, 2 * math.pi)
			local d = rng.range(dist[1], dist[2])
			px, pz = at.X + math.cos(a) * d, at.Z + math.sin(a) * d
		end
		local x, z = px :: number, pz :: number
		local y = Height.at(x, z) + (c.lift or 2)
		local volume = math.min(Ambience.CEILING, c.volume * target * gain)
		local pitch = if c.pitch then rng.range(c.pitch[1], c.pitch[2]) else 1
		local s = e.sound
		e.at.WorldPosition = Vector3.new(x, y, z)
		s.SoundId = c.ids[which]
		s.PlaybackSpeed = pitch
		local length = c.lengths[which] or 5
		if c.window then
			local w = math.min(rng.range(c.window[1], c.window[2]), length)
			s.TimePosition = rng.range(0, math.max(0, length - w))
			s.Volume = 0
			s:Play()
			fadeTo(s, volume, TownAmbience.FADE_IN)
			e.fadeAt = now + w / pitch - TownAmbience.FADE_OUT
			e.stopAt = now + w / pitch
		else
			s.TimePosition = 0
			s.Volume = volume
			s:Play()
			e.fadeAt = math.huge
			e.stopAt = now + length / pitch + 0.5
		end
		e.cue = name
		e.fading = false
		counts[name] = (counts[name] or 0) + 1
		table.insert(log, { cue = name, id = c.ids[which], x = x, y = y, z = z, volume = volume })
		if #log > 128 then
			table.remove(log, 1)
		end
		return true
	end

	local function step(dt: number)
		if not alive then
			return
		end
		now += dt
		if not mapTried then
			mapTried = true
			local ok, m = pcall(function()
				return Ambience.newMap(Ambience.sources(Data.default()))
			end)
			if ok then
				map = m
			else
				warn(`TownAmbience: no map of the town's places ({m}); the layers play as if in the open`)
			end
		end
		local body = ctx.current()
		local at = listener(body)
		hour = if ctx.hour then ctx.hour() else engineHour()

		-- the place, eased (a slow crossfade between areas)
		if at then
			local raw: Zone = if map then Ambience.zoneAt(map, at.X, at.Z) else zone
			local k = if zoneSet then math.min(1, dt / Ambience.ZONE_EASE) else 1
			zoneSet = true
			for _, c in Ambience.CLASSES do
				local cur = (zone :: any)[c] :: number
				(zone :: any)[c] = cur + (((raw :: any)[c] :: number) - cur) * k
			end
		end

		-- the state
		local silentNow = false
		if at then
			local p = at :: Vector3
			state.underground = underground(body, p)
			state.minigame = inMinigame()
			silentNow = state.underground == true or state.minigame == true
			local inside = false
			if not silentNow then
				if body and body:GetAttribute(LoungeClassic.ATTRIBUTE) ~= nil then
					inside = true
				else
					local probeAt = p + Vector3.new(0, TownAmbience.PROBE.lift, 0)
					local probe = ctx.indoor or probeIndoor
					local ok, r = pcall(probe, body, probeAt)
					inside = ok and r == true
				end
			end
			local cur = state.indoor or 0
			local want = if inside then 1 else 0
			local k = math.min(1, dt / Ambience.INDOOR_EASE)
			state.indoor = cur + (want - cur) * k
			state.altitude = p.Y - Height.at(p.X, p.Z)
			state.duck = ducked(body)
		else
			state.underground, state.minigame = false, false
			silentNow = true
		end
		levels = Ambience.levels(hour, zone, state)
		local gain = if silentNow then 0 else Ambience.gain(state)

		-- the muffle
		local indoor = state.indoor or 0
		eq.HighGain = Ambience.MUFFLE.high * indoor
		eq.MidGain = Ambience.MUFFLE.mid * indoor

		-- the beds, eased toward their levels (quickly to silence)
		for name, b in beds do
			local c = Ambience.CUES[name]
			local want = if silentNow then 0 else levels[name]
			local rate = c.volume * dt / (if silentNow then TownAmbience.SILENCE else Ambience.FADE)
			if want > b.level then
				b.level = math.min(want, b.level + rate)
			else
				b.level = math.max(want, b.level - rate)
			end
			local s = b.sound
			s.Volume = b.level
			if b.level > 1e-4 then
				if not s.Playing then
					s:Play()
				end
			elseif s.Playing then
				s:Stop()
			end
			if b.at and at and map and c.near then
				local cx, cz = Ambience.centre(map, c.near, at.X, at.Z)
				if cx and cz then
					local goal = Vector3.new(cx, Height.at(cx, cz) + 4, cz)
					local k = math.min(1, dt / Ambience.ZONE_EASE)
					local pos = if b.pos then (b.pos :: Vector3):Lerp(goal, k) else goal
					b.pos = pos;
					(b.at :: Attachment).WorldPosition = pos
				end
			end
		end

		-- the shots playing: silenced at once, a stretch faded out at its end, a voice freed when done
		for _, e in emitters do
			if e.cue then
				if silentNow or now >= e.stopAt then
					stopEmitter(e)
				elseif not e.fading and now >= e.fadeAt then
					e.fading = true
					fadeTo(e.sound, 0, TownAmbience.FADE_OUT)
				end
			end
		end

		-- the shots' turns
		for _, name in Ambience.ORDER do
			local left = timers[name]
			if left ~= nil then
				left -= dt
				if left <= 0 then
					local c = Ambience.CUES[name]
					local gap = c.gap or { 60, 120 }
					local target = Ambience.target(c, hour, zone)
					if not armed[name] and at ~= nil and not silentNow then
						-- the first turn after joining: a random point in a whole gap at this hour and place, so
						-- a quiet hour starts as quiet as it goes on
						armed[name] = true
						left = Ambience.nextGap(c, target, rng.next()) * rng.next()
					elseif at == nil or silentNow or target * gain < Ambience.MIN_SHOT then
						left = gap[1] * rng.range(0.5, 1) -- nothing now: look again a while later
					elseif shoot(name, at :: Vector3, target, gain) then
						left = Ambience.nextGap(c, target, rng.next())
					else
						left = 5 -- every voice busy
					end
				end
				timers[name] = left
			end
		end
	end

	if ctx.loop ~= false then
		task.spawn(function()
			while alive do
				local dt = task.wait(Ambience.TICK)
				local ok, err = pcall(function()
					step(dt)
				end)
				if not ok then
					warn(`TownAmbience: {err}`)
				end
			end
		end)
	end

	return {
		step = step,
		hour = function(): number
			return hour
		end,
		zone = function(): Zone
			return table.clone(zone)
		end,
		state = function(): State
			return table.clone(state)
		end,
		levels = function(): { [string]: number }
			return table.clone(levels)
		end,
		counts = function(): { [string]: number }
			return table.clone(counts)
		end,
		log = function()
			return table.clone(log)
		end,
		playing = function(): { [string]: boolean }
			local out: { [string]: boolean } = {}
			for name, b in beds do
				if b.sound.Playing then
					out[name] = true
				end
			end
			for _, e in emitters do
				if e.cue then
					out[e.cue :: string] = true
				end
			end
			return out
		end,
		sounds = function(): number
			return made
		end,
		stop = function()
			alive = false
			for _, inst in owned do
				inst:Destroy()
			end
			table.clear(owned)
		end,
	}
end

return TownAmbience
