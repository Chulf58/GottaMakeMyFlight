class_name TestReverseScannerExit
extends GdUnitTestSuite
## Regression tests verifying TO_AIRSIDE_EXIT arriving passengers exit via
## airside_exit_door (never backwards through security scanners) and recover
## cleanly onto landside once an airside_exit_door is placed.

var _world: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _world != null:
		_world.free_all()
		_world = null


func _spawn_airside_arrival(at: Vector2i) -> Passenger:
	var p := PassengerArrivals.spawn(_world.sim, PassengerTestWorld.FLIGHT, 0)
	assert_object(p).is_not_null()
	p.apron.clear()
	p.apron_mm = 0
	p.clear_path()
	p.at = at
	p.arrival_stop_cap = 0
	_world.sim._set_stage(p, Passenger.Stage.TO_AIRSIDE_EXIT)
	return p


func test_arriving_stream_exits_through_airside_exit_without_crossing_scanners() -> void:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	_world = PassengerTestWorld.make(grid, FlightSim.schedule_starts(0), 17)
	_world.step()

	var lead := _spawn_airside_arrival(Vector2i(17, 6))
	var follow := _spawn_airside_arrival(Vector2i(17, 5))
	var crossed_scanner := false

	for _i in 400:
		_world.step()
		for p: Passenger in [lead, follow]:
			if not p.arrival_done and ReferenceTerminal.SCANNER_XS.has(p.at.x) and p.at.y in [8, 9]:
				crossed_scanner = true
		if (
			_world.sim.get_passenger(lead.id) == null
			and _world.sim.get_passenger(follow.id) == null
		):
			break

	assert_bool(crossed_scanner).is_false()
	assert_bool(lead.arrival_done).is_true()
	assert_bool(follow.arrival_done).is_true()


func test_arrival_never_enters_scanner_when_airside_exit_is_removed() -> void:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	var exit_id: int = ReferenceTerminal.object_ids(grid)["airside_exits"][0]
	assert_bool(grid.apply(BuildEdit.remove_object(exit_id)).ok).is_true()
	var gap_cell := Vector2i(ReferenceTerminal.AIRSIDE_EXIT_CELL.x, ReferenceTerminal.DIVIDER_Y)
	assert_bool(grid.apply(BuildEdit.place_wall(gap_cell, BuildGrid.Side.NORTH)).ok).is_true()
	_world = PassengerTestWorld.make(grid, FlightSim.schedule_starts(0), 23)
	_world.step()

	var p := _spawn_airside_arrival(Vector2i(17, 7))
	for _i in 40:
		_world.step()
		assert_int(p.at.y).is_less_equal(ReferenceTerminal.AIRSIDE_MAX_Y)
		assert_int(p.stage).is_equal(Passenger.Stage.TO_AIRSIDE_EXIT)
	assert_int(p.stuck).is_equal(Passenger.Stuck.NO_ROUTE)

	var place := BuildEdit.place_object(
		BuildCatalog.AIRSIDE_EXIT_ID, ReferenceTerminal.AIRSIDE_EXIT_CELL, 2
	)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	for _i in 400:
		_world.step()
		if _world.sim.get_passenger(p.id) == null:
			break
	assert_bool(p.arrival_done).is_true()
