class_name TestInteriorDressing
extends GdUnitTestSuite
## Verifies InteriorDressing mounting in BuildView._sync_objects(), ghost
## isolation in BuildView.make_object_node(), indoor Sun-shadow toggling,
## orphan-free removal, and RoofView textured rooftop AC/vent cutaway hiding.

const DRESSED_DEFS := [
	&"cafe_counter",
	&"bar_counter",
	&"cafe_table",
	&"restaurant_table",
	&"kiosk_display",
	&"duty_free_shelf",
	&"pharmacy_shelf",
	&"toilet_sink",
	&"toilet_stall",
	&"lounge_sofa",
	&"lounge_armchair",
	&"work_desk",
	&"info_desk",
	&"checkin_desk",
]


func _enclosed_grid(size: Vector2i, room_rect: Rect2i) -> BuildGrid:
	var grid := BuildGrid.new(size)
	var edits: Array[BuildEdit] = []
	for y in range(room_rect.position.y, room_rect.end.y):
		for x in range(room_rect.position.x, room_rect.end.x):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).is_true()
	EnclosureKit.close_floor(grid)
	return grid


func test_placed_furniture_mounts_dressing_and_ghosts_stay_clean() -> void:
	var grid := _enclosed_grid(Vector2i(34, 16), Rect2i(2, 2, 30, 12))
	var placed := {}
	var x := 3
	var row_y := 4
	for def_id: StringName in DRESSED_DEFS:
		var def := BuildCatalog.get_def(def_id)
		if x + def.size.x > 29:
			x = 3
			row_y += 4
		var res := grid.apply(BuildEdit.place_object(def_id, Vector2i(x, row_y), 0))
		assert_bool(res.ok).override_failure_message(str(def_id)).is_true()
		placed[def_id] = res.object_id
		x += def.size.x + 1

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	for def_id: StringName in DRESSED_DEFS:
		var node := view.object_node(placed[def_id])
		assert_object(node).override_failure_message(str(def_id)).is_not_null()
		var dressing := node.get_node_or_null("Dressing")
		assert_object(dressing).override_failure_message(str(def_id)).is_not_null()
		assert_int(dressing.get_child_count()).is_greater(0)
		var meshes := dressing.find_children("*", "MeshInstance3D", true, false)
		assert_int(meshes.size()).is_greater(0)
		for mi in meshes:
			assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)

		# Direct make_object_node (ghosts / ContactShadow) never attaches Dressing.
		var ghost := (
			auto_free(BuildView.make_object_node(BuildCatalog.get_def(def_id), null)) as Node3D
		)
		assert_object(ghost.get_node_or_null("Dressing")).is_null()


func test_enclosure_toggles_dressing_shadows_and_removal_frees_nodes() -> void:
	var grid := _enclosed_grid(Vector2i(10, 10), Rect2i(2, 2, 6, 6))
	var sink_id := grid.apply(BuildEdit.place_object(&"toilet_sink", Vector2i(3, 3), 0)).object_id
	var stall_id := grid.apply(BuildEdit.place_object(&"toilet_stall", Vector2i(5, 3), 0)).object_id
	var sofa_id := grid.apply(BuildEdit.place_object(&"lounge_sofa", Vector2i(3, 5), 0)).object_id

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	var dressing := view.object_node(sink_id).get_node("Dressing")
	for mi in dressing.find_children("*", "MeshInstance3D", true, false):
		assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)

	# Opening a wall flips dressing Sun shadows back ON; closing flips them OFF.
	assert_bool(grid.apply(BuildEdit.remove_wall(Vector2i(7, 4), BuildGrid.Side.EAST)).ok).is_true()
	view.refresh(grid)
	for mi in dressing.find_children("*", "MeshInstance3D", true, false):
		assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
	assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(7, 4), BuildGrid.Side.EAST)).ok).is_true()
	view.refresh(grid)
	for mi in dressing.find_children("*", "MeshInstance3D", true, false):
		assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)

	# Removing dressed objects removes their nodes cleanly with zero orphans.
	for id: int in [sink_id, stall_id, sofa_id]:
		assert_bool(grid.apply(BuildEdit.remove_object(id)).ok).is_true()
	view.refresh(grid)
	for id: int in [sink_id, stall_id, sofa_id]:
		assert_object(view.object_node(id)).is_null()


func test_roof_view_spawns_textured_props_on_terminal_and_hides_in_cutaway() -> void:
	# Find an interior cell guaranteed to emit a rooftop detail inside a 6x6 terminal.
	var hit_cell := Vector2i.ZERO
	for y in range(20, 40):
		for x in range(20, 40):
			var c := Vector2i(x, y)
			if RoofView.detail_kind(c) != RoofView.Detail.NONE:
				hit_cell = c
				break
		if hit_cell != Vector2i.ZERO:
			break
	assert_bool(hit_cell != Vector2i.ZERO).is_true()

	var room := Rect2i(hit_cell - Vector2i(2, 2), Vector2i(6, 6))
	var grid := _enclosed_grid(Vector2i(room.end.x + 3, room.end.y + 3), room)
	var roof := auto_free(RoofView.new()) as RoofView
	add_child(roof)
	roof.bind(grid)

	var details := roof.get_node("RoofDetails")
	assert_int(details.get_child_count()).is_greater(0)
	assert_bool(details.visible).is_true()
	for mi in details.find_children("*", "MeshInstance3D", true, false):
		assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)

	roof.draw_level(0.05)
	assert_bool(details.visible).is_false()
	roof.draw_level(1.0)
	assert_bool(details.visible).is_false()
	roof.draw_level(0.0)
	assert_bool(details.visible).is_true()


func test_checkin_and_info_desk_floor_props_clear_customer_front_zone() -> void:
	var grid := _enclosed_grid(Vector2i(14, 12), Rect2i(2, 2, 10, 8))
	var info_id := grid.apply(BuildEdit.place_object(&"info_desk", Vector2i(3, 4), 0)).object_id
	var checkin_id := (
		grid.apply(BuildEdit.place_object(&"checkin_desk", Vector2i(7, 4), 0)).object_id
	)
	assert_int(info_id).is_greater(0)
	assert_int(checkin_id).is_greater(0)

	var view := auto_free(BuildView.new()) as BuildView
	add_child(view)
	view.refresh(grid)

	for id: int in [info_id, checkin_id]:
		var node := view.object_node(id)
		var dressing := node.get_node_or_null("Dressing")
		assert_object(dressing).is_not_null()
		for prop in dressing.get_children():
			var p3 := prop as Node3D
			if p3 != null and p3.position.y < 0.5:
				assert_float(p3.position.z).is_less_equal(0.45)
