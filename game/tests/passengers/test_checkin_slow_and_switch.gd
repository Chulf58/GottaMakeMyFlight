class_name TestCheckinSlowAndSwitch
extends GdUnitTestSuite
## Slow/troublesome check-in passengers (~10-12%, 3x-4x duration, SLOW_CHECKIN
## thought) and dynamic check-in queue switching (>= 40-tick ETA margin,
## direct transfer for TO_CHECKIN and non-front CHECKIN_QUEUE passengers).

var _worlds: Array[PassengerTestWorld] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for w in _worlds:
		w.free_all()
	_worlds.clear()


func _two_desk_world(seed_val := 1) -> Dictionary:
	var grid := PassengerTestWorld.floored(Vector2i(14, 22))
	var desk_a := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(3, 1), 0)
	var desk_b := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(9, 1), 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(6, 15), 0)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 21), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(4000, 5000), seed_val)
	_worlds.append(world)
	return {"world": world, "a": desk_a, "b": desk_b}


func _spawn_calm(world: PassengerTestWorld, at: Vector2i, stage: Passenger.Stage) -> Passenger:
	var p := HoldLineKit.passenger(world, at, stage, 0)
	p.hunger = 0
	p.late = false
	return p


func _spawn_with_slow(world: PassengerTestWorld, want_slow: bool) -> Passenger:
	for _i in 60:
		var p := _spawn_calm(world, Vector2i(6, 20), Passenger.Stage.SPAWNED)
		var slow := PassengerStations.slow_checkin_multiplier(p.id) > 1
		if slow == want_slow:
			return p
		world.sim._finish(p, true)
	return null


func test_slow_checkin_rate_duration_staff_scaling_and_thought() -> void:
	var slow_count := 0
	var mults := {}
	var reasons := {}
	for pid in range(1, 1001):
		var mult := PassengerStations.slow_checkin_multiplier(pid)
		if mult > 1:
			slow_count += 1
			mults[mult] = true
			reasons[PassengerStations.slow_checkin_reason(pid)] = true
		else:
			assert_int(mult).is_equal(1)
	print("slow rate %d/1000 mults=%s reasons=%s" % [slow_count, mults.keys(), reasons.keys()])
	assert_int(slow_count).is_between(90, 130)
	assert_bool(mults.has(3) and mults.has(4)).is_true()
	assert_int(reasons.size()).is_equal(PassengerThoughts.SLOW_CHECKIN_THOUGHTS.size())

	var setup := _two_desk_world(7)
	var world: PassengerTestWorld = setup["world"]
	var desk_a: int = setup["a"]
	var p := _spawn_with_slow(world, true)
	assert_object(p).is_not_null()
	var mult := PassengerStations.slow_checkin_multiplier(p.id)
	p.station = desk_a
	p.stage = Passenger.Stage.TO_CHECKIN
	p.at = world.sim.layout.lanes[desk_a][0]
	PassengerStations.join(world.sim, p)
	world.step()
	assert_int(p.stage).is_equal(Passenger.Stage.CHECKIN)
	assert_int(p.service_end - world.clock.tick).is_equal(PassengerSim.CHECKIN_TICKS * mult)
	var entries := PassengerThoughts.entries(p)
	assert_int(entries.size()).is_equal(1)
	assert_int(int(entries[0]["kind"])).is_equal(PassengerThoughts.Kind.SLOW_CHECKIN)
	assert_bool(bool(entries[0]["positive"])).is_false()
	assert_int(int(entries[0]["facility"])).is_equal(desk_a)
	assert_array(PassengerThoughts.SLOW_CHECKIN_THOUGHTS).contains([String(entries[0]["text"])])

	# Staff speed (level 3 = 1.30x) scales the slow check-in duration.
	var officer := world.staff.get_member(world.staff.staff_at(desk_a))
	officer.level = 3
	p.stage = Passenger.Stage.MADE
	world.sim._queue(desk_a)["serving"] = 0
	(world.sim._queue(desk_a)["lane"] as Array).clear()
	var p2 := _spawn_with_slow(world, true)
	assert_object(p2).is_not_null()
	var mult2 := PassengerStations.slow_checkin_multiplier(p2.id)
	var expected_l3 := maxi(1, roundi(float(PassengerSim.CHECKIN_TICKS) / 1.30)) * mult2
	p2.station = desk_a
	p2.stage = Passenger.Stage.TO_CHECKIN
	p2.at = world.sim.layout.lanes[desk_a][0]
	PassengerStations.join(world.sim, p2)
	world.step()
	assert_int(p2.stage).is_equal(Passenger.Stage.CHECKIN)
	assert_int(p2.service_end - world.clock.tick).is_equal(expected_l3)


func test_queued_passenger_behind_slow_front_switches_directly_to_empty_desk() -> void:
	var setup := _two_desk_world(11)
	var world: PassengerTestWorld = setup["world"]
	var desk_a: int = setup["a"]
	var desk_b: int = setup["b"]

	var front := HoldLineKit.member(world, desk_a)
	front.service_end = world.clock.tick + 240
	var behind := HoldLineKit.member(world, desk_a)
	var joined_tick := behind.stage_tick
	# Also test a passenger in holding (stuck == QUEUE_FULL) leaving directly without QUEUE_FULL.
	var fillers: Array[Passenger] = []
	for _i in 5:
		fillers.append(HoldLineKit.member(world, desk_a))
	var holder: Passenger = fillers.back()
	assert_int(holder.stuck).is_equal(Passenger.Stuck.QUEUE_FULL)

	var switched_behind := false
	var saw_queue_full_while_walking := false
	for _i in 40:
		world.step()
		if behind.stage == Passenger.Stage.TO_CHECKIN and behind.station == desk_b:
			switched_behind = true
			assert_int(behind.stage_tick).is_equal(joined_tick)
			if behind.stuck == Passenger.Stuck.QUEUE_FULL:
				saw_queue_full_while_walking = true
			break
	print("behind stage=%s station=%d stuck=%s" % [behind.stage, behind.station, behind.stuck])
	assert_bool(switched_behind).is_true()
	assert_bool(saw_queue_full_while_walking).is_false()
	# Serving front never abandons its desk.
	assert_int(front.stage).is_equal(Passenger.Stage.CHECKIN)
	assert_int(front.station).is_equal(desk_a)
	assert_array(world.sim.queue_of(desk_a)).not_contains([behind.id])

	# Finish walking to desk_b and join/check in there.
	for _i in 150:
		world.step()
		if behind.stage >= Passenger.Stage.CHECKIN and behind.station == desk_b:
			break
	var at_desk_b := (
		behind.stage == Passenger.Stage.CHECKIN_QUEUE or behind.stage == Passenger.Stage.CHECKIN
	)
	assert_bool(at_desk_b).is_true()
	assert_int(behind.station).is_equal(desk_b)


func test_walking_passenger_switches_to_faster_empty_desk() -> void:
	var setup := _two_desk_world(19)
	var world: PassengerTestWorld = setup["world"]
	var desk_a: int = setup["a"]
	var desk_b: int = setup["b"]

	# Occupy desk_a with a slow passenger so desk_a ETA >> desk_b ETA.
	var front := HoldLineKit.member(world, desk_a)
	front.service_end = world.clock.tick + 240

	var walker := _spawn_calm(world, Vector2i(6, 18), Passenger.Stage.TO_CHECKIN)
	walker.station = desk_a
	world.sim._incoming[desk_a] = world.sim._incoming.get(desk_a, 0) + 1
	var line_a := world.sim.layout.line_of(desk_a)
	walker.set_path(
		StationQueue.set_off(
			world.grid, world.sim._queue(desk_a), line_a, world.sim._by_id, walker.at, 1
		)
	)
	var initial_tick := walker.stage_tick

	var switched := false
	for _i in 20:
		world.step()
		if walker.station == desk_b:
			switched = true
			break
	print(
		(
			"walker station=%d incoming_a=%d incoming_b=%d"
			% [
				walker.station,
				world.sim._incoming.get(desk_a, 0),
				world.sim._incoming.get(desk_b, 0),
			]
		)
	)
	assert_bool(switched).is_true()
	assert_int(walker.stage).is_equal(Passenger.Stage.TO_CHECKIN)
	assert_int(walker.stage_tick).is_equal(initial_tick)
	assert_int(world.sim._incoming.get(desk_a, 0)).is_equal(0)
	assert_int(world.sim._incoming.get(desk_b, 0)).is_equal(1)


func test_hysteresis_prevents_ping_pong_below_margin() -> void:
	var setup := _two_desk_world(23)
	var world: PassengerTestWorld = setup["world"]
	var desk_a: int = setup["a"]
	var desk_b: int = setup["b"]

	# desk_a has 25 ticks left on front; behind has wait_ticks = 25 + 80 = 105.
	# desk_b is empty, ~6 cells walk (~21 ticks) + 80 = ~101 -> margin < 40, no switch!
	var front := HoldLineKit.member(world, desk_a)
	front.service_end = world.clock.tick + 25
	var behind := HoldLineKit.member(world, desk_a)

	var stations_seen: Array[int] = []
	for _i in 22:
		world.step()
		stations_seen.append(behind.station)
		assert_int(behind.station).is_equal(desk_a)
	print("hysteresis stations_seen=%s" % [stations_seen])
	assert_int(behind.stage).is_equal(Passenger.Stage.CHECKIN_QUEUE)


func test_save_load_roundtrip_mid_slow_checkin_and_mid_switch() -> void:
	var setup := _two_desk_world(31)
	var world: PassengerTestWorld = setup["world"]
	var desk_a: int = setup["a"]
	var desk_b: int = setup["b"]

	# Put a real slow passenger into CHECKIN at desk_a.
	var slow := _spawn_with_slow(world, true)
	assert_object(slow).is_not_null()
	slow.station = desk_a
	slow.stage = Passenger.Stage.TO_CHECKIN
	slow.at = world.sim.layout.lanes[desk_a][0]
	PassengerStations.join(world.sim, slow)
	world.step()
	assert_int(slow.stage).is_equal(Passenger.Stage.CHECKIN)

	# Put a queued passenger behind slow at desk_a and let it switch mid-walk toward desk_b.
	var switcher := HoldLineKit.member(world, desk_a)
	for _i in 25:
		world.step()
		if switcher.stage == Passenger.Stage.TO_CHECKIN and switcher.station == desk_b:
			break
	assert_int(switcher.station).is_equal(desk_b)
	assert_int(switcher.stage).is_equal(Passenger.Stage.TO_CHECKIN)

	var snap: Dictionary = JSON.parse_string(JSON.stringify(world.sim.to_snapshot()))
	var clone := _two_desk_world(31)
	var clone_world: PassengerTestWorld = clone["world"]
	assert_bool(clone_world.sim.from_snapshot(snap)).is_true()

	var loaded_slow := clone_world.passenger(slow.id)
	var loaded_switcher := clone_world.passenger(switcher.id)
	assert_int(loaded_slow.service_end).is_equal(slow.service_end)
	assert_int(PassengerThoughts.count(loaded_slow)).is_equal(1)
	assert_int(int(PassengerThoughts.entries(loaded_slow)[0]["kind"])).is_equal(
		PassengerThoughts.Kind.SLOW_CHECKIN
	)
	assert_int(loaded_switcher.station).is_equal(desk_b)
	assert_int(loaded_switcher.stage).is_equal(Passenger.Stage.TO_CHECKIN)

	# Run both worlds to completion of slow check-in and switcher arrival at desk_b.
	for _i in 350:
		world.step()
		clone_world.step()
	assert_int(loaded_slow.service_end).is_equal(slow.service_end)
	assert_int(loaded_switcher.stage).is_equal(switcher.stage)
	assert_int(loaded_switcher.station).is_equal(switcher.station)


func test_holding_passenger_with_queue_full_switches_directly_to_empty_desk() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 22))
	var desk_a := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(3, 1), 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(6, 15), 0)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 21), 2)
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 0), 0)
	var world := PassengerTestWorld.make(grid, PassengerTestWorld.starts_with(4000, 5000), 17)
	_worlds.append(world)

	var front := HoldLineKit.member(world, desk_a)
	front.service_end = world.clock.tick + 240
	for _i in 5:
		HoldLineKit.member(world, desk_a)
	var holder := HoldLineKit.member(world, desk_a)
	var holder_joined_tick := holder.stage_tick
	assert_int(holder.stuck).is_equal(Passenger.Stuck.QUEUE_FULL)
	assert_array(world.sim.holding_of(desk_a)).contains([holder.id])

	# Advance until the next tick matches holder's switch-check slot so lane members do not preempt.
	for _i in PassengerStations.SWITCH_CHECK_TICKS:
		if (
			posmod(world.clock.tick + 1, PassengerStations.SWITCH_CHECK_TICKS)
			== posmod(holder.id, PassengerStations.SWITCH_CHECK_TICKS)
		):
			break
		world.step()
	front.service_end = world.clock.tick + 240

	var desk_b := PassengerTestWorld.place(world.grid, &"checkin_desk", Vector2i(9, 1), 0)
	StaffTestKit.staff_all(world.staff)
	world.step()

	assert_int(holder.stage).is_equal(Passenger.Stage.TO_CHECKIN)
	assert_int(holder.station).is_equal(desk_b)
	assert_int(holder.stuck).is_equal(Passenger.Stuck.NONE)
	assert_int(holder.stage_tick).is_equal(holder_joined_tick)
	assert_array(world.sim.holding_of(desk_a)).not_contains([holder.id])


func test_slow_checkin_thought_validation_sound_and_fill() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(8, 8))
	var cell := Vector2i(3, 3)
	assert_bool(PassengerThoughts.sound(PassengerThoughts.Kind.SLOW_CHECKIN, 1, 0)).is_true()
	assert_bool(PassengerThoughts.sound(PassengerThoughts.Kind.SLOW_CHECKIN, 0, 0)).is_false()
	assert_bool(PassengerThoughts.sound(PassengerThoughts.Kind.SLOW_CHECKIN, -1, 0)).is_false()
	assert_bool(PassengerThoughts.sound(PassengerThoughts.Kind.SLOW_CHECKIN, 1, -1)).is_false()
	(
		assert_bool(
			PassengerThoughts.sound(
				PassengerThoughts.Kind.SLOW_CHECKIN,
				1,
				PassengerThoughts.SLOW_CHECKIN_THOUGHTS.size()
			)
		)
		. is_false()
	)

	var marks: Array[int] = []
	marks.resize(PassengerThoughts.MARK_COUNT)
	marks.fill(PassengerThoughts.NO_MARK)
	var p := Passenger.new()
	var good := [PassengerThoughts.Kind.SLOW_CHECKIN, 10, cell.x, cell.y, 1, 2]
	assert_bool(PassengerThoughts.fill(p, good, marks, grid)).is_true()
	assert_int(PassengerThoughts.count(p)).is_equal(1)

	var p_bad_fac := Passenger.new()
	var bad_fac := [PassengerThoughts.Kind.SLOW_CHECKIN, 10, cell.x, cell.y, 0, 0]
	assert_bool(PassengerThoughts.fill(p_bad_fac, bad_fac, marks, grid)).is_false()

	var p_bad_val := Passenger.new()
	var bad_val := [PassengerThoughts.Kind.SLOW_CHECKIN, 10, cell.x, cell.y, 1, 99]
	assert_bool(PassengerThoughts.fill(p_bad_val, bad_val, marks, grid)).is_false()
