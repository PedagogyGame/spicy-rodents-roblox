--!strict
-- Infection/InfectionRules with the story budget (owner D55, 2026-12-18: "make them only a 4.4 min sequence, before
-- cure and release"): one tunable, infection.story, whose split sums to 264 s, and every branch of the dice (a
-- collapse at once, symptoms later then a walk in or a collapse, a walk in that overruns, an ambulance that never
-- comes, a crew far from the road, a player holding the body until the haze forces the sit, a player who walks in and
-- treats themselves) ends in the release between 250 and 280 s after the bite, simulated over many seeds with the
-- town's facts (the ambulance, the crew's walk, the ride, the bed, the walk in) drawn at random within what the town
-- can do. The cure is still only ever given at the hospital, and a forced sit holds the player's controls until the
-- release (the "ward" and "unward" effects, Infection/Delirium's lock).
local InfectionRules = require("@shared/Infection/InfectionRules")
local Delirium = require("@shared/Infection/Delirium")
local Tunables = require("@shared/Config/Tunables")
local Rng = require("@shared/Util/Rng")
local DeliriumView = require("@client/World/DeliriumView")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local SceneProps = require("@client/Render/SceneProps")

type Case = InfectionRules.Case

local LOW, HIGH = 250, 280

-- One whole story on a 0.2 s tick. `kind` picks the branch's facts: "ai" (the dice decide everything), "player" (held
-- from the bite, never walks in: the haze forces the sit), "selfTreat" (held, walks into the hospital at `walkAt`).
-- Returns the seconds from the bite to the release, the case, and what was seen on the way.
local function story(
	seed: number,
	kind: string,
	tweak: ((facts: { [string]: any }) -> ())?
): (number?, Case, { [string]: any })
	local P = InfectionRules.defaults()
	local dice = Rng.new(seed)
	local town = Rng.new(seed * 31 + 7) -- the town's facts, drawn apart from the rules' dice
	local function u(lo: number, hi: number): number
		return lo + (hi - lo) * town.next()
	end
	local facts = {
		nearHospital = town.next() < 0.05,
		route = if town.next() < 0.7 then u(60, 3200) else nil, -- studs of walk to the door (nil: no way)
		walkSlow = u(0.8, 1.6), -- how much slower than walkInSpeed the walk really is
		onRoadFor = if town.next() < 0.2 then u(1, 10) else 0, -- s on the asphalt when the collapse falls due
		assignAfter = u(0, 70), -- s from the call to an ambulance setting off
		driveThere = u(12, 160), -- s of its drive to the patient
		crewSecs = if town.next() < 0.15 then 0 else u(3, 70),
		driveBack = u(12, 120),
		bedAfter = u(0, 4),
		walkAt = u(5, 70), -- selfTreat: when the held person is through the doors
	}
	if tweak then
		tweak(facts)
	end
	local controller = if kind == "ai" then "ai" else "player"
	local case, _ =
		InfectionRules.newCase(1, 0, { controller = controller, nearHospital = facts.nearHospital }, dice.next, P)
	local seen: { [string]: any } = { maxPatientPlayer = false }
	local callAt, assignedAt, arriveAt, loadedAt, admittedAt, roadFrom = nil, nil, nil, nil, nil, nil
	local walkStart, walkSecs = nil, nil
	local now = 0
	while now < 600 do
		now += 0.2
		local st = case.state
		local inputs: InfectionRules.Inputs = { controller = controller }
		-- warded: the server reports the computer (the player is along for the ride)
		if case.warded then
			inputs.controller = "ai"
		end
		inputs.nearHospital = facts.nearHospital
		-- on the road for a while when a collapse falls due
		if (st == "bitten" or st == "symptomatic" or st == "walkin") and now >= case.untilT then
			roadFrom = roadFrom or now
			inputs.onRoad = now - roadFrom < facts.onRoadFor
		else
			roadFrom = nil
		end
		if st == "symptomatic" and now >= case.untilT and not case.falling and inputs.controller == "ai" then
			inputs.routeLen = facts.route
		end
		if st == "walkin" then
			walkStart = walkStart or now
			walkSecs = walkSecs or (math.min(facts.route or 0, P.walkInMaxDist) / P.walkInSpeed * facts.walkSlow)
			inputs.atEntrance = now - walkStart >= walkSecs
		end
		if kind == "selfTreat" then
			inputs.atEntrance = now >= facts.walkAt and (st == "incubating" or st == "symptomatic" or st == "treated")
		end
		-- the ambulance
		if st == "scene" or st == "enroute" then
			callAt = callAt or now
			if now - callAt >= facts.assignAfter then
				assignedAt = assignedAt or now
				inputs.ambulance = if now - assignedAt >= facts.driveThere then "arrived" else "assigned"
				inputs.crewSecs = facts.crewSecs
			else
				inputs.ambulance = "queued"
			end
		elseif st == "transit" then
			loadedAt = loadedAt or now
			-- (taken in out of sight with no ambulance, the service has none to wait for: in at once)
			inputs.ambulance = if seen.abandoned
				then "none"
				elseif now - loadedAt >= facts.driveBack then "home"
				else "returning"
		elseif st ~= "released" then
			inputs.ambulance = if arriveAt then "arrived" else "none"
		end
		if st == "approach" or st == "assess" or st == "loading" or st == "retrieve" then
			arriveAt = arriveAt or now
			inputs.ambulance = "arrived"
		end
		-- the hospital: a bed a moment after the doors, kept until the walk out
		if st == "admitted" then
			admittedAt = admittedAt or now
			inputs.hospital = if now - admittedAt >= facts.bedAfter then "bed" else "queued"
		elseif st == "treated" or st == "recovering" then
			inputs.hospital = "bed"
		end
		local effects = InfectionRules.advance(case, now, inputs, dice.next, P)
		for _, e in effects do
			if e.kind == "cure" then
				seen.cureAt = now
				seen.cureState = case.state
				seen.cureSelf = case.selfTreat
			elseif e.kind == "ward" then
				seen.wardAt = now
			elseif e.kind == "abandon" then
				seen.abandoned = true
			elseif e.kind == "unward" then
				seen.unwardAt = now
			end
		end
		if case.warded and InfectionRules.isPatient(case) and inputs.controller == "player" then
			seen.maxPatientPlayer = true
		end
		if case.state == "released" then
			return now - case.bittenAt, case, seen
		end
	end
	return nil, case, seen
end

return function(t)
	t.test(
		"one budget: infection.story sums to 264 s, the hospital's part is the larger half, the marks fit",
		function()
			local s = Tunables.get("infection.story")
			t.eq(s.total, 264, "4.4 minutes")
			local sum = 0
			for _, v in s.phases do
				sum += v
			end
			t.eq(sum, s.total, "the split is the whole budget")
			local p = s.phases
			local hospital = p.admit + p.treat + p.recover + p.discharge
			t.truthy(hospital > s.total / 2, `the hospital's share {hospital} s`)
			-- the latest marks leave the hospital its minimum inside 280 s
			t.truthy(s.admitBy + s.wheelMax + s.treatMin + p.recover + p.discharge <= HIGH)
			t.truthy(s.arriveBy < s.admitBy)
			t.truthy(s.unload + s.triage < p.admit)
			local d = InfectionRules.defaults()
			t.eq(d.story.total, 264)
			t.truthy(d.deliriumSecs ~= nil and d.deliriumSecs[1] > 0)
			t.eq(#InfectionRules.STATES, 17)
		end
	)

	t.test("every branch of the dice ends in the release within 250-280 s (2,000 seeds each)", function()
		local worst = { ai = { math.huge, 0 }, player = { math.huge, 0 }, selfTreat = { math.huge, 0 } }
		local branches: { [string]: number } = {}
		for _, kind in { "ai", "player", "selfTreat" } do
			for seed = 1, 2000 do
				local secs, case, seen = story(seed, kind)
				t.truthy(secs ~= nil, `{kind} seed {seed}: never released (stuck in {case.state})`)
				if secs then
					t.truthy(secs >= LOW and secs <= HIGH, `{kind} seed {seed}: {secs} s`)
					worst[kind][1] = math.min(worst[kind][1], secs)
					worst[kind][2] = math.max(worst[kind][2], secs)
				end
				t.truthy(not case.infected, "cured")
				-- the cure only at the hospital: in a bed (treated -> recovering) or standing inside it
				t.truthy(
					seen.cureState == "recovering" or (seen.cureSelf and seen.cureState == "released"),
					`{kind} seed {seed}: cured in {seen.cureState}`
				)
				local branch = (if case.immediate then "now" else "later")
					.. "/"
					.. (case.arrival or "?")
					.. (if seen.wardAt then "/ward" else "")
				branches[branch] = (branches[branch] or 0) + 1
			end
		end
		-- the branches were all taken
		for _, b in { "now/ambulance", "later/ambulance", "later/walk", "later/ambulance/ward" } do
			t.truthy((branches[b] or 0) > 20, `branch {b} taken {branches[b] or 0} times`)
		end
		for kind, w in worst do
			print(`    {kind}: {math.floor(w[1] * 10) / 10} .. {math.floor(w[2] * 10) / 10} s`)
		end
	end)

	t.test("the town at its worst: no ambulance ever, the slowest walk in, the road, a crew far off", function()
		for seed = 1, 300 do
			for _, tweak in
				{
					function(f)
						f.assignAfter = 999
					end,
					function(f)
						f.route, f.walkSlow, f.nearHospital = 1000, 3, false
					end,
					function(f)
						f.crewSecs, f.driveThere, f.driveBack = 300, 115, 300
					end,
					function(f)
						f.onRoadFor = 999
					end,
				}
			do
				for _, kind in { "ai", "player" } do
					local secs = story(seed, kind, tweak)
					t.truthy(secs ~= nil and secs >= LOW and secs <= HIGH, `{kind} seed {seed}: {secs} s`)
				end
			end
		end
	end)

	t.test("a typical story ends on the budget: 264 s from the bite to the door", function()
		-- a collapse at once, the ambulance there about 50 s after the bite, a crew walk of 10 s, a 35 s ride, a bed at once
		local found = 0
		for seed = 1, 200 do
			local secs, case = story(seed, "ai", function(f)
				f.nearHospital, f.onRoadFor = false, 0
				f.assignAfter, f.driveThere, f.crewSecs, f.driveBack, f.bedAfter = 2, 30, 10, 35, 0
			end)
			if case.immediate then
				found += 1
				t.truthy(secs ~= nil and math.abs((secs :: number) - 264) < 1, `seed {seed}: {secs} s`)
				t.eq(case.arrival, "ambulance")
			end
		end
		t.truthy(found > 50, `{found} collapses at once`)
	end)

	t.test("a full hospital: a bed given late cuts the treatment so the release is still by story.latest", function()
		-- (one tick of the 0.2 s clock per step on the way over the mark)
		for seed = 1, 300 do
			for _, wait in { 10, 20, 30 } do
				local secs = story(seed, "ai", function(f)
					f.bedAfter = wait
				end)
				t.truthy(secs ~= nil and secs >= LOW and secs <= HIGH + 1, `seed {seed}, bed after {wait} s: {secs} s`)
			end
		end
	end)

	t.test(
		"the held body: the haze builds, forces the sit, holds the controls, eases in the bed, lets go at the door",
		function()
			local P = InfectionRules.defaults()
			local dice = Rng.new(11)
			local held = { controller = "player" }
			local case = InfectionRules.newCase(9, 0, held, dice.next, P)
			t.eq(case.state, "incubating")
			t.eq(Delirium.ramp(case, 1).phase, "clear")
			local now = 0
			local function run(untilT: number, inputs: { [string]: any }): { string }
				local kinds = {}
				while now < untilT do
					now += 0.2
					for _, e in InfectionRules.advance(case, now, inputs :: any, dice.next, P) do
						table.insert(kinds, e.kind)
					end
				end
				return kinds
			end
			run(P.incubateSecs[2] + 0.5, held)
			t.eq(case.state, "symptomatic")
			t.truthy(case.peakAt ~= nil, "the peak is set")
			local r = Delirium.ramp(case, now)
			t.eq(r.phase, "building")
			t.eq(r.from, 0)
			t.eq(r.to, 1)
			t.truthy(not r.locked, "not yet")
			local mid = (r.t0 + r.t1) / 2
			local lv = Delirium.level(r, mid)
			t.truthy(lv > 0.3 and lv < 0.7, `half way: {lv}`)
			t.truthy(Delirium.level(r, r.t0 + 1) < Delirium.level(r, r.t1 - 1), "it grows")
			-- the peak: the sit is forced, the controls are taken
			local kinds = run((case.peakAt :: number) + 0.3, held)
			t.truthy(table.find(kinds, "ward") ~= nil, "ward")
			t.truthy(table.find(kinds, "collapse") ~= nil, "the forced sit")
			t.truthy(table.find(kinds, "standDown") == nil)
			t.eq(case.state, "down")
			t.truthy(case.warded)
			t.eq(InfectionRules.status(case), "fainted")
			local pr = Delirium.ramp(case, now)
			t.eq(pr.phase, "peak")
			t.truthy(pr.locked, "controls taken")
			t.eq(Delirium.level(pr, now), 1)
			-- whoever reports the body (the player still holds it in the ledger) it stays a patient: never stood up
			run(now + 3, held)
			t.truthy(case.warded and InfectionRules.isPatient(case), "still a patient while the player holds it")
			-- the ambulance takes them in (the service reports the computer from here)
			local ai = { controller = "ai" }
			run(now + 20, { controller = "ai", ambulance = "arrived", crewSecs = 5 })
			run(now + 25, { controller = "ai", ambulance = "arrived", crewSecs = 5 })
			run(now + 30, { controller = "ai", ambulance = "home" })
			run(now + 1, { controller = "ai", hospital = "bed" })
			t.eq(case.state, "treated")
			t.eq(InfectionRules.status(case), "inBed")
			local er = Delirium.ramp(case, now)
			t.eq(er.phase, "easing")
			t.truthy(er.locked)
			t.truthy(Delirium.level(er, er.t1) < Delirium.level(er, er.t0), "the treatment eases it")
			t.truthy(case.infected, "only the cure clears it")
			kinds = run(case.untilT + 0.3, { controller = "ai", hospital = "bed" })
			t.truthy(table.find(kinds, "cure") ~= nil)
			t.eq(case.state, "recovering")
			t.truthy(not case.infected)
			t.truthy(Delirium.ramp(case, now).locked, "still the server's until the door")
			kinds = run(now + P.story.phases.recover + P.story.phases.discharge + 1, ai)
			t.truthy(table.find(kinds, "discharge") ~= nil)
			t.truthy(table.find(kinds, "release") ~= nil)
			t.truthy(table.find(kinds, "unward") ~= nil, "the controls come back at the release")
			t.eq(case.state, "released")
			t.truthy(not case.warded)
			local cr = Delirium.ramp(case, now)
			t.truthy(not cr.locked)
			t.eq(Delirium.level(cr, now), 0)
			t.truthy(math.abs(now - 264) < 20, `released at {now}`)
		end
	)

	t.test("the held body that walks in before the peak treats itself: the haze fades, cured at the end", function()
		local P = InfectionRules.defaults()
		local dice = Rng.new(3)
		local case = InfectionRules.newCase(2, 0, { controller = "player" }, dice.next, P)
		local now = 0
		while case.state ~= "symptomatic" do
			now += 0.2
			InfectionRules.advance(case, now, { controller = "player" } :: any, dice.next, P)
		end
		now += 5
		InfectionRules.advance(case, now, { controller = "player" } :: any, dice.next, P)
		local before = Delirium.level(Delirium.ramp(case, now), now)
		t.truthy(before > 0, "some haze")
		now += 0.2
		local fx = InfectionRules.advance(case, now, { controller = "player", atEntrance = true } :: any, dice.next, P)
		t.eq(case.state, "treated")
		t.truthy(case.selfTreat)
		t.eq(fx[1].key, "treating")
		local r = Delirium.ramp(case, now)
		t.eq(r.phase, "treating")
		t.truthy(math.abs(r.from - before) < 0.1, "it fades from where it was")
		t.eq(r.to, 0)
		t.truthy(not r.locked, "the player walks about the hospital")
		t.eq(case.untilT, 264, "cured at the end of the story")
	end)

	t.test("the haze is mild: every part capped, nothing faster than half a cycle a second, eased, no flash", function()
		for _, hz in Delirium.HZ do
			t.truthy(hz > 0 and hz <= Delirium.MAX_HZ, `a wave of {hz} Hz`)
		end
		t.truthy(Delirium.MAX_HZ < 3, "well under the flash threshold (3 a second)")
		local C = Delirium.CAP
		local prev: Delirium.Look? = nil
		for i = 0, 2000 do
			local tt = i / 60
			local level = math.clamp(tt / 20, 0, 1)
			local l = Delirium.look(level, tt)
			t.truthy(l.blur >= 0 and l.blur <= C.blur, "blur capped")
			t.truthy(l.saturation <= 0 and l.saturation >= C.saturation)
			t.truthy(math.abs(l.roll) <= C.roll + 1e-9 and math.abs(l.pitch) <= C.pitch + 1e-9)
			t.truthy(l.vignette >= 0 and l.vignette <= C.vignette)
			t.truthy(l.muffle >= 0 and l.muffle <= C.muffle)
			for _, c in l.tint do
				t.truthy(c > 0.85 and c <= 1, "the tint stays near white")
			end
			if prev then
				-- one frame apart (60 a second) the picture barely changes: no flash, no jump
				t.truthy(math.abs(l.blur - prev.blur) < 0.15, "the blur moves smoothly")
				t.truthy(math.abs(l.saturation - prev.saturation) < 0.01)
				t.truthy(math.abs(l.roll - prev.roll) < 0.002)
			end
			prev = l
		end
		-- clear at level 0
		local clear = Delirium.look(0, 12.3)
		t.eq(clear.blur, 0)
		t.eq(clear.vignette, 0)
		t.eq(clear.roll, 0)
		-- the level only eases (no step at either end of a ramp)
		local r = { phase = "building", from = 0, to = 1, t0 = 10, t1 = 40, locked = false }
		t.eq(Delirium.level(r, 5), 0)
		t.eq(Delirium.level(r, 50), 1)
		t.truthy(Delirium.level(r, 10.5) < 0.01 and Delirium.level(r, 39.5) > 0.99, "eased in and out")
		-- the screen: a cover only for the ride out of sight with the controls taken; the vignette's edge
		t.eq(DeliriumView.coverWant("transit", true), DeliriumView.COVER)
		t.eq(DeliriumView.coverWant("transit", nil), 0)
		t.eq(DeliriumView.coverWant("down", true), 0)
		t.eq(DeliriumView.edgeAlpha(0), 1)
		t.truthy(DeliriumView.edgeAlpha(0.6) < 1)
	end)

	t.test("the acts on the body: a kneeling act is posed as the kneel, lying back lowers the patient", function()
		t.eq(AnimationDriver.actTask("crouchCheck", nil), "kneel")
		t.eq(AnimationDriver.actTask("comfort", "x"), "kneel")
		t.eq(AnimationDriver.actTask("phoneCall", nil), nil)
		t.eq(AnimationDriver.actTask(nil, "kneel"), "kneel", "a task of its own is kept")
		t.truthy(AnimationDriver.actDrop("lieBack") > 0)
		t.eq(AnimationDriver.actDrop("holdHead"), 0)
		t.eq(AnimationDriver.actDrop(nil), 0)
		local rec = AnimationDriver.medPose("recovering", 3)
		t.eq(rec.clip, "sit", "sitting up in the bed once cured")
		t.truthy(rec.flat)
		-- what is in their hands
		t.truthy(SceneProps.want("phoneCall", nil, nil).phone)
		t.truthy(SceneProps.want("chart", nil, nil).clipboard)
		local bed = SceneProps.want("restBed", true, true)
		t.truthy(bed.pole and bed.bag and bed.compress)
		t.eq(next(SceneProps.want(nil, nil, nil)), nil)
	end)
end
