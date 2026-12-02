class_name TestRampCartStandClearance
extends GdUnitTestSuite
## Verifies drawn StaffCharacters Role.RAMP agents clear the parked and moving
## baggage_cart footprint by >= 0.35 m across transfer/wait/push/unload phases
## with 0 orphans.

const RAMP := StaffMember.Role.RAMP
const MIN_CLEARANCE_M := 0.35


static func _cart_clearance_m(world_pos: Vector3, cart_xform: Transform3D) -> float:
	var local := cart_xform.affine_inverse() * world_pos
	var dx := maxf(absf(local.x) - BaggageShuttle.CART_HALF_WIDTH_M, 0.0)
	var dz := maxf(absf(local.z) - BaggageShuttle.CART_HALF_LENGTH_M, 0.0)
	return Vector2(dx, dz).length()


func test_drawn_ramp_agent_clears_cart_bounds_through_shuttle_lifecycle() -> void:
	var w := BagTestWorld.make(self, 700)
	var desk := w.line()
	w.cart()
	var staff := auto_free(StaffSim.new()) as StaffSim
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.clock = w.clock
	pax.flights = w.flights
	pax.grid = w.grid
	pax.layout = TerminalLayout.new()
	pax.layout.rebuild(w.grid)
	pax.staff = staff
	staff.sim = pax
	var finances := auto_free(Finances.new()) as Finances
	finances.clock = w.clock
	finances.start_new_game()
	var dispatch := auto_free(RampDispatch.new()) as RampDispatch
	dispatch.bind(w.clock, staff, w.sim, w.flights, finances, null)
	var chars := auto_free(StaffCharacters.new()) as StaffCharacters
	chars.clock = w.clock
	chars.staff = staff
	chars.baggage = w.sim
	chars.flights = w.flights
	add_child(chars)
	var bviews := auto_free(BaggageViews.new()) as BaggageViews
	bviews.clock = w.clock
	bviews.sim = w.sim
	add_child(bviews)

	assert_vector(StaffCharacters.SHUTTLE_OFFSET).is_equal_approx(
		BaggageShuttle.SHUTTLE_OFFSET, Vector3.ONE * 0.001
	)
	var ramp_id := staff.hire(RAMP)
	var bag := w.sim.check_in(1, BagTestWorld.FLIGHT, desk, 0)
	w.run_to(bag.cutoff_tick)
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	chars.sync(true)
	bviews.sync(true)
	chars.draw()
	bviews.draw()
	var node := chars.node_for(ramp_id)
	assert_object(node).is_not_null()

	var saw_phases := {}
	for _i in 600:
		w.step()
		chars.draw()
		bviews.draw()
		if w.sim.shuttles().is_empty():
			break
		if shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM:
			continue
		saw_phases[shuttle.phase] = true
		var tick_xf := shuttle.pose_at(w.clock.tick, w.grid)
		var tick_pos := chars.tick_position(ramp_id, true)
		var tick_clear := _cart_clearance_m(tick_pos, tick_xf)
		(
			assert_float(tick_clear)
			. override_failure_message(
				(
					"tick phase %d agent pos %s too close to cart (%.3f m)"
					% [shuttle.phase, tick_pos, tick_clear]
				)
			)
			. is_greater_equal(MIN_CLEARANCE_M)
		)
		var cart_node := bviews.shuttle_node_for(shuttle.id)
		if cart_node != null:
			var draw_clear := _cart_clearance_m(node.position, cart_node.transform)
			(
				assert_float(draw_clear)
				. override_failure_message(
					(
						"drawn phase %d agent pos %s too close to cart (%.3f m)"
						% [shuttle.phase, node.position, draw_clear]
					)
				)
				. is_greater_equal(MIN_CLEARANCE_M)
			)
	assert_bool(saw_phases.has(BaggageShuttle.Phase.OUTBOUND)).is_true()
	assert_bool(saw_phases.has(BaggageShuttle.Phase.UNLOADING)).is_true()
	assert_bool(saw_phases.has(BaggageShuttle.Phase.RETURNING)).is_true()
