"""Convert the curated Toon City backdrop FBXs into game/assets/toon_city/.

Converts missing Toon City _D.psd textures to PNG in game/assets/textures/ (with
.png.import files), reuses existing Toon City PNGs, imports each curated FBX at
unit metre scale, drops loose vertices/edges, grounds y_min to 0.0, rebinds the
palette atlas material, exports .glb, re-reads the written .glb for bounds /
material / image / TEXCOORD_0 verification, and writes .glb.import pointing to
res://assets/toon_post_import.gd.

Run from WSL via Windows Blender 5.2:
    timeout 180 "/mnt/c/Program Files/Blender Foundation/Blender 5.2/blender.exe" \
        --background --factory-startup --python-exit-code 1 \
        --python "C:\\Users\\chulf\\Gotta-make-my-flight\\.claude\\worktrees\\landside-slice1-assets\\tools\\blender\\landside\\convert_toon_city_backdrop.py" < /dev/null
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
OUT_DIR = os.path.join(ASSETS, "toon_city")
POST_IMPORT = "res://assets/toon_post_import.gd"

TC_ROOT = "C:\\Users\\chulf\\Assets new\\Toon Series\\Toon City"
TC_MODELS = os.path.join(TC_ROOT, "Models")
TC_TEXTURES = os.path.join(TC_ROOT, "Textures")

# Existing PNGs in game/assets/textures/ are preserved; missing PSDs are converted here.
MISSING_TEXTURES = {
    "Tree_5A_D.psd": "tc_tree_5a_d.png",
    "Advertising_1A_D.psd": "tc_advertising_1a_d.png",
    "Brownstone_1A_D.psd": "tc_brownstone_1a_d.png",
    "Brownstone_2A_D.psd": "tc_brownstone_2a_d.png",
    "Building_10A_D.psd": "tc_building_10a_d.png",
    "Skyscraper_1A_D.psd": "tc_skyscraper_1a_d.png",
    "Skyscraper_2A_D.psd": "tc_skyscraper_2a_d.png",
}

# Vendor FBX material name -> (glTF material name, png in game/assets/textures/).
MAT_MAP = {
    "Road_1A_D": ("TC_Road_1A_D", "tc_road_1a_d.png"),
    "Tree_1A_D": ("TC_Tree_1A_D", "tc_tree_1a_d.png"),
    "Tree_3A_D": ("TC_Tree_3A_D", "tc_tree_3a_d.png"),
    "Tree_5A_D": ("TC_Tree_5A_D", "tc_tree_5a_d.png"),
    "Advertising_1A_D": ("TC_Advertising_1A_D", "tc_advertising_1a_d.png"),
    "Brownstone_1A_D": ("TC_Brownstone_1A_D", "tc_brownstone_1a_d.png"),
    "Brownstone_2A_D": ("TC_Brownstone_2A_D", "tc_brownstone_2a_d.png"),
    "Building_4A_D": ("TC_Building_4A_D", "tc_building_4a_d.png"),
    "Building_10A_D": ("TC_Building_10A_D", "tc_building_10a_d.png"),
    "Building_17A_D": ("TC_Building_17A_D", "tc_building_17a_d.png"),
    "Skyscraper_1A_D": ("TC_Skyscraper_1A_D", "tc_skyscraper_1a_d.png"),
    "Skyscraper_2A_D": ("TC_Skyscraper_2A_D", "tc_skyscraper_2a_d.png"),
}

VALID_MATS = {v[0]: v[1] for v in MAT_MAP.values()}

CURATED_FBXS = {
    "tc_highway_fence_1a": "Highway_Fence_1A.fbx",
    "tc_concrete_barrier_2a": "Concrete_Barrier_2A.fbx",
    "tc_metal_fence_3a": "Metal_Fence_3A.fbx",
    "tc_highway_streetsign_1a": "Highway_Streetsign_1A.fbx",
    "tc_highway_streetsign_1b": "Highway_Streetsign_1B.fbx",
    "tc_billboard_1a": "Billboard_1A.fbx",
    "tc_billboard_3a": "Billboard_3A.fbx",
    "tc_tree_1c": "Tree_1C.fbx",
    "tc_tree_4a": "Tree_4A.fbx",
    "tc_tree_5a": "Tree_5A.fbx",
    "tc_tree_5d": "Tree_5D.fbx",
    "tc_bush_1b": "Bush_1B.fbx",
    "tc_bush_2b": "Bush_2B.fbx",
    "tc_brownstone_1a": "Brownstone_1A.fbx",
    "tc_brownstone_2a": "Brownstone_2A.fbx",
    "tc_building_4a": "Building_4A.fbx",
    "tc_building_10a": "Building_10A.fbx",
    "tc_building_17a": "Building_17A.fbx",
    "tc_skyscraper_1a": "Skyscraper_1A.fbx",
    "tc_skyscraper_2a": "Skyscraper_2A.fbx",
}


def log(*args):
    print("TOONCITY", *args, flush=True)


def die(msg):
    print("TOONCITY_FAIL", msg, flush=True)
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


def convert_missing_textures():
    os.makedirs(TEX_DIR, exist_ok=True)
    for psd, png in MISSING_TEXTURES.items():
        dst = os.path.join(TEX_DIR, png)
        src = os.path.join(TC_TEXTURES, psd)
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
        log("TEXTURE %s size=%s channels=%d" % (png, tuple(chk.size), chk.channels))
        bpy.data.images.remove(chk)
        write_texture_import(dst)


def ensure_material(gltf_name, png):
    mat = bpy.data.materials.get(gltf_name)
    if mat is not None:
        return mat
    png_path = os.path.join(TEX_DIR, png)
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


def convert_asset(stem, fbx_name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    fbx_path = os.path.join(TC_MODELS, fbx_name)
    if not os.path.exists(fbx_path):
        die("missing vendor FBX: %s" % fbx_path)
    bpy.ops.import_scene.fbx(filepath=fbx_path)
    bpy.context.view_layer.update()

    objs = list(bpy.context.scene.objects)
    for o in objs:
        if o.animation_data:
            o.animation_data_clear()
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)

    for o in objs:
        if o.type != "MESH":
            die("%s: unexpected non-mesh object %s (%s)" % (stem, o.name, o.type))
        if any(abs(s - 1.0) > 1e-4 for s in o.scale):
            die("%s: %s has non-unit scale %s" % (stem, o.name, tuple(o.scale)))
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

        for slot in o.material_slots:
            if slot.material is None:
                die("%s: %s empty material slot" % (stem, o.name))
            raw = base_name(slot.material.name)
            if raw not in MAT_MAP:
                die("%s: %s unmapped vendor material %s" % (stem, o.name, raw))
            slot.material = ensure_material(*MAT_MAP[raw])

    for m in list(bpy.data.materials):
        if m.users == 0:
            bpy.data.materials.remove(m)
    for im in list(bpy.data.images):
        if im.users == 0:
            bpy.data.images.remove(im)
    bpy.context.view_layer.update()

    # Ground asset cleanly at y_min = 0.0 (Blender world Z = 0.0) by shifting roots.
    ws = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    min_z = min(w.z for w in ws)
    if abs(min_z) > 1e-4:
        for o in objs:
            if o.parent is None:
                o.location.z -= min_z
        bpy.context.view_layer.update()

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

    # Verify written file on disk.
    with open(out, "rb") as fh:
        data = fh.read()
    magic, _ver, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or length != len(data):
        die("invalid GLB: %s" % out)
    jlen = struct.unpack_from("<I", data, 12)[0]
    js = json.loads(data[20 : 20 + jlen])
    mats = sorted(m["name"] for m in js.get("materials", []))
    imgs = [im.get("name", "?") for im in js.get("images", [])]
    if not mats or any(m not in VALID_MATS for m in mats):
        die("%s: invalid materials %s" % (stem, mats))
    if len(imgs) != len(mats):
        die("%s: image count %d != material count %d" % (stem, len(imgs), len(mats)))

    tris = 0
    verts = 0
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            if "TEXCOORD_0" not in prim["attributes"]:
                die("%s: mesh %s missing TEXCOORD_0" % (stem, mesh.get("name")))
            verts += js["accessors"][prim["attributes"]["POSITION"]]["count"]
            tris += js["accessors"][prim["indices"]]["count"] // 3

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=out)
    bpy.context.view_layer.update()
    wpts = [o.matrix_world @ v.co for o in bpy.context.scene.objects if o.type == "MESH" for v in o.data.vertices]
    wlo = (min(p.x for p in wpts), min(p.z for p in wpts), min(-p.y for p in wpts))
    whi = (max(p.x for p in wpts), max(p.z for p in wpts), max(-p.y for p in wpts))
    size = (whi[0] - wlo[0], whi[1] - wlo[1], whi[2] - wlo[2])
    if abs(wlo[1]) > 0.005:
        die("%s: written y_min %.4f != 0.0" % (stem, wlo[1]))

    write_scene_import(out)
    log(
        "WROTE %s bytes=%d verts=%d tris=%d mats=%s imgs=%d texcoord_0=True size=(%.2f,%.2f,%.2f) min_y=%.3f shift_z=%.3f"
        % (stem, len(data), verts, tris, mats, len(imgs), size[0], size[1], size[2], wlo[1], -min_z)
    )


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    convert_missing_textures()
    for stem, fbx in CURATED_FBXS.items():
        convert_asset(stem, fbx)
    log("ALL_DONE count=%d" % len(CURATED_FBXS))


if __name__ == "__main__":
    main()
