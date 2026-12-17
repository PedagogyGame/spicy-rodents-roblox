--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.WaterView
-- The water's look on this client (BRIEF_ADDENDUM D54, docs/design/d54_streams_and_water.md §5):
--   * Terrain water: the server sets World/WaterLook.DAY at boot (WorldGen/BackdropTerrain); every TICK real seconds
--     this client reads the game clock's hour (Render/ClientClock: Shared/Time/Clock through Time/DayCurve) and sets
--     Terrain.WaterColor, WaterTransparency, WaterReflectance, WaterWaveSize and WaterWaveSpeed to
--     WaterLook.stateAt(hour): darker, calmer, more mirror-like at night, the sunrise and sunset glow between. The
--     look is keyed to the clock hour only (a longer day stretches it in proportion); TICK is only how often it is
--     written, and a write that would change nothing visible is skipped. Until the server publishes its clock the
--     server's day values stay. Terrain properties set here are this client's own (nothing replicates).
--   * The far painted sea (Workspace.Backdrop.Ocean's "Sea" tiles, tools/bake/backdrop): the tiles near the coast
--     follow the water's colour through the night (WaterLook.sheetTint), fading out over SHEET_REACH studs so the
--     pale horizon haze keeps its baked colour; by day every tile is exactly as baked.
--   * Drift: every Texture tagged DRIFT_TAG (the river's flow streaks in Workspace.Expansion.NewTown.River, the sewer
--     channels' scum in Workspace.Sewers) slides at its DriftU / DriftV attributes (studs per second) on the
--     server's clock, so every client sees the same drift; only those within DRIFT_REACH of the camera move, at
--     DRIFT_HZ. The drift is the water's flow, not the day: real seconds are right for it, as for the beacon's blink.
-- Interface (pure): TICK, DRIFT_HZ, DRIFT_REACH, DRIFT_TAG, SHEET_NEAR_Z, SHEET_REACH, EPS;
--   sheetColour(baked {r,g,b}, z, tint {r,g,b}) -> {r,g,b}; driftOffset(now, speed, tile) -> number;
--   differs(a, b) -> boolean (two WaterLook states far enough apart to write)
-- Engine: start() -> stop; apply(terrain, state)
-- No side effects on require.

local Import = require("../Import")
local WaterLook = Import.shared("World/WaterLook") :: typeof(require("../../shared/World/WaterLook"))
local ClientClock = require("../Render/ClientClock")

local WaterView = {}

WaterView.TICK = 2 -- real seconds between looks at the clock hour (a game hour is about 42 real seconds)
WaterView.EPS = 0.002 -- a property change under this (or under 0.5 of a colour step) is not written
WaterView.DRIFT_HZ = 15
WaterView.DRIFT_REACH = 600 -- studs from the camera to a drifting texture's part
WaterView.DRIFT_TAG = "WaterDrift"
WaterView.SHEET_NEAR_Z = 1490 -- the sheet's colour ramp starts here (tools/bake/backdrop: col)
WaterView.SHEET_REACH = 6000 -- and the night tint is gone this far past it

type State = {
	color: { number },
	transparency: number,
	reflectance: number,
	waveSize: number,
	waveSpeed: number,
} -- (World/WaterLook.State)

function WaterView.sheetColour(baked: { number }, z: number, tint: { number }): { number }
	local w = 1 - math.clamp((z - WaterView.SHEET_NEAR_Z) / WaterView.SHEET_REACH, 0, 1)
	local out = {}
	for ch = 1, 3 do
		local k = 1 + (tint[ch] - 1) * w
		out[ch] = math.clamp(baked[ch] * k, 0, 255)
	end
	return out
end

function WaterView.driftOffset(now: number, speed: number, tile: number): number
	if tile <= 0 then
		return 0
	end
	return (now * speed) % tile
end

function WaterView.differs(a: State?, b: State): boolean
	if a == nil then
		return true
	end
	for ch = 1, 3 do
		if math.abs(a.color[ch] - b.color[ch]) >= 0.5 then
			return true
		end
	end
	local e = WaterView.EPS
	return math.abs(a.transparency - b.transparency) > e
		or math.abs(a.reflectance - b.reflectance) > e
		or math.abs(a.waveSize - b.waveSize) > e
		or math.abs(a.waveSpeed - b.waveSpeed) > e * 10
end

local function c3(v: { number }): Color3
	return Color3.fromRGB(math.floor(v[1] + 0.5), math.floor(v[2] + 0.5), math.floor(v[3] + 0.5))
end

function WaterView.apply(terrain: Terrain, s: State)
	terrain.WaterColor = c3(s.color)
	terrain.WaterTransparency = s.transparency
	terrain.WaterReflectance = s.reflectance
	terrain.WaterWaveSize = s.waveSize
	terrain.WaterWaveSpeed = s.waveSpeed
end

type Sheet = { part: BasePart, color: { number }, z: number }
type Drift = { tex: Texture, part: BasePart, u: number, v: number }

function WaterView.start(): () -> ()
	local RunService = game:GetService("RunService")
	local CollectionService = game:GetService("CollectionService")
	local alive = true
	local conns: { RBXScriptConnection } = {}

	-- the near sea tiles, found once the Persistent backdrop has arrived
	local sheets: { Sheet } = {}
	task.spawn(function()
		local root = workspace:WaitForChild("Backdrop", 60)
		local ocean = if root then root:WaitForChild("Ocean", 30) else nil
		if not alive or ocean == nil then
			return
		end
		task.wait(1)
		for _, d in ocean:GetDescendants() do
			if
				d:IsA("BasePart")
				and d.Name == "Sea"
				and d.Position.Z < WaterView.SHEET_NEAR_Z + WaterView.SHEET_REACH
			then
				local c = d.Color
				table.insert(sheets, { part = d, color = { c.R * 255, c.G * 255, c.B * 255 }, z = d.Position.Z })
			end
		end
	end)

	-- the drifting textures (streamed in and out with their parts)
	local drifts: { [Texture]: Drift } = {}
	local function track(i: Instance)
		if not i:IsA("Texture") then
			return
		end
		local p = i.Parent
		if p == nil or not p:IsA("BasePart") then
			return
		end
		local u, v = i:GetAttribute("DriftU"), i:GetAttribute("DriftV")
		drifts[i] = {
			tex = i,
			part = p,
			u = if type(u) == "number" then u else 0,
			v = if type(v) == "number" then v else 0,
		}
	end
	for _, i in CollectionService:GetTagged(WaterView.DRIFT_TAG) do
		track(i)
	end
	table.insert(conns, CollectionService:GetInstanceAddedSignal(WaterView.DRIFT_TAG):Connect(track))
	table.insert(
		conns,
		CollectionService:GetInstanceRemovedSignal(WaterView.DRIFT_TAG):Connect(function(i: Instance)
			drifts[i :: any] = nil
		end)
	)

	local last: State? = nil
	local lastTint: { number }? = nil
	local tickAcc, driftAcc = WaterView.TICK, 0
	table.insert(
		conns,
		RunService.Heartbeat:Connect(function(dt: number)
			tickAcc += dt
			driftAcc += dt
			if tickAcc >= WaterView.TICK then
				tickAcc = 0
				local ok, gt = pcall(ClientClock.game)
				if ok and gt then
					local s = WaterLook.stateAt(gt.hour)
					if WaterView.differs(last, s) then
						local wrote = pcall(WaterView.apply, workspace.Terrain, s)
						if wrote then
							last = s
						end
					end
					local tint = WaterLook.sheetTint(gt.hour)
					local lt = lastTint
					if
						lt == nil
						or math.abs(lt[1] - tint[1]) > 0.004
						or math.abs(lt[2] - tint[2]) > 0.004
						or math.abs(lt[3] - tint[3]) > 0.004
					then
						lastTint = tint
						for _, sh in sheets do
							if sh.part.Parent then
								sh.part.Color = c3(WaterView.sheetColour(sh.color, sh.z, tint))
							end
						end
					end
				end
			end
			if driftAcc >= 1 / WaterView.DRIFT_HZ then
				driftAcc = 0
				local cam = workspace.CurrentCamera
				if cam == nil then
					return
				end
				local eye = cam.CFrame.Position
				local now = workspace:GetServerTimeNow()
				local reach = WaterView.DRIFT_REACH
				for tex, d in drifts do
					if tex.Parent == nil then
						drifts[tex] = nil
					elseif (d.part.Position - eye).Magnitude - d.part.Size.Magnitude / 2 <= reach then
						if d.u ~= 0 then
							tex.OffsetStudsU = WaterView.driftOffset(now, d.u, tex.StudsPerTileU)
						end
						if d.v ~= 0 then
							tex.OffsetStudsV = WaterView.driftOffset(now, d.v, tex.StudsPerTileV)
						end
					end
				end
			end
		end)
	)

	return function()
		alive = false
		for _, c in conns do
			c:Disconnect()
		end
	end
end

return WaterView
