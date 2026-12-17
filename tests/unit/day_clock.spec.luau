--!strict
-- Server/Boot/DayClock (owner D49, docs/spec/BRIEF_ADDENDUM.md): the day's length comes from Tunables alone; a new
-- server opens at an hour of its own, MORNING_SHARE (80%) of them uniformly in 07:00-09:30 and the rest uniformly
-- over the whole day (pickStartHour, a pure mapping of two rolls); whatever the hour, the clock every client reads
-- opens on START_DAY at that hour and the first night has a bright moon.
local DayClock = require("@server/Boot/DayClock")
local Clock = require("@shared/Time/Clock")
local Moon = require("@shared/Time/Moon")
local SkyKeys = require("@shared/World/SkyKeys")
local Tunables = require("@shared/Config/Tunables")
local Rng = require("@shared/Util/Rng")

-- a ReplicatedStorage stand-in: attributes only
local function fakeRs(): any
	local attrs: { [string]: any } = {}
	return {
		attrs = attrs,
		GetAttribute = function(_self: any, k: string): any
			return attrs[k]
		end,
		SetAttribute = function(_self: any, k: string, v: any)
			attrs[k] = v
		end,
	}
end

return function(t)
	t.test("the day's length: Tunables clock.realSecondsPerDay is the one source (owner D49: 1014 s)", function()
		local perDay = Tunables.get("clock.realSecondsPerDay")
		t.eq(perDay, 1014)
		t.eq(DayClock.REAL_SECONDS_PER_DAY, perDay)
		t.eq(Clock.secondsPerDay(), perDay)
		-- what a client reads: the published value, else Tunables
		local rs = fakeRs()
		t.eq(Clock.publishedSecondsPerDay(rs), perDay)
		rs.attrs.ClockRealSecondsPerDay = 500
		t.eq(Clock.publishedSecondsPerDay(rs), 500)
		rs.attrs.ClockRealSecondsPerDay = "soon"
		t.eq(Clock.publishedSecondsPerDay(rs), perDay)
		rs.attrs.ClockRealSecondsPerDay = 0
		t.eq(Clock.publishedSecondsPerDay(rs), perDay)
		-- a Clock with no length given runs on it
		local c = Clock.new({
			serverTime = function()
				return 0
			end,
		})
		t.eq(c.realSecondsPerDay, perDay)
	end)

	t.test("pickStartHour: the morning band below MORNING_SHARE, any hour above it, uniform within each", function()
		t.eq(DayClock.MORNING_SHARE, 0.8)
		t.eq(DayClock.MORNING_FROM, 7)
		t.eq(DayClock.MORNING_TO, 9.5)
		-- the ends of each branch
		t.near(DayClock.pickStartHour(0, 0), 7, 1e-12)
		t.near(DayClock.pickStartHour(0.5, 0.5), 8.25, 1e-12)
		t.near(DayClock.pickStartHour(0.7999999, 1 - 1e-12), 9.5, 1e-9)
		t.near(DayClock.pickStartHour(0.8, 0), 0, 1e-12)
		t.near(DayClock.pickStartHour(0.9, 0.5), 12, 1e-12)
		t.truthy(DayClock.pickStartHour(0.99, 1 - 1e-9) < 24)
		-- bounds and linearity on a grid of rolls; the share of roll1 values that open in the morning is exactly 80%
		local N = 400
		local morning = 0
		for i = 0, N - 1 do
			local r1 = i / N
			local prev = -1
			for j = 0, N - 1 do
				local r2 = j / N
				local h = DayClock.pickStartHour(r1, r2)
				t.truthy(h >= 0 and h < 24, `hour {h} in [0, 24)`)
				if r1 < 0.8 then
					t.truthy(h >= 7 and h < 9.5, `morning {h}`)
					t.near(h, 7 + 2.5 * r2, 1e-12)
				else
					t.near(h, 24 * r2, 1e-12)
				end
				t.truthy(h > prev, "rises with roll2: uniform within the branch")
				prev = h
			end
			if DayClock.pickStartHour(r1, 0.5) == 8.25 then
				morning += 1
			end
		end
		t.eq(morning, 0.8 * N, "80% of roll1 opens in the morning band")
	end)

	t.test("pickStartHour on random rolls: about 80% morning, the rest spread over the day", function()
		local rng = Rng.new(49)
		local n, band, night = 20000, 0, 0
		for _ = 1, n do
			local h = DayClock.pickStartHour(rng.next(), rng.next())
			t.truthy(h >= 0 and h < 24)
			if h >= 7 and h < 9.5 then
				band += 1
			end
			if h < 5 or h >= 20.5 then
				night += 1
			end
		end
		-- 0.8 + 0.2 * 2.5 / 24 = 0.821 fall in the band; 0.2 * 8.5 / 24 = 0.071 open at night
		t.near(band / n, 0.8208, 0.012)
		t.near(night / n, 0.0708, 0.008)
	end)

	t.test("publish: day 9 at the picked hour, for every hour; a bright first night", function()
		local perDay = DayClock.REAL_SECONDS_PER_DAY
		for hour = 0, 23.75, 0.25 do
			local rs = fakeRs()
			local now = 5000
			local pub = DayClock.publish(rs, now, hour)
			t.eq(rs.attrs.ClockStartHour, hour)
			t.eq(rs.attrs.ClockRealSecondsPerDay, perDay)
			t.eq(rs.attrs.ClockEpoch, now)
			t.eq(pub.base, rs.attrs.ClockBase)
			local c = Clock.new({
				serverTime = function()
					return now
				end,
				epoch = rs.attrs.ClockEpoch,
				base = rs.attrs.ClockBase,
				rate = rs.attrs.ClockRate,
				realSecondsPerDay = rs.attrs.ClockRealSecondsPerDay,
			})
			local g = c:game()
			t.eq(g.day, DayClock.START_DAY, `day at {hour}`)
			t.near(g.hour, hour, 1e-6, `hour at {hour}`)
			-- the moon through the first day: never darker than a first quarter (Time/Moon's day-9 age)
			for k = 0, 24 do
				now = 5000 + k / 24 * perDay
				local gt = c:game()
				local lit = SkyKeys.illumination(Moon.phase(gt.day + gt.dayFrac))
				t.truthy(lit > 0.6, `the moon {lit} lit at {gt.hour} (opened at {hour})`)
			end
			-- an existing epoch is kept (a second publish changes nothing)
			local again = DayClock.publish(rs, 9999, 3)
			t.eq(again.epoch, 5000)
			t.eq(again.base, pub.base)
			t.eq(rs.attrs.ClockStartHour, hour)
		end
	end)

	t.test("publish with no hour given picks one (from the engine's Random, or math.random in Lune)", function()
		for _ = 1, 50 do
			local rs = fakeRs()
			DayClock.publish(rs, 100)
			local h = rs.attrs.ClockStartHour
			t.isType(h, "number")
			t.truthy(h >= 0 and h < 24, `{h}`)
			local c = Clock.new({
				serverTime = function()
					return 100
				end,
				epoch = 100,
				base = rs.attrs.ClockBase,
				realSecondsPerDay = rs.attrs.ClockRealSecondsPerDay,
			})
			t.near(c:game().hour, h, 1e-6)
			t.eq(c:game().day, DayClock.START_DAY)
		end
	end)
end
