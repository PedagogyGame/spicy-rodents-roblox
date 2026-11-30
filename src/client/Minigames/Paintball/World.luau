--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Minigames.Paintball.World
-- The show, drawn (checklist PB-4, PB-8; the rating: cartoon paint, toy markers, a raised hand): the
-- Instances for what ShowCore holds, for anyone in the audience. Everything it makes is local to this
-- screen, anchored, and neither collides nor answers a raycast, and lives in one Folder under the
-- camera, so stop() leaves nothing behind.
--   puppets  one rounded figure per shown slot (Figure: the town's round people in a team jersey,
--            helmet and goggle mask, a toy marker held in both hands; jointed legs that walk, run and
--            squat from the speed the core draws it at), standing where the core drew it; see-through
--            while it cannot be hit; a hand straight up when it is tagged out. A NAME TAG over a
--            team-mate only: an opponent's name would float over the rail they crouch behind. Every
--            figure's parts are moved with one BulkMoveTo a frame (Figure.COUNT parts a figure)
--   balls    a small bright ball in the team's colour for every ball in flight, with a short streak
--            behind it (Tuning.ballStreak) so the eye can follow it and read its drop
--   splats   the two pools: a flat blot on the wall's face, and blots that ride on a puppet; three
--            sizes and two shapes picked from the ball's id, the same on every screen
--   puffs    a quarter-second burst where your own ball met a puppet
--   bodies   the replicated REAL bodies of the people in the match are hidden on this screen
--            (LocalTransparencyModifier on the body whose DriverUserId attribute is a slot's `user`,
--            and its Humanoid's name and health bar turned off, so no label floats over where the
--            person really is), and shown again when their owner leaves the roster or the show ends
--   sounds   the core's cues: one with a place (another's shot, step and reload, a splat) is played
--            FROM there, a Sound under an Attachment, so the engine pans it and it is heard from the
--            side it came from, and dulled for each floor between; the rest through the minigames' own
--            cue layer (MinigameSounds.play), as are the seat's own sounds of your own marker
--   the ear  the core is told where the camera is, so its cues' loudness is worked out from there
-- Interface: new(show, tuning?) -> World { step(dt), stop(), folder }; counts() for a spec

local Import = require("../../Import")
local ArenaModule: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Arena)) =
	Import.shared("Minigames/Paintball/Arena")
local Body: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Body)) =
	Import.shared("Minigames/Paintball/Body")
local Contract: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Contract)) =
	Import.shared("Minigames/Paintball/Contract")
local Wire: typeof(require(game.ReplicatedStorage.Shared.Minigames.Paintball.Wire)) =
	Import.shared("Minigames/Paintball/Wire")
local MinigameSounds = require("../MinigameSounds")
local Figure = require("./Figure")
local ShowCore = require("./ShowCore")
local Tuning = require("./Tuning")

type Place = typeof(ArenaModule.T.Place)

export type World = {
	folder: Instance,
	step: (self: World, dt: number) -> (),
	stop: (self: World) -> (),
	counts: (self: World) -> { puppets: number, balls: number, splats: number, hidden: number },
}

local World = {}

local BIT = Wire.BIT
local NEUTRAL = { 150, 150, 160 }
-- the figure's round body, in studs: half widths and depths of the ellipse a splat sits on, by Body.PARTS
local LEGS = { 0.78, 0.45 }
local TORSO = { 0.93, 0.6 }
local HEAD = 0.67
-- the pieces of the marker, put away while a figure is tagged out
local MARKER: { [string]: boolean } = { Marker = true, Barrel = true, Hopper = true }
local MARKER_PARTS = { "Marker", "Barrel", "Hopper" }
local HIDE_EVERY = 0.5 -- seconds between two looks for real bodies to hide (they stream in)

local function teamColor(team: number): Color3
	local t = Contract.TEAMS[team]
	local c = if t then t.color else NEUTRAL
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function part(name: string, size: Vector3, color: Color3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.Color = color
	p.Parent = parent
	return p
end

type Fig = {
	model: Model,
	parts: { [string]: Part },
	head: Part,
	gait: Figure.Gait,
	arms: { [string]: number }, -- the length each arm was last sized to
	tag: TextLabel,
	board: BillboardGui,
	named: boolean,
	team: number,
	id: number,
	name: string,
	faded: boolean,
	armed: boolean, -- the marker is in its hands (not tagged out)
}

function World.new(show: ShowCore.Show, tuning: typeof(Tuning.T)?): World
	local tune = tuning or Tuning
	local splatSizes = { tune.splatSmall, tune.splatMid, tune.splatBig }
	local camera = workspace.CurrentCamera
	local folder = Instance.new("Folder")
	folder.Name = "PaintballShow"
	folder.Parent = camera

	local figures: { [number]: Fig } = {}
	local moveParts: { BasePart } = {}
	local moveFrames: { CFrame } = {}
	local balls: { [number]: Part } = {}
	local streaks: { [number]: Part } = {}
	local wallSplats: { [number]: Part } = {}
	local bodySplats: { [number]: { [number]: Part } } = {}
	local puffs: { { part: Part, age: number } } = {}
	local hidden: { [Instance]: boolean } = {}
	local drawnVersion = -1
	local hideAcc = HIDE_EVERY

	local function frame(): Place?
		return show.frame
	end

	local function worldCF(place: Place, x: number, y: number, z: number, yaw: number): CFrame
		local wx, wy, wz = ArenaModule.toWorld(place, x, y, z)
		return CFrame.new(wx, wy, wz) * CFrame.Angles(0, ArenaModule.yawToWorld(place, yaw), 0)
	end

	local MATERIALS: { [string]: Enum.Material } = {
		team = Enum.Material.Fabric,
		pants = Enum.Material.Fabric,
		helmet = Enum.Material.SmoothPlastic,
		skin = Enum.Material.SmoothPlastic,
		shoe = Enum.Material.SmoothPlastic,
		glove = Enum.Material.Fabric,
		dark = Enum.Material.SmoothPlastic,
		lens = Enum.Material.Glass,
	}

	local function paintFigure(fig: Fig)
		local paints = Figure.paints(fig.id, fig.team)
		for _, piece in Figure.PARTS do
			local c = paints[piece.paint] or NEUTRAL
			fig.parts[piece.name].Color = Color3.fromRGB(c[1], c[2], c[3])
		end
		fig.tag.TextColor3 = teamColor(fig.team)
	end

	local function figure(id: number, team: number, name: string): Fig
		local model = Instance.new("Model")
		model.Name = `Puppet{id}`
		local parts: { [string]: Part } = {}
		for _, piece in Figure.PARTS do
			local size = Vector3.new(piece.size[1], piece.size[2], piece.size[3])
			local p = part(piece.name, size, teamColor(team), model)
			p.Material = MATERIALS[piece.paint] or Enum.Material.SmoothPlastic
			if piece.shape == "ball" then
				p.Shape = Enum.PartType.Ball
			elseif piece.shape == "cylinder" then
				p.Shape = Enum.PartType.Cylinder
			elseif piece.shape == "ellipsoid" then
				-- a sphere mesh fills the part's own size: an ellipsoid with no asset to load
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = p
			end
			if piece.paint == "lens" then
				p.Reflectance = 0.25
			end
			parts[piece.name] = p
		end
		local fig: Fig = {
			model = model,
			parts = parts,
			head = parts.Head,
			gait = Figure.new(),
			arms = {},
			tag = Instance.new("TextLabel"),
			board = Instance.new("BillboardGui"),
			named = true,
			team = team,
			id = id,
			name = name,
			faded = false,
			armed = true,
		}
		local board = fig.board
		board.Name = "NameTag"
		board.Enabled = true
		board.Size = UDim2.fromOffset(160, 26)
		board.StudsOffset = Vector3.new(0, 1.6, 0)
		board.MaxDistance = tune.nameTagFar
		board.Adornee = fig.head
		board.Parent = fig.head
		fig.tag.BackgroundTransparency = 1
		fig.tag.Size = UDim2.fromScale(1, 1)
		fig.tag.Font = Enum.Font.GothamBold
		fig.tag.TextScaled = true
		fig.tag.TextStrokeTransparency = 0.4
		fig.tag.Text = name
		fig.tag.Parent = board
		paintFigure(fig)
		return fig
	end

	local function drawPuppets(place: Place, dt: number)
		table.clear(moveParts)
		table.clear(moveFrames)
		for id, p in show.puppets do
			local fig = figures[id]
			if not p.shown then
				if fig and fig.model.Parent ~= nil then
					fig.model.Parent = nil
				end
				continue
			end
			if fig == nil then
				fig = figure(id, p.team, p.name)
				figures[id] = fig
			end
			if fig.team ~= p.team or fig.name ~= p.name then
				fig.team, fig.name = p.team, p.name
				paintFigure(fig)
				fig.tag.Text = p.name
			end
			-- a name over a head is how a TEAM-MATE is told (PB-13); an opponent has none, so nobody
			-- crouched behind a rail is given away by a word floating over it. (The audience reads every name.)
			local named = show.you == 0 or p.team == show:teamOf(show.you)
			if named ~= fig.named then
				fig.named = named
				fig.board.Enabled = named
			end
			-- it cannot be hit (protected, in its own room, or out): see-through says so before you fire
			local faded = Wire.has(p.bits, BIT.safe) or Wire.has(p.bits, BIT.out)
			if faded ~= fig.faded then
				fig.faded = faded
				local a = if faded then tune.markerGhost else 0
				for _, piece in fig.parts do
					piece.Transparency = a
				end
			end
			-- the marker in its hands, or (tagged out) put away with the right hand up
			local armed = not p.hand
			if armed ~= fig.armed then
				fig.armed = armed
				for _, name in MARKER_PARTS do
					fig.parts[name].Parent = if armed then fig.model else nil
				end
			end
			local sprint = Wire.has(p.bits, BIT.sprint)
			Figure.step(fig.gait, p.x, p.z, dt, sprint)
			local frames, arms = Figure.layout(fig.gait, p.crouch, p.pitch, sprint, p.hand)
			local base = worldCF(place, p.x, p.y, p.z, p.yaw)
			for name, cf in frames do
				local piece: Part? = fig.parts[name]
				if piece and (armed or not MARKER[name]) then
					table.insert(moveParts, piece)
					table.insert(moveFrames, base * cf)
				end
			end
			-- an arm is as long as its reach this frame (sized only when it changes by a hair)
			for name, len in arms do
				if math.abs((fig.arms[name] or 0) - len) > 0.03 then
					fig.arms[name] = len
					local piece = fig.parts[name]
					piece.Size = Vector3.new(piece.Size.X, piece.Size.Y, len)
				end
			end
			if fig.model.Parent == nil then
				fig.model.Parent = folder
			end
		end
		if #moveParts > 0 then
			local ok = pcall(function()
				workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
			end)
			if not ok then
				for i, piece in moveParts do
					piece.CFrame = moveFrames[i]
				end
			end
		end
		for id, fig in figures do
			if show.puppets[id] == nil then
				fig.model:Destroy()
				figures[id] = nil
			end
		end
	end

	local function drawBalls(place: Place)
		local seen: { [number]: boolean } = {}
		for _, ball in show.balls do
			if not ball.born then
				continue
			end
			seen[ball.key] = true
			local had: Part? = balls[ball.key]
			local p: Part
			if had == nil then
				local d = Contract.Rules.ballRadius * 2
				p = part("Ball", Vector3.new(d, d, d), teamColor(ball.team), folder)
				p.Shape = Enum.PartType.Ball
				p.Material = Enum.Material.Neon
				balls[ball.key] = p
			else
				p = had
			end
			local wx, wy, wz = ArenaModule.toWorld(place, ball.x, ball.y, ball.z)
			local at = Vector3.new(wx, wy, wz)
			p.CFrame = CFrame.new(at)
			-- the streak: a short tail back along the flight, never longer than the ball has flown (none
			-- at the muzzle). It is what lets the eye follow a ball at speed and read its drop.
			local vx, vy, vz = ball.vx, ball.vy - show.feel.ballDrop * ball.age, ball.vz
			local speed = math.sqrt(vx * vx + vy * vy + vz * vz)
			local long = math.min(tune.ballStreak, ball.age) * speed
			local tail: Part? = streaks[ball.key]
			if long > 0.2 then
				local t: Part
				if tail == nil then
					t = part("Streak", Vector3.new(1, 1, 1), teamColor(ball.team), folder)
					t.Material = Enum.Material.Neon
					t.Transparency = tune.ballStreakFade
					streaks[ball.key] = t
				else
					t = tail
				end
				local dx, dy, dz = ArenaModule.dirToWorld(place, vx / speed, vy / speed, vz / speed)
				local thick = Contract.Rules.ballRadius * 1.2
				t.Size = Vector3.new(thick, thick, long)
				t.CFrame = CFrame.lookAt(at, at + Vector3.new(dx, dy, dz)) * CFrame.new(0, 0, long / 2)
			elseif tail then
				tail:Destroy()
				streaks[ball.key] = nil
			end
		end
		for key, p in balls do
			if not seen[key] then
				p:Destroy()
				balls[key] = nil
			end
		end
		for key, p in streaks do
			if not seen[key] then
				p:Destroy()
				streaks[key] = nil
			end
		end
	end

	-- a blot: its size and shape from the ball's id, so every screen draws the same one
	local function blot(splat: ShowCore.Splat): Part
		local pick = (splat.ball + splat.by * 7) % 6
		local d = splatSizes[pick % 3 + 1]
		local p = part("Splat", Vector3.new(0.08, d, if pick >= 3 then d * 0.7 else d), teamColor(splat.team), folder)
		p.Shape = Enum.PartType.Cylinder
		return p
	end

	local function drawWalls(place: Place)
		local seen: { [number]: boolean } = {}
		for _, s in show.walls do
			seen[s.key] = true
			local had: Part? = wallSplats[s.key]
			if had == nil then
				local p = blot(s)
				local nx, ny, nz = Wire.normalOf(s.face)
				local wx, wy, wz = ArenaModule.toWorld(place, s.x + nx * 0.04, s.y + ny * 0.04, s.z + nz * 0.04)
				local dx, dy, dz = ArenaModule.dirToWorld(place, nx, ny, nz)
				local at = Vector3.new(wx, wy, wz)
				local normal = Vector3.new(dx, dy, dz)
				-- a cylinder's flat faces look along its own X: turn X onto the wall's normal
				local up = if math.abs(dy) > 0.9 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0)
				local cf = if normal.Magnitude > 0.5
					then CFrame.lookAt(at, at + normal, up) * CFrame.Angles(0, math.pi / 2, 0)
					else CFrame.new(at)
				p.CFrame = cf * CFrame.Angles((s.ball % 12) * math.pi / 6, 0, 0)
				wallSplats[s.key] = p
			end
		end
		for key, p in wallSplats do
			if not seen[key] then
				p:Destroy()
				wallSplats[key] = nil
			end
		end
	end

	local function syncBodySplats()
		for id, list in show.bodies do
			local parts = bodySplats[id]
			if parts == nil then
				parts = {}
				bodySplats[id] = parts
			end
			local seen: { [number]: boolean } = {}
			for _, s in list do
				seen[s.key] = true
				local had: Part? = parts[s.key]
				if had == nil then
					local p = blot(s)
					p.Size = Vector3.new(0.08, p.Size.Y * tune.splatOnBody, p.Size.Z * tune.splatOnBody)
					p.Parent = nil
					parts[s.key] = p
				end
			end
			for key, p in parts do
				if not seen[key] then
					p:Destroy()
					parts[key] = nil
				end
			end
		end
		for id, parts in bodySplats do
			if show.bodies[id] == nil then
				for _, p in parts do
					p:Destroy()
				end
				bodySplats[id] = nil
			end
		end
	end

	-- a body's paint rides on its puppet: the offset in the body's frame, pulled onto the drawn figure
	local function rideBodySplats(place: Place)
		for id, list in show.bodies do
			local parts = bodySplats[id]
			local p = show.puppets[id]
			local on = p ~= nil and p.shown
			for _, s in list do
				local piece: Part? = if parts then parts[s.key] else nil
				if piece == nil then
					continue
				end
				if not on or p == nil then
					if piece.Parent ~= nil then
						piece.Parent = nil
					end
					continue
				end
				local top = Body.top(p.crouch)
				local ly = math.clamp(s.y, 0.2, top - 0.1)
				local half = if Body.partAt(ly, p.crouch) == 1
					then LEGS
					elseif Body.partAt(ly, p.crouch) == 2 then TORSO
					else { HEAD, HEAD }
				-- onto the round body where the ball struck it: the point on its ellipse, facing out of it
				local lx, lz = s.x, s.z
				local k = math.max(math.sqrt((lx / half[1]) ^ 2 + (lz / half[2]) ^ 2), 1e-6)
				lx, lz = lx / k, lz / k
				local nx, nz = lx / (half[1] * half[1]), lz / (half[2] * half[2])
				local nl = math.max(math.sqrt(nx * nx + nz * nz), 1e-6)
				local out = Vector3.new(nx / nl, 0, nz / nl)
				local base = worldCF(place, p.x, p.y, p.z, p.yaw)
				local at = base * Vector3.new(lx + out.X * 0.05, ly, lz + out.Z * 0.05)
				local normal = base:VectorToWorldSpace(out)
				piece.CFrame = CFrame.lookAt(at, at + normal) * CFrame.Angles(0, math.pi / 2, 0)
				if piece.Parent == nil then
					piece.Parent = folder
				end
			end
		end
	end

	local function drawPuffs(place: Place, dt: number)
		for _, puff in show.puffs do
			local p = part("Puff", Vector3.new(0.8, 0.8, 0.8), teamColor(puff.team), folder)
			p.Shape = Enum.PartType.Ball
			p.Transparency = 0.25
			local wx, wy, wz = ArenaModule.toWorld(place, puff.x, puff.y, puff.z)
			p.CFrame = CFrame.new(wx, wy, wz)
			table.insert(puffs, { part = p, age = 0 })
		end
		table.clear(show.puffs)
		for i = #puffs, 1, -1 do
			local puff = puffs[i]
			puff.age += dt
			local f = puff.age / tune.puffSecs
			if f >= 1 then
				puff.part:Destroy()
				table.remove(puffs, i)
			else
				local d = 0.8 + 1.6 * f
				puff.part.Size = Vector3.new(d, d, d)
				puff.part.Transparency = 0.25 + 0.75 * f
			end
		end
	end

	-- what a hidden body's Humanoid drew over its head before it was hidden, to be put back
	local overhead: { [Humanoid]: { Enum.HumanoidDisplayDistanceType | Enum.HumanoidHealthDisplayType } } = {}
	local function setHidden(body: Instance, on: boolean)
		for _, d in body:GetDescendants() do
			-- (a face is a Decal with a modifier of its own: left alone it would hang in the air)
			if d:IsA("BasePart") or d:IsA("Decal") then
				(d :: any).LocalTransparencyModifier = if on then 1 else 0
			elseif d:IsA("Humanoid") then
				-- the name and the health bar the engine draws over a driven body: on a hidden body they
				-- would float over where the person REALLY is, ahead of the puppet, perhaps through a wall
				-- (the puppets name team-mates only). A local write, kept again every look (the server may
				-- write it afresh), and the first value seen put back.
				local hum = d :: Humanoid
				if on then
					if overhead[hum] == nil then
						overhead[hum] = { hum.DisplayDistanceType, hum.HealthDisplayType }
					end
					hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
					hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
				else
					local was = overhead[hum]
					if was then
						overhead[hum] = nil
						hum.DisplayDistanceType = was[1] :: Enum.HumanoidDisplayDistanceType
						hum.HealthDisplayType = was[2] :: Enum.HumanoidHealthDisplayType
					end
				end
			end
		end
	end

	-- The people in the match are drawn as puppets: their replicated bodies are not drawn as well.
	local function hideBodies()
		local users: { [number]: boolean } = {}
		for _, slot in show.slots do
			if slot.user ~= 0 then
				users[slot.user] = true
			end
		end
		local mine = game:GetService("Players").LocalPlayer.UserId
		local want: { [Instance]: boolean } = {}
		local bodies = workspace:FindFirstChild("Bodies")
		for _, body in if bodies then bodies:GetChildren() else {} do
			local driver = body:GetAttribute("DriverUserId")
			-- (your own body is the stock first-person camera's to hide)
			if type(driver) == "number" and users[driver] and driver ~= mine then
				want[body] = true
			end
		end
		for body in want do
			hidden[body] = true
			setHidden(body, true) -- (again each time: parts stream in after the model)
		end
		for body in hidden do
			if not want[body] then
				hidden[body] = nil
				if body.Parent ~= nil then
					setHidden(body, false)
				end
			end
		end
	end

	-- A sound placed in space: played FROM where it happened (a Sound under an Attachment there), so the
	-- engine pans it and the ear hears where a shot, a step or a reload came from. Its loudness is the
	-- core's (the distance and the floors): the engine's own roll-off is pushed out past Tuning.soundFar,
	-- where the core has dropped the cue already. Each floor between dulls it as well as quietening it.
	-- (The cue is counted in the minigames' own cue layer as play() counts it, and nothing is made while
	-- its id is empty.)
	local ears: Part? = nil
	local function playAt(place: Place, cue: ShowCore.Cue)
		MinigameSounds.count(cue.cue)
		local id = MinigameSounds.CUES[cue.cue]
		if id == nil or id == "" then
			return
		end
		local holder: Part
		if ears ~= nil then
			holder = ears
		else
			holder = part("Ears", Vector3.new(0.2, 0.2, 0.2), teamColor(0), folder)
			holder.Transparency = 1
			holder.CFrame = CFrame.new(0, 0, 0)
			ears = holder
		end
		local wx, wy, wz = ArenaModule.toWorld(place, cue.x :: number, cue.y :: number, cue.z :: number)
		local at = Instance.new("Attachment")
		at.Name = "Cue"
		at.Position = Vector3.new(wx, wy, wz) -- (the holder sits at the world's origin, unturned)
		local sound = Instance.new("Sound")
		sound.Name = `Minigame_{cue.cue}`
		sound.SoundId = id
		sound.Volume = math.clamp(cue.volume, 0, 1)
		sound.RollOffMode = Enum.RollOffMode.Linear
		sound.RollOffMinDistance = tune.soundFar
		sound.RollOffMaxDistance = tune.soundFar * 2
		local floors = cue.floors or 0
		if floors > 0 then
			local dull = Instance.new("EqualizerSoundEffect")
			dull.HighGain = -math.min(60, tune.floorTreble * floors)
			dull.MidGain = -math.min(30, tune.floorTreble * floors / 2)
			dull.LowGain = 0
			dull.Parent = sound
		end
		sound.Parent = at
		at.Parent = holder
		local function clear()
			if at.Parent ~= nil then
				at:Destroy()
			end
		end
		sound.Ended:Connect(clear)
		task.delay(tune.cueLife, clear)
		sound:Play()
	end

	local world = { folder = folder } :: World

	function world.step(_self: World, dt: number)
		local place = frame()
		-- the ear: where the camera is, in the arena's frame
		if place then
			local at = camera.CFrame.Position
			local x, y, z = ArenaModule.toLocal(place, at.X, at.Y, at.Z)
			show.listener = { x = x, y = y, z = z }
		end
		for _, cue in show.cues do
			if place and cue.x and cue.y and cue.z then
				playAt(place, cue)
			else
				MinigameSounds.play(cue.cue, cue.volume)
			end
		end
		table.clear(show.cues)
		hideAcc += dt
		if hideAcc >= HIDE_EVERY then
			hideAcc = 0
			hideBodies()
		end
		if place == nil then
			return
		end
		drawPuppets(place, dt)
		drawBalls(place)
		if drawnVersion ~= show.version then
			drawnVersion = show.version
			drawWalls(place)
			syncBodySplats()
		end
		rideBodySplats(place)
		drawPuffs(place, dt)
	end

	function world.stop(_self: World)
		for body in hidden do
			if body.Parent ~= nil then
				setHidden(body, false)
			end
		end
		table.clear(hidden)
		table.clear(overhead)
		table.clear(figures)
		table.clear(balls)
		table.clear(streaks)
		table.clear(wallSplats)
		table.clear(bodySplats)
		table.clear(puffs)
		folder:Destroy()
	end

	function world.counts(_self: World): { puppets: number, balls: number, splats: number, hidden: number }
		local out = { puppets = 0, balls = 0, splats = 0, hidden = 0 }
		for _, c in folder:GetChildren() do
			if c.ClassName == "Model" then
				out.puppets += 1
			elseif c.Name == "Ball" then
				out.balls += 1
			elseif c.Name == "Splat" then
				out.splats += 1
			end
		end
		for _ in hidden do
			out.hidden += 1
		end
		return out
	end

	return world
end

return World
