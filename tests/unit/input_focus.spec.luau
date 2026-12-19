--!strict
-- Owner D56 (C4): a key held when the window loses focus, or when the Roblox menu or the game's menu opens, never had
-- its release reach the game, so a Ctrl held then kept the squirrel stalking (kin.stalk) and a W kept it running.
-- Client/Input/InputMap's KeyState: a blur lets every held key go, and a key the keyboard poll still reports down is not
-- believed until it is pressed or released again; the sampler blurs on WindowFocusReleased and GuiService.MenuOpened,
-- and UI/PlayMenu releases every sampler as it opens.
local fs = require("@lune/fs")
local InputMap = require("@client/Input/InputMap")

return function(t)
	t.test("a press is held until its release", function()
		local ks = InputMap.keyState()
		t.eq(InputMap.keyDown(ks, "LeftControl", false), false)
		InputMap.keyBegan(ks, "LeftControl")
		t.eq(InputMap.keyDown(ks, "LeftControl", false), true, "held from the press, whatever the poll says")
		InputMap.keyEnded(ks, "LeftControl")
		t.eq(InputMap.keyDown(ks, "LeftControl", false), false)
		-- (a key pressed while the game took it, or before the sampler started: the poll alone)
		t.eq(InputMap.keyDown(ks, "W", true), true)
	end)

	t.test("focus lost: a held key is let go, and a poll stuck on it is not believed", function()
		local ks = InputMap.keyState()
		InputMap.keyBegan(ks, "LeftControl")
		InputMap.keyBegan(ks, "W")
		-- Alt+Tab with Ctrl and W down: the engine may go on reporting both down, and their releases never arrive
		InputMap.keyBlur(ks, { "LeftControl", "W" })
		t.eq(InputMap.keyDown(ks, "LeftControl", true), false, "no stalk after the blur")
		t.eq(InputMap.keyDown(ks, "W", true), false, "no running after the blur")
		-- a key that was not down at the blur still polls as before
		t.eq(InputMap.keyDown(ks, "LeftShift", true), true)
		-- pressed again: believed again (and released, gone)
		InputMap.keyBegan(ks, "LeftControl")
		t.eq(InputMap.keyDown(ks, "LeftControl", true), true)
		InputMap.keyEnded(ks, "LeftControl")
		t.eq(InputMap.keyDown(ks, "LeftControl", false), false)
		-- a release that does arrive late clears the doubt too: the poll is believed from then on
		InputMap.keyEnded(ks, "W")
		t.eq(InputMap.keyDown(ks, "W", true), true)
	end)

	t.test("the sampler blurs on focus loss and on either menu", function()
		local src = fs.readFile("src/client/Input/InputMap.luau")
		t.truthy(string.find(src, "WindowFocusReleased:Connect(blur)", 1, true) ~= nil, "focus lost")
		t.truthy(string.find(src, "MenuOpened:Connect(blur)", 1, true) ~= nil, "the Roblox menu")
		t.truthy(string.find(src, "release = function", 1, true) ~= nil, "Sampler:release")
		-- every held verb and the movement keys go through KeyState (no raw IsKeyDown left in the sampler's reads)
		local _, polls = string.gsub(src, "IsKeyDown%(", "")
		t.eq(polls, 1, "one poll, behind KeyState")
		local menu = fs.readFile("src/client/UI/PlayMenu.luau")
		t.truthy(string.find(menu, "InputMap.releaseAll()", 1, true) ~= nil, "the game's menu lets the keys go")
	end)
end
