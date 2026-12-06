class_name TestHitchLogRecorder
extends GdUnitTestSuite
## HitchLogRecorder and GameMenu wiring tests: default ON with isolated log_dir,
## subsystem span & event capture on simulated spikes, GameMenu Settings toggle
## alongside QuitLog, clean exit/close flush, and script-run isolation on main.tscn.

var _dir := ""
var _settings := ""
var _shield_dir := ""
var _kit := IncidentPanelKit.new()
var _flights: FlightSim
var _passengers: PassengerSim
var _baggage: BaggageSim
var _staff: StaffSim
var _recorder: HitchLogRecorder
var _menu: GameMenu
var _opened: Array[String] = []


func before_test() -> void:
	_dir = SaveTestKit.run_dir("hitch_log_recorder")
	_settings = SaveTestKit.run_path("hitch_log_recorder_settings").replace(".json", ".cfg")
	HitchLog.current = null
	HitchLog.protected_dir = HitchLog.DIR
	QuitLog.current = null
	_shield_dir = ""
	_opened.clear()
	_kit.build(self)
	_flights = FlightSim.new()
	_flights.clock = _kit.clock
	_kit.port.add_child(_flights)
	var grid := PassengerTestWorld.floored(Vector2i(4, 4))
	_passengers = PassengerSim.new()
	_passengers.bind(_kit.clock, _flights, grid)
	_kit.port.add_child(_passengers)
	_baggage = BaggageSim.new()
	_baggage.clock = _kit.clock
	_kit.port.add_child(_baggage)
	_staff = StaffSim.new()
	_kit.port.add_child(_staff)

	_recorder = HitchLogRecorder.new()
	_recorder.clock = _kit.clock
	_recorder.flights = _flights
	_recorder.passengers = _passengers
	_recorder.baggage = _baggage
	_recorder.staff = _staff
	_recorder.incidents = _kit.director
	_recorder.settings_path = _settings
	_recorder.log_dir = _dir


func after_test() -> void:
	if is_instance_valid(_recorder):
		_recorder.stop("test_end")
		if not _recorder.is_inside_tree():
			_recorder.free()
	_recorder = null
	HitchLog.current = null
	HitchLog.protected_dir = HitchLog.DIR
	QuitLog.current = null
	_kit.port.free()
	_wipe(_dir)
	if _shield_dir != "":
		_wipe(_shield_dir)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_settings))


func _wipe(dir: String) -> void:
	if dir == "":
		return
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return
	for name in DirAccess.get_files_at(absolute):
		DirAccess.remove_absolute("%s/%s" % [absolute, name])
	DirAccess.remove_absolute(absolute)


func _records() -> Array:
	var out := []
	var absolute := ProjectSettings.globalize_path(_dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return out
	for name in DirAccess.get_files_at(absolute):
		var text := FileAccess.get_file_as_string("%s/%s" % [absolute, name])
		for line in text.strip_edges().split("\n", false):
			out.append(JSON.parse_string(line))
	return out


func test_recorder_starts_by_default_when_dir_is_isolated() -> void:
	_kit.port.add_child(_recorder)
	assert_bool(_recorder.is_enabled()).is_true()
	assert_bool(_recorder.is_recording()).is_true()
	assert_str(_recorder.log_path().get_file()).starts_with(HitchLogFile.PREFIX)
	var recs := _records()
	assert_int(recs.size()).is_equal(1)
	assert_str(recs[0]["type"]).is_equal("session_start")


func test_script_run_shield_prevents_default_dir_writes() -> void:
	_shield_dir = SaveTestKit.run_dir("hitch_log_rec_shield")
	HitchLog.protected_dir = _shield_dir
	_recorder.log_dir = _shield_dir
	_recorder.settings_path = HitchLog.SETTINGS_PATH
	_kit.port.add_child(_recorder)
	assert_bool(_recorder.is_enabled()).is_true()
	assert_bool(_recorder.is_recording()).is_false()
	(
		assert_bool(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_shield_dir)))
		. is_false()
	)


func test_real_frame_spike_captures_exact_process_spans_events_and_script_ms() -> void:
	_kit.port.add_child(_recorder)
	var staller := _StallProbe.new()
	staller.on_process = func() -> void:
		HitchLog.mark_event(HitchLog.Event.NEW_DAY)
		HitchLog.add_span(HitchLog.Span.PAX_SIM, 45000)
		OS.delay_msec(48)
	_kit.port.add_child(staller)

	await await_idle_frame()
	await await_idle_frame()
	staller.arm_next = true
	await await_idle_frame()
	await await_idle_frame()

	_recorder.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	var recs := _records()
	var spikes := recs.filter(func(r: Dictionary) -> bool: return r.get("type", "") == "hitch")
	var matching := spikes.filter(func(r: Dictionary) -> bool: return r["spans_ms"].has("pax_sim"))
	assert_int(matching.size()).is_equal(1)
	var spike: Dictionary = matching[0]
	assert_float(float(spike["delta_ms"])).is_greater_equal(33.0)
	assert_float(float(spike["script_ms"])).is_greater_equal(40.0)
	assert_float(float(spike["spans_ms"]["pax_sim"])).is_equal(45.0)
	assert_array(spike["events"]).contains(["new_day"])
	assert_dict(spike["monitors"]).contains_keys(["draw_calls", "nodes", "mem_mb"])
	assert_int(int(spike["counts"]["pax"])).is_equal(0)
	assert_str(recs.back()["type"]).is_equal("session_end")
	assert_str(recs.back()["reason"]).is_equal(HitchLogRecorder.REASON_WINDOW_CLOSE)


func test_pre_process_input_events_and_spans_survive_begin_hook_to_spike() -> void:
	_kit.port.add_child(_recorder)
	var pre_hook := _StallProbe.new()
	pre_hook.process_priority = HitchLogRecorder.BEGIN_PRIORITY - 100
	pre_hook.on_process = func() -> void:
		HitchLog.mark_event(HitchLog.Event.BUILD_EDIT | HitchLog.Event.MANUAL_SAVE)
		HitchLog.add_span(HitchLog.Span.SAVE_GAME, 42000)
		OS.delay_msec(48)
	_kit.port.add_child(pre_hook)

	await await_idle_frame()
	await await_idle_frame()
	pre_hook.arm_next = true
	await await_idle_frame()
	await await_idle_frame()

	_recorder.stop("test_done")
	var recs := _records()
	var spikes := recs.filter(func(r: Dictionary) -> bool: return r.get("type", "") == "hitch")
	var matching := spikes.filter(
		func(r: Dictionary) -> bool: return r["spans_ms"].has("save_game")
	)
	assert_int(matching.size()).is_equal(1)
	var spike: Dictionary = matching[0]
	assert_float(float(spike["delta_ms"])).is_greater_equal(33.0)
	assert_float(float(spike["script_ms"])).is_greater_equal(42.0)
	assert_float(float(spike["spans_ms"]["save_game"])).is_equal(42.0)
	assert_array(spike["events"]).contains(["build_edit", "manual_save"])


func test_leaving_tree_ends_session_with_left_game_reason() -> void:
	_kit.port.add_child(_recorder)
	_kit.port.remove_child(_recorder)
	_recorder.free()
	_recorder = null
	var recs := _records()
	assert_str(recs.back()["type"]).is_equal("session_end")
	assert_str(recs.back()["reason"]).is_equal(HitchLogRecorder.REASON_LEFT_GAME)


func test_game_menu_settings_has_hitch_log_switch_beside_quit_log() -> void:
	var qlog := QuitLogRecorder.new()
	qlog.settings_path = _settings
	qlog.log_dir = _dir
	_kit.port.add_child(qlog)
	_kit.port.add_child(_recorder)

	_menu = GameMenu.new()
	_menu.director = _kit.director
	_menu.clock = _kit.clock
	_menu.save_game = _kit.save
	_menu.quit_log = qlog
	_menu.hitch_log = _recorder
	_menu.open_folder = func(path: String) -> int:
		_opened.append(path)
		return OK
	_kit.port.add_child(_menu)

	_menu.open()
	_menu.press_settings()
	var page: Control = _menu.incidents_switch().get_parent()
	var names: Array[String] = []
	for child in page.get_children():
		names.append(child.name)
	(
		assert_array(names)
		. is_equal(
			[
				"Title",
				"Incidents",
				"ResetHints",
				"Credits",
				"QuitLog",
				"QuitLogNote",
				"HitchLog",
				"HitchLogNote",
				"OpenLogFolder",
				"Back",
			]
		)
	)
	var switch: CheckButton = page.get_node("HitchLog")
	assert_bool(switch.button_pressed).is_true()
	switch.button_pressed = false
	assert_bool(HitchLog.is_enabled(_settings)).is_false()
	assert_bool(_recorder.is_recording()).is_false()
	switch.button_pressed = true
	assert_bool(HitchLog.is_enabled(_settings)).is_true()
	assert_bool(_recorder.is_recording()).is_true()
	page.get_node("OpenLogFolder").pressed.emit()
	assert_array(_opened).is_equal([HitchLog.folder(_dir)])
	qlog.stop("test_end")


func test_unwritable_dir_flips_menu_switch_back_off_with_status_error() -> void:
	HitchLog.save_enabled(false, _settings)
	var blocker := ProjectSettings.globalize_path(_dir)
	DirAccess.make_dir_recursive_absolute(blocker.get_base_dir())
	FileAccess.open(blocker, FileAccess.WRITE).close()
	_kit.port.add_child(_recorder)
	_menu = GameMenu.new()
	_menu.director = _kit.director
	_menu.clock = _kit.clock
	_menu.save_game = _kit.save
	_menu.hitch_log = _recorder
	_kit.port.add_child(_menu)

	_menu.open()
	_menu.press_settings()
	var switch: CheckButton = _menu.incidents_switch().get_parent().get_node("HitchLog")
	assert_bool(switch.button_pressed).is_false()
	switch.button_pressed = true
	assert_bool(switch.button_pressed).is_false()
	assert_bool(HitchLog.is_enabled(_settings)).is_false()
	assert_bool(_recorder.is_recording()).is_false()
	assert_str(_menu.status_text()).contains("Could not start the hitch log")
	DirAccess.remove_absolute(blocker)


func test_main_scene_wires_hitch_log_and_respects_script_shield() -> void:
	_shield_dir = SaveTestKit.run_dir("hitch_log_main_shield")
	HitchLog.protected_dir = _shield_dir
	var main: Node = load(SaveTestKit.MAIN).instantiate()
	var rec: HitchLogRecorder = main.get_node("HitchLogRecorder")
	rec.log_dir = _shield_dir
	main.get_node("SimClock").seed_rng(4242)
	main.get_node("SimClock").set_paused(true)
	add_child(main)
	assert_object(main.get_node("GameMenu").hitch_log).is_same(rec)
	assert_bool(rec.is_recording()).is_false()
	(
		assert_bool(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_shield_dir)))
		. is_false()
	)
	main.free()


class _StallProbe:
	extends Node
	var arm_next := false
	var on_process: Callable

	func _process(_delta: float) -> void:
		if not arm_next:
			return
		arm_next = false
		if on_process.is_valid():
			on_process.call()
