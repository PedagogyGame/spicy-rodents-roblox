--!strict
-- The gopher burrows' own bake (BRIEF_ADDENDUM D53; tools/bake/burrows/Build into build/Burrows.rbxm, Workspace.Burrows)
-- and what the clients draw from it (Client/World/BurrowArt, Client/World/GopherView).
--   the parts: a few hundred (the town bake is at its 27,000: this is a bake of its own, one Model a network, streamed
--   atomically); the lining opaque and colliding in the bake (the tunnel camera's rays stop on it: CameraRig skips
--   parts at Transparency 1), earth coloured; the glows invisible, not colliding, their lights off in the bake
--   the art: one slot a piece, each naming its module and its uploaded Model's id (data/art/burrow_modules.json:
--   every one moderated Approved), its pivot the piece's floor centre and yaw; the gopher's rig named the same way
--   the drawing's budget: anywhere along any run the inside window draws at most BurrowArt.C.budgetTris triangles; the
--   mounds within BurrowArt.C.surfaceRadius of any point are a few thousand each; the gophers drawn at once at most
--   GopherView.C.maxDrawn x the rig's triangles
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local BurrowLayout = require("@shared/World/BurrowLayout")
local Data = require("@shared/Data")
local BurrowArt = require("@client/World/BurrowArt")
local GopherView = require("@client/World/GopherView")
local Build = require("../../tools/bake/burrows/Build")

local PARTS_BUDGET = 900 -- the whole burrow bake
local NETWORK_BUDGET = 220 -- one network's Model

return function(t)
	local layout = BurrowLayout.default() :: BurrowLayout.Layout
	local art = serde.decode("json", fs.readFile("data/art/burrow_modules.json"))
	local root, report = Build.build(roblox, layout, art)

	t.test("the parts: a few hundred, one atomic Model a network, the lining opaque and colliding", function()
		print(`      burrow bake: {report.parts} parts, {report.slots} art slots, {report.lights} glows`)
		t.truthy(report.parts <= PARTS_BUDGET, `{report.parts} parts (budget {PARTS_BUDGET})`)
		local nets = 0
		for _, net in root:GetChildren() do
			if not net:IsA("Model") then
				continue
			end
			nets += 1
			t.eq(net.ModelStreamingMode, roblox.Enum.ModelStreamingMode.Atomic, `{net.Name}: streamed whole`)
			t.truthy(type(net:GetAttribute("Space")) == "string", `{net.Name}: its space`)
			local parts = 0
			for _, d in net:GetDescendants() do
				if d:IsA("BasePart") then
					parts += 1
				end
			end
			t.truthy(parts <= NETWORK_BUDGET, `{net.Name}: {parts} parts`)
			for _, p in (net:FindFirstChild("Lining") :: any):GetChildren() do
				t.eq(p.Transparency, 0, `{p.Name}: opaque in the bake`)
				t.truthy(p.CanCollide and p.CanQuery, `{p.Name}: the body and the camera meet it`)
				t.eq(p.Anchored, true)
			end
			for _, p in (net:FindFirstChild("Lights") :: any):GetChildren() do
				t.eq(p.Transparency, 1, `{p.Name}: an invisible glow`)
				t.falsy(p.CanCollide or p.CanQuery, `{p.Name}: nothing meets it`)
				local l = p:FindFirstChildWhichIsA("PointLight")
				t.truthy(l ~= nil and l.Enabled == false, `{p.Name}: off in the bake (BurrowAmbience lights it)`)
			end
		end
		t.eq(nets, #layout.networks)
		t.eq(report.slots, #layout.pieces)
	end)

	t.test("the art: a slot a piece with its uploaded Model, the gopher's rig named, every upload Approved", function()
		local byPiece: { [string]: BurrowLayout.Piece } = {}
		for _, p in layout.pieces do
			byPiece[p.id] = p
		end
		local n = 0
		for _, d in root:GetDescendants() do
			local module = d:GetAttribute("ArtModule")
			if d.Name == "GopherArt" then
				continue
			end
			if type(module) == "string" then
				n += 1
				local entry = art.modules[module]
				t.truthy(entry ~= nil, `{d.Name}: {module} is in the manifest`)
				t.eq(d:GetAttribute("ArtAsset"), tostring(entry.assetId))
				t.eq(entry.moderation, "Approved", `{module}: moderated`)
				local p = byPiece[d:GetAttribute("Piece")] :: BurrowLayout.Piece
				local pivot = d:GetAttribute("ArtPivot")
				t.near(pivot.Position.X, p.frame[1], 1e-3)
				t.near(pivot.Position.Y, p.frame[2], 1e-3)
				t.near(pivot.Position.Z, p.frame[3], 1e-3)
				t.truthy(type(d:GetAttribute("ArtCheck")) == "string", `{d.Name}: a check mesh`)
				t.truthy((d:GetAttribute("ArtTris") :: number) > 0)
			end
		end
		t.eq(n, #layout.pieces)
		local g = root:FindFirstChild("GopherArt")
		t.truthy(g ~= nil, "Workspace.Burrows.GopherArt")
		t.eq(g:GetAttribute("ArtAsset"), tostring(art.gopher.assetId))
		t.eq(art.gopher.moderation, "Approved")
	end)

	t.test("the drawing's budget: the inside window, the mounds, the gophers", function()
		local slots: { BurrowArt.Slot } = {}
		for _, d in root:GetDescendants() do
			local module = d:GetAttribute("ArtModule")
			if type(module) == "string" and d.Name ~= "GopherArt" then
				table.insert(
					slots,
					{
						module = module,
						space = d.Parent.Parent:GetAttribute("Space"),
						pivot = d:GetAttribute("ArtPivot"),
						tris = d:GetAttribute("ArtTris"),
						meshes = d:GetAttribute("ArtMeshes"),
						kind = d:GetAttribute("Kind"),
					} :: any
				)
			end
		end
		local C = BurrowArt.C
		local reg = Data.default():routes()
		local most, mostMounds = 0, 0
		for _, r in layout.routes do
			local route = reg:get(r.id) :: any
			for i = 0, 20 do
				local q = reg:pointAt(route, i / 20)
				local at = roblox.Vector3.new(q.x, q.y, q.z)
				local w = BurrowArt.window(
					slots,
					layout.spaceOf(r.id) :: string,
					at :: any,
					C.radius,
					C.maxSlots,
					C.budgetTris
				)
				local tris = BurrowArt.cost(slots, w)
				most = math.max(most, tris)
				t.truthy(#w >= 1, `{r.id}: some art drawn round the body`)
				local mounds = BurrowArt.cost(slots, BurrowArt.mounds(slots, at :: any, C.surfaceRadius))
				mostMounds = math.max(mostMounds, mounds)
			end
		end
		t.truthy(most <= C.budgetTris, `the inside window: {most} triangles`)
		local gophers = GopherView.C.maxDrawn * art.gopher.tris
		print(`      the most drawn: {most} triangles inside, {mostMounds} of mounds near, gophers at most {gophers}`)
		t.truthy(mostMounds <= 40000, "the mounds near any point")
		t.truthy(gophers <= 160000, "the gophers drawn at once")
	end)
end
