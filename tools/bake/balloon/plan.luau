--!strict
-- tools/bake/balloon/plan: the lowest clear cruise height of every leg of the balloon's loop (Shared/Rides/Balloon),
-- against the baked world and the balloon bake (tests/lib/BalloonClear; the same rule as
-- tests/unit/balloon_clearance.spec), rounded up to 10 studs. Prints them; Balloon.CRUISE is copied from here.
-- Usage (repo root, after the bakes): lune run tools/bake/balloon/plan.luau
local roblox = require("@lune/roblox")
local Balloon = require("@shared/Rides/Balloon")
local BalloonClear = require("@tests/lib/BalloonClear")
local Bake = require("./Bake")

local R = Balloon.ENVELOPE_RADIUS + 8 -- (the spec's H_MARGIN)
local V = 10 -- (the spec's V_MARGIN)

local folder = Bake.build(roblox)
local map = BalloonClear.new(folder)
local out = {}
for i = 1, #Balloon.STATIONS do
	local a, b = Balloon.STATIONS[i], Balloon.STATIONS[i % #Balloon.STATIONS + 1]
	local cruise = math.ceil((math.max(a.y, b.y) + 70) / 10) * 10
	while true do
		local cr = table.clone(Balloon.CRUISE)
		cr[i] = cruise
		local m = Balloon.build(nil, cr)
		Balloon.use(m)
		local leg = m.legs[i]
		local ok, worst = true, ""
		local tau = 0
		while tau <= leg.flight do
			local t = leg.liftOff + tau
			local x, y, z = Balloon.pose(1, t)
			local ha = math.sqrt((x - a.x) ^ 2 + (z - a.z) ^ 2)
			local hb = math.sqrt((x - b.x) ^ 2 + (z - b.z) ^ 2)
			if math.min(ha, hb) > 0.5 then
				local top, what = map:top(x, z, R)
				local g = map:ground(x, z, R)
				if top > y - V or g > y - V then
					ok, worst = false, `{what} at {math.floor(x)}, {math.floor(z)} (top {math.floor(math.max(top, g))})`
					break
				end
			end
			tau += 0.5
		end
		Balloon.use(nil)
		if ok then
			break
		end
		print(`  leg {i} at {cruise}: {worst}`)
		cruise += 10
	end
	out[i] = cruise
	print(`leg {i} {a.id} -> {b.id}: cruise {cruise}`)
end
print("CRUISE = { " .. table.concat(out, ", ") .. " }")
