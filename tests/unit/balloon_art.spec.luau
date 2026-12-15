--!strict
-- data/art/balloon.json, the D48 art record (written by tools/blender/balloon/publish.py) that the balloon ride
-- reads: the stub's shape is kept (balloon/trees/bird with pieces and the measured sizes); every piece is a
-- well-formed MeshPart record (an rbxassetid mesh, a full SurfaceAppearance or a textureId, a 0-255 colour,
-- size/pos/rot, a collision mode) inside Roblox's mesh limits; the balloon holds a pilot and four riders inside
-- its basket under a burner, has a separate "flame", and stays within the brief's piece and triangle budgets;
-- each wild tree is 110-130 tall with a colliding trunk and leaves nobody can stand in; the bird is a body and two
-- hinged wings about 2.5 across. Piece checks run only once pieces exist (an empty list is the greybox stub).
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local PATH = "data/art/balloon.json"
local COLLISION = { Box = true, Hull = true, Default = true, none = true }
local MESH_TRIS = 10000 -- Roblox's per-mesh triangle limit
local MESH_SIZE = 2048 -- and its per-mesh size limit, studs

local function doc(): any
	return serde.decode("json", fs.readFile(PATH))
end

local function isVec3(v: any): boolean
	if type(v) ~= "table" or #v ~= 3 then
		return false
	end
	for _, n in v do
		if type(n) ~= "number" or n ~= n then
			return false
		end
	end
	return true
end

local function assetUri(s: any): boolean
	return type(s) == "string" and string.match(s, "^rbxassetid://%d+$") ~= nil
end

-- every piece record: returns the triangle total so callers can check budgets
local function checkPieces(t: any, label: string, pieces: { any }): number
	local tris = 0
	local seen: { [string]: boolean } = {}
	for _, p in pieces do
		local who = label .. "." .. tostring(p.name)
		t.isType(p.name, "string", who .. " name")
		t.falsy(seen[p.name], who .. " names are unique")
		seen[p.name] = true
		t.truthy(assetUri(p.meshId), who .. " meshId is rbxassetid://n")
		local sa = p.surfaceAppearance
		if sa ~= nil then
			for _, key in { "colorMap", "normalMap", "roughnessMap", "metalnessMap" } do
				t.isType(sa[key], "string", who .. " surfaceAppearance." .. key)
				t.truthy(sa[key] == "" or assetUri(sa[key]), who .. " " .. key .. " empty or rbxassetid")
			end
			t.truthy(assetUri(sa.colorMap), who .. " has a colour map")
		else
			t.isType(p.textureId, "string", who .. " textureId when no SurfaceAppearance")
		end
		t.truthy(type(p.color) == "table" and #p.color == 3, who .. " color is [r,g,b]")
		for _, c in p.color do
			t.truthy(type(c) == "number" and c >= 0 and c <= 255 and c == math.floor(c), who .. " colour 0-255")
		end
		t.isType(p.material, "string", who .. " material")
		t.truthy(isVec3(p.size) and isVec3(p.pos) and isVec3(p.rot), who .. " size/pos/rot are vectors")
		for _, s in p.size do
			t.truthy(s > 0 and s <= MESH_SIZE, who .. " size within the mesh limit")
		end
		t.truthy(COLLISION[p.collision], who .. " collision is Box|Hull|Default|none")
		if p.tris ~= nil then
			t.truthy(p.tris > 0 and p.tris <= MESH_TRIS, who .. " under the per-mesh triangle limit")
			tris += p.tris
		end
	end
	return tris
end

local function byName(pieces: { any }): { [string]: any }
	local out = {}
	for _, p in pieces do
		out[p.name] = p
	end
	return out
end

return function(t)
	t.test("the record keeps the stub's shape", function()
		local d = doc()
		t.isType(d._note, "string", "_note")
		t.isType(d.balloon.pieces, "table", "balloon.pieces")
		t.isType(d.balloon.sockets, "table", "balloon.sockets")
		for _, k in { "basketRadius", "height", "envelopeRadius" } do
			t.isType(d.balloon[k], "number", "balloon." .. k)
		end
		for _, name in { "wild_a", "wild_b" } do
			local tree = d.trees[name]
			t.isType(tree.pieces, "table", name .. ".pieces")
			for _, k in { "height", "trunkRadius", "canopyRadius" } do
				t.isType(tree[k], "number", name .. "." .. k)
			end
		end
		t.isType(d.bird.pieces, "table", "bird.pieces")
		t.isType(d.bird.wingspan, "number", "bird.wingspan")
	end)

	t.test("balloon: at most 12 pieces, about 20k triangles, a flame, sizes as the brief asks", function()
		local b = doc().balloon
		t.near(b.height, 34, 1, "basket floor to crown ~34")
		t.near(b.envelopeRadius, 12, 1, "envelope ~24 across")
		t.near(b.basketRadius, 3, 0.5, "basket ~6 across")
		if #b.pieces == 0 then
			return
		end
		t.truthy(#b.pieces <= 12, "<= 12 MeshParts")
		local tris = checkPieces(t, "balloon", b.pieces)
		t.truthy(tris <= 20000, "~20k triangles: " .. tris)
		local p = byName(b.pieces)
		t.truthy(p.flame ~= nil, "a separate flame piece")
		t.eq(p.flame.collision, "none", "the flame does not collide")
		t.truthy(p.envelope ~= nil and p.basket ~= nil, "an envelope and a basket")
		t.truthy(p.basket.collision ~= "none", "the basket collides")
		local top = 0
		for _, q in b.pieces do
			top = math.max(top, q.pos[2] + q.size[2] / 2)
		end
		t.near(top, b.height, 0.5, "the crown is at height")
	end)

	t.test("balloon sockets: a pilot and four riders inside the basket, the burner overhead", function()
		local b = doc().balloon
		if #b.pieces == 0 then
			return
		end
		local s = b.sockets
		local all = { s.pilot }
		t.eq(#s.riders, 4, "four riders")
		for _, r in s.riders do
			table.insert(all, r)
		end
		for i, r in all do
			t.truthy(isVec3(r.pos), "socket " .. i .. " pos")
			t.isType(r.yaw, "number", "socket " .. i .. " yaw")
			t.truthy(math.abs(r.pos[1]) < b.basketRadius and math.abs(r.pos[3]) < b.basketRadius, "inside the basket")
			t.near(r.pos[2], 0, 0.01, "on the basket floor")
			for j = 1, i - 1 do
				local o = all[j].pos
				local gap = math.sqrt((r.pos[1] - o[1]) ^ 2 + (r.pos[3] - o[3]) ^ 2)
				t.truthy(gap >= 1.2, "sockets " .. j .. " and " .. i .. " apart")
			end
		end
		t.truthy(isVec3(s.burner.pos), "burner pos")
		t.truthy(s.burner.pos[2] > 5.5 and s.burner.pos[2] < b.height / 2, "the burner above the riders' heads")
	end)

	t.test("wild trees: 110-130 tall, a stout colliding trunk, at most 6 pieces and ~20k triangles", function()
		for _, name in { "wild_a", "wild_b" } do
			local tree = doc().trees[name]
			t.truthy(tree.height >= 110 and tree.height <= 130, name .. " height 110-130")
			t.truthy(tree.trunkRadius >= 4 and tree.trunkRadius <= 6, name .. " trunk radius 4-6")
			t.truthy(tree.canopyRadius > 20, name .. " a wide canopy")
			if #tree.pieces > 0 then
				t.truthy(#tree.pieces <= 6, name .. " <= 6 MeshParts")
				local tris = checkPieces(t, name, tree.pieces)
				t.truthy(tris <= 20000, name .. " ~20k triangles: " .. tris)
				local p = byName(tree.pieces)
				t.truthy(p.Trunk ~= nil and p.Trunk.collision ~= "none", name .. " the trunk collides")
				for _, q in tree.pieces do
					if q.name ~= "Trunk" then
						t.eq(q.collision, "none", name .. "." .. q.name .. " cannot trap a player")
					end
				end
				local top = 0
				for _, q in tree.pieces do
					top = math.max(top, q.pos[2] + q.size[2] / 2)
				end
				t.near(top, tree.height, 1, name .. " measured height")
			end
		end
	end)

	t.test("bird: a body and two hinged wings, ~2.5 across, ~600 triangles, no green", function()
		local bird = doc().bird
		t.near(bird.wingspan, 2.5, 0.2, "wingspan ~2.5")
		if #bird.pieces == 0 then
			return
		end
		t.truthy(#bird.pieces <= 3, "<= 3 MeshParts")
		local tris = checkPieces(t, "bird", bird.pieces)
		t.truthy(tris <= 600, "~600 triangles: " .. tris)
		local p = byName(bird.pieces)
		t.truthy(p.body ~= nil and p.wing_l ~= nil and p.wing_r ~= nil, "body, wing_l, wing_r")
		t.truthy(isVec3(p.wing_l.hinge) and isVec3(p.wing_r.hinge), "wings carry hinges")
		t.truthy(p.wing_l.hinge[1] > 0 and p.wing_r.hinge[1] < 0, "wing_l on +X, wing_r on -X")
		t.near(p.wing_l.hinge[1], -p.wing_r.hinge[1], 1e-6, "hinges mirror")
		local span = (p.wing_l.pos[1] + p.wing_l.size[1] / 2) - (p.wing_r.pos[1] - p.wing_r.size[1] / 2)
		t.near(span, bird.wingspan, 0.05, "measured span")
		for _, q in bird.pieces do
			t.falsy(q.color[2] > q.color[1] + 10 and q.color[2] > q.color[3] + 10, q.name .. " not green")
		end
	end)
end
