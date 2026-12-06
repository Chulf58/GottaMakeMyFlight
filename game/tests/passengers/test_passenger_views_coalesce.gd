class_name TestPassengerViewsCoalesce
extends GdUnitTestSuite

var _world: PassengerTestWorld
var _views: PassengerViews


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(10, 6))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(8, 1), 0)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(40, 50))
	_views = PassengerTestWorld.views()
	_views.clock = _world.clock
	_views.sim = _world.sim
	add_child(_views)


func after_test() -> void:
	_views.free()
	_world.free_all()


func test_multi_tick_advance_keeps_one_tick_span_and_base_speed() -> void:
	var id := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_world.run_to(4)
	_views.snap()
	_world.clock.set_speed(3)
	_world.clock.advance(SimClock.STEP * 3.5 / _world.clock.speed_multiplier())
	assert_int(_world.clock.tick).is_equal(7)
	var before := _views.tick_position(id, false)
	var after := _views.tick_position(id, true)
	var span := before.distance_to(after)
	var max_one_tick := float(PassengerSim.WALK_MM) / 1000.0 + 0.005
	assert_float(span).is_greater(0.05)
	assert_float(span).is_less_equal(max_one_tick)
	_views.draw()
	var node := _views.node_for(id)
	var player := node.get_node("AnimationPlayer") as AnimationPlayer
	var base: float = node.get_meta(&"base_speed", 1.0)
	assert_float(player.speed_scale).is_equal_approx(base * SimClock.rate_for(3), 0.01)
	assert_float(node.position.distance_to(before.lerp(after, 0.5))).is_less(0.001)


func test_multi_tick_coalesces_visual_flush_and_direct_ticked_flushes_now() -> void:
	var id := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	_world.step()
	var pending_during_ticks: Array[bool] = []
	_world.clock.ticked.connect(
		func(_t: int) -> void: pending_during_ticks.append(_views._pending_flush)
	)
	_world.clock.set_speed(3)
	_world.clock.advance(SimClock.STEP)
	assert_array(pending_during_ticks).is_equal([true, true, true, true])
	assert_bool(_views._pending_flush).is_false()
	assert_str(String(_views.node_for(id).get_meta(&"clip", ""))).is_equal("walk")
	_views.node_for(id).set_meta(&"clip", "__stale__")
	_world.clock.ticked.emit(_world.clock.tick)
	assert_bool(_views._pending_flush).is_false()
	assert_str(String(_views.node_for(id).get_meta(&"clip", ""))).is_equal("walk")


func test_passenger_ids_cache_invalidates_on_spawn_retire_and_snapshot() -> void:
	assert_bool(_world.sim.passenger_ids().is_empty()).is_true()
	var a := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	var b := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	assert_array(_world.sim.passenger_ids()).is_equal([a, b])
	var snap: Dictionary = JSON.parse_string(JSON.stringify(_world.sim.to_snapshot()))
	_world.sim._set_stage(_world.passenger(a), Passenger.Stage.MADE)
	_world.passenger(a).outcome_tick = _world.sim.tick - PassengerSim.SETTLED_KEEP_TICKS - 1
	PassengerLifecycle.retire_settled(_world.sim)
	assert_array(_world.sim.passenger_ids()).is_equal([b])
	var c := _world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	assert_array(_world.sim.passenger_ids()).is_equal([b, c])
	assert_bool(_world.sim.from_snapshot(snap)).is_true()
	assert_array(_world.sim.passenger_ids()).is_equal([a, b])
