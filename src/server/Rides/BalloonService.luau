--!strict
-- ServerScriptService.Server.Rides.BalloonService
-- The hot air balloon ride's server half (owner D48: two balloons on one loop of seven stations; "1 Spicy Dollar";
-- "only stay docked for 5 min, then leave on its own, just solo with the pilot, if no riders join"). The balloons
-- are never sent over the network: every client draws both from the shared clock (Shared/Rides/Balloon, the one
-- source of truth; Client/Rides/BalloonView). This service only holds the people in them, as the sky lift's does.
--   * Publishes the ride's epoch once (ReplicatedStorage attribute Balloon.EPOCH_ATTRIBUTE; an existing one is kept).
--   * A post at each station's attendant (Balloon.attendantSpot; the attendant is drawn by every client, idle, no
--     dialogue) carries the prompt "Ride the balloon (1 Spicy Dollar)" (E; attribute Door = true so E belongs to
--     the prompt) and a small board over the attendant's head: "Next balloon in N s" (the sooner of the two) or
--     "Balloon here: lifts off in N s". The prompt is enabled only while a balloon is landed here with a free place
--     (and not about to lift off).
--   * press(player, station) (the prompt): refusals always say why (pick a body, animals, drivers, a game, a patient,
--     already riding, too far, no balloon here, lifting off, full, no money). Presses closer than PRESS_GAP apart
--     are ignored (a rate limit), and so is a press while the last one is still being paid for. A free place is
--     held while the wallet takes EconomyRules.PRICES.balloon_ride (wallet.buy with a deliver that checks again
--     and boards: the money comes back when boarding fails) and given up if it does not.
--   * Boarding: the body's root is anchored and the body stands at its socket (Balloon.seatWorld, the pivot its own
--     standing height over it), moved every PLACE_PERIOD; the body carries attribute Ride = Balloon.rideTag(b, k)
--     ("balloon<b>/<k>": every client re-places it on its own drawing of the basket each frame); the player gets
--     DeviceGranted { device = "ride", kind = "balloon", balloon, seat, from, to, liftOff, land } (first person from
--     the socket's eye; V toggles; the HUD counts down: Client/Possession/PossessionClient) and the player
--     attribute OnRide = "balloon".
--   * Until lift-off a rider may step off: the same prompt (the client words it "Step off the balloon" for its own
--     rider) stands them on the pad and gives the money back (nothing was flown) the way it was taken: the share the
--     wallet took from the pocket money goes back to the pocket money (town.pocket read before the buy and inside
--     its deliver; Credits' refund), so boarding and stepping off never turn the hand-out into money that counts
--     toward the human queue.
--   * After touchdown at the next station each rider is set down on the pad behind the basket (Balloon.setDownSpot:
--     a spot per place, apart), the root unanchored and handed back, DeviceReleased("ride_end"), the notice
--     "Welcome to <station>". The Ride attribute is cleared.
--   * A rider whose player leaves (or takes another body) mid-ride: before lift-off the body is let off on the pad
--     at once and the place freed; in the air it is held (Town.hold: brain suspended) on its place until touchdown
--     and set down there. Never dropped in mid-air. A rider whose body is destroyed is dropped from the books and
--     its place freed.
--   * In the air, every STREAM_PERIOD the rider's player is asked to stream in the ground STREAM_AHEAD (600 and
--     900 st) further along the flight (Balloon.ahead; town.streamAround, the sky lift's RequestStreamAroundAsync,
--     one ask at a time), so the terrain and the town ahead are loaded before the balloon gets there (the review
--     from the balloon: streamed-out ground showed the backdrop's underlay).
-- Engine only inside the functions; no side effects on require. Steppable: step() reads the clock it was given.
-- The joiner's lines in Boot/Game.start (after the sky lift, whose Town it reuses):
--   local balloon = BalloonService.start({ game = { ...the sky lift's GameParts..., wallet = wallet,
--     skylift = skylift }, heartbeat = o.heartbeat ~= false })
--   then balloon:step() in Game's step when heartbeat == false, balloon:stop() in stop(), and balloon:refusal(player,
--   what) wherever riding must refuse something (a new body, a game, a car).
-- Interface: start(opts) -> Service; new(opts) -> Service; gameTown(parts) -> Town; publishEpoch(rs, now) -> epoch;
--   Service:press(player, station) -> (ok, words?); Service:step(); Service:gone(player); Service:busy(player) ->
--   "riding" | "paying" | nil; Service:refusal(player, what) -> words?; Service:guardInteract(interact, tell);
--   Service:time(); Service:seatsFree(b) -> count; Service:promptState(station, t) -> (enabled, text) (pure on the
--   books); Service:counts() -> { riding, held, paying }; Service:stop(); constants PRESS_GAP, REACH, BOARD_CLOSE,
--   PLACE_PERIOD, PROMPT_DISTANCE, WORDS, FOLDER, PRICE_ID; priceWords(cents) -> "1 Spicy Dollar" (pure)

local Import = require("../Import")
local Balloon = Import.shared("Rides/Balloon") :: typeof(require("../../shared/Rides/Balloon"))
local Bank = Import.shared("Economy/Bank") :: typeof(require("../../shared/Economy/Bank"))
local EconomyRules = Import.shared("Economy/EconomyRules") :: typeof(require("../../shared/Economy/EconomyRules"))
local BodyPin = require("../Movement/BodyPin")
local SkyLiftService = require("./SkyLiftService")

local BalloonService = {}
BalloonService.__index = BalloonService

BalloonService.FOLDER = "BalloonService" -- the service's own posts under opts.parent
BalloonService.PRICE_ID = "balloon_ride" -- EconomyRules.PRICES / NAMES
BalloonService.PRESS_GAP = 0.75 -- seconds: a player's presses closer than this are ignored (rate limit)
BalloonService.PROMPT_DISTANCE = 12 -- the prompt's reach (a rider in the basket reaches it to step off)
BalloonService.REACH = 20 -- studs (plan) from the attendant the server accepts a press from (the pad and round it)
BalloonService.REACH_Y = 12
BalloonService.BOARD_CLOSE = 3 -- seconds before lift-off boarding (and stepping off) closes
BalloonService.PLACE_PERIOD = 0.1 -- seconds between the server's placings of a rider (the clients draw them)
BalloonService.BOARD_PERIOD = 0.25 -- seconds between prompt and board refreshes
BalloonService.STREAM_AHEAD = table.freeze({ 600, 900 }) -- studs of the track ahead streamed in for a rider
BalloonService.STREAM_PERIOD = 4 -- ride-clock seconds between those asks (14 st/s: 56 st of the track)
BalloonService.BOARD_HEIGHT = 7.5 -- the board over the attendant's head (studs over the pad)
BalloonService.BOARD_REACH = 90 -- studs: the board is drawn within this

local PRICE = EconomyRules.PRICES.balloon_ride

-- The price as the brief words it: whole Spicy Dollars ("1 Spicy Dollar"), else the wallet's own way (Bank.amount).
function BalloonService.priceWords(cents: number): string
	if cents % 100 == 0 and cents > 0 then
		local n = cents // 100
		return if n == 1 then "1 Spicy Dollar" else `{n} Spicy Dollars`
	end
	return Bank.amount(cents)
end

BalloonService.WORDS = table.freeze({
	action = `Ride the balloon ({BalloonService.priceWords(PRICE)})`,
	object = "BALLOON RIDE",
	stepOff = "Step off the balloon",
	noBody = "Pick a person from the menu first (M)",
	animal = "Only people ride the balloon. Animals keep their feet on the ground",
	riding = "You are in the balloon: it sets you down at the next station",
	notNear = "Walk up to the balloon's attendant first",
	none = "No balloon here now: the next one lands in %s",
	liftingOff = "This balloon is lifting off: the next one lands in %s",
	full = "This balloon is full: the next one lands in %s",
	paying = "One moment: still serving you",
	boarded = "Up you get: the balloon lifts off in %s",
	steppedOff = "You stepped off: your money is back",
	tooLate = "Too late to step off: the balloon is lifting off",
	arrive = "Welcome to %s",
	boardNext = "Next balloon in %s",
	boardHere = "Balloon here: lifts off in %s",
	boardFull = "Balloon full: lifts off in %s",
	boardGoing = "Lifting off",
	refund = "a balloon ride (stepped off)",
})
BalloonService.WORDS_PLAY = "Not while you are in the balloon"

-- What the service asks of the rest of the game. gameTown builds it from Boot/Game's objects; specs pass stubs.
export type Hold = {
	place: (x: number, y: number, z: number, yaw: number, speed: number?, task: string?) -> (),
	free: (x: number, y: number, z: number, yaw: number) -> (),
}
export type Town = {
	canRide: (player: any) -> (boolean, string?),
	bodyOf: (player: any) -> any?,
	notify: (player: any, text: string) -> (),
	refuse: (player: any, text: string) -> (),
	grant: (player: any, payload: { [string]: any }) -> (),
	release: (player: any, why: string) -> (),
	-- the wallet: buy(player, id, deliver) as Economy/Credits' (deliver returns true once handed over, else the
	-- money comes back); refund(player, cents, why, fromPocket) pays a purchase back, fromPocket of it to the pocket
	-- money (Credits' refund); pocket(player) -> the pocket money still unspent (Credits' pocket)
	buy: (player: any, id: string, deliver: () -> (boolean?, string?)) -> (boolean, string),
	tell: (player: any, words: string) -> (),
	refund: ((player: any, cents: number, why: string, fromPocket: number) -> ())?,
	pocket: ((player: any) -> number)?,
	hold: (body: any) -> Hold?,
	standOffset: ((body: any) -> number)?,
	giveBack: ((player: any, body: any) -> ())?,
	elsewhere: ((player: any) -> string?)?, -- busy with another ride (the sky lift): its words
	-- ask the engine to stream the ground round `pos` in for the player; done() once answered (the sky lift's)
	streamAround: ((player: any, pos: Vector3, done: () -> ()) -> ())?,
}
export type GameParts = {
	possession: any,
	runtime: any,
	devices: any?,
	fire: (player: any, payload: { [string]: any }) -> (),
	attractions: (() -> any?)?,
	net: Instance?,
	wallet: any, -- Economy/Credits' Wallet
	skylift: any?, -- the sky lift's service (a waiter or rider there is refused here)
}
export type Opts = {
	town: Town?,
	game: GameParts?,
	rs: Instance?,
	now: (() -> number)?,
	parent: Instance?,
	prompts: boolean?, -- default true
	heartbeat: boolean?,
	players: boolean?,
}

type Rider = {
	player: any?, -- nil once its player let go of the body
	body: any,
	balloon: number,
	seat: number,
	from: number,
	to: number,
	liftOff: number, -- ride clock
	land: number,
	root: any?,
	wasAnchored: boolean,
	offset: number, -- the body's pivot over its feet
	fromPocket: number, -- cents of the fare the wallet took from the pocket money (given back there on a step-off)
	hold: Hold?,
	orphaned: boolean,
	placedT: number?,
	streamT: number?, -- the ride clock of the last ask to stream the track ahead in
	streaming: boolean?, -- an ask still unanswered
}
type Post = { station: number, part: any, prompt: any?, label: any?, text: string?, enabled: boolean? }

local function isInstance(v: any): boolean
	return typeof(v) == "Instance"
end

local function secs(n: number): string
	local s = math.max(0, math.ceil(n))
	if s >= 60 then
		return `{s // 60} min {s % 60} s`
	end
	return `{s} s`
end
BalloonService.secs = secs

function BalloonService.publishEpoch(rs: Instance, now: number): number
	local had = rs:GetAttribute(Balloon.EPOCH_ATTRIBUTE)
	if type(had) == "number" then
		return had
	end
	rs:SetAttribute(Balloon.EPOCH_ATTRIBUTE, now)
	return now
end

local function pivotOf(body: any): Vector3?
	local ok, cf = pcall(function()
		return body:GetPivot()
	end)
	return if ok and cf then (cf :: CFrame).Position else nil
end

function BalloonService.new(opts: Opts): any
	local town = opts.town
	assert(town ~= nil, "BalloonService.new: opts.town")
	local rs = opts.rs or game:GetService("ReplicatedStorage")
	local now = opts.now or function(): number
		return workspace:GetServerTimeNow()
	end
	local self = setmetatable({
		town = town,
		now = now,
		epoch = BalloonService.publishEpoch(rs, now()),
		seats = {} :: { [number]: { [number]: any } }, -- balloon -> seat -> Rider | { pending = player }
		riderOf = {} :: { [any]: Rider },
		riders = {} :: { Rider },
		paying = {} :: { [any]: boolean },
		lastPress = {} :: { [any]: number },
		posts = {} :: { Post },
		conns = {} :: { RBXScriptConnection },
		folder = nil :: any,
		boardAcc = math.huge,
	}, BalloonService)
	for b = 1, Balloon.BALLOONS do
		self.seats[b] = {}
	end
	if opts.prompts ~= false then
		self:_posts(opts.parent or workspace)
	end
	return self
end

-- The ride's clock (Shared/Rides/Balloon: t = server time - epoch).
function BalloonService.time(self: any): number
	return Balloon.clock(self.now(), self.epoch)
end

function BalloonService.busy(self: any, player: any): string?
	if self.riderOf[player] then
		return "riding"
	elseif self.paying[player] then
		return "paying"
	end
	return nil
end

-- What the rest of the game refuses a rider, in words (nil: allowed). `what`: "pick" (a new body), "play" (a
-- minigame), "interact" (E for a car). Server/Boot/Game calls these.
function BalloonService.refusal(self: any, player: any, what: string): string?
	local state = self:busy(player)
	if state == "riding" then
		return if what == "play" then BalloonService.WORDS_PLAY else BalloonService.WORDS.riding
	elseif state == "paying" and what ~= "interact" then
		return BalloonService.WORDS.paying
	end
	return nil
end

function BalloonService.guardInteract(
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

function BalloonService.seatsFree(self: any, b: number): number
	local n = 0
	for k = 1, Balloon.SEATS do
		if self.seats[b][k] == nil then
			n += 1
		end
	end
	return n
end

local function freeSeat(self: any, b: number): number?
	for k = 1, Balloon.SEATS do
		if self.seats[b][k] == nil then
			return k
		end
	end
	return nil
end

-- Whether boarding is open at `station` now and on which balloon: (balloon?, seconds to its lift-off)
local function openHere(station: number, t: number): (number?, number)
	local b = Balloon.landedAt(station, t)
	if b == nil then
		return nil, 0
	end
	local left = Balloon.toLiftOff(b, t) or 0
	return b, left
end

-- The prompt's state and the board's words at `station` at t (on the books as they are). Enabled while a balloon
-- is landed here, not about to lift off, with a free place, or with riders aboard (who may step off: each client
-- words the prompt for its own rider and hides it from everyone else while the balloon is full: BalloonView).
function BalloonService.promptState(self: any, station: number, t: number): (boolean, string)
	local W = BalloonService.WORDS
	local b, left = openHere(station, t)
	if b == nil then
		local _, wait = Balloon.nextBalloon(station, t)
		return false, string.format(W.boardNext, secs(wait))
	end
	if left <= BalloonService.BOARD_CLOSE then
		return false, W.boardGoing
	end
	if self:seatsFree(b) == 0 then
		return true, string.format(W.boardFull, secs(left))
	end
	return true, string.format(W.boardHere, secs(left))
end

-- The words for "come back later" at a station: the next landing here after now (the balloon landed here now, if
-- any, counts only on its next lap).
local function nextWords(station: number, t: number, fmt: string): string
	local P = Balloon.period()
	local arrive = Balloon.legs()[station].start
	local wait = math.huge
	for b = 1, Balloon.BALLOONS do
		local s = (arrive - Balloon.sigmaOf(b, t)) % P
		wait = math.min(wait, if s <= 0 then P else s)
	end
	return string.format(fmt, secs(wait))
end

-- A press of a station's prompt: board (paying), or step off (a rider of the balloon landed here, before lift-off).
function BalloonService.press(self: any, player: any, station: number): (boolean, string?)
	local town = self.town :: Town
	local W = BalloonService.WORDS
	if type(station) ~= "number" or Balloon.STATIONS[station] == nil then
		return false, nil
	end
	local clock = self.now()
	local last = self.lastPress[player]
	if last and clock - last < BalloonService.PRESS_GAP and clock >= last then
		return false, nil -- (a rate limit: said nothing)
	end
	self.lastPress[player] = clock
	if self.paying[player] then
		town.refuse(player, W.paying)
		return false, W.paying
	end
	local t = self:time()
	local mine = self.riderOf[player]
	if mine then
		if mine.from == station and t < mine.liftOff then
			return self:_stepOff(mine, t)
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
	local ax, ay, az = Balloon.attendantSpot(station)
	if
		pos == nil
		or (pos.X - ax) ^ 2 + (pos.Z - az) ^ 2 > BalloonService.REACH ^ 2
		or math.abs(pos.Y - ay) > BalloonService.REACH_Y
	then
		return no(W.notNear)
	end
	local b, left = openHere(station, t)
	if b == nil then
		return no(nextWords(station, t, W.none))
	end
	if left <= BalloonService.BOARD_CLOSE then
		return no(nextWords(station, t, W.liftingOff))
	end
	local k = freeSeat(self, b)
	if k == nil then
		return no(nextWords(station, t, W.full))
	end
	-- hold the place while the wallet takes the money; deliver checks everything again and boards
	local hold = { pending = player }
	self.seats[b][k] = hold
	self.paying[player] = true
	local boarded = false
	-- (the pocket money before the buy; inside deliver the fare has been taken, so the fall is its pocket share)
	local function pocketNow(): number?
		if town.pocket == nil then
			return nil
		end
		local okPocket, cents = pcall(town.pocket, player)
		return if okPocket and type(cents) == "number" then cents else nil
	end
	local pocketBefore = pocketNow()
	local okBuy, words = town.buy(player, BalloonService.PRICE_ID, function(): (boolean?, string?)
		local t2 = self:time()
		local b2, left2 = openHere(station, t2)
		if b2 ~= b or left2 <= 0.5 then
			return false, nextWords(station, t2, W.liftingOff)
		end
		if self.seats[b][k] ~= hold or self.riderOf[player] ~= nil then
			return false, W.riding
		end
		local body2 = town.bodyOf(player)
		if body2 ~= body or body2 == nil or (isInstance(body2) and body2.Parent == nil) then
			return false, W.noBody
		end
		local pocketAfter = pocketNow()
		local share = if pocketBefore and pocketAfter then math.clamp(pocketBefore - pocketAfter, 0, PRICE) else 0
		self:_board(player, body2, b, k, station, t2, share)
		boarded = true
		return true
	end)
	self.paying[player] = nil
	if self.seats[b][k] == hold then
		self.seats[b][k] = nil
	end
	if not okBuy or not boarded then
		town.tell(player, words)
		return false, words
	end
	local r = self.riderOf[player]
	town.tell(player, words)
	if r then
		town.notify(player, string.format(W.boarded, secs(r.liftOff - self:time())))
	end
	return true, words
end

local function feetCFrame(b: number, k: number, t: number, offset: number): (CFrame, number, number, number, number)
	local x, y, z, yaw = Balloon.seatWorld(b, k, t)
	return CFrame.new(x, y + offset, z) * CFrame.Angles(0, yaw, 0), x, y, z, yaw
end

local function moveRider(r: Rider, t: number)
	local last = r.placedT
	if last and t >= last and t - last < BalloonService.PLACE_PERIOD - 1e-6 then
		return
	end
	r.placedT = t
	local cf, x, y, z, yaw = feetCFrame(r.balloon, r.seat, t, r.offset)
	if r.hold then
		-- (a hold places the body's pivot, as the sky lift's does: the feet plus the body's own standing height;
		-- free() takes the feet)
		r.hold.place(x, y + r.offset, z, yaw)
	else
		r.body:PivotTo(cf)
	end
end

-- In the air: the ground STREAM_AHEAD along the flight streamed in for the rider's player, one ask at a time.
local function streamAhead(town: Town, r: Rider, t: number)
	local ask = town.streamAround
	local player = r.player
	if ask == nil or player == nil or r.orphaned or r.streaming or t < r.liftOff then
		return
	end
	local last = r.streamT
	if last and t >= last and t - last < BalloonService.STREAM_PERIOD - 1e-6 then
		return
	end
	r.streamT = t
	local points = Balloon.ahead(r.balloon, t, BalloonService.STREAM_AHEAD :: any)
	r.streaming = true
	local i = 0
	local function nextOne()
		i += 1
		local p = points[i]
		if p == nil or r.orphaned then
			r.streaming = false
			return
		end
		if not pcall(ask, player, Vector3.new(p[1], p[2], p[3]), nextOne) then
			r.streaming = false
		end
	end
	nextOne()
end

function BalloonService._board(
	self: any,
	player: any,
	body: any,
	b: number,
	k: number,
	station: number,
	t: number,
	fromPocket: number?
)
	local town = self.town :: Town
	local from, to, liftOff, land = Balloon.ride(b, t)
	assert(from == station, "BalloonService: boarding a balloon landed elsewhere")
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
		balloon = b,
		seat = k,
		from = from,
		to = to,
		liftOff = liftOff,
		land = land,
		root = root,
		wasAnchored = if root then root.Anchored == true else false,
		offset = offset,
		fromPocket = fromPocket or 0,
		hold = nil,
		orphaned = false,
		placedT = t,
	}
	self.seats[b][k] = r
	table.insert(self.riders, r)
	self.riderOf[player] = r
	if root then
		root.Anchored = true
	end
	local cf = feetCFrame(b, k, t, offset)
	body:PivotTo(cf)
	body:SetAttribute("Ride", Balloon.rideTag(b, k))
	pcall(function()
		player:SetAttribute("OnRide", Balloon.RIDE_ID)
	end)
	town.grant(player, {
		device = "ride",
		kind = "balloon", -- Client/Possession/PossessionClient: first person from the socket's eye, V toggles
		ride = Balloon.RIDE_ID,
		firstPerson = true,
		balloon = b,
		cabin = b, -- (the sky lift's field: the camera's vehicle)
		seat = k,
		from = from,
		to = to,
		toName = Balloon.STATIONS[to].name,
		liftOff = liftOff, -- ride clock (ReplicatedStorage BalloonEpoch)
		land = land,
	})
end

-- Take a rider off the books (its place freed).
function BalloonService._drop(self: any, r: Rider)
	if self.seats[r.balloon][r.seat] == r then
		self.seats[r.balloon][r.seat] = nil
	end
	local i = table.find(self.riders, r)
	if i then
		table.remove(self.riders, i)
	end
	local player = r.player
	if player ~= nil and self.riderOf[player] == r then
		self.riderOf[player] = nil
	end
end

-- Stand a rider on `station`'s pad at its place's spot, its body handed back (or freed to its brain).
function BalloonService._setDown(self: any, r: Rider, station: number, words: string?)
	local town = self.town :: Town
	local x, y, z, yaw = Balloon.setDownSpot(station, r.seat)
	pcall(function()
		r.body:SetAttribute("Ride", nil)
	end)
	if r.hold then
		local free = r.hold.free
		local ok, err = pcall(function()
			free(x, y, z, yaw)
		end)
		if not ok then
			warn(`[Balloon] free failed: {err}`)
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

function BalloonService._stepOff(self: any, r: Rider, t: number): (boolean, string?)
	local town = self.town :: Town
	local W = BalloonService.WORDS
	if t >= r.liftOff - BalloonService.BOARD_CLOSE then
		town.refuse(r.player, W.tooLate)
		return false, W.tooLate
	end
	local player = r.player
	self:_setDown(r, r.from, W.steppedOff)
	if player ~= nil and town.refund then
		pcall(town.refund, player, PRICE, W.refund, r.fromPocket)
	end
	return true, W.steppedOff
end

-- The player let go of a riding body (left the game, took another body). Landed: off at once on the pad; flying:
-- held on its place, brain asleep, until touchdown.
function BalloonService._orphan(self: any, r: Rider, t: number)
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
		warn(`[Balloon] hold failed: {h}`)
	end
	if t < r.liftOff then
		self:_setDown(r, r.from, nil)
	end
end

function BalloonService.gone(self: any, player: any)
	local r = self.riderOf[player]
	if r then
		self.riderOf[player] = nil
		r.player = nil
	end
	self.paying[player] = nil
	self.lastPress[player] = nil
end

function BalloonService.step(self: any, dt: number?)
	local town = self.town :: Town
	local t = self:time()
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
			self:_orphan(r, t)
			if table.find(self.riders, r) == nil then
				continue
			end
		end
		if t >= r.land then
			self:_setDown(r, r.to, string.format(BalloonService.WORDS.arrive, Balloon.STATIONS[r.to].name))
		else
			local ok, err = pcall(function()
				moveRider(r, t)
				streamAhead(town, r, t)
			end)
			if not ok then
				warn(`[Balloon] place failed: {err}`)
			end
		end
	end
	self.boardAcc += dt or 0
	if self.boardAcc >= BalloonService.BOARD_PERIOD then
		self.boardAcc = 0
		self:_boards(t)
	end
end

-- ===== the posts: prompts and boards =====

function BalloonService._posts(self: any, parent: Instance)
	local folder: Instance? = parent:FindFirstChild(BalloonService.FOLDER)
	if folder == nil then
		local f = Instance.new("Folder")
		f.Name = BalloonService.FOLDER
		f.Parent = parent
		folder = f
	end
	self.folder = folder
	local W = BalloonService.WORDS
	for i in Balloon.STATIONS do
		local x, y, z, yaw = Balloon.attendantSpot(i)
		local part = Instance.new("Part")
		part.Name = `Post_{Balloon.STATIONS[i].id}`
		part.Size = Vector3.new(1, 5, 1)
		part.CFrame = CFrame.new(x, y + 2.5, z) * CFrame.Angles(0, yaw, 0)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part:SetAttribute("BalloonStation", i)
		part.Parent = folder
		local p = Instance.new("ProximityPrompt")
		p.Name = "BalloonPrompt"
		p.ActionText = W.action
		p.ObjectText = W.object
		p.KeyboardKeyCode = Enum.KeyCode.E
		p.HoldDuration = 0
		p.MaxActivationDistance = BalloonService.PROMPT_DISTANCE
		p.RequiresLineOfSight = false
		p.Enabled = false
		p:SetAttribute("Door", true) -- E belongs to the prompt, not to the vehicles (Client/Minigames/MinigameClient)
		p:SetAttribute("BalloonStation", i)
		p.Parent = part
		table.insert(
			self.conns,
			p.Triggered:Connect(function(player: Player)
				local ok, err = pcall(self.press, self, player, i)
				if not ok then
					warn(`[Balloon] press failed: {err}`)
				end
			end)
		)
		local gui = Instance.new("BillboardGui")
		gui.Name = "NextBalloon"
		gui.Size = UDim2.fromScale(7, 1.2)
		gui.StudsOffsetWorldSpace = Vector3.new(0, BalloonService.BOARD_HEIGHT - 2.5, 0)
		gui.MaxDistance = BalloonService.BOARD_REACH
		gui.LightInfluence = 0
		gui.AlwaysOnTop = false
		gui.Parent = part
		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = Color3.fromRGB(40, 30, 24)
		label.BackgroundTransparency = 0.25
		label.TextColor3 = Color3.fromRGB(250, 236, 200)
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.Text = ""
		label.Parent = gui
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.3, 0)
		corner.Parent = label
		table.insert(self.posts, { station = i, part = part, prompt = p, label = label })
	end
	self:_boards(self:time())
end

function BalloonService._boards(self: any, t: number)
	for _, post in self.posts :: { Post } do
		local enabled, text = self:promptState(post.station, t)
		if post.enabled ~= enabled and post.prompt then
			post.enabled = enabled
			post.prompt.Enabled = enabled
		end
		if post.prompt then
			-- (whether a stranger may board: the client hides a full balloon's prompt from all but its riders)
			local b = Balloon.landedAt(post.station, t)
			local full = b == nil or self:seatsFree(b) == 0
			if post.prompt:GetAttribute("Full") ~= full then
				post.prompt:SetAttribute("Full", full)
			end
		end
		if post.text ~= text and post.label then
			post.text = text
			post.label.Text = text
		end
	end
end

function BalloonService.counts(self: any): { [string]: number }
	local riding, held, paying = 0, 0, 0
	for _, r in self.riders :: { Rider } do
		if r.orphaned then
			held += 1
		else
			riding += 1
		end
	end
	for _ in self.paying do
		paying += 1
	end
	return { riding = riding, held = held, paying = paying }
end

function BalloonService.stop(self: any)
	for _, c in self.conns do
		c:Disconnect()
	end
	table.clear(self.conns)
	-- nobody is left in the air: everyone aboard is set down on the pad the balloon is bound for
	for i = #self.riders, 1, -1 do
		local r = self.riders[i]
		pcall(self._setDown, self, r, if self:time() < r.liftOff then r.from else r.to, nil)
	end
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
end

-- The Town from Boot/Game's objects (engine only): the sky lift's (its hold, grant, release, words), the wallet's
-- buy, tell and add, and the sky lift's busy as "elsewhere".
function BalloonService.gameTown(parts: GameParts): Town
	local sky = SkyLiftService.gameTown(parts)
	local wallet = parts.wallet
	return {
		canRide = function(player: any): (boolean, string?)
			local ok, why = sky.canRide(player)
			if not ok and why == SkyLiftService.WORDS.animal then
				return false, BalloonService.WORDS.animal
			end
			return ok, why
		end,
		bodyOf = sky.bodyOf,
		notify = sky.notify,
		refuse = sky.refuse,
		grant = sky.grant,
		release = sky.release,
		buy = function(player: any, id: string, deliver: () -> (boolean?, string?)): (boolean, string)
			return wallet.buy(player, id, deliver)
		end,
		tell = function(player: any, words: string)
			wallet.tell(player, words)
		end,
		refund = function(player: any, cents: number, why: string, fromPocket: number)
			wallet.refund(player, cents, why, fromPocket)
		end,
		pocket = function(player: any): number
			return wallet.pocket(player)
		end,
		hold = sky.hold,
		standOffset = sky.standOffset,
		giveBack = sky.giveBack,
		streamAround = sky.streamAround,
		elsewhere = function(player: any): string?
			local lift = parts.skylift
			if lift and lift:busy(player) then
				return "You are on (or waiting for) the sky lift"
			end
			return nil
		end,
	}
end

function BalloonService.start(opts: Opts): any
	local o: Opts = table.clone(opts)
	if o.town == nil then
		local parts = o.game
		assert(parts ~= nil, "BalloonService.start: opts.town or opts.game")
		o.town = BalloonService.gameTown(parts)
	end
	local svc = BalloonService.new(o)
	if o.players ~= false then
		table.insert(
			svc.conns,
			game:GetService("Players").PlayerRemoving:Connect(function(player: Player)
				svc:gone(player)
			end)
		)
	end
	if o.heartbeat ~= false then
		table.insert(
			svc.conns,
			game:GetService("RunService").Heartbeat:Connect(function(dt: number)
				local ok, err = pcall(svc.step, svc, math.min(dt, 0.1))
				if not ok then
					warn(`[Balloon] step failed: {err}`)
				end
			end)
		)
	end
	print(
		`[Balloon] running: {Balloon.BALLOONS} balloons, {#Balloon.STATIONS} stations, a loop {math.floor(
			Balloon.period() / 60 + 0.5
		)} min, epoch {svc.epoch}`
	)
	return svc
end

return BalloonService
