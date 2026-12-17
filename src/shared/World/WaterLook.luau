--!strict
-- ReplicatedStorage.Shared.World.WaterLook
-- The terrain water's look over the day (BRIEF_ADDENDUM D54, docs/design/d54_streams_and_water.md §5 "Terrain water:
-- one look for all of it"; the owner: "darker, calmer water at night"). Roblox gives terrain water one look for the
-- whole map (river, sea, streams, ponds), so the look is one set of values that changes with the clock hour:
--   * DAY: what the server sets at boot (WorldGen/BackdropTerrain) and what the golden and clear hours show: colour
--     #2f6667, transparency 0.45, reflectance 0.45, wave size 0.08, wave speed 9;
--   * KEYS: the day, the sunrise and sunset moments (#3a6061, 0.40, 0.55, 0.08, 8), blue hour (#27474f, 0.35, 0.55,
--     0.06, 6) and deep night (#1b313b, 0.25, 0.60, 0.05, 5), each at a clock hour of Time/DayCurve's segments;
--     stateAt(hour) blends between neighbouring keys (smoothstep), so the water darkens, calms and turns more
--     mirror-like through dusk and comes back through dawn. Client/World/WaterView applies it on each client on a
--     slow tick, keyed to the clock hour (never to real seconds), next to the sky keys (World/SkyKeys, untouched).
--   * SHEET: the far painted sea (tools/bake/backdrop "Ocean": the flat sheet from 1,560 st north to the horizon)
--     starts at the day colour with reflectance 0.32 (the old 0.28 against the old 0.40, kept in proportion), so
--     the seam with the terrain sea stays out of sight; sheetTint(hour) is how far each channel of the near sheet
--     follows the water through the night (WaterView), 1 by day.
-- Pure numbers, so Lune tests it (tests/unit/water_look.spec.luau).
-- Interface: DAY, KEYS, SHEET, BOUNDS, hex(s) -> {r,g,b}; stateAt(hour) -> State; sheetTint(hour) -> {r,g,b} ratios;
--   luminance({r,g,b}) -> 0..255
-- No side effects on require.

local WaterLook = {}

export type State = {
	color: { number }, -- 0..255 each
	transparency: number,
	reflectance: number,
	waveSize: number,
	waveSpeed: number,
}

function WaterLook.hex(s: string): { number }
	local h = string.gsub(s, "#", "")
	return {
		tonumber(string.sub(h, 1, 2), 16) :: number,
		tonumber(string.sub(h, 3, 4), 16) :: number,
		tonumber(string.sub(h, 5, 6), 16) :: number,
	}
end

-- the server's boot values (the design's "Day (golden, clear)" column); `color` as a hex string for Color3.fromHex
WaterLook.DAY = table.freeze({
	color = "2f6667",
	transparency = 0.45,
	reflectance = 0.45,
	waveSize = 0.08,
	waveSpeed = 9,
})

local function look(color: string, transparency: number, reflectance: number, waveSize: number, waveSpeed: number)
	return table.freeze({
		color = table.freeze(WaterLook.hex(color)),
		transparency = transparency,
		reflectance = reflectance,
		waveSize = waveSize,
		waveSpeed = waveSpeed,
	})
end

local D = WaterLook.DAY
local DAY = look(D.color, D.transparency, D.reflectance, D.waveSize, D.waveSpeed)
local GLOW = look("3a6061", 0.40, 0.55, 0.08, 8) -- sunrise and sunset: more of the coloured sky in it
local BLUE = look("27474f", 0.35, 0.55, 0.06, 6)
local NIGHT = look("1b313b", 0.25, 0.60, 0.05, 5) -- darker, calmer, more mirror-like

-- clock hours (Time/DayCurve: night 20:30-05:00, sunrise 05:00-06:30, golden 06:30-08:30 and 16:30-18:30, sunset
-- 18:30-19:45, blue 19:45-20:30); between two keys the look blends, outside the last key it wraps to the first
WaterLook.KEYS = table.freeze({
	table.freeze({ hour = 0.0, name = "night", look = NIGHT }),
	table.freeze({ hour = 4.0, name = "night", look = NIGHT }),
	table.freeze({ hour = 4.85, name = "dawnBlue", look = BLUE }), -- the blue before sunrise
	table.freeze({ hour = 5.75, name = "sunrise", look = GLOW }),
	table.freeze({ hour = 6.75, name = "day", look = DAY }),
	table.freeze({ hour = 18.25, name = "day", look = DAY }),
	table.freeze({ hour = 19.1, name = "sunset", look = GLOW }),
	table.freeze({ hour = 20.1, name = "blue", look = BLUE }),
	table.freeze({ hour = 21.0, name = "night", look = NIGHT }),
})

-- every state stateAt gives stays inside these (the keys' own spread)
WaterLook.BOUNDS = table.freeze({
	transparency = table.freeze({ 0.25, 0.45 }),
	reflectance = table.freeze({ 0.45, 0.60 }),
	waveSize = table.freeze({ 0.05, 0.08 }),
	waveSpeed = table.freeze({ 5, 9 }),
})

-- the far painted sea sheet's near colour and reflectance (tools/bake/backdrop)
WaterLook.SHEET = table.freeze({
	color = D.color,
	reflectance = 0.32,
})

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function WaterLook.stateAt(hour: number): State
	local h = hour % 24
	local keys = WaterLook.KEYS
	local a, b = keys[#keys], keys[1]
	local span, into = 24 - a.hour + b.hour, h - a.hour
	if into < 0 then
		into += 24
	end
	for i = 1, #keys - 1 do
		if h >= keys[i].hour and h < keys[i + 1].hour then
			a, b = keys[i], keys[i + 1]
			span, into = b.hour - a.hour, h - a.hour
			break
		end
	end
	local t = if span > 0 then smooth(into / span) else 0
	local la, lb = a.look, b.look
	return {
		color = {
			lerp(la.color[1], lb.color[1], t),
			lerp(la.color[2], lb.color[2], t),
			lerp(la.color[3], lb.color[3], t),
		},
		transparency = lerp(la.transparency, lb.transparency, t),
		reflectance = lerp(la.reflectance, lb.reflectance, t),
		waveSize = lerp(la.waveSize, lb.waveSize, t),
		waveSpeed = lerp(la.waveSpeed, lb.waveSpeed, t),
	}
end

-- each channel of the water's colour at `hour` over the day colour (1 by day; under 1 at night)
function WaterLook.sheetTint(hour: number): { number }
	local s = WaterLook.stateAt(hour)
	local day = DAY.color
	return { s.color[1] / day[1], s.color[2] / day[2], s.color[3] / day[3] }
end

function WaterLook.luminance(c: { number }): number
	return 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3]
end

return WaterLook
