--!strict
-- ServerScriptService.Server.Actors.ActorsRuntime
-- The engine runtime of the actor model (BUILD_PLAN §1.3 server frame, §1.5, §4.4 #3, #5): builds the
-- town's AI population (Server/AI/TownAI on Shared/Data), gives every actor a body
-- (Actors/BodyFactory) in workspace.Bodies, registers them with ActorService, wires Possession
-- (the single handoff; onHandoff marks the actor teleported in SweptCollision and resets the
-- MoveValidator through Movement/MovementService when given, rule 12), RoleService (join, leave,
-- the 50th-arrival turn-away) and the device fleet (Actors/DeviceService). Every Heartbeat: TownAI
-- steps brains and AI motors, then one workspace:BulkMoveTo over the AI bodies' roots (rule 4);
-- possessed bodies are the players'. Reset routes to Possession.recover (Movement/Recovery picks the
-- quay or the last safe position; for a held squirrel, Movement/MovementService.safeTarget: the places its accepted
-- clean grounded packets stood on a floor).
-- The one call Main.server needs: ActorsRuntime.start({}) (after WorldBoot). The S2 test place keeps
-- its own harness.
-- Interface: start(opts) -> Runtime { world, actors, possession, roles, devices, pickBody(player, rung),
--   become(player, species, variant?) -> (ok, reason), placeOf(actor) -> (x, y, z) (the body's pivot as the server holds
--   it: invariant D), ward(actor, on) -> boolean (D55, below), stop() }; speciesForRung(rung); AI_ONLY;
--   pickFree(actors, free, species, variant?, near?) -> town actor? (pure); heldPoseOf, placeOf, feedHeld (pure: the
--   held place every server system reads for a player-held squirrel, invariant D)
-- The townsfolk's homes (owner D49): their front doors read off Workspace.Town.Lots (AI/HomeDoors), their day on the
-- game clock (Shared/Time/Clock, TownAI.setClock); a body at home is moved under its house once and then left alone
-- (no BulkMoveTo, no attribute writes) until it comes out; who is in is published for the houses' lights
-- (ReplicatedStorage[HouseLights.RESIDENTS], one attribute a home: Client/Render/TownLights).
-- Engine only inside the functions. No side effects on require.

local Import = require("../Import")
local PossessionState =
	Import.shared("Actors/PossessionState") :: typeof(require("../../shared/Actors/PossessionState"))
local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))
local Units = Import.shared("Config/Units") :: typeof(require("../../shared/Config/Units"))
local Recovery = Import.shared("Movement/Recovery") :: typeof(require("../../shared/Movement/Recovery"))
local ActorService = require("./ActorService")
local Possession = require("./Possession")
local BodyFactory = require("./BodyFactory")
local DeviceService = require("./DeviceService")
local Clock = Import.shared("Time/Clock") :: typeof(require("../../shared/Time/Clock"))
local HouseLights = Import.shared("World/HouseLights") :: typeof(require("../../shared/World/HouseLights"))
local TownAI = require("../AI/TownAI")
local HomeDoors = require("../AI/HomeDoors")

export type Opts = {
	data: any?,
	seed: number?,
	humans: number?, -- override standing humans (engine tests)
	squirrels: number?,
	devices: boolean?, -- spawn the vehicle fleet (default true)
	players: boolean?, -- connect PlayerAdded / PlayerRemoving (default true)
	movement: any?, -- Movement/MovementService instance (onHandoff)
	roles: any?, -- a RoleService constructor module (default Server/Roles/RoleService)
	purse: ((player: any) -> any)?, -- the town wallet's purse for a joining player (Boot/Game.wallet's purse hook: join, then the face)
	reputation: any?, -- Reputation/ReputationService: the human queue's reputation term (RoleService deps.reputation)
	engine: any?, -- Possession.Engine override (engine tests drive PlayerLike stubs)
}

export type Runtime = {
	world: any,
	actors: any,
	possession: any,
	roles: any?,
	devices: any?,
	bodies: Folder,
	byTownId: { [number]: any },
	pickBody: (player: any, rung: string?) -> any?,
	placeOf: (actor: any) -> (number, number, number),
	ward: (actor: any, on: boolean) -> boolean, -- D55: a held body forced to sit is the server's until given back
	become: (player: any, species: string, variant: string?) -> (boolean, string?),
	step: (dt: number) -> (),
	stop: () -> (),
}

local ActorsRuntime = {}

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

-- species and variant a Ladder rung asks for (rung names from Roles/Ladder)
function ActorsRuntime.speciesForRung(rung: string?): (string, string?)
	local r = string.lower(rung or "")
	if string.find(r, "rodent", 1, true) then
		return "squirrel", "spicy"
	elseif string.find(r, "squirrel", 1, true) then
		return "squirrel", "normal"
	elseif string.find(r, "deer", 1, true) then
		return "deer", nil
	elseif string.find(r, "fox", 1, true) then
		return "fox", nil
	end
	return "human", nil
end

-- Posts whose bodies are AI-only and never handed to a player: the street riders (decision 21, data/population.json
-- nonHumanoid: part-built rigs with no Humanoid, which a player could not move and which would fall once let go).
ActorsRuntime.AI_ONLY = table.freeze({ rider = true }) :: { [string]: boolean }

-- pickFree(actors, free, species, variant?, near?): the town actor (TownAI world.actors) a player may be handed: the
-- nearest to `near` (or the lowest id) of that species and variant that `free` allows, a person only from the street
-- (post townsperson; one out of doors before one at home, who steps out of their front door for it); failing that any
-- free person of another post. Never an AI-only post.
function ActorsRuntime.pickFree(
	actors: { any },
	free: (a: any) -> boolean,
	species: string,
	variant: string?,
	near: Vector3?
): any?
	local best, bestD = nil, math.huge
	for _, a in actors do
		if
			a.species == species
			and (variant == nil or a.variant == variant)
			and not ActorsRuntime.AI_ONLY[a.post or ""]
			and (species ~= "human" or a.post == "townsperson")
			and free(a)
		then
			local d = if near then math.sqrt((a.x - near.X) ^ 2 + (a.z - near.Z) ^ 2) else a.id
			if a.home then
				d += 1e7 -- (at home: only when nobody is out)
			end
			if d < bestD then
				best, bestD = a, d
			end
		end
	end
	if best == nil and species == "human" then
		-- above-floor bodies of any other post (Population's re-post step, simplified for W1)
		for _, a in actors do
			if a.species == "human" and not ActorsRuntime.AI_ONLY[a.post or ""] and free(a) then
				return a
			end
		end
	end
	return best
end

local function squirrelFamily(actor: any): boolean
	return actor.species == "squirrel" or actor.species == "rodent"
end

-- heldPoseOf(movement, actor, hip) -> (x, y, z)?: a player-held squirrel's pivot as the server holds it (invariant D,
-- validator round 8: Movement/MovementService.heldPlace, the feet raised by the body's HipHeight `hip`); nil for any
-- other body, or none held. Pure
function ActorsRuntime.heldPoseOf(movement: any?, actor: any, hip: number): (number?, number?, number?)
	if movement and movement.heldPlace and squirrelFamily(actor) then
		local x, y, z = movement:heldPlace(actor.id)
		if x and y and z then
			return x, y + hip, z
		end
	end
	return nil, nil, nil
end

-- placeOf(movement, actor, hip, rec?, offset, pose) -> (x, y, z): THE body place every server system reads (invariant
-- D): a player-held squirrel at its held place (heldPoseOf), else where its AI world record `rec` has it (pivot = feet +
-- `offset`, its root's height over the ground), never its root, which its client writes between the watches; every
-- other body at `pose()` (its pivot: an AI body's is the server's own BulkMoveTo; a held person's is not validated, the
-- generic kinds being log-only). Pure
function ActorsRuntime.placeOf(
	movement: any?,
	actor: any,
	hip: number,
	rec: any?,
	offset: number,
	pose: () -> (number, number, number)
): (number, number, number)
	if actor.mode ~= "ai" and squirrelFamily(actor) then
		local x, y, z = ActorsRuntime.heldPoseOf(movement, actor, hip)
		if x and y and z then
			return x, y, z
		end
		if rec then
			return rec.x, rec.y - rec.hip + offset, rec.z
		end
	end
	return pose()
end

-- feedHeld(movement, a, actor, hip, offset, now?) -> feetY?: a player-held squirrel's AI world record `a` from the held
-- place (perception, traffic, the duel, the lounge's guards, the overhead watch, the drains and the hollows read the
-- record; validator round 8, invariant D): its x, z, y (feet + a.hip) and its pace by the last accepted packet (none
-- older than half a second when `now` is given). nil (and `a` untouched) when no place is held. Pure
function ActorsRuntime.feedHeld(movement: any?, a: any, actor: any, hip: number, offset: number, now: number?): number?
	local hx, hy, hz = ActorsRuntime.heldPoseOf(movement, actor, hip)
	if not (hx and hy and hz) then
		return nil
	end
	a.x, a.z = hx, hz
	a.y = hy - offset + a.hip
	local shot, at = nil, nil
	if movement and movement.motorOf then
		shot, at = movement:motorOf(actor.id)
	end
	local fresh = shot ~= nil and at ~= nil and (now == nil or now - at < 0.5)
	local vx = if fresh and type(shot.vx) == "number" then shot.vx else 0
	local vz = if fresh and type(shot.vz) == "number" then shot.vz else 0
	a.speed = math.sqrt(vx * vx + vz * vz)
	return hy - hip
end

function ActorsRuntime.start(opts: Opts): Runtime
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local data = opts.data or Data.default()
	-- the homes' front doors as the bake built them (owner D49: the townsfolk live in them)
	local doors: { [string]: HomeDoors.Door }? = nil
	local town = workspace:FindFirstChild("Town")
	local lotsFolder = town and town:FindFirstChild("Lots")
	if lotsFolder then
		doors = HomeDoors.fromModels(lotsFolder, function(id: string): (number?, number?)
			local lot = data:lot(id)
			if lot then
				return lot.x, lot.z
			end
			return nil, nil
		end)
	end
	local world = TownAI.build({
		data = data,
		seed = opts.seed,
		humans = opts.humans,
		squirrels = opts.squirrels,
		doors = doors,
	})
	-- the townsfolk's day on the game clock (Boot/DayClock publishes it before the actors start; rebuilt whenever it
	-- is published again)
	local clock: any = nil
	local clockStale = true
	local function gameTime(): (number, number)
		if clockStale then
			clockStale = false
			local ok, c = pcall(Clock.fromEngine)
			clock = if ok then c else nil
		end
		local c = clock
		if c == nil then
			return 9, 12
		end
		local g = c:game()
		return g.day, g.hour
	end
	local clockConns: { RBXScriptConnection } = {}
	for _, name in { "ClockEpoch", "ClockBase", "ClockRate", "ClockRealSecondsPerDay" } do
		table.insert(
			clockConns,
			ReplicatedStorage:GetAttributeChangedSignal(name):Connect(function()
				clockStale = true
			end)
		)
	end
	TownAI.setClock(world, gameTime)
	-- who is in (HouseLights.RESIDENTS): the game day and fraction they came in, or AWAY
	local residents = ReplicatedStorage:FindFirstChild(HouseLights.RESIDENTS) or Instance.new("Folder")
	residents.Name = HouseLights.RESIDENTS
	residents.Parent = ReplicatedStorage
	local wasHome: { [number]: boolean } = {}

	local net = ReplicatedStorage:FindFirstChild(PossessionState.NET.folder) or Instance.new("Folder")
	net.Name = PossessionState.NET.folder
	net.Parent = ReplicatedStorage
	local granted = remote(net, PossessionState.NET.Granted)
	local released = remote(net, PossessionState.NET.Released)
	local recover = remote(net, PossessionState.NET.Recover)

	local bodies = workspace:FindFirstChild("Bodies") or Instance.new("Folder")
	bodies.Name = "Bodies"
	bodies.Parent = workspace

	local actors = ActorService.new()
	local byTownId: { [number]: any } = {}
	local townIdOf: { [string]: number } = {}
	local offsets: { [number]: number } = {}
	local roots: { [number]: BasePart } = {}
	local history: { [string]: any } = {}
	local t0 = workspace:GetServerTimeNow()

	for _, a in world.actors do
		local model = BodyFactory.build(a.species, a.variant, a.id, a.post, a.ride)
		local id = `{a.species}_{a.id}`
		model.Name = id
		model:SetAttribute(PossessionState.ATTR.ActorId, id)
		model:SetAttribute(PossessionState.ATTR.ClipT0, t0)
		offsets[a.id] = ActorService.groundOffset(model)
		roots[a.id] = model.PrimaryPart :: BasePart
		model:PivotTo(Units.yawCFrame(a.yaw, Vector3.new(a.x, a.y - a.hip + offsets[a.id], a.z)))
		model.Parent = bodies
		local townId = a.id
		local brain = {
			suspend = function(): { [string]: any }
				local wasIn = world.actorsById[townId].home == true
				local snap = TownAI.suspend(world, townId)
				if wasIn then
					-- (out of their front door for the player: the body to the step now, where Possession reads it)
					local out = world.actorsById[townId]
					model:PivotTo(
						Units.yawCFrame(out.yaw, Vector3.new(out.x, out.y - out.hip + offsets[townId], out.z))
					)
				end
				return { vx = snap.vx, vy = 0, vz = snap.vz, mode = snap.mode, brain = snap.brain }
			end,
			resume = function(x: number, y: number, z: number)
				local actor = world.actorsById[townId]
				TownAI.resume(world, townId, x, y - offsets[townId] + actor.hip, z)
			end,
		}
		local actor = actors:register(ActorService.actor(id, a.species, a.variant, model, brain, true))
		byTownId[a.id] = actor
		townIdOf[id] = a.id
	end

	local movement = opts.movement
	local isSquirrelFamily = squirrelFamily
	local function hipOf(actor: any): number
		local okH, hip = pcall(function()
			return actor.body:GetAttribute("HipHeight")
		end)
		return if okH and type(hip) == "number" then hip else 0
	end
	local function heldPose(actor: any): (number?, number?, number?)
		return ActorsRuntime.heldPoseOf(movement, actor, hipOf(actor))
	end
	local function placeOf(actor: any): (number, number, number)
		local tid = townIdOf[actor.id]
		return ActorsRuntime.placeOf(
			movement,
			actor,
			hipOf(actor),
			if tid then world.actorsById[tid] else nil,
			if tid then offsets[tid] else 0,
			function(): (number, number, number)
				local x, y, z = actors:poseOf(actor)
				return x, y, z
			end
		)
	end
	local possession = Possession.new({
		heldPose = heldPose,
		actors = actors,
		engine = opts.engine,
		onGranted = function(player: any, payload: any)
			payload.variant = (byTownId[townIdOf[payload.actorId]] or {}).variant
			-- the motor epoch the driver's packets carry (Movement/MovementService; onHandoff made it just before)
			if movement and movement.epochOf then
				payload.motorEpoch = movement:epochOf(payload.actorId)
			end
			-- the sprint meter the driver's motor starts from: the server's own, as the last driver left it (validator
			-- round 9: a body taken winded is taken winded; Movement/MovementService.meterOf)
			if movement and movement.meterOf then
				local now = if type(payload.serverTime) == "number" then payload.serverTime else 0
				payload.stamina, payload.winded = movement:meterOf(payload.actorId, now)
			end
			if typeof(player) == "Instance" then
				granted:FireClient(player :: Player, payload)
			end
		end,
		onReleased = function(player: any, actorId: string, why: string)
			if typeof(player) == "Instance" and player.Parent == Players then
				released:FireClient(player :: Player, actorId, why)
			end
		end,
		onHandoff = function(actor: any, player: any?, kind: "possess" | "release")
			if movement and movement.onHandoff then
				movement:onHandoff(actor, player, kind)
			end
		end,
		onTeleport = function(actor: any, x: number, y: number, z: number, why: string)
			if movement and movement.teleported and (actor.species == "squirrel" or actor.species == "rodent") then
				local okH, hip = pcall(function()
					return actor.body:GetAttribute("HipHeight")
				end)
				local feet = y - (if okH and type(hip) == "number" then hip else 0)
				movement:teleported(actor.id, x, feet, z, why, workspace:GetServerTimeNow())
			end
		end,
		safePose = function(actor: any): (number?, number?, number?, number?)
			local x, y, z, yaw = actors:poseOf(actor)
			local okH, hip = pcall(function()
				return actor.body:GetAttribute("HipHeight")
			end)
			local lift = if okH and type(hip) == "number" then hip else 0
			if movement and movement.safeTarget and (actor.species == "squirrel" or actor.species == "rodent") then
				-- a held squirrel: only where the validator accepted a clean grounded packet over a floor (the server's
				-- own ray), the feet on that floor, never 3 st over it; or the river's quay (validator round 7: the raw
				-- root was recorded as safe, and a Reset put the body 3 st over it, again and again, into the air)
				local fx, fy, fz = movement:safeTarget(actor.id)
				if fx and fy and fz then
					return fx, fy + lift, fz, yaw
				end
				return nil, nil, nil, nil -- (no place the server holds: not moved; never to the root its client writes)
			end
			local h = history[actor.id]
			local rx, ry, rz = x, y + 3, z
			if h then
				local tx, ty, tz = Recovery.resetTarget(h, x, y, z)
				rx, ry, rz = tx, ty + 3, tz
			else
				local qx, qy, qz = Recovery.riverFall(x, y, z)
				if qx and qy and qz then
					rx, ry, rz = qx, qy + 3, qz
				end
			end
			return rx, ry, rz, yaw
		end,
	})

	-- a body the AI holds and that is possessable right now (not a patient on the ground, in an ambulance or in a
	-- hospital bed: Infection/InfectionService); pickFree never offers a street rider (AI_ONLY)
	-- (and whose body is in the town: a body taken out of the Workspace for a while, e.g. one gone off the map or
	-- knocked out, can't be handed to a player; the engine refuses its network owner)
	local function inTown(actor: any): boolean
		local body = actor and actor.body
		if typeof(body) ~= "Instance" then
			return true -- (the specs' stand-in bodies)
		end
		return (body :: Instance):IsDescendantOf(workspace)
	end
	local function free(a: any): boolean
		local actor = byTownId[a.id]
		return actor.possessable ~= false and possession:controllerOf(actor) == "ai" and inTown(actor)
	end
	local function freeOf(species: string, variant: string?, near: Vector3?): any?
		local a = ActorsRuntime.pickFree(world.actors, free, species, variant, near)
		return if a then byTownId[a.id] else nil
	end

	local function pickBody(player: any, rung: string?): any?
		local species, variant = ActorsRuntime.speciesForRung(rung)
		local near: Vector3? = nil
		local current = possession:actorOf(player)
		if current then
			local x, y, z = placeOf(current) -- (invariant D: never the root a held squirrel's client writes)
			near = Vector3.new(x, y, z)
		end
		return freeOf(species, variant, near)
	end

	local roles: any? = nil
	local okRoles, RoleService = pcall(function()
		return opts.roles or require("../Roles/RoleService") :: any
	end)
	if okRoles and RoleService then
		roles = RoleService.new({
			possession = possession,
			pickBody = pickBody,
			purse = opts.purse,
			reputation = opts.reputation,
		})
	end

	local devices: any? = nil
	if opts.devices ~= false then
		devices = DeviceService.start({
			net = net :: Folder,
			speciesOf = function(player: Player): string?
				local a = possession:actorOf(player)
				return if a then a.species else nil
			end,
			bodyOf = function(player: Player): Model?
				local a = possession:actorOf(player)
				return if a then a.body else nil
			end,
			placements = DeviceService.defaultPlacements(data),
		})
	end

	local function become(player: any, species: string, variant: string?): (boolean, string?)
		local target = freeOf(species, variant, nil)
		if target == nil then
			return false, `no free {species}`
		end
		if possession:actorOf(player) then
			if devices then
				devices:exitAll(player)
			end
			return possession:swap(player, target)
		end
		return possession:possess(player, target)
	end

	local parts: { BasePart } = {}
	local cfs: { CFrame } = {}
	local lastAttr = 0
	local parked: { [number]: boolean } = {} -- bodies at home, moved under their house already
	-- who is in, for the houses' lights: written when it changes (the first time, those at home have been in a while)
	local function publishHome(a: any, home: boolean)
		local lot = a.homeLot
		if lot == nil or wasHome[a.id] == home then
			return
		end
		local first = wasHome[a.id] == nil
		wasHome[a.id] = home
		local value = HouseLights.AWAY
		if home then
			local c = clock
			local g = if c then c:game() else nil
			value = if g then g.day + g.dayFrac - (if first then 1 else 0) else 0
		end
		residents:SetAttribute(lot, value)
	end
	-- D55: a bitten body a player holds, forced to sit by the haze (Infection/InfectionService's opts.ward): the server
	-- takes it from the player's controls and moves it as the computer's (its brain back on, its root anchored and the
	-- server's, BulkMoveTo below) until ward(actor, false) gives it back. The player still holds it all the while
	-- (Possession's ledger, player.Character): the camera follows it, their inputs move nothing. A player who lets go
	-- meanwhile leaves the body with the computer as any other (Possession's release); giving back then does nothing.
	local warded: { [any]: boolean } = {}
	local function ward(actor: any, on: boolean): boolean
		local body = actor.body :: Model
		local root = body.PrimaryPart
		if on then
			if warded[actor] or actor.mode ~= "player" or root == nil then
				return false
			end
			local cf = body:GetPivot()
			actors.ops.setMode(body, "ai", nil) -- (anchored, the Humanoid still and upright)
			pcall(function()
				root:SetNetworkOwner(nil)
			end)
			warded[actor] = true
			actor.brain.resume(cf.X, cf.Y, cf.Z)
			body:SetAttribute("Ward", true)
			return true
		end
		if not warded[actor] then
			return false
		end
		warded[actor] = nil
		pcall(function()
			body:SetAttribute("Ward", nil)
		end)
		local driver = actor.driver
		if actor.mode == "player" and driver ~= nil and root ~= nil then
			actor.brain.suspend()
			actors.ops.setMode(body, "player", { vx = 0, vy = 0, vz = 0 })
			pcall(function()
				root:SetNetworkOwner(driver)
			end)
		end
		return true
	end

	local function step(dt: number)
		TownAI.stepFrame(world, math.min(dt, 0.1))
		table.clear(parts)
		table.clear(cfs)
		local now = os.clock()
		local writeAttrs = now - lastAttr > 0.25
		if writeAttrs then
			lastAttr = now
		end
		for _, a in world.actors do
			local actor = byTownId[a.id]
			if a.homeLot then
				publishHome(a, actor.mode == "ai" and a.home == true)
			end
			if actor.mode == "ai" and a.home and parked[a.id] then
				continue -- (at home under the house: nothing to move or tell)
			end
			parked[a.id] = nil
			if actor.mode == "ai" or warded[actor] then
				if a.home then
					parked[a.id] = true
					local body = actor.body :: Model
					body:SetAttribute(PossessionState.ATTR.Speed, 0)
					body:SetAttribute(PossessionState.ATTR.MoveState, "idle")
				end
				table.insert(parts, roots[a.id])
				-- `lift` sinks a hidden patient out of sight (Infection/InfectionService.SINK); `roll` lays a squirrel a
				-- car knocked flat on its side (Wildlife/RoadSquirrels)
				local cf = Units.yawCFrame(a.yaw, Vector3.new(a.x, a.y - a.hip + offsets[a.id] + (a.lift or 0), a.z))
				table.insert(cfs, if a.roll then cf * CFrame.Angles(0, 0, a.roll) else cf)
				if writeAttrs then
					local body = actor.body :: Model
					body:SetAttribute(PossessionState.ATTR.Speed, math.floor(a.speed * 10 + 0.5) / 10)
					body:SetAttribute(
						PossessionState.ATTR.MoveState,
						if a.speed < 0.3 then "idle" elseif a.speed < 9 then "walk" else "run"
					)
					-- a member of staff at work (Brains/Staff work stops: the alley's employees); nil otherwise
					if body:GetAttribute("Task") ~= a.task then
						body:SetAttribute("Task", a.task)
					end
				end
			elseif isSquirrelFamily(actor) and movement and movement.heldPlace then
				-- a held squirrel feeds the AI world from the place the server holds (invariant D, validator round 8:
				-- perception, traffic, the duel, the lounge's guards, the overhead watch all read this record; its root is
				-- its client's to write between the watches): MovementService.heldPlace, and the pace of its accepted
				-- packets; the brain stays suspended. Its Reset is the validator's (MovementService.safeTarget), and the
				-- river its client's motor and the validator's riverEntry; a held place in the water is recovered here
				local feet = ActorsRuntime.feedHeld(
					movement,
					a,
					actor,
					hipOf(actor),
					offsets[a.id],
					workspace:GetServerTimeNow()
				)
				if feet then
					if Recovery.riverFall(a.x, feet, a.z) or not Recovery.isSane(a.x, feet, a.z) then
						local driver = possession:controllerOf(actor)
						if driver ~= "ai" then
							possession:recover(driver)
						end
					end
				end
			else
				local r = roots[a.id]
				local p = r.Position
				-- a held person's (or deer's, or fox's) pose feeds the AI world (not validated: the generic kinds are
				-- log-only); the brain stays suspended
				local v = r.AssemblyLinearVelocity
				a.x, a.z = p.X, p.Z
				a.y = p.Y - offsets[a.id] + a.hip
				a.speed = math.sqrt(v.X * v.X + v.Z * v.Z)
				local h = history[actor.id]
				if h == nil then
					h = Recovery.newHistory()
					history[actor.id] = h
				end
				Recovery.record(
					h,
					now,
					p.X,
					p.Y,
					p.Z,
					r.AssemblyLinearVelocity.Y > -1
						and r.AssemblyLinearVelocity.Y < 1
						and (actor.body :: Model):GetAttribute("Ride") == nil -- a sky-lift seat is not safe ground
				)
				local qx = Recovery.riverFall(p.X, p.Y, p.Z)
				if qx or not Recovery.isSane(p.X, p.Y, p.Z) then
					local driver = possession:controllerOf(actor)
					if driver ~= "ai" then
						possession:recover(driver)
					end
				end
			end
		end
		if #parts > 0 then
			workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end

	-- a plain squirrel let go re-seats only on a rail it could get onto from there (validator round 9: the server's own
	-- rays, Movement/MovementService.railReach)
	if movement and movement.railReach then
		TownAI.setReach(world, function(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): boolean
			return movement:railReach(x0, y0, z0, x1, y1, z1)
		end)
	end
	TownAI.setFocus(world, function()
		local out = {}
		for _, p in Players:GetPlayers() do
			local held = possession:actorOf(p)
			if held then
				local x, _, z = placeOf(held) -- (invariant D)
				table.insert(out, { x = x, z = z })
			end
		end
		return out
	end)

	local conns: { RBXScriptConnection } = {}
	table.insert(conns, RunService.Heartbeat:Connect(step))
	table.insert(
		conns,
		recover.OnServerEvent:Connect(function(player: Player)
			possession:recover(player)
		end)
	)
	if opts.players ~= false then
		local function join(player: Player)
			if roles then
				roles:onJoin(player)
			else
				local body = pickBody(player, nil)
				if body then
					possession:possess(player, body)
				end
			end
		end
		table.insert(conns, Players.PlayerAdded:Connect(join))
		for _, p in Players:GetPlayers() do
			task.spawn(join, p)
		end
		table.insert(
			conns,
			Players.PlayerRemoving:Connect(function(player: Player)
				if devices then
					devices:exitAll(player)
				end
				if roles then
					roles:onLeave(player)
				else
					possession:release(player, "left")
				end
			end)
		)
	end

	return {
		world = world,
		actors = actors,
		possession = possession,
		roles = roles,
		devices = devices,
		bodies = bodies :: Folder,
		byTownId = byTownId,
		pickBody = pickBody,
		placeOf = placeOf,
		become = become,
		ward = ward,
		step = step,
		stop = function()
			for _, c in conns do
				c:Disconnect()
			end
			for _, c in clockConns do
				c:Disconnect()
			end
		end,
	}
end

return ActorsRuntime
