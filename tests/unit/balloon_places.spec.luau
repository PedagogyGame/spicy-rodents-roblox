--!strict
-- The balloon's places (Shared/Rides/Balloon.sockets: the art's, data/art/balloon.json, else the greybox's SOCKETS)
-- hold real bodies without clipping (the D48 ride review's V1: the front pair's arms went through each other and
-- the side riders' arms into the front riders' backs). Every townsperson build (Avatar/PeopleAssets: the bodies
-- riders wear) is boxed part by part, standing on each rider place as Client/Rides/BalloonView stands it (its root
-- its standing height over the socket, its front the socket's LookVector), and the pilot's figure on its place
-- (Rides/BalloonPeople, arm down and up): no two boxes of different people overlap, and every rider's boxes stay
-- inside the basket's wicker (tools/blender/balloon/balloon.py: outer half size 3.2 at the top, wall 0.22). The art's
-- sockets and the greybox's are the same.
local Balloon = require("@shared/Rides/Balloon")
local BalloonPeople = require("@shared/Rides/BalloonPeople")
local PeopleAssets = require("@shared/Avatar/PeopleAssets")

local INNER = 3.2 - 0.22 -- the wicker's inner half size (balloon frame)
local TOUCH = 0.01 -- studs two boxes may share (a graze is not a clip)

type Box = { lo: { number }, hi: { number }, who: string }

-- a box (centre c, size s, in a frame turned by yaw about Y; yaw a multiple of pi/2 keeps it axis-aligned) moved to p
local function box(who: string, px: number, py: number, pz: number, yaw: number, c: { number }, s: { number }): Box
	local cs, sn = math.cos(yaw), math.sin(yaw)
	-- CFrame.Angles(0, yaw, 0) * (x, z) = (x cos + z sin, -x sin + z cos)
	local x = px + c[1] * cs + c[3] * sn
	local z = pz - c[1] * sn + c[3] * cs
	local hx = math.abs(cs) * s[1] / 2 + math.abs(sn) * s[3] / 2
	local hz = math.abs(sn) * s[1] / 2 + math.abs(cs) * s[3] / 2
	local y = py + c[2]
	return { lo = { x - hx, y - s[2] / 2, z - hz }, hi = { x + hx, y + s[2] / 2, z + hz }, who = who }
end

local function overlap(a: Box, b: Box): number
	local least = math.huge
	for k = 1, 3 do
		least = math.min(least, math.min(a.hi[k], b.hi[k]) - math.max(a.lo[k], b.lo[k]))
	end
	return least
end

-- the boxes of a townsperson of `build` standing on rider place k
local function rider(build: string, k: number, sock: { number }): { Box }
	local parts = PeopleAssets.BUILDS[build].parts
	-- (the root's centre: the feet are its standing height under it, the lowest box's bottom)
	local lowest = math.huge
	for _, p in parts do
		lowest = math.min(lowest, p.center[2] - p.size[2] / 2)
	end
	local out = {}
	for name, p in parts do
		table.insert(out, box(`rider {k} {name}`, sock[1], sock[2] - lowest, sock[3], sock[4], p.center, p.size))
	end
	return out
end

-- the pilot's figure (its face +Z: CFrame.Angles(0, yaw + pi, 0)), the burner arm down or up
local function pilot(sock: { number }, up: boolean): { Box }
	local out = {}
	local grip = BalloonPeople.gripFor(sock)
	for _, p in BalloonPeople.figure("pilot", 1) do
		local q = if up then BalloonPeople.armUp(p, grip) else p
		-- (a part turned by CFrame.Angles(pitch, 0, roll) = Rx * Rz: the box round it)
		local pt, r = q.pitch or 0, q.roll or 0
		local cp, sp, cr, sr = math.cos(pt), math.sin(pt), math.cos(r), math.sin(r)
		local R = { { cr, -sr, 0 }, { cp * sr, cp * cr, -sp }, { sp * sr, sp * cr, cp } }
		local long = q.size[2] > 2 * math.max(q.size[1], q.size[3])
		if long and (pt ~= 0 or r ~= 0) then
			-- (a long slanted part, the raised arm: boxes round slices of it along its length)
			local n = 10
			local h = q.size[2] / n
			for i = 1, n do
				local along = (i - 0.5) * h - q.size[2] / 2
				local c = { q.at[1] + R[1][2] * along, q.at[2] + R[2][2] * along, q.at[3] + R[3][2] * along }
				local sl = {}
				for a = 1, 3 do
					sl[a] = math.abs(R[a][1]) * q.size[1] + math.abs(R[a][2]) * h + math.abs(R[a][3]) * q.size[3]
				end
				table.insert(out, box(`pilot {q.name}`, sock[1], sock[2], sock[3], sock[4] + math.pi, c, sl))
			end
			continue
		end
		local s = {}
		for i = 1, 3 do
			s[i] = math.abs(R[i][1]) * q.size[1] + math.abs(R[i][2]) * q.size[2] + math.abs(R[i][3]) * q.size[3]
		end
		table.insert(out, box(`pilot {q.name}`, sock[1], sock[2], sock[3], sock[4] + math.pi, q.at, s))
	end
	return out
end

return function(t)
	t.test("the art's places are the greybox's", function()
		local art, grey = Balloon.sockets(), Balloon.SOCKETS
		for k = 1, Balloon.SEATS do
			for i = 1, 4 do
				t.near(art.riders[k][i], grey.riders[k][i], 1e-9)
			end
		end
		for i = 1, 4 do
			t.near(art.pilot[i], grey.pilot[i], 1e-9)
		end
	end)

	t.test("no two people in the basket overlap, whatever bodies the riders wear", function()
		local s = Balloon.sockets()
		for build in PeopleAssets.BUILDS do
			for _, up in { false, true } do
				local people: { { Box } } = { pilot(s.pilot, up) }
				for k = 1, Balloon.SEATS do
					table.insert(people, rider(build, k, s.riders[k]))
				end
				local clips: { string } = {}
				for i = 1, #people do
					for j = i + 1, #people do
						for _, a in people[i] do
							for _, b in people[j] do
								local o = overlap(a, b)
								if o > TOUCH then
									table.insert(clips, `{a.who} and {b.who} by {math.floor(o * 100) / 100}`)
								end
							end
						end
					end
				end
				t.eq(table.concat(clips, "; "), "", `{build}, the pilot's arm {if up then "up" else "down"}`)
			end
		end
	end)

	t.test("every rider stands inside the wicker", function()
		local s = Balloon.sockets()
		for build in PeopleAssets.BUILDS do
			for k = 1, Balloon.SEATS do
				for _, b in rider(build, k, s.riders[k]) do
					t.truthy(b.lo[1] >= -INNER and b.hi[1] <= INNER, `{build}: {b.who} through a side wall`)
					t.truthy(b.lo[3] >= -INNER and b.hi[3] <= INNER, `{build}: {b.who} through the front or back`)
				end
			end
		end
	end)
end
