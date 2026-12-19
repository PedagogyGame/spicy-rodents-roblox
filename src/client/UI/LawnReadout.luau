--!strict
-- StarterPlayer.StarterPlayerScripts.Client.UI.LawnReadout
-- The owner's lawn readout (owner D56: "the squirrels levelness in the grass"). Off until the owner types /lawn in the
-- chat (or presses F7); the place's owner only (and anybody in Studio's own play test: MoveDiagPanel.isOwner). For the
-- body this player holds it shows, a few times a second, every height that decides where the squirrel is drawn:
--   * the root's Y (the controller puts it HipHeight over the feet);
--   * the terrain-only ray's Y under it and the ray against everything solid (parts too), from just over the root;
--   * the game's own ground (Client/World/ClientWorld.groundAt: what the motor stands the feet on);
--   * the Root bone's world Y and the offset Animation/AnimationDriver gave its CFrame;
--   * the drawn soles (the lowest toe or foot bone, as the Animator and the layers pose them) and the bottom of the
--     body mesh's box;
--   * whether the body stands still or moves (Controllers/KinematicPose: the motor's speed, its mode);
--   * the place the server holds for it (Net "Move.Diag", MovementService.heldPlace: Shared/Movement/MoveDiag.withHeld);
-- each also as studs over the terrain ray. On the ground under the body it lays, client-side only (nothing collides
-- with them or is hit by any ray): a red disc at the terrain ray's height, a smaller blue one at the game's ground, a
-- yellow one at the drawn soles, and beside the body a white ruler standing on the terrain ray, a black tick every
-- quarter stud up to one stud. A screenshot then says at once whether the grass is drawn over the ray (the red disc
-- and the ruler's foot hidden in it) or the body under it (the soles' disc below the red).
-- Nothing here changes play. Cost while off: nothing per frame; while on: three rays and a few part moves a frame.
-- Interface: start(opts) -> Handle { toggle(), shown() -> boolean, stop() }? (nil for anyone but the owner);
--   lines(sample) -> { string } (pure); COMMAND; KEY; HELP (the menu's owner line); RULER
-- No side effects on require.

local Import = require("../Import")
local KinematicPose = require("../Controllers/KinematicPose")
local FootGuard = require("../Animation/FootGuard")
local MoveDiagPanel = require("./MoveDiagPanel")
local PossessionState =
	Import.shared("Actors/PossessionState") :: typeof(require("../../shared/Actors/PossessionState"))

local LawnReadout = {}

LawnReadout.COMMAND = "/lawn"
LawnReadout.KEY = "F7"
LawnReadout.HELP = "/lawn in the chat, or F7: the lawn readout (owner)"
LawnReadout.REFRESH = 0.25 -- seconds between two writes of the text
LawnReadout.RULER = { height = 1, tick = 0.25, side = 1.4 } -- studs: the ruler's height, its ticks, its offset

export type Sample = {
	rootY: number,
	terrainY: number?, -- the terrain-only ray
	solidY: number?, -- the ray against everything solid (parts and terrain)
	groundY: number?, -- the game's own ground (ClientWorld.groundAt)
	rootBoneY: number?,
	rootBoneOffset: number?, -- the Root bone's CFrame Y (AnimationDriver's applyOffset over its rest)
	solesY: number?, -- the lowest toe or foot bone
	meshY: number?, -- the bottom of the lowest skinned mesh's box
	speed: number?, -- the motor's speed (nil: not held by a controller)
	mode: string?,
	heldY: number?, -- the server's held place (feet)
	hip: number?,
	guardRaw: number?, -- Animation/FootGuard: the paws' contact without its correction (over the ground; - under)
	guardOffset: number?, -- ... the correction it draws the body with now (+ raised)
	guardMost: number?, -- ... the largest it has asked for
}

local function f3(v: number?): string
	return if v == nil then "-" else string.format("%.3f", v)
end

local function over(v: number?, base: number?): string
	if v == nil or base == nil then
		return ""
	end
	return string.format("  (%+.3f)", v - base)
end

-- The readout's text (pure): one line a height, each with its height over the terrain ray.
function LawnReadout.lines(s: Sample): { string }
	local base = s.terrainY
	local moving = s.speed ~= nil and s.speed > 0.3
	local state = if s.speed == nil
		then "not held by this screen's controller"
		elseif moving then string.format("MOVING %.1f st/s", s.speed :: number)
		else "STILL"
	local out = {
		`LAWN READOUT ({LawnReadout.COMMAND} or {LawnReadout.KEY} hides it)   heights in studs, (+x) = over the terrain ray`,
		`state       {state}{if s.mode then " / " .. s.mode else ""}`,
		`root Y      {f3(s.rootY)}{over(s.rootY, base)}   want +{f3(s.hip)} (HipHeight)`,
		`terrain ray {f3(s.terrainY)}   RED disc`,
		`solid ray   {f3(s.solidY)}{over(s.solidY, base)}   (parts too)`,
		`game ground {f3(s.groundY)}{over(s.groundY, base)}   BLUE disc (where the motor stands the feet)`,
		`Root bone   {f3(s.rootBoneY)}{over(s.rootBoneY, base)}   offset {f3(s.rootBoneOffset)}`,
		`soles       {f3(s.solesY)}{over(s.solesY, base)}   YELLOW disc (lowest toe/foot bone)`,
		`mesh box    {f3(s.meshY)}{over(s.meshY, base)}   (bottom of the body mesh's box)`,
		`server held {f3(s.heldY)}{over(s.heldY, base)}   (feet, MovementService.heldPlace)`,
		`foot guard  paws {f3(s.guardRaw)} over the ground without it, correcting {f3(s.guardOffset)} (most {f3(
			s.guardMost
		)})`,
	}
	return out
end

-- The body this player holds: the bodies folder's model whose DriverUserId is this player's.
local function heldBody(bodies: Instance, userId: number): Model?
	for _, child in bodies:GetChildren() do
		if child:IsA("Model") and child:GetAttribute(PossessionState.ATTR.Driver) == userId then
			return child
		end
	end
	return nil
end

local function disc(name: string, size: number, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(0.02, size, size)
	p.Color = color
	p.Material = Enum.Material.Neon
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

local function bar(name: string, sx: number, sy: number, sz: number, color: Color3): Part
	local p = disc(name, 1, color)
	p.Shape = Enum.PartType.Block
	p.Size = Vector3.new(sx, sy, sz)
	return p
end

export type Handle = { toggle: () -> (), shown: () -> boolean, stop: () -> () }

-- start(opts): the readout for the owner (nil for anyone else). opts.world: Client/World/ClientWorld's instance;
-- opts.bodies: the bodies folder; opts.net: the Net folder (default ReplicatedStorage.Net).
function LawnReadout.start(
	opts: { world: any, bodies: Instance, net: Instance?, toast: ((string, number?) -> ())? }
): Handle?
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local player = Players.LocalPlayer
	if not MoveDiagPanel.isOwner(player) then
		return nil
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "LawnReadout"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 51
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.AnchorPoint = Vector2.new(1, 0)
	label.Position = UDim2.new(1, -8, 0, 60)
	label.Size = UDim2.fromOffset(560, 10)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.BackgroundTransparency = 0.3
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.Code
	label.TextSize = 13
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = ""
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	-- the markers (client-only, under the camera: nothing else sees them, nothing hits them)
	local marks = Instance.new("Folder")
	marks.Name = "LawnReadoutMarks"
	local red = disc("TerrainRay", 3, Color3.fromRGB(255, 40, 40))
	local blue = disc("GameGround", 1.6, Color3.fromRGB(40, 120, 255))
	local yellow = disc("Soles", 0.8, Color3.fromRGB(255, 220, 40))
	local R = LawnReadout.RULER
	local pole = bar("Ruler", 0.04, R.height, 0.04, Color3.new(1, 1, 1))
	local ticks: { Part } = {}
	local n = math.floor(R.height / R.tick + 0.5)
	for i = 1, n do
		table.insert(ticks, bar(`Tick{i}`, 0.3, 0.02, 0.02, Color3.new(0, 0, 0)))
	end

	local terrainOnly = RaycastParams.new()
	terrainOnly.FilterType = Enum.RaycastFilterType.Include
	terrainOnly.FilterDescendantsInstances = { workspace.Terrain }
	terrainOnly.IgnoreWater = true
	local solid = RaycastParams.new()
	solid.FilterType = Enum.RaycastFilterType.Exclude
	solid.RespectCanCollide = true
	solid.IgnoreWater = true
	solid.FilterDescendantsInstances = { opts.bodies, marks }

	local heldY: number? = nil
	local conns: { RBXScriptConnection } = {}
	local net = opts.net or game:GetService("ReplicatedStorage"):FindFirstChild("Net")
	local remote = if net then net:FindFirstChild("Move.Diag") else nil
	if remote then
		table.insert(
			conns,
			(remote :: any).OnClientEvent:Connect(function(r: any)
				local h = if type(r) == "table" then r.held else nil
				heldY = if type(h) == "table" and type(h.y) == "number" then h.y else nil
			end)
		)
	end

	local on = false
	local body: Model? = nil
	local bones: { Bone } = {}
	local rootBone: Bone? = nil
	local meshes: { BasePart } = {}
	local lookAt = 0
	local wroteAt = 0
	local bindName = "SpicyLawnReadout"

	local function find(now: number)
		if body and body.Parent and now - lookAt < 1 then
			return
		end
		lookAt = now
		local b = heldBody(opts.bodies, player.UserId)
		if b ~= body then
			body = b
			table.clear(bones)
			table.clear(meshes)
			rootBone = nil
			if b then
				for _, d in b:GetDescendants() do
					if d:IsA("Bone") then
						if d.Name == "Root" then
							rootBone = d
						end
						if string.match(d.Name, "_Toe$") or string.match(d.Name, "_Foot$") then
							table.insert(bones, d)
						end
					elseif d:IsA("MeshPart") and (d :: any).HasSkinnedMesh then
						table.insert(meshes, d)
					end
				end
			end
		end
	end

	local function ray(x: number, y: number, z: number, params: RaycastParams): number?
		local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -40, 0), params)
		return if hit then hit.Position.Y else nil
	end

	local function frame()
		local now = os.clock()
		find(now)
		local b = body
		local root = if b then b.PrimaryPart else nil
		if b == nil or root == nil then
			marks.Parent = nil
			if now - wroteAt > LawnReadout.REFRESH then
				wroteAt = now
				label.Text = `LAWN READOUT ({LawnReadout.COMMAND} hides it): no body held by this player`
			end
			return
		end
		local p = root.Position
		local hip = b:GetAttribute("HipHeight")
		local s: Sample = {
			rootY = p.Y,
			terrainY = ray(p.X, p.Y + 1, p.Z, terrainOnly),
			solidY = ray(p.X, p.Y + 1, p.Z, solid),
			hip = if type(hip) == "number" then hip else nil,
			heldY = heldY,
		}
		local ok, g = pcall(function(): number
			return opts.world.groundAt(p.X, p.Z, p.Y - (s.hip or 0.9))
		end)
		s.groundY = if ok then g else nil
		local rb = rootBone
		if rb then
			s.rootBoneY = rb.TransformedWorldCFrame.Position.Y
			s.rootBoneOffset = rb.CFrame.Position.Y
		end
		local soles = math.huge
		for _, bone in bones do
			soles = math.min(soles, bone.TransformedWorldCFrame.Position.Y)
		end
		s.solesY = if soles < math.huge then soles else nil
		local low = math.huge
		for _, m in meshes do
			low = math.min(low, m.Position.Y - m.Size.Y / 2)
		end
		s.meshY = if low < math.huge then low else nil
		local kin = KinematicPose.get(b)
		if kin then
			s.speed, s.mode = kin.moveSpeed, kin.mode
		end
		local guard = FootGuard.of(b)
		if guard then
			s.guardRaw, s.guardOffset, s.guardMost = guard.raw, guard.offset, guard.most
		end
		-- the markers: flat discs (a cylinder's axis is its X), the ruler beside the body on the camera's right
		local flat = CFrame.Angles(0, 0, math.pi / 2)
		local base = s.terrainY or p.Y - (s.hip or 0.9)
		red.CFrame = CFrame.new(p.X, base, p.Z) * flat
		blue.CFrame = CFrame.new(p.X, (s.groundY or base) + 0.004, p.Z) * flat
		yellow.CFrame = CFrame.new(p.X, (s.solesY or base) + 0.008, p.Z) * flat
		local cam = workspace.CurrentCamera
		local right = if cam then cam.CFrame.RightVector else Vector3.xAxis
		local side = Vector3.new(right.X, 0, right.Z)
		side = if side.Magnitude > 1e-3 then side.Unit * R.side else Vector3.new(R.side, 0, 0)
		local foot = Vector3.new(p.X, base, p.Z) + side
		pole.CFrame = CFrame.new(foot + Vector3.new(0, R.height / 2, 0))
		for i, t in ticks do
			t.CFrame = CFrame.lookAt(foot + Vector3.new(0, i * R.tick, 0), foot + Vector3.new(0, i * R.tick, 0) + side)
		end
		marks.Parent = workspace.CurrentCamera
		if now - wroteAt > LawnReadout.REFRESH then
			wroteAt = now
			label.Text = table.concat(LawnReadout.lines(s), "\n")
		end
	end

	for _, part in { red, blue, yellow, pole, table.unpack(ticks) } do
		part.Parent = marks
	end

	local function setOn(want: boolean)
		if want == on then
			return
		end
		on = want
		gui.Enabled = on
		if on then
			-- (after the body driver and the animation: Camera - 2 and RenderStepped, the drawn frame's pose)
			RunService:BindToRenderStep(bindName, Enum.RenderPriority.Last.Value, frame)
		else
			RunService:UnbindFromRenderStep(bindName)
			marks.Parent = nil
		end
	end

	local command: any = nil
	pcall(function()
		local cmd = Instance.new("TextChatCommand")
		cmd.Name = "LawnReadout"
		cmd.PrimaryAlias = LawnReadout.COMMAND
		cmd.Triggered:Connect(function()
			setOn(not on)
		end)
		cmd.Parent = game:GetService("TextChatService")
		command = cmd
	end)
	table.insert(
		conns,
		UserInputService.InputBegan:Connect(function(io: InputObject, processed: boolean)
			if processed or UserInputService:GetFocusedTextBox() ~= nil then
				return
			end
			if io.KeyCode.Name == LawnReadout.KEY then
				setOn(not on)
			end
		end)
	)

	return {
		toggle = function()
			setOn(not on)
		end,
		shown = function(): boolean
			return on
		end,
		stop = function()
			setOn(false)
			for _, c in conns do
				c:Disconnect()
			end
			if command then
				pcall(function()
					command:Destroy()
				end)
			end
			marks:Destroy()
			gui:Destroy()
		end,
	}
end

return LawnReadout
