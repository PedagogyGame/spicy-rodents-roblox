--!strict
-- tests/isolated/balloon_view.luau: cases for tests/unit/balloon_view.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Client/Rides/BalloonView on the fake engine: two balloons cloned from a BalloonTemplate built here to the bake's
-- interface (tools/bake/balloon/Bake's header: Origin, Spot1..4 with EyeSocket, Flame with Glow), placed every frame
-- from the shared clock in one BulkMoveTo; each place's spot is the server's socket (Balloon.seatWorld) at the same
-- clock; the burner's flame and light; riders standing at their places facing the front (a sky lift rider left
-- alone); the birds only for this player's rider in the air (at most one flock, nothing that collides, gone on the
-- pad); far balloons out of the world; the station prompts (step off for this player's rider, hidden when full);
-- the words, AnimationDriver's standing riders and PossessionClient's balloon words; stop().
-- Interface: return function(t) (the spec shape)
local Balloon = require("@shared/Rides/Balloon")
local BalloonBirds = require("@shared/Rides/BalloonBirds")
local BalloonView = require("@client/Rides/BalloonView")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local PossessionClient = require("@client/Possession/PossessionClient")
local FakeEngine = require("@tests/lib/FakeEngine")
local roblox = require("@lune/roblox")

local CF = roblox.CFrame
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
	part("Basket", CF.new(0, 1.7, 0), V3.new(3.6, 6, 6), m)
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
			t.truthy(BalloonView.seatModel(1, 3):FindFirstChild("EyeSocket", true) ~= nil)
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
			local worst = 0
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
				for k = 1, Balloon.SEATS do
					local spot = BalloonView.seatModel(1, k):FindFirstChild(`Spot{k}`)
					local sx, sy, sz = Balloon.seatWorld(1, k, vt)
					local at = spot.CFrame.Position
					-- (the sway tips the basket a little: a degree or so at the rim)
					worst = math.max(worst, math.abs(at.X - sx), math.abs(at.Y - 0.1 - sy), math.abs(at.Z - sz))
				end
			end
			t.truthy(worst < 0.25)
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

	t.test("riders stand at their places facing the front; a sky lift rider is left alone", function()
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
			local _, _, _, yaw = Balloon.pose(1, vt)
			local look = root.CFrame.LookVector
			t.truthy(look.X * math.sin(yaw) + look.Z * math.cos(yaw) > 0.99)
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
			local flocks = BalloonBirds.schedule(BalloonBirds.seedFor(1, leg.liftOff), leg.liftOff, leg.land)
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
			goTo(rig, 20)
			goTo(rig, 20 + BalloonView.PROMPT_PERIOD)
			-- balloon 1 is landed at station 1: on for a stranger
			t.eq(prompts[1].Enabled, true)
			prompts[1]:SetAttribute("Full", true)
			goTo(rig, 21)
			goTo(rig, 21 + BalloonView.PROMPT_PERIOD)
			t.eq(prompts[1].Enabled, false)
			-- now this player rides it: step off
			me:SetAttribute("Ride", "balloon1/4")
			goTo(rig, 22)
			goTo(rig, 22 + BalloonView.PROMPT_PERIOD)
			t.eq(prompts[1].Enabled, true)
			t.eq(prompts[1].ActionText, BalloonView.STEP_OFF)
			-- off the balloon again: the words come back
			me:SetAttribute("Ride", nil)
			goTo(rig, 23)
			goTo(rig, 23 + BalloonView.PROMPT_PERIOD)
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
	end)
end
