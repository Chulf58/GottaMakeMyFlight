class_name TestWeatherCycle
extends GdUnitTestSuite
## Verifies WeatherCycle's deterministic SimClock schedule across Days 1-5,
## Day 1 rain-free guarantee, smooth transitions and post-rain wetness dry-down,
## visual-only Settings toggle isolation from sim_rain_strength(), QuietNight
## 120x cloud-drift clamping, GameAudio exit cleanup, and SaveGame.SAVE_VERSION.

const GAME_AUDIO := preload("res://audio/game_audio.gd")

var _paths: Array[String] = []


func after_test() -> void:
	var audio := get_node_or_null("/root/GameAudio") as GAME_AUDIO
	if audio != null:
		audio.reset_for_test()
	for path in _paths:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".tmp"))
	_paths.clear()


func _temp_cfg(tag: String) -> String:
	var path := SaveTestKit.run_path(tag).replace(".json", ".cfg")
	_paths.append(path)
	return path


func test_day_one_is_strictly_rain_free_with_afternoon_cloud_drift() -> void:
	for step in 96:
		var minute := float(step) * 15.0
		var s := WeatherCycle.sample_at_day_minute(0, minute)
		assert_float(float(s["rain_strength"])).is_equal_approx(0.0, 0.0001)
		assert_float(float(s["wetness"])).is_equal_approx(0.0, 0.0001)
		assert_int(int(s["state"])).is_not_equal(WeatherCycle.State.RAIN)
		assert_int(int(s["state"])).is_not_equal(WeatherCycle.State.OVERCAST)

	var morning := WeatherCycle.sample_at_day_minute(0, 9.0 * 60.0)
	assert_int(int(morning["state"])).is_equal(WeatherCycle.State.SUNNY)
	assert_float(float(morning["cloud_cover"])).is_equal_approx(0.0, 0.001)

	var afternoon := WeatherCycle.sample_at_day_minute(0, 15.0 * 60.0)
	assert_int(int(afternoon["state"])).is_equal(WeatherCycle.State.CLOUDY_DRIFT)
	assert_float(float(afternoon["cloud_cover"])).is_equal_approx(0.42, 0.001)

	var evening := WeatherCycle.sample_at_day_minute(0, 20.0 * 60.0)
	assert_int(int(evening["state"])).is_equal(WeatherCycle.State.SUNNY)
	assert_float(float(evening["cloud_cover"])).is_equal_approx(0.0, 0.001)


func test_days_two_through_five_cover_all_states_with_smooth_ramps_and_drying() -> void:
	var seen_states := {}
	for day in range(1, 5):
		var prev := WeatherCycle.sample_at_day_minute(day, 0.0)
		seen_states[int(prev["state"])] = true
		for step in range(1, 289):
			var minute := float(step) * 5.0
			var cur := WeatherCycle.sample_at_day_minute(day, minute)
			seen_states[int(cur["state"])] = true
			assert_float(float(cur["cloud_cover"])).is_between(0.0, 1.0)
			assert_float(float(cur["rain_strength"])).is_between(0.0, 1.0)
			assert_float(float(cur["wetness"])).is_between(0.0, 1.0)
			assert_float(float(cur["wetness"])).is_greater_equal(
				float(cur["rain_strength"]) - 0.001
			)
			assert_float(absf(float(cur["cloud_cover"]) - float(prev["cloud_cover"]))).is_less(0.35)
			assert_float(absf(float(cur["rain_strength"]) - float(prev["rain_strength"]))).is_less(
				0.40
			)
			assert_float(absf(float(cur["wetness"]) - float(prev["wetness"]))).is_less(0.40)
			prev = cur
		# Every day begins and ends dry and sunny for clean midnight continuity.
		assert_float(float(prev["rain_strength"])).is_equal_approx(0.0, 0.001)
		assert_float(float(prev["wetness"])).is_equal_approx(0.0, 0.001)

	assert_bool(seen_states.has(WeatherCycle.State.SUNNY)).is_true()
	assert_bool(seen_states.has(WeatherCycle.State.CLOUDY_DRIFT)).is_true()
	assert_bool(seen_states.has(WeatherCycle.State.OVERCAST)).is_true()
	assert_bool(seen_states.has(WeatherCycle.State.RAIN)).is_true()

	# Day 2 (day == 1) rain (13:00-16:30) and ~45m dry-down after rain ends.
	var day2_overcast := WeatherCycle.sample_at_day_minute(1, 12.5 * 60.0)
	assert_int(int(day2_overcast["state"])).is_equal(WeatherCycle.State.OVERCAST)
	assert_float(float(day2_overcast["cloud_cover"])).is_equal_approx(0.78, 0.001)

	var day2_rain := WeatherCycle.sample_at_day_minute(1, 14.5 * 60.0)
	assert_int(int(day2_rain["state"])).is_equal(WeatherCycle.State.RAIN)
	assert_float(float(day2_rain["rain_strength"])).is_equal_approx(1.0, 0.001)
	assert_float(float(day2_rain["wetness"])).is_equal_approx(1.0, 0.001)

	var day2_drying := WeatherCycle.sample_at_day_minute(1, 17.0 * 60.0)
	assert_float(float(day2_drying["rain_strength"])).is_equal_approx(0.0, 0.001)
	assert_float(float(day2_drying["wetness"])).is_between(0.1, 0.99)

	var day2_dry := WeatherCycle.sample_at_day_minute(1, 18.0 * 60.0)
	assert_float(float(day2_dry["wetness"])).is_equal_approx(0.0, 0.001)

	# 4-day cycle repeats on Day 6 (day == 5) matching Day 2 (day == 1).
	var day6_rain := WeatherCycle.sample_at_day_minute(5, 14.5 * 60.0)
	assert_int(int(day6_rain["state"])).is_equal(WeatherCycle.State.RAIN)
	assert_float(float(day6_rain["rain_strength"])).is_equal_approx(1.0, 0.001)


func test_tick_mapping_visual_toggle_and_override_keep_sim_rain_deterministic() -> void:
	var path := _temp_cfg("weather_visual_toggle")
	assert_bool(UserSettings.weather_enabled(path)).is_true()

	var clock := auto_free(SimClock.new()) as SimClock
	clock.paused = true
	clock.tick = GameCalendar.tick_at(1, 14 * 60, 0)
	var weather := auto_free(WeatherCycle.new()) as WeatherCycle
	weather.settings_path = path
	weather.clock = clock
	add_child(clock)
	add_child(weather)

	var tick_sample := WeatherCycle.sample_at_tick(clock.tick, clock.epoch)
	assert_int(int(tick_sample["state"])).is_equal(WeatherCycle.State.RAIN)
	assert_float(weather.rain_strength()).is_equal_approx(1.0, 0.001)
	assert_float(weather.cloud_cover()).is_equal_approx(1.0, 0.001)
	assert_float(weather.wetness()).is_equal_approx(1.0, 0.001)
	assert_float(weather.sim_rain_strength()).is_equal_approx(1.0, 0.001)
	assert_bool(weather.is_sim_raining()).is_true()

	# Disabling visuals zeroes visual cloud/rain/wetness without altering sim rain.
	weather.set_visuals_enabled(false)
	assert_bool(UserSettings.weather_enabled(path)).is_false()
	assert_float(weather.cloud_cover()).is_equal_approx(0.0, 0.001)
	assert_float(weather.rain_strength()).is_equal_approx(0.0, 0.001)
	assert_float(weather.wetness()).is_equal_approx(0.0, 0.001)
	assert_float(weather.sim_rain_strength()).is_equal_approx(1.0, 0.001)
	assert_bool(weather.is_sim_raining()).is_true()

	# Override allows inspecting any state on demand and clears cleanly.
	weather.set_visuals_enabled(true)
	weather.set_override(WeatherCycle.State.OVERCAST, 0.35)
	assert_int(weather.state()).is_equal(WeatherCycle.State.OVERCAST)
	assert_float(weather.cloud_cover()).is_equal_approx(0.78, 0.001)
	assert_float(weather.rain_strength()).is_equal_approx(0.0, 0.001)
	assert_float(weather.wetness()).is_equal_approx(0.35, 0.001)
	assert_bool(weather.is_sim_raining()).is_false()

	weather.clear_override()
	assert_int(weather.state()).is_equal(WeatherCycle.State.RAIN)
	assert_bool(weather.is_sim_raining()).is_true()


func test_cloud_drift_clamps_under_120x_fast_forward_and_clears_audio_on_exit() -> void:
	var path := _temp_cfg("weather_drift_exit")
	var clock := auto_free(SimClock.new()) as SimClock
	clock.paused = false
	clock.set_speed(1)
	add_child(clock)

	var weather := WeatherCycle.new()
	weather.settings_path = path
	weather.clock = clock
	add_child(weather)

	var start := weather.cloud_offset()
	weather._process(0.05)
	var normal_step := (weather.cloud_offset() - start).length()
	assert_float(normal_step).is_greater(0.0)

	# QuietNight 120x fast-forward clamps cloud drift to avoid strobing.
	clock.fast_forward_source = func() -> int: return 500
	clock.advance(SimClock.STEP)
	assert_bool(clock.is_fast_forwarding()).is_true()
	var before_ff := weather.cloud_offset()
	weather._process(0.05)
	var ff_step := (weather.cloud_offset() - before_ff).length()
	assert_float(ff_step).is_less_equal(normal_step * WeatherCycle.MAX_CLOUD_SPEED_SCALE + 0.0001)
	clock.fast_forward_source = Callable()
	clock.fast_forward_until = -1

	# Exiting tree clears GameAudio rain strength to 0.0 so TitleScreen stays dry.
	var audio := get_node_or_null("/root/GameAudio") as GAME_AUDIO
	assert_object(audio).is_not_null()
	weather.set_override(WeatherCycle.State.RAIN)
	assert_float(audio.rain_strength()).is_equal_approx(1.0, 0.001)
	remove_child(weather)
	assert_float(audio.rain_strength()).is_equal_approx(0.0, 0.001)
	weather.free()


func test_save_version_remains_57() -> void:
	assert_int(SaveGame.SAVE_VERSION).is_equal(57)
