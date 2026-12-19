--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.ClientWorld
-- The world callbacks the client motors need (BUILD_PLAN §1.4 Movement/*, §4.4 #5): ground from a
-- downward raycast against the baked town and terrain, starting just above the body's reference
-- height so a roof overhead never counts (the pure World/Ground answer is the fallback where nothing
-- is hit, e.g. before the town streams in); walls from a small overlap query that respects
-- CanCollide; water from World/Height's river; the rail world (Movement/RailWorld) built once, in
-- the background, from Shared.Generated, a frame given back every RailWorld.BUDGET of work.
-- The ground is what the player SEES as ground (squirrel motor work, 2026-11-09): the baked town lays thin
-- non-colliding plates over the terrain (lot ground, banks, court tiles, pads, a few road segments), up to
-- 0.3 st above the colliding surface. A second ray, limited to Town.Lots and Town.Roads, finds the topmost
-- such plate above the solid hit (groundLike), so feet stand on the drawn surface instead of inside it.
-- A wall is what the body cannot step onto (owner 2026-11-10: "the squirrel catches and gets stuck on the
-- crack between the sidewalk and grass"): the wall probe starts STEP above the feet, so a kerb, a paving
-- edge or a plate lip is ground to climb (the ground ray finds its top and the motor rises onto it), and
-- only something taller than a step stops the body. The probe used to reach down to 0.25 st, where every
-- kerb met from the low side counted as a wall.
-- The body is as wide as it is drawn (owner 2026-11-10: "make sure squirrel cannot run through houses";
-- the screenshot showed it half inside a house's plinth): `blocked` is a box BODY_HALF to each side, from
-- one step above the feet to the top of the body. It used to be a sphere 0.35 st across, a seventh of the
-- body, so the drawn squirrel sank into every wall it met. `blockedCore` is the old narrow probe at the
-- new height: the motor uses it only while the body already overlaps something (it let go of a downspout
-- on a wall), so it can come away but never pass through. The invisible cylinders that give tree boughs
-- their collision (Town.Props.Tree_*.R*) are not walls: v5.4 had none, and they would stop a leap between
-- branches.
-- Three refinements from review (2026-11-10):
--   * `blockedHalf` is the same box at a narrower half-width: the motor's fallback uses the widest one
--     that is clear where the body stands, so a body inside its own box never presses in deeper.
--   * A tree trunk is round, the query sees its square bounding box, and the walk-in grab measures from
--     the trunk's centre: trunks are tested by their round section at the narrow radius, or the widest
--     oaks would stop the body just outside the reach that climbs them.
--   * The lowest BODY_RISE of the box counts only at the body's core: where the ground rises toward a
--     kerb, the kerb seen from a half-width out stands taller than a step and would be a wall again.
-- The town's cars (owner's playtest 2026-11-18: "I did run right through a car"): they are drawn on this client only
-- (Render/VehicleView) and their parts are not in these queries (Client/Main ignores the ghosts' folder), so the cars
-- this client draws are kept as numbers in `cars` (a Shared/Traffic/Solid set VehicleView refills every frame), and
-- groundAt, blocked, blockedCore and blockedHalf meet them too (Solid.squirrelWorld): a car is a wall at the body's
-- box, its roof ground the same ray finds (v5.4 let a squirrel stand on a car's roof; a moving car slides out from
-- under it). The server's validator meets the same boxes (Server/Movement/ValidatorWorld).
-- The streams (D54): the ground ray stops at terrain water (the river's and the sea's surface: the river's and the
-- sea's back-to-bank rules, Movement/Recovery.waterFall, see the body there), except over a stream's or a pond's
-- water (World/Height.streamWater), where it looks through to the bed: a squirrel (1.7 st tall) wades in water 1.5 st
-- deep at most, and a car fords it. `throughWater` is that choice, pure.
-- Interface: get() -> ClientWorld { groundAt, blocked, blockedCore, blockedHalf, blockedRadius, waterAt,
--   clamp, rail() -> RailWorld?, ignore(instances), cars }; groundLike(name, sizeY, transparency) -> boolean
--   (pure); STEP; BODY_HALF; BODY_TOP; BODY_RISE; wallProbe(feetY) -> centreY, radius (pure);
--   bodyProbe(feetY) -> centreY, sizeX, sizeY, sizeZ (pure); isBough(name, parentName) -> boolean (pure);
--   isTrunk(name, parentName) -> boolean (pure); trunkClear(axisDistance, trunkRadius) -> boolean (pure);
--   perchOn(rail, spaceOf?, x, y, z) -> (kind?, hollow?) (pure) and the instance's perchAt(x, y, z): the route a
--   body's feet stand on, for Animation/AnimationDriver's idle bodies not held here (owner D55); PERCH
-- No side effects on require (services are looked up on first get()).

local Import = require("../Import")
local Ground = Import.shared("World/Ground") :: typeof(require("../../shared/World/Ground"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local RailWorld = Import.shared("Movement/RailWorld") :: typeof(require("../../shared/Movement/RailWorld"))
local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))
local CollisionGroups = Import.shared("World/CollisionGroups") :: typeof(require("../../shared/World/CollisionGroups"))
local Solid = Import.shared("Traffic/Solid") :: typeof(require("../../shared/Traffic/Solid"))
local GroundPlate = Import.shared("World/GroundPlate") :: typeof(require("../../shared/World/GroundPlate"))
local HollowLayout = Import.shared("World/HollowLayout") :: typeof(require("../../shared/World/HollowLayout"))

export type ClientWorld = {
	groundAt: (x: number, z: number, refY: number) -> number,
	blocked: (x: number, z: number, y: number) -> boolean,
	blockedCore: (x: number, z: number, y: number) -> boolean,
	blockedHalf: (x: number, z: number, y: number, half: number) -> boolean,
	blockedRadius: (x: number, z: number, y: number, r: number) -> boolean,
	wallsFrom: (x: number, z: number, y: number) -> (), -- where a motor's wall sweep starts (a car over the body lets it out)
	waterAt: (x: number, z: number) -> number?,
	clamp: { minX: number, maxX: number, minZ: number, maxZ: number },
	rail: () -> any?,
	ignore: (list: { Instance }) -> (),
	railReady: boolean,
	perchAt: (x: number, y: number, z: number) -> (string?, boolean?),
	cars: any, -- the cars this client draws: a Traffic/Solid set (Render/VehicleView fills it every frame; types do not cross Import)
}

local ClientWorld = {}

local singleton: ClientWorld? = nil

-- Where a route's line may be from the feet of a body standing on it: a body is drawn above the line (a wire's
-- top 0.08 studs over it, a bough's 1.25: Routes/Motion's visual lifts), never beside it.
-- An enclosed run (a burrow's or a storm drain's tunnel) draws the body on its line (no lift): feet more than
-- `tunnelAbove` over it are on the ground above the tunnel, not in it (D56: the lawn over a burrow read as a hollow).
ClientWorld.PERCH = { reach = 2.5, side = 0.6, below = 0.3, above = 1.6, tunnelAbove = 0.6 }

-- The kind of route (Routes/Registry.KINDS) the feet at (x, y, z) stand on, and whether that route is inside a
-- hollow tree (`spaceOf`: World/HollowLayout's), or nil: on no route (the ground, a roof's flat). A trunk is not
-- stood on. `rail` is a Movement/RailWorld world (nil while it builds). Pure.
function ClientWorld.perchOn(
	rail: any?,
	spaceOf: ((routeId: number) -> string?)?,
	x: number,
	y: number,
	z: number
): (string?, boolean?)
	if rail == nil then
		return nil, nil
	end
	local P = ClientWorld.PERCH
	local hit = rail.index:nearest(x, y - 0.5, z, P.reach)
	if hit == nil then
		return nil, nil
	end
	local route = rail.registry:get(hit.routeId)
	local dx, dz, up = hit.x - x, hit.z - z, y - hit.y
	if
		route == nil
		or route.kind == "trunk"
		or dx * dx + dz * dz > P.side * P.side
		or up < -P.below
		or up > (if route.kind == "tunnel" then P.tunnelAbove else P.above)
	then
		return nil, nil
	end
	return route.kind, spaceOf ~= nil and spaceOf(hit.routeId) ~= nil
end

-- Is a non-colliding part of the town a ground plate worth standing on? (Shared/World/GroundPlate.like: the server's
-- floor ray takes the same plates, Server/Movement/ValidatorWorld.engineRays)
function ClientWorld.groundLike(name: string, sizeY: number, transparency: number): boolean
	return GroundPlate.like(name, sizeY, transparency)
end

-- The tallest thing a walking body steps onto (SquirrelMotor.params.glueMin: the same height it follows
-- down without leaving the ground), and the wall probe above it: a sphere from STEP to STEP + 0.7 over
-- the feet, the height of a squirrel's body.
ClientWorld.STEP = 0.75
ClientWorld.PROBE_RADIUS = 0.35
function ClientWorld.wallProbe(feetY: number): (number, number)
	return feetY + ClientWorld.STEP + ClientWorld.PROBE_RADIUS, ClientWorld.PROBE_RADIUS
end

-- The body's own box: BODY_HALF to each side of the centre (v5.4's collision radius was 0.32 u = 0.8 st;
-- the drawn squirrel's nose reaches further), from STEP to BODY_TOP above the feet.
ClientWorld.BODY_HALF = 1.0
ClientWorld.BODY_TOP = 1.7
function ClientWorld.bodyProbe(feetY: number): (number, number, number, number)
	local sy = ClientWorld.BODY_TOP - ClientWorld.STEP
	return feetY + ClientWorld.STEP + sy / 2, ClientWorld.BODY_HALF * 2, sy, ClientWorld.BODY_HALF * 2
end

-- Ground that falls away from a step makes it taller than STEP as seen from the body's centre, a
-- half-width out; the lowest BODY_RISE of the box therefore counts only at the body's core.
ClientWorld.BODY_RISE = 0.25

-- Is this colliding part a tree's trunk cylinder (Tree_<id>.Trunk_<k> or .TrunkFoot)?
function ClientWorld.isTrunk(name: string, parentName: string): boolean
	return string.sub(name, 1, 5) == "Trunk" and string.sub(parentName, 1, 5) == "Tree_"
end

-- Is a body whose centre is `axisDistance` from a trunk's axis clear of a trunk of that radius? The body
-- comes as near the bark as the narrow probe.
function ClientWorld.trunkClear(axisDistance: number, trunkRadius: number): boolean
	return axisDistance > trunkRadius + ClientWorld.PROBE_RADIUS
end

-- Does the ground ray look through the water it met at (x, z)? Only a stream's or a pond's (D54; the header).
function ClientWorld.throughWater(hitWater: boolean, x: number, z: number): boolean
	return hitWater and Height.streamWater(x, z) ~= nil
end

-- Is this colliding part one of the invisible bough cylinders of a tree (Tree_<id>.R<route>_<i>)?
function ClientWorld.isBough(name: string, parentName: string): boolean
	return string.match(name, "^R%d") ~= nil and string.sub(parentName, 1, 5) == "Tree_"
end

local PLATE_REFRESH = 1 -- seconds between looks for Town.Lots / Town.Roads (they stream in)
local PLATE_HOPS = 4

function ClientWorld.get(): ClientWorld
	if singleton then
		return singleton
	end
	local ignoreList: { Instance } = {}
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Exclude
	ray.RespectCanCollide = true
	-- (the same ray through the water: a stream's bed, D54)
	local wet = RaycastParams.new()
	wet.FilterType = Enum.RaycastFilterType.Exclude
	wet.RespectCanCollide = true
	wet.IgnoreWater = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	-- the wall probes look past bough cylinders, so they need more than the first part found
	local walls = OverlapParams.new()
	walls.FilterType = Enum.RaycastFilterType.Exclude
	walls.RespectCanCollide = true
	walls.MaxParts = 24
	-- the squirrel's queries run in its own collision group (Shared/World/CollisionGroups): the alley roof's people
	-- fence lets it through, the fence on the people's stair does not. The server registers the groups; until they
	-- have reached this computer the queries stay in Default.
	task.spawn(function()
		local PhysicsService = game:GetService("PhysicsService")
		for _ = 1, 60 do
			local ok, ready = pcall(function()
				return PhysicsService:IsCollisionGroupRegistered(CollisionGroups.SQUIRREL_PROBE)
			end)
			if ok and ready then
				ray.CollisionGroup = CollisionGroups.SQUIRREL_PROBE
				wet.CollisionGroup = CollisionGroups.SQUIRREL_PROBE
				overlap.CollisionGroup = CollisionGroups.SQUIRREL_PROBE
				walls.CollisionGroup = CollisionGroups.SQUIRREL_PROBE
				return
			end
			task.wait(1)
		end
	end)
	local function solid(found: { BasePart }, x: number, cy: number, z: number): boolean
		for _, part in found do
			local parent = part.Parent
			local parentName = if parent then parent.Name else ""
			if ClientWorld.isBough(part.Name, parentName) then
				continue
			end
			if ClientWorld.isTrunk(part.Name, parentName) then
				-- a cylinder's axis is its local X: the distance from it is in local Y and Z
				local p = part.CFrame:PointToObjectSpace(Vector3.new(x, cy, z))
				if ClientWorld.trunkClear(math.sqrt(p.Y * p.Y + p.Z * p.Z), part.Size.Y / 2) then
					continue
				end
			end
			return true
		end
		return false
	end
	local function boxed(x: number, cy: number, z: number, sx: number, sy: number, sz: number): boolean
		return solid(workspace:GetPartBoundsInBox(CFrame.new(x, cy, z), Vector3.new(sx, sy, sz), walls), x, cy, z)
	end
	local function cored(x: number, z: number, y: number): boolean
		local cy, r = ClientWorld.wallProbe(y)
		return solid(workspace:GetPartBoundsInRadius(Vector3.new(x, cy, z), r, walls), x, cy, z)
	end
	-- the body's box at a half-width: the whole box above BODY_RISE, and its lowest slice only at the core
	local function body(x: number, z: number, y: number, half: number): boolean
		local cy, _, sy = ClientWorld.bodyProbe(y)
		if not boxed(x, cy, z, half * 2, sy, half * 2) then
			return false
		end
		local rise = ClientWorld.BODY_RISE
		if boxed(x, cy + rise / 2, z, half * 2, sy - rise, half * 2) then
			return true
		end
		return cored(x, z, y)
	end

	-- the plate ray: only the folders that hold ground plates, colliding or not
	local plate = RaycastParams.new()
	plate.FilterType = Enum.RaycastFilterType.Include
	plate.RespectCanCollide = false
	local plateCount, plateAt = 0, -math.huge
	local function plates(): boolean
		local now = os.clock()
		if now - plateAt >= PLATE_REFRESH then
			plateAt = now
			local list: { Instance } = {}
			local town = workspace:FindFirstChild("Town")
			if town then
				for _, n in GroundPlate.FOLDERS do
					local f = town:FindFirstChild(n)
					if f then
						table.insert(list, f)
					end
				end
			end
			if #list ~= plateCount then
				plateCount = #list
				plate.FilterDescendantsInstances = list
			end
		end
		return plateCount > 0
	end

	-- the same terrain function the server and the bake use (D32 extensions): without it the analytic
	-- fallback, the river and the world clamp are the v5.4 rectangle only
	local okExt, ext = pcall(function()
		return Data.default():module("TerrainExtensions")
	end)
	if okExt and type(ext) == "table" and (ext :: any).worldClampU then
		Height.configure(ext)
	end
	local clamp = Height.worldClamp() -- studs
	local rail: any? = nil

	local self: ClientWorld
	self = {
		railReady = false,
		cars = Solid.newSet(),
		clamp = { minX = clamp.minX, maxX = clamp.maxX, minZ = clamp.minZ, maxZ = clamp.maxZ },
		groundAt = function(x: number, z: number, refY: number): number
			local top = refY + 1.5
			local hit = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -400, 0), ray)
			if hit and ClientWorld.throughWater(hit.Material == Enum.Material.Water, x, z) then
				hit = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -400, 0), wet)
			end
			local solidY = if hit then hit.Position.Y else Ground.groundAt(x, z, refY)
			if plates() then
				local from = top
				for _ = 1, PLATE_HOPS do
					if from - solidY <= 0.01 then
						break
					end
					local p = workspace:Raycast(Vector3.new(x, from, z), Vector3.new(0, solidY - from, 0), plate)
					if p == nil then
						break
					end
					local part = p.Instance
					if part.CanCollide then
						break -- the solid ray already answered for this one
					end
					if ClientWorld.groundLike(part.Name, part.Size.Y, part.Transparency) then
						return math.max(p.Position.Y, solidY)
					end
					from = p.Position.Y - 0.01
				end
			end
			return solidY
		end,
		blocked = function(x: number, z: number, y: number): boolean
			return body(x, z, y, ClientWorld.BODY_HALF)
		end,
		blockedCore = cored,
		blockedHalf = body,
		wallsFrom = function(_x: number, _z: number, _y: number) end,
		blockedRadius = function(x: number, z: number, y: number, r: number): boolean
			return #workspace:GetPartBoundsInRadius(Vector3.new(x, y + 0.3, z), r, overlap) > 0
		end,
		waterAt = function(x: number, z: number): number?
			if Height.insideRiverWater(x, z) then
				return Height.WATER_Y
			end
			return nil
		end,
		rail = function(): any?
			return rail
		end,
		perchAt = function(x: number, y: number, z: number): (string?, boolean?)
			local hollows = if rail then HollowLayout.default() else nil
			return ClientWorld.perchOn(rail, if hollows then hollows.spaceOf else nil, x, y, z)
		end,
		ignore = function(list: { Instance })
			for _, i in list do
				table.insert(ignoreList, i)
			end
			ray.FilterDescendantsInstances = ignoreList
			wet.FilterDescendantsInstances = ignoreList
			overlap.FilterDescendantsInstances = ignoreList
			walls.FilterDescendantsInstances = ignoreList
		end,
	}
	-- the cars, as walls and roofs, in the motor's own tests
	local withCars = Solid.squirrelWorld(self, self.cars)
	self.groundAt, self.blocked, self.blockedCore, self.blockedHalf, self.wallsFrom =
		withCars.groundAt, withCars.blocked, withCars.blockedCore, withCars.blockedHalf, withCars.wallsFrom
	-- The rail world: 5,103 routes, about 2 s of work in Lune and several on a phone (2026-11-22). Deferred, so get()
	-- returns at once, and built in steps of RailWorld.BUDGET with a frame given back between them, so the loading
	-- screen (UI/PlayMenu.loading, waiting on railReady) keeps drawing; published whole, only once it is complete
	-- (until then rail() is nil and the squirrel runs on RailWorld.empty(), Controllers/Squirrel).
	task.defer(function()
		local ok, result = pcall(function()
			return RailWorld.get(
				Data.default(),
				Height.at,
				RailWorld.yielder(RailWorld.BUDGET, function()
					task.wait()
				end)
			)
		end)
		if ok then
			rail = result
			self.railReady = true
		else
			warn(`ClientWorld: rail world unavailable ({result}); squirrels run on the ground only`)
		end
	end)
	singleton = self
	return self
end

return ClientWorld
