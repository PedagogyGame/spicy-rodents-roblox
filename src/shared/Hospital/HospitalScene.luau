--!strict
-- ReplicatedStorage.Shared.Hospital.HospitalScene
-- The hospital end of the bite-to-hospital sequence, as pure rules (owner D46: "improve ambulence and hospital
-- scenes": the ambulance bay arrival, the stretcher wheeled in, reception and triage, the treatment with staff round
-- the bed, the cure, the discharge; and staff who do believable rounds). Server/Infection/InfectionService applies it
-- to the town; Infection/HospitalLayout says where everything is (its places, lanes and posts are what the bake keeps
-- clear, so every way here follows them and nobody stands in the furniture).
--
-- THE WHEEL-IN. A patient brought by the computer's ambulance, once their bed is free, is wheeled in on the
-- stretcher by the crew member who rode in with them, in three legs (owner D55: with opts.unload, a first stop behind
-- the ambulance in its bay, the doors open and the crew on the radio, before the first leg; opts.triage, the stop at
-- the triage desk, instead of TRIAGE_SECS):
--   door    from behind the ambulance in its bay, on foot round the buildings to the spot in front of the doors
--           and in through them (the server finds the outdoor part: World/FootPath)
--   triage  along the lanes to the triage desk's intake spot, where it stops TRIAGE_SECS (the nurses look them over)
--   bed     along the lanes to the bed: the stretcher draws up over the cot along its length, they are moved across
--           and the treatment starts (Hospital/HospitalService.settle)
-- The crew member walks HEAD studs behind the stretcher, pushing it, and walks back to the bay when it is done.
--   newWheel(legs, now) -> Wheel; step(wheel, now, arrived) -> "pause" | "leg" | "bed" | nil
-- `arrived`: the patient has reached the end of the leg being walked. "leg": start legs[wheel.at]; "pause": stand
-- where they are until the pause is over; "bed": the wheel-in is over (wheel.phase "done").
--
-- THE ROUNDS. The hospital's staff walk the posts of Infection/HospitalLayout as work stops (Server/Actors/Brains/
-- Staff): at the reception desk they stand a while at each end facing the check-in spot; on a ward round they stop at
-- the foot of each bed in turn, facing it (HOLD_BED), and look down the ward a moment at the aisle (HOLD_AISLE). A
-- member of staff on a round starts at one of its stops, a different one for each person on the same round
-- (staffStops' `slot`), so two are not stood in each other.
--
-- THE NURSE at the bedside stands NURSE_IN studs in from the bed's foot, on the lane from the foot onto the cot (the
-- bake keeps it clear), facing the patient: off the aisle, so a member of staff stopping at that bed's foot on a round
-- does not stand in them (nurseSpot).
--
-- Interface: HEAD; TRIAGE_SECS; HOLD_BED; HOLD_AISLE; HOLD_DESK; WHEEL_SPEED (studs/s); NURSE_IN; newWheel; step;
--   nurseSpot(bed) -> { x, z };
--   wheelLegs(layout, bed, toDoor, opts? { unload?, triage? }) -> { Leg } (with unload > 0, a "bay" leg first: the
--   spot where they start, walked at once, then the stop); trimEnd(points, dist) -> points (the way `dist` behind along it);
--   behind(px, pz, tx, tz, dist) -> (x, z) (the point `dist` behind a patient facing (tx, tz));
--   staffStops(layout, post, slot) -> { Stop }; holdStops(stops) -> n
-- Pure; studs. No side effects on require.

local HospitalLayout = require("../Infection/HospitalLayout")

export type Leg = { where: string, points: { { number } }, pause: number }
export type Wheel = { legs: { Leg }, at: number, phase: string, untilT: number, since: number }
export type Stop = { x: number, z: number, hold: number, act: string?, yaw: number? }

local HospitalScene = {}

HospitalScene.HEAD = 4.5 -- studs from the patient on the stretcher back to the crew member pushing it
HospitalScene.TRIAGE_SECS = 3.5 -- the stop at the triage desk
HospitalScene.WHEEL_SPEED = 5.5 -- studs/s: a stretcher pushed at a brisk walk
HospitalScene.HOLD_BED = 5 -- s at the foot of each bed on a round
HospitalScene.HOLD_AISLE = 1.5 -- s looking down the ward from the aisle
HospitalScene.HOLD_DESK = 6 -- s at each end of the reception desk
-- studs from a bed's foot in toward the cot where the nurse stands: the cot's end is 3 in (HospitalLayout's FOOT), so a
-- body (1 stud round) stands just clear of it and a little more than a body's width from the aisle's stop at the foot
HospitalScene.NURSE_IN = 1.9

local NEAR = 0.2 -- studs: a round's point this near a bed's foot is that bed's

function HospitalScene.newWheel(legs: { Leg }, now: number): Wheel
	return { legs = legs, at = 1, phase = if #legs > 0 then "moving" else "done", untilT = math.huge, since = now }
end

local function nextLeg(w: Wheel): string
	w.at += 1
	if w.at > #w.legs then
		w.phase = "done"
		return "bed"
	end
	w.phase = "moving"
	return "leg"
end

-- step: one look at the wheel-in (see the header).
function HospitalScene.step(w: Wheel, now: number, arrived: boolean): string?
	if w.phase == "moving" and arrived then
		local pause = w.legs[w.at].pause
		if pause > 0 then
			w.phase, w.untilT = "paused", now + pause
			return "pause"
		end
		return nextLeg(w)
	elseif w.phase == "paused" and now >= w.untilT then
		w.untilT = math.huge
		return nextLeg(w)
	end
	return nil
end

local function append(out: { { number } }, points: { { number } })
	for _, p in points do
		local last = out[#out]
		if last == nil or math.abs(last[1] - p[1]) + math.abs(last[2] - p[2]) > 0.05 then
			table.insert(out, { p[1], p[2] })
		end
	end
end

-- wheelLegs(layout, bed, toDoor): the three legs (see the header). `toDoor` is the way on foot from behind the
-- ambulance to the spot in front of the doors (its points, that spot last), or nil: then the first leg is only the
-- step in through the doors from in front of them.
function HospitalScene.wheelLegs(
	layout: HospitalLayout.Layout,
	bed: HospitalLayout.Bed,
	toDoor: { { number } }?,
	opts: { unload: number?, triage: number? }?
): { Leg }
	local door: { { number } } = {}
	append(door, toDoor or {})
	append(door, { layout.outside, layout.entrance })
	local e, k = layout.entrance, layout.intake
	local triage: { { number } } = {}
	append(triage, HospitalLayout.walk(layout, e[1], e[2], k[1], k[2]))
	local toBed: { { number } } = {}
	append(toBed, HospitalLayout.walk(layout, k[1], k[2], bed.x, bed.z))
	local legs: { Leg } = {
		{ where = "door", points = door, pause = 0 },
		{ where = "triage", points = triage, pause = (opts and opts.triage) or HospitalScene.TRIAGE_SECS },
		{ where = "bed", points = toBed, pause = 0 },
	}
	local unload = opts and opts.unload
	if unload and unload > 0 and #door > 0 then
		table.insert(legs, 1, { where = "bay", points = { { door[1][1], door[1][2] } }, pause = unload })
	end
	return legs
end

-- trimEnd(points, dist): the polyline with its last `dist` studs taken off (the way of someone following `dist`
-- behind along it: they stop where the leader's stretcher ends, never short of a corner). A polyline shorter than
-- `dist` keeps its first point only.
function HospitalScene.trimEnd(points: { { number } }, dist: number): { { number } }
	local out: { { number } } = {}
	for _, p in points do
		table.insert(out, { p[1], p[2] })
	end
	local left = dist
	while #out > 1 and left > 0 do
		local q, p = out[#out], out[#out - 1]
		local len = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
		if len > left then
			local f = (len - left) / len
			out[#out] = { p[1] + (q[1] - p[1]) * f, p[2] + (q[2] - p[2]) * f }
			return out
		end
		left -= len
		table.remove(out)
	end
	return out
end

-- nurseSpot(bed): where the nurse stands during the treatment (see the header).
function HospitalScene.nurseSpot(bed: HospitalLayout.Bed): { number }
	local fx, fz = bed.foot[1], bed.foot[2]
	local dx, dz = bed.x - fx, bed.z - fz
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-6 then
		return { fx, fz }
	end
	local k = math.min(HospitalScene.NURSE_IN, len) / len
	return { fx + dx * k, fz + dz * k }
end

-- behind(px, pz, tx, tz, dist): the point `dist` studs behind someone at (px, pz) who faces (tx, tz).
function HospitalScene.behind(px: number, pz: number, tx: number, tz: number, dist: number): (number, number)
	local dx, dz = tx - px, tz - pz
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-6 then
		return px, pz - dist
	end
	return px - dx / len * dist, pz - dz / len * dist
end

local function yawTo(x0: number, z0: number, x1: number, z1: number): number
	local yaw = math.atan2(x1 - x0, z1 - z0)
	return if yaw == 0 then 1e-6 else yaw -- (a heading of exactly 0 means "keep facing" to the motor)
end

-- staffStops(layout, post, slot): the post of Infection/HospitalLayout as a loop of work stops (see the header),
-- starting at its `slot`-th stop with a hold (0-based; it wraps), so people sharing a round start apart.
function HospitalScene.staffStops(layout: HospitalLayout.Layout, post: HospitalLayout.Post, slot: number): { Stop }
	local stops: { Stop } = {}
	local visited: { [number]: boolean } = {}
	local desk = post.room == "reception"
	local r = layout.reception
	for i, p in post.points do
		local stop: Stop = { x = p[1], z = p[2], hold = 0 }
		if desk then
			stop.hold, stop.yaw = HospitalScene.HOLD_DESK, yawTo(p[1], p[2], r[1], r[2])
		else
			local bed: HospitalLayout.Bed? = nil
			for _, b in layout.beds do
				if math.abs(b.foot[1] - p[1]) + math.abs(b.foot[2] - p[2]) < NEAR then
					bed = b
				end
			end
			if bed and not visited[bed.index] then
				visited[bed.index] = true
				stop.hold, stop.yaw = HospitalScene.HOLD_BED, yawTo(p[1], p[2], bed.x, bed.z)
			elseif bed == nil and i == 1 then
				-- the aisle where the round meets the ward's main aisle: a look down the ward, toward its door
				local door = layout.beds[1] and layout.beds[1].door
				for _, b in layout.beds do
					if b.ward == post.room then
						door = b.door
					end
				end
				stop.hold = HospitalScene.HOLD_AISLE
				stop.yaw = if door then yawTo(p[1], p[2], door[1], door[2]) else nil
			end
		end
		table.insert(stops, stop)
	end
	-- start at the slot-th stop that holds
	local holds: { number } = {}
	for i, s in stops do
		if s.hold > 0 then
			table.insert(holds, i)
		end
	end
	if #holds == 0 then
		return stops
	end
	local first = holds[slot % #holds + 1]
	local out: { Stop } = {}
	for k = 0, #stops - 1 do
		table.insert(out, stops[(first - 1 + k) % #stops + 1])
	end
	return out
end

-- holdStops(stops): how many of a round's stops hold (the most people it starts apart).
function HospitalScene.holdStops(stops: { Stop }): number
	local n = 0
	for _, s in stops do
		if s.hold > 0 then
			n += 1
		end
	end
	return n
end

return HospitalScene
