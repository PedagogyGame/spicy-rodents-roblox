--!strict
-- ReplicatedStorage.Shared.Infection.SceneActs
-- What the people in a bite scene and at the hospital do with their bodies (owner D55, 2026-12-18: "better diverse
-- animations for when that happens, for those characters"). The town's people are R15 bodies animated by the
-- stock Roblox clips (Client/Animation/AnimationDriver: idle, walk, run, sit; nothing uploaded); an act is a
-- procedural pose laid on top of whatever the clip gives each joint, the way the driver already straightens a sitting
-- patient's legs and steadies a walker's torso. The server picks the acts and writes the one a body is doing as its
-- Act attribute (Server/Infection/InfectionService); every client poses it from here.
--   the victim on the ground   clutchAnkle, wobble, slumpSit, lieBack, shiver, holdHead
--   the bystander who helps    crouchCheck, phoneCall, beckon (a wave over the head or a come-here sweep), pace (arms
--                              folded or a hand at the back of the neck, while walking up and down), comfort (a hand on
--                              the patient's shoulder), watch (stepped back, hands clasped)
--   the paramedic              pulse (kneeling, two fingers at the wrist, an eye on the watch), radio (a hand at the
--                              shoulder radio)
--   the nurse at the bedside   checkPulse, drip (hanging the bag on the stand), compress (a cold cloth on the brow),
--                              chart (notes on a clipboard)
--   the doctor                 stethoscope, notes, explain
--   the patient in the bed     restBed (lying back on the raised mattress), sitUp (recovering), wave (at the door)
-- VARIETY: plan(seed, prev) picks, by seed, the order of the victim's acts on the ground (its first one of FIRST,
-- then no act twice running), the order the bystander goes through comfort / pace / crouchCheck while waiting, the
-- side (which ankle, which hand), the wave's kind, how the pacer holds their arms, the nurse's and the doctor's order
-- and a tempo; its `sig` names all of that, and a plan never has the signature `prev` (the scene before): no two
-- scenes in a row look the same.
-- MILD: every movement is slow (a sway, a breath, a wave of the hand); the only quick one is a shiver's tremble,
-- a few hundredths of a radian.
-- Joints are R15 Motor6D names; a pose is { [joint]: { rx, ry, rz } } radians, laid on the clip's own transform
-- (joint.Transform = clip * CFrame.Angles(rx, ry, rz)). Signs, in each joint's own frame: +rx lifts an arm or a thigh
-- forward and bends an elbow; -rx bends a knee, leans the waist forward and drops the head; +rz swings the right arm
-- out to the side (the left arm out is -rz). A pose for the right side is mirrored for the left.
-- Interface: VICTIM, FIRST, HELPER, CREW, NURSE, DOCTOR, PATIENT, ALL; JOINTS; plan(seed, prev?) -> Plan;
--   victimAt(plan, elapsed) -> act; nurseAt(plan, elapsed) -> act; doctorAt(plan, elapsed) -> act;
--   pose(act, t, plan-ish { side, wave, pace, tempo }?) -> Pose? { joints, kneel: boolean, lie: number };
--   mirror(joints) -> joints; known(act) -> boolean; style(plan) -> string; parseStyle(s) -> Style; MAX_HZ
-- Pure. No side effects on require.

export type Rot = { number } -- { rx, ry, rz }
export type Pose = {
	joints: { [string]: Rot },
	kneel: boolean, -- down on the heels (the body lowered as Brains/Staff's "kneel" task)
	lie: number, -- studs the body is lowered further (lying back on the ground)
}
export type Plan = {
	seed: number,
	victim: { string },
	victimSecs: { number },
	helper: { string },
	nurse: { string },
	doctor: { string },
	side: string, -- "right" | "left"
	wave: string, -- "overhead" | "sweep"
	pace: string, -- "folded" | "neck"
	tempo: number,
	sig: string,
}
export type Style = { side: string?, wave: string?, pace: string?, tempo: number? }

local SceneActs = {}

SceneActs.VICTIM = table.freeze({ "clutchAnkle", "wobble", "slumpSit", "lieBack", "shiver", "holdHead" })
SceneActs.FIRST = table.freeze({ "clutchAnkle", "holdHead", "wobble" }) -- right after the fall
SceneActs.HELPER = table.freeze({ "crouchCheck", "phoneCall", "beckon", "pace", "comfort", "watch" })
SceneActs.WAITING = table.freeze({ "comfort", "pace", "crouchCheck" }) -- the bystander's loop while waiting
SceneActs.CREW = table.freeze({ "pulse", "radio" })
SceneActs.NURSE = table.freeze({ "checkPulse", "drip", "compress", "chart" })
SceneActs.DOCTOR = table.freeze({ "stethoscope", "notes", "explain" })
SceneActs.PATIENT = table.freeze({ "restBed", "sitUp", "wave" })
SceneActs.JOINTS = table.freeze({
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"LeftElbow",
	"LeftWrist",
	"RightShoulder",
	"RightElbow",
	"RightWrist",
	"LeftHip",
	"LeftKnee",
	"LeftAnkle",
	"RightHip",
	"RightKnee",
	"RightAnkle",
})
SceneActs.MAX_HZ = 1 -- no movement but the shiver's tremble cycles faster than this
SceneActs.TREMBLE_HZ = 4.5
SceneActs.VICTIM_SECS = table.freeze({ 9, 15 }) -- each act on the ground lasts this long (by seed)

local ALL: { [string]: boolean } = {}
for _, list in
	{ SceneActs.VICTIM, SceneActs.HELPER, SceneActs.CREW, SceneActs.NURSE, SceneActs.DOCTOR, SceneActs.PATIENT }
do
	for _, a in list do
		ALL[a] = true
	end
end
SceneActs.ALL = table.freeze(ALL)

function SceneActs.known(act: any): boolean
	return type(act) == "string" and ALL[act] == true
end

-- a small seeded generator (an LCG: the same seed gives the same plan on every machine)
local function rng(seed: number): () -> number
	local s = math.floor(math.abs(seed)) % 2147483647
	if s == 0 then
		s = 1
	end
	return function(): number
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
end

local function shuffled(list: { string }, r: () -> number): { string }
	local out = table.clone(list)
	for i = #out, 2, -1 do
		local j = 1 + math.floor(r() * i)
		out[i], out[j] = out[j], out[i]
	end
	return out
end

local function build(seed: number): Plan
	local r = rng(seed * 7 + 13)
	-- the victim: one of FIRST, then the others in a shuffled order (no act twice running)
	local first = SceneActs.FIRST[1 + math.floor(r() * #SceneActs.FIRST)]
	local rest: { string } = {}
	for _, a in SceneActs.VICTIM do
		if a ~= first then
			table.insert(rest, a)
		end
	end
	local victim = { first }
	for _, a in shuffled(rest, r) do
		table.insert(victim, a)
		if #victim >= 4 then
			break
		end
	end
	local lo, hi = SceneActs.VICTIM_SECS[1], SceneActs.VICTIM_SECS[2]
	local secs: { number } = {}
	for i = 1, #victim do
		secs[i] = lo + (hi - lo) * r()
	end
	local plan: Plan = {
		seed = seed,
		victim = victim,
		victimSecs = secs,
		helper = shuffled(SceneActs.WAITING :: any, r),
		nurse = shuffled(SceneActs.NURSE :: any, r),
		doctor = shuffled(SceneActs.DOCTOR :: any, r),
		side = if r() < 0.5 then "right" else "left",
		wave = if r() < 0.5 then "overhead" else "sweep",
		pace = if r() < 0.5 then "folded" else "neck",
		tempo = 0.85 + 0.3 * r(),
		sig = "",
	}
	plan.sig = table.concat(plan.victim, ",")
		.. "|"
		.. table.concat(plan.helper, ",")
		.. "|"
		.. table.concat(plan.nurse, ",")
		.. "|"
		.. table.concat(plan.doctor, ",")
		.. "|"
		.. plan.side
		.. "|"
		.. plan.wave
		.. "|"
		.. plan.pace
	return plan
end

-- plan(seed, prev): the acts of one scene (see the header); never the signature `prev`
function SceneActs.plan(seed: number, prev: string?): Plan
	local plan = build(seed)
	local k = 0
	while plan.sig == prev and k < 50 do
		k += 1
		plan = build(seed + k * 7919)
	end
	return plan
end

-- the act at `elapsed` s into a list played in turn, each `each` s long (or by the list of lengths), round again
local function along(list: { string }, lengths: { number }?, each: number, elapsed: number): string
	local total = 0
	for i = 1, #list do
		total += if lengths then lengths[i] else each
	end
	local t = math.max(0, elapsed) % math.max(0.001, total)
	for i = 1, #list do
		local len = if lengths then lengths[i] else each
		if t < len then
			return list[i]
		end
		t -= len
	end
	return list[#list]
end

-- victimAt: the victim's act `elapsed` s after they went down
function SceneActs.victimAt(plan: Plan, elapsed: number): string
	return along(plan.victim, plan.victimSecs, 0, elapsed)
end

SceneActs.NURSE_SECS = 9 -- each bedside job lasts this long
SceneActs.DOCTOR_SECS = 7

function SceneActs.nurseAt(plan: Plan, elapsed: number): string
	return along(plan.nurse, nil, SceneActs.NURSE_SECS, elapsed)
end

function SceneActs.doctorAt(plan: Plan, elapsed: number): string
	return along(plan.doctor, nil, SceneActs.DOCTOR_SECS, elapsed)
end

local MIRROR: { [string]: string } = {}
for _, j in SceneActs.JOINTS do
	if string.sub(j, 1, 4) == "Left" then
		MIRROR[j] = "Right" .. string.sub(j, 5)
	elseif string.sub(j, 1, 5) == "Right" then
		MIRROR[j] = "Left" .. string.sub(j, 6)
	end
end

-- mirror: the same pose on the other side (left for right; the turns about y and z reversed)
function SceneActs.mirror(joints: { [string]: Rot }): { [string]: Rot }
	local out: { [string]: Rot } = {}
	for name, r in joints do
		out[MIRROR[name] or name] = { r[1], -r[2], -r[3] }
	end
	return out
end

local TAU = 2 * math.pi

-- the poses, each for the right side (see the header for the signs); `t` in seconds, already scaled by the tempo
local function shape(act: string, t: number, style: Style): Pose?
	local function s(hz: number, phase: number?): number
		return math.sin(t * TAU * hz + (phase or 0))
	end
	local j: { [string]: Rot } = {}
	local kneel, lie = false, 0
	if act == "clutchAnkle" then
		-- knee drawn up, both hands round the ankle, rocking a little
		j.RightHip = { 0.7, 0, 0 }
		j.RightKnee = { -1.5, 0, 0 }
		j.Waist = { -0.45 + 0.06 * s(0.27), 0, 0 }
		j.Neck = { -0.35, 0, 0.05 * s(0.2) }
		j.RightShoulder = { 0.95, 0, -0.1 }
		j.LeftShoulder = { 0.95, 0, 0.25 }
		j.RightElbow = { 0.35, 0, 0 }
		j.LeftElbow = { 0.45, 0, 0 }
	elseif act == "wobble" then
		-- sitting, swaying, propped on the hands behind
		j.Root = { 0, 0, 0.1 * s(0.21) }
		j.Waist = { -0.1, 0, 0.07 * s(0.21, 0.6) }
		j.Neck = { -0.15 + 0.1 * s(0.15), 0, 0.08 * s(0.21, 1.1) }
		j.RightShoulder = { -0.45, 0, 0.25 }
		j.LeftShoulder = { -0.45, 0, -0.25 }
	elseif act == "slumpSit" then
		-- slumped forward, the head hanging, hands in the lap, slow breaths
		j.Waist = { -0.5 + 0.03 * s(0.2), 0, 0 }
		j.Neck = { -0.6, 0, 0 }
		j.RightShoulder = { 0.35, 0, -0.15 }
		j.LeftShoulder = { 0.35, 0, 0.15 }
		j.RightElbow = { 0.5, 0, 0 }
		j.LeftElbow = { 0.5, 0, 0 }
	elseif act == "lieBack" then
		-- lying back on the ground (the legs stay flat: the hips take the turn back), a hand on the brow
		j.Root = { 1.2, 0, 0 }
		j.LeftHip = { -1.2, 0, 0 }
		j.RightHip = { -1.2, 0, 0 }
		j.Waist = { 0.1 + 0.03 * s(0.18), 0, 0 }
		j.Neck = { -0.3, 0, 0.1 * s(0.1) }
		j.RightShoulder = { 2.5, 0, 0.2 }
		j.RightElbow = { 1.8, 0, 0 }
		j.LeftShoulder = { 0.2, 0, -0.55 }
		lie = 0.5
	elseif act == "shiver" then
		-- hugging themselves, a small fast tremble
		local tremble = 0.02 * s(SceneActs.TREMBLE_HZ)
		j.Waist = { -0.25, 0, tremble }
		j.Neck = { -0.2, 0, -tremble }
		j.RightShoulder = { 0.75, 0, -0.5 }
		j.LeftShoulder = { 0.75, 0, 0.5 }
		j.RightElbow = { 1.9, 0, 0 }
		j.LeftElbow = { 1.9, 0, 0 }
	elseif act == "holdHead" then
		-- both hands at the temples, rocking the head slowly
		j.Waist = { -0.2, 0, 0 }
		j.Neck = { -0.25, 0, 0.12 * s(0.13) }
		j.RightShoulder = { 2.3, 0, 0.4 }
		j.LeftShoulder = { 2.3, 0, -0.4 }
		j.RightElbow = { 2.2, 0, 0 }
		j.LeftElbow = { 2.2, 0, 0 }
	elseif act == "crouchCheck" then
		-- down beside them, a hand out to them, a nod now and then
		kneel = true
		j.Waist = { -0.35, 0, 0 }
		j.Neck = { -0.35 + 0.05 * s(0.25), 0, 0 }
		j.RightShoulder = { 1.0, 0, 0 }
		j.RightElbow = { 0.4, 0, 0 }
		j.LeftShoulder = { 0.3, 0, 0 }
	elseif act == "phoneCall" then
		-- the phone at the ear, the other hand talking
		j.RightShoulder = { 0.35, 0, 0.45 }
		j.RightElbow = { 2.4, 0, 0 }
		j.Neck = { 0, 0, -0.12 }
		j.LeftShoulder = { 0.25 + 0.2 * s(0.18), 0, 0 }
		j.LeftElbow = { 0.6 + 0.3 * s(0.18, 0.5), 0, 0 }
	elseif act == "beckon" then
		if style.wave == "sweep" then
			-- come here: the arm out in front, the forearm sweeping in
			j.RightShoulder = { 1.4, 0, 0.2 }
			j.RightElbow = { 0.4 + 0.9 * (0.5 + 0.5 * s(0.8)), 0, 0 }
		else
			-- over here: the arm high, waving
			j.RightShoulder = { 0.2, 0, 2.5 + 0.35 * s(0.9) }
			j.RightElbow = { 0.3 + 0.25 * s(0.9, 0.4), 0, 0 }
		end
		j.Neck = { 0.1, 0, 0 }
	elseif act == "pace" then
		if style.pace == "neck" then
			j.RightShoulder = { 2.0, 0, 0.6 }
			j.RightElbow = { 2.3, 0, 0 }
		else
			j.RightShoulder = { 0.5, 0, -0.35 }
			j.LeftShoulder = { 0.5, 0, 0.35 }
			j.RightElbow = { 1.8, 0, 0 }
			j.LeftElbow = { 1.8, 0, 0 }
		end
		j.Neck = { -0.15, 0, 0 }
	elseif act == "comfort" then
		-- down beside them, a hand on their shoulder
		kneel = true
		j.Waist = { -0.25, 0, 0 }
		j.Neck = { -0.2 + 0.04 * s(0.16), 0, 0.08 }
		j.RightShoulder = { 1.3, 0, -0.15 }
		j.RightElbow = { 0.25, 0, 0 }
		j.LeftShoulder = { 0.2, 0, 0 }
		j.LeftElbow = { 0.6, 0, 0 }
	elseif act == "watch" then
		-- stepped back, hands clasped in front, shifting their weight
		j.Root = { 0, 0, 0.03 * s(0.08) }
		j.RightShoulder = { 0.45, 0, -0.25 }
		j.LeftShoulder = { 0.45, 0, 0.25 }
		j.RightElbow = { 0.9, 0, 0 }
		j.LeftElbow = { 0.9, 0, 0 }
		j.Neck = { -0.1, 0, 0 }
	elseif act == "pulse" then
		kneel = true
		j.Neck = { -0.4, 0, 0 }
		j.RightShoulder = { 1.1, 0, 0 }
		j.RightElbow = { 0.5, 0, 0 }
		j.LeftShoulder = { 0.9, 0, 0.2 }
		j.LeftElbow = { 1.3, 0, 0 }
	elseif act == "radio" then
		j.RightShoulder = { 0.6, 0, -0.5 }
		j.RightElbow = { 2.0, 0, 0 }
		j.Neck = { -0.05, 0.2, 0.15 }
	elseif act == "checkPulse" then
		j.Waist = { -0.3, 0, 0 }
		j.Neck = { -0.35, 0, 0 }
		j.RightShoulder = { 1.0, 0, 0 }
		j.RightElbow = { 0.3, 0, 0 }
		j.LeftShoulder = { 0.9, 0, 0.2 }
		j.LeftElbow = { 1.4, 0, 0 }
	elseif act == "drip" then
		-- reaching up to the bag on the stand, the fingers at the line
		j.RightShoulder = { 2.6, 0, 0.1 }
		j.RightElbow = { 0.4, 0, 0 }
		j.RightWrist = { 0, 0, 0.2 * s(0.35) }
		j.LeftShoulder = { 1.8, 0, -0.1 }
		j.LeftElbow = { 0.8, 0, 0 }
		j.Neck = { 0.35, 0, 0 }
	elseif act == "compress" then
		j.Waist = { -0.45, 0, 0 }
		j.Neck = { -0.4, 0, 0 }
		j.RightShoulder = { 1.5, 0, 0 }
		j.RightElbow = { 0.5, 0, 0 }
		j.LeftShoulder = { 0.3, 0, 0 }
	elseif act == "chart" or act == "notes" then
		-- the clipboard held at the chest, the pen moving slowly
		j.RightShoulder = { 0.7, 0, -0.15 }
		j.LeftShoulder = { 0.7, 0, 0.15 }
		j.RightElbow = { 1.4, 0, 0 }
		j.LeftElbow = { 1.4, 0, 0 }
		j.RightWrist = { 0, 0, 0.12 * s(0.45) }
		j.Neck = { -0.5, 0, 0 }
	elseif act == "stethoscope" then
		j.Waist = { -0.4, 0, 0 }
		j.Neck = { -0.3, 0, 0 }
		j.RightShoulder = { 1.4, 0, 0.1 * s(0.12) }
		j.RightElbow = { 0.5, 0, 0 }
		j.LeftShoulder = { 0.3, 0, 0 }
	elseif act == "explain" then
		j.RightShoulder = { 0.6 + 0.15 * s(0.3), 0, 0.1 }
		j.LeftShoulder = { 0.6 + 0.15 * s(0.3, 2), 0, -0.1 }
		j.RightElbow = { 1.2 + 0.2 * s(0.3, 1), 0, 0 }
		j.LeftElbow = { 1.2 + 0.2 * s(0.3, 3), 0, 0 }
		j.Neck = { 0.04 * s(0.25), 0, 0 }
	elseif act == "restBed" then
		-- lying back on the raised mattress, breathing slowly
		j.Root = { 0.5, 0, 0 }
		j.LeftHip = { -0.5, 0, 0 }
		j.RightHip = { -0.5, 0, 0 }
		j.Waist = { 0.03 * s(0.2), 0, 0 }
		j.Neck = { -0.2, 0, 0 }
		j.RightShoulder = { 0.2, 0, 0.1 }
		j.LeftShoulder = { 0.2, 0, -0.1 }
	elseif act == "sitUp" then
		-- sitting up, hands in the lap, looking round
		j.Neck = { 0, 0.3 * s(0.08), 0 }
		j.RightShoulder = { 0.4, 0, 0 }
		j.LeftShoulder = { 0.4, 0, 0 }
		j.RightElbow = { 0.6, 0, 0 }
		j.LeftElbow = { 0.6, 0, 0 }
	elseif act == "wave" then
		j.RightShoulder = { 0.2, 0, 2.2 + 0.3 * s(0.9) }
		j.RightElbow = { 0.6, 0, 0 }
	else
		return nil
	end
	return { joints = j, kneel = kneel, lie = lie }
end

-- style(plan) -> string: what a client needs of the plan to pose an act its way (the body's ActStyle attribute);
-- parseStyle(s) -> Style: back again (anything unreadable is the plain right-handed style)
function SceneActs.style(plan: Plan): string
	return `{plan.side},{plan.wave},{plan.pace},{math.floor(plan.tempo * 100 + 0.5) / 100}`
end

function SceneActs.parseStyle(s: any): Style
	if type(s) ~= "string" then
		return {}
	end
	local side, wave, pace, tempo = string.match(s, "^(%a+),(%a+),(%a+),([%d%.]+)$")
	local k = tonumber(tempo)
	return {
		side = if side == "left" then "left" else "right",
		wave = if wave == "sweep" then "sweep" else "overhead",
		pace = if pace == "neck" then "neck" else "folded",
		tempo = if k then math.clamp(k, 0.5, 1.5) else 1,
	}
end

-- pose(act, t, style?): the pose of `act` at time `t` (seconds, any clock): its joints (mirrored for style.side
-- "left"), whether it is down on the heels and how much further it lies. nil for no act or an unknown one.
function SceneActs.pose(act: any, t: number, style: Style?): Pose?
	if type(act) ~= "string" then
		return nil
	end
	local st: Style = style or {}
	local p = shape(act, t * (st.tempo or 1), st)
	if p and st.side == "left" then
		p.joints = SceneActs.mirror(p.joints)
	end
	return p
end

return SceneActs
