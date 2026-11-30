--!strict
-- ServerScriptService.Server.Actors.DeviceService
-- The engine side of player vehicles and the drone (BUILD_PLAN §1.5 Devices, §4.4 #5): spawns the
-- placeholder fleet (Shared/Vehicles/Placeholder at the VehicleKinds boxes), and on the client's
-- "interact" request seats the possessed human in the nearest vehicle (or launches the drone),
-- hands the vehicle root's network ownership to that player and tells the client
-- (DeviceGranted -> Vehicle / Drone controller and camera); "interact" again gets out (the vehicle
-- is anchored where it stopped, the body stands beside it). Seats and keys are
-- Shared/Vehicles/PlayerVehicles; keys only change hands while parked. W1 has no ranks yet, so
-- `openKeys` (default on) hands a parked vehicle's key to whoever asks; W2 wires
-- Ladder.keyHolders through grantKeys instead.
-- The town's shared little vehicles (owner D29, Shared/Vehicles/SharedRides: 3 golf carts, 2 mopeds, 5 electric
-- scooters at SharedRides.SPOTS): any person rides one with E, no key changes hands (openKeys passes them by), nobody
-- owns one; it stays where its rider got off, and `tidy` puts one back on its spot when it has been left away from it,
-- untouched, for SharedRides.C.returnSecs with no player near it or its spot.
-- The golf cart seats two (owner D30; VehicleKinds.seats): E at a cart someone drives, with its seat beside them free,
-- sits a person there (PlayerVehicles.board; the hidden PassengerSeat, Seat:Sit; DeviceGranted { device = "passenger" });
-- E again gets them off on their own side (PlayerVehicles.alight; DeviceReleased "exit"). The driver keeps the network
-- ownership; the passenger touches no control. A passenger stays aboard when the driver gets out.
-- The doctors' ambulances (owner D30, Server/Hospital/DoctorService): `borrow` (set by Boot/Game) is asked at E when
-- no player vehicle is within reach: a parked fleet ambulance there is lent to a doctor (the id of the player vehicle
-- `spawn`ed in its place, which the doctor is then seated in) or the words why not; `isDoctor` lets a doctor's key turn
-- (VehicleKinds access "doctor"). A lent ambulance carries the model attribute Siren (Client/Render/Beacons flashes
-- its light bar) and is taken away with `remove` when it goes back to its bay; `poseOf` is where it is and who drives.
-- Interface: start(opts) -> Service { fleet, models, interact(player, body), exitAll(player),
--   spawn(kind, x, y, z, yaw) -> id, isShared(id) -> boolean, tidy(now, nearestPlayer) -> n put back,
--   remove(id) -> boolean, poseOf(id) -> { x, z, speed, driver }?, borrow?, isDoctor? };
--   pick(options) -> (id?, beside) (pure: what E takes); REACH
-- Engine only inside the functions. No side effects on require.

local Import = require("../Import")
local PossessionState =
	Import.shared("Actors/PossessionState") :: typeof(require("../../shared/Actors/PossessionState"))
local PlayerVehicles =
	Import.shared("Vehicles/PlayerVehicles") :: typeof(require("../../shared/Vehicles/PlayerVehicles"))
local VehicleKinds = Import.shared("Vehicles/VehicleKinds") :: typeof(require("../../shared/Vehicles/VehicleKinds"))
local Placeholder = Import.shared("Vehicles/Placeholder") :: typeof(require("../../shared/Vehicles/Placeholder"))
local SharedRides = Import.shared("Vehicles/SharedRides") :: typeof(require("../../shared/Vehicles/SharedRides"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local Units = Import.shared("Config/Units") :: typeof(require("../../shared/Config/Units"))

export type Opts = {
	net: Folder, -- ReplicatedStorage.PossessionNet
	parent: Instance?, -- default workspace.Vehicles
	openKeys: boolean?,
	speciesOf: (player: Player) -> string?, -- the possessed body's species
	bodyOf: (player: Player) -> Model?,
	placements: { { kind: string, x: number, z: number, yaw: number } }?,
}

export type Service = {
	fleet: any, -- Vehicles/PlayerVehicles.Fleet
	models: { [string]: Model },
	interact: (self: Service, player: Player) -> (boolean, string?),
	exitAll: (self: Service, player: Player) -> (),
	spawn: (self: Service, kind: string, x: number, y: number, z: number, yaw: number) -> string,
	isShared: (self: Service, id: string) -> boolean,
	-- (`nearestPlayer(x, z)`: studs from there to the nearest player's body)
	tidy: (self: Service, now: number, nearestPlayer: (x: number, z: number) -> number) -> number,
	remove: (self: Service, id: string) -> boolean,
	poseOf: (self: Service, id: string) -> { x: number, z: number, speed: number, driver: number? }?,
	-- D30 (Boot/Game sets them): at E with no player vehicle in reach, a parked fleet ambulance lent to a doctor
	borrow: ((player: Player, x: number, z: number, reach: number) -> (string?, string?))?,
	isDoctor: ((player: Player) -> boolean)?,
}

local DeviceService = {}

local REACH = 16 -- studs from the body to the vehicle's root
DeviceService.REACH = REACH

-- A vehicle as E sees it: how far, whether it can be driven (nobody at the wheel; the drone) and whether the seat
-- beside its driver is free (a golf cart someone drives, owner D30).
export type Option = { id: string, d: number, free: boolean, seat: boolean }

-- pick(options): what E takes, the nearest within REACH that can be driven or sat in beside its driver: its id and
-- whether it is the seat beside (true) or the wheel (false); nil when nothing is in reach. Pure.
function DeviceService.pick(options: { Option }): (string?, boolean)
	local best, bestD, beside = nil, REACH, false
	for _, o in options do
		if o.d < bestD and (o.free or o.seat) then
			best, bestD, beside = o.id, o.d, not o.free
		end
	end
	return best, beside
end

-- Default placements (studs, HTML yaw): patrol cars at the police station, bikes in the
-- core, a pickup and an SUV on the east-west street that crosses the main street (z = 0; no AI lane
-- runs on it: parked on the main street at x = -/+5.4 they stood in its two lanes, and the fleet drove
-- through them every lap), a jet ski on the river, the drone at the station, and the ten shared vehicles round the
-- town (owner D29: SharedRides.SPOTS; they took the place of the two carts in the core).
function DeviceService.defaultPlacements(data: any?): { { kind: string, x: number, z: number, yaw: number } }
	local st = Units.st
	local px, pz = st(-510), st(-107)
	if data then
		local lot = data:lot("west_police_station")
		if lot then
			px, pz = lot.x, lot.z
		end
	end
	local riverZ = 120
	local out = {
		{ kind = "car", x = px + 20, z = pz + 30, yaw = 0 },
		{ kind = "car", x = px + 32, z = pz + 30, yaw = 0 },
		{ kind = "bike", x = st(-13), z = st(30), yaw = 0 },
		{ kind = "bike", x = st(13), z = st(-30), yaw = math.pi },
		{ kind = "pickup", x = st(-24), z = st(-5.4), yaw = math.pi / 2 },
		{ kind = "suv", x = st(24), z = st(5.4), yaw = -math.pi / 2 },
		{ kind = "jetski", x = st(Height.riverCenterU(riverZ)), z = st(riverZ), yaw = 0 },
		{ kind = "drone", x = px + 10, z = pz + 18, yaw = 0 },
	}
	for _, p in SharedRides.placements() do
		table.insert(out, p)
	end
	return out
end

local function buildDrone(name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	local root = Instance.new("Part")
	root.Name = "RootPart"
	root.Size = Vector3.new(2, 0.8, 2)
	root.Color = Color3.fromRGB(30, 30, 40)
	root.CanCollide = false
	root.Parent = m
	for i = 1, 4 do
		local rotor = Instance.new("Part")
		rotor.Name = `Rotor{i}`
		rotor.Size = Vector3.new(1.2, 0.1, 1.2)
		rotor.CanCollide = false
		rotor.Massless = true
		local a = (i - 0.5) * math.pi / 2
		rotor.CFrame = CFrame.new(math.cos(a) * 1.4, 0.4, math.sin(a) * 1.4)
		rotor.Parent = m
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = root, rotor
		w.Parent = rotor
	end
	local cam = Instance.new("Attachment")
	cam.Name = "Camera"
	cam.Parent = root
	-- owner D46: the drone holds itself up between being handed to its pilot and the pilot's controller starting (it
	-- dropped a little at every launch); the pilot's client switches this off on its own copy while it flies
	-- (Client/Controllers/Drone), whose BodyDriver holds it up instead
	local hover = Instance.new("VectorForce")
	hover.Name = "HoverForce"
	hover.Attachment0 = cam
	hover.RelativeTo = Enum.ActuatorRelativeTo.World
	hover.ApplyAtCenterOfMass = true
	hover.Force = Vector3.new(0, root:GetMass() * workspace.Gravity, 0)
	hover.Parent = root
	m.PrimaryPart = root
	m:SetAttribute("VehicleKind", "drone")
	return m
end

-- The drone set level where it landed (owner D46: it banks and pitches in flight; parked it sits flat).
local function level(root: BasePart)
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude > 1e-3 then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
	end
end

local function remote(parent: Instance, name: string): RemoteEvent
	local r = parent:FindFirstChild(name)
	if r and r:IsA("RemoteEvent") then
		return r
	end
	local e = Instance.new("RemoteEvent")
	e.Name = name
	e.Parent = parent
	return e
end

local function groundY(x: number, z: number, model: Model): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
	return if hit then hit.Position.Y else Height.at(x, z)
end

function DeviceService.start(opts: Opts): Service
	local parent = opts.parent
	if parent == nil then
		local f = workspace:FindFirstChild("Vehicles") or Instance.new("Folder")
		f.Name = "Vehicles"
		f.Parent = workspace
		parent = f
	end
	local granted = remote(opts.net, PossessionState.NET.DeviceGranted)
	local released = remote(opts.net, PossessionState.NET.DeviceReleased)
	local request = remote(opts.net, PossessionState.NET.DeviceRequest)
	local fleet = PlayerVehicles.new()
	local models: { [string]: Model } = {}
	local drones: { [string]: boolean } = {}
	local flying: { [Player]: string } = {}
	local openKeys = opts.openKeys ~= false
	local count = 0
	-- the shared vehicles' spots and when each was last ridden or left (owner D29)
	local homes: { [string]: { x: number, z: number, yaw: number } } = {}
	local touched: { [string]: number } = {}
	local function shared(id: string): boolean
		local v = PlayerVehicles.get(fleet, id)
		return v ~= nil and VehicleKinds.isShared(v.kind)
	end
	-- stand a vehicle on the ground at (x, z) facing yaw (the jet ski on the water)
	local function place(model: Model, kind: string, x: number, y: number, z: number, yaw: number)
		local half = if kind == "drone" then 0.4 else VehicleKinds.kind(kind).size[2] * 0.5
		local gy = if kind == "jetski" then Height.WATER_Y else groundY(x, z, model)
		model:PivotTo(Units.yawCFrame(yaw, Vector3.new(x, y ~= 0 and y or gy + half + 0.05, z)))
	end

	local self: Service
	self = {
		fleet = fleet,
		models = models,
		spawn = function(_s: Service, kind: string, x: number, y: number, z: number, yaw: number): string
			count += 1
			local id = `{kind}_{count}`
			local model: Model
			if kind == "drone" then
				model = buildDrone(id)
				drones[id] = true
			else
				model = Placeholder.build(kind, id)
				PlayerVehicles.add(fleet, id, kind, x, z, yaw)
				if VehicleKinds.isShared(kind) then
					homes[id] = { x = x, z = z, yaw = yaw }
					touched[id] = os.clock()
					model:SetAttribute("Shared", true) -- (Client/UI/RideHint: "E ride" by a free one)
				end
			end
			place(model, kind, x, y, z, yaw)
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = d == model.PrimaryPart
				end
			end
			if kind == "ambulance" then
				model:SetAttribute("Siren", true) -- (D30: out with a doctor, its light bar flashes)
			end
			model.Parent = parent
			models[id] = model
			return id
		end,
		interact = function(_s: Service, player: Player): (boolean, string?)
			local body = opts.bodyOf(player)
			-- off the seat beside the driver (owner D30), on the passenger's own side
			local riding = PlayerVehicles.alight(fleet, player.UserId)
			if riding then
				local model = models[riding]
				local seat = if model then model:FindFirstChild("PassengerSeat") :: Seat? else nil
				if seat and seat.Occupant then
					seat.Occupant.Sit = false
					local weld = seat:FindFirstChild("SeatWeld")
					if weld then
						weld:Destroy()
					end
				end
				local root = if model then model.PrimaryPart else nil
				if root and body and body.PrimaryPart then
					local side = root.CFrame.RightVector * ((model :: Model):GetExtentsSize().X * 0.5 + 3)
					body:PivotTo(CFrame.new(root.Position + side + Vector3.new(0, 3, 0)))
				end
				released:FireClient(player, "exit")
				return true, nil
			end
			-- getting out (vehicle or drone)
			local current = PlayerVehicles.vehicleOf(fleet, player.UserId) or flying[player]
			if current then
				local model = models[current]
				local root = model.PrimaryPart :: BasePart
				pcall(function()
					root:SetNetworkOwner(nil)
				end)
				root.Anchored = true
				root.AssemblyLinearVelocity = Vector3.zero
				if drones[current] then
					flying[player] = nil
					player.ReplicationFocus = nil
					level(root)
				else
					PlayerVehicles.setMotion(fleet, current, 0, root.Position.X, root.Position.Z)
					PlayerVehicles.exit(fleet, player.UserId)
					if touched[current] then
						touched[current] = os.clock() -- (left here: it stays, SharedRides.returnHome)
					end
					local seat = model:FindFirstChild("DriverSeat") :: Seat?
					if seat and seat.Occupant then
						seat.Occupant.Sit = false
						local weld = seat:FindFirstChild("SeatWeld")
						if weld then
							weld:Destroy()
						end
					end
					if body and body.PrimaryPart then
						local side = root.CFrame.RightVector * (model:GetExtentsSize().X * 0.5 + 3)
						body:PivotTo(CFrame.new(root.Position - side + Vector3.new(0, 3, 0)))
					end
				end
				released:FireClient(player, "exit")
				return true, nil
			end
			if body == nil or body.PrimaryPart == nil then
				return false, "no body"
			end
			if opts.speciesOf(player) ~= "human" then
				return false, "only people drive"
			end
			local pos = (body.PrimaryPart :: BasePart).Position
			local options: { Option } = {}
			for id, model in models do
				local r = model.PrimaryPart
				if r then
					local v = if drones[id] then nil else PlayerVehicles.get(fleet, id)
					table.insert(options, {
						id = id,
						d = (r.Position - pos).Magnitude,
						free = drones[id] == true or (v ~= nil and v.driver == nil),
						seat = v ~= nil
							and v.driver ~= nil
							and v.passenger == nil
							and VehicleKinds.seats(v.kind) >= 2
							and model:FindFirstChild("PassengerSeat") ~= nil,
					})
				end
			end
			-- (beside: the nearest is a cart someone drives, its other seat free: sit beside them)
			local best, beside = DeviceService.pick(options)
			if best == nil and self.borrow then
				-- (D30: a fleet ambulance parked here, lent to a doctor: the player vehicle drawn in its place)
				local lent, why = self.borrow(player, pos.X, pos.Z, REACH)
				if lent == nil then
					return false, why or "no vehicle within reach"
				end
				best = lent
			end
			if best == nil then
				return false, "no vehicle within reach"
			end
			if beside then
				local model = models[best]
				local v = PlayerVehicles.get(fleet, best) :: any
				local ok, reason = PlayerVehicles.board(fleet, best, player.UserId)
				if not ok then
					return false, reason
				end
				if touched[best] then
					touched[best] = os.clock()
				end
				local seat = model:FindFirstChild("PassengerSeat") :: Seat?
				local humanoid = body:FindFirstChildOfClass("Humanoid")
				if seat and humanoid then
					body:PivotTo(seat.CFrame * CFrame.new(0, 2, 0))
					seat:Sit(humanoid)
				end
				-- (the assembly stays its driver's to move: a body welded on does not take it over)
				local root = model.PrimaryPart :: BasePart
				local driver = game:GetService("Players"):GetPlayerByUserId(v.driver)
				if driver then
					pcall(function()
						root:SetNetworkOwner(driver)
					end)
				end
				granted:FireClient(player, { device = "passenger", model = model, kind = v.kind })
				return true, nil
			end
			local model = models[best]
			local root = model.PrimaryPart :: BasePart
			if drones[best] then
				for _, other in flying do
					if other == best then
						return false, "the drone is in use"
					end
				end
				flying[player] = best
				root.Anchored = false
				root:SetNetworkOwner(player)
				player.ReplicationFocus = root
				granted:FireClient(player, { device = "drone", model = model, kind = "drone" })
				return true, nil
			end
			local v = PlayerVehicles.get(fleet, best) :: any
			-- (a shared vehicle has no key: nobody owns it, owner D29)
			if openKeys and v.parked and v.driver == nil and not VehicleKinds.isShared(v.kind) then
				v.key = player.UserId
			end
			local ok, reason = PlayerVehicles.enter(fleet, best, player.UserId, {
				human = true,
				officer = openKeys or body:GetAttribute("Post") == "police",
				paidRental = openKeys,
				doctor = self.isDoctor ~= nil and self.isDoctor(player),
			})
			if not ok then
				return false, reason
			end
			if touched[best] then
				touched[best] = os.clock()
			end
			root.Anchored = false
			local seat = model:FindFirstChild("DriverSeat") :: Seat?
			local humanoid = body:FindFirstChildOfClass("Humanoid")
			if seat and humanoid then
				body:PivotTo(seat.CFrame * CFrame.new(0, 2, 0))
				seat:Sit(humanoid)
			end
			root:SetNetworkOwner(player)
			granted:FireClient(player, { device = "vehicle", model = model, kind = v.kind })
			return true, nil
		end,
		exitAll = function(s: Service, player: Player)
			if PlayerVehicles.passengerOf(fleet, player.UserId) then
				s:interact(player) -- (off the seat beside the driver first)
			end
			if PlayerVehicles.vehicleOf(fleet, player.UserId) or flying[player] then
				s:interact(player)
			end
		end,
		isShared = function(_s: Service, id: string): boolean
			return shared(id)
		end,
		-- D30: a lent ambulance back in the traffic's bay: its driver let out, the vehicle gone
		remove = function(s: Service, id: string): boolean
			local v = PlayerVehicles.get(fleet, id)
			local model: Model? = models[id]
			if v == nil or model == nil then
				return false
			end
			if v.driver ~= nil then
				for _, p in game:GetService("Players"):GetPlayers() do
					if p.UserId == v.driver then
						s:interact(p)
					end
				end
			end
			if not PlayerVehicles.remove(fleet, id) then
				return false
			end
			models[id] = nil
			model:Destroy()
			return true
		end,
		poseOf = function(_s: Service, id: string): { x: number, z: number, speed: number, driver: number? }?
			local v = PlayerVehicles.get(fleet, id)
			local model = models[id]
			local root = if model then model.PrimaryPart else nil
			if v == nil or root == nil then
				return nil
			end
			local vel = root.AssemblyLinearVelocity
			return {
				x = root.Position.X,
				z = root.Position.Z,
				speed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z),
				driver = v.driver,
			}
		end,
		-- a shared vehicle left away from its spot, untouched, with nobody near, goes quietly back (SharedRides.returnHome)
		tidy = function(_s: Service, now: number, nearestPlayer: (x: number, z: number) -> number): number
			local n = 0
			for id, home in homes do
				local v = PlayerVehicles.get(fleet, id)
				local model = models[id]
				local root = if model then model.PrimaryPart else nil
				if v == nil or v.driver ~= nil or root == nil then
					continue
				end
				local p = root.Position
				local from = math.sqrt((p.X - home.x) ^ 2 + (p.Z - home.z) ^ 2)
				local near = math.min(nearestPlayer(p.X, p.Z), nearestPlayer(home.x, home.z))
				if SharedRides.returnHome(now, touched[id] or now, from, near) then
					root.Anchored = true
					root.AssemblyLinearVelocity = Vector3.zero
					place(model :: Model, v.kind, home.x, 0, home.z, home.yaw)
					PlayerVehicles.setMotion(fleet, id, 0, home.x, home.z, home.yaw)
					touched[id] = now
					n += 1
				end
			end
			return n
		end,
	}
	for _, p in opts.placements or DeviceService.defaultPlacements(nil) do
		self:spawn(p.kind, p.x, 0, p.z, p.yaw)
	end
	request.OnServerEvent:Connect(function(player: Player, verb: any)
		if verb ~= "interact" then
			return
		end
		local ok, reason = self:interact(player)
		if not ok then
			released:FireClient(player, reason or "cannot")
		end
	end)
	return self
end

return DeviceService
