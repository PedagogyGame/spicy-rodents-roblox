--!strict
-- ReplicatedStorage.Shared.Infection.BystanderHelper
-- The one bystander who comes over to a bitten person who has gone down and stays with them until the crew takes over
-- (owner D55, 2026-12-18: "the person who gets bit should have the nearest bystander npc come over to check on them,
-- that makes the waiting for the ambulence scene better"). Not the crowd (Infection/Bystanders: people who gather and
-- look on); one person per patient, the nearest who can come, or nobody when nobody is near.
--   choose(scene, candidates, radius) -> { id }: everyone eligible within `radius` studs, nearest first (ties by id).
--     Who is eligible is the server's to say (Server/Infection/InfectionService: a townsperson out on the street,
--     computer-run, on their feet and free: not police, the hospital's people, a shop's counter, anyone on a protected
--     post, at home, riding, a patient or busy at another scene); the server takes the first it can walk over by a clear
--     way (a line, or round the building in the way) and asks no one else.
--   spots(scene, from, isFree) -> { side, paceA, paceB, back }: where the helper kneels beside the patient (SIDE studs
--     off, on the side they came from), the two ends of their pacing (PACE_OUT from the patient, PACE_HALF either
--     side), and where they step back to when the crew comes (BACK studs off, on the same side). A spot `isFree`
--     rejects (a wall, the road) is turned round the patient a little at a time until one is free; nil when none is.
--   new(id, now, plan) -> Helper; step(helper, now, facts) -> { Order }: the scene as a little state machine:
--       come   walking over (hurrying); at the patient's side ->
--       check  down beside them (crouchCheck), "are you okay?" (CHECK_SECS) ->
--       call   on their feet, on the phone for help (phoneCall, CALL_SECS) ->
--       wait   the plan's loop (Infection/SceneActs.plan.helper: comfort, pace, crouchCheck in its order, WAIT_SECS each;
--              pacing walks between paceA and paceB) until the ambulance is close ->
--       wave   beckoning it in (beckon) until the crew is out with the patient ->
--       back   stepped back to `back`, watching (watch) until the patient is on the stretcher and away ->
--       done   let go: back to their day (Actors/Routine through the brain)
--     Any moment: the patient is gone from the scene (taken in out of sight, stood up, cured) -> done. A walk over
--     that takes more than COME_MAX is given up (done).
--   Orders: { kind = "go", spot = "side" | "paceA" | "paceB" | "back", act? } (walk there, then stand doing `act`),
--     { kind = "act", act } (stand where they are doing it), { kind = "say", situation } (a line through
--     Speech/SpeechRules), { kind = "release" } (once, last).
-- Facts: arrived (the last go is walked), state (the patient's Infection/InfectionRules state, nil when there is no
-- case), ambulance ("none" | "queued" | "assigned" | "arrived" | ...), near (the ambulance is within sight of its stop).
-- Interface: SIDE, PACE_OUT, PACE_HALF, BACK, CHECK_SECS, CALL_SECS, WAIT_SECS, PACE_LEG, COME_MAX; choose; spots;
--   new; step; SCENE (the patient states the helper stays for)
-- Pure; studs and seconds. No side effects on require.

export type Candidate = { id: any, x: number, z: number, eligible: boolean }
export type Spot = { number } -- { x, z }
export type Spots = { side: Spot, paceA: Spot, paceB: Spot, back: Spot }
export type Order = { kind: string, spot: string?, act: string?, situation: string? }
export type Facts = { arrived: boolean, state: string?, ambulance: string?, near: boolean? }
export type Helper = {
	id: any,
	phase: string,
	since: number,
	plan: any, -- Infection/SceneActs.Plan (its helper loop)
	loop: number, -- the index into plan.helper now
	loopAt: number, -- when that act began
	paceTo: string, -- the end of the pacing walked to last
	paceAt: number,
	said: { [string]: boolean },
}

local BystanderHelper = {}

BystanderHelper.SIDE = 2.8 -- studs from the patient: kneeling beside them
BystanderHelper.PACE_OUT = 5 -- studs from the patient: the line they pace along
BystanderHelper.PACE_HALF = 3.5 -- studs either side of it
BystanderHelper.BACK = 9 -- studs from the patient: stepped back for the crew
BystanderHelper.CHECK_SECS = 4.5
BystanderHelper.CALL_SECS = 9
BystanderHelper.WAIT_SECS = 8
BystanderHelper.PACE_LEG = 3 -- s at each end of the pacing
BystanderHelper.COME_MAX = 30

-- the patient on the ground, waiting: the helper stays while the case is in one of these
BystanderHelper.SCENE = table.freeze({
	down = true,
	scene = true,
	enroute = true,
	approach = true,
	assess = true,
	loading = true,
})

-- choose: see the header
function BystanderHelper.choose(scene: { x: number, z: number }, candidates: { Candidate }, radius: number): { any }
	local near: { { id: any, d: number } } = {}
	for _, c in candidates do
		if c.eligible then
			local d = math.sqrt((c.x - scene.x) ^ 2 + (c.z - scene.z) ^ 2)
			if d <= radius then
				table.insert(near, { id = c.id, d = d })
			end
		end
	end
	table.sort(near, function(a, b)
		if math.abs(a.d - b.d) > 1e-9 then
			return a.d < b.d
		end
		return tostring(a.id) < tostring(b.id)
	end)
	local out = {}
	for i, n in near do
		out[i] = n.id
	end
	return out
end

local TURNS = { 0, 0.5, -0.5, 1, -1, 1.5, -1.5, 2.1, -2.1, 2.7, -2.7, math.pi }

-- the first free point `dist` studs from the patient at angle `a`, turned a little at a time
local function round(
	scene: { x: number, z: number },
	a: number,
	dist: number,
	isFree: (x: number, z: number) -> boolean
): Spot?
	for _, turn in TURNS do
		local x, z = scene.x + math.cos(a + turn) * dist, scene.z + math.sin(a + turn) * dist
		if isFree(x, z) then
			return { x, z }
		end
	end
	return nil
end

-- spots: see the header. `from` is where the helper comes from (their side of the patient).
function BystanderHelper.spots(
	scene: { x: number, z: number },
	from: { number },
	isFree: (x: number, z: number) -> boolean
): Spots?
	local dx, dz = from[1] - scene.x, from[2] - scene.z
	local a = if dx * dx + dz * dz > 1e-6 then math.atan2(dz, dx) else 0
	local side = round(scene, a, BystanderHelper.SIDE, isFree)
	if side == nil then
		return nil
	end
	local sa = math.atan2(side[2] - scene.z, side[1] - scene.x)
	local back = round(scene, sa, BystanderHelper.BACK, isFree) or side
	-- the pacing: along the tangent at PACE_OUT on the helper's side
	local cx, cz = scene.x + math.cos(sa) * BystanderHelper.PACE_OUT, scene.z + math.sin(sa) * BystanderHelper.PACE_OUT
	local tx, tz = -math.sin(sa), math.cos(sa)
	local h = BystanderHelper.PACE_HALF
	local paceA: Spot = { cx + tx * h, cz + tz * h }
	local paceB: Spot = { cx - tx * h, cz - tz * h }
	if not isFree(paceA[1], paceA[2]) then
		paceA = { cx, cz }
	end
	if not isFree(paceB[1], paceB[2]) then
		paceB = if isFree(cx, cz) then { cx, cz } else side
	end
	return { side = side, paceA = paceA, paceB = paceB, back = back }
end

function BystanderHelper.new(id: any, now: number, plan: any): Helper
	return {
		id = id,
		phase = "come",
		since = now,
		plan = plan,
		loop = 1,
		loopAt = now,
		paceTo = "paceA",
		paceAt = now,
		said = {},
	}
end

local function enter(h: Helper, phase: string, now: number)
	h.phase = phase
	h.since = now
end

local function sayOnce(h: Helper, key: string, out: { Order })
	if not h.said[key] then
		h.said[key] = true
		table.insert(out, { kind = "say", situation = key })
	end
end

-- the act of the waiting loop now, and the order that starts it
local function startLoop(h: Helper, now: number, out: { Order })
	local list = h.plan and h.plan.helper or { "comfort" }
	local act = list[(h.loop - 1) % #list + 1]
	h.loopAt = now
	if act == "pace" then
		h.paceTo, h.paceAt = "paceA", now
		table.insert(out, { kind = "go", spot = "paceA", act = "pace" })
	else
		table.insert(out, { kind = "go", spot = "side", act = act })
		if act == "comfort" then
			sayOnce(h, "helperComfort", out)
		end
	end
end

-- step: see the header
function BystanderHelper.step(h: Helper, now: number, facts: Facts): { Order }
	local out: { Order } = {}
	if h.phase == "done" then
		return out
	end
	local state = facts.state
	-- the patient is no longer on the ground here (in the ambulance, taken in out of sight, on their feet): over
	local onScene = state ~= nil and BystanderHelper.SCENE[state] == true
	if not onScene or (h.phase == "come" and now - h.since > BystanderHelper.COME_MAX) then
		enter(h, "done", now)
		table.insert(out, { kind = "release" })
		return out
	end
	local crew = state == "approach" or state == "assess" or state == "loading"
	local close = facts.ambulance == "arrived" or facts.near == true
	if crew and h.phase ~= "back" then
		-- the crew is with the patient: out of their way
		enter(h, "back", now)
		table.insert(out, { kind = "go", spot = "back", act = "watch" })
		sayOnce(h, "helperStep", out)
		return out
	end
	local phase = h.phase :: string
	if phase == "come" then
		if facts.arrived then
			enter(h, "check", now)
			table.insert(out, { kind = "act", act = "crouchCheck" })
			sayOnce(h, "helperCheck", out)
		end
	elseif phase == "check" then
		if now - h.since >= BystanderHelper.CHECK_SECS then
			enter(h, "call", now)
			table.insert(out, { kind = "act", act = "phoneCall" })
			sayOnce(h, "helperCall", out)
		end
	elseif phase == "call" then
		if close then
			enter(h, "wave", now)
			table.insert(out, { kind = "act", act = "beckon" })
			sayOnce(h, "helperWave", out)
		elseif now - h.since >= BystanderHelper.CALL_SECS then
			enter(h, "wait", now)
			h.loop = 1
			startLoop(h, now, out)
		end
	elseif phase == "wait" then
		if close then
			enter(h, "wave", now)
			table.insert(out, { kind = "go", spot = "side", act = "beckon" })
			sayOnce(h, "helperWave", out)
		elseif now - h.loopAt >= BystanderHelper.WAIT_SECS then
			h.loop += 1
			startLoop(h, now, out)
		else
			local list = h.plan and h.plan.helper or { "comfort" }
			local act = list[(h.loop - 1) % #list + 1]
			if act == "pace" and facts.arrived and now - h.paceAt >= BystanderHelper.PACE_LEG then
				h.paceTo = if h.paceTo == "paceA" then "paceB" else "paceA"
				h.paceAt = now
				table.insert(out, { kind = "go", spot = h.paceTo, act = "pace" })
			end
		end
	end
	-- (wave and back hold until the crew comes, or the scene is over: above)
	return out
end

return BystanderHelper
