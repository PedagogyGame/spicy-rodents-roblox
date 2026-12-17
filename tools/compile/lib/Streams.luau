--!strict
-- tools/compile: data/streams.json -> generated/TerrainExtensions.streams (BRIEF_ADDENDUM D54, the little streams off
-- the Willow River). The authored file (studs, world space) goes through Shared/World/Streams.build, the one place
-- the shapes live; the result rides on the D32 terrain extensions, so World/Height.configure(TerrainExtensions)
-- carves the streams wherever the ground is configured (the boot terrain, the bakes, the motors, the walkers).
-- Invariants: every stream joins what it says it comes from and runs to (a pond it starts or ends in holds its end
-- point; a river end's footing lies at its first point; the sea is past the waterline at its last); its water never
-- rises downstream; every culvert's rectangle crosses its stream and its road; every crossing's ends lie outside
-- the water it crosses.
-- Interface: compile(ctx) -> (streams compiled table)? ; ctx: { repo, terrainExtensions, invariant, compare,
--   schemaError }
local fs = require("@lune/fs")
local Json = require("./Json")
local Schema = require("./Schema")
local Height = require("../../../src/shared/World/Height")
local Backdrop = require("../../../src/shared/World/Backdrop")
local Streams = require("../../../src/shared/World/Streams")

local Compile = {}

function Compile.compile(ctx: any): any?
	local rel = "data/streams.json"
	local path = ctx.repo .. "/" .. rel
	if not fs.isFile(path) then
		return nil
	end
	local doc = Json.decodeFile(path)
	local schema = Json.decodeFile(ctx.repo .. "/tools/compile/schema/streams.schema.json")
	local errs = Schema.validate(schema, doc)
	if #errs > 0 then
		ctx.schemaError(rel, errs)
		return nil
	end
	-- the ground without the streams (a footbridge's ends stand on it)
	local ext = table.clone(ctx.terrainExtensions)
	ext.streams = nil
	local saved = Height.configured()
	Height.configure(ext)
	Backdrop.reset()
	local compiled = Streams.build(doc, Backdrop.groundAt)
	Height.configure(saved)
	Backdrop.reset()

	local L = Streams.new(compiled)
	local ponds: { [string]: any } = {}
	for _, p in compiled.ponds do
		ponds[p.id] = p
	end
	local function inPond(p: any, x: number, z: number): boolean
		return ((x - p.cx) / p.rx) ^ 2 + ((z - p.cz) / p.rz) ^ 2 < 1
	end
	local walls: { [string]: any } = {}
	for _, w in compiled.walls do
		walls[w.id] = w
		ctx.invariant("stream wall rectangle ordered: " .. w.id, w.x0 < w.x1 and w.z0 < w.z1)
	end
	for _, s in compiled.streams do
		local first, last = s.points[1], s.points[#s.points]
		for i = 2, #s.points do
			ctx.invariant(
				`stream {s.id}: its water never rises downstream (point {i})`,
				s.points[i].water <= s.points[i - 1].water + 1e-9
			)
		end
		local function joins(id: string, p: any): boolean
			if ponds[id] then
				return inPond(ponds[id], p.x, p.z)
			elseif id == "river_north" then
				local w = walls.river_north_end
				return w ~= nil and p.x >= w.x0 and p.x <= w.x1 and p.z > w.z1 and p.z - w.z1 <= p.half + 2
			elseif id == "river_south" then
				local w = walls.river_south_end
				return w ~= nil and p.x >= w.x0 and p.x <= w.x1 and p.z < w.z0 and w.z0 - p.z <= p.half + 2
			elseif id == "sea" then
				return p.z > Backdrop.shoreZ(p.x)
			end
			return false
		end
		ctx.invariant(`stream {s.id} starts at {s.from}`, joins(s.from, first))
		ctx.invariant(`stream {s.id} ends at {s.to}`, joins(s.to, last))
	end
	for _, c in compiled.culverts do
		ctx.invariant("culvert rectangle ordered: " .. c.id, c.x0 < c.x1 and c.z0 < c.z1)
		local crosses = false
		for _, s in compiled.streams do
			if s.id == c.stream then
				for i = 0, 400 do
					local x, z = Streams.at(s.points, s.length * i / 400)
					if x > c.x0 and x < c.x1 and z > c.z0 and z < c.z1 then
						crosses = true
					end
				end
			end
		end
		ctx.invariant("culvert crosses its stream: " .. c.id, crosses)
	end
	for _, x in compiled.crossings do
		local ka = Streams.featureAt(L, x.ax, x.az)
		local kb = Streams.featureAt(L, x.bx, x.bz)
		ctx.invariant(
			"crossing ends on dry ground: " .. x.id,
			ka ~= "stream" and ka ~= "pond" and kb ~= "stream" and kb ~= "pond"
		)
	end
	ctx.compare("streams (data/streams.json)", #doc.streams, #compiled.streams)
	ctx.compare("ponds (data/streams.json)", #doc.ponds, #compiled.ponds)
	return compiled
end

return Compile
