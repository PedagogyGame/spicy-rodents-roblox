--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Rides.BalloonView
-- The hot air balloon ride as this client sees it (owner D48; two balloons on one loop). Nothing is sent and nothing
-- here is replicated: both balloons are drawn from the shared clock (Shared/Rides/Balloon: t =
-- workspace:GetServerTimeNow() - ReplicatedStorage's BalloonEpoch attribute), as the sky lift's cabins are, so the
-- baskets agree with the server's places without a pose stream.
--   * Balloons: Workspace.Expansion.Balloon.BalloonTemplate (tools/bake/balloon: the art's pieces, swapped for the
--     uploaded Model's by Server/Assets/BalloonArt, or the greybox) is cloned twice into a local folder
--     Workspace.BalloonView with the pilot (Rides/BalloonPeople, at the pilot's socket, facing its way). Its parts
--     are in two groups (BalloonRig.groupOf: the bake's Group attribute, else the piece's name): the envelope's,
--     placed on BalloonRig's envelope frame, and the rest (the basket, the burner, the wires, the flame, the pilot,
--     the riders' spots) on its basket frame: the envelope sways slowly and breathes (its Breathe parts resized about
--     the mouth, only near and only when it has changed), the basket swings under it a little late, the wires stay on
--     the mouth's hem, the touchdown nods (Shared/Rides/BalloonRig, the third amendment). Every part of everything
--     drawn this frame (balloons, pilots, birds) moves in ONE workspace:BulkMoveTo. A balloon further than DRAW_RANGE from
--     the camera is taken out of the world; past NEAR_RANGE it is moved only every FAR_PERIOD and neither breathes
--     nor flickers. Nothing of it is queried or touched; its Collide parts (the basket, the tanks, the envelope: the
--     art's collision) are solid only while it stands landed, so nobody walks through a landed basket and nobody is
--     carried off standing on one. The model carries CameraLift / CameraMinZoom / CameraMaxZoom (Client/Camera/
--     CameraRig's outside view: the focus half way up it, far enough back to frame the whole balloon).
--   * The burner (BalloonRig.flame, light): in bursts, the flame resized from its foot at the jets and flickering,
--     its Glow light (GLOW_BRIGHTNESS within GLOW_RANGE) following the burst (the pilot lights' PILOT_LIGHT between
--     bursts in the air), the pilot's arm up on the valve's grip while it burns; at night the envelope glows from
--     outside: a GlowSkin (a Neon copy of the art's envelope just outside it, on the envelope's frame, breathing with
--     it; no shadow, no collide, query or touch) at BalloonRig.skin(light, night(Lighting.ClockTime)) transparency
--     (1 by day: not drawn);
--     each burst starts with a short whoosh (Shared/Rides/SkyLiftSounds' "Air Chuff 2": a library sound already
--     used, no upload) heard within SOUND_RANGE.
--   * Riders: every body in Workspace.Bodies whose Ride attribute is a balloon's ("balloon<b>/<k>") has its root put
--     on that place of the local basket each frame, in the render step before the camera (standing: its pivot its
--     own standing height over the socket, facing the socket's way: the side places look out over the sides).
--   * Attendants: one at each station's pad (Balloon.attendantSpot), idle, drawn within ATTENDANT_RANGE.
--   * The station prompts (Server/Rides/BalloonService's): for this player's own rider in a balloon landed at a
--     station before lift-off the prompt there reads "Step off the balloon" and shows; a full balloon's prompt is
--     hidden from everyone else (the prompt's Full attribute). Local overrides only: the server checks every press.
--   * Birds (Rides/BalloonBirds): only while this player rides and the balloon is in the air, at most one flock of
--     Workspace.Expansion.Balloon.BirdTemplate clones alive (anchored; no collide, query or touch), destroyed when it
--     has passed. Flocks fly only while the balloon is high (the leg's cruise: from the climb's end to the descent's
--     start), come in from far off, pass and go far off again, faded in and out at their ends (BalloonBirds.shown:
--     the parts' Transparency, written only while it changes). The wings beat about their shoulders (each wing's
--     Hinge attribute, a point in the template's Frame: a positive turn about +Z lifts the +X wing's tip, the -X wing
--     turns the other way).
--   * The camera: seatModel(b, k) is a Model holding just that place's spot with its EyeSocket (CameraRig's
--     vehicleFirst looks for the first EyeSocket in the model it is given); balloonModel(b) / cabinModel(b) is the
--     whole balloon for the outside view.
--   * Words: hudFor(b, t, to) gives the HUD's title and hint ("Ballooning to <station>", the seconds left).
-- The clock is smoothed like the sky lift's (SkyLiftView.advance); the riders, attendants and prompts are looked at
-- every SCAN_PERIOD / PROMPT_PERIOD of it. The render step runs at RenderPriority.Camera - 2.
-- Interface: start(opts?) -> stop; frame(dt); clock() -> t?; seatModel(b, k) -> Model?; balloonModel(b) -> Model?;
--   cabinModel(b) (the same); rideOf(body) -> (b?, k?); hudFor(b, t, to) -> title, hint, secs (pure); title(name)
--   -> string (pure); BOARD_LINE;
--   DRAW_RANGE, NEAR_RANGE, FAR_PERIOD, SOUND_RANGE, ATTENDANT_RANGE, CAMERA, BIND, FOLDER

local Import = require("../Import")
local Balloon = Import.shared("Rides/Balloon") :: typeof(require("../../shared/Rides/Balloon"))
local BalloonBirds = Import.shared("Rides/BalloonBirds") :: typeof(require("../../shared/Rides/BalloonBirds"))
local BalloonPeople = Import.shared("Rides/BalloonPeople") :: typeof(require("../../shared/Rides/BalloonPeople"))
local BalloonRig = Import.shared("Rides/BalloonRig") :: typeof(require("../../shared/Rides/BalloonRig"))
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
-- the outside view (V): the focus about half way up the balloon (it stands -0.67 to 34 over the basket floor), the
-- camera far enough back that the envelope's crown and the basket's foot are both in view at the nearest zoom from
-- any height the camera looks from (tests/isolated/balloon_view)
BalloonView.CAMERA = table.freeze({ lift = 16, minZoom = 40, maxZoom = 110 })
BalloonView.BREATH_STEP = 2e-4 -- the envelope is resized only once its scale has moved this much
BalloonView.ART_MARK = "ArtSwapped" -- the template's attribute Server/Assets/BalloonArt sets once it has swapped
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
-- an envelope part: its frame about the mouth (rel: position from the mouth, rot: its turn) and its size at rest
type EnvPiece = { part: BasePart, offset: CFrame, rel: Vector3, rot: CFrame, size: Vector3, breathes: boolean }
type Drawn = {
	model: Model,
	pieces: { Piece }, -- on the basket's frame
	envelope: { EnvPiece }, -- on the envelope's frame
	solid: { BasePart }, -- its Collide parts
	landed: boolean,
	seats: { [number]: Model },
	flame: BasePart?,
	flameOffset: CFrame, -- its frame on the basket's at rest
	flameSize: Vector3,
	flameFoot: number, -- its foot's height on the basket's frame (the jets)
	glow: PointLight?,
	skin: EnvPiece?, -- the glow skin (on the envelope's frame), when the art's envelope is there to copy
	sound: Sound?,
	-- the pilot's burner arm and hand: their frames down and up, the size up (the arm reaches to the valve's grip)
	arm: { { piece: Piece, down: CFrame, up: CFrame, sizeDown: Vector3, sizeUp: Vector3 } },
	burning: boolean,
	scale: number, -- the envelope's breath as last drawn (sx)
	basket: CFrame?, -- the basket's frame as last drawn (the riders stand on it)
	shown: boolean,
	movedAt: number?,
}
type Bird = {
	model: Model,
	parts: { Piece },
	wings: { { part: BasePart, hinge: CFrame, rest: CFrame, side: number } },
	looks: { { part: BasePart, rest: number } }, -- every part and its own transparency (the fade's)
}
type Flight = { key: string, flocks: { Flock }, flock: Flock?, birds: { Bird }, shown: number }
type State = {
	alive: boolean,
	opts: { [string]: any },
	t: number?,
	folder: Folder?,
	template: Model?,
	artMark: any, -- the template's ArtSwapped attribute when the balloons were last drawn from it
	balloons: { [number]: Drawn },
	attendants: { [number]: Model },
	riders: { [Model]: number }, -- body -> its pivot over its feet (ActorService.groundOffset's measure)
	scanAt: number?, -- the clock of the last look at the riders and attendants
	promptAt: number?,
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

-- The glow skin: a copy of the art's envelope (its piece "envelope") SKIN_SCALE larger about its centre, Neon in the
-- flame's colour, its own look (SurfaceAppearance) dropped, shown only at night (BalloonRig.skin). On the
-- envelope's frame and breathing with it. Nil while the envelope is the greybox's (its gores).
local function makeSkin(d: Drawn): EnvPiece?
	local env: EnvPiece? = nil
	for _, e in d.envelope do
		if e.part:GetAttribute("Piece") == "envelope" then
			env = e
			break
		end
	end
	if env == nil then
		return nil
	end
	local src = env :: EnvPiece
	local p = src.part:Clone()
	for _, c in p:GetChildren() do
		c:Destroy()
	end
	p.Name = "GlowSkin"
	p:SetAttribute("Piece", nil)
	p:SetAttribute("Collide", nil)
	quiet(p)
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	local c = BalloonRig.SKIN_COLOR
	p.Color = Color3.fromRGB(c[1], c[2], c[3])
	p.Transparency = 1
	local size = src.size * BalloonRig.SKIN_SCALE
	p.Size = size
	p.Parent = src.part.Parent
	local skin: EnvPiece =
		{ part = p, offset = src.offset, rel = src.rel, rot = src.rot, size = size, breathes = src.breathes }
	table.insert(d.envelope, skin)
	return skin
end

local function dropSkin(d: Drawn)
	local skin = d.skin
	if skin then
		local i = table.find(d.envelope, skin)
		if i then
			table.remove(d.envelope, i)
		end
		skin.part:Destroy()
		d.skin = nil
	end
end

local function draw(b: number, template: Model): Drawn
	local model = template:Clone()
	model.Name = `Balloon{b}`
	model:SetAttribute("Template", nil)
	model:SetAttribute("Balloon", b)
	model:SetAttribute("CameraLift", BalloonView.CAMERA.lift)
	model:SetAttribute("CameraMinZoom", BalloonView.CAMERA.minZoom)
	model:SetAttribute("CameraMaxZoom", BalloonView.CAMERA.maxZoom)
	local origin = model:FindFirstChild("Origin") :: BasePart?
	local base = if origin then origin.CFrame else CFrame.new()
	local inv = base:Inverse()
	local d: Drawn = {
		model = model,
		pieces = {},
		envelope = {},
		solid = {},
		landed = false,
		seats = {},
		flame = nil,
		flameOffset = CFrame.new(),
		flameSize = Vector3.one,
		flameFoot = 0,
		glow = nil,
		skin = nil,
		sound = nil,
		arm = {},
		burning = false,
		scale = 1,
		basket = nil,
		shown = false,
		movedAt = nil,
	}
	for k = 1, Balloon.SEATS do
		local spot = model:FindFirstChild(`Spot{k}`)
		if spot and spot:IsA("BasePart") then
			local seat = Instance.new("Model")
			seat.Name = `Seat{k}`
			seat.Parent = model
			spot.Parent = seat
			d.seats[k] = seat
		end
	end
	local flame = model:FindFirstChild("Flame", true)
	local M = BalloonRig.MOUTH
	local mouth = Vector3.new(M[1], M[2], M[3])
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			quiet(p)
			local offset = inv * p.CFrame
			if p:GetAttribute("Collide") == true then
				table.insert(d.solid, p)
			end
			local piece = p:GetAttribute("Piece")
			-- (the bake's Group / Breathe attributes; else the piece's name)
			local group, breathes =
				BalloonRig.groupOf(p.Name, piece, p:GetAttribute("Group"), p:GetAttribute("Breathe"))
			if p == flame then
				d.flame = p
				d.flameOffset = offset
				d.flameSize = p.Size
				d.flameFoot = offset.Y - p.Size.Y / 2
			elseif group == "envelope" then
				table.insert(d.envelope, {
					part = p,
					offset = offset,
					rel = offset.Position - mouth,
					rot = offset - offset.Position,
					size = p.Size,
					breathes = breathes,
				})
			else
				table.insert(d.pieces, { part = p, offset = offset })
			end
		end
	end
	d.skin = makeSkin(d)
	if d.flame then
		local f = d.flame :: BasePart
		f.Transparency = 1
		local glow = f:FindFirstChildOfClass("PointLight")
		if glow then
			glow.Enabled = false
			glow.Range = BalloonRig.GLOW_RANGE
			glow.Brightness = 0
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
	-- (the raised hand on the blast valve's grip, wherever the socket stands the pilot)
	local grip = BalloonPeople.gripFor(pilotAt)
	for _, spec in BalloonPeople.figure("pilot", b) do
		local part = figurePart(spec, pilot)
		local offset = pilotBase * specFrame(spec)
		local piece = { part = part, offset = offset }
		table.insert(d.pieces, piece)
		if spec.name == "ArmR" or spec.name == "HandR" then
			local up = BalloonPeople.armUp(spec, grip)
			table.insert(d.arm, {
				piece = piece,
				down = offset,
				up = pilotBase * specFrame(up),
				sizeDown = part.Size,
				sizeUp = Vector3.new(up.size[1], up.size[2], up.size[3]),
			})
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

-- The uploaded art came after this client drew its balloons (Server/Assets/BalloonArt swaps it into the template and
-- then sets the template's ART_MARK): each drawn part of a piece is replaced, in place, by a copy of the template's
-- part of that piece. The models, the places' spots and their eyes stay (a rider's camera keeps its eye).
local function reskin(d: Drawn, template: Model)
	local byPiece: { [string]: BasePart } = {}
	for _, p in template:GetDescendants() do
		local name = p:GetAttribute("Piece")
		if p:IsA("BasePart") and type(name) == "string" then
			byPiece[name] = p
		end
	end
	dropSkin(d)
	local function swap(old: BasePart): BasePart?
		local name = old:GetAttribute("Piece")
		local src = if type(name) == "string" then byPiece[name] else nil
		if src == nil or src == old then
			return nil
		end
		local new = src:Clone()
		quiet(new)
		new.Name = old.Name
		new.Transparency = old.Transparency
		new.CastShadow = old.CastShadow
		new.CFrame = old.CFrame
		new.Parent = old.Parent
		old:Destroy()
		return new
	end
	for _, piece in d.pieces do
		local new = swap(piece.part)
		if new then
			piece.part = new
		end
	end
	for _, e in d.envelope do
		local new = swap(e.part)
		if new then
			e.part = new
			e.size = new.Size
		end
	end
	if d.flame then
		local new = swap(d.flame :: BasePart)
		if new then
			d.flame = new
			d.flameSize = new.Size
			local glow = new:FindFirstChildOfClass("PointLight")
			d.glow = glow
			if glow then
				glow.Enabled = false
				glow.Range = BalloonRig.GLOW_RANGE
				glow.Brightness = 0
			end
		end
	end
	d.skin = makeSkin(d)
	-- (sizes back at rest: the next frame breathes them again; solid again if it stands landed)
	d.scale = 1
	d.burning = false
	table.clear(d.solid)
	for _, list in { d.pieces :: { any }, d.envelope :: { any } } do
		for _, piece in list do
			if piece.part:GetAttribute("Collide") == true then
				table.insert(d.solid, piece.part)
				piece.part.CanCollide = d.landed
			end
		end
	end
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
	s.template = template :: Model
	s.artMark = template:GetAttribute(BalloonView.ART_MARK)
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
	local bird: Bird = { model = m, parts = {}, wings = {}, looks = {} }
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			quiet(p)
			p.CastShadow = false
			table.insert(bird.looks, { part = p, rest = p.Transparency })
			p.Transparency = 1 -- (faded in: BalloonBirds.shown)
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
		-- (only while the balloon is high: from the climb's end to the descent's start)
		local highT, lowT = Balloon.highWindow(b, t)
		fl = {
			key = key,
			flocks = BalloonBirds.schedule(BalloonBirds.seedFor(b, liftT), liftT, landT, highT, lowT),
			flock = nil,
			birds = {},
			shown = 0,
		}
		s.flight = fl
	end
	local flight = fl :: Flight
	local flock = BalloonBirds.at(flight.flocks, t)
	if flock ~= flight.flock then
		dropFlock(s)
		flight.flock = flock
		flight.shown = 0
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
	-- the fade at the pass's ends (written only while it changes)
	local shown = BalloonBirds.shown(flock, t)
	if shown ~= flight.shown then
		flight.shown = shown
		for _, bird in flight.birds do
			for _, look in bird.looks do
				look.part.Transparency = 1 - (1 - look.rest) * shown
			end
		end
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

local function frameCF(f: { number }): CFrame
	return CFrame.new(f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10], f[11], f[12])
end

-- The burner of a balloon drawn: the flame's transparency, the light and the glow skin (`night`: BalloonRig.night of
-- the clock). Returns the flame's state.
local function burner(d: Drawn, b: number, t: number, near: boolean, night: number): any
	local flame = d.flame
	local f = BalloonRig.flame(b, t)
	if flame then
		local want = if f.on then f.transparency else 1
		if flame.Transparency ~= want then
			flame.Transparency = want
		end
	end
	local glow = d.glow
	if glow then
		local level = BalloonRig.light(b, t)
		local on = level > 0.01
		if glow.Enabled ~= on then
			glow.Enabled = on
		end
		if on and (near or math.abs(glow.Brightness - level * BalloonRig.GLOW_BRIGHTNESS) > 0.5) then
			glow.Brightness = level * BalloonRig.GLOW_BRIGHTNESS
		end
	end
	local skin = d.skin
	if skin then
		-- (written only when it has moved enough, and exactly 1 by day: not drawn)
		local want = BalloonRig.skin(BalloonRig.light(b, t), night)
		local was = skin.part.Transparency
		if (want >= 1 and was < 1) or math.abs(want - was) >= 0.004 then
			skin.part.Transparency = want
		end
	end
	return f
end

-- The flame's frame on the basket's: its foot stays at the jets as its length changes.
local function flameFrame(d: Drawn, length: number): CFrame
	local o = d.flameOffset
	local foot = d.flameFoot
	local y = foot + (o.Y - foot) * length
	return CFrame.new(o.X, y, o.Z) * (o - o.Position)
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
	-- (the glow skin's night: Client/World/Sky sets Lighting.ClockTime from the game clock)
	local okClock, clockTime = pcall(function(): any
		return game:GetService("Lighting").ClockTime
	end)
	local night = BalloonRig.night(if okClock and type(clockTime) == "number" then clockTime else 12)
	-- (by the ride's clock: a jump of it, or a step back, looks again at once)
	local scanAt = s.scanAt
	if scanAt == nil or t - scanAt >= BalloonView.SCAN_PERIOD or t < scanAt then
		s.scanAt = t
		scan(s, camPos)
		local template = s.template
		if template and template:GetAttribute(BalloonView.ART_MARK) ~= s.artMark then
			s.artMark = template:GetAttribute(BalloonView.ART_MARK)
			for _, d in s.balloons do
				reskin(d, template)
			end
		end
	end
	local promptAt = s.promptAt
	if promptAt == nil or t - promptAt >= BalloonView.PROMPT_PERIOD or t < promptAt then
		s.promptAt = t
		prompts(s, t)
	end
	local parts, cframes = s.parts, s.cframes
	table.clear(parts)
	table.clear(cframes)
	local baskets: { [number]: CFrame? } = {}
	local M = BalloonRig.MOUTH
	local mouth = Vector3.new(M[1], M[2], M[3])
	for b, d in s.balloons do
		local x, y, z = Balloon.pose(b, t)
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
		local near = dist <= BalloonView.NEAR_RANGE
		local burning = Balloon.burning(b, t)
		if burning ~= d.burning then
			d.burning = burning
			for _, a in d.arm do
				a.piece.offset = if burning then a.up else a.down
				a.piece.part.Size = if burning then a.sizeUp else a.sizeDown
			end
			if burning and d.sound and dist <= BalloonView.SOUND_RANGE then
				d.sound:Play()
			end
			d.movedAt = nil
		end
		local due = near
			or d.movedAt == nil
			or t - (d.movedAt :: number) >= BalloonView.FAR_PERIOD
			or t < (d.movedAt :: number)
		if due then
			d.movedAt = t
			local f = BalloonRig.frames(b, t)
			local cfB = frameCF(f.basket)
			d.basket = cfB
			local fl = burner(d, b, t, near, night)
			for _, piece in d.pieces do
				table.insert(parts, piece.part)
				table.insert(cframes, cfB * piece.offset)
			end
			local flame = d.flame
			if flame then
				-- (resized from its foot while it burns; at rest when it does not)
				local length = if fl.on then fl.length else 1
				if fl.on then
					local s0 = d.flameSize
					flame.Size = Vector3.new(s0.X * fl.width, s0.Y * fl.length, s0.Z * fl.width)
				end
				table.insert(parts, flame)
				table.insert(cframes, cfB * flameFrame(d, length))
			end
			-- the envelope: breathing (resized about the mouth) only near and in the air, once it has moved enough
			local want = if d.landed then 1 elseif near then f.sx else d.scale
			local resize = math.abs(want - d.scale) >= BalloonView.BREATH_STEP or (want == 1 and d.scale ~= 1)
			if resize then
				d.scale = want
			end
			local sx = d.scale
			local sy = 1 + (sx - 1) / 2
			local cfE = frameCF(f.envelope)
			for _, e in d.envelope do
				local rel = e.rel
				local at = mouth + Vector3.new(rel.X * sx, rel.Y * sy, rel.Z * sx)
				table.insert(parts, e.part)
				table.insert(cframes, cfE * CFrame.new(at) * e.rot)
				if resize and e.breathes then
					e.part.Size = Vector3.new(e.size.X * sx, e.size.Y * sy, e.size.Z * sx)
				end
			end
		end
		baskets[b] = d.basket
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
		local cf = b and baskets[b]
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
		template = nil,
		artMark = nil,
		balloons = {},
		attendants = {},
		riders = {},
		scanAt = nil,
		promptAt = nil,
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
