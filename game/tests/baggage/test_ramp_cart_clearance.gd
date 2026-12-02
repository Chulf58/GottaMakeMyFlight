class_name TestRampCartClearance
extends GdUnitTestSuite
## Verifies ramp worker stand/work positions clear the 1x2 baggage_cart mesh
## bounds ([-0.42, 0.42] x [-0.90, 0.90]) by >= 0.35 m across all 4 facings
## and shuttle phases without orphan nodes.

const MIN_CLEARANCE_M := 0.35


static func _signed_distance_to_cart_box(world_pos: Vector3, cart_xform: Transform3D) -> float:
	var local := cart_xform.affine_inverse() * world_pos
	var dx := maxf(absf(local.x) - BaggageShuttle.CART_HALF_WIDTH_M, 0.0)
	var dz := maxf(absf(local.z) - BaggageShuttle.CART_HALF_LENGTH_M, 0.0)
	var out_dist := Vector2(dx, dz).length()
	if out_dist > 0.0:
		return out_dist
	var inside_x := BaggageShuttle.CART_HALF_WIDTH_M - absf(local.x)
	var inside_z := BaggageShuttle.CART_HALF_LENGTH_M - absf(local.z)
	return -minf(inside_x, inside_z)


func test_cart_clear_pos_clears_rotated_cart_bounds_for_all_four_facings() -> void:
	var cart_world := Vector3(12.5, 0.0, 9.0)
	var dirs := [
		Vector3(2.0, 0.0, 0.0),
		Vector3(-2.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 2.5),
		Vector3(0.0, 0.0, -2.5),
		Vector3(1.5, 0.0, 1.8),
		Vector3(-1.4, 0.0, 1.9),
		Vector3(1.6, 0.0, -1.7),
		Vector3(-1.2, 0.0, -2.1),
		Vector3(0.1, 0.0, 0.1),
	]
	for facing in 4:
		var yaw := -float(facing) * PI * 0.5
		var cart_xform := Transform3D(Basis(Vector3.UP, yaw), cart_world)
		var handle_pos := cart_xform * BaggageShuttle.SHUTTLE_OFFSET
		assert_float(_signed_distance_to_cart_box(handle_pos, cart_xform)).is_greater_equal(
			MIN_CLEARANCE_M
		)
		for d: Vector3 in dirs:
			var stand_pos := BaggageShuttle.cart_clear_pos(cart_world, yaw, cart_world + d)
			var clear_m := _signed_distance_to_cart_box(stand_pos, cart_xform)
			(
				assert_float(clear_m)
				. override_failure_message(
					"facing %d dir %s clearance %.3f m" % [facing, d, clear_m]
				)
				. is_greater_equal(MIN_CLEARANCE_M)
			)


func test_live_shuttle_agent_poses_stay_clear_of_cart_across_all_phases() -> void:
	var w := BagTestWorld.make(self, 700)
	var desk := w.line()
	w.cart()
	var bag := w.sim.check_in(1, BagTestWorld.FLIGHT, desk, 0)
	w.run_to(bag.cutoff_tick)
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	var min_clear := INF
	var checked := 0
	for _i in 600:
		w.step()
		if w.sim.shuttles().is_empty():
			break
		if (
			shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM
			and w.clock.tick < shuttle.transfer_start_tick - 1
		):
			continue
		var cart_xf := shuttle.pose_at(w.clock.tick, w.grid)
		var pose := shuttle.agent_pose_at(w.clock.tick, w.grid, w.sim)
		var agent_pos: Vector3 = pose["pos"]
		var clear_m := _signed_distance_to_cart_box(agent_pos, cart_xf)
		min_clear = minf(min_clear, clear_m)
		checked += 1
		assert_float(clear_m).is_greater_equal(MIN_CLEARANCE_M)
	assert_int(checked).is_greater(20)
	assert_float(min_clear).is_greater_equal(MIN_CLEARANCE_M)
