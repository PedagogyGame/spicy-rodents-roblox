--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Animation.AnimationDriver
-- D3: animation is local on every client. Each client creates its own Animator on every body it
-- can see (so no track ever replicates), picks the clip from what the body is doing, and keeps the
-- track running across a possession handoff: the same rule animates an AI body, another player's
-- body and one's own, so "mid-stride" is continuous by construction (BUILD_PLAN §1.5 step 5).
-- Humans: Roblox's own default R15 animations (the stock Animate script's idle 507766388, walk
-- 507777826, run 507767714, jump 507765000, fall 507767968; public, owned by Roblox, referenced not
-- uploaded; a seated driver plays the stock sit 2506281703) chosen by speed, the walk/run rate
-- scaled to the speed so feet do not slide.
-- Four-legged bodies (squirrel, Spicy Rodent, fox, deer): the procedural gait (Animation/Gait) on
-- their RigSpec Motor6Ds (leg swing, knee bend, body bob, head nod, tail sway) set every Stepped.
-- Speed is the body's observed speed (smoothed; horizontal for humans, 3D for animals so climbing
-- animates), which works the same for anchored AI bodies moved by the server and for client-owned
-- bodies. For AI bodies the server's `ClipT0` attribute aligns the clip phase across clients when a
-- track starts.
-- Visual root (owner playtest 2026-11-09: bodies bounced up and down and stood half in the grass):
-- the visible body hangs off the root through the Motor6D named Root, so its C0 carries a client-only
-- vertical offset and the root itself (the gameplay position the server sees) never moves.
--   * Height smoothing (settle): a critically damped follower with limited velocity feed-forward
--     tracks the rendered root height (read in RenderStepped, after physics), so slopes and climbs
--     are followed without lag while ground-sampling steps, kerbs, jitter and replication steps are
--     eased out; it rises faster than it settles, so feet do not hang in a kerb for long.
--   * Ground contact: AI bodies (anchored roots, placed on World/Height's analytic ground by the
--     server) standing near the terrain are lifted or lowered onto what is really under their feet: a
--     short downward ray from just above the feet, a few times a second, against collidable town parts
--     and the voxel terrain (whose surface can sit up to about a stud above the analytic height).
--     Possessed bodies stand on their own motor's raycast ground or Humanoid, so they get smoothing
--     only (people none); squirrels up trees and on roofs keep their route heights.
--   * Lying along the ground (owner D56): an AI squirrel's probe asks the ground under all four paws
--     (Shared/Movement/GroundPose) and the visible body is pitched and rolled about its soles to lie along it, as
--     a held squirrel is drawn (Movement/SquirrelVisual); until D56 it stood level on the ground under its hind
--     toes, its fore paws and head in any rise. Liveliness then adds only the slope its root does not show.
--   * The paws on the ground as this client draws them (owner D56, Animation/FootGuard): a hero body on the ground,
--     held or not, has its four toe bones' drawn height (Bone.TransformedWorldCFrame: the clip, the layers and the
--     Root bone's offset as this client evaluates them) measured against the game's ground under each toe
--     (Opts.groundAt, ClientWorld's) ten times a second; paws drawn more than 0.12 st under it or 0.25 over it get an
--     eased correction of the Root bone's offset (at most a stud), gone again once they are within those. Warned
--     once per body (the measure), and shown on the owner's lawn readout. Where the drawn pose cannot be read it does
--     nothing.
--   * Kinematic bodies (Controllers/KinematicPose: the held squirrel) draw their own eased pose, so
--     nothing is layered on it: no height smoothing, no probe; the stride phase advances at the motor's
--     cadence and the swing follows the motor's speed, never the observed displacement. Whatever
--     offset the body carried as an AI decays at v5.4's 23/s, the same rate the controller's drawn point
--     eases onto its own ground, so a possession hands over without a step.
-- Patients (owner 2026-11-10, the bite-to-hospital sequence): the server writes a Med attribute on a
-- bitten body (Server/Infection/InfectionService). An AI body with Med "down" (collapsed at a scene)
-- or "treated" (in a hospital bed) plays the stock sit clip and is lowered through the same
-- visual-root offset: sitting on the ground, or on the cot (Infection/HospitalLayout.BED.top above
-- the floor). The stock sit is a chair sit (knees bent, shins straight down), which on the ground put
-- everything below the knee under the pavement and on a cot through the mattress: the knees and
-- ankles are straightened after the Animator has written them (Stepped), so the legs lie flat in
-- front of the patient. A patient on the stretcher ("stretcher": wheeled to the ambulance and into the hospital, owner
-- D46) sits up on it as on a cot, whether it moves or not (Render/MedicalView draws the stretcher under them). Someone
-- with the symptoms ("symptomatic") staggers: the visible body sways about the soles. A body a player
-- holds is never posed. Render/MedicalView draws the rest of the attribute (red eyes, hiding).
-- Walk or run: with one threshold a body moving at about that speed (a cured person walking home at
-- 9 studs/s, the ambulance crew at 8.6) flipped between the two clips many times a second, each flip
-- restarting a 0.2 s cross-fade: the observed speed ripples with the replication steps. The choice
-- now has a band (gaitClip) and its own slower speed (pace).
-- People move smoothly and torso-led (owner D27; Animation/PeopleMotion has the numbers): a computer-run person
-- near the camera is drawn following its root (place and facing, through the same visual root), and its clip keeps
-- pace with the drawn body, not with the steps its root arrives in; on every person walking or running (computer-run
-- or held) the hips' and chest's roll and yaw from the stock clip are cut to a small counter-swing, the chest leans
-- forward with the pace and turns into a turn first. Written after the Animator, in Stepped, as the patients' legs.
-- The bite scene and the hospital (owner D55: "better diverse animations for when that happens, for those characters"):
-- the server writes what a person there is doing as the body's Act attribute (and its ActStyle: the scene plan's side,
-- wave, pacing and tempo; Server/Infection/InfectionService), and Infection/SceneActs gives the pose: offsets laid on
-- the joints after the Animator (Stepped, as the patients' legs: what the clip gave each joint, times the act's turn;
-- nothing applied twice), eased in and out at ACT_RATE so one act blends into the next. A kneeling act lowers the body
-- as the "kneel" task does (the sit clip), lying back lowers it further. AI bodies only (a held body forced to sit by
-- the bite's haze is anchored and the server's, so it is posed too). Hips and chest of a walker are left to the
-- torso's steadying (Animation/PeopleMotion): the pacer's act is arms and head only.
--   actTask(act, task) -> task (pure: "kneel" for a kneeling act); actDrop(act) -> studs (pure: lying back)
-- No side effects on require.
-- A sculpted hero squirrel (Server/Assets/HeroArt, attribute Hero) plays its own authored clips (owner
-- 2026-11-10: the run looked "rigid, unalive": the procedural gait only swings the legs under a stiff body,
-- while the authored run is a bounding gallop with the spine stretching and gathering and the tail
-- streaming and waving). heroClip picks the clip from what the body is doing (the kinematic controller's
-- mode for a held body; the root's attitude and speed for the others) and heroRate keeps the cycle in
-- step with the motor's stride. If a clip cannot be loaded the body falls back to the procedural gait.
-- Interface: start(opts) -> Driver; Driver.stop(); DEFAULT_CLIPS; newSettle(); settle(state, y, dt) (pure);
--   clipSpeed(speed, nominal?) -> playback speed (pure); gaitJoints(model) -> joints, tailCount;
--   heroClip(mode, speed, stalk, action?, was?, braking?) -> clip name (pure); heroRate(name, speed,
--   cadence?, length, airSeconds?) -> playback speed (pure); heroStart(name, action?) -> seconds (pure);
--   heroBraking(speed, slowing) -> boolean (pure); heroSettle(name, time, length, speed, slowing, rate) ->
--   playback speed (pure);
--   heroTracks(tracks, current, want, track, loop, rate, startAt?) -> clip now playing; HERO. The
--   Spicy Rodent's hero body also gets Animation/Creep's twitches on top:
--   heroLayers(rig, t, seed, live?, trick?) -> { [bone]: { rx, ry, rz } } (pure); creepSeed(name) -> seed (pure).
--   The air trick (owner D17; Shared/Movement/AirTrick): a squirrel's barrel roll and wiggle, from its own motor for the
--   held body (KinematicPose trick, trickLeft) and from the server's AirTrick / AirTrickAt attributes for every other;
--   trickOf(kin?, kind, at, now) -> (kind, elapsed)? (pure). On a hero rig it is one more layer (heroLayers' `trick`);
--   on a part-built puppet the roll and the shimmy go on its Root joint. Each move's sound plays once at the body.
--   Every hero body near the camera also gets Animation/Liveliness (how it answers its own movement, and what it
--   does while it pauses: Animation/Idle): liveSample(cf, speed, mode, kin?, time, far, perch?, stance?) ->
--   Liveliness.Sample (pure). Where a body pauses (owner D55) is its controller's word for a held body
--   (KinematicPose.perch) and, for the others near the camera, the route under its feet (Opts.perchAt, a few
--   times a second while it stands). On a narrow perch the Idle clip is held at its first frame (heroIdle:
--   centred over its paws, which Liveliness draws in onto the line) and the life comes from the layer.
--   seated(seatPart, ride) -> boolean (pure); standing(ride) -> boolean (pure: a balloon's rider, owner D48);
--   seatClip(vehicleKind) -> "sit" | "idle" (pure: the electric scooter's
--   rider stands, owner D29); medOf(med, tumble) -> the patient's pose shown (pure: a body knocked over by a shared
--   vehicle, its Tumble attribute "down", sits on the ground as a patient does); medPose(med, footDrop) -> { clip, drop, flat } (pure);
--   taskPose(task, footDrop) -> { clip, drop, flat } (pure: a member of staff at work, the body's Task attribute);
--   pose(med, task, footDrop) -> the one that applies (pure); actTask, actDrop (D55, below); gaitClip(current, pace, runAbove?) -> "walk" |
--   "run" (pure); pace(prev, inst, dt) -> studs/s (pure); sway(med, t, seed) -> roll, pitch (pure);
--   FLAT_JOINTS

local Gait = require("./Gait")
local Creep = require("./Creep")
local Liveliness = require("./Liveliness")
local Idle = require("./Idle")
local FootGuard = require("./FootGuard")
local PeopleMotion = require("./PeopleMotion")
local KinematicPose = require("../Controllers/KinematicPose")
local Import = require("../Import")
local AirTrick = Import.shared("Movement/AirTrick") :: typeof(require("../../shared/Movement/AirTrick"))
local GroundPose = Import.shared("Movement/GroundPose") :: typeof(require("../../shared/Movement/GroundPose"))
local PossessionState =
	Import.shared("Actors/PossessionState") :: typeof(require("../../shared/Actors/PossessionState"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local Balloon = Import.shared("Rides/Balloon") :: typeof(require("../../shared/Rides/Balloon"))
local HeroAssets = Import.shared("Actors/HeroAssets") :: typeof(require("../../shared/Actors/HeroAssets"))
local VehicleKinds = Import.shared("Vehicles/VehicleKinds") :: typeof(require("../../shared/Vehicles/VehicleKinds"))
-- (a module reached through Import carries its values' types but not its exported type names:
-- this is the same type, taken from a value)
type HeroClip = typeof(HeroAssets.CLIPS.squirrel.Idle)
local HospitalLayout =
	Import.shared("Infection/HospitalLayout") :: typeof(require("../../shared/Infection/HospitalLayout"))
local SceneActs = Import.shared("Infection/SceneActs") :: typeof(require("../../shared/Infection/SceneActs"))

export type ClipSet = {
	idle: string?,
	walk: string?,
	run: string?,
	jump: string?,
	fall: string?,
	sit: string?,
	nominalRun: number?,
	nominalWalk: number?,
}

export type Opts = {
	container: Instance, -- the folder whose child Models are bodies
	clips: { [string]: ClipSet }?, -- by Species attribute
	walkAbove: number?, -- studs/s (default 0.4)
	runAbove: number?, -- studs/s (default 9)
	-- the kind of route (Routes/Registry.KINDS) a body's feet stand on at this point, if any, and whether it is
	-- inside a hollow tree: what an idle body not held by this client pauses on (Animation/Idle.contextOf)
	perchAt: ((x: number, y: number, z: number) -> (string?, boolean?))?,
	-- the ground a body's paws stand on (the motor's own: Client/World/ClientWorld.groundAt), for the foot guard;
	-- without it, a ray against what collides
	groundAt: ((x: number, z: number, refY: number) -> number)?,
}

export type Driver = {
	stop: () -> (),
	bodies: () -> number,
}

-- `motor` is a Motor6D on a part-built puppet and a Bone on a skinned hero model: both carry Transform
type Joint = { motor: any, kind: string, leg: string?, index: number? }

type Entry = {
	body: Model,
	root: BasePart,
	animator: Animator?,
	humanoid: Humanoid?, -- seated in a car (SeatPart set): the sit clip, not a run at car speed
	species: string,
	tracks: { [string]: AnimationTrack },
	current: string?,
	lastPos: Vector3,
	speed: number,
	vy: number,
	-- procedural gait (animals)
	gait: Gait.Params?,
	joints: { Joint },
	tailN: number,
	phase: number,
	-- visual root: the Root Motor6D's C0, or the root-side Attachment of a Root AnimationConstraint
	rootJoint: Motor6D?,
	rootAttach: Attachment?,
	baseC0: CFrame,
	footDrop: number, -- studs from the root down to the soles at rest
	settle: Settle,
	fix: number, -- studs, the ground-contact correction now (eased)
	fixTarget: number,
	-- a squirrel's attitude on the ground under its paws (owner D56, Movement/GroundPose): nose-up pitch and roll
	-- (+: right side up) about its soles, now (eased) and as the last probe found them
	groundPitch: number,
	groundRoll: number,
	groundPitchTarget: number,
	groundRollTarget: number,
	nextProbe: number,
	anchored: boolean,
	applied: number,
	kin: boolean, -- a kinematic controller drew this body last frame
	hero: { [string]: HeroClip }?, -- a sculpted hero rig playing its authored clips
	biteSeen: number?, -- the body's BiteAt attribute as last seen (biteDue)
	biteTrack: AnimationTrack?, -- the Bite clip, played over whatever the body is doing
	windSeen: number?, -- the body's PounceAt attribute as last seen (the pounce's wind-up)
	windTrack: AnimationTrack?, -- the start of the Pounce clip: the rodent gathering itself
	windStop: number?, -- os.clock() when the wind-up's crouch is let go
	pickSeen: number?, -- the body's PickAt attribute as last seen (a nut picked up)
	pickStop: number?, -- os.clock() when the pick-up's dip is let go
	trickSeen: number?, -- the air trick: the start (server time) of the last move whose sound was played
	mode: string, -- what a hero body is doing (heroClip's mode), for Animation/Liveliness
	perch: string?, -- where it pauses (Animation/Idle.contextOf), for the Idle clip and Animation/Liveliness
	perchKind: string?, -- (a body not held here: the route kind under its feet, Opts.perchAt, as last looked up)
	perchHollow: boolean?,
	perchNext: number, -- os.clock() of the next look
	-- what is layered on a hero's clips (heroLayers: Animation/Liveliness, and the Spicy Rodent's
	-- Animation/Creep): the bones by name, what the clip last gave each and what was last written to it
	-- (so an offset is never applied twice)
	-- the paws kept on the ground as drawn here (Animation/FootGuard; hero bodies only): its state and the toe bones
	guard: FootGuard.State?,
	toes: { any },
	creep: {
		seed: number,
		rig: string,
		live: Liveliness.State,
		bones: { [string]: any },
		base: { [any]: CFrame },
		wrote: { [any]: CFrame },
	}?,
	med: any, -- the body's Med attribute (a patient's pose), or "down" while its Tumble attribute says so (medOf)
	task: any, -- the body's Task attribute (a member of staff at work: Shared/Attractions/AlleyStaff)
	taskConn: RBXScriptConnection?,
	act: any, -- D55: the body's Act attribute (Infection/SceneActs)
	actStyle: any, -- its ActStyle, parsed (SceneActs.Style)
	actConn: RBXScriptConnection?,
	styleConn: RBXScriptConnection?,
	motors: { [string]: any }, -- the R15 joints by name (Motor6Ds or AnimationConstraints)
	actAngles: { [string]: { number } }, -- the act's turn on each joint now (eased toward the act's pose)
	actJoint: { [string]: { base: CFrame, wrote: CFrame? } }, -- what the clip last gave each, and what was written
	medConn: RBXScriptConnection?,
	tumbleConn: RBXScriptConnection?,
	drop: number, -- studs the pose lowers the body by, now (eased)
	pace: number, -- studs/s, smoothed more slowly than `speed`: only picks walk or run
	legs: { any }, -- the knee and ankle joints a sitting patient's legs are straightened at
	lean: number, -- 0..1: how much of the stagger sway is on (eased)
	roll: number, -- rad the visible body leans by now (about the soles)
	pitch: number,
	-- people (Animation/PeopleMotion; nil for every other body): the drawn body following its root, where the visible
	-- body is drawn from the root now (studs and rad), and the hips' and chest's joints with what the clip last gave
	-- each and what was last written to it
	follow: PeopleMotion.Follow?,
	dx: number,
	dz: number,
	dyaw: number,
	torso: { { joint: any, chest: boolean, base: CFrame, wrote: CFrame? } }?,
	torsoW: number, -- 0..1: how much of the steadying is on (eased: walking or running, near the camera)
	twist: number, -- rad the chest is turned toward where the person is going
	bend: number, -- rad the chest leans forward
}

-- The visual-height follower's state (AnimationDriver.newSettle): the visual height and velocity, and
-- rings of the last root heights (with their times) and short-baseline velocities.
export type Settle = {
	y: number,
	v: number,
	live: boolean,
	clock: number,
	hy: { number },
	ht: { number },
	head: number,
	vel: { number },
	vi: number,
}

local AnimationDriver = {}

-- Visual root tuning (studs, seconds, rad/s).
AnimationDriver.RISE = 30 -- omega while the visual body is below the root (catch up fast)
AnimationDriver.FALL = 12 -- omega while it is above (settle smoothly)
AnimationDriver.MAX_LAG = 0.6 -- the visual body never strays further than this from the root
AnimationDriver.SNAP = 6 -- a jump bigger than this in one frame is a teleport: no easing
AnimationDriver.PROBE_EVERY = 0.25
AnimationDriver.PROBE_RANGE = 320 -- only bodies this close to the camera are probed
AnimationDriver.PROBE_UP = 1.6 -- the ray starts this far above the soles (starts inside a hedge: ignored)
AnimationDriver.FIX_MIN = -0.75
AnimationDriver.FIX_MAX = 1.4
AnimationDriver.CLEARANCE = 0.04 -- soles rest this much above the surface found
AnimationDriver.NEAR_GROUND = 2 -- only soles this close to the terrain are probed (not squirrels up trees)
-- (owner D56) a squirrel whose ground is within this of the terrain's height lies along the ground under its paws (a
-- fence, a roof or a bough it stands on is not ground: it stays level)
AnimationDriver.GROUND_FIT = 1.5
AnimationDriver.KIN_RATE = 23 -- 1/s: a kinematic body sheds its carried offset at v5.4's visual easing rate
AnimationDriver.SIT_SEAT = 1.35 -- studs from an R15 root down to what the sit clip sits on
AnimationDriver.POSE_RATE = 6 -- 1/s: how fast a patient sinks into (or rises out of) the pose
AnimationDriver.RUN_BAND = 1.5 -- studs/s either side of runAbove in which the walk or run clip is kept
AnimationDriver.PACE_TAU = 0.3 -- s: the smoothing of the speed that picks walk or run
AnimationDriver.SWAY_RATE = 3 -- 1/s: how fast the stagger comes on and goes
-- a body not held by this client: the route under its feet is looked up about `every` seconds while it moves
-- slower than `below` studs/s near the camera (Opts.perchAt)
AnimationDriver.PERCH = { every = 0.4, below = 1 }
-- the R15 joints straightened on a sitting patient (Motor6Ds, or AnimationConstraints on newer rigs)
AnimationDriver.FLAT_JOINTS = table.freeze({ "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" })

local SHORT, BASE, MEDIAN_N = 3, 12, 7 -- frames: short and long velocity baselines; median window
local scratch: { number } = table.create(MEDIAN_N, 0)

function AnimationDriver.newSettle(): Settle
	return {
		y = 0,
		v = 0,
		live = false,
		clock = 0,
		hy = table.create(BASE + 1, 0),
		ht = table.create(BASE + 1, 0),
		head = 1,
		vel = table.create(MEDIAN_N, 0),
		vi = 1,
	}
end

-- settle(state, y, dt): one frame of the visual-height follower towards the rendered root height y;
-- returns the offset (visual - root) to apply. Pure (Lune-tested; tuned against simulated slopes,
-- kerbs, drops, ground-sampling jitter, the squirrel motor's downhill hop seen through BodyDriver's
-- one-frame extrapolation, and network-update staircases). A critically damped spring (faster while
-- the body is below the root) with velocity feed-forward, so slopes and trunk climbs are followed
-- without lag; the feed-forward is minmod(median of 3-frame velocities, 12-frame velocity): a
-- one-frame step or a back-and-forth jitter feeds nothing forward, so it is eased, not overshot.
function AnimationDriver.settle(st: Settle, y: number, dt: number): number
	local ring = BASE + 1
	if not st.live or dt <= 0 or math.abs(y - st.y) > AnimationDriver.SNAP then
		st.y, st.v, st.live = y, 0, true
		for i = 1, ring do
			st.hy[i], st.ht[i] = y, st.clock
		end
		for i = 1, MEDIAN_N do
			st.vel[i] = 0
		end
		return 0
	end
	st.clock += dt
	st.head = st.head % ring + 1
	st.hy[st.head], st.ht[st.head] = y, st.clock
	local s = (st.head - 1 - SHORT) % ring + 1
	local b = (st.head - 1 - BASE) % ring + 1
	local ds, db = st.clock - st.ht[s], st.clock - st.ht[b]
	st.vi = st.vi % MEDIAN_N + 1
	st.vel[st.vi] = if ds > 0 then (y - st.hy[s]) / ds else 0
	table.move(st.vel, 1, MEDIAN_N, 1, scratch)
	table.sort(scratch)
	local short = scratch[(MEDIAN_N + 1) // 2]
	local long = if db > 0 then (y - st.hy[b]) / db else 0
	local rv = if short * long > 0 then (if math.abs(short) < math.abs(long) then short else long) else 0
	-- the target moves at rv through the frame; semi-implicit substeps (stable for any frame time)
	local w = if st.y < y then AnimationDriver.RISE else AnimationDriver.FALL
	local span = math.min(dt, 0.1)
	local n = math.clamp(math.ceil(span * 480), 1, 48)
	local h = span / n
	local yv, v = st.y, st.v
	for j = 1, n do
		local target = y - rv * (span - j * h)
		v += (w * w * (target - yv) + 2 * w * (rv - v)) * h
		yv += v * h
	end
	local off = math.clamp(yv - y, -AnimationDriver.MAX_LAG, AnimationDriver.MAX_LAG)
	st.y, st.v = y + off, v
	return off
end

-- Roblox's stock R15 animations (public, owned by Roblox: the default Animate script's IDs). The
-- animals use the procedural Gait (the S7 test clip 92005834447457 stays for the clip pipeline only).
-- start() falls back to this table, so it must exist: without it every body's add() and the whole
-- per-frame step throw (tests/unit/anim_gait.spec.luau pins it).
AnimationDriver.DEFAULT_CLIPS = {
	human = {
		idle = "rbxassetid://507766388",
		walk = "rbxassetid://507777826",
		run = "rbxassetid://507767714",
		jump = "rbxassetid://507765000",
		fall = "rbxassetid://507767968",
		sit = "rbxassetid://2506281703", -- the stock R15 Animate sit
		-- The stock R15 walk and run are authored for Roblox's default 16 st/s: Roblox's own Animate
		-- script plays them at speed / 16. This said 6 for the walk, so a townsperson strolling at 2 to
		-- 4 st/s cycled their legs nearly three times too fast (owner 2026-11-10: "people wandering
		-- around who seem to sort of always be running in place").
		nominalWalk = 16,
		nominalRun = 16,
	},
} :: { [string]: ClipSet }

-- medPose(med, footDrop): how an AI body with this Med attribute is posed: the clip to play (nil =
-- the usual choice by speed), how far the visible body is lowered (studs), and whether the legs are
-- laid flat (FLAT_JOINTS straightened). `footDrop` is the body's root height above its soles. A
-- collapsed person sits on the ground; a patient in a bed sits up on the cot; both with their legs
-- out in front of them. Anything else (symptomatic, walked to the ambulance, in transit, healthy)
-- keeps its usual animation.
-- Whether a body sits: in a car seat (Humanoid.SeatPart), or on the sky lift (its Ride attribute: the server
-- moves a rider at line speed, so without this the clip would follow the root's speed and run). The Ride
-- attribute alone is enough; nobody has checked Seat:Sit on an anchored root in the engine). A balloon's riders
-- (Ride "balloon<b>/<k>": Shared/Rides/Balloon) stand in the basket: standing(ride) says so, and they idle.
function AnimationDriver.seated(seatPart: any, ride: any): boolean
	return seatPart ~= nil or (ride ~= nil and not Balloon.isBalloonRide(ride))
end

function AnimationDriver.standing(ride: any): boolean
	return Balloon.isBalloonRide(ride)
end

-- seatClip(vehicleKind): the clip a body on a vehicle's seat plays: "idle" (standing) on a kind whose rider stands (the
-- electric scooter, owner D29: its hidden Seat is a standing body's height over the board, Vehicles/Placeholder
-- SEATED.stand), else "sit".
function AnimationDriver.seatClip(vehicleKind: any): string
	return if type(vehicleKind) == "string" and VehicleKinds.stands(vehicleKind) then "idle" else "sit"
end

-- medOf(med, tumble): the patient's pose a body shows: its Med attribute, else "down" while its Tumble attribute is
-- "down" (knocked over by a shared vehicle and on the ground for a moment: Server/Vehicles/RideBumps, owner D29). The
-- same sit on the ground, legs out, as a patient's; a Med always wins.
function AnimationDriver.medOf(med: any, tumble: any): any
	if med ~= nil then
		return med
	end
	return if tumble == "down" then "down" else nil
end

function AnimationDriver.medPose(med: any, footDrop: number): { clip: string?, drop: number, flat: boolean }
	if med == "down" then
		return { clip = "sit", drop = math.max(0, footDrop - AnimationDriver.SIT_SEAT), flat = true }
	elseif med == "treated" or med == "stretcher" or med == "recovering" then
		-- (in a bed, or on the ambulance's stretcher, owner D46: its mattress at the cot's height, Render/MedicalView)
		return {
			clip = "sit",
			drop = math.max(0, footDrop - AnimationDriver.SIT_SEAT - HospitalLayout.BED.top),
			flat = true,
		}
	end
	return { clip = nil, drop = 0, flat = false }
end

-- taskPose(task, footDrop): how an AI member of staff at work is posed (the body's Task attribute, written by the
-- server from Brains/Staff's work stops). "kneel" (the alley's mechanic at a pinsetter) is the sit clip lowered
-- KNEEL_SHARE of the way to the floor: down on the heels, legs bent. Every other task keeps the usual animation
-- (the employee stands facing the work).
AnimationDriver.KNEEL_SHARE = 0.6
function AnimationDriver.taskPose(task: any, footDrop: number): { clip: string?, drop: number, flat: boolean }
	if task == "kneel" then
		return {
			clip = "sit",
			drop = math.max(0, footDrop - AnimationDriver.SIT_SEAT) * AnimationDriver.KNEEL_SHARE,
			flat = false,
		}
	end
	return { clip = nil, drop = 0, flat = false }
end

-- actTask(act, task): the task a body is posed by: "kneel" while its act kneels (Infection/SceneActs), else its own
function AnimationDriver.actTask(act: any, task: any): any
	local p = SceneActs.pose(act, 0)
	if p and p.kneel then
		return "kneel"
	end
	return task
end

-- actDrop(act): studs an act lowers the body further (lying back on the ground)
function AnimationDriver.actDrop(act: any): number
	local p = SceneActs.pose(act, 0)
	return if p then p.lie else 0
end

AnimationDriver.ACT_RATE = 5 -- 1/s: how fast an act's pose eases in, out and into the next

-- pose(med, task, footDrop): a patient's pose wins over a task's.
function AnimationDriver.pose(med: any, task: any, footDrop: number): { clip: string?, drop: number, flat: boolean }
	if med ~= nil then
		return AnimationDriver.medPose(med, footDrop)
	end
	return AnimationDriver.taskPose(task, footDrop)
end

-- gaitClip(current, pace, runAbove?): walk or run for a body moving at `pace` studs/s, given the clip
-- it plays now: run from RUN_BAND above the threshold, walk from RUN_BAND below it, and in between
-- whatever is playing already (anything but "run" counts as walking).
function AnimationDriver.gaitClip(current: string?, pace: number, runAbove: number?): string
	local mid = runAbove or 9
	if pace >= mid + AnimationDriver.RUN_BAND then
		return "run"
	elseif pace < mid - AnimationDriver.RUN_BAND then
		return "walk"
	end
	return if current == "run" then "run" else "walk"
end

-- pace(prev, inst, dt): the speed that picks walk or run, one frame on: `inst` (this frame's observed
-- speed) smoothed over PACE_TAU. A body whose position arrives 10 to 20 times a second is seen to
-- move in steps; over 0.3 s the ripple that leaves is narrower than the band.
function AnimationDriver.pace(prev: number, inst: number, dt: number): number
	return prev + (inst - prev) * math.min(1, dt / AnimationDriver.PACE_TAU)
end

-- sway(med, t, seed): the stagger of someone with the symptoms: how far the visible body leans to
-- the side (roll) and forward (pitch), in radians, at time t. A slow side-to-side sway with a quicker
-- wobble on it, about four degrees at most; `seed` keeps two people out of step. 0, 0 for anyone else.
function AnimationDriver.sway(med: any, t: number, seed: number): (number, number)
	if med ~= "symptomatic" then
		return 0, 0
	end
	local roll = 0.05 * math.sin(t * 4.7 + seed) + 0.02 * math.sin(t * 9.4 + seed * 2.3)
	local pitch = 0.03 * math.sin(t * 3.1 + seed * 1.7)
	return roll, pitch
end

-- Playback speed of a walk or run clip authored for `nominal` st/s on a body moving at `speed`: the
-- feet keep pace with the ground. The floor is low (a slow stroll is a slow cycle, never legs that
-- run under a body that barely moves); other clips play at their own speed.
function AnimationDriver.clipSpeed(speed: number, nominal: number?): number
	if nominal == nil or nominal <= 0 then
		return 1
	end
	return math.clamp(speed / nominal, 0.1, 2.5)
end

-- Which authored clip a hero squirrel shows: `mode` is "ground" | "trunk" | "rail" | "air", `speed` in
-- studs/s, `stalk` whether it is creeping.
AnimationDriver.HERO = {
	still = 0.5, -- studs/s under which it stands (or hangs on a trunk)
	runAbove = 9, -- studs/s: a walk below, the bounding run above
	-- studs travelled per clip cycle when no motor cadence is known (v5.4: one bound per 5.5 studs). The
	-- clips are authored to these (tools/blender/heroes/clips_squirrel.py, its *_TRAVEL numbers): a planted
	-- paw goes back under the body at exactly this much a cycle, so it stays where it was put. Wire is two
	-- small bounds a cycle (6.9 studs: at the rail's 18 studs/s that is the fastest the clip may play)
	stride = { Run = 5.5, Walk = 2.4, Climb = 3.6, Wire = 6.9, Stalk = 2.2 } :: { [string]: number },
	minRate = 0.3,
	maxRate = 2.6, -- faster than this the legs blur into noise
	fade = 0.15, -- seconds: one clip's track fades out and the next fades in over this
	refade = 0.1, -- a looping clip found stopped is started again over this
	holdEnd = 0.06, -- a one-shot is frozen this close to its end
	-- the one-shots that carry a body through the air, by the seconds into each at which the body leaves
	-- the surface and at which it comes down (the clips' Commit and Recover markers), and where a fall
	-- that was not a jump comes into it. The body is launched at once, so the clip starts at `launch`
	-- (its crouch belongs on the ground) and is paced to reach `land` as the body does; a longer fall is
	-- held there, reaching for the ground.
	air = {
		Leap = { launch = 5 / 30, land = 19 / 30, fall = 14 / 30 },
		Pounce = { launch = 0.4, land = 0.7, fall = 0.55 },
	} :: { [string]: { launch: number, land: number, fall: number } },
	landRate = 1.6, -- a one-shot left for another clip (a landing) runs through its last keys at this rate as it fades
	-- studs/s^2 of slowing from which a run is stopping (heroBraking): it keeps to Run, not Walk, until it
	-- stands. A stop dies away, so under runAbove the bar falls with the speed
	brake = 40,
	-- where a run that is stopping ends its last bound (heroSettle): `at` seconds into Run, the hind feet
	-- planted under the body and the fore paws just lifted, from where the cross to Idle only sets the
	-- fore paws down. A run found up to `slack` seconds past that is held; any other is taken there at
	-- up to `rate` (from mid-flight that reaches the fore paws' landing, which also stands down cleanly)
	settle = { at = 0.17, slack = 0.04, rate = 1.8 },
}

-- Whether a body moving at `speed` and losing `slowing` studs/s of it each second is stopping (and not
-- easing off to a slower pace): HERO.brake at the run's slowest or faster, and in proportion below it (a
-- body let go loses a fixed share of its speed each moment, so its slowing falls away with its speed).
-- `slowing` is the motor's own for a held body (the fall of the speed the animation is told, frame to
-- frame) and Animation/Liveliness's reading of the root for the others: that one is smoothed against the
-- server's steps and trails the drawn body, which let a stop from an ordinary run reach the walk's speed
-- before it read as a stop, and the Walk clip flashed on the way down.
function AnimationDriver.heroBraking(speed: number, slowing: number): boolean
	local H = AnimationDriver.HERO
	return slowing > H.brake * math.clamp(speed / H.runAbove, 0, 1)
end

-- `action` is how a body in the air left its surface ("leap" | "pounce"; nil: it fell); `was` the clip it
-- played last frame and `braking` whether it is stopping (heroBraking): a run that is stopping keeps to
-- its run until it stands, the walk is for a body that ambles.
function AnimationDriver.heroClip(
	mode: string,
	speed: number,
	stalk: boolean,
	action: string?,
	was: string?,
	braking: boolean?
): string
	local H = AnimationDriver.HERO
	if mode == "air" then
		return if action == "pounce" then "Pounce" else "Leap"
	elseif mode == "trunk" then
		return "Climb"
	elseif speed < H.still then
		-- a stalk that stops holds its creep where it is (heroRate), it does not stand up
		return if stalk and mode == "ground" then "Stalk" else "Idle"
	elseif mode == "rail" then
		return "Wire"
	elseif stalk then
		return "Stalk"
	end
	return if speed < H.runAbove and not (was == "Run" and braking) then "Walk" else "Run"
end

-- Playback speed for clip `name` of `length` seconds on a body moving at `speed`: one clip cycle per
-- stride. `cadence` (rad/s of stride phase, from the kinematic motor) wins when it is known. A body
-- hanging still on a trunk holds its climb pose, and a stalk that has stopped its creep (0); Idle plays at
-- its own speed; a leap or a pounce goes from its take-off to its landing in the `airSeconds` the motor
-- expects the body to stay up (at its own speed when that is not known: a fall).
function AnimationDriver.heroRate(
	name: string,
	speed: number,
	cadence: number?,
	length: number,
	airSeconds: number?,
	perched: boolean?
): number
	local H = AnimationDriver.HERO
	local air = H.air[name]
	if air then
		return if airSeconds and airSeconds > 0
			then math.clamp((air.land - air.launch) / airSeconds, H.minRate, H.maxRate)
			else 1
	end
	if name == "Idle" then
		return if perched then 0 else 1
	end
	if (name == "Climb" or name == "Stalk") and speed < H.still then
		return 0
	end
	local stride = H.stride[name] or 5.5
	local cyclesPerSecond = if cadence
			and cadence > 0
			and name == "Run"
		then cadence / (2 * math.pi)
		else math.max(speed, 0) / stride
	return math.clamp(cyclesPerSecond * length, H.minRate, H.maxRate)
end

-- The Idle clip's playback speed at `time` seconds into it (of `length`), `perched` on a narrow perch (owner D55,
-- not jerky or weird on a branch or a phone line). Its loop is made for open ground: the body sways a tenth of a
-- stud from side to side over paws set wide apart, and the head snaps from one look to the next. On a perch it is
-- held at its first frame, centred over its paws (Animation/Liveliness draws them in onto the line from there,
-- and gives the body its life); a body that came onto a perch while already standing (rare: the footing only
-- changes under one that moves) plays on to the end of the loop, which closes on that frame, and is held there.
-- Off a perch it plays at its own speed.
AnimationDriver.IDLE_HOLD = 0.04 -- seconds either side of the first frame that count as there
function AnimationDriver.heroIdle(time: number, length: number, perched: boolean?): number
	if not perched or length <= 0 then
		return 1
	end
	local t = time % length
	return if t < AnimationDriver.IDLE_HOLD or length - t < AnimationDriver.IDLE_HOLD then 0 else 1
end

-- Whether a body pausing in `perch` (Animation/Idle.contextOf) stands on a narrow perch, for heroIdle.
function AnimationDriver.perched(perch: string?): boolean
	return perch ~= nil and (Idle.NARROW[perch] or 0) >= 0.5
end

-- Where a clip starts, seconds into it: a leap or a pounce at its take-off (the body is already in the
-- air), a fall that nothing launched (`action` nil) further in; any other clip at its beginning.
function AnimationDriver.heroStart(name: string, action: string?): number
	local air = AnimationDriver.HERO.air[name]
	return if air == nil then 0 elseif action then air.launch else air.fall
end

-- The playback speed of a run that is stopping (heroBraking of its `speed` and `slowing`, and under
-- HERO.runAbove): `rate` (heroRate) for anything else. `time` is the seconds into the clip.
-- A stopping body is caught anywhere in its bound; left to its cadence the clip all but freezes there,
-- half the time in flight, and the cross to Idle then hangs it in the air and pushes its stretched legs
-- a quarter of a stud through the ground on the way down. Instead the bound is finished: the clip is
-- paced to reach HERO.settle.at as the body comes to stand (its speed dies away as an exponential, so
-- that is speed / slowing * ln(speed / still) seconds from now), and held there.
function AnimationDriver.heroSettle(
	name: string,
	time: number,
	length: number,
	speed: number,
	slowing: number,
	rate: number
): number
	local H = AnimationDriver.HERO
	if name ~= "Run" or speed >= H.runAbove or length <= 0 or not AnimationDriver.heroBraking(speed, slowing) then
		return rate
	end
	local S = H.settle
	local left = (S.at - time) % length -- seconds of clip to go
	if left > length - S.slack or left < 1e-3 then
		return 0
	end
	local seconds = math.max(speed, H.still) / slowing * math.log(math.max(speed / H.still, 1))
	return if seconds * S.rate <= left then S.rate else left / seconds
end

-- One frame of a hero body's clip tracks: `want` (heroClip) becomes the clip that plays, at `rate`
-- (heroRate), from `startAt` seconds into it (heroStart; its beginning when not given). `tracks` holds
-- the body's loaded tracks by clip name, `current` is the clip it played last frame, `t` is the track of
-- `want`, `loop` whether that clip loops. A change of clip crosses over in HERO.fade seconds, and a
-- one-shot that is left (a leap, on landing) runs through its last keys as it fades, while a gait left
-- for Idle is held where it is (the body stands: its legs do not run on under it); a one-shot that has
-- reached its end is frozen there, and one that carries a body through the air where it comes down (a long
-- fall holds the reach). Returns the clip now playing. It only calls Play, Stop and AdjustSpeed, reads
-- IsPlaying, Looped, TimePosition and Length and sets TimePosition, so the offline motion preview
-- (tools/review/motion) runs this same function on stand-in tracks.
function AnimationDriver.heroTracks(
	tracks: { [string]: any },
	current: string?,
	want: string,
	t: any,
	loop: boolean,
	rate: number,
	startAt: number?
): string
	local H = AnimationDriver.HERO
	if want ~= current then
		for name, old in tracks do
			if name ~= want and old.IsPlaying then
				if not old.Looped then
					old:AdjustSpeed(H.landRate)
				elseif want == "Idle" then
					old:AdjustSpeed(0)
				end
				old:Stop(H.fade)
			end
		end
		t:Play(H.fade)
		if startAt and startAt > 0 then
			t.TimePosition = startAt
		end
	elseif not t.IsPlaying and loop then
		t:Play(H.refade)
	end
	local air = H.air[want]
	if not loop and t.Length > 0 and t.TimePosition >= (if air then air.land else t.Length - H.holdEnd) then
		t:AdjustSpeed(0) -- hold the pose (a long fall after a leap)
	else
		t:AdjustSpeed(rate)
	end
	return want
end

-- The bite (owner's preview found the Bite clip uploaded and never played). The server stamps the
-- biting body's BiteAt attribute with its clock at every bite; a client that sees the stamp change plays
-- the Bite clip once, at Action priority over the gait, sped up so the lunge and snap take about a
-- second. A body first seen with a stamp already on it has bitten in the past: nothing is played.
AnimationDriver.BITE = { rate = 2.2, fade = 0.08 }
-- The pounce's wind-up (brief v2 §8; Server/Combat/CombatService stamps PounceAt at the click, or at a feint): every
-- client plays the start of the Pounce clip, the gather before the spring, slowed, for `secs`, so a person sees it
-- coming. The same stamp rule as the bite (biteDue).
AnimationDriver.WINDUP = { rate = 0.6, fade = 0.05, secs = 0.25 }
-- A nut picked up (Server/Foraging/ForageService stamps PickAt; the same stamp rule): the start of the Bite clip, the
-- head going down to the ground, played gently and let go after `secs`, so a squirrel is seen to take each nut in its
-- mouth (squirrels carry nuts that way). Not a bite: half weight, slower, no snap.
AnimationDriver.PICK = { rate = 1.2, weight = 0.6, fade = 0.08, secs = 0.3 }
function AnimationDriver.biteDue(seen: number?, at: any, first: boolean): (boolean, number?)
	if type(at) ~= "number" then
		return false, seen
	end
	if first or seen == at then
		return false, at
	end
	return true, at
end

-- The seed of a rodent body's twitches (Animation/Creep), from its name: the same on every client.
function AnimationDriver.creepSeed(name: string): number
	return (#name * 7.31) % 97
end

-- The joint rotations a hero body gets on top of its clip at server time `t`, as
-- { [boneName] = { rx, ry, rz } }: radians on the rig's own axes, each multiplied onto what the clip gave
-- that bone as CFrame.Angles(rx, ry, rz) (the Root may carry three more numbers, an offset in studs:
-- CFrame.new(tx, ty, tz) * CFrame.Angles(rx, ry, rz)). `rig` is the body's RigSpec attribute. The Spicy
-- Rodent ("rodent") has Animation/Creep's twitches; `live`, when given, is the body's Animation/Liveliness
-- state after this frame's step, and its pose is added on top (the two are offsets on the same axes).
-- Pure: the driver below applies exactly this, and the offline motion preview
-- (tools/review/motion_path.luau) reads it, so both show the same thing; a new layer belongs here.
function AnimationDriver.heroLayers(
	rig: string,
	t: number,
	seed: number,
	live: Liveliness.State?,
	trick: { [string]: { number } }?
): { [string]: { number } }
	local out: { [string]: { number } } = {}
	if trick then
		-- (the air trick's offsets, on top of the rest)
		return AirTrick.onto(AnimationDriver.heroLayers(rig, t, seed, live), trick)
	end
	if rig ~= "rodent" then
		return if live then Liveliness.onto(out, live.pose) else out
	end
	-- (at a sprint a head jerk shows less: the run already throws the head about)
	local pose =
		Creep.pose(t, seed, if live then Liveliness.twitch(live) else 1, if live then Liveliness.hush(live) else 0)
	out.Head = { pose.head.pitch, pose.head.yaw, pose.head.roll }
	out.Jaw = { -pose.jaw, 0, 0 } -- the jaw opens about -X (the authored bite)
	out.EarL = { 0, 0, pose.earL }
	out.EarR = { 0, 0, -pose.earR }
	for i, yaw in pose.tail do
		if yaw ~= 0 then
			out[`Tail{i}`] = { 0, yaw, 0 }
		end
	end
	-- the breath and the shudder are the back's (and the shudder the head's too): the bones before and
	-- after take the breath back (by the rig's own lengths the chest ends level and at its height) and
	-- the chest takes the shudder back, so the fore paws it carries stay where they stand (within 0.02
	-- studs; they were shoved a third of a stud); the neck takes the shudder up again. The shudder rolls
	-- the bone behind the chest: the nearer the roll is to where it is taken back, the less it carries
	-- the chest sideways.
	out.Spine1 = { -0.645 * pose.chest, 0, 0 }
	out.Spine2 = { pose.chest, 0, 0 }
	out.Chest = { -0.355 * pose.chest, 0, -3 * pose.spine }
	if pose.spine ~= 0 then
		out.Spine3 = { 0, 0, 3 * pose.spine }
		out.Neck = { 0, 0, 3 * pose.spine }
	end
	return if live then Liveliness.onto(out, live.pose) else out
end

-- The air trick a body is doing at server time `now` (pure): from its own motor when the controller holds it (`kin`:
-- KinematicPose), else from the server's attributes (AirTrick `kind`, AirTrickAt `at`). (kind, elapsed) or nil.
function AnimationDriver.trickOf(kin: KinematicPose.Pose?, kind: any, at: any, now: number): (number?, number?)
	if kin then
		return AirTrick.own(kin.trick, kin.trickLeft)
	end
	return AirTrick.playing(kind, at, now)
end

-- The twitch's aim, seed and the turn its press's burst made, for a body (pure): its own motor's when the controller
-- holds it, else the server's attributes (AirTrickAim, a Vector2 of the turn over its most and the reach; AirTrickSeed;
-- AirTrickTurn, radians; none when the press had no burst). (aimYaw, aimReach, seed, turn?)
function AnimationDriver.trickAim(
	kin: KinematicPose.Pose?,
	aim: any,
	seed: any,
	turn: any
): (number, number, number, number?)
	if kin then
		return kin.trickAimYaw or 0, kin.trickAimReach or 0, kin.trickSeed or 0, kin.trickTurn
	end
	local yaw, reach = 0, 0
	if typeof(aim) == "Vector2" then
		yaw, reach = aim.X * AirTrick.MAX_YAW, aim.Y
	end
	return yaw, reach, if type(seed) == "number" then seed else 0, if type(turn) == "number" then turn else nil
end

-- What Animation/Liveliness is told about a hero body this frame: its root's pose (`cf`, a CFrame), the
-- speed the animation is told, heroClip's mode, the kinematic controller's pose when the body is held
-- (else the pose arrives in the server's steps), the server's clock, whether it is too far from the
-- camera to matter, where it pauses (Animation/Idle.contextOf: the controller's KinematicPose.perch when held)
-- and how much of the Idle clip shows (its track's weight). Pure: the offline motion preview builds the same.
function AnimationDriver.liveSample(
	cf: any,
	speed: number,
	mode: string,
	kin: KinematicPose.Pose?,
	time: number,
	far: boolean,
	perch: string?,
	stance: number?
): Liveliness.Sample
	local pitch, yaw, roll = cf:ToOrientation()
	return {
		x = cf.X,
		y = cf.Y,
		z = cf.Z,
		pitch = pitch,
		yaw = yaw,
		roll = roll,
		speed = speed,
		mode = mode,
		stalk = kin ~= nil and kin.stalk == true,
		winded = kin ~= nil and kin.winded == true,
		coarse = kin == nil,
		time = time,
		far = far,
		perch = if kin and kin.perch then kin.perch else perch,
		stance = stance,
	}
end

-- The joints the gait drives, by RigSpec bone name: Motor6Ds on a part-built puppet, Bones on a skinned
-- hero model (Server/Assets/HeroArt). The names and the axes are the same on both (the hero's bones rest
-- with no rotation), so one pose serves either. A hero's region Motor6Ds (BodyMotor6D, ...) match no name.
function AnimationDriver.gaitJoints(model: Instance): ({ Joint }, number)
	local joints: { Joint } = {}
	local tailN = 0
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") or d:IsA("Bone") then
			local name = d.Name
			local leg, seg = string.match(name, "^(%a+[LR])_(%a+)$")
			local tail = string.match(name, "^Tail(%d+)$")
			if leg and (seg == "Upper" or seg == "Lower") then
				table.insert(joints, { motor = d, kind = seg :: string, leg = leg } :: Joint)
			elseif tail then
				local i = tonumber(tail) :: number
				tailN = math.max(tailN, i)
				table.insert(joints, { motor = d, kind = "Tail" :: string, index = i } :: Joint)
			elseif name == "Head" or name == "Root" then
				table.insert(joints, { motor = d, kind = name :: string } :: Joint)
			end
		end
	end
	return joints, tailN
end

-- The joint named Root that hangs the visible body off the root part (animals: RootPart -> Pelvis;
-- R15: HumanoidRootPart -> LowerTorso): a Motor6D, or on stock R15s built with the avatar joint
-- upgrade an AnimationConstraint, whose root-side Attachment is moved instead of C0. On a skinned hero
-- model it is the Root Bone (a Bone is an Attachment: moving it moves the whole skin).
local function rootJointOf(model: Model, root: BasePart): (Motor6D?, Attachment?)
	for _, d in model:GetDescendants() do
		if d.Name ~= "Root" then
			continue
		end
		if d:IsA("Motor6D") and d.Part0 == root then
			return d, nil
		elseif d:IsA("Bone") then
			return nil, d
		elseif d:IsA("AnimationConstraint") then
			for _, a in { d.Attachment0, d.Attachment1 } do
				if a and a.Parent == root then
					return nil, a
				end
			end
		end
	end
	return nil, nil
end

-- Studs from the root's centre down to the soles: the puppet's HipHeight attribute (the root's
-- height above the ground), else the model's bounding box at rest.
local function footDropOf(model: Model, root: BasePart): number
	local hip = model:GetAttribute("HipHeight")
	if type(hip) == "number" and model:FindFirstChildOfClass("Humanoid") == nil then
		return hip
	end
	local cf, size = model:GetBoundingBox()
	return root.Position.Y - (cf.Position.Y - size.Y / 2)
end

local function ensureAnimator(body: Model): Animator?
	local host: Instance? = body:FindFirstChildOfClass("Humanoid")
	if host == nil then
		host = body:FindFirstChildOfClass("AnimationController")
		if host == nil then
			local ac = Instance.new("AnimationController")
			ac.Parent = body
			host = ac
		end
	end
	local hostInst = host :: Instance
	local existing = hostInst:FindFirstChildOfClass("Animator")
	if existing then
		return existing
	end
	local animator = Instance.new("Animator")
	animator.Parent = hostInst -- created on this client: never replicates (D3)
	return animator
end

function AnimationDriver.start(opts: Opts): Driver
	local RunService = game:GetService("RunService")
	local clips = opts.clips or AnimationDriver.DEFAULT_CLIPS
	local walkAbove = opts.walkAbove or 0.4
	local runAbove = opts.runAbove or 9
	local entries: { [Model]: Entry } = {}
	local count = 0

	local function track(e: Entry, name: string): AnimationTrack?
		local t = e.tracks[name]
		if t then
			return t
		end
		local set = clips[e.species]
		local heroClip = if e.hero then e.hero[name] else nil
		local id = if heroClip then heroClip.id else set and (set :: any)[name]
		if type(id) ~= "string" then
			return nil
		end
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local animator = e.animator
		if animator == nil then
			return nil
		end
		local ok, loaded = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if not ok then
			warn(`AnimationDriver: cannot load {id}: {loaded}`)
			return nil
		end
		local lt = loaded :: AnimationTrack
		lt.Looped = if heroClip then heroClip.loop else name ~= "jump"
		lt.Priority = if name == "idle" then Enum.AnimationPriority.Idle else Enum.AnimationPriority.Movement
		e.tracks[name] = lt
		return lt
	end

	local function add(child: Instance)
		if not child:IsA("Model") or entries[child] then
			return
		end
		local model = child :: Model
		local root = model.PrimaryPart
		if root == nil then
			return
		end
		local sp = model:GetAttribute(PossessionState.ATTR.Species)
		local species = if type(sp) == "string" then sp else "human"
		local gait: Gait.Params? = nil
		local joints: { Joint } = {}
		local tailN = 0
		local animator: Animator? = nil
		local hero: { [string]: HeroClip }? = nil
		if Gait.PROCEDURAL[species] and clips[species] == nil then
			local hip = model:GetAttribute("HipHeight")
			gait = Gait.params(species, if type(hip) == "number" then hip else nil)
			joints, tailN = AnimationDriver.gaitJoints(model)
			if model:GetAttribute("Hero") == true and HeroAssets.CLIPS[species] then
				-- the sculpted rig plays its authored clips; the gait above stays as the fallback
				animator = ensureAnimator(model)
				if animator then
					hero = HeroAssets.CLIPS[species]
				end
			end
		else
			animator = ensureAnimator(model)
			if animator == nil then
				return
			end
		end
		local rootJoint, rootAttach = rootJointOf(model, root)
		local function poseChanged()
			local e = entries[model]
			if e then
				e.med = AnimationDriver.medOf(model:GetAttribute("Med"), model:GetAttribute("Tumble"))
			end
		end
		local medConn = model:GetAttributeChangedSignal("Med"):Connect(poseChanged)
		local tumbleConn = model:GetAttributeChangedSignal("Tumble"):Connect(poseChanged)
		local taskConn = model:GetAttributeChangedSignal("Task"):Connect(function()
			local e = entries[model]
			if e then
				e.task = model:GetAttribute("Task")
			end
		end)
		local function actChanged()
			local e = entries[model]
			if e then
				e.act = model:GetAttribute("Act")
				e.actStyle = SceneActs.parseStyle(model:GetAttribute("ActStyle"))
			end
		end
		local actConn = model:GetAttributeChangedSignal("Act"):Connect(actChanged)
		local styleConn = model:GetAttributeChangedSignal("ActStyle"):Connect(actChanged)
		entries[model] = {
			body = model,
			root = root,
			animator = animator,
			humanoid = model:FindFirstChildOfClass("Humanoid"),
			species = species,
			tracks = {},
			current = nil,
			lastPos = root.Position,
			speed = 0,
			vy = 0,
			gait = gait,
			joints = joints,
			tailN = tailN,
			phase = (#model.Name * 0.37) % (2 * math.pi),
			rootJoint = rootJoint,
			rootAttach = rootAttach,
			baseC0 = if rootJoint then rootJoint.C0 elseif rootAttach then rootAttach.CFrame else CFrame.identity,
			footDrop = footDropOf(model, root),
			settle = AnimationDriver.newSettle(),
			fix = 0,
			fixTarget = 0,
			groundPitch = 0,
			groundRoll = 0,
			groundPitchTarget = 0,
			groundRollTarget = 0,
			nextProbe = os.clock() + ((#model.Name * 0.173) % 1) * AnimationDriver.PROBE_EVERY,
			anchored = root.Anchored,
			applied = 0,
			kin = false,
			hero = hero,
			mode = "ground",
			perchNext = 0,
			creep = nil,
			med = AnimationDriver.medOf(model:GetAttribute("Med"), model:GetAttribute("Tumble")),
			medConn = medConn,
			tumbleConn = tumbleConn,
			task = model:GetAttribute("Task"),
			taskConn = taskConn,
			act = model:GetAttribute("Act"),
			actStyle = SceneActs.parseStyle(model:GetAttribute("ActStyle")),
			actConn = actConn,
			styleConn = styleConn,
			motors = {},
			actAngles = {},
			actJoint = {},
			drop = 0,
			pace = 0,
			guard = nil,
			toes = {},
			legs = {},
			lean = 0,
			roll = 0,
			pitch = 0,
			follow = nil,
			dx = 0,
			dz = 0,
			dyaw = 0,
			torso = nil,
			torsoW = 0,
			twist = 0,
			bend = 0,
		}
		if animator and gait == nil then
			local e = entries[model]
			local legs = e.legs
			local person = e.humanoid ~= nil and species == "human"
			local torso = {}
			for _, d in model:GetDescendants() do
				if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
					if person and table.find(SceneActs.JOINTS, d.Name) ~= nil then
						e.motors[d.Name] = d
					end
					if table.find(AnimationDriver.FLAT_JOINTS, d.Name) ~= nil then
						table.insert(legs, d)
					elseif person and (d.Name == "Root" or d.Name == "Waist") then
						table.insert(
							torso,
							{ joint = d, chest = d.Name == "Waist", base = CFrame.identity, wrote = nil }
						)
					end
				end
			end
			if person then
				e.follow = PeopleMotion.newFollow()
				e.torso = torso
			end
		end
		if hero then
			local bones: { [string]: any } = {}
			for _, d in model:GetDescendants() do
				if d:IsA("Bone") then
					bones[d.Name] = d
				end
			end
			local guard = FootGuard.new()
			local toes = entries[model].toes
			for name, bone in bones do
				if string.match(name, "_Toe$") then
					table.insert(toes, bone)
				end
			end
			guard.disabled = #toes == 0
			entries[model].guard = guard
			FootGuard.track(model, guard)
			local seed = AnimationDriver.creepSeed(model.Name)
			local rig = if model:GetAttribute("RigSpec") == "rodent" then "rodent" else "squirrel"
			entries[model].creep =
				{ seed = seed, rig = rig, live = Liveliness.new(seed, rig), bones = bones, base = {}, wrote = {} }
		end
		count += 1
	end

	local function remove(child: Instance)
		local e = entries[child :: any]
		if e then
			if e.medConn then
				e.medConn:Disconnect()
			end
			if e.tumbleConn then
				e.tumbleConn:Disconnect()
			end
			if e.actConn then
				e.actConn:Disconnect()
			end
			if e.styleConn then
				e.styleConn:Disconnect()
			end
			if e.taskConn then
				e.taskConn:Disconnect()
			end
			for _, t in e.tracks do
				t:Stop(0)
			end
			for _, j in e.joints do
				j.motor.Transform = CFrame.identity
			end
			if e.applied ~= 0 or e.roll ~= 0 or e.pitch ~= 0 or e.dx ~= 0 or e.dz ~= 0 or e.dyaw ~= 0 then
				local rj, ra = e.rootJoint, e.rootAttach
				if rj then
					rj.C0 = e.baseC0
				elseif ra then
					ra.CFrame = e.baseC0
				end
			end
			FootGuard.track(child, nil)
			entries[child :: any] = nil
			count -= 1
		end
	end

	local function choose(e: Entry): string
		local set: ClipSet = clips[e.species] or {}
		local hum = e.humanoid
		local seatPart = if hum then hum.SeatPart else nil
		local rideAttr = e.body:GetAttribute("Ride")
		if AnimationDriver.standing(rideAttr) then
			-- in a balloon's basket: carried at the balloon's speed, standing still (never a walk or a run)
			return if set.idle then "idle" elseif set.run then "hold" else "none"
		end
		if set.sit and AnimationDriver.seated(seatPart, rideAttr) then
			-- (the electric scooter's rider stands on its board: owner D29)
			local ride = if seatPart and seatPart.Parent then seatPart.Parent:GetAttribute("VehicleKind") else nil
			return if AnimationDriver.seatClip(ride) == "idle" and set.idle then "idle" else "sit"
		end
		-- a patient or a member of staff at work (AI bodies only: a held body keeps its own animation)
		local task = AnimationDriver.actTask(e.act, e.task)
		if (e.med ~= nil or task ~= nil) and e.root.Anchored then
			local clip = AnimationDriver.pose(e.med, task, e.footDrop).clip
			if clip and (set :: any)[clip] then
				return clip
			end
		end
		if set.jump and e.vy > 6 then
			return "jump"
		elseif set.fall and e.vy < -10 then
			return "fall"
		end
		if e.speed < walkAbove then
			return if set.idle then "idle" elseif set.run then "hold" else "none"
		end
		if set.walk and set.run then
			return AnimationDriver.gaitClip(e.current, e.pace, runAbove)
		end
		return if set.run then "run" else "walk"
	end

	-- ground probe: collidable parts and terrain, never bodies, the camera's own parts or water
	local probe = RaycastParams.new()
	probe.FilterType = Enum.RaycastFilterType.Exclude
	probe.RespectCanCollide = true
	probe.IgnoreWater = true
	probe.FilterDescendantsInstances = { opts.container, workspace.CurrentCamera }
	local DOWN = Vector3.new(0, -(AnimationDriver.PROBE_UP - AnimationDriver.FIX_MIN + 0.5), 0)

	-- the visible body's offset from its root: up (world up, whatever the root's attitude), its lean (a stagger: about
	-- the soles, so the feet stay where they are) and, for a person drawn following its root, over the ground
	-- (dx, dz, world) and turned (dyaw)
	local function applyOffset(
		e: Entry,
		off: number,
		roll: number?,
		pitch: number?,
		dx: number?,
		dz: number?,
		dyaw: number?
	)
		local r, p = roll or 0, pitch or 0
		local sx, sz, sy = dx or 0, dz or 0, dyaw or 0
		if
			math.abs(off - e.applied) > 0.002
			or (off == 0 and e.applied ~= 0)
			or r ~= e.roll
			or p ~= e.pitch
			or sx ~= e.dx
			or sz ~= e.dz
			or sy ~= e.dyaw
			or sx ~= 0
			or sz ~= 0 -- (an offset over the ground is in the root's own frame, which turns)
		then
			e.applied, e.roll, e.pitch = off, r, p
			e.dx, e.dz, e.dyaw = sx, sz, sy
			local shifted = e.baseC0
			if r ~= 0 or p ~= 0 then
				local soles = Vector3.new(0, -e.footDrop, 0)
				shifted = CFrame.new(soles) * CFrame.Angles(p, 0, r) * CFrame.new(-soles) * shifted
			end
			if sy ~= 0 then
				shifted = CFrame.Angles(0, sy, 0) * shifted
			end
			shifted = CFrame.new(e.root.CFrame:VectorToObjectSpace(Vector3.new(sx, off, sz))) * shifted
			local rj, ra = e.rootJoint, e.rootAttach
			if rj then
				rj.C0 = shifted
			elseif ra then
				ra.CFrame = shifted
			end
		end
	end

	-- where a person is drawn from its root this frame (Animation/PeopleMotion.follow): a computer-run person near
	-- the camera follows its root; anyone else is drawn at the root, what offset there was dying away
	local function followRoot(e: Entry, pos: Vector3, dt: number, on: boolean): (number, number, number)
		local fol = e.follow
		if fol == nil then
			return 0, 0, 0
		end
		local dx, dz, dyaw
		if on then
			local look = e.root.CFrame.LookVector
			dx, dz, dyaw = PeopleMotion.follow(fol, pos.X, pos.Z, PeopleMotion.facing(look.X, look.Z), dt)
		else
			fol.live = false
			local k = math.exp(-dt * AnimationDriver.KIN_RATE)
			dx, dz, dyaw = e.dx * k, e.dz * k, e.dyaw * k
		end
		if math.abs(dx) < 0.002 and math.abs(dz) < 0.002 then
			dx, dz = 0, 0
		end
		if math.abs(dyaw) < 0.0005 then
			dyaw = 0
		end
		return dx, dz, dyaw
	end

	-- the visual root of one body this frame (after physics: root.Position is what renders)
	local function visualRoot(e: Entry, pos: Vector3, dt: number, now: number, camPos: Vector3)
		local rj, ra = e.rootJoint, e.rootAttach
		if (rj == nil or rj.Parent == nil) and (ra == nil or ra.Parent == nil) then
			return
		end
		local anchored = e.root.Anchored
		if e.body:GetAttribute("Ride") ~= nil then
			-- on the sky lift (Client/Rides/SkyLiftView puts the root on its seat each frame): no settle, no probe
			e.settle.live = false
			e.fix, e.fixTarget = 0, 0
			e.groundPitch, e.groundRoll, e.groundPitchTarget, e.groundRollTarget = 0, 0, 0, 0
			if e.follow then
				e.follow.live = false
			end
			local g = e.guard
			if g then
				FootGuard.sample(g, nil, false, now)
				g.offset, g.target = 0, 0
			end
			applyOffset(e, 0)
			return
		end
		-- (the foot guard's correction, eased: Animation/FootGuard; 0 for every body but a hero on the ground)
		local guarded = if e.guard then FootGuard.ease(e.guard, dt) else 0
		if KinematicPose.get(e.body) then
			if not e.kin then
				e.kin = true
				e.fix, e.fixTarget = e.applied, 0
				e.settle.live = false
				-- (the controller draws the held body's attitude on the ground itself: SquirrelVisual)
				e.groundPitch, e.groundRoll, e.groundPitchTarget, e.groundRollTarget = 0, 0, 0, 0
			end
			e.anchored = anchored
			e.fix *= math.exp(-dt * AnimationDriver.KIN_RATE)
			if math.abs(e.fix) < 0.001 then
				e.fix = 0
			end
			applyOffset(e, e.fix + guarded)
			return
		elseif e.kin then
			-- the controller let go: the smoothing starts again from the height drawn now
			e.kin = false
			e.settle.live = false
			e.fix, e.fixTarget = 0, 0
		end
		if anchored ~= e.anchored then
			-- possession or release: carry the ground correction into the smoothed height so the
			-- body does not jump when the root takes over (or gives up) the real ground
			e.anchored = anchored
			e.settle.y += e.fix
			e.fix, e.fixTarget = 0, 0
		end
		local off = 0
		if e.humanoid and not anchored then
			e.settle.live = false -- a possessed person stands on its Humanoid
		else
			off = AnimationDriver.settle(e.settle, pos.Y, dt)
		end
		if anchored then
			if now >= e.nextProbe then
				e.nextProbe = now + AnimationDriver.PROBE_EVERY
				local target, pitch, roll = 0, 0, 0
				local sole = pos.Y - e.footDrop
				if
					(pos - camPos).Magnitude < AnimationDriver.PROBE_RANGE
					and math.abs(sole - Height.at(pos.X, pos.Z)) < AnimationDriver.NEAR_GROUND
				then
					local hit =
						workspace:Raycast(Vector3.new(pos.X, sole + AnimationDriver.PROBE_UP, pos.Z), DOWN, probe)
					if hit and hit.Normal.Y > 0.6 then
						local ground = hit.Position.Y
						if
							e.species == "squirrel"
							and math.abs(ground - Height.at(pos.X, pos.Z)) < AnimationDriver.GROUND_FIT
						then
							-- (owner D56) on the ground under all four paws, lying along it, as a held squirrel is drawn
							local look = e.root.CFrame.LookVector
							ground, pitch, roll = GroundPose.fit(function(x: number, z: number, refY: number): number
								local h = workspace:Raycast(Vector3.new(x, refY + 1, z), DOWN, probe)
								return if h and h.Normal.Y > 0.6 then h.Position.Y else refY - GroundPose.C.lookUp
							end, pos.X, ground, pos.Z, math.atan2(look.X, look.Z))
						end
						local lift = ground + AnimationDriver.CLEARANCE - sole
						if lift >= AnimationDriver.FIX_MIN and lift <= AnimationDriver.FIX_MAX then
							target = lift
						else
							pitch, roll = 0, 0
						end
					end
				end
				e.fixTarget = target
				e.groundPitchTarget, e.groundRollTarget = pitch, roll
			end
		else
			e.fixTarget = 0
			e.groundPitchTarget, e.groundRollTarget = 0, 0
		end
		e.fix += (e.fixTarget - e.fix) * (1 - math.exp(-dt * 8))
		e.groundPitch = GroundPose.ease(e.groundPitch, e.groundPitchTarget, 8, dt)
		e.groundRoll = GroundPose.ease(e.groundRoll, e.groundRollTarget, 8, dt)
		off += e.fix + guarded
		-- a patient's pose lowers the visible body (sitting on the ground, or up on the cot)
		local task = AnimationDriver.actTask(e.act, e.task)
		local wantDrop = if anchored and (e.med ~= nil or task ~= nil)
			then AnimationDriver.pose(e.med, task, e.footDrop).drop + (if e.med == "down"
				then AnimationDriver.actDrop(e.act)
				else 0)
			else 0
		if wantDrop ~= e.drop then
			e.drop += (wantDrop - e.drop) * (1 - math.exp(-dt * AnimationDriver.POSE_RATE))
			if math.abs(wantDrop - e.drop) < 0.005 then
				e.drop = wantDrop
			end
		end
		off -= e.drop
		-- the stagger of someone with the symptoms (AI bodies: a held body is never posed)
		local wantLean = if anchored and e.med == "symptomatic" then 1 else 0
		if wantLean ~= e.lean then
			e.lean += (wantLean - e.lean) * (1 - math.exp(-dt * AnimationDriver.SWAY_RATE))
			if math.abs(wantLean - e.lean) < 0.01 then
				e.lean = wantLean
			end
		end
		local dx, dz, dyaw = followRoot(e, pos, dt, anchored and (pos - camPos).Magnitude < PeopleMotion.RANGE)
		local gRoll, gPitch = e.groundRoll, e.groundPitch
		if math.abs(gRoll) < 1e-3 and math.abs(gPitch) < 1e-3 then
			gRoll, gPitch = 0, 0
		end
		if e.lean > 0 then
			local roll, pitch = AnimationDriver.sway("symptomatic", now, e.phase)
			applyOffset(e, off, roll * e.lean + gRoll, pitch * e.lean + gPitch, dx, dz, dyaw)
		else
			applyOffset(e, off, gRoll, gPitch, dx, dz, dyaw)
		end
	end

	-- a person's torso this frame (Animation/PeopleMotion): how much of the steadying is on, the chest's turn toward
	-- where they are going and its forward lean; gaitStep writes them after the Animator
	local function torsoFrame(e: Entry, pos: Vector3, dt: number, camPos: Vector3)
		local moving = (e.current == "walk" or e.current == "run") and (pos - camPos).Magnitude < PeopleMotion.RANGE
		local want = if moving then 1 else 0
		if e.torsoW ~= want then
			e.torsoW += (want - e.torsoW) * (1 - math.exp(-dt * PeopleMotion.TWIST_RATE))
			if math.abs(want - e.torsoW) < 0.01 then
				e.torsoW = want
			end
		end
		if e.torsoW == 0 then
			e.twist, e.bend = 0, 0
			return
		end
		local fol = e.follow
		if fol and fol.live then
			e.twist = PeopleMotion.twist(e.twist, fol.yaw, fol.vx, fol.vz, dt)
		else
			local look, v = e.root.CFrame.LookVector, e.root.AssemblyLinearVelocity
			e.twist = PeopleMotion.twist(e.twist, PeopleMotion.facing(look.X, look.Z), v.X, v.Z, dt)
		end
		e.bend = PeopleMotion.lean(e.speed)
	end

	-- D55: the act's pose on the joints (see the header), eased; once every joint is back at rest nothing is written
	local function actStep(e: Entry, dt: number)
		local motors = e.motors
		if next(motors) == nil then
			return
		end
		local p = if e.root.Anchored then SceneActs.pose(e.act, workspace:GetServerTimeNow(), e.actStyle) else nil
		local target = if p then p.joints else {}
		local angles = e.actAngles
		local k = 1 - math.exp(-dt * AnimationDriver.ACT_RATE)
		local walking = e.torsoW > 0
		for name in target do
			if angles[name] == nil then
				angles[name] = { 0, 0, 0 }
			end
		end
		for name, cur in angles do
			local want = target[name]
			local done = true
			for i = 1, 3 do
				local w = if want then want[i] else 0
				cur[i] += (w - cur[i]) * k
				if math.abs(w - cur[i]) < 1e-3 then
					cur[i] = w
				else
					done = false
				end
			end
			local joint = motors[name]
			local rec = e.actJoint[name]
			local at = if joint then joint.Transform else nil
			if joint and at and not (walking and (name == "Root" or name == "Waist")) then
				local base = if rec and rec.wrote == at then rec.base else at
				local out = base * CFrame.Angles(cur[1], cur[2], cur[3])
				e.actJoint[name] = { base = base, wrote = out }
				joint.Transform = out
			end
			if done and want == nil then
				-- (at rest: the clip's own transform back where nothing rewrites it, and the joint let go)
				if joint and rec and joint.Transform == rec.wrote then
					joint.Transform = rec.base
				end
				angles[name] = nil
				e.actJoint[name] = nil
			end
		end
	end

	-- the foot guard's measure (Animation/FootGuard), ten times a second for a hero body near the camera: the four toe
	-- bones as this client draws them against the ground under each, or nothing off the ground
	local GUARD_RANGE = 150
	local function guardStep(e: Entry, pos: Vector3, now: number, camPos: Vector3, kin: KinematicPose.Pose?)
		local g = e.guard
		if g == nil or g.disabled or now < g.nextAt then
			return
		end
		g.nextAt = now + FootGuard.C.every
		local body = e.body
		local mode = if kin then kin.mode else e.mode
		local perch = if kin then kin.perch else e.perch
		local wading = Height.insideRiverWater(pos.X, pos.Z) or Height.streamWater(pos.X, pos.Z) ~= nil
		local posed = body:GetAttribute("Ride") ~= nil
			or body:GetAttribute("Ward") ~= nil
			or e.med ~= nil
			or AnimationDriver.actTask(e.act, e.task) ~= nil
			or e.drop > 0.005
		local feet = pos.Y - e.footDrop
		local near = (pos - camPos).Magnitude < GUARD_RANGE
			and (kin ~= nil or math.abs(feet - Height.at(pos.X, pos.Z)) < AnimationDriver.NEAR_GROUND)
		if not (near and FootGuard.eligible(mode, perch, wading, posed)) then
			FootGuard.sample(g, nil, false, now)
			return
		end
		local gaps: { number } = {}
		local lowToe, lowGround = math.huge, 0
		for _, bone in e.toes do
			local ok, cf = pcall(function(): CFrame
				return bone.TransformedWorldCFrame
			end)
			if not ok or typeof(cf) ~= "CFrame" then
				g.disabled = true -- (no drawn pose to read here)
				FootGuard.sample(g, nil, false, now)
				return
			end
			local p = (cf :: CFrame).Position
			local ground: number? = nil
			local groundAt = opts.groundAt
			if groundAt then
				local okG, y = pcall(groundAt, p.X, p.Z, feet)
				ground = if okG and type(y) == "number" then y else nil
			else
				local hit = workspace:Raycast(Vector3.new(p.X, feet + 1.5, p.Z), Vector3.new(0, -4, 0), probe)
				ground = if hit then hit.Position.Y else nil
			end
			if ground then
				table.insert(gaps, p.Y - FootGuard.TOE_REST - ground)
				if p.Y < lowToe then
					lowToe, lowGround = p.Y, ground
				end
			end
		end
		FootGuard.sample(g, if #gaps > 0 then gaps else nil, true, now)
		if g.active and not g.warned and math.abs(g.target) >= FootGuard.C.below then
			g.warned = true
			local rb = e.rootAttach
			-- (and where the skinned Body part stands against the drawn Root bone: 0.60 at rest, as imported)
			local skin = body:FindFirstChild("Body")
			local rootWorld = if rb and rb:IsA("Bone") then (rb :: Bone).TransformedWorldCFrame.Position.Y else nil
			warn(
				FootGuard.warnLine(
					body.Name,
					g,
					string.format(
						"%s, %s, %.1f st/s; root %.3f over the ground, lowest toe %.3f, Root bone CFrame y %.3f, Body part %.3f over the Root bone",
						if kin then "held here" else "not held here",
						tostring(mode),
						e.speed,
						pos.Y - lowGround,
						lowToe - lowGround,
						if rb then rb.CFrame.Position.Y else 0,
						if skin and skin:IsA("BasePart") and rootWorld then skin.Position.Y - rootWorld else 0
					)
				)
			)
		end
	end

	local function step(dt: number)
		if dt <= 0 then
			return
		end
		local alpha = math.min(1, dt / 0.15)
		local now = os.clock()
		local camera = workspace.CurrentCamera
		local camPos = if camera then camera.CFrame.Position else Vector3.zero
		for _, e in entries do
			local pos = e.root.Position
			local d = pos - e.lastPos
			e.lastPos = pos
			-- animals measure 3D speed so a climb up a trunk animates like a run
			local inst = (if e.gait then d.Magnitude else Vector3.new(d.X, 0, d.Z).Magnitude) / dt
			local vy = d.Y / dt
			if inst > 200 then
				inst = e.speed -- a teleport or recovery, not motion
				vy = 0
			end
			local kin = KinematicPose.get(e.body)
			local toldBefore = e.speed
			if kin then
				-- the motor's own speed: what the body is seen to do never feeds the animation
				e.speed, e.vy = kin.moveSpeed, 0
				e.pace = kin.moveSpeed
			else
				-- a person drawn following its root moves at the drawn body's pace (no steps in it): the clip keeps
				-- time with what is seen
				local fol = e.follow
				local seen = if fol and fol.live then fol.speed else nil
				e.speed = if seen then seen else e.speed + (inst - e.speed) * alpha
				e.vy += (vy - e.vy) * alpha
				e.pace = AnimationDriver.pace(e.pace, seen or inst, dt)
			end
			guardStep(e, pos, now, camPos, kin)
			visualRoot(e, pos, dt, now, camPos)
			if e.torso then
				torsoFrame(e, pos, dt, camPos)
			end
			local heroSet = e.hero
			if heroSet then
				-- what the body is doing: the controller says so for a held body; for the rest, a root
				-- standing on end is on a trunk, and anything else is on the ground at its seen speed
				local mode = if kin and kin.mode
					then kin.mode
					elseif math.abs(e.root.CFrame.LookVector.Y) > 0.6 then "trunk"
					else "ground"
				e.mode = mode
				-- where it pauses: its controller says so; for the others standing near the camera, the route
				-- under its feet, looked up a few times a second (and forgotten when it moves)
				if kin then
					e.perch = kin.perch
				else
					local perchAt = opts.perchAt
					if perchAt and mode == "ground" and e.speed < AnimationDriver.PERCH.below then
						if now >= e.perchNext and (pos - camPos).Magnitude < Liveliness.RANGE then
							e.perchNext = now + AnimationDriver.PERCH.every * (0.8 + 0.4 * math.random())
							local feet = pos - e.root.CFrame.UpVector * e.footDrop
							e.perchKind, e.perchHollow = perchAt(feet.X, feet.Y, feet.Z)
						end
					else
						e.perchKind, e.perchHollow, e.perchNext = nil, nil, 0
					end
					e.perch = Idle.contextOf(if e.perchKind then "rail" else mode, e.perchKind, e.perchHollow)
				end
				local action = if kin then kin.action else nil
				local slowing = if kin
					then (toldBefore - e.speed) / math.max(dt, 1e-3)
					elseif e.creep then -e.creep.live.accel
					else 0
				local braking = AnimationDriver.heroBraking(e.speed, slowing)
				local want = AnimationDriver.heroClip(
					mode,
					e.speed,
					kin ~= nil and kin.stalk == true,
					action,
					e.current,
					braking
				)
				-- a bite, over whatever the body is doing
				local body = e.root.Parent
				local biteNow, biteAt =
					AnimationDriver.biteDue(e.biteSeen, body and body:GetAttribute("BiteAt"), e.current == nil)
				e.biteSeen = biteAt
				if biteNow and heroSet.Bite then
					local bt = e.biteTrack
					if bt == nil then
						bt = track(e, "Bite")
						if bt then
							-- not one of the gait's tracks: a change of gait must not stop it
							(e.tracks :: { [string]: AnimationTrack? }).Bite = nil
							bt.Priority = Enum.AnimationPriority.Action
							bt.Looped = false
							e.biteTrack = bt
						end
					end
					if bt then
						bt:Play(AnimationDriver.BITE.fade, 1, AnimationDriver.BITE.rate)
					end
				end
				-- the pounce's wind-up (or a feint), over whatever the body is doing
				local windNow, windAt =
					AnimationDriver.biteDue(e.windSeen, body and body:GetAttribute("PounceAt"), e.current == nil)
				e.windSeen = windAt
				if windNow and heroSet.Pounce then
					local wt = e.windTrack
					if wt == nil then
						wt = track(e, "Pounce")
						if wt then
							(e.tracks :: { [string]: AnimationTrack? }).Pounce = nil
							wt.Priority = Enum.AnimationPriority.Action
							wt.Looped = false
							e.windTrack = wt
						end
					end
					if wt then
						wt:Play(AnimationDriver.WINDUP.fade, 1, AnimationDriver.WINDUP.rate)
						e.windStop = os.clock() + AnimationDriver.WINDUP.secs
					end
				end
				local windStop = e.windStop
				if e.windTrack and windStop and os.clock() >= windStop then
					e.windTrack:Stop(AnimationDriver.WINDUP.fade)
					e.windStop = nil
				end
				-- a nut picked up: the head dips to the ground (the Bite clip's start, gently), over whatever it is doing
				local pickNow, pickAt =
					AnimationDriver.biteDue(e.pickSeen, body and body:GetAttribute("PickAt"), e.current == nil)
				e.pickSeen = pickAt
				if pickNow and heroSet.Bite then
					local bt = e.biteTrack
					if bt == nil then
						bt = track(e, "Bite")
						if bt then
							(e.tracks :: { [string]: AnimationTrack? }).Bite = nil
							bt.Priority = Enum.AnimationPriority.Action
							bt.Looped = false
							e.biteTrack = bt
						end
					end
					if bt and not bt.IsPlaying then
						local P = AnimationDriver.PICK
						bt:Play(P.fade, P.weight, P.rate)
						e.pickStop = os.clock() + P.secs
					end
				end
				local pickStop = e.pickStop
				if e.biteTrack and pickStop and os.clock() >= pickStop then
					e.biteTrack:Stop(AnimationDriver.PICK.fade)
					e.pickStop = nil
				end
				local clip = heroSet[want]
				local t = if clip then track(e, want) else nil
				if t == nil or clip == nil then
					-- the clip did not load: this body goes back to the procedural gait for good
					for _, old in e.tracks do
						old:Stop(0)
					end
					e.hero = nil
					continue
				end
				local cadence, airSeconds = if kin then kin.cadence else nil, if kin then kin.airSeconds else nil
				local perched = AnimationDriver.perched(e.perch)
				local rate = AnimationDriver.heroRate(want, e.speed, cadence, clip.length, airSeconds, perched)
				if want == e.current then
					rate = AnimationDriver.heroSettle(want, t.TimePosition, clip.length, e.speed, slowing, rate)
					if want == "Idle" then
						rate = AnimationDriver.heroIdle(t.TimePosition, clip.length, perched)
					end
				end
				e.current = AnimationDriver.heroTracks(
					e.tracks,
					e.current,
					want,
					t,
					clip.loop,
					rate,
					AnimationDriver.heroStart(want, action)
				)
				continue
			end
			if e.gait then
				continue -- posed in Stepped (gaitStep)
			end
			local want = choose(e)
			local set: ClipSet = clips[e.species] or {}
			if want == "hold" then
				-- squirrel puppet stopped: freeze the run clip where it is (no snap to the rest pose)
				local t = e.tracks.run
				if t and t.IsPlaying then
					t:AdjustSpeed(0)
				end
				e.current = "hold"
				continue
			end
			if want ~= e.current then
				local nextTrack = if want ~= "none" then track(e, want) else nil
				for name, t in e.tracks do
					if name ~= want and t.IsPlaying then
						t:Stop(0.2)
					end
				end
				if nextTrack and not nextTrack.IsPlaying then
					nextTrack:Play(0.2)
					local t0 = e.body:GetAttribute(PossessionState.ATTR.ClipT0)
					if type(t0) == "number" and nextTrack.Length > 0 then
						nextTrack.TimePosition = (workspace:GetServerTimeNow() - t0) % nextTrack.Length
					end
				end
				e.current = want
			end
			local cur = e.current and e.tracks[e.current]
			if cur then
				local nominal = if e.current == "run"
					then set.nominalRun
					elseif e.current == "walk" then set.nominalWalk
					else nil
				cur:AdjustSpeed(AnimationDriver.clipSpeed(e.speed, nominal))
			end
		end
	end

	-- the air trick a body is doing this frame (its pose, or nil), and its sound once a move (near the camera only)
	local function trickFrame(e: Entry, now: number, far: boolean): { [string]: { number } }?
		local kind, elapsed = AnimationDriver.trickOf(
			KinematicPose.get(e.body),
			e.body:GetAttribute(AirTrick.ATTR.kind),
			e.body:GetAttribute(AirTrick.ATTR.at),
			now
		)
		if kind == nil or elapsed == nil or far then
			return nil
		end
		local began = now - elapsed
		if e.trickSeen == nil or math.abs(e.trickSeen - began) > 0.1 then
			e.trickSeen = began
			local id = AirTrick.SOUNDS[AirTrick.CUE[kind] or ""]
			if id and elapsed < 0.35 then -- (a move seen late, past a round trip, plays silent)
				local sound = Instance.new("Sound")
				sound.Name = AirTrick.CUE[kind]
				sound.SoundId = id
				sound.Volume = AirTrick.VOLUME
				sound.PlaybackSpeed = AirTrick.SPEED[kind] or 1
				sound.Parent = e.root
				sound:Play()
				sound.Ended:Once(function()
					sound:Destroy()
				end)
			end
		end
		local aimYaw, aimReach, seed, turn = AnimationDriver.trickAim(
			KinematicPose.get(e.body),
			e.body:GetAttribute(AirTrick.ATTR.aim),
			e.body:GetAttribute(AirTrick.ATTR.seed),
			e.body:GetAttribute(AirTrick.ATTR.turn)
		)
		return AirTrick.pose(kind, elapsed, aimYaw, aimReach, seed, turn)
	end

	-- the procedural gait writes Motor6D.Transform in Stepped (before the joints are solved)
	local clock = 0
	local function gaitStep(_t: number, dt: number)
		clock += dt
		for _, e in entries do
			local p = e.gait
			local creep = e.creep
			if creep and e.hero then
				-- the layers (heroLayers), multiplied onto what the clip gave each bone this frame
				local function layer(name: string, offset: CFrame)
					local bone = creep.bones[name]
					if bone == nil then
						return
					end
					local now = bone.Transform
					-- if the Animator did not write this bone since the last frame, `now` is our own
					-- value: start again from what the clip last gave
					local base = if creep.wrote[bone] == now then creep.base[bone] else now
					local out = base * offset
					creep.base[bone] = base
					creep.wrote[bone] = out
					bone.Transform = out
				end
				local now = workspace:GetServerTimeNow()
				local cf, camera = e.root.CFrame, workspace.CurrentCamera
				local far = camera ~= nil and (cf.Position - camera.CFrame.Position).Magnitude > Liveliness.RANGE
				local idleTrack = e.tracks.Idle
				local stance = if idleTrack then idleTrack.WeightCurrent else 0 -- (fading out too)
				local sample = AnimationDriver.liveSample(
					if e.groundPitch ~= 0 or e.groundRoll ~= 0
						then cf * CFrame.Angles(e.groundPitch, 0, e.groundRoll)
						else cf,
					e.speed,
					e.mode,
					KinematicPose.get(e.body),
					now,
					far,
					e.perch,
					stance
				)
				local live = if Liveliness.frame(creep.live, sample, dt) then creep.live else nil
				local trickPose = trickFrame(e, now, far)
				for name, r in AnimationDriver.heroLayers(creep.rig, now, creep.seed, live, trickPose) do
					layer(name, CFrame.new(r[4] or 0, r[5] or 0, r[6] or 0) * CFrame.Angles(r[1], r[2], r[3]))
				end
			end
			if #e.legs > 0 and e.med ~= nil and e.root.Anchored and AnimationDriver.medPose(e.med, e.footDrop).flat then
				-- a sitting patient's legs lie flat: the knees and ankles are straightened after the
				-- Animator has written the chair sit (it writes them again every frame, so nothing is
				-- left to put back when the pose ends)
				for _, joint in e.legs do
					joint.Transform = CFrame.identity
				end
			end
			actStep(e, dt)
			local torso = e.torso
			if torso and e.torsoW > 0 then
				-- a person walking or running: the hips and the chest steadied, the chest leaning forward and turning
				-- into a turn, on what the clip gave each joint this frame (if the Animator did not write since, from
				-- what it last gave: nothing is applied twice)
				local w = e.torsoW
				for _, j in torso do
					local now = j.joint.Transform
					local base = if j.wrote == now then j.base else now
					local rx, ry, rz = base:ToOrientation()
					local at = base.Position
					local sx, sy, sz, px, py = PeopleMotion.steady(rx, ry, rz, at.X, at.Y, w)
					local out = if j.chest
						then CFrame.new(px, at.Y, at.Z) * CFrame.fromOrientation(sx - e.bend * w, sy + e.twist * w, sz)
						else CFrame.new(px, py, at.Z) * CFrame.fromOrientation(sx, sy, sz)
					j.base, j.wrote = base, out
					j.joint.Transform = out
				end
			end
			if p == nil or #e.joints == 0 or e.hero ~= nil then
				continue -- (a hero rig is posed by its clips)
			end
			local kin = KinematicPose.get(e.body)
			if kin then
				e.phase = (e.phase + kin.cadence * dt) % (2 * math.pi)
			else
				e.phase = Gait.advance(e.phase, e.speed, dt, p)
			end
			local pose = Gait.pose(e.phase, e.speed, clock, p, e.tailN, if kin then kin.climb else 0)
			local camera = workspace.CurrentCamera
			local trickPoseP = trickFrame(
				e,
				workspace:GetServerTimeNow(),
				camera ~= nil and (e.root.Position - camera.CFrame.Position).Magnitude > AirTrick.RANGE
			)
			for _, j in e.joints do
				local cf = CFrame.identity
				local leg = if j.leg then pose.legs[j.leg] else nil
				if j.kind == "Upper" and leg then
					cf = CFrame.Angles(leg.upper, 0, 0)
				elseif j.kind == "Lower" and leg then
					cf = CFrame.Angles(leg.lower, 0, 0)
				elseif j.kind == "Tail" then
					local seg = pose.tail[j.index :: number]
					if seg then
						cf = CFrame.Angles(seg.pitch, seg.yaw, 0)
					end
				elseif j.kind == "Head" then
					cf = CFrame.Angles(pose.head, 0, 0)
				elseif j.kind == "Root" then
					cf = CFrame.new(0, pose.bob, 0) * CFrame.Angles(pose.rock, 0, 0)
					local tr = if trickPoseP then trickPoseP.Root else nil
					if tr then
						cf = cf * CFrame.new(tr[4] or 0, tr[5] or 0, tr[6] or 0) * CFrame.Angles(tr[1], tr[2], tr[3])
					end
				end
				j.motor.Transform = cf
			end
		end
	end

	for _, child in opts.container:GetChildren() do
		add(child)
	end
	local conns = {
		opts.container.ChildAdded:Connect(add),
		opts.container.ChildRemoved:Connect(remove),
		RunService.RenderStepped:Connect(step),
		RunService.Stepped:Connect(gaitStep),
	}

	return {
		stop = function()
			for _, c in conns do
				c:Disconnect()
			end
			for model in entries do
				remove(model)
			end
		end,
		bodies = function(): number
			return count
		end,
	}
end

return AnimationDriver
