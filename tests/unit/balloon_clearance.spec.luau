--!strict
-- The hot air balloon's loop against everything it could meet (owner D48): every leg sampled every half second
-- clears the baked town and expansion, the trees drawn at runtime and the balloon's own bake (tests/lib/
-- BalloonClear's conservative height map: the highest top within the balloon's reach, H_MARGIN round the envelope)
-- by V_MARGIN under the basket; the ground too. Over each pad the climb and the descent are straight up and down its
-- axis: nothing of the world stands within COLUMN of it above the basket's rim, and the balloon bake's own parts
-- (the sign, the stand, the wild trees' branches) are measured exactly: nothing over the pad's top + LOW within
-- COLUMN of the axis. The wild trees' art (data/art/balloon.json: canopies 49-58 studs round, leaves hanging to 7
-- studs) reaches toward its pad no further than Balloon.TREES says, and every piece's box stays ENVELOPE_RADIUS +
-- TREE_MARGIN off the pad's axis: the envelope comes down clear of the crown. Needs the bakes (lune run tools/bake/main.luau and the others; build/Town.rbxm at least).
local roblox = require("@lune/roblox")
local Balloon = require("@shared/Rides/Balloon")
local BalloonClear = require("@tests/lib/BalloonClear")
local Bake = require("../../tools/bake/balloon/Bake")

local H_MARGIN = 8 -- studs round the envelope (plan)
local V_MARGIN = 10 -- studs under the basket floor
local LOW = 8 -- studs over a pad's top: below this only the basket (on the pad) is there, above it the envelope

-- the plan distance from (x, z) to a part, exact for the shapes the bake uses (an upright ellipsoid, a rod, a box)
local function planDistance(p: any, x: number, z: number): number
	local cf, s = p.CFrame, p.Size
	local pos = cf.Position
	local mesh = p:FindFirstChildOfClass("SpecialMesh")
	local shape = if p:IsA("Part") then p.Shape else nil
	if (mesh or shape == roblox.Enum.PartType.Ball) and math.abs(cf.UpVector.Y) > 0.999 then
		local r = math.max(s.X, s.Z) / 2
		return math.sqrt((pos.X - x) ^ 2 + (pos.Z - z) ^ 2) - r
	end
	if shape == roblox.Enum.PartType.Cylinder then
		local axis = cf.RightVector * (s.X / 2)
		local ax, az = pos.X - axis.X, pos.Z - axis.Z
		local bx, bz = pos.X + axis.X, pos.Z + axis.Z
		local vx, vz = bx - ax, bz - az
		local l2 = vx * vx + vz * vz
		local u = if l2 > 1e-9 then math.clamp(((x - ax) * vx + (z - az) * vz) / l2, 0, 1) else 0
		return math.sqrt((ax + vx * u - x) ^ 2 + (az + vz * u - z) ^ 2) - math.max(s.Y, s.Z) / 2
	end
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local ex = math.abs(r.X) * s.X / 2 + math.abs(u.X) * s.Y / 2 + math.abs(l.X) * s.Z / 2
	local ez = math.abs(r.Z) * s.X / 2 + math.abs(u.Z) * s.Y / 2 + math.abs(l.Z) * s.Z / 2
	local dx = math.max(pos.X - ex - x, 0, x - pos.X - ex)
	local dz = math.max(pos.Z - ez - z, 0, z - pos.Z - ez)
	return math.sqrt(dx * dx + dz * dz)
end

local function topOf(p: any): number
	local cf, s = p.CFrame, p.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return cf.Position.Y + math.abs(r.Y) * s.X / 2 + math.abs(u.Y) * s.Y / 2 + math.abs(l.Y) * s.Z / 2
end

return function(t)
	local folder = Bake.build(roblox)
	local map = BalloonClear.new(folder)
	local world = BalloonClear.new() -- (without the balloon's own bake: that is measured exactly below)

	t.test("the map read the town and the expansion bakes", function()
		t.truthy(table.find(map.files, "Town.rbxm") ~= nil)
		t.truthy(#map.files >= 3)
	end)

	t.test("every leg clears everything under it by V_MARGIN, H_MARGIN round the envelope", function()
		local R = Balloon.ENVELOPE_RADIUS + H_MARGIN
		local stations = Balloon.STATIONS
		local fails: { string } = {}
		for i, leg in Balloon.legs() do
			local a, b = stations[leg.from], stations[leg.to]
			local tau = 0
			while tau <= leg.flight do
				local x, y, z = Balloon.pose(1, leg.liftOff + tau)
				local ha = math.sqrt((x - a.x) ^ 2 + (z - a.z) ^ 2)
				local hb = math.sqrt((x - b.x) ^ 2 + (z - b.z) ^ 2)
				if math.min(ha, hb) > 0.5 then
					local top, what = map:top(x, z, R)
					local g = map:ground(x, z, R)
					local room = y - math.max(top, g)
					if room < V_MARGIN then
						table.insert(
							fails,
							`leg {i} at {math.floor(x)}, {math.floor(z)}: {what} {math.floor(room)} under`
						)
						break
					end
				end
				tau += 0.5
			end
		end
		t.eq(table.concat(fails, "; "), "")
	end)

	t.test("the climb and the descent: the column over every pad is clear of the world", function()
		for _, s in Balloon.STATIONS do
			-- the world's tops within COLUMN of the axis: under the basket's rim at most (nothing the envelope meets)
			local top, what = world:top(s.x, s.z, Balloon.COLUMN)
			t.truthy(top <= s.y + LOW, `{s.id}: {what} at {top}`)
			-- the ground: under the pad's top across the pad, and under the envelope round it (Lookout Hill's slope)
			t.truthy(world:ground(s.x, s.z, Balloon.PAD_RADIUS) <= s.y + 1e-6, s.id)
			t.truthy(world:ground(s.x, s.z, Balloon.COLUMN) <= s.y + LOW, s.id)
		end
	end)

	t.test("the column over every pad is clear of the balloon's own bake (signs, stands, wild trees)", function()
		for _, s in Balloon.STATIONS do
			for _, p in folder:GetDescendants() do
				if p:IsA("BasePart") and not p:GetAttribute("BalloonPad") then
					local m = p:FindFirstAncestorOfClass("Model")
					if m and m:GetAttribute("Template") then
						continue
					end
					local d = planDistance(p, s.x, s.z)
					if d < Balloon.COLUMN then
						-- near the axis: only low things (under the envelope), and never on the basket's own spot
						t.truthy(topOf(p) <= s.y + LOW, `{s.id}: {p:GetFullName()} {math.floor(d)} from the axis`)
						t.truthy(d >= Balloon.BASKET_RADIUS + 3, `{s.id}: {p:GetFullName()} on the basket's spot`)
					end
				end
			end
		end
	end)

	t.test("the wild trees' art reaches no further toward its pad than Balloon.TREES says", function()
		-- every piece's box (the art lane's measures, unturned: rot 0), in the tree's frame, along its face direction
		local art = require("../../generated/BalloonArt") :: any
		for name, spec in Balloon.TREES do
			local pieces = art.trees[name].pieces
			t.truthy(#pieces > 0, name)
			local fx, fz = math.sin(spec.face), math.cos(spec.face)
			for _, piece in pieces do
				local reach = piece.at[1] * fx
					+ piece.at[3] * fz
					+ math.abs(fx) * piece.size[1] / 2
					+ math.abs(fz) * piece.size[3] / 2
				t.truthy(reach <= spec.reach, `{name}.{piece.name} reaches {reach}`)
			end
		end
	end)

	t.test("the wild trees: the envelope comes down clear of every leaf and branch (TREE_MARGIN round it)", function()
		local n = 0
		for _, m in folder:GetChildren() do
			if string.sub(m.Name, 1, 9) == "WildTree_" then
				n += 1
				local s = Balloon.STATIONS[m:GetAttribute("Station")]
				local need = if m:GetAttribute("Greybox")
					then Balloon.TREE_OPEN
					else Balloon.ENVELOPE_RADIUS + Balloon.TREE_MARGIN
				for _, p in m:GetDescendants() do
					if p:IsA("BasePart") and topOf(p) > s.y + LOW then
						t.truthy(planDistance(p, s.x, s.z) >= need - 0.5, p:GetFullName())
					end
				end
			end
		end
		t.eq(n, 2)
	end)
end
