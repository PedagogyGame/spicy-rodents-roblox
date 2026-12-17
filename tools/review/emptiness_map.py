#!/usr/bin/env python3
"""tools/review/emptiness_map.py: draws tools/review/emptiness.luau's grid as a top-down PNG (system python3 + Pillow).

  python3 -I tools/review/emptiness_map.py build/review/emptiness.json out.png [--title "before"]

North (+Z) up and +X on the LEFT, like the in-game map and tools/review/approval_map.py. Grey: under a building;
light red: an empty land cell (nothing over 0.6 st within the radius); pale green: land near something; dark
outlines: the things counted (furniture, trees, lamps, walls, cars).
"""
import argparse
import json

from PIL import Image, ImageDraw, ImageFont

ap = argparse.ArgumentParser()
ap.add_argument("data")
ap.add_argument("out")
ap.add_argument("--title", default="")
ap.add_argument("--scale", type=float, default=0.6, help="pixels per stud")
a = ap.parse_args()
d = json.load(open(a.data))
x0, z0, x1, z1 = d["box"]
S = a.scale
W, H = int((x1 - x0) * S), int((z1 - z0) * S)
top = 40
img = Image.new("RGB", (W, H + top), (250, 248, 242))
dr = ImageDraw.Draw(img)


def px(x, z):
    # +X on the left, +Z up
    return (x1 - x) * S, top + (z1 - z) * S


col = {"empty": (238, 150, 140), "near": (196, 222, 182), "building": (150, 150, 150), "water": (120, 160, 210)}
cell = d["cell"]
for i in range(d["nx"]):
    for k in range(d["nz"]):
        st = d["grid"][i * d["nz"] + k]
        cx0, cz0 = x0 + i * cell, z0 + k * cell
        a0 = px(cx0 + cell, cz0 + cell)
        b0 = px(cx0, cz0)
        dr.rectangle([a0, b0], fill=col.get(st, (255, 255, 255)))
for t in d.get("things", []):
    a0 = px(t[2], t[3])
    b0 = px(t[0], t[1])
    dr.rectangle([a0, b0], outline=(40, 60, 40))
try:
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 18)
except OSError:
    font = ImageFont.load_default()
pct = 100.0 * d["empty"] / max(d["land"], 1)
dr.text((8, 8), f"{a.title}  empty {d['empty']} of {d['land']} land cells ({pct:.1f} %), {cell}-st cells, "
        f"radius {d['radius']} st.  North up, +X left.", fill=(20, 20, 20), font=font)
img.save(a.out)
print(f"emptiness_map: {a.out} ({W}x{H + top})")
