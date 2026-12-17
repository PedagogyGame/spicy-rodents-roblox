--!strict
-- tools/compile: data/burrows.json -> generated/Burrows.luau (BRIEF_ADDENDUM D53, the gopher burrows). The authored
-- networks (studs, world space: a tree of the owner's pieces per network, joined socket to socket) go through
-- Shared/World/BurrowLayout.build with the pieces' geometry (data/art/burrow_modules.json, tools/blender/burrows) and
-- the ground (Shared/World/Height with the D32 terrain extensions); this module validates it, checks what the
-- compiled layout must hold, and hands the table to the emitter. Shared/Data appends `routes` to the Registry after
-- the lamp posts; everything else reads the table through BurrowLayout.new / default.
-- Invariants: route ids inside the authored range, unique, clear of the harvest and of every other compiled id;
-- every enclosure record valid (Enclosure.validate), the set consistent (Enclosure.validateSet) and its links within
-- a transfer (Motion.enclosureErrors); every route above Recovery's floor; BurrowLayout.check (the body clears every
-- piece, the bore holds the section, earth over every deep piece, mouths on the ground, two mouths or more a
-- network, each reaching the nest, no bore through another); every piece of the owner's kit used.
-- Interface: compile(ctx) -> Module? (nil when the file is absent)
local fs = require("@lune/fs")
local Json = require("./Json")
local Schema = require("./Schema")
local BurrowLayout = require("../../../src/shared/World/BurrowLayout")
local Enclosure = require("../../../src/shared/Routes/Enclosure")
local Height = require("../../../src/shared/World/Height")
local Motion = require("../../../src/shared/Routes/Motion")
local Recovery = require("../../../src/shared/Movement/Recovery")
local Registry = require("../../../src/shared/Routes/Registry")

local Burrows = {}

-- the owner's kit (docs/reference/sea_shack/burrows_v2/asset_specs.json): every piece is used somewhere
Burrows.KIT = {
	"Straight",
	"Curve",
	"YJunction",
	"RootWiggle",
	"CozyNest",
	"Pantry",
	"Hangout",
	"MeadowMound",
	"RootsideEntrance",
	"PebbleGardenEntrance",
	"SandDuneExit",
}

function Burrows.compile(ctx: any): any?
	local rel = "data/burrows.json"
	local path = ctx.repo .. "/" .. rel
	local artRel = "data/art/burrow_modules.json"
	if not fs.isFile(path) or not fs.isFile(ctx.repo .. "/" .. artRel) then
		return nil
	end
	local doc = Json.decodeFile(path)
	local schema = Json.decodeFile(ctx.repo .. "/tools/compile/schema/burrows.schema.json")
	local errs = Schema.validate(schema, doc)
	if #errs > 0 then
		ctx.schemaError(rel, errs)
		return nil
	end
	doc["$schema"] = nil
	local art = Json.decodeFile(ctx.repo .. "/" .. artRel)
	ctx.invariant(
		"burrow art at the authored scale",
		art.studsPerMetre == doc.scale,
		`{artRel} {art.studsPerMetre}, {rel} {doc.scale}`
	)
	local saved = Height.configured()
	Height.configure(ctx.terrainExtensions)
	local ground = function(x: number, z: number): number
		return Height.at(x, z)
	end
	local compiled = BurrowLayout.build(doc, art.modules, { ground = ground })
	local checkErrs = BurrowLayout.check(compiled, art.modules, ground)
	Height.configure(saved)
	ctx.invariant("burrow layout holds", #checkErrs == 0, table.concat(checkErrs, "; "))

	local lo, hi = doc.routeIds[1], doc.routeIds[2]
	local seen: { [number]: boolean } = {}
	for _, r in compiled.routes do
		ctx.invariant("burrow route id unique: " .. r.id, not seen[r.id])
		ctx.invariant("burrow route id in its range: " .. r.id, r.id >= lo and r.id <= hi)
		ctx.invariant("burrow route id clear of the harvest: " .. r.id, not ctx.routeIds[r.id])
		ctx.invariant("burrow route id clear of the other compiled routes: " .. r.id, not (ctx.otherIds or {})[r.id])
		seen[r.id] = true
		local encErrs = Enclosure.validate(r.enclosure, r.kind)
		ctx.invariant("burrow route enclosure valid: " .. r.id, #encErrs == 0, table.concat(encErrs, "; "))
		local lowest = math.huge
		for _, p in r.points do
			lowest = math.min(lowest, p[2])
		end
		ctx.invariant(
			"burrow route above the recovery floor: " .. r.id,
			lowest > Recovery.FLOOR_Y + 2,
			string.format("lowest point %.2f", lowest)
		)
	end
	local setErrs = Enclosure.validateSet(compiled.routes, ctx.routeIds)
	ctx.invariant("burrow enclosures consistent", #setErrs == 0, table.concat(setErrs, "; "))
	if #setErrs == 0 then
		local linkErrs = Motion.enclosureErrors(Registry.fromRecords(compiled.routes :: any), ctx.routeIds)
		ctx.invariant("burrow enclosure links reach", #linkErrs == 0, table.concat(linkErrs, "; "))
	end
	local used: { [string]: boolean } = {}
	for _, p in compiled.pieces do
		used[p.module] = true
	end
	for _, k in Burrows.KIT do
		ctx.invariant("burrow kit piece used: " .. k, used[k] == true)
	end
	ctx.compare("burrow networks (data/burrows.json)", #doc.networks, #compiled.networks)
	return {
		name = "Burrows",
		value = compiled,
		records = #compiled.routes,
		map = true,
		source = rel,
		header = {
			"STUDS, world space. The gopher burrows (Shared/World/BurrowLayout: its header is the interface). routes:",
			"world-space route records (origin burrow, kind tunnel) that Shared/Data appends to the Routes Registry.",
		},
	}
end

return Burrows
