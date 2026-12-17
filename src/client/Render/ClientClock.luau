--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.ClientClock
-- The game clock for this client's town dressing (Render/TownLights, Render/FarTown): Shared/Time/Clock on the
-- attributes Server/Boot/DayClock publishes (ClockEpoch, ClockBase, ClockRate, ClockRealSecondsPerDay), built on the
-- first ask and rebuilt whenever one of them changes, as Client/World/Sky does for the sky. nil until the server has
-- published its clock (the lights then keep their baked look or the lamp level's night).
-- Interface: game() -> Clock.GameTime?
-- No service access at require time.

local Import = require("../Import")
local Clock = Import.shared("Time/Clock") :: typeof(require("../../shared/Time/Clock"))
local Tunables = Import.shared("Config/Tunables") :: typeof(require("../../shared/Config/Tunables"))

local ClientClock = {}

local clock: any = nil -- (Shared/Time/Clock.Clock)
local watching = false
local stale = true

local function rebuild()
	local rs = game:GetService("ReplicatedStorage")
	if type(rs:GetAttribute("ClockEpoch")) ~= "number" then
		clock = nil
		return
	end
	local rspd = rs:GetAttribute("ClockRealSecondsPerDay")
	clock = Clock.fromEngine(if type(rspd) == "number" then rspd else Tunables.get("clock.realSecondsPerDay"))
end

function ClientClock.game(): any -- (Clock.GameTime, or nil)
	if not watching then
		watching = true
		local rs = game:GetService("ReplicatedStorage")
		for _, name in { "ClockEpoch", "ClockBase", "ClockRate", "ClockRealSecondsPerDay" } do
			rs:GetAttributeChangedSignal(name):Connect(function()
				stale = true
			end)
		end
	end
	if stale then
		stale = false
		rebuild()
	end
	local c = clock
	return if c then c:game() else nil
end

return ClientClock
