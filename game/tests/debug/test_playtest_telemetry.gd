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
	sim.landside = landside
	sim.bind(clock, flights, grid)

	var v_parked := LandsideVehicle.new()
	v_parked.id = 201
	v_parked.kind = LandsideVehicle.Kind.CAR
	v_parked.pickup_ready = true
	landside._vehicles.append(v_parked)
	landside._by_id[201] = v_parked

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

	var p_bus := _make_arrival(sim, 301, Passenger.Stage.ON_BUS, 10)
	tel.on_stage_changed(sim, p_bus, 20)

	var p_park := _make_arrival(sim, 302, Passenger.Stage.TO_PARKED_CAR, 10)
	p_park.pickup_vehicle = 201
	tel.on_stage_changed(sim, p_park, 21)
	tel.on_arrival_finished(sim, p_park, 30)

	var p_taxi := _make_arrival(sim, 303, Passenger.Stage.WAIT_CURB_PICKUP, 10)
	var p_car := _make_arrival(sim, 304, Passenger.Stage.WAIT_CURB_PICKUP, 10)
	landside.picked_up = [
		{"vehicle": 202, "passengers": [303]},
		{"vehicle": 203, "passengers": [304]},
	]
	tel.on_arrival_finished(sim, p_taxi, 31)
	tel.on_arrival_finished(sim, p_car, 31)

	var pickup: Dictionary = tel.visit_funnel()["arrivals"]["pickup"]
	assert_int(pickup["bus"]).is_equal(1)
	assert_int(pickup["parked"]).is_equal(1)
	assert_int(pickup["taxi"]).is_equal(1)
	assert_int(pickup["car"]).is_equal(1)
	assert_int(pickup["vehicle"]).is_equal(3)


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
