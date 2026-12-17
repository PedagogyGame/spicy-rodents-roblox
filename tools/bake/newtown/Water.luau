--!strict
-- tools/bake/newtown/Water: the water touches in Workspace.Expansion.NewTown (BRIEF_ADDENDUM D54, docs/design/
-- d54_streams_and_water.md §5 "Part-built water and touches"). Outside the town bake (its 27,000-part budget is
-- untouched), streamed with the new town, no uploads: the materials and the engine's own particle texture only.
-- Contents of the Folder "Water" (attribute Parts):
--   Fountain   (Atomic) the galleria's coin fountain round the town's box, which is its basin water now
--              (WorldGen/Plan; World/WaterSpots.fountain): the basin wall (Wall_*), the blue tiled Floor, the
--              Pedestal, two tiers (Bowl1, Bowl2) each with its Pool of water, the Column, the Spout, a ring of Foam
--              where the spray falls, Coin_* glinting on the floor; the spray is ParticleEmitters on Attachments
--              (the jet from the spout and four arcs from the basin wall), the built-in texture SPRAY.
--   RiverBands the dark wet band along both embankment walls at the waterline (Band_W_*, Band_E_*): one over each
--              two of the river wall's strips (WorldGen/Builders/Ground.river), 0.5 into the wall and 0.35 proud of
--              its water face (the two strips' bend, up to 0.2, never brings a face of the band within 0.06 of the
--              wall's), clear of the river's two ends (the streams' sluices and the north end wall are the streams
--              bake's).
--   Pier_<n>   (Atomic) at each bridge pier standing in the water: a ring of Foam round each cutwater at the
--              waterline (FoamS upstream, FoamN downstream, with a little churn of foam drifting off it) and the
--              Wake trailing downstream.
--   RiverFlow  long invisible sheets just over the river's surface (Flow_*), each with two Textures of the built-in
--              soft white puff stretched along the river: slow foam flecks that drift downstream (Client/World/
--              WaterView slides every Texture tagged WaterView.DRIFT_TAG by its DriftU / DriftV studs a second).
-- Nothing collides, takes queries, touches or casts a shadow (the town's box and walls do that already).
-- Interface: build(roblox, root, seat?) -> (Folder, parts); SPRAY; DRIFT_TAG; BAND; FLOW; river() -> layout (pure)

local Height = require("../../../src/shared/World/Height")
local WaterSpots = require("../../../src/shared/World/WaterSpots")

local Water = {}

Water.SPRAY = "rbxasset://textures/particles/smoke_main.dds" -- the engine's own soft puff (the Smoke texture)
Water.DRIFT_TAG = "WaterDrift" -- Client/World/WaterView.DRIFT_TAG
Water.BAND = table.freeze({ below = 0.9, above = 1.4, into = 0.5, proud = 0.35, skipEnds = 1, lean = math.rad(1.2) })
Water.FLOW = table.freeze({ sheets = 6, width = 150, lift = 0.25, from = -560, to = 1060 })

local SPU = Height.STUDS_PER_UNIT
local R = Height.RIVER
local STRIP = 37.5 -- WorldGen/Builders/Ground's strip length along z
local RIVER_Z0, RIVER_Z1 = 248.75 - 1717.5 / 2, 248.75 + 1717.5 / 2 -- lot quay_willow_river's extent along z

local COL = {
	stone = { 214, 206, 186 },
	tiles = { 58, 118, 150 },
	brass = { 176, 142, 72 },
	water = { 92, 168, 196 },
	foam = { 236, 242, 240 },
	wet = { 66, 70, 62 },
	gold = { 222, 182, 64 },
	silver = { 200, 204, 208 },
}

local function centre(z: number): number
	return Height.riverCenterU(z / SPU) * SPU
end

export type Band = { side: number, x: number, z: number, yaw: number, len: number }
export type River = {
	water: number,
	bands: { Band },
	piers: { number }, -- x of the bridge piers in the water
	pierW: number,
	halfD: number,
}

-- the river's touches as numbers (WorldGen/Builders/Ground.river and .bridge give the walls and piers)
function Water.river(): River
	local water = R.waterY * SPU
	local half = R.halfWidth * SPU
	local n = math.ceil((RIVER_Z1 - RIVER_Z0) / STRIP)
	local dz = (RIVER_Z1 - RIVER_Z0) / n
	local face = half - 3.5 -- the wall's water face from the river's centre line
	local B = Water.BAND
	local bands: { Band } = {}
	local pairs = math.floor(n / 2)
	for m = B.skipEnds, pairs - 1 - B.skipEnds do
		local a, b = RIVER_Z0 + 2 * m * dz, RIVER_Z0 + (2 * m + 2) * dz
		local ca, cb = centre(a), centre(b)
		local len = math.sqrt((b - a) ^ 2 + (cb - ca) ^ 2) + 1.0 -- (the walls overlap by 0.6: no end on theirs)
		local yaw = math.atan2(-(cb - ca), -(b - a))
		for _, side in { -1, 1 } do
			-- the band's middle: half its thickness less `into` from the face, toward the water
			local off = face - (B.into + B.proud) / 2 + B.into
			table.insert(bands, { side = side, x = (ca + cb) / 2 + side * off, z = (a + b) / 2, yaw = yaw, len = len })
		end
	end
	local piers = {}
	local c0 = centre(R.bridgeZ * SPU)
	for i = 0, 5 do
		local px = (790 + 24 * i) * SPU
		if math.abs(px - c0) < face - 8 then
			table.insert(piers, px)
		end
	end
	return { water = water, bands = bands, piers = piers, pierW = 24 * SPU - 2 * 9.6 * SPU, halfD = 15.7 / 2 * SPU }
end

function Water.build(roblox: any, root: any, seatY: number?): (any, number)
	local seat = seatY or Height.at(WaterSpots.FOUNTAIN.x, WaterSpots.FOUNTAIN.z) -- (WorldGen/Plan.seat)
	local Instance, CFrame, Vector3, Enum = roblox.Instance, roblox.CFrame, roblox.Vector3, roblox.Enum
	local NumberSequence, NumberSequenceKeypoint = roblox.NumberSequence, roblox.NumberSequenceKeypoint
	local NumberRange, ColorSequence, Color3 = roblox.NumberRange, roblox.ColorSequence, roblox.Color3
	local folder = Instance.new("Folder")
	folder.Name = "Water"
	folder.Parent = root
	local parts = 0

	type Opts = { shape: string?, transparency: number?, reflectance: number? }
	local function part(
		parent: any,
		name: string,
		cf: any,
		size: { number },
		color: { number },
		material: string,
		o: Opts?
	): any
		local op: Opts = o or {}
		local p = Instance.new("Part")
		p.Name = name
		if op.shape then
			p.Shape = (Enum.PartType :: any)[op.shape]
		end
		p.Size = Vector3.new(size[1], size[2], size[3])
		p.CFrame = cf
		p.Color = Color3.fromRGB(color[1], color[2], color[3])
		p.Material = (Enum.Material :: any)[material]
		p.Transparency = op.transparency or 0
		p.Reflectance = op.reflectance or 0
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = parent
		parts += 1
		return p
	end
	local function model(parent: any, name: string): any
		local m = Instance.new("Model")
		m.Name = name
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		m.Parent = parent
		return m
	end
	local function seq(points: { { number } }): any
		local kps = {}
		for _, p in points do
			table.insert(kps, NumberSequenceKeypoint.new(p[1], p[2]))
		end
		return NumberSequence.new(kps)
	end
	-- a spray of water: an emitter on an Attachment of `p` at `cf` (its +Y the way the water leaves)
	local function spray(p: any, name: string, cf: any, o: { [string]: any })
		local a = Instance.new("Attachment")
		a.Name = name
		a.CFrame = cf
		a.Parent = p
		local e = Instance.new("ParticleEmitter")
		e.Name = "Spray"
		e.Texture = Water.SPRAY
		e.Color = ColorSequence.new(Color3.fromRGB(226, 240, 248))
		e.LightEmission = 0.15
		e.LightInfluence = 1
		e.EmissionDirection = Enum.NormalId.Top
		e.Rate = o.rate
		e.Speed = NumberRange.new(o.speed[1], o.speed[2])
		e.SpreadAngle = roblox.Vector2.new(o.spread, o.spread)
		e.Acceleration = Vector3.new(0, -o.gravity, 0)
		e.Lifetime = NumberRange.new(o.life[1], o.life[2])
		e.Size = seq(o.size)
		e.Transparency = seq(o.transparency)
		e.Drag = o.drag or 0
		e.Parent = a
		return e
	end
	local UP = CFrame.Angles(0, 0, math.pi / 2) -- a Cylinder's axis (X) turned to Y

	------------------------------------------------------------------------------------------ the fountain
	do
		local F = WaterSpots.fountain(seat)
		local m = model(folder, "Fountain")
		m:SetAttribute("Lot", WaterSpots.FOUNTAIN.id)
		local x, z, h = F.x, F.z, F.half
		local bottom = F.seat - 0.3
		local wy, wh = (F.rim + bottom) / 2, F.rim - bottom
		local off = h + F.wall / 2 - F.into
		local long = 2 * h + 2 * (F.wall - F.into)
		local walls = {
			{ "Wall_N", CFrame.new(x, wy, z + off), { long, wh, F.wall }, CFrame.Angles(math.rad(-40), 0, 0) },
			{ "Wall_S", CFrame.new(x, wy, z - off), { long, wh, F.wall }, CFrame.Angles(math.rad(40), 0, 0) },
			{ "Wall_E", CFrame.new(x + off, wy, z), { F.wall, wh, 2 * h }, CFrame.Angles(0, 0, math.rad(40)) },
			{ "Wall_W", CFrame.new(x - off, wy, z), { F.wall, wh, 2 * h }, CFrame.Angles(0, 0, math.rad(-40)) },
		}
		for _, w in walls do
			local p = part(m, w[1], w[2], w[3], COL.stone, "Limestone")
			-- an arc of water from the wall's inner top edge toward the middle
			local inward = CFrame.new(x, wy, z).Position - w[2].Position
			local edge = inward.Unit * (F.wall / 2) + Vector3.new(0, wh / 2 + 0.05, 0)
			spray(p, "Arc", CFrame.new(edge) * w[4], {
				rate = 22,
				speed = { 19, 21 },
				spread = 3,
				gravity = 38,
				life = { 0.8, 0.9 }, -- (about 10 st out and down to the water: gone as it lands)
				size = { { 0, 0.22 }, { 1, 0.42 } },
				transparency = { { 0, 0.3 }, { 0.8, 0.5 }, { 1, 1 } },
			})
		end
		local fl = F.floor
		-- (under the basin wall at its edges: no strip of the lawn under the water)
		part(m, "Floor", CFrame.new(x, fl - 0.1, z), { 2 * h - 0.2, 0.2, 2 * h - 0.2 }, COL.tiles, "CeramicTiles")
		local t1, t2 = F.tiers[1], F.tiers[2]
		local ped = (t1.y - t1.h / 2) - fl
		part(m, "Pedestal", CFrame.new(x, fl + ped / 2, z) * UP, { ped, 3, 3 }, COL.stone, "Limestone", {
			shape = "Cylinder",
		})
		part(m, "Bowl1", CFrame.new(x, t1.y, z) * UP, { t1.h, t1.d, t1.d }, COL.stone, "Limestone", {
			shape = "Cylinder",
		})
		part(
			m,
			"Pool1",
			CFrame.new(x, t1.y + t1.h / 2 + 0.01, z) * UP,
			{ 0.22, t1.d - 1.4, t1.d - 1.4 },
			COL.water,
			"Glass",
			{
				shape = "Cylinder",
				transparency = 0.3,
			}
		)
		local col = (t2.y - t2.h / 2) - (t1.y + t1.h / 2)
		part(m, "Column", CFrame.new(x, t1.y + t1.h / 2 + col / 2, z) * UP, { col, 1.6, 1.6 }, COL.brass, "Metal", {
			shape = "Cylinder",
		})
		part(m, "Bowl2", CFrame.new(x, t2.y, z) * UP, { t2.h, t2.d, t2.d }, COL.brass, "Metal", { shape = "Cylinder" })
		part(
			m,
			"Pool2",
			CFrame.new(x, t2.y + t2.h / 2 + 0.01, z) * UP,
			{ 0.22, t2.d - 0.8, t2.d - 0.8 },
			COL.water,
			"Glass",
			{
				shape = "Cylinder",
				transparency = 0.3,
			}
		)
		local spout = part(m, "Spout", CFrame.new(x, F.top - 0.6, z), { 1.2, 1.2, 1.2 }, COL.brass, "Metal", {
			shape = "Ball",
		})
		spray(spout, "Jet", CFrame.new(0, 0.6, 0), {
			rate = 70,
			speed = { 15, 18 },
			spread = 7,
			gravity = 38,
			drag = 0.4,
			life = { 1.0, 1.25 },
			size = { { 0, 0.3 }, { 1, 0.7 } },
			transparency = { { 0, 0.25 }, { 0.7, 0.45 }, { 1, 1 } },
		})
		local foam = part(m, "Foam", CFrame.new(x, F.water + 0.11, z) * UP, { 0.1, 7, 7 }, COL.foam, "SmoothPlastic", {
			shape = "Cylinder",
			transparency = 0.35,
		})
		spray(foam, "Splash", CFrame.new(0, 0, 0) * CFrame.Angles(0, 0, -math.pi / 2), {
			rate = 30,
			speed = { 2, 4 },
			spread = 70,
			gravity = 30,
			life = { 0.3, 0.5 },
			size = { { 0, 0.2 }, { 1, 0.35 } },
			transparency = { { 0, 0.3 }, { 1, 1 } },
		})
		-- the wishes: coins on the floor, half sunk in it, glinting
		for i = 1, 8 do
			local a = i * 2.39996
			local r = 6 + (i * 37 % 9)
			local gold = i % 3 ~= 0
			part(
				m,
				`Coin_{i}`,
				CFrame.new(x + math.cos(a) * r, fl, z + math.sin(a) * r) * UP,
				{ 0.14, 0.9, 0.9 },
				if gold then COL.gold else COL.silver,
				"Metal",
				{ shape = "Cylinder", reflectance = 0.35 }
			)
		end
		m:SetAttribute("Water", F.water)
	end

	----------------------------------------------------------------------------------------------- the river
	local rv = Water.river()
	local B = Water.BAND
	local wy = rv.water + (B.above - B.below) / 2
	local wh = B.above + B.below
	do
		local bands = Instance.new("Folder")
		bands.Name = "RiverBands"
		bands.Parent = folder
		local n = 0
		for _, b in rv.bands do
			n += 1
			part(
				bands,
				`Band_{if b.side < 0 then "W" else "E"}_{(n + 1) // 2}`,
				-- leaning LEAN off the wall's plane: over two strips the wall bends, and a face
				-- that nearly shared the wall's plane would flicker from afar (tools/review/ZFight); 1.2 degrees moves its
				-- top 0.05 st, which nobody sees
				CFrame.new(b.x, wy, b.z) * CFrame.Angles(0, b.yaw, 0) * CFrame.Angles(0, 0, b.side * B.lean),
				{ B.into + B.proud, wh, b.len },
				COL.wet,
				"Slate",
				{ reflectance = 0.12 }
			)
		end
	end
	do
		local w = rv.pierW / math.sqrt(2) -- the cutwater's side (WorldGen/Builders/Ground.bridge)
		local nose = rv.pierW / 2 -- the cutwater's nose past its centre (a diamond of side w)
		for i, px in rv.piers do
			local m = model(folder, `Pier_{i}`)
			for _, s in { -1, 1 } do
				local zc = s * rv.halfD
				local foam = part(
					m,
					if s < 0 then "FoamS" else "FoamN",
					CFrame.new(px, rv.water + 0.06, zc) * CFrame.Angles(0, math.pi / 4, 0),
					{ w + 2.6, 0.12, w + 2.6 },
					COL.foam,
					"SmoothPlastic",
					{ transparency = 0.4 }
				)
				spray(foam, "Churn", CFrame.new(0, 0.1, 0), {
					rate = if s > 0 then 9 else 5,
					speed = { 0.4, 1.2 },
					spread = 80,
					gravity = 0,
					life = { 2.5, 4 },
					size = { { 0, 0.8 }, { 1, 2.4 } },
					transparency = { { 0, 0.55 }, { 1, 1 } },
				})
			end
			-- the wake downstream (the river runs north, to the sea)
			local len = 26
			local z0 = rv.halfD + nose
			local wake = part(
				m,
				"Wake",
				CFrame.new(px, rv.water + 0.18, z0 + len / 2),
				{ 5, 0.05, len },
				COL.foam,
				"SmoothPlastic",
				{ transparency = 1 }
			)
			local t = Instance.new("Texture")
			t.Name = "Wake"
			t.Texture = Water.SPRAY
			t.Face = Enum.NormalId.Top
			t.StudsPerTileU = 5
			t.StudsPerTileV = 9
			t.Transparency = 0.55
			t.Color3 = Color3.fromRGB(240, 246, 246)
			t:SetAttribute("DriftV", 2.2)
			t:AddTag(Water.DRIFT_TAG)
			t.Parent = wake
		end
	end
	do
		local flow = Instance.new("Folder")
		flow.Name = "RiverFlow"
		flow.Parent = folder
		local Fl = Water.FLOW
		local span = (Fl.to - Fl.from) / Fl.sheets
		for i = 1, Fl.sheets do
			local a, b = Fl.from + (i - 1) * span, Fl.from + i * span
			local ca, cb = centre(a), centre(b)
			local len = math.sqrt((b - a) ^ 2 + (cb - ca) ^ 2)
			local yaw = math.atan2(-(cb - ca), -(b - a))
			local p = part(
				flow,
				`Flow_{i}`,
				CFrame.new((ca + cb) / 2, rv.water + Fl.lift, (a + b) / 2) * CFrame.Angles(0, yaw, 0),
				{ Fl.width, 0.05, len },
				COL.foam,
				"SmoothPlastic",
				{ transparency = 1 }
			)
			for k, o in { { 14, 46, 0.86, 1.4, 0 }, { 23, 71, 0.9, 0.9, 7 } } do
				local t = Instance.new("Texture")
				t.Name = `Flecks{k}`
				t.Texture = Water.SPRAY
				t.Face = Enum.NormalId.Top
				t.StudsPerTileU = o[1]
				t.StudsPerTileV = o[2]
				t.Transparency = o[3]
				t.OffsetStudsU = o[5]
				t.Color3 = Color3.fromRGB(226, 236, 234)
				t:SetAttribute("DriftV", o[4])
				t:AddTag(Water.DRIFT_TAG)
				t.Parent = p
			end
		end
	end

	folder:SetAttribute("Parts", parts)
	return folder, parts
end

return Water
