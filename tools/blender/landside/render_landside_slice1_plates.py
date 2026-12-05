"""Render headless Blender verification plates from written Slice 1 GLB files.

Outputs under /mnt/c/Users/chulf/Gotta-make-my-flight/tools/blender/out/landside_slice1/:
- bus_stop_6axis.png
- bus_stop_closeup.png
- toon_city_verge_lineup.png
- toon_city_buildings_lineup.png

Run from WSL via Windows Blender 5.2:
    timeout 180 "/mnt/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" \
        --background --factory-startup --python-exit-code 1 \
        --python "C:\\Users\\chulf\\Gotta-make-my-flight\\.claude\\worktrees\\landside-slice1-assets\\tools\\blender\\landside\\render_landside_slice1_plates.py" < /dev/null
"""

import math
import os
import sys

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Euler, Quaternion, Vector

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
LANDSIDE = os.path.join(REPO, "game", "assets", "landside")
TOON_CITY = os.path.join(REPO, "game", "assets", "toon_city")
OUT = "C:\\Users\\chulf\\Gotta-make-my-flight\\tools\\blender\\out\\landside_slice1"


def g2b(gx, gy, gz):
    return Vector((gx, -gz, gy))


def die(msg):
    print("PROBE_INVALID", msg, flush=True)
    sys.exit(1)


def setup_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_backface_culling = True
    sh.show_object_outline = False
    sh.show_cavity = False
    sh.background_type = "VIEWPORT"
    sh.background_color = (0.78, 0.85, 0.92)
    scene.display.render_aa = "FXAA"
    scene.render.image_settings.file_format = "PNG"

    cam = bpy.data.objects.new("PlateCam", bpy.data.cameras.new("PlateCam"))
    scene.collection.objects.link(cam)
    scene.camera = cam

    red = bpy.data.materials.new("RefCubeRed")
    red.diffuse_color = (0.90, 0.08, 0.08, 1.0)
    return scene, cam, red


def import_glb_placed(path, prefix, gx=0.0, gy=0.0, gz=0.0, rot_y_rad=0.0):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    added = [o for o in bpy.data.objects if o not in before]
    for o in added:
        o.name = "%s__%s" % (prefix, o.name)
    for r in [o for o in added if o.parent is None]:
        r.location = g2b(gx, gy, gz)
        if abs(rot_y_rad) > 1e-6:
            q_up = Quaternion((0.0, 0.0, 1.0), rot_y_rad)
            if r.rotation_mode == "QUATERNION":
                r.rotation_quaternion = q_up @ r.rotation_quaternion
            else:
                r.rotation_euler = (q_up @ r.rotation_euler.to_quaternion()).to_euler(r.rotation_mode)
    bpy.context.view_layer.update()
    return added


def add_ref_cube(red, gx, gy, gz):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=g2b(gx, gy + 0.5, gz))
    cube = bpy.context.active_object
    cube.name = "RefCube_1m"
    cube.data.materials.append(red)
    bpy.context.view_layer.update()
    return cube


def add_road_pad(gx, gy, gz, wx, wz, color):
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=g2b(gx, gy, gz))
    pad = bpy.context.active_object
    pad.scale = (wx, wz, 1.0)
    bpy.ops.object.transform_apply(scale=True)
    mat = bpy.data.materials.new("PadMat")
    mat.diffuse_color = color
    pad.data.materials.append(mat)
    return pad


def aim(cam, eye, target, ortho_scale=None, vfov_deg=42.0, ortho_euler=None):
    cam.location = g2b(*eye)
    if ortho_euler is not None:
        cam.rotation_euler = ortho_euler
    else:
        d = g2b(*target) - g2b(*eye)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.clip_start = 0.2
    cam.data.clip_end = 2500.0
    if ortho_scale is not None:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho_scale
    else:
        cam.data.type = "PERSP"
        cam.data.sensor_fit = "VERTICAL"
        cam.data.angle = math.radians(vfov_deg)
    bpy.context.view_layer.update()


def box_corners_godot(bx):
    x0, x1, y0, y1, z0, z1 = bx
    return [g2b(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]


def first_hit(scene, cam, b_point):
    if cam.data.type == "ORTHO":
        fwd = cam.matrix_world.to_quaternion() @ Vector((0, 0, -1))
        origin = b_point - fwd * 900.0
    else:
        origin = cam.matrix_world.translation
    direction = (b_point - origin).normalized()
    res = scene.ray_cast(bpy.context.view_layer.depsgraph, origin, direction)
    return res[4].name if res[0] and res[4] else None


def prove_and_render(scene, cam, tag, subject_box, cube, size, save_path=None):
    scene.render.resolution_x, scene.render.resolution_y = size
    bpy.context.view_layer.update()

    co = [world_to_camera_view(scene, cam, p) for p in box_corners_godot(subject_box)]
    xs, ys, zs = [c.x for c in co], [c.y for c in co], [c.z for c in co]
    print("INFRAME %s x=%.3f..%.3f y=%.3f..%.3f zmin=%.2f" % (tag, min(xs), max(xs), min(ys), max(ys), min(zs)), flush=True)
    if min(xs) < 0.005 or max(xs) > 0.995 or min(ys) < 0.005 or max(ys) > 0.995 or min(zs) <= 0.0:
        die("%s subject out of frame" % tag)

    if cube is not None:
        c = world_to_camera_view(scene, cam, cube.location)
        hit = first_hit(scene, cam, cube.location)
        print("REFCUBE %s uv=(%.3f,%.3f) hit=%s" % (tag, c.x, c.y, hit), flush=True)
        if not (0.01 < c.x < 0.99 and 0.01 < c.y < 0.99):
            die("%s cube out of frame" % tag)
        if hit != cube.name:
            die("%s cube occluded by %s" % (tag, hit))

    path = save_path or os.path.join(OUT, "_tmp_" + tag + ".png")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(img)
    if save_path is None and os.path.exists(path):
        os.remove(path)
    return px


def make_grid_sheet(out_name, tiles, cols=2, tile_w=820):
    resized = []
    for _tag, px in tiles:
        h, w = px.shape[:2]
        scale = tile_w / float(w)
        nh = max(1, int(round(h * scale)))
        ys = np.minimum((np.arange(nh) / scale).astype(int), h - 1)
        xs = np.minimum((np.arange(tile_w) / scale).astype(int), w - 1)
        resized.append(px[ys][:, xs])
    pad = 8
    rows_out = []
    for i in range(0, len(resized), cols):
        chunk = resized[i : i + cols]
        while len(chunk) < cols:
            chunk.append(np.ones_like(chunk[0]) * 0.92)
        max_h = max(c.shape[0] for c in chunk)
        padded = []
        for c in chunk:
            if c.shape[0] < max_h:
                bg = np.ones((max_h, tile_w, 4), dtype=np.float32) * 0.92
                bg[: c.shape[0], :, :] = c
                padded.append(bg)
            else:
                padded.append(c)
        row_img = padded[0]
        for p in padded[1:]:
            row_img = np.concatenate([row_img, np.ones((max_h, pad, 4), dtype=np.float32), p], axis=1)
        rows_out.append(row_img)
        rows_out.append(np.ones((pad, row_img.shape[1], 4), dtype=np.float32))
    sheet = np.concatenate(rows_out[::-1], axis=0)
    out_path = os.path.join(OUT, out_name)
    im = bpy.data.images.new(out_name, sheet.shape[1], sheet.shape[0], alpha=True)
    im.pixels = sheet.ravel()
    im.filepath_raw = out_path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
    print("PLATE %s (%dx%d)" % (out_path, sheet.shape[1], sheet.shape[0]), flush=True)


def render_bus_stop_plates():
    # Place bay at (0, 0.0, 0.0) and shelter on sidewalk (+0.10 higher, -2.15 north, matching z=-59.05 vs bay z=-56.9).
    box = (-7.5, 7.5, 0.0, 2.75, -2.55, 1.60)
    views = [
        ("bus_N", (0.0, 1.4, -50.0), (0.0, 1.4, -0.5), (5.8, 0.10, -2.15), 17.0, (900, 380), None),
        ("bus_S", (0.0, 1.4, 50.0), (0.0, 1.4, -0.5), (5.8, 0.10, -2.15), 17.0, (900, 380), None),
        ("bus_W", (-50.0, 1.4, -0.5), (0.0, 1.4, -0.5), (-7.9, 0.0, 2.3), 8.2, (760, 480), None),
        ("bus_E", (50.0, 1.4, -0.5), (0.0, 1.4, -0.5), (7.9, 0.0, 2.3), 8.2, (760, 480), None),
        ("bus_top", (0.0, 50.0, -0.5), (0.0, 0.0, -0.5), (5.8, 0.10, -2.15), 17.0, (900, 420), Euler((0.0, 0.0, 0.0))),
        ("bus_bot", (0.0, -50.0, -0.5), (0.0, 0.0, -0.5), (5.8, -1.10, -2.15), 17.0, (900, 420), Euler((math.pi, 0.0, 0.0))),
        ("bus_3q", (10.5, 7.2, 13.8), (0.0, 1.0, -0.5), (4.6, 0.10, -2.10), None, (900, 500), None),
    ]
    tiles = []
    for tag, eye, tgt, cpos, osc, size, euler in views:
        scene, cam, red = setup_scene()
        scene.display.render_aa = "OFF" if osc else "FXAA"
        add_road_pad(0.0, -0.002, 0.0, 16.0, 3.6, (0.23, 0.24, 0.25, 1.0))
        add_road_pad(0.0, 0.098, -2.25, 16.0, 1.4, (0.56, 0.54, 0.50, 1.0))
        import_glb_placed(os.path.join(LANDSIDE, "landside_bus_bay.glb"), "Bay", 0.0, 0.0, 0.0)
        import_glb_placed(os.path.join(LANDSIDE, "landside_bus_shelter.glb"), "Shelter", 0.0, 0.10, -2.15)
        cube = add_ref_cube(red, *cpos)
        aim(cam, eye, tgt, ortho_scale=osc, vfov_deg=42.0, ortho_euler=euler)
        tiles.append((tag, prove_and_render(scene, cam, tag, box, cube, size)))
    make_grid_sheet("bus_stop_6axis.png", tiles, cols=2, tile_w=820)

    # Close-up hero shot showing shelter details, bench, totem, asphalt bay backing, and painted BUS bay.
    scene, cam, red = setup_scene()
    add_road_pad(0.0, -0.004, 0.0, 17.5, 4.4, (0.31, 0.32, 0.33, 1.0))
    add_road_pad(0.0, 0.098, -2.25, 17.5, 1.5, (0.56, 0.54, 0.50, 1.0))
    import_glb_placed(os.path.join(LANDSIDE, "landside_bus_bay.glb"), "Bay", 0.0, 0.0, 0.0)
    import_glb_placed(os.path.join(LANDSIDE, "landside_bus_shelter.glb"), "Shelter", 0.0, 0.10, -2.15)
    cube = add_ref_cube(red, 3.8, 0.10, -2.10)
    aim(cam, (-9.2, 6.2, 13.6), (-0.2, 1.0, -0.5), vfov_deg=42.0)
    close_path = os.path.join(OUT, "bus_stop_closeup.png")
    prove_and_render(scene, cam, "bus_stop_closeup", box, cube, (1440, 820), save_path=close_path)
    print("PLATE %s (1440x820)" % close_path, flush=True)


def render_group_tile(items, eye, tgt, cpos, box, size, tag):
    scene, cam, red = setup_scene()
    for idx, (stem, gx, gy, gz, rot) in enumerate(items):
        import_glb_placed(os.path.join(TOON_CITY, stem + ".glb"), f"P{idx}", gx, gy, gz, rot)
    cube = add_ref_cube(red, *cpos)
    aim(cam, eye, tgt, vfov_deg=38.0)
    return tag, prove_and_render(scene, cam, tag, box, cube, size)


def render_verge_lineup():
    tiles = []
    # Tile 1: Close verge barriers & small billboard (Concrete_Barrier_2A, Metal_Fence_3A, Billboard_1A)
    t1 = [
        ("tc_concrete_barrier_2a", -4.5, 0.0, 0.0, math.pi * 0.5),
        ("tc_metal_fence_3a", -0.5, 0.0, 0.0, math.pi * 0.5),
        ("tc_billboard_1a", 4.5, 0.0, 0.0, 0.0),
    ]
    tiles.append(render_group_tile(t1, (0.0, 4.2, 15.5), (0.0, 1.5, 0.0), (-2.5, 0.0, 1.2), (-5.8, 5.6, 0.0, 3.4, -1.5, 1.7), (1280, 640), "verge_small"))

    # Tile 2: Highway sound fence & large roadside billboard (Highway_Fence_1A, Billboard_3A)
    t2 = [
        ("tc_highway_fence_1a", -6.5, 0.0, 0.0, math.pi * 0.5),
        ("tc_billboard_3a", 6.5, 0.0, 0.0, -math.pi * 0.5),
    ]
    tiles.append(render_group_tile(t2, (0.0, 8.2, 32.0), (0.0, 3.4, 0.0), (-1.2, 0.0, 2.0), (-11.5, 12.2, 0.0, 7.4, -2.0, 2.5), (1280, 640), "verge_boards"))

    # Tile 3: Highway overhead gantry signs 1A & 1B
    t3 = [
        ("tc_highway_streetsign_1a", -12.0, 0.0, 0.0, 0.0),
        ("tc_highway_streetsign_1b", 12.0, 0.0, 0.0, 0.0),
    ]
    tiles.append(render_group_tile(t3, (0.0, 12.0, 56.0), (0.0, 5.2, 0.0), (-12.0, 0.0, 3.0), (-23.0, 23.0, 0.0, 11.6, -2.0, 3.5), (1280, 640), "verge_gantries"))

    # Tile 4: Lush trees & bushes lineup (Bush_1B, 2B, Tree_4A, 1C, 5A, 5D)
    t4 = [
        ("tc_bush_1b", -17.0, 0.0, 0.0, 0.0),
        ("tc_bush_2b", -12.5, 0.0, 0.0, 0.0),
        ("tc_tree_4a", -7.5, 0.0, 0.0, 0.0),
        ("tc_tree_1c", -0.5, 0.0, 0.0, 0.0),
        ("tc_tree_5a", 8.5, 0.0, 0.0, 0.0),
        ("tc_tree_5d", 16.5, 0.0, 0.0, 0.0),
    ]
    tiles.append(render_group_tile(t4, (0.0, 14.0, 50.0), (0.0, 8.5, 0.0), (-15.0, 0.0, 2.5), (-18.2, 19.0, 0.0, 21.0, -4.0, 4.0), (1280, 640), "verge_trees"))

    make_grid_sheet("toon_city_verge_lineup.png", tiles, cols=2, tile_w=860)


def render_buildings_lineup():
    tiles = []
    # Tile 1: Mid-rise urban & suburban buildings (Brownstone 1A/2A, Building 4A/10A/17A)
    t1 = [
        ("tc_brownstone_1a", -42.0, 0.0, 0.0, 0.35),
        ("tc_brownstone_2a", -21.0, 0.0, 0.0, 0.35),
        ("tc_building_4a", 0.0, 0.0, 0.0, 0.35),
        ("tc_building_10a", 21.0, 0.0, 0.0, -1.25),
        ("tc_building_17a", 48.0, 0.0, 0.0, -1.25),
    ]
    tiles.append(render_group_tile(t1, (6.0, 26.0, 118.0), (6.0, 9.0, 0.0), (-9.0, 0.0, 14.0), (-54.0, 66.0, 0.0, 23.0, -15.5, 15.5), (1440, 760), "bld_midrise"))

    # Tile 2: Tall skyline skyscrapers (Skyscraper 1A, 2A)
    t2 = [
        ("tc_skyscraper_1a", -20.0, 0.0, 0.0, 0.0),
        ("tc_skyscraper_2a", 20.0, 0.0, 0.0, 0.0),
    ]
    tiles.append(render_group_tile(t2, (0.0, 52.0, 142.0), (0.0, 34.0, 0.0), (0.0, 0.0, 14.0), (-34.5, 34.5, 0.0, 73.5, -14.5, 14.8), (1100, 820), "bld_skyscrapers"))

    make_grid_sheet("toon_city_buildings_lineup.png", tiles, cols=2, tile_w=920)


def main():
    os.makedirs(OUT, exist_ok=True)
    render_bus_stop_plates()
    render_verge_lineup()
    render_buildings_lineup()
    print("SLICE1_PLATES_DONE", flush=True)


if __name__ == "__main__":
    main()
