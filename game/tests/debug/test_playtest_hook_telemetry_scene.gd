class_name TestPlaytestHookTelemetryScene
extends GdUnitTestSuite
## PlaytestHook telemetry on the real main.tscn: verifies snapshot() new
## progression/rating/day/demo/incidents/goals/visits/perf fields, JSON safety,
## passenger_stage visit context enrichment, and signal detachment.

const MAIN := "res://main/main.tscn"
const HOOK := preload("res://debug/playtest_hook.gd")
const SITE := preload("res://build/terminal_site.tres")

var _dir := SaveTestKit.run_dir("playtest_telemetry_scene")
var _main: Node
var _hook: Node
var _clock: SimClock
var _sim: PassengerSim
var _mode: BuildMode


func before() -> void:
	_main = load(MAIN).instantiate()
	_clock = _main.get_node("SimClock")
	_clock.seed_rng(11)
	_sim = _main.get_node("PassengerSim")
	_mode = _main.get_node("BuildMode")
	add_child(_main)
	_clock.set_paused(true)
	_hook = HOOK.new()
	_hook.configure(true, _dir)
	add_child(_hook)
	assert_bool(_hook.attach(_main)).is_true()


func after() -> void:
	DemoMode.clear_override()
	_hook.detach()
	_hook.free()
	_main.free()
	if DirAccess.dir_exists_absolute(_dir):
		for name in DirAccess.get_files_at(_dir):
			DirAccess.remove_absolute("%s/%s" % [_dir, name])
		DirAccess.remove_absolute(_dir)


func test_snapshot_includes_all_new_and_legacy_fields_json_safe() -> void:
	var snap: Dictionary = _hook.snapshot(5)
	for key in [
		"enabled",
		"attached",
		"session",
		"log_path",
		"input_log_path",
		"seed",
		"tick",
		"day",
		"clock_text",
		"day_tick",
		"paused",
		"speed",
		"flight_state",
		"flights",
		"passengers",
		"stuck",
		"grid",
		"events",
		"event_total",
		"event_counts",
		"anomalies",
		"errors",
		"input_events",
		"debug_batch_seed",
		"staff",
		"money",
		"bags",
		"rating",
		"demo",
		"unlocks",
		"incidents",
		"goals",
		"visits",
		"perf",
	]:
		assert_bool(snap.has(key)).override_failure_message("missing key %s" % key).is_true()
	assert_int(int(snap["day"])).is_equal(0)
	assert_str(String(snap["clock_text"])).is_equal("06:00")
	assert_bool((snap["rating"] as Dictionary).has("stars")).is_true()
	assert_bool((snap["rating"] as Dictionary).has("half_stars")).is_true()
	assert_bool((snap["demo"] as Dictionary).has("active")).is_true()
	assert_int(int(snap["unlocks"]["tier"])).is_equal(1)
	assert_bool((snap["incidents"] as Dictionary).has("enabled")).is_true()
	assert_int((snap["goals"]["active"] as Array).size()).is_greater(0)
	assert_bool((snap["visits"]["venues"] as Dictionary).has("cafe")).is_true()
	assert_bool((snap["perf"] as Dictionary).has("p95_ms")).is_true()

	var text := JSON.stringify(snap)
	var back: Variant = JSON.parse_string(text)
	assert_bool(back is Dictionary).is_true()


func test_snapshot_tracks_live_progression_incidents_and_demo_mode() -> void:
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	var prev_unlock_all := unlocks.is_unlock_all()
	unlocks.set_unlock_all(true)
	assert_bool(_hook.force_incidents("spill")).is_true()
	var full_snap: Dictionary = _hook.snapshot()
	assert_bool(full_snap["demo"]["active"]).is_false()
	assert_int(int(full_snap["unlocks"]["tier"])).is_equal(BuildUnlocks.TIERS.size())
	assert_bool(full_snap["incidents"]["enabled"]).is_true()
	assert_str(full_snap["incidents"]["forced_kind"]).is_equal("spill")

	DemoMode.set_override_for_test(true)
	var demo_snap: Dictionary = _hook.snapshot()
	DemoMode.clear_override()
	unlocks.set_unlock_all(prev_unlock_all)

	assert_bool(demo_snap["demo"]["active"]).is_true()
	assert_int(int(demo_snap["demo"]["max_playable_tier"])).is_equal(DemoMode.MAX_PLAYABLE_TIER)
	assert_bool(demo_snap["unlocks"]["unlock_all"]).is_false()


func test_passenger_stage_logs_service_id_and_room_type_for_visit() -> void:
	(_main.get_node("PassengerHud") as PassengerHud).press_starter_terminal()
	var room_rect := Rect2i(
		ReferenceTerminal.ENTRANCE_CELL.x + SITE.starter_offset.x + 1,
		ReferenceTerminal.ENTRANCE_CELL.y + SITE.starter_offset.y - 4,
		3,
		3
	)
	var res := _mode.grid.apply(BuildEdit.place_room(room_rect, &"cafe"))
	assert_bool(res.ok).is_true()
	var p := Passenger.new()
	p.id = 9001
	p.flight_id = FlightSim.DEFAULT_ID
	p.at = room_rect.position
	_sim._passengers.append(p)
	_sim._by_id[p.id] = p
	var visit := CafeVisit.new()
	visit.passenger = p.id
	visit.venue = &"cafe"
	visit.room = res.room_id
	_sim.cafes._visits[p.id] = visit
	_sim._set_stage(p, Passenger.Stage.CAFE_WALK)
	_sim.cafes.paid.emit(p.id, res.room_id, 15)
	_sim.cafes._visits.erase(p.id)
	_sim._passengers.erase(p)
	_sim._by_id.erase(p.id)

	var stage_events: Array = _hook.events_since(0).filter(
		func(e: Dictionary) -> bool:
			return e["type"] == "passenger_stage" and int(e["data"]["id"]) == 9001
	)
	assert_int(stage_events.size()).is_equal(1)
	var data: Dictionary = stage_events[0]["data"]
	assert_str(data["service_id"]).is_equal("cafe")
	assert_str(data["room_type"]).is_equal("cafe")
	assert_int(int(data["room_id"])).is_equal(res.room_id)
	assert_int(_hook.visit_funnel()["venues"]["cafe"]["completed"]).is_equal(1)


func test_detach_disconnects_telemetry_signals() -> void:
	_hook.detach()
	assert_bool(_sim.arrival_spawned.is_connected(_hook._on_arrival_spawned)).is_false()
	assert_bool(_sim.arrival_finished.is_connected(_hook._on_arrival_finished)).is_false()
	assert_bool(_sim.cafes.paid.is_connected(_hook._on_cafe_paid)).is_false()
	assert_bool(_sim.shops.paid.is_connected(_hook._on_shop_paid)).is_false()
	assert_bool(_sim.info_desks.helped.is_connected(_hook._on_info_helped)).is_false()
	assert_bool(_hook.attach(_main)).is_true()
	assert_bool(_sim.cafes.paid.is_connected(_hook._on_cafe_paid)).is_true()
