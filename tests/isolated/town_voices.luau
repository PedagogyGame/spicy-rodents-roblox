--!strict
-- tests/isolated/town_voices.luau: cases for tests/unit/voices.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Client/World/TownVoices on the fake engine: the rig made once (four voices, a listener on the camera wired through
-- the volume fader to the device output, all in one interaction group) and reused for every line, never one instance
-- per line; the emitter on the speaker's head while it speaks and back in the rig after; at most two at once, the
-- nearest; out of range, the player's own body, a stale line and, in a minigame, someone outside the room: silent;
-- the same line from the same person again: no new request; failures silent, then off; a client without the audio
-- API: nothing at all; stop() leaves nothing behind. The fake loads speech at once (ctx.load) and plays nothing:
-- how it sounds only Studio can tell.
-- Interface: return function(t) (the spec shape)
local roblox = require("@lune/roblox")
local FakeEngine = require("@tests/lib/FakeEngine")
local TownVoices = require("@client/World/TownVoices")
local Voices = require("@shared/Speech/Voices")
local Lines = require("@shared/Speech/Lines")

local V3 = roblox.Vector3
local TICK = TownVoices.TICK

type Rig = {
	handle: TownVoices.Handle,
	bodies: any,
	holder: any,
	server: { t: number },
	flags: { inGame: boolean, loadOk: boolean, me: any? },
	loads: { any },
	person: (name: string, at: any, variant: string?) -> any,
	say: (body: any, text: string, sayAt: number?) -> (),
	run: (seconds: number) -> (),
	current: { body: any? },
}

local function rig(people: { { name: string, at: any, variant: string? } }?): Rig
	FakeEngine.events({ "ChildRemoved" })
	local holder = FakeEngine.new("Folder", "SoundService")
	holder.Parent = workspace
	local bodies = FakeEngine.new("Folder", "Bodies")
	bodies.Parent = workspace
	local server = { t = 1000 }
	local flags = { inGame = false, loadOk = true, me = nil :: any? }
	local current = { body = nil :: any? }
	local loads: { any } = {}
	local function person(name: string, at: any, variant: string?): any
		local m = FakeEngine.model(name, roblox.CFrame.new(at), bodies)
		m:SetAttribute("ActorId", name)
		if variant then
			m:SetAttribute("Variant", variant)
		end
		FakeEngine.part("Head", roblox.CFrame.new(at + V3.new(0, 2, 0)), m)
		return m
	end
	for _, p in people or {} do
		person(p.name, p.at, p.variant)
	end
	local handle = TownVoices.start({
		bodies = bodies,
		current = function(): Model?
			return current.body
		end,
		listener = function(): Vector3?
			return V3.new(0, 2, 0)
		end,
		me = function(): Vector3?
			return flags.me
		end,
		inMinigame = function(): boolean
			return flags.inGame
		end,
		serverNow = function(): number
			return server.t
		end,
		load = function(tts: any): boolean
			table.insert(loads, { text = tts.Text, voice = tts.VoiceId, pitch = tts.Pitch, speed = tts.Speed })
			if flags.loadOk then
				rawset(tts, "IsLoaded", true)
			end
			return flags.loadOk
		end,
		loop = false,
		parent = holder,
	})
	local r: Rig
	r = {
		handle = handle,
		bodies = bodies,
		holder = holder,
		server = server,
		flags = flags,
		loads = loads,
		person = person,
		say = function(body: any, text: string, sayAt: number?)
			body:SetAttribute("Say", text)
			body:SetAttribute("SayAt", sayAt or server.t)
		end,
		run = function(seconds: number)
			for _ = 1, math.max(1, math.ceil(seconds / TICK)) do
				server.t += TICK
				handle.step(TICK)
			end
		end,
		current = current,
	}
	return r
end

local function classes(root: any, class: string): { any }
	local out = {}
	for _, d in root:GetDescendants() do
		if d.ClassName == class then
			table.insert(out, d)
		end
	end
	return out
end

local function allAudio(r: Rig): number
	local n = 0
	for _, class in TownVoices.CLASSES do
		n += #classes(r.holder, class) + #classes(workspace, class)
	end
	return n
end

return function(t)
	t.test("the rig: four voices, a listener on the camera through the volume knob, one interaction group", function()
		FakeEngine.with(function()
			local r = rig()
			t.truthy(r.handle.available())
			local folder = r.holder:FindFirstChild(TownVoices.RIG)
			t.truthy(folder ~= nil, "SoundService.TownVoices")
			local fader = folder:FindFirstChild("Volume")
			t.eq(fader.ClassName, "AudioFader")
			t.eq(fader.Volume, 1)
			t.eq(#classes(folder, "AudioTextToSpeech"), Voices.POOL)
			t.eq(#classes(folder, "AudioEmitter"), Voices.POOL)
			local listener = workspace.CurrentCamera:FindFirstChild("TownVoicesListener")
			t.truthy(listener ~= nil and listener.ClassName == "AudioListener", "the listener rides the camera")
			t.eq(listener.AudioInteractionGroup, TownVoices.GROUP)
			for _, e in classes(folder, "AudioEmitter") do
				t.eq(e.AudioInteractionGroup, TownVoices.GROUP)
			end
			-- the wires: each voice to its emitter; listener -> fader -> device output
			local output = folder:FindFirstChildOfClass("AudioDeviceOutput")
			t.truthy(output ~= nil)
			local links: { [any]: any } = {}
			for _, w in classes(folder, "Wire") do
				links[w.SourceInstance] = w.TargetInstance
			end
			for _, w in classes(listener, "Wire") do
				links[w.SourceInstance] = w.TargetInstance
			end
			t.eq(links[listener], fader)
			t.eq(links[fader], output)
			for _, tts in classes(folder, "AudioTextToSpeech") do
				t.eq(links[tts].ClassName, "AudioEmitter")
				t.eq(tts.Volume, Voices.LEVEL)
			end
			-- no legacy Sound made, none touched
			t.eq(#classes(r.holder, "Sound"), 0)
			r.handle.stop()
		end)
	end)

	t.test("a line is spoken from the speaker's head, in their voice, and the voice is free again after", function()
		FakeEngine.with(function()
			local r = rig({ { name = "human_5", at = V3.new(20, 0, 0) } })
			local body = r.bodies:FindFirstChild("human_5")
			r.say(body, "What is WRONG with that squirrel?!")
			r.run(TICK)
			t.eq(#r.loads, 1)
			local want = Voices.voice("human_5", nil, nil, "What is WRONG with that squirrel?!")
			t.eq(r.loads[1].text, "What is wrong with that squirrel?!")
			t.eq(r.loads[1].voice, want.voiceId)
			t.eq(r.loads[1].pitch, want.pitch)
			t.eq(r.loads[1].speed, want.speed)
			local speaking = r.handle.speaking()
			t.eq(#speaking, 1)
			t.eq(speaking[1], body)
			local head = body:FindFirstChild("Head")
			local emitter = head:FindFirstChildOfClass("AudioEmitter")
			t.truthy(emitter ~= nil, "the emitter is on the head")
			local tts = nil
			for _, x in classes(r.holder, "AudioTextToSpeech") do
				if x.played then
					tts = x
				end
			end
			t.truthy(tts ~= nil and tts.Playing, "played")
			t.eq(r.handle.stats().spoken, 1)
			r.run(10)
			t.eq(#r.handle.speaking(), 0, "done")
			t.eq(head:FindFirstChildOfClass("AudioEmitter"), nil, "the emitter is back in the rig")
			-- the engine's Ended frees it too
			r.say(body, "Oh my!")
			r.run(TICK)
			t.eq(#r.handle.speaking(), 1)
			for _, x in classes(r.holder, "AudioTextToSpeech") do
				x.Ended.fire()
			end
			t.eq(#r.handle.speaking(), 0)
			r.handle.stop()
		end)
	end)

	t.test("many lines, the same handful of instances: nothing is made per line", function()
		FakeEngine.with(function()
			local people = {}
			for i = 1, 12 do
				table.insert(people, { name = `human_{i}`, at = V3.new(5 * i, 0, 3) })
			end
			local r = rig(people)
			local before = allAudio(r)
			local made = r.handle.instances()
			local all = Lines.all()
			for k = 1, 60 do
				local body = r.bodies:FindFirstChild(`human_{(k % 12) + 1}`)
				r.say(body, all[(k % #all) + 1])
				r.run(13) -- (the gate's pace: about one request every 12 s)
				t.truthy(#r.handle.speaking() <= Voices.MAX_SPEAKING)
			end
			t.eq(allAudio(r), before, "no instance added")
			t.eq(r.handle.instances(), made)
			t.truthy(r.handle.stats().spoken >= 50, `{r.handle.stats().spoken} of 60 spoken`)
			r.handle.stop()
		end)
	end)

	t.test("three at once: the two nearest speak, the farthest is dropped, not said late", function()
		FakeEngine.with(function()
			local r = rig({
				{ name = "near", at = V3.new(10, 0, 0) },
				{ name = "mid", at = V3.new(0, 0, 30) },
				{ name = "far", at = V3.new(-60, 0, 0) },
			})
			for _, name in { "far", "near", "mid" } do
				r.say(r.bodies:FindFirstChild(name), Lines.THE_LINE)
			end
			r.run(TICK)
			local speaking: { [string]: boolean } = {}
			for _, b in r.handle.speaking() do
				speaking[b.Name] = true
			end
			t.deepEq(speaking, { near = true, mid = true })
			t.eq(r.handle.stats().dropped, 1)
			t.eq(#r.loads, 2, "no request for the dropped line")
			r.run(10)
			t.eq(#r.loads, 2, "and it is not said later")
			r.handle.stop()
		end)
	end)

	t.test("silent: out of range, the player's own body, a stale line, another room while in a minigame", function()
		FakeEngine.with(function()
			local r = rig({
				{ name = "away", at = V3.new(90, 0, 0) },
				{ name = "me", at = V3.new(3, 0, 0) },
				{ name = "late", at = V3.new(10, 0, 0) },
				{ name = "lane", at = V3.new(0, 0, 20) },
				{ name = "street", at = V3.new(0, 0, -70) },
			})
			r.current.body = r.bodies:FindFirstChild("me")
			r.say(r.bodies:FindFirstChild("away"), "Everybody run!")
			r.say(r.bodies:FindFirstChild("me"), "Everybody run!")
			r.say(r.bodies:FindFirstChild("late"), "Everybody run!", r.server.t - 3)
			r.run(TICK)
			t.eq(#r.loads, 0)
			t.eq(#r.handle.speaking(), 0)
			-- a body driven by this player (its DriverUserId) is never voiced either
			local players = game:GetService("Players")
			rawset(players.LocalPlayer, "UserId", 77)
			local driven = r.bodies:FindFirstChild("late")
			driven:SetAttribute("DriverUserId", 77)
			r.say(driven, "Oh my!")
			r.run(TICK)
			t.eq(#r.loads, 0)
			-- in a minigame: only from the room round the player's own body
			r.flags.inGame = true
			r.flags.me = V3.new(0, 0, 10)
			r.say(r.bodies:FindFirstChild("street"), "Watch out!")
			r.say(r.bodies:FindFirstChild("lane"), "Is that a squirrel up there?")
			r.run(TICK)
			local names = {}
			for _, b in r.handle.speaking() do
				table.insert(names, b.Name)
			end
			t.deepEq(names, { "lane" })
			-- leaving the room's reach mid-line stops it
			r.flags.me = V3.new(0, 0, 200)
			r.run(TICK)
			t.eq(#r.handle.speaking(), 0)
			r.handle.stop()
		end)
	end)

	t.test("the same person saying the same line again needs no new request", function()
		FakeEngine.with(function()
			local r = rig({ { name = "human_9", at = V3.new(12, 0, 0) } })
			local body = r.bodies:FindFirstChild("human_9")
			r.say(body, "Busy day, squirrel?")
			r.run(10)
			body:SetAttribute("Say", "")
			r.say(body, "Busy day, squirrel?")
			r.run(TICK)
			t.eq(#r.loads, 1)
			t.eq(r.handle.stats().cached, 1)
			t.eq(#r.handle.speaking(), 1)
			r.handle.stop()
		end)
	end)

	t.test("a body taken away mid-line frees its voice; the emitter comes back", function()
		FakeEngine.with(function()
			local r = rig({ { name = "gone", at = V3.new(12, 0, 0) }, { name = "next", at = V3.new(14, 0, 0) } })
			local body = r.bodies:FindFirstChild("gone")
			r.say(body, "Help! Spicy rodent!")
			r.run(TICK)
			t.eq(#r.handle.speaking(), 1)
			body:Destroy()
			r.bodies.ChildRemoved.fire(body)
			r.run(TICK)
			t.eq(#r.handle.speaking(), 0)
			local folder = r.holder:FindFirstChild(TownVoices.RIG)
			t.eq(#classes(folder, "AudioEmitter"), Voices.POOL, "every emitter in the rig")
			r.say(r.bodies:FindFirstChild("next"), "Watch out!")
			r.run(TICK)
			t.eq(#r.handle.speaking(), 1)
			r.handle.stop()
		end)
	end)

	t.test("failures are silent; five in a row and the voices stop for the session", function()
		FakeEngine.with(function()
			local r = rig({ { name = "human_1", at = V3.new(12, 0, 0) } })
			local body = r.bodies:FindFirstChild("human_1")
			r.flags.loadOk = false
			for i = 1, 8 do
				r.say(body, if i % 2 == 0 then "Watch out!" else "Everybody run!")
				r.run(TICK)
				t.eq(#r.handle.speaking(), 0)
				r.run(300) -- (past the back-off)
			end
			t.eq(#r.loads, Voices.GIVE_UP)
			t.eq(r.handle.stats().failed, Voices.GIVE_UP)
			t.truthy(not r.handle.available())
			r.flags.loadOk = true
			r.say(body, "Oh my!")
			r.run(TICK)
			t.eq(#r.loads, Voices.GIVE_UP, "no more requests")
			r.handle.stop()
		end)
	end)

	t.test("a client without the audio API: no voices, no error", function()
		FakeEngine.with(function()
			local real = Instance.new
			Instance.new = function(class: string, ...: any): any
				if class == "AudioTextToSpeech" then
					error('Unable to create an Instance of type "AudioTextToSpeech"')
				end
				return real(class, ...)
			end
			local r = rig({ { name = "human_1", at = V3.new(12, 0, 0) } })
			t.truthy(not r.handle.available())
			r.say(r.bodies:FindFirstChild("human_1"), "Oh my!")
			r.run(TICK)
			t.eq(#r.loads, 0)
			t.eq(r.holder:FindFirstChild(TownVoices.RIG), nil, "nothing made")
			r.handle.stop()
		end)
	end)

	t.test("stop() leaves nothing behind", function()
		FakeEngine.with(function()
			local r = rig({ { name = "human_1", at = V3.new(12, 0, 0) } })
			r.say(r.bodies:FindFirstChild("human_1"), "Oh my!")
			r.run(TICK)
			r.handle.stop()
			t.eq(r.holder:FindFirstChild(TownVoices.RIG), nil)
			t.eq(workspace.CurrentCamera:FindFirstChild("TownVoicesListener"), nil)
			t.eq(#classes(r.bodies, "AudioEmitter"), 0)
			r.say(r.bodies:FindFirstChild("human_1"), "Watch out!")
			r.run(TICK)
			t.eq(#r.loads, 1, "and hears nothing more")
		end)
	end)
end
