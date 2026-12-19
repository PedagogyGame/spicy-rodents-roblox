"""D56 probe: summarise fit.py's results: per shot, the best poses and the sink they need.
  python3 -I tools/ground/forensics/summary.py build/forensics/fits/*.json [--top 8]"""
import json
import sys

top = 8
files = [a for a in sys.argv[1:] if a.endswith(".json")]
if "--top" in sys.argv:
    top = int(sys.argv[sys.argv.index("--top") + 1])
for f in sorted(files):
    for key, rows in json.load(open(f)).items():
        r = sorted(rows.items(), key=lambda kv: -kv[1]["iou"])
        print(f"{key}  ({len(rows)} poses)")
        for n, v in r[:top]:
            print("  %-12s iou %.3f sink %5.2f | yaw %5.1f elev %5.1f dist %5.2f dx %5.1f dy %5.1f"
                  % (n, v["iou"], v["sink"], v["yaw"], v["elev"], v["dist"], v["dx"], v["dy"]))
        best = r[0][1]["iou"]
        near = [v["sink"] for _, v in r if v["iou"] >= best - 0.05]
        idle = [v for n, v in r if n.startswith("Idle@") or n.startswith("lawn#")]
        ib = max(idle, key=lambda v: v["iou"]) if idle else None
        print(f"  poses within 0.05 IoU of the best: {len(near)}, their sink {min(near):.2f}..{max(near):.2f}"
              + (f"; best standing-idle pose: iou {ib['iou']:.3f} sink {ib['sink']:.2f}" if ib else ""))
