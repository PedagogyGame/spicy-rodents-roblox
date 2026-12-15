"""The D48 contact sheet: every turntable frame and still in docs/renders/balloon/ on one page (system Python, Pillow).

  python3 -I tools/blender/balloon/sheet.py [--thumb 180]

Writes docs/renders/balloon/contact_sheet.png: a row per asset's turntable (balloon, wild_a, wild_b, bird), then the
stills, each labelled.
"""
import argparse
import glob
import os

from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
DIR = os.path.join(ROOT, "docs", "renders", "balloon")
STILLS = ["balloon_basket", "balloon_basket_front", "balloon_lookup", "balloon_burn", "wild_a_foot", "wild_b_foot",
          "bird_flap", "lineup"]


def fit(im, h):
    w = max(1, round(im.width * h / im.height))
    return im.convert("RGB").resize((w, h), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--thumb", type=int, default=180)
    a = ap.parse_args()
    h = a.thumb
    rows = []
    for asset in ("balloon", "wild_a", "wild_b", "bird"):
        files = sorted(glob.glob(os.path.join(DIR, f"{asset}_tt_*.png")))
        if files:
            rows.append((f"{asset} turntable", [fit(Image.open(f), h) for f in files]))
    stills = [(s, fit(Image.open(os.path.join(DIR, f"{s}.png")), h)) for s in STILLS if os.path.exists(os.path.join(DIR, f"{s}.png"))]
    for k in range(0, len(stills), 5):
        chunk = stills[k:k + 5]
        rows.append((", ".join(n for n, _ in chunk), [im for _, im in chunk]))
    pad, label = 6, 18
    width = max(sum(im.width for im in ims) + pad * (len(ims) + 1) for _, ims in rows)
    height = sum(h + label + pad for _ in rows) + pad
    sheet = Image.new("RGB", (width, height), (28, 30, 34))
    d = ImageDraw.Draw(sheet)
    y = pad
    for title, ims in rows:
        d.text((pad, y), title, fill=(220, 220, 220))
        x = pad
        for im in ims:
            sheet.paste(im, (x, y + label))
            x += im.width + pad
        y += h + label + pad
    out = os.path.join(DIR, "contact_sheet.png")
    # a 256-colour palette keeps the sheet small in the repo (the frames beside it are full colour)
    sheet.quantize(256, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG).save(out, optimize=True)
    print(f"wrote {os.path.relpath(out, ROOT)} ({sheet.width} x {sheet.height})")


if __name__ == "__main__":
    main()
