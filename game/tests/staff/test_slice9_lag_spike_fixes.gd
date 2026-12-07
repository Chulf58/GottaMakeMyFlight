class_name TestSlice9LagSpikeFixes
extends GdUnitTestSuite
## Regression tests for Slice 9 Wave-3 lag-spike fixes & clock-jump guard:
## - RampCharacters blocked return / shuttle approach retry cache
## - CleanerJobs non-pool patrol cache, same-tick nearest() memo, StaffPosts octile pruning,
##   and StaffSim bounded half-eviction path cache
## - PassengerSim._on_occurrence_added is_doors_closed guard, pax=0 fast path, EntranceLine dedupe
## - HUD / DeparturesBoard / AlertStack cached late-count reuse without duplicate SecurityForecast
## - ContactShadow dirty-gate skipping redundant MultiMesh uploads when unchanged

const SITE := preload("res://build/terminal_site.tres")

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
	CleanerJobs.clear_patrol_cache()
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


func test_ramp_blocked_return_and_shuttle_approach_retry_cache() -> void:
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
	m.at = Vector2i(7, 7)
	chars.sync(true)
	# Simulate returning from an indoor job while sealed inside with no door to apron.
	chars._ramp_state[rid] = {"was_busy": true, "returning": false, "tick": world.clock.tick}
	StaffCharacters.ramp_plan_calls = 0
	for _i in 6:
		world.clock.tick += 1
		chars.sync(false, false, true)
	# First blocked tick plans once; next 5 blocked ticks reuse the failure cache.
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(1)

	# Shuttle approach retry cache when blocked by walls with no route.
	var bag_sim := auto_free(BaggageSim.new()) as BaggageSim
	add_child(bag_sim)
	bag_sim.bind(world.clock, world.flights, grid, world.sim)
	chars.baggage = bag_sim
	var shuttle := BaggageShuttle.new()
	shuttle.id = 99
	shuttle.phase = BaggageShuttle.Phase.TO_BAG_ROOM
	shuttle.transfer_start_tick = world.clock.tick + 100
	shuttle.bay_door_id = 0
	shuttle.bay_outside_world = grid.cell_to_world(Vector2i(15, 7))
	shuttle.bay_door_world = grid.cell_to_world(Vector2i(11, 7))
	shuttle.bay_inside_world = grid.cell_to_world(Vector2i(10, 7))
	shuttle.pickup_world = grid.cell_to_world(Vector2i(16, 7))
	shuttle.origin_world = shuttle.bay_outside_world
	shuttle.target_world = shuttle.bay_inside_world
	shuttle.waypoints = [shuttle.bay_outside_world, shuttle.bay_door_world]
	bag_sim._shuttles.append(shuttle)
	bag_sim._shuttle_by_id[99] = shuttle
	m.ramp_job = StaffMember.RampJob.SHUTTLE
	m.ramp_shuttle_id = 99
	chars._cur[rid] = grid.cell_to_world(Vector2i(7, 7))
	chars._ramp_approach[rid] = {"shuttle_id": 99, "phase": shuttle.phase, "active": false}
	StaffCharacters.ramp_plan_calls = 0
	for _i in 6:
		world.clock.tick += 1
		chars.sync(false, false, true)
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(1)

	# Opening a door bumps route_version and invalidates the blocked retry cache.
	var door_res := grid.apply(BuildEdit.place_object(&"exit_door", Vector2i(11, 7), 1))
	assert_bool(door_res.ok).is_true()
	world.clock.tick += 1
	chars.sync(false, false, true)
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(2)

	# _idle_ramp_patrol_pose invalidates blocked fail cache when patrol["pos"] enters open space.
	var from_out := grid.cell_to_world(Vector2i(1, 7))
	var p_blocked := grid.cell_to_world(Vector2i(7, 7))
	var p_open := grid.cell_to_world(Vector2i(3, 7))
	var loop := {
		"points":
		[
			{"pos": p_blocked, "face": from_out, "pause": true},
			{"pos": p_open, "face": from_out, "pause": true},
		],
		"legs":
		[
			{"pause": 10.0, "walk": 0.0, "total": 10.0},
			{"pause": 10.0, "walk": 0.0, "total": 10.0},
		],
		"total_ticks": 20,
	}
	m.ramp_job = StaffMember.RampJob.NONE
	m.ramp_shuttle_id = 0
	chars._cur[rid] = from_out
	chars._ramp_state[rid] = {"was_busy": true, "returning": false, "tick": 0}
	chars._ramp_loop_key = "test_patrol_target"
	StaffCharacters.ramp_plan_calls = 0
	var pose_b1 := chars._idle_ramp_patrol_pose(rid, 0, loop, 1.0, false)
	var pose_b2 := chars._idle_ramp_patrol_pose(rid, 0, loop, 2.0, false)
	assert_str(String(pose_b1["clip"])).is_equal("idle")
	assert_str(String(pose_b2["clip"])).is_equal("idle")
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(1)
	var pose_open := chars._idle_ramp_patrol_pose(rid, 0, loop, 11.0, false)
	assert_int(StaffCharacters.ramp_plan_calls).is_equal(2)
	assert_str(String(pose_open["clip"])).is_equal("walk")


func test_cleaner_non_pool_patrol_nearest_dedupe_and_take_nearest_pruning() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(12, 23), 2)
	var d_far := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(20, 4), 0)
	var d_mid := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(12, 12), 0)
	var d_near := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(6, 18), 0)
	grid.apply(BuildEdit.place_object(MessSim.BIN_ID, Vector2i(10, 15), 0))
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)
	world.auto_staff = false

	var cid := world.staff.hire(StaffMember.Role.CLEANER)
	var cleaner := world.staff.get_member(cid)
	cleaner.at = Vector2i(12, 16)
	cleaner.state = StaffMember.State.IDLE

	# Non-pool patrol populates _grid_patrol_cached and matches uncached.
	CleanerJobs.clear_patrol_cache()
	var warm_patrol := CleanerJobs.patrol_path(world.staff, cleaner, 50)
	assert_int(warm_patrol.size()).is_greater_equal(2)
	assert_bool(CleanerJobs._grid_patrol_cached).is_true()
	CleanerJobs.clear_patrol_cache()
	world.staff.forecast = true
	var forecast_patrol := CleanerJobs.patrol_path(world.staff, cleaner, 50)
	assert_bool(CleanerJobs._grid_patrol_cached).is_false()
	world.staff.forecast = false
	assert_array(warm_patrol).is_equal(forecast_patrol)

	# Same-tick CleanerJobs.nearest() memoization avoids duplicate A* across 3 calls.
	world.sim.messes.add(MessSim.Kind.LITTER, Vector2i(14, 16))
	CleanerJobs.clear_patrol_cache()
	CleanerJobs.path_calls = 0
	var n1 := CleanerJobs.nearest(world.staff, cleaner)
	var calls_after_first := CleanerJobs.path_calls
	assert_dict(n1).is_not_empty()
	assert_int(calls_after_first).is_greater(0)
	var n2 := CleanerJobs.nearest(world.staff, cleaner)
	var n3 := CleanerJobs.nearest(world.staff, cleaner)
	assert_int(CleanerJobs.path_calls).is_equal(calls_after_first)
	assert_int(int(n2["job"])).is_equal(int(n1["job"]))
	assert_array(n3["path"]).is_equal(n1["path"])

	# StaffPosts._take_nearest() picks shortest real path (not octile), tie-breaks by index,
	# and evaluates multi-entrance pool routes accurately.
	var tie_grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(tie_grid, &"entrance_door", Vector2i(10, 23), 2)
	var d_tie_first := PassengerTestWorld.place(tie_grid, &"checkin_desk", Vector2i(6, 12), 0)
	var d_tie_second := PassengerTestWorld.place(tie_grid, &"checkin_desk", Vector2i(14, 12), 0)
	var tie_world := PassengerTestWorld.make(tie_grid, FlightSim.schedule_starts(0))
	_worlds.append(tie_world)
	tie_world.auto_staff = false
	var tie_aid := tie_world.staff.hire(StaffMember.Role.CHECKIN)
	var tie_agent := tie_world.staff.get_member(tie_aid)
	tie_agent.state = StaffMember.State.IDLE
	tie_agent.at = Vector2i(10, 13)
	var tie_picked := {}
	var tie_cb := func(
		_m: StaffMember, st: int, _slot: StaffMember.Slot, _way: Array[Vector2i]
	) -> void:
		tie_picked["st"] = st
	var tie_ok := StaffPosts._take_nearest(
		tie_world.staff, tie_agent, StaffMember.Slot.PRIMARY, tie_cb
	)
	assert_bool(tie_ok).is_true()
	assert_int(int(tie_picked["st"])).is_equal(d_tie_first)
	assert_int(d_tie_second).is_greater(d_tie_first)

	# Wall detour on octile-closest desk lets further-octile desk win by shorter real path.
	var detour_grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(detour_grid, &"entrance_door", Vector2i(4, 23), 2)
	PassengerTestWorld.place(detour_grid, &"entrance_door", Vector2i(20, 23), 2)
	var d_octile_close := PassengerTestWorld.place(detour_grid, &"checkin_desk", Vector2i(4, 12), 0)
	var d_path_close := PassengerTestWorld.place(detour_grid, &"checkin_desk", Vector2i(12, 16), 0)
	for wx in range(1, 20):
		var wall_res := detour_grid.apply(
			BuildEdit.place_wall(Vector2i(wx, 15), BuildGrid.Side.NORTH)
		)
		assert_bool(wall_res.ok).is_true()
	var detour_world := PassengerTestWorld.make(detour_grid, FlightSim.schedule_starts(0))
	_worlds.append(detour_world)
	detour_world.auto_staff = false
	var detour_aid := detour_world.staff.hire(StaffMember.Role.CHECKIN)
	var detour_agent := detour_world.staff.get_member(detour_aid)
	detour_agent.state = StaffMember.State.IDLE
	detour_agent.at = Vector2i(4, 16)
	var detour_picked := {}
	var detour_cb := func(
		_m: StaffMember, st: int, _slot: StaffMember.Slot, _way: Array[Vector2i]
	) -> void:
		detour_picked["st"] = st
	var detour_ok := StaffPosts._take_nearest(
		detour_world.staff, detour_agent, StaffMember.Slot.PRIMARY, detour_cb
	)
	assert_bool(detour_ok).is_true()
	assert_int(int(detour_picked["st"])).is_equal(d_path_close)
	assert_int(d_octile_close).is_greater(0)

	# Multi-entrance in_pool() case chooses station nearest any entrance door.
	var pool_grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(pool_grid, &"entrance_door", Vector2i(2, 23), 2)
	PassengerTestWorld.place(pool_grid, &"entrance_door", Vector2i(20, 23), 2)
	var d_deep := PassengerTestWorld.place(pool_grid, &"checkin_desk", Vector2i(11, 5), 0)
	var d_east := PassengerTestWorld.place(pool_grid, &"checkin_desk", Vector2i(20, 19), 0)
	var pool_world := PassengerTestWorld.make(pool_grid, FlightSim.schedule_starts(0))
	_worlds.append(pool_world)
	pool_world.auto_staff = false
	var pool_aid := pool_world.staff.hire(StaffMember.Role.CHECKIN)
	var pool_agent := pool_world.staff.get_member(pool_aid)
	var pool_picked := {}
	var pool_cb := func(
		_m: StaffMember, st: int, _slot: StaffMember.Slot, _way: Array[Vector2i]
	) -> void:
		pool_picked["st"] = st
	var pool_ok := StaffPosts._take_nearest(
		pool_world.staff, pool_agent, StaffMember.Slot.PRIMARY, pool_cb
	)
	assert_bool(pool_ok).is_true()
	assert_int(int(pool_picked["st"])).is_equal(d_east)
	assert_int(d_deep).is_greater(0)

	# _finish_disposal(m) invalidates sig_fresh so a second idle cleaner on the same tick
	# immediately claims a newly proactive bin instead of hitting a stale {} memo.
	var disp_grid := PassengerTestWorld.floored(Vector2i(16, 16))
	PassengerTestWorld.place(disp_grid, &"entrance_door", Vector2i(8, 15), 2)
	var bin_id := PassengerTestWorld.place(disp_grid, MessSim.BIN_ID, Vector2i(8, 8), 0)
	assert_int(bin_id).is_greater(0)
	var disp_world := PassengerTestWorld.make(disp_grid, FlightSim.schedule_starts(0))
	_worlds.append(disp_world)
	disp_world.auto_staff = false
	for _k in MessSim.BIN_EMPTY_MIN - 1:
		assert_bool(disp_world.sim.messes.add_to_bin(bin_id)).is_true()
	var c1 := disp_world.staff.get_member(disp_world.staff.hire(StaffMember.Role.CLEANER))
	var c2 := disp_world.staff.get_member(disp_world.staff.hire(StaffMember.Role.CLEANER))
	c1.state = StaffMember.State.ON_DUTY
	c1.bag_carry = StaffMember.BagCarry.TO_BIN
	c1.bag_target = bin_id
	c1.work_left = 0
	c1.at = disp_world.sim.messes.bin_approach(bin_id)
	c2.state = StaffMember.State.IDLE
	c2.at = Vector2i(8, 12)
	CleanerJobs.clear_patrol_cache()
	# Pre-populate c2's same-tick memo with {} before disposal promotes the bin.
	assert_dict(CleanerJobs.nearest(disp_world.staff, c2)).is_empty()
	disp_world.staff.step()
	assert_int(disp_world.sim.messes.fill_of(bin_id)).is_equal(MessSim.BIN_EMPTY_MIN)
	assert_bool(c2.job_bin).is_true()
	assert_int(c2.job).is_equal(bin_id)

	# StaffSim._staff_path_cache uses oldest-half eviction instead of full wipe.
	world.staff._staff_path_cache.clear()
	for i in StaffSim.MAX_PATH_CACHE:
		world.staff._staff_path_cache[Vector4i(i, 0, i, 1)] = [Vector2i(i, 0)] as Array[Vector2i]
	var way := world.staff.staff_path(Vector2i(12, 16), Vector2i(14, 16))
	assert_array(way).is_not_empty()
	assert_int(world.staff._staff_path_cache.size()).is_equal(StaffSim.MAX_PATH_CACHE / 2 + 1)


func test_clock_jump_occurrence_added_skips_closed_flight_and_pax_zero_fast_path() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 16))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 15), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 400))
	_worlds.append(world)

	# Jump clock past doors_close_tick of a newly issued occurrence; _on_occurrence_added must
	# skip schedule_flight() without pushing an error.
	var occ := "O0N1-d0"
	world.clock.tick = 100
	world.flights.tick = 100
	world.sim.tick = 100
	var rec := world.flights._record(
		occ, [0, 0, 0, 0, 0, 5, 10, 20, 30, 40, 50, 60], "A", "O0N1", 0
	)
	world.flights._insert(rec)
	assert_bool(world.flights.is_doors_closed(occ)).is_true()
	world.sim._on_occurrence_added(occ)
	assert_bool(world.sim._scheduled.has(occ)).is_false()

	# Jumping FlightSim.on_tick() across [issue_tick..DOORS_CLOSED] emits occurrence_added
	# into PassengerSim._on_occurrence_added() cleanly with zero push_error.
	var jump_world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(jump_world)
	assert_bool(jump_world.flights.open_airport()).is_true()
	var jump_terms := TestFlightContracts.terms("JUMP", 17 * 60)
	assert_bool(jump_world.flights.accept_contract(jump_terms)).is_true()
	var jump_contract := jump_world.flights.contract_of("JUMP")
	var issue_tick := FlightTimetable.issue_tick(jump_contract, 1, jump_world.flights.epoch)
	var jump_starts := FlightTimetable.starts_for(jump_contract, 1, jump_world.flights.epoch)
	var doors_tick := jump_starts[FlightSim.State.DOORS_CLOSED]
	assert_int(issue_tick).is_greater(jump_world.flights.tick)
	jump_world.clock.tick = doors_tick + 10
	jump_world.sim.tick = doors_tick + 10
	jump_world.flights.on_tick(doors_tick + 10)
	assert_bool(jump_world.flights.is_doors_closed("JUMP-d1")).is_true()
	assert_bool(jump_world.sim._scheduled.has("JUMP-d1")).is_false()

	# pax=0 fast path: sim.revision stays flat, EntranceLine.derive() runs once per layout change.
	world.sim._schedule.clear()
	world.sim._arrival_schedule.clear()
	world.sim.entrance._derive_key.clear()
	world.sim.entrance.derive_calls = 0
	var rev_before := world.sim.revision
	var replays_before := SecurityForecast.replays_played
	for _i in 5:
		world.step()
	assert_int(world.sim.revision).is_equal(rev_before)
	assert_int(SecurityForecast.replays_played).is_equal(replays_before)
	assert_int(world.sim.entrance.derive_calls).is_equal(1)


func test_hud_late_count_reuse_avoids_duplicate_security_forecast_in_hud() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(200, 280), 17)
	_worlds.append(world)

	for i in 6:
		var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.carry_on = i % 3
		p.stage = Passenger.Stage.TO_SECURITY
		p.at = Vector2i(16, 12)
		p.clear_path()
		p.late = true
	world.sim.mark_changed()
	world.step()

	var exact_by_flight := LateCount.by_flight(world.sim)
	var exact_tight := LateCount.tightest_overall(world.sim)
	var exact_cause := LateCount.alert_cause(world.sim, world.flights)
	assert_dict(exact_by_flight).is_not_empty()
	assert_dict(exact_tight).is_not_empty()

	var board_path := SaveTestKit.run_path("slice9_board")
	var stack_path := SaveTestKit.run_path("slice9_stack")
	_paths.append(board_path)
	_paths.append(stack_path)

	var board := DeparturesBoard.new()
	board.settings_path = board_path
	board.flights = world.flights
	board.clock = world.clock
	board.passengers = world.sim
	add_child(board)
	_nodes.append(board)
	board.set_shown(true)

	var cam := TycoonCamera.new()
	var eye := Camera3D.new()
	eye.name = "Camera3D"
	cam.add_child(eye)
	add_child(cam)
	_nodes.append(cam)

	var stack := AlertStack.new()
	stack.settings_path = stack_path
	stack.sim = world.sim
	stack.flights = world.flights
	stack.camera = cam
	add_child(stack)
	_nodes.append(stack)

	# Warm cache on a tick, then measure HUD reads with SecurityForecast replay count.
	world.step()
	exact_by_flight = LateCount.by_flight(world.sim)
	exact_tight = LateCount.tightest_overall(world.sim)
	exact_cause = LateCount.alert_cause(world.sim, world.flights)

	var replays_before := SecurityForecast.replays_played
	board.refresh()
	stack.refresh()
	assert_int(SecurityForecast.replays_played).is_equal(replays_before)
	assert_int(board.late_count_of(PassengerTestWorld.FLIGHT)).is_equal(
		int(exact_by_flight.get(PassengerTestWorld.FLIGHT, 0))
	)
	assert_str(stack.card_text(LateCount.ALERT_KEY)).is_equal(
		"%s\n%s" % [exact_cause[0]["title"], exact_cause[0]["detail"]]
	)


func test_contact_shadow_dirty_gate_updates_and_skips_redundant_uploads() -> void:
	var grid := BuildGrid.new(Vector2i(14, 10))
	for y in range(2, 7):
		for x in range(2, 8):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	EnclosureKit.close_floor(grid)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(4, 6), 2)
	var desk_id := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(3, 3), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
	_worlds.append(world)
	world.auto_staff = false

	var chars := StaffCharacters.new()
	chars.clock = world.clock
	chars.staff = world.staff
	add_child(chars)
	_nodes.append(chars)

	var sid := world.staff.hire(StaffMember.Role.CHECKIN)
	var m := world.staff.get_member(sid)
	m.station = desk_id
	m.at = world.staff.spot_of(desk_id)
	m.state = StaffMember.State.ON_DUTY
	world.staff.rederive()

	chars.sync(true)
	ContactShadow.batch_uploads = 0
	chars.draw()
	assert_int(ContactShadow.batch_uploads).is_equal(1)
	assert_int(ContactShadow.batch_count(chars)).is_equal(1)

	# Repeated unchanged draw() skips MultiMesh rebuild completely.
	chars.draw()
	chars.draw()
	assert_int(ContactShadow.batch_uploads).is_equal(1)

	# Moving or toggling visibility updates immediately.
	var node := chars.node_for(sid)
	node.visible = false
	chars.draw()
	assert_int(ContactShadow.batch_uploads).is_equal(2)
	assert_int(ContactShadow.batch_count(chars)).is_equal(0)

	node.visible = true
	chars.draw()
	assert_int(ContactShadow.batch_uploads).is_equal(3)
	assert_int(ContactShadow.batch_count(chars)).is_equal(1)
