# Sea Shack — cozy gopher burrows

Eleven custom GLBs made for the Sea Shack game:

- Four tunnel sections: straight, rounded left turn, natural Y fork, and a gently wandering passage with roots.
- Three headquarters rooms: leaf-lined sleeping nest, food pantry, and root-and-leaf hangout.
- Four entrance/exit designs: meadow mound, roots, pebbles, and a pale sandy beach mound with sparse beach grass.

[Model specifications](SPEC_SHEETS.md) list every GLB, its measurements, textures and preview links. [Connection guide](CONNECTION_GUIDE.md) records the actual joining points and placement instructions.

An editable [Blender workshop](source/SeaShack_Burrow_Workshop.blend) is included, with all eleven assets arranged for inspection and their image textures packed.

## Using the models

Each GLB is a complete, self-contained static prop with embedded PBR textures. Import directly into a glTF-compatible engine. The burrows are hollow and the headquarters contain their furnishings. No lights, cameras, characters, animation rigs or engine-specific collision shapes are included. Add lighting and collision suited to your player controller.

The soft shapes use deliberately generous game scale, rather than real gopher dimensions. One unit is one metre; glTF Y is up. Origin is at the bottom centre of each model's bounds. The floor is approximately 0.10 m above that origin. Nominal joins are flat-bottomed semiellipses 1.60 m wide and 1.50 m high at the crown. Use socket coordinates from the guide: irregular mounds and grass aprons shift each model's bounding centre.

Four rear entrance sockets attach to the underground tunnel network. The grassy/dirt/sand approach areas face the open world. The sand variant uses its own light Sand surface and slender beach grass.

All materials are nonmetal. Colour, roughness, subtle normal relief and material occlusion come from packed 512px PNGs; no procedural shader is required in the engine. Geometry includes normals, UVs and tangents, with no vertex colours or Draco compression. The earlier V2 limits were retained as a technical budget: up to 30,000 triangles and four materials per model, with texture dimensions below 2048px.

## Previews

`previews/` contains front, three-quarter and interior views of every model, three additional HQ cutaway illustrations, and a group image. The cutaways temporarily hide part of the room shell for display; the delivered GLBs have complete roofs and walls. Preview-only lighting and the neutral background are not part of the models.

## Checks

All eleven final GLBs passed the official Khronos validator with zero errors or warnings, and loaded successfully in Blender and headless Godot. Final triangle counts range from 2,696 to 22,528. All seventeen connectors passed seam and approach checks; maximum measured width deviation was 3.38 mm. All 153 approach rays and 201 rays along the authored walking routes were clear. Included reports contain the detailed results. Sampled passage rays demonstrate clearance along the checked lines; they do not replace collision testing with the game's controller.

## Custom project metadata

These assets were made for Sea Shack as requested. They contain custom project metadata rather than the GameTemplate.org shop copyright and resale-license text from the earlier commercial pack brief. No shop listing, upload or website change is included. Static skeleton/animation requirements are not applicable to these environment pieces.
