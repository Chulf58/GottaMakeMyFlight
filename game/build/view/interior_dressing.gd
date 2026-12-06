class_name InteriorDressing
extends RefCounted
## Mounts curated Toon Series Batch 1A static dressing props onto placed
## terminal furniture/fixtures inside BuildView._sync_objects(). Calling this
## from _sync_objects() (never inside make_object_node()) keeps placement ghosts
## and ContactShadow.furniture_specs() free of clutter while inheriting indoor
## Sun-shadow toggling and queue_free() cleanup automatically.
##
## tfp_bookshelf_01a (1.60 x 2.35 x 0.55 m) is intentionally omitted because
## existing 2x1/2x2 fixtures fill their back edges up to the 0.08 m inset and
## mounting a 0.55 m deep bookshelf behind/on them would clip walls or furniture.

const PATH_MIRROR := "res://assets/decor/tfp_bathroom_mirror_01a.glb"
const PATH_TOWEL := "res://assets/decor/tfp_bathroom_towel_01a.glb"
const PATH_TP := "res://assets/decor/tfp_bathroom_toilet_paper_01a.glb"
const PATH_SOAP := "res://assets/decor/tfp_soap_01a.glb"
const PATH_BOTTLE_1 := "res://assets/decor/tfp_bottle_01a.glb"
const PATH_BOTTLE_2 := "res://assets/decor/tfp_bottle_02a.glb"
const PATH_BREAD := "res://assets/decor/tfp_bread_01a.glb"
const PATH_BOOKS := "res://assets/decor/tfp_books_01a.glb"
const PATH_RUG := "res://assets/decor/tfp_rug_01a.glb"
const PATH_TV := "res://assets/decor/tfp_tv_01a.glb"
const PATH_EXTINGUISHER := "res://assets/decor/ti_extinguisher_1a.glb"
const PATH_BRIEFCASE_A := "res://assets/decor/tcp_briefcase_01a.glb"
const PATH_BRIEFCASE_B := "res://assets/decor/tcp_briefcase_01b.glb"

static var _cache: Dictionary = {}


## Attaches a `"Dressing"` Node3D containing curated static props to `root` when
## `def_id` has a dressing layout, keyed by `object_id` for subtle variety.
## Returns the created `"Dressing"` Node3D, or null for undressed defs.
static func dress_object(root: Node3D, def_id: StringName, object_id: int) -> Node3D:
	if root == null:
		return null
	var specs := _specs_for(def_id, posmod(object_id, 4))
	if specs.is_empty():
		return null
	var dressing := Node3D.new()
	dressing.name = "Dressing"
	for spec: Array in specs:
		var prop := _instantiate(spec[0] as String)
		if prop == null:
			continue
		prop.position = spec[1] as Vector3
		prop.rotation.y = deg_to_rad(float(spec[2]))
		prop.scale = spec[3] as Vector3
		dressing.add_child(prop)
	if dressing.get_child_count() == 0:
		dressing.free()
		return null
	root.add_child(dressing)
	return dressing


static func _instantiate(path: String) -> Node3D:
	if not _cache.has(path):
		_cache[path] = load(path) as PackedScene
	var scene := _cache[path] as PackedScene
	if scene == null:
		return null
	return scene.instantiate() as Node3D


static func _prop(path: String, pos: Vector3, yaw_deg: float = 0.0, scale_f: float = 1.0) -> Array:
	return [path, pos, yaw_deg, Vector3.ONE * scale_f]


static func _specs_for(def_id: StringName, variant: int) -> Array:
	var flip := -1.0 if variant % 2 == 1 else 1.0
	var briefcase := PATH_BRIEFCASE_A if variant % 2 == 0 else PATH_BRIEFCASE_B
	match def_id:
		&"cafe_counter":
			var out := [
				_prop(PATH_BREAD, Vector3(-0.22, 0.98, 0.24), 12.0 * flip, 0.95),
				_prop(PATH_BOTTLE_1, Vector3(-0.04, 0.98, -0.20), 0.0, 0.78),
			]
			if variant % 2 == 0:
				out.append(_prop(PATH_BOTTLE_2, Vector3(0.02, 0.98, -0.28), 25.0, 0.80))
			return out
		&"bar_counter":
			var out := [
				_prop(PATH_BOTTLE_1, Vector3(-0.70, 1.05, -0.46), 15.0, 0.85),
				_prop(PATH_BOTTLE_2, Vector3(0.68, 1.05, -0.44), -20.0, 0.88),
				_prop(PATH_BREAD, Vector3(-0.30 * flip, 1.05, -0.48), 8.0 * flip, 0.90),
			]
			if variant >= 2:
				out.append(_prop(PATH_BOTTLE_2, Vector3(0.28, 1.05, -0.34), 30.0, 0.82))
			return out
		&"cafe_table":
			return [
				_prop(PATH_BREAD, Vector3(0.0, 0.78, -0.06 * flip), 15.0 * flip, 0.76),
				_prop(PATH_BOTTLE_2, Vector3(0.0, 0.78, 0.16 * flip), 0.0, 0.68),
			]
		&"restaurant_table":
			var out := [
				_prop(PATH_BREAD, Vector3(-0.22, 0.78, 0.0), 10.0 * flip, 0.88),
				_prop(PATH_BOTTLE_1, Vector3(0.34, 0.78, -0.02 * flip), 0.0, 0.78),
			]
			if variant % 2 == 0:
				out.append(_prop(PATH_BOTTLE_2, Vector3(-0.72, 0.78, 0.02), 0.0, 0.76))
			return out
		&"kiosk_display":
			return [
				_prop(PATH_BOOKS, Vector3(0.0, 1.21, -0.18), 0.0, 0.42),
				_prop(
					PATH_BOTTLE_1 if variant % 2 == 0 else PATH_BOTTLE_2,
					Vector3(-0.51, 1.21, -0.14),
					0.0,
					0.65
				),
				_prop(
					PATH_BOTTLE_2 if variant % 2 == 0 else PATH_BOTTLE_1,
					Vector3(0.49, 1.21, -0.14),
					0.0,
					0.65
				),
			]
		&"duty_free_shelf":
			return [
				_prop(PATH_BOOKS, Vector3(-0.45 * flip, 0.10, -0.03), 0.0, 0.46),
				_prop(PATH_BOTTLE_1, Vector3(0.46 * flip, 0.52, -0.04), 0.0, 0.75),
				_prop(PATH_BOTTLE_2, Vector3(-0.46 * flip, 1.36, -0.14), 0.0, 0.70),
			]
		&"pharmacy_shelf":
			return [
				_prop(PATH_BOOKS, Vector3(-0.45 * flip, 1.75, -0.10), 0.0, 0.45),
				_prop(PATH_BOTTLE_1, Vector3(0.45 * flip, 1.75, -0.10), 0.0, 0.78),
				_prop(PATH_BOTTLE_2, Vector3(0.79, 0.51, -0.04), 0.0, 0.72),
			]
		&"toilet_sink":
			return [
				[PATH_MIRROR, Vector3(0.0, 1.12, -0.345), 0.0, Vector3(0.84, 1.14, 0.84)],
				_prop(PATH_SOAP, Vector3(-0.27, 0.90, -0.18), 8.0 * flip, 0.90),
				_prop(PATH_TOWEL, Vector3(0.29, 0.90, 0.18), 0.0, 0.55),
			]
		&"toilet_stall":
			var wall_x := -0.396 if variant % 2 == 0 else 0.396
			var tp_yaw := 0.0 if variant % 2 == 0 else 180.0
			return [_prop(PATH_TP, Vector3(wall_x, 0.68, -0.26), tp_yaw, 0.85)]
		&"lounge_sofa":
			return [
				[PATH_RUG, Vector3(0.0, 0.007, 0.13), 0.0, Vector3(0.66, 0.45, 0.64)],
			]
		&"lounge_armchair":
			return [_prop(briefcase, Vector3(0.28 * flip, 0.0, 0.38), 90.0 + 10.0 * flip, 0.76)]
		&"work_desk":
			return [
				_prop(PATH_BOOKS, Vector3(-0.46 * flip, 0.78, -0.52), 6.0 * flip, 0.58),
				_prop(PATH_BOTTLE_2, Vector3(0.62 * flip, 0.78, -0.44), 0.0, 0.72),
				_prop(
					briefcase, Vector3(0.80 * flip, 0.0, 0.38), 180.0 if flip < 0.0 else 0.0, 0.88
				),
			]
		&"info_desk":
			return [
				_prop(PATH_TV, Vector3(0.18, 1.00, -0.06), 0.0, 0.58),
				_prop(PATH_EXTINGUISHER, Vector3(0.80, 0.0, 0.51), -15.0, 0.72),
			]
		&"checkin_desk":
			return [
				_prop(PATH_BOOKS, Vector3(-0.18, 1.08, 0.16), -8.0, 0.42),
				_prop(PATH_EXTINGUISHER, Vector3(-0.80, 0.0, 0.51), 15.0, 0.72),
			]
		_:
			return []
