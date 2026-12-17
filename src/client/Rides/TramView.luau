--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Rides.TramView
-- The trolley's riders as this client sees them (owner D52; Server/Rides/TramService holds them, Shared/Rides/Tram has
-- the seats). The trolley itself is the fleet's ghost this client draws from the pose stream (Client/Render/VehicleView:
-- Workspace.TrafficGhosts.Ghost_<Tram.VEHICLE_ID>, the passenger room drawn by Traffic/VehiclePuppet). Nothing here is
-- sent or replicated.
--   * Riders: every body in Workspace.Bodies whose Ride attribute is the trolley's ("tram/<k>") has its root put on place
--     k of the trolley as drawn this frame (the ghost's root, Tram.seatLocal: seated, facing the aisle), in the render
--     step after VehicleView has moved the ghosts (VehicleView.BIND_PRIORITY) and before the camera (Camera - 1): the
--     server's own placing is a little behind the drawn car, so without this a rider would sit a stud or two off it.
--   * The camera: seatModel(_, k) is a Model holding just place k's eye (an invisible spot with its EyeSocket, moved here
--     each frame: CameraRig's vehicleFirst with free look); cabinModel(_) is the trolley's ghost for the outside view (V),
--     given CameraLift / CameraMinZoom / CameraMaxZoom.
--   * The stops' prompts (Server/Rides/TramService's): shown while the trolley stands at that stop (the post's Open
--     attribute); for this player's own rider they read "Get off the trolley"; a full trolley's prompt is hidden from
--     everyone else (Full). Local overrides only: the server checks every press.
--   * Words: hudFor() gives the HUD's title and hint (the stop it stands at, or the next one); leave() is the jump key's
--     ask to get off (ReplicatedStorage.TramLeave; the server lets a rider off only at a stop).
-- The render step runs at RenderPriority.Camera - 2.
-- Interface: start(opts?) -> stop; frame(dt); ghost() -> Model?; seatModel(cabin, k) -> Model?; cabinModel(cabin) ->
--   Model?; rideOf(body) -> k?; hudFor() -> title, hint; hudWords(atStop, nextStop) -> title, hint (pure); leave();
--   BOARD_LINE, CAMERA, BIND, FOLDER, SCAN_PERIOD, PROMPT_PERIOD

local Import = require("../Import")
local Tram = Import.shared("Rides/Tram") :: typeof(require("../../shared/Rides/Tram"))
local VehicleView = require("../Render/VehicleView")

local TramView = {}

TramView.BIND = "TramView"
TramView.FOLDER = "TramView"
TramView.SCAN_PERIOD = 0.5
TramView.PROMPT_PERIOD = 0.2
TramView.BOARD_LINE = "On the trolley: E or Space at a stop to get off. Mouse: look around. V: outside view."
-- the outside view (V): the focus over the roof's middle, far enough back to frame the whole car
TramView.CAMERA = table.freeze({ lift = 4, minZoom = 24, maxZoom = 70 })
TramView.STILL = 0.05 -- studs a frame: the drawn car moves less than this, it stands

type State = {
	alive: boolean,
	folder: Folder?,
	riders: { [Model]: boolean },
	seats: { [number]: { model: Model, spot: BasePart } },
	scanAt: number,
	promptAt: number,
	lastX: number?,
	dir: number,
	still: number, -- seconds the drawn car has stood
	x: number?,
	camSet: Model?,
}

local state: State? = nil

function TramView.ghost(): Model?
	local folder = VehicleView.folder()
	local m = folder and folder:FindFirstChild(`Ghost_{Tram.VEHICLE_ID}`)
	return if m and m:IsA("Model") then m else nil
end

function TramView.rideOf(body: Instance?): number?
	if body == nil then
		return nil
	end
	return Tram.parseRide(body:GetAttribute("Ride"))
end

function TramView.cabinModel(_cabin: number?): Model?
	local m = TramView.ghost()
	local s = state
	if m and s and s.camSet ~= m then
		s.camSet = m
		m:SetAttribute("CameraLift", TramView.CAMERA.lift)
		m:SetAttribute("CameraMinZoom", TramView.CAMERA.minZoom)
		m:SetAttribute("CameraMaxZoom", TramView.CAMERA.maxZoom)
	end
	return m
end

local function quiet(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
end

function TramView.seatModel(_cabin: number?, k: number): Model?
	local s = state
	if s == nil or Tram.SEATS[k] == nil or TramView.ghost() == nil then
		return nil
	end
	local had = s.seats[k]
	if had then
		return had.model
	end
	local folder = s.folder
	if folder == nil then
		local f = Instance.new("Folder")
		f.Name = TramView.FOLDER
		f.Parent = workspace
		s.folder = f
		folder = f
	end
	local model = Instance.new("Model")
	model.Name = `TramSeat{k}`
	local spot = Instance.new("Part")
	spot.Name = "Spot"
	spot.Size = Vector3.new(0.2, 0.2, 0.2)
	quiet(spot)
	spot.Parent = model
	local eye = Instance.new("Attachment")
	eye.Name = "EyeSocket"
	eye.Parent = spot
	model.PrimaryPart = spot
	model.Parent = folder
	s.seats[k] = { model = model, spot = spot }
	return model
end

-- The HUD while riding: standing at stop `atStop`, or on the way to `nextStop` (pure).
function TramView.hudWords(atStop: number?, nextStop: number?): (string, string)
	local tail = "Move the mouse to look around. V: outside view."
	if atStop and Tram.STOPS[atStop] then
		return `Trolley at {Tram.STOPS[atStop].name}`, `E or Space to get off here. {tail}`
	end
	local name = if nextStop and Tram.STOPS[nextStop] then Tram.STOPS[nextStop].name else "the next stop"
	return `Trolley to {name}`, `It stops at {name}: E or Space there to get off. {tail}`
end

function TramView.hudFor(): (string, string)
	local s = state
	local x = if s then s.x else nil
	if s == nil or x == nil then
		return TramView.hudWords(nil, nil)
	end
	if s.still > 0.5 then
		local at = Tram.stopAtX(x)
		if at then
			return TramView.hudWords(at, nil)
		end
	end
	return TramView.hudWords(nil, Tram.nextStop(x, s.dir))
end

function TramView.leave()
	local ev = game:GetService("ReplicatedStorage"):FindFirstChild("TramLeave")
	if ev and ev:IsA("RemoteEvent") then
		ev:FireServer()
	end
end

local function localBody(): Model?
	local player = game:GetService("Players").LocalPlayer
	return player and player.Character
end

local function scan(s: State)
	local bodies = workspace:FindFirstChild("Bodies")
	local seen: { [Model]: boolean } = {}
	if bodies then
		for _, body in bodies:GetChildren() do
			if body:IsA("Model") and Tram.parseRide(body:GetAttribute("Ride")) ~= nil then
				seen[body] = true
				s.riders[body] = true
			end
		end
	end
	-- (the local player's own body may sit outside Workspace.Bodies)
	local mine = localBody()
	if mine and Tram.parseRide(mine:GetAttribute("Ride")) ~= nil then
		seen[mine] = true
		s.riders[mine] = true
	end
	for body in s.riders do
		if not seen[body] then
			s.riders[body] = nil
		end
	end
end

local function prompts()
	local posts = workspace:FindFirstChild("TramService")
	if posts == nil then
		return
	end
	local mine = localBody()
	local riding = mine ~= nil and Tram.parseRide(mine:GetAttribute("Ride")) ~= nil
	for _, d in posts:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			local open = d:GetAttribute("Open") == true
			local full = d:GetAttribute("Full") == true
			local want = open and (riding or not full)
			if d.Enabled ~= want then
				d.Enabled = want
			end
			local text = if riding then "Get off the trolley" else "Ride the trolley"
			if d.ActionText ~= text then
				d.ActionText = text
			end
		end
	end
end

local function seatFrame(root: CFrame, lx: number, ly: number, lz: number, yaw: number): CFrame
	return root * CFrame.new(lx, ly, lz) * CFrame.Angles(0, yaw, 0)
end

function TramView.frame(dt: number)
	local s = state
	if s == nil or not s.alive then
		return
	end
	local clock = os.clock()
	if clock >= s.scanAt then
		s.scanAt = clock + TramView.SCAN_PERIOD
		scan(s)
	end
	if clock >= s.promptAt then
		s.promptAt = clock + TramView.PROMPT_PERIOD
		prompts()
	end
	local ghost = TramView.ghost()
	local root = ghost and ghost.PrimaryPart
	if root == nil then
		return
	end
	local cf = root.CFrame
	-- the drawn car's way and whether it stands (the HUD's words)
	local x = cf.Position.X
	local last = s.lastX
	if last then
		local dx = x - last
		if math.abs(dx) > TramView.STILL then
			s.dir = if dx > 0 then 1 else -1
			s.still = 0
		else
			s.still += dt
		end
	end
	s.lastX, s.x = x, x
	for body in s.riders do
		local k = Tram.parseRide(body:GetAttribute("Ride"))
		local r = body.PrimaryPart
		if k and r and body.Parent ~= nil then
			local lx, ly, lz, yaw = Tram.seatLocal(k)
			r.CFrame = seatFrame(cf, lx, ly, lz, yaw)
		end
	end
	for k, seat in s.seats do
		local lx, ly, lz, yaw = Tram.eyeLocal(k)
		seat.spot.CFrame = seatFrame(cf, lx, ly, lz, yaw)
	end
end

function TramView.start(opts: { bind: boolean? }?): () -> ()
	if state then
		state.alive = false
	end
	local s: State = {
		alive = true,
		folder = nil,
		riders = {},
		seats = {},
		scanAt = 0,
		promptAt = 0,
		lastX = nil,
		dir = 1,
		still = 0,
		x = nil,
		camSet = nil,
	}
	state = s
	local bound = not (opts and opts.bind == false)
	if bound then
		game:GetService("RunService")
			:BindToRenderStep(TramView.BIND, Enum.RenderPriority.Camera.Value - 2, TramView.frame)
	end
	return function()
		s.alive = false
		if bound then
			game:GetService("RunService"):UnbindFromRenderStep(TramView.BIND)
		end
		if s.folder then
			s.folder:Destroy()
		end
		if state == s then
			state = nil
		end
	end
end

return TramView
