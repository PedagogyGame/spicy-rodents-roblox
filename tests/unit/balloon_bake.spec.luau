--!strict
-- tools/bake/balloon (owner D48): the balloon ride's own bake, outside the town's: seven stations of at most 30 parts
-- each (a round pad of boards with a grass ring, the sign reading BALLOON RIDE, the station's name and the price, a
-- ticket stand with its flag), the two wild trees (the art's pieces as MeshParts, the trunk's collider), the balloon's
-- template (Origin, the art's pieces, the four places' spots with their eyes and facings, the burner's flame and
-- light, nothing that collides; its Collide marks) and the bird's (wings hinged), both out of sight under the ground;
-- mapped to Workspace.Expansion.Balloon by all three project files; the town bake has none of it.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Balloon = require("@shared/Rides/Balloon")
local BalloonRig = require("@shared/Rides/BalloonRig")
local BalloonPeople = require("@shared/Rides/BalloonPeople")
local EconomyRules = require("@shared/Economy/EconomyRules")
local Bake = require("../../tools/bake/balloon/Bake")

local function parts(m: any): number
	local n = 0
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

local function texts(m: any): { string }
	local out = {}
	for _, d in m:GetDescendants() do
		if d:IsA("TextLabel") then
			table.insert(out, d.Text)
		end
	end
	return out
end

return function(t)
	local folder, report = Bake.build(roblox)

	t.test("seven stations of at most 30 parts, each with its pad, sign, stand and flag", function()
		local n = 0
		for i, s in Balloon.STATIONS do
			local m = folder:FindFirstChild(`Station_{s.id}`)
			t.truthy(m ~= nil, s.id)
			n += 1
			t.truthy(parts(m) <= Bake.STATION_BUDGET, `{s.id}: {parts(m)} parts`)
			t.eq(report.models[m.Name], parts(m))
			t.eq(m:GetAttribute("Station"), i)
			local pads = 0
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") and d:GetAttribute("BalloonPad") then
					pads += 1
				end
			end
			t.truthy(pads >= 1)
			local deck = m:FindFirstChild("Deck")
			t.truthy(deck ~= nil)
			-- the deck's top is the pad's, round, PAD_RADIUS
			local top = deck.CFrame.Position.Y + deck.Size.X / 2
			t.near(top, s.y, 1e-3)
			t.near(deck.Size.Y, 2 * Balloon.PAD_RADIUS, 1e-3)
			local words = table.concat(texts(m), "|")
			t.truthy(string.find(words, "BALLOON RIDE", 1, true) ~= nil)
			t.truthy(string.find(words, s.name, 1, true) ~= nil)
			t.truthy(string.find(words, "1 Spicy Dollar", 1, true) ~= nil)
			t.truthy(m:FindFirstChild("Flag") ~= nil and m:FindFirstChild("StandCounter") ~= nil)
		end
		t.eq(n, 7)
		-- the sign's price is the wallet's (EconomyRules: S$1.00)
		t.eq(EconomyRules.PRICES.balloon_ride, 100)
		t.eq(EconomyRules.NAMES.balloon_ride, "a balloon ride")
	end)

	t.test("the two wild trees: the art turned its narrow side to the pad, the trunk's collider", function()
		local art = require("../../generated/BalloonArt") :: any
		for _, name in { "wild_a", "wild_b" } do
			local m = folder:FindFirstChild(`WildTree_{name}`)
			t.truthy(m ~= nil, name)
			-- (the review's F3: a landmark seen from the balloon from far off never pops in: always streamed)
			t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Persistent)
			local n = 0
			for _, p in m:GetDescendants() do
				if p:IsA("BasePart") then
					n += 1
				end
			end
			t.truthy(n <= 40, `{name}: {n} parts always streamed`)
			t.eq(typeof(m:GetAttribute("Foot")), "CFrame")
			local i = m:GetAttribute("Station")
			local tx, tz = Balloon.treeSpot(i)
			local foot = m:GetAttribute("Foot")
			t.near(foot.Position.X, tx :: number, 1e-3)
			t.near(foot.Position.Z, tz :: number, 1e-3)
			-- its face direction (TREES) toward the pad: local (sin face, 0, cos face)
			local s = Balloon.STATIONS[i]
			local face = Balloon.TREES[name].face
			local dir = foot:VectorToWorldSpace(roblox.Vector3.new(math.sin(face), 0, math.cos(face)))
			local dx, dz = s.x - foot.Position.X, s.z - foot.Position.Z
			local len = math.sqrt(dx * dx + dz * dz)
			t.near(dir.X * dx / len + dir.Z * dz / len, 1, 1e-3)
			t.truthy(parts(m) <= 60)
			-- every art piece, in place, visual only; the trunk's collider stands in for its girth
			t.eq(m:GetAttribute("Greybox"), false)
			for _, piece in art.trees[name].pieces do
				local p = m:FindFirstChild(piece.name)
				t.truthy(p ~= nil and p:IsA("MeshPart"), piece.name)
				t.eq(p:GetAttribute("Piece"), piece.name)
				t.eq(p:GetAttribute("Collide"), piece.collision ~= "none")
				t.eq(p.CanCollide, false)
				local want = foot * roblox.CFrame.new(piece.at[1], piece.at[2], piece.at[3])
				t.truthy((p.CFrame.Position - want.Position).Magnitude < 1e-3, piece.name)
			end
			local collider = m:FindFirstChild("TrunkCollider")
			t.truthy(collider ~= nil and collider.CanCollide == true and collider.Transparency == 1)
			-- tall: its crown well over the pad
			local top = -math.huge
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") then
					top = math.max(top, d.CFrame.Position.Y + d.Size.Y / 2)
				end
			end
			t.truthy(top - s.y > 90)
		end
	end)

	t.test(
		"the balloon's template: origin, the art, four places with eyes, the burner, nothing that collides",
		function()
			local m = folder:FindFirstChild("BalloonTemplate")
			t.truthy(m ~= nil)
			t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Persistent)
			local origin = m:FindFirstChild("Origin")
			t.truthy(origin ~= nil)
			-- out of sight: deep under North Park's pad
			local base = origin.CFrame
			t.near(base.Position.Y, Balloon.STATIONS[1].y - Bake.TEMPLATE_DEPTH, 1e-3)
			-- the art's pieces, each at its place in the balloon's frame, Collide where its collision is not none
			local art = require("../../generated/BalloonArt") :: any
			for _, piece in art.balloon.pieces do
				local p = m:FindFirstChild(if piece.name == "flame" then "Flame" else piece.name)
				t.truthy(p ~= nil and p:IsA("MeshPart"), piece.name)
				t.eq(p:GetAttribute("Collide"), piece.collision ~= "none")
				-- its group (Shared/Rides/BalloonRig): the envelope's skins breathe, the skirt sways with them
				local env = piece.name == "envelope" or piece.name == "envelope_inner" or piece.name == "skirt"
				t.eq(p:GetAttribute("Group"), if env then "envelope" else "basket")
				t.eq(p:GetAttribute("Breathe") == true, piece.name == "envelope" or piece.name == "envelope_inner")
				local rel = base:ToObjectSpace(p.CFrame).Position
				t.truthy((rel - roblox.Vector3.new(piece.at[1], piece.at[2], piece.at[3])).Magnitude < 1e-3, piece.name)
			end
			for k = 1, Balloon.SEATS do
				local spot = m:FindFirstChild(`Spot{k}`)
				t.truthy(spot ~= nil)
				local eye = spot:FindFirstChild("EyeSocket")
				t.truthy(eye ~= nil and eye:IsA("Attachment"))
				local p = Balloon.sockets().riders[k]
				local rel = base:ToObjectSpace(spot.CFrame)
				t.near(rel.Position.X, p[1], 1e-3)
				t.near(rel.Position.Z, p[3], 1e-3)
				-- facing the socket's way (the art's: the side places look out over the sides)
				local look = rel.LookVector
				t.near(look.X, -math.sin(p[4]), 1e-3)
				t.near(look.Z, -math.cos(p[4]), 1e-3)
				-- the eye over the basket's rim, at a standing person's height
				t.truthy(rel.Position.Y + eye.Position.Y > Balloon.BASKET_HEIGHT)
			end
			local flame = m:FindFirstChild("Flame")
			t.truthy(flame ~= nil and flame:FindFirstChild("Glow") ~= nil)
			t.eq(flame:FindFirstChild("Glow").Range, BalloonRig.GLOW_RANGE)
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") then
					t.eq(d.CanCollide, false)
					t.eq(d.CanQuery, false)
					t.eq(d.CanTouch, false)
				end
			end
			t.truthy(parts(m) <= 40)
			-- the basket fits the places and the envelope its height
			local top = -math.huge
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") then
					top = math.max(top, base:ToObjectSpace(d.CFrame).Position.Y + d.Size.Y / 2)
				end
			end
			t.near(top, Balloon.HEIGHT, 2)
		end
	)

	t.test("the bird: the art's body and wings, hinged at the shoulders, nothing that collides", function()
		local m = folder:FindFirstChild("BirdTemplate")
		t.truthy(m ~= nil)
		t.eq(parts(m), 3)
		t.eq(typeof(m:GetAttribute("Frame")), "CFrame")
		t.truthy(m:GetAttribute("Frame").Position.Y < Balloon.STATIONS[1].y - Bake.TEMPLATE_DEPTH)
		for _, w in { "wing_l", "wing_r" } do
			local p = m:FindFirstChild(w)
			t.eq(typeof(p:GetAttribute("Hinge")), "Vector3")
			t.eq(p.CanCollide, false)
			t.eq(p.CanQuery, false)
			t.eq(p.CanTouch, false)
		end
		-- wing_l on +X (the bird's left, +Z forward), its hinge the art's
		t.near(m:FindFirstChild("wing_l"):GetAttribute("Hinge").X, 0.11, 1e-6)
		t.near(m:FindFirstChild("wing_r"):GetAttribute("Hinge").X, -0.11, 1e-6)
		t.truthy(m:GetAttribute("Frame"):PointToObjectSpace(m:FindFirstChild("wing_l").CFrame.Position).X > 0)
	end)

	t.test("the people: a pilot and an attendant of a few parts, a cap on each", function()
		for _, role in { "pilot", "attendant" } do
			local f = BalloonPeople.figure(role, 3)
			t.eq(#f, BalloonPeople.PARTS)
			local names = {}
			for _, p in f do
				names[p.name] = true
			end
			t.truthy(names.Cap and names.Head and names.Torso)
		end
		-- the pilot's arm goes up to the burner
		for _, p in BalloonPeople.figure("pilot", 1) do
			if p.name == "HandR" then
				t.truthy(BalloonPeople.armUp(p).at[2] > p.at[2] + 2)
			end
		end
	end)

	t.test("the pilot's raised hand is on the blast valve's grip, the arm from the shoulder to it", function()
		-- (the review's V10: the hand stopped 1.1 studs short.) The pilot at its socket (the art's, else the greybox's)
		-- as Client/Rides/BalloonView stands it: CFrame.new(socket) * CFrame.Angles(0, yaw + pi, 0), face +Z.
		local sock = Balloon.sockets().pilot
		local grip = BalloonPeople.gripFor(sock)
		local a = sock[4] + math.pi
		local function toBalloon(x: number, y: number, z: number): (number, number, number)
			local c, s = math.cos(a), math.sin(a)
			return sock[1] + x * c + z * s, sock[2] + y, sock[3] - x * s + z * c
		end
		-- the grip's rubber, balloon frame (tools/blender/balloon/balloon.py build_burner)
		local g0, g1 = { 0.58, 6.94, -0.96 }, { 0.58, 6.74, -1.12 }
		local function toGrip(x: number, y: number, z: number): number
			local vx, vy, vz = g1[1] - g0[1], g1[2] - g0[2], g1[3] - g0[3]
			local u = math.clamp(
				((x - g0[1]) * vx + (y - g0[2]) * vy + (z - g0[3]) * vz) / (vx * vx + vy * vy + vz * vz),
				0,
				1
			)
			return math.sqrt((g0[1] + vx * u - x) ^ 2 + (g0[2] + vy * u - y) ^ 2 + (g0[3] + vz * u - z) ^ 2)
		end
		local hand: any, arm: any = nil, nil
		for _, p in BalloonPeople.figure("pilot", 1) do
			if p.name == "HandR" then
				hand = BalloonPeople.armUp(p, grip)
			elseif p.name == "ArmR" then
				arm = BalloonPeople.armUp(p, grip)
			end
		end
		local hx, hy, hz = toBalloon(hand.at[1], hand.at[2], hand.at[3])
		t.truthy(toGrip(hx, hy, hz) <= 0.3, `the hand {toGrip(hx, hy, hz)} studs off the grip`)
		-- the arm: one end at the shoulder, the other inside the hand
		local p, r = arm.pitch or 0, arm.roll or 0
		local ux, uy, uz = -math.sin(r), math.cos(r) * math.cos(p), math.cos(r) * math.sin(p)
		local half = arm.size[2] / 2
		local sh = BalloonPeople.SHOULDER_R
		local lo = { arm.at[1] - ux * half, arm.at[2] - uy * half, arm.at[3] - uz * half }
		local hi = { arm.at[1] + ux * half, arm.at[2] + uy * half, arm.at[3] + uz * half }
		t.truthy(math.sqrt((lo[1] - sh[1]) ^ 2 + (lo[2] - sh[2]) ^ 2 + (lo[3] - sh[3]) ^ 2) < 1e-6)
		local inHand = math.sqrt((hi[1] - hand.at[1]) ^ 2 + (hi[2] - hand.at[2]) ^ 2 + (hi[3] - hand.at[3]) ^ 2)
		t.truthy(inHand < BalloonPeople.HAND_R)
		-- (the default grip is the art socket's)
		t.deepEq(BalloonPeople.armUp(hand).at, BalloonPeople.gripFor({ 0, 0, -1.85, math.pi }))
	end)

	t.test("mapped to Workspace.Expansion.Balloon by every project file; not in the town bake", function()
		for _, f in { "default.project.json", "ci.project.json", "build.project.json" } do
			local doc = serde.decode("json", fs.readFile(f))
			local exp = doc.tree.Workspace.Expansion
			t.eq(exp.Balloon["$path"].optional, "build/Expansion_Balloon.rbxm")
		end
		if fs.isFile("build/Town.rbxm") then
			for _, root in roblox.deserializeModel(fs.readFile("build/Town.rbxm")) do
				t.eq(root:FindFirstChild("Balloon", true), nil)
			end
		end
		t.truthy(report.total < 300)
	end)
end
