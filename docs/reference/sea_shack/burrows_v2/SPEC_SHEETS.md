# Sea Shack — custom gopher burrow specifications

Eleven custom, stylized game assets: **four tunnel sections, three headquarters spaces and four entrance/exit variants**. The sandy beach exit is the fourth entrance variant. These use generous game-scale proportions, not literal real-world gopher burrow dimensions.

Each GLB is a self-contained glTF 2.0 binary file with embedded PBR maps. Units are metres, Y is up, and the entrance front faces +Z in glTF (−Y in Blender). Origins are at the bottom centre of the complete bounding footprint.

## Pack conventions

- V2 reference limits: at most 30,000 triangles, four materials and 2048px textures per asset. Every delivered texture is 512 × 512px.
- Each listed material has three embedded PNG maps: sRGB base colour, tangent-space normal, and packed ambient occlusion / roughness / metallic. All materials are nonmetal (Metallic 0).
- Normals, UVs and tangents are exported. No vertex colours, Draco compression, runtime procedural shaders, cameras or lights are required.
- These are static environment props. Bones: 0. Animations: none. Shared skeleton and rig requirements do not apply.
- No characters or engine-specific collision shapes are included. Configure collision and controller clearance in the target game.
- Project metadata identifies **Sea Shack**. The prior GameTemplate.org shop copyright and license are not embedded in this custom pack.

## Preview images

[Whole-pack group preview](previews/sea_shack_group.png)
 
Each model has front, three-quarter and interior views. Headquarters also have an illustrative cutaway preview: upper front surfaces are hidden only in that preview so furnishings can be seen. The actual GLBs retain their complete roofs and walls.

## File index

| Model | Category | Size W × D × H (m) | Triangles | Materials | Embedded images | GLB |
|---|---|---|---:|---:|---:|---|
| SeaShack_Gopher_Straight_01 | Tunnel | 2.194 × 3.000 × 1.977 | 8,022 | 2 | 6 | [Download](SeaShack_Gopher_Straight_01_v2.glb) |
| SeaShack_Gopher_Curve_02 | Tunnel | 3.100 × 3.097 × 1.968 | 9,468 | 2 | 6 | [Download](SeaShack_Gopher_Curve_02_v2.glb) |
| SeaShack_Gopher_YJunction_03 | Tunnel | 4.471 × 4.252 × 1.976 | 14,936 | 2 | 6 | [Download](SeaShack_Gopher_YJunction_03_v2.glb) |
| SeaShack_Gopher_RootWiggle_04 | Tunnel | 2.509 × 3.500 × 1.998 | 10,126 | 3 | 9 | [Download](SeaShack_Gopher_RootWiggle_04_v2.glb) |
| SeaShack_Gopher_CozyNest_05 | Headquarters | 4.419 × 4.622 × 2.126 | 19,464 | 4 | 12 | [Download](SeaShack_Gopher_CozyNest_05_v2.glb) |
| SeaShack_Gopher_Pantry_06 | Headquarters | 4.673 × 4.611 × 2.098 | 21,418 | 4 | 12 | [Download](SeaShack_Gopher_Pantry_06_v2.glb) |
| SeaShack_Gopher_Hangout_07 | Headquarters | 4.762 × 5.500 × 2.204 | 22,528 | 4 | 12 | [Download](SeaShack_Gopher_Hangout_07_v2.glb) |
| SeaShack_MeadowMound | Entrance | 3.821 × 3.572 × 2.472 | 3,578 | 3 | 9 | [Download](SeaShack_MeadowMound_v2.glb) |
| SeaShack_RootsideEntrance | Entrance | 3.821 × 3.572 × 2.391 | 3,890 | 4 | 12 | [Download](SeaShack_RootsideEntrance_v2.glb) |
| SeaShack_PebbleGardenEntrance | Entrance | 3.832 × 3.572 × 2.428 | 3,656 | 4 | 12 | [Download](SeaShack_PebbleGardenEntrance_v2.glb) |
| SeaShack_SandDuneExit | Entrance | 4.167 × 3.720 × 2.345 | 2,696 | 3 | 9 | [Download](SeaShack_SandDuneExit_v2.glb) |

## SeaShack_Gopher_Straight_01

A softly rounded, hollow straight passage with warm earth walls and a level soil track.

| Specification | Value |
|---|---|
| ID | SS_TUN_01 |
| Category | Tunnel |
| Tier | V2 |
| Size — width × depth × height | 2.194 × 3.000 × 1.977 m |
| Triangles | 8,022 |
| Materials | 2: Earth, Soil |
| Embedded textures | 6 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 475,276 bytes (0.45 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 2 |

[GLB](SeaShack_Gopher_Straight_01_v2.glb) · [Front](previews/SeaShack_Gopher_Straight_01_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_Straight_01_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_Straight_01_v2_interior.png)

## SeaShack_Gopher_Curve_02

A continuous hollow left bend with a gentle rounded interior.

| Specification | Value |
|---|---|
| ID | SS_TUN_02 |
| Category | Tunnel |
| Tier | V2 |
| Size — width × depth × height | 3.100 × 3.097 × 1.968 m |
| Triangles | 9,468 |
| Materials | 2: Earth, Soil |
| Embedded textures | 6 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 531,984 bytes (0.51 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 2 |

[GLB](SeaShack_Gopher_Curve_02_v2.glb) · [Front](previews/SeaShack_Gopher_Curve_02_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_Curve_02_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_Curve_02_v2_interior.png)

## SeaShack_Gopher_YJunction_03

A three-way organic fork with a roomy central meeting pocket.

| Specification | Value |
|---|---|
| ID | SS_TUN_03 |
| Category | Tunnel |
| Tier | V2 |
| Size — width × depth × height | 4.471 × 4.252 × 1.976 m |
| Triangles | 14,936 |
| Materials | 2: Earth, Soil |
| Embedded textures | 6 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 776,476 bytes (0.74 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 3 |

[GLB](SeaShack_Gopher_YJunction_03_v2.glb) · [Front](previews/SeaShack_Gopher_YJunction_03_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_YJunction_03_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_YJunction_03_v2_interior.png)

## SeaShack_Gopher_RootWiggle_04

A gently wandering tunnel with small branching roots at the passage edges.

| Specification | Value |
|---|---|
| ID | SS_TUN_04 |
| Category | Tunnel |
| Tier | V2 |
| Size — width × depth × height | 2.509 × 3.500 × 1.998 m |
| Triangles | 10,126 |
| Materials | 3: Earth, Root, Soil |
| Embedded textures | 9 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 813,812 bytes (0.78 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 2 |

[GLB](SeaShack_Gopher_RootWiggle_04_v2.glb) · [Front](previews/SeaShack_Gopher_RootWiggle_04_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_RootWiggle_04_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_RootWiggle_04_v2_interior.png)

## SeaShack_Gopher_CozyNest_05

A round sleeping chamber furnished with a gathered twig rim, leaf mattress and pillow, loose leaves, and little seed keepsakes.

| Specification | Value |
|---|---|
| ID | SS_HQ_01 |
| Category | Headquarters |
| Tier | V2 |
| Size — width × depth × height | 4.419 × 4.622 × 2.126 m |
| Triangles | 19,464 |
| Materials | 4: Earth, Leaf, Root, Soil |
| Embedded textures | 12 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 1,263,088 bytes (1.20 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_Gopher_CozyNest_05_v2.glb) · [Front](previews/SeaShack_Gopher_CozyNest_05_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_CozyNest_05_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_CozyNest_05_v2_interior.png) · [Illustrative cutaway](previews/SeaShack_Gopher_CozyNest_05_v2_cutaway.png)

## SeaShack_Gopher_Pantry_06

A rounded food-store chamber with seed piles, carrots, leafy greens and small mushrooms arranged in side pockets.

| Specification | Value |
|---|---|
| ID | SS_HQ_02 |
| Category | Headquarters |
| Tier | V2 |
| Size — width × depth × height | 4.673 × 4.611 × 2.098 m |
| Triangles | 21,418 |
| Materials | 4: Accent, Earth, Leaf, Soil |
| Embedded textures | 12 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 1,149,292 bytes (1.10 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_Gopher_Pantry_06_v2.glb) · [Front](previews/SeaShack_Gopher_Pantry_06_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_Pantry_06_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_Pantry_06_v2_interior.png) · [Illustrative cutaway](previews/SeaShack_Gopher_Pantry_06_v2_cutaway.png)

## SeaShack_Gopher_Hangout_07

A clover-shaped gathering chamber with a root table, leaf-cushioned stools and a small leaf-and-twig resting nook.

| Specification | Value |
|---|---|
| ID | SS_HQ_03 |
| Category | Headquarters |
| Tier | V2 |
| Size — width × depth × height | 4.762 × 5.500 × 2.204 m |
| Triangles | 22,528 |
| Materials | 4: Earth, Leaf, Root, Soil |
| Embedded textures | 12 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 1,372,980 bytes (1.31 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 2 |

[GLB](SeaShack_Gopher_Hangout_07_v2.glb) · [Front](previews/SeaShack_Gopher_Hangout_07_v2_front.png) · [Three-quarter](previews/SeaShack_Gopher_Hangout_07_v2_three_quarter.png) · [Interior](previews/SeaShack_Gopher_Hangout_07_v2_interior.png) · [Illustrative cutaway](previews/SeaShack_Gopher_Hangout_07_v2_cutaway.png)

## SeaShack_MeadowMound

A soft earth entrance mound with a dirt approach and individual grass-blade tufts.

| Specification | Value |
|---|---|
| ID | SSH_ENT_01 |
| Category | Entrance |
| Tier | V2 |
| Size — width × depth × height | 3.821 × 3.572 × 2.472 m |
| Triangles | 3,578 |
| Materials | 3: Earth, Grass, Soil |
| Embedded textures | 9 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 540,916 bytes (0.52 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_MeadowMound_v2.glb) · [Front](previews/SeaShack_MeadowMound_v2_front.png) · [Three-quarter](previews/SeaShack_MeadowMound_v2_three_quarter.png) · [Interior](previews/SeaShack_MeadowMound_v2_interior.png)

## SeaShack_RootsideEntrance

A grass-fringed earth entrance with curved branching roots around the burrow mouth.

| Specification | Value |
|---|---|
| ID | SSH_ENT_02 |
| Category | Entrance |
| Tier | V2 |
| Size — width × depth × height | 3.821 × 3.572 × 2.391 m |
| Triangles | 3,890 |
| Materials | 4: Earth, Grass, Root, Soil |
| Embedded textures | 12 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 802,564 bytes (0.77 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_RootsideEntrance_v2.glb) · [Front](previews/SeaShack_RootsideEntrance_v2_front.png) · [Three-quarter](previews/SeaShack_RootsideEntrance_v2_three_quarter.png) · [Interior](previews/SeaShack_RootsideEntrance_v2_interior.png)

## SeaShack_PebbleGardenEntrance

A rounded dirt entrance with smooth pebbles and small grass tufts.

| Specification | Value |
|---|---|
| ID | SSH_ENT_03 |
| Category | Entrance |
| Tier | V2 |
| Size — width × depth × height | 3.832 × 3.572 × 2.428 m |
| Triangles | 3,656 |
| Materials | 4: Earth, Grass, Soil, Stone |
| Embedded textures | 12 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 621,712 bytes (0.59 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_PebbleGardenEntrance_v2.glb) · [Front](previews/SeaShack_PebbleGardenEntrance_v2_front.png) · [Three-quarter](previews/SeaShack_PebbleGardenEntrance_v2_three_quarter.png) · [Interior](previews/SeaShack_PebbleGardenEntrance_v2_interior.png)

## SeaShack_SandDuneExit

An exit into pale beach sand, with a soft sandy mound, sparse slender beach grass and small smooth pebbles.

| Specification | Value |
|---|---|
| ID | SSH_ENT_04 |
| Category | Entrance |
| Tier | V2 |
| Size — width × depth × height | 4.167 × 3.720 × 2.345 m |
| Triangles | 2,696 |
| Materials | 3: Grass, Sand, Stone |
| Embedded textures | 9 PNG images; each 512 × 512px; base colour, normal and ORM for each material |
| Bones | 0 |
| Animations | None — static prop |
| File size | 447,156 bytes (0.43 MiB) |
| Format | glTF 2.0 binary (.glb), 1 unit = 1 m, Y up |
| Connector count | 1 |

[GLB](SeaShack_SandDuneExit_v2.glb) · [Front](previews/SeaShack_SandDuneExit_v2_front.png) · [Three-quarter](previews/SeaShack_SandDuneExit_v2_three_quarter.png) · [Interior](previews/SeaShack_SandDuneExit_v2_interior.png)

## Connection data and checks

Use [CONNECTION_GUIDE.md](CONNECTION_GUIDE.md) and the exact coordinates in [asset_specs.json](asset_specs.json) to place modules. The organic bounds are not a reliable snap grid.

Validation is recorded separately: [structural and budget report](brief_validation.json), [Khronos validator summary](khronos_validation/khronos_summary.json), [passability samples](passability_validation.json), and [Blender import report](import_checks.json). Read the reports for measured results and any limitations. Sampled rays and routes are not a replacement for capsule collision testing in the game.
