--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Rides.BalloonView
-- The hot air balloon ride as this client sees it (owner D48; two balloons on one loop). Nothing is sent and nothing
-- here is replicated: both balloons are drawn from the shared clock (Shared/Rides/Balloon: t =
-- workspace:GetServerTimeNow() - ReplicatedStorage's BalloonEpoch attribute), as the sky lift's cabins are, so the
-- baskets agree with the server's places without a pose stream.
--   * Balloons: Workspace.Expansion.Balloon.BalloonTemplate (tools/bake/balloon: the art's pieces, swapped for the
--     uploaded Model's by Server/Assets/BalloonArt, or the greybox) is cloned twice into a local folder
--     Workspace.BalloonView and placed from Balloon.pose(b, t) with the pilot (Rides/BalloonPeople, at the pilot's
--     socket, facing its way). Every part of everything drawn this frame (balloons, pilots, birds) moves in ONE
--     workspace:BulkMoveTo. A balloon further than DRAW_RANGE from the camera is taken out of the world; past
--     NEAR_RANGE it is moved only every FAR_PERIOD. Nothing of it is queried or touched; its Collide parts (the
--     basket, the tanks, the envelope: the art's collision) are solid only while it stands landed, so nobody walks
--     through a landed basket and nobody is carried off standing on one.
--   * The burner: while Balloon.burning(b, t) its Flame shows, its Glow light is on and the pilot's arm is up; each
--     burn starts with a short whoosh (Shared/Rides/SkyLiftSounds' "Air Chuff 2": a library sound already used, no
--     upload) heard within SOUND_RANGE.
--   * Riders: every body in Workspace.Bodies whose Ride attribute is a balloon's ("balloon<b>/<k>") has its root put
--     on that place of the local basket each frame, in the render step before the camera (standing: its pivot its
--     own standing height over the socket, facing the socket's way: the side places look out over the sides).
--   * Attendants: one at each station's pad (Balloon.attendantSpot), idle, drawn within ATTENDANT_RANGE.
--   * The station prompts (Server/Rides/BalloonService's): for this player's own rider in a balloon landed at a
--     station before lift-off the prompt there reads "Step off the balloon" and shows; a full balloon's prompt is
--     hidden from everyone else (the prompt's Full attribute). Local overrides only: the server checks every press.
--   * Birds (Rides/BalloonBirds): only while this player rides and the balloon is in the air, at most one flock of
--     Workspace.Expansion.Balloon.BirdTemplate clones alive (anchored; no collide, query or touch), destroyed when it
--     has passed. The wings beat about their shoulders (each wing's Hinge attribute, a point in the template's Frame:
--     a positive turn about +Z lifts the +X wing's tip, the -X wing turns the other way).
--   * The camera: seatModel(b, k) is a Model holding just that place's spot with its EyeSocket (CameraRig's
--     vehicleFirst looks for the first EyeSocket in the model it is given); balloonModel(b) / cabinModel(b) is the
--     whole balloon for the outside view.
--   * Words: hudFor(b, t, to) gives the HUD's title and hint ("Ballooning to <station>", the seconds left).
-- The clock is smoothed like the sky lift's (SkyLiftView.advance). The render step runs at RenderPriority.Camera - 2.
-- Interface: start(opts?) -> stop; frame(dt); clock() -> t?; seatModel(b, k) -> Model?; balloonModel(b) -> Model?;
--   cabinModel(b) (the same); rideOf(body) -> (b?, k?); hudFor(b, t, to) -> title, hint, secs (pure); title(name)
--   -> string (pure); BOARD_LINE; DRAW_RANGE, NEAR_RANGE, FAR_PERIOD, SOUND_RANGE, ATTENDANT_RANGE, BIND, FOLDER

local Import = require("../Import")
local Balloon = Import.shared("Rides/Balloon") :: typeof(require("../../shared/Rides/Balloon"))
local BalloonBirds = Import.shared("Rides/BalloonBirds") :: typeof(require("../../shared/Rides/BalloonBirds"))
local BalloonPeople = Import.shared("Rides/BalloonPeople") :: typeof(require("../../shared/Rides/BalloonPeople"))
local SkyLiftSounds = Import.shared("Rides/SkyLiftSounds") :: typeof(require("../../shared/Rides/SkyLiftSounds"))
local SkyLiftView = require("./SkyLiftView")

local BalloonView = {}

BalloonView.BIND = "BalloonView"
BalloonView.FOLDER = "BalloonView"
BalloonView.DRAW_RANGE = 1800 -- studs from the camera: a balloon further off is not drawn
BalloonView.NEAR_RANGE = 450 -- within this a balloon moves every frame; beyond it every FAR_PERIOD
BalloonView.FAR_PERIOD = 0.1
BalloonView.SOUND_RANGE = 160
BalloonView.ATTENDANT_RANGE = 320
BalloonView.SCAN_PERIOD = 0.5 -- riders and attendants
BalloonView.PROMPT_PERIOD = 0.25
BalloonView.FLAME_SHOWN = 0.15 -- the flame's transparency while it burns
BalloonView.WHOOSH = "SkyLift.DoorsOpen" -- Air Chuff 2: a short pneumatic burst (SkyLiftSounds.CUES)
BalloonView.WHOOSH_VOLUME = 0.45
BalloonView.STEP_OFF = "Step off the balloon"
BalloonView.CLOSE = 3 -- seconds before lift-off the prompt goes (Server/Rides/BalloonService.BOARD_CLOSE; a spec)
BalloonView.BOARD_LINE = "In the balloon. Move the mouse to look around. V: outside view."

-- (the shared modules' exported types do not cross the Import shim)
type Flock = any
type FigurePart = {
	name: string,
	size: { number },
	at: { number },
	pitch: number?,
	roll: number?,
	color: { r: number, g: number, b: number },
	shape: string?,
	material: string?,
}
type Piece = { part: BasePart, offset: CFrame }
type Drawn = {
	model: Model,
	pieces: { Piece },
	solid: { BasePart }, -- its Collide parts
	landed: boolean,
	seats: { [number]: Model },
	flame: BasePart?,
	glow: PointLight?,
	sound: Sound?,
	arm: { { part: BasePart, down: CFrame, up: CFrame } },
	burning: boolean,
	shown: boolean,
	movedAt: number?,
}
type Bird = { model: Model, parts: { Piece }, wings: { { part: BasePart, hinge: CFrame, rest: CFrame, side: number } } }
type Flight = { key: string, flocks: { Flock }, flock: Flock?, birds: { Bird } }
type State = {
	alive: boolean,
	opts: { [string]: any },
	t: number?,
	folder: Folder?,
	balloons: { [number]: Drawn },
	attendants: { [number]: Model },
	riders: { [Model]: number }, -- body -> its pivot over its feet (ActorService.groundOffset's measure)
	scanAcc: number,
	promptAcc: number,
	parts: { BasePart },
	cframes: { CFrame },
	flight: Flight?,
	actions: { [ProximityPrompt]: string },
}

local state: State? = nil

-- "NORTH PARK" -> "North Park"
function BalloonView.title(name: string): string
	local words = {}
	for w in string.gmatch(string.lower(name), "%S+") do
		table.insert(words, string.upper(string.sub(w, 1, 1)) .. string.sub(w, 2))
	end
	return table.concat(words, " ")
end

-- The HUD while riding balloon b to station `to` at t: the title and the hint, and the seconds left (to lift-off
-- while landed, to touchdown while flying).
function BalloonView.hudFor(b: number, t: number, to: number?): (string, string, number)
	local _, dest, liftT, landT = Balloon.ride(b, t)
	local station = Balloon.STATIONS[to or dest] or Balloon.STATIONS[dest]
	local name = BalloonView.title(station.name)
	if t < liftT then
		local secs = math.max(0, math.ceil(liftT - t))
		return `Balloon to {name}`,
			`Lifts off in {secs} s. To step off: E at the attendant. Move the mouse to look around. V: outside view.`,
			secs
	end
	local secs = math.max(0, math.ceil(landT - t))
	return `Ballooning to {name}`, `Move the mouse to look around. V: outside view. {secs} s left`, secs
end

function BalloonView.clock(): number?
	return if state then state.t else nil
end

function BalloonView.balloonModel(b: number): Model?
	local d = state and state.balloons[b]
	return if d then d.model else nil
end
BalloonView.cabinModel = BalloonView.balloonModel

function BalloonView.seatModel(b: number, k: number): Model?
	local d = state and state.balloons[b]
	return if d then d.seats[k] else nil
end

function BalloonView.rideOf(body: Instance?): (number?, number?)
	if body == nil then
		return nil, nil
	end
	return Balloon.parseRide(body:GetAttribute("Ride"))
end

local function quiet(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
end

local function figurePart(spec: FigurePart, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = spec.name
	if spec.shape == "Ball" then
		p.Shape = Enum.PartType.Ball
	elseif spec.shape == "Cylinder" then
		p.Shape = Enum.PartType.Cylinder
	end
	p.Size = Vector3.new(spec.size[1], spec.size[2], spec.size[3])
	p.Color = Color3.new(spec.color.r, spec.color.g, spec.color.b)
	p.Material = if spec.material then (Enum.Material :: any)[spec.material] else Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = spec.name == "Torso"
	quiet(p)
	p.Parent = parent
	return p
end

local function specFrame(spec: FigurePart): CFrame
	return CFrame.new(spec.at[1], spec.at[2], spec.at[3]) * CFrame.Angles(spec.pitch or 0, 0, spec.roll or 0)
end

local function templateFolder(): Instance?
	local exp = workspace:FindFirstChild("Expansion")
	return exp and exp:FindFirstChild("Balloon")
end

local function draw(b: number, template: Model): Drawn
	local model = template:Clone()
	model.Name = `Balloon{b}`
	model:SetAttribute("Template", nil)
	model:SetAttribute("Balloon", b)
	local origin = model:FindFirstChild("Origin") :: BasePart?
	local base = if origin then origin.CFrame else CFrame.new()
	local inv = base:Inverse()
	local d: Drawn = {
		model = model,
		pieces = {},
		solid = {},
		landed = false,
		seats = {},
		flame = nil,
		glow = nil,
		sound = nil,
		arm = {},
		burning = false,
		shown = false,
		movedAt = nil,
	}
	for k = 1, Balloon.SEATS do
		local spot = model:FindFirstChild(`Spot{k}`, true)
		if spot and spot:IsA("BasePart") then
			local seat = Instance.new("Model")
			seat.Name = `Seat{k}`
			seat.Parent = model
			spot.Parent = seat
			d.seats[k] = seat
		end
	end
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			quiet(p)
			table.insert(d.pieces, { part = p, offset = inv * p.CFrame })
			if p:GetAttribute("Collide") == true then
				table.insert(d.solid, p)
			end
		end
	end
	local flame = model:FindFirstChild("Flame", true)
	if flame and flame:IsA("BasePart") then
		d.flame = flame
		flame.Transparency = 1
		local glow = flame:FindFirstChildOfClass("PointLight")
		if glow then
			glow.Enabled = false
			d.glow = glow
		end
	end
	-- the pilot
	-- (the figure's face is its +Z; the socket's LookVector is its -Z: half a turn between them)
	local pilotAt = Balloon.sockets().pilot
	local pilotBase = CFrame.new(pilotAt[1], pilotAt[2], pilotAt[3]) * CFrame.Angles(0, pilotAt[4] + math.pi, 0)
	local pilot = Instance.new("Model")
	pilot.Name = "Pilot"
	pilot.Parent = model
	for _, spec in BalloonPeople.figure("pilot", b) do
		local part = figurePart(spec, pilot)
		local offset = pilotBase * specFrame(spec)
		table.insert(d.pieces, { part = part, offset = offset })
		if spec.name == "ArmR" or spec.name == "HandR" then
			table.insert(d.arm, { part = part, down = offset, up = pilotBase * specFrame(BalloonPeople.armUp(spec)) })
		end
	end
	-- the burner's whoosh
	local holder = origin or model.PrimaryPart
	local id = SkyLiftSounds.CUES[BalloonView.WHOOSH]
	if holder and id then
		local snd = Instance.new("Sound")
		snd.Name = "Whoosh"
		snd.SoundId = id
		snd.Volume = BalloonView.WHOOSH_VOLUME
		snd.RollOffMaxDistance = BalloonView.SOUND_RANGE
		snd.RollOffMinDistance = 12
		snd.Parent = holder
		d.sound = snd
	end
	model.Parent = nil
	return d
end

local function setup(s: State): boolean
	local folder = templateFolder()
	local template = folder and folder:FindFirstChild("BalloonTemplate")
	if template == nil or not template:IsA("Model") then
		return false
	end
	local f = Instance.new("Folder")
	f.Name = BalloonView.FOLDER
	f.Parent = workspace
	s.folder = f
	for b = 1, Balloon.BALLOONS do
		s.balloons[b] = draw(b, template :: Model)
	end
	-- the attendants: one at each pad, facing the basket
	for i in Balloon.STATIONS do
		local x, y, z, yaw = Balloon.attendantSpot(i)
		local m = Instance.new("Model")
		m.Name = `Attendant_{Balloon.STATIONS[i].id}`
		local base = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0)
		for _, spec in BalloonPeople.figure("attendant", 10 + i) do
			local p = figurePart(spec, m)
			p.CFrame = base * specFrame(spec)
		end
		s.attendants[i] = m
	end
	return true
end

local function localBody(): Model?
	local player = game:GetService("Players").LocalPlayer
	return player and player.Character
end

local function scan(s: State, camPos: Vector3)
	-- riders: bodies with a balloon's Ride attribute
	local bodies = workspace:FindFirstChild("Bodies")
	local seen: { [Model]: boolean } = {}
	if bodies then
		for _, body in bodies:GetChildren() do
			if body:IsA("Model") and Balloon.parseRide(body:GetAttribute("Ride")) ~= nil then
				seen[body] = true
				if s.riders[body] == nil then
					local ok, cf, size = pcall(function()
						return body:GetBoundingBox()
					end)
					local off = 3
					if ok and cf and size then
						off = body:GetPivot().Y - ((cf :: CFrame).Y - (size :: Vector3).Y / 2)
					end
					s.riders[body] = if off > 0 and off < 10 then off else 3
				end
			end
		end
	end
	for body in s.riders do
		if not seen[body] then
			s.riders[body] = nil
		end
	end
	-- attendants within reach
	for i, m in s.attendants do
		local x, y, z = Balloon.attendantSpot(i)
		local near = (Vector3.new(x, y, z) - camPos).Magnitude <= BalloonView.ATTENDANT_RANGE
		local want: Instance? = if near then s.folder else nil
		if m.Parent ~= want then
			m.Parent = want
		end
	end
end

local function prompts(s: State, t: number)
	local posts = workspace:FindFirstChild("BalloonService")
	if posts == nil then
		return
	end
	local myB = nil :: number?
	local body = localBody()
	if body then
		myB = Balloon.parseRide(body:GetAttribute("Ride"))
	end
	local myStation = if myB then Balloon.stationAt(myB, t) else nil
	local canStep = myB ~= nil and (Balloon.toLiftOff(myB, t) or 0) > BalloonView.CLOSE
	for _, post in posts:GetChildren() do
		local p = post:FindFirstChild("BalloonPrompt")
		if p and p:IsA("ProximityPrompt") then
			if s.actions[p] == nil then
				s.actions[p] = p.ActionText
			end
			local station = p:GetAttribute("BalloonStation")
			local enabled, action
			if myB ~= nil then
				-- my own balloon, landed here before lift-off: step off; every other prompt: nothing for a rider
				enabled = station == myStation and canStep
				action = if enabled then BalloonView.STEP_OFF else s.actions[p]
			else
				-- the server's rule from the clock (a balloon landed here, not about to go) and its word on the seats
				local b = if type(station) == "number" then Balloon.landedAt(station, t) else nil
				enabled = b ~= nil
					and (Balloon.toLiftOff(b, t) or 0) > BalloonView.CLOSE
					and p:GetAttribute("Full") ~= true
				action = s.actions[p]
			end
			if p.Enabled ~= enabled then
				p.Enabled = enabled
			end
			if p.ActionText ~= action then
				p.ActionText = action
			end
		end
	end
end

local function birdOf(template: Model, parent: Instance): Bird
	local m = template:Clone()
	m.Name = "Bird"
	local frame = template:GetAttribute("Frame")
	local body = m.PrimaryPart
	local base = if typeof(frame) == "CFrame" then frame elseif body then body.CFrame else CFrame.new()
	local inv = base:Inverse()
	local bird: Bird = { model = m, parts = {}, wings = {} }
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			quiet(p)
			p.CastShadow = false
			local offset = inv * p.CFrame
			local hinge = p:GetAttribute("Hinge")
			if typeof(hinge) == "Vector3" then
				local h = CFrame.new(hinge)
				table.insert(
					bird.wings,
					{ part = p, hinge = h, rest = h:Inverse() * offset, side = if hinge.X >= 0 then 1 else -1 }
				)
			else
				table.insert(bird.parts, { part = p, offset = offset })
			end
		end
	end
	m.Parent = parent
	return bird
end

local function dropFlock(s: State)
	local fl = s.flight
	if fl then
		for _, bird in fl.birds do
			bird.model:Destroy()
		end
		fl.birds = {}
		fl.flock = nil
	end
end

-- The birds round the local rider's balloon (at most one flock), their parts and frames added to this frame's move.
local function birds(s: State, t: number, parts: { BasePart }, cframes: { CFrame })
	local body = localBody()
	local b = if body then Balloon.parseRide(body:GetAttribute("Ride")) else nil
	if b == nil or Balloon.stationAt(b, t) ~= nil then
		dropFlock(s)
		return
	end
	local _, _, liftT, landT = Balloon.ride(b, t)
	local key = `{b}:{math.floor(liftT * 10 + 0.5)}`
	local fl = s.flight
	if fl == nil or fl.key ~= key then
		dropFlock(s)
		fl = {
			key = key,
			flocks = BalloonBirds.schedule(BalloonBirds.seedFor(b, liftT), liftT, landT),
			flock = nil,
			birds = {},
		}
		s.flight = fl
	end
	local flight = fl :: Flight
	local flock = BalloonBirds.at(flight.flocks, t)
	if flock ~= flight.flock then
		dropFlock(s)
		flight.flock = flock
		local folder = templateFolder()
		local template = folder and folder:FindFirstChild("BirdTemplate")
		if flock and template and template:IsA("Model") and s.folder then
			for _ = 1, flock.count do
				table.insert(flight.birds, birdOf(template, s.folder))
			end
		end
	end
	if flock == nil then
		return
	end
	local x, y, z = Balloon.pose(b, t)
	for j, bird in flight.birds do
		local dx, dy, dz, yaw = BalloonBirds.bird(flock, j, t)
		local cf = CFrame.new(x + dx, y + dy, z + dz) * CFrame.Angles(0, yaw, 0)
		for _, piece in bird.parts do
			table.insert(parts, piece.part)
			table.insert(cframes, cf * piece.offset)
		end
		local a = BalloonBirds.wing(flock, j, t)
		for _, w in bird.wings do
			table.insert(parts, w.part)
			table.insert(cframes, cf * w.hinge * CFrame.Angles(0, 0, w.side * a) * w.rest)
		end
	end
end

function BalloonView.frame(dt: number)
	local s = state
	if s == nil or not s.alive then
		return
	end
	local rs = game:GetService("ReplicatedStorage")
	local epoch = rs:GetAttribute(Balloon.EPOCH_ATTRIBUTE)
	if type(epoch) ~= "number" then
		return
	end
	if s.folder == nil and not setup(s) then
		return -- (the template has not streamed in yet)
	end
	local target = Balloon.clock(workspace:GetServerTimeNow(), epoch)
	local t = SkyLiftView.advance(s.t, dt, target)
	s.t = t
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.zero
	s.scanAcc += dt
	if s.scanAcc >= BalloonView.SCAN_PERIOD then
		s.scanAcc = 0
		scan(s, camPos)
	end
	s.promptAcc += dt
	if s.promptAcc >= BalloonView.PROMPT_PERIOD then
		s.promptAcc = 0
		prompts(s, t)
	end
	local parts, cframes = s.parts, s.cframes
	table.clear(parts)
	table.clear(cframes)
	local poses: { [number]: CFrame } = {}
	for b, d in s.balloons do
		local x, y, z, yaw, pitch, roll = Balloon.pose(b, t)
		local cf = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, roll)
		poses[b] = cf
		local dist = (Vector3.new(x, y, z) - camPos).Magnitude
		local show = dist <= BalloonView.DRAW_RANGE
		if show ~= d.shown then
			d.shown = show
			d.model.Parent = if show then s.folder else nil
			d.movedAt = nil
			d.landed = false
			for _, p in d.solid do
				p.CanCollide = false
			end
		end
		if not show then
			continue
		end
		-- solid while it stands landed (no one carried off on it; no one walking through it)
		local landed = Balloon.stationAt(b, t) ~= nil
		if landed ~= d.landed then
			d.landed = landed
			for _, p in d.solid do
				p.CanCollide = landed
			end
		end
		local burning = Balloon.burning(b, t)
		if burning ~= d.burning then
			d.burning = burning
			if d.flame then
				d.flame.Transparency = if burning then BalloonView.FLAME_SHOWN else 1
			end
			if d.glow then
				d.glow.Enabled = burning
			end
			for _, a in d.arm do
				for _, piece in d.pieces do
					if piece.part == a.part then
						piece.offset = if burning then a.up else a.down
					end
				end
			end
			if burning and d.sound and dist <= BalloonView.SOUND_RANGE then
				d.sound:Play()
			end
			d.movedAt = nil
		end
		local due = dist <= BalloonView.NEAR_RANGE
			or d.movedAt == nil
			or t - (d.movedAt :: number) >= BalloonView.FAR_PERIOD
			or t < (d.movedAt :: number)
		if due then
			d.movedAt = t
			for _, piece in d.pieces do
				table.insert(parts, piece.part)
				table.insert(cframes, cf * piece.offset)
			end
		end
	end
	birds(s, t, parts, cframes)
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	-- the riders on their places of the baskets just drawn
	local sockets = Balloon.sockets().riders
	for body, offset in s.riders do
		local b, k = Balloon.parseRide(body:GetAttribute("Ride"))
		local root = body.PrimaryPart
		local cf = b and poses[b]
		if root and cf and k and body.Parent ~= nil then
			local p = sockets[k]
			-- (the socket's frame: its LookVector, a body's front, the way the place faces)
			root.CFrame = cf * CFrame.new(p[1], p[2] + offset, p[3]) * CFrame.Angles(0, p[4], 0)
		end
	end
end

function BalloonView.start(opts: { [string]: any }?): () -> ()
	if state then
		state.alive = false
	end
	local s: State = {
		alive = true,
		opts = opts or {},
		t = nil,
		folder = nil,
		balloons = {},
		attendants = {},
		riders = {},
		scanAcc = BalloonView.SCAN_PERIOD,
		promptAcc = BalloonView.PROMPT_PERIOD,
		parts = {},
		cframes = {},
		flight = nil,
		actions = {},
	}
	state = s
	local bound = s.opts.bind ~= false
	if bound then
		game:GetService("RunService")
			:BindToRenderStep(BalloonView.BIND, Enum.RenderPriority.Camera.Value - 2, BalloonView.frame)
	end
	return function()
		s.alive = false
		if bound then
			game:GetService("RunService"):UnbindFromRenderStep(BalloonView.BIND)
		end
		dropFlock(s)
		if s.folder then
			s.folder:Destroy()
		end
		for _, d in s.balloons do
			d.model:Destroy()
		end
		if state == s then
			state = nil
		end
	end
end

return BalloonView
