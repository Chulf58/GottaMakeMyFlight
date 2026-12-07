class_name TestSlice10PerfFixes
extends GdUnitTestSuite
## Regression tests for Slice 10 Wave-3 performance & HUD regression fixes:
## 1. SimClock.will_step_again_this_frame() + PassengerSim late cache on step 10
## 2. PassengerSim.cached_late_by_flight() populates _late_cache_key & _late_tightest
## 3. GridPathing.rebuild() 100% edge/weight/disabled/path parity (staff + passenger)
## 4. PassengerSim.is_exposed_outdoors() O(1) door cache parity + route_version invalidation
## 5. StaffCharacters._idle_ramp_patrol_pose() segment_hits_wall abort failure caching

var _worlds: Array[PassengerTestWorld] = []
var _nodes: Array[Node] = []
var _paths: Array[String] = []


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
	for path in _paths:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(path + ".tmp")
	_paths.clear()


func test_sim_clock_will_step_again_populates_late_cache_on_final_step() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 280), 17)
	_worlds.append(world)

	for i in 4:
		var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = i % 3
		p.stage = Passenger.Stage.TO_SECURITY
		p.at = Vector2i(16, 12)
		p.clear_path()
		p.late = true
	world.sim.mark_changed()

	var dep_path := SaveTestKit.run_path("slice10_hud_dep")
	var alert_path := SaveTestKit.run_path("slice10_hud_alert")
	_paths.append(dep_path)
	_paths.append(alert_path)

	var hud := PassengerHud.new()
	hud.debug_tools = false
	hud.departures_settings_path = dep_path
	hud.alert_settings_path = alert_path
	hud.clock = world.clock
	hud.flights = world.flights
	hud.sim = world.sim
	add_child(hud)
	_nodes.append(hud)

	var step_flags: Array[bool] = []
	var accum_at_emit: Array[float] = []
	var listener := func(_t: int) -> void:
		step_flags.append(world.clock.will_step_again_this_frame())
		accum_at_emit.append(world.clock._accumulator)
	world.clock.ticked.connect(listener)

	# 15 steps worth of delta: caps at MAX_STEPS_PER_FRAME=10 while accumulator still >= STEP.
	world.clock.advance(SimClock.STEP * 15.0)
	world.clock.ticked.disconnect(listener)

	assert_int(step_flags.size()).is_equal(SimClock.MAX_STEPS_PER_FRAME)
	for i in SimClock.MAX_STEPS_PER_FRAME - 1:
		assert_bool(step_flags[i]).is_true()
		assert_float(accum_at_emit[i]).is_greater_equal(SimClock.STEP)
	assert_bool(step_flags[SimClock.MAX_STEPS_PER_FRAME - 1]).is_false()
	assert_float(accum_at_emit[SimClock.MAX_STEPS_PER_FRAME - 1]).is_greater_equal(SimClock.STEP)

	assert_bool(world.sim.has_fresh_late_cache()).is_true()
	var replays_before := SecurityForecast.replays_played
	hud.refresh()
	assert_int(SecurityForecast.replays_played).is_equal(replays_before)


func test_will_step_again_false_when_paused_mid_frame() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	var seen: Array[bool] = []
	var pause_on_3 := func(t: int) -> void:
		if t == 3:
			clock.set_paused(true)
		seen.append(clock.will_step_again_this_frame())
	clock.ticked.connect(pause_on_3)
	clock.advance(SimClock.STEP * 6.0)
	clock.ticked.disconnect(pause_on_3)
	assert_array(seen).is_equal([true, true, false])


func test_cached_late_by_flight_populates_tightest_and_cache_key() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 280), 19)
	_worlds.append(world)

	for i in 3:
		var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = i % 2
		p.stage = Passenger.Stage.TO_SECURITY
		p.at = Vector2i(16, 12)
		p.clear_path()
		p.late = true
	world.sim.mark_changed()
	world.sim._late_cache_key = []
	world.sim._late_by_flight = {}
	world.sim._late_tightest = {}

	var by_flight := world.sim.cached_late_by_flight()
	assert_dict(by_flight).is_not_empty()
	assert_bool(world.sim.has_fresh_late_cache()).is_true()
	assert_dict(world.sim._late_tightest).is_not_empty()

	var replays_before := SecurityForecast.replays_played
	var tight := world.sim.cached_tightest_late()
	assert_int(SecurityForecast.replays_played).is_equal(replays_before)
	assert_dict(tight).is_equal(world.sim._late_tightest)


func test_grid_pathing_rebuild_exact_parity_staff_and_passenger() -> void:
	var grid := BuildGrid.new(Vector2i(16, 16))
	for y in range(2, 14):
		for x in range(2, 14):
			(
				assert_bool(
					grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1)).ok
				)
				. is_true()
			)
	EnclosureKit.close_floor(grid)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(7, 13), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(7, 2), 0)
	PassengerTestWorld.place(grid, &"airside_exit_door", Vector2i(10, 2), 0)
	# Divider wall with door at y=8 (place plain walls first so door ends have inline plain walls)
	for x in range(2, 14):
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(x, 8), BuildGrid.Side.NORTH, BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	(
		assert_bool(
			(
				grid
				. apply(
					BuildEdit.place_wall(
						Vector2i(7, 8), BuildGrid.Side.NORTH, BuildGrid.WallKind.DOOR
					)
				)
				. ok
			)
		)
		. is_true()
	)
	# Security scanner & baggage belt
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(5, 10), 0)
	PassengerTestWorld.place(grid, &"baggage_belt", Vector2i(11, 10), 0)
	PassengerTestWorld.place(grid, &"baggage_belt", Vector2i(11, 11), 0)

	for for_staff in [true, false]:
		var fast := GridPathing.new(for_staff)
		fast.rebuild(grid)

		var ref := GridPathing.new(for_staff)
		if not for_staff:
			grid.ensure_divider_doors()
			grid.sync_divider_doors()
		ref._astar.clear()
		ref._width = grid.size.x
		for y in grid.size.y:
			for x in grid.size.x:
				ref._astar.add_point(ref._id(Vector2i(x, y)), Vector2(x, y))
		for y in grid.size.y:
			for x in grid.size.x:
				ref._relink(grid, Vector2i(x, y))

		for y in grid.size.y:
			for x in grid.size.x:
				var c := Vector2i(x, y)
				var id := fast._id(c)
				assert_bool(fast._astar.is_point_disabled(id)).is_equal(
					ref._astar.is_point_disabled(id)
				)
				assert_float(fast._astar.get_point_weight_scale(id)).is_equal(
					ref._astar.get_point_weight_scale(id)
				)
				for offset in GridPathing.NEIGHBOURS:
					var n := c + offset
					if grid.in_bounds(n):
						var nid := fast._id(n)
						assert_bool(fast._astar.are_points_connected(id, nid)).is_equal(
							ref._astar.are_points_connected(id, nid)
						)

	# Verify actual staff path across door, security scanner, and belt fallback vs indoor/outdoor.
	var staff_path := grid.find_staff_path(Vector2i(7, 12), Vector2i(7, 3))
	assert_array(staff_path).is_not_empty()
	assert_array(grid.find_staff_path(Vector2i(0, 0), Vector2i(7, 12))).is_empty()


func test_is_exposed_outdoors_door_cache_parity_and_invalidation() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var air_cell_target := Vector2i(13, 8) + ReferenceTerminal.offset_on(grid)
	var air_place := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, air_cell_target, 2)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, air_place):
		assert_bool(grid.apply(edit).ok).is_true()
	var air_id := grid.object_at(air_cell_target)
	assert_int(air_id).is_greater(0)

	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(50, 200))
	_worlds.append(world)

	assert_array(world.sim.layout.entrances).is_not_empty()
	assert_array(world.sim.layout.exits).is_not_empty()
	assert_array(world.sim.layout.airside_exits).is_not_empty()
	var ent_id: int = world.sim.layout.entrances[0]
	var exit_id: int = world.sim.layout.exits[0]
	var ent_cell := world.sim.layout.door_cell(grid, ent_id)
	var exit_cell := world.sim.layout.door_cell(grid, exit_id)
	var air_cell := world.sim.layout.door_cell(grid, air_id)

	var p_ent := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p_ent.stage = Passenger.Stage.SPAWNED
	p_ent.at = ent_cell
	var ent_out := world.sim.layout.door_outward(grid, ent_id)
	var ent_out_v := Vector3(ent_out.x, 0.0, ent_out.y)
	p_ent.apron = [
		grid.cell_to_world(ent_cell) + ent_out_v * 3.0,
		grid.cell_to_world(ent_cell),
	]
	p_ent.apron_mm = 1000
	# At outdoor approach -> exposed
	assert_bool(world.sim.is_exposed_outdoors(p_ent)).is_true()
	# On doorway threshold -> covered
	p_ent.apron_mm = 2600
	assert_bool(world.sim.is_exposed_outdoors(p_ent)).is_false()

	# Exit door cell & threshold covered, outdoor leg exposed
	var p_exit := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p_exit.stage = Passenger.Stage.APRON
	p_exit.at = exit_cell
	var exit_out := world.sim.layout.door_outward(grid, exit_id)
	var exit_out_v := Vector3(exit_out.x, 0.0, exit_out.y)
	p_exit.apron = [
		grid.cell_to_world(exit_cell),
		grid.cell_to_world(exit_cell) + exit_out_v * 3.0,
	]
	p_exit.apron_mm = 2000
	assert_bool(world.sim.is_exposed_outdoors(p_exit)).is_true()
	p_exit.apron_mm = 400
	assert_bool(world.sim.is_exposed_outdoors(p_exit)).is_false()

	# Airside exit door cell is cached in _door_cell_set & threshold covered
	world.sim._ensure_door_cache()
	assert_bool(world.sim._door_cell_set.has(air_cell)).is_true()
	var p_air := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p_air.stage = Passenger.Stage.DEPLANING
	p_air.at = air_cell
	var air_out := world.sim.layout.door_outward(grid, air_id)
	var air_out_v := Vector3(air_out.x, 0.0, air_out.y)
	p_air.apron = [
		grid.cell_to_world(air_cell) + air_out_v * 3.0,
		grid.cell_to_world(air_cell),
	]
	p_air.apron_mm = 2600
	assert_bool(world.sim.is_exposed_outdoors(p_air)).is_false()

	# Indoor cell (not a door cell) -> not exposed
	var p_in := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p_in.stage = Passenger.Stage.SEATED
	p_in.at = Vector2i(14, 10)
	assert_bool(world.sim.is_exposed_outdoors(p_in)).is_false()

	# Removing exit_door bumps route_version and invalidates the door cache.
	assert_bool(world.sim._door_cell_set.has(exit_cell)).is_true()
	assert_bool(grid.apply(BuildEdit.remove_object(exit_id)).ok).is_true()
	world.sim._ensure_door_cache()
	assert_bool(world.sim._door_cell_set.has(exit_cell)).is_false()


func test_idle_ramp_patrol_segment_hits_wall_abort_caches_failure() -> void:
	var grid := BuildGrid.new(Vector2i(18, 18))
	for y in range(4, 12):
		for x in range(4, 12):
			(
				assert_bool(
					grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1)).ok
				)
				. is_true()
			)
	EnclosureKit.close_floor(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(50, 500))
	_worlds.append(world)
	world.auto_staff = false

	var chars := StaffCharacters.new()
	chars.clock = world.clock
	chars.staff = world.staff
	chars.flights = world.flights
	add_child(chars)
	_nodes.append(chars)

	var rid := world.staff.hire(StaffMember.Role.RAMP)
	var m := world.staff.get_member(rid)
	m.state = StaffMember.State.IDLE
	m.at = Vector2i(2, 7)
	chars.sync(true)

	# Seed an active return path whose next step crosses the sealed terminal wall at x=4.
	var from_out := grid.cell_to_world(Vector2i(3, 7)) + Vector3(0.48, 0.0, 0.0)
	var inside_wall := grid.cell_to_world(Vector2i(5, 7))
	var patrol_target := grid.cell_to_world(Vector2i(1, 7))
	var loop := {
		"points": [{"pos": patrol_target, "face": from_out, "pause": true}],
		"legs": [{"pause": 20.0, "walk": 0.0, "total": 20.0}],
		"total_ticks": 20,
	}
	chars._cur[rid] = from_out
	chars._ramp_loop_key = "test_wall_abort"
	chars._ramp_state[rid] = {
		"was_busy": false,
		"returning": true,
		"path": [from_out, inside_wall],
		"idx": 1,
		"tick": 1,
	}

	StaffCharacters.ramp_plan_calls = 0
	var pose1 := chars._idle_ramp_patrol_pose(rid, 0, loop, 2.0, false)
	assert_str(String(pose1["clip"])).is_equal("idle")
	var st: Dictionary = chars._ramp_state[rid]
	assert_bool(st.has("fail_rv")).is_true()
	assert_int(int(st["fail_rv"])).is_equal(grid.route_version())
	assert_str(String(st["fail_loop"])).is_equal("test_wall_abort")

	# Subsequent ticks reuse cached_fail without re-planning.
	for t in [3.0, 4.0, 5.0]:
		var pose_n := chars._idle_ramp_patrol_pose(rid, 0, loop, t, false)
		assert_str(String(pose_n["clip"])).is_equal("idle")
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(0)
