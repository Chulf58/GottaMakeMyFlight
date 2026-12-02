class_name TestHudAndBoardDirtyGate
extends GdUnitTestSuite

var _world: PassengerTestWorld
var _views: PassengerViews
var _mode: BuildMode
var _hud: PassengerHud
var _board: DeparturesBoard
var _alert_path := ""
var _board_path := ""
var _standalone_board_path := ""


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	_world = PassengerTestWorld.reference_world()
	_world.flights.open_airport()
	_views = PassengerTestWorld.views()
	_views.clock = _world.clock
	_views.sim = _world.sim
	add_child(_views)

	_mode = BuildMode.new()
	_mode.starter_shell = false
	_mode.grid = _world.grid
	add_child(_mode)
	_mode.set_process(false)

	_alert_path = SaveTestKit.run_path("hud_dirty_gate_alerts")
	_board_path = SaveTestKit.run_path("hud_dirty_gate_board")
	_standalone_board_path = SaveTestKit.run_path("board_dirty_gate_only")

	_hud = PassengerHud.new()
	_hud.debug_tools = false
	_hud.clock = _world.clock
	_hud.flights = _world.flights
	_hud.sim = _world.sim
	_hud.views = _views
	_hud.build_mode = _mode
	_hud.alert_settings_path = _alert_path
	_hud.departures_settings_path = _board_path
	add_child(_hud)
	_hud.set_process(false)

	_board = DeparturesBoard.new()
	_board.settings_path = _standalone_board_path
	_board.flights = _world.flights
	_board.clock = _world.clock
	_board.passengers = _world.sim
	add_child(_board)
	_board.set_shown(true)


func after_test() -> void:
	_board.free()
	_hud.free()
	_mode.free()
	_views.free()
	for path in [_alert_path, _board_path, _standalone_board_path]:
		if path != "":
			DirAccess.remove_absolute(path)
			DirAccess.remove_absolute(path + ".tmp")
	_world.free_all()


func test_departures_board_skips_idle_and_refreshes_on_clock_sim_and_contract() -> void:
	_board.refresh()
	_board._in_terminal_label.text = "__stale__"
	_board.refresh()
	assert_str(_board._in_terminal_label.text).is_equal("__stale__")

	_world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_board.refresh()
	assert_str(_board._in_terminal_label.text).is_not_equal("__stale__")

	_board._in_terminal_label.text = "__stale__"
	_world.clock.advance(SimClock.STEP)
	_board.refresh()
	assert_str(_board._in_terminal_label.text).is_not_equal("__stale__")

	var saved_rows := _board._today_count
	var terms := {
		"id": "GATE99",
		"airline": "Test Air",
		"destination": "Oslo",
		"departure_minute": 900,
		"plane_size": "small",
		"booked_passengers": 6,
		"fee_per_passenger": 50,
	}
	assert_bool(_world.flights.accept_contract(terms)).is_true()
	_board.refresh()
	assert_int(_board._today_count).is_greater(saved_rows)


func test_passenger_hud_skips_idle_and_refreshes_on_clock_sim_selection_and_grid() -> void:
	_hud.refresh()
	_hud._time_label.text = "__stale__"
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_equal("__stale__")

	_world.clock.advance(SimClock.STEP)
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	var pid := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_world.step()
	_hud._process(0.016)
	_hud._time_label.text = "__stale__"
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_equal("__stale__")

	_views.select(pid)
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	_hud._time_label.text = "__stale__"
	var empty_cells: Array[Vector2i] = []
	_mode.grid.graph_changed.emit(empty_cells)
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")


func test_departures_board_refreshes_on_same_tick_staff_and_fast_track_mutations() -> void:
	var sec := SecurityTestWorld.make(true, 19)
	sec.world.flights.open_airport()
	var pid := sec.send(0, false)
	sec.world.passenger(pid).late = true
	sec.world.sim.mark_changed()
	var board := DeparturesBoard.new()
	var bpath := SaveTestKit.run_path("board_env_rev")
	board.settings_path = bpath
	board.flights = sec.world.flights
	board.clock = sec.world.clock
	board.passengers = sec.world.sim
	add_child(board)
	board.set_shown(true)
	board.refresh()
	var known_env := sec.world.sim.files._known_env_rev
	var rev_before := sec.world.sim.env_revision
	board._in_terminal_label.text = "__stale__"
	board.refresh()
	assert_str(board._in_terminal_label.text).is_equal("__stale__")

	assert_bool(sec.world.staff.closures.set_closed(sec.station, true)).is_true()
	assert_int(sec.world.sim.env_revision).is_greater(rev_before)
	rev_before = sec.world.sim.env_revision
	board.refresh()
	assert_str(board._in_terminal_label.text).is_not_equal("__stale__")
	sec.world.sim.files.known(sec.world.sim)
	assert_int(sec.world.sim.files._known_env_rev).is_greater(known_env)

	known_env = sec.world.sim.files._known_env_rev
	board._in_terminal_label.text = "__stale__"
	assert_bool(sec.world.staff.closures.set_closed(sec.station, false)).is_true()
	assert_bool(sec.world.grid.set_object_fast_track(sec.station, true)).is_true()
	assert_int(sec.world.sim.env_revision).is_greater(rev_before)
	board.refresh()
	assert_str(board._in_terminal_label.text).is_not_equal("__stale__")
	sec.world.sim.files.known(sec.world.sim)
	assert_int(sec.world.sim.files._known_env_rev).is_greater(known_env)

	board.free()
	DirAccess.remove_absolute(bpath)
	DirAccess.remove_absolute(bpath + ".tmp")
	sec.world.free_all()


func test_passenger_hud_watches_rating_and_edit_applied_and_disconnects_replaced() -> void:
	var old_rating := AirportRating.new()
	var new_rating := AirportRating.new()
	_hud.rating = old_rating
	_hud.refresh()
	_hud._time_label.text = "__stale__"
	old_rating.changed.emit()
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	_hud.rating = new_rating
	_hud._process(0.016)
	_hud._time_label.text = "__stale__"
	old_rating.changed.emit()
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_equal("__stale__")

	new_rating.changed.emit()
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	_hud._time_label.text = "__stale__"
	_mode.grid.edit_applied.emit(
		BuildEdit.paint_floor(Vector2i(1, 1), 1, 1), BuildResult.accepted()
	)
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")
	_hud.rating = null
	_hud._process(0.016)
	old_rating.free()
	new_rating.free()


func test_passenger_hud_watches_rating_handles_freed_old_object() -> void:
	var old_rating := AirportRating.new()
	var new_rating := AirportRating.new()
	_hud.rating = old_rating
	_hud.refresh()
	old_rating.free()

	_hud.rating = new_rating
	_hud._time_label.text = "__stale__"
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	_hud._time_label.text = "__stale__"
	new_rating.changed.emit()
	_hud._process(0.016)
	assert_str(_hud._time_label.text).is_not_equal("__stale__")

	_hud.rating = null
	_hud._process(0.016)
	new_rating.free()
