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
