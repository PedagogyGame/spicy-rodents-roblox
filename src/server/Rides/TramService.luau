--!strict
-- ServerScriptService.Server.Rides.TramService
-- The rideable trolley's server half (owner D52: "have that little tram that's around town be something you can actually
-- get into and maybe perhaps sit down on"). The trolley is the AI fleet's (Server/Traffic/TrafficService, Traffic/Fleet
-- "CITY TROLLEY"): it keeps its timetable and stands TROLLEY_DWELL real seconds at each of its three stops
-- (Traffic/AICarMotor). Every client draws it from the pose stream (Traffic/Ghost); this service only holds the people
-- in it, as the balloon's and the sky lift's do (Rides/BalloonService, Rides/SkyLiftService). People only: animals are
-- refused with words, as on every ride in town. Free.
--   * A post at each stop (Shared/Rides/Tram.doorSpot: abreast of the middle door, between the car and the kerb)
--     carries the prompt "Ride the trolley" (E; attribute Door = true so E belongs to the prompt). It is enabled only
--     while the trolley stands at that stop with its doors open (Tram.standing): from arrival to OFF_CLOSE before it
--     leaves. Its Full attribute says no place is free (the client hides it from everyone but the riders).
--   * press(player, stop) (the prompt): a rate limit (PRESS_GAP); a rider at the stop the trolley stands at gets off;
--     otherwise boarding: refusals always say why (pick a body, animals, drivers, a game, a patient, another ride,
--     too far from the door, no trolley here, leaving, full). Boarding needs the trolley at THIS stop with more than
--     Tram.BOARD_CLOSE of its dwell left, and the body within REACH of the post: never while it moves, never between
--     stops, never from across town.
--   * Boarding: the body's root is anchored and the body sits on its place (Tram.seatWorld from the fleet's own pose of
--     the trolley), moved every PLACE_PERIOD; the body carries attribute Ride = Tram.rideTag(k) ("tram/<k>": every
--     client re-places it on its own drawing of the trolley each frame, Client/Rides/TramView, seated: the sit clip);
--     the player gets DeviceGranted { device = "ride", kind = "trolley", cabin = the fleet id, seat = k } (first person
--     from the place's eye with free look; V the outside view: Client/Possession/PossessionClient) and the player
--     attribute OnRide = "tram". The first free place from the door is given (places fill from the middle door out).
--   * Getting off: the prompt again, or the jump key (the client fires ReplicatedStorage.TramLeave), only while the
--     trolley stands at a stop (Tram.alightable). The body is stood on the sidewalk opposite the door
--     (Tram.setDownSpot: a spot per place), unanchored and handed back; DeviceReleased("ride_end"); "Welcome to <stop>".
--     Anywhere else the words say it stops at the next stop.
--   * A rider whose player leaves or takes another body: the player is let go at once (DeviceReleased "ride_left"),
--     the body held (Town.hold: brain asleep) on its place until the trolley next stands at a stop, and set down there.
--     Never dropped between stops into traffic. A body destroyed mid-ride is dropped from the books.
--   * The rest of the game refuses a rider a new body, a minigame and a car (refusal / guardInteract, as the balloon).
--   * carries(body): the riders' bodies are nobody's road hazard (Boot/Game's traffic world: the trolley must not wait
--     for its own passengers, nor the boulevard's cars for people sitting by its windows).
-- Engine only inside the functions; no side effects on require. Steppable: step() reads the vehicle it is given.
-- Interface: start(opts) -> Service; new(opts) -> Service; gameTown(parts) -> Town; Service:press(player, stop) ->
--   (ok, words?); Service:leave(player) -> (ok, words?); Service:step(dt?); Service:gone(player); Service:busy(player)
--   -> "riding" | nil; Service:refusal(player, what) -> words?; Service:guardInteract(interact, tell);
--   Service:carries(body) -> boolean; Service:promptState(stop) -> (enabled, full); Service:seatsFree() -> n;
--   Service:counts() -> { riding, held }; Service:stop(); constants PRESS_GAP, REACH, REACH_Y, PLACE_PERIOD,
--   PROMPT_DISTANCE, PROMPT_PERIOD, WORDS, FOLDER, LEAVE_REMOTE

local Import = require("../Import")
local Tram = Import.shared("Rides/Tram") :: typeof(require("../../shared/Rides/Tram"))
local Height = Import.shared("World/Height") :: typeof(require("../../shared/World/Height"))
local BodyPin = require("../Movement/BodyPin")
local SkyLiftService = require("./SkyLiftService")

local TramService = {}
TramService.__index = TramService

TramService.FOLDER = "TramService" -- the stops' posts under opts.parent
TramService.LEAVE_REMOTE = "TramLeave" -- ReplicatedStorage RemoteEvent: the rider's jump key (get off at a stop)
TramService.PRESS_GAP = 0.75 -- seconds: a player's presses closer than this are ignored (rate limit)
TramService.PROMPT_DISTANCE = 16 -- the prompt's reach (every place in the car reaches it to get off)
TramService.REACH = 20 -- studs (plan) from the post the server accepts a press from
TramService.REACH_Y = 10
TramService.PLACE_PERIOD = 0.1 -- seconds between the server's placings of a rider (the clients draw them)
TramService.PROMPT_PERIOD = 0.2 -- seconds between prompt refreshes
TramService.SET_DOWN_LIFT = 0.6 -- studs over the ground a body is stood (it settles onto the sidewalk)

TramService.WORDS = table.freeze({
	action = "Ride the trolley",
	object = "CITY TROLLEY (free)",
	getOff = "Get off the trolley",
	noBody = "Pick a person from the menu first (M)",
	animal = "Only people ride the trolley. Animals keep to the pavement",
	riding = "You are on the trolley: it lets you off at the next stop",
	notNear = "Walk up to the trolley's door first",
	none = "No trolley at this stop now: wait for it here",
	leaving = "The trolley is pulling away: wait for the next one",
	full = "The trolley is full: wait for the next one",
	boarded = "All aboard: E or Space at a stop to get off",
	notAtStop = "The trolley only stops at its stops: wait for the next one",
	arrive = "Welcome to %s",
	busyRide = "You are on another ride",
})
TramService.WORDS_PLAY = "Not while you are on the trolley"

export type Hold = SkyLiftService.Hold
export type Town = {
	canRide: (player: any) -> (boolean, string?),
	bodyOf: (player: any) -> any?,
	notify: (player: any, text: string) -> (),
	refuse: (player: any, text: string) -> (),
	grant: (player: any, payload: { [string]: any }) -> (),
	release: (player: any, why: string) -> (),
	hold: (body: any) -> Hold?,
	standOffset: ((body: any) -> number)?,
	giveBack: ((player: any, body: any) -> ())?,
	elsewhere: ((player: any) -> string?)?, -- busy with another ride (the sky lift, the balloon): its words
	groundAt: ((x: number, z: number) -> number)?, -- the ground's height (default World/Height.at)
}
export type GameParts = {
	possession: any,
	runtime: any,
	devices: any?,
	fire: (player: any, payload: { [string]: any }) -> (),
	attractions: (() -> any?)?,
	net: Instance?,
	skylift: any?,
	balloon: any?,
}
export type Opts = {
	town: Town?,
	game: GameParts?,
	vehicle: (() -> any?)?, -- (new() needs it; start() makes it from `traffic` when it is not given) -- the fleet's trolley record (AICarMotor.Vehicle: x, y, z, yaw, phase, atStop, timer, speed)
	now: (() -> number)?, -- seconds (the rate limit and the placing period; default os.clock)
	traffic: any?, -- start(): TrafficService, when `vehicle` is not given (its byId[Tram.VEHICLE_ID])
	rs: Instance?,
	parent: Instance?,
	prompts: boolean?, -- default true
	heartbeat: boolean?,
	players: boolean?,
}

type Rider = {
	player: any?, -- nil once its player let go of the body
	body: any,
	seat: number,
	root: any?,
	wasAnchored: boolean,
	offset: number, -- the body's pivot over its feet when standing
	hold: Hold?,
	orphaned: boolean,
	placedAt: number?, -- now() of the last placing
}
type Post = { stop: number, part: any, prompt: any?, enabled: boolean?, full: boolean? }

local function isInstance(v: any): boolean
	return typeof(v) == "Instance"
end

local function pivotOf(body: any): Vector3?
	local ok, cf = pcall(function()
		return body:GetPivot()
	end)
	return if ok and cf then (cf :: CFrame).Position else nil
end

function TramService.new(opts: Opts): any
	local town = opts.town
	assert(town ~= nil, "TramService.new: opts.town")
	local vehicle = opts.vehicle
	assert(vehicle ~= nil, "TramService.new: opts.vehicle")
	local self = setmetatable({
		town = town,
		vehicle = vehicle,
		now = opts.now or os.clock,
		seats = {} :: { [number]: Rider },
		riderOf = {} :: { [any]: Rider },
		riders = {} :: { Rider },
		bodies = {} :: { [any]: boolean },
		lastPress = {} :: { [any]: number },
		posts = {} :: { Post },
		conns = {} :: { RBXScriptConnection },
		folder = nil :: any,
		promptAcc = math.huge,
	}, TramService)
	if opts.prompts ~= false then
		self:_posts(opts.parent or workspace)
	end
	return self
end

function TramService.busy(self: any, player: any): string?
	return if self.riderOf[player] then "riding" else nil
end

-- What the rest of the game refuses a rider, in words (nil: allowed). `what`: "pick", "play", "interact".
function TramService.refusal(self: any, player: any, what: string): string?
	if self:busy(player) == "riding" then
		return if what == "play" then TramService.WORDS_PLAY else TramService.WORDS.riding
	end
	return nil
end

function TramService.guardInteract(
	self: any,
	interact: (svc: any, player: any) -> (boolean, string?),
	tell: (player: any, text: string) -> ()
): (svc: any, player: any) -> (boolean, string?)
	return function(svc: any, player: any): (boolean, string?)
		local words = self:refusal(player, "interact")
		if words then
			tell(player, words)
			return true, nil
		end
		return interact(svc, player)
	end
end

-- a rider's body (held or not): nobody's road hazard
function TramService.carries(self: any, body: any): boolean
	return self.bodies[body] == true
end

function TramService.seatsFree(self: any): number
	local n = 0
	for k = 1, #Tram.SEATS do
		if self.seats[k] == nil then
			n += 1
		end
	end
	return n
end

-- the free place nearest the middle door (the benches fill from the doorway out)
local function freeSeat(self: any): number?
	local best, bestD = nil, math.huge
	for k, s in Tram.SEATS do
		if self.seats[k] == nil then
			local d = math.abs(s[3]) + (if s[1] > 0 then 0 else 0.5)
			if d < bestD then
				best, bestD = k, d
			end
		end
	end
	return best
end

-- The prompt at `stop` now: enabled while the trolley stands there with its doors open; full when no place is free.
function TramService.promptState(self: any, stop: number): (boolean, boolean)
	local here = Tram.alightable(self.vehicle())
	return here == stop, self:seatsFree() == 0
end

local function seatCFrame(v: any, k: number): (CFrame, number, number, number, number)
	local x, y, z, yaw = Tram.seatWorld(v.x, v.y, v.z, v.yaw, k)
	return CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0), x, y, z, yaw
end

local function place(r: Rider, v: any, clock: number, force: boolean?)
	local last = r.placedAt
	if not force and last and clock - last < TramService.PLACE_PERIOD then
		return
	end
	r.placedAt = clock
	local cf, x, y, z, yaw = seatCFrame(v, r.seat)
	if r.hold then
		-- (a hold places the body's pivot: here the seated root, as the clients draw it)
		r.hold.place(x, y, z, yaw)
	else
		r.body:PivotTo(cf)
	end
end

function TramService.press(self: any, player: any, stop: number): (boolean, string?)
	local town = self.town :: Town
	local W = TramService.WORDS
	if type(stop) ~= "number" or Tram.STOPS[stop] == nil then
		return false, nil
	end
	local clock = self.now()
	local last = self.lastPress[player]
	if last and clock - last < TramService.PRESS_GAP and clock >= last then
		return false, nil -- (a rate limit: said nothing)
	end
	self.lastPress[player] = clock
	local v = self.vehicle()
	local mine = self.riderOf[player]
	if mine then
		if Tram.alightable(v) == stop then
			return self:_alight(mine, stop)
		end
		town.refuse(player, W.riding)
		return false, W.riding
	end
	local function no(words: string): (boolean, string?)
		town.refuse(player, words)
		return false, words
	end
	local ok, why = town.canRide(player)
	if not ok then
		return no(why or W.noBody)
	end
	if town.elsewhere then
		local busyWords = town.elsewhere(player)
		if busyWords then
			return no(busyWords)
		end
	end
	local body = town.bodyOf(player)
	if body == nil then
		return no(W.noBody)
	end
	local pos = pivotOf(body)
	local px, pz = Tram.doorSpot(stop)
	local groundAt = town.groundAt or Height.at
	local py = groundAt(px, pz)
	if
		pos == nil
		or (pos.X - px) ^ 2 + (pos.Z - pz) ^ 2 > TramService.REACH ^ 2
		or math.abs(pos.Y - py) > TramService.REACH_Y
	then
		return no(W.notNear)
	end
	local here, left = Tram.standing(v)
	if here ~= stop then
		return no(W.none)
	end
	if left <= Tram.BOARD_CLOSE then
		return no(W.leaving)
	end
	local k = freeSeat(self)
	if k == nil then
		return no(W.full)
	end
	self:_board(player, body, k, v)
	town.notify(player, W.boarded)
	return true, W.boarded
end

function TramService._board(self: any, player: any, body: any, k: number, v: any)
	local town = self.town :: Town
	local root = body.PrimaryPart
	local offset = 3
	if town.standOffset then
		local ok, o = pcall(town.standOffset, body)
		if ok and type(o) == "number" and o > 0 and o < 10 then
			offset = o
		end
	end
	local r: Rider = {
		player = player,
		body = body,
		seat = k,
		root = root,
		wasAnchored = if root then root.Anchored == true else false,
		offset = offset,
		hold = nil,
		orphaned = false,
		placedAt = nil,
	}
	self.seats[k] = r
	table.insert(self.riders, r)
	self.riderOf[player] = r
	self.bodies[body] = true
	if root then
		root.Anchored = true
	end
	place(r, v, self.now(), true)
	body:SetAttribute("Ride", Tram.rideTag(k))
	pcall(function()
		player:SetAttribute("OnRide", Tram.RIDE_ID)
	end)
	town.grant(player, {
		device = "ride",
		kind = "trolley", -- Client/Possession/PossessionClient: first person from the place's eye, V toggles
		ride = Tram.RIDE_ID,
		firstPerson = true,
		cabin = Tram.VEHICLE_ID, -- (the sky lift's field: the camera's vehicle)
		seat = k,
	})
end

-- Take a rider off the books (its place freed).
function TramService._drop(self: any, r: Rider)
	if self.seats[r.seat] == r then
		self.seats[r.seat] = nil
	end
	local i = table.find(self.riders, r)
	if i then
		table.remove(self.riders, i)
	end
	self.bodies[r.body] = nil
	local player = r.player
	if player ~= nil and self.riderOf[player] == r then
		self.riderOf[player] = nil
	end
end

-- Stand a rider on the sidewalk at `stop` (its place's spot), its body handed back (or freed to its brain).
function TramService._setDown(self: any, r: Rider, stop: number, words: string?)
	local town = self.town :: Town
	local x, z, yaw = Tram.setDownSpot(stop, r.seat)
	local groundAt = town.groundAt or Height.at
	local okY, gy = pcall(groundAt, x, z)
	local y = (if okY and type(gy) == "number" then gy else 0) + TramService.SET_DOWN_LIFT
	pcall(function()
		r.body:SetAttribute("Ride", nil)
	end)
	if r.hold then
		local free = r.hold.free
		local ok, err = pcall(function()
			free(x, y, z, yaw)
		end)
		if not ok then
			warn(`[Tram] free failed: {err}`)
		end
	else
		pcall(function()
			r.body:PivotTo(CFrame.new(x, y + r.offset, z) * CFrame.Angles(0, yaw, 0))
		end)
		-- (a body the squirrel validator keeps stays anchored and the server's: Movement/BodyPin)
		BodyPin.letGo(r.root, r.wasAnchored)
	end
	local player = r.player
	if player ~= nil and not r.orphaned then
		if town.giveBack then
			pcall(town.giveBack, player, r.body)
		end
		pcall(function()
			player:SetAttribute("OnRide", nil)
		end)
		town.release(player, "ride_end")
		if words then
			town.notify(player, words)
		end
	end
	self:_drop(r)
end

function TramService._alight(self: any, r: Rider, stop: number): (boolean, string?)
	local words = string.format(TramService.WORDS.arrive, Tram.STOPS[stop].name)
	self:_setDown(r, stop, words)
	return true, words
end

-- The rider's jump key (the client's TramLeave): off at the stop the trolley stands at, else words.
function TramService.leave(self: any, player: any): (boolean, string?)
	local r = self.riderOf[player]
	if r == nil then
		return false, nil
	end
	local clock = self.now()
	local last = self.lastPress[player]
	if last and clock - last < TramService.PRESS_GAP and clock >= last then
		return false, nil
	end
	self.lastPress[player] = clock
	local stop = Tram.alightable(self.vehicle())
	if stop == nil then
		self.town.refuse(player, TramService.WORDS.notAtStop)
		return false, TramService.WORDS.notAtStop
	end
	return self:_alight(r, stop)
end

-- The player let go of a riding body (left the game, took another body): the player is free at once, the body is
-- held on its place, brain asleep, and set down at the next stop (at once when the trolley stands at one).
function TramService._orphan(self: any, r: Rider)
	local player = r.player
	r.orphaned = true
	if player ~= nil then
		if self.riderOf[player] == r then
			self.riderOf[player] = nil
		end
		pcall(function()
			player:SetAttribute("OnRide", nil)
		end)
		if (not isInstance(player)) or (player :: any).Parent ~= nil then
			pcall(self.town.release, player, "ride_left")
		end
	end
	r.player = nil
	local ok, h = pcall(self.town.hold, r.body)
	r.hold = if ok then h else nil
	if not ok then
		warn(`[Tram] hold failed: {h}`)
	end
end

function TramService.gone(self: any, player: any)
	local r = self.riderOf[player]
	if r then
		self.riderOf[player] = nil
		r.player = nil
	end
	self.lastPress[player] = nil
end

function TramService.step(self: any, dt: number?)
	local town = self.town :: Town
	local v = self.vehicle()
	local stop = Tram.alightable(v)
	for i = #self.riders, 1, -1 do
		local r = self.riders[i]
		if r == nil then
			continue
		end
		if isInstance(r.body) and r.body.Parent == nil then
			-- the body is gone (destroyed): nothing to carry
			local player = r.player
			self:_drop(r)
			if player ~= nil then
				pcall(function()
					player:SetAttribute("OnRide", nil)
				end)
				pcall(town.release, player, "ride_end")
			end
			continue
		end
		if not r.orphaned and (r.player == nil or town.bodyOf(r.player) ~= r.body) then
			self:_orphan(r)
		end
		if r.orphaned and stop ~= nil then
			self:_setDown(r, stop, nil)
			continue
		end
		if v ~= nil then
			local clock = self.now()
			local ok, err = pcall(function()
				place(r, v, clock)
			end)
			if not ok then
				warn(`[Tram] place failed: {err}`)
			end
		end
	end
	self.promptAcc += dt or 0
	if self.promptAcc >= TramService.PROMPT_PERIOD then
		self.promptAcc = 0
		self:_prompts()
	end
end

-- ===== the posts: one prompt at each stop =====

function TramService._posts(self: any, parent: Instance)
	local folder: Instance? = parent:FindFirstChild(TramService.FOLDER)
	if folder == nil then
		local f = Instance.new("Folder")
		f.Name = TramService.FOLDER
		f.Parent = parent
		folder = f
	end
	self.folder = folder
	local W = TramService.WORDS
	local groundAt = (self.town :: Town).groundAt or Height.at
	for i, s in Tram.STOPS do
		local x, z = Tram.doorSpot(i)
		local y = groundAt(x, z)
		local part = Instance.new("Part")
		part.Name = `Stop_{s.hx}`
		part.Size = Vector3.new(1, 5, 1)
		part.CFrame = CFrame.new(x, y + 2.5, z)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part:SetAttribute("TramStop", i)
		part.Parent = folder
		local p = Instance.new("ProximityPrompt")
		p.Name = "TramPrompt"
		p.ActionText = W.action
		p.ObjectText = W.object
		p.KeyboardKeyCode = Enum.KeyCode.E
		p.HoldDuration = 0
		p.MaxActivationDistance = TramService.PROMPT_DISTANCE
		p.RequiresLineOfSight = false
		p.Enabled = false
		p:SetAttribute("Door", true) -- E belongs to the prompt, not to the vehicles (Client/Minigames/MinigameClient)
		p:SetAttribute("TramStop", i)
		p.Parent = part
		table.insert(
			self.conns,
			p.Triggered:Connect(function(player: Player)
				local ok, err = pcall(self.press, self, player, i)
				if not ok then
					warn(`[Tram] press failed: {err}`)
				end
			end)
		)
		table.insert(self.posts, { stop = i, part = part, prompt = p })
	end
	self:_prompts()
end

function TramService._prompts(self: any)
	for _, post in self.posts :: { Post } do
		local enabled, full = self:promptState(post.stop)
		if post.enabled ~= enabled and post.prompt then
			post.enabled = enabled
			post.prompt.Enabled = enabled
		end
		if post.prompt and post.prompt:GetAttribute("Open") ~= enabled then
			-- (the client shows the prompt from this, Client/Rides/TramView: its own Enabled is a local override)
			post.prompt:SetAttribute("Open", enabled)
		end
		if post.full ~= full and post.prompt then
			post.full = full
			post.prompt:SetAttribute("Full", full)
		end
	end
end

function TramService.counts(self: any): { [string]: number }
	local riding, held = 0, 0
	for _, r in self.riders :: { Rider } do
		if r.orphaned then
			held += 1
		else
			riding += 1
		end
	end
	return { riding = riding, held = held }
end

function TramService.stop(self: any)
	for _, c in self.conns do
		c:Disconnect()
	end
	table.clear(self.conns)
	-- nobody is left aboard: everyone is stood at the stop nearest the trolley
	local v = self.vehicle()
	local nearest = 1
	if v then
		local best = math.huge
		for i, s in Tram.STOPS do
			local d = math.abs(s.x - v.x)
			if d < best then
				nearest, best = i, d
			end
		end
	end
	for i = #self.riders, 1, -1 do
		pcall(self._setDown, self, self.riders[i], nearest, nil)
	end
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
end

-- The Town from Boot/Game's objects (engine only): the sky lift's (people only, its hold, grant, release, words) with
-- the trolley's own words for animals, and the sky lift and the balloons as "elsewhere".
function TramService.gameTown(parts: GameParts): Town
	local sky = SkyLiftService.gameTown(parts :: any)
	return {
		canRide = function(player: any): (boolean, string?)
			local ok, why = sky.canRide(player)
			if not ok and why == SkyLiftService.WORDS.animal then
				return false, TramService.WORDS.animal
			end
			return ok, why
		end,
		bodyOf = sky.bodyOf,
		notify = sky.notify,
		refuse = sky.refuse,
		grant = sky.grant,
		release = sky.release,
		hold = sky.hold,
		standOffset = sky.standOffset,
		giveBack = sky.giveBack,
		elsewhere = function(player: any): string?
			local lift = parts.skylift
			if lift and lift:busy(player) then
				return "You are on (or waiting for) the sky lift"
			end
			local balloon = parts.balloon
			if balloon and balloon:busy(player) then
				return TramService.WORDS.busyRide
			end
			return nil
		end,
	}
end

function TramService.start(opts: Opts): any
	local o: Opts = table.clone(opts)
	if o.town == nil then
		local parts = o.game
		assert(parts ~= nil, "TramService.start: opts.town or opts.game")
		o.town = TramService.gameTown(parts)
	end
	if o.vehicle == nil then
		local traffic = o.traffic
		assert(traffic ~= nil, "TramService.start: opts.vehicle or opts.traffic")
		o.vehicle = function(): any?
			return traffic.byId[Tram.VEHICLE_ID]
		end
	end
	local svc = TramService.new(o)
	if o.players ~= false then
		table.insert(
			svc.conns,
			game:GetService("Players").PlayerRemoving:Connect(function(player: Player)
				svc:gone(player)
			end)
		)
		local rs = o.rs or game:GetService("ReplicatedStorage")
		local ev = rs:FindFirstChild(TramService.LEAVE_REMOTE)
		if ev == nil then
			ev = Instance.new("RemoteEvent")
			ev.Name = TramService.LEAVE_REMOTE
			ev.Parent = rs
		end
		table.insert(
			svc.conns,
			(ev :: RemoteEvent).OnServerEvent:Connect(function(player: Player)
				local ok, err = pcall(svc.leave, svc, player)
				if not ok then
					warn(`[Tram] leave failed: {err}`)
				end
			end)
		)
	end
	if o.heartbeat ~= false then
		table.insert(
			svc.conns,
			game:GetService("RunService").Heartbeat:Connect(function(dt: number)
				local ok, err = pcall(svc.step, svc, math.min(dt, 0.1))
				if not ok then
					warn(`[Tram] step failed: {err}`)
				end
			end)
		)
	end
	print(`[Tram] running: {#Tram.STOPS} stops, {#Tram.SEATS} places`)
	return svc
end

return TramService
