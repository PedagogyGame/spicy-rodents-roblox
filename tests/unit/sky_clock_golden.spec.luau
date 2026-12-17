--!strict
-- The slower day looks the same at every hour (owner D49: "do this carefully because we just did a lot of work on the
-- sky"): with the day at Tunables clock.realSecondsPerDay (1014 s, was 720 s), a clock opened at any clock hour reads
-- that hour, and the look Client/World/Sky applies there (World/SkyKeys) equals tests/golden/sky_street_level.json;
-- the same fraction of the day is the same look at both lengths, so dusk and dawn last longer in proportion; the
-- DayCurve shares are the ones the sky was tuned with.
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Clock = require("@shared/Time/Clock")
local DayCurve = require("@shared/Time/DayCurve")
local SkyKeys = require("@shared/World/SkyKeys")
local Tunables = require("@shared/Config/Tunables")
local DayClock = require("@server/Boot/DayClock")

local OLD_DAY = 720 -- the day the sky was tuned on (owner 2026-11-10), before D49

local function clockAt(perDay: number, base: number, now: { t: number }): Clock.Clock
	return Clock.new({
		serverTime = function()
			return now.t
		end,
		epoch = 0,
		base = base,
		realSecondsPerDay = perDay,
	})
end

local function same(t: any, s: any, g: any, what: string)
	for k, v in g do
		if k ~= "hour" and k ~= "clockTime" then
			if type(v) == "table" then
				for ch = 1, 3 do
					t.near(s[k][ch], v[ch], 1e-9, `{k}[{ch}] {what}`)
				end
			else
				t.near(s[k], v, 1e-12, `{k} {what}`)
			end
		end
	end
end

return function(t)
	t.test("the DayCurve shares are the sky's own (fractions of the day, not seconds)", function()
		t.deepEq(DayCurve.DEFAULT_SHARES, {
			night = 0.20,
			sunrise = 0.10,
			goldenAm = 0.12,
			day = 0.30,
			goldenPm = 0.12,
			sunset = 0.10,
			blue = 0.06,
		})
		t.deepEq(Tunables.get("clock.dayCurve"), DayCurve.DEFAULT_SHARES)
	end)

	t.test("every golden hour: a 1014 s clock opened there reads it, and the look is the golden's", function()
		local perDay = Tunables.get("clock.realSecondsPerDay") :: number
		t.eq(perDay, 1014)
		local golden = serde.decode("json", fs.readFile("tests/golden/sky_street_level.json"))
		t.truthy(#golden >= 96, "the golden covers the day")
		local now = { t = 0 }
		for _, g in golden do
			local h = g.hour :: number
			local c = clockAt(perDay, DayClock.base(DayClock.START_DAY, h, perDay), now)
			local gt = c:game()
			t.eq(gt.day, DayClock.START_DAY, `day at {h}`)
			t.near(gt.hour, h, 1e-9, `the clock reads {h}`)
			t.near(SkyKeys.clockTimeAt(gt.hour), g.clockTime, 1e-9, `clockTime at {h}`)
			same(t, SkyKeys.stateAt(gt.hour), g, `at {h}`)
		end
	end)

	t.test("the same moment of the day is the same look at 720 s and at 1014 s: only real time stretches", function()
		local perDay = Tunables.get("clock.realSecondsPerDay") :: number
		local now = { t = 0 }
		local old = clockAt(OLD_DAY, DayClock.START_DAY * OLD_DAY, now)
		local new = clockAt(perDay, DayClock.START_DAY * perDay, now)
		for i = 0, 479 do
			local f = i / 480
			now.t = f * OLD_DAY
			local a = old:game()
			now.t = f * perDay
			local b = new:game()
			t.near(b.hour, a.hour, 1e-9, `hour at day fraction {f}`)
			t.eq(b.segment, a.segment)
			t.eq(b.day, a.day)
			t.near(b.dayFrac, a.dayFrac, 1e-12)
			t.near(SkyKeys.clockTimeAt(b.hour), SkyKeys.clockTimeAt(a.hour), 1e-9)
		end
		-- so every segment (dusk and dawn among them) lasts 1014 / 720 times as long in real seconds
		for _, seg in DayCurve.SEGMENTS do
			local share = DayCurve.DEFAULT_SHARES[seg.name]
			t.near(share * perDay / (share * OLD_DAY), perDay / OLD_DAY, 1e-12, seg.name)
		end
		t.near(DayCurve.DEFAULT_SHARES.sunset * perDay, 101.4, 1e-9, "the sun sets over 101 s (was 72)")
	end)
end
