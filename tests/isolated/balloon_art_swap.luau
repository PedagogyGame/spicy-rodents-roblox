--!strict
-- tests/isolated/balloon_art_swap.luau: cases for tests/unit/balloon_art_swap.spec.luau, run in their own Lune
-- process (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Server/Assets/BalloonArt: swap() and start() against a fake loader.
-- Interface: return function(t) (the spec shape)
local BalloonArt = require("@server/Assets/BalloonArt")
local FakeEngine = require("@tests/lib/FakeEngine")
local roblox = require("@lune/roblox")

local CF = roblox.CFrame
local V3 = roblox.Vector3

local function part(class: string, name: string, cf: any, parent: any): any
	local p = FakeEngine.new(class, name)
	rawset(p, "CFrame", cf)
	rawset(p, "Size", V3.new(1, 1, 1))
	p.Anchored = true
	p.CanCollide = false
	p.Transparency = 0
	p.CastShadow = true
	p.Parent = parent
	return p
end

local PIECES = {
	{ name = "envelope", collision = "Hull" },
	{ name = "basket", collision = "Default" },
	{ name = "flame", collision = "none" },
}

-- a baked balloon template (pieces tagged Piece; the flame named Flame with its Glow) and its uploaded Model
local function baked(parent: any): any
	local m = FakeEngine.model("BalloonTemplate", CF.new(), parent)
	for _, piece in PIECES do
		local p = part("MeshPart", if piece.name == "flame" then "Flame" else piece.name, CF.new(0, 5, 0), m)
		p:SetAttribute("Piece", piece.name)
		p:SetAttribute("Collide", piece.collision ~= "none")
		p:SetAttribute("Group", if piece.name == "envelope" then "envelope" else "basket")
		if piece.name == "flame" then
			p.Transparency = 1
			local glow = FakeEngine.new("PointLight", "Glow")
			glow.Parent = p
		end
	end
	return m
end

local function uploaded(): any
	local asset = FakeEngine.new("Model", "Asset")
	for _, piece in PIECES do
		local p = part("MeshPart", piece.name, CF.new(100, 100, 100), asset)
		p.CanCollide = true -- (the uploaded Models are all Default: everything collides)
		p:SetAttribute("Uploaded", true)
	end
	return asset
end

return function(t)
	t.test(
		"swap: in place, the baked part's frame, attributes and children; a template collides with nothing",
		function()
			FakeEngine.with(function()
				local folder = FakeEngine.new("Folder", "Balloon")
				local m = baked(folder)
				local n = BalloonArt.swap(m, uploaded(), PIECES, true)
				t.eq(n, 3)
				for _, name in { "envelope", "basket", "Flame" } do
					local p = m:FindFirstChild(name)
					t.truthy(p ~= nil, name)
					t.eq(p:GetAttribute("Uploaded"), true)
					t.eq(p.CFrame.Position.Y, 5)
					t.eq(p.CanCollide, false)
					t.eq(p.CanTouch, false)
					t.truthy(p:GetAttribute("Group") ~= nil)
				end
				local flame = m:FindFirstChild("Flame")
				t.eq(flame.Material, Enum.Material.Neon)
				t.eq(flame.Transparency, 1)
				t.truthy(flame:FindFirstChild("Glow") ~= nil)
				t.eq(m:FindFirstChild("basket"):GetAttribute("Collide"), true)
			end)
		end
	)

	t.test("swap: a tree's colliding piece collides once swapped and its stand-in collider goes", function()
		FakeEngine.with(function()
			local tree = FakeEngine.model("WildTree_wild_a", CF.new(), nil)
			local trunk = part("MeshPart", "Trunk", CF.new(0, 50, 0), tree)
			trunk:SetAttribute("Piece", "Trunk")
			local limb = part("MeshPart", "Limbs", CF.new(0, 80, 0), tree)
			limb:SetAttribute("Piece", "Limbs")
			local collider = part("Part", "TrunkCollider", CF.new(0, 50, 0), tree)
			collider.CanCollide = true
			local asset = FakeEngine.new("Model", "Asset")
			part("MeshPart", "Trunk", CF.new(), asset).CanCollide = true
			part("MeshPart", "Limbs", CF.new(), asset).CanCollide = true
			local n = BalloonArt.swap(
				tree,
				asset,
				{ { name = "Trunk", collision = "Default" }, { name = "Limbs", collision = "none" } },
				false
			)
			t.eq(n, 2)
			t.eq(tree:FindFirstChild("Trunk").CanCollide, true)
			t.eq(tree:FindFirstChild("Limbs").CanCollide, false)
			t.eq(tree:FindFirstChild("TrunkCollider"), nil)
		end)
	end)

	t.test(
		"start: the balloon's template swapped and marked for the clients; a Model that fails keeps the bake",
		function()
			FakeEngine.with(function()
				local folder = FakeEngine.new("Folder", "Balloon")
				local m = baked(folder)
				local loads = 0
				local done = BalloonArt.start(folder, {
					load = function(id: number): any
						loads += 1
						if loads == 1 then
							return uploaded()
						end
						error("no such asset " .. id)
					end,
				})
				t.truthy(done.balloon >= 1)
				t.eq(m:GetAttribute("ArtSwapped"), done.balloon)
				-- the failing loads (trees, bird: no baked models here anyway) left everything else alone
				t.eq(done.bird, 0)
			end)
		end
	)
end
