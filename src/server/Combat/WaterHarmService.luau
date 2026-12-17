--!strict
-- ServerScriptService.Server.Combat.WaterHarmService
-- Water hurts the Spicy Rodent and infected squirrels (owner D54; the rules: Shared/Combat/WaterHarm), on the server:
-- Boot/Game steps it ten times a second with every squirrel-family body (where it stands by its validated motor
-- state, else its root), and the hit goes through the game's own blow on a rodent (Boot/Game hurtRodent: the health,
-- the "hurt" toast and the knock-out at 0, cause "water"). Ordinary squirrels, people and animals are never looked at.
-- The part-built water (a fountain's basin, a birdbath, a bathtub, the sewer channels and their falls: every part
-- named with "Water" under the world's folders, as the bakes name them) is indexed here once and kept as the world
-- streams parts in and out on the server (`partIndex`); the terrain water and the water lots are World/Height's and
-- the data's (WaterHarm.world). The puff: a few wisps of the engine's own smoke texture rising off the body and a
-- soft hiss from the licensed library (SOUND), mild, on going in and every water.puffEvery while in it.
-- Interface: new(opts) -> Service; :step(dt, now); :stateOf(id) -> HarmState?; :stats();
--   partIndex(roots, watch?) -> (query(x, y, z) -> boolean, count() -> number) (engine); puff(body) (engine);
--   isWaterPart(name) -> boolean (pure); SOUND; TEXTURE
-- Step-driven: requiring it starts nothing.

local Import = require("../Import")
local WaterHarm = Import.shared("Combat/WaterHarm") :: typeof(require("../../shared/Combat/WaterHarm"))

-- (exported types do not cross Import: Shared/Combat/WaterHarm's, restated loosely)
type HarmWorld = any
type HarmParams = any
type HarmState = any

local WaterHarmService = {}
WaterHarmService.__index = WaterHarmService

-- the hiss: Snake Hiss 1 (ProSoundEffects, Roblox's licensed library; docs/AUDIO_BUDGET.md "Water.Sizzle"), quiet
WaterHarmService.SOUND = "rbxassetid://9119302862"
WaterHarmService.VOLUME = 0.35
-- the steam: the engine's own smoke particle (no upload)
WaterHarmService.TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
WaterHarmService.CELL = 32

-- One body this step: its id (the actor's), what WaterHarm.hurts reads, its feet, and how many river landings its
-- validated packets have shown so far (Movement/MovementService:riverLandings; nil: none known)
export type Body = {
	id: any,
	species: string?,
	variant: string?,
	infected: boolean?,
	x: number,
	y: number,
	z: number,
	landings: number?,
}

export type Opts = {
	bodies: () -> { Body },
	hurt: (id: any, amount: number, entered: boolean) -> (),
	puff: ((id: any, entered: boolean) -> ())?,
	world: HarmWorld,
	params: HarmParams?,
}

export type Service = typeof(setmetatable(
	{} :: {
		opts: Opts,
		P: HarmParams,
		states: { [any]: HarmState },
		landings: { [any]: number },
		_stats: { [string]: number },
	},
	WaterHarmService
))

function WaterHarmService.new(opts: Opts): Service
	return setmetatable({
		opts = opts,
		P = opts.params or WaterHarm.params(),
		states = {},
		landings = {},
		_stats = { entries = 0, damage = 0, puffs = 0 },
	}, WaterHarmService)
end

function WaterHarmService.stateOf(self: Service, id: any): HarmState?
	return self.states[id]
end

function WaterHarmService.stats(self: Service): { [string]: number }
	return table.clone(self._stats)
end

function WaterHarmService.step(self: Service, dt: number, now: number)
	local seen: { [any]: boolean } = {}
	for _, b in self.opts.bodies() do
		if not WaterHarm.hurts(b) then
			continue
		end
		seen[b.id] = true
		local st = self.states[b.id]
		if st == nil then
			st = WaterHarm.new()
			self.states[b.id] = st
		end
		local landings = b.landings or 0
		local last = self.landings[b.id]
		local splashed = last ~= nil and landings > last
		self.landings[b.id] = landings
		local wet = WaterHarm.inWater(self.opts.world, b.x, b.y, b.z) ~= nil
		local damage, entered, puff = WaterHarm.step(st, wet, now, dt, self.P, splashed)
		if entered then
			self._stats.entries += 1
		end
		if puff and self.opts.puff then
			self._stats.puffs += 1
			self.opts.puff(b.id, entered)
		end
		if damage > 0 then
			self._stats.damage += damage
			self.opts.hurt(b.id, damage, entered)
		end
	end
	for id in self.states do
		if not seen[id] then
			self.states[id] = nil
			self.landings[id] = nil
		end
	end
end

-- Is a part of this name water? (as the bakes name it: "Water", "WaterFall", "Birdbath_Water",
-- "Furniture_bath_bathtub_Water", a pool's or a fountain's "...Water...")
function WaterHarmService.isWaterPart(name: string): boolean
	return string.find(name, "Water", 1, true) ~= nil
end

-- partIndex(roots, watch?): the water parts under `roots` in a grid of CELL studs; with `watch`, parts added later
-- under them (a streamed bake, an interior) join and removed ones leave
function WaterHarmService.partIndex(
	roots: { Instance },
	watch: boolean?
): ((number, number, number) -> boolean, () -> number)
	type Entry = { part: BasePart, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number }
	local C = WaterHarmService.CELL
	local cells: { [number]: { Entry } } = {}
	local byPart: { [BasePart]: { Entry } } = {}
	local count = 0
	local function key(ix: number, iz: number): number
		return (ix + 4096) * 8192 + (iz + 4096)
	end
	local function add(p: BasePart)
		if byPart[p] or not WaterHarmService.isWaterPart(p.Name) then
			return
		end
		local cf, s = p.CFrame, p.Size
		local r = cf.Rotation
		local function ext(ax: Vector3): number
			return math.abs(ax.X) * s.X / 2 + math.abs(ax.Y) * s.Y / 2 + math.abs(ax.Z) * s.Z / 2
		end
		local ex = ext(Vector3.new(r.XVector.X, r.YVector.X, r.ZVector.X))
		local ey = ext(Vector3.new(r.XVector.Y, r.YVector.Y, r.ZVector.Y))
		local ez = ext(Vector3.new(r.XVector.Z, r.YVector.Z, r.ZVector.Z))
		local c = cf.Position
		local e: Entry =
			{ part = p, x0 = c.X - ex, x1 = c.X + ex, y0 = c.Y - ey, y1 = c.Y + ey, z0 = c.Z - ez, z1 = c.Z + ez }
		local list = {}
		for ix = math.floor(e.x0 / C), math.floor(e.x1 / C) do
			for iz = math.floor(e.z0 / C), math.floor(e.z1 / C) do
				local k = key(ix, iz)
				local cl = cells[k]
				if cl == nil then
					cl = {}
					cells[k] = cl
				end
				table.insert(cl, e)
				table.insert(list, cl)
			end
		end
		byPart[p] = list :: any
		count += 1
	end
	local function remove(p: BasePart)
		local lists = byPart[p] :: any
		if lists == nil then
			return
		end
		for _, cl in lists :: { { Entry } } do
			for i = #cl, 1, -1 do
				if cl[i].part == p then
					table.remove(cl, i)
				end
			end
		end
		byPart[p] = nil
		count -= 1
	end
	for _, root in roots do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				add(d)
			end
		end
		if watch then
			root.DescendantAdded:Connect(function(d: Instance)
				if d:IsA("BasePart") then
					add(d)
				end
			end)
			root.DescendantRemoving:Connect(function(d: Instance)
				if d:IsA("BasePart") then
					remove(d)
				end
			end)
		end
	end
	local wade = WaterHarm.params().wade
	local function query(x: number, y: number, z: number): boolean
		local cl = cells[key(math.floor(x / C), math.floor(z / C))]
		if cl == nil then
			return false
		end
		for _, e in cl do
			-- (feet in the water's footprint, at most `wade` over its top and no more than 3 st under it: a sheet of
			-- water over a channel or a basin's floor)
			if x >= e.x0 and x <= e.x1 and z >= e.z0 and z <= e.z1 and y <= e.y1 + wade and y >= e.y0 - 3 then
				return true
			end
		end
		return false
	end
	return query, function(): number
		return count
	end
end

-- puff(body): the sizzle-and-steam at a body's root (engine)
function WaterHarmService.puff(body: Model, big: boolean)
	local root = body.PrimaryPart
	if root == nil then
		return
	end
	local Debris = game:GetService("Debris")
	local att = Instance.new("Attachment")
	att.Name = "WaterSizzle"
	att.Parent = root
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = WaterHarmService.TEXTURE
	pe.Color = ColorSequence.new(Color3.fromRGB(236, 238, 240))
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.2) })
	pe.Lifetime = NumberRange.new(0.8, 1.3)
	pe.Speed = NumberRange.new(2, 4)
	pe.SpreadAngle = Vector2.new(25, 25)
	pe.Acceleration = Vector3.new(0, 2, 0)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.LightEmission = 0.1
	pe.Enabled = false
	pe.Parent = att
	pe:Emit(if big then 10 else 5)
	local snd = Instance.new("Sound")
	snd.Name = "Water.Sizzle"
	snd.SoundId = WaterHarmService.SOUND
	snd.Volume = if big then WaterHarmService.VOLUME else WaterHarmService.VOLUME * 0.6
	snd.PlaybackSpeed = 1.15
	snd.RollOffMaxDistance = 70
	snd.Parent = root
	snd:Play()
	Debris:AddItem(att, 2)
	Debris:AddItem(snd, 3)
end

return WaterHarmService
