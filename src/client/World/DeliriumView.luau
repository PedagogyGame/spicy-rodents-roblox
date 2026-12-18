--!strict
-- StarterPlayer.StarterPlayerScripts.Client.World.DeliriumView
-- The haze on this player's screen while the body they hold is bitten (owner D55, 2026-12-18: "a growing hazy
-- delerious thing happen to you as the player, that forces you to sit down, and disables you, before you go to the
-- hospital"). The server writes the haze's ramp on the body (Server/Infection/InfectionService: HazeFrom, HazeTo,
-- HazeT0, HazeT1 in server time, HazePhase, Ward while the controls are taken); Infection/Delirium gives the level now
-- and what it looks like, and this module puts it on the screen, this client only:
--   * a BlurEffect and a ColorCorrectionEffect in Lighting ("Delirium*"): the blur, the greyer colour drifting slowly
--     warm and cool, a little less contrast;
--   * a vignette: four soft dark edges (a ScreenGui of gradient frames, nothing uploaded);
--   * the camera swaying a little about its view (after the camera rigs, Camera + 3: a turn of at most a degree and a
--     half, slower than half a cycle a second);
--   * the town muffled: an EqualizerSoundEffect "Haze" on the town ambience's SoundGroup (World/TownAmbience.GROUP) and
--     the town voices' fader (World/TownVoices.RIG's AudioFader "Volume") turned down a little, both put back after;
--   * in the ambulance (the body's Med "transit": it rides out of sight under the street), a soft dark cover with a word,
--     so the camera's view from under the ground is never seen;
--   * while the controls are taken (Ward), a line at the bottom says so.
-- MILD (photosensitivity): nothing flashes or strobes; the level is eased (EASE per second) so a new ramp from the
-- server never steps the picture; every wave is Infection/Delirium's (under its MAX_HZ).
-- Interface: EASE; COVER (the cover's darkness); EDGE (the vignette's depth, share of the screen); coverWant(med,
--   ward) -> 0..1 (pure); edgeAlpha(vignette) -> transparency (pure); start(ctx { current: () -> Model? }) -> { stop }
-- No side effects on require.

local Import = require("../Import")
local Delirium = Import.shared("Infection/Delirium") :: typeof(require("../../shared/Infection/Delirium"))

local DeliriumView = {}

type Look = typeof(Delirium.look(0, 0))
type Ramp = typeof(Delirium.ramp({ state = "released" }, 0))

DeliriumView.EASE = 1.5 -- 1/s: the shown level eases toward the ramp's
DeliriumView.COVER = 0.88 -- the cover's darkness in the ambulance
DeliriumView.COVER_EASE = 2.5 -- 1/s
DeliriumView.EDGE = 0.32 -- the vignette's edges reach this share of the screen in
DeliriumView.BIND = "DeliriumCamera"
DeliriumView.WORDS = table.freeze({
	ride = "In the ambulance...",
	held = "Too dizzy to move. Help is on the way.",
})

-- coverWant(med, ward): how dark the cover is wanted: the body rides in the ambulance out of sight
function DeliriumView.coverWant(med: any, ward: any): number
	return if med == "transit" and ward == true then DeliriumView.COVER else 0
end

-- edgeAlpha(vignette): the transparency at the very edge of the screen for a vignette of `vignette` (0..1)
function DeliriumView.edgeAlpha(vignette: number): number
	return 1 - math.clamp(vignette, 0, 1)
end

export type Handle = { stop: () -> () }
export type Ctx = { current: () -> Model? }

function DeliriumView.start(ctx: Ctx): Handle
	local RunService = game:GetService("RunService")
	local Lighting = game:GetService("Lighting")
	local SoundService = game:GetService("SoundService")
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer

	local blur = Instance.new("BlurEffect")
	blur.Name = "DeliriumBlur"
	blur.Size = 0
	blur.Enabled = false
	blur.Parent = Lighting
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "Delirium"
	grade.Enabled = false
	grade.Parent = Lighting

	local gui = Instance.new("ScreenGui")
	gui.Name = "Delirium"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")
	local grads: { UIGradient } = {}
	-- top, bottom, left, right: each fades from dark at the edge to nothing inward
	for i, spec in
		{
			{ size = UDim2.fromScale(1, DeliriumView.EDGE), pos = UDim2.fromScale(0, 0), rot = 90 },
			{
				size = UDim2.fromScale(1, DeliriumView.EDGE),
				pos = UDim2.fromScale(0, 1 - DeliriumView.EDGE),
				rot = -90,
			},
			{ size = UDim2.fromScale(DeliriumView.EDGE, 1), pos = UDim2.fromScale(0, 0), rot = 0 },
			{
				size = UDim2.fromScale(DeliriumView.EDGE, 1),
				pos = UDim2.fromScale(1 - DeliriumView.EDGE, 0),
				rot = 180,
			},
		}
	do
		local f = Instance.new("Frame")
		f.Name = `Edge{i}`
		f.BackgroundColor3 = Color3.fromRGB(10, 8, 18)
		f.BorderSizePixel = 0
		f.Size = spec.size
		f.Position = spec.pos
		f.BackgroundTransparency = 0
		local g = Instance.new("UIGradient")
		g.Rotation = spec.rot
		g.Transparency = NumberSequence.new(1)
		g.Parent = f
		f.Parent = gui
		table.insert(grads, g)
	end
	local cover = Instance.new("Frame")
	cover.Name = "Cover"
	cover.Size = UDim2.fromScale(1, 1)
	cover.BackgroundColor3 = Color3.fromRGB(14, 16, 30)
	cover.BackgroundTransparency = 1
	cover.BorderSizePixel = 0
	cover.Parent = gui
	local words = Instance.new("TextLabel")
	words.Name = "Words"
	words.BackgroundTransparency = 1
	words.AnchorPoint = Vector2.new(0.5, 1)
	words.Position = UDim2.fromScale(0.5, 0.9)
	words.Size = UDim2.new(0.8, 0, 0, 36)
	words.Font = Enum.Font.GothamMedium
	words.TextSize = 22
	words.TextColor3 = Color3.fromRGB(235, 235, 245)
	words.TextStrokeTransparency = 0.6
	words.TextTransparency = 1
	words.Text = ""
	words.Parent = gui

	-- the town's sounds, muffled (found lazily: World/TownAmbience and World/TownVoices make them at their own start)
	local eq: EqualizerSoundEffect? = nil
	local fader: Instance? = nil
	local faderBase: number? = nil
	local function sounds(muffle: number)
		if eq == nil or eq.Parent == nil then
			local group = SoundService:FindFirstChild("TownAmbience")
			if group and group:IsA("SoundGroup") then
				local e = Instance.new("EqualizerSoundEffect")
				e.Name = "Haze"
				e.LowGain, e.MidGain, e.HighGain = 0, 0, 0
				e.Priority = 1
				e.Parent = group
				eq = e
			end
		end
		local e = eq
		if e then
			e.HighGain = -20 * muffle
			e.MidGain = -7 * muffle
			e.Enabled = muffle > 0.001
		end
		if fader == nil or (fader :: Instance).Parent == nil then
			local rig = SoundService:FindFirstChild("TownVoices")
			fader = if rig then rig:FindFirstChild("Volume") else nil
			faderBase = nil
		end
		local f = fader
		if f then
			pcall(function()
				local fd = f :: any
				if faderBase == nil then
					faderBase = fd.Volume
				end
				fd.Volume = (faderBase :: number) * (1 - 0.45 * muffle)
				if muffle <= 0.001 then
					faderBase = nil -- (back at its own level: whatever turns it next is not undone)
				end
			end)
		end
	end

	local shown = 0
	local coverShown = 0
	local look: Look? = nil
	local quiet = true
	local function frame(dt: number)
		local body = ctx.current()
		local target = 0
		local med, ward = nil, nil
		if body then
			local from, to, t0, t1 =
				body:GetAttribute("HazeFrom"),
				body:GetAttribute("HazeTo"),
				body:GetAttribute("HazeT0"),
				body:GetAttribute("HazeT1")
			if type(from) == "number" and type(to) == "number" and type(t0) == "number" and type(t1) == "number" then
				local r: Ramp = { phase = "", from = from, to = to, t0 = t0, t1 = t1, locked = false }
				target = Delirium.level(r, workspace:GetServerTimeNow())
			end
			med, ward = body:GetAttribute("Med"), body:GetAttribute("Ward")
		end
		shown += (target - shown) * (1 - math.exp(-dt * DeliriumView.EASE))
		if math.abs(target - shown) < 0.002 then
			shown = target
		end
		local wantCover = DeliriumView.coverWant(med, ward)
		coverShown += (wantCover - coverShown) * (1 - math.exp(-dt * DeliriumView.COVER_EASE))
		if math.abs(wantCover - coverShown) < 0.002 then
			coverShown = wantCover
		end
		local active = shown > 0.001 or coverShown > 0.001 or ward == true
		if not active then
			look = nil
			if not quiet then
				quiet = true
				blur.Enabled, grade.Enabled, gui.Enabled = false, false, false
				sounds(0)
			end
			return
		end
		quiet = false
		local l = Delirium.look(shown, os.clock())
		look = l
		blur.Enabled = l.blur > 0.05
		blur.Size = l.blur
		grade.Enabled = true
		grade.Saturation = l.saturation
		grade.Contrast = l.contrast
		grade.Brightness = l.brightness
		grade.TintColor = Color3.new(l.tint[1], l.tint[2], l.tint[3])
		gui.Enabled = true
		local edge = DeliriumView.edgeAlpha(l.vignette)
		for _, g in grads do
			g.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, edge),
				NumberSequenceKeypoint.new(1, 1),
			})
		end
		cover.BackgroundTransparency = 1 - coverShown
		if coverShown > 0.2 then
			words.Text = DeliriumView.WORDS.ride
			words.TextTransparency = 1 - math.min(1, coverShown / DeliriumView.COVER)
		elseif ward == true then
			words.Text = DeliriumView.WORDS.held
			words.TextTransparency = 0.25
		else
			words.TextTransparency = 1
		end
		sounds(l.muffle)
	end
	local conn = RunService.RenderStepped:Connect(frame)
	-- the sway, after every camera rig has written the camera this frame (they compute it afresh each frame, so the
	-- turn is never carried into the next)
	RunService:BindToRenderStep(DeliriumView.BIND, Enum.RenderPriority.Camera.Value + 3, function()
		local l = look
		local camera = workspace.CurrentCamera
		if l and camera and (math.abs(l.roll) > 1e-4 or math.abs(l.pitch) > 1e-4) then
			camera.CFrame = camera.CFrame * CFrame.Angles(l.pitch, 0, l.roll)
		end
	end)
	return {
		stop = function()
			conn:Disconnect()
			pcall(function()
				RunService:UnbindFromRenderStep(DeliriumView.BIND)
			end)
			sounds(0)
			if eq then
				eq:Destroy()
			end
			blur:Destroy()
			grade:Destroy()
			gui:Destroy()
		end,
	}
end

return DeliriumView
