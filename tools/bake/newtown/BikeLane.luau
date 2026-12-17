--!strict
-- tools/bake/newtown/BikeLane: the cycle lane along the stone bridge (owner D52: "I'd like to have like a bike lane
-- next to the bridge too"). A painted green lane, 6 wide, with a white edge line and white bike symbols, on the
-- south side of the bridge's road (rd_033: the walkers keep to z +12, World/WalkWay.BRIDGE; its lamps stand on the
-- north side), from Main Street's end on the quay approach (rd_030, x 1708) over the west ramp, the deck and the east
-- ramp to the bank, where it turns into Quay Street's two-way cycle track (Plan.TRACK, x 2428.6..2434.6, z
-- -495..607). Along the road side of the lane on the approach, the ramps and the deck: its own low barrier, a kerb
-- with white posts and a rail. The lane keeps clear of the bridge towers' plinths (z -17.15): z -16.9..-10.9.
-- The lane is laid on the road as it is drawn (Shared/World/RoadSurface over generated/Roads): pieces as long as the
-- road's slope stays one plane under them, each lying LIFT over it. Nothing here collides or takes queries: a
-- player walks and rides the road under the paint (the barrier is a low kerb a body steps through). No traffic or
-- rider AI is routed onto it (the novelty riders keep their routes; TrafficService never drives the bridge).
-- Interface: profile() -> { Piece } (pure); build(roblox, parent) -> Model; constants

local RoadSurface = require("../../../src/shared/World/RoadSurface")
local Roads = require("../../../generated/Roads")
local Plan = require("./Plan")

local BikeLane = {}

BikeLane.X0 = 1708 -- the west end, at Main Street's end on the quay approach
BikeLane.X1 = 2390 -- the east ramp's foot
BikeLane.Z0 = -16.9 -- the lane's south edge (the tower plinths stand out to z -17.15)
BikeLane.Z1 = -10.9 -- its north edge, along the road
BikeLane.LINE = 0.3 -- the white edge line on the south edge
BikeLane.LIFT = 0.2 -- the paint's top over the road's (0.09 at least where the road steps 0.1 at its segment joints)
BikeLane.THICK = 0.3
BikeLane.BARRIER_X = { 1712, 2392 } -- the kerb and rail run between these
BikeLane.KERB = { w = 0.6, h = 0.4 } -- over the lane's top
BikeLane.POST = { every = 12, h = 1.1, w = 0.3 }
BikeLane.SYMBOL_EVERY = 45 -- studs along the lane; on the track TRACK_SYMBOL_EVERY
BikeLane.TRACK_SYMBOL_EVERY = 60
BikeLane.GREEN = Plan.C.cycle
BikeLane.WHITE = Plan.C.paint
BikeLane.KERB_COLOR = { 192, 188, 180 }
BikeLane.POST_COLOR = { 232, 232, 228 }

export type Piece = {
	xa: number,
	xb: number,
	-- road tops at the lane's two edges at each end
	sa: number,
	na: number,
	sb: number,
	nb: number,
}

local surface: any = nil
local function roadTop(x: number, z: number): number
	if surface == nil then
		surface = RoadSurface.new(Roads :: any)
	end
	return assert(RoadSurface.topAt(surface, x, z, 1e9), `no road under the cycle lane at {x}, {z}`)
end

-- the lane's pieces: the road's own segment ends under the lane (where its slope and roll change) and 2.5-stud
-- samples between them, merged while the road under both edges stays within 0.02 of one line. Where a rolled
-- segment of the road starts lower than the last one ended (0.1 to 0.2 at the approach's joints), each side keeps its
-- own piece
function BikeLane.profile(): { Piece }
	local xs: { number } = { BikeLane.X0, BikeLane.X1 }
	local x = BikeLane.X0
	while x < BikeLane.X1 - 1e-6 do
		table.insert(xs, x)
		x += 2.5
	end
	for _, road in Roads :: { any } do
		if
			RoadSurface.SOLID[road.kind]
			and road.axis == "x"
			and math.abs(road.coord) + road.width / 2 > -BikeLane.Z0
			and math.abs(road.coord) < road.width / 2
		then
			local l = RoadSurface.layout(road, 0)
			for i = 0, l.n do
				local xi = l.x0 + l.dx * i / l.n
				if xi > BikeLane.X0 and xi < BikeLane.X1 then
					table.insert(xs, xi)
				end
			end
		end
	end
	table.sort(xs)
	local uniq: { number } = {}
	for _, xi in xs do
		if #uniq == 0 or xi - uniq[#uniq] > 0.05 then
			table.insert(uniq, xi)
		end
	end
	xs = uniq
	local s: { number }, n: { number } = {}, {}
	for i, xi in xs do
		-- (just inside the ends: a road's last segment ends there)
		local xq = math.clamp(xi, BikeLane.X0 + 0.01, BikeLane.X1 - 0.01)
		s[i] = roadTop(xq, BikeLane.Z0)
		n[i] = roadTop(xq, BikeLane.Z1)
	end
	local pieces: { Piece } = {}
	local a = 1
	while a < #xs do
		local b = a + 1
		while b < #xs do
			local c = b + 1
			local ok = xs[c] - xs[a] <= 200
			for k = a + 1, c - 1 do
				local f = (xs[k] - xs[a]) / (xs[c] - xs[a])
				if
					math.abs(s[a] + (s[c] - s[a]) * f - s[k]) > 0.02
					or math.abs(n[a] + (n[c] - n[a]) * f - n[k]) > 0.02
				then
					ok = false
					break
				end
			end
			if not ok then
				break
			end
			b = c
		end
		-- (where the road steps at a segment joint, the sliver across the step is left out: a gap of a tenth)
		if xs[b] - xs[a] > 0.3 then
			table.insert(pieces, { xa = xs[a], xb = xs[b], sa = s[a], na = n[a], sb = s[b], nb = n[b] })
		end
		a = b
	end
	return pieces
end

-- the top of the lane at its east end (the bank's connector and Quay Street's track lie at this height)
function BikeLane.bankTop(): number
	return roadTop(BikeLane.X1 - 0.01, (BikeLane.Z0 + BikeLane.Z1) / 2) + BikeLane.LIFT
end

local function rgb(lib: any, c: { number }): any
	return lib.Color3.fromRGB(c[1], c[2], c[3])
end

function BikeLane.build(roblox: any, parent: any): any
	local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
	local Enum = roblox.Enum
	local model = roblox.Instance.new("Model")
	model.Name = "CycleLane"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Default
	model:SetAttribute("Cycle", true)
	model.Parent = parent
	local count = 0
	local function part(
		folder: any,
		name: string,
		cf: any,
		size: { number },
		color: { number },
		material: string,
		shape: string?
	): any
		local p = roblox.Instance.new("Part")
		p.Name = name
		if shape == "Cylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
		p.Size = Vector3.new(size[1], size[2], size[3])
		p.CFrame = cf
		p.Color = rgb(roblox, color)
		p.Material = (Enum.Material :: any)[material]
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = folder
		count += 1
		return p
	end
	-- a frame on a sloped, rolled piece: origin over (x, zc) at the plane `lift` over the road, X along the lane,
	-- Y up out of the road, Z across toward +z
	local function frame(pc: Piece, x: number, zc: number, lift: number): any
		local f = (x - pc.xa) / (pc.xb - pc.xa)
		local zs, zn = BikeLane.Z0, BikeLane.Z1
		local ys = pc.sa + (pc.sb - pc.sa) * f
		local yn = pc.na + (pc.nb - pc.na) * f
		local y = ys + (yn - ys) * (zc - zs) / (zn - zs)
		local along = Vector3.new(pc.xb - pc.xa, ((pc.sb + pc.nb) - (pc.sa + pc.na)) / 2, 0).Unit
		local across = Vector3.new(0, (yn - ys), zn - zs).Unit
		local up = across:Cross(along).Unit
		local back = along:Cross(up).Unit
		return CFrame.fromMatrix(Vector3.new(x, y, zc), along, up, back) * CFrame.new(0, lift, 0)
	end
	-- a box lying on piece pc from x0 to x1, across z0..z1, its top `top` over the road (`thick` deep)
	local function lay(
		folder: any,
		name: string,
		pc: Piece,
		x0: number,
		x1: number,
		z0: number,
		z1: number,
		top: number,
		thick: number,
		color: { number },
		material: string
	): any
		local fa = frame(pc, x0, (z0 + z1) / 2, top)
		local fb = frame(pc, x1, (z0 + z1) / 2, top)
		local len = (fb.Position - fa.Position).Magnitude
		local mid = fa:Lerp(fb, 0.5)
		return part(folder, name, mid * CFrame.new(0, -thick / 2, 0), { len, thick, z1 - z0 }, color, material)
	end

	local pieces = BikeLane.profile()
	local laneF = roblox.Instance.new("Folder")
	laneF.Name = "Lane"
	laneF.Parent = model
	local barrierF = roblox.Instance.new("Folder")
	barrierF.Name = "Barrier"
	barrierF.Parent = model
	local paintF = roblox.Instance.new("Folder")
	paintF.Name = "Symbols"
	paintF.Parent = model
	local Z0, Z1, LINE = BikeLane.Z0, BikeLane.Z1, BikeLane.LINE
	local LIFT, THICK = BikeLane.LIFT, BikeLane.THICK
	local kz0, kz1 = Z1 - BikeLane.KERB.w / 4, Z1 + BikeLane.KERB.w * 3 / 4 -- the kerb overlaps the lane's edge
	for i, pc in pieces do
		-- across a step in the road (a sliver left out between two pieces) each piece runs 0.15 on past it: its end
		-- on the road's own step face flickered
		local xa = if i > 1 and pc.xa - pieces[i - 1].xb > 0.01 then pc.xa - 0.15 else pc.xa
		local xb = if i < #pieces and pieces[i + 1].xa - pc.xb > 0.01 then pc.xb + 0.15 else pc.xb
		lay(laneF, `Edge{i}`, pc, xa, xb, Z0, Z0 + LINE, LIFT, THICK, BikeLane.WHITE, "SmoothPlastic")
		lay(laneF, `Green{i}`, pc, xa, xb, Z0 + LINE, Z1, LIFT, THICK, BikeLane.GREEN, "SmoothPlastic")
		local bx0 = math.max(xa, BikeLane.BARRIER_X[1])
		local bx1 = math.min(xb, BikeLane.BARRIER_X[2])
		if bx1 > bx0 then
			local h = LIFT + BikeLane.KERB.h
			lay(barrierF, `Kerb{i}`, pc, bx0, bx1, kz0, kz1, h, h + 0.3, BikeLane.KERB_COLOR, "Concrete")
			local rz = (kz0 + kz1) / 2
			lay(
				barrierF,
				`Rail{i}`,
				pc,
				bx0,
				bx1,
				rz - 0.14,
				rz + 0.14,
				h + BikeLane.POST.h,
				0.28,
				BikeLane.POST_COLOR,
				"Metal"
			)
		end
	end
	-- the posts under the rail
	local function pieceAt(x: number): Piece
		for _, pc in pieces do
			if x >= pc.xa - 1e-6 and x <= pc.xb + 1e-6 then
				return pc
			end
		end
		return pieces[#pieces]
	end
	local nPosts = 0
	local bx = BikeLane.BARRIER_X[1] + 0.5
	while bx <= BikeLane.BARRIER_X[2] - 0.5 do
		local pc = pieceAt(bx)
		local f = frame(pc, bx, (kz0 + kz1) / 2, LIFT + BikeLane.KERB.h)
		local w = BikeLane.POST.w
		part(
			barrierF,
			"Post",
			f * CFrame.new(0, BikeLane.POST.h / 2 - 0.1, 0),
			{ w, BikeLane.POST.h - 0.1, w },
			BikeLane.POST_COLOR,
			"Metal"
		)
		nPosts += 1
		bx += BikeLane.POST.every
	end

	-- a bike symbol lying on a surface frame f (its X along the way it points)
	local function symbol(f: any)
		local t = 0.2
		local top = Plan.LIFT -- over the paint
		local lie = CFrame.Angles(0, 0, math.pi / 2) -- a Cylinder's axis (X) turned up
		for _, u in { -1.15, 1.15 } do
			part(
				paintF,
				"Wheel",
				f * CFrame.new(u, top - t / 2, 0) * lie,
				{ t, 1.5, 1.5 },
				BikeLane.WHITE,
				"SmoothPlastic",
				"Cylinder"
			)
		end
		local function bar(name: string, u0: number, v0: number, u1: number, v1: number, w: number)
			local a = Vector3.new(u0, top - t / 2, v0)
			local b = Vector3.new(u1, top - t / 2, v1)
			local mid = (a + b) / 2
			local d = b - a
			local yaw = math.atan2(-d.Z, d.X)
			part(
				paintF,
				name,
				f * CFrame.new(mid) * CFrame.Angles(0, yaw, 0),
				{ d.Magnitude, t, w },
				BikeLane.WHITE,
				"SmoothPlastic"
			)
		end
		bar("Chain", -1.15, 0, 0.1, 0, 0.16)
		bar("Down", 0.1, 0, 0.75, -0.9, 0.16)
		bar("Seat", -1.15, 0, -0.3, -0.9, 0.16)
		bar("Top", -0.45, -0.9, 0.95, -0.9, 0.16)
	end
	local nSymbols = 0
	-- on the lane, between the barrier posts
	local sx = BikeLane.X0 + 8
	while sx < BikeLane.X1 - 6 do
		local pc = pieceAt(sx)
		symbol(frame(pc, sx, (Z0 + LINE + Z1) / 2, LIFT))
		nSymbols += 1
		sx += BikeLane.SYMBOL_EVERY
	end
	-- the west end: give-way dashes across the lane where it meets Main Street
	do
		local pc = pieces[1]
		for k = 0, 3 do
			local z = Z0 + LINE + 0.4 + k * 1.45
			local f = frame(pc, BikeLane.X0 + 1.2, z + 0.4, LIFT)
			part(
				paintF,
				"GiveWay",
				f * CFrame.new(0, Plan.LIFT - 0.1, 0),
				{ 0.5, 0.2, 0.8 },
				BikeLane.WHITE,
				"SmoothPlastic"
			)
		end
	end

	-- on the bank: the connector from the ramp's foot to Quay Street's cycle track, and the track itself
	local top = BikeLane.bankTop()
	local T = Plan.TRACK
	local bank = roblox.Instance.new("Folder")
	bank.Name = "QuayStreetTrack"
	bank.Parent = model
	local function flat(name: string, x0: number, x1: number, z0: number, z1: number, color: { number })
		part(
			bank,
			name,
			CFrame.new((x0 + x1) / 2, top - THICK / 2, (z0 + z1) / 2),
			{ x1 - x0, THICK, z1 - z0 },
			color,
			"SmoothPlastic"
		)
	end
	local S = Plan.STREET
	local tz0, tz1 = S.z0 + 3, S.z1 - 5
	flat("ConnectorEdge", BikeLane.X1, T.x0 - T.line, Z0, Z0 + LINE, BikeLane.WHITE)
	flat("Connector", BikeLane.X1, T.x0, Z0 + LINE, Z1, BikeLane.GREEN)
	flat("TrackEdge", T.x0 - T.line, T.x0, tz0, Z0, BikeLane.WHITE)
	flat("TrackEdge", T.x0 - T.line, T.x0, Z1, tz1, BikeLane.WHITE)
	flat("Track", T.x0, T.x1, tz0, tz1, BikeLane.GREEN)
	-- symbols on the track, pointing both ways (two-way)
	local k = 0
	local z = tz0 + 10
	while z < tz1 - 4 do
		if z < Z0 - 4 or z > Z1 + 4 then
			local dir = if k % 2 == 0 then 1 else -1
			-- X along +z (or -z): yaw -90 turns X onto +z
			local f = CFrame.new((T.x0 + T.x1) / 2, top, z) * CFrame.Angles(0, -dir * math.pi / 2, 0)
			symbol(f)
			nSymbols += 1
			k += 1
		end
		z += BikeLane.TRACK_SYMBOL_EVERY
	end
	-- a symbol on the connector, pointing onto the bridge
	symbol(CFrame.new((BikeLane.X1 + T.x0) / 2 + 4, top, (Z0 + LINE + Z1) / 2) * CFrame.Angles(0, math.pi, 0))
	nSymbols += 1

	model:SetAttribute("Parts", count)
	model:SetAttribute("Pieces", #pieces)
	model:SetAttribute("Posts", nPosts)
	model:SetAttribute("Symbols", nSymbols)
	return model
end

return BikeLane
