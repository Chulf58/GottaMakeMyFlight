class_name TestHitchLog
extends GdUnitTestSuite
## HitchLog core unit tests: threshold filtering, span accumulation, event
## bitmask, 8-frame ring buffer & prev_ms, 2 MiB cap + notice, session pruning
## isolated from QuitLog files, cooldown/catastrophic/close flushing, default ON
## setting, and script-run directory shield.

var _dir := ""
var _settings := ""
var _shield_dir := ""


func before_test() -> void:
	_dir = SaveTestKit.run_dir("hitch_log")
	_settings = SaveTestKit.run_path("hitch_log_settings").replace(".json", ".cfg")
	HitchLog.current = null
	HitchLog.protected_dir = HitchLog.DIR
	_shield_dir = ""


func after_test() -> void:
	HitchLog.current = null
	HitchLog.protected_dir = HitchLog.DIR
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


func _records(path: String) -> Array:
	var out := []
	for line in FileAccess.get_file_as_string(path).strip_edges().split("\n", false):
		out.append(JSON.parse_string(line))
	return out


func test_default_is_on_and_toggles_persist_to_given_settings() -> void:
	assert_bool(HitchLog.is_enabled(_settings)).is_true()
	HitchLog.save_enabled(false, _settings)
	assert_bool(HitchLog.is_enabled(_settings)).is_false()
	HitchLog.save_enabled(true, _settings)
	assert_bool(HitchLog.is_enabled(_settings)).is_true()


func test_player_settings_and_protected_dir_are_shielded_in_script_runs() -> void:
	var cfg_before := FileAccess.file_exists(HitchLog.SETTINGS_PATH)
	HitchLog.save_enabled(false)
	assert_bool(HitchLog.is_enabled()).is_true()
	assert_bool(FileAccess.file_exists(HitchLog.SETTINGS_PATH)).is_equal(cfg_before)

	_shield_dir = SaveTestKit.run_dir("hitch_log_shielded")
	HitchLog.protected_dir = _shield_dir
	assert_bool(HitchLog.is_dir_shielded(_shield_dir)).is_true()
	var session := HitchLog.new()
	assert_bool(session.open(_shield_dir, "blocked")).is_false()
	assert_object(HitchLog.current).is_null()
	(
		assert_bool(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_shield_dir)))
		. is_false()
	)


func test_normal_frames_write_nothing_and_spikes_tag_severity() -> void:
	var session := HitchLog.new()
	assert_bool(session.open(_dir, "s1", {"version": "1.0"})).is_true()
	session.begin_frame()
	HitchLog.add_span(HitchLog.Span.PAX_SIM, 4200)
	assert_bool(session.end_frame(0.016)).is_false()
	assert_int(session.spike_count()).is_equal(0)
	assert_int(session.pending_count()).is_equal(0)

	session.begin_frame()
	assert_bool(session.end_frame(0.040, {"tick": 10, "day": 1, "clock": "06:00"})).is_true()
	session.begin_frame()
	assert_bool(session.end_frame(0.060, {"tick": 11, "day": 1, "clock": "06:00"})).is_true()
	session.end("test_done")

	var recs := _records(session.path)
	assert_int(recs.size()).is_equal(4)
	assert_str(recs[0]["type"]).is_equal("session_start")
	assert_str(recs[1]["severity"]).is_equal("warn")
	assert_str(recs[2]["severity"]).is_equal("severe")
	assert_str(recs[3]["type"]).is_equal("session_end")
	assert_int(int(recs[3]["spikes"])).is_equal(2)


func test_spans_events_and_ring_buffer_prev_ms_on_spike() -> void:
	var session := HitchLog.new()
	session.open(_dir, "spans")
	for ms in [10.0, 12.0, 14.0, 16.0]:
		session.begin_frame()
		HitchLog.set_steps(1)
		session.end_frame(ms / 1000.0)

	session.begin_frame()
	HitchLog.set_steps(3)
	HitchLog.add_span(HitchLog.Span.SIM_TOTAL, 20000)
	HitchLog.add_span(HitchLog.Span.PAX_SIM, 12340)
	HitchLog.add_span(HitchLog.Span.PAX_SIM, 1160)
	HitchLog.add_span(HitchLog.Span.STAFF_SIM, 3200)
	HitchLog.add_span(HitchLog.Span.HUD, 5500)
	HitchLog.mark_event(HitchLog.Event.NEW_DAY)
	HitchLog.mark_event(HitchLog.Event.OFFER_DRAW)
	HitchLog.mark_event(HitchLog.Event.QUIET_NIGHT_FF)
	session.end_frame(
		0.045,
		{"tick": 99, "day": 2, "clock": "00:00", "speed": 3, "ff": true, "paused": false},
		{"pax": 14, "flights": 2, "bags": 7, "staff": 5}
	)
	assert_int(session.recent_frames().size()).is_equal(5)
	session.end("done")

	var spike: Dictionary = _records(session.path)[1]
	assert_dict(spike["spans_ms"]).contains_key_value("sim_total", 20.0)
	assert_dict(spike["spans_ms"]).contains_key_value("pax_sim", 13.5)
	assert_dict(spike["spans_ms"]).contains_key_value("staff_sim", 3.2)
	assert_dict(spike["spans_ms"]).contains_key_value("hud", 5.5)
	assert_bool(spike["spans_ms"].has("flight_sim")).is_false()
	assert_array(spike["events"]).is_equal(["new_day", "offer_draw", "quiet_night_ff"])
	assert_array(spike["prev_ms"]).is_equal([12.0, 14.0, 16.0])
	assert_int(int(spike["steps"])).is_equal(3)
	assert_int(int(spike["counts"]["pax"])).is_equal(14)
	assert_bool(spike["monitors"].has("nodes")).is_true()
	assert_bool(spike["monitors"].has("mem_mb")).is_true()


func test_ring_buffer_caps_at_eight_frames_and_begin_frame_clears_state() -> void:
	var session := HitchLog.new()
	session.open(_dir, "ring")
	for i in 12:
		session.begin_frame()
		HitchLog.set_steps(i + 1)
		HitchLog.mark_event(HitchLog.Event.BUILD_EDIT)
		session.end_frame(0.010 + i * 0.001)
	var ring := session.recent_frames()
	assert_int(ring.size()).is_equal(HitchLog.RING_SIZE)
	assert_int(int(ring[0]["steps"])).is_equal(5)
	assert_int(int(ring[7]["steps"])).is_equal(12)

	session.begin_frame()
	session.end_frame(0.040)
	session.end("done")
	var spike: Dictionary = _records(session.path)[1]
	assert_array(spike["events"]).is_empty()
	assert_dict(spike["spans_ms"]).is_empty()
	assert_int(int(spike["steps"])).is_equal(0)


func test_cooldown_and_catastrophic_flush_behavior() -> void:
	var session := HitchLog.new()
	session.flush_cooldown_s = 2.0
	session.open(_dir, "flush")

	# Normal spike (< 250 ms) queues without flushing immediately.
	session.begin_frame()
	session.end_frame(0.040)
	assert_int(session.pending_count()).is_equal(1)
	assert_int(_records(session.path).size()).is_equal(1)

	# Normal frames below 2.0 s total do not flush yet.
	for _n in 50:
		session.begin_frame()
		session.end_frame(0.020)
	assert_int(session.pending_count()).is_equal(1)
	assert_int(_records(session.path).size()).is_equal(1)

	# Crossing cooldown flushes pending lines.
	for _n in 55:
		session.begin_frame()
		session.end_frame(0.020)
	assert_int(session.pending_count()).is_equal(0)
	assert_int(_records(session.path).size()).is_equal(2)

	# Catastrophic spike (>= 250 ms) flushes immediately even before cooldown.
	session.begin_frame()
	session.end_frame(0.260)
	assert_int(session.pending_count()).is_equal(0)
	assert_int(_records(session.path).size()).is_equal(3)
	session.end("done")


func test_capped_file_writes_notice_and_session_end() -> void:
	var session := HitchLog.new()
	session.max_bytes = 1800
	session.open(_dir, "capped")
	for i in 40:
		session.begin_frame()
		session.end_frame(0.045, {"tick": i, "day": 1, "clock": "06:00"})
	session.end("window_close")
	var recs := _records(session.path)
	var types := recs.map(func(r: Dictionary) -> String: return r["type"])
	assert_str(types[0]).is_equal("session_start")
	assert_str(types[types.size() - 2]).is_equal("log_capped")
	assert_str(types[types.size() - 1]).is_equal("session_end")
	assert_int(FileAccess.get_file_as_bytes(session.path).size()).is_less_equal(1800)


func test_pruning_keeps_newest_hitchlogs_and_never_touches_quitlogs() -> void:
	var absolute := ProjectSettings.globalize_path(_dir)
	DirAccess.make_dir_recursive_absolute(absolute)
	for name in ["quitlog_keep_1.jsonl", "quitlog_keep_2.jsonl", "testers_notes.jsonl"]:
		var f := FileAccess.open("%s/%s" % [absolute, name], FileAccess.WRITE)
		f.store_line("{}")
		f.close()
	for i in HitchLog.KEEP_SESSIONS + 3:
		var s := HitchLog.new()
		s.open(_dir, "s%02d" % i)
		s.end("done")
	var left := Array(DirAccess.get_files_at(absolute))
	var hitch_left := left.filter(func(n: String) -> bool: return HitchLogFile.is_session_name(n))
	hitch_left.sort()
	var expected: Array[String] = []
	for i in range(3, HitchLog.KEEP_SESSIONS + 3):
		expected.append("hitchlog_s%02d.jsonl" % i)
	assert_array(hitch_left).is_equal(expected)
	assert_array(left).contains(
		["quitlog_keep_1.jsonl", "quitlog_keep_2.jsonl", "testers_notes.jsonl"]
	)


func test_write_failure_sets_failed_and_stops_enqueue_and_flush() -> void:
	var fail_path := ProjectSettings.globalize_path("%s/readonly.jsonl" % _dir)
	DirAccess.make_dir_recursive_absolute(fail_path.get_base_dir())
	FileAccess.open(fail_path, FileAccess.WRITE).close()
	var hf := HitchLogFile.new()
	hf.use(FileAccess.open(fail_path, FileAccess.READ), fail_path)
	assert_int(hf.put({"type": "x"})).is_equal(HitchLogFile.Put.FAILED)
	assert_bool(hf.failed).is_true()
	assert_int(hf.put({"type": "y"})).is_equal(HitchLogFile.Put.DROPPED)
	hf.put_tail({"type": "session_end"})
	hf.close()
	assert_int(FileAccess.get_file_as_bytes(fail_path).size()).is_equal(0)

	var session := HitchLog.new()
	session.max_bytes = 900
	session.open(_dir, "cap_stop")
	for i in 20:
		session.begin_frame()
		session.end_frame(0.045, {"tick": i, "day": 1, "clock": "06:00"})
	session.flush_pending()
	var count_at_cap := session.spike_count()
	session.begin_frame()
	session.end_frame(0.045, {"tick": 99, "day": 1, "clock": "06:00"})
	assert_int(session.spike_count()).is_equal(count_at_cap)
	assert_int(session.pending_count()).is_equal(0)
	session.end("done")


func test_opening_replaces_existing_session_and_failed_open_keeps_old_sessions() -> void:
	var first := HitchLog.new()
	assert_bool(first.open(_dir, "first")).is_true()
	var second := HitchLog.new()
	assert_bool(second.open(_dir, "second")).is_true()
	assert_object(HitchLog.current).is_same(second)
	assert_bool(first.is_open()).is_false()
	assert_str(_records(first.path).back()["reason"]).is_equal("replaced")
	second.end("done")

	# Blocking the target filename with a directory fails open() without pruning old files.
	var blocked_dir := ProjectSettings.globalize_path("%s/hitchlog_blocked.jsonl" % _dir)
	DirAccess.make_dir_recursive_absolute(blocked_dir)
	for i in HitchLog.KEEP_SESSIONS + 2:
		var old := HitchLog.new()
		old.open(_dir, "keep_%02d" % i)
		old.end("done")
	var before_count := DirAccess.get_files_at(ProjectSettings.globalize_path(_dir)).size()
	var third := HitchLog.new()
	assert_bool(third.open(_dir, "blocked")).is_false()
	var after_count := DirAccess.get_files_at(ProjectSettings.globalize_path(_dir)).size()
	assert_int(after_count).is_equal(before_count)
	DirAccess.remove_absolute(blocked_dir)
