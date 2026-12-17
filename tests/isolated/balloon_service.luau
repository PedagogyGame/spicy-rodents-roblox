--!strict
-- tests/isolated/balloon_service.luau: cases for tests/unit/balloon_service.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Server/Rides/BalloonService on that fake engine against Shared/Rides/Balloon's timetable, with a stub Town and a
-- stub wallet (a balance per player; buy charges, hands over through deliver and gives the money back when deliver
-- does not say true): the posts' prompts and boards; a rider's whole leg (paid, standing at the place's socket, the
-- Ride attribute naming the balloon, set down on the next pad facing out, released); every refusal with words (an
-- animal, too far, no balloon, lifting off, full, no money, already riding, busy on the sky lift); the rate limit;
-- a failed hand-over giving the money back; stepping off before lift-off (money back) and too late; a player leaving
-- landed and in the air (never dropped mid-air); a destroyed body; the second balloon; a soak over a whole loop
-- leaving nothing behind with the money adding up; refusal and guardInteract; stop().
-- Interface: return function(t) (the spec shape)
local roblox = require("@lune/roblox")
local Balloon = require("@shared/Rides/Balloon")
local EconomyRules = require("@shared/Economy/EconomyRules")
local BalloonService = require("@server/Rides/BalloonService")
local Bank = require("@shared/Economy/Bank")
local FakeEngine = require("@tests/lib/FakeEngine")
local Clock = require("@shared/Time/Clock")

local EPOCH = 1000
local PRICE = EconomyRules.PRICES.balloon_ride

type World = {
	clock: number,
	svc: any,
	players: { any },
	holds: { [any]: { places: number, freed: { number }?, placedAt: { number }? } },
	bodies: any,
	rs: any,
	parent: any,
	charged: number,
	refunded: number,
	busySky: { [any]: boolean },
}

local function makeBody(name: string, cf: any, parent: any): any
	local m = FakeEngine.model(name, cf, parent)
	local root = FakeEngine.part("HumanoidRootPart", cf, m)
	root.Size = roblox.Vector3.new(2, 2, 1)
	root.Anchored = false
	m.PrimaryPart = root
	FakeEngine.new("Humanoid", "Humanoid").Parent = m
	return m
end

local function player(w: World, name: string, species: string, cf: any, money: number?): any
	local p = {
		Name = name,
		UserId = 9000 + #w.players + 1,
		species = species,
		gone = false,
		events = {},
		attrs = {},
		money = money or 1000,
		body = makeBody(name, cf, w.bodies),
	}
	function p.SetAttribute(self: any, k: string, v: any)
		self.attrs[k] = v
	end
	function p.GetAttribute(self: any, k: string): any
		return self.attrs[k]
	end
	table.insert(w.players, p)
	return p
end

local function lastOf(p: any, kind: string): any
	for i = #p.events, 1, -1 do
		if p.events[i].kind == kind then
			return p.events[i]
		end
	end
	return nil
end

local function stubTown(w: World, overrides: { [string]: any }?): any
	local function log(p: any, e: { [string]: any })
		e.at = w.clock
		table.insert(p.events, e)
	end
	local town = {
		canRide = function(p: any): (boolean, string?)
			if p.species ~= "human" then
				return false, BalloonService.WORDS.animal
			end
			return true, nil
		end,
		bodyOf = function(p: any): any?
			return if p.gone then nil else p.body
		end,
		notify = function(p: any, text: string)
			log(p, { kind = "notice", text = text })
		end,
		refuse = function(p: any, text: string)
			log(p, { kind = "refused", text = text })
		end,
		grant = function(p: any, payload: { [string]: any })
			log(p, { kind = "deviceGranted", value = payload })
		end,
		release = function(p: any, why: string)
			log(p, { kind = "deviceReleased", value = why })
		end,
		buy = function(p: any, id: string, deliver: () -> (boolean?, string?)): (boolean, string)
			local cents = EconomyRules.PRICES[id]
			assert(cents ~= nil and EconomyRules.NAMES[id] ~= nil, "not for sale: " .. id)
			if p.money < cents then
				return false, `You need {cents}c; you have {p.money}c.`
			end
			p.money -= cents
			w.charged += cents
			local ok, res, words = pcall(deliver)
			if not ok or res ~= true then
				p.money += cents
				w.charged -= cents
				return false, if ok and type(words) == "string" then words else "Your money is back."
			end
			return true, `Paid {cents}c for {EconomyRules.NAMES[id]}.`
		end,
		tell = function(p: any, words: string)
			log(p, { kind = "tell", text = words })
		end,
		refund = function(p: any, cents: number, _why: string)
			p.money += cents
			w.refunded += cents
		end,
		hold = function(body: any): any
			local rec = { places = 0, freed = nil :: { number }?, placedAt = nil :: { number }? }
			w.holds[body] = rec
			return {
				-- (as the sky lift's hold: place takes the pivot's height, free the feet's)
				place = function(x: number, y: number, z: number, yaw: number)
					rec.places += 1
					rec.placedAt = { x, y, z, yaw, w.clock }
					body:PivotTo(CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0))
				end,
				free = function(x: number, y: number, z: number, yaw: number)
					rec.freed = { x, y, z, yaw, w.clock }
					body:PivotTo(CFrame.new(x, y + 3, z) * CFrame.Angles(0, yaw, 0))
				end,
			}
		end,
		standOffset = function(_body: any): number
			return 3
		end,
		elsewhere = function(p: any): string?
			return if w.busySky[p] then "You are on (or waiting for) the sky lift" else nil
		end,
	}
	for k, v in overrides or {} do
		(town :: any)[k] = v
	end
	return town
end

-- A world at ride time `start` (balloon 1 is landed at station 1 for the first DWELL seconds of the loop).
local function world(start: number?, opts: { prompts: boolean?, town: { [string]: any }? }?): World
	local o = opts or {}
	local w: World = {
		clock = EPOCH + (start or 10),
		svc = nil,
		players = {},
		holds = {},
		bodies = FakeEngine.new("Folder", "Bodies"),
		rs = FakeEngine.new("Folder", "ReplicatedStorage"),
		parent = FakeEngine.new("Folder", "Workspace"),
		charged = 0,
		refunded = 0,
		busySky = {},
	}
	w.rs:SetAttribute(Balloon.EPOCH_ATTRIBUTE, EPOCH)
	w.svc = BalloonService.new({
		town = stubTown(w, o.town),
		now = function(): number
			return w.clock
		end,
		rs = w.rs,
		parent = w.parent,
		prompts = o.prompts == true,
	})
	return w
end

local function step(w: World, seconds: number, dt: number?)
	local d = dt or 0.1
	for _ = 1, math.max(1, math.ceil(seconds / d - 1e-9)) do
		w.clock += d
		w.svc:step(d)
	end
end

-- standing by the attendant of station i
local function atPost(i: number): any
	local x, y, z = Balloon.attendantSpot(i)
	return CFrame.new(x + 1, y + 3, z + 1)
end

local function pivot(p: any): any
	return p.body:GetPivot().Position
end

return function(t)
	t.test("the epoch is written once and an existing one is kept", function()
		FakeEngine.with(function()
			local rs = FakeEngine.new("Folder", "ReplicatedStorage")
			t.eq(BalloonService.publishEpoch(rs, 50), 50)
			t.eq(BalloonService.publishEpoch(rs, 90), 50)
			local w = world()
			t.near(w.svc:time(), 10, 1e-9)
		end)
	end)

	t.test("a post at every station: E, Door, the price in Spicy Dollars, on only while a balloon is landed", function()
		FakeEngine.with(function()
			local w = world(10, { prompts = true })
			local prompts: { [number]: any } = {}
			for _, d in w.parent:GetDescendants() do
				if d.ClassName == "ProximityPrompt" then
					prompts[d:GetAttribute("BalloonStation")] = d
					t.eq(d:GetAttribute("Door"), true)
					t.eq(d.KeyboardKeyCode, roblox.Enum.KeyCode.E)
					t.eq(d.ActionText, "Ride the balloon (1 Spicy Dollar)")
				end
			end
			for i = 1, 7 do
				t.truthy(prompts[i] ~= nil)
			end
			-- balloon 1 is landed at station 1 (balloon 2 half a loop on, at some other station or in the air)
			t.eq(prompts[1].Enabled, true)
			local on, text = w.svc:promptState(1, 10)
			t.eq(on, true)
			t.truthy(string.find(text, "Balloon here: lifts off in 4 min 50 s", 1, true) ~= nil)
			-- station 3: nobody there now; the board counts to the sooner balloon
			local other = 3
			if Balloon.landedAt(3, 10) then
				other = 4
			end
			t.eq(prompts[other].Enabled, false)
			local on3, text3 = w.svc:promptState(other, 10)
			t.eq(on3, false)
			local _, wait = Balloon.nextBalloon(other, 10)
			t.truthy(string.find(text3, "Next balloon in", 1, true) ~= nil)
			t.truthy(wait > 0)
			-- the board over the attendant says it
			local label = nil
			for _, d in w.parent:GetDescendants() do
				if d.ClassName == "TextLabel" and d.Parent.Parent:GetAttribute("BalloonStation") == 1 then
					label = d
				end
			end
			t.truthy(label ~= nil and string.find(label.Text, "Balloon here", 1, true) ~= nil)
			-- lifting off: the prompt goes
			local leg = Balloon.legs()[1]
			w.clock = EPOCH + leg.liftOff - 2
			w.svc:step(1)
			t.eq(prompts[1].Enabled, false)
			-- a prompt's press boards (E at the post)
			w.clock = EPOCH + 20
			w.svc:step(1)
			local p = player(w, "Ann", "human", atPost(1))
			prompts[1].Triggered.fire(p)
			t.eq(w.svc:busy(p), "riding")
		end)
	end)

	t.test("a whole leg: paid, standing at the place, set down on the next pad facing out, released", function()
		FakeEngine.with(function()
			local w = world(20)
			local p = player(w, "Ann", "human", atPost(1), 500)
			local ok, words = w.svc:press(p, 1)
			t.eq(ok, true)
			t.truthy(string.find(words or "", "Paid", 1, true) ~= nil)
			t.eq(p.money, 500 - PRICE)
			t.eq(p.body:GetAttribute("Ride"), "balloon1/1")
			t.eq(p.attrs.OnRide, "balloon")
			t.eq(p.body.PrimaryPart.Anchored, true)
			local g = lastOf(p, "deviceGranted").value
			t.eq(g.device, "ride")
			t.eq(g.kind, "balloon")
			t.eq(g.balloon, 1)
			t.eq(g.seat, 1)
			t.eq(g.from, 1)
			t.eq(g.to, 2)
			t.eq(g.toName, "KITE BEACH")
			t.truthy(string.find(lastOf(p, "notice").text, "lifts off in", 1, true) ~= nil)
			-- standing at the socket (its pivot 3 over it), facing the basket's front, through the flight
			local leg = Balloon.legs()[1]
			local worst = 0
			while w.clock < EPOCH + leg.land - 3 do
				step(w, 1, 0.1)
				local x, y, z = Balloon.seatWorld(1, 1, w.clock - EPOCH)
				local at = pivot(p)
				worst = math.max(worst, math.abs(at.X - x), math.abs(at.Y - 3 - y), math.abs(at.Z - z))
			end
			t.truthy(worst < 2) -- (placed every PLACE_PERIOD: at 14 studs/s a tenth of a second is 1.4 studs)
			t.eq(w.svc:busy(p), "riding")
			step(w, 4, 0.1)
			-- set down at station 2, place 1's spot, facing out; back in the player's hands
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			t.eq(p.attrs.OnRide, nil)
			t.eq(p.body.PrimaryPart.Anchored, false)
			local x, y, z, yaw = Balloon.setDownSpot(2, 1)
			local at = p.body:GetPivot()
			t.near(at.Position.X, x, 1e-3)
			t.near(at.Position.Y, y + 3, 1e-3)
			t.near(at.Position.Z, z, 1e-3)
			-- facing out (its front, -Z, away from the pad's centre)
			local s = Balloon.STATIONS[2]
			local look = at.LookVector
			t.truthy(look.X * (x - s.x) + look.Z * (z - s.z) > 0)
			local _ = yaw
			t.eq(lastOf(p, "deviceReleased").value, "ride_end")
			t.eq(lastOf(p, "notice").text, "Welcome to KITE BEACH")
			t.eq(w.svc:seatsFree(1), Balloon.SEATS)
		end)
	end)

	t.test(
		"refusals say why: an animal, too far, no balloon, lifting off, full, no money, riding, the sky lift",
		function()
			FakeEngine.with(function()
				local W = BalloonService.WORDS
				local w = world(20)
				local sq = player(w, "Sq", "squirrel", atPost(1))
				t.eq((w.svc:press(sq, 1)), false)
				t.eq(lastOf(sq, "refused").text, W.animal)
				local far = player(w, "Far", "human", CFrame.new(Balloon.STATIONS[1].x + 60, 20, Balloon.STATIONS[1].z))
				t.eq((w.svc:press(far, 1)), false)
				t.eq(lastOf(far, "refused").text, W.notNear)
				-- no balloon at station 3 (or 4) now
				local other = if Balloon.landedAt(3, 20) then 4 else 3
				local lone = player(w, "Lone", "human", atPost(other))
				t.eq((w.svc:press(lone, other)), false)
				t.truthy(string.find(lastOf(lone, "refused").text, "No balloon here now", 1, true) ~= nil)
				-- no money: refused with the wallet's words, the place not kept
				local poor = player(w, "Poor", "human", atPost(1), 50)
				t.eq((w.svc:press(poor, 1)), false)
				t.truthy(string.find(lastOf(poor, "tell").text, "You need", 1, true) ~= nil)
				t.eq(w.svc:busy(poor), nil)
				t.eq(w.svc:seatsFree(1), Balloon.SEATS)
				t.eq(poor.money, 50)
				-- busy on the sky lift
				local sky = player(w, "Sky", "human", atPost(1))
				w.busySky[sky] = true
				t.eq((w.svc:press(sky, 1)), false)
				t.truthy(string.find(lastOf(sky, "refused").text, "sky lift", 1, true) ~= nil)
				-- full: four board, the fifth is told
				local riders = {}
				for k = 1, 4 do
					local p = player(w, `R{k}`, "human", atPost(1))
					w.clock += 1
					t.eq((w.svc:press(p, 1)), true)
					t.eq(p.body:GetAttribute("Ride"), `balloon1/{k}`)
					table.insert(riders, p)
				end
				local fifth = player(w, "Fifth", "human", atPost(1))
				t.eq((w.svc:press(fifth, 1)), false)
				t.truthy(string.find(lastOf(fifth, "refused").text, "This balloon is full", 1, true) ~= nil)
				t.eq(fifth.money, 1000)
				-- already riding: a press at another post
				w.clock += 1
				t.eq((w.svc:press(riders[1], 3)), false)
				t.eq(lastOf(riders[1], "refused").text, W.riding)
				-- lifting off
				local leg = Balloon.legs()[1]
				w.clock = EPOCH + leg.liftOff - 1
				local late = player(w, "Late", "human", atPost(1))
				t.eq((w.svc:press(late, 1)), false)
				t.truthy(string.find(lastOf(late, "refused").text, "lifting off", 1, true) ~= nil)
			end)
		end
	)

	t.test("the rate limit: a second press within PRESS_GAP is ignored, without words", function()
		FakeEngine.with(function()
			local w = world(20)
			local sq = player(w, "Sq", "squirrel", atPost(1))
			w.svc:press(sq, 1)
			local n = #sq.events
			w.clock += 0.2
			local ok, words = w.svc:press(sq, 1)
			t.eq(ok, false)
			t.eq(words, nil)
			t.eq(#sq.events, n)
			w.clock += BalloonService.PRESS_GAP
			w.svc:press(sq, 1)
			t.eq(#sq.events, n + 1)
			-- a nonsense station is ignored
			t.eq((w.svc:press(sq, 99)), false)
			t.eq((w.svc:press(sq, "1" :: any)), false)
		end)
	end)

	t.test("a hand-over that fails (the balloon went) gives the money back and keeps no place", function()
		FakeEngine.with(function()
			local w: World
			local leg = Balloon.legs()[1]
			w = world(leg.liftOff - 10, {
				town = {
					buy = function(p: any, _id: string, deliver: () -> (boolean?, string?)): (boolean, string)
						p.money -= PRICE
						w.clock = EPOCH + leg.liftOff + 1 -- (the wallet took its time)
						local ok, res = pcall(deliver)
						if not ok or res ~= true then
							p.money += PRICE
							return false, "Your money is back."
						end
						return true, "Paid"
					end,
				},
			})
			local p = player(w, "Ann", "human", atPost(1), 300)
			t.eq((w.svc:press(p, 1)), false)
			t.eq(p.money, 300)
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			t.eq(w.svc:seatsFree(1), Balloon.SEATS)
		end)
	end)

	t.test("stepping off before lift-off: back on the pad, the money back; too late near lift-off", function()
		FakeEngine.with(function()
			local w = world(20)
			local p = player(w, "Ann", "human", atPost(1), 300)
			t.eq((w.svc:press(p, 1)), true)
			step(w, 30, 0.5)
			local ok, words = w.svc:press(p, 1)
			t.eq(ok, true)
			t.eq(words, BalloonService.WORDS.steppedOff)
			t.eq(p.money, 300)
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			t.eq(p.body.PrimaryPart.Anchored, false)
			local x, _, z = Balloon.setDownSpot(1, 1)
			t.near(pivot(p).X, x, 1e-3)
			t.near(pivot(p).Z, z, 1e-3)
			t.eq(lastOf(p, "deviceReleased").value, "ride_end")
			t.eq(w.svc:seatsFree(1), Balloon.SEATS)
			-- on again, and too late to step off a moment before lift-off
			w.clock += 1
			t.eq((w.svc:press(p, 1)), true)
			local leg = Balloon.legs()[1]
			w.clock = EPOCH + leg.liftOff - 1
			t.eq((w.svc:press(p, 1)), false)
			t.eq(lastOf(p, "refused").text, BalloonService.WORDS.tooLate)
			t.eq(w.svc:busy(p), "riding")
		end)
	end)

	t.test(
		"boarding with pocket money and stepping off, again and again, never makes it count toward the queue",
		function()
			FakeEngine.with(function()
				-- the real Bank behind the Town's wallet (Credits' buy, refund and pocket over it)
				local bank = Bank.new({
					pocket = 2500,
					daySeconds = Clock.secondsPerDay(),
					now = function(): number
						return 0
					end,
				})
				local w = world(20, {
					town = {
						buy = function(p: any, id: string, deliver: () -> (boolean?, string?)): (boolean, string)
							return bank:spend(p.UserId, EconomyRules.PRICES[id], EconomyRules.NAMES[id], deliver)
						end,
						refund = function(p: any, cents: number, why: string, fromPocket: number)
							bank:refund(p.UserId, cents, why, fromPocket)
						end,
						pocket = function(p: any): number
							return bank:balance(p.UserId) - bank:counted(p.UserId)
						end,
					},
				})
				local p = player(w, "Ann", "human", atPost(1))
				bank:join(p.UserId)
				bank:add(p.UserId, 30, "work")
				for _ = 1, 30 do
					t.eq((w.svc:press(p, 1)), true)
					w.clock += BalloonService.PRESS_GAP
					t.eq((w.svc:press(p, 1)), true) -- (stepped off)
					w.clock += BalloonService.PRESS_GAP
				end
				t.eq(bank:balance(p.UserId), 2530)
				t.eq(bank:counted(p.UserId), 30, "pocket money is still pocket money")
				-- the last S$0.70 of pocket money and S$0.30 earned: stepping off gives each back as it was
				bank:spend(p.UserId, 2430, "a day out")
				t.eq(bank:counted(p.UserId), 30)
				t.eq((w.svc:press(p, 1)), true)
				t.eq(bank:counted(p.UserId), 0)
				w.clock += BalloonService.PRESS_GAP
				t.eq((w.svc:press(p, 1)), true)
				t.eq(bank:balance(p.UserId), 100)
				t.eq(bank:counted(p.UserId), 30)
			end)
		end
	)

	t.test("a player who leaves: landed, the body is let off at once; flying, it is held to the next pad", function()
		FakeEngine.with(function()
			local w = world(20)
			local a = player(w, "A", "human", atPost(1))
			local b = player(w, "B", "human", atPost(1))
			t.eq((w.svc:press(a, 1)), true)
			w.clock += 1
			t.eq((w.svc:press(b, 1)), true)
			-- A leaves while landed
			a.gone = true
			w.svc:gone(a)
			step(w, 0.2)
			t.eq(a.body:GetAttribute("Ride"), nil)
			local fa = w.holds[a.body].freed :: { number }
			t.truthy(fa ~= nil)
			t.near(fa[2], Balloon.STATIONS[1].y, 1e-6)
			t.eq(w.svc:seatsFree(1), Balloon.SEATS - 1)
			-- B leaves a minute into the flight: held on its place, freed on the next pad
			local leg = Balloon.legs()[1]
			w.clock = EPOCH + leg.liftOff + 60
			w.svc:step(0.1)
			b.gone = true
			step(w, 1)
			local rec = w.holds[b.body]
			t.truthy(rec ~= nil)
			t.eq(rec.freed, nil)
			local before = rec.places
			step(w, 10)
			t.truthy(rec.places > before)
			t.eq(b.body:GetAttribute("Ride"), "balloon1/2")
			-- the held body's pivot is its place's feet plus its standing height (3), not the feet (P2)
			local at = rec.placedAt :: { number }
			local fx, fy, fz = Balloon.seatWorld(1, 2, at[5] - EPOCH)
			t.near(at[1], fx, 1e-6)
			t.near(at[2] - 3, fy, 1e-6)
			t.near(at[3], fz, 1e-6)
			t.near(pivot(b).Y, fy + 3, 1e-6)
			while w.clock < EPOCH + leg.land + 1 do
				step(w, 5, 0.5)
			end
			local fb = rec.freed :: { number }
			t.truthy(fb ~= nil)
			-- freed on the pad (never mid-air), after touchdown
			t.near(fb[2], Balloon.STATIONS[2].y, 1e-6)
			t.truthy(fb[5] >= EPOCH + leg.land - 1e-6)
			t.eq(b.body:GetAttribute("Ride"), nil)
			t.eq(w.svc:seatsFree(1), Balloon.SEATS)
			t.eq(w.svc:counts().held, 0)
		end)
	end)

	t.test("in the air: the ground ahead along the flight streamed in for the rider, never on the pad", function()
		FakeEngine.with(function()
			local asks: { { any } } = {}
			local pending: { () -> () } = {}
			local ref: any = nil
			local w = world(20, {
				town = {
					streamAround = function(p: any, pos: any, done: () -> ())
						table.insert(asks, { p, pos, ref.clock })
						table.insert(pending, done)
					end,
				},
			})
			ref = w
			local p = player(w, "Ann", "human", atPost(1), 500)
			t.eq((w.svc:press(p, 1)), true)
			local leg = Balloon.legs()[1]
			-- on the pad before lift-off: no asks
			while w.clock < EPOCH + leg.liftOff - 0.5 do
				step(w, 1, 0.1)
			end
			t.eq(#asks, 0)
			-- in the air: one at a time (none while the last is unanswered)
			step(w, 30, 0.1)
			t.eq(#asks, 1, "one ask until it is answered")
			local first = asks[1]
			t.eq(first[1], p)
			-- answering it asks for the next point, further on
			local done = table.remove(pending, 1) :: () -> ()
			done()
			t.eq(#asks, 2)
			local x0, _, z0 = Balloon.pose(1, first[3] - EPOCH)
			local d1 = math.sqrt((first[2].X - x0) ^ 2 + (first[2].Z - z0) ^ 2)
			local d2 = math.sqrt((asks[2][2].X - x0) ^ 2 + (asks[2][2].Z - z0) ^ 2)
			t.truthy(d1 >= BalloonService.STREAM_AHEAD[1] and d1 < BalloonService.STREAM_AHEAD[1] + 20, `first {d1}`)
			t.truthy(d2 >= BalloonService.STREAM_AHEAD[2] and d2 < BalloonService.STREAM_AHEAD[2] + 20, `second {d2}`)
			-- both answered: the next round STREAM_PERIOD later
			local answer = table.remove(pending, 1) :: () -> ()
			answer()
			local n = #asks
			step(w, BalloonService.STREAM_PERIOD + 0.2, 0.1)
			t.eq(#asks, n + 1)
			-- answered at once from here on: about one round every STREAM_PERIOD to touchdown, then none
			local function drain()
				while #pending > 0 do
					local next = table.remove(pending, 1) :: () -> ()
					next()
				end
			end
			drain()
			local from = #asks
			local t0 = w.clock
			while w.clock < EPOCH + leg.land + 5 do
				step(w, 0.5, 0.1)
				drain()
			end
			local rounds = (#asks - from) / #BalloonService.STREAM_AHEAD
			local flying = EPOCH + leg.land - t0
			t.truthy(math.abs(rounds - flying / BalloonService.STREAM_PERIOD) <= 2, `{rounds} rounds in {flying} s`)
			-- (the last asks, near touchdown, are the landing pad)
			local last = asks[#asks][2]
			local s2 = Balloon.STATIONS[2]
			t.truthy(math.abs(last.X - s2.x) < 1 and math.abs(last.Z - s2.z) < 1, "the pad past touchdown")
			local after = #asks
			step(w, 20, 0.1)
			t.eq(#asks, after, "none once set down")
		end)
	end)

	t.test("a destroyed body: off the books, its place free, its player released", function()
		FakeEngine.with(function()
			local w = world(20)
			local p = player(w, "Ann", "human", atPost(1))
			t.eq((w.svc:press(p, 1)), true)
			p.body.Parent = nil
			step(w, 0.2)
			t.eq(w.svc:busy(p), nil)
			t.eq(w.svc:seatsFree(1), Balloon.SEATS)
			t.eq(lastOf(p, "deviceReleased").value, "ride_end")
			t.eq(p.attrs.OnRide, nil)
		end)
	end)

	t.test("the second balloon: the prompt boards whichever is landed, the Ride attribute names it", function()
		FakeEngine.with(function()
			-- balloon 2 is half a loop on: it is landed at station i at ride time legs[i].start - P / 2
			local P = Balloon.period()
			local i = 4
			local tt = (Balloon.legs()[i].start - P / 2) % P + 15
			t.eq(Balloon.landedAt(i, tt), 2)
			local w = world(tt)
			local p = player(w, "Ann", "human", atPost(i))
			t.eq((w.svc:press(p, i)), true)
			t.eq(p.body:GetAttribute("Ride"), "balloon2/1")
			local g = lastOf(p, "deviceGranted").value
			t.eq(g.balloon, 2)
			t.eq(g.to, i % 7 + 1)
		end)
	end)

	t.test("refusal and guardInteract while riding", function()
		FakeEngine.with(function()
			local w = world(20)
			local p = player(w, "Ann", "human", atPost(1))
			t.eq(w.svc:refusal(p, "pick"), nil)
			t.eq((w.svc:press(p, 1)), true)
			t.eq(w.svc:refusal(p, "pick"), BalloonService.WORDS.riding)
			t.eq(w.svc:refusal(p, "play"), BalloonService.WORDS_PLAY)
			local told = nil
			local wrapped = w.svc:guardInteract(function(_svc: any, _p: any): (boolean, string?)
				return false, "released"
			end, function(_p: any, text: string)
				told = text
			end)
			t.eq((wrapped(nil, p)), true)
			t.eq(told, BalloonService.WORDS.riding)
			local q = player(w, "Q", "human", atPost(1))
			t.eq((wrapped(nil, q)), false)
		end)
	end)

	t.test("a soak over a whole loop: nothing left behind, the money adds up", function()
		FakeEngine.with(function()
			local w = world(1)
			local seed = 48
			local function rnd(): number
				seed = (seed * 48271) % 2147483647
				return seed / 2147483647
			end
			local people = {}
			for k = 1, 10 do
				table.insert(people, player(w, `P{k}`, "human", atPost(1), 2000))
			end
			local P = Balloon.period()
			local boarded = 0
			local tEnd = EPOCH + P + 400
			while w.clock < tEnd do
				step(w, 1, 0.5)
				local p = people[1 + math.floor(rnd() * #people)]
				if p.gone then
					if rnd() < 0.3 then
						p.gone = false -- (back with a new body: the same one here)
						p.body.Parent = w.bodies
					end
				elseif w.svc:busy(p) == nil then
					-- walk to a station with a balloon landed, and press
					local t0 = w.clock - EPOCH
					for i = 1, 7 do
						if Balloon.landedAt(i, t0) and rnd() < 0.5 then
							p.body:PivotTo(atPost(i))
							w.clock += BalloonService.PRESS_GAP
							if w.svc:press(p, i) then
								boarded += 1
							end
							break
						end
					end
				elseif rnd() < 0.03 then
					p.gone = true
					w.svc:gone(p)
				end
			end
			-- everyone left aboard lands somewhere within one more leg
			local maxFlight = 0
			for _, leg in Balloon.legs() do
				maxFlight = math.max(maxFlight, leg.flight)
			end
			step(w, Balloon.DWELL + maxFlight + 5, 0.5)
			t.truthy(boarded > 10)
			t.eq(#w.svc.riders, 0)
			for b = 1, Balloon.BALLOONS do
				t.eq(w.svc:seatsFree(b), Balloon.SEATS)
			end
			t.eq(next(w.svc.paying), nil)
			t.eq(next(w.svc.riderOf), nil)
			local money = 0
			for _, p in people do
				money += p.money
				t.eq(p.body:GetAttribute("Ride"), nil)
			end
			-- every press that boarded was charged once; every step-off was paid back (none here)
			t.eq(money + w.charged - w.refunded, 2000 * #people)
			t.eq(w.charged, boarded * PRICE)
		end)
	end)

	t.test("stop() sets everyone aboard down", function()
		FakeEngine.with(function()
			local w = world(20, { prompts = true })
			local p = player(w, "Ann", "human", atPost(1))
			t.eq((w.svc:press(p, 1)), true)
			w.svc:stop()
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			t.eq(#w.parent:GetChildren(), 0)
		end)
	end)
end
