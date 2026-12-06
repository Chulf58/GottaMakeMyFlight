class_name HitchLogRecorder
extends Node
## Drives HitchLog for the main scene (decision hitchlog-lag-spike-telemetry-
## ships-under-game-telemetry-defa). Default ON in real gameplay; off in a
## script run unless log_dir is overridden away from the player's folder.
##
## Owns a frame-start hook (process_priority = -1000) that evaluates the
## previously snapshotted frame against the delta Godot just delivered (the
## prior frame's true CPU + GPU wall time) and starts the _process timer
## without wiping pre-_process input/GUI/physics spans or events. At
## process_priority = 999 this node snapshots the finished frame's accumulators
## and clears them for the next frame.

const REASON_WINDOW_CLOSE := "window_close"
const REASON_QUIT_MENU := "quit_menu"
const REASON_SWITCHED_OFF := "switched_off"
const REASON_LEFT_GAME := "left_game"

const BEGIN_PRIORITY := -1000
const END_PRIORITY := 999

@export var clock: SimClock
@export var flights: FlightSim
@export var passengers: PassengerSim
@export var baggage: BaggageSim
@export var staff: StaffSim
@export var build_mode: BuildMode
@export var incidents: IncidentDirector

var settings_path := HitchLog.SETTINGS_PATH
var log_dir := HitchLog.DIR

var _log: HitchLog
var _begin_hook: _FrameBeginHook
var _grid: BuildGrid
var _last_incident_roll_day := -1

var _snap_tick := 0
var _snap_epoch := 0
var _snap_speed := 1
var _snap_ff := false
var _snap_paused := false


func _ready() -> void:
	name = "HitchLogRecorder"
	process_priority = END_PRIORITY
	set_process(false)
	_begin_hook = _FrameBeginHook.new()
	_begin_hook.name = "HitchBeginHook"
	_begin_hook.process_priority = BEGIN_PRIORITY
	_begin_hook.set_process(false)
	add_child(_begin_hook)
	if HitchLog.is_enabled(settings_path) and not HitchLog.is_dir_shielded(log_dir):
		start()


func _exit_tree() -> void:
	stop(REASON_LEFT_GAME)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop(REASON_WINDOW_CLOSE)


func _process(_delta: float) -> void:
	if _log == null:
		return
	if clock != null:
		_snap_tick = clock.tick
		_snap_epoch = clock.epoch
		_snap_speed = clock.speed
		_snap_ff = clock.is_fast_forwarding()
		_snap_paused = clock.paused
	else:
		_snap_tick = 0
		_snap_epoch = 0
		_snap_speed = 1
		_snap_ff = false
		_snap_paused = false
	_log.snapshot_frame()


func _on_begin_process(delta: float) -> void:
	if _log == null:
		return
	if _log.has_pending:
		if delta * 1000.0 >= _log.threshold_ms:
			_log.evaluate_pending_frame(delta, _snap_frame_state(), _entity_counts())
		else:
			_log.evaluate_pending_frame(delta)
	_log.mark_process_start()


## The player's saved switch.
func is_enabled() -> bool:
	return HitchLog.is_enabled(settings_path)


func is_recording() -> bool:
	return _log != null


## The absolute path of the open file, or "".
func log_path() -> String:
	return _log.path if _log != null else ""


## Starts or stops the session now and saves the switch. False when the log
## cannot start (its file will not open): the saved switch stays as it was.
func set_enabled(on: bool) -> bool:
	if on:
		if HitchLog.is_dir_shielded(log_dir):
			HitchLog.save_enabled(true, settings_path)
			return true
		if _log == null and not start():
			return false
		HitchLog.save_enabled(true, settings_path)
		return true
	HitchLog.save_enabled(false, settings_path)
	stop(REASON_SWITCHED_OFF)
	return true


## Opens a session and connects event watchers. False when one is already open
## or the file cannot be opened (or log_dir is shielded in a script run).
func start() -> bool:
	if _log != null:
		return false
	var session := HitchLog.new()
	var start_data := {"version": ProjectSettings.get_setting("application/config/version", "")}
	if clock != null:
		start_data["seed"] = str(clock.rng.seed)
	if not session.open(log_dir, HitchLog.new_session_name(), start_data):
		return false
	_log = session
	_log.begin_frame()
	_connect_parts()
	set_process(true)
	if _begin_hook != null:
		_begin_hook.recorder = self
		_begin_hook.set_process(true)
	return true


## Flushes pending spikes, writes session_end with `reason`, and closes the file.
func stop(reason: String) -> void:
	if _log == null:
		return
	_disconnect_parts()
	set_process(false)
	if _begin_hook != null:
		_begin_hook.set_process(false)
		_begin_hook.recorder = null
	_log.end(reason)
	_log = null


func _connect_parts() -> void:
	if clock != null:
		clock.ticked.connect(_on_ticked)
	if incidents != null:
		_last_incident_roll_day = incidents.last_rolled_day()
	_grid = build_mode.grid if build_mode != null else null
	if _grid != null:
		_grid.edit_applied.connect(_on_edit_applied)


func _disconnect_parts() -> void:
	if is_instance_valid(clock) and clock.ticked.is_connected(_on_ticked):
		clock.ticked.disconnect(_on_ticked)
	if is_instance_valid(_grid) and _grid.edit_applied.is_connected(_on_edit_applied):
		_grid.edit_applied.disconnect(_on_edit_applied)
	_grid = null


func _on_ticked(tick: int) -> void:
	if clock != null and GameCalendar.tick_of_day(tick, clock.epoch) == 0:
		HitchLog.mark_event(HitchLog.Event.NEW_DAY)
	if incidents != null:
		var rolled := incidents.last_rolled_day()
		if rolled != _last_incident_roll_day:
			_last_incident_roll_day = rolled
			HitchLog.mark_event(HitchLog.Event.INCIDENT_ROLL)


func _on_edit_applied(_edit: BuildEdit, _result: BuildResult) -> void:
	HitchLog.mark_event(HitchLog.Event.BUILD_EDIT)


func _snap_frame_state() -> Dictionary:
	if clock == null:
		return {"tick": 0, "day": 0, "clock": "", "speed": 1, "ff": false, "paused": false}
	return {
		"tick": _snap_tick,
		"day": GameCalendar.day_of(_snap_tick, _snap_epoch),
		"clock": GameCalendar.clock_text(_snap_tick, _snap_epoch),
		"speed": _snap_speed,
		"ff": _snap_ff,
		"paused": _snap_paused,
	}


func _entity_counts() -> Dictionary:
	var pax_n := passengers.present_count() if passengers != null else 0
	var flights_n := flights.flight_ids().size() if flights != null else 0
	var bags_n := baggage.bags().size() if baggage != null else 0
	var staff_n := 0
	if staff != null:
		for role in StaffMember.Role.values():
			staff_n += staff.count(role)
	return {
		"pax": pax_n,
		"flights": flights_n,
		"bags": bags_n,
		"staff": staff_n,
	}


class _FrameBeginHook:
	extends Node
	var recorder: HitchLogRecorder

	func _process(delta: float) -> void:
		if recorder != null:
			recorder._on_begin_process(delta)
