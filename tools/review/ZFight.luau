--!strict
-- tools/review/ZFight: the flicker scan over BAKED parts in world space (owner D52: "There's some flicker on that
-- building when you're walking over the bridge"). WorldGen/Coplanar proves each build plan clean on its own, at
-- 0.02 st; this looks across models, folders and bakes (a building against the plate, the road or the next lot it
-- stands on; an expansion bake against the town) and at NEAR-coplanar faces, which a depth buffer cannot tell
-- apart from far away.
--
-- Faces: every drawn face of a Block (6 rectangles), a Wedge (bottom and back rectangles, the slope, two side
-- triangles) and a Cylinder's two ends (octagons), as convex polygons in world space. MeshParts, balls and
-- corner wedges are left out (their faces are not boxes). A pair fights when the two faces look the same way
-- (normals within 0.5 degrees), lie within `tol` of one plane and their polygons overlap by more than `minArea`.
-- A pair is left out when
--   * both parts look the same (colour, material, transparency): the same pixels win either way, or
--   * a third drawn Block covers the overlap from outside (the point just in front of it is inside that block).
-- Each pair carries `sep` (studs between the planes) and `from`: the camera distance beyond which a 24-bit depth
-- buffer with Roblox's 0.1 st near plane can no longer order the two (resolution z^2 / (near * 2^24)); 0 means
-- they flicker at any distance. Many devices have better depth, phones often not: treat `from` as the worst case.
-- Interface: faces(parts) -> { Face }; scan(parts, opts) -> { Pair }; depthFrom(sep) -> number. Pure (takes the
-- Lune roblox parts it is given).

local ZFight = {}

ZFight.NEAR = 0.1 -- studs: Roblox camera near plane
ZFight.DEPTH_STEPS = 2 ^ 24

export type Face = {
	part: any,
	n: { number }, -- unit normal
	d: number, -- plane offset n . p
	poly: { { number } }, -- world points, convex, counter-clockwise seen from the front
	lo: { number },
	hi: { number },
	look: string,
}

export type Pair = {
	a: any,
	b: any,
	sep: number,
	area: number,
	at: { number },
	n: { number },
	from: number,
	looks: { string },
}

local function dot(a: { number }, b: { number }): number
	return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end
local function sub(a: { number }, b: { number }): { number }
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end
local function cross(a: { number }, b: { number }): { number }
	return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end
local function norm(a: { number }): { number }
	local l = math.sqrt(dot(a, a))
	return { a[1] / l, a[2] / l, a[3] / l }
end

-- Camera distance beyond which two faces `sep` apart share a depth value (24-bit, near 0.1).
function ZFight.depthFrom(sep: number): number
	if sep <= 1e-4 then
		return 0
	end
	return math.sqrt(sep * ZFight.NEAR * ZFight.DEPTH_STEPS)
end

local function lookOf(p: any): string
	local c = p.Color
	return string.format(
		"%d,%d,%d/%s/%.2f",
		math.floor(c.R * 255 + 0.5),
		math.floor(c.G * 255 + 0.5),
		math.floor(c.B * 255 + 0.5),
		p.Material.Name,
		p.Transparency
	)
end

local function shapeOf(p: any): string?
	local cls = p.ClassName
	if cls == "Part" then
		return p.Shape.Name
	elseif cls == "WedgePart" then
		return "Wedge"
	elseif cls == "CornerWedgePart" then
		return "CornerWedge"
	end
	return nil
end

-- Local polygons (unit-half box: coordinates in -1..1 scaled by size/2) per shape.
local BLOCK = {
	{ { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 } },
	{ { -1, -1, 1 }, { -1, 1, 1 }, { -1, 1, -1 }, { -1, -1, -1 } },
	{ { -1, 1, -1 }, { -1, 1, 1 }, { 1, 1, 1 }, { 1, 1, -1 } },
	{ { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 } },
	{ { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 } },
	{ { -1, -1, -1 }, { -1, 1, -1 }, { 1, 1, -1 }, { 1, -1, -1 } },
}
-- WedgePart: full bottom, full back (+Z), slope from the bottom front edge (-Z) to the top back edge.
local WEDGE = {
	{ { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 } },
	{ { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 } },
	{ { -1, -1, -1 }, { -1, 1, 1 }, { 1, 1, 1 }, { 1, -1, -1 } },
	{ { 1, -1, -1 }, { 1, 1, 1 }, { 1, -1, 1 } },
	{ { -1, -1, -1 }, { -1, -1, 1 }, { -1, 1, 1 } },
}
local CYL_ENDS: { { { number } } } = {}
do
	for _, sx in { 1, -1 } do
		local poly = {}
		for k = 0, 7 do
			local a = (k + 0.5) * math.pi / 4 * sx
			table.insert(poly, { sx, math.cos(a), math.sin(a) })
		end
		table.insert(CYL_ENDS, poly)
	end
end

-- The drawn faces of one part (empty for shapes the scan does not model).
local function partFaces(p: any, out: { Face })
	local shape = shapeOf(p)
	local polys = if shape == "Block" then BLOCK elseif shape == "Wedge" then WEDGE else nil
	local size = p.Size
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	if shape == "Cylinder" then
		local r = math.min(hy, hz)
		hy, hz = r, r
		polys = CYL_ENDS
	end
	if not polys then
		return
	end
	local cf = p.CFrame
	local pos = cf.Position
	local X, Y, Z = cf.XVector, cf.YVector, cf.ZVector
	local look = lookOf(p)
	for _, lp in polys do
		local poly = {}
		local lo = { math.huge, math.huge, math.huge }
		local hi = { -math.huge, -math.huge, -math.huge }
		for _, q in lp do
			local a, b, c = q[1] * hx, q[2] * hy, q[3] * hz
			local w = {
				pos.X + X.X * a + Y.X * b + Z.X * c,
				pos.Y + X.Y * a + Y.Y * b + Z.Y * c,
				pos.Z + X.Z * a + Y.Z * b + Z.Z * c,
			}
			table.insert(poly, w)
			for k = 1, 3 do
				lo[k] = math.min(lo[k], w[k])
				hi[k] = math.max(hi[k], w[k])
			end
		end
		local nrm = cross(sub(poly[2], poly[1]), sub(poly[3], poly[1]))
		if dot(nrm, nrm) > 1e-12 then
			-- polygons above are wound clockwise seen from outside in Roblox's right-handed frame: flip to outward
			local n = norm(nrm)
			local centre = { 0, 0, 0 }
			for _, w in poly do
				centre[1] += w[1] / #poly
				centre[2] += w[2] / #poly
				centre[3] += w[3] / #poly
			end
			if dot(n, sub(centre, { pos.X, pos.Y, pos.Z })) < 0 then
				n = { -n[1], -n[2], -n[3] }
			end
			table.insert(out, { part = p, n = n, d = dot(n, poly[1]), poly = poly, lo = lo, hi = hi, look = look })
		end
	end
end

function ZFight.faces(parts: { any }): { Face }
	local out: { Face } = {}
	for _, p in parts do
		if p.Transparency < 0.95 then
			partFaces(p, out)
		end
	end
	return out
end

-- Sutherland-Hodgman: clip convex polygon `subject` (2D) by convex `clip` (2D, counter-clockwise).
local function clip2(subject: { { number } }, clip: { { number } }): { { number } }
	local out = subject
	for i = 1, #clip do
		local a, b = clip[i], clip[i % #clip + 1]
		local input = out
		out = {}
		if #input == 0 then
			break
		end
		local function inside(p: { number }): boolean
			return (b[1] - a[1]) * (p[2] - a[2]) - (b[2] - a[2]) * (p[1] - a[1]) >= -1e-9
		end
		local function hit(p: { number }, q: { number }): { number }
			local x1, y1, x2, y2 = p[1], p[2], q[1], q[2]
			local x3, y3, x4, y4 = a[1], a[2], b[1], b[2]
			local den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
			if math.abs(den) < 1e-12 then
				return q
			end
			local t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / den
			return { x1 + t * (x2 - x1), y1 + t * (y2 - y1) }
		end
		local s = input[#input]
		for _, e in input do
			if inside(e) then
				if not inside(s) then
					table.insert(out, hit(s, e))
				end
				table.insert(out, e)
			elseif inside(s) then
				table.insert(out, hit(s, e))
			end
			s = e
		end
	end
	return out
end

local function area2(poly: { { number } }): (number, number, number)
	local a, cx, cy = 0, 0, 0
	for i = 1, #poly do
		local p, q = poly[i], poly[i % #poly + 1]
		local c = p[1] * q[2] - q[1] * p[2]
		a += c
		cx += (p[1] + q[1]) * c
		cy += (p[2] + q[2]) * c
	end
	if math.abs(a) < 1e-12 then
		return 0, 0, 0
	end
	return a / 2, cx / (3 * a), cy / (3 * a)
end

local function to2(poly: { { number } }, o: { number }, u: { number }, v: { number }): { { number } }
	local out = {}
	for _, w in poly do
		local r = sub(w, o)
		table.insert(out, { dot(r, u), dot(r, v) })
	end
	-- counter-clockwise
	local a = area2(out)
	if a < 0 then
		local rev = {}
		for i = #out, 1, -1 do
			table.insert(rev, out[i])
		end
		return rev
	end
	return out
end

-- Point inside a Block part (its oriented box), grown by `pad`.
local function insideBlock(p: any, w: { number }, pad: number): boolean
	local cf = p.CFrame
	local pos = cf.Position
	local r = { w[1] - pos.X, w[2] - pos.Y, w[3] - pos.Z }
	local s = p.Size
	local X, Y, Z = cf.XVector, cf.YVector, cf.ZVector
	return math.abs(r[1] * X.X + r[2] * X.Y + r[3] * X.Z) <= s.X / 2 + pad
		and math.abs(r[1] * Y.X + r[2] * Y.Y + r[3] * Y.Z) <= s.Y / 2 + pad
		and math.abs(r[1] * Z.X + r[2] * Z.Y + r[3] * Z.Z) <= s.Z / 2 + pad
end

export type Opts = {
	tol: number?, -- studs between the planes (default 0.06)
	minArea: number?, -- square studs of shared face (default 0.25)
	keep: ((Face, Face) -> boolean)?, -- extra filter on candidate pairs
	bottoms: boolean?, -- also faces that look down (default false: undersides resting on the ground or a body)
}

local CELL = 48

-- Every fighting pair among `parts` (Lune roblox BaseParts).
function ZFight.scan(parts: { any }, opts: Opts?): ({ Pair }, { faces: number, sameLook: number, hidden: number })
	local o: Opts = opts or {}
	local tol = o.tol or 0.06
	local minArea = o.minArea or 0.25
	local faces = ZFight.faces(parts)
	-- solid blocks for the covered-from-outside test, hashed by cell
	local solids: { [string]: { any } } = {}
	for _, p in parts do
		if p.Transparency < 0.05 and shapeOf(p) == "Block" then
			local cf, s = p.CFrame, p.Size
			local X, Y, Z = cf.XVector, cf.YVector, cf.ZVector
			local h = {
				(math.abs(X.X) * s.X + math.abs(Y.X) * s.Y + math.abs(Z.X) * s.Z) / 2,
				(math.abs(X.Y) * s.X + math.abs(Y.Y) * s.Y + math.abs(Z.Y) * s.Z) / 2,
				(math.abs(X.Z) * s.X + math.abs(Y.Z) * s.Y + math.abs(Z.Z) * s.Z) / 2,
			}
			local c = cf.Position
			for i = math.floor((c.X - h[1]) / CELL), math.floor((c.X + h[1]) / CELL) do
				for j = math.floor((c.Y - h[2]) / CELL), math.floor((c.Y + h[2]) / CELL) do
					for k = math.floor((c.Z - h[3]) / CELL), math.floor((c.Z + h[3]) / CELL) do
						local key = `{i},{j},{k}`
						local l = solids[key]
						if not l then
							l = {}
							solids[key] = l
						end
						table.insert(l, p)
					end
				end
			end
		end
	end
	local function covered(w: { number }, a: any, b: any): boolean
		local l = solids[`{math.floor(w[1] / CELL)},{math.floor(w[2] / CELL)},{math.floor(w[3] / CELL)}`]
		if l then
			for _, p in l do
				if p ~= a and p ~= b and insideBlock(p, w, 0) then
					return true
				end
			end
		end
		return false
	end
	-- buckets: normal direction (to 0.5 degree), plane bin, cell
	local BIN = math.max(tol * 2, 0.25)
	local buckets: { [string]: { number } } = {}
	local keysOf: { { string } } = {}
	for i, f in faces do
		local nk = `{math.round(f.n[1] * 100)},{math.round(f.n[2] * 100)},{math.round(f.n[3] * 100)}`
		local bin = math.floor(f.d / BIN)
		local mine = {}
		for i0 = math.floor(f.lo[1] / CELL), math.floor(f.hi[1] / CELL) do
			for j0 = math.floor(f.lo[2] / CELL), math.floor(f.hi[2] / CELL) do
				for k0 = math.floor(f.lo[3] / CELL), math.floor(f.hi[3] / CELL) do
					local key = `{nk}|{bin}|{i0},{j0},{k0}`
					local l = buckets[key]
					if not l then
						l = {}
						buckets[key] = l
					end
					table.insert(l, i)
					table.insert(mine, `{nk}|{bin + 1}|{i0},{j0},{k0}`)
					table.insert(mine, key)
				end
			end
		end
		keysOf[i] = mine
	end
	local seen: { [number]: boolean } = {}
	local out: { Pair } = {}
	local stats = { faces = #faces, sameLook = 0, hidden = 0 }
	local nF = #faces
	for i, A in faces do
		for _, key in keysOf[i] do
			local l = buckets[key]
			if l then
				for _, j in l do
					if j ~= i and A.part ~= faces[j].part then
						local lo, hi = math.min(i, j), math.max(i, j)
						local id = lo * (nF + 1) + hi
						if not seen[id] then
							seen[id] = true
							local B = faces[j]
							local sep = math.abs(B.d - A.d)
							if
								sep < tol
								and dot(A.n, B.n) > 0.99996
								and (o.bottoms or A.n[2] > -0.7)
								and A.lo[1] <= B.hi[1] + tol
								and B.lo[1] <= A.hi[1] + tol
								and A.lo[2] <= B.hi[2] + tol
								and B.lo[2] <= A.hi[2] + tol
								and A.lo[3] <= B.hi[3] + tol
								and B.lo[3] <= A.hi[3] + tol
								and (o.keep == nil or o.keep(A, B))
							then
								local u = norm(sub(A.poly[2], A.poly[1]))
								local v = cross(A.n, u)
								local o0 = A.poly[1]
								local pa, pb = to2(A.poly, o0, u, v), to2(B.poly, o0, u, v)
								local shared = clip2(pa, pb)
								local ar, cx, cy = 0, 0, 0
								if #shared >= 3 then
									ar, cx, cy = area2(shared)
								end
								if ar > minArea then
									local at = {
										o0[1] + u[1] * cx + v[1] * cy,
										o0[2] + u[2] * cx + v[2] * cy,
										o0[3] + u[3] * cx + v[3] * cy,
									}
									if A.look == B.look then
										stats.sameLook += 1
									else
										local front = math.max(A.d, B.d) - A.d + 0.03
										local probe = {
											at[1] + A.n[1] * front,
											at[2] + A.n[2] * front,
											at[3] + A.n[3] * front,
										}
										if covered(probe, A.part, B.part) then
											stats.hidden += 1
										else
											table.insert(out, {
												a = A.part,
												b = B.part,
												sep = sep,
												area = ar,
												at = at,
												n = A.n,
												from = ZFight.depthFrom(sep),
												looks = { A.look, B.look },
											})
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end
	table.sort(out, function(x, y)
		if x.from ~= y.from then
			return x.from < y.from
		end
		return x.area > y.area
	end)
	return out, stats
end

return ZFight
