class_name HitchLog
extends RefCounted
## Frame-hitch telemetry (decision hitchlog-lag-spike-telemetry-ships-under-game-
## telemetry-defa): default ON, toggleable in Esc -> Settings beside Quit log.
## Writes local-only JSONL lines to <dir>/hitchlog_<session>.jsonl ONLY when a
## frame exceeds threshold_ms (default 33 ms), with zero heap allocations on
## normal frames and bounded cooldown-batched flushing.
##
## No network code, and no raw mouse or key input: only subsystem timings, sim
## event tags, entity counts, and Godot performance monitors.

enum Span {
	SIM_TOTAL,
	FLIGHT_SIM,
	PAX_SIM,
	STAFF_SIM,
	BAGGAGE_SIM,
	OFFER_DESK,
	SAVE_GAME,
	PAX_VIEWS,
	STAFF_VIEWS,
	HUD,
	WEATHER_VIS,
	COUNT,
}

enum Event {
	NEW_DAY = 1 << 0,
	OFFER_DRAW = 1 << 1,
	CHARTER_CHECK = 1 << 2,
	AUTOSAVE = 1 << 3,
	MANUAL_SAVE = 1 << 4,
	BUILD_EDIT = 1 << 5,
	FLIGHT_STATE = 1 << 6,
	INCIDENT_ROLL = 1 << 7,
	QUIET_NIGHT_FF = 1 << 8,
}

const DIR := "user://telemetry"
const KEEP_SESSIONS := 10
const SETTINGS_PATH := HudFlagSetting.PATH
const SETTING_KEY := "hitch_log"
const WHO := "HitchLog"

const DEFAULT_THRESHOLD_MS := 33.0
const SEVERE_THRESHOLD_MS := 50.0
const CATASTROPHIC_THRESHOLD_MS := 250.0
const FLUSH_COOLDOWN_S := 2.0
const MAX_PENDING := 64
const RING_SIZE := 8
const PREV_MS_COUNT := 3
const _EMPTY_DICT := {}

const SPAN_NAMES: PackedStringArray = [
	"sim_total",
	"flight_sim",
	"pax_sim",
	"staff_sim",
	"baggage_sim",
	"offer_desk",
	"save_game",
	"pax_views",
	"staff_views",
	"hud",
	"weather_vis",
]

const EVENT_BITS := [
	Event.NEW_DAY,
	Event.OFFER_DRAW,
	Event.CHARTER_CHECK,
	Event.AUTOSAVE,
	Event.MANUAL_SAVE,
	Event.BUILD_EDIT,
	Event.FLIGHT_STATE,
	Event.INCIDENT_ROLL,
	Event.QUIET_NIGHT_FF,
]

const EVENT_NAMES: PackedStringArray = [
	"new_day",
	"offer_draw",
	"charter_check",
	"autosave",
	"manual_save",
	"build_edit",
	"flight_state",
	"incident_roll",
	"quiet_night_ff",
]

## The open session, or null while the log is off.
static var current: HitchLog
## The directory a script-driven run (-s / gdUnit4) never touches unless a test
## explicitly redirects it.
static var protected_dir := DIR

var threshold_ms := DEFAULT_THRESHOLD_MS
var severe_ms := SEVERE_THRESHOLD_MS
var catastrophic_ms := CATASTROPHIC_THRESHOLD_MS
var flush_cooldown_s := FLUSH_COOLDOWN_S
var max_pending := MAX_PENDING
var max_bytes := HitchLogFile.DEFAULT_MAX_BYTES
## The absolute path of the open file, or "".
var path := ""
## True while a snapshotted frame is waiting for the next frame's delta_s.
var has_pending := false

var _file := HitchLogFile.new()
var _next := 0
var _spike_count := 0
var _spans_usec := PackedInt64Array()
var _event_flags := 0
var _frame_steps := 0
var _frame_begin_usec := 0

var _snap_spans_usec := PackedInt64Array()
var _snap_event_flags := 0
var _snap_steps := 0
var _snap_process_usec := 0

var _ring_delta_ms := PackedFloat64Array()
var _ring_steps := PackedInt32Array()
var _ring_events := PackedInt32Array()
var _ring_head := 0
var _ring_count := 0

var _pending: Array[String] = []
var _since_flush_s := 0.0


func _init() -> void:
	_spans_usec.resize(Span.COUNT)
	_spans_usec.fill(0)
	_snap_spans_usec.resize(Span.COUNT)
	_snap_spans_usec.fill(0)
	_ring_delta_ms.resize(RING_SIZE)
	_ring_delta_ms.fill(0.0)
	_ring_steps.resize(RING_SIZE)
	_ring_steps.fill(0)
	_ring_events.resize(RING_SIZE)
	_ring_events.fill(0)


## Adds `usec` to a subsystem span for the current frame; no-op when inactive.
static func add_span(span: int, usec: int) -> void:
	if current != null and span >= 0 and span < Span.COUNT and usec > 0:
		current._spans_usec[span] += usec


## Marks an event bit for the current frame; no-op when inactive.
static func mark_event(event_bit: int) -> void:
	if current != null:
		current._event_flags |= event_bit


## Records how many sim steps ran on the current frame; no-op when inactive.
static func set_steps(steps: int) -> void:
	if current != null:
		current._frame_steps = steps


## True when `dir` is the protected default folder and this process is a script run.
static func is_dir_shielded(dir: String) -> bool:
	return dir == protected_dir and Hints.launched_by_script(OS.get_cmdline_args())


## Default ON in real gameplay; shielded script runs also see the default.
static func is_enabled(settings_path := SETTINGS_PATH) -> bool:
	return HudFlagSetting.load_flag(settings_path, SETTING_KEY, true, WHO)


static func save_enabled(on: bool, settings_path := SETTINGS_PATH) -> void:
	HudFlagSetting.save_flag(settings_path, SETTING_KEY, on, WHO)


## The log folder as an absolute path, for the Open log folder button.
static func folder(dir := DIR) -> String:
	return ProjectSettings.globalize_path(dir)


## A session file stem: the local time, then the process id.
static func new_session_name() -> String:
	var stamp := Time.get_datetime_string_from_system(false, true)
	stamp = stamp.replace("-", "").replace(":", "").replace(" ", "-")
	return "%s-%d" % [stamp, OS.get_process_id()]


## Closes any existing active session, opens <dir>/hitchlog_<session>.jsonl,
## prunes older hitchlog sessions once open succeeds, writes one session_start
## header line, and makes this the current session. Refuses to touch
## protected_dir during script runs.
func open(dir: String, session: String, start_data: Dictionary = _EMPTY_DICT) -> bool:
	if is_dir_shielded(dir):
		return false
	if current != null:
		current.end("replaced")
	_file.max_bytes = max_bytes
	var file_path := _free_path(dir, session)
	if not _file.open(file_path):
		return false
	HitchLogFile.prune_sessions(dir, KEEP_SESSIONS - 1, file_path.get_file())
	path = _file.path
	_next = 0
	_spike_count = 0
	_pending.clear()
	_since_flush_s = 0.0
	_ring_head = 0
	_ring_count = 0
	begin_frame()
	has_pending = false
	current = self
	var header := {
		"i": _next,
		"wall": snappedf(Time.get_unix_time_from_system(), 0.001),
		"type": "session_start",
		"threshold_ms": threshold_ms,
		"severe_ms": severe_ms,
	}
	for k in start_data:
		header[k] = start_data[k]
	_next += 1
	_file.put(header)
	_file.flush()
	return true


func is_open() -> bool:
	return _file.is_open()


func pending_count() -> int:
	return _pending.size()


func spike_count() -> int:
	return _spike_count


## Resets live per-frame accumulators and starts the _process timer.
func begin_frame() -> void:
	_spans_usec.fill(0)
	_event_flags = 0
	_frame_steps = 0
	_frame_begin_usec = Time.get_ticks_usec()


## Marks the start of _process without wiping pre-_process input/physics spans
## or events accumulated for the current frame.
func mark_process_start() -> void:
	_frame_begin_usec = Time.get_ticks_usec()


## Snapshots the finished frame's live accumulators at END_PRIORITY = 999 with
## zero heap allocations, then zeroes the live accumulators immediately so the
## next frame's input/GUI/physics phases accumulate cleanly.
func snapshot_frame() -> void:
	_snap_process_usec = Time.get_ticks_usec() - _frame_begin_usec if _frame_begin_usec > 0 else 0
	for s in Span.COUNT:
		_snap_spans_usec[s] = _spans_usec[s]
	_snap_event_flags = _event_flags
	_snap_steps = _frame_steps
	has_pending = true
	_spans_usec.fill(0)
	_event_flags = 0
	_frame_steps = 0
	_frame_begin_usec = 0


## Evaluates the previously snapshotted frame against `delta_s` (delivered at
## BEGIN_PRIORITY = -1000 of the next frame). Zero heap allocations when
## `delta_s * 1000.0 < threshold_ms`.
func evaluate_pending_frame(
	delta_s: float, state: Dictionary = _EMPTY_DICT, counts: Dictionary = _EMPTY_DICT
) -> bool:
	if not has_pending:
		return false
	has_pending = false
	var delta_ms := delta_s * 1000.0
	_since_flush_s += delta_s
	var is_spike := delta_ms >= threshold_ms
	if is_spike:
		var script_ms := float(_compute_script_usec()) / 1000.0
		_enqueue_spike(delta_ms, script_ms, state, counts)
	_push_ring(delta_ms, _snap_steps, _snap_event_flags)
	if (
		not _pending.is_empty()
		and (delta_ms >= catastrophic_ms or _since_flush_s >= flush_cooldown_s)
	):
		flush_pending()
	return is_spike


## Snapshots and immediately evaluates the current frame against `delta_s`
## (convenience entry point for unit tests without a frame-lagged recorder).
func end_frame(
	delta_s: float, state: Dictionary = _EMPTY_DICT, counts: Dictionary = _EMPTY_DICT
) -> bool:
	snapshot_frame()
	return evaluate_pending_frame(delta_s, state, counts)


## Returns the up to RING_SIZE recent frames from oldest to newest.
func recent_frames() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var start := (_ring_head - _ring_count + RING_SIZE) % RING_SIZE
	for offset in _ring_count:
		var idx := (start + offset) % RING_SIZE
		(
			out
			. append(
				{
					"delta_ms": snappedf(_ring_delta_ms[idx], 0.01),
					"steps": _ring_steps[idx],
					"events": _ring_events[idx],
				}
			)
		)
	return out


## Writes all queued spike lines to disk and flushes once.
func flush_pending() -> void:
	if not _file.is_open() or _file.capped or _file.failed:
		_pending.clear()
		_since_flush_s = 0.0
		return
	if _pending.is_empty():
		_since_flush_s = 0.0
		return
	for line in _pending:
		var res := _file.put_line(line)
		if res == HitchLogFile.Put.CAPPED_NOW:
			(
				_file
				. put_notice(
					{
						"i": _next,
						"wall": snappedf(Time.get_unix_time_from_system(), 0.001),
						"type": "log_capped",
						"max_bytes": max_bytes,
					}
				)
			)
			_next += 1
			break
		if res == HitchLogFile.Put.DROPPED or res == HitchLogFile.Put.FAILED:
			break
	_pending.clear()
	_since_flush_s = 0.0
	_file.flush()


## Flushes any queued spikes, writes session_end with `reason`, closes the file,
## and clears HitchLog.current when this was the current session.
func end(reason: String) -> void:
	if not _file.is_open():
		if current == self:
			current = null
		return
	flush_pending()
	(
		_file
		. put_tail(
			{
				"i": _next,
				"wall": snappedf(Time.get_unix_time_from_system(), 0.001),
				"type": "session_end",
				"reason": reason,
				"spikes": _spike_count,
			}
		)
	)
	_next += 1
	_file.close()
	if current == self:
		current = null


func _compute_script_usec() -> int:
	var leaf_usec := (
		_snap_spans_usec[Span.FLIGHT_SIM]
		+ _snap_spans_usec[Span.PAX_SIM]
		+ _snap_spans_usec[Span.STAFF_SIM]
		+ _snap_spans_usec[Span.BAGGAGE_SIM]
		+ _snap_spans_usec[Span.OFFER_DESK]
		+ _snap_spans_usec[Span.SAVE_GAME]
		+ _snap_spans_usec[Span.PAX_VIEWS]
		+ _snap_spans_usec[Span.STAFF_VIEWS]
		+ _snap_spans_usec[Span.HUD]
		+ _snap_spans_usec[Span.WEATHER_VIS]
	)
	return maxi(_snap_process_usec, maxi(_snap_spans_usec[Span.SIM_TOTAL], leaf_usec))


func _enqueue_spike(
	delta_ms: float, script_ms: float, state: Dictionary, counts: Dictionary
) -> void:
	if _file.capped or _file.failed:
		return
	var spans_ms := {}
	for s in Span.COUNT:
		var usec := _snap_spans_usec[s]
		if usec > 0:
			var ms := snappedf(float(usec) / 1000.0, 0.01)
			if ms > 0.0:
				spans_ms[SPAN_NAMES[s]] = ms
	var events: Array[String] = []
	for idx in EVENT_BITS.size():
		if (_snap_event_flags & EVENT_BITS[idx]) != 0:
			events.append(EVENT_NAMES[idx])
	var prev_ms: Array[float] = []
	var prev_take := mini(_ring_count, PREV_MS_COUNT)
	var prev_start := (_ring_head - prev_take + RING_SIZE) % RING_SIZE
	for offset in prev_take:
		prev_ms.append(snappedf(_ring_delta_ms[(prev_start + offset) % RING_SIZE], 0.01))
	var monitors := {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"mem_mb":
		snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0), 0.1),
	}
	var severity := "severe" if delta_ms >= severe_ms else "warn"
	var record := {
		"i": _next,
		"wall": snappedf(Time.get_unix_time_from_system(), 0.001),
		"type": "hitch",
		"severity": severity,
		"tick": int(state.get("tick", 0)),
		"day": int(state.get("day", 0)),
		"clock": str(state.get("clock", "")),
		"speed": int(state.get("speed", 1)),
		"ff": bool(state.get("ff", false)),
		"paused": bool(state.get("paused", false)),
		"steps": _snap_steps,
		"delta_ms": snappedf(delta_ms, 0.01),
		"script_ms": snappedf(script_ms, 0.01),
		"unaccounted_ms": snappedf(maxf(0.0, delta_ms - script_ms), 0.01),
		"spans_ms": spans_ms,
		"events": events,
		"counts": counts,
		"monitors": monitors,
		"prev_ms": prev_ms,
	}
	_next += 1
	_spike_count += 1
	if _pending.size() < max_pending:
		_pending.append(JSON.stringify(record))


func _push_ring(delta_ms: float, steps: int, events: int) -> void:
	_ring_delta_ms[_ring_head] = delta_ms
	_ring_steps[_ring_head] = steps
	_ring_events[_ring_head] = events
	_ring_head = (_ring_head + 1) % RING_SIZE
	if _ring_count < RING_SIZE:
		_ring_count += 1


func _free_path(dir: String, session: String) -> String:
	var n := 1
	var stem := session
	var file_path := "%s/%s%s%s" % [dir, HitchLogFile.PREFIX, stem, HitchLogFile.SUFFIX]
	while FileAccess.file_exists(file_path):
		n += 1
		stem = "%s-%d" % [session, n]
		file_path = "%s/%s%s%s" % [dir, HitchLogFile.PREFIX, stem, HitchLogFile.SUFFIX]
	return file_path
