--!strict
-- tests/isolated/balloon_view.luau: cases for tests/unit/balloon_view.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Client/Rides/BalloonView on the fake engine: two balloons cloned from a BalloonTemplate built here to the bake's
-- interface (tools/bake/balloon/Bake's header: Origin, Spot1..4 with EyeSocket, Flame with Glow), placed every frame
-- from the shared clock in one BulkMoveTo; each place's spot on BalloonRig's basket (within a few tenths of the
-- server's socket); the envelope on its own frame, breathing; the flame from its foot and the light in a burst; the
-- art swapped in place when the template is marked; riders standing at their places facing their way (a sky lift
-- rider left alone); the birds only for this player's rider in the air (at most one flock, nothing that collides,
-- gone on the pad); far balloons out of the world; the station prompts (step off for this player's rider, hidden
-- when full); the words, the outside view's zoom, AnimationDriver's standing riders and PossessionClient's balloon
-- words; stop().
-- Interface: return function(t) (the spec shape)
local Balloon = require("@shared/Rides/Balloon")
local BalloonBirds = require("@shared/Rides/BalloonBirds")
local BalloonRig = require("@shared/Rides/BalloonRig")
local BalloonView = require("@client/Rides/BalloonView")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local PossessionClient = require("@client/Possession/PossessionClient")
local CameraRig = require("@client/Camera/CameraRig")
local FakeEngine = require("@tests/lib/FakeEngine")
local roblox = require("@lune/roblox")

local CF = roblox.CFrame
local CFrame = roblox.CFrame
local V3 = roblox.Vector3
local EPOCH = 7000
local DT = 1 / 60

type Rig = { now: number, moves: number, parts: number, folder: any }

local function part(name: string, cf: any, size: any, parent: any): any
	local p = FakeEngine.new("Part", name)
	rawset(p, "CFrame", cf)
	rawset(p, "Size", size)
	p.Anchored = true
	p.CanCollide = true
	p.Parent = parent
	return p
end

local function newRig(): Rig
	local rig: Rig = { now = EPOCH, moves = 0, parts = 0, folder = nil }
	local ws = FakeEngine.workspace()
	rawset(ws, "BulkMoveTo", function(_self: any, parts: { any }, cframes: { any }, _mode: any)
		assert(#parts == #cframes, "BulkMoveTo: as many frames as parts")
		rig.moves += 1
		rig.parts += #parts
		for i, p in parts do
			rawset(p, "CFrame", cframes[i])
		end
	end)
	rawset(ws, "GetServerTimeNow", function(_self: any): number
		return rig.now
	end)
	game:GetService("ReplicatedStorage"):SetAttribute(Balloon.EPOCH_ATTRIBUTE, EPOCH)
	local exp = FakeEngine.new("Folder", "Expansion")
	exp.Parent = ws
	local folder = FakeEngine.new("Folder", "Balloon")
	folder.Parent = exp
	rig.folder = folder
	-- the balloon's template, at the origin (as the bake builds it)
	local m = FakeEngine.model("BalloonTemplate", CF.new(), folder)
	m:SetAttribute("Template", true)
	local origin = part("Origin", CF.new(), V3.new(0.2, 0.2, 0.2), m)
	m.PrimaryPart = origin
	part("Basket", CF.new(0, 1.7, 0), V3.new(3.6, 6, 6), m):SetAttribute("Piece", "basket")
	part("Gore1", CF.new(0, 22, 0), V3.new(24, 26, 19), m)
	local flame = part("Flame", CF.new(0, 10.8, 0), V3.new(0.9, 3.2, 0.9), m)
	flame.Transparency = 1
	local glow = FakeEngine.new("PointLight", "Glow")
	glow.Enabled = false
	glow.Parent = flame
	for k = 1, Balloon.SEATS do
		local p = Balloon.sockets().riders[k]
		local spot = part(`Spot{k}`, CF.new(p[1], p[2] + 0.1, p[3]), V3.new(0.2, 0.2, 0.2), m)
		local eye = FakeEngine.new("Attachment", "EyeSocket")
		eye.CFrame = CF.new(0, 4.6, 0)
		eye.Parent = spot
	end
	-- the bird
	local b = FakeEngine.model("BirdTemplate", CF.new(), folder)
	local body = part("Body", CF.new(), V3.new(0.45, 0.4, 1.1), b)
	b.PrimaryPart = body
	part("Head", CF.new(0, 0.12, 0.55), V3.new(0.3, 0.3, 0.3), b)
	for _, side in { -1, 1 } do
		local w = part(if side < 0 then "WingL" else "WingR", CF.new(side * 0.8, 0.05, 0), V3.new(1.25, 0.06, 0.5), b)
		w:SetAttribute("Hinge", side * 0.18)
	end
	return rig
end

local function goTo(rig: Rig, t: number)
	rig.now = EPOCH + t
	FakeEngine.renderStep(DT)
end

local function balloonModel(b: number): any
	local f = FakeEngine.workspace():FindFirstChild(BalloonView.FOLDER)
	return f and f:FindFirstChild(`Balloon{b}`)
end

local function birdsAlive(): number
	local f = FakeEngine.workspace():FindFirstChild(BalloonView.FOLDER)
	local n = 0
	for _, c in if f then f:GetChildren() else {} do
		if c.Name == "Bird" then
			n += 1
		end
	end
	return n
end

local function bodies(): any
	local ws = FakeEngine.workspace()
	local b = ws:FindFirstChild("Bodies")
	if b == nil then
		b = FakeEngine.new("Folder", "Bodies")
		b.Parent = ws
	end
	return b
end

local function person(name: string, at: any): any
	local body = FakeEngine.model(name, at, bodies())
	local root = part("HumanoidRootPart", at, V3.new(2, 2, 1), body)
	body.PrimaryPart = root
	part("Torso", at * CF.new(0, 0, 0), V3.new(2, 2, 1), body)
	part("Feet", at * CF.new(0, -2.5, 0), V3.new(2, 1, 1), body)
	return body
end

local function camAt(p: any)
	rawset(FakeEngine.workspace().CurrentCamera, "CFrame", CF.new(p))
end

return function(t)
	t.test("two balloons from the template (none before it streams in); stop() takes them away", function()
		FakeEngine.with(function()
			local rig = newRig()
			local tpl = rig.folder:FindFirstChild("BalloonTemplate")
			tpl.Parent = nil
			local stop = BalloonView.start()
			for _ = 1, 10 do
				FakeEngine.renderStep(DT)
			end
			t.eq(balloonModel(1), nil)
			tpl.Parent = rig.folder
			local s = Balloon.STATIONS[1]
			camAt(V3.new(s.x, s.y + 20, s.z))
			goTo(rig, 10)
			goTo(rig, 10.1)
			t.truthy(balloonModel(1) ~= nil)
			t.truthy(BalloonView.balloonModel(1) == balloonModel(1))
			t.truthy(BalloonView.seatModel(1, 3) ~= nil)
			t.truthy(BalloonView.seatModel(1, 3):FindFirstChild("Spot3"):FindFirstChild("EyeSocket") ~= nil)
			-- the outside view frames the whole balloon (Client/Camera/CameraRig reads these)
			t.eq(balloonModel(1):GetAttribute("CameraLift"), BalloonView.CAMERA.lift)
			t.truthy(BalloonView.CAMERA.minZoom >= 35)
			-- the pilot is drawn in the basket and nothing collides
			t.truthy(balloonModel(1):FindFirstChild("Pilot") ~= nil)
			for _, d in balloonModel(1):GetDescendants() do
				if d:IsA("BasePart") then
					t.eq(d.CanCollide, false)
					t.eq(d.CanQuery, false)
				end
			end
			stop()
			t.eq(FakeEngine.bound(), 0)
			t.eq(FakeEngine.workspace():FindFirstChild(BalloonView.FOLDER), nil)
		end)
	end)

	t.test("each place's spot is the server's socket at the same clock, all through a leg; one move a frame", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local leg = Balloon.legs()[2]
			local worst, exact = 0, 0
			local tt = leg.start + 100
			goTo(rig, tt)
			while tt < leg.land + 10 do
				tt += 3
				-- the camera rides along (the balloon near: moved every frame)
				local x, y, z = Balloon.pose(1, tt)
				camAt(V3.new(x, y + 10, z + 30))
				local before = rig.moves
				goTo(rig, tt)
				t.eq(rig.moves, before + 1)
				local vt = BalloonView.clock() :: number
				local basket = BalloonRig.basket(1, vt)
				for k = 1, Balloon.SEATS do
					local spot = BalloonView.seatModel(1, k):FindFirstChild(`Spot{k}`)
					local p = Balloon.sockets().riders[k]
					local sx, sy, sz = Balloon.seatWorld(1, k, vt)
					local at = spot.CFrame.Position
					-- on the rig's basket exactly
					local rx, ry, rz = BalloonRig.point(basket, p[1], p[2] + 0.1, p[3])
					exact = math.max(exact, math.abs(at.X - rx), math.abs(at.Y - ry), math.abs(at.Z - rz))
					-- (the basket swings a degree or so under the mouth: a few tenths of a stud at the floor)
					worst = math.max(worst, math.abs(at.X - sx), math.abs(at.Y - 0.1 - sy), math.abs(at.Z - sz))
				end
			end
			t.truthy(exact < 1e-3)
			t.truthy(worst < 0.45)
			stop()
		end)
	end)

	t.test("the burner: its flame and light while it burns, off on the pad", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local leg = Balloon.legs()[1]
			local s = Balloon.STATIONS[1]
			camAt(V3.new(s.x, s.y + 20, s.z))
			goTo(rig, leg.start + 50)
			local flame = balloonModel(1):FindFirstChild("Flame", true)
			t.eq(flame.Transparency, 1)
			t.eq(flame:FindFirstChild("Glow").Enabled, false)
			-- a second into the climb it burns
			goTo(rig, leg.liftOff + 1)
			t.eq(Balloon.burning(1, BalloonView.clock() :: number), true)
			t.truthy(flame.Transparency < 1)
			t.eq(flame:FindFirstChild("Glow").Enabled, true)
			stop()
		end)
	end)

	t.test(
		"the mechanics: the envelope and the basket on their own frames, the flame from its foot, breathing",
		function()
			FakeEngine.with(function()
				local rig = newRig()
				local stop = BalloonView.start()
				local leg = Balloon.legs()[2]
				-- mid-flight, near: the envelope's part on the envelope's frame (breathing about the mouth), the basket's
				-- on the basket's
				local tt = leg.liftOff + leg.flight / 2
				local x, y, z = Balloon.pose(1, tt)
				camAt(V3.new(x, y + 10, z + 40))
				goTo(rig, tt)
				local vt = BalloonView.clock() :: number
				local f = BalloonRig.frames(1, vt)
				local m = balloonModel(1)
				local basket = m:FindFirstChild("Basket")
				local bx, by, bz = BalloonRig.point(f.basket, 0, 1.7, 0)
				t.truthy((basket.CFrame.Position - V3.new(bx, by, bz)).Magnitude < 1e-3)
				local gore = m:FindFirstChild("Gore1")
				local M = BalloonRig.MOUTH
				local ex, ey, ez = BalloonRig.point(f.envelope, 0, M[2] + (22 - M[2]) * f.sy, 0)
				t.truthy((gore.CFrame.Position - V3.new(ex, ey, ez)).Magnitude < 1e-3)
				-- it breathes: resized by the rig's scale (to within the step it waits for)
				t.truthy(math.abs(gore.Size.X / 24 - f.sx) <= BalloonView.BREATH_STEP + 1e-9)
				t.truthy(math.abs(gore.Size.Y / 26 - f.sy) <= BalloonView.BREATH_STEP + 1e-9)
				-- the two frames differ (the basket swings late), but by under a degree
				local look = gore.CFrame.UpVector:Dot(basket.CFrame.UpVector)
				t.truthy(look > math.cos(math.rad(1)))
				-- a burst: the flame shown, its foot at the jets whatever its length, the light on
				local burns = Balloon.burnsOf(leg)
				local w = burns[3]
				goTo(rig, leg.liftOff + w[1] + 1)
				local flame = m:FindFirstChild("Flame")
				t.truthy(flame.Transparency < 0.5)
				local vt2 = BalloonView.clock() :: number
				local fb = BalloonRig.basket(1, vt2)
				local fx, fy, fz = BalloonRig.point(fb, 0, 10.8 - 1.6, 0)
				local foot = flame.CFrame * CFrame.new(0, -flame.Size.Y / 2, 0)
				t.truthy((foot.Position - V3.new(fx, fy, fz)).Magnitude < 1e-3)
				t.truthy(flame:FindFirstChild("Glow").Enabled)
				t.truthy(flame:FindFirstChild("Glow").Brightness > 1)
				-- landed: no breathing, the envelope at rest size
				goTo(rig, leg.land + 30)
				t.near(m:FindFirstChild("Gore1").Size.X, 24, 1e-9)
				stop()
			end)
		end
	)

	t.test("at night the envelope glows from outside in a burst (the glow skin); by day it is not drawn", function()
		-- (the review's V5: the burner's local light cannot light the envelope's outward faces)
		FakeEngine.with(function()
			local rig = newRig()
			-- the art's envelope (a piece with its own look)
			local tpl = rig.folder:FindFirstChild("BalloonTemplate")
			local env = part("Envelope", CF.new(0, 22, 0), V3.new(24, 24, 24), tpl)
			env:SetAttribute("Piece", "envelope")
			env:SetAttribute("Group", "envelope")
			env:SetAttribute("Breathe", true)
			env:SetAttribute("Collide", true)
			FakeEngine.new("SurfaceAppearance", "Look").Parent = env
			local lighting = game:GetService("Lighting")
			rawset(lighting, "ClockTime", 13)
			local stop = BalloonView.start()
			local leg = Balloon.legs()[1]
			local s = Balloon.STATIONS[1]
			camAt(V3.new(s.x, s.y + 20, s.z))
			goTo(rig, leg.liftOff + 1)
			local m = balloonModel(1)
			local skin = m:FindFirstChild("GlowSkin")
			t.truthy(skin ~= nil)
			t.eq(skin.Material, Enum.Material.Neon)
			t.eq(skin.CastShadow, false)
			t.eq(skin.CanCollide, false)
			t.eq(skin.CanQuery, false)
			t.eq(skin.CanTouch, false)
			t.eq(skin:GetAttribute("Piece"), nil)
			t.eq(skin:FindFirstChildOfClass("SurfaceAppearance"), nil)
			t.near(skin.Size.X, 24 * BalloonRig.SKIN_SCALE, 1e-6)
			-- by day: not drawn, even in a burst
			t.eq(Balloon.burning(1, BalloonView.clock() :: number), true)
			t.eq(skin.Transparency, 1)
			-- at night in the burst: about 0.8, on the envelope's own frame
			rawset(lighting, "ClockTime", 0)
			goTo(rig, leg.liftOff + 1.5)
			local vt = BalloonView.clock() :: number
			t.near(skin.Transparency, BalloonRig.skin(BalloonRig.light(1, vt), 1), 0.005)
			t.truthy(skin.Transparency <= 0.83)
			local drawnEnv = m:FindFirstChild("Envelope")
			t.truthy((skin.CFrame.Position - drawnEnv.CFrame.Position).Magnitude < 1e-6)
			-- at night between bursts at cruise: faint (the pilot lights), never off
			local w = Balloon.burnsOf(leg)
			local gapT = nil :: number?
			for k = 2, #w do
				if w[k][1] - w[k - 1][2] > 5 and w[k - 1][2] > leg.climbT then
					gapT = leg.liftOff + w[k - 1][2] + 3
					break
				end
			end
			goTo(rig, gapT :: number)
			local glow = m:FindFirstChild("Flame"):FindFirstChild("Glow")
			t.eq(glow.Enabled, true)
			t.truthy(skin.Transparency < 1 and skin.Transparency > 0.95)
			-- back to day: not drawn
			rawset(lighting, "ClockTime", 12)
			goTo(rig, (gapT :: number) + 0.5)
			t.eq(skin.Transparency, 1)
			stop()
		end)
	end)

	t.test("the art arriving after the balloons were drawn: their pieces swapped in place, the places kept", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local s = Balloon.STATIONS[1]
			camAt(V3.new(s.x, s.y + 20, s.z))
			goTo(rig, 10)
			local seat = BalloonView.seatModel(1, 2)
			local old = balloonModel(1):FindFirstChild("Basket")
			t.truthy(old ~= nil)
			-- the server swaps the template's basket for the uploaded one and marks the template
			local tpl = rig.folder:FindFirstChild("BalloonTemplate")
			tpl:FindFirstChild("Basket"):Destroy()
			local up = part("Basket", CF.new(0, 1.7, 0), V3.new(3.6, 6, 6), tpl)
			up:SetAttribute("Piece", "basket")
			up:SetAttribute("Uploaded", true)
			up:SetAttribute("Collide", true)
			tpl:SetAttribute(BalloonView.ART_MARK, 7)
			goTo(rig, 20)
			local new = balloonModel(1):FindFirstChild("Basket")
			t.truthy(new ~= nil and new ~= old)
			t.eq(new:GetAttribute("Uploaded"), true)
			t.eq(old.Parent, nil)
			t.truthy(BalloonView.seatModel(1, 2) == seat)
			-- placed on the basket's frame like the old one, solid while landed
			local f = BalloonRig.frames(1, BalloonView.clock() :: number)
			local bx, by, bz = BalloonRig.point(f.basket, 0, 1.7, 0)
			t.truthy((new.CFrame.Position - V3.new(bx, by, bz)).Magnitude < 1e-3)
			t.eq(new.CanCollide, true)
			stop()
		end)
	end)

	t.test("riders stand at their places facing their socket's way; a sky lift rider is left alone", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local leg = Balloon.legs()[3]
			local rider = person("Ann", CF.new(0, 50, 0))
			rider:SetAttribute("Ride", "balloon1/2")
			local other = person("Bob", CF.new(10, 50, 0))
			other:SetAttribute("Ride", "2/1")
			local x0, y0, z0 = Balloon.pose(1, leg.liftOff + 120)
			camAt(V3.new(x0, y0, z0 + 30))
			goTo(rig, leg.liftOff + 120)
			goTo(rig, leg.liftOff + 120 + BalloonView.SCAN_PERIOD)
			local vt = BalloonView.clock() :: number
			local root = rider.PrimaryPart
			local fx, fy, fz = Balloon.seatWorld(1, 2, vt)
			local at = root.CFrame.Position
			t.near(at.X, fx, 0.3)
			t.near(at.Z, fz, 0.3)
			-- its pivot its own standing height over the socket (the bounding box's bottom is 3 under the root)
			t.near(at.Y - fy, 3, 0.3)
			-- (the socket's yaw on the balloon's: rider 2 looks out over the side; a LookVector is -Z turned by yaw)
			local _, _, _, yaw = Balloon.pose(1, vt)
			local face = yaw + Balloon.sockets().riders[2][4]
			local look = root.CFrame.LookVector
			t.truthy(-look.X * math.sin(face) - look.Z * math.cos(face) > 0.99)
			t.eq(other.PrimaryPart.CFrame.Position.X, 10)
			stop()
		end)
	end)

	t.test("birds: only for this player's rider in the air, one flock at most, nothing that collides", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local lp = game:GetService("Players").LocalPlayer
			local me = person("Me", CF.new(0, 50, 0))
			rawset(lp, "Character", me)
			local leg = Balloon.legs()[4]
			-- (the view flies them only while the balloon is high: Balloon.highWindow)
			local hi, lo = Balloon.highWindow(1, leg.liftOff + 1)
			t.truthy(hi > leg.liftOff and lo < leg.land)
			local flocks = BalloonBirds.schedule(BalloonBirds.seedFor(1, leg.liftOff), leg.liftOff, leg.land, hi, lo)
			local f = flocks[1]
			-- not riding: no birds even when a flock is due
			goTo(rig, f.at + 2)
			t.eq(birdsAlive(), 0)
			me:SetAttribute("Ride", "balloon1/1")
			goTo(rig, f.at + 3)
			t.eq(birdsAlive(), f.count)
			for _, c in FakeEngine.workspace():FindFirstChild(BalloonView.FOLDER):GetChildren() do
				if c.Name == "Bird" then
					for _, d in c:GetDescendants() do
						if d:IsA("BasePart") then
							t.eq(d.Anchored, true)
							t.eq(d.CanCollide, false)
							t.eq(d.CanQuery, false)
							t.eq(d.CanTouch, false)
						end
					end
				end
			end
			-- faded in at the start of the pass, shown in full in the middle (the parts' Transparency)
			local function birdLook(): number?
				for _, c in FakeEngine.workspace():FindFirstChild(BalloonView.FOLDER):GetChildren() do
					if c.Name == "Bird" then
						for _, d in c:GetDescendants() do
							if d:IsA("BasePart") then
								return d.Transparency
							end
						end
					end
				end
				return nil
			end
			t.truthy((birdLook() :: number) < 0.01)
			goTo(rig, f.at + f.duration - 0.5)
			t.truthy((birdLook() :: number) > 0.5, "fading out at the far end")
			goTo(rig, f.at + 3)
			-- one move a frame with the birds in it
			local before = rig.moves
			goTo(rig, f.at + 3.1)
			t.eq(rig.moves, before + 1)
			-- gone once it has passed, the next one later
			goTo(rig, f.at + f.duration + 0.5)
			t.eq(birdsAlive(), 0)
			local f2 = flocks[2]
			goTo(rig, f2.at + 1)
			t.eq(birdsAlive(), f2.count)
			-- on the pad: none
			goTo(rig, leg.land + 5)
			goTo(rig, leg.land + 5.1)
			t.eq(birdsAlive(), 0)
			stop()
		end)
	end)

	t.test("a balloon far off is taken out of the world", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local s = Balloon.STATIONS[1]
			camAt(V3.new(s.x, s.y + 20, s.z))
			goTo(rig, 10)
			goTo(rig, 10.1)
			t.truthy(balloonModel(1) ~= nil)
			-- balloon 2 is half a loop away: more than DRAW_RANGE from the camera?
			local x2, _, z2 = Balloon.pose(2, 10)
			local far = math.sqrt((x2 - s.x) ^ 2 + (z2 - s.z) ^ 2) > BalloonView.DRAW_RANGE + 50
			t.eq(balloonModel(2) == nil, far)
			stop()
		end)
	end)

	t.test("station prompts: step off for this player's rider, hidden from others while full", function()
		FakeEngine.with(function()
			local rig = newRig()
			local stop = BalloonView.start()
			local posts = FakeEngine.new("Folder", "BalloonService")
			posts.Parent = FakeEngine.workspace()
			local prompts = {}
			for i = 1, 7 do
				local post = part(`Post{i}`, CF.new(), V3.new(1, 1, 1), posts)
				local p = FakeEngine.new("ProximityPrompt", "BalloonPrompt")
				p.ActionText = "Ride the balloon (1 Spicy Dollar)"
				p.Enabled = false
				p:SetAttribute("BalloonStation", i)
				p:SetAttribute("Full", false)
				p.Parent = post
				prompts[i] = p
			end
			local lp = game:GetService("Players").LocalPlayer
			local me = person("Me", CF.new(0, 50, 0))
			rawset(lp, "Character", me)
			-- (each step more than the smoothed clock's SNAP: the clock jumps and the prompts are looked at again)
			goTo(rig, 20)
			-- balloon 1 is landed at station 1: on for a stranger
			t.eq(prompts[1].Enabled, true)
			prompts[1]:SetAttribute("Full", true)
			goTo(rig, 22)
			t.eq(prompts[1].Enabled, false)
			-- now this player rides it: step off
			me:SetAttribute("Ride", "balloon1/4")
			goTo(rig, 24)
			t.eq(prompts[1].Enabled, true)
			t.eq(prompts[1].ActionText, BalloonView.STEP_OFF)
			-- off the balloon again: the words come back
			me:SetAttribute("Ride", nil)
			goTo(rig, 26)
			t.eq(prompts[1].ActionText, "Ride the balloon (1 Spicy Dollar)")
			stop()
		end)
	end)

	t.test("words: the HUD, the riders who stand, the client's toasts", function()
		t.eq(BalloonView.title("NORTH PARK"), "North Park")
		local leg = Balloon.legs()[1]
		local title, hint, secs = BalloonView.hudFor(1, leg.liftOff + 30, 2)
		t.eq(title, "Ballooning to Kite Beach")
		t.truthy(string.find(hint, "Move the mouse to look around. V: outside view.", 1, true) ~= nil)
		t.eq(secs, math.ceil(leg.flight - 30))
		local t2, h2 = BalloonView.hudFor(1, leg.start + 10, 2)
		t.eq(t2, "Balloon to Kite Beach")
		t.truthy(string.find(h2, "Lifts off in 290 s", 1, true) ~= nil)
		t.eq(AnimationDriver.standing("balloon1/2"), true)
		t.eq(AnimationDriver.seated(nil, "balloon1/2"), false)
		t.eq(AnimationDriver.seated(nil, "3/2"), true)
		t.truthy(string.find(PossessionClient.rideWords("Kite Beach", "balloon"), "Kite Beach", 1, true) ~= nil)
		t.eq(
			PossessionClient.resetWords(true, "ride", "Kite Beach", "balloon"),
			PossessionClient.rideWords("Kite Beach", "balloon")
		)
		t.truthy(string.find(PossessionClient.rideWords("base"), "bottom", 1, true) ~= nil)
		t.eq(BalloonView.CLOSE, 3)
		-- the outside view's focus and zoom (Client/Camera/CameraRig reads the model's attributes)
		local lo, hi = CameraRig.zoomOf(BalloonView.CAMERA.minZoom, BalloonView.CAMERA.maxZoom)
		t.eq(lo, BalloonView.CAMERA.minZoom)
		t.eq(hi, BalloonView.CAMERA.maxZoom)
		local lo2, hi2 = CameraRig.zoomOf(nil, nil)
		t.eq(lo2, 8)
		t.eq(hi2, 60)
		t.eq(CameraRig.liftOf(BalloonView.CAMERA.lift, 35), BalloonView.CAMERA.lift)
		t.eq(CameraRig.liftOf(nil, 10), CameraRig.followLift(10))
	end)

	t.test(
		"the outside view frames the whole balloon: the crown and the basket's foot in view at every zoom",
		function()
			-- (the review's V2: with the focus at the burner the nearest zoom cut the envelope's top off.) The camera looks
			-- at the focus (the basket floor + CAMERA.lift) from `d` studs at elevation e; every point of the balloon's
			-- outline in the camera's vertical plane is within the vertical field of view (CameraRig.FOV) with MARGIN.
			local MARGIN = math.rad(2)
			local half = math.rad(CameraRig.FOV) / 2
			local lift = BalloonView.CAMERA.lift
			local R = Balloon.ENVELOPE_RADIUS
			local sy = Balloon.HEIGHT - R -- the envelope's top sphere's centre
			for _, d in
				{
					BalloonView.CAMERA.minZoom,
					(BalloonView.CAMERA.minZoom + BalloonView.CAMERA.maxZoom) / 2,
					BalloonView.CAMERA.maxZoom,
				}
			do
				for deg = -10, 40, 5 do
					local e = math.rad(deg)
					-- the camera on -Z of the balloon's axis; its axis points down at e
					local cy, cz = lift + d * math.sin(e), -d * math.cos(e)
					local function rel(y: number, z: number): number
						return math.atan2(y - cy, z - cz) + e
					end
					local dist = math.sqrt((sy - cy) ^ 2 + cz ^ 2)
					local top = rel(sy, 0) + math.asin(R / dist)
					local crown = rel(Balloon.HEIGHT, 0)
					local footNear = rel(-Balloon.SKIDS, -Balloon.BASKET_RADIUS)
					local footFar = rel(-Balloon.SKIDS, Balloon.BASKET_RADIUS)
					for what, a in { top = top, crown = crown, footNear = footNear, footFar = footFar } do
						t.truthy(
							math.abs(a) <= half - MARGIN,
							`{what} at {math.deg(a)} deg (zoom {d}, elevation {deg})`
						)
					end
				end
			end
		end
	)
end
