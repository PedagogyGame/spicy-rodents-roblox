--!strict
-- ReplicatedStorage.Shared.Minigames.Paintball.Wire
-- The paintball wire (checklist PB-1 to PB-4, PB-7): every message, with its payload, direction,
-- reliability and rate. FROZEN: no lane edits this file.
-- All positions and directions are in the arena frame (Arena); all times are the shared clock (Clock).
--
-- TWO CARRIERS. Paintball is a game of the minigame registry, so what any game sends goes the
-- framework's way: verbs on Minigame.Input ("reload", "side", and the service's own "leave"), and table
-- messages on Minigame.State through ctx.send / ctx.broadcast (KINDS below). For the real-time stream
-- it keeps FIVE REMOTES OF ITS OWN (REMOTES below; Net/Schemas merges them into its table, so
-- Shared/Net checks and rate-limits them and nothing else may be sent).
-- WHY REMOTES OF ITS OWN, when the framework's first rule is that a game has none (the lead's steer,
-- checked against the code):
--   1. Minigame.Input is reliable, a table, and carries 20 messages a second for everything a player
--      sends. A pose 20 times a second would take all of it, and a reliable ordered stream stalls
--      behind every lost packet: one loss holds every later pose, and the click behind it, for a
--      resend. A pose stream must be unreliable: a lost pose is replaced by the next one.
--   2. The framework's recipe for paintball (send verbs; the server samples the replicated Humanoid
--      bodies itself; players see each other's replicated bodies) leaves what the shooter saw outside
--      our hands: how far behind the engine draws another player's body is not told to us and moves
--      with the connection, so the rewind would be a guess, and 50 ms of error on a sprinting body is
--      1.2 studs, the radius of the hit shape. Bots have no body in the world at all (the town lends
--      none), so they need a stream of poses anyway. With ONE snapshot stream, drawn by every screen
--      for bots and people alike at a view time the client states, the server rewinds to exactly what
--      was on the shooter's screen (Clock; the keystone test of the contract spec).
--   3. Minigame.State is reliable and a table. Sixteen bodies 20 times a second as reliable tables is
--      several times the bytes and stalls on loss the same way. Snapshots and ball births are
--      unreliable buffers; splats are reliable buffers (a late joiner is sent both pools in one).
--   4. The click is reliable and small, but rides its own remote: its two f64 stamps arrive exact,
--      Net drops a non-finite number before any code sees it, and its rate limit is its own, so a
--      spray of clicks cannot starve Leave and nothing else can starve a click.
--   What the code showed: the steer holds. Shared/Net already carries unreliable buffer remotes with a
--   layout and a rate each (Motor.State is one), and the test rig refuses a remote only when it goes
--   through the service's own net, so the service reaches the wire through a Port (PaintballService:
--   ctx.net in the game; tests/lib/PaintballRig beside the rig). One thing changed: "Paintball.State"
--   is gone, because once the framework carries the table messages nothing is left for it.
--
-- CLIENT TO SERVER
--   Paintball.Move  unreliable, SEND_HZ a second, 28 bytes (layout Move). The client's own pose: t (the
--                   shared clock when it was sampled: the server orders Moves by it, fills the distance
--                   budget from it, reads the slot's pose at a snapshot tick and at a fire time from it,
--                   and measures the upstream delay as arrival - t; it never uses arrival order), seq,
--                   feet x y z (the REAL feet point: in a jump or a fall it is off the floor), yaw,
--                   pitch, bits (BIT.crouch = wants to crouch, BIT.sprint = the sprint ramp is above 0,
--                   BIT.air), and place: the number of the last placement the client obeyed (0: none
--                   yet). The server DROPS a Move whose place is not the slot's current one (Contract,
--                   "who is trusted": it was sampled before a respawn or a correction reached the
--                   client). Sent only while seated, after the first placement, and not while tagged out.
--   Paintball.Fire  reliable, 42 bytes (layout Fire). One per ball the client's own magazine let go:
--                   shot (the client's counter: 1, 2 ... 65535, 1 ..., echoed in the ack; nobody does
--                   arithmetic on it), vt and ft (Clock.stamp), the origin (the eye point) and the unit
--                   look direction.
--   Minigame.Input  verb "reload" { t }: R was pressed at t (the shared clock). Verb "side" {}: put me
--                   on the other team (PaintballService, "the roster"). Verb "rules" { key, value } or
--                   { word }: the host changes one of the match's rules in the briefing (Contract.SETUP_KEYS;
--                   a word is a button's: "hitsToOut+", "friendlyFire", "go"; PaintballService, "the host").
--                   Verb "tune": the owner's (PaintballService.command). The framework's "leave".
-- SERVER TO THE AUDIENCE (everybody near: Arena.AUDIENCE_MARGIN; the seated are always in it)
--   Paintball.Snap  unreliable buffer, SNAP_HZ a second: a 12-byte head (t, seq, match, n) and 13 bytes
--                   a body (id, x y z, yaw, pitch, crouch fraction, bits). Every slot that is on is in
--                   every snapshot, the reader's own included. encodeSnap / decodeSnap; the pose history
--                   holds exactly quantPose of what was sent (Clock, "the history is the snapshot stream").
--   Paintball.Shot  unreliable stream of 35-byte Shot records, one batch a server tick (at most
--                   SHOTS_PER_MESSAGE in one): a ball was born (ball id, shooter slot, birth time t =
--                   the clamped fire time, origin, velocity). Every screen but the shooter's draws that
--                   ball with Ballistics from t and plays the marker's pop at the origin; the shooter
--                   already drew its own. Losing one loses a picture, never a result.
--   Splat           RELIABLE stream of 22-byte Splat records, one batch a server tick: a ball ended on
--                   something. body = 0: on the building at x y z with the face normal `face`; body =
--                   a slot id: on that body, x y z being the offset from its feet in its own frame
--                   (toBody / fromBody), so it rides on the body. `by` is the shooter's slot, `ball`
--                   its ball. `seq` counts every splat of the match and orders both pools. A ball that
--                   hit nothing sends nothing.
--                   TWO POOLS, the same on the server and on every client (so everybody holds the
--                   same paint): THE WALLS' is the newest Rules.splatPool records with body = 0; EACH
--                   SLOT'S is the newest Rules.bodySplats records with body = that slot. A slot's pool
--                   is emptied when its occupant changes (in "paintball_watch": another user, another
--                   name, or a bot for a person) so nobody wears the last one's paint; both are emptied
--                   when the match number changes. Whoever comes into the audience is sent exactly
--                   those pools as one batch, oldest first (at most 400 + 16 x 24 records, 17 kB).
--                   (Declared unreliable before this contract; reliable now, because a splat must stay
--                   on every screen: PB-4.)
--   Minigame.State  kind "paintball_watch" { match, slots, now, feel, setup, host }: you are in the audience (sent
--                   on coming near, at each new match and when the roster changes, a change of side
--                   included): who is in which slot and on which team (for a person, `user` is the
--                   UserId on that body's DriverUserId attribute: how a client finds the real body to
--                   hide; 0 for a bot), this match's feel and rules (Contract.Setup; also sent when the host
--                   changes one) and the host's slot (0: none); a new `match` clears every splat and
--                   ball. kind "paintball_unwatch" {}: you are out of it, or the match is over and
--                   nobody is left: clear everything. Both go by ctx.send to one player who may not be
--                   seated, so they are the game's `kinds` (ClientGame.watch hears them).
-- SERVER TO THE SEATED (Minigame.State; checkMessage holds each to KINDS)
--   the framework's "state"  view.game = Contract.MatchView (roster, phase, clock, scores) and the
--                   service's Contract.Extras (match, bots, your magazine, the feel); view.result at
--                   the end card. Once a second, and when the roster or the phase changes: NOT on a tag.
--   paintball_tag      { by, id, ball, scores, tags, outs, at, x, y, z }   ctx.broadcast. `by` tagged
--                      `id` out with that ball at x y z (the entry point: Hit); the new scores; `tags`
--                      = by's tags now, `outs` = id's outs now (the scoreboard needs no "state" for
--                      them); `at` = when `id` respawns. THE hit marker and hit sound (PB-3, PB-8).
--   paintball_hit      { by, id, ball, marks, x, y, z }   ctx.broadcast. `by` hit `id` with that ball at x y z
--                      and did not tag them out: `id` has taken `marks` hits since its respawn (Setup.hitsToOut
--                      of them tag it out). The shooter's hit marker; the one hit sees a pip of their health go.
--   paintball_respawn  { id, x, y, z, yaw, at, place }   ctx.broadcast. `id` stands at a spawn point,
--                      looking along yaw, with a full magazine; protected until `at`; `place` is its
--                      new placement number (for a bot: 0). Sent for every placement the match makes:
--                      the briefing, a late join, back from being out, a change of side.
--   paintball_reload   { id, at }                 ctx.send TO THE RELOADER ONLY (`id` is its own slot):
--                      its reload began, full again at `at`. Everybody else hears the rattle from the
--                      rising edge of BIT.reload in the snapshots.
--   paintball_say      { id, line, n? }           ctx.broadcast: a bot's call-out (Contract.LINES)
--   paintball_ack      { shot, ok, ball?, why?, rounds, reloadAt? }   to the shooter only (ctx.send): the
--                      verdict on click `shot`, the server's magazine after it, when a running reload
--                      ends. One for EVERY Fire the server hears, accepted or not (Contract.Extras says
--                      how the client's pips use it).
--   paintball_tuned    { text }                    to the place's owner (ctx.send): what the "tune" verb changed,
--                      in words (PaintballService, "the owner's tuning")
--   paintball_correct  { x, y, z, yaw, why, place }   to one player (ctx.send): the server put your
--                      body here; `place` is your new placement number.
--
-- HOW MUCH (budget(16): 8 v 8, everyone firing as fast as the magazine allows). The stream, the three
-- remotes: about 7.1 kB/s down (snapshots 4.4, balls and splats 1.8, the rest a guess at framing). The
-- tables on Minigame.State: about 3.5 kB/s more (the framework's "state" for sixteen seats is about
-- 2.5 kB, once a second; tags and respawns for sixteen bodies about 0.7 kB/s; your own acks and
-- reloads 0.2 kB/s), which is why a tag does not send "state" and a reload goes to one player. Up:
-- about 1.0 kB/s. The contract spec holds the stream under 8, the whole under 11.5 and the way up
-- under 1.5 kB/s. Once, on coming into the audience: the splat pools, at most 17 kB, reliable.
-- Interface: REMOTES; layouts Move, Fire, Shot, Splat, SnapHead, SnapBody; SHOTS_PER_MESSAGE; VERBS;
--   BIT, has(bits, bit); FACE, faceOf(nx, ny, nz), normalOf(face); encodeSnap(t, seq, match, bodies)
--   -> buffer; decodeSnap(b) -> (t?, seq, match, bodies); quantPose(x, y, z, crouch) -> the same four
--   as a snapshot returns them; between(a, ta, b, tb, t) -> (x, y, z, crouch); pack(layout, records)
--   -> buffer; unpack(layout, b) -> records; toBody, fromBody; KINDS, EVERYONE_KINDS, checkMessage(msg)
--   -> (ok, err?); FEEL, SETUP (schemas); budget(bodies) -> { snap, stream, tables, down, up, join }; T (type witnesses)

local BufferCodec = require("../../Util/BufferCodec")
local Schema = require("../../Util/Schema")
local Clock = require("./Clock")
local Contract = require("./Contract")

-- the same shape as Net/Schemas.Def (Schemas requires this module, so it cannot be named from here)
export type Def = {
	dir: "c2s" | "s2c",
	reliable: boolean,
	rate: number?,
	burst: number?,
	payload: Schema.Schema?,
	layout: BufferCodec.Layout?,
	devOnly: boolean?,
}
export type SnapBody = {
	id: number,
	x: number,
	y: number,
	z: number,
	yaw: number,
	pitch: number,
	crouch: number,
	bits: number,
}
export type Record = { [string]: number }
-- who holds a slot, for the audience ("paintball_watch"): `user` is a person's UserId (the DriverUserId
-- attribute of the body they possess), 0 for a bot
export type Watched = { id: number, team: number, name: string, bot: boolean, user: number }

local Wire = {}

-- what a q16 position can hold: wider than the arena volume (Arena.EXTENT 171.4 with the annex, HEIGHT 70)
Wire.XZ = 176
Wire.Y_LO = -8
Wire.Y_HI = 88
local PI = math.pi
local PITCH = PI / 2

Wire.Move = BufferCodec.layout({
	{ name = "t", kind = "f64" },
	{ name = "seq", kind = "u16" },
	{ name = "x", kind = "f32" },
	{ name = "y", kind = "f32" },
	{ name = "z", kind = "f32" },
	{ name = "yaw", kind = "q16", lo = -PI, hi = PI },
	{ name = "pitch", kind = "q16", lo = -PITCH, hi = PITCH },
	{ name = "bits", kind = "u8" },
	{ name = "place", kind = "u8" }, -- the last placement obeyed (PLACE_MAX wraps to 1; 0 = none yet)
})

-- A slot's placement number: 0 until the server first places the body, then 1, 2 ... PLACE_MAX, 1 ...
Wire.PLACE_MAX = 255

function Wire.nextPlace(place: number): number
	return if place >= Wire.PLACE_MAX then 1 else place + 1
end

Wire.Fire = BufferCodec.layout({
	{ name = "shot", kind = "u16" },
	{ name = "vt", kind = "f64" },
	{ name = "ft", kind = "f64" },
	{ name = "ox", kind = "f32" },
	{ name = "oy", kind = "f32" },
	{ name = "oz", kind = "f32" },
	{ name = "dx", kind = "f32" },
	{ name = "dy", kind = "f32" },
	{ name = "dz", kind = "f32" },
})

Wire.Shot = BufferCodec.layout({
	{ name = "ball", kind = "u16" },
	{ name = "id", kind = "u8" },
	{ name = "t", kind = "f64" },
	{ name = "ox", kind = "f32" },
	{ name = "oy", kind = "f32" },
	{ name = "oz", kind = "f32" },
	{ name = "vx", kind = "f32" },
	{ name = "vy", kind = "f32" },
	{ name = "vz", kind = "f32" },
})

Wire.Splat = BufferCodec.layout({
	{ name = "seq", kind = "u32" },
	{ name = "ball", kind = "u16" },
	{ name = "by", kind = "u8" },
	{ name = "body", kind = "u8" },
	{ name = "team", kind = "u8" },
	{ name = "face", kind = "u8" },
	{ name = "x", kind = "f32" },
	{ name = "y", kind = "f32" },
	{ name = "z", kind = "f32" },
})

Wire.SnapHead = BufferCodec.layout({
	{ name = "t", kind = "f64" },
	{ name = "seq", kind = "u16" },
	{ name = "match", kind = "u8" }, -- Extras.match % 256: a reader that sees it change clears its splats
	{ name = "n", kind = "u8" },
})

Wire.SnapBody = BufferCodec.layout({
	{ name = "id", kind = "u8" },
	{ name = "x", kind = "q16", lo = -Wire.XZ, hi = Wire.XZ },
	{ name = "y", kind = "q16", lo = Wire.Y_LO, hi = Wire.Y_HI },
	{ name = "z", kind = "q16", lo = -Wire.XZ, hi = Wire.XZ },
	{ name = "yaw", kind = "q16", lo = -PI, hi = PI },
	{ name = "pitch", kind = "q16", lo = -PITCH, hi = PITCH },
	{ name = "crouch", kind = "u8" }, -- the crouch fraction x 255
	{ name = "bits", kind = "u8" },
})

-- An unreliable message over about 900 bytes is not delivered: a Shot batch is cut to this many records
-- (a full snapshot is 220 bytes).
Wire.SHOTS_PER_MESSAGE = 25

-- Paintball's verbs on Minigame.Input (the Spec's `verbs`, which is what puts them on the Net schema).
--   reload { t }   R was pressed at t (the shared clock); refused with words when it does nothing
--   side {}        put me on the other team; refused with words (Contract.WHY.side) when it cannot be
--   rules { key, value } or { word }   the host changes a rule (PaintballService, "the host")
--   tune { name, value }   the owner's alone (PaintballService.command)
Wire.VERBS = table.freeze({ "reload", "side", "rules", "tune" })

-- Flags of a pose. A client's Move may set crouch (it WANTS to crouch), sprint and air; the server
-- sets all six in snapshots (crouch there still means "wants to": the shape is the crouch fraction).
-- A reader takes a body's bits from the OLDER of the two snapshots it is drawing between.
Wire.BIT = table.freeze({
	crouch = 1,
	sprint = 2, -- the sprint ramp is above 0: the marker is down (Body, "sprint and the marker")
	air = 4, -- off the floor (a jump or a fall)
	out = 8, -- tagged out, waiting to respawn: cannot fire, cannot be hit; its pose is held where it was tagged
	safe = 16, -- cannot fire, cannot be hit: spawn protection, or standing in its own spawn room
	reload = 32, -- reloading (its rising edge is the rattle everybody else hears)
})

function Wire.has(bits: number, bit: number): boolean
	return bit32.band(bits, bit) ~= 0
end

-- The face of a box a wall splat is on (every solid surface is axis-aligned).
Wire.FACE = table.freeze({ none = 0, px = 1, nx = 2, py = 3, ny = 4, pz = 5, nz = 6 })

function Wire.faceOf(nx: number, ny: number, nz: number): number
	if nx > 0.5 then
		return 1
	elseif nx < -0.5 then
		return 2
	elseif ny > 0.5 then
		return 3
	elseif ny < -0.5 then
		return 4
	elseif nz > 0.5 then
		return 5
	elseif nz < -0.5 then
		return 6
	end
	return 0
end

function Wire.normalOf(face: number): (number, number, number)
	if face == 1 then
		return 1, 0, 0
	elseif face == 2 then
		return -1, 0, 0
	elseif face == 3 then
		return 0, 1, 0
	elseif face == 4 then
		return 0, -1, 0
	elseif face == 5 then
		return 0, 0, 1
	elseif face == 6 then
		return 0, 0, -1
	end
	return 0, 0, 0
end

-- A point as an offset from a body's feet in the body's own frame (CFrame.new(feet) *
-- CFrame.Angles(0, yaw, 0)), and back: how a splat on a body is carried.
function Wire.toBody(
	px: number,
	py: number,
	pz: number,
	bx: number,
	by: number,
	bz: number,
	yaw: number
): (number, number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	local dx, dz = px - bx, pz - bz
	return dx * c - dz * s, py - by, dx * s + dz * c
end

function Wire.fromBody(
	lx: number,
	ly: number,
	lz: number,
	bx: number,
	by: number,
	bz: number,
	yaw: number
): (number, number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	return bx + lx * c + lz * s, by + ly, bz - lx * s + lz * c
end

local function quant(v: number, lo: number, hi: number): number
	return BufferCodec.dequantize(BufferCodec.quantize(v, lo, hi), lo, hi)
end

local function crouchByte(c: number): number
	if c ~= c then
		return 0
	end
	return math.clamp(math.floor(c * 255 + 0.5), 0, 255)
end

-- A pose's position and crouch fraction exactly as a snapshot hands them back. The server pushes
-- THESE into the pose history, so the bodies it rewinds to are the bodies clients were sent.
function Wire.quantPose(x: number, y: number, z: number, crouch: number): (number, number, number, number)
	return quant(x, -Wire.XZ, Wire.XZ),
		quant(y, Wire.Y_LO, Wire.Y_HI),
		quant(z, -Wire.XZ, Wire.XZ),
		crouchByte(crouch) / 255
end

function Wire.encodeSnap(t: number, seq: number, match: number, bodies: { SnapBody }): buffer
	local head, each = Wire.SnapHead, Wire.SnapBody
	local n = #bodies
	local b = buffer.create(head.size + n * each.size)
	BufferCodec.encode(head, { t = t, seq = seq % 65536, match = match % 256, n = n }, b, 0)
	local rec: Record = {}
	for i, body in bodies do
		rec.id, rec.x, rec.y, rec.z = body.id, body.x, body.y, body.z
		rec.yaw, rec.pitch, rec.bits = body.yaw, body.pitch, body.bits
		rec.crouch = crouchByte(body.crouch)
		BufferCodec.encode(each, rec, b, head.size + (i - 1) * each.size)
	end
	return b
end

-- Returns the snapshot's time (nil when the buffer is not a snapshot), its seq, its match and its bodies.
function Wire.decodeSnap(b: any): (number?, number, number, { SnapBody })
	local head, each = Wire.SnapHead, Wire.SnapBody
	if typeof(b) ~= "buffer" or buffer.len(b) < head.size then
		return nil, 0, 0, {}
	end
	local h = BufferCodec.decode(head, b, 0)
	if buffer.len(b) ~= head.size + h.n * each.size or h.t ~= h.t then
		return nil, 0, 0, {}
	end
	local bodies: { SnapBody } = table.create(h.n)
	for i = 1, h.n do
		local r = BufferCodec.decode(each, b, head.size + (i - 1) * each.size)
		bodies[i] = {
			id = r.id,
			x = r.x,
			y = r.y,
			z = r.z,
			yaw = r.yaw,
			pitch = r.pitch,
			crouch = r.crouch / 255,
			bits = r.bits,
		}
	end
	return h.t, h.seq, h.match, bodies
end

-- THE interpolation: a body's position and crouch fraction at time t from the snapshots either side
-- of it (a at ta, the older; b at tb), in a straight line, held at b when t is past it and at a when
-- t is before it. This is the arithmetic of Server/Paintball/PoseHistory.sample, so a client that
-- draws with it shows exactly the bodies the server rewinds to (the contract spec proves the two
-- equal). Yaw and pitch are the drawer's to smooth: no hit depends on them.
function Wire.between(a: SnapBody, ta: number, b: SnapBody, tb: number, t: number): (number, number, number, number)
	if t >= tb then
		return b.x, b.y, b.z, b.crouch
	elseif t <= ta then
		return a.x, a.y, a.z, a.crouch
	end
	local f = (t - ta) / (tb - ta)
	return a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f, a.crouch + (b.crouch - a.crouch) * f
end

-- Many fixed-size records in one buffer (Shot and Splat batches).
function Wire.pack(layout: BufferCodec.Layout, records: { Record }): buffer
	local b = buffer.create(layout.size * #records)
	for i, rec in records do
		BufferCodec.encode(layout, rec, b, (i - 1) * layout.size)
	end
	return b
end

-- Empty when the buffer is not a whole number of records.
function Wire.unpack(layout: BufferCodec.Layout, b: any): { Record }
	local out: { Record } = {}
	if typeof(b) ~= "buffer" or buffer.len(b) % layout.size ~= 0 then
		return out
	end
	for i = 0, buffer.len(b) // layout.size - 1 do
		out[i + 1] = BufferCodec.decode(layout, b, i * layout.size)
	end
	return out
end

-- Paintball's own kinds on Minigame.State (the framework's are joined, state, event, left, refused).
-- The framework adds `station` to each (and `site` to one sent to everyone); every kind allows both.
local num = Schema.num()
local function int(min: number, max: number): Schema.Schema
	return Schema.num({ min = min, max = max, int = true })
end
local function keys(t: { [string]: any }): { string }
	local out: { string } = {}
	for key in t do
		table.insert(out, key)
	end
	table.sort(out)
	return out
end
local slots = Contract.Rules.slots
local slotId = int(1, slots)
local count = int(0, 1e6)
local why = Schema.enum(keys(Contract.WHY))
local scores = Schema.arr(count, 2)
local place = int(0, Wire.PLACE_MAX)
local feelFields: { [string]: Schema.Schema } = {}
for _, key in Contract.FEEL_KEYS do
	local range = Contract.FEEL_RANGE[key]
	feelFields[key] = Schema.num({ min = range[1], max = range[2] })
end
local feel = Schema.rec(feelFields)
local setupFields: { [string]: Schema.Schema } = {}
for _, key in Contract.SETUP_KEYS do
	local range = Contract.SETUP_RANGE[key]
	setupFields[key] = if range then Schema.num({ min = range[1], max = range[2] }) else Schema.bool()
end
local setup = Schema.rec(setupFields)
local function message(kind: string, fields: { [string]: Schema.Schema }): Schema.Schema
	fields.kind = Schema.enum({ kind })
	fields.station = Schema.opt(Schema.str({ max = 64 }))
	fields.site = Schema.opt(Schema.str({ max = 64 }))
	return Schema.rec(fields)
end

Wire.KINDS = table.freeze({
	paintball_watch = message("paintball_watch", {
		match = count,
		slots = Schema.arr(
			Schema.rec({
				id = slotId,
				team = int(1, 2),
				name = Schema.str({ max = 60 }),
				bot = Schema.bool(),
				user = Schema.num({ min = 0, int = true }),
			}),
			slots
		),
		now = num,
		feel = feel,
		-- (the server always sends both; a watch without them reads as the default rules and no host)
		setup = Schema.opt(setup),
		host = Schema.opt(int(0, slots)),
	}),
	paintball_unwatch = message("paintball_unwatch", {}),
	paintball_tag = message("paintball_tag", {
		by = slotId,
		id = slotId,
		ball = int(0, 65535),
		scores = scores,
		tags = count,
		outs = count,
		at = num,
		x = num,
		y = num,
		z = num,
	}),
	paintball_hit = message("paintball_hit", {
		by = slotId,
		id = slotId,
		ball = int(0, 65535),
		marks = int(1, Contract.SETUP_RANGE.hitsToOut[2]),
		x = num,
		y = num,
		z = num,
	}),
	paintball_respawn = message("paintball_respawn", {
		id = slotId,
		x = num,
		y = num,
		z = num,
		yaw = num,
		at = num,
		place = place,
	}),
	paintball_reload = message("paintball_reload", { id = slotId, at = num }),
	paintball_say = message("paintball_say", {
		id = slotId,
		line = Schema.enum(keys(Contract.LINES)),
		n = Schema.opt(num),
	}),
	paintball_ack = message("paintball_ack", {
		shot = int(0, 65535),
		ok = Schema.bool(),
		ball = Schema.opt(int(0, 65535)),
		why = Schema.opt(why),
		rounds = int(0, Contract.Rules.magazine),
		reloadAt = Schema.opt(num),
	}),
	paintball_tuned = message("paintball_tuned", { text = Schema.str({ max = 400 }) }),
	paintball_correct = message("paintball_correct", {
		x = num,
		y = num,
		z = num,
		yaw = num,
		why = why,
		place = place,
	}),
}) :: { [string]: Schema.Schema }

-- The schema of a feel table on the wire (in "paintball_watch"; Contract.Extras.feel has the same shape).
Wire.FEEL = feel
-- And of the match's rules (in "paintball_watch"; Contract.Extras.setup).
Wire.SETUP = setup

-- The kinds that go to players who may not be seated (ctx.send to each of the audience): the client
-- half lists exactly these as its `kinds`, so ClientGame.watch hears them.
Wire.EVERYONE_KINDS = table.freeze({ "paintball_watch", "paintball_unwatch" })

-- Is this a well-formed paintball message for Minigame.State? The server lane's tests hold everything
-- it sends to this; the client lane's tests feed it only messages that pass.
function Wire.checkMessage(msg: any): (boolean, string?)
	if type(msg) ~= "table" or type(msg.kind) ~= "string" then
		return false, "no kind"
	end
	local schema = Wire.KINDS[msg.kind]
	if schema == nil then
		return false, `unknown kind '{msg.kind}'`
	end
	return Schema.check(schema, msg)
end

-- The remotes of paintball's own. Net/Schemas copies these into Schemas.REMOTES.
local REMOTES: { [string]: Def } = {
	["Paintball.Move"] = { dir = "c2s", reliable = false, rate = 30, burst = 45, layout = Wire.Move },
	-- (the fastest fire interval a feel may have is 0.15 s: under 7 clicks a second, with room to bunch)
	["Paintball.Fire"] = { dir = "c2s", reliable = true, rate = 12, burst = 16, layout = Wire.Fire },
	["Paintball.Snap"] = { dir = "s2c", reliable = false },
	["Paintball.Shot"] = { dir = "s2c", reliable = false, layout = Wire.Shot },
	Splat = { dir = "s2c", reliable = true, layout = Wire.Splat },
}
Wire.REMOTES = table.freeze(REMOTES)

-- Rough bytes a second for one player in a match of `bodies` slots at the default feel, everyone
-- firing as fast as the magazine allows and tagged out as often as the respawn allows. FRAMING is a
-- guess at what the engine adds to each message; a table message is costed at TABLE_FIELD bytes a
-- field (a key, a number, the framing of a table).
--   snap    one snapshot's bytes
--   stream  the three remotes down: snapshots, balls, splats
--   tables  Minigame.State down: the framework's "state" once a second, tags and respawns for every
--           body, your own acks and reloads
--   down    stream + tables
--   up      your poses, clicks and reloads
--   join    once, on coming into the audience: both splat pools, full
function Wire.budget(
	bodies: number
): { snap: number, stream: number, tables: number, down: number, up: number, join: number }
	local R, F = Contract.Rules, Contract.FEEL
	local FRAMING = 16
	local TABLE_FIELD = 12
	local shotsPerSec = R.magazine / ((R.magazine - 1) * F.fireInterval + F.reloadSecs)
	local snap = Wire.SnapHead.size + bodies * Wire.SnapBody.size
	local balls = shotsPerSec * bodies * (Wire.Shot.size + Wire.Splat.size)
	local stream = Clock.SNAP_HZ * (snap + FRAMING) + balls + 2 * Clock.SNAP_HZ * FRAMING
	-- "state": per seat a MatchView row (7 fields), a framework seat row (about 4), a bots flag; plus
	-- the phase, the clock, the scores and the Extras with the feel (about 30 fields)
	local state = (bodies * 12 + 30) * TABLE_FIELD + FRAMING
	-- every body tagged and respawned once per (respawnSecs + protectSecs): a tag (12 fields), a respawn (9)
	local outs = bodies / (F.respawnSecs + F.protectSecs) * ((12 + 9) * TABLE_FIELD + 2 * FRAMING)
	-- your own: an ack a click (8 fields), a reload message a magazine (4)
	local own = shotsPerSec * (8 * TABLE_FIELD + FRAMING) + shotsPerSec / R.magazine * (4 * TABLE_FIELD + FRAMING)
	local tables = state + outs + own
	local up = Clock.SEND_HZ * (Wire.Move.size + FRAMING)
		+ shotsPerSec * (Wire.Fire.size + FRAMING)
		+ shotsPerSec / R.magazine * (4 * TABLE_FIELD + FRAMING)
	local join = (R.splatPool + bodies * R.bodySplats) * Wire.Splat.size
	return { snap = snap, stream = stream, tables = tables, down = stream + tables, up = up, join = join }
end

-- Type witnesses (see Contract.T).
Wire.T = ({} :: any) :: { Def: Def, SnapBody: SnapBody, Record: Record, Watched: Watched }

return Wire
