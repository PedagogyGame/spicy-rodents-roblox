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
--   splats   the two pools: paint on the wall's face, and blots that ride on a puppet; three sizes,
--            two shapes and a turn picked from the ball's id, the same on every screen. On a wall
--            (decision D57) the newest Tuning.splatDetail are drawn whole (a lighter middle, lobes, drops
--            flung past the edge where the face goes on), land wet and glossy with a splash and dry matte,
--            each a hair over the one before so overlaps never flicker; the oldest of a full pool fade out
--   puffs    a quarter-second burst where your own ball met a puppet, a puff of air at every muzzle
--   pools    every ball, streak, splat and puff part is parked and handed out again, never made a frame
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

-- a burst (a ball of air or paint) or a splash (a flat disc on a wall) growing from d0 to d1 and fading from a0
type Puff = { part: Part, age: number, secs: number, d0: number, d1: number, a0: number, flat: boolean }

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
	local bodySplats: { [number]: { [number]: Part } } = {}
	local puffs: { Puff } = {}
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
		-- (decision D57: a moulded shell, rubber soles, a metal marker)
		helmet = Enum.Material.Plastic,
		skin = Enum.Material.SmoothPlastic,
		shoe = Enum.Material.Rubber,
		glove = Enum.Material.Fabric,
		dark = Enum.Material.Metal,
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
			elseif piece.name == "Hopper" then
				-- the hopper is in the team's colour like the jersey, but glossy plastic, not cloth
				p.Material = Enum.Material.SmoothPlastic
				p.Reflectance = 0.12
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

	-- THE POOLS (decision D57): balls, paint and puffs come and go many times a second in a fight. Their parts are
	-- parked (Parent nil) and handed out again, by name, instead of being made and destroyed each time.
	local pools: { [string]: { Part } } = {}
	local function take(name: string, shape: Enum.PartType, color: Color3): Part
		local free = pools[name]
		local had: Part? = if free then table.remove(free) else nil
		if had ~= nil then
			had.Color = color
			had.Transparency = 0
			had.Reflectance = 0
			had.Parent = folder
			return had
		end
		local p = part(name, Vector3.new(1, 1, 1), color, folder)
		p.Shape = shape
		return p
	end
	local function release(p: Part)
		p.Parent = nil
		local free = pools[p.Name]
		if free == nil then
			free = {}
			pools[p.Name] = free
		end
		if #free < tune.poolKeep then
			table.insert(free, p)
		else
			p:Destroy()
		end
	end

	-- the colours of paint, by team, worked out once: fresh (wet) and dried, and the thick of it at the middle
	local inks: { [number]: { Color3 } } = {}
	local function ink(team: number): { Color3 }
		local have = inks[team]
		if have then
			return have
		end
		local c = teamColor(team)
		local white = Color3.new(1, 1, 1)
		local dark = Color3.new(0, 0, 0)
		local out = {
			c, -- wet
			c:Lerp(dark, tune.splatDryDarken), -- dry
			c:Lerp(white, tune.splatCoreLighten), -- the thick of it, wet
			c:Lerp(white, tune.splatCoreLighten):Lerp(dark, tune.splatDryDarken), -- dry
		}
		inks[team] = out
		return out
	end

	-- A puff: a ball (a burst of air or paint) or a flat disc on a wall (a splash) that grows from d0 to d1 and
	-- fades from a0 to nothing over secs.
	local function puffAt(
		name: string,
		color: Color3,
		cf: CFrame,
		flat: boolean,
		d0: number,
		d1: number,
		a0: number,
		secs: number
	)
		local p = take(name, if flat then Enum.PartType.Cylinder else Enum.PartType.Ball, color)
		p.Size = if flat then Vector3.new(tune.splatThick, d0, d0) else Vector3.new(d0, d0, d0)
		p.Transparency = a0
		p.CFrame = cf
		table.insert(puffs, { part = p, age = 0, secs = secs, d0 = d0, d1 = d1, a0 = a0, flat = flat })
	end

	-- what this screen has drawn, by key; a frame's stamp says it was seen this time round (no table made a frame)
	local stamp = 0
	local ballSeen: { [number]: number } = {}
	local MUZZLE = Color3.fromRGB(236, 236, 230)

	local function drawBalls(place: Place)
		stamp += 1
		for _, ball in show.balls do
			if not ball.born then
				continue
			end
			ballSeen[ball.key] = stamp
			local had: Part? = balls[ball.key]
			local p: Part
			local wx, wy, wz = ArenaModule.toWorld(place, ball.x, ball.y, ball.z)
			local at = Vector3.new(wx, wy, wz)
			if had == nil then
				local d = Contract.Rules.ballRadius * 2
				p = take("Ball", Enum.PartType.Ball, teamColor(ball.team))
				p.Size = Vector3.new(d, d, d)
				p.Material = Enum.Material.Neon
				balls[ball.key] = p
				-- the puff of air out of the muzzle, where a ball is first drawn leaving it
				if ball.age <= tune.muzzlePuffAge then
					puffAt("MuzzlePuff", MUZZLE, CFrame.new(at), false, 0.3, 1.1, 0.45, tune.muzzlePuffSecs)
				end
			else
				p = had
			end
			p.CFrame = CFrame.new(at)
			-- the streak: a short tail back along the flight, never longer than the ball has flown (none
			-- at the muzzle). It is what lets the eye follow a ball at speed and read its drop. A stretched
			-- sphere (round at the ball, thinning away from it), not a box.
			local vx, vy, vz = ball.vx, ball.vy - show.feel.ballDrop * ball.age, ball.vz
			local speed = math.sqrt(vx * vx + vy * vy + vz * vz)
			local long = math.min(tune.ballStreak, ball.age) * speed
			local tail: Part? = streaks[ball.key]
			if long > 0.2 then
				local t: Part
				if tail == nil then
					t = take("Streak", Enum.PartType.Block, teamColor(ball.team))
					t.Material = Enum.Material.Neon
					t.Transparency = tune.ballStreakFade
					if t:FindFirstChildOfClass("SpecialMesh") == nil then
						local mesh = Instance.new("SpecialMesh")
						mesh.MeshType = Enum.MeshType.Sphere
						mesh.Parent = t
					end
					streaks[ball.key] = t
				else
					t = tail
				end
				local dx, dy, dz = ArenaModule.dirToWorld(place, vx / speed, vy / speed, vz / speed)
				local thick = Contract.Rules.ballRadius * 1.2
				t.Size = Vector3.new(thick, thick, long)
				t.CFrame = CFrame.lookAt(at, at + Vector3.new(dx, dy, dz)) * CFrame.new(0, 0, long / 2)
			elseif tail then
				release(tail)
				streaks[ball.key] = nil
			end
		end
		for key, p in balls do
			if ballSeen[key] ~= stamp then
				release(p)
				balls[key] = nil
				ballSeen[key] = nil
			end
		end
		for key, p in streaks do
			if not balls[key] then
				release(p)
				streaks[key] = nil
			end
		end
	end

	-- THE PAINT ON THE BUILDING (decision D57). A splat is a blot (one part, a thin disc, its size, shape and turn
	-- from the ball's id so every screen draws the same one) and, while it is among the newest
	-- Tuning.splatDetail, the rest of it: the thick of the paint at its middle in a lighter shade, two lobes
	-- that break its round edge, and a few drops flung out past it, each only where the face it would lie on
	-- is really there (a drop never hangs in the air past a rail's edge or goes into the wall beside). Each
	-- new splat lies a hair over the one before (Tuning.splatLayers), so two that overlap never flicker. It is
	-- wet and glossy as it lands and dries matte and a shade darker after splatDrySecs; the oldest of a full
	-- pool fade out towards the end instead of vanishing.
	type Paint = {
		main: Part,
		bits: { Part },
		core: Part?, -- the lighter middle, among the bits
		detail: boolean,
		cf: CFrame,
		d: number,
		aspect: number,
		team: number,
		wet: boolean,
		dryAt: number,
		fade: number,
		seen: number,
		splat: ShowCore.Splat,
	}
	local paints: { [number]: Paint } = {}
	local wetPaint: { Paint } = {}
	local layer = 0
	local clock = 0

	-- a number in [0, 1) from a splat's ids and a salt: the same on every screen
	local function hash(a: number, b: number, salt: number): number
		local h = (a * 73856093 + b * 19349663 + salt * 83492791) % 2147483647
		h = (h * 48271) % 2147483647
		return h / 2147483647
	end

	-- Does a piece of paint reaching `reach` studs out from the splat's point, in the direction (u, v) of the
	-- splat's own face, lie on the face the splat is on? (The arena's own ball test, from just off the face.)
	local function onFace(place: Place, paint: Paint, u: number, v: number, reach: number): boolean
		local s = paint.splat
		local nx, ny, nz = Wire.normalOf(s.face)
		local len = math.sqrt(u * u + v * v)
		if len < 1e-6 then
			return true
		end
		local edge = paint.cf * Vector3.new(0, u / len * reach, v / len * reach)
		local ex, ey, ez = ArenaModule.toLocal(place, edge.X, edge.Y, edge.Z)
		-- back onto the splat's plane, then from a little off it to a little behind it
		local off = (ex - s.x) * nx + (ey - s.y) * ny + (ez - s.z) * nz
		ex, ey, ez = ex - nx * off, ey - ny * off, ez - nz * off
		local o = 0.3
		local f, hx, hy, hz =
			show.arena.sweep(ex + nx * o, ey + ny * o, ez + nz * o, ex - nx * o, ey - ny * o, ez - nz * o)
		return f ~= nil and math.abs(f * 2 * o - o) < 0.06 and hx * nx + hy * ny + hz * nz > 0.99
	end

	local function paintPiece(
		paint: Paint,
		color: Color3,
		u: number,
		v: number,
		w: number,
		h: number,
		lift: number
	): Part
		local p = take("SplatBit", Enum.PartType.Cylinder, color)
		p.Size = Vector3.new(tune.splatThick, w, h)
		p.CFrame = paint.cf * CFrame.new(lift, u, v)
		p.Reflectance = if paint.wet then tune.splatGloss else 0
		p.Transparency = paint.fade
		table.insert(paint.bits, p)
		return p
	end

	local function addDetail(place: Place, paint: Paint)
		local s, d, aspect = paint.splat, paint.d, paint.aspect
		local colors = ink(paint.team)
		local wet = paint.wet
		-- the thick of it, a little off the middle
		local ca = hash(s.ball, s.by, 11) * 2 * math.pi
		local cu, cv = math.cos(ca) * d * 0.06, math.sin(ca) * d * 0.06
		local reach = d * 0.31
		if
			onFace(place, paint, 1, 0, reach)
			and onFace(place, paint, -1, 0, reach)
			and onFace(place, paint, 0, 1, reach)
			and onFace(place, paint, 0, -1, reach)
		then
			local core = if wet then colors[3] else colors[4]
			paint.core = paintPiece(paint, core, cu, cv, d * 0.5, d * 0.5 * aspect, tune.splatLayer * 0.5)
		end
		-- two lobes, roughly opposite, breaking the edge
		local la = hash(s.ball, s.by, 12) * 2 * math.pi
		for k = 0, 1 do
			local a = la + k * (2.4 + hash(s.ball, s.by, 13 + k))
			local r = d * (0.36 + 0.1 * hash(s.ball, s.by, 15 + k))
			local size = d * (0.36 + 0.14 * hash(s.ball, s.by, 17 + k))
			local u, v = math.cos(a) * r, math.sin(a) * r * aspect
			if onFace(place, paint, u, v, math.sqrt(u * u + v * v) + size / 2) then
				paintPiece(paint, if wet then colors[1] else colors[2], u, v, size, size, 0)
			end
		end
		-- the drops flung out past it
		for k = 0, tune.splatDrops - 1 do
			local a = hash(s.ball, s.by, 21 + k) * 2 * math.pi
			local r = d * (0.62 + 0.36 * hash(s.ball, s.by, 31 + k))
			local size = d * (0.07 + 0.09 * hash(s.ball, s.by, 41 + k))
			local u, v = math.cos(a) * r, math.sin(a) * r
			if onFace(place, paint, u, v, r + size / 2) then
				paintPiece(paint, if wet then colors[1] else colors[2], u, v, size, size, 0)
			end
		end
	end

	local function dropDetail(paint: Paint)
		for _, p in paint.bits do
			release(p)
		end
		table.clear(paint.bits)
		paint.core = nil
	end

	local function newPaint(place: Place, s: ShowCore.Splat, wet: boolean): Paint
		local pick = (s.ball + s.by * 7) % 6
		local d = splatSizes[pick % 3 + 1] * (1 + tune.splatJitter * hash(s.ball, s.by, 1))
		local aspect = if pick >= 3 then 0.7 + 0.1 * hash(s.ball, s.by, 2) else 0.9 + 0.1 * hash(s.ball, s.by, 2)
		layer = (layer + 1) % tune.splatLayers
		local lift = tune.splatLift + layer * tune.splatLayer
		local nx, ny, nz = Wire.normalOf(s.face)
		local wx, wy, wz = ArenaModule.toWorld(place, s.x + nx * lift, s.y + ny * lift, s.z + nz * lift)
		local dx, dy, dz = ArenaModule.dirToWorld(place, nx, ny, nz)
		local at = Vector3.new(wx, wy, wz)
		local normal = Vector3.new(dx, dy, dz)
		-- a cylinder's flat faces look along its own X: turn X onto the wall's normal
		local up = if math.abs(dy) > 0.9 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0)
		local cf = if normal.Magnitude > 0.5
			then CFrame.lookAt(at, at + normal, up) * CFrame.Angles(0, math.pi / 2, 0)
			else CFrame.new(at)
		cf *= CFrame.Angles(hash(s.ball, s.by, 3) * 2 * math.pi, 0, 0)
		local colors = ink(s.team)
		local main = take("Splat", Enum.PartType.Cylinder, if wet then colors[1] else colors[2])
		main.Size = Vector3.new(tune.splatThick, d, d * aspect)
		main.CFrame = cf
		main.Reflectance = if wet then tune.splatGloss else 0
		local paint: Paint = {
			main = main,
			bits = {},
			core = nil,
			detail = false,
			cf = cf,
			d = d,
			aspect = aspect,
			team = s.team,
			wet = wet,
			dryAt = clock + tune.splatDrySecs,
			fade = 0,
			seen = 0,
			splat = s,
		}
		if wet then
			table.insert(wetPaint, paint)
		end
		return paint
	end

	local function dry(paint: Paint)
		paint.wet = false
		local colors = ink(paint.team)
		paint.main.Color = colors[2]
		paint.main.Reflectance = 0
		for _, p in paint.bits do
			p.Color = if p == paint.core then colors[4] else colors[2]
			p.Reflectance = 0
		end
	end

	local function drawWalls(place: Place)
		stamp += 1
		local walls = show.walls
		local n = #walls
		-- a handful at once are splats landing now (wet, with a splash); a pool's worth is a match joined late
		local fresh = 0
		for _, s in walls do
			if paints[s.key] == nil then
				fresh += 1
			end
		end
		local live = fresh <= tune.splashMost
		local pool = Contract.Rules.splatPool
		for i, s in walls do
			local paint = paints[s.key]
			if paint == nil then
				paint = newPaint(place, s, live)
				paints[s.key] = paint
				if live then
					local colors = ink(s.team)
					local d = paint.d
					puffAt(
						"Splash",
						colors[3],
						paint.cf * CFrame.new(tune.splatLayer, 0, 0),
						true,
						d * 0.5,
						d * 1.5,
						0.4,
						tune.splashSecs
					)
				end
			end
			paint.seen = stamp
			local rank = n - i -- 0: the newest
			local detail = rank < tune.splatDetail
			if detail ~= paint.detail then
				paint.detail = detail
				if detail then
					addDetail(place, paint)
				else
					dropDetail(paint)
				end
			end
			-- the oldest of a full pool fade on their way out
			local over = rank - (pool - tune.splatFadeCount)
			local fade = if over > 0 then tune.splatFadeMost * over / tune.splatFadeCount else 0
			if fade ~= paint.fade then
				paint.fade = fade
				paint.main.Transparency = fade
				for _, p in paint.bits do
					p.Transparency = fade
				end
			end
		end
		for key, paint in paints do
			if paint.seen ~= stamp then
				dropDetail(paint)
				release(paint.main)
				paint.wet = false
				paints[key] = nil
			end
		end
		for i = #wetPaint, 1, -1 do
			if not wetPaint[i].wet then
				table.remove(wetPaint, i)
			end
		end
	end

	-- wet paint dries (a few at a time: only the splats of the last few seconds are wet)
	local function dryPaint()
		for i = #wetPaint, 1, -1 do
			local paint = wetPaint[i]
			if not paint.wet then
				table.remove(wetPaint, i)
			elseif clock >= paint.dryAt then
				dry(paint)
				table.remove(wetPaint, i)
			end
		end
	end

	-- a blot on a body: one thin disc (it rides on the puppet, moved every frame)
	local function blot(splat: ShowCore.Splat): Part
		local pick = (splat.ball + splat.by * 7) % 6
		local d = splatSizes[pick % 3 + 1] * tune.splatOnBody
		local p = take("Splat", Enum.PartType.Cylinder, ink(splat.team)[1])
		p.Size = Vector3.new(tune.splatThick, d, if pick >= 3 then d * 0.7 else d)
		return p
	end

	local bodySeen: { [number]: number } = {}
	local function syncBodySplats()
		stamp += 1
		for id, list in show.bodies do
			local parts = bodySplats[id]
			if parts == nil then
				parts = {}
				bodySplats[id] = parts
			end
			for _, s in list do
				if not parts[s.key] then
					local p = blot(s)
					p.Parent = nil
					parts[s.key] = p
				end
				bodySeen[s.key] = stamp
			end
			for key, p in parts do
				if bodySeen[key] ~= stamp then
					bodySeen[key] = nil
					release(p)
					parts[key] = nil
				end
			end
		end
		for id, parts in bodySplats do
			if show.bodies[id] == nil then
				for key, p in parts do
					bodySeen[key] = nil
					release(p)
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
			-- your own ball met a puppet: a burst of its paint
			local wx, wy, wz = ArenaModule.toWorld(place, puff.x, puff.y, puff.z)
			puffAt("Puff", ink(puff.team)[3], CFrame.new(wx, wy, wz), false, 0.8, 2.4, 0.25, tune.puffSecs)
		end
		table.clear(show.puffs)
		for i = #puffs, 1, -1 do
			local puff = puffs[i]
			puff.age += dt
			local f = puff.age / puff.secs
			if f >= 1 then
				release(puff.part)
				puffs[i] = puffs[#puffs]
				puffs[#puffs] = nil
			else
				-- (quick to open, slow to settle)
				local e = 1 - (1 - f) * (1 - f)
				local d = puff.d0 + (puff.d1 - puff.d0) * e
				puff.part.Size = if puff.flat then Vector3.new(tune.splatThick, d, d) else Vector3.new(d, d, d)
				puff.part.Transparency = puff.a0 + (1 - puff.a0) * f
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
		clock += dt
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
		dryPaint()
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
		table.clear(paints)
		table.clear(wetPaint)
		for _, free in pools do
			for _, p in free do
				p:Destroy()
			end
		end
		table.clear(pools)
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
