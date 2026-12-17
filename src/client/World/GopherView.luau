--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.GopherView
-- The burrow gophers, drawn on this client only (BRIEF_ADDENDUM D53: "i want a gopher or groundhog in the game, npc").
-- The server's brains (Server/Wildlife/GopherService) publish each gopher's leg on ReplicatedStorage.Gophers.<net>#<n>
-- (attributes Net, Index, Leg, Mouth, Spot, From, T0, Speed, Act); this turns the same attributes into the same
-- polyline (Shared/Wildlife/GopherRules.legPoints) and puts a copy of the owner's rig at the point the server time
-- says (place()), facing the way it runs (the rig faces -Z, its feet at its pivot). Nothing per frame comes over the
-- network and nothing here touches what the server or other players see.
-- The rig: the owner's skinned gopher (one MeshPart and its 55 Bones, uploaded as a Model; loaded by the server into
-- ReplicatedStorage.BurrowArt.Gopher). Its four actions are turned here, bone by bone, from his keyframes
-- (Shared/Wildlife/GopherClips: Idle breathing, Chatter, Dig, Run; sample()): Run while it moves (faster legs the faster
-- it goes), the act the server picked at a spot (Idle, Chatter, Dig), Idle curled in the nest. Without the rig (not
-- loaded, or not skinned) a small brown stand-in of a few parts is drawn instead, so the gophers are never missing.
-- Only gophers within GopherRules.C.drawRadius of the camera are posed (at most C.maxDrawn, the nearest); their
-- bones are turned C.poseHz times a second. No collision, no queries (the camera and the bodies pass through).
-- Interface (pure): C; place(layout, state, now) -> Pose?; sample(clip, t) -> { [bone]: {x, y, z, qx, qy, qz, qw} }; clipFor(pose) ->
--   (name, rate)
-- Engine: start(ctx) -> Handle; ctx = { layout: Layout?, folder: Instance? (ReplicatedStorage.Gophers), store:
--   Instance? (ReplicatedStorage.BurrowArt), parent: Instance?, now: (() -> number)? (server time) }
--   Handle = { step(dt), drawn() -> number, rigged() -> boolean, stop() }
-- No side effects on require.

local Import = require("../Import")
local BurrowLayout = Import.shared("World/BurrowLayout") :: typeof(require("../../shared/World/BurrowLayout"))
local GopherRules = Import.shared("Wildlife/GopherRules") :: typeof(require("../../shared/Wildlife/GopherRules"))
local GopherClips = Import.shared("Wildlife/GopherClips") :: typeof(require("../../shared/Wildlife/GopherClips"))

type Layout = typeof(BurrowLayout.new((nil :: any) :: any))
type Clip = { length: number, frames: number, loop: boolean, bones: { [string]: { number } } }

local GopherView = {}

GopherView.C = {
	maxDrawn = 8, -- at most this many posed at once (the nearest to the camera)
	poseHz = 30, -- bone updates a second
	runRef = 12, -- st/s the owner's Run cycle was made for: it plays faster the faster the gopher goes
	runRate = { 0.7, 3.2 }, -- the Run cycle's rate, clamped
	turn = 14, -- 1/s: how fast the drawn heading eases to the leg's
	homeRadius = 60, -- studs: a gopher in its nest is drawn only this near the camera
}

-- what the server published about one gopher
export type State = {
	net: string,
	index: number,
	seed: number,
	leg: string,
	mouth: string,
	spot: number,
	from: { number }?,
	t0: number,
	speed: number,
	act: string,
	points: { { number } }?, -- legPoints, cached by the caller
	length: number?,
}

export type Pose = {
	x: number,
	y: number,
	z: number,
	hx: number, -- level heading (unit)
	hz: number,
	moving: boolean,
	leg: string,
	act: string,
	speed: number,
}

local L = GopherRules.LEG

-- Where the gopher is and what it is doing at server time `now`, from its published leg.
function GopherView.place(layout: Layout, s: State, now: number): Pose?
	local net = layout.network(s.net)
	if net == nil then
		return nil
	end
	local function atSpot(): Pose?
		local m = layout.mouth(s.mouth)
		if m == nil then
			return nil
		end
		local p = m.spots[math.clamp(s.spot, 1, #m.spots)]
		-- facing out, a little to one side by its seed (it looks about the lawn, not at the hole)
		local a = (GopherRules.hash(s.seed, s.spot, 19) - 0.5) * 1.6
		local c, sn = math.cos(a), math.sin(a)
		local hx, hz = m.out.x * c - m.out.z * sn, m.out.x * sn + m.out.z * c
		return { x = p[1], y = p[2], z = p[3], hx = hx, hz = hz, moving = false, leg = L.stay, act = s.act, speed = 0 }
	end
	local function atHome(): Pose
		local q = GopherRules.homeSlot(net.nest, s.index)
		local a = s.index * 2.4 + math.pi * 0.5
		return {
			x = q[1],
			y = q[2],
			z = q[3],
			hx = math.cos(a),
			hz = math.sin(a),
			moving = false,
			leg = L.home,
			act = "Idle",
			speed = 0,
		}
	end
	if s.leg == L.home then
		return atHome()
	end
	if s.leg == L.stay then
		return atSpot()
	end
	local pts = s.points or GopherRules.legPoints(layout, s.leg, s.mouth, s.spot, s.from, s.index)
	local length = s.length or GopherRules.lengthOf(pts)
	local dist = (now - s.t0) * s.speed
	if dist >= length or #pts < 2 then
		-- the leg is over and the next has not arrived yet: where it ends
		if s.leg == L.back then
			return atHome()
		end
		return atSpot()
	end
	local x, y, z, hx, hz = GopherRules.pointAt(pts, dist)
	return { x = x, y = y, z = z, hx = hx, hz = hz, moving = true, leg = s.leg, act = "Run", speed = s.speed }
end

-- the clip to play for a pose, and at what rate
function GopherView.clipFor(p: Pose): (string, number)
	if p.moving then
		local C = GopherView.C
		return "Run", math.clamp(p.speed / C.runRef, C.runRate[1], C.runRate[2])
	end
	if p.leg == L.home then
		return "Idle", 0.8
	end
	return if GopherClips.CLIPS[p.act] then p.act else "Idle", 1
end

-- every moving bone's Transform `t` seconds into a clip (looping; frames blended: position lerped, rotation
-- normalised-lerped the short way round) as {x, y, z, qx, qy, qz, qw} (CFrame.new takes them as they are)
function GopherView.sample(clip: Clip, t: number): { [string]: { number } }
	local out: { [string]: { number } } = {}
	local n = clip.frames
	if n <= 0 then
		return out
	end
	local u = (t % clip.length) / clip.length * (if clip.loop then n else n - 1)
	local i0 = math.floor(u)
	local f = u - i0
	local i1 = if clip.loop then (i0 + 1) % n else math.min(i0 + 1, n - 1)
	i0 = i0 % n
	for bone, v in clip.bones do
		local a, b = i0 * 7, i1 * 7
		local sign = if v[a + 4] * v[b + 4] + v[a + 5] * v[b + 5] + v[a + 6] * v[b + 6] + v[a + 7] * v[b + 7] < 0
			then -1
			else 1
		local q = {}
		for k = 1, 7 do
			local va, vb = v[a + k], v[b + k] * (if k >= 4 then sign else 1)
			q[k] = va + (vb - va) * f
		end
		local len = math.sqrt(q[4] * q[4] + q[5] * q[5] + q[6] * q[6] + q[7] * q[7])
		if len > 1e-9 then
			for k = 4, 7 do
				q[k] /= len
			end
		else
			q[4], q[5], q[6], q[7] = 0, 0, 0, 1
		end
		out[bone] = q
	end
	return out
end

export type Handle = {
	step: (dt: number) -> (),
	drawn: () -> number,
	rigged: () -> boolean,
	stop: () -> (),
}

export type Context = {
	layout: Layout?,
	folder: Instance?,
	store: Instance?,
	parent: Instance?,
	now: (() -> number)?,
}

-- the stand-in: a brown body, a head, two dark eyes (when the owner's rig is not there)
local function standIn(): Model
	local m = Instance.new("Model")
	m.Name = "GopherStandIn"
	local function part(name: string, size: Vector3, at: Vector3, colour: Color3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = Enum.PartType.Ball
		p.Size = size
		p.CFrame = CFrame.new(at)
		p.Color = colour
		p.Material = Enum.Material.SmoothPlastic
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = m
		return p
	end
	local fur = Color3.fromRGB(150, 104, 62)
	local body = part("Body", Vector3.new(1.3, 1.3, 1.3), Vector3.new(0, 0.7, 0.1), fur)
	part("Head", Vector3.new(0.9, 0.9, 0.9), Vector3.new(0, 1.45, -0.35), fur)
	part("Eye.L", Vector3.new(0.14, 0.14, 0.14), Vector3.new(-0.2, 1.6, -0.75), Color3.fromRGB(20, 16, 12))
	part("Eye.R", Vector3.new(0.14, 0.14, 0.14), Vector3.new(0.2, 1.6, -0.75), Color3.fromRGB(20, 16, 12))
	m.PrimaryPart = body
	m.WorldPivot = CFrame.new()
	return m
end

type Drawn = {
	model: Model,
	bones: { [string]: Bone },
	heading: Vector3?,
	clip: string,
	clock: number,
	rig: boolean,
}

function GopherView.start(ctx: Context): Handle
	local C = GopherView.C
	local RunService = game:GetService("RunService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local layout = ctx.layout or BurrowLayout.default()
	local now = ctx.now or function(): number
		return workspace:GetServerTimeNow()
	end

	local local_ = Instance.new("Folder")
	local_.Name = "GophersLocal"
	local_.Parent = ctx.parent or workspace

	local states: { [Instance]: State } = {}
	local drawn: { [Instance]: Drawn } = {}
	local conns: { RBXScriptConnection } = {}
	local rigTemplate: Model? = nil
	local rigged = false
	local poseClock = 0

	local function read(c: Instance)
		local function num(k: string, d: number): number
			local v = c:GetAttribute(k)
			return if type(v) == "number" then v else d
		end
		local function str(k: string, d: string): string
			local v = c:GetAttribute(k)
			return if type(v) == "string" then v else d
		end
		local f = c:GetAttribute("From")
		local s: State = {
			net = str("Net", ""),
			index = num("Index", 0),
			seed = num("Seed", 1),
			leg = str("Leg", L.home),
			mouth = str("Mouth", ""),
			spot = num("Spot", 1),
			from = if typeof(f) == "Vector3" then { f.X, f.Y, f.Z } else nil,
			t0 = num("T0", 0),
			speed = num("Speed", 0),
			act = str("Act", "Idle"),
		}
		if layout and (s.leg == L.out or s.leg == L.back or s.leg == L.hop) then
			s.points = GopherRules.legPoints(layout, s.leg, s.mouth, s.spot, s.from, s.index)
			s.length = GopherRules.lengthOf(s.points :: { { number } })
		end
		states[c] = s
	end

	local function watch(c: Instance)
		read(c)
		table.insert(
			conns,
			c.AttributeChanged:Connect(function()
				read(c)
			end)
		)
	end

	local function folderOf(): Instance?
		return ctx.folder or ReplicatedStorage:FindFirstChild("Gophers")
	end

	local watching: Instance? = nil
	local function attach()
		local f = folderOf()
		if f == nil or f == watching then
			return
		end
		watching = f
		for _, c in (f :: Instance):GetChildren() do
			watch(c)
		end
		table.insert(conns, (f :: Instance).ChildAdded:Connect(watch))
		table.insert(
			conns,
			(f :: Instance).ChildRemoved:Connect(function(c)
				states[c] = nil
				local d = drawn[c]
				if d then
					d.model:Destroy()
					drawn[c] = nil
				end
			end)
		)
	end

	-- the owner's rig, once it is in ReplicatedStorage.BurrowArt (a Model with Bones), else the stand-in
	local function template(): Model
		if rigTemplate == nil then
			local store = ctx.store or ReplicatedStorage:FindFirstChild("BurrowArt")
			local g = if store then store:FindFirstChild("Gopher") else nil
			if g and g:IsA("Model") and g:FindFirstChildWhichIsA("Bone", true) then
				rigTemplate = g :: Model
				rigged = true
			end
		end
		return rigTemplate or standIn()
	end

	local function make(): Drawn
		local t = template()
		local m = if t.Parent == nil and t.Name == "GopherStandIn" then t else t:Clone()
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			end
		end
		local bones: { [string]: Bone } = {}
		for _, d in m:GetDescendants() do
			if d:IsA("Bone") then
				bones[d.Name] = d :: Bone
			end
		end
		m.Parent = local_
		return { model = m, bones = bones, heading = nil, clip = "", clock = 0, rig = rigged }
	end

	local function step(dt: number)
		attach()
		if layout == nil then
			return
		end
		local t = now()
		local cam = workspace.CurrentCamera
		local eye = if cam then cam.CFrame.Position else Vector3.zero
		poseClock += dt
		local pose = poseClock >= 1 / C.poseHz
		local poseDt = poseClock
		if pose then
			poseClock = 0
		end
		-- the nearest within drawRadius
		local near: { { c: Instance, p: Pose, d: number } } = {}
		for c, s in states do
			local p = GopherView.place(layout :: Layout, s, t)
			if p then
				local d = (Vector3.new(p.x, p.y, p.z) - eye).Magnitude
				-- (one curled in its nest is drawn only when the camera is near: it is under the ground)
				local reach = if p.leg == L.home then C.homeRadius else GopherRules.C.drawRadius
				if d <= reach then
					table.insert(near, { c = c, p = p, d = d })
				end
			end
		end
		table.sort(near, function(a, b)
			return a.d < b.d
		end)
		local keep: { [Instance]: boolean } = {}
		for k = 1, math.min(#near, C.maxDrawn) do
			local e = near[k]
			keep[e.c] = true
			local d: Drawn? = drawn[e.c]
			if d and rigged and not d.rig then
				-- the owner's rig arrived after this one was drawn as a stand-in
				d.model:Destroy()
				d = nil
			end
			local dd: Drawn = if d then d else make()
			drawn[e.c] = dd
			local want = Vector3.new(e.p.hx, 0, e.p.hz)
			local h = dd.heading
			if h == nil or want.Magnitude < 1e-3 then
				h = if want.Magnitude > 1e-3 then want.Unit else (h or Vector3.new(0, 0, -1))
			else
				h = (h :: Vector3):Lerp(want, math.clamp(dt * C.turn, 0, 1))
				h = if (h :: Vector3).Magnitude > 1e-3 then (h :: Vector3).Unit else want.Unit
			end
			dd.heading = h
			local at = Vector3.new(e.p.x, e.p.y, e.p.z)
			dd.model:PivotTo(CFrame.lookAt(at, at + (h :: Vector3)))
			if pose and next(dd.bones) then
				local name, rate = GopherView.clipFor(e.p)
				if name ~= dd.clip then
					dd.clip, dd.clock = name, 0
				end
				dd.clock += poseDt * rate
				local clip = GopherClips.CLIPS[name]
				if clip then
					local frames = GopherView.sample(clip, dd.clock)
					for bone, b in dd.bones do
						local q = frames[bone]
						b.Transform = if q
							then CFrame.new(q[1], q[2], q[3], q[4], q[5], q[6], q[7])
							else CFrame.identity
					end
				end
			end
		end
		for c, d in drawn do
			if not keep[c] then
				d.model:Destroy()
				drawn[c] = nil
			end
		end
	end

	local conn = RunService.RenderStepped:Connect(step)
	return {
		step = step,
		drawn = function(): number
			local n = 0
			for _ in drawn do
				n += 1
			end
			return n
		end,
		rigged = function(): boolean
			return rigged
		end,
		stop = function()
			conn:Disconnect()
			for _, c in conns do
				c:Disconnect()
			end
			local_:Destroy()
		end,
	}
end

return GopherView
