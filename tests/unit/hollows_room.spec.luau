--!strict
-- Room for the squirrel inside the hollow trees (owner D47: "the squirrel nearly gets stuck inside some of the nests,
-- make the nests unrealistically 15% bigger, once inside ... too hard to turn around maneuaver and see"). Measured
-- on the shell the server builds (Shared/World/HollowLayout's pieces) against the squirrel's collision size
-- (Enclosure.BODY: the capsule of Actors/RigSpec, 1.6 wide, 1.7 high):
--   bigger: every tree's wall stands HollowLayout.C.roomy (1.15) times as far from the axis as the wall the bark alone
--   holds (HollowLayout.barkWall), from its floor to its roof; every chamber is that much taller (C.room); the camera's
--   view slices that much wider, but never past the bark's flats (from outside the bark the eye would see the trunk)
--   passages: every hole the body goes through (the ground hole's door, each hole up a trunk) is at least
--   PASS_WIDE times the body's width across and PASS_HIGH times its height, between whatever stands round it
--   clearance: along every run, the body keeps SIDE_CLEAR from everything of the shell beside it and HEAD_CLEAR from
--   everything over it (its section: as wide as it is from its middle up, rounded under it as the capsule is, and its
--   box's top)
--   turning: at every place the body stops (each chamber but a store on a shaft's climb, where it clings to the wall,
--   the dead ends, every level ledge of a winding climb) a level disc of TURN studs round its middle, from a hair over
--   its feet to its height, is free of the shell (narrower as low as the body is narrower: rounded under its middle)
local Data = require("@shared/Data")
local Enclosure = require("@shared/Routes/Enclosure")
local HollowLayout = require("@shared/World/HollowLayout")

type Piece = HollowLayout.Piece
type Pt = { number }

local BODY = Enclosure.BODY
local PASS_WIDE = 1.5
local PASS_HIGH = 1.4
local SIDE_CLEAR = 0.3
local HEAD_CLEAR = 0.4
local TURN = 1.5 * BODY.width / 2

local function cross(a: Pt, b: Pt): Pt
	return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

local function unit(v: Pt): Pt
	local l = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
	return if l < 1e-9 then { 0, 1, 0 } else { v[1] / l, v[2] / l, v[3] / l }
end

-- points over a piece's whole surface, no further apart than `step` studs (a Block's six faces; a Cylinder's round and
-- its two ends; a Ball's sphere)
local function surface(pc: Piece, step: number): { Pt }
	local xv, yv = pc.xv, pc.yv
	local zv = cross(xv, yv)
	local out: { Pt } = {}
	local function at(a: number, b: number, c: number)
		table.insert(out, {
			pc.p[1] + xv[1] * a + yv[1] * b + zv[1] * c,
			pc.p[2] + xv[2] * a + yv[2] * b + zv[2] * c,
			pc.p[3] + xv[3] * a + yv[3] * b + zv[3] * c,
		})
	end
	local function steps(len: number): { number }
		local n = math.max(1, math.ceil(len / step))
		local s = {}
		for i = 0, n do
			table.insert(s, -len / 2 + len * i / n)
		end
		return s
	end
	local sx, sy, sz = pc.size[1], pc.size[2], pc.size[3]
	if pc.shape == "Ball" then
		local r = math.min(sx, sy, sz) / 2
		local n = math.max(6, math.ceil(math.pi * r / step))
		for i = 0, n do
			local el = -math.pi / 2 + math.pi * i / n
			local m = math.max(1, math.ceil(2 * math.pi * r * math.cos(el) / step))
			for k = 0, m - 1 do
				local az = 2 * math.pi * k / m
				at(r * math.cos(el) * math.cos(az), r * math.sin(el), r * math.cos(el) * math.sin(az))
			end
		end
		return out
	elseif pc.shape == "Cylinder" then
		local r = sy / 2
		local m = math.max(12, math.ceil(2 * math.pi * r / step))
		for _, a in steps(sx) do
			for k = 0, m - 1 do
				local ang = 2 * math.pi * k / m
				at(a, math.cos(ang) * r, math.sin(ang) * r)
			end
		end
		for _, a in { -sx / 2, sx / 2 } do
			for _, rr in steps(r) do
				local q = math.abs(rr)
				local mm = math.max(1, math.ceil(2 * math.pi * q / step))
				for k = 0, mm - 1 do
					local ang = 2 * math.pi * k / mm
					at(a, math.cos(ang) * q, math.sin(ang) * q)
				end
			end
		end
		return out
	end
	for _, b in steps(sy) do
		for _, c in steps(sz) do
			at(-sx / 2, b, c)
			at(sx / 2, b, c)
		end
	end
	for _, a in steps(sx) do
		for _, c in steps(sz) do
			at(a, -sy / 2, c)
			at(a, sy / 2, c)
		end
		for _, b in steps(sy) do
			at(a, b, -sz / 2)
			at(a, b, sz / 2)
		end
	end
	return out
end

-- (every shortfall of a test is gathered and told at once: the numbers of every tree, not only the first)
local function expect(misses: { string }, ok: boolean, msg: string)
	if not ok then
		table.insert(misses, msg)
	end
end

-- where a ray (o + d s, s in [0, len]) first meets a Block piece, or nil
local function hitBlock(pc: Piece, o: Pt, d: Pt, len: number): number?
	local xv, yv = pc.xv, pc.yv
	local zv = cross(xv, yv)
	local lo, hi = 0, len
	for i, ax in { xv, yv, zv } do
		local hh = pc.size[i] / 2
		local e = ax[1] * (pc.p[1] - o[1]) + ax[2] * (pc.p[2] - o[2]) + ax[3] * (pc.p[3] - o[3])
		local f = ax[1] * d[1] + ax[2] * d[2] + ax[3] * d[3]
		if math.abs(f) < 1e-9 then
			if math.abs(e) > hh then
				return nil
			end
		else
			local a, b = (e - hh) / f, (e + hh) / f
			if a > b then
				a, b = b, a
			end
			lo, hi = math.max(lo, a), math.min(hi, b)
			if lo > hi then
				return nil
			end
		end
	end
	return lo
end

return function(t)
	local data = Data.default()
	local reg = data:routes()
	local layout = HollowLayout.default() :: HollowLayout.Layout
	local C = HollowLayout.C
	local byId: { [number]: any } = {}
	for _, r in layout.routes do
		byId[r.id] = r
	end

	-- every piece of a tree's shell the body could meet (not the ovals on the bark, not the branches outside), sampled
	-- once, binned by height
	type Cloud = { bins: { [number]: { Pt } } }
	local clouds: { [string]: Cloud } = {}
	local function cloudOf(h: HollowLayout.Hollow): Cloud
		local c = clouds[h.id]
		if c then
			return c
		end
		local bins: { [number]: { Pt } } = {}
		for _, pc in h.parts do
			if pc.role == "knothole" or pc.role == "perch" or pc.role == "threshold" then
				continue
			end
			for _, q in surface(pc, 0.2) do
				local k = math.floor(q[2])
				bins[k] = bins[k] or {}
				table.insert(bins[k], q)
			end
		end
		c = { bins = bins }
		clouds[h.id] = c
		return c
	end
	local function near(c: Cloud, y0: number, y1: number, fn: (q: Pt) -> ())
		for k = math.floor(y0), math.floor(y1) do
			for _, q in c.bins[k] or {} do
				fn(q)
			end
		end
	end

	t.test("bigger inside: the wall, the chambers' height and the view, by C.roomy over what the bark holds", function()
		t.near(C.roomy, 1.15, 1e-9, "owner D47: 15 % bigger")
		local worst = math.huge
		local misses: { string } = {}
		for _, h in layout.hollows do
			if h.trunk == nil then
				continue
			end
			local tr = HollowLayout.trunk(reg :: any, h.trunk :: number)
			local lo, hi = math.huge, -math.huge
			for _, c in h.cavities do
				lo, hi = math.min(lo, c.bottom), math.max(hi, c.top)
			end
			local n, barkIn = (HollowLayout :: any).barkWall(tr, lo - tr.foot.y)
			-- the staves' inner faces: at each height, the nearest any stave's face comes to the axis
			local staves = {}
			for _, pc in h.parts do
				if pc.role == "liner" then
					table.insert(staves, pc)
				end
			end
			local least = math.huge
			local y = lo + 0.05
			while y <= hi - 0.05 do
				local hh = y - tr.foot.y
				local ax, _, az = tr.axisAt(hh)
				local face = math.huge
				for _, pc in staves do
					local yv = pc.yv
					local s = (y - pc.p[2]) / yv[2]
					if math.abs(s) <= pc.size[2] / 2 then
						local zv = cross(pc.xv, yv)
						-- (the board's middle line at this height, its inner face half its thickness in; level from the
						-- axis, square to the board)
						local qx, qz = pc.p[1] + yv[1] * s - ax, pc.p[3] + yv[3] * s - az
						local level = math.sqrt(zv[1] ^ 2 + zv[3] ^ 2)
						local d = (math.abs(qx * zv[1] + qz * zv[3]) - pc.size[3] / 2) / level
						face = math.min(face, d)
					end
				end
				if face < math.huge then
					least = math.min(least, face / barkIn(hh))
				end
				y += 0.25
			end
			worst = math.min(worst, least)
			print(
				string.format(
					"      %s: the wall %.3f times as far out as the bark holds (%d staves round)",
					h.id,
					least,
					n
				)
			)
			expect(misses, least >= C.roomy - 1e-3, `{h.id}: the wall only {least} times the bark's`)
			-- the chambers: a floor and a roof C.room over it (the cavities are the chambers' and the climbs' spaces)
			for _, c in h.cavities do
				expect(misses, c.top - c.bottom >= C.room - 1e-3, `{h.id}: a cavity {c.top - c.bottom} tall`)
			end
			-- the view: as wide as the wall less the camera's margin (C.roomy times the bark's), unless the bark's flats
			-- stop it first
			for _, v in h.view or {} do
				local y0, y1 = v[4], v[5]
				local want = math.huge
				for k = 0, 4 do
					local hh = y0 + (y1 - y0) * k / 4 - tr.foot.y
					local ax, _, az = tr.axisAt(hh)
					local off = math.sqrt((ax - v[1]) ^ 2 + (az - v[2]) ^ 2)
					local grown = C.roomy * barkIn(hh) - off - C.cameraIn
					local flats = tr.bark(hh) * C.barkFace - C.barkClear - off - C.eyeIn
					want = math.min(want, grown, flats)
				end
				expect(misses, v[3] >= want - 0.02, `{h.id}: a view slice {v[3]} wide where {want} fits`)
			end
		end
		t.near(C.room, 2.8 * C.roomy, 1e-9, "a chamber 15 % taller")
		print(string.format("      the least: %.3f", worst))
		t.eq(#misses, 0, table.concat(misses, "; "))
	end)

	t.test("every hole the body goes through: PASS_WIDE times its width, PASS_HIGH times its height", function()
		local least, lowest = math.huge, math.huge
		local misses: { string } = {}
		for _, h in layout.hollows do
			if h.trunk == nil then
				continue
			end
			local walls: { Piece } = {}
			for _, pc in h.parts do
				if (pc.role == "liner" or pc.role == "rim") and pc.shape == "Block" then
					table.insert(walls, pc)
				end
			end
			local function blocked(o: Pt, d: Pt, len: number): boolean
				for _, pc in walls do
					if hitBlock(pc, o, d, len) then
						return true
					end
				end
				return false
			end
			for _, m in h.mouths do
				-- where the body stands at the hole (its feet) and the level way out through it
				local o: Pt, d: Pt, len: number
				if m.opens == "ground" then
					local r = byId[m.route]
					local a, b = r.points[2], r.points[1]
					local f = unit({ b[1] - a[1], 0, b[3] - a[3] })
					o, d = { a[1] - f[1] * 0.6, a[2], a[3] - f[3] * 0.6 }, f
					len = math.sqrt((b[1] - a[1]) ^ 2 + (b[3] - a[3]) ^ 2) + 0.6
				else
					d = unit({ m.out[1], 0, m.out[3] })
					o = { m.x - d[1] * 1.0, m.y, m.z - d[3] * 1.0 }
					len = (m.depth or 1) + 1.5
				end
				local side = { d[3], 0, -d[1] }
				-- across: the widest clear way at the body's heights, through the middle
				local wide = math.huge
				for _, up in { 0.15, 0.6, 1.1, BODY.height } do
					local half = { 0, 0 }
					for k, sgn in { -1, 1 } do
						local s = 0
						while s < 3 do
							local q = { o[1] + side[1] * s * sgn, o[2] + up, o[3] + side[3] * s * sgn }
							if blocked(q, d, len) then
								break
							end
							s += 0.02
						end
						half[k] = s
					end
					wide = math.min(wide, half[1] + half[2])
				end
				-- up: the clear height over the feet (the opening's sill or the floor under them)
				local high = 0
				while high < 4 and not blocked({ o[1], o[2] + high, o[3] }, d, len) do
					high += 0.02
				end
				local floor = 0
				while floor < 1 and not blocked({ o[1], o[2] - floor, o[3] }, d, len) do
					floor += 0.02
				end
				local tall = high + math.min(floor, 0.2)
				least, lowest = math.min(least, wide), math.min(lowest, tall)
				print(string.format("      %s %s: %.2f across, %.2f high", h.id, m.name, wide, tall))
				expect(misses, wide >= PASS_WIDE * BODY.width - 0.02, `{h.id} {m.name}: {wide} across`)
				expect(misses, tall >= PASS_HIGH * BODY.height - 0.02, `{h.id} {m.name}: {tall} high`)
			end
		end
		print(
			string.format(
				"      the narrowest %.2f (the body %.1f), the lowest %.2f (%.1f)",
				least,
				BODY.width,
				lowest,
				BODY.height
			)
		)
		t.eq(#misses, 0, table.concat(misses, "; "))
	end)

	t.test("along every run the body's box keeps SIDE_CLEAR beside it and HEAD_CLEAR over it", function()
		local sideLeast, headLeast = math.huge, math.huge
		local W, H = BODY.width / 2, BODY.height
		local misses: { string } = {}
		for _, h in layout.hollows do
			if h.trunk == nil then
				continue
			end
			local cloud = cloudOf(h)
			local side, head = math.huge, math.huge
			local sideAt, headAt = "", ""
			for _, rid in h.routes do
				local r = byId[rid]
				local e = r.enclosure
				local pts = r.points
				for i = 2, #pts do
					local a, z = pts[i - 1], pts[i]
					local f = unit({ z[1] - a[1], z[2] - a[2], z[3] - a[3] })
					local seg = math.sqrt((z[1] - a[1]) ^ 2 + (z[2] - a[2]) ^ 2 + (z[3] - a[3]) ^ 2)
					local up = { 0, 1, 0 }
					if e.climb and e.upAt then
						local k = e.upAt[math.min(i, #e.upAt)]
						up = { k[2], k[3], k[4] }
					elseif e.climb and e.up and not (e.up[1] == 0 and e.up[3] == 0) then
						up = e.up
					end
					local dot = up[1] * f[1] + up[2] * f[2] + up[3] * f[3]
					up = unit({ up[1] - f[1] * dot, up[2] - f[2] * dot, up[3] - f[3] * dot })
					local sd = cross(f, up)
					local y0, y1 = math.min(a[2], z[2]) - 3, math.max(a[2], z[2]) + 4
					near(cloud, y0, y1, function(q: Pt)
						local dx, dy, dz = q[1] - a[1], q[2] - a[2], q[3] - a[3]
						local along = dx * f[1] + dy * f[2] + dz * f[3]
						if along < 0 or along > seg then
							return
						end
						local across = math.abs(dx * sd[1] + dy * sd[2] + dz * sd[3])
						local upward = dx * up[1] + dy * up[2] + dz * up[3]
						-- (the body's half width at that height: the capsule's round under its middle)
						local wide = if upward < W then math.sqrt(math.max(0, W * W - (W - upward) ^ 2)) else W
						if upward >= 0.1 and upward <= H and across - wide < side then
							side, sideAt = across - wide, `route {rid} span {i}`
						elseif across <= W and upward > H and upward - H < head then
							head, headAt = upward - H, `route {rid} span {i}`
						end
					end)
				end
			end
			print(
				string.format(
					"      %s: %.2f beside the body (%s), %.2f over it (%s)",
					h.id,
					side,
					sideAt,
					head,
					headAt
				)
			)
			sideLeast, headLeast = math.min(sideLeast, side), math.min(headLeast, head)
			expect(misses, side >= SIDE_CLEAR - 1e-3, `{h.id}: {side} beside the body at {sideAt}`)
			expect(misses, head >= HEAD_CLEAR - 1e-3, `{h.id}: {head} over the body at {headAt}`)
		end
		print(string.format("      the least: %.2f beside, %.2f over", sideLeast, headLeast))
		t.eq(#misses, 0, table.concat(misses, "; "))
	end)

	t.test("room to turn round at every place the body stops: chambers, dead ends, level ledges", function()
		local least = math.huge
		local W = BODY.width / 2
		local misses: { string } = {}
		for _, h in layout.hollows do
			if h.trunk == nil then
				continue
			end
			local cloud = cloudOf(h)
			local stops: { { p: Pt, name: string } } = {}
			for _, c in h.chambers do
				-- (a store on a shaft's climb is where the body clings to the wall: it turns back down it, never round)
				local e = byId[c.route].enclosure
				if not (e.climb and e.upAt) then
					table.insert(stops, { p = { c.x, c.y, c.z }, name = c.id })
				end
			end
			for _, rid in h.routes do
				local r = byId[rid]
				local pts = r.points
				local e = r.enclosure
				if e.climb and e.upAt == nil then
					-- the winding climb's level ledges
					for i = 2, #pts do
						if math.abs(pts[i][2] - pts[i - 1][2]) < 1e-3 then
							table.insert(stops, { p = pts[i], name = `a ledge of route {rid}` })
						end
					end
				elseif not e.climb then
					-- (a shaft's climb clings to its wall: it turns back on it, never round) the far end of a level run:
					-- the floor where the climb starts, a dead end, the hideout
					table.insert(stops, { p = pts[#pts], name = `the end of route {rid}` })
				end
			end
			local room, at = math.huge, ""
			for _, s in stops do
				local p = s.p
				near(cloud, p[2], p[2] + BODY.height, function(q: Pt)
					local dy = q[2] - p[2]
					if dy >= 0.1 and dy <= BODY.height then
						-- (in TURNs of the body's width at that height: it is rounded under its middle)
						local wide = if dy < W then math.sqrt(W * W - (W - dy) ^ 2) else W
						local d = math.sqrt((q[1] - p[1]) ^ 2 + (q[3] - p[3]) ^ 2) * W / wide
						if d < room then
							room, at = d, s.name
						end
					end
				end)
			end
			print(string.format("      %s: %d stops, the tightest %.2f (%s)", h.id, #stops, room, at))
			least = math.min(least, room)
			expect(misses, room >= TURN - 1e-3, `{h.id}: {room} round {at}`)
		end
		print(string.format("      the least: %.2f (the body's half width %.1f)", least, BODY.width / 2))
		t.eq(#misses, 0, table.concat(misses, "; "))
	end)
end
