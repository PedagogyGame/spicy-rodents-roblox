--!strict
-- ReplicatedStorage.Shared.Config.Tunables
-- Every gameplay number with unit, range and source; stud conversion on read; live overrides
-- (BUILD_PLAN §3.8, transcribed). Ladder numbers (score weights, kick reward, offer timeout, the 30 %
-- rule, re-entry delay, police slots, rank gate, jail) live in Roles/Ladder.params, not here.
-- Pure: the engine binder that mirrors leaves onto ReplicatedStorage.TunablesLive attributes (dev
-- only) calls applyOverrides; nothing here touches the engine. No side effects on require.
-- Interface: get(path) (studs for length units), raw(path) (authored units), meta(path) -> {unit, src, default},
--            onChanged(path, fn) -> Connection, applyOverrides(map) -> (applied, errors), diff() -> {Change},
--            reset(), paths()

local Signal = require("../Util/Signal")
local TunableMeta = require("./TunableMeta")

export type Leaf = { v: any, unit: string?, src: string? }
export type Change = { path: string, from: any, to: any }

local Tunables = {}

-- stylua: ignore start
Tunables.tree = {
	clock = { realSecondsPerDay = { v = 1014, unit = "s", src = "owner D49 2026-12-17: days 29% slower, 16.9 min (was 720 s, owner 2026-11-10; 72 s brief v2 §15 dec 10)" },
	          weeksPerCycle = { v = 6 }, winterWeek = { v = 6 }, lunarMonthDays = { v = 29.53 },
	          dayCurve = { v = { night = 0.20, sunrise = 0.10, goldenAm = 0.12, day = 0.30, goldenPm = 0.12, sunset = 0.10, blue = 0.06 } } },
	squirrel = { walk = { v = 7.2, unit = "u/s", src = "owner 2026-11-10 (v5.4: 8.0)" }, sprint = { v = 13.2, unit = "u/s", src = "owner 2026-11-10 (v5.4: 16.8)" },
	             sprintSeconds = { v = 4, unit = "s", src = "owner 2026-11-10: sprint bursts" }, sprintRefillS = { v = 9, unit = "s" },
	             stalk = { v = 1.65, unit = "u/s" }, gravity = { v = 30, unit = "u/s2" },
	             leapFwd = { v = 16.5, unit = "u/s" }, leapUp = { v = 12.8, unit = "u/s" },
	             grabRadius = { v = 3.4, unit = "u" }, maxTransferGap = { v = 3.15, unit = "u" },
	             autoSwitch = { v = 0.48, unit = "u" }, explicitTransfer = { v = 1.7, unit = "u" },
	             shoulderHeight = { v = 1.2, unit = "st", src = "brief §2; decision 8" },
	             chaseLockRange = { v = 30, unit = "u", src = "brief v2 §8: forward-locked camera while chasing a squirrel" },
	             stalkOnTrunk = { v = false, src = "squirrel_abilities §5.1: stalk never engages on a trunk (rev 4)" } },
	pounce = { cooldown = { v = 0.7, unit = "s" }, window = { v = 0.78, unit = "s" },
	           windup = { v = 0.12, unit = "s", src = "brief §8 (new)" }, recovery = { v = 0.35, unit = "s" },
	           contactHuman = { v = 1.38, unit = "u" }, chanceUnaware = { v = 0.955 }, chanceAware = { v = 0.035 } },
	rodent = { maxHealth = { v = 100 }, kick = { v = 55 }, baton = { v = 50 }, shove = { v = 40 }, defenderMult = { v = 1.5 },
	           drainPerDay = { v = 1, unit = "hp/game day", src = "brief v2 §8" },
	           healOnBite = { v = { human = 10, squirrel = 20 }, unit = "hp", src = "brief v2 §8" },
	           regenStalk = { v = 0.02, unit = "hp/s", src = "D33 rev 4" }, regenHollow = { v = 0.08, unit = "hp/s", src = "D33 rev 4" },
	           fedWindowDays = { v = 1, unit = "game days", src = "D33 rev 4: regen only while fed; the drain only while unfed" },
	           iFrames = { v = 0.6, unit = "s" },
	           fallDamage = { v = 0, src = "routes Q7; v5.4 has none" }, biteDanceEvery = { v = 10, src = "squirrel_abilities §10" },
	           chiliRushPerPepper = { v = 30, unit = "s" }, chiliRushCap = { v = 90, unit = "s" },
	           chiliRushSpeed = { v = 1.6, src = "ground, rail and duct; not while stalking" }, chiliPounceMult = { v = 1.12 },
	           chiliLeapFwd = { v = 18.5, unit = "u/s" }, chiliGaitMult = { v = 1.14 }, chiliEyeEmissive = { v = 1.65 },
	           biteCents = { v = 100, unit = "Spicy cents", src = "v5.4 +10 coins per successful bite (dec 20; rev 4, CR3 VD-3); owner D31: S$1.00" },
	           waterGunStunSecs = { v = 1.3, unit = "s", src = "brief v2 §13a; once per player (Q11)" } },
	alert = { radiusU = { v = 40, unit = "u" }, ttl = { v = 90, unit = "s" },
	          kickMult = { v = 1.25, src = "hidden strength boost; must stay below 1.82 (D33)" },
	          swingBias = { v = 2.0, src = "response weights toward swing/kick" },
	          bitePenalty = { v = 0.05, src = "second bite near a fresh one is close to impossible" },
	          -- owner 2026-11-19 (#11): "Do not limit their pursuit radius; instead, require a distance of two average blocks
	          -- for them to lose track of you" (was: officers within 2 blocks chase, leashed 5 blocks round the bite)
	          policeSend = { v = 2, src = "the nearest available NPC officers sent after the biter, wherever they are" },
	          policeLoseBlocks = { v = 2, src = "an officer loses track of the rodent once it is more than this many blocks from them" },
	          blockLenU = { v = 176, unit = "u", src = "Q16, measured: the town's grid roads are 440 studs apart (rd_001/004/007, rd_010/013/016)" } },
	-- The duel between the rodent and a person (brief v2 §8 "Combat dynamics", "Vigilantes"; owner playtest 2026-11-18:
	-- "people that are extra aggressive and extra successful in landing blows against you, and extra resistant of being
	-- bitten. Still possible, but harder"). Per temperament: calm, wary, and tough (the vigilantes, human.vigilanteShare).
	-- Combat/CombatRules reads these; the duel simulation (tests/unit/combat_duel_sim.spec.luau) holds the balance:
	-- on a real link (100 and 150 ms round trips, the motor's pounce along the body's heading) a skilled rodent beats a
	-- vigilante 25-45 % of the time and a calm person 70-90 %; a straight sprint loses to a vigilante almost always. Times in seconds, chances 0-1, reaches in studs.
	duel = { waryShare = { v = 0.3, src = "combat build default: the rest of the townspeople who are not vigilantes are calm" },
	         notice = { v = { calm = 1.0, wary = 1.15, tough = 1.35 }, src = "spot range multiplier: a tough person notices sooner" },
	         react = { v = { calm = 0.3, wary = 0.26, tough = 0.2 }, unit = "s", src = "the reaction window: from the pounce's tell to a raised arm (narrower on a tough person)" },
	         windup = { v = { calm = 0.58, wary = 0.5, tough = 0.4 }, unit = "s", src = "a kick's wind-up (v5.4 0.58); a swing takes swingWindupMult of it" },
	         recover = { v = { calm = 0.6, wary = 0.5, tough = 0.3 }, unit = "s", src = "after a strike at a rodent in reach (dodged or not): the opening a bite lands in" },
	         whiffRecover = { v = { calm = 0.6, wary = 0.55, tough = 0.8 }, unit = "s", src = "after a blow at nothing (the rodent out of reach): overbalanced, the opening a skilled rodent draws" },
	         flinchSecs = { v = 0.5, unit = "s" },
	         backSecs = { v = 1.2, unit = "s", src = "backing away with an arm up" },
	         stepIn = { v = { calm = 0, wary = 2, tough = 6 }, unit = "st/s", src = "how fast a person steps in while winding up" },
	         strikeHit = { v = { calm = 0.55, wary = 0.62, tough = 0.8 }, src = "a strike's chance to land on a rodent in reach" },
	         biteUnaware = { v = { calm = 1.0, wary = 0.95, tough = 0.8 }, src = "times pounce.chanceUnaware" },
	         biteOpen = { v = { calm = 0.22, wary = 0.35, tough = 0.22 }, src = "a bite in the reaction window, a flinch, a recovery or a turned back" },
	         biteRunner = { v = { calm = 0.15, wary = 0.2, tough = 0.2 }, src = "a bite at the heels of a running person: most shake it off" },
	         biteGuard = { v = { calm = 0.04, wary = 0.03, tough = 0 }, src = "a bite into a raised arm (brief: it does not land)" },
	         readFeint = { v = { calm = 0.15, wary = 0.3, tough = 0.5 }, src = "the chance a feint is read: then the person hits back (counter)" },
	         strikeRate = { v = { calm = 0.25, wary = 0.6, tough = 1.6 }, unit = "/s", src = "how often a person strikes unprompted at a rodent in reach" },
	         entryStrike = { v = { calm = 0.35, wary = 0.6, tough = 0.85 }, src = "the chance a squared-up person strikes at a rodent coming into reach (a straight run is readable)" },
	         guardUp = { v = { calm = 0.85, wary = 0.9, tough = 1 }, src = "the chance a squared-up person's arm is already up when a pounce comes (the rest are open until they react)" },
	         respond = { v = { calm = { flee = 0.35, back = 0.17, flinch = 0.08, swing = 0.25, kick = 0.15 },
	                           wary = { flee = 0.15, back = 0.25, flinch = 0.15, swing = 0.25, kick = 0.2 },
	                           tough = { flee = 0, back = 0.05, flinch = 0.05, swing = 0.35, kick = 0.55 } },
	                     src = "brief: flinch, swing, kick, back away or flee by awareness and nerve; vigilantes never flee" },
	         nerveJitter = { v = 0.15, src = "each person's nerve differs a little from their temperament's" },
	         engage = { v = 30, unit = "st", src = "a person this close to a rodent they have seen takes part in the duel" },
	         -- the duel's noticing is the town's perception (combat review, 19 Nov: "a person notices the rodent within 17
	         -- studs whatever way they face"): seen in the view cone (human.spotRange x notice), heard when it moves faster
	         -- than a creep, felt only when it brushes them; a rodent overhead is the overhead watch's (Stealth/OverheadWatch)
	         quietSpeed = { v = 8, unit = "st/s", src = "a rodent no faster than this is silent (ground stalk 4.1, rail stalk 3; walk 18): Stealth/RafterWatch.C.stalkSpeed" },
	         hear = { v = 21.5, unit = "st", src = "v5.4 noiseDist 8.6 u: a rodent moving faster than a creep is heard this near, x notice" },
	         brush = { v = 4, unit = "st", src = "this near a person feels the rodent whatever it does (was v5.4 peripheral 6.8 u = 17 st)" },
	         tellHeard = { v = { calm = 0.35, wary = 0.45, tough = 0.55 }, src = "the chance a person who has not noticed the rodent hears a pounce's wind-up within duel.threat and turns at the last moment (alarmed: Combat/Duel): a stalk is still possible, but harder" },
	         overheadY = { v = 10, unit = "st", src = "v5.4 lowY 4 u: higher over a person's feet than this the duel does not see it (the overhead watch does)" },
	         threat = { v = 13, unit = "st", src = "a tell further off than this does not make anyone react" },
	         kickReach = { v = 6.6, unit = "st", src = "human.kickReach 2.65 u in studs" }, swingReach = { v = 5, unit = "st" },
	         swingDamage = { v = 35, src = "a swat: less than a kick (rodent.kick 55)" }, swingWindupMult = { v = 0.7 },
	         batonDamage = { v = 50, src = "rodent.baton" },
	         recoveryHit = { v = 0.15, src = "extra chance to land a strike on a rodent recovering from a pounce" },
	         counterHit = { v = 0.2, src = "extra chance on the counter to a read feint (the brief's free hit)" },
	         counterWindupMult = { v = 0.5 }, counterLunge = { v = 3, unit = "st" },
	         boostHit = { v = 0.1, src = "the hidden strength boost near a fresh bite (alert.kickMult is its damage)" },
	         zigzagMiss = { v = 0.45, src = "a full zig-zag takes this off a strike's chance" },
	         zigzagSecs = { v = 1.5, unit = "s", src = "the history the zig-zag is read from" },
	         zigzagRate = { v = 2, unit = "/s", src = "lateral reversals a second for a full zig-zag" },
	         zigzagLateral = { v = 8, unit = "st/s", src = "a sideways speed under this is no zig-zag" },
	         feintCost = { v = 0.34, src = "of the rodent's feint meter (1): three feints from full" },
	         feintRefill = { v = 0.08, unit = "/s" }, feintRecover = { v = 0.4, unit = "s", src = "no pounce for this long after a feint" },
	         approach = { v = 14, unit = "st/s", src = "a tough person closing on the rodent (v5.4 defend 5.6 u/s)" },
	         backSpeed = { v = 6, unit = "st/s" },
	         contact = { v = 3.5, unit = "st", src = "Combat/PlayRules BITE_RANGE" }, contactHeight = { v = 5, unit = "st" },
	         rewind = { v = 0.15, unit = "s", src = "D20: a pounce's window widened by up to this for the link" },
	         launchSlack = { v = 0.05, unit = "s", src = "one movement packet: the motor's launch may be seen this much (plus rewind) before when the click said" },
	         launchLate = { v = 0.13, unit = "s", src = "the motor's launch may be dated this much after when the click said (the frame the wind-up ends in and the duel's step; never the link's jitter: both are dated on the movement packets' clock)" },
	         motorFresh = { v = 0.2, unit = "s", src = "a motor state older than this bites nobody (the rodent's packets stopped)" },
	         lagMax = { v = 0.2, unit = "s", src = "a bite is judged against the person as the rodent's player saw them, up to this far back (the link's round trip)" },
	         -- owner 2026-11-18 (second playtest): "none on the scene attacked me initially, i would like more of that"
	         rally = { v = { calm = { attack = 0.15, back = 0.6, flee = 0.25 }, wary = { attack = 0.7, back = 0.3, flee = 0 }, tough = { attack = 1 } },
	                   src = "how people on the scene of a bite (or a group the rodent sets on) turn on it: wary and tough attack, calm mostly back off and shout; near a fresh bite attack is alert.swingBias times as likely" },
	         rallySecs = { v = 8, unit = "s", src = "one who turned on the rodent goes after it this long, striking as soon as it is in reach" },
	         sceneRadius = { v = 35, unit = "st", src = "the people in sight of a bite this near the victim turn on the rodent" },
	         groupRadius = { v = 12, unit = "st", src = "a group: people this near the one the rodent sets on (or where its pounce starts)" },
	         groupMin = { v = 3, src = "this many in a group and they turn on the rodent together" },
	         -- owner 2026-11-19 (#10): "Keep them hidden until provoked, with the exception that a few become visible once
	         -- you reach a 40% bitten rate"
	         revealShare = { v = 0.4, src = "once this share of the townspeople have a bite on them, a few vigilantes show their stance" },
	         revealCount = { v = 3, src = "how many: the vigilantes nearest a rodent in play" } },
	-- Power numbers live in Rodent/PowerRules.TABLE (brief v2 §15, verbatim v5.4; golden-tested). These
	-- leaves are read-only mirrors for the tuning panel; PowerRules is the authority.
	power = { bitePerson = { v = 100 }, bitePersonHigh = { v = 150 }, highAboveGroundU = { v = 1.6, src = "v5.4 uses absolute Y > 4; Q23" },
	          biteOfficer = { v = 130 }, convertSquirrel = { v = 90 }, batonHit = { v = -19 }, pedestrianKick = { v = -19, src = "v5.4 same function; Q23" },
	          catHit = { v = -12 }, fadeAfterActiveMin = { v = 10 }, fadePct = { v = 0.15, src = "rounded up; repeats" },
	          stages = { v = { feral = 0, rabid = 600, super = 1500 } }, hudMax = { v = 1500 } },
	human = { spotRange = { v = 14.5, unit = "u" }, kickReach = { v = 2.65, unit = "u" }, kickWindup = { v = 0.58, unit = "s" },
	          vigilanteShare = { v = 0.08, src = "brief §8" }, crouchHeightMult = { v = 0.6, src = "paintball crouch" },
	          reportRange = { v = 25, unit = "u", src = "true sighting report (v2 §13a)" },
	          noiseSpeedStalk = { v = 2.5, unit = "u/s", src = "squirrel_abilities §5.2 (rev 4)" },
	          noiseSpeed = { v = 4.7, unit = "u/s", src = "squirrel_abilities §5.2" },
	          sprintStaminaS = { v = 10, unit = "s", src = "D35 (rev 4)" }, staminaRefillS = { v = 15, unit = "s", src = "D35" },
	          sodaSecs = { v = 45, unit = "s", src = "D35: unlimited sprint" }, iceCreamSecs = { v = 30, unit = "s", src = "D35" } },
	infection = { squirrelSharePer = { v = 25 / 7 }, squirrelShareCap = { v = 25 }, matureSecs = { v = 1500 },
	              criticalTown = { v = 50 }, criticalStaffFrac = { v = 0.5 }, criticalPatientFrac = { v = 0.5 },
	              infectedStaffCureMult = { v = 1.5 },
	              recentBiteSecs = { v = 0, unit = "s", src = "owner 2026-11-10: the hospital is the only cure; 0 = no instant cure on rodent death (was 60, brief v2 §8)" },
	              newRodentPct = { v = 0.5, unit = "%", src = "v2 §8: infection resets to the new rodent alone" },
	              -- the bite-to-hospital sequence (owner 2026-11-10; Infection/InfectionRules reads these)
	              immediateChance = { v = 0.45, src = "owner: sometimes they collapse right away, sometimes symptoms show later" },
	              collapseAfterSecs = { v = { 1.5, 4 }, unit = "s", src = "they run a short way first" },
	              incubateSecs = { v = { 15, 35 }, unit = "s", src = "owner: symptoms a bit later; D55: the whole story is 264 s, so 15-35 (was 40-120; v5.4 red eyes at 120 s)" },
	              symptomSecs = { v = { 6, 12 }, unit = "s", src = "red eyes and a stagger before the walk-in or the collapse (D55: was 8-20)" },
	              deliriumSecs = { v = { 25, 35 }, unit = "s", src = "owner D55: a held person's haze grows this long from the tell to the forced sit" },
	              walkInChance = { v = 0.5 },
	              walkInSpeed = { v = 3.6, unit = "u/s", src = "the top of the walk-in's uneven pace (55 to 100 % of this): a brisk stagger at a walk. At 4.4 every swing peaked in the run clip and the sick person jogged in" },
	              walkInMaxDist = { v = 1100, unit = "u", src = "a longer walk than this ends in a collapse instead" },
	              dispatchDelaySecs = { v = { 9, 15 }, unit = "s", src = "D55: the bystander comes over, checks and phones for help (v5.4 waits 9 to 19 s; was 4-10)" },
	              crewSpeed = { v = 3.45, unit = "u/s", src = "hospital_police_infection §7.5 walkTime = len / 3.45" },
	              crewRunSpeed = { v = 7.6, unit = "u/s", src = "the crew hurries to a patient far from the road, no faster than a running person; further than this pace reaches in the time allowed, the patient is taken in out of sight" },
	              assessSecs = { v = { 2.1, 5 }, unit = "s", src = "§7.5 assess 2.1 / 3.3 / 5.0" }, loadSecs = { v = 3, unit = "s", src = "§7.5 load 2.15 / 3.25" },
	              ambulanceTimeoutSecs = { v = 150, unit = "s", src = "no ambulance by then: the patient is taken in anyway (nobody is left on the pavement)" },
	              transitMaxSecs = { v = 60, unit = "s", src = "a blocked return trip never strands a patient (D55: 60, and never past story.admitBy; was 200)" },
	              groanSecs = { v = { 12, 21 }, unit = "s", src = "humans_actors §7.2" },
	              roadHoldSecs = { v = 6, unit = "s", src = "a collapse due on asphalt waits this long at most for the person to be off the road" },
	              remindSecs = { v = 40, unit = "s", src = "a bitten player is told again what to do this often (one toast is easily missed)" },
	              crowdChance = { v = 0.85, src = "owner: a crowd gathers sometimes" }, bystanders = { v = { 2, 4 }, src = "humans_actors §7.4" },
	              bystanderRadius = { v = 72, unit = "u", src = "the v5.4 scene radius" }, bystanderRing = { v = 8, unit = "u", src = "humans_actors §7.4" },
	              bystanderSpeed = { v = 3.2, unit = "u/s" }, witnessRadius = { v = 25, unit = "u", src = "humans_actors §7.3" },
	              -- owner D55: the one bystander who comes over to the patient and stays (Infection/BystanderHelper)
	              helperRadius = { v = 40, unit = "u", src = "D55: the nearest townsperson within this (100 studs) comes over; nobody further" },
	              helperSpeed = { v = 4.4, unit = "u/s", src = "D55: hurrying over at a brisk walk (11 studs/s), below a run" },
	              -- owner D55: "make them only a 4.4 min sequence, before cure and release". ONE budget for the whole story,
	              -- the bite to the release at the hospital's front door (Infection/InfectionRules): `phases` is how a typical
	              -- story (a collapse at once) spends it, and sums to `total`; the hospital's part (admit .. discharge) is the
	              -- larger half. The latest marks keep every branch inside 250-280 s: the ambulance is with the patient by
	              -- `arriveBy` s after the bite (else they are taken in out of sight), through the doors by `admitBy`, released
	              -- by `latest`; the wheel-in or walk to the bed takes `wheelMax` at most, the treatment `treatMin` at least,
	              -- and the treatment stretches so the cure is `recover` + `discharge` before the end. `unload` and `triage` are
	              -- the stops at the ambulance bay and the triage desk (inside `admit`).
	              story = { v = { total = 264,
	                              phases = { onset = 3, call = 12, wait = 45, scene = 30, ride = 40, admit = 30, treat = 66, recover = 14, discharge = 24 },
	                              arriveBy = 110, admitBy = 150, wheelMax = 38, treatMin = 46, latest = 280, unload = 4, triage = 8 },
	                        unit = "s", src = "owner D55 2026-12-18: bite to cure and release in 4.4 minutes (264 s)" } },
	outbreak = { cinematicSecs = { v = 25, unit = "s", src = "D31" }, clockRateMult = { v = 40 }, sweepSpeedRamp = { v = { 1.0, 3.0 } },
	             overcastRampS = { v = 8 }, nightFadeS = { v = 6 } },
	hospital = { disinfectSteps = { v = { 1.2, 0.8, 1.2 }, unit = "s" }, fetchTimeout = { v = 45, unit = "s" }, wrongItemPenalty = { v = 10, unit = "s" },
	             aiStaffSpeedMult = { v = 0.7, src = "v2 §5: player staff are faster" },
	             treatSecs = { v = 30, unit = "s", src = "owner 2026-11-10: admitted, treated, released cured (v5.4 handoff 23.7 s)" },
	             beds = { v = 8, src = "v5.4 has 8 patients" }, admitRadius = { v = 6, unit = "u" },
	             dischargeSpeed = { v = 3.6, unit = "u/s", src = "the walk home after the cure" } },
	-- the doctors (owner D30: a player picks Doctor, drives the ambulances and brings bite victims in; Shared/Hospital/
	-- DoctorRules reads these). Distances in studs.
	doctor = { patientCents = { v = 1000, unit = "Spicy cents", src = "owner D31: S$10 a patient brought in (D30: the doctors' pay)" },
	           warnSecs = { v = 60, unit = "s", src = "D30: one warning first (a call not set off for, or no headway)" },
	           demoteSecs = { v = 90, unit = "s", src = "D30 brief: e.g. 90 s without setting off, then the demotion" },
	           jobMaxSecs = { v = 300, unit = "s", src = "a call not reached by then goes to the computer's ambulances (no demotion)" },
	           progressStep = { v = 8, unit = "st", src = "headway: the ambulance this much nearer its goal than it has been" },
	           loadReach = { v = 18, unit = "st", src = "the ambulance stopped this near the patient loads them" },
	           footReach = { v = 6, unit = "st", src = "or the doctor on foot this near, their ambulance within carryReach" },
	           carryReach = { v = 80, unit = "st", src = "parked this near, the doctor walks the patient to it (a fenced yard)" },
	           stopSpeed = { v = 4, unit = "st/s", src = "stopped, for loading and unloading" },
	           unloadReach = { v = 40, unit = "st", src = "stopped this near the hospital doors (or the ambulance bays) unloads" },
	           bayReach = { v = 30, unit = "st", src = "left this near its bay, an ambulance is parked back at once" },
	           returnSecs = { v = 90, unit = "s", src = "an ambulance left anywhere else goes back to its bay after this" },
	           returnNear = { v = 60, unit = "st", src = "but only with no player this near it" } },
	-- townspeople's speech bubbles (owner 2026-11-10; Speech/SpeechRules reads these)
	speech = { actorCooldownS = { v = 12, unit = "s", src = "v5.4 sayCooldown 8" }, townBurst = { v = 3, src = "at most this many lines per window, town-wide" },
	           townWindowS = { v = 5, unit = "s" }, showSecs = { v = 3.5, unit = "s", src = "v5.4 bubbles live 4.6 s" },
	           rangeSt = { v = 80, unit = "st", src = "bubbles are visible within about 80 studs" } },
	police = { batonWindup = { v = 0.5, unit = "s" }, carMaxSpeed = { v = 16, unit = "u/s" }, radarRange = { v = 48, unit = "u" } },
	drone = { maxAlt = { v = 160, unit = "u" }, speed = { v = 24, unit = "u/s" }, markHold = { v = 0.6, unit = "s" },
	          markRange = { v = 100, unit = "u" }, markSecs = { v = 12, unit = "s" }, markCooldown = { v = 20, unit = "s" },
	          vigilanteRadius = { v = 60, unit = "u" }, deerStartleAlt = { v = 24, unit = "u" } },
	traffic = { tickHz = { v = 30 }, posesHz = { v = 15 }, sweptPad = { v = 0.18, unit = "u" }, yawStep = { v = 0.05, unit = "rad" },
	            teleportSkip = { v = 12, unit = "u" }, sedanBox = { v = { 2.35, 4.45, 2.04 }, unit = "u" },
	            cartMaxSpeed = { v = 7, unit = "u/s" }, bikeMaxSpeed = { v = 9, unit = "u/s" }, jetSkiMaxSpeed = { v = 20, unit = "u/s" },
	            speedingTolerance = { v = 1.15, src = "player law (v2 §15)" },
	            motorcycleBiteContact = { v = 2.0, unit = "u", src = "traffic §5.12 (rev 4)" }, motorcycleBiteDy = { v = 3.2, unit = "u" } },
	forage = { carryMax = { v = 9, src = "brief v2 §3" }, hollowCapacity = { v = 120 }, premiumMult = { v = 2 }, ownThreshold = { v = 0.70 },
	           ownVisitDays = { v = 3, unit = "game days", src = "brief v2 §3 (Q2)" },
	           meterDecayPerDay = { v = 0.03, unit = "of capacity per game day", src = "hollow trees build default (nuts eaten and spoiled; an abandoned tree empties; owner question)" },
	           keepMargin = { v = 0.10, unit = "of capacity", src = "hollow trees review: the owner keeps a tree down to ownThreshold less this; a newcomer brings this much itself to take one" },
	           seasonStockMargin = { v = 1.5, src = "invariant 15" },
	           stinkFillPerMin = { v = 1.2 }, stinkFireMin = { v = 95 }, stinkCost = { v = 30 },
	           stinkRepelRadius = { v = 8, unit = "u" }, stinkRepelSecs = { v = 4, unit = "s" } },
	economy = { minWageCentsPerHour = { v = 300, src = "owner D31: S$3.00 an in-game hour (brief v2 §13a)" }, robuxToCents = { v = 400, src = "about 1 R$ = 4 S$" },
	            pocketMoneyCents = { v = 2500, unit = "Spicy cents", src = "owner D31: a player is given S$25.00 once per server, on first joining (every corner-store item once is S$21.10)" },
	            paintballPassCents = { v = 200, src = "owner D31: S$2.00" }, paintballPassDays = { v = 5, unit = "game days", src = "Q2" }, garbSetCents = { v = 1000, src = "owner D31: S$10.00" },
	            fashionUnlockLifetimeCents = { v = 1500, src = "v5.4's 150 lifetime coins gate the fashion stand (rev 4, CR3 VD-3); owner D31: S$15.00" } },
	-- the town's work (owner D30): the bank errands and their pay, and the penalty for an errand's parcel kept or for
	-- an ambulance driver who ignores a bite victim (Shared/Work/Errands, Shared/Work/PenaltyRules, Server/Work)
	work = { penaltyCents = { v = 10000, unit = "Spicy cents", src = "owner D30: \"get penalized by losing 100 spicy bucks\" (S$100.00; the wallet never goes below nothing)" },
	         errandBaseCents = { v = 200, unit = "Spicy cents", src = "owner D31: errands pay about S$2 to S$15" },
	         errandCentsPer100 = { v = 100, unit = "Spicy cents per 100 st", src = "D30: pay scales with the distance from the bank" },
	         errandMaxCents = { v = 1500, unit = "Spicy cents", src = "owner D31" },
	         errandPace = { v = 5, unit = "st/s", src = "D30 lead: the time limit is the distance at an easy walk (people walk about 7-8, sprint 13+), plus the slack" },
	         errandSlackSecs = { v = 120, unit = "s" },
	         errandCloseStuds = { v = 45, unit = "st", src = "D30: only a gentle \"you're close\" within a short distance" },
	         errandDropStuds = { v = 9, unit = "st", src = "how near the named door or person a parcel is handed over" },
	         errandHomeSecs = { v = 20, unit = "s", src = "D30: a parcel taken into your own home and kept there this long is kept (stolen)" } },
	reputation = { votesPerDay = { v = { up = 5, down = 5 }, unit = "per game day", src = "v2 §13a (Q2)" }, voteWeightClamp = { v = { 0.25, 1.5 } },
	               cafeTickPerHour = { v = 1 }, rankGateDays = { v = "Ladder.params", src = "ladder number; not here" } },
	paintball = { projectileSpeed = { v = 150, unit = "st/s", src = "paintball review 2026-11-13 (Contract.FEEL)" }, drop = { v = 19.6 }, magazine = { v = 5 }, lagHistorySecs = { v = 1.0 },
	              matchSecs = { v = 480 }, teamSize = { v = { 4, 8 } }, sprintMult = { v = 1.4 } },
	minigames = { inputDelayBudgetMs = { v = 120, src = "S13 pass bar (shooter's local feel)" }, jengaBlocks = { v = 54 }, dartsWobble = { v = 0.04 },
	              labyrinthTiltDegPerS = { v = 25 } },
	lighting = { enableRadius = { v = 180, unit = "st" }, flickerFraction = { v = 0.07 }, maxRealLights = { v = 300, src = "S17" } },
	interior = { doorHold = { v = 3, unit = "s" }, hideNoSight = { v = 2, unit = "s" }, searchPerSpot = { v = 1.5, unit = "s" } },
	recovery = { safeHistory = { v = 3, unit = "s" }, riverToQuay = { v = true, src = "worldgen_districts_art §16" } },
	-- the storm drains (BRIEF_ADDENDUM D8; Shared/World/SewerLayout). speedMult is compiled into every sewer route's
	-- speedMult (tools/compile lib/Sewers): change it, recompile. The motor and the server's caps read it
	-- (Motion.routeSpeed, SquirrelMotor.routeCap).
	-- sprintMult: a sprint's extra on top of it (the owner, 18 November: "make sprinting down there 4% faster").
	sewer = { speedMult = { v = 1.25, src = "D8 survey default: 1.25 x the street pace inside a pipe, so every pipe beats its surface way" },
	          sprintMult = { v = 1.04, src = "owner 2026-11-18: sprinting in the pipes 4 % faster" },
	          stakeoutSecs = { v = 15, unit = "s", src = "D8 survey default: an officer stands over the grate the rodent went down" } },
	policeCoord = { tier2Pair = { v = true }, cutoffLookahead = { v = 30, unit = "u" }, perimeterPoints = { v = 3 } },
	ai = { thinkHz = { v = { near = 10, mid = 4, far = 1 } }, lodNear = { v = 150, unit = "st" }, lodMid = { v = 500, unit = "st" }, budgetMs = { v = 4 },
	       arenaBudgetMs = { v = 1.5, src = "S18" } },
	avatar = { maxSat = { v = 0.55 }, valRange = { v = { 0.39, 0.91 } }, furTintCap = { v = 0.30, src = "animals only (Addendum B1)" }, skinTones = { v = 8, src = "fallback only (D22 rev 4)" } },
	-- W1 additions (not in §3.8's listing): the log-only movement layer and the Net token buckets.
	movement = { poseHistorySecs = { v = 1.0, unit = "s", src = "BUILD_PLAN §4.4 #6: the 1 s history the arena rewinds" },
	             humanMaxSpeed = { v = 12, unit = "u/s", src = "W1 log-only cap for non-rail kinds (sprint 16 st/s x tolerance)" } },
	-- seconds without input before a player is removed from the server (Shared/Players/IdleRules, Server/Players/IdleService)
	idle = { anyone = { v = 900, unit = "s", src = "owner D38: \"15 minutes of inactivity, should kick you out, for any player\"" },
	         spicyRodent = { v = 480, unit = "s", src = "owner D38: \"the spicy rodent, 8 minutes\"" },
	         warn = { v = 60, unit = "s", src = "D38: the quiet notice a minute before" } },
	-- water hurts the Spicy Rodent and infected squirrels (owner D54, 2026-12-17: "if spicy squirrel or infected squirrel
	-- gets in water, it does damage to spicy rodent"; Shared/Combat/WaterHarm, Server/Combat/WaterHarmService)
	water = { entryDamage = { v = 15, unit = "hp", src = "owner D54: 15 health on going in" },
	          damagePerSecond = { v = 10, unit = "hp/s", src = "owner D54: 10 a second while in it" },
	          reentryGrace = { v = 0.8, unit = "s", src = "D54 default: out of the water for less than this is the same dip (no second entry hit; the river's and sea's return to the bank)" },
	          wadeAbove = { v = 0.3, unit = "st", src = "D54 default: feet this far over a water surface still count as in it (a wade, a splash)" },
	          puffEvery = { v = 1, unit = "s", src = "D54 default: the sizzle-and-steam puff again while in" } },
}
-- stylua: ignore end

-- Leaves are tables with a `v` field; anything else is a branch.
local function isLeaf(node: any): boolean
	return type(node) == "table" and node.v ~= nil
end

local defaults: { [string]: any } = {}
local leaves: { [string]: Leaf } = {}
local order: { string } = {}

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return out
end

local function index(node: { [string]: any }, prefix: string)
	local keys: { string } = {}
	for k in node do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, k in keys do
		local child = node[k]
		local path = if prefix == "" then k else `{prefix}.{k}`
		if isLeaf(child) then
			leaves[path] = child
			defaults[path] = deepCopy(child.v)
			table.insert(order, path)
		elseif type(child) == "table" then
			index(child, path)
		end
	end
end
index(Tunables.tree, "")

local signals: { [string]: Signal.Signal } = {}

local function leafOf(path: string): Leaf
	local leaf = leaves[path]
	if not leaf then
		error(`Tunables: unknown path '{path}'`, 3)
	end
	return leaf
end

-- Value in engine units (studs for length units). Tables are copies.
function Tunables.get(path: string): any
	local leaf = leafOf(path)
	local v = TunableMeta.toStuds(leaf.v, leaf.unit)
	if type(v) == "table" and v == leaf.v then
		return deepCopy(v)
	end
	return v
end

-- Value as authored (HTML units for "u").
function Tunables.raw(path: string): any
	return deepCopy(leafOf(path).v)
end

function Tunables.meta(path: string): { unit: string?, src: string?, default: any, studs: boolean }
	local leaf = leafOf(path)
	return {
		unit = leaf.unit,
		src = leaf.src,
		default = deepCopy(defaults[path]),
		studs = TunableMeta.isLength(leaf.unit),
	}
end

function Tunables.paths(): { string }
	return table.clone(order)
end

function Tunables.onChanged(path: string, fn: (value: any) -> ()): Signal.Connection
	leafOf(path)
	local sig = signals[path]
	if not sig then
		sig = Signal.new()
		signals[path] = sig
	end
	return sig:connect(fn)
end

-- map: { [path] = authored value }. Invalid entries are skipped and reported; valid ones apply.
function Tunables.applyOverrides(map: { [string]: any }): (number, { string })
	local applied, errors = 0, {}
	local keys: { string } = {}
	for k in map do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, path in keys do
		local leaf = leaves[path]
		if not leaf then
			table.insert(errors, `{path}: unknown path`)
			continue
		end
		local ok, err = TunableMeta.validate(path, leaf, map[path])
		if not ok then
			table.insert(errors, err :: string)
			continue
		end
		leaf.v = deepCopy(map[path])
		applied += 1
		local sig = signals[path]
		if sig then
			sig:fire(Tunables.get(path))
		end
	end
	return applied, errors
end

local function same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not same(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- Every leaf that differs from its default, in path order (the Lab's "Export tuning").
function Tunables.diff(): { Change }
	local out: { Change } = {}
	for _, path in order do
		if not same(leaves[path].v, defaults[path]) then
			table.insert(out, { path = path, from = deepCopy(defaults[path]), to = deepCopy(leaves[path].v) })
		end
	end
	return out
end

-- Back to the authored defaults (tests, Lab "reset tuning"); fires onChanged for changed leaves.
function Tunables.reset()
	local changed = Tunables.diff()
	for _, c in changed do
		leaves[c.path].v = deepCopy(defaults[c.path])
		local sig = signals[c.path]
		if sig then
			sig:fire(Tunables.get(c.path))
		end
	end
end

return Tunables
