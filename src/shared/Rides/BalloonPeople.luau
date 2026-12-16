--!strict
-- ReplicatedStorage.Shared.Rides.BalloonPeople
-- The hot air balloon's two kinds of people, drawn from a few parts on every client (Client/Rides/BalloonView; owner
-- D48): the pilot in each basket at the pilot's socket, in the attendant's jacket (Avatar/PeopleLooks "attendant")
-- with a cap in the envelope's red, an arm up at the burner while it burns; and the attendant on each station's
-- pad, idle, no dialogue, in the same jacket and a cap of the jacket's colour. Part-built like the town's riders
-- (Vehicles/RidePuppet): a round head with eyes, a jacket body, arms, legs and shoes; no Humanoid, nothing collides.
-- The figure's frame: origin between its feet, +Y up, +Z the way it faces.
-- Interface: figure(role, index) -> { Part } ("pilot" | "attendant"); armUp(part, grip?) -> Part (the burner arm
--   raised: the hand on the blast valve's grip, the arm from the shoulder to it); gripFor(pilot socket) -> { x, y, z }
--   (the grip in the pilot figure's frame); PARTS (parts a figure has); CAP (the pilot's cap colour); SHOULDER_R;
--   GRIP (the art's grip, balloon frame)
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
-- The blast valve's rubber grip the pilot pulls (balloon frame: the art's, tools/blender/balloon/balloon.py
-- build_burner, the +X can's grip from (0.58, 6.94, -0.96) to (0.58, 6.74, -1.12)): its middle.
BalloonPeople.GRIP = table.freeze({ 0.58, 6.84, -1.04 })
BalloonPeople.SHOULDER_R = table.freeze({ 0.9, 3.8, 0 }) -- the right arm's shoulder (figure frame: the arm's top)
BalloonPeople.HAND_R = 0.25 -- the hand's radius (a ball); the arm reaches into it by HAND_IN
BalloonPeople.HAND_IN = 0.1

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

-- The grip (GRIP, balloon frame) in the frame of a pilot standing at `socket` ({ x, y, z, yaw }: the figure's
-- frame is CFrame.new(x, y, z) * CFrame.Angles(0, yaw + pi, 0), its face +Z: Client/Rides/BalloonView).
function BalloonPeople.gripFor(socket: { number }): { number }
	local g = BalloonPeople.GRIP
	local a = socket[4] + math.pi
	local dx, dy, dz = g[1] - socket[1], g[2] - socket[2], g[3] - socket[3]
	-- (the inverse of a turn by a about Y)
	local c, s = math.cos(a), math.sin(a)
	return { dx * c - dz * s, dy, dx * s + dz * c }
end

-- The right arm swung up to the burner's valve (the pilot, while the burner burns): the hand on the grip (`grip`,
-- the figure's frame; default the art's for the art's pilot socket) and the arm from the shoulder to it, as long as
-- that takes (the 5.2-stud figure's own arm would stop a stud short of a valve 6.8 up).
function BalloonPeople.armUp(p: Part, grip: { number }?): Part
	local g = grip or BalloonPeople.gripFor({ 0, 0, -1.85, math.pi })
	if p.name == "ArmR" then
		local sh = BalloonPeople.SHOULDER_R
		local dx, dy, dz = g[1] - sh[1], g[2] - sh[2], g[3] - sh[3]
		local len = math.sqrt(dx * dx + dy * dy + dz * dz)
		local ux, uy, uz = dx / len, dy / len, dz / len
		-- the arm's end, inside the hand
		local reach = len - BalloonPeople.HAND_R + BalloonPeople.HAND_IN
		-- its +Y along the arm: CFrame.Angles(pitch, 0, roll) carries +Y to (-sin roll, cos roll cos pitch, cos roll
		-- sin pitch)
		local roll = math.asin(math.clamp(-ux, -1, 1))
		local pitch = math.atan2(uz, uy)
		return {
			name = p.name,
			size = { p.size[1], reach, p.size[3] },
			at = { sh[1] + ux * reach / 2, sh[2] + uy * reach / 2, sh[3] + uz * reach / 2 },
			pitch = pitch,
			roll = roll,
			color = p.color,
			material = p.material,
		}
	elseif p.name == "HandR" then
		return { name = p.name, size = p.size, at = { g[1], g[2], g[3] }, color = p.color, shape = p.shape }
	end
	return p
end

return BalloonPeople
