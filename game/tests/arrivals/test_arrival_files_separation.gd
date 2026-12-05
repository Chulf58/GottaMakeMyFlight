class_name TestArrivalFilesSeparation
extends GdUnitTestSuite
## Layer 1 passenger separation tests: 7-tick deboarding stagger with high-load
## compression, derived-only 1D ArrivalFiles metering on DEPLANING,
## TO_AIRSIDE_EXIT, and indoor TO_ROAD_EXIT, door-handoff continuity, immediate
## release on NO_ROUTE or stage exit, and save/load parity without bumping SAVE_VERSION.

const SITE := preload("res://build/terminal_site.tres")

var _world: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _world != null:
		_world.free_all()
		_world = null


func _site_world(seed_value := 31) -> PassengerTestWorld:
	var grid := SiteGrid.new(SITE)
	assert_bool(ReferenceTerminal.build(grid, SITE.starter_offset)).is_true()
	var place := BuildEdit.place_object(
		BuildCatalog.AIRSIDE_EXIT_ID, SITE.starter_offset + Vector2i(13, 8), 2
	)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(100000), seed_value)
	world.sim.site = SITE
	world.sim.auto_schedule = false
	return world


func _schedule_for_contract(terms: Dictionary, count: int) -> Dictionary:
	var grid := PassengerTestWorld.floored(Vector2i(8, 5))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 2), 3)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(7, 2), 1)
	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(100000), 19)
	w.sim.auto_schedule = false
	w.flights.runway.size = PlaneClasses.LARGE
	assert_bool(w.flights.open_airport()).is_true()
	assert_bool(w.flights.accept_contract(terms)).is_true()
	var occ := FlightTimetable.occurrence_id(String(terms["id"]), 0)
	var win := w.flights.deboarding_window(occ)
	w.run_to(win.x)
	w.sim._arrival_schedule.clear()
	PassengerArrivals.schedule_deboarding(w.sim, occ, count)
	var ticks: Array[int] = []
	for entry: Dictionary in w.sim._arrival_schedule:
		ticks.append(int(entry["tick"]))
	w.free_all()
	return {"win": win, "ticks": ticks}


func test_schedule_deboarding_seven_tick_stagger_and_compression() -> void:
	var small := {
		"id": "SM1",
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 540,
		"plane_size": PlaneClasses.SMALL,
		"booked_passengers": 8,
		"fee_per_passenger": 35,
	}
	var med := {
		"id": "MD1",
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 540,
		"plane_size": PlaneClasses.MEDIUM,
		"booked_passengers": 48,
		"fee_per_passenger": 35,
	}
	var large := {
		"id": "LG1",
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 600,
		"plane_size": PlaneClasses.LARGE,
		"booked_passengers": 120,
		"fee_per_passenger": 35,
	}
	var charter := {
		"id": "CH1",
		"airline": "Polar Jet",
		"destination": "Oslo",
		"departure_minute": 540,
		"plane_size": PlaneClasses.MEDIUM,
		"booked_passengers": 48,
		"fee_per_passenger": 35,
		FlightContract.ONE_OFF_DAY_KEY: 0,
	}

	# Small regular (8 pax -> 7 * 7 = 49 <= 90 usable ticks): exact 7-tick spacing.
	var sm := _schedule_for_contract(small, 8)
	var sm_ticks: Array[int] = sm["ticks"]
	assert_int(sm_ticks.size()).is_equal(8)
	for i in range(1, sm_ticks.size()):
		assert_int(sm_ticks[i] - sm_ticks[i - 1]).is_equal(7)

	# Medium regular (43 pax -> 42 * 7 = 294 <= 410): exact 7-tick spacing.
	var md := _schedule_for_contract(med, 43)
	var md_ticks: Array[int] = md["ticks"]
	assert_int(md_ticks.size()).is_equal(43)
	for i in range(1, md_ticks.size()):
		assert_int(md_ticks[i] - md_ticks[i - 1]).is_equal(7)

	# Large <= 93 pax (80 pax -> 79 * 7 = 553 <= 650): exact 7-tick spacing.
	var lg80 := _schedule_for_contract(large, 80)
	var lg80_ticks: Array[int] = lg80["ticks"]
	assert_int(lg80_ticks.size()).is_equal(80)
	for i in range(1, lg80_ticks.size()):
		assert_int(lg80_ticks[i] - lg80_ticks[i - 1]).is_equal(7)

	# Large > 93 pax (108 pax) compresses cleanly inside window.y - margin.
	var lg108 := _schedule_for_contract(large, 108)
	var lg108_ticks: Array[int] = lg108["ticks"]
	var lg_win: Vector2i = lg108["win"]
	assert_int(lg108_ticks.size()).is_equal(108)
	assert_int(lg108_ticks[107]).is_equal(lg_win.y - PassengerArrivals.DEBOARD_FINISH_MARGIN_TICKS)

	# Charter medium (43 pax, window 240 -> 230 usable) compresses cleanly inside window.y - margin.
	var ch := _schedule_for_contract(charter, 43)
	var ch_ticks: Array[int] = ch["ticks"]
	var ch_win: Vector2i = ch["win"]
	assert_int(ch_ticks.size()).is_equal(43)
	assert_int(ch_ticks[42]).is_equal(ch_win.y - PassengerArrivals.DEBOARD_FINISH_MARGIN_TICKS)


func test_deplaning_1d_gap_and_door_handoff_continuity() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(13, 3), 1)
	for y in 7:
		if y != 3:
			grid.apply(BuildEdit.place_wall(Vector2i(5, y), BuildGrid.Side.WEST))
	var place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(5, 3), 3)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 23)
	var sim := _world.sim
	_world.step()

	var exit_id := sim.layout.exits[0]
	var door_cell := sim.layout.door_cell(grid, exit_id)
	var walk: Array[Vector3] = [Vector3(13.5, 0.0, -8.0), grid.cell_to_world(door_cell)]

	var lead := _make_deplaner(sim, exit_id, walk, 10400)
	var follow := _make_deplaner(sim, exit_id, walk, 9600)
	follow.late = true
	sim.mark_changed()

	var min_deplane_gap := 1000000
	var handoff_gap_at_door := -1
	var checked_handoff := false
	for _i in 80:
		_world.step()
		if lead.stage == Passenger.Stage.DEPLANING and follow.stage == Passenger.Stage.DEPLANING:
			var gap := ArrivalFiles.deplane_left(follow) - ArrivalFiles.deplane_left(lead)
			min_deplane_gap = mini(min_deplane_gap, gap)
		elif (
			lead.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and follow.stage == Passenger.Stage.DEPLANING
		):
			checked_handoff = true
			var sep := ArrivalFiles.deplane_left(follow) - ArrivalFiles.deplane_left(lead)
			assert_int(sep).is_greater_equal(ArrivalFiles.GAP_MM)
			if ArrivalFiles.indoor_walked_mm(lead) < ArrivalFiles.GAP_MM:
				assert_int(ArrivalFiles.deplane_left(follow)).is_greater(0)
		elif (
			lead.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and follow.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and handoff_gap_at_door < 0
		):
			handoff_gap_at_door = (
				ArrivalFiles.indoor_walked_mm(lead) - ArrivalFiles.indoor_walked_mm(follow)
			)
			break

	assert_int(min_deplane_gap).is_greater_equal(ArrivalFiles.GAP_MM)
	assert_bool(checked_handoff).is_true()
	assert_int(handoff_gap_at_door).is_greater_equal(ArrivalFiles.GAP_MM)


func test_to_airside_exit_converging_streams_and_nonblocking_head() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 9))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 4), 3)
	for y in 9:
		if y != 4:
			grid.apply(BuildEdit.place_wall(Vector2i(11, y), BuildGrid.Side.WEST))
	var place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(11, 4), 1)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 37)
	var sim := _world.sim
	_world.step()

	var target := Vector2i(11, 4)
	var head_path: Array[Vector2i] = []
	for x in range(3, 12):
		head_path.append(Vector2i(x, 4))
	var side_path: Array[Vector2i] = [
		Vector2i(3, 2),
		Vector2i(3, 3),
		Vector2i(4, 3),
		Vector2i(5, 4),
		Vector2i(6, 4),
		Vector2i(7, 4),
		Vector2i(8, 4),
		Vector2i(9, 4),
		Vector2i(10, 4),
		Vector2i(11, 4),
	]
	assert_that(head_path.back()).is_equal(target)
	assert_that(side_path.back()).is_equal(target)

	var head := _make_airside_walker(sim, head_path)
	var follower := _make_airside_walker(sim, side_path)
	follower.late = true
	sim.mark_changed()

	# Head is never capped even when a faster follower is right behind it.
	assert_int(sim.arrival_files.step_of(sim, head, PassengerSim.WALK_MM)).is_equal(
		PassengerSim.WALK_MM
	)

	var min_gap := 1000000
	for _i in 60:
		var before_head := head.remaining_mm()
		_world.step()
		if head.stage == Passenger.Stage.TO_AIRSIDE_EXIT and head.is_moving():
			assert_int(before_head - head.remaining_mm()).is_equal(PassengerSim.WALK_MM)
		if (
			head.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and follower.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and head.is_moving()
			and follower.is_moving()
		):
			min_gap = mini(min_gap, follower.remaining_mm() - head.remaining_mm())
		if follower.stage != Passenger.Stage.TO_AIRSIDE_EXIT:
			break

	assert_int(min_gap).is_greater_equal(ArrivalFiles.GAP_MM)


func test_immediate_release_on_no_route_clear_path_and_stage_exit() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 41)
	var sim := _world.sim
	_world.step()

	var path: Array[Vector2i] = []
	for x in range(1, 11):
		path.append(Vector2i(x, 3))
	var head := _make_airside_walker(sim, path)
	head.path_index = 2
	var follower := _make_airside_walker(sim, path)
	follower.path_index = 1
	follower.seg_mm = 300
	sim.mark_changed()

	# Follower is capped right behind head (700 mm apart vs 700 mm gap -> 0).
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)

	# 1. NO_ROUTE releases follower immediately.
	head.stuck = Passenger.Stuck.NO_ROUTE
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# Restore, then test path.size() < 2 immediate release.
	head.stuck = Passenger.Stuck.NONE
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)
	head.clear_path()
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# Restore, then test leaving TO_AIRSIDE_EXIT immediate release.
	head.set_path(path)
	head.path_index = 2
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)
	sim._set_stage(head, Passenger.Stage.TO_ROAD_EXIT)
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)


func test_save_load_parity_without_save_version_bump() -> void:
	assert_int(PassengerSim.SAVE_VERSION).is_equal(45)
	_world = _site_world(59)
	var sim := _world.sim
	var exit_id := sim.layout.exits[0]
	var door_cell := sim.layout.door_cell(_world.grid, exit_id)
	var walk: Array[Vector3] = [Vector3(13.5, 0.0, -8.0), _world.grid.cell_to_world(door_cell)]

	var lead := _make_deplaner(sim, exit_id, walk, 7800)
	var follow := _make_deplaner(sim, exit_id, walk, 6500)
	follow.late = true
	sim.mark_changed()
	_world.step()
	_world.step()

	var snap := sim.to_snapshot()
	assert_bool(snap.is_empty()).is_false()
	assert_bool(snap.has("arrival_files")).is_false()

	var loaded := _site_world(59)
	assert_bool(loaded.sim.from_snapshot(snap)).is_true()

	var step_orig := sim.arrival_files.step_of(sim, follow, PassengerSim.DEPLANE_MM)
	var l_follow := loaded.sim.get_passenger(follow.id)
	var step_loaded := loaded.sim.arrival_files.step_of(
		loaded.sim, l_follow, PassengerSim.DEPLANE_MM
	)
	assert_int(step_loaded).is_equal(step_orig)

	for _i in 20:
		_world.step()
		loaded.step()
	assert_int(loaded.sim.get_passenger(lead.id).apron_mm).is_equal(lead.apron_mm)
	assert_int(loaded.sim.get_passenger(follow.id).apron_mm).is_equal(follow.apron_mm)
	loaded.free_all()


func test_to_road_exit_airside_handoff_and_indoor_corner_gap() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 11))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(3, 9), 2)
	for y in 11:
		if y != 3:
			grid.apply(BuildEdit.place_wall(Vector2i(9, y), BuildGrid.Side.WEST))
	var place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(9, 3), 3)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 71)
	var sim := _world.sim
	_world.step()

	# Airside walkers walk west through airside_exit_door (9, 3) -> (8, 3), then turn
	# 90 degrees south inside TO_ROAD_EXIT down to entrance_door (3, 9).
	var air_path: Array[Vector2i] = [
		Vector2i(12, 3),
		Vector2i(11, 3),
		Vector2i(10, 3),
		Vector2i(9, 3),
		Vector2i(8, 3),
	]
	var lead := _make_airside_walker(sim, air_path)
	var mid := _make_airside_walker(sim, air_path)
	mid.path_index = 0
	lead.path_index = 1
	mid.late = true
	var tail := _make_airside_walker(sim, air_path)
	tail.late = true
	sim.mark_changed()

	var min_handoff_gap := 1000000
	var min_road_gap := 1000000
	var saw_handoff := false
	var saw_road_pair := false
	for _i in 180:
		_world.step()
		var pair_list: Array[Passenger] = [lead, mid, tail]
		for a_idx in pair_list.size():
			for b_idx in range(a_idx + 1, pair_list.size()):
				var a := pair_list[a_idx]
				var b := pair_list[b_idx]
				if a.is_done() or b.is_done():
					continue
				if (
					a.stage == Passenger.Stage.TO_ROAD_EXIT
					and b.stage == Passenger.Stage.TO_AIRSIDE_EXIT
					and not a.walking_outside()
					and ArrivalFiles.indoor_walked_mm(a) < ArrivalFiles.GAP_MM
				):
					saw_handoff = true
					min_handoff_gap = mini(
						min_handoff_gap, ArrivalFiles.airside_left(b) - ArrivalFiles.airside_left(a)
					)
				elif (
					a.stage == Passenger.Stage.TO_ROAD_EXIT
					and b.stage == Passenger.Stage.TO_ROAD_EXIT
					and not a.walking_outside()
					and not b.walking_outside()
					and a.path.size() >= 2
					and b.path.size() >= 2
				):
					saw_road_pair = true
					min_road_gap = mini(
						min_road_gap, absi(ArrivalFiles.road_left(a) - ArrivalFiles.road_left(b))
					)
		if lead.arrival_done and mid.arrival_done and tail.arrival_done:
			break

	assert_bool(saw_handoff).is_true()
	assert_bool(saw_road_pair).is_true()
	assert_int(min_handoff_gap).is_greater_equal(ArrivalFiles.GAP_MM)
	assert_int(min_road_gap).is_greater_equal(ArrivalFiles.GAP_MM)
	assert_bool(lead.arrival_done and mid.arrival_done and tail.arrival_done).is_true()


func test_to_road_exit_indoor_to_outdoor_handoff_and_outdoor_spacing() -> void:
	_world = _site_world(73)
	var sim := _world.sim
	var ent_id := sim.layout.passenger_entrances[0]
	var ent_cell := sim.layout.door_cell(_world.grid, ent_id)
	var path: Array[Vector2i] = []
	for dy in range(6, -1, -1):
		path.append(ent_cell - Vector2i(0, dy))

	var lead := _make_road_walker(sim, path)
	lead.path_index = 4
	lead.at = path[4]
	var follow := _make_road_walker(sim, path)
	follow.path_index = 3
	follow.at = path[3]
	follow.late = true
	sim.mark_changed()

	var min_handoff_gap := 1000000
	var min_outdoor_gap := 1000000
	var saw_handoff := false
	var saw_outdoor_pair := false
	for _i in 2000:
		_world.step()
		if (
			not lead.arrival_done
			and not follow.arrival_done
			and lead.stage == Passenger.Stage.TO_ROAD_EXIT
			and follow.stage == Passenger.Stage.TO_ROAD_EXIT
		):
			if (
				lead.walking_outside()
				and not follow.walking_outside()
				and lead.apron_mm < ArrivalFiles.GAP_MM
				and follow.is_moving()
			):
				saw_handoff = true
				min_handoff_gap = mini(
					min_handoff_gap, ArrivalFiles.road_left(follow) - ArrivalFiles.road_left(lead)
				)
			elif lead.walking_outside() and follow.walking_outside():
				saw_outdoor_pair = true
				min_outdoor_gap = mini(min_outdoor_gap, lead.apron_mm - follow.apron_mm)
		if lead.arrival_done and follow.arrival_done:
			break

	assert_bool(saw_handoff).is_true()
	assert_bool(saw_outdoor_pair).is_true()
	assert_int(min_handoff_gap).is_greater_equal(ArrivalFiles.GAP_MM)
	assert_int(min_outdoor_gap).is_greater_equal(ArrivalFiles.GAP_MM)
	assert_bool(lead.arrival_done and follow.arrival_done).is_true()


func test_to_road_exit_distant_branches_do_not_cross_block_and_meter_on_merge() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 17))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(13, 8), 1)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 79)
	var sim := _world.sim
	_world.step()

	var path_a: Array[Vector2i] = []
	var path_b: Array[Vector2i] = []
	for y in range(1, 8):
		path_a.append(Vector2i(2, y))
	for x in range(2, 14):
		path_a.append(Vector2i(x, 8))
	for y in range(15, 8, -1):
		path_b.append(Vector2i(2, y))
	for x in range(2, 14):
		path_b.append(Vector2i(x, 8))

	var pax_a := _make_road_walker(sim, path_a)
	var pax_b := _make_road_walker(sim, path_b)
	assert_int(pax_a.remaining_mm()).is_equal(pax_b.remaining_mm())
	sim.mark_changed()

	# 14 m apart on disjoint wings: neither freezes the other, and head is never capped.
	assert_int(sim.arrival_files.step_of(sim, pax_a, PassengerSim.WALK_MM)).is_equal(
		PassengerSim.WALK_MM
	)
	assert_int(sim.arrival_files.step_of(sim, pax_b, PassengerSim.WALK_MM)).is_equal(
		PassengerSim.WALK_MM
	)

	pax_a.path_index = 14
	pax_a.at = path_a[14]
	pax_b.path_index = 8
	pax_b.at = path_b[8]
	pax_b.late = true
	sim.mark_changed()
	var saw_converged := false
	var min_converged_gap := 1000000
	for _i in 220:
		_world.step()
		if (
			not pax_a.arrival_done
			and not pax_b.arrival_done
			and pax_a.stage == Passenger.Stage.TO_ROAD_EXIT
			and pax_b.stage == Passenger.Stage.TO_ROAD_EXIT
			and not pax_a.walking_outside()
			and not pax_b.walking_outside()
			and pax_a.is_moving()
			and pax_b.is_moving()
		):
			if pax_a.at.x >= 9 and pax_b.at.x >= 9:
				saw_converged = true
				min_converged_gap = mini(
					min_converged_gap, absi(pax_a.remaining_mm() - pax_b.remaining_mm())
				)
		if pax_a.arrival_done or pax_b.arrival_done:
			break
	assert_bool(saw_converged).is_true()
	assert_int(min_converged_gap).is_greater_equal(ArrivalFiles.GAP_MM)


func test_to_road_exit_immediate_release_and_mid_tick_invalidation() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(13, 3), 1)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 83)
	var sim := _world.sim
	_world.step()

	var path: Array[Vector2i] = []
	for x in range(1, 14):
		path.append(Vector2i(x, 3))
	var head := _make_road_walker(sim, path)
	head.path_index = 3
	head.at = path[3]
	var follower := _make_road_walker(sim, path)
	follower.path_index = 2
	follower.at = path[2]
	follower.seg_mm = 300
	sim.mark_changed()

	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)

	# 1. NO_ROUTE releases immediately.
	head.stuck = Passenger.Stuck.NO_ROUTE
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# 2. clear_path() releases immediately.
	head.stuck = Passenger.Stuck.NONE
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)
	head.clear_path()
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# 3. Switching to TO_PARKED_CAR / TO_CURB_PICKUP / finish releases immediately.
	head.set_path(path)
	head.path_index = 3
	head.at = path[3]
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)
	sim._set_stage(head, Passenger.Stage.TO_PARKED_CAR)
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)
	sim._set_stage(head, Passenger.Stage.TO_ROAD_EXIT)
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)
	sim._set_stage(head, Passenger.Stage.TO_CURB_PICKUP)
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# 4. Mid-tick PassengerArrivals.advance() recovers head WITHOUT manual mark_changed().
	sim._set_stage(head, Passenger.Stage.TO_ROAD_EXIT)
	head.at = Vector2i(4, 3)
	head.clear_path()
	head.stuck = Passenger.Stuck.NO_ROUTE
	sim.mark_changed()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)
	var rev_before := sim.revision
	PassengerArrivals.advance(sim, head)
	assert_int(sim.revision).is_equal(rev_before)
	assert_int(head.stuck).is_equal(Passenger.Stuck.NONE)
	assert_bool(head.is_moving()).is_true()
	assert_int(sim.arrival_files.step_of(sim, follower, PassengerSim.RUN_MM)).is_equal(0)


func test_to_road_exit_save_load_parity_without_save_version_bump() -> void:
	assert_int(PassengerSim.SAVE_VERSION).is_equal(45)
	_world = _site_world(89)
	var sim := _world.sim
	var ent_id := sim.layout.passenger_entrances[0]
	var ent_cell := sim.layout.door_cell(_world.grid, ent_id)
	var path: Array[Vector2i] = []
	for dy in range(6, -1, -1):
		path.append(ent_cell - Vector2i(0, dy))

	var lead := _make_road_walker(sim, path)
	lead.path_index = 2
	lead.at = path[2]
	var follow := _make_road_walker(sim, path)
	follow.path_index = 1
	follow.at = path[1]
	follow.seg_mm = 300
	follow.late = true
	sim.mark_changed()
	_world.step()

	var snap := sim.to_snapshot()
	assert_bool(snap.is_empty()).is_false()
	assert_bool(snap.has("arrival_files")).is_false()

	var loaded := _site_world(89)
	assert_bool(loaded.sim.from_snapshot(snap)).is_true()

	var step_orig := sim.arrival_files.step_of(sim, follow, PassengerSim.RUN_MM)
	var l_follow := loaded.sim.get_passenger(follow.id)
	var step_loaded := loaded.sim.arrival_files.step_of(loaded.sim, l_follow, PassengerSim.RUN_MM)
	assert_int(step_loaded).is_equal(step_orig)

	for _i in 30:
		_world.step()
		loaded.step()
	assert_int(loaded.sim.get_passenger(lead.id).remaining_mm()).is_equal(lead.remaining_mm())
	assert_int(loaded.sim.get_passenger(follow.id).remaining_mm()).is_equal(follow.remaining_mm())
	assert_int(loaded.sim.get_passenger(lead.id).apron_mm).is_equal(lead.apron_mm)
	assert_int(loaded.sim.get_passenger(follow.id).apron_mm).is_equal(follow.apron_mm)
	loaded.free_all()


func test_outdoor_to_road_exit_700mm_parity_walk_in_roller_1400mm_and_mid_tick_transition() -> void:
	_world = _site_world(97)
	var sim := _world.sim
	var ent_id := sim.layout.passenger_entrances[0]
	var ent_cell := sim.layout.door_cell(_world.grid, ent_id)
	var walk_out := OutsideWalks.to_sidewalk_edge(sim, _world.grid.cell_to_world(ent_cell))
	var walk_in := OutsideWalks.arrival(sim, ent_id)
	assert_int(walk_out.size()).is_greater_equal(2)
	assert_int(walk_in.size()).is_greater_equal(2)

	# 1. Outdoor TO_ROAD_EXIT uses uniform ArrivalFiles.GAP_MM (700 mm) even behind a roller.
	var road_lead := _make_road_walker(sim, [ent_cell] as Array[Vector2i])
	road_lead.carry_on = 1
	while not QueueRipple.pulls_roller(road_lead):
		sim._by_id.erase(road_lead.id)
		road_lead.id = sim._next_id
		sim._next_id += 1
		sim._by_id[road_lead.id] = road_lead
	road_lead.apron = walk_out.duplicate()
	road_lead.apron_mm = 800

	var road_follow := _make_road_walker(sim, [ent_cell] as Array[Vector2i])
	road_follow.apron = walk_out.duplicate()
	road_follow.apron_mm = 0
	road_follow.late = true
	sim.mark_changed()
	assert_int(OutsideWalks.follow_step(sim, road_follow, PassengerSim.RUN_MM)).is_equal(100)

	# 2. Road walk-in (SPAWNED) behind a roller leader still enforces FOLLOW_ROLLER_GAP_MM (1400 mm).
	var in_lead := Passenger.new()
	in_lead.id = sim._next_id
	sim._next_id += 1
	in_lead.direction = Passenger.Direction.DEPARTING
	in_lead.flight_id = PassengerTestWorld.FLIGHT
	in_lead.stage = Passenger.Stage.SPAWNED
	in_lead.at = ent_cell
	in_lead.carry_on = 1
	while not QueueRipple.pulls_roller(in_lead):
		in_lead.id = sim._next_id
		sim._next_id += 1
	in_lead.apron = walk_in.duplicate()
	in_lead.apron_mm = 1300
	sim._passengers.append(in_lead)
	sim._by_id[in_lead.id] = in_lead

	var in_follow := Passenger.new()
	in_follow.id = sim._next_id
	sim._next_id += 1
	in_follow.direction = Passenger.Direction.DEPARTING
	in_follow.flight_id = PassengerTestWorld.FLIGHT
	in_follow.stage = Passenger.Stage.SPAWNED
	in_follow.at = ent_cell
	in_follow.apron = walk_in.duplicate()
	in_follow.apron_mm = 0
	in_follow.late = true
	sim._passengers.append(in_follow)
	sim._by_id[in_follow.id] = in_follow

	sim.tick += 1
	sim.mark_changed()
	assert_int(OutsideWalks.follow_step(sim, in_follow, PassengerSim.RUN_MM)).is_equal(0)
	in_lead.apron_mm = 1500
	assert_int(OutsideWalks.follow_step(sim, in_follow, PassengerSim.RUN_MM)).is_equal(100)

	# 3. Mid-tick TO_CURB_PICKUP -> WAIT_CURB_PICKUP transition (apron replaced with [pos],
	#    apron_mm = 0) must not freeze a trailing outdoor walker on the same tick.
	var curb_walk: Array[Vector3] = [
		_world.grid.cell_to_world(ent_cell),
		Vector3(0.5, 0.0, PassengerArrivals.SIDEWALK_Z),
		Vector3(2.5, 0.0, PassengerArrivals.SIDEWALK_Z),
	]
	var curb_lead := _make_road_walker(sim, [ent_cell] as Array[Vector2i])
	curb_lead.stage = Passenger.Stage.TO_CURB_PICKUP
	curb_lead.pickup_berth = 0
	curb_lead.apron = curb_walk.duplicate()
	curb_lead.apron_mm = 700

	var curb_follow := _make_road_walker(sim, [ent_cell] as Array[Vector2i])
	curb_follow.stage = Passenger.Stage.TO_CURB_PICKUP
	curb_follow.pickup_berth = 0
	curb_follow.apron = curb_walk.duplicate()
	curb_follow.apron_mm = 0
	curb_follow.late = true

	sim.tick += 1
	sim.mark_changed()
	assert_int(OutsideWalks.follow_step(sim, curb_follow, PassengerSim.RUN_MM)).is_equal(0)

	curb_lead.apron = [curb_lead.apron_position()] as Array[Vector3]
	curb_lead.apron_mm = 0
	curb_lead.stage = Passenger.Stage.WAIT_CURB_PICKUP
	assert_int(OutsideWalks.follow_step(sim, curb_follow, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)


func test_mid_tick_replan_invalidates_arrival_cache_without_mark_changed() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(13, 3), 1)
	for y in 7:
		if y != 3:
			grid.apply(BuildEdit.place_wall(Vector2i(11, y), BuildGrid.Side.WEST))
	var place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(11, 3), 1)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 61)
	var sim := _world.sim
	_world.step()

	var path: Array[Vector2i] = []
	for x in range(1, 13):
		path.append(Vector2i(x, 3))
	var p_mid := _make_airside_walker(sim, path)
	p_mid.at = Vector2i(4, 3)
	p_mid.clear_path()
	p_mid.stuck = Passenger.Stuck.NO_ROUTE

	var trail := _make_airside_walker(sim, path)
	trail.path_index = 2
	trail.seg_mm = 400
	sim.mark_changed()

	# Warm cache while p_mid is NO_ROUTE: trail is uncapped.
	assert_int(sim.arrival_files.step_of(sim, trail, PassengerSim.RUN_MM)).is_equal(
		PassengerSim.RUN_MM
	)

	# Mid-tick PassengerArrivals.advance() recovers p_mid WITHOUT manual sim.mark_changed().
	var rev_before := sim.revision
	PassengerArrivals.advance(sim, p_mid)
	assert_int(sim.revision).is_equal(rev_before)
	assert_int(p_mid.stuck).is_equal(Passenger.Stuck.NONE)
	assert_bool(p_mid.is_moving()).is_true()
	# Trail is 600 mm behind p_mid (< GAP_MM = 700), so it must meter to 0 immediately.
	assert_int(sim.arrival_files.step_of(sim, trail, PassengerSim.RUN_MM)).is_equal(0)


func test_distant_gate_branches_do_not_cross_block_and_meter_on_merge() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 17))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 8), 3)
	for y in 17:
		if y != 8:
			grid.apply(BuildEdit.place_wall(Vector2i(13, y), BuildGrid.Side.WEST))
	var place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(13, 8), 1)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, place):
		assert_bool(grid.apply(edit).ok).is_true()
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000), 67)
	var sim := _world.sim
	_world.step()

	# Branch A from (2, 1) -> (10, 8) -> (13, 8); Branch B from (2, 15) -> (10, 8) -> (13, 8).
	var path_a: Array[Vector2i] = []
	var path_b: Array[Vector2i] = []
	for y in range(1, 8):
		path_a.append(Vector2i(2, y))
	for x in range(2, 14):
		path_a.append(Vector2i(x, 8))
	for y in range(15, 8, -1):
		path_b.append(Vector2i(2, y))
	for x in range(2, 14):
		path_b.append(Vector2i(x, 8))

	var pax_a := _make_airside_walker(sim, path_a)
	var pax_b := _make_airside_walker(sim, path_b)
	assert_int(pax_a.remaining_mm()).is_equal(pax_b.remaining_mm())
	sim.mark_changed()

	# 14 m apart on disjoint branches: neither freezes the other.
	assert_int(sim.arrival_files.step_of(sim, pax_a, PassengerSim.WALK_MM)).is_equal(
		PassengerSim.WALK_MM
	)
	assert_int(sim.arrival_files.step_of(sim, pax_b, PassengerSim.WALK_MM)).is_equal(
		PassengerSim.WALK_MM
	)

	# Walk both toward the merge at (10, 8); advance pax_a near merge so fast pax_b catches up.
	pax_a.path_index = 14
	pax_a.at = path_a[14]
	pax_b.path_index = 8
	pax_b.at = path_b[8]
	pax_b.late = true
	sim.mark_changed()
	var saw_converged := false
	var min_converged_gap := 1000000
	for _i in 220:
		_world.step()
		if (
			pax_a.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and pax_b.stage == Passenger.Stage.TO_AIRSIDE_EXIT
			and pax_a.is_moving()
			and pax_b.is_moving()
		):
			if pax_a.at.x >= 9 and pax_b.at.x >= 9:
				saw_converged = true
				min_converged_gap = mini(
					min_converged_gap, absi(pax_a.remaining_mm() - pax_b.remaining_mm())
				)
		if (
			pax_a.stage != Passenger.Stage.TO_AIRSIDE_EXIT
			or pax_b.stage != Passenger.Stage.TO_AIRSIDE_EXIT
		):
			break
	assert_bool(saw_converged).is_true()
	assert_int(min_converged_gap).is_greater_equal(ArrivalFiles.GAP_MM)


func _make_deplaner(
	sim: PassengerSim, exit_id: int, walk: Array[Vector3], apron_mm: int
) -> Passenger:
	var p := Passenger.new()
	p.id = sim._next_id
	sim._next_id += 1
	p.direction = Passenger.Direction.ARRIVING
	p.flight_id = PassengerTestWorld.FLIGHT
	p.cleared = true
	p.exit_object = exit_id
	p.at = sim.layout.door_cell(sim.grid, exit_id)
	p.clear_path()
	p.stage = Passenger.Stage.DEPLANING
	p.apron = walk.duplicate()
	p.apron_mm = apron_mm
	sim._passengers.append(p)
	sim._by_id[p.id] = p
	return p


func _make_airside_walker(sim: PassengerSim, path: Array[Vector2i]) -> Passenger:
	var p := Passenger.new()
	p.id = sim._next_id
	sim._next_id += 1
	p.direction = Passenger.Direction.ARRIVING
	p.flight_id = PassengerTestWorld.FLIGHT
	p.cleared = true
	p.stage = Passenger.Stage.TO_AIRSIDE_EXIT
	p.at = path[0]
	p.set_path(path.duplicate())
	sim._passengers.append(p)
	sim._by_id[p.id] = p
	return p


func _make_road_walker(sim: PassengerSim, path: Array[Vector2i]) -> Passenger:
	var p := Passenger.new()
	p.id = sim._next_id
	sim._next_id += 1
	p.direction = Passenger.Direction.ARRIVING
	p.flight_id = PassengerTestWorld.FLIGHT
	p.cleared = false
	p.stage = Passenger.Stage.TO_ROAD_EXIT
	p.at = path[0]
	p.set_path(path.duplicate())
	sim._passengers.append(p)
	sim._by_id[p.id] = p
	return p
