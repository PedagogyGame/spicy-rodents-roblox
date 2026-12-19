--!strict
-- D56, the lead's question: did D55's narrow-perch idle (the Idle clip held on its first frame, the paws drawn in onto
-- a line) misfire on open ground and tuck a squirrel's paws under a low, flat body on the lawns? Through the client's
-- own pipeline (tools/ground/lib/IdleProbe: the real motor and controller context for the held squirrel, the animation
-- driver's lookup for any other, the Liveliness/Idle/Creep layers on the built rig): on lawns, yards' painted ground,
-- under wires, beside fences and on the grass at a kerb a pausing squirrel pauses as on pavement, and no idle layer
-- lowers the body (the hips stay over 0.55 studs, the toes on the ground) in any context, narrow or not. And a body on
-- the lawn over a burrow's or a drain's tunnel is not taken to be in it (ClientWorld.PERCH.tunnelAbove).
local Height = require("@shared/World/Height")
local Idle = require("@client/Animation/Idle")
local ClientWorld = require("@client/World/ClientWorld")
local Measure = require("../../tools/ground/lib/Measure")
local IdleProbe = require("../../tools/ground/lib/IdleProbe")
local Places = require("../../tools/ground/lib/IdlePlaces")

return function(t)
	Height.configure(require("../../generated/TerrainExtensions") :: any)
	local w = Measure.world()
	local pave = Measure.pavement()
	local probe = IdleProbe.world(Places.groundAt(w, pave))

	t.test("pausing on open ground: the ground's context, never a narrow perch's, held or not", function()
		local places = Places.build(w, pave, probe, 50)
		for _, cat in Places.CATEGORIES do
			local list = places[cat]
			if list == nil or #list == 0 then
				continue
			end
			local ground = 0
			for _, p in list do
				local wh = IdleProbe.where(probe, p.x, p.z, p.yaw)
				-- (a body that walked onto a trunk or into a burrow's mouth is on that route: its own context)
				if wh.heldRoute == nil then
					t.eq(wh.heldPerch, "ground", `{cat}: the held squirrel at {p.x}, {p.z}`)
					ground += 1
				end
				local narrow = Idle.NARROW[wh.otherPerch or "ground"] or 0
				t.truthy(narrow < 0.5, `{cat}: another body at {p.x}, {p.z} pauses as on a {wh.otherPerch}`)
			end
			print(`      {cat}: {ground} of {#list} held on the ground`)
			t.truthy(ground >= #list * 0.9, `{cat}: {ground} of {#list}`)
		end
	end)

	t.test("no idle layer lowers the body or folds the paws away, narrow or not", function()
		for _, rig in { "squirrel", "rodent" } do
			local ground = IdleProbe.pause("ground", rig, 11, 2)
			for _, ctx in { "ground", "hollow", "stalk", "branch", "roof", "wire" } do
				local b = IdleProbe.pause(ctx, rig, 11, 2)
				t.truthy(b.hipsMin >= 0.55, `{rig} {ctx}: hips {b.hipsMin} over the feet`)
				t.truthy(b.chestMin >= 0.55, `{rig} {ctx}: chest {b.chestMin}`)
				t.truthy(b.toeMin >= -0.03, `{rig} {ctx}: a toe {b.toeMin} under the feet point`)
				t.truthy(b.hipsMin >= ground.hipsMin - 0.02, `{rig} {ctx}: no lower than on the ground`)
				if (Idle.NARROW[ctx] or 0) < 0.5 then
					t.truthy(b.spreadMin >= 0.15, `{rig} {ctx}: paws drawn in to {b.spreadMin}`)
				end
			end
		end
	end)

	t.test("a tunnel claims a body on its line, not one on the ground over it", function()
		local reg = probe.rail.registry
		local checked = 0
		for _, r in reg:all() do
			if r.kind == "tunnel" and checked < 20 then
				local p = reg:pointAt(r, 0.5)
				t.eq(ClientWorld.perchOn(probe.rail, nil, p.x, p.y + 0.05, p.z), "tunnel", `on tunnel {r.id}`)
				t.eq(ClientWorld.perchOn(probe.rail, nil, p.x, p.y + 1.2, p.z), nil, `1.2 st over tunnel {r.id}`)
				checked += 1
			end
		end
		t.truthy(checked > 5, `{checked} tunnels`)
	end)
end
