--!strict
-- tools/bake/sewers/Water: the water in the storm drains (mild: a trickle; brief v2 decision 24). D54 (docs/design/
-- d54_streams_and_water.md §5): murkier green and a little more see-through, over the dark silt bed
-- (Section.PALETTE.silt: the ChannelBed under it), a little more shine so the lamps glint on it, a slow grey scum
-- drifting on it (a Texture of the engine's own soft puff, tagged DRIFT_TAG: Client/World/WaterView slides it), and
-- small splashes where an outlet's trickle meets it (a ParticleEmitter on an Attachment, no sound: the drains stay
-- quiet, BRIEF_ADDENDUM D50, and their sound cues are Client/World/SewerAmbience's alone).
-- Never collides, never queried.
-- Interface: channel(kit, parent, frame, z0, z1, section); patch(kit, parent, frame, x0, x1, z0, z1, section);
--   sump(kit, parent, frame, half, top); fall(kit, parent, frame, x, y0, y1, z, width); Water.COLOUR, TRANSPARENCY,
--   REFLECTANCE, SCUM, DRIFT_TAG

local Kit = require("./Kit")

local Water = {}

Water.COLOUR = { 70, 94, 68 }
Water.MATERIAL = "SmoothPlastic"
Water.TRANSPARENCY = 0.3
Water.REFLECTANCE = 0.26
Water.DRIFT_TAG = "WaterDrift" -- Client/World/WaterView.DRIFT_TAG
Water.SCUM = table.freeze({
	texture = "rbxasset://textures/particles/smoke_main.dds", -- the engine's own (the Smoke texture): no upload
	colour = { 150, 154, 140 },
	transparency = 0.78,
	tileU = 2.6,
	tileV = 4.4,
	drift = 0.22, -- studs a second along the channel
})
local OPTS: Kit.Opts =
	{ visual = true, transparency = Water.TRANSPARENCY, reflectance = Water.REFLECTANCE, shadow = false }

-- the slow scum on a water part's top
local function scum(kit: Kit.Kit, p: any)
	local roblox = kit.roblox
	local S = Water.SCUM
	local t = roblox.Instance.new("Texture")
	t.Name = "Scum"
	t.Texture = S.texture
	t.Face = roblox.Enum.NormalId.Top
	t.StudsPerTileU = S.tileU
	t.StudsPerTileV = S.tileV
	t.Transparency = S.transparency
	t.Color3 = roblox.Color3.fromRGB(S.colour[1], S.colour[2], S.colour[3])
	t:SetAttribute("DriftV", S.drift)
	t:AddTag(Water.DRIFT_TAG)
	t.Parent = p
end

local function water(kit: Kit.Kit, parent: any, frame: any, x0: number, x1: number, top: number, z0: number, z1: number)
	local p = kit:box(parent, "Water", frame, x0, x1, top - 0.1, top, z0, z1, Water.COLOUR, Water.MATERIAL, OPTS)
	scum(kit, p)
	return p
end

-- the channel between the walkways, its surface at the section's water level (studs under the walkway top)
function Water.channel(kit: Kit.Kit, parent: any, frame: any, z0: number, z1: number, section: any): any?
	if section.water == nil then
		return nil
	end
	local half = section.walkway[1] - 0.02
	return water(kit, parent, frame, -half, half, section.water, z0, z1)
end

-- a patch of the channel's water (frame-local x0..x1, z0..z1: a bend room's corner)
function Water.patch(
	kit: Kit.Kit,
	parent: any,
	frame: any,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	section: any
): any?
	if section.water == nil then
		return nil
	end
	return water(kit, parent, frame, x0, x1, section.water, z0, z1)
end

-- the still water in the junction's sump, under its grate
function Water.sump(kit: Kit.Kit, parent: any, frame: any, half: number, top: number): any
	return water(kit, parent, frame, -half, half, top, -half, half)
end

-- a thin fall of water from an outlet into the channel (frame-local x, from y1 down to y0, at z), and its splash
function Water.fall(
	kit: Kit.Kit,
	parent: any,
	frame: any,
	x: number,
	y0: number,
	y1: number,
	z: number,
	width: number
): any
	local o: Kit.Opts = table.clone(OPTS)
	o.transparency = 0.45
	local p = kit:box(
		parent,
		"WaterFall",
		frame,
		x - width / 2,
		x + width / 2,
		y0,
		y1,
		z - 0.04,
		z + 0.04,
		{ 168, 190, 186 },
		Water.MATERIAL,
		o
	)
	local roblox = kit.roblox
	local a = roblox.Instance.new("Attachment")
	a.Name = "Splash"
	a.CFrame = roblox.CFrame.new(0, -(y1 - y0) / 2, 0)
	a.Parent = p
	local e = roblox.Instance.new("ParticleEmitter")
	e.Name = "Splash"
	e.Texture = Water.SCUM.texture
	e.Color = roblox.ColorSequence.new(roblox.Color3.fromRGB(190, 204, 196))
	e.EmissionDirection = roblox.Enum.NormalId.Top
	e.Rate = 8
	e.Speed = roblox.NumberRange.new(1.5, 3)
	e.SpreadAngle = roblox.Vector2.new(60, 60)
	e.Acceleration = roblox.Vector3.new(0, -30, 0)
	e.Lifetime = roblox.NumberRange.new(0.3, 0.5)
	e.Size = roblox.NumberSequence.new(0.12, 0.22)
	e.Transparency = roblox.NumberSequence.new(0.35, 1)
	e.Parent = a
	return p
end

return Water
