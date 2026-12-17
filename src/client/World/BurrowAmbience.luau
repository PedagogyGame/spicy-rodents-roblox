--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.BurrowAmbience
-- What the gopher burrows feel like from inside, on this client only (BRIEF_ADDENDUM D53; the burrows are
-- Shared/World/BurrowLayout on the enclosed-run contract, as the storm drains are). Quiet and earthy. While the body
-- this player holds is in a burrow's hollow (BurrowLayout.contains), and for C.linger seconds after:
--   * the look: a warm, a little darker grade (ColorCorrectionEffect "BurrowGrade" under the CURRENT CAMERA), eased
--     in and out; no Lighting property is written.
--   * the light: that network's glows in the bake (Workspace.Burrows.<network>.Lights: the rooms and just inside each
--     mouth) switched on, each put back as the bake left it on the way out.
--   * the sound: SoundService.AmbientReverb = CarpetedHallway (soft, close; restored exactly on the way out); the
--     wind in the leaves overhead, very quiet and muffled through the earth (a loop with its highs cut); a soft patter
--     every C.stride studs run; now and then a trickle of soil. Every one an existing licensed library sound the game
--     already plays elsewhere (Shared/Audio/Ambience, World/SewerAmbience): nothing uploaded.
--   * the words: the burrow's name at the top of the screen once on the way in ("UNDERGROUND · Kite Dunes burrow").
-- Interface (pure): C; CUES; VOLUME; grade(level) -> { brightness, contrast, saturation, tint }; placeName(network)
--   -> string
-- Engine: start(ctx) -> Handle; ctx = { current: () -> Model?, layout: Layout?, root: Instance? (Workspace.Burrows),
--   toast: ((text, seconds?) -> ())?, seed: number? }
--   Handle = { step(dt), space() -> string?, level() -> number, counts() -> { [cue]: number }, stop() }
--   start binds step to RunService.RenderStepped; Client/Main also passes space() to World/TownAmbience (silent here).
-- No side effects on require.

local Import = require("../Import")
local BurrowLayout = Import.shared("World/BurrowLayout") :: typeof(require("../../shared/World/BurrowLayout"))

type Layout = typeof(BurrowLayout.new((nil :: any) :: any))

local BurrowAmbience = {}

BurrowAmbience.C = {
	linger = 1.0, -- s the burrow's feel stays after the body leaves the hollow
	fade = 0.6, -- s to ease the look in or out
	stride = 4.5, -- studs run between two pattering steps
	sift = { 9, 22 }, -- s between two trickles of soil (at random)
	nameSeconds = 3.5,
	reverb = "CarpetedHallway",
}

-- cue -> sound id (the game's own: Shared/Audio/Ambience and World/SewerAmbience already play these)
BurrowAmbience.CUES = {
	["burrow.overhead"] = "rbxassetid://9116258071", -- Leaves Rustle Wind Blowing Through Trees 1 (loop, muffled)
	["burrow.patter"] = "rbxassetid://9119455498", -- Spider Footsteps 4: soft fast taps (the sewers' footfall)
	["burrow.sift"] = "rbxassetid://9114518779", -- Foliage Rustle 3: a dry trickle (soil from the roof)
}

BurrowAmbience.VOLUME = {
	["burrow.overhead"] = 0.07,
	["burrow.patter"] = 0.1,
	["burrow.sift"] = 0.08,
}

-- the look at `level` (0 outside, 1 all the way in): warm and a little dim, never dark (the players' view: D53)
function BurrowAmbience.grade(level: number): { brightness: number, contrast: number, saturation: number, tint: Color3 }
	local l = math.clamp(level, 0, 1)
	return {
		brightness = -0.04 * l,
		contrast = 0.06 * l,
		saturation = -0.08 * l,
		tint = Color3.new(1, 1 - 0.07 * l, 1 - 0.16 * l),
	}
end

function BurrowAmbience.placeName(network: { name: string }): string
	return `UNDERGROUND · {network.name}`
end

export type Handle = {
	step: (dt: number) -> (),
	space: () -> string?,
	level: () -> number,
	counts: () -> { [string]: number },
	stop: () -> (),
}

export type Context = {
	current: () -> Model?,
	layout: Layout?,
	root: Instance?,
	toast: ((text: string, seconds: number?) -> ())?,
	seed: number?,
}

function BurrowAmbience.start(ctx: Context): Handle
	local C = BurrowAmbience.C
	local layout = ctx.layout or BurrowLayout.default()
	local RunService = game:GetService("RunService")
	local SoundService = game:GetService("SoundService")
	local rng = Random.new(ctx.seed or 5301)

	local byspace: { [string]: { name: string, space: string } } = {}
	if layout then
		for _, n in (layout :: Layout).networks do
			byspace[n.space] = n
		end
	end

	local counts: { [string]: number } = {}
	local function play(cue: string)
		counts[cue] = (counts[cue] or 0) + 1
		local s = Instance.new("Sound")
		s.Name = `Burrow_{cue}`
		s.SoundId = BurrowAmbience.CUES[cue]
		s.Volume = BurrowAmbience.VOLUME[cue] or 0.1
		s.Parent = SoundService
		s.Ended:Once(function()
			s:Destroy()
		end)
		s:Play()
	end
	local overhead: Sound? = nil
	local function hum(on: boolean)
		if on and overhead == nil then
			counts["burrow.overhead"] = (counts["burrow.overhead"] or 0) + 1
			local s = Instance.new("Sound")
			s.Name = "Burrow_overhead"
			s.SoundId = BurrowAmbience.CUES["burrow.overhead"]
			s.Looped = true
			s.Volume = BurrowAmbience.VOLUME["burrow.overhead"]
			local eq = Instance.new("EqualizerSoundEffect")
			eq.LowGain = 0
			eq.MidGain = -12
			eq.HighGain = -40
			eq.Parent = s
			s.Parent = SoundService
			s:Play()
			overhead = s
		elseif not on and overhead then
			(overhead :: Sound):Destroy()
			overhead = nil
		end
	end

	local gradeFx: ColorCorrectionEffect? = nil
	local function fx(): ColorCorrectionEffect
		if gradeFx == nil or (gradeFx :: ColorCorrectionEffect).Parent == nil then
			local g = Instance.new("ColorCorrectionEffect")
			g.Name = "BurrowGrade"
			g.Enabled = false
			g.Parent = workspace.CurrentCamera
			gradeFx = g
		end
		return gradeFx :: ColorCorrectionEffect
	end

	-- the network's glows, put back as they were
	local saved: { [Light]: boolean } = {}
	local function lightsOf(space: string): { Light }
		local out = {}
		local root = ctx.root or workspace:FindFirstChild("Burrows")
		if root == nil then
			return out
		end
		for _, net in root:GetChildren() do
			if net:GetAttribute("Space") == space then
				local f = net:FindFirstChild("Lights")
				for _, d in if f then f:GetDescendants() else {} do
					if d:IsA("Light") then
						table.insert(out, d :: Light)
					end
				end
			end
		end
		return out
	end
	local function lightsOn(space: string?)
		for l, was in saved do
			if l.Parent then
				l.Enabled = was
			end
		end
		table.clear(saved)
		if space then
			for _, l in lightsOf(space :: string) do
				saved[l] = l.Enabled
				l.Enabled = true
			end
		end
	end

	local savedReverb: Enum.ReverbType? = nil
	local function reverb(on: boolean)
		if on and savedReverb == nil then
			savedReverb = SoundService.AmbientReverb
			SoundService.AmbientReverb = (Enum.ReverbType :: any)[C.reverb]
		elseif not on and savedReverb ~= nil then
			SoundService.AmbientReverb = savedReverb :: Enum.ReverbType
			savedReverb = nil
		end
	end

	local here: string? = nil
	local lastSpace: string? = nil
	local shown: string? = nil
	local since = math.huge
	local level = 0
	local walked = 0
	local lastAt: Vector3? = nil
	local nextSift = rng:NextNumber(C.sift[1], C.sift[2])

	local function step(dt: number)
		local body = ctx.current()
		local root = if body then body.PrimaryPart else nil
		here = nil
		local at: Vector3? = nil
		if layout and body and root then
			local p = root.Position
			local hip = body:GetAttribute("HipHeight")
			local feet = p.Y - (if type(hip) == "number" then hip else 0)
			here = (layout :: Layout).contains(p.X, feet, p.Z)
			at = p
		end
		if here then
			lastSpace, since = here, 0
		else
			since += dt
		end
		local active = if here then here elseif since < C.linger then lastSpace else nil
		if active ~= shown then
			lightsOn(active)
			reverb(active ~= nil)
			hum(active ~= nil)
			if active and shown == nil and ctx.toast and byspace[active :: string] then
				ctx.toast(BurrowAmbience.placeName(byspace[active :: string]), C.nameSeconds)
			end
			shown = active
			walked = 0
		end
		level = math.clamp(level + (if active then dt else -dt) / C.fade, 0, 1)
		if level > 0 or (gradeFx and (gradeFx :: ColorCorrectionEffect).Enabled) then
			local g = fx()
			local look = BurrowAmbience.grade(level)
			g.Enabled = level > 0
			g.Brightness = look.brightness
			g.Contrast = look.contrast
			g.Saturation = look.saturation
			g.TintColor = look.tint
		end
		if here and at then
			if lastAt then
				walked += ((at :: Vector3) - (lastAt :: Vector3)).Magnitude
			end
			if walked >= C.stride then
				walked = 0
				play("burrow.patter")
			end
			nextSift -= dt
			if nextSift <= 0 then
				nextSift = rng:NextNumber(C.sift[1], C.sift[2])
				play("burrow.sift")
			end
		end
		lastAt = at
	end

	local conn = RunService.RenderStepped:Connect(step)
	return {
		step = step,
		space = function(): string?
			return here
		end,
		level = function(): number
			return level
		end,
		counts = function(): { [string]: number }
			return counts
		end,
		stop = function()
			conn:Disconnect()
			lightsOn(nil)
			reverb(false)
			hum(false)
			if gradeFx then
				(gradeFx :: ColorCorrectionEffect):Destroy()
				gradeFx = nil
			end
		end,
	}
end

return BurrowAmbience
