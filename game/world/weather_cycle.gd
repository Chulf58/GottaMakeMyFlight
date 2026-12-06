class_name WeatherCycle
extends Node
## Deterministic SimClock-driven ambient weather schedule (decisions b675eb59 &
## 8dc64e72). Cycles smoothly through SUNNY, CLOUDY_DRIFT, OVERCAST, and RAIN
## with 24 sim-minute smoothstep ramps and a 45 sim-minute post-rain drying
## curve while keeping Day 1 (day == 0) 100% rain-free.
##
## `visuals_enabled` (persisted via UserSettings) gates visual cloud cover,
## visual rain strength, ground wetness, and rain audio only; `sim_rain_strength()`
## and `is_sim_raining()` stay deterministic regardless of the Settings toggle.

signal visuals_enabled_changed(enabled: bool)

enum State { SUNNY, CLOUDY_DRIFT, OVERCAST, RAIN }

const HALF_RAMP_MINUTES := 12.0
const DRY_MINUTES := 45.0
const RAIN_ACTIVE_THRESHOLD := 0.1
const MAX_CLOUD_SPEED_SCALE := 4.0
const CLOUD_DRIFT_VELOCITY := Vector2(0.012, 0.006)
const CLOUD_COVER_BY_STATE := {
	State.SUNNY: 0.0,
	State.CLOUDY_DRIFT: 0.42,
	State.OVERCAST: 0.78,
	State.RAIN: 1.0,
}

@export var clock: SimClock

var settings_path := UserSettings.DEFAULT_PATH
var visuals_enabled := true

var _cloud_offset := Vector2.ZERO
var _override_state := -1
var _override_wetness := -1.0


static func sample_at_tick(tick: int, epoch_ticks: int = 0) -> Dictionary:
	var day := GameCalendar.day_of(tick, epoch_ticks)
	var tod := float(GameCalendar.tick_of_day(tick, epoch_ticks))
	var minute_of_day := tod / float(GameCalendar.TICKS_PER_MINUTE)
	return sample_at_day_minute(day, minute_of_day)


static func sample_at_day_minute(day: int, minute_of_day: float) -> Dictionary:
	var m := clampf(minute_of_day, 0.0, float(GameCalendar.MINUTES_PER_DAY))
	var segs := _schedule_for_day(day)
	var idx := _segment_index(segs, m)
	var state_val := int(segs[idx][2])
	var blended := _blend_segment(segs, idx, m)
	var wet := _sample_wetness(segs, m)
	return {
		"day": day,
		"minute_of_day": m,
		"state": state_val,
		"cloud_cover": float(blended["cloud_cover"]),
		"rain_strength": float(blended["rain_strength"]),
		"wetness": wet,
	}


static func _schedule_for_day(day: int) -> Array:
	if day <= 0:
		return [
			[0.0, 780.0, State.SUNNY],
			[780.0, 1080.0, State.CLOUDY_DRIFT],
			[1080.0, 1440.0, State.SUNNY],
		]
	var slot := posmod(day, 4)
	if slot == 1:
		return [
			[0.0, 600.0, State.SUNNY],
			[600.0, 720.0, State.CLOUDY_DRIFT],
			[720.0, 780.0, State.OVERCAST],
			[780.0, 990.0, State.RAIN],
			[990.0, 1110.0, State.CLOUDY_DRIFT],
			[1110.0, 1440.0, State.SUNNY],
		]
	if slot == 2:
		return [
			[0.0, 420.0, State.SUNNY],
			[420.0, 660.0, State.CLOUDY_DRIFT],
			[660.0, 1440.0, State.SUNNY],
		]
	if slot == 3:
		return [
			[0.0, 660.0, State.SUNNY],
			[660.0, 750.0, State.OVERCAST],
			[750.0, 930.0, State.RAIN],
			[930.0, 990.0, State.OVERCAST],
			[990.0, 1440.0, State.SUNNY],
		]
	return [
		[0.0, 420.0, State.SUNNY],
		[420.0, 480.0, State.OVERCAST],
		[480.0, 630.0, State.RAIN],
		[630.0, 780.0, State.CLOUDY_DRIFT],
		[780.0, 1440.0, State.SUNNY],
	]


static func _segment_index(segs: Array, m: float) -> int:
	var count := segs.size()
	for i in count:
		if i == count - 1 or m < float(segs[i][1]):
			return i
	return count - 1


static func _blend_segment(segs: Array, idx: int, m: float) -> Dictionary:
	var cur_state := int(segs[idx][2])
	var cc := _target_cloud_cover(cur_state)
	var rs := _target_rain_strength(cur_state)
	var span := 2.0 * HALF_RAMP_MINUTES
	if idx > 0 and m < float(segs[idx][0]) + HALF_RAMP_MINUTES:
		var prev_state := int(segs[idx - 1][2])
		var b := float(segs[idx][0])
		var w := _smooth((m - (b - HALF_RAMP_MINUTES)) / span)
		cc = lerpf(_target_cloud_cover(prev_state), cc, w)
		rs = lerpf(_target_rain_strength(prev_state), rs, w)
	elif idx + 1 < segs.size() and m > float(segs[idx][1]) - HALF_RAMP_MINUTES:
		var next_state := int(segs[idx + 1][2])
		var b := float(segs[idx][1])
		var w := _smooth((m - (b - HALF_RAMP_MINUTES)) / span)
		cc = lerpf(cc, _target_cloud_cover(next_state), w)
		rs = lerpf(rs, _target_rain_strength(next_state), w)
	return {"cloud_cover": cc, "rain_strength": rs}


static func _sample_wetness(segs: Array, m: float) -> float:
	var r_start := -1.0
	var r_end := -1.0
	for seg in segs:
		if int(seg[2]) == State.RAIN:
			r_start = float(seg[0])
			r_end = float(seg[1])
			break
	if r_start < 0.0:
		return 0.0
	var wet_up_start := r_start - HALF_RAMP_MINUTES
	var wet_up_end := r_start + HALF_RAMP_MINUTES
	var dry_start := r_end + HALF_RAMP_MINUTES
	var dry_end := dry_start + DRY_MINUTES
	if m <= wet_up_start or m >= dry_end:
		return 0.0
	if m < wet_up_end:
		return _smooth((m - wet_up_start) / (2.0 * HALF_RAMP_MINUTES))
	if m <= dry_start:
		return 1.0
	return 1.0 - _smooth((m - dry_start) / DRY_MINUTES)


static func _target_cloud_cover(state_val: int) -> float:
	return float(CLOUD_COVER_BY_STATE.get(state_val, 0.0))


static func _target_rain_strength(state_val: int) -> float:
	return 1.0 if state_val == State.RAIN else 0.0


static func _smooth(t: float) -> float:
	var c := clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func _ready() -> void:
	visuals_enabled = UserSettings.weather_enabled(settings_path)
	_push_rain_audio(rain_strength())


func _process(delta: float) -> void:
	_advance_cloud_offset(delta)
	_push_rain_audio(rain_strength())


func _exit_tree() -> void:
	_push_rain_audio(0.0)


func is_visuals_enabled() -> bool:
	return visuals_enabled


func set_visuals_enabled(on: bool, persist := true) -> void:
	var changed := visuals_enabled != on
	visuals_enabled = on
	if persist:
		UserSettings.set_weather_enabled(on, settings_path)
	_push_rain_audio(rain_strength())
	if changed:
		visuals_enabled_changed.emit(on)


func set_override(state_val: int, wetness_val: float = -1.0) -> void:
	_override_state = clampi(state_val, State.SUNNY, State.RAIN)
	_override_wetness = clampf(wetness_val, 0.0, 1.0) if wetness_val >= 0.0 else -1.0
	_push_rain_audio(rain_strength())


func clear_override() -> void:
	_override_state = -1
	_override_wetness = -1.0
	_push_rain_audio(rain_strength())


func current_sample() -> Dictionary:
	if _override_state >= 0:
		var ov_rain := _target_rain_strength(_override_state)
		var ov_wet := _override_wetness if _override_wetness >= 0.0 else ov_rain
		return {
			"day": 0,
			"minute_of_day": 0.0,
			"state": _override_state,
			"cloud_cover": _target_cloud_cover(_override_state),
			"rain_strength": ov_rain,
			"wetness": ov_wet,
		}
	if not is_instance_valid(clock):
		return sample_at_day_minute(0, float(GameCalendar.START_MINUTE))
	var day := GameCalendar.day_of(clock.tick, clock.epoch)
	var tod := float(GameCalendar.tick_of_day(clock.tick, clock.epoch))
	if not clock.calendar_held and not clock.paused:
		tod += clampf(clock.alpha, 0.0, 1.0)
	return sample_at_day_minute(day, tod / float(GameCalendar.TICKS_PER_MINUTE))


func state() -> int:
	return int(current_sample()["state"])


func cloud_cover() -> float:
	if not visuals_enabled:
		return 0.0
	return float(current_sample()["cloud_cover"])


func rain_strength() -> float:
	if not visuals_enabled:
		return 0.0
	return float(current_sample()["rain_strength"])


func wetness() -> float:
	if not visuals_enabled:
		return 0.0
	return float(current_sample()["wetness"])


func sim_rain_strength() -> float:
	return float(current_sample()["rain_strength"])


func is_sim_raining() -> bool:
	return sim_rain_strength() > RAIN_ACTIVE_THRESHOLD


func cloud_offset() -> Vector2:
	return _cloud_offset


func _advance_cloud_offset(real_delta: float) -> void:
	if not visuals_enabled:
		return
	var clamped_delta := clampf(real_delta, 0.0, 0.1)
	if clamped_delta <= 0.0:
		return
	var scale := 1.0
	if is_instance_valid(clock):
		if clock.paused:
			return
		var sim_scale := (
			float(SimClock.FAST_FORWARD_SPEED)
			if clock.is_fast_forwarding()
			else clock.speed_multiplier()
		)
		scale = minf(sim_scale, MAX_CLOUD_SPEED_SCALE)
	_cloud_offset += CLOUD_DRIFT_VELOCITY * clamped_delta * scale


func _push_rain_audio(strength: float) -> void:
	var audio := get_node_or_null("/root/GameAudio")
	if audio != null and audio.has_method("set_rain_strength"):
		audio.set_rain_strength(strength)
