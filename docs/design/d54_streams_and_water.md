# D54: little streams off the river, and better water (design)

Owner, 17 December: "stage a design for a few little streams that move through the map, coming out of the river
that is there, and make all water better quality". This is the design only. No game code or data has changed.
No river GLBs were found: the Mac's folders are still not reachable from cloud sessions, and the repo has none.

Pictures (in `docs/renders/d54/`):

- `streams_map.png`: the whole map with the river, streams A to D, the roads and every crossing. North is up,
  and east (the river side) is on the left, as on the in-game map.
- `streams_north.png` and `streams_south.png`: close-ups of the north streams (A, B, C) and the south stream (D).
- `mock_north_end_falls.png` and `mock_willow_mouth.png`: rough block sketches at eye level. They show shapes and
  places only, not the in-game look.

## 1. Found while mapping

| What | Where | Why it matters |
|---|---|---|
| **A wall of water stands on the meadow.** The river's surface is at height 6, but the meadow just north of the river's north end is at 1 to 6. Nothing closes that end, so the water stops in a see-through cliff up to 5 studs tall, about 170 studs wide. | River north end (x 1980 to 2150, z 1107) | Stream A fixes it: a stone end wall with two little waterfalls closes the river. |
| The river doesn't reach the sea. It stops 380 studs short of the beach, even though the marina was planned "at the river mouth". | North meadow and beach | Stream A becomes the river's mouth. |
| The North Park pond and the old-town brook are flat sheets of blue glass laid on the grass, with no dip in the ground. | Sycamore Park; old town (x -437 to -280, z 185 to 230) | Upgrade them to real water (section 5). |
| The galleria's coin fountain is still a plain grey box, 40 by 40 studs. | New town square (2755, 630) | Build a real fountain (section 5). |

## 2. The four streams

| | **A Willow Mouth** | **B Dune Brook** | **C Sycamore Run** | **D Southwood Brook** |
|---|---|---|---|---|
| Starts | River's north end: Willow Falls, 5.9 st drop into Weir Pool | River's north end, west corner: Leat Falls, 3.5 st drop | Cedar Marsh (B's end) | River's south end, west corner: Mill Falls, 2.4 st drop |
| Ends | The sea, in the marina basin | **Cedar Marsh**, north of the cemetery | **Sycamore Pond**, north edge of Sycamore Park | **Fern Pond**, in the south-east woods |
| Length | 426 st | 872 st | 1,121 st | 1,391 st |
| Width | 8, opening to 14 at the beach | 8 | 6 to 7 | 8 to 9 |
| Water depth | 1.2 st | 1.2 st | 1.0 st | 1.2 st |
| Water drop after the falls | 0.1 st (a flat tidal creek) | 0.45 st (flat) | 2.0 st, mostly in "the Steps": 4 riffles in the last 300 st | 3.6 st: 3 riffles below Chapel Street, then a cascade into Fern Pond |
| Average slope | 0.02 % | 0.05 % | 0.17 % | 0.26 % |
| Highest bank above the water | 3.8 st | 4.5 st | 4.9 st (past the dunes) | 5.5 st ("Fern Dell", 200 st long) |
| Road crossings | none | Marina Road: culvert | none | Chapel Street: culvert |
| Foot crossings | stepping stones; plank footbridge linking the marina gangway to the marina office | stepping stones near the kite-beach balloon; plank walk along Cedar Marsh | plank footbridge; stepping stones by the kite-dunes burrow and at the Steps; footbridge by the park | plank footbridge south of the TV station; stepping stones in Fern Dell |

The ponds:

| Pond | Size (studs) | Water height | Depth | Kind |
|---|---|---|---|---|
| Weir Pool | 68 x 40 | 0.1 | 1.5 | plunge pool under Willow Falls; reeds and rocks |
| Cedar Marsh | 132 x 52 | 2.0 | 0.8 | reed marsh with lily pads and a plank walk; 32 st from the cemetery |
| Sycamore Pond | 116 x 60 | 0.0 | 1.5 | park pond with reeds, lily pads and a little dock; pines beside it |
| Fern Pond | 144 x 100 | 0.0 | 1.5 | woodland pond in a flat hollow; ferns, mossy rocks, reeds |

**What each one passes**

- **A**: the new river end wall, Weir Pool, the meadow behind the beach, then the beach, where its banks turn to
  wet sand and it widens into a small sand delta. It runs into the marina basin between the gangway and the
  marina office, more than 50 studs from both.
- **B**: a short stone-lined channel (a "leat", about 60 st) along the foot of the quay's north edge, then the
  north meadow. It goes under Marina Road in a culvert, crosses the upper beach behind the kite beach (70 st from
  the balloon pad) and drops into Cedar Marsh.
- **C**: leaves the marsh west along the back of the dunes and passes 38 st south of the kite-dunes burrow's
  south entrance. It steps down four riffles into Sycamore Pond.
- **D**: a sluice at the quiet south end of the river (the "old mill race"). It runs along the strip west of the
  TV station, under Chapel Street in a culvert, then down the slope 94 st west of the paintball arena. It follows
  the hollow's south rim, cuts through Fern Dell (a wooded dip 5 st deep) and cascades into Fern Pond among the
  south-east woods.

**Along the banks**: reeds in clumps (thickest at the marsh and the ponds), a rock every 15 to 25 studs, pebble
beds, and wet earth or wet sand on the banks. White foam marks each fall and riffle. Ferns grow in Fern Dell and
lily pads float on the still water.

**Option E (not counted in the four)**: a culvert from the river's south-east corner to a "Ridge Pond" in the
empty flat pocket at the ridge's foot (2790, -722). That pocket is a bare hole today. It's on the map, dashed.

## 3. How things behave around the streams

| Who | What happens |
|---|---|
| Squirrels | Squirrels can't swim. Today any fall into the river sends the squirrel back to the nearer quay, and that rule stays for the river. Streams and ponds are kept 1.5 st deep at most, so a squirrel (1.7 st tall) wades with its head above the water. One small change is needed: the ground probe must look through stream water to the bed. Today it stops at the water surface, so a squirrel would walk on top of the stream. If the probe looks through all water, the sea needs the river's back-to-shore rule too, or squirrels would walk on the sea floor. |
| Townsfolk | The walkers' route finder blocks off stream and pond ground the way it blocks off the river. Footbridges and stepping stones are added as crossing links, like the stone bridge. Culverts keep the road and pavement on top, so the pavement network doesn't change. New walls (end wall, culvert headwalls, bridge rails) join the walker wall list. |
| Cars and traffic | They stay on the roads, and both culverts keep the road surface, so nothing changes. A player car driven off-road fords a stream (1.2 st deep). Steep banks stop it like any slope. |
| Jet ski | Stays on the river and sea. Streams are not "jet ski water". |
| Wildlife and sound | Brook babble plays at the falls and riffles, and frogs sing at the marsh and ponds at dusk, in the existing nature-sound layer. It uses only licensed library sounds and stays quiet, under the D50 rule. Optional: deer stop to drink at Fern Pond. |

**Kept clear** (shortest distance from any stream or pond):

| Thing | Distance |
|---|---|
| Buildings and planned buildings | nothing closer than 54 st, except the culverts, which pass under roads by design |
| Player homes | 1,000 st or more |
| Balloon pads | kite beach 70 st (from B); quay meadow 494 st |
| Gopher burrows | kite dunes 38 st (from C); all others 680 st or more |
| Storm drains | 392 st or more |
| Hollow trees | 215 st or more |
| Woods trees | 12 st from Sycamore Pond's rim; others 60 st or more |
| Cemetery | Cedar Marsh 32 st outside its edge |

## 4. How it would be built (plain version)

- **Terrain, not parts.** The water, the beds and the banks are terrain, so they cost no parts. The ground is
  lowered along each stream the same way it is already lowered under the hospital and police station sites. The
  terrain tests use the untouched ground values, so those tests don't change. Terrain cells are 4 studs wide,
  which is why no stream is narrower than 6 studs. Reeds and rocks soften the blocky edges.
- **Props in their own streamed bake** (`Workspace.Expansion.Streams`), like the yards and the new town. The end
  wall, sluices, culverts, bridges, stones, reeds, rocks, lily pads and foam strips go there. **The town bake
  stays at 26,386 of its 27,000 parts.**
- **What needs to know about streams**: the ground probes, the walkers' routes, tree and nut-spot placement, the
  yards' props and the ambience. All of it reads one shared stream layout.

## 5. Water quality plan

### Terrain water: one look for all of it

Roblox gives terrain water one look for the whole map, so the river, sea, streams and ponds can't be tuned
separately. The best answer is one set of values that changes through the day. The server keeps the day values
from boot, and each player's screen blends to the others as the clock turns, next to the sky keys. The sky keys,
the D7 lighting preset and the sky goldens stay exactly as they are.

| | Now (all day) | Day (golden, clear) | Sunrise / sunset | Blue hour | Deep night |
|---|---|---|---|---|---|
| Water colour | #315c61 | #2f6667 | #3a6061 | #27474f | #1b313b |
| Transparency | 0.30 | 0.45 | 0.40 | 0.35 | 0.25 |
| Reflectance | 0.40 | 0.45 | 0.55 | 0.55 | 0.60 |
| Wave size | 0.10 | 0.08 | 0.08 | 0.06 | 0.05 |
| Wave speed | 6 | 9 | 8 | 6 | 5 |

- By day the water is a little clearer, so shallow streams show their pebble beds. Deep river and sea water
  still reads as solid colour. The tint leans slightly greener, and the waves are a touch smaller and quicker:
  lively, but they don't spill over narrow banks.
- At sunrise and sunset the water mirrors more of the coloured sky. At night it is darker and calmer, and
  reflects more.
- These are starting values to try in Studio. The offline renderer can't show Roblox water, so a Studio check is
  needed.
- **Check when changing it**: the far sea is a flat painted sheet that starts 1,560 studs north, beyond the
  terrain sea. Its colour (#2b5a66, reflectance 0.28) must be retuned to match the new day colour, so the seam
  stays invisible. Run the far-view check again after the change.

### Part-built water and touches

| Water | Today | Proposed |
|---|---|---|
| River | terrain water between stone walls | a dark wet band on the walls at the waterline; foam at the bridge piers; slow drifting foam flecks to show the flow (no parts) |
| New falls and riffles | none | a thin white water sheet, a foam ring at the foot, a little mist |
| Streams (flow cues) | none | flat streaks that slide downstream at low opacity, using the engine's built-in textures (no upload) |
| Sea shore and stream mouths | plain sand | a band of darker wet sand at the waterline, painted on the terrain (free) |
| Sewer channels | grey-green plastic, transparency 0.22 | murkier green, a bit more see-through, a dark silt bed under it, a little more shine so the lamps glint, a slow grey scum drift, small splashes under the outfalls. Sound stays quiet (D50) |
| Estate and backyard pools | flat glass sheet | a pale tiled floor under clearer water and a white rim, so they read as pools |
| Coin fountain | grey box | basin, water, water jets and coin glints, built in the streamed bake |
| North Park pond, old-town brook, sky-lift farm pond | blue glass on the grass | real terrain water in a dip. The old-town brook drains into the storm-drain grate already beside it, which gives "a culvert into the sewers" ending |
| Birdbaths, bathtubs | small glass discs | birdbaths take the new water colour; the rest stays as it is |

**Must not change**: the D7 lighting setup and preset, the sky keys and the sky goldens, the far view (no gaps,
sea to the horizon), terrain decoration staying off (D52), quiet water sounds (D50), the 27,000-part town budget
and the terrain golden test.

**Optional art the owner could supply** (none is needed):

- Textures: a tileable foam or flow strip, a ripple ring, a splash sprite, pool caustics.
- Models (GLB): a reed or cattail clump, lily pads with a flower, mossy boulders, a stone culvert headwall, a
  wooden footbridge, a sluice gate, a duck or a frog.
- Any river GLBs from the Mac, once its folders can reach a cloud session.

## 6. Cost

| | Parts | Work |
|---|---|---|
| Terrain (water, beds, banks, wet sand) | 0 | 1 to 1.5 days |
| Behaviour (wading, walker routes, crossing links, placement rules, sea rule) | 0 | about 1 day |
| Props bake: end wall and sluices (about 45), A (about 75), B (about 245), C (about 190), D (about 290), river touches (about 115) | about 960 (cap 1,200), streamed, outside the town bake | 1 to 1.5 days |
| Water look (day/night values, sewers, pools, fountain, glass-plate ponds) | about 60 more | about 1 day |
| **Total** | **about 1,000 parts in their own bake; town bake unchanged** | **about 4 to 5 days, in 4 steps, each shippable alone** |

## 7. Questions for the owner

1. Build all four, or start with A and B? A also fixes the water wall at the river's north end.
2. Should squirrels wade through streams, as proposed? Or should streams send them back to the bank, like the
   river does?
3. Do you want option E, the Ridge Pond in the empty pocket by the ridge?
4. Are the darker night water and the slightly clearer day water what you had in mind? Or do you want a
   different colour, say bluer or greener?
5. Can you send river GLBs, reed models or foam textures? None are needed, but they would raise the look.
6. Should C stop at Sycamore Pond, or carry on into the park itself? That needs a bridge on the park paths.

## Appendix: route points

Points are (x, z; water height) in studs, upstream first.

- **A Willow Mouth**: (2062, 1112; 0.1), (2052, 1140; 0.1), (2068, 1180; 0.09), (2100, 1226; 0.08), (2088, 1280; 0.07), (2122, 1334; 0.06), (2104, 1388; 0.04), (2132, 1440; 0.02), (2118, 1500; 0.0)
- **B Dune Brook**: (1988, 1112; 2.5), (1950, 1121; 2.47), (1900, 1129; 2.44), (1845, 1140; 2.4), (1790, 1172; 2.37), (1740, 1198; 2.34), (1690, 1206; 2.31), (1600, 1220; 2.27), (1520, 1246; 2.24), (1440, 1256; 2.21), (1360, 1250; 2.18), (1300, 1236; 2.15), (1250, 1220; 2.11), (1205, 1188; 2.08), (1172, 1150; 2.05)
- **C Sycamore Run**: (1080, 1146; 2.0), (1062, 1196; 1.98), (1005, 1228; 1.96), (920, 1236; 1.93), (830, 1232; 1.91), (730, 1236; 1.89), (640, 1228; 1.87), (560, 1224; 1.84), (480, 1222; 1.82), (400, 1222; 1.8), (320, 1236; 1.6), (240, 1224; 1.3), (165, 1198; 0.9), (90, 1170; 0.5), (20, 1142; 0.05)
- **D Southwood Brook**: (1990, -610; 3.6), (1958, -640; 3.5), (1916, -668; 3.4), (1886, -705; 3.3), (1878, -760; 3.2), (1882, -830; 2.4), (1898, -880; 1.6), (1902, -950; 1.3), (1892, -1030; 1.25), (1885, -1100; 1.2), (1905, -1168; 1.18), (1960, -1210; 1.15), (2060, -1222; 1.12), (2160, -1218; 1.1), (2235, -1245; 1.05), (2288, -1305; 1.0), (2302, -1385; 0.95), (2318, -1455; 0.9), (2350, -1515; 0.6), (2392, -1570; 0.2), (2430, -1615; 0.0)
- **Ponds** (centre, half-sizes): Weir Pool (2050, 1140) 34 x 20; Cedar Marsh (1135, 1132) 66 x 26; Sycamore Pond (-62, 1124) 58 x 30; Fern Pond (2452, -1648) 72 x 50.
- The river: surface 6, bed -5, quays 20. The sea surface is 0.

Checks behind the numbers: the ground was sampled from the shared ground function (with the terrain extensions)
every 4 studs along each route. Distances were measured against the baked town, attractions, new town, yards,
balloon, sewer and burrow models, and the planned buildings. Banks stay at least 0.2 st above the water
everywhere, except the first 60 st of B, which gets low stone walls.
