class_name TestLocalAvoidance
extends GdUnitTestSuite
## Layer 3 local avoidance, queue-aware TO_ROAD_EXIT pathing, outdoor
## sidewalk/curb Z-band separation, exclusions, snap parity, and 120-walker
## performance budget.

const HALL_SIZE := Vector2i(16, 16)

var _world: PassengerTestWorld
var _views: PassengerViews
var _extra_worlds: Array = []
var _extra_views: Array = []


func before() -> void:
	PassengerTestWorld.tracker = self
	var grid := PassengerTestWorld.floored(HALL_SIZE)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 7), 3)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(15, 7), 1)
	_world = PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	_views = PassengerTestWorld.views()
	_views.clock = _world.clock
	_views.sim = _world.sim
	add_child(_views)
	RenderingServer.frame_pre_draw.disconnect(_views.carry_on_props()._unposed)


func after() -> void:
	_views.free()
	_world.free_all()
	PassengerTestWorld.tracker = null


func before_test() -> void:
	CorridorLane.clear_cache()
	for id in _world.sim.passenger_ids():
		var p := _world.passenger(id)
		p.stage = Passenger.Stage.MADE
		p.apron.clear()
		p.apron_mm = 0
	_world.sim.tick += 1
	_world.sim.mark_changed()


func after_test() -> void:
	for v: PassengerViews in _extra_views:
		v.free()
	_extra_views.clear()
	for w in _extra_worlds:
		w.free_all()
	_extra_worlds.clear()


func _make_walker(
	sim: PassengerSim, stage: Passenger.Stage, path: Array[Vector2i], index := 0
) -> Passenger:
	var p := sim.get_passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = stage
	p.stage_tick = sim.tick
	p.at = path[index]
	p.set_path(path)
	p.path_index = index
	sim.mark_changed()
	return p


func test_cluster1_road_exit_detours_around_active_queue_and_falls_back_in_choke() -> void:
	# Wide room: security scanner at (6, 4) with queue line along x = 6 (y = 5..8),
	# entrance door at (1, 6). TO_ROAD_EXIT starting east of the queue at (10, 6)
	# must route around active line[0..free-1] cells instead of walking through them.
	var grid := PassengerTestWorld.floored(Vector2i(13, 11))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 6), 3)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(6, 4), 2)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	_extra_worlds.append(w)
	var scanner := w.sim.layout.scanners[0]
	var line := w.sim.layout.line_of(scanner)
	assert_int(line.size()).is_greater_equal(3)

	var q_dict := w.sim._queue(scanner)
	for i in 3:
		var q_pax := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
		q_pax.stage = Passenger.Stage.SECURITY_QUEUE
		q_pax.station = scanner
		q_pax.at = line[i]
		q_pax.clear_path()
		(q_dict["lane"] as Array).append(q_pax.id)
	w.sim.mark_changed()

	var free := StationQueue.free_index(q_dict, line, w.sim._by_id)
	var blocked_set := {}
	for i in mini(free, line.size()):
		blocked_set[line[i]] = true
	var detour := PassengerArrivals._find_entrance_path(w.sim, Vector2i(10, line[1].y))
	assert_int(detour.size()).is_greater_equal(2)
	assert_that(detour[detour.size() - 1]).is_equal(Vector2i(0, 6))
	for cell in detour:
		assert_bool(blocked_set.has(cell)).is_false()

	# Choke fallback: 1-tile walled corridor where the queue occupies the only path to entrance.
	var choke := PassengerTestWorld.floored(Vector2i(3, 10))
	PassengerTestWorld.place(choke, &"entrance_door", Vector2i(1, 9), 2)
	PassengerTestWorld.place(choke, &"checkin_desk", Vector2i(1, 1), 0)
	for y in range(3, 10):
		choke.apply(BuildEdit.place_wall(Vector2i(1, y), BuildGrid.Side.WEST))
		choke.apply(BuildEdit.place_wall(Vector2i(1, y), BuildGrid.Side.EAST))
	var cw := PassengerTestWorld.make(choke, PassengerTestWorld.starts_with(60000, 80000))
	_extra_worlds.append(cw)
	var c_desk := cw.sim.layout.desks[0]
	var c_line := cw.sim.layout.line_of(c_desk)
	var c_pax := cw.passenger(cw.sim.spawn_now(PassengerTestWorld.FLIGHT))
	c_pax.stage = Passenger.Stage.CHECKIN_QUEUE
	c_pax.station = c_desk
	c_pax.at = c_line[1]
	c_pax.clear_path()
	(cw.sim._queue(c_desk)["lane"] as Array).append(c_pax.id)
	var fallback := PassengerArrivals._find_entrance_path(cw.sim, Vector2i(1, 2))
	assert_int(fallback.size()).is_greater_equal(2)
	assert_that(fallback[fallback.size() - 1]).is_equal(Vector2i(1, 9))


func test_chiral_crossing_yields_clear_separation_and_safe_step_bound() -> void:
	var east_path: Array[Vector2i] = []
	var south_path: Array[Vector2i] = []
	for i in range(2, 14):
		east_path.append(Vector2i(i, 7))
		south_path.append(Vector2i(7, i))
	var east := _make_walker(_world.sim, Passenger.Stage.TO_GATE, east_path, 0)
	var south := _make_walker(_world.sim, Passenger.Stage.TO_AIRSIDE_EXIT, south_path, 0)
	south.direction = Passenger.Direction.ARRIVING
	_views.snap()

	var prev_e := _views.tick_position(east.id, true)
	var prev_s := _views.tick_position(south.id, true)
	var min_sep := INF
	var max_step := 0.0
	while east.is_moving() and south.is_moving():
		east.walk(PassengerSim.WALK_MM)
		south.walk(PassengerSim.WALK_MM)
		_world.sim.tick += 1
		_world.sim.mark_changed()
		_views.sync()
		var pe := _views.tick_position(east.id, true)
		var ps := _views.tick_position(south.id, true)
		max_step = maxf(max_step, maxf(pe.distance_to(prev_e), ps.distance_to(prev_s)))
		prev_e = pe
		prev_s = ps
		min_sep = minf(min_sep, Vector2(pe.x - ps.x, pe.z - ps.z).length())
	print("chiral 90-deg crossing: min_sep=%.3f m, max_step=%.4f m" % [min_sep, max_step])
	assert_float(min_sep).is_greater_equal(0.50)
	assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)


func test_unilateral_wall_clamped_headon_expands_open_side_and_keeps_wall_clearance() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	for x in range(1, 13):
		grid.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.SOUTH))
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	_extra_worlds.append(w)
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	_extra_views.append(views)

	var east_path: Array[Vector2i] = []
	var west_path: Array[Vector2i] = []
	for x in range(1, 13):
		east_path.append(Vector2i(x, 3))
		west_path.append(Vector2i(13 - x, 3))
	var east := _make_walker(w.sim, Passenger.Stage.TO_GATE, east_path, 2)
	var west := _make_walker(w.sim, Passenger.Stage.TO_ROAD_EXIT, west_path, 2)
	west.direction = Passenger.Direction.ARRIVING
	views.snap()

	var prev_e := views.tick_position(east.id, true)
	var prev_w := views.tick_position(west.id, true)
	var min_gap := INF
	var peak_open_offset := 0.0
	var max_step := 0.0
	while east.is_moving() and west.is_moving():
		east.walk(PassengerSim.WALK_MM)
		west.walk(PassengerSim.WALK_MM)
		w.sim.tick += 1
		w.sim.mark_changed()
		views.sync()
		var pe := views.tick_position(east.id, true)
		var pw := views.tick_position(west.id, true)
		max_step = maxf(max_step, maxf(pe.distance_to(prev_e), pw.distance_to(prev_w)))
		prev_e = pe
		prev_w = pw
		# Wall-side walker stays <= 0.0 on south side (preserving 0.50 m wall clearance).
		assert_float(views.corridor_offset(east.id).z).is_less_equal(1e-4)
		peak_open_offset = maxf(peak_open_offset, -views.corridor_offset(west.id).z)
		if absf(pe.x - pw.x) < 0.8:
			min_gap = minf(min_gap, Vector2(pe.x - pw.x, pe.z - pw.z).length())
	print(
		(
			"unilateral wall head-on: peak_open=%.3f m, min_gap=%.3f m, max_step=%.4f m"
			% [peak_open_offset, min_gap, max_step]
		)
	)
	assert_float(peak_open_offset).is_greater(CorridorLane.LANE_OFFSET_M + 0.12)
	assert_float(min_gap).is_greater(0.35)
	assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)


func test_stationary_obstacle_sidestep_is_sign_consistent_and_fades_over_5_ticks() -> void:
	var east_path: Array[Vector2i] = []
	for x in range(2, 14):
		east_path.append(Vector2i(x, 7))
	var walker := _make_walker(_world.sim, Passenger.Stage.TO_GATE, east_path, 4)
	var stationary := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	stationary.stage = Passenger.Stage.SECURITY_QUEUE
	stationary.at = Vector2i(7, 7)
	stationary.clear_path()
	stationary.stage_tick = _world.sim.tick
	stationary.halt_tick = _world.sim.tick
	_world.sim.mark_changed()

	# Tick 0 of stopping: 5-tick fade-in starts at 0.0, so no 1-tick pop.
	var base_only := CorridorLane.LANE_OFFSET_M
	var off0 := CorridorLane.target_offset(_world.sim, walker)
	assert_float(off0.z).is_equal_approx(base_only, 0.005)
	var prev_dodge := 0.0
	for _age in range(1, 6):
		_world.sim.tick += 1
		_world.sim.mark_changed()
		var off := CorridorLane.target_offset(_world.sim, walker)
		var dodge := absf(off.z - base_only)
		assert_float(dodge).is_greater_equal(prev_dodge - 1e-4)
		prev_dodge = dodge
	assert_float(prev_dodge).is_greater(0.10)

	# Doorway ease-zone sweep (p_base varying 0.0..0.24) + open-hall pass for BOTH ID parities.
	var west_door_path: Array[Vector2i] = []
	for x in range(6, -1, -1):
		west_door_path.append(Vector2i(x, 7))
	var door_stat_a := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var door_stat_b := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var stat_odd := door_stat_a if ((walker.id ^ door_stat_a.id) & 1) == 1 else door_stat_b
	var stat_even := door_stat_a if stat_odd != door_stat_a else door_stat_b
	assert_int((walker.id ^ stat_even.id) & 1).is_equal(0)
	assert_int((walker.id ^ stat_odd.id) & 1).is_equal(1)

	stationary.stage = Passenger.Stage.MADE
	for pair_idx in 2:
		var obs: Passenger = stat_even if pair_idx == 0 else stat_odd
		var expected_sign := 1.0 if pair_idx == 0 else -1.0
		var saw_nonzero := false
		walker.at = west_door_path[0]
		walker.set_path(west_door_path)
		obs.at = Vector2i(2, 7)
		obs.clear_path()
		obs.halt_tick = _world.sim.tick - 10
		obs.stage_tick = obs.halt_tick
		while walker.is_moving():
			obs.stage = Passenger.Stage.MADE
			_world.sim.mark_changed()
			var solo_off := CorridorLane.target_offset(_world.sim, walker)
			obs.stage = Passenger.Stage.CHECKIN
			_world.sim.mark_changed()
			var avoid_off := CorridorLane.target_offset(_world.sim, walker)
			# Walking west: right = (0, -1), so lateral delta along right = -(avoid_off.z - solo_off.z).
			var dodge_lat := -(avoid_off.z - solo_off.z)
			if absf(dodge_lat) > 0.02:
				saw_nonzero = true
				assert_float(dodge_lat * expected_sign).is_greater(0.0)
			walker.walk(PassengerSim.WALK_MM)
			_world.sim.tick += 1
		assert_bool(saw_nonzero).is_true()
		obs.stage = Passenger.Stage.MADE

		# Open-hall pass past stationary at (7, 7) stays clear (> 0.35 m) and <= WALK_MM step.
		obs.at = Vector2i(7, 7)
		obs.stage = Passenger.Stage.SECURITY_QUEUE
		obs.halt_tick = _world.sim.tick - 10
		obs.stage_tick = obs.halt_tick
		walker.at = east_path[0]
		walker.set_path(east_path)
		_world.sim.mark_changed()
		_views.snap()
		var prev := _views.tick_position(walker.id, true)
		var max_step := 0.0
		var min_sep := INF
		var s_pos := Vector2(
			obs.grid_position() + Vector2(_world.sim.grid.origin.x, _world.sim.grid.origin.z)
		)
		while walker.is_moving():
			walker.walk(PassengerSim.WALK_MM)
			_world.sim.tick += 1
			_world.sim.mark_changed()
			_views.sync()
			var now := _views.tick_position(walker.id, true)
			max_step = maxf(max_step, now.distance_to(prev))
			prev = now
			min_sep = minf(min_sep, Vector2(now.x - s_pos.x, now.z - s_pos.y).length())
		obs.stage = Passenger.Stage.MADE
		print(
			(
				"stationary sidestep parity=%d: min_sep=%.3f m, max_step=%.4f m"
				% [pair_idx, min_sep, max_step]
			)
		)
		assert_float(min_sep).is_greater(0.35)
		assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)

	# Drive CorridorLane.target_offset() across lat_rel crossing [-0.25..+0.25] for BOTH parities.
	var land := LandsideTestWorld.make(null, [], 111)
	_extra_worlds.append(land)
	var sw_y := land.sim.site.ground_height
	var lviews := PassengerTestWorld.views()
	lviews.clock = land.sim.clock
	lviews.sim = land.sim
	add_child(lviews)
	_extra_views.append(lviews)
	var swalk := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	swalk.cleared = false
	land.sim._set_stage(swalk, Passenger.Stage.TO_ROAD_EXIT)
	var lstat_a := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	var lstat_b := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	var lstat_odd := lstat_a if ((swalk.id ^ lstat_a.id) & 1) == 1 else lstat_b
	var lstat_even := lstat_a if lstat_odd != lstat_a else lstat_b
	for pair_idx in 2:
		var lobs: Passenger = lstat_even if pair_idx == 0 else lstat_odd
		var expected_sign := 1.0 if pair_idx == 0 else -1.0
		var saw_nonzero := false
		lobs.apron = [Vector3(-25.0, sw_y, -60.25)] as Array[Vector3]
		lobs.apron_mm = 0
		lobs.stage_tick = land.sim.tick - 10
		# p_base = 0.21; z_w in [-60.70 .. -60.22] sweeps lat_rel across [+0.24 .. -0.24].
		for z_w in [-60.70, -60.60, -60.50, -60.46, -60.40, -60.30, -60.22]:
			swalk.apron = [Vector3(-30.0, sw_y, z_w), Vector3(-20.0, sw_y, z_w)] as Array[Vector3]
			swalk.apron_mm = 4200
			lobs.stage = Passenger.Stage.MADE
			land.sim.mark_changed()
			var solo := CorridorLane.target_offset(land.sim, swalk)
			lobs.stage = Passenger.Stage.TO_CURB_PICKUP
			land.sim.mark_changed()
			var avoid := CorridorLane.target_offset(land.sim, swalk)
			var delta_lat := avoid.z - solo.z
			if absf(delta_lat) > 0.01:
				saw_nonzero = true
				assert_float(delta_lat * expected_sign).is_greater(0.0)
		assert_bool(saw_nonzero).is_true()

		# Full walk pass at lat_rel = 0.0 verifies <= WALK_MM step bound.
		swalk.apron = [Vector3(-30.0, sw_y, -60.46), Vector3(-20.0, sw_y, -60.46)] as Array[Vector3]
		swalk.apron_mm = 0
		land.sim.mark_changed()
		lviews.snap()
		var prev_out := lviews.tick_position(swalk.id, true)
		var out_max_step := 0.0
		while swalk.apron_mm < swalk.apron_total_mm():
			swalk.apron_mm += PassengerSim.WALK_MM
			land.sim.tick += 1
			land.sim.mark_changed()
			lviews.sync()
			var cur_out := lviews.tick_position(swalk.id, true)
			out_max_step = maxf(out_max_step, cur_out.distance_to(prev_out))
			prev_out = cur_out
		lobs.stage = Passenger.Stage.MADE
		assert_float(out_max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)


func test_stationary_fade_uses_halt_tick_and_preserves_queue_to_service_fade() -> void:
	var east_path: Array[Vector2i] = []
	for x in range(2, 14):
		east_path.append(Vector2i(x, 7))
	var walker := _make_walker(_world.sim, Passenger.Stage.TO_GATE, east_path, 4)
	var q_stat := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	q_stat.stage = Passenger.Stage.CHECKIN_QUEUE
	q_stat.at = Vector2i(7, 7)
	q_stat.clear_path()
	# Joined queue stage 15 ticks ago while walking, but halted on this tick.
	q_stat.stage_tick = _world.sim.tick - 15
	q_stat.halt_tick = _world.sim.tick
	_world.sim.mark_changed()

	var base_only := CorridorLane.LANE_OFFSET_M
	var off0 := CorridorLane.target_offset(_world.sim, walker)
	assert_float(off0.z).is_equal_approx(base_only, 0.005)
	var prev_dodge := 0.0
	for _age in range(1, 6):
		_world.sim.tick += 1
		_world.sim.mark_changed()
		var dodge := absf(CorridorLane.target_offset(_world.sim, walker).z - base_only)
		assert_float(dodge).is_greater_equal(prev_dodge - 1e-4)
		prev_dodge = dodge
	assert_float(prev_dodge).is_greater(0.10)

	# Advancing CHECKIN_QUEUE -> CHECKIN while remaining halted preserves fade == 1.0.
	_world.sim.tick += 5
	_world.sim.mark_changed()
	var dodge_before := absf(CorridorLane.target_offset(_world.sim, walker).z - base_only)
	assert_float(dodge_before).is_greater(0.10)
	q_stat.stage = Passenger.Stage.CHECKIN
	q_stat.stage_tick = _world.sim.tick
	_world.sim.mark_changed()
	var dodge_after := absf(CorridorLane.target_offset(_world.sim, walker).z - base_only)
	assert_float(dodge_after).is_equal_approx(dodge_before, 1e-4)


func test_outdoor_sidewalk_curb_wait_row1_z_separation_and_obstacle_clamps() -> void:
	var land := LandsideTestWorld.make(null, [], 109)
	_extra_worlds.append(land)
	var views := PassengerTestWorld.views()
	views.clock = land.sim.clock
	views.sim = land.sim
	add_child(views)
	_extra_views.append(views)

	# 1. Row 0 fills 5 X slots at z = -59.4; row 1 pushes north to z <= -60.55.
	var curb_spots: Array[Vector3] = []
	for i in 6:
		var w_pax := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
		w_pax.cleared = false
		w_pax.pickup_berth = 0
		var spot := PassengerArrivals._curb_wait_spot(land.sim, 0, w_pax.id)
		w_pax.apron = [spot] as Array[Vector3]
		w_pax.apron_mm = 0
		land.sim._set_stage(w_pax, Passenger.Stage.WAIT_CURB_PICKUP)
		curb_spots.append(spot)
	for i in 5:
		assert_float(curb_spots[i].z).is_equal_approx(-59.4, 0.01)
	assert_float(curb_spots[5].z).is_less_equal(-60.55)
	# Curb waiter itself receives Vector3.ZERO.
	for id in land.sim.passenger_ids():
		var cp := land.sim.get_passenger(id)
		if cp.stage == Passenger.Stage.WAIT_CURB_PICKUP:
			assert_vector(CorridorLane.target_offset(land.sim, cp)).is_equal(Vector3.ZERO)

	# 2. Opposing sidewalk walkers along SIDEWALK_Z = -59.95 separate cleanly
	#    without crossing z > -59.65 into traffic or clipping forecourt props/signpost.
	var sw_y := land.sim.site.ground_height
	var sw_z := PassengerArrivals.SIDEWALK_Z
	var east_out := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	east_out.cleared = false
	east_out.apron = [Vector3(-18.0, sw_y, sw_z), Vector3(12.0, sw_y, sw_z)] as Array[Vector3]
	east_out.apron_mm = 5000
	land.sim._set_stage(east_out, Passenger.Stage.TO_ROAD_EXIT)

	var west_in := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	land.sim.entrance.order.erase(west_in.id)
	west_in.apron = [Vector3(12.0, sw_y, sw_z), Vector3(-18.0, sw_y, sw_z)] as Array[Vector3]
	west_in.apron_mm = 5000
	land.sim._set_stage(west_in, Passenger.Stage.SPAWNED)
	land.sim.mark_changed()
	views.snap()

	var min_sw_gap := INF
	var max_east_z := -INF
	while (
		east_out.apron_mm < east_out.apron_total_mm()
		and west_in.apron_mm < west_in.apron_total_mm()
	):
		east_out.apron_mm += PassengerSim.WALK_MM
		west_in.apron_mm += PassengerSim.WALK_MM
		land.sim.tick += 1
		land.sim.mark_changed()
		views.sync()
		var pe := views.tick_position(east_out.id, true)
		var pw := views.tick_position(west_in.id, true)
		max_east_z = maxf(max_east_z, pe.z)
		assert_float(pe.z).is_less_equal(LocalAvoidance.OUTDOOR_CURB_CEILING_Z + 1e-4)
		assert_float(pw.z).is_less_equal(LocalAvoidance.OUTDOOR_CURB_CEILING_Z + 1e-4)
		if absf(pe.x - pw.x) < 1.0:
			min_sw_gap = minf(min_sw_gap, Vector2(pe.x - pw.x, pe.z - pw.z).length())
	print("outdoor sidewalk head-on: min_gap=%.3f m, max_east_z=%.3f" % [min_sw_gap, max_east_z])
	assert_float(min_sw_gap).is_greater(0.35)

	# 3. Signpost clamp: walking west near signpost (13.3..14.8, z = -60.33..-59.8) never clips it.
	var by_sign := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	land.sim.entrance.order.erase(by_sign.id)
	by_sign.apron = [Vector3(18.0, sw_y, sw_z), Vector3(10.0, sw_y, sw_z)] as Array[Vector3]
	by_sign.apron_mm = 3900
	land.sim._set_stage(by_sign, Passenger.Stage.SPAWNED)
	land.sim.mark_changed()
	var sign_off := CorridorLane.target_offset(land.sim, by_sign)
	var sign_pt := Vector2(
		by_sign.apron_position().x + sign_off.x, by_sign.apron_position().z + sign_off.z
	)
	(
		assert_float(LocalAvoidance._dist_to_rect(sign_pt, LocalAvoidance.SIGNPOST_RECT))
		. is_greater_equal(
			(
				LocalAvoidance._dist_to_rect(
					Vector2(by_sign.apron_position().x, by_sign.apron_position().z),
					LocalAvoidance.SIGNPOST_RECT
				)
				- 1e-4
			)
		)
	)

	# 4. BuildGrid row y = 149 wall clamp: walking west at z = -60.02 beside wall at z = -60.0
	#    never shifts north across the exterior wall.
	var wall_cell := land.sim.grid.world_to_cell(Vector3(-25.0, sw_y, -60.5))
	land.sim.grid.apply(BuildEdit.paint_floor(wall_cell, BuildGrid.FLOOR_TILE, 1))
	land.sim.grid.apply(BuildEdit.place_wall(wall_cell, BuildGrid.Side.SOUTH))
	var by_wall := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	land.sim.entrance.order.erase(by_wall.id)
	by_wall.apron = [Vector3(-20.0, sw_y, sw_z), Vector3(-30.0, sw_y, sw_z)] as Array[Vector3]
	by_wall.apron_mm = 4500
	land.sim._set_stage(by_wall, Passenger.Stage.SPAWNED)
	land.sim.mark_changed()
	var wall_off := CorridorLane.target_offset(land.sim, by_wall)
	assert_float(wall_off.z).is_greater_equal(-0.001)


func test_exclusions_return_zero() -> void:
	var land := LandsideTestWorld.make(null, [], 113)
	_extra_worlds.append(land)
	var path: Array[Vector2i] = []
	for x in range(2, 12):
		path.append(Vector2i(x, 7))
	var sw_z := PassengerArrivals.SIDEWALK_Z
	var sw_y := land.sim.site.ground_height

	# Indoor exclusions: queues, seated, toilet stall, FileWaiters.
	for stage in [
		Passenger.Stage.CHECKIN_QUEUE,
		Passenger.Stage.SECURITY_QUEUE,
		Passenger.Stage.SEATED,
		Passenger.Stage.TOILET_USE,
		Passenger.Stage.TOILET_ENTER,
	]:
		var p := _make_walker(land.sim, stage, path, 4)
		assert_vector(CorridorLane.target_offset(land.sim, p)).is_equal(Vector3.ZERO)

	var fw := _make_walker(land.sim, Passenger.Stage.TO_EXIT, path, 4)
	land.sim.files.waiters._spots[fw.id] = {"off": Vector2i(0, 700), "at": 700, "out": true}
	land.sim.mark_changed()
	assert_vector(CorridorLane.target_offset(land.sim, fw)).is_equal(Vector3.ZERO)
	land.sim.files.waiters._spots.erase(fw.id)

	# Outdoor exclusions: DEPLANING, APRON, WAIT_CURB_PICKUP, EntranceLine.waiting().
	var dep := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	dep.direction = Passenger.Direction.ARRIVING
	dep.stage = Passenger.Stage.DEPLANING
	dep.apron = [Vector3(-10.0, sw_y, -100.0), Vector3(-10.0, sw_y, -85.0)] as Array[Vector3]
	dep.apron_mm = 4000
	assert_vector(CorridorLane.target_offset(land.sim, dep)).is_equal(Vector3.ZERO)

	var apr := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	apr.stage = Passenger.Stage.APRON
	apr.apron = [Vector3(-10.0, sw_y, -85.0), Vector3(-10.0, sw_y, -100.0)] as Array[Vector3]
	apr.apron_mm = 4000
	assert_vector(CorridorLane.target_offset(land.sim, apr)).is_equal(Vector3.ZERO)

	var curb_w := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
	curb_w.cleared = false
	curb_w.apron = [Vector3(-8.75, sw_y, -59.4)] as Array[Vector3]
	curb_w.apron_mm = 0
	land.sim._set_stage(curb_w, Passenger.Stage.WAIT_CURB_PICKUP)
	assert_vector(CorridorLane.target_offset(land.sim, curb_w)).is_equal(Vector3.ZERO)

	var ent_w := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	ent_w.stage = Passenger.Stage.SPAWNED
	ent_w.apron = [Vector3(-15.0, sw_y, sw_z), Vector3(-5.0, sw_y, sw_z)] as Array[Vector3]
	ent_w.apron_mm = 4000
	land.sim.entrance.order.append(ent_w.id)
	assert_vector(CorridorLane.target_offset(land.sim, ent_w)).is_equal(Vector3.ZERO)


func test_snap_parity_and_save_version_45() -> void:
	assert_int(PassengerSim.SAVE_VERSION).is_equal(46)
	var land := LandsideTestWorld.make(null, [], 127)
	_extra_worlds.append(land)
	var views := PassengerTestWorld.views()
	views.clock = land.sim.clock
	views.sim = land.sim
	add_child(views)
	_extra_views.append(views)

	var east_path: Array[Vector2i] = []
	var south_path: Array[Vector2i] = []
	var off := land.sim.site.starter_offset
	for i in range(4, 14):
		east_path.append(off + Vector2i(i, 6))
		south_path.append(off + Vector2i(9, i))
	var east := _make_walker(land.sim, Passenger.Stage.TO_GATE, east_path, 3)
	var south := _make_walker(land.sim, Passenger.Stage.TO_AIRSIDE_EXIT, south_path, 3)
	south.direction = Passenger.Direction.ARRIVING
	var sw_y := land.sim.site.ground_height
	var sw_z := PassengerArrivals.SIDEWALK_Z
	var out_w := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
	out_w.stage = Passenger.Stage.SPAWNED
	out_w.apron = [Vector3(-18.0, sw_y, sw_z), Vector3(8.0, sw_y, sw_z)] as Array[Vector3]
	out_w.apron_mm = 6000
	land.sim.mark_changed()

	views.snap()
	var late := PassengerViews.new()
	late.clock = land.sim.clock
	late.sim = land.sim
	add_child(late)
	_extra_views.append(late)
	late.sync()

	for p in [east, south, out_w]:
		var target := CorridorLane.target_offset(land.sim, p)
		assert_vector(views.corridor_offset(p.id)).is_equal_approx(target, Vector3.ONE * 1e-5)
		assert_vector(late.corridor_offset(p.id)).is_equal_approx(target, Vector3.ONE * 1e-5)


func test_120_mixed_walkers_performance_under_5ms_per_tick() -> void:
	var land := LandsideTestWorld.make(null, [], 131)
	_extra_worlds.append(land)
	var off := land.sim.site.starter_offset
	var sw_y := land.sim.site.ground_height
	var sw_z := PassengerArrivals.SIDEWALK_Z
	var active: Array[Passenger] = []
	for i in 120:
		if i < 60:
			var p := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
			@warning_ignore("integer_division")
			var row := 3 + (i % 8)
			var rpath: Array[Vector2i] = []
			for x in range(2, 14):
				rpath.append(off + Vector2i(x, row))
			if i % 2 == 1:
				rpath.reverse()
			var idx := 2 + (i % 7)
			p.stage = Passenger.Stage.TO_GATE if i % 2 == 0 else Passenger.Stage.TO_ROAD_EXIT
			p.at = rpath[idx]
			p.set_path(rpath)
			p.path_index = idx
			active.append(p)
		elif i < 90:
			var q := land.sim.get_passenger(land.sim.spawn_now(PassengerTestWorld.FLIGHT))
			q.stage = (Passenger.Stage.CHECKIN if i % 2 == 0 else Passenger.Stage.SECURITY_QUEUE)
			q.stage_tick = land.sim.tick - 10
			q.at = off + Vector2i(3 + (i % 10), 4 + (i % 6))
			q.clear_path()
			active.append(q)
		else:
			var o := PassengerArrivals.spawn(land.sim, PassengerTestWorld.FLIGHT, 0)
			o.cleared = false
			if i % 5 == 0:
				o.apron = [Vector3(-8.75 + (i % 4) * 0.75, sw_y, -59.4)] as Array[Vector3]
				o.apron_mm = 0
				land.sim._set_stage(o, Passenger.Stage.WAIT_CURB_PICKUP)
			else:
				var x0 := -25.0 + float((i % 10) * 2)
				var x1 := 20.0
				if i % 2 == 1:
					var tmp := x0
					x0 = x1
					x1 = tmp
				o.apron = [Vector3(x0, sw_y, sw_z), Vector3(x1, sw_y, sw_z)] as Array[Vector3]
				o.apron_mm = 4000 + (i % 6) * 500
				land.sim._set_stage(
					o,
					Passenger.Stage.TO_ROAD_EXIT if i % 3 != 0 else Passenger.Stage.TO_CURB_PICKUP
				)
			active.append(o)

	land.sim.mark_changed()
	# Warm grid caches once, then benchmark a fresh tick across all 120 passengers.
	for p in active:
		CorridorLane.target_offset(land.sim, p)
	land.sim.tick += 1
	var t0 := Time.get_ticks_usec()
	for p in active:
		CorridorLane.target_offset(land.sim, p)
	var elapsed_ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("120 mixed walkers LocalAvoidance tick: %.2f ms" % [elapsed_ms])
	assert_float(elapsed_ms).is_less(5.0)


func test_post_queue_stationary_stages_ignore_stale_halt_tick_and_fade_from_stage_tick() -> void:
	var east_path: Array[Vector2i] = []
	for x in range(2, 14):
		east_path.append(Vector2i(x, 7))
	var walker := _make_walker(_world.sim, Passenger.Stage.TO_GATE, east_path, 4)
	var base_only := CorridorLane.LANE_OFFSET_M

	for stage in [
		Passenger.Stage.STANDING,
		Passenger.Stage.CAFE_QUEUE,
		Passenger.Stage.SHOP_BROWSE,
	]:
		var obs := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		obs.stage = stage
		obs.at = Vector2i(7, 7)
		obs.clear_path()
		# Stale halt_tick from an earlier queue before transitioning into this stage.
		obs.halt_tick = _world.sim.tick - 20
		obs.stage_tick = _world.sim.tick
		_world.sim.mark_changed()

		# Tick 0 of the new stage must start at fade 0.0 (no 1-tick snap from stale halt_tick).
		var off0 := CorridorLane.target_offset(_world.sim, walker)
		assert_float(off0.z).is_equal_approx(base_only, 0.005)

		var prev_dodge := 0.0
		for _age in range(1, 6):
			_world.sim.tick += 1
			_world.sim.mark_changed()
			var dodge := absf(CorridorLane.target_offset(_world.sim, walker).z - base_only)
			assert_float(dodge).is_greater_equal(prev_dodge - 1e-4)
			prev_dodge = dodge
		assert_float(prev_dodge).is_greater(0.10)
		obs.stage = Passenger.Stage.MADE
		_world.sim.mark_changed()
