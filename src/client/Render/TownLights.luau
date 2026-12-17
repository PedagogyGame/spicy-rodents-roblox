--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.TownLights
-- Night lighting for the town's buildings (the buildings and interiors art pass). The bake tags two
-- kinds of part with the attribute NightLight = true, the way the Backdrop's lit parts are tagged:
--   * room light fixtures (a shade or ceiling panel with a PointLight "Glow" inside it): lit as baked by day,
--     so a room is never black; while the room's lights are on the shade glows (Neon) and the light is a little
--     brighter; at night with them off the room is dim (DIM of the baked brightness), never pitch black;
--   * a stable 60 % of the window panes of homes and the quay: plain glass, a warm glow while the room's lights are on.
-- WHEN (owner D49: "an extra organicness to when the lights come on in different houses"; owner 1.1 before it: "more
-- staggered and varied times, the street lights etc however should still all come on at the same time"): each lot
-- has its own evening in clock hours (Shared/World/HouseLights: on over dusk into the early night, weighted toward
-- sunset; off between 22:30 and 01:30, a few later; some early risers on again before sunrise), and each of its
-- groups of lights (a quarter of the building on one storey: HouseLights.groupOf about the lot's centre) its own few
-- minutes after that, so a house lights up room by room. A home whose resident is out is dark, and one they have just
-- come into lights up from then (HouseLights.RESIDENTS, written by the server). The street lamps are Render/TownView's
-- pool and still switch together. Everything is on the game clock (Render/ClientClock), so it follows the day
-- whatever its length.
-- A switch fades over FADE seconds (a window's glow rises from a dim warm; a fixture's light eases), never a flicker:
-- a group changes only when its schedule does. Cheap: one look every PERIOD (a second), comparing each group's
-- moments for the day (made once a day a lot) with the hour; only the groups that change touch their parts.
-- The state follows Lighting's StreetLamps attribute too (0..1, written by Client/World/Sky) for "is it dark
-- outside" (the fixtures' dim night look), with hysteresis. Without that attribute nothing is touched: the baked look
-- (rooms lit, windows glass) is already right, and the cloud checks and a failed client module both leave a sane
-- town. Without the game clock (none published yet) every group follows the lamp level's night.
-- Lots stream in and out (their models are Atomic): each lot Model that carries NightLights > 0 is
-- scanned when it arrives, its tagged parts' baked colours and materials remembered, and forgotten when
-- it leaves; it takes its groups' states for this moment at once (no fade).
-- Started by Render/TownView.start. No service access at require time (Lune tests require this).
-- Interface: next(night, level) -> night; look(state, kind) -> { neon, scale, warm }; gather(model, centre?) ->
--   { Entry }; groupKey(part name, dx, dz, storey?) -> key; apply(entry, state, env, fade?); want(...) -> state;
--   start(extra?) -> stop() (extra: the streamed interiors' folder, Render/InteriorView); ON, OFF, PERIOD, FADE, DIM,
--   WINDOW, WINDOW_DIM, BAKED, LIT, DARK

local Import = require("../Import")
local HouseLights = Import.shared("World/HouseLights") :: typeof(require("../../shared/World/HouseLights"))

local TownLights = {}

TownLights.ON = 0.35 -- StreetLamps level above which night begins
TownLights.OFF = 0.25 -- and below which it ends
TownLights.PERIOD = 1 -- seconds between looks at the clock and the level
TownLights.FADE = 1.2 -- seconds a switch takes
TownLights.DIM = 0.35 -- a fixture's share of its baked brightness at night with its room's lights off
TownLights.WINDOW = { 255, 218, 152 } -- v5.4 lamp glow #ffda98
TownLights.WINDOW_DIM = { 70, 54, 36 } -- where a window's glow rises from and falls to

-- a light's states
TownLights.BAKED = 0 -- as baked: a fixture lit (the day), a window glass
TownLights.LIT = 1 -- its room's lights on
TownLights.DARK = 2 -- a fixture at night with its room's lights off (a window: as baked)

export type Entry = {
	part: any,
	kind: string, -- "fixture" | "window"
	material: any,
	color: any,
	light: any?,
	brightness: number,
	group: string, -- HouseLights.groupOf key
	state: number, -- BAKED | LIT | DARK
	ver: number, -- bumped by every apply (a fade's tail checks it is still its own)
}
export type Env = {
	Enum: any,
	Color3: any,
	-- tween(instance, { [property]: value }, seconds) and after(seconds, fn): a fade (nil: every switch at once)
	tween: ((any, { [string]: any }, number) -> ())?,
	after: ((number, () -> ()) -> ())?,
}
export type Look = { neon: boolean, scale: number, warm: boolean }

-- Night or day, from the lamp level, with hysteresis. Pure.
function TownLights.next(night: boolean, level: number): boolean
	if night then
		return level >= TownLights.OFF
	end
	return level > TownLights.ON
end

-- How a tagged part looks in a state (LIT / BAKED / DARK; a boolean: LIT or BAKED): `kind` is "fixture" (it holds a
-- PointLight) or "window". Pure.
function TownLights.look(state: number | boolean, kind: string): Look
	local s = if state == true then TownLights.LIT elseif state == false then TownLights.BAKED else state
	if kind == "fixture" then
		return {
			neon = s == TownLights.LIT,
			scale = if s == TownLights.LIT then 1.25 elseif s == TownLights.DARK then TownLights.DIM else 1,
			warm = false,
		}
	end
	return { neon = s == TownLights.LIT, scale = 1, warm = s == TownLights.LIT }
end

-- groupKey(name, dx, dz, storey?): a light's group (HouseLights.groupOf), a window's storey read off its name
-- (WorldGen/Builders/Facade: "Win<face><floor>_<i>"). Pure.
function TownLights.groupKey(name: string, dx: number, dz: number, storey: number?): string
	local floor = string.match(name, "^Win%u(%d+)_")
	return HouseLights.groupOf(dx, dz, if floor then tonumber(floor) else storey)
end

-- The tagged parts of one lot Model, with what they were baked as and their groups about `centre` ({ x, z }: the lot's
-- footprint centre; nil: the model's own CX, CZ attributes, else its pivot).
function TownLights.gather(model: any, centre: { number }?): { Entry }
	local out: { Entry } = {}
	local cx, cz = 0, 0
	if centre then
		cx, cz = centre[1], centre[2]
	else
		local x, z = model:GetAttribute("CX"), model:GetAttribute("CZ")
		if type(x) == "number" and type(z) == "number" then
			cx, cz = x, z
		else
			local okPivot, pivot = pcall(function(): any
				return model:GetPivot().Position
			end)
			if okPivot and pivot then
				cx, cz = pivot.X, pivot.Z
			end
		end
	end
	local storey = model:GetAttribute("Storey")
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("NightLight") == true then
			local light = d:FindFirstChildOfClass("PointLight")
			-- (its place, for its group; a part with none readable is in its house's first group)
			local okPos, pos = pcall(function(): any
				return d.CFrame.Position
			end)
			local px, pz = cx, cz
			if okPos and pos then
				px, pz = pos.X, pos.Z
			end
			table.insert(out, {
				part = d,
				kind = if light then "fixture" else "window",
				material = d.Material,
				color = d.Color,
				light = light,
				brightness = if light then light.Brightness else 0,
				group = TownLights.groupKey(d.Name, px - cx, pz - cz, if type(storey) == "number" then storey else nil),
				state = TownLights.BAKED,
				ver = 0,
			})
		end
	end
	return out
end

local function rgb(env: Env, c: { number }): any
	return env.Color3.fromRGB(c[1], c[2], c[3])
end

-- Puts one tagged part into a state (LIT / BAKED / DARK, or a boolean: LIT or BAKED), fading when `fade` and the env
-- can. BAKED restores exactly what was baked.
function TownLights.apply(e: Entry, state: number | boolean, env: Env, fade: boolean?)
	local s = if state == true then TownLights.LIT elseif state == false then TownLights.BAKED else state :: number
	local was = e.state
	e.state = s
	e.ver += 1
	local look = TownLights.look(s, e.kind)
	local tween = if fade then env.tween else nil
	local part = e.part
	if e.kind == "window" then
		if look.warm then
			part.Material = env.Enum.Material.Neon
			if tween and was ~= TownLights.LIT then
				part.Color = rgb(env, TownLights.WINDOW_DIM)
				tween(part, { Color = rgb(env, TownLights.WINDOW) }, TownLights.FADE)
			else
				part.Color = rgb(env, TownLights.WINDOW)
			end
		else
			local after = env.after
			if tween and after and was == TownLights.LIT then
				-- the glow falls, then the glass is the baked glass again (unless it has been switched since)
				tween(part, { Color = rgb(env, TownLights.WINDOW_DIM) }, TownLights.FADE)
				local ver = e.ver
				after(TownLights.FADE, function()
					if e.ver == ver then
						part.Material = e.material
						part.Color = e.color
					end
				end)
			else
				part.Material = e.material
				part.Color = e.color
			end
		end
		return
	end
	part.Material = if look.neon then env.Enum.Material.Neon else e.material
	part.Color = e.color
	local light = e.light
	if light then
		local b = e.brightness * look.scale
		if tween then
			tween(light, { Brightness = b }, TownLights.FADE)
		else
			light.Brightness = b
		end
	end
end

-- want(lit, dark, kind): the state a light wants: its room's lights on (LIT); else a fixture at night is DARK; else as
-- baked. Pure.
function TownLights.want(lit: boolean, dark: boolean, kind: string): number
	if lit then
		return TownLights.LIT
	end
	if dark and kind == "fixture" then
		return TownLights.DARK
	end
	return TownLights.BAKED
end

type HLGroup = { on: number, off: number, early: boolean } -- Shared/World/HouseLights.Group
type HLPlan = any -- Shared/World/HouseLights.DayPlan

-- one lot's lights, by group, and the lot's moments for the day it last looked at
type Rec = {
	lot: string,
	kind: string?, -- the lot's type (HouseLights.ALWAYS)
	-- (lit, dark: what the group's lights were last set for; nil: not yet)
	groups: { [string]: { entries: { Entry }, info: HLGroup, lit: boolean?, dark: boolean? } },
	plan: HLPlan?,
}

function TownLights.start(extra: Instance?): () -> ()
	local RunService = game:GetService("RunService")
	local Lighting = game:GetService("Lighting")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local TweenService = game:GetService("TweenService")
	local ClientClock = require("./ClientClock")
	local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))
	local info = TweenInfo.new(TownLights.FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local env: Env = {
		Enum = Enum,
		Color3 = Color3,
		tween = function(inst: any, props: { [string]: any }, _secs: number)
			TweenService:Create(inst, info, props):Play()
		end,
		after = function(secs: number, fn: () -> ())
			task.delay(secs, fn)
		end,
	}
	local alive = true
	local conns: { RBXScriptConnection } = {}
	local recs: { [Instance]: Rec } = {}
	local night = false
	local lots: { [string]: any } = {}
	pcall(function()
		for _, lot in Data.default():lots() do
			if type(lot.id) == "string" then
				lots[lot.id] = lot
			end
		end
	end)

	-- this moment: the game time (nil without a clock), dark outside, and the residents' folder
	local function stateOf(rec: Rec, g: HLGroup, gt: any, residents: Instance?): boolean
		if gt == nil then
			return night -- (no clock yet: every light follows the lamps' night)
		end
		local plan = rec.plan
		if plan == nil or plan.day ~= gt.day then
			plan = HouseLights.dayPlan(rec.lot, gt.day, rec.kind)
			rec.plan = plan
		end
		local lit = HouseLights.litAt(plan :: HLPlan, g, gt.hour)
		if lit and residents then
			local r = residents:GetAttribute(rec.lot)
			if type(r) == "number" then
				lit = HouseLights.withResident(lit, r, g, gt.day + gt.dayFrac)
			end
		end
		return lit
	end

	local function refresh(rec: Rec, gt: any, residents: Instance?, fade: boolean)
		for _, grp in rec.groups do
			local lit = stateOf(rec, grp.info, gt, residents)
			if grp.lit == lit and grp.dark == night then
				continue -- (nothing changed for this group: its parts are not touched)
			end
			grp.lit, grp.dark = lit, night
			for _, e in grp.entries do
				local s = TownLights.want(lit, night, e.kind)
				if s ~= e.state and e.part.Parent then
					TownLights.apply(e, s, env, fade)
				end
			end
		end
	end

	local function scan(model: Instance)
		if not model:IsA("Model") then
			return
		end
		local n = model:GetAttribute("NightLights")
		if type(n) ~= "number" or n <= 0 then
			return
		end
		local lotId = model:GetAttribute("LotId")
		local id = if type(lotId) == "string" then lotId else model.Name
		local lot = lots[id]
		-- (the lot's footprint centre: the shell's lights and its streamed inside's group alike; without one, the
		-- model's own CX, CZ or pivot: TownLights.gather)
		local centre: { number }? = if lot and type(lot.x) == "number" then { lot.x, lot.z } else nil
		local rec: Rec = { lot = id, kind = if lot then lot.type else nil, groups = {}, plan = nil }
		for _, e in TownLights.gather(model, centre) do
			local grp = rec.groups[e.group]
			if grp == nil then
				grp = { entries = {}, info = HouseLights.group(id, e.group) }
				rec.groups[e.group] = grp
			end
			table.insert(grp.entries, e)
		end
		recs[model] = rec
		-- (a lot streaming in takes each light's state for this moment of the evening, at once)
		local level = Lighting:GetAttribute("StreetLamps")
		if type(level) == "number" then
			refresh(rec, ClientClock.game(), ReplicatedStorage:FindFirstChild(HouseLights.RESIDENTS), false)
		end
	end

	task.spawn(function()
		local town = workspace:WaitForChild("Town", 120)
		local folder = town and town:WaitForChild("Lots", 60)
		if not alive or folder == nil then
			return -- no town: nothing to light (the baked look stands)
		end
		-- the town's lots, and the streamed interiors (Render/InteriorView builds them near the camera: `extra`)
		local folders: { Instance } = { folder }
		if extra then
			table.insert(folders, extra)
		end
		for _, f in folders do
			for _, m in f:GetChildren() do
				scan(m)
			end
			table.insert(
				conns,
				f.ChildAdded:Connect(function(m: Instance)
					-- an Atomic model arrives whole; one frame's grace for its descendants all the same
					task.defer(function()
						if alive and m.Parent == f then
							scan(m)
						end
					end)
				end)
			)
			table.insert(
				conns,
				f.ChildRemoved:Connect(function(m: Instance)
					recs[m] = nil
				end)
			)
		end
		local acc = TownLights.PERIOD
		table.insert(
			conns,
			RunService.Heartbeat:Connect(function(dt: number)
				acc += dt
				if acc < TownLights.PERIOD then
					return
				end
				acc = 0
				local level = Lighting:GetAttribute("StreetLamps")
				if type(level) ~= "number" then
					return -- no day cycle running: leave the baked look
				end
				night = TownLights.next(night, level)
				local gt = ClientClock.game()
				local residents = ReplicatedStorage:FindFirstChild(HouseLights.RESIDENTS)
				for _, rec in recs do
					refresh(rec, gt, residents, true)
				end
			end)
		)
	end)
	return function()
		alive = false
		for _, c in conns do
			c:Disconnect()
		end
		-- back to the baked look
		for _, rec in recs do
			for _, grp in rec.groups do
				for _, e in grp.entries do
					if e.part.Parent then
						TownLights.apply(e, TownLights.BAKED, env, false)
					end
				end
			end
		end
		table.clear(recs)
	end
end

return TownLights
