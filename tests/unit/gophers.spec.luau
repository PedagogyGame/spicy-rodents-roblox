--!strict
-- The burrow gophers (BRIEF_ADDENDUM D53: "i want a gopher or groundhog in the game, npc"; "make the gophers always
-- scatter, always just faster than the squirrel. but squirrels can traverse them"): Shared/Wildlife/GopherRules, the
-- server's brains (Server/Wildlife/GopherService, ticked here by hand with no engine) and the client's drawing
-- (Client/World/GopherView's place() and sample(), pure).
--   the speed: a fleeing gopher runs 8-12% faster than the fastest a squirrel runs, on the grass or in a burrow,
--   unboosted and on the chili's rush; walking out and home it is slower than a walking squirrel
--   the scatter: a squirrel or a person coming within the radius of a gopher that is out sends it in at once, at that
--   speed, by a mouth of its own network; chased the whole way by a squirrel running straight at it, at the squirrel's
--   top speed (straight at it on the grass, then in by the same door and along the same way), the squirrel never gets
--   within reach of it, and it reaches its nest; a squirrel that follows it in and comes near the nest sends it out
--   at once by the way farthest from the squirrel (past it, where the squirrel stands on the only way: the bore is 4.6
--   wide, the squirrel 1.6, and a gopher has no body to stop)
--   the day: by day most gophers are out at their mouths, at night most are home (the clock hour); every gopher has a
--   home network and goes nowhere else; two to four a network
--   the drawing: the client puts the gopher where the server says it is (the same leg, the same point at the same
--   time); every clip samples to bone transforms (the owner's four actions)
local BurrowLayout = require("@shared/World/BurrowLayout")
local GopherClips = require("@shared/Wildlife/GopherClips")
local GopherRules = require("@shared/Wildlife/GopherRules")
local Motion = require("@shared/Routes/Motion")
local SquirrelMotor = require("@shared/Movement/SquirrelMotor")
local GopherService = require("@server/Wildlife/GopherService")
local GopherView = require("@client/World/GopherView")

local REACH = 2.0 -- studs: a squirrel this near a gopher has caught it

return function(t)
	local layout = BurrowLayout.default() :: BurrowLayout.Layout
	local L = GopherRules.LEG
	local C = GopherRules.C

	t.test(
		"the speed: 8-12% faster than the fastest squirrel, on the grass and in every burrow, rushed or not",
		function()
			for _, boosted in { false, true } do
				local top = SquirrelMotor.runCap(boosted)
				for _, r in layout.routes do
					top = math.max(top, Motion.routeSpeed(r :: any, true, false, boosted))
				end
				t.eq(GopherRules.squirrelTop(boosted), top, "squirrelTop is the fastest a squirrel runs")
				local flee = GopherRules.fleeSpeed(boosted)
				t.truthy(flee > top, `faster than {top}`)
				t.truthy(flee >= top * 1.08 and flee <= top * 1.12, `just faster: {flee} against {top}`)
				print(`      {if boosted then "rushed" else "plain"}: squirrel {top} st/s, gopher {flee} st/s`)
			end
			t.truthy(GopherRules.walkSpeed() < SquirrelMotor.params.walk, "unhurried, it walks slower than a squirrel")
		end
	)

	-- a service with one gopher of `net` put out at mouth `m`'s spot `spot`
	local function outAt(
		net: string,
		m: BurrowLayout.Mouth,
		spot: number
	): (GopherService.Service, GopherService.Gopher)
		local svc = GopherService.new({ layout = layout })
		local g: GopherService.Gopher? = nil
		for _, x in svc:gophers() do
			if x.net == net and g == nil then
				g = x
			end
		end
		local gg = g :: GopherService.Gopher
		gg.leg, gg.mouth, gg.spot, gg.t0, gg.speed = L.stay, m.id, spot, 0, 0
		gg.points, gg.length, gg.actUntil = {}, 0, math.huge
		return svc, gg
	end

	t.test("the scatter: always, at once, in by its own network, never caught by a squirrel chasing it", function()
		local worst = math.huge
		local runs = 0
		for _, m in layout.mouths do
			for spot = 1, #m.spots do
				for k = 0, 7 do
					local svc, g = outAt(m.net, m, spot)
					local gx, gy, gz = svc:positionOf(g, 0)
					-- the squirrel comes at it from a side (every eighth of a turn), first seen just inside the radius
					local a = k * math.pi / 4
					local sx, sz = gx + math.cos(a) * (C.scatterRadius - 1), gz + math.sin(a) * (C.scatterRadius - 1)
					local sy = gy
					local now = 10
					svc:tick(now, 1, 12, { { x = sx, y = sy, z = sz } })
					t.eq(g.leg, L.back, `{m.id} spot {spot} from {k}: runs in at once`)
					t.eq(g.speed, GopherRules.fleeSpeed(false), "at its flee speed")
					t.eq((layout.mouth(g.mouth) :: BurrowLayout.Mouth).net, m.net, "by a mouth of its own network")
					-- the chase: on the grass the squirrel runs straight at it; once the gopher is in, the squirrel runs to
					-- the door it went in by and on along the same way in (the burrow's run), at its top speed; they are
					-- measured apart while both are on the grass or both in the burrow
					local top = GopherRules.squirrelTop(false)
					local dt = 1 / 30
					local nextTick = now + C.tick
					local closest = math.huge
					local home = false
					local door = (layout.mouth(g.mouth) :: BurrowLayout.Mouth).door
					local doorAt: number? = nil -- the door's distance along the gopher's leg
					local acc = 0
					for i = 2, #g.points do
						local a, b = g.points[i - 1], g.points[i]
						if doorAt == nil and a[1] == door[1] and a[2] == door[2] and a[3] == door[3] then
							doorAt = acc
						end
						acc += math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2)
					end
					local along: number? = nil -- the squirrel's distance along the same way once it is at the door
					for _ = 1, 30 * 30 do
						now += dt
						local x, y, z = svc:positionOf(g, now)
						if along then
							along = (along :: number) + top * dt
							sx, sy, sz = GopherRules.pointAt(g.points, along :: number)
						else
							local inside = layout.contains(x, y + 0.5, z) ~= nil
							local tx, ty, tz = x, y, z
							if inside then
								tx, ty, tz = door[1], door[2], door[3]
							end
							local dx, dy, dz = tx - sx, ty - sy, tz - sz
							local d = math.sqrt(dx * dx + dy * dy + dz * dz)
							local step = top * dt
							if inside and d <= step and doorAt then
								along = (doorAt :: number) + (step - d)
								sx, sy, sz = GopherRules.pointAt(g.points, along :: number)
							elseif d > 1e-6 then
								step = math.min(step, d)
								sx, sy, sz = sx + dx / d * step, sy + dy / d * step, sz + dz / d * step
							end
						end
						-- (one in the burrow and the other on the grass have the earth between them: no reach)
						local gIn = layout.contains(x, y + 0.5, z) ~= nil
						if gIn == (along ~= nil) then
							closest = math.min(closest, math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2 + (z - sz) ^ 2))
						end
						if now >= nextTick then
							nextTick += C.tick
							svc:tick(now, 1, 12, { { x = sx, y = sy, z = sz } })
						end
						if g.leg == L.home then
							home = true
							break
						end
					end
					runs += 1
					worst = math.min(worst, closest)
					t.truthy(closest > REACH, `{m.id} spot {spot} from {k}: never caught ({closest})`)
					t.truthy(home or g.leg == L.out, `{m.id} spot {spot} from {k}: home (or out of the far way)`)
				end
			end
		end
		print(`      {runs} chases: the nearest any squirrel came, {math.floor(worst * 100) / 100} studs`)
	end)

	t.test("a squirrel that follows it in, near the nest, sends it out (by the way farthest from it)", function()
		for _, n in layout.networks do
			local svc = GopherService.new({ layout = layout })
			local g: GopherService.Gopher? = nil
			for _, x in svc:gophers() do
				if x.net == n.id and g == nil then
					g = x
				end
			end
			local gg = g :: GopherService.Gopher
			for _, m in layout.mouthsOf(n.id) do
				gg.leg = L.home
				-- the squirrel a few studs in from the nest along the way from this mouth
				local path = layout.pathIn(m.id)
				local q = path[math.max(1, #path - 4)]
				svc:tick(5, 1, 12, { { x = q[1], y = q[2] + 0.5, z = q[3] } })
				t.eq(gg.leg, L.out, `{n.id}: out when followed in from {m.id}`)
				t.eq(gg.speed, GopherRules.fleeSpeed(false), "at its flee speed")
				t.eq((layout.mouth(gg.mouth) :: BurrowLayout.Mouth).net, n.id)
			end
		end
	end)

	t.test("the day: most out by day, most home at night (the clock hour), each in its own network", function()
		local svc = GopherService.new({ layout = layout })
		local total = #svc:gophers()
		t.truthy(total >= 2 * #layout.networks and total <= 4 * #layout.networks)
		local dayOut, dayAll, nightOut, nightAll = 0, 0, 0, 0
		for day = 1, 60 do
			for hour = 0, 23 do
				for _, g in svc:gophers() do
					local out = GopherRules.out(g.seed, hour + 0.5, day)
					if GopherRules.isDay(hour + 0.5) then
						dayAll += 1
						dayOut += if out then 1 else 0
					else
						nightAll += 1
						nightOut += if out then 1 else 0
					end
				end
			end
		end
		local dayShare, nightShare = dayOut / dayAll, nightOut / nightAll
		print(`      out by day {math.floor(dayShare * 100)}%, at night {math.floor(nightShare * 100)}%`)
		t.truthy(math.abs(dayShare - C.outByDay) < 0.06, "by day about C.outByDay")
		t.truthy(math.abs(nightShare - C.outByNight) < 0.05, "at night about C.outByNight")
		-- the service over a whole day and night with nobody about: where they are, hour by hour
		local homeNight, samplesNight, outDay, samplesDay = 0, 0, 0, 0
		local now = 0
		for hourTenth = 0, 24 * 10 * 3 - 1 do
			local hour = (hourTenth / 10) % 24
			local day = 1 + hourTenth // 240
			-- (a game hour is two real minutes here: the tick every C.tick)
			for _ = 1, 40 do
				now += C.tick
				svc:tick(now, day, hour, {})
			end
			for _, g in svc:gophers() do
				local inside = g.leg == L.home or g.leg == L.back
				if not GopherRules.isDay(hour) and hour > 0.5 and hour < 5 then
					samplesNight += 1
					homeNight += if inside then 1 else 0
				elseif hour > 9 and hour < 17 then
					samplesDay += 1
					outDay += if g.leg == L.stay or g.leg == L.hop or g.leg == L.out then 1 else 0
				end
				t.truthy((layout.mouth(g.mouth) :: BurrowLayout.Mouth).net == g.net, "its own network's mouths only")
			end
		end
		print(
			`      the service: home in the small hours {math.floor(homeNight / samplesNight * 100)}%, out at midday {math.floor(
				outDay / samplesDay * 100
			)}%`
		)
		t.truthy(homeNight / samplesNight >= 0.8, "mostly home at night")
		t.truthy(outDay / samplesDay >= 0.6, "mostly out by day")
	end)

	t.test("the drawing: the client's gopher is where the server's is; every clip samples", function()
		local svc = GopherService.new({ layout = layout })
		local now = 0
		for step = 1, 400 do
			now += C.tick
			-- someone walks by now and then
			local threats = {}
			if step % 50 > 40 then
				local m = layout.mouths[1 + step % #layout.mouths]
				table.insert(threats, { x = m.door[1] + 6, y = m.door[2], z = m.door[3] })
			end
			svc:tick(now, 1, 11, threats)
			for _, g in svc:gophers() do
				local at = now + 0.13
				local x, y, z = svc:positionOf(g, at)
				local st = {
					net = g.net,
					index = g.index,
					seed = g.seed,
					leg = g.leg,
					mouth = g.mouth,
					spot = g.spot,
					from = g.from,
					t0 = g.t0,
					speed = g.speed,
					act = g.act,
				}
				local p = GopherView.place(layout, st, at) :: GopherView.Pose
				t.truthy(p ~= nil)
				local still = g.leg == L.out or g.leg == L.back or g.leg == L.hop
				if not still or (at - g.t0) * g.speed < g.length then
					t.near(p.x, x, 1e-6, `{g.key} {g.leg}`)
					t.near(p.y, y, 1e-6)
					t.near(p.z, z, 1e-6)
				end
			end
		end
		for name, clip in GopherClips.CLIPS do
			for _, tt in { 0, clip.length * 0.37, clip.length * 1.5 } do
				local frames = GopherView.sample(clip, tt)
				local n = 0
				for bone in frames do
					n += 1
					t.truthy(table.find(GopherClips.BONES, bone) ~= nil, `{name}: {bone} is a bone of the rig`)
				end
				t.truthy(n > 0, `{name} moves some bones`)
			end
			local cn, rate = GopherView.clipFor({
				x = 0,
				y = 0,
				z = 0,
				hx = 0,
				hz = 1,
				moving = name == "Run",
				leg = L.stay,
				act = name,
				speed = GopherRules.fleeSpeed(false),
			})
			t.eq(cn, name)
			t.truthy(rate > 0)
		end
		for _, a in GopherRules.ACTS do
			t.truthy(GopherClips.CLIPS[a] ~= nil, `the act {a} has the owner's clip`)
		end
		t.truthy(GopherClips.CLIPS.Run ~= nil)
	end)
end
