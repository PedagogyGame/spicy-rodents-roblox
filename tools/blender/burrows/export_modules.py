"""The owner's Sea Shack burrow pieces -> FBX for Roblox, plus the manifest the layout, the bake and the art read.

  taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I tools/blender/burrows/export_modules.py \
      [--out build/art/burrows]

Inputs (BRIEF_ADDENDUM D53; the owner's delivery, used as delivered and scaled up uniformly):
  docs/reference/sea_shack/burrows_v2/*.glb          the eleven pieces (four tunnels, three rooms, four entrances)
  docs/reference/sea_shack/burrows_v2/asset_specs.json  sockets, mouths and walking routes (metres, Blender frame)
  data/burrows.json                                   `scale` (studs a metre) and the ramps (drops in studs)

Modules (what each upload holds): every piece as delivered, its one mesh split by material (one MeshPart a material,
named "<Module>_<Material>"); and the ramps: the Straight sheared down along its length (socket 0 at the floor, socket 1
`drop` studs lower, the cross-section upright: the end planes stay vertical and meet a level piece's port exactly), so
a burrow can dive from an entrance on the ground to the network under it. Nothing is left out.

Frames. Every vertex is taken to the module frame before export: (x, y, z) Blender -> ((x), (y), (z - 0.1)) x scale,
so the walking floor is at Blender z = 0 (the guide: "the floor is approximately 0.10 m above that origin"). The FBX
export (axis_forward Z, axis_up Y, 1 Blender unit = 1 stud: HANDOFF rule 9) gives Roblox (-bx, bz, by): the module's
own frame, X across, Y up from the floor, Z along (socket 0 of a tunnel on -Z). Every number in the manifest is in
that frame, in studs.

The checks (the manifest's `clearance`; tests/unit/burrows_art.spec.luau holds them):
  * body: along every walking route (the guide's, scaled, sheared on a ramp) the squirrel's body box
    (Shared/Routes/Enclosure.BODY 1.6 wide, 1.7 high, its feet LIFT over the floor) meets no triangle of the piece;
  * room: at every route sample the clear width at the body's middle height (rays left and right) and the ceiling
    (a ray up) are measured: the least of each is kept (room to turn and the tunnel camera's eye, CameraRig
    tunnelPoint: 0.55 over a head about 1.25 over the floor, under a ceiling it keeps 0.2 below).

Outputs in --out: <module>.fbx (embedded textures), manifest.json.
"""
import argparse
import hashlib
import json
import math
import os
import sys

import bpy  # noqa: I001 (bpy first: it provides mathutils)
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
PACK = os.path.join(ROOT, "docs", "reference", "sea_shack", "burrows_v2")
SPECS = os.path.join(PACK, "asset_specs.json")
DATA = os.path.join(ROOT, "data", "burrows.json")

# module key -> the spec's name (asset_specs.json `name`)
PIECES = {
    "Straight": "SeaShack_Gopher_Straight_01",
    "Curve": "SeaShack_Gopher_Curve_02",
    "YJunction": "SeaShack_Gopher_YJunction_03",
    "RootWiggle": "SeaShack_Gopher_RootWiggle_04",
    "CozyNest": "SeaShack_Gopher_CozyNest_05",
    "Pantry": "SeaShack_Gopher_Pantry_06",
    "Hangout": "SeaShack_Gopher_Hangout_07",
    "MeadowMound": "SeaShack_MeadowMound",
    "RootsideEntrance": "SeaShack_RootsideEntrance",
    "PebbleGardenEntrance": "SeaShack_PebbleGardenEntrance",
    "SandDuneExit": "SeaShack_SandDuneExit",
}
FLOOR_M = 0.1  # the walking floor over each piece's origin (metres)
FBX_KW = dict(
    use_selection=True,
    object_types={"MESH"},
    axis_forward="Z",
    axis_up="Y",
    apply_unit_scale=True,
    apply_scale_options="FBX_SCALE_ALL",
    mesh_smooth_type="FACE",
    use_mesh_modifiers=False,
    use_tspace=False,
    path_mode="COPY",
    embed_textures=True,
)
LIFT, BODY_W, BODY_H = 0.15, 1.6, 1.7  # Enclosure.BODY and BakedWorld.clearance's lift
MID = LIFT + BODY_H / 2  # the body's middle height over the floor
TURN = 1.6  # half the room a dead end must leave clear for the body to turn round (its length 3.2)


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def r4(v):
    return round(float(v) + 0.0, 4)


def frame(p):
    """A Blender point already in module units (studs, floor at z 0) -> the module frame (-x, z, y)."""
    return [r4(-p[0]), r4(p[2]), r4(p[1])]


def srgb(c):
    def one(x):
        x = max(0.0, min(1.0, x))
        return x * 12.92 if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055

    return [int(round(one(c[i]) * 255)) for i in range(3)]


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "NONE"


def shear_fn(drop_m):
    """The ramp's shear (metres): z falls by drop_m from socket 0 (y -1.5) to socket 1 (y +1.5)."""
    if drop_m is None:
        return None

    def f(x, y, z):
        return x, y, z - drop_m * (y + 1.5) / 3.0

    return f


def bake(objs, scale, shear):
    """World transforms, the floor shift, the shear and the scale into the vertices; every mesh at the origin."""
    for o in objs:
        if o.data.users > 1:
            o.data = o.data.copy()
    for o in objs:
        mw = o.matrix_world.copy()
        o.data.transform(mw)
        if mw.determinant() < 0:
            o.data.flip_normals()
        for v in o.data.vertices:
            x, y, z = v.co.x, v.co.y, v.co.z
            if shear:
                x, y, z = shear(x, y, z)
            v.co = Vector((x * scale, y * scale, (z - FLOOR_M) * scale))
        o.data.update()
    for o in objs:
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)


def split_by_material(objs, module):
    """One object per material, named <module>_<short material name>."""
    out = []
    for o in objs:
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        if len([m for m in o.data.materials if m]) > 1:
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.mesh.select_all(action="SELECT")
            bpy.ops.mesh.separate(type="MATERIAL")
            bpy.ops.object.mode_set(mode="OBJECT")
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        mats = [m for m in o.data.materials if m]
        short = mats[0].name.split("_")[-1] if mats else "Plain"
        o.name = f"{module}_{short}"
        o.data.name = o.name
        out.append(o)
    return sorted(out, key=lambda o: o.name)


def save_images(tmp):
    """The GLB's packed images as files beside the FBX, so the exporter can embed them."""
    os.makedirs(tmp, exist_ok=True)
    for i, img in enumerate(bpy.data.images):
        if img.packed_file is None:
            continue
        ext = {"PNG": ".png", "JPEG": ".jpg"}.get(img.file_format, ".png")
        safe = "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in img.name)
        path = os.path.join(tmp, f"{i:02d}_{safe}{ext}")
        with open(path, "wb") as fh:
            fh.write(img.packed_file.data)
        img.unpack(method="REMOVE")
        img.filepath = path
        img.reload()


def material_info(mat):
    info = {"material": mat.name if mat else None, "colour": [163, 162, 165], "texture": None}
    if not mat or not mat.node_tree:
        return info
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if not bsdf:
        return info
    info["colour"] = srgb(bsdf.inputs["Base Color"].default_value)
    s = bsdf.inputs["Base Color"]
    if s.is_linked and getattr(s.links[0].from_node, "image", None):
        img = s.links[0].from_node.image
        info["texture"] = img.name
        # the texture's mean colour: what a lost texture would show (and the lining's colour)
        px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)
        if len(px):
            info["colour"] = [int(round(c * 255)) for c in px[:, :3].mean(axis=0)]
    return info


def triangles(objs):
    """Every triangle of the module in the module frame (studs), (N, 3, 3), and a BVH over them."""
    tris = []
    for o in objs:
        me = o.data
        me.calc_loop_triangles()
        co = np.array([frame(v.co) for v in me.vertices], dtype=np.float64).reshape(-1, 3)
        idx = np.array([t.vertices[:] for t in me.loop_triangles], dtype=np.int64).reshape(-1, 3)
        tris.append(co[idx])
    t = np.concatenate(tris) if tris else np.zeros((0, 3, 3))
    verts = [Vector(p) for p in t.reshape(-1, 3)]
    polys = [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(t))]
    return t, BVHTree.FromPolygons(verts, polys)


def tri_box(tris, lo, hi):
    """Which triangles overlap the axis-aligned box [lo, hi] (separating axes: Akenine-Moller)."""
    if len(tris) == 0:
        return np.zeros(0, dtype=bool)
    c = (np.array(lo) + np.array(hi)) / 2
    h = (np.array(hi) - np.array(lo)) / 2
    v = tris - c
    hit = np.ones(len(v), dtype=bool)
    for k in range(3):
        hit &= (v[:, :, k].min(axis=1) <= h[k]) & (v[:, :, k].max(axis=1) >= -h[k])
    e = [v[:, 1] - v[:, 0], v[:, 2] - v[:, 1], v[:, 0] - v[:, 2]]
    n = np.cross(e[0], e[1])
    d = np.einsum("ij,ij->i", n, v[:, 0])
    r = np.abs(n) @ h
    hit &= np.abs(d) <= r + 1e-9
    for ei in e:
        for a in np.eye(3):
            ax = np.cross(ei, a)
            p = np.einsum("ij,ikj->ik", ax, v)
            rad = np.abs(ax) @ h
            hit &= ~((p.min(axis=1) > rad + 1e-9) | (p.max(axis=1) < -rad - 1e-9))
    return hit


def seg_frame(a, b):
    """Rows: X across (level), Y up (square to the segment), Z along a -> b."""
    z = np.array(b, dtype=np.float64) - np.array(a, dtype=np.float64)
    ln = np.linalg.norm(z)
    z /= ln
    x = np.cross([0.0, 1.0, 0.0], z)
    x /= np.linalg.norm(x)
    y = np.cross(z, x)
    return np.array([x, y, z]), ln


def body_clear(tris, route):
    """Does the body box swept along the route meet any triangle? Returns the segments it is blocked on."""
    blocked = []
    for i in range(len(route) - 1):
        a, b = route[i], route[i + 1]
        R, ln = seg_frame(a, b)
        if ln < 1e-6:
            continue
        local = (tris - np.array(a)) @ R.T
        hit = tri_box(local, (-BODY_W / 2, LIFT, 0.0), (BODY_W / 2, LIFT + BODY_H, ln))
        if hit.any():
            blocked.append(i)
    return blocked


def turn_clear(tris, p):
    """Room to turn round at a dead end: a 3.2-square of the body's height clear about p."""
    lo = (p[0] - TURN, p[1] + LIFT, p[2] - TURN)
    hi = (p[0] + TURN, p[1] + LIFT + BODY_H, p[2] + TURN)
    return not tri_box(tris, lo, hi).any()


STEP = 0.1


def trim(tris, route):
    """The route cut back from its end until the body along it and a turn at its end are clear."""
    pts = [np.array(p, dtype=np.float64) for p in route]
    total = sum(np.linalg.norm(pts[i + 1] - pts[i]) for i in range(len(pts) - 1))
    s = total
    while s > 0:
        cut, acc = [pts[0]], 0.0
        for i in range(len(pts) - 1):
            seg = np.linalg.norm(pts[i + 1] - pts[i])
            if acc + seg >= s:
                cut.append(pts[i] + (pts[i + 1] - pts[i]) * ((s - acc) / seg))
                break
            cut.append(pts[i + 1])
            acc += seg
        out = [[r4(x) for x in p] for p in cut]
        if not body_clear(tris, out) and turn_clear(tris, out[-1]):
            return out
        s -= STEP
    raise SystemExit("no clear stretch in the room")


def room(bvh, route, step=0.75):
    """The least clear width at the body's middle height and the least ceiling along the route (studs)."""
    width, ceiling = math.inf, math.inf
    for i in range(len(route) - 1):
        a, b = np.array(route[i]), np.array(route[i + 1])
        R, ln = seg_frame(a, b)
        n = max(1, int(math.ceil(ln / step)))
        for k in range(n + 1):
            p = a + (b - a) * (k / n)
            mid = Vector(p + np.array([0.0, MID, 0.0]))
            w = 0.0
            for s in (1, -1):
                hit = bvh.ray_cast(mid, Vector(R[0] * s), 50.0)
                w += hit[3] if hit[0] is not None else 50.0
            up = bvh.ray_cast(Vector(p + np.array([0.0, 0.05, 0.0])), Vector((0.0, 1.0, 0.0)), 50.0)
            c = (up[3] + 0.05) if up[0] is not None else 50.0
            width, ceiling = min(width, w), min(ceiling, c)
    return r4(width), r4(ceiling)


def socket_of(sk, scale, shear):
    p = sk["position_blender"]
    x, y, z = p
    if shear:
        x, y, z = shear(x, y, z)
    q = frame((x * scale, y * scale, (z - FLOOR_M) * scale))
    o = sk["outward_blender"]
    return {"at": q, "outward": [r4(-o[0]), r4(o[2]), r4(o[1])]}


def route_of(pts, scale, shear):
    out = []
    for x, y, z in pts:
        if shear:
            x, y, z = shear(x, y, z)
        out.append(frame((x * scale, y * scale, (z - FLOOR_M) * scale)))
    return out


def export(path, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.fbx(filepath=path, **FBX_KW)
    return os.path.getsize(path)


def build(module, spec, out, scale, drop):
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(PACK, spec["file"]))
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    shear = shear_fn(None if drop is None else drop / scale)
    bake(objs, scale, shear)
    objs = split_by_material([o for o in bpy.context.scene.objects if o.type == "MESH"], module)
    save_images(os.path.join(out, "textures", module))
    meshes = []
    for o in objs:
        me = o.data
        me.calc_loop_triangles()
        co = np.array([frame(v.co) for v in me.vertices], dtype=np.float64).reshape(-1, 3)
        lo, hi = co.min(axis=0), co.max(axis=0)
        mats = [m for m in me.materials if m]
        info = material_info(mats[0] if mats else None)
        rec = {
            "name": o.name,
            "centre": [r4(x) for x in (lo + hi) / 2],
            "size": [r4(x) for x in hi - lo],
            "tris": len(me.loop_triangles),
            "material": info["material"],
            "colour": info["colour"],
        }
        if info["texture"]:
            rec["texture"] = info["texture"]
        meshes.append(rec)
    tris, bvh = triangles(objs)
    allv = tris.reshape(-1, 3)
    lo, hi = allv.min(axis=0), allv.max(axis=0)
    sockets = [socket_of(sk, scale, shear) for sk in spec["sockets"]]
    routes = [route_of(r, scale, shear) for r in spec["walking_routes_blender"]]
    mouth = None
    if spec.get("front_entrance"):
        fx, fy, fz = spec["front_entrance"]
        mouth = frame((fx * scale, fy * scale, (fz - FLOOR_M) * scale))
        # an entrance's own route: from its mouth to its socket, level on its floor
        routes = [[mouth, sockets[0]["at"]]]
    nest = None
    if spec["category"] == "Headquarters" and len(spec["sockets"]) == 1:
        # a room with one way in: the guide's route runs on to the bed (where a gopher sleeps: `nest`); the squirrel's
        # stops where its body and a turn round are clear of the furnishings (stepped back STEP at a time)
        nest = routes[0][-1]
        routes = [trim(tris, routes[0])]
    clearance = {"body": [], "turn": [], "width": None, "ceiling": None}
    widths, ceilings = [], []
    for i, r in enumerate(routes):
        blocked = body_clear(tris, r)
        clearance["body"].append({"route": i, "clear": not blocked, "blockedSegments": blocked})
        w, c = room(bvh, r)
        widths.append(w)
        ceilings.append(c)
    if spec["category"] == "Headquarters" and len(spec["sockets"]) == 1:
        end = routes[0][-1]
        clearance["turn"].append({"at": end, "clear": turn_clear(tris, end)})
    clearance["width"] = min(widths) if widths else None
    clearance["ceiling"] = min(ceilings) if ceilings else None
    fbx = os.path.join(out, f"{module}.fbx")
    nbytes = export(fbx, objs)
    return {
        "source": spec["name"],
        "category": "Ramp" if drop is not None else spec["category"],
        "drop": drop,
        "fbx": f"{module}.fbx",
        "fbxBytes": nbytes,
        "tris": int(sum(m["tris"] for m in meshes)),
        "bounds": [[r4(x) for x in lo], [r4(x) for x in hi]],
        "sockets": sockets,
        "mouth": mouth,
        "nest": nest,
        "routes": routes,
        "clearance": clearance,
        "meshes": meshes,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "art", "burrows"))
    ap.add_argument("--only", default="")
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    a = ap.parse_args(argv)
    out = os.path.abspath(a.out)
    os.makedirs(out, exist_ok=True)
    with open(SPECS) as fh:
        specs = {s["name"]: s for s in json.load(fh)}
    with open(DATA) as fh:
        data = json.load(fh)
    scale = float(data["scale"])
    todo = [(k, PIECES[k], None) for k in PIECES]
    for k, drop in sorted(data["ramps"].items()):
        todo.append((k, PIECES["Straight"], float(drop)))
    only = set(x for x in a.only.split(",") if x)
    old = {}
    mpath = os.path.join(out, "manifest.json")
    if only and os.path.exists(mpath):
        with open(mpath) as fh:
            old = json.load(fh).get("modules", {})
    modules = dict(old)
    for module, name, drop in todo:
        if only and module not in only:
            continue
        m = build(module, specs[name], out, scale, drop)
        modules[module] = m
        body = all(b["clear"] for b in m["clearance"]["body"]) and all(t["clear"] for t in m["clearance"]["turn"])
        print(f"{module}: {len(m['meshes'])} meshes, {m['tris']} tris, {m['fbxBytes']} B; body "
              f"{'clear' if body else 'BLOCKED ' + json.dumps(m['clearance']['body'])}; width "
              f"{m['clearance']['width']} ceiling {m['clearance']['ceiling']}", flush=True)
    manifest = {
        "format": "spicy-burrow-art/1",
        "units": "studs; the module frame: X across, Y up from the walking floor, Z along (socket 0 of a tunnel on -Z)",
        "studsPerMetre": scale,
        "modules": modules,
        "sources": {k: {"file": os.path.relpath(os.path.join(PACK, specs[n]["file"]), ROOT),
                        "sha256": sha(os.path.join(PACK, specs[n]["file"]))} for k, n in PIECES.items()},
    }
    with open(mpath, "w") as fh:
        json.dump(manifest, fh, indent=1)


if __name__ == "__main__":
    main()
