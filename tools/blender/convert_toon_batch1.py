"""Convert curated Batch 1 licensed Toon Series FBXs to game/assets/ .glb files and render contact sheets.

Run via headless Windows Blender 5.2 from WSL:
    timeout 180 "/mnt/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" \
        --background --factory-startup --python-exit-code 1 \
        --python "C:\\Users\\chulf\\Gotta-make-my-flight\\.claude\\worktrees\\toon-batch1-assets\\tools\\blender\\convert_toon_batch1.py" < /dev/null

Optional args after `--`:
  --plates-only    Skip conversion and render the 4 contact sheets from existing .glb files
  --skip-plates    Convert and verify .glb files only
  <stem> ...       Convert only the named stems (and skip contact sheets unless all are present)

Covers Batch 1 (decision 08aee606, audit b8b8155e):
- Vehicle variants (TP + 4 Toon City civilian cars -> game/assets/vehicles/ and game/assets/airside/landmarks/)
- Airside cargo & GSE (TI + TP boxes -> game/assets/airside/props/)
- Interior, restroom, cafe/shop, lounge, roof & forecourt dressing (TFP + TI + TCP + TC -> game/assets/decor/)

Drops documented after visual + bounds inspection:
- Paper_Pack_1A.fbx, Paper_Pack_2A.fbx (Toon City): 1.11 m cardboard moving boxes misnamed as cafe clutter
  (Paper_Pack_2A is an identical mesh to Toon Industries Pack_2A).
- Toll_Booth_1A.fbx (Toon City): 16.6 x 16.1 x 6.2 m 4-lane highway toll plaza, wrong scale for terminal forecourt.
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
from mathutils import Euler, Matrix, Quaternion, Vector

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.dont_write_bytecode = True
GAME = os.path.join(REPO, "game")
ASSETS = os.path.join(GAME, "assets")
TEX_DIR = os.path.join(ASSETS, "textures")
TC_MAT_DIR = os.path.join(ASSETS, "toon_city", "materials")
AIR_MAT_DIR = os.path.join(ASSETS, "airside", "props", "materials")
WORKS_DIR = os.path.join(ASSETS, "airside", "props", "works")
BIRDS_DIR = os.path.join(ASSETS, "birds")

SRC = "C:\\Users\\chulf\\Assets new\\Toon Series"
TP = os.path.join(SRC, "Toon Planes Pack")
TC = os.path.join(SRC, "Toon City")
TCP = os.path.join(SRC, "Toon City People")
TI = os.path.join(SRC, "Toon Industries")
TFP = os.path.join(SRC, "Toon Farm Pack")
PACK_ROOTS = {"TP": TP, "TC": TC, "TCP": TCP, "TI": TI, "TFP": TFP}

POST_IMPORT = "res://assets/toon_post_import.gd"
PLATE_DIR = "C:\\Users\\chulf\\Gotta-make-my-flight\\tools\\blender\\out\\toon_batch1"

BOUNDS_TOLERANCE_M = 0.02
FLOOR_TOLERANCE_M = 0.006

# New PSD -> PNG conversions (stored inside REVIEW-TERRITORY under toon_city/materials and airside/props/materials).
NEW_TEXTURES = {
    os.path.join(TC, "Textures", "Car_3B_D.psd"): os.path.join(TC_MAT_DIR, "tc_car_3b_d.png"),
    os.path.join(TC, "Textures", "Car_6D_D.psd"): os.path.join(TC_MAT_DIR, "tc_car_6d_d.png"),
    os.path.join(TC, "Textures", "Car_7D_D.psd"): os.path.join(TC_MAT_DIR, "tc_car_7d_d.png"),
    os.path.join(TC, "Textures", "Car_14C_D.psd"): os.path.join(TC_MAT_DIR, "tc_car_14c_d.png"),
    os.path.join(TC, "Textures", "Building_8A_D.psd"): os.path.join(TC_MAT_DIR, "tc_building_8a_d.png"),
    os.path.join(TI, "Textures", "Forklift_1A_D.psd"): os.path.join(AIR_MAT_DIR, "ti_forklift_1a_d.png"),
    os.path.join(TI, "Textures", "Container_1A_D.psd"): os.path.join(AIR_MAT_DIR, "ti_container_1a_d.png"),
}

# (pack, vendor_material_name) -> (glTF_material_name, kind, png_path)
MATERIALS = {
    ("TP", "Atlas_1A_D"): ("TP_Atlas_1A_D", "opaque", os.path.join(TEX_DIR, "tp_atlas_1a_d.png")),
    ("TP", "Atlas_Simple_1A_D"): ("TP_Atlas_Simple_1A_D", "opaque", os.path.join(TEX_DIR, "tp_atlas_1a_d.png")),
    ("TP", "Atlas_Lights_1A_D"): ("TP_Atlas_Lights_1A_D", "emissive", os.path.join(TEX_DIR, "tp_atlas_lights_1a_d.png")),
    ("TP", "Glass_Vehicles_01A_D"): ("TP_Glass_1A_D", "glass", os.path.join(TEX_DIR, "tp_glass_gradient_1a_d.png")),
    ("TCP", "Atlas_1A_D"): ("TCP_Atlas_1A_D", "opaque", os.path.join(TEX_DIR, "tcp_atlas_1a_d.png")),
    ("TC", "Car_3B_D"): ("TC_Car_3B_D", "opaque", os.path.join(TC_MAT_DIR, "tc_car_3b_d.png")),
    ("TC", "Car_6D_D"): ("TC_Car_6D_D", "opaque", os.path.join(TC_MAT_DIR, "tc_car_6d_d.png")),
    ("TC", "Car_7D_D"): ("TC_Car_7D_D", "opaque", os.path.join(TC_MAT_DIR, "tc_car_7d_d.png")),
    ("TC", "Car_14C_D"): ("TC_Car_14C_D", "opaque", os.path.join(TC_MAT_DIR, "tc_car_14c_d.png")),
    ("TC", "Building_4A_D"): ("TC_Building_4A_D", "opaque", os.path.join(TEX_DIR, "tc_building_4a_d.png")),
    ("TC", "Building_8A_D"): ("TC_Building_8A_D", "opaque", os.path.join(TC_MAT_DIR, "tc_building_8a_d.png")),
    ("TC", "Road_1A_D"): ("TC_Road_1A_D", "opaque", os.path.join(TEX_DIR, "tc_road_1a_d.png")),
    ("TI", "Forklift_1A_D"): ("TI_Forklift_1A_D", "opaque", os.path.join(AIR_MAT_DIR, "ti_forklift_1a_d.png")),
    ("TI", "Container_1A_D"): ("TI_Container_1A_D", "opaque", os.path.join(AIR_MAT_DIR, "ti_container_1a_d.png")),
    ("TI", "Props_2A_D"): ("TC_Props_2A_D", "opaque", os.path.join(TEX_DIR, "tc_props_2a_d.png")),
    ("TI", "Road_1A_D"): ("TI_Road_1A_D", "opaque", os.path.join(WORKS_DIR, "ti_road_1a_d.png")),
    ("TFP", "TFP_Atlas_1A"): ("TFP_Atlas_1A_D", "opaque", os.path.join(BIRDS_DIR, "tfp_atlas_1a_d.png")),
}

# Asset specs: stem -> dict(pack, out_sub, fbx, sheet, scale?, yaw_deg?, center_xz?, dedup_headlights?)
BATCH1 = {
    # --- Sheet 1: Vehicle Variants (TP + 4 Toon City civilian cars) ---
    "tp_van_01b": {"pack": "TP", "out_sub": "vehicles", "fbx": "TP_Van_01B.fbx", "sheet": "vehicles"},
    "tp_van_01c": {"pack": "TP", "out_sub": "vehicles", "fbx": "TP_Van_01C.fbx", "sheet": "vehicles"},
    "tp_loading_truck_01b": {
        "pack": "TP",
        "out_sub": "vehicles",
        "fbx": "TP_Loading_Truck_01B.fbx",
        "sheet": "vehicles",
        "dedup_headlights": "TP_Loading_Truck_01B_Headlights",
    },
    "tp_pick_up_01b": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Pick_Up_01B.fbx", "sheet": "vehicles"},
    "tp_pick_up_01c": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Pick_Up_01C.fbx", "sheet": "vehicles"},
    "tp_bus_01b": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Bus_01B.fbx", "sheet": "vehicles"},
    "tp_bus_01c": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Bus_01C.fbx", "sheet": "vehicles"},
    "tp_cistern_01b": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Cistern_01B.fbx", "sheet": "vehicles"},
    "tp_cistern_01c": {"pack": "TP", "out_sub": "airside/landmarks", "fbx": "TP_Cistern_01C.fbx", "sheet": "vehicles"},
    "tp_loading_truck_02b": {
        "pack": "TP",
        "out_sub": "airside/landmarks",
        "fbx": "TP_Loading_Truck_02B.fbx",
        "sheet": "vehicles",
    },
    "tc_car_3b": {"pack": "TC", "out_sub": "vehicles", "fbx": "Car_3B.fbx", "sheet": "vehicles", "scale": 0.88},
    "tc_car_6e": {"pack": "TC", "out_sub": "vehicles", "fbx": "Car_6E.fbx", "sheet": "vehicles", "scale": 0.88},
    "tc_car_7d": {"pack": "TC", "out_sub": "vehicles", "fbx": "Car_7D.fbx", "sheet": "vehicles", "scale": 0.88},
    "tc_car_14d": {"pack": "TC", "out_sub": "vehicles", "fbx": "Car_14D.fbx", "sheet": "vehicles", "scale": 0.88},

    # --- Sheet 2: Airside Cargo & GSE ---
    "ti_forklift_1a": {"pack": "TI", "out_sub": "airside/props", "fbx": "Forklift_1A.fbx", "sheet": "cargo"},
    "ti_forklift_1b": {"pack": "TI", "out_sub": "airside/props", "fbx": "Forklift_1B.fbx", "sheet": "cargo"},
    "ti_container_1a": {"pack": "TI", "out_sub": "airside/props", "fbx": "Container_1A.fbx", "sheet": "cargo"},
    "ti_container_1b": {"pack": "TI", "out_sub": "airside/props", "fbx": "Container_1B.fbx", "sheet": "cargo"},
    "ti_container_1c": {"pack": "TI", "out_sub": "airside/props", "fbx": "Container_1C.fbx", "sheet": "cargo"},
    "ti_pack_1a": {"pack": "TI", "out_sub": "airside/props", "fbx": "Pack_1A.fbx", "sheet": "cargo", "center_xz": True},
    "ti_pack_2a": {"pack": "TI", "out_sub": "airside/props", "fbx": "Pack_2A.fbx", "sheet": "cargo", "center_xz": True},
    "ti_wooden_pallet_1a": {
        "pack": "TI",
        "out_sub": "airside/props",
        "fbx": "Wooden_Pallet_1A.fbx",
        "sheet": "cargo",
        "center_xz": True,
    },
    "ti_power_box_1a": {
        "pack": "TI",
        "out_sub": "airside/props",
        "fbx": "Power_Box_1A.fbx",
        "sheet": "cargo",
        "scale": 0.85,
        "yaw_deg": 180.0,
        "center_xz": True,
    },
    "tp_box_01a": {"pack": "TP", "out_sub": "airside/props", "fbx": "TP_Box_01A.fbx", "sheet": "cargo"},
    "tp_box_01b": {"pack": "TP", "out_sub": "airside/props", "fbx": "TP_Box_01B.fbx", "sheet": "cargo"},

    # --- Sheet 3: Interior, Restroom, Cafe/Shop & Lounge Dressing ---
    "tfp_bathroom_mirror_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bathroom_Mirror_01A.fbx",
        "sheet": "interior",
        "yaw_deg": 90.0,
        "center_xz": True,
    },
    "tfp_bathroom_towel_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bathroom_Towel_01A.fbx",
        "sheet": "interior",
        "scale": 0.80,
        "center_xz": True,
    },
    "tfp_bathroom_toilet_paper_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bathroom_Toilet_Paper_01A.fbx",
        "sheet": "interior",
        "scale": 0.65,
        "center_xz": True,
    },
    "tfp_soap_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Soap_01A.fbx",
        "sheet": "interior",
        "scale": 0.65,
        "center_xz": True,
    },
    "tfp_bottle_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bottle_01A.fbx",
        "sheet": "interior",
        "scale": 0.75,
        "center_xz": True,
    },
    "tfp_bottle_02a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bottle_02A.fbx",
        "sheet": "interior",
        "scale": 0.75,
        "center_xz": True,
    },
    "tfp_bread_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bread_01A.fbx",
        "sheet": "interior",
        "center_xz": True,
    },
    "tfp_books_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Books_01A.fbx",
        "sheet": "interior",
        "scale": 0.75,
        "center_xz": True,
    },
    "tfp_tv_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_TV_01A.fbx",
        "sheet": "interior",
        "yaw_deg": 90.0,
        "center_xz": True,
    },
    "tfp_bookshelf_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Bookshelf_01A.fbx",
        "sheet": "interior",
        "yaw_deg": 90.0,
        "center_xz": True,
    },
    "tfp_rug_01a": {
        "pack": "TFP",
        "out_sub": "decor",
        "fbx": "TFP_Rug_01A.fbx",
        "sheet": "interior",
        "center_xz": True,
    },
    "ti_extinguisher_1a": {
        "pack": "TI",
        "out_sub": "decor",
        "fbx": "Extinguisher_1A.fbx",
        "sheet": "interior",
        "scale": 0.85,
        "center_xz": True,
    },
    "tcp_briefcase_01a": {
        "pack": "TCP",
        "out_sub": "decor",
        "fbx": "TCP_Briefcase_01A.fbx",
        "sheet": "interior",
        "center_xz": True,
    },
    "tcp_briefcase_01b": {
        "pack": "TCP",
        "out_sub": "decor",
        "fbx": "TCP_Briefcase_01B.fbx",
        "sheet": "interior",
        "center_xz": True,
    },

    # --- Sheet 4: Roof & Forecourt ---
    "tc_air_conditioner_1a": {
        "pack": "TC",
        "out_sub": "decor",
        "fbx": "Air_Conditioner_1A.fbx",
        "sheet": "roof",
        "yaw_deg": 180.0,
        "center_xz": True,
    },
    "tc_air_conditioner_2a": {
        "pack": "TC",
        "out_sub": "decor",
        "fbx": "Air_Conditioner_2A.fbx",
        "sheet": "roof",
        "yaw_deg": 180.0,
        "center_xz": True,
    },
    "tc_air_vent_1a": {"pack": "TC", "out_sub": "decor", "fbx": "Air_Vent_1A.fbx", "sheet": "roof", "center_xz": True},
    "tc_umbrella_1a": {"pack": "TC", "out_sub": "decor", "fbx": "Umbrella_1A.fbx", "sheet": "roof", "scale": 0.60},
    "tc_umbrella_2a": {"pack": "TC", "out_sub": "decor", "fbx": "Umbrella_2A.fbx", "sheet": "roof", "scale": 0.58},
    "tc_bicycle_stand_1a": {
        "pack": "TC",
        "out_sub": "decor",
        "fbx": "Bicycle_Stand_1A.fbx",
        "sheet": "roof",
        "scale": 0.65,
        "center_xz": True,
    },
    "tc_hydrant_1a": {"pack": "TC", "out_sub": "decor", "fbx": "Hydrant_1A.fbx", "sheet": "roof", "scale": 0.55},
}


def log(*a):
    print("BATCH1", *a, flush=True)


def die(msg):
    print("BATCH1_FAIL", msg, flush=True)
    sys.exit(1)


def base_name(name):
    return re.sub(r"\.\d{3}$", "", name)


def glb_path_for(stem):
    return os.path.join(ASSETS, BATCH1[stem]["out_sub"], stem + ".glb")


# ---------------------------------------------------------------- textures & materials


def write_texture_import(png_path):
    imp = png_path + ".import"
    if os.path.exists(imp):
        return
    with open(imp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(
            '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
            "compress/mode=0\nmipmaps/generate=true\ndetect_3d/compress_to=0\n"
        )


def convert_textures():
    for src, dst in NEW_TEXTURES.items():
        if not os.path.exists(src):
            die("missing vendor PSD: %s" % src)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        img = bpy.data.images.load(src)
        if img.size[0] == 0 or img.size[1] == 0:
            die("PSD did not decode: %s" % src)
        img.filepath_raw = dst
        img.file_format = "PNG"
        img.save()
        bpy.data.images.remove(img)
        chk = bpy.data.images.load(dst)
        if chk.size[0] == 0 or chk.size[1] == 0:
            die("saved PNG unreadable: %s" % dst)
        log("TEXTURE %s size=%s channels=%d" % (os.path.relpath(dst, REPO).replace("\\", "/"), tuple(chk.size), chk.channels))
        bpy.data.images.remove(chk)
        write_texture_import(dst)


def ensure_material(gltf_name, kind, png_path):
    mat = bpy.data.materials.get(gltf_name)
    if mat is not None:
        return mat
    if not os.path.exists(png_path):
        die("atlas PNG missing for %s: %s" % (gltf_name, png_path))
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
    if kind == "glass":
        bsdf.inputs["Alpha"].default_value = 0.29
        bsdf.inputs["Roughness"].default_value = 0.2
        mat.surface_render_method = "BLENDED"
    elif kind == "emissive":
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return mat


def rebind_materials(pack, stem, objs):
    for o in objs:
        if o.type != "MESH":
            continue
        for slot in o.material_slots:
            if slot.material is None:
                die("%s: %s has empty material slot" % (stem, o.name))
            key = (pack, base_name(slot.material.name))
            if key not in MATERIALS:
                die("%s: unmapped material %s on %s" % (stem, key, o.name))
            slot.material = ensure_material(*MATERIALS[key])
    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    used_imgs = {
        n.image
        for o in objs
        if o.type == "MESH"
        for s in o.material_slots
        if s.material and s.material.use_nodes
        for n in s.material.node_tree.nodes
        if n.type == "TEX_IMAGE" and n.image is not None
    }
    for im in list(bpy.data.images):
        if im not in used_imgs:
            im.use_fake_user = False
            bpy.data.images.remove(im)


# ---------------------------------------------------------------- geometry cleanup & normalization


def clean_headlights_dups(stem, target_name, objs):
    """Remove inward-facing duplicate coplanar faces from TP_Loading_Truck_01B_Headlights."""
    targets = [o for o in objs if o.type == "MESH" and base_name(o.name) == target_name]
    if len(targets) != 1:
        die("%s: expected 1 %s mesh, found %d" % (stem, target_name, len(targets)))
    o = targets[0]
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.normal_update()
    by_verts = {}
    for f in bm.faces:
        key = tuple(sorted(tuple(round(c, 4) for c in v.co) for v in f.verts))
        by_verts.setdefault(key, []).append(f)
    pod_centers = {}
    for sign_x in (-1, 1):
        pts = [v.co for v in bm.verts if v.co.x * sign_x > 0.0]
        pod_centers[sign_x] = sum(pts, Vector((0.0, 0.0, 0.0))) / len(pts)
    doomed = []
    for fs in by_verts.values():
        if len(fs) < 2:
            continue
        ctr = fs[0].calc_center_median()
        pod = pod_centers[1 if ctr.x >= 0.0 else -1]
        fs_sorted = sorted(fs, key=lambda f: f.normal.dot(f.calc_center_median() - pod), reverse=True)
        doomed.extend(fs_sorted[1:])
    if not doomed:
        bm.free()
        die("%s: expected duplicate headlight faces on %s, found 0" % (stem, target_name))
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.normal_update()
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()
    log("HEADLIGHT_DEDUP %s removed=%d" % (stem, len(doomed)))


def drop_lods_and_clean(stem, objs):
    for o in list(objs):
        if "_LOD1" in o.name or "_LOD2" in o.name or "Collider" in o.name or "UCX_" in o.name:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in list(bpy.context.scene.objects):
        if o.type == "EMPTY" and not o.children:
            bpy.data.objects.remove(o, do_unlink=True)
    objs = list(bpy.context.scene.objects)
    for o in objs:
        if o.name.endswith("_LOD0"):
            base = o.name[: -len("_LOD0")]
            o.name = base + "_Mesh" if bpy.data.objects.get(base) else base
        if o.animation_data:
            o.animation_data_clear()
        if o.type != "MESH":
            die("%s: unexpected object type %s (%s)" % (stem, o.type, o.name))
        while len(o.data.uv_layers) > 1:
            o.data.uv_layers.remove(o.data.uv_layers[-1])
        if len(o.data.uv_layers) != 1:
            die("%s: %s has %d UV layers, expected 1" % (stem, o.name, len(o.data.uv_layers)))
        while o.data.color_attributes:
            o.data.color_attributes.remove(o.data.color_attributes[0])
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.to_mesh(o.data)
        bm.free()
        o.data.update()
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    bpy.context.view_layer.update()
    return list(bpy.context.scene.objects)


def world_verts(objs):
    return [o.matrix_world @ v.co for o in objs if o.type == "MESH" for v in o.data.vertices]


def transform_roots(objs, spec):
    """Apply yaw (Blender Z / Godot Y), uniform scale about origin, XZ centering, and Z grounding."""
    yaw = spec.get("yaw_deg", 0.0)
    if abs(yaw) > 1e-4:
        rot_m = Matrix.Rotation(math.radians(yaw), 4, "Z")
        for o in objs:
            if o.parent is None:
                o.matrix_world = rot_m @ o.matrix_world
        bpy.context.view_layer.update()

    k = spec.get("scale", 1.0)
    if abs(k - 1.0) > 1e-6:
        scl_m = Matrix.Scale(k, 4)
        for o in objs:
            if o.parent is None:
                o.matrix_world = scl_m @ o.matrix_world
        bpy.context.view_layer.update()

    if spec.get("center_xz"):
        ws = world_verts(objs)
        cx = 0.5 * (min(w.x for w in ws) + max(w.x for w in ws))
        cy = 0.5 * (min(w.y for w in ws) + max(w.y for w in ws))
        shift = Matrix.Translation(Vector((-cx, -cy, 0.0)))
        for o in objs:
            if o.parent is None:
                o.matrix_world = shift @ o.matrix_world
        bpy.context.view_layer.update()

    ws = world_verts(objs)
    min_z = min(w.z for w in ws)
    if abs(min_z) > 1e-4:
        shift_z = Matrix.Translation(Vector((0.0, 0.0, -min_z)))
        for o in objs:
            if o.parent is None:
                o.matrix_world = shift_z @ o.matrix_world
        bpy.context.view_layer.update()


def bake_non_unit_scales(stem, objs):
    """Bake any non-unit world scale parent-first into mesh data, preserving node pivots/rotations."""
    def depth(o):
        d = 0
        while o.parent is not None:
            o, d = o.parent, d + 1
        return d

    order = sorted([o for o in objs if o.type == "MESH"], key=depth)
    before = {o: o.matrix_world.copy() for o in order}
    baked = []
    for o in order:
        loc, rot, scl = before[o].decompose()
        if all(abs(s - 1.0) < 1e-5 for s in scl):
            o.matrix_world = before[o]
            continue
        recomposed = Matrix.LocRotScale(loc, rot, scl)
        shear = max(abs(recomposed[i][j] - before[o][i][j]) for i in range(4) for j in range(4))
        if shear > 1e-5:
            die("%s: %s has sheared transform (%.2e)" % (stem, o.name, shear))
        if o.data.users > 1:
            o.data = o.data.copy()
        o.data.transform(Matrix.Diagonal(scl).to_4x4())
        if before[o].determinant() < 0.0:
            bm = bmesh.new()
            bm.from_mesh(o.data)
            for f in bm.faces:
                f.normal_flip()
            bm.normal_update()
            bm.to_mesh(o.data)
            bm.free()
        o.data.update()
        o.matrix_world = Matrix.Translation(loc) @ rot.to_matrix().to_4x4()
        baked.append(o.name)
        bpy.context.view_layer.update()
    if baked:
        log("BAKED_SCALE %s parts=%s" % (stem, baked))


# ---------------------------------------------------------------- GLB re-read & import file


def parse_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    magic, _ver, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or length != len(data):
        die("not a valid GLB: %s" % path)
    jlen, _jtype = struct.unpack_from("<II", data, 12)
    return json.loads(data[20 : 20 + jlen]), data


def node_matrix(nd):
    if "matrix" in nd:
        m = nd["matrix"]
        return Matrix([[m[c * 4 + r] for c in range(4)] for r in range(4)])
    t = nd.get("translation", [0, 0, 0])
    r = nd.get("rotation", [0, 0, 0, 1])
    s = nd.get("scale", [1, 1, 1])
    q = Quaternion((r[3], r[0], r[1], r[2]))
    return Matrix.Translation(Vector(t)) @ q.to_matrix().to_4x4() @ Matrix.Diagonal((s[0], s[1], s[2], 1.0))


def glb_accessor(data, js, index):
    jlen = struct.unpack_from("<I", data, 12)[0]
    bin_start = 20 + jlen + 8
    acc = js["accessors"][index]
    view = js["bufferViews"][acc["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    if acc["componentType"] != 5126:
        die("accessor %d is not float" % index)
    stride = view.get("byteStride", 4 * width)
    base = bin_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return [struct.unpack_from("<%df" % width, data, base + i * stride) for i in range(acc["count"])]


def glb_indices(data, js, index):
    jlen = struct.unpack_from("<I", data, 12)[0]
    bin_start = 20 + jlen + 8
    acc = js["accessors"][index]
    view = js["bufferViews"][acc["bufferView"]]
    fmt = {5121: "B", 5123: "H", 5125: "I"}[acc["componentType"]]
    base = bin_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return list(struct.unpack_from("<%d%s" % (acc["count"], fmt), data, base))


def glb_bounds(js):
    lo = Vector((math.inf,) * 3)
    hi = Vector((-math.inf,) * 3)
    nodes = js.get("nodes", [])
    roots = js["scenes"][js.get("scene", 0)]["nodes"]

    def walk(i, parent):
        nd = nodes[i]
        world = parent @ node_matrix(nd)
        if "mesh" in nd:
            for prim in js["meshes"][nd["mesh"]]["primitives"]:
                acc = js["accessors"][prim["attributes"]["POSITION"]]
                mn, mx = acc["min"], acc["max"]
                for cx in (mn[0], mx[0]):
                    for cy in (mn[1], mx[1]):
                        for cz in (mn[2], mx[2]):
                            w = world @ Vector((cx, cy, cz))
                            for k in range(3):
                                lo[k] = min(lo[k], w[k])
                                hi[k] = max(hi[k], w[k])
        for c in nd.get("children", []):
            walk(c, world)

    for r in roots:
        walk(r, Matrix.Identity(4))
    return lo, hi


def scene_bounds_yup(objs):
    lo = Vector((math.inf,) * 3)
    hi = Vector((-math.inf,) * 3)
    for w in world_verts(objs):
        y = Vector((w.x, w.z, -w.y))
        for k in range(3):
            lo[k] = min(lo[k], y[k])
            hi[k] = max(hi[k], y[k])
    return lo, hi


def write_scene_import(glb_path):
    path = glb_path + ".import"
    line = 'import_script/path="%s"' % POST_IMPORT
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            text = f.read()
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
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def convert_one(stem, spec):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    fbx_path = os.path.join(PACK_ROOTS[spec["pack"]], "Models", spec["fbx"])
    if not os.path.exists(fbx_path):
        die("%s: missing FBX %s" % (stem, fbx_path))
    bpy.ops.import_scene.fbx(filepath=fbx_path)
    bpy.context.view_layer.update()

    objs = drop_lods_and_clean(stem, list(bpy.context.scene.objects))
    if "dedup_headlights" in spec:
        clean_headlights_dups(stem, spec["dedup_headlights"], objs)
    rebind_materials(spec["pack"], stem, objs)
    transform_roots(objs, spec)
    bake_non_unit_scales(stem, objs)
    bpy.context.view_layer.update()

    mats = sorted({s.material.name for o in objs if o.type == "MESH" for s in o.material_slots})
    imgs = sorted(i.name for i in bpy.data.images if i.users > 0)
    verts = sum(len(o.data.vertices) for o in objs if o.type == "MESH")
    s_lo, s_hi = scene_bounds_yup(objs)

    out = glb_path_for(stem)
    os.makedirs(os.path.dirname(out), exist_ok=True)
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

    js, data = parse_glb(out)
    f_mats = sorted(m["name"] for m in js.get("materials", []))
    f_imgs = len(js.get("images", []))
    f_anims = [a["name"] for a in js.get("animations", [])]
    f_lo, f_hi = glb_bounds(js)
    size = f_hi - f_lo

    if not f_mats or f_mats != mats:
        die("%s: file materials %s != scene %s" % (stem, f_mats, mats))
    if f_imgs < 1 or f_imgs != len(imgs):
        die("%s: file images %d != scene %d (%s)" % (stem, f_imgs, len(imgs), imgs))
    if f_anims:
        die("%s: unexpected animations %s" % (stem, f_anims))
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            if prim.get("mode", 4) != 4 or "TEXCOORD_0" not in prim["attributes"]:
                die("%s: mesh %s primitive missing triangles or TEXCOORD_0" % (stem, mesh.get("name")))
            if any(k.startswith("COLOR_") for k in prim["attributes"]):
                die("%s: unexpected vertex color in %s" % (stem, mesh.get("name")))
    neg_nodes = [nd.get("name", str(i)) for i, nd in enumerate(js.get("nodes", [])) if node_matrix(nd).determinant() <= 0.0]
    if neg_nodes:
        die("%s: negative-determinant nodes %s" % (stem, neg_nodes))
    for k in range(3):
        if abs(f_lo[k] - s_lo[k]) > BOUNDS_TOLERANCE_M or abs(f_hi[k] - s_hi[k]) > BOUNDS_TOLERANCE_M:
            die("%s: file bounds %s..%s != scene %s..%s" % (stem, tuple(f_lo), tuple(f_hi), tuple(s_lo), tuple(s_hi)))
    if abs(f_lo.y) > FLOOR_TOLERANCE_M:
        die("%s: bottom y=%.4f != 0.0" % (stem, f_lo.y))
    if "dedup_headlights" in spec:
        coplanar_dups = 0
        for mesh in js.get("meshes", []):
            for prim in mesh["primitives"]:
                pos = glb_accessor(data, js, prim["attributes"]["POSITION"])
                idx = glb_indices(data, js, prim["indices"])
                seen = set()
                for t in range(0, len(idx), 3):
                    tri = tuple(sorted(tuple(round(c, 4) for c in pos[idx[t + m]]) for m in range(3)))
                    if tri in seen:
                        coplanar_dups += 1
                    else:
                        seen.add(tri)
        log("COPLANAR_FILE %s duplicate_tris=%d" % (stem, coplanar_dups))
        if coplanar_dups:
            die("%s: written file still has %d duplicate coplanar tris" % (stem, coplanar_dups))

    write_scene_import(out)
    log(
        "CONVERTED %s path=%s bytes=%d verts=%d mats=%s imgs=%d size_xyz=(%.3f,%.3f,%.3f) min_y=%.4f"
        % (
            stem,
            os.path.relpath(out, REPO).replace("\\", "/"),
            len(data),
            verts,
            f_mats,
            f_imgs,
            size.x,
            size.y,
            size.z,
            f_lo.y,
        )
    )
    return size


# ---------------------------------------------------------------- contact sheet rendering (from written GLBs)

FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "D": ["11100", "10010", "10001", "10001", "10001", "10010", "11100"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "J": ["00111", "00010", "00010", "00010", "10010", "10010", "01100"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
    "_": ["00000", "00000", "00000", "00000", "00000", "00000", "11111"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    "[": ["01110", "01000", "01000", "01000", "01000", "01000", "01110"],
    "]": ["01110", "00010", "00010", "00010", "00010", "00010", "01110"],
    ":": ["00000", "01100", "01100", "00000", "01100", "01100", "00000"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    "+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
    " ": ["00000"] * 7,
}


def draw_text(buf, w, h, x0, y_top, text, scale=2, fg=(0.08, 0.09, 0.12, 1.0), bg=(0.97, 0.98, 0.99, 0.92)):
    """Stamp crisp bitmap text into an RGBA float list (row 0 = bottom in Blender image buffers)."""
    text = text.upper()
    pad_x, pad_y = 6, 4
    tw = len(text) * 6 * scale + pad_x * 2
    th = 7 * scale + pad_y * 2
    for py in range(th):
        iy = h - 1 - (y_top + py)
        if iy < 0 or iy >= h:
            continue
        for px in range(tw):
            ix = x0 + px
            if ix < 0 or ix >= w:
                continue
            off = (iy * w + ix) * 4
            buf[off : off + 4] = bg
    for ci, ch in enumerate(text):
        glyph = FONT_5X7.get(ch, FONT_5X7[" "])
        cx0 = x0 + pad_x + ci * 6 * scale
        for gy, row in enumerate(glyph):
            for gx, bit in enumerate(row):
                if bit != "1":
                    continue
                for sy in range(scale):
                    iy = h - 1 - (y_top + pad_y + gy * scale + sy)
                    if iy < 0 or iy >= h:
                        continue
                    for sx in range(scale):
                        ix = cx0 + gx * scale + sx
                        if ix < 0 or ix >= w:
                            continue
                        off = (iy * w + ix) * 4
                        buf[off : off + 4] = fg


def _setup_studio(res_x=480, res_y=400):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    avail = [e.identifier for e in scene.render.bl_rna.properties["engine"].enum_items]
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in avail else "BLENDER_EEVEE"
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.93, 0.94, 0.96, 1.0)
        bg.inputs[1].default_value = 0.95
    for nm, rot, en, col in [
        ("KeySun", (48.0, 14.0, -35.0), 2.3, (1.0, 0.99, 0.96)),
        ("FillSun", (-35.0, -25.0, 145.0), 1.15, (0.88, 0.93, 1.0)),
    ]:
        ldata = bpy.data.lights.new(nm, type="SUN")
        ldata.energy = en
        ldata.color = col
        lobj = bpy.data.objects.new(nm, ldata)
        lobj.rotation_euler = Euler(tuple(math.radians(a) for a in rot), "XYZ")
        scene.collection.objects.link(lobj)
    cam_data = bpy.data.cameras.new("PlateCam")
    cam_obj = bpy.data.objects.new("PlateCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj
    return scene, cam_obj


def _add_ref_cube(location, size=1.0):
    bpy.ops.mesh.primitive_cube_add(size=size, location=(location[0], location[1], location[2] + size * 0.5))
    cube = bpy.context.active_object
    cube.name = "RefCube"
    mat = bpy.data.materials.new("RefCubeMat")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.20, 0.36, 0.72, 1.0) if size >= 0.5 else (0.12, 0.65, 0.75, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.7
    cube.data.materials.append(mat)
    return cube


def _import_glb(path, offset_xyz=(0.0, 0.0, 0.0)):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    bpy.context.view_layer.update()
    added = [o for o in bpy.context.scene.objects if o not in before]
    for r in [o for o in added if o.parent not in added]:
        r.location = (r.location.x + offset_xyz[0], r.location.y + offset_xyz[1], r.location.z + offset_xyz[2])
    bpy.context.view_layer.update()
    meshes = [o for o in added if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    return meshes, pts


def _render_checked(scene, cam_obj, pts, view_tag, cam_pos, target, ortho, ortho_scale, out_png, lens=42.0):
    cam_obj.data.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam_obj.data.ortho_scale = ortho_scale
    else:
        cam_obj.data.lens = lens
    cam_obj.data.clip_start = 0.01
    cam_obj.data.clip_end = 500.0
    cam_obj.location = Vector(cam_pos)
    fwd = (Vector(target) - Vector(cam_pos)).normalized()
    world_up = Vector((0.0, 1.0, 0.0)) if abs(fwd.z) > 0.99 else Vector((0.0, 0.0, 1.0))
    cx = fwd.cross(world_up).normalized()
    cy = cx.cross(fwd).normalized()
    cam_obj.rotation_euler = Matrix((cx, cy, -fwd)).transposed().to_euler()
    bpy.context.view_layer.update()

    us, vs = [], []
    for p in pts:
        ndc = world_to_camera_view(scene, cam_obj, p)
        us.append(ndc.x)
        vs.append(ndc.y)
        if ndc.z <= 0.0:
            die("PROBE_INVALID %s: vertex behind camera (z=%.3f)" % (view_tag, ndc.z))
    u_min, u_max = min(us), max(us)
    v_min, v_max = min(vs), max(vs)
    if u_min < 0.02 or u_max > 0.98 or v_min < 0.02 or v_max > 0.98:
        die("PROBE_INVALID %s: subject clipped frame u=[%.3f,%.3f] v=[%.3f,%.3f]" % (view_tag, u_min, u_max, v_min, v_max))

    center = sum(pts, Vector((0.0, 0.0, 0.0))) / len(pts)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    hit, hit_loc, _, _, hit_obj, _ = scene.ray_cast(depsgraph, cam_obj.location, (center - cam_obj.location).normalized())
    if hit and hit_obj and hit_obj.name == "RefCube":
        die("PROBE_INVALID %s: RefCube occludes subject center at %s" % (view_tag, tuple(hit_loc)))

    log("IN_FRAME %s u=[%.3f,%.3f] v=[%.3f,%.3f]" % (view_tag, u_min, u_max, v_min, v_max))
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)


def _render_asset_pair(glb_path, stem, tmp_prefix):
    """Render Front-3/4 + Side orthographic pair of a written .glb beside a reference cube."""
    scene, cam_obj = _setup_studio(480, 380)
    _meshes, pts = _import_glb(glb_path)
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    sz = hi - lo
    ctr = (lo + hi) * 0.5
    max_dim = max(sz.x, sz.y, sz.z)
    cube_sz = 1.0 if max_dim >= 0.50 else 0.10
    # Place reference cube cleanly to the left (-X) and slightly back (+Y in Blender = -Z in Godot)
    cube_pos = (lo.x - cube_sz * 0.85, lo.y - cube_sz * 0.25, 0.0)
    _add_ref_cube(cube_pos, size=cube_sz)

    # Front-3/4 perspective (in Blender, Godot +Z is Blender -Y; camera at +X, -Y, +Z sees front-right)
    all_pts = pts + [
        Vector((cube_pos[0] - cube_sz * 0.5, cube_pos[1] - cube_sz * 0.5, 0.0)),
        Vector((cube_pos[0] + cube_sz * 0.5, cube_pos[1] + cube_sz * 0.5, cube_sz)),
    ]
    alo = Vector((min(p.x for p in all_pts), min(p.y for p in all_pts), min(p.z for p in all_pts)))
    ahi = Vector((max(p.x for p in all_pts), max(p.y for p in all_pts), max(p.z for p in all_pts)))
    actr = (alo + ahi) * 0.5
    rad = max((ahi - alo).length * 0.5, 0.15)
    p34 = tmp_prefix + "_34.png"
    cam34 = actr + Vector((0.72, -0.95, 0.52)).normalized() * (rad * 3.1)
    _render_checked(scene, cam_obj, pts, stem + "_34", cam34, actr, False, 0.0, p34, lens=40.0)

    # Side orthographic from +X (shows full length along Blender Y / Godot Z, height along Z, plus cube beside)
    pside = tmp_prefix + "_side.png"
    side_span = max(sz.y, sz.z, cube_sz) * 1.45
    camside = (hi.x + max(sz.x, 2.0) * 3.0, ctr.y, ctr.z)
    _render_checked(scene, cam_obj, pts, stem + "_side", camside, ctr, True, side_span, pside)

    # Combine 3/4 + Side horizontally and stamp label
    i34 = bpy.data.images.load(p34)
    isd = bpy.data.images.load(pside)
    pw, ph = i34.size[0], i34.size[1]
    tw = pw * 2
    buf = [0.93] * (tw * ph * 4)
    p34_px = list(i34.pixels)
    psd_px = list(isd.pixels)
    for y in range(ph):
        row34 = p34_px[y * pw * 4 : (y + 1) * pw * 4]
        rowsd = psd_px[y * pw * 4 : (y + 1) * pw * 4]
        buf[(y * tw) * 4 : (y * tw + pw) * 4] = row34
        buf[(y * tw + pw) * 4 : (y * tw + tw) * 4] = rowsd
    label = "%s [%.2fx%.2fx%.2fM] CUBE:%.1fM" % (stem, sz.x, sz.z, sz.y, cube_sz)
    draw_text(buf, tw, ph, 10, 8, label, scale=2)
    bpy.data.images.remove(i34)
    bpy.data.images.remove(isd)
    os.remove(p34)
    os.remove(pside)
    return buf, tw, ph


def _render_lineup_panel(entries, title, width, height, tmp_png):
    """Render a true-scale group lineup of written .glb assets beside a 1 m cube."""
    scene, cam_obj = _setup_studio(width, height)
    _add_ref_cube((0.0, 0.0, 0.0), size=1.0)
    x_cursor = 1.6
    all_pts = []
    for glb_path in entries:
        before = set(bpy.context.scene.objects)
        bpy.ops.import_scene.gltf(filepath=glb_path)
        bpy.context.view_layer.update()
        added = [o for o in bpy.context.scene.objects if o not in before]
        meshes = [o for o in added if o.type == "MESH"]
        pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
        lo_x = min(p.x for p in pts)
        hi_x = max(p.x for p in pts)
        shift_x = x_cursor - lo_x
        for r in [o for o in added if o.parent not in added]:
            r.location.x += shift_x
        bpy.context.view_layer.update()
        pts2 = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
        all_pts.extend(pts2)
        x_cursor += (hi_x - lo_x) + max(0.30, min(1.0, (hi_x - lo_x) * 0.22))

    alo = Vector((min(-0.6, min(p.x for p in all_pts)), min(p.y for p in all_pts), min(p.z for p in all_pts)))
    ahi = Vector((max(p.x for p in all_pts), max(p.y for p in all_pts), max(1.0, max(p.z for p in all_pts))))
    ctr = Vector((0.5 * (alo.x + ahi.x), 0.5 * (alo.y + ahi.y), 0.45 * (alo.z + ahi.z)))
    span_x = ahi.x - alo.x
    cam_dist = max(span_x * 1.15, (ahi.z - alo.z) * 2.5, 6.0)
    cam_pos = (ctr.x, -cam_dist, max(ahi.z * 1.5, cam_dist * 0.28))
    _render_checked(scene, cam_obj, all_pts, title + "_lineup", cam_pos, ctr, False, 0.0, tmp_png, lens=32.0)
    img = bpy.data.images.load(tmp_png)
    px = list(img.pixels)
    draw_text(px, width, height, 14, 10, title + " [TRUE 1:1 SCALE WITH 1.0M BLUE CUBE]", scale=2)
    bpy.data.images.remove(img)
    os.remove(tmp_png)
    return px


def build_contact_sheet(sheet_key, sheet_filename, title, stems, cols, extra_paths=()):
    os.makedirs(PLATE_DIR, exist_ok=True)
    items = [(s, glb_path_for(s)) for s in stems]
    for stem_ex, path_ex in extra_paths:
        items.append((stem_ex, path_ex))

    tiles = []
    tw = th = 0
    for idx, (stem, path) in enumerate(items):
        buf, tw, th = _render_asset_pair(path, stem, os.path.join(PLATE_DIR, "_tmp_%s_%d" % (sheet_key, idx)))
        tiles.append(buf)

    rows = math.ceil(len(tiles) / cols)
    sheet_w = tw * cols
    lineup_h = 460
    sheet_h = th * rows + lineup_h
    sheet_px = [0.85] * (sheet_w * sheet_h * 4)

    for idx, tile in enumerate(tiles):
        r = idx // cols
        c = idx % cols
        # Top row sits near top of sheet; lineup sits at bottom (row y = 0..lineup_h)
        y_start = lineup_h + (rows - 1 - r) * th
        x_start = c * tw
        for y in range(th):
            dst = ((y_start + y) * sheet_w + x_start) * 4
            src = y * tw * 4
            sheet_px[dst : dst + tw * 4] = tile[src : src + tw * 4]

    lineup_paths = [p for _s, p in items]
    lineup_px = _render_lineup_panel(lineup_paths, title, sheet_w, lineup_h, os.path.join(PLATE_DIR, "_tmp_%s_lineup.png" % sheet_key))
    sheet_px[0 : sheet_w * lineup_h * 4] = lineup_px

    out_png = os.path.join(PLATE_DIR, sheet_filename)
    img = bpy.data.images.new(sheet_filename, width=sheet_w, height=sheet_h, alpha=True)
    img.pixels.foreach_set(sheet_px)
    img.filepath_raw = out_png
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    log("PLATE_WROTE %s size=%dx%d" % (out_png, sheet_w, sheet_h))


def render_all_sheets():
    veh = [s for s, v in BATCH1.items() if v["sheet"] == "vehicles"]
    cargo = [s for s, v in BATCH1.items() if v["sheet"] == "cargo"]
    interior = [s for s, v in BATCH1.items() if v["sheet"] == "interior"]
    roof = [s for s, v in BATCH1.items() if v["sheet"] == "roof"]

    build_contact_sheet(
        "vehicles",
        "01_vehicles_sheet.png",
        "BATCH1 VEHICLES + TP_SUV_01A REF",
        veh,
        3,
        extra_paths=[("ref_tp_suv_01a", os.path.join(ASSETS, "vehicles", "tp_suv_01a.glb"))],
    )
    build_contact_sheet("cargo", "02_airside_cargo_sheet.png", "BATCH1 AIRSIDE CARGO & GSE", cargo, 3)
    build_contact_sheet("interior", "03_interior_props_sheet.png", "BATCH1 INTERIOR & LOUNGE PROPS", interior, 3)
    build_contact_sheet("roof", "04_roof_forecourt_sheet.png", "BATCH1 ROOF & FORECOURT", roof, 3)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    plates_only = "--plates-only" in argv
    skip_plates = "--skip-plates" in argv
    stems = [a for a in argv if not a.startswith("--")]
    unknown = [s for s in stems if s not in BATCH1]
    if unknown:
        die("unknown stems: %s" % unknown)

    if not plates_only:
        convert_textures()
        target_stems = stems or list(BATCH1)
        for s in target_stems:
            convert_one(s, BATCH1[s])
        log("CONVERT_DONE count=%d" % len(target_stems))

    if not skip_plates and (not stems or plates_only):
        render_all_sheets()
    log("ALL_DONE")


if __name__ == "__main__":
    main()
