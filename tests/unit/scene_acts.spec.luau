--!strict
-- Infection/SceneActs and Infection/BystanderHelper (owner D55, 2026-12-18): the poses of the bite scene and the
-- hospital (every act poses joints of the R15 body, mild and slow, mirrored for the left side), the plans (by seed,
-- never two scenes in a row alike), and the bystander who comes over: the nearest eligible one, the scene's steps
-- from the check to the release, one per patient.
local SceneActs = require("@shared/Infection/SceneActs")
local BystanderHelper = require("@shared/Infection/BystanderHelper")
local Lines = require("@shared/Speech/Lines")
local SpeechRules = require("@shared/Speech/SpeechRules")
local Voices = require("@shared/Speech/Voices")

return function(t)
	t.test("every act poses R15 joints, small and slow; the right-handed pose mirrors to the left", function()
		local joints: { [string]: boolean } = {}
		for _, j in SceneActs.JOINTS do
			joints[j] = true
		end
		local count = 0
		for act in SceneActs.ALL do
			count += 1
			local p = SceneActs.pose(act, 1.3)
			t.truthy(p ~= nil, `{act} has a pose`)
			local pose = p :: SceneActs.Pose
			local any = false
			for name, r in pose.joints do
				t.truthy(joints[name], `{act}: {name} is an R15 joint`)
				for _, a in r do
					t.truthy(math.abs(a) <= 2.9, `{act}: {name} turns {a} rad`)
				end
				any = true
			end
			t.truthy(any, `{act} moves something`)
			-- slow: the pose a twentieth of a second later has hardly moved (the shiver's tremble excepted)
			local q = SceneActs.pose(act, 1.35) :: SceneActs.Pose
			for name, r in pose.joints do
				local r2 = q.joints[name]
				for k = 1, 3 do
					local limit = if act == "shiver" then 0.04 else 0.25
					t.truthy(math.abs(r2[k] - r[k]) <= limit, `{act}: {name} jumps {r2[k] - r[k]} rad`)
				end
			end
		end
		t.truthy(count >= 20, `{count} acts`)
		-- the victim's six and the bystander's are all there
		for _, act in { "clutchAnkle", "wobble", "slumpSit", "lieBack", "shiver", "holdHead" } do
			t.truthy(SceneActs.known(act), act)
		end
		for _, act in { "crouchCheck", "phoneCall", "beckon", "pace", "comfort" } do
			t.truthy(SceneActs.known(act), act)
		end
		t.truthy(
			not SceneActs.known("nonsense") and SceneActs.pose("nonsense", 0) == nil and SceneActs.pose(nil, 0) == nil
		)
		-- kneeling acts are down on the heels; lying back lowers the body
		t.truthy((SceneActs.pose("crouchCheck", 0) :: any).kneel and (SceneActs.pose("comfort", 0) :: any).kneel)
		t.truthy((SceneActs.pose("lieBack", 0) :: any).lie > 0)
		-- the left-handed phone call is the right-handed one mirrored
		local right = SceneActs.pose("phoneCall", 2, { side = "right" }) :: SceneActs.Pose
		local left = SceneActs.pose("phoneCall", 2, { side = "left" }) :: SceneActs.Pose
		t.eq(left.joints.LeftElbow[1], right.joints.RightElbow[1])
		t.eq(left.joints.LeftShoulder[3], -right.joints.RightShoulder[3])
		-- the two waves are different
		local over = SceneActs.pose("beckon", 1, { wave = "overhead" }) :: SceneActs.Pose
		local sweep = SceneActs.pose("beckon", 1, { wave = "sweep" }) :: SceneActs.Pose
		t.truthy(over.joints.RightShoulder[3] > 2 and sweep.joints.RightShoulder[3] < 1)
		-- the style goes out as one attribute and comes back
		local plan = SceneActs.plan(42)
		local back = SceneActs.parseStyle(SceneActs.style(plan))
		t.eq(back.side, plan.side)
		t.eq(back.wave, plan.wave)
		t.eq(back.pace, plan.pace)
		t.truthy(math.abs((back.tempo :: number) - plan.tempo) < 0.01)
		t.eq(SceneActs.parseStyle(nil).side, nil)
		t.eq(SceneActs.parseStyle("garbage").side, "right")
	end)

	t.test("plans: by seed, never two scenes in a row alike, and every act gets its turn", function()
		local prev: string? = nil
		local firsts: { [string]: number } = {}
		local used: { [string]: boolean } = {}
		local sigs: { [string]: boolean } = {}
		for seed = 1, 600 do
			local plan = SceneActs.plan(seed * 104729 + 7, prev)
			t.truthy(plan.sig ~= prev, `seed {seed}: the same scene twice running`)
			prev = plan.sig
			sigs[plan.sig] = true
			-- the same seed gives the same plan (every machine poses it alike)
			t.eq(SceneActs.plan(plan.seed).sig, plan.sig)
			firsts[plan.victim[1]] = (firsts[plan.victim[1]] or 0) + 1
			t.truthy(table.find(SceneActs.FIRST, plan.victim[1]) ~= nil)
			for i = 2, #plan.victim do
				t.truthy(plan.victim[i] ~= plan.victim[i - 1], "no act twice running")
			end
			for _, a in plan.victim do
				used[a] = true
			end
			t.eq(#plan.helper, 3)
			t.eq(#plan.nurse, 4)
			t.eq(#plan.doctor, 3)
			-- the victim's acts in turn, each for its own length
			t.eq(SceneActs.victimAt(plan, 0), plan.victim[1])
			t.eq(SceneActs.victimAt(plan, plan.victimSecs[1] + 0.01), plan.victim[2])
		end
		for _, a in SceneActs.VICTIM do
			t.truthy(used[a], `{a} never chosen`)
		end
		for _, a in SceneActs.FIRST do
			t.truthy((firsts[a] or 0) > 100, `{a} first {firsts[a] or 0} times`)
		end
		local n = 0
		for _ in sigs do
			n += 1
		end
		t.truthy(n > 400, `{n} different scenes in 600`)
		-- a seed whose plan is the one before gives another
		local p1 = SceneActs.plan(5)
		local p2 = SceneActs.plan(5, p1.sig)
		t.truthy(p2.sig ~= p1.sig)
	end)

	t.test("the bystander: the nearest eligible one within the radius, nobody when nobody is near", function()
		local scene = { x = 0, z = 0 }
		local cands = {
			{ id = 1, x = 30, z = 0, eligible = true },
			{ id = 2, x = 10, z = 0, eligible = false }, -- (police, a nurse, at home, held by a player...)
			{ id = 3, x = 0, z = 20, eligible = true },
			{ id = 4, x = 200, z = 0, eligible = true }, -- too far
		}
		local order = BystanderHelper.choose(scene, cands, 100)
		t.deepEq(order, { 3, 1 })
		t.deepEq(BystanderHelper.choose(scene, { cands[2], cands[4] }, 100), {})
		-- ties go by id, the same on every run
		t.deepEq(
			BystanderHelper.choose(scene, {
				{ id = 9, x = 5, z = 0, eligible = true },
				{ id = 8, x = 0, z = 5, eligible = true },
			}, 100),
			{ 8, 9 }
		)
	end)

	t.test("the bystander's spots: beside the patient on their own side, the pacing line, stepped back", function()
		local scene = { x = 100, z = 50 }
		local spots = BystanderHelper.spots(scene, { 100, 80 }, function()
			return true
		end) :: BystanderHelper.Spots
		local function d(p: { number }): number
			return math.sqrt((p[1] - 100) ^ 2 + (p[2] - 50) ^ 2)
		end
		t.truthy(math.abs(d(spots.side) - BystanderHelper.SIDE) < 1e-6)
		t.truthy(spots.side[2] > 50, "on the side they came from")
		t.truthy(math.abs(d(spots.back) - BystanderHelper.BACK) < 1e-6)
		t.truthy(d(spots.paceA) > BystanderHelper.PACE_OUT and d(spots.paceB) > BystanderHelper.PACE_OUT)
		t.truthy(math.abs(spots.paceA[1] - spots.paceB[1]) > 5, "the pacing goes somewhere")
		-- a wall on their side: turned round the patient to a free place
		local walled = BystanderHelper.spots(scene, { 100, 80 }, function(_x: number, z: number): boolean
			return z < 50
		end) :: BystanderHelper.Spots
		t.truthy(walled.side[2] < 50)
		t.eq(
			BystanderHelper.spots(scene, { 100, 80 }, function()
				return false
			end),
			nil
		)
	end)

	t.test("the bystander's scene: check, call, wait, wave the ambulance in, step back, let go", function()
		local plan = SceneActs.plan(1)
		local h = BystanderHelper.new(7, 0, plan)
		local function run(now: number, facts: BystanderHelper.Facts): { string }
			local out = {}
			for _, o in BystanderHelper.step(h, now, facts) do
				table.insert(out, o.kind .. ":" .. (o.act or o.spot or o.situation or ""))
			end
			return out
		end
		t.deepEq(run(1, { arrived = false, state = "down" }), {})
		t.eq(h.phase, "come")
		t.deepEq(run(3, { arrived = true, state = "down" }), { "act:crouchCheck", "say:helperCheck" })
		t.deepEq(run(4, { arrived = true, state = "down" }), {})
		t.deepEq(run(3 + BystanderHelper.CHECK_SECS, { arrived = true, state = "scene" }), {
			"act:phoneCall",
			"say:helperCall",
		})
		local loop =
			run(3 + BystanderHelper.CHECK_SECS + BystanderHelper.CALL_SECS, { arrived = true, state = "scene" })
		t.eq(h.phase, "wait")
		t.truthy(string.find(loop[1], "go:", 1, true) ~= nil, `the loop starts: {loop[1]}`)
		-- through the loop: every waiting act comes round
		local seen: { [string]: boolean } = {}
		local now = 3 + BystanderHelper.CHECK_SECS + BystanderHelper.CALL_SECS
		for _ = 1, 60 do
			now += 0.5
			run(now, { arrived = true, state = "enroute", ambulance = "assigned" })
			seen[plan.helper[(h.loop - 1) % 3 + 1]] = true
		end
		t.truthy(seen.comfort and seen.pace and seen.crouchCheck, "comfort, pace and the check in turn")
		-- the ambulance close: the wave
		local wave = run(now + 0.5, { arrived = true, state = "enroute", ambulance = "assigned", near = true })
		t.eq(h.phase, "wave")
		t.truthy(table.find(wave, "say:helperWave") ~= nil)
		-- the crew is out: stepped back, watching
		local back = run(now + 5, { arrived = true, state = "approach", ambulance = "arrived" })
		t.eq(h.phase, "back")
		t.truthy(table.find(back, "go:watch") ~= nil and table.find(back, "say:helperStep") ~= nil)
		t.deepEq(run(now + 9, { arrived = true, state = "loading", ambulance = "arrived" }), {})
		-- wheeled away: let go, once
		t.deepEq(run(now + 12, { arrived = true, state = "retrieve", ambulance = "arrived" }), { "release:" })
		t.eq(h.phase, "done")
		t.deepEq(run(now + 13, { arrived = true, state = "retrieve" }), {})
	end)

	t.test("the bystander lets go when the patient is gone, or never gets there", function()
		local h = BystanderHelper.new(1, 0, SceneActs.plan(2))
		t.deepEq(#BystanderHelper.step(h, 1, { arrived = false, state = "transit" }), 1)
		t.eq(h.phase, "done")
		local slow = BystanderHelper.new(2, 0, SceneActs.plan(3))
		BystanderHelper.step(slow, 10, { arrived = false, state = "down" })
		t.eq(slow.phase, "come")
		local out = BystanderHelper.step(slow, BystanderHelper.COME_MAX + 1, { arrived = false, state = "down" })
		t.eq(out[1].kind, "release")
		local stood = BystanderHelper.new(3, 0, SceneActs.plan(4))
		t.eq(BystanderHelper.step(stood, 1, { arrived = true, state = "symptomatic" })[1].kind, "release")
		local gone = BystanderHelper.new(4, 0, SceneActs.plan(5))
		t.eq(BystanderHelper.step(gone, 1, { arrived = true, state = nil })[1].kind, "release")
	end)

	t.test("the new lines: mild, each situation said, coloured and chanced", function()
		for _, s in { "helperCheck", "helperCall", "helperComfort", "helperWave", "helperStep", "doctor", "recovering" } do
			t.truthy(#Lines.of(s) >= 3, `{s}: {#Lines.of(s)} lines`)
			t.truthy(SpeechRules.CHANCE[s] ~= nil, s)
			t.truthy(Voices.MOOD_OF[s] ~= nil, s)
		end
	end)
end
