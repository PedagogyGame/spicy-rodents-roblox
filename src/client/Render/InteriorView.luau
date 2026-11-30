--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.InteriorView
-- The insides of the fitted-out buildings (owner D44: "an inside for every building"; WorldGen/Builders/Fitout). The
-- town has their shells (floor, outer walls, roof, the street door), which the server and every client share; what
-- stands inside (partitions, inner doors, the rooms' floors, walls, lights and furniture) is baked apart into
-- ReplicatedStorage.Interiors, one Model per lot (WorldGen/Bake.interiors), and built here, on this client only, for
-- the few buildings nearest the camera:
--   * a building's inside is built when the camera comes within NEAR studs of its footprint, nearest first, at most
--     MAX at once and one a look (PERIOD), and destroyed past FAR (hysteresis: no flicker at the edge);
--   * nothing of it collides but the partitions and the ceilings, which a body can never stand on (the server never
--     has these parts, and its movement checks only ever see fewer walls than the client: Server/Movement/ValidatorWorld);
--   * Render/DoorView opens its inner doors and Render/TownLights lights its rooms at night, as for the town's lots
--     (both watch FOLDER).
-- A building of several storeys (the condominium, Builders/Condo) is one Model a storey (Bake.interiors: Y0 and Y1, the
-- storey's heights): a storey counts VERT studs further for every stud the camera is above or below it, so from the
-- street its ground floor is built and the storeys above as the camera climbs the stairs.
-- Cost: a fitted-out home is about 250 parts and 5 lights, a shop or an office 150 to 300, the galleria about 900;
-- MAX of them at a time. The look is a distance per building every PERIOD (72 boxes), nothing per frame.
-- Started by Render/TownView.start. No service access at require time (Lune tests require this).
-- Interface: FOLDER, NEAR, FAR, MAX, PERIOD; entries(templates) -> { Entry }; distance(e, x, z) -> studs;
--   choose(entries, x, z, shown, C?, y?) -> (add: { id }, drop: { id }) (pure); start() -> (folder, stop)

local InteriorView = {}

InteriorView.FOLDER = "TownInteriors" -- the Workspace folder the insides are built in (this client's own)
InteriorView.NEAR = 120 -- studs from the camera to a building's footprint: its inside is built
InteriorView.FAR = 150 -- and past this it is destroyed
InteriorView.MAX = 4 -- insides built at once
InteriorView.PERIOD = 0.5 -- seconds between looks
InteriorView.VERT = 10 -- studs of distance per stud of height between the camera and a storey

export type Entry = {
	id: string,
	x: number,
	z: number,
	hw: number,
	hd: number,
	template: any,
	y0: number?, -- a storey's band of heights
	y1: number?,
}
export type Config = { NEAR: number, FAR: number, MAX: number }

-- The lots' insides from the Interiors folder (each Model carries LotId, CX, CZ, HW, HD).
function InteriorView.entries(templates: any): { Entry }
	local out: { Entry } = {}
	for _, m in templates:GetChildren() do
		local x, z, hw, hd = m:GetAttribute("CX"), m:GetAttribute("CZ"), m:GetAttribute("HW"), m:GetAttribute("HD")
		if type(x) == "number" and type(z) == "number" and type(hw) == "number" and type(hd) == "number" then
			local y0, y1 = m:GetAttribute("Y0"), m:GetAttribute("Y1")
			table.insert(out, {
				id = m.Name,
				x = x,
				z = z,
				hw = hw,
				hd = hd,
				template = m,
				y0 = if type(y0) == "number" then y0 else nil,
				y1 = if type(y1) == "number" then y1 else nil,
			})
		end
	end
	return out
end

-- Studs from (x, z) to the building's footprint (0 inside it); for a storey, VERT more a stud of height from y to it.
function InteriorView.distance(e: Entry, x: number, z: number, y: number?): number
	local dx = math.max(math.abs(x - e.x) - e.hw, 0)
	local dz = math.max(math.abs(z - e.z) - e.hd, 0)
	local d = math.sqrt(dx * dx + dz * dz)
	local y0, y1 = e.y0, e.y1
	if y and y0 and y1 then
		d += InteriorView.VERT * math.max(y0 - y, y - y1, 0)
	end
	return d
end

-- Which insides to build and which to destroy for a camera at (x, z), `shown` being the ids built now: the MAX
-- nearest within FAR may stay; one of them not yet built is added only within NEAR; every other built one goes.
-- Pure; ties by id, so every look gives the same answer.
function InteriorView.choose(
	entries: { Entry },
	x: number,
	z: number,
	shown: { [string]: boolean },
	C: Config?,
	y: number?
): ({ string }, { string })
	local cfg: Config = C or InteriorView :: any
	local near: { { d: number, e: Entry } } = {}
	for _, e in entries do
		local d = InteriorView.distance(e, x, z, y)
		if d <= cfg.FAR then
			table.insert(near, { d = d, e = e })
		end
	end
	table.sort(near, function(a, b)
		if a.d == b.d then
			return a.e.id < b.e.id
		end
		return a.d < b.d
	end)
	local keep: { [string]: boolean } = {}
	local add: { string } = {}
	for k = 1, math.min(cfg.MAX, #near) do
		local n = near[k]
		if shown[n.e.id] then
			keep[n.e.id] = true
		elseif n.d <= cfg.NEAR then
			keep[n.e.id] = true
			table.insert(add, n.e.id)
		end
	end
	local drop: { string } = {}
	for id in shown do
		if not keep[id] then
			table.insert(drop, id)
		end
	end
	table.sort(drop)
	return add, drop
end

-- Creates FOLDER in the Workspace at once (DoorView and TownLights watch it) and starts looking. Returns the folder
-- and a stop that destroys every inside built.
function InteriorView.start(): (Instance, () -> ())
	local RunService = game:GetService("RunService")
	local folder = Instance.new("Folder")
	folder.Name = InteriorView.FOLDER
	folder.Parent = workspace
	local alive = true
	local conn: RBXScriptConnection? = nil
	local built: { [string]: Instance } = {}
	local shown: { [string]: boolean } = {}
	task.spawn(function()
		local templates = game:GetService("ReplicatedStorage"):WaitForChild("Interiors", 60)
		if not alive or templates == nil then
			return -- no streamed insides in this place: the shells stand empty
		end
		local entries = InteriorView.entries(templates)
		local byId: { [string]: Entry } = {}
		for _, e in entries do
			byId[e.id] = e
		end
		local acc = InteriorView.PERIOD
		conn = RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < InteriorView.PERIOD then
				return
			end
			acc = 0
			local cam = workspace.CurrentCamera
			if cam == nil then
				return
			end
			local p = cam.CFrame.Position
			local add, drop = InteriorView.choose(entries, p.X, p.Z, shown, nil, p.Y)
			for _, id in drop do
				local m = built[id]
				if m then
					m:Destroy()
				end
				built[id], shown[id] = nil, nil
			end
			-- one a look: a clone of a few hundred parts is one frame's work
			local id = add[1]
			if id then
				local m = byId[id].template:Clone()
				m.Parent = folder
				built[id], shown[id] = m, true
			end
		end)
	end)
	return folder,
		function()
			alive = false
			if conn then
				conn:Disconnect()
			end
			folder:Destroy()
			table.clear(built)
			table.clear(shown)
		end
end

return InteriorView
