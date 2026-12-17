"""The owner's Sea Shack gopher -> a skinned FBX for Roblox and its four clips as bone keyframes for the client.

  taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I tools/blender/gophers/export_rig.py \
      [--out build/art/gopher] [--luau src/shared/Wildlife/GopherClips.luau]

Input: docs/reference/sea_shack/gopher/SeaShack_Gopher_Rig.glb (BRIEF_ADDENDUM D53: a cartoon gopher, 64 bones, the
actions Idle, Run, Dig and Chatter). The stray Icosphere in the file (a 2 m ball, no material, not skinned) is left out.

The rig. Roblox takes a skinned MeshPart with Bones from an FBX Model upload; it does not take the GLB's actions
through any tool here (Animations would need a KeyframeSequence upload per clip), so the client turns the bones itself
(Client/World/GopherView) from keyframes sampled out of the owner's actions. To make those keyframes plain numbers the
mesh is re-bound to an EXPORTED armature on the convention the heroes measured (tools/blender/heroes/rig.py,
tools/cloud/tasks/heroes_rig_probe.luau): every bone points straight up (+Z) with roll 0, rest matrix R_EXPORT, so each
Roblox Bone arrives with an identity rest rotation (its CFrame a pure offset from its parent). Only the deforming
bones and Root are kept (the IK targets and poles only steer the owner's rig; their effect is in the sampled poses).

The clips. For each action and each sample the owner's rig is evaluated and every kept bone's pose is carried over to
the exported bone rigidly attached to it: H_b = M_b A_b^-1 T(h_b) (M_b the posed world matrix, A_b the rest one, h_b
the head), turned into Roblox axes (M below) and scale, and written as the bone's local delta at its head:
Transform_b = T(-(h_b - h_parent)) W_parent^-1 W_b. That is exactly Bone.Transform in the engine. A bone that does
not move in a clip (within EPS) is left out of it (the client leaves it at rest).

Scale: SCALE studs a metre (the gopher stands 1.12 m: about 2.2 studs, a little taller than a squirrel's back when it
stands up, as a gopher is). Frames: Roblox -Z forward (the gopher faces Blender -Y), +Y up, feet at y = 0: the FBX
origin, which is the uploaded Model's pivot.

Outputs: <out>/Gopher.fbx, <out>/report.json (bones, tris, clips) and the Luau module (--luau) the client reads.
"""
import argparse
import json
import math
import os
import sys

import bpy  # noqa: I001 (bpy first: it provides mathutils)
import numpy as np
from mathutils import Matrix

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
SRC = os.path.join(ROOT, "docs", "reference", "sea_shack", "gopher", "SeaShack_Gopher_Rig.glb")
SCALE = 2.0
STUB = 0.06
EPS = 2e-4
R_EXPORT = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], dtype=np.float64)
M = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], dtype=np.float64)  # Blender -> Roblox axes
FPS = {"Idle": 12, "Run": 24, "Dig": 24, "Chatter": 24}
LOOP = {"Idle": True, "Run": True, "Dig": True, "Chatter": True}
FBX_KW = dict(
    use_selection=True,
    object_types={"ARMATURE", "MESH"},
    axis_forward="Z",
    axis_up="Y",
    apply_unit_scale=True,
    apply_scale_options="FBX_SCALE_ALL",
    add_leaf_bones=False,
    use_armature_deform_only=False,
    bake_anim=False,
    path_mode="COPY",
    embed_textures=True,
    mesh_smooth_type="FACE",
    use_mesh_modifiers=False,
)


def r5(v):
    return round(float(v), 5) + 0.0


def np4(m):
    return np.array([[m[i][j] for j in range(4)] for i in range(4)], dtype=np.float64)


def evaluate(arm, action, frame):
    """World matrices of every pose bone of the owner's rig with `action` at `frame` (fractional)."""
    ad = arm.animation_data or arm.animation_data_create()
    ad.action = action
    if hasattr(ad, "action_slot") and len(action.slots) > 0 and ad.action_slot is None:
        ad.action_slot = action.slots[0]
    f = int(math.floor(frame))
    bpy.context.scene.frame_set(f, subframe=frame - f)
    bpy.context.view_layer.update()
    mw = np4(arm.matrix_world)
    return {pb.name: mw @ np4(pb.matrix) for pb in arm.pose.bones}


def quat(R):
    """Rotation matrix -> (x, y, z, w)."""
    t = np.trace(R)
    if t > 0:
        s = math.sqrt(t + 1.0) * 2
        w, x, y, z = 0.25 * s, (R[2, 1] - R[1, 2]) / s, (R[0, 2] - R[2, 0]) / s, (R[1, 0] - R[0, 1]) / s
    elif R[0, 0] > R[1, 1] and R[0, 0] > R[2, 2]:
        s = math.sqrt(1.0 + R[0, 0] - R[1, 1] - R[2, 2]) * 2
        w, x, y, z = (R[2, 1] - R[1, 2]) / s, 0.25 * s, (R[0, 1] + R[1, 0]) / s, (R[0, 2] + R[2, 0]) / s
    elif R[1, 1] > R[2, 2]:
        s = math.sqrt(1.0 + R[1, 1] - R[0, 0] - R[2, 2]) * 2
        w, x, y, z = (R[0, 2] - R[2, 0]) / s, (R[0, 1] + R[1, 0]) / s, 0.25 * s, (R[1, 2] + R[2, 1]) / s
    else:
        s = math.sqrt(1.0 + R[2, 2] - R[0, 0] - R[1, 1]) * 2
        w, x, y, z = (R[1, 0] - R[0, 1]) / s, (R[0, 2] + R[2, 0]) / s, (R[1, 2] + R[2, 1]) / s, 0.25 * s
    q = np.array([x, y, z, w])
    q /= np.linalg.norm(q)
    if q[3] < 0:
        q = -q
    return q


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "art", "gopher"))
    ap.add_argument("--luau", default=os.path.join(ROOT, "src", "shared", "Wildlife", "GopherClips.luau"))
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    a = ap.parse_args(argv)
    os.makedirs(a.out, exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "NONE"
    bpy.ops.import_scene.gltf(filepath=SRC)
    for o in list(bpy.context.scene.objects):
        if o.type == "MESH" and o.name.startswith("Icosphere"):
            bpy.data.objects.remove(o, do_unlink=True)
    arm = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    body = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    # the bones that move vertices: a group with some weight (the importer marks every bone deforming and gives each
    # a group, the IK targets' and poles' empty)
    weighted = set()
    for v in body.data.vertices:
        for g in v.groups:
            if g.weight > 1e-4:
                weighted.add(body.vertex_groups[g.group].name)
    keep = [b.name for b in arm.data.bones if b.name == "Root" or (b.use_deform and b.name in weighted)]
    parent = {}
    for name in keep:
        p = arm.data.bones[name].parent
        while p is not None and p.name not in keep:
            p = p.parent
        parent[name] = p.name if p else None
    mw = np4(arm.matrix_world)
    rest = {b.name: mw @ np4(b.matrix_local) for b in arm.data.bones}
    heads = {n: rest[n][:3, 3].copy() for n in keep}

    # the clips, sampled on the owner's rig (before anything is changed)
    actions = {act.name: act for act in bpy.data.actions}
    clips = {}
    for cname, act in sorted(actions.items()):
        start, end = act.frame_range[0], act.frame_range[1]
        secs = (end - start) / bpy.context.scene.render.fps
        n = max(2, int(round(secs * FPS.get(cname, 24))))
        frames = []
        for k in range(n):
            W = evaluate(arm, act, start + (end - start) * k / n)
            world = {}
            for b in keep:
                H = W[b] @ np.linalg.inv(rest[b])
                Hb = H.copy()
                Hb[:3, 3] = H[:3, :3] @ heads[b] + H[:3, 3]
                R = M @ H[:3, :3] @ M.T
                t = (M @ Hb[:3, 3]) * SCALE
                world[b] = (R, t)
            pose = {}
            for b in keep:
                R, t = world[b]
                pname = parent[b]
                if pname is None:
                    Rp, tp = np.eye(3), np.zeros(3)
                    hp = np.zeros(3)
                else:
                    Rp, tp = world[pname]
                    hp = (M @ heads[pname]) * SCALE
                hb = (M @ heads[b]) * SCALE
                # W_p^-1 W_b, then the rest offset taken off
                Rl = Rp.T @ R
                tl = Rp.T @ (t - tp) - (hb - hp)
                pose[b] = (Rl, tl)
            frames.append(pose)
        bones = {}
        for b in keep:
            moved = any(np.abs(f[b][0] - np.eye(3)).max() > EPS or np.abs(f[b][1]).max() > EPS for f in frames)
            if not moved:
                continue
            seq = []
            for f in frames:
                Rl, tl = f[b]
                q = quat(Rl)
                seq.extend([r5(tl[0]), r5(tl[1]), r5(tl[2]), r5(q[0]), r5(q[1]), r5(q[2]), r5(q[3])])
            bones[b] = seq
        clips[cname] = {"length": r5(secs), "frames": n, "loop": LOOP.get(cname, True), "bones": bones}
        print(f"clip {cname}: {secs:.3f} s, {n} samples, {len(bones)} bones move", flush=True)

    # back to rest, then the exported armature: same names and heads, every bone straight up, roll 0
    ad = arm.animation_data
    if ad:
        ad.action = None
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    # the mesh in world space at rest, unparented, at scale
    bmw = body.matrix_world.copy()
    for m in list(body.modifiers):
        body.modifiers.remove(m)
    body.parent = None
    body.data.transform(bmw)
    body.matrix_world = Matrix.Identity(4)
    body.data.transform(Matrix.Scale(SCALE, 4))
    for g in list(body.vertex_groups):
        if g.name not in keep:
            body.vertex_groups.remove(g)
    bpy.data.objects.remove(arm, do_unlink=True)

    data = bpy.data.armatures.new("GopherRig")
    rig = bpy.data.objects.new("Gopher", data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name in keep:
        eb = data.edit_bones.new(name)
        h = heads[name] * SCALE
        eb.head = tuple(h)
        eb.tail = (h[0], h[1], h[2] + STUB)
        eb.roll = 0.0
        eb.use_deform = name != "Root"
        eb.use_connect = False
    for name in keep:
        if parent[name]:
            data.edit_bones[name].parent = data.edit_bones[parent[name]]
    bpy.ops.object.mode_set(mode="OBJECT")
    worst = max(float(np.abs(np.array(b.matrix_local.to_3x3()) - R_EXPORT).max()) for b in data.bones)
    assert worst < 1e-5, f"bone rest frames are not axis-aligned in Roblox space (err {worst})"
    body.name = "GopherBody"
    body.parent = rig
    mod = body.modifiers.new("Armature", "ARMATURE")
    mod.object = rig

    me = body.data
    me.calc_loop_triangles()
    tris = len(me.loop_triangles)
    co = np.array([v.co[:] for v in me.vertices])
    lo, hi = co.min(axis=0), co.max(axis=0)
    # at most 4 influences a vertex, normalised (the engine's limit)
    capped = 0
    for v in me.vertices:
        gs = sorted(((g.weight, g.group) for g in v.groups if g.weight > 0), reverse=True)
        if len(gs) > 4:
            capped += 1
            for w, gi in gs[4:]:
                body.vertex_groups[gi].remove([v.index])
            gs = gs[:4]
        tot = sum(w for w, _ in gs)
        if tot > 0:
            for w, gi in gs:
                body.vertex_groups[gi].add([v.index], w / tot, "REPLACE")

    # the palette image beside the FBX so the exporter can embed it
    tex = os.path.join(a.out, "textures")
    os.makedirs(tex, exist_ok=True)
    for img in bpy.data.images:
        if img.packed_file is not None:
            path = os.path.join(tex, "gopher_palette.png")
            with open(path, "wb") as fh:
                fh.write(img.packed_file.data)
            img.unpack(method="REMOVE")
            img.filepath = path
            img.reload()
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = rig
    fbx = os.path.join(a.out, "Gopher.fbx")
    bpy.ops.export_scene.fbx(filepath=fbx, **FBX_KW)

    report = {
        "format": "spicy-gopher-rig/1",
        "source": os.path.relpath(SRC, ROOT),
        "scale": SCALE,
        "tris": tris,
        "verts": len(me.vertices),
        "cappedInfluences": capped,
        "size": [r5(abs(x)) for x in (M @ (hi - lo))],
        "bones": [{"name": n, "parent": parent[n], "head": [r5(x) for x in M @ heads[n] * SCALE]} for n in keep],
        "clips": {k: {"length": v["length"], "frames": v["frames"], "bones": len(v["bones"])} for k, v in clips.items()},
        "fbxBytes": os.path.getsize(fbx),
    }
    with open(os.path.join(a.out, "report.json"), "w") as fh:
        json.dump(report, fh, indent=1)
    with open(os.path.join(a.out, "clips.json"), "w") as fh:
        json.dump(clips, fh)
    write_luau(a.luau, clips, report)
    print(f"gopher: {tris} tris, {len(keep)} bones kept, height {r5((hi - lo)[2])} studs -> {fbx}")


def write_luau(path, clips, report):
    lines = [
        "--!strict",
        "-- ReplicatedStorage.Shared.Wildlife.GopherClips",
        "-- WRITTEN BY tools/blender/gophers/export_rig.py from the owner's gopher (docs/reference/sea_shack/gopher,",
        "-- BRIEF_ADDENDUM D53): his four actions sampled into bone keyframes for Client/World/GopherView, which turns the",
        "-- uploaded rig's Bones itself (no Animation assets). Each clip: length (s), frames (evenly spaced over the",
        "-- length, looping), and per moving bone a flat list of frames x {x, y, z, qx, qy, qz, qw}: the Bone.Transform",
        "-- (studs, Roblox axes; the bone's rest rotation is the identity) at each sample. Bones not listed stay at rest.",
        f"-- Rig: {len(report['bones'])} bones, {report['tris']} triangles, scale {report['scale']} studs a metre.",
        "-- Interface: CLIPS: { [name]: Clip }; BONES: { string } (every bone the rig has). Data only; no side effects.",
        "",
        "export type Clip = { length: number, frames: number, loop: boolean, bones: { [string]: { number } } }",
        "",
        "local GopherClips = {}",
        "",
        "GopherClips.BONES = {",
    ]
    for b in report["bones"]:
        lines.append(f'\t"{b["name"]}",')
    lines.append("}")
    lines.append("")
    lines.append("-- stylua: ignore start")
    lines.append("GopherClips.CLIPS = {")
    for cname in sorted(clips):
        c = clips[cname]
        lines.append(f"\t{cname} = {{")
        lines.append(f"\t\tlength = {c['length']},")
        lines.append(f"\t\tframes = {c['frames']},")
        lines.append(f"\t\tloop = {'true' if c['loop'] else 'false'},")
        lines.append("\t\tbones = {")
        for b in sorted(c["bones"]):
            nums = ", ".join(fmt(x) for x in c["bones"][b])
            lines.append(f'\t\t\t["{b}"] = {{ {nums} }},')
        lines.append("\t\t},")
        lines.append("\t},")
    lines.append("} :: { [string]: Clip }")
    lines.append("-- stylua: ignore end")
    lines.append("")
    lines.append("return GopherClips")
    lines.append("")
    with open(path, "w") as fh:
        fh.write("\n".join(lines))


def fmt(x):
    s = f"{x:.4f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


if __name__ == "__main__":
    main()
