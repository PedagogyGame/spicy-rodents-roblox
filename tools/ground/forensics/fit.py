"""D56 probe (screenshot forensics): fit the game's camera and the body's sink to the owner's screenshots.

  python3 -I tools/ground/forensics/fit.py --poses build/forensics/poses.npz --shots <dir with owner_N.webp> \
      --out build/forensics/fit.json [--only owner_7,owner_9] [--poses-only Idle@1,lawn#132]

The game's orbit camera (Client/Camera/CameraRig.orbit) looks straight at its focus, which is the root plus `lift`
(0.6 x the body's bounding-box height: 1.377 for the hero rodent, whose box takes in the 2-stud SkinRoot block at
the feet), so the focus is the middle of the picture; the field of view is 70 degrees vertical. For each shot and
each candidate pose (pose_dump.py) the camera's heading, elevation and distance and the height `sink` of an opaque
ground plane in the model's frame (0: the plane at the soles, as the game means it; 0.5: half a stud of the body
under it) are searched for the drawn silhouette (the mesh's points above the plane, splatted) that best overlaps
the body's silhouette in the screenshot (a colour mask: tools/ground/forensics/seg in the scratch notes). With
--free-centre the picture's middle may also move (the focus not where the camera rule says): a check that the sink
does not come only from that rule.
Numpy + Pillow only.
"""
import argparse
import json
import math
import os

import numpy as np

W, H, TOP = 2000, 1299, 44  # the screenshots: a 44-px black bar over the game's view
VIEW_H = H - TOP
CX, CY = W / 2, TOP + VIEW_H / 2
F = (VIEW_H / 2) / math.tan(math.radians(35))
HIP = 0.9
LIFT = 1.377

ROI = {
    "owner_5": (860, 680, 1110, 790),
    "owner_7": (870, 700, 1090, 785),
    "owner_8": (870, 700, 1090, 785),
    "owner_13": (935, 820, 1145, 960),
    "owner_14": (900, 650, 1060, 800),
    "owner_6": (880, 660, 1080, 740),
    "owner_9": (660, 760, 1220, 1090),
}
# the camera's elevation over the focus (degrees), read off the horizon (the camera looks at the focus, so the
# horizon is F tan(elev) above the middle of the view), with how far it may be off; and a starting distance (studs)
# off the body's size. owner_6 shows no horizon (only lawn up to the top of the view: over 35 degrees).
START = {
    "owner_5": (17.7, 3, 12), "owner_7": (-4.4, 2.5, 14), "owner_8": (2.0, 2.5, 14), "owner_13": (-15.0, 3, 5),
    "owner_14": (30.0, 4, 12), "owner_6": (60.0, 25, 12), "owner_9": (8.4, 3, 5.5),
}


def mask(name, img):
    a = np.asarray(img).astype(np.int32)
    R, G, B = a[..., 0], a[..., 1], a[..., 2]
    br = (R + G + B) / 3
    if name == "owner_9":
        return ((R - B > 12) & (br < 150)) | ((br < 70) & (R >= B))
    redish = (R - G > 18) & (R > B + 10) & (br < 175)
    dark = (br < 75) & (R >= G - 4) & (R >= B - 4)
    m = redish | dark
    if name == "owner_13":
        # the brown fence behind: keep only what is joined to the body below the fence's top rail
        a2 = a.astype(np.float64)
        sat = a2.max(-1) - a2.min(-1)
        m &= (sat > 40) | (br < 60)
    return m


def camera(yaw, elev, dist, lift):
    focus = np.array([0.0, HIP + lift, 0.0])
    eye = focus + dist * np.array([math.sin(yaw) * math.cos(elev), math.sin(elev), math.cos(yaw) * math.cos(elev)])
    fwd = focus - eye
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0.0, 1.0, 0.0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    return eye, fwd, right, up


def project(P, yaw, elev, dist, lift=LIFT, dx=0.0, dy=0.0):
    eye, fwd, right, up = camera(yaw, elev, dist, lift)
    d = P - eye
    z = d @ fwd
    return CX + dx + F * (d @ right) / z, CY + dy - F * (d @ up) / z, eye


def silhouette(P, sink, params, roi, splat):
    x0, y0, x1, y1 = roi
    yaw, elev, dist = params[:3]
    dx, dy = (params[3], params[4]) if len(params) > 3 else (0.0, 0.0)
    u, v, eye = project(P, yaw, elev, dist, LIFT, dx, dy)
    keep = P[:, 1] > sink
    if eye[1] <= sink:  # a camera under the plane sees nothing of the lawn's top
        keep &= False
    m = np.zeros((y1 - y0, x1 - x0), dtype=bool)
    iu = np.round(u[keep] - x0).astype(int)
    iv = np.round(v[keep] - y0).astype(int)
    ok = (iu >= 0) & (iu < x1 - x0) & (iv >= 0) & (iv < y1 - y0)
    m[iv[ok], iu[ok]] = True
    # the mesh's points are about 0.03 studs apart: fill the gaps between them at this distance
    for _ in range(splat + max(0, round(F * 0.022 / dist) - 1)):
        g = m.copy()
        g[1:, :] |= m[:-1, :]
        g[:-1, :] |= m[1:, :]
        g[:, 1:] |= m[:, :-1]
        g[:, :-1] |= m[:, 1:]
        m = g
    return m, int((~ok).sum())


def score(obs, P, sink, params, roi, splat):
    m, out = silhouette(P, sink, params, roi, splat)
    inter = (m & obs).sum()
    union = (m | obs).sum() + out  # points off the ROI count against
    return inter / max(union, 1)


def search(obs, P, roi, start, splat, free, rng, sinks=None):
    best = (-1.0, None, None)
    e0, etol, d0 = start
    elo, ehi = math.radians(e0 - etol), math.radians(e0 + etol)
    yaws = np.radians(np.arange(0, 360, 10))
    elevs = np.linspace(elo, ehi, 5 if etol < 10 else 11)
    dists = d0 * np.exp(np.linspace(-0.7, 0.7, 11))
    sinks = np.linspace(0, 1.0, 11) if sinks is None else np.asarray(sinks)
    Ps = P[rng.choice(len(P), min(len(P), 2500), replace=False)]
    for yw in yaws:
        for el in elevs:
            for di in dists:
                for s in sinks:
                    sc = score(obs, Ps, s, (yw, el, di), roi, splat + 1 + round(F * 0.02 / di))
                    if sc > best[0]:
                        best = (sc, [yw, el, di] + ([0.0, 0.0] if free else []), s)
    # refine: shrinking random steps on every parameter (the sink too unless it was fixed)
    _, x, s = best
    x = list(x)
    sc = score(obs, P, s, x, roi, splat)  # the grid's score was on fewer points, splatted wider
    steps = [math.radians(8), math.radians(3), 0.08, 6.0, 6.0]
    fixed_s = len(sinks) == 1
    for it in range(500):
        k = 1.0 - it / 520
        cand = [x[i] + rng.normal() * steps[i] * k * (1.0 if i != 2 else x[2]) for i in range(len(x))]
        cand[1] = min(max(cand[1], elo), ehi)
        cs = s if fixed_s else max(-0.2, s + rng.normal() * 0.08 * k)
        c = score(obs, P, cs, cand, roi, splat)
        if c > sc:
            sc, x, s = c, cand, cs
    return sc, x, s


def solid(data, name):
    """The pose's opaque regions' points (Body, Pattern, Eyes): the fur cards are mostly alpha and stand off it."""
    return data["p:" + name].astype(np.float64)[data["regions"] <= 2]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--poses", required=True)
    ap.add_argument("--shots", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", default="")
    ap.add_argument("--poses-only", default="")
    ap.add_argument("--free-centre", action="store_true")
    ap.add_argument("--sink", type=float, default=None, help="hold the sink at this height instead of fitting it")
    a = ap.parse_args()
    from PIL import Image  # (here: render_fit.py imports this module inside Blender, which has no Pillow)

    data = np.load(a.poses)
    names = [str(n) for n in data["names"]]
    if a.poses_only:
        want = a.poses_only.split(",")
        names = [n for n in names if n in want or any(n.startswith(w.rstrip("*")) and w.endswith("*") for w in want)]
    shots = [s for s in (a.only.split(",") if a.only else ROI)]
    result = json.load(open(a.out)) if os.path.exists(a.out) else {}
    rng = np.random.default_rng(56)
    for shot in shots:
        roi = ROI[shot]
        img = Image.open(os.path.join(a.shots, f"{shot}.webp")).convert("RGB").crop(roi)
        obs = mask(shot, img)
        splat = 1
        rows = result.setdefault(shot + ("/free" if a.free_centre else "") + ("" if a.sink is None else f"/sink{a.sink}"), {})
        for n in names:
            P = solid(data, n)
            sc, x, s = search(obs, P, roi, START[shot], splat, a.free_centre, rng,
                              None if a.sink is None else [a.sink])
            rows[n] = {"iou": round(float(sc), 4), "yaw": round(math.degrees(x[0]) % 360, 1),
                       "elev": round(math.degrees(x[1]), 1), "dist": round(x[2], 2), "sink": round(float(s), 3),
                       "dx": round(x[3], 1) if len(x) > 3 else 0, "dy": round(x[4], 1) if len(x) > 3 else 0}
            print(shot, n, rows[n], flush=True)
        json.dump(result, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()
