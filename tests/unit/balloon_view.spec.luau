--!strict
-- Client/Rides/BalloonView on a fake engine (owner D48): two balloons drawn from the shared clock in one move a
-- frame, each place on the server's socket, the burner, riders standing facing the front, the birds only for this
-- player's rider (one flock at most), far balloons out of the world, the station prompts, the words. The cases live
-- in tests/isolated/balloon_view.luau and run in their own Lune process (tests/lib/Isolated says why); each one is
-- reported here as its own test.
local Isolated = require("@tests/lib/Isolated")

return function(t)
	Isolated.register(t, "tests/isolated/balloon_view")
end
