class_name TestBridgeBoardingWalk
extends GdUnitTestSuite
## Passengers board through the nose-loader jet bridge (board 927ed9e0;
## decisions bridge-boarding-sim-route-chosen-at-departure-from-the-fligh,
## jet-bridge-walk-length-counts-toward-boarding-time-lateness and 459cdd22).
## A walker of a flight drawn with 05 to 07 walks the door cell's centre and
## then JetBridgePose's walk, up the stair and through the cab, never on the
## open apron; planes 03 and 04 walkers leave by the apron door; the walk is
## measured in 3D, so the stair costs its climb and the files hold their gap
## along it; a wall edit leaves a bridge walker alone; the doors still close
## on one left on the bridge; and the drawn bridge docks from the same flight
## model the walk is chosen from.
##
## The terminal is test_passenger_gate_exits.gd's: two north exits 44 m apart
## with a gate desk each, the real ApronStand giving each its stand. Contract
## C05 (Nordic Wing, model 05) and C04 (Meridian Air, model 04) fly medium
## planes; the one-off flight flies the starter's small plane, model 03.

const Kit := preload("res://tests/airside/airside_props_kit.gd")
const SITE := preload("res://build/terminal_site.tres")
## Side land west of the first site: grid cells shift this far east.
const SIDE_LAND := Vector2i(85, 0)
const EXIT_A := Vector2i(20, 112) + SIDE_LAND
const EXIT_B := Vector2i(64, 112) + SIDE_LAND
const ENTRANCE := Vector2i(24, 125) + SIDE_LAND
const MODEL_03 := "tp_plane_03a"
const MODEL_04 := "tp_plane_04a"
const MODEL_05 := "tp_plane_05a"
const DOCKING: Array[String] = ["tp_plane_05a", "tp_plane_06a", "tp_plane_07a"]
const ONE_OFF_LATER_MIN := 600
const ONE_OFF_03 := "ONE_OFF_03"
const ONE_OFF_03_MIN := 900
## Sampling step along a walk, in metres, and how high above the ground a
## sample must be to count as off the apron.
const SAMPLE_M := 0.25
const RAISED_M := 0.3
## A standing passenger's slab along the plane either side of its point, and
## its head height, in metres, for the fuselage clearance check.
const BODY_SLAB_M := 0.3
const HEAD_M := 1.9

var _world: PassengerTestWorld
var _gates: GateDesks
var _apron: ApronStand
var _flights := {}


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	var floor: Array[BuildEdit] = []
	for y in range(112, 126):
		for x in range(18 + SIDE_LAND.x, 67 + SIDE_LAND.x):
			floor.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor)
	PassengerTestWorld.place(grid, &"entrance_door", ENTRANCE, 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(23, 121) + SIDE_LAND, 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(24, 116) + SIDE_LAND, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_A, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_B, 0)
	EnclosureKit.close_floor(grid)
	var starts := FlightSim.schedule_starts(ONE_OFF_LATER_MIN * GameCalendar.TICKS_PER_MINUTE)
	_world = PassengerTestWorld.make(grid, starts)
	_world.sim.site = SITE
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(grid, _world.flights)
	PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_A + Vector2i(-1, 2), 0)
	PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_B + Vector2i(-1, 2), 0)
	_apron = auto_free(ApronStand.new()) as ApronStand
	_apron.passengers = _world.sim
	_apron.bind(grid, SITE, _world.flights, _gates)
	_world.flights.open_airport()
	_flights = {}
	_flights[MODEL_05] = _contract("C05", "Nordic Wing", 0)
	_flights[MODEL_04] = _contract("C04", "Meridian Air", 30)
	# A one-off flight (the starter's plane 03) at the 05's gate, long after.
	var later := FlightSim.schedule_starts(ONE_OFF_03_MIN * GameCalendar.TICKS_PER_MINUTE)
	var gate := _world.flights.flight_gate(_flights[MODEL_05])
	assert_bool(_world.flights.add_flight(ONE_OFF_03, later, gate)).is_true()
	_flights[MODEL_03] = ONE_OFF_03
	for model: String in _flights:
		assert_str(PlaneClasses.flight_model(_world.flights, _flights[model])).is_equal(model)


func after_test() -> void:
	_world.free_all()
	_world = null


func test_a_docking_models_walk_is_the_door_cell_then_the_bridge_and_never_the_apron() -> void:
	var exit := _exit_of(MODEL_05)
	var stand := _world.sim.layout.stand_of(_world.grid, exit)
	var centre := _world.grid.cell_to_world(_world.sim.layout.door_cell(_world.grid, exit))
	var ground_walk := OutsideWalks.departure(_world.sim, exit)
	for model in DOCKING:
		var walk := OutsideWalks.departure(_world.sim, exit, model)
		var pose := JetBridgePose.pose_for(stand, model, true, JetBridgePose.ground_y(stand))
		var want: Array[Vector3] = [centre]
		want.append_array(Array(pose["walk"]))
		var on_apron := _on_apron(walk, stand, pose["pose"])
		print(
			(
				(
					"%s: docks_at %s, walk %s; sill %s vs ground walk's outer edge %s; %d of %d samples"
					+ " on the apron"
				)
				% [
					model,
					OutsideWalks.docks_at(_world.sim, exit, model),
					walk,
					walk[1],
					ground_walk[1],
					on_apron.x,
					on_apron.y
				]
			)
		)
		assert_bool(OutsideWalks.docks_at(_world.sim, exit, model)).is_true()
		assert_bool(pose["docked"]).is_true()
		assert_array(walk).is_equal(want)
		assert_int(walk.size()).is_equal(1 + JetBridgePose.WALK.size())
		# The stitch: the sill is the ground walk's outer-edge point on x and z.
		assert_float(walk[1].x).is_equal_approx(ground_walk[1].x, 0.0001)
		assert_float(walk[1].z).is_equal_approx(ground_walk[1].z, 0.0001)
		assert_int(on_apron.y).is_greater(20)
		assert_int(on_apron.x).is_equal(0)
	# The control: the ground walk the bridge replaces is out on the apron.
	var ground_on := _on_apron(ground_walk, stand, _pose_of(MODEL_05)["pose"])
	print("ground walk %s: %d of %d samples on the apron" % [ground_walk, ground_on.x, ground_on.y])
	assert_int(ground_on.x).is_greater(10)


func test_a_plane_03_passenger_leaves_by_the_apron_door() -> void:
	var docking := OutsideWalks.departure(_world.sim, _exit_of(MODEL_05), MODEL_05)
	for model: String in [MODEL_03, MODEL_04]:
		var exit := _exit_of(model)
		var stand := _world.sim.layout.stand_of(_world.grid, exit)
		var pose := JetBridgePose.pose_for(stand, model, false, JetBridgePose.ground_y(stand))
		var apron_door: Vector3 = pose["mounts"][&"Mount_ApronDoor"]
		var p := _stepped_out(model)
		print(
			(
				(
					"%s walk %s, apron door %s, plane door %s; docks_at %s; 05 walk nearest the"
					+ " apron door %.3f m"
				)
				% [
					model,
					p.apron,
					apron_door,
					pose["door"],
					OutsideWalks.docks_at(_world.sim, exit, model),
					_nearest(docking, _pose_of(MODEL_05)["mounts"][&"Mount_ApronDoor"])
				]
			)
		)
		assert_bool(OutsideWalks.docks_at(_world.sim, exit, model)).is_false()
		assert_int(p.apron.size()).is_equal(6)
		assert_vector(p.apron[1]).is_equal(pose["mounts"][&"Mount_ExitSill"])
		assert_vector(p.apron[2]).is_equal(apron_door)
		var forward := StandPlacement.turn(stand, Vector3(0.0, 0.0, 1.0))
		var out: Vector3 = (
			pose["door"]
			+ (pose["normal"] as Vector3) * JetBridgePose.APRON_END_OUT_M
			- forward * JetBridgePose.APRON_END_AFT_M
		)
		assert_vector(p.apron[5]).is_equal(Vector3(out.x, JetBridgePose.ground_y(stand), out.z))
	# The control: a docking walk does not pass the apron door.
	assert_float(_nearest(docking, _pose_of(MODEL_05)["mounts"][&"Mount_ApronDoor"])).is_greater(
		0.5
	)


func test_apron_segments_are_measured_in_3d_and_the_stair_costs_its_climb() -> void:
	var step := Passenger.new()
	step.apron.assign([Vector3.ZERO, Vector3(0.0, 3.0, 4.0)])
	var flat := Passenger.new()
	flat.apron.assign([Vector3.ZERO, Vector3(0.0, 0.0, 4.0)])
	var p := _stepped_out(MODEL_05)
	# Point 2 is the stair foot and point 3 the stair top.
	var stair := p.apron_segment_mm(3)
	var foot := p.apron[2]
	var top := p.apron[3]
	var on_ground := roundi(Vector2(foot.x, foot.z).distance_to(Vector2(top.x, top.z)) * 1000.0)
	print(
		(
			(
				"climb 3 m over 4 m: %d mm, flat 4 m: %d mm; stair %s -> %s: %d mm, %d mm on the"
				+ " ground; walk %d mm"
			)
			% [
				step.apron_segment_mm(1),
				flat.apron_segment_mm(1),
				foot,
				top,
				stair,
				on_ground,
				p.apron_total_mm(),
			]
		)
	)
	assert_int(step.apron_segment_mm(1)).is_equal(5000)
	assert_int(flat.apron_segment_mm(1)).is_equal(4000)
	assert_int(stair).is_equal(roundi(foot.distance_to(top) * 1000.0))
	assert_int(stair - on_ground).is_greater(200)
	# The files and the forecast price the same 3D walk.
	var own := JourneyForecast.own_times(_world.sim, p, 0, true)
	assert_int(own["plane_tick"]).is_equal(JourneyForecast.walk_ticks(p.apron_total_mm()))
	var apron := _world.sim.files.apron_of(_world.sim, p.exit_object, p)
	assert_int(apron["mm"]).is_equal(p.apron_total_mm())
	assert_that(apron["plane"]).is_equal(BoardingFiles.plane_key(p.apron.back()))


## Two walkers on the stair: the one behind is held GAP_MM back along the 3D
## walk, although on the ground they stand closer than that.
func test_the_apron_file_holds_its_gap_along_the_3d_stair() -> void:
	var lead := _stepped_out(MODEL_05)
	var mid_stair := (
		lead.apron_segment_mm(1) + lead.apron_segment_mm(2) + lead.apron_segment_mm(3) / 2
	)
	lead.apron_mm = mid_stair
	var next := _world.passenger(_world.sim.spawn_now(_flights[MODEL_05]))
	next.stage = Passenger.Stage.TO_EXIT
	next.exit_object = lead.exit_object
	next.at = _world.sim.layout.door_cell(_world.grid, lead.exit_object)
	assert_bool(_world.sim.files.join_plane(_world.sim, next)).is_true()
	next.apron = lead.apron.duplicate()
	next.stage = Passenger.Stage.APRON
	var free_mm := 100
	next.apron_mm = mid_stair - BoardingFiles.GAP_MM - free_mm
	var room := _world.sim.files.allowed(_world.sim, next, 1000)
	next.apron_mm = mid_stair - BoardingFiles.GAP_MM
	var held := _world.sim.files.allowed(_world.sim, next, 1000)
	var a := lead.apron_position()
	var b := next.apron_position()
	var flat := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
	print(
		(
			(
				"lead at %s, next at %s: %.3f m apart, %.3f m on the ground; room %d mm with %d free,"
				+ " %d mm at the gap"
			)
			% [a, b, a.distance_to(b), flat, room, free_mm, held]
		)
	)
	assert_array(_world.sim.files.plane_file_of(next.id)).is_equal([lead.id, next.id])
	assert_int(room).is_equal(free_mm)
	assert_int(held).is_equal(0)
	assert_float(a.y - b.y).is_greater(0.1)
	assert_float(a.distance_to(b)).is_equal_approx(BoardingFiles.GAP_MM / 1000.0, 0.002)
	assert_float(flat).is_less(BoardingFiles.GAP_MM / 1000.0 - 0.02)


## Floor laid across the apron under the bridge: a walker on the 03's walk
## out of the apron door cannot go on, while one in the bridge walks on
## untouched and makes its flight.
func test_a_build_edit_leaves_a_bridge_walker_untouched() -> void:
	var bridge := _stepped_out(MODEL_05)
	bridge.apron_mm = 3000
	var on_foot := _stepped_out(MODEL_03)
	on_foot.apron_mm = 1500
	var walk := bridge.apron.duplicate()
	var foot_walk := on_foot.apron.duplicate()
	var row: Array[BuildEdit] = []
	for x in SITE.grid_size.x:
		row.append(BuildEdit.paint_floor(Vector2i(x, EXIT_A.y - 4), BuildGrid.FLOOR_TILE, 1))
	var searched := OutsideWalks.fields_searched
	_world.grid.apply_batch(row)
	print(
		(
			(
				"bridge walker %s at %d mm, stuck %s; on-foot walker stuck %s, walk %s -> %s; fields"
				+ " searched %d"
			)
			% [
				bridge.apron,
				bridge.apron_mm,
				Passenger.Stuck.keys()[bridge.stuck],
				Passenger.Stuck.keys()[on_foot.stuck],
				foot_walk,
				on_foot.apron,
				OutsideWalks.fields_searched - searched
			]
		)
	)
	assert_array(bridge.apron).is_equal(walk)
	assert_int(bridge.apron_mm).is_equal(3000)
	assert_int(bridge.stuck).is_equal(Passenger.Stuck.NONE)
	# The control: the same edit stops the walker out on the apron.
	assert_int(on_foot.stuck).is_equal(Passenger.Stuck.NO_ROUTE)
	assert_int(OutsideWalks.fields_searched - searched).is_greater(0)
	var ticks := 0
	while bridge.stage == Passenger.Stage.APRON and ticks < 400:
		_world.step()
		ticks += 1
	print("bridge walker %s after %d ticks" % [Passenger.Stage.keys()[bridge.stage], ticks])
	assert_int(bridge.stage).is_equal(Passenger.Stage.MADE)


func test_a_walker_on_the_bridge_gets_doors_closed_grace_and_misses_at_pushback() -> void:
	var flight: String = _flights[MODEL_05]
	var doors := _world.flights.doors_close_tick(flight)
	var pushback := _world.flights.state_start(flight, FlightSim.State.PUSHBACK)
	_world.run_to(doors - 400)
	var early := _put_on_walk(MODEL_05)
	_world.run_to(doors - 20)
	var late := _put_on_walk(MODEL_05)
	var total := late.apron_total_mm()
	_world.run_to(doors - 1)
	var at := late.apron_position()
	var walked := late.apron_mm
	_world.run_to(doors + 2)
	assert_int(early.stage).is_equal(Passenger.Stage.MADE)
	assert_int(late.stage).is_equal(Passenger.Stage.APRON)
	assert_int(walked).is_greater(0)
	assert_int(walked).is_less(total)
	assert_float(at.y - SITE.ground_height).is_greater(RAISED_M)
	_world.run_to(pushback - 10)
	var too_late := _put_on_walk(MODEL_05)
	_world.run_to(pushback + 2)
	assert_int(late.stage).is_equal(Passenger.Stage.MADE)
	assert_int(too_late.stage).is_equal(Passenger.Stage.MISSED)


## The drawn bridge docks from the flight model the walk is chosen from: its
## walk mounts are the sim's walk points, and reports of planes 03 and 04 fold
## it, with their walks leaving by its drawn apron door.
func test_the_drawn_bridge_docks_from_the_flight_model_the_walk_uses() -> void:
	var exit := _exit_of(MODEL_05)
	var stand := _world.sim.layout.stand_of(_world.grid, exit)
	var airside: Airside = auto_free(Kit.airside_from_main())
	add_child(airside)
	assert_bool(airside.set_gate_stands({"A": stand})).is_true()
	var entry: Dictionary = airside.props.bridges["A"]
	var node: Node3D = entry["node"]
	airside.props.dock_plane(1, "A", MODEL_05)
	var walk := OutsideWalks.departure(_world.sim, exit, MODEL_05)
	var worst := 0.0
	for k in JetBridgePose.WALK.size():
		var mount := node.find_child(String(JetBridgePose.WALK[k]), true, false) as Node3D
		worst = maxf(worst, mount.global_position.distance_to(walk[k + 1]))
	var docked_05: bool = entry["docked"]
	assert_bool(docked_05).is_true()
	assert_float(worst).is_less(0.001)
	for model: String in [MODEL_03, MODEL_04]:
		airside.props.dock_plane(1, "A", model)
		var drawn_door := (node.find_child("Mount_Door", true, false) as Node3D).global_position
		var drawn_apron := (
			(node.find_child("Mount_ApronDoor", true, false) as Node3D).global_position
		)
		var foot := OutsideWalks.departure(_world.sim, exit, model)
		print(
			(
				"%s report: docked %s, folded %s, Mount_Door %.3f m from 05 walk end, apron door %s"
				% [
					model,
					entry["docked"],
					entry["folded"],
					drawn_door.distance_to(walk.back()),
					drawn_apron
				]
			)
		)
		assert_bool(entry["docked"]).is_false()
		assert_bool(entry["folded"]).is_true()
		assert_dict(entry["pose"]).is_equal(JetBridgePose.parked())
		assert_float(drawn_door.distance_to(walk.back())).is_greater(0.5)
		assert_float(drawn_apron.distance_to(foot[2])).is_less(0.001)
	assert_int(_exit_of(MODEL_03)).is_equal(exit)
	airside.props.release_plane(1)


## Plane 03's walk ends with the passenger clear of the plane. At the end,
## facing along its last leg (side-on to the fuselage), its body is the merged
## bounds of every passenger model for height and depth, and FileWaiters.BODY_M
## either side (the models rest in a T-pose, so their measured width is the
## arms' span). That body meets no triangle of the parked 03 (its main wheel
## stands 0.6 m out), and it stays out of the door's face.
func test_plane_03s_walk_ends_with_the_passenger_clear_of_the_plane() -> void:
	var exit := _exit_of(MODEL_03)
	var stand := _world.sim.layout.stand_of(_world.grid, exit)
	var walk := OutsideWalks.departure(_world.sim, exit, MODEL_03)
	var at := JetBridgePose.plane_door(stand, MODEL_03, JetBridgePose.ground_y(stand))
	var door: Vector3 = at["door"]
	var normal: Vector3 = at["normal"]
	var body := AABB()
	for i in PassengerLooks.SCENES.size():
		var guest: Node3D = PassengerLooks.SCENES[i].instantiate()
		var box := _mesh_bounds(guest, Transform3D.IDENTITY)
		body = box if i == 0 else body.merge(box)
		guest.free()
	var half_depth := maxf(-body.position.z, body.end.z)
	var arms := body.size.x
	var side := FileWaiters.BODY_M
	body = AABB(
		Vector3(-side, body.position.y, body.position.z),
		Vector3(2.0 * side, body.size.y, body.size.z)
	)
	var plane: Node3D = PlaneView.PLANE_SCENES[MODEL_03].instantiate()
	var origin := StandPlacement.stand_point(stand) + PlaneClasses.stand_offset(MODEL_03)
	origin.y = JetBridgePose.ground_y(stand)
	var faces := _mesh_points(plane, Transform3D(Basis.IDENTITY, origin))
	plane.free()
	var end: Vector3 = walk.back()
	var old_end := Vector3(door.x, end.y, door.z)
	var hits := _edges_in_body(faces, body, end, end - walk[walk.size() - 2])
	var old_hits := _edges_in_body(faces, body, old_end, old_end - walk[walk.size() - 2])
	print(
		(
			(
				"03 walk end %s, %.3f m out from the door; body %s (measured half-depth %.3f m,"
				+ " T-pose span %.3f m); plane triangles in the body %d of %d; at the door's face %d"
			)
			% [
				end,
				(end - door).dot(normal),
				body,
				half_depth,
				arms,
				hits,
				faces.size() / 3,
				old_hits
			]
		)
	)
	assert_float(half_depth).is_greater(0.05)
	assert_float(half_depth).is_less(side)
	assert_float((end - door).dot(normal) - side).is_greater(0.0)
	assert_int(hits).is_equal(0)
	# The control: the old end on the door's face puts the body in the plane.
	assert_int(old_hits).is_greater(0)


## Along the apron segments (Mount_ApronDoor -> waypoint -> door end), a
## passenger keeps clear of plane 03's triangles (fuselage, main wheel) and its
## swept propeller disc. Control: the straight line without the waypoint enters
## the propeller disc's body margin.
func test_plane_03s_apron_walk_clears_propeller_disc_and_body_along_the_way() -> void:
	var exit := _exit_of(MODEL_03)
	var stand := _world.sim.layout.stand_of(_world.grid, exit)
	var walk := OutsideWalks.departure(_world.sim, exit, MODEL_03)
	var ground := JetBridgePose.ground_y(stand)
	var origin := StandPlacement.stand_point(stand) + PlaneClasses.stand_offset(MODEL_03)
	origin.y = ground
	var plane: Node3D = PlaneView.PLANE_SCENES[MODEL_03].instantiate()
	var prop := plane.find_child("TP_Plane_03A_Propeller", true, false) as MeshInstance3D
	var prop_xform := Transform3D(Basis.IDENTITY, origin) * _local_to(plane, prop)
	var prop_hub := prop_xform.origin
	var prop_r := 0.0
	for v in prop.mesh.get_faces():
		var w := prop_xform * v
		prop_r = maxf(prop_r, Vector2(w.x - prop_hub.x, w.y - prop_hub.y).length())
	var faces := _mesh_points(plane, Transform3D(Basis.IDENTITY, origin))
	plane.free()
	var side := FileWaiters.BODY_M
	var body := AABB(Vector3(-side, 0.0, -side), Vector3(2.0 * side, HEAD_M, 2.0 * side))
	var hits := 0
	var min_prop_clear := INF
	for i in range(2, walk.size() - 1):
		var seg_dir := walk[i + 1] - walk[i]
		var steps := maxi(1, ceili(seg_dir.length() / SAMPLE_M))
		for k in steps + 1:
			var pt := walk[i].lerp(walk[i + 1], float(k) / steps)
			hits += _edges_in_body(faces, body, pt, seg_dir)
			if absf(pt.z - prop_hub.z) <= side:
				var clamped_y := clampf(prop_hub.y, ground, ground + HEAD_M)
				var d := Vector2(pt.x - prop_hub.x, clamped_y - prop_hub.y).length() - prop_r
				min_prop_clear = minf(min_prop_clear, d)
	# Controls: (1) a direct straight segment from Mount_ApronDoor to walk.back()
	# without the outer approach waypoint cuts the wing strut/plane; (2) a direct
	# line from Mount_ApronDoor to the door face enters the propeller disc margin.
	var last_pt: Vector3 = walk[walk.size() - 1]
	var direct_dir := last_pt - walk[2]
	var direct_steps := maxi(1, ceili(direct_dir.length() / SAMPLE_M))
	var direct_hits := 0
	for k in direct_steps + 1:
		var pt := walk[2].lerp(last_pt, float(k) / direct_steps)
		direct_hits += _edges_in_body(faces, body, pt, direct_dir)
	var door_pt: Vector3 = JetBridgePose.plane_door(stand, MODEL_03, ground)["door"]
	var door_ground := Vector3(door_pt.x, ground, door_pt.z)
	var t_prop := (prop_hub.z - walk[2].z) / (door_ground.z - walk[2].z)
	var direct_at_prop := walk[2].lerp(door_ground, t_prop)
	var direct_clear := (
		(
			Vector2(
				direct_at_prop.x - prop_hub.x,
				clampf(prop_hub.y, ground, ground + HEAD_M) - prop_hub.y
			)
			. length()
		)
		- prop_r
	)
	print(
		(
			(
				"03 apron walk: body hits %d, prop disc radius %.3f m, min clear %.3f m"
				+ " (direct to walk end: %d hits; direct to door at prop: %.3f m)"
			)
			% [hits, prop_r, min_prop_clear, direct_hits, direct_clear]
		)
	)
	assert_int(hits).is_equal(0)
	assert_float(prop_r).is_greater(1.0)
	assert_float(min_prop_clear).is_greater_equal(side)
	assert_int(direct_hits).is_greater(0)
	assert_float(direct_clear).is_less(side)


## Plane 04's apron walk clears the parked 04a fuselage/door/gear, keeps > 3 m
## overhead clearance under its high wing and rotor, and stays positively clear
## of the pushback tug through DOORS_CLOSED approach; deboarding reverses the
## same walk cleanly. Control: the door face hits the 04a fuselage/door.
func test_plane_04s_apron_walk_clears_plane_wing_rotor_and_tug() -> void:
	var exit := _exit_of(MODEL_04)
	var stand := _world.sim.layout.stand_of(_world.grid, exit)
	var walk := OutsideWalks.departure(_world.sim, exit, MODEL_04)
	var ground := JetBridgePose.ground_y(stand)
	var origin := StandPlacement.stand_point(stand) + PlaneClasses.stand_offset(MODEL_04)
	origin.y = ground
	var plane: Node3D = PlaneView.PLANE_SCENES[MODEL_04].instantiate()
	var faces := _mesh_points(plane, Transform3D(Basis.IDENTITY, origin))
	var contact := PlaneProps.nose_gear_contact(plane, MODEL_04)
	var coupled := PlaneProps.tug_transform(Transform3D(Basis.IDENTITY, origin), contact)
	var tug_node: Node3D = PlaneProps.TUG_SCENE.instantiate()
	plane.free()
	var side := FileWaiters.BODY_M
	var body := AABB(Vector3(-side, 0.0, -side), Vector3(2.0 * side, HEAD_M, 2.0 * side))
	var hits := 0
	for i in range(2, walk.size() - 1):
		var seg_dir := walk[i + 1] - walk[i]
		var steps := maxi(1, ceili(seg_dir.length() / SAMPLE_M))
		for k in steps + 1:
			var pt := walk[i].lerp(walk[i + 1], float(k) / steps)
			hits += _edges_in_body(faces, body, pt, seg_dir)
	var door_pt: Vector3 = JetBridgePose.plane_door(stand, MODEL_04, ground)["door"]
	var old_end := Vector3(door_pt.x, walk.back().y, door_pt.z)
	var old_hits := _edges_in_body(faces, body, old_end, walk.back() - walk[walk.size() - 2])
	var tug_box := _mesh_bounds(tug_node, coupled)
	tug_node.free()
	var min_tug_gap := INF
	for i in range(2, walk.size() - 1):
		var a := walk[i]
		var b := walk[i + 1]
		var steps := maxi(1, ceili(a.distance_to(b) / 0.05))
		for k in steps + 1:
			var pt := a.lerp(b, float(k) / steps)
			var xz := Vector2(pt.x, pt.z)
			var clamped := xz.clamp(
				Vector2(tug_box.position.x, tug_box.position.z),
				Vector2(tug_box.end.x, tug_box.end.z)
			)
			min_tug_gap = minf(min_tug_gap, xz.distance_to(clamped))
	var arr := PassengerArrivals.spawn(_world.sim, _flights[MODEL_04], 0)
	assert_object(arr).is_not_null()
	assert_int(arr.stage).is_equal(Passenger.Stage.DEPLANING)
	assert_vector(arr.apron[0]).is_equal_approx(walk.back(), Vector3.ONE * 0.001)
	assert_vector(arr.apron.back()).is_equal_approx(walk[0], Vector3.ONE * 0.001)
	print(
		(
			"04a apron walk: body hits %d (door face control %d), coupled tug xz gap %.3f m"
			% [hits, old_hits, min_tug_gap]
		)
	)
	assert_int(hits).is_equal(0)
	assert_int(old_hits).is_greater(0)
	assert_float(min_tug_gap).is_greater(0.15)


## A plane 03 walker rerouted round floor laid across its walk out of the
## apron door still ends where its walk did, out by the 03's door (its apron
## file's plane key), not at the stand's door beside the plane.
func test_a_rerouted_plane_03_walker_keeps_its_walks_end() -> void:
	var p := _stepped_out(MODEL_03)
	p.apron_mm = 1500
	var end: Vector3 = p.apron.back()
	var before := p.apron.duplicate()
	var file := _world.sim.files.plane_file_of(p.id)
	var stand := _world.sim.layout.stand_of(_world.grid, p.exit_object)
	var stand_door := StandPlacement.door_point(stand, MODEL_03)
	var cells: Array[BuildEdit] = []
	for x in [17, 18, 19]:
		var at := Vector2i(x, EXIT_A.y - 5) + SIDE_LAND
		cells.append(BuildEdit.paint_floor(at, BuildGrid.FLOOR_TILE, 1))
	_world.grid.apply_batch(cells)
	print(
		(
			"03 walker stuck %s, walk %s -> %s; end %s, stand's door %s (%.3f m apart)"
			% [
				Passenger.Stuck.keys()[p.stuck],
				before,
				p.apron,
				p.apron.back(),
				stand_door,
				Vector2(end.x, end.z).distance_to(Vector2(stand_door.x, stand_door.z))
			]
		)
	)
	assert_int(p.stuck).is_equal(Passenger.Stuck.NONE)
	assert_bool(p.apron == before).is_false()
	assert_vector(p.apron.back()).is_equal(end)
	assert_array(_world.sim.files.plane_file_of(p.id)).is_equal(file)
	var own := JourneyForecast.own_times(_world.sim, p, 0, true)
	assert_that(own["plane"]).is_equal(BoardingFiles.plane_key(end))
	# The control: the route's own end, the stand's door, is elsewhere (0.91 m away).
	assert_float(Vector2(end.x, end.z).distance_to(Vector2(stand_door.x, stand_door.z))).is_greater(
		0.5
	)


## A ground walk (no plane named) ends on the site's ground, so its 3D length
## is its ground length but for the cell centre's 0.02 m step down.
func test_a_ground_walk_ends_on_the_site_ground_and_costs_no_drop() -> void:
	var exit := _exit_of(MODEL_05)
	var walk := Passenger.new()
	walk.apron = OutsideWalks.departure(_world.sim, exit)
	var flat := 0.0
	for i in range(1, walk.apron.size()):
		var a := walk.apron[i - 1]
		var b := walk.apron[i]
		flat += Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
	var sunk := Passenger.new()
	sunk.apron = walk.apron.duplicate()
	var last: Vector3 = sunk.apron.back()
	sunk.apron[sunk.apron.size() - 1] = Vector3(last.x, 0.0, last.z)
	print(
		(
			"ground walk %s: %d mm in 3D, %.0f mm on the ground; with its end at y 0, %d mm"
			% [walk.apron, walk.apron_total_mm(), flat * 1000.0, sunk.apron_total_mm()]
		)
	)
	assert_float(last.y).is_equal_approx(SITE.ground_height, 0.0001)
	assert_int(walk.apron_total_mm() - roundi(flat * 1000.0)).is_between(0, 2)
	# The control: an end left at y 0 costs the drop.
	assert_int(sunk.apron_total_mm() - walk.apron_total_mm()).is_greater(100)


## How many triangles of `faces` (world, three points a triangle) meet `body`
## (a passenger's bounds in its own frame) standing at `at` facing along
## `heading` (its +z, as PassengerViews turns it): a triangle edge crosses the
## box, or a box edge crosses the triangle.
func _edges_in_body(faces: PackedVector3Array, body: AABB, at: Vector3, heading: Vector3) -> int:
	var frame := Transform3D(Basis(Vector3.UP, atan2(heading.x, heading.z)), at).affine_inverse()
	var box_edges: Array[PackedVector3Array] = []
	for i in 8:
		for j in range(i + 1, 8):
			var p := body.get_endpoint(i)
			var q := body.get_endpoint(j)
			var differ := int(p.x != q.x) + int(p.y != q.y) + int(p.z != q.z)
			if differ == 1:
				box_edges.append(PackedVector3Array([p, q]))
	var count := 0
	for t in range(0, faces.size() - 2, 3):
		var a := frame * faces[t]
		var b := frame * faces[t + 1]
		var c := frame * faces[t + 2]
		var met: bool = (
			body.intersects_segment(a, b)
			or body.intersects_segment(b, c)
			or body.intersects_segment(c, a)
		)
		for edge in box_edges:
			if met:
				break
			met = Geometry3D.segment_intersects_triangle(edge[0], edge[1], a, b, c) != null
		count += 1 if met else 0
	return count


func _mesh_bounds(node: Node3D, at: Transform3D) -> AABB:
	var points := _mesh_points(node, at)
	var box := AABB(points[0], Vector3.ZERO)
	for v in points:
		box = box.expand(v)
	return box


## Every mesh vertex under `node` in world space, with `node` placed at `at`.
func _mesh_points(node: Node3D, at: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var meshes: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in meshes:
		var xform := at * _local_to(node, mi)
		for v in mi.mesh.get_faces():
			out.append(xform * v)
	return out


## `child`'s transform relative to `root`, outside the tree.
func _local_to(root: Node3D, child: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var node: Node = child
	while node != root and node != null:
		if node is Node3D:
			xform = (node as Node3D).transform * xform
		node = node.get_parent()
	return xform


func _pose_of(model: String) -> Dictionary:
	var stand := _world.sim.layout.stand_of(_world.grid, _exit_of(model))
	var ground := JetBridgePose.ground_y(stand)
	return JetBridgePose.pose_for(stand, model, JetBridgePose.docks(model), ground)


## The contract `id` of `airline`'s medium plane, leaving `later_min` after
## the medium bootstrap minute; returns its flight id.
func _contract(id: String, airline: String, later_min: int) -> String:
	var med_min := (
		6 * 60
		+ ceili(
			(
				float(
					FlightTimetable.departure_offset(
						TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
					)
				)
				/ GameCalendar.TICKS_PER_MINUTE
			)
		)
	)
	var terms := {
		"id": id,
		"airline": airline,
		"destination": "Oslo",
		"departure_minute": med_min + 10 + later_min,
		"plane_size": PlaneClasses.MEDIUM,
		"booked_passengers": 24,
		"fee_per_passenger": 25,
	}
	assert_str(_world.flights.accept_problem(terms)).is_empty()
	assert_bool(_world.flights.accept_contract(terms)).is_true()
	for flight in _world.flights.flight_ids():
		if _world.flights.flight_contract_id(flight) == id:
			return flight
	return ""


## The exit of the gate the flight drawn with `model` stands at.
func _exit_of(model: String) -> int:
	var gate := _world.flights.flight_gate(_flights[model])
	return _world.sim.layout.open_exits_for(_world.grid, gate)[0]


## A passenger of the flight drawn with `model`, at its gate's exit, stepped
## out onto its walk to the plane (PassengerGates.step_out()).
func _stepped_out(model: String) -> Passenger:
	var p := _world.passenger(_world.sim.spawn_now(_flights[model]))
	p.stage = Passenger.Stage.TO_EXIT
	p.exit_object = _exit_of(model)
	p.at = _world.sim.layout.door_cell(_world.grid, p.exit_object)
	PassengerGates.step_out(_world.sim, p)
	assert_int(p.stage).is_equal(Passenger.Stage.APRON)
	return p


## A passenger of the flight drawn with `model` put straight onto its walk out
## of its gate's exit, in no file, so the flight's own passengers on the way
## out cannot hold it at the door.
func _put_on_walk(model: String) -> Passenger:
	var p := _world.passenger(_world.sim.spawn_now(_flights[model]))
	p.stage = Passenger.Stage.APRON
	p.exit_object = _exit_of(model)
	p.apron = OutsideWalks.departure(_world.sim, p.exit_object, model)
	p.apron_mm = 0
	return p


## (samples on the open apron, samples) along `walk` from its second point
## (the exit sill), every SAMPLE_M, against the bridge docked with `pose` (a
## pose_for() pose): a sample is in the bridge when it stands on the bridge's
## floor, in its root's frame: within the enclosure's width and on the
## vestibule floor, the stair's slope or the landing's height; or when it is
## RAISED_M or more up (the cab). Any other sample is on the apron.
func _on_apron(walk: Array[Vector3], stand: Dictionary, pose: Dictionary) -> Vector2i:
	var inv := JetBridgePose.root_for(stand, JetBridgePose.ground_y(stand)).affine_inverse()
	var foot: float = JetBridgePose.STAIR_Z0 - JetBridgePose.STEP_OFF + pose["slide"]
	var top: float = JetBridgePose.STAIR_Z1 + JetBridgePose.STEP_OFF + pose["slide"]
	var height: float = pose["height"]
	var count := Vector2i.ZERO
	for i in range(2, walk.size()):
		var steps := maxi(1, ceili(walk[i - 1].distance_to(walk[i]) / SAMPLE_M))
		for k in steps + 1:
			var local := inv * walk[i - 1].lerp(walk[i], k / float(steps))
			var floor_y := height * clampf((local.z - foot) / (top - foot), 0.0, 1.0)
			var on_floor := (
				absf(local.x) <= JetBridgePose.VEST_HALF and absf(local.y - floor_y) < 0.05
			)
			count.y += 1
			if not on_floor and local.y < RAISED_M:
				count.x += 1
	return count


func _nearest(walk: Array[Vector3], point: Vector3) -> float:
	var best := INF
	for i in range(1, walk.size()):
		var seg := Geometry3D.get_closest_point_to_segment(point, walk[i - 1], walk[i])
		best = minf(best, seg.distance_to(point))
	return best
