--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Controllers.Drone
-- The police drone's device controller (BUILD_PLAN §1.5 Devices, §4.4 #5; the S11 test drone
-- folded into Shared/Movement/DroneMotor): WASD fly camera-relative on the level, Space/E up,
-- Ctrl/Q down, Shift boost; the client owns the drone root through BodyDriver. Streaming follows
-- Player.ReplicationFocus, which the server points at this root while flying (F-13).
-- Owner D46 (smooth, no jitter): the motor runs in the render step just before the camera (BodyDriver.driveRender, as
-- the squirrel's), so every frame draws the pose the motor just computed and the camera follows that same pose, at any
-- frame rate (a pose written at the physics rate was drawn a step late and stuttered against a faster screen). The
-- drone is drawn banked and pitched (DroneMotor's pitch and roll). The server holds a parked drone up with its own
-- HoverForce (Server/Actors/DeviceService) so it does not drop in the moment between being handed over and this
-- controller starting; flying, this client switches that force off on its own copy (the owner's copy is the one that
-- simulates) and BodyDriver's anti-gravity takes over; it is switched back on when the flight ends.
-- Interface: start(drone, metrics, ctx) -> stop(); ctx = { world, input, params? }
-- No side effects on require.

local Import = require("../Import")
local DroneMotor = Import.shared("Movement/DroneMotor") :: typeof(require("../../shared/Movement/DroneMotor"))
local Units = Import.shared("Config/Units") :: typeof(require("../../shared/Config/Units"))
local BodyDriver = require("./BodyDriver")

local Drone = {}

Drone.HOVER_FORCE = "HoverForce" -- (the server's VectorForce on the drone root, Server/Actors/DeviceService)

function Drone.start(drone: Model, metrics: { [string]: any }, ctx: { [string]: any }): () -> ()
	local root = drone.PrimaryPart
	if root == nil then
		return function() end
	end
	local p = root.Position
	local state = DroneMotor.new(p.X, p.Y, p.Z, BodyDriver.rootYawHtml(root))
	local world = { groundAt = ctx.world.groundAt, clamp = ctx.world.clamp }
	local input = ctx.input
	local hover = root:FindFirstChild(Drone.HOVER_FORCE)
	if hover and hover:IsA("VectorForce") then
		hover.Enabled = false
	end
	local fly = DroneMotor.idleInput(0) -- (one table, refilled every frame)
	local stopDriving = BodyDriver.driveRender(root, function(dt: number)
		local f = input:sample(BodyDriver.cameraYawHtml())
		fly.fw, fly.side, fly.up, fly.boost, fly.cameraYaw = f.fw, f.side, f.up, f.sprint, f.cameraYaw
		DroneMotor.step(state, fly, dt, world, ctx.params)
		metrics.droneAltitude = state.y
		local cf = Units.yawCFrame(state.yaw, Vector3.new(state.x, state.y, state.z))
			* CFrame.Angles(state.pitch, 0, state.roll)
		return cf, Vector3.new(state.vx, state.vy, state.vz)
	end)
	return function()
		stopDriving()
		if hover and hover:IsA("VectorForce") and hover.Parent then
			hover.Enabled = true
		end
	end
end

return Drone
