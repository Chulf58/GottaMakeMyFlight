"""Render one square build-menu thumbnail per placeable build item.

Run (headless, reproducible):
  blender.exe --background --factory-startup --python-exit-code 1 --python \
    'C:\\Users\\chulf\\Gotta-make-my-flight\\tools\\blender\\thumbnails\\render_kit_thumbnails.py' \
    [-- --force] [-- item ...]

Each item is drawn from its interior kit .glb in game/assets/interior/ (the pieces
game/build/view/interior_kit.gd uses), or for a piece named with a folder
("landside/tp_curb_bay_01a") from that .glb under game/assets/, framed by one orthographic 3/4 camera at a
fixed direction, at one scale per footprint class, on a transparent background.
Writes 256x256 PNGs to game/assets/ui/thumbnails/<item>.png and a manifest of the
source .glb hashes there; an item re-renders only when a source hash (or STYLE)
changes, or with --force. The contact sheet goes to
tools/blender/out/thumbnails/contact_sheet.png (gitignored).

Toon look: the glTF carries no images, so every material is rebound by name to its
atlas in game/assets/textures/. Surfaces are shaded with an emission-only node tree
that copies game/shaders/toon.gdshader: albedo times (the vendor ramp looked up at
the half-Lambert term of the game's sun direction, plus a flat ambient). No specular,
no PBR. Lights are unshaded, glass is the atlas gradient at the game's 0.29 alpha.
The outline is Freestyle at a fixed pixel width in the game's outline colour.

Every thumbnail proves its subject is in frame (all vertices projected inside a
margin) and big enough before it is saved; otherwise PROBE_INVALID and exit 1.
"""

import hashlib
import json
import math
import os
import re
import sys

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
ASSETS_DIR = os.path.join(REPO, "game", "assets")
KIT_DIR = os.path.join(ASSETS_DIR, "interior")
TEXTURES = os.path.join(REPO, "game", "assets", "textures")
OUT_DIR = os.path.join(REPO, "game", "assets", "ui", "thumbnails")
MANIFEST = os.path.join(OUT_DIR, "manifest.json")
SHEET_DIR = os.path.join(REPO, "tools", "blender", "out", "thumbnails")
SHEET = os.path.join(SHEET_DIR, "contact_sheet.png")

# Bump when the look or framing changes, so every thumbnail re-renders.
STYLE = 6
SIZE = 256
SUPERSAMPLE = 2  # render at SIZE * SUPERSAMPLE, scale down: smoother outline
MARGIN = 0.04  # every vertex lands this far inside the frame (fraction)
MIN_SHARE = 0.45  # the subject spans at least this much of the frame's width or height
ALPHA_CUTOFF = 0.10  # matches test_build_menu_groups.gd (> 25/255)
MIN_OPAQUE_SHARE = 0.15  # every thumbnail keeps >= 15% opaque pixels

# Camera: front-right 3/4, looking down 30 degrees. The sun (SUN) is front-right, so
# the card shows the lit sides the game shows; the front-left view showed the shaded
# side and read darker than the game (board item L1). Godot +Z (the front) is Blender -Y.
CAM_AZIMUTH = math.radians(35.0)  # from the front (-Y), towards +X: the sunlit side, as in game
CAM_ELEVATION = math.radians(30.0)
# Toward the light, from the game's Sun (main.tscn) converted to Blender axes.
SUN = Vector((0.354, -0.612, 0.707)).normalized()
# The game's light, copied so a thumbnail matches its piece in game (board item L1).
# Direct: the sun (energy 1, white) through the ramp, times light_gain 1.0.
LIGHT_GAIN = 1.0
# Ambient: main.tscn's default ProceduralSkyMaterial as an ambient cube (linear,
# Blender axes), the cosine-weighted sky irradiance that measure_game_light.py
# integrates, times AMBIENT_SCALE. The scale and FILMIC_WHITE are fitted by that
# script on a look-pass game tile (ground and reference cube faces; rms 0.049).
SKY_UP = (0.1446, 0.1929, 0.2770)
SKY_SIDE = (0.1175, 0.1342, 0.1666)
SKY_DOWN = (0.0337, 0.0249, 0.0166)
AMBIENT_SCALE = 2.7
# Godot's Filmic tonemap (main.tscn tonemap_mode 2), applied in the material so the
# Standard view transform only adds the sRGB curve. It lifts the mid tones: the
# old thumbnails had none and were darker and harder than the game.
FILMIC_WHITE = 1.2
OUTLINE_RGB = (0.1, 0.1, 0.12)  # toon_outline outline_color (sRGB), the TP default
MATERIALS_DIR = os.path.join(REPO, "game", "assets", "materials")
# At the final size. The game's 1.5 px hull is drawn on a piece some hundreds of px
# tall; at 1.5 px in the game's near-black colour a 256 px card reads heavier than
# the piece does in game, so the card line is 1 px.
OUTLINE_PX = 1.0

ATLAS_PNG = {
    "TP_Atlas_1A_D": "tp_atlas_1a_d.png",
    # The converted Toon packs: the simple atlas is the same image
    # (tp_atlas_simple_toon.tres); the multi-storey has its own texture and ramp.
    "TP_Atlas_Simple_1A_D": "tp_atlas_1a_d.png",
    "TC_Building_17A_D": "tc_building_17a_d.png",
    # The Toon City decor models (game/assets/decor/), each its own atlas.
    "TC_Road_1A_D": "tc_road_1a_d.png",
    "TC_Tree_1A_D": "tc_tree_1a_d.png",
    "TC_Tree_3A_D": "tc_tree_3a_d.png",
    "TC_Props_2A_D": "tc_props_2a_d.png",
    "TC_Building_4A_D": "tc_building_4a_d.png",
    "TP_Atlas_Lights_1A_D": "tp_atlas_lights_1a_d.png",
    "TP_Glass_1A_D": "tp_glass_gradient_1a_d.png",
}
RAMP_PNG = "tp_toon_ramp_1d_d.png"
# Materials whose toon ramp is not the TP one (tc_building_17a_toon.tres and the
# other Toon City materials in game/assets/materials/).
TC_RAMP = "tc_toon_ramp_01a_d.png"
TOON_MATERIALS = (
    "TP_Atlas_1A_D",
    "TP_Atlas_Simple_1A_D",
    "TC_Building_17A_D",
    "TC_Road_1A_D",
    "TC_Tree_1A_D",
    "TC_Tree_3A_D",
    "TC_Props_2A_D",
    "TC_Building_4A_D",
)
RAMP_FOR = {name: TC_RAMP for name in TOON_MATERIALS if name.startswith("TC_")}
GLASS_ALPHA = 0.56  # lifted from 0.29 in-game glass so glass.png reads cleanly and passes >14% opaque coverage
GLASS_TINT = 0.85

# Footprint class -> nominal box (width X, depth Y, height Z) in metres, with the
# box centre's offset from the piece origin. One class, one camera scale.
CLASSES = {
    "tile": ((1.0, 1.0, 0.25), (0.0, 0.0, 0.0)),
    "edge": ((1.2, 0.2, 2.6), (0.0, 0.0, 1.3)),
    "door_1x1": ((1.1, 1.1, 2.5), (0.0, 0.0, 1.25)),
    "bay_door_2x1": ((2.1, 1.3, 2.5), (0.0, 0.0, 1.25)),
    "2x1": ((2.0, 1.0, 1.6), (0.0, 0.0, 0.8)),
    "1x2": ((1.0, 2.0, 2.3), (0.0, 0.0, 1.15)),
    "3x1": ((3.0, 1.0, 1.0), (0.0, 0.0, 0.5)),
    "3x2": ((3.0, 2.0, 0.5), (0.0, 0.0, 0.25)),
    "2x2": ((2.0, 2.0, 1.7), (0.0, 0.0, 0.85)),
    "1x1": ((1.0, 1.0, 1.6), (0.0, 0.0, 0.8)),
    "1x1_tall": ((1.0, 1.0, 2.0), (0.0, 0.0, 1.0)),
    "2x1_tall": ((2.0, 1.0, 2.1), (0.0, 0.0, 1.05)),
    "3x3": ((3.0, 3.0, 2.0), (0.0, 0.0, 1.0)),
    "2x3": ((2.0, 3.0, 2.2), (0.0, 0.0, 1.1)),
    # The duty free and fashion rooms (3x4 min, F4-5): three wide, four deep.
    "3x4": ((3.0, 4.0, 2.1), (0.0, 0.0, 1.05)),
    # Furniture (Furniture 4/4 F4-2): the 29 placeable pieces, each in the class of
    # its footprint and height; the tall classes are for pieces over 2 m.
    "1x3": ((1.0, 3.0, 1.4), (0.0, 0.0, 0.7)),
    "1x2_plant": ((1.0, 2.0, 2.3), (0.0, 0.0, 1.15)),
    "4x4": ((4.0, 4.0, 2.4), (0.0, 0.0, 1.2)),
    "6x3": ((6.0, 3.0, 2.3), (0.0, 0.0, 1.15)),
    "2x2_tall": ((2.0, 2.0, 2.4), (0.0, 0.0, 1.2)),
    "1x1_xtall": ((1.0, 1.0, 2.4), (0.0, 0.0, 1.2)),
    "2x1_xtall": ((2.0, 1.0, 2.3), (0.0, 0.0, 1.15)),
    # Landside (Landside 4/4), at their own scale: the 16 x 3 m curb bay on its
    # strip of road (Godot +Z into the road is Blender -Y), the 32.3 x 24 m surface
    # lot (local x -7.3 to 25), the 24 x 52 x 28.3 m multi-storey and the lot's two
    # barrier arms at its barrier line (local x -7).
    "bay": ((17.0, 4.6, 2.0), (0.0, -1.9, 1.0)),
    "lot": ((32.3, 24.0, 3.0), (8.85, 0.0, 1.5)),
    "multi": ((24.0, 52.0, 28.35), (0.0, 0.0, 14.17)),
    "gate": ((1.0, 15.0, 2.0), (-7.0, 0.0, 1.0)),
    "remote_stand": ((11.4, 15.2, 3.3), (0.1, -0.8, 1.65)),
}
# The converted Toon assets import with every face its own island (split vertices),
# so border lines would outline every triangle and crease lines are denser than the
# pixels between them at tens of metres per frame: both grey the picture out. Their
# classes draw silhouette lines only, like the game's outline hull.
# The foliage classes (the tree bench, the planter, the trees) are the same: their
# leaves are many small faces and the crease lines turn them into a grey blob.
# Foliage materials draw silhouette lines only in any class: the game's hull shows
# no line between leaves, and crease lines turn a bush into a net.
SILHOUETTE_MATERIALS = {"TC_Tree_1A_D", "TC_Tree_3A_D"}
NO_CREASE_CLASSES = {"bay", "lot", "multi", "gate", "remote_stand", "1x2_plant", "2x2_tall"}
NO_CREASE_ITEMS = {"bench_2a_indoor"}

# Catalog colours (build_catalog.gd), sRGB.
ENTRANCE_RGB = (0.35, 0.7, 0.4)
EXIT_RGB = (0.3, 0.55, 0.85)
REMOVE_RGB = (0.86, 0.18, 0.16)
# Under the curb bay and gate thumbnails, a strip of road and sidewalk; grout lines under floor.
ROAD_RGB = (0.36, 0.37, 0.4)
APRON_RGB = (0.56, 0.57, 0.59)
STAND_LINE_RGB = (0.98, 0.78, 0.14)
SIDEWALK_RGB = (0.74, 0.73, 0.7)
POST_RGB = (0.28, 0.28, 0.3)
GROUT_RGB = (0.42, 0.43, 0.46)
LAND_GRASS_RGB = (0.38, 0.70, 0.34)
LAND_BORDER_RGB = (0.86, 0.81, 0.68)
LAND_POLE_RGB = (0.22, 0.24, 0.30)
LAND_FLAG_RGB = (0.90, 0.28, 0.24)
LAND_CAP_RGB = (0.98, 0.78, 0.24)

# item -> (footprint class, main piece, extras). Extras are glyphs this script
# builds. A piece entry is a name, or (name, offset[, yaw[, keep]]); the offset is a
# Blender (x, y, z), or the name of a Mount_ empty of an earlier piece of the item,
# which the piece then stands on, turned the way the mount points. Entrance and exit draw wall_door on their back edge (Godot -Z 0.5, Blender
# +Y 0.5), as InteriorKit.OBJECT_OFFSETS does, over a floor tile.
ITEMS = {
    "floor": (
        "tile",
        [
            ("floor_tile", (-0.525, -0.525, 0.0)),
            ("floor_tile", (0.525, -0.525, 0.0)),
            ("floor_tile", (-0.525, 0.525, 0.0)),
            ("floor_tile", (0.525, 0.525, 0.0)),
        ],
        ["floor_grout"],
    ),
    "buy_land": ("2x2", [], ["buy_land_plot"]),
    "wall": ("edge", ["wall"], []),
    "glass": ("edge", ["wall_glass"], []),
    "door": ("edge", ["wall_door"], []),
    "desk": ("2x1", ["checkin_desk"], []),
    "scanner": ("1x2", ["security_scanner"], []),
    "seats": ("3x1", ["seat_row"], []),
    "entrance": ("door_1x1", ["floor_tile", ("wall_door", (0.0, 0.5, 0.0))], ["arrow_in"]),
    "double_entrance_door": (
        "bay_door_2x1",
        [
            ("floor_tile", (-0.5, 0.5, 0.0)),
            ("floor_tile", (0.5, 0.5, 0.0)),
            ("double_entrance_door", (0.0, 0.0, 0.0), 180.0),
        ],
        [],
    ),
    "exit": ("door_1x1", ["floor_tile", ("wall_door", (0.0, 0.5, 0.0))], ["arrow_out"]),
    "remove": ("tile", ["floor_tile"], ["cross"]),
    # Baggage (decision baggage-belts-are-one-auto-shaping-belt-tool-one-baggage-tray).
    # Belt: the shapes the Belt tool lays, two straights along Godot X, a corner
    # (facing 1) and one straight coming toward the camera, as BeltShaper shapes them.
    # A Godot facing f is a Blender Z turn of -90 f degrees; Godot +Z is Blender -Y.
    "belt": (
        "3x2",
        [
            ("baggage_belt", (-1.0, 0.5, 0.0), -90.0),
            ("baggage_belt", (0.0, 0.5, 0.0), -90.0),
            ("baggage_belt_corner", (1.0, 0.5, 0.0), -90.0),
            ("baggage_belt", (1.0, -0.5, 0.0), 0.0),
        ],
        [],
    ),
    "cart": ("1x2", ["baggage_cart"], []),
    "baggage_bay_door": (
        "bay_door_2x1",
        [
            ("floor_tile", (-0.5, 0.5, 0.0)),
            ("floor_tile", (0.5, 0.5, 0.0)),
            ("baggage_bay_door", (0.0, 0.0, 0.0), 180.0),
        ],
        [],
    ),
    # Bag room (conductor ruling): a 2x2 floor with a belt end and a cart.
    "bag_room": (
        "2x2",
        [
            ("floor_tile", (-0.5, -0.5, 0.0)),
            ("floor_tile", (0.5, -0.5, 0.0)),
            ("floor_tile", (-0.5, 0.5, 0.0)),
            ("floor_tile", (0.5, 0.5, 0.0)),
            ("baggage_belt_end", (-0.5, -0.5, 0.0)),
            ("baggage_cart", (0.5, 0.0, 0.0)),
        ],
        [],
    ),
    # Security lane parts, the Lane tray (decision security-lane-parts-get-their-own-
    # lane-build-category-next-t), each 1x1. The arch is as tall as a door.
    "tray_table": ("1x1", ["tray_table"], []),
    "xray_belt": ("1x1", ["xray_belt"], []),
    "arch": ("door_1x1", ["security_arch"], []),
    "pickup_table": ("1x1", ["pickup_table"], []),
    "search_table": ("1x1", ["security_search_table"], []),
    "confiscation_bin": ("1x1", ["security_confiscation_bin"], []),
    "security_lane": (
        "2x3",
        [
            ("tray_table", (0.5, -1.0, 0.0)),
            ("xray_belt", (0.5, 0.0, 0.0)),
            ("security_arch", (-0.5, 0.0, 0.0)),
            ("pickup_table", (0.5, 1.0, 0.0)),
        ],
        [],
    ),
    # Toilet pieces (decision toilet-design-queue-free-reservable-stalls-per-stall-daily-u):
    # the 1x2 stall with its doors closed and the sink with its 1.95 m mirror.
    "toilet_stall": ("1x2", ["toilet_stall"], []),
    "toilet_sink": ("1x1_tall", ["toilet_sink"], []),
    # Cafe pieces: the 2x1 counter is 1.98 m to its menu board, so it gets a
    # taller box than the check-in desk's; the 3x1 table with its two chairs.
    "counter": ("2x1_tall", ["cafe_counter"], []),
    "table": ("3x1", ["cafe_table"], []),
    # Rooms, as the bag room: the room tool's minimum floor, furnished with what
    # makes it ready, every interaction and seat approach cell on the floor and
    # clear. Cafe room (3x3 min): the counter across the back-right two cells
    # (order spot: the middle cell), the table across the front row at facing 2,
    # so its chairs are reached from the middle row's outer cells.
    "cafe_room": (
        "3x3",
        [
            ("floor_tile", (-1.0, -1.0, 0.0)),
            ("floor_tile", (0.0, -1.0, 0.0)),
            ("floor_tile", (1.0, -1.0, 0.0)),
            ("floor_tile", (-1.0, 0.0, 0.0)),
            ("floor_tile", (0.0, 0.0, 0.0)),
            ("floor_tile", (1.0, 0.0, 0.0)),
            ("floor_tile", (-1.0, 1.0, 0.0)),
            ("floor_tile", (0.0, 1.0, 0.0)),
            ("floor_tile", (1.0, 1.0, 0.0)),
            ("cafe_counter", (0.5, 1.0, 0.0)),
            ("cafe_table", (0.0, -1.0, 0.0), -180.0),
        ],
        [],
    ),
    "bar_room": (
        "3x4",
        [
            ("floor_tile", (float(x), 1.5 - y, 0.0))
            for y in range(4)
            for x in (-1, 0, 1)
        ]
        + [("bar_counter", (0.0, 0.55, 0.0))],
        [],
    ),
    "restaurant_room": (
        "4x4",
        [
            ("floor_tile", (x - 1.5, 1.5 - y, 0.0))
            for y in range(4)
            for x in range(4)
        ]
        + [
            ("cafe_counter", (-0.5, 1.5, 0.0)),
            ("restaurant_booth", (1.0, 0.1, 0.0), -90.0),
            ("restaurant_table", (-0.7, -0.7, 0.0)),
        ],
        [],
    ),
    "grab_and_go_room": (
        "3x3",
        [
            ("floor_tile", (float(x), float(y), 0.0))
            for y in (-1, 0, 1)
            for x in (-1, 0, 1)
        ]
        + [("grab_and_go_stall", (0.0, 1.0, 0.0))],
        [],
    ),
    # Toilet room (2x3 min): the sink in the back-left cell and the stall down the
    # right column's back two cells, so the 2.1 m stall does not hide the sink from
    # the front-left camera.
    "toilet_room": (
        "2x3",
        [
            ("floor_tile", (-0.5, -1.0, 0.0)),
            ("floor_tile", (0.5, -1.0, 0.0)),
            ("floor_tile", (-0.5, 0.0, 0.0)),
            ("floor_tile", (0.5, 0.0, 0.0)),
            ("floor_tile", (-0.5, 1.0, 0.0)),
            ("floor_tile", (0.5, 1.0, 0.0)),
            ("toilet_sink", (-0.5, 1.0, 0.0)),
            ("toilet_stall", (0.5, 0.5, 0.0)),
        ],
        [],
    ),
    # Kiosk pieces (Boredom 5/5, build_kiosk_kit.py): the counter is 1.99 m to its
    # canopy and the display 1.68 m, so both take the tall 2x1 box.
    "kiosk_counter": ("2x1_tall", ["kiosk_counter"], []),
    "kiosk_display": ("2x1_tall", ["kiosk_display"], []),
    # Kiosk room (3x3 min): the counter across the back row's left two cells facing
    # front, its till cell the middle row's left cell; the display down the right
    # column's front two cells facing Godot -X, its browse slots the centre column's
    # middle (slot 0) and front (slot 1) cells. Every interaction and browse cell is
    # distinct and clear, and both fronts face the front-left camera.
    "kiosk_room": (
        "3x3",
        [
            ("floor_tile", (-1.0, -1.0, 0.0)),
            ("floor_tile", (0.0, -1.0, 0.0)),
            ("floor_tile", (1.0, -1.0, 0.0)),
            ("floor_tile", (-1.0, 0.0, 0.0)),
            ("floor_tile", (0.0, 0.0, 0.0)),
            ("floor_tile", (1.0, 0.0, 0.0)),
            ("floor_tile", (-1.0, 1.0, 0.0)),
            ("floor_tile", (0.0, 1.0, 0.0)),
            ("floor_tile", (1.0, 1.0, 0.0)),
            ("kiosk_counter", (-0.5, 1.0, 0.0)),
            ("kiosk_display", (1.0, -0.5, 0.0), -90.0),
        ],
        [],
    ),
    # The boredom screen stand (one floor cell, angled slightly toward the 3/4 camera).
    "screen_stand": ("1x1_tall", [("screen_stand", (0.0, 0.0, 0.0), 18.0)], []),
    # The gate desk (Gates 2/4, build_gate_kit.py): 2.02 m to its gate board.
    "gate_desk": ("2x1_tall", ["gate_desk"], []),
    # Bus gate desk: matching 2x1 podium with yellow+amber shuttle stripe & pictogram.
    "bus_gate_desk": ("2x1_tall", ["bus_gate_desk"], []),
    # Remote stand: apron bay markings, mobile airstairs (profile), and front-facing shuttle bus.
    "remote_stand": (
        "remote_stand",
        [
            ("airside/props/airstairs", (-2.9, 0.6, 0.0), -90.0),
            ("airside/landmarks/tp_bus_01a", (3.4, -0.8, 0.0), 0.0),
        ],
        ["remote_stand_pad"],
    ),
    # Landside (Landside 4/4). A piece is (name, Blender offset, Blender Z turn
    # in degrees[, the mesh objects to keep]); a car's nose (Godot +Z, Blender -Y)
    # turned -90 points along Blender -X, the way the near carriageway drives.
    # Curb bay: the bay on its road strip, a taxi in its west berth (Mount_Berth_1).
    "curb_bay": (
        "bay",
        [
            ("landside/tp_curb_bay_01a", (0.0, 0.0, 0.0), 0.0),
            ("vehicles/tp_taxi_01a", (-3.25, -1.5, 0.02), -90.0),
        ],
        ["road_strip"],
    ),
    # Surface lot: two cars nose-in in middle stalls of the two rows (stalls
    # between paint lines 4 m apart, rows at local z 7), away from the aisle.
    "surface_lot": (
        "lot",
        [
            ("landside/tp_parking_01a", (0.0, 0.0, 0.0), 0.0),
            ("vehicles/tp_suv_01b", (8.0, -7.0, 0.11), 0.0),
            ("vehicles/tp_taxi_01b", (12.0, 7.0, 0.11), 180.0),
        ],
        [],
    ),
    "multi_storey": ("multi", [("landside/tc_parking_2a", (0.0, 0.0, 0.0), 0.0)], []),
    # Open / close: the lot's entry barrier arm over its median stanchion and lane pad.
    "lot_gate": (
        "gate",
        [
            (
                "landside/tp_parking_01a",
                (0.0, 0.0, 0.0),
                0.0,
                ["TP_Parking_01A_Entry_Barrier"],
            ),
        ],
        ["gate_posts"],
    ),
}

# Furniture (Furniture 4/4 F4-2), one item per catalog id, drawn as the build view
# draws it (InteriorKit.OBJECT_PIECES, OBJECT_MOUNTED, OBJECT_POSTS). The prize
# podium carries its SUV on Mount_Car. The chain piece starts on one post and runs
# 2 m to the other (Godot +Z, Blender -Y), so it is drawn with its two posts, which
# stand on the two ends of the chain: the object node sits 1 m back of the centre.
FURNITURE = {
    "bench_1a": ("1x3", ["decor/tc_bench_1a"]),
    "bench_2a_indoor": ("4x4", ["decor/tc_bench_2a_indoor"]),
    "bush": ("2x2", ["decor/tc_bush_1a"]),
    "fountain_indoor": ("2x2_tall", ["decor/tc_fountain_1a_indoor"]),
    "metal_pole": ("1x1_tall", ["decor/tc_metal_pole_1a"], ["stanchion_pad"]),
    "metal_pole_chain": (
        "1x3",
        [
            ("decor/tc_metal_pole_chain_1a", (0.0, 1.0, 0.0)),
            ("decor/tc_metal_pole_1a", (0.0, 1.0, 0.0)),
            ("decor/tc_metal_pole_1a", (0.0, -1.0, 0.0)),
        ],
        ["belt_runner"],
    ),
    "plant_pot_1a": ("1x2_plant", ["decor/tc_plant_pot_1a"]),
    "plant_pot_2a": ("2x2", ["decor/tc_plant_pot_2a"]),
    "statue_indoor": ("1x1_xtall", ["decor/tc_statue_1b_indoor"]),
    "trash_can": ("1x1", ["decor/tc_trash_can_1a"]),
    "tree_indoor": ("2x2_tall", ["decor/tc_tree_3a_indoor"]),
    "bar_counter": ("2x2", ["bar_counter"]),
    "grab_and_go_stall": ("2x1_xtall", ["grab_and_go_stall"]),
    "restaurant_table": ("2x3", ["restaurant_table"]),
    "restaurant_booth": ("2x3", ["restaurant_booth"]),
    "info_desk": ("2x1_tall", ["info_desk"]),
    "info_screen": ("1x1_xtall", [("info_screen", (0.0, 0.0, 0.0), 28.0)]),
    "currency_exchange": ("2x1_xtall", ["currency_exchange"]),
    "atm": ("1x1_tall", ["atm"]),
    "pharmacy_counter": ("2x1_tall", ["pharmacy_counter"]),
    "pharmacy_shelf": ("2x1_tall", ["pharmacy_shelf"]),
    "shower_cubicle": ("1x1_xtall", ["shower_cubicle"]),
    "nap_pod": ("1x1_tall", ["nap_pod"]),
    "play_blocks": ("2x2", ["play_blocks"]),
    "play_slide": ("2x1", ["play_slide"]),
    "lounge_sofa": ("2x1", ["lounge_sofa"]),
    "lounge_armchair": ("1x1", ["lounge_armchair"]),
    "work_desk": ("2x2", ["work_desk"]),
    "prize_podium": ("6x3", ["prize_podium", ("vehicles/tp_suv_01a", "Mount_Car")]),
}
ITEMS.update({item: (cls, pieces, []) if len(rest) == 0 else (cls, pieces, rest[0]) for item, (cls, pieces, *rest) in FURNITURE.items()})


def _store_room(cls, depth, counter, browse):
    """A store room (F4-5) on its minimum floor (three wide, depth deep), the
    counter or till across the back row's left two cells facing front, its order
    cell the cell in front of its left half.

    3x3 (the pharmacy), as the kiosk room: the shelf down the right column's
    front two cells facing Godot -X, its browse slot the centre column's front
    cell. 3x4 (duty free, fashion): the shelf or rail across the second row from
    the front, right two cells, facing front, its two browse slots the front
    row's right two cells; facing the camera its goods read, and it stands
    clear of the till's line of sight. Every use cell is distinct, on the floor
    and reachable from the front row."""
    back = (depth - 1) / 2.0
    tiles = [
        ("floor_tile", (float(x), back - y, 0.0)) for y in range(depth) for x in (-1, 0, 1)
    ]
    if depth == 3:
        shelf = (browse, (1.0, 0.5 - back, 0.0), -90.0)
    else:
        shelf = (browse, (0.5, 1.0 - back, 0.0))
    return (cls, tiles + [(counter, (-0.5, back, 0.0)), shelf], [])


# Store rooms (F4-5): the pharmacy at 3x3 min, duty free and fashion at 3x4 min
# (RoomTypes); the retail kit pieces (build_retail_kit.py) take the tall 2x1 box
# like the pharmacy counter and shelf.
ITEMS.update(
    {
        "pharmacy_room": _store_room("3x3", 3, "pharmacy_counter", "pharmacy_shelf"),
        "duty_free_till": ("2x1_tall", ["duty_free_till"], []),
        "duty_free_shelf": ("2x1_tall", ["duty_free_shelf"], []),
        "duty_free_room": _store_room("3x4", 4, "duty_free_till", "duty_free_shelf"),
        "fashion_till": ("2x1_tall", ["fashion_till"], []),
        "fashion_rail": ("2x1_tall", ["fashion_rail"], []),
        "fashion_room": _store_room("3x4", 4, "fashion_till", "fashion_rail"),
    }
)


def _money_room(cls, width, depth, piece):
    """A money room (F4-5b) on its minimum floor (width wide, depth deep), its one
    piece facing front against the back row's server cell when there is one:
    the exchange counter across the middle row of 2x3, the server's cell behind
    it and the visit slot in front; the ATM in the back cell of 1x2, the visit
    slot in front."""
    back = (depth - 1) / 2.0
    xs = [x - (width - 1) / 2.0 for x in range(width)]
    tiles = [("floor_tile", (x, back - y, 0.0)) for y in range(depth) for x in xs]
    row = back - 1.0 if depth == 3 else back
    return (cls, tiles + [(piece, (0.0, row, 0.0))], [])


# Money rooms (F4-5b): the exchange at 2x3 min, the ATM at 1x2 min (RoomTypes).
ITEMS.update(
    {
        "exchange_room": _money_room("2x3", 2, 3, "currency_exchange"),
        "atm_room": _money_room("1x2", 1, 2, "atm"),
    }
)
ORDER = list(ITEMS)


def log(msg):
    print("THUMB " + msg, flush=True)


def invalid(msg):
    print("PROBE_INVALID " + msg, flush=True)
    sys.exit(1)


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


def piece_name(entry):
    return entry if isinstance(entry, str) else entry[0]


def piece_path(name):
    """A kit piece by name, or a .glb under game/assets/ named with its folder."""
    return os.path.join(ASSETS_DIR if "/" in name else KIT_DIR, name + ".glb")


def source_hashes(item):
    names = sorted({piece_name(e) for e in ITEMS[item][1]})
    return {n + ".glb": sha256(piece_path(n)) for n in names}


# ---------------------------------------------------------------- materials

_images = {}


def image(png, non_color=False):
    if png not in _images:
        img = bpy.data.images.load(os.path.join(TEXTURES, png), check_existing=True)
        if non_color:
            img.colorspace_settings.name = "Non-Color"
        _images[png] = img
    return _images[png]


def filmic_curve(v):
    """Godot's Filmic curve (exposure bias 2) before the white division."""
    a, b, c, d, e, f = 0.88, 0.60, 0.10, 0.20, 0.01, 0.30
    return (v * (a * v + c * b) + d * e) / (v * (a * v + b) + d * f) - e / f


def filmic(nt, socket):
    """Node chain: Godot's tonemap_filmic(color, FILMIC_WHITE) per channel."""
    a, b, c, d, e, f = 0.88, 0.60, 0.10, 0.20, 0.01, 0.30
    inv_white = 1.0 / filmic_curve(FILMIC_WHITE)

    def vmath(op, *inputs):
        node = nt.nodes.new("ShaderNodeVectorMath")
        node.operation = op
        for i, value in enumerate(inputs):
            if isinstance(value, (int, float)):
                node.inputs[i].default_value = (value, value, value)
            else:
                nt.links.new(value, node.inputs[i])
        return node.outputs["Vector"]

    num = vmath("MULTIPLY_ADD", socket, vmath("MULTIPLY_ADD", socket, a, c * b), d * e)
    den = vmath("MULTIPLY_ADD", socket, vmath("MULTIPLY_ADD", socket, a, b), d * f)
    return vmath("MULTIPLY_ADD", vmath("DIVIDE", num, den), inv_white, -e / f * inv_white)


def filmic_rgb(rgb):
    """An sRGB colour as the game shows it unlit: linear, then Filmic (linear out)."""
    w = filmic_curve(FILMIC_WHITE)
    return tuple(max(0.0, filmic_curve(srgb_to_linear(c)) / w) for c in rgb)


def ambient_cube(nt, normal):
    """The sky ambient for a normal: SKY_SIDE blended toward SKY_UP or SKY_DOWN by
    the squared vertical component, times AMBIENT_SCALE."""
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(normal, sep.inputs[0])
    up = nt.nodes.new("ShaderNodeMath")
    up.operation = "GREATER_THAN"
    up.inputs[1].default_value = 0.0
    nt.links.new(sep.outputs["Z"], up.inputs[0])
    # vertical = SKY_DOWN + up * (SKY_UP - SKY_DOWN)
    vert = nt.nodes.new("ShaderNodeVectorMath")
    vert.operation = "MULTIPLY_ADD"
    nt.links.new(up.outputs[0], vert.inputs[0])
    vert.inputs[1].default_value = tuple(u - d for u, d in zip(SKY_UP, SKY_DOWN))
    vert.inputs[2].default_value = SKY_DOWN
    nz2 = nt.nodes.new("ShaderNodeMath")
    nz2.operation = "MULTIPLY"
    nt.links.new(sep.outputs["Z"], nz2.inputs[0])
    nt.links.new(sep.outputs["Z"], nz2.inputs[1])
    diff = nt.nodes.new("ShaderNodeVectorMath")
    diff.operation = "SUBTRACT"
    nt.links.new(vert.outputs["Vector"], diff.inputs[0])
    diff.inputs[1].default_value = SKY_SIDE
    mix = nt.nodes.new("ShaderNodeVectorMath")
    mix.operation = "MULTIPLY_ADD"
    nt.links.new(nz2.outputs[0], mix.inputs[0])
    nt.links.new(diff.outputs["Vector"], mix.inputs[1])
    mix.inputs[2].default_value = SKY_SIDE
    scale = nt.nodes.new("ShaderNodeVectorMath")
    scale.operation = "SCALE"
    nt.links.new(mix.outputs["Vector"], scale.inputs[0])
    scale.inputs["Scale"].default_value = AMBIENT_SCALE
    return scale.outputs["Vector"]


def toon_material(name, rgb=None):
    """Emission-only copy of toon.gdshader in the game's light: albedo * (ramp(half
    Lambert) * LIGHT_GAIN + sky ambient), then the Filmic tonemap."""
    m = bpy.data.materials.new("THUMB_" + name)
    m.use_nodes = True
    # Toon City materials and generated glyph materials use the unified dark ink OUTLINE_RGB.
    outline = OUTLINE_RGB if (rgb is not None or name.startswith("TC_")) else outline_rgb(name)
    m.line_color = (*filmic_rgb(outline), 1.0)
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    if rgb is not None:
        albedo = nt.nodes.new("ShaderNodeRGB")
        albedo.outputs[0].default_value = (*[srgb_to_linear(c) for c in rgb], 1.0)
        albedo_out = albedo.outputs[0]
    else:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image(ATLAS_PNG[name])
        # The game samples the atlas with filter_linear_mipmap.
        tex.interpolation = "Linear"
        albedo_out = tex.outputs["Color"]
    ramp_png = RAMP_FOR.get(name, RAMP_PNG)
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = SUN
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])
    hl = nt.nodes.new("ShaderNodeMath")
    hl.operation = "MULTIPLY_ADD"
    hl.use_clamp = True
    hl.inputs[1].default_value = 0.495
    hl.inputs[2].default_value = 0.5
    nt.links.new(dot.outputs["Value"], hl.inputs[0])
    uv = nt.nodes.new("ShaderNodeCombineXYZ")
    uv.inputs["Y"].default_value = 0.5
    nt.links.new(hl.outputs["Value"], uv.inputs["X"])
    ramp = nt.nodes.new("ShaderNodeTexImage")
    ramp.image = image(ramp_png, non_color=True)
    ramp.interpolation = "Closest"
    ramp.extension = "EXTEND"
    nt.links.new(uv.outputs["Vector"], ramp.inputs["Vector"])
    # Colour maths as vector maths: the Mix node shares socket names across types.
    light = nt.nodes.new("ShaderNodeVectorMath")
    light.operation = "MULTIPLY_ADD"
    nt.links.new(ramp.outputs["Color"], light.inputs[0])
    light.inputs[1].default_value = (LIGHT_GAIN, LIGHT_GAIN, LIGHT_GAIN)
    nt.links.new(ambient_cube(nt, geo.outputs["Normal"]), light.inputs[2])
    mul = nt.nodes.new("ShaderNodeVectorMath")
    mul.operation = "MULTIPLY"
    nt.links.new(albedo_out, mul.inputs[0])
    nt.links.new(light.outputs["Vector"], mul.inputs[1])
    nt.links.new(filmic(nt, mul.outputs["Vector"]), emit.inputs["Color"])
    return m


def unshaded_material(name):
    m = bpy.data.materials.new("THUMB_" + name)
    m.use_nodes = True
    m.line_color = (*filmic_rgb(OUTLINE_RGB), 1.0)
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image(ATLAS_PNG[name])
    tex.interpolation = "Linear"
    nt.links.new(filmic(nt, tex.outputs["Color"]), emit.inputs["Color"])
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    return m


def glass_material(name):
    m = bpy.data.materials.new("THUMB_" + name)
    m.use_nodes = True
    m.line_color = (*filmic_rgb(OUTLINE_RGB), 1.0)
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Strength"].default_value = GLASS_TINT
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image(ATLAS_PNG[name])
    nt.links.new(filmic(nt, tex.outputs["Color"]), emit.inputs["Color"])
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = GLASS_ALPHA
    nt.links.new(clear.outputs["BSDF"], mix.inputs[1])
    nt.links.new(emit.outputs["Emission"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])
    return m


_outlines = {}


def outline_rgb(name):
    """The material's outline_color from its game .tres (sRGB), matching the
    unified dark ink unless overridden in toon_material() for Toon City parity. A
    name with no parsed colour is PROBE_INVALID: a renamed material or a changed
    .tres format must not fall back to the generic outline unseen."""
    _load_outlines()
    if name not in _outlines:
        invalid("no outline_color parsed for material '%s' from %s" % (name, MATERIALS_DIR))
    return _outlines[name]


def check_toon_outlines(names=TOON_MATERIALS):
    """Every Toon material the kit .glbs can name must have a parsed outline_color."""
    _load_outlines()
    missing = [n for n in names if n not in _outlines]
    if missing:
        invalid("no outline_color parsed from %s for Toon materials %s" % (MATERIALS_DIR, missing))


def _load_outlines():
    if not _outlines:
        for fn in sorted(os.listdir(MATERIALS_DIR)):
            if not fn.endswith(".tres"):
                continue
            with open(os.path.join(MATERIALS_DIR, fn), encoding="utf-8") as f:
                text = f.read()
            res = re.search(r'resource_name = "([^"]+)"', text)
            col = re.search(r"outline_color = Color\(([^)]*)\)", text)
            if res and col:
                _outlines[res.group(1)] = tuple(float(v) for v in col.group(1).split(",")[:3])
        log("outline colours from %s: %s" % (MATERIALS_DIR, _outlines))


_materials = {}


def kit_material(name):
    if name not in _materials:
        if name in TOON_MATERIALS:
            _materials[name] = toon_material(name)
        elif name == "TP_Atlas_Lights_1A_D":
            _materials[name] = unshaded_material(name)
        elif name == "TP_Glass_1A_D" or name == "ConfiscationGlass":
            _materials[name] = glass_material("TP_Glass_1A_D")
        else:
            invalid("unmapped kit material '%s'" % name)
    return _materials[name]


# ---------------------------------------------------------------- scene


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
    _images.clear()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 2
    scene.cycles.transparent_max_bounces = 8
    scene.render.film_transparent = True
    scene.render.resolution_x = SIZE * SUPERSAMPLE
    scene.render.resolution_y = SIZE * SUPERSAMPLE
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = bpy.data.worlds.new("THUMB_World")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.0
    scene.world = world
    if not hasattr(scene.render, "use_freestyle"):
        invalid("this Blender has no Freestyle; the outline cannot be drawn")
    scene.render.use_freestyle = True
    scene.render.line_thickness_mode = "ABSOLUTE"
    scene.render.line_thickness = OUTLINE_PX * SUPERSAMPLE
    fs = scene.view_layers[0].freestyle_settings
    lineset = fs.linesets[0] if len(fs.linesets) else fs.linesets.new("THUMB_Lines")
    lineset.select_by_visibility = True
    lineset.select_silhouette = True
    lineset.select_border = True
    lineset.select_crease = True
    if lineset.linestyle is None:
        lineset.linestyle = bpy.data.linestyles.new("THUMB_Outline")
    lineset.linestyle.color = OUTLINE_RGB
    if not lineset.linestyle.color_modifiers:
        by_material = lineset.linestyle.color_modifiers.new("THUMB_ByMaterial", type="MATERIAL")
        by_material.material_attribute = "LINE"
        by_material.blend = "MIX"
        by_material.influence = 1.0
    lineset.linestyle.thickness = OUTLINE_PX * SUPERSAMPLE
    return scene


_mounts = {}


def import_piece(name, offset, yaw=0.0, keep=None):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=piece_path(name))
    new = [o for o in bpy.data.objects if o not in before]
    if keep is not None:
        # Only the named meshes stay; the rest of the asset is removed.
        drop = [o for o in new if o.type == "MESH" and o.name.split(".")[0] not in keep]
        for o in drop:
            new.remove(o)
            bpy.data.objects.remove(o, do_unlink=True)
        kept = sorted(o.name for o in new if o.type == "MESH")
        log("%s kept %s" % (name, kept))
        if len(kept) != len(keep):
            invalid("%s: kept %s, wanted %s" % (name, kept, keep))
    roots = [o for o in new if o.parent is None]
    # Turn about the piece origin (Blender Z is Godot Y), then move it into place.
    if isinstance(offset, str):
        if offset not in _mounts:
            invalid("%s: no earlier piece has a %s" % (name, offset))
        place = _mounts[offset].normalized() @ Matrix.Rotation(math.radians(yaw), 4, "Z")
    else:
        place = Matrix.Translation(Vector(offset)) @ Matrix.Rotation(math.radians(yaw), 4, "Z")
    for r in roots:
        r.matrix_world = place @ r.matrix_world
    bpy.context.view_layer.update()
    for o in new:
        if o.type == "EMPTY" and o.name.startswith("Mount_"):
            _mounts[o.name.split(".")[0]] = o.matrix_world.copy()
    meshes = [o for o in new if o.type == "MESH"]
    if not meshes:
        invalid("%s.glb imported no meshes" % name)
    names = set()
    for o in meshes:
        for slot in o.material_slots:
            if slot.material is None:
                invalid("%s: %s has an empty material slot" % (name, o.name))
            names.add(slot.material.name.split(".")[0])
            slot.material = kit_material(slot.material.name.split(".")[0])
    return meshes, names


def glyph_mesh(name, polys, rgb, z0, z1):
    """Prism meshes from 2D outlines (Blender XY), between heights z0 and z1."""
    verts, faces = [], []
    for poly in polys:
        n = len(poly)
        base = len(verts)
        verts += [(x, y, z0) for x, y in poly] + [(x, y, z1) for x, y in poly]
        faces.append(tuple(base + i for i in reversed(range(n))))
        faces.append(tuple(base + n + i for i in range(n)))
        for i in range(n):
            j = (i + 1) % n
            faces.append((base + i, base + j, base + n + j, base + n + i))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(toon_material(name, rgb))
    return obj


def arrow(direction):
    """Flat arrow on the tile, pointing Blender -Y (into the hall) or +Y (out)."""
    s = 1.0 if direction == "out" else -1.0
    shaft = [(-0.16, -0.46 * s), (0.16, -0.46 * s), (0.16, 0.02 * s), (-0.16, 0.02 * s)]
    head = [(-0.44, 0.0), (0.44, 0.0), (0.0, 0.46 * s)]
    if s < 0:
        shaft = [p for p in reversed(shaft)]
        head = [p for p in reversed(head)]
    return [shaft, head]


def cross():
    """An X that reads as an X on screen, not a plus: each bar sits at the plan angle
    that the camera's tilt foreshortens to 45 degrees off the screen's horizontal."""
    w, r = 0.09, 0.4
    view = math.degrees(math.atan(1.0 / math.sin(CAM_ELEVATION)))
    right = math.degrees(CAM_AZIMUTH)  # the camera's right axis in plan
    bars = []
    for ang in (right + view, right - view):
        a = math.radians(ang)
        c, s = math.cos(a), math.sin(a)
        rect = [(-r, -w), (r, -w), (r, w), (-r, w)]
        bars.append([(x * c - y * s, x * s + y * c) for x, y in rect])
    return bars


def add_glyphs(extras):
    objs = []
    for g in extras:
        if g == "arrow_in":
            objs.append(glyph_mesh("Glyph_Arrow_In", arrow("in"), ENTRANCE_RGB, 0.0, 0.09))
        elif g == "arrow_out":
            objs.append(glyph_mesh("Glyph_Arrow_Out", arrow("out"), EXIT_RGB, 0.0, 0.09))
        elif g == "cross":
            objs.append(glyph_mesh("Glyph_Cross", cross(), REMOVE_RGB, 0.0, 0.08))
        elif g == "floor_grout":
            grout = [(-1.025, -1.025), (1.025, -1.025), (1.025, 1.025), (-1.025, 1.025)]
            objs.append(glyph_mesh("Glyph_Grout", [grout], GROUT_RGB, -0.048, -0.008))
        elif g == "buy_land_plot":
            border = [(-1.35, -1.35), (1.35, -1.35), (1.35, 1.35), (-1.35, 1.35)]
            grass = [(-1.20, -1.20), (1.20, -1.20), (1.20, 1.20), (-1.20, 1.20)]
            objs.append(glyph_mesh("Glyph_Land_Border", [border], LAND_BORDER_RGB, -0.12, 0.0))
            objs.append(glyph_mesh("Glyph_Land_Grass", [grass], LAND_GRASS_RGB, -0.02, 0.06))
            stakes = []
            for sx in (-1.26, 1.26):
                for sy in (-1.26, 1.26):
                    stakes.append(
                        [(sx - 0.09, sy - 0.09), (sx + 0.09, sy - 0.09), (sx + 0.09, sy + 0.09), (sx - 0.09, sy + 0.09)]
                    )
            objs.append(glyph_mesh("Glyph_Land_Stakes", stakes, LAND_BORDER_RGB, 0.0, 0.34))
            pole = [(-0.07, 0.18), (0.07, 0.18), (0.07, 0.32), (-0.07, 0.32)]
            cap = [(-0.10, 0.15), (0.10, 0.15), (0.10, 0.35), (-0.10, 0.35)]
            objs.append(glyph_mesh("Glyph_Land_Pole", [pole], LAND_POLE_RGB, 0.06, 2.04))
            objs.append(glyph_mesh("Glyph_Land_Cap", [cap], LAND_CAP_RGB, 2.04, 2.20))
            flag_verts = [
                (0.07, 0.21, 1.34),
                (0.07, 0.29, 1.34),
                (0.07, 0.29, 1.98),
                (0.07, 0.21, 1.98),
                (1.16, 0.21, 1.66),
                (1.16, 0.29, 1.66),
            ]
            flag_faces = [
                (0, 4, 3),
                (1, 2, 5),
                (0, 1, 5, 4),
                (3, 4, 5, 2),
                (0, 3, 2, 1),
            ]
            fmesh = bpy.data.meshes.new("Glyph_Land_Flag")
            fmesh.from_pydata(flag_verts, [], flag_faces)
            fmesh.update()
            fobj = bpy.data.objects.new("Glyph_Land_Flag", fmesh)
            bpy.context.scene.collection.objects.link(fobj)
            fobj.data.materials.append(toon_material("Glyph_Land_Flag", LAND_FLAG_RGB))
            objs.append(fobj)
        elif g == "road_strip":
            # Full carriageway + sidewalk under curb bay so the strip reads clearly.
            road = [(-8.5, -6.8), (8.5, -6.8), (8.5, 0.0), (-8.5, 0.0)]
            walk = [(-8.5, 0.0), (8.5, 0.0), (8.5, 2.2), (-8.5, 2.2)]
            objs.append(glyph_mesh("Glyph_Road", [road], ROAD_RGB, -0.12, 0.0))
            objs.append(glyph_mesh("Glyph_Sidewalk", [walk], SIDEWALK_RGB, -0.12, 0.0))
        elif g == "stanchion_pad":
            pad = [(-0.26, -0.26), (0.26, -0.26), (0.26, 0.26), (-0.26, 0.26)]
            objs.append(glyph_mesh("Glyph_Stanchion_Pad", [pad], (0.84, 0.82, 0.79), -0.04, 0.0))
        elif g == "belt_runner":
            strip = [(-0.23, -1.19), (0.23, -1.19), (0.23, 1.19), (-0.23, 1.19)]
            objs.append(glyph_mesh("Glyph_Belt_Runner", [strip], (0.84, 0.82, 0.79), -0.04, 0.0))
        elif g == "gate_posts":
            # Entry barrier lane pad, median curb island, and gate hinge housing.
            road = [(-8.8, -7.6), (-5.2, -7.6), (-5.2, 0.4), (-8.8, 0.4)]
            island = [(-7.6, -0.55), (-6.4, -0.55), (-6.4, 0.55), (-7.6, 0.55)]
            housing = [(-7.32, -0.50), (-6.68, -0.50), (-6.68, 0.14), (-7.32, 0.14)]
            objs.append(glyph_mesh("Glyph_Gate_Road", [road], ROAD_RGB, -0.12, 0.0))
            objs.append(glyph_mesh("Glyph_Gate_Island", [island], SIDEWALK_RGB, 0.0, 0.22))
            objs.append(glyph_mesh("Glyph_Gate_Box", [housing], POST_RGB, 0.22, 1.72))
        elif g == "remote_stand_pad":
            pad = [(-5.6, -8.4), (5.8, -8.4), (5.8, 6.8), (-5.6, 6.8)]
            lead_in = [(-1.8, -8.0), (-1.2, -8.0), (-1.2, 3.2), (-1.8, 3.2)]
            t_stop = [(-3.6, 3.2), (0.6, 3.2), (0.6, 3.8), (-3.6, 3.8)]
            side_l = [(-5.3, -8.0), (-4.9, -8.0), (-4.9, 6.4), (-5.3, 6.4)]
            side_r = [(5.1, -8.0), (5.5, -8.0), (5.5, 6.4), (5.1, 6.4)]
            objs.append(glyph_mesh("Glyph_Stand_Pad", [pad], APRON_RGB, -0.18, 0.0))
            objs.append(
                glyph_mesh(
                    "Glyph_Stand_Lines",
                    [lead_in, t_stop, side_l, side_r],
                    STAND_LINE_RGB,
                    0.005,
                    0.055,
                )
            )
    return objs


def class_scale(cls, cam_rot):
    """Ortho scale fitting the class's nominal box in the frame with the margin."""
    (w, d, h), (cx, cy, cz) = CLASSES[cls]
    inv = cam_rot.to_matrix().inverted()
    xs, ys = [], []
    for sx in (-0.5, 0.5):
        for sy in (-0.5, 0.5):
            for sz in (-0.5, 0.5):
                p = inv @ Vector((cx + sx * w, cy + sy * d, cz + sz * h))
                xs.append(p.x)
                ys.append(p.y)
    extent = max(max(xs) - min(xs), max(ys) - min(ys))
    return extent / (1.0 - 2.0 * MARGIN - 0.01)


def setup_camera(scene, cls, objs):
    cam_data = bpy.data.cameras.new("THUMB_Cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("THUMB_Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    direction = Vector(
        (
            math.sin(CAM_AZIMUTH) * math.cos(CAM_ELEVATION),
            -math.cos(CAM_AZIMUTH) * math.cos(CAM_ELEVATION),
            math.sin(CAM_ELEVATION),
        )
    )
    rot = (-direction).to_track_quat("-Z", "Y")
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = rot
    # Frame tightly on the subject's own camera-space bounds so slim/short props
    # never shrink inside oversized room footprint classes.
    bpy.context.view_layer.update()
    inv = rot.to_matrix().inverted()
    pts = [inv @ (o.matrix_world @ v.co) for o in objs for v in o.data.vertices]
    span = max(
        max(p.x for p in pts) - min(p.x for p in pts),
        max(p.y for p in pts) - min(p.y for p in pts),
    )
    actual = span / (1.0 - 2.0 * MARGIN - 0.01)
    cam_data.ortho_scale = actual
    mid = Vector(
        (
            (min(p.x for p in pts) + max(p.x for p in pts)) / 2,
            (min(p.y for p in pts) + max(p.y for p in pts)) / 2,
            max(p.z for p in pts) + 20.0,
        )
    )
    cam.location = rot.to_matrix() @ mid
    cam_data.clip_start = 0.1
    cam_data.clip_end = 100.0
    bpy.context.view_layer.update()
    return cam


def prove_in_frame(item, scene, cam, objs):
    xs, ys = [], []
    for o in objs:
        for v in o.data.vertices:
            p = world_to_camera_view(scene, cam, o.matrix_world @ v.co)
            xs.append(p.x)
            ys.append(p.y)
            if p.z <= cam.data.clip_start:
                invalid("%s: vertex behind the camera" % item)
    box = (min(xs), min(ys), max(xs), max(ys))
    share = max(box[2] - box[0], box[3] - box[1])
    log(
        "%s in_frame u=[%.3f,%.3f] v=[%.3f,%.3f] share=%.2f margin=%.2f ortho=%.2f"
        % (item, box[0], box[2], box[1], box[3], share, MARGIN, cam.data.ortho_scale)
    )
    if box[0] < MARGIN or box[1] < MARGIN or box[2] > 1 - MARGIN or box[3] > 1 - MARGIN:
        invalid("%s: subject leaves the frame margin" % item)
    if share < MIN_SHARE:
        invalid("%s: subject spans only %.2f of the frame" % (item, share))
    # Occlusion: the scene holds only the subject, so nothing can stand in front.
    others = [o for o in scene.objects if o.type == "MESH" and o not in objs]
    if others:
        invalid("%s: stray meshes in the scene: %s" % (item, [o.name for o in others]))


def render_item(item, path):
    scene = reset_scene()
    cls, pieces, extras = ITEMS[item]
    if cls in NO_CREASE_CLASSES or item in NO_CREASE_ITEMS:
        for lineset in scene.view_layers[0].freestyle_settings.linesets:
            lineset.select_crease = False
            lineset.select_border = False
    if item == "remote_stand":
        scene.render.line_thickness = 0.55 * SUPERSAMPLE
        for lineset in scene.view_layers[0].freestyle_settings.linesets:
            lineset.linestyle.thickness = 0.55 * SUPERSAMPLE
    objs, mats = [], set()
    _mounts.clear()
    for entry in pieces:
        name = piece_name(entry)
        offset = (0.0, 0.0, 0.0) if isinstance(entry, str) else entry[1]
        yaw = entry[2] if not isinstance(entry, str) and len(entry) > 2 else 0.0
        keep = entry[3] if not isinstance(entry, str) and len(entry) > 3 else None
        meshes, names = import_piece(name, offset, yaw, keep)
        objs += meshes
        mats |= names
    objs += add_glyphs(extras)
    if mats & SILHOUETTE_MATERIALS:
        for lineset in scene.view_layers[0].freestyle_settings.linesets:
            lineset.select_crease = False
            lineset.select_border = False
    images = sorted(i.name for i in bpy.data.images if i.users)
    log(
        "%s class=%s pieces=%s meshes=%d kit_materials=%s images=%s"
        % (item, cls, [piece_name(e) for e in pieces], len(objs), sorted(mats), images)
    )
    if pieces and not any(n in ATLAS_PNG for n in mats):
        invalid("%s: no atlas material bound" % item)
    cam = setup_camera(scene, cls, objs)
    prove_in_frame(item, scene, cam, objs)
    tmp = path + ".full.png"
    scene.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(tmp)
    img.scale(SIZE, SIZE)
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    os.remove(tmp)
    check = bpy.data.images.load(path)
    w, h = check.size
    px = check.pixels[:]
    opaque = sum(1 for i in range(3, len(px), 4) if px[i] > ALPHA_CUTOFF)
    total = w * h
    share = opaque / float(total) if total > 0 else 0.0
    corner = px[3]
    bpy.data.images.remove(check)
    log(
        "%s wrote %s size=%dx%d opaque_px=%d (%.1f%%) corner_alpha=%.2f"
        % (item, path, w, h, opaque, share * 100.0, corner)
    )
    if (w, h) != (SIZE, SIZE) or share < MIN_OPAQUE_SHARE or corner > 0.01:
        invalid(
            "%s: written PNG is wrong (size, opaque=%.3f < %.2f, or opaque background)"
            % (item, share, MIN_OPAQUE_SHARE)
        )


# ---------------------------------------------------------------- contact sheet


def contact_sheet(items):
    """Rows of 256 px thumbnails on dark, followed by wrapped 64 px rows on dark and light."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    cols, gap, small, small_cols = 8, 8, 64, 16
    rows = math.ceil(len(items) / cols)
    small_rows = math.ceil(len(items) / small_cols)
    W = max(cols * SIZE + (cols + 1) * gap, small_cols * (small + gap) + gap)
    small_h = small_rows * (2 * small + 3 * gap)
    H = rows * (SIZE + gap) + gap + small_h
    dark, light = (0.16, 0.18, 0.22), (0.86, 0.87, 0.84)
    sheet = [0.0] * (W * H * 4)
    for y in range(H):
        for x in range(W):
            i = (y * W + x) * 4
            sheet[i : i + 4] = [0.08, 0.08, 0.09, 1.0]

    def blit(pixels, w, h, x0, y0, bg):
        # y0 is from the top; Blender pixel rows run bottom-up.
        for yy in range(h):
            dst_row = H - 1 - (y0 + yy)
            src_row = h - 1 - yy
            for xx in range(w):
                s = (src_row * w + xx) * 4
                a = pixels[s + 3]
                d = (dst_row * W + x0 + xx) * 4
                for c in range(3):
                    sheet[d + c] = pixels[s + c] * a + bg[c] * (1 - a)
                sheet[d + 3] = 1.0

    y_small_base = rows * (SIZE + gap) + gap
    for n, item in enumerate(items):
        img = bpy.data.images.load(os.path.join(OUT_DIR, item + ".png"))
        img.colorspace_settings.name = "sRGB"
        px = img.pixels[:]
        r, c = divmod(n, cols)
        blit(px, SIZE, SIZE, gap + c * (SIZE + gap), gap + r * (SIZE + gap), dark)
        img.scale(small, small)
        spx = img.pixels[:]
        sr, sc = divmod(n, small_cols)
        y_small = y_small_base + sr * (2 * small + 3 * gap)
        blit(spx, small, small, gap + sc * (small + gap), y_small, dark)
        blit(spx, small, small, gap + sc * (small + gap), y_small + small + gap, light)
        bpy.data.images.remove(img)
    out = bpy.data.images.new("contact_sheet", W, H, alpha=True)
    out.pixels[:] = sheet
    out.filepath_raw = SHEET
    out.file_format = "PNG"
    out.save()
    log("contact sheet %s size=%dx%d order=%s" % (SHEET, W, H, items))


# ---------------------------------------------------------------- main


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    force = "--force" in argv
    wanted = [a for a in argv if not a.startswith("--")] or ORDER
    unknown = [a for a in wanted if a not in ITEMS]
    if unknown:
        invalid("unknown items %s; known: %s" % (unknown, ORDER))
    check_toon_outlines()
    ramp = bpy.data.images.load(os.path.join(TEXTURES, RAMP_PNG))
    rpx = ramp.pixels[:]
    steps = sorted({round(rpx[i], 3) for i in range(0, len(rpx), 4)})
    log("ramp %s %dx%d red steps=%s" % (RAMP_PNG, ramp.size[0], ramp.size[1], steps))
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(SHEET_DIR, exist_ok=True)
    manifest = {}
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as f:
            manifest = json.load(f)
    entries = manifest.get("items", {})
    rendered, skipped = [], []
    for item in wanted:
        hashes = source_hashes(item)
        path = os.path.join(OUT_DIR, item + ".png")
        prev = entries.get(item, {})
        fresh = (
            prev.get("sources") == hashes
            and prev.get("style") == STYLE
            and os.path.exists(path)
        )
        if fresh and not force:
            skipped.append(item)
            continue
        render_item(item, path)
        entries[item] = {
            "png": item + ".png",
            "class": ITEMS[item][0],
            "style": STYLE,
            "sources": hashes,
        }
        rendered.append(item)
    manifest = {
        "generator": "tools/blender/thumbnails/render_kit_thumbnails.py",
        "style": STYLE,
        "size": SIZE,
        "items": {k: entries[k] for k in ORDER if k in entries},
    }
    with open(MANIFEST, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2, sort_keys=False)
        f.write("\n")
    log("rendered=%s skipped=%s" % (rendered, skipped))
    have = [k for k in ORDER if os.path.exists(os.path.join(OUT_DIR, k + ".png"))]
    contact_sheet(have)
    log("THUMBS_OK %d thumbnails" % len(have))


if __name__ == "__main__":
    main()
