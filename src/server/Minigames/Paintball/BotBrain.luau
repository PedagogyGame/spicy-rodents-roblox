--!strict
-- ServerScriptService.Server.Minigames.Paintball.BotBrain
-- One paintball bot's brain (checklist PB-10): what it knows, where it is going, where it is looking
-- and when it pulls the trigger. Pure numbers; Bots (beside this file) owns the list of brains, tells
-- each what was heard, and calls `step` once a server tick. A brain keeps its own exact pose and
-- writes it to the service's table every tick; it never reads its own entry back (the service
-- quantises what it snapshots).
--
-- WHAT A BRAIN DOES IN A TICK, IN ORDER
--   senses   a ball that was heard becomes an ALERT after the reaction time: the bot turns to where
--            it came from, and ducks, sidesteps or runs for cover rather than stand there. A SIGHT
--            CHECK (one arena.sweep, from its eye to the other's chest, or to their HEAD when the
--            last look for their chest found something in the way: somebody standing behind a rail
--            is in plain view from the shoulders up, and only crouched are they hidden; at most
--            Profile.sightHz a second, the bots' checks falling on different ticks) is spent on one
--            opponent inside the sight cone: the
--            present target every other check, otherwise whoever has gone longest unlooked-at. An
--            opponent seen starts a SIGHTING; it is acted on only once the sighting is older than
--            this bot's reaction time, and fired on only once it is older than BOT.faced as well.
--            A sighting that lapses (no clear line for LAPSE) starts again from nothing.
--   thinks   (ten times a second) chooses the target (the nearest sighting, with some loyalty to the
--            present one); decides how to fight (stand, keep walking, or go to cover: mostly cover
--            when reloading, nearly empty or already shot at, and never standing in its spawn room
--            or on its way out to its storey); moves on when shot at where it stands, and after
--            eight seconds of fighting from one spot; reloads when it is quiet; and when there is
--            nobody to fight walks the building: a goal (mostly cover spots; on a storey chosen so
--            the team spreads: each life has a storey of its own, the one its team has fewest on,
--            and goes there first; then that storey, its neighbours, and wherever opponents were
--            last seen), a route with its own taste (BotNav) that keeps off a flight a team-mate has
--            just set out on if another will do, a few seconds' watch there, then another. Behind
--            low cover it bobs: crouched it is wholly hidden, standing it sees and shoots; and
--            standing its ground anywhere it gets DOWN while it reloads and for a moment after it is
--            shot at (DUCK). Behind a pillar it steps out to a peek point and back, and looks past the
--            pillar's edges, not at it. Fighting from open floor it JINKS: a quick step across
--            its target's line, a shot or two, a step back, the other way next time (see JINK): it
--            is never a turret. Somebody in view who is too far off to fire at is not stood and
--            looked at: on its way it keeps going, at a post it MOVES UP to a place inside its
--            range of them (see ADVANCE). A bot that has been nowhere else for nine seconds is
--            sent somewhere, whatever it was doing (PB-10: never stuck).

--   moves    along the links of the graph in straight lines, feet on arena.ground, at Body's speeds
--            with the match's feel, gathering pace and slowing as a body does (PACE); sprints only
--            when nothing has been seen or heard for a while.
--   looks    turns its yaw and pitch towards what it wants to look at, never faster than
--            Profile.turn: along its path, round its post, at a noise, at where a target vanished
--            (the place, not the target: see "aims"), or along its AIM.
--   aims     at where the target is AS FAR AS IT KNOWS: where its last sight check saw it, carried
--            on at the speed it was going then (it never reads where a body it cannot see has got
--            to, so a target that turns between two checks is led wrongly, as a person would lead
--            it), and at the part of it that it saw: the middle of its shape, or its head when
--            that is all that shows over a rail. Its reading of their speed catches up over
--            Profile.velLag from nothing when it first sees them (an eye does not know a speed at a
--            glance). Ballistics.aim at where that will be when the ball arrives, with AIM's
--            misjudgments, plus an ERROR in yaw and pitch, so many sigmas, redrawn for every ball and
--            keeping some of the last one's. A sigma is what the moment makes it: wider with range,
--            with the target's speed, with the bot's own, at a low skill, and widest on the first ball
--            at a new target (the warning splat).
--            AIM: a new target is MISJUDGED, as a person misjudges: the range it takes them to be at
--            is off by a share drawn for that target (Profile.rangeSd), so it allows for too much drop
--            or too little and its balls go over or under at range; and its lead is off by another
--            (Profile.leadBias), so its balls go ahead of or behind a runner. Both are biases, not
--            noise: every ball misses the same way until it sees where they go and walks them in
--            (Profile.walkIn of each left after each ball). Close up neither matters; at range, and
--            at a target on the move, they are what a bot must work through.
--   fires    only along its own look, when the look has settled on the aim and has been turned
--            towards the target for BOT.faced without a break (FACING), in bursts with pauses;
--            only when Rules.canFire says so and the target may be hit; never while sprinting or
--            within Body.SPRINT_FIRE_DELAY of it; never from a spawn room or at somebody inside one;
--            and it keeps THE TRUCES (below): somebody quiet on their own doorstep, or in their first
--            strides out of their spawn room, is not its target until they fire, come up close to it
--            or square up to it.

-- A PROFILE is the set of numbers that make a brain the kind of player it is. DEFAULT is the bot
-- (the fairness numbers are Contract.BOT's); tools/games/paintball/bots passes another to stand in
-- for a fair human player when it measures how hard the bots are.
-- Interface: DEFAULT; reach(profile, feel) -> studs; new(nav, id, team, skill, seed, profile) -> Brain; place(b, squad, x, y, z,
--   yaw, state, now); alert(b, x, y, z, now); say(b, squad, now, out, line, n?); step(b, squad, state,
--   poses, now, dt, out); types
--   Profile, Brain, Squad, Track

local Import = require("../../Import")
local ArenaModule: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Arena)) =
	Import.shared("Minigames/Paintball/Arena")
local Ballistics: typeof(require(game.ReplicatedStorage.Shared.Paintball.Ballistics)) =
	Import.shared("Paintball/Ballistics")
local Body: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Body)) =
	Import.shared("Minigames/Paintball/Body")
local Contract: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Contract)) =
	Import.shared("Minigames/Paintball/Contract")
local Rules: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Rules)) =
	Import.shared("Minigames/Paintball/Rules")
local Rng: typeof(require(game.ReplicatedStorage.Shared.Util.Rng)) = Import.shared("Util/Rng")
local Wire: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Wire)) =
	Import.shared("Minigames/Paintball/Wire")
local BotNav = require("./BotNav")

type Pose = typeof(Contract.T.Pose)
type Feel = typeof(Contract.T.Feel)
type State = typeof(Rules.T.State)
type Slot = typeof(Rules.T.Slot)
-- (the part of Shared/Util/Rng a brain uses; its generic members do not survive a typeof)
type RngT = { next: () -> number, range: (a: number, b: number) -> number, int: (a: number, b: number) -> number }

export type Profile = {
	reactMin: number, -- seconds from a sighting or a noise to acting on it
	reactMax: number,
	sightHalf: number, -- radians either side of the look inside which an opponent can be seen
	sightHz: number, -- sight checks a second, at most
	hear: number, -- studs
	turn: number, -- radians a second, the fastest the look turns
	gain: number, -- how briskly the look closes on what it wants (1/s), before the cap
	faced: number, -- seconds a sighting must have lasted before a ball is fired at it
	errLo: number, -- radians: the aim error (one sigma, yaw) of skill 1 ...
	errHi: number, -- ... and of skill 0, at close range on a still target
	errFar: number, -- studs at which range alone has doubled the error
	errSpeed: number, -- more error for each Body.WALK of the target's speed
	errMove: number, -- and for each Body.WALK of the bot's own
	first: number, -- the error on the first ball at a new target, as a multiple
	second: number, -- and on the second
	keep: number, -- how much of one ball's error the next keeps (0..1)
	leadSd: number, -- the spread of each ball's own lead factor round 1, at skill 0.5
	-- A NEW TARGET IS MISJUDGED, and the misjudgment is walked in ball by ball (see AIM): at skill 0.5,
	rangeSd: number, -- the spread of how wrong it takes the range to be (a share), so its drop allowance
	leadBias: number, -- the spread of how wrong its lead is (a share of the lead)
	walkIn: number, -- of either, the share left after each ball (it sees where its ball went)
	velLag: number, -- seconds its reading of a target's speed takes to catch up with it
	settle: number, -- radians: the look is on the aim when it is this near
	range: number, -- seconds of ball flight: the furthest target it fires at (reach())
	burstMax: number, -- balls in a burst, at most
	pauseMin: number, -- seconds between bursts
	pauseMax: number,
	-- a bot's courtesies (THE TRUCES; keeping a person of its team company; call-outs): true for a bot,
	-- false for the stand-in person the calibration plays against them (a person keeps none of them)
	courtesy: boolean,
}

-- A sighting of one opponent.
type Contact = {
	seen: number, -- when a clear line was last confirmed
	first: number, -- when this sighting began
	react: number, -- this sighting is acted on once it is this old
	checked: number, -- when a sight check was last spent on it
	x: number, -- where it was when last seen ...
	y: number,
	z: number,
	vx: number, -- ... how fast it took it to be going over the floor (read with Profile.velLag) ...
	vz: number,
	velAt: number, -- (when that reading was last brought up to date)
	crouch: number, -- ... and how far it was crouched
	high: boolean, -- all that was seen of it was its head (over a rail, over low cover)
	tryHigh: boolean, -- the next sight check looks for its head, not its chest
}

-- What the whole match's bots share (Bots owns it).
export type Track = { x: number, y: number, z: number, vx: number, vz: number, t: number }
export type Squad = {
	track: { [number]: Track }, -- by slot: where each body is and how fast it is going
	claimed: { [number]: number }, -- by node: the bot that is going to, or standing on, it
	heat: { { number } }, -- by team, by floor + 1: when that team last saw an opponent there
	spot: { { x: number, y: number, z: number, at: number } }, -- by team: its last sighting
	saidAt: { number }, -- by team: when one of its bots last called out
	reloadSaidAt: { number }, -- by team: when one of its bots last called "Reloading!"
	calledFloor: { number }, -- by team: the storey it last called ("They are on three!")
	calledAt: { number },
	home: { [number]: number }, -- by bot: the storey it has made its own for this life
	side: { [number]: number }, -- by bot: its team
	firedAt: { [number]: number }, -- by slot: when it last fired a ball (everybody hears a marker)
	homeAt: { [number]: number }, -- by slot: when it was last inside its own spawn room
	leftAt: { [number]: number }, -- by slot: when it first stepped out of its spawn room after its last placement (THE TRUCES)
	eyeOn: { [number]: number }, -- by slot: the bot of this list its look rests on (within TRUCE_LOOK), if any ...
	eyeOnAt: { [number]: number }, -- ... since when
	people: { [number]: number }, -- by slot: the team of a seat that is on and is not one of these bots (a person)
	escort: { [number]: number }, -- by bot: the person of its team it is keeping company (see COMPANY)
	stairAt: { { [number]: number } }, -- by team, by link: when one of its bots last set out along that flight (BotNav.route's busy)
	now: number, -- the clock of the present step (Bots.step sets it)
	sightLeft: number, -- sight checks left this tick (the tick's share: Bots.step sets it)
	routeLeft: number, -- route searches left this tick
	tick: number,
	sweeps: number, -- sight checks made this match (the cost report)
	routes: number,
}

export type Brain = {
	id: number,
	team: number,
	skill: number,
	profile: Profile,
	rng: RngT,
	nav: BotNav.Nav,
	taste: { number },
	placed: boolean,
	fresh: boolean, -- placed, and not yet set out: its first goal is on its own storey
	outbound: boolean, -- on its way to that first goal
	-- the body
	x: number,
	y: number,
	z: number,
	yaw: number,
	pitch: number,
	crouch: number,
	wantCrouch: boolean,
	sprint: boolean,
	sprintAt: number, -- when the sprint bit was last set
	ramp: number, -- the sprint ramp, 0..1, as a person's client keeps it (see PACE)
	speed: number, -- over the floor, this tick
	wasOut: boolean,
	-- the way
	mode: "wait" | "travel" | "hold",
	goAt: number,
	at: number, -- the node it last stood on
	path: { number }?,
	leg: number, -- the index in path of the node it is walking to
	goal: number, -- the node it means to stand on (0: none)
	halt: boolean, -- stopped where it is to fight
	pushUntil: number, -- it does not stop to fight before this (it has stood about long enough)
	holdUntil: number,
	bobAt: number, -- when it next changes between crouched and standing behind low cover
	peekX: number?, -- the peek point (or the jink: see JINK) it is at, or walking to
	peekZ: number?,
	peekBack: boolean, -- walking back from it to where it stepped out from
	peekAt: number, -- when it next steps out, or back
	backX: number, -- where it stepped out from
	backZ: number,
	jink: boolean, -- the step is a jink in a fight, not a peek round cover
	jinkAt: number, -- when it next jinks, or steps back
	jinkSide: number, -- 1 or -1: the side it last went
	advanceAt: number, -- when it next moves up on a target that is too far off to fire at (see ADVANCE)
	trail: { number }, -- where it was at each of the last STUCK seconds in play: x, z, x, z ... (the stuck watch)
	trailAt: number, -- when the next point is due
	stuck: boolean, -- the watch has found it stuck and it has not yet got a route away
	-- the senses
	con: { [number]: Contact },
	nextSight: number,
	nextThink: number,
	sightTurn: number,
	alertAt: number?, -- a noise becomes known at this time ...
	alertX: number, -- ... from here
	alertY: number,
	alertZ: number,
	alarm: number, -- when it last knew it was being shot at
	whizz: { { at: number, x: number, y: number, z: number, by: number, seq: number } },
	-- a team-mate tagged where it might have seen it (Bots): where the ball struck, and where it came
	-- from as far as anybody watching could tell; its next sight check says whether it saw
	tagSeen: { x: number, y: number, z: number, ox: number, oy: number, oz: number, at: number }?,
	-- the fight
	target: number?,
	stance: "stand" | "push" | "cover",
	fightAt: number, -- when this fight began from where it stands
	shiftAt: number, -- when it last moved because it was shot at
	lostAt: number,
	lostX: number,
	lostY: number,
	lostZ: number,
	balls: number, -- fired at the present target
	errYaw: number, -- the error of the next ball, in sigmas (spread() says how wide a sigma is)
	errPitch: number,
	lead: number,
	biasRange: number, -- how wrong it takes the present target's range to be, as a share (AIM) ...
	biasLead: number, -- ... and its lead
	burst: number, -- balls left in the burst
	pauseUntil: number,
	contactAt: number, -- when it last saw anybody
	-- the look when there is nobody to aim at
	lookUntil: number, -- looking at (lookX, lookY, lookZ) until then
	lookX: number,
	lookY: number,
	lookZ: number,
	scanAt: number,
	scanYaw: number,
	scanPitch: number,
	wantYaw: number,
	wantPitch: number,
	aimed: number?, -- the target the look was following last tick (its aim's own turning is added to the look's)
	aimYaw: number,
	aimPitch: number,
	huntable: boolean, -- it has just lost sight of somebody and has not yet decided whether to go and see
	facedWho: number?, -- the target its look has been turned towards (inside FACING of it) ...
	facedAt: number, -- ... without a break since this time
	saidAt: number,
}

type Command = {
	id: number,
	kind: "fire" | "reload" | "say",
	ox: number?,
	oy: number?,
	oz: number?,
	vx: number?,
	vy: number?,
	vz: number?,
	line: string?,
	n: number?,
}

local BIT = Wire.BIT
local BOT = Contract.BOT

local BotBrain = {}

BotBrain.DEFAULT = table.freeze({
	reactMin = BOT.reactMin,
	reactMax = BOT.reactMax,
	sightHalf = BOT.sightHalf,
	sightHz = BOT.sightHz,
	hear = BOT.hear,
	turn = BOT.turn,
	gain = 9,
	faced = BOT.faced,
	errLo = math.rad(0.45),
	errHi = math.rad(1.6),
	errFar = 90,
	errSpeed = 0.9,
	errMove = 0.7,
	first = 2.0,
	second = 1.25,
	keep = 0.3,
	leadSd = 0.15,
	rangeSd = 0.3,
	leadBias = 0.3,
	walkIn = 0.55,
	velLag = 0.15,
	settle = math.rad(0.8),
	range = 0.8,
	burstMax = 3,
	pauseMin = 0.35,
	pauseMax = 0.95,
	courtesy = true,
}) :: Profile

local VIS = 0.36 -- a clear line confirmed this recently: the opponent is in sight
local LAPSE = 0.6 -- a sighting with no clear line for this long is over
local SIGHT = 150 -- studs: nobody is looked for further off
local THINK = 0.1 -- seconds between thoughts
local QUIET = 3 -- seconds with nothing seen or heard before a bot sprints or reloads at leisure
local SAY_EVERY = 12 -- seconds between one bot's call-outs
local TEAM_SAY_EVERY = 8 -- and between one team's
local RELOAD_SAY_EVERY = 20 -- and between one team's "Reloading!" (somebody always is: the other lines get their turn)
-- JINK: a bot that fights from the open does not stand to be shot. Every half second or so it takes a
-- quick step across its target's line and, a moment later, back: a couple of strides either side of
-- where it stood, on level floor it can walk (the same test as a peek point), mostly the other side
-- from last time. It fires as it goes, with the error its own movement adds. Behind cover it has the
-- cover instead. Every step of it is one a person's body could take (the sim's legs check).
local JINK = 2.8 -- studs (inside what the stuck watch, and anybody watching, calls one place)
-- FACING: the puppet is the tell. A ball leaves only when the bot's look has been turned towards its
-- target, within this of it, for Profile.faced without a break: a sighting old enough is not enough
-- if the bot has looked away since (it must be SEEN to turn on a player before it can tag them).
local FACING = math.rad(40)
local TAG_SEEN_FOR = 0.3 -- seconds: a team-mate's tag not checked for by then is let go
local DUCK_SECS = 1.4 -- seconds after it was last shot at that a bot standing its ground keeps down (DUCK)
local SETTLE_NEAR = 0.4 -- of the angle a body's half-width makes: the look is settled within this, close up
-- PACE: a bot's legs are a person's. From standing it gathers pace to a walk over START_SECS, and a
-- sprint ramps up from walking pace over Body.SPRINT_RAMP_SECS exactly as a person's client ramps it
-- (Body.pace with the ramp k), dropping at once when the sprint ends; at the end of its way (a post,
-- a peek or a jink) it slows to a stop over STOP studs rather than stopping dead. The sim's legs
-- check holds every step to the same ramp.
local START_SECS = 0.12 -- standing to walking pace
local ACCEL = Body.WALK / START_SECS
local STOP_DECEL = 110 -- studs/s/s: slowing to a stop at the end of its way (a walk stops in about 1.3 studs)
local STOP_CRAWL = 2.5 -- studs/s: no slower than this until it is there
local OPEN_VIEW = 12 -- studs of clear view that make a direction worth looking in from a post
-- ADVANCE: a bot that can see somebody it cannot reach (further off than Profile.range of ball
-- flight) does not stand and look at them. On its way somewhere it keeps going; at a post it moves up,
-- after a moment, to a place comfortably inside its range of where they are (on its own storey or
-- theirs, cover if there is some, never the other team's doorstep), with its marker on them as it goes.
-- (At the review's 150 studs/s 0.8 s of flight is 120 studs, longer than any line in the building: there a
-- bot fires at whomever it sees, misjudging the range as it misjudges any. Calibrated at 150 as at 90.)
local ADVANCE_INSIDE = 0.75 -- of its range: how near the place it moves up to must be to the target
local ADVANCE_OFF = 18 -- studs: and no nearer than this
local KEEP_OFF = 12.5 -- studs: on its way, a bot stops this far from an opponent it is fighting (NEVER ONTO THEM)
local STUCK = 9 -- seconds in one place before the stuck watch sends a bot somewhere else
local STUCK_REACH = 6 -- studs: "one place" is this far across
-- THE TRUCES: two courtesies a bot keeps so that nobody is spawn-trapped, and only those two, each as
-- narrow as its purpose (a person keeps none: Profile.courtesy):
--   DOORSTEP     somebody on their own doorstep (BotNav.atDoor) who has not fired a ball for DOOR_TRUCE;
--   FIRST STRIDES somebody less than OUT_TRUCE out of their spawn room for the first time this life,
--                who has not fired since.
-- Either ends AT ONCE for a bot that the other has come within TRUCE_NEAR of, or has held their look
-- on (within TRUCE_LOOK, for TRUCE_EYE): somebody who walks up to a bot, or squares up to it, is in a
-- fight. And a bot keeping a truce does not stand and stare at them with its marker up: they are not
-- its target (it goes on looking about and on its way, as if it had not noticed them yet), so the
-- moment the truce ends it still has to turn on them, settle and be seen to face them (BOT.faced).
-- (The truce as a bot keeps it is a little wider than it is promised, in time and in reach: a bot aims
-- at where it last saw its target, up to VIS ago, and a person is shown a tenth of a second late;
-- neither may put a ball where the promise says none goes. The promise is what Sim counts.)
local DOOR_TRUCE = 4 -- seconds since its last ball that somebody on their own doorstep may still be fired at
local DOOR_TRUCE_SLACK = 0.5 -- seconds
local DOOR_TRUCE_STRIDE = 10 -- studs
local OUT_TRUCE = 1.5 -- seconds since it first stepped out of its spawn room this life
local OUT_TRUCE_SLACK = 0.3 -- seconds
local TRUCE_NEAR = 15 -- studs (over the floor, on one storey): this near a bot, there is no truce with it
local TRUCE_LOOK = math.rad(10) -- a look this near a bot's chest is a look ON it ...
local TRUCE_EYE = 0.35 -- ... once it has rested there this long (a glance across the room is not squaring up)
local CHEST = ArenaModule.CHEST
-- COMPANY: a person is not left to play alone in a five-storey building. One bot of a person's team
-- (two, of a big team) chooses its posts within a short run of where that person is (their
-- team-mates know where they are, as any player does from the name tags) and goes after them when
-- they move on: at once up or down a stair, otherwise when they stop, so that one of the pair is
-- always standing to cover the other. The rest of the team plays its own game. (Measured: two of a
-- team of three bots tied to one person cost that team about ten tags a match; one costs it nothing.)
local ESCORTS_SMALL, ESCORTS = 1, 2 -- bots that keep one person company, at most: of a team with up to
local ESCORTS_SMALL_TEAM = 4 -- this many bots, and of a larger one
local ESCORT_NEAR, ESCORT_FAR = 8, 28 -- studs from the person a post is looked for between
local ESCORT_LEFT = 40 -- studs: the person has gone; the bot leaves its post to follow once they stop
local ESCORT_LOST = 60 -- studs: or at once, when they are this far off

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function gauss(rng: RngT): number
	local u = math.max(rng.next(), 1e-9)
	return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * rng.next())
end

-- the height above the feet a body is looked for at: its chest, lower as it crouches
local function chestOf(crouch: number): number
	return CHEST * Body.top(crouch) / Body.STAND_TOP
end

-- and the middle of its head (the round top of its hit shape): what shows over a rail
local function headOf(crouch: number): number
	return Body.top(crouch) - Body.RADIUS
end

-- The furthest a bot of this profile fires at, in studs, at this feel (see ADVANCE).
function BotBrain.reach(profile: Profile, feel: Feel): number
	return profile.range * feel.ballSpeed
end

function BotBrain.new(nav: BotNav.Nav, id: number, team: number, skill: number, seed: number, profile: Profile): Brain
	local rng: RngT = Rng.new(seed * 9973 + id * 7919 + 17) :: any
	return {
		id = id,
		team = team,
		skill = math.clamp(skill, 0, 1),
		profile = profile,
		rng = rng,
		nav = nav,
		taste = BotNav.taste(nav, seed * 31 + id * 131),
		placed = false,
		fresh = false,
		outbound = false,
		x = 0,
		y = 0,
		z = 0,
		yaw = 0,
		pitch = 0,
		crouch = 0,
		wantCrouch = false,
		sprint = false,
		sprintAt = -math.huge,
		ramp = 0,
		speed = 0,
		wasOut = false,
		mode = "wait",
		goAt = 0,
		at = 1,
		path = nil,
		leg = 1,
		goal = 0,
		halt = false,
		pushUntil = -math.huge,
		holdUntil = 0,
		bobAt = 0,
		peekX = nil,
		peekZ = nil,
		peekBack = false,
		peekAt = 0,
		backX = 0,
		backZ = 0,
		jink = false,
		jinkAt = 0,
		jinkSide = 1,
		advanceAt = 0,
		trail = {},
		trailAt = 0,
		stuck = false,
		con = {},
		nextSight = 0,
		nextThink = 0,
		sightTurn = 0,
		alertAt = nil,
		alertX = 0,
		alertY = 0,
		alertZ = 0,
		alarm = -math.huge,
		whizz = {},
		tagSeen = nil,
		target = nil,
		stance = "stand",
		fightAt = 0,
		shiftAt = -math.huge,
		lostAt = -math.huge,
		lostX = 0,
		lostY = 0,
		lostZ = 0,
		balls = 0,
		errYaw = 0,
		errPitch = 0,
		lead = 1,
		biasRange = 0,
		biasLead = 0,
		burst = 1,
		pauseUntil = 0,
		contactAt = -math.huge,
		lookUntil = -math.huge,
		lookX = 0,
		lookY = 0,
		lookZ = 0,
		scanAt = 0,
		scanYaw = 0,
		scanPitch = 0,
		wantYaw = 0,
		wantPitch = 0,
		aimed = nil,
		aimYaw = 0,
		aimPitch = 0,
		huntable = false,
		facedWho = nil,
		facedAt = 0,
		saidAt = -math.huge,
	}
end

local function release(b: Brain, squad: Squad)
	if b.goal ~= 0 and squad.claimed[b.goal] == b.id then
		squad.claimed[b.goal] = nil
	end
	b.goal = 0
end

-- The service put this bot somewhere (a spawn point): everything it was doing is forgotten.
function BotBrain.place(b: Brain, squad: Squad, x: number, y: number, z: number, yaw: number, state: State, now: number)
	local nav = b.nav
	release(b, squad)
	b.placed = true
	b.x, b.y, b.z, b.yaw, b.pitch = x, y, z, yaw, 0
	b.crouch, b.wantCrouch, b.sprint, b.speed, b.ramp = 0, false, false, 0, 0
	b.wasOut = false
	b.mode = "wait"
	b.path, b.leg, b.halt = nil, 1, false
	b.peekX, b.peekZ, b.peekBack, b.jink = nil, nil, false, false
	-- the node to walk to first: its spawn point's, else the nearest it may stand on
	local entry = 0
	local points = nav.arena.spawns[b.team]
	if points ~= nil then
		for index, sp in points do
			if math.abs(sp.x - x) < 0.6 and math.abs(sp.z - z) < 0.6 and math.abs(sp.y - y) < 1 then
				entry = nav.entry[b.team][index] or 0
				break
			end
		end
	end
	b.at = if entry ~= 0 then entry else BotNav.nearest(nav, x, y, z, b.team)
	-- a storey of its own for this life: one the team has fewest on
	local floors = nav.arena.floors
	local born = math.clamp(math.floor(y / nav.arena.floorHeight + 0.5), 0, floors - 1)
	local least, chosen = math.huge, born
	local first = b.rng.int(0, floors - 1)
	for k = 0, floors - 1 do
		local f = (first + k) % floors
		local mates = 0
		for id, storey in squad.home do
			if id ~= b.id and storey == f and squad.side[id] == b.team then
				mates += 1
			end
		end
		-- (never the storey it comes out on, if there is another: everybody crosses that one, and a
		-- team that stays on it fights the whole match between the two spawn rooms)
		if f ~= born and mates < least and #nav.goals[f + 1] > 0 then
			least, chosen = mates, f
		end
	end
	squad.home[b.id] = chosen
	squad.side[b.id] = b.team
	-- out of the room a moment after it may go: not everybody at once
	local live = if state.phase == "briefing" then state.liveAt else now
	b.goAt = math.max(now, live) + (if state.phase == "briefing" then b.rng.range(0.1, 1.4) else b.rng.range(0.05, 0.5))
	b.fresh = true
	b.outbound = false
	table.clear(b.trail)
	b.trailAt = math.max(now, live) + 1
	b.stuck = false
	table.clear(b.con)
	table.clear(b.whizz)
	b.tagSeen = nil
	b.target = nil
	b.alertAt = nil
	b.alarm = -math.huge
	b.lostAt = -math.huge
	b.contactAt = -math.huge
	b.lookUntil = -math.huge
	b.scanAt = now
	b.scanYaw, b.scanPitch = yaw, 0
	b.wantYaw, b.wantPitch = yaw, 0
	b.aimed = nil
	b.facedWho = nil
	b.huntable = false
	b.burst = 1
	b.pauseUntil = now
	b.nextSight = now + (b.id % 6) / (6 * b.profile.sightHz)
	b.nextThink = now + (b.id % 6) * THINK / 6
end

local function reaction(b: Brain): number
	local p = b.profile
	local quick = math.clamp(b.skill + b.rng.range(-0.3, 0.3), 0, 1)
	return p.reactMax - (p.reactMax - p.reactMin) * quick
end

-- A noise from (x, y, z): known after the reaction time.
function BotBrain.alert(b: Brain, x: number, y: number, z: number, now: number)
	if b.alertAt ~= nil then
		return -- one thing at a time: the first noise is still sinking in
	end
	b.alertAt = now + reaction(b)
	b.alertX, b.alertY, b.alertZ = x, y, z
end

local function say(b: Brain, squad: Squad, now: number, out: { Command }, line: string, n: number?)
	if not b.profile.courtesy then
		return -- (the stand-in person says nothing)
	end
	if now - b.saidAt < SAY_EVERY or now - squad.saidAt[b.team] < TEAM_SAY_EVERY then
		return
	end
	if line == "reloading" then
		if now - squad.reloadSaidAt[b.team] < RELOAD_SAY_EVERY then
			return
		end
		squad.reloadSaidAt[b.team] = now
	end
	b.saidAt = now

	squad.saidAt[b.team] = now
	table.insert(out, { id = b.id, kind = "say", line = line, n = n })
end

BotBrain.say = say

local function lookAt(b: Brain, x: number, y: number, z: number, now: number, secs: number)
	b.lookUntil = now + secs
	b.lookX, b.lookY, b.lookZ = x, y, z
end

-- One sight check: one opponent inside the cone, one sweep.
local function see(b: Brain, squad: Squad, state: State, poses: { [number]: Pose }, now: number)
	local p = b.profile
	b.nextSight = now + 1 / p.sightHz
	b.sightTurn += 1
	local nav = b.nav
	local lx, ly, lz = Body.look(b.yaw, b.pitch)
	local ex, ey, ez = b.x, b.y + Body.eye(b.crouch), b.z
	local cosHalf = math.cos(p.sightHalf)
	local pick: number? = nil
	local pickScore = -math.huge
	local px, py, pz = 0, 0, 0
	for eid, slot in state.slots do
		if not slot.on or slot.out or slot.team == b.team then
			continue
		end
		local pose = poses[eid]
		if pose == nil then
			continue
		end
		local tx, ty, tz = pose.x, pose.y + chestOf(pose.crouch), pose.z
		local dx, dy, dz = tx - ex, ty - ey, tz - ez
		local d = math.sqrt(dx * dx + dy * dy + dz * dz)
		if d > SIGHT or d < 1e-3 or dx * lx + dy * ly + dz * lz < cosHalf * d then
			continue
		end
		if BotNav.roomOf(nav, pose.x, pose.y, pose.z) ~= 0 then
			continue -- nobody looks into a spawn room
		end
		local c = b.con[eid]
		local age = if c ~= nil then now - c.checked else 10
		local score = age * (1 + 40 / (d + 10))
		if eid == b.target then
			-- the target has two checks of every three
			score = if b.sightTurn % 3 ~= 0 then math.huge else score * 0.5
		end
		if score > pickScore then
			pick, pickScore, px, py, pz = eid, score, tx, ty, tz
		end
	end
	if pick == nil then
		return
	end
	if squad.sightLeft <= 0 then
		b.nextSight = now -- this tick has done its share: first in line at the next
		return
	end
	squad.sightLeft -= 1
	squad.sweeps += 1
	local c = b.con[pick]
	if c == nil then
		c = {
			seen = -math.huge,
			first = -math.huge,
			react = 0,
			checked = now,
			x = 0,
			y = 0,
			z = 0,
			vx = 0,
			vz = 0,
			velAt = now,
			crouch = 0,
			high = false,
			tryHigh = false,
		}
		b.con[pick] = c
	end
	c.checked = now
	local pose = poses[pick]
	if c.tryHigh then
		py = pose.y + headOf(pose.crouch)
	end
	if nav.arena.sweep(ex, ey, ez, px, py, pz) ~= nil then
		-- nothing of that part to be seen: the next check of this one looks for the other part (a
		-- chest behind a rail has a head over it; a head behind a hanging sign has a chest under it)
		c.tryHigh = not c.tryHigh
		return
	end
	c.high = c.tryHigh
	if now - c.seen > LAPSE then
		-- a new sighting: it sinks in after the reaction time (sooner if the bot was already alarmed
		-- or has only just lost sight of this one), and how fast they are going is not yet known
		c.first = now
		c.react = if now - b.alarm < 2.5 or now - c.seen < 3 then p.reactMin else reaction(b)
		c.vx, c.vz, c.velAt = 0, 0, now
	end
	c.seen = now
	c.x, c.y, c.z, c.crouch = pose.x, pose.y, pose.z, pose.crouch
	-- its speed, read the way an eye reads it: catching up over Profile.velLag, not known at a glance
	local track = squad.track[pick]
	local tvx, tvz = if track ~= nil then track.vx else 0, if track ~= nil then track.vz else 0
	local k = if p.velLag > 0 then math.min(1, (now - c.velAt) / p.velLag) else 1
	c.vx += (tvx - c.vx) * k
	c.vz += (tvz - c.vz) * k
	c.velAt = now
	b.contactAt = now
	local floor = math.clamp(math.floor(pose.y / nav.arena.floorHeight + 0.5), 0, nav.arena.floors - 1)
	squad.heat[b.team][floor + 1] = now
	local spot = squad.spot[b.team]
	spot.x, spot.y, spot.z, spot.at = pose.x, pose.y, pose.z, now
end

-- The error and the lead for the next ball at the present target: how many sigmas off, in yaw and
-- in pitch (each ball keeps some of the last one's), and the lead factor.
local function drawError(b: Brain)
	local p = b.profile
	local keep = if b.balls == 0 then 0 else p.keep
	local fresh = math.sqrt(1 - keep * keep)
	b.errYaw = b.errYaw * keep + gauss(b.rng) * fresh
	b.errPitch = b.errPitch * keep + gauss(b.rng) * fresh
	b.lead = 1 + gauss(b.rng) * p.leadSd * (1.5 - b.skill)
end

-- How wide the error is just now (one sigma of yaw, radians): by skill, range, the target's speed,
-- the bot's own, and which ball this is at this target.
local function spread(b: Brain, range: number, targetSpeed: number): number
	local p = b.profile
	local sigma = p.errHi + (p.errLo - p.errHi) * b.skill
	sigma *= 1 + range / p.errFar
	sigma *= 1 + p.errSpeed * targetSpeed / Body.WALK
	sigma *= 1 + p.errMove * b.speed / Body.WALK
	if b.balls == 0 then
		sigma *= p.first
	elseif b.balls == 1 then
		sigma *= p.second
	end
	return sigma
end

local function newBurst(b: Brain)
	local p = b.profile
	local most = math.max(1, p.burstMax)
	b.burst = 1 + math.floor(b.rng.next() * most * (0.6 + 0.4 * b.skill) + 0.2)
	b.burst = math.clamp(b.burst, 1, most)
end

-- A route to `to` from where the bot is; false when there is none.
local function routeTo(b: Brain, squad: Squad, to: number): boolean
	local path = b.path
	local from, alt = b.at, nil :: number?
	if path ~= nil and path[b.leg] ~= nil and b.peekX == nil then
		-- between two nodes: either end will do to set out from
		from, alt = path[b.leg], b.at
	end
	if squad.routeLeft <= 0 then
		return false -- one search a tick: this one waits its turn
	end
	squad.routeLeft -= 1
	squad.routes += 1
	local busy = squad.stairAt[b.team]
	local now = squad.now
	local found = BotNav.route(b.nav, from, alt, 0, to, b.team, b.taste, busy, now)
	if found == nil then
		return false
	end
	-- the flights on its way are its team's for a while: the next route that would take them looks
	-- at the other stairs first
	local nav = b.nav
	for i = 1, #found - 1 do
		local link = BotNav.linkOf(nav, found[i], found[i + 1])
		if link ~= 0 and nav.stair[link] then
			busy[link] = now
		end
	end
	b.path, b.leg = found, 1
	if b.peekX ~= nil then
		b.peekBack = true -- back to the node first
	end
	return true
end

local function claim(b: Brain, squad: Squad, node: number)
	release(b, squad)
	b.goal = node
	squad.claimed[node] = b.id
end

-- Where to go and stand next. A storey first (this one or a neighbour mostly; where opponents were
-- last seen; fewer if team-mates are already there), then the best of a handful of its nodes.
-- The person this bot keeps company, where they are now; nil when it has nobody, they are out, or it
-- has gone off on its own for a while.
local function buddyOf(b: Brain, squad: Squad, state: State): Track?
	local rng = b.rng
	if not b.profile.courtesy then
		return nil -- (the stand-in person plays its own game)
	end
	local had = squad.escort[b.id]
	if had ~= nil then
		local slot = state.slots[had]
		if slot == nil or not slot.on or slot.team ~= b.team or squad.people[had] == nil then
			squad.escort[b.id] = nil -- they left, changed sides, or a bot has the seat now
		elseif slot.out then
			return nil -- they are out: it plays on by itself until they are back
		elseif rng.next() < 0.85 then
			return squad.track[had]
		else
			squad.escort[b.id] = nil
			return nil
		end
	end
	-- the nearest person of its team who has fewer bots with them than a person gets
	local mates = 0
	for _, side in squad.side do
		if side == b.team then
			mates += 1
		end
	end
	local most = if mates <= ESCORTS_SMALL_TEAM then ESCORTS_SMALL else ESCORTS
	local best: number? = nil
	local bestD = math.huge
	for pid, team in squad.people do
		local slot = state.slots[pid]
		local t = squad.track[pid]
		if team ~= b.team or t == nil or slot == nil or slot.out then
			continue
		end
		local with = 0
		for _, who in squad.escort do
			if who == pid then
				with += 1
			end
		end
		local d = (t.x - b.x) ^ 2 + (t.z - b.z) ^ 2 + ((t.y - b.y) * 3) ^ 2
		if with < most and d < bestD then
			best, bestD = pid, d
		end
	end
	if best ~= nil and rng.next() < 0.6 then
		squad.escort[b.id] = best
		return squad.track[best]
	end
	return nil
end

-- A post beside the person it keeps company: on their storey, a short run from them, cover if there is
-- some; 0 when there is none to be had.
local function postBeside(b: Brain, squad: Squad, buddy: Track): number
	local nav = b.nav
	local arena = nav.arena
	local rng = b.rng
	local floor = math.clamp(math.floor(buddy.y / arena.floorHeight + 0.5), 0, arena.floors - 1)
	local keepOff = nav.keepOff[b.team]
	local best, bestScore = 0, -math.huge
	for _, id in nav.goals[floor + 1] do
		local node = nav.nodes[id]
		local d = math.sqrt((node.x - buddy.x) ^ 2 + (node.z - buddy.z) ^ 2)
		if d < ESCORT_NEAR or d > ESCORT_FAR or keepOff[id] or id == b.at then
			continue
		end
		local holder = squad.claimed[id]
		if holder ~= nil and holder ~= b.id then
			continue
		end
		local score = rng.next() * 1.5 - math.abs(d - 15) / 10
		local cover = nav.coverAt[id]
		if cover ~= nil then
			score += if cover.low then 1.6 else 1.2
		end
		if score > bestScore then
			best, bestScore = id, score
		end
	end
	return best
end

local function pickGoal(b: Brain, squad: Squad, state: State, now: number): number
	local nav = b.nav
	local arena = nav.arena
	local rng = b.rng
	local buddy = buddyOf(b, squad, state)
	if buddy ~= nil then
		local post = postBeside(b, squad, buddy)
		if post ~= 0 then
			return post
		end
	end
	local here = math.clamp(math.floor(b.y / arena.floorHeight + 0.5), 0, arena.floors - 1)
	local heat = squad.heat[b.team]
	local total = 0
	local weights: { number } = table.create(arena.floors, 0)
	local home = squad.home[b.id] or here
	for f = 0, arena.floors - 1 do
		local w = 0.3
		local away = math.abs(f - here)
		if away == 0 then
			w += 0.7
		elseif away == 1 then
			w += 0.6
		elseif away == 2 then
			w += 0.25
		end
		if f == home then
			w += 1.6
		end
		local seen = now - heat[f + 1]
		if seen < 15 then
			w += 1 - seen / 15
		end
		-- fewer where the team already is
		local mates = 0
		for id, storey in squad.home do
			if id ~= b.id and storey == f and squad.side[id] == b.team then
				mates += 1
			end
		end
		w /= 1 + 0.5 * mates
		if #nav.goals[f + 1] == 0 then
			w = 0
		end
		weights[f + 1] = w
		total += w
	end
	local roll = rng.next() * total
	local floor = here
	for f = 0, arena.floors - 1 do
		roll -= weights[f + 1]
		if roll <= 0 then
			floor = f
			break
		end
	end
	if b.fresh and weights[home + 1] > 0 and rng.next() < 0.8 then
		floor = home -- out of the spawn room: to its own storey
	end
	local list = nav.goals[floor + 1]
	if #list == 0 then
		return 0
	end
	local keepOff = nav.keepOff[b.team]
	local spot = squad.spot[b.team]
	local fresh = now - spot.at < 12
	local best, bestScore = 0, -math.huge
	for _ = 1, 9 do
		local id = list[rng.int(1, #list)]
		local holder = squad.claimed[id]
		if keepOff[id] or id == b.at or (holder ~= nil and holder ~= b.id) then
			continue
		end
		local node = nav.nodes[id]
		local flat = math.sqrt((node.x - b.x) ^ 2 + (node.z - b.z) ^ 2)
		local score = rng.next() * 1.5
		score -= math.abs(flat - 38) / 30
		local cover = nav.coverAt[id]
		if cover ~= nil then
			score += if cover.low then 1.6 else 1.2
		end
		if fresh and math.abs(node.y - spot.y) < arena.floorHeight * 0.5 then
			-- towards the fight, but not on top of it
			local d = math.sqrt((node.x - spot.x) ^ 2 + (node.z - spot.z) ^ 2)
			score -= math.abs(d - 30) / 25
		end
		if score > bestScore then
			best, bestScore = id, score
		end
	end
	return best
end

local function setOut(b: Brain, squad: Squad, to: number): boolean
	if to == 0 or not routeTo(b, squad, to) then
		return false
	end
	claim(b, squad, to)
	b.mode = "travel"
	b.halt = false
	b.wantCrouch = false
	return true
end

-- A cover spot near enough to run to, sheltered from (tx, tz); 0 when there is none.
local function coverFrom(b: Brain, squad: Squad, tx: number, tz: number, reach: number): number
	local nav = b.nav
	local keepOff = nav.keepOff[b.team]
	local best, bestD = 0, reach
	for id, cover in nav.coverAt do
		local node = nav.nodes[id]
		if math.abs(node.y - b.y) > 1 or keepOff[id] or node.team ~= 0 or nav.door[id] ~= 0 then
			continue
		end
		local holder = squad.claimed[id]
		if holder ~= nil and holder ~= b.id then
			continue
		end
		local d = math.sqrt((node.x - b.x) ^ 2 + (node.z - b.z) ^ 2)
		if d >= bestD then
			continue
		end
		-- sheltered from the threat: the spot's sheltered side faces it
		local ux, uz = tx - node.x, tz - node.z
		local len = math.sqrt(ux * ux + uz * uz)
		if len > 1e-3 and (ux * cover.nx + uz * cover.nz) / len > 0.6 then
			best, bestD = id, d
		end
	end
	return best
end

-- Shot at where it stands: a step to a neighbouring node, across the line of fire if it can.
local function sidestep(b: Brain, squad: Squad, now: number, tx: number, tz: number): boolean
	local nav = b.nav
	local list = nav.adjacent[b.at]
	local ux, uz = tx - b.x, tz - b.z
	local len = math.sqrt(ux * ux + uz * uz)
	if len < 1e-3 then
		return false
	end
	ux, uz = ux / len, uz / len
	local best, bestScore = 0, 0.15
	for k = 1, #list, 3 do
		local id = list[k]
		local node = nav.nodes[id]
		local holder = squad.claimed[id]
		if
			node.team ~= 0
			or nav.door[id] ~= 0
			or nav.keepOff[b.team][id]
			or nav.stair[list[k + 1]]
			or list[k + 2] > 26
			or (holder ~= nil and holder ~= b.id)
		then
			continue
		end
		local vx, vz = node.x - b.x, node.z - b.z
		local vl = math.sqrt(vx * vx + vz * vz)
		if vl < 1 then
			continue
		end
		local across = math.abs(vx * uz - vz * ux) / vl
		local score = across + b.rng.next() * 0.3 + (if nav.coverAt[id] ~= nil then 0.3 else 0)
		if score > bestScore then
			best, bestScore = id, score
		end
	end
	if best == 0 then
		return false
	end
	b.shiftAt = now
	return setOut(b, squad, best)
end

-- A place to move up to on a target at (tx, ty, tz) that is too far off (see ADVANCE); 0 when there is none.
local function closer(b: Brain, squad: Squad, tx: number, ty: number, tz: number, reach: number): number
	local nav = b.nav
	local arena = nav.arena
	local rng = b.rng
	local keepOff = nav.keepOff[b.team]
	local mine = math.clamp(math.floor(b.y / arena.floorHeight + 0.5), 0, arena.floors - 1)
	local theirs = math.clamp(math.floor(ty / arena.floorHeight + 0.5), 0, arena.floors - 1)
	local best, bestScore = 0, -math.huge
	for try = 1, 14 do
		local list = nav.goals[(if try % 2 == 0 then theirs else mine) + 1]
		if #list == 0 then
			continue
		end
		local id = list[rng.int(1, #list)]
		local holder = squad.claimed[id]
		if keepOff[id] or id == b.at or (holder ~= nil and holder ~= b.id) then
			continue
		end
		local node = nav.nodes[id]
		local flat = math.sqrt((node.x - tx) ^ 2 + (node.z - tz) ^ 2)
		local d = math.sqrt(flat * flat + (node.y - ty) ^ 2)
		if d > reach * ADVANCE_INSIDE or flat < ADVANCE_OFF then
			continue
		end
		-- a short walk (a storey is a long one), a fair way off them, cover for choice
		local walk = math.sqrt((node.x - b.x) ^ 2 + (node.z - b.z) ^ 2) + math.abs(node.y - b.y) * 3
		local score = rng.next() * 0.8 - walk / 35 - math.abs(d - reach * 0.5) / 40
		if nav.coverAt[id] ~= nil then
			score += 1
		end
		if score > bestScore then
			best, bestScore = id, score
		end
	end
	return best
end

-- A jink from where the bot stands, across the line to (tx, tz); false when neither side is clear.
local function jinkTo(b: Brain, tx: number, tz: number): boolean
	local nav = b.nav
	local arena = nav.arena
	local ux, uz = tx - b.x, tz - b.z
	local len = math.sqrt(ux * ux + uz * uz)
	if len < 1e-3 then
		return false
	end
	ux, uz = ux / len, uz / len
	local side = if b.rng.next() < 0.7 then -b.jinkSide else b.jinkSide
	local chest, eye = ArenaModule.CHEST, ArenaModule.EYE
	for _ = 1, 2 do
		local px, pz = b.x - uz * side * JINK, b.z + ux * side * JINK
		local fx, fz = b.x - uz * side * (JINK + 1.3), b.z + ux * side * (JINK + 1.3)
		local g = arena.ground(px, b.y + 0.5, pz)
		local g2 = arena.ground(fx, b.y + 0.5, fz)
		if
			g ~= nil
			and g2 ~= nil
			and math.abs(g - b.y) < 0.05
			and math.abs(g2 - b.y) < 0.05
			and arena.sweep(b.x, b.y + chest, b.z, fx, b.y + chest, fz) == nil
			and arena.sweep(b.x, b.y + eye, b.z, fx, b.y + eye, fz) == nil
			and BotNav.roomOf(nav, px, b.y, pz) == 0
		then
			b.backX, b.backZ = b.x, b.z
			b.peekX, b.peekZ, b.peekBack = px, pz, false
			b.jink, b.jinkSide = true, side
			return true
		end
		side = -side
	end
	return false
end

-- Is there a truce between this bot and `target`, whom it takes to be at (tx, ty, tz)? (See THE
-- TRUCES: the target on its own doorstep and quiet, or in its first strides out of its spawn room and
-- yet to fire; and neither close to this bot nor squared up to it.)
local function truce(
	b: Brain,
	squad: Squad,
	state: State,
	target: number,
	tx: number,
	ty: number,
	tz: number,
	now: number
): boolean
	if not b.profile.courtesy then
		return false
	end
	local dx, dz = tx - b.x, tz - b.z
	if dx * dx + dz * dz < TRUCE_NEAR * TRUCE_NEAR and math.abs(ty - b.y) < 4 then
		return false -- it has come up to this bot
	end
	if squad.eyeOn[target] == b.id and now - (squad.eyeOnAt[target] or now) >= TRUCE_EYE then
		return false -- it has its marker on this bot
	end
	local never = -math.huge
	local fired = squad.firedAt[target] or never
	if
		now - fired >= DOOR_TRUCE - DOOR_TRUCE_SLACK and BotNav.atDoor(b.nav, 3 - b.team, tx, ty, tz, DOOR_TRUCE_STRIDE)
	then
		return true
	end
	local left = squad.leftAt[target]
	local slot = state.slots[target]
	return left ~= nil
		and slot ~= nil
		and left >= slot.spawnAt
		and now - left < OUT_TRUCE + OUT_TRUCE_SLACK
		and fired <= left
end

BotBrain.TRUCE = table.freeze({
	door = DOOR_TRUCE,
	out = OUT_TRUCE,
	near = TRUCE_NEAR,
	look = TRUCE_LOOK,
	eye = TRUCE_EYE,
})

-- Ten times a second: the target, the fight, the reload, the walk.
local function think(b: Brain, squad: Squad, state: State, poses: { [number]: Pose }, now: number, out: { Command })
	local nav = b.nav
	local rng = b.rng
	local slot = state.slots[b.id]
	b.nextThink = now + THINK
	-- the target: the nearest opponent in sight whose sighting has sunk in
	local best: number? = nil
	local bestScore = math.huge
	for eid, c in b.con do
		if now - c.seen > VIS or now - c.first < c.react then
			continue
		end
		local other = state.slots[eid]
		local pose = poses[eid]
		if other == nil or pose == nil or not other.on or other.out or other.team == b.team then
			continue
		end
		if truce(b, squad, state, eid, c.x, c.y, c.z, now) then
			continue -- not its target: it has not noticed them yet, as far as anybody can tell (THE TRUCES)
		end
		local d = math.sqrt((c.x - b.x) ^ 2 + (c.y - b.y) ^ 2 + (c.z - b.z) ^ 2)
		local score = d * (if eid == b.target then 0.7 else 1)
		if score < bestScore then
			best, bestScore = eid, score
		end
	end
	local had = b.target
	if best ~= had then
		if had ~= nil then
			local c = b.con[had]
			local other = state.slots[had]
			if best == nil and c ~= nil and other ~= nil and other.on and not other.out then
				-- lost sight of it: look at where it went, and perhaps go and see
				b.lostAt = now
				b.huntable = true
				b.lostX, b.lostY, b.lostZ = c.x, c.y, c.z
				lookAt(b, c.x, c.y + CHEST, c.z, now, rng.range(1.0, 1.8))
			end
		end
		b.target = best
		b.balls = 0
		if best ~= nil then
			b.errYaw, b.errPitch = 0, 0
			local wrong = b.profile
			b.biasRange = gauss(rng) * wrong.rangeSd * (1.5 - b.skill)
			b.biasLead = gauss(rng) * wrong.leadBias * (1.5 - b.skill)
			drawError(b)
			newBurst(b)
			b.pauseUntil = math.max(b.pauseUntil, now)
			b.sprint = false
			local pose = b.con[best] -- (what it saw of it)
			b.advanceAt = now + rng.range(0.6, 1.6)
			if had == nil then
				b.fightAt = now
				local floor = math.clamp(math.floor(pose.y / nav.arena.floorHeight + 0.5), 0, nav.arena.floors - 1)
				-- somebody is shooting, and a team-mate is beside this bot: it says it is with them
				local beside = false
				if now - (squad.firedAt[best] or -math.huge) < 2 then
					for mid, mate in state.slots do
						local mp = poses[mid]
						if
							mid ~= b.id
							and mp ~= nil
							and mate.on
							and not mate.out
							and mate.team == b.team
							and math.abs(mp.y - b.y) < 5
							and (mp.x - b.x) ^ 2 + (mp.z - b.z) ^ 2 < 900
						then
							beside = true
							break
						end
					end
				end
				if beside then
					say(b, squad, now, out, "cover")
				elseif floor ~= squad.calledFloor[b.team] or now - squad.calledAt[b.team] > 30 then
					local said = b.saidAt
					say(b, squad, now, out, "floor", floor + 1)
					if b.saidAt ~= said then
						squad.calledFloor[b.team], squad.calledAt[b.team] = floor, now
					end
				end
				-- how to fight from here
				local mag = slot.mag
				local weak = mag.reloadDoneAt ~= nil or mag.rounds <= 1 or now - b.alarm < 1.5
				local onCover = b.mode == "hold" and nav.coverAt[b.at] ~= nil
				b.stance = "stand"
				-- (nor on the ground before the other team's doors, which it only ever crosses: a bot that
				-- stopped there to fight would be standing over their way out)
				local way = b.path
				local keepOff = nav.keepOff[b.team]
				local crossing = keepOff[b.at] or (way ~= nil and way[b.leg] ~= nil and keepOff[way[b.leg]])
				local restless = now < b.pushUntil or BotNav.roomOf(nav, b.x, b.y, b.z) ~= 0 or crossing
				local passing = b.outbound and not weak and rng.next() < 0.7
				-- too far off to fire at, and not shooting at it: nothing to stop for (see ADVANCE)
				local off = math.sqrt((pose.x - b.x) ^ 2 + (pose.y - b.y) ^ 2 + (pose.z - b.z) ^ 2)
				local beyond = off > BotBrain.reach(b.profile, state.feel) and not weak
				if b.mode ~= "hold" and (restless or passing or beyond) then
					-- it has stood about long enough, or it is still in its spawn room (nobody fights
					-- from there), or it is on its way to its own storey and does not stop for
					-- everybody: it fights on the move
					b.stance = "push"
				elseif not onCover then
					local roll = rng.next()
					if weak or roll < 0.25 then
						local spot = coverFrom(b, squad, pose.x, pose.z, 20)
						if spot ~= 0 and setOut(b, squad, spot) then
							b.stance = "cover"
						end
					elseif roll < 0.5 and b.mode == "travel" then
						b.stance = "push"
					end
				end
				b.halt = b.stance == "stand" and b.mode == "travel"
			end
		end
	end
	local target = b.target
	local mag = slot.mag
	local reloading = mag.reloadDoneAt ~= nil and now < (mag.reloadDoneAt :: number)
	local cover = if b.mode == "hold" then nav.coverAt[b.at] else nil
	if target ~= nil then
		local pose = b.con[target] or b -- (what it saw of it)
		b.sprint = false
		-- too far off to fire at: it does not stand and look at them (see ADVANCE)
		local reach = BotBrain.reach(b.profile, state.feel)
		if (pose.x - b.x) ^ 2 + (pose.y - b.y) ^ 2 + (pose.z - b.z) ^ 2 > reach * reach then
			if b.halt then
				b.halt = false
				b.stance = "push"
			end
			if b.mode == "hold" and (b.peekX == nil or b.jink) and now >= b.advanceAt then
				b.advanceAt = now + rng.range(1.5, 3)
				local to = closer(b, squad, pose.x, pose.y, pose.z, reach)
				if to ~= 0 and setOut(b, squad, to) then
					b.stance = "push"
				end
			end
		end
		-- NEVER ONTO THEM: a bot whose way ends within KEEP_OFF of an opponent it is fighting on its own storey
		-- stops short, KEEP_OFF from them, and fights from there (a bot only passing by keeps going; a bot keeping
		-- a person company goes where they go; nobody stops on a door of the other team's). Found when owner D46's
		-- slower pace let a bot walk its route on to the person it was firing at.
		local way = b.path
		local last = if way ~= nil and #way > 0 then nav.nodes[way[#way]] else nil
		if
			last ~= nil
			and b.mode == "travel"
			and squad.escort[b.id] == nil
			and not nav.keepOff[b.team][b.at]
			and math.abs(pose.y - b.y) < 4
			and (last.x - pose.x) ^ 2 + (last.z - pose.z) ^ 2 < KEEP_OFF * KEEP_OFF
			and (pose.x - b.x) ^ 2 + (pose.z - b.z) ^ 2 < KEEP_OFF * KEEP_OFF
		then
			b.halt = true
			b.stance = "stand"
		end

		-- shot at while standing in the open: move
		if b.alarm > b.shiftAt and b.alarm > b.fightAt and cover == nil and (b.halt or b.mode == "hold") then
			b.shiftAt = now
			if b.peekX == nil or b.jink then
				local spot = coverFrom(b, squad, pose.x, pose.z, 16)
				if spot ~= 0 and spot ~= b.at and setOut(b, squad, spot) then
					b.stance = "cover"
				elseif b.mode == "hold" or b.path == nil then
					sidestep(b, squad, now, pose.x, pose.z)
				else
					b.stance = "push" -- on along its way rather than stand there
					b.halt = false
				end
			end
		end
		if cover ~= nil then
			if cover.low then
				-- up to shoot, down to reload and between bursts when shot at
				b.wantCrouch = reloading or (now < b.pauseUntil and now - b.alarm < 2)
			elseif b.peekX ~= nil and reloading then
				b.peekBack = true
			end
		elseif reloading and b.mode == "hold" and (b.peekX == nil or b.jink) and now - b.shiftAt > 2 then
			-- empty in the open: to cover, or at least not where it was
			local spot = coverFrom(b, squad, pose.x, pose.z, 24)
			if spot == 0 or spot == b.at or not setOut(b, squad, spot) then
				sidestep(b, squad, now, pose.x, pose.z)
			end
			b.shiftAt = now
		end
		if reloading then
			say(b, squad, now, out, "reloading")
		end
		-- a fight from one spot does not go on for ever
		if now - b.fightAt > 8 and (b.mode == "hold" or b.halt) and (b.peekX == nil or b.jink) then
			b.fightAt = now
			b.stance = "push"
			if not sidestep(b, squad, now, pose.x, pose.z) then
				setOut(b, squad, pickGoal(b, squad, state, now))
			end
		end
		-- standing in the open with somebody to fight: jink (see JINK)
		if cover == nil and (b.halt or b.mode == "hold") and now >= b.jinkAt then
			if b.peekX == nil then
				if jinkTo(b, pose.x, pose.z) then
					b.jinkAt = now + rng.range(0.35, 0.7)
				else
					b.jinkAt = now + 0.5
				end
			elseif b.jink and not b.peekBack then
				b.peekBack = true
				b.jinkAt = now + rng.range(0.35, 0.75)
			end
		end
	else
		b.halt = false
		if b.jink and b.peekX ~= nil then
			b.peekBack = true -- the fight is over: back to where it stood
		end
		-- reload when it is quiet, or when nearly empty and nobody is in sight
		if not reloading and mag.rounds < mag.capacity then
			if mag.rounds <= 2 or now - b.contactAt > QUIET then
				table.insert(out, { id = b.id, kind = "reload" })
				if now - b.contactAt < QUIET then
					say(b, squad, now, out, "reloading")
				end
			end
		end
		if b.mode == "wait" then
			if now >= b.goAt and state.phase == "live" then
				if setOut(b, squad, pickGoal(b, squad, state, now)) then
					b.fresh = false
					b.outbound = true
				else
					b.goAt = now + 0.1
				end
			end
		elseif b.mode == "travel" then
			-- sprint when nothing has been seen or heard for a while and there is some way to go
			local path = b.path
			local quiet = now - b.contactAt > QUIET and now - b.alarm > QUIET and now - b.lostAt > QUIET
			b.sprint = quiet and path ~= nil and #path - b.leg >= 1 and not b.wantCrouch
		elseif b.mode == "hold" then
			b.sprint = false
			local hunted = false
			if b.huntable and now - b.lostAt < 0.5 and rng.next() < 0.55 then
				-- just lost somebody: go and see, if it is near and not where the bot may not stand
				local d = math.sqrt((b.lostX - b.x) ^ 2 + (b.lostZ - b.z) ^ 2)
				if d < 60 then
					local node = BotNav.nearest(nav, b.lostX, b.lostY, b.lostZ, b.team)
					if not nav.keepOff[b.team][node] and nav.nodes[node].team == 0 and node ~= b.at then
						hunted = setOut(b, squad, node)
					end
				end
			end
			b.huntable = false -- decided, once
			-- the person it keeps company has moved on: so does it
			local pal = squad.escort[b.id]
			local palAt = if pal ~= nil then squad.track[pal] else nil
			local palSlot = if pal ~= nil then state.slots[pal] else nil
			if palAt ~= nil and palSlot ~= nil and palSlot.on and not palSlot.out then
				local apart = (palAt.x - b.x) ^ 2 + (palAt.z - b.z) ^ 2
				local upstairs = math.abs(palAt.y - b.y) > nav.arena.floorHeight * 0.5
				-- on its storey it moves up when they have stopped (one covers while the other
				-- moves); it goes after them at once when they are getting clean away or have
				-- taken a stair
				local stopped = palAt.vx * palAt.vx + palAt.vz * palAt.vz < 9
				if upstairs or apart > ESCORT_LOST * ESCORT_LOST or (stopped and apart > ESCORT_LEFT * ESCORT_LEFT) then
					b.holdUntil = math.min(b.holdUntil, now + 0.4)
				end
			end
			if not hunted and now >= b.holdUntil and b.peekX == nil then
				if not setOut(b, squad, pickGoal(b, squad, state, now)) then
					b.holdUntil = now + 0.5
				end
			elseif not hunted and cover ~= nil then
				if cover.low then
					-- bob: down out of sight, up to look
					if now >= b.bobAt then
						b.wantCrouch = not b.wantCrouch
						b.bobAt = now + (if b.wantCrouch then rng.range(0.8, 1.8) else rng.range(2.2, 4.5))
					end
				else
					local peeks = nav.peeks[b.at]
					if peeks ~= nil and #peeks > 0 and now >= b.peekAt then
						if b.peekX == nil then
							local peek = peeks[rng.int(1, #peeks)]
							b.peekX, b.peekZ, b.peekBack, b.jink = peek.x, peek.z, false, false
							b.backX, b.backZ = nav.nodes[b.at].x, nav.nodes[b.at].z
							b.peekAt = now + rng.range(1.6, 3.2)
							-- out from behind it, it looks where the cover faces (and a little away from
							-- the cover's edge, never into it): that is what a peek is for
							local node = nav.nodes[b.at]
							local ox, oz = peek.x - node.x, peek.z - node.z
							local reach = math.max(1e-3, math.sqrt(ox * ox + oz * oz))
							local away = rng.range(0, 0.45)
							local dx = cover.nx * math.cos(away) + ox / reach * math.sin(away)
							local dz = cover.nz * math.cos(away) + oz / reach * math.sin(away)
							b.scanYaw = wrap(math.atan2(-dx, -dz))
							b.scanPitch = 0
							b.scanAt = b.peekAt
						else
							b.peekBack = true
							b.peekAt = now + rng.range(1.5, 3.5)
						end
					end
				end
			end
		end
	end
	-- the stuck watch: a bot in play that has been nowhere else for STUCK seconds goes somewhere,
	-- wherever it was going and whoever it was fighting. "Nowhere else" is measured the way anybody
	-- watching would: every place it stood at in those seconds is within STUCK_REACH of where it stands
	-- now (a peek out and back, a sidestep and a shuffle between two near posts are not going anywhere).
	if now >= b.trailAt then
		b.trailAt = now + 1
		local trail = b.trail
		table.insert(trail, b.x)
		table.insert(trail, b.z)
		if #trail > 2 * STUCK then
			table.remove(trail, 1)
			table.remove(trail, 1)
		end
		if #trail >= 2 * STUCK then
			local stuck = true
			for k = 1, #trail, 2 do
				if (trail[k] - b.x) ^ 2 + (trail[k + 1] - b.z) ^ 2 > STUCK_REACH * STUCK_REACH then
					stuck = false
					break
				end
			end
			b.stuck = stuck
		end
	end
	if b.stuck then
		-- on its feet and off (if no route is to be had this tick, it asks again at its next thought)
		b.peekBack = b.peekX ~= nil
		b.pushUntil = now + 8
		b.stance = "push"
		if setOut(b, squad, pickGoal(b, squad, state, now)) then
			b.stuck = false
			table.clear(b.trail)
		end
	end
end

-- Walk: to the peek point, back from it, or along the path.
local function move(b: Brain, state: State, now: number, dt: number)
	local nav = b.nav
	local tx: number? = nil
	local tz = 0
	local peeking = false
	local path = b.path
	if b.peekX ~= nil then
		peeking = true
		if b.peekBack then
			tx, tz = b.backX, b.backZ
		else
			tx, tz = b.peekX, b.peekZ :: number
		end
	elseif path ~= nil and not b.halt and b.mode == "travel" then
		local node = nav.nodes[path[b.leg]]
		if node ~= nil then
			tx, tz = node.x, node.z
		end
	end
	local was = b.speed
	b.speed = 0
	if tx == nil then
		b.sprint = false
		b.ramp = 0
		return
	end
	local sprint = b.sprint and not peeking and b.crouch <= 0
	b.sprint = sprint
	-- the pace (PACE): the sprint ramp a person's client keeps, gathering pace from standing, and
	-- slowing at the end of the way
	b.ramp = if sprint then math.min(1, b.ramp + dt / Body.SPRINT_RAMP_SECS) else 0
	local speed = math.min(Body.paceSpeed(b.crouch, b.ramp, state.feel), was + ACCEL * dt)
	local dx, dz = tx - b.x, tz - b.z
	local d = math.sqrt(dx * dx + dz * dz)
	local last = peeking or (path ~= nil and path[b.leg + 1] == nil)
	if last then
		speed = math.min(speed, math.max(STOP_CRAWL, math.sqrt(2 * STOP_DECEL * d)))
	end
	local step = speed * dt
	if d <= step then
		b.x, b.z = tx, tz
		b.speed = if dt > 0 then d / dt else 0
		if peeking then
			if b.peekBack then
				b.peekX, b.peekZ, b.peekBack, b.jink = nil, nil, false, false
			end
		elseif path ~= nil then
			b.at = path[b.leg]
			b.leg += 1
			if path[b.leg] == nil then
				-- there
				b.path = nil
				b.outbound = false
				b.mode = "hold"
				local cover = nav.coverAt[b.at]
				b.holdUntil = now + (if cover ~= nil then b.rng.range(3, 7) else b.rng.range(1, 2.6))
				b.bobAt = now + b.rng.range(0.3, 1.5)
				b.peekAt = now + b.rng.range(0.8, 2)
				b.scanAt = now
				-- (the sprint bit stays up for this tick, the step it came in on; the next move,
				-- with nowhere to go, puts it down: a step is judged by the bit it was taken under)
			end
		end
	else
		b.x += dx / d * step
		b.z += dz / d * step
		b.speed = speed
	end
	local g = nav.arena.ground(b.x, b.y + 0.6, b.z)
	if g ~= nil then
		b.y = g
	end
	if b.sprint then
		b.sprintAt = now
	end
end

-- A direction to look in from the post the bot stands at: `yaw` if there is something to see that way
-- (OPEN_VIEW studs of clear view), else the nearest direction either side that has, else the longest
-- view there is. (Nobody stands guard with their nose to a wall.)
local function openYaw(b: Brain, yaw: number): number
	local views = BotNav.views(b.nav, b.at)
	local n = #views
	local step = 2 * math.pi / n
	local k = math.floor((yaw % (2 * math.pi)) / step + 0.5) % n
	if views[k + 1] >= OPEN_VIEW then
		return yaw
	end
	local rng = b.rng
	local first = if rng.next() < 0.5 then 1 else -1
	local best, bestView = k, views[k + 1]
	for away = 1, n // 2 do
		for _, side in { first, -first } do
			local j = (k + away * side) % n
			if views[j + 1] >= OPEN_VIEW then
				return wrap(j * step + rng.range(-0.2, 0.2))
			end
			if views[j + 1] > bestView then
				best, bestView = j, views[j + 1]
			end
		end
	end
	return wrap(best * step)
end

-- Where the look wants to be when there is nobody to aim at.
local function idleLook(b: Brain, squad: Squad, now: number)
	local nav = b.nav
	if now < b.lookUntil then
		local dx, dy, dz = b.lookX - b.x, b.lookY - (b.y + Body.eye(b.crouch)), b.lookZ - b.z
		if dx * dx + dz * dz > 0.25 then
			b.wantYaw, b.wantPitch = Body.yawPitch(dx, dy, dz)
			b.wantPitch = math.clamp(b.wantPitch, -1.1, 1.1)
		end
		return
	end
	local path = b.path
	if b.mode == "travel" and path ~= nil and not b.halt then
		-- along the way; near a corner, already round it
		local node = nav.nodes[path[b.leg]]
		local nextNode = nav.nodes[path[b.leg + 1]]
		if node ~= nil then
			local dx, dy, dz = node.x - b.x, node.y - b.y, node.z - b.z
			local d = math.sqrt(dx * dx + dz * dz)
			if nextNode ~= nil and d < 5 then
				local k = 1 - d / 5
				dx += (nextNode.x - node.x) * k
				dy += (nextNode.y - node.y) * k
				dz += (nextNode.z - node.z) * k
			end
			if dx * dx + dz * dz > 0.04 then
				b.wantYaw, b.wantPitch = Body.yawPitch(dx, dy, dz)
				b.wantPitch = math.clamp(b.wantPitch * 0.8, -0.6, 0.6)
			end
		end
		return
	end
	-- at a post: look about. Towards the side the cover faces, where the team last saw somebody,
	-- down the links from here; over the atrium, up and down as well
	if now >= b.scanAt then
		local rng = b.rng
		b.scanAt = now + rng.range(1.1, 2.6)
		local node = nav.nodes[b.at]
		local cover = nav.coverAt[b.at]
		local spot = squad.spot[b.team]
		local roll = rng.next()
		local yaw = b.yaw + rng.range(-1.6, 1.6)
		local pitch = 0
		if roll < 0.35 and now - spot.at < 15 then
			local dx, dy, dz = spot.x - b.x, spot.y + CHEST - (b.y + Body.eye(b.crouch)), spot.z - b.z
			if dx * dx + dz * dz > 1 then
				yaw, pitch = Body.yawPitch(dx, dy, dz)
				yaw += rng.range(-0.3, 0.3)
			end
		elseif roll < 0.7 and cover ~= nil then
			-- over low cover; past the edges of high cover, not at it
			local off = if cover.low
				then rng.range(-0.7, 0.7)
				else rng.range(0.6, 1.3) * (if rng.next() < 0.5 then -1 else 1)
			yaw = math.atan2(-cover.nx, -cover.nz) + off
		elseif node ~= nil then
			local list = nav.adjacent[b.at]
			if #list >= 3 then
				local k = (rng.int(1, #list // 3) - 1) * 3 + 1
				local to = nav.nodes[list[k]]
				yaw = math.atan2(-(to.x - node.x), -(to.z - node.z)) + rng.range(-0.25, 0.25)
			end
		end
		local arena = nav.arena
		if math.abs(b.x) < arena.atrium + 12 and math.abs(b.z) < arena.atrium + 12 and rng.next() < 0.6 then
			-- beside the atrium, with a view of it: across it, at the other storeys (down as far as
			-- there is something to see over the rail)
			local across = math.atan2(b.x, b.z) + rng.range(-0.5, 0.5)
			local views = BotNav.views(nav, b.at)
			local step = 2 * math.pi / #views
			if views[math.floor((across % (2 * math.pi)) / step + 0.5) % #views + 1] >= OPEN_VIEW then
				yaw = across
				pitch = rng.range(-BotNav.dip(nav, b.at), 0.45)
			end
		end
		if pitch == 0 and not b.wantCrouch then
			yaw = openYaw(b, yaw) -- (a look up or down the atrium is a view of its own)
		end
		b.scanYaw, b.scanPitch = wrap(yaw), math.clamp(pitch, -1.1, 1.1)
	end
	b.wantYaw, b.wantPitch = b.scanYaw, b.scanPitch
end

-- One server tick of one bot. Appends its commands to `out`; writes its pose to `poses`.
function BotBrain.step(
	b: Brain,
	squad: Squad,
	state: State,
	poses: { [number]: Pose },
	now: number,
	dt: number,
	out: { Command }
)
	local slot: Slot? = state.slots[b.id]
	if slot == nil or not slot.on or not b.placed then
		return
	end
	local p = b.profile
	local pose = poses[b.id]
	if pose == nil then
		pose = { x = b.x, y = b.y, z = b.z, yaw = b.yaw, pitch = b.pitch, crouch = b.crouch, bits = 0 }
		poses[b.id] = pose
	end
	if slot.out then
		-- tagged: it stands where it stood until the service puts it somewhere
		if not b.wasOut then
			b.wasOut = true
			b.target = nil
			b.sprint = false
			b.speed = 0
			release(b, squad)
			say(b, squad, now, out, "out")
		end
		return
	end
	if state.phase ~= "live" then
		-- the briefing and the end card: it stands
		b.speed = 0
		pose.x, pose.y, pose.z, pose.yaw, pose.pitch, pose.crouch, pose.bits =
			b.x, b.y, b.z, b.yaw, b.pitch, b.crouch, 0
		return
	end
	-- the senses
	local whizz = b.whizz
	for i = #whizz, 1, -1 do
		local w = whizz[i]
		if w.at <= now then
			BotBrain.alert(b, w.x, w.y, w.z, now)
			table.remove(whizz, i)
		end
	end
	local alertAt = b.alertAt
	if alertAt ~= nil and now >= alertAt then
		b.alertAt = nil
		b.alarm = now
		if b.target == nil then
			lookAt(b, b.alertX, b.alertY, b.alertZ, now, b.rng.range(1.2, 2))
			local cover = if b.mode == "hold" then b.nav.coverAt[b.at] else nil
			if cover ~= nil and cover.low then
				b.wantCrouch = true -- duck
				b.bobAt = now + b.rng.range(0.6, 1.3)
			elseif cover ~= nil then
				b.peekBack = b.peekX ~= nil
				b.peekAt = now + b.rng.range(0.8, 1.6)
			elseif b.mode == "hold" and now - b.shiftAt > 1.5 then
				local spot = coverFrom(b, squad, b.alertX, b.alertZ, 18)
				if spot == 0 or spot == b.at or not setOut(b, squad, spot) then
					sidestep(b, squad, now, b.alertX, b.alertZ)
				end
				b.shiftAt = now
			end
		end
	end
	local tag = b.tagSeen
	if tag ~= nil and now - tag.at > TAG_SEEN_FOR then
		b.tagSeen = nil -- (too long ago to take it in now)
	elseif tag ~= nil and now >= b.nextSight and squad.sightLeft > 0 then
		-- this sight check is spent on whether it saw a team-mate struck: a clear line to the spot
		b.tagSeen = nil
		b.nextSight = now + 1 / p.sightHz
		squad.sightLeft -= 1
		squad.sweeps += 1
		if b.nav.arena.sweep(b.x, b.y + Body.eye(b.crouch), b.z, tag.x, tag.y, tag.z) == nil then
			BotBrain.alert(b, tag.ox, tag.oy, tag.oz, now)
		end
	elseif now >= b.nextSight then
		see(b, squad, state, poses, now)
	end
	if now >= b.nextThink then
		think(b, squad, state, poses, now, out)
	end
	move(b, state, now, dt)
	-- DUCK: standing its ground and going nowhere, it gets down while it reloads and for a moment after
	-- it is shot at: wholly hidden behind low cover or a rail, and a smaller mark anywhere else
	local mag = slot.mag
	local reloading = mag.reloadDoneAt ~= nil and now < (mag.reloadDoneAt :: number)
	local ducking = (b.mode == "hold" or b.halt)
		and b.peekX == nil
		and b.speed == 0
		and (reloading or now - b.alarm < DUCK_SECS)
	local down = b.wantCrouch or ducking
	b.crouch = Body.crouchStep(b.crouch, down, dt, state.feel)
	-- the look
	local target = b.target
	local tpose = if target ~= nil then poses[target] else nil
	local contact = if target ~= nil then b.con[target] else nil
	local aiming = false
	local range = 0
	local leadYaw, leadPitch = 0, 0
	local ex, ey, ez = b.x, b.y + Body.eye(b.crouch), b.z
	local feel = state.feel
	-- where the target is, as far as this bot knows: where it last SAW it, carried on at the speed it
	-- was going then. It never reads where a body it cannot see has got to.
	local tx, ty, tz = 0, 0, 0
	local ax, ay, az = 0, 0, 0 -- from its eye to the middle of the target, as far as it knows
	if target ~= nil and tpose ~= nil and contact ~= nil and now - contact.seen <= VIS then
		aiming = true
		local since = now - contact.seen
		tx, ty, tz = contact.x + contact.vx * since, contact.y, contact.z + contact.vz * since
		-- the middle of its shape; its head when that is all that shows
		local cy = ty
			+ (
				if contact.high
					then headOf(contact.crouch)
					else (Body.LOW + Body.top(contact.crouch) - Body.RADIUS) * 0.5
			)
		local dx, dy, dz = tx - ex, cy - ey, tz - ez
		local d = math.sqrt(dx * dx + dy * dy + dz * dz)
		ax, ay, az = dx, dy, dz
		local flight = d / feel.ballSpeed * b.lead * (1 + b.biasLead)
		local wx, wz = tx + contact.vx * flight, tz + contact.vz * flight
		local vx, vy, vz = Ballistics.aim(ex, ey, ez, wx, cy, wz, feel.ballSpeed, feel.ballDrop)
		local yaw, pitch = Body.yawPitch(vx, vy, vz)
		-- the drop it allows for is the drop at the range it takes them to be at (AIM)
		local _, level = Body.yawPitch(wx - ex, cy - ey, wz - ez)
		pitch += (pitch - level) * b.biasRange
		local sigma = spread(b, d, math.sqrt(contact.vx * contact.vx + contact.vz * contact.vz))
		b.wantYaw = wrap(yaw + b.errYaw * sigma)
		b.wantPitch = math.clamp(pitch + b.errPitch * sigma * 0.6, -1.4, 1.4)
		-- a moving target turns the aim: the look turns with it as well as towards it
		if b.aimed == target then
			leadYaw, leadPitch = wrap(yaw - b.aimYaw), pitch - b.aimPitch
		end
		b.aimed, b.aimYaw, b.aimPitch = target, yaw, pitch
		range = d
	end
	if not aiming then
		b.aimed = nil
		idleLook(b, squad, now)
	end
	-- turn towards it, no faster than a body turns
	local most = p.turn * dt
	local k = math.min(1, p.gain * dt)
	b.yaw = wrap(b.yaw + math.clamp(wrap(b.wantYaw - b.yaw) * k + leadYaw, -most, most))
	b.pitch = math.clamp(b.pitch + math.clamp((b.wantPitch - b.pitch) * k + leadPitch, -most, most), -1.5, 1.5)
	-- has it been facing its target? (see FACING)
	if aiming then
		local lx, ly, lz = Body.look(b.yaw, b.pitch)
		if b.facedWho ~= target or ax * lx + ay * ly + az * lz < math.cos(FACING) * range then
			b.facedWho, b.facedAt = target, now
		end
	else
		b.facedWho = nil
	end
	-- fire? Only along the look as it now is, and only when it has settled on the aim: within
	-- Profile.settle, or close up within a share of how wide the target looks (nobody waits for a
	-- perfect line on somebody filling the screen; what is left over is more error)
	local settle = if aiming then math.max(p.settle, SETTLE_NEAR * math.atan(Body.RADIUS / math.max(range, 1))) else 0
	if
		aiming
		and target ~= nil
		and tpose ~= nil
		and contact ~= nil
		and now >= b.pauseUntil
		and math.abs(wrap(b.wantYaw - b.yaw)) <= settle
		and math.abs(b.wantPitch - b.pitch) <= settle
		and now - contact.first >= math.max(contact.react, p.faced)
		and now - b.facedAt >= p.faced
		and range <= BotBrain.reach(p, feel)
		and not b.sprint
		and now - b.sprintAt >= Body.SPRINT_FIRE_DELAY + 0.02
		and BotNav.roomOf(b.nav, b.x, b.y, b.z) == 0
		and BotNav.roomOf(b.nav, tx, ty, tz) == 0
		and not truce(b, squad, state, target, tx, ty, tz, now)
		and Rules.canBeHit(state, target, now)
		and Rules.canFire(state, b.id, now)
	then
		local lx, ly, lz = Body.look(b.yaw, b.pitch)
		table.insert(out, {
			id = b.id,
			kind = "fire",
			ox = ex,
			oy = ey,
			oz = ez,
			vx = lx * feel.ballSpeed,
			vy = ly * feel.ballSpeed,
			vz = lz * feel.ballSpeed,
		})
		b.balls += 1
		b.burst -= 1
		b.biasRange *= p.walkIn
		b.biasLead *= p.walkIn
		if b.burst <= 0 then
			newBurst(b)
			b.pauseUntil = now + b.rng.range(p.pauseMin, p.pauseMax) * (1.3 - 0.6 * b.skill)
		end
		drawError(b)
	end
	-- the pose everybody else is shown
	local bits = 0
	if down then
		bits += BIT.crouch
	end
	if b.sprint then
		bits += BIT.sprint
	end
	pose.x, pose.y, pose.z, pose.yaw, pose.pitch, pose.crouch, pose.bits = b.x, b.y, b.z, b.yaw, b.pitch, b.crouch, bits
end

return BotBrain
