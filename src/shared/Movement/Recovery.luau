--!strict
-- ReplicatedStorage.Shared.Movement.Recovery
-- River-fall recovery, the last-safe-position history, "unstick" for the Reset button and the
-- push-off when a parked car carrying riders moves (BUILD_PLAN §1.4, §4.4 #5).
-- * riverFall(x, y, z): v5.4 recoverRiverFall (L14116-14132): inside the river water and at or below
--   waterY + 0.45 u, the body goes to the nearer quay: x = riverCenter(z') + side * (halfWidth + 5),
--   y = bankY + 0.18, z' = clamp(z, -225, 425) (HTML units), velocity zeroed. Kept for squirrels and
--   people alike (worldgen_districts_art §16 "keep the teleport to nearer quay rule").
-- * History: a ring of grounded, sane positions sampled every `interval` seconds; `safePos` is the
--   newest, `unstick` the newest at least `minAway` studs from where the body is stuck.
-- * Reset routing: `resetTarget(history, x, y, z)` picks river recovery, else unstick, else stay.
-- * onVehicleMoved(car, riders): riders standing on a car's roof are pushed off to the nearer side.
-- * riverEntry(from, x, y, z, t, speed, gravity, slack, ySlack?): is (x, y, z) the quay spot riverFall gives (within
--   `slack` across, `ySlack` up), or a walk on from it in the time left, for a fall into the water at a point a body at
--   `from` (the server's own last place of it: x, y, z, its vertical speed, on a rail or not) could have reached in `t`
--   seconds (across at `speed`, down as gravity takes it, or at `speed` off a rail)? The water point it went in at, the
--   time left after the landing and whether (x, y, z) is the spot itself; else nil. The
--   server's MoveValidator takes the client's own recovery as honest with it (validator round 7: the body must have
--   been able to reach the water; the old rule, riverLanding, asked only that the water lay within reach, and a quay
--   spot is itself within reach of the water, so landings chained along the quay at 112 to 296 st/s).
-- * seaFall(x, y, z) (D54): the river's rule for the sea. Past the waterline (World/Backdrop.shoreZ, SEA_IN beyond it)
--   over a floor under the sea's surface and at or below its surface + 0.45 u, the body goes back up the beach to
--   (x, shoreZ(x) - SEA_BACK) on the sand there. The client's ground stops at the sea's surface (only a stream's water
--   is looked through: Client/World/ClientWorld), so this is the sea's back-to-shore rule. waterFall: the river's, else
--   the sea's. riverEntry also takes a landing on the beach from the sea (seaEntry: the entry straight out from the
--   spot, SEA_IN past the waterline, reached in time), so the server's validator holds both to the same rule.
-- Interface: riverFall(x, y, z) -> (x, y, z)?, seaFall(x, y, z) -> (x, y, z)?, waterFall(x, y, z) -> (x, y, z)?,
--   seaEntry(from, x, y, z, t, speed, slack, ySlack?) -> (x, y, z, after, exact)?, SEA_IN, SEA_BACK, riverEntry(from, x, y, z, t, speed, gravity, slack, ySlack?) ->
--   (x, y, z, after, exact)?, QUAY_Y, newHistory(capacity?, interval?), record(h, t, x, y,
--   z, grounded), safePos(h), unstick(h, x, y, z, minAway?), resetTarget(h, x, y, z), isSane(x, y, z),
--   onVehicleMoved(car, riders) -> { { id, x, z } }
-- Pure; studs. No side effects on require.

local Height = require("../World/Height")
local Backdrop = require("../World/Backdrop")

export type Sample = { t: number, x: number, y: number, z: number }
export type History = {
	capacity: number,
	interval: number,
	ring: { Sample },
	head: number, -- index of the newest sample (0 = empty)
	count: number,
	lastT: number,
}

local Recovery = {}

local S = Height.STUDS_PER_UNIT
local R = Height.RIVER

-- Positions below this are lost (below the river bed and the sewer floor, §1.2 FallenPartsDestroyHeight).
Recovery.FLOOR_Y = (R.bedY - 6) * S

function Recovery.isSane(x: number, y: number, z: number): boolean
	return x == x and y == y and z == z and math.abs(x) < 1e5 and math.abs(z) < 1e5 and y > Recovery.FLOOR_Y
end

-- v5.4 recoverRiverFall in studs; nil when the body is not in the river.
function Recovery.riverFall(x: number, y: number, z: number): (number?, number?, number?)
	local ux, uy, uz = x / S, y / S, z / S
	if not Height.insideRiverWaterU(ux, uz) or uy > R.waterY + 0.45 then
		return nil, nil, nil
	end
	local side = if ux < Height.riverCenterU(uz) then -1 else 1
	local cz = math.clamp(uz, -225, 425)
	return (Height.riverCenterU(cz) + side * (R.halfWidth + 5)) * S, (R.bankY + 0.18) * S, cz * S
end

-- the quay's height (studs): where riverFall puts the feet
Recovery.QUAY_Y = (R.bankY + 0.18) * S

Recovery.SEA_IN = 2 -- studs past the waterline where the sea's rule starts
Recovery.SEA_BACK = 8 -- studs up the beach from the waterline where it puts the body
Recovery.SEA_UP = 0.45 * S -- over the sea's surface (the river's 0.45 u)

-- the sea's rule (above); nil when the body is not in the sea
function Recovery.seaFall(x: number, y: number, z: number): (number?, number?, number?)
	if z < Backdrop.NORTH_FROM_Z or y > Backdrop.SEA_Y + Recovery.SEA_UP then
		return nil, nil, nil
	end
	local shore = Backdrop.shoreZ(x)
	if z < shore + Recovery.SEA_IN or Backdrop.groundAt(x, z) >= Backdrop.SEA_Y then
		return nil, nil, nil
	end
	local sz = shore - Recovery.SEA_BACK
	return x, Backdrop.groundAt(x, sz) + 0.18 * S, sz
end

-- the river's rule, else the sea's
function Recovery.waterFall(x: number, y: number, z: number): (number?, number?, number?)
	local rx, ry, rz = Recovery.riverFall(x, y, z)
	if rx then
		return rx, ry, rz
	end
	return Recovery.seaFall(x, y, z)
end

-- seaEntry(from, x, y, z, t, speed, slack, ySlack?): is (x, y, z) the beach spot seaFall gives for a body that ran from
-- `from` straight out into the sea (SEA_IN past the waterline at x) within t? The entry point, the time left and
-- whether it is the spot itself (always, here); else nil
function Recovery.seaEntry(
	from: { x: number, y: number, z: number },
	x: number,
	y: number,
	z: number,
	t: number,
	speed: number,
	slack: number,
	ySlack: number?
): (number?, number?, number?, number?, boolean?)
	if z < Backdrop.NORTH_FROM_Z - Recovery.SEA_BACK - slack then
		return nil, nil, nil, nil, nil
	end
	local shore = Backdrop.shoreZ(x)
	local sz = shore - Recovery.SEA_BACK
	local sy = Backdrop.groundAt(x, sz) + 0.18 * S
	if math.abs(z - sz) > slack or math.abs(y - sy) > (ySlack or slack) then
		return nil, nil, nil, nil, nil
	end
	local ez = shore + Recovery.SEA_IN
	if Backdrop.groundAt(x, ez) >= Backdrop.SEA_Y then
		return nil, nil, nil, nil, nil
	end
	local tIn = math.sqrt((x - from.x) ^ 2 + (ez - from.z) ^ 2) / math.max(speed, 1e-6)
	if tIn > t + 1 / 60 + slack / math.max(speed, 1e-6) then
		return nil, nil, nil, nil, nil
	end
	return x, math.min(from.y, Backdrop.SEA_Y + Recovery.SEA_UP), ez, math.max(0, t - tIn), true
end

-- the server's own last place of a body (riverEntry's `from`)
export type From = { x: number, y: number, z: number, vy: number, onRail: boolean }

-- quaySpot(wx, wz): riverFall's spot (x, z) for a fall into the water at (wx, wz)
local function quaySpot(wx: number, wz: number): (number, number)
	local side = if wx / S < Height.riverCenterU(wz / S) then -1 else 1
	local cz = math.clamp(wz / S, -225, 425)
	return (Height.riverCenterU(cz) + side * (R.halfWidth + 5)) * S, cz * S
end

-- riverEntry(from, x, y, z, t, speed, gravity, slack, ySlack?) -> (wx, wy, wz, after, exact)?: (above) the body ran
-- from `from` to a water point W (across at `speed`; down to the recovery height, waterY + 0.45 u, falling from its own
-- downward speed, none up: a leap only delays it, or at `speed` off a rail), riverFall put it on W's quay spot, and it
-- went on from there for the time left (the client sends the spot on the frame it puts the body there; a packet lost
-- shows it a little on). W is sought along the water between the two z (nine points, the quay's ends clamped as
-- riverFall clamps them) for the least time. `after`: the time left after the landing; `exact`: (x, y, z) is the spot
-- itself, within `slack`. nil when no W fits in t (and a frame: the motor's stepped fall is a little ahead).
function Recovery.riverEntry(
	from: From,
	x: number,
	y: number,
	z: number,
	t: number,
	speed: number,
	gravity: number,
	slack: number,
	ySlack: number?
): (number?, number?, number?, number?, boolean?)
	local reach = speed * math.max(t, 0) + slack
	local ys = ySlack or slack
	if t < 0 then
		return nil, nil, nil, nil, nil
	end
	-- (a landing on the beach from the sea: the sea's rule)
	local sx, sy, sz, sAfter, sExact = Recovery.seaEntry(from, x, y, z, t, speed, slack, ys)
	if sx then
		return sx, sy, sz, sAfter, sExact
	end
	-- (cheap first: near the quay's height and line at all)
	if math.abs(y - Recovery.QUAY_Y) > ys + reach + 0.5 * gravity * t * t then
		return nil, nil, nil, nil, nil
	end
	local cU = Height.riverCenterU(z / S)
	local side = if x / S < cU then -1 else 1
	if math.abs(x - (cU + side * (R.halfWidth + 5)) * S) > reach then
		return nil, nil, nil, nil, nil
	end
	local wy = (R.waterY + 0.45) * S
	local tFall = 0
	local drop = from.y - wy
	if drop > 0 then
		local v0 = math.max(0, -from.vy)
		tFall = (-v0 + math.sqrt(v0 * v0 + 2 * gravity * drop)) / gravity
		if from.onRail then
			tFall = math.min(tFall, drop / math.max(speed, 1e-6))
		end
	end
	if tFall > t + 1 / 60 then
		return nil, nil, nil, nil, nil
	end
	local zMin, zMax = R.zMin * S, R.zMax * S
	local z0 = math.clamp(math.min(from.z, z) - slack, zMin, zMax)
	local z1 = math.clamp(math.max(from.z, z) + slack, zMin, zMax)
	-- (past a quay end, the water beyond it lands at the end: those points too)
	local lo, hi = z0, z1
	if z <= -225 * S + reach then
		lo = zMin
	end
	if z >= 425 * S - reach then
		hi = zMax
	end
	local hw = R.halfWidth * S - 1e-3
	local best, bx, bz, bAfter, bExact = math.huge, 0, 0, 0, false
	local function try(wz: number)
		local c = Height.riverCenterU(wz / S) * S
		local wx = if side < 0 then math.clamp(from.x, c - hw, c) else math.clamp(from.x, c, c + hw)
		local qx, qz = quaySpot(wx, wz)
		local tIn = math.max(tFall, math.sqrt((wx - from.x) ^ 2 + (wz - from.z) ^ 2) / math.max(speed, 1e-6))
		local on = math.sqrt((x - qx) ^ 2 + (z - qz) ^ 2)
		local exact = on <= slack and math.abs(y - Recovery.QUAY_Y) <= ys
		local total = tIn + (if exact then 0 else math.max(0, on - slack) / math.max(speed, 1e-6))
		if total < best then
			best, bx, bz, bAfter, bExact = total, wx, wz, math.max(0, t - tIn), exact
		end
	end
	for i = 0, 8 do
		try(z0 + (z1 - z0) * i / 8)
	end
	if lo < z0 then
		try(lo)
		try(math.max(lo, -225 * S - 1e-3))
	end
	if hi > z1 then
		try(hi)
		try(math.min(hi, 425 * S + 1e-3))
	end
	if best > t + 1 / 60 then
		return nil, nil, nil, nil, nil
	end
	-- (the height: the quay's, or as far off it as the time left lets a body walk or fall)
	if not bExact and math.abs(y - Recovery.QUAY_Y) > ys + speed * bAfter + 0.5 * gravity * bAfter * bAfter then
		return nil, nil, nil, nil, nil
	end
	return bx, math.min(from.y, wy), bz, bAfter, bExact
end

function Recovery.newHistory(capacity: number?, interval: number?): History
	local cap = capacity or 20
	return {
		capacity = cap,
		interval = interval or 0.5,
		ring = table.create(cap),
		head = 0,
		count = 0,
		lastT = -math.huge,
	}
end

-- record(h, t, x, y, z, grounded): keeps a grounded, sane, dry sample at most every `interval` s.
function Recovery.record(h: History, t: number, x: number, y: number, z: number, grounded: boolean): boolean
	if not grounded or t - h.lastT < h.interval or not Recovery.isSane(x, y, z) then
		return false
	end
	if Height.insideRiverWater(x, z) or Recovery.seaFall(x, y, z) then
		return false
	end
	h.head = h.head % h.capacity + 1
	h.ring[h.head] = { t = t, x = x, y = y, z = z }
	h.count = math.min(h.capacity, h.count + 1)
	h.lastT = t
	return true
end

function Recovery.safePos(h: History): Sample?
	if h.count == 0 then
		return nil
	end
	return h.ring[h.head]
end

-- unstick(h, x, y, z, minAway): the newest sample at least minAway studs (default 4) from (x, z).
function Recovery.unstick(h: History, x: number, _y: number, z: number, minAway: number?): Sample?
	local m = minAway or 4
	local idx = h.head
	for _ = 1, h.count do
		local s = h.ring[idx]
		local dx, dz = s.x - x, s.z - z
		if dx * dx + dz * dz >= m * m then
			return s
		end
		idx = if idx == 1 then h.capacity else idx - 1
	end
	return nil
end

-- resetTarget: what the Reset button does (never a kill, never a respawn): river -> quay (the sea -> the beach); insane
-- or stuck -> last safe position away from here; else the newest safe sample; else stay put.
function Recovery.resetTarget(h: History, x: number, y: number, z: number): (number, number, number, string)
	local rx, ry, rz = Recovery.waterFall(x, y, z)
	if rx and ry and rz then
		return rx, ry, rz, "river"
	end
	local s = Recovery.unstick(h, x, y, z) or Recovery.safePos(h)
	if s then
		return s.x, s.y, s.z, "safe"
	end
	return x, y, z, "stay"
end

export type CarBox = { x: number, z: number, yaw: number, width: number, length: number, top: number }
export type Rider = { id: string, x: number, y: number, z: number }

-- onVehicleMoved(car, riders): riders standing on the roof (inside the box, within 1.5 st of the top)
-- are pushed off to the nearer side, 1.2 st clear of the box.
function Recovery.onVehicleMoved(car: CarBox, riders: { Rider }): { { id: string, x: number, z: number } }
	local out = {}
	local fx, fz = math.sin(car.yaw), math.cos(car.yaw)
	local rx, rz = -fz, fx
	for _, r in riders do
		local dx, dz = r.x - car.x, r.z - car.z
		local along, across = dx * fx + dz * fz, dx * rx + dz * rz
		if
			math.abs(along) <= car.length * 0.5
			and math.abs(across) <= car.width * 0.5
			and math.abs(r.y - car.top) < 1.5
		then
			local side = if across >= 0 then 1 else -1
			local off = car.width * 0.5 + 1.2
			table.insert(
				out,
				{ id = r.id, x = car.x + fx * along + rx * side * off, z = car.z + fz * along + rz * side * off }
			)
		end
	end
	return out
end

return Recovery
