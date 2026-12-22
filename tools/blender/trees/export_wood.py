"""The drawn wood of the route-true town trees as tubes, for the Lune tree-fit check (numpy only, no bpy).

  lune run tools/blender/trees/dump_shapes.luau          (build/tree_shapes/shapes.json: the D32 grown boughs)
  python3 -I tools/blender/trees/export_wood.py [--shapes build/tree_shapes/shapes.json] [--out data/art/tree_wood.json]

The uploaded tree Models (data/art/trees_v2.json, built by build_trees.py from treegen.py) are not in the repo, only
their bounds. Their wood is planned by treegen.py from the routes before any mesh is made, deterministically: the
trunk, the leader, every bough the squirrel runs on (its tube hung under the feet line), the giants' decor limbs, the
roots and the side branches off the boughs. This replays that planning exactly as build_trees.py does it (the five
D41 slim trees with treegen.SLIM, the D32 reshaped trees with their grown boughs, the planted P2 with only the boughs
it keeps) and writes each tube as a centre line with a radius per point, decimated to within 0.05 stud (roots and side branches 0.12), in world
studs (the tree's pivot added back). What it leaves out: the blend that rounds the junctions (it only fills the
crease between two tubes), clear_walks (it only presses wood under a walk's feet: this file errs toward wood over
them), the bark's few-percent unevenness, the side branches under 0.35 stud where they leave, their twigs and the leaves.
tests/lib/TreeFit.luau reads it (the D56 tree-fit check, owner 2026-12-19: "make the branches, on some trees work
better").
"""
import argparse
import json
import math
import os
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np  # noqa: E402

import fixes as fx  # noqa: E402
import shapes as sh  # noqa: E402
import treegen as tg  # noqa: E402

# build_trees.py's D41 slim trees (commit df6a37ad: VILLA OAK SOUTH, PUMP ELM, ESTATE OAK SOUTH 2, WESTSIDE STREET ELM 1
# and 3) and its planted copies with a Model of their own (data/art/trees_v2.json `planted`)
SLIM = (58, 60, 63, 74, 76)
SIDE_MIN_R = 0.35  # side branches this thick where they leave, or thicker, are kept


def planted_recs(recs, shapes, ids):
    """build_trees.planted_recs without bpy (the same records)."""
    sys.modules.setdefault("bpy", types.ModuleType("bpy"))
    with open(os.path.join(tg.REPO, "data", "tree_shapes.json")) as fh:
        authored = {p["id"]: p for p in json.load(fh).get("planted", [])}
    out = []
    for pid in ids:
        pl = authored[pid]
        dp = next(d for d in shapes["planted"] if d["label"] == pl["label"] and d["source"] == pl["source"])
        src = next(r for r in recs if r["trunk"]["id"] == pl["source"])
        keep = pl.get("keep")
        members = [m for m in src["members"] if keep is None or m["id"] in keep]
        out.append(dict(src, members=members, label=pl["label"], slim=True,
                        planted={"id": pid, "trunkRoute": dp["trunk"], "offset": dp["offset"], "routes": dp["routes"]}))
    return out


def decimate(C, R, tol=0.05):
    """Keep the points a tube needs: within tol of the dropped ones (centre and radius)."""
    n = len(C)
    if n <= 2:
        return list(range(n))
    keep = [0]
    i = 0
    while i < n - 1:
        j = i + 2
        while j < n:
            a, b = C[i], C[j]
            ab = b - a
            l2 = float(ab @ ab)
            ok = True
            for k in range(i + 1, j):
                t = 0.0 if l2 < 1e-12 else min(max(float((C[k] - a) @ ab) / l2, 0.0), 1.0)
                if np.linalg.norm(a + ab * t - C[k]) > tol or abs(R[i] + (R[j] - R[i]) * t - R[k]) > tol:
                    ok = False
                    break
            if not ok:
                break
            j += 1
        i = j - 1
        keep.append(i)
    return keep


def tube(name, kind, C, R, root, route=None, tol=0.05):
    C = np.asarray(C, float)
    R = np.asarray(R, float)
    keep = decimate(C, R, tol)
    W = C[keep] + root[None]
    out = {"name": name, "kind": kind, "c": [[round(float(v), 2) for v in p] for p in W],
           "r": [round(float(R[k]), 2) for k in keep]}
    if route is not None:
        out["route"] = int(route)
    return out


def plan(rec, data):
    tb = tg.TreeBuilder(rec, data, {"slim": rec.get("slim", False)})
    trunk = rec["trunk"]
    tb.Rt = tg.trunk_radius_fn(trunk)
    tb.plan_trunk(trunk)
    for m in rec["members"]:
        tb.plan_bough(m)
    tb.collect_foreign_tunnels()
    tb._tun = tb.tunnel_arrays()
    tb.crown = tb.crown_frame()
    tb.relieve_crossings()
    if tb.cat == "giant":
        tb.plan_decor_limbs()
    tb.plan_roots()
    tb.grow_all()
    return tb


def export(rec, tb):
    root = np.asarray(rec["root"], float)
    if rec.get("planted"):
        root = root + np.asarray(rec["planted"]["offset"], float)
    limbs = []
    for lb in tb.limbs:
        rid = None
        if lb.name.startswith("route"):
            rid = int(lb.name[5:])
        elif lb.kind == "trunk":
            rid = rec["trunk"]["id"]
        limbs.append(tube(lb.name, lb.kind, lb.C, lb.R, root, rid, 0.12 if lb.kind == "root" else 0.05))
    sides = []
    for k, br in enumerate(tb.branches):
        if br["level"] == 1 and float(br["radii"][0]) >= SIDE_MIN_R:
            sides.append(tube(f"side{k}", "side", br["pts"], br["radii"], root, None, 0.12))
    pl = rec.get("planted")
    return {
        "index": rec["index"],
        "label": rec["label"],
        "species": rec["species"],
        "category": rec["category"],
        "trunkRoute": pl["trunkRoute"] if pl else rec["trunk"]["id"],
        "planted": pl["id"] if pl else None,
        "slim": bool(rec.get("slim")),
        "pivot": [round(float(v), 3) for v in root],
        "routes": ([rec["trunk"]["id"]] + [m["id"] for m in rec["members"]]) if not pl else None,
        "limbs": limbs,
        "sides": sides,
    }


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--shapes", default=os.path.join(tg.REPO, "build", "tree_shapes", "shapes.json"))
    ap.add_argument("--out", default=os.path.join(tg.REPO, "data", "art", "tree_wood.json"))
    ap.add_argument("--ids", default="all")
    ap.add_argument("--fixes", default=os.path.join(tg.REPO, "build", "tree_fixes", "fixes.json"),
                    help="dump_fixes.luau's JSON (the D57 art is built round the fixed walks); 'none' for the harvest's")
    args = ap.parse_args(argv)
    data = tg.load_data()
    if args.fixes != "none":
        fx.merge_data(data, fx.load(args.fixes))
    shapes = sh.load(args.shapes)
    sh.merge_data(data, shapes)
    recs = tg.tree_records(data)
    ids = range(len(recs)) if args.ids == "all" else [int(x) for x in args.ids.split(",")]
    with open(os.path.join(tg.REPO, "data", "art", "trees_v2.json")) as fh:
        planted_ids = [p["id"] for p in json.load(fh).get("planted", [])]
    jobs = [dict(recs[i], slim=(i in SLIM)) for i in ids]
    if args.ids == "all":
        jobs += planted_recs(recs, shapes, planted_ids)
    trees = []
    for job in jobs:
        tb = plan(job, data)
        trees.append(export(job, tb))
        print(f"{job['index']:3d} {job['label']:<28} limbs {len(trees[-1]['limbs']):3d} sides {len(trees[-1]['sides']):3d}",
              flush=True)
    doc = {
        "$schema": "art/tree_wood v1",
        "src": "tools/blender/trees/export_wood.py (treegen.py's planning, as build_trees.py runs it; no bpy)",
        "units": "studs, world space, Roblox axes (+Y up): each tube a centre line `c` and a radius `r` per point",
        "kinds": "trunk (its route), leader, branch / bridge / lookout (`route`: the walk it carries, its top edge the "
                 "feet line), decor (the giants' crown limbs), root, side (side branches off the boughs, >= 0.35 st where they leave)",
        "trees": trees,
    }
    with open(args.out, "w") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    print(f"{len(trees)} trees -> {args.out} ({os.path.getsize(args.out)} bytes)")


if __name__ == "__main__":
    main()
