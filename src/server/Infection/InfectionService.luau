--!strict
-- ServerScriptService.Server.Infection.InfectionService
-- The bite-to-hospital sequence on the live town (owner 2026-11-10: "a person bit just ran away,
-- there should be an ambulance come and a crowd gather sometimes, sometimes the symptoms should show
-- up a bit later, but it should always be that they have to go to the hospital to get cured"), and
-- the worried things townspeople say. This is the glue: every decision is made by a pure, Lune-tested
-- module and applied here to the kinematic town.
--   Infection/InfectionRules  one case's state machine (facts in, effects out)
--   Infection/MedicalRoute    the ambulance's stop and road trip; the walk-in tail
--   Infection/Bystanders      who gathers and where they stand
--   Infection/HospitalLayout  the door, the intake, the beds
--   World/FootPath            the way on foot round the buildings, off the pavements
--   Hospital/HospitalService  beds, the queue, the treatment timer
--   Speech/SpeechRules        which line, and whether the person speaks at all
-- What it does to the town: orders to brains through `brain:onEvent({ type = "medical", ... })`
-- (Brains/Directive: down, hidden, route, hold), positions of hidden or carried people written on the
-- TownAI actors (kinematic: the runtime's BulkMoveTo shows them), a responder dispatched on a road
-- route and held on scene until the patient is aboard (Traffic/TrafficService; the responders are
-- fleet vehicles, so they reach the clients in the same pose stream as every other car), and three
-- replicated attributes per body, written only when they change:
--   Med    nil | "symptomatic" | "down" | "stretcher" | "carried" | "transit" | "treated"  (Client/Render/
--          MedicalView draws it; nothing is written while a case incubates, so a client cannot read
--          who is infected)
--   Say, SayAt   the line and its server time (Client/UI/SpeechBubbles draws the bubble)
-- A body a player holds is never ordered about, moved or hidden (an order given a moment before the
-- hand-over is taken back); its player is told what is happening and what to do through `notify`,
-- and `statusOf` is the same for a line that stays on screen. News about a victim goes to the player
-- who bit them (`by`, `driverOf`), not to whoever plays the rodent later.
-- Killing the rodent cures nobody (no call exists for it).
-- EVERYBODY RUNS, AND NOBODY THROUGH A WALL. A bitten townsperson on a lane runs along it (the brain).
-- Anyone with no lane under their feet (staff, officers, a bystander in a crowd) gets a short run
-- from `runWay`: indoors it stays inside the building, outdoors it is a clear line or goes round. The
-- bowling alley is a building with lanes, machines and counters inside: its employees run along the alley's own
-- ways (`alleyRun`: Shared/Attractions/AlleyWalk, the routes and their loops), and every walk in or out of it goes
-- by its main doors and those ways (the hospital's pattern: its lanes inside, `layout.outside` in front).
-- Staff bitten far from their round (a paramedic at a scene) are not handed back to a brain that
-- walks home in a straight line: they are walked back by a real way (`wayBack`). People standing
-- round a patient run when the rodent comes near, and nobody gathers round it. A cyclist or
-- motorcyclist is never a patient (the body cannot be posed): they shout and ride off.
-- The ambulance stops short of a patient who is in the road (`tripTo`) and stays a moment after its
-- patient is aboard (LOAD_LINGER) before it turns for home.
-- THE SCENE AND THE HOSPITAL (owner D46: "improve ambulence and hospital scenes"). The crew member steps out on the
-- patient's side, walks over and kneels beside them (their Task "kneel"); for the loading they stand, go round to the
-- head end and the patient is on the stretcher (Med "stretcher": Client/Render/MedicalView draws it under them), which
-- the crew member wheels to the ambulance, HEAD studs behind. At the hospital a patient brought by the computer's
-- ambulance, once their bed is free, is wheeled in by that crew member from behind the ambulance in its bay: in at the
-- doors, a stop at the triage desk, along the lanes to the bed (Hospital/HospitalScene). The treatment starts when
-- they are in the bed (Hospital/HospitalService.settle; a walk-in's too, when they reach it, or when their walk's clock
-- runs out). A nurse from the ward rounds comes to the bedside (just in from its foot, off the round's stop there:
-- HospitalScene.nurseSpot) and stays for the treatment (says a line or two); at the cure the body gets CuredAt (the
-- server time: MedicalView's brief glow) and the nurse goes back to the round.
--
-- NOBODY GETS STUCK. Every wait in a case ends on a clock (InfectionRules), and here:
--   * Walking is never the only way. A walk in follows the pavements (the sidewalk graph) and, where
--     they do not reach, goes across the open ground round the buildings (World/FootPath); with no
--     way at all the person collapses and an ambulance comes. The crew walks round buildings the same
--     way; when it cannot reach the patient (too far from any road, across the river) the patient is
--     taken in out of sight. The walk home is the same again, and a walk that overruns ends at home.
--   * An ambulance belongs to a record only for its own trip. A patient whose ambulance is called
--     off goes back to the head of the queue; one nobody comes for is taken in after the timeout.
--   * A player who ends up holding a patient gets the person back on their feet (the rules' standUp);
--     the ambulance, the crew, the crowd and the bed are let go (`standDown`).
--   * A body that leaves the world (no actor, no brain) keeps its case: everything round it is let
--     go, the case waits, and when the body is back the person is on their feet with the symptoms.
--   * A fault while stepping one case is that case's alone: it is stood down, put back on its feet
--     and tried again later; the other cases, the queue and the hospital carry on. `shutdown` lets
--     every body go (the boot loop calls it if it has to switch the service off).
-- In every one of these the person stays infected: the hospital is the only cure.
-- Step-driven: requiring this module starts nothing; Boot/Game calls step(dt) from its own loop.
-- Interface: new(opts) -> Service; :bite(victimId, biterId?, by?) -> boolean (a new infection began);
--   :onSpotted(observerId, threatId); :step(dt); :isInfected(id); :biteable(id); :engaged(id); :stateOf(id) ->
--   string?; :statusOf(id) -> string? (for the player holding `id`); :townPercent(); :trafficFlags(id)
--   -> boolean; :cases() -> { [id]: Case }; :feared() -> { actor } (the squirrels people are afraid of now:
--   the rodent and infected squirrels, not those hidden down a drain); :walkRoute(x, z) -> ({ {x, z} }?, length);
--   :sidewalkRoute(x, z) -> ({ {x, z} }?, length) (the pavements only); :shutdown(); :stats();
--   :doctorCase(id) -> { state, x, z, aboard }?; :doctorLoad(id) -> boolean; :doctorUnload(id) -> boolean;
--   :doctorRelease(id) (D30, below); TOASTS; TICK; SINK; DOCTOR_MAX
-- THE DOCTORS (owner D30). With opts.doctorCall, a patient queued for an ambulance is first offered to a doctor (Server/
-- Hospital/DoctorService: true when a doctor took the call). The call is then the doctor's (amb "doctor"): no computer
-- ambulance and no crew go, and the patient waits on the ground (the case counts it as an ambulance on its way: the
-- deadline is held while the doctor has it). doctorLoad: the doctor's ambulance is beside them: aboard at once
-- (InfectionRules.pickUp: out of sight, as any loaded patient). doctorUnload: at the hospital's doors: taken in, then
-- the beds, the treatment and the cure exactly as for the computer's ambulances. doctorRelease: the doctor let the call
-- go (demoted, too slow, gone): a patient still waiting goes back to the head of the queue for the computer's
-- ambulances and is never offered to a doctor again; one aboard is taken in out of sight. Whatever the doctor service
-- does, a call is never a doctor's for more than DOCTOR_MAX seconds: then it is released here.
-- D55 (owner 2026-12-18): THE BYSTANDER, THE ACTS, THE HAZE AND THE 4.4-MINUTE STORY.
--   * When a person goes down, the nearest townsperson who can come (Infection/BystanderHelper.choose: out on the street,
--     computer-run, free, within infection.helperRadius, with a way over) hurries over and stays: kneels and checks on
--     them, phones for help, comforts them or paces, waves the ambulance in, steps back for the crew and, once the
--     patient is wheeled away, is let go back to their day. One per patient, nobody when nobody is near; never one of
--     the crowd (Infection/Bystanders picks from the rest).
--   * Every scene has a plan (Infection/SceneActs.plan, by a seed of the case; never the plan of the scene before): the
--     victim's acts on the ground, the helper's loop, the nurse's and the doctor's jobs. What a body is doing goes out
--     as its Act attribute (and ActStyle); Client/Animation/AnimationDriver poses it. The patient's Drip and Compress
--     attributes put the drip stand and the cold cloth by them (Client/Render/MedicalView).
--   * The hospital: the ambulance's arrival at the bay (a stop behind it, the crew on the radio), the wheel-in with a
--     longer stop at triage, the bed, the nurse at the bedside through the plan's jobs (the pulse, the drip, the cold
--     compress, notes), the doctor's visit (stethoscope, notes, a word), the cure, the patient sitting up (Med
--     "recovering") and the walk out to the front door with the nurse, where the story ends (the release).
--   * The clocks are Infection/InfectionRules' story budget (Config/Tunables infection.story): bite to release 264 s.
--   * A player holding the bitten body: the haze (Infection/Delirium, written on the body as HazeFrom, HazeTo, HazeT0,
--     HazeT1, HazePhase) grows from the tell; at its peak the rules force the sit ("ward"): opts.ward takes the body
--     from the player's controls into the server's hands (Boot/Game: the runtime moves it as the computer's, the player
--     still holds it and its camera follows it; their inputs move nothing) and the case goes on as any patient's. At the
--     release opts.ward gives it back ("unward"). A player who leaves meanwhile leaves the body a patient as any other.
-- Ids are TownAI actor ids. Positions in studs.

local Import = require("../Import")
local InfectionRules =
	Import.shared("Infection/InfectionRules") :: typeof(require("../../shared/Infection/InfectionRules"))
local MedicalRoute = Import.shared("Infection/MedicalRoute") :: typeof(require("../../shared/Infection/MedicalRoute"))
local Bystanders = Import.shared("Infection/Bystanders") :: typeof(require("../../shared/Infection/Bystanders"))
local HospitalLayout =
	Import.shared("Infection/HospitalLayout") :: typeof(require("../../shared/Infection/HospitalLayout"))
local SpeechRules = Import.shared("Speech/SpeechRules") :: typeof(require("../../shared/Speech/SpeechRules"))
local Tunables = Import.shared("Config/Tunables") :: typeof(require("../../shared/Config/Tunables"))
local Colliders = Import.shared("World/Colliders") :: typeof(require("../../shared/World/Colliders"))
local FootPath = Import.shared("World/FootPath") :: typeof(require("../../shared/World/FootPath"))
local WalkWay = Import.shared("World/WalkWay") :: typeof(require("../../shared/World/WalkWay"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local AlleyLayout = Import.shared("Attractions/AlleyLayout") :: typeof(require("../../shared/Attractions/AlleyLayout"))
local AlleyStaff = Import.shared("Attractions/AlleyStaff") :: typeof(require("../../shared/Attractions/AlleyStaff"))
local AlleyWalk = Import.shared("Attractions/AlleyWalk") :: typeof(require("../../shared/Attractions/AlleyWalk"))
local HospitalScene = Import.shared("Hospital/HospitalScene") :: typeof(require("../../shared/Hospital/HospitalScene"))
local BystanderHelper =
	Import.shared("Infection/BystanderHelper") :: typeof(require("../../shared/Infection/BystanderHelper"))
local SceneActs = Import.shared("Infection/SceneActs") :: typeof(require("../../shared/Infection/SceneActs"))
local Delirium = Import.shared("Infection/Delirium") :: typeof(require("../../shared/Infection/Delirium"))
local HospitalService = require("../Hospital/HospitalService")
local Nav = require("../Actors/Nav")
local TownAI = require("../AI/TownAI")

export type Opts = {
	world: any, -- AI/TownAI.World
	traffic: any, -- Traffic/TrafficService
	data: any, -- Shared/Data (the hospital layout and the building boxes)
	rand: (() -> number)?, -- uniform [0, 1); default math.random
	params: any?, -- Infection/InfectionRules.Params override (tests)
	controllerOf: ((id: number) -> string)?, -- "ai" | "player"; default: world.possessed
	setAttr: ((id: number, name: string, value: any) -> ())?, -- replicate an attribute on the body
	setPossessable: ((id: number, possessable: boolean) -> ())?,
	-- the body is away on the sky lift (riding, or seated at the Lookout: its Ride attribute): its case waits
	busy: ((id: number) -> boolean)?,
	notify: ((id: number, payload: { [string]: any }) -> ())?, -- a message for the player holding `id`
	driverOf: ((id: number) -> any?)?, -- who plays body `id` now (any value naming the player; nil: the AI)
	serverTime: (() -> number)?, -- the clock clients share (workspace:GetServerTimeNow)
	onFault: ((where: string, err: any) -> ())?, -- a part of a step failed (it was contained)
	-- D30: a patient queued for an ambulance, offered to a doctor first (true: a doctor took the call); nil: no doctors
	doctorCall: ((id: number, x: number, z: number) -> boolean)?,
	-- the town's one Speech/SpeechRules state (Boot/Game: shared with the drains, the rafters and the overhead watch);
	-- default its own
	speech: any?,
	-- D55: take a player-held body from its player's controls into the server's hands (on), or give it back (off):
	-- true when it was done. nil: no forced sit (a held person never goes down, as before)
	ward: ((id: number, on: boolean) -> boolean)?,
}

type Record = {
	id: number,
	case: any, -- InfectionRules.Case
	inputs: any, -- InfectionRules.Inputs (reused)
	biter: number?,
	by: any?, -- who was playing the biter at the bite (driverOf's value); nil: nobody in particular
	home: { number }, -- where the person was bitten (a townsperson walks back there when cured)
	amb: string, -- none | queued | assigned | returning | doctor (D30: a doctor's call)
	aboard: boolean, -- D30: the patient is in the doctor's ambulance
	doctorUntil: number?, -- D30: the call is released from the doctor at this time whatever happens
	noDoctor: boolean, -- D30: a doctor let this call go: the computer's ambulances only from now on
	vehicle: any?, -- the responder on this patient's call (only while the trip is this record's)
	lingerUntil: number?, -- the patient is aboard: the ambulance pulls away at this time
	trip: any?, -- that trip's route: a vehicle on any other route is no longer this record's
	virtual: boolean, -- the stop is the ambulance's own parking spot: nothing drives
	stage: any?, -- MedicalRoute.Stage
	stop: { number }?, -- where the ambulance stops on the road (the stage, or short of it)
	crew: number?, -- the crew member out for this patient (aboard from the dispatch on)
	crewPlanned: boolean, -- the crew's walk has been worked out for this arrival
	crewSecs: number, -- seconds of that walk (0: the crew stays aboard)
	crewPath: { { number } }?, -- its waypoints, the patient last
	crewFrom: { number }?, -- where it starts (the stop on the road)
	crewLen: number, -- studs
	route: { { number } }?, -- the walk-in route chosen at the symptomatic step
	routeLen: number?,
	toBed: boolean, -- a walk-in on the way to the bed (not yet posed as a patient)
	toBedUntil: number, -- D46: when that walk is over whether or not they got there (the treatment waits for it)
	med: string?, -- the Med attribute as last written
	possessable: boolean,
	gone: boolean, -- the body is out of the world: the case waits
	faults: number, -- times this case's step failed
	strayed: boolean, -- staff bitten far from their round: walked back to it when their run is over
	bay: { number }?, -- D46: where the ambulance parked on the way in {x, z, yaw} (the wheel-in starts behind it)
	wheel: any?, -- D46: the wheel-in to the bed (HospitalScene.Wheel; `deadline` added here), with the crew pushing
	nurse: number?, -- D46: the member of staff at the bedside during the treatment
	nurseSays: { number }?, -- the times the nurse speaks (the next first)
	-- D55
	plan: any?, -- Infection/SceneActs.Plan of this scene
	downAt: number?, -- when they went down (the victim's acts run from it)
	helper: number?, -- the bystander who came over
	helperState: any?, -- Infection/BystanderHelper.Helper
	helperSpots: any?, -- Infection/BystanderHelper.Spots
	helperAct: string?, -- the act the helper takes up once standing where they were sent
	nurseFrom: number?, -- when the nurse began at the bedside
	doctor: number?, -- the member of staff on the doctor's visit
	doctorFrom: number?, -- when the doctor began (standing at the bed)
	doctorDue: number?, -- when the doctor is called
	doctorSaid: boolean,
	bedIndex: number?, -- the bed they were in (kept for the walk out after the bed is freed)
	warded: boolean, -- the player's controls are taken (opts.ward)
	haze: any?, -- the Infection/Delirium.Ramp last written on the body
	drip: boolean, -- the drip stand is by them (the patient's Drip attribute)
	compress: boolean,
}

type Scene = {
	victim: number,
	x: number,
	z: number,
	bystanders: { { id: number, sayAt: number, said: boolean } },
}

local InfectionService = {}
InfectionService.__index = InfectionService

InfectionService.TICK = 0.2 -- s: the cases are advanced five times a second
InfectionService.SINK = -40 -- studs: a hidden patient's body is drawn this far under the ground
InfectionService.GROUNDS = 60 -- studs round the hospital's footprint that count as "at the hospital"
InfectionService.SPOT_SPEAK = 0.65 -- share of spotters whose line is a "spotting" one (else "fleeing")
InfectionService.FLEE_SPEED = 19 -- studs/s: a bitten staff member's run, the pedestrians' flee pace (7.6 u/s)
InfectionService.CROWD_CANDIDATES = 8 -- the nearest people asked to a scene, at most
InfectionService.CROWD_DETOUR = 60 -- studs a bystander will walk round a building, beyond the straight line
InfectionService.CROWD_SEARCHES = 4 -- ways round a building looked for per scene, at most (a scene opens in one frame)
InfectionService.HOME_SNAP = 45 -- studs: a townsperson's walk home ends on the pavement this near the bite
InfectionService.RETRY_SECS = 20 -- a case whose step failed tries again after this, times its failures
InfectionService.CREW_WALK_SECS = 12 -- the crew walks this long to a patient; anything further it runs
InfectionService.AWAY_SECS = 2 -- a cured person with no way home on foot is out of sight this long, then home
InfectionService.RUN = 30 -- studs: the run of a bitten person who has no lane to run along
InfectionService.RUN_MIN = 8 -- studs: with less room than this there is no run
InfectionService.ON_ROUND = 2.5 -- studs from their round's legs: an indoor run along it starts only this near it
InfectionService.STRAY = 60 -- studs from their own round: staff further off than this are walked back by a real way
InfectionService.CROWD_SCARE = 30 -- studs: a bystander this near the rodent leaves the crowd and runs
InfectionService.LOAD_LINGER = 1.5 -- s the ambulance stays after its patient is aboard, before it pulls away
InfectionService.ROAD_PAD = 2 -- studs beyond the asphalt that still count as "in the road" for a collapse
-- studs between a patient and the point of the road centreline where their ambulance stops: its lane
-- is 7.5 studs off the centreline and the vehicle 11 studs long, so at this distance it is never on them
InfectionService.STOP_CLEAR = 21
-- studs short of the patient where the crew member kneels (D46: beside them, off their legs)
InfectionService.KNEEL_AT = 3
InfectionService.NURSE_SAYS = { 4, 17 } -- s after the nurse is called: when they speak at the bedside
InfectionService.NURSE_FROM = 70 -- studs: a nurse comes from the hospital's staff within this of the bed
InfectionService.DOCTOR_MAX = 420 -- s a call may be a doctor's at most (D30; the doctor service gives it back sooner)
InfectionService.HELPER_SEARCHES = 3 -- ways round a building looked for to bring a bystander over, at most
InfectionService.AMBULANCE_NEAR = 70 -- studs: an ambulance this near its stop is waved in by the helper
InfectionService.PACE_SPEED = 4 -- studs/s: the helper pacing up and down
InfectionService.VISIT_AT = 0.3 -- share of the treatment before the doctor comes to the bed
InfectionService.VISIT_SECS = 22 -- s the doctor stays at the bedside
InfectionService.WALK_OUT_MAX = 10 -- studs/s: the walk out of the hospital to the door at its briskest
InfectionService.DOCTOR_AT = 0.2 -- studs in from the bed's foot where the doctor stands (the nurse is further in)

-- What a player holding a body is told (on screen, plain words, what to do).
InfectionService.TOASTS = table.freeze({
	-- (no compass words and no road signs: the town has neither. The client shows a HOSPITAL marker
	-- over the door and the distance to it for as long as the player is infected: UI/PlayMenu)
	bitten = "The Spicy Rodent bit you! You are infected. Only the hospital can cure you: follow the HOSPITAL marker on your screen and walk in through its front doors.",
	bittenAgain = "The Spicy Rodent bit you again! You are still infected: only the hospital can cure you. Follow the HOSPITAL marker on your screen.",
	infected = "You are infected: the Spicy Rodent bit this person. Only the hospital can cure you: follow the HOSPITAL marker on your screen and walk in through its front doors.",
	symptoms = "Your eyes have gone red and you feel dizzy. Follow the HOSPITAL marker and walk into the hospital before you faint.",
	treating = "The nurses are treating you. Stay inside the hospital until you are cured.",
	leftEarly = "You left before the treatment was finished. Go back inside the hospital.",
	cured = "CURED! You are healthy again.",
	-- for the rodent's player, about a victim
	-- D55: the haze's peak, and what happens to the player along for the ride
	faint = "You feel too dizzy to stand and sit down. Someone is calling an ambulance: they will take you to the hospital.",
	inBed = "You are in a hospital bed. The nurse and the doctor are treating you: the dizziness will pass.",
	recovered = "The treatment worked! Sit tight a moment, then the nurse will walk you out.",
	release = "CURED! You are healthy again and back on your feet: you can move again.",
	victimDown = "The person you bit has collapsed. An ambulance is on its way.",
	victimSick = "Someone you bit earlier is showing symptoms: red eyes, a stagger.",
	victimCured = "The hospital cured one of your victims.",
}) :: { [string]: string }

export type Service = typeof(setmetatable(
	{} :: {
		world: any,
		traffic: any,
		layout: any?,
		alley: any?, -- the bowling alley's placement (Shared/Attractions/AlleyLayout.Place), when it stands
		roads: any,
		-- the town's building boxes (World/Colliders.fromData): what blocks sight (the crowd's stand spots, and
		-- Combat/CombatService's and the overhead watch's sight lines). Not the way's: a fence stops a walker, not a look
		colliders: any,
		foot: any, -- World/FootPath.Finder (the town's: way.foot)
		way: any, -- World/WalkWay.Way (the town's: AI/TownAI world.way)
		tail: { { number } }?,
		home: { number }?,
		hospital: HospitalService.Hospital,
		speech: any,
		params: any,
		rand: () -> number,
		controllerOf: (id: number) -> string,
		setAttr: (id: number, name: string, value: any) -> (),
		setPossessable: (id: number, possessable: boolean) -> (),
		heldBy: (id: number) -> string, -- who really holds the body (controllerOf says "ai" for a warded one)
		wardFn: ((id: number, on: boolean) -> boolean)?,
		warded: { [number]: boolean },
		acts: { [number]: string? }, -- the Act (and style) last written on each body
		lastSig: string?, -- the plan of the scene before (D55: no two scenes alike)
		away: (id: number) -> boolean,
		notify: (id: number, payload: { [string]: any }) -> (),
		driverOf: (id: number) -> any?,
		serverTime: () -> number,
		onFault: (where: string, err: any) -> (),
		doctorCall: ((id: number, x: number, z: number) -> boolean)?,
		now: number,
		acc: number,
		records: { [number]: Record },
		order: { number }, -- case ids, oldest first (a stable order for the dice)
		queue: { number }, -- patients waiting for a responder
		scenes: { [number]: Scene },
		busy: { [number]: number }, -- bystander or crew id -> the victim they are with
		-- cured people on their way home (`away`: no way on foot, out of sight until they are there)
		leaving: { [number]: { home: { number }, deadline: number, away: boolean } },
		crewIds: { number },
		tun: { [string]: any },
		_stats: { [string]: number },
	},
	InfectionService
))

function InfectionService.new(opts: Opts): Service
	local world = opts.world
	local layout = HospitalLayout.fromData(opts.data, Tunables.get("hospital.beds"))
	local strips = world.town.strips
	-- the town's way on foot (AI/TownAI builds it: the building boxes, the fences, the buildings' doors)
	local way = world.way or WalkWay.new({ data = opts.data, hospital = layout })
	-- (sight is the buildings only: the way's own set adds the fences, decks and venues a walker cannot pass but
	-- sees over, and a rodent on a fence rail stands inside a fence's box)
	local colliders = Colliders.fromData(opts.data)
	local crewIds = {}
	for _, a in world.actors do
		if a.species == "human" and a.post == "ambulance_crew" then
			table.insert(crewIds, a.id)
		end
	end
	local heldBy = opts.controllerOf
		or function(id: number): string
			return if world.possessed[id] then "player" else "ai"
		end
	local self = setmetatable({
		world = world,
		traffic = opts.traffic,
		layout = layout,
		alley = AlleyStaff.placeOf(opts.data),
		roads = MedicalRoute.build(strips),
		colliders = colliders,
		foot = way.foot,
		way = way,
		tail = if layout then MedicalRoute.walkTail(strips, layout.entrance) else nil,
		home = if opts.traffic then opts.traffic:responderHome() else nil,
		hospital = HospitalService.new({
			beds = if layout then math.max(1, #layout.beds) else 1,
			treatSecs = Tunables.get("hospital.treatSecs"),
		}),
		speech = opts.speech or SpeechRules.new(),
		params = opts.params or InfectionRules.defaults(),
		rand = opts.rand or math.random,
		controllerOf = heldBy,
		heldBy = heldBy,
		wardFn = opts.ward,
		warded = {},
		acts = {},
		lastSig = nil,
		setAttr = opts.setAttr or function() end,
		setPossessable = opts.setPossessable or function() end,
		away = opts.busy or function(): boolean
			return false
		end,
		notify = opts.notify or function() end,
		driverOf = opts.driverOf or function(): any?
			return nil
		end,
		serverTime = opts.serverTime or function(): number
			return world.now
		end,
		onFault = opts.onFault or function() end,
		doctorCall = opts.doctorCall,
		now = 0,
		acc = 0,
		records = {},
		order = {},
		queue = {},
		scenes = {},
		busy = {},
		leaving = {},
		crewIds = crewIds,
		tun = {
			walkInSpeed = Tunables.get("infection.walkInSpeed"),
			helperRadius = Tunables.get("infection.helperRadius"),
			helperSpeed = Tunables.get("infection.helperSpeed"),
			crewSpeed = Tunables.get("infection.crewSpeed"),
			crewRunSpeed = Tunables.get("infection.crewRunSpeed"),
			crowdChance = Tunables.get("infection.crowdChance"),
			bystanders = Tunables.get("infection.bystanders"),
			bystanderRadius = Tunables.get("infection.bystanderRadius"),
			bystanderRing = Tunables.get("infection.bystanderRing"),
			bystanderSpeed = Tunables.get("infection.bystanderSpeed"),
			witnessRadius = Tunables.get("infection.witnessRadius"),
			admitRadius = Tunables.get("hospital.admitRadius"),
			dischargeSpeed = Tunables.get("hospital.dischargeSpeed"),
		},
		_stats = {
			bites = 0,
			cases = 0,
			cured = 0,
			dispatched = 0,
			abandoned = 0,
			crowds = 0,
			lines = 0,
			walkIns = 0,
			stoodDown = 0,
			faults = 0,
			doctorCalls = 0,
			doctorRuns = 0,
			helpers = 0,
			wards = 0,
			visits = 0,
		},
	}, InfectionService)
	-- D55: a warded body is the computer's to order about and move (its player is along for the ride)
	self.controllerOf = function(id: number): string
		if self.warded[id] then
			return "ai"
		end
		return heldBy(id)
	end
	return self
end

-- small helpers ----------------------------------------------------------------------------------

local function actorOf(self: Service, id: number): any?
	return self.world.actorsById[id]
end

local function isAI(self: Service, id: number): boolean
	return self.controllerOf(id) == "ai"
end

-- an order to a brain (Brains/Directive). A body a player holds only ever gets its orders cleared.
local function order(self: Service, id: number, evt: { [string]: any })
	local brain = self.world.brains[id]
	if brain == nil then
		return
	end
	if evt.mode ~= nil and not isAI(self, id) then
		return
	end
	evt.type = "medical"
	brain:onEvent(evt)
	if evt.mode ~= nil then
		-- a brain far from every player thinks once a second: the order takes hold now, not then
		brain:think(0, self.world.ctx)
	end
end

local function directiveDone(self: Service, id: number): boolean
	local brain = self.world.brains[id] :: any
	local d = brain and brain.directive
	return d == nil or d.mode == nil or d.done == true
end

-- move an AI body (kinematic: the runtime draws it there next frame)
local function place(self: Service, id: number, x: number, z: number)
	local a = actorOf(self, id)
	if a and isAI(self, id) then
		a.x, a.z = x, z
		a.y = self.world.ctx.groundAt(x, z) + a.hip
		a.speed = 0
	end
end

local function sink(self: Service, id: number, hidden: boolean)
	local a = actorOf(self, id)
	if a then
		a.lift = if hidden then InfectionService.SINK else nil
	end
end

local function clearLine(self: Service, x0: number, z0: number, x1: number, z1: number): boolean
	if math.abs(x1 - x0) + math.abs(z1 - z0) < 0.5 then
		return true
	end
	return WalkWay.clear(self.way, x0, z0, x1, z1)
end

local function say(self: Service, id: number, situation: string, force: boolean?): boolean
	-- (counted where it is said, in the town's area cap; never held back by it: the scene's own pacing is its own)
	local a = actorOf(self, id)
	local line = SpeechRules.request(
		self.speech,
		self.now,
		id,
		situation,
		self.rand,
		{ force = force, x = if a then a.x else nil, z = if a then a.z else nil, unpaced = true }
	)
	if line == nil then
		return false
	end
	self.setAttr(id, SpeechRules.ATTR.Say, line)
	self.setAttr(id, SpeechRules.ATTR.SayAt, self.serverTime())
	self._stats.lines += 1
	return true
end

local function toast(self: Service, id: number?, key: string)
	if id == nil then
		return
	end
	self.notify(id, { kind = "med", key = key, text = InfectionService.TOASTS[key], secs = 7 })
end

-- D55: what a body is doing (its Act attribute, and the plan's style as ActStyle), written only on change
local function setAct(self: Service, id: number, act: string?, plan: any?)
	local style = if act and plan then SceneActs.style(plan) else nil
	local key = if act then `{act}|{style or ""}` else nil
	if self.acts[id] == key then
		return
	end
	self.acts[id] = key
	self.setAttr(id, "Act", act)
	self.setAttr(id, "ActStyle", style)
end

-- the scene's plan (D55: by a seed of the case, never the plan of the scene before)
local function planFor(self: Service, rec: Record): any
	if rec.plan == nil then
		local seed = rec.id * 7919 + self._stats.cases * 104729 + math.floor(rec.case.bittenAt * 10)
		local plan = SceneActs.plan(seed, self.lastSig)
		self.lastSig = plan.sig
		rec.plan = plan
	end
	return rec.plan
end

-- News about a victim, for the player who bit them. The rodent is one body that players take in
-- turn: when the record says who bit (`by`) and somebody else plays the rodent by now, the news is
-- not theirs and is not sent (they got "the person you bit has collapsed" about bites they never made).
local function tellBiter(self: Service, rec: Record, key: string)
	local biter = rec.biter
	if biter == nil or (rec.by ~= nil and self.driverOf(biter) ~= rec.by) then
		return
	end
	toast(self, biter, key)
end

-- a part of a step that fails is reported and contained: the rest of the step still runs
local function guard(self: Service, where: string, fn: (...any) -> ...any, ...: any): boolean
	local ok, err = pcall(fn, ...)
	if not ok then
		self._stats.faults += 1
		self.onFault(where, err)
	end
	return ok
end

-- a copy of `points` whose walk stops `short` studs before its last point (`sx, sz` is where the
-- walk starts): the crew stops beside the patient, the patient beside the ambulance
local function stopShort(sx: number, sz: number, points: { { number } }, short: number): { { number } }
	local out = table.clone(points)
	local n = #out
	local last = out[n]
	local prev = out[n - 1] or { sx, sz }
	local dx, dz = last[1] - prev[1], last[2] - prev[2]
	local len = math.sqrt(dx * dx + dz * dz)
	if len > short + 0.5 then
		out[n] = { last[1] - dx / len * short, last[2] - dz / len * short }
	elseif n > 1 then
		out[n] = nil -- the last leg is shorter than the gap: stop at the corner before it
	else
		out[n] = { (last[1] + prev[1]) / 2, (last[2] + prev[2]) / 2 }
	end
	return out
end

-- the walk-in route ------------------------------------------------------------------------------

local function pushPoint(points: { { number } }, x: number, z: number)
	local last = points[#points]
	if last and math.abs(last[1] - x) + math.abs(last[2] - z) < 0.75 then
		return
	end
	table.insert(points, { x, z })
end

-- the bowling alley: (x, z) is inside its walls
local function inAlley(self: Service, x: number, z: number): boolean
	local alley = self.alley
	return alley ~= nil and AlleyStaff.inside(alley, x, z)
end

-- The town's way on foot (World/WalkWay: round every building, in and out of the bowling alley, the hospital, the
-- police station and the corner store by their doors and their own ways inside; never through a wall)
local function footWay(
	self: Service,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	opts: { [string]: any }?
): ({ { number } }?, number)
	return WalkWay.find(self.way, x0, z0, x1, z1, opts :: any)
end

-- sidewalkRoute(x, z): the way to the hospital door along the pavements, or nil when they do not
-- lead there from (x, z): along the person's own sidewalk to its nearest junction, the sidewalk graph
-- to the north end of the westside sidewalk, then MedicalRoute's tail. Every leg but the step through
-- the door is checked against the building boxes (kinematic people do not collide: a blocked leg
-- would be a walk through a house). On the hospital's grounds the route is straight to the door.
function InfectionService.sidewalkRoute(self: Service, x: number, z: number): ({ { number } }?, number)
	local layout = self.layout
	if layout == nil then
		return nil, 0
	end
	local alley = self.alley
	if alley and inAlley(self, x, z) then
		-- in the bowling alley: out by its ways and its main doors, then from the walk in front of them
		local ox, oz = AlleyWalk.outside(alley)
		local rest = self:sidewalkRoute(ox, oz)
		if rest == nil then
			return nil, 0
		end
		local points: { { number } } = {}
		for _, p in AlleyWalk.way(alley, x, z, ox, oz) do
			pushPoint(points, p[1], p[2])
		end
		for _, p in rest do
			pushPoint(points, p[1], p[2])
		end
		return points, FootPath.length(x, z, points)
	end
	local points: { { number } } = {}
	if HospitalLayout.contains(layout, x, z, InfectionService.GROUNDS) then
		local out = layout.outside
		if clearLine(self, x, z, out[1], out[2]) then
			pushPoint(points, out[1], out[2])
		elseif clearLine(self, x, z, x, out[2]) and clearLine(self, x, out[2], out[1], out[2]) then
			pushPoint(points, x, out[2])
			pushPoint(points, out[1], out[2])
		else
			return nil, 0
		end
		pushPoint(points, layout.entrance[1], layout.entrance[2])
		return points, MedicalRoute.length(points)
	end
	local tail = self.tail
	local nav = self.world.nav
	if tail == nil or nav == nil then
		return nil, 0
	end
	-- the sidewalk strip the person is on (or nearest to)
	local bestI, bestD, px, pz = nil, math.huge, x, z
	for i, s in nav.strips do
		local sx, sz
		if s.axis == "z" then
			sx, sz = s.coord, math.clamp(z, s.min, s.max)
		else
			sx, sz = math.clamp(x, s.min, s.max), s.coord
		end
		local d = (sx - x) ^ 2 + (sz - z) ^ 2
		if d < bestD then
			bestI, bestD, px, pz = i, d, sx, sz
		end
	end
	if bestI == nil or not clearLine(self, x, z, px, pz) then
		return nil, 0
	end
	-- the best of that strip's junctions to start the graph search from
	local goal = tail[1]
	local bestPath, bestLen = nil, math.huge
	for _, nodeId in nav.stripNodes[bestI] do
		local n = nav.nodes[nodeId]
		local path = Nav.path(nav, n.x, n.z, goal[1], goal[2])
		if path then
			local len = math.abs(n.x - px) + math.abs(n.z - pz) + MedicalRoute.length(path)
			if len < bestLen - 1e-6 then
				bestPath, bestLen = path, len
			end
		end
	end
	if bestPath == nil then
		return nil, 0
	end
	-- Nav.path ends at the node nearest the goal: the route only works if that IS the goal
	local last = bestPath[#bestPath - 1] or bestPath[#bestPath]
	if math.abs(last[1] - goal[1]) + math.abs(last[2] - goal[2]) > 1 then
		return nil, 0
	end
	pushPoint(points, px, pz)
	for _, p in bestPath do
		pushPoint(points, p[1], p[2])
	end
	for _, p in tail do
		pushPoint(points, p[1], p[2])
	end
	local fx, fz = x, z
	for i, p in points do
		if i < #points and not clearLine(self, fx, fz, p[1], p[2]) then
			return nil, 0
		end
		fx, fz = p[1], p[2]
	end
	return points, MedicalRoute.length(points) + math.sqrt(bestD)
end

-- walkRoute(x, z): the way on foot from (x, z) to the hospital door, or nil when there is none:
-- along the pavements where they lead there (sidewalkRoute), else across the open ground round the
-- buildings to the spot in front of the door (World/FootPath: the police yard, the shop floors, the
-- drives and the pavements the sidewalk graph does not join up).
function InfectionService.walkRoute(self: Service, x: number, z: number): ({ { number } }?, number)
	local layout = self.layout
	if layout == nil then
		return nil, 0
	end
	if HospitalLayout.contains(layout, x, z) then
		-- already indoors: along the hospital's lanes to the check-in spot (never across a ward's beds
		-- or through the desk)
		local inside = HospitalLayout.walk(layout, x, z, layout.reception[1], layout.reception[2])
		if #inside == 0 then
			inside = { { layout.reception[1], layout.reception[2] } }
		end
		return inside, 1 -- (as good as there: the length only decides whether a walk in is worth it)
	end
	local points, len = self:sidewalkRoute(x, z)
	if points then
		return points, len
	end
	local out, door = layout.outside, layout.entrance
	local way, wayLen = footWay(self, x, z, out[1], out[2], { maxLength = self.params.walkInMaxDist })
	if way == nil then
		return nil, 0
	end
	table.insert(way, { door[1], door[2] })
	return way, wayLen + math.sqrt((door[1] - out[1]) ^ 2 + (door[2] - out[2]) ^ 2)
end

-- a run with no lane -----------------------------------------------------------------------------

local RUN_TURNS = { 0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, 2.6, -2.6 } -- rad off the straight line away

-- A run along a round (the closed loop of a Staff brain's points, which the bake keeps clear): from the nearest point
-- of the loop, RUN studs one way round or the other, whichever ends further from the threat at (fx, fz). nil when
-- the loop has no RUN_MIN of run in it.
local function loopRun(points: { { number } }, x: number, z: number, fx: number, fz: number): { { number } }?
	local n = #points
	if n < 2 then
		return nil
	end
	-- the nearest leg and the point on it
	local bestI, bestT, bestD = 1, 0, math.huge
	for i = 1, n do
		local p, q = points[i], points[i % n + 1]
		local ex, ez = q[1] - p[1], q[2] - p[2]
		local l2 = ex * ex + ez * ez
		local t = if l2 > 0 then math.clamp(((x - p[1]) * ex + (z - p[2]) * ez) / l2, 0, 1) else 0
		local d = (x - p[1] - ex * t) ^ 2 + (z - p[2] - ez * t) ^ 2
		if d < bestD then
			bestI, bestT, bestD = i, t, d
		end
	end
	local p0, q0 = points[bestI], points[bestI % n + 1]
	local sx, sz = p0[1] + (q0[1] - p0[1]) * bestT, p0[2] + (q0[2] - p0[2]) * bestT
	local found, foundD = nil, -1
	for _, dir in { 1, -1 } do
		local run: { { number } } = {}
		if math.abs(sx - x) + math.abs(sz - z) > 0.5 then
			table.insert(run, { sx, sz })
		end
		local left, px, pz = InfectionService.RUN, sx, sz
		-- the corners in turn: forward from the leg's end, or backward from its start
		local k = if dir == 1 then bestI % n + 1 else bestI
		for _ = 1, 2 * n do
			local c = points[k]
			local len = math.sqrt((c[1] - px) ^ 2 + (c[2] - pz) ^ 2)
			if len >= left then
				local f = left / len
				table.insert(run, { px + (c[1] - px) * f, pz + (c[2] - pz) * f })
				left = 0
				break
			end
			table.insert(run, { c[1], c[2] })
			left -= len
			px, pz = c[1], c[2]
			k = if dir == 1 then k % n + 1 else (k - 2) % n + 1
		end
		local e = run[#run]
		if e and FootPath.length(x, z, run) >= InfectionService.RUN_MIN then
			local d = (e[1] - fx) ^ 2 + (e[2] - fz) ^ 2
			if d > foundD then
				found, foundD = run, d
			end
		end
	end
	return found
end

-- Where someone with no lane to run along runs from a threat at (fx, fz): the waypoints of a short
-- run, or nil when there is no room for one.
--   Indoors (the wards, the police station's locker room, a shop floor: the point is inside a building) the run
--   keeps to the building's own clear ways: along the person's own round (`round`: a Staff brain's points, which
--   the bake keeps clear) or along the building's way toward its door (World/WalkWay's rooms: the hospital's
--   lanes, the alley's ways, the way out from behind the corner store's till), stopping inside, whichever ends
--   further from the threat; never straight across a room (desks, beds, the walls between rooms) and never out
--   through a wall. In a building with neither there is no run.
--   Outdoors: RUN studs along the first clear line (World/WalkWay.clear: no building, fence or closed ground),
--   turning further from straight away at each try; with every line blocked, round the building in the way
--   (WalkWay.find, a short search).
local function runWay(
	self: Service,
	x: number,
	z: number,
	fx: number,
	fz: number,
	round: { { number } }?
): { { number } }?
	local dx, dz = x - fx, z - fz
	local m = math.sqrt(dx * dx + dz * dz)
	if m < 0.01 then
		dx, dz, m = 1, 0, 1
	end
	dx, dz = dx / m, dz / m
	local way = self.way
	local room = WalkWay.roomAt(way, x, z)
	if room or WalkWay.solidAt(way, x, z) then
		local runs: { { { number } } } = {}
		local looped = if round then loopRun(round, x, z, fx, fz) else nil
		if looped then
			table.insert(runs, looped)
		end
		if room then
			-- along the building's own way toward its door, as far as RUN and never out of it
			local run: { { number } } = {}
			local left, px, pz = InfectionService.RUN, x, z
			for _, p in room.within(x, z, room.door[1], room.door[2]) do
				if not room.inside(p[1], p[2]) then
					break
				end
				local len = math.sqrt((p[1] - px) ^ 2 + (p[2] - pz) ^ 2)
				if len >= left then
					local f = left / len
					table.insert(run, { px + (p[1] - px) * f, pz + (p[2] - pz) * f })
					break
				end
				table.insert(run, p)
				left -= len
				px, pz = p[1], p[2]
			end
			if #run > 0 and FootPath.length(x, z, run) >= InfectionService.RUN_MIN then
				table.insert(runs, run)
			end
		end
		-- whichever ends further from the threat
		local best, bestD = nil, -1
		for _, r in runs do
			local e = r[#r]
			local d = (e[1] - fx) ^ 2 + (e[2] - fz) ^ 2
			if d > bestD then
				best, bestD = r, d
			end
		end
		return best
	end
	local foot = self.foot
	local run = InfectionService.RUN
	local own = FootPath.boxesAt(foot, x, z)
	local bounds = foot.bounds
	local function target(turn: number): (number, number, boolean)
		local c, s = math.cos(turn), math.sin(turn)
		local ux, uz = dx * c - dz * s, dx * s + dz * c
		local tx, tz = x + ux * run, z + uz * run
		local ok = tx > bounds.minX and tx < bounds.maxX and tz > bounds.minZ and tz < bounds.maxZ
		if ok and own then
			-- right beside a wall (inside the box grown by a walker's width): only away from it
			for b in own do
				local nx = if math.abs(x - b.cx) >= b.hw then math.sign(x - b.cx) else 0
				local nz = if math.abs(z - b.cz) >= b.hd then math.sign(z - b.cz) else 0
				if ux * nx + uz * nz <= 0.1 then
					ok = false
				end
			end
		end
		return tx, tz, ok
	end
	for _, turn in RUN_TURNS do
		local tx, tz, ok = target(turn)
		if ok and WalkWay.clear(way, x, z, tx, tz) then
			return { { tx, tz } }
		end
	end
	for i = 1, 3 do
		local tx, tz, ok = target(RUN_TURNS[i])
		if ok and FootPath.boxesAt(foot, tx, tz) == nil and WalkWay.roomAt(way, tx, tz) == nil then
			local found = WalkWay.find(way, x, z, tx, tz, { maxLength = run * 1.5, maxNodes = 300 })
			if found then
				return found
			end
		end
	end
	return nil
end

-- how far (x, z) is from the round a Staff or Officer brain walks (the closed loop of its points)
local function offRound(points: { { number } }, x: number, z: number): number
	local best = math.huge
	local n = #points
	for i = 1, n do
		local p, q = points[i], points[i % n + 1]
		local ex, ez = q[1] - p[1], q[2] - p[2]
		local l2 = ex * ex + ez * ez
		local t = if l2 > 0 then math.clamp(((x - p[1]) * ex + (z - p[2]) * ez) / l2, 0, 1) else 0
		best = math.min(best, math.sqrt((x - p[1] - ex * t) ^ 2 + (z - p[2] - ez * t) ^ 2))
	end
	return best
end

-- The run of a bowling alley employee (a Staff brain on a work loop, inside the alley): RUN studs along the alley's
-- ways (its routes and the employees' loops: never through a wall, a counter or across a lane) toward the stop of
-- their own loop that leaves them furthest from the threat; when their loop is too small for a run (the shoe
-- rental), toward the alley's staff posts in its other rooms. nil when no run is RUN_MIN long.
local function alleyRun(
	self: Service,
	x: number,
	z: number,
	fx: number,
	fz: number,
	loop: { { number } }
): { { number } }?
	local alley = self.alley :: any
	local function best(spots: { { number } }): { { number } }?
		local found, foundD = nil, -1
		for _, spot in spots do
			local cut: { { number } } = {}
			local left, px, pz = InfectionService.RUN, x, z
			for _, p in AlleyWalk.way(alley, x, z, spot[1], spot[2]) do
				local len = math.sqrt((p[1] - px) ^ 2 + (p[2] - pz) ^ 2)
				if len >= left then
					local f = left / len
					table.insert(cut, { px + (p[1] - px) * f, pz + (p[2] - pz) * f })
					break
				end
				table.insert(cut, p)
				left -= len
				px, pz = p[1], p[2]
			end
			local e = cut[#cut]
			if e and FootPath.length(x, z, cut) >= InfectionService.RUN_MIN then
				local d = (e[1] - fx) ^ 2 + (e[2] - fz) ^ 2
				if d > foundD then
					found, foundD = cut, d
				end
			end
		end
		return found
	end
	local run = best(loop)
	if run == nil then
		local posts: { { number } } = {}
		for _, p in AlleyLayout.POSTS do
			if AlleyStaff.insideLocal(p.x, p.d) then
				local wx, _, wz = AlleyLayout.toWorld(alley, p.x, 0, p.d)
				table.insert(posts, { wx, wz })
			end
		end
		run = best(posts)
	end
	return run
end

-- A person with no lane under their feet runs from `threat` (runWay; alleyRun for the bowling alley's
-- employees). False when there was no room.
local function runFrom(self: Service, id: number, threat: any, after: string?): boolean
	local a = actorOf(self, id)
	local brain = self.world.brains[id] :: any
	local loop = brain and brain.stops and brain.points
	local way = nil
	if a and loop and inAlley(self, a.x, a.z) then
		way = alleyRun(self, a.x, a.z, threat.x, threat.z, loop)
	elseif a then
		-- (their own round only when they are on it: a guard bitten in the hospital has no run back to the locker room)
		local round = if brain and brain.kind == "Staff" then brain.points else nil
		if round and offRound(round, a.x, a.z) > InfectionService.ON_ROUND then
			round = nil
		end
		way = runWay(self, a.x, a.z, threat.x, threat.z, round)
	end
	if way == nil then
		return false
	end
	order(self, id, { mode = "route", points = way, speed = InfectionService.FLEE_SPEED, after = after })
	return true
end

-- scenes -----------------------------------------------------------------------------------------

-- the squirrels people are afraid of, in sight: the Spicy Rodent and any infected squirrel, unless something
-- hides it (down a storm drain: AI/TownAI's cover), so nobody is scared by one under the street
local function threats(self: Service): { any }
	local out = {}
	local world = self.world
	for _, o in world.actors do
		if
			o.species == "squirrel"
			and (o.variant == "spicy" or o.infected == true)
			and (o.lift or 0) == 0
			and TownAI.covered(world, o.id) == nil
		then
			table.insert(out, o)
		end
	end
	return out
end

function InfectionService.feared(self: Service): { any }
	return threats(self)
end

-- the threat within `r` studs of (x, z) that is nearest, if any
local function threatNear(list: { any }, x: number, z: number, r: number): any?
	local best, bestD = nil, r * r
	for _, o in list do
		local d = (o.x - x) ^ 2 + (o.z - z) ^ 2
		if d <= bestD then
			best, bestD = o, d
		end
	end
	return best
end

local function releaseBystander(self: Service, id: number)
	if self.busy[id] ~= nil then
		self.busy[id] = nil
		order(self, id, {})
	end
end

-- D55: the bystander who came over is let go: back to their day (the brain picks up its routine where they stand)
local function releaseHelper(self: Service, rec: Record)
	local id = rec.helper
	rec.helper, rec.helperState, rec.helperSpots, rec.helperAct = nil, nil, nil, nil
	if id == nil then
		return
	end
	setAct(self, id, nil)
	if self.busy[id] == rec.id then
		self.busy[id] = nil
		order(self, id, {})
	end
end

-- D55: the nearest townsperson who can come over to the patient (Infection/BystanderHelper.choose), sent to kneel beside
-- them; nobody when nobody eligible is within infection.helperRadius or none of them has a way over
local function callHelper(self: Service, rec: Record, a: any)
	local radius = self.tun.helperRadius
	local candidates = {}
	for _, o in self.world.actors do
		if o.species == "human" and o.id ~= rec.id and o.id ~= rec.biter then
			local d2 = (o.x - a.x) ^ 2 + (o.z - a.z) ^ 2
			if d2 <= radius * radius then
				local brain = self.world.brains[o.id] :: any
				table.insert(candidates, {
					id = o.id,
					x = o.x,
					z = o.z,
					-- a townsperson out on the street, computer-run and free: never the police, the hospital's people,
					-- a shop's counter or any other post, nobody at home, riding, a patient or busy at another scene
					eligible = o.post == "townsperson"
						and brain ~= nil
						and brain.kind == "Pedestrian"
						and not o.home
						and (o.lift or 0) == 0
						and isAI(self, o.id)
						and self.records[o.id] == nil
						and self.busy[o.id] == nil
						and self.leaving[o.id] == nil,
				})
			end
		end
	end
	local colliders, roads = self.colliders, self.roads
	local function isFree(x: number, z: number): boolean
		return Colliders.pointIn(colliders, x, z, Height.at(x, z) + 3, 3) == nil
			and not MedicalRoute.onRoad(roads, x, z, 3)
			and clearLine(self, a.x, a.z, x, z)
	end
	local searches = 0
	for _, id in BystanderHelper.choose({ x = a.x, z = a.z }, candidates, radius) do
		local o = actorOf(self, id)
		local spots = if o then BystanderHelper.spots({ x = a.x, z = a.z }, { o.x, o.z }, isFree) else nil
		if o and spots then
			local side = spots.side
			local way: { { number } }? = nil
			if clearLine(self, o.x, o.z, side[1], side[2]) then
				way = { { side[1], side[2] } }
			elseif searches < InfectionService.HELPER_SEARCHES then
				searches += 1
				local direct = math.sqrt((side[1] - o.x) ^ 2 + (side[2] - o.z) ^ 2)
				way = (
					footWay(
						self,
						o.x,
						o.z,
						side[1],
						side[2],
						{ maxLength = direct + InfectionService.CROWD_DETOUR, maxNodes = 400 }
					)
				)
			end
			if way then
				self.busy[id] = rec.id
				rec.helper = id
				rec.helperSpots = spots
				rec.helperState = BystanderHelper.new(id, self.now, planFor(self, rec))
				rec.helperAct = nil
				order(self, id, {
					mode = "route",
					points = way,
					speed = self.tun.helperSpeed,
					after = "stand",
					exact = true,
					faceX = a.x,
					faceZ = a.z,
				})
				self._stats.helpers += 1
				return
			end
		end
	end
end

local function closeScene(self: Service, victim: number)
	local rec = self.records[victim]
	if rec then
		releaseHelper(self, rec)
	end
	local scene = self.scenes[victim]
	if scene == nil then
		return
	end
	self.scenes[victim] = nil
	for _, b in scene.bystanders do
		releaseBystander(self, b.id)
	end
end

-- the crew member's job is over: back at the ambulance bay (they rode home), or, with `stay`, let go
-- where they stand (a paramedic bitten at the scene becomes a patient there). With `stay` the way
-- between the ambulance and the patient is kept: the patient still has to get to the ambulance, and
-- without it they stood up, waited out the walk on the spot and vanished there.
local function freeCrew(self: Service, rec: Record, stay: boolean?)
	local id = rec.crew
	rec.crewPlanned = false
	if not stay then
		rec.crewPath = nil
		rec.crewFrom = nil
	end
	if id == nil then
		return
	end
	rec.crew = nil
	self.busy[id] = nil
	setAct(self, id, nil)
	sink(self, id, false)
	if not stay then
		local brain = self.world.brains[id] :: any
		local station = brain and brain.points and brain.points[1]
		if station then
			place(self, id, station[1], station[2])
		end
	end
	order(self, id, {})
	self.setPossessable(id, true)
end

-- a crew member for this call: one who is free, on their feet and not a patient. With `aboard` they
-- ride out in the ambulance (out of sight from the bay until they step out at the scene); for a
-- patient beside the bay itself they just walk over.
local function callCrew(self: Service, rec: Record, aboard: boolean)
	if rec.crew ~= nil then
		return
	end
	for _, id in self.crewIds do
		if
			self.busy[id] == nil
			and self.records[id] == nil
			and self.leaving[id] == nil
			and isAI(self, id)
			and actorOf(self, id) ~= nil
			and self.world.brains[id] ~= nil
		then
			rec.crew = id
			self.busy[id] = rec.id
			self.setPossessable(id, false)
			if aboard then
				order(self, id, { mode = "hidden" })
				sink(self, id, true)
			end
			return
		end
	end
end

-- the collapse: the patient sits where they are, the people round them are alarmed, some come over
local function openScene(self: Service, rec: Record)
	local a = actorOf(self, rec.id)
	if a == nil then
		return
	end
	local biter = if rec.biter then actorOf(self, rec.biter) else nil
	order(
		self,
		rec.id,
		{ mode = "down", faceX = if biter then biter.x else nil, faceZ = if biter then biter.z else nil }
	)
	rec.stage = MedicalRoute.stage(self.roads, a.x, a.z)
	local scene: Scene = { victim = rec.id, x = a.x, z = a.z, bystanders = {} }
	self.scenes[rec.id] = scene
	local radius = self.tun.bystanderRadius
	-- nobody walks over to stand beside the rodent: with it at the patient the scene has no crowd
	local feared = threatNear(threats(self), a.x, a.z, InfectionService.CROWD_SCARE) ~= nil
	-- D55: the scene's plan, the victim's acts from now, and the one bystander who comes over (before the crowd, which
	-- is made of the others)
	rec.downAt = self.now
	planFor(self, rec)
	if not feared then
		callHelper(self, rec, a)
	end
	local candidates = {}
	for _, o in self.world.actors do
		if o.species == "human" and o.id ~= rec.id then
			local d2 = (o.x - a.x) ^ 2 + (o.z - a.z) ^ 2
			if d2 <= radius * radius and isAI(self, o.id) then
				-- humans_actors §7.2: a new scene keeps the people within 72 u who are already running
				-- on alert (the brain leaves a walker alone: the alarm must not stop anyone noticing
				-- the rodent)
				local brain = self.world.brains[o.id]
				if brain then
					brain:onEvent({ type = "alarm", alert = 7 })
				end
				table.insert(candidates, {
					id = o.id,
					x = o.x,
					z = o.z,
					eligible = (o.post == "townsperson" or o.post == "shop_worker")
						and (o.lift or 0) == 0
						and self.records[o.id] == nil
						and self.busy[o.id] == nil
						and self.leaving[o.id] == nil,
				})
			end
		end
	end
	local chosen, want = Bystanders.select(scene, candidates, self.rand, {
		chance = self.tun.crowdChance,
		min = self.tun.bystanders[1],
		max = self.tun.bystanders[2],
		radius = radius,
	})
	if want == 0 or #chosen == 0 or feared then
		return
	end
	local colliders, roads = self.colliders, self.roads
	local spots = Bystanders.spots(scene, want, function(x: number, z: number): boolean
		return Colliders.pointIn(colliders, x, z, Height.at(x, z) + 3, 3) == nil
			and not MedicalRoute.onRoad(roads, x, z, 4)
	end, self.tun.bystanderRing)
	local people = {}
	for i, id in chosen do
		if i > InfectionService.CROWD_CANDIDATES then
			break
		end
		local o = actorOf(self, id)
		if o then
			table.insert(people, { id = id, x = o.x, z = o.z })
		end
	end
	-- each comes by the straight line when it is clear, else round the building in the way (a short
	-- detour only); someone with no way over is replaced by the next nearest
	local detour = InfectionService.CROWD_DETOUR
	local searches = 0
	local placed = Bystanders.assign(people, spots, function(p: any, x: number, z: number): { { number } }?
		if clearLine(self, p.x, p.z, x, z) then
			return { { x, z } }
		end
		searches += 1
		if searches > InfectionService.CROWD_SEARCHES then
			return nil
		end
		local direct = math.sqrt((x - p.x) ^ 2 + (z - p.z) ^ 2)
		return (footWay(self, p.x, p.z, x, z, { maxLength = direct + detour, maxNodes = 400 }))
	end, want, self.tun.bystanders[1])
	for i, p in placed do
		self.busy[p.id] = rec.id
		local path = p.path :: { { number } }
		if #path <= 1 then
			order(self, p.id, {
				mode = "hold",
				x = p.x,
				z = p.z,
				faceX = a.x,
				faceZ = a.z,
				speed = self.tun.bystanderSpeed,
			})
		else
			order(self, p.id, {
				mode = "route",
				points = path,
				speed = self.tun.bystanderSpeed,
				after = "stand",
				faceX = a.x,
				faceZ = a.z,
			})
		end
		table.insert(scene.bystanders, {
			id = p.id,
			sayAt = self.now + Bystanders.SAY_FIRST + Bystanders.SAY_EACH * (i - 1),
			said = false,
		})
	end
	if #placed > 0 then
		self._stats.crowds += 1
	end
end

-- A bystander with the rodent this close leaves the crowd and runs: an order switches the brain's own
-- eyes off (Brains/Directive), so people stood in a ring 20 studs from the rodent on its victim, one of
-- them saying it might still be here. A townsperson runs along their lane when they are on one; off
-- it, and a shop worker, by the short clear run (runWay). Some say what they saw (onSpotted).
local function scareBystander(self: Service, id: number, threat: any)
	self.busy[id] = nil
	order(self, id, {})
	local brain = self.world.brains[id] :: any
	if brain == nil then
		return
	end
	if brain.kind == "Pedestrian" then
		brain:onEvent({ type = "witness", threat = threat, alert = 10 })
		if brain.state == "rejoin" then
			runFrom(self, id, threat)
		end
	else
		runFrom(self, id, threat)
	end
	self:onSpotted(id, threat.id)
end

local function stepScenes(self: Service)
	local feared: { any }? = nil
	for _, scene in self.scenes do
		for i = #scene.bystanders, 1, -1 do
			local b = scene.bystanders[i]
			if not isAI(self, b.id) or self.busy[b.id] ~= scene.victim then
				-- a player took the body, or it was bitten itself: it is no longer part of the crowd
				if self.busy[b.id] == scene.victim then
					self.busy[b.id] = nil
					order(self, b.id, {})
				end
				table.remove(scene.bystanders, i)
			else
				local o = actorOf(self, b.id)
				local list = feared or threats(self)
				feared = list
				local threat = if o then threatNear(list, o.x, o.z, InfectionService.CROWD_SCARE) else nil
				if threat then
					scareBystander(self, b.id, threat)
					table.remove(scene.bystanders, i)
				elseif not b.said and self.now >= b.sayAt then
					local near = o ~= nil and (o.x - scene.x) ^ 2 + (o.z - scene.z) ^ 2 < 60 * 60
					-- the town-wide limit may make them wait their turn; after half a minute they let it go
					if (near and say(self, b.id, "bystander", false)) or self.now >= b.sayAt + 30 then
						b.said = true
					end
				end
			end
		end
	end
end

-- the ambulance ----------------------------------------------------------------------------------

-- Is the record's responder still on the trip this record sent it on? A responder that has parked,
-- or been sent out again for someone else, drives a different route (or none).
local function onTrip(rec: Record): boolean
	local v = rec.vehicle
	return v ~= nil and rec.trip ~= nil and v.route == rec.trip and v.phase ~= "idle"
end

-- The record lets go of its ambulance. The vehicle is only released while it is still out on this
-- record's call: after the patient is loaded it has been released already, and by the time the case
-- closes it may be parked or on its way to the next patient (releasing it then sent it home empty
-- and left that patient on the pavement).
local function dropAmbulance(self: Service, rec: Record)
	local i = table.find(self.queue, rec.id)
	if i then
		table.remove(self.queue, i)
	end
	if (rec.amb == "assigned" or rec.lingerUntil ~= nil) and onTrip(rec) then
		self.traffic:releaseResponder(rec.vehicle)
	end
	rec.lingerUntil = nil
	rec.vehicle = nil
	rec.trip = nil
	rec.virtual = false
	rec.amb = "none"
	rec.aboard = false
	rec.doctorUntil = nil
end

local function ambulanceFact(rec: Record): string
	if rec.amb == "assigned" then
		if rec.virtual then
			return "arrived"
		end
		local v = rec.vehicle
		if v == nil or not onTrip(rec) then
			return "none"
		end
		return if v.phase == "hold" then "arrived" else "assigned"
	elseif rec.amb == "returning" then
		if rec.virtual or not onTrip(rec) then
			return "home"
		end
		return "returning"
	elseif rec.amb == "doctor" then
		-- D30: the doctor's ambulance is on its way (the patient waits for it), or on its way in with them aboard
		return if rec.aboard then "returning" else "assigned"
	end
	return rec.amb
end

-- D30: the doctor lets the call go: a patient still waiting is the computer's ambulances' (at the head of the queue,
-- never a doctor's again); one aboard is taken in out of sight (the transit ends on the next step).
local function releaseDoctor(self: Service, rec: Record)
	if rec.amb ~= "doctor" then
		return
	end
	rec.noDoctor = true
	rec.doctorUntil = nil
	if rec.aboard then
		rec.aboard = false
		rec.amb = "none"
	else
		rec.amb = "queued"
		if table.find(self.queue, rec.id) == nil then
			table.insert(self.queue, 1, rec.id)
		end
	end
end

-- The ambulance that was coming is no longer coming for this patient (something else let it go, so
-- it turns round at the scene, or it is on another route): a patient still waiting goes back to the
-- head of the queue (and the crew that rode out is back at the bay); one the crew is already working
-- on is carried to the roadside and taken in.
local function checkAmbulance(self: Service, rec: Record)
	if rec.amb ~= "assigned" or rec.virtual then
		return
	end
	local v = rec.vehicle
	if v ~= nil and onTrip(rec) and v.held == true then
		return
	end
	rec.vehicle = nil
	rec.trip = nil
	local state = rec.case.state
	if state == "scene" or state == "enroute" then
		freeCrew(self, rec)
		rec.amb = "queued"
		if table.find(self.queue, rec.id) == nil then
			table.insert(self.queue, 1, rec.id)
		end
	else
		rec.amb = "none"
	end
end

-- The road trip to a patient, ending where the ambulance stops: at the stage (the nearest point of
-- the road), or, for a patient in the road or right beside it there, back along the trip until the
-- stop is STOP_CLEAR from them. The ambulance stops level with the end of its trip, in its lane: a
-- patient who collapsed on a crossing was driven over and parked on. nil: nothing to drive (the stop
-- is the ambulance's own parking spot, or no point of the way there is clear of the patient).
local function tripTo(self: Service, rec: Record): { { number } }?
	local home, stage = self.home, rec.stage
	local trip = if home and stage then MedicalRoute.trip(self.roads, home, stage) else nil
	local a = actorOf(self, rec.id)
	local clear = InfectionService.STOP_CLEAR
	if trip == nil or a == nil or stage.dist >= clear then
		return trip
	end
	for n = #trip, 2, -1 do
		local p, q = trip[n - 1], trip[n]
		local ex, ez = q[1] - p[1], q[2] - p[2]
		local len = math.sqrt(ex * ex + ez * ez)
		for back = 0, len, 2 do
			local x, z = q[1] - ex / len * back, q[2] - ez / len * back
			if (x - a.x) ^ 2 + (z - a.z) ^ 2 >= clear * clear then
				local cut = table.move(trip, 1, n - 1, 1, {})
				if math.abs(x - p[1]) + math.abs(z - p[2]) > 2 then
					table.insert(cut, { x, z })
				end
				return if #cut >= 2 then cut else nil
			end
		end
	end
	return nil
end

-- D55: is the ambulance on its way close enough to wave in (near its stop, or there)?
local function ambulanceNear(rec: Record): boolean
	if ambulanceFact(rec) == "arrived" then
		return true
	end
	local v, stop = rec.vehicle, rec.stop
	if rec.amb ~= "assigned" or v == nil or stop == nil or not onTrip(rec) then
		return false
	end
	return (v.x - stop[1]) ^ 2 + (v.z - stop[2]) ^ 2 < InfectionService.AMBULANCE_NEAR ^ 2
end

local STANDING_ACT: { [string]: boolean } = { pace = true, watch = true, beckon = true, phoneCall = true }

-- D55: the bystander who came over, through Infection/BystanderHelper's scene
local function stepHelper(self: Service, rec: Record)
	local id, h = rec.helper, rec.helperState
	if id == nil or h == nil then
		return
	end
	local o = actorOf(self, id)
	if o == nil or not isAI(self, id) or self.busy[id] ~= rec.id then
		-- a player took them, they were bitten or they left the world: no longer with the patient (an order given
		-- them is taken back: it would wait in the brain and carry on when the computer has the body again)
		if self.busy[id] == rec.id then
			self.busy[id] = nil
			order(self, id, {})
		end
		setAct(self, id, nil)
		rec.helper, rec.helperState, rec.helperSpots, rec.helperAct = nil, nil, nil, nil
		return
	end
	local threat = threatNear(threats(self), o.x, o.z, InfectionService.CROWD_SCARE)
	if threat then
		-- the rodent comes back: they run, as the crowd does
		setAct(self, id, nil)
		rec.helper, rec.helperState, rec.helperSpots, rec.helperAct = nil, nil, nil, nil
		scareBystander(self, id, threat)
		return
	end
	local arrived = directiveDone(self, id)
	if arrived and rec.helperAct then
		setAct(self, id, rec.helperAct, rec.plan)
		rec.helperAct = nil
	end
	local a = actorOf(self, rec.id)
	local facts = {
		arrived = arrived,
		state = rec.case.state,
		ambulance = ambulanceFact(rec),
		near = ambulanceNear(rec),
	}
	for _, out in BystanderHelper.step(h, self.now, facts) do
		if out.kind == "release" then
			releaseHelper(self, rec)
			return
		elseif out.kind == "say" then
			say(self, id, out.situation :: string, true)
		elseif out.kind == "act" then
			setAct(self, id, out.act, rec.plan)
			rec.helperAct = nil
		elseif out.kind == "go" then
			local spots = rec.helperSpots
			local spot = spots and spots[out.spot :: string]
			local act = out.act
			if act and STANDING_ACT[act] then
				setAct(self, id, act, rec.plan)
				rec.helperAct = nil
			else
				setAct(self, id, nil)
				rec.helperAct = act
			end
			if spot and a and clearLine(self, o.x, o.z, spot[1], spot[2]) then
				order(self, id, {
					mode = "route",
					points = { { spot[1], spot[2] } },
					speed = if act == "pace" then InfectionService.PACE_SPEED else self.tun.bystanderSpeed,
					after = "stand",
					exact = true,
					faceX = a.x,
					faceZ = a.z,
				})
			end
		end
	end
end

local function stepQueue(self: Service)
	while #self.queue > 0 do
		local id = self.queue[1]
		local rec = self.records[id]
		if rec == nil or rec.stage == nil or rec.amb ~= "queued" then
			table.remove(self.queue, 1)
			continue
		end
		-- D30: a doctor first, if one is free (the call is theirs from now on, see the header)
		local a = actorOf(self, id)
		if not rec.noDoctor and self.doctorCall and a and self.doctorCall(id, a.x, a.z) then
			rec.amb = "doctor"
			rec.aboard = false
			rec.doctorUntil = self.now + InfectionService.DOCTOR_MAX
			self._stats.doctorCalls += 1
			table.remove(self.queue, 1)
			continue
		end
		local trip = tripTo(self, rec)
		if trip == nil then
			-- the patient is beside the ambulance's own parking spot: nothing to drive
			rec.virtual = true
			rec.stop = nil
			rec.amb = "assigned"
			callCrew(self, rec, false)
			table.remove(self.queue, 1)
			continue
		end
		local stop = trip[#trip]
		local v = self.traffic:dispatchResponder({ stop[1], stop[2] }, { route = trip, hold = true })
		if v == nil then
			break -- all three are out: the patient keeps their place in the queue
		end
		rec.stop = { stop[1], stop[2] }
		rec.vehicle = v
		rec.trip = v.route
		rec.amb = "assigned"
		self._stats.dispatched += 1
		callCrew(self, rec, true)
		table.remove(self.queue, 1)
	end
end

-- The crew member's walk from the ambulance to the patient: its seconds, or 0 when the patient is
-- loaded where they sit (they are right beside the ambulance, no crew rode out, or there is no way
-- to them on foot within the crew's reach: across the river, or too far from any road). The walk
-- goes round buildings (World/FootPath). The first CREW_WALK_SECS of it are at a walk and the rest
-- at a run: the ambulance is held on scene for the walk there and back, and with three ambulances
-- in town a slow walk to a far patient leaves the next patients waiting on the pavement.
local function crewTime(self: Service, rec: Record): number
	if rec.crewPlanned then
		return rec.crewSecs
	end
	rec.crewPlanned = true
	rec.crewSecs = 0
	rec.crewPath = nil
	local a, stage, crew = actorOf(self, rec.id), rec.stage, rec.crew
	local c = if crew then actorOf(self, crew) else nil
	if a == nil or stage == nil or c == nil then
		return 0
	end
	local stop = rec.stop
	local fx, fz = if stop then stop[1] else stage.x, if stop then stop[2] else stage.z
	if rec.virtual then
		fx, fz = c.x, c.z -- nothing drove: the crew member walks over from where they stand
	end
	if math.sqrt((a.x - fx) ^ 2 + (a.z - fz) ^ 2) < 6 then
		return 0
	end
	-- (D55: no further than the story's budget lets the crew go: InfectionRules.crewCap)
	local cap = InfectionRules.crewCap(rec.case, self.now, self.params)
	if cap < 3 then
		return 0
	end
	local walk, run = self.tun.crewSpeed, self.tun.crewRunSpeed
	local reach = if cap > InfectionService.CREW_WALK_SECS
		then walk * InfectionService.CREW_WALK_SECS + run * (cap - InfectionService.CREW_WALK_SECS)
		else walk * cap
	local path, len = footWay(self, fx, fz, a.x, a.z, { maxLength = reach })
	if path == nil then
		return 0
	end
	rec.crewPath, rec.crewFrom, rec.crewLen = path, { fx, fz }, len
	local secs = len / walk
	if secs > InfectionService.CREW_WALK_SECS then
		secs = InfectionService.CREW_WALK_SECS + (len - InfectionService.CREW_WALK_SECS * walk) / run
	end
	rec.crewSecs = math.clamp(secs, 3, math.max(3, cap))
	return rec.crewSecs
end

-- the patient leaves the scene out of sight: sunk, moved to the hospital's intake, the ambulance let go
local function hidePatient(self: Service, rec: Record)
	closeScene(self, rec.id)
	order(self, rec.id, { mode = "hidden" })
	sink(self, rec.id, true)
	local layout = self.layout
	if layout then
		place(self, rec.id, layout.intake[1], layout.intake[2])
	end
	if rec.crew then
		-- the crew member rides back with the patient (out of sight until the ambulance is home)
		order(self, rec.crew, { mode = "hidden" })
		sink(self, rec.crew, true)
	end
end

-- D46: the scene and the hospital -----------------------------------------------------------------

-- The patient onto the stretcher (Med "stretcher" from now): they face the way to the ambulance (the stretcher lies
-- along it), and the crew member stands up and goes round to its head end, behind them, by whichever side is clear.
-- With no crew walked over (loaded where they sit) nothing moves.
local function onStretcher(self: Service, rec: Record)
	local a, crew, path, from = actorOf(self, rec.id), rec.crew, rec.crewPath, rec.crewFrom
	if a == nil or path == nil or from == nil then
		return
	end
	local toward = path[#path - 1] or from
	order(self, rec.id, { mode = "down", faceX = toward[1], faceZ = toward[2] })
	local c = if crew then actorOf(self, crew) else nil
	if crew == nil or c == nil then
		return
	end
	local hx, hz = HospitalScene.behind(a.x, a.z, toward[1], toward[2], HospitalScene.HEAD)
	local dx, dz = toward[1] - a.x, toward[2] - a.z
	local len = math.max(0.01, math.sqrt(dx * dx + dz * dz))
	local px, pz = -dz / len * 2.6, dx / len * 2.6 -- beside the patient
	local way: { { number } }? = nil
	for _, side in { 1, -1 } do
		local sx, sz = a.x + px * side, a.z + pz * side
		if way == nil and clearLine(self, c.x, c.z, sx, sz) and clearLine(self, sx, sz, hx, hz) then
			way = { { sx, sz }, { hx, hz } }
		end
	end
	if way then
		order(self, crew, {
			mode = "route",
			points = way,
			speed = self.tun.crewSpeed,
			after = "stand",
			faceX = a.x,
			faceZ = a.z,
		})
	else
		-- (no room round them: the crew member stays at the foot end and pulls the stretcher instead)
		order(self, crew, { mode = "hold", x = c.x, z = c.z, faceX = a.x, faceZ = a.z, speed = self.tun.crewSpeed })
	end
end

-- The nurse leaves the bedside (the cure, or the case is over): back to their round (Brains/Staff walks the lanes).
local function releaseNurse(self: Service, rec: Record)
	local id = rec.nurse
	rec.nurse, rec.nurseSays, rec.nurseFrom = nil, nil, nil
	if id == nil then
		return
	end
	setAct(self, id, nil)
	if self.busy[id] == rec.id then
		self.busy[id] = nil
		order(self, id, {})
	end
end

-- A nurse to the patient's bedside (just in from the bed's foot) for the treatment: the nearest member of the
-- hospital's staff who is free, on their feet and inside the hospital (not one being walked anywhere, nor a patient),
-- along the lanes.
local function callNurse(self: Service, rec: Record, bed: any)
	local layout = self.layout
	if layout == nil or rec.nurse ~= nil then
		return
	end
	local best, bestD = nil, InfectionService.NURSE_FROM ^ 2
	for _, o in self.world.actors do
		if
			o.post == "hospital_staff"
			and self.busy[o.id] == nil
			and self.records[o.id] == nil
			and self.leaving[o.id] == nil
			and isAI(self, o.id)
			and HospitalLayout.contains(layout, o.x, o.z)
		then
			local brain = self.world.brains[o.id] :: any
			local d = (o.x - bed.x) ^ 2 + (o.z - bed.z) ^ 2
			if brain and brain.kind == "Staff" and directiveDone(self, o.id) and d < bestD then
				best, bestD = o, d
			end
		end
	end
	if best == nil then
		return
	end
	-- along the lanes to the bed's foot, then a step in off the aisle (HospitalScene.nurseSpot: a round's stop at the
	-- foot is not stood in)
	local foot, spot = bed.foot, HospitalScene.nurseSpot(bed)
	local points = HospitalLayout.walk(layout, best.x, best.z, foot[1], foot[2])
	if #points == 0 then
		points = { { foot[1], foot[2] } }
	end
	table.insert(points, spot)
	self.busy[best.id] = rec.id
	rec.nurse = best.id
	local says = InfectionService.NURSE_SAYS
	rec.nurseSays = { self.now + says[1], self.now + says[2] }
	order(self, best.id, {
		mode = "route",
		points = points,
		speed = self.tun.walkInSpeed,
		after = "stand",
		exact = true, -- (on the spot, not up to Directive.REACH short of it: on the aisle, in the round's way)
		faceX = bed.x,
		faceZ = bed.z,
	})
end

-- The nurse at the bedside: let go when the patient is no longer being treated in the bed (D55: or sitting up
-- after the cure, or walked out to the door); speaks at NURSE_SAYS once standing there, and goes through the plan's
-- bedside jobs (Infection/SceneActs.nurseAt: the pulse, the drip, the cold compress, notes; the drip and the cloth
-- stay by the patient once there: their Drip and Compress attributes).
local NURSE_STAYS: { [string]: boolean } = { treated = true, recovering = true, discharging = true }
local function stepNurse(self: Service, rec: Record)
	local id = rec.nurse
	if id == nil then
		return
	end
	local state = rec.case.state
	if not NURSE_STAYS[state] or rec.case.selfTreat or not isAI(self, id) or self.busy[id] ~= rec.id then
		releaseNurse(self, rec)
		return
	end
	local standing = directiveDone(self, id)
	local says = rec.nurseSays
	if says and #says > 0 and self.now >= says[1] and standing then
		if say(self, id, "nurse", true) or self.now >= says[1] + 10 then
			table.remove(says, 1)
		end
	end
	if state == "discharging" then
		setAct(self, id, nil) -- (walking them out)
		return
	end
	if not standing or rec.wheel ~= nil or rec.toBed then
		return
	end
	local plan = planFor(self, rec)
	if state == "recovering" then
		setAct(self, id, "chart", plan)
		return
	end
	rec.nurseFrom = rec.nurseFrom or self.now
	local act = SceneActs.nurseAt(plan, self.now - (rec.nurseFrom :: number))
	setAct(self, id, act, plan)
	if act == "drip" and not rec.drip then
		rec.drip = true
		self.setAttr(rec.id, "Drip", true)
	elseif act == "compress" and not rec.compress then
		rec.compress = true
		self.setAttr(rec.id, "Compress", true)
	end
end

-- D55: the drip stand and the cold cloth are taken away (out of the bed, or the case is over)
local function clearBedside(self: Service, rec: Record)
	if rec.drip then
		rec.drip = false
		self.setAttr(rec.id, "Drip", nil)
	end
	if rec.compress then
		rec.compress = false
		self.setAttr(rec.id, "Compress", nil)
	end
end

-- D55: the doctor's visit is over: back to their round
local function releaseVisit(self: Service, rec: Record)
	local id = rec.doctor
	rec.doctor, rec.doctorFrom = nil, nil
	if id == nil then
		return
	end
	setAct(self, id, nil)
	if self.busy[id] == rec.id then
		self.busy[id] = nil
		order(self, id, {})
	end
end

-- D55: a second member of the hospital's staff comes to the bed as the doctor (at its foot, the nurse further in),
-- along the lanes: the nearest free one inside, as for the nurse
local function callDoctor(self: Service, rec: Record, bed: any)
	local layout = self.layout
	if layout == nil or rec.doctor ~= nil then
		return
	end
	local best, bestD = nil, InfectionService.NURSE_FROM ^ 2
	for _, o in self.world.actors do
		if
			o.post == "hospital_staff"
			and o.id ~= rec.nurse
			and self.busy[o.id] == nil
			and self.records[o.id] == nil
			and self.leaving[o.id] == nil
			and isAI(self, o.id)
			and HospitalLayout.contains(layout, o.x, o.z)
		then
			local brain = self.world.brains[o.id] :: any
			local d = (o.x - bed.x) ^ 2 + (o.z - bed.z) ^ 2
			if brain and brain.kind == "Staff" and directiveDone(self, o.id) and d < bestD then
				best, bestD = o, d
			end
		end
	end
	if best == nil then
		return
	end
	local foot = bed.foot
	local dx, dz = bed.x - foot[1], bed.z - foot[2]
	local len = math.max(1e-6, math.sqrt(dx * dx + dz * dz))
	local k = math.min(InfectionService.DOCTOR_AT, len) / len
	local spot = { foot[1] + dx * k, foot[2] + dz * k }
	local points = HospitalLayout.walk(layout, best.x, best.z, foot[1], foot[2])
	if #points == 0 then
		points = { { foot[1], foot[2] } }
	end
	table.insert(points, spot)
	self.busy[best.id] = rec.id
	rec.doctor = best.id
	rec.doctorFrom = nil
	rec.doctorSaid = false
	self._stats.visits += 1
	order(self, best.id, {
		mode = "route",
		points = points,
		speed = self.tun.walkInSpeed,
		after = "stand",
		exact = true,
		faceX = bed.x,
		faceZ = bed.z,
	})
end

-- D55: the doctor's visit: called VISIT_AT into the treatment, at the bed for VISIT_SECS going through the plan's jobs
-- (Infection/SceneActs.doctorAt), one word to the patient, then back to the round
local function stepDoctor(self: Service, rec: Record)
	local state = rec.case.state
	local inBed = state == "treated" and not rec.case.selfTreat and rec.wheel == nil and not rec.toBed
	if rec.doctor == nil then
		local due = rec.doctorDue
		if due and inBed and self.now >= due then
			rec.doctorDue = nil
			local layout = self.layout
			local bed = layout and layout.beds[self.hospital:bedOf(rec.id) or 0]
			if bed then
				callDoctor(self, rec, bed)
			end
		end
		return
	end
	local id = rec.doctor :: number
	if not inBed or not isAI(self, id) or self.busy[id] ~= rec.id then
		releaseVisit(self, rec)
		return
	end
	if not directiveDone(self, id) then
		return
	end
	rec.doctorFrom = rec.doctorFrom or self.now
	local at = self.now - (rec.doctorFrom :: number)
	local plan = planFor(self, rec)
	setAct(self, id, SceneActs.doctorAt(plan, at), plan)
	if not rec.doctorSaid and at >= 3 then
		if say(self, id, "doctor", true) or at >= 12 then
			rec.doctorSaid = true
		end
	end
	if at >= InfectionService.VISIT_SECS then
		releaseVisit(self, rec)
	end
end

-- D55: in the bed now: the doctor is due VISIT_AT into what is left of the treatment
local function settled(self: Service, rec: Record)
	local cure = rec.case.untilT
	if self.params.story and cure < math.huge then
		rec.doctorDue = self.now + InfectionService.VISIT_AT * math.max(0, cure - self.now)
	end
end

-- the patient and the crew member along the wheel-in's current leg: the crew HEAD behind on the same way
local function wheelLeg(self: Service, rec: Record)
	local w = rec.wheel
	local a = actorOf(self, rec.id)
	if w == nil or a == nil then
		return
	end
	local leg = w.legs[w.at]
	local speed = HospitalScene.WHEEL_SPEED
	local last = leg.points[#leg.points]
	-- (tight: on every corner of the lanes, not cutting one past the end of a wall)
	order(self, rec.id, { mode = "route", points = leg.points, speed = speed, after = "stand", tight = true })
	local crew = rec.crew
	local c = if crew then actorOf(self, crew) else nil
	if crew and c and last then
		local trail = { { a.x, a.z } }
		for _, p in leg.points do
			table.insert(trail, p)
		end
		order(self, crew, {
			mode = "route",
			points = HospitalScene.trimEnd(trail, HospitalScene.HEAD),
			speed = speed,
			after = "stand",
			tight = true,
			faceX = last[1],
			faceZ = last[2],
		})
	end
end

-- The patient brought by ambulance is wheeled in to their bed (see the header). False (nothing done) when no crew
-- member came in with them, there is no ambulance parked to start from, or no way on foot from it to the doors: the
-- caller puts them in the bed.
local function wheelIn(self: Service, rec: Record, layout: any, bed: any): boolean
	local crew, bay = rec.crew, rec.bay
	local c = if crew then actorOf(self, crew) else nil
	rec.bay = nil
	if crew == nil or c == nil or bay == nil or not isAI(self, crew) then
		return false
	end
	-- behind the ambulance where it stands in its bay, a step clear of its rear doors
	local fx, fz = math.sin(bay[3]), math.cos(bay[3])
	local sx, sz = bay[1] - fx * 7.5, bay[2] - fz * 7.5
	local out = layout.outside
	local toDoor = footWay(self, sx, sz, out[1], out[2], { maxLength = 400 })
	if toDoor == nil then
		return false
	end
	local story = self.params.story
	local legs = HospitalScene.wheelLegs(
		layout,
		bed,
		toDoor,
		if story then { unload = story.unload, triage = story.triage } else nil
	)
	local total = 0
	for _, leg in legs do
		total += MedicalRoute.length(leg.points)
	end
	local first = legs[1].points[1]
	local wheel = HospitalScene.newWheel(legs, self.now) :: any
	-- (it never takes longer than this: a stuck walk ends with the patient in the bed all the same)
	wheel.deadline = self.now + total / HospitalScene.WHEEL_SPEED * 1.6 + HospitalScene.TRIAGE_SECS + 30
	if story then
		-- (D55: never longer than the story's wheelMax: the treatment's clock counts on it)
		wheel.deadline = math.min(wheel.deadline, self.now + story.wheelMax - 2)
	end
	rec.wheel = wheel
	self.hospital:moving(rec.id)
	sink(self, rec.id, false)
	place(self, rec.id, sx, sz)
	local hx, hz = HospitalScene.behind(sx, sz, first[1], first[2], HospitalScene.HEAD)
	sink(self, crew, false)
	place(self, crew, hx, hz)
	wheelLeg(self, rec)
	return true
end

-- the patient is in the bed: moved across from the stretcher, the treatment starts, the crew member walks back to the
-- bay and a nurse comes
local function wheelDone(self: Service, rec: Record)
	rec.wheel = nil
	local layout = self.layout
	local bed = layout and layout.beds[self.hospital:bedOf(rec.id) or 0]
	if layout and bed and rec.case.state == "treated" then
		place(self, rec.id, bed.x, bed.z)
		local face = HospitalLayout.bedFace(layout, bed)
		order(self, rec.id, { mode = "down", faceX = face[1], faceZ = face[2] })
		callNurse(self, rec, bed)
		settled(self, rec)
	end
	self.hospital:settle(rec.id, self.now)
	if rec.crew then
		setAct(self, rec.crew, nil)
		freeCrew(self, rec, true) -- (on foot from here: their round takes them back to the bay by the town's way)
	end
end

local function stepWheel(self: Service, rec: Record)
	local w = rec.wheel
	if w == nil then
		return
	end
	if rec.case.state ~= "treated" or rec.crew == nil or self.now >= w.deadline then
		wheelDone(self, rec) -- (over: a player took the crew member, they were bitten, or it took too long)
		return
	end
	local ev = HospitalScene.step(w, self.now, directiveDone(self, rec.id))
	local crew = rec.crew
	if ev == "pause" and crew then
		-- (D55: behind the ambulance in the bay, and at the triage desk: the crew hands over on the radio)
		setAct(self, crew, "radio", planFor(self, rec))
	elseif ev == "leg" and crew then
		setAct(self, crew, nil)
	end
	if ev == "leg" then
		wheelLeg(self, rec)
	elseif ev == "bed" then
		wheelDone(self, rec)
	end
end

-- D55: the player's controls back (opts.ward off), and the haze off their screen
local function unward(self: Service, rec: Record)
	if not rec.warded and not self.warded[rec.id] then
		return
	end
	rec.warded = false
	self.warded[rec.id] = nil
	if self.wardFn then
		pcall(self.wardFn, rec.id, false)
	end
end

-- Everything that is being done for this patient stops: the crowd goes, the ambulance is let go (or
-- the request dropped), the crew is free, the bed is free, the body is in sight and under no order.
-- The case itself is untouched (the caller decides what the person does next).
local function standDown(self: Service, rec: Record)
	closeScene(self, rec.id)
	dropAmbulance(self, rec)
	rec.wheel = nil
	freeCrew(self, rec)
	releaseNurse(self, rec)
	releaseVisit(self, rec)
	clearBedside(self, rec)
	setAct(self, rec.id, nil)
	unward(self, rec)
	self.hospital:discharge(rec.id)
	sink(self, rec.id, false)
	rec.toBed = false
	rec.stage = nil
	rec.stop = nil
	rec.route, rec.routeLen = nil, nil
	order(self, rec.id, {})
	self._stats.stoodDown += 1
end

-- effects ----------------------------------------------------------------------------------------

local function flee(self: Service, rec: Record)
	local a = actorOf(self, rec.id)
	local biter = if rec.biter then actorOf(self, rec.biter) else nil
	if a == nil or biter == nil or not isAI(self, rec.id) then
		return
	end
	local brain = self.world.brains[rec.id] :: any
	if brain == nil then
		return
	end
	if rec.case.state == "walkin" then
		return -- bitten again on the way to the hospital: they shout and keep walking in
	end
	if brain.kind == "Pedestrian" then
		brain:onEvent({ type = "bitten", threat = biter, override = true })
		if brain.state == "rejoin" then
			-- bitten off their lane (in a crowd, on a walk across open ground): the brain would only
			-- walk them back to the pavement at a stroll, so they get the run of a person with no lane
			-- first, and find the pavement after it
			runFrom(self, rec.id, biter)
		end
		return
	end
	-- Staff and officers have no lane: a short run (runWay), then back to their round. Someone bitten
	-- far from that round (a paramedic at a scene, anyone on the walk home from the hospital) is not
	-- handed back to the brain there: it knows only the straight line home, through whatever stands
	-- in between. They stop where the run ends and stepCase walks them back by a real way.
	local points = brain.points
	local far = type(points) == "table" and #points > 0 and offRound(points, a.x, a.z) > InfectionService.STRAY
	if not runFrom(self, rec.id, biter, if far then "stand" else nil) and far then
		order(self, rec.id, { mode = "hold", x = a.x, z = a.z, speed = 1 }) -- no room to run: wait here
	end
	rec.strayed = far
end

-- Where a cured person goes: the hospital's own people, the crews, officers and shop staff back to
-- their post (the first point of their round), a townsperson back to where they were bitten (to the
-- pavement beside it when there is one, so the walk ends on their lane).
local function homeOf(self: Service, rec: Record): (number, number)
	local brain = self.world.brains[rec.id] :: any
	if brain and brain.kind ~= "Pedestrian" then
		local post = brain.points and brain.points[1]
		if post then
			return post[1], post[2]
		end
		return rec.home[1], rec.home[2]
	end
	local hx, hz = rec.home[1], rec.home[2]
	local nav = self.world.nav
	local bx, bz, bestD = hx, hz, InfectionService.HOME_SNAP ^ 2
	if nav then
		for _, s in nav.strips do
			local sx, sz
			if s.axis == "z" then
				sx, sz = s.coord, math.clamp(hz, s.min, s.max)
			else
				sx, sz = math.clamp(hx, s.min, s.max), s.coord
			end
			local d = (sx - hx) ^ 2 + (sz - hz) ^ 2
			if d < bestD then
				bx, bz, bestD = sx, sz, d
			end
		end
	end
	return bx, bz
end

-- The walk from a bed to (hx, hz): out through the ward door and the front door, then the way a
-- walk-in comes, backwards (the pavements), or across the open ground round the buildings. nil when
-- there is no way on foot (beyond the river; a search over its budget).
local function wayHome(
	self: Service,
	layout: any,
	bed: any,
	hx: number,
	hz: number,
	from: { number }?
): ({ { number } }?, number)
	-- (`from`: where the person stands when it is not their bed: discharged on the way to it, the walk starts there)
	local fx, fz = bed.x, bed.z
	local atBed = true
	if
		from
		and (from[1] - bed.x) ^ 2 + (from[2] - bed.z) ^ 2 > 4
		and HospitalLayout.contains(layout, from[1], from[2])
	then
		fx, fz, atBed = from[1], from[2], false
	end
	if HospitalLayout.contains(layout, hx, hz) then
		-- the hospital's own people: back to their post along the lanes (the aisles, the ward doors)
		local points = HospitalLayout.walk(layout, fx, fz, hx, hz)
		return points, MedicalRoute.length(points)
	end
	local points = if atBed
		then HospitalLayout.pathOut(layout, bed)
		else HospitalLayout.walk(layout, fx, fz, layout.entrance[1], layout.entrance[2])
	if not atBed then
		table.insert(points, { layout.outside[1], layout.outside[2] })
	end
	local out = layout.outside
	local back = self:sidewalkRoute(hx, hz)
	if back then
		for i = #back - 1, 1, -1 do
			table.insert(points, back[i])
		end
		table.insert(points, { hx, hz })
	else
		local way = footWay(self, out[1], out[2], hx, hz, { maxLength = self.params.walkInMaxDist })
		if way == nil then
			return nil, 0
		end
		for _, p in way do
			table.insert(points, p)
		end
	end
	return points, MedicalRoute.length(points)
end

-- The walk from (x, z) back to a post at (hx, hz) for someone the brain must not walk home itself
-- (it goes in a straight line): to the hospital and its ambulance bay the way a walk-in comes (the
-- pavements, or round the buildings), anywhere else across the open ground round the buildings. nil
-- when there is no way on foot.
local function wayBack(self: Service, x: number, z: number, hx: number, hz: number): { { number } }?
	local layout = self.layout
	if layout and HospitalLayout.contains(layout, hx, hz, InfectionService.GROUNDS) then
		local way = self:walkRoute(x, z)
		if way == nil then
			return nil
		end
		if HospitalLayout.contains(layout, hx, hz) then
			-- the hospital's own people: in through the door, then along the lanes to their post
			local last = way[#way] or { x, z }
			for _, p in HospitalLayout.walk(layout, last[1], last[2], hx, hz) do
				pushPoint(way, p[1], p[2])
			end
			return way
		end
		-- the ambulance bay is outside: to the spot in front of the door, not through it
		local door = way[#way]
		if door and math.abs(door[1] - layout.entrance[1]) + math.abs(door[2] - layout.entrance[2]) < 0.75 then
			way[#way] = nil
		end
		local last = way[#way] or { x, z }
		if not clearLine(self, last[1], last[2], hx, hz) then
			return nil
		end
		pushPoint(way, hx, hz)
		return way
	end
	return (footWay(self, x, z, hx, hz, { maxLength = self.params.walkInMaxDist }))
end

-- D55: a walk home from where a cured person stands: out of the hospital by its lanes and its door when inside, then
-- the way a walk-in comes, backwards (the pavements), or across the open ground round the buildings
local function wayHomeFrom(self: Service, x: number, z: number, hx: number, hz: number): ({ { number } }?, number)
	local layout = self.layout
	if layout == nil then
		return nil, 0
	end
	local points: { { number } } = {}
	local fx, fz = x, z
	if HospitalLayout.contains(layout, x, z) then
		if HospitalLayout.contains(layout, hx, hz) then
			local inside = HospitalLayout.walk(layout, x, z, hx, hz)
			return inside, MedicalRoute.length(inside)
		end
		for _, p in HospitalLayout.walk(layout, x, z, layout.entrance[1], layout.entrance[2]) do
			pushPoint(points, p[1], p[2])
		end
		pushPoint(points, layout.outside[1], layout.outside[2])
		fx, fz = layout.outside[1], layout.outside[2]
	end
	local back = self:sidewalkRoute(hx, hz)
	if back then
		for i = #back - 1, 1, -1 do
			pushPoint(points, back[i][1], back[i][2])
		end
		pushPoint(points, hx, hz)
	else
		local way = footWay(self, fx, fz, hx, hz, { maxLength = self.params.walkInMaxDist })
		if way == nil then
			return nil, 0
		end
		for _, p in way do
			pushPoint(points, p[1], p[2])
		end
	end
	return points, FootPath.length(x, z, points)
end

-- D55: up out of the bed (it is free for the next patient) and walked out to the front door in story.discharge
-- seconds, the nurse a step behind
local function dischargeWalk(self: Service, rec: Record)
	local id = rec.id
	local layout = self.layout
	local bed = layout and layout.beds[rec.bedIndex or self.hospital:bedOf(id) or 0]
	self.hospital:discharge(id)
	clearBedside(self, rec)
	setAct(self, id, nil)
	releaseVisit(self, rec)
	sink(self, id, false)
	if layout == nil or bed == nil then
		return
	end
	local a = actorOf(self, id)
	local points = HospitalLayout.pathOut(layout, bed)
	if a == nil or #points == 0 then
		return
	end
	local story = self.params.story
	local secs = if story then story.phases.discharge else 12
	local len = FootPath.length(a.x, a.z, points)
	-- (no faster than a brisk walk: the walk clip's top, below the run)
	local speed = math.clamp(len / math.max(1, secs - 1), 3, InfectionService.WALK_OUT_MAX)
	order(self, id, { mode = "route", points = points, speed = speed, after = "stand" })
	local nurse = rec.nurse
	local n = if nurse then actorOf(self, nurse) else nil
	if nurse and n then
		local trail = { { a.x, a.z } }
		for _, p in points do
			table.insert(trail, p)
		end
		order(self, nurse, {
			mode = "route",
			points = HospitalScene.trimEnd(trail, 2.5),
			speed = speed,
			after = "stand",
			tight = true,
		})
	end
end

-- D55: at the front door: the story is over. The nurse goes back in to the round; a computer-run person walks home (a
-- player along for the ride gets their controls back: the "unward" that follows)
local function releaseAtDoor(self: Service, rec: Record)
	local id = rec.id
	releaseNurse(self, rec)
	releaseVisit(self, rec)
	clearBedside(self, rec)
	setAct(self, id, nil)
	self.hospital:discharge(id)
	sink(self, id, false)
	if rec.warded or not isAI(self, id) then
		return
	end
	local a = actorOf(self, id)
	if a == nil then
		return
	end
	local hx, hz = homeOf(self, rec)
	local points, len = wayHomeFrom(self, a.x, a.z, hx, hz)
	if points and #points > 0 then
		order(self, id, { mode = "route", points = points, speed = self.tun.dischargeSpeed, after = "stand" })
		self.leaving[id] =
			{ home = { hx, hz }, deadline = self.now + len / self.tun.dischargeSpeed * 1.5 + 60, away = false }
	else
		order(self, id, { mode = "hidden" })
		sink(self, id, true)
		self.setPossessable(id, false)
		self.leaving[id] = { home = { hx, hz }, deadline = self.now + InfectionService.AWAY_SECS, away = true }
	end
end

local function apply(self: Service, rec: Record, effect: any)
	local kind = effect.kind
	local id = rec.id
	if kind == "flee" then
		flee(self, rec)
	elseif kind == "say" then
		if effect.situation == "crew" then
			if rec.crew then
				say(self, rec.crew, "crew", true)
				setAct(self, rec.crew, "pulse", planFor(self, rec)) -- (D55: down beside them, the pulse at the wrist)
			end
		else
			say(self, id, effect.situation, effect.force)
			if effect.situation == "symptoms" and effect.force then
				tellBiter(self, rec, "victimSick")
			end
		end
	elseif kind == "toast" then
		toast(self, id, effect.key)
	elseif kind == "collapse" then
		openScene(self, rec)
		tellBiter(self, rec, "victimDown")
	elseif kind == "call" then
		rec.amb = "queued"
		if table.find(self.queue, id) == nil then
			table.insert(self.queue, id)
		end
	elseif kind == "crewOut" then
		-- the crew member steps out of the ambulance on the patient's side and walks over
		local a, crew, path, from = actorOf(self, id), rec.crew, rec.crewPath, rec.crewFrom
		if a and crew and path and from then
			sink(self, crew, false)
			if not rec.virtual then
				local first = path[1]
				local dx, dz = first[1] - from[1], first[2] - from[2]
				local m = math.max(0.01, math.sqrt(dx * dx + dz * dz))
				local out = math.min(5, m)
				place(self, crew, from[1] + dx / m * out, from[2] + dz / m * out)
			end
			order(self, crew, {
				mode = "route",
				points = stopShort(from[1], from[2], path, InfectionService.KNEEL_AT),
				speed = rec.crewLen / math.max(1, rec.crewSecs),
				after = "stand",
				exact = true, -- (D46: kneeling at arm's length, not up to Directive.REACH further off)
				faceX = a.x,
				faceZ = a.z,
				act = "kneel", -- (down beside the patient once there)
			})
		end
	elseif kind == "stretcher" then
		if rec.crew then
			setAct(self, rec.crew, nil)
		end
		onStretcher(self, rec)
	elseif kind == "carry" then
		-- the patient is wheeled to the ambulance on the stretcher by the crew member, at the crew's pace, back the way
		-- the crew came (with no crew member they walk it on their own feet: Med "carried", publish)
		local a, crew, path, from = actorOf(self, id), rec.crew, rec.crewPath, rec.crewFrom
		closeScene(self, id)
		if a and path and from then
			local back: { { number } } = {}
			for i = #path - 1, 1, -1 do
				table.insert(back, path[i])
			end
			table.insert(back, { from[1], from[2] })
			local speed = rec.crewLen / math.max(1, rec.crewSecs)
			local route = stopShort(a.x, a.z, back, 5)
			order(self, id, { mode = "route", points = route, speed = speed, after = "stand" })
			local c = if crew then actorOf(self, crew) else nil
			if crew and c then
				-- at the head end of the stretcher (onStretcher): pushing it, HEAD behind, on the same way
				local trail = { { a.x, a.z } }
				for _, p in route do
					table.insert(trail, p)
				end
				order(self, crew, {
					mode = "route",
					points = HospitalScene.trimEnd(trail, HospitalScene.HEAD),
					speed = speed,
					after = "stand",
				})
			end
		end
	elseif kind == "load" then
		-- the patient and the crew go out of sight beside the ambulance now; it pulls away a moment
		-- later (stepCase). Let go in the same tick, it was turned round on the far side of the road
		-- in the very frame the two people vanished.
		hidePatient(self, rec)
		if rec.amb == "doctor" then
			rec.aboard = true -- (D30: in the doctor's ambulance; the doctor drives it in)
		else
			if rec.amb == "assigned" and onTrip(rec) then
				rec.lingerUntil = self.now + InfectionService.LOAD_LINGER
			end
			rec.amb = "returning"
		end
	elseif kind == "abandon" then
		self._stats.abandoned += 1
		hidePatient(self, rec)
		dropAmbulance(self, rec)
		freeCrew(self, rec)
	elseif kind == "standDown" then
		standDown(self, rec)
	elseif kind == "walkIn" then
		if rec.route then
			self._stats.walkIns += 1
			order(
				self,
				id,
				{ mode = "route", points = rec.route, speed = self.tun.walkInSpeed, stagger = true, after = "stand" }
			)
		end
	elseif kind == "resume" then
		order(self, id, {})
	elseif kind == "arrive" then
		self.hospital:admit(id, self.now)
		if effect.by == "walk" and self.layout then
			-- to the check-in spot along the hospital's lanes (in at the door, never through the wall
			-- beside it or across the waiting room's seats)
			local r = self.layout.reception
			local a = actorOf(self, id)
			local points = if a then HospitalLayout.walk(self.layout, a.x, a.z, r[1], r[2]) else {}
			if #points == 0 then
				points = { { r[1], r[2] } }
			end
			order(self, id, { mode = "route", points = points, speed = self.tun.walkInSpeed, after = "stand" })
		end
	elseif kind == "bed" then
		local layout = self.layout
		local bed = layout and layout.beds[self.hospital:bedOf(id) or 0]
		if layout and bed then
			if rec.case.arrival == "ambulance" then
				if not wheelIn(self, rec, layout, bed) then
					-- (no crew came in with them, or no way from the bay: in the bed from out of sight). A crew member
					-- kept at the bay for the wheel-in is let go; one still riding home in the ambulance (taken in on
					-- the transit clock) is let go when it is parked, as before
					if rec.crew and rec.amb ~= "returning" then
						freeCrew(self, rec)
					end
					sink(self, id, false)
					place(self, id, bed.x, bed.z)
					local face = HospitalLayout.bedFace(layout, bed)
					order(self, id, { mode = "down", faceX = face[1], faceZ = face[2] })
					callNurse(self, rec, bed)
					settled(self, rec)
				end
			else
				rec.toBed = true
				self.hospital:moving(id) -- (the treatment starts when they are in the bed)
				local a = actorOf(self, id)
				local points = HospitalLayout.pathIn(layout, bed)
				if a and HospitalLayout.contains(layout, a.x, a.z) then
					-- already through the door (one of the hospital's own people, or walked in): along the lanes from
					-- where they stand to the bed's way, never straight across the rooms to it
					table.remove(points, 1)
					local first = points[1]
					if first then
						local lead = HospitalLayout.walk(layout, a.x, a.z, first[1], first[2])
						for i = 2, #points do
							table.insert(lead, points[i])
						end
						points = lead
					end
				end
				order(self, id, { mode = "route", points = points, speed = self.tun.walkInSpeed, after = "stand" })
				-- (a walk that overruns, it never should, ends in the bed all the same: the treatment waits for it)
				local from = if a then { a.x, a.z } else points[1]
				local way = if from then { from } else {}
				for _, p in points do
					table.insert(way, p)
				end
				rec.toBedUntil = self.now + MedicalRoute.length(way) / self.tun.walkInSpeed * 1.6 + 30
				local story = self.params.story
				if story then
					rec.toBedUntil = math.min(rec.toBedUntil, self.now + story.wheelMax - 2) -- (D55: as the wheel-in)
				end
			end
		else
			sink(self, id, false)
		end
		rec.bedIndex = self.hospital:bedOf(id)
		if rec.warded then
			toast(self, id, "inBed")
		end
	elseif kind == "cure" then
		local a = actorOf(self, id)
		if a then
			a.infected = nil
		end
		if not rec.case.selfTreat then
			self.setAttr(id, "CuredAt", self.serverTime()) -- (the cure moment in the bed: MedicalView's glow)
		end
		self._stats.cured += 1
		tellBiter(self, rec, "victimCured")
		releaseVisit(self, rec)
		if rec.warded then
			toast(self, id, "recovered")
		end
	elseif kind == "discharge" and self.params.story ~= nil then
		dischargeWalk(self, rec)
	elseif kind == "release" then
		releaseAtDoor(self, rec)
	elseif kind == "unward" then
		unward(self, rec)
		toast(self, id, "release")
	elseif kind == "discharge" then
		releaseNurse(self, rec)
		local layout = self.layout
		local bed = layout and layout.beds[self.hospital:bedOf(id) or 0]
		self.hospital:discharge(id)
		sink(self, id, false)
		if layout and bed and isAI(self, id) then
			local hx, hz = homeOf(self, rec)
			local a = actorOf(self, id)
			local points, len = wayHome(self, layout, bed, hx, hz, if a then { a.x, a.z } else nil)
			if points then
				order(self, id, { mode = "route", points = points, speed = self.tun.dischargeSpeed, after = "stand" })
				-- a walk that overruns (it never should) ends at home all the same
				self.leaving[id] = {
					home = { hx, hz },
					deadline = self.now + len / self.tun.dischargeSpeed * 1.5 + 60,
					away = false,
				}
			else
				-- no way home on foot (beyond the river): out of sight from the bed, and home a moment
				-- later; never walked out to the front door to vanish there in plain view
				order(self, id, { mode = "hidden" })
				sink(self, id, true)
				self.setPossessable(id, false)
				self.leaving[id] = { home = { hx, hz }, deadline = self.now + InfectionService.AWAY_SECS, away = true }
			end
		else
			order(self, id, {})
		end
	end
end

-- D55: the haze on the body of a player who holds it (Infection/Delirium; the times in server time), written only when
-- it changes; taken off once nobody holds it
local HAZE_ATTRS = { "HazeFrom", "HazeTo", "HazeT0", "HazeT1", "HazePhase", "Ward" }
local function publishHaze(self: Service, rec: Record)
	local held = rec.warded or self.heldBy(rec.id) == "player"
	if not held then
		if rec.haze ~= nil then
			rec.haze = nil
			for _, name in HAZE_ATTRS do
				self.setAttr(rec.id, name, nil)
			end
		end
		return
	end
	local r = Delirium.ramp(rec.case, self.now)
	if Delirium.same(r, rec.haze) then
		return
	end
	rec.haze = r
	local off = self.serverTime() - self.now
	local t0 = math.clamp(r.t0, self.now - 1e5, self.now + 1e5)
	local t1 = math.clamp(r.t1, t0, t0 + 1e5)
	self.setAttr(rec.id, "HazeFrom", r.from)
	self.setAttr(rec.id, "HazeTo", r.to)
	self.setAttr(rec.id, "HazeT0", t0 + off)
	self.setAttr(rec.id, "HazeT1", t1 + off)
	self.setAttr(rec.id, "HazePhase", r.phase)
	self.setAttr(rec.id, "Ward", if r.locked then true else nil)
end

-- D55: the patient's own act: the plan's on the ground (from when they went down), lying back in the bed, sitting up
-- once cured
local VICTIM_ACT: { [string]: boolean } = { down = true, scene = true, enroute = true, approach = true, assess = true }
local function publishAct(self: Service, rec: Record)
	local case = rec.case
	local st = case.state
	local act: string? = nil
	if VICTIM_ACT[st] and rec.downAt then
		act = SceneActs.victimAt(planFor(self, rec), self.now - (rec.downAt :: number))
	elseif st == "treated" and not case.selfTreat and rec.wheel == nil and not rec.toBed then
		act = "restBed"
	elseif st == "recovering" then
		act = "sitUp"
	end
	setAct(self, rec.id, act, rec.plan)
end

-- the Med attribute and the possessable flag follow the case, written only on change
local function publish(self: Service, rec: Record)
	local med = InfectionRules.tell(rec.case)
	if rec.toBed and med == "treated" then
		med = "symptomatic" -- a walk-in is posed as a patient once they reach the bed
	elseif rec.wheel and med == "treated" then
		med = "stretcher" -- wheeled in on the stretcher; posed in the bed once there
	elseif med == "stretcher" and rec.crew == nil then
		-- nobody to wheel it (the paramedic was bitten at the scene, or a doctor's call): on the ground until they get
		-- up and walk to the ambulance on their own feet, as before the stretcher
		med = if rec.case.state == "loading" then "down" else "carried"
	end
	if med ~= rec.med then
		rec.med = med
		self.setAttr(rec.id, "Med", med)
	end
	publishAct(self, rec)
	publishHaze(self, rec)
	-- (a cured person out of sight for the trip home is nobody's to play until they are there: the
	-- body is under the ward, and a player handed it would start there. `arrived` gives the flag back)
	local l = self.leaving[rec.id]
	local possessable = InfectionRules.possessable(rec.case) and not (l ~= nil and l.away)
	if possessable ~= rec.possessable then
		rec.possessable = possessable
		self.setPossessable(rec.id, possessable)
	end
end

local function remove(self: Service, rec: Record)
	closeScene(self, rec.id)
	dropAmbulance(self, rec)
	rec.wheel = nil
	freeCrew(self, rec)
	releaseNurse(self, rec)
	releaseVisit(self, rec)
	clearBedside(self, rec)
	setAct(self, rec.id, nil)
	unward(self, rec)
	if rec.haze ~= nil then
		rec.haze = nil
		for _, name in HAZE_ATTRS do
			self.setAttr(rec.id, name, nil)
		end
	end
	self.acts[rec.id] = nil
	self.records[rec.id] = nil
	local i = table.find(self.order, rec.id)
	if i then
		table.remove(self.order, i)
	end
	if rec.med ~= nil then
		self.setAttr(rec.id, "Med", nil)
	end
	local l = self.leaving[rec.id]
	if not rec.possessable and not (l ~= nil and l.away) then
		self.setPossessable(rec.id, true)
	end
end

local function factsFor(self: Service, rec: Record): any
	local inputs = rec.inputs
	local a = actorOf(self, rec.id)
	local layout = self.layout
	local case = rec.case
	inputs.controller = self.controllerOf(rec.id)
	if a and layout then
		inputs.nearHospital = HospitalLayout.contains(layout, a.x, a.z, InfectionService.GROUNDS)
		inputs.atEntrance = HospitalLayout.contains(layout, a.x, a.z)
			or HospitalLayout.nearEntrance(layout, a.x, a.z, self.tun.admitRadius)
	else
		inputs.nearHospital, inputs.atEntrance = false, false
	end
	-- nobody sits down in the road: a collapse that is due waits for the kerb (InfectionRules)
	inputs.onRoad = a ~= nil
		and (case.state == "bitten" or case.state == "symptomatic" or case.state == "walkin")
		and MedicalRoute.onRoad(self.roads, a.x, a.z, InfectionService.ROAD_PAD)
	-- the walk-in route is worked out once, at the moment the symptomatic person decides
	inputs.routeLen = nil
	local deciding = (case.state == "symptomatic" and self.now >= case.untilT and not case.falling)
		or (case.state == "treated" and case.selfTreat) -- let go by a player inside the hospital
	if deciding and inputs.controller == "ai" and a then
		local route, len = self:walkRoute(a.x, a.z)
		rec.route, rec.routeLen = route, if route then len else nil
		inputs.routeLen = rec.routeLen
	end
	if rec.amb == "doctor" and not rec.aboard and (case.state == "scene" or case.state == "enroute") then
		-- D30: the doctor's ambulance is on its way: the patient is not given up on meanwhile (if the doctor lets the
		-- call go, the computer's ambulance gets its full time from then)
		case.deadline = self.now + self.params.ambulanceTimeoutSecs
	end
	inputs.ambulance = ambulanceFact(rec)
	if inputs.ambulance == "arrived" and (case.state == "scene" or case.state == "enroute") then
		inputs.crewSecs = crewTime(self, rec)
	end
	inputs.hospital = self.hospital:stateOf(rec.id)
	return inputs
end

-- D55: the forced sit takes the body from its player's controls (opts.ward): false when it could not be
local function wardOn(self: Service, rec: Record): boolean
	local fn = self.wardFn
	if fn == nil or self.heldBy(rec.id) == "ai" then
		return false
	end
	local ok, done = pcall(fn, rec.id, true)
	if not ok or done ~= true then
		return false
	end
	rec.warded = true
	self.warded[rec.id] = true
	self._stats.wards += 1
	return true
end

local function stepCase(self: Service, rec: Record)
	local a = actorOf(self, rec.id)
	if a == nil or self.world.brains[rec.id] == nil then
		-- the body is out of the world: everything round the case is let go and the case waits. When
		-- the body is back the person is on their feet, infected, with the symptoms showing.
		if not rec.gone then
			rec.gone = true
			standDown(self, rec)
			if not rec.case.infected then
				-- (D55: cured already, sitting up or on the way out: the story is over)
				rec.case.state = "released"
				remove(self, rec)
				return
			end
			if InfectionRules.isPatient(rec.case) or rec.case.state == "walkin" then
				InfectionRules.standUp(rec.case, self.now)
			end
		end
		return
	end
	if rec.gone then
		rec.gone = false
		a.infected = true
	end
	if self.away(rec.id) then
		-- riding the sky lift or seated at the Lookout (Server/Rides/SkyLiftService): nobody collapses in a
		-- cabin; the case waits for the platform
		return
	end
	checkAmbulance(self, rec)
	if rec.amb == "doctor" and rec.doctorUntil and self.now >= rec.doctorUntil then
		releaseDoctor(self, rec) -- (D30: never a doctor's for ever)
	end
	if rec.lingerUntil and self.now >= rec.lingerUntil then
		rec.lingerUntil = nil
		if onTrip(rec) then
			self.traffic:releaseResponder(rec.vehicle)
		end
	end
	local inputs = factsFor(self, rec)
	local effects = InfectionRules.advance(rec.case, self.now, inputs, self.rand, self.params)
	for _, e in effects do
		if e.kind == "ward" and not wardOn(self, rec) then
			-- (D55: the body could not be taken from its player: no forced sit, the person stays on their feet, still
			-- infected, as a held person always did; the haze stays at its peak until the hospital)
			InfectionRules.standUp(rec.case, self.now)
			rec.case.peakAt = math.huge
			rec.case.symptomsAt = self.now
			break
		end
		apply(self, rec, e)
	end
	if rec.amb == "doctor" then
		local st = rec.case.state
		if not (st == "scene" or st == "enroute" or st == "transit") then
			-- (D30: in the hospital's care now, or on their feet: the doctor's call is over)
			rec.amb, rec.aboard, rec.doctorUntil = "none", false, nil
		end
	end
	-- (asked again: D55's forced sit, just applied, made the body the computer's)
	if self.controllerOf(rec.id) == "player" then
		-- A body a player holds is under no order. One given just before the hand-over (the run of a
		-- bitten officer, a walk back) would wait in the brain and carry on when the player lets go:
		-- a sprint in a straight line from wherever that is to where the order pointed.
		local brain = self.world.brains[rec.id] :: any
		if brain.directive and brain.directive.mode ~= nil then
			order(self, rec.id, {})
		end
		rec.strayed = false
	elseif rec.strayed then
		-- staff bitten far from their round (see flee): when the run is over they walk back to their
		-- post by a real way, at a walk; with no way they wait where they are for what their own case
		-- does next (the walk in, or the collapse)
		local state = rec.case.state
		if state ~= "bitten" and state ~= "incubating" then
			rec.strayed = false
		elseif state == "incubating" and directiveDone(self, rec.id) then
			rec.strayed = false
			local hx, hz = homeOf(self, rec)
			local way = wayBack(self, a.x, a.z, hx, hz)
			if way then
				order(self, rec.id, { mode = "route", points = way, speed = self.tun.dischargeSpeed })
			end
		end
	end
	-- a walk-in who has reached the bed sits down as a patient
	if rec.toBed and (directiveDone(self, rec.id) or self.now >= rec.toBedUntil) then
		rec.toBed = false
		local layout = self.layout
		local bed = layout and layout.beds[self.hospital:bedOf(rec.id) or 0]
		if layout and bed and rec.case.state == "treated" then
			place(self, rec.id, bed.x, bed.z)
			local face = HospitalLayout.bedFace(layout, bed)
			order(self, rec.id, { mode = "down", faceX = face[1], faceZ = face[2] })
			callNurse(self, rec, bed) -- (D46: a walk-in in the bed has a nurse at the bedside too)
			settled(self, rec)
		end
		self.hospital:settle(rec.id, self.now)
	end
	-- D46: the wheel-in (the crew pushing the stretcher from the bay to the bed), and the nurse at the bedside
	if rec.wheel then
		stepWheel(self, rec)
	end
	stepNurse(self, rec)
	stepDoctor(self, rec) -- (D55)
	stepHelper(self, rec)
	-- the ambulance is parked again: the crew member is back at the bay, and the record forgets the
	-- vehicle (it may go out for someone else from now on)
	if rec.amb == "returning" and ambulanceFact(rec) == "home" then
		-- (D46: where it parked, for the wheel-in; the crew member who rode in stays with a patient whose bed is
		-- free, to wheel them in on the next step, and is let go at the bed)
		local v = rec.vehicle
		rec.bay = if v and not rec.virtual then { v.x, v.z, v.yaw or 0 } else nil
		local wheeling = rec.wheel ~= nil
			or (
				rec.case.state == "admitted"
				and rec.case.arrival == "ambulance"
				and rec.bay ~= nil
				and self.hospital:stateOf(rec.id) == "bed"
			)
		if not wheeling then
			freeCrew(self, rec)
		end
		rec.vehicle = nil
		rec.trip = nil
		rec.virtual = false
		rec.amb = "none"
	end
	-- a patient the case says is in the hospital's care is always on the hospital's list (it never
	-- should be otherwise): a case must not wait for a bed nobody is keeping for it
	local state = rec.case.state
	if
		(state == "admitted" or (state == "treated" and not rec.case.selfTreat))
		and self.hospital:stateOf(rec.id) == "none"
	then
		self.hospital:admit(rec.id, self.now)
	end
	publish(self, rec)
	if InfectionRules.closed(rec.case) then
		remove(self, rec)
	end
end

-- A case whose step failed: whatever was half done is undone and the person is put back on their
-- feet, still infected, to go through it again a little later (longer after every failure). Each
-- part is on its own so a second failure cannot stop the next part.
local function recover(self: Service, rec: Record)
	rec.faults += 1
	if InfectionRules.closed(rec.case) or not InfectionRules.isInfected(rec.case) then
		pcall(remove, self, rec) -- the cure had happened: only the tidying up failed
		return
	end
	pcall(standDown, self, rec)
	pcall(function()
		InfectionRules.standUp(rec.case, self.now)
		rec.case.untilT = self.now + InfectionService.RETRY_SECS * rec.faults
	end)
	pcall(publish, self, rec)
end

-- a cured person is back in their own life: in sight, under no order, anyone's to play
local function arrived(self: Service, id: number, away: boolean)
	self.leaving[id] = nil
	if away then
		sink(self, id, false)
		self.setPossessable(id, true)
	end
	order(self, id, {})
end

-- cured people on their way home: when the walk is done (or its time is up) they are home
local function stepLeaving(self: Service)
	for id, l in self.leaving do
		if not isAI(self, id) or actorOf(self, id) == nil then
			arrived(self, id, l.away)
		elseif l.away then
			if self.now >= l.deadline then
				place(self, id, l.home[1], l.home[2])
				arrived(self, id, true)
			end
		elseif directiveDone(self, id) or self.now >= l.deadline then
			if not directiveDone(self, id) then
				place(self, id, l.home[1], l.home[2])
			end
			arrived(self, id, false)
		end
	end
end

-- public -----------------------------------------------------------------------------------------

-- the people close to a bite (humans_actors §7.3): they run; the nearest few say what they saw
local function alarmWitnesses(self: Service, victimId: number, a: any, biter: any)
	local r = self.tun.witnessRadius
	local near = {}
	for _, o in self.world.actors do
		if o.species == "human" and o.id ~= victimId and self.records[o.id] == nil and self.busy[o.id] == nil then
			local d2 = (o.x - a.x) ^ 2 + (o.z - a.z) ^ 2
			if d2 <= r * r and isAI(self, o.id) then
				table.insert(near, { id = o.id, d = d2 })
			end
		end
	end
	table.sort(near, function(p, q)
		if p.d ~= q.d then
			return p.d < q.d
		end
		return p.id < q.id
	end)
	for i, w in near do
		local brain = self.world.brains[w.id] :: any
		if brain and brain.kind == "Pedestrian" and self.leaving[w.id] == nil then
			brain:onEvent({ type = "witness", threat = biter, alert = 10 })
		end
		if i <= 3 then
			say(self, w.id, "witness", false)
		end
	end
end

-- bite(victimId, biterId?, by?): the rodent bit this person. True when a new infection began (false
-- for a second bite on someone already infected, who just runs and shouts again, for a patient, and
-- for a rider). `by` names who was playing the biter (what `driverOf` returns for them): the news
-- about this victim is theirs alone.
function InfectionService.bite(self: Service, victimId: number, biterId: number?, by: any?): boolean
	local a = actorOf(self, victimId)
	if a == nil or a.species ~= "human" then
		return false
	end
	self._stats.bites += 1
	local biter = if biterId then actorOf(self, biterId) else nil
	if a.post == "rider" then
		-- A cyclist or motorcyclist is never a patient. Their body is a rider built onto a bike: it
		-- has no joints to sit it down and the bike cannot be left behind, so a collapsed one stayed
		-- bolt upright in the saddle, was walked to the ambulance bike and all, and stood through a
		-- cot. They shout and ride off; the bite still scores for the rodent (Boot/Game).
		local brain = self.world.brains[victimId] :: any
		if biter and brain and isAI(self, victimId) then
			brain:onEvent({ type = "bitten", threat = biter, override = true })
		end
		say(self, victimId, "bitten", true)
		if biter then
			alarmWitnesses(self, victimId, a, biter)
		end
		return false
	end
	local existing = self.records[victimId]
	if existing then
		if biterId then
			existing.biter, existing.by = biterId, by
		end
		for _, e in InfectionRules.rebite(existing.case, self.now, self.controllerOf(victimId)) do
			apply(self, existing, e)
		end
		return false
	end
	-- whatever the person was doing for someone else's scene, or on the way home, ends here
	if self.leaving[victimId] then
		self.leaving[victimId] = nil
		local brain = self.world.brains[victimId] :: any
		if brain and brain.kind ~= "Pedestrian" then
			order(self, victimId, {}) -- (a Pedestrian drops the walk home itself when it flees)
		end
	end
	if self.busy[victimId] ~= nil then
		for _, rec in self.records do
			if rec.crew == victimId then
				freeCrew(self, rec, true) -- (a patient being wheeled in is put in the bed: stepWheel)
			end
			if rec.nurse == victimId then
				releaseNurse(self, rec)
			end
		end
		releaseBystander(self, victimId)
	end
	local layout = self.layout
	local inputs = {
		controller = self.controllerOf(victimId),
		nearHospital = layout ~= nil and HospitalLayout.contains(layout, a.x, a.z, InfectionService.GROUNDS),
	}
	local case, effects = InfectionRules.newCase(victimId, self.now, inputs, self.rand, self.params)
	local rec: Record = {
		id = victimId,
		case = case,
		inputs = inputs,
		biter = biterId,
		by = by,
		home = { a.x, a.z },
		amb = "none",
		aboard = false,
		doctorUntil = nil,
		noDoctor = false,
		vehicle = nil,
		lingerUntil = nil,
		trip = nil,
		virtual = false,
		stage = nil,
		stop = nil,
		crew = nil,
		crewPlanned = false,
		crewSecs = 0,
		crewPath = nil,
		crewFrom = nil,
		crewLen = 0,
		route = nil,
		routeLen = nil,
		toBed = false,
		toBedUntil = 0,
		med = nil,
		possessable = true,
		gone = false,
		faults = 0,
		strayed = false,
		bay = nil,
		wheel = nil,
		nurse = nil,
		nurseSays = nil,
		plan = nil,
		downAt = nil,
		helper = nil,
		helperState = nil,
		helperSpots = nil,
		helperAct = nil,
		nurseFrom = nil,
		doctor = nil,
		doctorFrom = nil,
		doctorDue = nil,
		doctorSaid = false,
		bedIndex = nil,
		warded = false,
		haze = nil,
		drip = false,
		compress = false,
	}
	self.records[victimId] = rec
	table.insert(self.order, victimId)
	a.infected = true
	self._stats.cases += 1
	for _, e in effects do
		apply(self, rec, e)
	end
	if biter then
		alarmWitnesses(self, victimId, a, biter)
	end
	publish(self, rec)
	return true
end

-- onSpotted: a townsperson just saw a squirrel and started to run. Only the Spicy Rodent and infected
-- squirrels are "one of those squirrels"; an ordinary squirrel gets no comment.
function InfectionService.onSpotted(self: Service, observerId: number, threatId: number?)
	local threat = if threatId then actorOf(self, threatId) else nil
	if threat == nil or not (threat.variant == "spicy" or threat.infected == true) then
		return
	end
	if not isAI(self, observerId) or self.busy[observerId] ~= nil then
		return
	end
	local rec = self.records[observerId]
	if rec and InfectionRules.tell(rec.case) ~= nil then
		return -- a patient has other things to say
	end
	say(self, observerId, if self.rand() < InfectionService.SPOT_SPEAK then "spotting" else "fleeing", false)
end

-- step(dt): called every frame by the boot loop; the work happens every TICK seconds. Each part of
-- the tick is contained: a fault in one case, or in the queue, does not stop the others.
function InfectionService.step(self: Service, dt: number)
	self.acc += dt
	if self.acc < InfectionService.TICK then
		return
	end
	self.now += self.acc
	self.acc = 0
	guard(self, "spotted", function()
		for _, ev in TownAI.drainEvents(self.world) do
			if ev.kind == "spotted" then
				self:onSpotted(ev.id, ev.other)
			end
		end
	end)
	for _, id in table.clone(self.order) do
		local rec = self.records[id]
		if rec and not guard(self, "case", stepCase, self, rec) then
			recover(self, rec)
		end
	end
	guard(self, "queue", stepQueue, self)
	guard(self, "hospital", function()
		self.hospital:step(self.now)
	end)
	guard(self, "scenes", stepScenes, self)
	guard(self, "leaving", stepLeaving, self)
end

-- shutdown(): the service is being switched off: every body is let go where it is (in sight, under
-- no order, possessable), every ambulance released, every list emptied. Nobody is cured by it.
function InfectionService.shutdown(self: Service)
	for _, id in table.clone(self.order) do
		local rec = self.records[id]
		if rec then
			pcall(standDown, self, rec)
			pcall(remove, self, rec)
		end
	end
	for id in table.clone(self.busy) do
		self.busy[id] = nil
		pcall(setAct, self, id, nil)
		pcall(sink, self, id, false)
		pcall(order, self, id, {})
		pcall(self.setPossessable, id, true)
	end
	for id, l in table.clone(self.leaving) do
		pcall(arrived, self, id, l.away)
	end
	table.clear(self.records)
	table.clear(self.order)
	table.clear(self.queue)
	table.clear(self.scenes)
end

function InfectionService.isInfected(self: Service, id: number): boolean
	local rec = self.records[id]
	return rec ~= nil and InfectionRules.isInfected(rec.case)
end

-- biteable: may the rodent bite this person now? Not a patient on the ground, in transit or in a bed.
function InfectionService.biteable(self: Service, id: number): boolean
	local rec = self.records[id]
	if rec then
		return InfectionRules.biteable(rec.case)
	end
	local a = actorOf(self, id)
	return a ~= nil and a.species == "human" and (a.lift or 0) == 0
end

-- engaged: is this person part of the sequence now (a case of their own, at a scene in the crowd or the crew, or on the
-- way home after it)? Combat/CombatService leaves such a person out of the duel: their orders are the sequence's.
function InfectionService.engaged(self: Service, id: number): boolean
	return self.records[id] ~= nil or self.busy[id] ~= nil or self.leaving[id] ~= nil
end

function InfectionService.stateOf(self: Service, id: number): string?
	local rec = self.records[id]
	return if rec then rec.case.state else nil
end

-- statusOf: what the status line of the player holding this body should say ("infected",
-- "symptoms", "treating"); nil for a body no player holds, or one that is not infected.
function InfectionService.statusOf(self: Service, id: number): string?
	local rec = self.records[id]
	if rec == nil or self.heldBy(id) ~= "player" then
		return nil
	end
	return InfectionRules.status(rec.case)
end

-- townPercent: infected humans over all humans, in percent.
function InfectionService.townPercent(self: Service): number
	local humans = 0
	for _, a in self.world.actors do
		if a.species == "human" then
			humans += 1
		end
	end
	return InfectionRules.townPercent(#self.order, humans)
end

-- trafficFlags: true for people the emergency vehicles must not stop for: AICarMotor's `hospital`
-- flag, which in v5.4 marks the hospital's own people (staff, the ambulance crew, who work on the
-- very drive the responders start from) and anyone at a scene (the patient on the ground, the crowd
-- round them, the crew at work).
function InfectionService.trafficFlags(self: Service, id: number): boolean
	if self.busy[id] ~= nil then
		return true
	end
	local a = actorOf(self, id)
	if a and (a.post == "hospital_staff" or a.post == "ambulance_crew") then
		return true
	end
	local rec = self.records[id]
	return rec ~= nil and (InfectionRules.atScene(rec.case) or rec.case.state == "transit")
end

-- D30, the doctors (see the header) -------------------------------------------------------------------

-- doctorCase(id): the patient on a doctor's call (where they are, the state, aboard or not); nil once the call is not
-- a doctor's (closed, stood down, in the hospital's care, released).
function InfectionService.doctorCase(
	self: Service,
	id: number
): { state: string, x: number, z: number, aboard: boolean }?
	local rec = self.records[id]
	local a = actorOf(self, id)
	if rec == nil or rec.amb ~= "doctor" or a == nil then
		return nil
	end
	return { state = rec.case.state, x = a.x, z = a.z, aboard = rec.aboard }
end

-- doctorLoad(id): the doctor's ambulance is beside the patient: aboard (true), or nothing (false: not waiting for it).
function InfectionService.doctorLoad(self: Service, id: number): boolean
	local rec = self.records[id]
	if rec == nil or rec.amb ~= "doctor" or rec.aboard then
		return false
	end
	local effects = InfectionRules.pickUp(rec.case, self.now, self.params)
	if #effects == 0 then
		return false
	end
	for _, e in effects do
		apply(self, rec, e)
	end
	publish(self, rec)
	return true
end

-- doctorUnload(id): the doctor stopped at the hospital with the patient aboard: taken in (admitted on the next step,
-- then a bed and the cure). False when nobody is aboard.
function InfectionService.doctorUnload(self: Service, id: number): boolean
	local rec = self.records[id]
	if rec == nil or rec.amb ~= "doctor" or not rec.aboard then
		return false
	end
	rec.amb, rec.aboard, rec.doctorUntil = "none", false, nil
	self._stats.doctorRuns += 1
	return true
end

-- doctorRelease(id): the doctor lets the call go (see the header). Nothing when it is not a doctor's call.
function InfectionService.doctorRelease(self: Service, id: number)
	local rec = self.records[id]
	if rec then
		releaseDoctor(self, rec)
	end
end

function InfectionService.cases(self: Service): { [number]: any }
	local out = {}
	for id, rec in self.records do
		out[id] = rec.case
	end
	return out
end

function InfectionService.stats(self: Service): { [string]: number }
	return self._stats
end

return InfectionService
