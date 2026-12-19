"""D56 probe: the side-by-side sheets of the screenshot forensics (render_fit.py's pictures beside the owner's shots).
  python3 -I tools/ground/forensics/sheet.py --jobs build/forensics/render_jobs.json --poses build/forensics/poses.npz \
      --shots DIR --out DIR"""
import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fit  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("--jobs", required=True)
ap.add_argument("--poses", required=True)
ap.add_argument("--shots", required=True)
ap.add_argument("--out", required=True)
a = ap.parse_args()
jobs = json.load(open(a.jobs))
data = np.load(a.poses)
os.makedirs(a.out, exist_ok=True)
try:
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
    big = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
except OSError:
    font = big = ImageFont.load_default()

LABEL = {
    "A_fit": "best fit: standing idle, body {sink:.2f} st under the lawn",
    "B_same_cam_sink0": "same pose + camera, soles ON the lawn (as meant)",
    "C_stalk_sink0": "Stalk (crouch) on the lawn",
    "D_bind_sink0": "bind pose on the lawn",
    "E_pounce_windup_sink0": "Pounce wind-up on the lawn",
    "F_idle_stretch_sink0": "D55 idle 'stretch' on the lawn",
    "G_idle_groom_sink0": "D55 idle 'groom' on the lawn",
}


def iou(job):
    shot = job["shot"]
    roi = fit.ROI[shot]
    img = Image.open(os.path.join(a.shots, f"{shot}.webp")).convert("RGB").crop(roi)
    obs = fit.mask(shot, img)
    P = fit.solid(data, job["pose"])
    params = [math.radians(job["yaw"]), math.radians(job["elev"]), job["dist"], job["dx"], job["dy"]]
    return fit.score(obs, P, job["sink"], params, roi, 1)


H = 210
rows = {}
for j in jobs:
    rows.setdefault(j["shot"], []).append(j)


def tile(img, text, sub):
    img = img.convert("RGB")
    w = round(img.width * H / img.height)
    img = img.resize((w, H), Image.LANCZOS)
    t = Image.new("RGB", (max(w, 450), H + 46), (24, 24, 24))
    t.paste(img, (0, 46))
    d = ImageDraw.Draw(t)
    d.text((4, 3), text, fill=(255, 255, 255), font=big)
    d.text((4, 25), sub, fill=(200, 200, 200), font=font)
    return t


def sheet(name, shots, tags, title):
    lines = []
    for shot in shots:
        js = {j["tag"]: j for j in rows[shot]}
        first = next(iter(js.values()))
        x0, y0, x1, y1 = first["roi"]
        shot_img = Image.open(os.path.join(a.shots, f"{shot}.webp")).crop((x0, y0, x1, y1))
        cells = [tile(shot_img, f"{shot} (owner, v1.23)", "the screenshot, same crop")]
        for tag in tags:
            j = js.get(tag)
            if j is None:
                continue
            sc = iou(j)
            sub = f"{j['pose']}  IoU {sc:.2f}  cam elev {j['elev']:.0f} deg, {j['dist']:.1f} st"
            cells.append(tile(Image.open(j["out"]), LABEL[tag].format(sink=j["sink"]), sub))
            print(name, shot, tag, j["pose"], "iou", round(sc, 3), "sink", j["sink"])
        lines.append(cells)
    W = max(sum(c.width + 6 for c in cells) for cells in lines)
    heads = title.split("\n")
    out = Image.new("RGB", (W, 12 + 24 * len(heads) + sum(c[0].height + 6 for c in lines)), (12, 12, 12))
    d = ImageDraw.Draw(out)
    for k, line in enumerate(heads):
        d.text((8, 8 + 24 * k), line, fill=(255, 230, 120), font=big)
    y = 12 + 24 * len(heads)
    for cells in lines:
        x = 0
        for c in cells:
            out.paste(c, (x, y))
            x += c.width + 6
        y += cells[0].height + 6
    path = os.path.join(a.out, name)
    out.save(path, quality=88)
    print("wrote", path, out.size)


lawn = ["owner_7", "owner_8", "owner_13", "owner_5", "owner_14", "owner_6"]
sheet("sheet_sink.jpg", lawn + ["owner_9"], ["A_fit", "B_same_cam_sink0"],
      "Owner screenshots (v1.23) vs the hero rodent through the fitted game camera (70 deg FOV, looking at root + 1.377 st).\n"
      "Lawn shots: a normal standing idle with the lawn 0.62-0.74 st up its body (soles 0.9 under the root).\n"
      "owner_9 (pavement, running): the soles on the ground (0.07).")
sheet("sheet_poses.jpg", lawn, ["C_stalk_sink0", "D_bind_sink0", "E_pounce_windup_sink0", "F_idle_stretch_sink0", "G_idle_groom_sink0"],
      "Alternative (b): a wrong pose at the right height. Each candidate with its own best camera, soles on the lawn.\n"
      "None reproduces the straight cut along the grass, the hidden legs and the low eyes (IoU 0.24-0.37 on the side-on shots vs 0.66-0.69).")
