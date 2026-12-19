"""D56 probe (screenshot forensics): the built hero's drawn mesh in candidate poses, as points in the model's own frame
(Roblox axes, studs, the feet point at the origin, facing -Z), for tools/ground/forensics/fit.py.

  taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I tools/ground/forensics/pose_dump.py \
      --blend build/heroes/rodent/rodent.blend --take build/motion/rodent_lawn.json --out build/forensics/poses.npz

Poses: rest (bind); each clip's key frames (the clip report's list); the lawn take's strip frames (the Idle clip with
the D55 idle layers the game multiplies on, tools/review/motion). Every region's vertices (FurCards included) go in,
each with its region's index (Body 0, Pattern 1, Eyes 2, FurCards 3, Blood 4).
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
HEROES = os.path.join(HERE, "..", "..", "blender", "heroes")
sys.path.insert(0, HEROES)

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import motion_pose as mp  # noqa: E402
import render_motion as rm  # noqa: E402

REGIONS = ("Body", "Pattern", "Eyes", "FurCards", "Blood")


def points():
    dg = bpy.context.evaluated_depsgraph_get()
    pts, reg = [], []
    for k, name in enumerate(REGIONS):
        o = bpy.data.objects.get(name)
        if o is None:
            continue
        e = o.evaluated_get(dg)
        me = e.to_mesh()
        co = np.empty(len(me.vertices) * 3, dtype=np.float64)
        me.vertices.foreach_get("co", co)
        e.to_mesh_clear()
        co = co.reshape(-1, 3)
        mw = np.array(o.matrix_world)
        co = co @ mw[:3, :3].T + mw[:3, 3]
        # Blender (x, y, z) -> Roblox (-x, z, y)
        pts.append(np.stack([-co[:, 0], co[:, 2], co[:, 1]], axis=1))
        reg.append(np.full(len(co), k, dtype=np.int8))
    return np.concatenate(pts).astype(np.float32), np.concatenate(reg)


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--take", default="")
    ap.add_argument("--out", required=True)
    opts = ap.parse_args(argv)
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(opts.blend))
    scene = bpy.context.scene
    meta = json.loads(scene.get("hero_meta", "{}"))
    arm = bpy.data.objects["Rig"]
    if arm.animation_data:
        arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.matrix_basis.identity()
    bpy.context.view_layer.update()
    actions = rm.Actions(arm, scene.render.fps)
    clips = mp.load_clips(os.path.join(os.path.dirname(os.path.abspath(opts.blend)), "clips"))
    out = {}
    names = []

    def grab(name, pose):
        if pose is None:
            for pb in arm.pose.bones:
                pb.matrix_basis.identity()
        else:
            rm.set_pose(arm, pose)
        bpy.context.view_layer.update()
        p, r = points()
        out[f"p:{name}"] = p
        names.append(name)
        if "regions" not in out:
            out["regions"] = r

    grab("rest", None)
    report = meta.get("clips", {})
    for clip in sorted(report):
        for f in report[clip]["key_frames"]:
            grab(f"{clip}@{f}", actions.key(clip, f))
    if opts.take:
        take = mp.load_take(opts.take)
        st = take["strip"]
        for k in range(st["count"]):
            i = st["start"] + k * st["step"]
            fr = take["frames"][i]
            grab(f"{take['take']}#{i}", mp.frame_pose(clips, fr, sampler=actions.sample))
    out["names"] = np.array(names)
    os.makedirs(os.path.dirname(os.path.abspath(opts.out)), exist_ok=True)
    np.savez_compressed(opts.out, **out)
    print(f"[pose_dump] {len(names)} poses -> {opts.out}", flush=True)
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    sys.exit(main(argv))
