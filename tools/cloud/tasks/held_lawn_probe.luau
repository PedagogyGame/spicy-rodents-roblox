--!strict
-- D56 (owner: "the squirrels levelness in the grass"): the HELD Spicy Rodent through the client's own frame, in the real
-- engine, on a lawn and on pavement, standing still and running. The client-only paths a server probe never runs:
--   * Controllers/Squirrel (the motor, SquirrelVisual, BranchNookClient's draw) writing the root's CFrame each render
--     frame through Controllers/BodyDriver (its anti-gravity force; physics carries the unanchored body between frames);
--   * Animation/AnimationDriver on the real hero body: visualRoot/applyOffset rewriting the Root bone's CFrame from the
--     baseC0 it captured when the body arrived, the clip choice (Idle / Run), the Animator, and the Creep/Liveliness/
--     Idle layers written onto the bones after it (gaitStep's layer());
--   * the hand-over: the body first stands as a computer's body (root anchored, the driver's ground probe and fix),
--     then is held (KinematicPose: the carried fix sheds at KIN_RATE).
-- A Luau Execution server cannot bind render steps, so before anything requires them this task rewrites two lines of
-- each module's Source: BodyDriver's BindToRenderStep and AnimationDriver's RenderStepped/Stepped connections go to the
-- task's own frame loop, which calls them in the client's order: the render step (BodyDriver's step, then
-- AnimationDriver's step), the drawn frame measured, then the Animator (StepAnimations) and the Stepped layers, then a
-- physics step (Heartbeat). Nothing else of the game's code is changed.
-- The ground: the town is removed, a flat Grass terrain is written by WorldGen/TerrainBake at height 0 (the town yards'
-- own voxels: the top voxel y -4..0 half full) and a Concrete plate stands on it with its top at 0.225 (a sidewalk).
-- Reported per phase (lawn/pavement x computer, held still, running, stopped): the root over the terrain-only ray, the
-- client's ground (ClientWorld.groundAt), the Root bone's world height, the drawn soles (the lowest toe or foot bone),
-- the hips, the Root bone's CFrame offset (applyOffset) and the playing clip.
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/held_lawn_probe.luau --version <v> --place ci

local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local SP = game:GetService("StarterPlayer")
local RunService = game:GetService("RunService")

local server = SSS:WaitForChild("Server")
local client = (SP :: any).StarterPlayerScripts.Client
local result: { [string]: any } = { suite = "held_lawn_probe", placeVersion = game.PlaceVersion, notes = {} }
local function note(s: string)
	table.insert(result.notes, s)
	print("held_lawn_probe: " .. s)
end
local function r3(x: number?): number?
	return if x == nil then nil else math.round(x * 1000) / 1000
end

-- the render-step hooks the patched modules call
local binds: { [string]: (number) -> () } = {}
local renders: { (number) -> () } = {}
local steppeds: { (number, number) -> () } = {}
local function conn(list: { any }, fn: any): any
	table.insert(list, fn)
	return {
		Disconnect = function()
			local i = table.find(list, fn)
			if i then
				table.remove(list, i)
			end
		end,
	}
end
-- selene: allow(global_usage)
_G.D56 = {
	bind = function(name: string, fn: (number) -> ())
		binds[name] = fn
	end,
	unbind = function(name: string)
		binds[name] = nil
	end,
	render = function(fn: (number) -> ()): any
		return conn(renders, fn)
	end,
	stepped = function(fn: (number, number) -> ()): any
		return conn(steppeds, fn)
	end,
}
local function patch(module: ModuleScript, from: string, to: string)
	local src = (module :: any).Source :: string
	local i, j = string.find(src, from, 1, true)
	if i == nil then
		error(`patch: "{from}" not in {module:GetFullName()}`)
	end
	(module :: any).Source = string.sub(src, 1, i - 1) .. to .. string.sub(src, (j :: number) + 1)
end
local bodyDriverModule = client.Controllers.BodyDriver
patch(
	bodyDriverModule,
	"RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value - 2, function(dt: number)",
	"(_G :: any).D56.bind(name, function(dt: number)"
)
patch(bodyDriverModule, "RunService:UnbindFromRenderStep(name)", "(_G :: any).D56.unbind(name)")
local driverModule = client.Animation.AnimationDriver
patch(driverModule, "RunService.RenderStepped:Connect(step),", "(_G :: any).D56.render(step),")
patch(driverModule, "RunService.Stepped:Connect(gaitStep),", "(_G :: any).D56.stepped(gaitStep),")

-- the flat ground: nothing but a lawn and one sidewalk plate on it
local function flatGround()
	for _, c in workspace:GetChildren() do
		if not c:IsA("Terrain") and not c:IsA("Camera") and c.Name ~= "Bodies" then
			pcall(function()
				c:Destroy()
			end)
		end
	end
	local TerrainBake = (require :: any)(server.WorldGen.TerrainBake)
	TerrainBake.write(workspace.Terrain, {
		rect = { minX = -160, maxX = 480, minZ = -160, maxZ = 160 },
		heightAt = function(_x: number, _z: number): number
			return 0
		end,
		materialAt = function(): Enum.Material
			return Enum.Material.Grass
		end,
		yieldEvery = 1,
	})
	local pave = Instance.new("Part")
	pave.Name = "Sidewalk"
	pave.Anchored = true
	pave.Material = Enum.Material.Concrete
	pave.Size = Vector3.new(120, 0.4, 60)
	pave.CFrame = CFrame.new(360, 0.025, 0)
	pave.Parent = workspace
	task.wait(1)
end

-- the town's own ground: the boot terrain as Boot/Game writes it (lawns, yards' paint, the burrows' humps), the Town
local function townGround()
	local worldGen = server.WorldGen;
	(require :: any)(worldGen.WorldTerrain).write(workspace.Terrain)
	pcall(function()
		(require :: any)(worldGen.WaterTerrain).write(workspace.Terrain)
	end)
	pcall(function()
		local BurrowService = (require :: any)(server.World.BurrowService)
		BurrowService.dig(workspace.Terrain, (require :: any)(RS.Shared.World.BurrowLayout).default())
	end)
	local editor = workspace:FindFirstChild("EditorGround")
	if editor then
		editor:Destroy()
	end
	task.wait(2)
end

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }
terrainOnly.IgnoreWater = true
local function terrainRay(x: number, z: number): number?
	local hit = workspace:Raycast(Vector3.new(x, 20, z), Vector3.new(0, -60, 0), terrainOnly)
	return if hit then hit.Position.Y else nil
end

-- the engine's Bone.Transform read back (gaitStep's layer() compares what it wrote with what it reads)
do
	local p = Instance.new("Part")
	p.Anchored = true
	p.Parent = workspace
	local b = Instance.new("Bone")
	b.Parent = p
	local wrote = CFrame.new(0.01, -0.037, 0.003) * CFrame.Angles(0.031, -0.012, 0.047)
	b.Transform = wrote
	result.boneTransformReadsBack = b.Transform == wrote
	b.CFrame = CFrame.new(0, -0.9, 0)
	result.boneCFrameReadsBack = b.CFrame == CFrame.new(0, -0.9, 0)
	p:Destroy()
end

local HeroArt = (require :: any)(server.Assets.HeroArt)
local BodyFactory = (require :: any)(server.Actors.BodyFactory)
result.install = HeroArt.install()
local ClientWorld = (require :: any)(client.World.ClientWorld)
local Squirrel = (require :: any)(client.Controllers.Squirrel)
local AnimationDriver = (require :: any)(client.Animation.AnimationDriver)
local KinematicPose = (require :: any)(client.Controllers.KinematicPose)

local folder = Instance.new("Folder")
folder.Name = "Bodies"
folder.Parent = workspace
local world = ClientWorld.get()
world.ignore({ folder })
-- the routes: on in the town (the real rail world, built in the background as on a client), off on the flat ground
local realRail = world.rail
local railsOn = true
local w: any = world
w.rail = function(): any
	return if railsOn then realRail() else nil
end
-- (groundAt: as Client/Main starts it, the foot guard's ground is the motor's own)
local driver = AnimationDriver.start({ container = folder, groundAt = world.groundAt })
local okGuard, FootGuard = pcall(function(): any
	return (require :: any)(client.Animation.FootGuard)
end)
-- a sink laid on the drawn pose from outside, after the Animator and the layers (the live client's sink, whatever
-- makes it, is in the bones' drawn pose): the foot guard must bring the paws back onto the ground
local sinkBy = 0

-- the fake input: what the keys say this frame
local keys = { fw = 0, yaw = 0 }
local input = {
	sample = function(_self: any, _cameraYaw: number): any
		return {
			fw = keys.fw,
			side = 0,
			up = 0,
			sprint = false,
			focus = false,
			cameraYaw = keys.yaw,
			leap = false,
			drop = false,
			grab = false,
			choose = 0,
			pounce = false,
			trick = false,
			jump = false,
			interact = false,
			toggleView = false,
			nightVision = false,
			handbrake = false,
		}
	end,
	flush = function() end,
	stop = function() end,
	lastInputAt = 0,
}

local function bonesOf(body: Model): { [string]: Bone }
	local out: { [string]: Bone } = {}
	for _, d in body:GetDescendants() do
		if d:IsA("Bone") then
			out[d.Name] = d
		end
	end
	return out
end

local function animatorOf(body: Model): Animator?
	local host = body:FindFirstChildOfClass("AnimationController")
	return if host then host:FindFirstChildOfClass("Animator") else nil
end

-- one drawn frame's numbers
local function measure(body: Model, bones: { [string]: Bone }): { [string]: any }
	local root = body.PrimaryPart :: BasePart
	local p = root.Position
	local tr = terrainRay(p.X, p.Z)
	local ground = world.groundAt(p.X, p.Z, p.Y - 0.9)
	local soles = math.huge
	for name, b in bones do
		if string.match(name, "_Toe$") or string.match(name, "_Foot$") then
			soles = math.min(soles, b.TransformedWorldCFrame.Position.Y)
		end
	end
	local rb = bones.Root
	local clips = {}
	local animator = animatorOf(body)
	if animator then
		for _, t in animator:GetPlayingAnimationTracks() do
			if t.WeightCurrent > 0.5 then
				table.insert(clips, t.Animation and t.Animation.AnimationId or "?")
			end
		end
	end
	local kin = KinematicPose.get(body)
	return {
		x = p.X,
		rootY = p.Y,
		terrainRay = tr,
		ground = ground,
		rootBoneY = if rb then rb.TransformedWorldCFrame.Position.Y else nil,
		rootBoneOffsetY = if rb then rb.CFrame.Position.Y else nil,
		rootBoneTransformY = if rb then rb.Transform.Position.Y else nil,
		hipsY = if bones.Hips then bones.Hips.TransformedWorldCFrame.Position.Y else nil,
		soles = soles,
		speed = if kin then kin.moveSpeed else nil,
		mode = if kin then kin.mode else nil,
		anchored = root.Anchored,
		clips = #clips,
		guardOffset = if okGuard and FootGuard.of(body) then FootGuard.of(body).offset else nil,
		guardRaw = if okGuard and FootGuard.of(body) then FootGuard.of(body).raw else nil,
	}
end

-- the client's frame, in its order; `onFrame` is given every drawn frame's numbers
local function frames(seconds: number, body: Model, bones: { [string]: Bone }, onFrame: (any) -> ())
	local t = 0
	while t < seconds do
		local dt = RunService.Heartbeat:Wait()
		t += dt
		local root = body.PrimaryPart :: BasePart
		-- the camera behind the body, as the game's orbit camera
		workspace.CurrentCamera.CFrame = CFrame.lookAt(root.Position + Vector3.new(-8, 3, 10), root.Position)
		for _, fn in binds do
			fn(dt)
		end
		for _, fn in renders do
			fn(dt)
		end
		onFrame(measure(body, bones))
		local animator = animatorOf(body)
		if animator then
			(animator :: any):StepAnimations(dt)
		end
		for _, fn in steppeds do
			fn(t, dt)
		end
		local rb = bones.Root
		if sinkBy ~= 0 and rb then
			local up = (rb.Parent :: BasePart).CFrame.Rotation * rb.CFrame.Rotation
			rb.Transform = CFrame.new(up:VectorToObjectSpace(Vector3.new(0, -sinkBy, 0))) * rb.Transform
		end
	end
end

-- a phase's summary: means and extremes of the drawn heights over the terrain-only ray (or the plate's top)
local function summary(rows: { any }, top: number?): { [string]: any }
	local n = #rows
	if n == 0 then
		return { n = 0 }
	end
	local acc: { [string]: number } = { root = 0, rootBone = 0, soles = 0, hips = 0, ground = 0 }
	local lo: { [string]: number } = { root = math.huge, soles = math.huge, rootBone = math.huge }
	local hi: { [string]: number } = { root = -math.huge, soles = -math.huge, rootBone = -math.huge }
	local speed = 0
	local guard = 0
	local modes: { [string]: number } = {}
	for _, r in rows do
		local m = tostring(r.mode)
		modes[m] = (modes[m] or 0) + 1
		local g = top or r.terrainRay or 0
		local vals: { [string]: number } = {
			root = r.rootY - g,
			rootBone = (r.rootBoneY or 0) - g,
			soles = r.soles - g,
			hips = (r.hipsY or 0) - g,
			ground = r.ground - g,
		}
		for k, v in vals do
			acc[k] += v / n
		end
		for k in lo do
			lo[k] = math.min(lo[k], vals[k])
			hi[k] = math.max(hi[k], vals[k])
		end
		speed += (r.speed or 0) / n
		guard += (r.guardOffset or 0) / n
	end
	local last = rows[n]
	return {
		n = n,
		meanOverGround = {
			root = r3(acc.root),
			rootBone = r3(acc.rootBone),
			soles = r3(acc.soles),
			hips = r3(acc.hips),
			clientGround = r3(acc.ground),
		},
		range = {
			root = { r3(lo.root), r3(hi.root) },
			rootBone = { r3(lo.rootBone), r3(hi.rootBone) },
			soles = { r3(lo.soles), r3(hi.soles) },
		},
		meanSpeed = r3(speed),
		guardOffset = r3(guard),
		guardRawLast = r3(rows[n].guardRaw),
		modes = (function(): string
			local parts = {}
			for k, v in modes do
				table.insert(parts, `{k}:{v}`)
			end
			table.sort(parts)
			return table.concat(parts, ",")
		end)(),
		last = {
			rootBoneOffsetY = r3(last.rootBoneOffsetY),
			rootBoneTransformY = r3(last.rootBoneTransformY),
			mode = last.mode,
			clips = last.clips,
		},
	}
end

local function run(
	label: string,
	x0: number,
	z0: number,
	top: number?,
	index: number,
	short: boolean?
): { [string]: any }
	local body = BodyFactory.build("squirrel", "spicy", index)
	local root = body.PrimaryPart :: BasePart
	local hip = body:GetAttribute("HipHeight") :: number
	local feet = top or world.groundAt(x0, z0, (terrainRay(x0, z0) or 0) + 1) or 0
	body:PivotTo(CFrame.new(x0, feet + hip, z0))
	root.Anchored = true
	body.Parent = folder
	local bones = bonesOf(body)
	local out: { [string]: any } = {
		hip = hip,
		rootBoneParent = if bones.Root and bones.Root.Parent then bones.Root.Parent.Name else nil,
		rootBoneRest = if bones.Root then r3(bones.Root.CFrame.Position.Y) else nil,
	}
	local rows: { any } = {}
	local function collect(r: any)
		table.insert(rows, r)
	end
	-- a computer's body for a second (anchored, the driver's ground probe and fix)
	frames(if short then 0.6 else 1.2, body, bones, collect)
	out.computer = summary(rows, top)
	-- held (the hand-over: unanchored, the controller and the motor)
	root.Anchored = false
	keys.fw = 0
	if not short then
		keys.yaw = -math.pi / 2 -- (camera yaw -90 degrees: forward is +X)
	end
	local stop = Squirrel.start(body, { snapshot = { yaw = 0, vx = 0, vz = 0 }, holdSeconds = 0 }, {}, {
		world = world,
		input = input,
		variant = "spicy",
	})
	rows = {}
	frames(if short then 2 else 3, body, bones, collect)
	out.heldStill = summary(rows, top)
	rows = {}
	keys.fw = 1
	frames(1.2, body, bones, collect)
	out.running = summary(rows, top)
	rows = {}
	keys.fw = 0
	frames(0.6, body, bones, function() end)
	frames(if short then 3 else 6, body, bones, collect)
	out.stopped = summary(rows, top)
	if short then
		stop()
		body:Destroy()
		note(
			`{label}: still {out.heldStill.meanOverGround.soles}, running {out.running.meanOverGround.soles}, stopped {out.stopped.meanOverGround.soles} (modes {out.stopped.modes})`
		)
		return out
	end
	rows = {}
	keys.fw, keys.yaw = 1, math.pi / 2
	frames(1.2, body, bones, collect)
	out.runningBack = summary(rows, top)
	rows = {}
	keys.fw = 0
	frames(0.6, body, bones, function() end)
	frames(4, body, bones, collect)
	out.stoppedAgain = summary(rows, top)
	-- the live client's sink laid on the drawn pose: the foot guard raises the drawn body back onto the ground
	if okGuard then
		sinkBy = 0.68
		frames(3, body, bones, function() end)
		rows = {}
		frames(2, body, bones, collect)
		out.sunkGuarded = summary(rows, top)
		sinkBy = 0
		frames(3, body, bones, function() end)
		rows = {}
		frames(2, body, bones, collect)
		out.sinkGone = summary(rows, top)
	end
	stop()
	body:Destroy()
	note(
		`{label}: still {out.heldStill.meanOverGround.soles}, running {out.running.meanOverGround.soles}, stopped {out.stopped.meanOverGround.soles} (drawn soles over the ground)`
	)
	return out
end

-- the town first: the held body on real lawns, yards and parks, with the routes (Data's), stood, run and stopped
local okTown, townErr = pcall(townGround :: any)
if not okTown then
	note(`town ground: {townErr}`)
end
local waited = 0
while realRail() == nil and waited < 120 do
	waited += task.wait(0.5)
end
result.railReady = realRail() ~= nil
result.town = {}
local SPOTS: { { any } } = {
	{ "yard", -83.88, -125.425 },
	{ "yard", -94.214, -94.111 },
	{ "yard", -97.279, -100.701 },
	{ "yard", -130.648, 224.46 },
	{ "lawn", 1775.487, 761.419 },
	{ "park", 139.982, 811.856 },
	{ "cemetery", 822.68, 1016.579 },
	{ "estate", -174.091, -1064.846 },
	{ "estate", 321.432, -1123.933 },
	{ "sidewalk", -30.25, -208.069 },
}
for i, spot in SPOTS do
	keys.yaw = (i * 1.7) % (2 * math.pi)
	local ok, out = pcall(run, `{spot[1]} {spot[2]},{spot[3]}`, spot[2], spot[3], nil, 970 + i, true)
	table.insert(result.town, if ok then { spot = spot, out = out } else { spot = spot, error = tostring(out) })
end

-- then the flat ground, no routes
railsOn = false
flatGround()
local okLawn, lawn = pcall(run, "lawn", 0, 0, nil, 961)
result.lawn = if okLawn then lawn else { error = tostring(lawn) }
local okPave, paved = pcall(run, "pavement", 330, 0, 0.225, 962)
result.pavement = if okPave then paved else { error = tostring(paved) }
driver.stop()
result.ok = okLawn and okPave
return result
