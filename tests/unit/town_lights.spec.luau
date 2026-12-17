--!strict
-- Client/Render/TownLights: night lighting for the baked buildings. The state follows the street-lamp
-- level with hysteresis (dusk never flickers); fixtures stay lit by day and glow at night; tagged home
-- windows are glass by day and warm at night; day restores exactly what was baked. Run against a real
-- lot Model built by the Lune bake.
local roblox = require("@lune/roblox")
local Bake = require("@worldgen/Bake")
local Factory = require("@worldgen/Factory")
local Greybox = require("@worldgen/Builders/Greybox")
local TownLights = require("@client/Render/TownLights")

return function(t)
	t.test("hysteresis: night begins above 0.35 and ends below 0.25; in between nothing changes", function()
		t.eq(TownLights.next(false, 0), false)
		t.eq(TownLights.next(false, 0.3), false)
		t.eq(TownLights.next(false, 0.35), false)
		t.eq(TownLights.next(false, 0.36), true)
		t.eq(TownLights.next(true, 0.3), true)
		t.eq(TownLights.next(true, 0.25), true)
		t.eq(TownLights.next(true, 0.24), false)
		-- a level wobbling round either threshold switches once, not every frame
		local night, flips = false, 0
		for i = 0, 400 do
			local level = 0.30 + 0.04 * math.sin(i * 0.7) + i * 0.0005
			local now = TownLights.next(night, level)
			if now ~= night then
				flips += 1
				night = now
			end
		end
		t.eq(night, true)
		t.eq(flips, 1)
	end)

	t.test("look: fixtures are lit by day and glow at night; windows are glass by day, warm at night", function()
		local day, dark = TownLights.look(false, "fixture"), TownLights.look(true, "fixture")
		t.eq(day.neon, false)
		t.eq(day.scale, 1) -- the baked brightness: a room is never black
		t.eq(dark.neon, true)
		t.truthy(dark.scale > 1 and dark.scale <= 1.5, "a little brighter at night")
		t.eq(dark.warm, false)
		t.eq(TownLights.look(false, "window").neon, false)
		t.eq(TownLights.look(false, "window").warm, false)
		t.eq(TownLights.look(true, "window").neon, true)
		t.eq(TownLights.look(true, "window").warm, true)
	end)

	t.test("a baked house: every tagged part is found, lit for the night and restored by day", function()
		local factory = Factory.new({
			Instance = roblox.Instance,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			UDim2 = roblox.UDim2,
			ColorSequence = roblox.ColorSequence,
		})
		local env = { Enum = roblox.Enum, Color3 = roblox.Color3 }
		local seen = 0
		for _, p in Bake.plans(Bake.data()) do
			if p.id == "core_house_3_blue_cottage" or p.id == "quay_bldg_w_00" or p.id == "hospital_main" then
				seen += 1
				local model = Greybox.build(p, factory)
				local entries = TownLights.gather(model)
				t.eq(#entries, model:GetAttribute("NightLights"), p.id)
				local fixtures, windows = 0, 0
				for _, e in entries do
					if e.kind == "fixture" then
						fixtures += 1
						t.truthy(e.light ~= nil and e.brightness > 0.5, e.part.Name)
						t.eq(e.light.Enabled, true)
					else
						windows += 1
						t.eq(e.material, roblox.Enum.Material.Glass, e.part.Name)
					end
				end
				-- (a fitted-out building's room lights are in its streamed inside, owner D44: InsideLights)
				t.eq(fixtures, model:GetAttribute("RoomLights") or 0, p.id)
				if p.id ~= "hospital_main" then
					t.truthy(windows >= 4, `{p.id}: {windows} windows glow`)
				end
				for _, e in entries do
					TownLights.apply(e, true, env)
					t.eq(e.part.Material, roblox.Enum.Material.Neon, e.part.Name)
					if e.kind == "window" then
						t.near(e.part.Color.R * 255, 255, 0.6)
						t.near(e.part.Color.B * 255, 152, 0.6)
					else
						t.near(e.light.Brightness, e.brightness * 1.25, 1e-5)
						t.eq(e.light.Enabled, true)
					end
				end
				for _, e in entries do
					TownLights.apply(e, false, env)
					t.eq(e.part.Material, e.material, e.part.Name)
					t.eq(e.part.Color, e.color, e.part.Name)
					if e.light then
						t.near(e.light.Brightness, e.brightness, 1e-6)
					end
				end
			end
		end
		t.eq(seen, 3)
	end)
	t.test(
		"states: a fixture is dim at night with its room's lights off, lit as baked by day; fades end exactly",
		function()
			t.eq(TownLights.want(true, false, "window"), TownLights.LIT)
			t.eq(TownLights.want(false, true, "window"), TownLights.BAKED)
			t.eq(TownLights.want(false, true, "fixture"), TownLights.DARK)
			t.eq(TownLights.want(false, false, "fixture"), TownLights.BAKED)
			local dim = TownLights.look(TownLights.DARK, "fixture")
			t.eq(dim.neon, false)
			t.truthy(dim.scale > 0.1 and dim.scale < 0.6, "dim, never black")
			-- a fade: the window's glow rises from a dim warm and its glass comes back only after the fall
			local tweens, later = {}, {}
			local env = {
				Enum = roblox.Enum,
				Color3 = roblox.Color3,
				tween = function(inst, props, secs)
					table.insert(tweens, { inst = inst, props = props, secs = secs })
				end,
				after = function(secs, fn)
					table.insert(later, fn)
				end,
			}
			local part = roblox.Instance.new("Part")
			part.Material = roblox.Enum.Material.Glass
			local glass = part.Color
			local e: any = {
				part = part,
				kind = "window",
				material = part.Material,
				color = glass,
				brightness = 0,
				group = "EN1",
				state = 0,
				ver = 0,
			}
			TownLights.apply(e, TownLights.LIT, env, true)
			t.eq(part.Material, roblox.Enum.Material.Neon)
			t.near(part.Color.R * 255, TownLights.WINDOW_DIM[1], 0.6)
			t.eq(#tweens, 1)
			t.near(tweens[1].props.Color.R * 255, TownLights.WINDOW[1], 0.6)
			TownLights.apply(e, TownLights.BAKED, env, true)
			t.eq(part.Material, roblox.Enum.Material.Neon, "still glowing while it fades")
			t.eq(#later, 1)
			later[1]()
			t.eq(part.Material, roblox.Enum.Material.Glass)
			t.eq(part.Color, glass)
			-- switched back on before the fall ended: the late restore leaves it lit
			TownLights.apply(e, TownLights.LIT, env, true)
			TownLights.apply(e, TownLights.BAKED, env, true)
			TownLights.apply(e, TownLights.LIT, env, true)
			later[#later]()
			t.eq(part.Material, roblox.Enum.Material.Neon)
		end
	)

	t.test("groups: a window's storey from its name, its quarter about the lot's centre", function()
		t.eq(TownLights.groupKey("WinF2_3", 4, -6), "EN2")
		t.eq(TownLights.groupKey("WinB1_1", -4, 6), "WS1")
		t.eq(TownLights.groupKey("Shade_living", -4, -6, 1), "WN1")
		t.eq(TownLights.groupKey("Shade_living", 4, 6), "ES1")
	end)
end
