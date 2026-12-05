class_name TestBuildViewKit
extends GdUnitTestSuite
## The kit piece each object and wall uses, and BuildView drawing them with
## the cutaway.

const NORTH := BuildGrid.Side.NORTH
const WEST := BuildGrid.Side.WEST
const DOOR_EDGE := Vector3i(3, 5, NORTH)
const GLASS_EDGE := Vector3i(2, 5, NORTH)

var _grid: BuildGrid
var _view: BuildView


## The 3x3 room of test_build_view_cutaway, with a door and a glass wall in
## the south side.
func before() -> void:
	_grid = BuildGrid.new(Vector2i(8, 8))
	for y in range(2, 5):
		for x in range(2, 5):
			_grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for i in range(2, 5):
		_grid.apply(BuildEdit.place_wall(Vector2i(i, 2), NORTH))
		_grid.apply(BuildEdit.place_wall(Vector2i(i, 4), BuildGrid.Side.SOUTH))
		_grid.apply(BuildEdit.place_wall(Vector2i(2, i), WEST))
		_grid.apply(BuildEdit.place_wall(Vector2i(4, i), BuildGrid.Side.EAST))
	_grid.apply(BuildEdit.place_object(&"seat_row", Vector2i(2, 3), 0))
	_view = BuildView.new()
	_view.wall_kind_source = func(cell: Vector2i, side: int) -> int:
		var edge := Vector3i(cell.x, cell.y, side)
		if edge == DOOR_EDGE:
			return InteriorKit.WallKind.DOOR
		if edge == GLASS_EDGE:
			return InteriorKit.WallKind.GLASS
		return InteriorKit.WallKind.PLAIN
	add_child(_view)
	_view.refresh(_grid)


func after() -> void:
	_view.free()


func _toward_eye(yaw_degrees: float) -> Vector3:
	return Basis(Vector3.UP, deg_to_rad(yaw_degrees)) * Vector3(0.0, 1.0, 1.0).normalized()


func test_desk_scanner_and_seats_use_their_kit_pieces() -> void:
	for id in [&"checkin_desk", &"security_scanner", &"seat_row"]:
		assert_object(BuildCatalog.get_def(id)).is_not_null()
		assert_str(InteriorKit.object_piece(id)).is_equal(str(id))
	assert_str(InteriorKit.object_piece(&"no_such_thing")).is_empty()


func test_wall_parts_per_kind_full_and_cut() -> void:
	var stub_y := InteriorKit.STUB_HEIGHT / InteriorKit.WALL_HEIGHT
	assert_str(InteriorKit.wall_parts(InteriorKit.WallKind.PLAIN, false)[0][0]).is_equal("wall")
	assert_str(InteriorKit.wall_parts(InteriorKit.WallKind.GLASS, false)[0][0]).is_equal(
		"wall_glass"
	)
	assert_str(InteriorKit.wall_parts(InteriorKit.WallKind.DOOR, false)[0][0]).is_equal("wall_door")
	assert_str(InteriorKit.wall_parts(InteriorKit.WallKind.BELT_HATCH, false)[0][0]).is_equal(
		"wall_belt_hatch"
	)
	var plain_cut: Array = InteriorKit.wall_parts(InteriorKit.WallKind.PLAIN, true)
	assert_str(plain_cut[0][0]).is_equal("wall")
	assert_float((plain_cut[0][1] as Transform3D).basis.get_scale().y).is_equal_approx(
		stub_y, 0.0001
	)
	var glass_cut: Array = InteriorKit.wall_parts(InteriorKit.WallKind.GLASS, true)
	assert_str(glass_cut[0][0]).is_equal(InteriorKit.GLASS_KERB)
	var door_cut: Array = InteriorKit.wall_parts(InteriorKit.WallKind.DOOR, true)
	assert_int(door_cut.size()).is_equal(2)
	for part in door_cut:
		var at: Transform3D = part[1]
		assert_str(part[0]).is_equal("wall")
		assert_float(absf(at.origin.x)).is_equal_approx(InteriorKit.JAMB_OFFSET, 0.0001)
		assert_float(at.basis.get_scale().x).is_equal_approx(InteriorKit.JAMB_WIDTH, 0.0001)
	var hatch_cut: Array = InteriorKit.wall_parts(InteriorKit.WallKind.BELT_HATCH, true)
	assert_int(hatch_cut.size()).is_equal(2)
	for part in hatch_cut:
		var at: Transform3D = part[1]
		assert_str(part[0]).is_equal("wall")
		assert_float(absf(at.origin.x)).is_equal_approx(InteriorKit.HATCH_JAMB_OFFSET, 0.0001)
		assert_float(at.basis.get_scale().x).is_equal_approx(InteriorKit.HATCH_JAMB_WIDTH, 0.0001)
	var post_cut: Transform3D = InteriorKit.post_parts(true)[0][1]
	assert_float(post_cut.basis.get_scale().y * InteriorKit.POST_HEIGHT).is_equal_approx(
		InteriorKit.STUB_HEIGHT, 0.0001
	)


func test_glass_kerb_keeps_only_the_kerb() -> void:
	assert_float(InteriorKit.GLASS_KERB_TOP).is_equal(InteriorKit.STUB_HEIGHT)
	var parts := InteriorKit.meshes(InteriorKit.GLASS_KERB)
	assert_int(parts.size()).is_equal(1)
	var box: AABB = (parts[0][0] as Mesh).get_aabb()
	assert_float(box.end.y).is_equal_approx(InteriorKit.STUB_HEIGHT, 0.003)
	assert_float(box.size.x).is_equal_approx(1.0, 0.01)


func test_door_leaves_keep_their_parked_offsets() -> void:
	var offsets := []
	for part in InteriorKit.meshes("wall_door"):
		offsets.append(snappedf((part[1] as Transform3D).origin.x, 0.01))
	offsets.sort()
	assert_array(offsets).is_equal([-0.61, 0.0, 0.61])


func test_placed_objects_keep_their_materials_and_ghosts_are_tinted() -> void:
	var def := BuildCatalog.get_def(&"seat_row")
	var real := auto_free(BuildView.make_object_node(def, null)) as Node3D
	var tint := StandardMaterial3D.new()
	var ghost := auto_free(BuildView.make_object_node(def, tint)) as Node3D
	var real_mesh := real.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var ghost_mesh := ghost.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	assert_object(real_mesh.material_override).is_null()
	assert_object(real_mesh.mesh.surface_get_material(0)).is_not_null()
	assert_object(ghost_mesh.material_override).is_same(tint)
	assert_int(_view.object_node_count()).is_equal(1)


func test_view_draws_the_south_side_as_stubs_from_the_south_east() -> void:
	_view.cutaway_enabled = true
	_view.update_cutaway(_toward_eye(45.0))
	var counts := _view.piece_counts()
	# South: door cut to 2 jambs, glass to its kerb, 1 plain stub. East: 3 stubs.
	assert_int(counts["wall_door"]).is_equal(0)
	assert_int(counts["wall_glass"]).is_equal(0)
	assert_int(counts[InteriorKit.GLASS_KERB]).is_equal(1)
	assert_int(counts["wall"]).is_equal(6 + 2 + 1 + 3)
	assert_int(counts["wall_post"]).is_equal(4)
	assert_int(counts["floor_tile"]).is_equal(9)
	assert_int(_view.cut_edges().size()).is_equal(6)
	var low := 0
	for at in _view.piece_transforms("wall_post"):
		if at.basis.get_scale().y < 0.5:
			low += 1
	assert_int(low).override_failure_message("only the south-east post is a stub").is_equal(1)


func test_view_draws_the_door_and_glass_full_from_the_north_west() -> void:
	_view.update_cutaway(_toward_eye(-135.0))
	var counts := _view.piece_counts()
	assert_int(counts["wall_door"]).is_equal(1)
	assert_int(counts["wall_glass"]).is_equal(1)
	assert_int(counts[InteriorKit.GLASS_KERB]).is_equal(0)
	assert_int(counts["wall"]).is_equal(10)
	var stubs := 0
	for at in _view.piece_transforms("wall"):
		if at.basis.get_scale().y < 0.5:
			stubs += 1
	assert_int(stubs).is_equal(6)


func test_cutaway_off_draws_every_wall_full() -> void:
	_view.update_cutaway(_toward_eye(45.0))
	_view.cutaway_enabled = false
	assert_int(_view.cut_edges().size()).is_equal(0)
	assert_int(_view.piece_counts()["wall_door"]).is_equal(1)
	_view.cutaway_enabled = true


func test_door_drops_with_a_neighbour_on_the_last_row_and_clears_when_walls_go() -> void:
	# A wall line on the grid's last row (SOUTH edges), door in the middle. Only
	# the neighbours have floor behind them, so only they cut on their own.
	var grid := BuildGrid.new(Vector2i(6, 5))
	for x in [2, 4]:
		grid.apply(BuildEdit.paint_floor(Vector2i(x, 4), BuildGrid.FLOOR_TILE, 1))
	for x in range(2, 5):
		grid.apply(BuildEdit.place_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH))
	var view := auto_free(BuildView.new()) as BuildView
	view.wall_kind_source = func(cell: Vector2i, side: int) -> int:
		if cell == Vector2i(3, 4) and side == BuildGrid.Side.SOUTH:
			return InteriorKit.WallKind.DOOR
		return InteriorKit.WallKind.PLAIN
	add_child(view)
	view.refresh(grid)
	assert_array(WallCutaway.wall_edges(grid)).contains_exactly(
		[
			Vector3i(2, 4, BuildGrid.Side.SOUTH),
			Vector3i(3, 4, BuildGrid.Side.SOUTH),
			Vector3i(4, 4, BuildGrid.Side.SOUTH)
		]
	)
	view.update_cutaway(_toward_eye(0.0))
	assert_int(view.cut_edges().size()).is_equal(3)
	assert_int(view.piece_counts()["wall_door"]).is_equal(0)
	assert_int(view.piece_counts()["wall"]).is_equal(2 + 2)
	# Two free ends, each joining only cut walls: two stub posts.
	assert_int(view.piece_counts()["wall_post"]).is_equal(2)
	for at in view.piece_transforms("wall_post"):
		assert_float(at.basis.get_scale().y).is_less(0.5)
	view.update_cutaway(_toward_eye(180.0))
	assert_int(view.piece_counts()["wall_door"]).is_equal(1)
	for x in range(2, 5):
		grid.apply(BuildEdit.remove_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH))
	view.refresh(grid)
	for piece in ["wall", "wall_door", "wall_post"]:
		assert_int(view.piece_counts()[piece]).override_failure_message(piece).is_equal(0)


func test_entrance_door_piece_drops_to_jambs_like_a_door_wall() -> void:
	# Room x 2..4, y 2..4 with plain walls beside the entrance on the south side.
	var grid := BuildGrid.new(Vector2i(8, 8))
	for y in range(2, 5):
		for x in range(2, 5):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for x in [2, 4]:
		grid.apply(BuildEdit.place_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH))
	var door_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(3, 4), 2)).object_id
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	var door := view.object_node(door_id)
	var back_edge := Vector3i(3, 5, NORTH)
	view.update_cutaway(_toward_eye(0.0))
	assert_array(view.cut_edges()).contains([back_edge])
	assert_bool(door.visible).is_false()
	assert_int(_jamb_count(view)).is_equal(2)
	view.update_cutaway(_toward_eye(180.0))
	assert_array(view.cut_edges()).not_contains([back_edge])
	assert_bool(door.visible).is_true()
	assert_int(_jamb_count(view)).is_equal(0)


func test_airside_exit_door_stays_visible_when_interior_wall_cuts() -> void:
	var grid := BuildGrid.new(Vector2i(8, 8))
	for y in range(2, 6):
		for x in range(2, 6):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for x in range(2, 6):
		grid.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.SOUTH))
	var exit_id := -1
	for edit in DoorPlacement.edits_for(
		grid, BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(3, 3), 2)
	):
		var res := grid.apply(edit)
		assert_bool(res.ok).is_true()
		if res.object_id > 0:
			exit_id = res.object_id
	var door_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(4, 3), 2)).object_id
	assert_int(exit_id).is_greater(0)
	assert_int(door_id).is_greater(0)
	var view := auto_free(BuildView.new()) as BuildView
	view.cutaway_enabled = true
	add_child(view)
	view.refresh(grid)
	var exit_node := view.object_node(exit_id)
	var door_node := view.object_node(door_id)
	var wall_edge := Vector3i(2, 4, NORTH)
	var exit_edge := Vector3i(3, 4, NORTH)
	view.update_cutaway(_toward_eye(0.0))
	assert_array(view.cut_edges()).contains([wall_edge])
	assert_array(view.cut_edges()).not_contains([exit_edge])
	assert_bool(exit_node.visible).is_true()
	assert_bool(door_node.visible).is_false()
	assert_int(_jamb_count(view)).is_equal(2)
	view.update_cutaway(_toward_eye(180.0))
	assert_bool(exit_node.visible).is_true()
	assert_bool(door_node.visible).is_false()
	assert_int(_jamb_count(view)).is_equal(2)


## Wall instances scaled to a jamb's width.
func _jamb_count(view: BuildView) -> int:
	var count := 0
	for at in view.piece_transforms("wall"):
		if is_equal_approx(at.basis.get_scale().x, InteriorKit.JAMB_WIDTH):
			count += 1
	return count


func test_a_redraw_before_refresh_uses_the_drawn_records() -> void:
	# The grid loses the entrance but the view has not been refreshed yet: a
	# cutaway redraw in between must not read the grid's (missing) record.
	var grid := BuildGrid.new(Vector2i(8, 8))
	for y in range(3, 5):
		for x in range(2, 5):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	var door_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(3, 4), 2)).object_id
	assert_int(door_id).is_greater(0)
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	assert_bool(grid.apply(BuildEdit.remove_object(door_id)).ok).is_true()
	view.update_cutaway(_toward_eye(0.0))
	assert_array(view.cut_edges()).contains([Vector3i(3, 5, NORTH)])
	assert_bool(view.object_node(door_id).visible).is_false()
	view.refresh(grid)
	assert_object(view.object_node(door_id)).is_null()


func test_main_scene_sun_keeps_tight_shadow_bias_for_cutaway_stubs() -> void:
	var scene := load("res://main/main.tscn") as PackedScene
	var state := scene.get_state()
	var props := {}
	for i in state.get_node_count():
		if str(state.get_node_name(i)) == "Sun":
			for p in state.get_node_property_count(i):
				props[str(state.get_node_property_name(i, p))] = state.get_node_property_value(i, p)
			break
	assert_bool(bool(props.get("shadow_enabled", false))).is_true()
	var bias := float(props.get("shadow_bias", -1.0))
	var normal_bias := float(props.get("shadow_normal_bias", -1.0))
	assert_float(bias).is_greater_equal(0.02)
	assert_float(bias).is_less_equal(0.06)
	assert_float(normal_bias).is_greater_equal(0.15)
	assert_float(normal_bias).is_less_equal(0.25)
	assert_float(float(props.get("shadow_blur", 0.0))).is_equal_approx(0.5, 0.1)
	assert_float(float(props.get("directional_shadow_max_distance", 0.0))).is_equal_approx(
		410.0, 0.1
	)


func test_cut_door_kerb_builds_low_profile_frame_and_threshold() -> void:
	var parts := InteriorKit.meshes(InteriorKit.DOOR_KERB)
	assert_int(parts.size()).is_equal(2)
	var frame_mesh := parts[0][0] as Mesh
	var frame_box: AABB = frame_mesh.get_aabb()
	var glass_box: AABB = (parts[1][0] as Mesh).get_aabb()
	assert_float(frame_box.position.y).is_greater_equal(-0.001)
	assert_float(frame_box.end.y).is_equal_approx(InteriorKit.STUB_HEIGHT, 0.001)
	assert_float(frame_box.position.x).is_equal_approx(-0.82, 0.001)
	assert_float(frame_box.end.x).is_equal_approx(0.82, 0.001)
	assert_float(glass_box.end.y).is_equal_approx(InteriorKit.STUB_HEIGHT, 0.001)
	var glass_mat := (parts[1][0] as Mesh).surface_get_material(0) as StandardMaterial3D
	assert_object(glass_mat).is_not_null()
	assert_bool(glass_mat.resource_path.ends_with("tp_glass.tres")).is_true()
	var arrays := frame_mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = (
		arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	)
	var tri_count := verts.size() if indices.is_empty() else indices.size()
	var dark_uv := Vector2.ZERO
	var frame_uv := Vector2.ZERO
	var found_dark := false
	var found_frame := false
	for t in range(0, tri_count - 2, 3):
		var i0 := t if indices.is_empty() else indices[t]
		var i1 := t + 1 if indices.is_empty() else indices[t + 1]
		var i2 := t + 2 if indices.is_empty() else indices[t + 2]
		var c := (verts[i0] + verts[i1] + verts[i2]) / 3.0
		if absf(c.x) < 0.35 and c.y <= InteriorKit.DOOR_THRESHOLD_TOP + 0.001:
			dark_uv = uvs[i0]
			found_dark = true
		elif absf(c.x) > 0.36 and absf(c.x) < 0.395 and c.y > 0.05:
			frame_uv = uvs[i0]
			found_frame = true
	assert_bool(found_dark).is_true()
	assert_bool(found_frame).is_true()
	assert_bool(dark_uv.is_zero_approx()).is_false()
	assert_bool(frame_uv.is_zero_approx()).is_false()
	assert_bool(dark_uv.is_equal_approx(frame_uv)).is_false()
	var door_body: Mesh = null
	for part in InteriorKit.meshes("wall_door"):
		if (part[1] as Transform3D).origin.is_zero_approx():
			door_body = part[0] as Mesh
			break
	assert_object(door_body).is_not_null()
	var door_uvs: PackedVector2Array = door_body.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	(
		assert_bool(
			Array(door_uvs).any(func(u: Vector2) -> bool: return u.is_equal_approx(dark_uv))
		)
		. is_true()
	)
	(
		assert_bool(
			Array(door_uvs).any(func(u: Vector2) -> bool: return u.is_equal_approx(frame_uv))
		)
		. is_true()
	)


func test_cut_entrance_and_exit_doors_keep_a_low_doorway_frame_visible() -> void:
	var grid := BuildGrid.new(Vector2i(8, 8))
	for y in range(2, 5):
		for x in range(2, 5):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply(BuildEdit.place_wall(Vector2i(4, 4), BuildGrid.Side.SOUTH))
	var entrance_id := (
		grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(3, 4), 2)).object_id
	)
	var exit_id := grid.apply(BuildEdit.place_object(&"exit_door", Vector2i(2, 4), 2)).object_id
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	var entrance_node := view.object_node(entrance_id)
	var exit_node := view.object_node(exit_id)
	view.update_cutaway(_toward_eye(0.0))
	assert_bool(entrance_node.visible).is_false()
	assert_bool(exit_node.visible).is_false()
	assert_int(view.piece_counts().get(InteriorKit.DOOR_KERB, 0)).is_equal(2)
	assert_int(_jamb_count(view)).is_equal(4)
	assert_array(view.cut_edges()).contains([Vector3i(3, 5, NORTH)])
	view.update_cutaway(_toward_eye(180.0))
	assert_bool(entrance_node.visible).is_true()
	assert_bool(exit_node.visible).is_true()
	assert_int(view.piece_counts().get(InteriorKit.DOOR_KERB, 0)).is_equal(0)
	assert_int(_jamb_count(view)).is_equal(0)


func test_daytime_floor_material_uses_warm_day_tint_and_lerps_into_night_glow() -> void:
	assert_float(_view.night_glow()).is_equal_approx(0.0, 0.001)
	assert_object(_view._floor_night_mat).is_not_null()
	var day_tint := _view._floor_night_mat.get_shader_parameter("albedo_tint") as Color
	assert_bool(day_tint.is_equal_approx(BuildView.DAY_FLOOR_TINT)).is_true()
	assert_float(day_tint.r).is_greater(day_tint.b)
	assert_float(float(_view._floor_night_mat.get_shader_parameter("light_gain"))).is_equal_approx(
		1.0, 0.001
	)

	_view.set_night_glow(1.0)
	var night_tint := _view._floor_night_mat.get_shader_parameter("albedo_tint") as Color
	assert_bool(night_tint.is_equal_approx(BuildView.DAY_FLOOR_TINT)).is_false()
	assert_float(night_tint.r).is_greater(day_tint.r)
	assert_float(float(_view._floor_night_mat.get_shader_parameter("light_gain"))).is_greater(1.2)

	_view.set_night_glow(0.0)
	var restored := _view._floor_night_mat.get_shader_parameter("albedo_tint") as Color
	assert_bool(restored.is_equal_approx(BuildView.DAY_FLOOR_TINT)).is_true()


func test_wall_and_post_wainscoting_keep_outer_bounds_and_match_trim_band() -> void:
	var wall_parts := InteriorKit.meshes("wall")
	var post_parts := InteriorKit.meshes("wall_post")
	assert_int(wall_parts.size()).is_equal(1)
	assert_int(post_parts.size()).is_equal(1)

	var wall_mesh := wall_parts[0][0] as Mesh
	var post_mesh := post_parts[0][0] as Mesh
	var wall_aabb := wall_mesh.get_aabb()
	var post_aabb := post_mesh.get_aabb()

	assert_vector(wall_aabb.position).is_equal_approx(
		Vector3(-0.5, 0.0, -0.07), Vector3.ONE * 0.001
	)
	assert_vector(wall_aabb.end).is_equal_approx(Vector3(0.5, 2.5, 0.07), Vector3.ONE * 0.001)
	assert_vector(post_aabb.position).is_equal_approx(
		Vector3(-0.08, 0.0, -0.08), Vector3.ONE * 0.001
	)
	assert_vector(post_aabb.end).is_equal_approx(Vector3(0.08, 2.54, 0.08), Vector3.ONE * 0.001)

	var wall_trim := _swatch_uvs_in_y_band(wall_mesh, 0.0, 0.08)
	var wall_wood := _swatch_uvs_in_y_band(wall_mesh, 0.08, 0.27)
	var wall_rail := _swatch_uvs_in_y_band(wall_mesh, 0.27, 0.30)
	var wall_upper := _swatch_uvs_in_y_band(wall_mesh, 0.30, 2.44)
	var post_trim := _swatch_uvs_in_y_band(post_mesh, 0.0, 0.08)
	var post_wood := _swatch_uvs_in_y_band(post_mesh, 0.08, 0.27)
	var post_rail := _swatch_uvs_in_y_band(post_mesh, 0.27, 0.30)

	assert_bool(wall_trim.is_empty()).is_false()
	assert_bool(wall_wood.is_empty()).is_false()
	assert_bool(wall_rail.is_empty()).is_false()
	assert_bool(wall_upper.is_empty()).is_false()
	assert_bool(post_trim.is_empty()).is_false()
	assert_bool(post_wood.is_empty()).is_false()
	assert_bool(post_rail.is_empty()).is_false()

	# Wainscot wood differs from trim and upper cream wall, and shares UV cell with post wood.
	assert_float((wall_wood[0] as Vector2).distance_to(wall_trim[0] as Vector2)).is_greater(0.02)
	assert_float((wall_wood[0] as Vector2).distance_to(wall_upper[0] as Vector2)).is_greater(0.02)
	assert_bool((wall_trim[0] as Vector2).is_equal_approx(post_trim[0] as Vector2)).is_true()
	assert_bool((wall_rail[0] as Vector2).is_equal_approx(wall_trim[0] as Vector2)).is_true()
	assert_bool((post_rail[0] as Vector2).is_equal_approx(post_trim[0] as Vector2)).is_true()
	assert_float(absf((wall_wood[0] as Vector2).x - (post_wood[0] as Vector2).x)).is_less(0.001)


func _swatch_uvs_in_y_band(mesh: Mesh, y_lo: float, y_hi: float) -> Array[Vector2]:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = (
		arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	)
	var tri_n := verts.size() if idx.is_empty() else idx.size()
	var out: Array[Vector2] = []
	for t in range(0, tri_n - 2, 3):
		var i0 := t if idx.is_empty() else idx[t]
		var i1 := t + 1 if idx.is_empty() else idx[t + 1]
		var i2 := t + 2 if idx.is_empty() else idx[t + 2]
		var ys: Array[float] = [verts[i0].y, verts[i1].y, verts[i2].y]
		if ys.min() >= y_lo - 0.001 and ys.max() <= y_hi + 0.001:
			var cy: float = (ys[0] + ys[1] + ys[2]) / 3.0
			if cy > y_lo + 0.002 and cy < y_hi - 0.002:
				out.append((uvs[i0] + uvs[i1] + uvs[i2]) / 3.0)
	return out
