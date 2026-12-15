--!strict
-- tools/bake/balloon (owner D48): the balloon ride's own bake, outside the town's: seven stations of at most 30 parts
-- each (a round pad of boards with a grass ring, the sign reading BALLOON RIDE, the station's name and the price, a
-- ticket stand with its flag), the two wild trees, the balloon's template (Origin, the four places' spots with their
-- eyes, the burner's flame and light, nothing that collides) and the bird's (wings hinged); mapped to
-- Workspace.Expansion.Balloon by all three project files; the town bake has none of it.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Balloon = require("@shared/Rides/Balloon")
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

	t.test("the two wild trees: turned toward their pads, their frames kept for the art", function()
		for _, name in { "wild_a", "wild_b" } do
			local m = folder:FindFirstChild(`WildTree_{name}`)
			t.truthy(m ~= nil, name)
			t.eq(typeof(m:GetAttribute("Foot")), "CFrame")
			local i = m:GetAttribute("Station")
			local tx, tz = Balloon.treeSpot(i)
			local foot = m:GetAttribute("Foot")
			t.near(foot.Position.X, tx :: number, 1e-3)
			t.near(foot.Position.Z, tz :: number, 1e-3)
			-- its +Z toward the pad (Roblox's LookVector is -Z)
			local s = Balloon.STATIONS[i]
			local look = -foot.LookVector
			local dx, dz = s.x - foot.Position.X, s.z - foot.Position.Z
			local len = math.sqrt(dx * dx + dz * dz)
			t.near(look.X * dx / len + look.Z * dz / len, 1, 1e-3)
			t.truthy(parts(m) <= 60)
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

	t.test("the balloon's template: origin, four places with eyes, the burner, nothing that collides", function()
		local m = folder:FindFirstChild("BalloonTemplate")
		t.truthy(m ~= nil)
		t.eq(m.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Persistent)
		t.truthy(m:FindFirstChild("Origin") ~= nil)
		for k = 1, Balloon.SEATS do
			local spot = m:FindFirstChild(`Spot{k}`)
			t.truthy(spot ~= nil)
			local eye = spot:FindFirstChild("EyeSocket")
			t.truthy(eye ~= nil and eye:IsA("Attachment"))
			local p = Balloon.sockets().riders[k]
			local at = spot.CFrame.Position
			t.near(at.X, p[1], 1e-3)
			t.near(at.Z, p[3], 1e-3)
			-- the eye over the basket's rim, at a standing person's height
			t.truthy(at.Y + eye.Position.Y > Balloon.BASKET_HEIGHT)
		end
		local flame = m:FindFirstChild("Flame")
		t.truthy(flame ~= nil and flame:FindFirstChild("Glow") ~= nil)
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
				top = math.max(top, d.CFrame.Position.Y + d.Size.Y / 2)
			end
		end
		t.near(top, Balloon.HEIGHT, 2)
	end)

	t.test("the bird: five parts, wings hinged at the shoulders, nothing that collides", function()
		local m = folder:FindFirstChild("BirdTemplate")
		t.truthy(m ~= nil)
		t.eq(parts(m), 5)
		for _, w in { "WingL", "WingR" } do
			local p = m:FindFirstChild(w)
			t.eq(type(p:GetAttribute("Hinge")), "number")
			t.eq(p.CanCollide, false)
			t.eq(p.CanQuery, false)
		end
		t.truthy(m:FindFirstChild("WingL"):GetAttribute("Hinge") < 0)
		t.truthy(m:FindFirstChild("WingR"):GetAttribute("Hinge") > 0)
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
