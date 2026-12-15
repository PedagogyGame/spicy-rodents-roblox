"""Build the D48 art (headless bpy 5.2.x): the hot air balloon, the wild trees wild_a and wild_b, the flock bird.

  flock /tmp/spicy-heavy.lock taskset -c 2,3 /root/.cache/spicy-rodents/venv/bin/python -I \
      tools/blender/balloon/build.py [--only balloon,wild_a,wild_b,bird] [--out build/art/balloon]

Writes into --out (gitignored build/):
  tex/*.png                        the PBR maps (maps.py; the trees' bark and spray maps for the trees)
  <asset>/<asset>.fbx              one Model per asset, one MeshPart per piece, textures embedded (publish.py
                                   uploads it; the importer makes each material a SurfaceAppearance)
  <asset>/<asset>.blend            for render.py
  <asset>/manifest.json            pieces (tris, centre, size: Roblox axes relative to the asset's origin), the
                                   mesh digest, sockets / hinges / dimensions
Deterministic: the same code builds the same meshes and maps (seeded), so the digest only changes with the code.
"""
import argparse
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import geom as G  # noqa: E402  (puts tools/blender/trees on the path)
import maps as T  # noqa: E402
import textures as tx  # noqa: E402  (tools/blender/trees/textures.py)

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
LIMITS = {"balloon": (12, 20000), "wild_a": (6, 20000), "wild_b": (6, 20000), "bird": (3, 600)}
MESH_TRIS_MAX = 10000
MESH_SIZE_MAX = 2048.0


def log(msg):
    print(f"[d48 {time.strftime('%H:%M:%S')}] {msg}", flush=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "NONE"


class Tex:
    def __init__(self, out):
        self.dir = os.path.join(out, "tex")
        os.makedirs(self.dir, exist_ok=True)

    def get(self, name, fn, keys=("color", "normal", "roughness", "metalness")):
        paths = {k: os.path.join(self.dir, f"{name}_{k}.png") for k in keys}
        if not all(os.path.exists(p) for p in paths.values()):
            t0 = time.time()
            arrs = fn()
            for k, a in zip(keys, arrs):
                tx.write_png(paths[k], a)
            log(f"maps {name} ({time.time() - t0:.1f} s)")
        return paths


def mesh_stats(name, mesh):
    c, s = G.bounds(mesh)
    return {"name": name, "tris": int(len(mesh.arrays()[1])), "centre": c, "size": s}


def finish(asset, out, objs, pieces_meta, extra):
    d = os.path.join(out, asset)
    os.makedirs(d, exist_ok=True)
    fbx = os.path.join(d, f"{asset}.fbx")
    nbytes = G.export_fbx(fbx, objs)
    digest = G.mesh_digest(objs)
    total = sum(p["tris"] for p in pieces_meta)
    max_parts, max_tris = LIMITS[asset]
    checks = {
        "pieces": len(pieces_meta), "maxPieces": max_parts, "tris": total, "maxTris": max_tris,
        "meshTrisMax": max(p["tris"] for p in pieces_meta), "meshSizeMax": max(max(p["size"]) for p in pieces_meta),
    }
    checks["ok"] = bool(len(pieces_meta) <= max_parts and total <= max_tris * 1.03
                        and checks["meshTrisMax"] <= MESH_TRIS_MAX and checks["meshSizeMax"] <= MESH_SIZE_MAX)
    man = {"asset": asset, "fbx": os.path.relpath(fbx, ROOT), "fbxBytes": nbytes, "sha": digest, "pieces": pieces_meta,
           "checks": checks, **extra}
    with open(os.path.join(d, "manifest.json"), "w") as fh:
        json.dump(man, fh, indent=1)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(d, f"{asset}.blend"))
    log(f"{asset}: {len(pieces_meta)} pieces, {total} tris, fbx {nbytes / 1e6:.2f} MB, sha {digest}, ok={checks['ok']}")
    if not checks["ok"]:
        log(f"  LIMITS BROKEN: {checks}")
    return man


def flame_material():
    mat = bpy.data.materials.new("Flame")
    mat.use_nodes = True
    b = mat.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (1.0, 0.36, 0.04, 1)
    b.inputs["Emission Color"].default_value = (1.0, 0.45, 0.08, 1)
    b.inputs["Emission Strength"].default_value = 6.0
    return mat


def build_balloon(out, tex):
    import balloon as B

    reset()
    meshes, band = B.build_all()
    mats = {
        "Envelope": G.make_material("Envelope", tex.get("envelope", lambda: T.envelope_maps(band=band, n=1024))),
        "Metal": G.make_material("Metal", tex.get("metal", T.metal_maps)),
        "Wicker": G.make_material("Wicker", tex.get("wicker", T.wicker_maps, keys=("color", "normal", "roughness"))),
        "Leather": G.make_material("Leather", tex.get("leather", T.leather_maps, keys=("color", "normal", "roughness"))),
        "Canvas": G.make_material("Canvas", tex.get("canvas", T.canvas_maps, keys=("color", "normal", "roughness"))),
        None: flame_material(),
    }
    objs, meta = [], []
    for name, mkey, rmat, colour, coll in B.PIECES:
        o = G.make_object(name, meshes[name], mats[mkey])
        objs.append(o)
        st = mesh_stats(name, meshes[name])
        st.update({"material": mkey or "Flame", "robloxMaterial": rmat, "color": list(colour), "collision": coll})
        meta.append(st)
    env = meshes["envelope"].arrays()[0]
    basket = meshes["basket"].arrays()[0]
    extra = {
        "sockets": B.SOCKETS,
        "basketRadius": round(float(np.abs(basket[:, [0, 2]]).max()), 3),
        "height": round(float(env[:, 1].max()), 3),
        "envelopeRadius": round(float(np.linalg.norm(env[:, [0, 2]], axis=1).max()), 3),
        "groundY": round(float(min(m.arrays()[0][:, 1].min() for m in meshes.values())), 3),
        "band": [round(float(x), 4) for x in band],
    }
    return finish("balloon", out, objs, meta, extra)


def build_tree(which, out, tex):
    import wildtrees as W

    reset()
    tr, _trunk, cfg = (W.build_wild_a if which == "wild_a" else W.build_wild_b)()
    meshes, scale, ncards = W.mesh_tree(tr, cfg)
    seed = 48 + (1 if which == "wild_a" else 2)
    def bark_fn():
        c, nrm, r = tx.bark_maps(cfg["bark"], seed=seed, tint=cfg["bark_tint"])
        return c * cfg["bark_gain"], nrm, r

    bark = tex.get(f"{which}_bark", bark_fn, keys=("color", "normal", "roughness"))
    layout = {}

    def lay():
        if "l" not in layout:
            layout["l"] = tx.spray_layout(cfg["leaf"], seed=seed + 30)
        return layout["l"]

    leaf_nr = tex.get(f"{which}_spray", lambda: tuple(tx.down(a, normal=(k == 0)) for k, a in enumerate(tx.spray_normal_rough(lay()))),
                      keys=("normal", "roughness"))
    mats = {"Bark": G.make_material("Bark", bark)}
    for layer, pname in (("shade", "LeavesShade"), ("mid", "LeavesMid"), ("sun", "LeavesSun")):
        col = tex.get(f"{which}_spray_{layer}", lambda layer=layer: (tx.down(tx.spray_colour(lay(), cfg["palette"], layer)),),
                      keys=("color",))
        mats[pname] = G.make_material(pname, {**col, **leaf_nr}, alpha=True)
    objs, meta = [], []
    for name in ("Trunk", "Limbs", "Branches", "LeavesShade", "LeavesMid", "LeavesSun"):
        m = meshes[name]
        if m.n == 0:
            continue
        leaf = name.startswith("Leaves")
        o = G.make_object(name, m, mats[name if leaf else "Bark"])
        objs.append(o)
        st = mesh_stats(name, m)
        st.update({
            "material": name if leaf else "Bark",
            "robloxMaterial": "Grass" if leaf else "Wood",
            "color": [int(round(x * 255)) for x in tx.hex_rgb(cfg["palette"][1])] if leaf else [int(round(x * 255)) for x in tx.hex_rgb(cfg["bark_tint"]) * 0.6],
            "collision": "Default" if name == "Trunk" else "none",
        })
        if leaf:
            st["alphaMode"] = "Transparency"
            st["doubleSided"] = True
        meta.append(st)
    trunk = meshes["Trunk"].arrays()[0]
    allv = np.concatenate([m.arrays()[0] for m in meshes.values() if m.n])
    foot = trunk[(trunk[:, 1] > 0.5) & (trunk[:, 1] < 1.5)]
    # trunk radius at the foot (above the roots' flare): the median distance of the trunk skin from its axis there
    tf = trunk[(trunk[:, 1] > 2.0) & (trunk[:, 1] < 4.0)]
    ctr = tf[:, [0, 2]].mean(0)
    extra = {
        "height": round(float(allv[:, 1].max()), 3),
        "trunkRadius": round(float(np.median(np.linalg.norm(tf[:, [0, 2]] - ctr, axis=1))), 3),
        "trunkRadiusMax": round(float(np.linalg.norm(foot[:, [0, 2]] - ctr, axis=1).max()), 3) if len(foot) else None,
        "canopyRadius": round(float(np.percentile(np.linalg.norm(allv[:, [0, 2]], axis=1), 99.5)), 3),
        "scale": round(float(scale), 4),
        "cards": ncards,
        "limbs": len(tr.limbs),
    }
    return finish(which, out, objs, meta, extra)


def build_bird(out, tex):
    import bird as B

    reset()
    meshes = B.build_all()
    mat = G.make_material("Bird", tex.get("bird", T.bird_maps, keys=("color", "normal", "roughness")))
    objs, meta = [], []
    for name, _mk, rmat, colour, coll in B.PIECES:
        objs.append(G.make_object(name, meshes[name], mat))
        st = mesh_stats(name, meshes[name])
        st.update({"material": "Bird", "robloxMaterial": rmat, "color": list(colour), "collision": coll})
        if name == "wing_l":
            st["hinge"] = list(B.HINGE_L)
        if name == "wing_r":
            st["hinge"] = list(B.HINGE_R)
        meta.append(st)
    xs = np.concatenate([meshes[k].arrays()[0][:, 0] for k in ("wing_l", "wing_r")])
    return finish("bird", out, objs, meta, {"wingspan": round(float(xs.max() - xs.min()), 3)})


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="balloon,wild_a,wild_b,bird")
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "art", "balloon"))
    a = ap.parse_args(argv)
    out = os.path.abspath(a.out)
    os.makedirs(out, exist_ok=True)
    tex = Tex(out)
    for asset in [x for x in a.only.split(",") if x]:
        t0 = time.time()
        if asset == "balloon":
            build_balloon(out, tex)
        elif asset in ("wild_a", "wild_b"):
            build_tree(asset, out, tex)
        elif asset == "bird":
            build_bird(out, tex)
        else:
            raise SystemExit(f"unknown asset {asset}")
        log(f"{asset} built in {time.time() - t0:.1f} s")
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    sys.exit(main(argv))
