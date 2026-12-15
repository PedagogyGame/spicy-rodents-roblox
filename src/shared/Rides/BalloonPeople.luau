--!strict
-- ReplicatedStorage.Shared.Rides.BalloonPeople
-- The hot air balloon's two kinds of people, drawn from a few parts on every client (Client/Rides/BalloonView; owner
-- D48): the pilot in each basket at the pilot's socket, in the attendant's jacket (Avatar/PeopleLooks "attendant")
-- with a cap in the envelope's red, an arm up at the burner while it burns; and the attendant on each station's
-- pad, idle, no dialogue, in the same jacket and a cap of the jacket's colour. Part-built like the town's riders
-- (Vehicles/RidePuppet): a round head with eyes, a jacket body, arms, legs and shoes; no Humanoid, nothing collides.
-- The figure's frame: origin between its feet, +Y up, +Z the way it faces.
-- Interface: figure(role, index) -> { Part } ("pilot" | "attendant"); armUp(part) -> Part (the burner arm raised);
--   PARTS (parts a figure has); CAP (the pilot's cap colour)
-- Pure. No side effects on require.

local PeopleLooks = require("../Avatar/PeopleLooks")
local PartBuilder = require("../Avatar/PartBuilder")

export type Rgb = PartBuilder.Rgb
export type Part = {
	name: string,
	size: { number },
	at: { number }, -- the part's centre in the figure's frame
	pitch: number?, -- radians about the figure's X (an arm swung up)
	roll: number?, -- radians about the figure's Z (the cap's cylinder stood upright)
	color: Rgb,
	shape: string?, -- "Block" (default) | "Ball" | "Cylinder" (axis along X)
	material: string?,
}

local BalloonPeople = {}

BalloonPeople.CAP = PartBuilder.hex("#c4342c") -- the envelope's red
BalloonPeople.PARTS = 13

local function shade(c: Rgb, f: number): Rgb
	return { r = c.r * f, g = c.g * f, b = c.b * f }
end

function BalloonPeople.figure(role: string, index: number): { Part }
	local dress = PeopleLooks.dress("attendant", index)
	local c = dress.colours
	local cap = if role == "pilot" then BalloonPeople.CAP else shade(c.shirt, 0.8)
	local dark = PartBuilder.hex("#2a2622")
	local parts: { Part } = {
		{ name = "LegL", size = { 0.55, 2.0, 0.6 }, at = { -0.32, 1.15, 0 }, color = c.pants },
		{ name = "LegR", size = { 0.55, 2.0, 0.6 }, at = { 0.32, 1.15, 0 }, color = c.pants },
		{ name = "ShoeL", size = { 0.6, 0.35, 0.85 }, at = { -0.32, 0.17, 0.1 }, color = dark },
		{ name = "ShoeR", size = { 0.6, 0.35, 0.85 }, at = { 0.32, 0.17, 0.1 }, color = dark },
		{ name = "Torso", size = { 1.5, 1.8, 0.85 }, at = { 0, 3.0, 0 }, color = c.shirt, material = "Fabric" },
		{ name = "ArmL", size = { 0.45, 1.7, 0.5 }, at = { -0.98, 2.95, 0 }, color = c.shirt, material = "Fabric" },
		{ name = "ArmR", size = { 0.45, 1.7, 0.5 }, at = { 0.98, 2.95, 0 }, color = c.shirt, material = "Fabric" },
		{ name = "HandL", size = { 0.5, 0.5, 0.5 }, at = { -0.98, 1.95, 0 }, color = c.skin, shape = "Ball" },
		{ name = "HandR", size = { 0.5, 0.5, 0.5 }, at = { 0.98, 1.95, 0 }, color = c.skin, shape = "Ball" },
		{ name = "Head", size = { 1.25, 1.25, 1.25 }, at = { 0, 4.5, 0 }, color = c.skin, shape = "Ball" },
		{
			name = "Cap",
			size = { 0.45, 1.3, 1.3 },
			at = { 0, 5.0, 0 },
			roll = math.pi / 2,
			color = cap,
			shape = "Cylinder",
		},
		{ name = "Brim", size = { 1.0, 0.12, 0.6 }, at = { 0, 4.85, 0.75 }, color = cap },
		{ name = "Eyes", size = { 0.6, 0.16, 0.1 }, at = { 0, 4.6, 0.6 }, color = dark },
	}
	return parts
end

-- The right arm swung up to the burner's valve (the pilot, while the burner burns): the arm and its hand.
function BalloonPeople.armUp(p: Part): Part
	if p.name == "ArmR" then
		return { name = p.name, size = p.size, at = { 0.98, 4.6, 0.25 }, pitch = math.rad(170), color = p.color }
	elseif p.name == "HandR" then
		return { name = p.name, size = p.size, at = { 0.98, 5.5, 0.35 }, color = p.color, shape = p.shape }
	end
	return p
end

return BalloonPeople
