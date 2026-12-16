--!strict
-- The far view from the hot air balloon (BRIEF_ADDENDUM D48 amendment: "full distance will need to be rendered
-- carefully, including sunsets and sunrises, etc, rolling hills distances, not drawn yet"): World/FarHills and what
-- tools/bake/backdrop draws from it.
--   * the hills start exactly on the land mesh's outer nodes and their triangulation has no gap, no fold and no
--     T-junction (every inner edge shared by two triangles); heights stay within their limits, the crest rows rise
--     outward and the rim stands above every eye in the balloon's cruise band;
--   * the underlay stays under the town's terrain and under the storm drains' carves (and any baked TerrainCarve);
--   * the ocean reaches 30 km past the town on every sea side;
--   * the baked parts: every Hills, Underlay and Ocean part within 2048 st, anchored, no collision, query, touch or
--     shadow, inside Persistent models; the far lights carry their glows; the part count stays modest;
--   * street level is unchanged: the lighting state at every keyed hour equals tests/golden/sky_street_level.json
--     (made from w0-foundation's World/SkyKeys before D48), and no fog card fades for an eye at or below its top.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Height = require("@shared/World/Height")
local Backdrop = require("@shared/World/Backdrop")
local FarHills = require("@shared/World/FarHills")
local SewerLayout = require("@shared/World/SewerLayout")
local SkyKeys = require("@shared/World/SkyKeys")
local Sky = require("@client/World/Sky")

local BEFORE_PARTS = 3736 -- build/Backdrop.rbxm before D48 (w0-foundation 2a1e8b73)

return function(t)
	local ext = require("../../generated/TerrainExtensions") :: any
	local function case(name: string, fn: () -> ())
		t.test(name, function()
			Height.configure(ext)
			Backdrop.reset()
			local ok, err = pcall(fn)
			Backdrop.reset()
			Height.configure(nil)
			if not ok then
				error(err, 0)
			end
		end)
	end

	case("hills: ring 0 is the land mesh's own outer nodes (positions and heights)", function()
		local m = Backdrop.mesh()
		local r0 = FarHills.rings()[1]
		local onEdge = 0
		for _, n in r0.nodes do
			local i = table.find(m.xs, n.x)
			local k = table.find(m.zs, n.z)
			t.truthy(i ~= nil and k ~= nil, `ring 0 node ({n.x}, {n.z}) is a mesh node`)
			if i and k then
				t.truthy(i == 1 or i == #m.xs or k == 1, "on the outer boundary")
				t.eq(n.y, m.h[i][k], `height at ({n.x}, {n.z})`)
				onEdge += 1
			end
		end
		-- every outer boundary node of the mesh is in ring 0
		t.eq(onEdge, (#m.zs - 1) * 2 + #m.xs)
	end)

	case("hills: no gap, no fold, no T-junction; the open edges are the mesh join, the rim and the coast", function()
		local hm = FarHills.mesh()
		local rings = FarHills.rings()
		local ringOf: { number } = {}
		local first: { [number]: boolean } = {}
		local last: { [number]: boolean } = {}
		local idx = 0
		for k, r in rings do
			for j = 1, #r.nodes do
				idx += 1
				ringOf[idx] = k
				if j == 1 then
					first[idx] = true
				elseif j == #r.nodes then
					last[idx] = true
				end
			end
		end
		local edges: { [string]: number } = {}
		local sign = 0
		for _, tr in hm.tris do
			local a, b, c = hm.verts[tr.a], hm.verts[tr.b], hm.verts[tr.c]
			local area = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
			t.truthy(math.abs(area) > 1, "no sliver")
			local s = if area > 0 then 1 else -1
			if sign == 0 then
				sign = s
			end
			t.eq(s, sign, "every triangle turns the same way: no fold or overlap")
			for _, e in { { tr.a, tr.b }, { tr.b, tr.c }, { tr.c, tr.a } } do
				local key = `{math.min(e[1], e[2])}:{math.max(e[1], e[2])}`
				edges[key] = (edges[key] or 0) + 1
			end
		end
		local rim = #rings
		local bad = {}
		for key, n in edges do
			local a = tonumber(string.match(key, "^(%d+)")) :: number
			local b = tonumber(string.match(key, ":(%d+)$")) :: number
			if n > 2 then
				table.insert(bad, `{key} used {n} times`)
			elseif n == 1 then
				local ra, rb = ringOf[a], ringOf[b]
				local open = (ra == 1 and rb == 1) -- the join with the land mesh (its own edges)
					or (ra == rim and rb == rim) -- the rim's crest line
					or (first[a] and first[b]) -- the west coast end
					or (last[a] and last[b]) -- the east coast end
				if not open then
					table.insert(bad, `open edge {key} (rings {ra}, {rb})`)
				end
			end
		end
		t.eq(#bad, 0, table.concat(bad, "; "))
		-- each zipper strip uses every node of both rings it joins
		local used: { [number]: boolean } = {}
		for _, tr in hm.tris do
			used[tr.a], used[tr.b], used[tr.c] = true, true, true
		end
		t.eq(#hm.verts, idx)
		for i = 1, idx do
			t.truthy(used[i], `node {i} in a triangle`)
		end
	end)

	case("hills: heights within limits; the crest rows rise outward; the rim above every balloon eye", function()
		local rings = FarHills.rings()
		local means: { number } = {}
		for k = 2, #rings do
			local r, sum, n = rings[k], 0, 0
			for _, node in r.nodes do
				t.truthy(node.y >= Backdrop.SEA_Y - 20 and node.y <= 700, `ring {k - 1} height {node.y}`)
				if node.z < 1000 then
					sum += node.y
					n += 1
				end
			end
			means[k - 1] = sum / n
		end
		for k = 1, #FarHills.RINGS - 2 do
			if FarHills.RINGS[k].crest then
				t.truthy(means[k + 2] > means[k] + 40, `crest row {k + 2} over crest row {k}`)
				t.truthy(means[k] > means[k + 1], `crest row {k} over the valley behind it`)
			end
		end
		-- the rim: every inland crest node at least RIM_MIN (an eye at 300 st sees it above the horizon)
		local rim = rings[#rings]
		local w0, w1 = FarHills.coastShift(#FarHills.RINGS, -1), FarHills.coastShift(#FarHills.RINGS, 1)
		for _, n in rim.nodes do
			if n.z < 1440 + math.min(w0, w1) then
				t.truthy(n.y >= FarHills.RIM_MIN, `rim at ({n.x}, {n.z}) {n.y}`)
			end
		end
		-- no hill above the foothills' crest line where they meet (the hills rise behind, not in front)
		local m = Backdrop.mesh()
		local worst = -math.huge
		for _, n in rings[2].nodes do
			if n.z < 1000 then
				worst = math.max(worst, n.y)
			end
		end
		t.truthy(worst < 200, `the upland behind the foothills stays low ({worst})`)
		t.truthy(m ~= nil)
	end)

	case("hills: surface lookups agree with the nodes; landAt is the mesh inside and the hills outside", function()
		for _, r in FarHills.rings() do
			for j = 1, #r.nodes, 5 do
				local n = r.nodes[j]
				local h = FarHills.heightAt(n.x + 0.01, n.z + 0.01)
				if h then
					t.near(h, n.y, 2, `heightAt near node ({n.x}, {n.z})`)
				end
			end
		end
		t.near(FarHills.landAt(0, -4000), Backdrop.meshHeight(0, -4000), 1e-9)
		t.truthy(FarHills.heightAt(-15000, -3000) ~= nil, "the hills cover the west")
		t.truthy(FarHills.heightAt(700, -15000) ~= nil, "and the south")
		t.truthy(FarHills.heightAt(16000, -3000) ~= nil, "and the east")
	end)

	case("underlay: under the town's terrain everywhere and under every carve", function()
		local carves = {}
		for _, b in (SewerLayout.default() :: any).carveBoxes() do
			table.insert(carves, { x0 = b.x0, x1 = b.x1, y0 = b.y0, z0 = b.z0, z1 = b.z1 })
		end
		-- the baked TerrainCarve folders of the other bakes, where they have been built
		for _, f in fs.readDir("build") do
			if string.sub(f, -5) == ".rbxm" and f ~= "Backdrop.rbxm" and not string.find(f, "test_", 1, true) then
				local ok, roots = pcall(roblox.deserializeModel, fs.readFile(`build/{f}`))
				if ok then
					for _, r in roots do
						for _, d in r:GetDescendants() do
							if d:IsA("BasePart") and d.Parent and d.Parent.Name == "TerrainCarve" then
								local cf, s = d.CFrame, d.Size
								local hx = (
									math.abs(cf.RightVector.X) * s.X
									+ math.abs(cf.UpVector.X) * s.Y
									+ math.abs(cf.LookVector.X) * s.Z
								) / 2
								local hz = (
									math.abs(cf.RightVector.Z) * s.X
									+ math.abs(cf.UpVector.Z) * s.Y
									+ math.abs(cf.LookVector.Z) * s.Z
								) / 2
								local hy = (
									math.abs(cf.RightVector.Y) * s.X
									+ math.abs(cf.UpVector.Y) * s.Y
									+ math.abs(cf.LookVector.Y) * s.Z
								) / 2
								local p = cf.Position
								table.insert(
									carves,
									{ x0 = p.X - hx, x1 = p.X + hx, y0 = p.Y - hy, z0 = p.Z - hz, z1 = p.Z + hz }
								)
							end
						end
					end
				end
			end
		end
		local u = FarHills.underlay(carves)
		local function surf(x: number, z: number): number?
			for _, tr in u.tris do
				local a, b, c = u.verts[tr.a], u.verts[tr.b], u.verts[tr.c]
				local det = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
				local l1 = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / det
				local l2 = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / det
				local l3 = 1 - l1 - l2
				if l1 >= -1e-9 and l2 >= -1e-9 and l3 >= -1e-9 then
					return l1 * a.y + l2 * b.y + l3 * c.y
				end
			end
			return nil
		end
		local c = Backdrop.clamp()
		local worst, n = math.huge, 0
		for x = c.minX - 40, c.maxX + 40, 29 do
			for z = c.minZ - 40, 1760, 29 do
				local h = surf(x, z)
				if h then
					n += 1
					worst = math.min(worst, Backdrop.groundAt(x, z) - h)
				end
			end
		end
		print(`      {n} samples; the underlay at least {string.format("%.2f", worst)} st under the terrain`)
		t.truthy(n > 20000)
		t.truthy(worst >= 2, `clearance {worst}`)
		local cw = math.huge
		for _, b in carves do
			for _, x in { b.x0, (b.x0 + b.x1) / 2, b.x1 } do
				for _, z in { b.z0, (b.z0 + b.z1) / 2, b.z1 } do
					local h = surf(x, z)
					if h then
						cw = math.min(cw, b.y0 - h)
					end
				end
			end
		end
		print(`      {#carves} carves; the underlay at least {string.format("%.2f", cw)} st under their floors`)
		t.truthy(cw >= 2, `carve clearance {cw}`)
	end)

	case("bake: hills, underlay and ocean parts within limits; the sea to 30 km; far lights glow", function()
		local out = "build/test_far_view.rbxm"
		local res = process.exec(
			"lune",
			{ "run", "tools/bake/backdrop.luau", "--out", out, "--report", "build/test_far_view.json" }
		)
		t.truthy(res.ok, res.stderr)
		local report = serde.decode("json", fs.readFile("build/test_far_view.json"))
		local root = roblox.deserializeModel(fs.readFile(out))[1]
		local cl = Backdrop.clamp()
		local counts: { [string]: number } = {}
		local bad: { string } = {}
		local seaMinX, seaMaxX, seaMaxZ = math.huge, -math.huge, -math.huge
		local glows, lights = 0, 0
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				local group = d.Parent and d.Parent.Name or "?"
				local s = d.Size
				if s.X > 2048 or s.Y > 2048 or s.Z > 2048 then
					table.insert(bad, `{group}/{d.Name} size {s}`)
				end
				if group == "Hills" or group == "Underlay" or group == "Ocean" then
					counts[group] = (counts[group] or 0) + 1
					if d.CanCollide or d.CanQuery or d.CanTouch or d.CastShadow or not d.Anchored then
						table.insert(bad, `{group}/{d.Name} flags`)
					end
				end
				if group == "Ocean" then
					local p = d.CFrame.Position
					seaMinX = math.min(seaMinX, p.X - s.X / 2)
					seaMaxX = math.max(seaMaxX, p.X + s.X / 2)
					seaMaxZ = math.max(seaMaxZ, p.Z + s.Z / 2)
				end
				if d:GetAttribute("Blink") or d:GetAttribute("NightLight") or d.Name == "SideLight" then
					lights += 1
					local g = d:FindFirstChildOfClass("BillboardGui")
					if g and g.Name == "Glow" and not g.Enabled and g.LightInfluence == 0 then
						glows += 1
					end
				end
			elseif d:IsA("Model") and d.ModelStreamingMode.Name ~= "Persistent" then
				table.insert(bad, `{d.Name} not Persistent`)
			end
		end
		t.eq(#bad, 0, table.concat(bad, "; "))
		t.truthy((counts.Hills or 0) > 500, "hills drawn")
		t.truthy((counts.Underlay or 0) > 100, "underlay drawn")
		t.truthy(root:FindFirstChild("FarLand") == nil, "the flat far plain is gone")
		t.truthy(seaMinX <= cl.minX - 30000 and seaMaxX >= cl.maxX + 30000, `sea x {seaMinX}..{seaMaxX}`)
		t.truthy(seaMaxZ >= cl.maxZ + 30000, `sea z to {seaMaxZ}`)
		t.eq(glows, lights, "every far light has its glow")
		t.truthy(lights >= 20, `{lights} far lights`)
		-- modest: under +3,000 parts over the backdrop before D48
		local parts = report.parts :: number
		print(`      {parts} parts ({parts - BEFORE_PARTS} over the {BEFORE_PARTS} before D48)`)
		t.truthy(parts - BEFORE_PARTS < 3000, `{parts} parts`)
		fs.removeFile(out)
		fs.removeFile("build/test_far_view.json")
	end)

	case("street level unchanged: the lighting at every keyed hour is the golden from before D48", function()
		local golden = serde.decode("json", fs.readFile("tests/golden/sky_street_level.json"))
		local hours: { [number]: boolean } = {}
		for _, k in SkyKeys.KEYS do
			hours[k.hour] = true
		end
		local keyed = 0
		for _, g in golden do
			local h = g.hour :: number
			local s = SkyKeys.stateAt(h) :: any
			t.near(SkyKeys.clockTimeAt(h), g.clockTime, 1e-12, `clockTime at {h}`)
			for k, v in g do
				if k ~= "hour" and k ~= "clockTime" then
					if type(v) == "table" then
						for ch = 1, 3 do
							t.near(s[k][ch], v[ch], 1e-9, `{k}[{ch}] at {h}`)
						end
					else
						t.near(s[k], v, 1e-12, `{k} at {h}`)
					end
				end
			end
			if hours[h] then
				keyed += 1
			end
		end
		t.eq(keyed, #SkyKeys.KEYS, "every keyed hour is in the golden")
	end)

	case("fog cards: as baked from street level and below their tops; gone seen from well above", function()
		t.eq(Sky.cardFade(120, 248, 900), 0, "the Lookout terrace under a foothill card")
		t.eq(Sky.cardFade(248, 248, 50), 0, "level with the top")
		t.eq(Sky.cardFade(260, 248, 3000), 0, "a hair above, far off")
		t.near(Sky.cardFade(300, 248, 300), 1, 1e-9, "the balloon right over it")
		local prev = 0
		for y = 248, 600, 4 do
			local f = Sky.cardFade(y, 248, 1500)
			t.truthy(f >= prev - 1e-12 and f <= 1, "rises smoothly with height")
			prev = f
		end
		-- every eye at street level (the town's ground plus 130 st, the tallest tree a squirrel climbs) is under
		-- every card's top in the bake
		local res = process.exec("lune", {
			"run",
			"tools/bake/backdrop.luau",
			"--out",
			"build/test_far_cards.rbxm",
			"--report",
			"build/test_far_cards.json",
		})
		t.truthy(res.ok, res.stderr)
		local root = roblox.deserializeModel(fs.readFile("build/test_far_cards.rbxm"))[1]
		local lowest = math.huge
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") and d:FindFirstChildOfClass("SurfaceGui") then
				lowest = math.min(lowest, d.CFrame.Position.Y + d.Size.Y / 2)
			end
		end
		t.truthy(lowest > 115 + 130, `the lowest card top {lowest}`)
		fs.removeFile("build/test_far_cards.rbxm")
		fs.removeFile("build/test_far_cards.json")
	end)
end
