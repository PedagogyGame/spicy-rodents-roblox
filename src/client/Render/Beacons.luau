--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.Beacons
-- The flashing light bars of the emergency vehicles, and the ambulance's cues (owner D30: the doctors drive the
-- ambulances "with the siren/lights"; D46: "improve ambulence and hospital scenes": it arrives with its lights on and a
-- siren cue, the doors shut on the patient, it drives off with its lights on).
-- Which bars are on: a model with the attribute Siren true. The computer's ambulances and the police cars are traffic
-- ghosts (Render/VehicleView's workspace.TrafficGhosts); Traffic/Ghost.render writes their Siren from the pose stream's
-- beacons bit, which the server sets only while the vehicle is out on a call (Server/Traffic/TrafficService.beaconsOn):
-- parked in its bay the bar is dark. An ambulance out with a doctor (workspace.Vehicles: Server/Actors/DeviceService)
-- has Siren true for as long as it is out. Each drawing (Shared/Traffic/VehiclePuppet) has a two-half bar, LightBar and
-- LightBarB (red and white on an ambulance, red and blue on a patrol car), in Neon: here the halves take turns, PERIOD
-- seconds each; a dark bar is DIM transparent.
-- The cues (an ambulance only, heard at the vehicle, RANGE studs at most): its horn in bursts while it drives on a call
-- (every HORN_EVERY seconds: the game has no siren sound, and the owner's rule for this work is existing sounds only,
-- so the nearest in the library already in the game stands in for one; a real siren would be an upload, the lead's),
-- and its rear doors shut when it pulls away after standing a while (the patient loaded, the crew aboard).
-- Cost: one loop ten times a second over the ghost and vehicle models (an attribute read each, about a hundred), two
-- parts written for each lit bar, at most two Sounds made per ambulance (kept and reused).
-- Pure part (Lune-tested): PERIOD; DIM; SOUNDS; lit(t, half) -> boolean ("A" | "B": is that half lit at time t?);
--   newCue() -> Cue; cue(state, siren, speed, dt) -> { "doors" | "horn" } (what to play this tick).
-- Engine part: start() (one loop; never on require).

local Beacons = {}

Beacons.PERIOD = 0.35 -- s each half is lit
Beacons.DIM = 0.6 -- transparency of a dark bar (parked: off, the colour still there to see)
Beacons.TICK = 0.1 -- s between looks
Beacons.MOVING = 2 -- studs/s: slower than this the vehicle stands
Beacons.STAND = 4 -- s standing before pulling away counts as a stop with the doors open (a stop line is shorter)
Beacons.HORN_EVERY = 7 -- s between the horn's bursts while it drives on a call
Beacons.HORN_AFTER_DOORS = 1.2 -- s from the doors shutting to the first burst
Beacons.RANGE = 160 -- studs: heard no further than this
Beacons.VOLUME = { horn = 0.45, doors = 0.6 }

-- The cues' sounds (docs/AUDIO_BUDGET.md; tests/unit/audio_cues.spec.luau): both already chosen for the game
-- (no new sound and no upload).
Beacons.SOUNDS = table.freeze({
	["Ambulance.Horn"] = "rbxassetid://9114822511", -- Horn Blow Long Bursts 7 (the corner store's horn)
	["Ambulance.Doors"] = "rbxassetid://9113076465", -- Airstream Door Latch 5 (the Lookout's telescope click)
}) :: { [string]: string }

function Beacons.lit(t: number, half: string): boolean
	local first = math.floor(t / Beacons.PERIOD) % 2 == 0
	return if half == "A" then first else not first
end

export type Cue = { moving: boolean, still: number, hornIn: number }

function Beacons.newCue(): Cue
	return { moving = false, still = 0, hornIn = 0 }
end

-- cue(state, siren, speed, dt): one tick of an ambulance's cues. Off a call (no Siren) nothing plays and the state is
-- reset: its first burst comes as soon as it moves off on the next call. On a call: setting off after standing STAND
-- seconds or more shuts the doors (and the horn waits HORN_AFTER_DOORS); while it moves the horn sounds every
-- HORN_EVERY seconds; standing it is quiet.
function Beacons.cue(c: Cue, siren: boolean, speed: number, dt: number): { string }
	local out: { string } = {}
	local moving = speed > Beacons.MOVING
	if not siren then
		c.moving, c.still, c.hornIn = moving, 0, 0
		return out
	end
	if moving and not c.moving and c.still >= Beacons.STAND then
		table.insert(out, "doors")
		c.hornIn = math.max(c.hornIn, Beacons.HORN_AFTER_DOORS)
	end
	if moving then
		c.still = 0
		c.hornIn -= dt
		if c.hornIn <= 0 then
			table.insert(out, "horn")
			c.hornIn = Beacons.HORN_EVERY
		end
	else
		c.still += dt
	end
	c.moving = moving
	return out
end

type Seen = { on: boolean?, cue: Cue, last: Vector3?, sounds: { [string]: Sound } }

function Beacons.start()
	local RunService = game:GetService("RunService")
	local seen: { [Model]: Seen } = setmetatable({} :: any, { __mode = "k" })
	local acc = 0

	local function bar(model: Model, on: boolean, t: number)
		local a = model:FindFirstChild("LightBar", true)
		local b = model:FindFirstChild("LightBarB", true)
		if a and a:IsA("BasePart") then
			a.Transparency = if on and Beacons.lit(t, "A") then 0 else Beacons.DIM
		end
		if b and b:IsA("BasePart") then
			b.Transparency = if on and Beacons.lit(t, "B") then 0 else Beacons.DIM
		end
	end

	local function play(s: Seen, root: BasePart, name: string, key: string)
		local sound: Sound? = s.sounds[name]
		if not sound or sound.Parent ~= root then
			local made = Instance.new("Sound")
			made.Name = name
			made.SoundId = Beacons.SOUNDS[name]
			made.Volume = Beacons.VOLUME[key]
			made.RollOffMode = Enum.RollOffMode.InverseTapered
			made.RollOffMinDistance = 12
			made.RollOffMaxDistance = Beacons.RANGE
			made.Parent = root
			s.sounds[name] = made
			sound = made
		end
		(sound :: Sound):Play()
	end

	local function look(model: Model, ambulance: boolean, t: number)
		local on = model:GetAttribute("Siren") == true
		local s = seen[model]
		if s == nil then
			s = { on = nil, cue = Beacons.newCue(), last = nil, sounds = {} }
			seen[model] = s
		end
		local state = s :: Seen
		if on or state.on ~= on then
			bar(model, on, t) -- (a dark bar is written once, when it goes dark)
		end
		state.on = on
		if not ambulance then
			return
		end
		local root = model.PrimaryPart
		if root == nil then
			return
		end
		local pos = root.Position
		local last = state.last
		state.last = pos
		local speed = if last then Vector2.new(pos.X - last.X, pos.Z - last.Z).Magnitude / Beacons.TICK else 0
		for _, cue in Beacons.cue(state.cue, on, speed, Beacons.TICK) do
			if cue == "horn" then
				play(state, root, "Ambulance.Horn", "horn")
			else
				play(state, root, "Ambulance.Doors", "doors")
			end
		end
	end

	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < Beacons.TICK then
			return
		end
		acc = 0
		local t = os.clock()
		local ghosts = workspace:FindFirstChild("TrafficGhosts")
		if ghosts then
			for _, model in ghosts:GetChildren() do
				if model:IsA("Model") then
					local kind = model:GetAttribute("Kind")
					if kind == "ambulance" or kind == "patrol_car" then -- (the kinds that carry a bar)
						look(model, kind == "ambulance", t)
					end
				end
			end
		end
		local vehicles = workspace:FindFirstChild("Vehicles")
		if vehicles then
			for _, model in vehicles:GetChildren() do
				if model:IsA("Model") and model:GetAttribute("Siren") ~= nil then
					look(model, true, t) -- (only an ambulance out with a doctor carries Siren here)
				end
			end
		end
	end)
end

return Beacons
