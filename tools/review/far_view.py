#!/usr/bin/env python3
"""tools/review/far_view.py: the far view from the hot air balloon, sampled offline (D48 amendment).

Reads build/far_view/scene.json (lune run tools/review/far_view_export.luau) and checks what an eye at the balloon's
cruise height sees in every direction, with no Studio:

  raster     every backdrop triangle rasterised top-down on a CELL grid (top surface height, colour, group), the
             boot terrain and its water over it; cells nothing covers are holes
  rays       from each eye point (centre, edge midpoints and corners of the world clamp, 60/120/180 st over the
             ground) 360 degrees of azimuth and +3..-30 degrees of elevation, marched over the combined height field
  checks     void below the horizon (a ray under the horizon that meets nothing before the Atmosphere would hide
             the gap: the end of the world), holes in the ground, the flat far plain, ranges the eye sees over,
             fog cards seen from above, behind or edge-on, surfaces within ZF st of each other in different colours
             (z-fighting), the same view with the terrain beyond the streaming radius gone (streaming holes), and
             how many screen pixels each night light covers from the eyes
  output     <out>/report_<label>.json and .md, topdown_<label>.png, pano_<eye>_<label>.png (void in magenta)

Atmosphere: Roblox does not publish its haze curve; the review renders model it as exponential haze with half
contrast at 6,500 st (tools/review/views.json). A void below the horizon is flagged when the ray would reach the
ground plane nearer than R_EFF (default 20,000 st, where that haze leaves about 12% contrast); --reff changes it.

Usage (repo root): python3 tools/review/far_view.py --label after [--scene build/far_view/scene.json]
                   [--out docs/renders/far_view] [--reff 20000] [--quick]
Needs numpy and Pillow.
"""
import argparse
import json
import math
import os

import numpy as np
from PIL import Image

CELL = 40.0
ZF = 0.35
SHEET = 40.0
HOLE_R = 18000.0  # studs: how far under a surface's level a ray may already be and still meet it  # studs: two different-coloured surfaces this close fight in the depth buffer far off
HALF_HAZE = 6500.0
EL_TOP, EL_BOTTOM = 3.0, -30.0


def load(path):
    with open(path) as f:
        s = json.load(f)
    t = np.asarray(s["tris"], dtype=np.float64).reshape(-1, 11)
    s["T"] = t
    return s


# ---------------------------------------------------------------------------------------------- raster
class Field:
    def __init__(self, x0, z0, nx, nz):
        self.x0, self.z0, self.nx, self.nz = x0, z0, nx, nz
        self.top = np.full((nz, nx), -1e9, dtype=np.float32)
        self.col = np.zeros((nz, nx), dtype=np.int64)
        self.grp = np.full((nz, nx), -1, dtype=np.int16)
        self.tri = np.full((nz, nx), -1, dtype=np.int64)

    def cell(self, x, z):
        return (x - self.x0) / CELL, (z - self.z0) / CELL


def raster_tris(F, T, zfight=None):
    """Top surface of every triangle on F. With zfight (a bool array), a second pass flags up-facing triangles that
    lie within ZF of the top surface in another colour."""
    n = T.shape[0]
    A, B, C = T[:, 0:3], T[:, 3:6], T[:, 6:9]
    nrm = np.cross(B - A, C - A)
    ln = np.linalg.norm(nrm, axis=1) + 1e-12
    ny = np.abs(nrm[:, 1]) / ln
    for i in range(n):
        if ny[i] < 0.05:
            continue  # vertical faces add nothing seen from above (their edges are other faces' edges)
        a, b, c = A[i], B[i], C[i]
        xs = np.array([a[0], b[0], c[0]])
        zs = np.array([a[2], b[2], c[2]])
        i0 = int(math.floor((xs.min() - F.x0) / CELL))
        i1 = int(math.ceil((xs.max() - F.x0) / CELL))
        k0 = int(math.floor((zs.min() - F.z0) / CELL))
        k1 = int(math.ceil((zs.max() - F.z0) / CELL))
        i0, k0 = max(i0, 0), max(k0, 0)
        i1, k1 = min(i1, F.nx - 1), min(k1, F.nz - 1)
        if i1 < i0 or k1 < k0:
            continue
        gx = F.x0 + (np.arange(i0, i1 + 1) + 0.5) * CELL
        gz = F.z0 + (np.arange(k0, k1 + 1) + 0.5) * CELL
        X, Z = np.meshgrid(gx, gz)
        det = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
        if abs(det) < 1e-9:
            continue
        l1 = ((b[2] - c[2]) * (X - c[0]) + (c[0] - b[0]) * (Z - c[2])) / det
        l2 = ((c[2] - a[2]) * (X - c[0]) + (a[0] - c[0]) * (Z - c[2])) / det
        l3 = 1 - l1 - l2
        inside = (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6)
        if not inside.any():
            # smaller than a cell: splat the centroid
            cx, cz = xs.mean(), zs.mean()
            ci, ck = int((cx - F.x0) / CELL), int((cz - F.z0) / CELL)
            if 0 <= ci < F.nx and 0 <= ck < F.nz:
                y = (a[1] + b[1] + c[1]) / 3
                if zfight is None and y > F.top[ck, ci]:
                    F.top[ck, ci], F.col[ck, ci], F.grp[ck, ci] = y, int(T[i, 9]), int(T[i, 10])
                    F.tri[ck, ci] = i
            continue
        Y = l1 * a[1] + l2 * b[1] + l3 * c[1]
        sub_top = F.top[k0 : k1 + 1, i0 : i1 + 1]
        if zfight is None:
            m = inside & (Y > sub_top)
            sub_top[m] = Y[m]
            F.col[k0 : k1 + 1, i0 : i1 + 1][m] = int(T[i, 9])
            F.grp[k0 : k1 + 1, i0 : i1 + 1][m] = int(T[i, 10])
            F.tri[k0 : k1 + 1, i0 : i1 + 1][m] = i
        elif nrm[i, 1] / ln[i] > 0.3:
            sub_col = F.col[k0 : k1 + 1, i0 : i1 + 1]
            sub_tri = F.tri[k0 : k1 + 1, i0 : i1 + 1]
            strict = (l1 > 0.02) & (l2 > 0.02) & (l3 > 0.02)  # not on a shared edge
            m = strict & (Y < sub_top - 1e-3) & (Y > sub_top - ZF) & (sub_col != int(T[i, 9])) & (sub_tri >= 0)
            if m.any():
                # coplanar only: the top triangle's normal parallel to this one's (a crease between two triangles
                # of one surface overlaps by the slab thickness, which is no fight)
                un = nrm[sub_tri[m]] / ln[sub_tri[m], None]
                par = np.abs(un @ (nrm[i] / ln[i])) > 0.995
                mm = np.zeros_like(m)
                mm[m] = par
                zfight[k0 : k1 + 1, i0 : i1 + 1] |= mm


def terrain_layer(F, s, streamed_out_from=None):
    """The boot terrain over F (cell centres sampled bilinearly); with streamed_out_from=(x, z, r) the terrain and its
    water beyond r of (x, z) are left out (a client that has not streamed them in)."""
    t = s["terrain"]
    tx0, tz0, st, nx, nz = t["x0"], t["z0"], t["step"], t["nx"], t["nz"]
    H = np.asarray(t["h"], dtype=np.float32).reshape(nz, nx)
    W = np.asarray(t["water"], dtype=np.float32).reshape(nz, nx)
    i0 = max(0, int((tx0 - F.x0) / CELL))
    i1 = min(F.nx - 1, int((tx0 + (nx - 1) * st - F.x0) / CELL))
    k0 = max(0, int((tz0 - F.z0) / CELL))
    k1 = min(F.nz - 1, int((tz0 + (nz - 1) * st - F.z0) / CELL))
    gx = F.x0 + (np.arange(i0, i1 + 1) + 0.5) * CELL
    gz = F.z0 + (np.arange(k0, k1 + 1) + 0.5) * CELL
    X, Z = np.meshgrid(gx, gz)
    fi = np.clip((X - tx0) / st, 0, nx - 1.001)
    fk = np.clip((Z - tz0) / st, 0, nz - 1.001)
    ii, kk = fi.astype(int), fk.astype(int)
    u, v = fi - ii, fk - kk

    def bil(G):
        return (
            G[kk, ii] * (1 - u) * (1 - v)
            + G[kk, ii + 1] * u * (1 - v)
            + G[kk + 1, ii] * (1 - u) * v
            + G[kk + 1, ii + 1] * u * v
        )

    h = bil(H)
    w = np.minimum.reduce([W[kk, ii], W[kk, ii + 1], W[kk + 1, ii], W[kk + 1, ii + 1]])
    valid = h > -5e3
    if streamed_out_from is not None:
        ex, ez, r = streamed_out_from
        valid &= (X - ex) ** 2 + (Z - ez) ** 2 <= r * r
    surf = np.where(w > h, w, h)
    sub = F.top[k0 : k1 + 1, i0 : i1 + 1]
    m = valid & (surf >= sub - 0.0)
    sub[m] = surf[m]
    colw = np.where(w > h, 0x315C61, np.where(h < 3.2, 0xD8C9A3, 0x7A9A55))
    F.col[k0 : k1 + 1, i0 : i1 + 1][m] = colw[m]
    F.grp[k0 : k1 + 1, i0 : i1 + 1][m] = -2  # terrain
    F.tri[k0 : k1 + 1, i0 : i1 + 1][m] = -1


# ---------------------------------------------------------------------------------------------- rays
def elevations():
    return np.concatenate(
        [np.arange(EL_TOP, -3.0, -0.05), np.arange(-3.0, -10.0, -0.1), np.arange(-10.0, EL_BOTTOM - 1e-9, -0.5)]
    )


def march(F, eye, az_deg, el_deg, smax=40000.0, nsteps=700):
    """First hit along each ray: (distance or nan, cell index k*nx+i or -1, s0 = distance to y=0 for rays below the
    horizon, exitS = the last distance with ground under the ray)."""
    ex, ey, ez = eye
    s = np.geomspace(8.0, smax, nsteps)
    az = np.radians(az_deg)[:, None, None]
    el = np.radians(el_deg)[None, :, None]
    dx, dz = np.sin(az), np.cos(az)
    hit_s = np.full((len(az_deg), len(el_deg)), np.nan)
    hit_c = np.full((len(az_deg), len(el_deg)), -1, dtype=np.int64)
    chunk = 60
    tan_el = np.tan(el)
    for a0 in range(0, len(az_deg), chunk):
        sl = slice(a0, a0 + chunk)
        X = ex + dx[sl] * s[None, None, :]
        Z = ez + dz[sl] * s[None, None, :]
        ci = np.floor((X - F.x0) / CELL).astype(np.int64)
        ck = np.floor((Z - F.z0) / CELL).astype(np.int64)
        ok = (ci >= 0) & (ci < F.nx) & (ck >= 0) & (ck < F.nz)
        ci = np.clip(ci, 0, F.nx - 1)
        ck = np.clip(ck, 0, F.nz - 1)
        Hs = np.where(ok, F.top[ck, ci], -1e9)  # (a, 1, s)
        Yr = ey + tan_el * s[None, None, :]  # (1, e, s)
        # surfaces are sheets, not solids: a hit needs the ray at or under the surface here and not far under
        # its level one step before (a ray that dropped through a hole passes under the far rim of the hole)
        # (or the ground one step before, so a ray meets the side of a tree or a mountain it runs into)
        prevY = np.concatenate([np.full(Yr.shape[:2] + (1,), ey), Yr[:, :, :-1]], axis=2)
        prevH = np.concatenate([np.full(Hs.shape[:2] + (1,), -1e9), Hs[:, :, :-1]], axis=2)
        ref = np.where(prevH > -1e8, np.minimum(Hs, prevH), Hs)
        below = (Yr <= Hs) & (prevY >= ref - SHEET)  # (a, e, s)
        any_hit = below.any(axis=2)
        first = below.argmax(axis=2)
        hs = s[first]
        hit_s[sl] = np.where(any_hit, hs, np.nan)
        cidx = (ck * F.nx + ci)[:, 0, :]  # (a, s)
        hc = cidx[np.arange(cidx.shape[0])[:, None], first]
        hit_c[sl] = np.where(any_hit, hc, -1)
    with np.errstate(divide="ignore"):
        s0 = np.where(el_deg < 0, ey / np.tan(np.radians(-np.minimum(el_deg, -1e-6))), np.inf)
    return hit_s, hit_c, s0


# ---------------------------------------------------------------------------------------------- colour
def rgb_of(col):
    return np.stack([(col >> 16) & 255, (col >> 8) & 255, col & 255], axis=-1).astype(np.float32)


def shade_field(F):
    gz, gx = np.gradient(F.top.astype(np.float64), CELL)
    gx = np.nan_to_num(np.clip(gx, -5, 5))
    gz = np.nan_to_num(np.clip(gz, -5, 5))
    n = np.stack([-gx, np.ones_like(gx), -gz], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    sun = np.array([-0.835, 0.482, 0.267])  # golden afternoon (ClockTime 16)
    return np.clip(0.55 + 0.6 * (n @ sun), 0.25, 1.2).astype(np.float32)


def panorama(F, light, hit_s, hit_c, s0, el_deg, reff, haze=(178, 188, 192)):
    na, ne = hit_s.shape
    img = np.zeros((ne, na, 3), dtype=np.float32)
    # sky
    sky_hi, sky_lo = np.array([120, 160, 210.0]), np.array([205, 215, 220.0])
    t = np.clip(el_deg / 10.0, 0, 1)[:, None]
    img[:] = (sky_lo * (1 - t) + sky_hi * t)[:, None, :]
    hit = ~np.isnan(hit_s.T)
    hc = hit_c.T
    flat = F.col.reshape(-1)
    lit = light.reshape(-1)
    c = rgb_of(flat[np.where(hit, hc, 0)]) * lit[np.where(hit, hc, 0)][..., None]
    d = np.nan_to_num(hit_s.T, nan=0)
    f = (1 - np.exp(-d * math.log(2) / HALF_HAZE))[..., None] * 0.9
    c = c * (1 - f) + np.array(haze, dtype=np.float32) * f
    img[hit] = c[hit]
    void = (~hit) & (el_deg[:, None] < 0) & (s0[:, None] < reff)
    img[void] = (255, 0, 200)
    return np.clip(img, 0, 255).astype(np.uint8), void


# ---------------------------------------------------------------------------------------------- checks
def card_checks(s):
    out = {"cards": len(s["cards"]), "fromAbove": 0, "fromBehind": 0, "edgeOn": 0, "worst": []}
    seen_above = {}
    for eye in s["eyes"]:
        for c in s["cards"]:
            vx, vz = c["x"] - eye["x"], c["z"] - eye["z"]
            dist = math.hypot(vx, vz)
            if dist > 25000:
                continue
            facing = -(vx * c["nx"] + vz * c["nz"]) / dist  # > 0: the eye is on the card's front side
            down = math.degrees(math.atan2(eye["y"] - c["top"], dist))
            if facing < 0:
                out["fromBehind"] += 1
            if abs(facing) < 0.17:
                out["edgeOn"] += 1
            if down > 1.0:
                out["fromAbove"] += 1
                key = (eye["name"], c["layer"])
                seen_above[key] = max(seen_above.get(key, 0), down)
    def fade(down):  # Client/World/Sky.cardFade (CARD_FADE_FROM 0.5, CARD_FADE_OVER 3.5 degrees)
        f = min(max((down - 0.5) / 3.5, 0.0), 1.0)
        return round(f * f * (3 - 2 * f), 2)

    out["worst"] = sorted(
        [
            {"eye": k[0], "layer": k[1], "degreesAboveTop": round(v, 2), "skyFade": fade(v)}
            for k, v in seen_above.items()
        ],
        key=lambda r: -r["degreesAboveTop"],
    )[:8]
    return out


def light_checks(s):
    # pixels across at 1080 p with a 70 degree vertical field of view
    px_per_deg = 1080 / 70.0
    rows = []
    for l in s["lights"]:
        best, worst = 1e9, 0
        for eye in s["eyes"]:
            d = math.dist((eye["x"], eye["y"], eye["z"]), (l["x"], l["y"], l["z"]))
            px = math.degrees(2 * math.atan2(l["size"] / 2, d)) * px_per_deg
            best, worst = min(best, px), max(worst, px)
        rows.append(
            {"name": l["name"], "size": l["size"], "pxMin": round(best, 2), "pxMax": round(worst, 2), "glowPx": l["glowPx"]}
        )
    return rows


def save_pano(pic, el, path):
    """+3 .. -12 degrees at 0.1 degree a row (2.5 times the horizontal scale of 0.25 degree a column)."""
    want = np.arange(EL_TOP, -12.0 - 1e-9, -0.1)
    rows = np.clip(np.searchsorted(-el, -want), 0, len(el) - 1)
    Image.fromarray(pic[rows]).save(path, optimize=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scene", default="build/far_view/scene.json")
    ap.add_argument("--out", default="docs/renders/far_view")
    ap.add_argument("--label", default="after")
    ap.add_argument("--reff", type=float, default=20000.0)
    ap.add_argument("--quick", action="store_true", help="the 180 st eyes only")
    a = ap.parse_args()
    s = load(a.scene)
    T = s["T"]
    groups = s["groups"]
    ext = 40000.0
    lo, hi = -ext, ext
    n = int((hi - lo) / CELL)
    F = Field(lo, lo, n, n)
    raster_tris(F, T)
    P = Field(F.x0, F.z0, F.nx, F.nz)  # the parts alone (the streamed-out variant starts from it)
    P.top[:], P.col[:], P.grp[:] = F.top, F.col, F.grp
    terrain_layer(F, s)
    parts_top = F.top.copy()
    zf = np.zeros_like(F.top, dtype=bool)
    raster_tris(F, T, zfight=zf)
    light = shade_field(F)

    report = {"label": a.label, "parts": s["parts"], "triangles": int(T.shape[0]), "reff": a.reff, "eyes": []}
    # holes: cells with no surface inside the area the eyes can see (within reff of the clamp centre)
    cx, cz = s["centre"]
    gx = F.x0 + (np.arange(F.nx) + 0.5) * CELL
    gz = F.z0 + (np.arange(F.nz) + 0.5) * CELL
    X, Z = np.meshgrid(gx, gz)
    near = (X - cx) ** 2 + (Z - cz) ** 2 < a.reff**2
    # holes nearer than the far rim's nearest point (18 km): behind the rim nothing is drawn and nothing is seen
    holes = ((X - cx) ** 2 + (Z - cz) ** 2 < HOLE_R**2) & (F.top < -1e8)
    report["holeCellsWithin18km"] = int(holes.sum())
    farland = groups.index("FarLand") if "FarLand" in groups else -9
    report["flatFarPlainCells"] = int((near & (F.grp == farland)).sum())
    zcount = int((zf & near).sum())
    report["zfightCells"] = zcount
    if zcount:
        zz = np.argwhere(zf & near)[:6]
        report["zfightSamples"] = [
            {"x": round(float(gx[i]), 0), "z": round(float(gz[k]), 0), "y": round(float(parts_top[k, i]), 1)} for k, i in zz
        ]

    # top-down picture
    img = rgb_of(F.col) * light[..., None]
    img[F.top < -1e8] = (255, 0, 200)
    img[zf] = (255, 255, 0)
    small = Image.fromarray(np.clip(img[::-1], 0, 255).astype(np.uint8)).resize((800, 800), Image.BILINEAR)
    os.makedirs(a.out, exist_ok=True)
    small.save(os.path.join(a.out, f"topdown_{a.label}.png"), optimize=True)

    az = np.arange(0, 360, 0.25)
    el = elevations()
    below = el < 0
    rng = groups.index("Ranges") if "Ranges" in groups else -9
    pano_eyes = {"SW_300", "W_300", "NE_300", "centre_300"}
    for eye in s["eyes"]:
        if a.quick and eye["up"] < 180:
            continue
        e = (eye["x"], eye["y"], eye["z"])
        hs, hc, s0 = march(F, e, az, el)
        pic, void = panorama(F, light, hs, hc, s0, el, a.reff)
        vb = void[below]  # (e_below, az)
        per_az = vb.any(axis=0)
        # how far below the horizon the void reaches, per azimuth
        depth = np.where(void, -el[:, None], 0).max(axis=0)
        sectors = {}
        for i, name in enumerate(["N", "NE", "E", "SE", "S", "SW", "W", "NW"]):
            m = ((az - i * 45 + 22.5) % 360) < 45
            sectors[name] = round(float(depth[m].max()), 2)
        hit = ~np.isnan(hs)
        grp = F.grp.reshape(-1)[np.where(hit, hc, 0)]
        flat_share = float(((grp == farland) & hit & below[None, :]).sum()) / float(below.sum() * len(az))
        # ranges seen over: azimuths whose highest Ranges hit is below the horizon with something far behind
        seen_over = 0
        for j in range(len(az)):
            col_g = grp[j]
            col_hit = hit[j]
            rows_r = np.where(col_hit & (col_g == rng))[0]
            if len(rows_r) and el[rows_r.min()] < 0:
                k = rows_r.min() - 1
                if k >= 0 and ((not col_hit[k] and el[k] < 0 and s0[k] < a.reff) or (col_hit[k] and col_g[k] == farland)):
                    seen_over += 1  # over the range onto the flat far plain or the end of the world
        # where the land or sea meets the sky toward the rising and the setting sun (azimuths 74.5 and 285.5 degrees:
        # World/Backdrop's measured sun at ClockTime 6 and 18): the sky's horizon glow sits at 0 degrees
        skyline = {}
        for tag, saz in (("sunrise", 74.5), ("sunset", 285.5)):
            j = int(round(saz / 0.25)) % len(az)
            rows_hit = np.where(hit[j])[0]
            skyline[tag] = round(float(el[rows_hit.min()]), 2) if len(rows_hit) else None
        row = {
            "eye": eye["name"],
            "skylineDegrees": skyline,
            "y": eye["y"],
            "voidAzimuths": int(per_az.sum()),
            "voidPixelShareBelowHorizon": round(float(vb.mean()), 5),
            "voidDegreesBelowHorizonBySector": sectors,
            "flatPlainShare": round(flat_share, 4),
            "rangesSeenOverAzimuths": seen_over,
        }
        # the same eye with the terrain beyond the streaming radius gone
        if eye["up"] >= 120:
            G = Field(F.x0, F.z0, F.nx, F.nz)
            G.top[:], G.col[:], G.grp[:] = P.top, P.col, P.grp
            terrain_layer(G, s, streamed_out_from=(eye["x"], eye["z"], s["streamingRadius"]))
            hs2, hc2, _ = march(G, e, az, el)
            sv = np.isnan(hs2) & below[None, :] & (s0[None, :] < a.reff) & ~void.T  # new void only
            row["streamedOutVoidShare"] = round(float(sv.sum()) / float(below.sum() * len(az)), 5)
            row["streamedOutVoidAzimuths"] = int(sv.any(axis=1).sum())
            row["streamedOutVoidDeepestDegrees"] = round(float(np.where(sv, -el[None, :], 0).max()), 2)
            if eye["name"] in pano_eyes:
                pic2, _ = panorama(G, shade_field(G), hs2, hc2, s0, el, a.reff)
                save_pano(pic2, el, os.path.join(a.out, f"pano_{eye['name']}_streamed_{a.label}.png"))
        report["eyes"].append(row)
        if eye["name"] in pano_eyes:
            save_pano(pic, el, os.path.join(a.out, f"pano_{eye['name']}_{a.label}.png"))
        print(f"  {eye['name']}: void azimuths {row['voidAzimuths']}, flat {row['flatPlainShare']}, over {seen_over}")
    # true-aspect windows (0.075 degree a pixel both ways) toward the far country, the coast and the sunset
    sunset_az = math.degrees(math.atan2(s["sunset"][0], s["sunset"][1])) % 360
    windows = [("W_300", 270, "west"), ("NE_300", 90, "east"), ("SW_300", 225, "southwest"), ("centre_300", sunset_az, "sunset")]
    by_name = {e["name"]: e for e in s["eyes"]}
    for name, centre_az, tag in windows:
        eye = by_name[name]
        waz = np.arange(centre_az - 45, centre_az + 45, 0.075) % 360
        wel = np.arange(2.0, -10.0, -0.075)
        hs, hc, s0 = march(F, (eye["x"], eye["y"], eye["z"]), waz, wel)
        pic, _ = panorama(F, light, hs, hc, s0, wel, a.reff)
        Image.fromarray(pic).save(os.path.join(a.out, f"view_{tag}_{a.label}.png"), optimize=True)
    report["cards"] = card_checks(s)
    report["lights"] = light_checks(s)
    with open(os.path.join(a.out, f"report_{a.label}.json"), "w") as f:
        json.dump(report, f, indent=1)
    print(
        f"far_view {a.label}: holes {report['holeCellsWithin18km']} cells, zfight {zcount}, "
        f"flat plain {report['flatFarPlainCells']} cells -> {a.out}"
    )


if __name__ == "__main__":
    main()
