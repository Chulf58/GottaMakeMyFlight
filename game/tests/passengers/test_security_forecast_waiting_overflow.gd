class_name TestSecurityForecastWaitingOverflow
extends GdUnitTestSuite

const CROWD_CELL := Vector2i(16, 12)

var _worlds: Array[PassengerTestWorld] = []
var _sec_worlds: Array[SecurityTestWorld] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	SecurityForecast.every_tick = false
	SecurityForecast.end_boundary()
	for w in _sec_worlds:
		w.world.free_all()
	_sec_worlds.clear()
	for world in _worlds:
		world.free_all()
	_worlds.clear()


func _build_basic_overflow_world() -> Dictionary:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid, true)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)
	world.run_to(30)
	var sim := world.sim

	var guests: Array[Passenger] = []
	var pre_pax: Array[Passenger] = []
	for i in 4:
		var g := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
		g.hunger = 80
		g.cafe_cooldown = 0
		g.carry_on = i % 2
		g.liquids = (i == 2)
		g.alarm = false
		g.stage = Passenger.Stage.TO_SECURITY
		g.service_end = world.clock.tick
		g.at = CROWD_CELL
		g.clear_path()
		if sim.cafes.try_visit(g):
			guests.append(g)

	for _i in 40:
		world.step()

	for i in 54:
		if i % 5 == 0 and pre_pax.size() < 8:
			var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
			p.hunger = 0
			p.cafe_cooldown = 1000000
			p.carry_on = i % 2
			p.liquids = (i % 10 == 0)
			p.alarm = false
			p.late = true
			p.stage = Passenger.Stage.CHECKIN_QUEUE if i % 2 == 0 else Passenger.Stage.TO_CHECKIN
			p.service_end = 0
			p.at = Vector2i(8 + (i % 4), 13)
			p.clear_path()
			pre_pax.append(p)
		elif i % 11 == 0 and pre_pax.size() < 12:
			var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
			p.hunger = 0
			p.cafe_cooldown = 1000000
			p.carry_on = i % 2
			p.liquids = false
			p.alarm = false
			p.late = true
			p.stage = Passenger.Stage.CHECKIN
			p.service_end = sim.tick + 10 + i
			p.at = Vector2i(10, 12)
			p.clear_path()
			pre_pax.append(p)
		else:
			var q := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
			q.hunger = 0
			q.cafe_cooldown = 1000000
			q.carry_on = i % 3
			q.liquids = (i % 7 == 0)
			q.alarm = (i % 13 == 0)
			q.stage = Passenger.Stage.TO_SECURITY
			q.service_end = world.clock.tick
			q.at = CROWD_CELL
			q.clear_path()

	for _i in 12:
		world.step()
	sim.mark_changed()
	return {"world": world, "guests": guests, "pre_pax": pre_pax}


func _collect_basic_asks(
	sim: PassengerSim, guests: Array[Passenger], pre_pax: Array[Passenger]
) -> Array:
	var asks := []
	for p in pre_pax:
		for st: int in sim.layout.scanners:
			var walk_mm := Passenger.octile_mm(p.path_end(), sim.layout.passages[st][0])
			var join := sim.tick + p.pace_ticks(walk_mm) + 1
			asks.append({"p": p, "st": st, "join": join})
	for g in guests:
		var v := sim.cafes.visit_of(g.id)
		if v == null:
			continue
		var cells := [v.seat["approach"]]
		if g.at != v.seat["approach"]:
			cells.append(g.at)
		for cell in cells:
			var after := VisitForecast._leaving(g, cell, Passenger.Stage.TO_SECURITY)
			after.boarding_tick = 0
			for st: int in sim.layout.scanners:
				var walk_mm := sim.routes.walk_mm(cell, sim.layout.passages[st][0])
				if walk_mm < JourneyForecast.NEVER_MM:
					var join := after.pace_ticks(walk_mm) + 1
					asks.append({"p": after, "st": st, "join": join})
	return asks


func _assert_asks_and_population_parity(sim: PassengerSim, asks: Array) -> void:
	SecurityForecast.every_tick = true
	var exact_asks := []
	for ask: Dictionary in asks:
		exact_asks.append(SecurityForecast.clearance(sim, ask["st"], ask["p"], ask["join"]))
	var exact_tight := LateCount.tightest_overall(sim)
	var exact_pop := {}
	for st: int in sim.layout.scanners:
		var ids := []
		for p in sim._passengers:
			if p.station == st:
				ids.append(p.id)
		exact_pop[st] = SecurityForecast.clearances(sim, st, ids)
	var exact_wait := {}
	SecurityForecast._waiting_memo = []
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			exact_wait[p.id] = SecurityForecast.clearance(
				sim, sim.layout.scanners[0], p, sim.tick + 1
			)
	SecurityForecast.every_tick = false

	SecurityForecast.begin_boundary(sim)
	var cached_tight := LateCount.tightest_overall(sim)
	var cached_pop := {}
	for st: int in sim.layout.scanners:
		var ids := []
		for p in sim._passengers:
			if p.station == st:
				ids.append(p.id)
		cached_pop[st] = SecurityForecast.clearances(sim, st, ids)
	var cached_wait := {}
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			cached_wait[p.id] = SecurityForecast.clearance(
				sim, sim.layout.scanners[0], p, sim.tick + 1
			)
	var cached_asks := []
	for ask: Dictionary in asks:
		cached_asks.append(SecurityForecast.clearance(sim, ask["st"], ask["p"], ask["join"]))
	SecurityForecast.end_boundary()

	assert_dict(cached_tight).is_equal(exact_tight)
	for st: int in sim.layout.scanners:
		assert_dict(cached_pop[st]).is_equal(exact_pop[st])
	assert_dict(cached_wait).is_equal(exact_wait)
	for i in asks.size():
		assert_int(int(cached_asks[i])).is_equal(int(exact_asks[i]))


func test_basic_scanners_waiting_overflow_parity_with_candidates() -> void:
	var built := _build_basic_overflow_world()
	var world: PassengerTestWorld = built["world"]
	var sim := world.sim
	var waiting_n := 0
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			waiting_n += 1
	assert_int(waiting_n).is_greater_equal(25)
	var asks := _collect_basic_asks(sim, built["guests"], built["pre_pax"])
	assert_int(asks.size()).is_greater_equal(24)
	_assert_asks_and_population_parity(sim, asks)


func test_lane_scanners_waiting_overflow_parity_with_bag_pending_and_carry_on() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 18))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(11, 17), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(11, 0), 0)
	SecurityLaneBuilder.build(grid, Vector2i(7, 6), 0, SecurityLanes.RIGHT)
	SecurityLaneBuilder.build(grid, Vector2i(15, 6), 0, SecurityLanes.RIGHT)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(3000, 6000), 19)
	_worlds.append(world)
	world.run_to(30)
	var sim := world.sim
	StaffTestKit.send_helper(world.staff, sim.layout.scanners[0], Vector2i(2, 4))

	var pre_pax: Array[Passenger] = []
	for i in 76:
		var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.hunger = 0
		p.cafe_cooldown = 1000000
		p.carry_on = i % 3
		p.liquids = (i % 3 != 0)
		p.alarm = (i % 7 == 0)
		p.late = (i % 2 == 0)
		if i < 64:
			p.stage = Passenger.Stage.TO_SECURITY
			p.service_end = world.clock.tick
			p.at = Vector2i(11, 14)
			p.clear_path()
		elif i < 72:
			p.stage = Passenger.Stage.TO_CHECKIN
			p.service_end = 0
			p.at = Vector2i(4 + (i % 6), 15)
			p.clear_path()
			pre_pax.append(p)
		else:
			p.stage = Passenger.Stage.CHECKIN
			p.service_end = sim.tick + 12 + i
			p.at = Vector2i(11, 15)
			p.clear_path()
			pre_pax.append(p)

	for _i in 10:
		world.step()
	sim.mark_changed()

	var waiting_n := 0
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			waiting_n += 1
	assert_int(waiting_n).is_greater_equal(25)

	var asks := []
	for p in pre_pax:
		for st: int in sim.layout.scanners:
			var join := sim.tick + 8 + (p.id % 5) * 4
			asks.append({"p": p, "st": st, "join": join})

	_assert_asks_and_population_parity(sim, asks)


func _non_roller_id(start: int) -> int:
	var id := start
	var probe := Passenger.new()
	probe.carry_on = 1
	while true:
		probe.id = id
		if SecurityLooks.bag_kind(probe, 0) != SecurityLooks.Kind.ROLLER:
			return id
		id += 1
	return id


func test_pf_key_bag_pending_and_carry_on_non_aliasing() -> void:
	var sec := SecurityTestWorld.make(true, 31)
	_sec_worlds.append(sec)
	var sim := sec.world.sim
	var line_len := sim.layout.line_of(sec.station).size()
	for i in line_len + 6:
		var wid := sec.send(i % 2, i % 4 == 0, false)
		sec.world.passenger(wid).late = true
		sec.world.step()
	sim.mark_changed()

	var id_a := _non_roller_id(9000)
	var id_b := _non_roller_id(id_a + 1)

	var p_zero := Passenger.new()
	p_zero.id = id_a
	p_zero.carry_on = 0
	p_zero.liquids = false
	p_zero.late = true
	p_zero.stage = Passenger.Stage.TO_CHECKIN
	p_zero.at = Vector2i(5, 14)

	var p_clean := Passenger.new()
	p_clean.id = id_b
	p_clean.carry_on = 1
	p_clean.liquids = false
	p_clean.late = true
	p_clean.stage = Passenger.Stage.TO_CHECKIN
	p_clean.at = Vector2i(5, 14)

	var p_bag := Passenger.new()
	p_bag.id = _non_roller_id(id_b + 1)
	p_bag.carry_on = 1
	p_bag.liquids = true
	p_bag.bag_resolved = false
	p_bag.late = true
	p_bag.stage = Passenger.Stage.TO_CHECKIN
	p_bag.at = Vector2i(5, 14)

	var join := sim.tick + 12
	SecurityForecast.every_tick = true
	var exp_zero := SecurityForecast.clearance(sim, sec.station, p_zero, join)
	var exp_clean := SecurityForecast.clearance(sim, sec.station, p_clean, join)
	var exp_bag := SecurityForecast.clearance(sim, sec.station, p_bag, join)
	SecurityForecast.every_tick = false

	SecurityForecast.begin_boundary(sim)
	var got_zero := SecurityForecast.clearance(sim, sec.station, p_zero, join)
	var got_clean := SecurityForecast.clearance(sim, sec.station, p_clean, join)
	var got_bag := SecurityForecast.clearance(sim, sec.station, p_bag, join)
	SecurityForecast.end_boundary()

	assert_int(got_zero).is_equal(exp_zero)
	assert_int(got_clean).is_equal(exp_clean)
	assert_int(got_bag).is_equal(exp_bag)
	assert_int(got_clean).is_not_equal(got_zero)
	assert_int(got_bag).is_not_equal(got_clean)


func test_station_queue_set_off_cache_parity_non_aliasing_and_route_invalidation() -> void:
	var sec := SecurityTestWorld.make(true, 41)
	_sec_worlds.append(sec)
	var sim := sec.world.sim
	for _i in 3:
		sec.send(1, false, false)
		sec.world.run_to(sec.world.clock.tick + 6)
	var q := sim._queue(sec.station)
	var line := sim.layout.line_of(sec.station)
	var known := {}
	var from := Vector2i(2, 13)
	var slot := StationQueue.size_of(q)

	var uncached := StationQueue.set_off(sim.grid, q, line, sim._by_id, from, slot)
	var cached_1 := StationQueue.set_off(
		sim.grid, q, line, sim._by_id, from, slot, known, sec.station
	)
	assert_array(cached_1).is_equal(uncached)
	assert_bool(known.has(sec.station)).is_true()

	cached_1.append(Vector2i(99, 99))
	var cached_2 := StationQueue.set_off(
		sim.grid, q, line, sim._by_id, from, slot, known, sec.station
	)
	assert_array(cached_2).is_equal(uncached)

	var wall_res := sim.grid.apply(BuildEdit.place_wall(Vector2i(3, 13), BuildGrid.Side.WEST))
	assert_bool(wall_res.ok).is_true()
	var after_uncached := StationQueue.set_off(sim.grid, q, line, sim._by_id, from, slot)
	var after_cached := StationQueue.set_off(
		sim.grid, q, line, sim._by_id, from, slot, known, sec.station
	)
	assert_array(after_cached).is_equal(after_uncached)


func test_end_boundary_leaves_no_orphans_or_cyclic_refs() -> void:
	var built := _build_basic_overflow_world()
	var world: PassengerTestWorld = built["world"]
	var sim := world.sim
	var asks := _collect_basic_asks(sim, built["guests"], built["pre_pax"])

	# Warm up once before sampling OBJECT_COUNT.
	SecurityForecast.begin_boundary(sim)
	LateCount.tightest_overall(sim)
	for ask: Dictionary in asks:
		SecurityForecast.clearance(sim, ask["st"], ask["p"], ask["join"])
	SecurityForecast.end_boundary()

	var before := Performance.get_monitor(Performance.OBJECT_COUNT)
	for _round in 4:
		SecurityForecast.begin_boundary(sim)
		LateCount.tightest_overall(sim)
		for ask: Dictionary in asks:
			SecurityForecast.clearance(sim, ask["st"], ask["p"], ask["join"])
		SecurityForecast.end_boundary()
	var after := Performance.get_monitor(Performance.OBJECT_COUNT)
	assert_float(after).is_less_equal(before)
