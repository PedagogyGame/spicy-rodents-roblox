--!strict
-- The cross-model flicker scan (tools/review/ZFight, owner D52: "There's some flicker on that building when you're
-- walking over the bridge"): what it finds on made-up parts, and that what the owner saw from the stone bridge stays
-- fixed: the Gilded Acorn's plinth against its brick walls, the bowling alley's roof vent and the planters and
-- stoop round it, the bridge's voussoirs, spandrels and tower banners, and the Quay's plate under the approach road.
local roblox = require("@lune/roblox")
local Bake = require("@worldgen/Bake")
local Factory = require("@worldgen/Factory")
local Expansion = require("../../generated/Expansion")
local Kit = require("../../tools/bake/alley/Kit")
local Lounge = require("../../tools/bake/lounge_classic/Lounge")
local ZFight = require("../../tools/review/ZFight")
local BakedWorld = require("../lib/BakedWorld")

local function block(name: string, size: { number }, at: { number }, color: { number }, material: string?): any
	local p = roblox.Instance.new("Part")
	p.Name = name
	p.Size = roblox.Vector3.new(size[1], size[2], size[3])
	p.CFrame = roblox.CFrame.new(at[1], at[2], at[3])
	p.Color = roblox.Color3.fromRGB(color[1], color[2], color[3])
	p.Material = (roblox.Enum.Material :: any)[material or "SmoothPlastic"]
	p.Anchored = true
	return p
end

local function descendants(root: any): { any }
	local out = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(out, d)
		end
	end
	return out
end

-- the pairs nearer than `sep` (studs) among `parts`, as "A <> B" names; with `only`, the pairs with a part it keeps
local function near(parts: { any }, sep: number, only: ((any) -> boolean)?): { string }
	local found = ZFight.scan(parts, { tol = sep })
	local out = {}
	for _, p in found do
		if only == nil or only(p.a) or only(p.b) then
			table.insert(out, `{p.a.Name} <> {p.b.Name} ({string.format("%.3f", p.sep)})`)
		end
	end
	return out
end

return function(t)
	t.test("ZFight: same-facing faces on one plane in different looks, across parts", function()
		local brick, stone = { 112, 58, 48 }, { 168, 160, 146 }
		-- a wall and a plinth flush with it: their +X faces share a plane
		local wall = block("Wall", { 1, 10, 20 }, { 0.5, 5, 0 }, brick, "Brick")
		local plinth = block("Plinth", { 4, 2, 19 }, { -1, 1, 0 }, stone, "Limestone")
		t.eq(#near({ wall, plinth }, 0.02), 1)
		-- the plinth standing 0.25 proud: no longer one plane
		local proud = block("Plinth", { 4.25, 2, 19 }, { -0.875, 1, 0 }, stone, "Limestone")
		t.eq(#near({ wall, proud }, 0.06), 0)
		-- the same look is the same pixels either way
		local twin = block("Twin", { 4, 2, 19 }, { -1, 1, 0 }, brick, "Brick")
		t.eq(#near({ wall, twin }, 0.02), 0)
		-- a face 0.04 in front: found at 0.06, with the distance a 24-bit depth buffer loses it
		local skin = block("Skin", { 0.2, 4, 4 }, { 0.94, 5, 0 }, stone)
		local pairs_ = ZFight.scan({ wall, skin }, { tol = 0.06 })
		t.eq(#pairs_, 1)
		t.truthy(math.abs(pairs_[1].sep - 0.04) < 1e-6, `sep {pairs_[1].sep}`)
		t.truthy(pairs_[1].from > 200 and pairs_[1].from < 320, `from {pairs_[1].from}`)
		-- opposite faces touching (a back against a wall) do not fight
		local back = block("Back", { 1, 4, 4 }, { 1.5, 5, 0 }, stone)
		t.eq(#near({ wall, back }, 0.02), 0)
		-- covered from outside by a third block: hidden
		local cover = block("Cover", { 1, 5, 6 }, { 1.5, 5, 0 }, { 10, 10, 10 })
		local hidden = block("Hidden", { 0.2, 4, 4 }, { 0.9, 5, 0 }, stone)
		t.eq(#near({ wall, hidden, cover }, 0.02), 0)
		-- a down face (an underside on the ground) only with `bottoms`
		local slab = block("Slab", { 4, 1, 4 }, { 10, 0.5, 0 }, brick)
		local mat = block("Mat", { 3, 0.2, 3 }, { 10, 0.1, 0 }, stone)
		t.eq(#ZFight.scan({ slab, mat }, { tol = 0.02 }), 0)
		t.eq(#ZFight.scan({ slab, mat }, { tol = 0.02, bottoms = true }), 1)
	end)

	t.test("the Gilded Acorn (seen from the bridge): no two faces within 0.05 st on its outside", function()
		local v: any
		for _, x in (Expansion :: any).venues do
			if x.id == "f3_lounge_classic" then
				v = x
			end
		end
		local folder = roblox.Instance.new("Folder")
		local root = Lounge.build(Kit.new(roblox, v.place), folder, v)
		local shell = {}
		for _, p in descendants(root) do
			-- the shell and its front, not the room inside (rugs on the floor are only seen from in it)
			if p.Parent and p.Parent.Name == "Shell" then
				table.insert(shell, p)
			end
		end
		t.truthy(#shell > 50, `{#shell} shell parts`)
		local bad = {}
		for _, s in near(shell, 0.05) do
			-- the porthole glass in the door leaves (0.01 st, a stud wide, only up close) is a known small one
			if not string.find(s, "Port", 1, true) then
				table.insert(bad, s)
			end
		end
		t.eq(table.concat(bad, "; "), "")
	end)

	t.test("the bowling alley's roof vent, planters, door mat and rear stoop: no faces within 0.04 st", function()
		local _, _, root = BakedWorld.bakeAlley()
		local all = descendants(root)
		local function picked(p: any): boolean
			return string.find(p:GetFullName(), "RoofVent", 1, true) ~= nil
				or string.find(p.Name, "Planter", 1, true) ~= nil
				or p.Name == "DoorMat"
				or string.find(p.Name, "Stoop", 1, true) ~= nil
				or p.Name == "Puddle"
				or p.Name == "Drain"
		end
		local n = 0
		for _, p in all do
			if picked(p) then
				n += 1
			end
		end
		t.truthy(n > 40, `{n} parts`)
		t.eq(table.concat(near(all, 0.04, picked), "; "), "")
	end)

	t.test("the stone bridge, its towers and the Quay plate under the approach: no faces on one plane", function()
		local data = Bake.data()
		local factory = Factory.new({
			Instance = roblox.Instance,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			UDim2 = roblox.UDim2,
			ColorSequence = roblox.ColorSequence,
		})
		local town = Bake.run(data, factory)
		local picked = {}
		for _, p in descendants(town) do
			local path = p:GetFullName()
			if
				string.find(path, "quay_stone_bridge", 1, true)
				or string.find(path, "quay_bridge_tower", 1, true)
				or string.find(path, "quay_district_ground", 1, true)
				or string.find(path, "rd_030_quay_approach", 1, true)
				or string.find(path, "rd_033_stone_bridge", 1, true)
			then
				-- the bridge and the plate's strips round it (the district plate runs 1.7 km along the river)
				local c = p.CFrame.Position
				if c.X > 1600 and c.X < 2450 and math.abs(c.Z) < 80 then
					table.insert(picked, p)
				end
			end
		end
		t.truthy(#picked > 150, `{#picked} parts`)
		local bad = {}
		for _, s in near(picked, 0.1) do
			-- the approach road's painted dashes (0.055 st over the asphalt, as on every street) are the roads' own
			if not string.find(s, "Dash", 1, true) then
				table.insert(bad, s)
			end
		end
		t.eq(table.concat(bad, "; "), "")
	end)
end
