"""Review renders of the gopher burrows and the gopher (BRIEF_ADDENDUM D53) into docs/renders/d53/.

Run with Blender's Python (bpy), no GPU (CYCLES on the CPU), from the repo root:
  taskset -c 2,3 <venv>/python -I tools/blender/burrows/render_review.py --layout <layout.json> --what sheet|interior|gopher

<layout.json> is the compiled layout (generated/Burrows.luau as JSON: pieces, networks, routes). Each piece is the
owner's GLB put through the same bake as the export (tools/blender/burrows/export_modules.py: his metres at
data/art/burrow_modules.json's studsPerMetre, the ramps sheared by their drop, the floor at 0), then placed at its
frame in the layout. Blender axes here: X = -x, Y = z, Z = y of the game (so a piece's yaw is a turn about +Z).
  sheet     one 3/4 view of each network as built (every piece as used), net_<id>.png
  interior  the inside of a burrow from a squirrel's eye (Enclosure.BODY 1.7 high, the eye 0.55 over the head), with a
            squirrel-sized box (1.6 x 1.7 x 3.2) ahead for scale and the bake's glows lit: interior_<n>.png
  gopher    the owner's rig at the game's scale (2 studs a metre) in its rest pose and in its Run, Dig and Chatter clips: gopher.png
"""

import argparse
import importlib.util
import json
import math
import os
import sys

import bpy  # noqa: I001
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
OUT = os.path.join(ROOT, "docs", "renders", "d53")
spec = importlib.util.spec_from_file_location("export_modules", os.path.join(os.path.dirname(__file__), "export_modules.py"))
em = importlib.util.module_from_spec(spec)
spec.loader.exec_module(em)


def cycles(w, h, samples=24):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX" if "AgX" in [i.identifier for i in sc.view_settings.bl_rna.properties["view_transform"].enum_items] else "Filmic"


def world(colour, strength):
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (*colour, 1)
    bg.inputs[1].default_value = strength
    bpy.context.scene.world = w


def place_piece(p, art, specs):
    """The owner's piece as the export bakes it, joined, at its frame. Returns the object."""
    module = p["module"]
    entry = art["modules"][module]
    name = em.PIECES["Straight"] if entry["category"] == "Ramp" else em.PIECES[module]
    sp = specs[name]
    scale = art["studsPerMetre"]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(em.PACK, sp["file"]))
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == "MESH"]
    drop = entry.get("drop")
    shear = em.shear_fn(None if drop is None else drop / scale)
    # em.bake's own clean-up removes every non-mesh object of the scene: only this piece's are here to remove
    for o in meshes:
        if o.data.users > 1:
            o.data = o.data.copy()
    for o in meshes:
        mw = o.matrix_world.copy()
        o.data.transform(mw)
        if mw.determinant() < 0:
            o.data.flip_normals()
        for v in o.data.vertices:
            x, y, z = v.co.x, v.co.y, v.co.z
            if shear:
                x, y, z = shear(x, y, z)
            v.co = Vector((x * scale, y * scale, (z - em.FLOOR_M) * scale))
        o.data.update()
    for o in meshes:
        o.parent = None
        o.matrix_world.identity()
    for o in new:
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = p["id"]
    f = p["frame"]
    ob.location = (-f[0], f[2], f[1])
    ob.rotation_mode = "XYZ"  # (the glTF importer leaves its objects in quaternions)
    ob.rotation_euler = (0, 0, f[3])
    return ob


def look(cam, eye, at, lens=28):
    cam.location = eye
    d = Vector(at) - Vector(eye)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.clip_start = 0.05
    cam.data.clip_end = 2000


def g2b(x, y, z):
    return Vector((-x, z, y))


def sheet(layout, art, specs, only=None):
    for net in layout["networks"]:
        if only and net["id"] != only:
            continue
        em.reset()
        cycles(1100, 760, 24)
        world((0.55, 0.62, 0.7), 0.9)
        obs = [place_piece(p, art, specs) for p in layout["pieces"] if p["net"] == net["id"]]
        lo = Vector((min(o.location.x for o in obs), min(o.location.y for o in obs), min(o.location.z for o in obs)))
        hi = Vector((max(o.location.x for o in obs), max(o.location.y for o in obs), max(o.location.z for o in obs)))
        c = (lo + hi) / 2
        r = max((hi - lo).length / 2, 20) + 14
        sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
        sun.data.energy = 3.2
        sun.rotation_euler = (math.radians(40), math.radians(10), math.radians(30))
        bpy.context.scene.collection.objects.link(sun)
        cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
        bpy.context.scene.collection.objects.link(cam)
        bpy.context.scene.camera = cam
        look(cam, c + Vector((0.75, -0.95, 1.05)).normalized() * r * 2.1, c, 35)
        bpy.context.scene.render.filepath = os.path.join(OUT, f"net_{net['id']}.png")
        bpy.ops.render.render(write_still=True)
        print("wrote", bpy.context.scene.render.filepath, flush=True)


def interior(layout, art, specs, shots):
    for n, (net_id, route_id, u, ahead) in enumerate(shots, 1):
        em.reset()
        cycles(1280, 720, 48)
        world((0.75, 0.82, 0.9), 0.04)
        for p in layout["pieces"]:
            if p["net"] == net_id:
                place_piece(p, art, specs)
        route = next(r for r in layout["routes"] if r["id"] == route_id)
        pts = route["points"]
        i = max(0, min(len(pts) - 1, int(round(u * (len(pts) - 1)))))
        j = max(0, min(len(pts) - 1, i + ahead))
        q, a = pts[i], pts[j]
        eye = g2b(q[0], q[1] + 1.7 + 0.55, q[2])
        at = g2b(a[0], a[1] + 1.4, a[2])
        # a squirrel-sized box on the floor a little ahead (Enclosure.BODY 1.6 wide, 1.7 high; 3.2 long)
        k = max(0, min(len(pts) - 1, i + max(2, ahead // 2)))
        s, s2 = pts[k], pts[min(len(pts) - 1, k + 1)]
        bpy.ops.mesh.primitive_cube_add(size=1, location=g2b(s[0], s[1] + 0.85, s[2]))
        box = bpy.context.active_object
        box.scale = (1.6, 3.2, 1.7)
        box.rotation_euler = (0, 0, -math.atan2(-(s2[0] - s[0]), s2[2] - s[2]))
        mat = bpy.data.materials.new("Squirrel")
        mat.use_nodes = True
        mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.9, 0.35, 0.08, 1)
        box.data.materials.append(mat)
        # the bake's glows: a warm light over each room and just inside each mouth (tools/bake/burrows/Build)
        for p in layout["pieces"]:
            if p["net"] != net_id or p["kind"] not in ("Headquarters", "Entrance"):
                continue
            f = p["frame"]
            room = p["kind"] == "Headquarters"
            li = bpy.data.objects.new("Glow", bpy.data.lights.new("Glow", "POINT"))
            li.data.color = (1.0, 0.77, 0.5)
            li.data.energy = 900 if room else 260
            li.data.shadow_soft_size = 0.6
            if room:
                li.location = g2b(f[0], f[1] + 3.6, f[2])
            else:
                m = art["modules"][p["module"]]["mouth"]
                lz = m[2] + 2.5
                c, s_ = math.cos(f[3]), math.sin(f[3])
                li.location = g2b(f[0] + lz * s_, f[1] + 3.2, f[2] + lz * c)
            bpy.context.scene.collection.objects.link(li)
        # and a soft fill where the body is (the player's view; the game's own ambient)
        fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", "POINT"))
        fill.data.energy = 120
        fill.data.color = (1.0, 0.85, 0.7)
        fill.location = eye + Vector((0, 0, 0.3))
        bpy.context.scene.collection.objects.link(fill)
        cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
        bpy.context.scene.collection.objects.link(cam)
        bpy.context.scene.camera = cam
        look(cam, eye, at, 18)
        bpy.context.scene.render.filepath = os.path.join(OUT, f"interior_{n}_{net_id}.png")
        bpy.ops.render.render(write_still=True)
        print("wrote", bpy.context.scene.render.filepath, flush=True)


def gopher(art):
    em.reset()
    cycles(1400, 620, 48)
    world((0.78, 0.84, 0.9), 0.8)
    path = os.path.join(ROOT, "docs", "reference", "sea_shack", "gopher", "SeaShack_Gopher_Rig.glb")
    scale = art["gopher"]["scale"]
    shots = [("rest", None, 0.0), ("Run", "Run", 0.3), ("Dig", "Dig", 0.4), ("Chatter", "Chatter", 0.2)]
    for k, (label, action, frac) in enumerate(shots):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        new = [o for o in bpy.data.objects if o not in before]
        roots = [o for o in new if o.parent is None]
        arm = next((o for o in new if o.type == "ARMATURE"), None)
        for o in roots:
            o.scale = (scale, scale, scale)
            o.location = (k * 4.4 - 6.6, 0, 0)
        if arm is None:
            continue
        # The importer stacks every clip as NLA tracks on each copy; drop them, play the one clip, then freeze
        # that pose on the bones so the next copy's frame does not move this one.
        ad = arm.animation_data_create()
        for t in list(ad.nla_tracks):
            ad.nla_tracks.remove(t)
        ad.action = None
        if action:
            act = next((a for a in bpy.data.actions if a.name.lower().startswith(action.lower())), None)
            if act:
                ad.action = act
                if len(act.slots) > 0:
                    ad.action_slot = act.slots[0]
                f0, f1 = act.frame_range
                bpy.context.scene.frame_set(int(f0 + (f1 - f0) * frac))
                bpy.context.view_layer.update()
        frozen = {pb.name: pb.matrix_basis.copy() for pb in arm.pose.bones}
        ad.action = None
        for pb in arm.pose.bones:
            pb.matrix_basis = frozen[pb.name]
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
    ground = bpy.context.active_object
    mat = bpy.data.materials.new("Grass")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.22, 0.38, 0.16, 1)
    ground.data.materials.append(mat)
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(-35))
    bpy.context.scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam
    look(cam, Vector((0.0, -17.0, 3.6)), Vector((0.0, 0.0, 1.0)), 40)
    bpy.context.scene.render.filepath = os.path.join(OUT, "gopher.png")
    bpy.ops.render.render(write_still=True)
    print("wrote", bpy.context.scene.render.filepath, flush=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("--layout", required=True)
    ap.add_argument("--what", required=True)
    ap.add_argument("--net", default=None)
    a = ap.parse_args(argv)
    os.makedirs(OUT, exist_ok=True)
    with open(a.layout) as fh:
        layout = json.load(fh)
    with open(os.path.join(ROOT, "data", "art", "burrow_modules.json")) as fh:
        art = json.load(fh)
    with open(em.SPECS) as fh:
        specs = {s["name"]: s for s in json.load(fh)}
    if a.what == "sheet":
        sheet(layout, art, specs, a.net)
    elif a.what == "interior":
        # (network, route, how far along, points ahead to look): a run down into a room, a junction, a dune ramp
        interior(layout, art, specs, [("kite_dunes", 9608, 0.62, 10), ("sycamore_roots", 9601, 0.8, 8), ("tabasco_garden", 9604, 0.5, 10)])
    elif a.what == "gopher":
        gopher(art)


if __name__ == "__main__":
    main()
