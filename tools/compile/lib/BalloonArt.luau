--!strict
-- tools/compile: data/art/balloon.json -> generated/BalloonArt.luau.
-- The hot air balloon ride's art (owner D48; written by the art lane, tools/blender/balloon) as the ride needs it:
-- the balloon (its pieces, the pilot's, riders' and burner's sockets, its sizes), the two wild trees beside North
-- Park's and West Meadow's pads (wild_a, wild_b) and the birds that fly past a riding player. Empty pieces: the
-- greybox (tools/bake/balloon/Bake builds it, Client/Rides/BalloonView draws it). STUDS. Frames: a balloon piece
-- relative to the basket floor's centre (Y up, +Z the basket's front), a tree piece to the trunk's foot, a bird
-- piece to the body's centre (+Z forward).
-- The file's piece: { name, meshId, surfaceAppearance { colorMap, normalMap, roughnessMap, metalnessMap } ("" =
-- none), color {r,g,b} (0-255), material (an Enum.Material name), size, pos, rot (degrees; 0: modelled in place),
-- collision ("Hull" | "Default" | "Box" | "none"), alphaMode / doubleSided (the leaf cards), hinge (a bird wing's
-- shoulder) }. Compiled to: { name, mesh, at, rot, size, colour, material, surface { color, normal, roughness,
-- metalness }, collision, alpha (AlphaMode Transparency), doubleSided, hinge?, wing ("L" on +X / "R": from the
-- name wing_l / wing_r) }. Sockets: { pilot, riders x 4 } as { x, y, z, yaw } (yaw in RADIANS: a socket's CFrame is
-- CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0), its LookVector the way a body there faces), burner { x, y, z }.
-- groundY: the skids' underside under the basket floor (negative). assetId: the uploaded Model's (model.assetId),
-- whose MeshParts carry the pieces' names (Server/Assets/BalloonArt swaps them in at runtime).
-- Invariants: sockets, when there, are 3-vectors and four riders; every piece has a name, a mesh, pos and size;
-- sizes are positive; collision is one of the four.
-- Interface: compile(ctx) -> Module? (nil when the file is absent)
local fs = require("@lune/fs")
local Json = require("./Json")

local BalloonArt = {}

BalloonArt.SEATS = 4
BalloonArt.TREES = { "wild_a", "wild_b" }

local function vec3(v: any): boolean
	return type(v) == "table"
		and #v == 3
		and type(v[1]) == "number"
		and type(v[2]) == "number"
		and type(v[3]) == "number"
end

local function meshId(v: any): string?
	if type(v) == "number" then
		return "rbxassetid://" .. tostring(math.floor(v))
	elseif type(v) == "string" and v ~= "" then
		if string.match(v, "^%d+$") then
			return "rbxassetid://" .. v
		end
		return v
	end
	return nil
end

BalloonArt.COLLISION = table.freeze({ Hull = true, Default = true, Box = true, none = true })

local function pieces(ctx: any, what: string, list: any): { any }
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for k, p in list do
		local label = `balloon art {what} piece {k}`
		local mesh = meshId(p.meshId)
		ctx.invariant(`{label}: has a name`, type(p.name) == "string" and p.name ~= "")
		ctx.invariant(`{label}: has a mesh`, mesh ~= nil)
		ctx.invariant(`{label}: pos and size are 3-vectors`, vec3(p.pos) and vec3(p.size))
		if vec3(p.size) then
			ctx.invariant(`{label}: positive size`, p.size[1] > 0 and p.size[2] > 0 and p.size[3] > 0)
		end
		local collision = if type(p.collision) == "string" then p.collision else "none"
		ctx.invariant(`{label}: collision Hull, Default, Box or none`, BalloonArt.COLLISION[collision] == true)
		local rec: any = {
			name = p.name,
			mesh = mesh,
			at = p.pos,
			size = p.size,
			collision = collision,
			alpha = p.alphaMode == "Transparency",
			doubleSided = p.doubleSided == true,
		}
		if vec3(p.rot) then
			rec.rot = p.rot
		end
		if vec3(p.color) then
			rec.colour = p.color
		end
		if type(p.material) == "string" then
			rec.material = p.material
		end
		local sa = p.surfaceAppearance
		if type(sa) == "table" then
			local s = {}
			for key, from in
				{ color = "colorMap", normal = "normalMap", roughness = "roughnessMap", metalness = "metalnessMap" }
			do
				local id = meshId(sa[from])
				if id then
					s[key] = id
				end
			end
			rec.surface = s
		end
		if vec3(p.hinge) then
			rec.hinge = p.hinge
		end
		if p.name == "wing_l" then
			rec.wing = "L"
		elseif p.name == "wing_r" then
			rec.wing = "R"
		end
		table.insert(out, rec)
	end
	return out
end

local function assetId(v: any): number?
	if type(v) == "number" and v > 0 then
		return math.floor(v)
	elseif type(v) == "string" and string.match(v, "^%d+$") then
		return tonumber(v)
	end
	return nil
end

local function socket(ctx: any, what: string, v: any, withYaw: boolean): { number }?
	local pos = if type(v) == "table" then v.pos else nil
	ctx.invariant(`balloon art: the {what} socket's pos is a 3-vector`, vec3(pos))
	if not vec3(pos) then
		return nil
	end
	if not withYaw then
		return { pos[1], pos[2], pos[3] }
	end
	local yaw = if type(v.yaw) == "number" then v.yaw else 180
	return { pos[1], pos[2], pos[3], math.rad(yaw) }
end

local function sockets(ctx: any, s: any): any?
	if type(s) ~= "table" or s.pilot == nil then
		return nil
	end
	ctx.invariant(
		`balloon art: {BalloonArt.SEATS} rider sockets`,
		type(s.riders) == "table" and #s.riders == BalloonArt.SEATS
	)
	local riders = {}
	for k, r in s.riders or {} do
		riders[k] = socket(ctx, `rider {k}`, r, true)
	end
	return {
		pilot = socket(ctx, "pilot", s.pilot, true),
		riders = riders,
		burner = socket(ctx, "burner", s.burner, false),
	}
end

function BalloonArt.compile(ctx: any): any?
	local rel = "data/art/balloon.json"
	local path = ctx.repo .. "/" .. rel
	if not fs.isFile(path) then
		return nil
	end
	local doc = Json.decodeFile(path)
	local b = doc.balloon or {}
	local records = 0
	local function model(o: any): number?
		return if type(o.model) == "table" then assetId(o.model.assetId) else nil
	end
	local balloon = {
		assetId = model(b),
		pieces = pieces(ctx, "balloon", b.pieces),
		sockets = sockets(ctx, b.sockets),
		basketRadius = b.basketRadius,
		height = b.height,
		envelopeRadius = b.envelopeRadius,
		groundY = b.groundY,
	}
	records += #balloon.pieces
	local trees = {}
	for _, name in BalloonArt.TREES do
		local t = (doc.trees or {})[name] or {}
		trees[name] = {
			assetId = model(t),
			pieces = pieces(ctx, name, t.pieces),
			height = t.height,
			trunkRadius = t.trunkRadius,
			canopyRadius = t.canopyRadius,
		}
		records += #trees[name].pieces
	end
	local d = doc.bird or {}
	local bird = { assetId = model(d), pieces = pieces(ctx, "bird", d.pieces), wingspan = d.wingspan }
	records += #bird.pieces
	return {
		name = "BalloonArt",
		value = { balloon = balloon, trees = trees, bird = bird },
		records = records,
		map = true,
		source = rel,
		header = {
			"STUDS. The hot air balloon ride's art (owner D48): empty pieces = the greybox (tools/bake/balloon/Bake,",
			"Client/Rides/BalloonView). Frames: balloon from the basket floor's centre (+Z front), trees from the trunk's",
			"foot, birds from the body's centre (+Z forward).",
		},
	}
end

return BalloonArt
