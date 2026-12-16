"""The D48 hot air balloon: geometry in Roblox axes, studs, relative to the basket floor centre (Y up, +Z the basket's
front, where the boarding gap is). numpy only; build.py makes the Blender objects.

  the envelope   a natural-shape teardrop of 16 gores (each bulging between its load tapes), widest 2 x EQ_R at
                 EQ_Y, the mouth at MOUTH_Y, the crown ring and parachute cap on top (CAP_TOP); an inside shell
                 (envelope_inner) so riders looking up through the mouth see the gores, not the sky
  the skirt      the scoop hanging round the mouth, folded, longer at the back, two-sided
  the cables     16 flying wires from the load tapes at the mouth to four karabiners on the load frame
  the burner     a square load frame, a twin burner (two coil cans, jets, blast valves, levers, pilot lights), hoses
                 down to the tanks, sockets for the uprights
  the flame      two tongues from the jets up into the mouth (a separate piece: the ride shows it during burns)
  the basket     woven walls with a slight belly, a woven floor, a low boarding gap in the front wall
  the rim        the leather-padded rim (down and round the boarding gap), padded uprights to the frame, a leather
                 bumper round the foot, two skids underneath
  the tanks      two fuel cylinders in the back corners
  the sandbags   six sacks hung over the rim and eight rope handles round the outside
"""
import math

import numpy as np

import geom as G
import maps as T

# ---- dimensions (studs) ---------------------------------------------------------------------------------------------
MOUTH_Y, MOUTH_R = 10.6, 2.55
EQ_Y, EQ_R = 23.0, 11.8
CROWN_Y, RING_R = 33.7, 1.3
CAP_TOP = 34.0
SKIRT_BOTTOM = 9.1
FRAME_Y, FRAME_H = 7.3, 2.1  # load frame plane, half size
BASKET_TOP, BASKET_BOT = 3.45, -0.35  # wall top (the rim sits on it), underside
BASKET_A_TOP, BASKET_A_BOT = 3.2, 3.05  # outer half size at the top and the foot
CORNER_R = 0.75
WALL = 0.22
DOOR_HW, DOOR_TOP = 1.0, 1.05  # the boarding gap in the front (+Z) wall: half width, sill height
SKID_BOTTOM = -0.67
BURNER_X = 0.58  # the two coil cans' centres (+/- X)
BURNER_TOP = 8.1
TANK_XZ, TANK_R = 2.15, 0.48  # tanks in the back corners (+/- X, -Z)

# sockets: pos (floor centre frame), yaw in degrees: CFrame.new(pos) * CFrame.Angles(0, rad(yaw), 0)
SOCKETS = {
    "pilot": {"pos": [0.0, 0.0, -1.85], "yaw": 180.0},
    # (an R15 townsperson is 2.49 wide at the arms: the front pair 2.9 apart, the side pair clear of their backs; the
    # D48 ride review's V1, tests/unit/balloon_places.spec)
    "riders": [
        {"pos": [-1.6, 0.0, 0.0], "yaw": 90.0},
        {"pos": [1.6, 0.0, 0.0], "yaw": -90.0},
        {"pos": [-1.45, 0.0, 2.05], "yaw": 180.0},
        {"pos": [1.45, 0.0, 2.05], "yaw": 180.0},
    ],
    "burner": {"pos": [0.0, BURNER_TOP, 0.0]},
}


# ---- the envelope ---------------------------------------------------------------------------------------------------

def envelope_profile(n):
    """(r, y, s) of n rings from the mouth (s = 0) to the crown ring (s = 1), evenly spaced along the meridian, and the
    arc fraction of the equator."""
    t = np.linspace(0, 1, 400)
    lo_y = MOUTH_Y + (EQ_Y - MOUTH_Y) * t
    lo_r = MOUTH_R + (EQ_R - MOUTH_R) * np.sin(t * math.pi / 2) ** 1.1
    phi_max = math.acos(RING_R / EQ_R)
    hup = (CROWN_Y - EQ_Y) / math.sin(phi_max)
    p = np.linspace(0, phi_max, 400)[1:]
    up_r = EQ_R * np.cos(p)
    up_y = EQ_Y + hup * np.sin(p)
    R = np.concatenate([lo_r, up_r])
    Y = np.concatenate([lo_y, up_y])
    P = np.stack([R, Y], 1)
    s = G.arclen(P)
    s_eq = s[len(lo_r) - 1] / s[-1]
    s = s / s[-1]
    q = np.linspace(0, 1, n)
    return np.interp(q, s, R), np.interp(q, s, Y), q, s_eq


def envelope_r_at(y):
    r, Y, _s, _ = envelope_profile(400)
    return float(np.interp(y, Y, r))


def build_envelope(rings=44, per_gore=4):
    m = G.Mesh()
    r, y, s, s_eq = envelope_profile(rings)
    bulge = 0.032 * np.sin(math.pi * s) ** 0.7
    for g in range(T.GORES):
        cols = per_gore + 1
        V, UV = [], []
        for i in range(rings):
            for c in range(cols):
                f = c / per_gore
                th = (g + f) / T.GORES * G.TAU
                rr = r[i] * (1 + bulge[i] * math.sin(math.pi * f))
                V.append((rr * math.cos(th), y[i], rr * math.sin(th)))
                UV.append(((g + f) / T.GORES, float(T.env_v(s[i]))))
        V = np.array(V)
        F = G.grid_faces(rings, cols)
        N = G.smooth_normals(V, F)
        out = V.copy()
        out[:, 1] = 0
        N = np.where((np.einsum("ij,ij->i", N, out) < 0)[:, None], -N, N)
        G.add(m, V, F, UV, N)
    # the mouth's hem (throat colour), the crown ring (steel) and the parachute cap
    throat_uv = (0.5 / T.GORES, float(T.env_v(0.03)))
    V, F, UV, N = G.torus((0, MOUTH_Y, 0), MOUTH_R + 0.02, 0.085, 32, 5)
    UV[:] = throat_uv
    G.add(m, V, F, UV, N)
    V, F, UV, N = G.torus((0, CROWN_Y + 0.02, 0), RING_R + 0.02, 0.13, 24, 6, u0=0.05, u_w=0.4, v_tile=300.0)
    UV[:, 1] = T.TOP_V + 0.01 + UV[:, 1] % 0.03
    G.add(m, V, F, UV, N)
    prof = [(RING_R + 0.12, CROWN_Y - 0.06), (1.05, CROWN_Y + 0.17), (0.55, CROWN_Y + 0.27), (0.0, CAP_TOP)]
    V, F, UV, N = G.lathe(prof, 24, uv=lambda i, j, sf, a: (T.METAL_U + 0.5 * j / 24, T.TOP_V + 0.005 + 0.04 * (1 - sf)))
    G.add(m, V, F, UV, N)
    return m, s_eq


def build_envelope_inner(rings=22, sides=32):
    """The inside of the gores (faces inward), a little inside the outer skin, so the envelope is not hollow-looking
    from the basket."""
    m = G.Mesh()
    r, y, s, _ = envelope_profile(rings)
    prof = np.stack([r * 0.985, y], 1)
    V, F, UV, N = G.lathe(prof, sides, uv=lambda i, j, sf, a: (j / sides, float(T.env_v(s[i]))))
    G.add(m, V, F, UV, N, flip=True)
    # close the top from the inside (under the cap)
    V, F, UV, N = G.lathe([(r[-1] * 0.985 + 0.05, y[-1] - 0.02), (0.0, y[-1] + 0.1)], 16,
                          uv=lambda i, j, sf, a: (T.METAL_U + 0.25, T.TOP_V + 0.02))
    G.add(m, V, F, UV, N, flip=True)
    return m


def build_skirt(rows=7, sides=40):
    m = G.Mesh()
    top = MOUTH_Y + 0.35
    r_top = envelope_r_at(top) + 0.05
    r_bot = 3.15
    outer, inner, UVo = [], [], []
    for i in range(rows):
        d = i / (rows - 1)  # 0 at the top, 1 at the hem
        for j in range(sides + 1):
            th = j / sides * G.TAU
            back = max(0.0, -math.sin(th)) ** 2  # the scoop: longer at the back (-Z)
            yb = SKIRT_BOTTOM - 0.4 * back
            yy = top + (yb - top) * d
            rr = (r_top + (r_bot - r_top) * d ** 1.2) * (1 + 0.04 * d * math.sin(10 * th + 0.7))
            outer.append((rr * math.cos(th), yy, rr * math.sin(th)))
            inner.append(((rr - 0.045) * math.cos(th), yy, (rr - 0.045) * math.sin(th)))
            UVo.append((j / sides, T.SKIRT_V * (1 - d) * 0.98 + 0.001))
    outer, inner, UVo = np.array(outer), np.array(inner), np.array(UVo)
    F = G.grid_faces(rows, sides + 1)
    No = G.smooth_normals(outer, F)
    rad = outer.copy()
    rad[:, 1] = 0
    No = np.where((np.einsum("ij,ij->i", No, rad) < 0)[:, None], -No, No)
    G.add(m, outer, F, UVo, No)
    G.add(m, inner, F, UVo, -No)
    # the hem: a strip joining the two skins at the bottom
    k = sides + 1
    base = (rows - 1) * k
    hv = np.concatenate([outer[base:base + k], inner[base:base + k]])
    huv = np.concatenate([UVo[base:base + k], UVo[base:base + k]])
    huv[:, 1] = 0.002
    hf = []
    for j in range(sides):
        hf += [(j, j + 1, k + j + 1), (j, k + j + 1, k + j)]
    hn = np.tile([0, -1.0, 0], (len(hv), 1))
    G.add(m, hv, np.array(hf), huv, hn)
    return m


# ---- cables, burner, flame -----------------------------------------------------------------------------------------

def frame_corners():
    h = FRAME_H
    return [np.array(c, float) for c in ((h, FRAME_Y, h), (-h, FRAME_Y, h), (-h, FRAME_Y, -h), (h, FRAME_Y, -h))]


def steel_uv(V, F, UV, N, col="STEEL"):
    a, b = T.METAL_COLS[col]
    UV = UV.copy()
    UV[:, 0] = a + (b - a) * (0.05 + 0.9 * (UV[:, 0] % 1.0))
    return V, F, UV, N


def build_cables():
    m = G.Mesh()
    corners = frame_corners()
    a, b = T.METAL_COLS["STEEL"]
    for k in range(T.GORES):
        th = k / T.GORES * G.TAU
        top = np.array([(MOUTH_R + 0.03) * math.cos(th), MOUTH_Y - 0.02, (MOUTH_R + 0.03) * math.sin(th)])
        # the corner whose direction is nearest
        c = max(corners, key=lambda c: (c[0] * math.cos(th) + c[2] * math.sin(th)))
        bot = c + np.array([0, 0.3, 0])
        V, F, UV, N = G.tube([bot, top], 0.045, 5, u0=a + 0.02, u_w=(b - a) * 0.9, v_tile=4.0)
        G.add(m, V, F, UV, N)
    for c in corners:
        # a karabiner (vertical ring) where the wires meet the corner, and a short bridle to the frame
        d = G.norm(np.array([c[0], 0, c[2]]))
        V, F, UV, N = G.torus(c + np.array([0, 0.22, 0]), 0.12, 0.035, 12, 4, axis=np.cross(d, [0, 1, 0]),
                              u0=a + 0.02, u_w=(b - a) * 0.9)
        G.add(m, V, F, UV, N)
    return m


def fillet(points, radius, n=4, closed=False):
    """Round every corner of a polyline with an arc of `radius` (n points)."""
    P = [np.asarray(p, float) for p in points]
    out = []
    count = len(P)
    for i in range(count):
        if not closed and (i == 0 or i == count - 1):
            out.append(P[i])
            continue
        a, b, c = P[i - 1], P[i], P[(i + 1) % count]
        d1, d2 = G.norm(b - a), G.norm(c - b)
        if np.dot(d1, d2) > 0.9:  # (gentle bends, e.g. the corner arcs, stay as they are)
            out.append(b)
            continue
        rr = min(radius, 0.45 * np.linalg.norm(b - a), 0.45 * np.linalg.norm(c - b))
        p0, p2 = b - d1 * rr, b + d2 * rr
        for t in np.linspace(0, 1, n):
            out.append((1 - t) ** 2 * p0 + 2 * (1 - t) * t * b + t * t * p2)
    if closed:
        out.append(out[0])
    return np.array(out)


def build_burner():
    m = G.Mesh()
    h = FRAME_H
    # the load frame: a square tube loop with rounded corners, a cross of bars to the burner block
    sq = [(h, FRAME_Y, 0), (h, FRAME_Y, h), (-h, FRAME_Y, h), (-h, FRAME_Y, -h), (h, FRAME_Y, -h)]
    loop = fillet(sq + [sq[0]], 0.25, n=5, closed=False)
    G.add(m, *steel_uv(*G.tube(loop, 0.085, 8, v_tile=3.0)))
    for p, q in (((-h, FRAME_Y, 0), (h, FRAME_Y, 0)), ((0, FRAME_Y, -h), (0, FRAME_Y, h))):
        G.add(m, *steel_uv(*G.tube([p, q], 0.07, 8, v_tile=3.0)))
    # the uprights' sockets at the corners
    for c in frame_corners():
        V, F, UV, N = G.lathe([(0.0, -0.45), (0.14, -0.45), (0.14, 0.1), (0.0, 0.1)], 10, center=c)
        G.add(m, *steel_uv(V, F, UV, N))
    # the gimbal block between the cans
    G.add(m, *G.box((0, 7.5, 0), (0.17, 0.32, 0.34), u0=0.02, u_w=0.2))
    for sx in (-BURNER_X, BURNER_X):
        c = (sx, 0, 0)
        G.add(m, *steel_uv(*G.lathe([(0.0, 7.03), (0.4, 7.03), (0.47, 7.1), (0.47, 7.16)], 16, center=c)))
        G.add(m, *steel_uv(*G.lathe([(0.47, 7.14), (0.47, 7.98)], 16, center=c,
                                    uv=lambda i, j, sf, a: (j / 16, sf)), col="COIL"))
        G.add(m, *steel_uv(*G.lathe([(0.47, 7.96), (0.45, 8.02), (0.36, 8.08), (0.0, 8.08)], 16, center=c)))
        # the jet ring and a pilot light
        G.add(m, *steel_uv(*G.torus((sx, BURNER_TOP, 0), 0.3, 0.045, 16, 5), col="BRASS"))
        G.add(m, *steel_uv(*G.tube([(sx * 1.55, 7.55, 0.1), (sx * 1.55, 7.95, 0.12), (sx * 1.25, 8.12, 0.1)],
                                   0.04, 6, v_tile=2.0)))
        # the blast valve (brass) on the back of the can, its lever (steel) and grip (rubber) toward the pilot
        G.add(m, *G.box((sx, 7.4, -0.5), (0.1, 0.13, 0.09), u0=T.METAL_COLS["BRASS"][0] + 0.01, u_w=0.1))
        lever = [(sx, 7.36, -0.56), (sx, 7.1, -0.82), (sx, 6.92, -0.98)]
        G.add(m, *steel_uv(*G.tube(lever, 0.035, 6, v_tile=2.0)))
        G.add(m, *steel_uv(*G.tube([(sx, 6.94, -0.96), (sx, 6.74, -1.12)], 0.06, 8, v_tile=1.0, cap_end=True), col="RUBBER"))
        # a hose down to the tank in that corner, along the back upright
        side = 1 if sx > 0 else -1
        hose = G.catmull([(sx, 7.04, -0.2), (sx * 1.9, 6.75, -0.95), (side * 1.85, 5.8, -1.85),
                          (side * TANK_XZ, 4.2, -TANK_XZ), (side * TANK_XZ, 2.62, -TANK_XZ)], per=5)
        G.add(m, *steel_uv(*G.tube(hose, 0.075, 6, v_tile=1.5), col="RUBBER"))
    return m


def build_flame():
    m = G.Mesh()
    for sx in (-BURNER_X, BURNER_X):
        n = 11
        t = np.linspace(0, 1, n)
        C = np.stack([sx * (1 - 0.75 * t ** 1.1) + 0.1 * np.sin(t * 7 + sx), BURNER_TOP + 0.02 + 5.6 * t,
                      0.12 * np.sin(t * 5 + 1.0 + sx)], 1)
        rad = 0.24 + 0.4 * np.sin(math.pi * np.clip(t, 0, 1) ** 0.45) * (1 - t) ** 0.5
        rad[-1] = 0.03

        def rf(i, ang, rad=rad, sx=sx):
            return rad[i] * (1 + 0.16 * np.sin(3 * ang + i * 0.9 + sx * 3))

        V, F, UV, N = G.tube(C, rf, 10, cap_start=True, cap_end=True)
        UV[:] = 0.5
        G.add(m, V, F, UV, N)
    return m


# ---- the basket ----------------------------------------------------------------------------------------------------

def unit_perimeter(rc, corner_segs=7):
    """The rounded square of half size 1 and corner radius rc, counter-clockwise from +X toward +Z, starting at the
    middle of the back (-Z) side so that the door (front, +Z) is away from the loop's ends; with the door's two edges
    as stations. Returns positions (n, 2) as (x, z), outward normals (n, 2), arc length, and the door stations' indices."""
    pts, nrm = [], []
    c = 1 - rc

    def arc(cx, cz, a0):
        for k in range(1, corner_segs):
            a = a0 + k / corner_segs * math.pi / 2
            pts.append((cx + rc * math.cos(a), cz + rc * math.sin(a)))
            nrm.append((math.cos(a), math.sin(a)))

    pts.append((0.0, -1.0)); nrm.append((0, -1))  # noqa: E702  back middle
    pts.append((c, -1.0)); nrm.append((0, -1))  # noqa: E702
    arc(c, -c, -math.pi / 2)
    pts.append((1.0, -c)); nrm.append((1, 0))  # noqa: E702
    pts.append((1.0, c)); nrm.append((1, 0))  # noqa: E702
    arc(c, c, 0.0)
    pts.append((c, 1.0)); nrm.append((0, 1))  # noqa: E702
    door_r = len(pts)
    pts.append((DOOR_HW / BASKET_A_TOP, 1.0)); nrm.append((0, 1))  # noqa: E702
    door_l = len(pts)
    pts.append((-DOOR_HW / BASKET_A_TOP, 1.0)); nrm.append((0, 1))  # noqa: E702
    pts.append((-c, 1.0)); nrm.append((0, 1))  # noqa: E702
    arc(-c, c, math.pi / 2)
    pts.append((-1.0, c)); nrm.append((-1, 0))  # noqa: E702
    pts.append((-1.0, -c)); nrm.append((-1, 0))  # noqa: E702
    arc(-c, -c, math.pi)
    pts.append((-c, -1.0)); nrm.append((0, -1))  # noqa: E702
    P = np.array(pts)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.concatenate([P, P[:1]]), axis=0), axis=1))])
    return P, np.array(nrm, float), s, door_r, door_l


def half_size(y, inset=0.0):
    t = (y - BASKET_BOT) / (BASKET_TOP - BASKET_BOT)
    return BASKET_A_BOT + (BASKET_A_TOP - BASKET_A_BOT) * t + 0.07 * math.sin(math.pi * min(max(t, 0), 1)) - inset


def wall_point(P, y, inset=0.0):
    a = half_size(y, inset)
    return np.array([P[0] * a, y, P[1] * a])


def build_basket():
    m = G.Mesh()
    P, Nn, s, door_r, door_l = unit_perimeter(CORNER_R / BASKET_A_TOP)
    n = len(P)
    tile = 2.0
    # runs: A = every station from the door's left edge round the back to its right edge (full height); B = the sill
    run_a = [(door_l + k) % n for k in range(n - (door_l - door_r) + 1)]
    run_b = [door_r, door_l]
    rows_full = [BASKET_BOT, 0.35, DOOR_TOP, 1.85, 2.65, BASKET_TOP]
    rows_sill = [BASKET_BOT, 0.35, DOOR_TOP]
    s_of = {i: s[i] for i in range(n)}
    s_of[door_l] = s[door_l]

    def wall(run, rows, inset, inner):
        V, UV, NN = [], [], []
        # arc length continuous along the run (run A wraps past the loop's end)
        acc = [0.0]
        for a, b in zip(run[:-1], run[1:]):
            acc.append(acc[-1] + np.linalg.norm(P[b] - P[a]))
        base_s = s[run[0]]
        for y in rows:
            for k, i in enumerate(run):
                V.append(wall_point(P[i], y, inset))
                NN.append((Nn[i][0], 0.0, Nn[i][1]))
                UV.append(((base_s + acc[k]) * (BASKET_A_TOP - inset) / tile, (y - BASKET_BOT) / tile))
        V, NN = np.array(V), np.array(NN, float)
        F = G.grid_faces(len(rows), len(run))
        G.add(m, V, F, UV, -NN if inner else NN)

    wall(run_a, rows_full, 0.0, False)
    wall(run_b, rows_sill, 0.0, False)
    wall(run_a, [0.0] + rows_full[2:], WALL, True)
    wall(run_b, [0.0, DOOR_TOP], WALL, True)
    # the wall tops (under the rim) and the door's two cut ends
    for run, y in ((run_a, BASKET_TOP), (run_b, DOOR_TOP)):
        V, UV = [], []
        for i in run:
            V += [wall_point(P[i], y), wall_point(P[i], y, WALL)]
            UV += [(s[i], 0.0), (s[i], 0.1)]
        F = []
        for k in range(len(run) - 1):
            a = 2 * k
            F += [(a, a + 2, a + 3), (a, a + 3, a + 1)]
        G.add(m, np.array(V), np.array(F), UV, np.tile([0, 1.0, 0], (len(V), 1)))
    for i in (door_r, door_l):
        q = [wall_point(P[i], DOOR_TOP), wall_point(P[i], BASKET_TOP), wall_point(P[i], BASKET_TOP, WALL),
             wall_point(P[i], DOOR_TOP, WALL)]
        nn = np.array([1.0 if i == door_r else -1.0, 0, 0])
        G.add(m, np.array(q), np.array([(0, 1, 2), (0, 2, 3)]), [(0, 0), (0, 0.6), (0.1, 0.6), (0.1, 0)], np.tile(nn, (4, 1)))
    # the floor (woven, faces up) and the underside (faces down): fans over the whole loop
    for y, inset, up in ((0.0, WALL, True), (BASKET_BOT, 0.0, False)):
        V = [np.array([0.0, y, 0.0])] + [wall_point(P[i], y, inset) for i in range(n)]
        V = np.array(V)
        UV = [(v[0] / tile, v[2] / tile) for v in V]
        F = [(0, 1 + i, 1 + (i + 1) % n) for i in range(n)]
        G.add(m, V, np.array(F), UV, np.tile([0, 1.0 if up else -1.0, 0], (len(V), 1)))
    return m


def build_rim():
    m = G.Mesh()
    P, Nn, s, door_r, door_l = unit_perimeter(CORNER_R / BASKET_A_TOP)
    n = len(P)
    yt = BASKET_TOP + 0.08
    ys = DOOR_TOP + 0.08
    mid = WALL / 2
    # the padded rim: round the top from the door's left edge, down its side, along the sill, up the other side
    run_a = [(door_l + k) % n for k in range(n - (door_l - door_r) + 1)]
    path = [wall_point(P[i], BASKET_TOP, mid) * [1, 0, 1] + [0, yt, 0] for i in run_a]
    right = wall_point(P[door_r], DOOR_TOP, mid) * [1, 0, 1]
    left = wall_point(P[door_l], DOOR_TOP, mid) * [1, 0, 1]
    path += [right + [0, ys, 0], left + [0, ys, 0]]
    # start in the middle of the back side, where a closing seam is least seen
    start = run_a.index(0)
    path = path[start:] + path[:start + 1]
    path = fillet(path, 0.22, n=4, closed=False)
    V, F, UV, N = G.tube(path, 0.21, 10, v_tile=0.6, start_normal=(0, -1, 0))
    G.add(m, V, F, UV, N)
    # a leather bumper round the foot
    foot = [wall_point(P[i], 0.0, -0.02) * [1, 0, 1] + [0, BASKET_BOT + 0.13, 0] for i in range(n)]
    foot = np.array(foot + [foot[0]])
    V, F, UV, N = G.tube(foot, 0.17, 8, v_tile=0.6, start_normal=(0, -1, 0))
    G.add(m, V, F, UV, N)
    # the padded uprights: from inside each corner up to the frame's corner sockets
    for c in frame_corners():
        d = G.norm(np.array([c[0], 0, c[2]]))
        corner_c = (BASKET_A_TOP - CORNER_R) * np.sign([c[0], 0, c[2]]) + d * 0.2
        bot = np.array([corner_c[0], BASKET_TOP - 0.35, corner_c[2]])
        top = c - np.array([0, 0.45, 0])
        V, F, UV, N = G.tube(G.catmull([bot, top], per=4), 0.17, 8, v_tile=0.6, cap_start=True, cap_end=True)
        G.add(m, V, F, UV, N)
    # two skids under the floor (leather-covered runners along Z)
    for sx in (-1.8, 1.8):
        G.add(m, *G.box((sx, (BASKET_BOT + SKID_BOTTOM) / 2, 0), (0.22, (BASKET_BOT - SKID_BOTTOM) / 2, 2.7), uv_scale=0.6))
    return m


def build_tanks():
    m = G.Mesh()
    pa, pb = T.METAL_COLS["PAINT"]
    for sx in (-1, 1):
        c = (sx * TANK_XZ, 0.0, -TANK_XZ)
        body = [(0.4, 0.06), (0.46, 0.1), (TANK_R, 0.2), (TANK_R, 1.55), (TANK_R * 0.97, 1.85), (0.4, 2.05),
                (0.28, 2.17), (0.19, 2.22)]
        V, F, UV, N = G.lathe(body, 20, center=c, uv=lambda i, j, sf, a: (pa + (pb - pa) * (0.05 + 0.9 * j / 20), sf * 2))
        G.add(m, V, F, UV, N)
        G.add(m, *steel_uv(*G.lathe([(0.0, 0.0), (0.42, 0.0), (0.42, 0.08), (0.4, 0.08)], 20, center=c)))
        G.add(m, *steel_uv(*G.lathe([(0.19, 2.2), (0.21, 2.24), (0.21, 2.38), (0.12, 2.42), (0.0, 2.42)], 12, center=c)))
        # the valve and its handwheel (brass), the hose's union
        G.add(m, *steel_uv(*G.lathe([(0.09, 2.4), (0.09, 2.62), (0.0, 2.62)], 8, center=c), col="BRASS"))
        G.add(m, *steel_uv(*G.torus((c[0], 2.66, c[2]), 0.14, 0.025, 12, 4), col="BRASS"))
        # a steel band near the top and the foot
        for yb in (0.45, 1.5):
            G.add(m, *steel_uv(*G.lathe([(TANK_R + 0.02, yb), (TANK_R + 0.02, yb + 0.1)], 20, center=c)))
    return m


def build_sandbags():
    m = G.Mesh()
    ca, cb = T.CANVAS_COLS["CANVAS"]
    ra, rb = T.CANVAS_COLS["ROPE"]
    spots = [(-1, 0, -1.2), (-1, 0, 1.2), (1, 0, -1.2), (1, 0, 1.2), (0, -1, -1.25), (0, -1, 1.25)]
    for sx, sz, along in spots:
        out = np.array([sx, 0.0, sz], float)
        tang = np.array([abs(sz), 0.0, abs(sx)], float)
        wall_out = half_size(2.05)
        centre = out * (wall_out + 0.34) + tang * along + np.array([0, 2.0, 0])

        def squash(i, a, out=out, tang=tang):
            d = np.array([math.cos(a), 0, math.sin(a)])
            return 1 - 0.18 * abs(float(np.dot(d, out)))

        prof = [(0.0, -0.46), (0.22, -0.42), (0.33, -0.28), (0.37, -0.05), (0.33, 0.2), (0.2, 0.38), (0.1, 0.46),
                (0.06, 0.5), (0.12, 0.58), (0.0, 0.62)]
        V, F, UV, N = G.lathe(prof, 12, center=centre, radial=squash,
                              uv=lambda i, j, sf, a: (ca + (cb - ca) * (0.04 + 0.92 * j / 12), sf * 1.2))
        G.add(m, V, F, UV, N)
        # its rope: over the rim to a handle on the inside
        top = centre + [0, 0.55, 0]
        rim_out = out * (half_size(BASKET_TOP) + 0.12) + tang * along + np.array([0, BASKET_TOP + 0.3, 0])
        rim_in = out * (half_size(BASKET_TOP) - WALL - 0.05) + tang * along + np.array([0, BASKET_TOP + 0.22, 0])
        rope = G.catmull([top, rim_out - [0, 0.35, 0] + out * 0.06, rim_out, rim_in], per=3)
        V, F, UV, N = G.tube(rope, 0.05, 6, u0=ra + 0.02, u_w=(rb - ra) * 0.9, v_tile=0.8)
        G.add(m, V, F, UV, N)
    # rope handles round the outside, two per side
    handles = [(-1, 0, -2.05), (-1, 0, 2.05), (1, 0, -2.05), (1, 0, 2.05), (0, -1, -2.05), (0, -1, 2.05),
               (0, 1, -1.9), (0, 1, 1.9)]
    for sx, sz, along in handles:
        out = np.array([sx, 0.0, sz], float)
        tang = np.array([abs(sz), 0.0, abs(sx)], float)
        y0 = 2.95
        w0 = half_size(y0)
        a = out * (w0 - 0.02) + tang * (along - 0.32) + [0, y0, 0]
        b = out * (w0 - 0.02) + tang * (along + 0.32) + [0, y0, 0]
        mid = out * (w0 + 0.2) + tang * along + [0, y0 - 0.3, 0]
        pts = G.catmull([a, (a + mid) / 2 + out * 0.08, mid, (b + mid) / 2 + out * 0.08, b], per=2)
        V, F, UV, N = G.tube(pts, 0.055, 6, u0=ra + 0.02, u_w=(rb - ra) * 0.9, v_tile=0.8, cap_start=True, cap_end=True)
        G.add(m, V, F, UV, N)
    return m


# ---- the pieces ----------------------------------------------------------------------------------------------------

# name: (builder, material key, Roblox material, colour (sRGB) for a fallback, collision)
PIECES = [
    ("envelope", "Envelope", "Fabric", (232, 118, 52), "Hull"),
    ("envelope_inner", "Envelope", "Fabric", (214, 104, 46), "none"),
    ("skirt", "Envelope", "Fabric", (176, 72, 40), "none"),
    ("cables", "Metal", "Metal", (184, 188, 193), "none"),
    ("burner", "Metal", "Metal", (170, 172, 176), "none"),
    ("flame", None, "Neon", (255, 158, 54), "none"),
    ("basket", "Wicker", "Wood", (190, 136, 74), "Default"),
    ("rim", "Leather", "Fabric", (120, 72, 42), "none"),
    ("tanks", "Metal", "Metal", (160, 50, 42), "Box"),
    ("sandbags", "Canvas", "Fabric", (196, 172, 128), "none"),
]


def build_all():
    env, s_eq = build_envelope()
    meshes = {
        "envelope": env,
        "envelope_inner": build_envelope_inner(),
        "skirt": build_skirt(),
        "cables": build_cables(),
        "burner": build_burner(),
        "flame": build_flame(),
        "basket": build_basket(),
        "rim": build_rim(),
        "tanks": build_tanks(),
        "sandbags": build_sandbags(),
    }
    band = (s_eq - 0.035, s_eq + 0.065)
    return meshes, band
