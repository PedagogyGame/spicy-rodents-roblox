--!strict
-- Owner D56: the hero body's paws kept on the ground as the live client draws them (Client/Animation/FootGuard): the
-- decision (sunk past 0.12 st, floating past 0.25, hysteresis), the clamp (a stud), the easing (in and back out to 0),
-- the contact (the two lowest toes, the lowest over a stride), where it is on (the ground only), and the driver's
-- wiring (a no-op where the drawn pose cannot be read, the correction added to the Root bone's offset).
local fs = require("@lune/fs")
local FootGuard = require("@client/Animation/FootGuard")

local C = FootGuard.C

-- run a body whose toes are drawn `sink` st off the ground (negative: under it) without any correction, `seconds`
-- long at 60 fps, measured every C.every as the driver does (the toes read with the correction then applied)
local function play(st: FootGuard.State, sink: number, seconds: number, t0: number?): number
	local t = t0 or 0
	local nextAt = t
	local stop = t + seconds
	while t < stop do
		if t >= nextAt then
			nextAt = t + C.every
			local drawn = sink + st.offset
			FootGuard.sample(st, { drawn, drawn + 0.01, drawn + 0.2, drawn + 0.3 }, true, t)
		end
		FootGuard.ease(st, 1 / 60)
		t += 1 / 60
	end
	return t
end

return function(t)
	t.test("the decision: sunk past 0.12 or floating past 0.25 corrects, held on to half of those", function()
		t.eq(select(1, FootGuard.decide(-0.05, false)), 0, "a paw a little in the grass is left")
		t.eq(select(1, FootGuard.decide(0.2, false)), 0, "a little over it too")
		local target, on = FootGuard.decide(-0.68, false)
		t.near(target, 0.68, 1e-9, "the owner's lawn: raised by what it sank")
		t.eq(on, true)
		target, on = FootGuard.decide(0.4, false)
		t.near(target, -0.4, 1e-9, "floating: lowered")
		-- hysteresis: on at -0.13, still on at -0.07, off at -0.05
		t.eq(select(2, FootGuard.decide(-0.13, false)), true)
		t.eq(select(2, FootGuard.decide(-0.07, true)), true)
		t.eq(select(2, FootGuard.decide(-0.07, false)), false)
		t.eq(select(2, FootGuard.decide(-0.05, true)), false)
		-- the clamp: never more than a stud either way
		t.eq(select(1, FootGuard.decide(-3, false)), C.clamp)
		t.eq(select(1, FootGuard.decide(5, false)), -C.clamp)
	end)

	t.test("the contact: the mean of the two lowest toes", function()
		t.eq(FootGuard.contact({}), nil)
		t.near(FootGuard.contact({ 0.3 }) :: number, 0.3, 1e-9)
		t.near(FootGuard.contact({ 0.5, -0.6, 0.1, -0.7 }) :: number, -0.65, 1e-9)
		t.near(FootGuard.contact({ 0, 0, 0.4, 0.4 }) :: number, 0, 1e-9, "a paw raised to wash does not count")
	end)

	t.test("a body drawn 0.68 under the lawn is eased up onto it, and eased back once it is not needed", function()
		local st = FootGuard.new()
		local t1 = play(st, -0.68, 3)
		t.near(st.offset, 0.68, 0.02, "raised by what it sank, within a couple of seconds")
		t.near(st.raw :: number, -0.675, 1e-6, "the measure (the two lowest toes) without the correction")
		t.near(st.most, 0.675, 1e-6)
		-- the first frames ease, never jump
		local fresh = FootGuard.new()
		for i = 0, 6 do
			FootGuard.sample(fresh, { -0.68, -0.68 }, true, i * C.every)
		end
		t.eq(fresh.offset, 0, "nothing until a whole window was measured")
		local first = FootGuard.ease(fresh, 1 / 60)
		t.truthy(first > 0 and first < 0.1, `the first frame moves {first}`)
		-- the cause goes: the paws are back on the ground without it, and the correction goes to 0
		play(st, 0, 3, t1 + C.window + 0.1)
		t.eq(st.offset, 0, "back to nothing")
		t.eq(st.active, false)
	end)

	t.test("a stride: the lowest over the window is the planted paw (no correction for a run's lifted paws)", function()
		local st = FootGuard.new()
		local t0 = 0
		for i = 0, 60 do
			-- every paw off the ground for a third of the stride (a gallop's flight), planted the rest
			local lift = if i % 3 == 0 then 0.45 else 0.0
			FootGuard.sample(st, { lift, lift + 0.05, lift + 0.3, lift + 0.35 }, true, t0 + i * C.every)
			FootGuard.ease(st, C.every)
		end
		t.eq(st.target, 0)
		t.eq(st.offset, 0)
	end)

	t.test("off the ground (a wire, a branch, a trunk, a hollow, wading, seated, in the air) it lets go", function()
		t.eq(FootGuard.eligible("ground", "ground", false, false), true)
		t.eq(FootGuard.eligible("ground", nil, false, false), true)
		for _, perch in { "wire", "branch", "roof", "trunk", "hollow" } do
			t.eq(FootGuard.eligible("ground", perch, false, false), false, perch)
		end
		for _, mode in { "rail", "trunk", "air" } do
			t.eq(FootGuard.eligible(mode, nil, false, false), false, mode)
		end
		t.eq(FootGuard.eligible("ground", nil, true, false), false, "wading")
		t.eq(FootGuard.eligible("ground", nil, false, true), false, "seated or posed")
		local st = FootGuard.new()
		play(st, -0.68, 3)
		FootGuard.sample(st, nil, false, 10)
		t.eq(st.target, 0)
		for _ = 1, 240 do
			FootGuard.ease(st, 1 / 60)
		end
		t.eq(st.offset, 0, "decayed away")
	end)

	t.test("the warning says what was measured and what is done", function()
		local st = FootGuard.new()
		play(st, -0.68, 3)
		local line = FootGuard.warnLine("squirrel_7", st, "held here")
		t.truthy(string.find(line, "0.675 st under the ground; raising the drawn body by 0.675", 1, true) ~= nil, line)
		t.truthy(string.find(line, "(held here)", 1, true) ~= nil, line)
	end)

	t.test(
		"the driver: measured from the drawn bones, a no-op without them, added to the Root bone's offset",
		function()
			local src = fs.readFile("src/client/Animation/AnimationDriver.luau")
			t.truthy(string.find(src, "return bone.TransformedWorldCFrame", 1, true) ~= nil, "the drawn pose")
			t.truthy(string.find(src, "g.disabled = true -- (no drawn pose to read here)", 1, true) ~= nil, "a no-op")
			t.truthy(string.find(src, "applyOffset(e, e.fix + guarded)", 1, true) ~= nil, "a held body")
			t.truthy(string.find(src, "off += e.fix + guarded", 1, true) ~= nil, "a body not held here")
			t.truthy(string.find(src, "warn(\n\t\t\t\tFootGuard.warnLine(", 1, true) ~= nil, "warned")
			t.truthy(string.find(src, "g.warned = true", 1, true) ~= nil, "once per body")
			local main = fs.readFile("src/client/Main.client.luau")
			t.truthy(string.find(main, "groundAt = world.groundAt", 1, true) ~= nil, "the motor's own ground")
			local readout = fs.readFile("src/client/UI/LawnReadout.luau")
			t.truthy(string.find(readout, "FootGuard.of(b)", 1, true) ~= nil, "on the owner's readout")
		end
	)
end
