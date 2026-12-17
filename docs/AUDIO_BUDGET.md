# Audio budget

Roblox has no runtime sound synthesis: every sound is a library asset or an upload, and uploads are limited (BRIEF_ADDENDUM B3: this game works within 40 a month, at most 50, and keeps at least 50 of the owner's 100 for his other games; HANDOFF §3 rule 6). The owner's rule since D16 (#36, #50): **no cue is left silent**; the most fitting reasonable sound for each, with uploads only where the licensed library has nothing, and a custom upload for the dog's bark.

Where the sounds come from, in order:
1. **Roblox's licensed library**: ProSoundEffects (creator 7462895450) for effects and APMOfficial (creator 7462718749) for music and stings, found through the Creator Store's read-only toolbox search.
2. **Roblox's own sounds** (creator Roblox): its pinball set ("Audio/Roblox_Pinball_..."), its interface set, its player footsteps, and the classic sounds every client ships (`rbxasset://sounds/...`).
3. **The game's own uploads**, made offline (never at run time) where nothing above fits. Each is a candidate under `assets/audio/candidates/` until the lead has heard it, approved it and uploaded it.

Every id below was picked by its library title, description and length; **none has been heard in the game yet**. Each is one line to swap in the table named. `tests/unit/audio_cues.spec.luau` fails if any cue in the game has no sound (other than an upload slot waiting for the lead), if an id chosen is missing from this file, or if the uploads planned exceed 12.

## Uploads
| Month | Uploaded | Notes |
|---|---|---|
| 2026-11 | **3** (20 and 22 November) | `dog_bark` = 93991496573985 and `bowling_roll` = 108677793120832, heard and approved by the owner ("sounds are good"), uploaded by the lead with `tools/cloud` `upload_asset --type Audio`; moderation Approved (checked 20 November). 2 of the 40 working budget used, 38 left; the owner keeps at least 50 of his 100. 22 November: `dog_bark` second take = 100106365730248 (`dog_bark_v2`), heard and approved by the owner ("thats good enough"), uploaded by the lead; the first take 93991496573985 retired. 3 of 40 used, 37 left. |

The upload slots (`src/shared/Audio/Uploads.luau`: the game reads the id from there; empty until uploaded, and the cue is silent until then):

| Slot | Cue | Candidate | Length | How it was made | Licence |
|---|---|---|---|---|---|
| `dog_bark` | `Dogs.Bark` (the yard dogs; owner #36: a custom bark) | `assets/audio/candidates/dog_bark.ogg` | 0.62 s (barks 0.21 and 0.25 s) | synthesised offline: two barks, each a glottal pulse train (jitter, shimmer, a moment of period doubling for the rasp) with breath noise through a dog's moving formants (the mouth opening on "wuh", closing on "f"), a noisy burst on each onset, pitch about 500 -> 580 -> 350 Hz; friendly, no growl | the game's own (made from code here; no recording or third-party audio) |
| `bowling_roll` | `roll` (bowling: the ball down the lane) | `assets/audio/candidates/bowling_roll.ogg` | 2.6 s | synthesised offline: noise through the lane's and the ball's resonances (72-690 Hz), the ball's turn as a lumpy 5 Hz pulse, rolling grit and irregular lane-board ticks, going away (a slight pitch drop, duller, 9 dB quieter, a smooth fade) | the game's own |

A second take waits beside the bark (owner D33, 22 November: "try to put an improved dog bark sound in"): **`dog_bark_v2`**, `assets/audio/candidates/dog_bark_v2.ogg`, 0.68 s, in the manifest with `"replaces": "dog_bark"` and no id. It is not in the game until the lead has heard it, uploaded it (1 more of the 40, so 3 this month) and run `python3 -I tools/audio/publish.py --record dog_bark=<assetId> --take dog_bark_v2 --moderation <state> --approve`, which records the id onto the take and points the `dog_bark` slot in `Uploads.luau` at the new file; the first take keeps 93991496573985 in the manifest. How it differs: each bark has a chest push and a noisy burst at the onset, a "w"/"r" glide opening into "uh", a pressed, irregular voice (an irregular onset, then period doubling, breath on every pulse) through five moving formants with an open mouth's brighter top, a quicker decay closing on a soft "f", and a touch of yard (a ground reflection, a fence and a wall 9-33 ms off, 60 ms of faint scatter, no reverb tail). Measured against the first take: centroid about 800 -> 1,300 Hz, harmonics-to-noise about 7 -> 5 dB, F1 rising to about 800 Hz with the mouth open, pitch 520 -> 640 -> 360 and 480 -> 600 -> 320 Hz.

Both are mono 44.1 kHz Ogg Vorbis at -15 LUFS integrated (ITU-R BS.1770), true peak at most -1.5 dBTP, as the manifest records. The first takes (until 20 November) were redone for D18 ("redo the sounds if they need it"): the bark measured as a clean harmonic tone (harmonics-to-noise about 12 dB, a 30 ms attack, nothing above 2 kHz but the harmonics), which reads as an electronic "wah"; the roll had 99 % of its energy under 250 Hz (27 % under 60 Hz), which a phone speaker barely plays; both were 3-4 dB quieter than -15 LUFS.

Why these two: the licensed library has no dog bark short enough (only 50-70 s farm ambiences with barking in them) and no ball rolling down a lane (only billiards, basketballs and carts); the owner asked for the bark as an upload.

The lead's steps:
1. `python3 -I tools/audio/make_candidates.py --preview build/audio` remakes both from fixed seeds (numpy, scipy, ffmpeg) and writes WAVs and spectrograms to listen to and look at.
2. Listen. To change one, edit its recipe in `make_candidates.py` and remake it.
3. `python3 -I tools/audio/publish.py --skip-upload` checks the candidates (mono Vorbis, short, the length, sha, loudness and true peak the manifest says, -16 to -14 LUFS and at most -1 dBTP, a slot in `Uploads.luau` for each) and prints the exact upload commands.
4. Upload: `node tools/cloud/cloud.mjs upload_asset assets/audio/candidates/<slot>.ogg --type Audio --name "<displayName>" --description "<description>" --i-am-within-audio-budget` (the flag says the tally above was checked; `tools/cloud/lib/audioBudget.mjs` also counts this machine's logged audio uploads over 30 days and refuses at 40 unless `--beyond-working-budget`, always at 50, and refuses the same file twice). Then `python3 -I tools/audio/publish.py --record <slot>=<assetId> --moderation <state> --approve`, which writes the id into the manifest and `Uploads.luau`. Add the upload to the tally above.

## Every cue and its sound

### Corner store (`src/server/Items/ItemWorld.luau` `SOUNDS`; the till in `src/server/Items/CornerStore.luau`)
Each cue is a Sound named after it, played at the person using the item (or at the cushion).

| Cue | When it fires | Sound (id) |
|---|---|---|
| `CornerStore.Till` | a sale at the till | Cash Register 2 (9113728049) |
| `Items.WaterGun` | a squirt | Squirt Bottle (9125995935) |
| `Items.Harmonica` | the harmonica is played | Harmonica Stings D, APM (1846183142) |
| `Items.BikeHorn` | the bike horn | Horn Blow Long Bursts 7 (9114822511) |
| `Items.AirHorn` | the air horn (it also startles anyone within 12 studs) | Diesel Truck Air Horn 1 (9114075665) |
| `Items.Bubbles` | blowing bubbles | Small Bubbles Float Up Pop 5 (9112872239) |
| `Items.CameraClick` | a disposable-camera shot | Camera Shutter 1 (9113678227) |
| `Items.TapeRip` | a strip of duct tape | Denim Or Canvas Tears 8 (9114886755) |
| `Items.Whoopee` | someone steps on the whoopee cushion | Airy Deflate 13 (9114372701) |
| `Items.SodaFizz` | a soda is had | Drinking Cu Gulping 1: drinking from a soda can (9114171849). The library has no can opening; this is the nearest. |
| `Items.Wrapper` | the ice cream bar | Crunchy Cellophane 6 (9117409740) |
| `Items.PaperRustle` | the newspaper is read | Open And Turn Pages 2 (9118835414) |
| `Items.ChairUnfold` | the lawn chair is set down | Folding Chairs 18 (9114514975) |
| `Items.Click` | the flashlight on or off | Flashlight Switch 13 (9114481274) |
| `Items.UmbrellaOpen` | the umbrella opens or closes | Heavy Cloth Flap 6 (9114884567) |
| `Items.Throw` | a frisbee or a football thrown | Whoosh Thick Quick 2 (9120742716) |
| `Items.Chalk` | chalk writing | Chalkboard 9 (9113781594) |
| `Items.Scatter` | peanuts or bird seed put down | Pebbles On Wood 14: a handful dropped lightly (9117274542) |
| `Items.Crunch` | a dog treat given | Celery Break 6 (9113734636) |
| `Items.KiteWind` | the kite goes up | Flag Flap 3 (9114461211) |

The radio's playlist (the same table; APM, chosen 18 November): `Radio.Oldies1` Sunny Side Up, Alan Hawkshaw (1837066444); `Radio.Oldies2` Songbird, Brian Bennett (1837066718); `Radio.SoftRock` Out Of Sight, David Hamer (1847299654); `Radio.Country` Way Out West, Richard Warren Gilks (1840347412); `Radio.Jazz` Coffee Break, Manfred Paulsen (1845444990); `Radio.Weather` A Million Stars, a 15-second sting (9042143607).

### THE GILDED ACORN, the 1940s lounge
The jazz (`src/shared/Attractions/LoungeClassic.luau` `JAZZ`, APM, heard inside only): `Lounge.Jazz1` Charleston Time, Harry Gold (104391003816309); `Lounge.Jazz2` Strolling Along, Paul Lenart (1847365925); `Lounge.Jazz3` White Gardenia, Harry Gold (112961391906009); `Lounge.Jazz4` Dixie Doodle, Harry Gold (112031221369583).

The effects (`src/server/Attractions/LoungeService.luau` `SOUND_IDS`):
| Cue | When it fires | Sound (id) |
|---|---|---|
| `Lounge.GuardSwat` | a guard knocks out a squirrel at the door | Cloth Whooshes Soft 1 (9113842150) |
| `Lounge.Door` | the door's prompt, in or out | Half Glass Door 1 (9114745537) |
| `Lounge.CounterBell` | a drink is ordered at the bar | Desk Bell Counter Service (9125485591) |
| `Lounge.Pour` | the drink is handed over | Pour Tea From Pot Into Cup 3 (9117865590) |

### Bowling (`src/client/Minigames/Games/Bowling.luau` `sounds`; the cue points in `Shared/Minigames/Bowling/RollScript.cues`)
| Cue | When it fires | Sound (id) |
|---|---|---|
| `release` | the ball leaves the hand | Wood Beam Impact Resonant Clunk (9126236431) |
| `roll` | just after the release, volume from the power | **upload slot `bowling_roll`** (silent until uploaded) |
| `gutter` | the ball drops into the channel | Punch Wood Box 2: a hollow wooden knock (9117973595) |
| `pin` | each clatter of pins | Wood Down Shaft Clanking 5 (9120840234) |
| `pit` | the ball drops off the back of the deck | Body Pat Muted 1 (9113531800) |
| `strike` | the STRIKE banner | Through the Roof, APM sting (1840076509) |
| `spare` | the SPARE banner | The Little Things, APM hit (1848287311) |
| `sweep` | the pinsetter's bar comes down (now fired: the throw's end + `RollScript.SWEEP_AT`, which is the server's SETTLE + PAUSE; played after the playback lets go) | Pump Cycle Machine: mechanical clunks, an air burst, 2.9 s (9125792061) |

### Air hockey (`src/client/Minigames/Games/AirHockey.luau` `sounds`)
| Cue | When it fires | Sound (id) |
|---|---|---|
| `air_hockey.strike` | a mallet meets the puck (volume: how hard) | Knock Slap Plastic 15 (9116202343) |
| `air_hockey.rail` | the puck off a rail | Knock Slap Plastic 1 (9116201137) |
| `air_hockey.post` | the puck off a goal post | Metal Lid Small 2 (9116741491) |
| `air_hockey.serve` | each time the puck is let go | Bellows 19: a soft puff of air (9113418957) |
| `air_hockey.goal_for` | you scored | Through the Roof, APM sting (1840076509) |
| `air_hockey.goal_against` | they scored | Feet Do Not Fail Me, APM sting (1839996306) |
| `air_hockey.goal` | a goal at a table you are watching | Tennis Ball Can Drop Into Plastic Container: a puck-sized drop into plastic (9126097643) |
| `air_hockey.win` | the match is yours | J Funk, APM sting (1839982934) |
| `air_hockey.lose` | the match is theirs | Muck and Brass, APM sting (1837719710) |

### Paintball (`src/client/Minigames/Games/Paintball.luau` `sounds`; volumes in `Shared/Minigames/Paintball/Tuning`)
| Cue | When it plays | Sound |
|---|---|---|
| `paintball.fire`, `paintball.fire_far` | a ball leaves (yours; another's, placed) | `rbxasset://sounds/paintball.wav` (the classic Paintball Gun gear's pop, ships with every client) |
| `paintball.splat` | a ball bursts | `rbxasset://sounds/splat.wav` |
| `paintball.tag` | the server says YOU tagged someone | `rbxasset://sounds/electronicpingshort.wav` |
| `paintball.tagged` | you were tagged out | Thwack Sharp 1 (9120032247) |
| `paintball.reload` | a reload starts | Plastic Rattle (9125746771) |
| `paintball.dry` | a press on an empty marker | `rbxasset://sounds/clickfast.wav` |
| `paintball.step` | each stride: loud sprinting, soft walking, silent crouched | Roblox's own PlayerStep_Dirt_03, a single player footstep (129087653644939). The licensed library has no single human footstep. |
| `paintball.ready` | the reload is done | `rbxasset://sounds/button.wav` |
| `paintball.go` | the match is live | `rbxasset://sounds/electronicpingshort.wav` |
| `paintball.back` | back from being tagged out | `rbxasset://sounds/action_get_up.mp3` |
| `paintball.over` | full time | Referee Whistle 2 (9118113825) |

The `rbxasset://sounds/...` ones are the client's own files; check in Studio that each loads (a missing one is silent and the Output says so).

### Pool and bumper pool (`src/client/Minigames/Pool/Sounds.luau`: one set, `pool.<cue>` and `bumper_pool.<cue>`)
| Cue | When it fires | Sound (id) |
|---|---|---|
| `chalk` | a turn begins: the cue is chalked | Coral Scrape: small pieces rubbed together, thin, gritty (9125460155) |
| `strike` | the tip meets the ball (volume by power) | Billiards Ball Hits Rolls With Cue Stick 3 (9113441098) |
| `click` | ball on ball | Billiard Balls Ball Hits Rolls 13 (9113440232) |
| `crack` | the break (eight-ball) | Billiards Break Rack Up Ball Hits 6 (9113441694) |
| `cushion` | a ball off a cushion | Billiards Ball Bounces Off Of Bumpers 8 (9113440925) |
| `jaw` | a ball rattling in a pocket's jaws (eight-ball) | Billiards Shoot Balls Into Pockets 2 (9113442163) |
| `post` | a ball off a rubber bumper (bumper pool) | Billiards Ball Bounces Off Of Bumpers 7 (9113440927) |
| `rim` | a ball lipping out or skipping a cup | Billiards Balls Rolling On Table 3: soft plunky hits (9113441345) |
| `drop` | a ball dropping into a pocket or cup | Billiards Shoot Balls Into Pockets 1 (9113442190) |
| `home` | a potted ball arriving in the tray | Roblox Pinball Rolling Metal Tracks Loop 01 (16480554578) |

### Pinball (`src/client/Minigames/Pinball/Cabinet.luau` `IDS`; the same on the three machines, `pinball.<variant>.<cue>`)
All from Roblox's own pinball set (Audio/Roblox_Pinball_...):

| Cue | Sound (id) | Cue | Sound (id) |
|---|---|---|---|
| `flip_up` | Flipper Up 01 (16480564862) | `flip_down` | Flipper Down 01 (16480567211) |
| `flipper_hit` | Bumper Weighted Click 01 (16480567946) | `wall` | Bumper Soft Click 02 (16480568611) |
| `post` | Bumper Soft Click 01 (16480568821) | `bumper` | Bumper Full 01 (16480574637) |
| `sling` | Bumper Mecanical Air 02 (16480569302) | `standup` | Bumper Weighted Click 03 (16480567747) |
| `drop` | Modern Machine Mechanics 01 (16480555593) | `rollover` | Tiny Button Press 01 (16480550292) |
| `spin` | Small Button Press 05 (16480553171) | `saucer` | Giant Button Press 01 (16480560857) |
| `eject` | Bumper Mecanical Air 03 (16480569639) | `ramp_in` | Ball Plastic Slide 01 (16480576404) |
| `ramp_out` | Ball Plastic Slide 04 (16480576087) | `balls_click` | Small Metal Click 01 (16480551554) |
| `drain` | Modern Machine Mechanics 03 (16480555243) | `plunge` | Joystick Buzz Release 01 (16480558943) |
| `save` | 8Bit Riser 01 (16480578169) | `bonus_tick` | 8Bit Blip 01 (16480580213) |
| `tilt_warn` | Giant Button Press 02 (16480560696) | `tilt` | Modern Machine Mechanics 02 (16480555445) |
| `ball_start` | Startup Mechanical 01 (16480551414) | `ball_end` | Big Metal Tally 02 (16480575731) |
| `extra_ball` | 8Bit Riser 02 (16480578036) | `game_over` | Endgame Tally 01 (16480567382) |
| `say` | 8Bit Blip 05 (16480579431) | `nudge` | Joystick Slam 01 (16480557599) |
| `search` | Gameplay Actions 01 (16480563821) | `reset_drops` | Startup Mechanical 02 (16480551277) |
| `jingle` | 8Bit Riser 04 (16480577565) | `gate` | Tiny Button Press 02 (16480550090) |
| `reel` | Big Metal Tally 03 (16480575322) | | |

### Whack-a-mole (`src/client/Minigames/WhackAMole/Cabinet.luau` `IDS`)
| Cue | When it fires | Sound (id) |
|---|---|---|
| `whack_a_mole.pop` | a mole comes up | Pop Airy 16 (9117834439) |
| `whack_a_mole.swing` | the mallet swings | Swish, Paddle Swish, Soft (9119702970) |
| `whack_a_mole.bonk` | a hit | Comic Boinks 2 (9113854411) |
| `whack_a_mole.thud` | a miss on the deck | Punch Wood Box 1 (9117973587) |
| `whack_a_mole.count` | each second of the count-in | Roblox Pinball 8Bit Blip 02 (16480580064) |
| `whack_a_mole.go` | GO | Roblox Pinball 8Bit Riser 01 (16480578169) |
| `whack_a_mole.hurry` | each of the last five seconds | Roblox Pinball 8Bit Blip 09 (16480578434) |
| `whack_a_mole.over` | TIME | Roblox UI Tonal Stinger (15675043410) |

### Sewers (`src/client/World/SewerAmbience.luau` `CUES` and `VOLUME`; the server's hiss in `src/server/World/SewerService.luau`)
The storm drains (BRIEF_ADDENDUM D8, grown into drain 4's network in D50). Mild: water, echoes and drips; the running water's two loops are kept very low (D50: about -12.5 dB under their first volumes), the drips as they were. While the squirrel is inside, the client sets `SoundService.AmbientReverb` to `SewerPipe`, so the sounds themselves are dry; the per-stride and per-stud cues play quietly.

| Cue | When it fires | Volume | Sound (id) |
|---|---|---|---|
| `sewer.grateIn` | the squirrel goes down a grate or quay cover | 0.6 | Cast Iron Fireplace Grate: drop on its side and shift (9125426401) |
| `sewer.grateOut` | it comes up out of one | 0.5 | the same, shorter (9125426396) |
| `sewer.rung` | every stud climbed or descended in a shaft | 0.2 | Metal Rungs 1: a ladder climb (9116801858) |
| `sewer.footEcho` | every 2.75 studs run along a passage | 0.25 | Spider Footsteps 4: soft fast taps, a small patter (9119455498) |
| `sewer.drip` | at random every 2 to 6 s inside | 0.5 | Water Drip: a distant single drop, reverberant (9126176614) |
| `sewer.trickle` | a loop in a brick drain (P1, P3, drain 4's drains); cut hard in D50 (was 0.35) | 0.08 | River Water 1: an aqueduct inside a tunnel (9118187543) |
| `sewer.riverHum` | a loop in a dry culvert (P2 under the river, drain 4's trunk); cut hard in D50 (was 0.5) | 0.12 | Storm Drain Presence 1: a 3' pipe, slowed, wind-like (9119643864) |
| `sewer.streetMurmur` | a loop within 8 studs of a mouth | 0.25 | City Ambience 1: traffic, an occasional car over a metal plate (9112758242) |
| `sewer.hiss` | still underground until the idle warning (the small alligator, never seen) | 0.7 | Snake Hiss 1: airy hisses (9119302862) |
| `sewer.carOverhead` | a town car this client draws (the traffic ghosts) comes over the pipe the squirrel is in: within 5 studs of the pipe's line and 30 of the squirrel, as it arrives (not while one stands there); at most once in 5 s a pipe. The cars cross drain 1 (the north-south main road, the ice cream van's loop) and drain 3 (the boulevard, the patrol beat); nothing drives over the culvert | 0.6 | Metal Plate Impact, Manhole Hit (9116750726) |
| `sewer.trolleyOverhead` | the same for the trolley (its track crosses drain 3 on the boulevard); at most once in 15 s | 0.5 | Electric Trolley 2: a pass by (9114257912) |

### Town and nature ambience (`src/shared/Audio/Ambience.luau` `CUES`; played by `src/client/World/TownAmbience.luau`)
Owner D50: "above ground sound should have neighborhood sounds, and sutble ambient nature sounds". All ProSoundEffects (creator 7462895450), found with the Creator Store's read-only toolbox search on 17 December; nothing uploaded, nothing synthesised. None has been heard yet.

How it plays: a **bed** is one looped Sound whose level follows the clock hour and the place, eased over 8 s (a slow crossfade); a **shot** is a one-shot played now and then at a plausible point round the listener (a home, a tree, the road, the water: `near`), far and soft (a long linear roll-off, 40 to 360 studs), with a long, varied gap after it (the gap below at full strength, stretched as the layer fades, up to ten times). A long library clip is played as a random stretch of the length given, faded in over 1.5 s and out over 2.5 s. Everything follows the **clock hour** (`Clock.fromEngine():game().hour`, through DayCurve), never real seconds; only the gaps and fades are real seconds. The place is four weights round the listener from the compiled data: homes (220 studs), green (parks, gardens, lawns, the woods' trees, a little for every yard; 140 studs), water (the river, ponds, docks, the sea along the long beach; 260 studs) and the asphalt roads (140 studs). A cue's volume is its volume below x its hour curve x its place weight x the state, and **never above 0.12** (`Ambience.CEILING`; the game's effects play at 0.2 to 0.7, the lounge's jazz at 0.35). The state: in a storm drain (World/SewerAmbience's handle) or in a minigame (the paintball arena is only entered through one): silent within a second; indoors (the lounge, or a roof over the head and walls on three sides: a house, a shop, the mall, a hollow tree): 0.3 of it and muffled (the group's equaliser: highs -20 dB, mids -8 dB); high over the ground: full to 40 studs, 0.1 of it from 160 (a balloon, the sky lift); riding a balloon while its burner fires: half. Cost: one Sound a bed (6) and 3 shot voices, all made once and reused, through one SoundGroup `TownAmbience` (the knob a future volume setting would turn), looked at every 0.75 s on its own thread.

| Cue | When and where | Kind, volume, gap | Sound (id): library title, length |
|---|---|---|---|
| `town.traffic` | near the main roads: all day, half by 20:00, a trace after 22:30 | bed, 0.045, heard from the road | Distant City Traffic 2: a quiet wash of vehicles from a hilltop, wind, birds (9112771314), 46.0 s |
| `town.mower` | among the homes, 10:00 to 16:30, fading out by 19:30 | shot of 18-34 s, 0.08, every 120-300 s, 90-200 studs off | Neighborhood Dusk Distant Lawnmowers 1: distant mowers humming, some birds, a plane (9117064122), 58.0 s |
| `town.dog` | among the homes, 08:00 to 19:00, less into the evening | shot of 10-20 s, 0.06, every 90-240 s, 80-180 studs off | Small Town Ambience 1: bird chirps, distant dog barks, vehicles passing, distant yard work (9112874053), 36.0 s |
| `town.dogNight` | among the homes at night, rarely, most in the late evening | shot of 10-18 s, 0.05, every 150-360 s, 100-220 studs off | Neighborhood Ambience 10: night, crickets, distant vehicles, a dog barking (9112834649), 36.0 s |
| `town.kids` | among the homes and parks, 10:00 to 17:30, gone by 20:15 | shot of 10-22 s, 0.06, every 120-300 s, 100-220 studs off | Elementary School Playground 1: children cheering and playing, not too busy (9114295857), 34.8 s |
| `town.carDoor` | by the roads and homes, 07:00 to 21:00, rare after 23:00 | shot, 0.07, every 40-120 s, 50-140 studs off | Audi Car Door Movement Opening Closing 1 (9113204104), 1.9 s; 1965 Jaguar E- Type Car Passenger Door 1 (9112958250), 2.9 s |
| `town.frontDoor` | among the homes, 07:00 to 21:30, rare after 23:00, none 00:30 to 05:30 | shot, 0.06, every 45-120 s, 45-130 studs off | Screen Door 2: open and close, spring slam (9118853543), 2.1 s; Door Hard Closes 4 (9114136719), 2.3 s |
| `town.chimes` | on porches among the homes, all day, softer late at night | shot of 6-14 s, 0.05, every 60-160 s, 35-110 studs off | Wind Chimes 1: delicate tuned ringing (9120750051), 24.3 s; Wind Chime 2: metal, tonal (9120749663), 14.8 s |
| `nature.wind` | everywhere, always; louder by parks and woods | bed, 0.06 | Leaves Rustle Wind Blowing Through Trees 1 (9116258071), 75.8 s |
| `nature.dawn` | the dawn chorus: from 04:40, strongest 06:00 to 07:00, gone by 09:00 | bed, 0.07 | Morning Forest Birds 1: various birds, light breeze (9116971174), 36.0 s |
| `nature.birds` | in the trees, 05:45 to 19:30, most in the morning | shot of 5-12 s, 0.07, every 14-40 s, 25-90 studs off | Sonoma Morning Birds 1: close tweets (9112874946), 32.1 s; Asylum Birds 1: peaceful daytime calls (9112742473), 36.0 s; Birds Doves Coo Fly By Wing Flaps Squeaks 2 (9113444270), 14.9 s |
| `nature.gust` | a breeze through the leaves by parks and woods, any hour | shot, 0.05, every 20-60 s, 20-70 studs off | Foliage Rustle 3: soft leaves, gentle breeze (9114518779), 11.6 s |
| `nature.crickets` | from dusk (18:20) through the night, gone by 05:50 | bed, 0.06 | Crickets Canyon 1: a suburban neighbourhood at night (9112763735), 36.0 s |
| `nature.frogs` | by the river, the ponds and the parks, 20:00 to 02:00, fading by 05:10 | bed, 0.05, heard from the water | Crickets And Frogs 1: crickets, a single frog voice (9112763273), 36.0 s |
| `nature.owl` | by parks and woods late at night, now and then | shot of 10-20 s, 0.05, every 120-300 s, 60-160 studs off | Night Ambience 1: a solitary cricket, owls, an occasional car (9112835631), 36.0 s |
| `nature.gulls` | over the river and the beach, 06:30 to 18:30 | shot, 0.06, every 15-45 s, 40-150 studs off | Seagull Squawks 1 (9118858279), 6.0 s; Seagull Squawks 2 (9118858265), 5.2 s; Seagull Squawks 3 (9118858259), 3.5 s |
| `nature.waves` | by the river, the quay and the beach, any hour | bed, 0.07, heard from the water | Water Lap Washing Up On Land 2: small waves on a shore (9120572601), 49.4 s |

The library has almost no short neighbourhood one-shots: no single dog bark (only ambiences with barking in them), no single lawn mower pass (only hand-push bursts and this distant-mowers ambience), no short birdsong. So the mower, the dog, the kids, the chimes, the birds and the owl are stretches of longer ambience recordings, which also carry a little of what else was there (birds, a car, crickets). A stretch can miss the dog's barks: if `town.dog` does not read as a dog when heard, the one-line swap is the yard dogs' own bark (the upload slot `dog_bark`, already uploaded and approved; no new upload), the lead's call since D50 says library sounds only.

### Sky lift and the Lookout (`src/shared/Rides/SkyLiftSounds.luau`: ids, volumes, reach)
The server plays the first three from its posts (`src/server/Rides/SkyLiftService.luau`) and keeps the Lookout's three loops on posts of their own; the client (`src/client/Rides/SkyLiftView.luau`) hangs the cabin's own on each local cabin (heard only round it) and plays them for cabins within 150 studs of the camera; `src/client/Rides/Telescope.luau` clicks on the way out.

| Cue | When it fires | Sound (id) |
|---|---|---|
| `SkyLift.StationBell` | on each gate post, when a cabin's doors open there | Amtrak Superliner 1: a call-to-conductor chime (9113118168) |
| `SkyLift.CounterBell` | on the Lookout's counter, when a lunch is served | Desk Bell Counter Service (9125485591) |
| `SkyLift.TelescopeClick` | on the telescope, when someone looks through it | Airstream Door Latch 5: a lever click and snap (9113076465) |
| `Telescope.Click` | the looker's own screen, on the way out | the same (9113076465) |
| `SkyLift.CableHum` | looped on every cabin | Elevator Room 2: motors running, a steady hum (9112777363) |
| `SkyLift.DoorsOpen` / `SkyLift.DoorsClose` | a cabin's `doorFrac` leaving 0 / back to 0 | Air Chuff Hydraulic Pneumatic Air Burst 2 / 4 (9113059828 / 9113059926) |
| `SkyLift.TowerClunk` | a cabin's grip reaching a tower (within `TOWER_NEAR` of its centre in plan) | Pulley Rotating Movement 3: wheels turning, soft clicks (9117951840) |
| `SkyLift.WindAtHeight` | looped on every cabin, louder the higher it is over the slope (none under 15 studs, full at 120) | Barstow Wind 3: light, blustery, a low howl (9113287001) |
| `Lookout.Fireplace` | looped at the fire | Fireplace, constant burning flame (9112780193) |
| `Lookout.DiningRoom` | looped in the dining room | Dining Jesuits 1: plates, cutlery, a murmur (9112769536) |
| `Lookout.TerraceWind` | looped on the terrace | Desert Wind: whistley, light gusts (9114057104) |

### The duel (`src/server/Combat/CombatService.luau` `SOUNDS`)
Mild: no crunch, no pain sounds. Played at the body.

| Cue | When it fires | Sound (id) |
|---|---|---|
| `Duel.Windup` | the rodent's pounce wind-up, or a feint | Creature Vocal, Spider Hiss Exhale 1: a short hiss (9113990336) |
| `Duel.Strike` | a person's kick, swing or baton comes down | Whoosh Heavy Punches 3: arm swings (9120729007) |
| `Duel.Blow` | the blow lands on the rodent | Squeaky Toy 2: a toy hit and squeak (9119536562) |
| `Road.Flat` (`src/server/Wildlife/RoadSquirrels.luau` `SOUNDS`) | a car knocks one of the computer's squirrels flat (owner D21) | the same Squeaky Toy 2 (9119536562): no new sound, no upload |
| `Duel.Batted` | a bite batted away | Baseball Fist Slap Into Glove (9125376871) |
| `Duel.Squareup` | someone squares up to the rodent | Video Game Effects 18: a fight yell (9120416894) |
| `Duel.Shout` | someone on the scene of a bite backs off | Male Vocal Gasps Exclamations 3 (9116457156) |
| `Water.Sizzle` (`src/server/Combat/WaterHarmService.luau` `SOUND`) | the Spicy Rodent or an infected squirrel goes into water, and each second it stays (owner D54), with a puff of steam | Snake Hiss 1: an airy hiss, quiet (9119302862, the sewers' `sewer.hiss`): no new sound, no upload |

The library's human voices are few; the two vocal picks are the riskiest in this file (a word, or a pained sound, would have to go). If either does not fit when heard, the next candidates are the other takes of the same sets (Video Game Effects 1-27, 9120415730 to 9120417879; Male Vocal Gasps Exclamations 1-5).

### The yard dogs (`src/server/Wildlife/YardHazards.luau` `SOUNDS`)
| Cue | When it fires | Sound |
|---|---|---|
| `Dogs.Bark` | a yard dog barks at a squirrel in its yard (at most every 8 seconds a dog) | **upload slot `dog_bark`** (the game's own; silent until uploaded) |

### Nuts (`src/client/UI/NutMeter.luau` `PICK_SOUND`)
| Cue | When it fires | Sound (id) |
|---|---|---|
| `Nuts.Pick` | the player's own squirrel picks a nut up (heard by that player only; volume 0.35, played a little higher) | Wood Drop, Impacts On Concrete, Small Pieces: a small wooden tick and bounce (9120863989). It replaces the stand-in, the store's flashlight click (9114481274). |

### The air trick (`src/shared/Movement/AirTrick.luau` `SOUNDS`; played by `src/client/Animation/AnimationDriver.luau`)
Owner D17: one sound per move, played once at the squirrel by every client that sees it (within 120 studs), a little higher than recorded. Both are ids the game already uses elsewhere; nothing uploaded.

| Cue | When it fires | Sound (id) |
|---|---|---|
| `AirTrick.Roll` | a squirrel's barrel roll in the air | Cloth Whooshes Soft 1: a soft whoosh going past (9113842150) |
| `AirTrick.Wiggle` | a squirrel's twitch-and-wiggle in the air | Swish, Paddle Swish, Soft (9119702970) |

### The ambulance (`src/client/Render/Beacons.luau` `SOUNDS`; owner D46: "improve ambulence and hospital scenes")
Heard at the ambulance, 160 studs at most. Both sounds were already in the game: no new sound and no upload (D46's rule for this work). The library has no siren the game uses, so the horn stands in for one; a real two-tone siren would be an upload (the lead's call).
| Cue | When it fires | Sound (id) |
|---|---|---|
| `Ambulance.Horn` | every 7 s while an ambulance drives out on a call or home with its patient (its light bar flashing) | the corner store's horn, Horn Blow Long Bursts 7 (9114822511) |
| `Ambulance.Doors` | the rear doors shut as it pulls away after standing 4 s or more (the patient loaded, the crew aboard) | Airstream Door Latch 5 (9113076465), the telescope's click |

### Townspeople's voices (`src/shared/Speech/Voices.luau`; spoken by `src/client/World/TownVoices.luau`)
Owner D51 amendment: "Want spoken voices", then "use api if possible". Every line a townsperson says (the server's Say then SayAt on the body; the bubble still shows) is spoken aloud with Roblox's runtime text-to-speech, from the speaker's head, in 3D. **TTS: no uploads, no asset ids, nothing counted against the upload budget**: the speech is made by Roblox when the line is said, on each client that hears it. The words are the bubble's, word for word (capitals said as words: "WRONG" -> "wrong"); no line is added.

How it is wired, on each client only: four voices made once and reused (each an `AudioTextToSpeech` -> `Wire` -> `AudioEmitter`; the emitter goes onto the speaker's Head while it speaks), one `AudioListener` on the camera in the interaction group `TownVoices` -> an `AudioFader` -> an `AudioDeviceOutput`. The fader is `SoundService.TownVoices.Volume`, the knob a future volume setting turns (the audio API's equivalent of the ambience's SoundGroup). `SoundService.DefaultListenerLocation` is left as it is and no legacy `Sound` or `SoundGroup` is touched: Roblox's SoundService reference says its Sound settings (reverb, Doppler, distance factor) do not reach the audio API's emitters, the game's Sounds are not wired to any AudioListener, and a default listener (if voice chat ever adds one) has the empty interaction group, so it does not hear the voices twice.

| Setting | Value |
|---|---|
| Volume | `AudioTextToSpeech.Volume` 0.32 (`Voices.LEVEL`): taken as about a legacy Sound at 0.16, so above the town ambience (ceiling 0.12) and under the effects (0.2 to 0.7). To set by ear in Studio. |
| Distance | full to 10 studs, about half at 35, 0.14 at 65, silent at 80 (the bubbles' `speech.rangeSt`); no voice is started beyond 80 studs of the camera |
| At once | at most 2 speaking, nearest first; a line that finds both taken by people nearer is dropped, never queued; a much nearer line (12 studs) takes the farther voice; the same person speaking again takes their own |
| Fresh | a line older than 1.25 s when it arrives (a body that streamed in mid-line) is not spoken; one whose speech is not ready 1.5 s after it arrived is dropped |
| Who | never the body this player drives; in a minigame only people within 40 studs across and 12 up or down of the player's own body (the same room) |
| Voices | the natural English voices only: 1 British male, 2 British female, 3 US male #1, 4 US female #1, 5 US male #2, 6 US female #2, 7 Australian male, 8 Australian female (not the retro 9, 10 or the host 11). Townsfolk: any of the 8, pitch +-1.5 semitones, speed x0.92-1.08. Police: 3, 5, 4, 6, +-0.8, x0.95-1.05. Hospital staff and ambulance crew: 2, 1, 4, 8, +-0.8, x0.95-1.05. Picked by a hash of the body's ActorId, so a person always sounds the same. |
| Situation | frightened (spotting, fleeing, bitten, witness, jumped at): +1.6 semitones, x1.14; alert (a crowd at a scene, something overhead, the rafters, the drain, a near miss, a bump): +0.6, x1.06; hurt (the patient, the symptoms): -0.6, x0.92; calm (the crew, the nurse, the cured, the friendly word, the uneasy, the reply, the lost): as the person is. Police and hospital people take half. From the body's `SaySituation` attribute if a server writes one (none does yet), else from the line's text in Speech/Lines. |
| Requests | each new line is one request (a line its voice already holds is none). Roblox allows 1 + 6 x players a minute per experience and 4 a second per user; each client keeps to 5 a minute (a burst of 3) and 3 in any second, waits 15 s, 60 s, then 240 s after a failure, and stops for the session after 5 failures in a row. |

Limits found in Roblox's creator docs (17 December): text at most 300 characters (`AudioTextToSpeech.Text`; the game's lines are at most 60); Pitch -12 to 12 semitones, Speed 0.5 to 2, Volume 0 to 3; throttles as above (more can be bought through Extended Services, which needs an ID-verified 18+ account); `AutoLocalize` is on by default (the line is translated into the player's language and moved to a matching voice for Arabic, Chinese, English, French, German, Hindi, Italian, Japanese, Korean, Portuguese and Spanish); text must follow the Community Standards. The docs mark no beta, no age or region gate on hearing it, and do not say whether a LocalScript may make its own AudioTextToSpeech (the tutorial plays one from a LocalScript). Anything missing or refused fails silent: no voices, the bubbles as ever.

## To hear first in Studio
All of the above were chosen without being heard. The ones most likely to need a swap: the duel's two voices; `Items.SodaFizz` (a gulp, not a can opening); `sewer.footEcho` and `sewer.rung` at their volumes; `SkyLift.CableHum` (a building's lift motor, not a rope); and the two upload candidates. The town and nature ambience (D50) as a whole: its overall level against the game (the ceiling 0.12 and each cue's volume), whether the far shots read at 90-220 studs on the linear roll-off, whether `town.dog`'s stretches carry a bark, whether the mower and kids clips sound distant enough, the indoor muffle, and that nothing loops audibly (the beds are 36-76 s clips). The townspeople's voices (D51): their level against the ambience and the effects, that the 3D placement and the 80-stud fade read right, that the voices suit the bodies (a voice is picked by id, not by how the person looks), that a frightened line sounds frightened and not comic, and that speech arrives in time (the first live check of whether a client-made AudioTextToSpeech loads at all in a published game).
