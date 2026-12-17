--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.SewerAmbience
-- What the storm drains feel like from inside, on this client only (BRIEF_ADDENDUM D8; the pipes are
-- Shared/World/SewerLayout, run on the enclosed-run contract Shared/Routes/Enclosure; lane S3 of the sewer plan).
-- While the body this player holds is a squirrel (or the Spicy Rodent) inside a drain, and for C.linger seconds
-- after it comes out:
--   * the look: a cooler, darker grade (ColorCorrectionEffect "SewerGrade") and a short depth of field
--     (DepthOfFieldEffect "SewerFocus"), both parented to the CURRENT CAMERA and eased in and out. Nothing here
--     writes a Lighting property (the D7 preset, World/Sky and NightVision own those): local means only.
--   * the light: that space's lamps and grate beams in the bake (Workspace.Sewers) switched on, shadows on the two
--     nearest lamps only; every light is put back exactly as the bake left it on the way out. The water's textures
--     scroll along the flow.
--   * the sound: SoundService.AmbientReverb = SewerPipe (restored exactly on the way out) and the named cues below.
--   * the words: a place name at the top of the screen ("UNDERGROUND · STORM DRAIN 1 CROSSROADS"), and what
--     the keys do here, as the motor really does it (every grate is a hatch mouth, Enclosure rule 1: E only, from a
--     body standing on it, any facing; walking over it never goes down): "E: down the drain" on a grate, "Stand on the
--     grate and press E to go down the drain" near one; none of those for C.promptHold after coming up (the body is
--     running away from the grate); "W: climb out" in the top of a shaft;
--     in drain 1, the crossing's A / D as it comes up and which arm was taken; at each of drain 4's chambers the
--     same, an arm told by where it leads (a grate, the next chamber, a dead end); "Dead end: S turns back" at a
--     dead end's wall; the controller's refusals reworded for a drain (filter: "No room to jump down here"). No compass words: the game's map has east at -x
--     (Shared/Map/MapModel), so a grate is told by its name (what stands beside it).
-- Sound cues (SewerAmbience.CUES, cue -> asset id, each a licensed library sound: docs/AUDIO_BUDGET.md, Sewers;
-- nothing uploaded), each played at its own VOLUME (the per-stride ones quiet); every firing is also counted. The
-- echo is the place's (SoundService.AmbientReverb SewerPipe while inside), so the sounds themselves are dry.
--   sewer.grateIn / grateOut   going down / coming up out of a mouth
--   sewer.rung                 every C.rungStep studs climbed or descended in a shaft
--   sewer.footEcho             every C.echoStride studs run along a passage (the echo of the footfall)
--   sewer.drip                 at random, every C.drip[1] to C.drip[2] seconds, at a cue point near the body
--   sewer.trickle (loop)       the water channel, in a brick drain (P1, P3, P4's drains), very quiet (D50)
--   sewer.riverHum (loop)      the river overhead, in a dry culvert (P2, P4's trunk), very quiet (D50)
--   sewer.streetMurmur (loop)  within C.murmurRadius of a mouth, from below
--   sewer.hiss                 the small alligator (v5.4's idle predator for the sewer: a sound and a line, nothing
--                              to see): still for C.hissAfter seconds underground; the toast is HISS_LINE
--   sewer.carOverhead          a town car (a traffic ghost: Render/VehicleView's workspace.TrafficGhosts, the poses
--                              this client already draws) coming over the pipe the body is in, within C.overheadNear
--   sewer.trolleyOverhead      the same for the trolley (it crosses drain 3 on the boulevard); each fires as a vehicle
--                              comes within C.overheadReach of the pipe's line (not while one stands there), at most
--                              once in C.overheadGap[cue] seconds a pipe (overhead())
-- Lamps: only the space's lamps within C.lampRadius of the body are on (at most C.maxLit, the nearest), moving with
-- it as it runs; shadows on the C.shadowLamps nearest. A 370-stud culvert never has all its 34 lights on.
-- Who goes down: squirrels and the Spicy Rodent (a person, the fox or a deer never sees the prompt and is never
-- "inside"). Computer squirrels are not this client's business.
-- Interface (pure): C; CUES; VOLUME; HISS_LINE; PROMPT; placeName(pipe) -> string; canGoDown(species?, variant?) -> boolean;
--   shaftAt(layout, x, y, z) -> Mouth?; prompt(layout, view) -> string?;
--   crossing(layout, view) -> string?; armAt(layout, x, z) -> Mouth?; wayOf(layout, chamber, route) -> string;
--   portAt(chamber, x, z) -> Port?; deadEnd(layout, view) -> boolean; litLamps(points, at, radius, max) -> { index };
--   grade(level) -> { brightness, contrast,
--   saturation, tint }; focus(level) -> { far, distance, radius }; reword(text, underground) -> string;
--   cuePoints(layout) -> { CuePoint }; loopFor(layout, space, x?, z?) -> cue?; overheadCue(kind) -> cue;
--   newOverhead() -> OverheadState; overhead(layout, space?, at?, vehicles, state, now) -> { Overhead }
-- Engine: start(ctx) -> Handle; ctx = { current: () -> Model?, state: (() -> { species: string? })?,
--   toast: ((text, seconds?) -> ())?, layout: Layout?, root: Instance? (default Workspace.Sewers),
--   gui: Instance? (default the PlayerGui), seed: number?, vehicles: (() -> { Vehicle })? (default: the traffic
--   ghosts in workspace.TrafficGhosts, each its root's place and VehicleKind; read every C.overheadEvery inside) }
--   Handle = { step(dt), space() -> string?, prompt() -> string?, place() -> string?, level() -> number,
--   filter(text) -> text, counts() -> { [cue]: number }, loops() -> { [cue]: boolean }, stop() }
--   start binds step to RunService.RenderStepped; the joiner calls it from Client/Main (with PossessionClient's
--   current and state, and the menu's toast) and passes every toast through handle.filter.
-- No side effects on require.

local Import = require("../Import")
local SewerLayout = Import.shared("World/SewerLayout") :: typeof(require("../../shared/World/SewerLayout"))
local Enclosure = Import.shared("Routes/Enclosure") :: typeof(require("../../shared/Routes/Enclosure"))
local Ladder = Import.shared("Roles/Ladder") :: typeof(require("../../shared/Roles/Ladder"))
local Rng = Import.shared("Util/Rng") :: typeof(require("../../shared/Util/Rng"))
local Squirrel = require("../Controllers/Squirrel")

-- (the shared module comes through Import, so its exported types are taken from what its functions return)
type Layout = typeof(SewerLayout.new((nil :: any) :: any))
type Mouth = typeof(((nil :: any) :: Layout).mouths[1])
type Pipe = typeof(((nil :: any) :: Layout).pipes[1])

local SewerAmbience = {}

SewerAmbience.C = {
	linger = 0.3, -- s: the inside look and sound hold this long after the body leaves a drain's volume
	promptHold = 1.0, -- s: no "down the drain" words for this long after the body leaves a drain's volume
	crossingHint = 40, -- studs (level) from drain 1's crossing, running toward it: the side arms are named (A or D
	-- picks one anywhere along an arm: the forks' window is the arm's length, SewerLayout)
	armFlash = 2.0, -- s: which arm the body took at the crossing stays on screen this long
	deadEndHint = 8, -- studs (level) from a dead end's wall, running at it: "Dead end: S turns back"
	lampRadius = 40, -- studs from the body: the space's lamps on within it, off beyond (moving with the body)
	maxLit = 8, -- at most this many of the space's lights on at once (the nearest)
	ease = 6, -- per second: how fast the look comes in and goes
	near = 2.5, -- studs (level) off a grate's opening within which the way in is explained
	climbWindow = 6, -- studs under the street: the top of a shaft, where "W: climb out" shows
	descending = -1.0, -- studs/s: going down a shaft faster than this is not climbing out
	rungStep = 1.0, -- studs of shaft per rung
	echoStride = 2.75, -- studs run per footfall echo (half v5.4's 5.5-stud bound)
	drip = { 2, 6 }, -- s between drips, at random
	murmurRadius = 8, -- studs (level) from a mouth within which the street is heard
	shadowLamps = 2, -- the nearest this many lamps cast shadows
	lampEvery = 0.25, -- s between re-sorting the lamps by distance
	rescanEvery = 2.0, -- s between looking for the space's lights again (streaming brings them in late)
	still = 0.2, -- studs/s: slower than this is standing still (for the alligator)
	hissAfter = Ladder.params.afkSecs - Ladder.params.afkWarnSecs, -- s still underground before the hiss (D34's
	-- warning, v5.4's idle predator)
	cueSpacing = 12, -- studs between cue points along a passage
	overheadReach = 5, -- studs (level) from a pipe's line within which a vehicle is over it (half a car and the pipe)
	overheadNear = 30, -- studs (level) from the body within which a vehicle over its pipe is heard
	overheadAbove = 3, -- studs: a vehicle counts only this far over the pipe's walkway (a parked ghost is far below)
	overheadGap = { ["sewer.carOverhead"] = 5, ["sewer.trolleyOverhead"] = 15 } :: { [string]: number }, -- s a pipe
	overheadEvery = 0.1, -- s between looks at the traffic, inside
	maxLog = 64, -- the last cue firings kept for a developer (and the specs)
}

-- (ProSoundEffects, Roblox's licensed library; picked by name and length, to be heard in the game)
SewerAmbience.CUES = {
	["sewer.grateIn"] = "rbxassetid://9125426401", -- Cast Iron Fireplace Grate: drop on its side and shift
	["sewer.grateOut"] = "rbxassetid://9125426396", -- the same, shorter
	["sewer.rung"] = "rbxassetid://9116801858", -- Metal Rungs 1: a ladder climb's resonant hit (played quiet)
	["sewer.footEcho"] = "rbxassetid://9119455498", -- Spider Footsteps 4: soft fast surface taps (a small patter)
	["sewer.drip"] = "rbxassetid://9126176614", -- Water Drip: distant single drop, sharp, reverberant
	["sewer.trickle"] = "rbxassetid://9118187543", -- River Water 1: the California Aqueduct, inside a tunnel (27 s)
	["sewer.riverHum"] = "rbxassetid://9119643864", -- Storm Drain Presence 1: a 3' pipe, slowed, wind-like (36 s)
	["sewer.streetMurmur"] = "rbxassetid://9112758242", -- City Ambience 1: traffic, a car over a metal plate (27 s)
	["sewer.hiss"] = "rbxassetid://9119302862", -- Snake Hiss 1: airy hisses (the small alligator, never seen)
	["sewer.carOverhead"] = "rbxassetid://9116750726", -- Metal Plate Impact, Manhole Hit
	["sewer.trolleyOverhead"] = "rbxassetid://9114257912", -- Electric Trolley 2: a pass by
} :: { [string]: string }

-- how loud each cue plays (0..1): a cue every stride or every stud is kept down; the loops sit under the rest, the
-- running water lowest of all (BRIEF_ADDENDUM D50, the owner: "sewer water much quieter": the trickle and the river's
-- hum cut to under a quarter of their first 0.35 and 0.5, about -12.5 dB; the drips stay as they were, every 2 to 6 s)
SewerAmbience.VOLUME = {
	["sewer.grateIn"] = 0.6,
	["sewer.grateOut"] = 0.5,
	["sewer.rung"] = 0.2,
	["sewer.footEcho"] = 0.25,
	["sewer.drip"] = 0.5,
	["sewer.trickle"] = 0.08,
	["sewer.riverHum"] = 0.12,
	["sewer.streetMurmur"] = 0.25,
	["sewer.hiss"] = 0.7,
	["sewer.carOverhead"] = 0.6,
	["sewer.trolleyOverhead"] = 0.5,
} :: { [string]: number }

SewerAmbience.HISS_LINE = "A low hiss and a ripple in the sewer water…"

local PROMPT = {
	down = "E: down the drain",
	step = "Stand on the %s and press E to go down the drain",
	climb = "W: climb out",
	crossingAhead = "The crossing ahead: A or D picks a side arm (W: straight on)",
	crossingPicked = "Side arm picked: out at the %s (the same key again: straight on)",
	armSide = "Side arm: out at the %s",
	armStraight = "Straight on: out at the %s",
	-- drain 4's chambers: an arm told by where it leads (SewerAmbience.wayOf)
	chamberAhead = "%s ahead: A or D picks a side arm (W: straight on)",
	chamberPicked = "Side arm picked: %s (the same key again: straight on)",
	armSideWay = "Side arm: %s",
	armStraightWay = "Straight on: %s",
	deadEnd = "Dead end: S turns back",
}
SewerAmbience.PROMPT = PROMPT

-- the controller's refusals (Controllers/Squirrel hint reasons) as they read in a drain
local REWORD: { [string]: string } = {
	noRoom = "No room to jump down here: run on to a grate (W at the top climbs out)",
	noTransfer = "Nothing to grab down here: run on to a grate (W at the top climbs out)",
	nothingNear = "Nothing to grab down here: run on to a grate (W at the top climbs out)",
}

-- The place name at the top of the screen for a pipe ("UNDERGROUND · STORM DRAIN 1 CROSSROADS").
function SewerAmbience.placeName(pipe: Pipe): string
	return `UNDERGROUND · {pipe.sign}`
end

-- Who can go down a drain (the survey's default: squirrels and the Spicy Rodent only).
function SewerAmbience.canGoDown(species: string?, variant: string?): boolean
	return species == "squirrel" or species == "rodent" or variant == "spicy"
end

-- The mouth whose shaft holds (x, y, z) (below the street's skin, above the passage's floor), or nil.
function SewerAmbience.shaftAt(layout: Layout, x: number, y: number, z: number): Mouth?
	local skin = SewerLayout.C.streetSkin
	for _, m in layout.mouths do
		local s = m.shaft
		local half = s.inside / 2
		if math.abs(x - s.cx) <= half and math.abs(z - s.cz) <= half and y < s.top - skin and y >= s.bottom - 1 then
			return m
		end
	end
	return nil
end

export type View = {
	x: number,
	y: number, -- the feet
	z: number,
	vy: number, -- studs/s, up
	canGo: boolean, -- a squirrel or the rodent
	space: string?, -- SewerLayout.contains at the feet
	mx: number?, -- the way the body is moving (level, any length; 0 or nil: still)
	mz: number?,
	since: number?, -- s since the body was last in a drain's volume (nil: long ago)
	picked: number?, -- the route A or D picked (the motor's selection on an enclosed run; the body's ExitPicked)
}

-- the chamber of `space` nearest (x, z) (drain 1's crossing; one of drain 4's), or nil
local function chamberOf(layout: Layout, space: string, x: number, z: number): any
	local best, bestD = nil, math.huge
	for _, ch in layout.chambers do
		if ch.space == space then
			local d = (ch.crossing.x - x) ^ 2 + (ch.crossing.z - z) ^ 2
			if d < bestD then
				best, bestD = ch, d
			end
		end
	end
	return best
end

type Chamber = typeof(((nil :: any) :: Layout).chambers[1])
type Port = typeof(((nil :: any) :: Chamber).ports[1])

-- Where a run out of a network chamber leads, in words: "out at the <grate>", "on to <the next chamber>" or "to a
-- dead end".
function SewerAmbience.wayOf(layout: Layout, ch: Chamber, route: number): string
	for _, m in layout.mouths do
		if m.route == route then
			return `out at the {m.name}`
		end
	end
	for _, other in layout.chambers do
		if other.id ~= ch.id and other.space == ch.space then
			for _, port in other.ports do
				if port.route == route then
					return `on to {other.name}`
				end
			end
		end
	end
	return "to a dead end"
end

-- The arm of a chamber the point (x, z) lies along: the port whose way out is nearest the point's bearing from the
-- chamber's centre (nil at the centre).
function SewerAmbience.portAt(ch: Chamber, x: number, z: number): Port?
	local dx, dz = x - ch.x, z - ch.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 1e-6 then
		return nil
	end
	local best: Port? = nil
	local bestCos = -2
	for _, port in ch.ports do
		local cos = (dx * port.outward.x + dz * port.outward.z) / d
		if cos > bestCos then
			best, bestCos = port, cos
		end
	end
	return best
end

-- Running at a dead end's bricked-up wall (within C.deadEndHint, level, on its passage): S turns back.
function SewerAmbience.deadEnd(layout: Layout, view: View): boolean
	local mx, mz = view.mx or 0, view.mz or 0
	for _, p in layout.pipes do
		if p.space ~= view.space then
			continue
		end
		for _, pass in p.passages do
			if pass.to ~= "end" then
				continue
			end
			local a, b = pass.points[#pass.points - 1], pass.points[#pass.points]
			local len = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
			local ux, uz = (b.x - a.x) / len, (b.z - a.z) / len
			local rx, rz = b.x - view.x, b.z - view.z
			local ahead = rx * ux + rz * uz
			local across = math.abs(rx * uz - rz * ux)
			if
				ahead >= 0
				and ahead <= SewerAmbience.C.deadEndHint
				and across <= 3.5
				and math.abs(view.y - b.y) < 3
				and mx * ux + mz * uz >= 0
			then
				return true
			end
		end
	end
	return false
end

-- The arm of drain 1 the point (x, z) lies along, by its street mouth (the mouth whose bearing from the crossing is
-- nearest the point's), or nil away from a crossing's pipe.
function SewerAmbience.armAt(layout: Layout, x: number, z: number): Mouth?
	for _, ch in layout.chambers do
		if ch.network then
			continue -- (drain 4's arms are told by their ports: portAt)
		end
		local cx, cz = ch.crossing.x, ch.crossing.z
		local dx, dz = x - cx, z - cz
		local d = math.sqrt(dx * dx + dz * dz)
		if d < 1e-6 then
			return nil
		end
		local best: Mouth? = nil
		local bestCos = -2
		for _, m in layout.mouths do
			if m.space == ch.space then
				local mx, mz = m.x - cx, m.z - cz
				local ml = math.sqrt(mx * mx + mz * mz)
				local cos = (dx * mx + dz * mz) / (d * ml)
				if cos > bestCos then
					best, bestCos = m, cos
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end

-- In drain 1, running toward the crossing (within C.crossingHint): the words for its side arms (nil elsewhere). A or
-- D picks one anywhere along the arm and the motor keeps the pick until the crossing, so the words say which arm is
-- picked (view.picked) or that one can be.
function SewerAmbience.crossing(layout: Layout, view: View): string?
	if view.space == nil then
		return nil
	end
	local ch = chamberOf(layout, view.space :: string, view.x, view.z)
	if ch == nil or SewerAmbience.shaftAt(layout, view.x, view.y, view.z) ~= nil then
		return nil -- not a drain with a crossing, or still in a shaft (climbing, not running at the crossing)
	end
	local dx, dz = ch.crossing.x - view.x, ch.crossing.z - view.z
	local d = math.sqrt(dx * dx + dz * dz)
	local mx, mz = view.mx or 0, view.mz or 0
	local ml = math.sqrt(mx * mx + mz * mz)
	if ml < 1e-6 or d < 0.5 or d > SewerAmbience.C.crossingHint then
		return nil
	end
	if (mx * dx + mz * dz) / (ml * d) < 0.7 then
		return nil -- not running at it
	end
	if ch.network then
		if view.picked ~= nil then
			return string.format(PROMPT.chamberPicked, SewerAmbience.wayOf(layout, ch, view.picked :: number))
		end
		local name = string.upper(string.sub(ch.name, 1, 1)) .. string.sub(ch.name, 2)
		return string.format(PROMPT.chamberAhead, name)
	end
	if view.picked ~= nil then
		for _, m in layout.mouths do
			if m.route == view.picked and m.space == ch.space then
				return string.format(PROMPT.crossingPicked, m.name)
			end
		end
	end
	return PROMPT.crossingAhead
end

-- The lights to have on: the indices of `points` (the lights' places) within `radius` of `at`, the nearest `max`.
function SewerAmbience.litLamps(points: { Vector3 }, at: Vector3, radius: number, max: number): { number }
	local near: { { i: number, d: number } } = {}
	for i, p in points do
		local d = (p - at).Magnitude
		if d <= radius then
			table.insert(near, { i = i, d = d })
		end
	end
	table.sort(near, function(a, b)
		if a.d ~= b.d then
			return a.d < b.d
		end
		return a.i < b.i
	end)
	local out = {}
	for k = 1, math.min(max, #near) do
		out[k] = near[k].i
	end
	return out
end

-- What the keys do here (nil: nothing to say). On a grate: E goes down, exactly where the motor takes it in (a hatch
-- mouth with the opening as its area, Enclosure rule 1: a body on the opening or within C.hatchMargin of its edge, and
-- within C.rise of its height, any facing); near one, how to get in (stand on it, press E). Nothing of that for C.promptHold after
-- coming up. In the top C.climbWindow studs of a shaft and not dropping: W climbs out; in drain 1
-- running at the crossing: its A / D.
function SewerAmbience.prompt(layout: Layout, view: View): string?
	if not view.canGo then
		return nil
	end
	local EC = Enclosure.C
	if view.space then
		local m = SewerAmbience.shaftAt(layout, view.x, view.y, view.z)
		if m and view.y >= m.shaft.top - SewerAmbience.C.climbWindow and view.vy >= SewerAmbience.C.descending then
			return PROMPT.climb
		end
		local words = SewerAmbience.crossing(layout, view)
		if words == nil and SewerAmbience.deadEnd(layout, view) then
			return PROMPT.deadEnd
		end
		return words
	end
	if view.since ~= nil and view.since < SewerAmbience.C.promptHold then
		return nil -- just come up: running away from the grate, nothing to say about going back down
	end
	local m: Mouth? = nil
	local off = SewerAmbience.C.near
	for _, mouth in layout.mouths do
		local o = mouth.opening
		local dx = math.max(o.x0 - view.x, 0, view.x - o.x1)
		local dz = math.max(o.z0 - view.z, 0, view.z - o.z1)
		local d = math.sqrt(dx * dx + dz * dz)
		if d <= off then
			m, off = mouth, d
		end
	end
	if m == nil or math.abs(view.y - m.y) > EC.rise + 0.5 then
		return nil
	end
	if off > EC.hatchMargin or math.abs(view.y - m.y) > EC.rise then
		return string.format(PROMPT.step, m.kind)
	end
	return PROMPT.down
end

-- The colour grade at `level` (0 outside, 1 inside): darker, cooler, a little flatter, never black. The darkening is
-- the tint (a multiply: a lamp-lit wall keeps its shape); Brightness is added to every pixel, and at -0.1 it crushed a
-- lamp-lit pipe to black between the lamps (docs/renders/sewers/S3_look_brick_run_first_grade_too_dark.png), so it
-- stays a hair (S3_look_brick_run, _culvert, _chamber: the owner's modules before and after, approximated off-engine).
function SewerAmbience.grade(
	level: number
): { brightness: number, contrast: number, saturation: number, tint: { number } }
	local l = math.clamp(level, 0, 1)
	return {
		brightness = -0.02 * l,
		contrast = 0.06 * l,
		saturation = -0.2 * l,
		tint = { 255 - 50 * l, 255 - 38 * l, 255 - 36 * l },
	}
end

-- The depth of field at `level`: what is past a few pipe lengths softens, so the tunnel reads close.
function SewerAmbience.focus(level: number): { far: number, distance: number, radius: number }
	local l = math.clamp(level, 0, 1)
	return { far = 0.35 * l, distance = 6, radius = 18 }
end

local reasonText: { [string]: string }? = nil
-- The controller's toast for a hint, as it reads in a drain (`underground`), else unchanged.
function SewerAmbience.reword(text: string, underground: boolean): string
	if not underground then
		return text
	end
	local map = reasonText
	if map == nil then
		local built: { [string]: string } = {}
		for reason, said in REWORD do
			local generic = Squirrel.feedback({}, { { kind = "hint", reason = reason } }, true)
			if generic then
				built[generic] = said
			end
		end
		reasonText = built
		map = built
	end
	return (map :: { [string]: string })[text] or text
end

export type CuePoint = { cue: string, space: string, pipe: string, x: number, y: number, z: number }

local function sectionLoop(layout: Layout, kind: string): string
	local section = layout.data.sections[kind]
	return if section and section.water ~= nil then "sewer.trickle" else "sewer.riverHum"
end

-- The water loop of a space: trickle where its section has a channel, the river's hum in a dry culvert. Drain 4 has
-- both: at (x, z) the loop of the passage nearest it.
function SewerAmbience.loopFor(layout: Layout, space: string, x: number?, z: number?): string?
	for _, p in layout.pipes do
		if p.space == space then
			local kind = p.section
			if x ~= nil and z ~= nil then
				local best = math.huge
				for _, pass in p.passages do
					local pts = pass.points
					for i = 1, #pts - 1 do
						local a, b = pts[i], pts[i + 1]
						local abx, abz = b.x - a.x, b.z - a.z
						local ll = abx * abx + abz * abz
						local f = if ll > 0 then math.clamp(((x - a.x) * abx + (z - a.z) * abz) / ll, 0, 1) else 0
						local d = (a.x + abx * f - x) ^ 2 + (a.z + abz * f - z) ^ 2
						if d < best then
							best, kind = d, pass.section
						end
					end
				end
			end
			return sectionLoop(layout, kind)
		end
	end
	return nil
end

-- The named cue points: drips and the water loop every C.cueSpacing studs along each passage (on its axis at the
-- walkway's height), the street's murmur at the top of every shaft. Where a sound plays once ids exist.
function SewerAmbience.cuePoints(layout: Layout): { CuePoint }
	local out: { CuePoint } = {}
	for _, p in layout.pipes do
		for _, pass in p.passages do
			local loop = sectionLoop(layout, pass.section)
			local pts = pass.points
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				local len = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2)
				local n = math.max(1, math.floor(len / SewerAmbience.C.cueSpacing))
				for k = 0, n - 1 do
					local f = (k + 0.5) / n
					local x, y, z = a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f
					table.insert(out, { cue = "sewer.drip", space = p.space, pipe = p.id, x = x, y = y + 3, z = z })
					table.insert(out, { cue = loop, space = p.space, pipe = p.id, x = x, y = y, z = z })
				end
			end
		end
	end
	for _, m in layout.mouths do
		table.insert(
			out,
			{ cue = "sewer.streetMurmur", space = m.space, pipe = m.pipe, x = m.shaft.cx, y = m.y, z = m.shaft.cz }
		)
	end
	return out
end

-- A vehicle as this client draws it: its id (the ghost's name), its kind (Traffic/Fleet: "trolley", "sedan", ...)
-- and its root's place.
export type Vehicle = { id: string, kind: string, x: number, y: number, z: number }
-- What overhead() keeps between looks: whether each vehicle was over the body's pipe at the last look (a vehicle
-- first seen over it does not count: it was there already), and when each pipe's cue last played.
export type OverheadState = { over: { [string]: boolean }, last: { [string]: number } }
export type Overhead = { cue: string, pipe: string, id: string, x: number, y: number, z: number }

function SewerAmbience.newOverhead(): OverheadState
	return { over = {}, last = {} }
end

-- The cue a vehicle of `kind` makes going over a pipe.
function SewerAmbience.overheadCue(kind: string): string
	return if kind == "trolley" then "sewer.trolleyOverhead" else "sewer.carOverhead"
end

-- the point of a pipe's passages nearest (x, z) in plan: (distance, x, y, z)
local function nearestOnPipe(pipe: Pipe, x: number, z: number): (number, number, number, number)
	local best, bx, by, bz = math.huge, x, 0, z
	for _, pass in pipe.passages do
		local pts = pass.points
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			local dx, dz = b.x - a.x, b.z - a.z
			local l2 = dx * dx + dz * dz
			local f = if l2 > 0 then math.clamp(((x - a.x) * dx + (z - a.z) * dz) / l2, 0, 1) else 0
			local px, pz = a.x + dx * f, a.z + dz * f
			local d = math.sqrt((px - x) ^ 2 + (pz - z) ^ 2)
			if d < best then
				best, bx, by, bz = d, px, a.y + (b.y - a.y) * f, pz
			end
		end
	end
	return best, bx, by, bz
end

-- The overhead cues to play now (`now`: seconds on any steady clock). With the body (its feet `at`) in `space`, a
-- vehicle fires its cue (overheadCue) as it comes over that space's pipe: within C.overheadReach of the pipe's line in
-- plan, C.overheadAbove over its walkway there, and within C.overheadNear of the body, having not been at the last
-- look (it was seen, and not over). A pipe's cue plays at most once in C.overheadGap[cue] seconds. Outside a pipe
-- (space nil) nothing fires and what was seen is forgotten. Each firing is placed on the pipe's line under the vehicle.
function SewerAmbience.overhead(
	layout: Layout,
	space: string?,
	at: { x: number, z: number }?,
	vehicles: { Vehicle },
	state: OverheadState,
	now: number
): { Overhead }
	local out: { Overhead } = {}
	local pipe: Pipe? = nil
	if space ~= nil and at ~= nil then
		for _, p in layout.pipes do
			if p.space == space then
				pipe = p
			end
		end
	end
	if pipe == nil or at == nil then
		table.clear(state.over)
		return out
	end
	local C = SewerAmbience.C
	local seen: { [string]: boolean } = {}
	for _, v in vehicles do
		local d, px, py, pz = nearestOnPipe(pipe, v.x, v.z)
		local near = (v.x - at.x) ^ 2 + (v.z - at.z) ^ 2 <= C.overheadNear * C.overheadNear
		local over = d <= C.overheadReach and v.y >= py + C.overheadAbove and near
		if over and state.over[v.id] == false then
			local cue = SewerAmbience.overheadCue(v.kind)
			local key = `{pipe.id}|{cue}`
			local last = state.last[key]
			if last == nil or now - last >= (C.overheadGap[cue] or 5) then
				state.last[key] = now
				table.insert(out, { cue = cue, pipe = pipe.id, id = v.id, x = px, y = py, z = pz })
			end
		end
		state.over[v.id] = over
		seen[v.id] = true
	end
	for id in state.over do
		if not seen[id] then
			state.over[id] = nil
		end
	end
	return out
end

-- The town's cars as this client draws them (Render/VehicleView's ghosts): each model's root and VehicleKind.
local function ghostVehicles(): { Vehicle }
	local out: { Vehicle } = {}
	local folder = workspace:FindFirstChild("TrafficGhosts")
	if folder == nil then
		return out
	end
	for _, m in folder:GetChildren() do
		local kind = m:GetAttribute("VehicleKind")
		local root = if m:IsA("Model") then (m :: Model).PrimaryPart else nil
		if root and type(kind) == "string" then
			local p = root.Position
			table.insert(out, { id = m.Name, kind = kind, x = p.X, y = p.Y, z = p.Z })
		end
	end
	return out
end

-- Engine part ---------------------------------------------------------------------------------------------------------

export type Handle = {
	step: (dt: number) -> (),
	space: () -> string?,
	prompt: () -> string?,
	place: () -> string?,
	level: () -> number,
	filter: (text: string) -> string,
	counts: () -> { [string]: number },
	loops: () -> { [string]: boolean? },
	log: () -> { { cue: string, x: number, y: number, z: number } },
	stop: () -> (),
}

export type Context = {
	current: () -> Model?,
	state: (() -> { [string]: any })?,
	toast: ((text: string, seconds: number?) -> ())?,
	layout: Layout?,
	root: Instance?,
	gui: Instance?,
	seed: number?,
	vehicles: (() -> { Vehicle })?,
}

type Saved = { enabled: boolean, shadows: boolean? }

local function lightPosition(light: Instance): Vector3?
	local parent = light.Parent
	if parent == nil then
		return nil
	end
	if parent:IsA("BasePart") then
		return (parent :: BasePart).Position
	elseif parent:IsA("Attachment") then
		return (parent :: Attachment).WorldPosition
	end
	return nil
end

-- the space an instance of the bake belongs to: its own Space attribute, else the nearest ancestor's, else an
-- ancestor named after the space or its pipe
local function spaceOfInstance(inst: Instance, stop: Instance, names: { [string]: string }): string?
	local node: Instance? = inst
	while node and node ~= stop do
		local s = node:GetAttribute("Space")
		if type(s) == "string" then
			return s
		end
		local byName = names[node.Name]
		if byName then
			return byName
		end
		node = node.Parent
	end
	return nil
end

function SewerAmbience.start(ctx: Context): Handle
	local C = SewerAmbience.C
	local layout = ctx.layout or SewerLayout.default()
	local RunService = game:GetService("RunService")
	local SoundService = game:GetService("SoundService")
	local rng = Rng.new(ctx.seed or 1911)

	local pipeBySpace: { [string]: Pipe } = {}
	local names: { [string]: string } = {}
	local points: { CuePoint } = {}
	if layout then
		for _, p in layout.pipes do
			pipeBySpace[p.space] = p
			names[p.space] = p.space
			names[p.id] = p.space
		end
		points = SewerAmbience.cuePoints(layout)
	end

	-- the words on screen
	local gui = Instance.new("ScreenGui")
	gui.Name = "SewerHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Enabled = true
	local function label(name: string, anchorY: number, scaleY: number, offsetY: number, size: number): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = name
		l.AnchorPoint = Vector2.new(0.5, anchorY)
		l.Position = UDim2.new(0.5, 0, scaleY, offsetY)
		l.Size = UDim2.fromOffset(520, size + 10)
		l.BackgroundTransparency = 0.4
		l.BackgroundColor3 = Color3.fromRGB(14, 18, 16)
		l.TextColor3 = Color3.fromRGB(226, 232, 214)
		l.TextSize = size
		l.Font = Enum.Font.GothamBold
		l.TextWrapped = true
		l.Text = ""
		l.Visible = false
		l.Parent = gui
		return l
	end
	local placeLabel = label("Place", 0, 0, 10, 16)
	local promptLabel = label("Prompt", 1, 0.7, 0, 18)
	local guiParent = ctx.gui
	if guiParent == nil then
		local player = game:GetService("Players").LocalPlayer
		guiParent = if player then player:FindFirstChild("PlayerGui") else nil
	end
	gui.Parent = guiParent

	-- the look (camera post effects, made on first use)
	local gradeFx: ColorCorrectionEffect? = nil
	local focusFx: DepthOfFieldEffect? = nil
	local function effects(): (ColorCorrectionEffect, DepthOfFieldEffect)
		if gradeFx == nil or focusFx == nil then
			local camera = workspace.CurrentCamera
			local g = Instance.new("ColorCorrectionEffect")
			g.Name = "SewerGrade"
			g.Enabled = false
			g.Parent = camera
			local f = Instance.new("DepthOfFieldEffect")
			f.Name = "SewerFocus"
			f.Enabled = false
			f.NearIntensity = 0
			f.Parent = camera
			gradeFx, focusFx = g, f
		end
		return gradeFx :: ColorCorrectionEffect, focusFx :: DepthOfFieldEffect
	end

	-- sounds: counted always, played only with an id
	local counts: { [string]: number } = {}
	local log: { { cue: string, x: number, y: number, z: number } } = {}
	local looping: { [string]: boolean? } = {}
	local loopSounds: { [string]: Sound } = {}
	local function play(cue: string, at: Vector3?)
		counts[cue] = (counts[cue] or 0) + 1
		local p = at or Vector3.new(0, 0, 0)
		table.insert(log, { cue = cue, x = p.X, y = p.Y, z = p.Z })
		if #log > C.maxLog then
			table.remove(log, 1)
		end
		local id = SewerAmbience.CUES[cue]
		if id == nil or id == "" then
			return
		end
		local s = Instance.new("Sound")
		s.Name = `Sewer_{cue}`
		s.SoundId = id
		s.Volume = SewerAmbience.VOLUME[cue] or 0.6
		s.Parent = SoundService
		s.Ended:Once(function()
			s:Destroy()
		end)
		s:Play()
	end
	local function loop(cue: string, on: boolean)
		if (looping[cue] == true) == on then
			return
		end
		looping[cue] = if on then true else nil
		if on then
			counts[cue] = (counts[cue] or 0) + 1
		end
		local id = SewerAmbience.CUES[cue]
		if on and id ~= nil and id ~= "" then
			local s = Instance.new("Sound")
			s.Name = `Sewer_{cue}`
			s.SoundId = id
			s.Looped = true
			s.Volume = SewerAmbience.VOLUME[cue] or 0.4
			s.Parent = SoundService
			s:Play()
			loopSounds[cue] = s
		elseif not on and loopSounds[cue] then
			(loopSounds[cue] :: Sound):Destroy()
			loopSounds[cue] = nil
		end
	end

	-- the bake's lights and flowing textures of the space this body is in
	local lights: { Light } = {}
	local savedLights: { [Light]: Saved } = {}
	local flows: { Texture } = {}
	local function scan(space: string)
		table.clear(lights)
		table.clear(flows)
		local root = ctx.root or workspace:FindFirstChild("Sewers")
		if root == nil then
			return
		end
		for _, d in root:GetDescendants() do
			local isLight = d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight")
			local isFlow = d:IsA("Texture") and type(d:GetAttribute("Flow")) == "number"
			if (isLight or isFlow) and spaceOfInstance(d, root, names) == space then
				if isLight then
					local l = d :: Light
					table.insert(lights, l)
					if savedLights[l] == nil then
						local shadows = if d:IsA("PointLight") or d:IsA("SpotLight") then (d :: any).Shadows else nil
						savedLights[l] = { enabled = l.Enabled, shadows = shadows }
					end
				else
					table.insert(flows, d :: Texture)
				end
			end
		end
	end
	-- the lights near the body on (C.lampRadius, the nearest C.maxLit), the rest as the bake left them; shadows on
	-- the nearest lamps
	local function shadowNearest(at: Vector3)
		local places: { Vector3 } = {}
		local placed: { Light } = {}
		for _, l in lights do
			local p = lightPosition(l)
			if p then
				table.insert(places, p)
				table.insert(placed, l)
			end
		end
		local on: { [Light]: boolean } = {}
		for _, i in SewerAmbience.litLamps(places, at, C.lampRadius, C.maxLit) do
			on[placed[i]] = true
		end
		for _, l in lights do
			local want = on[l] == true or (savedLights[l] ~= nil and (savedLights[l] :: Saved).enabled)
			if l.Enabled ~= want then
				l.Enabled = want
			end
		end
		local ranked: { { light: Light, d: number } } = {}
		-- (only PointLights cast the lamps' shadows; the beams keep what the bake gave them)
		for _, l in lights do
			if l:IsA("PointLight") and on[l] then
				local p = lightPosition(l)
				if p then
					table.insert(ranked, { light = l :: Light, d = (p - at).Magnitude })
				end
			end
		end
		table.sort(ranked, function(a, b)
			return a.d < b.d
		end)
		for i, r in ranked do
			(r.light :: any).Shadows = i <= C.shadowLamps
		end
	end
	local function restoreLights()
		for l, s in savedLights do
			l.Enabled = s.enabled
			if s.shadows ~= nil then
				(l :: any).Shadows = s.shadows
			end
		end
		table.clear(savedLights)
		table.clear(lights)
		table.clear(flows)
	end

	-- state
	local current: string? = nil -- the space the inside look and sound are for (nil outside)
	local lastInside: string? = nil
	local sinceInside = math.huge
	local level = 0
	local promptText: string? = nil
	local savedReverb: any = nil
	local lastBody: Model? = nil
	local lastPos: Vector3? = nil
	local echoRun, rungRun = 0, 0
	local dripIn = rng.range(C.drip[1], C.drip[2])
	local stillFor, hissed = 0, false
	local lampClock, scanClock = 0, 0
	local approachArm: Mouth? = nil -- drain 1: the arm the body ran in along, toward the crossing
	local approachPort: Port? = nil -- drain 4: the arm (its port) the body ran in along, toward the nearest chamber
	local approachChamber: string? = nil
	local water: string? = nil -- the water loop playing (drain 4 changes it between its drains and its culverts)
	local flashText: string? = nil
	local flashLeft = 0
	local overheadState = SewerAmbience.newOverhead()
	local overheadClock, overheadNow = 0, 0
	local readVehicles = ctx.vehicles or ghostVehicles

	local function nearestPoint(cue: string, space: string, at: Vector3): Vector3
		local best, bestD = at, math.huge
		for _, p in points do
			if p.cue == cue and p.space == space then
				local d = (p.x - at.X) ^ 2 + (p.y - at.Y) ^ 2 + (p.z - at.Z) ^ 2
				if d < bestD then
					best, bestD = Vector3.new(p.x, p.y, p.z), d
				end
			end
		end
		return best
	end

	local function enter(space: string, at: Vector3)
		current = space
		savedReverb = SoundService.AmbientReverb
		SoundService.AmbientReverb = Enum.ReverbType.SewerPipe
		scan(space)
		shadowNearest(at)
		play("sewer.grateIn", at)
		water = if layout then SewerAmbience.loopFor(layout, space, at.X, at.Z) else nil
		if water then
			loop(water :: string, true)
		end
		echoRun, rungRun, stillFor, hissed = 0, 0, 0, false
		lampClock, scanClock = 0, 0
		table.clear(overheadState.over) -- (what stands over the pipe as the body comes in is not passing over it)
	end

	local function leave(at: Vector3?)
		if current == nil then
			return
		end
		current = nil
		SoundService.AmbientReverb = savedReverb
		savedReverb = nil
		restoreLights()
		for cue in table.clone(looping) do
			loop(cue, false)
		end
		water = nil
		play("sewer.grateOut", at)
	end

	local function setLabel(l: TextLabel, text: string?)
		local want = text or ""
		if l.Text ~= want then
			l.Text = want
		end
		local show = want ~= ""
		if l.Visible ~= show then
			l.Visible = show
		end
	end

	local function step(dt: number)
		local body = ctx.current()
		if body ~= lastBody then
			-- a new body (or none): whatever the last one was in ends now
			leave(lastPos)
			lastBody, lastPos, lastInside, sinceInside = body, nil, nil, math.huge
		end
		local root = if body then body.PrimaryPart else nil
		local here: string? = nil
		local view: View? = nil
		local feetPos: Vector3? = nil
		if layout and body and root then
			local p = root.Position
			local hip = body:GetAttribute("HipHeight")
			local feet = p.Y - (if type(hip) == "number" then hip else 0)
			feetPos = Vector3.new(p.X, feet, p.Z)
			local st: { [string]: any } = if ctx.state then ctx.state() else {}
			local species = st.species or body:GetAttribute("Species")
			local variant = body:GetAttribute("Variant")
			local can = SewerAmbience.canGoDown(
				if type(species) == "string" then species else nil,
				if type(variant) == "string" then variant else nil
			)
			here = if can then layout.contains(p.X, feet, p.Z) else nil
			local vy = if lastPos and dt > 0 then (feet - lastPos.Y) / dt else 0
			local mx = if lastPos then p.X - lastPos.X else 0
			local mz = if lastPos then p.Z - lastPos.Z else 0
			local picked = body:GetAttribute("ExitPicked")
			view = {
				x = p.X,
				y = feet,
				z = p.Z,
				vy = vy,
				canGo = can,
				space = here,
				mx = mx,
				mz = mz,
				picked = if type(picked) == "number" then picked else nil,
			}
		end
		if here then
			lastInside, sinceInside = here, 0
		else
			sinceInside += dt
		end
		if view and sinceInside < math.huge then
			view.since = sinceInside
		end
		local want = if here then here elseif sinceInside < C.linger then lastInside else nil
		if want ~= current then
			leave(feetPos or lastPos)
			if want and feetPos then
				enter(want, feetPos)
			end
		end

		-- the look eases toward inside or out
		local target = if current then 1 else 0
		if level ~= target then
			level += (target - level) * (1 - math.exp(-dt * C.ease))
			if math.abs(target - level) < 0.01 then
				level = target
			end
			local g, f = effects()
			local gr = SewerAmbience.grade(level)
			g.Brightness, g.Contrast, g.Saturation = gr.brightness, gr.contrast, gr.saturation
			g.TintColor = Color3.fromRGB(math.round(gr.tint[1]), math.round(gr.tint[2]), math.round(gr.tint[3]))
			local fo = SewerAmbience.focus(level)
			f.FarIntensity, f.FocusDistance, f.InFocusRadius = fo.far, fo.distance, fo.radius
			g.Enabled = level > 0
			f.Enabled = level > 0
		end

		if current and feetPos and layout then
			local space = current :: string
			-- lights: rescan for what streamed in, re-rank the shadows; the water flows
			scanClock += dt
			if scanClock >= C.rescanEvery then
				scanClock = 0
				scan(space)
			end
			lampClock += dt
			if lampClock >= C.lampEvery then
				lampClock = 0
				shadowNearest(feetPos)
				-- the water loop of the passage the body is in (a drain's trickle, a culvert's hum)
				local wantLoop = SewerAmbience.loopFor(layout, space, feetPos.X, feetPos.Z)
				if wantLoop ~= water then
					if water then
						loop(water :: string, false)
					end
					water = wantLoop
					if wantLoop then
						loop(wantLoop, true)
					end
				end
			end
			for _, tex in flows do
				local speed = tex:GetAttribute("Flow") :: number
				local tile = if tex.StudsPerTileU > 0 then tex.StudsPerTileU else 1
				tex.OffsetStudsU = (tex.OffsetStudsU + speed * dt) % tile
			end
			-- footfalls, rungs, drips, the street, the alligator
			local moved, climbed = 0, 0
			if lastPos then
				moved = math.sqrt((feetPos.X - lastPos.X) ^ 2 + (feetPos.Z - lastPos.Z) ^ 2)
				climbed = math.abs(feetPos.Y - lastPos.Y)
			end
			local shaft = SewerAmbience.shaftAt(layout, feetPos.X, feetPos.Y, feetPos.Z)
			if shaft then
				rungRun += climbed
				if rungRun >= C.rungStep then
					rungRun %= C.rungStep
					play("sewer.rung", feetPos)
				end
			elseif here then
				echoRun += moved
				if echoRun >= C.echoStride then
					echoRun %= C.echoStride
					play("sewer.footEcho", feetPos)
				end
			end
			dripIn -= dt
			if dripIn <= 0 then
				dripIn = rng.range(C.drip[1], C.drip[2])
				play("sewer.drip", nearestPoint("sewer.drip", space, feetPos))
			end
			local _, toMouth = layout.nearestMouth(feetPos.X, feetPos.Z, C.murmurRadius)
			loop("sewer.streetMurmur", toMouth <= C.murmurRadius)
			local speed = if dt > 0 then (moved + climbed) / dt else 0
			if speed < C.still then
				stillFor += dt
			else
				stillFor, hissed = 0, false
			end
			-- the traffic overhead (only in the pipe itself: not in the linger after coming out)
			overheadNow += dt
			overheadClock += dt
			if overheadClock >= C.overheadEvery then
				overheadClock = 0
				local at = { x = feetPos.X, z = feetPos.Z }
				local fired = SewerAmbience.overhead(layout, here, at, readVehicles(), overheadState, overheadNow)
				for _, f in fired do
					play(f.cue, Vector3.new(f.x, f.y, f.z))
				end
			end
			if stillFor >= C.hissAfter and not hissed then
				hissed = true
				play("sewer.hiss", nearestPoint(SewerAmbience.loopFor(layout, space) or "sewer.drip", space, feetPos))
				if ctx.toast then
					ctx.toast(SewerAmbience.HISS_LINE, 4)
				end
			end
		end
		-- drain 1's crossing: which arm the body came along, and once past it which it took
		flashLeft = math.max(0, flashLeft - dt)
		if layout and view and here then
			local ch = chamberOf(layout, here :: string, view.x, view.z)
			if ch and ch.network then
				-- drain 4: the arms by their ports; the words say where the one taken leads
				if ch.id ~= approachChamber then
					approachChamber, approachPort = ch.id, nil
				end
				local dx, dz = view.x - ch.crossing.x, view.z - ch.crossing.z
				local d = math.sqrt(dx * dx + dz * dz)
				local outward = (view.mx or 0) * dx + (view.mz or 0) * dz
				local port = SewerAmbience.portAt(ch, view.x, view.z)
				if d > 3 and outward < 0 then
					approachPort = port
				elseif d > 3 and outward > 0 and approachPort and port and port ~= approachPort then
					local a, b = approachPort :: Port, port :: Port
					local cos = a.outward.x * b.outward.x + a.outward.z * b.outward.z
					flashText = string.format(
						if cos < -0.7 then PROMPT.armStraightWay else PROMPT.armSideWay,
						SewerAmbience.wayOf(layout, ch, b.route)
					)
					flashLeft = C.armFlash
					approachPort = nil
				end
			elseif ch then
				local dx, dz = view.x - ch.crossing.x, view.z - ch.crossing.z
				local d = math.sqrt(dx * dx + dz * dz)
				local outward = (view.mx or 0) * dx + (view.mz or 0) * dz
				local arm = SewerAmbience.armAt(layout, view.x, view.z)
				if d > 3 and outward < 0 then
					approachArm = arm
				elseif d > 3 and outward > 0 and approachArm and arm and arm ~= approachArm then
					local a, b = approachArm :: Mouth, arm :: Mouth
					local ax, az = a.x - ch.crossing.x, a.z - ch.crossing.z
					local bx, bz = b.x - ch.crossing.x, b.z - ch.crossing.z
					local cos = (ax * bx + az * bz) / math.sqrt((ax * ax + az * az) * (bx * bx + bz * bz))
					flashText = string.format(if cos < -0.7 then PROMPT.armStraight else PROMPT.armSide, b.name)
					flashLeft = C.armFlash
					approachArm = nil
				end
			end
		elseif not here then
			approachArm, approachPort, approachChamber = nil, nil, nil
		end
		lastPos = feetPos

		promptText = if layout and view then SewerAmbience.prompt(layout, view) else nil
		if flashLeft > 0 and promptText ~= PROMPT.climb then
			promptText = flashText
		end
		setLabel(promptLabel, promptText)
		local pipe = if current then pipeBySpace[current :: string] else nil
		setLabel(placeLabel, if pipe then SewerAmbience.placeName(pipe) else nil)
	end

	local conn = RunService.RenderStepped:Connect(step)
	return {
		step = step,
		space = function(): string?
			return current
		end,
		prompt = function(): string?
			return promptText
		end,
		place = function(): string?
			return if current and pipeBySpace[current] then SewerAmbience.placeName(pipeBySpace[current]) else nil
		end,
		level = function(): number
			return level
		end,
		filter = function(text: string): string
			return SewerAmbience.reword(text, current ~= nil)
		end,
		counts = function(): { [string]: number }
			return counts
		end,
		loops = function(): { [string]: boolean? }
			return looping
		end,
		log = function(): { { cue: string, x: number, y: number, z: number } }
			return log
		end,
		stop = function()
			conn:Disconnect()
			leave(lastPos)
			if gradeFx then
				gradeFx:Destroy()
			end
			if focusFx then
				focusFx:Destroy()
			end
			gradeFx, focusFx = nil, nil
			gui:Destroy()
		end,
	}
end

return SewerAmbience
