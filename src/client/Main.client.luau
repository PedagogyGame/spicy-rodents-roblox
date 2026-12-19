--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Main
-- Client entry of the first playable build (owner directive 2026-11-09; BUILD_PLAN §1.3, §4.4 #5):
-- the day cycle (World/Sky), the water's look by the hour (World/WaterView, D54), what spins (World/Spinners) and the
-- loading screen first (UI/PlayMenu: server boot progress, then the climbing routes prepared on this computer), then
-- the AnimationDriver over every body (D3), the traffic ghosts (Render/VehicleView), PossessionClient (controllers,
-- cameras, devices, Reset routing) and the menu (pick Spicy Rodent, Squirrel, Townsperson, Police or Doctor;
-- PlayNet.Pick). F kicks (PlayNet.Kick) when on foot as a person. Server messages (PlayNet.Event) become toasts and
-- banners: bites, kicks, RUN OVER, KICKED OUT, and "med": what a bitten player must do (go to the hospital);
-- "doctor": a doctor's call, the warning (a banner) and the demotion (owner D30, Server/Hospital/DoctorService);
-- "idle": the idle kick's notice a minute before (owner D38, Input/StillHere pings the server on input). Render/Beacons
-- flashes the light bars of the emergency vehicles out on a call (and an ambulance out with a doctor), with the
-- ambulance's horn and doors cues (D46).
-- UI/WalletHud keeps the wallet's balance in the corner (and the pocket money and pass lines).
-- The bite-to-hospital sequence is drawn by UI/SpeechBubbles (what townspeople say) and
-- Render/MedicalView (red eyes, a patient out of sight); AnimationDriver sits a patient down and poses the people of
-- the scene and the hospital by their Act (owner D55), Render/SceneProps draws what they hold (a phone, a clipboard,
-- the drip stand, a cold cloth), and World/DeliriumView puts the haze of a bitten held body on this player's screen.
-- Inside a storm drain World/SewerAmbience gives the look, the lamps and the key hints, and rewords the
-- controls' refusals (every PossessionClient toast passes through its filter); World/SewerArt draws the
-- owner's modules near the body. Above ground World/TownAmbience plays the neighbourhood and nature ambience by the
-- clock hour and the place (owner D50), silent while SewerAmbience has the body in a drain; World/TownVoices speaks
-- each townsperson's line aloud from their body (owner D51, Roblox's text-to-speech).
-- In a gopher burrow (D53) World/BurrowAmbience gives the warm look, the glows and the soft echo, World/BurrowArt
-- draws the owner's mounds and pieces, and World/GopherView draws the gophers from the server's legs.
-- The sky lift (Client/Rides/SkyLiftView: the six cabins drawn from the shared clock) and the Lookout's telescope
-- (Client/Rides/Telescope, entered on the server's "telescope" event) start after the minigames.
-- The S2 test place runs its own S2Client and this script steps aside there.
-- Live-server robustness (W1 client review): Shift Lock is switched off (Shift is sprint); the Roblox
-- Reset button does nothing until a body is handed over (then PossessionClient routes it to the safe-
-- spot recovery); every wait on the server has a timeout and an on-screen message that works outside
-- Studio (F9 opens the Developer Console); every toast goes to the one toast line at the top.

local container = script.Parent
if container and container.Parent and container.Parent:FindFirstChild("S2Client") then
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local InputMap = require("./Input/InputMap")
local Hud = require("./UI/Hud")
local PlayMenu = require("./UI/PlayMenu")
local AnimationDriver = require("./Animation/AnimationDriver")
local PossessionClient = require("./Possession/PossessionClient")
local VehicleView = require("./Render/VehicleView")
local Beacons = require("./Render/Beacons")
local MedicalView = require("./Render/MedicalView")
local SceneProps = require("./Render/SceneProps")
local StanceView = require("./Render/StanceView")
local FlatView = require("./Render/FlatView")
local GazeView = require("./Render/GazeView")
local DuelWords = require("./UI/DuelWords")
local SpeechBubbles = require("./UI/SpeechBubbles")
local WalletHud = require("./UI/WalletHud")
local StockOptionsUI = require("./UI/StockOptionsUI")
local ItemClient = require("./UI/ItemClient")
local KiteSteer = require("./UI/KiteSteer")
local TouchButtons = require("./UI/TouchButtons")
local ClientWorld = require("./World/ClientWorld")
local MinigameClient = require("./Minigames/MinigameClient")
local Sky = require("./World/Sky")
local WaterView = require("./World/WaterView")
local Spinners = require("./World/Spinners")
local CameraRig = require("./Camera/CameraRig")
local SewerAmbience = require("./World/SewerAmbience")
local TownAmbience = require("./World/TownAmbience")
local TownVoices = require("./World/TownVoices")
local DeliriumView = require("./World/DeliriumView")
local LoungeMusic = require("./World/LoungeMusic")
local SeatGetUp = require("./World/SeatGetUp")
local BranchNookClient = require("./World/BranchNookClient")
local BranchNookView = require("./World/BranchNookView")
local SewerArt = require("./World/SewerArt")
local BurrowArt = require("./World/BurrowArt")
local BurrowAmbience = require("./World/BurrowAmbience")
local GopherView = require("./World/GopherView")
local FarTown = require("./Render/FarTown")
local SkyLiftView = require("./Rides/SkyLiftView")
local BalloonView = require("./Rides/BalloonView")
local TramView = require("./Rides/TramView")
local SneakMeter = require("./UI/SneakMeter")
local NutMeter = require("./UI/NutMeter")
local MoveDiagPanel = require("./UI/MoveDiagPanel")
local LawnReadout = require("./UI/LawnReadout")
local Telescope = require("./Rides/Telescope")
local StillHere = require("./Input/StillHere")

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

-- Shift is sprint: Shift Lock would also grab it (and sink it) when a player has it on in Settings
pcall(function()
	(Players.LocalPlayer :: any).DevEnableMouseLock = false
end)
-- the Roblox Reset button would kill the body before PossessionClient routes it: off until then
task.spawn(function()
	for _ = 1, 50 do
		if pcall(function()
			StarterGui:SetCore("ResetButtonCallback", false)
		end) then
			return
		end
		task.wait(0.2)
	end
end)

-- the day cycle, the moon and the backdrop's lights from the server's clock (World/Sky), from the first frame
local skyOk, skyErr = pcall(Sky.start)
if not skyOk then
	warn(`Client: the sky did not start: {skyErr}`)
end
-- the water's look by the clock hour, the far sea's night tint and the drifting flow and scum (World/WaterView, D54)
local waterOk, waterErr = pcall(WaterView.start)
if not waterOk then
	warn(`Client: the water look did not start: {waterErr}`)
end
-- what spins on this computer only: the alley's rooftop fan (World/Spinners)
Spinners.start()

local pickRemote: RemoteEvent? = nil
local stockOptions: StockOptionsUI.UI? = nil -- (the menu's "Stock options": Client/UI/StockOptionsUI, owner D30)
local menu: PlayMenu.Menu
menu = PlayMenu.start(function(choice: string)
	if pickRemote then
		pickRemote:FireServer(choice)
	end
end, {
	onOptions = function()
		if stockOptions then
			stockOptions.open()
		else
			menu.toast("Spicy Stock Options are not ready yet.", 3)
		end
	end,
})
local hud = Hud.start()
hud.set("Spicy Rodents: first playable build", "Loading the town…")

local world = ClientWorld.get() -- starts building the rail world in the background now
if not menu.loading(function(): boolean
	return world.railReady
end) then
	hud.set(
		"Spicy Rodents: the server did not start",
		"Press F9 (Developer Console, Server tab) and send the red lines"
	)
	return
end

local playNet = ReplicatedStorage:WaitForChild("PlayNet", 30)
local bodies = workspace:WaitForChild("Bodies", 30)
local pickR = playNet and playNet:WaitForChild("Pick", 10)
local kickR = playNet and playNet:WaitForChild("Kick", 10)
local eventR = playNet and playNet:WaitForChild("Event", 10)
if bodies == nil or pickR == nil or kickR == nil or eventR == nil then
	hud.set("Spicy Rodents", "The server did not create the town (press F9 and send the red lines)")
	menu.toast("The server did not finish starting: press F9 and send the red lines", 30)
	return
end
pickRemote = pickR :: RemoteEvent
local kickRemote = kickR :: RemoteEvent
local eventRemote = eventR :: RemoteEvent

-- the idle kick's "still here" ping (owner D38; Input/StillHere): the server removes a player with no input for 15
-- minutes (8 for the Spicy Rodent), after a quiet notice (the "idle" event) that any input clears
local idleText: string? = nil
local stillHere: StillHere.Api? = nil
local hereR = playNet and playNet:WaitForChild("Here", 10)
if hereR and hereR:IsA("RemoteEvent") then
	local here = hereR :: RemoteEvent
	local okIdle, idleErr = pcall(function()
		stillHere = StillHere.start({
			send = function()
				here:FireServer()
			end,
			clear = function()
				if idleText then
					menu.untoast(idleText)
				end
			end,
		})
	end)
	if not okIdle then
		warn(`Client: StillHere failed: {idleErr}`)
	end
end

-- (groundAt: the paws kept on the motor's own ground as drawn here, owner D56: Animation/FootGuard)
AnimationDriver.start({ container = bodies, perchAt = world.perchAt, groundAt = world.groundAt })
-- the wallet in the corner, always (the server writes the balance on the Player: Server/Economy/Credits)
local walletOk, walletErr = pcall(WalletHud.start)
if not walletOk then
	warn(`Client: WalletHud failed: {walletErr}`)
	menu.toast("The wallet display did not start: press F9 and send the red lines", 10)
end
-- Spicy Stock Options: the menu's screen and the home computer's (Server/Economy/StockOptions makes the remote)
task.spawn(function()
	local remote = (playNet :: Instance):WaitForChild("StockOptions", 30)
	if remote and remote:IsA("RemoteEvent") then
		local ok, ui = pcall(StockOptionsUI.start, remote)
		if ok then
			stockOptions = ui
		else
			warn(`Client: StockOptionsUI failed: {ui}`)
		end
	end
end)
-- the squirrel's eye over the alley's lanes, or overhead in town, while people below might see it (the server's
-- RafterService and OverheadService fill it)
local sneakOk, sneakErr = pcall(SneakMeter.start)
if not sneakOk then
	warn(`Client: SneakMeter failed: {sneakErr}`)
end
-- the owner's movement diagnostics (F8; nothing for anyone else): the server's validator numbers and this client's
local diagOk, diagErr = pcall(MoveDiagPanel.start)
if not diagOk then
	warn(`Client: MoveDiagPanel failed: {diagErr}`)
end
-- the owner's lawn readout (owner D56; /lawn in the chat or F7; nothing for anyone else): every height that decides
-- where the held squirrel is drawn, and markers at the ground rays' heights under it
local lawnOk, lawnErr = pcall(LawnReadout.start, { world = world, bodies = bodies :: Instance })
if not lawnOk then
	warn(`Client: LawnReadout failed: {lawnErr}`)
end
-- the squirrel's nuts: carried, and the hollow tree it holds (the server's Foraging/ForageService and HollowService)
local nutOk, nutErr = pcall(NutMeter.start)
if not nutOk then
	warn(`Client: NutMeter failed: {nutErr}`)
end
-- what townspeople say, and what a bitten person looks like (owner 2026-11-10)
task.spawn(function()
	local okS, errS = pcall(SpeechBubbles.start, { bodies = bodies :: Instance })
	if not okS then
		warn(`Client: SpeechBubbles failed: {errS}`)
		menu.toast("Speech bubbles did not start: press F9 and send the red lines", 10)
	end
	-- the duel's stances (Server/Combat/CombatService: a vigilante squaring up, a raised arm, a kick coming)
	local okSt, errSt = pcall(StanceView.start, { bodies = bodies :: Instance })
	if not okSt then
		warn(`Client: StanceView failed: {errSt}`)
	end
	-- people looking up at a squirrel overhead (Server/Stealth/OverheadService: the body's Gaze)
	local okG, errG = pcall(GazeView.start, { bodies = bodies :: Instance })
	if not okG then
		warn(`Client: GazeView failed: {errG}`)
	end
	-- one of the computer's squirrels knocked flat by a car (Server/Wildlife/RoadSquirrels: the body's Flat): a puff
	-- of dust and a fade
	local okF, errF = pcall(FlatView.start, { bodies = bodies :: Instance })
	if not okF then
		warn(`Client: FlatView failed: {errF}`)
	end
	local okV, errV = pcall(MedicalView.start, { bodies = bodies :: Instance })
	if not okV then
		warn(`Client: MedicalView failed: {errV}`)
		menu.toast("The infection visuals did not start: press F9 and send the red lines", 10)
	end
	local okP, errP = pcall(SceneProps.start, { bodies = bodies :: Instance })
	if not okP then
		warn(`Client: SceneProps failed: {errP}`)
	end
end)
task.spawn(function()
	-- the cars it draws are solid to the squirrel's motor (ClientWorld.cars) and, as parts, to a person's body
	VehicleView.start({ cars = world.cars })
	Beacons.start() -- (D30, D46: the emergency vehicles' light bars out on a call, the ambulance's horn and doors)
	local ghosts = VehicleView.folder()
	if ghosts then
		world.ignore({ ghosts })
	end
end)
-- the controls' toasts pass through the storm drains' wording ("No room to jump down here") once it has started
local sewer: SewerAmbience.Handle? = nil
local started, clientOrErr = pcall(PossessionClient.start, {
	bodies = bodies :: Instance,
	overview = { position = Vector3.new(0, 120, 260), lookAt = Vector3.zero },
	hud = {
		set = hud.set,
		toast = function(text: string, seconds: number?)
			menu.toast(if sewer then sewer.filter(text) else text, seconds)
		end,
		meter = hud.meter,
	},
})
if not started then
	warn(`Client: PossessionClient failed: {clientOrErr}`)
	menu.toast("The controls did not start: press F9 and send the red lines", 30)
	return
end
local client = clientOrErr :: PossessionClient.Client

-- inside a storm drain: the grade, the lamps, the echo, "E: down the drain" and "W: climb out" (World/SewerAmbience)
local okSewer, sewerOrErr = pcall(SewerAmbience.start, {
	current = client.current,
	state = client.state,
	toast = menu.toast,
})
if okSewer then
	sewer = sewerOrErr
else
	warn(`Client: SewerAmbience failed: {sewerOrErr}`)
end
-- inside a gopher burrow: the warm grade, the glows, the soft echo, the earth overhead (World/BurrowAmbience, D53)
local burrow: BurrowAmbience.Handle? = nil
local okBurrow, burrowOrErr = pcall(BurrowAmbience.start, { current = client.current, toast = menu.toast })
if okBurrow then
	burrow = burrowOrErr
else
	warn(`Client: BurrowAmbience failed: {burrowOrErr}`)
end
-- above ground: the neighbourhood and nature ambience (World/TownAmbience, owner D50): silent in a drain or a burrow
-- (the handles above say when the body is in one), in a minigame and in the paintball arena, muffled indoors
local okTown, townErr = pcall(TownAmbience.start, {
	current = client.current,
	underground = if sewer or burrow
		then function(): boolean
			return (sewer ~= nil and (sewer :: SewerAmbience.Handle).space() ~= nil)
				or (burrow ~= nil and (burrow :: BurrowAmbience.Handle).space() ~= nil)
		end
		else nil,
})
if not okTown then
	warn(`Client: TownAmbience failed: {townErr}`)
end
-- what townspeople say, also spoken aloud from their bodies (World/TownVoices, owner D51: Roblox's text-to-speech, no
-- uploads; silent where this client or the account cannot have it; never from the body this player drives)
local okVoices, voicesErr = pcall(TownVoices.start, { bodies = bodies :: Instance, current = client.current })
if not okVoices then
	warn(`Client: TownVoices failed: {voicesErr}`)
end
-- the haze of a bitten body this player holds (owner D55): blur, colour drift, vignette, a slow sway, the town muffled
local okHaze, hazeErr = pcall(DeliriumView.start, { current = client.current })
if not okHaze then
	warn(`Client: DeliriumView failed: {hazeErr}`)
end
-- inside a storm drain: the owner's modules near the body, the parts lining hidden here only (World/SewerArt)
local okArt, artErr = pcall(SewerArt.start, { current = client.current })
if not okArt then
	warn(`Client: SewerArt failed: {artErr}`)
end
-- the gopher burrows: the owner's mounds on the lawns and his tunnels and rooms near the body (World/BurrowArt), and
-- the gophers themselves, drawn from the server's legs (World/GopherView; D53)
local okBArt, bArtErr = pcall(BurrowArt.start, { current = client.current })
if not okBArt then
	warn(`Client: BurrowArt failed: {bArtErr}`)
end
local okGV, gvErr = pcall(GopherView.start, {})
if not okGV then
	warn(`Client: GopherView failed: {gvErr}`)
end
-- inside THE GILDED ACORN: the jazz, here only (World/LoungeMusic; silent until the library ids are filled in)
local okJazz, jazzErr = pcall(LoungeMusic.start, { current = client.current })
if not okJazz then
	warn(`Client: LoungeMusic failed: {jazzErr}`)
end

-- getting up from a seat (THE GILDED ACORN's, a lawn chair; owner D32): R again, Space, a step or the STAND button asks
-- the server (World/SeatGetUp, PlayNet.StandUp)
-- (a squirrel sat in a branch nook or on a hangout's ledge gets up the same way: World/BranchNookClient's perch)
local okSeat, seatErr = pcall(SeatGetUp.start, {
	current = client.current,
	toast = function(text: string)
		menu.toast(text, 4)
	end,
	perch = BranchNookClient.perch,
	perchUp = function(): boolean
		return BranchNookClient.perchUp()
	end,
})
if not okSeat then
	warn(`Client: SeatGetUp failed: {seatErr}`)
end

-- the branch nooks (owner D34): the stash's and the seat's keys and hints for the held squirrel (World/BranchNookClient)
-- and the nooks, stashes, hangouts, spurs and nodules drawn on the trees near the camera (World/BranchNookView)
local okNook, nookErr = pcall(BranchNookClient.start, { toast = menu.toast })
if not okNook then
	warn(`Client: BranchNookClient failed: {nookErr}`)
end
task.spawn(function()
	local okView, viewErr = pcall(BranchNookView.start)
	if not okView then
		warn(`Client: BranchNookView failed: {viewErr}`)
	end
end)

-- the corner store's kite in the air: A/D lean it, W/S let out and reel in (UI/KiteSteer; the server flies it)
local okKite, kiteErr = pcall(KiteSteer.start)
if not okKite then
	warn(`Client: KiteSteer failed: {kiteErr}`)
end

-- the bowling alley's games: walk up to a lane, the dartboard or the fortune teller and press E
task.spawn(function()
	local okM, errM = pcall(MinigameClient.start, {
		state = client.state,
		current = client.current,
		toast = menu.toast,
		refreshCamera = client.refreshCamera,
		flushInput = client.flushInput,
	})
	if not okM then
		warn(`Client: MinigameClient failed: {errM}`)
	end
end)

-- the sky lift's cabins (drawn here from the clock) and the Lookout's telescope (its HUD lines; no walking while
-- looking; the usual HUD and camera back after)
local okSL, errSL = pcall(SkyLiftView.start)
if not okSL then
	warn(`Client: SkyLiftView failed: {errSL}`)
end
-- the two hot air balloons (owner D48), their pilots, the stations' attendants and the birds a rider sees
local okBV, errBV = pcall(BalloonView.start)
if not okBV then
	warn(`Client: BalloonView failed: {errBV}`)
end
-- the trolley's riders on its seats as this client draws it, and its stops' prompts (owner D52)
local okTV, errTV = pcall(TramView.start)
if not okTV then
	warn(`Client: TramView failed: {errTV}`)
end
-- the town from far off (the Lookout, the cabins, the drone): far houses with roofs and lit windows, lamp dots
-- and tree crowns where the real lots have streamed out
local okFar, errFar = pcall(FarTown.start)
if not okFar then
	warn(`Client: FarTown failed: {errFar}`)
end
-- the wait for a booked cabin, counted down on the HUD (the usual HUD back once seated or given up)
pcall(SkyLiftView.watchWait, function(title: string?, hint: string?)
	if title then
		hud.set(title, hint or "")
	else
		client.refreshCamera()
	end
end)
pcall(Telescope.start, {
	hud = function(title: string?, hint: string?)
		if title then
			hud.set(title, hint or "")
		else
			client.refreshCamera()
		end
	end,
	onChange = function(on: boolean)
		InputMap.setCharacterControls(not on and client.state().device == nil)
		-- the server streams the town the telescope looks at; stepping back gives the Lookout back
		local look = if on then nil else game:GetService("ReplicatedStorage"):FindFirstChild("SkyLiftLook")
		if look and look:IsA("RemoteEvent") then
			look:FireServer("off")
		end
	end,
})

-- keep the help panel in step with vehicles and the drone
local lastDevice: string? = nil
game:GetService("RunService").Heartbeat:Connect(function()
	-- the orbit camera owns the mouse on foot; the menu needs the cursor back while it is up
	CameraRig.wantCursor("menu", menu.isOpen())
	local d = client.state().device
	if d ~= lastDevice then
		lastDevice = d
		menu.setDevice(d)
	end
end)

local function kickKey(keyName: string)
	-- (not while a minigame is open: F and gamepad X are that game's keys then)
	if InputMap.kicks(keyName, Players.LocalPlayer:GetAttribute("InMinigame")) then
		local st = client.state()
		if st.species == "human" and st.device == nil then
			kickRemote:FireServer()
		elseif st.variant == "spicy" and st.device == nil then
			-- the rodent's feint (Server/Combat/CombatService): a pretend lunge
			local duel = playNet and playNet:FindFirstChild("Duel")
			if duel and duel:IsA("RemoteEvent") then
				duel:FireServer("feint")
			end
		elseif keyName == "F" then
			menu.toast(
				if st.device == "ride"
					then "No kicking from a sky-lift cabin"
					elseif st.device then "Get out first (E), then F kicks"
					elseif st.species then "Only people can kick: animals pounce with a left click"
					else "Pick a body from the menu first (M)",
				2
			)
		end
	end
end
UIS.InputBegan:Connect(function(io: InputObject, processed: boolean)
	if not InputMap.ignore(io, processed) then
		kickKey(io.KeyCode.Name)
	end
end)
InputMap.onKey(kickKey) -- (the touch screen's KICK and FEINT: UI/TouchButtons)

-- the touch screen's buttons for the keys (owner D40): each press is the key's own (InputMap.tap / hold)
TouchButtons.start({
	state = function(): TouchButtons.Context
		local st = client.state()
		return TouchButtons.contextOf(st, Telescope.active(), Players.LocalPlayer:GetAttribute("InMinigame") ~= nil)
	end,
	telescope = function(verb: string)
		if verb == "back" then
			Telescope.leave()
		else
			Telescope.zoomBy(if verb == "zoomIn" then 1 else -1)
		end
	end,
})

eventRemote.OnClientEvent:Connect(function(msg: { [string]: any })
	local kind = msg.kind
	if kind == "picked" then
		menu.close()
		local names = {
			rodent = "You are the SPICY RODENT. Bite people!",
			squirrel = "You are a squirrel. Climb something!",
			townsperson = "You are a townsperson. F kicks the rodent.",
			police = "You are a police officer. Your patrol car is right here: press E.",
			doctor = "You are a doctor. The ambulances are right here: wait for a call.",
		}
		menu.toast(if msg.note then tostring(msg.note) else (names[msg.role] or "Here you go"), 4)
	elseif kind == "refused" then
		menu.toast(tostring(msg.text), 3)
	elseif kind == "telescope" then
		-- the Lookout's telescope (Server/Rides/SkyLiftService): look through the baked one
		local exp = workspace:FindFirstChild("Expansion")
		local hill = exp and exp:FindFirstChild("F4") and (exp :: any).F4:FindFirstChild("f3_hilltop")
		local scope = hill and hill:FindFirstChild("Telescope", true)
		local post = workspace:FindFirstChild("SkyLiftService")
		local prompt = post
			and post:FindFirstChild("TelescopePost")
			and (post :: any).TelescopePost:FindFirstChild("SkyLiftPrompt", true)
		if scope == nil or not Telescope.enter(scope, prompt) then
			menu.toast(tostring(msg.text or "The telescope has not loaded yet"), 3)
		end
	elseif kind == "item" then
		-- a corner-store item that needs this screen (the chalk's words, the camera's shot): UI/ItemClient
		ItemClient.handle(msg, menu.toast)
	elseif kind == "notice" then
		-- something the game did to you that you should read (a bowling ball knocked you off a lane)
		menu.toast(tostring(msg.text), 4)
	elseif kind == "idle" then
		-- the idle kick's notice (owner D38: Input/StillHere): up until any input, or the server's clear
		if msg.clear then
			if idleText then
				menu.untoast(idleText)
			end
			if stillHere then
				stillHere.warn(false)
			end
		else
			idleText = tostring(msg.text)
			menu.toast(idleText :: string, if type(msg.secs) == "number" then msg.secs else 60)
			if stillHere then
				stillHere.warn(true)
			end
		end
	elseif kind == "bite" then
		menu.toast(`CHOMP! "{msg.line}"   +{msg.delta} Power   ({msg.bites} bites)`, 2.5)
	elseif kind == "bitten" then
		menu.toast(`The rodent bit you! You shout: "{msg.line}"`, 2.5)
	elseif kind == "doctor" then
		-- a doctor's call, a warning, the demotion (D30): the ones that matter most take the middle of the screen
		local text = tostring(msg.text)
		if msg.demoted then
			menu.banner("NOT A DOCTOR ANY MORE", text, 5)
		elseif msg.banner then
			menu.banner("DOCTOR", text, 4)
			menu.toast(text, 6)
		else
			menu.toast(text, 4)
		end
	elseif kind == "med" then
		-- the bite-to-hospital sequence: what is happening to you and what to do about it
		menu.toast(tostring(msg.text), if type(msg.secs) == "number" then msg.secs else 6)
	elseif kind == "kick" then
		if msg.hit then
			menu.toast(
				if (msg.health or 0) <= 0
					then `KICK! The {msg.target} is knocked out.`
					else `KICK! The {msg.target} has {msg.health} health left.`,
				2.5
			)
		else
			menu.toast("Kick missed: get right next to it, facing it", 1.5)
		end
	elseif kind == "hurt" then
		menu.toast(`{DuelWords.hurt(msg.by)}: {msg.health} health left`, 2.5)
	elseif kind == "duel" then
		local words = DuelWords.news(msg.what, msg.zone == true)
		if words then
			menu.toast(words, 1.8)
		end
	elseif kind == "died" then
		menu.banner(tostring(msg.title), tostring(msg.line), 3.5)
		task.delay(3.5, function()
			menu.open()
		end)
	end
end)

hud.set("Spicy Rodents: first playable build", "Pick who to play from the menu")
