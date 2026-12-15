"""The two extra-tall wild trees beside two balloon stations (D48): "wild_a" and "wild_b". numpy only.

Roblox axes, studs, relative to the trunk's foot on the ground (y = 0). The town's trees (tools/blender/trees) are
built round the squirrel's climbing routes; these are not climbed (the ride needs a trunk collider only), so the
shapes are free to go wild: limbs are grown as serpentine curves (heading = smooth noise in azimuth and elevation
round a general direction; wild_b's kink at every node as well), branch again and again in every direction and
end in clumps of leaf sprays (the town's spray atlases and bark maps, tools/blender/trees/textures.py, with each
tree's own palette).

  wild_a  ~120 studs. One gnarled, buttressed trunk that twists up to ~50 studs and bursts into six serpentine limbs
          reaching out and up in every direction, plus three long low limbs; dark furrowed bark; deep blue-green
          oak-leaf clumps.
  wild_b  ~128 studs. A flared foot that splits low into three trunks braided round each other up to ~80 studs,
          each throwing zigzag limbs out in all directions; pale silver-grey bark; copper-red maple-leaf clumps.

Pieces (each <= 10k triangles): Trunk (trunk(s) + roots: the collider), Limbs (the big limbs), Branches (side
branches and twigs), LeavesShade / LeavesMid / LeavesSun (alpha cards by light, as the town's trees).
"""
import math

import numpy as np

import geom as G

Y = np.array([0.0, 1.0, 0.0])
norm = G.norm


class SmoothNoise:
    """A smooth random function of t in [0, 1]: a sum of a few sines with random frequencies and phases."""

    def __init__(self, rng, k=3, fmin=0.6, fmax=2.4):
        self.f = rng.uniform(fmin, fmax, k)
        self.p = rng.uniform(0, 2 * math.pi, k)
        self.a = rng.uniform(0.5, 1.0, k)
        self.a /= self.a.sum()

    def __call__(self, t):
        t = np.asarray(t, float)
        return sum(a * np.sin(2 * math.pi * f * t + p) for a, f, p in zip(self.a, self.f, self.p))


def heading(az, el):
    return np.array([math.cos(el) * math.cos(az), math.sin(el), math.cos(el) * math.sin(az)])


def az_el(d):
    d = norm(np.asarray(d, float))
    return math.atan2(d[2], d[0]), math.asin(max(-1.0, min(1.0, d[1])))


def grow(rng, start, d0, length, step, wander_az, wander_el, rise=0.0, kink=0.0, kink_len=6.0, curl=0.0):
    """A serpentine centre line from `start` along d0. wander_*: radians of smooth heading noise; rise: elevation
    added by the end (radians, + bends up); kink: radians of random turn at every kink_len studs (zigzag); curl:
    azimuth turned per unit length fraction (a spiral)."""
    az0, el0 = az_el(d0)
    n = max(3, int(math.ceil(length / step)))
    na, ne = SmoothNoise(rng), SmoothNoise(rng)
    pts = [np.asarray(start, float)]
    kaz = kel = 0.0
    next_kink = kink_len * rng.uniform(0.6, 1.2)
    dist = 0.0
    for k in range(1, n + 1):
        t = k / n
        if kink and dist >= next_kink:
            kaz += rng.normal(0, kink)
            kel += rng.normal(0, kink * 0.6)
            next_kink += kink_len * rng.uniform(0.6, 1.3)
        az = az0 + wander_az * float(na(t)) + curl * t + kaz
        el = el0 + wander_el * float(ne(t)) + rise * t + kel
        el = max(-1.2, min(1.45, el))
        pts.append(pts[-1] + heading(az, el) * (length / n))
        dist += length / n
    return np.array(pts)


def chaikin(P, it=1):
    P = np.asarray(P, float)
    for _ in range(it):
        Q = [P[0]]
        for a, b in zip(P[:-1], P[1:]):
            Q += [0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b]
        Q.append(P[-1])
        P = np.array(Q)
    return P


def resample(P, n):
    s = G.arclen(P)
    q = np.linspace(0, s[-1], n)
    return np.stack([np.interp(q, s, P[:, k]) for k in range(3)], 1)


class Limb:
    def __init__(self, pts, r0, r1, level, parent=None, at=0.0):
        self.pts = np.asarray(pts, float)
        self.r0, self.r1 = r0, r1
        self.level = level
        self.parent = parent
        self.at = at
        self.kids = []

    def radius(self, t):
        t = np.asarray(t, float)
        return self.r1 + (self.r0 - self.r1) * (1 - t) ** 1.25

    def point(self, t):
        s = G.arclen(self.pts)
        q = t * s[-1]
        return np.array([np.interp(q, s, self.pts[:, k]) for k in range(3)])

    def direction(self, t):
        return norm(self.point(min(1.0, t + 0.02)) - self.point(max(0.0, t - 0.02)))

    @property
    def length(self):
        return float(G.arclen(self.pts)[-1])


class Tree:
    def __init__(self, name, seed, cfg):
        self.name = name
        self.rng = np.random.default_rng(seed)
        self.cfg = cfg
        self.trunks = []  # (centre line, radius fn(t, ang)) for the Trunk piece
        self.roots = []
        self.limbs = []  # every Limb, all levels

    # -- growing ------------------------------------------------------------------------------------------------

    def branch_from(self, parent, t, d, length, r0, r1, level, **kw):
        start = parent.point(t)
        pr = float(parent.radius(t)) if isinstance(parent, Limb) else parent.radius_at(t)
        start = start - norm(d) * pr * 0.55  # sunk into the parent: no seam shows
        pts = grow(self.rng, start, d, length + pr * 0.55, **kw)
        lb = Limb(pts, r0, r1, level, parent, t)
        if isinstance(parent, Limb):
            parent.kids.append(lb)
        self.limbs.append(lb)
        return lb

    def side_dir(self, d, spread, up=0.0):
        """A direction leaving d at about `spread` radians, any way round it, tipped up by `up`."""
        d = norm(d)
        ref = Y if abs(d[1]) < 0.9 else np.array([1.0, 0, 0])
        e1 = norm(np.cross(d, ref))
        e2 = np.cross(d, e1)
        a = self.rng.uniform(0, 2 * math.pi)
        s = self.rng.normal(spread, 0.15)
        out = norm(d * math.cos(s) + (e1 * math.cos(a) + e2 * math.sin(a)) * math.sin(s) + Y * up)
        return out

    def add_branches(self, parent, count, lrange, rfrac, level, spread, up, tmin=0.25, tmax=0.95, step=2.0,
                     wander=(0.7, 0.5), kink=0.0, kink_len=5.0):
        out = []
        ts = np.sort(self.rng.uniform(tmin, tmax, count))
        for t in ts:
            d = self.side_dir(parent.direction(t), spread, up)
            L = self.rng.uniform(*lrange) * (1.15 - 0.4 * t)
            pr = float(parent.radius(t))
            r0 = max(0.12, pr * rfrac)
            lb = self.branch_from(parent, t, d, L, r0, max(0.07, r0 * 0.25), level, step=step, wander_az=wander[0],
                                  wander_el=wander[1], rise=self.rng.uniform(-0.2, 0.5), kink=kink, kink_len=kink_len)
            out.append(lb)
        return out

    # -- meshing ------------------------------------------------------------------------------------------------

    def bark_tube(self, mesh, limb, sides, step, v_tile, u_rep):
        P = limb.pts
        n = max(3, int(math.ceil(limb.length / step)) + 1)
        C = resample(chaikin(P, 1), n)
        t = np.linspace(0, 1, n)
        R = limb.radius(t)
        # a collar where it leaves its parent, swelling into the parent's bark
        sunk = 0.0 if limb.parent is None else float(limb.parent.radius(limb.at)) * 0.55
        s = G.arclen(C)
        R = R * (1 + 0.45 * np.exp(-np.maximum(s - sunk, 0) / max(1.5 * limb.r0, 0.3)))
        R[-1] = max(R[-1] * 0.5, 0.05)
        knots = SmoothNoise(self.rng, 4, 3, 9)

        def rf(i, ang, R=R, t=t):
            return R[i] * (1 + 0.07 * np.sin(3 * ang + 6 * float(knots(t[i]))))

        V, F, UV, N = G.tube(C, rf, sides, u_rep=u_rep, v_tile=v_tile, cap_end=True)
        G.add(mesh, V, F, UV, N)

    def trunk_mesh(self, mesh, C, rfn, sides, v_tile, u_rep):
        V, F, UV, N = G.tube(C, rfn, sides, u_rep=u_rep, v_tile=v_tile, cap_start=True, cap_end=True)
        G.add(mesh, V, F, UV, N)

    def leaf_cards(self, meshes, size, per, clump_r, budget, tips):
        """Clumps of spray cards round `tips` [(pos, dir, weight)], sorted into shade / mid / sun by light."""
        rng = self.rng
        cards = []
        allpos = np.array([p for p, _d, _w in tips])
        ctr = np.array([allpos[:, 0].mean(), np.percentile(allpos[:, 1], 30), allpos[:, 2].mean()])
        top = allpos[:, 1].max()
        reach = np.percentile(np.linalg.norm((allpos - ctr)[:, [0, 2]], axis=1), 90) + 1e-6
        nmax = budget // 4
        order = rng.permutation(len(tips))
        for idx in order:
            p, d, w = tips[idx]
            k = int(round(per * w))
            for _ in range(k):
                if len(cards) >= nmax:
                    break
                off = norm(rng.normal(0, 1, 3)) * clump_r * w * rng.uniform(0.15, 1.0)
                c = p + off + d * clump_r * 0.3
                out = norm(off + d * 0.6 + Y * 0.5 + rng.normal(0, 0.3, 3))
                nt = norm(out + Y * 0.6)
                dd = norm(out + rng.normal(0, 0.5, 3))
                ln = size * w * rng.uniform(0.8, 1.2)
                cards.append(self.card(c - dd * ln * 0.35, dd, nt, ln, ln * rng.uniform(0.85, 1.05), rng.uniform(0.05, 0.25),
                                       int(rng.integers(0, 4))))
        for cd in cards:
            rel = cd["c"] - ctr
            light = 0.55 * (cd["c"][1] - ctr[1]) / max(top - ctr[1], 1.0) + 0.6 * np.linalg.norm(rel[[0, 2]]) / reach
            light += 0.35 * max(0.0, float(cd["n"][1]))
            layer = "sun" if light > 0.95 else ("mid" if light > 0.55 else "shade")
            G.add(meshes[layer], cd["V"], cd["F"], cd["UV"], np.tile(cd["n"], (len(cd["V"]), 1)))
        return len(cards)

    def card(self, base, d, nt, length, width, droop, variant):
        """The town's spray card (treegen.TreeBuilder.card): 3 rows of 2 vertices, bent away from nt, twisted."""
        nt = norm(nt)
        d = d - nt * np.dot(d, nt)
        if np.linalg.norm(d) < 1e-3:
            d = np.cross(nt, [0.3, 0.1, 0.9])
        d = norm(d)
        side = np.cross(d, nt)
        tw = self.rng.normal(0, 0.25)
        cx, cy = variant % 2, variant // 2
        V, UV = [], []
        for k in range(3):
            t = k / 2
            c = base + d * length * t - nt * droop * length * t * t + nt * 0.06 * length * math.sin(t * math.pi)
            sd = G.tg.rotate(side, d, tw * (t - 0.4))
            V += [c - sd * width * 0.5, c + sd * width * 0.5]
            UV += [(cx * 0.5 + 0.004, cy * 0.5 + 0.004 + 0.492 * t), (cx * 0.5 + 0.496, cy * 0.5 + 0.004 + 0.492 * t)]
        F = np.array([(0, 1, 3), (0, 3, 2), (2, 3, 5), (2, 5, 4)], np.int64)
        V = np.array(V)
        return {"V": V, "UV": np.array(UV), "F": F, "n": nt, "c": V.mean(0)}


class TrunkLine:
    """A trunk as a parent for limbs: a centre line and a radius at t."""

    def __init__(self, pts, rfun):
        self.pts = np.asarray(pts, float)
        self.rfun = rfun
        self.kids = []

    def point(self, t):
        return Limb.point(self, t)

    def direction(self, t):
        return Limb.direction(self, t)

    def radius(self, t):
        return self.rfun(t)

    def radius_at(self, t):
        return float(self.rfun(t))

    @property
    def length(self):
        return float(G.arclen(self.pts)[-1])


def roots(tree, mesh, count, r_foot, reach, v_tile, sides=7):
    rng = tree.rng
    a0 = rng.uniform(0, 2 * math.pi)
    for k in range(count):
        az = a0 + 2 * math.pi * k / count + rng.normal(0, 0.18)
        L = reach * rng.uniform(0.6, 1.1)
        start = np.array([math.cos(az), 0, math.sin(az)]) * r_foot * 0.35 + Y * r_foot * 0.45
        pts = grow(rng, start, heading(az, -0.35), L, L / 12, 0.5, 0.15, rise=-0.15)
        # hug the ground: arch out of it near the trunk, dive under it at the tip
        s = np.linspace(0, 1, len(pts))
        pts[:, 1] = r_foot * 0.45 * (1 - s) ** 1.6 + 0.35 * np.sin(s * math.pi * 2.5) * (1 - s) - 1.6 * s ** 2
        r0 = r_foot * rng.uniform(0.32, 0.42)
        lb = Limb(pts, r0, 0.15, 0)
        m = len(pts) + 3
        C = resample(chaikin(pts, 1), m)
        R = lb.radius(np.linspace(0, 1, m))
        V, F, UV, N = G.tube(C, R, sides, u_rep=2.0, v_tile=v_tile, cap_end=True)
        G.add(mesh, V, F, UV, N)


# ---- the two trees ---------------------------------------------------------------------------------------------------

def lobed(R, t_arr, lobes, amp, twist, rng, foot=0.18):
    """A radius function(i, angles) for a trunk: buttress lobes that twist up the trunk and fade, plus burls."""
    burl = SmoothNoise(rng, 4, 2, 7)
    ph = rng.uniform(0, 2 * math.pi)

    def rf(i, ang):
        t = t_arr[i]
        lob = amp * np.exp(-t / foot) + 0.05
        c = np.maximum(0, np.cos(lobes * (ang - twist * t) + ph)) ** 2
        return R[i] * (1 + lob * c + 0.05 * np.sin(5 * ang + 9 * float(burl(t))))

    return rf


def build_wild_a(seed=48001):
    tr = Tree("wild_a", seed, {})
    rng = tr.rng
    # the trunk: a squat, buttressed column that twists and leans in an S up to ~44
    n = 30
    t = np.linspace(0, 1, n)
    H = 44.0
    sway = SmoothNoise(rng, 3, 0.4, 1.2)
    sway2 = SmoothNoise(rng, 3, 0.4, 1.2)
    C = np.stack([5.0 * sway(t) * t, -3.0 + (H + 3.0) * t, 5.0 * sway2(t) * t], 1)
    R = 3.1 + 2.9 * (1 - t) ** 2.0
    trunk = TrunkLine(C, lambda tt: float(np.interp(tt, t, R)))
    tr.trunks.append((C, lobed(R, t, 5, 0.45, 2.6, rng)))
    # the crown: seven great limbs snaking out and up in every direction from the top, a leader corkscrewing up
    top_az = rng.uniform(0, 2 * math.pi)
    big = []
    for k in range(7):
        az = top_az + 2 * math.pi * k / 7 + rng.normal(0, 0.2)
        el = rng.uniform(-0.05, 0.6)
        big.append(tr.branch_from(trunk, rng.uniform(0.86, 0.98), heading(az, el), rng.uniform(58, 74), 2.5, 0.5, 1,
                                  step=2.6, wander_az=1.7, wander_el=0.9, rise=rng.uniform(0.0, 0.6),
                                  curl=rng.choice([-1, 1]) * rng.uniform(1.0, 2.2)))
    big.append(tr.branch_from(trunk, 0.97, heading(top_az + 0.4, 1.3), 66.0, 2.6, 0.45, 1, step=2.6, wander_az=1.8,
                              wander_el=0.3, rise=0.0, curl=3.0))
    # four long low limbs, nearly level, writhing out and curling up at the ends
    for k in range(4):
        az = top_az + 0.8 + 2 * math.pi * k / 4 + rng.normal(0, 0.25)
        big.append(tr.branch_from(trunk, rng.uniform(0.35, 0.75), heading(az, rng.uniform(-0.15, 0.2)),
                                  rng.uniform(36, 48), 1.9, 0.4, 1, step=2.6, wander_az=1.4, wander_el=0.7,
                                  rise=rng.uniform(0.5, 1.1), curl=rng.choice([-1, 1]) * 1.8))
    mids = []
    for lb in big:
        mids += tr.add_branches(lb, int(lb.length / 7.0), (13, 26), 0.55, 2, 1.0, 0.2, step=3.0, wander=(1.4, 0.9))
    for lb in mids:
        tr.add_branches(lb, 1, (6, 11), 0.55, 3, 0.9, 0.25, tmin=0.45, step=3.5, wander=(1.0, 0.7))
    return tr, trunk, dict(bark="willow", bark_tint="#6f5a48", bark_gain=1.0, leaf="oak",
                           palette=["#2c6a3b", "#3b7d43", "#58924a", "#235a3d", "#6c9e4c"],
                           r_foot=float(R[0]), roots=9, root_reach=18.0, target=120.0,
                           leaf_size=10.0, clump_r=5.0, per=6, leaf_budget=5600)


def build_wild_b(seed=48002):
    tr = Tree("wild_b", seed, {})
    rng = tr.rng
    # the foot: one flared trunk to ~12, then three trunks braided round each other up to ~78
    n0 = 10
    t0 = np.linspace(0, 1, n0)
    C0 = np.stack([0.6 * np.sin(t0 * 2), -3.0 + 17.0 * t0, 0.4 * t0], 1)
    R0 = 4.0 + 1.8 * (1 - t0) ** 2
    foot = TrunkLine(C0, lambda tt: float(np.interp(tt, t0, R0)))
    tr.trunks.append((C0, lobed(R0, t0, 4, 0.5, 1.4, rng, foot=0.35)))
    braids = []
    ph0 = rng.uniform(0, 2 * math.pi)
    axis_sway = SmoothNoise(rng, 3, 0.3, 0.9)
    for k in range(3):
        n = 26
        t = np.linspace(0, 1, n)
        ang = ph0 + 2 * math.pi * k / 3 + 2.0 * math.pi * 1.1 * t  # once and a bit round each other
        rad = 0.8 + 5.2 * np.sin(np.clip(t * 3.5, 0, 1) * math.pi / 2) * (1 - 0.25 * t)
        cx = 4.0 * axis_sway(t) * t
        C = np.stack([cx + rad * np.cos(ang), 10.0 + 68.0 * t, rad * np.sin(ang) + 1.5 * t], 1)
        R = 2.4 - 1.25 * t
        line = TrunkLine(C, lambda tt, t=t, R=R: float(np.interp(tt, t, R)))
        tr.trunks.append((C, lobed(R, t, 3, 0.15, 3.0, rng, foot=0.2)))
        braids.append(line)
    big = []
    for k, line in enumerate(braids):
        # each trunk throws a crown of zigzag limbs from its top, and crazy side limbs lower down
        for j in range(3):
            d = norm(heading(rng.uniform(0, 2 * math.pi), rng.uniform(-0.1, 0.9)) + line.direction(0.97) * 0.3)
            big.append(tr.branch_from(line, rng.uniform(0.88, 0.99), d, rng.uniform(44, 60), 1.4, 0.3, 1, step=2.2,
                                      wander_az=0.6, wander_el=0.4, rise=0.25, kink=0.6, kink_len=6.0))
        for j in range(2):
            d = heading(rng.uniform(0, 2 * math.pi), rng.uniform(-0.35, 0.35))
            big.append(tr.branch_from(line, rng.uniform(0.3, 0.75), d, rng.uniform(38, 52), 1.2, 0.25, 1, step=2.2,
                                      wander_az=0.7, wander_el=0.5, rise=rng.uniform(0.3, 1.1), kink=0.65, kink_len=5.0))
    mids = []
    for lb in big:
        mids += tr.add_branches(lb, int(lb.length / 7.0), (11, 20), 0.55, 2, 1.05, 0.1, step=2.8, wander=(0.5, 0.4),
                                kink=0.6, kink_len=4.0)
    for lb in mids:
        tr.add_branches(lb, 1, (5, 9), 0.55, 3, 0.9, 0.15, tmin=0.45, step=3.5, wander=(0.5, 0.4), kink=0.5, kink_len=3.0)
    return tr, foot, dict(bark="sycamore", bark_tint="#a8a2b4", bark_gain=0.6, leaf="maple",
                          palette=["#8c2f26", "#a6432b", "#6d2630", "#bb5a34", "#7a3a24"],
                          r_foot=float(R0[0]), roots=7, root_reach=15.0, target=128.0,
                          leaf_size=9.5, clump_r=5.5, per=8, leaf_budget=5200)


def mesh_tree(tr, cfg):
    """Meshes for the pieces, then scaled about the foot so the tree stands cfg['target'] studs tall."""
    pieces = {k: G.Mesh() for k in ("Trunk", "Limbs", "Branches")}
    leaves = {"shade": G.Mesh(), "mid": G.Mesh(), "sun": G.Mesh()}
    for k, (C, rf) in enumerate(tr.trunks):
        sides = 20 if k == 0 else 12
        G.add(pieces["Trunk"], *G.tube(C, rf, sides, u_rep=3.0 if k == 0 else 2.0, v_tile=7.0, cap_start=True, cap_end=True))
    roots(tr, pieces["Trunk"], cfg["roots"], cfg["r_foot"], cfg["root_reach"], v_tile=5.0)
    tips = []
    for lb in tr.limbs:
        if lb.level == 1:
            tr.bark_tube(pieces["Limbs"], lb, 9, 2.6, 5.0, 2.0)
        elif lb.level == 2:
            tr.bark_tube(pieces["Branches"], lb, 5, 4.8, 4.0, 1.0)
        else:
            tr.bark_tube(pieces["Branches"], lb, 3, 5.0, 3.0, 1.0)
        if not lb.kids or lb.level >= 2:
            w = {1: 1.35, 2: 1.15, 3: 0.95}[lb.level]
            tips.append((lb.pts[-1], norm(lb.pts[-1] - lb.pts[-2]), w))
    ncards = tr.leaf_cards(leaves, size=cfg["leaf_size"], per=cfg["per"], clump_r=cfg["clump_r"], budget=cfg["leaf_budget"],
                           tips=tips)
    # scale to the target height (the leaves' top) about the foot
    top = max(m.arrays()[0][:, 1].max() for m in list(pieces.values()) + list(leaves.values()) if m.n)
    k = cfg["target"] / top
    out = {**pieces, "LeavesShade": leaves["shade"], "LeavesMid": leaves["mid"], "LeavesSun": leaves["sun"]}
    for m in out.values():
        m.V = [v * k for v in m.V]
    return out, k, ncards
