"""Procedural PBR maps for the D48 balloon and bird (numpy only; the trees' tileable-noise kit, tools/blender/trees/
textures.py, does the noise, normals and PNG writing). Conventions as there: colour maps sRGB, normal (OpenGL, +v up)
roughness and metalness linear, row 0 = the TOP of the image (+v).

  envelope_maps(gores, band)   1024: the envelope's gores (u: 16 gores across, v: mouth -> crown), the skirt (bottom
                               strip), the crown ring (metal) and the parachute cap (top strip)
  wicker_maps()                512, tileable, 2 x 2 studs: the basket's weave
  leather_maps()               512, tileable: the padded rim, the upright sleeves (stitched seam at u = 0)
  metal_maps()                 512 atlas of columns, each tileable in v: STEEL, COIL, RUBBER, BRASS, PAINT
  canvas_maps()                512 atlas of two columns: CANVAS (sandbags), ROPE (handles, ties)
  bird_maps()                  256: BODY (u 0-0.5), WING_TOP (0.5-0.75), WING_UNDER (0.75-1)
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "trees"))

import textures as tx  # noqa: E402  (tools/blender/trees/textures.py)

hexl = lambda h: tx.srgb_to_lin(tx.hex_rgb(h))  # noqa: E731
smooth = tx.smoothstep
mix = tx.mix

# ---- the envelope -----------------------------------------------------------------------------------------------

GORES = 16
# warm and cheerful: red, orange, yellow, cream, round and round (4 x 4 gores)
GORE_COLOURS = ["#d93b2b", "#f0812a", "#f6c445", "#f4e8cc"]
THROAT = "#6b1f1d"  # the Nomex panels round the mouth
CROWN = "#cf3a2c"
BAND_BASE = "#f6ecd2"
BAND_EDGE = "#7a2420"
BAND_TEETH = ("#d93b2b", "#f0812a")
SKIRT_V = 0.10  # v < this: the skirt
TOP_V = 0.955  # v >= this: the crown ring (u < 0.5, metal) and the cap (u >= 0.5)
METAL_U = 0.5


def env_v(s):
    """Envelope arc fraction s (0 mouth .. 1 crown ring) -> atlas v."""
    return SKIRT_V + (TOP_V - SKIRT_V) * np.asarray(s, float)


def envelope_maps(band=(0.50, 0.60), n=1024, seed=7):
    """band: the decorative band's (start, end) as envelope arc fractions. Returns colour, normal, roughness,
    metalness (n x n)."""
    rng = np.random.default_rng(seed)
    u, v = tx._grid_uv(n)
    col = np.zeros((n, n, 3))
    H = np.zeros((n, n))
    rough = np.full((n, n), 0.52)
    metal = np.zeros((n, n))
    g = np.minimum((u * GORES).astype(int), GORES - 1)
    f = u * GORES - g  # 0..1 across a gore
    pal = np.stack([hexl(c) for c in GORE_COLOURS])
    gore = pal[g % len(GORE_COLOURS)]

    # -- envelope body: v in [SKIRT_V, TOP_V)
    s = (v - SKIRT_V) / (TOP_V - SKIRT_V)
    body = gore.copy()
    body = mix(body, hexl(THROAT)[None, None], smooth(0.075, 0.065, s))
    body = mix(body, hexl(CROWN)[None, None], smooth(0.855, 0.865, s))
    # a thin yellow stripe over the throat
    stripe = (np.abs(s - 0.09) < 0.006).astype(float)
    body = mix(body, hexl("#f6c445")[None, None], stripe)
    # the band: maroon edges, cream ground, red and orange teeth (32 round the envelope)
    b0, b1 = band
    inband = (s >= b0) & (s < b1)
    t = np.clip((s - b0) / (b1 - b0), 0, 1)
    edge = inband & ((t < 0.12) | (t > 0.88))
    ground = hexl(BAND_BASE)[None, None] * np.ones_like(body)
    teeth_n = 32
    x = u * teeth_n
    k = np.floor(x).astype(int)
    fx = x - k
    tri = 1 - np.abs(2 * fx - 1)  # 0 at a tooth's sides, 1 at its middle
    lo, hi = 0.2, 0.8
    up = (t - lo) / (hi - lo)
    in_tooth = (up >= 0) & (up <= 1) & (np.where(k % 2 == 0, up, 1 - up) <= tri)
    tooth_col = np.where((k % 2 == 0)[..., None], hexl(BAND_TEETH[0]), hexl(BAND_TEETH[1]))
    bandcol = np.where(in_tooth[..., None], tooth_col, ground)
    bandcol = np.where(edge[..., None], hexl(BAND_EDGE), bandcol)
    body = np.where(inband[..., None], bandcol, body)
    # load tapes on the gore seams (raised, stitched twice), horizontal panel seams every 1/12 of the meridian
    tape = smooth(0.045, 0.03, np.minimum(f, 1 - f))
    stitch_u = (np.abs(np.minimum(f, 1 - f) - 0.022) < 0.006)
    stitch_v = ((v * n * 0.5) % 2.0) < 1.1
    panel = np.abs(((s * 12) + 0.5) % 1.0 - 0.5)
    pseam = smooth(0.035, 0.012, panel) * (s > 0.07) * (s < 0.86)
    H_body = 0.35 * tape + 0.15 * pseam
    H_body -= 0.08 * (stitch_u & stitch_v) * tape
    # ripstop: a fine square grid
    grid = ((np.abs(((u * n) / 7.0) % 1.0 - 0.5) > 0.44) | (np.abs(((v * n) / 7.0) % 1.0 - 0.5) > 0.44)).astype(float)
    H_body += 0.05 * grid
    body = body * (1 - 0.16 * tape[..., None]) * (1 - 0.08 * pseam[..., None])
    sheen = tx.fbm(u, v, 4, 6, 4, rng)
    body = body * (0.95 + 0.1 * sheen)[..., None]
    rbody = 0.5 + 0.1 * tape + 0.06 * (sheen - 0.5)
    m_body = (v >= SKIRT_V) & (v < TOP_V)
    col = np.where(m_body[..., None], body, col)
    H = np.where(m_body, H_body, H)
    rough = np.where(m_body, rbody, rough)

    # -- the skirt: v in [0, SKIRT_V): t 0 at the hem, 1 at the top; panels orange / maroon with a cream hem
    ts = v / SKIRT_V
    sk = np.where((g % 2 == 0)[..., None], hexl("#e8742a"), hexl("#8a2a22"))
    sk = mix(sk, hexl("#f3e2bd")[None, None], smooth(0.16, 0.13, ts))
    soot = smooth(0.55, 0.0, ts) * tx.fbm(u, v, 8, 2, 4, rng)
    sk = sk * (1 - 0.35 * soot)[..., None]
    sk = sk * (1 - 0.18 * tape[..., None])
    m_sk = v < SKIRT_V
    col = np.where(m_sk[..., None], sk, col)
    H = np.where(m_sk, 0.3 * tape + 0.2 * smooth(0.17, 0.13, ts) + 0.05 * grid, H)
    rough = np.where(m_sk, 0.7, rough)

    # -- top strip: the crown ring (brushed steel) and the parachute cap (red, radial seams by u)
    m_top = v >= TOP_V
    ring = (u < METAL_U) & m_top
    streak = tx.fbm(u, v, 48, 2, 3, rng)
    steel = hexl("#b8bcc1") * (0.85 + 0.2 * streak)[..., None]
    cap = hexl(CROWN) * (0.94 + 0.08 * sheen)[..., None]
    fc = ((u - METAL_U) / (1 - METAL_U) * GORES) % 1.0  # the cap's radial seams, one per gore
    cap = cap * (1 - 0.2 * smooth(0.06, 0.02, np.minimum(fc, 1 - fc)))[..., None]
    col = np.where(ring[..., None], steel, col)
    col = np.where((m_top & ~ring)[..., None], cap, col)
    rough = np.where(ring, 0.28 + 0.1 * streak, np.where(m_top, 0.5, rough))
    metal = np.where(ring, 1.0, 0.0)
    H = np.where(m_top, 0.05 * grid * (~ring) + 0.1 * streak * ring, H)

    normal = tx.height_to_normal(tx.blur(H, 0.7), 4.0)
    return tx.lin_to_srgb(col), normal, np.clip(rough, 0, 1), metal


# ---- the basket ------------------------------------------------------------------------------------------------

def wicker_maps(n=512, seed=3):
    """Tileable basket weave, 2 x 2 studs: 12 upright stakes, 20 rows of weavers going over one stake, under the
    next (the next row the other way)."""
    rng = np.random.default_rng(seed)
    u, v = tx._grid_uv(n)
    rows, stakes = 20, 12
    y = v * rows
    r = np.floor(y).astype(int)
    fy = y - r
    x = u * stakes
    k = np.floor(x).astype(int)
    fxs = x - k
    cross = np.sqrt(np.clip(1 - (2 * fy - 1) ** 2, 0, 1))  # a weaver's round section
    over = np.cos(math.pi * (x + (r % 2)))  # +1 in front of a stake, -1 behind it
    lift = 0.5 + 0.5 * over  # 1 in front of a stake, 0 behind it
    weaver = cross ** 0.8 * (0.45 + 0.55 * lift)
    stake_c = np.sqrt(np.clip(1 - ((fxs - 0.5) / 0.24) ** 2, 0, 1))
    stake = 0.7 * stake_c
    H = np.maximum(weaver, stake * (1 - 0.75 * cross))
    tone = rng.random(rows)[r % rows]
    grain = tx.fbm(u, v, 64, 4, 3, rng)
    honey = mix(hexl("#a96f37"), hexl("#d8a865"), tone)
    wcol = honey * (0.82 + 0.3 * grain)[..., None] * (0.45 + 0.55 * cross)[..., None] * (0.55 + 0.45 * lift)[..., None]
    scol = hexl("#8a5a2c") * (0.7 + 0.3 * stake_c)[..., None]
    is_stake = (stake * (1 - 0.75 * cross)) > weaver
    col = np.where(is_stake[..., None], scol, wcol)
    gap = smooth(0.18, 0.0, H)
    col = mix(col, hexl("#2a180c")[None, None] * np.ones_like(col), gap * 0.85)
    col = col * (0.92 + 0.12 * tx.fbm(u, v, 3, 3, 3, rng))[..., None]
    rough = 0.82 - 0.18 * H
    normal = tx.height_to_normal(tx.blur(H, 0.6), 9.0)
    return tx.lin_to_srgb(col), normal, np.clip(rough, 0, 1)


def leather_maps(n=512, seed=5):
    """Tileable padded leather: pebbled grain, a stitched seam along u = 0 (the tube's underside), and a quilting
    crease with stitches across every tile (v = 0)."""
    rng = np.random.default_rng(seed)
    u, v = tx._grid_uv(n)
    f1, f2, _ = tx.worley(u, v, 40, 40, rng)
    pebble = smooth(0.0, 0.5, f1)
    du = np.minimum(u, 1 - u)
    dv = np.minimum(v, 1 - v)
    seam = smooth(0.03, 0.0, du)
    crease = smooth(0.06, 0.0, dv)
    st_u = (np.abs(du - 0.045) < 0.008) & (((v * 40) % 1.0) < 0.6)
    st_v = (np.abs(dv - 0.09) < 0.012) & (((u * 36) % 1.0) < 0.6)
    pad = np.sin(math.pi * np.clip(v, 0, 1)) ** 0.5
    H = 0.6 * pad - 0.5 * crease - 0.3 * seam + 0.06 * (1 - pebble)
    H = H - 0.1 * (st_u | st_v)
    base = mix(hexl("#5e3520"), hexl("#8c5530"), tx.fbm(u, v, 4, 4, 4, rng))
    col = base * (0.9 + 0.12 * pebble)[..., None]
    col = col * (1 - 0.35 * crease - 0.25 * seam)[..., None]
    col = np.where((st_u | st_v)[..., None], hexl("#d9c49a"), col)
    rough = 0.5 + 0.12 * (1 - pebble) + 0.15 * crease
    normal = tx.height_to_normal(tx.blur(H, 0.8), 5.0)
    return tx.lin_to_srgb(col), normal, np.clip(rough, 0, 1)


# ---- metal atlas ---------------------------------------------------------------------------------------------------

METAL_COLS = {"STEEL": (0.0, 0.25), "COIL": (0.25, 0.5), "RUBBER": (0.5, 0.625), "BRASS": (0.625, 0.75),
              "PAINT": (0.75, 1.0)}


def _column(n, w, fn, rng):
    """fn(u, v, rng) -> (rgb lin, height, rough, metal) on a column w px wide, u in [0, 1) across it."""
    v, uu = np.mgrid[0:n, 0:w].astype(np.float64)
    u = (uu + 0.5) / w
    v = 1.0 - (v + 0.5) / n
    return fn(u, v, rng)


def _steel(u, v, rng):
    st = tx.fbm(u, v, 16, 2, 4, rng)
    return hexl("#b4b8bd") * (0.82 + 0.25 * st)[..., None], 0.2 * st, 0.26 + 0.12 * st, np.ones_like(u)


def _coil(u, v, rng):
    turns = 18
    y = (v * turns) % 1.0
    ridge = np.sqrt(np.clip(1 - (2 * y - 1) ** 2, 0, 1))
    heat = 0.5 + 0.5 * np.sin(v * 2 * math.pi)
    tint = mix(hexl("#b88a4a"), hexl("#5a4a7a"), heat)
    tint = mix(tint, hexl("#c8c8cc"), 0.25)
    col = tint * (0.45 + 0.55 * ridge)[..., None] * (0.9 + 0.15 * tx.fbm(u, v, 8, 4, 3, rng))[..., None]
    return col, ridge, 0.38 - 0.1 * ridge, np.ones_like(u)


def _rubber(u, v, rng):
    hatch = (np.abs(((u * 6 + v * 24) % 1.0) - 0.5) < 0.18) ^ (np.abs(((u * 6 - v * 24) % 1.0) - 0.5) < 0.18)
    H = 0.3 * hatch
    return hexl("#1d1d20") * (0.85 + 0.3 * hatch)[..., None], H, 0.72 - 0.1 * hatch, np.zeros_like(u)


def _brass(u, v, rng):
    st = tx.fbm(u, v, 12, 2, 4, rng)
    return hexl("#c9a04a") * (0.8 + 0.3 * st)[..., None], 0.15 * st, 0.26 + 0.1 * st, np.ones_like(u)


def _paint(u, v, rng):
    peel = tx.fbm(u, v, 24, 24, 3, rng)
    scuff = smooth(0.72, 0.85, tx.fbm(u, v, 6, 6, 4, rng))
    col = mix(hexl("#a3302a") * (0.92 + 0.12 * peel)[..., None], hexl("#c9c4bd"), scuff * 0.5)
    return col, 0.08 * peel - 0.05 * scuff, 0.4 + 0.15 * scuff, 0.15 * scuff


def metal_maps(n=512, seed=9):
    rng = np.random.default_rng(seed)
    fns = {"STEEL": _steel, "COIL": _coil, "RUBBER": _rubber, "BRASS": _brass, "PAINT": _paint}
    cols, Hs, rs, ms = [], [], [], []
    for name, (a, b) in METAL_COLS.items():
        w = int(round((b - a) * n))
        c, h, r, m = _column(n, w, fns[name], rng)
        cols.append(c)
        Hs.append(np.broadcast_to(h, (n, w)))
        rs.append(np.broadcast_to(r, (n, w)))
        ms.append(np.broadcast_to(m, (n, w)))
    col = np.concatenate(cols, axis=1)
    H = np.concatenate(Hs, axis=1)
    normal = tx.height_to_normal(H, 3.0)
    return tx.lin_to_srgb(col), normal, np.clip(np.concatenate(rs, axis=1), 0, 1), np.clip(np.concatenate(ms, axis=1), 0, 1)


CANVAS_COLS = {"CANVAS": (0.0, 0.5), "ROPE": (0.5, 1.0)}


def _canvas(u, v, rng):
    tu = np.abs(((u * 40) % 1.0) - 0.5)
    tv = np.abs(((v * 60) % 1.0) - 0.5)
    weave = np.where(((np.floor(u * 40) + np.floor(v * 60)) % 2) == 0, 0.5 - tu, 0.5 - tv)
    stain = tx.fbm(u, v, 3, 3, 5, rng)
    col = mix(hexl("#d2bb8e"), hexl("#8f7650"), smooth(0.45, 0.8, stain) * 0.6)
    col = col * (0.85 + 0.3 * weave)[..., None]
    return col, weave, 0.9 - 0.05 * weave, np.zeros_like(u)


def _rope(u, v, rng):
    strands = 3
    y = (u * strands + v * 5) % 1.0
    ridge = np.sqrt(np.clip(1 - (2 * y - 1) ** 2, 0, 1))
    fib = tx.fbm(u, v, 16, 32, 3, rng)
    col = mix(hexl("#8f7343"), hexl("#c9ab72"), ridge * 0.7 + 0.3 * fib)
    return col * (0.55 + 0.45 * ridge)[..., None], ridge, 0.85 - 0.08 * ridge, np.zeros_like(u)


def canvas_maps(n=512, seed=13):
    rng = np.random.default_rng(seed)
    out = []
    for name, (a, b) in CANVAS_COLS.items():
        w = int(round((b - a) * n))
        out.append(_column(n, w, _canvas if name == "CANVAS" else _rope, rng))
    col = np.concatenate([o[0] for o in out], axis=1)
    H = np.concatenate([np.broadcast_to(o[1], o[0].shape[:2]) for o in out], axis=1)
    rough = np.concatenate([np.broadcast_to(o[2], o[0].shape[:2]) for o in out], axis=1)
    return tx.lin_to_srgb(col), tx.height_to_normal(H, 4.0), np.clip(rough, 0, 1)


# ---- the bird ------------------------------------------------------------------------------------------------------

BIRD_BODY = (0.0, 0.5)
BIRD_WING = (0.5, 0.75)
BIRD_UNDER = (0.75, 1.0)
BIRD_EYE_V = 0.76


def bird_maps(n=256, seed=17):
    """Body: u = angle round the body / 2 pi x 0.5 (angle 90 degrees = the back), v = tail (0) to beak tip (1).
    Wings: u across the column = root (0) to tip (1), v = trailing (0) to leading edge (1)."""
    rng = np.random.default_rng(seed)
    u, v = tx._grid_uv(n)
    col = np.zeros((n, n, 3))
    H = np.zeros((n, n))
    rough = np.full((n, n), 0.75)
    # body
    a = u / 0.5 * 2 * math.pi
    up = np.sin(a)  # +1 on the back, -1 on the belly
    back, belly = hexl("#4a413b"), hexl("#8c7e70")
    c = mix(back, belly, smooth(0.2, -0.6, up))
    c = mix(c, hexl("#252120"), smooth(0.62, 0.66, v) * smooth(-0.3, 0.2, up))  # the dark cap
    c = mix(c, hexl("#3b3734"), smooth(0.89, 0.9, v))  # the beak
    c = mix(c, hexl("#6d6150"), smooth(0.95, 0.99, v) * 0.6)
    eye = np.zeros_like(u, dtype=bool)
    for ea in (0.2 * math.pi, 0.8 * math.pi):
        du = (a - ea) / (2 * math.pi) * 0.5 * n  # px; the head is about 5 px a tenth of a stud round, 3.6 along
        dv = (v - BIRD_EYE_V) * n
        eye |= (du / 4.5) ** 2 + (dv / 6.5) ** 2 < 1.0
    c = np.where(eye[..., None], hexl("#0c0b0b"), c)
    feathers = tx.fbm(u, v, 16, 16, 3, rng)
    c = c * (0.9 + 0.18 * feathers)[..., None]
    mb = u < 0.5
    col = np.where(mb[..., None], c, col)
    H = np.where(mb, 0.2 * feathers, H)
    rough = np.where(mb, np.where(eye, 0.2, 0.8), rough)
    # wings: top and under
    for (a0, a1), top in ((BIRD_WING, True), (BIRD_UNDER, False)):
        m = (u >= a0) & (u < a1)
        span = (u - a0) / (a1 - a0)
        chord = v
        if top:
            wc = mix(hexl("#4f453f"), hexl("#73665a"), smooth(0.65, 0.85, chord) * smooth(0.7, 0.4, span))
            wc = mix(wc, hexl("#221e1c"), smooth(0.55, 0.75, span) * 0.85 + smooth(0.3, 0.0, chord) * 0.4)
        else:
            wc = mix(hexl("#7a7067"), hexl("#3a3330"), smooth(0.6, 0.85, span))
        quill = np.abs(((span * 12 + chord * 1.5) % 1.0) - 0.5)
        ridge = smooth(0.08, 0.0, quill)
        wc = wc * (1 - 0.18 * ridge)[..., None] * (0.92 + 0.12 * feathers)[..., None]
        col = np.where(m[..., None], wc, col)
        H = np.where(m, 0.4 * ridge, H)
        rough = np.where(m, 0.78, rough)
    normal = tx.height_to_normal(tx.blur(H, 0.6), 3.0)
    return tx.lin_to_srgb(col), normal, np.clip(rough, 0, 1)


def write_set(out_dir, name, maps):
    """maps: (colour, normal, roughness[, metalness]) -> {color, normal, roughness[, metalness]: path}."""
    keys = ["color", "normal", "roughness", "metalness"]
    paths = {}
    for k, arr in zip(keys, maps):
        p = os.path.join(out_dir, f"{name}_{k}.png")
        tx.write_png(p, arr)
        paths[k] = p
    return paths
