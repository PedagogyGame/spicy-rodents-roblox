--!strict
-- tools/ground/lib/IdleProbe: a squirrel pausing on open ground, through the client's own pipeline (the lead's D56
-- question: does D55's narrow-perch idle misfire on lawns, tucking the paws under a low, flat body?). For a point:
--   * the held squirrel: the real motor (Movement/SquirrelMotor over the town's rail world and the drawn ground)
--     walks a second onto the point and stops; its perch is what Controllers/Squirrel tells the animation layer
--     (Squirrel.modeOf, Squirrel.perchOf: from the route it is on, nil on the ground);
--   * any other squirrel (a computer one, another player's): what Client/Animation/AnimationDriver looks up under a
--     body standing on the ground (Client/World/ClientWorld.perchOn over the same rail world and HollowLayout,
--     Animation/Idle.contextOf);
--   * the layers: Animation/Liveliness (and its Animation/Idle repertoire) and, for the Spicy Rodent,
--     Animation/Creep, through AnimationDriver.heroLayers, for `seconds` of standing, with every action the context
--     allows played in turn; the rig is the Idle clip's first frame as built (tests/lib/IdlePerchRig, the frame
--     AnimationDriver holds on a narrow perch) and the layers are multiplied on as the engine does.
-- What is measured, in the body's own frame over the feet point (studs): the hips' and the chest's height (the
-- body), the lowest toe (paws on or in the ground), and the paws' spread (the mean |x| of the toes: drawn in under
-- the body on a perch).
-- Pure Lune.

local Height = require("@shared/World/Height")
local Data = require("@shared/Data")
local RailWorld = require("@shared/Movement/RailWorld")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local HollowLayout = require("@shared/World/HollowLayout")
local Liveliness = require("@client/Animation/Liveliness")
local Idle = require("@client/Animation/Idle")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local ClientWorld = require("@client/World/ClientWorld")
local Squirrel = require("@client/Controllers/Squirrel")
local Rig = require("@tests/lib/IdlePerchRig")

local IdleProbe = {}

type M3 = { number }
local function mul(a: M3, b: M3): M3
	local c = table.create(9, 0)
	for r = 0, 2 do
		for k = 0, 2 do
			c[r * 3 + k + 1] = a[r * 3 + 1] * b[k + 1] + a[r * 3 + 2] * b[3 + k + 1] + a[r * 3 + 3] * b[6 + k + 1]
		end
	end
	return c
end
local function apply(m: M3, v: { number }): { number }
	return {
		m[1] * v[1] + m[2] * v[2] + m[3] * v[3],
		m[4] * v[1] + m[5] * v[2] + m[6] * v[3],
		m[7] * v[1] + m[8] * v[2] + m[9] * v[3],
	}
end
local function angles(rx: number, ry: number, rz: number): M3
	local cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
	local X = { 1, 0, 0, 0, cx, -sx, 0, sx, cx }
	local Y = { cy, 0, sy, 0, 1, 0, -sy, 0, cy }
	local Z = { cz, -sz, 0, sz, cz, 0, 0, 0, 1 }
	return mul(mul(X, Y), Z)
end
local REST: { [string]: any } = {}
for _, b in Rig do
	REST[b.name] = b
end

-- the rig's bones (joint and segment end, the model's frame, feet point at the origin) under `layers`
function IdleProbe.fk(layers: { [string]: { number } }): { [string]: { joint: { number }, tip: { number } } }
	local W: { [string]: { R: M3, p: { number } } } = {}
	local out = {}
	for _, b in Rig do
		local R, t = b.R, { b.t[1], b.t[2], b.t[3] }
		local l = layers[b.name]
		if l then
			if #l >= 6 then
				local o = apply(R, { l[4], l[5], l[6] })
				t = { t[1] + o[1], t[2] + o[2], t[3] + o[3] }
			end
			R = mul(R, angles(l[1], l[2], l[3]))
		end
		local Rw, p
		if b.parent == nil then
			Rw, p = R, { b.head[1] + t[1], b.head[2] + t[2], b.head[3] + t[3] }
		else
			local P = W[b.parent]
			local ph = REST[b.parent].head
			local d = apply(P.R, { b.head[1] - ph[1], b.head[2] - ph[2], b.head[3] - ph[3] })
			local o = apply(P.R, t)
			Rw, p = mul(P.R, R), { P.p[1] + d[1] + o[1], P.p[2] + d[2] + o[2], P.p[3] + d[3] + o[3] }
		end
		W[b.name] = { R = Rw, p = p }
		local seg = apply(Rw, { b.tail[1] - b.head[1], b.tail[2] - b.head[2], b.tail[3] - b.head[3] })
		out[b.name] = { joint = p, tip = { p[1] + seg[1], p[2] + seg[2], p[3] + seg[3] } }
	end
	return out
end

local TOES = { "FrontL_Toe", "FrontR_Toe", "BackL_Toe", "BackR_Toe" }

export type Body = {
	hipsMin: number, -- the hips' joint, lowest over the pause
	hipsMean: number,
	chestMin: number,
	toeMin: number, -- the lowest toe tip (under 0: into the ground)
	spreadMin: number, -- the toes' mean |x|, least over the pause (drawn in: small)
	spreadMean: number,
}

-- `seconds` of a pause in `context` ("ground", "branch", ...) by `rig`, every action the context allows played in
-- turn, through AnimationDriver.heroLayers; the body's numbers over it
function IdleProbe.pause(context: string?, rig: string, seed: number, seconds: number?): Body
	local st = Liveliness.new(seed, rig)
	local dt = 1 / 60
	local now = 300 + seed % 17
	local narrow = if context then Idle.NARROW[context] or 0 else 0
	local hipsMin, chestMin, toeMin, spreadMin = math.huge, math.huge, math.huge, math.huge
	local hipsSum, spreadSum, n = 0, 0, 0
	local function frames(secs: number)
		for _ = 1, math.floor(secs / dt + 0.5) do
			now += dt
			local mode = if narrow >= 0.5 then "rail" else "ground"
			local sample: Liveliness.Sample = {
				x = 0,
				y = 0,
				z = 0,
				pitch = 0,
				yaw = 0,
				roll = 0,
				speed = 0,
				mode = mode,
				time = now,
				perch = context,
				stance = 1,
			}
			local live = if Liveliness.frame(st, sample, dt) then st else nil
			local W = IdleProbe.fk(AnimationDriver.heroLayers(rig, now, seed, live))
			local hips, chest = W.Hips.joint[2], W.Chest.joint[2]
			local low, spread = math.huge, 0
			for _, toe in TOES do
				low = math.min(low, W[toe].tip[2], W[toe].joint[2])
				spread += math.abs(W[toe].joint[1]) / 4
			end
			hipsMin, chestMin, toeMin = math.min(hipsMin, hips), math.min(chestMin, chest), math.min(toeMin, low)
			spreadMin = math.min(spreadMin, spread)
			hipsSum += hips
			spreadSum += spread
			n += 1
		end
	end
	frames(1.5)
	-- every action the context allows, in turn
	local ctx = context or "ground"
	for _, action in Idle.ACTIONS do
		if Idle.weight(ctx, action, rig) > 0 then
			Idle.play(st.idle, action)
			frames(Idle.LENGTH[action][2] + 0.5)
		end
	end
	frames(seconds or 2)
	return {
		hipsMin = hipsMin,
		hipsMean = hipsSum / n,
		chestMin = chestMin,
		toeMin = toeMin,
		spreadMin = spreadMin,
		spreadMean = spreadSum / n,
	}
end

export type Where = {
	heldRoute: string?, -- the kind of route the held squirrel's motor is on after it stops (nil: the ground)
	heldPerch: string?, -- the context its controller gives the animation layer
	otherKind: string?, -- the route ClientWorld.perchOn finds under another body standing there
	otherPerch: string?, -- the context AnimationDriver gives that body
}

export type World = { rail: any, hollows: any?, groundAt: (x: number, z: number, refY: number) -> number }

function IdleProbe.world(groundAt: (x: number, z: number, refY: number) -> number): World
	local rail = RailWorld.get(Data.default(), Height.at)
	return { rail = rail, hollows = HollowLayout.default(), groundAt = groundAt }
end

-- Where a squirrel that walked a second onto (x, z) heading `yaw` and stopped there pauses: the held one's and any
-- other's context.
function IdleProbe.where(w: World, x: number, z: number, yaw: number): Where
	local rail = w.rail
	local world: any = {
		registry = rail.registry,
		index = rail.index,
		graph = rail.graph,
		trampolines = rail.trampolines,
		groundAt = w.groundAt,
		clamp = Height.worldClamp(),
	}
	local fx, fz = math.sin(yaw), math.cos(yaw)
	local sx, sz = x - fx * 8, z - fz * 8
	local s = SquirrelMotor.new(sx, w.groundAt(sx, sz, Height.at(sx, sz) + 2), sz)
	s.yaw = yaw
	s.tireless = true
	-- (forward for the motor is the camera's: the camera behind the body)
	local inp = SquirrelMotor.idleInput(yaw + math.pi)
	inp.fw = 1
	for i = 1, 60 * 4 do
		inp.fw = if i <= 40 then 1 else 0
		SquirrelMotor.step(s, inp, 1 / 60, world)
	end
	local route = if s.routeId then rail.registry:get(s.routeId) else nil
	local spaceOf = if w.hollows then w.hollows.spaceOf else nil
	local mode = Squirrel.modeOf(s.routeId ~= nil, 0, s.grounded, route ~= nil and route.kind == "trunk")
	local heldPerch =
		Squirrel.perchOf(mode, route, spaceOf ~= nil and s.routeId ~= nil and spaceOf(s.routeId) ~= nil, false)
	local kind, hollow = ClientWorld.perchOn(rail, spaceOf, s.x, s.y, s.z)
	local otherPerch = Idle.contextOf(if kind then "rail" else "ground", kind, hollow)
	return {
		heldRoute = if route then route.kind else nil,
		heldPerch = heldPerch,
		otherKind = kind,
		otherPerch = otherPerch,
		x = s.x,
		z = s.z,
	} :: any
end

return IdleProbe
