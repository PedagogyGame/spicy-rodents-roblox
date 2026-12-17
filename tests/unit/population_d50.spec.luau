--!strict
-- The D50 amendment (owner, 2026-12-17: "there should be even more npcs in the game, by 10%"): every FRB post's
-- standing count is the pre-D50 count up 10%, rounded up a post (data/population.json); the floors are the same, the
-- reserve the same, and the hard cap only as high as the standing bodies and the reserve need; Population.validate
-- still holds the player slots (49 then; 50 since D52) and the brief's floors. On the real town (Server/AI/TownAI with the bake's doors)
-- the bodies are those counts, every townsperson has a home of their own that is not a player's (owner D49), the
-- bowling alley has six employees, and the server's work grows with the people: bodies moved a frame and brain ticks
-- a second up by no more than the people are.
local Data = require("@shared/Data")
local Population = require("@shared/Actors/Population")
local Ladder = require("@shared/Roles/Ladder")
local PlayerHomes = require("@shared/World/PlayerHomes")
local AlleyStaff = require("@shared/Attractions/AlleyStaff")
local TownAI = require("@server/AI/TownAI")
local BakedDoors = require("@tests/lib/BakedDoors")

-- the FRB column before the D50 amendment (standing, floor, full-server floor), reserve 10, hard cap 90
local BEFORE = table.freeze({
	townsperson = { 29, 8, 4 },
	shop_worker = { 6, 6, 6 },
	hospital_staff = { 14, 10, 10 },
	ambulance_crew = { 3, 2, 2 },
	police = { 15, 9, 9 },
	attraction_staff = { 5, 0, 0 },
})

-- n up 10%, rounded up (whole numbers: no floating point at the edges)
local function tenPercentUp(n: number): number
	return (n * 11 + 9) // 10
end

return function(t)
	local data = Data.default()
	local pop = data:population()

	t.test("every FRB post 10% up, rounded up; floors and reserve kept; the hard cap only as high as needed", function()
		local standing, full, before = 0, 0, 0
		local seen = 0
		for _, p in pop.posts do
			local b = BEFORE[p.id]
			t.truthy(b ~= nil, `{p.id}: a post the D50 count does not know`)
			if b then
				seen += 1
				t.eq(p.standing.frb, tenPercentUp(b[1]), `{p.id} standing`)
				t.eq(p.floor.frb, b[2], `{p.id} floor`)
				t.eq(p.fullFloor.frb, b[3], `{p.id} full-server floor`)
				before += b[1]
			end
			standing += p.standing.frb
			full += p.fullFloor.frb
		end
		t.eq(seen, 6)
		t.eq(before, 72)
		t.eq(standing, 82, "32 + 7 + 16 + 4 + 17 + 6")
		t.eq(pop.reserve.frb, 10)
		t.eq(pop.hardCap.frb, standing + pop.reserve.frb, "the hard cap is the standing bodies and the reserve")
		t.truthy(pop.hardCap.frb - full >= Ladder.server.maxPlayers, "every player at the full-server floors")
		local ok, errors = Population.validate(Population.fromData(pop, "frb"))
		t.truthy(ok, table.concat(errors, "; "))
		-- (the novelty riders are a named cast, one of each: unchanged)
		t.eq(pop.nonHumanoid.noveltyRiders, 6)
	end)

	t.test("on the real town: those bodies, a home each (never a player's), six alley employees", function()
		local w = TownAI.build({ data = data, seed = 5, doors = BakedDoors(data) })
		local byPost: { [string]: number } = {}
		for _, a in w.actors do
			if a.species == "human" then
				local k = a.post or "?"
				byPost[k] = (byPost[k] or 0) + 1
			end
		end
		for _, p in pop.posts do
			t.eq(byPost[p.id], p.standing.frb, p.id)
		end
		t.eq(byPost.rider, 6)
		local players: { [string]: boolean } = {}
		for _, h in PlayerHomes.HOMES do
			players[h.lot] = true
		end
		local lots: { [string]: boolean } = {}
		local districts: { [string]: boolean } = {}
		local homeDistricts: { [string]: boolean } = {}
		for _, h in w.homes do
			homeDistricts[data:lot(h.lot).district] = true
		end
		for _, a in w.actors do
			if a.post == "townsperson" then
				local lot = a.homeLot
				t.truthy(lot ~= nil, `townsperson {a.id} has no home`)
				if lot then
					t.falsy(lots[lot], `{lot} shared`)
					t.falsy(players[lot], `{lot} is a player's home`)
					lots[lot] = true
					districts[data:lot(lot).district] = true
				end
			end
		end
		for d in homeDistricts do
			t.truthy(districts[d], `nobody lives in {d}`)
		end
		local jobs: { [string]: boolean } = {}
		for _, a in w.actors do
			if a.job then
				jobs[a.job] = true
			end
		end
		for _, e in AlleyStaff.EMPLOYEES do
			t.truthy(jobs[e.id], `{e.id} is at work`)
		end
	end)

	t.test("the server's work grows with the people, no faster", function()
		-- the same town with the pre-D50 counts
		local old = table.clone(pop)
		old.posts = {}
		for _, p in pop.posts do
			local q = table.clone(p)
			q.standing = table.clone(p.standing)
			q.standing.frb = BEFORE[p.id][1]
			table.insert(old.posts, q)
		end
		local oldData = setmetatable({
			population = function(_self: any): any
				return old
			end,
		}, { __index = data })
		local function cost(d: any): (number, number, number)
			local moved, humans, ticks = 0, 0, 0
			for _, hour in { 3, 12 } do
				local w = TownAI.build({ data = d, seed = 5, doors = BakedDoors(data) })
				TownAI.setClock(w, function()
					return 9, hour
				end)
				TownAI.setFocus(w, function()
					return { { x = 0, z = 0 }, { x = 300, z = 200 }, { x = -400, z = -100 } }
				end)
				for f = 1, 60 * 12 do
					local m = TownAI.stepFrame(w, 1 / 60)
					if f > 60 * 2 then
						ticks += m.ticked
						-- (what ActorsRuntime moves a frame: every body but one parked at home)
						for _, a in w.actors do
							if not a.home then
								moved += 1
								if a.species == "human" then
									humans += 1
								end
							end
						end
					end
				end
			end
			return moved, humans, ticks
		end
		local m0, h0, k0 = cost(oldData)
		local m1, h1, k1 = cost(data)
		local people = 82 / 72
		print(
			string.format(
				"      bodies moved a frame x%.3f (people x%.3f), brain ticks x%.3f",
				m1 / m0,
				h1 / h0,
				k1 / k0
			)
		)
		t.truthy(m1 > m0 and m1 / m0 <= people + 0.02, `bodies moved x{m1 / m0}`)
		t.truthy(h1 / h0 <= people + 0.05, `people moved x{h1 / h0}`)
		t.truthy(k1 / k0 <= people + 0.02, `brain ticks x{k1 / k0}`)
	end)
end
