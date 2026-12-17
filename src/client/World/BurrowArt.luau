--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.BurrowArt
-- The owner's burrow pieces (BRIEF_ADDENDUM D53; his Sea Shack kit: tunnels, rooms, mounds, uploaded as Models), on
-- this client only. The bake marks every place one goes: Workspace.Burrows.<network>.Art.<slot>, attributes ArtModule,
-- ArtAsset, ArtPivot, ArtTris, ArtMeshes, ArtCheck, ArtCheckAt, Kind (Tunnel, Ramp, Headquarters, Entrance). The
-- server loads each module once into ReplicatedStorage.BurrowArt (World/BurrowService.loadArt).
-- Two windows, both moving as the camera and the body move:
--   * the mounds: every Entrance slot within C.surfaceRadius of the camera (a few hundred triangles' worth each), so
--     the holes show on the lawns, the park, the garden and the dunes from the street;
--   * the inside: while the body this player holds is in a burrow (and for C.linger after), that network's slots
--     within C.radius of it, nearest first, until C.maxSlots or C.budgetTris (window()).
-- A network whose modules are all loaded and arrive where the manifest puts them (SewerArt.placedRight on its check
-- mesh) has its parts lining (Workspace.Burrows.<network>.Lining) hidden on this client while any of its art is drawn
-- (LocalTransparencyModifier; collision, the camera's rays and the bodies' stay). Past the inside window the carved
-- earth shows. A module that does not load or arrives wrong leaves its network in plain parts, with one warning.
-- Interface (pure): C; window(slots, space, at, radius, max, budget) -> { index }; mounds(slots, at, radius) ->
--   { index }; cost(slots, indices) -> (tris, meshes)
-- Engine: start(ctx) -> Handle; ctx = { current: () -> Model?, layout: Layout?, root: Instance? (Workspace.Burrows),
--   store: Instance? (ReplicatedStorage.BurrowArt), parent: Instance? (where copies go), camera: (() -> Vector3?)? }
--   Handle = { step(dt), space() -> string?, placed() -> number, hidden() -> { [space]: boolean },
--   bad() -> { [module]: boolean }, stop() }
-- No side effects on require.

local Import = require("../Import")
local BurrowLayout = Import.shared("World/BurrowLayout") :: typeof(require("../../shared/World/BurrowLayout"))
local SewerArt = require("./SewerArt")

type Layout = typeof(BurrowLayout.new((nil :: any) :: any))

local BurrowArt = {}

BurrowArt.C = {
	radius = 40, -- studs from the body to a slot's pivot: the inside window (pieces are 9 to 17 long)
	maxSlots = 10,
	budgetTris = 110000, -- the inside window draws at most this many triangles (the rooms are about 20,000 each)
	surfaceRadius = 300, -- studs from the camera to a mound: drawn
	every = 0.25, -- s between moving the windows
	rescanEvery = 2.0, -- s between looking for slots and modules again (streaming and loading bring them late)
	linger = 1.0, -- s the inside stays after the body leaves the burrow's hollow
	checkTol = 0.35,
}

export type Slot = SewerArt.Slot & { kind: string }

-- The inside window: slots of `space` within `radius` of `at`, nearest first, while there are at most `max` and their
-- triangles stay within `budget`.
function BurrowArt.window(
	slots: { Slot },
	space: string,
	at: Vector3,
	radius: number,
	max: number,
	budget: number
): { number }
	local out = {}
	local tris = 0
	for _, i in SewerArt.window(slots :: any, space, at, radius, max) do
		local t = slots[i].tris
		if tris + t > budget then
			break
		end
		tris += t
		table.insert(out, i)
	end
	return out
end

-- The mounds to draw: every Entrance slot within `radius` of `at` (the camera), any network.
function BurrowArt.mounds(slots: { Slot }, at: Vector3, radius: number): { number }
	local out = {}
	for i, s in slots do
		if s.kind == "Entrance" and (s.pivot.Position - at).Magnitude <= radius then
			table.insert(out, i)
		end
	end
	return out
end

function BurrowArt.cost(slots: { Slot }, indices: { number }): (number, number)
	return SewerArt.cost(slots :: any, indices)
end

export type Handle = {
	step: (dt: number) -> (),
	space: () -> string?,
	placed: () -> number,
	hidden: () -> { [string]: boolean },
	bad: () -> { [string]: boolean },
	stop: () -> (),
}

export type Context = {
	current: () -> Model?,
	layout: Layout?,
	root: Instance?,
	store: Instance?,
	parent: Instance?,
	camera: (() -> Vector3?)?,
}

function BurrowArt.start(ctx: Context): Handle
	local C = BurrowArt.C
	local layout = ctx.layout or BurrowLayout.default()
	local RunService = game:GetService("RunService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local slots: { Slot } = {}
	local linings: { [string]: { BasePart } } = {}
	local copies: { [string]: Instance } = {}
	local bad: { [string]: boolean } = {}
	local warned: { [string]: boolean } = {}
	local checked: { [string]: boolean } = {}
	local hidden: { [string]: boolean } = {}
	local folder: Instance? = nil
	local lastSpace: string? = nil
	local since = math.huge
	local here: string? = nil
	local clock, scanClock = C.every, C.rescanEvery

	local function rootOf(): Instance?
		return ctx.root or workspace:FindFirstChild("Burrows")
	end
	local function storeOf(): Instance?
		return ctx.store or ReplicatedStorage:FindFirstChild("BurrowArt")
	end
	local function cameraAt(): Vector3?
		if ctx.camera then
			return ctx.camera()
		end
		local cam = workspace.CurrentCamera
		return if cam then cam.CFrame.Position else nil
	end

	local function scan()
		table.clear(slots)
		table.clear(linings)
		local root = rootOf()
		if root == nil then
			return
		end
		for _, net in root:GetChildren() do
			local space = net:GetAttribute("Space")
			if type(space) ~= "string" then
				continue
			end
			local art = net:FindFirstChild("Art")
			if art then
				for _, m in art:GetChildren() do
					local pivot = m:GetAttribute("ArtPivot")
					local module = m:GetAttribute("ArtModule")
					if typeof(pivot) == "CFrame" and type(module) == "string" then
						local check = m:GetAttribute("ArtCheck")
						local checkAt = m:GetAttribute("ArtCheckAt")
						local kind = m:GetAttribute("Kind")
						table.insert(slots, {
							key = `{net.Name}/{m.Name}`,
							model = m,
							module = module,
							space = space,
							pivot = pivot :: CFrame,
							tris = (m:GetAttribute("ArtTris") or 0) :: number,
							meshes = (m:GetAttribute("ArtMeshes") or 0) :: number,
							check = if type(check) == "string" then check else nil,
							checkAt = if typeof(checkAt) == "Vector3" then checkAt :: Vector3 else nil,
							kind = if type(kind) == "string" then kind else "Tunnel",
						})
					end
				end
			end
			local lining = net:FindFirstChild("Lining")
			if lining then
				local parts = {}
				for _, d in lining:GetDescendants() do
					if d:IsA("BasePart") then
						table.insert(parts, d :: BasePart)
					end
				end
				linings[space] = parts
			end
		end
	end

	local function setHidden(space: string, on: boolean)
		if (hidden[space] == true) == on then
			return
		end
		if on then
			hidden[space] = true
		else
			hidden[space] = nil
		end
		local parts: { BasePart } = linings[space] or {}
		for _, p in parts do
			p.LocalTransparencyModifier = if on then 1 else 0
		end
	end

	local function fail(module: string, why: string)
		bad[module] = true
		if not warned[module] then
			warned[module] = true
			warn(`[BurrowArt] the owner's piece {module} {why}: that burrow stays in plain parts`)
		end
	end

	-- every module this network uses is loaded, a Model, and arrives where its manifest says (each checked once)
	local readyCache: { [string]: boolean } = {}
	local function ready(space: string, store: Instance): boolean
		if readyCache[space] then
			return true
		end
		local any = false
		for _, s in slots do
			if s.space ~= space then
				continue
			end
			any = true
			if bad[s.module] then
				return false
			end
			local template = store:FindFirstChild(s.module)
			if template == nil then
				return false
			end
			if not checked[s.module] then
				if not template:IsA("Model") then
					fail(s.module, "is not a Model in ReplicatedStorage.BurrowArt")
					return false
				end
				local probe = (template :: Model):Clone()
				probe:PivotTo(s.pivot)
				local right = SewerArt.placedRight(probe, s, C.checkTol)
				probe:Destroy()
				if not right then
					fail(s.module, `did not arrive where its manifest puts {s.check}`)
					return false
				end
				checked[s.module] = true
			end
		end
		readyCache[space] = any
		return any
	end

	local function clear()
		for key, c in copies do
			c:Destroy()
			copies[key] = nil
		end
		for space in hidden do
			setHidden(space, false)
		end
	end

	local function move(active: string?, at: Vector3?, cam: Vector3?)
		local store = storeOf()
		if store == nil then
			clear()
			return
		end
		local want: { [string]: Slot } = {}
		if cam then
			for _, i in BurrowArt.mounds(slots, cam :: Vector3, C.surfaceRadius) do
				local s = slots[i]
				if ready(s.space, store :: Instance) then
					want[s.key or tostring(i)] = s
				end
			end
		end
		if active and at and ready(active :: string, store :: Instance) then
			for _, i in BurrowArt.window(slots, active :: string, at :: Vector3, C.radius, C.maxSlots, C.budgetTris) do
				local s = slots[i]
				want[s.key or tostring(i)] = s
			end
		end
		for key, c in copies do
			if want[key] == nil then
				c:Destroy()
				copies[key] = nil
			end
		end
		local drawn: { [string]: boolean } = {}
		for key, s in want do
			drawn[s.space] = true
			if not copies[key] then
				if folder == nil or (folder :: Instance).Parent == nil then
					local f = Instance.new("Folder")
					f.Name = "BurrowArtLocal"
					f.Parent = ctx.parent or workspace
					folder = f
				end
				local template = (store :: Instance):FindFirstChild(s.module) :: Model
				local copy = template:Clone()
				copy:PivotTo(s.pivot)
				copy.Parent = folder
				copies[key] = copy
			end
		end
		for space in linings do
			setHidden(space, drawn[space] == true)
		end
	end

	local function step(dt: number)
		clock += dt
		scanClock += dt
		if clock < C.every then
			return
		end
		clock = 0
		if scanClock >= C.rescanEvery then
			scanClock = 0
			-- (the copies stay: their keys are the slots' own; a network streamed in again gets its lining hidden anew)
			scan()
			table.clear(readyCache)
			for space in hidden do
				local parts: { BasePart } = linings[space] or {}
				for _, p in parts do
					p.LocalTransparencyModifier = 1
				end
			end
		end
		local body = ctx.current()
		local root = if body then body.PrimaryPart else nil
		local at: Vector3? = nil
		here = nil
		if layout and body and root then
			local p = root.Position
			local hip = body:GetAttribute("HipHeight")
			local feet = p.Y - (if type(hip) == "number" then hip else 0)
			here = (layout :: Layout).contains(p.X, feet, p.Z)
			at = Vector3.new(p.X, feet, p.Z)
		end
		if here then
			lastSpace, since = here, 0
		else
			since += C.every
		end
		local active = if here then here elseif since < C.linger then lastSpace else nil
		move(active, at, cameraAt())
	end

	local conn = RunService.Heartbeat:Connect(step)
	return {
		step = step,
		space = function(): string?
			return here
		end,
		placed = function(): number
			local n = 0
			for _ in copies do
				n += 1
			end
			return n
		end,
		hidden = function(): { [string]: boolean }
			return hidden
		end,
		bad = function(): { [string]: boolean }
			return bad
		end,
		stop = function()
			conn:Disconnect()
			clear()
			if folder then
				folder:Destroy()
				folder = nil
			end
		end,
	}
end

return BurrowArt
