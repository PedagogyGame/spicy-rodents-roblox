"""Upload the burrow modules' and the gopher's FBXs as Roblox Models; write data/art/burrow_modules.json (stdlib only).

  python3 -I tools/blender/burrows/publish.py [--skip-upload]

Run tools/blender/burrows/export_modules.py and tools/blender/gophers/export_rig.py first (BRIEF_ADDENDUM D53: the
owner sent the burrow kit and the gopher rig for this game, which is the approval for these uploads). For each module
in build/art/burrows/manifest.json and for build/art/gopher/Gopher.fbx this runs
  node tools/cloud/cloud.mjs upload_asset <file>.fbx --type Model --name <name>
(the CLI holds the shared cloud write lock and token buckets; the proxy injects the key, nothing here handles one)
and keeps each result in <build>/uploads/<name>.json with a digest of what the Model holds (the FBX bytes carry export
timestamps), so a rerun only uploads what changed. Then it writes data/art/burrow_modules.json: the asset ids and
moderation states, the module geometry the compile (Shared/World/BurrowLayout) and the bake read (sockets, mouth,
nest, routes, bounds, clearance, meshes), and the gopher's rig record (Wildlife/GopherClips holds its clips).
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
OUT = os.path.join(ROOT, "data", "art", "burrow_modules.json")
BURROWS = os.path.join(ROOT, "build", "art", "burrows")
GOPHER = os.path.join(ROOT, "build", "art", "gopher")
WHAT = {
    "Straight": "straight burrow tunnel",
    "Curve": "curved burrow tunnel",
    "YJunction": "Y junction burrow tunnel",
    "RootWiggle": "root wiggle burrow tunnel",
    "CozyNest": "cozy nest burrow room",
    "Pantry": "pantry burrow room",
    "Hangout": "hangout burrow room",
    "MeadowMound": "meadow mound burrow entrance",
    "RootsideEntrance": "rootside burrow entrance",
    "PebbleGardenEntrance": "pebble garden burrow entrance",
    "SandDuneExit": "sand dune burrow exit",
    "Ramp30": "straight burrow tunnel sloped 3 studs",
    "Ramp35": "straight burrow tunnel sloped 3.5 studs",
    "Ramp40": "straight burrow tunnel sloped 4 studs",
    "Ramp45": "straight burrow tunnel sloped 4.5 studs",
}


def digest_of(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True).encode()).hexdigest()[:16]


def upload(build, key, path, name, desc, skip, digest):
    rec_path = os.path.join(build, "uploads", f"{key}.json")
    if os.path.exists(rec_path):
        with open(rec_path) as fh:
            old = json.load(fh)
        if old.get("sourceSha") == digest and old.get("assetId"):
            return old
    if skip:
        return {"assetId": None, "moderationState": "not uploaded", "sourceSha": digest}
    assert len(name) <= 50, name
    os.makedirs(os.path.dirname(rec_path), exist_ok=True)
    t0 = time.time()
    r = subprocess.run(["node", "tools/cloud/cloud.mjs", "upload_asset", path, "--type", "Model", "--name", name,
                        "--description", desc, "--out", rec_path], cwd=ROOT, capture_output=True, text=True, timeout=1200)
    if r.returncode != 0 or not os.path.exists(rec_path):
        sys.exit(f"upload {key} failed:\n{r.stderr[-2000:]}")
    with open(rec_path) as fh:
        res = json.load(fh)
    res["sourceSha"] = digest
    res["uploadSeconds"] = round(time.time() - t0, 1)
    res.pop("raw", None)
    with open(rec_path, "w") as fh:
        json.dump(res, fh, indent=2)
    print(f"  uploaded {key}: {res.get('assetId')} ({res.get('moderationState')}) in {res['uploadSeconds']} s", flush=True)
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--skip-upload", action="store_true")
    a = ap.parse_args()
    with open(os.path.join(BURROWS, "manifest.json")) as fh:
        manifest = json.load(fh)
    modules = {}
    for key, m in manifest["modules"].items():
        name = f"SR burrow {key}"
        desc = f"Spicy Rodent: the owner's {WHAT[key]}, {manifest['studsPerMetre']} studs per metre. tools/blender/burrows"
        src = next(v for v in manifest["sources"].values() if m["source"] in v["file"])
        digest = digest_of({"meshes": m["meshes"], "source": src,
                            "scale": manifest["studsPerMetre"], "drop": m.get("drop")})
        res = upload(BURROWS, key, os.path.join(BURROWS, f"{key}.fbx"), name, desc, a.skip_upload, digest)
        entry = {"assetId": res.get("assetId"), "moderation": res.get("moderationState"), "displayName": name,
                 "sha": res.get("sourceSha")}
        entry.update({k: v for k, v in m.items() if k not in ("fbx",)})
        modules[key] = entry
    with open(os.path.join(GOPHER, "report.json")) as fh:
        report = json.load(fh)
    g_digest = digest_of({"report": report})
    g = upload(GOPHER, "Gopher", os.path.join(GOPHER, "Gopher.fbx"), "SR gopher rig",
               "Spicy Rodent: the owner's gopher, a skinned mesh with bones (2 studs per metre). tools/blender/gophers",
               a.skip_upload, g_digest)
    gopher = {"assetId": g.get("assetId"), "moderation": g.get("moderationState"), "displayName": "SR gopher rig",
              "sha": g.get("sourceSha")}
    gopher.update({k: v for k, v in report.items() if k in ("scale", "height", "size", "tris", "bones", "clips",
                                                               "source", "sha256", "mesh", "rig")})
    doc = {
        "$schema": "art/burrow_modules v1",
        "src": "tools/blender/burrows (export_modules.py: the owner's burrow GLBs as FBX in studs, scaled up; "
               "publish.py: the uploads) and tools/blender/gophers/export_rig.py (the gopher rig and its clips).",
        "placement": "InsertService:LoadAsset(assetId):GetChildren()[1] is a Model whose pivot is the FBX origin: the "
                     "module's floor centre (Y up, the floor at 0; a ramp's floor falls `drop` studs toward +Z). Pivot "
                     "it to a slot's ArtPivot (Workspace.Burrows.<network>.Art.<slot>). Every part is visual only: the "
                     "bake's Lining parts carry the collision and the camera's walls; the client hides them locally.",
        "studsPerMetre": manifest["studsPerMetre"],
        "modules": modules,
        "gopher": gopher,
        "sources": manifest["sources"],
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w") as fh:
        json.dump(doc, fh, indent=1)
        fh.write("\n")
    print(f"wrote {os.path.relpath(OUT, ROOT)}: "
          + ", ".join(f"{k} {v['assetId']}" for k, v in modules.items()) + f", gopher {gopher['assetId']}")


if __name__ == "__main__":
    main()
