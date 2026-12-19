"""D56 probe (screenshot forensics): render the built hero through a fitted screenshot camera (fit.py), on an opaque
lawn-coloured plane at a chosen height in the model's frame (0: the soles on it, as the game means it).

  taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I tools/ground/forensics/render_fit.py \
      --blend build/heroes/rodent/rodent.blend --take build/motion/rodent_lawn.json --jobs jobs.json [--samples 24]

jobs.json: [{"pose": "Idle@1" | "rest" | "lawn#1056", "yaw", "elev" (degrees), "dist", "dx", "dy" (screen px),
"sink" (studs), "roi": [x0, y0, x1, y1] (screenshot px), "scale": n, "out": "x.png"}, ...]. The picture is the
screenshot's ROI at `scale` times, through the game's 70-degree camera looking at root + 1.377 (fit.py).
"""
import argparse
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "blender", "heroes"))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import fit  # noqa: E402
import motion_pose as mp  # noqa: E402
import render_hero  # noqa: E402
import render_motion as rm  # noqa: E402


def lawn_material():
    m = bpy.data.materials.new("Lawn")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.95
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 18.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.10, 0.17, 0.035, 1)
    ramp.color_ramp.elements[1].color = (0.24, 0.33, 0.09, 1)
    nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", required=True)
    ap.add_argument("--take", default="")
    ap.add_argument("--jobs", required=True)
    ap.add_argument("--samples", type=int, default=24)
    opts = ap.parse_args(argv)
    jobs = json.load(open(opts.jobs))
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(opts.blend))
    scene = bpy.context.scene
    meta = json.loads(scene.get("hero_meta", "{}"))
    render_hero.tint_materials(meta.get("tints", {}), meta.get("glow", False))
    arm = bpy.data.objects["Rig"]
    if arm.animation_data:
        arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.matrix_basis.identity()
    actions = rm.Actions(arm, scene.render.fps)
    clips = mp.load_clips(os.path.join(os.path.dirname(os.path.abspath(opts.blend)), "clips"))
    take = mp.load_take(opts.take) if opts.take else None
    rm.daylight(scene)
    rm.setup_render(scene, opts.samples, 2)
    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))
    ground = bpy.context.active_object
    ground.data.materials.append(lawn_material())
    cam = rm.new_camera(scene, "ShotCamera")
    for job in jobs:
        name = job["pose"]
        if name == "rest":
            for pb in arm.pose.bones:
                pb.matrix_basis.identity()
        elif "@" in name:
            clip, f = name.split("@")
            rm.set_pose(arm, actions.key(clip, int(f)))
        else:
            i = int(name.split("#")[1])
            rm.set_pose(arm, mp.frame_pose(clips, take["frames"][i], sampler=actions.sample))
        ground.location = (0, 0, job["sink"])
        eye, fwd, right, up = fit.camera(math.radians(job["yaw"]), math.radians(job["elev"]), job["dist"], fit.LIFT)
        focus = np.array([0.0, fit.HIP + fit.LIFT, 0.0])
        rm.aim(cam, rm.to_bl(eye), rm.to_bl(focus))
        x0, y0, x1, y1 = job["roi"]
        s = job["scale"]
        res = ((x1 - x0) * s, (y1 - y0) * s)
        cd = cam.data
        cd.type = "PERSP"
        cd.sensor_fit = "HORIZONTAL"
        cd.sensor_width = 36.0
        cd.lens = 36.0 * fit.F * s / res[0]
        # the ROI's middle against the view's (where the camera looks), less the fit's own shift of the middle
        u = (x0 + x1) / 2 - (fit.CX + job.get("dx", 0.0))
        v = (y0 + y1) / 2 - (fit.CY + job.get("dy", 0.0))
        cd.shift_x = u * s / res[0]
        cd.shift_y = -v * s / res[0]
        scene.camera = cam
        scene.render.resolution_x, scene.render.resolution_y = res
        scene.render.filepath = os.path.abspath(job["out"])
        bpy.ops.render.render(write_still=True)
        print(f"[render_fit] {job['out']}", flush=True)
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    sys.exit(main(argv))
