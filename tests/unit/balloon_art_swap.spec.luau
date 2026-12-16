--!strict
-- Server/Assets/BalloonArt on a fake engine (owner D48; the brief: "Apply each piece's collision"): the uploaded
-- Model's parts take the baked ones' places, attributes and children (the flame's Glow), the flame stays Neon, each
-- piece's collision is applied (a template collides with nothing; a tree's trunk collides and its stand-in collider
-- goes), and the balloon's template is marked ArtSwapped for the clients. The cases live in
-- tests/isolated/balloon_art_swap.luau and run in their own Lune process (tests/lib/Isolated).
local Isolated = require("@tests/lib/Isolated")

return function(t)
	Isolated.register(t, "tests/isolated/balloon_art_swap")
end
