--!strict
-- ServerScriptService.Server.WorldGen.Spec
-- BuildPlan data types and the part/extra helpers every builder family uses (BUILD_PLAN §1.4
-- WorldGen; W1 #7). A BuildPlan is pure data: parts (world-space boxes, cylinders and wedges) plus
-- extras (SurfaceGui signs, ProximityPrompt placeholders, Attachments, Beams, PointLights). Factory
-- turns it into Instances in Lune or the engine; Bake hashes it (BakeParity).
-- Interface: list() -> PartList; PartList:add(frame, name, mx, my, mz, sx, sy, sz, opts) -> PartSpec;
--   PartList:world(name, spec) ; PartList:extra(ExtraSpec); whole(plan) -> BuildPlan; splitInside(plan)
-- Pure: no Instances, no side effects on require.

local Geometry = require("./Geometry")

local Spec = {}

-- A part's or an extra's attributes. A table constructor is only checked against this where it is
-- the whole expected type, so a constructor handed to an optional field is written `{ ... } :: Spec.Attrs`
-- (an annotation the checker still verifies, not a way round it).
export type Attrs = { [string]: string | number | boolean }

-- A file-authored mesh (the Blender tree models): Factory makes a MeshPart of the part's size with a
-- SurfaceAppearance. Content ids are rbxassetid:// strings. The part's size is the mesh's own size.
export type MeshSpec = {
	id: string,
	colorMap: string?,
	normalMap: string?,
	roughnessMap: string?,
	alphaMode: string?, -- Enum.AlphaMode name (default Overlay)
	doubleSided: boolean?,
}

export type PartSpec = {
	name: string,
	cx: number,
	cy: number,
	cz: number,
	yaw: number, -- Roblox rotation about +Y (radians), LookVector = (-sin, 0, -cos)
	pitch: number, -- then about the part's own X
	roll: number?, -- then about the part's own Z (cylinders: the axis is local X)
	sx: number,
	sy: number,
	sz: number,
	color: { number },
	material: string,
	canCollide: boolean,
	transparency: number,
	shape: string?, -- "Block" (default) | "Cylinder" | "Ball" | "Wedge" (a WedgePart: slope rises toward local +Z)
	castShadow: boolean?, -- default: canCollide
	role: string?, -- Body, Roof, Wall, Floor, Door, Sign, Room, Station, Shelf, Pad, Furniture, Limb, Pipe, Rail, Post, Anchor, Skyline, Trim, Window, Step, Ceiling, Finish, Light
	canQuery: boolean?, -- default: transparency < 1
	attrs: Attrs?,
	mesh: MeshSpec?, -- a MeshPart instead of a Part (shape is ignored)
	inside: boolean?, -- drawn inside an enterable shell (partitions, room dressing): see BuildPlan.inside
}

-- Non-part instances, parented to the named part of the same model.
--   SurfaceGui: text on `face` (Enum.NormalId name) of `part`
--   Prompt:     an Attachment `name` at local `offset` holding a disabled ProximityPrompt placeholder
--   Attachment: `name` at local `offset` with attributes
--   Beam:       between Attachments `a` and `b` of `part`; p0/p1 are their world points (RouteCheck)
--   PointLight: `name` under `part` with `color`, `range` (studs, at most 60), `brightness`, `shadows`
export type ExtraSpec = {
	kind: string,
	part: string,
	name: string,
	text: string?,
	face: string?,
	action: string?,
	offset: { number }?,
	a: string?,
	b: string?,
	p0: { number }?,
	p1: { number }?,
	width: number?,
	color: { number }?,
	range: number?,
	brightness: number?,
	shadows: boolean?,
	attrs: Attrs?,
}

export type BuildPlan = {
	kind: string, -- "lot" | "road" | "props" | "lamps" | "skyline"
	id: string,
	category: string,
	lod: string,
	streaming: string,
	attributes: Attrs,
	parts: { PartSpec },
	extras: { ExtraSpec }?,
	-- A streamed interior (owner D44; Builders/Fitout): the parts drawn inside the shell (partitions, interior doors,
	-- room volumes, the nav anchor and every room's dressing) and their extras, kept out of the town and baked on
	-- their own (Bake.interiors -> ReplicatedStorage.Interiors), built on a client only near the building
	-- (Client/Render/InteriorView). `parts` then holds the shell alone. Spec.whole(plan) puts the two together.
	inside: { parts: { PartSpec }, extras: { ExtraSpec } }?,
}

export type Opts = {
	color: { number }?,
	material: string?,
	canCollide: boolean?,
	transparency: number?,
	yaw: number?, -- local yaw on top of the frame's
	pitch: number?,
	roll: number?,
	shape: string?,
	castShadow: boolean?,
	role: string?,
	canQuery: boolean?,
	attrs: Attrs?,
	mesh: MeshSpec?,
}

export type PartList = {
	parts: { PartSpec },
	extras: { ExtraSpec },
	names: { [string]: boolean },
	inside: boolean?, -- while true, every part added is marked `inside` (Shell, Furnish)
	-- while set, every part added is named with this in front, and every extra added names its part so (a storey of
	-- a building above its ground floor: Builders/Condo, Spec.storeyOf)
	prefix: string?,
	add: (
		self: PartList,
		f: Geometry.Frame,
		name: string,
		mx: number,
		my: number,
		mz: number,
		sx: number,
		sy: number,
		sz: number,
		o: Opts?
	) -> PartSpec,
	world: (self: PartList, spec: PartSpec) -> PartSpec,
	extra: (self: PartList, e: ExtraSpec) -> (),
}

local GREY = { 200, 200, 200 }

local function world(self: PartList, spec: PartSpec): PartSpec
	if self.prefix then
		spec.name = self.prefix .. spec.name
	end
	if self.names[spec.name] then
		error("Spec: duplicate part name " .. spec.name)
	end
	self.names[spec.name] = true
	if self.inside then
		spec.inside = true
	end
	table.insert(self.parts, spec)
	return spec
end

local function add(
	self: PartList,
	f: Geometry.Frame,
	name: string,
	mx: number,
	my: number,
	mz: number,
	sx: number,
	sy: number,
	sz: number,
	o: Opts?
): PartSpec
	local opts: Opts = o or {}
	local wx, wy, wz = Geometry.point(f, mx, my, mz)
	return world(self, {
		name = name,
		cx = wx,
		cy = wy,
		cz = wz,
		yaw = f.yaw + (opts.yaw or 0),
		pitch = opts.pitch or 0,
		roll = opts.roll,
		sx = math.max(sx, 0.05),
		sy = math.max(sy, 0.05),
		sz = math.max(sz, 0.05),
		color = opts.color or GREY,
		material = opts.material or "SmoothPlastic",
		canCollide = if opts.canCollide == nil then true else opts.canCollide,
		transparency = opts.transparency or 0,
		shape = opts.shape,
		castShadow = opts.castShadow,
		role = opts.role,
		canQuery = opts.canQuery,
		attrs = opts.attrs,
		mesh = opts.mesh,
	})
end

local function extra(self: PartList, e: ExtraSpec)
	if self.prefix then
		e.part = self.prefix .. e.part
	end
	table.insert(self.extras, e)
end

-- What a builder family gets for one lot (model-local studs: mx across along the model's RightVector,
-- mz toward the back; the front face is at mz = -D/2).
export type LotCtx = {
	lot: any,
	kit: any,
	frame: Geometry.Frame,
	W: number, -- local width (studs) across the front
	D: number, -- local depth (studs)
	seat: number, -- ground height (studs) the lot sits on
	params: { [string]: any },
	list: PartList,
	building: any?, -- generated/Buildings record (Hospital, PoliceStation)
	interior: any?, -- generated/Interiors template (FRB houses)
	attributes: Attrs,
	palette: any?, -- Palette.Look (the v5.4 colours and materials for this lot)
}

Spec.SPU = 2.5 -- studs per HTML unit (Config/Units; W1 data stays in HTML units, builders scale here)

-- A plan without extras has these (so a loop over `plan.extras or Spec.NO_EXTRAS` is typed).
Spec.NO_EXTRAS = table.freeze({}) :: { ExtraSpec }

-- Adds `n` to a counting attribute (one that is not there yet counts from 0).
function Spec.bump(attributes: Attrs, key: string, n: number)
	local have = attributes[key]
	attributes[key] = (if type(have) == "number" then have else 0) + n
end

-- The whole plan of a lot whose interior is streamed (BuildPlan.inside): the shell's parts and extras followed by
-- the inside's, as one plan (what the interior checks read). Any other plan is returned as it is.
function Spec.whole(plan: BuildPlan): BuildPlan
	local inside = plan.inside
	if inside == nil then
		return plan
	end
	local parts = table.clone(plan.parts)
	table.move(inside.parts, 1, #inside.parts, #parts + 1, parts)
	local extras = table.clone(plan.extras or Spec.NO_EXTRAS)
	table.move(inside.extras, 1, #inside.extras, #extras + 1, extras)
	local out = table.clone(plan)
	out.parts, out.extras, out.inside = parts, extras, nil
	return out
end

-- A building of several storeys (Builders/Condo; attribute Storeys): the parts and extras of storey k >= 2 are named
-- with Spec.storeyPrefix(k) in front (PartList.prefix); the ground storey's and the shell's are not.
function Spec.storeyPrefix(k: number): string
	return `F{k}_`
end

-- The storey a part's name puts it on (1 without a storey prefix).
function Spec.storeyOf(name: string): number
	local k = string.match(name, "^F(%d+)_")
	return if k then tonumber(k) :: number else 1
end

-- One plan per storey, for the checks that read one floor at a time (WorldGen/InteriorCheck): the ground storey is
-- every part without a storey prefix; storey k >= 2 is its own parts and extras with the prefix taken off (so its
-- floor slab is "Floor", its nav anchor "Nav") and the shell's outer walls. A plan of one storey is returned as it is.
function Spec.storeys(plan: BuildPlan): { BuildPlan }
	local n = plan.attributes.Storeys
	if type(n) ~= "number" or n < 2 then
		return { plan }
	end
	local out: { BuildPlan } = {}
	for k = 1, n do
		local parts: { PartSpec } = {}
		local extras: { ExtraSpec } = {}
		local pre = Spec.storeyPrefix(k)
		for _, s in plan.parts do
			local on = Spec.storeyOf(s.name)
			local outerWall = s.role == "Wall" and s.canCollide and string.sub(s.name, 1, 4) == "Wall"
			if on == k and k > 1 then
				local c = table.clone(s)
				c.name = string.sub(s.name, #pre + 1)
				table.insert(parts, c)
			elseif on == k or (on == 1 and outerWall) then
				table.insert(parts, s)
			end
		end
		for _, e in plan.extras or Spec.NO_EXTRAS do
			if Spec.storeyOf(e.part) == k then
				local c = table.clone(e)
				if k > 1 then
					c.part = string.sub(e.part, #pre + 1)
				end
				table.insert(extras, c)
			end
		end
		local v = table.clone(plan)
		v.parts, v.extras, v.inside = parts, extras, nil
		table.insert(out, v)
	end
	return out
end

-- Moves the parts marked `inside` (and the extras on them) out of `plan.parts` into `plan.inside`.
function Spec.splitInside(plan: BuildPlan)
	local keep, moved, names = {}, {}, {}
	for _, s in plan.parts do
		if s.inside then
			table.insert(moved, s)
			names[s.name] = true
		else
			table.insert(keep, s)
		end
	end
	local keepX, movedX = {}, {}
	for _, e in plan.extras or Spec.NO_EXTRAS do
		table.insert(if names[e.part] then movedX else keepX, e)
	end
	plan.parts, plan.extras = keep, keepX
	plan.inside = { parts = moved, extras = movedX }
end

function Spec.list(): PartList
	return { parts = {}, extras = {}, names = {}, add = add, world = world, extra = extra } :: PartList
end

return Spec
