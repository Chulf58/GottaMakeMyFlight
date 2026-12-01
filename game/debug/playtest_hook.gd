# gdlint:disable = max-public-methods
# PlaytestHook is the autoload dev API read by run_script and gdUnit4 tests,
# so its public surface exceeds 20 methods.
extends Node
## The PlaytestHook autoload: a dev-only window into the running game for an
## AI playtester. It is on only in a debug build that opted in: the --playtest
## user argument (after `--`), GMMF_PLAYTEST=1 in the environment (how a Godot
## MCP run_project launch opts in, since run_project passes no arguments) or
## the debug/playtest/enabled project setting. Otherwise, and always in a
## release build, it is inert: no file, no signal, no per-frame work.
##
## When the current scene has a SimClock, FlightSim, PassengerSim and
## BuildMode as children (main.tscn), the hook attaches to it, each attach a
## new session, and
##   - writes every event to user://playtest/<session>.jsonl (PlaytestLog) and
##     keeps the last ones in memory: build_edit, build_refused, passenger_stage,
##     passenger_stuck, passenger_made, passenger_missed, flight_state, anomaly,
##     error, staff_hired, bag_loaded, bag_missed, wages_charged, wages_paid
##     (the last four only when the scene has a BaggageSim or a Settlement),
##     plus session lines (start with the world seed, capped, end);
##   - records what a replay needs of the mouse and keys to
##     user://playtest/<session>.input.jsonl: buttons, positions, modifiers,
##     mouse moves at most every MOTION_INTERVAL_MS, and only the keys the game
##     reads (its input actions and the HUD's raw keys), never typed text;
##   - stops writing a file at max_file_bytes with one notice, and keeps the
##     newest KEEP_SESSIONS sessions in the folder;
##   - every CHECK_INTERVAL_S of real time checks for anomalies (PlaytestAnomalies):
##     stuck_too_long, no_route, off_grid, view_drift, view_missing, frame_time;
##   - answers snapshot() and events_since() for the Godot MCP's run_script.
## --playtest-seed=<n> seeds the scene's SimClock before anything draws from
## it, so a logged seed can be played again. --playtest-incidents turns the
## scene's incidents on (a playtest runs no new-game dialog, so they start off),
## and --playtest-incidents=<kind> also makes every roll that kind
## (IncidentDirector.forced_kind); force_incidents() does the same from the
## Godot MCP's run_script. Both do nothing while the hook is off.

const SETTING := "debug/playtest/enabled"
const ARG := "--playtest"
const SEED_ARG := "--playtest-seed="
const INCIDENTS_ARG := "--playtest-incidents"
const ENV := "GMMF_PLAYTEST"
const LOG_DIR := "user://playtest"
const KEEP_SESSIONS := 10
const MOTION_INTERVAL_MS := 50
## Keys the HUD reads by physical keycode rather than through an input action.
const HUD_KEYS: Array[Key] = [KEY_SPACE, KEY_1, KEY_2, KEY_3]
const EVENT_TYPES: Array[String] = [
	"session",
	"build_edit",
	"build_refused",
	"passenger_stage",
	"passenger_stuck",
	"passenger_made",
	"passenger_missed",
	"flight_state",
	"anomaly",
	"error",
	"staff_hired",
]
## Events a short scripted session need not produce, so the scene test does not
## demand them; test_playtest_hook_money_events covers each.
const OPTIONAL_EVENT_TYPES: Array[String] = [
	"bag_loaded",
	"bag_missed",
	"wages_charged",
	"wages_paid",
]
## hire_staff() / fire_staff() role names.
const STAFF_ROLES := {
	"checkin": StaffMember.Role.CHECKIN,
	"security": StaffMember.Role.SECURITY,
	"gate": StaffMember.Role.GATE,
	"shop": StaffMember.Role.SHOP,
	"cleaner": StaffMember.Role.CLEANER,
	"ramp": StaffMember.Role.RAMP,
}
const CHECK_INTERVAL_S := 0.5
## A passenger stuck this long in sim seconds is an anomaly.
const STUCK_LIMIT_S := 10.0
## A passenger node this far from its sim position is an anomaly. A node sits
## between its last two tick positions, at most one step (0.18 m) apart.
const VIEW_DRIFT_M := 1.5
## An object node this far from its footprint centre is an anomaly.
const OBJECT_DRIFT_M := 0.5
## A rolling average frame time over this is an anomaly (under 20 fps).
const FRAME_MS_LIMIT := 50.0
const FRAME_WINDOW := 30

static var _sessions_opened := 0

var enabled := false
## Attach to the current scene on its own. Tests call configure() and attach().
var auto_attach := true
var log_dir := LOG_DIR
## The current session's file name stem, new at every attach.
var session := ""
var stuck_limit_s := STUCK_LIMIT_S
var frame_ms_limit := FRAME_MS_LIMIT
## The size cap of each file of a session.
var max_file_bytes := PlaytestJsonl.DEFAULT_MAX_BYTES
var world_seed := 0

var clock: SimClock
var flights: FlightSim
var passengers: PassengerSim
var views: PassengerViews
var build_mode: BuildMode
var grid: BuildGrid
## Optional parts: null in a scene without them, and their events are not logged.
var baggage: BaggageSim
var settlement: Settlement
var finances: Finances
var rating: AirportRating
var unlocks: BuildUnlocks
var incidents_director: IncidentDirector
var goals: AirportGoals

var _configured := false
var _scene: Node
## The instance id of the last current scene tried, so each is tried once.
var _tried_scene_id := 0
var _log := PlaytestLog.new()
var _anomalies := PlaytestAnomalies.new()
var _errors := PlaytestErrorLogger.new()
var _telemetry := PlaytestTelemetry.new()
var _logger_added := false
## "file:line:message" -> the error with a "count" of how often it came.
var _error_counts: Dictionary = {}
## Passenger id -> {"reason": Passenger.Stuck, "since": tick}.
var _stuck: Dictionary = {}
var _input_log := PlaytestJsonl.new()
var _input_count := 0
## The latest mouse move not yet written, its relative motion summed, or {}.
var _pending_motion: Dictionary = {}
var _last_motion_ms := -MOTION_INTERVAL_MS
var _since_check := 0.0
var _frame_ms := PackedFloat32Array()
var _prev_tracked_pax: Dictionary = {}


static func wants_enabled(
	debug_build: bool, user_args: PackedStringArray, setting: bool, env_value: String
) -> bool:
	return debug_build and (setting or user_args.has(ARG) or env_value == "1")


## The seed given with --playtest-seed=<n>, or null.
static func seed_arg(user_args: PackedStringArray) -> Variant:
	for arg in user_args:
		if arg.begins_with(SEED_ARG) and arg.substr(SEED_ARG.length()).is_valid_int():
			return arg.substr(SEED_ARG.length()).to_int()
	return null


## The incident switch: null without --playtest-incidents, "" with it bare,
## the kind given after "=" otherwise.
static func incidents_arg(user_args: PackedStringArray) -> Variant:
	for arg in user_args:
		if arg == INCIDENTS_ARG:
			return ""
		if arg.begins_with(INCIDENTS_ARG + "="):
			return arg.substr(INCIDENTS_ARG.length() + 1)
	return null


## The user arguments a session records: the playtest ones only.
static func recorded_args(user_args: PackedStringArray) -> Array[String]:
	var out: Array[String] = []
	for arg in user_args:
		if arg == ARG or arg.begins_with(SEED_ARG) or arg.begins_with(INCIDENTS_ARG):
			out.append(arg)
	return out


## Sets the switch by hand instead of from the build, arguments, environment
## and setting. Call before the node enters the tree.
func configure(on: bool, dir := LOG_DIR, attach_automatically := false) -> void:
	_configured = true
	enabled = on
	log_dir = dir
	auto_attach = attach_automatically


func _ready() -> void:
	# After every default-priority node, so the views are drawn for this frame
	# before they are compared with the sim.
	process_priority = 1000
	if not _configured:
		enabled = wants_enabled(
			OS.is_debug_build(),
			OS.get_cmdline_user_args(),
			ProjectSettings.get_setting(SETTING, false),
			OS.get_environment(ENV)
		)
	set_process(enabled)
	set_process_input(enabled)
	if enabled and auto_attach:
		get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	detach()


func _process(delta: float) -> void:
	if auto_attach and _scene == null:
		var current := get_tree().current_scene
		if current != null and current.get_instance_id() != _tried_scene_id:
			_tried_scene_id = current.get_instance_id()
			attach(current)
	if _scene == null:
		return
	var frame_ms := delta * 1000.0
	_frame_ms.append(frame_ms)
	if _frame_ms.size() > FRAME_WINDOW:
		_frame_ms.remove_at(0)
	_telemetry.record_frame_ms(frame_ms)
	_sample_motion(delta)
	_drain_errors()
	_since_check += delta
	if _since_check >= CHECK_INTERVAL_S:
		_since_check = 0.0
		run_checks()


func _input(event: InputEvent) -> void:
	if _scene == null:
		return
	var now := Time.get_ticks_msec()
	if event is InputEventMouseMotion:
		_take_motion(event as InputEventMouseMotion, now)
		return
	var line: Dictionary
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		line = _input_line(button, "button", now)
		line["button"] = button.button_index
		line["pressed"] = button.pressed
		line["double_click"] = button.double_click
	elif event is InputEventKey:
		var key := event as InputEventKey
		var actions := _game_actions(key)
		if actions.is_empty() and not HUD_KEYS.has(key.physical_keycode):
			return
		line = _input_line(key, "key", now)
		line["actions"] = actions
		line["physical_keycode"] = key.physical_keycode
		line["pressed"] = key.pressed
		line["echo"] = key.echo
	else:
		return
	_flush_motion()
	_write_input(line)


## Attaches to a scene with a SimClock, FlightSim, PassengerSim and BuildMode
## among its children, starts a new session (its own files, events, anomalies
## and stuck list) and starts logging. Returns false when the hook is off, the
## scene lacks a part, or a file cannot be opened.
func attach(scene: Node) -> bool:
	if not enabled:
		return false
	detach()
	if not _find_parts(scene):
		return false
	_reset_session()
	PlaytestJsonl.prune_sessions(log_dir, KEEP_SESSIONS - 1)
	session = _new_session_name()
	_log.max_bytes = max_file_bytes
	if not _log.open("%s/%s.jsonl" % [log_dir, session]):
		return false
	_input_log.max_bytes = max_file_bytes
	if not _input_log.open("%s/%s.input.jsonl" % [log_dir, session]):
		_log.close()
		return false
	_scene = scene
	world_seed = clock.rng.seed
	grid.edit_applied.connect(_on_edit_applied)
	grid.edit_refused.connect(_on_edit_refused)
	clock.ticked.connect(_on_ticked)
	flights.state_changed.connect(_on_flight_state)
	passengers.passenger_spawned.connect(_on_spawned)
	passengers.stage_changed.connect(_on_stage)
	passengers.outcome.connect(_on_outcome)
	for pair in _optional_bindings():
		(pair[0] as Signal).connect(pair[1])
	scene.tree_exiting.connect(detach)
	OS.add_logger(_errors)
	_logger_added = true
	var start := {
		"state": "start",
		"seed": str(world_seed),
		"scene": scene.scene_file_path,
		"log_path": _log.path,
		"input_path": _input_log.path,
		"args": recorded_args(OS.get_cmdline_user_args()),
	}
	_log.add(clock.tick, "session", start)
	_log.flush()
	print("PLAYTEST log=%s input=%s seed=%d" % [_log.path, _input_log.path, world_seed])
	return true


## Stops logging, closes the files and lets go of the scene.
func detach() -> void:
	if _scene == null:
		return
	_flush_motion()
	_log.add(clock.tick, "session", {"state": "end", "events": _log.total()})
	var bindings := [
		[grid.edit_applied, _on_edit_applied],
		[grid.edit_refused, _on_edit_refused],
		[clock.ticked, _on_ticked],
		[flights.state_changed, _on_flight_state],
		[passengers.passenger_spawned, _on_spawned],
		[passengers.stage_changed, _on_stage],
		[passengers.outcome, _on_outcome],
		[_scene.tree_exiting, detach],
	]
	bindings.append_array(_optional_bindings())
	for pair in bindings:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])
	if _logger_added:
		OS.remove_logger(_errors)
		_logger_added = false
	_log.close()
	_input_log.close()
	_scene = null


func is_attached() -> bool:
	return _scene != null


func log_path() -> String:
	return _log.path


func input_log_path() -> String:
	return _input_log.path


## Event count by type so far.
func event_counts() -> Dictionary:
	return _log.counts()


## The events still in memory from index `index` on (each has its "i").
func events_since(index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in _log.since(index):
		out.append(event.duplicate(true))
	return out


## The state an AI playtester reads: tick, flights, passenger counts by stage,
## the stuck list, a grid summary, the last `event_count` events, the open
## anomalies and the errors caught. JSON-safe. When the hook is off or has no
## scene, only "enabled" and "attached".
func snapshot(event_count := 20) -> Dictionary:
	if _scene == null:
		return {"enabled": enabled, "attached": false}
	_drain_errors()
	var flight_list := PlaytestState.flights_summary(flights)
	var events: Array[Dictionary] = []
	for event in _log.last(event_count):
		events.append(event.duplicate(true))
	var clock_info := PlaytestState.clock_summary(clock)
	return {
		"enabled": enabled,
		"attached": true,
		"session": session,
		"log_path": _log.path,
		"input_log_path": _input_log.path,
		"seed": str(world_seed),
		"tick": clock.tick,
		"day": clock_info["day"],
		"clock_text": clock_info["clock_text"],
		"day_tick": clock_info["day_tick"],
		"paused": clock.paused,
		"speed": clock.speed,
		"flight_state": flight_list[0]["state"] if not flight_list.is_empty() else "",
		"flights": flight_list,
		"passengers": PlaytestState.passenger_summary(passengers),
		"stuck": stuck_list(),
		"grid": PlaytestState.grid_summary(grid),
		"events": events,
		"event_total": _log.total(),
		"event_counts": _log.counts(),
		"anomalies": _anomalies.open(),
		"errors": _error_counts.values(),
		"input_events": _input_count,
		"debug_batch_seed": passengers.last_batch_seed,
		"staff": _staff_summary(),
		"money": PlaytestState.money_summary(finances, settlement),
		"bags": PlaytestState.bag_summary(baggage),
		"rating": PlaytestState.rating_summary(rating),
		"demo": PlaytestState.demo_summary(clock),
		"unlocks": PlaytestState.unlocks_summary(unlocks),
		"incidents": PlaytestState.incidents_summary(incidents_director),
		"goals": PlaytestState.goals_summary(goals),
		"visits": _telemetry.visit_funnel(),
		"perf": _telemetry.perf_summary(),
	}


## Hires one member of `role` as the staff panel's Hire button does, so a
## playtest can staff the airport. Returns the member id, or 0 with an error
## when the hook has no scene, the scene has no StaffSim or the role is unknown.
func hire_staff(role: String) -> int:
	if _scene == null or passengers.staff == null:
		push_error("PlaytestHook.hire_staff: no attached scene with a StaffSim")
		return 0
	if not STAFF_ROLES.has(role):
		push_error("PlaytestHook.hire_staff: unknown role '%s'" % role)
		return 0
	return passengers.staff.hire(STAFF_ROLES[role])


## Fires one member of `role` as the staff panel's Fire button does. Returns
## false with an error when unattached, missing StaffSim, or unknown role.
func fire_staff(role: String) -> bool:
	if _scene == null or passengers.staff == null:
		push_error("PlaytestHook.fire_staff: no attached scene with a StaffSim")
		return false
	if not STAFF_ROLES.has(role):
		push_error("PlaytestHook.fire_staff: unknown role '%s'" % role)
		return false
	return passengers.staff.fire(STAFF_ROLES[role])


## Per-venue visit funnel, security outcomes, and arrivals outcomes.
func visit_funnel() -> Dictionary:
	return _telemetry.visit_funnel()


## Bounded frame-time statistics: fps, avg_ms, p95_ms, max_ms, spikes_33ms,
## spikes_50ms, samples, and motion (camera and passenger smoothness).
func perf_summary() -> Dictionary:
	return _telemetry.perf_summary()


## Clears the collected frame-time and motion benchmark samples.
func reset_perf() -> void:
	_telemetry.reset_perf()
	_prev_tracked_pax.clear()


## snapshot() as a JSON string, for a caller that wants text.
func snapshot_json(event_count := 20) -> String:
	return JSON.stringify(snapshot(event_count))


## The passengers stuck now, by id: reason, stage, cell, since which tick and
## for how many sim seconds.
func stuck_list() -> Array[Dictionary]:
	var ids := _stuck.keys()
	ids.sort()
	var out: Array[Dictionary] = []
	for id in ids:
		var p := passengers.get_passenger(id)
		if p == null:
			continue
		var since: int = _stuck[id]["since"]
		var entry := {
			"id": id,
			"reason": PlaytestState.enum_name(Passenger.Stuck.keys(), p.stuck),
			"stage": PlaytestState.enum_name(Passenger.Stage.keys(), p.stage),
			"cell": PlaytestState.cell(p.at),
			"since_tick": since,
			"seconds": (clock.tick - since) / float(SimClock.TICK_RATE),
		}
		out.append(entry)
	return out


## The open anomalies.
func anomalies() -> Array[Dictionary]:
	return _anomalies.open()


## Runs every anomaly check now and logs what was raised or cleared. _process
## calls it every CHECK_INTERVAL_S.
func run_checks() -> void:
	if _scene == null:
		return
	_drain_errors()
	var found := {}
	_check_passengers(found)
	_check_objects(found)
	_check_frame(found)
	var change := _anomalies.update(found, clock.tick)
	for record in change["raised"]:
		record["state"] = "raised"
		_log.add(clock.tick, "anomaly", record)
	for record in change["cleared"]:
		record["state"] = "cleared"
		_log.add(clock.tick, "anomaly", record)
	_log.flush()
	_flush_motion()
	_input_log.flush()


## Hired and on-duty counts by role name; empty without a StaffSim.
func _staff_summary() -> Dictionary:
	var out := {}
	if passengers.staff == null:
		return out
	for role_name in STAFF_ROLES:
		var role: StaffMember.Role = STAFF_ROLES[role_name]
		out[role_name] = {
			"hired": passengers.staff.count(role),
			"on_duty": passengers.staff.on_duty_count(role),
		}
	return out


func _find_parts(scene: Node) -> bool:
	clock = null
	flights = null
	passengers = null
	views = null
	build_mode = null
	baggage = null
	settlement = null
	finances = null
	rating = null
	unlocks = null
	incidents_director = null
	goals = null
	for child in scene.get_children():
		if child is SimClock:
			clock = child
		elif child is FlightSim:
			flights = child
		elif child is PassengerSim:
			passengers = child
		elif child is PassengerViews:
			views = child
		elif child is BuildMode:
			build_mode = child
		elif child is BaggageSim:
			baggage = child
		elif child is Settlement:
			settlement = child
		elif child is Finances:
			finances = child
		elif child is AirportRating:
			rating = child
		elif child is BuildUnlocks:
			unlocks = child
		elif child is IncidentDirector:
			incidents_director = child
		elif child is AirportGoals:
			goals = child
	grid = build_mode.grid if build_mode != null else null
	return clock != null and flights != null and passengers != null and grid != null


func _new_session_name() -> String:
	var stamp := Time.get_datetime_string_from_system(false, true)
	stamp = stamp.replace("-", "").replace(":", "").replace(" ", "-")
	_sessions_opened += 1
	var name := "%s-%d" % [stamp, OS.get_process_id()]
	if _sessions_opened > 1:
		name += "-%d" % _sessions_opened
	return name


## Turns the attached scene's incidents on and, with a `kind`, makes every roll
## that kind. False (with an error) when the hook is off, no scene is attached,
## the scene has no IncidentDirector or the kind is unknown.
func force_incidents(kind := "") -> bool:
	if not enabled or _scene == null:
		push_error("PlaytestHook.force_incidents: the hook is off or attached to no scene")
		return false
	var director := _scene.get_node_or_null("IncidentDirector") as IncidentDirector
	if director == null:
		push_error("PlaytestHook.force_incidents: the scene has no IncidentDirector")
		return false
	return force_on(director, kind)


static func force_on(director: IncidentDirector, kind: String) -> bool:
	if kind != "" and not IncidentCatalogue.kinds().has(kind):
		push_error("PlaytestHook: unknown incident kind '%s'" % kind)
		return false
	director.set_enabled(true)
	director.forced_kind = kind
	print("PLAYTEST incidents on, forced kind '%s'" % kind)
	return true


func _on_node_added(node: Node) -> void:
	if node.get_parent() == null or node.get_parent().get_parent() != get_tree().root:
		return
	if node is IncidentDirector:
		var forced: Variant = incidents_arg(OS.get_cmdline_user_args())
		if forced != null:
			force_on(node as IncidentDirector, forced)
		return
	if not node is SimClock:
		return
	var given: Variant = seed_arg(OS.get_cmdline_user_args())
	if given != null:
		(node as SimClock).seed_rng(given)
		print("PLAYTEST seeded SimClock with %d" % given)


func _on_edit_applied(edit: BuildEdit, result: BuildResult) -> void:
	var data := PlaytestState.edit_data(edit)
	data["object_id"] = result.object_id
	data["room_id"] = result.room_id
	_log.add(clock.tick, "build_edit", data)


func _on_edit_refused(edit: BuildEdit, result: BuildResult) -> void:
	var data := PlaytestState.edit_data(edit)
	data["reason"] = PlaytestState.enum_name(BuildResult.Reason.keys(), result.reason)
	data["reason_text"] = result.reason_text()
	data["blocking_object_id"] = result.blocking_object_id
	_log.add(clock.tick, "build_refused", data)


## The [signal, handler] pairs of the optional parts that are present.
func _optional_bindings() -> Array:
	var pairs := [
		[passengers.arrival_spawned, _on_arrival_spawned],
		[passengers.arrival_finished, _on_arrival_finished],
		[passengers.cafes.paid, _on_cafe_paid],
		[passengers.shops.paid, _on_shop_paid],
		[passengers.info_desks.helped, _on_info_helped],
	]
	if passengers.staff != null:
		pairs.append([passengers.staff.hired, _on_staff_hired])
	if baggage != null:
		pairs.append([baggage.bag_settled, _on_bag_settled])
		pairs.append([baggage.inbound_bag_claimed, _on_inbound_bag_claimed])
		pairs.append([baggage.inbound_bag_lost, _on_inbound_bag_lost])
	if settlement != null:
		pairs.append([settlement.wages_charged, _on_wages_charged])
		pairs.append([settlement.wages_paid, _on_wages_paid])
	return pairs


func _on_staff_hired(id: int, role: StaffMember.Role) -> void:
	var data := {"id": id, "role": PlaytestState.enum_name(StaffMember.Role.keys(), role)}
	_log.add(clock.tick, "staff_hired", data)


func _on_bag_settled(bag_id: int, passenger_id: int, flight_id: String, loaded: bool) -> void:
	var data := {"bag": bag_id, "passenger": passenger_id, "flight": flight_id}
	_log.add(clock.tick, "bag_loaded" if loaded else "bag_missed", data)


func _on_wages_charged(day: int, paid: int, owed: int) -> void:
	_log.add(clock.tick, "wages_charged", {"day": day, "paid": paid, "owed": owed})


func _on_wages_paid(amount: int, owed: int) -> void:
	_log.add(clock.tick, "wages_paid", {"amount": amount, "owed": owed})


func _on_ticked(_tick: int) -> void:
	_telemetry.on_tick(passengers, clock.tick)
	_poll_stuck()


func _on_flight_state(flight_id: String, new_state: int) -> void:
	var state := PlaytestState.enum_name(FlightSim.State.keys(), new_state)
	_log.add(clock.tick, "flight_state", {"flight": flight_id, "state": state})


func _on_spawned(id: int) -> void:
	_log_stage(passengers.get_passenger(id))


func _on_stage(id: int, _stage: Passenger.Stage) -> void:
	var p := passengers.get_passenger(id)
	_telemetry.on_stage_changed(passengers, p, clock.tick)
	_log_stage(p)


func _on_arrival_spawned(id: int) -> void:
	_telemetry.on_arrival_spawned(passengers.get_passenger(id))


func _on_arrival_finished(id: int) -> void:
	_telemetry.on_arrival_finished(passengers, passengers.get_passenger(id), clock.tick)


func _on_cafe_paid(passenger_id: int, _room_id: int, _amount: int) -> void:
	_telemetry.on_cafe_paid(passengers, passenger_id)


func _on_shop_paid(passenger_id: int, _room_id: int, _amount: int) -> void:
	_telemetry.on_shop_paid(passengers, passenger_id)


func _on_info_helped(passenger_id: int, _desk: int) -> void:
	_telemetry.on_info_helped(passenger_id)


func _on_inbound_bag_claimed(_bag_id: int, passenger_id: int, _flight_id: String) -> void:
	_telemetry.on_inbound_bag_claimed(passenger_id)


func _on_inbound_bag_lost(_bag_id: int, passenger_id: int, _flight_id: String) -> void:
	_telemetry.on_inbound_bag_lost(passenger_id)


func _on_outcome(id: int, made: bool) -> void:
	var p := passengers.get_passenger(id)
	var data := {"id": id, "flight": p.flight_id, "mood": p.mood, "spawn_tick": p.spawn_tick}
	_log.add(clock.tick, "passenger_made" if made else "passenger_missed", data)


func _log_stage(p: Passenger) -> void:
	var data := {
		"id": p.id,
		"flight": p.flight_id,
		"stage": PlaytestState.enum_name(Passenger.Stage.keys(), p.stage),
		"cell": PlaytestState.cell(p.at),
	}
	var visit := _telemetry.visit_context(passengers, p)
	for key in visit:
		data[key] = visit[key]
	_log.add(clock.tick, "passenger_stage", data)


## Logs each change of a passenger's stuck reason. Runs after PassengerSim on
## every tick, because the hook connects to the clock after it.
func _poll_stuck() -> void:
	for id in passengers.passenger_ids():
		var p := passengers.get_passenger(id)
		var now: int = Passenger.Stuck.NONE if p.is_done() else p.stuck
		var before: int = _stuck[id]["reason"] if _stuck.has(id) else Passenger.Stuck.NONE
		if now == before:
			continue
		var data := {
			"id": id,
			"reason": PlaytestState.enum_name(Passenger.Stuck.keys(), now),
			"stage": PlaytestState.enum_name(Passenger.Stage.keys(), p.stage),
			"cell": PlaytestState.cell(p.at),
		}
		if now == Passenger.Stuck.NONE:
			data["cleared"] = true
			data["seconds"] = (clock.tick - int(_stuck[id]["since"])) / float(SimClock.TICK_RATE)
			_stuck.erase(id)
		else:
			_stuck[id] = {"reason": now, "since": clock.tick}
		_log.add(clock.tick, "passenger_stuck", data)


func _check_passengers(found: Dictionary) -> void:
	for id in passengers.passenger_ids():
		var p := passengers.get_passenger(id)
		if p.is_done():
			continue
		var subject := "passenger:%d" % id
		var stage := PlaytestState.enum_name(Passenger.Stage.keys(), p.stage)
		var base := {"id": id, "stage": stage, "cell": PlaytestState.cell(p.at)}
		if _stuck.has(id):
			var seconds: float = (clock.tick - int(_stuck[id]["since"])) / float(SimClock.TICK_RATE)
			if seconds >= stuck_limit_s:
				var data := base.duplicate()
				data["reason"] = PlaytestState.enum_name(Passenger.Stuck.keys(), p.stuck)
				data["limit_s"] = stuck_limit_s
				_found(found, "stuck_too_long", subject, data)
		if p.stuck == Passenger.Stuck.NO_ROUTE:
			_found(found, "no_route", subject, base)
		if StageKinds.on_grid(p.stage) and not grid.in_bounds(p.at):
			_found(found, "off_grid", subject, base)
		var node: Node3D = views.node_for(id) if views != null else null
		if node != null and node.is_inside_tree():
			# Against where the views mean to draw it (a gate sitter sits on its
			# chair, a seat shift of a few cm off the sim's cell-based spot).
			var sim_at := passengers.world_position(p)
			var target := views.to_global(views.draw_position(p))
			var drift := node.global_position.distance_to(target)
			if drift > VIEW_DRIFT_M:
				var data := base.duplicate()
				data["drift_m"] = snappedf(drift, 0.01)
				data["view"] = PlaytestState.point(node.global_position)
				data["target"] = PlaytestState.point(target)
				data["sim"] = PlaytestState.point(sim_at)
				_found(found, "view_drift", subject, data)


func _check_objects(found: Dictionary) -> void:
	var view := build_mode.get_node_or_null("BuildView") as BuildView
	for object_id in grid.object_ids():
		var record := grid.get_object(object_id)
		var def := BuildCatalog.get_def(record["def"])
		var subject := "object:%d" % object_id
		var data := {
			"object_id": object_id,
			"def": String(record["def"]),
			"cell": PlaytestState.cell(record["anchor"])
		}
		var cells := def.footprint(record["anchor"], record["facing"])
		for at in cells:
			if not grid.in_bounds(at):
				_found(found, "off_grid", subject, data)
				break
		if view == null:
			continue
		var node := view.object_node(object_id)
		if node == null:
			_found(found, "view_missing", subject, data)
			continue
		var centre := (
			view.global_transform * BuildView.object_transform(grid, cells, record["facing"]).origin
		)
		var drift := node.global_position.distance_to(centre)
		if drift > OBJECT_DRIFT_M:
			var drifted := data.duplicate()
			drifted["drift_m"] = snappedf(drift, 0.01)
			_found(found, "view_drift", subject, drifted)


func _sample_motion(delta: float) -> void:
	var viewport := get_viewport()
	var cam := viewport.get_camera_3d() if viewport != null else null
	if is_instance_valid(cam) and cam.is_inside_tree():
		_telemetry.record_camera_pos(cam.global_position, delta)
	if not is_instance_valid(views) or not is_instance_valid(passengers):
		return
	var cap := PlaytestTelemetry.MAX_TRACKED_PAX
	var active_tracked := {}
	var grace_tracked := {}
	var active_new := {}
	var fallback := {}
	for id in passengers.passenger_ids():
		var p := passengers.get_passenger(id)
		if p == null or p.is_done():
			continue
		var node: Node3D = views.node_for(id)
		if not is_instance_valid(node) or not node.is_inside_tree() or not node.visible:
			continue
		var sim_moving := p.is_moving() or (p.walking_outside() and p.apron_mm < p.apron_total_mm())
		var view_moving := (
			views.tick_position(id, true).distance_squared_to(views.tick_position(id, false))
			> 0.000001
		)
		var moving := sim_moving or view_moving
		var pos := node.global_position
		if moving and _prev_tracked_pax.has(id):
			active_tracked[id] = pos
			if active_tracked.size() >= cap:
				break
		elif not moving and int(_prev_tracked_pax.get(id, 0)) > 0:
			grace_tracked[id] = pos
		elif moving and active_new.size() < cap:
			active_new[id] = pos
		elif fallback.size() < cap:
			fallback[id] = pos
	var sampled := {}
	var next_tracked := {}
	for bucket in [active_tracked, grace_tracked, active_new, fallback]:
		for id in bucket:
			if sampled.size() >= cap:
				break
			sampled[id] = bucket[id]
			if bucket == active_tracked or bucket == active_new:
				next_tracked[id] = 1
		if sampled.size() >= cap:
			break
	_prev_tracked_pax = next_tracked
	_telemetry.record_passenger_positions(sampled, delta)


func _check_frame(found: Dictionary) -> void:
	if _frame_ms.size() < FRAME_WINDOW:
		return
	var total := 0.0
	for ms in _frame_ms:
		total += ms
	var average := total / _frame_ms.size()
	if average > frame_ms_limit:
		var data := {
			"average_ms": snappedf(average, 0.1), "limit_ms": frame_ms_limit, "frames": FRAME_WINDOW
		}
		_found(found, "frame_time", "frame", data)


func _found(found: Dictionary, kind: String, subject: String, data: Dictionary) -> void:
	found[PlaytestAnomalies.key_of(kind, subject)] = {
		"kind": kind, "subject": subject, "detail": data
	}


func _drain_errors() -> void:
	for entry in _errors.drain():
		var key := "%s:%d:%s" % [entry["file"], entry["line"], entry["message"]]
		if _error_counts.has(key):
			_error_counts[key]["count"] += 1
			continue
		var kept: Dictionary = entry.duplicate()
		kept["count"] = 1
		kept["first_tick"] = clock.tick if clock != null else 0
		_error_counts[key] = kept
		_log.add(kept["first_tick"], "error", entry)
		_log.flush()


func _reset_session() -> void:
	_log = PlaytestLog.new()
	_anomalies = PlaytestAnomalies.new()
	_input_log = PlaytestJsonl.new()
	_error_counts.clear()
	_stuck.clear()
	_errors.drain()
	_input_count = 0
	_pending_motion = {}
	_last_motion_ms = -MOTION_INTERVAL_MS
	_since_check = 0.0
	_frame_ms.clear()
	_prev_tracked_pax.clear()
	_telemetry.reset()


## What every input line has: index, tick, frame, time, kind and the modifiers.
func _input_line(event: InputEventWithModifiers, kind: String, now: int) -> Dictionary:
	var line := {
		"i": 0,
		"tick": clock.tick,
		"frame": Engine.get_process_frames(),
		"ms": now,
		"type": kind,
		"mods": [event.shift_pressed, event.ctrl_pressed, event.alt_pressed, event.meta_pressed],
	}
	if event is InputEventMouse:
		var mouse := event as InputEventMouse
		line["position"] = [mouse.position.x, mouse.position.y]
		line["button_mask"] = mouse.button_mask
	return line


## Keeps a mouse move as the pending one, its relative motion added to the
## moves it replaces, and writes it once MOTION_INTERVAL_MS has passed since
## the last move written.
func _take_motion(motion: InputEventMouseMotion, now: int) -> void:
	var line := _input_line(motion, "motion", now)
	var relative := motion.relative
	if not _pending_motion.is_empty():
		relative += Vector2(_pending_motion["relative"][0], _pending_motion["relative"][1])
	line["relative"] = [relative.x, relative.y]
	_pending_motion = line
	if now - _last_motion_ms >= MOTION_INTERVAL_MS:
		_flush_motion()


## The game's own input actions (not the engine's ui_ ones) a key event is.
func _game_actions(key: InputEventKey) -> Array[String]:
	var out: Array[String] = []
	for action in InputMap.get_actions():
		if not String(action).begins_with("ui_") and key.is_action(action, true):
			out.append(String(action))
	return out


func _flush_motion() -> void:
	if _pending_motion.is_empty():
		return
	_last_motion_ms = _pending_motion["ms"]
	var line := _pending_motion
	_pending_motion = {}
	_write_input(line)


func _write_input(line: Dictionary) -> void:
	line["i"] = _input_count
	match _input_log.put(line):
		PlaytestJsonl.Put.WRITTEN:
			_input_count += 1
		PlaytestJsonl.Put.CAPPED_NOW:
			_input_log.put_notice({"type": "capped", "max_bytes": _input_log.max_bytes})
			var notice := {"state": "capped", "file": "input", "max_bytes": _input_log.max_bytes}
			_log.add(clock.tick, "session", notice)
