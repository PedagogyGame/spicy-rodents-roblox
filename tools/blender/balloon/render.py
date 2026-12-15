"""Review renders of the D48 art (Cycles CPU, as tools/blender/heroes/render_hero.py): turntables and stills.

  flock /tmp/spicy-heavy.lock taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I \
      tools/blender/balloon/render.py [--only balloon,wild_a,wild_b,bird,lineup] [--frames 8] [--samples 32]
  python3 -I tools/blender/balloon/sheet.py          (the contact sheet, Pillow)

Reads build/art/balloon/<asset>/<asset>.blend (build.py) and writes small PNGs to docs/renders/balloon/:
  <asset>_tt_NN.png       the turntable (the camera orbits 360 degrees, a little above)
  balloon_basket.png      the basket close, with five R15-sized stand-ins (5 studs) on the sockets (pilot + 4 riders;
                          a nose shows which way each socket faces)
  balloon_lookup.png      from a rider's head looking up through the mouth (the envelope's inside shell)
  balloon_burn.png        the burner and flame from the side, close
  bird_flap.png           the bird with its wings turned 35 degrees up about their hinges (the flap the code does)
  lineup.png              both trees, the balloon landed beside them and a 5-stud person, to scale
The sky is Blender's physical sky with a sun, the ground a grass plane (the trees' build_trees.setup_render).
"""
import argparse
import json
import math
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Euler, Matrix, Vector  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
BUILD = os.path.join(ROOT, "build", "art", "balloon")
OUT = os.path.join(ROOT, "docs", "renders", "balloon")


def rb(p):
    """Roblox (X, Y, Z) -> Blender (-X, Z, Y)."""
    return Vector((-p[0], p[2], p[1]))


def setup(scene, samples, res, ground=True):
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.04
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.cycles.diffuse_bounces = 2
    scene.cycles.glossy_bounces = 2
    scene.cycles.transparent_max_bounces = 32
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 2
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.compression = 95
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    world = bpy.data.worlds.new("Sky")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    bg = nt.nodes.get("Background")
    sky = nt.nodes.new("ShaderNodeTexSky")
    for t in ("MULTIPLE_SCATTERING", "NISHITA"):
        try:
            sky.sky_type = t
            break
        except TypeError:
            continue
    sun_el, sun_az = math.radians(40), math.radians(215)
    for attr, val in (("sun_elevation", sun_el), ("sun_rotation", sun_az), ("altitude", 50.0), ("air_density", 1.0),
                      ("dust_density", 1.5), ("sun_disc", False)):
        if hasattr(sky, attr):
            try:
                setattr(sky, attr, val)
            except Exception:
                pass
    nt.links.new(sky.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.45
    sd = bpy.data.lights.new("Sun", "SUN")
    sd.energy = 4.0
    sd.angle = math.radians(2.5)
    sd.color = (1.0, 0.94, 0.84)
    so = bpy.data.objects.new("Sun", sd)
    scene.collection.objects.link(so)
    d = Vector((math.cos(sun_el) * math.sin(sun_az), -math.cos(sun_el) * math.cos(sun_az), math.sin(sun_el)))
    so.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    if ground:
        bpy.ops.mesh.primitive_plane_add(size=6000, location=(0, 0, 0))
        g = bpy.context.active_object
        g.name = "Ground"
        gm = bpy.data.materials.new("Grass")
        gm.use_nodes = True
        gnt = gm.node_tree
        gb = gnt.nodes.get("Principled BSDF")
        noise = gnt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 0.08
        ramp = gnt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].color = (0.14, 0.23, 0.07, 1)
        ramp.color_ramp.elements[1].color = (0.27, 0.36, 0.12, 1)
        gnt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        gnt.links.new(ramp.outputs["Color"], gb.inputs["Base Color"])
        gb.inputs["Roughness"].default_value = 0.95
        g.data.materials.append(gm)
        return g
    return None


def camera(scene, lens=50):
    cd = bpy.data.cameras.new("Cam")
    cd.lens = lens
    cd.clip_end = 5000
    cd.clip_start = 0.05
    cam = bpy.data.objects.new("Cam", cd)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


def place(cam, target, dist, az, el):
    a, e = math.radians(az), math.radians(el)
    t = Vector(target)
    cam.location = t + Vector((math.cos(e) * math.cos(a), math.cos(e) * math.sin(a), math.sin(e))) * dist
    cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()


def look(cam, frm, to):
    cam.location = Vector(frm)
    cam.rotation_euler = (Vector(to) - cam.location).to_track_quat("-Z", "Y").to_euler()


def shoot(scene, path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print(f"wrote {os.path.relpath(path, ROOT)}", flush=True)
    return path


def open_asset(asset):
    bpy.ops.wm.open_mainfile(filepath=os.path.join(BUILD, asset, f"{asset}.blend"))
    with open(os.path.join(BUILD, asset, "manifest.json")) as fh:
        return json.load(fh)


def bbox(objs):
    pts = np.array([o.matrix_world @ Vector(c) for o in objs for c in o.bound_box])
    return pts.min(0), pts.max(0)


def mannequin(name, pos, yaw, colour=(0.35, 0.45, 0.62)):
    """An R15-sized stand-in (5 studs): legs, torso, arms, head, and a nose toward its LookVector, at a socket
    (CFrame.new(pos) * CFrame.Angles(0, rad(yaw), 0); the LookVector is (-sin yaw, 0, -cos yaw))."""
    mat = bpy.data.materials.new(f"Mannequin_{name}")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*colour, 1)
    parts = [((-0.5, 1.0, 0), (0.45, 1.0, 0.5)), ((0.5, 1.0, 0), (0.45, 1.0, 0.5)), ((0, 2.8, 0), (1.0, 0.8, 0.5)),
             ((-1.45, 2.8, 0), (0.45, 0.8, 0.45)), ((1.45, 2.8, 0), (0.45, 0.8, 0.45)), ((0, 4.25, 0), (0.6, 0.6, 0.6)),
             ((0, 4.25, -0.65), (0.12, 0.12, 0.15))]
    yawr = math.radians(yaw)
    objs = []
    for k, (c, h) in enumerate(parts):
        bpy.ops.mesh.primitive_cube_add(size=2)
        o = bpy.context.active_object
        o.name = f"{name}_{k}"
        # Roblox local -> world: rotate about Y by yaw (CFrame.Angles(0, yaw, 0)), then translate
        x, y, z = c
        wx = x * math.cos(yawr) + z * math.sin(yawr)
        wz = -x * math.sin(yawr) + z * math.cos(yawr)
        o.location = rb((pos[0] + wx, pos[1] + y, pos[2] + wz))
        o.scale = (h[0], h[2], h[1])
        o.rotation_euler = Euler((0, 0, -yawr))
        o.data.materials.append(mat)
        objs.append(o)
    return objs


def turntable(scene, cam, asset, target, dist, frames, el=14, az0=-90):
    out = []
    for i in range(frames):
        place(cam, target, dist, az0 + 360.0 * i / frames, el)
        out.append(shoot(scene, os.path.join(OUT, f"{asset}_tt_{i:02d}.png")))
    return out


def render_balloon(a):
    man = open_asset("balloon")
    scene = bpy.context.scene
    setup(scene, a.samples, (a.res, a.res))
    cam = camera(scene)
    objs = [o for o in scene.objects if o.type == "MESH" and o.name != "Ground"]
    lo, hi = bbox(objs)
    ctr = (lo + hi) / 2
    # the balloon stands on its skids
    for o in objs:
        o.location.z -= man["groundY"]
    ctr[2] -= man["groundY"]
    turntable(scene, cam, "balloon", ctr, 56, a.frames, el=12)
    # the basket with stand-ins on the sockets
    s = man["sockets"]
    people = mannequin("pilot", s["pilot"]["pos"], s["pilot"]["yaw"], (0.65, 0.35, 0.3))
    for k, r in enumerate(s["riders"]):
        people += mannequin(f"rider{k}", r["pos"], r["yaw"])
    for o in people:
        o.location.z -= man["groundY"]
    g = -man["groundY"]
    place(cam, Vector((0, 0, 3.2 + g)), 17, -60, 32)
    shoot(scene, os.path.join(OUT, "balloon_basket.png"))
    place(cam, Vector((0, 0, 3.0 + g)), 15, 90, 55)
    shoot(scene, os.path.join(OUT, "balloon_basket_front.png"))
    for o in people:
        o.hide_render = True
    cam.data.lens = 18
    look(cam, rb((1.6, 4.6 + g, 0.25)), rb((0.3, 30 + g, -0.5)))
    shoot(scene, os.path.join(OUT, "balloon_lookup.png"))
    cam.data.lens = 50
    place(cam, Vector((0, 0, 9.0 + g)), 14, -20, 8)
    shoot(scene, os.path.join(OUT, "balloon_burn.png"))


def render_tree(a, asset):
    man = open_asset(asset)
    scene = bpy.context.scene
    setup(scene, a.samples, (a.res, int(a.res * 1.2)))
    cam = camera(scene)
    h = man["height"]
    r = man["canopyRadius"]
    dist = max(h * 1.2, r * 2.2) * 1.55
    turntable(scene, cam, asset, Vector((0, 0, h * 0.5)), dist, a.frames, el=8)
    cam.data.lens = 35
    place(cam, Vector((0, 0, 8)), 34, -40, 6)
    shoot(scene, os.path.join(OUT, f"{asset}_foot.png"))


def render_bird(a):
    open_asset("bird")
    scene = bpy.context.scene
    objs = [o for o in scene.objects if o.type == "MESH"]
    setup(scene, a.samples, (int(a.res * 0.8), int(a.res * 0.8)))
    cam = camera(scene)
    for o in objs:
        o.location.z += 3.0  # in flight, over the grass
    turntable(scene, cam, "bird", Vector((0, 0, 3.05)), 4.6, a.frames, el=24)
    with open(os.path.join(BUILD, "bird", "manifest.json")) as fh:
        man = json.load(fh)
    hinges = {p["name"]: p["hinge"] for p in man["pieces"] if "hinge" in p}
    for name, sgn in (("wing_l", 1), ("wing_r", -1)):
        o = bpy.data.objects[name]
        hp = rb(hinges[name]) + Vector((0, 0, 3.0))
        # turn about the forward axis (Roblox Z = Blender Y) through the hinge: wing tips up
        R = Matrix.Translation(hp) @ Matrix.Rotation(math.radians(35) * sgn * -1, 4, "Y") @ Matrix.Translation(-hp)
        o.matrix_world = R @ o.matrix_world
    place(cam, Vector((0, 0, 3.2)), 4.6, -70, 12)
    shoot(scene, os.path.join(OUT, "bird_flap.png"))


def render_lineup(a):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    setup(scene, a.samples, (int(a.res * 1.8), a.res))
    cam = camera(scene)
    offsets = {"wild_a": (-75, 0, 0), "wild_b": (75, 0, 0), "balloon": (0, 0, 25)}
    for asset, off in offsets.items():
        path = os.path.join(BUILD, asset, f"{asset}.blend")
        with bpy.data.libraries.load(path) as (src, dst):
            dst.objects = [n for n in src.objects]
        with open(os.path.join(BUILD, asset, "manifest.json")) as fh:
            man = json.load(fh)
        lift = -man.get("groundY", 0.0)
        for o in dst.objects:
            if o is None or o.type != "MESH":
                continue
            scene.collection.objects.link(o)
            o.location = rb(off) + Vector((0, 0, lift))
    mannequin("person", (10, 0, 25), 180)
    place(cam, Vector((0, 0, 55)), 330, -90, 6)
    shoot(scene, os.path.join(OUT, "lineup.png"))


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="balloon,wild_a,wild_b,bird,lineup")
    ap.add_argument("--frames", type=int, default=8)
    ap.add_argument("--samples", type=int, default=32)
    ap.add_argument("--res", type=int, default=360)
    a = ap.parse_args(argv)
    os.makedirs(OUT, exist_ok=True)
    for what in [x for x in a.only.split(",") if x]:
        t0 = time.time()
        if what == "balloon":
            render_balloon(a)
        elif what in ("wild_a", "wild_b"):
            render_tree(a, what)
        elif what == "bird":
            render_bird(a)
        elif what == "lineup":
            render_lineup(a)
        print(f"{what} rendered in {time.time() - t0:.0f} s", flush=True)
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    sys.exit(main(argv))
