class_name TestSlice11aLateAndStaffPerf
extends GdUnitTestSuite
## Regression tests for Slice 11A performance & cache parity fixes:
## 1. LateCount beat-coherent slack cache vs exact LateCount.tightest_overall()
##    parity and invalidation on env_revision, _staff_duty_rev, stage/station,
##    and beat expiry.
## 2. JourneyForecast._soonest_scanner() exact boundary dedupe parity.
## 3. StaffCharacters._cached_ramp_loop() cache hit across sync(true) and
##    stand_grounds() toggles, with invalidation on route_version changes.
## 4. StaffSim._reconcile() workable-post cache parity across staff_changed
##    and invalidation on wall/door edits.

var _worlds: Array[PassengerTestWorld] = []
var _nodes: Array[Node] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	SecurityForecast.every_tick = false
	SecurityForecast.end_boundary()
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()
	for world in _worlds:
		world.free_all()
	_worlds.clear()


func test_late_count_beat_cache_matches_exact_and_invalidates() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(240, 340), 17)
	_worlds.append(world)
	world.run_to(30)

	var sim := world.sim
	var passengers: Array[Passenger] = []
	for i in 10:
		var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = i % 3
		p.liquids = i % 2 == 0
		p.alarm = i % 4 == 0
		p.stage = Passenger.Stage.TO_CHECKIN if i < 5 else Passenger.Stage.TO_SECURITY
		p.at = Vector2i(16, 12)
		p.clear_path()
		p.late = true
		passengers.append(p)
	sim.mark_changed()

	# Stepping populates beat-coherent caches and matches exact tightest_overall().
	for _t in PassengerSim.BEAT_TICKS + 2:
		world.step()
		for p in passengers:
			if not p.is_done() and not p.is_arriving():
				p.late = true
		sim.mark_changed()
		SecurityForecast.begin_boundary(sim)
		var cached := LateCount.tightest_overall_cached(sim)
		var exact := LateCount.tightest_overall(sim)
		SecurityForecast.end_boundary()
		assert_dict(cached).is_equal(exact)

	# Verify invalidation on env_revision, _staff_duty_rev, stage/station, and beat expiry.
	SecurityForecast.begin_boundary(sim)
	var base := LateCount.tightest_overall_cached(sim)
	SecurityForecast.end_boundary()
	var probe := passengers[0]
	assert_bool(probe._late_slack_tick >= 0).is_true()

	sim.env_revision += 1
	assert_bool(LateCount._has_fresh_slack(sim, probe, int(sim.flights._revision))).is_false()
	SecurityForecast.begin_boundary(sim)
	assert_dict(LateCount.tightest_overall_cached(sim)).is_equal(LateCount.tightest_overall(sim))
	SecurityForecast.end_boundary()

	sim._staff_duty_rev += 1
	assert_bool(LateCount._has_fresh_slack(sim, probe, int(sim.flights._revision))).is_false()
	SecurityForecast.begin_boundary(sim)
	assert_dict(LateCount.tightest_overall_cached(sim)).is_equal(LateCount.tightest_overall(sim))
	SecurityForecast.end_boundary()

	probe.stage = Passenger.Stage.TO_GATE
	probe.cleared = true
	probe.station = 0
	sim.mark_changed()
	assert_bool(LateCount._has_fresh_slack(sim, probe, int(sim.flights._revision))).is_false()
	SecurityForecast.begin_boundary(sim)
	assert_dict(LateCount.tightest_overall_cached(sim)).is_equal(LateCount.tightest_overall(sim))
	SecurityForecast.end_boundary()

	probe.station = 99999
	assert_bool(LateCount._has_fresh_slack(sim, probe, int(sim.flights._revision))).is_false()

	probe.station = 0
	SecurityForecast.begin_boundary(sim)
	LateCount.tightest_overall_cached(sim)
	SecurityForecast.end_boundary()
	sim.tick += PassengerSim.BEAT_TICKS
	assert_bool(LateCount._has_fresh_slack(sim, probe, int(sim.flights._revision))).is_false()
	assert_dict(base).is_not_empty()


func test_soonest_scanner_dedupe_matches_uncached_at_boundary() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(240, 340), 23)
	_worlds.append(world)
	world.run_to(30)

	var sim := world.sim
	var group: Array[Passenger] = []
	for i in 8:
		var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = i % 2
		p.liquids = false
		p.alarm = false
		p.late = true
		p.stage = Passenger.Stage.TO_CHECKIN
		p.at = Vector2i(16, 12)
		p.clear_path()
		group.append(p)
	sim.mark_changed()

	SecurityForecast.every_tick = false
	SecurityForecast.begin_boundary(sim)
	var deduped: Array[Vector2i] = []
	for p in group:
		deduped.append(JourneyForecast._soonest_scanner(sim, p.path_end(), p, false))
	SecurityForecast.end_boundary()

	SecurityForecast.every_tick = true
	SecurityForecast.begin_boundary(sim)
	for i in group.size():
		var exact := JourneyForecast._soonest_scanner(sim, group[i].path_end(), group[i], false)
		assert_vector(deduped[i]).is_equal(exact)
	SecurityForecast.end_boundary()
	SecurityForecast.every_tick = false


func test_ramp_loop_cache_survives_sync_snap_and_toggles_until_route_change() -> void:
	var site := preload("res://build/terminal_site.tres") as SiteDefinition
	var grid := SiteGrid.new(site)
	StarterShell.place(grid, site.starter_offset)
	ReferenceTerminal.fill_interior(grid, site.starter_offset)
	var bag_world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 300))
	_worlds.append(bag_world)
	bag_world.auto_staff = false

	var stand_a := StandPlacement.starter_stand(bag_world.grid, site)
	var stand_b := StandPlacement.make(9002, float(stand_a["x"]) + 44.0, float(stand_a["wall_z"]))
	var active_stands := {"A": true}
	bag_world.flights.stand_source = func() -> Dictionary:
		return {"C": {"stand": stand_a, "max_class": PlaneClasses.MEDIUM}}
	bag_world.flights.remote_ground_source = func() -> Dictionary:
		if active_stands["A"]:
			return {"R1": {"stand": stand_b, "max_class": PlaneClasses.MEDIUM}}
		return {}

	var chars := StaffCharacters.new()
	chars.clock = bag_world.clock
	chars.staff = bag_world.staff
	chars.flights = bag_world.flights
	add_child(chars)
	_nodes.append(chars)

	var loop_two := chars._cached_ramp_loop()
	assert_int(chars._ramp_loop_cache.size()).is_equal(1)

	# sync(true) must preserve _ramp_loop_cache instead of rebuilding RampPatrol.
	chars.sync(true)
	assert_int(chars._ramp_loop_cache.size()).is_equal(1)
	var loop_after_snap := chars._cached_ramp_loop()
	assert_dict(loop_after_snap).is_equal(loop_two)

	# Toggling stand_grounds() adds the second stand layout and reuses the first on toggle back.
	active_stands["A"] = false
	bag_world.flights._changed()
	var loop_one := chars._cached_ramp_loop()
	assert_int(chars._ramp_loop_cache.size()).is_equal(2)
	active_stands["A"] = true
	bag_world.flights._changed()
	var loop_two_again := chars._cached_ramp_loop()
	assert_int(chars._ramp_loop_cache.size()).is_equal(2)
	assert_dict(loop_two_again).is_equal(loop_two)
	assert_dict(loop_one).is_not_equal(loop_two)

	# Wall/door route_version change invalidates _ramp_loop_cache cleanly.
	var rv_before := bag_world.grid.route_version()
	var wall_cell := site.starter_offset + Vector2i(4, 4)
	var res := bag_world.grid.apply(
		BuildEdit.place_wall(wall_cell, BuildGrid.Side.NORTH, BuildGrid.WallKind.PLAIN)
	)
	assert_bool(res.ok).is_true()
	assert_int(bag_world.grid.route_version()).is_greater(rv_before)
	assert_dict(chars._ramp_loop_cache).is_empty()


func test_staff_reconcile_workable_cache_survives_staff_changed_and_invalidates_on_edit() -> void:
	var grid := BuildGrid.new(Vector2i(14, 12))
	for y in range(2, 9):
		for x in range(2, 10):
			(
				assert_bool(
					grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1)).ok
				)
				. is_true()
			)
	EnclosureKit.close_floor(grid)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(5, 8), 2)
	var desk := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(4, 4), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 300))
	_worlds.append(world)
	world.auto_staff = false

	var sid := world.staff.hire(StaffMember.Role.CHECKIN)
	var m := world.staff.get_member(sid)
	world.step()
	assert_int(m.station).is_equal(desk)
	assert_bool(world.staff.is_post_workable(desk, StaffMember.Slot.PRIMARY)).is_true()
	var sig_before: Array = world.staff._reconcile_sig.duplicate()
	assert_array(sig_before).is_not_empty()

	# staff_changed increments env_revision without changing grid layout; caches stay warm.
	var env_before := world.sim.env_revision
	world.staff.staff_changed.emit()
	assert_int(world.sim.env_revision).is_greater(env_before)
	assert_bool(world.staff._post_cache_dirty).is_false()
	assert_array(world.staff._reconcile_sig).is_equal(sig_before)

	# Sealing off the desk with an interior wall + door-free barrier invalidates and releases.
	grid.check_staff_reach = false
	for x in range(2, 10):
		grid.apply(
			BuildEdit.place_wall(Vector2i(x, 6), BuildGrid.Side.NORTH, BuildGrid.WallKind.PLAIN)
		)
	grid.check_staff_reach = true
	assert_bool(world.staff.is_post_workable(desk, StaffMember.Slot.PRIMARY)).is_false()
	assert_int(m.station).is_equal(0)
