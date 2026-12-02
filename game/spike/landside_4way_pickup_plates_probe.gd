extends "res://spike/landside_views_plates_probe.gd"
## Windowed Vulkan plate probe for Playtest 12/12: 4-way landside arrivals pickup.
## Captures zoomed and overview plates of:
##   1. Airport Bus (Kind.BUS) docked in a curb bay with passengers & road traffic clear
##   2. Family SUV (Kind.CAR) + Taxi (Kind.TAXI) pipelined curb pickup
##   3. Sidewalk-edge walker along SIDEWALK_Z (-59.95) clear of props and road
##
## Run (one windowed Godot run at a time):
##   Godot_v4.7.2-stable_win64_console.exe --display-driver windows \
##     --rendering-driver vulkan --audio-driver Dummy \
##     --path C:/Users/chulf/Gotta-make-my-flight/game \
##     -s res://spike/landside_4way_pickup_plates_probe.gd -- --out=<dir>

const DEFAULT_OUT_DIR := "res://../tools/blender/out/landside-4way-pickup"

var _pax: PassengerSim
var _flights: FlightSim


func _run() -> void:
	_out_dir = ProjectSettings.globalize_path(DEFAULT_OUT_DIR).simplify_path()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = ProjectSettings.globalize_path(arg.substr(6)).simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await _boot()
	_pax = _main.get_node("PassengerSim")
	_flights = _main.get_node("FlightSim")
	await _plate_bus_curb()
	await _plate_suv_taxi_pipeline()
	await _plate_sidewalk_walker()
	_guard_mutex.lock()
	_guard_stop = true
	_guard_mutex.unlock()
	_guard.wait_to_finish()
	print("PROBE done failed=%s" % _failed)
	quit(1 if _failed else 0)


func _clear_landside_and_pax() -> void:
	for id in _landside.vehicle_ids():
		_landside._remove(_landside.get_vehicle(id))
	_landside._rederive()
	for pid in _pax.passenger_ids():
		var p := _pax.get_passenger(pid)
		if p != null and p.is_arriving():
			PassengerArrivals.finish(_pax, p)


func _spawn_waiter(berth: int, idx: int) -> Passenger:
	var flight_id := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var p := PassengerArrivals.spawn(_pax, flight_id, idx % 2)
	p.cleared = false
	p.pickup_berth = berth
	p.at = ReferenceTerminal.ENTRANCE_CELL + _pax.site.starter_offset
	p.clear_path()
	var pt := (
		_landside.definition.berth_get_out(berth) + Vector3(-0.75 + 0.75 * float(idx), 0.0, 0.0)
	)
	p.apron = [pt] as Array[Vector3]
	p.apron_mm = 0
	_pax._set_stage(p, Passenger.Stage.WAIT_CURB_PICKUP)
	return p


func _plate_bus_curb() -> void:
	_clear_landside_and_pax()
	var bus_id := _landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus := _landside.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BERTH
	bus.stop = 2
	bus.pos_mm = _landside.paths.bay_stand[1]
	bus.stage = LandsideVehicle.Stage.DWELL
	_landside._rederive()

	var queued_id := _landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [101] as Array[int]
	)
	var queued := _landside.get_vehicle(queued_id)
	queued.pos_mm = _landside.paths.bay_mm[1] - LandsideSim.BUS_CAR_GAP_MM
	queued.stage = LandsideVehicle.Stage.QUEUE

	var waiters: Array[Passenger] = []
	for i in 5:
		waiters.append(_spawn_waiter(2, i))

	_views.snap()
	var pv: PassengerViews = _main.get_node_or_null("PassengerViews")
	if pv != null:
		pv.sync()

	var bus_node := _views.node_for(bus_id)
	var car_node := _views.node_for(queued_id)
	if bus_node == null or car_node == null:
		_invalid("bus_curb: bus or queued car not drawn")
		return
	await _aim("bus_curb_zoom", bus_node.global_position, 22.0, 0.0, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("bus_curb_zoom/bus", _aabb_of(bus_node))
	ok = _prove_visible("bus_curb_zoom/bus", bus_node) and ok
	var img := await _grab()
	_keep(img, "bus_curb_zoom.png" if ok else "bus_curb_zoom_INVALID.png")

	await _aim("bus_curb_overview", Vector3(10.0, 0.0, -56.0), 42.0, 0.0)
	ok = _prove_in_frame("bus_curb_overview/bus", _aabb_of(bus_node))
	ok = _prove_in_frame("bus_curb_overview/queued", _aabb_of(car_node)) and ok
	ok = _prove_visible("bus_curb_overview/bus", bus_node) and ok
	img = await _grab()
	_keep(img, "bus_curb_overview.png" if ok else "bus_curb_overview_INVALID.png")


func _plate_suv_taxi_pipeline() -> void:
	_clear_landside_and_pax()
	var suv_id := _landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var suv := _landside.get_vehicle(suv_id)
	suv.lane = LandsideVehicle.Lane.BERTH
	suv.stop = 0
	suv.pos_mm = _landside.paths.berth_stand[0]
	suv.stage = LandsideVehicle.Stage.DWELL

	var taxi_id := _landside.add_vehicle(
		LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var taxi := _landside.get_vehicle(taxi_id)
	taxi.lane = LandsideVehicle.Lane.BERTH
	taxi.stop = 1
	taxi.pos_mm = _landside.paths.berth_stand[1]
	taxi.stage = LandsideVehicle.Stage.DWELL
	_landside._rederive()

	var pipe_id := _landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var pipe := _landside.get_vehicle(pipe_id)
	pipe.pos_mm = _landside.paths.berth_split[0] - LandsideSim.CAR_GAP_MM
	pipe.stage = LandsideVehicle.Stage.DRIVE

	_spawn_waiter(0, 0)
	_spawn_waiter(0, 1)
	_views.snap()

	var suv_node := _views.node_for(suv_id)
	var taxi_node := _views.node_for(taxi_id)
	var pipe_node := _views.node_for(pipe_id)
	if suv_node == null or taxi_node == null or pipe_node == null:
		_invalid("suv_taxi: vehicle not drawn")
		return
	await _aim("suv_taxi_zoom", Vector3(-12.0, 0.0, -57.2), 20.0, 0.0, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("suv_taxi_zoom/suv", _aabb_of(suv_node))
	ok = _prove_in_frame("suv_taxi_zoom/taxi", _aabb_of(taxi_node)) and ok
	ok = _prove_visible("suv_taxi_zoom/suv", suv_node) and ok
	ok = _prove_visible("suv_taxi_zoom/taxi", taxi_node) and ok
	var img := await _grab()
	_keep(img, "suv_taxi_pipeline_zoom.png" if ok else "suv_taxi_pipeline_zoom_INVALID.png")

	await _aim("suv_taxi_overview", Vector3(-6.0, 0.0, -56.0), 38.0, 0.0)
	ok = _prove_in_frame("suv_taxi_overview/suv", _aabb_of(suv_node))
	ok = _prove_in_frame("suv_taxi_overview/pipe", _aabb_of(pipe_node)) and ok
	ok = _prove_visible("suv_taxi_overview/suv", suv_node) and ok
	ok = _prove_visible("suv_taxi_overview/pipe", pipe_node) and ok
	img = await _grab()
	_keep(img, "suv_taxi_pipeline_overview.png" if ok else "suv_taxi_pipeline_overview_INVALID.png")


func _plate_sidewalk_walker() -> void:
	_clear_landside_and_pax()
	var flight_id := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var p := PassengerArrivals.spawn(_pax, flight_id, 0)
	var here := Vector3(-16.0, _pax.site.ground_height, PassengerArrivals.SIDEWALK_Z)
	p.cleared = false
	p.at = ReferenceTerminal.ENTRANCE_CELL + _pax.site.starter_offset
	p.clear_path()
	p.apron = OutsideWalks.to_sidewalk_edge(_pax, here)
	p.apron_mm = 0
	_pax._set_stage(p, Passenger.Stage.TO_ROAD_EXIT)
	_views.snap()
	var pv: PassengerViews = _main.get_node_or_null("PassengerViews")
	if pv == null:
		_invalid("sidewalk_walker: PassengerViews missing")
		return
	pv.snap()
	var walker_node := pv.node_for(p.id)
	if walker_node == null:
		_invalid("sidewalk_walker: walker node not drawn")
		return
	var before_x := walker_node.global_position.x
	for _i in 15:
		_tick()
	pv.draw()
	walker_node = pv.node_for(p.id)
	if walker_node == null:
		_invalid("sidewalk_walker: walker node disappeared while stepping")
		return
	var after_x := walker_node.global_position.x
	var moved_west := before_x - after_x
	print(
		(
			"SIDEWALK walker x before=%.2f after=%.2f moved_west=%.2f z=%.2f"
			% [before_x, after_x, moved_west, walker_node.global_position.z]
		)
	)
	if (
		moved_west <= 0.5
		or absf(walker_node.global_position.z - PassengerArrivals.SIDEWALK_Z) > 0.15
	):
		_invalid("sidewalk_walker: expected west progress along SIDEWALK_Z")
		return

	await _aim("sidewalk_zoom", walker_node.global_position, 16.0, 0.0, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("sidewalk_zoom/walker", _aabb_of(walker_node))
	ok = _prove_sightline("sidewalk_zoom/walker", walker_node) and ok
	var img := await _grab()
	_keep(img, "sidewalk_walker_zoom.png" if ok else "sidewalk_walker_zoom_INVALID.png")

	await _aim("sidewalk_overview", Vector3(-24.0, 0.0, -59.5), 40.0, 0.0)
	ok = _prove_in_frame("sidewalk_overview/walker", _aabb_of(walker_node))
	ok = _prove_sightline("sidewalk_overview/walker", walker_node) and ok
	img = await _grab()
	_keep(img, "sidewalk_walker_overview.png" if ok else "sidewalk_walker_overview_INVALID.png")


func _prove_sightline(label: String, subject: Node3D) -> bool:
	if not subject.is_visible_in_tree():
		_invalid("%s: subject is hidden" % label)
		return false
	var box := _aabb_of(subject)
	var center := box.get_center()
	var targets: Array[Vector3] = [
		center,
		center + Vector3(0.0, 0.25, 0.0),
		center + Vector3(0.15, 0.1, 0.0),
		center + Vector3(-0.15, 0.1, 0.0),
	]
	var space := _cam.get_world_3d().direct_space_state
	var clear := 0
	var blockers := {}
	for t in targets:
		var from := _cam.global_position
		var dist := from.distance_to(t)
		var q := PhysicsRayQueryParameters3D.create(from, t)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or from.distance_to(hit["position"]) >= dist - 0.15:
			clear += 1
		else:
			var by: Node = (hit["collider"] as Node).get_parent()
			blockers[by.name] = int(blockers.get(by.name, 0)) + 1
	var ok := clear * 2 >= targets.size()
	print(
		(
			"SIGHTLINE %s clear=%d/%d ok=%s blocked_by=%s"
			% [label, clear, targets.size(), ok, blockers]
		)
	)
	if not ok:
		_invalid("%s: sightline occluded (%d/%d clear)" % [label, clear, targets.size()])
	return ok
