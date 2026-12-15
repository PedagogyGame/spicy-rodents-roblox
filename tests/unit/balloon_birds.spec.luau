--!strict
-- Shared/Rides/BalloonBirds (owner D48: birds fly past a rider's balloon): the schedule, seeded from the clock per
-- leg, puts a flock 40-70 s after lift-off and then every 40-70 s while one can pass before touchdown; never two
-- alive at once; 4-6 birds a flock, every bird 15-40 studs from the basket's axis the whole pass, on a smooth arc
-- (no jumps in position or heading), wings beating within FLAP; the same leg gives the same flocks on every screen.
local Balloon = require("@shared/Rides/Balloon")
local BalloonBirds = require("@shared/Rides/BalloonBirds")

return function(t)
	local function everyLeg(fn: (b: number, liftOff: number, land: number) -> ())
		local P = Balloon.period()
		for lap = 0, 2 do
			for _, leg in Balloon.legs() do
				for b = 1, Balloon.BALLOONS do
					local off = (b - 1) * P / Balloon.BALLOONS
					fn(b, leg.liftOff + lap * P - off, leg.land + lap * P - off)
				end
			end
		end
	end

	t.test("a flock every 40-70 s from lift-off, all passed before touchdown, never two alive", function()
		local total = 0
		everyLeg(function(b: number, liftOff: number, land: number)
			local flocks = BalloonBirds.schedule(BalloonBirds.seedFor(b, liftOff), liftOff, land)
			t.truthy(#flocks >= 2)
			local last = liftOff
			for _, f in flocks do
				local gap = f.at - last
				t.truthy(gap >= BalloonBirds.GAP_MIN - 1e-9 and gap <= BalloonBirds.GAP_MAX + 1e-9)
				t.truthy(f.at + f.duration <= land + 1e-9)
				t.truthy(f.count >= 4 and f.count <= 6)
				last = f.at
				total += 1
			end
			-- never two alive: each one gone before the next comes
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

	t.test("every bird stays 15-40 studs from the basket on a smooth arc, its wings within FLAP", function()
		everyLeg(function(b: number, liftOff: number, land: number)
			for _, f in BalloonBirds.schedule(BalloonBirds.seedFor(b, liftOff), liftOff, land) do
				for j = 1, f.count do
					local px, py, pz, pyaw = nil :: number?, nil :: number?, nil :: number?, nil :: number?
					local tt = f.at
					while tt <= f.at + f.duration do
						local x, y, z, yaw = BalloonBirds.bird(f, j, tt)
						local r = math.sqrt(x * x + z * z)
						t.truthy(r >= BalloonBirds.RANGE_MIN - 1e-9 and r <= BalloonBirds.RANGE_MAX + 1e-9)
						t.truthy(y >= BalloonBirds.RISE_MIN - 1 and y <= BalloonBirds.RISE_MAX + 2)
						if px then
							-- a step of 0.1 s: no jumps (a bird flies under 30 studs/s round the basket)
							local step =
								math.sqrt((x - px :: number) ^ 2 + (y - py :: number) ^ 2 + (z - pz :: number) ^ 2)
							t.truthy(step <= 3)
							local dyaw = math.abs((yaw - pyaw :: number + math.pi) % (2 * math.pi) - math.pi)
							t.truthy(dyaw <= 0.05)
						end
						px, py, pz, pyaw = x, y, z, yaw
						t.truthy(math.abs(BalloonBirds.wing(f, j, tt)) <= BalloonBirds.FLAP + 1e-9)
						tt += 0.1
					end
				end
			end
		end)
	end)

	t.test("at() finds the flock alive, nil between flocks", function()
		local flocks = BalloonBirds.schedule(BalloonBirds.seedFor(1, 0), 0, 400)
		local f = flocks[1]
		t.eq(BalloonBirds.at(flocks, f.at + 1), f)
		t.eq(BalloonBirds.at(flocks, f.at - 1), nil)
		t.eq(BalloonBirds.at(flocks, f.at + f.duration + 0.01), nil)
	end)
end
