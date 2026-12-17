--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Possession.PossessionClient
-- Client half of possession (BUILD_PLAN §1.5, D1, D3; spike S2, extended in W1 §4.4 #5). On
-- `Granted` it finds the body (player.Character, or by ActorId while it streams in), records the gap
-- between where this client renders the body and the server's snapshot, starts the species
-- controller (human: Humanoid + handoff hold; squirrel and rodent: SquirrelMotor; fox and deer:
-- QuadrupedMotor), applies the camera from CameraPolicy and shows the HUD line for that body. On
-- `Released` it stops the controller and parks the camera. Devices (§1.5): `DeviceGranted` switches
-- to the Vehicle or Drone controller and the vehicle / drone camera while the body stays possessed;
-- `DeviceReleased` returns to the body. E asks the server to enter the nearest vehicle or get out (people only);
-- V toggles first person where CameraPolicy allows it. The Roblox menu's Reset is routed to the
-- server's recovery through StarterGui:SetCore("ResetButtonCallback", BindableEvent): it never kills
-- or respawns a body.
-- No side effects on require.
-- The server's squirrel validator: one Controllers/MotorLink for the session (Net "Squirrel.State" up, "Correction"
-- down), its motor epoch set from each Granted's motorEpoch and handed to every squirrel controller.
-- Robustness (W1 client review): remotes are awaited with timeouts and a missing one is said on
-- screen; the body is awaited up to 15 s while it streams in (the server also makes it persistent for
-- its driver); the default character controls are on for a person on foot and off in a vehicle or the
-- drone (the standing officer no longer walks off while the drone flies); E, V and Reset always answer
-- on screen; device refusals are said in plain words (reasonText).
-- The sky lift (Server/Rides/SkyLiftService, Client/Rides/SkyLiftView): DeviceGranted { device = "ride", kind =
-- "gondola", cabin, seat, to } has no model (every screen draws the cabins from the shared clock): the walking
-- controller stops, the camera goes to the seat's eye in first person with free look (V: the cabin from outside),
-- the HUD says where it is going and how long, and E says you get off at the other end. DeviceReleased
-- ("ride_end", "ride_left") gives the legs and the usual camera back on the platform. While the Lookout's telescope
-- is up (Client/Rides/Telescope) E and Q are its keys.
-- The town's shared little vehicles (owner D29): UI/RideHint shows "E  ride" by a free one within reach (on a touch
-- screen a RIDE button, and GET OFF while riding: the same E). The golf cart seats two (owner D30): DeviceGranted
-- { device = "passenger", model, kind } sits this body beside its driver: no controller (the driver drives), the legs
-- and jump off, the camera follows the body (V first person), and E or GET OFF gets off (DeviceReleased "exit").
-- Interface: start(opts) -> Client; Client.metrics, Client.markRequest(), Client.current(), Client.refreshCamera(),
--   Client.flushInput(), Client.state() -> { species, variant, device, decision }; controllerFor(species) -> string (pure);
--   reasonText(why) -> string? (pure; nil = say nothing); rideTarget(mode, cabin, seat, view) -> Model?;
--   rideWords(to, kind?) -> string (pure); resetWords(hasBody, device, to, kind?) -> string? (pure)
-- The hot air balloon (owner D48; Server/Rides/BalloonService, Client/Rides/BalloonView) is a ride the same way:
-- DeviceGranted { device = "ride", kind = "balloon", balloon (= cabin), seat, to, toName }: the camera rides the
-- place's EyeSocket in the local basket (V: the whole balloon), the HUD counts down (BalloonView.hudFor).
-- The trolley (owner D52; Server/Rides/TramService, Client/Rides/TramView) too: DeviceGranted { device = "ride", kind =
-- "trolley", cabin, seat }: the camera rides the place's eye on the trolley as drawn here (V: the whole car), the HUD
-- names the stop it stands at or the next one, and E (the stop's prompt) or the jump key (TramView.leave) gets off at a
-- stop; the server says when that is not now.

local Import = require("../Import")
local PossessionState =
	Import.shared("Actors/PossessionState") :: typeof(require("../../shared/Actors/PossessionState"))
local CameraRig = require("../Camera/CameraRig")
local CameraPolicy = require("../Camera/CameraPolicy")
local InputMap = require("../Input/InputMap")
local ClientWorld = require("../World/ClientWorld")
local Human = require("../Controllers/Human")
local Squirrel = require("../Controllers/Squirrel")
local Quadruped = require("../Controllers/Quadruped")
local Vehicle = require("../Controllers/Vehicle")
local Drone = require("../Controllers/Drone")
local MotorLink = require("../Controllers/MotorLink")
local MotorHealth = require("../Controllers/MotorHealth")
local SkyLiftView = require("../Rides/SkyLiftView")
local BalloonView = require("../Rides/BalloonView")
local TramView = require("../Rides/TramView")
local Telescope = require("../Rides/Telescope")
local RideHint = require("../UI/RideHint")

export type Opts = {
	bodies: Instance, -- the folder holding every body
	overview: { position: Vector3, lookAt: Vector3 }?, -- camera when driving nothing
	hud: { set: (string, string) -> (), toast: (string, number?) -> (), meter: ((number?, boolean?) -> ())? }?,
}

export type Client = {
	metrics: { [string]: any },
	markRequest: () -> (),
	current: () -> Model?,
	refreshCamera: () -> (),
	flushInput: () -> (),
	state: () -> { [string]: any },
}

local PossessionClient = {}

local TITLES = {
	human = "You are a townsperson",
	squirrel = "You are a squirrel",
	rodent = "You are the spicy rodent",
	fox = "You are the fox",
	deer = "You are a deer",
}

-- controllerFor(species, variant?): which controller drives a body (pure; Lune-tested).
function PossessionClient.controllerFor(species: string, variant: string?): string
	if species == "human" then
		return "human"
	elseif species == "squirrel" or species == "rodent" or variant == "spicy" then
		return "squirrel"
	end
	return "quadruped"
end

-- Plain words for the server's device and release reasons (pure; Lune and the Playtest smoke check
-- it). nil means say nothing (a normal exit).
local REASONS: { [string]: string } = {
	exit = "",
	swap = "",
	release = "",
	["no vehicle within reach"] = "No car or drone within reach: walk right up to it, then press E",
	["only people drive"] = "Only people can drive. Pick Townsperson or Police from the menu (M)",
	["the drone is in use"] = "Someone else is flying the drone",
	["no body"] = "Pick a body from the menu first (M)",
	["doctors only"] = "Only doctors drive the ambulances. Pick Doctor from the menu (M)",
	["cannot"] = "You cannot get in right now",
	ride_end = "", -- the sky lift: the arrival words come as their own notice
	ride_left = "",
}
function PossessionClient.reasonText(why: string?): string?
	if why == nil then
		return nil
	end
	local t = REASONS[why]
	if t == "" then
		return nil
	end
	if t then
		return t
	end
	if string.find(why, "key", 1, true) then
		return "That car is locked: police cars are for officers (pick Police)"
	end
	if string.match(why, "^%u") and string.sub(why, -1) == "." then
		return why -- (a whole sentence from the server: D30's ambulances say why not themselves)
	end
	return `Cannot do that: {why}`
end

-- What the camera rides with on the sky lift: the seat (its EyeSocket) in first person, the whole cabin from
-- outside. `view` is Client/Rides/SkyLiftView (its local cabins); nil until the cabin template has streamed in.
function PossessionClient.rideTarget(mode: string, cabin: number, seat: number, view: any): Model?
	if mode == "vehicleFirst" then
		return view.seatModel(cabin, seat)
	end
	return view.cabinModel(cabin)
end

-- What E says in a cabin (there is no getting off between the stations).
-- What Reset says instead of moving the body (pure): nil when it should move it to a safe spot. A rider is not
-- moved (the server refuses too): the words say where the cabin will let them off.
function PossessionClient.resetWords(hasBody: boolean, device: string?, to: string?, kind: string?): string?
	if not hasBody then
		return "Nothing to reset: pick a body from the menu (M)"
	end
	if device == "ride" then
		return PossessionClient.rideWords(to, kind)
	end
	return nil
end

function PossessionClient.rideWords(to: string?, kind: string?): string
	if kind == "balloon" then
		return `You are in the balloon: it sets you down at {to or "the next station"}`
	end
	if kind == "trolley" then
		return "You are on the trolley: E or Space at a stop to get off"
	end
	return if to == "base"
		then "You are on the sky lift: you get off at the bottom"
		else "You are on the sky lift: you get off at the top"
end

local function findBody(player: Player, bodies: Instance, actorId: string, timeout: number): Model?
	local deadline = os.clock() + timeout
	repeat
		local c = player.Character
		if c and c:GetAttribute(PossessionState.ATTR.ActorId) == actorId then
			return c
		end
		for _, child in bodies:GetChildren() do
			if child:IsA("Model") and child:GetAttribute(PossessionState.ATTR.ActorId) == actorId then
				return child
			end
		end
		task.wait(0.05)
	until os.clock() > deadline
	return nil
end

-- the body's root (parts of a streamed model can arrive a moment after the model)
local function rootOf(model: Model, timeout: number): BasePart?
	local deadline = os.clock() + timeout
	while model.PrimaryPart == nil and os.clock() < deadline and model.Parent ~= nil do
		task.wait(0.05)
	end
	return model.PrimaryPart
end

-- SetCore fails until the CoreScripts have registered the callback; retry for a while.
local function routeReset(onReset: () -> ())
	local StarterGui = game:GetService("StarterGui")
	local bindable = Instance.new("BindableEvent")
	bindable.Event:Connect(onReset)
	task.spawn(function()
		for _ = 1, 50 do
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", bindable)
			end)
			if ok then
				return
			end
			task.wait(0.2)
		end
		warn("PossessionClient: could not route the Reset button")
	end)
end

function PossessionClient.start(opts: Opts): Client
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local player = Players.LocalPlayer
	local hud = opts.hud
	if hud then
		hud.set("Connecting to the town…", "Waiting for the server to hand you a body")
	end
	local function need(parent: Instance?, name: string): Instance
		local found = if parent then parent:WaitForChild(name, 30) else nil
		if found == nil then
			if hud then
				hud.set("The game did not finish starting", `Missing {name}: press F9 and send the red lines`)
			end
			error(`PossessionClient: {name} missing after 30 s`)
		end
		return found :: Instance
	end
	local net = need(ReplicatedStorage, PossessionState.NET.folder)
	local granted = need(net, PossessionState.NET.Granted) :: RemoteEvent
	local released = need(net, PossessionState.NET.Released) :: RemoteEvent
	local recover = need(net, PossessionState.NET.Recover) :: RemoteEvent
	local deviceGranted = net:FindFirstChild(PossessionState.NET.DeviceGranted) :: RemoteEvent?
	local deviceReleased = net:FindFirstChild(PossessionState.NET.DeviceReleased) :: RemoteEvent?
	local deviceRequest = net:FindFirstChild(PossessionState.NET.DeviceRequest) :: RemoteEvent?

	local world = ClientWorld.get()
	world.ignore({ opts.bodies })
	-- the held squirrel's line to the server's validator (Controllers/MotorLink): Net "Squirrel.State" up, "Correction"
	-- down; one for the session, so the sequence and the motor clock run on from body to body
	local wire = ReplicatedStorage:WaitForChild("Net", 10)
	local up = if wire then wire:FindFirstChild("Squirrel.State") else nil
	local down = if wire then wire:FindFirstChild("Correction") else nil
	local link = MotorLink.new(function(b: buffer)
		if up then
			(up :: any):FireServer(b)
			MotorHealth.sent() -- (the owner's movement panel: packets sent a second)
		end
	end)
	if down then
		(down :: RemoteEvent).OnClientEvent:Connect(function(msg: any)
			link:offer(msg)
		end)
	end
	local input = InputMap.start()
	local function toast(text: string, seconds: number?)
		if hud then
			hud.toast(text, seconds)
		end
	end
	CameraRig.notify = function(text: string) -- "Camera look: inverted" on I
		toast(text, 2.5)
	end
	-- no body yet (the join hands a townsperson; until then): a parked view of the town, never the void
	if player.Character == nil and opts.overview then
		CameraRig.overview(opts.overview.position, opts.overview.lookAt)
	end

	local metrics: { [string]: any } = { handoffs = 0, resets = 0 }
	local requestAt: number? = nil
	local stopController: (() -> ())? = nil
	local body: Model? = nil
	local payloadNow: { [string]: any }? = nil
	local device: { device: string, model: Model?, kind: string?, cabin: number?, seat: number?, to: string?, toIndex: number? }? =
		nil
	local rideConn: RBXScriptConnection? = nil
	local fpToggle = false
	local decision: { [string]: any } = CameraPolicy.modeFor({})
	local zoneConn: RBXScriptConnection? = nil

	local function stop()
		local s = stopController
		stopController = nil
		if s then
			s()
		end
	end

	local function setJump(on: boolean)
		local b = body
		local hum = if b then b:FindFirstChildOfClass("Humanoid") else nil
		if hum then
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, on)
		end
	end

	-- the ride's HUD: where the cabin is going and the seconds to the platform (Client/Rides/SkyLiftView)
	local function rideHud()
		local d = device
		if hud and d and d.kind == "trolley" then
			local title, hint = TramView.hudFor()
			hud.set(title, hint)
		elseif hud and d and d.kind == "balloon" then
			local t = BalloonView.clock()
			if t then
				local title, hint = BalloonView.hudFor(d.cabin or 1, t, d.toIndex)
				hud.set(title, hint)
			else
				hud.set("Balloon", BalloonView.BOARD_LINE)
			end
		elseif hud and d then
			local t = SkyLiftView.clock()
			if t then
				local title, hint = SkyLiftView.hudFor(d.cabin or 1, t)
				hud.set(title, hint)
			else
				hud.set("Sky lift", SkyLiftView.BOARD_LINE)
			end
		end
	end

	local function applyCamera()
		local p = payloadNow
		local riding = device ~= nil and device.device == "ride"
		local ctx = {
			species = if p then (if p.variant == "spicy" then "rodent" else p.species) else nil,
			vehicle = if device and device.device == "vehicle" then device.kind elseif riding then "gondola" else nil,
			drone = device ~= nil and device.device == "drone",
			firstPersonToggle = fpToggle,
			zone = if body then body:GetAttribute("CameraZone") :: string? else nil,
			chase = if body then body:GetAttribute("ChaseLock") == true else false,
		}
		decision = CameraPolicy.modeFor(ctx)
		local d = device
		if d and riding then
			local view = if d.kind == "balloon"
				then BalloonView
				elseif d.kind == "trolley" then TramView
				else SkyLiftView
			local target = PossessionClient.rideTarget(decision.mode, d.cabin or 1, d.seat or 1, view) :: Model?
			d.model = target
			if target then
				CameraRig.apply(decision :: any, { body = body, vehicle = target, free = true })
			elseif body then
				CameraRig.follow(body) -- the cabins have not streamed in yet: the ride tick tries again
			end
		else
			CameraRig.apply(decision :: any, {
				body = body,
				vehicle = if device and device.device == "vehicle" then device.model else nil,
				drone = if device and device.device == "drone" then device.model else nil,
			})
		end
		if riding then
			rideHud()
		elseif hud then
			local role = if device
				then device.device
				elseif p then PossessionClient.controllerFor(p.species, p.variant)
				else ""
			local title = if device and device.device == "vehicle"
				then `Driving a {device.kind}`
				elseif device and device.device == "passenger" then "Riding beside the driver"
				elseif device then "Flying the police drone"
				elseif p then (TITLES[ctx.species or ""] or `You are a {p.species}`)
				else "Watching the town"
			-- the rodent is driven by the squirrel controller but has its own key (N: night vision)
			local hintRole = if role == "squirrel" and p and p.variant == "spicy" then "rodent" else role
			hud.set(title, InputMap.HINTS(hintRole))
		end
	end

	local function startBodyController(model: Model, payload: { [string]: any })
		local kind = PossessionClient.controllerFor(payload.species, payload.variant)
		local ctx = {
			world = world,
			input = input,
			species = payload.species,
			variant = payload.variant,
			toast = toast,
			meter = if hud then hud.meter else nil,
			link = link,
			-- the rodent's click goes to the duel first (Server/Combat/CombatService: the pounce's tell), with the motor
			-- clock it was made at (the server ties the motor's pounce to it on the movement packets' own clock)
			duel = function(verb: string, clock: number?, seq: number?)
				local pn = ReplicatedStorage:FindFirstChild("PlayNet")
				local r = if pn then pn:FindFirstChild("Duel") else nil
				if r and r:IsA("RemoteEvent") then
					r:FireServer(verb, clock, seq)
				end
			end,
		}
		-- a key pressed in the menu or in another body is not this body's: without this an N pressed
		-- minutes ago switched the rodent's night vision on at the handoff (and a Space made it leap)
		input:flush()
		-- the default controls walk and jump a Humanoid; motor-driven bodies have none, so this is
		-- harmless for them and needed for a person (a vehicle or the drone turned them off)
		InputMap.setCharacterControls(true)
		if kind == "human" then
			stopController = Human.start(model, payload, metrics)
		elseif kind == "squirrel" then
			stopController = Squirrel.start(model, payload, metrics, ctx)
		else
			stopController = Quadruped.start(model, payload, metrics, ctx)
		end
	end

	granted.OnClientEvent:Connect(function(payload: { [string]: any })
		local t0 = os.clock()
		stop()
		device = nil
		local found = player.Character
		if found == nil or found:GetAttribute(PossessionState.ATTR.ActorId) ~= payload.actorId then
			if hud then
				hud.set("Loading your body…", "Streaming the town around it")
			end
			found = findBody(player, opts.bodies, payload.actorId, 15)
		end
		if found == nil or rootOf(found :: Model, 5) == nil then
			warn(`PossessionClient: body {payload.actorId} did not stream in`)
			toast("Your body did not load. Press M and pick again.", 6)
			if hud then
				hud.set("Your body did not load", "Press M and pick again")
			end
			return
		end
		local model = found :: Model
		body = model
		payloadNow = payload
		payload.variant = payload.variant or model:GetAttribute("Variant")
		local root = model.PrimaryPart
		local snap = payload.snapshot
		if root then
			local rendered = root.Position
			metrics.gap = (Vector3.new(rendered.X, 0, rendered.Z) - Vector3.new(snap.x, 0, snap.z)).Magnitude
		end
		metrics.species = payload.species
		metrics.actorId = payload.actorId
		metrics.grantLatencyMs = math.floor((workspace:GetServerTimeNow() - payload.serverTime) * 1000 + 0.5)
		metrics.inputToMoveMs = nil
		metrics.handoffs += 1
		fpToggle = false
		link:setEpoch(tonumber(payload.motorEpoch) or 0)
		startBodyController(model, payload)
		applyCamera()
		-- zone changes (the squirrel entering the bowling alley's tunnel) re-pick the camera
		if zoneConn then
			zoneConn:Disconnect()
		end
		zoneConn = model:GetAttributeChangedSignal("CameraZone"):Connect(function()
			if body == model and device == nil then
				applyCamera()
			end
		end)
		local r = requestAt
		metrics.requestToControlMs = if r then math.floor((os.clock() - r) * 1000 + 0.5) else nil
		metrics.grantToControlMs = math.floor((os.clock() - t0) * 1000 + 0.5)
		requestAt = nil
	end)

	released.OnClientEvent:Connect(function(_actorId: string, why: string)
		stop()
		body = nil
		payloadNow = nil
		device = nil
		metrics.species = nil
		metrics.actorId = nil
		metrics.lastRelease = why
		local o = opts.overview
		if o then
			CameraRig.overview(o.position, o.lookAt)
		end
		if hud then
			hud.set("Watching the town", `Released ({why}). Waiting for a new body…`)
		end
	end)

	if deviceGranted then
		deviceGranted.OnClientEvent:Connect(function(info: { [string]: any })
			if info.device == "ride" then
				-- the sky lift: seated by the server, drawn here from the clock; first person on boarding
				stop()
				local balloon = info.kind == "balloon"
				device = {
					device = "ride",
					model = nil,
					kind = info.kind,
					cabin = tonumber(info.cabin),
					seat = tonumber(info.seat),
					to = if balloon then BalloonView.title(tostring(info.toName or "")) else info.to,
					toIndex = if balloon then tonumber(info.to) else nil,
				}
				setJump(false)
				InputMap.setCharacterControls(false)
				local hum = if body then body:FindFirstChildOfClass("Humanoid") else nil
				if hum then
					hum:Move(Vector3.zero)
				end
				fpToggle = true
				applyCamera()
				toast(
					if balloon
						then BalloonView.BOARD_LINE
						elseif info.kind == "trolley" then TramView.BOARD_LINE
						else SkyLiftView.BOARD_LINE,
					4
				)
				if rideConn then
					rideConn:Disconnect()
				end
				local acc = 0
				rideConn = game:GetService("RunService").Heartbeat:Connect(function(dt: number)
					local d = device
					if d == nil or d.device ~= "ride" then
						if rideConn then
							rideConn:Disconnect()
							rideConn = nil
						end
						return
					end
					acc += dt
					if acc >= 1 then
						-- once a second: the HUD's countdown; the camera again only while the cabins are loading
						-- (applying it resets the free look)
						acc = 0
						if d.model == nil then
							applyCamera()
						else
							rideHud()
						end
					end
				end)
				return
			end
			local model = info.model :: Model?
			if model == nil or rootOf(model :: Model, 3) == nil then
				-- not streamed in on this computer: get out again rather than drive nothing
				toast("The vehicle has not loaded on your screen yet: try E again in a moment", 4)
				if deviceRequest then
					deviceRequest:FireServer("interact")
				end
				return
			end
			local m = model :: Model
			stop()
			device = { device = info.device, model = m, kind = info.kind }
			setJump(false) -- Space is the handbrake / climb: never unseat the driver
			InputMap.setCharacterControls(false) -- the seated or standing body must not walk or jump
			local hum = if body then body:FindFirstChildOfClass("Humanoid") else nil
			if hum then
				hum:Move(Vector3.zero)
			end
			local ctx = { world = world, input = input }
			world.ignore({ m })
			if info.device == "passenger" then
				-- beside the driver (owner D30): the driver drives; this body only sits
				toast("Riding beside the driver. V first person, E gets off.", 4)
				fpToggle = false
				applyCamera()
				return
			elseif info.device == "drone" then
				stopController = Drone.start(m, metrics, ctx)
				toast("Flying the police drone. WASD fly, Space up, Q down, E lands.", 4)
			else
				stopController = Vehicle.start(m, info.kind or "car", metrics, ctx)
				if m:GetAttribute("Shared") == true then
					-- (owner D29: free to ride, nobody's, no police trouble)
					toast("Riding. W go, S brake, A/D steer, V view, E gets off. Mind the people!", 4)
				else
					toast("Driving. W gas, S brake, A/D steer, V view, E gets out.", 4)
				end
			end
			fpToggle = true -- first person on entry; V flips it (brief v2 §14)
			applyCamera()
		end)
	end
	if deviceReleased then
		deviceReleased.OnClientEvent:Connect(function(why: string)
			if device == nil then
				-- a refused request ("no vehicle within reach", "needs the key"): say so
				local text = PossessionClient.reasonText(why)
				if text then
					toast(text, 3)
				end
				return
			end
			stop()
			device = nil
			setJump(true)
			local b, p = body, payloadNow
			if b and p then
				local hum = b:FindFirstChildOfClass("Humanoid")
				if hum then
					hum.Sit = false
				end
				-- back on foot where the server put us: no AI stride to carry on
				local fresh = table.clone(p)
				fresh.snapshot = table.clone(p.snapshot or {})
				fresh.snapshot.vx, fresh.snapshot.vz = 0, 0
				fresh.holdSeconds = 0
				startBodyController(b, fresh)
			end
			fpToggle = false
			applyCamera()
			local text = PossessionClient.reasonText(why)
			if text then
				toast(text, 3)
			end
		end)
	end

	-- verbs that are not motor input: E (enter / exit), V (first-person toggle)
	local UIS = game:GetService("UserInputService")
	local function onKey(name: string)
		-- E (pad Y) enters or leaves a vehicle or the drone; only people drive, and a squirrel's E is
		-- its grab (InputMap). F is the townsperson's kick (Client/Main, PlayNet.Kick).
		local onFoot = payloadNow ~= nil and payloadNow.species == "human"
		if Telescope.active() and (name == "E" or name == "Q" or name == "ButtonY" or name == "ButtonB") then
			return -- the telescope's own keys (Client/Rides/Telescope steps back)
		end
		if
			(name == "Space" or name == "ButtonA")
			and device
			and device.device == "ride"
			and device.kind == "trolley"
		then
			TramView.leave() -- (off at a stop; the server says when it is not one)
			return
		end
		if (name == "E" or name == "ButtonY") and device and device.device == "ride" then
			if not player:GetAttribute("PromptVisible") then
				-- (a prompt on screen owns E: the balloon's attendant, to step off before lift-off)
				toast(PossessionClient.rideWords(device.to, device.kind), 2.5)
			end
			return
		end
		if name == "E" or name == "ButtonY" then
			-- a minigame or door prompt on screen (or a game in progress) owns E (Client/Minigames)
			if device == nil and (player:GetAttribute("PromptVisible") or player:GetAttribute("InMinigame")) then
				return
			end
			if device ~= nil or onFoot then
				if deviceRequest and body then
					deviceRequest:FireServer("interact")
				else
					toast(if body then "No vehicles in this build yet" else "Pick a body from the menu first (M)", 2)
				end
			elseif body == nil then
				toast("Pick a body from the menu first (M)", 2)
			end
		elseif name == "V" or name == "ButtonR3" then
			if decision.toggleAllowed then
				fpToggle = not fpToggle
				applyCamera()
			elseif body then
				toast("Animals keep the camera behind them (V is for people and cars)", 2)
			else
				toast("Pick a body from the menu first (M)", 2)
			end
		end
	end
	UIS.InputBegan:Connect(function(io: InputObject, processed: boolean)
		if not InputMap.ignore(io, processed) then
			onKey(io.KeyCode.Name)
		end
	end)
	InputMap.onKey(onKey) -- (the touch screen's IN and VIEW: UI/TouchButtons)

	-- the little prompt by a free shared vehicle, and the touch screen's RIDE and GET OFF (UI/RideHint, owner D29; GET
	-- OFF in every vehicle and LAND on the drone since D32)
	RideHint.start({
		request = function()
			if deviceRequest and body then
				deviceRequest:FireServer("interact")
			end
		end,
		state = function(): RideHint.State
			local root = if body then body.PrimaryPart else nil
			-- (owner D32, never stuck: the touch screen's GET OFF in every vehicle, beside a driver and on the drone)
			local off = RideHint.offWords(if device then device.device else nil)
			return {
				onFoot = device == nil and payloadNow ~= nil and payloadNow.species == "human",
				riding = off ~= nil,
				at = if root then root.Position else nil,
				off = off,
			}
		end,
	})

	routeReset(function()
		metrics.resets += 1
		local said = PossessionClient.resetWords(
			body ~= nil,
			device and device.device,
			device and device.to,
			device and device.kind
		)
		if said then
			toast(said, 3) -- nothing to move (no body), or a rider: the cabin takes them to the platform
			return
		end
		recover:FireServer()
		toast("Moved you to a safe spot", 2)
	end)

	return {
		metrics = metrics,
		markRequest = function()
			requestAt = os.clock()
		end,
		current = function(): Model?
			return body
		end,
		refreshCamera = function()
			applyCamera()
		end,
		-- a minigame took the keys, or gave them back: presses made on the other side are forgotten (the same
		-- hand-over rule as a new body above)
		flushInput = function()
			input:flush()
		end,
		state = function(): { [string]: any }
			return {
				species = if payloadNow then payloadNow.species else nil,
				variant = if payloadNow then payloadNow.variant else nil,
				device = if device then device.device else nil,
				decision = decision,
			}
		end,
	}
end

return PossessionClient
