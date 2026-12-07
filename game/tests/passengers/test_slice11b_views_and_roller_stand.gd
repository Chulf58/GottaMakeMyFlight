class_name TestSlice11bViewsAndRollerStand
extends GdUnitTestSuite

var _worlds: Array[PassengerTestWorld] = []
var _views: Array[PassengerViews] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for v in _views:
		v.free()
	_views.clear()
	for w in _worlds:
		w.free_all()
	_worlds.clear()


func test_chase_lane_skips_stationary_and_resets_non_corridor_while_computing_corridor() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(14, 7))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 3), 0)
	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	_views.append(views)

	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.stage = Passenger.Stage.TO_GATE
	var path: Array[Vector2i] = []
	for x in range(2, 12):
		path.append(Vector2i(x, 3))
	p.at = path[4]
	p.set_path(path)
	p.path_index = 4
	p.seg_mm = 200
	p.apron = []
	p.apron_mm = 0

	views.sync()
	var corridor := views.corridor_offset(p.id)
	assert_vector(corridor).is_equal_approx(
		CorridorLane.target_offset(w.sim, p), Vector3.ONE * 1e-5
	)
	assert_float(corridor.length()).is_greater(0.1)

	# Non-corridor stationary stage clears lane offset to zero and skips CorridorLane.
	p.stage = Passenger.Stage.CHECKIN_QUEUE
	p.clear_path()
	views.sync()
	assert_vector(views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
	assert_bool(views._lanes.has(p.id)).is_false()

	# Stationary stage remains skipped on subsequent ticks.
	p.stage = Passenger.Stage.SEATED
	views.sync()
	assert_vector(views.corridor_offset(p.id)).is_equal(Vector3.ZERO)
	assert_bool(views._lanes.has(p.id)).is_false()


func test_carry_on_props_cell_cache_matches_security_looks_and_pull_side_across_transitions(
) -> void:
	var grid := PassengerTestWorld.floored(Vector2i(16, 9))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 4), 0)
	# Build a narrow corridor at (7, 4) (north & south walls) and a doorway partition at x=11.
	var edits: Array[BuildEdit] = [
		BuildEdit.place_wall(Vector2i(7, 4), BuildGrid.Side.NORTH),
		BuildEdit.place_wall(Vector2i(7, 4), BuildGrid.Side.SOUTH),
		BuildEdit.place_wall(Vector2i(11, 3), BuildGrid.Side.WEST),
		BuildEdit.place_wall(Vector2i(11, 4), BuildGrid.Side.WEST),
		BuildEdit.place_wall(Vector2i(11, 5), BuildGrid.Side.WEST),
		BuildEdit.place_wall(Vector2i(11, 4), BuildGrid.Side.WEST, BuildGrid.WallKind.DOOR),
	]
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()

	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	_views.append(views)

	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	while SecurityLooks.bag_kind(p, 0) != SecurityLooks.Kind.ROLLER:
		p.carry_on = 0
		p = w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.carry_on = 1
	p.late = false
	p.stage = Passenger.Stage.TO_GATE
	var path: Array[Vector2i] = []
	for x in range(1, 14):
		path.append(Vector2i(x, 4))
	p.at = path[1]
	p.set_path(path)
	p.path_index = 1
	p.seg_mm = 100
	p.apron = []
	p.apron_mm = 0

	var props := views.carry_on_props()
	views.snap()
	var held: Dictionary = props._held.get(p.id, {})
	assert_bool(held.is_empty()).is_false()
	assert_bool(bool(held.get("front", true))).is_false()

	# Mid-cell step in open space keeps cached cell answers matching SecurityLooks.
	p.seg_mm = 500
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_equal(SecurityLooks.carry_front(w.sim, p))
	assert_int(int(props._held[p.id]["hands"][0])).is_equal(SecurityLooks.hand_of(w.sim, p, 0))

	# Stepping onto (6, 4) before narrow (7, 4) invalidates cell cache via p.at / path_index.
	p.at = path[5]
	p.path_index = 5
	p.seg_mm = 200
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_true()
	assert_bool(bool(props._held[p.id]["front"])).is_equal(SecurityLooks.carry_front(w.sim, p))

	# Stepping past narrow cell to (8, 4) clears front carry, then approaching door (11, 4) tucks.
	p.at = path[7]
	p.path_index = 7
	p.seg_mm = 200
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_false()

	p.at = path[9]
	p.path_index = 9
	p.seg_mm = 600
	w.clock.tick += 1
	views.sync()
	var bag_rec: Dictionary = props._held[p.id]["bags"][0]
	assert_bool(bool(bag_rec.get("tuck_on", false))).is_true()

	# Mid-cell p.set_path() reroute into a narrow corridor updates front carry immediately.
	var reroute: Array[Vector2i] = [
		path[7], Vector2i(7, 4), Vector2i(6, 4), Vector2i(5, 4), Vector2i(4, 4)
	]
	p.at = reroute[0]
	p.set_path(reroute)
	p.path_index = 0
	p.seg_mm = 200
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_true()

	# Route/wall edit on current cell invalidates cell cache via route_version().
	p.at = path[9]
	p.set_path(path)
	p.path_index = 9
	p.seg_mm = 600
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_false()
	(
		assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(10, 4), BuildGrid.Side.NORTH)).ok)
		. is_true()
	)
	(
		assert_bool(grid.apply(BuildEdit.place_wall(Vector2i(10, 4), BuildGrid.Side.SOUTH)).ok)
		. is_true()
	)
	w.clock.tick += 1
	views.sync()
	assert_bool(bool(props._held[p.id]["front"])).is_true()


func test_carry_on_props_fast_held_misses_when_moving_or_file_hold_starts() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(12, 9))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(0, 4), 0)
	var exit_id := PassengerTestWorld.place(grid, &"exit_door", Vector2i(11, 4), 0)
	var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(w)
	var views := PassengerTestWorld.views()
	views.clock = w.clock
	views.sim = w.sim
	add_child(views)
	_views.append(views)

	var p := w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	while SecurityLooks.bag_kind(p, 0) != SecurityLooks.Kind.ROLLER:
		p.carry_on = 0
		p = w.passenger(w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.carry_on = 1
	p.late = false
	p.stage = Passenger.Stage.STANDING
	p.at = Vector2i(5, 4)
	p.clear_path()
	p.apron = []
	p.apron_mm = 0

	var props := views.carry_on_props()
	views.snap()
	var body := views.node_for(p.id)
	views.draw()
	props._on_pose(body)
	for _i in 24:
		w.clock.tick += 1
		views.sync()
		views.draw()
		props._on_pose(body)
	var held: Dictionary = props._held.get(p.id, {})
	assert_bool(bool(held.get("_sync_busy", true))).is_false()

	# Gaining a path at unchanged stage and tick_position must not hit fast_held.
	var seq_before := int(held.get("_sync_seq", 0))
	var exit_path: Array[Vector2i] = [Vector2i(5, 4), Vector2i(6, 4), Vector2i(7, 4)]
	p.set_path(exit_path)
	p.path_index = 0
	w.clock.tick += 1
	views.sync()
	assert_int(int(props._held[p.id].get("_sync_seq", 0))).is_greater(seq_before)
	assert_bool(bool(props._held[p.id].get("_sync_busy", false))).is_true()

	# Joining an exit door file with TO_EXIT keeps fast_held bypassed without errors.
	var seq_file := int(props._held[p.id].get("_sync_seq", 0))
	p.stage = Passenger.Stage.TO_EXIT
	p.exit_object = exit_id
	w.sim.files.join_door(w.sim, p)
	w.clock.tick += 1
	views.sync()
	assert_int(int(props._held[p.id].get("_sync_seq", 0))).is_greater(seq_file)
	assert_bool(bool(props._held[p.id].get("_sync_busy", false))).is_true()


func test_roller_park_queued_stand_keeps_lead_is_zero() -> void:
	var bag := {
		"kind": SecurityLooks.Kind.ROLLER,
		"home": SecurityLooks.Home.HAND * 4,
		"place": SecurityLooks.Home.HAND * 4,
		"was": SecurityLooks.Home.HAND * 4,
		"carry": SecurityLooks.Carry.PULL,
		"carry_from": SecurityLooks.Carry.PULL,
		"from_holder": 0,
		"led": true,
		"park": true,
		"queue": true,
		"since": 0.0,
		"ticks": RollerPark.QUEUE_STAND_TICKS + RollerPark.QUEUE_AHEAD_TICKS,
		"park_frame": Transform3D.IDENTITY,
		"queue_frame": [0.0, Transform3D.IDENTITY],
	}
	var body := {"bar_z": 0.3, "scale": 1.0, "look": 0}
	var plan := RollerPark.plan(
		bag,
		0.5,
		Transform3D.IDENTITY,
		Transform3D.IDENTITY,
		Transform3D.IDENTITY,
		{"hand": 0},
		body
	)
	assert_float(float((plan["keeps"] as Array)[0])).is_equal(0.0)
	assert_float(float((plan["keeps"] as Array)[1])).is_equal(0.0)
