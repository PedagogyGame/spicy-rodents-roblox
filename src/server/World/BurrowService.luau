--!strict
-- ServerScriptService.Server.World.BurrowService
-- The gopher burrows on the server (BRIEF_ADDENDUM D53). The tunnels are enclosed routes (Shared/World/BurrowLayout
-- over Shared/Routes/Enclosure; the motor runs them, as it runs the storm drains); this is what being down there means
-- to the rest of the town:
--   * The ground: start() lays the earth humps over the ramps that come up behind the mounds (FillBlock Grass, Sand on
--     the beach: BurrowLayout.humpBoxes) and then clears every bore and room (FillBlock Air: carveBoxes, oriented
--     boxes a stud wider than the owner's shells), so the art the clients draw is open inside. Boot/Game calls it
--     after the terrain is written (any later terrain write would fill the burrows again).
--   * Cover: a squirrel the layout says is in a burrow (BurrowLayout.contains) is out of AI/TownAI's threat grid
--     (TownAI.addCover, one cover among the drains' and any others): people do not see it there, the fox does not hunt
--     it. World/SewerService's mayBite and refuge read the same TownAI.covered, so a rodent in a burrow bites nobody
--     from it and rests there as in a drain.
--   * Let go underground: a body a player lets go of in a burrow is put at the nearest mouth of that network,
--     standing on the grass, facing out (surface), before the AI takes it.
--   * The owner's pieces and the gopher: loadArt loads each piece the bake's slots name, and the gopher rig the bake
--     names (Workspace.Burrows.GopherArt), once each into ReplicatedStorage.BurrowArt (World/SewerService.loadArt:
--     every part visual only); Client/World/BurrowArt and Client/World/GopherView draw copies.
-- Interface: new(opts) -> Service (installs the cover unless opts.cover is false); start(opts) -> Service (new, then
--   the ground unless opts.carve is false); dig(terrain, layout) -> (humps, carves); loadArt(root, into, insert?) ->
--   (loaded, failed); Service: :underground(id) -> space?; :surface(x, y, z) -> (x, y, z, yaw)?; :stop(); C
-- Studs and the HTML yaw (Brains/Common: 0 faces +z). Engine calls only in start and dig. No side effects on require.

local Import = require("../Import")
local BurrowLayout = Import.shared("World/BurrowLayout") :: typeof(require("../../shared/World/BurrowLayout"))
local SewerService = require("./SewerService")
local TownAI = require("../AI/TownAI")

type Layout = typeof(BurrowLayout.new((nil :: any) :: any))

local BurrowService = {}
BurrowService.__index = BurrowService

BurrowService.C = {
	humpMaterial = { dunes = "Sand" }, -- by network site; every other site's humps are Grass
}

export type Opts = {
	world: TownAI.World,
	layout: Layout?, -- default BurrowLayout.default()
	cover: boolean?, -- default true
	carve: boolean?, -- start only: default true
	terrain: any?, -- default workspace.Terrain
}

export type Service = typeof(setmetatable(
	{} :: {
		world: TownAI.World,
		layout: Layout,
		uncover: () -> (),
		humps: number,
		carved: number,
	},
	BurrowService
))

function BurrowService.new(opts: Opts): Service
	local layout = opts.layout or BurrowLayout.default()
	assert(layout, "BurrowService: no burrow layout (generated/Burrows.luau is not compiled)")
	local self = setmetatable({
		world = opts.world,
		layout = layout :: Layout,
		uncover = function() end,
		humps = 0,
		carved = 0,
	}, BurrowService)
	if opts.cover ~= false then
		self.uncover = TownAI.addCover(opts.world, {
			under = (layout :: Layout).contains,
			surface = function(x: number, y: number, z: number): (number?, number?, number?, number?)
				return BurrowService.surface(self, x, y, z)
			end,
		})
	end
	return self
end

local function cframeOf(cf: { number }): CFrame
	return CFrame.new(cf[1], cf[2], cf[3])
		* CFrame.Angles(0, cf[4], 0)
		* CFrame.Angles(-(cf[5] or 0), 0, 0)
		* CFrame.Angles(0, 0, cf[6] or 0)
end

-- dig(terrain, layout): the humps (earth over the ramps that come up), then the bores and rooms cleared. Returns how
-- many of each.
function BurrowService.dig(terrain: any, layout: Layout): (number, number)
	local siteOf: { [string]: string } = {}
	for _, n in layout.networks do
		siteOf[n.id] = n.site
	end
	local netOf: { [string]: string } = {}
	for _, p in layout.pieces do
		netOf[p.id] = p.net
	end
	local humps = 0
	for _, b in layout.humpBoxes() do
		local site = siteOf[netOf[b.piece] or ""] or ""
		local material = (Enum.Material :: any)[BurrowService.C.humpMaterial[site] or "Grass"]
		terrain:FillBlock(cframeOf(b.cf), Vector3.new(b.size[1], b.size[2], b.size[3]), material)
		humps += 1
	end
	local carved = 0
	for _, b in layout.carveBoxes() do
		terrain:FillBlock(cframeOf(b.cf), Vector3.new(b.size[1], b.size[2], b.size[3]), Enum.Material.Air)
		carved += 1
	end
	return humps, carved
end

function BurrowService.start(opts: Opts): Service
	local self = BurrowService.new(opts)
	if opts.carve ~= false then
		self.humps, self.carved = BurrowService.dig(opts.terrain or workspace.Terrain, self.layout)
	end
	return self
end

-- loadArt(root, into, insert?): every piece the bake's slots name and the gopher (Workspace.Burrows.GopherArt), once
-- each, into `into` (ReplicatedStorage.BurrowArt), visual only. Yields (call it in a task).
function BurrowService.loadArt(root: Instance, into: Instance, insert: any?): ({ string }, { [string]: string })
	return SewerService.loadArt(root, into, insert)
end

-- the space hiding actor `id` (as of the last AI frame: any cover's), nil in the open
function BurrowService.underground(self: Service, id: number): string?
	return TownAI.covered(self.world, id)
end

-- surface(x, y, z): where a body let go at that point is put: in front of the nearest mouth of its network, on the
-- grass, facing out; nothing when the point is in no burrow
function BurrowService.surface(self: Service, x: number, y: number, z: number): (number?, number?, number?, number?)
	local p = self.layout.pieceAt(x, y, z)
	if p == nil then
		return nil, nil, nil, nil
	end
	local m = self.layout.nearestMouth(x, z, nil, p.net)
	if m == nil then
		return nil, nil, nil, nil
	end
	return m.door[1], m.door[2], m.door[3], math.atan2(m.out.x, m.out.z)
end

function BurrowService.stop(self: Service)
	self.uncover()
end

return BurrowService
