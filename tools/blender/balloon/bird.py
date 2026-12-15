"""One small bird for the balloon's flocks (D48): body, wing_l, wing_r. numpy only.

Roblox axes, studs, relative to the body centre, +Z forward (the beak), +Y up; wing_l is the bird's left wing (+X
when it faces +Z). Wingspan 2.5 studs (tip to tip, wings level). Each wing is modelled level, rooted at its hinge
(HINGE_L / HINGE_R): code flaps it by turning the part about the hinge round the body's forward axis (Z).
Dark grey-brown, a lighter belly and underwing, darker primaries; no green.
"""
import math

import numpy as np

import geom as G
import maps as T

SPAN_TIP = 1.25  # |x| of a wing tip
HINGE_L = (0.11, 0.06, 0.05)
HINGE_R = (-0.11, 0.06, 0.05)


def build_body():
    m = G.Mesh()
    prof = [(0.0, -0.36), (0.07, -0.33), (0.12, -0.22), (0.16, -0.07), (0.17, 0.03), (0.15, 0.14), (0.105, 0.21),
            (0.11, 0.27), (0.105, 0.34), (0.08, 0.40), (0.045, 0.44), (0.028, 0.46), (0.0, 0.57)]
    z0, z1 = prof[0][1], prof[-1][1]
    a0, a1 = T.BIRD_BODY

    def uv(i, j, sf, a):
        return (a0 + (a1 - a0) * (0.02 + 0.96 * j / 10), (prof[i][1] - z0) / (z1 - z0))

    V, F, UV, N = G.lathe(prof, 10, uv=uv, axis="z", ang0=0.0, radial=lambda i, a: 1 - 0.14 * math.cos(a) ** 2)
    z = V[:, 2]
    # the head rides higher than the body's axis, the belly hangs a little
    lift = 0.05 * np.clip((z - 0.12) / 0.15, 0, 1)
    V[:, 1] += lift - 0.02 * np.clip(-V[:, 1] / 0.17, 0, 1) * np.clip(1 - np.abs(z) / 0.3, 0, 1)
    N = G.smooth_normals(V, F)
    rel = V - np.stack([np.zeros(len(V)), lift, z], 1)
    N = np.where((np.einsum("ij,ij->i", N, rel) < 0)[:, None], -N, N)
    G.add(m, V, F, UV, N)
    # the tail: a thin fan, slightly raised
    w0, w1, th = 0.05, 0.14, 0.012
    pts = [(-w0, 0.02, -0.28), (w0, 0.02, -0.28), (w1, 0.05, -0.66), (-w1, 0.05, -0.66)]
    top = np.array(pts) + [0, th, 0]
    bot = np.array(pts) - [0, th, 0]
    tuv = [(a0 + 0.125, 0.02), (a0 + 0.13, 0.02), (a0 + 0.13, 0.0), (a0 + 0.125, 0.0)]
    G.add(m, top, np.array([(0, 1, 2), (0, 2, 3)]), tuv, np.tile([0, 1.0, 0], (4, 1)))
    G.add(m, bot, np.array([(0, 1, 2), (0, 2, 3)]), tuv, np.tile([0, -1.0, 0], (4, 1)))
    return m


def build_wing(side):
    """side +1: the left wing (+X), -1: the right."""
    m = G.Mesh()
    hx, hy, hz = HINGE_L
    ns, nc = 9, 4
    a0, a1 = T.BIRD_WING
    b0, b1 = T.BIRD_UNDER
    top, bot, uvt, uvb = [], [], [], []
    for i in range(ns):
        p = i / (ns - 1)
        x = hx - 0.02 + (SPAN_TIP - hx + 0.02) * p
        le = hz + 0.1 - 0.24 * p ** 1.6
        chord = 0.36 * (1 - 0.3 * p) * max(1 - p ** 6, 0.0) ** 0.5 + 0.03
        if p > 0.65:
            chord -= 0.04 * abs(math.sin(5.5 * math.pi * p))  # the primaries' fingers
        for j in range(nc):
            q = j / (nc - 1)  # 0 trailing edge .. 1 leading edge
            z = le - chord * (1 - q)
            y = hy + 0.07 * p + 0.035 * math.sin(math.pi * q) * (1 - 0.5 * p) - 0.03 * p * p
            th = 0.028 * (1 - 0.8 * p) * math.sin(math.pi * q)
            top.append((x * side, y + th, z))
            bot.append((x * side, y - th * 0.6, z))
            uvt.append((a0 + (a1 - a0) * (0.02 + 0.96 * p), 0.02 + 0.96 * q))
            uvb.append((b0 + (b1 - b0) * (0.02 + 0.96 * p), 0.02 + 0.96 * q))
    top, bot = np.array(top), np.array(bot)
    F = G.grid_faces(ns, nc)
    nt = G.smooth_normals(top, F)
    nt = np.where((nt[:, 1] < 0)[:, None], -nt, nt)
    nb = G.smooth_normals(bot, F)
    nb = np.where((nb[:, 1] > 0)[:, None], -nb, nb)
    G.add(m, top, F, uvt, nt)
    G.add(m, bot, F, uvb, nb)
    return m


PIECES = [
    ("body", "Bird", "SmoothPlastic", (70, 63, 58), "none"),
    ("wing_l", "Bird", "SmoothPlastic", (60, 54, 50), "none"),
    ("wing_r", "Bird", "SmoothPlastic", (60, 54, 50), "none"),
]


def build_all():
    return {"body": build_body(), "wing_l": build_wing(1), "wing_r": build_wing(-1)}
