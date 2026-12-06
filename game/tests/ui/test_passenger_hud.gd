class_name TestPassengerHud
extends GdUnitTestSuite
## The made/missed counts (the Departures list header, since HUD 3b) and the
## debug spawn button.

var _world: PassengerTestWorld
var _hud: PassengerHud


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(8, 6))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 20))
	_hud = PassengerHud.new()
	_hud.clock = _world.clock
	_hud.flights = _world.flights
	_hud.sim = _world.sim
	# Per-process settings, so the player's own Departures choice in
	# user://hud_settings.cfg (B hides the board) never reaches the test.
	_hud.alert_settings_path = SaveTestKit.run_path("passenger_hud_alerts")
	_hud.departures_settings_path = SaveTestKit.run_path("passenger_hud_departures")
	add_child(_hud)


func after_test() -> void:
	DirAccess.remove_absolute(_hud.alert_settings_path)
	DirAccess.remove_absolute(_hud.departures_settings_path)
	_hud.free()
	_world.free_all()


func test_counts_show_in_terminal_and_on_time_after_doors_close() -> void:
	var board := _hud.find_child("DeparturesBoard", true, false) as DeparturesBoard
	board.set_shown(true)
	var in_terminal := _hud.find_child("InTerminal", true, false) as Label
	var on_time := _hud.find_child("OnTime", true, false) as Label
	_world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_hud.refresh()
	assert_str(in_terminal.text).is_equal("In terminal: 1")
	assert_str(on_time.text).is_equal("On time: —")
	_world.run_to(21)
	_hud.refresh()
	assert_str(in_terminal.text).is_equal("In terminal: 0")
	var departures := DeparturesBoard.lines_for(_world.flights, _world.clock.tick)
	assert_str("\n".join(departures)).contains("GMF101  Doors closed")


func test_debug_button_spawns_300_and_shows_the_seed() -> void:
	_hud.press_debug_spawn()
	assert_int(_world.sim.pending_spawns()).is_equal(300)
	var seed := _world.sim.last_batch_seed
	assert_str(_hud.seed_text()).is_equal("Debug batch: 300 passengers, seed %d" % seed)


func test_a_refused_debug_batch_leaves_no_seed_and_says_why() -> void:
	_world.run_to(21)
	assert_bool(_world.flights.is_doors_closed(PassengerTestWorld.FLIGHT)).is_true()
	_hud.press_debug_spawn()
	assert_int(_world.sim.pending_spawns()).is_equal(0)
	assert_int(_world.sim.last_batch_seed).is_equal(0)
	_hud.refresh()
	assert_str(_hud.seed_text()).is_equal("")
	assert_str(_hud.status_text()).contains("no flight is open")


func test_a_spawned_debug_batch_replaces_an_earlier_refusal() -> void:
	_world.run_to(21)
	_hud.press_debug_spawn()
	assert_str(_hud.status_text()).contains("no flight is open")
	var later := PassengerTestWorld.make(
		PassengerTestWorld.floored(Vector2i(8, 6)), PassengerTestWorld.starts_with(100, 200)
	)
	_hud.clock = later.clock
	_hud.flights = later.flights
	_hud.sim = later.sim
	_hud.press_debug_spawn()
	assert_int(later.sim.pending_spawns()).is_equal(300)
	assert_str(_hud.status_text()).is_equal("Spawned 300 passengers")
	assert_str(_hud.seed_text()).contains("seed %d" % later.sim.last_batch_seed)
	later.free_all()


func test_a_refusal_after_a_spawned_batch_clears_the_seed_line() -> void:
	_hud.press_debug_spawn()
	var seed := _world.sim.last_batch_seed
	assert_int(seed).is_not_equal(0)
	_world.run_to(21)
	_hud.press_debug_spawn()
	assert_int(_world.sim.last_batch_seed).is_equal(seed)
	assert_str(_hud.status_text()).contains("no flight is open")
	_hud.refresh()
	assert_str(_hud.seed_text()).is_equal("")


func test_a_spawned_batch_shows_its_seed_again_after_a_refusal() -> void:
	_world.run_to(21)
	_hud.press_debug_spawn()
	var later := PassengerTestWorld.make(
		PassengerTestWorld.floored(Vector2i(8, 6)), PassengerTestWorld.starts_with(100, 200)
	)
	_hud.clock = later.clock
	_hud.flights = later.flights
	_hud.sim = later.sim
	_hud.press_debug_spawn()
	assert_str(_hud.seed_text()).is_equal(
		"Debug batch: 300 passengers, seed %d" % later.sim.last_batch_seed
	)
	later.free_all()


func test_a_refused_debug_batch_after_departure_raises_no_error() -> void:
	_world.run_to(21)
	await assert_error(func() -> void: _hud.press_debug_spawn()).is_success()
	assert_str(_hud.status_text()).contains("no flight is open")


func test_the_departures_follow_the_flight_after_the_doors_close() -> void:
	var board := _hud.find_child("DeparturesBoard", true, false) as DeparturesBoard
	board.set_shown(true)
	for step in [
		[21, "Doors closed"],
		[85, "Pushback"],
		[205, "Taxiing"],
		[505, "Taking off"],
		[705, "Departed"]
	]:
		_world.run_to(step[0])
		_hud.refresh()
		if step[1] == "Departed":
			# A departed flight leaves today's list.
			assert_array(board.shown_lines()).not_contains(["06:04  GMF101  Departed"])
		else:
			assert_array(board.shown_lines()).contains(["06:04  GMF101  %s" % step[1]])


func test_speed_buttons_set_the_clock() -> void:
	_hud.press_speed(3)
	assert_int(_world.clock.speed).is_equal(3)
	assert_bool(_world.clock.paused).is_false()
	_hud.press_speed(0)
	assert_bool(_world.clock.paused).is_true()


func test_speed_button_tooltips_show_speed_multipliers() -> void:
	var expected := {
		"Speed1": "Speed 1x (Shift+1)",
		"Speed2": "Speed 2x (Shift+2)",
		"Speed3": "Speed 4.5x (Shift+3)",
	}
	for name: String in expected:
		var button := _hud.find_child(name, true, false) as Button
		assert_object(button).is_not_null()
		assert_str(button.tooltip_text).is_equal(expected[name])


func _build_mode(size: Vector2i) -> BuildMode:
	var mode := BuildMode.new()
	mode.grid_size = size
	add_child(mode)
	auto_free(mode)
	_hud.build_mode = mode
	return mode


func test_starter_terminal_builds_on_a_pristine_grid() -> void:
	var mode := _build_mode(BuildGrid.DEFAULT_SIZE)
	_hud.press_starter_terminal()
	assert_int(mode.grid.object_ids().size()).is_greater(0)
	assert_str(_hud.status_text()).is_equal("Starter terminal built")


func test_starter_terminal_on_the_site_has_both_doors_in_service() -> void:
	var site: SiteDefinition = load("res://build/terminal_site.tres")
	var mode := BuildMode.new()
	mode.site = site
	add_child(mode)
	auto_free(mode)
	_hud.build_mode = mode
	_hud.press_starter_terminal()
	assert_str(_hud.status_text()).is_equal("Starter terminal built")
	var layout := TerminalLayout.new()
	layout.site = site
	layout.rebuild(mode.grid)
	assert_int(layout.passenger_entrances.size()).is_equal(1)
	assert_int(layout.open_exits(mode.grid).size()).is_equal(1)
	assert_array(layout.out_of_service).is_empty()


func test_starter_terminal_leaves_a_painted_grid_alone_and_says_why() -> void:
	var mode := _build_mode(BuildGrid.DEFAULT_SIZE)
	mode.grid.apply(BuildEdit.paint_floor(Vector2i(3, 3), BuildGrid.FLOOR_TILE, 1))
	var before := JSON.stringify(mode.grid.to_snapshot())
	_hud.press_starter_terminal()
	assert_str(JSON.stringify(mode.grid.to_snapshot())).is_equal(before)
	assert_str(_hud.status_text()).starts_with("Starter terminal not filled")
	mode.grid.apply(BuildEdit.remove_floor(Vector2i(3, 3)))
	var wall := mode.grid.apply(BuildEdit.place_wall(Vector2i(3, 3), BuildGrid.Side.NORTH))
	assert_bool(wall.ok).is_true()
	before = JSON.stringify(mode.grid.to_snapshot())
	_hud.press_starter_terminal()
	assert_str(JSON.stringify(mode.grid.to_snapshot())).is_equal(before)


func test_starter_terminal_leaves_a_grid_with_objects_alone_and_says_why() -> void:
	var mode := _build_mode(BuildGrid.DEFAULT_SIZE)
	for y in range(2, 7):
		for x in range(2, 7):
			mode.grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	var desk := mode.grid.apply(BuildEdit.place_object(&"checkin_desk", Vector2i(3, 3), 0))
	assert_bool(desk.ok).is_true()
	_hud.press_starter_terminal()
	assert_int(mode.grid.object_ids().size()).is_equal(1)
	assert_str(_hud.status_text()).starts_with("Starter terminal not filled")


func test_starter_terminal_failure_is_reported_in_the_status() -> void:
	_build_mode(Vector2i(8, 6))
	_hud.press_starter_terminal()
	assert_str(_hud.status_text()).contains("failed")
