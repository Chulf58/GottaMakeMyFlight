class_name TestFloorCodingAndMats
extends GdUnitTestSuite
## Zone/room-coded floor buckets, BuildGrid room/zone dirty versions,
## GridPathing.airside_cells(), and outline-free doorway mats in BuildView.

var _ref_grid: BuildGrid


func before() -> void:
	_ref_grid = BuildGrid.new()
	assert_bool(ReferenceTerminal.build(_ref_grid)).is_true()


func _make_empty_box_grid(origin := Vector3.ZERO) -> BuildGrid:
	var grid := BuildGrid.new(Vector2i(10, 10), origin)
	var edits: Array[BuildEdit] = []
	for y in range(2, 8):
		for x in range(2, 8):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).is_true()
	EnclosureKit.close_floor(grid)
	return grid


func test_save_version_stays_three_and_airside_cells_separate_zones() -> void:
	assert_int(BuildGridSave.SAVE_VERSION).is_equal(3)

	# Without an entrance_door or airside anchors, airside_cells returns all zeros.
	var no_anchor := _make_empty_box_grid()
	var empty_mask := GridPathing.airside_cells(no_anchor)
	assert_int(empty_mask.size()).is_equal(no_anchor.size.x * no_anchor.size.y)
	assert_int(empty_mask.find(1)).is_equal(-1)

	# In ReferenceTerminal, y = 2..8 is airside and y = 10..17 (and y = 9 south of
	# divider) is landside.
	var mask := GridPathing.airside_cells(_ref_grid)
	var w := _ref_grid.size.x
	assert_int(mask[4 * w + 10]).is_equal(1)
	assert_int(mask[ReferenceTerminal.EXIT_CELL.y * w + ReferenceTerminal.EXIT_CELL.x]).is_equal(1)
	assert_int(mask[12 * w + 10]).is_equal(0)
	(
		assert_int(mask[ReferenceTerminal.ENTRANCE_CELL.y * w + ReferenceTerminal.ENTRANCE_CELL.x])
		. is_equal(0)
	)
	assert_bool(GridPathing.is_airside_area(_ref_grid, Rect2i(8, 3, 2, 2))).is_true()
	assert_bool(GridPathing.is_airside_area(_ref_grid, Rect2i(8, 12, 2, 2))).is_false()


func test_bucket_for_covers_all_14_room_types_and_zone_precedence() -> void:
	var expected := {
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
	assert_int(RoomTypes.ids().size()).is_equal(14)
	var grid := BuildGrid.new(Vector2i(10, 10))
	for y in range(1, 9):
		for x in range(1, 9):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	var airside := PackedByteArray()
	airside.resize(grid.size.x * grid.size.y)
	airside.fill(1)

	for type_id: StringName in RoomTypes.ids():
		assert_bool(expected.has(type_id)).override_failure_message(str(type_id)).is_true()
		var room_res := grid.apply(BuildEdit.place_room(Rect2i(2, 2, 4, 4), type_id))
		assert_bool(room_res.ok).override_failure_message(str(type_id)).is_true()
		# Room takes precedence over airside zone!
		assert_that(FloorCoding.bucket_for(grid, Vector2i(3, 3), airside)).is_equal(
			expected[type_id]
		)
		assert_bool(grid.apply(BuildEdit.remove_room(room_res.room_id)).ok).is_true()

	# Unroomed cell follows airside vs landside.
	assert_that(FloorCoding.bucket_for(grid, Vector2i(3, 3), airside)).is_equal(&"airside")
	airside.fill(0)
	assert_that(FloorCoding.bucket_for(grid, Vector2i(3, 3), airside)).is_equal(&"landside")
	assert_bool(FloorCoding.bucket_tint(&"landside").is_equal_approx(Color.WHITE)).is_true()


func test_dirty_versions_and_selective_floor_rebuilds_in_build_view() -> void:
	var grid := _make_empty_box_grid()
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	var r0 := view.floor_rebuilds
	var room_v0 := grid.room_version()
	var zone_v0 := grid.zone_version()

	# Placing non-anchor furniture never triggers floor rebuilds.
	var pot_res := grid.apply(BuildEdit.place_object(&"plant_pot_1a", Vector2i(3, 3), 0))
	assert_bool(pot_res.ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0)
	assert_int(grid.room_version()).is_equal(room_v0)
	assert_int(grid.zone_version()).is_equal(zone_v0)

	# Painting zone change on existing floor increments zone_version and rebuilds floors.
	var zone_edit := BuildEdit.paint_floor(Vector2i(5, 5), BuildGrid.FLOOR_TILE, 2)
	assert_bool(grid.apply(zone_edit).ok).is_true()
	assert_int(grid.zone_version()).is_equal(zone_v0 + 1)
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 1)

	# PLACE_ROOM, RESIZE_ROOM, REMOVE_ROOM increment room_version and rebuild floor buckets.
	var room_res := grid.apply(BuildEdit.place_room(Rect2i(4, 3, 3, 3), &"cafe"))
	assert_bool(room_res.ok).is_true()
	assert_int(grid.room_version()).is_equal(room_v0 + 1)
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 2)
	assert_bool(view._floor_batches.has(&"food_warm")).is_true()
	(
		assert_int(
			(view._floor_batches[&"food_warm"][0] as MultiMeshInstance3D).multimesh.instance_count
		)
		. is_equal(9)
	)

	(
		assert_bool(grid.apply(BuildEdit.resize_room(room_res.room_id, Rect2i(4, 3, 4, 3))).ok)
		. is_true()
	)
	assert_int(grid.room_version()).is_equal(room_v0 + 2)
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 3)
	(
		assert_int(
			(view._floor_batches[&"food_warm"][0] as MultiMeshInstance3D).multimesh.instance_count
		)
		. is_equal(12)
	)

	assert_bool(grid.apply(BuildEdit.remove_room(room_res.room_id)).ok).is_true()
	assert_int(grid.room_version()).is_equal(room_v0 + 3)
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 4)
	(
		assert_int(
			(view._floor_batches[&"food_warm"][0] as MultiMeshInstance3D).multimesh.instance_count
		)
		. is_equal(0)
	)

	# Painting and removing floor updates zone_version when zone changes.
	var zv_before := grid.zone_version()
	var f_add := BuildEdit.paint_floor(Vector2i(8, 5), BuildGrid.FLOOR_TILE, 3)
	assert_bool(grid.apply(f_add).ok).is_true()
	assert_int(grid.zone_version()).is_equal(zv_before + 1)
	assert_bool(grid.apply(BuildEdit.remove_floor(Vector2i(8, 5))).ok).is_true()
	assert_int(grid.zone_version()).is_equal(zv_before + 2)


func test_airside_anchor_refresh_multi_bucket_counts_and_night_glow() -> void:
	var grid := _ref_grid.clone()
	assert_bool(grid.apply(BuildEdit.place_room(Rect2i(7, 11, 3, 4), &"cafe")).ok).is_true()
	assert_bool(grid.apply(BuildEdit.place_room(Rect2i(7, 3, 3, 3), &"toilet")).ok).is_true()

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	# Total floor_tile count & transforms match full 16x16 grid even across 4 buckets.
	var total_floors := 0
	for y in grid.size.y:
		for x in grid.size.x:
			if grid.floor_at(Vector2i(x, y)) != BuildGrid.FLOOR_NONE:
				total_floors += 1
	assert_int(view.piece_counts()["floor_tile"]).is_equal(total_floors)
	assert_int(view.piece_transforms("floor_tile").size()).is_equal(total_floors)
	for bucket: StringName in [&"landside", &"airside", &"food_warm", &"restroom_cool"]:
		assert_bool(view._floor_batches.has(bucket)).is_true()
		(
			assert_int(
				(view._floor_batches[bucket][0] as MultiMeshInstance3D).multimesh.instance_count
			)
			. is_greater(0)
		)

	# Airside floor seats (at (11,3) etc.) stay in &"airside", not &"landside" patches.
	var air_display := FloorCoding.airside_display_bytes(grid)
	assert_that(FloorCoding.bucket_for(grid, Vector2i(11, 3), air_display)).is_equal(&"airside")

	# Night glow updates every bucket material cleanly.
	view.set_night_glow(1.0)
	var night_base := BuildView.DAY_FLOOR_TINT.lerp(BuildView.NIGHT_FLOOR_TINT, 0.70)
	for bucket: StringName in [&"landside", &"airside", &"food_warm", &"restroom_cool"]:
		var mat := view._floor_mats[bucket] as ShaderMaterial
		assert_object(mat).is_not_null()
		var tint := mat.get_shader_parameter("albedo_tint") as Color
		assert_bool(tint.is_equal_approx(FloorCoding.bucket_tint(bucket) * night_base)).is_true()
		assert_float(float(mat.get_shader_parameter("light_gain"))).is_greater(1.25)

	# Removing a scanner merges airside into landside when only 1 scanner remains? No, both
	# scanners would need removal or opening a divider wall. Opening divider wall merges zones!
	var r0 := view.floor_rebuilds
	var open_edit := BuildEdit.remove_wall(
		Vector2i(8, ReferenceTerminal.DIVIDER_Y), BuildGrid.Side.NORTH
	)
	assert_bool(grid.apply(open_edit).ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 1)
	(
		assert_int(
			(view._floor_batches[&"airside"][0] as MultiMeshInstance3D).multimesh.instance_count
		)
		. is_equal(0)
	)


func test_doorway_mats_spawn_outline_free_below_shadows_and_survive_cutaway() -> void:
	var grid := _make_empty_box_grid(Vector3(-4.0, 0.3, -4.0))
	for x in range(2, 8):
		if x != 4:
			(
				assert_bool(
					grid.apply(BuildEdit.place_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH)).ok
				)
				. is_true()
			)
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(4, 7), BuildGrid.Side.SOUTH)).ok)
		. is_true()
	)
	var ent_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(4, 7), 2)).object_id
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(4, 2), BuildGrid.Side.NORTH)).ok)
		. is_true()
	)
	var exit_id := grid.apply(BuildEdit.place_object(&"exit_door", Vector2i(4, 2), 0)).object_id
	var air_exit_res: BuildResult
	for edit in DoorPlacement.edits_for(
		grid, BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(5, 4), 2)
	):
		air_exit_res = grid.apply(edit)
		assert_bool(air_exit_res.ok).is_true()

	var view := auto_free(BuildView.new()) as BuildView
	view.cutaway_enabled = true
	add_child(view)
	view.refresh(grid)

	var mats_root := view.get_node_or_null("DoorMats") as Node3D
	assert_object(mats_root).is_not_null()
	for door_id: StringName in FloorCoding.MAT_DOOR_IDS:
		var mmi := mats_root.get_node_or_null("DoorMat_%s" % door_id) as MultiMeshInstance3D
		assert_object(mmi).override_failure_message("missing mat for %s" % door_id).is_not_null()
		assert_bool(mmi.visible).is_true()
		assert_int(mmi.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		assert_int(mmi.multimesh.instance_count).is_equal(1)

		var xforms: Array = view._drawn_mats[door_id]
		assert_int(xforms.size()).is_equal(1)
		var xf := xforms[0] as Transform3D
		assert_float(xf.origin.y).is_equal_approx(grid.origin.y + FloorCoding.MAT_Y, 0.0001)
		var mesh := mmi.multimesh.mesh as ArrayMesh
		assert_object(mesh).is_not_null()
		assert_int(mesh.get_surface_count()).is_equal(2)
		var top_y := xf.origin.y + mesh.get_aabb().end.y
		assert_float(top_y).is_less(grid.origin.y + ContactShadow.CONTACT_Y)
		assert_float(top_y).is_less(grid.origin.y + RoomView.TINT_Y)
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as ShaderMaterial
			assert_object(mat).is_not_null()
			assert_object(mat.next_pass).is_null()

	# Drop south doorway to DOOR_KERB via cutaway; entrance/exit mats stay visible.
	view.update_cutaway(Vector3(0.0, 1.0, 1.0).normalized())
	assert_bool(view.object_node(ent_id).visible).is_false()
	assert_bool(view.object_node(exit_id).visible).is_true()
	var ent_mat := mats_root.get_node("DoorMat_entrance_door") as MultiMeshInstance3D
	assert_bool(ent_mat.is_visible_in_tree()).is_true()
	assert_bool(ent_mat.visible).is_true()

	# Night glow scales doorway mat materials cleanly.
	view.set_night_glow(1.0)
	var bundle: Dictionary = view._door_mat_bundles[&"entrance_door"]
	var base_mat := bundle["base_mat"] as ShaderMaterial
	var tint := base_mat.get_shader_parameter("albedo_tint") as Color
	assert_float(tint.r).is_greater(FloorCoding.door_mat_base_color(&"entrance_door").r)
	assert_float(float(base_mat.get_shader_parameter("light_gain"))).is_greater(1.25)


func _build_arch_divider_grid(with_pickup_table: bool, with_open_gap: bool) -> BuildGrid:
	var grid := BuildGrid.new(Vector2i(12, 12))
	var edits: Array[BuildEdit] = []
	for y in range(1, 11):
		for x in range(1, 11):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).is_true()
	EnclosureKit.close_floor(grid)
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(5, 10), BuildGrid.Side.SOUTH)).ok)
		. is_true()
	)
	(
		assert_bool(grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(5, 10), 2)).ok)
		. is_true()
	)
	for x in [1, 2, 3, 7, 8, 10]:
		(
			assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH)).ok)
			. is_true()
		)
	if not with_open_gap:
		(
			assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(9, 4), BuildGrid.Side.SOUTH)).ok)
			. is_true()
		)
	for wall: Array in [
		[Vector2i(4, 5), BuildGrid.Side.WEST],
		[Vector2i(4, 6), BuildGrid.Side.WEST],
		[Vector2i(4, 7), BuildGrid.Side.WEST],
		[Vector2i(4, 7), BuildGrid.Side.SOUTH],
		[Vector2i(4, 5), BuildGrid.Side.EAST],
		[Vector2i(4, 7), BuildGrid.Side.EAST],
	]:
		assert_bool(grid.apply(BuildEdit.place_wall(wall[0], wall[1])).ok).is_true()
	(
		assert_bool(
			(
				grid
				. apply(
					BuildEdit.place_wall(
						Vector2i(4, 6), BuildGrid.Side.EAST, BuildGrid.WallKind.DOOR
					)
				)
				. ok
			)
		)
		. is_true()
	)
	var parts := [
		[SecurityLanes.ARCH, Vector2i(5, 5)],
		[SecurityLanes.TRAY_TABLE, Vector2i(6, 6)],
		[SecurityLanes.XRAY_BELT, Vector2i(6, 5)],
	]
	if with_pickup_table:
		parts.append([SecurityLanes.PICKUP_TABLE, Vector2i(6, 4)])
	for part: Array in parts:
		assert_bool(grid.apply(BuildEdit.place_object(part[0], part[1], 0)).ok).is_true()
	return grid


func _bucket_instance_count(view: BuildView, bucket: StringName) -> int:
	if not view._floor_batches.has(bucket):
		return 0
	return (view._floor_batches[bucket][0] as MultiMeshInstance3D).multimesh.instance_count


func test_security_arch_lane_updates_airside_without_backward_bleed() -> void:
	var grid := _build_arch_divider_grid(false, false)
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	assert_int(_bucket_instance_count(view, &"airside")).is_equal(0)

	var r0 := view.floor_rebuilds
	var pickup_res := grid.apply(
		BuildEdit.place_object(SecurityLanes.PICKUP_TABLE, Vector2i(6, 4), 0)
	)
	assert_bool(pickup_res.ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 1)
	assert_int(_bucket_instance_count(view, &"airside")).is_greater(0)

	var air_display := FloorCoding.airside_display_bytes(grid)
	assert_that(FloorCoding.bucket_for(grid, Vector2i(5, 3), air_display)).is_equal(&"airside")
	assert_that(FloorCoding.bucket_for(grid, Vector2i(6, 4), air_display)).is_equal(&"airside")
	assert_that(FloorCoding.bucket_for(grid, Vector2i(6, 5), air_display)).is_equal(&"landside")
	assert_that(FloorCoding.bucket_for(grid, Vector2i(6, 6), air_display)).is_equal(&"landside")
	assert_that(FloorCoding.bucket_for(grid, Vector2i(5, 5), air_display)).is_equal(&"landside")
	assert_that(FloorCoding.bucket_for(grid, Vector2i(5, 6), air_display)).is_equal(&"landside")


func test_airside_exit_door_and_blocked_anchor_passage_refresh_airside_floors() -> void:
	var grid := _build_arch_divider_grid(true, true)

	# With (9, 4) SOUTH open, north and south are one component, so airside is 0.
	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	assert_int(_bucket_instance_count(view, &"airside")).is_equal(0)

	# Placing airside_exit_door directly into the open gap refreshes airside floors.
	var r0 := view.floor_rebuilds
	var door_res := grid.apply(
		BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(9, 4), 2)
	)
	assert_bool(door_res.ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 1)
	assert_int(_bucket_instance_count(view, &"airside")).is_greater(0)

	# Removing airside_exit_door reopens the gap and drops airside floors back to 0.
	assert_bool(grid.apply(BuildEdit.remove_object(door_res.object_id)).ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r0 + 2)
	assert_int(_bucket_instance_count(view, &"airside")).is_equal(0)

	# Re-sealing the gap restores airside; blocking the lane exit cell clears it again.
	assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(9, 4), BuildGrid.Side.SOUTH)).ok).is_true()
	view.refresh(grid)
	assert_int(_bucket_instance_count(view, &"airside")).is_greater(0)

	var r_block := view.floor_rebuilds
	var lanes := grid.recognised_lanes()
	var arch_id := grid.object_at(Vector2i(5, 5))
	assert_bool(lanes.is_complete(arch_id)).is_true()
	var exit_cell: Vector2i = lanes.lane(arch_id)["exit"]
	assert_bool(grid.apply(BuildEdit.place_object(&"plant_pot_1a", exit_cell, 0)).ok).is_true()
	view.refresh(grid)
	assert_int(view.floor_rebuilds).is_equal(r_block + 1)
	assert_int(_bucket_instance_count(view, &"airside")).is_equal(0)


func test_room_move_tool_and_direct_room_edits_refresh_build_view() -> void:
	var mode := auto_free(BuildMode.new()) as BuildMode
	mode.grid_size = Vector2i(14, 12)
	add_child(mode)
	mode.set_process(false)
	mode.room_mover.set_process(false)

	var floor_edits: Array[BuildEdit] = []
	for y in range(2, 10):
		for x in range(2, 12):
			floor_edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for res in mode.grid.apply_batch(floor_edits):
		assert_bool(res.ok).is_true()
	await get_tree().process_frame

	var view := mode.get_node("BuildView") as BuildView
	assert_object(view).is_not_null()

	# Direct room placement produces empty dirty_cells and refreshes via edit_applied.
	var r0 := view.floor_rebuilds
	var room_res := mode.grid.apply(BuildEdit.place_room(Rect2i(2, 2, 4, 4), &"cafe"))
	assert_bool(room_res.ok).is_true()
	assert_bool(room_res.dirty_cells.is_empty()).is_true()
	await get_tree().process_frame
	assert_int(view.floor_rebuilds).is_equal(r0 + 1)
	assert_int(_bucket_instance_count(view, &"food_warm")).is_equal(16)

	# Moving an empty room via RoomMoveTool refreshes BuildView synchronously on set_down().
	mode.set_tool(BuildMode.Tool.CAFE_ROOM)
	mode.begin_area(mode.grid.cell_to_world(Vector2i(4, 4)))
	assert_bool(mode.room_mover.active).is_true()
	var r_move := view.floor_rebuilds
	mode.room_mover.hover_at(Vector2i(9, 7))
	var move_res := mode.room_mover.set_down(Vector2i(9, 7))
	assert_object(move_res).is_not_null()
	assert_bool(move_res.ok).is_true()
	assert_int(view.floor_rebuilds).is_equal(r_move + 1)

	var moved_rect: Rect2i = mode.grid.get_room(room_res.room_id)["rect"]
	assert_that(moved_rect.has_point(Vector2i(2, 2))).is_false()
	var mmi := view._floor_batches[&"food_warm"][0] as MultiMeshInstance3D
	assert_int(mmi.multimesh.instance_count).is_equal(16)
	var old_origin := mode.grid.cell_to_world(Vector2i(2, 2))
	for i in mmi.multimesh.instance_count:
		var pos := mmi.multimesh.get_instance_transform(i).origin
		(
			assert_bool(Vector2(pos.x, pos.z).is_equal_approx(Vector2(old_origin.x, old_origin.z)))
			. is_false()
		)


func test_removing_mat_door_clears_instance_and_airside_mat_clears_threshold() -> void:
	var grid := _make_empty_box_grid()
	for x in range(2, 8):
		if x != 4:
			(
				assert_bool(
					grid.apply(BuildEdit.place_wall(Vector2i(x, 4), BuildGrid.Side.SOUTH)).ok
				)
				. is_true()
			)
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(4, 7), BuildGrid.Side.SOUTH)).ok)
		. is_true()
	)
	var ent_id := grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(4, 7), 2)).object_id
	(
		assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(4, 2), BuildGrid.Side.NORTH)).ok)
		. is_true()
	)
	var exit_id := grid.apply(BuildEdit.place_object(&"exit_door", Vector2i(4, 2), 0)).object_id
	var air_id := 0
	for edit in DoorPlacement.edits_for(
		grid, BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(5, 4), 2)
	):
		var r := grid.apply(edit)
		assert_bool(r.ok).is_true()
		if r.object_id != 0:
			air_id = r.object_id

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)
	var mats_root := view.get_node("DoorMats") as Node3D

	# Airside exit doorway mat starts cleanly clear of built-in Airside_Mat (z <= -0.30).
	var air_mmi := (
		mats_root.get_node("DoorMat_%s" % BuildCatalog.AIRSIDE_EXIT_ID) as MultiMeshInstance3D
	)
	var air_aabb := air_mmi.multimesh.mesh.get_aabb()
	assert_float(air_aabb.position.z).is_greater_equal(-0.29)
	assert_float(air_aabb.end.z).is_less_equal(0.5)

	var door_pairs := [
		[ent_id, &"entrance_door"],
		[exit_id, &"exit_door"],
		[air_id, BuildCatalog.AIRSIDE_EXIT_ID],
	]
	for pair: Array in door_pairs:
		var obj_id: int = pair[0]
		var door_id: StringName = pair[1]
		assert_bool(grid.apply(BuildEdit.remove_object(obj_id)).ok).is_true()
		view.refresh(grid)
		var mmi := mats_root.get_node("DoorMat_%s" % door_id) as MultiMeshInstance3D
		assert_int(mmi.multimesh.instance_count).is_equal(0)
		assert_bool(mmi.visible).is_false()
		assert_bool((view._drawn_mats[door_id] as Array).is_empty()).is_true()
