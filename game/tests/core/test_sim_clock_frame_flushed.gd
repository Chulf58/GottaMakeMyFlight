class_name TestSimClockFrameFlushed
extends GdUnitTestSuite


func test_frame_flushed_emits_once_per_multi_step_advance_and_tracks_stepping() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	clock.set_speed(3)
	var tick_count := [0]
	var stepping_during_ticks: Array[bool] = []
	var flushes: Array[int] = []
	var stepping_during_flush: Array[bool] = []
	var alpha_during_flush: Array[float] = []
	clock.ticked.connect(
		func(_t: int) -> void:
			tick_count[0] += 1
			stepping_during_ticks.append(clock.is_stepping_frame())
	)
	clock.frame_flushed.connect(
		func(t: int) -> void:
			flushes.append(t)
			stepping_during_flush.append(clock.is_stepping_frame())
			alpha_during_flush.append(clock.alpha)
	)
	var scale := 3.0 / SimClock.rate_for(3)
	clock.advance(0.005 * scale)
	assert_int(tick_count[0]).is_equal(0)
	assert_bool(flushes.is_empty()).is_true()
	assert_bool(clock.is_stepping_frame()).is_false()

	clock.advance(SimClock.STEP * 1.1 * scale)
	assert_int(tick_count[0]).is_equal(3)
	assert_array(stepping_during_ticks).is_equal([true, true, true])
	assert_array(flushes).is_equal([3])
	assert_array(stepping_during_flush).is_equal([false])
	assert_float(alpha_during_flush[0]).is_between(0.0, 0.9999)
	assert_bool(clock.is_stepping_frame()).is_false()


func test_frame_flushed_still_fires_on_mid_frame_pause() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	clock.set_speed(3)
	var ticks: Array[int] = []
	var flushes: Array[int] = []
	clock.ticked.connect(
		func(t: int) -> void:
			ticks.append(t)
			if t == 2:
				clock.set_paused(true)
	)
	clock.frame_flushed.connect(func(t: int) -> void: flushes.append(t))
	clock.advance(SimClock.STEP * 3.0 / SimClock.rate_for(3))
	assert_array(ticks).is_equal([1, 2])
	assert_array(flushes).is_equal([2])
	assert_bool(clock.is_stepping_frame()).is_false()
	assert_float(clock.alpha).is_equal_approx(0.0, 0.0001)
