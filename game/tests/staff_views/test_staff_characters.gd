class_name TestStaffCharacters
extends GdUnitTestSuite
## Staff are drawn with their role's model: walking with the walk clip while
## they head to a station, idle on duty on the station's staff spot facing the
## passenger side, and between ticks with the clock's alpha.

const CHECKIN := StaffMember.Role.CHECKIN
const SECURITY := StaffMember.Role.SECURITY
const LIMIT_TICKS := 600

var _w: PassengerTestWorld
var _views: StaffCharacters
var _ids: Dictionary


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	_w = PassengerTestWorld.reference_world()
	_w.auto_staff = false
	_ids = ReferenceTerminal.object_ids(_w.grid)
	_views = _make_views(_w)


func after_test() -> void:
	_views.free()
	_w.free_all()


func _make_views(world: PassengerTestWorld) -> StaffCharacters:
	var views := StaffCharacters.new()
	views.clock = world.clock
	views.staff = world.staff
	add_child(views)
	return views


## Steps until the member is on duty; returns the ticks it took, or -1.
func _until_on_duty(m: StaffMember) -> int:
	var start := _w.clock.tick
	while _w.clock.tick - start < LIMIT_TICKS:
		_w.step()
		if m.state == StaffMember.State.ON_DUTY:
			return _w.clock.tick - start
	return -1


func _clip(node: Node3D) -> String:
	return (node.get_node("AnimationPlayer") as AnimationPlayer).current_animation


func test_a_hired_agent_is_drawn_once_it_leaves_the_pool_and_walks() -> void:
	var id := _w.staff.hire(CHECKIN)
	_views._process(0.0)
	assert_bool(_w.staff.get_member(id).in_pool()).is_true()
	assert_int(_views.active_count()).is_equal(0)
	_w.step()
	_w.step()
	var node := _views.node_for(id)
	assert_object(node).is_not_null()
	assert_str(node.scene_file_path).is_equal(StaffCharacters.CHARACTERS[CHECKIN].resource_path)
	assert_str(_clip(node)).is_equal("walk")
	var moved := _views.tick_position(id, false).distance_to(_views.tick_position(id, true))
	print("agent moved %.3f m in one tick" % moved)
	assert_float(moved).is_greater(0.05)


func test_staff_models_are_not_passenger_models() -> void:
	for scene in StaffCharacters.CHARACTERS:
		for passenger_scene in PassengerLooks.SCENES:
			assert_str(scene.resource_path).is_not_equal(passenger_scene.resource_path)
	assert_str(StaffCharacters.CHARACTERS[CHECKIN].resource_path).is_not_equal(
		StaffCharacters.CHARACTERS[SECURITY].resource_path
	)


func test_an_agent_walks_onto_the_spot_behind_the_counter_with_no_jump() -> void:
	var m := _w.staff.get_member(_w.staff.hire(CHECKIN))
	var ticks := _until_on_duty(m)
	assert_int(ticks).is_greater(0)
	var desk := m.station
	var post := _views.post_position(desk)
	var service := _w.grid.cell_to_world(_w.sim.layout.lanes[desk][0])
	var front_2d := TerminalLayout.front_of(_w.grid.get_object(desk)["facing"])
	var front := Vector3(front_2d.x, 0.0, front_2d.y)
	var before := _views.tick_position(m.id, false)
	print(
		(
			"desk %d spot %s service cell %s, arrived from %s after %d ticks"
			% [desk, post, service, before, ticks]
		)
	)
	assert_that(post).is_equal(_w.grid.cell_to_world(StaffSpots.spot_of(_w.grid, desk)))
	# On the arrival tick the agent is drawn on the spot, one walking step on
	# from the tick before: no jump onto it.
	assert_that(_views.tick_position(m.id, true)).is_equal(post)
	assert_float(before.distance_to(post)).is_greater(0.0)
	assert_float(before.distance_to(post)).is_less_equal(PassengerSim.WALK_MM / 1000.0 + 0.0001)
	assert_float((post - service).dot(front)).is_less(-1.5)
	var node := _views.node_for(m.id)
	assert_str(_clip(node)).is_equal("idle")
	assert_float(node.rotation.y).is_equal_approx(atan2(front.x, front.z), 0.0001)


func test_a_scanner_officer_stands_at_the_exit_facing_through_the_arch() -> void:
	var m := _w.staff.get_member(_w.staff.hire(SECURITY))
	assert_int(_until_on_duty(m)).is_greater(0)
	var scanner := m.station
	assert_bool((_ids["scanners"] as Array).has(scanner)).is_true()
	var spot := StaffSpots.spot_of(_w.grid, scanner)
	var spot_world := _w.grid.cell_to_world(spot)
	var obj := _w.grid.get_object(scanner)
	var beside := StaffSpots.beside_of(&"security_scanner", obj["anchor"], obj["facing"])
	var beside_world := _w.grid.cell_to_world(beside)
	# One tick standing on the spot, so the drawn position no longer blends in
	# the last step onto it.
	_w.step()
	_views.draw()
	var node := _views.node_for(m.id)
	print("scanner %d officer at %s" % [scanner, node.position])
	var rel := node.position - spot_world
	var back_dir := (spot_world - beside_world).normalized()
	assert_float(rel.dot(back_dir)).is_equal_approx(StaffCharacters.SCANNER_EXIT_BACK_M, 0.001)
	var lat := (rel - back_dir * rel.dot(back_dir)).length()
	assert_float(lat).is_equal_approx(StaffCharacters.SCANNER_IDLE_OPEN_M, 0.001)
	assert_str(node.scene_file_path).is_equal(StaffCharacters.CHARACTERS[SECURITY].resource_path)
	assert_str(_clip(node)).is_equal("idle")
	var aim := beside_world - node.position
	assert_float(absf(angle_difference(node.rotation.y, atan2(aim.x, aim.z)))).is_less(0.001)


func test_a_walker_keeps_interpolating_on_the_tick_another_goes_on_duty() -> void:
	var a := _w.staff.get_member(_w.staff.hire(CHECKIN))
	var b := _w.staff.get_member(_w.staff.hire(CHECKIN))
	var start := _w.clock.tick
	while (
		a.state != StaffMember.State.ON_DUTY
		and b.state != StaffMember.State.ON_DUTY
		and _w.clock.tick - start < LIMIT_TICKS
	):
		_w.step()
	var arrived := a if a.state == StaffMember.State.ON_DUTY else b
	var walker := b if arrived == a else a
	assert_int(arrived.state).is_equal(StaffMember.State.ON_DUTY)
	assert_int(walker.state).is_equal(StaffMember.State.TO_STATION)
	var before := _views.tick_position(walker.id, false)
	var after := _views.tick_position(walker.id, true)
	# The next frame, half a tick on: nothing left over from the arrival may
	# snap the walker; it is drawn halfway along its step.
	_w.clock.advance(SimClock.STEP * 0.5)
	_views._process(0.016)
	var drawn := _views.node_for(walker.id).position
	print(
		(
			"member %d on duty; member %d moved %.3f m that tick, drawn %s"
			% [arrived.id, walker.id, before.distance_to(after), drawn]
		)
	)
	assert_float(before.distance_to(after)).is_greater(0.05)
	assert_float(drawn.distance_to(before.lerp(after, 0.5))).is_less(0.001)


func test_drawn_position_interpolates_with_the_clock_alpha() -> void:
	var id := _w.staff.hire(CHECKIN)
	for i in 5:
		_w.step()
	var before := _views.tick_position(id, false)
	var after := _views.tick_position(id, true)
	assert_float(before.distance_to(after)).is_greater(0.05)
	_w.clock.advance(SimClock.STEP * 0.5)
	assert_float(_w.clock.alpha).is_equal_approx(0.5, 0.001)
	_views.draw()
	assert_float(_views.node_for(id).position.distance_to(before.lerp(after, 0.5))).is_less(0.001)


func test_walk_clip_speed_follows_the_clock_speed_and_stops_when_paused() -> void:
	var id := _w.staff.hire(SECURITY)
	_w.step()
	_w.step()
	var player := _views.node_for(id).get_node("AnimationPlayer") as AnimationPlayer
	var base := (
		(PassengerSim.WALK_MM * SimClock.TICK_RATE / 1000.0)
		/ StaffCharacters.CLIP_WALK_MPS[SECURITY]
	)
	_views.draw()
	assert_float(player.speed_scale).is_equal_approx(base, 0.0001)
	_w.clock.set_speed(3)
	_views.draw()
	assert_float(player.speed_scale).is_equal_approx(base * SimClock.rate_for(3), 0.0001)
	_w.clock.set_paused(true)
	_views.draw()
	assert_float(player.speed_scale).is_equal(0.0)


func test_drawing_never_changes_the_sim() -> void:
	_w.staff.hire(CHECKIN)
	_w.staff.hire(SECURITY)
	for i in 30:
		_w.step()
	var staff_before := JSON.stringify(_w.staff.to_snapshot())
	var sim_before := JSON.stringify(_w.sim.to_snapshot())
	for i in 5:
		_views.sync()
		_views.sync(true)
		_views._process(0.016)
		_views.draw()
	assert_str(JSON.stringify(_w.staff.to_snapshot())).is_equal(staff_before)
	assert_str(JSON.stringify(_w.sim.to_snapshot())).is_equal(sim_before)
	assert_int(_views.active_count()).is_equal(2)


func test_desk_spots_turn_with_the_desk_in_all_four_facings() -> void:
	for facing in 4:
		var grid := PassengerTestWorld.floored(Vector2i(12, 12))
		PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 11), 3)
		var desk := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(5, 5), facing)
		var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
		world.auto_staff = false
		var views := _make_views(world)
		assert_int(StaffTestKit.staff_all(world.staff)).is_equal(1)
		views.sync(true)
		var id: int = world.staff.staff_at(desk)
		var front_2d := TerminalLayout.front_of(facing)
		var front := Vector3(front_2d.x, 0.0, front_2d.y)
		# The counter is the anchor cell; the spot is the cell behind it.
		var expected := grid.cell_to_world(Vector2i(5, 5) - front_2d)
		var drawn := views.tick_position(id, true)
		print("facing %d post %s expected %s" % [facing, drawn, expected])
		assert_float(drawn.distance_to(expected)).is_less(0.0001)
		var yaw := views.node_for(id).rotation.y
		assert_float(Vector3(sin(yaw), 0.0, cos(yaw)).distance_to(front)).is_less(0.0001)
		views.free()
		world.free_all()


func test_scanner_spots_face_through_the_arch_in_all_four_facings() -> void:
	for facing in 4:
		var grid := PassengerTestWorld.floored(Vector2i(12, 12))
		PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 11), 3)
		var scanner := PassengerTestWorld.place(grid, &"security_scanner", Vector2i(5, 5), facing)
		var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(30, 40))
		world.auto_staff = false
		var views := _make_views(world)
		assert_int(StaffTestKit.staff_all(world.staff)).is_equal(1)
		views.sync(true)
		var id: int = world.staff.staff_at(scanner)
		var front_2d := TerminalLayout.front_of(facing)
		var front := Vector3(front_2d.x, 0.0, front_2d.y)
		var spot_cell := Vector2i(5, 5) - front_2d
		assert_vector(StaffSpots.spot_of(grid, scanner)).is_equal(spot_cell)
		var spot_world := grid.cell_to_world(spot_cell)
		var beside_world := grid.cell_to_world(Vector2i(5, 5))
		var drawn := views.tick_position(id, true)
		var rel := drawn - spot_world
		assert_float(rel.dot(-front)).is_equal_approx(StaffCharacters.SCANNER_EXIT_BACK_M, 0.001)
		var lat := (rel + front * rel.dot(-front)).length()
		assert_float(lat).is_equal_approx(StaffCharacters.SCANNER_IDLE_OPEN_M, 0.001)
		var yaw := views.node_for(id).rotation.y
		var aim := beside_world - drawn
		assert_float(absf(angle_difference(yaw, atan2(aim.x, aim.z)))).is_less(0.001)
		views.free()
		world.free_all()


func _spawn_scanner_pax(
	world: PassengerTestWorld, scanner: int, carry_on: int, liquids: bool, alarm: bool
) -> Passenger:
	var pid := world.sim.spawn_now(PassengerTestWorld.FLIGHT)
	var p := world.passenger(pid)
	ToiletTestLayout.calm(p)
	p.cafe_cooldown = 1000000
	p.carry_on = carry_on
	p.liquids = liquids
	p.alarm = alarm
	p.stage = Passenger.Stage.TO_SECURITY
	p.at = world.grid.interaction_cell(scanner)
	p.clear_path()
	return p


func test_basic_scanner_officer_steps_aside_for_cleared_passenger_and_returns() -> void:
	var sec := SecurityTestWorld.make(false, 11)
	sec.world.auto_staff = false
	var officer_id := StaffTestKit.seat(sec.world.staff, sec.station, StaffMember.Slot.PRIMARY)
	var views := _make_views(sec.world)
	views.sync(true)
	var spot_world := sec.world.grid.cell_to_world(StaffSpots.spot_of(sec.world.grid, sec.station))
	var idle_pos := views.tick_position(officer_id, true)
	var idle_yaw := views.node_for(officer_id).rotation.y

	var p := _spawn_scanner_pax(sec.world, sec.station, 0, false, false)
	var max_lat := 0.0
	var turned := false
	for _t in 260:
		sec.world.step()
		views.draw()
		var pos := views.tick_position(officer_id, true)
		var lat := absf(pos.x - spot_world.x)
		max_lat = maxf(max_lat, lat)
		if (
			lat > 0.55
			and absf(angle_difference(views.node_for(officer_id).rotation.y, idle_yaw)) > 0.1
		):
			turned = true
		if sec.cleared.has(p.id) and p.at.y <= 1:
			break

	assert_bool(sec.cleared.has(p.id)).is_true()
	assert_float(max_lat).is_greater(0.75)
	assert_float(max_lat).is_less(0.85)
	assert_bool(turned).is_true()

	# Once cleared and well past the exit, the officer glides back to idle clear post.
	for _t in 40:
		sec.world.step()
		views.draw()
	var returned := views.node_for(officer_id)
	assert_float(returned.position.distance_to(idle_pos)).is_less(0.001)
	assert_float(absf(angle_difference(returned.rotation.y, idle_yaw))).is_less(0.001)
	views.free()
	sec.world.free_all()


func test_basic_scanner_officer_sidestep_respects_walls_and_adjacent_officer() -> void:
	# Case 1: wall on east edge of (5, 4) -> steps west (-x) ~0.60 m.
	var sec := SecurityTestWorld.make(false, 13)
	sec.world.auto_staff = false
	var spot := StaffSpots.spot_of(sec.world.grid, sec.station)
	assert_bool(sec.world.grid.apply(BuildEdit.place_wall(spot, BuildGrid.Side.EAST)).ok).is_true()
	var officer_id := StaffTestKit.seat(sec.world.staff, sec.station, StaffMember.Slot.PRIMARY)
	var views := _make_views(sec.world)
	views.sync(true)
	var spot_world := sec.world.grid.cell_to_world(spot)
	_spawn_scanner_pax(sec.world, sec.station, 0, false, false)
	var min_dx := 0.0
	for _t in 140:
		sec.world.step()
		views.draw()
		min_dx = minf(min_dx, views.tick_position(officer_id, true).x - spot_world.x)
	assert_float(min_dx).is_less(-0.75)
	assert_float(min_dx).is_greater(-0.85)
	views.free()
	sec.world.free_all()

	# Case 2: walls on both east and west edges -> stays clear of the 0.430 m wall inner face.
	var walled := SecurityTestWorld.make(false, 15)
	walled.world.auto_staff = false
	var w_spot := StaffSpots.spot_of(walled.world.grid, walled.station)
	(
		assert_bool(walled.world.grid.apply(BuildEdit.place_wall(w_spot, BuildGrid.Side.EAST)).ok)
		. is_true()
	)
	(
		assert_bool(walled.world.grid.apply(BuildEdit.place_wall(w_spot, BuildGrid.Side.WEST)).ok)
		. is_true()
	)
	var w_officer := StaffTestKit.seat(walled.world.staff, walled.station, StaffMember.Slot.PRIMARY)
	var w_views := _make_views(walled.world)
	w_views.sync(true)
	var w_spot_world := walled.world.grid.cell_to_world(w_spot)
	_spawn_scanner_pax(walled.world, walled.station, 0, false, false)
	var w_max_lat := 0.0
	for _t in 140:
		walled.world.step()
		w_views.draw()
		w_max_lat = maxf(w_max_lat, absf(w_views.tick_position(w_officer, true).x - w_spot_world.x))
	# Wall inner face is 0.430 m from cell center; <= 0.18 m keeps >= 0.25 m torso clearance.
	assert_float(w_max_lat).is_less_equal(0.18)
	w_views.free()
	walled.world.free_all()

	# Case 3: side-by-side basic scanners step outward away from each other.
	var grid := PassengerTestWorld.floored(Vector2i(12, 14))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(5, 13), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(5, 0), 0)
	var west_scanner := PassengerTestWorld.place(grid, &"security_scanner", Vector2i(4, 5), 0)
	var east_scanner := PassengerTestWorld.place(grid, &"security_scanner", Vector2i(5, 5), 0)
	var pair_world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(3000, 6000), 17)
	pair_world.auto_staff = false
	var west_id := StaffTestKit.seat(pair_world.staff, west_scanner, StaffMember.Slot.PRIMARY)
	var east_id := StaffTestKit.seat(pair_world.staff, east_scanner, StaffMember.Slot.PRIMARY)
	var pair_views := _make_views(pair_world)
	pair_views.sync(true)
	var west_spot := grid.cell_to_world(StaffSpots.spot_of(grid, west_scanner))
	var east_spot := grid.cell_to_world(StaffSpots.spot_of(grid, east_scanner))
	_spawn_scanner_pax(pair_world, west_scanner, 0, false, false)
	pair_world.step()
	_spawn_scanner_pax(pair_world, east_scanner, 0, false, false)
	var west_dx := 0.0
	var east_dx := 0.0
	for _t in 140:
		pair_world.step()
		pair_views.draw()
		west_dx = minf(west_dx, pair_views.tick_position(west_id, true).x - west_spot.x)
		east_dx = maxf(east_dx, pair_views.tick_position(east_id, true).x - east_spot.x)
	assert_float(west_dx).is_less(-0.70)
	assert_float(east_dx).is_greater(0.70)
	pair_views.free()
	pair_world.free_all()

	# Case 4: two walled-in adjacent basic scanners keep safe lateral separation and wall clear.
	var wgrid := PassengerTestWorld.floored(Vector2i(12, 14))
	PassengerTestWorld.place(wgrid, &"entrance_door", Vector2i(5, 13), 2)
	PassengerTestWorld.place(wgrid, &"exit_door", Vector2i(5, 0), 0)
	var w_west := PassengerTestWorld.place(wgrid, &"security_scanner", Vector2i(4, 5), 0)
	var w_east := PassengerTestWorld.place(wgrid, &"security_scanner", Vector2i(5, 5), 0)
	var ws_west := StaffSpots.spot_of(wgrid, w_west)
	var ws_east := StaffSpots.spot_of(wgrid, w_east)
	assert_bool(wgrid.apply(BuildEdit.place_wall(ws_west, BuildGrid.Side.WEST)).ok).is_true()
	assert_bool(wgrid.apply(BuildEdit.place_wall(ws_east, BuildGrid.Side.EAST)).ok).is_true()
	var wp_world := PassengerTestWorld.make(wgrid, PassengerTestWorld.starts_with(3000, 6000), 18)
	wp_world.auto_staff = false
	var wp_w := StaffTestKit.seat(wp_world.staff, w_west, StaffMember.Slot.PRIMARY)
	var wp_e := StaffTestKit.seat(wp_world.staff, w_east, StaffMember.Slot.PRIMARY)
	var wp_views := _make_views(wp_world)
	wp_views.sync(true)
	var wp_w_spot := wgrid.cell_to_world(ws_west)
	var wp_e_spot := wgrid.cell_to_world(ws_east)
	_spawn_scanner_pax(wp_world, w_west, 0, false, false)
	wp_world.step()
	_spawn_scanner_pax(wp_world, w_east, 0, false, false)
	var min_pair_sep := INF
	var max_wall_pen := 0.0
	for _t in 140:
		wp_world.step()
		wp_views.draw()
		var pw := wp_views.tick_position(wp_w, true)
		var pe := wp_views.tick_position(wp_e, true)
		min_pair_sep = minf(min_pair_sep, absf(pe.x - pw.x))
		max_wall_pen = maxf(max_wall_pen, wp_w_spot.x - pw.x)
		max_wall_pen = maxf(max_wall_pen, pe.x - wp_e_spot.x)
	assert_float(min_pair_sep).is_greater_equal(0.65)
	assert_float(max_wall_pen).is_less_equal(0.18)
	wp_views.free()
	wp_world.free_all()


func test_scanner_officer_stays_centered_for_checks_and_resets_on_snap() -> void:
	var sec := SecurityTestWorld.make(false, 19)
	sec.world.auto_staff = false
	var officer_id := StaffTestKit.seat(sec.world.staff, sec.station, StaffMember.Slot.PRIMARY)
	var views := _make_views(sec.world)
	views.sync(true)
	var spot := StaffSpots.spot_of(sec.world.grid, sec.station)
	var spot_world := sec.world.grid.cell_to_world(spot)
	var obj := sec.world.grid.get_object(sec.station)
	var beside := StaffSpots.beside_of(&"security_scanner", obj["anchor"], obj["facing"])
	var back_dir := (spot_world - sec.world.grid.cell_to_world(beside)).normalized()
	var check_pos := spot_world + back_dir * StaffCharacters.SCANNER_EXIT_BACK_M
	var idle_pos := views.tick_position(officer_id, true)
	var idle_yaw := views.node_for(officer_id).rotation.y
	var check_yaw := views.post_yaw(sec.station)

	var p := _spawn_scanner_pax(sec.world, sec.station, 1, true, true)
	var body_ticks := 0
	var repack_ticks := 0
	var min_sep := INF
	var body_drift := 0.0
	var body_yaw := 0.0
	var repack_drift := 0.0
	const SETTLE_TICKS := 8
	for _t in 260:
		sec.world.step()
		views.draw()
		if p.security_phase == SecurityRuntime.Phase.BODY_CHECK:
			body_ticks += 1
			var pos := views.tick_position(officer_id, true)
			var pax_pos := (
				sec.world.sim.world_position(p) + SecurityLooks.target_offset(sec.world.sim, p)
			)
			min_sep = minf(min_sep, pos.distance_to(pax_pos))
			if body_ticks >= SETTLE_TICKS:
				body_drift = maxf(body_drift, pos.distance_to(check_pos))
				body_yaw = maxf(
					body_yaw,
					absf(angle_difference(views.node_for(officer_id).rotation.y, check_yaw))
				)
		elif p.security_phase == SecurityRuntime.Phase.REPACK:
			repack_ticks += 1
			var pos := views.tick_position(officer_id, true)
			repack_drift = maxf(repack_drift, pos.distance_to(check_pos))
			var pax_pos := (
				sec.world.sim.world_position(p) + SecurityLooks.target_offset(sec.world.sim, p)
			)
			min_sep = minf(min_sep, pos.distance_to(pax_pos))
		if sec.cleared.has(p.id):
			break

	assert_int(body_ticks).is_greater(SETTLE_TICKS + 4)
	assert_int(repack_ticks).is_greater(10)
	assert_float(body_drift).is_less(0.001)
	assert_float(body_yaw).is_less(0.02)
	assert_float(repack_drift).is_less(0.001)
	assert_float(min_sep).is_greater(0.95)

	# Cleared passenger triggers sidestep; sync(true) resets sidestep state cleanly.
	var stepped := false
	for _t in 20:
		sec.world.step()
		views.draw()
		if views.tick_position(officer_id, true).distance_to(idle_pos) > 0.18:
			stepped = true
			break
	assert_bool(stepped).is_true()
	p.stage = Passenger.Stage.MADE
	views.sync(true)
	views.draw()
	assert_float(views.node_for(officer_id).position.distance_to(idle_pos)).is_less(0.001)
	assert_float(absf(angle_difference(views.node_for(officer_id).rotation.y, idle_yaw))).is_less(
		0.001
	)
	views.free()
	sec.world.free_all()


func test_scanner_officer_suppresses_station_and_wave_poses_while_stepping() -> void:
	var sec := SecurityTestWorld.make(false, 21)
	sec.world.auto_staff = false
	var officer_id := StaffTestKit.seat(sec.world.staff, sec.station, StaffMember.Slot.PRIMARY)
	var views := _make_views(sec.world)
	views.sync(true)
	var spot := StaffSpots.spot_of(sec.world.grid, sec.station)
	var spot_world := sec.world.grid.cell_to_world(spot)

	var p1 := _spawn_scanner_pax(sec.world, sec.station, 0, false, false)
	var p2_spawned := false
	var step_out_walk_ticks := 0
	var return_walk_ticks := 0
	var prev_lat := 0.0
	var saw_max_lat := false
	for _t in 260:
		sec.world.step()
		views.draw()
		if (
			not p2_spawned
			and p1.stage == Passenger.Stage.SECURITY
			and p1.security_phase == SecurityRuntime.Phase.SCAN
		):
			p2_spawned = true
			var p2 := _spawn_scanner_pax(sec.world, sec.station, 0, false, false)
			p2.at = sec.world.grid.interaction_cell(sec.station) + Vector2i(0, 3)
			p2.clear_path()
		var lat := absf(views.tick_position(officer_id, true).x - spot_world.x)
		if lat > 0.70:
			saw_max_lat = true
		var clip := _clip(views.node_for(officer_id))
		if clip == "walk":
			assert_int(views.station_pose_mode(officer_id)).is_equal(StaffStationPose.Mode.NONE)
			assert_float(views.station_pose_weight(officer_id)).is_equal(0.0)
			if not saw_max_lat and lat > prev_lat:
				step_out_walk_ticks += 1
			elif saw_max_lat and lat < prev_lat:
				return_walk_ticks += 1
		prev_lat = lat
		if (
			saw_max_lat
			and return_walk_ticks > 0
			and absf(lat - StaffCharacters.SCANNER_IDLE_OPEN_M) < 0.001
		):
			break

	assert_int(step_out_walk_ticks).is_greater(2)
	assert_int(return_walk_ticks).is_greater(2)
	# Once returned and idle, station/wave pose resumes normally.
	var resumed := false
	for _t in 20:
		sec.world.step()
		views.draw()
		if (
			views.station_pose_mode(officer_id)
			in [
				StaffStationPose.Mode.REACTION_WAVE,
				StaffStationPose.Mode.SECURITY_SCAN,
			]
		):
			resumed = true
			break
	assert_bool(resumed).is_true()
	views.free()
	sec.world.free_all()


func test_scanner_officer_steps_opposite_lateral_passenger_exit() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(12, 14))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(5, 13), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(11, 4), 1)
	var scanner := PassengerTestWorld.place(grid, &"security_scanner", Vector2i(5, 5), 0)
	var spot := StaffSpots.spot_of(grid, scanner)
	assert_bool(grid.apply(BuildEdit.place_wall(spot, BuildGrid.Side.NORTH)).ok).is_true()
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(3000, 6000), 23)
	world.auto_staff = false
	var officer_id := StaffTestKit.seat(world.staff, scanner, StaffMember.Slot.PRIMARY)
	var views := _make_views(world)
	views.sync(true)
	var spot_world := grid.cell_to_world(spot)

	var p := _spawn_scanner_pax(world, scanner, 0, false, true)
	var saw_lateral_exit := false
	var cleared_min_dx := INF
	var cleared_max_dx := -INF
	for _t in 240:
		world.step()
		views.draw()
		if p.cleared and p.path.size() >= 2 and p.path[0] == spot:
			if p.path[1] == spot + Vector2i(1, 0):
				saw_lateral_exit = true
			var dx := views.tick_position(officer_id, true).x - spot_world.x
			cleared_min_dx = minf(cleared_min_dx, dx)
			cleared_max_dx = maxf(cleared_max_dx, dx)
		if p.cleared and p.at.x >= 8:
			break

	assert_bool(saw_lateral_exit).is_true()
	assert_float(cleared_min_dx).is_less(-0.55)
	assert_float(cleared_max_dx).is_less(0.001)
	views.free()
	world.free_all()


func test_scanner_officer_waits_for_late_post_check_passenger_before_returning() -> void:
	var sec := SecurityTestWorld.make(false, 25)
	sec.world.auto_staff = false
	var officer_id := StaffTestKit.seat(sec.world.staff, sec.station, StaffMember.Slot.PRIMARY)
	var views := _make_views(sec.world)
	views.sync(true)
	var spot_world := sec.world.grid.cell_to_world(StaffSpots.spot_of(sec.world.grid, sec.station))
	var idle_pos := views.tick_position(officer_id, true)

	var p := _spawn_scanner_pax(sec.world, sec.station, 1, false, true)
	p.late = true
	var ticks_since_clear := -1
	var lat_at_6 := 0.0
	for _t in 300:
		p.late = true
		sec.world.step()
		views.draw()
		if sec.cleared.has(p.id):
			if ticks_since_clear < 0:
				ticks_since_clear = 0
			else:
				ticks_since_clear += 1
			if ticks_since_clear == 6:
				lat_at_6 = absf(views.tick_position(officer_id, true).x - spot_world.x)
				break

	assert_int(ticks_since_clear).is_equal(6)
	assert_float(lat_at_6).is_greater(0.45)
	for _t in 30:
		sec.world.step()
		views.draw()
	assert_float(views.node_for(officer_id).position.distance_to(idle_pos)).is_less(0.001)
	views.free()
	sec.world.free_all()
