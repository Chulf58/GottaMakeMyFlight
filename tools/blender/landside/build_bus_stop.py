"""Build the authored Starter Bus Stop assets under game/assets/landside/.

Outputs:
- game/assets/landside/landside_bus_bay.glb (15.0 x 3.2 m flat road markings, outline-free)
- game/assets/landside/landside_bus_shelter.glb (glass/metal shelter, bench, timetable, totem; Z <= 0.80 m)
- Matching .glb.import files pointing to res://assets/toon_post_import.gd

Run from WSL via Windows Blender 5.2:
    timeout 180 "/mnt/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" \
        --background --factory-startup --python-exit-code 1 \
        --python "C:\\Users\\chulf\\Gotta-make-my-flight\\.claude\\worktrees\\landside-slice1-assets\\tools\\blender\\landside\\build_bus_stop.py" < /dev/null
"""

import json
import math
import os
import re
import struct
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
GAME = os.path.join(REPO, "game")
ASSETS = os.path.join(GAME, "assets")
TEX_DIR = os.path.join(ASSETS, "textures")
OUT_DIR = os.path.join(ASSETS, "landside")
POST_IMPORT = "res://assets/toon_post_import.gd"

SWATCH_UVS = {
    "road_asphalt": ("TP_Atlas_Simple_Road_Flat", (0.5047, 0.9385), (60, 62, 62)),
    "road_dash": ("TP_Atlas_Simple_Road_Flat", (0.6820, 0.9900), (252, 251, 128)),
    "slate_dark": ("TP_Atlas_1A_D", (12.5 / 32.0, 1.0 - 15.5 / 16.0), (46, 54, 59)),
    "slate_mid": ("TP_Atlas_1A_D", (20.5 / 32.0, 1.0 - 15.5 / 16.0), (53, 57, 79)),
    "transit_blue": ("TP_Atlas_1A_D", (2.5 / 32.0, 1.0 - 10.5 / 16.0), (1, 102, 174)),
    "sky_blue": ("TP_Atlas_1A_D", (8.5 / 32.0, 1.0 - 15.5 / 16.0), (161, 223, 255)),
    "yellow": ("TP_Atlas_1A_D", (28.5 / 32.0, 1.0 - 0.5 / 16.0), (255, 209, 0)),
    "wood_warm": ("TP_Atlas_1A_D", (18.5 / 32.0, 1.0 - 13.5 / 16.0), (157, 111, 63)),
    "wood_dark": ("TP_Atlas_1A_D", (25.5 / 32.0, 1.0 - 12.5 / 16.0), (146, 94, 71)),
    "white": ("TP_Atlas_1A_D", (11.5 / 32.0, 1.0 - 15.5 / 16.0), (253, 244, 234)),
    "coral": ("TP_Atlas_1A_D", (29.5 / 32.0, 1.0 - 0.5 / 16.0), (233, 122, 40)),
    "glass": ("TP_Glass_1A_D", (0.5, 0.25), None),
}

MAT_PNGS = {
    "TP_Atlas_1A_D": ("tp_atlas_1a_d.png", "opaque"),
    "TP_Atlas_Simple_Road_Flat": ("tp_atlas_1a_d.png", "opaque"),
    "TP_Glass_1A_D": ("tp_glass_gradient_1a_d.png", "glass"),
}


def log(*args):
    print("BUSSTOP", *args, flush=True)


def die(msg):
    print("BUSSTOP_FAIL", msg, flush=True)
    sys.exit(1)


def g2b(x, y, z):
    """Godot (X east, Y up, Z south) -> Blender (X, -Z, Y)."""
    return Vector((x, -z, y))


def ensure_material(name):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    png, kind = MAT_PNGS[name]
    path = os.path.join(TEX_DIR, png)
    img = bpy.data.images.load(path, check_existing=True)
    if img.size[0] == 0:
        die("texture failed to load: %s" % path)
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest" if kind == "opaque" else "Linear"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = 0.0
    if kind == "glass":
        bsdf.inputs["Alpha"].default_value = 0.34
        bsdf.inputs["Roughness"].default_value = 0.15
        mat.surface_render_method = "BLENDED"
    else:
        bsdf.inputs["Roughness"].default_value = 1.0
    return mat


def verify_swatches():
    path = os.path.join(TEX_DIR, "tp_atlas_1a_d.png")
    img = bpy.data.images.load(path, check_existing=True)
    w, h = img.size
    px = img.pixels[:]
    for key, (mat_name, uv, expected) in SWATCH_UVS.items():
        if expected is None or MAT_PNGS[mat_name][0] != "tp_atlas_1a_d.png":
            continue
        ix = min(max(int(uv[0] * w), 0), w - 1)
        iy = min(max(int(uv[1] * h), 0), h - 1)
        idx = (iy * w + ix) * 4
        rgb = tuple(round(c * 255) for c in px[idx : idx + 3])
        if any(abs(a - b) > 16 for a, b in zip(rgb, expected)):
            die("swatch %s at uv=%s gave %s, expected %s" % (key, uv, rgb, expected))
    log("SWATCHES verified=%d" % len(SWATCH_UVS))


def uv_of(key):
    return SWATCH_UVS[key][1]


def add_poly_godot(bm, uvl, pts_godot, uv, expected_normal_godot=None, mat_idx=0):
    verts = [bm.verts.new(g2b(*p)) for p in pts_godot]
    f = bm.faces.new(verts)
    f.material_index = mat_idx
    f.normal_update()
    if expected_normal_godot is not None:
        bn = g2b(*expected_normal_godot).normalized()
        if f.normal.dot(bn) < 0.0:
            bmesh.ops.reverse_faces(bm, faces=[f])
            f.normal_update()
        if f.normal.dot(bn) < 0.9:
            die("normal mismatch %s vs %s" % (tuple(f.normal), tuple(bn)))
    for lp in f.loops:
        lp[uvl].uv = uv
    return f


def add_box_godot(bm, uvl, x0, x1, y0, y1, z0, z1, uv, mat_idx=0):
    faces = [
        ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], (-1, 0, 0)),
        ([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], (1, 0, 0)),
        ([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], (0, -1, 0)),
        ([(x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)], (0, 1, 0)),
        ([(x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)], (0, 0, -1)),
        ([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1)),
    ]
    for pts, nrm in faces:
        add_poly_godot(bm, uvl, pts, uv, nrm, mat_idx)


def add_prism_godot(bm, uvl, ring_xz_lo, y_lo, ring_xz_hi, y_hi, uv, mat_idx=0):
    n = len(ring_xz_lo)
    cx = sum(p[0] for p in ring_xz_lo) / n
    cz = sum(p[1] for p in ring_xz_lo) / n
    for i in range(n):
        j = (i + 1) % n
        ax, az = ring_xz_lo[i]
        bx, bz = ring_xz_lo[j]
        cx_hi, cz_hi = ring_xz_hi[j]
        dx_hi, dz_hi = ring_xz_hi[i]
        mx, mz = (ax + bx) * 0.5 - cx, (az + bz) * 0.5 - cz
        edge = Vector((bx - ax, 0.0, bz - az))
        side_out = Vector((-edge.z, 0.0, edge.x))
        if side_out.x * mx + side_out.z * mz < 0:
            side_out = -side_out
        if side_out.length > 1e-6:
            side_out.normalize()
        pts = [(ax, y_lo, az), (bx, y_lo, bz), (cx_hi, y_hi, cz_hi), (dx_hi, y_hi, dz_hi)]
        add_poly_godot(bm, uvl, pts, uv, (side_out.x, 0.0, side_out.z), mat_idx)
    add_poly_godot(bm, uvl, [(p[0], y_hi, p[1]) for p in ring_xz_hi], uv, (0, 1, 0), mat_idx)
    add_poly_godot(bm, uvl, [(p[0], y_lo, p[1]) for p in reversed(ring_xz_lo)], uv, (0, -1, 0), mat_idx)


def add_chamfered_box_godot(bm, uvl, cx, cz, hx, hz, c, y0, y1, uv, mat_idx=0):
    ring = [
        (cx - hx + c, cz - hz),
        (cx + hx - c, cz - hz),
        (cx + hx, cz - hz + c),
        (cx + hx, cz + hz - c),
        (cx + hx - c, cz + hz),
        (cx - hx + c, cz + hz),
        (cx - hx, cz + hz - c),
        (cx - hx, cz - hz + c),
    ]
    add_prism_godot(bm, uvl, ring, y0, ring, y1, uv, mat_idx)


def add_octagon_plate_z(bm, uvl, cx, cy, rx, ry, c, z0, z1, uv):
    """Vertical octagonal sign plate in Godot XY spanning z0..z1."""
    ring_xy = [
        (cx - rx + c, cy - ry),
        (cx + rx - c, cy - ry),
        (cx + rx, cy - ry + c),
        (cx + rx, cy + ry - c),
        (cx + rx - c, cy + ry),
        (cx - rx + c, cy + ry),
        (cx - rx, cy + ry - c),
        (cx - rx, cy - ry + c),
    ]
    n = len(ring_xy)
    for i in range(n):
        j = (i + 1) % n
        ax, ay = ring_xy[i]
        bx, by = ring_xy[j]
        mx, my = (ax + bx) * 0.5 - cx, (ay + by) * 0.5 - cy
        edge = Vector((bx - ax, by - ay, 0.0))
        out = Vector((edge.y, -edge.x, 0.0))
        if out.x * mx + out.y * my < 0:
            out = -out
        out.normalize()
        add_poly_godot(bm, uvl, [(ax, ay, z0), (bx, by, z0), (bx, by, z1), (ax, ay, z1)], uv, tuple(out))
    add_poly_godot(bm, uvl, [(x, y, z1) for x, y in ring_xy], uv, (0, 0, 1))
    add_poly_godot(bm, uvl, [(x, y, z0) for x, y in reversed(ring_xy)], uv, (0, 0, -1))


def make_mesh_object(name, bm, mat_names, parent):
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.normal_update()
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    names = [mat_names] if isinstance(mat_names, str) else list(mat_names)
    for mat_name in names:
        me.materials.append(ensure_material(mat_name))
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    return obj


# ------------------------------------------------------------ 1. landside_bus_bay.glb


def _rect_xz(x0, x1, z0, z1):
    return [(x0, z0), (x0, z1), (x1, z1), (x1, z0)]


def _clip_poly_xz(poly, x0, x1, z0, z1):
    edges = [
        (lambda p: p[0] >= x0, lambda a, b: (x0, a[1] + (b[1] - a[1]) * (x0 - a[0]) / (b[0] - a[0]))),
        (lambda p: p[0] <= x1, lambda a, b: (x1, a[1] + (b[1] - a[1]) * (x1 - a[0]) / (b[0] - a[0]))),
        (lambda p: p[1] >= z0, lambda a, b: (a[0] + (b[0] - a[0]) * (z0 - a[1]) / (b[1] - a[1]), z0)),
        (lambda p: p[1] <= z1, lambda a, b: (a[0] + (b[0] - a[0]) * (z1 - a[1]) / (b[1] - a[1]), z1)),
    ]
    for inside, cross in edges:
        out = []
        for i, cur in enumerate(poly):
            prev = poly[i - 1]
            if inside(cur):
                if not inside(prev):
                    out.append(cross(prev, cur))
                out.append(cur)
            elif inside(prev):
                out.append(cross(prev, cur))
        poly = out
        if not poly:
            break
    return poly


def _add_letter_polys(polys, x_center, z_top, z_bot, letter):
    """Non-overlapping up-facing quads for block letters 'B', 'U', 'S' reading left-to-right from +Z."""
    w = 1.15
    t = 0.25
    x0 = x_center - w * 0.5
    x1 = x_center + w * 0.5
    h = z_bot - z_top
    zc = (z_top + z_bot) * 0.5
    zt0 = z_top
    zt1 = z_top + t
    zb0 = z_bot - t
    zb1 = z_bot
    zm0 = zc - t * 0.5
    zm1 = zc + t * 0.5

    if letter == "B":
        # Left spine, 3 horizontal bars, and upper/lower right vertical walls.
        polys.append(_rect_xz(x0, x0 + t, zt0, zb1))
        polys.append(_rect_xz(x0 + t, x1 - 0.10, zt0, zt1))
        polys.append(_rect_xz(x0 + t, x1 - 0.10, zm0, zm1))
        polys.append(_rect_xz(x0 + t, x1 - 0.10, zb0, zb1))
        polys.append(_rect_xz(x1 - t, x1, zt1, zm0))
        polys.append(_rect_xz(x1 - t, x1, zm1, zb0))
        # Outer right bevel shoulders connecting bars to right walls cleanly.
        polys.append([(x1 - 0.10, zt0), (x1 - 0.10, zt1), (x1, zt1)])
        polys.append([(x1 - 0.10, zb0), (x1 - 0.10, zb1), (x1, zb0)])
        polys.append([(x1 - 0.10, zm0), (x1 - 0.10, zm1), (x1, zc)])
    elif letter == "U":
        polys.append(_rect_xz(x0, x0 + t, zt0, zb0))
        polys.append(_rect_xz(x1 - t, x1, zt0, zb0))
        polys.append(_rect_xz(x0 + 0.10, x1 - 0.10, zb0, zb1))
        polys.append([(x0, zb0), (x0 + 0.10, zb1), (x0 + 0.10, zb0)])
        polys.append([(x1 - 0.10, zb0), (x1 - 0.10, zb1), (x1, zb0)])
    elif letter == "S":
        polys.append(_rect_xz(x0 + 0.08, x1, zt0, zt1))
        polys.append(_rect_xz(x0, x0 + t, zt1, zm0))
        polys.append(_rect_xz(x0 + 0.08, x1 - 0.08, zm0, zm1))
        polys.append(_rect_xz(x1 - t, x1, zm1, zb0))
        polys.append(_rect_xz(x0, x1 - 0.08, zb0, zb1))
        polys.append([(x0 + 0.08, zt0), (x0, zt1), (x0 + 0.08, zt1)])
        polys.append([(x0, zm0), (x0 + 0.08, zm1), (x0 + 0.08, zm0)])
        polys.append([(x1 - 0.08, zm0), (x1 - 0.08, zm1), (x1, zm1)])
        polys.append([(x1 - 0.08, zb0), (x1 - 0.08, zb1), (x1, zb0)])


def build_bus_bay():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    root = bpy.data.objects.new("Bus_Bay_ROOT", None)
    bpy.context.scene.collection.objects.link(root)

    asphalt_y = 0.036
    mark_y = 0.039
    half_x = 7.50
    half_z = 1.60
    line = 0.22
    end_w = 1.75
    inner_z = half_z - line  # +1.38
    north_z = -half_z  # -1.60

    polys = []
    # 3-sided bay frame: south road-edge line, plus west/east outer end lines & end-zone dividers.
    polys.append(_rect_xz(-half_x, half_x, inner_z, half_z))
    for xc in (-half_x + line * 0.5, -half_x + end_w, half_x - end_w, half_x - line * 0.5):
        polys.append(_rect_xz(xc - line * 0.5, xc + line * 0.5, north_z, inner_z))
    # Subtle dashed kerbside tick border inside [-half_x + end_w, half_x - end_w] at z in [-1.60, -1.46]
    dash_x = -half_x + end_w + 0.40
    while dash_x + 0.85 <= half_x - end_w - 0.30:
        polys.append(_rect_xz(dash_x, dash_x + 0.85, north_z, north_z + 0.14))
        dash_x += 1.50

    # Zigzag V-chevron stripes inside both end zones (3 mirrored pairs per end).
    chev_bar = 0.20
    chev_pitch = 0.62
    for side in (-1, 1):
        zx0 = -half_x + line if side < 0 else half_x - end_w + line * 0.5
        zx1 = -half_x + end_w - line * 0.5 if side < 0 else half_x - line
        z_mid = (north_z + inner_z) * 0.5
        half_span_z = (inner_z - north_z) * 0.5
        start = zx0 - half_span_z
        k = 0
        while start + k * chev_pitch < zx1 + half_span_z:
            a = start + k * chev_pitch
            # Upper half (-Z..mid) slants toward +X; lower half (mid..+Z) slants back toward -X, forming V-chevrons.
            upper = [(a, north_z), (a + half_span_z, z_mid), (a + half_span_z + chev_bar, z_mid), (a + chev_bar, north_z)]
            lower = [(a + half_span_z, z_mid), (a, inner_z), (a + chev_bar, inner_z), (a + half_span_z + chev_bar, z_mid)]
            for tri_or_quad in (upper, lower):
                poly = tri_or_quad
                if side > 0:
                    poly = [(zx0 + zx1 - x, z) for x, z in reversed(poly)]
                clipped = _clip_poly_xz(poly, zx0, zx1, north_z, inner_z)
                if len(clipped) >= 3:
                    polys.append(clipped)
            k += 1

    # Bold centered "BUS" lettering oriented upright for south-facing (+Z) camera.
    for cx, ch in ((-1.65, "B"), (0.0, "U"), (1.65, "S")):
        _add_letter_polys(polys, cx, -0.78, 0.58, ch)

    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new("UVMap")
    # Flat outline-free asphalt backing quad covering baked site turn-arrow & drain grate.
    add_poly_godot(
        bm,
        uvl,
        [(-half_x, asphalt_y, north_z), (-half_x, asphalt_y, half_z), (half_x, asphalt_y, half_z), (half_x, asphalt_y, north_z)],
        uv_of("road_asphalt"),
        (0, 1, 0),
    )
    uv_dash = uv_of("road_dash")
    for poly in polys:
        pts3 = [(x, mark_y, z) for x, z in poly]
        add_poly_godot(bm, uvl, pts3, uv_dash, (0, 1, 0))

    obj = make_mesh_object("Bus_Bay_Markings", bm, "TP_Atlas_Simple_Road_Flat", root)
    down = [p.index for p in obj.data.polygons if p.normal.z < 0.999]
    if down:
        die("bus_bay has %d non-upward faces" % len(down))
    return export_and_verify("landside_bus_bay", expect_size=(15.0, 0.003, 3.2), min_y_target=asphalt_y)


# ------------------------------------------------------------ 2. landside_bus_shelter.glb


def build_bus_shelter():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    root = bpy.data.objects.new("Bus_Shelter_ROOT", None)
    bpy.context.scene.collection.objects.link(root)

    # A. Steel Frame & Pitched Overhanging Canopy (strict Z in [-0.39, +0.39] <= 0.80 m)
    fbm = bmesh.new()
    fuvl = fbm.loops.layers.uv.new("UVMap")
    uv_dark = uv_of("slate_dark")
    uv_mid = uv_of("slate_mid")
    uv_blue = uv_of("transit_blue")
    uv_yellow = uv_of("yellow")

    # Three main rear structural columns + base footplates grounded at y = 0.0
    for px in (-2.02, 0.0, 2.02):
        add_chamfered_box_godot(fbm, fuvl, px, -0.29, 0.08, 0.08, 0.02, 0.0, 0.04, uv_mid)
        add_chamfered_box_godot(fbm, fuvl, px, -0.29, 0.055, 0.055, 0.015, 0.04, 2.40, uv_dark)

    # Back wall lower & upper steel mullions + mid glazing beads
    add_box_godot(fbm, fuvl, -2.07, 2.07, 0.12, 0.22, -0.34, -0.24, uv_dark)
    add_box_godot(fbm, fuvl, -2.07, 2.07, 2.24, 2.34, -0.34, -0.24, uv_dark)

    # Side windbreak frames (left & right ends, z in [-0.34, +0.28])
    for sx in (-2.02, 2.02):
        add_box_godot(fbm, fuvl, sx - 0.045, sx + 0.045, 0.12, 0.22, -0.24, 0.28, uv_dark)
        add_box_godot(fbm, fuvl, sx - 0.045, sx + 0.045, 2.24, 2.34, -0.24, 0.28, uv_dark)
        # Front vertical edge mullion for the side windbreak glass, grounded to a neat footpad
        add_chamfered_box_godot(fbm, fuvl, sx, 0.24, 0.045, 0.045, 0.01, 0.0, 0.04, uv_mid)
        add_box_godot(fbm, fuvl, sx - 0.035, sx + 0.035, 0.04, 2.34, 0.20, 0.28, uv_dark)

    # Three sloped cantilevered roof support ribs (back y=2.36 -> front y=2.50)
    for px in (-2.02, 0.0, 2.02):
        rib = [
            (px - 0.04, -0.38),
            (px + 0.04, -0.38),
            (px + 0.04, 0.37),
            (px - 0.04, 0.37),
        ]
        # Sloped beam via prism per segment or slanted quad prism: build cleanly from back/front heights
        z_back, z_front = -0.38, 0.37
        y_back_lo, y_back_hi = 2.32, 2.41
        y_front_lo, y_front_hi = 2.45, 2.54
        x0, x1 = px - 0.04, px + 0.04
        add_poly_godot(fbm, fuvl, [(x0, y_back_lo, z_back), (x0, y_front_lo, z_front), (x0, y_front_hi, z_front), (x0, y_back_hi, z_back)], uv_dark, (-1, 0, 0))
        add_poly_godot(fbm, fuvl, [(x1, y_back_lo, z_back), (x1, y_back_hi, z_back), (x1, y_front_hi, z_front), (x1, y_front_lo, z_front)], uv_dark, (1, 0, 0))
        add_poly_godot(fbm, fuvl, [(x0, y_back_hi, z_back), (x1, y_back_hi, z_back), (x1, y_front_hi, z_front), (x0, y_front_hi, z_front)], uv_dark, (0, 1, 0))
        add_poly_godot(fbm, fuvl, [(x0, y_back_lo, z_back), (x0, y_front_lo, z_front), (x1, y_front_lo, z_front), (x1, y_back_lo, z_back)], uv_dark, (0, -1, 0))
        add_poly_godot(fbm, fuvl, [(x0, y_back_lo, z_back), (x0, y_back_hi, z_back), (x1, y_back_hi, z_back), (x1, y_back_lo, z_back)], uv_dark, (0, 0, -1))
        add_poly_godot(fbm, fuvl, [(x0, y_front_lo, z_front), (x1, y_front_lo, z_front), (x1, y_front_hi, z_front), (x0, y_front_hi, z_front)], uv_dark, (0, 0, 1))

    # Pitched canopy perimeter frame (rear beam, side eaves, front transit-blue fascia + yellow accent stripe)
    add_box_godot(fbm, fuvl, -2.20, 2.20, 2.38, 2.47, -0.39, -0.31, uv_dark)
    add_box_godot(fbm, fuvl, -2.20, 2.20, 2.47, 2.57, 0.31, 0.39, uv_blue)
    add_box_godot(fbm, fuvl, -2.20, 2.20, 2.51, 2.55, 0.37, 0.395, uv_yellow)
    # Left & right sloped canopy fascia rails
    for x0, x1 in ((-2.20, -2.11), (2.11, 2.20)):
        z0, z1 = -0.39, 0.39
        yb0, yb1 = 2.38, 2.47
        yf0, yf1 = 2.47, 2.57
        add_poly_godot(fbm, fuvl, [(x0, yb0, z0), (x0, yf0, z1), (x0, yf1, z1), (x0, yb1, z0)], uv_dark, (-1, 0, 0))
        add_poly_godot(fbm, fuvl, [(x1, yb0, z0), (x1, yb1, z0), (x1, yf1, z1), (x1, yf0, z1)], uv_dark, (1, 0, 0))
        add_poly_godot(fbm, fuvl, [(x0, yb1, z0), (x1, yb1, z0), (x1, yf1, z1), (x0, yf1, z1)], uv_dark, (0, 1, 0))
        add_poly_godot(fbm, fuvl, [(x0, yb0, z0), (x0, yf0, z1), (x1, yf0, z1), (x1, yb0, z0)], uv_dark, (0, -1, 0))

    make_mesh_object("Shelter_Frame", fbm, "TP_Atlas_1A_D", root)

    # B. Glass Canopy & Windbreak Panels (translucent TP_Glass_1A_D + subtle sky-blue edge framing)
    gbm = bmesh.new()
    guvl = gbm.loops.layers.uv.new("UVMap")
    uv_g = uv_of("glass")
    # Two back windbreak glass panes
    add_box_godot(gbm, guvl, -1.96, -0.06, 0.22, 2.24, -0.305, -0.275, uv_g)
    add_box_godot(gbm, guvl, 0.06, 1.96, 0.22, 2.24, -0.305, -0.275, uv_g)
    # Two side windbreak glass panes
    for sx in (-2.02, 2.02):
        add_box_godot(gbm, guvl, sx - 0.015, sx + 0.015, 0.22, 2.24, -0.23, 0.20, uv_g)
    # Pitched canopy glass pane (split left/right around middle rib)
    for gx0, gx1 in ((-2.11, -0.04), (0.04, 2.11)):
        z0, z1 = -0.31, 0.31
        yb0, yb1 = 2.41, 2.45
        yf0, yf1 = 2.49, 2.53
        add_poly_godot(gbm, guvl, [(gx0, yb1, z0), (gx1, yb1, z0), (gx1, yf1, z1), (gx0, yf1, z1)], uv_g, (0, 1, 0))
        add_poly_godot(gbm, guvl, [(gx0, yb0, z0), (gx0, yf0, z1), (gx1, yf0, z1), (gx1, yb0, z0)], uv_g, (0, -1, 0))
    make_mesh_object("Shelter_Glass", gbm, "TP_Glass_1A_D", root)

    # C. Sky-blue frosted accent tint strip along lower & upper glass margins (TP_Atlas_1A_D)
    sbm = bmesh.new()
    suvl = sbm.loops.layers.uv.new("UVMap")
    uv_sky = uv_of("sky_blue")
    for x0, x1 in ((-1.96, -0.06), (0.06, 1.96)):
        add_box_godot(sbm, suvl, x0, x1, 1.05, 1.13, -0.31, -0.27, uv_sky)
    for sx in (-2.02, 2.02):
        add_box_godot(sbm, suvl, sx - 0.02, sx + 0.02, 1.05, 1.13, -0.23, 0.20, uv_sky)
    make_mesh_object("Shelter_Glass_Bands", sbm, "TP_Atlas_1A_D", root)

    # D. Warm Wood-Slatted Waiting Bench (x in [-1.45, +1.15], seat top y = 0.46 m, z in [-0.23, +0.17])
    bbm = bmesh.new()
    buvl = bbm.loops.layers.uv.new("UVMap")
    uv_wood = uv_of("wood_warm")
    uv_wood_d = uv_of("wood_dark")
    for lx in (-1.22, -0.15, 0.92):
        add_box_godot(bbm, buvl, lx - 0.035, lx + 0.035, 0.0, 0.42, -0.20, -0.12, uv_dark)
        add_box_godot(bbm, buvl, lx - 0.035, lx + 0.035, 0.0, 0.42, 0.06, 0.14, uv_dark)
        add_box_godot(bbm, buvl, lx - 0.035, lx + 0.035, 0.36, 0.42, -0.22, 0.16, uv_dark)
        add_box_godot(bbm, buvl, lx - 0.03, lx + 0.03, 0.42, 0.86, -0.23, -0.18, uv_dark)
    # 4 beveled seat slats
    for sz in (-0.17, -0.07, 0.03, 0.13):
        add_chamfered_box_godot(bbm, buvl, -0.15, sz, 1.30, 0.04, 0.008, 0.42, 0.46, uv_wood)
    # 2 backrest slats
    for by in (0.60, 0.76):
        add_box_godot(bbm, buvl, -1.45, 1.15, by, by + 0.10, -0.18, -0.135, uv_wood_d)
    make_mesh_object("Shelter_Bench", bbm, "TP_Atlas_1A_D", root)

    # E. Route / Timetable Display Board mounted on back frame (x in [-1.84, -0.78])
    tbm = bmesh.new()
    tuvl = tbm.loops.layers.uv.new("UVMap")
    uv_white = uv_of("white")
    uv_coral = uv_of("coral")
    add_box_godot(tbm, tuvl, -1.84, -0.78, 1.14, 2.02, -0.27, -0.21, uv_dark)
    add_box_godot(tbm, tuvl, -1.79, -0.83, 1.19, 1.97, -0.215, -0.195, uv_white)
    add_box_godot(tbm, tuvl, -1.79, -0.83, 1.82, 1.97, -0.20, -0.185, uv_blue)
    add_box_godot(tbm, tuvl, -1.74, -1.10, 1.66, 1.74, -0.20, -0.185, uv_coral)
    add_box_godot(tbm, tuvl, -1.74, -0.92, 1.50, 1.58, -0.20, -0.185, uv_blue)
    add_box_godot(tbm, tuvl, -1.74, -1.04, 1.34, 1.42, -0.20, -0.185, uv_yellow)
    make_mesh_object("Shelter_Info_Board", tbm, "TP_Atlas_1A_D", root)

    # F. Standalone Bus Stop Timetable Totem Pole at x = -2.65, z = 0.0 (height 2.65 m)
    pbm = bmesh.new()
    puvl = pbm.loops.layers.uv.new("UVMap")
    tx = -2.65
    add_chamfered_box_godot(pbm, puvl, tx, 0.0, 0.13, 0.13, 0.03, 0.0, 0.08, uv_mid)
    add_chamfered_box_godot(pbm, puvl, tx, 0.0, 0.045, 0.045, 0.012, 0.08, 2.25, uv_dark)
    # Eye-level timetable housing (both front +Z and rear -Z readable)
    add_chamfered_box_godot(pbm, puvl, tx, 0.0, 0.18, 0.065, 0.015, 1.12, 1.78, uv_dark)
    for fz0, fz1 in ((0.060, 0.072), (-0.072, -0.060)):
        add_box_godot(pbm, puvl, tx - 0.145, tx + 0.145, 1.16, 1.74, fz0, fz1, uv_white)
        add_box_godot(pbm, puvl, tx - 0.145, tx + 0.145, 1.62, 1.74, fz0 - 0.004, fz1 + 0.004, uv_blue)
        add_box_godot(pbm, puvl, tx - 0.12, tx + 0.10, 1.48, 1.54, fz0 - 0.004, fz1 + 0.004, uv_coral)
        add_box_godot(pbm, puvl, tx - 0.12, tx + 0.12, 1.36, 1.42, fz0 - 0.004, fz1 + 0.004, uv_mid)
        add_box_godot(pbm, puvl, tx - 0.12, tx + 0.06, 1.24, 1.30, fz0 - 0.004, fz1 + 0.004, uv_yellow)
    # Top rounded/octagonal blue-and-yellow transit header sign + bus icon silhouette
    add_octagon_plate_z(pbm, puvl, tx, 2.39, 0.29, 0.26, 0.08, -0.055, 0.055, uv_blue)
    add_octagon_plate_z(pbm, puvl, tx, 2.39, 0.23, 0.20, 0.06, -0.063, 0.063, uv_yellow)
    # Stylized front-view bus pictogram on both +Z and -Z faces
    for fz0, fz1 in ((0.060, 0.072), (-0.072, -0.060)):
        add_box_godot(pbm, puvl, tx - 0.11, tx + 0.11, 2.29, 2.50, fz0, fz1, uv_dark)
        add_box_godot(pbm, puvl, tx - 0.085, tx + 0.085, 2.38, 2.47, fz0 - 0.003, fz1 + 0.003, uv_sky)
        add_box_godot(pbm, puvl, tx - 0.09, tx - 0.04, 2.26, 2.29, fz0, fz1, uv_dark)
        add_box_godot(pbm, puvl, tx + 0.04, tx + 0.09, 2.26, 2.29, fz0, fz1, uv_dark)
        add_box_godot(pbm, puvl, tx - 0.09, tx - 0.05, 2.31, 2.35, fz0 - 0.003, fz1 + 0.003, uv_white)
        add_box_godot(pbm, puvl, tx + 0.05, tx + 0.09, 2.31, 2.35, fz0 - 0.003, fz1 + 0.003, uv_white)
    make_mesh_object("Bus_Totem", pbm, "TP_Atlas_1A_D", root)

    return export_and_verify(
        "landside_bus_shelter",
        max_z_extent=0.80,
        min_y_target=0.0,
        x_bounds=(-2.95, 2.25),
    )


# ------------------------------------------------------------ 3. Export & verify


def write_scene_import(glb_path):
    imp = glb_path + ".import"
    line = 'import_script/path="%s"' % POST_IMPORT
    if os.path.exists(imp):
        with open(imp, encoding="utf-8") as fh:
            text = fh.read()
        if re.search(r"^import_script/path=.*$", text, flags=re.M):
            text = re.sub(r"^import_script/path=.*$", line, text, flags=re.M)
        else:
            text = text.replace("[params]\n", "[params]\n\n%s\n" % line, 1)
        text = re.sub(r"^gltf/embedded_image_handling=.*$", "gltf/embedded_image_handling=0", text, flags=re.M)
    else:
        text = (
            '[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[params]\n\n'
            "%s\ngltf/embedded_image_handling=0\n" % line
        )
    with open(imp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def export_and_verify(stem, expect_size=None, max_z_extent=None, min_y_target=None, x_bounds=None):
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, stem + ".glb")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_cameras=False,
        export_lights=False,
        export_vertex_color="NONE",
        export_all_vertex_colors=False,
        export_active_vertex_color_when_no_material=False,
        export_morph=False,
        export_skins=False,
        export_animations=False,
    )

    with open(out, "rb") as fh:
        data = fh.read()
    magic, _ver, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or length != len(data):
        die("not a valid GLB: %s" % out)
    jlen = struct.unpack_from("<I", data, 12)[0]
    js = json.loads(data[20 : 20 + jlen])

    mats = [m["name"] for m in js.get("materials", [])]
    imgs = [im.get("name", "?") for im in js.get("images", [])]
    if not mats or any(m not in MAT_PNGS for m in mats):
        die("%s: invalid materials in written GLB: %s" % (stem, mats))
    if not imgs:
        die("%s: written GLB has 0 bound images" % stem)

    tris = 0
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            if "TEXCOORD_0" not in prim["attributes"]:
                die("%s: mesh %s primitive missing TEXCOORD_0" % (stem, mesh.get("name")))
            tris += js["accessors"][prim["indices"]]["count"] // 3

    # Re-read written file in Blender to verify world AABB & TEXCOORD_0
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=out)
    bpy.context.view_layer.update()
    wpts = [o.matrix_world @ v.co for o in bpy.context.scene.objects if o.type == "MESH" for v in o.data.vertices]
    wlo = (min(p.x for p in wpts), min(p.z for p in wpts), min(-p.y for p in wpts))
    whi = (max(p.x for p in wpts), max(p.z for p in wpts), max(-p.y for p in wpts))
    size = (whi[0] - wlo[0], whi[1] - wlo[1], whi[2] - wlo[2])

    if expect_size is not None:
        for i in range(3):
            if abs(size[i] - expect_size[i]) > 0.01:
                die("%s: size[%d]=%.3f expected %.3f" % (stem, i, size[i], expect_size[i]))
    if max_z_extent is not None and size[2] > max_z_extent + 1e-4:
        die("%s: Z extent %.4f > cap %.4f" % (stem, size[2], max_z_extent))
    if max_z_extent is not None and (wlo[2] < -0.4001 or whi[2] > 0.4001):
        die("%s: Z bounds (%.3f..%.3f) exceed [-0.40, +0.40]" % (stem, wlo[2], whi[2]))
    if min_y_target is not None and abs(wlo[1] - min_y_target) > 0.005:
        die("%s: min_y %.4f != %.4f" % (stem, wlo[1], min_y_target))
    if x_bounds is not None and (wlo[0] < x_bounds[0] - 0.005 or whi[0] > x_bounds[1] + 0.005):
        die("%s: X bounds (%.3f..%.3f) outside %s" % (stem, wlo[0], whi[0], x_bounds))

    write_scene_import(out)
    log(
        "WROTE %s bytes=%d tris=%d mats=%s imgs=%d texcoord_0=True size=(%.3f,%.3f,%.3f) min=(%.3f,%.3f,%.3f) max=(%.3f,%.3f,%.3f)"
        % (
            stem,
            len(data),
            tris,
            mats,
            len(imgs),
            size[0],
            size[1],
            size[2],
            wlo[0],
            wlo[1],
            wlo[2],
            whi[0],
            whi[1],
            whi[2],
        )
    )
    return out


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    verify_swatches()
    build_bus_bay()
    build_bus_shelter()
    log("ALL_DONE")


if __name__ == "__main__":
    main()
