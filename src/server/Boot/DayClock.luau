--!strict
-- ServerScriptService.Server.Boot.DayClock
-- Publishes the game clock (BUILD_PLAN §1.7 "Game time: server epoch attribute; clients derive everything from
-- it"). One in-game day is REAL_SECONDS_PER_DAY real seconds, which is Tunables clock.realSecondsPerDay (owner D49
-- 2026-12-17: 1014 s, 16.9 minutes, the clock at 71% of the 12-minute day's speed: "too strange seeing the sunset
-- like that and sunrise like that"; before that owner 2026-11-10: 720 s, and the 72 s day of brief v2 §15 decision
-- 10). Time/DayCurve holds sunrise and sunset longer than a linear clock (a tenth of the day each, about 101 s,
-- with 122 s of golden light either side), and its shares are fractions of the day, so every clock hour looks
-- exactly as it did; only real time stretches. The server writes ReplicatedStorage attributes ClockEpoch (server
-- time), ClockBase (game seconds at the epoch), ClockRate, ClockRealSecondsPerDay and ClockStartHour once at boot;
-- Shared/Time/Clock.fromEngine reads them and every client derives the same time of day from
-- workspace:GetServerTimeNow(), so all clients stay in sync without a per-frame remote (Client/World/Sky turns it
-- into lighting). The server never drives Lighting.ClockTime: World/LightingPreset's golden afternoon stays the
-- server's own (and the engine smoke's) state.
-- A new server opens on START_DAY at an hour of its own (owner D49: "typically ... start in the morning. But ... 20%
-- random start time"): pickStartHour(roll1, roll2) maps two rolls in [0, 1) to MORNING_SHARE of servers uniformly in
-- MORNING_FROM..MORNING_TO (07:00-09:30, golden morning into day) and the rest uniformly over the whole day. On day
-- 9 the moon (Time/Moon) is between first quarter and waxing gibbous whatever the hour, so the first night has a
-- bright moon (age 9.0 at midnight, about 9.9 at the first evening of a morning start).
-- Interface: START_DAY, START_HOUR (the typical opening hour: base()'s default, the client's fallback),
--   MORNING_FROM, MORNING_TO, MORNING_SHARE, REAL_SECONDS_PER_DAY; pickStartHour(roll1, roll2) -> hour (pure);
--   base(startDay?, startHour?, realSecondsPerDay?) -> game seconds (pure); publish(rs, now?, startHour?) ->
--   { epoch, base, rate } (an existing epoch is kept; startHour default: pickStartHour on a fresh Random)
-- No side effects on require.

local Import = require("../Import")
local DayCurve = Import.shared("Time/DayCurve") :: typeof(require("../../shared/Time/DayCurve"))
local Clock = Import.shared("Time/Clock") :: typeof(require("../../shared/Time/Clock"))

local DayClock = {}

DayClock.START_DAY = 9
DayClock.MORNING_FROM = 7.0 -- 07:00, in DayCurve's golden morning (06:30-08:30)
DayClock.MORNING_TO = 9.5 -- 09:30, early in the day
DayClock.MORNING_SHARE = 0.8 -- the rest open at any hour
DayClock.START_HOUR = 8.0 -- a typical morning opening (the middle of the morning band)
DayClock.REAL_SECONDS_PER_DAY = Clock.secondsPerDay() -- Tunables clock.realSecondsPerDay (owner D49: 1014)

-- The clock hour a new server opens at, from two rolls in [0, 1): roll1 below MORNING_SHARE picks the morning band,
-- otherwise the whole day; roll2 places it uniformly within. Pure, so the mapping is testable.
function DayClock.pickStartHour(roll1: number, roll2: number): number
	local r2 = math.clamp(roll2, 0, 1)
	if roll1 < DayClock.MORNING_SHARE then
		return DayClock.MORNING_FROM + r2 * (DayClock.MORNING_TO - DayClock.MORNING_FROM)
	end
	return (r2 * 24) % 24
end

-- Game seconds at which the clock reads `startHour` on `startDay`.
function DayClock.base(startDay: number?, startHour: number?, realSecondsPerDay: number?): number
	local day = startDay or DayClock.START_DAY
	local hour = startHour or DayClock.START_HOUR
	local rspd = realSecondsPerDay or DayClock.REAL_SECONDS_PER_DAY
	return (day + DayCurve.dayFracAt(hour)) * rspd
end

function DayClock.publish(rs: Instance, now: number?, startHour: number?): { epoch: number, base: number, rate: number }
	local epoch = rs:GetAttribute("ClockEpoch")
	if type(epoch) == "number" then
		return {
			epoch = epoch,
			base = (rs:GetAttribute("ClockBase") :: number?) or 0,
			rate = (rs:GetAttribute("ClockRate") :: number?) or 1,
		}
	end
	local t = now or workspace:GetServerTimeNow()
	local hour = startHour
	if hour == nil then
		local R = Random :: any -- (the engine's; Lune has none, so math.random stands in there)
		local rng = if R ~= nil then R.new() else nil
		local function roll(): number
			return if rng then rng:NextNumber() else math.random()
		end
		local r1 = roll()
		hour = DayClock.pickStartHour(r1, roll())
	end
	local base = DayClock.base(nil, hour)
	rs:SetAttribute("ClockRealSecondsPerDay", DayClock.REAL_SECONDS_PER_DAY)
	rs:SetAttribute("ClockStartHour", hour)
	rs:SetAttribute("ClockBase", base)
	rs:SetAttribute("ClockRate", 1)
	rs:SetAttribute("ClockEpoch", t) -- last: a client that sees the epoch sees the rest
	return { epoch = t, base = base, rate = 1 }
end

return DayClock
