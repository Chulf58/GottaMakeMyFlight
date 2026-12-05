class_name FloorCoding
extends RefCounted
## Zone/room floor bucket classification and outline-free doorway welcome and
## wayfinding mats for BuildView. Uses cached procedural ShaderMaterials on
## toon.gdshader (next_pass = null) with no new .tres files under
## game/assets/materials/.

const BUCKETS: Array[StringName] = [
	&"landside",
	&"airside",
	&"food_warm",
	&"retail_warm",
	&"lounge_cozy",
	&"restroom_cool",
	&"staff_subtle",
	&"baggage_util",
]
const BUCKET_TINTS := {
	&"food_warm": Color(1.04, 0.90, 0.78),
	&"retail_warm": Color(1.02, 0.94, 0.82),
	&"lounge_cozy": Color(0.95, 0.90, 0.96),
	&"restroom_cool": Color(0.84, 0.94, 0.92),
	&"staff_subtle": Color(0.88, 0.91, 0.96),
	&"baggage_util": Color(0.90, 0.89, 0.87),
	&"airside": Color(0.90, 0.94, 1.00),
	&"landside": Color.WHITE,
}
const ROOM_BUCKETS := {
	&"cafe": &"food_warm",
	&"restaurant": &"food_warm",
	&"bar": &"food_warm",
	&"kiosk": &"retail_warm",
	&"duty_free": &"retail_warm",
	&"fashion": &"retail_warm",
	&"pharmacy": &"retail_warm",
	&"lounge": &"lounge_cozy",
	&"play_area": &"lounge_cozy",
	&"toilet": &"restroom_cool",
	&"shower": &"restroom_cool",
	&"break_room": &"staff_subtle",
	&"bag_room": &"baggage_util",
	&"baggage_claim": &"baggage_util",
}
const MAT_DOOR_IDS: Array[StringName] = [
	&"entrance_door",
	&"exit_door",
	&"airside_exit_door",
]
## Base mat sits at floor_y + 0.003; border + chevron sit +0.0008 higher
## (0.0038), strictly below ContactShadow.CONTACT_Y (0.006) and RoomView.TINT_Y (0.010).
const MAT_Y := 0.003
const STRIPE_OFFSET_Y := 0.0008
const MAT_SKIRT_H := 0.0025
const MAT_WIDTH := 0.82
const NIGHT_MAT_TINT := Color(1.06, 0.96, 0.84)
const TOON_SHADER_PATH := "res://shaders/toon.gdshader"
const RAMP_TEXTURE_PATH := "res://assets/textures/tp_toon_ramp_1d_d.png"
const MAT_SPECS := {
	&"entrance_door":
	{
		"base": Color(0.76, 0.44, 0.30),
		"accent": Color(0.95, 0.89, 0.78),
		"dir": 1.0,
		"depth": 0.54,
		"center_z": -0.11,
	},
	&"exit_door":
	{
		"base": Color(0.26, 0.48, 0.74),
		"accent": Color(0.92, 0.96, 1.00),
		"dir": -1.0,
		"depth": 0.54,
		"center_z": -0.11,
	},
	&"airside_exit_door":
	{
		"base": Color(0.30, 0.58, 0.44),
		"accent": Color(0.93, 0.96, 0.90),
		"dir": -1.0,
		"depth": 0.48,
		"center_z": -0.04,
	},
}

static var _white_tex: ImageTexture
static var _mat_arrays: Dictionary = {}


## Floor bucket id for `cell` on `grid`, with rooms taking precedence over
## airside/landside zone classification.
static func bucket_for(
	grid: BuildGrid, cell: Vector2i, airside_bytes: PackedByteArray
) -> StringName:
	if grid == null or not grid.in_bounds(cell):
		return &"landside"
	var room_id := grid.room_at(cell)
	if room_id != 0:
		var room_type := StringName(grid.get_room(room_id).get("type", &""))
		return ROOM_BUCKETS.get(room_type, &"landside")
	var idx := cell.y * grid.size.x + cell.x
	if idx >= 0 and idx < airside_bytes.size() and airside_bytes[idx] != 0:
		return &"airside"
	return &"landside"


## Color multiplier applied on top of BuildView's floor tint for `bucket`.
static func bucket_tint(bucket: StringName) -> Color:
	return BUCKET_TINTS.get(bucket, Color.WHITE)


## Airside mask extended to indoor non-security furniture footprints connected
## over open edges (`WallKind.NONE`) so airside chairs and desks do not leave
## landside floor patches underneath them.
static func airside_display_bytes(grid: BuildGrid) -> PackedByteArray:
	var out := GridPathing.airside_cells(grid)
	if out.is_empty() or out.find(1) < 0:
		return out
	var area := grid.flood_area()
	if area.size.x <= 0 or area.size.y <= 0:
		return out
	var w := grid.size.x
	var queue: Array[Vector2i] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if out[y * w + x] == 1:
				queue.append(Vector2i(x, y))
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		for side in 4:
			if grid.wall_kind(cur, side) != BuildGrid.WallKind.NONE:
				continue
			var nxt := cur + BuildGrid.SIDE_STEP[side]
			if not area.has_point(nxt) or grid.crosses_airside_exit(cur, nxt):
				continue
			var n_idx := nxt.y * w + nxt.x
			if out[n_idx] != 0 or not grid.is_indoor(nxt):
				continue
			var obj_id := grid.object_at(nxt)
			if obj_id == 0:
				continue
			var def_id := StringName(grid.get_object(obj_id).get("def", &""))
			if (
				BuildCatalog.is_security(def_id)
				or BuildCatalog.is_any_door(def_id)
				or def_id == SecurityLanes.XRAY_BELT
				or def_id == SecurityLanes.TRAY_TABLE
			):
				continue
			out[n_idx] = 1
			queue.append(nxt)
	return out


static func is_mat_door(door_id: StringName) -> bool:
	return MAT_SPECS.has(door_id)


static func door_mat_base_color(door_id: StringName) -> Color:
	return MAT_SPECS.get(door_id, {}).get("base", Color.WHITE)


static func door_mat_accent_color(door_id: StringName) -> Color:
	return MAT_SPECS.get(door_id, {}).get("accent", Color.WHITE)


## World transform of a doorway mat inside the 1x1 door anchor cell, matching
## BuildView's `-facing * PI / 2.0` door rotation at `floor_y + MAT_Y`.
static func door_mat_transform(grid: BuildGrid, anchor: Vector2i, facing: int) -> Transform3D:
	var origin := grid.cell_to_world(anchor) + Vector3(0.0, MAT_Y, 0.0)
	return Transform3D(Basis(Vector3.UP, -float(facing) * PI / 2.0), origin)


## Per-view ArrayMesh + isolated ShaderMaterial pair so night glow updates stay
## local to one BuildView instance while reusing cached surface geometry.
static func make_view_mat_bundle(door_id: StringName) -> Dictionary:
	var arrays := _ensure_mat_arrays(door_id)
	var base_mat := _make_mat_material(door_mat_base_color(door_id))
	var accent_mat := _make_mat_material(door_mat_accent_color(door_id))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays[0])
	mesh.surface_set_material(0, base_mat)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays[1])
	mesh.surface_set_material(1, accent_mat)
	return {"mesh": mesh, "base_mat": base_mat, "accent_mat": accent_mat}


## Scales a doorway mat bundle's toon materials gently with `strength` (0..1).
static func apply_mat_night_glow(bundle: Dictionary, door_id: StringName, strength: float) -> void:
	var tint := Color.WHITE.lerp(NIGHT_MAT_TINT, clampf(strength, 0.0, 1.0) * 0.70)
	var gain := 1.0 + 0.32 * clampf(strength, 0.0, 1.0)
	var base_mat := bundle.get("base_mat") as ShaderMaterial
	if base_mat != null:
		base_mat.set_shader_parameter("albedo_tint", door_mat_base_color(door_id) * tint)
		base_mat.set_shader_parameter("light_gain", gain)
	var accent_mat := bundle.get("accent_mat") as ShaderMaterial
	if accent_mat != null:
		accent_mat.set_shader_parameter("albedo_tint", door_mat_accent_color(door_id) * tint)
		accent_mat.set_shader_parameter("light_gain", gain)


static func _ensure_mat_arrays(door_id: StringName) -> Array:
	if _mat_arrays.has(door_id):
		return _mat_arrays[door_id]
	var spec: Dictionary = MAT_SPECS[door_id]
	var dir := float(spec["dir"])
	var mat_depth := float(spec["depth"])
	var center_z := float(spec["center_z"])
	var hw := MAT_WIDTH * 0.5
	var z0 := center_z - mat_depth * 0.5
	var z1 := center_z + mat_depth * 0.5

	var base_st := SurfaceTool.new()
	base_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_box_no_bottom(base_st, Vector3(-hw, -MAT_SKIRT_H, z0), Vector3(hw, 0.0, z1))
	var base_arrays := base_st.commit_to_arrays()

	var accent_st := SurfaceTool.new()
	accent_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := STRIPE_OFFSET_Y
	var margin := 0.025
	var bw := 0.028
	var ix0 := -hw + margin
	var ix1 := hw - margin
	var iz0 := z0 + margin
	var iz1 := z1 - margin
	# Miter-free border strips with zero coplanar overlap at corners.
	_add_up_quad(
		accent_st,
		Vector3(ix0, y, iz0),
		Vector3(ix1, y, iz0),
		Vector3(ix1, y, iz0 + bw),
		Vector3(ix0, y, iz0 + bw)
	)
	_add_up_quad(
		accent_st,
		Vector3(ix0, y, iz1 - bw),
		Vector3(ix1, y, iz1 - bw),
		Vector3(ix1, y, iz1),
		Vector3(ix0, y, iz1)
	)
	_add_up_quad(
		accent_st,
		Vector3(ix0, y, iz0 + bw),
		Vector3(ix0 + bw, y, iz0 + bw),
		Vector3(ix0 + bw, y, iz1 - bw),
		Vector3(ix0, y, iz1 - bw)
	)
	_add_up_quad(
		accent_st,
		Vector3(ix1 - bw, y, iz0 + bw),
		Vector3(ix1, y, iz0 + bw),
		Vector3(ix1, y, iz1 - bw),
		Vector3(ix1 - bw, y, iz1 - bw)
	)

	# Bold directional chevron centred cleanly inside the border.
	var wing_x := 0.21
	var tip_z := center_z + dir * 0.115
	var notch_z := center_z + dir * 0.035
	var wing_front_z := center_z - dir * 0.035
	var wing_back_z := center_z - dir * 0.115
	var apex := Vector3(0.0, y, tip_z)
	var notch := Vector3(0.0, y, notch_z)
	var left_front := Vector3(-wing_x, y, wing_front_z)
	var left_back := Vector3(-wing_x, y, wing_back_z)
	var right_front := Vector3(wing_x, y, wing_front_z)
	var right_back := Vector3(wing_x, y, wing_back_z)
	_add_up_quad(accent_st, left_front, apex, notch, left_back)
	_add_up_quad(accent_st, apex, right_front, right_back, notch)

	var accent_arrays := accent_st.commit_to_arrays()
	var pair := [base_arrays, accent_arrays]
	_mat_arrays[door_id] = pair
	return pair


static func _add_box_no_bottom(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	# Top (+Y)
	_add_up_quad(
		st,
		Vector3(lo.x, hi.y, lo.z),
		Vector3(hi.x, hi.y, lo.z),
		Vector3(hi.x, hi.y, hi.z),
		Vector3(lo.x, hi.y, hi.z)
	)
	# North (-Z)
	_add_quad(
		st,
		Vector3(hi.x, hi.y, lo.z),
		Vector3(lo.x, hi.y, lo.z),
		Vector3(lo.x, lo.y, lo.z),
		Vector3(hi.x, lo.y, lo.z),
		Vector3(0.0, 0.0, -1.0)
	)
	# South (+Z)
	_add_quad(
		st,
		Vector3(lo.x, hi.y, hi.z),
		Vector3(hi.x, hi.y, hi.z),
		Vector3(hi.x, lo.y, hi.z),
		Vector3(lo.x, lo.y, hi.z),
		Vector3(0.0, 0.0, 1.0)
	)
	# West (-X)
	_add_quad(
		st,
		Vector3(lo.x, hi.y, lo.z),
		Vector3(lo.x, hi.y, hi.z),
		Vector3(lo.x, lo.y, hi.z),
		Vector3(lo.x, lo.y, lo.z),
		Vector3(-1.0, 0.0, 0.0)
	)
	# East (+X)
	_add_quad(
		st,
		Vector3(hi.x, hi.y, hi.z),
		Vector3(hi.x, hi.y, lo.z),
		Vector3(hi.x, lo.y, lo.z),
		Vector3(hi.x, lo.y, hi.z),
		Vector3(1.0, 0.0, 0.0)
	)


static func _add_up_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# Ensure Godot CW front-face winding for +Y normal.
	if (b - a).cross(c - a).y > 0.0:
		_add_quad(st, a, d, c, b, Vector3.UP)
	else:
		_add_quad(st, a, b, c, d, Vector3.UP)


static func _add_quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3
) -> void:
	var corners: Array[Vector3] = [a, b, c, a, c, d]
	for v in corners:
		st.set_normal(normal)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(v)


static func _make_mat_material(tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(TOON_SHADER_PATH) as Shader
	mat.next_pass = null
	mat.set_shader_parameter("albedo_texture", _get_white_texture())
	mat.set_shader_parameter("ramp_texture", load(RAMP_TEXTURE_PATH) as Texture2D)
	mat.set_shader_parameter("albedo_tint", tint)
	mat.set_shader_parameter("light_gain", 1.0)
	return mat


static func _get_white_texture() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.set_pixel(0, 0, Color.WHITE)
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex
