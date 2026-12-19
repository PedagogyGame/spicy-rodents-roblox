"""D56 probe: draw a fit (fit.py) over its screenshot: the screenshot's body mask in cyan, the fitted silhouette's
outline in red, the plane's line at the body in yellow.
  python3 -I tools/ground/forensics/overlay.py --poses build/forensics/poses.npz --shots DIR --fit build/forensics/fit.json \
      --key owner_7 --pose Idle@1 --out x.png [--sink 0]   (--sink: draw at this sink instead of the fitted one)
"""
import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fit  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("--poses", required=True)
ap.add_argument("--shots", required=True)
ap.add_argument("--fit", required=True)
ap.add_argument("--key", required=True)
ap.add_argument("--pose", required=True)
ap.add_argument("--out", required=True)
ap.add_argument("--sink", type=float, default=None)
ap.add_argument("--scale", type=int, default=4)
a = ap.parse_args()
shot = a.key.split("/")[0]
row = json.load(open(a.fit))[a.key][a.pose]
roi = fit.ROI[shot]
P = fit.solid(np.load(a.poses), a.pose)
params = [math.radians(row["yaw"]), math.radians(row["elev"]), row["dist"], row["dx"], row["dy"]]
sink = row["sink"] if a.sink is None else a.sink
img = Image.open(os.path.join(a.shots, f"{shot}.webp")).convert("RGB").crop(roi)
obs = fit.mask(shot, img)
m, _ = fit.silhouette(P, sink, params, roi, 1)
edge = m & ~(np.roll(m, 1, 0) & np.roll(m, -1, 0) & np.roll(m, 1, 1) & np.roll(m, -1, 1))
vis = np.asarray(img).astype(np.float64)
vis[obs] = vis[obs] * 0.55 + np.array([0, 200, 220]) * 0.45
vis[edge] = (255, 30, 30)
s = a.scale
Image.fromarray(vis.astype(np.uint8)).resize((vis.shape[1] * s, vis.shape[0] * s), Image.NEAREST).save(a.out)
print(a.key, a.pose, "sink", sink, row)
