--!strict
-- Shared/World/HouseLights (owner D49: "an extra organicness to when the lights come on in different houses"): every
-- house its own evening in clock hours, deterministic (the same on every client), spread over the windows the brief
-- sets (on 17:45-21:00 weighted toward sunset; off 22:30-01:30, some later; a few early risers 05:30-07:00 off after
-- sunrise), no two neighbours alike, its rooms a few minutes apart, and a home whose resident is out dark. Run over the
-- real town's homes.
local Data = require("@shared/Data")
local HouseLights = require("@shared/World/HouseLights")

local HOMES = { house = true, guesthouse = true, estate_mansion = true, shelter_house = true, quay_building = true }

return function(t)
	local data = Data.default()
	local homes: { any } = {}
	for _, lot in data:lots() do
		if HOMES[lot.type] then
			table.insert(homes, lot)
		end
	end

	t.test("deterministic and stable: the same lot, day and hour give the same answer", function()
		for _, lot in homes do
			local a, b = HouseLights.evening(lot.id, 12)
			local c, d = HouseLights.evening(lot.id, 12)
			t.truthy(a == c and b == d, lot.id)
			t.eq(HouseLights.lit(lot.id, "EN1", 12, 19.5), HouseLights.lit(lot.id, "EN1", 12, 19.5))
		end
	end)

	t.test("evenings: on 17:45-21:00 weighted toward sunset, off 22:30-01:30 with a few night owls", function()
		local n, sunsetish, late, early = 0, 0, 0, 0
		local ons: { number } = {}
		for _, lot in homes do
			for day = 9, 38 do
				local on, off = HouseLights.evening(lot.id, day)
				n += 1
				t.truthy(on >= 17.75 and on <= 21, `{lot.id} on {on}`)
				t.truthy(off >= 22.5 and off <= 27.5, `{lot.id} off {off}`)
				table.insert(ons, on)
				if on >= 18.25 and on <= 19.75 then
					sunsetish += 1
				end
				if off > 25.5 then
					late += 1
				end
				local mOn, mOff = HouseLights.morning(lot.id, day)
				if mOn and mOff then
					early += 1
					t.truthy(mOn >= 5.5 and mOn <= 7, `{lot.id} early on {mOn}`)
					t.truthy(mOff >= 6.75 and mOff <= 8.25 + 1e-9 and mOff >= mOn + 0.39, `{lot.id} early off {mOff}`)
				end
			end
		end
		table.sort(ons)
		local median = ons[#ons // 2]
		print(
			`      {#homes} homes x 30 days: median on {string.format("%.2f", median)}, {sunsetish} of {n} in 18:15-19:45, late {late}, early {early}`
		)
		t.truthy(sunsetish > n * 0.45, "weighted toward sunset")
		t.truthy(median > 18.4 and median < 19.4, "the middle evening comes on at sunset")
		t.truthy(ons[1] < 18.3 and ons[#ons] > 20.3, "and the spread reaches both ends")
		t.truthy(late > n * 0.05 and late < n * 0.3, "some stay up later")
		t.truthy(early > n * 0.1 and early < n * 0.4, "a few early risers")
	end)

	t.test("no two neighbours alike: each home a different moment, and one evening is not the last", function()
		local seen: { [string]: string } = {}
		local sameDay = 0
		for _, lot in homes do
			local on, off = HouseLights.evening(lot.id, 20)
			local key = string.format("%.4f/%.4f", on, off)
			t.eq(seen[key], nil, `{lot.id} and {seen[key]} light together`)
			seen[key] = lot.id
			local on2 = HouseLights.evening(lot.id, 21)
			if math.abs(on2 - on) < 1e-9 then
				sameDay += 1
			end
		end
		t.truthy(sameDay < #homes * 0.2, "most evenings move a little day to day")
		-- the nearest neighbours: at least 3 clock minutes apart for most pairs
		local close, pairs = 0, 0
		for _, a in homes do
			local best, bestD = nil, math.huge
			for _, b in homes do
				if a ~= b then
					local d = (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2
					if d < bestD then
						best, bestD = b, d
					end
				end
			end
			if best then
				pairs += 1
				local x = HouseLights.evening(a.id, 15)
				local y = HouseLights.evening(best.id, 15)
				if math.abs(x - y) < 0.05 then
					close += 1
				end
			end
		end
		t.truthy(close < pairs * 0.15, `{close} of {pairs} next-door pairs within 3 minutes`)
	end)

	t.test("rooms a few minutes apart: a house lights group by group over its first half hour", function()
		local keys = { "EN1", "WN1", "ES1", "WS1", "EN2", "WN2" }
		local spreads = 0
		for _, lot in homes do
			local on = HouseLights.evening(lot.id, 14)
			local times: { number } = {}
			for _, k in keys do
				local g = HouseLights.group(lot.id, k)
				t.truthy(g.on >= 0 and g.on <= HouseLights.GROUP_ON)
				t.truthy(math.abs(g.off) <= HouseLights.GROUP_OFF)
				table.insert(times, on + g.on)
				-- before its own minute: dark; a moment after: lit
				t.falsy(HouseLights.lit(lot.id, k, 14, on + g.on - 0.01), `{lot.id}/{k} early`)
				t.truthy(HouseLights.lit(lot.id, k, 14, on + g.on + 0.01), `{lot.id}/{k} on`)
			end
			table.sort(times)
			if times[#times] - times[1] > 0.1 then
				spreads += 1
			end
		end
		t.truthy(spreads > #homes * 0.9, "nearly every house lights over several minutes, not at once")
	end)

	t.test("whole nights: lit after its evening, dark at 04:00 and at noon; ALWAYS buildings stay on", function()
		for _, lot in homes do
			t.falsy(HouseLights.lotLit(lot.id, 16, 12), `{lot.id} noon`)
			t.falsy(HouseLights.lotLit(lot.id, 16, 4.2), `{lot.id} 04:12`)
			t.truthy(HouseLights.lotLit(lot.id, 16, 21.6), `{lot.id} 21:36`)
		end
		t.truthy(HouseLights.lotLit("hospital_main", 16, 3, "hospital"), "the hospital at 03:00")
		t.falsy(HouseLights.lotLit("hospital_main", 16, 12, "hospital"))
	end)

	t.test("the resident: out, dark; just in, the rooms follow a minute or two later", function()
		local g = HouseLights.group("core_house_x", "EN1")
		t.eq(HouseLights.withResident(true, nil, g, 20.9), true, "nobody known: as scheduled")
		t.eq(HouseLights.withResident(true, HouseLights.AWAY, g, 20.9), false, "out: dark")
		t.eq(HouseLights.withResident(false, 20.8, g, 20.9), false, "in, but not its time")
		local need = HouseLights.SETTLE + math.min(g.on, HouseLights.SETTLE_SPREAD)
		t.eq(HouseLights.withResident(true, 20.9 - (need - 0.01) / 24, g, 20.9), false, "just came in")
		t.eq(HouseLights.withResident(true, 20.9 - (need + 0.01) / 24, g, 20.9), true, "settled in")
	end)
end
