--!strict
-- ReplicatedStorage.Shared.Rides.Tram
-- The rideable trolley's one source of truth (owner D52: "have that little tram that's around town be something you can
-- actually get into and maybe perhaps sit down on"). Pure: no Instances, no engine calls, no side effects on require.
-- The trolley itself stays the AI fleet's vehicle (Server/Traffic/TrafficService, class "trolley", Traffic/Fleet id
-- VEHICLE_ID): its timetable, its dwell at the stops (Traffic/AICarMotor TROLLEY_DWELL) and its pose stream are the
-- fleet's. This module says where its seats are, which stops people get on and off at, and the rules for both;
-- Server/Rides/TramService holds the riders, Client/Rides/TramView draws them on this client's trolley.
--
-- THE CONTRACT
--   * Studs, seconds. Two frames:
--       the vehicle's pose as the fleet has it: x, z (studs), y = its base (the ground under it plus AICarMotor's lift),
--       yaw in the HTML convention (it faces (sin yaw, cos yaw); the trolley's body never turns: yaw = pi/2, +X);
--       the model frame (Traffic/VehiclePuppet's trolley): origin the centre of the logical box (Traffic/Boxes),
--       +Y up, the nose at -Z, the kerb side (the doors) at +X; the world takes it with
--       CFrame.Angles(0, Units.robloxYaw(yaw), 0). So with the trolley's yaw the model's +X faces world +Z: the stop
--       pads' side of the boulevard.
--   * INTERIOR: the heights above the box bottom (the ground) and the half widths the puppet draws the passenger room
--     with: a floor, a bench of SEATS_PER_BENCH places along each wall in front of and behind the middle door, poles
--     down the aisle, open windows (no glass in the sides) and a ceiling. SEATS (12) are the benches' places in the
--     model frame: { x, y (the bench top), z, yaw } with yaw the seated body's (CFrame.Angles(0, yaw, 0): facing the
--     aisle).
--   * A seated rider's root stands SIT_ROOT over its seat top (AnimationDriver.SIT_SEAT: the sit clip's root over
--     what it sits on), its eye EYE_UP over the root and EYE_IN toward the aisle.
--   * STOPS: the three stop pads (data/authored/town/lots east_trolley_stop_*: x 310, 465, 616 HTML, the trolley's
--     timetable stations); the turn-backs (283, 657) are not stops. A rider gets on only while the trolley stands at a
--     stop with more than BOARD_CLOSE of its dwell left, and gets off only while it stands at a stop (OFF_CLOSE left):
--     never between stops, never at a turn-back, never while it moves (boardable / alightable on the fleet record).
--   * The stop's post (doorSpot): on the kerb side of the middle door, between the car and the kerb (nothing drives
--     there: the rails are the boulevard's kerb lane), where the prompt hangs. A rider getting off is stood on the
--     commercial sidewalk opposite the door (setDownSpot: one spot per seat, two rows, apart), facing away from the
--     car.
-- Interface (pure): VEHICLE_ID, KIND, RIDE_ID, RAIL_Z, STOPS, INTERIOR, SEATS, SIT_ROOT, EYE_UP, EYE_IN, BOARD_CLOSE,
--   OFF_CLOSE; stopIndex(hx) -> index?; stopAtX(x) -> index? (studs); rideTag(k) -> "tram/<k>"; parseRide(value) -> k?;
--   isTramRide(value) -> boolean; rootCentre(y) -> y (the box centre over the base); seatLocal(k) -> x, y, z, yaw (the
--   seated root in the model frame); eyeLocal(k) -> x, y, z, yaw; toWorld(vx, vy, vz, htmlYaw, lx, ly, lz) -> x, y, z
--   (a model-frame point on the vehicle at that pose); worldYaw(htmlYaw, localYaw) -> Roblox yaw; seatWorld(vx, vy,
--   vz, htmlYaw, k) -> x, y, z, yaw (the seated root); doorSpot(stop) -> x, z; setDownSpot(stop, k) -> x, z, yaw;
--   standing(v) -> (stop?, secondsLeft); boardable(v) -> (stop?, secondsLeft); alightable(v) -> stop?; nextStop(x, dir) -> index? (the stop a car at x
--   moving dir comes to next)

local Units = require("../Config/Units")
local Boxes = require("../Traffic/Boxes")
local Fleet = require("../Traffic/Fleet")

local st = Units.st

local Tram = {}

Tram.KIND = "trolley"
Tram.VEHICLE_ID = (Fleet.byClass("trolley")[1] or error("Tram: no trolley in Traffic/Fleet")).id
Tram.RIDE_ID = "tram" -- the Ride attribute's prefix, the player's OnRide attribute and the DeviceGranted kind's key
Tram.RAIL_Z = st(8.65) -- the track's centreline (roads rd_025_trolley_track)
Tram.BOARD_CLOSE = 1.0 -- seconds of the dwell left when getting on closes
Tram.OFF_CLOSE = 0.3 -- ... and getting off
Tram.SIT_ROOT = 1.35 -- a seated R15 root over its seat top (Client/Animation/AnimationDriver.SIT_SEAT)
Tram.EYE_UP = 1.6 -- the eye over the seated root
Tram.EYE_IN = 0.35 -- ... and toward the aisle (in front of the face)

local BOX = Boxes.get("trolley")
local HW, H = BOX.width / 2, BOX.height / 2

export type Stop = { hx: number, x: number, name: string }
Tram.STOPS = table.freeze({
	table.freeze({ hx = 310, x = st(310), name = "Main Crossing" }),
	table.freeze({ hx = 465, x = st(465), name = "Filling Station" }),
	table.freeze({ hx = 616, x = st(616), name = "Quay Gate" }),
}) :: { Stop }

-- The passenger room (heights above the ground, half widths from the centreline, stations along the car).
Tram.INTERIOR = table.freeze({
	inset = 0.3, -- the flanks stand this far inside the box (Traffic/VehiclePuppet's trolley: bw = hw - inset)
	wall = 0.3, -- the side walls' thickness (their inner faces at bw - wall)
	floor = 1.7, -- the floor's top
	seat = 3.5, -- the benches' top (1.8 over the floor)
	benchDepth = 1.6,
	back = 1.9, -- the bench backs' height over the seat
	belt = 4.4, -- the window sills
	headerDrop = 0.55, -- the cream header under the roof line, above the open windows
	door = table.freeze({ -1.8, 1.8 }), -- the middle door's opening on the kerb side (+X)
	benches = table.freeze({ table.freeze({ -11.0, -2.4 }), table.freeze({ 2.4, 11.0 }) }), -- z0..z1 each side
	perBench = 3,
	poles = table.freeze({ table.freeze({ -0.9, -6.7 }), table.freeze({ 0.9, 0 }), table.freeze({ -0.9, 6.7 }) }),
})
local I = Tram.INTERIOR

-- the benches' places: along the -X wall then the +X wall, front (nose) to back; each faces the aisle
local function seats(): { { number } }
	local out = {}
	local bw = HW - I.inset
	local cx = bw - I.wall - I.benchDepth / 2
	for _, side in { -1, 1 } do
		for _, b in I.benches do
			local step = (b[2] - b[1]) / I.perBench
			for i = 1, I.perBench do
				local z = b[1] + step * (i - 0.5)
				-- a body on the +X bench faces -X (CFrame.Angles(0, pi/2, 0)'s look), on the -X bench +X
				table.insert(out, table.freeze({ side * cx, I.seat, z, side * math.pi / 2 }))
			end
		end
	end
	return out
end
Tram.SEATS = table.freeze(seats()) :: { { number } }

function Tram.stopIndex(hx: number?): number?
	if hx == nil then
		return nil
	end
	for i, s in Tram.STOPS do
		if math.abs(s.hx - hx) < 1e-6 then
			return i
		end
	end
	return nil
end

function Tram.stopAtX(x: number): number?
	for i, s in Tram.STOPS do
		if math.abs(s.x - x) < 0.5 then
			return i
		end
	end
	return nil
end

function Tram.rideTag(k: number): string
	return `{Tram.RIDE_ID}/{k}`
end

function Tram.parseRide(value: any): number?
	if type(value) ~= "string" then
		return nil
	end
	local digits: string? = string.match(value, "^" .. Tram.RIDE_ID .. "/(%d+)$")
	local k = if digits then tonumber(digits) else nil
	if k == nil or k < 1 or k > #Tram.SEATS or k % 1 ~= 0 then
		return nil
	end
	return k
end

function Tram.isTramRide(value: any): boolean
	return Tram.parseRide(value) ~= nil
end

-- the box centre over the vehicle's base y (AICarMotor's y: the ground plus a hair)
function Tram.rootCentre(y: number): number
	return y + H
end

-- the seated root of place k in the model frame
function Tram.seatLocal(k: number): (number, number, number, number)
	local s = Tram.SEATS[k]
	return s[1], s[2] - H + Tram.SIT_ROOT, s[3], s[4]
end

-- the rider's eye at place k in the model frame (facing the aisle)
function Tram.eyeLocal(k: number): (number, number, number, number)
	local x, y, z, yaw = Tram.seatLocal(k)
	local inward = if x > 0 then -1 else 1
	return x + inward * Tram.EYE_IN, y + Tram.EYE_UP, z, yaw
end

-- a model-frame point on a vehicle at the fleet's pose (vx, vy = base, vz, HTML yaw), level (the drawn car pitches
-- and rolls with the road by a degree or two; the client puts riders on the car as drawn)
function Tram.toWorld(
	vx: number,
	vy: number,
	vz: number,
	htmlYaw: number,
	lx: number,
	ly: number,
	lz: number
): (number, number, number)
	local r = Units.robloxYaw(htmlYaw)
	local c, s = math.cos(r), math.sin(r)
	return vx + lx * c + lz * s, Tram.rootCentre(vy) + ly, vz - lx * s + lz * c
end

function Tram.worldYaw(htmlYaw: number, localYaw: number): number
	return Units.robloxYaw(htmlYaw) + localYaw
end

function Tram.seatWorld(
	vx: number,
	vy: number,
	vz: number,
	htmlYaw: number,
	k: number
): (number, number, number, number)
	local lx, ly, lz, yaw = Tram.seatLocal(k)
	local x, y, z = Tram.toWorld(vx, vy, vz, htmlYaw, lx, ly, lz)
	return x, y, z, Tram.worldYaw(htmlYaw, yaw)
end

-- the stop's post: abreast of the middle door, between the car's kerb side and the kerb
function Tram.doorSpot(stop: number): (number, number)
	return Tram.STOPS[stop].x, Tram.RAIL_Z + HW + 4
end

-- where rider k is stood on getting off at `stop`: the commercial sidewalk (roads rd_021, z 17.4 HTML) opposite the
-- door, six to a row, two rows; facing away from the car (+Z: CFrame.Angles(0, pi, 0)'s look)
Tram.SET_DOWN_ROWS = table.freeze({ st(16.6), st(18.2) })
Tram.SET_DOWN_GAP = 3
function Tram.setDownSpot(stop: number, k: number): (number, number, number)
	local n = #Tram.SEATS // 2
	local i = (k - 1) % n
	local row = if k > n then 2 else 1
	local x = Tram.STOPS[stop].x + (i - (n - 1) / 2) * Tram.SET_DOWN_GAP
	return x, Tram.SET_DOWN_ROWS[row], math.pi
end

-- The fleet's trolley record (AICarMotor.Vehicle: phase, atStop, timer, speed, visible) at a stop with the doors open:
-- the stop's index and the seconds of the dwell left; nil, 0 otherwise.
function Tram.standing(v: any): (number?, number)
	if v == nil or v.visible == false or v.phase ~= "dwell" or (v.speed or 0) > 1e-3 then
		return nil, 0
	end
	local stop = Tram.stopIndex(v.atStop)
	if stop == nil then
		return nil, 0
	end
	return stop, math.max(0, v.timer or 0)
end

-- getting on: at a stop with more than BOARD_CLOSE of the dwell left
function Tram.boardable(v: any): (number?, number)
	local stop, left = Tram.standing(v)
	if stop == nil or left <= Tram.BOARD_CLOSE then
		return nil, left
	end
	return stop, left
end

-- getting off: at a stop with more than OFF_CLOSE of the dwell left
function Tram.alightable(v: any): number?
	local stop, left = Tram.standing(v)
	if stop == nil or left <= Tram.OFF_CLOSE then
		return nil
	end
	return stop
end

-- the stop a trolley at x (studs) moving `dir` (+1: toward larger x) comes to next; at a turn-back it turns round
-- (the timetable runs 283 -> 657 and back), so past the last stop the next is the last one again
function Tram.nextStop(x: number, dir: number): number?
	local n = #Tram.STOPS
	if dir >= 0 then
		for i = 1, n do
			if Tram.STOPS[i].x > x + 0.5 then
				return i
			end
		end
		return n
	end
	for i = n, 1, -1 do
		if Tram.STOPS[i].x < x - 0.5 then
			return i
		end
	end
	return 1
end

return Tram
