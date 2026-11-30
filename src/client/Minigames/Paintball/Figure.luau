--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Minigames.Paintball.Figure
-- THE FIGURE every slot is drawn as (owner D46: "improve the npc charcters graphics in that game"): a rounded
-- person in the town's style (the soft, round townspeople of Shared/Avatar/PeopleLooks: skin and trousers are
-- picked from the same palettes, by slot), kitted out for paintball: a jersey in the team's colour, a padded
-- helmet in a deeper shade of it, a dark goggle mask with a lens across it, and a toy marker HELD in both
-- hands (the right on the grip, the left on the barrel) with a hopper of the team's paint on top. It walks,
-- runs and crouches on jointed legs (thigh, shin, shoe; a two-bone reach from the hip to the foot), so feet
-- step where they land instead of a block sliding over the floor; the body bobs with the stride, leans into a
-- sprint (the marker carried low across the chest) and folds into a squat with the crouch. Tagged out, the
-- marker goes and the right hand goes up. Paint on a body rides on it (World, the splats).
-- THE COST: Figure.COUNT parts a figure (18), all anchored, no collision, no queries, no shadows; ellipsoids
-- are Parts with a SpecialMesh sphere (no MeshPart asset to load). Sixteen figures are 288 parts, moved by
-- World with one BulkMoveTo a frame. The arithmetic is here, pure (no Instances): World asks `layout` for each
-- piece's CFrame in the body's own frame (feet at the origin, looking along -z) and puts the parts there.
-- SIZES follow Body: a standing figure is Body.STAND_TOP tall to the top of the helmet, a fully crouched one
-- comes down to about Body.CROUCH_TOP (the hit shape is Body's capsule, never this drawing).
-- Interface: PARTS (name, shape, size, paint) in drawing order; COUNT; new() -> Gait; step(gait, x, z, dt,
--   sprint) -> speed; layout(gait, c, pitch, sprint, out) -> { [name]: CFrame }; paints(id, team) -> { [paint]:
--   {r, g, b} } (0..255); types Gait, Piece

local Import = require("../../Import")
local Body: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Body)) =
	Import.shared("Minigames/Paintball/Body")
local Contract: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Contract)) =
	Import.shared("Minigames/Paintball/Contract")
local PeopleLooks: typeof(require(game.ReplicatedStorage.Shared.Avatar.PeopleLooks)) =
	Import.shared("Avatar/PeopleLooks")

-- shape: "ball" (a sphere), "ellipsoid" (a sphere mesh stretched to the size), "block", "cylinder" (along X)
-- paint: what it is coloured with (paints below)
export type Piece = { name: string, shape: string, size: { number }, paint: string }

-- The walk as this screen draws it: the stride's phase and the speed it was read at.
export type Gait = {
	phase: number, -- radians round the stride
	speed: number, -- studs/s over the floor, smoothed
	x: number,
	z: number,
	has: boolean, -- a position has been seen
	lean: number, -- the sprint's forward lean, eased
}

local Figure = {}

-- the measures (studs)
local SHOE_H = 0.32 -- the ankle above the floor
local THIGH = 1.25
local SHIN = 1.2
local HIP_Y = SHOE_H + THIGH + SHIN - 0.12 -- 2.65 standing: a leg nearly straight
local HIP_X = 0.36
local SHOULDER_Y = 1.75 -- above the hip
local SHOULDER_X = 0.88
local HEAD_Y = 2.33 -- the head's centre above the hip
local HEAD_D = 1.22
local STRIDE = 3.4 -- studs a full cycle of the stride covers at a walk
local LIFT = 0.42 -- the foot's lift at a walk
local CROUCH_DROP = 1.55 -- how far the hips come down at a full crouch
local CROUCH_LEAN = 0.55 -- and the torso leans forward (radians)
local SPRINT_LEAN = 0.16

Figure.PARTS = table.freeze({
	{ name = "Hips", shape = "ellipsoid", size = { 1.55, 0.85, 1.0 }, paint = "pants" },
	{ name = "Torso", shape = "ellipsoid", size = { 1.85, 2.0, 1.2 }, paint = "team" },
	{ name = "Head", shape = "ball", size = { HEAD_D, HEAD_D, HEAD_D }, paint = "skin" },
	{ name = "Helmet", shape = "ellipsoid", size = { 1.34, 0.95, 1.38 }, paint = "helmet" },
	{ name = "Goggles", shape = "ellipsoid", size = { 1.18, 0.46, 0.5 }, paint = "lens" },
	{ name = "ThighL", shape = "ellipsoid", size = { 0.62, 0.62, THIGH + 0.25 }, paint = "pants" },
	{ name = "ShinL", shape = "ellipsoid", size = { 0.5, 0.5, SHIN + 0.2 }, paint = "pants" },
	{ name = "ShoeL", shape = "ellipsoid", size = { 0.55, 0.38, 0.95 }, paint = "shoe" },
	{ name = "ThighR", shape = "ellipsoid", size = { 0.62, 0.62, THIGH + 0.25 }, paint = "pants" },
	{ name = "ShinR", shape = "ellipsoid", size = { 0.5, 0.5, SHIN + 0.2 }, paint = "pants" },
	{ name = "ShoeR", shape = "ellipsoid", size = { 0.55, 0.38, 0.95 }, paint = "shoe" },
	{ name = "ArmL", shape = "ellipsoid", size = { 0.46, 0.46, 1.0 }, paint = "team" },
	{ name = "ArmR", shape = "ellipsoid", size = { 0.46, 0.46, 1.0 }, paint = "team" },
	{ name = "HandL", shape = "ball", size = { 0.38, 0.38, 0.38 }, paint = "glove" },
	{ name = "HandR", shape = "ball", size = { 0.38, 0.38, 0.38 }, paint = "glove" },
	{ name = "Marker", shape = "block", size = { 0.28, 0.42, 1.25 }, paint = "dark" },
	{ name = "Barrel", shape = "cylinder", size = { 0.9, 0.18, 0.18 }, paint = "dark" },
	{ name = "Hopper", shape = "ball", size = { 0.5, 0.5, 0.5 }, paint = "team" },
} :: { Piece })

Figure.COUNT = #Figure.PARTS

-- the pieces whose length is the arm's reach this frame (World sets their Z size from layout's second result)
Figure.ARMS = table.freeze({ "ArmL", "ArmR" })

function Figure.new(): Gait
	return { phase = 0, speed = 0, x = 0, z = 0, has = false, lean = 0 }
end

-- The feet point moved to (x, z) over dt: the speed read from it (smoothed, so a snapshot's step does not
-- jerk the legs) and the stride's phase moved on by it. Returns the smoothed speed.
function Figure.step(g: Gait, x: number, z: number, dt: number, sprint: boolean): number
	if dt <= 0 then
		return g.speed
	end
	local raw = 0
	if g.has then
		local dx, dz = x - g.x, z - g.z
		raw = math.sqrt(dx * dx + dz * dz) / dt
		if raw > Body.SPRINT * 3 then
			raw = 0 -- a placement (a respawn, a correction): no stride across the building
		end
	end
	g.x, g.z, g.has = x, z, true
	local k = math.min(1, dt * 10)
	g.speed += (raw - g.speed) * k
	if g.speed < 0.3 then
		-- standing: the feet come back together, the shorter way round the stride
		local settle = math.min(1, dt * 6)
		local target = math.floor(g.phase / math.pi + 0.5) * math.pi
		g.phase += (target - g.phase) * settle
	else
		-- a longer stride at a run: the cycle covers more floor
		local stride = STRIDE * (1 + 0.35 * math.clamp((g.speed - Body.WALK) / Body.WALK, 0, 1))
		g.phase = (g.phase + 2 * math.pi * g.speed * dt / stride) % (2 * math.pi)
	end
	g.lean += ((if sprint then SPRINT_LEAN else 0) - g.lean) * math.min(1, dt * 8)
	return g.speed
end

-- Two bones from the hip to the ankle in the leg's own plane (y up, z forward is -z): the knee bends
-- forward. Returns the knee point.
local function knee(hip: Vector3, ankle: Vector3): Vector3
	local d = ankle - hip
	local len = math.clamp(d.Magnitude, 0.05, THIGH + SHIN - 1e-3)
	local dir = d.Unit
	-- the angle at the hip between the line to the ankle and the thigh (law of cosines)
	local cosA = (THIGH * THIGH + len * len - SHIN * SHIN) / (2 * THIGH * len)
	local a = math.acos(math.clamp(cosA, -1, 1))
	-- bend towards -z (forward): turn dir about the leg's side axis (x)
	local side = Vector3.new(1, 0, 0)
	local rotated = CFrame.fromAxisAngle(side, a):VectorToWorldSpace(dir)
	-- of the two ways round, the knee is the one that comes forward
	local other = CFrame.fromAxisAngle(side, -a):VectorToWorldSpace(dir)
	local pick = if rotated.Z < other.Z then rotated else other
	return hip + pick * THIGH
end

-- A segment between two points: its centre and its look along the segment.
local function along(a: Vector3, b: Vector3, up: Vector3?): CFrame
	local mid = (a + b) / 2
	if (b - a).Magnitude < 1e-4 then
		return CFrame.new(mid)
	end
	return CFrame.lookAt(mid, b, up or Vector3.new(0, 1, 0))
end

-- Where every piece is in the body's own frame (feet at the origin, looking along -z), at crouch fraction c,
-- the look's pitch, sprinting or not, out (hand up) or not. The second result is each arm's length.
function Figure.layout(
	g: Gait,
	c: number,
	pitch: number,
	sprint: boolean,
	out: boolean
): ({ [string]: CFrame }, { [string]: number })
	local cf: { [string]: CFrame } = {}
	local lengths: { [string]: number } = {}
	local cc = math.clamp(c, 0, 1)
	local move = if out then 0 else math.clamp(g.speed / Body.WALK, 0, 1.45)
	local swing = math.sin(g.phase)
	-- the hips: down with the crouch, a bob with the stride
	local bob = 0.09 * move * math.abs(math.cos(g.phase))
	local hipY = HIP_Y - CROUCH_DROP * cc - bob - 0.06 * move
	local hip = Vector3.new(0, hipY, 0)
	local lean = CROUCH_LEAN * cc + g.lean
	-- the upper body turns about the hip: lean forward (towards -z) is a turn about +x by -lean
	local upper = CFrame.new(hip) * CFrame.Angles(-lean, 0, 0)
	cf.Hips = CFrame.new(hip + Vector3.new(0, 0.1, 0))
	cf.Torso = upper * CFrame.new(0, 0.95, 0)
	local headAt = upper * CFrame.new(0, HEAD_Y, 0)
	-- the head looks a little with the aim
	local nod = math.clamp(pitch, -0.6, 0.6) * 0.5 + lean * 0.6
	local head = headAt * CFrame.Angles(nod, 0, 0)
	cf.Head = head
	cf.Helmet = head * CFrame.new(0, 0.24, 0.04)
	cf.Goggles = head * CFrame.new(0, 0.05, -0.46)
	-- the legs: each foot swings fore and aft with the stride and lifts on its way forward
	for i, sideName in { "L", "R" } do
		local sx = if i == 1 then -HIP_X else HIP_X
		local s = if i == 1 then swing else -swing
		local lift = if out then 0 else math.max(0, if i == 1 then math.cos(g.phase) else -math.cos(g.phase))
		local reach = 0.5 * STRIDE * 0.5 * move
		-- crouched, the feet stand a little apart and ahead of the hips (a squat)
		local foot = Vector3.new(sx * (1 + 0.35 * cc), SHOE_H + LIFT * move * lift * lift, -s * reach - 0.35 * cc)
		local hipJ = Vector3.new(sx, hipY, 0.05)
		local k = knee(hipJ, foot)
		local side = Vector3.new(1, 0, 0)
		cf["Thigh" .. sideName] = along(hipJ, k, side)
		cf["Shin" .. sideName] = along(k, foot, side)
		-- the shoe flat on the floor, toe forward, rolling a little with the step
		local roll = if out then 0 else 0.35 * s * move
		cf["Shoe" .. sideName] = CFrame.new(foot.X, foot.Y - SHOE_H * 0.45, foot.Z - 0.18) * CFrame.Angles(roll, 0, 0)
	end
	-- the marker: held at the chest along the look; carried low and across while sprinting
	local shoulderL = upper * Vector3.new(-SHOULDER_X, SHOULDER_Y, 0)
	local shoulderR = upper * Vector3.new(SHOULDER_X, SHOULDER_Y, 0)
	local aim = if sprint then -0.95 else math.clamp(pitch, -1.2, 1.2)
	local yawIn = if sprint then 0.6 else 0.08
	local grip = upper * CFrame.new(0.42, SHOULDER_Y - 0.55, -0.55) * CFrame.Angles(aim + lean, yawIn, 0)
	cf.Marker = grip * CFrame.new(0, 0.05, -0.35)
	cf.Barrel = grip * CFrame.new(0, 0.08, -1.3) * CFrame.Angles(0, math.pi / 2, 0)
	cf.Hopper = grip * CFrame.new(0, 0.45, -0.25)
	local handR = (grip * CFrame.new(0, -0.18, 0.05)).Position
	local handL = (grip * CFrame.new(-0.05, -0.05, -1.05)).Position
	if out then
		-- tagged out: the right hand up, the left at the side
		handR = shoulderR + Vector3.new(0.15, 1.85, 0)
		handL = shoulderL + Vector3.new(-0.2, -1.6, -0.1)
	end
	cf.HandR = CFrame.new(handR)
	cf.HandL = CFrame.new(handL)
	cf.ArmR = along(shoulderR, handR, Vector3.new(1, 0, 0))
	cf.ArmL = along(shoulderL, handL, Vector3.new(1, 0, 0))
	lengths.ArmR = (handR - shoulderR).Magnitude + 0.3
	lengths.ArmL = (handL - shoulderL).Magnitude + 0.3
	return cf, lengths
end

local function scaled(c: { number }, k: number): { number }
	return { math.floor(c[1] * k + 0.5), math.floor(c[2] * k + 0.5), math.floor(c[3] * k + 0.5) }
end

-- The colours of slot `id` on `team`: the team's jersey, hopper and a deeper helmet; skin and trousers from
-- the townspeople's palettes (so the match's people are the town's people); a dark marker, shoes and mask
-- with a cool lens. Never green, never a red cross: the team colours are orange and teal (Contract D4).
function Figure.paints(id: number, team: number): { [string]: { number } }
	local t = Contract.TEAMS[team]
	local base = if t then t.color else { 150, 150, 160 }
	local dress = PeopleLooks.dress("townsperson", id * 7 + 3)
	local skin = PeopleLooks.tint(dress, "skin")
	local pants = PeopleLooks.tint(dress, "pants")
	return {
		team = { base[1], base[2], base[3] },
		helmet = scaled(base, 0.62),
		skin = { skin.r, skin.g, skin.b },
		pants = { pants.r, pants.g, pants.b },
		shoe = { 38, 36, 40 },
		glove = { 46, 46, 52 },
		dark = { 52, 56, 64 },
		lens = { 60, 92, 120 },
	}
end

return Figure
