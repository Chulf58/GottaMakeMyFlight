class_name TestPassengerWalkingSeparation
extends GdUnitTestSuite
## Wall-clamped right-hand corridor lane bias in PassengerViews / CorridorLane
## and occupied-queue avoidance with clean fallback in StationQueue.path_to().

const WIDE_SIZE := Vector2i(14, 7)

var _world: PassengerTestWorld
var _views: PassengerViews


func before() -> void:
	PassengerTestWorld.tracker = self
	var grid := PassengerTestWorld.floored(WIDE_SIZE)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(13, 3), 1)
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
	for id in _world.sim.passenger_ids():
		_world.passenger(id).stage = Passenger.Stage.MADE
	_world.step()


func _walker(stage: Passenger.Stage, path: Array[Vector2i], index: int, seg_mm := 0) -> Passenger:
	var p := _world.passenger(_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = stage
	p.at = path[index]
	p.set_path(path)
	p.path_index = index
	p.seg_mm = seg_mm
	return p


func test_opposite_walkers_in_wide_corridor_separate_onto_right_hand_lanes() -> void:
	var east_path: Array[Vector2i] = []
	var west_path: Array[Vector2i] = []
	for x in range(2, 12):
		east_path.append(Vector2i(x, 3))
		west_path.append(Vector2i(13 - x, 3))
	# Both are mid-corridor at x = 6 (far from endpoints and doors).
	var east := _walker(Passenger.Stage.TO_GATE, east_path, 4)
	var west := _walker(Passenger.Stage.TO_CHECKIN, west_path, 5)
	_views.snap()
	var off_e := _views.corridor_offset(east.id)
	var off_w := _views.corridor_offset(west.id)
	print("east offset %s, west offset %s" % [off_e, off_w])
	# Walking east (+x) shifts right (+z, south); walking west (-x) shifts right (-z, north).
	assert_float(off_e.z).is_equal_approx(CorridorLane.LANE_OFFSET_M, 0.005)
	assert_float(off_w.z).is_equal_approx(-CorridorLane.LANE_OFFSET_M, 0.005)
	var drawn_e := _views.tick_position(east.id, true)
	var drawn_w := _views.tick_position(west.id, true)
	var lateral_gap := absf(drawn_e.z - drawn_w.z)
	assert_float(lateral_gap).is_greater_equal(CorridorLane.LANE_OFFSET_M * 1.9)


func test_right_hand_wall_and_obstacle_clamp_offset_to_walkable_clearance() -> void:
	# South wall along y = 4 (right side for eastbound along y = 3) clamps offset to 0.
	var walled := PassengerTestWorld.floored(Vector2i(12, 7))
	PassengerTestWorld.place(walled, &"entrance_door", Vector2i(0, 3), 3)
	for x in range(1, 11):
		walled.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.SOUTH))
	# Also place a solid desk beside y = 2 at (8, 1) (interaction cell (8, 2)) to check obstacles.
	PassengerTestWorld.place(walled, &"checkin_desk", Vector2i(8, 1), 0)
	var w_world := PassengerTestWorld.make(walled, PassengerTestWorld.starts_with(60000, 80000))
	var east_path: Array[Vector2i] = []
	var west_path: Array[Vector2i] = []
	for x in range(1, 11):
		east_path.append(Vector2i(x, 3))
		west_path.append(Vector2i(11 - x, 3))
	var east := w_world.passenger(w_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	east.stage = Passenger.Stage.TO_GATE
	east.at = east_path[4]
	east.set_path(east_path)
	east.path_index = 4
	# Opposite walker has open floor on its right (north, y = 2): solo takes -0.24, and
	# when opposite a wall-clamped walker beside it expands further north past -0.24.
	var west := w_world.passenger(w_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	west.stage = Passenger.Stage.TO_CHECKIN
	west.at = west_path[5]
	west.set_path(west_path)
	west.path_index = 5
	east.stage = Passenger.Stage.MADE
	w_world.sim.mark_changed()
	var solo_open := CorridorLane.target_offset(w_world.sim, west)
	assert_float(solo_open.z).is_equal_approx(-CorridorLane.LANE_OFFSET_M, 0.005)
	east.stage = Passenger.Stage.TO_GATE
	w_world.sim.mark_changed()
	var clamped := CorridorLane.target_offset(w_world.sim, east)
	var open_side := CorridorLane.target_offset(w_world.sim, west)
	print("beside south wall: east=%s, west=%s (solo=%s)" % [clamped, open_side, solo_open])
	assert_vector(clamped).is_equal(Vector3.ZERO)
	assert_float(open_side.z).is_less_equal(-0.40)
	# Passing directly beside the solid desk footprint at (8, 1) heading west along y = 2 clamps to 0.
	var by_desk_path: Array[Vector2i] = []
	for x in range(11, 1, -1):
		by_desk_path.append(Vector2i(x, 2))
	var by_desk := w_world.passenger(w_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	by_desk.stage = Passenger.Stage.TO_GATE
	by_desk.at = Vector2i(8, 2)
	by_desk.set_path(by_desk_path)
	by_desk.path_index = 3
	assert_vector(CorridorLane.target_offset(w_world.sim, by_desk)).is_equal(Vector3.ZERO)
	# A 1-tile corridor (walled on both north and south) clamps both directions to 0.
	for x in range(1, 11):
		walled.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.NORTH))
	assert_vector(CorridorLane.target_offset(w_world.sim, east)).is_equal(Vector3.ZERO)
	assert_vector(CorridorLane.target_offset(w_world.sim, west)).is_equal(Vector3.ZERO)
	w_world.free_all()


func test_offset_fades_to_zero_while_moving_to_endpoint_and_in_excluded_states() -> void:
	var path: Array[Vector2i] = []
	for x in range(1, 13):
		path.append(Vector2i(x, 3))
	# Active moving passenger approaching path[-1]: within ENDPOINT_FADE_M, offset
	# shrinks monotonically toward 0 while p.is_moving() is still true.
	var mover := _walker(Passenger.Stage.TO_GATE, path, 6)
	_views.snap()
	var lengths: Array[float] = []
	while mover.is_moving():
		var rem_m := mover.remaining_mm() / 1000.0
		if rem_m <= CorridorLane.ENDPOINT_FADE_M and rem_m > 0.0:
			lengths.append(_views.corridor_offset(mover.id).length())
		mover.walk(PassengerSim.WALK_MM)
		_views.sync()
	print("endpoint fade lengths (%d ticks): %s" % [lengths.size(), lengths])
	assert_int(lengths.size()).is_greater(10)
	for i in range(1, lengths.size()):
		assert_float(lengths[i]).is_less_equal(lengths[i - 1] + 1e-5)
	assert_float(lengths[lengths.size() - 1]).is_less(0.03)
	assert_vector(_views.corridor_offset(mover.id)).is_equal(Vector3.ZERO)
	# Queue, stationary, and seated stages: strictly 0 immediately (no chase lag).
	var still := _walker(Passenger.Stage.TO_GATE, path, 6)
	_views.snap()
	assert_float(_views.corridor_offset(still.id).length()).is_greater(0.15)
	for stage in [
		Passenger.Stage.CHECKIN_QUEUE,
		Passenger.Stage.CHECKIN,
		Passenger.Stage.SECURITY_QUEUE,
		Passenger.Stage.SECURITY,
		Passenger.Stage.STANDING,
		Passenger.Stage.SEATED,
		Passenger.Stage.CAFE_QUEUE,
		Passenger.Stage.CAFE_SEATED,
		Passenger.Stage.TOILET_USE,
		Passenger.Stage.SHOP_BROWSE,
	]:
		still.stage = stage
		_views.sync()
		assert_vector(_views.corridor_offset(still.id)).is_equal(Vector3.ZERO)


func test_rendered_clearance_during_chase_narrowing_corner_snap_and_release() -> void:
	# Wide open west half (x = 1..5) narrowing into a right-wall-bounded
	# corridor (x = 6..10, south wall along y = 3) and a 90-degree turn south
	# down x = 10 with an east wall (right side while walking south -> west!).
	var grid := PassengerTestWorld.floored(Vector2i(13, 9))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	for x in range(6, 10):
		grid.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.SOUTH))
	for y in range(4, 8):
		grid.apply(BuildEdit.place_wall(Vector2i(10, y), BuildGrid.Side.WEST))
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	var turn_path: Array[Vector2i] = [
		Vector2i(1, 3),
		Vector2i(2, 3),
		Vector2i(3, 3),
		Vector2i(4, 3),
		Vector2i(5, 3),
		Vector2i(6, 3),
		Vector2i(7, 3),
		Vector2i(8, 3),
		Vector2i(9, 3),
		Vector2i(10, 3),
		Vector2i(10, 4),
		Vector2i(10, 5),
		Vector2i(10, 6),
		Vector2i(10, 7),
	]
	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = Passenger.Stage.TO_GATE
	p.at = turn_path[0]
	p.set_path(turn_path)
	var min_wall_clear := INF
	var peak_wide := 0.0
	var clamped_ticks := 0
	for tick in 140:
		if not p.is_moving():
			break
		p.walk(PassengerSim.WALK_MM)
		views.sync()
		var lane := views.corridor_offset(p.id)
		var base_2d := p.grid_position()
		var rendered_2d := base_2d + Vector2(lane.x, lane.z)
		if p.at.x >= 3 and p.at.x <= 4:
			peak_wide = maxf(peak_wide, lane.length())
		if p.at.x >= 7 and p.at.x <= 9:
			clamped_ticks += int(lane.length() < 0.01)
		var under := Vector2i(floori(base_2d.x), floori(base_2d.y))
		for rect: Rect2 in CorridorLane._obstacles_near(grid, under):
			var base_dist := CorridorLane._dist_to_rect(base_2d, rect)
			var rend_dist := CorridorLane._dist_to_rect(rendered_2d, rect)
			var req := minf(CorridorLane.CLEARANCE_M, base_dist)
			assert_float(rend_dist).is_greater_equal(req - 1e-4)
			min_wall_clear = minf(min_wall_clear, rend_dist)
	print(
		(
			"narrowing chase: peak wide %.3f m, clamped ticks %d, min wall clear %.3f m"
			% [peak_wide, clamped_ticks, min_wall_clear]
		)
	)
	assert_float(peak_wide).is_greater(0.15)
	assert_int(clamped_ticks).is_greater(10)
	# snap() continuity: mid-corridor walker snaps to steady-state target without pop.
	p.stage = Passenger.Stage.TO_GATE
	p.at = turn_path[4]
	p.set_path(turn_path)
	p.path_index = 4
	p.seg_mm = 0
	views.snap()
	var target := CorridorLane.target_offset(w.sim, p)
	assert_vector(views.corridor_offset(p.id)).is_equal_approx(target, Vector3.ONE * 1e-5)
	assert_vector(views.tick_position(p.id, false)).is_equal_approx(
		views.tick_position(p.id, true), Vector3.ONE * 1e-5
	)
	assert_vector(views.tick_position(p.id, true)).is_equal_approx(
		views.draw_position(p), Vector3.ONE * 1e-5
	)
	# Immediate drop to 0 on FileWaiters entry and _release(id) cleanup on MADE.
	p.stage = Passenger.Stage.TO_EXIT
	w.sim.files.waiters._spots[p.id] = {"off": Vector2i(0, 700), "at": 700, "out": true}
	views.sync()
	assert_vector(views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
	w.sim.files.waiters._spots.erase(p.id)
	p.stage = Passenger.Stage.MADE
	views.sync()
	assert_object(views.node_for(p.id)).is_null()
	assert_vector(views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
	assert_bool(views._lanes.has(p.id)).is_false()
	views.free()
	w.free_all()


func test_station_queue_path_to_detours_around_occupied_cells_and_falls_back_in_choke() -> void:
	# Wide room: line runs down column 3 from (3, 1) to (3, 5).
	var grid := PassengerTestWorld.floored(Vector2i(7, 7))
	var line: Array[Vector2i] = [
		Vector2i(3, 1),
		Vector2i(3, 2),
		Vector2i(3, 3),
		Vector2i(3, 4),
		Vector2i(3, 5),
	]
	# Walker from (1, 2) heading to line[4] avoids occupied line[0..3].
	var detour := StationQueue.path_to(grid, line, Vector2i(1, 2), 4)
	print("off-line detour: %s" % [detour])
	assert_array(detour).is_not_empty()
	assert_that(detour[0]).is_equal(Vector2i(1, 2))
	assert_that(detour[detour.size() - 1]).is_equal(line[4])
	for i in range(1, detour.size()):
		var at := line.find(detour[i])
		assert_bool(at >= 0 and at < 4).is_false()
	# Walker standing on line[1] heading back to line[4] also detours around line[2..3].
	var on_line_detour := StationQueue.path_to(grid, line, line[1], 4)
	print("on-line ahead detour: %s" % [on_line_detour])
	assert_array(on_line_detour).is_not_empty()
	assert_that(on_line_detour[on_line_detour.size() - 1]).is_equal(line[4])
	for i in range(1, on_line_detour.size()):
		var at := line.find(on_line_detour[i])
		assert_bool(at >= 0 and at < 4).is_false()
	# Choke (1-tile corridor): no detour exists, so path_to falls back cleanly without stranding.
	var choke := PassengerTestWorld.floored(Vector2i(1, 6))
	var choke_line: Array[Vector2i] = [
		Vector2i(0, 1),
		Vector2i(0, 2),
		Vector2i(0, 3),
		Vector2i(0, 4),
		Vector2i(0, 5),
	]
	var fallback := StationQueue.path_to(choke, choke_line, Vector2i(0, 0), 3)
	print("choke fallback: %s" % [fallback])
	assert_array(fallback).is_equal(
		[Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3), Vector2i(0, 4)]
	)


func test_late_draw_matches_steady_draw_and_keeps_walk_yaw_and_exclusions() -> void:
	var path: Array[Vector2i] = []
	for x in range(1, 13):
		path.append(Vector2i(x, 3))
	# Steady views drawn from the start vs a late views first synced mid-ramp
	# must agree on both lane offset and walk yaw (anti-pattern 90062867).
	var p := _walker(Passenger.Stage.TO_GATE, path, 0)
	_views.snap()
	for i in 22:
		p.walk(PassengerSim.WALK_MM)
		_views.sync()
	var late_views := PassengerViews.new()
	late_views.clock = _world.clock
	late_views.sim = _world.sim
	add_child(late_views)
	late_views.sync()
	var steady_lane := _views.corridor_offset(p.id)
	var late_lane := late_views.corridor_offset(p.id)
	assert_float(steady_lane.length()).is_greater(0.05)
	assert_vector(steady_lane).is_equal_approx(late_lane, Vector3.ONE * 1e-5)
	var steady_yaw := _views.node_for(p.id).rotation.y
	assert_float(absf(angle_difference(steady_yaw, PI * 0.5))).is_less(0.001)
	late_views.free()
	# Collecting a parked roller (ParkRecovery) or facility-interior walks stay at 0.
	p.collect_tick = _world.sim.tick + 10
	_views.sync()
	assert_vector(_views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
	p.collect_tick = 0
	for stage in [
		Passenger.Stage.CAFE_WALK,
		Passenger.Stage.CAFE_TO_SEAT,
		Passenger.Stage.TOILET_WALK,
		Passenger.Stage.SHOP_WALK,
	]:
		p.stage = stage
		_views.sync()
		assert_vector(_views.corridor_offset(p.id)).is_equal(Vector3.ZERO)


func test_activity_exit_steady_late_and_snap_parity_and_step_bound() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	var path: Array[Vector2i] = []
	for x in range(1, 15):
		path.append(Vector2i(x, 3))
	w.run_to(50)
	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = Passenger.Stage.TO_GATE
	p.stage_tick = w.clock.tick
	p.shop_cooldown = p.stage_tick + ShopSim.BROWSE_COOLDOWN_TICKS
	p.at = path[0]
	p.set_path(path)
	views.snap()
	var prev := views.tick_position(p.id, true)
	var max_step := 0.0
	var late_checked := false
	for tick in 60:
		p.walk(PassengerSim.WALK_MM)
		views.sync()
		var now := views.tick_position(p.id, true)
		max_step = maxf(max_step, now.distance_to(prev))
		prev = now
		if tick < 19:
			assert_vector(views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
		if tick == 30:
			var steady := views.corridor_offset(p.id)
			assert_float(steady.length()).is_greater(0.02)
			var late := PassengerViews.new()
			late.clock = w.clock
			late.sim = w.sim
			add_child(late)
			late.sync()
			assert_vector(late.corridor_offset(p.id)).is_equal_approx(steady, Vector3.ONE * 1e-5)
			late.free()
			views.snap()
			assert_vector(views.corridor_offset(p.id)).is_equal_approx(steady, Vector3.ONE * 1e-5)
			late_checked = true
	# Transitioning to a later walk stage updates stage_tick, ending the browse delay.
	p.stage = Passenger.Stage.TO_EXIT
	p.stage_tick = w.clock.tick + 1
	var exit_len := CorridorLane.target_offset(w.sim, p).length()
	views.free()
	w.free_all()
	assert_bool(late_checked).is_true()
	assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)
	assert_float(exit_len).is_greater(0.05)


func test_walking_parallel_past_door_wall_stays_within_walking_step() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(18, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	var xs := range(18)
	xs.erase(8)
	xs.append(8)
	for x: int in xs:
		var kind := BuildGrid.WallKind.DOOR if x == 8 else BuildGrid.WallKind.PLAIN
		var res := grid.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.NORTH, kind))
		assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	var path: Array[Vector2i] = []
	for x in range(1, 17):
		path.append(Vector2i(x, 3))
	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = Passenger.Stage.TO_GATE
	p.at = path[0]
	p.set_path(path)
	views.snap()
	var prev := views.tick_position(p.id, true)
	var max_step := 0.0
	var reduced_at_door := false
	var active_away := false
	while p.is_moving():
		p.walk(PassengerSim.WALK_MM)
		views.sync()
		var now := views.tick_position(p.id, true)
		max_step = maxf(max_step, now.distance_to(prev))
		prev = now
		var lane := views.corridor_offset(p.id)
		var x := p.grid_position().x
		if absf(x - 8.5) <= 0.5:
			assert_float(lane.length()).is_greater_equal(0.05)
			assert_float(lane.length()).is_less_equal(
				CorridorLane.LANE_OFFSET_M * CorridorLane.DOOR_MIN_WEIGHT + 0.02
			)
			reduced_at_door = true
		elif x > 4.0 and x < 5.0 and lane.length() > 0.15:
			active_away = true
	views.free()
	w.free_all()
	assert_bool(reduced_at_door).is_true()
	assert_bool(active_away).is_true()
	assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)


func test_walking_east_past_obstacle_cell_stays_within_walking_step() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	PassengerTestWorld.place(grid, &"tray_table", Vector2i(6, 4), 0)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	var path: Array[Vector2i] = []
	for x in range(1, 15):
		path.append(Vector2i(x, 3))
	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = Passenger.Stage.TO_GATE
	p.at = path[0]
	p.set_path(path)
	views.snap()
	var prev := views.tick_position(p.id, true)
	var max_step := 0.0
	var clamped_beside := false
	var recovered_past := false
	while p.is_moving():
		p.walk(PassengerSim.WALK_MM)
		views.sync()
		var now := views.tick_position(p.id, true)
		max_step = maxf(max_step, now.distance_to(prev))
		prev = now
		var lane := views.corridor_offset(p.id)
		var x := p.grid_position().x
		if x >= 6.0 and x <= 7.0:
			assert_vector(lane).is_equal(Vector3.ZERO)
			clamped_beside = true
		elif x >= 9.0 and x <= 10.0 and lane.length() > 0.15:
			recovered_past = true
	views.free()
	w.free_all()
	assert_bool(clamped_beside).is_true()
	assert_bool(recovered_past).is_true()
	assert_float(max_step).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)


func test_arrival_exit_stages_get_indoor_lanes_and_skip_outside() -> void:
	var path: Array[Vector2i] = []
	for x in range(2, 12):
		path.append(Vector2i(x, 3))
	var airside := _walker(Passenger.Stage.TO_AIRSIDE_EXIT, path, 4)
	airside.direction = Passenger.Direction.ARRIVING
	var road_in := _walker(Passenger.Stage.TO_ROAD_EXIT, path, 4)
	road_in.direction = Passenger.Direction.ARRIVING
	var road_out := _walker(Passenger.Stage.TO_ROAD_EXIT, path, 4)
	road_out.direction = Passenger.Direction.ARRIVING
	road_out.apron = [Vector3(0.5, 0.0, 3.5), Vector3(0.5, 0.0, -5.0)]
	_views.snap()
	assert_float(_views.corridor_offset(airside.id).z).is_equal_approx(
		CorridorLane.LANE_OFFSET_M, 0.005
	)
	assert_float(_views.corridor_offset(road_in.id).z).is_equal_approx(
		CorridorLane.LANE_OFFSET_M, 0.005
	)
	assert_vector(_views.corridor_offset(road_out.id)).is_equal(Vector3.ZERO)


func test_doorway_crossing_clamps_to_zero_and_wide_corners_keep_continuity() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 11))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	var xs := range(14)
	xs.erase(7)
	xs.append(7)
	for x: int in xs:
		var kind := BuildGrid.WallKind.DOOR if x == 7 else BuildGrid.WallKind.PLAIN
		var wall := BuildEdit.place_wall(Vector2i(x, 5), BuildGrid.Side.NORTH, kind)
		assert_bool(grid.apply(wall).ok).is_true()
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)

	# 1-cell doorway crossing: jambs at y = 5 force offset to 0.0 at the doorway plane.
	var door_path: Array[Vector2i] = []
	for y in range(9, 1, -1):
		door_path.append(Vector2i(7, y))
	var crosser := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	crosser.stage = Passenger.Stage.TO_GATE
	crosser.at = door_path[0]
	crosser.set_path(door_path)
	views.snap()
	var saw_zero_at_jamb := false
	while crosser.is_moving():
		crosser.walk(PassengerSim.WALK_MM)
		views.sync()
		if absf(crosser.grid_position().y - 5.0) <= 0.06:
			assert_float(views.corridor_offset(crosser.id).length()).is_less(0.008)
			saw_zero_at_jamb = true
	assert_bool(saw_zero_at_jamb).is_true()
	# Directly on the doorway plane (7.5, 5.0), _tapered_clamp clamps strictly to 0.0.
	var exact_jamb := Vector2(7.5, 5.0)
	var jamb_clamp := CorridorLane._tapered_clamp(
		grid, exact_jamb, Vector2(0.0, -1.0), Vector2(1.0, 0.0), CorridorLane.LANE_OFFSET_M
	)
	assert_float(jamb_clamp).is_equal(0.0)

	# Open wide 90-degree right turn in south hall (y = 6..10): keeps >= 0.08 m and <= 0.100 m/tick.
	var right_turn: Array[Vector2i] = [
		Vector2i(2, 6),
		Vector2i(3, 6),
		Vector2i(4, 6),
		Vector2i(5, 6),
		Vector2i(6, 6),
		Vector2i(6, 7),
		Vector2i(6, 8),
		Vector2i(6, 9),
		Vector2i(6, 10),
	]
	var rt := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	rt.stage = Passenger.Stage.TO_GATE
	rt.at = right_turn[0]
	rt.set_path(right_turn)
	views.snap()
	var prev_rt := views.tick_position(rt.id, true)
	var min_corner_rt := INF
	var max_step_rt := 0.0
	while rt.is_moving():
		rt.walk(PassengerSim.WALK_MM)
		views.sync()
		var now := views.tick_position(rt.id, true)
		max_step_rt = maxf(max_step_rt, now.distance_to(prev_rt))
		prev_rt = now
		if rt.grid_position().distance_to(Vector2(6.5, 6.5)) < 0.8:
			min_corner_rt = minf(min_corner_rt, views.corridor_offset(rt.id).length())
	print("wide right turn: min_corner=%.3f m max_step=%.4f m" % [min_corner_rt, max_step_rt])
	assert_float(min_corner_rt).is_greater_equal(0.08)
	assert_float(max_step_rt).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)

	views.free()
	w.free_all()


func test_deterministic_same_direction_passing_sublanes() -> void:
	var east_path: Array[Vector2i] = []
	var west_path: Array[Vector2i] = []
	for x in range(1, 13):
		east_path.append(Vector2i(x, 3))
		west_path.append(Vector2i(13 - x, 3))

	# 1. Wide corridor: faster late walker uses outer right passing sub-lane (~0.44 m).
	var slow := _walker(Passenger.Stage.TO_GATE, east_path, 5)
	var fast := _walker(Passenger.Stage.TO_GATE, east_path, 4)
	fast.late = true
	_views.snap()
	var outer_off := _views.corridor_offset(fast.id)
	print("wide passing offset: %s" % [outer_off])
	assert_float(outer_off.z).is_greater(0.35)
	assert_float(outer_off.z).is_less_equal(CorridorLane.PASS_RIGHT_OFFSET_M + 0.005)
	slow.stage = Passenger.Stage.MADE
	fast.stage = Passenger.Stage.MADE

	# 2. Narrow corridor (walled south along y = 3, open north y = 2): inner sub-lane when clear,
	#    stays in base lane when an opposite-direction walker is within lookahead.
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	for x in range(1, 13):
		grid.apply(BuildEdit.place_wall(Vector2i(x, 3), BuildGrid.Side.SOUTH))
	var nw := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var n_slow := nw.passenger(nw.sim.spawn_now(PassengerTestWorld.FLIGHT))
	n_slow.stage = Passenger.Stage.TO_GATE
	n_slow.at = east_path[5]
	n_slow.set_path(east_path)
	n_slow.path_index = 5
	var n_fast := nw.passenger(nw.sim.spawn_now(PassengerTestWorld.FLIGHT))
	n_fast.stage = Passenger.Stage.TO_GATE
	n_fast.late = true
	n_fast.at = east_path[4]
	n_fast.set_path(east_path)
	n_fast.path_index = 4

	var inner_off := CorridorLane.target_offset(nw.sim, n_fast)
	print("narrow inner passing offset (clear): %s" % [inner_off])
	assert_float(inner_off.z).is_less(-0.01)
	assert_float(inner_off.z).is_greater_equal(CorridorLane.PASS_INNER_OFFSET_M - 0.005)

	var oncoming := nw.passenger(nw.sim.spawn_now(PassengerTestWorld.FLIGHT))
	oncoming.stage = Passenger.Stage.TO_AIRSIDE_EXIT
	oncoming.at = west_path[5]
	oncoming.set_path(west_path)
	oncoming.path_index = 5
	var held_off := CorridorLane.target_offset(nw.sim, n_fast)
	print("narrow passing offset (oncoming present): %s" % [held_off])
	assert_vector(held_off).is_equal(Vector3.ZERO)
	nw.free_all()


func test_left_and_right_ninety_degree_turns_stay_within_walk_step() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 14))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 6), 3)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)

	# 1. Solo left 90-degree turn (east along y=7 -> north along x=7).
	var left_turn: Array[Vector2i] = [
		Vector2i(2, 7),
		Vector2i(3, 7),
		Vector2i(4, 7),
		Vector2i(5, 7),
		Vector2i(6, 7),
		Vector2i(7, 7),
		Vector2i(7, 6),
		Vector2i(7, 5),
		Vector2i(7, 4),
		Vector2i(7, 3),
		Vector2i(7, 2),
	]
	var lt := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	lt.stage = Passenger.Stage.TO_GATE
	lt.at = left_turn[0]
	lt.set_path(left_turn)
	views.snap()
	var prev_lt := views.tick_position(lt.id, true)
	var max_step_lt := 0.0
	var min_corner_lt := INF
	while lt.is_moving():
		lt.walk(PassengerSim.WALK_MM)
		views.sync()
		var now := views.tick_position(lt.id, true)
		max_step_lt = maxf(max_step_lt, now.distance_to(prev_lt))
		prev_lt = now
		if lt.grid_position().distance_to(Vector2(7.5, 7.5)) < 1.0:
			min_corner_lt = minf(min_corner_lt, views.corridor_offset(lt.id).length())
	print("solo left turn: min_corner=%.4f m max_step=%.4f m" % [min_corner_lt, max_step_lt])
	assert_float(min_corner_lt).is_greater(0.02)
	assert_float(max_step_lt).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.002)

	# 2. Passing runner around left and right 90-degree turns stays bounded by RUN_MM.
	lt.stage = Passenger.Stage.MADE
	var slow := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	slow.stage = Passenger.Stage.TO_GATE
	slow.at = left_turn[4]
	slow.set_path(left_turn)
	slow.path_index = 4
	var fast := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	fast.stage = Passenger.Stage.TO_GATE
	fast.late = true
	fast.at = left_turn[2]
	fast.set_path(left_turn)
	fast.path_index = 2
	w.sim.mark_changed()
	views.snap()
	var prev_fast := views.tick_position(fast.id, true)
	var max_step_fast := 0.0
	while fast.is_moving():
		if slow.is_moving():
			slow.walk(PassengerSim.WALK_MM)
		fast.walk(PassengerSim.RUN_MM)
		w.sim.mark_changed()
		views.sync()
		var now := views.tick_position(fast.id, true)
		max_step_fast = maxf(max_step_fast, now.distance_to(prev_fast))
		prev_fast = now
	print("passing left turn: max_step=%.4f m" % [max_step_fast])
	assert_float(max_step_fast).is_less_equal(PassengerSim.RUN_MM / 1000.0 + 0.005)
	views.free()
	w.free_all()


func test_passing_obstacle_taper_and_oncoming_transition_have_no_lateral_jump() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(18, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 3)
	PassengerTestWorld.place(grid, &"tray_table", Vector2i(9, 4), 0)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)

	var east_path: Array[Vector2i] = []
	var west_path: Array[Vector2i] = []
	for x in range(1, 17):
		east_path.append(Vector2i(x, 3))
		west_path.append(Vector2i(17 - x, 3))

	var slow := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	slow.stage = Passenger.Stage.TO_GATE
	slow.at = east_path[2]
	slow.set_path(east_path)
	slow.path_index = 2

	var fast := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	fast.stage = Passenger.Stage.TO_GATE
	fast.late = true
	fast.at = east_path[1]
	fast.set_path(east_path)
	fast.path_index = 1

	var oncoming := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	oncoming.stage = Passenger.Stage.TO_AIRSIDE_EXIT
	oncoming.at = west_path[0]
	oncoming.set_path(west_path)
	w.sim.mark_changed()
	views.snap()

	var prev := views.tick_position(fast.id, true)
	var max_step := 0.0
	while fast.is_moving():
		if slow.is_moving():
			slow.walk(PassengerSim.WALK_MM)
		if oncoming.is_moving():
			oncoming.walk(PassengerSim.WALK_MM)
		fast.walk(PassengerSim.RUN_MM)
		w.sim.mark_changed()
		views.sync()
		var now := views.tick_position(fast.id, true)
		max_step = maxf(max_step, now.distance_to(prev))
		prev = now
	print("passing obstacle+oncoming transition: max_step=%.4f m" % [max_step])
	assert_float(max_step).is_less_equal(PassengerSim.RUN_MM / 1000.0 + 0.005)
	views.free()
	w.free_all()


func test_120_active_walkers_corridor_lane_under_5ms_per_tick() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(28, 12))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 5), 3)
	var w := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(60000, 80000))
	var path: Array[Vector2i] = []
	for x in range(2, 26):
		path.append(Vector2i(x, 5))
	var walkers: Array[Passenger] = []
	for i in 120:
		var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.stage = Passenger.Stage.TO_GATE if i % 2 == 0 else Passenger.Stage.TO_AIRSIDE_EXIT
		@warning_ignore("integer_division")
		var row := 2 + (i % 8)
		var rpath: Array[Vector2i] = []
		for x in range(2, 26):
			rpath.append(Vector2i(x, row))
		if i % 2 == 1:
			rpath.reverse()
		var idx := 2 + (i % 18)
		p.at = rpath[idx]
		p.set_path(rpath)
		p.path_index = idx
		p.late = (i % 4 == 0)
		walkers.append(p)
	w.sim.mark_changed()
	# Warm grid obs cache once (persistent between edits), then measure a fresh sim tick.
	for p: Passenger in walkers:
		CorridorLane.target_offset(w.sim, p)
	w.sim.tick += 1
	var t0 := Time.get_ticks_usec()
	for p: Passenger in walkers:
		CorridorLane.target_offset(w.sim, p)
	var elapsed_ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("120 walkers CorridorLane tick: %.2f ms" % [elapsed_ms])
	assert_float(elapsed_ms).is_less(5.0)
	w.free_all()
