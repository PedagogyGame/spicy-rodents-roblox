--!strict
-- The ambulance and hospital scenes (owner D46: "improve ambulence and hospital scenes"), the pure parts: the wheel-in's
-- states and legs (Shared/Hospital/HospitalScene), the treatment that waits for the bed (Server/Hospital/
-- HospitalService moving/settle), the hospital staff's rounds as work stops facing the beds, the crew's kneel
-- (Brains/Directive act, Brains/Staff), the stretcher (Client/Render/MedicalView, Animation/AnimationDriver), the
-- cure's glow, and the ambulance's lights and cues (Client/Render/Beacons, Server/Traffic/TrafficService.beaconsOn).
-- Every way here is checked against the furnished hospital in tests/unit/hospital_ways.spec.
local Data = require("@shared/Data")
local Tunables = require("@shared/Config/Tunables")
local HospitalLayout = require("@shared/Infection/HospitalLayout")
local HospitalScene = require("@shared/Hospital/HospitalScene")
local HospitalService = require("@server/Hospital/HospitalService")
local TrafficService = require("@server/Traffic/TrafficService")
local Common = require("@server/Actors/Brains/Common")
local Directive = require("@server/Actors/Brains/Directive")
local Staff = require("@server/Actors/Brains/Staff")
local MedicalView = require("@client/Render/MedicalView")
local AnimationDriver = require("@client/Animation/AnimationDriver")
local Beacons = require("@client/Render/Beacons")

local function len(points: { { number } }): number
	local total = 0
	for i = 2, #points do
		total += math.sqrt((points[i][1] - points[i - 1][1]) ^ 2 + (points[i][2] - points[i - 1][2]) ^ 2)
	end
	return total
end

return function(t)
	local layout = HospitalLayout.fromData(Data.default(), Tunables.get("hospital.beds")) :: HospitalLayout.Layout

	t.test("the wheel-in: door, a stop at triage, the bed; nothing happens until the leg is walked", function()
		local legs: { HospitalScene.Leg } = {
			{ where = "door", points = { { 0, 0 }, { 0, 10 } }, pause = 0 },
			{ where = "triage", points = { { 5, 10 } }, pause = 3.5 },
			{ where = "bed", points = { { 5, 20 } }, pause = 0 },
		}
		local w = HospitalScene.newWheel(legs, 100)
		t.eq(w.phase, "moving")
		t.eq(w.at, 1)
		t.eq(HospitalScene.step(w, 101, false), nil, "still walking the first leg")
		t.eq(HospitalScene.step(w, 110, true), "leg", "through the doors: on to triage")
		t.eq(w.at, 2)
		t.eq(HospitalScene.step(w, 120, true), "pause", "at the triage desk")
		t.eq(w.phase, "paused")
		t.eq(HospitalScene.step(w, 123, true), nil, "the nurses look them over")
		t.eq(HospitalScene.step(w, 123.5, true), "leg", "on to the bed after 3.5 s")
		t.eq(w.at, 3)
		t.eq(HospitalScene.step(w, 124, false), nil)
		t.eq(HospitalScene.step(w, 130, true), "bed")
		t.eq(w.phase, "done")
		t.eq(HospitalScene.step(w, 131, true), nil, "done is the end")
		t.eq(HospitalScene.newWheel({}, 0).phase, "done")
	end)

	t.test("the wheel-in's legs on the real hospital: in at the doors, to the intake, to the bed", function()
		t.eq(#layout.beds, HospitalLayout.BEDS)
		local bay = { layout.outside[1] + 30, layout.outside[2] + 12 }
		for _, bed in layout.beds do
			local legs = HospitalScene.wheelLegs(layout, bed, { bay, layout.outside })
			t.eq(#legs, 3)
			t.deepEq({ legs[1].where, legs[2].where, legs[3].where }, { "door", "triage", "bed" })
			local door = legs[1].points
			t.deepEq(door[1], bay, "from behind the ambulance")
			t.deepEq(door[#door], layout.entrance, "in at the doors")
			t.eq(#door, 3, "the spot in front of the doors once, not twice")
			t.deepEq(legs[2].points[#legs[2].points], layout.intake, "to the triage desk")
			t.eq(legs[2].pause, HospitalScene.TRIAGE_SECS)
			t.deepEq(legs[3].points[#legs[3].points], { bed.x, bed.z }, "to the bed")
			-- the last stretch is along the cot from its foot (the stretcher draws up over it lengthways)
			local last = legs[3].points[#legs[3].points - 1]
			t.near(last[1], bed.foot[1], 1e-6)
			t.near(last[2], bed.foot[2], 1e-6)
			t.truthy(len(legs[2].points) + len(legs[3].points) < 400, "a short way inside")
		end
		-- with no way found outside: just in through the doors from in front of them
		local legs = HospitalScene.wheelLegs(layout, layout.beds[1], nil)
		t.deepEq(legs[1].points, { layout.outside, layout.entrance })
	end)

	t.test("following behind: trimEnd takes the last studs off a way, round its corners", function()
		local way = { { 0, 0 }, { 10, 0 }, { 10, 3 } }
		t.deepEq(HospitalScene.trimEnd(way, 1), { { 0, 0 }, { 10, 0 }, { 10, 2 } })
		local round = HospitalScene.trimEnd(way, 4.5)
		t.eq(#round, 2)
		t.near(round[2][1], 8.5, 1e-9)
		t.near(round[2][2], 0, 1e-9)
		t.deepEq(HospitalScene.trimEnd(way, 50), { { 0, 0 } })
		t.deepEq(way, { { 0, 0 }, { 10, 0 }, { 10, 3 } }, "the way itself is untouched")
		local x, z = HospitalScene.behind(0, 0, 0, 10, HospitalScene.HEAD)
		t.near(x, 0, 1e-9)
		t.near(z, -HospitalScene.HEAD, 1e-9)
	end)

	t.test("the treatment starts when the patient is in the bed, not when the bed is given", function()
		local h = HospitalService.new({ beds = 2, treatSecs = 30 })
		t.eq(h:admit("a", 0), 1)
		h:moving("a")
		t.eq(#h:step(40), 0, "wheeled in for 40 s: no treatment on the way")
		t.eq(h:stateOf("a"), "bed")
		h:settle("a", 45)
		t.eq(#h:step(74), 0)
		t.deepEq(h:step(75), { "a" }, "30 s in the bed")
		-- someone admitted and never moving is treated from the bed as before
		t.eq(h:admit("b", 100), 2)
		t.deepEq(h:step(130), { "b" })
		-- settling twice changes nothing; settling someone not on the way does nothing
		h:settle("b", 200)
		t.eq(h:stateOf("b"), "done")
		h:discharge("a")
		h:discharge("b")
		t.eq(h:freeBeds(), 2)
	end)

	t.test("rounds: the hospital's staff stop at each bed facing it, the desk staff face the check-in spot", function()
		t.truthy(#layout.posts >= 3)
		local holdsTotal = 0
		for _, post in layout.posts do
			local stops = HospitalScene.staffStops(layout, post, 0)
			t.eq(#stops, #post.points, `{post.id}: one stop at each point of the post`)
			local holds = HospitalScene.holdStops(stops)
			t.truthy(holds >= 1, `{post.id}: somewhere to stand a while`)
			holdsTotal += holds
			for _, s in stops do
				-- every stop is a point of the post (the bake keeps the posts clear)
				local on = false
				for _, p in post.points do
					on = on or (math.abs(p[1] - s.x) + math.abs(p[2] - s.z) < 1e-6)
				end
				t.truthy(on, `{post.id}: a stop off the post`)
				if s.hold > 0 then
					t.truthy(s.yaw ~= nil and s.yaw ~= 0, `{post.id}: a hold faces somewhere`)
				end
			end
			t.truthy(stops[1].hold > 0, `{post.id}: starts at a stop that holds`)
			if post.room == "reception" then
				for _, s in stops do
					local want = math.atan2(layout.reception[1] - s.x, layout.reception[2] - s.z)
					t.near(s.yaw :: number, want, 1e-6, "behind the desk, facing the check-in spot")
				end
			else
				-- each bed of the round is stopped at once, facing it
				local beds = 0
				for _, s in stops do
					for _, b in layout.beds do
						if math.abs(b.foot[1] - s.x) + math.abs(b.foot[2] - s.z) < 0.2 and s.hold > 0 then
							beds += 1
							t.eq(s.hold, HospitalScene.HOLD_BED)
							t.near(s.yaw :: number, math.atan2(b.x - s.x, b.z - s.z), 1e-6, "facing the bed")
						end
					end
				end
				t.truthy(beds >= 1, `{post.id}: stops at its beds`)
			end
			-- people sharing a round start at different stops that hold, the same loop in the same order
			if holds >= 2 then
				local other = HospitalScene.staffStops(layout, post, 1)
				t.truthy(
					math.abs(other[1].x - stops[1].x) + math.abs(other[1].z - stops[1].z) > 0.5,
					`{post.id}: two people start apart`
				)
				t.truthy(other[1].hold > 0)
				local found = false
				for k = 1, #stops do
					local same = true
					for i = 1, #stops do
						local a, b = stops[(k - 1 + i - 1) % #stops + 1], other[i]
						same = same and a.x == b.x and a.z == b.z and a.hold == b.hold
					end
					found = found or same
				end
				t.truthy(found, `{post.id}: the same round, started elsewhere`)
			end
		end
		print(`      {#layout.posts} posts, {holdsTotal} stops where staff stand a while`)
	end)

	t.test("a member of staff on a round of stops stands at each bed, facing it, then walks on", function()
		local post: HospitalLayout.Post? = nil
		for _, p in layout.posts do
			if p.room ~= "reception" and post == nil then
				post = p
			end
		end
		assert(post, "a ward round")
		local stops = HospitalScene.staffStops(layout, post, 0)
		local actor = Common.newActor(1, "human", "hospital_staff", "Staff", stops[1].x, stops[1].z, 2.5)
		local brain =
			Staff.new(actor, { stationX = stops[1].x, stationZ = stops[1].z, index = 2, stops = stops }) :: any
		local c: Common.Ctx = {
			now = 0,
			groundAt = function()
				return 0
			end,
		} :: any
		local stood, faced = 0, 0
		for _ = 1, 240 do
			brain:think(0.1, c)
			if actor.intent.mode == "stand" and actor.intent.heading ~= 0 then
				stood += 0.1
				for _, s in stops do
					if s.hold > 0 and math.abs(s.x - actor.x) + math.abs(s.z - actor.z) < 2 then
						if math.abs(actor.intent.heading - (s.yaw :: number)) < 1e-6 then
							faced += 1
						end
					end
				end
			elseif actor.intent.mode == "walk" then
				-- the motor in a nutshell: straight to the target at the pace
				local dx, dz = actor.intent.tx - actor.x, actor.intent.tz - actor.z
				local d = math.sqrt(dx * dx + dz * dz)
				local step = math.min(d, actor.intent.speed * 0.1)
				if d > 0 then
					actor.x += dx / d * step
					actor.z += dz / d * step
				end
			end
		end
		t.truthy(stood >= HospitalScene.HOLD_BED, `stood {stood} s at the beds in 24 s`)
		t.truthy(faced > 0, "facing the bed while there")
	end)

	t.test("the crew kneels by the patient: a Directive's act once standing at the end of the order", function()
		local d = Directive.new()
		Directive.set(d, { mode = "route", points = { { 10, 0 } }, speed = 8, after = "stand", act = "kneel" })
		t.eq(Directive.act(d), nil, "not on the way")
		d.done = true
		t.eq(Directive.act(d), "kneel", "down beside the patient")
		Directive.set(d, { mode = "hold", x = 0, z = 0 })
		d.done = true
		t.eq(Directive.act(d), nil, "a new order without an act: on their feet")
		local snap = Directive.snapshot(d)
		Directive.set(d, { mode = "route", points = { { 1, 1 } }, after = "stand", act = "kneel" })
		local back = Directive.new()
		Directive.restore(back, Directive.snapshot(d))
		t.eq(back.act, "kneel", "kept across a hand-over")
		t.eq(snap.act, nil)
		-- the staff brain takes the act as the actor's task (the runtime writes it as the body's Task)
		local actor = Common.newActor(7, "human", "ambulance_crew", "Staff", 0, 0, 2.5)
		local brain = Staff.new(actor, { stationX = 0, stationZ = 0, index = 1 }) :: any
		brain:onEvent({
			type = "medical",
			mode = "route",
			points = { { actor.x + 0.5, actor.z } },
			after = "stand",
			act = "kneel",
		})
		brain:think(0.1, { now = 0 } :: any)
		t.eq(actor.task, "kneel")
		local kneel = AnimationDriver.taskPose(actor.task, 3)
		t.eq(kneel.clip, "sit", "the kneel pose (down on the heels)")
		brain:onEvent({ type = "medical" })
		brain:think(0.1, { now = 0 } :: any)
		t.eq(actor.task, nil, "let go: no longer kneeling")
	end)

	t.test("the nurse stands on the bedside spot, off the round's stop at the bed's foot (an exact route)", function()
		-- the spot: in from the foot toward the cot, clear of the round's stop by more than a body's width
		for _, bed in layout.beds do
			local spot = HospitalScene.nurseSpot(bed)
			local fromFoot = math.sqrt((spot[1] - bed.foot[1]) ^ 2 + (spot[2] - bed.foot[2]) ^ 2)
			local fromBed = math.sqrt((spot[1] - bed.x) ^ 2 + (spot[2] - bed.z) ^ 2)
			t.near(fromFoot, HospitalScene.NURSE_IN, 1e-6)
			t.truthy(fromBed >= HospitalLayout.BED.length / 2 + 1, "off the end of the cot")
		end
		-- a plain route stands up to REACH short of its last point; an exact one on it (the brain thinking once a second
		-- or every frame, the motor stepping straight to the target in between)
		local function standsAt(exact: boolean, every: number): number
			local d = Directive.new()
			local actor = Common.newActor(3, "human", "hospital_staff", "Staff", -10, 0, 2.5)
			Directive.set(d, {
				mode = "route",
				points = { { 0, 0 }, { 0, HospitalScene.NURSE_IN } },
				speed = 5,
				after = "stand",
				exact = exact,
			})
			local since = math.huge
			for _ = 1, 600 do
				since += 1 / 60
				if since >= every then
					since = 0
					Directive.think(d, actor, every, { now = 0 } :: any)
				end
				local intent = actor.intent
				if intent.mode == "walk" then
					local dx, dz = intent.tx - actor.x, intent.tz - actor.z
					local dist = math.sqrt(dx * dx + dz * dz)
					local step = math.min(dist, intent.speed / 60)
					if dist > 1e-6 then
						actor.x += dx / dist * step
						actor.z += dz / dist * step
					end
				end
			end
			t.truthy(d.done, "the route is walked")
			return math.sqrt(actor.x ^ 2 + (actor.z - HospitalScene.NURSE_IN) ^ 2)
		end
		for _, every in { 1 / 60, 1 } do
			t.truthy(standsAt(true, every) <= Directive.EXACT, `exact, thinking every {every} s`)
		end
		t.truthy(standsAt(false, 1 / 60) > 1, "a plain route stops short")
		local d = Directive.new()
		Directive.set(d, { mode = "route", points = { { 1, 1 } }, after = "stand", exact = true })
		local back = Directive.new()
		Directive.restore(back, Directive.snapshot(d))
		t.truthy(back.exact, "kept across a hand-over")
		Directive.set(d, { mode = "route", points = { { 1, 1 } }, exact = true })
		t.truthy(not d.exact, "only a route that stands at its end")
	end)

	t.test("the stretcher's way is walked tight: every corner of the lanes, none cut past a wall's end", function()
		-- a corner at (0, 10), then away along x: a plain route turns REACH before it, a tight one on it
		local function closest(tight: boolean): number
			local d = Directive.new()
			local actor = Common.newActor(4, "human", "townsperson", "Pedestrian", 0, 0, 2.5)
			Directive.set(d, {
				mode = "route",
				points = { { 0, 10 }, { 10, 10 } },
				speed = HospitalScene.WHEEL_SPEED,
				after = "stand",
				tight = tight,
			})
			local best = math.huge
			for _ = 1, 600 do
				Directive.think(d, actor, 1 / 60, { now = 0 } :: any)
				local intent = actor.intent
				if intent.mode == "walk" then
					local dx, dz = intent.tx - actor.x, intent.tz - actor.z
					local dist = math.sqrt(dx * dx + dz * dz)
					local step = math.min(dist, intent.speed / 60)
					if dist > 1e-6 then
						actor.x += dx / dist * step
						actor.z += dz / dist * step
					end
				end
				best = math.min(best, math.sqrt(actor.x ^ 2 + (actor.z - 10) ^ 2))
			end
			t.truthy(d.done, "walked")
			return best
		end
		t.truthy(closest(true) <= Directive.EXACT, "on the corner")
		t.truthy(closest(false) > 1, "a plain route cuts it")
		local d = Directive.new()
		Directive.set(d, { mode = "route", points = { { 1, 1 } }, tight = true })
		local back = Directive.new()
		Directive.restore(back, Directive.snapshot(d))
		t.truthy(back.tight, "kept across a hand-over")
	end)

	t.test("the stretcher: drawn under a patient on it, the mattress at the cot's height, no red anywhere", function()
		local look = MedicalView.look("stretcher")
		t.truthy(look.stretcher == true and not look.hidden and not look.eyes)
		t.truthy(not MedicalView.look("down").stretcher and not MedicalView.look("treated").stretcher)
		-- sat up on it exactly as on a cot (Animation/AnimationDriver)
		t.deepEq(AnimationDriver.medPose("stretcher", 3), AnimationDriver.medPose("treated", 3))
		t.eq(AnimationDriver.sway("stretcher", 1.7, 1.3), 0)
		local top = HospitalLayout.BED.top
		local mattress, parts = nil :: any, 0
		for _, p in MedicalView.STRETCHER do
			parts += 1
			if p.name == "Mattress" then
				mattress = p
			end
			t.truthy(p.pos[2] - p.size[2] / 2 >= -1e-6, `{p.name}: above the floor`)
			local r, g, b = p.color[1], p.color[2], p.color[3]
			t.truthy(not (r > 150 and g < 90 and b < 90), `{p.name}: no red`)
		end
		t.truthy(mattress ~= nil)
		t.near(mattress.pos[2] + mattress.size[2] / 2, top, 1e-6, "the mattress top is the cot's")
		t.truthy(parts <= 14, `{parts} parts a stretcher (cheap on a phone)`)
		-- the cure's glow fades out and is gone
		t.eq(MedicalView.cureFill(-1), nil)
		t.near(MedicalView.cureFill(0) :: number, MedicalView.CURE.fill, 1e-9)
		t.truthy((MedicalView.cureFill(MedicalView.CURE.secs * 0.9) :: number) > 0.9)
		t.eq(MedicalView.cureFill(MedicalView.CURE.secs), nil)
		local c = MedicalView.CURE.color
		t.truthy(c[1] > 200 and c[2] > 200 and c[3] > 180, "warm white, never green or red")
	end)

	t.test("lights: an emergency vehicle's bar is lit out on a call, dark parked; the ambulance's cues", function()
		t.truthy(TrafficService.beaconsOn({ class = "responder", phase = "out" }))
		t.truthy(TrafficService.beaconsOn({ class = "responder", phase = "hold" }), "on scene")
		t.truthy(TrafficService.beaconsOn({ class = "responder", phase = "back" }), "drives off with its lights")
		t.truthy(not TrafficService.beaconsOn({ class = "responder", phase = "idle" }), "parked in its bay")
		t.truthy(not TrafficService.beaconsOn({ class = "responder", phase = "borrowed" }))
		t.truthy(TrafficService.beaconsOn({ class = "incident", phase = "out" }))
		t.truthy(not TrafficService.beaconsOn({ class = "car", phase = "drive" }), "an ordinary car has none")
		-- the cues, ten looks a second: off a call nothing
		local c = Beacons.newCue()
		for _ = 1, 50 do
			t.eq(#Beacons.cue(c, false, 20, 0.1), 0)
		end
		-- the call: it pulls out of the bay (it stood there a long time: the doors shut), the horn a moment later
		local doors, horns = 0, 0
		local function run(siren: boolean, speed: number, secs: number)
			for _ = 1, math.floor(secs / 0.1 + 0.5) do
				for _, cue in Beacons.cue(c, siren, speed, 0.1) do
					if cue == "doors" then
						doors += 1
					else
						horns += 1
					end
				end
			end
		end
		run(true, 0, 10)
		run(true, 20, 0.1)
		t.eq(doors, 1, "the doors shut as it pulls away")
		t.eq(horns, 0, "the horn waits a moment")
		run(true, 20, 30)
		t.truthy(horns >= 4 and horns <= 5, `{horns} bursts in 30 s on the way`)
		-- a stop line (2 s) is not a stop with the doors open; the scene (40 s) is
		horns = 0
		run(true, 0, 2)
		run(true, 20, 1)
		t.eq(doors, 1, "no doors at a stop line")
		run(true, 0, 40)
		t.eq(horns, 0, "quiet while it stands on scene")
		run(true, 20, 0.1)
		t.eq(doors, 2, "the patient aboard, the doors shut, it drives off")
		-- home: parked, the bar off, silence
		horns = 0
		run(false, 0, 30)
		t.eq(horns, 0)
		-- the bar's halves take turns
		t.truthy(Beacons.lit(0, "A") and not Beacons.lit(0, "B"))
		t.truthy(Beacons.DIM > 0.3 and Beacons.DIM < 1, "a dark bar still shows its colour")
	end)
end
