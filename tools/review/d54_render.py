"""tools/review/d54_render.py: render the D54 eye-level views (tools/review/views_d54.json) with render.py.

  lune run tools/review/d54_export.luau          # build/review/d54/scene_<view>.json
  /root/.cache/spicy-rodents/venv/bin/python -I tools/review/d54_render.py [--dir build/review/d54] \
      [--out docs/renders/d54/built] [--only d54_end_wall] [--samples N] [--threads 2]

Each view's scene is rendered by tools/review/render.py's own code (parts, terrain, sky, camera); this adds each terrain
column's own water surface (the scene's `waterTop`: the river's, a stream's or pond's, the sea's), which render.py's one
flat river sheet does not know. An offline sketch of shapes and places: Roblox's water, lighting and materials differ.
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import numpy as np  # noqa: E402
import render  # noqa: E402

WATER_RGB = (0.06, 0.20, 0.22)


def water_columns(name, g):
    nx, nz, st = g["nx"], g["nz"], g["step"]
    tops = np.array(g["waterTop"], dtype=np.float64).reshape(nz, nx)
    kk, ii = np.nonzero(tops > -999)
    if len(kk) == 0:
        return None
    y = tops[kk, ii]
    x0 = g["x0"] + ii * st
    z0 = g["z0"] + kk * st
    corners = [(0, 0), (st, 0), (st, st), (0, st)]
    verts = np.zeros((len(kk) * 4, 3))
    for c, (dx, dz) in enumerate(corners):
        verts[c::4, 0] = x0 + dx
        verts[c::4, 1] = -(z0 + dz)
        verts[c::4, 2] = y
    loops = np.arange(len(kk) * 4).reshape(-1, 4)[:, ::-1].ravel()
    return render.build_mesh(name, verts, loops, np.full(len(kk), 4), {}, np.ones(len(kk), dtype=bool))


_build = render.build_scene


def build_scene(scene_data, debug):
    _build(scene_data, debug)
    t = scene_data.get("terrain")
    if not t:
        return
    mat = render.material_simple("stream_water", WATER_RGB, rough=0.04, alpha=0.82)
    for key in ("fine", "coarse"):
        g = t[key]
        me = water_columns(f"water_{key}", g)
        if me:
            render.link_object(f"water_{key}", me, "terrain", mat)


render.build_scene = build_scene


def main():
    import argparse

    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="build/review/d54")
    ap.add_argument("--views", default="tools/review/views_d54.json")
    ap.add_argument("--out", default="docs/renders/d54/built")
    ap.add_argument("--only", default="")
    ap.add_argument("--samples", type=int, default=0)
    ap.add_argument("--threads", type=int, default=2)
    args = ap.parse_args(argv)
    with open(args.views) as fh:
        views = json.load(fh)["views"]
    only = [s for s in args.only.split(",") if s]
    names = [v["name"] for v in views if not only or v["name"] in only]
    if len(names) > 1:
        # (one Blender session a view: bpy does not take a second factory reset in one run)
        import subprocess

        for n in names:
            cmd = [sys.executable, "-I", os.path.abspath(__file__), "--dir", args.dir, "--views", args.views,
                   "--out", args.out, "--only", n, "--threads", str(args.threads)]
            if args.samples:
                cmd += ["--samples", str(args.samples)]
            subprocess.run(cmd, check=True)
        return 0
    for v in views:
        if only and v["name"] not in only:
            continue
        rv = [
            "--scene", os.path.join(args.dir, f"scene_{v['name']}.json"),
            "--views", args.views,
            "--out", args.out,
            "--only", v["name"],
            "--threads", str(args.threads),
        ]
        if args.samples:
            rv += ["--samples", str(args.samples)]
        render.main(rv)
    return 0


if __name__ == "__main__":
    sys.exit(main())
