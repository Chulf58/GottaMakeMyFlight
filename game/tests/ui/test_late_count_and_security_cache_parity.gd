class_name TestLateCountAndSecurityCacheParity
extends GdUnitTestSuite

const CROWD_CELL := Vector2i(16, 12)
const TRAITS := [
	[0, false, false],
	[1, false, false],
	[2, true, false],
	[0, false, true],
	[1, true, false],
	[2, false, false],
]

var _worlds: Array[PassengerTestWorld] = []
var _paths: Array[String] = []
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
	for path in _paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	_paths.clear()


func _new_stack(world: PassengerTestWorld, tag: String) -> AlertStack:
	var cam := TycoonCamera.new()
	var eye := Camera3D.new()
	eye.name = "Camera3D"
	cam.add_child(eye)
	add_child(cam)
	_nodes.append(cam)
	var path := SaveTestKit.run_path(tag)
	_paths.append(path)
	var stack := AlertStack.new()
	stack.settings_path = path
	stack.sim = world.sim
	stack.flights = world.flights
	stack.camera = cam
	add_child(stack)
	_nodes.append(stack)
	return stack


func _apply_traits(p: Passenger, idx: int) -> void:
	var t: Array = TRAITS[idx % TRAITS.size()]
	p.carry_on = int(t[0])
	p.liquids = bool(t[1])
	p.alarm = bool(t[2])
	p.hunger = 0
	p.cafe_cooldown = 1000000
	p.late = true


func _spawn_pre_security_crowd(world: PassengerTestWorld, total: int) -> void:
	var sim := world.sim
	for i in total:
		var p := world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
		_apply_traits(p, i)
		if i < 6:
			p.stage = Passenger.Stage.TO_SECURITY
			p.service_end = world.clock.tick
			p.at = CROWD_CELL
			p.clear_path()
		elif i < 18:
			p.stage = Passenger.Stage.TO_CHECKIN
			p.at = CROWD_CELL
			p.clear_path()
	sim.mark_changed()


func _uncached_tightest(sim: PassengerSim) -> Dictionary:
	SecurityForecast.every_tick = true
	var out := LateCount.tightest_overall(sim)
	SecurityForecast.every_tick = false
	return out


func _assert_boundary_parity(sim: PassengerSim, flights: FlightSim, stack: AlertStack) -> Array:
	SecurityForecast.every_tick = false
	var t0 := Time.get_ticks_usec()
	SecurityForecast.begin_boundary(sim)
	var cached_tight := LateCount.tightest_overall(sim)
	var cached_cause := LateCount.alert_cause(sim, flights)
	stack.refresh()
	SecurityForecast.end_boundary()
	var elapsed_us := Time.get_ticks_usec() - t0
	var cached_text := stack.card_text(LateCount.ALERT_KEY)
	SecurityForecast.begin_boundary(sim)
	var cached_cand := {}
	for p in sim._passengers:
		if p.is_done() or p.is_arriving() or p.stage >= Passenger.Stage.TO_EXIT:
			continue
		if p.station == 0:
			for st: int in sim.layout.scanners:
				cached_cand["%d@%d" % [p.id, st]] = SecurityForecast.clearance(
					sim, st, p, sim.tick + 12
				)
	SecurityForecast.end_boundary()
	var u0 := Time.get_ticks_usec()
	SecurityForecast.every_tick = true
	var exact_tight := LateCount.tightest_overall(sim)
	var exact_cause := LateCount.alert_cause(sim, flights)
	var uncached_us := Time.get_ticks_usec() - u0
	for p in sim._passengers:
		if p.is_done() or p.is_arriving() or p.stage >= Passenger.Stage.TO_EXIT:
			continue
		if p.station == 0:
			for st: int in sim.layout.scanners:
				var got := int(cached_cand["%d@%d" % [p.id, st]])
				var exp := SecurityForecast.clearance(sim, st, p, sim.tick + 12)
				assert_int(got).is_equal(exp)
	SecurityForecast.every_tick = false
	assert_dict(cached_tight).is_equal(exact_tight)
	assert_array(cached_cause).is_equal(exact_cause)
	if not cached_cause.is_empty():
		assert_str(cached_text).is_equal(
			"%s\n%s" % [cached_cause[0]["title"], cached_cause[0]["detail"]]
		)
	return [elapsed_us, uncached_us]


func test_boundary_cache_matches_uncached_for_25_late_passengers() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	for anchor in [Vector2i(7, 3), Vector2i(7, 5), Vector2i(7, 7), Vector2i(14, 7)]:
		assert_bool(grid.apply(BuildEdit.place_object(&"seat_row", anchor, 0)).ok).is_true()
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(240, 340), 17)
	_worlds.append(world)
	var stack := _new_stack(world, "late_parity_main")
	world.run_to(30)
	_spawn_pre_security_crowd(world, 28)
	var max_us := 0
	var min_uncached_us := 0
	for step_i in 20:
		world.step()
		for p in world.sim._passengers:
			if not p.is_done() and not p.is_arriving():
				p.late = true
		world.sim.mark_changed()
		if step_i % 5 == 0:
			var pair := _assert_boundary_parity(world.sim, world.flights, stack)
			max_us = maxi(max_us, int(pair[0]))
			min_uncached_us = (
				int(pair[1]) if min_uncached_us == 0 else mini(min_uncached_us, int(pair[1]))
			)
	assert_int(int(LateCount.tightest_overall(world.sim).get("total", 0))).is_greater_equal(20)
	assert_int(max_us).is_less(40000)
	assert_int(max_us * 5).is_less(min_uncached_us)
	var mutated := world.sim._passengers[0]
	mutated.carry_on = 2
	mutated.liquids = true
	mutated.alarm = true
	world.sim.mark_changed()
	_assert_boundary_parity(world.sim, world.flights, stack)
	var first_scanner: int = world.sim.layout.scanners[0]
	world.staff.faults.add(first_scanner, world.clock.tick + 60)
	_assert_boundary_parity(world.sim, world.flights, stack)
	assert_dict(LateCount.tightest_overall(world.sim)).is_equal(_uncached_tightest(world.sim))


func test_lane_with_helper_and_fault_cache_parity() -> void:
	var sec := SecurityTestWorld.make(true, 11)
	sec.world.auto_staff = false
	_worlds.append(sec.world)
	var staff := sec.world.staff
	StaffTestKit.seat(staff, sec.station, StaffMember.Slot.PRIMARY)
	StaffTestKit.send_helper(staff, sec.station, Vector2i(1, 4))
	var stack := _new_stack(sec.world, "late_parity_lane")
	for i in 22:
		var t: Array = TRAITS[i % TRAITS.size()]
		var pid := sec.send(int(t[0]), bool(t[1]), bool(t[2]))
		sec.world.passenger(pid).late = true
		sec.world.step()
	for i in 8:
		var cid := sec.world.sim.spawn_now(PassengerTestWorld.FLIGHT)
		var cp := sec.world.passenger(cid)
		_apply_traits(cp, i)
		cp.stage = Passenger.Stage.TO_CHECKIN
		cp.at = Vector2i(5, 14)
		cp.clear_path()
	sec.world.sim.mark_changed()
	_assert_boundary_parity(sec.world.sim, sec.world.flights, stack)
	staff.faults.add(sec.station, sec.world.clock.tick + 12)
	_assert_boundary_parity(sec.world.sim, sec.world.flights, stack)
	for i in 16:
		sec.world.step()
		if i == 11 or i == 15:
			_assert_boundary_parity(sec.world.sim, sec.world.flights, stack)


func test_earlier_entrant_after_blocker_clears_before_later_walker_parity() -> void:
	var sec := SecurityTestWorld.make(false, 23)
	_worlds.append(sec.world)
	var sim := sec.world.sim
	var a_id := sec.send(0, false)
	var a := sec.world.passenger(a_id)
	for _i in 300:
		if a.stage == Passenger.Stage.SECURITY and SecurityForecast.eta(sim, a) == 20:
			break
		sec.world.step()
	assert_int(SecurityForecast.eta(sim, a)).is_equal(20)
	var w_id := sec.send(0, false)
	var w := sec.world.passenger(w_id)
	for _i in 60:
		var w_eta := SecurityForecast.eta(sim, w)
		if w.stage == Passenger.Stage.TO_SECURITY and w_eta > 40 and w_eta < 160:
			break
		sec.world.step()
	assert_int(w.stage).is_equal(Passenger.Stage.TO_SECURITY)
	var p1 := sec.world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
	var p2 := sec.world.passenger(sim.spawn_now(PassengerTestWorld.FLIGHT))
	for p in [p1, p2]:
		p.carry_on = 0
		p.liquids = false
		p.alarm = false
		p.late = false
		p.stage = Passenger.Stage.TO_CHECKIN
		p.at = Vector2i(5, 14)
		p.clear_path()
	sim.mark_changed()
	var join_late := sim.tick + 25
	var join_early := sim.tick + 15
	SecurityForecast.every_tick = false
	SecurityForecast.begin_boundary(sim)
	var c1 := SecurityForecast.clearance(sim, sec.station, p1, join_late)
	var c2 := SecurityForecast.clearance(sim, sec.station, p2, join_early)
	SecurityForecast.end_boundary()
	SecurityForecast.every_tick = true
	var exact1 := SecurityForecast.clearance(sim, sec.station, p1, join_late)
	var exact2 := SecurityForecast.clearance(sim, sec.station, p2, join_early)
	SecurityForecast.every_tick = false
	assert_int(c1).is_equal(exact1)
	assert_int(c2).is_equal(exact2)
	assert_int(c2).is_not_equal(c1)
