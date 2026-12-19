--!strict
-- Owner D56: the lawn readout (Client/UI/LawnReadout), the place owner's view of every height that decides where the
-- held squirrel is drawn, and the server's held place it carries (Shared/Movement/MoveDiag.withHeld, sent by
-- Server/Boot/Game to the owner only, from MovementService.heldPlace, never the root).
local fs = require("@lune/fs")
local LawnReadout = require("@client/UI/LawnReadout")
local PlayMenu = require("@client/UI/PlayMenu")
local MoveDiag = require("@shared/Movement/MoveDiag")

local function has(lines: { string }, text: string): boolean
	for _, l in lines do
		if string.find(l, text, 1, true) then
			return true
		end
	end
	return false
end

return function(t)
	t.test("the text: every height, each over the terrain ray, and still or moving", function()
		local lines = LawnReadout.lines({
			rootY = 0.22,
			terrainY = 0,
			solidY = 0,
			groundY = 0,
			rootBoneY = -0.68,
			rootBoneOffset = -0.9,
			solesY = -0.66,
			meshY = -0.69,
			speed = 0,
			mode = "ground",
			heldY = -0.68,
			hip = 0.9,
		})
		local text = table.concat(lines, "\n")
		t.truthy(has(lines, "STILL / ground"), text)
		t.truthy(has(lines, "root Y      0.220  (+0.220)"), text)
		t.truthy(has(lines, "terrain ray 0.000"), text)
		t.truthy(has(lines, "Root bone   -0.680  (-0.680)   offset -0.900"), text)
		t.truthy(has(lines, "soles       -0.660  (-0.660)"), text)
		t.truthy(has(lines, "mesh box    -0.690  (-0.690)"), text)
		t.truthy(has(lines, "server held -0.680  (-0.680)"), text)
		t.truthy(has(lines, "want +0.900"), text)
		local moving = LawnReadout.lines({ rootY = 1, speed = 12.5 })
		t.truthy(has(moving, "MOVING 12.5 st/s"), table.concat(moving, "\n"))
		-- nothing known: dashes, no differences, and a body no controller here holds says so
		local bare = LawnReadout.lines({ rootY = 1 })
		t.truthy(has(bare, "terrain ray -"), table.concat(bare, "\n"))
		t.truthy(has(bare, "not held by this screen's controller"))
	end)

	t.test("the server's held place rides on the owner's copy of the report only", function()
		local report: any = { enforcing = false, seconds = 1, received = 20 }
		local mine: any = MoveDiag.withHeld(report, 10, -0.68, 20)
		t.eq(mine.held.y, -0.68)
		t.eq(mine.received, 20)
		t.eq(report.held, nil, "the shared report is not changed")
		t.eq((MoveDiag.withHeld(report, nil, nil, nil) :: any).held, nil)
		local game = fs.readFile("src/server/Boot/Game.luau")
		t.truthy(string.find(game, "MoveDiag.withHeld(report, hx, hy, hz)", 1, true) ~= nil, "sent with the held place")
		t.truthy(string.find(game, "hx, hy, hz = movement:heldPlace(actor.id)", 1, true) ~= nil, "from heldPlace")
	end)

	t.test("the owner's alone: started for the owner, toggled by /lawn or F7, in the owner's help", function()
		local src = fs.readFile("src/client/UI/LawnReadout.luau")
		t.truthy(string.find(src, "if not MoveDiagPanel.isOwner(player) then\n\t\treturn nil", 1, true) ~= nil)
		t.eq(LawnReadout.COMMAND, "/lawn")
		t.eq(LawnReadout.KEY, "F7")
		t.truthy(string.find(src, "cmd.PrimaryAlias = LawnReadout.COMMAND", 1, true) ~= nil)
		-- (off until asked)
		t.truthy(string.find(src, "gui.Enabled = false", 1, true) ~= nil)
		local main = fs.readFile("src/client/Main.client.luau")
		t.truthy(string.find(main, "pcall(LawnReadout.start", 1, true) ~= nil, "Main starts it")
		t.truthy(has(PlayMenu.helpLines("rodent", nil, true), LawnReadout.HELP), "the owner's help")
		t.falsy(has(PlayMenu.helpLines("rodent", nil, false), LawnReadout.HELP), "nobody else's")
		-- the markers are the client's own: nothing collides with them, no ray hits them
		t.truthy(string.find(src, "p.CanCollide = false\n\tp.CanQuery = false", 1, true) ~= nil)
	end)
end
