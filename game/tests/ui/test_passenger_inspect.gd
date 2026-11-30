class_name TestPassengerInspect
extends GdUnitTestSuite
## The passenger inspect card (HUD 4/7, decision passenger-inspect-thoughts-
## recorded-at-sim-outcomes-saved-pin-marks-where): live status apart from the
## thoughts, newest first; clicking a thought glides the camera to where the
## passenger was, stops following and pins the spot until another thought is
## clicked, the passenger is deselected or a game is loaded; the passenger's
## name follows them again. While the card shows, the departures board steps
## aside and keeps its on/off setting, which B still toggles (point 6, user
## ruling "Card replaces board").

var _world: PassengerTestWorld
var _views: PassengerViews
var _camera: TycoonCamera
var _hud: PassengerHud
var _inspect: PassengerInspect
var _id := 0
## The departures board's on/off file for this run, never the player's.
var _settings := ""


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(8, 6))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 20))
	_views = PassengerTestWorld.views()
	_views.clock = _world.clock
	_views.sim = _world.sim
	add_child(_views)
	_camera = TycoonCamera.new()
	var eye := Camera3D.new()
	eye.name = "Camera3D"
	_camera.add_child(eye)
	add_child(_camera)
	_hud = PassengerHud.new()
	_hud.clock = _world.clock
	_hud.flights = _world.flights
	_hud.sim = _world.sim
	_hud.views = _views
	_hud.camera = _camera
	_settings = SaveTestKit.run_path("passenger_inspect_board")
	_hud.departures_settings_path = _settings
	add_child(_hud)
	_inspect = _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	_id = _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_world.step()
	var p := _world.passenger(_id)
	_world.clock.tick = 600
	PassengerThoughts.record(p, PassengerThoughts.Kind.FOOD_GIVEN_UP, 100, Vector2i(2, 3), 5)
	PassengerThoughts.record(p, PassengerThoughts.Kind.MEAL, 400, Vector2i(5, 1), 6)


func after_test() -> void:
	_hud.free()
	_camera.free()
	_views.free()
	_world.free_all()
	DirAccess.remove_absolute(_settings)


func _select() -> void:
	_views.selected_id = _id
	_camera.follow(_views.follow_anchor)
	_hud.refresh()


func test_the_card_is_hidden_with_no_passenger_selected() -> void:
	assert_object(_inspect).is_not_null()
	_hud.refresh()
	assert_bool(_inspect.visible).is_false()
	assert_bool(_inspect.marker.is_shown()).is_false()


func test_the_card_shows_live_status_apart_from_the_thoughts_newest_first() -> void:
	var p := _world.passenger(_id)
	p.mood = 71
	p.hunger = 47
	p.toilet_need = 81
	p.boredom = 12
	_select()
	print(
		(
			"%s | mood=%.2f food=%.2f toilet=%.2f fun=%.2f | %s | %s"
			% [
				_inspect.name_text(),
				_inspect.need_bar(PassengerInspect.Need.MOOD).value,
				_inspect.need_bar(PassengerInspect.Need.FOOD).value,
				_inspect.need_bar(PassengerInspect.Need.TOILET).value,
				_inspect.need_bar(PassengerInspect.Need.FUN).value,
				_inspect.flight_text(),
				_inspect.row_texts()
			]
		)
	)
	assert_bool(_inspect.visible).is_true()
	assert_str(_inspect.name_text()).is_equal(PassengerNames.name_of(_id))
	assert_str(_inspect.trip_text()).is_equal(PassengerTrip.line(_world.passenger(_id)))
	assert_str(_inspect.bags_text()).contains("carry-on")
	assert_int(_inspect.needs_grid().columns).is_equal(2)
	assert_float(_inspect.need_bar(PassengerInspect.Need.MOOD).value).is_equal_approx(0.71, 0.01)
	assert_float(_inspect.need_bar(PassengerInspect.Need.FOOD).value).is_equal_approx(0.53, 0.01)
	assert_float(_inspect.need_bar(PassengerInspect.Need.TOILET).value).is_equal_approx(0.19, 0.01)
	assert_float(_inspect.need_bar(PassengerInspect.Need.FUN).value).is_equal_approx(0.88, 0.01)
	assert_str(_inspect.flight_text()).contains(PassengerTestWorld.FLIGHT)
	assert_array(Array(_inspect.row_texts())).is_equal(
		["That hit the spot · 10 min ago", "Gave up on getting food · 25 min ago"]
	)
	var label := _hud.find_child("FollowText", true, false) as Label
	assert_bool(label.visible).is_false()
	for node in _inspect.find_children("*", "Label", true, false):
		var text := (node as Label).text
		assert_str(text).not_contains("Hunger ")
		assert_str(text).not_contains("Boredom ")


func test_need_bars_map_satisfaction_colors_and_tooltips() -> void:
	var p := _world.passenger(_id)
	p.mood = 60
	p.hunger = 41
	p.toilet_need = 65
	p.boredom = 66
	_select()

	assert_str(_inspect.need_label(PassengerInspect.Need.MOOD).text).is_equal("Mood")
	assert_str(_inspect.need_label(PassengerInspect.Need.FOOD).text).is_equal("Food")
	assert_str(_inspect.need_label(PassengerInspect.Need.TOILET).text).is_equal("Toilet")
	assert_str(_inspect.need_label(PassengerInspect.Need.FUN).text).is_equal("Fun")

	# 0.60 -> green, 0.59 -> amber, 0.35 -> amber, 0.34 -> coral-red
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.MOOD)).is_equal(
		PassengerInspect.NEED_GOOD_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.FOOD)).is_equal(
		PassengerInspect.NEED_AMBER_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.TOILET)).is_equal(
		PassengerInspect.NEED_AMBER_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.FUN)).is_equal(
		PassengerInspect.NEED_URGENT_COLOR
	)

	assert_str(_inspect.need_bar(PassengerInspect.Need.MOOD).tooltip_text).is_equal("Mood: 60%")
	assert_str(_inspect.need_bar(PassengerInspect.Need.FOOD).tooltip_text).is_equal(
		"Food: getting hungry"
	)
	assert_str(_inspect.need_bar(PassengerInspect.Need.TOILET).tooltip_text).is_equal(
		"Toilet: getting full"
	)
	assert_str(_inspect.need_bar(PassengerInspect.Need.FUN).tooltip_text).is_equal("Fun: bored")

	p.mood = 20
	p.hunger = 15
	p.toilet_need = 85
	p.boredom = 10
	_hud.refresh()
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.MOOD)).is_equal(
		PassengerInspect.NEED_URGENT_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.FOOD)).is_equal(
		PassengerInspect.NEED_GOOD_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.TOILET)).is_equal(
		PassengerInspect.NEED_URGENT_COLOR
	)
	assert_that(_inspect.need_fill_color(PassengerInspect.Need.FUN)).is_equal(
		PassengerInspect.NEED_GOOD_COLOR
	)
	assert_str(_inspect.need_bar(PassengerInspect.Need.FOOD).tooltip_text).is_equal(
		"Food: satisfied"
	)
	assert_str(_inspect.need_bar(PassengerInspect.Need.TOILET).tooltip_text).is_equal(
		"Toilet: urgent"
	)
	assert_str(_inspect.need_bar(PassengerInspect.Need.FUN).tooltip_text).is_equal(
		"Fun: entertained"
	)


func test_food_bar_hides_when_hunger_disabled_and_bars_fit_list_width() -> void:
	_world.sim.cafes.hunger_enabled = false
	_select()
	await get_tree().process_frame
	assert_bool(_inspect.need_cell(PassengerInspect.Need.MOOD).visible).is_true()
	assert_bool(_inspect.need_cell(PassengerInspect.Need.FOOD).visible).is_false()
	assert_bool(_inspect.need_cell(PassengerInspect.Need.TOILET).visible).is_true()
	assert_bool(_inspect.need_cell(PassengerInspect.Need.FUN).visible).is_true()

	_world.sim.cafes.hunger_enabled = true
	_hud.refresh()
	await get_tree().process_frame
	for need in PassengerInspect.NEED_ORDER:
		assert_bool(_inspect.need_cell(need).visible).is_true()
		var bar := _inspect.need_bar(need)
		var bar_rect := bar.get_global_rect()
		var card_rect := _inspect.get_global_rect()
		assert_float(bar_rect.size.x).is_greater(40.0)
		assert_float(bar_rect.end.x).is_less_equal(card_rect.end.x + 0.5)
	assert_float(_inspect.needs_grid().get_combined_minimum_size().x).is_less_equal(
		float(HudLayout.LIST_W)
	)


func test_clicking_a_thought_glides_there_stops_following_and_pins_the_spot() -> void:
	_select()
	assert_bool(_camera.is_following()).is_true()
	assert_bool(_inspect.press_thought(1)).is_true()
	var where := _world.grid.cell_to_world(Vector2i(2, 3))
	print(
		(
			"pin %s at %s, glide %s, hint %s"
			% [
				_inspect.marker.is_shown(),
				_inspect.marker.position,
				_camera.is_gliding(),
				_inspect.marked_text()
			]
		)
	)
	assert_bool(_camera.is_following()).is_false()
	assert_bool(_camera.is_gliding()).is_true()
	assert_bool(_inspect.marker.is_shown()).is_true()
	assert_float(_inspect.marker.position.x).is_equal_approx(where.x, 0.001)
	assert_float(_inspect.marker.position.z).is_equal_approx(where.z, 0.001)
	assert_that(_inspect.marker.pin_colour()).is_equal(ThoughtMarker.CORAL)
	assert_str(_inspect.marked_text()).contains("where they were")
	assert_int(_views.selected_id).is_equal(_id)
	assert_bool(_inspect.press_thought(0)).is_true()
	assert_that(_inspect.marker.pin_colour()).is_equal(ThoughtMarker.GREEN)
	where = _world.grid.cell_to_world(Vector2i(5, 1))
	assert_float(_inspect.marker.position.x).is_equal_approx(where.x, 0.001)


func test_a_row_with_no_thought_does_nothing() -> void:
	_select()
	assert_bool(_inspect.press_thought(PassengerThoughts.CAP - 1)).is_false()
	assert_bool(_inspect.marker.is_shown()).is_false()
	assert_bool(_camera.is_following()).is_true()


func test_the_name_follows_the_passenger_again() -> void:
	_select()
	_inspect.press_thought(0)
	assert_bool(_camera.is_following()).is_false()
	_inspect.press_name()
	assert_bool(_camera.is_following()).is_true()
	assert_bool(_inspect.marker.is_shown()).is_true()


func test_deselecting_or_a_load_clears_the_pin() -> void:
	_select()
	_inspect.press_thought(0)
	_views.selected_id = 0
	_hud.refresh()
	assert_bool(_inspect.marker.is_shown()).is_false()
	assert_bool(_inspect.visible).is_false()
	_select()
	_inspect.press_thought(0)
	assert_bool(_inspect.marker.is_shown()).is_true()
	_inspect.on_loaded(true)
	assert_bool(_inspect.marker.is_shown()).is_false()


func test_the_card_docks_bottom_right_at_rail_width() -> void:
	_select()
	assert_float(_inspect.anchor_left).is_equal(1.0)
	assert_float(_inspect.anchor_right).is_equal(1.0)
	assert_float(_inspect.anchor_top).is_equal(1.0)
	assert_float(_inspect.anchor_bottom).is_equal(1.0)
	assert_float(-_inspect.offset_right).is_equal(float(HudLayout.MARGIN))
	assert_float(_inspect.offset_right - _inspect.offset_left).is_equal(float(HudLayout.RAIL_W))
	assert_float(-_inspect.offset_bottom).is_greater_equal(float(HudLayout.MARGIN))
	assert_int(_inspect.grow_horizontal).is_equal(Control.GROW_DIRECTION_BEGIN)
	assert_int(_inspect.grow_vertical).is_equal(Control.GROW_DIRECTION_BEGIN)


func test_lateness_and_the_obstruction_show_on_their_own_and_together() -> void:
	var p := _world.passenger(_id)
	# This world has no check-in, so the passenger starts stuck: clear it, and
	# the sim is not stepped again, so the hand-set state holds.
	p.stuck = Passenger.Stuck.NONE
	p.late = false
	_select()
	assert_str(_inspect.now_text()).is_equal("")
	p.late = true
	_hud.refresh()
	assert_str(_inspect.now_text()).is_equal("Running late")
	p.stuck = Passenger.Stuck.QUEUE_FULL
	_hud.refresh()
	print("late and stuck: %s (bubble %s)" % [_inspect.now_text(), _world.sim.bubble_text(p)])
	assert_str(_inspect.now_text()).is_equal('Running late   Stuck: "Queue full"')
	p.late = false
	_hud.refresh()
	assert_str(_inspect.now_text()).is_equal('Stuck: "Queue full"')


func _board() -> DeparturesBoard:
	return _hud.find_child("DeparturesBoard", true, false) as DeparturesBoard


func _b_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_B
	event.physical_keycode = KEY_B
	event.pressed = true
	return event


func _list() -> Control:
	return _board().find_child("DeparturesPanel", true, false) as Control


func _toggle() -> Control:
	return _board().find_child("DeparturesToggle", true, false) as Control


## Changed for HUD 7/7 (board 3bd42402, conductor ruling): "Card replaces board"
## means the list, so the list steps aside and the toggle stays.
func test_the_board_steps_aside_while_a_passenger_is_inspected() -> void:
	_board().set_shown(true)
	DirAccess.remove_absolute(_settings)
	_hud.refresh()
	assert_bool(_list().is_visible_in_tree()).is_true()
	assert_bool(_board().is_shown()).is_true()
	_select()
	print(
		(
			"inspecting: list visible %s, toggle visible %s, shown %s"
			% [_list().is_visible_in_tree(), _toggle().is_visible_in_tree(), _board().is_shown()]
		)
	)
	assert_bool(_inspect.visible).is_true()
	assert_bool(_list().is_visible_in_tree()).is_false()
	assert_bool(_toggle().is_visible_in_tree()).is_true()
	assert_bool(_board().is_shown()).is_true()
	# Stepping aside writes nothing: the player's choice stays as it was.
	assert_bool(FileAccess.file_exists(_settings)).is_false()
	_views.selected_id = 0
	_hud.refresh()
	assert_bool(_inspect.visible).is_false()
	assert_bool(_list().is_visible_in_tree()).is_true()
	assert_bool(_board().is_shown()).is_true()


## Changed for HUD 7/7 + 35d321c7: starts collapsed, B toggles while aside.
func test_b_while_inspecting_changes_the_setting_and_the_board_stays_aside() -> void:
	_select()
	_board()._shortcut_input(_b_key())
	_hud.refresh()
	assert_bool(_board().is_shown()).is_true()
	(
		assert_bool(HudFlagSetting.load_flag(_settings, DeparturesBoard.SETTING_KEY, false, "test"))
		. is_true()
	)
	assert_bool(_list().is_visible_in_tree()).is_false()
	assert_bool(_toggle().is_visible_in_tree()).is_true()
	_board()._shortcut_input(_b_key())
	_hud.refresh()
	assert_bool(_board().is_shown()).is_false()
	assert_bool(_list().is_visible_in_tree()).is_false()
	_views.selected_id = 0
	_hud.refresh()
	var panel := _board().find_child("DeparturesPanel", true, false) as Control
	print(
		(
			"after deselect: board visible %s, shown %s, panel %s"
			% [_board().visible, _board().is_shown(), panel.visible]
		)
	)
	assert_bool(_board().visible).is_true()
	assert_bool(_board().is_shown()).is_false()
	assert_bool(panel.visible).is_false()


## User ruling 2026-11-13 ("Passenger card only"): a desk, room or car-park card
## leaves the list showing; only a passenger card makes it step aside (point 6).
func test_a_built_item_card_leaves_the_departures_list_showing() -> void:
	_board().set_shown(true)
	var built := _inspect.built_card
	# In the tree, so its own member nodes are parented and freed with it.
	var mode := BuildMode.new()
	add_child(mode)
	mode.set_process(false)
	mode.grid = _world.sim.grid
	mode.tool = BuildMode.Tool.NONE
	_hud.build_mode = mode
	built.build_mode = mode
	built.selection.kind = BuiltSelection.Kind.OBJECT
	built.selection.id = _world.sim.layout.passenger_entrances[0]
	_hud.refresh()
	print(
		(
			"item card: inspect %s, item %s, list visible %s"
			% [_inspect.visible, built.name_text(), _list().is_visible_in_tree()]
		)
	)
	# Control: the card is up, so a pass here is not an absent card.
	assert_bool(_inspect.visible).is_true()
	assert_str(built.name_text()).is_not_empty()
	assert_bool(_list().is_visible_in_tree()).is_true()
	# A passenger takes the card's place and the list steps aside.
	_select()
	assert_bool(_list().is_visible_in_tree()).is_false()
	_hud.build_mode = null
	built.build_mode = null
	mode.free()


## User ruling 2026-11-13 ("doors close 10:24"): the card shows the doors-close
## time the Departures list shows, not the boarding time.
func test_the_flight_line_gives_the_doors_close_time() -> void:
	_select()
	var doors := _world.flights.doors_close_tick(PassengerTestWorld.FLIGHT)
	var boards := _world.passenger(_id).boarding_tick
	var want := "doors close %s" % GameCalendar.clock_text(doors, 0)
	print("flight line '%s' (doors %d, boards %d)" % [_inspect.flight_text(), doors, boards])
	assert_int(doors).is_equal(20)
	assert_str(_inspect.flight_text()).contains(want)
	assert_str(_inspect.flight_text()).not_contains("boards")
