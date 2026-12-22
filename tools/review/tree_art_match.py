"""Do the drawn boughs leave the trunk where their walks do? (D57 tree art; numpy only)

  lune run tools/blender/trees/dump_fixes.luau        (build/tree_fixes/fixes.json: the walks the game has)
  lune run tools/blender/trees/dump_shapes.luau       (build/tree_shapes/shapes.json: the D32 grown boughs)
  python3 -I tools/review/tree_art_match.py [data/art/tree_wood.json] [build/tree_fixes/fixes.json] [shapes.json]

The drawn wood is tools/blender/trees/export_wood.py's replay of the uploaded Models (data/art/tree_wood.json). Per
harvested tree, every walk the game has (the harvest with the D56/D57 fixes) against the drawn bough that carries it:
  * where it leaves the trunk: the walk's fork (its first point, on the trunk's axis) against the lowest point where
    the drawn bough's wood stands out of the trunk's drawn bark (its centre's distance from the axis plus its radius
    past the trunk's radius + 0.1): the height between the two (studs; a bough drawn out of the crown point the v5.4
    harvest hung every walk from stands out there, below a fork staggered up the trunk);
  * fans in the art: heights where 3 or more drawn boughs stand out of the trunk within 1 stud;
  * drawn boughs with no walk (a dropped walk still drawn), walks with no drawn bough.
"""
import json
import os
import sys

import numpy as np

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools", "blender", "trees"))
import fixes as fx  # noqa: E402
import shapes as sh  # noqa: E402
import treegen as tg  # noqa: E402

SPU = 2.5
PAD = 0.1  # studs past the trunk's bark before a bough's wood counts as out


def trunk_axis(limb):
    C, R = np.asarray(limb["c"], float), np.asarray(limb["r"], float)
    order = np.argsort(C[:, 1])
    return C[order], R[order]


def fine(C, R, step=0.1):
    """A tube's centre line and radii every `step` studs (the file's are decimated)."""
    C, R = np.asarray(C, float), np.asarray(R, float)
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    q = np.arange(0.0, s[-1] + 1e-9, step)
    return np.stack([np.interp(q, s, C[:, k]) for k in range(3)], 1), np.interp(q, s, R)


def stands_out(Cl, Rl, C, R):
    """The first point of a bough whose wood stands out of the trunk's drawn bark (or over its top), or None."""
    Cl, Rl = fine(Cl, Rl)
    y = Cl[:, 1]
    cx, cz, r = np.interp(y, C[:, 1], C[:, 0]), np.interp(y, C[:, 1], C[:, 2]), np.interp(y, C[:, 1], R)
    out = (y - Rl > C[-1, 1]) | (np.hypot(Cl[:, 0] - cx, Cl[:, 2] - cz) + Rl > r + PAD)
    k = np.nonzero(out)[0]
    return Cl[k[0]] if len(k) else None


def main(argv):
    wood_path = argv[0] if argv else os.path.join(REPO, "data", "art", "tree_wood.json")
    fix_path = argv[1] if len(argv) > 1 else os.path.join(REPO, "build", "tree_fixes", "fixes.json")
    shp_path = argv[2] if len(argv) > 2 else os.path.join(REPO, "build", "tree_shapes", "shapes.json")
    data = tg.load_data()
    fx.merge_data(data, fx.load(fix_path))
    sh.merge_data(data, sh.load(shp_path))
    routes = data["routes"]
    with open(wood_path) as fh:
        wood = json.load(fh)["trees"]
    gaps, spots, spot_trees, biggest, drawn_only, walk_only, n_walks = [], 0, 0, 0, 0, 0, 0
    worst = []
    for t in wood:
        if t.get("planted"):
            continue
        trunk = next(lb for lb in t["limbs"] if lb["kind"] == "trunk")
        C, R = trunk_axis(trunk)
        fk = data["forks"].get(t["trunkRoute"])
        walks = [f["branch"] for f in (fk["forks"] if fk else []) if f["branch"] in routes]
        drawn = {lb["route"]: lb for lb in t["limbs"] if lb.get("route") is not None and lb["kind"] in ("branch", "bridge")}
        drawn_only += sum(1 for rid in drawn if rid not in routes)
        outs, tree_gap = [], 0.0
        for rid, lb in drawn.items():
            o = stands_out(lb["c"], lb["r"], C, R)
            if o is not None:
                outs.append(o[1])
        for rid in walks:
            r = routes[rid]
            if r["kind"] not in ("branch", "bridge"):
                continue
            n_walks += 1
            lb = drawn.get(rid)
            if lb is None:
                walk_only += 1
                continue
            o = stands_out(lb["c"], lb["r"], C, R)
            fork_y = float(r["points"][0][1]) * SPU
            if o is None or abs(np.interp(fork_y, C[:, 1], C[:, 0]) - r["points"][0][0] * SPU) > 3.5:
                continue  # (a walk that does not leave this trunk's axis)
            g = abs(float(o[1]) - fork_y)
            gaps.append(g)
            tree_gap = max(tree_gap, g)
        worst.append((tree_gap, t["label"], t["trunkRoute"]))
        ys = sorted(outs)
        best = 0
        for y in ys:
            best = max(best, sum(1 for y2 in ys if 0 <= y2 - y <= 1.0))
        biggest = max(biggest, best)
        spot_trees += 1 if best >= 3 else 0
        i = 0
        while i < len(ys):
            j = i
            while j + 1 < len(ys) and ys[j + 1] - ys[i] <= 1.0:
                j += 1
            spots += 1 if j - i + 1 >= 3 else 0
            i = j + 1
    g = np.array(gaps)
    print(f"{len(wood)} trees ({os.path.relpath(wood_path, REPO)}); {n_walks} walks, {len(g)} leaving a trunk: the drawn "
          f"bough stands out of the bark within 0.5 st of its walk's fork height {int((g <= 0.5).sum())}, 1 st "
          f"{int((g <= 1.0).sum())}, 2 st {int((g <= 2.0).sum())}; mean {g.mean():.2f}, p95 {np.percentile(g, 95):.2f}, "
          f"worst {g.max():.2f} st")
    print(f"fans in the art (3+ drawn boughs out of the trunk within 1 st of height): {spots} on {spot_trees} trees, "
          f"biggest {biggest}")
    print(f"drawn boughs with no walk: {drawn_only}; walks with no drawn bough: {walk_only}")
    worst.sort(reverse=True)
    print("worst trees: " + ", ".join(f"{lbl} ({tr}) {gp:.2f}" for gp, lbl, tr in worst[:8]))


if __name__ == "__main__":
    main(sys.argv[1:])
