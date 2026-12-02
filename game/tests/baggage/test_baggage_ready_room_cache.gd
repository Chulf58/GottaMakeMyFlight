class_name TestBaggageReadyRoomCache
extends GdUnitTestSuite
## Regression coverage for BaggageSim.has_ready_bag_room() cache invalidation
## across room edits, object edits, bay door edits, and snapshot reloads.

var _world: BagTestWorld


func before_test() -> void:
	_world = BagTestWorld.make(self)


func test_cached_ready_bag_room_matches_uncached_across_edits() -> void:
	var uncached: BaggageSim = auto_free(BaggageSim.new())
	uncached.grid = _world.grid

	assert_bool(_world.sim.has_ready_bag_room()).is_equal(uncached.has_ready_bag_room())
	assert_bool(_world.sim.has_ready_bag_room()).is_false()

	var room_id := _world.room(BagTestWorld.ROOM)
	assert_bool(_world.sim.has_ready_bag_room()).is_equal(uncached.has_ready_bag_room())
	assert_bool(_world.sim.has_ready_bag_room()).is_false()

	var end_id := PassengerTestWorld.place(_world.grid, BeltShaper.END, BagTestWorld.END, 0)
	assert_bool(_world.sim.has_ready_bag_room()).is_equal(uncached.has_ready_bag_room())
	assert_bool(_world.sim.has_ready_bag_room()).is_true()

	assert_bool(_world.grid.apply(BuildEdit.remove_object(end_id)).ok).is_true()
	assert_bool(_world.sim.has_ready_bag_room()).is_equal(uncached.has_ready_bag_room())
	assert_bool(_world.sim.has_ready_bag_room()).is_false()

	var end2_id := PassengerTestWorld.place(_world.grid, BeltShaper.END, BagTestWorld.END, 0)
	assert_bool(_world.sim.has_ready_bag_room()).is_true()

	assert_bool(_world.grid.apply(BuildEdit.remove_room(room_id)).ok).is_true()
	assert_bool(_world.sim.has_ready_bag_room()).is_equal(uncached.has_ready_bag_room())
	assert_bool(_world.sim.has_ready_bag_room()).is_false()

	assert_bool(_world.grid.apply(BuildEdit.remove_object(end2_id)).ok).is_true()
	assert_bool(_world.sim.has_ready_bag_room()).is_false()


func test_grid_and_baggage_snapshot_reload_invalidate_cache() -> void:
	assert_bool(_world.sim.has_ready_bag_room()).is_false()
	var empty_grid_snap := _world.grid.to_snapshot()

	_world.room(BagTestWorld.ROOM)
	PassengerTestWorld.place(_world.grid, BeltShaper.END, BagTestWorld.END, 0)
	_world.step()
	assert_bool(_world.sim.has_ready_bag_room()).is_true()
	var ready_bag_snap := _world.sim.to_snapshot()

	assert_bool(_world.grid.from_snapshot(empty_grid_snap)).is_true()
	assert_bool(_world.sim.has_ready_bag_room()).is_false()

	_world.room(BagTestWorld.ROOM)
	PassengerTestWorld.place(_world.grid, BeltShaper.END, BagTestWorld.END, 0)
	assert_bool(_world.sim.from_snapshot(ready_bag_snap)).is_true()
	assert_bool(_world.sim.has_ready_bag_room()).is_true()
