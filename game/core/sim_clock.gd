class_name SimClock
extends Node
## Fixed-tick simulation clock. Real frame time is scaled by the speed and
## consumed in fixed STEP-second steps; views interpolate with `alpha`.
## Also owns the sim's RandomNumberGenerator, kept apart from cosmetic
## randomness so a save can restore it (see seed_rng and restore_rng).
##
## Quiet-night fast-forward (decision quiet-nights-fast-forward-automatically-
## when-nothing-is-due): once a frame, before any step, fast_forward_source
## (QuietNight) names the tick a fast-forward may run to. Until that tick the
## clock runs at FAST_FORWARD_SPEED instead of `speed_multiplier()`, still one
## tick at a time and within FAST_FORWARD_MAX_STEPS, and it stops on that exact
## tick; the rest of the frame runs at `speed_multiplier()`. `speed` itself
## never changes, and nothing of the fast-forward is saved: a load ends it.
##
## Pause is two things (decision daily-incidents-technical-design-
## incidentdirector-shared-clo): the player's own pause (set_paused: Space, the
## speed buttons) and the holds that dialogs and build mode take (`holds`, a
## ClockHolds). `paused` is true while either pauses the clock; `speed` is only
## ever the player's. Releasing a hold restores nothing: with no hold left, the
## player's pause and speed apply again. Resuming or picking another speed
## while held ends the pause of the holds that give way to the player (build
## mode, the Offers sheet, which keeps its exclusive turn until it closes); a
## modal dialog's hold keeps the clock paused, and the
## player's choice applies once it closes. Installing a snapshot (a load)
## drops every hold.
##
## A ticked listener that pauses the clock (UnlockGuide opening at midnight)
## ends the frame on that tick, at any speed; the steps the frame still owed
## are dropped, as the step cap drops a backlog.
##
## The calendar epoch E (decision closed-airport-calendar-design-an-explicit-
## calendar-epoch-pa): GameCalendar maps tick - E. While the calendar is held
## (hold_calendar(): a gate-bound airport not yet open) E is the tick itself,
## so no game minute or day passes, while staff still walk. start_calendar()
## freezes E on the current tick: the opening. E is read from the tick on
## demand, so it is up to date before ticked is emitted and every listener
## sees the same E on a tick. A clock never held keeps E at 0. Both are saved.

signal ticked(tick: int)
signal frame_flushed(tick: int)

const TICK_RATE := 20
const STEP := 1.0 / TICK_RATE
const SPEEDS: Array[int] = [1, 2, 3]
const SPEED_MULTIPLIERS := {1: 1.0, 2: 2.0, 3: 4.5}
## Most steps one frame may run at normal 1x-4.5x speed. Past this the backlog
## is dropped, so a long stall does not make the next frame run even longer.
const MAX_STEPS_PER_FRAME := 10
## Most steps one frame may run during quiet-night fast-forward, decoupled from
## MAX_STEPS_PER_FRAME so 1x-4.5x stays capped at 10 while an empty 13.5-hour
## night (16,200 ticks) finishes in ~6.75 s at 60 fps.
const FAST_FORWARD_MAX_STEPS := 40
## Times the 1x rate a quiet-night fast-forward runs at: 2400 ticks a second,
## matching FAST_FORWARD_MAX_STEPS at 60 frames a second.
const FAST_FORWARD_SPEED := 120
## 2: the calendar epoch ("epoch") and whether the calendar is held
## ("calendar_held"). A version 1 save is refused; there is no migration.
const SAVE_VERSION := 2
const SNAPSHOT_KEYS := [
	"save_version",
	"tick",
	"speed",
	"paused",
	"accumulator",
	"rng_seed",
	"rng_state",
	"epoch",
	"calendar_held",
]

var tick: int = 0
var speed: int = 1
## The calendar epoch E: the tick while the calendar is held, else the tick
## start_calendar() froze it on (0 for a clock never held).
var epoch: int:
	get:
		return tick if _calendar_held else _epoch
## True while the calendar stands still (hold_calendar()). Read it only.
var calendar_held: bool:
	get:
		return _calendar_held
## True while the player paused the clock or any hold is held. Setting it is
## set_paused(): it sets the player's pause only.
var paused: bool:
	get:
		return _player_paused or holds.is_holding()
	set(value):
		set_paused(value)
## The player's own pause, apart from the holds. Read it only; set_paused()
## sets it.
var player_paused: bool:
	get:
		return _player_paused
## Every dialog's and build mode's hold on the clock.
var holds := ClockHolds.new()
var rng := RandomNumberGenerator.new()
## Asked once a frame while running: returns the tick a fast-forward may run
## to, or -1 for none. Unset, the clock never fast-forwards. Not saved.
var fast_forward_source := Callable()
## The tick the running fast-forward stops on, or -1. Not saved.
var fast_forward_until := -1

## Leftover accumulator over the step, in [0, 1). Views draw between the last
## two ticks with it.
var alpha: float:
	get:
		return _accumulator / STEP

var _accumulator: float = 0.0
var _epoch := 0
var _calendar_held := false
var _player_paused := false
## True while `ticked` is being emitted, so SaveGame can refuse to save or
## load from inside a tick.
var _in_tick := false
## True while inside advance()'s step loop so views can coalesce multi-tick
## scene updates until frame_flushed.
var _stepping_frame := false
var _steps_in_frame := 0
var _frame_max_steps := 0


func _init() -> void:
	rng.randomize()


func _process(delta: float) -> void:
	advance(delta)


func advance(real_delta: float) -> void:
	if paused:
		fast_forward_until = -1
		return
	var hitch_t0 := Time.get_ticks_usec()
	fast_forward_until = -1
	if fast_forward_source.is_valid():
		fast_forward_until = int(fast_forward_source.call())
	var fast := is_fast_forwarding()
	if fast:
		HitchLog.mark_event(HitchLog.Event.QUIET_NIGHT_FF)
	_accumulator += real_delta * (FAST_FORWARD_SPEED if fast else speed_multiplier())
	_steps_in_frame = 0
	_frame_max_steps = FAST_FORWARD_MAX_STEPS if fast else MAX_STEPS_PER_FRAME
	var total_steps := 0
	_stepping_frame = true
	while _accumulator >= STEP and _steps_in_frame < _frame_max_steps:
		_accumulator -= STEP
		tick += 1
		_steps_in_frame += 1
		total_steps += 1
		_in_tick = true
		ticked.emit(tick)
		_in_tick = false
		if fast and (paused or tick >= fast_forward_until):
			# The stop: what is left of the frame is player-speed time.
			fast = false
			_steps_in_frame = 0
			_frame_max_steps = MAX_STEPS_PER_FRAME
			_accumulator *= speed_multiplier() / FAST_FORWARD_SPEED
		# A listener paused (UnlockGuide at midnight): no tick runs under it.
		if paused:
			break
	if _accumulator >= STEP:
		_accumulator = fposmod(_accumulator, STEP)
	_stepping_frame = false
	_steps_in_frame = 0
	_frame_max_steps = 0
	if total_steps > 0:
		frame_flushed.emit(tick)
	HitchLog.set_steps(total_steps)
	HitchLog.add_span(HitchLog.Span.SIM_TOTAL, Time.get_ticks_usec() - hitch_t0)


## Holds the calendar: E follows the tick until start_calendar(). AirportGate
## holds it while a gate-bound airport is closed.
func hold_calendar() -> void:
	_calendar_held = true


## Starts the calendar: E freezes on the current tick, which becomes 06:00 on
## day 0. Does nothing when the calendar is not held.
func start_calendar() -> void:
	if _calendar_held:
		_epoch = tick
		_calendar_held = false


## True from the moment a tick is emitted until every listener has returned.
func is_in_tick() -> bool:
	return _in_tick


## True while advance() is stepping through ticks, before frame_flushed emits.
func is_stepping_frame() -> bool:
	return _stepping_frame


## True during ticked.emit() when advance() will run at least one more step in
## this frame; false on the final step (including the MAX_STEPS_PER_FRAME cap)
## and once paused, without touching _accumulator mid-loop.
func will_step_again_this_frame() -> bool:
	return (
		_stepping_frame
		and not paused
		and _accumulator >= STEP
		and _steps_in_frame < _frame_max_steps
	)


## True while a quiet-night fast-forward runs: running, with its stop ahead.
func is_fast_forwarding() -> bool:
	return not paused and fast_forward_until > tick


## Sets the player's pause. Resuming (false) also ends every hold that gives
## way to the player.
func set_paused(value: bool) -> void:
	_player_paused = value
	if not value:
		holds.yield_to_player()


static func rate_for(tier: int) -> float:
	return float(SPEED_MULTIPLIERS.get(tier, float(tier)))


static func rate_text(tier: int) -> String:
	var rate := rate_for(tier)
	var rounded := roundf(rate)
	if is_equal_approx(rate, rounded):
		return str(int(rounded))
	return str(rate)


func speed_multiplier() -> float:
	return rate_for(speed)


## Returns false and leaves the speed unchanged when `value` is not in SPEEDS.
## A new speed also ends every hold that gives way to the player.
func set_speed(value: int) -> bool:
	if not SPEEDS.has(value):
		push_error("SimClock: unsupported speed %d" % value)
		return false
	var changed := value != speed
	speed = value
	if changed:
		holds.yield_to_player()
	return true


func seed_rng(new_seed: int) -> void:
	rng.seed = new_seed


## Setting the seed resets the state, so the state is applied second.
func restore_rng(saved_seed: int, saved_state: int) -> void:
	rng.seed = saved_seed
	rng.state = saved_state


## JSON-safe state for a save. The tick and the RNG seed and state are
## decimal strings because JSON numbers are doubles and lose 64-bit integers
## above 2^53.
func to_snapshot() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"tick": str(tick),
		"speed": speed,
		"paused": paused,
		"accumulator": _accumulator,
		"rng_seed": str(rng.seed),
		"rng_state": str(rng.state),
		"epoch": str(epoch),
		"calendar_held": _calendar_held,
	}


## Restores a to_snapshot() dictionary, including one that went through JSON
## (which turns ints into floats). Pushes an error and returns false, leaving
## the clock unchanged, when any key is missing or unknown, or has a bad type
## or value. A restored snapshot is a replaced world: every hold is dropped and
## the saved "paused" becomes the player's pause.
func from_snapshot(data: Dictionary) -> bool:
	var problem := _snapshot_problem(data)
	if problem != "":
		push_error("SimClock.from_snapshot: %s" % problem)
		return false
	tick = str(data["tick"]).to_int()
	speed = int(data["speed"])
	holds.clear()
	_player_paused = data["paused"]
	_accumulator = float(data["accumulator"])
	fast_forward_until = -1
	_epoch = saved_epoch(data)
	_calendar_held = data["calendar_held"]
	restore_rng(str(data["rng_seed"]).to_int(), str(data["rng_state"]).to_int())
	return true


func _snapshot_problem(data: Dictionary) -> String:
	for key in data.keys():
		if not SNAPSHOT_KEYS.has(key):
			return "unknown key '%s'" % key
	for key in SNAPSHOT_KEYS:
		if not data.has(key):
			return "missing key '%s'" % key
	if not _is_whole_number(data["save_version"]) or int(data["save_version"]) != SAVE_VERSION:
		return "save_version must be %d" % SAVE_VERSION
	var problem := _clock_field_problem(data)
	if problem == "":
		problem = epoch_problem(data)
	if problem != "":
		return problem
	for key in ["rng_seed", "rng_state"]:
		if not is_int64_string(data[key]):
			return "%s must be a decimal string within 64-bit range" % key
	return ""


func _clock_field_problem(data: Dictionary) -> String:
	if not is_int64_string(data["tick"]) or str(data["tick"]).begins_with("-"):
		return "tick must be a decimal string, 0 or more"
	if not _is_whole_number(data["speed"]) or not SPEEDS.has(int(data["speed"])):
		return "speed must be one of %s" % [SPEEDS]
	if typeof(data["paused"]) != TYPE_BOOL:
		return "paused must be a bool"
	var acc: Variant = data["accumulator"]
	if typeof(acc) not in [TYPE_INT, TYPE_FLOAT] or acc < 0.0 or acc >= STEP:
		return "accumulator must be a number in [0, STEP)"
	return ""


## Why a clock snapshot's epoch is refused, or "": E is a decimal string from 0
## to the tick, and equals the tick while the calendar is held. The tick must
## already have passed its own check.
static func epoch_problem(data: Dictionary) -> String:
	if typeof(data["calendar_held"]) != TYPE_BOOL:
		return "calendar_held must be a bool"
	var value: Variant = data["epoch"]
	if not is_int64_string(value) or str(value).begins_with("-"):
		return "epoch must be a decimal string, 0 or more"
	var tick_value := str(data["tick"]).to_int()
	var epoch_value := saved_epoch(data)
	if epoch_value > tick_value:
		return "epoch %d is after the tick %d" % [epoch_value, tick_value]
	if data["calendar_held"] and epoch_value != tick_value:
		return "the calendar is held, so the epoch must be the tick %d" % tick_value
	return ""


## The calendar epoch of `of_clock`, or 0 for none: a part that is not bound
## to a clock (a test's bare rating or unlocks) runs on a calendar never held.
static func epoch_of(of_clock: SimClock) -> int:
	return of_clock.epoch if of_clock != null else 0


## E of a clock snapshot, read as from_snapshot() reads it.
static func saved_epoch(data: Dictionary) -> int:
	return str(data["epoch"]).to_int()


## Exact: a float must hold a whole number with no tolerance.
func _is_whole_number(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	return typeof(value) == TYPE_FLOAT and is_finite(value) and value == floorf(value)


## A canonical decimal string of a 64-bit integer. String.to_int() clamps a
## value past the limits instead of failing, so the string must read back
## exactly as written; that also refuses "+5" and "007".
static func is_int64_string(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING or not (value as String).is_valid_int():
		return false
	return str((value as String).to_int()) == value
