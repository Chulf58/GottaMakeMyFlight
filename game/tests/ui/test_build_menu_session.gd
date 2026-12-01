class_name TestBuildMenuSession
extends GdUnitTestSuite
## Build mode is always paused: a tray open or a tool/mover/template/kit active
## sets build_session.active and pauses the sim via ClockHolds; closing build
## mode releases it and restores the player's clock; any unpause or speed change
## exits build mode cleanly and resumes at the chosen speed; and closing build
## mode preserves the undo history across sim ticks.

const STRUCTURE := 0

var _port: SubViewport
var _clock: SimClock
var _mode: BuildMode
var _menu: BuildMenu


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_clock = SimClock.new()
	_port.add_child(_clock)
	_mode = BuildMode.new()
	_mode.initial_tool = BuildMode.Tool.NONE
	_mode.grid_size = Vector2i(20, 20)
	_port.add_child(_mode)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_menu.clock = _clock
	_port.add_child(_menu)


func after_test() -> void:
	_port.free()


func _key(code: Key, ctrl := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = ctrl
	event.pressed = true
	return event


## What the HUD's keys do: 0 pauses, 1 to 3 run at that speed.
func _press_speed(value: int) -> void:
	_clock.set_paused(value == 0)
	if value > 0:
		_clock.set_speed(value)


func _sync() -> void:
	_menu.build_session.sync()


func _paint(cell: Vector2i) -> BuildResult:
	_mode.set_tool(BuildMode.Tool.FLOOR)
	return _mode.apply_at(_mode.grid.cell_to_world(cell))


func _steps() -> int:
	return _mode.undo_history().size()


func test_opening_a_tray_by_click_pauses_the_sim() -> void:
	_press_speed(2)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(2)
	assert_int(_clock.holds.count()).is_equal(1)


func test_picking_a_tool_card_pauses_the_sim() -> void:
	_press_speed(1)
	_menu.press_card(BuildMode.Tool.FLOOR)
	_sync()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.FLOOR)
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(1)
	assert_int(_clock.holds.count()).is_equal(1)


func test_a_closed_menu_leaves_the_sim_running() -> void:
	_press_speed(2)
	_sync()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()


func test_esc_ends_build_mode_and_restores_the_speed() -> void:
	_press_speed(3)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_port.push_input(_key(KEY_ESCAPE))
	assert_bool(_menu.is_tray_open()).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(3)
	assert_int(_clock.holds.count()).is_equal(0)


func test_clicking_the_open_category_again_ends_build_mode_and_resumes_clock() -> void:
	_press_speed(2)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_menu.press_category(STRUCTURE)
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)
	assert_int(_clock.holds.count()).is_equal(0)


func test_a_game_paused_before_stays_paused_while_open_and_after_closing() -> void:
	_press_speed(2)
	_press_speed(0)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_menu.press_category(STRUCTURE)
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.speed).is_equal(2)


func test_switching_category_or_tool_stays_in_one_build_mode_and_keeps_clock_paused() -> void:
	_press_speed(2)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_menu.press_category(1)
	_menu.press_card(BuildMode.Tool.WALL)
	_sync()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)
	assert_bool(_menu.build_session.active).is_true()
	_port.push_input(_key(KEY_ESCAPE))
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)
	assert_int(_clock.holds.count()).is_equal(0)


func test_closing_build_mode_keeps_the_undo_history_across_ticks() -> void:
	_menu.press_category(STRUCTURE)
	assert_bool(_paint(Vector2i(1, 1)).ok).is_true()
	assert_bool(_paint(Vector2i(2, 1)).ok).is_true()
	assert_int(_steps()).is_equal(2)
	_port.push_input(_key(KEY_ESCAPE))
	assert_int(_steps()).is_equal(2)
	for i in 5:
		_clock.advance(SimClock.STEP)
	assert_int(_steps()).is_equal(2)


func test_undo_works_inside_build_mode() -> void:
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_paint(Vector2i(1, 1)).ok).is_true()
	_port.push_input(_key(KEY_Z, true))
	assert_int(_steps()).is_equal(0)
	assert_int(_mode.grid.floor_at(Vector2i(1, 1))).is_equal(BuildGrid.FLOOR_NONE)


func test_ctrl_z_after_esc_and_ticks_undoes_the_last_build() -> void:
	_menu.press_category(STRUCTURE)
	assert_bool(_paint(Vector2i(1, 1)).ok).is_true()
	_port.push_input(_key(KEY_ESCAPE))
	for i in 5:
		_clock.advance(SimClock.STEP)
	_port.push_input(_key(KEY_Z, true))
	assert_int(_mode.grid.floor_at(Vector2i(1, 1))).is_equal(BuildGrid.FLOOR_NONE)
	assert_str(_mode.status_text()).contains(UndoStack.UNDONE)


func test_changing_clock_speed_or_pause_while_building_exits_build_mode() -> void:
	_press_speed(1)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.holds.count()).is_equal(0)

	_menu.press_card(BuildMode.Tool.FLOOR)
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_press_speed(3)
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(3)

	_menu.press_category(_menu.remove_category())
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.REMOVE)
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_menu.build_session.active).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_clock.paused).is_false()


func test_the_staff_panel_is_not_build_mode_and_resumes_clock() -> void:
	_press_speed(2)
	_menu.press_category(STRUCTURE)
	_sync()
	assert_bool(_clock.paused).is_true()
	_menu.press_staff()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)
	_sync()
	assert_bool(_clock.paused).is_false()


func test_remove_is_build_mode_and_pauses_clock() -> void:
	_press_speed(1)
	_menu.press_category(_menu.remove_category())
	_sync()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)


func test_a_menu_with_no_clock_still_keeps_undo_on_close() -> void:
	var bare := BuildMenu.new()
	bare.build_mode = _mode
	_port.add_child(bare)
	bare.press_category(STRUCTURE)
	assert_bool(_paint(Vector2i(1, 1)).ok).is_true()
	bare.press_category(STRUCTURE)
	assert_int(_steps()).is_equal(1)


func _paint_floor_rect(area: Rect2i) -> void:
	var edits: Array[BuildEdit] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	_mode.grid.apply_batch(edits)


func test_object_mover_with_tray_closed_pauses_clock_and_resumes_on_finish_or_cancel() -> void:
	_paint_floor_rect(Rect2i(1, 1, 8, 8))
	var placed := _mode.apply_edit(BuildEdit.place_object(&"statue_indoor", Vector2i(2, 2), 0))
	assert_bool(placed.ok).is_true()
	_press_speed(2)
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_clock.paused).is_false()

	assert_bool(_mode.object_mover.pick_up(placed.object_id)).is_true()
	assert_bool(_mode.object_mover.active).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)

	var moved := _mode.object_mover.set_down(_mode.grid.cell_to_world(Vector2i(4, 4)))
	assert_bool(moved != null and moved.ok).is_true()
	assert_bool(_mode.object_mover.active).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.speed).is_equal(2)

	# Cancelling an object move also releases BuildSession and resumes SimClock.
	assert_bool(_mode.object_mover.pick_up(placed.object_id)).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_mode.object_mover.cancel()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()


func test_arming_starter_kit_template_or_mover_pauses_and_unpause_exits_build_mode() -> void:
	_paint_floor_rect(Rect2i(1, 1, 10, 10))
	_press_speed(3)
	assert_int(_menu.open_category()).is_equal(BuildMenu.NO_CATEGORY)

	assert_bool(_mode.starter_kit.try_arm(&"kiosk")).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_mode.starter_kit.rotate_turns()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_mode.starter_kit.is_active()).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()

	var room_edit := _mode.grid.apply(BuildEdit.place_room(Rect2i(2, 2, 3, 3), &"toilet"))
	assert_bool(room_edit.ok).is_true()
	var tpl := RoomTemplate.capture(_mode.grid, room_edit.room_id)
	assert_object(tpl).is_not_null()
	_mode.templates.library.add(tpl)

	assert_bool(_mode.templates.try_arm(0)).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_mode.templates.rotate_turns()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_mode.templates.is_active()).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()

	_mode.templates.arm_capture()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_mode.templates.is_active()).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()

	var placed := _mode.apply_edit(BuildEdit.place_object(&"statue_indoor", Vector2i(7, 7), 0))
	assert_bool(placed.ok).is_true()
	assert_bool(_mode.object_mover.pick_up(placed.object_id)).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_mode.object_mover.active).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()

	(
		assert_bool(_mode.room_mover.pick_up(_mode.grid.cell_to_world(Vector2i(2, 2)), &"toilet"))
		. is_true()
	)
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()
	_clock.set_paused(false)
	assert_bool(_mode.room_mover.active).is_false()
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()


func test_unpause_exits_room_context_and_reentering_build_mode_repauses_clock() -> void:
	var selection := BuiltSelection.new()
	_menu.watch_selection(selection)
	_press_speed(2)
	_menu.enter_room_context(&"toilet", 0)
	_menu.press_card(BuildMode.Tool.TOILET_STALL)
	assert_bool(_menu.is_room_context()).is_true()
	assert_bool(_menu.build_session.active).is_true()
	assert_bool(_clock.paused).is_true()

	_clock.set_paused(false)
	assert_bool(_menu.is_room_context()).is_false()
	assert_bool(_menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_menu.build_session.active).is_false()
	assert_bool(_clock.paused).is_false()
	assert_int(_clock.holds.count()).is_equal(0)

	# Re-entering build mode via category, tool, Remove, or starter kit re-pauses.
	_menu.press_category(1)
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)
	_clock.set_paused(false)
	assert_bool(_clock.paused).is_false()

	_menu.press_category(_menu.remove_category())
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)
	_clock.set_paused(false)
	assert_bool(_clock.paused).is_false()

	assert_bool(_mode.starter_kit.try_arm(&"kiosk")).is_true()
	assert_bool(_clock.paused).is_true()
	assert_int(_clock.holds.count()).is_equal(1)
