--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.TownView
-- Client-side town dressing (FRB look pass; BUILD_PLAN §3.19, brief v2 §15 street lighting):
--   * Street lamps: a pool of MAX_LIGHTS warm PointLights (data/authored/town/lighting.json warmth,
--     no shadows) moved every half second onto the lamp heads nearest the camera within RADIUS; the
--     heads with Flicker = true flicker gently. Heads are Workspace.Town.Skyline "Head_*" parts, and every part
--     tagged TAG (a bake's own street lamps: Bowl Lane, tools/bake/bowl_lane/Street) as it arrives.
--   * Skyline massing: each building's far-view box (baked transparent) is shown only while that
--     lot's own model is streamed out, so near the player the real roofs, windows and colours show.
--   * Night-aware: the pool follows Lighting's StreetLamps attribute (0..1, written by Client/World/Sky from the
--     day cycle): off by day, fading in at dusk, full at night; without the attribute the lamps stay on.
--   * Building lights: Render/TownLights (started and stopped here) makes the room fixtures and the tagged
--     home windows of the streamed-in lots glow at night.
--   * Doors: Render/DoorView (started and stopped here) opens the leaves of the enterable buildings as a
--     body comes up to them.
--   * Insides: Render/InteriorView (started and stopped here) builds the fitted-out buildings' insides near the
--     camera (owner D44); the lights and the doors there are TownLights' and DoorView's too.
-- Started by Render/VehicleView.start (Main's single client script stays the only script).
-- Interface: start() -> stop(); nearest(points, x, z, max, radius) -> { index } (pure); level() -> 0..1

local DoorView = require("./DoorView")
local InteriorView = require("./InteriorView")
local TownLights = require("./TownLights")

local TownView = {}

TownView.MAX_LIGHTS = 40
TownView.RADIUS = 260 -- studs
TownView.PERIOD = 0.5 -- seconds between re-assignments
TownView.WARMTH = { 0.95, 0.75, 0.45 } -- lighting.json lamps.warmth
TownView.RANGE = 26 -- studs
TownView.BRIGHTNESS = 1.6
TownView.TAG = "StreetLampHead" -- CollectionService tag of a lamp head the pool lights, outside the Skyline

-- Indices of the `max` points nearest (x, z) within `radius`, nearest first. Pure.
function TownView.nearest(points: { { number } }, x: number, z: number, max: number, radius: number): { number }
	local r2 = radius * radius
	local cand: { { number } } = {}
	for i, p in points do
		local dx, dz = p[1] - x, p[2] - z
		local d2 = dx * dx + dz * dz
		if d2 <= r2 then
			table.insert(cand, { d2, i })
		end
	end
	table.sort(cand, function(a, b)
		if a[1] == b[1] then
			return a[2] < b[2]
		end
		return a[1] < b[1]
	end)
	local out = {}
	for k = 1, math.min(max, #cand) do
		table.insert(out, cand[k][2])
	end
	return out
end

-- Street-lamp level from the day cycle (Lighting attribute StreetLamps; 1 when no sky runs).
function TownView.level(): number
	local v = game:GetService("Lighting"):GetAttribute("StreetLamps")
	return if type(v) == "number" then math.clamp(v, 0, 1) else 1
end

function TownView.start(): () -> ()
	local RunService = game:GetService("RunService")
	local alive = true
	local conns: { RBXScriptConnection } = {}
	local lights: { PointLight } = {}
	-- the insides of the fitted-out buildings near the camera (owner D44; a failure there leaves their shells empty)
	local okInside, started, stopInside = pcall(InteriorView.start)
	local insideFolder: Instance? = nil
	if okInside then
		insideFolder = started
	else
		warn("TownView: the buildings' insides did not start: " .. tostring(started))
	end
	-- room fixtures and home windows of the lots themselves (its own wait for the town; a failure
	-- there leaves the baked look and never stops the street lamps)
	local okLights, stopLights = pcall(TownLights.start, insideFolder)
	if not okLights then
		warn("TownView: building lights did not start: " .. tostring(stopLights))
	end
	-- the doors of the buildings a body can walk into open as one comes near (a failure there leaves
	-- them drawn shut: they never collide, so the way in stays open all the same)
	local okDoors, stopDoors = pcall(DoorView.start, insideFolder)
	if not okDoors then
		warn("TownView: the doors did not start: " .. tostring(stopDoors))
	end
	task.spawn(function()
		local town = workspace:WaitForChild("Town", 120)
		local skyline = town and town:WaitForChild("Skyline", 60)
		if not alive or town == nil or skyline == nil then
			warn("TownView: no Workspace.Town.Skyline; street lamps stay unlit")
			return
		end
		local heads: { BasePart } = {}
		local points: { { number } } = {}
		local massing: { [string]: BasePart } = {}
		for _, d in skyline:GetChildren() do
			if d:IsA("BasePart") then
				if string.sub(d.Name, 1, 5) == "Head_" then
					table.insert(heads, d)
					table.insert(points, { d.Position.X, d.Position.Z })
				else
					local lot = d:GetAttribute("Lot")
					if type(lot) == "string" then
						massing[lot] = d
					end
				end
			end
		end
		-- Skyline massing only where the lot itself is not streamed in
		-- (the Lots folder can replicate a moment after the Skyline: without it every box would show)
		local lots = town:WaitForChild("Lots", 30)
		local function refresh(lotId: string)
			local box = massing[lotId]
			if box and lots then
				box.Transparency = if lots and lots:FindFirstChild(lotId) then 1 else 0
			end
		end
		for id in massing do
			refresh(id)
		end
		if lots then
			table.insert(
				conns,
				lots.ChildAdded:Connect(function(c: Instance)
					refresh(c.Name)
				end)
			)
			table.insert(
				conns,
				lots.ChildRemoved:Connect(function(c: Instance)
					refresh(c.Name)
				end)
			)
		end
		-- the light pool
		local w = TownView.WARMTH
		local function newLight(): PointLight
			local l = Instance.new("PointLight")
			l.Name = "StreetLight"
			l.Color = Color3.new(w[1], w[2], w[3])
			l.Range = TownView.RANGE
			l.Brightness = TownView.BRIGHTNESS
			l.Shadows = false
			l.Enabled = false
			return l
		end
		for i = 1, TownView.MAX_LIGHTS do
			lights[i] = newLight()
		end
		-- the tagged heads (a bake's own lamps), now and as they arrive; one that leaves takes no pool light with it
		local CollectionService = game:GetService("CollectionService")
		local function addHead(p: Instance)
			if p:IsA("BasePart") and table.find(heads, p) == nil then
				table.insert(heads, p)
				table.insert(points, { p.Position.X, p.Position.Z })
			end
		end
		for _, p in CollectionService:GetTagged(TownView.TAG) do
			addHead(p)
		end
		table.insert(conns, CollectionService:GetInstanceAddedSignal(TownView.TAG):Connect(addHead))
		table.insert(
			conns,
			CollectionService:GetInstanceRemovedSignal(TownView.TAG):Connect(function(p: Instance)
				local i = table.find(heads, p :: any)
				if i then
					table.remove(heads, i)
					table.remove(points, i)
				end
				for k, l in lights do
					if l.Parent == p and not pcall(function()
						l.Parent = nil
					end) then
						lights[k] = newLight()
					end
				end
			end)
		)
		local flickering: { [PointLight]: number } = {}
		local acc = TownView.PERIOD
		local t = 0
		table.insert(
			conns,
			RunService.Heartbeat:Connect(function(dt: number)
				t += dt
				acc += dt
				local level = TownView.level()
				if acc >= TownView.PERIOD then
					acc = 0
					local cam = workspace.CurrentCamera
					if level < 0.03 then
						table.clear(flickering)
						for _, l in lights do
							l.Enabled = false
						end
					elseif cam then
						local p = cam.CFrame.Position
						local pick = TownView.nearest(points, p.X, p.Z, TownView.MAX_LIGHTS, TownView.RADIUS)
						table.clear(flickering)
						for i, l in lights do
							local idx = pick[i]
							if idx then
								local head = heads[idx]
								if l.Parent ~= head then
									l.Parent = head
								end
								l.Enabled = true
								l.Brightness = TownView.BRIGHTNESS * level
								if head:GetAttribute("Flicker") == true then
									flickering[l] = idx
								end
							else
								l.Enabled = false
							end
						end
					end
				end
				for l, seed in flickering do
					local n = math.sin(t * 13.1 + seed) * math.sin(t * 7.3 + seed * 0.5)
					l.Brightness = TownView.BRIGHTNESS * level * (if n > 0.82 then 0.25 else 1)
				end
			end)
		)
	end)
	return function()
		alive = false
		if okInside and type(stopInside) == "function" then
			stopInside()
		end
		if okLights and type(stopLights) == "function" then
			stopLights()
		end
		if okDoors and type(stopDoors) == "function" then
			stopDoors()
		end
		for _, c in conns do
			c:Disconnect()
		end
		for _, l in lights do
			l:Destroy()
		end
	end
end

return TownView
