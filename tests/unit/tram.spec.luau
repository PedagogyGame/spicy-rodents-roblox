--!strict
-- Shared/Rides/Tram (owner D52: the trolley people ride): the stops are the timetable's stations and the stop pads; the
-- seats sit in the passenger room Traffic/VehiclePuppet draws (each seated body clear of every drawn part but its own
-- bench, the eye in the open window band so a rider sees out); the boarding and getting-off rules on the fleet's record;
-- the set-down spots on the sidewalk; the Ride tags; and the fleet's trolley standing TROLLEY_DWELL at each stop (real
-- seconds: the service ticks on the server's clock) with `atStop` naming it, none at the turn-backs.
local roblox = require("@lune/roblox")
local AICarMotor = require("@shared/Traffic/AICarMotor")
local Balloon = require("@shared/Rides/Balloon")
local Boxes = require("@shared/Traffic/Boxes")
local Fleet = require("@shared/Traffic/Fleet")
local PartBuilder = require("@shared/Avatar/PartBuilder")
local Tram = require("@shared/Rides/Tram")
local Units = require("@shared/Config/Units")
local VehiclePuppet = require("@shared/Traffic/VehiclePuppet")
local TrafficService = require("@server/Traffic/TrafficService")

local st = Units.st

local lib = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
}

local function halfExtents(part: any): (number, number, number)
	local cf, s = part.CFrame, part.Size
	local x, y, z = cf.XVector, cf.YVector, cf.ZVector
	return (math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z) / 2,
		(math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z) / 2,
		(math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z) / 2
end

return function(t)
	local roads = require("../../generated/Roads") :: any
	local lanes = require("../../generated/Lanes") :: any
	local box = Boxes.get("trolley")
	local H = box.height / 2

	t.test("the stops are the timetable's stations (not its turn-backs) and the three stop pads", function()
		t.eq(#Tram.STOPS, 3)
		local stations = {}
		for _, hx in AICarMotor.TROLLEY_SCHEDULE do
			if not AICarMotor.TROLLEY_TERMINI[hx] then
				stations[hx] = true
			end
		end
		local pads = {}
		for _, r in roads do
			if string.find(r.id, "trolley_stop", 1, true) then
				pads[math.floor(Units.u((r.start + r["end"]) / 2) + 0.5)] = r -- (generated/Roads is in studs)
			end
		end
		for i, s in Tram.STOPS do
			t.truthy(stations[s.hx], `stop {i} ({s.hx}) is a station of the timetable`)
			t.near(s.x, st(s.hx), 1e-9)
			local pad = pads[s.hx]
			t.truthy(pad ~= nil, `stop {i} has its pad`)
			t.truthy(#s.name > 3)
			t.eq(Tram.stopIndex(s.hx), i)
			t.eq(Tram.stopAtX(s.x + 0.2), i)
		end
		t.eq(Tram.stopIndex(283), nil)
		t.eq(Tram.stopIndex(657), nil)
		t.eq(Tram.VEHICLE_ID, Fleet.byClass("trolley")[1].id)
	end)

	t.test("8 to 12 places, each seated body in the room and clear of every drawn part but its bench", function()
		t.truthy(#Tram.SEATS >= 8 and #Tram.SEATS <= 12, `{#Tram.SEATS} places`)
		local model = PartBuilder.instantiate(VehiclePuppet.spec("trolley"), lib) :: any
		local root = model.PrimaryPart
		local parts = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d ~= root and d.Transparency < 1 then
				local p = root.CFrame:PointToObjectSpace(d.CFrame.Position)
				local hx, hy, hz = halfExtents(d)
				table.insert(parts, { name = d.Name, x = p.X, y = p.Y, z = p.Z, hx = hx, hy = hy, hz = hz })
			end
		end
		for k = 1, #Tram.SEATS do
			local x, y, z, yaw = Tram.seatLocal(k)
			-- inside the box, the feet over the floor
			t.truthy(math.abs(x) < box.width / 2 - 1 and math.abs(z) < box.length / 2 - 1, `place {k} is inside`)
			t.truthy(y - Tram.SIT_ROOT > Tram.INTERIOR.floor - H + 1, `place {k} sits over the floor`)
			-- the seated body: its root (2 wide across its facing, 1 deep), and its head and shoulders over it
			local face = math.abs(math.sin(yaw)) > 0.5 -- facing along X: its width is along Z
			local bx, bz = if face then 0.5 else 1, if face then 1 else 0.5
			local by0, by1 = y - 1 + 0.05, y + 2.4
			for _, p in parts do
				local overlaps = math.abs(p.x - x) < p.hx + bx
					and math.abs(p.z - z) < p.hz + bz
					and p.y + p.hy > by0
					and p.y - p.hy < by1
				t.falsy(overlaps, `place {k}'s body is clear of {p.name}`)
			end
			-- facing the aisle
			local look = -math.sin(yaw)
			t.truthy(look * x < 0, `place {k} faces the aisle`)
			-- the eye in the open window band: a rider sees out over the sill and under the header
			local _, ey = Tram.eyeLocal(k)
			local above = ey + H
			t.truthy(above > Tram.INTERIOR.belt + 0.5, `place {k}'s eye is over the sill ({above})`)
			t.truthy(above < box.height - 1.5 - Tram.INTERIOR.headerDrop - 0.3, `place {k}'s eye is under the header`)
		end
		-- places apart: two seated bodies never overlap
		for a = 1, #Tram.SEATS do
			for b = a + 1, #Tram.SEATS do
				local ax, _, az = Tram.seatLocal(a)
				local bx, _, bz = Tram.seatLocal(b)
				t.truthy(math.abs(ax - bx) > 2 or math.abs(az - bz) >= 2.2, `places {a} and {b} are apart`)
			end
		end
		-- no glass in the sides (open windows), a floor, a ceiling, the benches and poles are drawn
		local names = {}
		for _, p in parts do
			names[p.name] = true
		end
		t.falsy(names.SideGlass)
		for _, name in { "Floor", "Ceiling", "BenchL1", "BenchR2", "BackL1", "Stanchion1", "HeaderL", "HeaderR" } do
			t.truthy(names[name], `the room has {name}`)
		end
	end)

	t.test("seatWorld agrees with the model frame the clients draw (Units.robloxYaw) and the box's centre", function()
		local vx, vy, vz, yaw = 1000, 12, Tram.RAIL_Z, math.pi / 2
		local cf = roblox.CFrame.new(vx, Tram.rootCentre(vy), vz) * roblox.CFrame.Angles(0, Units.robloxYaw(yaw), 0)
		for k = 1, #Tram.SEATS do
			local lx, ly, lz, ly2 = Tram.seatLocal(k)
			local want = cf * roblox.CFrame.new(lx, ly, lz) * roblox.CFrame.Angles(0, ly2, 0)
			local x, y, z, ry = Tram.seatWorld(vx, vy, vz, yaw, k)
			t.near(x, want.Position.X, 1e-3) -- (the engine's CFrame is single precision)
			t.near(y, want.Position.Y, 1e-3)
			t.near(z, want.Position.Z, 1e-3)
			local got = roblox.CFrame.Angles(0, ry, 0).LookVector
			t.near(got.X, want.LookVector.X, 1e-6)
			t.near(got.Z, want.LookVector.Z, 1e-6)
		end
		-- the kerb side (local +X: the middle door) faces world +Z, toward the stop pads
		local x0, _, z0 = Tram.toWorld(vx, vy, vz, yaw, 0, 0, 0)
		local _, _, z1 = Tram.toWorld(vx, vy, vz, yaw, 1, 0, 0)
		t.near(x0, vx, 1e-9)
		t.truthy(z1 > z0, "the doors face the pads")
	end)

	t.test("the post is between the car and the kerb; the set-down spots are on the sidewalk, apart", function()
		local blvd, walk
		for _, r in roads do
			if r.id == "rd_019_commercial_blvd" then
				blvd = r
			elseif r.id == "rd_021_commercial_sidewalk_z17.4" then
				walk = r
			end
		end
		t.truthy(blvd ~= nil and walk ~= nil)
		local kerb = blvd.coord + blvd.width / 2 -- (generated/Roads is in studs)
		local side = Tram.RAIL_Z + box.width / 2
		for i = 1, #Tram.STOPS do
			local px, pz = Tram.doorSpot(i)
			t.near(px, Tram.STOPS[i].x, 1e-9)
			t.truthy(pz > side + 1 and pz < kerb, `stop {i}'s post stands between the car and the kerb`)
			-- every place reaches the post's prompt
			for k = 1, #Tram.SEATS do
				local x, _, z = Tram.seatWorld(Tram.STOPS[i].x, 0, Tram.RAIL_Z, math.pi / 2, k)
				local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2)
				t.truthy(d < 16, `place {k} reaches the prompt at stop {i} ({d})`)
			end
			local seen = {}
			for k = 1, #Tram.SEATS do
				local x, z, yaw = Tram.setDownSpot(i, k)
				t.truthy(math.abs(z - walk.coord) < walk.width / 2 - 0.5, `spot {k} is on the sidewalk`)
				t.truthy(math.abs(x - Tram.STOPS[i].x) < 12, `spot {k} is by the door`)
				t.near(roblox.CFrame.Angles(0, yaw, 0).LookVector.Z, 1, 1e-9)
				for _, o in seen do
					t.truthy(math.sqrt((o[1] - x) ^ 2 + (o[2] - z) ^ 2) >= 2.5, "spots apart")
				end
				table.insert(seen, { x, z })
			end
		end
	end)

	t.test("on and off only while it stands at a stop: never moving, never at a turn-back, never too late", function()
		local function car(phase: string, atStop: number?, timer: number, speed: number): any
			return { phase = phase, atStop = atStop, timer = timer, speed = speed, visible = true }
		end
		t.eq((Tram.boardable(car("dwell", 465, 5, 0))), 2)
		t.eq((Tram.boardable(car("dwell", 465, Tram.BOARD_CLOSE - 0.01, 0))), nil)
		t.eq(Tram.alightable(car("dwell", 465, Tram.BOARD_CLOSE - 0.01, 0)), 2)
		t.eq(Tram.alightable(car("dwell", 465, Tram.OFF_CLOSE - 0.01, 0)), nil)
		t.eq((Tram.boardable(car("drive", 465, 5, 0))), nil)
		t.eq(Tram.alightable(car("drive", nil, 0, 20)), nil)
		t.eq(Tram.alightable(car("dwell", nil, 2, 0)), nil, "a turn-back is not a stop")
		t.eq(Tram.alightable(car("dwell", 465, 5, 3)), nil, "moving")
		t.eq(Tram.alightable(nil), nil)
	end)

	t.test("the Ride tag: tram/<k>, and no other ride's", function()
		for k = 1, #Tram.SEATS do
			t.eq(Tram.parseRide(Tram.rideTag(k)), k)
			t.falsy(Balloon.isBalloonRide(Tram.rideTag(k)))
			t.eq(string.match(Tram.rideTag(k), "^(%d+)/(%d+)$"), nil, "not a sky lift cabin's")
		end
		t.eq(Tram.parseRide("tram/0"), nil)
		t.eq(Tram.parseRide(`tram/{#Tram.SEATS + 1}`), nil)
		t.eq(Tram.parseRide("balloon1/2"), nil)
		t.eq(Tram.parseRide(nil), nil)
		t.eq(Tram.nextStop(Tram.STOPS[1].x + 10, 1), 2)
		t.eq(Tram.nextStop(Tram.STOPS[2].x - 10, -1), 1)
		t.eq(Tram.nextStop(Tram.STOPS[3].x + 10, 1), 3)
	end)

	t.test(
		"the fleet's trolley stands TROLLEY_DWELL at each stop, naming it; a short turn at the turn-backs",
		function()
			local entry = Fleet.byClass("trolley")[1]
			local svc = TrafficService.new({ lanes = lanes, roads = roads, entries = { entry } })
			local v = svc.byId[entry.id]
			local runs: { { stop: number?, secs: number, x: number } } = {}
			local cur: { stop: number?, secs: number, x: number }? = nil
			local dt = 1 / 30
			for _ = 1, 30 * 260 do
				svc:step(dt)
				if v.phase == "dwell" then
					if cur == nil then
						cur = { stop = Tram.stopIndex(v.atStop), secs = 0, x = v.x }
					end
					local c = cur :: any
					c.secs += dt
					t.truthy(Tram.alightable(v) == c.stop or v.timer <= Tram.OFF_CLOSE + dt, "alightable at its stop")
				elseif cur then
					table.insert(runs, cur)
					cur = nil
				end
			end
			local stops, turns = 0, 0
			for _, r in runs do
				if r.stop then
					stops += 1
					t.near(r.x, Tram.STOPS[r.stop].x, 0.05)
					t.near(r.secs, AICarMotor.TROLLEY_DWELL, 0.1)
				else
					turns += 1
					t.near(r.secs, AICarMotor.TROLLEY_TURN, 0.1)
				end
			end
			t.truthy(stops >= 6, `{stops} stops made`)
			t.truthy(turns >= 2, `{turns} turn-backs`)
			t.truthy(AICarMotor.TROLLEY_DWELL >= 6 and AICarMotor.TROLLEY_DWELL <= 12, "a few real seconds")
		end
	)
end
