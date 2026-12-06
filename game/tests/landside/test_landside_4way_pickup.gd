class_name TestLandside4WayPickup
extends GdUnitTestSuite
## Playtest 12/12: 4-way landside arrivals pickup (Airport Bus reserving
## sibling berth pairs, pipelined Taxis & family Cars with no vans, Parked Cars,
## raised curb patience, and sidewalk-edge walking to the map edge).

var _lands: Array[LandsideTestWorld] = []
var _main: Node
var _loaded: Node
var _save_path := SaveTestKit.run_path("test_landside_4way_pickup")


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for land in _lands:
		land.free_all()
	_lands.clear()
	if _main != null:
		_main.free()
		_main = null
	if _loaded != null:
		_loaded.free()
		_loaded = null
	DirAccess.remove_absolute(_save_path)
	DirAccess.remove_absolute(_save_path + ".tmp")


func _make_world(seed := 101) -> LandsideTestWorld:
	var land := LandsideTestWorld.make(null, [], seed)
	_lands.append(land)
	return land


func _spawn_curb_waiter(land: LandsideTestWorld, berth := 0) -> Passenger:
	var p := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	p.cleared = false
	p.at = ReferenceTerminal.ENTRANCE_CELL + LandsideTestWorld.SITE.starter_offset
	p.clear_path()
	p.arrival_stop_cap = 0
	p.wants_parked_car = false
	p.wants_bus_pickup = false
	p.pickup_berth = berth
	var pt := land.landside.definition.berth_get_out(berth)
	p.apron = [pt] as Array[Vector3]
	p.apron_mm = 0
	land.sim._set_stage(p, Passenger.Stage.WAIT_CURB_PICKUP)
	return p


func test_models_use_suvs_and_bus_with_no_vans_and_bus_centered() -> void:
	var car_paths: Array[String] = []
	for scene: PackedScene in LandsideViews.MODELS[LandsideVehicle.Kind.CAR]:
		car_paths.append(scene.resource_path)
	assert_int(car_paths.size()).is_equal(7)
	for path in car_paths:
		assert_str(path).not_contains("tp_van")
	for expected in [
		"res://assets/vehicles/tp_suv_01a.glb",
		"res://assets/vehicles/tp_suv_01b.glb",
		"res://assets/vehicles/tp_suv_01c.glb",
		"res://assets/vehicles/tc_car_3b.glb",
		"res://assets/vehicles/tc_car_6e.glb",
		"res://assets/vehicles/tc_car_7d.glb",
		"res://assets/vehicles/tc_car_14d.glb",
	]:
		assert_bool(car_paths.has(expected)).is_true()

	var bus_scenes: Array = LandsideViews.MODELS[LandsideVehicle.Kind.BUS]
	var bus_paths: Array[String] = []
	for scene: PackedScene in bus_scenes:
		bus_paths.append(scene.resource_path)
	assert_int(bus_paths.size()).is_equal(3)
	for expected in [
		"res://assets/airside/landmarks/tp_bus_01a.glb",
		"res://assets/airside/landmarks/tp_bus_01b.glb",
		"res://assets/airside/landmarks/tp_bus_01c.glb",
	]:
		assert_bool(bus_paths.has(expected)).is_true()

	# Dock a BUS in bay 0 and verify LandsideViews centers its visual bounds symmetrically in x.
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(LandsideTestWorld.STARTER)).is_true()
	var bus_id := sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus := sim.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BERTH
	bus.stop = 0
	bus.pos_mm = sim.paths.bay_stand[0]
	bus.stage = LandsideVehicle.Stage.DWELL
	sim._rederive()

	var views: LandsideViews = auto_free(LandsideViews.new())
	views.landside = sim
	add_child(views)
	views.snap()
	var bus_node := views.node_for(bus_id)
	assert_object(bus_node).is_not_null()
	var local_box := bus_node.get_meta(&"box") as AABB
	assert_float(absf(local_box.position.z + local_box.end.z)).is_less(0.05)
	var bay_mid_x := (sim.definition.berth_position(0).x + sim.definition.berth_position(1).x) * 0.5
	assert_float(bus_node.position.x).is_equal_approx(bay_mid_x, 0.01)


func test_airport_bus_reserves_sibling_berths_holds_passing_traffic_and_uses_pair_gaps() -> void:
	(
		assert_int(LandsideSim.gap_between(LandsideVehicle.Kind.CAR, LandsideVehicle.Kind.CAR))
		. is_equal(7000)
	)
	(
		assert_int(LandsideSim.gap_between(LandsideVehicle.Kind.CAR, LandsideVehicle.Kind.BUS))
		. is_equal(11250)
	)
	(
		assert_int(LandsideSim.gap_between(LandsideVehicle.Kind.BUS, LandsideVehicle.Kind.BUS))
		. is_equal(15310)
	)

	var land := _make_world(107)
	var waiters: Array[Passenger] = []
	for _i in 12:
		waiters.append(_spawn_curb_waiter(land, 0))

	var bus_id := land.landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var drop_booking := ArrivalBooking.new()
	drop_booking.id = 1
	drop_booking.party = 1
	drop_booking.flight_id = PassengerTestWorld.FLIGHT
	drop_booking.unload_tick = land.sim.tick + 500
	land.sim.arrivals._bookings.append(drop_booking)
	land.sim.arrivals._by_id[1] = drop_booking
	var car_id := land.landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [1] as Array[int]
	)
	drop_booking.state = ArrivalBooking.State.IN_VEHICLE
	drop_booking.vehicle = car_id

	var bus := land.landside.get_vehicle(bus_id)
	var car := land.landside.get_vehicle(car_id)
	assert_int(car.pos_mm).is_equal(bus.pos_mm - LandsideSim.BUS_CAR_GAP_MM)

	var saw_both_berths := false
	var saw_boarded_12 := false
	var min_bus_car_dx := INF
	var min_upstream_dx := INF
	for _i in 900:
		land.step()
		if (
			bus.lane == LandsideVehicle.Lane.ROAD_IN
			and car.lane == LandsideVehicle.Lane.ROAD_IN
			and car.pos_mm >= 0
			and land.landside.world_position(bus).x > LandsidePaths.BUS_FORECOURT_SPLIT_X
		):
			min_upstream_dx = minf(
				min_upstream_dx,
				absf(land.landside.world_position(car).x - land.landside.world_position(bus).x)
			)
		if bus.lane == LandsideVehicle.Lane.BERTH and bus.stage == LandsideVehicle.Stage.DWELL:
			assert_int(land.landside._berths[0]).is_equal(bus_id)
			assert_int(land.landside._berths[1]).is_equal(bus_id)
			saw_both_berths = true
			if bus.pickup_boarded == 12:
				saw_boarded_12 = true
			if car.lane == LandsideVehicle.Lane.ROAD_IN and car.pos_mm >= 0:
				var dx := absf(
					land.landside.world_position(car).x - land.landside.world_position(bus).x
				)
				min_bus_car_dx = minf(min_bus_car_dx, dx)
		if land.landside.get_vehicle(bus_id) == null and land.landside.get_vehicle(car_id) == null:
			break

	assert_bool(saw_both_berths).is_true()
	assert_bool(saw_boarded_12).is_true()
	assert_float(min_upstream_dx).is_greater_equal(11.20)
	assert_float(min_bus_car_dx).is_greater_equal(11.20)
	assert_int(land.landside._berths[0]).is_equal(0)
	assert_int(land.landside._berths[1]).is_equal(0)
	for p in waiters:
		assert_object(land.sim.get_passenger(p.id)).is_null()


func test_crowd_dispatches_bus_and_pipelines_cars_taxis_without_starving_drop() -> void:
	for berths_case in [2, 4]:
		var land := _make_world(211 + berths_case)
		if berths_case == 4:
			assert_bool(land.landside.build_curb(0)).is_true()

		var waiters: Array[Passenger] = []
		for _i in 15:
			waiters.append(_spawn_curb_waiter(land, 0))

		# Schedule concurrent DROP parties alongside the curb pickup crowd.
		var drop_count := 6
		for d in drop_count:
			var bid := 100 + d
			var b := ArrivalBooking.new()
			b.id = bid
			b.party = bid
			b.flight_id = PassengerTestWorld.FLIGHT
			b.unload_tick = land.sim.tick + 320 + d * 40
			b.kind = LandsideVehicle.Kind.CAR
			b.intent = LandsideVehicle.Intent.DROP
			land.sim.arrivals._bookings.append(b)
			land.sim.arrivals._by_id[bid] = b

		var seen_kinds := {}
		var max_active_pickups := 0
		var drop_released: Array[int] = []
		land.sim.arrivals.released.connect(
			func(bid: int, _pid: int) -> void: drop_released.append(bid)
		)

		for _i in 2400:
			land.step()
			for vid in land.landside.vehicle_ids():
				var v := land.landside.get_vehicle(vid)
				if v.intent == LandsideVehicle.Intent.PICKUP:
					seen_kinds[v.kind] = true
			max_active_pickups = maxi(max_active_pickups, land.landside.active_pickup_vehicles())
			if (
				drop_released.size() == drop_count
				and waiters.all(
					func(p: Passenger) -> bool: return land.sim.get_passenger(p.id) == null
				)
			):
				break

		assert_int(drop_released.size()).is_equal(drop_count)
		for p in waiters:
			assert_object(land.sim.get_passenger(p.id)).is_null()
		assert_bool(seen_kinds.has(LandsideVehicle.Kind.BUS)).is_true()
		assert_int(max_active_pickups).is_greater_equal(2)


func test_sidewalk_edge_walk_stays_on_sidewalk_clear_of_props_to_map_edge() -> void:
	var land := _make_world(313)
	var site := LandsideTestWorld.SITE
	var min_x := site.grid_origin.x
	var max_x := site.grid_origin.x + float(site.grid_size.x)
	var props := LandsideStreetDressing.prop_specs()

	# (a) From an entrance door: walks along SIDEWALK_Z (-59.95, y 0.2) to nearest edge +-128 m.
	var door := land.sim.layout.passenger_entrances[0]
	var door_pos := land.sim.grid.cell_to_world(land.sim.layout.door_cell(land.sim.grid, door))
	var door_walk := OutsideWalks.to_sidewalk_edge(land.sim, door_pos)
	assert_int(door_walk.size()).is_greater_equal(3)
	var end_pt: Vector3 = door_walk[door_walk.size() - 1]
	assert_float(end_pt.z).is_equal_approx(PassengerArrivals.SIDEWALK_Z, 0.01)
	assert_float(end_pt.y).is_equal_approx(site.ground_height, 0.01)
	assert_bool(is_equal_approx(end_pt.x, min_x) or is_equal_approx(end_pt.x, max_x)).is_true()
	for pt in door_walk:
		assert_float(absf(pt.z - site.road_z)).is_greater(1.0)
	for prop in props:
		var p_pos: Vector3 = prop["pos"]
		var p_half: Vector2 = prop["half"]
		if absf(p_pos.z - PassengerArrivals.SIDEWALK_Z) < p_half.y + 0.05:
			(
				assert_bool(false)
				. override_failure_message("prop %s overlaps SIDEWALK_Z" % prop["name"])
				. is_true()
			)

	# (b) From berth get-out: joins SIDEWALK_Z and exits at map edge, never road_z.
	var berth_walk := OutsideWalks.to_sidewalk_edge(
		land.sim, land.landside.definition.berth_get_out(0)
	)
	assert_int(berth_walk.size()).is_equal(3)
	assert_float(berth_walk[1].z).is_equal_approx(PassengerArrivals.SIDEWALK_Z, 0.01)
	assert_float(berth_walk[2].x).is_equal_approx(min_x, 0.01)
	for pt in berth_walk:
		assert_float(absf(pt.z - site.road_z)).is_greater(1.0)

	# (c) East-going sidewalk walk detours clear of the baked east Road signpost
	# obstacle (x=[13.667, 14.473], z=[-60.333, -59.527]) and all dressing props.
	var east_walk := OutsideWalks.to_sidewalk_edge(
		land.sim, land.landside.definition.berth_get_out(2)
	)
	assert_float(east_walk[east_walk.size() - 1].x).is_equal_approx(max_x, 0.01)
	var signpost := Rect2(13.667, -60.333, 14.473 - 13.667, -59.527 - (-60.333))
	for i in range(1, east_walk.size()):
		var a := Vector2(east_walk[i - 1].x, east_walk[i - 1].z)
		var b := Vector2(east_walk[i].x, east_walk[i].z)
		for sample_i in 41:
			var p2 := a.lerp(b, float(sample_i) / 40.0)
			assert_bool(signpost.has_point(p2)).is_false()
			for prop in props:
				var p_pos: Vector3 = prop["pos"]
				var p_half: Vector2 = prop["half"]
				var prop_rect := Rect2(
					p_pos.x - p_half.x, p_pos.z - p_half.y, p_half.x * 2.0, p_half.y * 2.0
				)
				assert_bool(prop_rect.has_point(p2)).is_false()

	# (d) OutsideWalks.to_road_from remains intact for callers needing road_z.
	var road_walk := OutsideWalks.to_road_from(land.sim, door_pos)
	assert_float(road_walk[road_walk.size() - 1].z).is_equal_approx(site.road_z, 0.01)


func test_bus_counts_as_two_reserved_berths_and_leave_snapshot_continues_identically() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(LandsideTestWorld.STARTER)).is_true()
	assert_bool(sim.build_curb(0)).is_true()
	sim.add_vehicle(LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int])
	assert_bool(sim.can_spawn_pickup_vehicle()).is_true()
	sim.add_vehicle(LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PICKUP, [] as Array[int])
	# 2 (BUS) + 1 (CAR) = 3 == base_cap (4 - 1), so further spawning gates on headway.
	assert_bool(sim.can_spawn_pickup_vehicle()).is_false()

	# A queued BUS at bus_stop_mm() never deadlocks a dwelling berth car (2-berth and 4-berth).
	for built_bay0 in [false, true]:
		var merge_sim: LandsideSim = auto_free(LandsideSim.new())
		assert_bool(merge_sim.use_definition(LandsideTestWorld.STARTER)).is_true()
		if built_bay0:
			assert_bool(merge_sim.build_curb(0)).is_true()
		var berth_idx := 3 if built_bay0 else 0
		var d_id := merge_sim.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
		)
		var d_car := merge_sim.get_vehicle(d_id)
		d_car.lane = LandsideVehicle.Lane.BERTH
		d_car.stop = berth_idx
		d_car.pos_mm = merge_sim.paths.berth_stand[berth_idx]
		d_car.stage = LandsideVehicle.Stage.DWELL
		d_car.stage_tick = 0
		var q_id := merge_sim.add_vehicle(
			LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
		)
		var q_bus := merge_sim.get_vehicle(q_id)
		q_bus.lane = LandsideVehicle.Lane.ROAD_IN
		q_bus.stage = LandsideVehicle.Stage.QUEUE
		q_bus.pos_mm = merge_sim.bus_stop_mm()
		merge_sim._rederive()

		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		var saw_bus_docked := false
		for t in 1000:
			merge_sim.step(t, true, rng)
			var bus_now := merge_sim.get_vehicle(q_id)
			if (
				bus_now != null
				and bus_now.lane == LandsideVehicle.Lane.BERTH
				and bus_now.stage == LandsideVehicle.Stage.DWELL
			):
				saw_bus_docked = true
			if merge_sim.get_vehicle(d_id) == null and merge_sim.get_vehicle(q_id) == null:
				break
		assert_bool(saw_bus_docked).is_true()
		assert_object(merge_sim.get_vehicle(d_id)).is_null()
		assert_object(merge_sim.get_vehicle(q_id)).is_null()

	# Bus Stage.LEAVE round-trips cleanly both before and after bay_join (berth 2, bay 1).
	for after_join in [false, true]:
		_main = SaveTestKit.boot(self, 77710 + int(after_join))
		SaveTestKit.start_airport(_main)
		var land: LandsideSim = _main.get_node("LandsideSim")
		assert_bool(land.build_curb(0)).is_true()
		SaveTestKit.step(_main)
		var bus_id := land.add_vehicle(
			LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
		)
		var bus := land.get_vehicle(bus_id)
		bus.lane = LandsideVehicle.Lane.BERTH
		bus.stop = 2
		bus.stage = LandsideVehicle.Stage.LEAVE
		bus.pos_mm = land.paths.bay_join[1] + 500 if after_join else land.paths.bay_stand[1] + 500
		land._rederive()
		assert_bool(SaveTestKit.save_game(_main).save_to_file(_save_path)).is_true()

		_loaded = SaveTestKit.boot(self, 77720 + int(after_join))
		assert_bool(SaveTestKit.save_game(_loaded).load_from_file(_save_path)).is_true()
		var l_land: LandsideSim = _loaded.get_node("LandsideSim")
		for _t in 15:
			SaveTestKit.step(_main)
			SaveTestKit.step(_loaded)
		var ref_bus := land.get_vehicle(bus_id)
		var loaded_bus := l_land.get_vehicle(bus_id)
		assert_object(ref_bus).is_not_null()
		assert_object(loaded_bus).is_not_null()
		assert_int(loaded_bus.lane).is_equal(ref_bus.lane)
		assert_int(loaded_bus.stage).is_equal(ref_bus.stage)
		assert_int(loaded_bus.pos_mm).is_equal(ref_bus.pos_mm)
		_loaded.free()
		_loaded = null
		_main.free()
		_main = null


func test_save_game_v56_round_trip_with_bus_and_suv_pickup() -> void:
	assert_int(SaveGame.SAVE_VERSION).is_equal(57)
	assert_int(LandsideSnapshot.SAVE_VERSION).is_equal(15)

	_main = SaveTestKit.boot(self, 44456)
	SaveTestKit.start_airport(_main)
	var flights: FlightSim = _main.get_node("FlightSim")
	var sim: PassengerSim = _main.get_node("PassengerSim")
	var landside: LandsideSim = _main.get_node("LandsideSim")
	for _i in 300:
		SaveTestKit.step(_main)
		if flights.opened_tick >= 0:
			break

	var bus_id := landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus := landside.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BERTH
	bus.stop = 0
	bus.pos_mm = landside.paths.bay_stand[0]
	bus.stage = LandsideVehicle.Stage.DWELL
	bus.pickup_boarded = 4

	var suv_id := landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var suv := landside.get_vehicle(suv_id)
	suv.pos_mm = 25000
	landside._rederive()

	var fid := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var walker := PassengerArrivals.spawn(sim, fid, 0)
	walker.cleared = false
	walker.at = ReferenceTerminal.ENTRANCE_CELL + sim.site.starter_offset
	walker.clear_path()
	walker.apron = OutsideWalks.to_sidewalk_edge(
		sim, Vector3(-10.0, sim.site.ground_height, PassengerArrivals.SIDEWALK_Z)
	)
	walker.apron_mm = 0
	sim._set_stage(walker, Passenger.Stage.TO_ROAD_EXIT)

	assert_bool(SaveTestKit.save_game(_main).save_to_file(_save_path)).is_true()

	_loaded = SaveTestKit.boot(self, 55556)
	assert_bool(SaveTestKit.save_game(_loaded).load_from_file(_save_path)).is_true()
	var l_land: LandsideSim = _loaded.get_node("LandsideSim")
	var l_sim: PassengerSim = _loaded.get_node("PassengerSim")
	var l_bus := l_land.get_vehicle(bus_id)
	var l_suv := l_land.get_vehicle(suv_id)
	assert_object(l_bus).is_not_null()
	assert_int(l_bus.kind).is_equal(LandsideVehicle.Kind.BUS)
	assert_int(l_bus.pickup_boarded).is_equal(4)
	assert_int(l_land._berths[0]).is_equal(bus_id)
	assert_int(l_land._berths[1]).is_equal(bus_id)
	assert_object(l_suv).is_not_null()
	assert_int(l_suv.kind).is_equal(LandsideVehicle.Kind.CAR)
	assert_int(l_suv.intent).is_equal(LandsideVehicle.Intent.PICKUP)
	var l_walker := l_sim.get_passenger(walker.id)
	assert_object(l_walker).is_not_null()
	assert_float(l_walker.apron[l_walker.apron.size() - 1].z).is_equal_approx(
		PassengerArrivals.SIDEWALK_Z, 0.01
	)

	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_save_path))
	raw["save_version"] = 56
	FileAccess.open(_save_path, FileAccess.WRITE).store_string(JSON.stringify(raw))
	var reject_v56 := SaveTestKit.boot(self, 66655)
	assert_bool(SaveTestKit.save_game(reject_v56).load_from_file(_save_path)).is_false()
	reject_v56.free()
