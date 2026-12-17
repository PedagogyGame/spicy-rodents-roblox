--!strict
-- Server/Rides/TramService on a fake engine with a stub trolley (owner D52): the stops' prompts, boarding only at a
-- stop, every refusal with words, riding along, getting off only at a stop (prompt or jump key), players leaving
-- mid-route (held to the next stop), destroyed bodies, refusal/guardInteract, stop(). The cases live in
-- tests/isolated/tram_service.luau and run in their own Lune process (tests/lib/Isolated says why).
local Isolated = require("@tests/lib/Isolated")

return function(t)
	Isolated.register(t, "tests/isolated/tram_service")
end
