--!strict
-- Owner D56 ("there is a flaw and an issue with the squirrels levelness in the grass"): a squirrel on the ground lies
-- along the ground under its four paws (Shared/Movement/GroundPose, drawn by Movement/SquirrelVisual for the held
-- squirrel and by Client/Animation/AnimationDriver's probe for a computer one), and the server stands computer bodies on
-- the terrain as the boot draws it where that is not World/Height (World/DrawnGround: the D54 dips, the D53 humps).
-- Pinned here: the fit on planes, kerbs, walls and ledges; the drawn squirrel's paws on sloped and bumpy ground at
-- every frame rate, its attitude eased (no step) and level on flat ground, in the air and on rails; the drawn-surface
-- model of tools/ground follows the terrain writers (WorldGen/TerrainBake, WaterTerrain) and the burrow humps; and the
-- measured table (tools/ground/standing.luau): every paw within 0.1 stud of the drawn surface on lawns, painted yards
-- and slopes, the pavement as it was.
local fs = require("@lune/fs")
local Height = require("@shared/World/Height")
local GroundPose = require("@shared/Movement/GroundPose")
local DrawnGround = require("@shared/World/DrawnGround")
local BurrowLayout = require("@shared/World/BurrowLayout")
local WaterSpots = require("@shared/World/WaterSpots")
local RailWorld = require("@shared/Movement/RailWorld")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local SquirrelVisual = require("@shared/Movement/SquirrelVisual")
local Measure = require("../../tools/ground/lib/Measure")

local PAWS = GroundPose.PAWS

-- a motor world with no routes over the given ground
local function open(groundAt: (x: number, z: number, refY: number) -> number): SquirrelMotor.World
	local e = RailWorld.empty()
	return {
		registry = e.registry,
		index = e.index,
		graph = e.graph,
		trampolines = e.trampolines,
		groundAt = groundAt,
	} :: any
end

-- the drawn paws of a visual against a ground: the worst |paw - ground|
local function pawError(v: SquirrelVisual.Visual, yaw: number, ground: (x: number, z: number) -> number): number
	local worst = 0
	for _, p in GroundPose.drawnPaws(v.x, v.y + v.rise, v.z, yaw, v.tilt, v.roll) do
		worst = math.max(worst, math.abs(p[2] - ground(p[1], p[3])))
	end
	return worst
end

return function(t)
	Height.configure(require("../../generated/TerrainExtensions") :: any)
	WaterSpots.reset()
	DrawnGround.reset()

	t.test("fit: on any plane every paw is on it, the feet point on it, pitch and roll the plane's", function()
		for _, slope in { 0, 0.05, 0.3, 0.6 } do
			for k = 0, 11 do
				local dir = k * math.pi / 6 -- the way the plane rises
				local gx, gz = slope * math.sin(dir), slope * math.cos(dir)
				local function plane(x: number, z: number, _refY: number): number
					return 7 + gx * (x - 3) + gz * (z + 2)
				end
				for _, yaw in { 0, 1, 2.5, -2 } do
					local x, z = 3.3, -1.7
					local y = plane(x, z, 0)
					local feet, pitch, roll = GroundPose.fit(plane, x, y, z, yaw)
					t.near(feet, y, 1e-9, `feet on the plane (slope {slope}, dir {k}, yaw {yaw})`)
					for i, p in GroundPose.drawnPaws(x, feet, z, yaw, pitch, roll) do
						t.near(p[2], plane(p[1], p[3], 0), 1e-9, `drawn paw {i} (slope {slope}, yaw {yaw})`)
					end
					-- along the body the pitch is the plane's rise
					local along = gx * math.sin(yaw) + gz * math.cos(yaw)
					t.near(pitch, math.atan(along), 1e-6)
					if slope == 0 then
						t.eq(pitch, 0)
						t.eq(roll, 0)
					end
				end
			end
		end
	end)

	t.test("fit: a kerb is stepped onto, a wall and a ledge are not stood on", function()
		local yaw = 0 -- heading +z: the fore paws at z = 0.585
		local function step(height: number): (x: number, z: number, refY: number) -> number
			return function(_x: number, z: number, _refY: number): number
				return if z > 0.3 then height else 0
			end
		end
		local _, pitch = GroundPose.fit(step(0.2), 0, 0, 0, yaw)
		t.near(pitch, math.atan2(0.2, PAWS.fore), 1e-9, "fore paws up on a kerb")
		for _, h in { 2, -2, 5 } do
			local feet, p, r = GroundPose.fit(step(h), 0, 0, 0, yaw)
			t.eq(feet, 0, `a {h} st face ahead: feet where they are`)
			t.eq(p, 0)
			t.eq(r, 0)
		end
		-- the steepest it leans
		local _, steep = GroundPose.fit(function(_x: number, z: number, _refY: number): number
			return 1.2 * z
		end, 0, 0, 0, yaw)
		t.near(steep, GroundPose.C.maxPitch, 1e-12, "a 1.2 in 1 bank: as steep as it leans")
		-- on ground that is not a plane (a saddle, a crest) no paw is under its own ground
		for _, f in
			{
				function(x: number, z: number): number
					return 1.5 * x * (z - 0.3)
				end,
				function(x: number, z: number): number
					return 0.3 - math.abs(x) * 0.5 - (z - 0.3) ^ 2
				end,
			}
		do
			local function ground(x: number, z: number, _refY: number): number
				return f(x, z)
			end
			for _, yaw2 in { 0, 0.7, 2, -1.3 } do
				local feet, p, r = GroundPose.fit(ground, 0, f(0, 0), 0, yaw2)
				for i, q in GroundPose.drawnPaws(0, feet, 0, yaw2, p, r) do
					-- (the drawn paws turn a little nearer the feet point than where the ground was asked)
					t.truthy(q[2] >= f(q[1], q[3]) - 0.03, `paw {i} {q[2]} under its ground {f(q[1], q[3])}`)
				end
			end
		end
	end)

	t.test("drawn: on rolling ground the paws stay on it at every frame rate, the attitude eased", function()
		local function h(x: number, z: number, _refY: number): number
			return 0.35 * z + 1.2 * math.sin(z / 7) + 0.9 * math.sin(x / 5) + 0.25 * math.sin((x + z) / 2.3)
		end
		local function g(x: number, z: number): number
			return h(x, z, 0)
		end
		for _, hz in { 30, 60, 144 } do
			local w = open(h)
			local s = SquirrelMotor.new(0, h(0, 0, 0), 0)
			s.tireless = true
			local v = SquirrelVisual.new()
			local inp = SquirrelMotor.idleInput(math.pi)
			inp.fw = 1
			local worst, worstStill, maxTurn = 0, 0, 0
			local dt = 1 / hz
			for i = 1, hz * 8 do
				inp.fw = if i > hz * 6 then 0 else 1
				inp.side = if i <= hz * 6 and (i // hz) % 3 == 1 then 1 else 0
				SquirrelMotor.step(s, inp, dt, w)
				local tilt0, roll0 = v.tilt, v.roll
				SquirrelVisual.frame(v, s, w, dt)
				if i > 1 then
					-- eased: the attitude turns at the ground rate at most (12/s of the change asked), never in a step
					maxTurn = math.max(maxTurn, math.abs(v.tilt - tilt0) / dt, math.abs(v.roll - roll0) / dt)
				end
				if i > hz * 0.5 then
					local e = pawError(v, s.yaw, g)
					worst = math.max(worst, e)
					if i > hz * 7 then
						worstStill = math.max(worstStill, e)
					end
				end
			end
			print(
				`      {hz} Hz: running worst paw {worst} st, standing {worstStill} st, attitude rate {maxTurn} rad/s`
			)
			t.truthy(worst < 0.15, `{hz} Hz: a paw {worst} st off the ground while running`)
			t.truthy(worstStill < 0.02, `{hz} Hz: a paw {worstStill} st off the ground standing`)
			t.truthy(maxTurn < 10, `{hz} Hz: the attitude turned {maxTurn} rad/s`)
		end
	end)

	t.test("drawn: flat ground is level and exact; the air is level; the old visual level on rails", function()
		local function flat(_x: number, _z: number, _refY: number): number
			return 4.2
		end
		local w = open(flat)
		local s = SquirrelMotor.new(0, 4.2, 0)
		local v = SquirrelVisual.new()
		local inp = SquirrelMotor.idleInput(math.pi)
		inp.fw = 1
		for _ = 1, 120 do
			SquirrelMotor.step(s, inp, 1 / 60, w)
			SquirrelVisual.frame(v, s, w, 1 / 60)
			t.eq(v.tilt, 0)
			t.eq(v.roll, 0)
			t.eq(v.rise, 0)
			t.eq(v.y, 4.2)
		end
		-- off a slope into the air: the attitude goes back to level
		local function ramp(_x: number, z: number, _refY: number): number
			return 0.4 * z
		end
		w = open(ramp)
		s = SquirrelMotor.new(0, 0, 0)
		v = SquirrelVisual.new()
		inp = SquirrelMotor.idleInput(math.pi)
		inp.fw = 1
		for _ = 1, 60 do
			SquirrelMotor.step(s, inp, 1 / 60, w)
			SquirrelVisual.frame(v, s, w, 1 / 60)
		end
		t.truthy(math.abs(v.tilt) > 0.3, `on the ramp: tilt {v.tilt}`)
		s.grounded = false
		s.vy = 20
		for _ = 1, 30 do
			s.y += 0.3
			SquirrelVisual.frame(v, s, w, 1 / 60)
		end
		t.truthy(math.abs(v.tilt) < 0.01 and math.abs(v.roll) < 0.01, `in the air: tilt {v.tilt} roll {v.roll}`)
		t.near(v.rise, 0, 1e-3)
	end)

	t.test("model: the drawn surface follows the terrain writers (TerrainBake, WaterTerrain)", function()
		-- a column written for any height is drawn at that height (the writers' fill, the engine's rule)
		for _, h in { -3.7, 0, 0.5, 1.99, 2, 2.01, 5.3, 14.39, 19.46, 33.33 } do
			local occ = Measure.column(h, -16, 16)
			t.near(Measure.columnSurface(occ, -16) :: number, h, 1e-9, `column {h}`)
		end
		-- the model is the writers' rule: 4-stud voxels, solid filled to the height less half a voxel
		for _, file in { "src/worldgen/TerrainBake.luau", "src/worldgen/WaterTerrain.luau" } do
			local src = fs.readFile(file)
			t.truthy(string.find(src, "local RES = 4", 1, true) ~= nil, `{file}: RES`)
			t.truthy(string.find(src, "SURFACE_BIAS = RES / 2", 1, true) ~= nil, `{file}: SURFACE_BIAS`)
		end
		t.truthy(
			string.find(fs.readFile("src/worldgen/TerrainBake.luau"), "(hcol[k] - SURFACE_BIAS - yb) / RES", 1, true)
				~= nil,
			"TerrainBake's dry fill"
		)
		t.eq(Measure.RES, 4)
		t.eq(Measure.BIAS, 2)
	end)

	t.test("drawn ground: the humps' tops as the engine's CFrame has them, the dips' beds, else Height", function()
		local layout = BurrowLayout.default()
		t.truthy(layout ~= nil, "the burrows are compiled")
		local boxes = (layout :: any).humpBoxes()
		t.truthy(#boxes > 0, "humps")
		local rnd = Measure.rng(7)
		local checked = 0
		for _, b in boxes do
			for _ = 1, 20 do
				local x = b.cf[1] + rnd(-b.size[1], b.size[1])
				local z = b.cf[3] + rnd(-b.size[3], b.size[3])
				local mine, engine = DrawnGround.boxTop(b, x, z), Measure.boxTop(b, x, z)
				t.eq(mine == nil, engine == nil, `box {b.piece}: covered at {x}, {z}`)
				if mine and engine then
					t.near(mine, engine, 1e-4) -- (Lune's CFrame is single precision)
					checked += 1
				end
			end
		end
		t.truthy(checked > 100, `{checked} points on the humps`)
		local drawn = DrawnGround.new()
		-- on a hump's middle the ground is its top; on a dip's dry bank its bed; elsewhere Height
		local b = boxes[1]
		local top = DrawnGround.boxTop(b, b.cf[1], b.cf[3])
		if top and top > Height.at(b.cf[1], b.cf[3]) + 0.5 then
			t.truthy(drawn.at(b.cf[1], b.cf[3], Height.at(b.cf[1], b.cf[3])) > Height.at(b.cf[1], b.cf[3]) + 0.4)
		end
		local lowered = 0
		for _, s in WaterSpots.spots() do
			local r = s.rect
			for _ = 1, 200 do
				local x, z = rnd(r.minX, r.maxX), rnd(r.minZ, r.maxZ)
				local bed = WaterSpots.carveAt(s, x, z)
				local h = Height.at(x, z)
				local d = drawn.at(x, z, h)
				if bed and bed < h - 0.05 then
					-- (the bed; a hump near the water lifts it a little where one stands over the bed)
					t.truthy(d >= bed - 1e-9 and d < h, `dip at {x}, {z}: {d} for a bed of {bed} under {h}`)
					if math.abs(d - bed) < 1e-9 then
						lowered += 1
					end
				end
			end
		end
		t.truthy(lowered > 50, `{lowered} dip points lowered`)
		t.eq(drawn.at(-3000, -3000, 12.5), 12.5, "nothing there: Height")
	end)

	t.test("measured (tools/ground/standing): every paw on the drawn surface on lawns, yards and slopes", function()
		local w = Measure.world()
		local pave = Measure.pavement()
		local samples = Measure.samples(w, pave, 120)
		local function row(cat: string, who: string)
			local list = samples[cat]
			t.truthy(list ~= nil and #list >= 40, `{cat}: samples`)
			local before = Measure.measure(w, pave, list :: any, who, false)
			local after = Measure.measure(w, pave, list :: any, who, true)
			print(
				string.format(
					"      %-12s %-4s p95 %.3f -> %.3f, into %.3f -> %.3f, tilt %.3f -> %.3f rad",
					cat,
					who,
					before.p95,
					after.p95,
					before.maxInto,
					after.maxInto,
					before.tiltMax,
					after.tiltMax
				)
			)
			return before, after
		end
		for _, cat in { "lawn", "yard paint", "slope" } do
			local before, after = row(cat, "held")
			t.truthy(after.p95 <= 0.1, `{cat}: the held squirrel's worst paw p95 {after.p95}`)
			t.truthy(after.maxInto <= 0.05, `{cat}: a paw {after.maxInto} st into the ground`)
			t.truthy(after.p95 <= before.p95 + 1e-9, `{cat}: no worse than before`)
			local _, ai = row(cat, "ai")
			t.truthy(ai.p95 <= 0.16, `{cat}: a computer squirrel's worst paw p95 {ai.p95}`)
		end
		for _, cat in { "stream bank", "pond bank" } do
			local _, after = row(cat, "held")
			t.truthy(after.maxInto <= 0.05, `{cat}: a paw {after.maxInto} st into the bank`)
		end
		local _, dip = row("pond bank", "ai")
		t.truthy(dip.p95 <= 0.1, `pond bank: a computer squirrel p95 {dip.p95} (stood on Height it floated 2.5)`)
		local _, hump = row("burrow mound", "ai")
		t.truthy(hump.p95 <= 0.5, `burrow mound: a computer squirrel p95 {hump.p95} (on Height it was 5.3 inside)`)
		if pave then
			local before, after = row("pavement", "held")
			t.truthy(after.p95 <= before.p95 + 1e-9 and after.maxInto <= 0.05, "pavement: as it was, or better")
		end
	end)
end
