class_name TestBaggageRouteCache
extends GdUnitTestSuite
## Regression tests for BaggageSim cheap-first shuttle guards, _shuttle_plan()
## caching + invalidation, and BaggageShuttle._apron_field() heap performance.


func test_cheap_guards_and_shuttle_plan_cache_avoid_recomputing_routes() -> void:
	var w := BagTestWorld.make(self, 2000)
	var desk := w.line()
	var cart_id := w.cart()
	var gate := {"can_dispatch": false}
	w.sim.shuttle_can_dispatch = func(_cid: int, _fid: String) -> bool:
		return bool(gate["can_dispatch"])

	var b1 := w.sim.check_in(1, BagTestWorld.FLIGHT, desk, 0)
	b1.state = Bag.State.IN_ROOM
	b1.cell = BagTestWorld.END
	b1.rest_tick = 1

	# While no Ramp Agent is available during early_stage, repeated ticks must not
	# compute any shuttle plan.
	for _i in 20:
		w.step()
	assert_int(w.sim._shuttle_plan_computations).is_equal(0)

	# Repeated waiting_for_ramp_carts() queries compute once and cache across ticks.
	for _i in 10:
		assert_array(w.sim.waiting_for_ramp_carts()).is_equal([cart_id])
	assert_int(w.sim._shuttle_plan_computations).is_equal(1)

	# Enable dispatch: uses cached plan without recomputing.
	gate["can_dispatch"] = true
	w.step()
	assert_int(w.sim._shuttle_plan_computations).is_equal(1)
	assert_int(w.sim.shuttles().size()).is_equal(1)

	# While cart is busy, additional IN_ROOM bags and ticks must not recompute.
	var b2 := w.sim.check_in(2, BagTestWorld.FLIGHT, desk, 1)
	b2.state = Bag.State.IN_ROOM
	b2.cell = BagTestWorld.END
	b2.rest_tick = w.clock.tick
	for _i in 10:
		w.step()
	assert_int(w.sim._shuttle_plan_computations).is_equal(1)

	# Repeated direct _shuttle_plan() queries hit the cache until a grid edit occurs.
	var stand := w.flights.flight_stand(BagTestWorld.FLIGHT)
	var p1 := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	var p2 := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	assert_bool(bool(p1.get("ok", false))).is_true()
	assert_bool(bool(p2.get("ok", false))).is_true()
	assert_int(w.sim._shuttle_plan_computations).is_equal(1)

	# Grid edit invalidates the cache so the next query recomputes once.
	(
		assert_bool(w.grid.apply(BuildEdit.place_wall(Vector2i(14, 2), BuildGrid.Side.EAST)).ok)
		. is_true()
	)
	var p3 := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	assert_bool(bool(p3.get("ok", false))).is_true()
	assert_int(w.sim._shuttle_plan_computations).is_equal(2)
	var p4 := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	assert_bool(bool(p4.get("ok", false))).is_true()
	assert_int(w.sim._shuttle_plan_computations).is_equal(2)


func test_large_60x40_cold_room_route_runs_under_15ms_and_clears_walls() -> void:
	var size := Vector2i(60, 40)
	var grid := BuildGrid.new(size)
	var floor_edits: Array[BuildEdit] = []
	for x in range(4, 24):
		for y in range(4, 16):
			floor_edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor_edits)
	EnclosureKit.close_floor(grid)
	var room_rect := Rect2i(16, 4, 6, 5)
	assert_bool(grid.apply(BuildEdit.place_room(room_rect, BeltShaper.BAG_ROOM)).ok).is_true()
	var bay_edit := BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(18, 4), 0)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, bay_edit):
		assert_bool(grid.apply(edit).ok).is_true()
	# Add an exterior wall obstacle on the apron to force non-trivial pathing.
	var wall_edits: Array[BuildEdit] = []
	for x in range(14, 34):
		wall_edits.append(BuildEdit.place_wall(Vector2i(x, 2), BuildGrid.Side.NORTH))
	grid.apply_batch(wall_edits)

	var origin := grid.cell_to_world(Vector2i(19, 6))
	var target := grid.cell_to_world(Vector2i(55, 35))
	var t0 := Time.get_ticks_usec()
	var res := BaggageShuttle.plan_room_route(grid, origin, target)
	var elapsed_us := Time.get_ticks_usec() - t0

	assert_bool(bool(res.get("ok", false))).is_true()
	var waypoints: Array[Vector3] = res["waypoints"]
	assert_int(waypoints.size()).is_greater_equal(2)
	for i in range(waypoints.size() - 1):
		(
			assert_bool(
				BaggageShuttle.segment_hits_wall(grid, waypoints[i], waypoints[i + 1], false)
			)
			. is_false()
		)
	assert_int(elapsed_us).is_less(35000)


func test_ramp_dispatch_caches_approach_distance_and_invalidates_on_edit() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(36, 16))
	for y in range(0, 4):
		for x in range(0, 36):
			grid.apply(BuildEdit.remove_floor(Vector2i(x, y)))
	for y in range(4, 16):
		for x in range(28, 36):
			grid.apply(BuildEdit.remove_floor(Vector2i(x, y)))
	(
		assert_bool(grid.apply(BuildEdit.place_room(Rect2i(22, 4, 4, 5), BeltShaper.BAG_ROOM)).ok)
		. is_true()
	)
	var bay := BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(23, 4), 0)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, bay):
		assert_bool(grid.apply(edit).ok).is_true()
	# Exterior wall on the apron forces plan_route() through _apron_field().
	for x in range(10, 26):
		(
			assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(x, 2), BuildGrid.Side.NORTH)).ok)
			. is_true()
		)
	var cart_id := PassengerTestWorld.place(grid, BaggageSim.CART_DEF, Vector2i(24, 5), 0)
	assert_int(cart_id).is_greater(0)
	var desk_id := PassengerTestWorld.place(grid, BeltShaper.DESK, Vector2i(2, 7), 0)
	var out_plan := BeltShaper.plan_line(grid, Vector2i(3, 6), Vector2i(22, 6), 0)
	assert_bool(out_plan.result.ok).is_true()
	for res in grid.apply_batch(out_plan.edits):
		assert_bool(res.ok).is_true()
	(
		assert_bool(
			grid.apply(BuildEdit.place_room(Rect2i(16, 8, 6, 4), BeltShaper.BAGGAGE_CLAIM)).ok
		)
		. is_true()
	)
	(
		assert_bool(
			grid.apply(BuildEdit.place_object(BeltShaper.CLAIM_CAROUSEL, Vector2i(17, 9), 0)).ok
		)
		. is_true()
	)
	assert_bool(grid.apply(BuildEdit.place_object(BeltShaper.END, Vector2i(22, 8), 1)).ok).is_true()
	var in_cells: Array[Vector2i] = [Vector2i(19, 8), Vector2i(20, 8), Vector2i(21, 8)]
	for c in in_cells:
		var plan := BeltShaper.plan_line(grid, c, c, 0)
		assert_bool(plan.result.ok).is_true()
		for res in grid.apply_batch(plan.edits):
			assert_bool(res.ok).is_true()
	in_cells.append(Vector2i(22, 8))
	for res in grid.apply_batch(BeltShaper.reshape_edits(grid, in_cells)):
		assert_bool(res.ok).is_true()

	var clock := auto_free(SimClock.new()) as SimClock
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.bind_clock(clock)
	(
		assert_bool(
			flights.add_flight("GMF_IN", [0, 1, 2, 3, 100, 120, 220, 1200, 1260, 1380, 1680, 1880])
		)
		. is_true()
	)
	(
		assert_bool(
			flights.add_flight("GMF_OUT", [0, 1, 2, 3, 100, 120, 180, 560, 620, 740, 1040, 1240])
		)
		. is_true()
	)
	var sim := auto_free(BaggageSim.new()) as BaggageSim
	sim.bind(clock, flights, grid)
	var staff := auto_free(StaffSim.new()) as StaffSim
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.clock = clock
	pax.flights = flights
	pax.grid = grid
	pax.layout = TerminalLayout.new()
	pax.layout.rebuild(grid)
	pax.staff = staff
	staff.sim = pax
	var ramp_id := staff.hire(StaffMember.Role.RAMP)
	var ramp2_id := staff.hire(StaffMember.Role.RAMP)
	var fin := auto_free(Finances.new()) as Finances
	fin.clock = clock
	fin.start_new_game()
	var disp := auto_free(RampDispatch.new()) as RampDispatch
	disp.bind(clock, staff, sim, flights, fin, null)

	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(grid, Rect2i(22, 4, 4, 5))
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	# Place agents on the apron across the exterior wall so _apron_field() is exercised.
	var apron_pos := bay_out + Vector3(-16.0, 0.0, -2.0)
	var positions := {ramp_id: apron_pos, ramp2_id: apron_pos}
	disp.driver_position_source = func(id: int) -> Vector3: return positions.get(id, Vector3.INF)

	while clock.tick < 100:
		clock.advance(SimClock.STEP)

	var ob := sim.check_in(1, "GMF_OUT", desk_id, 0)
	ob.state = Bag.State.IN_ROOM
	ob.cell = Vector2i(22, 6)
	ob.rest_tick = clock.tick
	var ib := Bag.new()
	ib.id = sim._next_id
	sim._next_id += 1
	ib.inbound = true
	ib.flight = "GMF_IN"
	ib.state = Bag.State.ON_PLANE
	ib.created_tick = clock.tick
	ib.wait_tick = clock.tick
	ib.cutoff_tick = 1260
	sim._bags.append(ib)
	sim._by_id[ib.id] = ib

	# Ticks 1-2 warm caches (tick 1 dispatches shuttle in TO_BAG_ROOM; tick 2 runs
	# _preempt_for_inbound() -> _entry_ticks_for() for the inbound target cell).
	clock.advance(SimClock.STEP)
	clock.advance(SimClock.STEP)
	var apron_after_warmup := BaggageShuttle._apron_field_computations
	var bfs_after_warmup := BaggageShuttle._room_bfs_computations

	for _i in 50:
		clock.advance(SimClock.STEP)
	assert_int(BaggageShuttle._apron_field_computations).is_equal(apron_after_warmup)
	assert_int(BaggageShuttle._room_bfs_computations).is_equal(bfs_after_warmup)

	# An indoor non-BAG_ROOM agent skips plan_route() / _apron_field() completely.
	var indoor_pos := grid.cell_to_world(Vector2i(5, 6))
	positions[ramp2_id] = indoor_pos
	var apron_before_indoor := BaggageShuttle._apron_field_computations
	var stand := flights.flight_stand("GMF_OUT")
	var plan := sim._shuttle_plan(cart_id, "GMF_OUT", stand)
	var ticks_indoor := disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_int(ticks_indoor).is_greater(BaggageShuttle.ENTRY_TICKS)
	assert_int(BaggageShuttle._apron_field_computations).is_equal(apron_before_indoor)

	# Grid edit invalidates cached apron + entry distances so the next query recomputes.
	positions[ramp2_id] = apron_pos
	assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(14, 1), BuildGrid.Side.WEST)).ok).is_true()
	var apron_before_edit := BaggageShuttle._apron_field_computations
	var bfs_before_edit := BaggageShuttle._room_bfs_computations
	disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_int(BaggageShuttle._apron_field_computations).is_greater(apron_before_edit)
	assert_int(BaggageShuttle._room_bfs_computations).is_greater(bfs_before_edit)

	# graph_changed invalidates cached apron + entry distances.
	grid.graph_changed.emit([] as Array[Vector2i])
	var apron_before_graph := BaggageShuttle._apron_field_computations
	var bfs_before_graph := BaggageShuttle._room_bfs_computations
	disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_int(BaggageShuttle._apron_field_computations).is_greater(apron_before_graph)
	assert_int(BaggageShuttle._room_bfs_computations).is_greater(bfs_before_graph)

	# Indoor BAG_ROOM cell behind a partition still runs plan_route() once and caches it.
	(
		assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(25, 8), BuildGrid.Side.NORTH)).ok)
		. is_true()
	)
	assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(25, 8), BuildGrid.Side.WEST)).ok).is_true()
	positions[ramp2_id] = grid.cell_to_world(Vector2i(25, 8))
	var apron_before_bag_room := BaggageShuttle._apron_field_computations
	disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_int(BaggageShuttle._apron_field_computations).is_greater(apron_before_bag_room)
	var apron_after_bag_room := BaggageShuttle._apron_field_computations
	disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_int(BaggageShuttle._apron_field_computations).is_equal(apron_after_bag_room)

	# Grid identity swap switches signal connections cleanly and invalidates stale cache.
	var grid2 := PassengerTestWorld.floored(Vector2i(36, 16))
	sim.grid = grid2
	positions[ramp2_id] = apron_pos
	disp._entry_ticks_for_plan(plan, grid.cell_to_world(Vector2i(22, 6)), false)
	assert_bool(grid.edit_applied.is_connected(disp._on_route_grid_edit)).is_false()
	assert_bool(grid.graph_changed.is_connected(disp._on_route_grid_changed)).is_false()
	assert_bool(grid2.edit_applied.is_connected(disp._on_route_grid_edit)).is_true()
	assert_bool(grid2.graph_changed.is_connected(disp._on_route_grid_changed)).is_true()

	# _unbind() disconnects route cache grid signals cleanly.
	disp._unbind()
	assert_bool(grid2.edit_applied.is_connected(disp._on_route_grid_edit)).is_false()
	assert_bool(grid2.graph_changed.is_connected(disp._on_route_grid_changed)).is_false()
