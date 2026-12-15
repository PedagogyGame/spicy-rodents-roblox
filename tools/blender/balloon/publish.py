"""Upload the D48 art as Roblox Models, wait for moderation, harvest each MeshPart's asset ids and write
data/art/balloon.json (stdlib only).

  python3 -I tools/blender/balloon/publish.py [--only balloon,wild_a,wild_b,bird] [--skip-upload] [--version 1]
      [--poll-s 900]

Run build.py first (build/art/balloon/<asset>/manifest.json + <asset>.fbx). For every asset:
  1. `node tools/cloud/cloud.mjs upload_asset <asset>.fbx --type Model` (the CLI holds the shared cloud write lock and
     token buckets; the proxy injects the key, nothing here handles one). The result is kept in
     build/art/balloon/uploads/<asset>.json with the manifest's mesh digest, so a rerun only uploads what changed;
     with no cache (a fresh clone) the id data/art/balloon.json records for the same digest is reused.
  2. moderation is polled through the Assets API (as tools/blender/trees/upload_trees.py does) until Approved or
     Rejected, or --poll-s runs out (then it is recorded as it stands and a rerun polls again).
  3. tools/blender/balloon/harvest.luau runs on the CI place (Luau Execution, pinned to --version):
     InsertService:LoadAsset on each Model and a dump of its MeshParts: mesh id, size, SurfaceAppearance map ids.
  4. data/art/balloon.json: the stub's shape (D48 interface) filled in. A piece's pos is its centre in the asset's
     frame from the build (the FBX origin = the Model's pivot, as the trees showed); size is the engine's MeshPart.Size.
     An asset whose Model has no harvested meshes keeps pieces [] (the ride draws its greybox) with the measured
     dimensions filled in.
--skip-upload writes the data with whatever ids are known (none before the first upload).
"""
import argparse
import json
import os
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
BUILD = os.path.join(ROOT, "build", "art", "balloon")
OUT = os.path.join(ROOT, "data", "art", "balloon.json")
TASK = os.path.join(ROOT, "tools", "blender", "balloon", "harvest.luau")
ASSETS = ["balloon", "wild_a", "wild_b", "bird"]
NAMES = {"balloon": "SR D48 hot air balloon", "wild_a": "SR D48 wild tree A", "wild_b": "SR D48 wild tree B",
         "bird": "SR D48 flock bird"}
DESC = {
    "balloon": "Spicy Rodent: the hot air balloon ride's balloon (envelope, skirt, burner, flame, basket), built "
               "procedurally in Blender (tools/blender/balloon).",
    "wild_a": "Spicy Rodent: a tall wild tree beside a balloon station (tools/blender/balloon).",
    "wild_b": "Spicy Rodent: a tall wild tree with a braided trunk beside a balloon station (tools/blender/balloon).",
    "bird": "Spicy Rodent: a small bird for the flocks that fly past the balloon (tools/blender/balloon).",
}
NOTE = ("D48 interface. Written by tools/blender/balloon (the art lane: build.py, publish.py). Empty pieces = the ride "
        "draws a greybox. Units: studs. Frames: balloon pieces relative to the basket floor centre (Y up, +Z the "
        "basket's front: the boarding gap is in the front wall, |x| < 1, sill 1.05 high); tree pieces relative to the "
        "trunk foot (ground level, y = 0; roots dip to about -2.5 under it); bird pieces relative to the body centre "
        "(+Z forward, wing_l on +X). A piece: MeshPart with MeshId = meshId (Lune/bake can set it; a running script "
        "cannot, so in a live server clone from InsertService:LoadAsset(model.assetId), whose MeshParts carry the same "
        "names), Size = size, CFrame = frame * CFrame.new(pos) * CFrame.fromOrientation(rad(rot)) (rot is 0: every "
        "piece is modelled in place), a SurfaceAppearance with the four maps (\"\" = none), Material/Color as given "
        "(the colour is what a greybox or a lost SurfaceAppearance shows), CollisionFidelity = collision, CanCollide "
        "false where collision is \"none\". Leaves* pieces are alpha cards: SurfaceAppearance.AlphaMode = "
        "Transparency and DoubleSided = true (alphaMode / doubleSided on the piece); the flame has no maps: Material "
        "Neon in its colour, shown only during burns. Sockets: pos in the balloon frame (floor y = 0); yaw in degrees, "
        "socket CFrame = CFrame.new(pos) * CFrame.Angles(0, rad(yaw), 0) (its LookVector = (-sin yaw, 0, -cos yaw): "
        "yaw 180 faces the front); burner.pos = the jets' top, where a burn's sound and light go. groundY = the skids' "
        "underside (the basket stands on the ground there). Bird: the wings are modelled level; flap one by turning it "
        "about its hinge round the body's Z axis (wing_l, on +X: a positive angle about +Z lifts its tip; wing_r: a "
        "negative one). model = the "
        "uploaded Model (asset id, moderation) the meshes came from.")


def log(msg):
    print(f"[publish {time.strftime('%H:%M:%S')}] {msg}", flush=True)


def load_json(path, default=None):
    if not os.path.exists(path):
        return default
    with open(path) as fh:
        return json.load(fh)


def committed(asset, digest):
    doc = load_json(OUT, {})
    sec = doc.get("balloon") if asset == "balloon" else doc.get("bird") if asset == "bird" else doc.get("trees", {}).get(asset)
    m = (sec or {}).get("model") or {}
    if m.get("sha") == digest and m.get("assetId"):
        return {"assetId": m["assetId"], "moderationState": m.get("moderation"), "sourceSha": digest}
    return None


def upload(asset, man, skip):
    rec_path = os.path.join(BUILD, "uploads", f"{asset}.json")
    digest = man["sha"]
    old = load_json(rec_path)
    if old and old.get("sourceSha") == digest and old.get("assetId"):
        return old
    seeded = committed(asset, digest)
    if seeded:
        os.makedirs(os.path.dirname(rec_path), exist_ok=True)
        with open(rec_path, "w") as fh:
            json.dump(seeded, fh, indent=2)
        return seeded
    if skip:
        return {"assetId": None, "moderationState": "not uploaded", "sourceSha": digest}
    os.makedirs(os.path.dirname(rec_path), exist_ok=True)
    t0 = time.time()
    fbx = os.path.join(ROOT, man["fbx"])
    r = subprocess.run(["node", "tools/cloud/cloud.mjs", "upload_asset", fbx, "--type", "Model", "--name", NAMES[asset],
                        "--description", DESC[asset], "--out", rec_path], cwd=ROOT, capture_output=True, text=True,
                       timeout=1500)
    if r.returncode != 0 or not os.path.exists(rec_path):
        sys.exit(f"upload {asset} failed:\n{r.stdout[-1500:]}\n{r.stderr[-2000:]}")
    res = load_json(rec_path)
    res["sourceSha"] = digest
    res["uploadSeconds"] = round(time.time() - t0, 1)
    res.pop("raw", None)
    with open(rec_path, "w") as fh:
        json.dump(res, fh, indent=2)
    log(f"uploaded {asset}: {res.get('assetId')} ({res.get('moderationState')}) in {res['uploadSeconds']} s")
    return res


def get_moderation(asset_id):
    """The asset's moderation state through the Assets API (node + the proxy), as upload_trees.py reads it."""
    js = (
        "import {request} from './tools/cloud/lib/http.mjs';"
        f"const r = await request('GET', 'https://apis.roblox.com/assets/v1/assets/{asset_id}?readMask=moderationResult,displayName', {{bucket: 'reads'}});"
        "process.stdout.write(JSON.stringify(r.json || {text: r.text}));"
    )
    env = dict(os.environ, NODE_USE_ENV_PROXY="1", NODE_NO_WARNINGS="1")
    p = subprocess.run(["node", "--input-type=module", "-e", js], cwd=ROOT, capture_output=True, text=True, timeout=120, env=env)
    try:
        j = json.loads(p.stdout)
    except Exception:
        return None
    return (j.get("moderationResult") or {}).get("moderationState")


def wait_moderation(asset, res, poll_s):
    if not res.get("assetId"):
        return res
    mod = res.get("moderationState")
    t0 = time.time()
    while mod not in ("Approved", "Rejected") and time.time() - t0 < poll_s:
        m2 = get_moderation(res["assetId"])
        if m2:
            mod = m2
        if mod in ("Approved", "Rejected"):
            break
        time.sleep(15)
    if mod != res.get("moderationState"):
        res["moderationState"] = mod
        with open(os.path.join(BUILD, "uploads", f"{asset}.json"), "w") as fh:
            json.dump(res, fh, indent=2)
    log(f"{asset} {res['assetId']}: {mod}")
    return res


def harvest(models, version):
    """{asset: assetId} -> {asset: harvested Model entry}; cached per asset id in build/art/balloon/harvest_<id>.json."""
    out, todo = {}, {}
    for asset, aid in models.items():
        cached = load_json(os.path.join(BUILD, f"harvest_{aid}.json"))
        if cached and cached.get("parts"):
            out[asset] = cached
        else:
            todo[asset] = aid
    if not todo:
        return out
    with open(TASK) as fh:
        src = fh.read()
    table = "{ " + ", ".join(f'{{ key = "{k}", assetId = {int(v)} }}' for k, v in todo.items()) + " }"
    task = os.path.join(BUILD, "harvest_task.luau")
    with open(task, "w") as fh:
        fh.write(src.replace("= {} -- @@MODELS@@", "= " + table))
    res_path = os.path.join(BUILD, "harvest_result.json")
    r = subprocess.run(["node", "tools/cloud/cloud.mjs", "run_engine_tests", task, "--version", str(version), "--place",
                        "ci", "--timeout", "300s", "--out", res_path], cwd=ROOT, capture_output=True, text=True,
                       timeout=900)
    doc = load_json(res_path, {})
    result = doc.get("result")
    if not result:
        log(f"harvest failed (exit {r.returncode}): {doc.get('error') or r.stderr[-800:]}")
        return out
    for m in result["models"]:
        if m.get("error"):
            log(f"harvest {m['key']}: {m['error']}")
            continue
        with open(os.path.join(BUILD, f"harvest_{m['assetId']}.json"), "w") as fh:
            json.dump(m, fh, indent=1)
        out[m["key"]] = m
    return out


def asset_id(uri):
    uri = (uri or "").strip()
    if not uri or uri == "nil" or uri.startswith("ERR"):
        return ""
    digits = "".join(ch for ch in uri if ch.isdigit())
    return f"rbxassetid://{digits}" if digits else ""


def pieces_for(man, harvested):
    """The stub's piece records, or [] when the Model's meshes are not (all) known."""
    if not harvested:
        return [], None
    by = {p["name"]: p for p in harvested["parts"]}
    out, worst = [], 0.0
    for p in man["pieces"]:
        h = by.get(p["name"])
        if h is None or not asset_id(h.get("meshId")):
            log(f"{man['asset']}: no harvested mesh for {p['name']}")
            return [], None
        worst = max(worst, max(abs(a - b) for a, b in zip(h["size"], p["size"])))
        rec = {"name": p["name"], "meshId": asset_id(h["meshId"])}
        surf = h.get("surface")
        if surf and p["material"] != "Flame":
            rec["surfaceAppearance"] = {k: asset_id(surf.get(k)) for k in ("colorMap", "normalMap", "roughnessMap", "metalnessMap")}
        else:
            rec["textureId"] = asset_id(h.get("textureId"))
        rec.update({
            "color": p["color"],
            "material": p["robloxMaterial"],
            "size": [round(x, 4) for x in h["size"]],
            "pos": [round(x, 4) for x in p["centre"]],
            "rot": [0, 0, 0],
            "collision": p["collision"],
        })
        for k in ("hinge", "alphaMode", "doubleSided"):
            if k in p:
                rec[k] = p[k]
        rec["tris"] = p["tris"]
        out.append(rec)
    return out, round(worst, 4)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default=",".join(ASSETS))
    ap.add_argument("--skip-upload", action="store_true")
    ap.add_argument("--version", default="1", help="the CI place version the harvest task runs on")
    ap.add_argument("--poll-s", type=int, default=900)
    a = ap.parse_args()
    only = [x for x in a.only.split(",") if x]
    mans, ups = {}, {}
    for asset in ASSETS:
        man = load_json(os.path.join(BUILD, asset, "manifest.json"))
        if man is None:
            sys.exit(f"no build for {asset}: run tools/blender/balloon/build.py first")
        if not man["checks"]["ok"]:
            sys.exit(f"{asset} breaks its limits: {man['checks']}")
        mans[asset] = man
        ups[asset] = upload(asset, man, a.skip_upload or asset not in only)
    for asset in ASSETS:
        if ups[asset].get("assetId") and ups[asset].get("moderationState") != "Approved":
            ups[asset] = wait_moderation(asset, ups[asset], a.poll_s)
    models = {k: v["assetId"] for k, v in ups.items() if v.get("assetId") and v.get("moderationState") == "Approved"}
    got = harvest(models, a.version) if models else {}

    doc = load_json(OUT, {})
    out = {"_note": NOTE}

    def model_rec(asset):
        u = ups[asset]
        return {"assetId": u.get("assetId"), "moderation": u.get("moderationState"), "displayName": NAMES[asset],
                "sha": mans[asset]["sha"], "fbxBytes": mans[asset]["fbxBytes"]}

    bm = mans["balloon"]
    pcs, dev = pieces_for(bm, got.get("balloon"))
    out["balloon"] = {
        "pieces": pcs,
        "sockets": bm["sockets"],
        "basketRadius": bm["basketRadius"],
        "height": bm["height"],
        "envelopeRadius": bm["envelopeRadius"],
        "groundY": bm["groundY"],
        "tris": sum(p["tris"] for p in bm["pieces"]),
        "model": model_rec("balloon"),
    }
    out["trees"] = {}
    for t in ("wild_a", "wild_b"):
        tm = mans[t]
        tp, _d = pieces_for(tm, got.get(t))
        out["trees"][t] = {
            "pieces": tp,
            "height": tm["height"],
            "trunkRadius": tm["trunkRadius"],
            "canopyRadius": tm["canopyRadius"],
            "tris": sum(p["tris"] for p in tm["pieces"]),
            "model": model_rec(t),
        }
    bd = mans["bird"]
    bp, _d = pieces_for(bd, got.get("bird"))
    out["bird"] = {"pieces": bp, "wingspan": bd["wingspan"], "tris": sum(p["tris"] for p in bd["pieces"]),
                   "model": model_rec("bird")}
    with open(OUT, "w") as fh:
        json.dump(out, fh, indent=1)
        fh.write("\n")
    for asset in ASSETS:
        u = ups[asset]
        log(f"{asset}: model {u.get('assetId')} {u.get('moderationState')}; pieces with ids: "
            f"{'yes' if asset in got else 'no'}")
    if dev is not None:
        log(f"balloon: engine sizes within {dev} studs of the build's")
    log(f"wrote {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    main()
