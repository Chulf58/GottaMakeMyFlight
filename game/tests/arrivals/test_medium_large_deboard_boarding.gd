class_name TestMediumLargeDeboardBoarding
extends GdUnitTestSuite
## End-to-end turnaround tests for decision 00b0b90b: full-load Medium (48 pax)
## and Large (120 pax) flights with docked jet bridges deboard cleanly and
## board 48/48 and 120/120 on-time waiting passengers with zero misses, and
## jet-bridge APRON walkers finish cleanly during DOORS_CLOSED grace.

const SITE := preload("res://build/terminal_site.tres")

var _world: PassengerTestWorld
var _gates: GateDesks
var _apron: ApronStand


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _world != null:
		_world.free_all()
		_world = null
	_gates = null
	_apron = null


func _setup_site_world(seed_value := 17, expand_airside := false) -> PassengerTestWorld:
	var grid := SiteGrid.new(SITE)
	assert_bool(StarterShell.place(grid, SITE.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid, SITE.starter_offset).ok).is_true()
	assert_bool(grid.apply(ReferenceTerminal.gate_desk_edit(SITE.starter_offset)).ok).is_true()
	if expand_airside:
		var extra: Array[BuildEdit] = []
		var off := SITE.starter_offset
		for y in range(ReferenceTerminal.FLOOR_MIN.y, ReferenceTerminal.AIRSIDE_MAX_Y + 1):
			for x in range(-2, ReferenceTerminal.FLOOR_MIN.x):
				extra.append(BuildEdit.paint_floor(Vector2i(x, y) + off, BuildGrid.FLOOR_TILE, 1))
		for y in range(ReferenceTerminal.FLOOR_MIN.y, ReferenceTerminal.AIRSIDE_MAX_Y + 1):
			extra.append(
				BuildEdit.remove_wall(
					Vector2i(ReferenceTerminal.FLOOR_MIN.x, y) + off, BuildGrid.Side.WEST
				)
			)
			extra.append(BuildEdit.place_wall(Vector2i(-2, y) + off, BuildGrid.Side.WEST))
		for x in range(-2, ReferenceTerminal.FLOOR_MIN.x):
			extra.append(
				BuildEdit.place_wall(
					Vector2i(x, ReferenceTerminal.FLOOR_MIN.y) + off, BuildGrid.Side.NORTH
				)
			)
			extra.append(
				BuildEdit.place_wall(
					Vector2i(x, ReferenceTerminal.AIRSIDE_MAX_Y) + off, BuildGrid.Side.SOUTH
				)
			)
		extra.append(
			BuildEdit.remove_wall(
				Vector2i(10, ReferenceTerminal.FLOOR_MIN.y) + off, BuildGrid.Side.NORTH
			)
		)
		extra.append(
			BuildEdit.place_object(
				&"exit_door", Vector2i(10, ReferenceTerminal.FLOOR_MIN.y) + off, 0
			)
		)
		for res in grid.apply_batch(extra):
			assert_bool(res.ok).is_true()
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(100000), seed_value)
	world.sim.site = SITE
	world.sim.auto_schedule = false
	world.flights.runway.size = PlaneClasses.LARGE
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(grid, world.flights)
	_apron = auto_free(ApronStand.new()) as ApronStand
	_apron.passengers = world.sim
	_apron.bind(grid, SITE, world.flights, _gates)
	assert_bool(world.flights.open_airport()).is_true()
	return world


func _waiting_departee(world: PassengerTestWorld, flight_id: String, at: Vector2i) -> Passenger:
	var p := world.passenger(world.sim.spawn_now(flight_id))
	ToiletTestLayout.calm(p)
	p.liquids = false
	p.alarm = false
	p.cleared = true
	p.stage = Passenger.Stage.TO_GATE
	p.at = at
	p.clear_path()
	p.apron = []
	p.apron_mm = 0
	return p


func _run_turnaround(
	plane_size: String,
	booked: int,
	arriving_count: int,
	seed_value: int,
	is_charter := false,
	stop_on_board := false
) -> Dictionary:
	_world = _setup_site_world(seed_value, booked > 48)
	var sim := _world.sim
	var terms := {
		"id": "TURN%d" % booked,
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 560,
		"plane_size": plane_size,
		"booked_passengers": booked,
		"fee_per_passenger": 35,
	}
	if is_charter:
		terms[FlightContract.ONE_OFF_DAY_KEY] = 0
	assert_str(_world.flights.accept_problem(terms)).is_empty()
	assert_bool(_world.flights.accept_contract(terms)).is_true()
	var contract := _world.flights.contract_of(terms["id"])
	var day := int(contract["first_day"])
	var occ := FlightTimetable.occurrence_id(terms["id"], day)
	var starts := FlightTimetable.starts_for(contract, day, _world.flights.epoch)
	var wait_cell: Vector2i = (
		_world.sim.layout.gate_desks.get("A", [SITE.starter_offset + Vector2i(14, 5)])[0]
	)
	var pre_wait := mini(booked, 48)
	var pre_spawn_start := maxi(1, starts[FlightSim.State.DEBOARDING] - pre_wait * 2 - 40)
	_world.run_to(pre_spawn_start)
	for _i in pre_wait:
		_waiting_departee(_world, occ, wait_cell)
		_world.step()
	_world.run_to(starts[FlightSim.State.DEBOARDING])
	var deboard_win := _world.flights.deboarding_window(occ)
	var board_win := _world.flights.boarding_window(occ)
	var pushback_tick := _world.flights.state_start(occ, FlightSim.State.PUSHBACK)
	PassengerArrivals.schedule_deboarding(sim, occ, arriving_count)

	var remaining_departees := booked - pre_wait
	var next_departee_tick := board_win.x + 20
	var last_deplane_tick := -1
	var first_board_tick := -1
	var overlap_ticks := 0
	var counted_arrivals := {}
	var roller_arrivals := 0
	while _world.clock.tick <= pushback_tick + 2:
		if remaining_departees > 0 and _world.clock.tick >= next_departee_tick:
			_waiting_departee(_world, occ, wait_cell)
			remaining_departees -= 1
			next_departee_tick += 10
		_world.step()
		var deplaning := 0
		var boarding_out := 0
		for id in sim.passenger_ids():
			var p := sim.get_passenger(id)
			if p.is_done():
				continue
			if p.is_arriving() and p.flight_id == occ:
				if not counted_arrivals.has(id):
					counted_arrivals[id] = true
					if QueueRipple.pulls_roller(p):
						roller_arrivals += 1
				if p.stage == Passenger.Stage.DEPLANING:
					deplaning += 1
			elif (
				p.is_departing()
				and p.flight_id == occ
				and p.stage in [Passenger.Stage.TO_EXIT, Passenger.Stage.APRON]
			):
				boarding_out += 1
				if first_board_tick < 0:
					first_board_tick = _world.clock.tick
		if deplaning > 0:
			last_deplane_tick = _world.clock.tick
			if boarding_out > 0:
				overlap_ticks += 1
		if (
			stop_on_board
			and first_board_tick >= 0
			and deplaning == 0
			and sim._arrival_schedule.is_empty()
		):
			break
		if sim.made_count() == booked and deplaning == 0 and sim._arrival_schedule.is_empty():
			break

	var res: Dictionary = sim.flight_results.get(occ, {})
	return {
		"deboard_win": deboard_win,
		"board_win": board_win,
		"last_deplane_tick": last_deplane_tick,
		"first_board_tick": first_board_tick,
		"overlap_ticks": overlap_ticks,
		"roller_arrivals": roller_arrivals,
		"arrivals_seen": counted_arrivals.size(),
		"made": int(res.get("made", 0)),
		"missed": int(res.get("missed", 0)),
	}


func test_full_load_medium_plane_deboards_cleanly_and_boards_48_of_48_with_zero_misses() -> void:
	var stats := _run_turnaround(PlaneClasses.MEDIUM, 48, 43, 29)
	print(
		(
			(
				"MEDIUM 48/43 (rollers=%d/%d): deboard=%s board=%s "
				+ "last_deplane=%d first_board=%d overlap=%d made=%d missed=%d"
			)
			% [
				stats["roller_arrivals"],
				stats["arrivals_seen"],
				stats["deboard_win"],
				stats["board_win"],
				stats["last_deplane_tick"],
				stats["first_board_tick"],
				stats["overlap_ticks"],
				stats["made"],
				stats["missed"],
			]
		)
	)
	assert_int(stats["roller_arrivals"]).is_greater(0)
	assert_int(stats["overlap_ticks"]).is_equal(0)
	assert_int(stats["first_board_tick"]).is_greater(stats["last_deplane_tick"])
	assert_int(stats["last_deplane_tick"]).is_less_equal((stats["board_win"] as Vector2i).x)
	assert_int(stats["made"]).is_equal(48)
	assert_int(stats["missed"]).is_equal(0)


func test_full_load_large_plane_deboards_cleanly_and_boards_120_of_120_with_zero_misses() -> void:
	var stats := _run_turnaround(PlaneClasses.LARGE, 120, 108, 41)
	print(
		(
			(
				"LARGE 120/108 (rollers=%d/%d): deboard=%s board=%s "
				+ "last_deplane=%d first_board=%d overlap=%d made=%d missed=%d"
			)
			% [
				stats["roller_arrivals"],
				stats["arrivals_seen"],
				stats["deboard_win"],
				stats["board_win"],
				stats["last_deplane_tick"],
				stats["first_board_tick"],
				stats["overlap_ticks"],
				stats["made"],
				stats["missed"],
			]
		)
	)
	assert_int(stats["roller_arrivals"]).is_greater(0)
	assert_int(stats["overlap_ticks"]).is_equal(0)
	assert_int(stats["last_deplane_tick"]).is_less((stats["board_win"] as Vector2i).y)
	assert_int(stats["made"]).is_equal(120)
	assert_int(stats["missed"]).is_equal(0)


func test_medium_and_large_charters_deboard_before_boarding_with_zero_overlap() -> void:
	var med := _run_turnaround(PlaneClasses.MEDIUM, 48, 43, 53, true, true)
	print(
		(
			(
				"CHARTER MEDIUM 48/43 (rollers=%d/%d): deboard=%s board=%s "
				+ "last_deplane=%d first_board=%d overlap=%d"
			)
			% [
				med["roller_arrivals"],
				med["arrivals_seen"],
				med["deboard_win"],
				med["board_win"],
				med["last_deplane_tick"],
				med["first_board_tick"],
				med["overlap_ticks"],
			]
		)
	)
	assert_int(med["roller_arrivals"]).is_greater(0)
	assert_int(med["overlap_ticks"]).is_equal(0)
	assert_int(med["first_board_tick"]).is_greater(med["last_deplane_tick"])
	_world.free_all()
	_world = null

	var large := _run_turnaround(PlaneClasses.LARGE, 72, 64, 67, true, true)
	print(
		(
			(
				"CHARTER LARGE 72/64 (rollers=%d/%d): deboard=%s board=%s "
				+ "last_deplane=%d first_board=%d overlap=%d"
			)
			% [
				large["roller_arrivals"],
				large["arrivals_seen"],
				large["deboard_win"],
				large["board_win"],
				large["last_deplane_tick"],
				large["first_board_tick"],
				large["overlap_ticks"],
			]
		)
	)
	assert_int(large["roller_arrivals"]).is_greater(0)
	assert_int(large["first_board_tick"]).is_greater(large["last_deplane_tick"])
	assert_int(large["overlap_ticks"]).is_equal(0)


func test_docked_jetbridge_walker_in_apron_finishes_during_doors_closed_grace() -> void:
	_world = _setup_site_world(13)
	var terms := {
		"id": "GRACE1",
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 420,
		"plane_size": PlaneClasses.LARGE,
		"booked_passengers": 60,
		"fee_per_passenger": 35,
	}
	assert_bool(_world.flights.accept_contract(terms)).is_true()
	var contract := _world.flights.contract_of("GRACE1")
	var day := int(contract["first_day"])
	var occ := FlightTimetable.occurrence_id("GRACE1", day)
	var starts := FlightTimetable.starts_for(contract, day, _world.flights.epoch)
	var doors := starts[FlightSim.State.DOORS_CLOSED]
	var pushback := starts[FlightSim.State.PUSHBACK]
	_world.run_to(doors - 25)

	var exit_id: int = _world.sim.layout.open_exits_for(_world.grid, "A")[0]
	var p := _waiting_departee(_world, occ, _world.sim.layout.door_cell(_world.grid, exit_id))
	p.exit_object = exit_id
	PassengerGates.step_out(_world.sim, p)
	assert_int(p.stage).is_equal(Passenger.Stage.APRON)

	_world.run_to(doors + 2)
	assert_int(p.stage).is_equal(Passenger.Stage.APRON)
	assert_int(_world.sim.missed_count()).is_equal(0)

	_world.run_to(pushback + 1)
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)
	assert_int(_world.sim.made_count()).is_equal(1)
	assert_int(_world.sim.missed_count()).is_equal(0)
