--!strict
-- ReplicatedStorage.Shared.Infection.InfectionRules
-- One bitten person's story from the bite to the cure, as a pure state machine (owner 2026-11-10:
-- "a person bit just ran away, there should be an ambulance come and a crowd gather sometimes,
-- sometimes the symptoms should show up a bit later, but it should always be that they have to go
-- to the hospital to get cured"). Time and the random source are injected; the server glue
-- (Server/Infection/InfectionService) feeds plain facts in and applies the plain effects that come out.
--
--   bitten ----(collapseAfterSecs)---------------------------------------------> down
--   incubating --(incubateSecs)--> symptomatic --(symptomSecs)--> walkin --(at the door)--> admitted
--                                        |                           '--(too slow)--> down
--                                        '--(no route, too far, or the dice)--------> down
--   down --(dispatchDelaySecs: the call)--> scene --(an ambulance is assigned)--> enroute
--     --(it arrives)--> approach (the crew walks over) --> assess (the crew kneels beside them) --> loading (onto
--     the stretcher: effect "stretcher") --> retrieve (the crew wheels the stretcher to the ambulance) --> transit
--     (out of sight, driven in) --> admitted
--   scene | enroute --(no ambulance within ambulanceTimeoutSecs)--> transit (taken in anyway; the
--     clock starts again when an ambulance is assigned, so nobody is given up on while theirs is
--     on its way)
--   admitted --(a bed)--> treated --(hospital.treatSecs)--> released (cured)
-- THE STORY BUDGET (owner D55, 2026-12-18: "make them only a 4.4 min sequence, before cure and release"). With
-- params.story (Config/Tunables infection.story; nil keeps the clocks above) the whole story from the bite to the
-- release at the hospital's front door takes story.total (264 s), and every branch of the dice lands within
-- 250-280 s:
--   admitted --(a bed)--> treated --(the cure, see below)--> recovering (sitting up in the bed, story.recover)
--     --> discharging (the walk to the front door, story.discharge) --> released
--   The treatment stretches: the cure falls at bittenAt + total - recover - discharge, or wheelMax + treatMin after
--   the bed was given when that is later. The street is held to it by two marks: the ambulance must be with the
--   patient by bittenAt + arriveBy (else they are taken in out of sight, "abandon"), the patient through the doors by
--   bittenAt + admitBy (the transit ends then whatever the ambulance does; a walk in is only set off when it can be
--   in by then less WALK_SPARE, and its clock ends there); the crew's walk to the patient is cut to what the
--   budget leaves (crewCap). A held person treating themselves is cured at bittenAt + total (treatMin at least).
-- A PERSON A PLAYER HOLDS (owner D55: "a growing hazy delerious thing happen to you as the player, that forces you to
-- sit down, and disables you, before you go to the hospital"): with params.deliriumSecs, the tell starts a haze
-- that grows for deliriumSecs (peakAt); at its peak, if they have not walked into the hospital, the body is forced to
-- sit down (effects "ward", then the collapse: the server takes the body from the player's controls) and from then on
-- it is a patient like any other, carried through the ambulance and the hospital, its player along for the ride;
-- control comes back at the release ("unward"). `warded` marks it: a warded patient is never stood up for its
-- player. Infection/Delirium turns the case into the haze the player's screen shows.
-- Nobody sits down in the road: a collapse that falls due while the person is on asphalt (the fact
-- `onRoad`) waits until they are off it, roadHoldSecs at most. They are running or walking, so it
-- is a moment; a patient in the road was parked on by their own ambulance.
--
-- THE ONLY CURE IS THE HOSPITAL: `infected` is cleared in one place, the step from treated to
-- released. Nothing else clears it: not time, not the rodent's death (the old brief v2 §8 rule, cured
-- instantly if bitten within infection.recentBiteSecs, is off: that tunable now defaults to 0).
-- A person a player is holding is never frozen, hidden or moved: they incubate, get the tell, and are
-- treated by standing in the hospital for hospital.treatSecs (leaving early starts it over). They are
-- told what is happening and what to do (the "toast" effects), and told again every remindSecs for
-- as long as they are infected and not being treated (one toast is easily missed); `status` is the
-- same thing for a line that stays on screen.
-- A player can only ever be handed a body that is on its feet (`possessable`), but if one ends up
-- holding a patient all the same (a hand-over that raced the collapse), the case does not carry on
-- over their head: `standUp` puts the person back on their feet, still infected, the effect
-- "standDown" tells the server to send the ambulance, the crew and the crowd away, and from then on
-- it is a held person's case. The server uses the same `standUp` for a body that left the world for
-- a while. Either way the hospital is still the only cure.
-- Nothing a client can read shows an incubating case: `tell` is nil until the symptoms show.
-- Interface: STATES; defaults() -> Params (Config/Tunables); newCase(id, now, inputs, rand, params)
--   -> (Case, { Effect }); advance(case, now, inputs, rand, params) -> { Effect };
--   rebite(case, now, controller?) -> { Effect }; standUp(case, now); pickUp(case, now, params) -> { Effect } (D30: a
--   doctor's ambulance beside the patient); tell(case) -> string?; crewCap(case, now, params) -> seconds (D55);
--   storyEnd(case, params) -> number? (when the story is due to end); WALK_SPARE;
--   status(case) -> string? ("infected" | "symptoms" | "treating"); isInfected(case); biteable(case);
--   possessable(case); atScene(case); isPatient(case); closed(case); townPercent(infected, humans)
-- Pure. No side effects on require.

local Tunables = require("../Config/Tunables")

export type Range = { number } -- { low, high }

export type Params = {
	immediateChance: number,
	collapseAfterSecs: Range,
	incubateSecs: Range,
	symptomSecs: Range,
	walkInChance: number,
	walkInSpeed: number, -- studs/s
	walkInMaxDist: number, -- studs
	dispatchDelaySecs: Range,
	assessSecs: Range,
	loadSecs: number,
	ambulanceTimeoutSecs: number,
	transitMaxSecs: number,
	groanSecs: Range,
	treatSecs: number,
	crewMaxSecs: number,
	remindSecs: number, -- a held person is told again this often
	roadHoldSecs: number?, -- a collapse due on asphalt waits this long at most for the kerb (nil: 0)
	story: Story?, -- D55: the one budget for the whole story (nil: the hospital's own treatment clock)
	deliriumSecs: Range?, -- D55: a held person's haze grows this long from the tell to the forced sit (nil: never)
}

-- D55 (Config/Tunables infection.story): see the header
export type Story = {
	total: number,
	phases: { [string]: number },
	arriveBy: number,
	admitBy: number,
	wheelMax: number,
	treatMin: number,
	latest: number, -- the release is never later than this after the bite (but for a bed given very late)
	unload: number?,
	triage: number?,
}

export type Case = {
	id: any,
	state: string,
	infected: boolean,
	bittenAt: number,
	since: number, -- when the current state was entered
	untilT: number, -- when the current timed state ends (math.huge when a fact ends it)
	immediate: boolean, -- the bite chose the collapse-at-once path
	selfTreat: boolean, -- a player-held person being treated by standing in the hospital
	arrival: string?, -- "walk" | "ambulance"
	deadline: number, -- the ambulance must have arrived by then
	crewSecs: number, -- the crew's walk from the ambulance to the patient (0 = no crew)
	nextGroan: number,
	nextRemind: number, -- when the player holding the body is next told what to do
	symptomsAt: number?, -- when the tell first showed
	controller: string, -- who held the body at the last step ("ai" | "player")
	falling: boolean, -- symptomatic, the dice have said "collapse": only waiting to be off the road
	peakAt: number?, -- D55: when a held person's haze peaks (the forced sit)
	warded: boolean, -- D55: forced to sit while a player held the body: the server has it until the release
	bedAt: number?, -- D55: when the bed was given
	hazeAt: number?, -- D55: the haze's level when a held person started treating themselves (Infection/Delirium)
}

export type Inputs = {
	controller: string, -- "ai" | "player"
	nearHospital: boolean?, -- on the hospital's grounds
	atEntrance: boolean?, -- at the door or inside
	routeLen: number?, -- studs of the walk-in route from here; nil = no route
	onRoad: boolean?, -- standing on asphalt (a collapse waits for the kerb)
	ambulance: string?, -- none | queued | assigned | arrived | returning | home
	crewSecs: number?, -- valid with ambulance == "arrived"
	hospital: string?, -- none | queued | bed | done
}

export type Effect = { kind: string, situation: string?, force: boolean?, key: string?, by: string? }

local InfectionRules = {}

InfectionRules.STATES = table.freeze({
	"bitten",
	"incubating",
	"symptomatic",
	"walkin",
	"down",
	"scene",
	"enroute",
	"approach",
	"assess",
	"loading",
	"retrieve",
	"transit",
	"admitted",
	"treated",
	"recovering",
	"discharging",
	"released",
})

-- s: a walk in is set off only when it can be through the doors this long before story.admitBy (its clock ends
-- there: a walk that overruns collapses with time left for the ambulance's fallback)
InfectionRules.WALK_SPARE = 20
-- s: the longest drive in with a doctor at the wheel (D30), whatever the story's marks
InfectionRules.DOCTOR_RIDE = 200
-- s: the shortest treatment in a bed, however late the bed was given (D55)
InfectionRules.TREAT_FLOOR = 20

local TELL: { [string]: string } = {
	symptomatic = "symptomatic",
	walkin = "symptomatic",
	down = "down",
	scene = "down",
	enroute = "down",
	approach = "down",
	assess = "down",
	-- on the stretcher (owner D46: "load the patient on a stretcher"): sitting up on it as in a bed, the stretcher
	-- drawn under them (Client/Render/MedicalView), wheeled to the ambulance by the crew
	loading = "stretcher",
	retrieve = "stretcher",
	transit = "transit",
	treated = "treated",
	recovering = "recovering", -- D55: cured, sitting up in the bed
}

local POSSESSABLE: { [string]: boolean } =
	{ bitten = true, incubating = true, symptomatic = true, walkin = true, released = true }
local BITEABLE: { [string]: boolean } = { incubating = true, symptomatic = true, walkin = true, released = true }
local AT_SCENE: { [string]: boolean } = {
	down = true,
	scene = true,
	enroute = true,
	approach = true,
	assess = true,
	loading = true,
	retrieve = true,
}
-- on the ground, carried, out of sight or in a bed: somebody else is doing something for them
local PATIENT: { [string]: boolean } = {
	down = true,
	scene = true,
	enroute = true,
	approach = true,
	assess = true,
	loading = true,
	retrieve = true,
	transit = true,
	admitted = true,
	treated = true,
	recovering = true,
}

function InfectionRules.defaults(): Params
	local g = Tunables.get
	return {
		immediateChance = g("infection.immediateChance"),
		collapseAfterSecs = g("infection.collapseAfterSecs"),
		incubateSecs = g("infection.incubateSecs"),
		symptomSecs = g("infection.symptomSecs"),
		walkInChance = g("infection.walkInChance"),
		walkInSpeed = g("infection.walkInSpeed"),
		walkInMaxDist = g("infection.walkInMaxDist"),
		dispatchDelaySecs = g("infection.dispatchDelaySecs"),
		assessSecs = g("infection.assessSecs"),
		loadSecs = g("infection.loadSecs"),
		ambulanceTimeoutSecs = g("infection.ambulanceTimeoutSecs"),
		transitMaxSecs = g("infection.transitMaxSecs"),
		groanSecs = g("infection.groanSecs"),
		treatSecs = g("hospital.treatSecs"),
		crewMaxSecs = 55, -- hospital_police_infection §7.5: walkTime = clamp(len / 3.45, 3, 55)
		remindSecs = g("infection.remindSecs"),
		roadHoldSecs = g("infection.roadHoldSecs"),
		story = g("infection.story"),
		deliriumSecs = g("infection.deliriumSecs"),
	}
end

local function range(rand: () -> number, r: Range): number
	return r[1] + (r[2] - r[1]) * rand()
end

local function enter(case: Case, state: string, now: number, untilT: number?)
	case.state = state
	case.since = now
	case.untilT = untilT or math.huge
	case.falling = false
end

-- may a collapse that is due happen here and now? Not on asphalt, until roadHoldSecs have passed
local function offRoad(case: Case, now: number, inputs: Inputs, params: Params): boolean
	return inputs.onRoad ~= true or now >= case.untilT + (params.roadHoldSecs or 0)
end

-- a message for the player holding the body; the next reminder is counted from it
local function inform(case: Case, now: number, params: Params, effects: { Effect }, key: string)
	case.nextRemind = now + params.remindSecs
	table.insert(effects, { kind = "toast", key = key })
end

-- the latest mark `key` of the story (story.arriveBy, story.admitBy) as a time, or math.huge with no story
local function mark(case: Case, params: Params, key: string): number
	local story = params.story
	if story == nil then
		return math.huge
	end
	return case.bittenAt + ((story :: any)[key] :: number)
end

local function collapse(case: Case, now: number, rand: () -> number, params: Params, effects: { Effect })
	-- (past the mark the ambulance must be there by, the call is not waited for long: the fallback takes them in)
	local call = now + range(rand, params.dispatchDelaySecs)
	enter(case, "down", now, math.min(call, math.max(now + 6, mark(case, params, "arriveBy"))))
	case.nextGroan = now + range(rand, params.groanSecs)
	table.insert(effects, { kind = "collapse" })
end

-- newCase: the bite. The person is infected and runs; the dice pick the path. A person a player
-- holds, or one bitten on the hospital's own grounds, never collapses at once.
-- Draws: one for the path (AI away from the hospital only), one for its first timer.
function InfectionRules.newCase(
	id: any,
	now: number,
	inputs: Inputs,
	rand: () -> number,
	params: Params
): (Case, { Effect })
	local player = inputs.controller == "player"
	local immediate = not player and not inputs.nearHospital and rand() < params.immediateChance
	local case: Case = {
		id = id,
		state = "bitten",
		infected = true,
		bittenAt = now,
		since = now,
		untilT = math.huge,
		immediate = immediate,
		selfTreat = false,
		arrival = nil,
		deadline = math.huge,
		crewSecs = 0,
		nextGroan = math.huge,
		nextRemind = math.huge,
		symptomsAt = nil,
		controller = inputs.controller,
		falling = false,
		peakAt = nil,
		warded = false,
		bedAt = nil,
		hazeAt = nil,
	}
	if immediate then
		enter(case, "bitten", now, now + range(rand, params.collapseAfterSecs))
	else
		enter(case, "incubating", now, now + range(rand, params.incubateSecs))
	end
	local effects: { Effect } = {
		{ kind = "flee" },
		{ kind = "say", situation = "bitten", force = true },
	}
	if player then
		inform(case, now, params, effects, "bitten")
	end
	return case, effects
end

-- rebite: the rodent bites a person who is already infected and still on their feet: they run and
-- shout again; the case itself does not change (one infection, one cure). A player holding the body
-- is told it happened, and that the cure is still the hospital.
function InfectionRules.rebite(case: Case, _now: number, controller: string?): { Effect }
	if not InfectionRules.biteable(case) then
		return {}
	end
	local effects: { Effect } = { { kind = "flee" }, { kind = "say", situation = "bitten", force = true } }
	if (controller or case.controller) == "player" then
		table.insert(effects, { kind = "toast", key = "bittenAgain" })
	end
	return effects
end

-- standUp: whatever was being done for the patient is over (a player has the body, or the body was
-- out of the world for a while): they are on their feet, still infected, the symptoms showing. The
-- clock on what happens next starts when the AI has the person back (`advance` sets it); a player
-- has no clock, only the walk to the hospital (and, D55, the haze: it peaks again a full deliriumSecs on).
-- A forced sit is over too (`warded`: the caller gives the body back to its player).
function InfectionRules.standUp(case: Case, now: number)
	enter(case, "symptomatic", now)
	case.symptomsAt = case.symptomsAt or now
	case.selfTreat = false
	case.arrival = nil
	case.crewSecs = 0
	case.deadline = math.huge
	case.nextGroan = math.huge
	case.peakAt = nil
	case.warded = false
	case.bedAt = nil
	case.hazeAt = nil
end

local function showSymptoms(
	case: Case,
	now: number,
	player: boolean,
	rand: () -> number,
	params: Params,
	effects: { Effect }
)
	enter(case, "symptomatic", now, if player then math.huge else now + range(rand, params.symptomSecs))
	case.symptomsAt = case.symptomsAt or now
	table.insert(effects, { kind = "say", situation = "symptoms", force = true })
	if player then
		inform(case, now, params, effects, "symptoms")
	end
end

-- the haze of a held person with the symptoms, 0..1 (the share of the way from the tell to the peak)
local function hazeOf(case: Case, now: number): number
	local from, peak = case.symptomsAt, case.peakAt
	if from == nil or peak == nil then
		return 0
	end
	if peak <= from then
		return 1
	end
	local x = math.clamp((now - from) / (peak - from), 0, 1)
	return x * x * (3 - 2 * x) -- (eased as Infection/Delirium.level eases it)
end

local function selfTreat(case: Case, now: number, params: Params, effects: { Effect })
	local story = params.story
	-- D55: the cure falls at the end of the story (treatMin at least)
	local untilT = if story then math.max(now + story.treatMin, case.bittenAt + story.total) else now + params.treatSecs
	case.hazeAt = if case.state == "symptomatic" then hazeOf(case, now) else 0
	enter(case, "treated", now, untilT)
	case.selfTreat = true
	case.arrival = "walk"
	table.insert(effects, { kind = "toast", key = "treating" })
end

-- crewCap: the longest walk (s) the crew may take to the patient now, each way (D55: what the story's budget leaves
-- before story.admitBy, after the assessment, the lift onto the stretcher and a short ride; crewMaxSecs without one)
InfectionRules.RIDE_MIN = 20 -- s: the shortest ride in that sum
function InfectionRules.crewCap(case: Case, now: number, params: Params): number
	local cap = params.crewMaxSecs
	if params.story == nil then
		return cap
	end
	local left = mark(case, params, "admitBy") - now - params.assessSecs[2] - params.loadSecs - InfectionRules.RIDE_MIN
	return math.clamp(left / 2, 0, cap)
end

-- storyEnd: when the story is due to end (the release at the door), nil without a budget
function InfectionRules.storyEnd(case: Case, params: Params): number?
	local story = params.story
	return if story then case.bittenAt + story.total else nil
end

-- the transit: in by the ambulance's return, transitMaxSecs, or story.admitBy, whichever comes first
local function intoTransit(case: Case, now: number, params: Params)
	enter(case, "transit", now, math.min(now + params.transitMaxSecs, math.max(now, mark(case, params, "admitBy"))))
end

-- the ambulance's deadline from now: its full time, or the story's arriveBy mark
local function ambulanceDeadline(case: Case, now: number, params: Params): number
	return math.min(now + params.ambulanceTimeoutSecs, mark(case, params, "arriveBy"))
end

-- One transition at most; returns true when the state changed (advance loops on it).
local function stepOnce(
	case: Case,
	now: number,
	inputs: Inputs,
	rand: () -> number,
	params: Params,
	effects: { Effect }
): boolean
	-- (the self-treat test reads case.state, not the local: tested on the local, the type checker
	-- takes `state` for "treated" in everything below)
	local selfTreating = case.state == "treated" and case.selfTreat == true
	local state = case.state
	-- (a warded patient is the server's until the release, whoever holds the body: D55)
	local player = inputs.controller == "player" and not case.warded
	if player and PATIENT[state] and not selfTreating then
		if not case.infected then
			-- (cured already, sitting up in the bed: nothing left to do for them but let them go)
			enter(case, "released", now)
			table.insert(effects, { kind = "release" })
			return true
		end
		-- a player is holding a patient (see the header): back on their feet, and told what to do
		InfectionRules.standUp(case, now)
		table.insert(effects, { kind = "standDown" })
		inform(case, now, params, effects, "symptoms")
		return true
	end
	if state == "bitten" then
		if player then
			-- taken over before the collapse: a held person never collapses, so they incubate instead
			case.immediate = false
			enter(case, "incubating", now, case.bittenAt + range(rand, params.incubateSecs))
			inform(case, now, params, effects, "bitten")
			return true
		elseif now >= case.untilT and offRoad(case, now, inputs, params) then
			collapse(case, now, rand, params, effects)
			return true
		end
	elseif state == "incubating" then
		if player and inputs.atEntrance then
			selfTreat(case, now, params, effects)
			return true
		elseif now >= case.untilT then
			showSymptoms(case, now, player, rand, params, effects)
			return true
		end
	elseif state == "symptomatic" then
		if player then
			case.falling = false
			if inputs.atEntrance then
				selfTreat(case, now, params, effects)
				return true
			end
			local delirium = params.deliriumSecs
			if delirium == nil then
				case.untilT = math.huge
			else
				-- D55: the haze grows to its peak, and then the body is made to sit down
				if case.peakAt == nil then
					case.peakAt = now + range(rand, delirium)
				end
				local peak = case.peakAt :: number
				case.untilT = peak
				if now >= peak and offRoad(case, now, inputs, params) then
					case.warded = true
					table.insert(effects, { kind = "ward" })
					collapse(case, now, rand, params, effects)
					table.insert(effects, { kind = "toast", key = "faint" })
					return true
				end
			end
		else
			if case.untilT == math.huge then
				case.untilT = now + range(rand, params.symptomSecs) -- handed back to the AI
			end
			if now >= case.untilT then
				if not case.falling then
					local len = inputs.routeLen
					local walk = len ~= nil
						and (
							inputs.nearHospital == true
							or (len <= params.walkInMaxDist and rand() < params.walkInChance)
						)
					if walk and len then
						local secs = math.min(len, params.walkInMaxDist) / math.max(0.1, params.walkInSpeed)
						local due = now + secs * 1.35 + 20
						-- D55: only a walk that can be in well before story.admitBy (its clock ends there)
						local latest = mark(case, params, "admitBy") - InfectionRules.WALK_SPARE
						if now + secs * 1.1 <= latest then
							enter(case, "walkin", now, math.min(due, latest))
							table.insert(effects, { kind = "walkIn" })
							table.insert(effects, { kind = "say", situation = "symptoms" })
							return true
						end
					end
					case.falling = true -- the dice are thrown once; the fall itself may wait for the kerb
				end
				if offRoad(case, now, inputs, params) then
					collapse(case, now, rand, params, effects)
					return true
				end
			end
		end
	elseif state == "walkin" then
		if player then
			enter(case, "symptomatic", now)
			table.insert(effects, { kind = "resume" })
			inform(case, now, params, effects, "symptoms")
			return true
		elseif inputs.atEntrance then
			enter(case, "admitted", now)
			case.arrival = "walk"
			table.insert(effects, { kind = "arrive", by = "walk" })
			return true
		elseif now >= case.untilT and offRoad(case, now, inputs, params) then
			collapse(case, now, rand, params, effects)
			return true
		end
	elseif state == "down" then
		if now >= case.untilT then
			enter(case, "scene", now)
			case.deadline = ambulanceDeadline(case, now, params)
			table.insert(effects, { kind = "call" })
			return true
		end
	elseif state == "scene" or state == "enroute" then
		if inputs.ambulance == "arrived" then
			local cap = InfectionRules.crewCap(case, now, params)
			local walk = math.max(0, inputs.crewSecs or 0)
			-- (a walk longer than the budget leaves: the crew stays aboard and the patient is loaded where they lie)
			case.crewSecs = if params.story ~= nil and walk > cap + 0.01 then 0 else math.min(walk, cap)
			if case.crewSecs > 0 then
				enter(case, "approach", now, now + case.crewSecs)
				table.insert(effects, { kind = "crewOut" })
			else
				enter(case, "assess", now, now + range(rand, params.assessSecs))
			end
			return true
		elseif now >= case.deadline then
			-- no ambulance came in time: nobody is left on the pavement, the patient is taken in anyway
			intoTransit(case, now, params)
			table.insert(effects, { kind = "abandon" })
			return true
		elseif state == "scene" and inputs.ambulance == "assigned" then
			enter(case, "enroute", now)
			-- an ambulance is on its way: it gets its own full time to arrive (never past the story's mark)
			case.deadline = ambulanceDeadline(case, now, params)
			return true
		end
	elseif state == "approach" then
		if now >= case.untilT then
			enter(case, "assess", now, now + range(rand, params.assessSecs))
			table.insert(effects, { kind = "say", situation = "crew", force = true })
			return true
		end
	elseif state == "assess" then
		if now >= case.untilT then
			enter(case, "loading", now, now + params.loadSecs)
			table.insert(effects, { kind = "stretcher" }) -- (the crew stands and lifts them onto it)
			return true
		end
	elseif state == "loading" then
		if now >= case.untilT then
			if case.crewSecs > 0 then
				enter(case, "retrieve", now, now + case.crewSecs)
				table.insert(effects, { kind = "carry" })
			else
				intoTransit(case, now, params)
				table.insert(effects, { kind = "load" })
			end
			return true
		end
	elseif state == "retrieve" then
		if now >= case.untilT then
			intoTransit(case, now, params)
			table.insert(effects, { kind = "load" })
			return true
		end
	elseif state == "transit" then
		local amb = inputs.ambulance
		if amb == "home" or amb == "none" or amb == nil or now >= case.untilT then
			enter(case, "admitted", now)
			case.arrival = "ambulance"
			table.insert(effects, { kind = "arrive", by = "ambulance" })
			return true
		end
	elseif state == "admitted" then
		if inputs.hospital == "bed" or inputs.hospital == "done" then
			local story = params.story
			-- D55: the treatment stretches to the story's end (the cure recover + discharge before it), and is never
			-- shorter than treatMin after the wheel-in or the walk to the bed; a bed given late (a full hospital) cuts
			-- the treatment so the release is still by story.latest, never below TREAT_FLOOR
			local cure = math.huge
			if story then
				local tail = story.phases.recover + story.phases.discharge
				local treat = math.clamp(
					case.bittenAt + story.latest - tail - story.wheelMax - now,
					InfectionRules.TREAT_FLOOR,
					story.treatMin
				)
				cure = math.max(now + story.wheelMax + treat, case.bittenAt + story.total - tail)
			end
			enter(case, "treated", now, cure)
			case.bedAt = now
			table.insert(effects, { kind = "bed" })
			return true
		end
	elseif state == "treated" then
		if case.selfTreat then
			if not player then
				-- the player let go mid-treatment: the person finishes the walk in as an AI patient
				case.selfTreat = false
				enter(case, "symptomatic", now, now)
				return true
			elseif not inputs.atEntrance then
				case.selfTreat = false
				enter(case, "symptomatic", now)
				-- (the haze takes up again from where the treatment left it: D55)
				if params.deliriumSecs then
					case.symptomsAt = now
					case.peakAt = now + range(rand, params.deliriumSecs)
				end
				inform(case, now, params, effects, "leftEarly")
				return true
			elseif now >= case.untilT then
				case.infected = false -- the cure (1 of 2: a held person, treated in the hospital)
				enter(case, "released", now)
				table.insert(effects, { kind = "cure" })
				table.insert(effects, { kind = "toast", key = "cured" })
				return true
			end
		elseif params.story ~= nil then
			if now >= case.untilT and (inputs.hospital == "bed" or inputs.hospital == "done") then
				case.infected = false -- the cure (2 of 2: a patient, treated in a bed)
				enter(case, "recovering", now, now + (params.story :: Story).phases.recover)
				table.insert(effects, { kind = "cure" })
				table.insert(effects, { kind = "say", situation = "recovering" })
				return true
			end
		elseif inputs.hospital == "done" then
			case.infected = false -- the cure (2 of 2: a patient, treated in a bed)
			enter(case, "released", now)
			table.insert(effects, { kind = "cure" })
			table.insert(effects, { kind = "discharge" })
			table.insert(effects, { kind = "say", situation = "cured" })
			return true
		end
	elseif state == "recovering" then
		if now >= case.untilT then
			-- D55: up out of the bed and walked to the front door
			enter(case, "discharging", now, now + (if params.story then params.story.phases.discharge else 0))
			table.insert(effects, { kind = "discharge" })
			return true
		end
	elseif state == "discharging" then
		if now >= case.untilT then
			enter(case, "released", now)
			table.insert(effects, { kind = "release" })
			table.insert(effects, { kind = "say", situation = "cured" })
			return true
		end
	end
	return false
end

-- advance: bring the case up to `now` given the facts. Returns the effects, in order.
function InfectionRules.advance(case: Case, now: number, inputs: Inputs, rand: () -> number, params: Params): { Effect }
	local effects: { Effect } = {}
	if inputs.controller ~= case.controller then
		-- a player who takes an infected body is told so, and what to do about it
		if inputs.controller == "player" then
			if case.state == "symptomatic" then
				inform(case, now, params, effects, "symptoms")
			elseif case.state == "incubating" then
				inform(case, now, params, effects, "infected")
			end
		end
		case.controller = inputs.controller
	end
	for _ = 1, 8 do
		if not stepOnce(case, now, inputs, rand, params, effects) then
			break
		end
	end
	-- D55: the story is over for a patient whose player was along for the ride: their controls come back
	if case.state == "released" and case.warded then
		case.warded = false
		table.insert(effects, { kind = "unward" })
	end
	-- a held person who is infected and not being treated is told again every remindSecs: one toast
	-- is easily missed, and nothing else on screen says where to go
	if
		inputs.controller == "player"
		and case.infected
		and (case.state == "incubating" or case.state == "symptomatic")
		and now >= case.nextRemind
	then
		inform(case, now, params, effects, if case.state == "symptomatic" then "symptoms" else "infected")
	end
	-- the patient on the ground groans now and then (humans_actors §7.2)
	if AT_SCENE[case.state] and now >= case.nextGroan then
		case.nextGroan = now + range(rand, params.groanSecs)
		table.insert(effects, { kind = "say", situation = "patient" })
	end
	return effects
end

-- pickUp: a doctor's ambulance (owner D30, Server/Hospital/DoctorService) is beside a patient waiting for one: they
-- are aboard at once (no crew walks over), and the trip in is the ambulance's transit as for any other: admitted when it
-- is home (the doctor stops at the hospital doors) or after transitMaxSecs. Nothing for any other state.
function InfectionRules.pickUp(case: Case, now: number, params: Params): { Effect }
	if case.state ~= "scene" and case.state ~= "enroute" then
		return {}
	end
	-- (a doctor's own drive in: never cut short by the story's marks, D55, so a doctor who leaves a patient aboard
	-- is still warned and demoted for it, D30)
	enter(case, "transit", now, now + math.max(params.transitMaxSecs, InfectionRules.DOCTOR_RIDE))
	return { { kind = "load" } }
end

-- tell: what a client may see of the case (the Med attribute). nil while nothing shows.
function InfectionRules.tell(case: Case): string?
	if case.state == "treated" and case.selfTreat then
		return "symptomatic" -- a held person keeps their own pose; the red eyes stay until the cure
	elseif case.state == "admitted" then
		-- waiting for a bed: an ambulance patient is still out of sight, a walk-in stands in reception
		return if case.arrival == "ambulance" then "transit" else "symptomatic"
	end
	return TELL[case.state]
end

-- status: the line that stays on the screen of the player holding this body ("infected": bitten,
-- nothing showing yet; "symptoms"; "treating": standing in the hospital; D55, made to sit down: "fainted" until the
-- bed, "inBed", "recovering" once cured until the door); nil when there is nothing to say.
function InfectionRules.status(case: Case): string?
	if case.warded then
		-- D55: forced to sit, then carried in: what is happening to them
		if case.state == "treated" then
			return "inBed"
		elseif case.state == "recovering" or case.state == "discharging" then
			return "recovering"
		elseif case.state ~= "released" then
			return "fainted"
		end
	end
	if not case.infected then
		return nil
	elseif case.state == "treated" and case.selfTreat then
		return "treating"
	elseif case.state == "symptomatic" or case.state == "walkin" then
		return "symptoms"
	elseif case.state == "bitten" or case.state == "incubating" then
		return "infected"
	end
	return nil
end

function InfectionRules.isInfected(case: Case): boolean
	return case.infected
end

-- biteable: may the rodent bite this person again? Not while they are down, hidden or in a bed.
function InfectionRules.biteable(case: Case): boolean
	return BITEABLE[case.state] == true and not case.selfTreat
end

-- possessable: may a player take this body? Never one that is down, hidden, carried or in a bed.
function InfectionRules.possessable(case: Case): boolean
	return POSSESSABLE[case.state] == true or (case.state == "treated" and case.selfTreat)
end

-- atScene: on the ground at a scene (traffic's emergency classes do not stop for them).
function InfectionRules.atScene(case: Case): boolean
	return AT_SCENE[case.state] == true
end

-- isPatient: on the ground, carried, out of sight or in a bed (not a held person treating themselves).
function InfectionRules.isPatient(case: Case): boolean
	return PATIENT[case.state] == true and not (case.state == "treated" and case.selfTreat)
end

function InfectionRules.closed(case: Case): boolean
	return case.state == "released"
end

-- townPercent: infected humans over all humans, in percent.
function InfectionRules.townPercent(infected: number, humans: number): number
	if humans <= 0 then
		return 0
	end
	return 100 * infected / humans
end

return InfectionRules
