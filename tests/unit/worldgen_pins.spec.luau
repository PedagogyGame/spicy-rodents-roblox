--!strict
-- WorldGen pins for the buildings and interiors art pass: decoration may be added freely, but it must
-- leave everything a body or a route stands on exactly where it was. These tests freeze, with their own
-- serialisation (independent of Bake.serialize, whose format may grow):
--   * the Skyline and street lamps, the route props (trees, poles, wires, pipes, fences) and the roads;
--   * the collidable massing of every lot (bodies, walls, roofs, floors, foundations; not furniture,
--     stations, shelves, ceilings or door steps, which are new interior and entrance pieces);
--   * the first part of every lot plan (its PrimaryPart and the reference of DoorReach and Skyline);
-- and they hold the rules that keep the engine bake identical to the Lune bake and the server's ground
-- rays honest: balls are uniform, cylinders round, and anything that overhangs a building without
-- colliding takes no queries.
-- A legitimate change to roads, props, lamps or massing by another track will fail here: re-pin the
-- value on purpose, in the same commit, and say why.
local Bake = require("@worldgen/Bake")
local Geometry = require("@worldgen/Geometry")

local function line(id: string, s: any): string
	return string.format(
		"%s/%s|%.3f|%.3f|%.3f|%.3f|%.3f|%.3f|%.4f|%.4f",
		id,
		s.name,
		s.cx,
		s.cy,
		s.cz,
		s.sx,
		s.sy,
		s.sz,
		s.yaw,
		s.pitch
	)
end

local function look(s: any): string
	return string.format(
		"|%.4f|%d,%d,%d|%s|%s|%.2f|%s",
		s.roll or 0,
		s.color[1],
		s.color[2],
		s.color[3],
		s.material,
		tostring(s.canCollide),
		s.transparency,
		s.shape or ""
	)
end

-- interior and entrance pieces the art pass adds on purpose
local NEW_ROLES = { Furniture = true, Station = true, Shelf = true, Ceiling = true, Step = true }

return function(t)
	local data = Bake.data()
	local plans = Bake.plans(data)

	t.test("pin: the Skyline, street lamps, route props and roads are untouched by decoration", function()
		local sky: { string } = {}
		local props: { string } = {}
		local lamps = 0
		for _, p in plans do
			if p.kind == "skyline" or p.kind == "lamps" then
				for _, s in p.parts do
					table.insert(sky, line(p.id, s) .. look(s))
				end
				if p.kind == "lamps" then
					lamps += #p.parts
				end
			elseif p.kind == "props" or p.kind == "road" then
				for _, s in p.parts do
					table.insert(props, line(p.id, s) .. look(s))
				end
			end
		end
		-- 399 since 2026-11-22 (was 390): D29 joined the streets that stopped in the grass to the roads they lead to
		-- (data/authored/town/roads.json), and the lamp plan lights the new stretches as it lights the rest
		t.eq(lamps, 399)
		-- re-pinned 2026-11-11: roads now roll with the ground across their width (World/RoadSurface, so
		-- cars stand on the drawn asphalt), and the street lamps beside them stand on that surface; and again
		-- the same day: the radio mast and the cell tower are a mast and a pole (Builders/Fixtures), so
		-- the far skyline's two towers are slim; re-pinned 2026-11-18: the hollow log lot is an invisible marker
		-- (Server/World/HollowShell draws the log), so its far massing box is its sunk foundation only; re-pinned
		-- 2026-11-30: the condominium's far massing box (owner D45, Builders/Condo; no lamp moved); re-pinned 2026-12-17:
		-- the coin fountain's box is its basin water (D54, WorldGen/Plan), so its far massing box takes the water's
		-- colour (nothing moved; no lamp changed)
		t.eq(Bake.fnv(table.concat(sky, "\n")), "41128122cdd5f858", "Skyline or lamps moved: re-pin only on purpose")
		-- re-pinned 2026-11-11: the police station stands on a level site (World/Height.SITES), which
		-- flattened the one segment of its slab road that tilted (rd_114_police_slab Seg003)
		-- re-pinned 2026-11-21: the trees' leaf sprays are baked leaf green, not the importer's grey (owner: "make sure
		-- they eventually populate as being green on the leaves, each tree": the part colour shows until the map arrives)
		-- re-pinned 2026-11-22: D29 joined streets that stopped short and trimmed strips that lay on others
		-- re-pinned 2026-11-22: D32 tree shapes (data/tree_shapes.json): grown boughs on ten trees, three planted trees,
		-- and the invisible bark proxies under a tree mesh in pieces of up to 24 studs (Builders/Trees.PROXY_PIECE)
		-- re-pinned 2026-11-30: the storage units stand on a level site (owner D44: an inside for every building;
		-- World/Height.SITES), which flattened five segments of their slab road by up to 0.1 st
		-- re-pinned 2026-12-17: the core back-yard pool's glass plate no longer covers its whole lot (D54: the plate is
		-- the pool's water now, World/WaterSpots), so the yard fence across that lot (Fence_13 Panel_1) stands on the
		-- ground, 0.11 st lower, instead of on the plate
		-- re-pinned 2026-12-19: D56 tree fixes (data/tree_fit.json): 45 harvested boughs raised to where they come out of
		-- the bark and 23 dropped, so the invisible bark proxies along them moved or went (no road, lamp or skyline moved)
		t.eq(
			Bake.fnv(table.concat(props, "\n")),
			"db6d236d651b341b",
			"props or roads moved: re-pin only on purpose (D41: the start tree keeps 5 boughs)"
		)
	end)

	t.test("pin: the collidable massing of every lot and its first part are exactly as before", function()
		local lines: { string } = {}
		local firsts: { string } = {}
		for _, p in plans do
			if p.kind == "lot" then
				table.insert(firsts, p.id .. ":" .. p.parts[1].name)
				for _, s in p.parts do
					if s.canCollide and not NEW_ROLES[s.role or ""] then
						table.insert(lines, line(p.id, s))
					end
				end
			end
		end
		-- 817 since 2026-11-11 (was 854): the 37 door leaves of the six enterable buildings no longer
		-- collide (Builders/Shell: a doorway is an opening; the leaf is an auto door)
		-- re-pinned 2026-11-11: the pergolas, doghouses, market stalls, gazebo and towers have shapes of
		-- their own (Builders/Fixtures) in place of one block each
		-- 881 since 2026-11-18: the hollow log lot's greybox no longer collides (the log's own boards do: HollowShell)
		-- 1267 since 2026-11-30 (owner D44, Builders/Fitout): every building without an inside became an enterable
		-- shell (floor, walls with the street door's opening, a flat roof slab or its gable), the three FRB homes'
		-- bathrooms added partitions, and the storage units' slab road was levelled with their site
		-- 1319 since 2026-11-30 (owner D45): the condominium's shell (walls, roof plates, the upper storeys' slabs and the
		-- stairs' treads, Builders/Condo); nothing else moved
		t.eq(#lines, 1319, "collidable massing parts")
		-- re-pinned 2026-11-11: 16 front door leaves moved up to the ground on their lot's uphill side
		-- (Building.door; they stood 0.3 to 3.6 st under the grass), and the 37 leaves above left the
		-- list. Nothing else moved.
		-- re-pinned 2026-11-18: the hollow log lot's greybox left the list (it no longer collides)
		-- re-pinned 2026-11-30: the condominium's lines added (owner D45); without them the hash is as it was
		-- re-pinned 2026-12-17 (owner D52 flicker): the stone bridge's dark voussoirs stand 0.3 proud of the light ones
		-- (they were flush) and its spandrels 0.2 behind the arch faces; nothing else moved
		t.eq(Bake.fnv(table.concat(lines, "\n")), "538505a0e45e4ef2", "massing moved: re-pin only on purpose")
		-- re-pinned 2026-11-30: the condominium (owner D45) starts with its Floor too
		t.eq(
			Bake.fnv(table.concat(firsts, "\n")),
			"5a1bc6b0a6517082",
			"a lot's first part changed (D44: a fitted-out shell starts with its Floor)"
		)
	end)

	t.test("engine parity: every Ball is uniform and every Cylinder is round", function()
		local bad: { string } = {}
		local balls, cylinders = 0, 0
		for _, p in plans do
			for _, s in p.parts do
				if s.shape == "Ball" then
					balls += 1
					if math.abs(s.sx - s.sy) > 1e-9 or math.abs(s.sy - s.sz) > 1e-9 then
						table.insert(bad, `{p.id}.{s.name}`)
					end
				elseif s.shape == "Cylinder" then
					cylinders += 1
					if math.abs(s.sy - s.sz) > 1e-9 then
						table.insert(bad, `{p.id}.{s.name}`)
					end
				end
			end
		end
		t.truthy(balls >= 100 and cylinders >= 1000, `{balls} balls, {cylinders} cylinders`)
		t.eq(table.concat(bad, ", ", 1, math.min(#bad, 8)), "", `{#bad} shapes the engine would resize`)
	end)

	-- The server seats bodies and vehicles with a ray from the sky that stops at any part taking queries
	-- (Boot/Game groundY, Actors/DeviceService): an awning or an eave over a sidewalk must not catch it.
	t.test("overhangs: decoration standing out from a building without colliding takes no queries", function()
		local bad: { string } = {}
		local checked = 0
		for _, p in plans do
			if p.kind == "lot" and p.category == "building" then
				local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
				for _, s in p.parts do
					if s.canCollide and s.role ~= "Step" then
						local a0, a1, _, _, c0, c1 = Geometry.aabb(s)
						x0, x1, z0, z1 = math.min(x0, a0), math.max(x1, a1), math.min(z0, c0), math.max(z1, c1)
					end
				end
				for _, s in p.parts do
					if not s.canCollide and s.transparency < 1 and s.role ~= "Pad" then
						local a0, a1, _, _, c0, c1 = Geometry.aabb(s)
						local out = math.max(x0 - a0, a1 - x1, z0 - c0, c1 - z1)
						if out > 0.5 then
							checked += 1
							if s.canQuery ~= false then
								table.insert(bad, `{p.id}.{s.name}`)
							end
						end
					end
				end
			end
		end
		print(`      {checked} overhanging decoration parts`)
		t.eq(table.concat(bad, ", ", 1, math.min(#bad, 8)), "", `{#bad} overhangs a ground ray would land on`)
	end)
end
