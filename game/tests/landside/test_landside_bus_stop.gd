class_name TestLandsideBusStop
extends GdUnitTestSuite
## Slice 3 dedicated Starter Bus Stop, parallel forecourt decoupling, two-way
## Minute-1 DROP/PICKUP Airport Buses, outer-highway interpolation, and SaveGame v57.

const STARTER := preload("res://landside/starter_landside.tres")

var _land: LandsideTestWorld
var _main: Node
var _loaded: Node
var _save_path := SaveTestKit.run_path("test_landside_bus_stop")


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _land != null:
		_land.free_all()
		_land = null
	if _main != null:
		_main.free()
		_main = null
	if _loaded != null:
		_loaded.free()
		_loaded = null
	DirAccess.remove_absolute(_save_path)
	DirAccess.remove_absolute(_save_path + ".tmp")


func test_parallel_forecourt_decouples_buses_and_cars_past_x_31() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(STARTER)).is_true()
	var rng := RandomNumberGenerator.new()
	rng.seed = 23

	# Put a dwelling bus inside BUS_STOP at x = -27.0 and a bus driving past x = 25 on bus_road_in.
	var stop_bus_id := sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], true
	)
	var stop_bus := sim.get_vehicle(stop_bus_id)
	stop_bus.lane = LandsideVehicle.Lane.BUS_STOP
	stop_bus.pos_mm = sim.paths.bus_stop_stand
	stop_bus.stage = LandsideVehicle.Stage.DWELL
	stop_bus.stage_tick = 0

	var pass_bus_id := sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.DROP, [1] as Array[int], true
	)
	var pass_bus := sim.get_vehicle(pass_bus_id)
	pass_bus.pos_mm = LandsideDefinition.mm_along(sim.paths.bus_road_in, Vector3(25.0, 0.1, -52.2))

	# Also queue two DROP cars at starter curb berths (0, 1) and check a 3rd car on road_in.
	var car_id := sim.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [2] as Array[int]
	)
	var car := sim.get_vehicle(car_id)
	car.pos_mm = sim.paths.forecourt_pass_axis_mm() + 1000
	sim._rederive()

	# Car on road_in (z = -55) drives past pass_bus on bus_road_in (x <= 31) cleanly.
	for t in range(1, 20):
		sim.step(t, false, rng)
		assert_int(car.stage).is_equal(LandsideVehicle.Stage.DRIVE)

	# Conversely, a BUS past x = 31 on bus_road_in must NOT queue behind cars queued on road_in!
	var sim2: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim2.use_definition(STARTER)).is_true()
	for i in 3:
		var q_id := sim2.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [10 + i] as Array[int]
		)
		var qv := sim2.get_vehicle(q_id)
		qv.pos_mm = sim2.curb_stop_mm() - i * LandsideSim.CAR_GAP_MM
		qv.stage = LandsideVehicle.Stage.QUEUE
	var free_bus_id := sim2.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.DROP, [99] as Array[int], true
	)
	var free_bus := sim2.get_vehicle(free_bus_id)
	free_bus.pos_mm = LandsideDefinition.mm_along(sim2.paths.bus_road_in, Vector3(25.0, 0.1, -52.2))
	sim2._rederive()

	for t in range(1, 100):
		sim2.step(t, false, rng)
		var b_now := sim2.get_vehicle(free_bus_id)
		if b_now.lane == LandsideVehicle.Lane.BUS_STOP:
			break
		assert_int(b_now.stage).is_equal(LandsideVehicle.Stage.DRIVE)
	assert_int(free_bus.lane).is_equal(LandsideVehicle.Lane.BUS_STOP)


func test_drop_bus_serves_6_and_30_pax_flights_via_bus_stop_independent_of_curb() -> void:
	_land = LandsideTestWorld.make(null, PassengerTestWorld.starts_with(2500, 3500), 17)
	# Occupy both starter curb berths permanently so any DROP car would be blocked!
	for i in 2:
		var vid := _land.landside.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
		)
		var v := _land.landside.get_vehicle(vid)
		v.lane = LandsideVehicle.Lane.BERTH
		v.stop = i
		v.pos_mm = _land.landside.paths.berth_stand[i]
		v.stage = LandsideVehicle.Stage.DWELL
		v.stage_tick = 999999
	_land.landside._rederive()

	_land.sim.arrivals.schedule(PassengerTestWorld.FLIGHT, 6, ArrivalTypes.SHARES, true)
	var bus_bookings := 0
	var pinned_kind := -1
	var min_party := 1 << 30
	for bid in _land.sim.arrivals.booking_ids():
		var bk := _land.sim.arrivals.get_booking(bid)
		min_party = mini(min_party, bk.party)
		if bk.party == min_party:
			pinned_kind = bk.kind
		if bk.kind == LandsideVehicle.Kind.BUS:
			bus_bookings += 1
	assert_int(pinned_kind).is_not_equal(LandsideVehicle.Kind.BUS)
	assert_int(bus_bookings).is_between(3, 4)

	# Large 30-pax flight schedules ~30% (9 pax) on DROP Airport Bus.
	var land_big := LandsideTestWorld.make(null, PassengerTestWorld.starts_with(2500, 3500), 31)
	land_big.sim.arrivals.schedule(PassengerTestWorld.FLIGHT, 30, ArrivalTypes.SHARES, false)
	var big_bus_pax := 0
	for bid in land_big.sim.arrivals.booking_ids():
		if land_big.sim.arrivals.get_booking(bid).kind == LandsideVehicle.Kind.BUS:
			big_bus_pax += 1
	assert_int(big_bus_pax).is_between(4, 12)
	land_big.free_all()

	# Step 6-pax world while both starter car berths remain blocked: the DROP bus
	# still reaches Lane.BUS_STOP and releases its passengers onto bus_stop.get_out[0].
	var bus_walks: Array[int] = []
	_land.sim.arrivals.released.connect(
		func(_bid: int, pid: int) -> void:
			var p := _land.sim.get_passenger(pid)
			if (
				p != null
				and not p.apron.is_empty()
				and p.apron[0].distance_to(STARTER.bus_stop.get_out[0]) < 0.05
			):
				bus_walks.append(pid)
	)
	for _i in 3500:
		_land.step()
		if bus_walks.size() >= bus_bookings:
			break
	assert_int(bus_walks.size()).is_equal(bus_bookings)


func test_arriving_bus_pickup_waiters_collected_while_curb_berths_blocked() -> void:
	_land = LandsideTestWorld.make(null, FlightSim.schedule_starts(3700), 41)
	# Permanently hold both starter car berths with unreleased DROP cars.
	for i in 2:
		var vid := _land.landside.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
		)
		var v := _land.landside.get_vehicle(vid)
		v.lane = LandsideVehicle.Lane.BERTH
		v.stop = i
		v.pos_mm = _land.landside.paths.berth_stand[i]
		v.stage = LandsideVehicle.Stage.DWELL
		v.stage_tick = 999999
	_land.landside._rederive()

	var door := _land.sim.layout.passenger_entrances[0]
	var waiters: Array[Passenger] = []
	for _i in 6:
		var p := PassengerArrivals.spawn(_land.sim, PassengerTestWorld.FLIGHT, 0)
		p.apron.clear()
		p.apron_mm = 0
		p.cleared = false
		p.at = _land.sim.layout.door_cell(_land.sim.grid, door)
		p.clear_path()
		p.arrival_stop_cap = 0
		p.wants_parked_car = false
		p.wants_bus_pickup = true
		_land.sim._set_stage(p, Passenger.Stage.TO_ROAD_EXIT)
		waiters.append(p)

	while waiters.any(
		func(p: Passenger) -> bool:
			return (
				p.stage == Passenger.Stage.TO_ROAD_EXIT or p.stage == Passenger.Stage.TO_BUS_PICKUP
			)
	):
		_land.step()

	for p in waiters:
		assert_int(p.stage).is_equal(Passenger.Stage.WAIT_BUS_PICKUP)
		var pt := p.apron_position()
		assert_float(pt.x).is_between(-24.25, -20.15)
		assert_float(pt.z).is_between(-59.48, -59.02)
		assert_str(StageWords.Words.new().stage(p.stage)).is_equal("Waiting for bus")

	var saw_pickup_bus := false
	for _i in 1500:
		_land.step()
		for vid in _land.landside.vehicle_ids():
			var v := _land.landside.get_vehicle(vid)
			if v.intent == LandsideVehicle.Intent.PICKUP and v.to_bus_stop:
				saw_pickup_bus = true
				assert_int(v.kind).is_equal(LandsideVehicle.Kind.BUS)
		if waiters.all(func(p: Passenger) -> bool: return _land.sim.get_passenger(p.id) == null):
			break

	assert_bool(saw_pickup_bus).is_true()
	for p in waiters:
		assert_object(_land.sim.get_passenger(p.id)).is_null()


func test_save_game_v57_round_trip_with_active_bus_stop_and_views_interpolation() -> void:
	assert_int(SaveGame.SAVE_VERSION).is_equal(57)
	assert_int(LandsideSnapshot.SAVE_VERSION).is_equal(15)
	assert_int(PassengerSim.SAVE_VERSION).is_equal(47)

	_main = SaveTestKit.boot(self, 77057)
	SaveTestKit.start_airport(_main)
	var flights: FlightSim = _main.get_node("FlightSim")
	var sim: PassengerSim = _main.get_node("PassengerSim")
	var landside: LandsideSim = _main.get_node("LandsideSim")
	var views: LandsideViews = _main.get_node("LandsideViews")
	for _i in 300:
		SaveTestKit.step(_main)
		if flights.opened_tick >= 0:
			break

	var bus_id := landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], true
	)
	var bus := landside.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = landside.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL
	bus.pickup_boarded = 3
	landside._rederive()
	views.sync()

	# Verify LandsideViews pose across Lane.BUS_STOP and |x| > 140 boundary.
	var pose_bus := views.pose_at(bus_id, 0.5)
	assert_vector(pose_bus.origin).is_equal_approx(
		Vector3(-27.0, 0.1, -55.6), Vector3(0.05, 0.1, 0.05)
	)
	var cross_id := landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
	)
	var cross := landside.get_vehicle(cross_id)
	cross.pos_mm = roundi((560.0 - 140.5) * 1000.0)
	views.sync()
	landside.step(flights.opened_tick + 1, true, _main.get_node("SimClock").rng)
	views.sync()
	var after_x := landside.world_position(cross).x
	assert_float(after_x).is_less_equal(140.0)
	var mid_pose := views.pose_at(cross_id, 0.5)
	assert_float(mid_pose.origin.x).is_equal_approx(0.5 * (140.5 + after_x), 0.01)
	assert_vector(mid_pose.origin).is_equal_approx(
		Vector3(0.5 * (140.5 + after_x), 0.1, -48.25), Vector3(0.02, 0.02, 0.02)
	)
	landside._remove(cross)
	views.sync()

	var fid := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var walker := PassengerArrivals.spawn(sim, fid, 0)
	walker.cleared = false
	walker.at = ReferenceTerminal.ENTRANCE_CELL + sim.site.starter_offset
	walker.clear_path()
	walker.wants_parked_car = false
	walker.wants_bus_pickup = true
	walker.apron = [Vector3(-27.0, 0.2, -59.16)] as Array[Vector3]
	walker.apron_mm = 0
	sim._set_stage(walker, Passenger.Stage.WAIT_BUS_PICKUP)

	assert_bool(SaveTestKit.save_game(_main).save_to_file(_save_path)).is_true()
	_loaded = SaveTestKit.boot(self, 77058)
	assert_bool(SaveTestKit.save_game(_loaded).load_from_file(_save_path)).is_true()

	var l_land: LandsideSim = _loaded.get_node("LandsideSim")
	var l_sim: PassengerSim = _loaded.get_node("PassengerSim")
	var l_bus := l_land.get_vehicle(bus_id)
	assert_object(l_bus).is_not_null()
	assert_int(l_bus.lane).is_equal(LandsideVehicle.Lane.BUS_STOP)
	assert_bool(l_bus.to_bus_stop).is_true()
	assert_int(l_land._bus_stop_holder).is_equal(bus_id)
	var l_walker := l_sim.get_passenger(walker.id)
	assert_object(l_walker).is_not_null()
	assert_int(l_walker.stage).is_equal(Passenger.Stage.WAIT_BUS_PICKUP)
	assert_bool(l_walker.wants_bus_pickup).is_true()

	# Verify old v56 save is cleanly refused.
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_save_path))
	raw["save_version"] = 56
	FileAccess.open(_save_path, FileAccess.WRITE).store_string(JSON.stringify(raw))
	var reject := SaveTestKit.boot(self, 77059)
	assert_bool(SaveTestKit.save_game(reject).load_from_file(_save_path)).is_false()
	reject.free()
