"""tools/review/d54_map.py: the D54 streams as built, from above, as a PNG with labels and a legend.

  lune run tools/review/d54_map.luau            # build/review/d54/map.ppm + map.json
  python3 -I tools/review/d54_map.py [--dir build/review/d54] [--out docs/renders/d54/built/streams_map_built.png]

North up; east (+X, the river side) on the left, like the in-game map and the design's renders. System python3 with
Pillow only.
"""

import argparse
import json
import os

from PIL import Image, ImageDraw, ImageFont


def font(size):
    for path in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="build/review/d54")
    ap.add_argument("--out", default="docs/renders/d54/built/streams_map_built.png")
    args = ap.parse_args()
    with open(os.path.join(args.dir, "map.json")) as fh:
        meta = json.load(fh)
    img = Image.open(os.path.join(args.dir, "map.ppm")).convert("RGB")
    w, h = img.size
    head, foot = 90, 150
    sheet = Image.new("RGB", (w, h + head + foot), (248, 246, 240))
    sheet.paste(img, (0, head))
    d = ImageDraw.Draw(sheet)
    d.text((18, 14), "D54: the little streams, as built", fill=(20, 20, 20), font=font(30))
    d.text(
        (18, 54),
        f"Boot terrain sampled every {meta['res']} studs (World/WaterColumns) with the props bake on top. "
        "North up; east (+X, the river side) on the LEFT.",
        fill=(70, 70, 70),
        font=font(15),
    )
    colours = {"stream": (10, 40, 120), "pond": (10, 40, 120), "crossing": (110, 60, 20), "culvert": (60, 30, 10),
               "wall": (40, 40, 40), "river": (20, 60, 100)}
    f_big, f_small = font(17), font(12)
    for lab in meta["labels"]:
        x, y = lab["x"], lab["y"] + head
        f = f_big if lab["kind"] in ("stream", "pond", "river") else f_small
        text = lab["text"]
        bb = d.textbbox((0, 0), text, font=f)
        tw, th = bb[2] - bb[0], bb[3] - bb[1]
        tx, ty = min(max(x - tw // 2, 2), w - tw - 2), y + 6
        d.rectangle((tx - 3, ty - 2, tx + tw + 3, ty + th + 4), fill=(255, 255, 255))
        d.text((tx, ty), text, fill=colours.get(lab["kind"], (0, 0, 0)), font=f)
    # scale bar: 500 studs
    px = int(500 / meta["res"])
    y0 = head + h - 30
    d.rectangle((w - px - 40, y0 - 22, w - 20, y0 + 12), fill=(255, 255, 255))
    d.line((w - px - 30, y0, w - 30, y0), fill=(0, 0, 0), width=4)
    d.text((w - px // 2 - 70, y0 - 20), "500 studs", fill=(0, 0, 0), font=f_small)
    # compass
    d.text((w - 60, head + 10), "N ^", fill=(160, 20, 20), font=f_big)
    d.text((w - 110, head + 34), "E <   > W", fill=(60, 60, 60), font=f_small)
    legend = [
        ((46, 128, 214), "stream, pond, marsh (terrain water)"),
        ((112, 168, 210), "the Willow River; the sea"),
        ((140, 92, 46), "footbridge, plank walk (decks)"),
        ((70, 70, 74), "stepping stones, end walls, headwalls, leat walls"),
        ((104, 104, 110), "road"),
        ((120, 112, 104), "building (World/Colliders)"),
        ((128, 116, 92), "wet banks, marsh mud"),
    ]
    y = head + h + 16
    for k, (c, text) in enumerate(legend):
        x = 20 + (k % 2) * (w // 2)
        yy = y + (k // 2) * 30
        d.rectangle((x, yy, x + 34, yy + 18), fill=c)
        d.text((x + 44, yy), text, fill=(30, 30, 30), font=f_small)
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    sheet.save(args.out, optimize=True)
    print(f"d54 map: {args.out} ({sheet.size[0]} x {sheet.size[1]})")


if __name__ == "__main__":
    main()
