--!strict
-- D56 line B probe (owner: "there is a flaw and an issue with the squirrels levelness in the grass"): what does the
-- real engine make of the Spicy Rodent's hero body standing still? Builds the body as the game does
-- (Server/Assets/HeroArt.install, then Actors/BodyFactory.build("squirrel", "spicy")), stands its root at HipHeight
-- over a known ground (a Grass terrain slab with its top at y = 0 and, beside it, a pavement Part with its top at
-- y = 0), and reads the bones' animated world heights (Bone.TransformedWorldCFrame) over that ground:
--   * the bind pose (every Transform identity: what a body shows when no clip plays);
--   * every clip loaded through an Animator under an AnimationController (as AnimationDriver's ensureAnimator), what
--     the engine reports for it (Length, the asset's class from AnimationClipProvider, priority, looped), and its pose
--     at several times (TimePosition, one StepAnimations);
--   * the Idle clip held at its first frame (the perch rule, heroIdle);
--   * the D55 stand: the Idle track played as AnimationDriver.heroTracks plays it after a Run, with the client's
--     layers (AnimationDriver.heroLayers: Creep's twitches + Liveliness/Idle) applied after each Animator step exactly
--     as gaitStep's layer() does, for a held body (KinematicPose present: perch "ground") over 40 s of server time;
--   * whether the server's Animator writes Bone.Transform on its own (no StepAnimations), and when (Stepped vs
--     Heartbeat), which is how gaitStep's "after the Animator" assumption reads here.
-- Returns per-bone heights (studs over the ground) so the numbers can be set beside the screenshots.
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/rig_idle_probe.luau --version 1 --place ci \
--     --inject ci.project.json --inject-exclude generated

local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local SP = game:GetService("StarterPlayer")
local RunService = game:GetService("RunService")

local result: { [string]: any } = { suite = "rig_idle_probe", placeVersion = game.PlaceVersion, notes = {} }
local function note(s: string)
	table.insert(result.notes, s)
	print("rig_idle_probe: " .. s)
end

local function r3(x: number): number
	return math.round(x * 1000) / 1000
end

local server = SSS:WaitForChild("Server")
local client = (SP :: any).StarterPlayerScripts.Client
local HeroArt = (require :: any)(server.Assets.HeroArt)
local BodyFactory = (require :: any)(server.Actors.BodyFactory)
local HeroAssets = (require :: any)(RS.Shared.Actors.HeroAssets)

-- the ground: a Grass terrain slab, top at y = 0 (x -64..64), and a pavement Part, top at y = 0 (x 80..120)
workspace.Terrain:FillBlock(CFrame.new(0, -8, 0), Vector3.new(128, 16, 128), Enum.Material.Grass)
local pave = Instance.new("Part")
pave.Anchored = true
pave.Size = Vector3.new(40, 2, 40)
pave.CFrame = CFrame.new(100, -1, 0)
pave.Material = Enum.Material.Concrete
pave.Parent = workspace
task.wait(1)
local function groundAt(x: number, z: number): (number?, string?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain, pave }
	local hit = workspace:Raycast(Vector3.new(x, 20, z), Vector3.new(0, -60, 0), params)
	if hit then
		return hit.Position.Y, `{hit.Instance.ClassName}/{hit.Material.Name}`
	end
	return nil, nil
end
local gT, mT = groundAt(0, 0)
local gP, mP = groundAt(100, 0)
result.ground = { terrain = { y = gT and r3(gT), mat = mT }, part = { y = gP and r3(gP), mat = mP } }

local install = HeroArt.install()
result.install = install
local okBuild, built = pcall(function()
	return BodyFactory.build("squirrel", "spicy", 950)
end)
local body: Model
if okBuild then
	body = built
else
	note(`BodyFactory.build failed ({built}); cloning the rodent rig`)
	body = (RS:FindFirstChild("Assets") :: any).Rigs.rodent:Clone()
end
body.Parent = workspace
local root = body.PrimaryPart :: BasePart
local hip = body:GetAttribute("HipHeight")
result.body = {
	name = body.Name,
	hero = body:GetAttribute("Hero"),
	rigSpec = body:GetAttribute("RigSpec"),
	hipHeight = hip,
	shoulder = body:GetAttribute("ShoulderHeight"),
	species = body:GetAttribute("Species"),
	variant = body:GetAttribute("Variant"),
	root = root.Name,
	rootSize = { r3(root.Size.X), r3(root.Size.Y), r3(root.Size.Z) },
	humanoid = body:FindFirstChildOfClass("Humanoid") ~= nil,
	controller = body:FindFirstChildOfClass("AnimationController") ~= nil,
}
local hipN = if type(hip) == "number" then hip else 0.9
root.Anchored = true
root.CFrame = CFrame.new(0, hipN, 0)
local skin = body:FindFirstChild("SkinRoot") :: BasePart?
if skin then
	result.body.skinRootY = r3(skin.Position.Y)
	result.body.skinRootSize = { r3(skin.Size.X), r3(skin.Size.Y), r3(skin.Size.Z) }
end
local parts = {}
for _, d in body:GetDescendants() do
	if d:IsA("MeshPart") then
		local m = d :: MeshPart
		parts[m.Name] = {
			pos = { r3(m.Position.X), r3(m.Position.Y), r3(m.Position.Z) },
			size = { r3(m.Size.X), r3(m.Size.Y), r3(m.Size.Z) },
			bottom = r3(m.Position.Y - m.Size.Y / 2),
			skinned = (m :: any).HasSkinnedMesh,
		}
	end
end
result.meshParts = parts

local bones: { [string]: Bone } = {}
local boneList: { string } = {}
for _, d in body:GetDescendants() do
	if d:IsA("Bone") then
		bones[d.Name] = d
		table.insert(boneList, d.Name)
	end
end
table.sort(boneList)
result.boneCount = #boneList
local WATCH = {
	"Root",
	"Hips",
	"Spine2",
	"Chest",
	"Neck",
	"Head",
	"Jaw",
	"Tail1",
	"Tail4",
	"Tail8",
	"FrontL_Upper",
	"FrontL_Foot",
	"FrontL_Toe",
	"FrontR_Toe",
	"BackL_Upper",
	"BackL_Foot",
	"BackL_Toe",
	"BackR_Toe",
}
-- heights of the watched bones over the ground (y = 0), and where the head is ahead of the hips (body length)
local function pose(): { [string]: number }
	local out: { [string]: number } = {}
	for _, name in WATCH do
		local b = bones[name]
		if b then
			out[name] = r3(b.TransformedWorldCFrame.Position.Y)
		end
	end
	local h, hd = bones.Hips, bones.Head
	if h and hd then
		local a, c = h.TransformedWorldCFrame.Position, hd.TransformedWorldCFrame.Position
		out.headAheadOfHips = r3(Vector3.new(c.X - a.X, 0, c.Z - a.Z).Magnitude)
	end
	return out
end
local function resetBones()
	for _, b in bones do
		b.Transform = CFrame.identity
	end
end
resetBones()
result.bind = pose()
-- the bind pose's local rest (Bone.CFrame) of the watched bones, for comparison with the Blender rest
local rest = {}
for _, name in WATCH do
	local b = bones[name]
	if b then
		local p = b.WorldCFrame.Position
		local rx, ry, rz = b.CFrame:ToOrientation()
		rest[name] = {
			parent = b.Parent and b.Parent.Name,
			world = { r3(p.X), r3(p.Y), r3(p.Z) },
			rot = { r3(rx), r3(ry), r3(rz) },
		}
	end
end
result.rest = rest

-- the Animator, as AnimationDriver.ensureAnimator makes it
local host: Instance = body:FindFirstChildOfClass("Humanoid")
	or body:FindFirstChildOfClass("AnimationController")
	or (function()
		local ac = Instance.new("AnimationController")
		ac.Parent = body
		return ac
	end)()
local animator = host:FindFirstChildOfClass("Animator") or Instance.new("Animator")
animator.Parent = host

-- 1. does the server Animator write Bone.Transform on its own, and in which phase?
do
	local idleClip = HeroAssets.CLIPS.squirrel.Idle
	local anim = Instance.new("Animation")
	anim.AnimationId = idleClip.id
	local t = animator:LoadAnimation(anim)
	local waited = 0
	while t.Length <= 0 and waited < 10 do
		waited += task.wait(0.1)
	end
	t.Looped = true
	t:Play(0)
	local seen = { stepped = 0, heartbeat = 0, frames = 0 }
	local last = bones.Spine2 and bones.Spine2.Transform or CFrame.identity
	local c1 = RunService.Stepped:Connect(function()
		local now = bones.Spine2.Transform
		if now ~= last then
			seen.stepped += 1
			last = now
		end
	end)
	local c2 = RunService.Heartbeat:Connect(function()
		seen.frames += 1
		local now = bones.Spine2.Transform
		if now ~= last then
			seen.heartbeat += 1
			last = now
		end
	end)
	task.wait(1)
	c1:Disconnect()
	c2:Disconnect()
	result.serverAnimatorAuto = seen
	t:Stop(0)
	t:Destroy()
	resetBones()
end

-- 2. every clip: what the engine says of it, and its pose at a few times
local AnimationClipProvider = game:GetService("AnimationClipProvider")
local clips: { [string]: any } = {}
local tracks: { [string]: AnimationTrack } = {}
for name, clip in HeroAssets.CLIPS.squirrel do
	local rec: { [string]: any } = { id = clip.id, declaredLength = clip.length }
	local okClip, asset = pcall(function()
		return AnimationClipProvider:GetAnimationClipAsync(clip.id)
	end)
	if okClip and asset then
		rec.assetClass = asset.ClassName
		rec.assetPriority = tostring((asset :: any).Priority)
		rec.assetLoop = (asset :: any).Loop
		if asset:IsA("KeyframeSequence") then
			local ks = asset :: KeyframeSequence
			rec.keyframes = #ks:GetKeyframes()
			local first = ks:GetKeyframes()[1]
			if first then
				local tops = {}
				for _, p in first:GetChildren() do
					table.insert(tops, p.Name)
					for _, q in p:GetChildren() do
						table.insert(tops, p.Name .. "/" .. q.Name)
					end
				end
				rec.firstKeyTop = tops
				local n = 0
				for _, d in first:GetDescendants() do
					if d:IsA("Pose") then
						n += 1
					end
				end
				rec.posesInFirstKey = n
			end
		end
	else
		rec.assetError = tostring(asset)
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = clip.id
	local okLoad, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	rec.loaded = okLoad
	if not okLoad then
		rec.loadError = tostring(track)
		clips[name] = rec
		continue
	end
	local t = track :: AnimationTrack
	local waited = 0
	while t.Length <= 0 and waited < 10 do
		waited += task.wait(0.1)
	end
	rec.waited = r3(waited)
	rec.length = r3(t.Length)
	rec.trackPriority = tostring(t.Priority)
	rec.trackLooped = t.Looped
	t.Priority = Enum.AnimationPriority.Movement -- what AnimationDriver's track() sets on a hero clip
	t.Looped = clip.loop
	tracks[name] = t
	local samples = {}
	if t.Length > 0 then
		for _, f in { 0, 0.25, 0.5, 0.75 } do
			resetBones()
			t:Play(0, 1, 0)
			t.TimePosition = f * t.Length
			local okStep, err = pcall(function()
				(animator :: any):StepAnimations(0)
			end)
			if not okStep then
				rec.stepError = tostring(err)
			end
			samples[tostring(f)] = pose()
			t:Stop(0)
			pcall(function()
				(animator :: any):StepAnimations(0)
			end)
		end
	end
	rec.samples = samples
	clips[name] = rec
end
result.clips = clips
resetBones()

-- 3. the D55 stand, as the client draws a held body that stops on open ground after a run
local okDriver, AnimationDriver = pcall(function()
	return (require :: any)(client.Animation.AnimationDriver)
end)
local okLive, Liveliness = pcall(function()
	return (require :: any)(client.Animation.Liveliness)
end)
if not okDriver or not okLive then
	note(`client modules did not load: {AnimationDriver} / {Liveliness}`)
else
	local run, idle = tracks.Run, tracks.Idle
	local function stand(label: string, rig: string, perch: string?, seconds: number, layersOn: boolean)
		resetBones()
		for _, tr in tracks do
			tr:Stop(0)
		end
		pcall(function()
			(animator :: any):StepAnimations(0)
		end)
		local trackSet: { [string]: any } = { Run = run, Idle = idle }
		local current: string? = nil
		local seed = AnimationDriver.creepSeed(body.Name)
		local live = Liveliness.new(seed, rig)
		local base: { [Bone]: CFrame } = {}
		local wrote: { [Bone]: CFrame } = {}
		local dt = 1 / 60
		local t0 = workspace:GetServerTimeNow()
		local mins: { [string]: number } = {}
		local maxs: { [string]: number } = {}
		local worst: { [string]: any } = {}
		local timeline = {}
		local kin = { moveSpeed = 0, cadence = 0, climb = 0, mode = "ground", stalk = false, perch = perch }
		local frames = math.floor(seconds / dt)
		for i = 0, frames do
			local clock = t0 + i * dt
			local speed = if i * dt < 1 then 12 else 0
			local want = if speed > 0 then "Run" else "Idle"
			local tr = trackSet[want]
			local rate = if want == "Idle"
				then AnimationDriver.heroIdle(tr.TimePosition, tr.Length, AnimationDriver.perched(perch))
				else AnimationDriver.heroRate("Run", speed, nil, tr.Length, nil, false)
			current = AnimationDriver.heroTracks(trackSet, current, want, tr, true, rate, 0);
			(animator :: any):StepAnimations(dt)
			if layersOn then
				local sample = AnimationDriver.liveSample(
					root.CFrame,
					speed,
					"ground",
					kin,
					clock,
					false,
					perch,
					idle.WeightCurrent
				)
				local L = if Liveliness.frame(live, sample, dt) then live else nil
				for name, r in AnimationDriver.heroLayers(rig, clock, seed, L, nil) do
					local bone = bones[name]
					if bone then
						local now = bone.Transform
						local b = if wrote[bone] == now then base[bone] else now
						local out = b * (CFrame.new(r[4] or 0, r[5] or 0, r[6] or 0) * CFrame.Angles(r[1], r[2], r[3]))
						base[bone], wrote[bone] = b, out
						bone.Transform = out
					end
				end
			end
			if i * dt >= 1.5 then
				local p = pose()
				for k, v in p do
					if mins[k] == nil or v < mins[k] then
						mins[k] = v
						worst[k] = r3(i * dt)
					end
					if maxs[k] == nil or v > maxs[k] then
						maxs[k] = v
					end
				end
				if i % 30 == 0 then
					table.insert(timeline, {
						t = r3(i * dt),
						hips = p.Hips,
						chest = p.Chest,
						head = p.Head,
						tail8 = p.Tail8,
						toeFL = p.FrontL_Toe,
						toeBL = p.BackL_Toe,
						idleW = r3(idle.WeightCurrent),
						action = live.idle and (live.idle :: any).action or nil,
					})
				end
			end
		end
		result[label] = { min = mins, max = maxs, minAt = worst, timeline = timeline }
	end
	if run and idle then
		local okA, errA = pcall(stand, "standClipOnly", "rodent", "ground", 8, false)
		if not okA then
			note(`standClipOnly: {errA}`)
		end
		local okB, errB = pcall(stand, "standRodentD55", "rodent", "ground", 40, true)
		if not okB then
			note(`standRodentD55: {errB}`)
		end
		local okC, errC = pcall(stand, "standRodentWire", "rodent", "wire", 8, true)
		if not okC then
			note(`standRodentWire: {errC}`)
		end
	else
		note("Run or Idle did not load: no stand")
	end
end
body:Destroy()
result.ok = true
return result
