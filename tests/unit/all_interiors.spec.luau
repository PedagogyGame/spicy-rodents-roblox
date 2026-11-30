--!strict
-- An inside for every building (owner D44, WorldGen/Builders/Fitout): every building lot of the town can be walked
-- into (the four FRB homes, the hospital and the police station as before, every other one fitted out), every
-- fitted-out inside has a bathroom with a toilet and a basin, every home its desk computer; the walk from the street
-- reaches every room (EnterCheck), every room holds what it is for with its doorways and ways clear (InteriorCheck)
-- and the room graph reaches every node. The fitted-out insides are kept out of the town's part budget
-- (BuildPlan.inside -> Bake.interiors) and built on a client near the building only (Client/Render/InteriorView):
-- in them nothing collides but the partitions and the ceilings, nothing that collides stands in a doorway, and the
-- view builds at most MAX of them, the nearest, and lets go past FAR.
-- The condominium (owner D45, Builders/Condo): three storeys up its stairs, four apartments a storey, each with its
-- living room, kitchen, bedroom and shower room; a storey baked and built on its own, under 800 parts. And a laptop on
-- the bedside table in every bedroom of the map (D45).
local roblox = require("@lune/roblox")
local Bake = require("@worldgen/Bake")
local EnterCheck = require("@worldgen/EnterCheck")
local Factory = require("@worldgen/Factory")
local Geometry = require("@worldgen/Geometry")
local InteriorCheck = require("@worldgen/InteriorCheck")
local Kits = require("@worldgen/Kits")
local Plan = require("@worldgen/Plan")
local Spec = require("@worldgen/Spec")
local Height = require("@shared/World/Height")
local InteriorView = require("@client/Render/InteriorView")

local HOMES = { house = true, guesthouse = true, shelter_house = true, estate_mansion = true }

return function(t)
	local data = Bake.data()
	local plans = Bake.plans(data)
	local parents = Plan.containment(data.lots)
	local byId: { [string]: any } = {}
	for _, p in plans do
		byId[p.id] = p
	end
	local buildings, fitted = {}, {}
	for _, l in data.lots do
		if Kits.get(l.type).category == "building" and parents[l.id] == nil then
			table.insert(buildings, l)
			local p = byId[l.id]
			if p.attributes.StreamedInterior then
				table.insert(fitted, p)
			end
		end
	end

	t.test("every building has an inside: the six finished ones and every other one fitted out", function()
		local homes = 0
		for _, l in buildings do
			local p = byId[l.id]
			t.eq(p.attributes.Enterable, true, `{l.id} can be walked into`)
			if p.attributes.StreamedInterior then
				t.truthy(p.inside ~= nil and #p.inside.parts > 0, `{l.id} has its inside`)
				if HOMES[l.type] then
					homes += 1
				end
			end
		end
		print(`      {#buildings} buildings, {#fitted} fitted out ({homes} homes, {#fitted - homes} others)`)
		t.eq(#buildings, 79)
		t.eq(#fitted, 73)
		t.eq(homes, 33)
	end)

	t.test("every fitted-out inside has a bathroom with a toilet and a basin; every home its desk computer", function()
		for _, p in fitted do
			local w = Spec.whole(p)
			local baths: { [string]: boolean } = {}
			for _, s in w.parts do
				local a: any = s.attrs or {}
				if s.role == "Room" and InteriorCheck.BATHROOMS[a.RoomKind] then
					baths[a.RoomId] = true
				end
			end
			local toilet, basin, desk = false, false, false
			for _, s in w.parts do
				local a: any = s.attrs or {}
				if a.Kit and baths[a.Room] then
					toilet = toilet or a.Kit == "toilet"
					basin = basin or a.Kit == "basin"
				end
				desk = desk or a.Kit == "desk"
			end
			t.truthy(next(baths) ~= nil, `{p.id} has a bathroom`)
			t.truthy(toilet and basin, `{p.id}: a toilet and a basin in its bathroom`)
			if HOMES[p.attributes.LotType :: string] then
				t.truthy(desk, `{p.id}: the home's desk computer`)
			end
		end
	end)

	t.test("the four finished FRB homes have their bathroom too", function()
		local n = 0
		for _, p in plans do
			local tpl = p.attributes.Interior
			if p.kind == "lot" and type(tpl) == "string" and string.sub(tpl, 1, 4) == "frb_" then
				n += 1
				local bath = false
				for _, s in p.parts do
					local a: any = s.attrs or {}
					bath = bath or (s.role == "Room" and InteriorCheck.BATHROOMS[a.RoomKind] == true)
				end
				t.truthy(bath, `{p.id} has a bathroom`)
			end
		end
		t.eq(n, 4)
	end)

	t.test("the walk in and the rooms: EnterCheck, InteriorCheck and the room graph pass on every building", function()
		local e = EnterCheck.run(plans, Height.at)
		t.eq(table.concat(e.failures, " | ", 1, math.min(#e.failures, 8)), "", `{#e.failures} enter failures`)
		t.eq(e.lots, 79)
		local r = InteriorCheck.run(plans)
		print(`      {r.lots} buildings, {r.rooms} rooms, {r.pieces} pieces, {r.lights} lights`)
		t.eq(table.concat(r.failures, " | ", 1, math.min(#r.failures, 8)), "", `{#r.failures} interior failures`)
		t.eq(r.lots, 79)
		for _, p in fitted do
			t.eq(p.attributes.FurnishUnreached, 0, p.id)
			local nav = nil
			for _, s in p.inside.parts do
				if s.name == "Nav" then
					nav = s
				end
			end
			t.truthy(nav ~= nil, `{p.id} has its nav anchor`)
			t.eq((nav :: any).attrs.NavUnreached, 0, `{p.id}: every room-graph node is reached`)
		end
	end)

	t.test("the part budget: the town under 27,000; the insides baked apart, a few hundred parts each", function()
		local town = 0
		for _, p in plans do
			town += #p.parts
		end
		local f = Factory.new({
			Instance = roblox.Instance,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			UDim2 = roblox.UDim2,
			ColorSequence = roblox.ColorSequence,
		})
		local folder = Bake.interiors(plans, data.lots, f)
		local sizes: { number } = {}
		for _, m in folder:GetChildren() do
			table.insert(sizes, #m:GetChildren())
		end
		table.sort(sizes, function(a, b)
			return a > b
		end)
		local worst = 0
		for k = 1, InteriorView.MAX do
			worst += sizes[k] or 0
		end
		print(
			`      town {town} parts; {folder:GetAttribute("Lots")} insides, {folder:GetAttribute("PartCount")} parts (largest {sizes[1]}, the {InteriorView.MAX} largest at once {worst})`
		)
		t.truthy(town <= 27000, `town {town} parts`)
		-- (72 fitted-out buildings, and the condominium's three storeys)
		t.eq(folder:GetAttribute("Lots"), 75)
		t.truthy(sizes[1] <= 1400, `largest inside {sizes[1]} parts`)
		t.truthy(worst <= 3200, `the {InteriorView.MAX} largest insides at once: {worst} parts`)
	end)

	t.test("the condominium: three storeys up its stairs, four apartments a storey, each with its bathroom", function()
		local condo = byId.outer_condo_hazel_court
		t.truthy(condo ~= nil, "the condominium is in the town")
		t.eq(condo.attributes.LotType, "condo")
		t.eq(condo.attributes.Enterable, true)
		t.eq(condo.attributes.Storeys, 3)
		t.truthy((condo.attributes.StoreyH :: number) >= 11.5, "a storey is a room and a slab high")
		local w = Spec.whole(condo)
		-- every room is walked to from the street, up the stairs (EnterCheck reaches a room on its own storey)
		local e = EnterCheck.lot(condo, Height.at)
		t.eq(table.concat(e.failures, " | "), "")
		t.eq(e.rooms, 51) -- 3 x (the hall and 4 x 4 rooms)
		-- each apartment: living room, kitchen, bedroom and a shower room with its toilet, basin and shower
		local apartments: { [string]: { [string]: boolean } } = {}
		local roomKind: { [string]: string } = {}
		for _, s in w.parts do
			local a: any = s.attrs or {}
			if s.role == "Room" then
				roomKind[a.RoomId] = a.RoomKind
				local apt = string.match(a.RoomId, "^(s%d_a%d)_")
				if apt then
					apartments[apt] = apartments[apt] or {}
					apartments[apt][a.RoomKind] = true
				end
			end
		end
		local fixtures: { [string]: { [string]: boolean } } = {}
		for _, s in w.parts do
			local a: any = s.attrs or {}
			if a.Kit and a.Room and InteriorCheck.BATHROOMS[roomKind[a.Room] or ""] then
				fixtures[a.Room] = fixtures[a.Room] or {}
				fixtures[a.Room][a.Kit] = true
			end
		end
		local n = 0
		for apt, kinds in apartments do
			n += 1
			for _, k in { "living_small", "kitchen_small", "bedroom", "shower" } do
				t.truthy(kinds[k], `{apt} has its {k}`)
			end
			local f = fixtures[apt .. "_bath"] or {}
			t.truthy(f.toilet and f.basin and (f.shower or f.bathtub), `{apt}: toilet, basin and shower`)
		end
		t.eq(n, 12)
		-- the lobby's mailboxes, and a flight of stairs to each storey above, every step one a body takes
		local mail, treads = false, 0
		for _, s in w.parts do
			local a: any = s.attrs or {}
			mail = mail or (a.Kit == "mailboxes" and a.Room == "s1_hall")
			if s.role == "Stair" then
				treads += 1
				t.truthy(s.canCollide and s.inside ~= true, `{s.name} is the town's and collides`)
			end
		end
		t.truthy(mail, "the lobby has the mailboxes")
		t.truthy(treads >= 2 * 16, `{treads} treads`)
		t.truthy((condo.attributes.StoreyH :: number) / (treads / 2 + 1) <= EnterCheck.STEP, "each step under STEP")
		-- baked one storey a Model, each under 800 parts, with its band of heights
		local f = Factory.new({
			Instance = roblox.Instance,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			UDim2 = roblox.UDim2,
			ColorSequence = roblox.ColorSequence,
		})
		local folder = Bake.interiors({ condo }, data.lots, f)
		local models = folder:GetChildren()
		t.eq(#models, 3)
		for _, m in models do
			local k = m:GetAttribute("Storey")
			t.eq(m.Name, `outer_condo_hazel_court_F{k}`)
			t.truthy(#m:GetChildren() <= 800, `storey {k}: {#m:GetChildren()} parts`)
			t.truthy(m:GetAttribute("Y1") > m:GetAttribute("Y0"), `storey {k} has its heights`)
		end
		print(`      the condominium: {#condo.parts} town parts, {#condo.inside.parts} inside ({treads} treads)`)
	end)

	t.test("a laptop on the bedside table in every bedroom of the map: open, lit, four parts", function()
		local bedrooms, laptops = 0, 0
		for _, p in plans do
			if p.kind == "lot" and p.attributes.Enterable == true then
				local w = Spec.whole(p)
				local byName: { [string]: Spec.PartSpec } = {}
				for _, s in w.parts do
					byName[s.name] = s
				end
				for _, s in w.parts do
					local a: any = s.attrs or {}
					if s.role == "Room" and a.RoomKind == "bedroom" then
						bedrooms += 1
						local ok = false
						for _, r in w.parts do
							local ra: any = r.attrs or {}
							if ra.Kit == "nightstand" and ra.Room == a.RoomId and ra.Laptop == true then
								local screen = byName[r.name .. "_LaptopScreen"]
								local n = 0
								for _, part in { "LaptopBase", "LaptopKeys", "LaptopLid", "LaptopScreen" } do
									if byName[r.name .. "_" .. part] then
										n += 1
									end
								end
								ok = ok or (screen ~= nil and screen.material == "Neon" and n == 4)
							end
						end
						t.truthy(ok, `{p.id}: the bedroom {a.RoomId} has its laptop`)
						if ok then
							laptops += 1
						end
					end
				end
			end
		end
		print(`      {bedrooms} bedrooms, {laptops} laptops`)
		t.truthy(bedrooms >= 50, `{bedrooms} bedrooms`)
		t.eq(laptops, bedrooms)
	end)

	t.test("the insides collide only where no body can stand, and nothing that collides blocks a doorway", function()
		for _, p in fitted do
			local doors = {}
			for _, s in Spec.whole(p).parts do
				if s.role == "Door" then
					table.insert(doors, s)
				end
			end
			for _, s in p.inside.parts do
				local collides = s.canCollide and Bake.INTERIOR_COLLIDES[s.role or ""] == true
				if collides then
					local x0, x1, y0, y1, z0, z1 = Geometry.aabb(s :: any)
					for _, d in doors do
						local a0, a1, b0, b1, c0, c1 = Geometry.aabb(d :: any)
						local over = math.min(x1, a1) - math.max(x0, a0) > 0.05
							and math.min(y1, b1) - math.max(y0, b0) > 0.05
							and math.min(z1, c1) - math.max(z0, c0) > 0.05
						t.falsy(over, `{p.id}: {s.name} stands in the doorway of {d.name}`)
					end
				end
			end
			-- the shell keeps the floor, the outer walls and the street door; the inside has none of them
			local floor, front = false, false
			for _, s in p.parts do
				floor = floor or s.name == "Floor"
				front = front or s.name == "Door_front"
			end
			t.truthy(floor and front, `{p.id}: the shell has the floor and the street door`)
			for _, s in p.inside.parts do
				t.truthy(s.name ~= "Floor" and string.sub(s.name, 1, 4) ~= "Wall", `{p.id}: {s.name} is the shell's`)
			end
		end
	end)

	t.test("the view: the MAX nearest within NEAR are built, kept to FAR, one let go when another is nearer", function()
		local entries = {}
		for i = 1, 6 do
			table.insert(entries, { id = `b{i}`, x = i * 100, z = 0, hw = 10, hd = 10, template = nil })
		end
		local C = { NEAR = 120, FAR = 150, MAX = 2 }
		local add, drop = InteriorView.choose(entries, 100, 0, {}, C)
		t.deepEq(add, { "b1", "b2" })
		t.deepEq(drop, {})
		-- from x = 50 b2 is 140 away: past NEAR but within FAR, so it stays
		add, drop = InteriorView.choose(entries, 50, 0, { b1 = true, b2 = true }, C)
		t.deepEq(add, {})
		t.deepEq(drop, {})
		-- from x = 0 it is 190 away: let go
		add, drop = InteriorView.choose(entries, 0, 0, { b1 = true, b2 = true }, C)
		t.deepEq(drop, { "b2" })
		-- far from everything: all let go
		add, drop = InteriorView.choose(entries, -500, 0, { b1 = true, b2 = true }, C)
		t.deepEq(drop, { "b1", "b2" })
		-- between NEAR and FAR a building is kept but not built
		add = InteriorView.choose(entries, -45, 0, {}, C)
		t.deepEq(add, {})
		add = InteriorView.choose(entries, -30, 0, {}, C)
		t.deepEq(add, { "b1" })
		-- never more than MAX, the nearest first
		add = InteriorView.choose(entries, 350, 0, {}, C)
		t.deepEq(add, { "b3", "b4" })
		t.near(InteriorView.distance(entries[1], 100, 5), 0, 1e-9, "inside the footprint")
		-- a storey (the condominium): VERT studs a stud of height away from its band
		local storey = { id = "c_F2", x = 0, z = 0, hw = 10, hd = 10, template = nil, y0 = 20, y1 = 32 }
		t.near(InteriorView.distance(storey, 0, 0, 25), 0, 1e-9, "on the storey")
		t.near(InteriorView.distance(storey, 0, 0, 10), 10 * InteriorView.VERT, 1e-9, "under it")
		t.near(InteriorView.distance(storey, 0, 0), 0, 1e-9, "no height: the footprint alone")
		add = InteriorView.choose({ storey }, 0, 0, {}, C, 5)
		t.deepEq(add, {}, "from the street the storey above is out of reach")
		add = InteriorView.choose({ storey }, 0, 0, {}, C, 24)
		t.deepEq(add, { "c_F2" })
	end)
end
