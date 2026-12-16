--!strict
-- tools/bake/balloon/Bake: builds Workspace.Expansion.Balloon (owner D48, the hot air balloon ride) in memory, from
-- Shared/Rides/Balloon (where everything stands) and generated/BalloonArt (data/art/balloon.json: the art lane's
-- pieces and sizes; while a thing's pieces are empty it is the greybox). The art's pieces are baked as MeshParts the
-- way WorldGen/Factory bakes the town's tree meshes (Lune writes MeshId, InitialSize, the colour map on TextureID,
-- DoubleSided and the piece's CollisionFidelity; a SurfaceAppearance is never written: Server/Assets/BalloonArt
-- swaps in the uploaded Model's parts, with their maps and collision geometry, at runtime). Each art part carries
-- attributes Piece (its name in the JSON) and Collide (its collision is not "none"); Lune writes no collision
-- geometry, so a baked piece is Box and a tree's trunk collides through an invisible TrunkCollider cylinder instead
-- (its trunk piece visual only) until the runtime swap. tools/bake/balloon.luau writes it to
-- build/Expansion_Balloon.rbxm; the specs build it in-process. Outside the town bake: the town's 27,000-part budget is
-- untouched. Contents of the root Folder "Balloon":
--   Station_<id> x 7     (Atomic) the round landing pad (a boards deck with a grass ring; attribute BalloonPad on
--                        both: the basket stands on them; on Lookout Hill's slope the deck is a plinth down to the
--                        ground), the "BALLOON RIDE" sign with the station's name and "1 Spicy Dollar", the ticket
--                        stand with its flag. At most STATION_BUDGET parts each. Attributes Station (loop index), Id.
--   WildTree_<wild_a|b>  (Persistent: the stations' landmarks, 120-128 studs tall, seen from the balloon long before
--                        it is within the streaming radius; no pop-in) the two extra tall wild trees beside North
--                        Park's and West Meadow's pads: their trunk Balloon.treeDistance from the pad's axis, turned
--                        by Balloon.treeSpot (the art's narrowest side to the pad); attribute Foot (the tree's
--                        frame). The art's pieces (Trunk colliding, Default; the limbs and leaf cards visual only),
--                        or the greybox (a trunk, branches bending away from the pad: nothing nearer its axis than
--                        Balloon.TREE_OPEN).
--   BalloonTemplate      (Persistent) the balloon the client clones twice (Client/Rides/BalloonView): origin part
--                        "Origin" at the basket floor's centre (the balloon frame of Shared/Rides/Balloon: +Z the
--                        front); the art's ten pieces (its flame piece named "Flame") or the greybox (the basket, the
--                        envelope in gores of colour, its throat, the ropes, the burner and its flame "Flame"); a
--                        PointLight "Glow" in the Flame; Attachments Pilot, Burner on Origin; four invisible parts
--                        Spot1..4 at the rider sockets, each with an EyeSocket at EYE over the floor (the camera's
--                        first-person eye). Every part carries Group ("envelope": swayed and breathed about the
--                        mouth by Shared/Rides/BalloonRig; "basket": the rest) and the envelope's skins Breathe.
--                        The template itself collides, queries and touches nothing (the client
--                        makes its copies' Collide parts solid while landed).
--   BirdTemplate         (Persistent) one bird, +Z forward, attribute Frame (the bird's frame): the art's body,
--                        wing_l (+X), wing_r or the greybox's Body, Head, Beak, WingL (+X), WingR; each wing has
--                        attribute Hinge (its shoulder, a Vector3 in the bird's frame; a positive turn about +Z lifts
--                        the +X wing's tip).
--   The two templates stand TEMPLATE_DEPTH under North Park's pad, in the ground, out of sight.
-- Interface: build(roblox) -> (Folder, report { models = { [name]: parts }, total }); STATION_BUDGET; EYE; COLOURS;
--   TEMPLATE_DEPTH; templateFrame(roblox) -> CFrame (where the templates' frames stand)

local Balloon = require("../../../src/shared/Rides/Balloon")
local BalloonRig = require("../../../src/shared/Rides/BalloonRig")
local Height = require("../../../src/shared/World/Height")
local TerrainExtensions = require("../../../generated/TerrainExtensions")

Height.configure(TerrainExtensions :: any)

local Bake = {}

Bake.STATION_BUDGET = 30

Bake.EYE = 4.7 -- a standing rider's eye over the basket floor
Bake.TEMPLATE_DEPTH = 150 -- the templates' frames under North Park's pad
-- the envelope's gores, alternating round it (a warm red and a cream), the trim and the basket's wicker
Bake.COLOURS = table.freeze({
	goreA = { 196, 52, 44 },
	goreB = { 242, 214, 150 },
	goreC = { 232, 150, 48 },
	throat = { 120, 40, 34 },
	wicker = { 150, 108, 62 },
	wickerDark = { 104, 72, 40 },
	rope = { 214, 200, 170 },
	steel = { 70, 72, 76 },
	flame = { 255, 160, 60 },
	deck = { 140, 100, 64 },
	grass = { 92, 132, 64 },
	signBoard = { 238, 228, 200 },
	signPost = { 110, 78, 50 },
	flagRed = { 196, 52, 44 },
	bark = { 96, 70, 50 },
	barkDark = { 70, 52, 40 },
	leaf = { 70, 112, 52 },
	leafLight = { 98, 138, 62 },
	bird = { 72, 72, 80 },
	birdBelly = { 200, 196, 186 },
	beak = { 220, 160, 60 },
})

type Lib = any

local function rgb(lib: Lib, c: { number }): any
	return lib.Color3.fromRGB(c[1], c[2], c[3])
end

local function part(
	lib: Lib,
	parent: any,
	name: string,
	size: { number },
	cf: any,
	color: { number },
	material: string,
	shape: string?
): any
	local p = lib.Instance.new("Part")
	p.Name = name
	if shape == "Cylinder" then
		p.Shape = lib.Enum.PartType.Cylinder
	elseif shape == "Ball" then
		p.Shape = lib.Enum.PartType.Ball
	end
	p.Size = lib.Vector3.new(size[1], size[2], size[3])
	p.CFrame = cf
	p.Color = rgb(lib, color)
	p.Material = (lib.Enum.Material :: any)[material]
	p.Anchored = true
	p.TopSurface = lib.Enum.SurfaceType.Smooth
	p.BottomSurface = lib.Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- an ellipsoid: a Part with a sphere mesh scaled to its size
local function ellipsoid(lib: Lib, parent: any, name: string, size: { number }, cf: any, color: { number }): any
	local p = part(lib, parent, name, size, cf, color, "SmoothPlastic")
	local m = lib.Instance.new("SpecialMesh")
	m.MeshType = lib.Enum.MeshType.Sphere
	m.Parent = p
	return p
end

-- a rod (cylinder) from a to b (world or model points as Vector3), diameter d
local function rod(
	lib: Lib,
	parent: any,
	name: string,
	a: any,
	b: any,
	d: number,
	color: { number },
	material: string
): any
	local mid = (a + b) / 2
	local dir = b - a
	local len = dir.Magnitude
	-- a Cylinder's axis is its local X: look along the rod, then turn X onto it
	local cf = lib.CFrame.lookAt(mid, b) * lib.CFrame.Angles(0, math.pi / 2, 0)
	return part(lib, parent, name, { len, d, d }, cf, color, material, "Cylinder")
end

local function quiet(m: any)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
end

local function art(): any
	return require("../../../generated/BalloonArt") :: any
end

-- An art piece (generated/BalloonArt) as a MeshPart at frame * its place (WorldGen/Factory's way: in a running
-- engine a script may not assign MeshId, so each write is guarded).
local function meshPart(lib: Lib, parent: any, piece: any, frame: any, name: string?): any
	local p = lib.Instance.new("MeshPart")
	p.Name = name or piece.name
	local size = lib.Vector3.new(piece.size[1], piece.size[2], piece.size[3])
	pcall(function()
		p.MeshId = piece.mesh
	end)
	pcall(function()
		p.InitialSize = size
	end)
	pcall(function()
		p.DoubleSided = piece.doubleSided == true
	end)
	-- (a Lune-written MeshPart has no collision geometry: Box, BUILD_PLAN §1 rule 9; the uploaded part swapped in at
	-- runtime brings the piece's own Hull / Default / Box)
	pcall(function()
		p.CollisionFidelity = lib.Enum.CollisionFidelity.Box
	end)
	if piece.surface and piece.surface.color then
		pcall(function()
			p.TextureID = piece.surface.color
		end)
	end
	p.Size = size
	local rot = piece.rot or { 0, 0, 0 }
	p.CFrame = frame
		* lib.CFrame.new(piece.at[1], piece.at[2], piece.at[3])
		* lib.CFrame.fromOrientation(math.rad(rot[1]), math.rad(rot[2]), math.rad(rot[3]))
	local c = piece.colour or { 163, 162, 165 }
	p.Color = rgb(lib, c)
	local mat = (lib.Enum.Material :: any)[piece.material or "SmoothPlastic"]
	p.Material = mat or lib.Enum.Material.SmoothPlastic
	p.Anchored = true
	local solid = piece.collision ~= "none"
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p:SetAttribute("Piece", piece.name)
	p:SetAttribute("Collide", solid)
	p.Parent = parent
	return p
end

function Bake.templateFrame(lib: Lib): any
	local s = Balloon.STATIONS[1]
	return lib.CFrame.new(s.x, s.y - Bake.TEMPLATE_DEPTH, s.z)
end

local function count(m: any): number
	local n = 0
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

local function label(lib: Lib, face: any, text: string, y0: number, y1: number, color: { number }, font: any)
	local tl = lib.Instance.new("TextLabel")
	tl.Name = "Line"
	tl.BackgroundTransparency = 1
	tl.Size = lib.UDim2.new(1, 0, y1 - y0, 0)
	tl.Position = lib.UDim2.new(0, 0, y0, 0)
	tl.Text = text
	tl.TextScaled = true
	-- FontFace, not Font: the enum alias does not serialise from Lune
	tl.FontFace = lib.Font.fromEnum(font)
	tl.TextColor3 = rgb(lib, color)
	tl.Parent = face
end

-- ===== a station =====

local function lowestGround(x: number, z: number, r: number): (number, number)
	local lo, hi = math.huge, -math.huge
	for rr = 0, r, 1 do
		for a = 0, 63 do
			local th = a * math.pi / 32
			local h = Height.at(x + rr * math.cos(th), z + rr * math.sin(th))
			lo, hi = math.min(lo, h), math.max(hi, h)
		end
	end
	return lo, hi
end

function Bake.station(lib: Lib, parent: any, i: number): any
	local s = Balloon.STATIONS[i]
	local C = Bake.COLOURS
	local m = lib.Instance.new("Model")
	m.Name = `Station_{s.id}`
	m:SetAttribute("Station", i)
	m:SetAttribute("Id", s.id)
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Atomic
	local V, CF = lib.Vector3, lib.CFrame
	-- the deck: boards, its top the pad's, down to below the lowest ground under it (a plinth on a slope)
	local R = Balloon.PAD_RADIUS
	local lo = lowestGround(s.x, s.z, R)
	local bottom = lo - 0.6
	local h = s.y - bottom
	local upright = CF.Angles(0, 0, math.pi / 2) -- a cylinder's axis (X) turned upright
	local deck = part(
		lib,
		m,
		"Deck",
		{ h, 2 * R, 2 * R },
		CF.new(s.x, bottom + h / 2, s.z) * upright,
		C.deck,
		"WoodPlanks",
		"Cylinder"
	)
	deck:SetAttribute("BalloonPad", true)
	local ring = part(
		lib,
		m,
		"GrassRing",
		{ 0.1, 2 * (R - 3.2), 2 * (R - 3.2) },
		CF.new(s.x, s.y + 0.05, s.z) * upright,
		C.grass,
		"Grass",
		"Cylinder"
	)
	ring:SetAttribute("BalloonPad", true)
	ring.CanCollide = false
	-- the sign: two posts and a board facing the way people come (the balloon's front)
	local sx, _, sz, syaw = Balloon.signSpot(i)
	local g = Height.at(sx, sz)
	local signCf = CF.new(sx, g, sz) * CF.Angles(0, syaw, 0)
	for k, off in { -2.6, 2.6 } do
		part(lib, m, `SignPost{k}`, { 0.5, 6.6, 0.5 }, signCf * CF.new(off, 2.8, 0), C.signPost, "Wood")
	end
	local board = part(lib, m, "SignBoard", { 6.4, 3.6, 0.3 }, signCf * CF.new(0, 4.4, 0), C.signBoard, "Wood")
	for _, faceName in { "Front", "Back" } do
		local sg = lib.Instance.new("SurfaceGui")
		sg.Name = `Words{faceName}`
		sg.Face = (lib.Enum.NormalId :: any)[faceName]
		sg.SizingMode = lib.Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 40
		sg.Parent = board
		label(lib, sg, "BALLOON RIDE", 0.04, 0.4, C.flagRed, lib.Enum.Font.GothamBlack)
		label(lib, sg, s.name, 0.42, 0.7, { 60, 46, 34 }, lib.Enum.Font.GothamBold)
		label(lib, sg, "1 Spicy Dollar", 0.72, 0.96, { 60, 46, 34 }, lib.Enum.Font.Gotham)
	end
	-- the ticket stand and its flag
	local fx, _, fz = Balloon.flagSpot(i)
	local fg = Height.at(fx, fz)
	local standCf = CF.new(fx, fg, fz) * CF.Angles(0, s.yaw, 0)
	part(lib, m, "StandCounter", { 3.2, 3.4, 1.6 }, standCf * CF.new(0, 1.7, 0), C.deck, "WoodPlanks")
	part(lib, m, "StandTop", { 3.6, 0.25, 2 }, standCf * CF.new(0, 3.5, 0), C.signPost, "Wood")
	part(lib, m, "StandStripe", { 3.25, 0.6, 1.65 }, standCf * CF.new(0, 2.6, 0), C.flagRed, "Fabric")
	part(lib, m, "FlagPole", { 0.3, 11, 0.3 }, standCf * CF.new(1.9, 5.5, 0), C.steel, "Metal")
	part(lib, m, "Flag", { 0.08, 1.8, 2.8 }, standCf * CF.new(1.9, 9.9, -1.5), C.flagRed, "Fabric")
	part(lib, m, "FlagStripe", { 0.1, 0.5, 2.8 }, standCf * CF.new(1.9, 9.9, -1.5), C.goreB, "Fabric")
	part(lib, m, "FlagTop", { 0.5, 0.5, 0.5 }, standCf * CF.new(1.9, 11.1, 0), C.goreC, "Metal", "Ball")
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = d.Size.Magnitude > 3
		end
	end
	local _ = V
	m.Parent = parent
	return m
end

-- ===== a wild tree =====

-- The tree frame: origin the trunk's foot, +Z toward the pad. Branches leave the trunk at heights up the trunk and
-- head out on bearings in the back half (away from the pad), kinking and climbing; a leaf clump at each tip and
-- elbow. Every point is held TREE_OPEN + its size from the pad's axis (at (0, 0, TREE_DISTANCE) in this frame).
local TREE_BRANCHES = table.freeze({
	-- { leaves the trunk at (fraction of the height), bearing (degrees, 0 = toward the pad, 180 = away), reach,
	--   rise, kink (degrees the outer half turns) }
	{ 0.30, 120, 26, 10, -25 },
	{ 0.36, -135, 30, 6, 30 },
	{ 0.44, 175, 34, 16, -20 },
	{ 0.50, 95, 24, 18, 35 },
	{ 0.55, -95, 26, 14, -30 },
	{ 0.62, 150, 30, 20, 25 },
	{ 0.68, -160, 28, 22, -15 },
	{ 0.74, 115, 22, 20, -35 },
	{ 0.80, -120, 20, 18, 30 },
	{ 0.86, 180, 16, 14, 0 },
})

function Bake.wildTree(lib: Lib, parent: any, i: number): any
	local s = Balloon.STATIONS[i]
	local C = Bake.COLOURS
	local CF, V = lib.CFrame, lib.Vector3
	local tx, tz, tyaw = Balloon.treeSpot(i)
	assert(tx and tz and tyaw, "balloon bake: no tree at " .. s.id)
	local treeArt = art().trees[s.tree :: string] or {}
	local H = treeArt.height or 120
	local trunkR = treeArt.trunkRadius or 4
	local foot = Height.at(tx :: number, tz :: number) - 1
	-- the art's frame (its TREES.face toward the pad); the greybox's own frame turns its local +Z to the pad
	local artFrame = CF.new(tx :: number, foot + 1, tz :: number) * CF.Angles(0, tyaw :: number, 0)
	local face = Balloon.TREES[s.tree :: string].face
	local frame = CF.new(tx :: number, foot, tz :: number) * CF.Angles(0, (tyaw :: number) + face, 0)
	local m = lib.Instance.new("Model")
	m.Name = `WildTree_{s.tree}`
	m:SetAttribute("Station", i)
	m:SetAttribute("Tree", s.tree)
	m:SetAttribute("Greybox", true)
	m:SetAttribute("Foot", artFrame) -- the art's frame (its pieces' place: Server/Assets/BalloonArt)
	-- (Persistent, as the sky lift's skyline masts: every client has it from far off; BalloonArt swaps the art's
	-- pieces inside this same Model, so the mode holds)
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Persistent
	if treeArt.pieces and #treeArt.pieces > 0 then
		-- the art: its pieces about the trunk's foot (the roots dip under the ground: the foot is the ground)
		m:SetAttribute("Greybox", false)
		for _, piece in treeArt.pieces do
			local p = meshPart(lib, m, piece, artFrame)
			p.CastShadow = true
			if piece.collision ~= "none" then
				-- (its box would be an invisible wall round the roots: the collider is the trunk's own girth)
				p.CanCollide = false
				p.CanQuery = false
			end
		end
		local r = treeArt.trunkRadius or 5
		local collider = part(
			lib,
			m,
			"TrunkCollider",
			{ H * 0.4, 2 * r, 2 * r },
			artFrame * CF.new(0, H * 0.2 - 1, 0) * CF.Angles(0, 0, math.pi / 2),
			C.bark,
			"Wood",
			"Cylinder"
		)
		collider.Transparency = 1
		collider.CanCollide = true
		collider.CanQuery = true
		collider.CanTouch = false
		collider.CastShadow = false
		collider:SetAttribute("Collider", true)
		m.Parent = parent
		return m
	end
	local function W(x: number, y: number, z: number): any
		return frame * V.new(x, y, z)
	end
	-- the pad's axis in the tree frame (the greybox's local +Z toward the pad: TREES.face 0)
	local padZ = Balloon.treeDistance(s.tree :: string)
	local open = Balloon.TREE_OPEN
	local function clampAway(x: number, z: number, keep: number): (number, number)
		local dx, dz = x, z - padZ
		local d = math.sqrt(dx * dx + dz * dz)
		local need = open + keep
		if d < need then
			local k = need / math.max(d, 1e-6)
			return dx * k, padZ + dz * k
		end
		return x, z
	end
	-- the trunk: five tapering, leaning pieces
	local pts = {}
	local lean = { { 0, 0 }, { -0.6, -0.4 }, { 0.8, -1.4 }, { -0.4, -2.6 }, { 0.6, -3.2 }, { 0, -3.6 } }
	for k = 0, 5 do
		table.insert(pts, { lean[k + 1][1], H * 0.9 * k / 5, lean[k + 1][2] })
	end
	for k = 1, 5 do
		local a, b = pts[k], pts[k + 1]
		local r = trunkR * (1 - 0.15 * (k - 1))
		rod(
			lib,
			m,
			`Trunk{k}`,
			W(a[1], a[2] - (if k == 1 then 1 else 0.5), a[3]),
			W(b[1], b[2] + 0.5, b[3]),
			2 * r,
			if k % 2 == 0 then C.barkDark else C.bark,
			"Wood"
		)
	end
	-- the root flare
	ellipsoid(lib, m, "RootFlare", { trunkR * 3.6, 5, trunkR * 3.6 }, frame * CF.new(0, 1.5, -0.2), C.barkDark)
	-- the branches and their clumps
	local reach = math.min(treeArt.canopyRadius or 40, 40)
	local k = 0
	for _, br in TREE_BRANCHES do
		k += 1
		local y0 = H * br[1]
		local th = math.rad(br[2])
		local L = br[3] * reach / 40
		local x0, z0 = 0, -1.4
		local mx, mz = x0 + math.sin(th) * L * 0.55, z0 + math.cos(th) * L * 0.55
		local th2 = th + math.rad(br[5])
		local ex, ez = mx + math.sin(th2) * L * 0.45, mz + math.cos(th2) * L * 0.45
		local clump = 9 + (k % 3) * 2
		mx, mz = clampAway(mx, mz, 4)
		ex, ez = clampAway(ex, ez, clump)
		local ym, ye = y0 + br[4] * 0.45, y0 + br[4]
		local d = math.max(1.2, trunkR * 0.55 * (1 - br[1] * 0.6))
		rod(lib, m, `Branch{k}a`, W(x0, y0, z0), W(mx, ym, mz), d, C.bark, "Wood")
		rod(lib, m, `Branch{k}b`, W(mx, ym, mz), W(ex, ye, ez), d * 0.7, C.barkDark, "Wood")
		ellipsoid(
			lib,
			m,
			`Leaves{k}`,
			{ clump * 2, clump * 1.3, clump * 2 },
			CF.new(W(ex, ye + clump * 0.2, ez)) * CF.Angles(0, th2, 0),
			if k % 2 == 0 then C.leaf else C.leafLight
		)
	end
	-- the crown
	local cx, cz = clampAway(0.4, -6, 14)
	ellipsoid(lib, m, "Crown", { 28, 18, 28 }, CF.new(W(cx, H * 0.9, cz)), C.leaf)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = string.sub(d.Name, 1, 5) == "Trunk"
		end
	end
	m.Parent = parent
	return m
end

-- ===== the balloon =====

function Bake.balloonTemplate(lib: Lib, parent: any): any
	local C = Bake.COLOURS
	local CF, V = lib.CFrame, lib.Vector3
	local balloonArt = art().balloon or {}
	local H = balloonArt.height or Balloon.HEIGHT
	local ER = balloonArt.envelopeRadius or Balloon.ENVELOPE_RADIUS
	local BR = balloonArt.basketRadius or Balloon.BASKET_RADIUS
	local BH = Balloon.BASKET_HEIGHT
	local sockets = Balloon.sockets()
	local m = lib.Instance.new("Model")
	m.Name = "BalloonTemplate"
	m:SetAttribute("Template", true)
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Persistent
	local origin = part(lib, m, "Origin", { 0.2, 0.2, 0.2 }, CF.new(), C.steel, "SmoothPlastic")
	origin.Transparency = 1
	m.PrimaryPart = origin
	local upright = CF.Angles(0, 0, math.pi / 2)
	local burner = sockets.burner
	local bY = burner[2]
	local flame
	if balloonArt.pieces and #balloonArt.pieces > 0 then
		-- the art: its pieces about the basket floor's centre; its flame piece is the Flame
		for _, piece in balloonArt.pieces do
			local p = meshPart(lib, m, piece, CF.new(), if piece.name == "flame" then "Flame" else nil)
			if piece.name == "flame" then
				flame = p
			end
		end
	else
		flame = Bake.greyBalloon(lib, m, H, ER, BR, BH, bY, burner)
	end
	assert(flame ~= nil, "balloon bake: the balloon has no flame")
	flame.Transparency = 1
	flame.CastShadow = false
	-- the groups the client draws on their own frames (Shared/Rides/BalloonRig): the envelope's parts sway and
	-- breathe about the mouth, everything else rides on the basket's
	for _, d in m:GetChildren() do
		if d:IsA("BasePart") then
			local group, breathes = BalloonRig.groupOf(d.Name, d:GetAttribute("Piece"))
			d:SetAttribute("Group", group)
			if breathes then
				d:SetAttribute("Breathe", true)
			end
		end
	end
	local glow = lib.Instance.new("PointLight")
	glow.Name = "Glow"
	glow.Color = rgb(lib, C.flame)
	glow.Brightness = BalloonRig.GLOW_BRIGHTNESS
	glow.Range = BalloonRig.GLOW_RANGE
	glow.Enabled = false
	glow.Parent = flame
	-- the sockets
	local pilot = lib.Instance.new("Attachment")
	pilot.Name = "Pilot"
	pilot.CFrame = CF.new(sockets.pilot[1], sockets.pilot[2], sockets.pilot[3]) * CF.Angles(0, sockets.pilot[4], 0)
	pilot.Parent = origin
	local ba = lib.Instance.new("Attachment")
	ba.Name = "Burner"
	ba.Position = V.new(burner[1], bY, burner[3])
	ba.Parent = origin
	for k = 1, Balloon.SEATS do
		local p = sockets.riders[k]
		local spot = part(
			lib,
			m,
			`Spot{k}`,
			{ 0.2, 0.2, 0.2 },
			CF.new(p[1], p[2] + 0.1, p[3]) * CF.Angles(0, p[4], 0),
			C.steel,
			"SmoothPlastic"
		)
		spot.Transparency = 1
		spot:SetAttribute("Seat", k)
		local eye = lib.Instance.new("Attachment")
		eye.Name = "EyeSocket"
		eye.Position = V.new(0, Bake.EYE - 0.1, 0)
		eye.Parent = spot
	end
	quiet(m)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = d.Name ~= "Flame" and d.Size.Magnitude > 6
		end
	end
	-- out of sight
	local at = Bake.templateFrame(lib)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CFrame = at * d.CFrame
		end
	end
	m.Parent = parent
	return m
end

-- The greybox balloon (no art yet) into m: returns its Flame.
function Bake.greyBalloon(
	lib: Lib,
	m: any,
	H: number,
	ER: number,
	BR: number,
	BH: number,
	bY: number,
	burner: { number }
): any
	local C = Bake.COLOURS
	local CF, V = lib.CFrame, lib.Vector3
	local upright = CF.Angles(0, 0, math.pi / 2)
	-- the basket: wicker walls (a cylinder) down to the skids, a darker rim, four posts up to the burner frame
	local basket = part(
		lib,
		m,
		"Basket",
		{ BH + Balloon.SKIDS, 2 * BR, 2 * BR },
		CF.new(0, (BH - Balloon.SKIDS) / 2, 0) * upright,
		C.wicker,
		"Fabric",
		"Cylinder"
	)
	basket:SetAttribute("Collide", true)
	part(
		lib,
		m,
		"Rim",
		{ 0.4, 2 * BR + 0.4, 2 * BR + 0.4 },
		CF.new(0, BH, 0) * upright,
		C.wickerDark,
		"Wood",
		"Cylinder"
	)
	-- the burner frame over the riders' heads, the burner and the flame
	local throatY = H - 2 * ER - 2
	for k = 0, 3 do
		local a = math.pi / 4 + k * math.pi / 2
		local rx, rz = math.cos(a) * (BR - 0.2), math.sin(a) * (BR - 0.2)
		rod(lib, m, `Post{k + 1}`, V.new(rx, BH, rz), V.new(rx * 0.35, bY - 0.6, rz * 0.35), 0.18, C.steel, "Metal")
		-- the ropes from the basket's rim to the envelope's throat
		rod(
			lib,
			m,
			`Rope{k + 1}`,
			V.new(rx, BH, rz),
			V.new(math.cos(a) * 3.6, throatY, math.sin(a) * 3.6),
			0.12,
			C.rope,
			"Fabric"
		)
	end
	part(lib, m, "Burner", { 1.4, 1.2, 1.4 }, CF.new(burner[1], bY, burner[3]) * upright, C.steel, "Metal", "Cylinder")
	local flame = ellipsoid(lib, m, "Flame", { 0.9, 3.2, 0.9 }, CF.new(burner[1], bY + 2.2, burner[3]), C.flame)
	flame.Material = lib.Enum.Material.Neon
	-- the envelope: four crossed lenses make eight gores of alternating colour, a throat tapering under them
	local cy = H - ER
	for k = 0, 3 do
		local col = if k % 2 == 0 then C.goreA else C.goreB
		ellipsoid(
			lib,
			m,
			`Gore{k + 1}`,
			{ 2 * ER, 2 * ER * 1.08, 2 * ER * 0.78 },
			CF.new(0, cy, 0) * CF.Angles(0, k * math.pi / 4, 0),
			col
		)
	end
	ellipsoid(lib, m, "Crown", { ER * 0.9, ER * 0.5, ER * 0.9 }, CF.new(0, H - ER * 0.2, 0), C.goreC)
	ellipsoid(lib, m, "Skirt", { ER * 1.25, ER * 1.4, ER * 1.25 }, CF.new(0, cy - ER * 0.55, 0), C.goreA)
	part(lib, m, "Throat", { 3.2, 7, 7 }, CF.new(0, throatY + 1.6, 0) * upright, C.throat, "Fabric", "Cylinder")
	local _ = V
	return flame
end

function Bake.birdTemplate(lib: Lib, parent: any): any
	local C = Bake.COLOURS
	local CF, V = lib.CFrame, lib.Vector3
	local birdArt = art().bird or {}
	local span = birdArt.wingspan or 2.5
	local m = lib.Instance.new("Model")
	m.Name = "BirdTemplate"
	m:SetAttribute("Template", true)
	m.ModelStreamingMode = lib.Enum.ModelStreamingMode.Persistent
	if birdArt.pieces and #birdArt.pieces > 0 then
		for _, piece in birdArt.pieces do
			local p = meshPart(lib, m, piece, CF.new())
			if piece.name == "body" then
				m.PrimaryPart = p
			end
			if piece.wing and piece.hinge then
				p:SetAttribute("Hinge", V.new(piece.hinge[1], piece.hinge[2], piece.hinge[3]))
			end
		end
	else
		local body = ellipsoid(lib, m, "Body", { 0.45, 0.4, 1.1 }, CF.new(), C.bird)
		m.PrimaryPart = body
		ellipsoid(lib, m, "Head", { 0.34, 0.32, 0.34 }, CF.new(0, 0.12, 0.55), C.bird)
		part(lib, m, "Beak", { 0.08, 0.08, 0.28 }, CF.new(0, 0.1, 0.8), C.beak, "SmoothPlastic")
		local half = span / 2
		-- (+Z forward: the bird's left wing is on +X)
		for _, side in { 1, -1 } do
			local w = part(
				lib,
				m,
				if side > 0 then "WingL" else "WingR",
				{ half, 0.06, 0.5 },
				CF.new(side * (0.18 + half / 2), 0.05, 0.05),
				C.bird,
				"SmoothPlastic"
			)
			w:SetAttribute("Hinge", V.new(side * 0.18, 0.05, 0.05))
		end
	end
	quiet(m)
	local at = Bake.templateFrame(lib) * CF.new(0, -20, 0)
	m:SetAttribute("Frame", at) -- the bird's frame (its pieces' offsets are taken from it)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = false
			d.CFrame = at * d.CFrame
		end
	end
	m.Parent = parent
	return m
end

function Bake.build(lib: Lib): (any, { models: { [string]: number }, total: number })
	local folder = lib.Instance.new("Folder")
	folder.Name = "Balloon"
	local report = { models = {} :: { [string]: number }, total = 0 }
	local function add(m: any)
		local n = count(m)
		report.models[m.Name] = n
		report.total += n
	end
	for i, s in Balloon.STATIONS do
		add(Bake.station(lib, folder, i))
		if s.tree then
			add(Bake.wildTree(lib, folder, i))
		end
	end
	add(Bake.balloonTemplate(lib, folder))
	add(Bake.birdTemplate(lib, folder))
	return folder, report
end

return Bake
