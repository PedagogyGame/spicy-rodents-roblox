--!strict
-- The townsfolk's day (owner D49: "more scattered ... stay in their houses more and for their walks to be improved"):
-- Shared/Actors/Routine's outings by the hour (home most of the time, hardly anyone out at night, a modest crowd by
-- day); Server/AI/TownAI's homes (the bake's front doors, Tests/lib/BakedDoors, as Server/AI/HomeDoors reads them off
-- the place), the walk home and in through the front door, the crowd at noon spread over the town, and the pace of
-- the walk (each their own, a leg's own within a few per cent, a gentle start).
local Data = require("@shared/Data")
local Routine = require("@shared/Actors/Routine")
local PlayerHomes = require("@shared/World/PlayerHomes")
local TownAI = require("@server/AI/TownAI")
local Pedestrian = require("@server/Actors/Brains/Pedestrian")
local WalkWay = require("@shared/World/WalkWay")
local BakedDoors = require("@tests/lib/BakedDoors")

return function(t)
	local data = Data.default()

	local function keys(n: number): { string }
		local out = {}
		for i = 1, n do
			table.insert(out, `townsperson/L{i}`)
		end
		return out
	end

	local function townsfolk(world: any): { any }
		return TownAI.actorsOf(world, function(a)
			return a.post == "townsperson"
		end)
	end

	local function outdoors(world: any): { any }
		local out = {}
		for _, a in townsfolk(world) do
			if not a.home and (a.lift or 0) == 0 then
				table.insert(out, a)
			end
		end
		return out
	end

	-- a world on the real town with the bake's doors, its clock stood still at `hour` (or run from it, `rate` game hours
	-- a world second), watched from `focus` (nobody watching: none)
	local function world(hour: number, focus: { { x: number, z: number } }?, rate: number?): any
		local w = TownAI.build({ data = data, seed = 5, doors = BakedDoors(data) })
		TownAI.setClock(w, function()
			local h = hour + w.now * (rate or 0)
			return 9 + math.floor(h / 24), h % 24
		end)
		TownAI.setFocus(w, function()
			return focus or {}
		end)
		return w
	end

	local function run(w: any, seconds: number, each: ((i: number) -> ())?)
		for i = 1, math.floor(seconds * 60) do
			TownAI.stepFrame(w, 1 / 60)
			if each then
				each(i)
			end
		end
	end

	t.test("Routine: the same person keeps the same day; outings never overlap", function()
		for _, key in keys(60) do
			for day = 9, 20 do
				local a, b = Routine.outings(key, day), Routine.outings(key, day)
				t.eq(#a, #b)
				for i, o in a do
					t.truthy(o[1] == b[i][1] and o[2] == b[i][2], key)
					t.truthy(o[2] > o[1], key)
					if i > 1 then
						t.truthy(o[1] >= a[i - 1][2], `{key} day {day}: outings overlap`)
					end
				end
				t.eq(Routine.out(key, day, 12.3), Routine.out(key, day, 12.3))
			end
		end
	end)

	t.test("Routine: home most of the day, hardly anyone out at night, a modest crowd by day", function()
		local ks = keys(200)
		local shares: { string } = {}
		local total = 0
		for hour = 0, 23 do
			local s = Routine.share(ks, { 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 }, hour + 0.5)
			table.insert(shares, string.format("%02d:%2d%%", hour, math.floor(s * 100 + 0.5)))
			total += s
			if hour <= 4 then
				t.truthy(s <= 0.03, `{hour}:30 night: {s}`)
			elseif hour >= 21 then
				t.truthy(s <= 0.1, `{hour}:30 late evening: {s}`)
			elseif hour >= 9 and hour <= 15 then
				t.truthy(s >= 0.3 and s <= 0.65, `{hour}:30 day: {s}`)
			end
		end
		print("      out by hour: " .. table.concat(shares, " "))
		t.truthy(total / 24 <= 0.3, `out {total / 24} of the day on average: at home the rest`)
		-- every kind of day turns up, and nobody is out at every hour
		local kinds: { [string]: number } = {}
		for _, key in ks do
			local k = Routine.kindOf(key)
			kinds[k] = (kinds[k] or 0) + 1
		end
		for _, k in Routine.KINDS do
			t.truthy((kinds[k.name] or 0) >= 10, `kind {k.name}: {kinds[k.name]}`)
		end
	end)

	t.test("homes: one each, all over the town, never a player's, a step out front the sidewalks reach", function()
		local w = world(3)
		local players: { [string]: boolean } = {}
		for _, h in PlayerHomes.HOMES do
			players[h.lot] = true
		end
		local districts: { [string]: boolean } = {}
		local seen: { [string]: boolean } = {}
		local nd = 0
		local folk = townsfolk(w)
		for _, a in folk do
			local lot = a.homeLot
			t.truthy(lot ~= nil, `townsperson {a.id} has no home`)
			if lot then
				t.falsy(seen[lot], `{lot} shared`)
				t.falsy(players[lot], `{lot} is a player's home`)
				seen[lot] = true
				local d = data:lot(lot).district
				if not districts[d] then
					districts[d] = true
					nd += 1
				end
			end
		end
		t.truthy(#folk >= 25, `{#folk} townsfolk`)
		t.truthy(nd >= 5, `homes in {nd} districts`)
		for _, h in w.homes do
			t.truthy(WalkWay.solidAt(w.way, h.stepX, h.stepZ) == nil, `{h.lot}: the step is in a wall`)
		end
	end)

	t.test("night: everyone at home out of sight, no motor, nothing to draw", function()
		local w = world(3)
		run(w, 30)
		t.eq(#outdoors(w), 0, "nobody out at 03:00")
		for _, a in townsfolk(w) do
			t.truthy(a.home == true and (a.lift or 0) < -10, `{a.id} not hidden`)
		end
		local live = TownAI.liveness(w)
		t.truthy(live.ok, `stuck {#live.stuck} nan {live.nan} outside {live.outside}`)
	end)

	t.test("the walk home: by the way to the step, slowing, then in through the front door", function()
		-- out at noon, watched at home: then the outing ends (the clock jumps to 23:00) and they walk home
		local w = world(12)
		run(w, 2)
		local walkers: { any } = {}
		for _, a in outdoors(w) do
			if #walkers < 4 and a.homeLot then
				table.insert(walkers, a)
			end
		end
		t.truthy(#walkers >= 3, "some out at noon")
		local homeOf: { [number]: any } = {}
		local focus = {}
		for _, a in walkers do
			for _, h in w.homes do
				if h.lot == a.homeLot then
					homeOf[a.id] = h
					table.insert(focus, { x = h.stepX, z = h.stepZ })
				end
			end
		end
		TownAI.setFocus(w, function()
			return focus
		end)
		TownAI.setClock(w, function()
			return 9, 23
		end)
		local track: { [number]: { { number } } } = {}
		local inAt: { [number]: number } = {}
		run(w, 240, function(i)
			for _, a in walkers do
				if inAt[a.id] == nil then
					if a.home then
						inAt[a.id] = i / 60
					elseif i % 6 == 0 then
						track[a.id] = track[a.id] or {}
						table.insert(track[a.id], { a.x, a.z, a.speed })
					end
				end
			end
		end)
		for _, a in walkers do
			local h = homeOf[a.id]
			t.truthy(inAt[a.id] ~= nil, `{a.homeLot}: never got home`)
			local tr = track[a.id] or {}
			if inAt[a.id] and #tr > 0 then
				-- the last stretch: past the step, through the doorway, slowing to a stop just inside
				local last = tr[#tr]
				t.truthy(
					math.sqrt((last[1] - h.insideX) ^ 2 + (last[2] - h.insideZ) ^ 2) < 1.5,
					`{a.homeLot}: hid {math.sqrt((last[1] - h.insideX) ^ 2 + (last[2] - h.insideZ) ^ 2)} st from the doorway`
				)
				t.truthy(last[3] < 1.5, `{a.homeLot}: walked in at {last[3]} st/s, no slowing`)
				local passed = false
				for _, p in tr do
					if math.sqrt((p[1] - h.stepX) ^ 2 + (p[2] - h.stepZ) ^ 2) < 1.2 then
						passed = true
					end
					-- never through a wall on the way: inside a building only in its doorway
					local d = math.sqrt((p[1] - h.insideX) ^ 2 + (p[2] - h.insideZ) ^ 2)
					if d > 3 then
						t.truthy(WalkWay.solidAt(w.way, p[1], p[2]) == nil, `{a.homeLot}: in a wall at {p[1]}, {p[2]}`)
					end
				end
				t.truthy(passed, `{a.homeLot}: never on the step`)
			end
		end
	end)

	t.test("noon: a modest crowd spread over the town, nobody sharing a spot", function()
		local w = world(12)
		run(w, 60)
		local out = outdoors(w)
		local n = #townsfolk(w)
		t.truthy(#out >= n * 0.25 and #out <= n * 0.75, `{#out} of {n} out at noon`)
		local sum, close, crowd = 0, 0, 0
		local districts: { [string]: boolean } = {}
		local nd = 0
		for i, a in out do
			local best, near = math.huge, 0
			for j, b in out do
				if i ~= j then
					local d = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
					best = math.min(best, d)
					if d < 40 then
						near += 1
					end
				end
			end
			sum += best
			if best < 15 then
				close += 1
			end
			crowd = math.max(crowd, near)
			local bestLot, bd = nil, math.huge
			for _, l in data:lots() do
				local d = (l.x - a.x) ^ 2 + (l.z - a.z) ^ 2
				if d < bd then
					bd, bestLot = d, l
				end
			end
			if bestLot and not districts[bestLot.district] then
				districts[bestLot.district] = true
				nd += 1
			end
		end
		local mean = sum / math.max(1, #out)
		print(
			string.format(
				"      noon: %d out, nearest neighbour %.0f st on average, %d within 15 st of another, %d districts",
				#out,
				mean,
				close,
				nd
			)
		)
		t.truthy(mean >= 150, `mean nearest neighbour {mean} st (all out at once, before D49: 120)`)
		t.truthy(close <= 2, `{close} within 15 st of another`)
		t.truthy(crowd <= 2, `{crowd} others within 40 st of one person`)
		t.truthy(nd >= 4, `out in {nd} districts`)
		-- no two strollers share a lane end to end (Pedestrian occupancy)
		local per: { [any]: number } = {}
		for id, b in w.brains do
			local a = w.actorsById[id]
			if a.post == "townsperson" and not a.home and (b :: any).lane then
				per[(b :: any).lane] = (per[(b :: any).lane] or 0) + 1
			end
		end
		for _, c in per do
			t.truthy(c <= 2, `{c} on one lane`)
		end
	end)

	t.test("the walk: each their own pace, a leg within a few per cent of it, a gentle start", function()
		local w = world(11)
		local paces: { number } = {}
		local legs = 0
		local jolts, seen = 0, 0
		local last: { [number]: number } = {}
		run(w, 40, function()
			for id, b in w.brains do
				local a = w.actorsById[id]
				local brain = b :: any
				if a.post == "townsperson" and not a.home and brain.state == "walk" then
					legs += 1
					local j = Pedestrian.PACE_JITTER
					t.truthy(
						brain.legSpeed >= brain.walkSpeed * (1 - j) - 1e-6
							and brain.legSpeed <= brain.walkSpeed * (1 + j) + 1e-6,
						`leg {brain.legSpeed} of {brain.walkSpeed}`
					)
					t.truthy(a.speed <= 1.6 * 2.5 * (1 + j) + 0.05, `{a.speed} st/s`)
					local prev = last[id]
					if prev then
						seen += 1
						-- (60 frames a second: from a stand to a stroll over about half a second, never in a frame)
						if math.abs(a.speed - prev) > 0.5 then
							jolts += 1
						end
					end
				end
				last[id] = a.speed
			end
		end)
		for id, b in w.brains do
			if w.actorsById[id].post == "townsperson" then
				local s = (b :: any).walkSpeed
				t.truthy(s >= 0.8 * 2.5 and s <= 1.6 * 2.5, `walk speed {s}`)
				table.insert(paces, s)
			end
		end
		table.sort(paces)
		t.truthy(paces[#paces] - paces[1] > 0.8, "paces differ from person to person")
		t.truthy(legs > 100, "walking")
		t.eq(jolts, 0, `{jolts} jolts of more than 0.5 st/s in a frame (of {seen})`)
	end)
end
