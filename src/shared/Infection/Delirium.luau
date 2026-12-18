--!strict
-- ReplicatedStorage.Shared.Infection.Delirium
-- The haze of a bitten person a player holds (owner D55, 2026-12-18: "a growing hazy delerious thing happen to you as
-- the player, that forces you to sit down, and disables you, before you go to the hospital"). Two pure halves:
--   ramp(case, now): the server's side. From an Infection/InfectionRules case, where the haze is going: a level `from`
--     at time t0 to a level `to` at t1 (0 = clear, 1 = the peak), whether the player's controls are taken (`locked`:
--     the case is warded, forced to sit until the release) and the phase it is in:
--       clear      bitten, incubating, released, or anything with nothing to show              0 -> 0
--       building   the tell to the peak (symptomsAt -> peakAt)                                0 -> 1
--       peak       forced to sit, the scene, the ambulance, waiting for a bed (warded)        1 -> 1
--       easing     in the bed, from the bed to the cure (bedAt -> the cure)                   1 -> EASED
--       recovering cured, sitting up and walked to the door                                   EASED -> 0
--       treating   a held person standing in the hospital, to their cure                      hazeAt -> 0
--     The server writes it on the body (Server/Infection/InfectionService: HazeFrom, HazeTo, HazeT0, HazeT1, Ward) only
--     when it changes, so the client's haze moves smoothly between the writes on its own clock.
--   level(r, now) and look(level, t): the client's side (Client/World/DeliriumView). The level along the ramp
--     (smoothstep: no step), and what the screen does at that level at time t: blur, the colour's drift (saturation,
--     a slow warm-cool tint, a little less contrast), the vignette's darkness, the camera's sway (roll, pitch, a
--     small drift of the field of view) and how muffled the town sounds.
-- MILD (owner D55: no gore; photosensitivity): nothing flashes or strobes. Every wave in `look` is slower than
-- MAX_HZ (the WCAG flash threshold is 3 a second; these stay under 0.5) and every amplitude is small and capped
-- (CAP); the level itself only ever eases.
-- Interface: PHASES; EASED; CAP; MAX_HZ; ramp(case, now) -> Ramp; level(ramp, now) -> number; look(level, t) -> Look;
--   same(a, b) -> boolean (two ramps the client would show alike)
-- Pure. No side effects on require.

export type Ramp = {
	phase: string,
	from: number,
	to: number,
	t0: number,
	t1: number,
	locked: boolean,
}

export type Look = {
	blur: number, -- BlurEffect.Size (studs of blur, 0 = none)
	saturation: number, -- ColorCorrection.Saturation (negative: greyer)
	contrast: number, -- ColorCorrection.Contrast
	brightness: number, -- ColorCorrection.Brightness
	tint: { number }, -- ColorCorrection.TintColor as r, g, b (0..1)
	vignette: number, -- 0..1: how dark the screen's edges are
	roll: number, -- rad: the camera's sway about its view
	pitch: number, -- rad
	fov: number, -- degrees added to the field of view
	muffle: number, -- 0..1: how muffled the town's sounds are
}

local Delirium = {}

Delirium.PHASES = table.freeze({ "clear", "building", "peak", "easing", "recovering", "treating" })
Delirium.EASED = 0.2 -- the haze left at the cure, gone by the door
Delirium.MAX_HZ = 0.5 -- no wave in `look` is faster than this (cycles a second)
-- the most each part of the look ever reaches (at level 1)
Delirium.CAP = table.freeze({
	blur = 7,
	saturation = -0.35,
	contrast = -0.12,
	brightness = 0.03,
	tint = 0.1, -- how far the tint leans warm or cool from white
	vignette = 0.6,
	roll = math.rad(1.6),
	pitch = math.rad(0.9),
	fov = 3,
	muffle = 0.8,
})

local AT_PEAK: { [string]: boolean } = {
	down = true,
	scene = true,
	enroute = true,
	approach = true,
	assess = true,
	loading = true,
	retrieve = true,
	transit = true,
	admitted = true,
}

local function ramp(phase: string, from: number, to: number, t0: number, t1: number, locked: boolean): Ramp
	return { phase = phase, from = from, to = to, t0 = t0, t1 = t1, locked = locked }
end

-- ramp(case, now): see the header. `case` is an Infection/InfectionRules.Case (read only).
function Delirium.ramp(case: any, now: number): Ramp
	local state = case.state
	local locked = case.warded == true and state ~= "released"
	if case.selfTreat == true and state == "treated" then
		local from = case.hazeAt or 0
		return ramp("treating", from, 0, case.since, math.max(case.since, case.untilT), false)
	end
	if state == "symptomatic" and case.peakAt ~= nil and case.symptomsAt ~= nil then
		local t0, t1 = case.symptomsAt :: number, case.peakAt :: number
		return ramp("building", 0, 1, t0, math.max(t0, t1), locked)
	end
	if locked then
		if AT_PEAK[state] then
			return ramp("peak", 1, 1, case.since, case.since, true)
		elseif state == "treated" then
			local t0 = case.bedAt or case.since
			local t1 = if case.untilT < math.huge then case.untilT else t0
			return ramp("easing", 1, Delirium.EASED, t0, math.max(t0, t1), true)
		elseif state == "recovering" or state == "discharging" then
			-- (from the cure to the door: the recovery and the walk out)
			local t0 = case.since
			local t1 = if state == "recovering" and case.untilT < math.huge then case.untilT else t0
			if state == "discharging" then
				return ramp("recovering", 0, 0, t0, t0, true)
			end
			return ramp("recovering", Delirium.EASED, 0, t0, math.max(t0, t1), true)
		end
	end
	return ramp("clear", 0, 0, now, now, false)
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- level(r, now): the haze at `now` along the ramp (eased at both ends)
function Delirium.level(r: Ramp, now: number): number
	if r.t1 <= r.t0 or now >= r.t1 then
		return if now >= r.t0 then r.to else r.from
	end
	if now <= r.t0 then
		return r.from
	end
	return r.from + (r.to - r.from) * smooth((now - r.t0) / (r.t1 - r.t0))
end

-- same(a, b): nothing the client would show differently (the server writes only a change)
function Delirium.same(a: Ramp?, b: Ramp?): boolean
	if a == nil or b == nil then
		return a == b
	end
	return a.phase == b.phase
		and a.locked == b.locked
		and math.abs(a.from - b.from) < 1e-3
		and math.abs(a.to - b.to) < 1e-3
		and math.abs(a.t0 - b.t0) < 0.05
		and math.abs(a.t1 - b.t1) < 0.05
end

-- slow waves (cycles a second, all under MAX_HZ, none a multiple of another so the sway never settles into a beat)
local HZ = table.freeze({ roll = 0.17, roll2 = 0.29, pitch = 0.13, tint = 0.07, fov = 0.11, blur = 0.23 })

-- look(level, t): what the screen does at haze `level` at time `t` (seconds, any clock)
function Delirium.look(level: number, t: number): Look
	local k = math.clamp(level, 0, 1)
	local C = Delirium.CAP
	local w = 2 * math.pi
	-- the colour leans slowly warm, then cool (never a flash: a full swing takes about 14 s)
	local lean = math.sin(t * w * HZ.tint) * C.tint * k
	local tint = { 1 - math.max(0, -lean) * 0.6, 1 - math.abs(lean) * 0.3, 1 - math.max(0, lean) * 0.8 }
	-- the blur breathes a little round its level (never to nothing, never past the cap)
	local blur = C.blur * k * (0.85 + 0.15 * math.sin(t * w * HZ.blur))
	return {
		blur = math.min(C.blur, blur),
		saturation = C.saturation * k,
		contrast = C.contrast * k,
		brightness = C.brightness * k,
		tint = tint,
		vignette = C.vignette * smooth(k),
		roll = C.roll * k * (0.7 * math.sin(t * w * HZ.roll) + 0.3 * math.sin(t * w * HZ.roll2 + 1.3)),
		pitch = C.pitch * k * math.sin(t * w * HZ.pitch + 0.7),
		fov = C.fov * k * (0.5 + 0.5 * math.sin(t * w * HZ.fov)),
		muffle = C.muffle * smooth(k),
	}
end

-- (the waves above, for the spec that holds them under MAX_HZ)
Delirium.HZ = HZ

return Delirium
