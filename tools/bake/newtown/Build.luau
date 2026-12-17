--!strict
-- tools/bake/newtown/Build: Workspace.Expansion.NewTown in memory (owner D52), from tools/bake/newtown/Plan (where
-- each thing stands) and tools/bake/newtown/BikeLane (the cycle lane over the stone bridge). Greybox shapes in the
-- town's palette, no meshes and no uploads. Outside the town bake (its 27,000-part budget is untouched), streamed like
-- any expansion. For a phone and the server: nothing collides, takes queries or touches but the gazebo's deck (a
-- floor to stand on); only the trees' crowns, the cars, the hedges and the gazebo's roof cast shadows; each multi-part
-- thing is its own small Atomic model (it streams in whole), the laid ground a plain folder; the lamps' heads carry
-- Client/Render/TownView's tag (the town's light pool lights the nearest at night) and no light of their own.
-- Contents of the root Folder "NewTown" (attributes Parts, PartBudget):
--   Ground      the laid patches (Plan.patches): flagstones, Quay Street, bay lines, greens, worn paths, a boules
--               court, garden paths, the playground's sand
--   CycleLane   BikeLane.build: the lane, its barrier, its symbols, Quay Street's track
--   <Zone kind> folders of things: Trees, Lamps, Benches, Bins, Planters, FlowerBeds, BikeRacks, Cafe, Cars,
--               Signs, Gardens, Hedges, Park (gazebo, playground, picnic tables)
--   Water       (D54) the galleria's coin fountain, the river's wet bands, the foam at the bridge piers and the flow
--               flecks: tools/bake/newtown/Water
-- Interface: build(roblox) -> (Folder, report { parts, budget, counts, dropped }); BUDGET

local BikeLane = require("./BikeLane")
local Water = require("./Water")
local Kit = require("../alley/Kit")
local Plan = require("./Plan")

local Build = {}

Build.BUDGET = 3200 -- parts (tests/unit/newtown.spec)
Build.LAMP_TAG = "StreetLampHead" -- Client/Render/TownView.TAG

local FOLDERS = {
	tree = "Trees",
	lamp = "Lamps",
	bench = "Benches",
	bin = "Bins",
	planter = "Planters",
	bed = "FlowerBeds",
	rack = "BikeRacks",
	cafe = "Cafe",
	car = "Cars",
	sign = "Signs",
	garden = "Gardens",
	hedge = "Hedges",
	gazebo = "Park",
	swing = "Park",
	slide = "Park",
	picnic = "Park",
}

local COL = {
	bark = { 98, 76, 58 },
	leaves = { { 82, 122, 58 }, { 98, 138, 64 }, { 72, 110, 56 }, { 112, 142, 70 }, { 90, 128, 76 } },
	metal = { 44, 48, 50 },
	iron = { 40, 44, 46 },
	wood = { 142, 100, 64 },
	woodDark = { 104, 74, 50 },
	stone = { 178, 170, 158 },
	soil = { 92, 70, 52 },
	shrub = { 70, 112, 56 },
	hedge = { 60, 96, 52 },
	binGreen = { 42, 72, 56 },
	lampHead = { 255, 228, 170 },
	white = { 238, 236, 230 },
	signGreen = { 32, 74, 50 },
	flowers = {
		{ 200, 56, 64 },
		{ 238, 198, 64 },
		{ 146, 92, 176 },
		{ 242, 238, 230 },
		{ 228, 124, 164 },
		{ 236, 132, 52 },
	},
	paints = {
		{ 176, 40, 36 },
		{ 36, 70, 128 },
		{ 214, 212, 206 },
		{ 46, 48, 52 },
		{ 92, 120, 86 },
		{ 168, 150, 118 },
		{ 122, 132, 140 },
	},
	canvas = { { 196, 64, 58 }, { 240, 232, 214 }, { 58, 108, 140 }, { 212, 168, 60 } },
	glass = { 64, 82, 96 },
	roof = { 46, 56, 70 },
	deck = { 122, 82, 56 },
	play = { { 216, 70, 52 }, { 54, 112, 178 }, { 232, 186, 48 } },
	sand = { 214, 196, 152 },
}

local function pick(list: { any }, v: number): any
	return list[math.clamp(math.floor(v * #list) + 1, 1, #list)]
end

function Build.build(roblox: any): (any, { [string]: any })
	local CFrame, Vector3, Enum = roblox.CFrame, roblox.Vector3, roblox.Enum
	local kit = Kit.new(roblox, { x = 0, z = 0, floorY = 0, yaw = 0 } :: any)
	local root = roblox.Instance.new("Folder")
	root.Name = "NewTown"
	local parts = 0

	type Opts = { shape: string?, shadow: boolean?, collide: boolean?, class: string? }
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
		local p = roblox.Instance.new(op.class or "Part")
		p.Name = name
		if op.shape then
			p.Shape = (Enum.PartType :: any)[op.shape]
		end
		p.Size = Vector3.new(size[1], size[2], size[3])
		p.CFrame = cf
		p.Color = roblox.Color3.fromRGB(color[1], color[2], color[3])
		p.Material = (Enum.Material :: any)[material]
		p.Anchored = true
		p.CanCollide = op.collide == true
		p.CanQuery = op.collide == true
		p.CanTouch = false
		p.CastShadow = op.shadow == true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = parent
		parts += 1
		return p
	end
	-- a rod (a square bar) between two points of a frame
	local function rod(
		parent: any,
		name: string,
		f: any,
		a: { number },
		b: { number },
		d: number,
		color: { number },
		material: string
	): any
		local pa = Vector3.new(a[1], a[2], a[3])
		local pb = Vector3.new(b[1], b[2], b[3])
		local cf = f * CFrame.lookAt((pa + pb) / 2, pb)
		return part(parent, name, cf, { d, d, (pb - pa).Magnitude }, color, material)
	end
	local UP = CFrame.Angles(0, 0, math.pi / 2) -- a Cylinder's axis (X) turned to Y

	local folders: { [string]: any } = {}
	local function folder(name: string): any
		local f = folders[name]
		if f == nil then
			f = roblox.Instance.new("Folder")
			f.Name = name
			f.Parent = root
			folders[name] = f
		end
		return f
	end
	local function model(it: Plan.Item, name: string): any
		local m = roblox.Instance.new("Model")
		m.Name = name
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		m.Parent = folder(FOLDERS[it.kind] or "Other")
		return m
	end

	-- the builders: each takes the item and its frame (origin on the ground at the item, -Z its front)
	local B: { [string]: (it: Plan.Item, f: any) -> () } = {}

	B.tree = function(it, f)
		local m = model(it, "StreetTree")
		local s = it.size or 1
		local h = 8.5 * s
		local v = it.v
		part(m, "Trunk", f * CFrame.new(0, (h - 0.5) / 2, 0) * UP, { h + 0.5, 0.9 * s, 0.9 * s }, COL.bark, "Wood", {
			shape = "Cylinder",
			shadow = true,
		})
		local leaf = pick(COL.leaves, v)
		local d1 = 8.5 * s
		part(
			m,
			"Crown",
			f * CFrame.new(0, h + 1.2 * s, 0),
			{ d1, d1, d1 },
			leaf,
			"Grass",
			{ shape = "Ball", shadow = true }
		)
		local d2 = 5.6 * s
		local a = v * math.pi * 2
		part(
			m,
			"Crown2",
			f * CFrame.new(math.cos(a) * 2.6 * s, h + 3.6 * s, math.sin(a) * 2.6 * s),
			{ d2, d2, d2 },
			pick(COL.leaves, (v * 7) % 1),
			"Grass",
			{ shape = "Ball", shadow = true }
		)
		if it.grate then
			part(
				m,
				"Grate",
				f * CFrame.new(0, it.grateTop - it.y - 0.1, 0),
				{ Plan.GRATE, 0.2, Plan.GRATE },
				COL.metal,
				"DiamondPlate"
			)
		end
	end

	B.lamp = function(it, f)
		local m = model(it, "Lamp")
		part(m, "Base", f * CFrame.new(0, 0.4, 0) * UP, { 1.4, 1.3, 1.3 }, COL.metal, "Metal", { shape = "Cylinder" })
		part(m, "Post", f * CFrame.new(0, 5.8, 0) * UP, { 10.8, 0.5, 0.5 }, COL.metal, "Metal", { shape = "Cylinder" })
		local head = part(m, "Head", f * CFrame.new(0, 11.9, 0), { 1.1, 1.6, 1.1 }, COL.lampHead, "Neon")
		head:AddTag(Build.LAMP_TAG)
		part(m, "Cap", f * CFrame.new(0, 12.95, 0), { 1.6, 0.5, 1.6 }, COL.metal, "Metal")
		part(m, "Finial", f * CFrame.new(0, 13.45, 0), { 0.5, 0.5, 0.5 }, COL.metal, "Metal", { shape = "Ball" })
	end

	B.bench = function(it, f)
		local m = model(it, "Bench")
		local wood = if it.v < 0.7 then COL.wood else COL.woodDark
		part(m, "Seat", f * CFrame.new(0, 1.6, 0), { 4.8, 0.3, 1.6 }, wood, "Wood")
		part(
			m,
			"Back",
			f * CFrame.new(0, 2.6, 0.75) * CFrame.Angles(math.rad(-8), 0, 0),
			{ 5, 1.3, 0.22 },
			wood,
			"Wood"
		)
		for _, x in { -2.4, 2.4 } do
			-- (the seat ends mid-frame, the arm 0.2 over the seat and 0.15 past its edges: flush, the two fought)
			part(m, "End", f * CFrame.new(x, 0.85, 0.1), { 0.3, 2.2, 2.1 }, COL.iron, "Metal")
		end
	end

	B.bin = function(it, f)
		local m = model(it, "Bin")
		part(
			m,
			"Body",
			f * CFrame.new(0, 1.25, 0) * UP,
			{ 2.7, 1.4, 1.4 },
			COL.binGreen,
			"Metal",
			{ shape = "Cylinder" }
		)
		part(m, "Lid", f * CFrame.new(0, 2.7, 0) * UP, { 0.3, 1.6, 1.6 }, COL.iron, "Metal", { shape = "Cylinder" })
	end

	B.planter = function(it, f)
		local m = model(it, "Planter")
		if it.big then
			part(m, "Box", f * CFrame.new(0, 0.85, 0), { 5, 2.2, 5 }, COL.stone, "Concrete")
			part(
				m,
				"Trunk",
				f * CFrame.new(0, 4.2, 0) * UP,
				{ 4.6, 0.6, 0.6 },
				COL.bark,
				"Wood",
				{ shape = "Cylinder" }
			)
			part(m, "Crown", f * CFrame.new(0, 7.4, 0), { 5, 5, 5 }, pick(COL.leaves, it.v), "Grass", {
				shape = "Ball",
				shadow = true,
			})
		elseif it.small then
			part(m, "Box", f * CFrame.new(0, 0.55, 0), { 1.6, 1.5, 1.6 }, COL.stone, "Concrete")
			part(m, "Flowers", f * CFrame.new(0, 1.55, 0), { 1.7, 1.7, 1.7 }, pick(COL.flowers, it.v), "Grass", {
				shape = "Ball",
			})
		else
			part(m, "Box", f * CFrame.new(0, 0.7, 0), { 3.2, 1.8, 3.2 }, COL.stone, "Concrete")
			part(m, "Shrub", f * CFrame.new(0, 2.1, 0), { 2.8, 2.8, 2.8 }, COL.shrub, "Grass", { shape = "Ball" })
			part(m, "Flowers", f * CFrame.new(0.8, 2.2, -0.6), { 1.5, 1.5, 1.5 }, pick(COL.flowers, it.v), "Grass", {
				shape = "Ball",
			})
		end
	end

	B.bed = function(it, f)
		local m = model(it, "FlowerBed")
		local w, d = it.w or 10, it.d or 5
		part(m, "Kerb", f * CFrame.new(0, 0.1, 0), { w, 0.8, d }, COL.stone, "Cobblestone")
		part(m, "Soil", f * CFrame.new(0, 0.26, 0), { w - 0.6, 0.72, d - 0.6 }, COL.soil, "Ground")
		local n = math.max(3, math.floor(w / 2.4))
		for k = 1, n do
			local x = -w / 2 + 0.3 + (w - 0.6) * (k - 0.5) / n
			local z = if k % 2 == 0 then d * 0.15 else -d * 0.15
			local c = pick(COL.flowers, (it.v + k * 0.37) % 1)
			part(m, "Flowers", f * CFrame.new(x, 0.95, z), { 1.6, 1.6, 1.6 }, c, "Grass", { shape = "Ball" })
		end
	end

	-- a bicycle standing in the frame g (the bike's plane is YZ: it points along -Z)
	local function bike(parent: any, g: any, c: { number })
		local m = roblox.Instance.new("Model")
		m.Name = "Bike"
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		m.Parent = parent
		for _, z in { -1.65, 1.65 } do
			part(m, "Wheel", g * CFrame.new(0, 1.1, z), { 0.16, 2.2, 2.2 }, COL.iron, "Rubber", {
				shape = "Cylinder",
			})
		end
		rod(m, "Frame", g, { 0, 1.1, 1.65 }, { 0, 2.35, -1.2 }, 0.2, c, "Metal")
		rod(m, "SeatTube", g, { 0, 1.15, 0 }, { 0, 2.6, 0.55 }, 0.2, c, "Metal")
		part(m, "Saddle", g * CFrame.new(0, 2.7, 0.6), { 0.4, 0.2, 0.9 }, COL.iron, "Leather")
		part(m, "Bars", g * CFrame.new(0, 2.6, -1.25), { 1.6, 0.16, 0.16 }, COL.iron, "Metal")
	end

	B.rack = function(it, f)
		local m = model(it, "BikeRack")
		local n = (it.bikes or 2) + 1
		for k = 1, n do
			local x = (k - (n + 1) / 2) * 2.4
			for _, z in { -0.9, 0.9 } do
				part(m, "Leg", f * CFrame.new(x, 1.15, z), { 0.2, 2.5, 0.2 }, COL.metal, "Metal")
			end
			part(m, "Top", f * CFrame.new(x, 2.5, 0), { 0.2, 0.2, 2.0 }, COL.metal, "Metal")
		end
		for k = 1, it.bikes or 2 do
			local x = (k - (n + 1) / 2) * 2.4 + 1.2
			local c = pick(COL.paints, (it.v + k * 0.29) % 1)
			bike(m, f * CFrame.new(x, 0, 0) * CFrame.Angles(0, (k % 2) * math.pi, 0), c)
		end
	end

	B.cafe = function(it, f)
		local m = model(it, "CafeTable")
		part(m, "Top", f * CFrame.new(0, 2.5, 0) * UP, { 0.16, 2.8, 2.8 }, COL.white, "SmoothPlastic", {
			shape = "Cylinder",
		})
		part(m, "Stem", f * CFrame.new(0, 1.15, 0) * UP, { 2.6, 0.3, 0.3 }, COL.iron, "Metal", { shape = "Cylinder" })
		for _, s in { -1, 1 } do
			local g = f * CFrame.new(s * 2.1, 0, 0) * CFrame.Angles(0, s * math.pi / 2, 0)
			local c = if it.v < 0.5 then COL.iron else COL.woodDark
			part(m, "ChairSeat", g * CFrame.new(0, 1.5, 0), { 1.3, 0.2, 1.3 }, c, "Metal")
			part(m, "ChairBack", g * CFrame.new(0, 1.35, 0.6), { 1.3, 2.9, 0.16 }, c, "Metal")
		end
		if it.parasol then
			part(
				m,
				"Pole",
				f * CFrame.new(0, 3.9, 0) * UP,
				{ 7.8, 0.2, 0.2 },
				COL.white,
				"Metal",
				{ shape = "Cylinder" }
			)
			local canvas = pick(COL.canvas, it.v)
			for _, s in { -1, 1 } do
				part(
					m,
					"Canopy",
					-- (a wedge's tall side is its +Z: turned to the pole)
					f * CFrame.new(0, 7.3, s * 1.6) * CFrame.Angles(0, if s > 0 then math.pi else 0, 0),
					{ 6.4, 1.0, 3.2 },
					canvas,
					"Fabric",
					{ class = "WedgePart" }
				)
			end
		end
	end

	B.car = function(it, f)
		local m = model(it, "ParkedCar")
		local c = pick(COL.paints, it.v)
		part(m, "Body", f * CFrame.new(0, 1.75, 0), { 6.4, 2.3, 13 }, c, "SmoothPlastic", { shadow = true })
		part(m, "Cabin", f * CFrame.new(0, 3.75, 0.7), { 5.6, 1.7, 6.6 }, COL.glass, "Glass", { shadow = true })
		part(m, "Roof", f * CFrame.new(0, 4.72, 0.7), { 5.9, 0.24, 6.1 }, c, "SmoothPlastic", { shadow = true })
		for _, w in { { -2.95, -4.2 }, { 2.95, -4.2 }, { -2.95, 4.3 }, { 2.95, 4.3 } } do
			part(m, "Wheel", f * CFrame.new(w[1], 1.1, w[2]), { 0.9, 2.2, 2.2 }, COL.iron, "Rubber", {
				shape = "Cylinder",
			})
		end
		for _, x in { -2.2, 2.2 } do
			part(m, "Lamp", f * CFrame.new(x, 2.2, -6.55), { 1.2, 0.5, 0.3 }, { 244, 236, 200 }, "SmoothPlastic")
		end
	end

	B.sign = function(it, f)
		local m = model(it, "FingerPost")
		part(m, "Post", f * CFrame.new(0, 4.3, 0) * UP, { 9, 0.4, 0.4 }, COL.metal, "Metal", { shape = "Cylinder" })
		local board = part(m, "Board", f * CFrame.new(3.3, 7.8, 0), { 6, 1.2, 0.2 }, COL.signGreen, "SmoothPlastic")
		local sub = part(m, "Sub", f * CFrame.new(2.8, 6.4, 0), { 5, 0.9, 0.2 }, COL.white, "SmoothPlastic")
		for _, face in { "Front", "Back" } do
			kit:label(kit:gui(board, face, 40), { Text = it.text or "", TextColor = { 236, 236, 228 } })
			kit:label(kit:gui(sub, face, 40), { Text = it.sub or "", TextColor = COL.signGreen, Font = "Gotham" })
		end
	end

	B.hedge = function(it, f)
		local m = model(it, "Hedge")
		part(
			m,
			"Hedge",
			f * CFrame.new(0, (it.h or 3) / 2 - 0.2, 0),
			{ it.w or 10, (it.h or 3) + 0.4, it.d or 2 },
			COL.hedge,
			"Grass",
			{
				shadow = true,
			}
		)
	end

	-- a front garden: a white board fence round three sides with a gate gap at the door, two flower beds
	B.garden = function(it, _f)
		local m = model(it, "FrontGarden")
		local y = it.y
		local x0, x1, zf, zo, gx = it.x0, it.x1, it.zf, it.zo, it.gate
		local sz = if zo > zf then 1 else -1
		local H = 2.2
		local function panel(name: string, ax: number, az: number, bx: number, bz: number)
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			local cf = CFrame.lookAt(
				Vector3.new((ax + bx) / 2, y + H / 2 - 0.2, (az + bz) / 2),
				Vector3.new(bx, y + H / 2 - 0.2, bz)
			)
			part(m, name, cf, { 0.2, H + 0.4, len }, COL.white, "WoodPlanks")
		end
		local function post(x: number, z: number)
			part(m, "Post", CFrame.new(x, y + 1.25, z), { 0.45, 2.9, 0.45 }, COL.white, "Wood")
		end
		local zl = zo - sz * 0.2
		panel("Fence", x0, zl, gx - 1.8, zl)
		panel("Fence", gx + 1.8, zl, x1, zl)
		panel("Fence", x0, zf + sz * 0.4, x0, zl)
		panel("Fence", x1, zf + sz * 0.4, x1, zl)
		for _, x in { x0, x1, gx - 1.8, gx + 1.8 } do
			post(x, zl)
		end
		-- the beds along the fence, inside it, either side of the path
		for _, span in { { x0 + 0.8, gx - 2.6 }, { gx + 2.6, x1 - 0.8 } } do
			local w = span[2] - span[1]
			if w > 2 then
				local cz = zl - sz * 1.6
				local cx = (span[1] + span[2]) / 2
				part(m, "Bed", CFrame.new(cx, y + 0.05, cz), { w, 0.7, 2.2 }, COL.soil, "Ground")
				local n = math.max(2, math.floor(w / 3))
				for k = 1, n do
					local x = span[1] + w * (k - 0.5) / n
					local c = pick(COL.flowers, (it.v + k * 0.31) % 1)
					part(m, "Flowers", CFrame.new(x, y + 0.75, cz), { 1.5, 1.5, 1.5 }, c, "Grass", { shape = "Ball" })
				end
			end
		end
	end

	B.gazebo = function(it, f)
		local m = model(it, "Gazebo")
		part(m, "Deck", f * CFrame.new(0, 0.2, 0), { 18, 1.0, 14 }, COL.deck, "WoodPlanks", { collide = true })
		for _, p in { { -8.2, -6.2 }, { 0, -6.2 }, { 8.2, -6.2 }, { -8.2, 6.2 }, { 0, 6.2 }, { 8.2, 6.2 } } do
			part(m, "Post", f * CFrame.new(p[1], 4.7, p[2]), { 0.7, 8.2, 0.7 }, COL.white, "Concrete")
		end
		part(m, "Roof", f * CFrame.new(0, 9.1, 0), { 20, 0.7, 16 }, COL.roof, "Slate", { shadow = true })
		part(m, "RoofTop", f * CFrame.new(0, 10.0, 0), { 10, 1.2, 8 }, COL.roof, "Slate", { shadow = true })
		part(m, "Finial", f * CFrame.new(0, 11.0, 0), { 0.8, 0.8, 0.8 }, { 200, 170, 80 }, "Metal", { shape = "Ball" })
		for _, x in { -5, 5 } do
			part(m, "Seat", f * CFrame.new(x, 1.75, 5.2), { 6, 0.3, 1.4 }, COL.wood, "Wood")
			part(m, "SeatFront", f * CFrame.new(x, 1.15, 4.4), { 6, 1.1, 0.2 }, COL.woodDark, "Wood")
		end
	end

	B.picnic = function(it, f)
		local m = model(it, "PicnicTable")
		part(m, "Top", f * CFrame.new(0, 2.55, 0), { 6.4, 0.25, 2.6 }, COL.wood, "WoodPlanks")
		for _, z in { -1.9, 1.9 } do
			part(m, "Seat", f * CFrame.new(0, 1.55, z), { 6.4, 0.22, 0.9 }, COL.wood, "WoodPlanks")
		end
		for _, x in { -2.5, 2.5 } do
			part(m, "Frame", f * CFrame.new(x, 1.15, 0), { 0.3, 2.6, 4.6 }, COL.woodDark, "Wood")
		end
	end

	B.swing = function(it, f)
		local m = model(it, "Swings")
		local c = pick(COL.play, it.v)
		for _, x in { -4.2, 4.2 } do
			rod(m, "Leg", f, { x, 0, -2 }, { x, 7.2, 0 }, 0.35, c, "Metal")
			rod(m, "Leg", f, { x, 0, 2 }, { x, 7.2, 0 }, 0.35, c, "Metal")
		end
		part(m, "Beam", f * CFrame.new(0, 7.2, 0) * CFrame.Angles(0, 0, 0), { 8.8, 0.4, 0.4 }, c, "Metal")
		for _, x in { -1.8, 1.8 } do
			for _, dx in { -0.55, 0.55 } do
				part(m, "Chain", f * CFrame.new(x + dx, 4.75, 0), { 0.08, 4.8, 0.08 }, COL.metal, "Metal")
			end
			part(m, "Seat", f * CFrame.new(x, 2.3, 0), { 1.4, 0.18, 0.7 }, COL.iron, "Rubber")
		end
	end

	B.slide = function(it, f)
		local m = model(it, "Slide")
		local c = pick(COL.play, (it.v + 0.4) % 1)
		part(m, "Tower", f * CFrame.new(0, 2.0, 0), { 3, 4.4, 3 }, c, "SmoothPlastic")
		part(
			m,
			"Roof",
			f * CFrame.new(0, 6.6, 0),
			{ 3.4, 1.2, 3.4 },
			pick(COL.play, (it.v + 0.7) % 1),
			"SmoothPlastic",
			{
				class = "WedgePart",
			}
		)
		for _, x in { -1.3, 1.3 } do
			part(m, "RoofPost", f * CFrame.new(x, 5.1, -1.3), { 0.25, 1.9, 0.25 }, COL.metal, "Metal")
		end
		rod(m, "Chute", f, { 0, 4.2, -1.6 }, { 0, 0.4, -8.0 }, 1.5, { 230, 230, 226 }, "SmoothPlastic")
		rod(m, "Ladder", f, { 0, 4.2, 1.6 }, { 0, 0, 3.6 }, 1.2, COL.metal, "DiamondPlate")
	end

	-- the items
	local plan = Plan.plan()
	for _, it in plan.items do
		local f = CFrame.new(it.x, it.y, it.z) * CFrame.Angles(0, it.yaw, 0)
		local b = B[it.kind]
		assert(b, `no builder for {it.kind}`)
		b(it, f)
	end

	-- the laid ground
	local ground = folder("Ground")
	for _, p in plan.patches do
		local t = 0.2
		if p.a then
			local a, b = p.a, p.b
			local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
			local cf = CFrame.lookAt(
				Vector3.new((a[1] + b[1]) / 2, p.top - t / 2, (a[2] + b[2]) / 2),
				Vector3.new(b[1], p.top - t / 2, b[2])
			)
			part(ground, p.name, cf, { p.w, t, len }, p.color, p.material)
		else
			local cf = CFrame.new((p.x0 + p.x1) / 2, p.top - t / 2, (p.z0 + p.z1) / 2)
			part(ground, p.name, cf, { p.x1 - p.x0, t, p.z1 - p.z0 }, p.color, p.material)
		end
	end

	-- the cycle lane
	local lane = BikeLane.build(roblox, root)
	parts += lane:GetAttribute("Parts")

	-- the water touches (D54)
	local _, waterParts = Water.build(roblox, root)
	parts += waterParts

	root:SetAttribute("Parts", parts)
	root:SetAttribute("PartBudget", Build.BUDGET)
	return root, { parts = parts, budget = Build.BUDGET, counts = plan.counts, dropped = plan.dropped }
end

return Build
