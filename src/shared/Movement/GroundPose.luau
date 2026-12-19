--!strict
-- ReplicatedStorage.Shared.Movement.GroundPose
-- How a four-legged body stands on the ground under its paws (owner D56: "the squirrels levelness in the grass").
-- Until D56 a squirrel on the ground was drawn level at the ground found under ONE point, its feet point (the hind
-- toes' line), whatever the ground did under the rest of it. On a lawn that rises toward its nose the fore paws and
-- the head went into the turf (0.585 studs ahead of the feet point: a 10 % rise hides 0.06 of the fore paws, a
-- stream bank or a burrow hump at 0.5 to 1 hides the whole head), and on ground falling away it stood on its hind
-- paws with the fore paws in the air; across a slope one side sank. On pavement (flat parts) none of it shows.
-- fit() asks the ground under each of the four paws (the rig's toes at rest: tests/lib/IdlePerchRig.luau, the
-- feet point between the hind toes) and returns the attitude of the plane through them and the feet point's height
-- on it: pitch (nose up) about the hind toes' line, roll about the body's centre line, and a feet height that leaves
-- no paw under its own ground (on ground that is not a plane one paw stands a little proud, as a real paw would).
-- A paw whose ground is more than STEP off the feet point's (a kerb taller than a step, a wall, a ledge's drop) is not
-- stood on: it is taken at the feet point's own ground, so the body never rears at a wall or dives over an edge.
-- Pure: the caller passes the ground (the motor world's groundAt; the client's is its terrain and part rays).
-- Interface: PAWS; C; fit(groundAt, x, y, z, yaw) -> (feetY, pitch, roll); paws(x, z, yaw) -> { {x, z} } (hind left,
--   hind right, fore left, fore right: the toes of a level body); offsets(pitch, roll) -> { dy } (their heights over the
--   feet point once tilted); drawnPaws(x, y, z, yaw, pitch, roll) -> { {x, y, z} } (where the drawn toes are);
--   ease(current, target, rate, dt) -> number
-- Conventions: html yaw (forward = (sin yaw, cos yaw), the rig faces -Z); pitch is a rotation about the body's own X
-- (+ lifts the nose), roll about its own Z as CFrame.Angles(pitch, 0, roll) applies it after the yaw (+ lifts the
-- right side). No side effects on require.

local GroundPose = {}

-- the rig's toes at rest, studs from the feet point: hind toes either side of it, fore toes ahead
GroundPose.PAWS = table.freeze({ hindHalf = 0.18, foreHalf = 0.14, fore = 0.585 })

GroundPose.C = table.freeze({
	-- a paw's ground this far above or below the feet point's is not stood on (Client/World/ClientWorld.STEP: the
	-- tallest thing a walking body steps onto)
	step = 0.75,
	maxPitch = 0.85, -- radians (49 degrees, a 1.1 in 1 bank): the steepest the drawn body leans with the ground
	maxRoll = 0.6,
	-- where the paws' ground is asked from: this far over the feet point (a ray from 1.5 over that: a fore paw on a
	-- 1:1 bank 0.6 up is found, the top of a fence beside the body is not)
	lookUp = 0.6,
})

-- The four paws' ground positions for a body whose feet point is at (x, z) heading `yaw`: hind left, hind right,
-- fore left, fore right.
function GroundPose.paws(x: number, z: number, yaw: number): { { number } }
	local P = GroundPose.PAWS
	local fx, fz = math.sin(yaw), math.cos(yaw)
	local rx, rz = -fz, fx -- the body's right (the rig's +X)
	return {
		{ x - rx * P.hindHalf, z - rz * P.hindHalf },
		{ x + rx * P.hindHalf, z + rz * P.hindHalf },
		{ x + fx * P.fore - rx * P.foreHalf, z + fz * P.fore - rz * P.foreHalf },
		{ x + fx * P.fore + rx * P.foreHalf, z + fz * P.fore + rz * P.foreHalf },
	}
end

-- The paws' heights over the feet point once the body is pitched and rolled (same order as paws()). The feet point
-- is the origin; a paw at (sx, 0, -f) in the body's frame goes to Angles(pitch, 0, roll) * (sx, 0, -f).
function GroundPose.offsets(pitch: number, roll: number): { number }
	local P = GroundPose.PAWS
	local sp, cp, sr = math.sin(pitch), math.cos(pitch), math.sin(roll)
	-- y of Rx(pitch) * Rz(roll) * (sx, 0, sz) = sx * sin(roll) * cos(pitch) - sz * sin(pitch)
	local function dy(sx: number, sz: number): number
		return sx * sr * cp - sz * sp
	end
	return {
		dy(-P.hindHalf, 0),
		dy(P.hindHalf, 0),
		dy(-P.foreHalf, -P.fore),
		dy(P.foreHalf, -P.fore),
	}
end

-- Where the paws of a body drawn at feet (x, y, z) heading `yaw`, pitched and rolled, are in the world (same order as
-- paws()): Units.yawCFrame(yaw, feet) * CFrame.Angles(pitch, 0, roll) applied to each toe.
function GroundPose.drawnPaws(x: number, y: number, z: number, yaw: number, pitch: number, roll: number): { { number } }
	local P = GroundPose.PAWS
	local sp, cp, sr, cr = math.sin(pitch), math.cos(pitch), math.sin(roll), math.cos(roll)
	local sy, cy = math.sin(yaw), math.cos(yaw)
	local function at(sx: number, sz: number): { number }
		local lx = sx * cr
		local ly = sx * sr * cp - sz * sp
		local lz = sx * sr * sp + sz * cp
		-- the Roblox yaw is the html yaw + pi (the rig faces -Z): world x = -lx cos yaw - lz sin yaw, z = lx sin yaw - lz cos yaw
		return { x - lx * cy - lz * sy, y + ly, z + lx * sy - lz * cy }
	end
	return {
		at(-P.hindHalf, 0),
		at(P.hindHalf, 0),
		at(-P.foreHalf, -P.fore),
		at(P.foreHalf, -P.fore),
	}
end

-- The pose on the ground under the paws of a body whose feet point is at (x, y, z) heading `yaw`: the feet point's
-- height (no paw under its own ground), the nose-up pitch and the roll (+: right side up). `y` is the ground the
-- caller already stands the feet point on; groundAt(x, z, refY) is asked from refY + its own reach (the motor
-- world's rule).
function GroundPose.fit(
	groundAt: (x: number, z: number, refY: number) -> number,
	x: number,
	y: number,
	z: number,
	yaw: number
): (number, number, number)
	local P, C = GroundPose.PAWS, GroundPose.C
	local at = GroundPose.paws(x, z, yaw)
	local g = table.create(4, y)
	for i, p in at do
		local h = groundAt(p[1], p[2], y + C.lookUp)
		g[i] = if math.abs(h - y) <= C.step then h else y
	end
	-- the plane through the paws: rise per stud ahead (a) and per stud to the right (b)
	local half = (P.hindHalf + P.foreHalf) / 2
	local a = ((g[3] + g[4]) - (g[1] + g[2])) / 2 / P.fore
	local b = ((g[2] + g[4]) - (g[1] + g[3])) / 2 / (2 * half)
	-- the attitude that lays the body's own axes in that plane (yaw, then pitch, then roll: the roll's tangent is
	-- b cos(pitch), or the side paws of a pitched body would sit off it)
	local pitch = math.clamp(math.atan(a), -C.maxPitch, C.maxPitch)
	local roll = math.clamp(math.atan(b * math.cos(pitch)), -C.maxRoll, C.maxRoll)
	-- the feet point as low as it can go with every paw on or over its ground: the plane the (clamped) attitude stands
	-- for through each paw's ground, at the feet point. On a plane that is the plane itself, and the drawn paws
	-- (drawnPaws: turned, so a little nearer the feet point) lie exactly on it
	local ta, tb = math.tan(pitch), math.tan(roll) / math.cos(pitch)
	local ahead = { 0, 0, P.fore, P.fore }
	local right = { -P.hindHalf, P.hindHalf, -P.foreHalf, P.foreHalf }
	local feet = -math.huge
	for i = 1, 4 do
		feet = math.max(feet, g[i] - ahead[i] * ta - right[i] * tb)
	end
	return feet, pitch, roll
end

-- An angle eased toward its target at `rate` per second (exact over any frame time).
function GroundPose.ease(current: number, target: number, rate: number, dt: number): number
	return target + (current - target) * math.exp(-rate * math.max(dt, 0))
end

return GroundPose
