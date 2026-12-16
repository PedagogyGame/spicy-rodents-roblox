--!strict
-- Server/Rides/BalloonService on a fake engine against Shared/Rides/Balloon's timetable (owner D48): the posts, a
-- rider's whole leg, every refusal with words, the rate limit, the wallet's charge and its money back, stepping off,
-- players leaving landed and in the air, the second balloon, a soak with nothing left behind. The cases live in
-- tests/isolated/balloon_service.luau and run in their own Lune process (tests/lib/Isolated says why); each one is
-- reported here as its own test.
local Isolated = require("@tests/lib/Isolated")

return function(t)
	Isolated.register(t, "tests/isolated/balloon_service")
end
