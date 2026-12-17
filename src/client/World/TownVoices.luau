--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.TownVoices
-- Every line a townsperson says, spoken aloud from their body (owner D51 amendment, 2026-12-17: "Want spoken voices",
-- "use api if possible"). The server writes Say then SayAt on the body (Speech/SpeechRules); UI/SpeechBubbles shows
-- the bubble; this speaks the same line with Roblox's runtime text-to-speech, in 3D, on this client only, no uploads.
-- Who sounds like what, the situation's colour, who gets a voice and how few requests are made are the pure
-- Shared/Speech/Voices; this is the engine part:
--   * the rig, made once: POOL voices, each an AudioTextToSpeech -> Wire -> AudioEmitter, reused for every line (never
--     one instance per line); the emitter is parented to the speaker's Head (else the body's PrimaryPart) while it
--     speaks and back in the rig after; an emitter lost with a body that was destroyed is made again;
--   * one AudioListener of our own on the camera (Voices.RANGE: the bubbles' range is from the camera too) -> Wire ->
--     an AudioFader (SoundService.TownVoices.Volume: the knob a future volume setting turns, as the SoundGroup is for
--     the town ambience) -> Wire -> an AudioDeviceOutput. The emitters and that listener share the interaction group
--     GROUP, so no other listener (a voice-chat default one has the empty group) hears the voices twice and ours hears
--     nothing else. SoundService.DefaultListenerLocation is left as the place has it, and no legacy Sound is touched:
--     the game's Sounds play as before (SoundService's reference: its Sound settings do not reach the audio API's
--     emitters, and Sounds are not wired into AudioListeners);
--   * a line is looked at when SayAt changes (as the bubble is), every TICK: fresh (Voices.fresh), within range of the
--     camera, not from a body the local player drives, and while the player is in a minigame (their InMinigame
--     attribute) only from someone in the same room (Voices.NEAR_IN_GAME round their own body); nearest first, at most
--     Voices.MAX_SPEAKING at once, the rest dropped (Voices.assign); the speech loads (LoadAsync) on its own thread and
--     plays if it is ready within Voices.LATE of the line, else it is dropped, never said late;
--   * fail silent: no AudioTextToSpeech on this client (an old one, a test), a refused or failed request (the
--     experience's or the user's quota, a region or account without it), a failure to wire: no voices, nothing on
--     screen, the bubbles as ever. Voices.gate keeps requests under Roblox's limits and gives up after repeated
--     failures.
-- Interface: GROUP, RIG, TICK, CLASSES; start(ctx) -> Handle; ctx = { bodies: Instance, current: (() -> Model?)?,
--   range: number?, listener: (() -> Vector3?)? (default the camera), me: (() -> Vector3?)? (default the driven
--   body's root), inMinigame: (() -> boolean)?, serverNow: (() -> number)?, load: ((AudioTextToSpeech) -> boolean)?
--   (default LoadAsync succeeding), loop: boolean? (default true: every TICK on Heartbeat; false: the caller steps),
--   parent: Instance? (the rig; default SoundService) }
--   Handle = { step(dt), available() -> boolean, stats() -> Stats, speaking() -> { Model }, instances() -> number,
--   stop() }
-- No service access at require time (Lune requires this module; everything engine is inside start).

local Import = require("../Import")
local SpeechRules = Import.shared("Speech/SpeechRules") :: typeof(require("../../shared/Speech/SpeechRules"))
local Voices = Import.shared("Speech/Voices") :: typeof(require("../../shared/Speech/Voices"))
local Tunables = Import.shared("Config/Tunables") :: typeof(require("../../shared/Config/Tunables"))

type Want = typeof(Voices.T.Want)
type Line = typeof(Voices.T.Line)
type Where = typeof(Voices.T.Where)
type Slot = typeof(Voices.T.Slot)

local TownVoices = {}

TownVoices.GROUP = "TownVoices" -- the AudioInteractionGroup of the voices and their listener
TownVoices.RIG = "TownVoices" -- the Folder in SoundService (its AudioFader "Volume" is the knob)
TownVoices.TICK = 0.1 -- s between looks
-- the audio API classes the rig needs; a client without one of them gets no voices
TownVoices.CLASSES =
	table.freeze({ "AudioTextToSpeech", "AudioEmitter", "AudioListener", "AudioFader", "AudioDeviceOutput", "Wire" })

export type Context = {
	bodies: Instance,
	current: (() -> Model?)?,
	range: number?,
	listener: (() -> Vector3?)?,
	me: (() -> Vector3?)?,
	inMinigame: (() -> boolean)?,
	serverNow: (() -> number)?,
	load: ((tts: AudioTextToSpeech) -> boolean)?,
	loop: boolean?,
	parent: Instance?,
}

export type Stats = {
	heard: number, -- lines seen (SayAt changes)
	wanted: number, -- of them fresh and hearable
	spoken: number, -- played
	cached: number, -- played from speech already loaded (no request)
	requests: number, -- text-to-speech requests made
	failed: number, -- requests that failed
	dropped: number, -- wanted but not said (every voice busy with someone nearer, no request left, too late)
}

export type Handle = {
	step: (dt: number) -> (),
	available: () -> boolean,
	stats: () -> Stats,
	speaking: () -> { Model },
	instances: () -> number,
	stop: () -> (),
}

type Voice = {
	index: number,
	tts: AudioTextToSpeech,
	wire: Wire,
	emitter: AudioEmitter,
	busy: boolean,
	phase: string?, -- "loading" | "speaking"
	body: Model?,
	anchor: BasePart?,
	dist: number,
	key: string?, -- what the speech loaded in it says (Voices.key)
	loadingKey: string?,
	used: number,
	endsAt: number,
	token: number,
	text: string,
	speed: number,
}

type Pending = { body: Model, at: number }

local function newStats(): Stats
	return { heard = 0, wanted = 0, spoken = 0, cached = 0, requests = 0, failed = 0, dropped = 0 }
end

local function anchorOf(body: Model): BasePart?
	local head = body:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head
	end
	local primary = body.PrimaryPart
	if primary then
		return primary
	end
	local root = body:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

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

local function idle(): Handle
	return {
		step = function(_dt: number) end,
		available = function(): boolean
			return false
		end,
		stats = newStats,
		speaking = function(): { Model }
			return {}
		end,
		instances = function(): number
			return 0
		end,
		stop = function() end,
	}
end

-- the engine can make every class the rig needs
local function supported(): boolean
	for _, class in TownVoices.CLASSES do
		local ok = pcall(function()
			local inst: any = Instance.new(class :: any)
			inst:Destroy()
		end)
		if not ok then
			return false
		end
	end
	return true
end

local function loadAsync(tts: AudioTextToSpeech): boolean
	return tts:LoadAsync() == Enum.AssetFetchStatus.Success
end

function TownVoices.start(ctx: Context): Handle
	if not supported() then
		return idle()
	end
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	local range = ctx.range or Tunables.get("speech.rangeSt")
	local load = ctx.load or loadAsync
	local stats = newStats()
	local gate = Voices.gate()
	local alive = true
	local now = 0
	local made = 0

	-- the rig ------------------------------------------------------------------------------------------------------
	local rig = Instance.new("Folder")
	rig.Name = TownVoices.RIG

	local function new(class: string, name: string, parent: Instance): any
		local inst: any = Instance.new(class :: any)
		inst.Name = name
		inst.Parent = parent
		made += 1
		return inst
	end
	local function wire(name: string, from: Instance, to: Instance, parent: Instance): Wire
		local w = new("Wire", name, parent) :: Wire
		w.SourceInstance = from
		w.TargetInstance = to
		return w
	end

	local fader = new("AudioFader", "Volume", rig) :: AudioFader
	fader.Volume = 1
	local output = new("AudioDeviceOutput", "Output", rig) :: AudioDeviceOutput
	pcall(function()
		output.Player = player
	end)
	local listener = new("AudioListener", "TownVoicesListener", rig) :: AudioListener
	listener.AudioInteractionGroup = TownVoices.GROUP
	wire("ToVolume", listener, fader, listener)
	wire("ToOutput", fader, output, fader)

	local function newEmitter(i: number): AudioEmitter
		local e = new("AudioEmitter", `VoiceEmitter{i}`, rig) :: AudioEmitter
		e.AudioInteractionGroup = TownVoices.GROUP
		pcall(function()
			e:SetDistanceAttenuation(table.clone(Voices.CURVE))
		end)
		return e
	end

	local voices: { Voice } = {}
	for i = 1, Voices.POOL do
		local tts = new("AudioTextToSpeech", `Voice{i}`, rig) :: AudioTextToSpeech
		pcall(function()
			tts.Looping = false
			tts.Volume = Voices.LEVEL
		end)
		local emitter = newEmitter(i)
		local w = wire("ToEmitter", tts, emitter, tts)
		table.insert(voices, {
			index = i,
			tts = tts,
			wire = w,
			emitter = emitter,
			busy = false,
			phase = nil,
			body = nil,
			anchor = nil,
			dist = 0,
			key = nil,
			loadingKey = nil,
			used = 0,
			endsAt = 0,
			token = 0,
			text = "",
			speed = 1,
		})
	end
	rig.Parent = ctx.parent or game:GetService("SoundService")

	local function placeListener()
		local cam = workspace.CurrentCamera
		local want: Instance = if cam then cam else rig
		if listener.Parent ~= want then
			pcall(function()
				listener.Parent = want
			end)
		end
	end
	placeListener()

	-- the voices ---------------------------------------------------------------------------------------------------
	-- the emitter back in the rig (made again if it went with a destroyed body)
	local function home(v: Voice)
		local ok = pcall(function()
			v.emitter.Parent = rig
		end)
		if not ok then
			v.emitter = newEmitter(v.index)
			pcall(function()
				v.wire.TargetInstance = v.emitter
			end)
		end
	end

	local function release(v: Voice)
		v.token += 1
		if v.busy then
			pcall(function()
				v.tts:Pause()
			end)
		end
		v.busy, v.phase, v.body, v.anchor = false, nil, nil, nil
		home(v)
	end

	for _, v in voices do
		pcall(function()
			v.tts.Ended:Connect(function()
				if v.phase == "speaking" then
					release(v)
				end
			end)
		end)
	end

	local function play(v: Voice)
		local anchor = v.anchor
		if anchor == nil then
			release(v)
			return
		end
		local ok = pcall(function()
			v.emitter.Parent = anchor
		end)
		if not ok then
			home(v)
			ok = pcall(function()
				v.emitter.Parent = anchor
			end)
		end
		if not ok then
			release(v)
			return
		end
		pcall(function()
			v.tts.TimePosition = 0
		end)
		if not pcall(function()
			v.tts:Play()
		end) then
			stats.failed += 1
			release(v)
			return
		end
		local length = 0
		pcall(function()
			length = v.tts.TimeLength
		end)
		if type(length) ~= "number" or length <= 0 then
			length = Voices.estimate(v.text, v.speed)
		end
		v.phase = "speaking"
		v.endsAt = now + length + 0.4
		stats.spoken += 1
	end

	local function begin(v: Voice, want: Want, line: Line, anchor: BasePart, arrived: number)
		local cached = v.key == want.key and v.tts.IsLoaded == true
		if not cached and not Voices.open(gate, now) then
			stats.dropped += 1 -- (no request left: whoever has this voice goes on speaking)
			return
		end
		if v.busy then
			release(v) -- cut: the same person again, or someone much farther off
		end
		v.used = now
		if not cached then
			local set = pcall(function()
				v.tts.Text = line.text
				v.tts.VoiceId = line.voiceId
				v.tts.Pitch = line.pitch
				v.tts.Speed = line.speed
				v.tts.Volume = line.volume
			end)
			if not set then
				stats.dropped += 1
				return
			end
			Voices.spend(gate, now)
			stats.requests += 1
			v.key = nil
		end
		v.busy, v.phase, v.body, v.anchor, v.dist = true, "loading", want.body, anchor, want.dist
		v.text, v.speed = line.text, line.speed
		v.endsAt = now + Voices.LATE + 1 -- (a load that never answers frees the voice)
		v.token += 1
		local token = v.token
		if cached then
			stats.cached += 1
			play(v)
			return
		end
		v.loadingKey = want.key
		task.spawn(function()
			local ok, loaded = pcall(load, v.tts)
			local good = ok and loaded == true
			Voices.result(gate, now, good)
			if good and v.loadingKey == want.key then
				v.key = want.key -- (said or not, the speech is there for the next time)
			end
			if not alive or v.token ~= token then
				return
			end
			if not good then
				stats.failed += 1
				release(v)
			elseif now - arrived > Voices.LATE then
				stats.dropped += 1
				release(v)
			else
				play(v)
			end
		end)
	end

	-- the lines ----------------------------------------------------------------------------------------------------
	local pending: { [Model]: Pending } = {}
	local conns: { [Instance]: RBXScriptConnection } = {}

	local function serverNow(): number
		if ctx.serverNow then
			return ctx.serverNow()
		end
		return workspace:GetServerTimeNow()
	end
	local function listenerAt(): Vector3?
		if ctx.listener then
			return ctx.listener()
		end
		local cam = workspace.CurrentCamera
		return if cam then cam.CFrame.Position else nil
	end
	local function currentBody(): Model?
		return if ctx.current then ctx.current() else nil
	end
	local function meAt(): Vector3?
		if ctx.me then
			return ctx.me()
		end
		local root = rootOf(currentBody())
		return if root then root.Position else nil
	end
	local function inMinigame(): boolean
		if ctx.inMinigame then
			return ctx.inMinigame()
		end
		return player ~= nil and player:GetAttribute("InMinigame") ~= nil
	end
	local function mine(body: Model): boolean
		if body == currentBody() then
			return true
		end
		local driver = body:GetAttribute("DriverUserId")
		return player ~= nil and type(driver) == "number" and driver ~= 0 and driver == player.UserId
	end
	local function where(body: Model, at: Vector3, from: Vector3, inGame: boolean, me: Vector3?): Where
		local w: Where = { dist = (at - from).Magnitude, range = range, mine = mine(body), inGame = inGame }
		if inGame and me then
			local d = at - me
			w.across = Vector3.new(d.X, 0, d.Z).Magnitude
			w.up = d.Y
		end
		return w
	end

	local function add(child: Instance)
		if not child:IsA("Model") or conns[child] then
			return
		end
		local body = child :: Model
		conns[child] = body:GetAttributeChangedSignal(SpeechRules.ATTR.SayAt):Connect(function()
			stats.heard += 1
			pending[body] = { body = body, at = now }
		end)
	end
	local function remove(child: Instance)
		local c = conns[child]
		if c then
			c:Disconnect()
			conns[child] = nil
		end
		pending[child :: Model] = nil
		for _, v in voices do
			if v.body == child then
				release(v)
			end
		end
	end

	local function step(dt: number)
		if not alive then
			return
		end
		now += dt
		placeListener()
		local from = listenerAt()
		local inGame = inMinigame()
		local me = if inGame then meAt() else nil

		-- the voices busy: done, gone, or no longer to be heard here
		for _, v in voices do
			if v.busy then
				local body, anchor = v.body, v.anchor
				if now >= v.endsAt or body == nil or anchor == nil or body.Parent == nil or anchor.Parent == nil then
					release(v)
				elseif from then
					local w = where(body :: Model, (anchor :: BasePart).Position, from :: Vector3, inGame, me)
					v.dist = w.dist
					if not Voices.hearable(w) then
						release(v)
					end
				end
			end
		end

		-- the new lines
		if next(pending) == nil then
			return
		end
		local lines = pending
		pending = {}
		if from == nil or gate.off then
			return
		end
		local wants: { Want } = {}
		local info: { { line: Line, anchor: BasePart, at: number } } = {}
		local t = serverNow()
		for body, p in lines do
			if body.Parent == nil then
				continue
			end
			local text = body:GetAttribute(SpeechRules.ATTR.Say)
			if
				type(text) ~= "string"
				or text == ""
				or not Voices.fresh(t, body:GetAttribute(SpeechRules.ATTR.SayAt))
			then
				continue
			end
			local anchor = anchorOf(body)
			if anchor == nil then
				continue
			end
			local w = where(body, anchor.Position, from :: Vector3, inGame, me)
			if not Voices.hearable(w) then
				continue
			end
			local idAttr = body:GetAttribute("ActorId")
			local id = if type(idAttr) == "string" then idAttr else body.Name
			local line = Voices.voice(id, body:GetAttribute("Variant"), body:GetAttribute(Voices.ATTR_SITUATION), text)
			stats.wanted += 1
			table.insert(wants, { body = body, dist = w.dist, key = Voices.key(line) })
			table.insert(info, { line = line, anchor = anchor, at = p.at })
		end
		if #wants == 0 then
			return
		end
		local slots: { Slot } = {}
		for i, v in voices do
			slots[i] = { busy = v.busy, body = v.body, dist = v.dist, key = v.key, used = v.used }
		end
		local plan = Voices.assign(slots, wants)
		local given = 0
		for wi, si in plan do
			given += 1
			local i = info[wi]
			begin(voices[si], wants[wi], i.line, i.anchor, i.at)
		end
		stats.dropped += #wants - given
	end

	local top: { RBXScriptConnection } = {}
	table.insert(top, ctx.bodies.ChildAdded:Connect(add))
	table.insert(top, ctx.bodies.ChildRemoved:Connect(remove))
	for _, child in ctx.bodies:GetChildren() do
		add(child)
	end
	if ctx.loop ~= false then
		local acc = 0
		table.insert(
			top,
			game:GetService("RunService").Heartbeat:Connect(function(dt: number)
				acc += dt
				if acc < TownVoices.TICK then
					return
				end
				local ok, err = pcall(function()
					step(acc)
				end)
				acc = 0
				if not ok then
					warn(`TownVoices: {err}`)
				end
			end)
		)
	end

	return {
		step = step,
		available = function(): boolean
			return alive and not gate.off
		end,
		stats = function(): Stats
			return table.clone(stats)
		end,
		speaking = function(): { Model }
			local out: { Model } = {}
			for _, v in voices do
				if v.busy and v.phase == "speaking" and v.body then
					table.insert(out, v.body :: Model)
				end
			end
			return out
		end,
		instances = function(): number
			return made
		end,
		stop = function()
			alive = false
			for _, c in top do
				c:Disconnect()
			end
			for _, c in conns do
				c:Disconnect()
			end
			table.clear(conns)
			for _, v in voices do
				release(v)
			end
			pcall(function()
				listener:Destroy()
			end)
			rig:Destroy()
		end,
	}
end

return TownVoices
