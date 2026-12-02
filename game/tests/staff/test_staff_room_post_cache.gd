class_name TestStaffRoomPostCache
extends GdUnitTestSuite
## Regression coverage for StaffSim break-room and post-workability caches
## across grid edits, closures, scanner faults, and snapshot reloads.

const BREAK_RECT := Rect2i(11, 13, 5, 4)

var _w: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	_w = PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_w.auto_staff = false
	assert_bool(_w.flights.open_airport()).is_true()


func after_test() -> void:
	if _w != null:
		_w.free_all()
		_w = null


func test_break_room_cache_tracks_readiness_prestige_and_snapshot_reload() -> void:
	assert_array(_w.staff.ready_break_rooms()).is_empty()

	var edits: Array[BuildEdit] = []
	for y in range(BREAK_RECT.position.y, BREAK_RECT.end.y):
		for x in range(BREAK_RECT.position.x, BREAK_RECT.end.x):
			if _w.grid.floor_at(Vector2i(x, y)) == BuildGrid.FLOOR_NONE:
				edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	edits.append(BuildEdit.place_room(BREAK_RECT, &"break_room"))
	edits.append(BuildEdit.place_object(&"lounge_sofa", BREAK_RECT.position + Vector2i(1, 1), 0))
	var room_id := 0
	for res: BuildResult in _w.grid.apply_batch(edits):
		assert_bool(res.ok).is_true()
		if res.room_id != 0:
			room_id = res.room_id

	assert_array(_w.staff.ready_break_rooms()).is_equal(StaffBreakRooms.ready_rooms(_w.grid))
	assert_bool(_w.staff.is_break_room_ready(room_id)).is_true()
	assert_int(_w.staff.break_recovery_bonus(room_id)).is_equal(
		StaffBreakRooms.recovery_bonus_percent(_w.grid, room_id)
	)
	var before_seats := _w.staff.break_room_seats(room_id).size()
	assert_int(before_seats).is_equal(StaffBreakRooms.seats_in(_w.grid, room_id).size())

	# Adding another sofa changes seat list and prestige bonus.
	var sofa2 := _w.grid.apply(
		BuildEdit.place_object(&"lounge_armchair", BREAK_RECT.position + Vector2i(3, 1), 0)
	)
	assert_bool(sofa2.ok).is_true()
	assert_int(_w.staff.break_room_seats(room_id).size()).is_equal(
		StaffBreakRooms.seats_in(_w.grid, room_id).size()
	)
	assert_int(_w.staff.break_recovery_bonus(room_id)).is_equal(
		StaffBreakRooms.recovery_bonus_percent(_w.grid, room_id)
	)

	# Put an agent on break, then remove the break room; _reconcile must end the break.
	var staff_id := _w.staff.hire(StaffMember.Role.CHECKIN)
	var m := _w.staff.get_member(staff_id)
	m.energy = StaffMember.TIRED_THRESHOLD
	for _i in 30:
		_w.step()
	assert_bool(m.is_on_break()).is_true()

	var with_room_snap := _w.grid.to_snapshot()
	assert_bool(_w.grid.apply(BuildEdit.remove_room(room_id)).ok).is_true()
	assert_bool(_w.staff.is_break_room_ready(room_id)).is_false()
	assert_array(_w.staff.ready_break_rooms()).is_empty()
	assert_bool(m.is_on_break()).is_false()

	# Snapshot reload restores break room readiness in cache.
	assert_bool(_w.grid.from_snapshot(with_room_snap)).is_true()
	assert_bool(_w.staff.is_break_room_ready(room_id)).is_true()
	assert_array(_w.staff.ready_break_rooms()).is_equal(StaffBreakRooms.ready_rooms(_w.grid))


func test_post_cache_handles_counter_removal_closures_and_faults() -> void:
	# Place a ready cafe with a counter so SHOP workability is exercised.
	var cafe_rect := Rect2i(11, 13, 5, 5)
	var edits: Array[BuildEdit] = []
	for y in range(cafe_rect.position.y, cafe_rect.end.y):
		for x in range(cafe_rect.position.x, cafe_rect.end.x):
			if _w.grid.floor_at(Vector2i(x, y)) == BuildGrid.FLOOR_NONE:
				edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	edits.append(BuildEdit.place_room(cafe_rect, &"cafe"))
	edits.append(BuildEdit.place_object(&"cafe_counter", cafe_rect.position + Vector2i(1, 0), 0))
	edits.append(BuildEdit.place_object(&"cafe_table", cafe_rect.position + Vector2i(1, 2), 0))
	var room_id := 0
	var counter_id := 0
	for res: BuildResult in _w.grid.apply_batch(edits):
		assert_bool(res.ok).is_true()
		if res.room_id != 0:
			room_id = res.room_id
		if (
			res.object_id != 0
			and _w.grid.get_object(res.object_id).get("def", &"") == &"cafe_counter"
		):
			counter_id = res.object_id

	var shop_id := _w.staff.hire(StaffMember.Role.SHOP)
	var sec_id := _w.staff.hire(StaffMember.Role.SECURITY)
	for _i in 200:
		_w.step()
	var shop_m := _w.staff.get_member(shop_id)
	var sec_m := _w.staff.get_member(sec_id)
	assert_int(shop_m.station).is_equal(counter_id)
	assert_int(shop_m.state).is_equal(StaffMember.State.ON_DUTY)
	assert_bool(_w.staff.is_post_workable(counter_id, StaffMember.Slot.PRIMARY)).is_true()
	assert_int(sec_m.state).is_equal(StaffMember.State.ON_DUTY)

	# Faulting and closing still work while post workability is cached.
	var scanner := sec_m.station
	assert_bool(_w.staff.faults.add(scanner, _w.sim.tick + 5)).is_true()
	assert_bool(_w.staff.is_open(scanner)).is_false()
	for _i in 6:
		_w.step()
	assert_bool(_w.staff.is_open(scanner)).is_true()

	assert_bool(_w.staff.closures.set_closed(counter_id, true)).is_true()
	_w.step()
	assert_int(shop_m.station).is_equal(0)
	assert_bool(_w.staff.closures.set_closed(counter_id, false)).is_true()
	for _i in 50:
		_w.step()
	assert_int(shop_m.station).is_equal(counter_id)

	# Removing the cafe room makes the counter unworkable and releases the server.
	assert_bool(_w.grid.apply(BuildEdit.remove_room(room_id)).ok).is_true()
	assert_bool(_w.staff.is_post_workable(counter_id, StaffMember.Slot.PRIMARY)).is_false()
	assert_int(shop_m.station).is_equal(0)


func test_staff_path_and_pool_path_caches_invalidate_on_grid_edit() -> void:
	var from := Vector2i(10, 12)
	var to := Vector2i(10, 10)
	var open_way := _w.staff.staff_path(from, to)
	assert_bool(open_way.is_empty()).is_false()
	var pool_way := _w.staff.pool_path_in(to)
	assert_bool(pool_way.is_empty()).is_false()
	# Mutating the returned array must not corrupt the cache.
	open_way.clear()
	assert_int(_w.staff.staff_path(from, to).size()).is_greater(1)
	# Placing a wall between `from` and `to` invalidates cached staff paths.
	var wall_res := _w.grid.apply(BuildEdit.place_wall(Vector2i(10, 11), BuildGrid.Side.NORTH))
	assert_bool(wall_res.ok).is_true()
	var detoured := _w.staff.staff_path(from, to)
	assert_bool(detoured.is_empty()).is_false()
	assert_int(Passenger.path_mm(detoured)).is_greater(
		Passenger.path_mm(_w.staff.staff_path(to, to))
	)
	assert_array(detoured).is_equal(_w.grid.find_staff_path(from, to))
	assert_array(_w.staff.pool_path_in(to)).is_equal(
		_w.grid.find_staff_path(_w.sim.layout.door_cell(_w.grid, _w.sim.layout.entrances[0]), to)
	)
