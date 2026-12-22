"""Before/after pictures of a few trees for the D56 tree fit and the D57 spread (PIL only).

  lune run tools/review/tree_fit_dump.luau build/review/fit_after.json 900 845 ...   (and the same at the base commit)
  python3 -I tools/review/tree_fit_render.py BEFORE.json AFTER.json OUTDIR

Per tree one PNG: two side views (looking along -Z and along -X) for before and after, the drawn wood (tests/lib/TreeFit's
tubes: trunk, boughs, leader, roots, side branches) in bark colours, every walk's drawn feet (where SquirrelVisual draws
the squirrel's feet) green where it stands on its own bark, red where its body is in other wood past the fork, orange
where it is drawn in wood at the fork, the climb's paws round the trunk as small blue dots and the knot-holes as dark
rings (red when off the bark), where each bough's walk leaves the trunk (its fork) as white dots. Orthographic, the same scale and frame before and after.
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 760, 760
BG = (238, 236, 228)
WOOD = {"trunk": (120, 94, 70), "leader": (120, 94, 70), "root": (110, 86, 64), "side": (160, 140, 118),
        "spur": (150, 120, 90)}
WOOD_DEFAULT = (140, 112, 84)


def font(size):
    for p in ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/dejavu/DejaVuSans.ttf"):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def bounds(trees):
    xs, ys, zs = [], [], []
    for t in trees:
        for s in t["wood"]:
            xs += [s[0], s[3]]
            ys += [s[1], s[4]]
            zs += [s[2], s[5]]
    return min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)


def panel(t, axis, box, title):
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    x0, x1, y0, y1, z0, z1 = box
    h0, h1 = (x0, x1) if axis == "z" else (z0, z1)
    span = max(h1 - h0, y1 - y0) * 1.08
    sc = (W - 40) / span
    ch, cy = (h0 + h1) / 2, (y0 + y1) / 2

    def P(p):
        hx = p[0] if axis == "z" else p[2]
        return (W / 2 + (hx - ch) * sc, H / 2 - (p[1] - cy) * sc + 10)

    # wood, far to near (painter's order by depth)
    def depth(s):
        return -((s[2] + s[5]) / 2 if axis == "z" else (s[0] + s[3]) / 2)

    for s in sorted(t["wood"], key=depth):
        a, b = P(s[0:3]), P(s[3:6])
        r = max(1, (s[6] + s[7]) * sc)
        col = WOOD.get(s[8], WOOD_DEFAULT)
        d.line([a, b], fill=col, width=int(r))
        for q, rr in ((a, s[6] * sc), (b, s[7] * sc)):
            d.ellipse([q[0] - rr, q[1] - rr, q[0] + rr, q[1] + rr], fill=col)
    for line in t["paws"]:
        for p in line:
            q = P(p)
            d.ellipse([q[0] - 1.5, q[1] - 1.5, q[0] + 1.5, q[1] + 1.5], fill=(60, 110, 200))
    for w in t["walks"]:
        pts = w["pts"]
        for a, b in zip(pts[:-1], pts[1:]):
            col = (40, 160, 60)
            if b[3] == 1 and w["fork"] > 0.5:
                col = (240, 140, 20)
            if b[3] == 0 and w["deep"] > 0.5:
                col = (220, 40, 40)
            d.line([P(a), P(b)], fill=col, width=3)
    # where each walk leaves the trunk (its fork, on the trunk's axis): white dots, D57
    for w in t["walks"]:
        if w.get("start") and not w.get("nook"):
            q = P(w["start"])
            d.ellipse([q[0] - 5, q[1] - 5, q[0] + 5, q[1] + 5], fill=(255, 255, 255), outline=(20, 20, 20), width=2)
    for hle in t["holes"]:
        q = P(hle)
        col = (200, 30, 30) if hle[3] > 0.3 else (30, 22, 16)
        d.ellipse([q[0] - 5, q[1] - 5, q[0] + 5, q[1] + 5], outline=col, width=3)
    f = font(16)
    d.text((10, 8), title, fill=(30, 30, 30), font=f)
    return img


def summary(t):
    fork = sum(1 for w in t["walks"] if w["fork"] > 0.5)
    deep = sum(1 for w in t["walks"] if w["deep"] > 0.5)
    up = sum(1 for w in t["walks"] if w["upright"] >= 12)
    float_ = sum(1 for h in t["holes"] if h[3] > 0.3)
    boughs = sum(1 for w in t["walks"] if not w.get("nook"))
    return (f"boughs {boughs}  most leaving at one spot {t.get('fan', '?')}  in wood at fork {fork}  in wood {deep}  upright>=12st {up}  "
            f"crossings {t['crossings']}  holes off bark {float_}  score {t['score']}")


def main():
    before = {t["trunk"]: t for t in json.load(open(sys.argv[1]))["trees"]}
    after = {t["trunk"]: t for t in json.load(open(sys.argv[2]))["trees"]}
    out = sys.argv[3]
    os.makedirs(out, exist_ok=True)
    f = font(18)
    for trunk, a in after.items():
        b = before.get(trunk)
        if b is None:
            continue
        box = bounds([a, b])
        sheet = Image.new("RGB", (2 * W, 2 * H + 120), (250, 250, 248))
        for col, (t, tag) in enumerate(((b, "before"), (a, "after"))):
            for row, axis in enumerate(("z", "x")):
                view = "looking along -Z" if axis == "z" else "looking along -X"
                sheet.paste(panel(t, axis, box, f"{tag}: {view}"), (col * W, row * H))
        d = ImageDraw.Draw(sheet)
        name = f"{a['label']}" + (f" ({a['hollow']})" if a.get("hollow") else "") + f"  trunk {trunk}  art {a.get('art')}"
        d.text((12, 2 * H + 8), name, fill=(20, 20, 20), font=f)
        d.text((12, 2 * H + 36), "before: " + summary(b), fill=(20, 20, 20), font=f)
        d.text((12, 2 * H + 64), "after:  " + summary(a), fill=(20, 20, 20), font=f)
        d.text((12, 2 * H + 92), "green feet on own bark, orange in wood at the fork, red in other wood; blue the climb's paws; "
               "rings the knot-holes (red: off the bark); white dots where each bough's walk leaves the trunk", fill=(90, 90, 90), font=font(14))
        slug = a["label"].lower().replace(" ", "_")
        p = os.path.join(out, f"{slug}_{trunk}.png")
        sheet.save(p, optimize=True)
        print(p)


if __name__ == "__main__":
    main()
