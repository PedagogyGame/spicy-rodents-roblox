--!strict
-- tools/compile: data/art/balloon.json -> generated/BalloonArt.luau.
-- The hot air balloon ride's art (owner D48; written by the art lane, tools/blender/balloon) as the ride needs it:
-- the balloon (its pieces, the pilot's, riders' and burner's sockets, its sizes), the two wild trees beside North
-- Park's and West Meadow's pads (wild_a, wild_b) and the birds that fly past a riding player. Empty pieces: the
-- greybox (tools/bake/balloon/Bake builds it, Client/Rides/BalloonView draws it). STUDS. Frames: a balloon piece
-- relative to the basket floor's centre (Y up, +Z the basket's front), a tree piece to the trunk's foot, a bird
-- piece to the body's centre (+Z forward).
-- A piece: { name, mesh (an asset id: "rbxassetid://n" or n), at {x,y,z}, rot {x,y,z} (degrees, XYZ order),
-- size {x,y,z}, colour {r,g,b} (0-255), material (an Enum.Material name), surface { color, normal, roughness,
-- metalness } (texture ids for a SurfaceAppearance), wing ("L"/"R": a bird's wing, hinged at its piece's at) }.
-- An uploaded Model (assetId, on the balloon, a tree or the bird: its pivot at the frame's origin, its MeshParts with
-- their SurfaceAppearances; the wings named WingL, WingR) is what Server/Assets/BalloonArt puts in the greybox's place.
-- Invariants: sockets, when there, are 3-vectors and four riders; every piece has a name, a mesh, at and size;
-- sizes are positive.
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

local function pieces(ctx: any, what: string, list: any): { any }
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for k, p in list do
		local label = `balloon art {what} piece {k}`
		local mesh = meshId(p.mesh)
		ctx.invariant(`{label}: has a name`, type(p.name) == "string" and p.name ~= "")
		ctx.invariant(`{label}: has a mesh`, mesh ~= nil)
		ctx.invariant(`{label}: at and size are 3-vectors`, vec3(p.at) and vec3(p.size))
		if vec3(p.size) then
			ctx.invariant(`{label}: positive size`, p.size[1] > 0 and p.size[2] > 0 and p.size[3] > 0)
		end
		local rec: any = { name = p.name, mesh = mesh, at = p.at, size = p.size }
		if vec3(p.rot) then
			rec.rot = p.rot
		end
		if vec3(p.colour) then
			rec.colour = p.colour
		end
		if type(p.material) == "string" then
			rec.material = p.material
		end
		if type(p.surface) == "table" then
			local s = {}
			for _, key in { "color", "normal", "roughness", "metalness" } do
				local id = meshId(p.surface[key])
				if id then
					s[key] = id
				end
			end
			rec.surface = s
		end
		if p.wing == "L" or p.wing == "R" then
			rec.wing = p.wing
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

local function sockets(ctx: any, s: any): any?
	if type(s) ~= "table" or s.pilot == nil then
		return nil
	end
	ctx.invariant("balloon art: the pilot's socket is a 3-vector", vec3(s.pilot))
	ctx.invariant("balloon art: the burner's socket is a 3-vector", vec3(s.burner))
	ctx.invariant(
		`balloon art: {BalloonArt.SEATS} rider sockets`,
		type(s.riders) == "table" and #s.riders == BalloonArt.SEATS
	)
	for k, r in s.riders or {} do
		ctx.invariant(`balloon art: rider socket {k} is a 3-vector`, vec3(r))
	end
	return { pilot = s.pilot, riders = s.riders, burner = s.burner }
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
	local balloon = {
		assetId = assetId(b.assetId),
		pieces = pieces(ctx, "balloon", b.pieces),
		sockets = sockets(ctx, b.sockets),
		basketRadius = b.basketRadius,
		height = b.height,
		envelopeRadius = b.envelopeRadius,
	}
	records += #balloon.pieces
	local trees = {}
	for _, name in BalloonArt.TREES do
		local t = (doc.trees or {})[name] or {}
		trees[name] = {
			assetId = assetId(t.assetId),
			pieces = pieces(ctx, name, t.pieces),
			height = t.height,
			trunkRadius = t.trunkRadius,
			canopyRadius = t.canopyRadius,
		}
		records += #trees[name].pieces
	end
	local d = doc.bird or {}
	local bird = { assetId = assetId(d.assetId), pieces = pieces(ctx, "bird", d.pieces), wingspan = d.wingspan }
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
