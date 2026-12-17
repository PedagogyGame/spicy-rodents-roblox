--!strict
-- The terrain water's look over the day (BRIEF_ADDENDUM D54; docs/design/d54_streams_and_water.md §5): World/WaterLook,
-- WorldGen/BackdropTerrain's boot values, Client/World/WaterView's pure parts and the far painted sea's colour.
--   * the server sets the design's day values (colour #2f6667, transparency 0.45, reflectance 0.45, waves 0.08,
--     speed 9), and the hour's look is exactly those through the golden and clear hours;
--   * the night blend is a pure function of the clock hour: darker, calmer and more mirror-like at night, the
--     sunrise and sunset glow and the blue hour between, every value inside its bounds, no jump, the same at the same
--     clock hour whatever the length of the day;
--   * the far painted sea sheet starts at the day colour (tools/bake/backdrop) and follows the water at night;
--   * the wet sand band at the waterline;
--   * the D7 lighting preset and the sky golden are untouched (World/SkyKeys still gives tests/golden/
--     sky_street_level.json at every keyed hour; the water look writes no Lighting value).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local WaterLook = require("@shared/World/WaterLook")
local SkyKeys = require("@shared/World/SkyKeys")
local Clock = require("@shared/Time/Clock")
local DayCurve = require("@shared/Time/DayCurve")
local BackdropTerrain = require("@worldgen/BackdropTerrain")
local WaterView = require("@client/World/WaterView")

return function(t)
	t.test("the server's boot values are the design's day values", function()
		local D = WaterLook.DAY
		t.eq(D.color, "2f6667")
		t.near(D.transparency, 0.45, 1e-12)
		t.near(D.reflectance, 0.45, 1e-12)
		t.near(D.waveSize, 0.08, 1e-12)
		t.near(D.waveSpeed, 9, 1e-12)
		t.eq(BackdropTerrain.WATER, D, "WorldGen/BackdropTerrain sets WaterLook.DAY")
		-- the engine check holds the same transparency (tests/engine/Backdrop)
		local engine = fs.readFile("tests/engine/Backdrop.luau")
		t.truthy(string.find(engine, "WaterTransparency - 0.45", 1, true) ~= nil, "engine check on the day value")
	end)

	t.test("by day (golden and clear hours) the look is the day values exactly", function()
		local day = WaterLook.hex(WaterLook.DAY.color)
		for h = 6.75, 18.25, 0.25 do
			local s = WaterLook.stateAt(h)
			t.deepEq(s.color, day, `colour at {h}`)
			t.near(s.transparency, 0.45, 1e-12)
			t.near(s.reflectance, 0.45, 1e-12)
			t.near(s.waveSize, 0.08, 1e-12)
			t.near(s.waveSpeed, 9, 1e-12)
		end
	end)

	t.test("the design's keys: sunrise and sunset, blue hour, deep night", function()
		local function is(h: number, c: string, tr: number, re: number, ws: number, sp: number)
			local s = WaterLook.stateAt(h)
			t.deepEq(s.color, WaterLook.hex(c), `colour at {h}`)
			t.near(s.transparency, tr, 1e-12, `transparency at {h}`)
			t.near(s.reflectance, re, 1e-12, `reflectance at {h}`)
			t.near(s.waveSize, ws, 1e-12, `wave size at {h}`)
			t.near(s.waveSpeed, sp, 1e-12, `wave speed at {h}`)
		end
		is(5.75, "3a6061", 0.40, 0.55, 0.08, 8) -- sunrise (DayCurve 05:00-06:30)
		is(19.1, "3a6061", 0.40, 0.55, 0.08, 8) -- sunset (18:30-19:45)
		is(20.1, "27474f", 0.35, 0.55, 0.06, 6) -- blue hour (19:45-20:30)
		for _, h in { 21.0, 22.5, 0.0, 2.0, 4.0 } do
			is(h, "1b313b", 0.25, 0.60, 0.05, 5) -- deep night
		end
		-- every key sits inside the DayCurve segment it is named for
		local segOf: { [string]: string } =
			{ sunrise = "sunrise", sunset = "sunset", blue = "blue", night = "night", dawnBlue = "night" }
		for _, k in WaterLook.KEYS do
			local want = segOf[k.name]
			if want then
				t.eq(DayCurve.segmentAt(DayCurve.dayFracAt(k.hour)), want, `key {k.name} at {k.hour}`)
			end
		end
	end)

	t.test("night blend: bounds, no jumps, darker, calmer and more mirror-like than day", function()
		local B = WaterLook.BOUNDS
		local lo, hi = { 255, 255, 255 }, { 0, 0, 0 }
		for _, k in WaterLook.KEYS do
			for ch = 1, 3 do
				lo[ch] = math.min(lo[ch], k.look.color[ch])
				hi[ch] = math.max(hi[ch], k.look.color[ch])
			end
		end
		local prev = WaterLook.stateAt(0)
		local step = 0.01
		for i = 1, 2400 do
			local h = i * step
			local s = WaterLook.stateAt(h)
			t.truthy(s.transparency >= B.transparency[1] - 1e-9 and s.transparency <= B.transparency[2] + 1e-9)
			t.truthy(s.reflectance >= B.reflectance[1] - 1e-9 and s.reflectance <= B.reflectance[2] + 1e-9)
			t.truthy(s.waveSize >= B.waveSize[1] - 1e-9 and s.waveSize <= B.waveSize[2] + 1e-9)
			t.truthy(s.waveSpeed >= B.waveSpeed[1] - 1e-9 and s.waveSpeed <= B.waveSpeed[2] + 1e-9)
			for ch = 1, 3 do
				t.truthy(s.color[ch] >= lo[ch] - 1e-9 and s.color[ch] <= hi[ch] + 1e-9, `colour {ch} at {h}`)
				t.truthy(math.abs(s.color[ch] - prev.color[ch]) < 1.5, `colour jump at {h}`)
			end
			t.truthy(math.abs(s.transparency - prev.transparency) < 0.01, `transparency jump at {h}`)
			t.truthy(math.abs(s.waveSpeed - prev.waveSpeed) < 0.1, `wave speed jump at {h}`)
			prev = s
		end
		local day, night = WaterLook.stateAt(12), WaterLook.stateAt(1)
		t.truthy(WaterLook.luminance(night.color) < 0.6 * WaterLook.luminance(day.color), "darker at night")
		t.truthy(night.waveSize < day.waveSize and night.waveSpeed < day.waveSpeed, "calmer at night")
		t.truthy(night.reflectance > day.reflectance, "more mirror-like at night")
		t.truthy(night.transparency < day.transparency, "the night water is not see-through")
		-- wraps at midnight
		t.deepEq(WaterLook.stateAt(24.5), WaterLook.stateAt(0.5))
		t.deepEq(WaterLook.stateAt(-1), WaterLook.stateAt(23))
	end)

	t.test(
		"keyed to the clock hour, never to real seconds: the same look at the same hour for any day length",
		function()
			for _, frac in { 0.05, 0.31, 0.62, 0.79, 0.86, 0.93 } do
				local looks = {}
				for _, perDay in { 720, 1014, 2000 } do
					local c = Clock.new({
						serverTime = function(): number
							return 0
						end,
						base = (3 + frac) * perDay,
						realSecondsPerDay = perDay,
					})
					table.insert(looks, WaterLook.stateAt(c:game().hour))
				end
				t.deepEq(looks[1], looks[2], `at day fraction {frac}`)
				t.deepEq(looks[2], looks[3], `at day fraction {frac}`)
			end
			-- WaterView writes on its slow tick only (a game hour is ~42 real seconds), and skips a write that changes
			-- nothing visible
			t.truthy(WaterView.TICK >= 1 and WaterView.TICK <= 5, "a slow tick")
			local a = WaterLook.stateAt(12)
			t.falsy(WaterView.differs(a, WaterLook.stateAt(12)), "no write by day")
			t.truthy(WaterView.differs(a, WaterLook.stateAt(20)), "a write at dusk")
			t.truthy(WaterView.differs(nil, a), "the first write")
			-- WaterView sets terrain water only: no Lighting
			local src = fs.readFile("src/client/World/WaterView.luau")
			t.truthy(string.find(src, "Lighting", 1, true) == nil, "WaterView touches no Lighting")
		end
	)

	t.test("the far painted sea: the day colour at its near edge, following the water at night", function()
		t.eq(WaterLook.SHEET.color, WaterLook.DAY.color)
		t.truthy(WaterLook.SHEET.reflectance > 0.28 and WaterLook.SHEET.reflectance < 0.45, "sheet reflectance")
		local out = "build/test_water_look_backdrop.rbxm"
		local res = process.exec(
			"lune",
			{ "run", "tools/bake/backdrop.luau", "--out", out, "--report", "build/test_water_look_backdrop.json" }
		)
		t.truthy(res.ok, res.stderr)
		local root = roblox.deserializeModel(fs.readFile(out))[1]
		local ocean = root:FindFirstChild("Ocean")
		t.truthy(ocean ~= nil, "Backdrop.Ocean")
		local near = WaterLook.hex(WaterLook.SHEET.color)
		local mid = WaterLook.hex("36696f") -- tools/bake/backdrop MID_SEA
		local checked = 0
		for _, d in (ocean :: any):GetDescendants() do
			if d:IsA("BasePart") and d.Name == "Sea" then
				t.near(d.Reflectance, WaterLook.SHEET.reflectance, 1e-6, "sheet reflectance")
				local z = d.CFrame.Position.Z
				local f = math.clamp((z - 1490) / 6000, 0, 1)
				if z - 1490 < 6000 then
					for ch, v in { d.Color.R, d.Color.G, d.Color.B } do
						local want = near[ch] + (mid[ch] - near[ch]) * f
						t.truthy(math.abs(v * 255 - want) < 1.01, `Sea tile at z {z} channel {ch}: {v * 255} vs {want}`)
					end
					checked += 1
				end
			end
		end
		t.truthy(checked >= 4, `{checked} near sea tiles`)
		fs.removeFile(out)
		fs.removeFile("build/test_water_look_backdrop.json")
		-- WaterView: by day every tile as baked; at night the near ones darken with the water, the far haze does not
		local baked = { 47, 102, 103 }
		t.deepEq(WaterView.sheetColour(baked, 1500, WaterLook.sheetTint(12)), baked)
		local nightTint = WaterLook.sheetTint(1)
		local nearNight = WaterView.sheetColour(baked, 1490, nightTint)
		for ch = 1, 3 do
			t.near(nearNight[ch], WaterLook.stateAt(1).color[ch], 1e-9, "the near sheet takes the night water colour")
		end
		t.deepEq(WaterView.sheetColour(baked, 1490 + WaterView.SHEET_REACH + 1, nightTint), baked, "far haze kept")
	end)

	t.test("wet sand at the waterline", function()
		t.truthy(BackdropTerrain.isWetSand(0), "at the water's edge")
		t.truthy(BackdropTerrain.isWetSand(0.6), "just above")
		t.truthy(BackdropTerrain.isWetSand(-2), "in the shallows")
		t.falsy(BackdropTerrain.isWetSand(2.33), "the dry beach the engine check probes stays Sand")
		t.falsy(BackdropTerrain.isWetSand(-13), "the sea floor stays Sand")
	end)

	t.test("the D7 lighting preset and the sky golden are untouched", function()
		local golden = serde.decode("json", fs.readFile("tests/golden/sky_street_level.json"))
		t.truthy(#golden > 0, "golden rows")
		for _, g in golden do
			local h = g.hour :: number
			local s = SkyKeys.stateAt(h) :: any
			t.near(SkyKeys.clockTimeAt(h), g.clockTime, 1e-12, `clockTime at {h}`)
			for k, v in g do
				if k ~= "hour" and k ~= "clockTime" then
					if type(v) == "table" then
						for ch = 1, 3 do
							t.near(s[k][ch], v[ch], 1e-9, `{k}[{ch}] at {h}`)
						end
					else
						t.near(s[k], v, 1e-9, `{k} at {h}`)
					end
				end
			end
		end
		-- the water look lives in its own module: neither SkyKeys nor LightingPreset knows about water
		for _, p in { "src/shared/World/SkyKeys.luau", "src/shared/World/LightingPreset.luau" } do
			t.truthy(string.find(fs.readFile(p), "WaterLook", 1, true) == nil, p)
		end
	end)
end
