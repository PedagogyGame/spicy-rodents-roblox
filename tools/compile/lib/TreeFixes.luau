--!strict
-- tools/compile: data/tree_fit.json -> generated/TreeFixes.luau (BRIEF_ADDENDUM D56: the few trees whose boughs are
-- raised or dropped, and the trunks whose drawn bark is not the climb's taper). Shared/World/TreeFixes holds the rules;
-- this module applies them to the harvest's routes and canopy forks (the compiler hands the fixed set to every module
-- built over the harvest: the hollow trees, the tree shapes, the branch nooks) and checks what they must hold. The
-- harvest's own chunks (generated/Routes_*, Forks) are emitted as harvested; Shared/Data applies the same fixes as it
-- loads them.
-- Invariants: every named route is a harvested branch of the trunk named with it, named once; a raised bough starts on a
-- sample of its trunk and its feet line is out of the bark within a step; never a bough a hollow's mouth opens onto.
-- Interface: routes(ctx) -> Fixes? (nil when the file is absent); hollowBark(ctx, fixes, hollows) (adds `bark`);
--   module(fixes) -> Module
local fs = require("@lune/fs")
local Json = require("./Json")
local Registry = require("../../../src/shared/Routes/Registry")
local TreeFixes = require("../../../src/shared/World/TreeFixes")

local Lib = {}

local REL = "data/tree_fit.json"

function Lib.routes(ctx: any): any?
	local path = ctx.repo .. "/" .. REL
	if not fs.isFile(path) then
		return nil
	end
	local doc = Json.decodeFile(path)
	local harvest = Registry.fromRecords(ctx.routes)
	local trunkOf: { [number]: number } = {}
	for _, t in ctx.forks do
		for _, f in t.forks do
			trunkOf[f.branch] = t.trunk
		end
	end
	local linked: { [number]: boolean } = {}
	for _, id in ctx.hollowLinked or {} do
		linked[id] = true
	end
	local fixes = { drop = {}, raised = {}, raisedForks = {}, bark = {} }
	local named: { [number]: boolean } = {}
	local byId: { [number]: any } = {}
	for _, r in ctx.routes do
		byId[r.id] = r
	end
	for _, e in doc.routes do
		local id = e.route
		ctx.invariant(`tree fit: route {id} named once`, not named[id])
		named[id] = true
		local route = harvest:get(id)
		ctx.invariant(`tree fit: {id} is a harvested branch`, route ~= nil and route.kind == "branch")
		ctx.invariant(`tree fit: {id} leaves trunk {e.trunk}`, trunkOf[id] == e.trunk)
		ctx.invariant(`tree fit: {id} is no hollow's way out`, not linked[id])
		ctx.invariant(`tree fit: {id} has a reason`, type(e.why) == "string" and #e.why > 0)
		if e.action == "keep" then
			-- (named so the check knows it is left as it is on purpose: its reason says why)
			continue
		elseif e.action == "drop" then
			table.insert(fixes.drop, id)
		elseif e.action == "raise" then
			local trunk = harvest:get(e.trunk)
			ctx.invariant(`tree fit: {id} height`, e.height == nil or type(e.height) == "number")
			local rec, fork = TreeFixes.raise(harvest, route, trunk, e.height)
			local full = table.clone(byId[id])
			full.points = rec.points
			full.length = rec.length
			full.sampleCount = rec.sampleCount
			table.insert(fixes.raised, full)
			fork.trunk = e.trunk
			table.insert(fixes.raisedForks, fork)
			-- (the raised bough's feet line is out of the bark within its first stretch)
			local check = Registry.fromRecords({ full })
			local nr = check:get(id)
			ctx.invariant(
				`tree fit: raised {id} comes out of the bark at once`,
				nr ~= nil and TreeFixes.exitT(harvest, nr, trunk) * nr.length <= 6
			)
		else
			ctx.invariant(`tree fit: {id} action {e.action}`, false)
		end
	end
	table.sort(fixes.drop)
	table.sort(fixes.raised, function(a: any, b: any): boolean
		return a.id < b.id
	end)
	table.sort(fixes.raisedForks, function(a: any, b: any): boolean
		return a.branch < b.branch
	end)
	return fixes
end

-- the hollow trees whose staves stand past the bark: their trunks' `bark` (Shared/World/TreeFixes.hollowBark), set on
-- the fixed records in ctx.routes as well (so the branch nooks' knot-holes sit on it)
function Lib.hollowBark(ctx: any, fixes: any, hollows: { any })
	local harvest = Registry.fromRecords(ctx.routes)
	local index: { [number]: number } = {}
	for i, r in ctx.routes do
		index[r.id] = i
	end
	for _, h in hollows do
		if h.trunk then
			local trunk = harvest:get(h.trunk)
			if trunk then
				local bark = TreeFixes.hollowBark(harvest, trunk, h)
				if bark then
					table.insert(fixes.bark, { trunk = h.trunk, bark = bark })
					local i = index[h.trunk]
					local c = table.clone(ctx.routes[i])
					c.bark = bark
					ctx.routes[i] = c
				end
			end
		end
	end
	table.sort(fixes.bark, function(a: any, b: any): boolean
		return a.trunk < b.trunk
	end)
end

function Lib.module(fixes: any): any
	return {
		name = "TreeFixes",
		value = fixes,
		records = #fixes.drop + #fixes.raised + #fixes.bark,
		map = true,
		source = REL,
		header = {
			"STUDS, world space. The D56 tree fixes (Shared/World/TreeFixes: its header is the interface): the harvested",
			"boughs dropped, the raised ones (whole records) and their canopy forks, and the trunks' drawn bark where it is",
			"not the climb's taper. Shared/Data applies them to the harvest's chunks and forks as it loads them.",
		},
	}
end

return Lib
