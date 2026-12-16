--!strict
-- Shared/Rides/BalloonBirds (owner D48: birds fly past a rider's balloon): the schedule, seeded from the clock per
-- leg, puts a flock 40-70 s after lift-off and then every 40-70 s, only while the balloon is high (Balloon.highWindow:
-- the climb's end to the descent's start); never two alive at once; 4-6 birds a flock that fly PAST on a straight
-- line: in from FAR, nearest the basket 15-40 studs off at the middle (never nearer), out to FAR again, faded in
-- and out at the ends, at an even pace headed the way they fly (no jumps in position or heading), wings within FLAP;
-- the same leg gives the same flocks on every screen. Over many laps of both balloons no bird comes within
-- GROUND_CLEAR of the ground (World/Height with the terrain extensions) nor into a wild tree's crown (the review's V3, V4, P3).
local Balloon = require("@shared/Rides/Balloon")
local BalloonBirds = require("@shared/Rides/BalloonBirds")
local Height = require("@shared/World/Height")

local GROUND_CLEAR = 15 -- studs: the least a bird flies over the ground
local CROWN_MARGIN = 5 -- studs round a wild tree's canopy (plan) and over its top

return function(t)
	-- every leg of both balloons over `laps` loops: (b, liftOff, land, high window from, to)
	local function everyLeg(laps: number, fn: (b: number, liftOff: number, land: number, hi: number, lo: number) -> ())
		local P = Balloon.period()
		for lap = 0, laps - 1 do
			for _, leg in Balloon.legs() do
				for b = 1, Balloon.BALLOONS do
					local off = (b - 1) * P / Balloon.BALLOONS
					local lift = leg.liftOff + lap * P - off
					local hi, lo = Balloon.highWindow(b, lift + 1)
					fn(b, lift, leg.land + lap * P - off, hi, lo)
				end
			end
		end
	end

	local function flocksOf(b: number, liftOff: number, land: number, hi: number, lo: number): { any }
		return BalloonBirds.schedule(BalloonBirds.seedFor(b, liftOff), liftOff, land, hi, lo)
	end

	t.test("the high window: the leg's cruise, from the climb's end to the descent's start", function()
		for _, leg in Balloon.legs() do
			local hi, lo = Balloon.highWindow(1, leg.liftOff + 5)
			t.near(hi, leg.liftOff + leg.climbT, 1e-6)
			t.near(lo, leg.liftOff + leg.descentAt, 1e-6)
			-- (the same from anywhere in the leg, the dwell included)
			local hi2, lo2 = Balloon.highWindow(1, leg.start + 1)
			t.near(hi2, hi, 1e-6)
			t.near(lo2, lo, 1e-6)
		end
	end)

	t.test("a flock every 40-70 s, only while the balloon is high, never two alive", function()
		local total = 0
		everyLeg(3, function(b: number, liftOff: number, land: number, hi: number, lo: number)
			local flocks = flocksOf(b, liftOff, land, hi, lo)
			t.truthy(#flocks >= 1)
			local last = liftOff
			for k, f in flocks do
				local gap = f.at - last
				if k == 1 then
					-- (the first: GAP after lift-off, or the window's opening if that is later)
					t.truthy(gap >= BalloonBirds.GAP_MIN - 1e-9)
					t.truthy(gap <= BalloonBirds.GAP_MAX + 1e-9 or math.abs(f.at - hi) < 1e-9)
				else
					t.truthy(gap >= BalloonBirds.GAP_MIN - 1e-9 and gap <= BalloonBirds.GAP_MAX + 1e-9)
				end
				t.truthy(f.at >= hi - 1e-9, "a flock before the balloon is high")
				t.truthy(f.at + f.duration <= lo + 1e-9, "a flock still passing as the descent starts")
				t.truthy(f.count >= 4 and f.count <= 6)
				last = f.at
				total += 1
			end
			for k = 2, #flocks do
				t.truthy(flocks[k - 1].at + flocks[k - 1].duration < flocks[k].at)
			end
			local tt = liftOff
			while tt < land do
				local alive = 0
				for _, f in flocks do
					if tt >= f.at and tt < f.at + f.duration then
						alive += 1
					end
				end
				t.truthy(alive <= 1)
				tt += 1
			end
		end)
		t.truthy(BalloonBirds.DURATION < BalloonBirds.GAP_MIN)
		t.truthy(total > 50)
	end)

	t.test("the same leg gives the same flocks; another leg others", function()
		local a = BalloonBirds.schedule(BalloonBirds.seedFor(1, 1234.5), 1234.5, 1500)
		local b = BalloonBirds.schedule(BalloonBirds.seedFor(1, 1234.5), 1234.5, 1500)
		local c = BalloonBirds.schedule(BalloonBirds.seedFor(2, 1234.5), 1234.5, 1500)
		t.eq(#a, #b)
		for k, f in a do
			t.eq(f.at, b[k].at)
			t.eq(f.count, b[k].count)
			t.eq(f.theta0, b[k].theta0)
		end
		t.truthy(a[1].at ~= c[1].at or a[1].theta0 ~= c[1].theta0)
	end)

	t.test("a flock flies past: in from FAR, 15-40 studs off at its nearest, out to FAR, on a smooth path", function()
		local fastest = 0
		everyLeg(1, function(b: number, liftOff: number, land: number, hi: number, lo: number)
			for _, f in flocksOf(b, liftOff, land, hi, lo) do
				for j = 1, f.count do
					local px, py, pz, pyaw = nil :: number?, nil :: number?, nil :: number?, nil :: number?
					local nearest = math.huge
					local tt = f.at
					while tt <= f.at + f.duration + 1e-9 do
						local x, y, z, yaw = BalloonBirds.bird(f, j, tt)
						local r = math.sqrt(x * x + z * z)
						nearest = math.min(nearest, r)
						t.truthy(r >= BalloonBirds.RANGE_MIN - 1e-9, "a bird nearer than RANGE_MIN")
						t.truthy(y >= BalloonBirds.RISE_MIN - 1 and y <= BalloonBirds.RISE_MAX + 2)
						if px then
							local dx, dz = x - px :: number, z - pz :: number
							local step = math.sqrt(dx ^ 2 + (y - py :: number) ^ 2 + dz ^ 2)
							fastest = math.max(fastest, step / 0.1)
							t.truthy(step <= 3, "a jump (over 30 studs/s)")
							local dyaw = math.abs((yaw - pyaw :: number + math.pi) % (2 * math.pi) - math.pi)
							t.truthy(dyaw <= 0.05, "a jerk in heading")
							-- headed the way it flies (its +Z along its path)
							local plan = math.sqrt(dx * dx + dz * dz)
							if plan > 0.2 then
								t.truthy((math.sin(yaw) * dx + math.cos(yaw) * dz) / plan > 0.9, "flying sideways")
							end
						end
						px, py, pz, pyaw = x, y, z, yaw
						t.truthy(math.abs(BalloonBirds.wing(f, j, tt)) <= BalloonBirds.FLAP + 1e-9)
						tt += 0.1
					end
					t.truthy(
						nearest <= BalloonBirds.RANGE_MAX + 0.5,
						`a bird passes {nearest} studs off at its nearest`
					)
					-- (it starts and ends far off)
					local x0, _, z0 = BalloonBirds.bird(f, j, f.at)
					local x1, _, z1 = BalloonBirds.bird(f, j, f.at + f.duration)
					t.truthy(math.sqrt(x0 * x0 + z0 * z0) >= BalloonBirds.FAR - 2 * BalloonBirds.SPREAD)
					t.truthy(math.sqrt(x1 * x1 + z1 * z1) >= BalloonBirds.FAR - 2 * BalloonBirds.SPREAD)
				end
				-- its line: FAR at both ends, its radius at the middle
				t.near(BalloonBirds.radius(f, f.at), BalloonBirds.FAR, 1e-9)
				t.near(BalloonBirds.radius(f, f.at + f.duration), BalloonBirds.FAR, 1e-9)
				t.near(BalloonBirds.radius(f, f.at + f.duration / 2), f.radius, 1e-9)
				t.truthy(BalloonBirds.FAR >= 100)
			end
		end)
		t.truthy(fastest > 5, "the birds move")
	end)

	t.test("a flock fades in and out at the far ends of its pass: no pop", function()
		local f = BalloonBirds.schedule(BalloonBirds.seedFor(1, 0), 0, 400)[1]
		t.eq(BalloonBirds.shown(f, f.at), 0)
		t.eq(BalloonBirds.shown(f, f.at + f.duration), 0)
		t.eq(BalloonBirds.shown(f, f.at + f.duration / 2), 1)
		local prev = 0
		local tt = f.at
		while tt <= f.at + BalloonBirds.FADE do
			local v = BalloonBirds.shown(f, tt)
			t.truthy(v >= prev - 1e-12 and v - prev <= 0.2)
			prev = v
			tt += 0.05
		end
		-- while it shows at all it is far off (the fade happens out there)
		t.truthy(BalloonBirds.radius(f, f.at + BalloonBirds.FADE) >= 0.8 * BalloonBirds.FAR)
		t.truthy(BalloonBirds.radius(f, f.at + f.duration - BalloonBirds.FADE) >= 0.8 * BalloonBirds.FAR)
	end)

	t.test("over many laps no bird comes near the ground nor into a wild tree's crown", function()
		local was = Height.configured()
		Height.configure(require("../../generated/TerrainExtensions"))
		local art = require("../../generated/BalloonArt") :: any
		local crowns = {}
		for i, s in Balloon.stations() do
			local x, z = Balloon.treeSpot(i)
			if x and s.tree then
				local tree = art.trees[s.tree]
				table.insert(crowns, {
					x = x,
					z = z,
					r = tree.canopyRadius + CROWN_MARGIN,
					top = s.y + tree.height + CROWN_MARGIN,
				})
			end
		end
		t.eq(#crowns, 2)
		local flocks, worstGround, inCrown = 0, math.huge, 0
		local ok, err = pcall(function()
			everyLeg(20, function(b: number, liftOff: number, land: number, hi: number, lo: number)
				for _, f in flocksOf(b, liftOff, land, hi, lo) do
					flocks += 1
					local tt = f.at
					while tt <= f.at + f.duration + 1e-9 do
						local x, y, z = Balloon.pose(b, tt)
						for j = 1, f.count do
							local dx, dy, dz = BalloonBirds.bird(f, j, tt)
							local bx, by, bz = x + dx, y + dy, z + dz
							worstGround = math.min(worstGround, by - Height.at(bx, bz))
							for _, c in crowns do
								if (bx - c.x) ^ 2 + (bz - c.z) ^ 2 < c.r * c.r and by < c.top then
									inCrown += 1
								end
							end
						end
						tt += 0.5
					end
				end
			end)
		end)
		Height.configure(was)
		assert(ok, err)
		t.truthy(flocks > 300)
		t.truthy(worstGround >= GROUND_CLEAR, `a bird {worstGround} studs over the ground`)
		t.eq(inCrown, 0)
	end)

	t.test("at() finds the flock alive, nil between flocks", function()
		local flocks = BalloonBirds.schedule(BalloonBirds.seedFor(1, 0), 0, 400)
		local f = flocks[1]
		t.eq(BalloonBirds.at(flocks, f.at + 1), f)
		t.eq(BalloonBirds.at(flocks, f.at - 1), nil)
		t.eq(BalloonBirds.at(flocks, f.at + f.duration + 0.01), nil)
	end)
end
