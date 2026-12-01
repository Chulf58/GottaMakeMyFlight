class_name TestPassengerHudKeys
extends GdUnitTestSuite
## PassengerHud's speed keys (Space, Shift+1/2/3) with plain 1-9/0 unbound from
## BuildMode, the collapsed Debug panel and the follow text's place.

## The HUD and mode live in a 1280x720 SubViewport so layout and pushed
## input see a real screen size, not the headless window.
var _port: SubViewport
var _world: PassengerTestWorld
var _hud: PassengerHud
var _mode: BuildMode


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(8, 6))
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 20))
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_mode = BuildMode.new()
	_mode.grid_size = Vector2i(10, 10)
	_port.add_child(_mode)
	_hud = PassengerHud.new()
	_hud.clock = _world.clock
	_hud.flights = _world.flights
	_hud.sim = _world.sim
	_hud.build_mode = _mode
	_port.add_child(_hud)


func after_test() -> void:
	_port.free()
	_world.free_all()


func _key(code: Key, shift := false, echo := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.shift_pressed = shift
	event.echo = echo
	event.pressed = true
	return event


func _push(event: InputEvent) -> void:
	_port.push_input(event)


func test_space_toggles_the_pause_and_keeps_the_speed() -> void:
	_hud.press_speed(2)
	_push(_key(KEY_SPACE))
	assert_bool(_world.clock.paused).is_true()
	assert_int(_world.clock.speed).is_equal(2)
	_push(_key(KEY_SPACE))
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(2)


func test_a_held_space_does_not_toggle_again() -> void:
	_push(_key(KEY_SPACE))
	_push(_key(KEY_SPACE, false, true))
	assert_bool(_world.clock.paused).is_true()


func test_shift_numbers_set_the_speed_and_leave_the_build_tool() -> void:
	_mode.set_tool(BuildMode.Tool.WALL)
	_world.clock.set_paused(true)
	_push(_key(KEY_3, true))
	assert_int(_world.clock.speed).is_equal(3)
	assert_bool(_world.clock.paused).is_false()
	_push(_key(KEY_1, true))
	assert_int(_world.clock.speed).is_equal(1)
	assert_int(_mode.tool).is_equal(BuildMode.Tool.WALL)


func test_plain_numbers_leave_speed_and_build_tool_unchanged() -> void:
	_mode.set_tool(BuildMode.Tool.WALL)
	_world.clock.set_speed(2)
	_push(_key(KEY_1))
	assert_int(_mode.tool).is_equal(BuildMode.Tool.WALL)
	assert_int(_world.clock.speed).is_equal(2)


func test_the_debug_panel_starts_closed_and_its_toggle_opens_it() -> void:
	assert_bool(_hud.is_debug_open()).is_false()
	var toggle := _hud.find_child("DebugToggle", true, false) as Button
	toggle.button_pressed = true
	assert_bool(_hud.is_debug_open()).is_true()
	var panel := _hud.find_child("DebugPanel", true, false) as Control
	var texts := PackedStringArray()
	for label in panel.find_children("*", "Button", true, false):
		texts.append((label as Button).text)
	assert_array(Array(texts)).contains(["Spawn 300 passengers", "Starter terminal"])


func test_the_follow_text_stays_bottom_left_and_left_of_the_build_column() -> void:
	var label := _hud.find_child("FollowText", true, false) as Label
	var card := _hud.find_child("FollowCard", true, false) as PanelContainer
	assert_object(card).is_not_null()
	assert_object(label.get_parent()).is_same(card)
	assert_str(String(card.theme_type_variation)).is_equal("HudTopCard")
	assert_str(String(label.theme_type_variation)).is_equal("HudSmall")
	var width := float(_port.size.x)
	assert_float(card.anchor_top).is_equal(1.0)
	assert_float(card.offset_left).is_equal(16.0)
	assert_float(card.offset_bottom).is_equal(-float(HudLayout.MARGIN))
	assert_int(card.grow_vertical).is_equal(Control.GROW_DIRECTION_BEGIN)
	assert_float(card.offset_right).is_less_equal((width - BuildMenu.COLUMN_W) / 2.0)
	assert_float(-card.offset_bottom).is_equal(BottomDocks.left_floor_bottom(width, 0.0))


func test_the_clock_shows_the_in_game_day_and_time() -> void:
	assert_str(_hud.time_text()).is_equal("Day 1  06:00")
	_world.clock.tick = 125 * SimClock.TICK_RATE
	assert_str(_hud.time_text()).is_equal("Day 1  08:05")
	_world.clock.tick = GameCalendar.day_start(1, 0) + 20 * GameCalendar.TICKS_PER_MINUTE
	assert_str(_hud.time_text()).is_equal("Day 2  00:20")


func test_the_pause_button_pauses_and_resumes_at_the_same_speed() -> void:
	_hud.press_speed(3)
	var pause := (
		_hud.find_child("FlightPanel", true, false).find_children("*", "Button", true, false)[0]
		as Button
	)
	assert_str(pause.name).is_equal("SpeedPause")
	assert_str(pause.tooltip_text).is_equal("Pause (Space)")
	pause.pressed.emit()
	assert_bool(_world.clock.paused).is_true()
	_hud.refresh()
	assert_bool(pause.button_pressed).is_true()
	pause.pressed.emit()
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(3)


func _attach_build_menu() -> BuildMenu:
	var menu := BuildMenu.new()
	menu.build_mode = _mode
	menu.clock = _world.clock
	_port.add_child(menu)
	menu.watch_selection(_hud._built)
	return menu


func _speed_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for child in _hud.find_child("FlightPanel", true, false).find_children(
		"*", "Button", true, false
	):
		out.append(child as Button)
	return out


func test_long_debug_text_wraps_inside_the_debug_width() -> void:
	_hud.set_debug_open(true)
	_hud.press_debug_spawn()
	_hud.press_starter_terminal()
	_hud.refresh()
	await get_tree().process_frame
	var panel := _hud.find_child("DebugPanel", true, false) as Control
	assert_str(_hud.seed_text()).is_not_empty()
	assert_float(panel.get_global_rect().size.x).is_equal(PassengerHud.DEBUG_W)


func test_space_exits_build_mode_across_trays_tools_context_and_movers() -> void:
	var menu := _attach_build_menu()
	_hud.press_speed(2)
	assert_bool(_world.clock.paused).is_false()

	# 1. Open build tray -> Space closes tray and unpauses at prior speed.
	menu.press_category(0)
	assert_bool(menu.build_session.active).is_true()
	assert_bool(menu.is_tray_open()).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(menu.build_session.active).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(2)

	# 2. Paused BEFORE entering build mode -> Space still exits build mode and unpauses.
	_hud.press_speed(0)
	assert_bool(_world.clock.paused).is_true()
	menu.press_category(0)
	assert_bool(menu.build_session.active).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(menu.build_session.active).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_bool(_world.clock.paused).is_false()

	# 3. Tool picked with tray closed (Remove) -> Space drops tool and unpauses.
	menu.press_category(menu.remove_category())
	assert_bool(menu.build_session.active).is_true()
	assert_bool(menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.REMOVE)
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(menu.build_session.active).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_world.clock.paused).is_false()

	# 4. Contextual room tray with selected room -> Space exits room context and unpauses.
	var room_id := _mode.grid.apply(BuildEdit.place_room(Rect2i(2, 2, 3, 3), &"toilet")).room_id
	_hud._built.kind = BuiltSelection.Kind.ROOM
	_hud._built.id = room_id
	_hud._built.changed.emit()
	menu.press_card(BuildMode.Tool.TOILET_STALL)
	assert_bool(menu.is_room_context()).is_true()
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(menu.is_room_context()).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_int(_hud._built.kind).is_equal(BuiltSelection.Kind.NONE)
	assert_bool(menu.build_session.active).is_false()
	assert_bool(_world.clock.paused).is_false()

	# 5. Armed starter kit, template, and object mover -> Space disarms/cancels and unpauses.
	assert_bool(_mode.starter_kit.try_arm(&"kiosk")).is_true()
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(_mode.starter_kit.is_active()).is_false()
	assert_bool(menu.build_session.active).is_false()
	assert_bool(_world.clock.paused).is_false()

	_mode.templates.arm_capture()
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(_mode.templates.is_active()).is_false()
	assert_bool(menu.build_session.active).is_false()
	assert_bool(_world.clock.paused).is_false()

	_mode.grid.apply(BuildEdit.paint_floor(Vector2i(6, 6), BuildGrid.FLOOR_TILE, 1))
	var placed := _mode.apply_edit(BuildEdit.place_object(&"statue_indoor", Vector2i(6, 6), 0))
	assert_bool(placed.ok).is_true()
	assert_bool(_mode.object_mover.pick_up(placed.object_id)).is_true()
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_SPACE))
	assert_bool(_mode.object_mover.active).is_false()
	assert_bool(menu.build_session.active).is_false()
	assert_bool(_world.clock.paused).is_false()


func test_shift_speed_keys_exit_build_mode_and_unpause_at_requested_speed() -> void:
	var menu := _attach_build_menu()
	_hud.press_speed(1)

	# Shift+1 even when already at 1x exits build mode and unpauses.
	menu.press_category(0)
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_1, true))
	assert_bool(menu.build_session.active).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(1)

	# Shift+2 with a picked tool exits build mode and runs at 2x.
	menu.press_card(BuildMode.Tool.FLOOR)
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_2, true))
	assert_bool(menu.build_session.active).is_false()
	assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(2)

	# Shift+3 while paused before build mode exits build mode and runs at 3x.
	_hud.press_speed(0)
	menu.press_category(0)
	assert_bool(_world.clock.paused).is_true()
	_push(_key(KEY_3, true))
	assert_bool(menu.build_session.active).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(3)


func test_top_right_speed_buttons_exit_build_mode_and_unpause_at_chosen_speed() -> void:
	var menu := _attach_build_menu()
	var buttons := _speed_buttons()
	assert_int(buttons.size()).is_equal(4)
	_hud.press_speed(2)

	# Play/Pause toggle button (index 0) exits build mode and resumes at prior speed (2x).
	menu.press_category(0)
	assert_bool(menu.build_session.active).is_true()
	assert_bool(_world.clock.paused).is_true()
	buttons[0].pressed.emit()
	assert_bool(menu.build_session.active).is_false()
	assert_bool(menu.is_tray_open()).is_false()
	assert_bool(_world.clock.paused).is_false()
	assert_int(_world.clock.speed).is_equal(2)

	# 1x / 2x / 3x buttons each exit build mode and run at their speed.
	for target_speed in [1, 2, 3]:
		menu.press_card(BuildMode.Tool.FLOOR)
		assert_bool(menu.build_session.active).is_true()
		assert_bool(_world.clock.paused).is_true()
		buttons[target_speed].pressed.emit()
		assert_bool(menu.build_session.active).is_false()
		assert_bool(menu.is_tray_open()).is_false()
		assert_int(_mode.tool).is_equal(BuildMode.Tool.NONE)
		assert_bool(_world.clock.paused).is_false()
		assert_int(_world.clock.speed).is_equal(target_speed)
