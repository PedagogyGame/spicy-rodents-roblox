--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Animation.FootGuard
-- The hero body's paws kept on the ground as this client draws them (owner D56: on the live client the Spicy Rodent
-- stood with the lawn 0.62-0.74 st up its body, while a headless engine run of the same code put its soles on the
-- ground; a townsperson, a fox and a deer stood right on the same lawns). Animation/AnimationDriver measures, a few
-- times a second, where the four toe bones are drawn (Bone.TransformedWorldCFrame: the clip, the layers and the Root
-- bone's offset as this client evaluates them) against the game's ground under each toe, and this module turns that
-- into a vertical correction of the visible body, which the driver adds to the Root bone's offset (applyOffset):
--   * only on the ground (KinematicPose mode "ground" for a held body, the driver's own mode for the rest; no perch on
--     a wire, branch, roof, trunk or hollow; not wading; not seated, posed as a patient or on a ride);
--   * the paws' contact: the mean of the two lowest toes' gaps (sole over the ground: the toe bone stands TOE_REST over
--     its sole), taken without the correction already applied, and the lowest of that over the last C.window seconds
--     (a running stride lifts every paw in turn: the lowest over a stride is the planted paw);
--   * past C.below under the ground (sunk) or C.above over it (floating) the correction comes on, the contact's
--     opposite, clamped to C.clamp; it stays on while the contact is past half those (hysteresis) and goes back to 0
--     once the paws are within them without it;
--   * eased at C.rate (never a jump), decaying to 0 when not needed or not on the ground.
-- It never fights the slope (the toes are measured against the ground under each of them, so a body tilted along a
-- slope reads as planted) nor the perch layers (off the ground it is off). Each body's state is kept for the owner's
-- lawn readout (of(body)); the driver warns once per body per session the first time it corrects (warnLine).
-- Pure: no engine (the driver reads the bones and the ground and feeds numbers in). Lune-tested: tests/unit/foot_guard.
-- Interface: C; TOE_REST; new() -> State; contact(gaps) -> number?; decide(raw, active) -> (target, active);
--   sample(state, gaps?, eligible, now) -> (); ease(state, dt) -> offset; track(body, state); of(body) -> State?;
--   warnLine(name, state, extra?) -> string; eligible(mode, perch, wading, posed) -> boolean

local FootGuard = {}

FootGuard.C = table.freeze({
	every = 0.1, -- seconds between two measures
	window = 0.6, -- seconds of measures the contact is the lowest of (a stride and more)
	below = 0.12, -- studs under the ground before it corrects
	above = 0.25, -- studs over the ground before it corrects
	release = 0.5, -- once on, it stays on while the contact is past this share of those
	clamp = 1, -- studs at most either way
	rate = 4, -- 1/s: how fast the correction eases in and out
})
FootGuard.TOE_REST = 0.02 -- studs a toe bone stands over its sole at rest (the hero rigs, measured on the CI place)

export type State = {
	offset: number, -- studs the visible body is raised by now (eased; negative: lowered)
	target: number,
	active: boolean,
	raw: number?, -- the paws' contact without the correction (studs over the ground; negative: under it)
	samples: { { t: number, raw: number } },
	nextAt: number,
	warned: boolean,
	most: number, -- the largest correction asked for, either way (for the readout)
	disabled: boolean, -- the bones' drawn pose cannot be read here (Lune, a body without toes)
}

function FootGuard.new(): State
	return {
		offset = 0,
		target = 0,
		active = false,
		raw = nil,
		samples = {},
		nextAt = 0,
		warned = false,
		most = 0,
		disabled = false,
	}
end

-- Where a pause or a walk is guarded: on the ground only (`mode` the body's, `perch` its idle context), not wading,
-- not in a posed state (seated, a patient, a ride).
function FootGuard.eligible(mode: string?, perch: string?, wading: boolean, posed: boolean): boolean
	return mode == "ground" and (perch == nil or perch == "ground") and not wading and not posed
end

-- The paws' contact from the toes' gaps (studs over the ground each): the mean of the two lowest. nil: none.
function FootGuard.contact(gaps: { number }): number?
	local n = #gaps
	if n == 0 then
		return nil
	end
	local a, b = math.huge, math.huge
	for _, g in gaps do
		if g < a then
			a, b = g, a
		elseif g < b then
			b = g
		end
	end
	return if b < math.huge then (a + b) / 2 else a
end

-- What correction a contact `raw` asks for (pure): (target, active). `active`: whether it was on.
function FootGuard.decide(raw: number, active: boolean): (number, boolean)
	local C = FootGuard.C
	local on = raw < -C.below or raw > C.above
	if not on and active then
		on = raw < -C.below * C.release or raw > C.above * C.release
	end
	if not on then
		return 0, false
	end
	return math.clamp(-raw, -C.clamp, C.clamp), true
end

-- One measure: the toes' gaps as drawn (with the correction applied when they were read, state.offset), or nil and
-- `eligible` false off the ground. Sets the target.
function FootGuard.sample(st: State, gaps: { number }?, eligible: boolean, now: number)
	local low = if gaps and eligible then FootGuard.contact(gaps) else nil
	if low == nil then
		table.clear(st.samples)
		st.raw, st.target, st.active = nil, 0, false
		return
	end
	local raw = low - st.offset
	table.insert(st.samples, { t = now, raw = raw })
	local keep = now - FootGuard.C.window
	while #st.samples > 0 and st.samples[1].t < keep do
		table.remove(st.samples, 1)
	end
	local least = raw
	for _, s in st.samples do
		least = math.min(least, s.raw)
	end
	st.raw = least
	-- (it comes on only over a whole window of measures: one measure in a stride's flight is not a float)
	local full = now - st.samples[1].t >= FootGuard.C.window - FootGuard.C.every * 1.5
	if full or st.active then
		st.target, st.active = FootGuard.decide(least, st.active)
	end
	if math.abs(st.target) > math.abs(st.most) then
		st.most = st.target
	end
end

-- One frame: the correction eased toward its target; returns it.
function FootGuard.ease(st: State, dt: number): number
	local k = 1 - math.exp(-FootGuard.C.rate * math.max(dt, 0))
	local o = st.offset + (st.target - st.offset) * k
	if st.target == 0 and math.abs(o) < 0.002 then
		o = 0
	end
	st.offset = math.clamp(o, -FootGuard.C.clamp, FootGuard.C.clamp)
	return st.offset
end

-- the bodies' states, for the owner's readout (Client/UI/LawnReadout)
local states: { [any]: State } = setmetatable({}, { __mode = "k" }) :: any

function FootGuard.track(body: any, st: State?)
	(states :: any)[body] = st
end

function FootGuard.of(body: any): State?
	return states[body]
end

-- The one warning a body gets (pure): what was measured and what is done about it.
function FootGuard.warnLine(name: string, st: State, extra: string?): string
	local raw = st.raw or 0
	local where = if raw < 0 then "under" else "over"
	local act = if st.target > 0 then "raising" else "lowering"
	return string.format(
		"FootGuard: %s's paws drawn %.3f st %s the ground; %s the drawn body by %.3f st%s",
		name,
		math.abs(raw),
		where,
		act,
		math.abs(st.target),
		if extra then " (" .. extra .. ")" else ""
	)
end

return FootGuard
