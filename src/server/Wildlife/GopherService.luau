--!strict
-- ServerScriptService.Server.Wildlife.GopherService
-- The burrow gophers' brains (BRIEF_ADDENDUM D53; the rules are Shared/Wildlife/GopherRules, the burrows
-- Shared/World/BurrowLayout). Computer-only animals: no actor in the town's world, no body a player can hold, no
-- slot, no collision, no speech. The server decides where each one goes on a slow tick (GopherRules.C.tick) and
-- publishes each move as a leg in a few attributes on ReplicatedStorage.Gophers.<net>#<n> (a Configuration):
--   Net, Index (its place in the nest), Seed, Leg (home, out, stay, hop, in), Mouth (the mouth id the leg uses),
--   Spot (that mouth's spot), From (Vector3: where an "in" or "hop" leg starts), T0 (the server time it began:
--   workspace:GetServerTimeNow), Speed (st/s), Act (what it does at a stay: Idle, Chatter, Dig).
-- Client/World/GopherView turns the same attributes into the same polyline (GopherRules.legPoints) and draws the
-- owner's rig moving along it, so nothing moves on the server and nothing per frame is sent.
-- The day: by day most are out at their mouths, at night most are home (GopherRules.out on the clock hour). Any
-- squirrel or person within GopherRules.C.scatterRadius of one that is out sends it running in at fleeSpeed (just
-- faster than any squirrel, boosted ones included) by the mouth it reaches first (GopherRules.pickMouth), always.
-- Interface: new(opts) -> Service (pure: no engine calls unless opts.parent is given); Service:tick(now, day, hour,
--   threats) (one look: every gopher); :positionOf(g, now) -> (x, y, z); :gophers() -> { Gopher }; start(opts) ->
--   Service (new, the folder in ReplicatedStorage, the tick on Heartbeat with the town's actors as threats and the
--   game clock); :stop()
-- opts = { layout: Layout?, world: TownAI.World? (its squirrel and human actors are the threats), parent: Instance?,
--   boosted: ((actor) -> boolean)?, serverTime: (() -> number)?, clock: (() -> (number, number))? (day, hour) }

local Import = require("../Import")
local BurrowLayout = Import.shared("World/BurrowLayout") :: typeof(require("../../shared/World/BurrowLayout"))
local GopherRules = Import.shared("Wildlife/GopherRules") :: typeof(require("../../shared/Wildlife/GopherRules"))
local Clock = Import.shared("Time/Clock") :: typeof(require("../../shared/Time/Clock"))
local SquirrelMotor = Import.shared("Movement/SquirrelMotor") :: typeof(require("../../shared/Movement/SquirrelMotor"))

type Layout = typeof(BurrowLayout.new((nil :: any) :: any))
type Threat = { x: number, y: number, z: number, boosted: boolean? }

local GopherService = {}
GopherService.__index = GopherService

GopherService.FOLDER = "Gophers"

export type Gopher = {
	key: string,
	net: string,
	index: number,
	seed: number,
	leg: string,
	mouth: string,
	spot: number,
	from: { number }?,
	t0: number,
	speed: number,
	act: string,
	points: { { number } },
	length: number,
	actUntil: number,
	stays: number,
	fleeing: boolean,
	node: Instance?,
}

export type Service = typeof(setmetatable(
	{} :: {
		layout: Layout,
		list: { Gopher },
		boosted: (actor: any) -> boolean,
		stopFns: { () -> () },
	},
	GopherService
))

local L = GopherRules.LEG

function GopherService.new(opts: { layout: Layout?, parent: Instance?, boosted: ((actor: any) -> boolean)? }): Service
	local layout = opts.layout or BurrowLayout.default()
	assert(layout, "GopherService: no burrow layout (generated/Burrows.luau is not compiled)")
	local self = setmetatable({
		layout = layout :: Layout,
		list = {},
		boosted = opts.boosted or function(_actor: any): boolean
			return false
		end,
		stopFns = {},
	}, GopherService)
	for ni, net in (layout :: Layout).networks do
		local mouths = (layout :: Layout).mouthsOf(net.id)
		for i = 0, net.gophers - 1 do
			local g: Gopher = {
				key = `{net.id}#{i + 1}`,
				net = net.id,
				index = i,
				seed = ni * 100 + i + 1,
				leg = L.home,
				mouth = mouths[1 + i % #mouths].id,
				spot = 1,
				from = nil,
				t0 = 0,
				speed = 0,
				act = "Idle",
				points = {},
				length = 0,
				actUntil = 0,
				stays = 0,
				fleeing = false,
				node = nil,
			}
			table.insert(self.list, g)
		end
	end
	if opts.parent then
		for _, g in self.list do
			local c = Instance.new("Configuration")
			c.Name = g.key
			g.node = c
			GopherService._publish(self, g)
			c.Parent = opts.parent
		end
	end
	return self
end

function GopherService.gophers(self: Service): { Gopher }
	return self.list
end

function GopherService._publish(_self: Service, g: Gopher)
	local c = g.node
	if c == nil then
		return
	end
	c:SetAttribute("Net", g.net)
	c:SetAttribute("Index", g.index)
	c:SetAttribute("Seed", g.seed)
	c:SetAttribute("Leg", g.leg)
	c:SetAttribute("Mouth", g.mouth)
	c:SetAttribute("Spot", g.spot)
	local f = g.from
	c:SetAttribute("From", if f then Vector3.new(f[1], f[2], f[3]) else nil)
	c:SetAttribute("T0", g.t0)
	c:SetAttribute("Speed", g.speed)
	c:SetAttribute("Act", g.act)
end

-- where gopher g is at server time `now`
function GopherService.positionOf(self: Service, g: Gopher, now: number): (number, number, number)
	if g.leg == L.home then
		local s = GopherRules.homeSlot((self.layout.network(g.net) :: any).nest, g.index)
		return s[1], s[2], s[3]
	end
	if g.leg == L.stay then
		local m = self.layout.mouth(g.mouth) :: any
		local s = m.spots[g.spot]
		return s[1], s[2], s[3]
	end
	local x, y, z = GopherRules.pointAt(g.points, (now - g.t0) * g.speed)
	return x, y, z
end

local function setLeg(
	self: Service,
	g: Gopher,
	kind: string,
	mouth: string,
	spot: number,
	from: { number }?,
	now: number,
	speed: number
)
	g.leg, g.mouth, g.spot, g.from, g.t0, g.speed = kind, mouth, spot, from, now, speed
	if kind == L.home or kind == L.stay then
		g.points, g.length = {}, 0
	else
		g.points = GopherRules.legPoints(self.layout, kind, mouth, spot, from, g.index)
		g.length = GopherRules.lengthOf(g.points)
	end
	GopherService._publish(self, g)
end

-- is the gopher outside its burrow (on the grass), at its position
local function outside(self: Service, x: number, y: number, z: number): boolean
	return self.layout.contains(x, y + 0.5, z) == nil
end

-- one look at every gopher: `threats` the squirrels and people (world studs); day and hour the game clock's
function GopherService.tick(self: Service, now: number, day: number, hour: number, threats: { Threat })
	local C = GopherRules.C
	local walk = GopherRules.walkSpeed()
	for _, g in self.list do
		local x, y, z = GopherService.positionOf(self, g, now)
		local done = (g.leg == L.out or g.leg == L.hop or g.leg == L.back) and (now - g.t0) * g.speed >= g.length
		local near: { Threat } = {}
		for _, t in threats do
			if (t.x - x) ^ 2 + (t.z - z) ^ 2 <= (C.scatterRadius * 3) ^ 2 then
				table.insert(near, t)
			end
		end
		local function flee()
			local boosted = false
			for _, t in near do
				if t.boosted then
					boosted = true
				end
			end
			local speed = GopherRules.fleeSpeed(boosted)
			local mouth = g.mouth
			if outside(self, x, y, z) then
				local m = GopherRules.pickMouth(self.layout, g.net, x, z, near, speed, GopherRules.squirrelTop(boosted))
				if m then
					mouth = m.id
				end
			end
			g.fleeing = true
			setLeg(self, g, L.back, mouth, g.spot, { x, y, z }, now, speed)
		end
		local threatened = GopherRules.threatened(x, y, z, near, C.scatterRadius)
		if g.leg == L.home then
			g.fleeing = false
			-- a squirrel (or anyone) that followed it in, near the nest: out by the way that keeps farthest from it
			local inside: { Threat } = {}
			local space = (self.layout.network(g.net) :: any).space
			for _, t in near do
				if
					(t.x - x) ^ 2 + (t.y - y) ^ 2 + (t.z - z) ^ 2 <= C.scatterRadius ^ 2
					and self.layout.contains(t.x, t.y, t.z) == space
				then
					table.insert(inside, t)
				end
			end
			if #inside > 0 then
				local best, bestD = nil, -math.huge
				for _, m in self.layout.mouthsOf(g.net) do
					local d = math.huge
					for _, q in self.layout.pathIn(m.id) do
						for _, t in inside do
							d = math.min(d, (q[1] - t.x) ^ 2 + (q[2] - t.y) ^ 2 + (q[3] - t.z) ^ 2)
						end
					end
					if d > bestD then
						best, bestD = m, d
					end
				end
				if best then
					local spot = 1 + math.floor(GopherRules.hash(g.seed, now, 5) * #best.spots)
					g.fleeing = true
					local rush = false
					for _, t in inside do
						rush = rush or t.boosted == true
					end
					setLeg(self, g, L.out, best.id, spot, nil, now, GopherRules.fleeSpeed(rush))
				end
			elseif GopherRules.out(g.seed, hour, day) then
				-- out by a mouth nobody is near (none clear: stay home)
				local mouths = self.layout.mouthsOf(g.net)
				local pick = 1 + math.floor(GopherRules.hash(g.seed, day, hour, 3) * #mouths)
				for k = 0, #mouths - 1 do
					local m = mouths[1 + (pick - 1 + k) % #mouths]
					if not GopherRules.threatened(m.door[1], m.door[2], m.door[3], threats, C.scatterRadius * 1.5) then
						local spot = 1 + math.floor(GopherRules.hash(g.seed, now, 5) * #m.spots)
						setLeg(self, g, L.out, m.id, spot, nil, now, walk)
						break
					end
				end
			end
		elseif g.leg == L.out then
			local m = self.layout.mouth(g.mouth) :: any
			local doorThreat = GopherRules.threatened(m.door[1], m.door[2], m.door[3], near, C.scatterRadius)
			if (threatened or (doorThreat and not outside(self, x, y, z))) and not g.fleeing then
				flee()
			elseif done then
				g.fleeing = false
				g.stays += 1
				g.act = GopherRules.act(g.seed, g.stays)
				g.actUntil = now + C.actMin + GopherRules.hash(g.seed, g.stays, 11) * (C.actMax - C.actMin)
				setLeg(self, g, L.stay, g.mouth, g.spot, nil, now, 0)
			end
		elseif g.leg == L.stay or g.leg == L.hop then
			if threatened then
				flee()
			elseif g.leg == L.hop and done then
				g.stays += 1
				g.act = GopherRules.act(g.seed, g.stays)
				g.actUntil = now + C.actMin + GopherRules.hash(g.seed, g.stays, 11) * (C.actMax - C.actMin)
				setLeg(self, g, L.stay, g.mouth, g.spot, nil, now, 0)
			elseif g.leg == L.stay and now >= g.actUntil then
				if not GopherRules.out(g.seed, hour, day) then
					g.fleeing = false
					setLeg(self, g, L.back, g.mouth, g.spot, { x, y, z }, now, walk)
				elseif GopherRules.hash(g.seed, g.stays, 13) < C.hopChance then
					local m = self.layout.mouth(g.mouth) :: any
					local spot = 1
						+ (g.spot + math.floor(GopherRules.hash(g.seed, g.stays, 17) * (#m.spots - 1))) % #m.spots
					setLeg(self, g, L.hop, g.mouth, spot, { x, y, z }, now, walk)
				else
					g.stays += 1
					g.act = GopherRules.act(g.seed, g.stays)
					g.actUntil = now + C.actMin + GopherRules.hash(g.seed, g.stays, 11) * (C.actMax - C.actMin)
					GopherService._publish(self, g)
				end
			end
		elseif g.leg == L.back then
			local rushed = false
			for _, t in near do
				if t.boosted then
					rushed = true
				end
			end
			if done then
				g.fleeing = false
				setLeg(self, g, L.home, g.mouth, g.spot, nil, now, 0)
			else
				-- walking home and someone comes: run; or a squirrel on the chili's rush joined the chase: faster
				-- still, from here
				local caught = threatened and not g.fleeing and outside(self, x, y, z)
				local rush = g.fleeing and rushed and g.speed < GopherRules.fleeSpeed(true)
				if caught or rush then
					flee()
				end
			end
		end
	end
end

-- the town's squirrels (the Spicy Rodent too) and people, as threats
function GopherService.threatsOf(world: any, boosted: (actor: any) -> boolean): { Threat }
	local out: { Threat } = {}
	-- (a body going faster than any unboosted squirrel can is boosted, whatever the server was told)
	local plain = SquirrelMotor.runCap(false)
	for _, a in world.actors do
		if a.home or a.gone then
			continue
		end
		if a.species == "squirrel" or a.species == "human" or a.species == "rodent" then
			local fast = type(a.speed) == "number" and a.speed > plain * 0.98
			table.insert(out, { x = a.x, y = a.y, z = a.z, boosted = boosted(a) or fast })
		end
	end
	return out
end

function GopherService.start(opts: {
	layout: Layout?,
	world: any?,
	parent: Instance?,
	boosted: ((actor: any) -> boolean)?,
	serverTime: (() -> number)?,
	clock: (() -> (number, number))?,
	heartbeat: boolean?,
}): Service
	local parent = opts.parent
	if parent == nil then
		local rs = game:GetService("ReplicatedStorage")
		local f = rs:FindFirstChild(GopherService.FOLDER)
		if f == nil then
			f = Instance.new("Folder")
			f.Name = GopherService.FOLDER
			f.Parent = rs
		end
		parent = f
	end
	local self = GopherService.new({ layout = opts.layout, parent = parent, boosted = opts.boosted })
	local serverTime = opts.serverTime or function(): number
		return workspace:GetServerTimeNow()
	end
	local clockFn = opts.clock
	if clockFn == nil then
		local clock = Clock.fromEngine()
		clockFn = function(): (number, number)
			local ok, t = pcall(function()
				return clock:game()
			end)
			if ok then
				return t.day, t.hour
			end
			return 0, 12
		end
	end
	if opts.heartbeat ~= false then
		local acc = 0
		local conn = game:GetService("RunService").Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < GopherRules.C.tick then
				return
			end
			acc = 0
			local threats = if opts.world then GopherService.threatsOf(opts.world, self.boosted) else {}
			local day, hour = (clockFn :: () -> (number, number))()
			GopherService.tick(self, serverTime(), day, hour, threats)
		end)
		table.insert(self.stopFns, function()
			conn:Disconnect()
		end)
	end
	return self
end

function GopherService.stop(self: Service)
	for _, f in self.stopFns do
		f()
	end
	table.clear(self.stopFns)
end

return GopherService
