# The far view from the hot air balloon (D48 amendment)

Owner, verbatim: "full distance will need to be rendered carefully, including sunsets and sunrises, etc, rolling
hills distances, not drawn yet".

Checked offline with `tools/review/far_view_export.luau` (Lune: the baked `build/Backdrop.rbxm` as world-space
triangles, the fog cards, the night lights, the boot terrain on a 20-st grid) and `tools/review/far_view.py`
(numpy: a top-down raster on a 40-st grid over 80 x 80 km, then rays from 36 eye points, 360 degrees of azimuth
at 0.25 degree and +3 to -30 degrees of elevation). Eye points: the centre, the four edge midpoints and the four
corners of the world clamp, each 60, 120 and 180 st over the ground under it and at 300 st above sea level (180 st
over the Lookout, the town's highest ground). Rerun:

```
lune run tools/bake/backdrop.luau
lune run tools/review/far_view_export.luau
python3 tools/review/far_view.py --label after
```

Atmosphere: Roblox does not publish its haze curve. The review renders use exponential haze with half contrast at
6,500 st; a gap below the horizon counts as visible when the ray would reach the ground plane nearer than
20,000 st (about 12% contrast left). Panoramas are 0.25 degree a column and 0.1 degree a row (2.5 times taller
than true); the `view_*` windows are true aspect (0.075 degree a pixel). Magenta is the end of the world: a ray
under the horizon that meets nothing.

## Numbers, before (w0-foundation 2a1e8b73) and after

| Check | Before | After |
|---|---|---|
| Backdrop parts | 3,736 | 5,380 (+1,644) |
| Eye points that see past the end of the world | 34 of 36 | 0 of 36 |
| Deepest void under the horizon | 1.35 degrees (NW and NE from 300 st, sea and side land) | none |
| Holes in the ground within 18 km of the centre (40-st cells) | 159,148 | 0 |
| Flat far plain (FarLand tiles) cells within 20 km | 60,336 | 0 (removed) |
| Azimuths where the eye sees over a range onto the flat plain or the void | 151 | 0 |
| Eyes (120 st and up) with streaming holes (terrain beyond 1,024 st gone) | 27 of 27, down to 16.5 degrees under the horizon | 0 of 27 |
| Skyline toward the sunrise / sunset from 300 st over the edges | the land or sea ends at -0.85 to -1.2 degrees, void under the glow | the sea or the rim at -0.45 to -0.55 degrees (the sea 30 km out) or above |
| Coplanar fights (40-st cells; different colours within 0.35 st, parallel) | 12 | 0 new; 52 cells are shallow crossings (under 6 degrees) where the ranges' sunk skirts meet the hills |
| Fog cards seen from above (eye over the top by more than 1 degree) | 13 eye/card pairs (layer 1 only, up to 3.9 degrees from 300 st) | the same geometry; Client/World/Sky now fades each (0.10 to 1.0 for those pairs); none from behind or edge-on |
| Night lights with a glow that reads from far off | 0 of 9 (sub-pixel: 0.2 to 1 px from the eyes) | all 23 (the 9, the 6 tower side lights and 8 new farm windows), fixed 3 to 10 px dots at night (beacon 8, lighthouse 10, harbour 6, ship 5, side lights 4, farm windows 4, pier lamps 3) |

Part groups after: hills 1,084, underlay 320, ocean 542 (was 150), ranges 1,712 (was 1,808: triangles sunk wholly
in the land are no longer drawn), farms 56 (+8 lit windows); FarLand (64) is gone; every other group unchanged.

## What was broken or missing from the air

1. **The end of the world.** Beyond the land mesh (x -7,250..9,300, z down to -5,600) the land was a flat plain at
   y 16 that stopped at x -14,400 / 16,400 and z -9,100, and the ocean stopped at 16.2 km. From 180 to 300 st
   the eye sees past both: a band 0.5 to 1.35 degrees deep under the horizon to the north (sea), the east and the
   west (side land, past the ranges' tapered ends), and the land-to-sea corners where the sea tiles and the far
   plain ended at different x.
2. **A lip at the land mesh's edge.** The mesh's outer nodes stand 20 to 80 st high; the far plain was at 16: a
   4 to 64 st step with nothing under it, seen from above as a hard edge round the whole country.
3. **Flat empty plains and strip-like ranges.** Behind the foothills and between the ranges the far plain was
   flat; from the air each range read as a strip standing on a flat floor.
4. **Fog cards from above.** The foothill cards (tops about 250 st) are seen from up to 3.9 degrees above at
   300 st: a vertical sheet on the ground, not haze.
5. **Streaming holes.** With StreamingTargetRadius 1,024 a client that has not streamed the town's terrain in has
   nothing under it: the land mesh is not drawn over the town, so from the balloon the ground beyond about 1 km
   would be sky. Whether Roblox draws streamed-out terrain from far off is not known here (spike S11 never ran).
6. **Distant lights.** The beacon, lighthouse, harbour lights, the coaster's riding light and the pier lamps are
   0.2 to 1 px from the eye points; the farms had no lights at all.

## What was drawn and changed

- **Hills** (World/FarHills, drawn by tools/bake/backdrop): seven rings round the land mesh rectangle (rounded
  corners) out to 13.5 km past it, alternately a crest row and a valley, each crest row higher (about 100, 200, 300
  st) up to a rim of far hills 430 to 620 st high, taller than any eye in the cruise band, so no line of sight
  runs past the land. Ring 0 is the land mesh's own outer nodes; rings are joined by a zipper triangulation (no
  gap, no T-junction), triangles too big for a 2,048-st wedge are halved along the longest edge. Colours: fields
  and woods on the near rows, meadow and wood further out, mixed toward a blue haze with distance (Grass material throughout: a smooth one would glint off kilometre-wide faces at a low sun). The rows fall
  to a beach at the coast, whose line wanders ring to ring (bays and points, up to 300 st); the rim runs into the
  sea as a headland. The ranges' skirts and the fog cards now stand on this land (sunk 18, 25 and 30 st).
- **Ocean** to 30 km past the town on every sea side (x -32,800..35,200, z to 31,600), lighter toward the horizon,
  and under the far coast's bays from z 1,000 beyond the land mesh.
- **Underlay**: a coarse sheet under the town's terrain, at least 3 st under it everywhere and 6 st under every
  carve (storm drains and every bake's TerrainCarve), so it never shows while the terrain is there.
- **Glows**: a "Glow" BillboardGui (fixed-size dot, unlit) on each far light; Client/World/Sky shows it at dusk and
  night while its light is on (blinking with the beacon, the harbour lights and the lighthouse). Farms get a lit
  window each.
- **Sky**: fog cards fade as the camera rises over their tops (`Sky.cardFade`: nothing at or below the top, gone
  by 4 degrees above). Lighting (World/SkyKeys, the D7 preset) is untouched: the street-level state at every keyed
  hour equals `tests/golden/sky_street_level.json`, made from w0-foundation's SkyKeys.

A mesh would be cheaper in parts: the hills as MeshPart tiles (each within 2,048 st) would be about 170 to 200
parts instead of 1,084 wedges, but each tile is a Blender asset to upload; the wedges keep the bake procedural and
offline. The ocean cannot get cheaper either way (every part is capped at 2,048 st).

## Only a look in Studio (or a phone) can confirm

- How far Roblox's Atmosphere lets the eye see, and whether the 0.5-degree strip between the 30-km sea edge and the
  horizon glow at 300 st reads as sea haze (it should; the haze colour fills below the horizon).
- Whether streamed-out terrain is drawn from the balloon (the underlay covers it if not), and that the underlay
  never shows through anywhere in the town.
- The colour of the far rows under the real Atmosphere at sunrise, sunset and night (the baked haze could add to
  the engine's and wash the rim out).
- Whether a SurfaceGui fog card is drawn from behind (no eye point sees one from behind).
- Phones: the backdrop is Persistent and always drawn; the frame-rate manager may shorten the view distance on
  low graphics levels, cutting the far rows before the haze does.
