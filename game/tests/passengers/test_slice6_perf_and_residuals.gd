class_name TestSlice6PerfAndResiduals
extends GdUnitTestSuite
## Regression tests for Slice 6 optimizations and residual fixes:
## - RouteCache bounded half-eviction (never wipes to 0 on overflow)
## - VisitForecast.live_deadline boundary cache parity
## - PassengerSim airside_exits doorway indoor/threshold umbrella exclusion
## - PassengerViews moving seat_clip rewind and draw fast-path parity
## - CorridorLane pass-cache revision stability and BoardingFiles.known parity

const SITE := preload("res://build/terminal_site.tres")

var _worlds: Array[PassengerTestWorld] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for world in _worlds:
		world.free_all()
	_worlds.clear()
	VisitForecast.end_boundary()
	CorridorLane.clear_cache()


func test_route_cache_bounded_eviction_keeps_half_on_overflow() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(100, 100))
	var cache := RouteCache.new()
	cache.bind(grid)
	for i in RouteCache.MAX_ENTRIES:
		cache.walk_mm(Vector2i(0, 0), Vector2i(i % 98 + 1, int(i / 98.0) + 1))
	assert_int(cache.size()).is_equal(RouteCache.MAX_ENTRIES)

	var newest := Vector2i(99, 99)
	var mm := cache.walk_mm(Vector2i(0, 0), newest)
	assert_int(mm).is_less(JourneyForecast.NEVER_MM)
	assert_int(cache.size()).is_equal(RouteCache.MAX_ENTRIES / 2 + 1)
	var searches_before := cache.searches
	assert_int(cache.walk_mm(Vector2i(0, 0), newest)).is_equal(mm)
	assert_int(cache.searches).is_equal(searches_before)


func test_visit_forecast_boundary_cache_matches_uncached_live_deadline() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(2, 23), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(2, 0), 0)
	grid.apply(BuildEdit.place_room(Rect2i(10, 8, 6, 6), &"cafe"))
	PassengerTestWorld.place(grid, &"cafe_counter", Vector2i(11, 8), 0)
	PassengerTestWorld.place(grid, &"cafe_table", Vector2i(12, 11), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 5000))
	_worlds.append(world)

	var p1 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var p2 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p1.id)
	world.sim.entrance.forget(p2.id)
	p1.cleared = true
	p2.cleared = true
	p1.carry_on = 0
	p2.carry_on = 0
	p1.at = Vector2i(12, 10)
	p2.at = Vector2i(12, 10)
	p1.stage = Passenger.Stage.CAFE_SEATED
	p2.stage = Passenger.Stage.CAFE_SEATED

	var cell := Vector2i(12, 10)
	var uncached_1 := VisitForecast.live_deadline(world.sim, p1, cell, 24, Passenger.Stage.TO_GATE)
	var uncached_2 := VisitForecast.live_deadline(world.sim, p2, cell, 24, Passenger.Stage.TO_GATE)

	VisitForecast.begin_boundary(world.sim)
	var cached_1 := VisitForecast.live_deadline(world.sim, p1, cell, 24, Passenger.Stage.TO_GATE)
	var cached_2 := VisitForecast.live_deadline(world.sim, p2, cell, 24, Passenger.Stage.TO_GATE)
	VisitForecast.end_boundary()

	assert_int(cached_1).is_equal(uncached_1)
	assert_int(cached_2).is_equal(uncached_2)


func test_airside_exits_excluded_from_outdoor_exposure_at_door_and_threshold() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(12, 23), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 23), 2)
	var air := Vector2i(12, 8)
	for edit: BuildEdit in DoorPlacement.edits_for(
		grid, BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, air, 0)
	):
		assert_bool(grid.apply(edit).ok).is_true()
	for y in 8:
		for x in range(8, 17):
			assert_bool(grid.apply(BuildEdit.remove_floor(Vector2i(x, y))).ok).is_true()
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)
	assert_int(world.sim.layout.airside_exits.size()).is_equal(1)
	var airside_door: int = world.sim.layout.airside_exits[0]
	var door_cell := world.sim.layout.door_cell(grid, airside_door)
	var out := world.sim.layout.door_outward(grid, airside_door)
	var out_cell := door_cell + out
	assert_bool(grid.is_indoor(door_cell)).is_true()
	assert_bool(grid.is_indoor(out_cell)).is_false()

	var p := PassengerArrivals.spawn(world.sim, PassengerTestWorld.FLIGHT, 0)
	assert_object(p).is_not_null()
	p.direction = Passenger.Direction.ARRIVING
	p.stage = Passenger.Stage.DEPLANING
	var edge := grid.cell_to_world(door_cell) + Vector3(out.x, 0.0, out.y) * 0.5
	p.apron = [edge + Vector3(out.x, 0.0, out.y) * 0.25, edge + Vector3(out.x, 0.0, out.y) * 5.0]

	# (a) Outdoors at out_cell within 0.55 m threshold of airside_door -> excluded.
	p.at = out_cell
	p.apron_mm = 0
	assert_bool(world.sim.is_exposed_outdoors(p)).is_false()
	# Past 0.55 m threshold at out_cell -> exposed outdoors.
	p.apron_mm = 600
	assert_bool(world.sim.is_exposed_outdoors(p)).is_true()

	# (b) Standing on airside_door cell > 0.55 m outdoors -> _at_any_door_cell allows exposure,
	# while stepping one cell further indoors excludes it.
	p.at = door_cell
	assert_bool(world.sim.is_exposed_outdoors(p)).is_true()
	p.at = door_cell - out
	assert_bool(grid.is_indoor(p.at)).is_true()
	assert_bool(world.sim.is_exposed_outdoors(p)).is_false()


func test_views_moving_seat_clip_rewinds_and_draw_fast_paths_preserve_state() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 16))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 15), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	grid.apply(BuildEdit.place_room(Rect2i(4, 5, 6, 6), &"cafe"))
	PassengerTestWorld.place(grid, &"cafe_counter", Vector2i(5, 5), 0)
	PassengerTestWorld.place(grid, &"cafe_table", Vector2i(6, 8), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 5000))
	_worlds.append(world)

	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = world.clock
	views.sim = world.sim
	add_child(views)

	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p.id)
	p.at = Vector2i(6, 7)
	p.stage = Passenger.Stage.TO_GATE
	p.set_path([Vector2i(6, 7), Vector2i(6, 6), Vector2i(6, 5)])
	views.sync(true)
	views.draw()

	var node := views.node_for(p.id)
	assert_object(node).is_not_null()
	assert_bool((node.get_meta(&"_bubble") as Label3D).visible).is_false()
	assert_bool(views._fidgets.has(p.id)).is_false()

	# Moving while STANDING_UP (stepping off) switches to "walk" and must rewind to 0.0.
	var player := node.get_meta(&"_anim_player") as AnimationPlayer
	player.play("sit_idle")
	player.seek(0.4, true)
	node.set_meta(&"clip", "sit_idle")
	p.stage = Passenger.Stage.STANDING_UP
	p.stage_tick = world.sim.tick
	p.set_path([Vector2i(6, 7), Vector2i(6, 6)])
	views.sync(true)
	assert_str(String(node.get_meta(&"clip", ""))).is_equal("walk")
	assert_float(player.current_animation_position).is_less(0.05)

	# Transition active bubbles -> idle clears bubble visibility once and skips cleanly.
	p.late = true
	views.all_bubbles = true
	views.sync(true)
	views.draw()
	assert_bool((node.get_meta(&"_bubble") as Label3D).visible).is_true()
	views.all_bubbles = false
	views.draw()
	assert_bool((node.get_meta(&"_bubble") as Label3D).visible).is_false()

	# CorridorLane does not invalidate on bare sim.revision without input changes.
	p.stage = Passenger.Stage.TO_GATE
	p.set_path([Vector2i(6, 7), Vector2i(6, 6), Vector2i(6, 5)])
	CorridorLane.clear_cache()
	CorridorLane.target_offset(world.sim, p)
	var rev_before := world.sim.revision
	world.sim.mark_changed()
	CorridorLane.target_offset(world.sim, p)
	assert_int(CorridorLane._pass_cache_rev).is_equal(world.sim.revision)
	assert_int(CorridorLane._pass_cache_rev).is_not_equal(rev_before)


func test_visit_forecast_boundary_cache_separates_sec_and_known_members_and_fields() -> void:
	var grid := SecurityTestWorld.build_grid(true)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 5000))
	_worlds.append(world)
	var arch_id: int = world.sim.layout.scanners[0]
	var cell: Vector2i = Vector2i(grid.get_object(arch_id)["anchor"])

	# p1 (not in known_ids or _boundary_sec_ids) vs p2 (in both, id > p1.id).
	var p1 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var p2 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p1.id)
	world.sim.entrance.forget(p2.id)
	p1.cleared = false
	p1.stage = Passenger.Stage.TO_SECURITY
	p1.at = cell
	p1.boarding_tick = 5000
	p2.cleared = false
	p2.stage = Passenger.Stage.TO_SECURITY
	p2.station = arch_id
	p2.at = cell
	p2.boarding_tick = 0
	world.run_to(5)
	p1.stage = Passenger.Stage.CAFE_SEATED

	var p3 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var p4 := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p3.id)
	world.sim.entrance.forget(p4.id)
	for px in [p3, p4]:
		px.cleared = false
		px.stage = Passenger.Stage.CAFE_SEATED
		px.at = cell
		px.boarding_tick = 5000
	p3.carry_on = 1
	p4.carry_on = 2
	p4.service_end = 123

	var uncached := [
		VisitForecast.live_deadline(world.sim, p1, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p2, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p3, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p4, cell, 12, Passenger.Stage.TO_SECURITY),
	]
	VisitForecast.begin_boundary(world.sim)
	var cached := [
		VisitForecast.live_deadline(world.sim, p1, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p2, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p3, cell, 12, Passenger.Stage.TO_SECURITY),
		VisitForecast.live_deadline(world.sim, p4, cell, 12, Passenger.Stage.TO_SECURITY),
	]
	VisitForecast.end_boundary()
	assert_array(cached).is_equal(uncached)


func test_boarding_files_known_invalidates_on_gate_desk_duty_flip() -> void:
	var starts := PassengerTestWorld.starts_with(20, 5000)
	var grid := SiteGrid.new(SITE)
	assert_bool(StarterShell.place(grid, SITE.starter_offset)).is_true()
	assert_bool(ReferenceTerminal.fill_interior(grid, SITE.starter_offset).ok).is_true()
	var world := PassengerTestWorld.make(grid, starts, 17)
	_worlds.append(world)
	world.sim.site = SITE
	world.auto_staff = false
	var gates := auto_free(GateDesks.new()) as GateDesks
	gates.bind(grid, world.flights)
	var placed := grid.apply(ReferenceTerminal.gate_desk_edit(SITE.starter_offset))
	assert_bool(placed.ok).is_true()
	var desk: int = placed.object_id
	var apron := auto_free(ApronStand.new()) as ApronStand
	apron.passengers = world.sim
	apron.bind(grid, SITE, world.flights, gates)
	assert_bool(world.flights.add_flight("G101", starts, "A")).is_true()
	assert_bool(world.sim.layout.by_gate).is_true()
	var gate_id := world.staff.hire(StaffMember.Role.GATE)
	var gm := world.staff.get_member(gate_id)
	gm.station = desk
	gm.state = StaffMember.State.TO_STATION
	world.staff._claims[desk] = gate_id

	var p := world.passenger(world.sim.spawn_now("G101"))
	world.sim.entrance.forget(p.id)
	p.cleared = true
	p.stage = Passenger.Stage.SEATED
	p.seat_object = desk
	p.seat_front = ReferenceTerminal.GATE_DESK_CELL + Vector2i(-1, 0) + SITE.starter_offset
	p.at = p.seat_front
	p.boarding_tick = 20

	# Desk unstaffed on duty -> no exit route, known() empty.
	assert_bool(world.staff.is_open(desk)).is_false()
	assert_array(world.sim.files.known(world.sim)).is_empty()

	# Flip gate agent to ON_DUTY WITHOUT bumping sim.env_revision / sim.mark_changed().
	var env_before := world.sim.env_revision
	var rev_before := world.sim.revision
	gm.state = StaffMember.State.ON_DUTY
	assert_bool(world.staff.is_open(desk)).is_true()
	assert_int(world.sim.env_revision).is_equal(env_before)
	assert_int(world.sim.revision).is_equal(rev_before)

	var known_warm := world.sim.files.known(world.sim).duplicate(true)
	assert_int(known_warm.size()).is_equal(1)
	world.sim.files.clear_derived()
	assert_array(known_warm).is_equal(world.sim.files.known(world.sim))

	# Flipping back to TO_BREAK immediately invalidates known() and _seated_own.
	gm.state = StaffMember.State.TO_BREAK
	assert_bool(world.staff.is_open(desk)).is_false()
	assert_array(world.sim.files.known(world.sim)).is_empty()


func test_passenger_views_multi_tick_coalescing_preserves_close_call_relief() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 10))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(2, 9), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(11, 4), 1)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(50, 90))
	_worlds.append(world)
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = world.clock
	views.sim = world.sim
	add_child(views)

	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p.id)
	p.stage = Passenger.Stage.TO_GATE
	p.cleared = true
	p.late = true
	p.at = Vector2i(3, 4)
	views.sync(true)
	views.draw()

	# 3-tick multi-step frame: tick 1 flips TO_GATE -> TO_EXIT, ticks 2-3 stay TO_EXIT.
	world.sim._set_stage(p, Passenger.Stage.TO_EXIT)
	p.at = Vector2i(3, 4)
	p.set_path([Vector2i(3, 4), Vector2i(4, 4), Vector2i(5, 4), Vector2i(11, 4)])
	p.late = true
	for _t in 2:
		world.sim.tick += 1
		world.clock.tick += 1
		views.sync(false)
	world.sim.tick += 1
	world.clock.tick += 1
	views.sync(true)
	views.draw()
	assert_bool(bool(views._fidgets.get(p.id, {}).get("close_call_done", false))).is_true()

	for _t in 4:
		world.step()
		views.draw()
	var node := views.node_for(p.id)
	assert_object(node).is_not_null()
	var mod := node.get_meta(&"fidget_pose") as PassengerFidgetPose
	assert_object(mod).is_not_null()
	assert_bool(mod.active).is_true()
	assert_int(mod.mode).is_equal(PassengerFidgetPose.Mode.CLOSE_CALL)


func test_corridor_lane_invalidates_when_path_sliced_at_same_index_and_seg_mm() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(18, 18))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 17), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(500, 5000))
	_worlds.append(world)

	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var q := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p.id)
	world.sim.entrance.forget(q.id)
	p.stage = Passenger.Stage.TO_GATE
	p.at = Vector2i(6, 6)
	(
		p
		. set_path(
			[
				Vector2i(6, 5),
				Vector2i(6, 6),
				Vector2i(6, 7),
				Vector2i(6, 8),
				Vector2i(6, 9),
				Vector2i(6, 10),
			]
		)
	)
	p.path_index = 1
	p.seg_mm = 200
	q.stage = Passenger.Stage.TO_GATE
	q.at = Vector2i(6, 8)
	q.set_path([Vector2i(6, 9), Vector2i(6, 8), Vector2i(6, 7), Vector2i(6, 6)])
	q.path_index = 1
	q.seg_mm = 200

	CorridorLane.clear_cache()
	var before := CorridorLane.target_offset(world.sim, p)
	assert_float(before.length()).is_greater(0.05)

	# Slice p.path while keeping path_index, seg_mm, and stage unchanged.
	p.path = p.path.slice(0, 3)
	var after := CorridorLane.target_offset(world.sim, p)
	CorridorLane.clear_cache()
	var uncached := CorridorLane.target_offset(world.sim, p)
	assert_vector(after).is_not_equal(before)
	assert_vector(after).is_equal(uncached)


func test_boarding_file_walker_coalesced_3x_keeps_single_tick_base_speed() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 16))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 15), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(10, 5000))
	_worlds.append(world)
	var views := auto_free(PassengerViews.new()) as PassengerViews
	views.clock = world.clock
	views.sim = world.sim
	add_child(views)

	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(p.id)
	p.cleared = true
	p.at = Vector2i(6, 12)
	p.stage = Passenger.Stage.TO_EXIT
	p.boarding_tick = 1
	world.step()
	world.step()
	views.draw()
	assert_bool(world.sim.files.holds(p.id)).is_true()
	var node := views.node_for(p.id)
	assert_object(node).is_not_null()
	var single_base := float(node.get_meta(&"base_speed", 0.0))
	assert_float(single_base).is_greater(0.5)

	# 3-tick coalesced advance at 3x must measure only the final tick's odometer delta.
	world.clock.set_speed(3)
	var start_tick := world.clock.tick
	world.clock.advance(SimClock.STEP * 3.0 / world.clock.speed_multiplier())
	assert_int(world.clock.tick).is_equal(start_tick + 3)
	views.draw()
	assert_bool(world.sim.files.holds(p.id)).is_true()
	var coalesced_base := float(node.get_meta(&"base_speed", 0.0))
	assert_float(coalesced_base).is_equal_approx(single_base, 0.01)
