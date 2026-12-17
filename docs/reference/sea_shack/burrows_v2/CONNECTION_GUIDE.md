# Sea Shack — burrow connection guide

This guide uses the final, bottom-centred coordinates in [asset_specs.json](asset_specs.json). All values are in metres. A socket position is the centre of the walking surface at the connection plane; its normal points outward from the asset.

## Scale and axes

The tunnels are intentionally generous, stylized game spaces for Sea Shack, not life-size gopher holes. Standard ports are **1.60 m wide at the floor and 1.50 m high at the crown**, with a half-ellipse profile. They are not rectangular openings: available width decreases toward the crown. The analytical profile is `x = 0.8 cos(θ)`, `z = 0.1 + 1.5 sin(θ)`, for `θ` from 0 to π before final centring. The final tunnel and headquarters mouths use explicit matching collars; organic surface tessellation remains inside the passage. Use the included measured validation and game-controller tests when deciding clearance.

The ordinary walking surface is **0.10 m above the prop origin**. To place that surface at world height zero, place the module at Blender Z = −0.10 or glTF Y = −0.10. All assets have unit scale.

Blender uses X right, Y depth and Z up, with the entrance front facing −Y. glTF uses X right, Y up and front +Z. Convert any point or direction with **`(x, y, z) Blender → (x, z, −y) glTF`**. Rotate horizontally around Blender Z or glTF Y.

## Joining modules

1. Choose an outgoing socket A on the placed module and an incoming socket B on the new module.
2. Rotate B around the vertical axis until the two socket outward normals point in opposite directions. Keep the model upright and at unit scale.
3. Translate B until the two socket positions coincide in world space, including floor height.
4. Configure collision in the target engine and test the seam with the intended gopher controller.

For rigid transforms, if A has rotation `R_A` and translation `t_A`, choose `R_B` so `R_B n_B = −R_A n_A`, then use **`t_B = t_A + R_A p_A − R_B p_B`**. Use one coordinate system consistently.

## Placement notes

- Two unrotated Straight sections join back-to-front at 3.0 m centre spacing: A at Blender `(0, 0, 0)`, B at `(0, 3, 0)`, or glTF `(0, 0, −3)`.
- Different organic silhouettes have different bounding-centre offsets. Even when passages are on the same axis, their socket X coordinates may differ slightly. Match socket points rather than rounding object positions.
- Curve turns left by 90°. The Y-junction has two diagonal outgoing normals; rotate the next section to match the chosen branch.
- CozyNest and Pantry have one entrance each. Hangout has two opposite connecting necks. The furnishings are fixed geometry.
- Each entrance/exit variant has one rear attachment socket. Its `front_entrance` point identifies the visible exterior burrow mouth; it is not an additional rear connection plane. The dirt or sand approach apron extends beyond that mouth.
- SandDuneExit is the light sandy beach variant. It has its own footprint and socket offset, so use its coordinates rather than those of MeadowMound.
- `walking_routes_blender` in the manifest records intended floor-level route samples through tunnel and room cores. Treat these as layout and validation aids, not navigation meshes. Entrances are checked locally through their mouths.
- No engine collision shapes or gopher character are included. Interior roots, furniture and the arched ceiling affect the actual controller clearance.

## Socket reference

Indices below are zero-based. Every listed socket has a 1.60 m floor width and 1.50 m crown height. Coordinates below preserve six decimal places where needed; they are asset-space values after final centring.

### SS_TUN_01 — SeaShack_Gopher_Straight_01

[GLB](SeaShack_Gopher_Straight_01_v2.glb) · Tunnel · 2.194 × 3.000 × 1.977 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(0.006492, -1.5, 0.1)` | `(0, -1, 0)` | `(0.006492, 0.1, 1.5)` | `(0, 0, 1)` |
| 1 | `(0.006492, 1.5, 0.1)` | `(0, 1, 0)` | `(0.006492, 0.1, -1.5)` | `(0, 0, -1)` |

### SS_TUN_02 — SeaShack_Gopher_Curve_02

[GLB](SeaShack_Gopher_Curve_02_v2.glb) · Tunnel · 3.100 × 3.097 × 1.968 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(0.45008, -1.548411, 0.1)` | `(0, -1, 0)` | `(0.45008, 0.1, 1.548411)` | `(0, 0, 1)` |
| 1 | `(-1.54992, 0.451589, 0.1)` | `(-1, 0, 0)` | `(-1.54992, 0.1, -0.451589)` | `(-1, 0, 0)` |

### SS_TUN_03 — SeaShack_Gopher_YJunction_03

[GLB](SeaShack_Gopher_YJunction_03_v2.glb) · Tunnel · 4.471 × 4.252 × 1.976 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(0, -2.126033, 0.1)` | `(0, -1, 0)` | `(0, 0.1, 2.126033)` | `(0, 0, 1)` |
| 1 | `(-1.5, 1.373967, 0.1)` | `(-0.707107, 0.707107, 0)` | `(-1.5, 0.1, -1.373967)` | `(-0.707107, 0, -0.707107)` |
| 2 | `(1.5, 1.373967, 0.1)` | `(0.707107, 0.707107, 0)` | `(1.5, 0.1, -1.373967)` | `(0.707107, 0, -0.707107)` |

### SS_TUN_04 — SeaShack_Gopher_RootWiggle_04

[GLB](SeaShack_Gopher_RootWiggle_04_v2.glb) · Tunnel · 2.509 × 3.500 × 1.998 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.001217, -1.75, 0.1)` | `(0, -1, 0)` | `(-0.001217, 0.1, 1.75)` | `(0, 0, 1)` |
| 1 | `(-0.001217, 1.75, 0.1)` | `(0, 1, 0)` | `(-0.001217, 0.1, -1.75)` | `(0, 0, -1)` |

### SS_HQ_01 — SeaShack_Gopher_CozyNest_05

[GLB](SeaShack_Gopher_CozyNest_05_v2.glb) · Headquarters · 4.419 × 4.622 × 2.126 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.013463, -2.311065, 0.1)` | `(0, -1, 0)` | `(-0.013463, 0.1, 2.311065)` | `(0, 0, 1)` |

### SS_HQ_02 — SeaShack_Gopher_Pantry_06

[GLB](SeaShack_Gopher_Pantry_06_v2.glb) · Headquarters · 4.673 × 4.611 × 2.098 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(0.003068, -2.30527, 0.1)` | `(0, -1, 0)` | `(0.003068, 0.1, 2.30527)` | `(0, 0, 1)` |

### SS_HQ_03 — SeaShack_Gopher_Hangout_07

[GLB](SeaShack_Gopher_Hangout_07_v2.glb) · Headquarters · 4.762 × 5.500 × 2.204 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.001577, -2.75, 0.1)` | `(0, -1, 0)` | `(-0.001577, 0.1, 2.75)` | `(0, 0, 1)` |
| 1 | `(-0.001577, 2.75, 0.1)` | `(0, 1, 0)` | `(-0.001577, 0.1, -2.75)` | `(0, 0, -1)` |

### SSH_ENT_01 — SeaShack_MeadowMound

[GLB](SeaShack_MeadowMound_v2.glb) · Entrance · 3.821 × 3.572 × 2.472 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.020958, 1.786224, 0.1)` | `(0, 1, 0)` | `(-0.020958, 0.1, -1.786224)` | `(0, 0, -1)` |

Exterior mouth reference: Blender `(-0.020958, -0.213776, 0.1)` / glTF `(-0.020958, 0.1, 0.213776)`. Approach faces Blender −Y / glTF +Z.

### SSH_ENT_02 — SeaShack_RootsideEntrance

[GLB](SeaShack_RootsideEntrance_v2.glb) · Entrance · 3.821 × 3.572 × 2.391 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.020958, 1.786224, 0.1)` | `(0, 1, 0)` | `(-0.020958, 0.1, -1.786224)` | `(0, 0, -1)` |

Exterior mouth reference: Blender `(-0.020958, -0.213776, 0.1)` / glTF `(-0.020958, 0.1, 0.213776)`. Approach faces Blender −Y / glTF +Z.

### SSH_ENT_03 — SeaShack_PebbleGardenEntrance

[GLB](SeaShack_PebbleGardenEntrance_v2.glb) · Entrance · 3.832 × 3.572 × 2.428 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.015718, 1.786224, 0.1)` | `(0, 1, 0)` | `(-0.015718, 0.1, -1.786224)` | `(0, 0, -1)` |

Exterior mouth reference: Blender `(-0.015718, -0.213776, 0.1)` / glTF `(-0.015718, 0.1, 0.213776)`. Approach faces Blender −Y / glTF +Z.

### SSH_ENT_04 — SeaShack_SandDuneExit

[GLB](SeaShack_SandDuneExit_v2.glb) · Entrance · 4.167 × 3.720 × 2.345 m bounding size.

| Socket | Blender position (X,Y,Z) | Blender outward | glTF position (X,Y,Z) | glTF outward |
|---|---|---|---|---|
| 0 | `(-0.022853, 1.860164, 0.1)` | `(0, 1, 0)` | `(-0.022853, 0.1, -1.860164)` | `(0, 0, -1)` |

Exterior mouth reference: Blender `(-0.022853, -0.139836, 0.1)` / glTF `(-0.022853, 0.1, 0.139836)`. Approach faces Blender −Y / glTF +Z.

## Preview and validation notes

Headquarters cutaway PNGs are illustrative only; no cutaway geometry is used in the delivered GLBs. Front, three-quarter and interior previews show the actual complete assets.

Consult [passability_validation.json](passability_validation.json) for actual tested openings, route samples and tolerances, and [brief_validation.json](brief_validation.json) for origin and budget checks. These tests supplement, rather than replace, collision testing in Sea Shack.
