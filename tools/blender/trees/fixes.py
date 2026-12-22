"""The D56/D57 tree fixes for the Blender trees (stdlib only; numpy only when given treegen's data).

dump_fixes.luau writes build/tree_fixes/fixes.json from generated/TreeFixes.luau (Shared/World/TreeFixes over
data/tree_fit.json): the harvested walks dropped and the walks raised (whole, in the harvest's own JSON shapes, HTML
units) with their canopy forks. build_trees.py --fixes, check_promises.py --fixes, check_hollows.py --fixes and
export_wood.py --fixes apply them as Shared/Data does in the game: a raised walk replaces the harvest's record (D57:
it leaves the trunk at its staggered fork, not at the crown point the v5.4 harvest hangs every bough from), a dropped
walk leaves its trunk's forks (and the drawing: no bough is drawn that the squirrel cannot take). Every other route is
as harvested. Apply them before shapes.merge_data: the D32 grown boughs are built over the fixed harvest.
"""
import json


def load(path):
    with open(path) as fh:
        return json.load(fh)


def merge_routes(routes, fixes):
    """routes: {id: harvest route record}; the raised walks replace theirs, the dropped leave (in place)."""
    for rid in fixes["drop"]:
        routes.pop(rid, None)
    for r in fixes["routes"]:
        old = routes.get(r["id"], {})
        routes[r["id"]] = dict(old, **{k: v for k, v in r.items() if v is not None})
    return routes


def merge_data(data, fixes):
    """treegen.load_data()'s dict: routes, samples and canopy forks with the fixes applied (in place)."""
    import numpy as np

    drop = set(fixes["drop"])
    merge_routes(data["routes"], fixes)
    for rid in drop:
        data["samples"].pop(rid, None)
    for rid, pts in fixes["samples"]:
        data["samples"][rid] = np.array(pts, dtype=float)
    data.pop("dense", None)
    byb = {f["branch"]: f for f in fixes["forks"]}
    for fk in data["forks"].values():
        kept = []
        for f in fk["forks"]:
            if f["branch"] in drop:
                continue
            nf = byb.get(f["branch"])
            kept.append(dict(f, t=nf["t"], height=nf["height"], origin=nf["origin"], outward=nf["outward"]) if nf else f)
        fk["forks"] = kept
    data["fixed"] = {"raised": {r["id"] for r in fixes["routes"]}, "drop": drop}
    return data


def touched(fixes):
    """The route ids the fixes change (raised or dropped)."""
    return {r["id"] for r in fixes["routes"]} | set(fixes["drop"])
