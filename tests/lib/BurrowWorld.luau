--!strict
-- tests/lib/BurrowWorld: the gopher burrows (Shared/World/BurrowLayout) as tests/lib/BakedWorld sees them, for the specs
-- that drive the real SquirrelMotor through them: the bake itself (tools/bake/burrows/Build: the lining parts the body
-- and the camera meet) and, as a TerrainCarve folder, a box round each of the layout's carves (BakedWorld lowers the
-- terrain inside them, as Server/World/BurrowService clears it at boot). The ground is Shared/World/Height with the
-- game's terrain extensions: configure it round the code that reads it (withGround: the specs' tests run after their
-- files have registered them, so a file-level configure would be put back too soon).
-- Interface: build(layout?) -> (World, model); withGround(fn) (fn run with Height configured as the game has it, put back
--   after); art() -> data/art/burrow_modules.json
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Data = require("@shared/Data")
local Height = require("@shared/World/Height")
local BurrowLayout = require("@shared/World/BurrowLayout")
local BakedWorld = require("@tests/lib/BakedWorld")
local Build = require("../../tools/bake/burrows/Build")

local BurrowWorld = {}

function BurrowWorld.art(): any
	return serde.decode("json", fs.readFile("data/art/burrow_modules.json"))
end

function BurrowWorld.withGround(fn: () -> ())
	local saved = Height.configured()
	Height.configure(Data.default():module("TerrainExtensions"))
	local ok, err = pcall(fn)
	Height.configure(saved)
	if not ok then
		error(err, 0)
	end
end

function BurrowWorld.build(layout: any?): (BakedWorld.World, any)
	local l = layout or BurrowLayout.default()
	local model = Build.build(roblox, l, BurrowWorld.art())
	local carve = roblox.Instance.new("Folder")
	carve.Name = "TerrainCarve"
	local n = 0
	for _, b in (l :: any).carves do
		-- the oriented box in slices a stud long along its length, each as the level box round it (a sloped run's
		-- slices step down with it)
		local cf = Build.cframe(roblox, b.cf)
		local hx, hy, hz = b.size[1] / 2, b.size[2] / 2, b.size[3] / 2
		local slices = math.max(1, math.ceil(b.size[3]))
		for k = 0, slices - 1 do
			local za, zb = -hz + 2 * hz * k / slices, -hz + 2 * hz * (k + 1) / slices
			local x0, x1, y0, y1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, lz in { za, zb } do
						local p = cf:PointToWorldSpace(roblox.Vector3.new(sx * hx, sy * hy, lz))
						x0, x1 = math.min(x0, p.X), math.max(x1, p.X)
						y0, y1 = math.min(y0, p.Y), math.max(y1, p.Y)
						z0, z1 = math.min(z0, p.Z), math.max(z1, p.Z)
					end
				end
			end
			n += 1
			local p = roblox.Instance.new("Part")
			p.Name = `Carve{n}`
			p.Anchored = true
			p.Size = roblox.Vector3.new(x1 - x0, y1 - y0, z1 - z0)
			p.CFrame = roblox.CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
			p.Parent = carve
		end
	end
	carve.Parent = model
	return BakedWorld.fromModel(model), model
end

return BurrowWorld
