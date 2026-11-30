--!strict
-- The figure every slot of a paintball match is drawn as (Client/Minigames/Paintball/Figure; owner D46: "improve
-- the npc charcters graphics in that game"): a part budget a phone can carry, a body as tall as the hit shape it
-- stands for, feet on the floor, legs that stride with the speed and fold into a crouch, a marker held in the
-- hands and put away with a hand up when tagged out, and the team's colours on the jersey.
local FakeEngine = require("@tests/lib/FakeEngine")
local Figure = require("@client/Minigames/Paintball/Figure")
local Body = require("@shared/Minigames/Paintball/Body")
local Contract = require("@shared/Minigames/Paintball/Contract")

local DT = 1 / 60

local function sizeOf(name: string): { number }
	for _, piece in Figure.PARTS do
		if piece.name == name then
			return piece.size
		end
	end
	error(`no piece {name}`)
end

-- the highest and lowest any piece reaches (a piece's half height, upright, added to its centre: near enough
-- for the round pieces, which is all the top and the floor are made of)
local function extent(frames: { [string]: any }, name: string): (number, number)
	local y = frames[name].Position.Y
	local half = sizeOf(name)[2] / 2
	return y - half, y + half
end

return function(t)
	t.test("the part budget: 18 pieces a figure, 288 for sixteen; every piece named once", function()
		t.eq(Figure.COUNT, #Figure.PARTS)
		t.truthy(Figure.COUNT <= 18, `{Figure.COUNT} pieces`)
		t.truthy(Figure.COUNT * Contract.Rules.slots <= 300, "sixteen figures stay under 300 parts")
		local seen: { [string]: boolean } = {}
		for _, piece in Figure.PARTS do
			t.falsy(seen[piece.name], piece.name)
			seen[piece.name] = true
			t.truthy(
				piece.shape == "ball"
					or piece.shape == "ellipsoid"
					or piece.shape == "block"
					or piece.shape == "cylinder"
			)
		end
	end)

	t.test("standing: as tall as the hit shape, both feet on the floor, the marker held at the chest", function()
		FakeEngine.with(function()
			local g = Figure.new()
			Figure.step(g, 0, 0, DT, false)
			local frames = Figure.layout(g, 0, 0, false, false)
			for _, piece in Figure.PARTS do
				t.truthy(frames[piece.name] ~= nil, `{piece.name} is placed`)
			end
			local _, top = extent(frames, "Helmet")
			t.near(top, Body.STAND_TOP, 0.25, "the helmet's top is the hit shape's")
			for _, shoe in { "ShoeL", "ShoeR" } do
				local low = extent(frames, shoe)
				t.near(low, 0, 0.08, `{shoe} stands on the floor`)
			end
			-- the marker is in front, between the shoulders and the eye, and the hands are on it
			local marker = frames.Marker.Position
			t.truthy(marker.Z < -0.5, "in front of the body")
			t.truthy(marker.Y > 3 and marker.Y < Body.STAND_EYE + 0.3, `at the chest ({marker.Y})`)
			t.truthy((frames.HandR.Position - marker).Magnitude < 0.8, "the right hand on the grip")
			t.truthy((frames.HandL.Position - frames.Barrel.Position).Magnitude < 1.0, "the left on the barrel")
		end)
	end)

	t.test("crouched: the figure folds down to about the crouched hit shape; the feet stay on the floor", function()
		FakeEngine.with(function()
			local g = Figure.new()
			Figure.step(g, 0, 0, DT, false)
			local stand = Figure.layout(g, 0, 0, false, false)
			local squat = Figure.layout(g, 1, 0, false, false)
			local _, top = extent(squat, "Helmet")
			t.near(top, Body.CROUCH_TOP, 0.6, `crouched, the helmet's top is {top}`)
			t.truthy(squat.Hips.Position.Y < stand.Hips.Position.Y - 1, "the hips come down")
			for _, shoe in { "ShoeL", "ShoeR" } do
				local low = extent(squat, shoe)
				t.near(low, 0, 0.08, `{shoe} on the floor`)
			end
			-- the knees bend forward of the line from hip to foot
			t.truthy(squat.ThighL.Position.Z < squat.Hips.Position.Z, "knees forward")
		end)
	end)

	t.test("walking: the stride follows the speed; feet take turns ahead and lift; never under the floor", function()
		FakeEngine.with(function()
			local g = Figure.new()
			local x = 0
			local apart, lifted, lowest = 0, 0, math.huge
			for i = 1, 120 do
				x += Body.WALK * DT
				Figure.step(g, x, 0, DT, false)
				if i > 30 then
					local f = Figure.layout(g, 0, 0, false, false)
					apart = math.max(apart, math.abs(f.ShoeL.Position.Z - f.ShoeR.Position.Z))
					local l, r = extent(f, "ShoeL"), extent(f, "ShoeR")
					lifted = math.max(lifted, l, r)
					lowest = math.min(lowest, l, r)
				end
			end
			t.near(g.speed, Body.WALK, 0.5, "the speed read from the feet point")
			t.truthy(apart > 0.6, `the feet a stride apart ({apart})`)
			t.truthy(lifted > 0.2, `a foot comes off the floor ({lifted})`)
			t.truthy(lowest > -0.1, `no foot sinks into the floor ({lowest})`)
			-- standing again: the stride settles, the feet come together
			for _ = 1, 90 do
				Figure.step(g, x, 0, DT, false)
			end
			t.truthy(g.speed < 0.3)
			local f = Figure.layout(g, 0, 0, false, false)
			t.truthy(math.abs(f.ShoeL.Position.Z - f.ShoeR.Position.Z) < 0.15, "feet together")
		end)
	end)

	t.test("a sprint leans in and carries the marker low; a placement is no stride across the building", function()
		FakeEngine.with(function()
			local g = Figure.new()
			local x = 0
			for _ = 1, 40 do
				x += Body.SPRINT * DT
				Figure.step(g, x, 0, DT, true)
			end
			t.truthy(g.lean > 0.1, "it leans into the run")
			local run = Figure.layout(g, 0, 0, true, false)
			local walk = Figure.layout(g, 0, 0, false, false)
			t.truthy(run.Barrel.Position.Y < walk.Barrel.Position.Y - 0.3, "the marker down while sprinting")
			-- teleported 40 studs (a respawn): no running start
			local h = Figure.new()
			Figure.step(h, 0, 0, DT, false)
			Figure.step(h, 40, 0, DT, false)
			t.truthy(h.speed < 1, `a placement reads as {h.speed} studs/s`)
		end)
	end)

	t.test("tagged out: the marker put away, the right hand straight up over the helmet", function()
		FakeEngine.with(function()
			local g = Figure.new()
			Figure.step(g, 0, 0, DT, false)
			local f, arms = Figure.layout(g, 0, 0, false, true)
			local _, top = extent(f, "Helmet")
			t.truthy(f.HandR.Position.Y > top, "the hand above the head")
			t.truthy(arms.ArmR > 1.5, "a whole arm's reach")
			-- the look never makes a NaN, whatever the crouch and the pitch
			for _, c in { 0, 0.5, 1 } do
				for _, pitch in { -1.5, 0, 1.5 } do
					for _, cf in (Figure.layout(g, c, pitch, false, false)) do
						local p = cf.Position
						t.truthy(p.X == p.X and p.Y == p.Y and p.Z == p.Z)
					end
				end
			end
		end)
	end)

	t.test("the colours: the team's jersey and hopper, a deeper helmet, the town's skin and trousers", function()
		for team = 1, 2 do
			local paints = Figure.paints(3, team)
			local c = Contract.TEAMS[team].color
			t.deepEq(paints.team, { c[1], c[2], c[3] })
			t.truthy(paints.helmet[1] <= c[1] and paints.helmet[2] <= c[2] and paints.helmet[3] <= c[3])
			for _, piece in Figure.PARTS do
				t.truthy(paints[piece.paint] ~= nil, `{piece.name} has a colour`)
			end
		end
		-- the people differ from slot to slot, as the town's do
		local seen: { [string]: boolean } = {}
		for id = 1, 16 do
			local s = Figure.paints(id, 1).skin
			seen[`{s[1]},{s[2]},{s[3]}`] = true
		end
		local n = 0
		for _ in seen do
			n += 1
		end
		t.truthy(n >= 2, `{n} skin tones over sixteen slots`)
	end)
end
