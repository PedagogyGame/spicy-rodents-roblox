--!strict
-- tests/isolated/tram_service.luau: cases for tests/unit/tram_service.spec.luau, run in their own Lune process
-- (tests/lib/Isolated) because they install fake engine globals (tests/lib/FakeEngine).
-- Server/Rides/TramService (owner D52) on that fake engine with a stub Town and a stub trolley (the fleet record's
-- fields: x, y, z, yaw, phase, atStop, timer, speed, visible): the posts' prompts open only while the trolley stands at
-- their stop; boarding (seated on a place of the car as the fleet has it, the Ride attribute, the grant, anchored);
-- every refusal with words (an animal, too far, no trolley here, moving, about to leave, full, another ride, already
-- riding); the rate limit; riding along (the body follows the car); getting off only at a stop (the prompt, the jump
-- key) and onto the sidewalk facing away; a player leaving or taking another body mid-route (held, set down at the
-- next stop, never between stops); a destroyed body; carries(); refusal and guardInteract; stop().
-- Interface: return function(t) (the spec shape)
local roblox = require("@lune/roblox")
local Boxes = require("@shared/Traffic/Boxes")
local Tram = require("@shared/Rides/Tram")
local TramService = require("@server/Rides/TramService")
local FakeEngine = require("@tests/lib/FakeEngine")

type World = {
	clock: number,
	svc: any,
	car: { [string]: any },
	players: { any },
	holds: { [any]: { places: number, freed: { number }? } },
	bodies: any,
	parent: any,
	busy: { [any]: boolean },
}

local GROUND = 10

local function makeBody(name: string, cf: any, parent: any): any
	local m = FakeEngine.model(name, cf, parent)
	local root = FakeEngine.part("HumanoidRootPart", cf, m)
	root.Size = roblox.Vector3.new(2, 2, 1)
	root.Anchored = false
	m.PrimaryPart = root
	FakeEngine.new("Humanoid", "Humanoid").Parent = m
	return m
end

local function player(w: World, name: string, species: string, cf: any): any
	local p = {
		Name = name,
		UserId = 7000 + #w.players + 1,
		species = species,
		gone = false,
		events = {},
		attrs = {},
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

local function stubTown(w: World): any
	local function log(p: any, e: { [string]: any })
		e.at = w.clock
		table.insert(p.events, e)
	end
	return {
		canRide = function(p: any): (boolean, string?)
			if p.species ~= "human" then
				return false, TramService.WORDS.animal
			end
			if p.body:GetAttribute("Ride") ~= nil then
				return false, "You are on another ride"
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
		hold = function(body: any): any
			local rec = { places = 0, freed = nil :: { number }? }
			w.holds[body] = rec
			return {
				place = function(x: number, y: number, z: number, yaw: number)
					rec.places += 1
					body:PivotTo(CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0))
				end,
				free = function(x: number, y: number, z: number, yaw: number)
					rec.freed = { x, y, z, yaw }
					body:PivotTo(CFrame.new(x, y + 3, z) * CFrame.Angles(0, yaw, 0))
				end,
			}
		end,
		standOffset = function(_body: any): number
			return 3
		end,
		elsewhere = function(p: any): string?
			return if w.busy[p] then "You are on (or waiting for) the sky lift" else nil
		end,
		groundAt = function(_x: number, _z: number): number
			return GROUND
		end,
	}
end

-- the trolley standing at `stop` with `left` seconds of its dwell to go
local function standAt(w: World, stop: number, left: number)
	local c = w.car
	c.x, c.phase, c.atStop, c.timer, c.speed = Tram.STOPS[stop].x, "dwell", Tram.STOPS[stop].hx, left, 0
end

-- the trolley driving at x
local function driveAt(w: World, x: number)
	local c = w.car
	c.x, c.phase, c.atStop, c.timer, c.speed = x, "drive", nil, 0, 20
end

local function world(prompts: boolean?): World
	local w: World = {
		clock = 0,
		svc = nil,
		car = {
			x = 0,
			y = GROUND + 0.1,
			z = Tram.RAIL_Z,
			yaw = math.pi / 2,
			phase = "drive",
			timer = 0,
			speed = 0,
			visible = true,
		},
		players = {},
		holds = {},
		bodies = FakeEngine.new("Folder", "Bodies"),
		parent = FakeEngine.new("Folder", "Workspace"),
		busy = {},
	}
	standAt(w, 1, 6)
	w.svc = TramService.new({
		town = stubTown(w),
		vehicle = function(): any
			return w.car
		end,
		now = function(): number
			return w.clock
		end,
		parent = w.parent,
		prompts = prompts == true,
	})
	return w
end

local function step(w: World, seconds: number)
	local d = 0.1
	for _ = 1, math.max(1, math.ceil(seconds / d - 1e-9)) do
		w.clock += d
		w.svc:step(d)
	end
end

-- by the door of stop i, on the kerb side
local function atDoor(i: number): any
	local x, z = Tram.doorSpot(i)
	return CFrame.new(x + 2, GROUND + 3, z + 4)
end

-- (presses closer than PRESS_GAP apart are dropped: the tests wait that long between a player's presses)
local function pressAfter(w: World, p: any, stop: number): (boolean, string?)
	w.clock += TramService.PRESS_GAP + 0.01
	return w.svc:press(p, stop)
end

local function seatPos(w: World, k: number): any
	local x, y, z = Tram.seatWorld(w.car.x, w.car.y, w.car.z, w.car.yaw, k)
	return roblox.Vector3.new(x, y, z)
end

return function(t)
	t.test("a post at every stop: E, Door, free; open only while the trolley stands at that stop", function()
		FakeEngine.with(function()
			local w = world(true)
			local prompts: { [number]: any } = {}
			for _, d in w.parent:GetDescendants() do
				if d.ClassName == "ProximityPrompt" then
					prompts[d:GetAttribute("TramStop")] = d
					t.eq(d:GetAttribute("Door"), true)
					t.eq(d.KeyboardKeyCode, roblox.Enum.KeyCode.E)
					t.eq(d.ActionText, "Ride the trolley")
					t.truthy(string.find(d.ObjectText, "free", 1, true) ~= nil)
				end
			end
			for i = 1, #Tram.STOPS do
				t.truthy(prompts[i] ~= nil, `stop {i} has its prompt`)
			end
			t.eq(prompts[1].Enabled, true)
			t.eq(prompts[1]:GetAttribute("Open"), true)
			t.eq(prompts[2].Enabled, false)
			t.eq(prompts[3].Enabled, false)
			driveAt(w, Tram.STOPS[1].x + 30)
			step(w, 0.3)
			t.eq(prompts[1].Enabled, false, "closed as it pulls away")
			t.eq(prompts[1]:GetAttribute("Open"), false)
			standAt(w, 2, 7)
			step(w, 0.3)
			t.eq(prompts[2].Enabled, true)
			-- a press of the prompt boards
			local p = player(w, "Ann", "human", atDoor(2))
			prompts[2].Triggered.fire(p)
			t.eq(w.svc:busy(p), "riding")
		end)
	end)

	t.test(
		"boarding: seated on a place of the car, the Ride attribute, the grant, anchored, nobody's hazard",
		function()
			FakeEngine.with(function()
				local w = world()
				local p = player(w, "Ann", "human", atDoor(1))
				local ok, words = w.svc:press(p, 1)
				t.eq(ok, true)
				t.eq(words, TramService.WORDS.boarded)
				local k = Tram.parseRide(p.body:GetAttribute("Ride"))
				t.truthy(k ~= nil)
				t.eq(p.attrs.OnRide, Tram.RIDE_ID)
				t.eq(p.body.PrimaryPart.Anchored, true)
				t.truthy(w.svc:carries(p.body))
				local g = lastOf(p, "deviceGranted").value
				t.eq(g.device, "ride")
				t.eq(g.kind, "trolley")
				t.eq(g.seat, k)
				t.eq(g.cabin, Tram.VEHICLE_ID)
				local at = p.body:GetPivot().Position
				t.truthy((at - seatPos(w, k :: number)).Magnitude < 1e-3, "on its place")
				-- the first places given are the ones by the middle door
				t.truthy(math.abs(Tram.SEATS[k :: number][3]) < 5)
				-- a second rider gets another place
				local q = player(w, "Bo", "human", atDoor(1))
				t.eq((w.svc:press(q, 1)), true)
				t.truthy(Tram.parseRide(q.body:GetAttribute("Ride")) ~= k)
				t.eq(w.svc:seatsFree(), #Tram.SEATS - 2)
			end)
		end
	)

	t.test(
		"refusals say why: an animal, too far, no trolley here, moving, leaving, full, another ride, riding",
		function()
			FakeEngine.with(function()
				local w = world()
				local W = TramService.WORDS
				local sq = player(w, "Nutkin", "squirrel", atDoor(1))
				t.eq(select(2, w.svc:press(sq, 1)), W.animal)
				local far = player(w, "Far", "human", CFrame.new(Tram.STOPS[1].x + 80, GROUND + 3, 60))
				t.eq(select(2, w.svc:press(far, 1)), W.notNear)
				-- at stop 2's door while the trolley stands at stop 1
				local two = player(w, "Two", "human", atDoor(2))
				t.eq(select(2, w.svc:press(two, 2)), W.none)
				-- moving: never
				driveAt(w, Tram.STOPS[1].x + 2)
				local mover = player(w, "Mover", "human", atDoor(1))
				t.eq(select(2, w.svc:press(mover, 1)), W.none)
				t.eq(w.svc:busy(mover), nil)
				-- the dwell nearly over
				standAt(w, 1, Tram.BOARD_CLOSE - 0.2)
				t.eq(select(2, pressAfter(w, mover, 1)), W.leaving)
				-- busy on the sky lift
				standAt(w, 1, 6)
				w.busy[mover] = true
				t.eq(select(2, pressAfter(w, mover, 1)), "You are on (or waiting for) the sky lift")
				w.busy[mover] = nil
				-- full
				local people = {}
				for i = 1, #Tram.SEATS do
					local p = player(w, `P{i}`, "human", atDoor(1))
					t.eq((w.svc:press(p, 1)), true)
					table.insert(people, p)
				end
				t.eq(select(2, pressAfter(w, mover, 1)), W.full)
				t.eq(w.svc:seatsFree(), 0)
				-- riding and pressing at another stop: words, not a ride
				driveAt(w, Tram.STOPS[2].x - 40)
				t.eq(select(2, pressAfter(w, people[1], 2)), W.riding)
				t.eq(w.svc:busy(people[1]), "riding")
				-- every refusal reached the player as a "refused" event
				t.eq(lastOf(sq, "refused").text, W.animal)
			end)
		end
	)

	t.test("the rate limit: presses closer than PRESS_GAP are dropped without a word", function()
		FakeEngine.with(function()
			local w = world()
			local p = player(w, "Ann", "squirrel", atDoor(1))
			t.eq(select(2, w.svc:press(p, 1)), TramService.WORDS.animal)
			local ok, words = w.svc:press(p, 1)
			t.eq(ok, false)
			t.eq(words, nil)
			t.eq(#p.events, 1)
		end)
	end)

	t.test("riding along: the body follows its place; off only at a stop, onto the sidewalk facing away", function()
		FakeEngine.with(function()
			local w = world()
			local p = player(w, "Ann", "human", atDoor(1))
			t.eq((w.svc:press(p, 1)), true)
			local k = Tram.parseRide(p.body:GetAttribute("Ride")) :: number
			-- the trolley pulls away and drives toward stop 2: the body goes with it
			for x = Tram.STOPS[1].x + 5, Tram.STOPS[2].x - 5, 25 do
				driveAt(w, x)
				step(w, 0.2)
				t.truthy((p.body:GetPivot().Position - seatPos(w, k)).Magnitude < 1e-3, `on its place at x {x}`)
				-- the jump key between stops: words, still aboard
				local ok, words = w.svc:leave(p)
				if words ~= nil then
					t.eq(ok, false)
					t.eq(words, TramService.WORDS.notAtStop)
				end
				t.eq(w.svc:busy(p), "riding")
				w.clock += TramService.PRESS_GAP + 0.01
			end
			-- at stop 2: the jump key lets them off on the sidewalk opposite the door, facing away from the car
			standAt(w, 2, 6)
			step(w, 0.2)
			w.clock += TramService.PRESS_GAP + 0.01
			local ok, words = w.svc:leave(p)
			t.eq(ok, true)
			t.eq(words, `Welcome to {Tram.STOPS[2].name}`)
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			t.eq(p.attrs.OnRide, nil)
			t.eq(p.body.PrimaryPart.Anchored, false)
			t.falsy(w.svc:carries(p.body))
			t.eq(lastOf(p, "deviceReleased").value, "ride_end")
			local x, z = Tram.setDownSpot(2, k)
			local at = p.body:GetPivot()
			t.near(at.Position.X, x, 1e-3)
			t.near(at.Position.Z, z, 1e-3)
			t.near(at.Position.Y, GROUND + TramService.SET_DOWN_LIFT + 3, 1e-3)
			t.truthy(at.Position.Z > w.car.z + Boxes.get("trolley").width / 2 + 2, "clear of the car, on the kerb side")
			t.truthy(at.LookVector.Z > 0.99, "facing away from the car")
			t.eq(w.svc:seatsFree(), #Tram.SEATS)
		end)
	end)

	t.test("getting off with the stop's prompt; staying aboard rides on through the next stops", function()
		FakeEngine.with(function()
			local w = world()
			local p = player(w, "Ann", "human", atDoor(1))
			t.eq((w.svc:press(p, 1)), true)
			-- through stop 2 and on to stop 3 without pressing: still aboard
			standAt(w, 2, 6)
			step(w, 7)
			driveAt(w, Tram.STOPS[3].x - 10)
			step(w, 1)
			t.eq(w.svc:busy(p), "riding")
			-- the prompt at stop 3 while it stands there: off
			standAt(w, 3, 5)
			local ok, words = pressAfter(w, p, 3)
			t.eq(ok, true)
			t.eq(words, `Welcome to {Tram.STOPS[3].name}`)
			-- with only OFF_CLOSE left it would have been too late
			local q = player(w, "Bo", "human", atDoor(3))
			t.eq((w.svc:press(q, 3)), true)
			standAt(w, 3, Tram.OFF_CLOSE - 0.1)
			t.eq(select(2, pressAfter(w, q, 3)), TramService.WORDS.riding)
			t.eq(w.svc:busy(q), "riding")
		end)
	end)

	t.test(
		"a player leaving or taking another body mid-route: held, set down at the next stop, never between",
		function()
			FakeEngine.with(function()
				local w = world()
				local p = player(w, "Ann", "human", atDoor(1))
				local q = player(w, "Bo", "human", atDoor(1))
				t.eq((w.svc:press(p, 1)), true)
				t.eq((w.svc:press(q, 1)), true)
				local kq = Tram.parseRide(q.body:GetAttribute("Ride")) :: number
				driveAt(w, Tram.STOPS[1].x + 60)
				step(w, 0.2)
				-- Ann leaves the game; Bo takes another body
				w.svc:gone(p)
				p.gone = true
				q.body2 = q.body
				q.body = makeBody("Bo2", atDoor(1), w.bodies)
				step(w, 0.5)
				t.eq(w.svc:busy(p), nil)
				t.eq(w.svc:busy(q), nil)
				t.eq(lastOf(q, "deviceReleased").value, "ride_left")
				t.eq(q.attrs.OnRide, nil)
				-- the bodies are held on their places (still nobody's hazard) while the car drives on
				local old = q.body2
				for x = Tram.STOPS[1].x + 80, Tram.STOPS[2].x - 5, 40 do
					driveAt(w, x)
					step(w, 0.3)
					t.truthy(w.holds[old] ~= nil and w.holds[old].freed == nil, "not set down between stops")
					t.truthy((old:GetPivot().Position - seatPos(w, kq)).Magnitude < 1e-3)
					t.truthy(w.svc:carries(old))
				end
				-- at the next stop both are set down on the sidewalk and the places are free
				standAt(w, 2, 6)
				step(w, 0.3)
				t.truthy(w.holds[old].freed ~= nil)
				t.truthy(w.holds[p.body].freed ~= nil)
				t.eq(old:GetAttribute("Ride"), nil)
				t.eq(w.svc:seatsFree(), #Tram.SEATS)
				t.eq(#w.svc.riders, 0)
				t.eq(w.svc:counts().held, 0)
			end)
		end
	)

	t.test("a player leaving while it stands at a stop is set down at once; a destroyed body is dropped", function()
		FakeEngine.with(function()
			local w = world()
			local p = player(w, "Ann", "human", atDoor(1))
			local q = player(w, "Bo", "human", atDoor(1))
			t.eq((w.svc:press(p, 1)), true)
			t.eq((w.svc:press(q, 1)), true)
			w.svc:gone(p)
			p.gone = true
			step(w, 0.2)
			t.truthy(w.holds[p.body].freed ~= nil)
			q.body:Destroy()
			step(w, 0.2)
			t.eq(w.svc:busy(q), nil)
			t.eq(lastOf(q, "deviceReleased").value, "ride_end")
			t.eq(w.svc:seatsFree(), #Tram.SEATS)
		end)
	end)

	t.test("refusal and guardInteract: a rider gets no new body, game or car", function()
		FakeEngine.with(function()
			local w = world()
			local p = player(w, "Ann", "human", atDoor(1))
			t.eq(w.svc:refusal(p, "pick"), nil)
			t.eq((w.svc:press(p, 1)), true)
			t.eq(w.svc:refusal(p, "pick"), TramService.WORDS.riding)
			t.eq(w.svc:refusal(p, "play"), TramService.WORDS_PLAY)
			local told = nil
			local called = false
			local guarded = w.svc:guardInteract(function(_svc: any, _p: any): (boolean, string?)
				called = true
				return true, nil
			end, function(_p: any, text: string)
				told = text
			end)
			local ok = guarded({}, p)
			t.eq(ok, true)
			t.eq(called, false)
			t.eq(told, TramService.WORDS.riding)
		end)
	end)

	t.test("stop() sets everyone aboard down at the nearest stop and takes the posts away", function()
		FakeEngine.with(function()
			local w = world(true)
			local p = player(w, "Ann", "human", atDoor(1))
			t.eq((w.svc:press(p, 1)), true)
			driveAt(w, Tram.STOPS[2].x - 20)
			w.svc:stop()
			t.eq(w.svc:busy(p), nil)
			t.eq(p.body:GetAttribute("Ride"), nil)
			local x = Tram.setDownSpot(2, 1)
			t.truthy(math.abs(p.body:GetPivot().Position.X - x) < 20)
			t.eq(#w.parent:GetChildren(), 0)
		end)
	end)
end
