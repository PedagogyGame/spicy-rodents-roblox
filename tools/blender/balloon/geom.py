"""Mesh helpers for the D48 balloon, wild trees and bird (numpy; bpy only in make_object / export_fbx).

Geometry is built in Roblox axes and studs (+Y up), as tools/blender/trees/treegen.py does, and converted to
Blender only when objects are made (Blender (x, y, z) = (-X, Z, Y)); the FBX export (axis_forward Z, axis_up Y,
FBX_SCALE_ALL) lands back on Roblox (X, Y, Z), 1 Blender unit = 1 stud (the trees' export, verified in the engine by
tools/cloud/tasks/tree_load.luau). Pieces are collected in treegen.Mesh buffers (per-vertex V, UV, N; F triangles).
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "trees"))

import treegen as tg  # noqa: E402  (Mesh, tube, frames, norm, arclen, vertex_normals, to_blender_coords)

Mesh = tg.Mesh
norm = tg.norm
arclen = tg.arclen
TAU = 2 * math.pi


def oriented(V, F, N):
    """Flip every triangle whose winding disagrees with its vertices' normals (so faces point where N says)."""
    V, F, N = np.asarray(V, float), np.asarray(F, np.int64), np.asarray(N, float)
    if len(F) == 0:
        return F
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    vn = N[F[:, 0]] + N[F[:, 1]] + N[F[:, 2]]
    bad = np.einsum("ij,ij->i", fn, vn) < 0
    F = F.copy()
    F[bad] = F[bad][:, [0, 2, 1]]
    return F


def add(mesh, V, F, UV, N, flip=False):
    """Add a part to a Mesh with its faces oriented along N (flip: the part faces the other way)."""
    V, UV, N = np.asarray(V, float), np.asarray(UV, float), np.asarray(N, float)
    if flip:
        N = -N
    mesh.add(V, oriented(V, F, N), UV, N)


def grid_faces(rows, cols, closed=False):
    """Two triangles per quad of a rows x cols vertex grid (row-major). closed: the last column joins the first."""
    out = []
    cc = cols if closed else cols - 1
    for i in range(rows - 1):
        for j in range(cc):
            j1 = (j + 1) % cols
            a, b, c, d = i * cols + j, i * cols + j1, (i + 1) * cols + j1, (i + 1) * cols + j
            out += [(a, b, c), (a, c, d)]
    return np.array(out, np.int64).reshape(-1, 3)


def smooth_normals(V, F):
    vn, _fn = tg.vertex_normals(np.asarray(V, float), np.asarray(F, np.int64))
    return vn


def lathe(prof, sides, center=(0, 0, 0), uv=None, ang0=0.0, radial=None, axis="y"):
    """Revolve a profile [(r, h), ...] (h along the axis) round `axis` through center. The seam is duplicated so
    u can wrap. uv(i, j, s, a) -> (u, v) per vertex (i profile index, j ring index, s profile arc fraction, a angle);
    default u = j / sides, v = s. radial(i, a) -> radius factor (folds, lobes). Returns V, F, UV, N (outward)."""
    prof = np.asarray(prof, float)
    n = len(prof)
    c = np.asarray(center, float)
    s = arclen(prof)
    s = s / max(s[-1], 1e-9)
    ang = ang0 + np.linspace(0, TAU, sides + 1)
    V, UV = [], []
    for i, (r, h) in enumerate(prof):
        for j, a in enumerate(ang):
            rr = r * (radial(i, a) if radial else 1.0)
            if axis == "y":
                p = (rr * math.cos(a), h, rr * math.sin(a))
            elif axis == "z":
                p = (rr * math.cos(a), rr * math.sin(a), h)
            else:
                p = (h, rr * math.cos(a), rr * math.sin(a))
            V.append(c + np.array(p))
            UV.append(uv(i, j, s[i], a) if uv else (j / sides, s[i]))
    V = np.array(V)
    F = grid_faces(n, sides + 1)
    N = smooth_normals(V, F)
    # the seam's two copies share a normal; a closed pole (r = 0) points along the axis
    m = sides + 1
    for i in range(n):
        avg = N[i * m] + N[i * m + sides]
        N[i * m] = N[i * m + sides] = avg / max(np.linalg.norm(avg), 1e-9)
    # outward: away from the axis (or along the axis at a pole)
    ax = {"y": np.array([0, 1.0, 0]), "z": np.array([0, 0, 1.0]), "x": np.array([1.0, 0, 0])}[axis]
    rel = V - c
    radial_dir = rel - np.outer(rel @ ax, ax)
    sign = np.einsum("ij,ij->i", N, radial_dir)
    # where the surface faces mostly along the axis (caps), judge by the profile end
    if np.median(sign) < 0:
        N = -N
    return V, F, np.array(UV, float), norm(N)


def tube(centers, radii, sides, u_rep=1.0, v_tile=1.0, u0=0.0, u_w=None, cap_start=False, cap_end=False,
         start_normal=None, v0=0.0):
    """A tube along `centers` with a radius per point (or a function radius(i, angles) -> array). The texture's u
    runs round the tube over [u0, u0 + u_w] (u_w = u_rep when None), v = arc length / v_tile + v0."""
    C = np.asarray(centers, float)
    if callable(radii):
        rf = radii
    else:
        R = np.broadcast_to(np.asarray(radii, float), (len(C),))
        rf = lambda i, ang: np.full(len(ang), R[i])  # noqa: E731
    V, F, UV, N = tg.tube(C, rf, sides, u_rep, v_tile, start_normal=start_normal, cap_end=cap_end,
                          cap_start=cap_start, v0=v0)
    if u_w is not None:
        UV = UV.copy()
        UV[:, 0] = u0 + UV[:, 0] / u_rep * u_w
    return V, F, UV, N


def torus(center, R, r, sides_major, sides_minor, axis=(0, 1, 0), u0=0.0, u_w=1.0, v_tile=1.0):
    """A ring of radius R (tube radius r) round `axis` through center."""
    ax = norm(np.asarray(axis, float))
    ref = np.array([1.0, 0, 0]) if abs(ax[0]) < 0.9 else np.array([0, 0, 1.0])
    e1 = norm(ref - ax * ref.dot(ax))
    e2 = np.cross(ax, e1)
    t = np.linspace(0, TAU, sides_major + 1)
    C = np.asarray(center, float) + R * (np.outer(np.cos(t), e1) + np.outer(np.sin(t), e2))
    V, F, UV, N = tube(C, r, sides_minor, u_rep=1.0, v_tile=v_tile, u0=u0, u_w=u_w)
    return V, F, UV, N


def box(center, half, axes=None, uv_scale=1.0, u0=0.0, u_w=1.0):
    """A box with hard edges (24 vertices). UVs planar per face, scaled by uv_scale (studs per tile), u squeezed
    into [u0, u0 + u_w]."""
    c = np.asarray(center, float)
    h = np.asarray(half, float)
    A = np.eye(3) if axes is None else np.asarray(axes, float)
    V, F, UV, N = [], [], [], []
    for k in range(3):
        for sgn in (-1, 1):
            n = A[k] * sgn
            a, b = A[(k + 1) % 3], A[(k + 2) % 3]
            ha, hb = h[(k + 1) % 3], h[(k + 2) % 3]
            base = len(V)
            for ua, ub in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                V.append(c + n * h[k] + a * ha * ua + b * hb * ub)
                N.append(n)
                UV.append((u0 + (ua + 1) / 2 * u_w, (ub + 1) * hb / uv_scale))
            F += [(base, base + 1, base + 2), (base, base + 2, base + 3)]
    return np.array(V), np.array(F, np.int64), np.array(UV, float), np.array(N, float)


def catmull(points, per=6):
    """A smooth curve through points (Catmull-Rom, end points repeated)."""
    P = np.asarray(points, float)
    P = np.concatenate([P[:1], P, P[-1:]])
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for t in np.linspace(0, 1, per, endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(P[-2])
    return np.array(out)


def rot_y(v, a):
    c, s = math.cos(a), math.sin(a)
    v = np.asarray(v, float)
    return np.stack([c * v[..., 0] + s * v[..., 2], v[..., 1], -s * v[..., 0] + c * v[..., 2]], axis=-1)


# ---- Blender ----------------------------------------------------------------------------------------------------

def load_image(path, non_color):
    import bpy

    name = os.path.basename(path)
    img = bpy.data.images.get(name)
    if img is None:
        img = bpy.data.images.load(path)
        img.name = name
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    return img


def make_material(name, maps, alpha=False, normal_strength=1.0, metallic=0.0, roughness=0.6):
    """A Principled material the FBX carries to Roblox as a SurfaceAppearance (the trees' and heroes' route):
    maps = {color, normal, roughness, metalness} PNG paths (any may be missing)."""
    import bpy

    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if maps.get("color"):
        tc = nt.nodes.new("ShaderNodeTexImage")
        tc.image = load_image(maps["color"], False)
        nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha:
            tc.image.alpha_mode = "CHANNEL_PACKED"
            nt.links.new(tc.outputs["Alpha"], bsdf.inputs["Alpha"])
            mat.use_backface_culling = False
    if maps.get("roughness"):
        tr = nt.nodes.new("ShaderNodeTexImage")
        tr.image = load_image(maps["roughness"], True)
        nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    if maps.get("metalness"):
        tm = nt.nodes.new("ShaderNodeTexImage")
        tm.image = load_image(maps["metalness"], True)
        nt.links.new(tm.outputs["Color"], bsdf.inputs["Metallic"])
    if maps.get("normal"):
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = load_image(maps["normal"], True)
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.inputs["Strength"].default_value = normal_strength
        nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    mat["maps"] = {k: os.path.basename(v) for k, v in maps.items() if v}
    return mat


def make_object(name, mesh, material):
    obj = tg.make_object(name, mesh, material)
    obj.data.name = name
    return obj


def bounds(mesh):
    """Roblox-axes bounding box of a Mesh: centre and size."""
    V = mesh.arrays()[0]
    lo, hi = V.min(0), V.max(0)
    return [round(float(x), 4) for x in (lo + hi) / 2], [round(float(x), 4) for x in hi - lo]


def export_fbx(path, objs):
    """The trees' export (build_trees.export_fbx): Roblox axes, 1 unit = 1 stud, textures embedded."""
    import bpy

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=True,
        object_types={"MESH"},
        axis_forward="Z",
        axis_up="Y",
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_ALL",
        mesh_smooth_type="OFF",
        use_mesh_modifiers=True,
        use_tspace=False,
        path_mode="COPY",
        embed_textures=True,
    )
    return os.path.getsize(path)


def mesh_digest(objs):
    """What an uploaded Model holds (FBX bytes carry export timestamps): every part's name, vertices (to 1 mm),
    triangles, uvs and texture files (the trees' build_trees.mesh_digest). publish.py uploads again only when this
    changes."""
    import hashlib

    import bpy

    h = hashlib.sha256()
    for o in sorted(objs, key=lambda o: o.name):
        me = o.data
        h.update(o.name.encode())
        V = np.array([v.co[:] for v in me.vertices], float)
        h.update(np.round(V * 1000).astype(np.int64).tobytes())
        h.update(np.array([p.vertices[:] for p in me.polygons], np.int64).tobytes())
        if me.uv_layers:
            uv = np.zeros(len(me.loops) * 2, np.float32)
            me.uv_layers[0].data.foreach_get("uv", uv)
            h.update(np.round(uv * 4096).astype(np.int64).tobytes())
        for mat in me.materials:
            if mat is None or not mat.use_nodes:
                continue
            h.update(mat.name.encode())
            for node in mat.node_tree.nodes:
                if node.type == "TEX_IMAGE" and node.image is not None:
                    with open(bpy.path.abspath(node.image.filepath), "rb") as fh:
                        h.update(hashlib.sha256(fh.read()).digest())
    return h.hexdigest()[:16]
