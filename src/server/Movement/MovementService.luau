--!strict
-- ServerScriptService.Server.Movement.MovementService
-- Wires movement validation for every possessed body (BUILD_PLAN §4.4 #6; §1.5 step 6; HANDOFF rule 12):
--   * squirrel-family bodies (squirrel, rodent) go through MoveValidator (spike S3);
--   * every other kind (human, quadruped, drone, vehicle) gets a per-kind horizontal speed cap check (log-only);
--   * every body gets a 1 s pose history (Paintball/PoseHistory, the ring the arena rewinds; D29);
--   * onHandoff(actor, player, kind) is Possession's hook: SweptCollision.markTeleported(actor.id), a fresh validator
--     and pose history, on possess and on release.
-- Enforcement (Flags "moveValidatorEnforce", on since the live validator, 2026-11-18): the gentlest answer that stops a
-- cheat. A flagged squirrel is snapped back: the last packet that was clean becomes the body's state again, the
-- server moves the body there and tells its driver ("Correction": the snapshot to restore, and a new motor epoch),
-- and the validator starts afresh from it. Never a kick, whatever the count; every snap is logged.
-- The motor epoch: every packet carries the epoch the server last gave its driver (Possession.Granted's motorEpoch,
-- then each Correction). The server bumps it whenever it moves the body itself (snapped(), teleported(): the Reset
-- button, a minigame knocking an animal clear, the sky lift's platform), so a packet sent before the client knew is
-- dropped, never judged against where the body now is. The first packet of an epoch must be within reach of where the
-- server put the body (the gate: C.GATE_SLACK and the fastest the squirrel goes in at most C.GATE_MOVE: the client's
-- body is put there when it takes the move, so a first packet held back buys no reach) and the move to it is judged as
-- a whole (MoveValidator.hop: no climb above a leap, no hanging in the air, no wall), or it is snapped to the gate.
-- A squirrel's new body is the server's (engine.pin: anchored, its own) from the hand-off until its driver's first
-- packet passes the gate: a client that never sends cannot move it, and nothing is judged while its town streams in.
-- Only its own unpin hands the body back (Movement/BodyPin keeps every other path off a kept body), and stays pinned
-- until the engine says it did (not while the body rides); should a pinned body still move off where it is kept, it is
-- taken again and snapped back (reason "pin").
-- What packets cannot show, watch() does: the server's own view of the root (a client owns its body's physics), ten
-- to fifteen times a second:
--   * drift: the root against the last accepted packet by the packets' own pace (their speed over the packet's age,
--     the spread of their arrivals or half the round trip, and a little: driftBounds); a leap's start not yet in a
--     packet only for a moment (C.DRIFT_PERSIST); a root standing still judged against where the packets were when it
--     last moved (its updates held up); before an epoch's first packet, against the gate; for a while after a move
--     (ignoredFor: a round trip, twice, and a second) the place before it, within what the pace covers in a round trip;
--     never more than C.DRIFT_BASE and the fastest the squirrel goes since (C.DRIFT_LAG);
--   * walls: between two samples of the root once an epoch has settled, the live wall rays (a client that stops sending
--     still cannot walk through a house); a root by a rail (C.RAIL_NEAR: a trunk's bark, a downspout on a wall) crosses
--     a wall only where a packet on a rail within C.RAIL_RECENT of the crossing has the body drawn (_explained: its drawn
--     pose reaches the crossing's far end with no wall between; the root may lead the packets, so it waits that long);
--   * the air: while no packet is fresh, a root off the rails higher above any floor than a leap may only fall
--     (C.HIGH_LAG of a held update, then gravity): no hanging, no flying while silent;
--   * silence: a body that moves C.SILENT_MOVE with no packet accepted for C.SILENT seconds (a client that stopped
--     sending, or ignores its correction) is snapped, and one still sending under an old epoch ignoredFor after the
--     move it was told of is told again under the same epoch (a packet under it may still be on its way).
-- C.HOLD_AFTER snaps inside C.HOLD_WINDOW, and the body is held (engine.hold: the server takes its physics and keeps it
-- still) for C.HOLD_SECONDS, then given back with a new epoch. A body on the sky lift (suspend) is not judged at all.
-- For C.STREAM_GRACE after a hand-off a wall alone further than C.STREAMED from where the body was handed over does not
-- snap (logged): the town there may still be streaming in on its client, and a house it has not got yet is no wall to
-- its motor. Within C.STREAMED (Possession streams around the body before it hands it over) and for a slab, never
-- (validator round 9, the round-8 review's HIGH: a swap bought 3 s of walking through walls and roofs). A wall or slab
-- snap inside that window is not counted toward a hold (an honest client with a house not streamed is put back once).
-- Invariant E (validator round 9): a packet with ANY doubt (a violation of any weight, a wall or slab crossing graced or
-- weighed a third, a missing floor, a gap too long to judge move by move) never becomes the held place, the snap target,
-- the release place or the next gate: those are one place (sq.good, heldPlace), and it advances only on a clean packet
-- after a doubtful one that is reachable from it (no wall, or a way round a corner, and no slab between:
-- MoveValidator.reachable). A doubtful packet is accepted for the motion only (the drift's reference, the pace, the
-- duel's pose while fresh); a doubt the clean packets after it do not clear within C.DOUBT_SNAP is snapped back to the
-- held place ("unreached"). Validator round 10 (the round-9 review): watch() snaps such a doubt too once no packet has
-- come for C.DOUBT_QUIET (a client that sent one doubtful packet and stopped kept it); a doubt that is one packet judged
-- from the held place itself, a gap or a wall third a way round explains (verdict.cornered), is reached by that judgement,
-- and the clean packets after it are held (the chain: an honest body running round a house through loss bursts); and
-- the root is judged from where it was last judged clear (rootWall) or where the server put it (rootPut), so a root
-- moved less than a chord a sample, or kept inside after a snap, is judged. A packet with a number that is
-- not finite (SquirrelWire.sane) is snapped and never judged. No packet and no root sample costs more than a bounded
-- time: the validator's rail scans and long lines are bounded (MoveValidator.C.RAIL_REACH_MAX, ValidatorWorld.C).
-- Validator round 3 (2026-11-19, the rule: nothing judged by a number only the client claimed): the duel's pose of the
-- rodent is its last ACCEPTED packet (motorOf), a pounce is dated with the link's spread measured before the click and
-- by its own arrival offset when that is later than the spread explains (a clock slowed while a lunge is held), a click
-- dated at most C.CLICK_EARLY before it arrived and on its arrival when it came long after the launch it says it
-- preceded, the spread never above the round trip the engine measures, and the pace by the validator's kept speeds.
-- SAFE MODE (Flags "moveValidatorEnforce" off: Server/Main switches it off for the live game since 2026-11-21, the
-- flag's default stays on for the specs; versions 50 and 51 enforced, were never played in the real engine first, and
-- the owner could not play them): log-only. The client is believed, as in version
-- 47, and the validator only counts:
--   * no pin, no snap, no hold, no "ignored" telling: nothing here moves a body or corrects its driver. (A move the
--     game itself makes, teleported(): the Reset button, a minigame's knock, the lift's end, still tells the driver
--     where the body now is: msg.snap false.)
--   * the place every server system reads (heldPlace, strict or not, and through it ActorsRuntime.placeOf/heldPoseOf,
--     the nuts and hollows, safeTarget, a release) and the duel's pose (motorOf) are the NEWEST packet's, whatever the
--     validator says of it; when no packet has come for C.SAFE_SILENT while the server still sees the root, the root
--     itself (a client whose packets never arrive plays as before the live validator; silent() tells the duel to
--     believe its click alone, as it did then);
--   * a packet under an old epoch is dropped only for the round trips after the move the server made (it was sent
--     before the client knew); a client still on an old epoch after that is believed all the same;
--   * a pounce is dated by the packet's own attack window; a place a Reset may use is any grounded packet off the rails;
--   * the validator still judges every packet, for the numbers only, inside pcall: an error anywhere in it is caught,
--     counted, logged at most once per C.FAULT_LOG seconds per body, and the packet stands unjudged; a packet whose
--     judging took longer than C.JUDGE_BUDGET, the second within C.JUDGE_WINDOW, benches that body's judging for
--     C.JUDGE_BENCH seconds (counted);
--   * watch() only remembers the root. Every other call into the validator here (a teleport's rebase, a hand-off, the
--     meter, a re-seat's reach, a Reset's floor) is caught the same way.
-- stats() carries what the owner's panel shows (Shared/Movement/MoveDiag): accepted, codes, judgeErrors, firstError, judged,
-- judgeMs, judgeMaxMs, benched, unjudged, believed.
-- Pure over injected collaborators; no side effects on require.
-- Interface: new(deps) -> Movement; M:silent(actorId, now) -> boolean; M:fault(what, actorId, err); M:onHandoff(actor, player?, kind); M:packet(actorId, kind, packet, now) ->
--   Verdict?; M:teleported(actorId, x, y, z, why, now); M:suspend(actorId, on); M:watch(actorId, x, y, z, now);
--   M:epochOf(actorId) -> number; M:meterOf(actorId, now) -> (stamina, winded) (the grant's sprint meter); M:railReach(x0, y0, z0, x1, y1, z1) (a release's re-seat); M:safeTarget(actorId) -> (x, y, z)? (where a Reset puts the body); M:heldPlace(actorId)
--   -> (x, y, z)? (THE place the server holds for a held squirrel: invariant D); M:motorOf(actorId) -> (snapshot?, at?, pounceAt?, cleanAt?);
--   M:clickAt(actorId, clock, now) ->
--   number?; M:clickNew(actorId, seq) -> boolean (a click's number not taken yet: the first copy of a click to arrive,
--   the Duel remote's or a motor packet's (verdict.click), is the one taken); M:isPinned(actorId) -> boolean; M:pose(actorId, t) -> (x, y, z)?; M:paceOf(actorId) -> number? (read
--   only: the flat pace of the accepted packets, Stealth/Pace.stretch); M:stats() -> Stats; C

local Import = require("../Import")
local Flags = Import.shared("Config/Flags") :: typeof(require("../../shared/Config/Flags"))
local Log = Import.shared("Util/Log") :: typeof(require("../../shared/Util/Log"))
local Units = Import.shared("Config/Units") :: typeof(require("../../shared/Config/Units"))
local SquirrelWire = Import.shared("Movement/SquirrelWire") :: typeof(require("../../shared/Movement/SquirrelWire"))
local PoseHistory = require("../Paintball/PoseHistory")
local MoveValidator = require("./MoveValidator")
local SquirrelMotor = Import.shared("Movement/SquirrelMotor") :: typeof(require("../../shared/Movement/SquirrelMotor"))
local Recovery = Import.shared("Movement/Recovery") :: typeof(require("../../shared/Movement/Recovery"))
local Motion = Import.shared("Routes/Motion") :: typeof(require("../../shared/Routes/Motion"))
local Curve = Import.shared("Routes/Curve") :: typeof(require("../../shared/Routes/Curve"))
local Pace = Import.shared("Stealth/Pace") :: typeof(require("../../shared/Stealth/Pace"))

local ValidatorWorld = require("./ValidatorWorld")

-- What the server says to a squirrel's driver ("Correction"): the new epoch, where the body is (feet), and for a
-- snap the motor state to restore.
export type Correction = {
	epoch: number,
	x: number,
	y: number,
	z: number,
	snapshot: { [string]: number | boolean }?,
	why: string,
	snap: boolean, -- a snap-back (the server moves the body itself); false for a move the server already made
}

export type Engine = {
	-- tell the body's driver (and, for a snap, move the body on the server: feet at x, y, z)
	correct: (actorId: any, msg: Correction) -> (),
	-- take the body's physics and keep it still at x, y, z (feet) for `seconds`, then give it back
	hold: ((actorId: any, x: number, y: number, z: number, seconds: number) -> ())?,
	-- on: the server takes a newly held body's physics and keeps it still where it stands (anchored, its own, marked kept:
	-- Movement/BodyPin); off: gives it to its driver (the first packet passed the gate) -> whether it did (false: not
	-- now, the body rides; nil counts as done)
	pin: ((actorId: any, on: boolean) -> boolean?)?,
}

export type Deps = {
	validator: MoveValidator.MoveValidator?, -- squirrel packets; nil = no rail validation (tests)
	swept: { markTeleported: (self: any, actorId: any) -> () }?, -- Traffic/SweptCollision instance
	historySeconds: number?, -- default 1.0 (Tunables movement.poseHistorySecs)
	historyHz: number?, -- default 60
	speedCaps: { [string]: number }?, -- studs/s per kind for the generic check
	tolerance: number?, -- multiplier on the caps (default 1.25)
	enforce: boolean?, -- snap flagged squirrels back (default: Flags "moveValidatorEnforce")
	engine: Engine?, -- the game's hands (Boot/Game); nil: nothing is sent or moved (the decisions are still made)
	-- where a body stands when it changes hands (feet), for the first packet's gate; nil: no gate at a hand-off
	poseOf: ((actor: any) -> (number?, number?, number?))?,
	clock: (() -> number)?, -- seconds, for the cost of judging a packet in safe mode (default os.clock)
}

-- Generic packets: position (studs) and the client clock.
export type GenericPacket = { seq: number, t: number, x: number, y: number, z: number }

export type Stats = {
	packets: number,
	flagged: number,
	overSpeed: number,
	handoffs: number,
	corrections: number,
	snaps: number,
	stale: number,
	teleports: number,
	holds: number,
	pins: number, -- new bodies the server kept until a first packet (engine.pin)
	reasons: { [string]: number },
	accepted: number, -- squirrel packets taken as the body's place
	codes: { [string]: number }, -- violations by code, every packet judged (flagged or not)
	judgeErrors: number, -- errors caught in the validator's code (safe mode) or reported by the game (fault)
	firstError: string?, -- the first of them (truncated)
	lastError: string?,
	judged: number, -- packets judged in safe mode, and what judging them cost:
	judgeMs: number, -- ... in all (milliseconds)
	judgeMaxMs: number, -- ... the worst one
	benched: number, -- times a body's judging was stopped for C.JUDGE_BENCH after a packet over C.JUDGE_BUDGET
	unjudged: number, -- packets taken with no verdict (the validator failed on them, or was benched)
	believed: number, -- packets under an old epoch taken all the same (safe mode: long after the server's move)
}

type Gate = { x: number, y: number, z: number, at: number, snapshot: { [string]: number | boolean }? }

type Squirrel = {
	epoch: number,
	gate: Gate?,
	good: { [string]: number | boolean }?, -- the last clean packet's snapshot (a snap's target)
	shot: { [string]: number | boolean }?, -- the last accepted packet's snapshot (where the duel has the rodent)
	cleanAt: number?, -- server time of the last clean packet
	lastAt: number?, -- server time of the last accepted packet
	pounceAt: number?, -- server time of the last pounce launch a clean packet showed (the envelope saw the launch)
	pounceClock: number?, -- its client clock
	since: number?, -- server time of this epoch's first accepted packet
	possessedAt: number?, -- server time of the first packet after the hand-off (0: the hand-off, none yet)
	handoff: Gate?, -- where the body was handed over (the client streamed C.STREAMED around it before it got the body)
	base: Gate?, -- the gate this epoch's first packet passed (the held place until a packet is held: invariant E)
	-- server time of the first doubtful packet accepted since the held place last advanced (nil: none; invariant E)
	doubtAt: number?,
	reachAt: number?, -- server time the held place was last asked to reach a clean packet (C.REACH_EVERY)
	-- the standing doubt is one packet reached from the held place by its own judgement (verdict.cornered: a gap, or a
	-- wall third a way round a corner explains, judged from the held place itself): the clean packets after it are
	-- reached through it (validator round 10)
	chain: boolean?,
	lastX: number,
	lastY: number,
	lastZ: number,
	placed: boolean, -- lastX/Y/Z hold a packet the server accepted (false: never yet; they are no place then)
	suspended: boolean,
	heldUntil: number?,
	held: Gate?,
	snapTimes: { number },
	prior: Gate?, -- the place before the last move the server made (its own updates may still be on their way)
	priorUntil: number,
	rootX: number?, -- the last sample of the root watch() saw this epoch
	rootY: number,
	rootZ: number,
	rootAt: number,
	-- the root's wall anchors (validator round 10, the round-9 review's LOW-MEDIUM: a root moved less than a chord a sample
	-- was never wall-tested, and after a snap its next sample never was): where the root was last judged clear of walls
	-- (kept across the server's moves: its own updates in flight continue from there) ...
	rootWall: Gate?,
	-- ... and where the server last put the body (a snap, a teleport, a hand-off), until a root sample is clear of it
	rootPut: Gate?,
	highSince: number?, -- the root has been high in the air with nothing near since then (its C.HIGH_LAG runs from it)
	highY: number, -- ... from this height ...
	highFrom: number, -- ... at this time (highSince, or the last move the server made since: rebase)
	lastRiver: boolean, -- the last accepted packet was the client's own river recovery (MoveValidator's verdict.river)
	landings: number, -- accepted packets that were the client's own river (or sea) recovery, ever (riverLandings)
	safe: any, -- Movement/Recovery History: the places accepted clean grounded packets stood, a floor under the feet
	paces: { number }, -- the recent packets' speeds (studs/s: their velocity, or the step from the one before)
	-- the recent packets' arrival offsets (server time - client clock) and the link's round trip then
	offsets: { { at: number, off: number, ping: number } },
	rootMovedAt: number, -- server time the root last moved (its updates come while it moves)
	overSince: number?, -- the root has been beyond the packets' own pace since then
	toldAt: number?, -- server time the driver was last told again of the move it ignores
	pinned: boolean, -- a newly held body the server keeps (engine.pin) until its driver's first packet passes the gate
	pinnedAt: number, -- server time it was first watched pinned (0: not yet)
	pinAt: Gate?, -- where a pinned body is kept (the hand-off's place, or where the server moved it since)
	railAt: number?, -- server time of the last accepted packet on a rail
	-- the recent accepted packets on a rail (their snapshots and arrival), C.RAIL_RECENT and a little back
	rails: { { at: number, shot: { [string]: number | boolean } } },
	-- the root's crossings of a wall by a rail not yet explained by a packet on a rail (their time, the root's far end, and
	-- where its line started: the anchor)
	crossings: { Crossing },
	-- the last click the duel dated (clickAt): its client clock, arrival, and the link's spread measured before it
	click: { at: number, clock: number, spread: number }?,
	-- the newest click number taken (clickNew: the remote's and the packets' copies of one click count once)
	clickSeq: number?,
	seq: number?, -- safe mode: the newest packet number taken (an older one overtaken on the way is dropped)
	benchUntil: number?, -- safe mode: no packet of this body is judged before this server time (C.JUDGE_BENCH)
	slowAt: number?, -- safe mode: server time of the last packet whose judging went over C.JUDGE_BUDGET
}

-- a crossing of a wall by the root's line, from (fx, fy, fz) to (x, y, z), at server time `at`
type Crossing = { at: number, x: number, y: number, z: number, fx: number?, fy: number?, fz: number? }

export type Movement = {
	deps: Deps,
	histories: { [any]: PoseHistory.History },
	last: { [any]: GenericPacket },
	squirrels: { [any]: Squirrel },
	log: any,
	_stats: Stats,
	_epoch: number,
	onHandoff: (self: Movement, actor: any, player: any?, kind: string) -> (),
	packet: (self: Movement, actorId: any, kind: string, packet: any, now: number) -> any,
	teleported: (self: Movement, actorId: any, x: number, y: number, z: number, why: string, now: number) -> (),
	suspend: (self: Movement, actorId: any, on: boolean) -> (),
	watch: (self: Movement, actorId: any, x: number, y: number, z: number, now: number) -> (),
	_rootPath: (self: Movement, actorId: any, sq: Squirrel, x: number, y: number, z: number, now: number) -> string?,
	_reached: (self: Movement, actorId: any, sq: Squirrel, snapshot: { [string]: number | boolean }) -> boolean,
	_explained: (self: Movement, sq: Squirrel, c: Crossing, rail: any?) -> boolean,
	epochOf: (self: Movement, actorId: any) -> number,
	meterOf: (self: Movement, actorId: any, now: number) -> (number, boolean),
	railReach: (self: Movement, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number) -> boolean,
	safeTarget: (self: Movement, actorId: any) -> (number?, number?, number?),
	heldPlace: (self: Movement, actorId: any, current: boolean?) -> (number?, number?, number?),
	clickAt: (self: Movement, actorId: any, clock: any, now: number) -> number?,
	riverLandings: (self: Movement, actorId: any) -> number,
	clickNew: (self: Movement, actorId: any, seq: any) -> boolean,
	motorOf: (self: Movement, actorId: any) -> ({ [string]: number | boolean }?, number?, number?, number?),
	paceOf: (self: Movement, actorId: any) -> number?,
	isPinned: (self: Movement, actorId: any) -> boolean,
	silent: (self: Movement, actorId: any, now: number) -> boolean,
	fault: (self: Movement, what: string, actorId: any, err: any) -> (),
	pose: (self: Movement, actorId: any, t: number) -> (number?, number?, number?),
	stats: (self: Movement) -> Stats,
}

local MovementService = {}

MovementService.C = table.freeze({
	GATE_SLACK = 6, -- studs: the first packet of an epoch this near where the server put the body (root or feet) ...
	GATE_MOVE = 0.6, -- ... plus the fastest the squirrel goes in at most this many seconds
	-- a gate high in the air (no floor within a leap under it): the first packet may fall from it, no higher than this
	-- above it nor rising faster (studs, studs/s) ...
	GATE_RISE = 1,
	GATE_AIR = 0.15, -- ... and no further across than GATE_SLACK and the fastest pace for this many seconds
	DRIFT_BASE = 8, -- studs: the root against the last accepted packet (the drawn pose eases behind the motor)
	DRIFT_LAG = 0.6, -- seconds: how far the root may lead the packets (their jitter against the root's)
	DRIFT_FRESH = 0.5, -- seconds: packets older than this are late; the root's height is then judged
	SETTLE = 1, -- seconds after an epoch's first packet in which the place before a move still counts
	IGNORED = 2, -- seconds after a move the server made: packets still under the old epoch mean the client ignores it
	SILENT = 5, -- seconds with no accepted packet ...
	SILENT_MOVE = 6, -- ... while the root moved this far from the last known place: snapped
	HOLD_AFTER = 3, -- snaps ...
	HOLD_WINDOW = 10, -- ... inside this many seconds: the body is held
	HOLD_SECONDS = 2,
	STREAM_GRACE = 3, -- seconds after a hand-off's first packet in which a wall alone is logged, not snapped ...
	-- ... only further than this from where the body was handed over (studs: the place's StreamingMinRadius; Possession
	-- streams around the body before it hands it over, so its client has the town that near)
	STREAMED = 64,
	-- seconds a doubtful packet's doubt may stand with no clean packet reachable from the held place before the body is
	-- snapped back there (invariant E: "unreached")
	DOUBT_SNAP = 1,
	-- seconds with no packet accepted after which watch() snaps such a doubt back itself (validator round 10, the round-9
	-- review's LOW-MEDIUM: a client that stopped sending after a doubtful packet kept it for good): longer than a loss
	-- burst an honest link has (1 s) and its jitter, so the packet after one still clears it
	DOUBT_QUIET = 1.5,
	-- seconds: while a doubt stands, the held place is asked to reach a clean packet at most this often (its rays bounded)
	REACH_EVERY = 0.2,
	ROOT_STEP = 0.25, -- seconds: two samples of the root further apart than this are not judged for walls
	-- studs: a root this near a rail's samples (the feet drawn on a big trunk's bark are up to 5.95 off them) is not judged
	-- for height, nor for walls while the packets have the body on a rail ...
	RAIL_NEAR = 6.5,
	RAIL_RECENT = 1, -- ... one accepted within this many seconds of the root's crossing, before it or after it
	-- studs (with half the route's sample spacing): a root line this near a route's centreline at both ends and its middle
	-- ran along that route (_explained: a crossing of the route's own collider, as the fallen log's thresholds)
	ROUTE_ON = 1,

	DRIFT_FRESH_LAG = 0.1, -- seconds: what the root may lead the packets by beyond their arrivals' spread (the send rates)
	DRIFT_DV = 55, -- studs/s: a leap's start from standing (the root may show it a moment before a packet does)
	DRIFT_ACCEL = 80, -- studs/s^2: a fall's gain in speed (gravity) and a sprint's
	DRIFT_PERSIST = 0.6, -- seconds the root may stay beyond the packets' own pace (a leap's start) before it is drift
	SPREAD_WINDOW = 2, -- seconds of packet arrivals whose spread (latest less earliest arrival offset) is the jitter ...
	SPREAD_MAX = 0.5, -- ... never counted above this (nor half the link's round trip)
	-- seconds a root standing still may be judged against older packets (its updates held up: validator round 10, an
	-- honest loss burst of 1 s loses the root's updates as well, and the packets after it may come in first) ...
	ROOT_STALE_MAX = 1.5,
	-- ... only when the packets show a burst too (validator round 11, the round-10 review's LOW: a root written every
	-- 1.4 s while clean packets came steadily stood up to 25 st behind them, never drift): a gap between two packets'
	-- arrivals at least ROOT_BURST long within a send interval and the arrivals' spread of the root's last move; then for
	-- no longer than that gap, the spread and ROOT_CATCHUP (the root's updates after a burst may come after its packets)
	ROOT_BURST = 0.2,
	ROOT_CATCHUP = 0.3,
	PACE_PAIRS = 4, -- the pace is the fastest of this many recent packets (their own velocity, or their step)
	HIGH_LAG = 1, -- seconds a root high in the air may keep its height (a held-up update) before it must fall
	PIN_LOG = 20, -- seconds a new body may stay pinned with no packet past the gate before it is logged (it stays)
	-- seconds: the most of the engine's round trip (Player:GetNetworkPing, up to 10 s) any wait or window here takes; a
	-- slower link is no reason to let the root sit further off for longer
	PING_MAX = 1,
	-- seconds of client clock: a pounce is dated only from a packet that follows the last one taken by no more than this
	-- (a send interval and the longest frame: a lost packet at 60 frames a second) and the arrivals' spread (a packet
	-- overtaken by a later one is dropped) up to POUNCE_SPREAD_MAX: a longer silence may hide a lunge held back for a
	-- better moment
	POUNCE_GAP = SquirrelWire.SEND_EVERY + SquirrelMotor.params.frameDtCap,
	POUNCE_SPREAD_MAX = 0.3,
	-- seconds: the most a click's own clock may put it before the remote carrying it arrived: the wind-up (0.12) and the
	-- most jitter a pounce's date allows (POUNCE_SPREAD_MAX). (It was 1 s, for a remote resent after a loss; the round-3
	-- review: a click sent once the lunge had reached the person, back-dated onto it, was tied. A click resent that late
	-- now loses its pounce, logged)
	CLICK_EARLY = 0.4,
	-- seconds a click's measured spread stands for the pounce that follows it (the wind-up and the longest hold the tie
	-- takes, with room)
	CLICK_HOLD = 1,
	RAIL_KEEP = 2, -- seconds of packets on a rail kept to explain a crossing of the root by a rail (RAIL_RECENT either side)
	CROSSINGS_MAX = 4, -- unexplained crossings kept at once (a fifth is a wall at once)
	RAILS_TRIED = 8, -- rail packets a new crossing is tried against (the newest)
	RIVER_ROOT_RISE = 1, -- studs: the root on the quay ahead of the packet, this near the quay's height (a step on)
	FLOOR_SEARCH = 200, -- studs: how far under a held place with no floor a Reset looks for one (safeTarget)
	-- safe mode (log-only):
	JUDGE_BUDGET = 0.002, -- seconds: judging one packet longer than this ...
	JUDGE_WINDOW = 1, -- ... twice within this many seconds (one alone: a cold cache, a collection) ...
	JUDGE_BENCH = 5, -- ... stops that body's judging for this many seconds
	FAULT_LOG = 5, -- seconds between two log lines of one body's validator errors
	FAULT_TEXT = 160, -- characters of an error kept for the owner's panel
	-- seconds with no packet taken after which the root the server sees is the body's place, and the duel believes a
	-- click alone (a client whose packets do not arrive)
	SAFE_SILENT = 0.5,
})
local C = MovementService.C

-- W1 caps for the non-rail kinds (studs/s): sprinting human 16, deer/fox running, the drone's speed,
-- the fastest player vehicle (jet ski 20 u/s). Tunables-driven in W2 when the motors land.
MovementService.DEFAULT_CAPS = {
	human = 16,
	quadruped = Units.st(14),
	drone = Units.st(24),
	vehicle = Units.st(20),
} :: { [string]: number }

local RAIL_KINDS = { squirrel = true, rodent = true }

local function dist(ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2)
end

local function finite3(x: any, y: any, z: any): boolean
	local m = SquirrelWire.MAX_MAGNITUDE
	return type(x) == "number"
		and type(y) == "number"
		and type(z) == "number"
		and math.abs(x) < m
		and math.abs(y) < m
		and math.abs(z) < m
end

-- fallsFrom(validator, gate, next, fast): the gate itself is high in the air (a body taken, or put back, mid-leap with no
-- floor within a leap under it) and the first packet only falls from it: no higher than C.GATE_RISE above it, not
-- rising, and no further across than C.GATE_SLACK and C.GATE_AIR of the fastest pace (the client's body starts there)
local function fallsFrom(validator: any, gate: Gate, next: any, fast: number): boolean
	local landable = validator.world.landable
	if landable == nil or landable(gate.x, gate.y, gate.z, MoveValidator.apexAllowance()) then
		return false
	end
	local across = math.sqrt((next.x - gate.x) ^ 2 + (next.z - gate.z) ^ 2)
	return next.y <= gate.y + C.GATE_RISE
		and (next.vy or 0) <= C.GATE_RISE
		and across <= C.GATE_SLACK + fast * C.GATE_AIR
end

function MovementService.new(deps: Deps): Movement
	local hz = deps.historyHz or 60
	local seconds = deps.historySeconds or 1.0
	local m = {
		deps = deps,
		histories = {},
		last = {},
		squirrels = {},
		log = Log.new("Movement"),
		_stats = {
			packets = 0,
			flagged = 0,
			overSpeed = 0,
			handoffs = 0,
			corrections = 0,
			snaps = 0,
			stale = 0,
			teleports = 0,
			holds = 0,
			pins = 0,
			reasons = {},
			accepted = 0,
			codes = {},
			judgeErrors = 0,
			firstError = nil,
			lastError = nil,
			judged = 0,
			judgeMs = 0,
			judgeMaxMs = 0,
			benched = 0,
			unjudged = 0,
			believed = 0,
		},
		_epoch = 0,
	} :: Movement

	local function enforcing(): boolean
		if deps.enforce ~= nil then
			return deps.enforce
		end
		return Flags.enabled("moveValidatorEnforce")
	end

	-- fault(self, what, id, err): an error caught in the validator's code (safe mode), or one the game caught round a
	-- call into this service: counted, the first kept for the owner's panel, logged at most once per C.FAULT_LOG
	-- seconds per body
	local function fault(self: Movement, what: string, id: any, err: any)
		local st = self._stats
		st.judgeErrors += 1
		local text = string.sub(`{what}: {tostring(err)}`, 1, C.FAULT_TEXT)
		st.firstError = st.firstError or text
		st.lastError = text
		self.log:every(`fault:{id}`, C.FAULT_LOG, "warn", `{id}: the movement validator failed ({text}); not judged`)
	end
	m.fault = fault

	-- guarded(self, what, id, fn) -> done: fn, a call into the validator. Enforcing: run as it always was. Safe mode:
	-- its errors are caught (fault), and the caller goes on without it
	local function guarded(self: Movement, what: string, id: any, fn: () -> ()): boolean
		if enforcing() then
			fn()
			return true
		end
		local ok, err = pcall(fn :: any)
		if not ok then
			fault(self, what, id, err)
		end
		return ok
	end

	local function history(self: Movement, id: any): PoseHistory.History
		local h = self.histories[id]
		if not h then
			h = PoseHistory.new(seconds, hz)
			self.histories[id] = h
		end
		return h
	end

	local function nextEpoch(self: Movement): number
		self._epoch += 1
		return self._epoch
	end

	local function squirrel(self: Movement, id: any): Squirrel
		local sq = self.squirrels[id]
		if not sq then
			sq = {
				epoch = nextEpoch(self),
				gate = nil,
				good = nil,
				lastAt = nil,
				pounceAt = nil,
				pounceClock = nil,
				since = nil,
				lastX = 0,
				lastY = 0,
				lastZ = 0,
				placed = false,
				suspended = false,
				heldUntil = nil,
				held = nil,
				snapTimes = {},
				prior = nil,
				priorUntil = -math.huge,
				rootX = nil,
				rootY = 0,
				rootZ = 0,
				rootAt = -math.huge,
				highSince = nil,
				highY = 0,
				highFrom = 0,
				lastRiver = false,
				landings = 0,
				safe = Recovery.newHistory(),
				pinned = false,
				pinnedAt = 0,
				paces = {},
				offsets = {},
				rails = {},
				crossings = {},
				overSince = nil,
				rootMovedAt = 0,
			}
			self.squirrels[id] = sq
		end
		return sq
	end

	local function fastest(self: Movement, id: any): number
		local v = self.deps.validator
		return if v then v:fastest(id) else 60
	end

	-- count(self, v): a verdict's violations by code, for the owner's panel (numbers only)
	local function count(self: Movement, violations: any)
		local codes = self._stats.codes
		if type(violations) == "table" then
			for _, x in violations do
				local code = if type(x) == "table" then tostring(x.code) else "?"
				codes[code] = (codes[code] or 0) + 1
			end
		end
	end

	local tell: (self: Movement, id: any, sq: Squirrel, t: Gate, why: string, now: number, noHold: boolean?) -> ()

	-- pingOf(self, id): the driver's round trip as the engine measures it, never above C.PING_MAX (0: unknown)
	local function pingOf(self: Movement, id: any): number
		local v = self.deps.validator
		local ping: any = nil
		if v then
			-- (the engine's own measure, through the game's hands: a failure there is "unknown")
			local ok, got = pcall(v.pingOf, id)
			ping = if ok then got else nil
		end
		return if type(ping) == "number" and ping >= 0 then math.min(ping, C.PING_MAX) else 0
	end

	-- ignoredFor(self, id): how long after telling its driver of a move the server waits for packets under the new
	-- epoch before it takes the old one's for a client ignoring it (a correction and the first packet after it cross
	-- the link twice: the engine's round trip, twice, and a second)
	local function ignoredFor(self: Movement, id: any): number
		return math.max(C.IGNORED, 2 * pingOf(self, id) + 1)
	end

	-- a new epoch from `target`: the validator forgets, the first packet of the epoch is gated there; the place before
	-- the move (the root last seen, else the last packet) still counts for the drift a while
	-- (`snapped`: the root was judged, so the place before is the last packet's, or the gate's, never the root's)
	-- (`keepUntil`, a snap's: the server time the body held the target place; the displacement governor keeps its history
	-- up to then: MoveValidator.anchor. nil: a move the server made (a Reset, a hold given back, a knock): the governor's
	-- whole history is carried to the target, MoveValidator.relocate. Invariant C (validator round 7): nothing the client
	-- can trigger starts the governor afresh, nor the in-air timer: a root high in the air when the move came must fall
	-- from the target from now on, its C.HIGH_LAG not given again)
	local function rebase(self: Movement, id: any, sq: Squirrel, target: Gate, snapped: boolean?, keepUntil: number?)
		local now = target.at
		local gate = sq.gate
		if sq.rootX and not snapped then
			sq.prior = { x = sq.rootX :: number, y = sq.rootY, z = sq.rootZ, at = now }
		elseif sq.lastAt then
			sq.prior = { x = sq.lastX, y = sq.lastY, z = sq.lastZ, at = now }
		elseif gate and snapped then
			sq.prior = { x = gate.x, y = gate.y, z = gate.z, at = now }
		end
		sq.priorUntil = now + ignoredFor(self, id)
		sq.toldAt = nil
		sq.rootX = nil
		sq.rootPut = { x = target.x, y = target.y, z = target.z, at = now }
		table.clear(sq.crossings)
		table.clear(sq.rails)
		if sq.highSince ~= nil then
			sq.highY, sq.highFrom = target.y, now
		end
		sq.overSince = nil
		sq.epoch = nextEpoch(self)
		sq.gate = target
		if sq.pinned then
			sq.pinAt = target -- (a pinned body the server moved is kept where it put it)
		end
		sq.lastAt = nil
		sq.since = nil
		sq.good = nil -- (a snap from here on goes to the gate, never back over the move)
		sq.base = nil
		sq.doubtAt = nil
		sq.chain = nil
		sq.shot = nil
		sq.cleanAt = nil
		sq.pounceAt = nil
		sq.pounceClock = nil
		local validator = self.deps.validator
		if validator then
			guarded(self, "rebase", id, function()
				validator:reset(id, nil)
				if keepUntil then
					validator:anchor(id, target.x, target.y, target.z, now, keepUntil)
				else
					validator:relocate(id, target.x, target.y, target.z, now)
				end
			end)
		end
		if self.deps.swept then
			self.deps.swept:markTeleported(id)
		end
		self.histories[id] = nil
	end

	-- anchorOf(sq): a place the server itself holds for the body, to judge a packet the validator has no baseline for
	-- (validator round 6, invariant A): where it keeps a pinned body, else the root it last saw this epoch, else the last
	-- packet it accepted; nil when it knows none (never an uninitialised 0, 0, 0: the round-5 review). Invariant E (round
	-- 9): the held place (the last clean packet, or the gate this epoch's first packet passed) before the root or a
	-- packet that may have been doubtful
	local function anchorOf(sq: Squirrel): Gate?
		local pin = sq.pinAt
		if sq.pinned and pin then
			return { x = pin.x, y = pin.y, z = pin.z, at = pin.at }
		end
		local good = sq.good
		if good then
			return { x = good.x :: number, y = good.y :: number, z = good.z :: number, at = sq.cleanAt or 0 }
		end
		local base = sq.base
		if base then
			return { x = base.x, y = base.y, z = base.z, at = base.at }
		end
		if sq.rootX then
			return { x = sq.rootX :: number, y = sq.rootY, z = sq.rootZ, at = sq.rootAt }
		end
		if sq.placed then
			return { x = sq.lastX, y = sq.lastY, z = sq.lastZ, at = 0 }
		end
		return nil
	end

	-- snap the body back to `target` (default: the last clean packet, else the gate, else a place the server holds:
	-- anchorOf), tell its driver, hold it after a run of snaps. With no place known at all nothing is moved (logged)
	local function snap(self: Movement, id: any, why: string, now: number, target: Gate?, noHold: boolean?)
		local sq = squirrel(self, id)
		local to = target
		-- (the server time the body held the target: the governor's history is kept to then)
		local keepUntil: number? = if target then (if target.at > 0 then target.at else now) else nil
		if to == nil then
			local good = sq.good
			if good then
				to = { x = good.x :: number, y = good.y :: number, z = good.z :: number, at = now, snapshot = good }
				keepUntil = sq.cleanAt or now
			elseif sq.gate then
				to = sq.gate
				keepUntil = if (sq.gate :: Gate).at > 0 then (sq.gate :: Gate).at else now
			elseif sq.base then
				-- (the gate this epoch's first packet passed: no packet held since, invariant E)
				to = sq.base
				keepUntil = if (sq.base :: Gate).at > 0 then (sq.base :: Gate).at else now
			else
				to = anchorOf(sq) -- (a place the server saw: the governor's history carried there, rebase)
			end
		end
		if to == nil then
			self.log:every(`snap:{id}`, 1, "warn", `{id}: no place to snap back to ({why}); not moved`)
			return
		end
		local t = to :: Gate
		local gate: Gate = { x = t.x, y = t.y, z = t.z, at = now, snapshot = t.snapshot }
		rebase(self, id, sq, gate, true, keepUntil)
		tell(self, id, sq, gate, why, now, noHold)
	end

	-- tell(self, id, sq, gate, why, now, noHold?): the snap to `gate` under the current epoch: counted, logged, the body
	-- moved there and its driver told; a run of them holds it (`noHold`: not counted toward a hold)
	function tell(self: Movement, id: any, sq: Squirrel, t: Gate, why: string, now: number, noHold: boolean?)
		local gate = t
		local st = self._stats
		st.snaps += 1
		st.corrections += 1
		st.reasons[why] = (st.reasons[why] or 0) + 1
		if not noHold then
			table.insert(sq.snapTimes, now)
		end
		while #sq.snapTimes > 0 and now - sq.snapTimes[1] > C.HOLD_WINDOW do
			table.remove(sq.snapTimes, 1)
		end
		self.log:every(
			`snap:{id}`,
			1,
			"warn",
			`{id} snapped back ({why}) to {math.floor(t.x)}, {math.floor(t.y)}, {math.floor(t.z)}; {#sq.snapTimes} in {C.HOLD_WINDOW} s`
		)
		local engine = self.deps.engine
		if engine then
			engine.correct(
				id,
				{ epoch = sq.epoch, x = t.x, y = t.y, z = t.z, snapshot = t.snapshot, why = why, snap = true }
			)
			if #sq.snapTimes >= C.HOLD_AFTER and engine.hold and sq.heldUntil == nil and not sq.pinned then
				sq.heldUntil = now + C.HOLD_SECONDS
				sq.held = gate
				st.holds += 1
				self.log:every(`hold:{id}`, 5, "warn", `{id} held for {C.HOLD_SECONDS} s after {#sq.snapTimes} snaps`)
				engine.hold(id, t.x, t.y, t.z, C.HOLD_SECONDS)
			end
		end
	end

	function m.onHandoff(self: Movement, actor: any, _player: any?, kind: string)
		local id = actor.id
		self._stats.handoffs += 1
		if self.deps.swept then
			self.deps.swept:markTeleported(id)
		end
		local known = self.deps.validator
		if known then
			guarded(self, "handoff", id, function()
				known:forget(id) -- a new start: the next packet is the new baseline
			end)
		end
		self.histories[id] = nil
		self.last[id] = nil
		local old = self.squirrels[id]
		local engine = self.deps.engine
		if old and old.pinned and engine and engine.pin then
			engine.pin(id, false) -- (a body still kept goes back to the AI: no longer the validator's)
		end
		self.squirrels[id] = nil
		if kind == "possess" then
			local sq = squirrel(self, id)
			local poseOf = self.deps.poseOf
			if poseOf then
				local x, y, z = poseOf(actor)
				if x and y and z then
					sq.gate = { x = x, y = y, z = z, at = 0 } -- (its time is set by the first packet or watch)
					sq.handoff = { x = x, y = y, z = z, at = 0 }
					sq.rootPut = { x = x, y = y, z = z, at = 0 }
				end
			end
			sq.possessedAt = 0
			-- a squirrel's new body is the server's until its driver's first packet passes the gate (pin)
			if RAIL_KINDS[actor.species] and self.deps.validator and engine and engine.pin and enforcing() then
				sq.pinned = true
				sq.pinAt = sq.gate
				self._stats.pins += 1
				engine.pin(id, true)
			end
		end
	end

	-- pace(self, id, sq, snapshot, now): an accepted packet's speed, arrival offset and the link's round trip, for the
	-- drift's bounds
	local function pace(self: Movement, id: any, sq: Squirrel, shot: { [string]: number | boolean }, now: number)
		local vx, vy, vz = shot.vx :: number, shot.vy :: number, shot.vz :: number
		local v = math.sqrt(vx * vx + vy * vy + vz * vz)
		local clock = shot.clock :: number
		local prev = sq.offsets[#sq.offsets]
		if sq.lastAt and prev then
			local dt = clock - (prev.at - prev.off)
			if dt > 1e-3 then
				local sx, sy, sz = shot.x :: number, shot.y :: number, shot.z :: number
				v = math.max(v, dist(sx, sy, sz, sq.lastX, sq.lastY, sq.lastZ) / dt)
			end
		end
		table.insert(sq.paces, v)
		while #sq.paces > C.PACE_PAIRS do
			table.remove(sq.paces, 1)
		end
		table.insert(sq.offsets, { at = now, off = now - clock, ping = pingOf(self, id) })
		while #sq.offsets > 1 and now - sq.offsets[1].at > C.SPREAD_WINDOW do
			table.remove(sq.offsets, 1)
		end
	end

	-- arrivalSpread(sq): the spread of the recent packets' arrival offsets (the link's jitter as these packets met it),
	-- never above C.POUNCE_SPREAD_MAX
	local function arrivalSpread(sq: Squirrel): number
		local lo, hi = math.huge, -math.huge
		for _, o in sq.offsets do
			lo, hi = math.min(lo, o.off), math.max(hi, o.off)
		end
		return if hi >= lo then math.min(hi - lo, C.POUNCE_SPREAD_MAX) else 0
	end

	-- spreadOf(self, id, sq): the arrivals' spread (the link's jitter as the packets met it), never above the round trip
	-- the engine measures (when it does: the spread is the client's clocks against the server's arrivals, which a client
	-- can widen by running its clock unevenly; the round trip is the server's own)
	local function spreadOf(self: Movement, id: any, sq: Squirrel): number
		local spread = arrivalSpread(sq)
		local ping = pingOf(self, id)
		return if ping > 0 then math.min(spread, ping) else spread
	end

	-- burstAround(h, t, slack, now) -> seconds: the longest gap between two accepted packets' arrivals (the history's
	-- times) that comes within `slack` of server time t, or, when none came after it, the silence since the last one
	-- (0: the packets came steadily round t)
	local function burstAround(h: PoseHistory.History, t: number, slack: number, now: number): number
		local cap, ts = h.cap, h.ts
		local i = h.head
		local newer = ts[i]
		local best = if newer <= t + slack then now - newer else 0
		for _ = 2, h.count do
			local j = if i == 1 then cap else i - 1
			local older = ts[j]
			if newer < t - slack then
				break
			end
			if older <= t + slack then
				best = math.max(best, newer - older)
			end
			newer, i = older, j
		end
		return best
	end

	-- offsetFloor(sq, now): the lowest arrival offset (server time - client clock) of the recent packets: the client clock
	-- to server time with the link's latency and none of a packet's jitter (0 before any)
	local function offsetFloor(sq: Squirrel, _now: number): number
		local lo = math.huge
		for _, o in sq.offsets do
			lo = math.min(lo, o.off)
		end
		return if lo < math.huge then lo else 0
	end

	-- paceOf(sq) -> v, lead, ping: the recent packets' pace (studs/s), how far the root may lead or trail them in time
	-- (the spread of their arrivals, or half the link's round trip: a latency that drops lets the root's updates overtake
	-- packets in flight; C.SPREAD_MAX at most) and the link's round trip
	local function paceOf(sq: Squirrel): (number, number, number)
		local v = 0
		for _, p in sq.paces do
			v = math.max(v, p)
		end
		local lo, hi, ping = math.huge, -math.huge, 0
		for _, o in sq.offsets do
			lo, hi, ping = math.min(lo, o.off), math.max(hi, o.off), math.max(ping, o.ping)
		end
		return v, math.min(math.max(if hi >= lo then hi - lo else 0, ping / 2), C.SPREAD_MAX), ping
	end

	-- reachIn(v, window, fast): how far a body at pace v goes in `window` seconds, gaining speed as a fall or a sprint's
	-- start does (C.DRIFT_ACCEL), never faster than the fastest
	local function reachIn(v: number, window: number, fast: number): number
		return math.min(v * window + 0.5 * C.DRIFT_ACCEL * window * window, fast * window)
	end

	-- driftBounds(sq, now, fast) -> tight, loose: how far the root may be from the last packet by the packets' own pace
	-- (tight), and for a moment, a leap's start not yet in a packet (loose: C.DRIFT_DV more); never more than the fastest
	-- allows. The time the root may be apart from the packets: the last packet's age, the lead (paceOf) and
	-- C.DRIFT_FRESH_LAG
	local function driftBounds(sq: Squirrel, now: number, fast: number): (number, number)
		local v, lead = paceOf(sq)
		local age = now - (sq.lastAt :: number)
		local window = age + lead + C.DRIFT_FRESH_LAG
		local most = C.DRIFT_BASE + fast * (age + C.DRIFT_LAG)
		local tight = C.DRIFT_BASE + reachIn(v, window, fast)
		local loose = C.DRIFT_BASE + reachIn(v + C.DRIFT_DV, window, fast)
		return math.min(tight, most), math.min(loose, most)
	end

	-- the first packet passed the gate: the body is its driver's
	-- (the only hand-back of a pinned body; pinned until the engine says it did: not while the body rides, when a later
	-- packet asks again)
	local function unpin(self: Movement, id: any, sq: Squirrel, now: number)
		if not sq.pinned then
			return
		end
		local engine = self.deps.engine
		if engine and engine.pin and engine.pin(id, false) == false then
			self.log:every(`unpin:{id}`, 5, "warn", `{id}: past the gate while it rides; kept until it is off`)
			return
		end
		sq.pinned = false
		local at = sq.pinAt
		sq.pinAt = nil
		if at then
			-- (the root stays where it was pinned until the driver's own updates come, a round trip on)
			sq.prior = { x = at.x, y = at.y, z = at.z, at = now }
			sq.priorUntil = math.max(sq.priorUntil, now + ignoredFor(self, id))
			sq.rootPut = { x = at.x, y = at.y, z = at.z, at = now }
		end
	end

	-- motorOf(actorId): the held squirrel's motor state as its last accepted packet gave it (nil before one: the place the
	-- drift test holds the root to; the round-3 review: the last CLEAN one froze where a run of packets each with a
	-- violation too small to flag left it), the server time that packet came in, the server time of the last pounce
	-- launch a clean packet showed (nil before one), and the server time of the last clean packet. Combat/CombatService
	-- ties a bite to that launch (the motor's own, validated pounce, when the click said) and judges bites and blows where
	-- the packets have the rodent while they are fresh.
	function m.motorOf(self: Movement, actorId: any): ({ [string]: number | boolean }?, number?, number?, number?)
		local sq = self.squirrels[actorId]
		if sq == nil then
			return nil, nil, nil, nil
		end
		-- (log-only, Flags "moveValidatorEnforce" off: nothing is judged against the body, so the newest packet counts
		-- as its clean one: a bite must not wait on a verdict nobody enforces)
		return sq.shot, sq.lastAt, sq.pounceAt, if enforcing() then sq.cleanAt else sq.lastAt
	end

	-- paceOf(actorId): the body's flat pace by its accepted packets (where each put it, at the server time it came in:
	-- the pose history), the fastest Stealth/Pace.stretch; nil before a stretch's worth of them. Read only (the duel's
	-- ear, Combat/CombatService opts.paceOf: a late or bunched packet barely shows, tapping W shows its bursts)
	function m.paceOf(self: Movement, actorId: any): number?
		local h = self.histories[actorId]
		if h == nil or h.count < 2 then
			return nil
		end
		local newest = PoseHistory.newest(h)
		return Pace.stretch(function(t: number): (number, number)
			local x, _, z = PoseHistory.sample(h, t)
			return x, z
		end, newest, newest - PoseHistory.span(h))
	end

	-- clickAt(actorId, clock, now): the server time of a click the held squirrel's client made at motor clock `clock`
	-- (the duel's tell carries it), on the packets' own mapping (offsetFloor): when it was made, not when the remote
	-- carrying it got through (its own jitter). Never later than it arrived, and never more than C.CLICK_EARLY before (an
	-- older clock is a stale or made-up one). A click that says it came before the launch the server last dated, yet
	-- arrived longer after that launch than the link's jitter (measured before it) and a packet explain, is no tell for
	-- that launch: dated on its arrival (the round-3 review: the motor lunged untold and the click went once the lunge
	-- had reached the person; an honest click resent after a loss is late the same way, and loses that one pounce,
	-- logged). The click and the spread before it are kept for the pounce's date (packet). Nil when the clock is no
	-- number or no packet came yet.
	-- riverLandings(actorId) -> number: how many of the body's accepted packets were its client's own river (or sea)
	-- recovery (Combat/WaterHarmService: the dip the water's hit is for, even when the server never saw it in the water)
	function m.riverLandings(self: Movement, actorId: any): number
		local sq = self.squirrels[actorId]
		return if sq then sq.landings else 0
	end

	function m.clickAt(self: Movement, actorId: any, clock: any, now: number): number?
		local sq = self.squirrels[actorId]
		if sq == nil or sq.lastAt == nil or #sq.offsets == 0 then
			return nil
		end
		if type(clock) ~= "number" or not (math.abs(clock) < SquirrelWire.MAX_MAGNITUDE) then
			return nil
		end
		local spread = spreadOf(self, actorId, sq)
		sq.click = { at = now, clock = clock, spread = spread }
		local said = clock + offsetFloor(sq, now)
		local at = math.clamp(said, now - C.CLICK_EARLY, now)
		local launch = sq.pounceAt
		if launch and said < launch and now - launch > spread + C.POUNCE_GAP then
			self.log:every(
				`clicklate:{actorId}`,
				5,
				"warn",
				`{actorId}: a click arrived {now - launch} s after the launch it says it came before; dated on arrival`
			)
			return now
		end
		return at
	end

	-- clickNew(actorId, seq): is click number `seq` (1 to 255, round: Movement/SquirrelWire's clickSeq) newer than the
	-- last one taken? Takes it if so. A click rides in the Duel remote and, as a copy, in every motor packet for
	-- SquirrelWire.CLICK_COPY seconds (the round-4 review: a remote resent after a loss came too late to tie its pounce):
	-- whichever arrives first is the click, through the same gate, dating and once-per-click count; an older or the
	-- same number is a copy already taken (or one overtaken by a newer click). A remote with no number (nil) is always
	-- new.
	function m.clickNew(self: Movement, actorId: any, seq: any): boolean
		if seq == nil then
			return true
		end
		if type(seq) ~= "number" or seq < 1 or seq > 255 or seq ~= math.floor(seq) then
			return false
		end
		local sq = squirrel(self, actorId)
		local last = sq.clickSeq
		if last ~= nil then
			local d = (seq - last) % 256
			if d < 1 or d >= 128 then
				return false
			end
		end
		sq.clickSeq = seq
		return true
	end

	-- safeTarget(actorId) -> (x, y, z)?: where a Reset puts the body (feet), from where the server holds it (the last
	-- accepted packet, else the gate or the place it keeps a pinned body; never the root the client moves): the quay of
	-- the river it is in (Recovery.riverFall), else the newest place a clean grounded packet stood on a floor at least 4
	-- st across from there (Recovery.unstick), else the newest such place, else that place itself; the feet on the
	-- floor, no lift over it. nil: the server holds no place of the body
	-- (validator round 8: with no safe sample, the held place itself only when a floor is under it; else the first
	-- floor below it, the server's own ray: a body taken on a wire and never stood on a floor is not left stuck there)
	function m.safeTarget(self: Movement, actorId: any): (number?, number?, number?)
		local sq = self.squirrels[actorId]
		if sq == nil then
			return nil, nil, nil
		end
		local px, py, pz = self:heldPlace(actorId)
		if not (px and py and pz) then
			return nil, nil, nil
		end
		-- (safe mode: a failure in the rays or the history leaves the held place itself)
		local tx: number, ty: number, tz: number = px, py, pz
		guarded(self, "reset", actorId, function()
			local qx, qy, qz = Recovery.waterFall(px, py, pz)
			if qx and qy and qz then
				tx, ty, tz = qx, qy, qz
				return
			end
			local s = Recovery.unstick(sq.safe, px, py, pz) or Recovery.safePos(sq.safe)
			if s then
				tx, ty, tz = s.x, s.y, s.z
				return
			end
			local validator = self.deps.validator
			local world = if validator then validator.world else nil
			if world and world.floorNear and not world.floorNear(px, py, pz) and world.floorUnder then
				local fy = world.floorUnder(px, py, pz, C.FLOOR_SEARCH)
				if fy then
					ty = fy
				end
			end
		end)
		return tx, ty, tz
	end

	-- heldPlace(actorId, current?) -> (x, y, z)? (feet): THE place the server holds for a player-held squirrel-family body,
	-- the one accessor every server system reads to decide anything about it (invariant D, validator round 8: where to
	-- move it, release it, knock it, seat it, judge it, count it in an area). Invariant E (round 9): the last CLEAN packet
	-- held this epoch (sq.good, the snap target: never a packet with any doubt, nor one only a doubtful packet leads to),
	-- else the gate (where the server put the body: a snap, a teleport, a hand-off), else where it keeps a pinned body,
	-- else the gate this epoch's first packet passed. Never the root its client writes (the watch alone reads that, to
	-- judge it), never a doubtful packet. `current` (the strict mode, for a pick-up or a deposit: Foraging, the hollows):
	-- only while that clean packet is also the newest accepted one (no doubt since, no packet yet: nil). nil: no place
	-- held (not a body the validator watches)
	function m.heldPlace(self: Movement, actorId: any, current: boolean?): (number?, number?, number?)
		local sq = self.squirrels[actorId]
		if sq == nil then
			return nil, nil, nil
		end
		if not enforcing() then
			-- safe mode (log-only): nothing is snapped or pinned, so the body is where its client has it: the newest
			-- word there is, whatever the validator made of it (a stale "last clean" place would leave bites, nuts and
			-- hollows behind the body). The root the server sees once it is newer than the last packet (or the
			-- server's last move) by C.SAFE_SILENT (the packets stopped or never came: the place a body had before the
			-- live validator), else the newest packet. With neither: where the server put the body (strict mode: nil,
			-- no pick-up before the body's first word)
			local g = sq.gate or sq.pinAt or sq.base
			local heldAt = sq.lastAt or (if g then g.at else nil) or -math.huge
			if sq.rootX and not sq.suspended and sq.rootAt - heldAt > C.SAFE_SILENT then
				return sq.rootX, sq.rootY, sq.rootZ
			end
			if sq.placed and sq.lastAt then
				return sq.lastX, sq.lastY, sq.lastZ
			end
			if current then
				return nil, nil, nil
			end
			if g then
				return g.x, g.y, g.z
			end
			if sq.placed then
				return sq.lastX, sq.lastY, sq.lastZ
			end
			return nil, nil, nil
		end
		local good = sq.good
		if current then
			if good == nil or sq.doubtAt ~= nil or sq.cleanAt == nil or sq.cleanAt ~= sq.lastAt then
				return nil, nil, nil
			end
			return good.x :: number, good.y :: number, good.z :: number
		end
		if good then
			return good.x :: number, good.y :: number, good.z :: number
		end
		local g = sq.gate or sq.pinAt or sq.base
		if g then
			return g.x, g.y, g.z
		end
		return nil, nil, nil
	end

	-- meterOf(actorId, now) -> (stamina, winded): the sprint meter a new driver's motor starts from (Possession's grant:
	-- the validator's own, as the body's last driver left it, refilled since; MoveValidator.meterOf)
	function m.meterOf(self: Movement, actorId: any, now: number): (number, boolean)
		local validator = self.deps.validator
		if validator == nil then
			return 1, false
		end
		local stamina, winded = 1, false
		guarded(self, "meter", actorId, function()
			stamina, winded = validator:meterOf(actorId, now)
		end)
		return stamina, winded
	end

	-- railReach(x0, y0, z0, x1, y1, z1) -> boolean: could a body standing at the first place get onto a rail at the second
	-- (no wall, floor, roof or ceiling between: ValidatorWorld.railReach; true with no rays). A release's re-seat
	-- (Brains/Squirrel.reseat, through AI/TownAI.setReach)
	function m.railReach(
		self: Movement,
		x0: number,
		y0: number,
		z0: number,
		x1: number,
		y1: number,
		z1: number
	): boolean
		local validator = self.deps.validator
		local f = if validator then validator.world.railReach else nil
		if f == nil then
			return true
		end
		local reach = true -- (safe mode: a failure in the rays is "within reach")
		guarded(self, "reach", "release", function()
			reach = f(x0, y0, z0, x1, y1, z1)
		end)
		return reach
	end

	function m.epochOf(self: Movement, actorId: any): number
		return squirrel(self, actorId).epoch
	end

	-- isPinned(actorId): the server keeps the body until its driver's first packet passes the gate (nothing else may
	-- hand it back: Movement/BodyPin)
	function m.isPinned(self: Movement, actorId: any): boolean
		local sq = self.squirrels[actorId]
		return sq ~= nil and sq.pinned
	end

	-- silent(actorId, now): safe mode only: no packet of this held squirrel has been taken for C.SAFE_SILENT (none yet,
	-- or they stopped coming). The duel then believes its click alone and judges the body where its root is, as before
	-- the live validator (Boot/Game: Combat/CombatService's motorOf). Never true while enforcing
	function m.silent(self: Movement, actorId: any, now: number): boolean
		if enforcing() then
			return false
		end
		local sq = self.squirrels[actorId]
		return sq == nil or sq.lastAt == nil or now - (sq.lastAt :: number) > C.SAFE_SILENT
	end

	function m.teleported(self: Movement, actorId: any, x: number, y: number, z: number, why: string, now: number)
		local sq = squirrel(self, actorId)
		rebase(self, actorId, sq, { x = x, y = y, z = z, at = now })
		self._stats.teleports += 1
		local engine = self.deps.engine
		if engine then
			engine.correct(actorId, { epoch = sq.epoch, x = x, y = y, z = z, why = why, snap = false })
		end
	end

	function m.suspend(self: Movement, actorId: any, on: boolean)
		local sq = squirrel(self, actorId)
		if sq.suspended == on then
			return
		end
		sq.suspended = on
		if on then
			sq.gate = nil
			sq.lastAt = nil
			local validator = self.deps.validator
			if validator then
				guarded(self, "ride", actorId, function()
					validator:reset(actorId, nil)
				end)
			end
		end
	end

	function m.watch(self: Movement, actorId: any, x: number, y: number, z: number, now: number)
		local sq = self.squirrels[actorId]
		if sq == nil or sq.suspended or not finite3(x, y, z) then
			return
		end
		if not enforcing() then
			-- safe mode: nothing is judged and nothing moved; the root is remembered (heldPlace, once the packets stop)
			local g = sq.gate
			if g and g.at == 0 then
				g.at = now
			end
			sq.rootX, sq.rootY, sq.rootZ, sq.rootAt = x, y, z, now
			return
		end
		if sq.heldUntil then
			if now < sq.heldUntil then
				return
			end
			-- given back: where it was held, under a new epoch (and the root judged from there at once)
			local h = sq.held :: Gate
			sq.heldUntil, sq.held = nil, nil
			self:teleported(actorId, h.x, h.y, h.z, "held", now)
		end
		local gate = sq.gate
		if gate and gate.at == 0 then
			gate.at = now
		end
		if sq.pinned then
			-- the server's own body (engine.pin): nothing its driver does moves it, nothing to judge. Should it move off
			-- where it is kept all the same (a path that let it go), it is taken again and put back
			local at = sq.pinAt
			if at == nil then
				sq.pinAt = { x = x, y = y, z = z, at = now }
			elseif dist(x, y, z, at.x, at.y, at.z) > C.GATE_SLACK then
				self.log:every(
					`pinmoved:{actorId}`,
					5,
					"warn",
					`{actorId} moved while the server keeps it; taken again`
				)
				local engine = self.deps.engine
				if engine and engine.pin then
					engine.pin(actorId, true)
				end
				snap(self, actorId, "pin", now, { x = at.x, y = at.y, z = at.z, at = now })
				return
			end
			if sq.pinnedAt == 0 then
				sq.pinnedAt = now
			elseif now - sq.pinnedAt > C.PIN_LOG then
				self.log:every(`pin:{actorId}`, 30, "warn", `{actorId}: no packet past the gate in {C.PIN_LOG} s; kept`)
			end
			return
		end
		local fast = fastest(self, actorId)
		-- drift: the root against the last packet of this epoch (by the packets' own pace: driftBounds); before the
		-- epoch's first packet, against the gate (where the server put the body: from there at the pace it had, and a
		-- leap's start, since the move); for a while after a move, the place before it (the root's own updates sent
		-- before the client took the move may still come: the last packet's place, or the root's, within what the pace
		-- covers in a round trip). Not before a hand-off's first packet: the body is the server's until its driver starts
		local ok = true
		local refX, refY, refZ, refAt
		local v, lead, ping = paceOf(sq)
		local moved = sq.rootX == nil or dist(x, y, z, sq.rootX :: number, sq.rootY, sq.rootZ) > 0.05
		if sq.lastAt then
			refX, refY, refZ, refAt = sq.lastX, sq.lastY, sq.lastZ, sq.lastAt :: number
			local tight, loose = driftBounds(sq, now, fast)
			local d = dist(x, y, z, refX, refY, refZ)
			-- a root that has not moved since its last update (held up behind the packets, which came on): judged
			-- against where the packets were when it last moved, at most C.ROOT_STALE_MAX ago, and only when the packets
			-- show a burst around that moment (an honest burst loses both streams; a client that freezes its root alone
			-- does not: burstAround)
			local h = self.histories[actorId]
			local movedAt = if moved then now else sq.rootMovedAt
			local held = 0
			if d > tight and h and h.count > 0 and now - movedAt > 0 and now - movedAt <= C.ROOT_STALE_MAX then
				local slack = SquirrelWire.SEND_EVERY + spreadOf(self, actorId, sq)
				local gap = burstAround(h, movedAt, slack, now)
				held = if gap >= C.ROOT_BURST then math.min(C.ROOT_STALE_MAX, gap + slack + C.ROOT_CATCHUP) else 0
			end
			if held > 0 and now - movedAt <= held then
				local ox, oy, oz = PoseHistory.sample(h, movedAt)
				if dist(x, y, z, ox, oy, oz) <= C.DRIFT_BASE + reachIn(v, lead + C.DRIFT_FRESH_LAG, fast) then
					d = 0
				end
			end
			if d > loose then
				-- (the client's own river recovery: the root on the quay a moment before the packet saying so. The rule the
				-- validator holds the packet to (Recovery.riverEntry): the quay spot of a fall into the water the body could
				-- have made from the last accepted packet, never right after a landing; the root may have walked on from
				-- the spot for C.DRIFT_FRESH_LAG)
				local shot = sq.shot
				local rid = if shot then shot.routeId else nil
				ok = shot ~= nil
					and not sq.lastRiver
					and Recovery.riverEntry(
							{
								x = refX,
								y = refY,
								z = refZ,
								vy = if type(shot.vy) == "number" then shot.vy else 0,
								onRail = type(rid) == "number" and rid >= 0,
							},
							x,
							y,
							z,
							math.min(now - refAt + C.DRIFT_LAG, SquirrelMotor.envelopeParams.maxDt),
							fast,
							SquirrelMotor.params.gravity,
							SquirrelMotor.envelopeParams.posSlack + fast * C.DRIFT_FRESH_LAG,
							C.RIVER_ROOT_RISE
						)
						~= nil
			elseif d > tight then
				-- (a leap's start the packets do not show yet: for a moment only)
				sq.overSince = sq.overSince or now
				ok = now - (sq.overSince :: number) <= C.DRIFT_PERSIST
			else
				sq.overSince = nil
			end
		elseif gate and sq.possessedAt ~= 0 then
			refX, refY, refZ, refAt = gate.x, gate.y, gate.z, gate.at
			local since = math.max(0, now - gate.at)
			ok = dist(x, y, z, refX, refY, refZ) <= C.DRIFT_BASE + reachIn(v + C.DRIFT_DV, since, fast)
		end
		local prior = sq.prior
		if not ok and prior and now <= sq.priorUntil then
			-- (never further than a gate's reach: the ping is capped, and so is what it covers)
			local window = ping + lead + C.DRIFT_FRESH_LAG
			local reach = math.min(C.DRIFT_BASE + reachIn(v, window, fast), C.GATE_SLACK + fast * C.GATE_MOVE)
			ok = dist(x, y, z, prior.x, prior.y, prior.z) <= reach
		end
		local why: string? = if ok then nil else "drift"
		if why == nil and refX and now - refAt > C.SILENT and dist(x, y, z, refX, refY, refZ) > C.SILENT_MOVE then
			why = "silent"
		end
		if why == nil then
			-- (its ways round a corner within the actor's ray budget: MoveValidator.budgeted)
			local validator = self.deps.validator
			why = if validator
				then validator:budgeted(actorId, now, function(): any
					return self:_rootPath(actorId, sq, x, y, z, now)
				end)
				else self:_rootPath(actorId, sq, x, y, z, now)
		end
		-- a doubt no packet came to clear (invariant E; validator round 10, the round-9 review's LOW-MEDIUM: judged only
		-- when a packet arrived, so a client that sent one doubtful packet and then nothing, or only under a stale epoch,
		-- kept it for good): back to the held place once it has stood C.DOUBT_SNAP and no packet came for C.DOUBT_QUIET
		-- (a wall the root crossed in the old grace window: not counted toward a hold, as a packet's is; validator round 9)
		local noHold: boolean? = if why == "wall"
			then sq.possessedAt ~= nil and sq.possessedAt ~= 0 and now - (sq.possessedAt :: number) < C.STREAM_GRACE
			else nil
		local doubtAt = sq.doubtAt
		if
			why == nil
			and doubtAt ~= nil
			and not sq.chain -- (a doubt the chain reaches: the place it stands for is reached from the held place)
			and now - doubtAt > C.DOUBT_SNAP
			and now - (sq.lastAt or doubtAt) > C.DOUBT_QUIET
		then
			why = "unreached"
			noHold = sq.possessedAt ~= nil and now - (sq.possessedAt :: number) < C.STREAM_GRACE
			self.log:every(
				`unreached:{actorId}`,
				5,
				"warn",
				`{actorId}: a doubt standing {now - doubtAt} s and no packet for {now - (sq.lastAt or doubtAt)} s; snapped back`
			)
		end
		if moved then
			sq.rootMovedAt = now
		end
		sq.rootX, sq.rootY, sq.rootZ, sq.rootAt = x, y, z, now
		if why then
			snap(self, actorId, why, now, nil, noHold)
		end
	end

	-- _explained(sq, c, rail?) -> boolean: the root's crossing of a wall by a rail, ending at c, is where a packet on a
	-- rail has the body drawn (its feet on a big trunk's bark, a downspout on a wall): the packet's own drawn pose
	-- (Motion.visualPose) within a chord of c and no wall between them (over the higher end by a leap's rise), the packet
	-- within C.RAIL_RECENT of the crossing. Or the root ran along that packet's route itself (validator round 11, the
	-- round-10 review's LOW-MEDIUM: an honest root on the fallen log's run sampled inside the invisible threshold disc the
	-- run passes through was snapped "wall" on a lossy link, every drawn pose's line to it ending inside the disc): the
	-- line's start, middle and end within C.ROUTE_ON of the route's centreline. `rail`: that packet only; else the newest
	-- C.RAILS_TRIED kept (sq.rails)
	function m._explained(self: Movement, sq: Squirrel, c: Crossing, rail: any?): boolean
		local validator = self.deps.validator
		local world = if validator then validator.world else nil
		if world == nil or world.crosses == nil then
			return true
		end
		local function one(r: { at: number, shot: { [string]: number | boolean } }): boolean
			if math.abs(r.at - c.at) > C.RAIL_RECENT then
				return false
			end
			local shot = r.shot
			local route = world.registry:get(shot.routeId :: number)
			if route == nil then
				return false
			end
			local fx, fy, fz = c.fx, c.fy, c.fz
			if fx and fy and fz then
				local index = world.index
				local near = C.ROUTE_ON + (route.length or 0) / math.max(1, (route.sampleCount or 2) - 1) / 2
				local function on(x: number, y: number, z: number): boolean
					return index:nearestOnRoute(route.id, x, y, z, near) ~= nil
				end
				if on(c.x, c.y, c.z) and on(fx, fy, fz) and on((fx + c.x) / 2, (fy + c.y) / 2, (fz + c.z) / 2) then
					return true
				end
			end
			local vis = Motion.visualPose(
				world,
				route,
				shot.railT :: number,
				Curve.vec3(shot.x :: number, shot.y :: number, shot.z :: number),
				shot.trunkNormalX :: number,
				shot.trunkNormalZ :: number
			)
			if
				math.sqrt((vis.x - c.x) ^ 2 + (vis.z - c.z) ^ 2) > ValidatorWorld.C.MAX_CHORD
				or math.abs(vis.y - c.y) > C.RAIL_NEAR
			then
				return false
			end
			return not world.crosses(
				vis.x,
				vis.z,
				c.x,
				c.z,
				math.min(vis.y, c.y),
				math.max(vis.y, c.y),
				MoveValidator.leapRise(),
				c.y
			)
		end
		if rail then
			return one(rail)
		end
		local rails = sq.rails
		for i = #rails, math.max(1, #rails - C.RAILS_TRIED + 1), -1 do
			if one(rails[i]) then
				return true
			end
		end
		return false
	end

	-- _reached(actorId, sq, snapshot) -> boolean: the held place (invariant E) reaches this packet with no wall (or a way
	-- round a corner) and no slab between (MoveValidator.reachable); no held place: nothing to reach from (true)
	function m._reached(self: Movement, actorId: any, sq: Squirrel, snapshot: { [string]: number | boolean }): boolean
		local validator = self.deps.validator
		if validator == nil then
			return true
		end
		local from: any
		local good = sq.good
		if good then
			from = SquirrelMotor.deserialize(good)
		else
			local g = sq.gate or sq.pinAt or sq.base
			if g == nil then
				return true
			end
			from = { x = g.x, y = g.y, z = g.z }
		end
		-- (no way round longer than the fastest pace covers since the held place, and a gate's slack)
		local since = math.max(0, (sq.lastAt or 0) - (sq.cleanAt or sq.lastAt or 0))
		local path = C.GATE_SLACK + fastest(self, actorId) * (since + C.REACH_EVERY)
		local next = SquirrelMotor.deserialize(snapshot)
		return validator:budgeted(actorId, sq.lastAt or 0, function(): any
			return validator:reachable(from, next, path)
		end)
	end

	-- _rootPath(actorId, sq, x, y, z, now) -> why?: the root's own path between two samples: no wall (once the epoch has
	-- settled), and high in the air with no packet fresh only on a fall
	function m._rootPath(
		self: Movement,
		actorId: any,
		sq: Squirrel,
		x: number,
		y: number,
		z: number,
		now: number
	): string?
		local validator = self.deps.validator
		local world = if validator then validator.world else nil
		if world == nil then
			return nil
		end
		local reach = C.RAIL_NEAR
		local index = world.index
		-- (the root itself near a rail: a packet on a rail with the root far from any is still judged)
		local onRail = index and index:nearest(x, y, z, reach) ~= nil
		local apex = MoveValidator.apexAllowance()
		-- (the stream grace, validator round 9: only further than C.STREAMED from where the body was handed over)
		local handoff = sq.handoff
		local fresh = sq.possessedAt ~= nil
			and sq.possessedAt ~= 0
			and now - (sq.possessedAt :: number) < C.STREAM_GRACE
			and handoff ~= nil
			and dist(x, y, z, handoff.x, handoff.y, handoff.z) > C.STREAMED
		-- (a wall the root passed by a rail that no packet on a rail has explained within C.RAIL_RECENT of it: a wall)
		local crossings = sq.crossings
		for _, c in crossings do
			if now - c.at > C.RAIL_RECENT then
				table.clear(crossings)
				return "wall"
			end
		end
		-- walls: the line from where the root was last judged clear (rootWall) to this sample, once it is a chord, or from
		-- where the server last put the body (rootPut: a sample clear of it is the client's own update after the move;
		-- one clear of rootWall only, its update sent before it knew). Validator round 10 (the round-9 review's LOW-
		-- MEDIUM): a root moved less than a chord a sample was judged by no line, nor the first sample after a snap, so a
		-- root crept through a wall and sat inside while clean packets stood outside. A root by a rail (the feet drawn on a
		-- big trunk's bark, a downspout on a house's wall) may pass a wall's collider where a packet on a rail has the body
		-- drawn: every crossing by a rail is kept until a packet on a rail within C.RAIL_RECENT of it (before or after: the
		-- root may lead the packets) explains it (_explained). (The round-3 review: any packet on a rail used to turn the
		-- test off for a second, and a root walked through a wall in that second was never recorded)
		local here: Gate = { x = x, y = y, z = z, at = now }
		local anchor, put = sq.rootWall, sq.rootPut
		if fresh or (anchor == nil and put == nil) then
			sq.rootWall, sq.rootPut = here, nil
		else
			-- line(p) -> crossed, explained: the root's centre line from p through a wall (where the body's centre went:
			-- ValidatorWorld crossesCenter, chord by chord; an honest centre never goes through a wall, the client's narrow
			-- probe keeps it 0.35 off one), over the higher end by what a leap rises in the time since; `explained`: a way
			-- round a corner no longer than the fastest pace covers since p is clear (ValidatorWorld.around), or the line
			-- is too long to tell and the first in C.WALL_GAP_WINDOW
			local function line(p: Gate): (boolean, boolean)
				local d = math.sqrt((x - p.x) ^ 2 + (z - p.z) ^ 2)
				if d < ValidatorWorld.C.MIN_CHORD then
					return false, false
				end
				local y0, y1 = math.min(p.y, y), math.max(p.y, y)
				local rise =
					math.min(MoveValidator.leapUpAllowance() * math.max(now - p.at, 1 / 60), MoveValidator.leapRise())
				local center = world.crossesCenter
				if center == nil or not center(p.x, p.z, x, z, y0, y1, rise, y) then
					return false, false
				end
				local round = world.around
				local far = d > (world.aroundMax or 0)
				if round ~= nil and not far then
					local path = fastest(self, actorId) * math.max(0, now - p.at) + 2
					return true, round(p.x, p.z, x, z, y0, y1, rise, y, path)
				end
				return true, far and (validator :: any):wallGap(actorId, now) < 2
			end
			local clear = false
			if put then
				clear = not (line(put))
				if clear then
					sq.rootWall, sq.rootPut = here, nil
				end
			end
			if not clear then
				local crossed, explained = true, false
				if anchor then
					crossed, explained = line(anchor)
				end
				if anchor and math.sqrt((x - anchor.x) ^ 2 + (z - anchor.z) ^ 2) < ValidatorWorld.C.MIN_CHORD then
					-- (less than a chord from where it was last judged: no line yet, the anchor stays: a creep's)
					sq.rootWall = anchor
				elseif not crossed or explained then
					sq.rootWall = here
				else
					local from: Gate = anchor or here
					local byRail = onRail or (index and index:nearest(from.x, from.y, from.z, reach) ~= nil)
					if not byRail then
						return "wall"
					end
					local c: Crossing = { at = now, x = x, y = y, z = z, fx = from.x, fy = from.y, fz = from.z }
					if not self:_explained(sq, c, nil) then
						if #crossings >= C.CROSSINGS_MAX then
							return "wall"
						end
						table.insert(crossings, c)
					end
					sq.rootWall = here
				end
			end
		end
		-- the air, while no packet is fresh: a root higher above any floor than a leap may only fall
		local stale = sq.lastAt == nil or now - (sq.lastAt :: number) > C.DRIFT_FRESH
		local landable = world.landable
		if not stale or onRail or landable == nil or MoveValidator.nearTrampoline(world, x, z, 10) then
			sq.highSince = nil
			return nil
		end
		if landable(x, y, z, apex) then
			sq.highSince = nil
			return nil
		end
		if sq.highSince == nil then
			sq.highSince, sq.highY, sq.highFrom = now, y, now
			return nil
		end
		-- (from highY at highFrom: a leap's rise at most, and gravity's fall once C.HIGH_LAG after highSince has passed)
		local tau = now - sq.highFrom
		local fall = math.max(0, now - math.max((sq.highSince :: number) + C.HIGH_LAG, sq.highFrom))
		local ceiling = sq.highY
			+ 2
			+ MoveValidator.leapUpAllowance() * tau
			- 0.5 * MoveValidator.gravity() * fall * fall
		if y > ceiling then
			return "fly"
		end
		return nil
	end

	-- judge(self, actorId, sq, packet, now) -> verdict?: safe mode: the validator's word on a packet already taken, for
	-- the numbers only. Inside pcall: an error anywhere in MoveValidator, ValidatorWorld or the envelope is caught
	-- (fault), the validator starts afresh from the next packet, and this one stands unjudged (nil). A packet that
	-- took longer than C.JUDGE_BUDGET to judge, the second within C.JUDGE_WINDOW, benches this body's judging for
	-- C.JUDGE_BENCH (nil until then)
	local function judge(self: Movement, actorId: any, sq: Squirrel, packet: any, now: number): any
		local st = self._stats
		local validator = self.deps.validator :: any
		local bench = sq.benchUntil
		if bench then
			if now < bench then
				st.unjudged += 1
				return nil
			end
			sq.benchUntil = nil
		end
		local clock = self.deps.clock or os.clock
		local t0 = clock()
		local ok, v = pcall(function(): any
			if validator:last(actorId) == nil and not validator:hasAnchor(actorId) then
				-- (a body taken: the governor judges from where the first packet has it)
				local shot = packet.snapshot
				validator:takeOver(actorId, shot.x, shot.y, shot.z, now)
			end
			return validator:accept(actorId, packet, now)
		end)
		local ms = (clock() - t0) * 1000
		st.judged += 1
		st.judgeMs += ms
		st.judgeMaxMs = math.max(st.judgeMaxMs, ms)
		local good = ok and type(v) == "table" and type(v.violations) == "table"
		if not good then
			fault(self, "packet", actorId, if ok then "the validator gave no verdict" else v)
		end
		if ms > C.JUDGE_BUDGET * 1000 then
			local slowAt = sq.slowAt
			sq.slowAt = now
			if slowAt and now - slowAt <= C.JUDGE_WINDOW then
				sq.benchUntil = now + C.JUDGE_BENCH
				sq.slowAt = nil
				st.benched += 1
				self.log:every(
					`bench:{actorId}`,
					C.FAULT_LOG,
					"warn",
					`{actorId}: judging a packet took {ms} ms, the second in {C.JUDGE_WINDOW} s; not judged for {C.JUDGE_BENCH} s`
				)
			end
		end
		if not good or sq.benchUntil then
			-- (whatever it left half done, or the gap the bench makes: the next packet judged is its new baseline)
			pcall(function()
				validator:reset(actorId, nil)
			end)
		end
		if not good then
			st.unjudged += 1
			return nil
		end
		return v
	end

	-- believe(self, actorId, sq, packet, now) -> verdict: SAFE MODE's packet (see the head of this file). The packet is
	-- the body's place whatever the validator says of it: no gate, no doubt, no snap. Dropped only when its numbers
	-- are not finite, while the body rides, when a newer packet was already taken, or when it was sent before the
	-- client knew of the last move the server made (an old epoch, within ignoredFor of that move). The verdict:
	-- accepted true, the validator's violations and flag for the numbers (unjudged true when it gave none), never
	-- snapped, never a correction
	local function believe(self: Movement, actorId: any, sq: Squirrel, packet: any, now: number): any
		local st = self._stats
		local snapshot = packet.snapshot
		local seq = packet.seq
		if
			not SquirrelWire.sane(snapshot)
			or type(seq) ~= "number"
			or not (math.abs(seq) < SquirrelWire.MAX_MAGNITUDE)
		then
			-- NaN, infinite or out of the world: no place at all (the last good one stands)
			local violations = { { code = "malformed", severity = 1, detail = "a number in the packet is not finite" } }
			count(self, violations)
			st.flagged += 1
			return { ok = false, accepted = false, violations = violations, flagged = true, logOnly = true }
		end
		local gate = sq.gate
		if gate and gate.at == 0 then
			gate.at = now
		end
		local stale = sq.suspended or (sq.seq ~= nil and seq <= (sq.seq :: number))
		if not stale and packet.epoch ~= nil and packet.epoch ~= sq.epoch then
			if gate and now - gate.at <= ignoredFor(self, actorId) then
				stale = true -- (sent before the client knew of the move the server made)
			else
				-- (long after it, or no move at all: the word was lost, or the client never had this epoch. Believed:
				-- dropping it for good would leave the body where the server last put it for every system)
				st.believed += 1
				self.log:every(
					`epoch:{actorId}`,
					30,
					"warn",
					`{actorId}: packets under epoch {tostring(packet.epoch)}, the server's is {sq.epoch}; taken all the same (safe mode)`
				)
			end
		end
		if stale then
			st.stale += 1
			return { ok = true, accepted = false, violations = {}, flagged = false, stale = true, logOnly = true }
		end
		sq.seq = seq
		if sq.possessedAt == 0 then
			sq.possessedAt = now
		end
		local px, py, pz = snapshot.x :: number, snapshot.y :: number, snapshot.z :: number
		-- (the link's spread and latency floor as the packets before this one showed them)
		local spread0 = spreadOf(self, actorId, sq)
		local floor0 = if #sq.offsets > 0 then offsetFloor(sq, now) else math.huge
		local before = sq.shot
		sq.gate, sq.base, sq.doubtAt, sq.chain = nil, nil, nil, nil
		PoseHistory.push(history(self, actorId), now, px, py, pz)
		if type(snapshot.vx) == "number" and type(snapshot.vy) == "number" and type(snapshot.vz) == "number" then
			pace(self, actorId, sq, snapshot, now)
		end
		sq.lastAt, sq.lastX, sq.lastY, sq.lastZ, sq.placed = now, px, py, pz, true
		sq.shot, sq.good, sq.cleanAt = snapshot, snapshot, now
		sq.since = sq.since or now
		st.accepted += 1
		-- a pounce, by the packet's own word: the attack window is fuller than in the packet before (the motor sets it
		-- whole at the launch and runs it down), so it launched that long before this packet's clock; on the server's
		-- clock by the packets' own mapping, never later than this packet arrived (as the enforcing path dates one)
		local window, was = snapshot.attackWindow, if before then before.attackWindow else nil
		local whole = SquirrelMotor.params.pounceWindow
		if
			type(window) == "number"
			and window > 0
			and window <= whole + 1e-3
			and (type(was) ~= "number" or window > was + 1e-3)
		then
			local clock = snapshot.clock :: number
			local launch = clock - (whole - window)
			local off = now - clock
			sq.pounceClock = launch
			sq.pounceAt = math.min(now, launch + math.max(math.min(floor0, off), off - spread0))
		end
		-- a place a Reset may put the body back on: grounded and off the rails, by the packet's own word
		local rid = snapshot.routeId
		local onRail = type(rid) == "number" and rid >= 0
		if snapshot.grounded == true and not onRail then
			Recovery.record(sq.safe, now, px, py, pz, true)
		end
		if onRail then
			sq.railAt = now
		end
		local v = judge(self, actorId, sq, packet, now)
		local out: any = v or { ok = true, violations = {}, flagged = false, unjudged = true }
		out.accepted, out.correction, out.snapped, out.logOnly = true, nil, nil, true
		if v then
			count(self, v.violations)
			sq.lastRiver = v.river == true
			if v.river then
				sq.landings += 1
			end
			if v.flagged then
				st.flagged += 1
				self.log:every(`flag:{actorId}`, 5, "warn", `{actorId} flagged (bucket {tostring(v.bucket)}); log-only`)
			end
		end
		-- (a click's copy riding in the packet, newer than the last click taken: the caller takes it as the Duel remote's)
		local cs = snapshot.clickSeq
		out.click = nil
		if type(cs) == "number" and cs ~= 0 then
			local last = sq.clickSeq
			local d = if last then (cs - last) % 256 else 1
			if d >= 1 and d < 128 then
				out.click = { seq = cs, clock = (snapshot.clock :: number) - ((snapshot.clickAgo :: number?) or 0) }
			end
		end
		return out
	end

	(m :: any)._judge = function(self: Movement, actorId: any, kind: string, packet: any, now: number): any
		self._stats.packets += 1
		local enforce = enforcing()
		local validator = self.deps.validator
		if RAIL_KINDS[kind] and validator and not enforce then
			return believe(self, actorId, squirrel(self, actorId), packet, now)
		end
		if RAIL_KINDS[kind] and validator then
			local sq = squirrel(self, actorId)
			if sq.suspended or sq.heldUntil ~= nil or (packet.epoch ~= nil and packet.epoch ~= sq.epoch) then
				-- riding, held, or sent before the client knew of the last move the server made
				self._stats.stale += 1
				local gate = sq.gate
				if
					enforce
					and not sq.suspended
					and sq.heldUntil == nil
					and gate
					and gate.at > 0
					and now - (sq.toldAt or gate.at) > ignoredFor(self, actorId)
				then
					-- long after the move it was told of: the client ignores it. Told again under the same epoch (a packet
					-- under it may be on its way: a new one would make that stale too); a run of these holds it
					sq.toldAt = now
					tell(self, actorId, sq, gate, "ignored", now)
				end
				return { ok = true, accepted = false, violations = {}, flagged = false, stale = true }
			end
			local snapshot = packet.snapshot
			if not SquirrelWire.sane(snapshot) or not (math.abs(packet.seq) < SquirrelWire.MAX_MAGNITUDE) then
				-- NaN, infinite or out of the world: never judged, never a baseline, never a snap target
				local violations =
					{ { code = "malformed", severity = 1, detail = "a number in the packet is not finite" } }
				if enforce then
					snap(self, actorId, "malformed", now, nil)
				end
				return { ok = false, accepted = false, violations = violations, flagged = true, snapped = enforce }
			end
			if sq.possessedAt == 0 then
				sq.possessedAt = now
			end
			local px, py, pz = snapshot.x :: number, snapshot.y :: number, snapshot.z :: number
			local gate = sq.gate
			if gate == nil and validator:last(actorId) == nil then
				-- (validator round 6, invariant A: a packet the validator has no baseline for is judged against a place the
				-- server holds, never taken where it says: the root the server last saw, else the last place it accepted)
				gate = anchorOf(sq)
				sq.gate = gate
				if gate == nil then
					self._stats.stale += 1
					self.log:every(
						`anchor:{actorId}`,
						5,
						"warn",
						`{actorId}: a first packet with no place to judge it from`
					)
					return { ok = true, accepted = false, violations = {}, flagged = false, stale = true }
				end
			end
			if gate and validator:last(actorId) == nil then
				if gate.at == 0 then
					gate.at = now
				end
				local span = math.min(math.max(0, now - gate.at), C.GATE_MOVE)
				local reach = C.GATE_SLACK + fastest(self, actorId) * span
				-- every field in bounds and the rail it claims where its x, y, z are, before the gate is cleared and the body
				-- handed back (the round-5 review: a field fault found after both snapped the new body to 0, 0, 0)
				-- (a fault is snapped to the gate below, as a gate failure is)
				local violations: { any } = SquirrelMotor.fieldCheck(snapshot, validator.world)
				local away = dist(px, py, pz, gate.x, gate.y, gate.z) > reach
				if away then
					table.insert(
						violations,
						{ code = "gate", severity = 1, detail = "first packet away from the body" }
					)
				elseif #violations == 0 then
					-- the move from the gate as a whole: no climb, no hanging in the air, no wall
					local from: any = { x = gate.x, y = gate.y, z = gate.z }
					if gate.snapshot then
						from.routeId = SquirrelMotor.deserialize(gate.snapshot).routeId
					end
					-- (a wall too: the client's body was put at the gate, and its first packet comes a tick or two later;
					-- the line is on a rail only with both ends near the route claimed, so a route id buys no way through)
					local next = SquirrelMotor.deserialize(snapshot)
					local falling = fallsFrom(validator, gate, next, fastest(self, actorId))
					local found = validator:budgeted(actorId, now, function(): any
						return (validator:hop(actorId, from, next, span + 0.1, now, true))
					end)
					for _, v in found do
						local code: string = v.code
						local fell = falling and code == "fly" -- (a fall from a gate high in the air: fallsFrom)
						if (v.severity >= 1 or code == "wall") and not fell then
							table.insert(violations, v)
						end
					end
				end
				if #violations > 0 then
					count(self, violations)
					if enforce then
						local codes = {}
						-- (a wall or slab at the gate in the old grace window: not counted toward a hold, validator round 9)
						local crossing = sq.possessedAt ~= nil and now - (sq.possessedAt :: number) < C.STREAM_GRACE
						for _, v in violations do
							table.insert(codes, v.code)
							crossing = crossing and (v.code == "wall" or v.code == "slab")
						end
						snap(self, actorId, "gate:" .. table.concat(codes, "+"), now, gate, crossing)
					end
					return { ok = false, accepted = false, violations = violations, flagged = true }
				end
				sq.gate = nil
				sq.base = gate -- (the held place until a packet is held: invariant E)
				if not validator:hasAnchor(actorId) then
					-- (a body taken: the governor judges from where the server had it, its history from its last driver, if
					-- any, carried there: MoveValidator.takeOver)
					validator:takeOver(actorId, gate.x, gate.y, gate.z, gate.at)
				end
			end
			unpin(self, actorId, sq, now)
			-- (the link's spread and latency floor as the packets before this one showed them)
			local spread0 = spreadOf(self, actorId, sq)
			local floor0 = if #sq.offsets > 0 then offsetFloor(sq, now) else math.huge
			local v = validator:accept(actorId, packet, now)
			count(self, v.violations)
			if v.accepted then
				self._stats.accepted += 1
			end
			-- the stream grace (validator round 9): a flagged packet whose only violations are walls, in the first
			-- C.STREAM_GRACE after the hand-off's first packet, further than C.STREAMED from where the body was handed over
			-- (a house its client may not have streamed in yet); never a slab, never within the streamed radius
			local handoff = sq.handoff
			local inGrace = sq.possessedAt ~= nil and now - (sq.possessedAt :: number) < C.STREAM_GRACE
			local wallOnly = #v.violations > 0
			local crossingOnly = #v.violations > 0
			for _, x in v.violations do
				wallOnly = wallOnly and x.code == "wall"
				crossingOnly = crossingOnly and (x.code == "wall" or x.code == "slab")
			end
			local graced = enforce
				and v.flagged
				and not v.ok
				and wallOnly
				and inGrace
				and handoff ~= nil
				and dist(px, py, pz, handoff.x, handoff.y, handoff.z) > C.STREAMED
			if v.accepted then
				-- (the packet before this one was the held place: invariant E's chain)
				local fromHeld = sq.good ~= nil and sq.doubtAt == nil and sq.cleanAt ~= nil and sq.cleanAt == sq.lastAt
				PoseHistory.push(history(self, actorId), now, px, py, pz)
				-- (its pace by the speeds the validator kept, never one only the client claimed)
				pace(self, actorId, sq, validator:last(actorId) or snapshot, now)
				-- a pounce the server believes: a clean move holding a pounce-shaped launch (MoveValidator's verdict.pounce:
				-- the client clock it launched at, somewhere in the gap since the last packet) from a gap no longer than
				-- C.POUNCE_GAP and the link's spread (a packet lost, or overtaken: one later in the gap would have shown it;
				-- a longer silence hides when the lunge went). Its server time is that clock on the packets' own mapping
				-- (the lowest arrival offset of the last C.SPREAD_WINDOW: the link's latency without this packet's
				-- jitter), never later than it arrived. Combat/CombatService ties the bite to it and the click's own clock
				-- on the same mapping (clickAt), so a click and a lunge held back for a better moment are not one pounce,
				-- and the link's jitter parts neither. The spread is the one measured before the click (a client cannot
				-- widen it while it holds the lunge), and this packet's own arrival offset dates the launch when it is
				-- later than that spread above the floor explains (the round-3 review: a client that slowed its clock
				-- while it held the lunge raised its offsets, and the old low one dated the late lunge back onto the
				-- click; the click to the launch is then as long on the server's clock as on the client's)
				local click = sq.click
				local spread = spread0
				if click and now - click.at <= C.CLICK_HOLD then
					spread = math.min(spread, click.spread)
				end
				if v.ok and not v.resync and v.pounce and (v.pounceGap or math.huge) <= C.POUNCE_GAP + spread then
					local off = now - (snapshot.clock :: number)
					-- (the click and the launch in the order their clocks say, whichever arrived first: a click that says
					-- it came before this launch, yet arrived longer after the launch than the jitter and a packet explain,
					-- is no tell for it, as clickAt judges a click that arrives after its launch was dated; the round-4
					-- review held the lunge's packets back and sent the click ahead of them)
					local launch = v.pounce + math.min(floor0, off)
					local told = not (
						click
						and now - click.at <= C.CLICK_HOLD
						and click.clock <= v.pounce
						and click.at - launch > spread + C.POUNCE_GAP
					)
					if told then
						sq.pounceClock = v.pounce
						sq.pounceAt = math.min(now, v.pounce + math.max(math.min(floor0, off), off - spread))
					else
						self.log:every(
							`clicklate:{actorId}`,
							5,
							"warn",
							`{actorId}: a click arrived {(click :: any).at - launch} s after the launch it came before; untied`
						)
					end
				end
				sq.lastAt, sq.lastX, sq.lastY, sq.lastZ, sq.placed = now, px, py, pz, true
				sq.shot = snapshot
				-- (a click's copy riding in the packet, newer than the last click taken: the caller takes it as it takes
				-- the Duel remote's, clickNew counting it once; its motor clock is the packet's less its age)
				local cs = snapshot.clickSeq
				if type(cs) == "number" and cs ~= 0 then
					local last = sq.clickSeq
					local d = if last then (cs - last) % 256 else 1
					if d >= 1 and d < 128 then
						v.click =
							{ seq = cs, clock = (snapshot.clock :: number) - ((snapshot.clickAgo :: number?) or 0) }
					end
				end
				local rid = snapshot.routeId
				if type(rid) == "number" and rid >= 0 then
					sq.railAt = now
					local rails = sq.rails
					table.insert(rails, { at = now, shot = snapshot })
					while #rails > 0 and now - rails[1].at > C.RAIL_KEEP do
						table.remove(rails, 1)
					end
					-- (a crossing of the root by a rail this packet's own drawn pose explains)
					local crossings = sq.crossings
					for i = #crossings, 1, -1 do
						if self:_explained(sq, crossings[i], rails[#rails]) then
							table.remove(crossings, i)
						end
					end
				end
				if sq.since == nil then
					sq.since = now
					sq.priorUntil = math.max(sq.priorUntil, now + C.SETTLE)
				end
				-- invariant E: the held place (the snap target, the release place, the next gate) advances only on a
				-- clean packet: no violation of any weight, not graced, not after a gap too long to judge move by move;
				-- after a doubtful one, only on a clean packet reachable from the held place (the doubtful packet may have
				-- gone through a wall, and every packet since is judged from it)
				if v.ok and not v.resync and not graced then
					-- (asked at most every C.REACH_EVERY while the doubt stands: its rays bounded)
					local ask = sq.doubtAt ~= nil
						and (sq.reachAt == nil or now - (sq.reachAt :: number) >= C.REACH_EVERY)
					if ask then
						sq.reachAt = now
					end
					if sq.doubtAt == nil or sq.chain or (ask and self:_reached(actorId, sq, snapshot)) then
						sq.good = snapshot
						sq.cleanAt = now
						sq.doubtAt = nil
						sq.chain = nil
						-- a place a Reset may put the body back on: held, grounded, off the rails, a floor under the feet
						-- (the server's own floor ray; validator round 7: the raw root was recorded, so a root held still
						-- in the air was "safe")
						local floorNear = validator.world.floorNear
						if
							snapshot.grounded == true
							and not (type(rid) == "number" and rid >= 0)
							and (floorNear == nil or floorNear(px, py, pz))
						then
							Recovery.record(sq.safe, now, px, py, pz, true)
						end
					end
				elseif sq.doubtAt == nil then
					sq.doubtAt = now
					-- (a gap, or a wall third a way round a corner explains, judged from the held place itself: reached by
					-- that judgement, so the clean packets after it are too; validator round 10, the round-9 review's
					-- honest lag spikes round a house: a burst at a sprint is longer than AROUND_FAR)
					sq.chain = fromHeld and v.cornered == true and not graced
				else
					sq.chain = nil -- (a second doubt: the held place must reach a clean packet itself)
				end
				sq.lastRiver = v.river == true
				if v.river then
					sq.landings += 1
				end
			end
			if v.flagged then
				self._stats.flagged += 1
				if not enforce then
					self.log:every(`flag:{actorId}`, 5, "warn", `{actorId} flagged (bucket {v.bucket}); log-only`)
				end
			end
			v.correction = nil
			if enforce and v.flagged and not v.ok then
				local codes = {}
				for _, x in v.violations do
					table.insert(codes, x.code)
				end
				if graced then
					-- (a house its client may not have streamed in yet: logged, the bucket emptied; never held: E)
					validator:clearFlag(actorId)
					self.log:every(
						`grace:{actorId}`,
						5,
						"warn",
						`{actorId} through a wall {now - (sq.possessedAt :: number)} s after a hand-off, {C.STREAMED} st or more from it; not snapped, not held`
					)
				else
					-- (a wall or slab snap in the old grace window: not counted toward a hold)
					snap(self, actorId, table.concat(codes, "+"), now, nil, inGrace and crossingOnly)
					v.snapped = true
				end
			end
			-- a doubt no clean packet reachable from the held place has cleared: back to the held place (invariant E)
			local doubtAt = sq.doubtAt
			if enforce and not v.snapped and doubtAt ~= nil and now - doubtAt > C.DOUBT_SNAP then
				self.log:every(
					`unreached:{actorId}`,
					5,
					"warn",
					`{actorId}: no clean packet reachable from the held place in {now - doubtAt} s; snapped back`
				)
				snap(self, actorId, "unreached", now, nil, inGrace)
				v.snapped = true
			end
			return v
		end
		-- generic kinds: horizontal speed against the per-kind cap
		local p = packet :: GenericPacket
		if not finite3(p.x, p.y, p.z) or not finite3(p.t, p.seq, 0) then
			return { ok = false, accepted = false, flagged = true }
		end
		local prev = self.last[actorId]
		local over = false
		if prev and p.seq > prev.seq then
			local dt = p.t - prev.t
			if dt > 1e-3 then
				local speed = math.sqrt((p.x - prev.x) ^ 2 + (p.z - prev.z) ^ 2) / dt
				local caps = self.deps.speedCaps or MovementService.DEFAULT_CAPS
				local cap = (caps[kind] or MovementService.DEFAULT_CAPS.human) * (self.deps.tolerance or 1.25)
				if speed > cap then
					over = true
					self._stats.overSpeed += 1
					self.log:every(`speed:{actorId}`, 5, "warn", `{actorId} {kind} at {speed} st/s > {cap}; log-only`)
				end
			end
		end
		if not prev or p.seq > prev.seq then
			self.last[actorId] = p
			PoseHistory.push(history(self, actorId), now, p.x, p.y, p.z)
		end
		return { ok = not over, accepted = true, flagged = over }
	end

	-- packet(actorId, kind, packet, now): a motor packet from a body's driver, judged (_judge). Safe mode (log-only,
	-- Flags "moveValidatorEnforce" off) the validator must never break play: a squirrel's packet goes through believe
	-- (inside _judge), whose own judging is caught; should anything else in here fail, that is caught too, counted and
	-- logged (fault), and the packet's place is still taken as the body's
	function m.packet(self: Movement, actorId: any, kind: string, packet: any, now: number): any
		if enforcing() then
			return (self :: any):_judge(actorId, kind, packet, now)
		end
		local ok, result = pcall((m :: any)._judge, self, actorId, kind, packet, now)
		if ok and type(result) == "table" and result.logOnly then
			return result -- (believe's own verdict: the place already taken, or dropped for a reason)
		end
		if not ok then
			fault(self, "packet", actorId, result)
			result = { ok = true, accepted = true, violations = {}, flagged = false, unjudged = true, logOnly = true }
		end
		-- whatever was made of it, the body is where its client has it: the newest packet's place is the held place
		-- (heldPlace), unless the server itself has the body elsewhere (riding, or a move the client has not heard of)
		local sq = if RAIL_KINDS[kind] then self.squirrels[actorId] else nil
		local shot = if type(packet) == "table" then packet.snapshot else nil
		if
			sq
			and not sq.suspended
			and (packet.epoch == nil or packet.epoch == sq.epoch)
			and type(shot) == "table"
			and SquirrelWire.sane(shot)
		then
			sq.lastAt, sq.lastX, sq.lastY, sq.lastZ, sq.placed = now, shot.x, shot.y, shot.z, true
			sq.shot, sq.good, sq.cleanAt = shot, shot, now
		end
		return result
	end

	function m.pose(self: Movement, actorId: any, t: number): (number?, number?, number?)
		local h = self.histories[actorId]
		if not h or h.count == 0 then
			return nil, nil, nil
		end
		return PoseHistory.sample(h, t)
	end

	function m.stats(self: Movement): Stats
		return self._stats
	end

	return m
end

return MovementService
