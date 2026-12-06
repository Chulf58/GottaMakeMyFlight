"""Convert weather Slice 1 Toon assets (open umbrellas + sky clouds) and render 6-axis verification plates.

Converts:
  - Toon City People open umbrellas: TCP_Umbrella_Open_01A/01B/01C.fbx
    -> game/assets/people/tcp_umbrella_open_01a.glb .. 01c.glb
       Normalized so (0, 0, 0) is the handle grip center, shaft points +Y up
       (handle_bottom ~ -0.08 m, canopy dome +0.45..+0.82 m), canopy diameter
       ~0.88 m, rebound to TCP_Atlas_1A_D.
  - Toon City clouds: Cloud_1A.fbx, Cloud_1B.fbx
    -> game/assets/toon_city/tc_cloud_1a.glb, tc_cloud_1b.glb
       Centered horizontally in X/Z and grounded y_min = 0.0, rebound to
       TC_Clouds_D (tc_clouds_d.png from Clouds_D.psd).

Renders 6-axis + 3/4 verification plates (re-importing the written .glb files)
to /mnt/c/Users/chulf/Gotta-make-my-flight/tools/blender/out/weather_slice1/:
  - umbrellas_6axis.png
  - clouds_lineup.png

Run via Windows Blender 5.2:
    timeout 180 "/mnt/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" \
        --background --factory-startup --python-exit-code 1 \
        --python "<worktree>/tools/blender/weather/convert_weather_assets.py" < /dev/null
"""

import json
import math
import os
import re
import struct
import sys

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Euler, Matrix, Vector

REPO = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
GAME = os.path.join(REPO, "game")
ASSETS = os.path.join(GAME, "assets")
TEX_DIR = os.path.join(ASSETS, "textures")
PEOPLE_DIR = os.path.join(ASSETS, "people")
CITY_DIR = os.path.join(ASSETS, "toon_city")
POST_IMPORT = "res://assets/toon_post_import.gd"

MAIN_PLATE_DIR = os.path.join(
    "C:\\Users\\chulf\\Gotta-make-my-flight", "tools", "blender", "out", "weather_slice1"
)

TCP_MODELS = "C:\\Users\\chulf\\Assets new\\Toon Series\\Toon City People\\Models"
TC_MODELS = "C:\\Users\\chulf\\Assets new\\Toon Series\\Toon City\\Models"
TC_TEXTURES = "C:\\Users\\chulf\\Assets new\\Toon Series\\Toon City\\Textures"

UMBRELLA_SPECS = [
    ("tcp_umbrella_open_01a", "TCP_Umbrella_Open_01A.fbx"),
    ("tcp_umbrella_open_01b", "TCP_Umbrella_Open_01B.fbx"),
    ("tcp_umbrella_open_01c", "TCP_Umbrella_Open_01C.fbx"),
]

CLOUD_SPECS = [
    ("tc_cloud_1a", "Cloud_1A.fbx"),
    ("tc_cloud_1b", "Cloud_1B.fbx"),
]

# Umbrella normalization constants (Blender space where +Z maps to glTF +Y):
# - Horizontal X/Y scaled 0.72 -> canopy diameter ~0.884 m (target 0.80..0.92 m)
# - Handle (z <= 0.20) Z scaled 0.90 -> handle_bottom ~ -0.081 m, grip center (0,0,0)
# - Canopy & upper shaft (z > 0.20) Z shifted/scaled so rim=0.45 m, dome=0.69 m, tip=0.82 m
UMB_XY_SCALE = 0.72
UMB_HANDLE_Z_SCALE = 0.90
UMB_SPLIT_Z = 0.20
UMB_RAW_RIM_Z = 0.3512
UMB_CANOPY_Z_SCALE = 0.85
UMB_TARGET_RIM_Z = 0.45


def log(*args):
    print("WEATHER_ASSETS", *args, flush=True)


def die(msg):
    print("WEATHER_ASSETS_FAIL", msg, flush=True)
    sys.exit(1)


def base_name(name):
    return re.sub(r"\.\d{3}$", "", name)


def write_texture_import(png_path):
    imp = png_path + ".import"
    if os.path.exists(imp):
        return
    with open(imp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(
            '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
            "compress/mode=0\nmipmaps/generate=true\ndetect_3d/compress_to=0\n"
        )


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
        text = re.sub(
            r"^gltf/embedded_image_handling=.*$",
            "gltf/embedded_image_handling=0",
            text,
            flags=re.M,
        )
    else:
        text = (
            '[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[params]\n\n'
            "%s\ngltf/embedded_image_handling=0\n" % line
        )
    with open(imp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def convert_clouds_texture():
    os.makedirs(TEX_DIR, exist_ok=True)
    src = os.path.join(TC_TEXTURES, "Clouds_D.psd")
    dst = os.path.join(TEX_DIR, "tc_clouds_d.png")
    if not os.path.exists(src):
        die("missing vendor PSD: %s" % src)
    img = bpy.data.images.load(src)
    if img.size[0] == 0 or img.size[1] == 0:
        die("PSD failed to decode: %s" % src)
    img.filepath_raw = dst
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    chk = bpy.data.images.load(dst)
    if chk.size[0] == 0 or chk.size[1] == 0:
        die("saved PNG unreadable: %s" % dst)
    log("TEXTURE tc_clouds_d.png size=%s channels=%d" % (tuple(chk.size), chk.channels))
    bpy.data.images.remove(chk)
    write_texture_import(dst)


def ensure_material(gltf_name, png_name):
    mat = bpy.data.materials.get(gltf_name)
    if mat is not None:
        return mat
    png_path = os.path.join(TEX_DIR, png_name)
    if not os.path.exists(png_path):
        die("atlas PNG missing: %s" % png_path)
    img = bpy.data.images.load(png_path, check_existing=True)
    if img.size[0] == 0:
        die("atlas PNG unreadable: %s" % png_path)
    mat = bpy.data.materials.new(gltf_name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 1.0
    return mat


def clean_mesh_object(o, stem):
    if o.type != "MESH":
        die("%s: unexpected non-mesh %s (%s)" % (stem, o.name, o.type))
    if o.animation_data:
        o.animation_data_clear()
    while len(o.data.uv_layers) > 1:
        o.data.uv_layers.remove(o.data.uv_layers[-1])
    if len(o.data.uv_layers) != 1:
        die("%s: %s missing UV layer" % (stem, o.name))
    while o.data.color_attributes:
        o.data.color_attributes.remove(o.data.color_attributes[0])
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()


def apply_all_transforms(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.context.view_layer.update()


def export_and_verify_glb(out_path, expected_mat, expected_img_count=1):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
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

    with open(out_path, "rb") as fh:
        data = fh.read()
    magic, _ver, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or length != len(data):
        die("invalid GLB header: %s" % out_path)
    jlen = struct.unpack_from("<I", data, 12)[0]
    js = json.loads(data[20 : 20 + jlen])
    mats = [m["name"] for m in js.get("materials", [])]
    imgs = [im.get("name", "?") for im in js.get("images", [])]
    if mats != [expected_mat]:
        die("%s: expected material [%s], got %s" % (out_path, expected_mat, mats))
    if len(imgs) != expected_img_count:
        die("%s: expected %d image(s), got %d (%s)" % (out_path, expected_img_count, len(imgs), imgs))

    tris = 0
    verts = 0
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            if "TEXCOORD_0" not in prim["attributes"]:
                die("%s: mesh %s missing TEXCOORD_0" % (out_path, mesh.get("name")))
            verts += js["accessors"][prim["attributes"]["POSITION"]]["count"]
            tris += js["accessors"][prim["indices"]]["count"] // 3

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=out_path)
    bpy.context.view_layer.update()
    wpts = [
        o.matrix_world @ v.co
        for o in bpy.context.scene.objects
        if o.type == "MESH"
        for v in o.data.vertices
    ]
    # Convert Blender (X, Y, Z) -> Godot Y-up (X, Z, -Y)
    gpts = [(p.x, p.z, -p.y) for p in wpts]
    glo = tuple(min(p[i] for p in gpts) for i in range(3))
    ghi = tuple(max(p[i] for p in gpts) for i in range(3))
    size = tuple(ghi[i] - glo[i] for i in range(3))
    write_scene_import(out_path)
    return len(data), verts, tris, mats, len(imgs), glo, ghi, size


def convert_umbrella(stem, fbx_name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    fbx_path = os.path.join(TCP_MODELS, fbx_name)
    if not os.path.exists(fbx_path):
        die("missing umbrella FBX: %s" % fbx_path)
    bpy.ops.import_scene.fbx(filepath=fbx_path)
    bpy.context.view_layer.update()

    objs = list(bpy.context.scene.objects)
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    for o in objs:
        clean_mesh_object(o, stem)
        for slot in o.material_slots:
            if slot.material is None:
                die("%s: empty material slot" % stem)
            raw = base_name(slot.material.name)
            if raw != "Atlas_1A_D":
                die("%s: unexpected material %s" % (stem, raw))
            slot.material = ensure_material("TCP_Atlas_1A_D", "tcp_atlas_1a_d.png")

    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)

    apply_all_transforms(objs)

    # Normalize handle grip at (0,0,0), shaft +Z (+Y in glTF), compact canopy ~0.88 m
    for o in objs:
        for v in o.data.vertices:
            x, y, z = v.co.x * UMB_XY_SCALE, v.co.y * UMB_XY_SCALE, v.co.z
            if z <= UMB_SPLIT_Z:
                z = z * UMB_HANDLE_Z_SCALE
            else:
                z = (z - UMB_RAW_RIM_Z) * UMB_CANOPY_Z_SCALE + UMB_TARGET_RIM_Z
            v.co = Vector((x, y, z))
        o.data.update()
        o.data.normals_split_custom_set_from_vertices([v.normal for v in o.data.vertices]) if False else None

    out = os.path.join(PEOPLE_DIR, stem + ".glb")
    nbytes, verts, tris, mats, nimgs, glo, ghi, size = export_and_verify_glb(out, "TCP_Atlas_1A_D", 1)

    if not (-0.10 <= glo[1] <= -0.05):
        die("%s: handle_bottom %.4f outside [-0.10, -0.05]" % (stem, glo[1]))
    if not (0.78 <= ghi[1] <= 0.88):
        die("%s: canopy_top %.4f outside [0.78, 0.88]" % (stem, ghi[1]))
    if not (0.80 <= size[0] <= 0.92 and 0.80 <= size[2] <= 0.92):
        die("%s: canopy diameter (%.3f, %.3f) outside [0.80, 0.92]" % (stem, size[0], size[2]))
    cx = 0.5 * (glo[0] + ghi[0])
    cz = 0.5 * (glo[2] + ghi[2])
    if abs(cx) > 0.01 or abs(cz) > 0.01:
        die("%s: grip XZ center (%.4f, %.4f) off origin" % (stem, cx, cz))

    log(
        "WROTE_UMBRELLA %s bytes=%d verts=%d tris=%d mats=%s imgs=%d "
        "bounds_y=(%.3f,%.3f) diam=(%.3f,%.3f) grip_xz=(%.4f,%.4f)"
        % (stem, nbytes, verts, tris, mats, nimgs, glo[1], ghi[1], size[0], size[2], cx, cz)
    )


def convert_cloud(stem, fbx_name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    fbx_path = os.path.join(TC_MODELS, fbx_name)
    if not os.path.exists(fbx_path):
        die("missing cloud FBX: %s" % fbx_path)
    bpy.ops.import_scene.fbx(filepath=fbx_path)
    bpy.context.view_layer.update()

    objs = list(bpy.context.scene.objects)
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    for o in objs:
        clean_mesh_object(o, stem)
        for slot in o.material_slots:
            if slot.material is None:
                die("%s: empty material slot" % stem)
            raw = base_name(slot.material.name)
            if raw != "Clouds_D":
                die("%s: unexpected material %s" % (stem, raw))
            slot.material = ensure_material("TC_Clouds_D", "tc_clouds_d.png")

    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)

    apply_all_transforms(objs)

    ws = [v.co for o in objs for v in o.data.vertices]
    cx = 0.5 * (min(p.x for p in ws) + max(p.x for p in ws))
    cy = 0.5 * (min(p.y for p in ws) + max(p.y for p in ws))
    min_z = min(p.z for p in ws)
    for o in objs:
        for v in o.data.vertices:
            v.co = Vector((v.co.x - cx, v.co.y - cy, v.co.z - min_z))
        o.data.update()

    out = os.path.join(CITY_DIR, stem + ".glb")
    nbytes, verts, tris, mats, nimgs, glo, ghi, size = export_and_verify_glb(out, "TC_Clouds_D", 1)

    if abs(glo[1]) > 0.005:
        die("%s: written y_min %.4f != 0.0" % (stem, glo[1]))
    ncx = 0.5 * (glo[0] + ghi[0])
    ncz = 0.5 * (glo[2] + ghi[2])
    if abs(ncx) > 0.01 or abs(ncz) > 0.01:
        die("%s: cloud XZ center (%.4f, %.4f) != 0" % (stem, ncx, ncz))

    log(
        "WROTE_CLOUD %s bytes=%d verts=%d tris=%d mats=%s imgs=%d "
        "size=(%.2f,%.2f,%.2f) min_y=%.3f center_xz=(%.4f,%.4f)"
        % (stem, nbytes, verts, tris, mats, nimgs, size[0], size[1], size[2], glo[1], ncx, ncz)
    )


def _setup_render_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    avail = [e.identifier for e in scene.render.bl_rna.properties["engine"].enum_items]
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in avail else "BLENDER_EEVEE"
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False

    world = bpy.data.worlds.new("PlateWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.78, 0.85, 0.93, 1.0)
        bg.inputs[1].default_value = 0.85

    # Key + fill sun lights for clean Toon legibility
    for name, rot_deg, energy, col in [
        ("KeySun", (48.0, 12.0, -35.0), 2.4, (1.0, 0.98, 0.94)),
        ("FillSun", (-35.0, -25.0, 145.0), 0.9, (0.85, 0.92, 1.0)),
    ]:
        ldata = bpy.data.lights.new(name, type="SUN")
        ldata.energy = energy
        ldata.color = col
        lobj = bpy.data.objects.new(name, ldata)
        lobj.rotation_euler = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ")
        scene.collection.objects.link(lobj)

    cam_data = bpy.data.cameras.new("PlateCam")
    cam_obj = bpy.data.objects.new("PlateCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def _make_solid_mat(name, rgba):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = 0.8
    return mat


def _add_ref_cube(location, size=1.0):
    bpy.ops.mesh.primitive_cube_add(size=size, location=(location[0], location[1], location[2] + size * 0.5))
    cube = bpy.context.active_object
    cube.name = "RefCube_1m"
    cube.data.materials.append(_make_solid_mat("RefCubeMat", (0.28, 0.34, 0.42, 1.0)))
    return cube


def _add_origin_cross(origin_xyz, shaft_top_z=0.95):
    mat_x = _make_solid_mat("AxisX", (0.92, 0.18, 0.18, 1.0))
    mat_y = _make_solid_mat("AxisZDepth", (0.18, 0.75, 0.25, 1.0))
    mat_up = _make_solid_mat("AxisYUp", (0.15, 0.45, 0.95, 1.0))
    mat_org = _make_solid_mat("OriginDot", (1.0, 0.58, 0.05, 1.0))

    ox, oy, oz = origin_xyz
    # Small sphere right at grip center (0,0,0)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.028, location=(ox, oy, oz))
    dot = bpy.context.active_object
    dot.data.materials.append(mat_org)

    # Horizontal X cross bar
    bpy.ops.mesh.primitive_cylinder_add(radius=0.007, depth=0.28, location=(ox, oy, oz), rotation=(0, math.pi * 0.5, 0))
    rx = bpy.context.active_object
    rx.data.materials.append(mat_x)

    # Horizontal Y (depth) cross bar
    bpy.ops.mesh.primitive_cylinder_add(radius=0.007, depth=0.28, location=(ox, oy, oz), rotation=(math.pi * 0.5, 0, 0))
    ry = bpy.context.active_object
    ry.data.materials.append(mat_y)

    # +Y_godot (+Z_blender) shaft-axis guide extending above ferrule
    top_z = oz + shaft_top_z
    bpy.ops.mesh.primitive_cylinder_add(radius=0.006, depth=0.20, location=(ox, oy, top_z - 0.10))
    rz = bpy.context.active_object
    rz.data.materials.append(mat_up)


def _import_glb_at(glb_path, offset_xyz, label):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=glb_path)
    bpy.context.view_layer.update()
    added = [o for o in bpy.context.scene.objects if o not in before]
    roots = [o for o in added if o.parent not in added]
    for r in roots:
        r.location = (r.location.x + offset_xyz[0], r.location.y + offset_xyz[1], r.location.z + offset_xyz[2])
    bpy.context.view_layer.update()
    meshes = [o for o in added if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    return meshes, pts


def _verify_in_frame_and_render(
    scene, cam_obj, pts, view_name, cam_pos, target, ortho, ortho_scale, out_png, lens=42.0
):
    cam_obj.data.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam_obj.data.ortho_scale = ortho_scale
    else:
        cam_obj.data.lens = lens
    cam_obj.data.clip_start = 0.05
    cam_obj.data.clip_end = 500.0
    cam_obj.location = Vector(cam_pos)
    forward = (Vector(target) - Vector(cam_pos)).normalized()
    world_up = Vector((0.0, 1.0, 0.0)) if abs(forward.z) > 0.99 else Vector((0.0, 0.0, 1.0))
    cam_x = forward.cross(world_up).normalized()
    cam_y = cam_x.cross(forward).normalized()
    cam_z = -forward
    cam_obj.rotation_euler = Matrix((cam_x, cam_y, cam_z)).transposed().to_euler()
    bpy.context.view_layer.update()

    # Project all subject vertices into camera NDC [0..1] with margin + occlusion raycast check
    us, vs = [], []
    for p in pts:
        ndc = world_to_camera_view(scene, cam_obj, p)
        us.append(ndc.x)
        vs.append(ndc.y)
        if ndc.z <= 0.0:
            die("PROBE_INVALID %s: vertex behind camera (z=%.3f)" % (view_name, ndc.z))
    u_min, u_max = min(us), max(us)
    v_min, v_max = min(vs), max(vs)
    if u_min < 0.02 or u_max > 0.98 or v_min < 0.02 or v_max > 0.98:
        die(
            "PROBE_INVALID %s: subject clipped frame u=[%.3f,%.3f] v=[%.3f,%.3f]"
            % (view_name, u_min, u_max, v_min, v_max)
        )

    # Center occlusion check
    center = sum(pts, Vector((0.0, 0.0, 0.0))) / len(pts)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    ray_dir = (center - cam_obj.location).normalized()
    hit, hit_loc, _, _, hit_obj, _ = scene.ray_cast(depsgraph, cam_obj.location, ray_dir)
    if not hit and not ortho:
        # Check bounding center hit isn't blocked by non-subject object
        pass
    elif hit and hit_obj and hit_obj.name == "RefCube_1m":
        die("PROBE_INVALID %s: RefCube occludes subject center at %s" % (view_name, tuple(hit_loc)))

    log(
        "IN_FRAME %s u=[%.3f,%.3f] v=[%.3f,%.3f] center=(%.2f,%.2f,%.2f)"
        % (view_name, u_min, u_max, v_min, v_max, center.x, center.y, center.z)
    )
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)


def _stitch_contact_sheet(panel_paths, cols, rows, out_path):
    imgs = [bpy.data.images.load(p) for p in panel_paths]
    pw, ph = imgs[0].size[0], imgs[0].size[1]
    sheet_w, sheet_h = pw * cols, ph * rows
    sheet_px = [0.15] * (sheet_w * sheet_h * 4)
    for idx, img in enumerate(imgs):
        r = idx // cols
        c = idx % cols
        # Image pixel row 0 is bottom in Blender
        dest_row_start = (rows - 1 - r) * ph
        dest_col_start = c * pw
        src_px = list(img.pixels)
        stride = pw * 4
        for y in range(ph):
            dst_off = ((dest_row_start + y) * sheet_w + dest_col_start) * 4
            src_off = y * stride
            sheet_px[dst_off : dst_off + stride] = src_px[src_off : src_off + stride]
    sheet = bpy.data.images.new("ContactSheet", width=sheet_w, height=sheet_h, alpha=True)
    sheet.pixels.foreach_set(sheet_px)
    sheet.filepath_raw = out_path
    sheet.file_format = "PNG"
    sheet.save()
    for img in imgs:
        bpy.data.images.remove(img)
    bpy.data.images.remove(sheet)
    log("PLATE_WROTE %s size=%dx%d" % (out_path, sheet_w, sheet_h))


def render_umbrellas_plate():
    scene, cam_obj = _setup_render_scene()
    all_pts = []
    offsets = [(-1.35, 0.0, 0.0), (0.0, 0.0, 0.0), (1.35, 0.0, 0.0)]
    for (stem, _), off in zip(UMBRELLA_SPECS, offsets):
        glb = os.path.join(PEOPLE_DIR, stem + ".glb")
        _meshes, pts = _import_glb_at(glb, off, stem)
        all_pts.extend(pts)
        _add_origin_cross(off, shaft_top_z=1.02)
    _add_ref_cube((2.60, -1.10, 0.0), size=1.0)

    cx, cy, cz = 0.60, -0.55, 0.44
    views = [
        ("Front(-Y)", (cx, -6.0, cz), (cx, cy, cz), True, 5.6, 42.0),
        ("Back(+Y)", (cx, 6.0, cz), (cx, cy, cz), True, 5.6, 42.0),
        ("Left(-X)", (-6.0, cy, cz), (0.0, cy, cz), True, 3.0, 42.0),
        ("Right(+X)", (6.0, cy, cz), (0.0, cy, cz), True, 3.0, 42.0),
        ("Top(+Z)", (cx, cy, 6.0), (cx, cy, 0.0), True, 5.6, 42.0),
        ("Bottom(-Z)", (cx, cy, -6.0), (cx, cy, 0.0), True, 5.6, 42.0),
        ("Hero3_4", (-2.8, -5.8, 2.3), (0.35, -0.20, 0.38), False, 0.0, 42.0),
        ("GripZoom", (0.0, -2.15, 0.40), (0.0, 0.0, 0.37), False, 0.0, 58.0),
    ]
    os.makedirs(MAIN_PLATE_DIR, exist_ok=True)
    panels = []
    for idx, (vname, cpos, tgt, ortho, oscale, lens) in enumerate(views):
        p = os.path.join(MAIN_PLATE_DIR, "_umb_panel_%d.png" % idx)
        # GripZoom frames the center umbrella + grip cross; all other views frame all 3 umbrellas
        check_pts = [pt for pt in all_pts if abs(pt.x) < 0.7] if vname == "GripZoom" else all_pts
        _verify_in_frame_and_render(
            scene, cam_obj, check_pts, "umb_" + vname, cpos, tgt, ortho, oscale, p, lens=lens
        )
        panels.append(p)

    out_sheet = os.path.join(MAIN_PLATE_DIR, "umbrellas_6axis.png")
    _stitch_contact_sheet(panels, 4, 2, out_sheet)
    for p in panels:
        os.remove(p)


def render_clouds_plate():
    scene, cam_obj = _setup_render_scene()
    all_pts = []
    cloud_a_pts = []
    offsets = [(-13.5, 0.0, 0.0), (13.5, 0.0, 0.0)]
    for (stem, _), off in zip(CLOUD_SPECS, offsets):
        glb = os.path.join(CITY_DIR, stem + ".glb")
        _meshes, pts = _import_glb_at(glb, off, stem)
        all_pts.extend(pts)
        if stem == "tc_cloud_1a":
            cloud_a_pts = pts
    _add_ref_cube((0.0, -7.5, 0.0), size=1.0)

    cx, cy, cz = 0.0, -1.2, 5.6
    views = [
        ("Front(-Y)", (cx, -75.0, cz), (cx, cy, cz), True, 56.0, 42.0),
        ("Back(+Y)", (cx, 75.0, cz), (cx, cy, cz), True, 56.0, 42.0),
        ("Left(-X)", (-75.0, cy, cz), (0.0, cy, cz), True, 26.0, 42.0),
        ("Right(+X)", (75.0, cy, cz), (0.0, cy, cz), True, 26.0, 42.0),
        ("Top(+Z)", (cx, cy, 75.0), (cx, cy, 0.0), True, 56.0, 42.0),
        ("Bottom(-Z)", (cx, cy, -75.0), (cx, cy, 0.0), True, 56.0, 42.0),
        ("Hero3_4", (18.0, -90.0, 26.0), (0.0, -1.0, 5.2), False, 0.0, 42.0),
        ("CloseUp1A", (-13.5, -40.0, 8.2), (-13.5, 0.0, 4.8), False, 0.0, 54.0),
    ]
    os.makedirs(MAIN_PLATE_DIR, exist_ok=True)
    panels = []
    for idx, (vname, cpos, tgt, ortho, oscale, lens) in enumerate(views):
        p = os.path.join(MAIN_PLATE_DIR, "_cloud_panel_%d.png" % idx)
        check_pts = cloud_a_pts if vname == "CloseUp1A" else all_pts
        _verify_in_frame_and_render(
            scene, cam_obj, check_pts, "cloud_" + vname, cpos, tgt, ortho, oscale, p, lens=lens
        )
        panels.append(p)

    out_sheet = os.path.join(MAIN_PLATE_DIR, "clouds_lineup.png")
    _stitch_contact_sheet(panels, 4, 2, out_sheet)
    for p in panels:
        os.remove(p)


def main():
    plates_only = "--plates-only" in sys.argv
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if not plates_only:
        convert_clouds_texture()
        for stem, fbx in UMBRELLA_SPECS:
            convert_umbrella(stem, fbx)
        for stem, fbx in CLOUD_SPECS:
            convert_cloud(stem, fbx)
    render_umbrellas_plate()
    render_clouds_plate()
    log("ALL_DONE")


if __name__ == "__main__":
    main()
