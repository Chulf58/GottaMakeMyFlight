class_name BuildSession
extends Node
## Build mode as the player lives it: it lasts while a build tray is open or a
## build tool, mover, template, or starter kit is active. BuildMenu says when
## (set_building). Build mode is always paused: entering acquires a hold on
## SimClock.holds, closing releases it, and any unpause or speed change (Space,
## Shift+1/2/3, or Play/1x/2x/3x) drops the hold and exits build mode cleanly.
## Undo history persists across build sessions and sim ticks; only a load
## (abandon()) ends the session and drops the history.

signal changed(active: bool)
signal yielded

## Processes ahead of every default-priority node, SimClock included.
const PROCESS_PRIORITY := -1000

@export var build_mode: BuildMode
## Paused while building; null leaves the clock alone.
@export var clock: SimClock:
	set(value):
		if clock == value:
			return
		_unwatch_clock()
		clock = value
		_watch_clock()

## True from the moment build mode starts until it ends.
var active := false

var _hold_pending := false
var _hold := ClockHolds.NONE
var _watched_holds: ClockHolds


func _init() -> void:
	# Before everything else in the frame, so a deferred hold lands before SimClock
	# (earlier in the tree than the menu) processes.
	process_priority = PROCESS_PRIORITY


func _process(_delta: float) -> void:
	sync()


## Starts or ends build mode. Starting acquires a hold on the clock; ending
## releases it. Undo history stays intact until abandon().
func set_building(on: bool) -> void:
	if on == active:
		return
	active = on
	if on:
		_acquire_hold()
	else:
		_hold_pending = false
		_release_clock()
	changed.emit(active)


## Ends build mode after a load and clears the undo history for the new world.
## Installing the loaded clock dropped every hold already, so releasing finds
## nothing to end and the clock stays as loaded.
func abandon() -> void:
	_hold_pending = false
	set_building(false)
	if build_mode != null:
		build_mode.clear_undo()


## Re-syncs deferred holds (when clock or tree membership arrived after
## set_building(true)) and ends build mode if its hold was dropped externally.
func sync() -> void:
	if not active or clock == null:
		return
	if _hold != ClockHolds.NONE and not clock.holds.has(_hold):
		_hold = ClockHolds.NONE
		set_building(false)
		yielded.emit()
		return
	if _hold_pending and is_inside_tree() and _hold == ClockHolds.NONE:
		_hold_pending = false
		_hold = clock.holds.acquire(self, true)


## A session that leaves the tree while building must not leave the game paused.
func _exit_tree() -> void:
	_hold_pending = false
	_release_clock()


func _watch_clock() -> void:
	if clock == null:
		return
	_watched_holds = clock.holds
	if not _watched_holds.hold_yielded.is_connected(_on_hold_yielded):
		_watched_holds.hold_yielded.connect(_on_hold_yielded)


func _unwatch_clock() -> void:
	if _watched_holds != null and _watched_holds.hold_yielded.is_connected(_on_hold_yielded):
		_watched_holds.hold_yielded.disconnect(_on_hold_yielded)
	_watched_holds = null


func _on_hold_yielded(token: int) -> void:
	if not active or token == ClockHolds.NONE or token != _hold:
		return
	_hold = ClockHolds.NONE
	_hold_pending = false
	set_building(false)
	yielded.emit()


func _acquire_hold() -> void:
	if clock != null and _hold != ClockHolds.NONE and not clock.holds.has(_hold):
		_hold = ClockHolds.NONE
	if clock != null and is_inside_tree() and _hold == ClockHolds.NONE:
		_hold_pending = false
		_hold = clock.holds.acquire(self, true)
	elif _hold == ClockHolds.NONE:
		_hold_pending = true


## Nothing is restored: with no hold left, the player's own pause applies.
func _release_clock() -> void:
	if is_instance_valid(clock):
		clock.holds.release(_hold)
	_hold = ClockHolds.NONE
