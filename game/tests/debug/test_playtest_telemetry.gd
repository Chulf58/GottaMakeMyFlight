class_name TestPlaytestTelemetry
extends GdUnitTestSuite
## Unit tests for PlaytestTelemetry perf stats, PlaytestState snapshot extensions,
## and per-venue / security / arrivals visit-funnel tracking.

const HOOK := preload("res://debug/playtest_hook.gd")
var _dir := SaveTestKit.run_dir("playtest_telemetry_unit")


func after_test() -> void:
	DemoMode.clear_override()
	if DirAccess.dir_exists_absolute(_dir):
		for name in DirAccess.get_files_at(_dir):
			DirAccess.remove_absolute("%s/%s" % [_dir, name])
		DirAccess.remove_absolute(_dir)


func test_perf_summary_empty_is_zeros() -> void:
	var tel := PlaytestTelemetry.new()
	(
		assert_dict(tel.perf_summary())
		. is_equal(
			{
				"fps": 0.0,
				"avg_ms": 0.0,
				"p95_ms": 0.0,
				"max_ms": 0.0,
				"spikes_33ms": 0,
				"spikes_50ms": 0,
				"samples": 0,
				"motion":
				{
					"camera":
					{
						"samples": 0,
						"avg_speed": 0.0,
						"cv": 0.0,
						"max_ratio": 1.0,
						"judder_frames": 0,
					},
					"passengers":
					{
						"samples": 0,
						"p95_ratio": 1.0,
						"max_ratio": 1.0,
						"judder_frames": 0,
					},
				},
			}
		)
	)


func test_perf_summary_computes_avg_p95_max_and_spikes() -> void:
	var tel := PlaytestTelemetry.new()
	# 90 x 10ms, 5 x 20ms, 3 x 40ms (>33ms), 2 x 60ms (>33ms & >50ms) = 100 samples
	for i in 90:
		tel.record_frame_ms(10.0)
	for i in 5:
		tel.record_frame_ms(20.0)
	for i in 3:
		tel.record_frame_ms(40.0)
	for i in 2:
		tel.record_frame_ms(60.0)
	var summary := tel.perf_summary()
	assert_int(summary["samples"]).is_equal(100)
	assert_float(summary["avg_ms"]).is_equal_approx(12.4, 0.01)
	assert_float(summary["fps"]).is_equal_approx(80.6, 0.1)
	assert_float(summary["p95_ms"]).is_equal_approx(20.0, 0.01)
	assert_float(summary["max_ms"]).is_equal_approx(60.0, 0.01)
	assert_int(summary["spikes_33ms"]).is_equal(5)
	assert_int(summary["spikes_50ms"]).is_equal(2)

	tel.reset_perf()
	assert_int(tel.perf_summary()["samples"]).is_equal(0)
	assert_float(tel.perf_summary()["max_ms"]).is_equal(0.0)


func test_perf_summary_bounds_ring_buffer_to_window() -> void:
	var tel := PlaytestTelemetry.new()
	for i in 50:
		tel.record_frame_ms(80.0)
	for i in PlaytestTelemetry.PERF_WINDOW:
		tel.record_frame_ms(10.0)
	var summary := tel.perf_summary()
	assert_int(summary["samples"]).is_equal(PlaytestTelemetry.PERF_WINDOW)
	assert_float(summary["max_ms"]).is_equal_approx(10.0, 0.01)
	assert_int(summary["spikes_50ms"]).is_equal(0)


func test_hook_perf_summary_and_reset_perf_with_disabled_vs_enabled() -> void:
	var off := auto_free(HOOK.new()) as Node
	off.configure(false, _dir)
	add_child(off)
	assert_bool(off.is_processing()).is_false()
	assert_int(off.perf_summary()["samples"]).is_equal(0)

	var scene := _minimal_scene()
	add_child(scene)
	var on := auto_free(HOOK.new()) as Node
	on.configure(true, _dir)
	add_child(on)
	assert_bool(on.attach(scene)).is_true()
	on.reset_perf()
	on._process(0.016)
	on._process(0.040)
	on._process(0.060)
	var perf: Dictionary = on.perf_summary()
	assert_int(perf["samples"]).is_equal(3)
	assert_int(perf["spikes_33ms"]).is_equal(2)
	assert_int(perf["spikes_50ms"]).is_equal(1)
	assert_float(perf["max_ms"]).is_equal_approx(60.0, 0.1)
	on.reset_perf()
	assert_int(on.perf_summary()["samples"]).is_equal(0)
	on.detach()


func test_motion_smooth_pan_and_walk_at_flat_60fps() -> void:
	var tel := PlaytestTelemetry.new()
	var dt := 0.0166
	for i in 30:
		tel.record_frame_ms(16.6)
		tel.record_camera_pos(Vector3(float(i) * 0.2, 10.0, 0.0), dt)
		tel.record_passenger_positions(
			{1: Vector3(float(i) * 0.04, 0.0, 2.0), 2: Vector3(0.0, 0.0, float(i) * 0.03)}, dt
		)

	var perf := tel.perf_summary()
	assert_float(perf["fps"]).is_equal_approx(60.2, 0.2)
	assert_int(perf["spikes_33ms"]).is_equal(0)
	var cam: Dictionary = perf["motion"]["camera"]
	assert_int(cam["samples"]).is_equal(29)
	assert_float(cam["avg_speed"]).is_equal_approx(0.2 / dt, 0.05)
	assert_float(cam["cv"]).is_equal_approx(0.0, 0.001)
	assert_float(cam["max_ratio"]).is_equal_approx(1.0, 0.01)
	assert_int(cam["judder_frames"]).is_equal(0)

	var pax: Dictionary = perf["motion"]["passengers"]
	assert_int(pax["samples"]).is_greater(0)
	assert_float(pax["p95_ratio"]).is_equal_approx(1.0, 0.01)
	assert_float(pax["max_ratio"]).is_equal_approx(1.0, 0.01)
	assert_int(pax["judder_frames"]).is_equal(0)


func test_motion_catches_uneven_camera_stepping_and_zero_drop_at_flat_fps() -> void:
	var tel := PlaytestTelemetry.new()
	var dt := 0.0166
	var x := 0.0
	tel.record_frame_ms(16.6)
	tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)
	for i in 20:
		tel.record_frame_ms(16.6)
		x += 0.1 if i % 2 == 0 else 0.4
		tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)

	var perf := tel.perf_summary()
	assert_float(perf["fps"]).is_equal_approx(60.2, 0.2)
	assert_int(perf["spikes_33ms"]).is_equal(0)
	var cam: Dictionary = perf["motion"]["camera"]
	assert_float(cam["cv"]).is_greater(0.20)
	assert_int(cam["judder_frames"]).is_greater(0)

	# 1-frame mid-pan 0-step drop sandwiched between constant steps -> judder_frames == 1
	tel.reset_perf()
	x = 0.0
	for i in 12:
		if i != 6:
			x += 0.2
		tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)
	var drop_cam: Dictionary = tel.motion_summary()["camera"]
	assert_float(drop_cam["cv"]).is_equal_approx(0.0, 0.001)
	assert_int(drop_cam["judder_frames"]).is_equal(1)

	# 2-frame real pause mid-pan is NOT counted as a 1-frame stall
	tel.reset_perf()
	x = 0.0
	for i in 12:
		if i != 5 and i != 6:
			x += 0.2
		tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)
	assert_int(tel.motion_summary()["camera"]["judder_frames"]).is_equal(0)


func test_motion_catches_uneven_passenger_stepping_and_mid_walk_freeze() -> void:
	var tel := PlaytestTelemetry.new()
	var dt := 0.0166
	var px := 0.0
	tel.record_frame_ms(16.6)
	tel.record_passenger_positions({1: Vector3(px, 0.0, 0.0)}, dt)
	for i in 20:
		tel.record_frame_ms(16.6)
		px += 0.02 if i % 2 == 0 else 0.06
		tel.record_passenger_positions({1: Vector3(px, 0.0, 0.0)}, dt)

	var perf := tel.perf_summary()
	assert_int(perf["spikes_33ms"]).is_equal(0)
	var pax: Dictionary = perf["motion"]["passengers"]
	assert_float(pax["p95_ratio"]).is_greater(1.8)
	assert_float(pax["max_ratio"]).is_equal_approx(3.0, 0.05)
	assert_int(pax["judder_frames"]).is_greater(0)

	# 1-frame mid-walk freeze hitch -> judder_frames == 1
	tel.reset_perf()
	px = 0.0
	for i in 10:
		if i != 5:
			px += 0.04
		tel.record_passenger_positions({1: Vector3(px, 0.0, 0.0)}, dt)
	var freeze_pax: Dictionary = tel.motion_summary()["passengers"]
	assert_float(freeze_pax["p95_ratio"]).is_equal_approx(1.0, 0.01)
	assert_int(freeze_pax["judder_frames"]).is_equal(1)


func test_reset_perf_clears_motion_without_resetting_visit_funnel() -> void:
	var tel := PlaytestTelemetry.new()
	tel.on_info_helped(77)
	tel.record_frame_ms(16.6)
	tel.record_camera_pos(Vector3(0.0, 0.0, 0.0), 0.0166)
	tel.record_camera_pos(Vector3(0.2, 0.0, 0.0), 0.0166)
	tel.record_camera_pos(Vector3(0.6, 0.0, 0.0), 0.0166)
	tel.record_passenger_positions({1: Vector3(0.0, 0.0, 0.0)}, 0.0166)
	tel.record_passenger_positions({1: Vector3(0.03, 0.0, 0.0)}, 0.0166)
	tel.record_passenger_positions({1: Vector3(0.09, 0.0, 0.0)}, 0.0166)

	assert_int(tel.perf_summary()["motion"]["camera"]["samples"]).is_equal(2)
	assert_int(tel.perf_summary()["motion"]["passengers"]["samples"]).is_equal(1)

	tel.reset_perf()
	var perf := tel.perf_summary()
	assert_int(perf["samples"]).is_equal(0)
	assert_int(perf["motion"]["camera"]["samples"]).is_equal(0)
	assert_int(perf["motion"]["camera"]["judder_frames"]).is_equal(0)
	assert_int(perf["motion"]["passengers"]["samples"]).is_equal(0)
	assert_int(perf["motion"]["passengers"]["judder_frames"]).is_equal(0)
	assert_int(tel.visit_funnel()["venues"]["info_desk"]["completed"]).is_equal(1)


func test_hook_perf_summary_includes_camera_and_passenger_motion() -> void:
	var scene := _minimal_scene()
	var cam := Camera3D.new()
	scene.add_child(cam)
	add_child(scene)
	cam.make_current()

	var hook := auto_free(HOOK.new()) as Node
	hook.configure(true, _dir)
	add_child(hook)
	assert_bool(hook.attach(scene)).is_true()
	hook.reset_perf()

	for i in 5:
		cam.global_position = Vector3(float(i) * 0.25, 10.0, 0.0)
		hook._process(0.0166)

	var perf: Dictionary = hook.perf_summary()
	assert_bool(perf.has("motion")).is_true()
	assert_bool((perf["motion"] as Dictionary).has("camera")).is_true()
	assert_bool((perf["motion"] as Dictionary).has("passengers")).is_true()
	assert_int(perf["motion"]["camera"]["samples"]).is_equal(4)
	assert_float(perf["motion"]["camera"]["cv"]).is_equal_approx(0.0, 0.001)
	hook.detach()


func test_motion_camera_key_switch_and_invalid_dt_guards() -> void:
	var tel := PlaytestTelemetry.new()
	var dt := 0.0166
	var x := 0.0
	tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)
	# 10 smooth frames at 0.15 m/frame, then direct key switch to 10 smooth frames at 0.45 m/frame.
	for i in 10:
		x += 0.15
		tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)
	for i in 10:
		x += 0.45
		tel.record_camera_pos(Vector3(x, 10.0, 0.0), dt)

	# Guard invalid dt_s values (must be ignored without corrupting state).
	tel.record_camera_pos(Vector3(x + 10.0, 10.0, 0.0), 0.0)
	tel.record_camera_pos(Vector3(x + 10.0, 10.0, 0.0), NAN)
	tel.record_camera_pos(Vector3(x + 10.0, 10.0, 0.0), INF)
	tel.record_passenger_positions({1: Vector3.ZERO}, 0.0)
	tel.record_passenger_positions({1: Vector3.RIGHT}, NAN)
	tel.record_passenger_positions({1: Vector3.RIGHT * 2.0}, INF)

	var cam: Dictionary = tel.motion_summary()["camera"]
	assert_int(cam["samples"]).is_equal(20)
	assert_float(cam["max_ratio"]).is_equal_approx(3.0, 0.05)
	assert_int(cam["judder_frames"]).is_equal(1)


func test_motion_passenger_teleport_and_two_frame_pause_ignored() -> void:
	var tel := PlaytestTelemetry.new()
	var dt := 0.0166
	tel.record_passenger_positions({1: Vector3(0.0, 0.0, 0.0)}, dt)
	tel.record_passenger_positions({1: Vector3(0.04, 0.0, 0.0)}, dt)
	# Teleport > PAX_TELEPORT_M (3.0 m) resets tracking for this passenger cleanly.
	tel.record_passenger_positions({1: Vector3(5.0, 0.0, 0.0)}, dt)
	tel.record_passenger_positions({1: Vector3(5.04, 0.0, 0.0)}, dt)
	var teleport_pax: Dictionary = tel.motion_summary()["passengers"]
	assert_int(teleport_pax["samples"]).is_equal(0)
	assert_float(teleport_pax["max_ratio"]).is_equal_approx(1.0, 0.01)
	assert_int(teleport_pax["judder_frames"]).is_equal(0)

	# 2-frame intentional passenger stop does not trigger a 1-frame freeze hitch.
	tel.reset_perf()
	var px := 0.0
	for i in 10:
		if i != 4 and i != 5:
			px += 0.04
		tel.record_passenger_positions({1: Vector3(px, 0.0, 0.0)}, dt)
	var stop_pax: Dictionary = tel.motion_summary()["passengers"]
	assert_float(stop_pax["p95_ratio"]).is_equal_approx(1.0, 0.01)
	assert_int(stop_pax["judder_frames"]).is_equal(0)


func test_hook_prioritizes_moving_passengers_over_oldest_stationary_and_catches_freeze() -> void:
	var scene := _minimal_scene()
	var pax_sim := scene.get_child(2) as PassengerSim
	var mock_views := MockPassengerViews.new()
	mock_views.sim = pax_sim
	scene.add_child(mock_views)
	add_child(scene)

	# 10 oldest passengers are stationary (seated); 2 newer passengers are actively walking.
	for i in range(1, 11):
		var s := _make_pax(pax_sim, i, Passenger.Stage.SEATED)
		s.path = [Vector2i(3, 3)]
		s.path_index = 0
		var s_node := Node3D.new()
		mock_views.add_child(s_node)
		mock_views._nodes[i] = s_node

	var walkers: Array[Passenger] = []
	var walker_nodes: Array[Node3D] = []
	for i in range(11, 13):
		var w := _make_pax(pax_sim, i, Passenger.Stage.TO_GATE)
		w.path = [Vector2i(3, 3), Vector2i(4, 3)]
		w.path_index = 0
		var w_node := Node3D.new()
		mock_views.add_child(w_node)
		mock_views._nodes[i] = w_node
		walkers.append(w)
		walker_nodes.append(w_node)

	var hook := auto_free(HOOK.new()) as Node
	hook.configure(true, _dir)
	add_child(hook)
	assert_bool(hook.attach(scene)).is_true()
	hook.reset_perf()

	var wx := 0.0
	for frame in 12:
		wx += 0.02 if frame % 2 == 0 else 0.06
		walker_nodes[0].global_position = Vector3(wx, 0.0, 0.0)
		walker_nodes[1].global_position = Vector3(wx, 0.0, 2.0)
		hook._process(0.0166)

	var pax_perf: Dictionary = hook.perf_summary()["motion"]["passengers"]
	assert_int(pax_perf["samples"]).is_greater(0)
	assert_float(pax_perf["p95_ratio"]).is_greater(1.8)
	assert_int(pax_perf["judder_frames"]).is_greater(0)

	# Verify 1-frame grace keeps a walker tracked through a 1-frame stall even if moving flag dips.
	hook.reset_perf()
	wx = 0.0
	for frame in 8:
		if frame == 4:
			walkers[0].path_index = 1
		else:
			walkers[0].path_index = 0
			wx += 0.04
		walker_nodes[0].global_position = Vector3(wx, 0.0, 0.0)
		walker_nodes[1].global_position = Vector3(float(frame) * 0.04, 0.0, 2.0)
		hook._process(0.0166)

	assert_int(hook.perf_summary()["motion"]["passengers"]["judder_frames"]).is_equal(1)
	hook.detach()


func test_playtest_state_new_summaries() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	clock.tick = GameCalendar.TICKS_PER_DAY + 60 * GameCalendar.TICKS_PER_MINUTE
	var clk := PlaytestState.clock_summary(clock)
	assert_int(clk["day"]).is_equal(1)
	assert_str(clk["clock_text"]).is_equal("07:00")
	assert_int(clk["day_tick"]).is_equal(7 * 60 * GameCalendar.TICKS_PER_MINUTE)

	DemoMode.set_override_for_test(false)
	var full_demo := PlaytestState.demo_summary(clock)
	assert_bool(full_demo["active"]).is_false()
	assert_bool(full_demo["day_cap_reached"]).is_false()

	DemoMode.set_override_for_test(true)
	clock.tick = 5 * GameCalendar.TICKS_PER_DAY
	var demo_on := PlaytestState.demo_summary(clock)
	assert_bool(demo_on["active"]).is_true()
	assert_int(demo_on["max_playable_tier"]).is_equal(DemoMode.MAX_PLAYABLE_TIER)
	assert_int(demo_on["max_day"]).is_equal(DemoMode.MAX_DEMO_DAY)
	assert_bool(demo_on["day_cap_reached"]).is_true()
	DemoMode.clear_override()

	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	var rating := auto_free(AirportRating.new()) as AirportRating
	rating.bind(clock, flights, pax)
	var r_sum := PlaytestState.rating_summary(rating)
	assert_float(r_sum["stars"]).is_equal(RatingFormula.STARTING_STARS)
	assert_int(r_sum["half_stars"]).is_equal(roundi(RatingFormula.STARTING_STARS * 2.0))
	assert_bool(r_sum["has_data"]).is_false()

	var unlocks := auto_free(BuildUnlocks.new()) as BuildUnlocks
	unlocks.manual = true
	unlocks.rating = rating
	unlocks.passengers = pax
	var u_sum := PlaytestState.unlocks_summary(unlocks)
	assert_int(u_sum["tier"]).is_equal(1)
	assert_int(u_sum["unlocked_count"]).is_greater(0)
	assert_bool((u_sum["unlocked_ids"] as Array).has("DESK")).is_true()

	var director := auto_free(IncidentDirector.new()) as IncidentDirector
	director.bind(clock, flights, pax)
	director.set_enabled(true)
	director.forced_kind = "spill"
	var i_sum := PlaytestState.incidents_summary(director)
	assert_bool(i_sum["enabled"]).is_true()
	assert_str(i_sum["forced_kind"]).is_equal("spill")
	assert_array(i_sum["active"]).is_empty()
	assert_array(i_sum["pending"]).is_empty()

	var goals := auto_free(AirportGoals.new()) as AirportGoals
	add_child(goals)
	var g_sum := PlaytestState.goals_summary(goals)
	assert_int((g_sum["active"] as Array).size()).is_equal(AirportGoals.ACTIVE_SLOTS)
	assert_int(g_sum["completed_count"]).is_equal(0)


func test_visit_funnel_tracks_all_venues_security_and_arrivals() -> void:
	var tel := PlaytestTelemetry.new()
	var funnel := tel.visit_funnel()
	for venue in PlaytestTelemetry.VENUES:
		assert_bool(funnel["venues"].has(venue)).is_true()
		assert_dict(funnel["venues"][venue]).is_equal(
			{"started": 0, "completed": 0, "abandoned": 0, "refused": 0}
		)

	var sim := auto_free(PassengerSim.new()) as PassengerSim
	var clock := auto_free(SimClock.new()) as SimClock
	var grid := BuildGrid.new(Vector2i(16, 16))
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	sim.bind(clock, flights, grid)

	# 1. Food venues (cafe completed, bar abandoned, stall completed)
	var p_cafe := _make_pax(sim, 1, Passenger.Stage.CAFE_WALK)
	var cv1 := CafeVisit.new()
	cv1.passenger = 1
	cv1.venue = &"cafe"
	cv1.room = 10
	sim.cafes._visits[1] = cv1
	tel.on_stage_changed(sim, p_cafe, 10)
	var ctx := tel.visit_context(sim, p_cafe)
	assert_str(ctx["service_id"]).is_equal("cafe")
	assert_str(ctx["room_type"]).is_equal("cafe")
	tel.on_cafe_paid(sim, 1)
	sim.cafes._visits.erase(1)
	tel.on_tick(sim, 11)

	var p_bar := _make_pax(sim, 2, Passenger.Stage.CAFE_WALK)
	var cv2 := CafeVisit.new()
	cv2.passenger = 2
	cv2.venue = &"bar"
	cv2.room = 11
	sim.cafes._visits[2] = cv2
	tel.on_tick(sim, 12)
	sim.cafes._visits.erase(2)
	tel.on_tick(sim, 13)

	var p_stall := _make_pax(sim, 3, Passenger.Stage.CAFE_WALK)
	var cv3 := CafeVisit.new()
	cv3.passenger = 3
	cv3.venue = &"stall"
	cv3.room = 0
	sim.cafes._visits[3] = cv3
	tel.on_stage_changed(sim, p_stall, 14)
	var stall_ctx := tel.visit_context(sim, p_stall)
	assert_str(stall_ctx["service_id"]).is_equal("stall")
	assert_bool(stall_ctx.has("room_type")).is_false()
	tel.on_cafe_paid(sim, 3)
	sim.cafes._visits.erase(3)
	tel.on_tick(sim, 15)

	# 2. Paid & free shop/activity venues (duty_free paid, lounge free completed, play_area abandoned)
	_paint_floor(grid, Rect2i(2, 2, 10, 10))
	var df_room := grid.apply(BuildEdit.place_room(Rect2i(2, 2, 3, 4), &"duty_free")).room_id
	var lg_room := grid.apply(BuildEdit.place_room(Rect2i(6, 2, 2, 3), &"lounge")).room_id
	var p_df := _make_pax(sim, 4, Passenger.Stage.SHOP_BROWSE)
	var sv1 := ShopVisit.new()
	sv1.passenger = 4
	sv1.room = df_room
	sv1.deadline = 100
	sim.shops._core._visits[4] = sv1
	tel.on_stage_changed(sim, p_df, 20)
	tel.on_shop_paid(sim, 4)
	sim.shops._core._visits.erase(4)
	tel.on_tick(sim, 21)

	var p_lg := _make_pax(sim, 5, Passenger.Stage.SHOP_BROWSE)
	p_lg.stage_tick = 20
	var sv2 := ShopVisit.new()
	sv2.passenger = 5
	sv2.room = lg_room
	sv2.deadline = 500
	sv2.resume_stage = Passenger.Stage.TO_GATE
	sim.shops._core._visits[5] = sv2
	tel.on_stage_changed(sim, p_lg, 20)
	p_lg.stage = Passenger.Stage.TO_GATE
	sim.shops._core._visits.erase(5)
	tel.on_tick(sim, 20 + RoomTypes.get_type(&"lounge").dwell_ticks)

	# 3. Toilet completed vs abandoned, plus refusal
	var p_t1 := _make_pax(sim, 6, Passenger.Stage.TOILET_USE)
	var tv1 := ToiletVisit.new()
	tv1.passenger = 6
	tv1.room = 12
	sim.toilets._core._visits[6] = tv1
	tel.on_tick(sim, 300)
	PassengerThoughts.record(p_t1, PassengerThoughts.Kind.TOILET_RELIEF, 301, Vector2i(3, 3), 12)
	sim.toilets._core._visits.erase(6)
	tel.on_tick(sim, 302)

	var p_ref := _make_pax(sim, 7, Passenger.Stage.TO_GATE)
	p_ref.toilet_cooldown = 305 + ToiletSim.RETRY_TICKS
	tel.on_tick(sim, 305)

	# 4. Info desk completed
	var p_info := _make_pax(sim, 8, Passenger.Stage.TO_CHECKIN)
	sim.info_desks._visits[8] = {"desk": 99, "end": 350}
	tel.on_tick(sim, 310)
	tel.on_info_helped(8)
	sim.info_desks._visits.erase(8)
	tel.on_tick(sim, 311)

	# 5. Security outcomes (alarm, liquids, clean)
	var p_alarm := _make_pax(sim, 9, Passenger.Stage.TO_GATE)
	p_alarm.cleared = true
	p_alarm.alarm = true
	p_alarm.body_resolved = true
	var p_liq := _make_pax(sim, 10, Passenger.Stage.TO_GATE)
	p_liq.cleared = true
	p_liq.carry_on = 1
	p_liq.liquids = true
	p_liq.bag_resolved = true
	var p_clean := _make_pax(sim, 11, Passenger.Stage.TO_GATE)
	p_clean.cleared = true
	tel.on_tick(sim, 320)

	# 6. Arrivals outcomes (claim, walk, vanish/timeout, parked, taxi/car)
	var a_walk := _make_arrival(sim, 12, Passenger.Stage.TO_ROAD_EXIT, 100)
	a_walk.claim_bag_id = 50
	tel.on_arrival_spawned(a_walk)
	tel.on_inbound_bag_claimed(12)
	a_walk.has_claimed_bag = true
	a_walk.apron = [Vector3.ZERO, Vector3(0, 0, 5)] as Array[Vector3]
	tel.on_tick(sim, 325)
	tel.on_arrival_finished(sim, a_walk, 330)

	var a_vanish := _make_arrival(sim, 13, Passenger.Stage.TO_AIRSIDE_EXIT, 100)
	a_vanish.stage_tick = 100
	a_vanish.claim_bag_id = 51
	tel.on_arrival_spawned(a_vanish)
	tel.on_arrival_finished(sim, a_vanish, 100 + PassengerArrivals.ARRIVAL_NO_ROUTE_TIMEOUT_TICKS)

	var out := tel.visit_funnel()
	assert_int(out["venues"]["cafe"]["completed"]).is_equal(1)
	assert_int(out["venues"]["bar"]["abandoned"]).is_equal(1)
	assert_int(out["venues"]["stall"]["completed"]).is_equal(1)
	assert_int(out["venues"]["duty_free"]["completed"]).is_equal(1)
	assert_int(out["venues"]["lounge"]["completed"]).is_equal(1)
	assert_int(out["venues"]["toilet"]["completed"]).is_equal(1)
	assert_int(out["venues"]["toilet"]["refused"]).is_equal(1)
	assert_int(out["venues"]["info_desk"]["completed"]).is_equal(1)
	assert_int(out["security"]["alarm"]).is_equal(1)
	assert_int(out["security"]["liquids"]).is_equal(1)
	assert_int(out["security"]["clean"]).is_equal(1)
	assert_int(out["security"]["total"]).is_equal(3)
	assert_int(out["arrivals"]["claim"]["started"]).is_equal(2)
	assert_int(out["arrivals"]["claim"]["claimed"]).is_equal(1)
	assert_int(out["arrivals"]["claim"]["abandoned"]).is_equal(1)
	assert_int(out["arrivals"]["pickup"]["walk"]).is_equal(1)
	assert_int(out["arrivals"]["pickup"]["vanish"]).is_equal(1)
	assert_int(out["arrivals"]["pickup"]["timeout"]).is_equal(1)


func test_visit_funnel_tracks_arrivals_bus_parked_taxi_and_car() -> void:
	var tel := PlaytestTelemetry.new()
	var sim := auto_free(PassengerSim.new()) as PassengerSim
	var clock := auto_free(SimClock.new()) as SimClock
	var grid := BuildGrid.new(Vector2i(16, 16))
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	var landside := auto_free(LandsideSim.new()) as LandsideSim
	landside.lots_built = [true]
	sim.landside = landside
	sim.bind(clock, flights, grid)

	var v_parked := LandsideVehicle.new()
	v_parked.id = 201
	v_parked.kind = LandsideVehicle.Kind.CAR
	v_parked.stage = LandsideVehicle.Stage.PARKED
	v_parked.lot = 0
	v_parked.claimants = [302, 305] as Array[int]
	landside._vehicles.append(v_parked)
	landside._by_id[201] = v_parked

	var v_parked_timeout := LandsideVehicle.new()
	v_parked_timeout.id = 204
	v_parked_timeout.kind = LandsideVehicle.Kind.CAR
	v_parked_timeout.stage = LandsideVehicle.Stage.PARKED
	v_parked_timeout.lot = 0
	v_parked_timeout.claimants = [306] as Array[int]
	landside._vehicles.append(v_parked_timeout)
	landside._by_id[204] = v_parked_timeout

	var v_taxi := LandsideVehicle.new()
	v_taxi.id = 202
	v_taxi.kind = LandsideVehicle.Kind.TAXI
	landside._vehicles.append(v_taxi)
	landside._by_id[202] = v_taxi

	var v_car := LandsideVehicle.new()
	v_car.id = 203
	v_car.kind = LandsideVehicle.Kind.CAR
	landside._vehicles.append(v_car)
	landside._by_id[203] = v_car

	# Airside apron shuttle ON_BUS must NOT count toward landside arrivals.pickup["bus"].
	var p_bus := _make_arrival(sim, 301, Passenger.Stage.ON_BUS, 10)
	tel.on_stage_changed(sim, p_bus, 20)
	p_bus.stage = Passenger.Stage.TO_ROAD_EXIT
	tel.on_stage_changed(sim, p_bus, 22)
	tel.on_arrival_finished(sim, p_bus, 25)

	# 2-passenger party sharing a parked car: first claimant boards while pickup_ready is false.
	var p_park1 := _make_arrival(sim, 302, Passenger.Stage.TO_PARKED_CAR, 10)
	p_park1.pickup_vehicle = 201
	var p_park2 := _make_arrival(sim, 305, Passenger.Stage.TO_PARKED_CAR, 10)
	p_park2.pickup_vehicle = 201
	tel.on_stage_changed(sim, p_park1, 21)
	tel.on_stage_changed(sim, p_park2, 21)
	assert_bool(landside.board_parked_car(201, 302)).is_true()
	assert_bool(v_parked.pickup_ready).is_false()
	tel.on_arrival_finished(sim, p_park1, 30)
	assert_bool(landside.board_parked_car(201, 305)).is_true()
	assert_bool(v_parked.pickup_ready).is_true()
	tel.on_arrival_finished(sim, p_park2, 31)

	# Timed-out TO_PARKED_CAR passenger released via release_claim must count vanish+timeout.
	var p_park_timeout := _make_arrival(sim, 306, Passenger.Stage.TO_PARKED_CAR, 10)
	p_park_timeout.pickup_vehicle = 204
	p_park_timeout.stage_tick = 10
	tel.on_stage_changed(sim, p_park_timeout, 21)
	landside.release_claim(204, 306)
	tel.on_arrival_finished(sim, p_park_timeout, 10 + PassengerArrivals.ARRIVAL_MAX_LIFETIME_TICKS)

	var p_taxi := _make_arrival(sim, 303, Passenger.Stage.WAIT_CURB_PICKUP, 10)
	var p_car := _make_arrival(sim, 304, Passenger.Stage.WAIT_CURB_PICKUP, 10)
	landside.picked_up = [
		{"vehicle": 202, "passengers": [303]},
		{"vehicle": 203, "passengers": [304]},
	]
	tel.on_arrival_finished(sim, p_taxi, 31)
	tel.on_arrival_finished(sim, p_car, 31)

	var pickup: Dictionary = tel.visit_funnel()["arrivals"]["pickup"]
	assert_int(pickup["bus"]).is_equal(0)
	assert_int(pickup["walk"]).is_equal(1)
	assert_int(pickup["parked"]).is_equal(2)
	assert_int(pickup["taxi"]).is_equal(1)
	assert_int(pickup["car"]).is_equal(1)
	assert_int(pickup["vehicle"]).is_equal(4)
	assert_int(pickup["vanish"]).is_equal(1)
	assert_int(pickup["timeout"]).is_equal(1)
	assert_bool(tel._arrival_claims.is_empty()).is_true()
	assert_bool(tel._arrival_parked.is_empty()).is_true()
	assert_bool(tel._arrival_parked_claimed.is_empty()).is_true()
	assert_bool(tel._arrival_road_walk.is_empty()).is_true()


func test_free_venue_same_tick_followup_visit_not_miscounted() -> void:
	var tel := PlaytestTelemetry.new()
	var sim := auto_free(PassengerSim.new()) as PassengerSim
	var clock := auto_free(SimClock.new()) as SimClock
	var grid := BuildGrid.new(Vector2i(16, 16))
	_paint_floor(grid, Rect2i(1, 1, 10, 10))
	var lg_room := grid.apply(BuildEdit.place_room(Rect2i(2, 2, 2, 3), &"lounge")).room_id
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	sim.bind(clock, flights, grid)

	var p := _make_pax(sim, 401, Passenger.Stage.SHOP_BROWSE)
	p.stage_tick = 20
	var sv := ShopVisit.new()
	sv.passenger = 401
	sv.room = lg_room
	sv.deadline = 500
	sv.resume_stage = Passenger.Stage.TO_GATE
	sim.shops._core._visits[401] = sv
	tel.on_stage_changed(sim, p, 20)

	var end_tick := 20 + RoomTypes.get_type(&"lounge").dwell_ticks
	p.stage = Passenger.Stage.TO_GATE
	sim.shops._core._visits.erase(401)
	tel.on_stage_changed(sim, p, end_tick)

	# Follow-up toilet visit starts on the very same tick before on_tick().
	var tv := ToiletVisit.new()
	tv.passenger = 401
	tv.room = 99
	sim.toilets._core._visits[401] = tv
	p.stage = Passenger.Stage.TOILET_WALK
	tel.on_stage_changed(sim, p, end_tick)
	tel.on_tick(sim, end_tick)

	var lg_counts: Dictionary = tel.visit_funnel()["venues"]["lounge"]
	assert_int(lg_counts["started"]).is_equal(1)
	assert_int(lg_counts["completed"]).is_equal(1)
	assert_int(lg_counts["abandoned"]).is_equal(0)


func test_refusal_venue_narrows_by_cleared_side_without_mutating_layout() -> void:
	var tel := PlaytestTelemetry.new()
	var sim := auto_free(PassengerSim.new()) as PassengerSim
	var clock := auto_free(SimClock.new()) as SimClock
	var grid := BuildGrid.new(Vector2i(16, 16))
	_paint_floor(grid, Rect2i(1, 1, 14, 14))
	# Divider wall across row y = 8 separating landside (y < 8) and airside (y >= 8).
	var wall_edits: Array[BuildEdit] = []
	for x in range(1, 15):
		wall_edits.append(
			BuildEdit.place_wall(Vector2i(x, 8), BuildGrid.Side.NORTH, BuildGrid.WallKind.PLAIN)
		)
	grid.apply_batch(wall_edits)
	EnclosureKit.close_floor(grid)
	var bar_room := grid.apply(BuildEdit.place_room(Rect2i(2, 2, 4, 4), &"bar")).room_id
	assert_bool(grid.apply(BuildEdit.place_object(&"bar_counter", Vector2i(3, 2), 0)).ok).is_true()
	var cafe_room := grid.apply(BuildEdit.place_room(Rect2i(2, 10, 4, 4), &"cafe")).room_id
	(
		assert_bool(grid.apply(BuildEdit.place_object(&"cafe_counter", Vector2i(3, 10), 0)).ok)
		. is_true()
	)
	assert_bool(grid.apply(BuildEdit.place_object(&"cafe_table", Vector2i(2, 13), 0)).ok).is_true()
	assert_int(bar_room).is_greater(0)
	assert_int(cafe_room).is_greater(0)

	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	sim.bind(clock, flights, grid)
	sim.cafes.refresh()
	assert_int(sim.cafes.layout.cafes.size()).is_equal(2)
	sim.cafes._layout_dirty = true

	var p_land := _make_pax(sim, 501, Passenger.Stage.TO_SECURITY)
	p_land.at = Vector2i(2, 6)
	p_land.cleared = false
	p_land.cafe_cooldown = 100 + CafeSim.HUNGER_RETRY_TICKS

	var p_air := _make_pax(sim, 502, Passenger.Stage.TO_GATE)
	p_air.at = Vector2i(2, 11)
	p_air.cleared = true
	p_air.cafe_cooldown = 100 + CafeSim.HUNGER_RETRY_TICKS

	tel.on_tick(sim, 100)
	assert_bool(sim.cafes._layout_dirty).is_true()
	assert_int(tel.visit_funnel()["venues"]["bar"]["refused"]).is_equal(1)
	assert_int(tel.visit_funnel()["venues"]["cafe"]["refused"]).is_equal(1)

	# Verify _security_counted prunes once passenger finishes.
	p_air.stage = Passenger.Stage.MADE
	tel.on_tick(sim, 101)
	assert_bool(tel._security_counted.has(502)).is_false()


func _minimal_scene() -> Node3D:
	var scene := auto_free(Node3D.new()) as Node3D
	var clock := SimClock.new()
	var flights := FlightSim.new()
	var pax := PassengerSim.new()
	var mode := BuildMode.new()
	mode.grid = BuildGrid.new(Vector2i(8, 8))
	flights.clock = clock
	pax.clock = clock
	pax.flights = flights
	pax.grid = mode.grid
	scene.add_child(clock)
	scene.add_child(flights)
	scene.add_child(pax)
	scene.add_child(mode)
	return scene


func _make_pax(sim: PassengerSim, pid: int, st: Passenger.Stage) -> Passenger:
	var p := Passenger.new()
	p.id = pid
	p.stage = st
	p.at = Vector2i(3, 3)
	sim._passengers.append(p)
	sim._by_id[pid] = p
	return p


func _make_arrival(sim: PassengerSim, pid: int, st: Passenger.Stage, spawn_t: int) -> Passenger:
	var p := _make_pax(sim, pid, st)
	p.direction = Passenger.Direction.ARRIVING
	p.spawn_tick = spawn_t
	return p


func _paint_floor(grid: BuildGrid, rect: Rect2i) -> void:
	var edits: Array[BuildEdit] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(edits)


class MockPassengerViews:
	extends PassengerViews

	func _ready() -> void:
		set_process(false)

	func _exit_tree() -> void:
		for n in [follow_anchor, ghosts, _ring, _markers, _pops, _props]:
			if is_instance_valid(n) and not n.is_inside_tree():
				n.free()

	func _process(_delta: float) -> void:
		pass
