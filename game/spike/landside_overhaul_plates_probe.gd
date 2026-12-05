extends "res://spike/landside_views_plates_probe.gd"
## Windowed Vulkan plate probe for Landside Road Overhaul Slice 4:
##   01_bus_stop_drop.png               DROP bus at Starter Bus Stop + inspect label
##   02_bus_stop_pickup.png             PICKUP bus + shelter + waiting passengers + inspect label
##   03_highway_overview_no_tunnels.png Wide landside overview showing +-608 m tiled highway,
##                                      gantries, woodland flanks, and zero tunnel portals
##   04_se_toon_city_backdrop.png       SE Toon City cluster on Slice 2 grid
##   05_title_screen_check.png          TitleScreen live diorama smoke render

const DEFAULT_OUT := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/landside_slice4"

var _pax: PassengerSim
var _pax_views: PassengerViews
var _flights: FlightSim


func _initialize() -> void:
	_beat("init")
	_guard = Thread.new()
	_guard.start(_watch)
	_run.call_deferred()


func _run() -> void:
	_out_dir = DEFAULT_OUT
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = ProjectSettings.globalize_path(arg.substr(6)).simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	printerr("PROBE slice4 out_dir=", _out_dir)

	await _plate_05_title_screen()
	await _boot()
	_landside.set_lot_closed(0, false)
	_pax = _main.get_node("PassengerSim")
	_pax_views = _main.get_node("PassengerViews")
	_flights = _main.get_node("FlightSim")

	await _plate_01_bus_stop_drop()
	await _plate_02_bus_stop_pickup()
	await _plate_03_highway_overview()
	await _plate_04_se_toon_city()

	_guard_mutex.lock()
	_guard_stop = true
	_guard_mutex.unlock()
	_guard.wait_to_finish()
	printerr("PROBE slice4 done failed=", _failed)
	quit(1 if _failed else 0)


func _clear_landside_and_pax() -> void:
	_views.selected_id = 0
	_rig.stop_follow()
	for id in _landside.vehicle_ids():
		_landside._remove(_landside.get_vehicle(id))
	_landside._rederive()
	for pid in _pax.passenger_ids():
		var p := _pax.get_passenger(pid)
		if p != null and p.is_arriving():
			PassengerArrivals.finish(_pax, p)


func _select_vehicle_for_hud(id: int, expect_substr: String) -> bool:
	var node := _views.node_for(id)
	if node == null:
		return false
	var at := _cam.unproject_position(node.global_position + Vector3(0.0, 1.2, 0.0))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = at
	_hud._unhandled_input(click)
	await _frames(4)
	_rig.stop_follow()
	await _frames(4)
	var text := _hud.follow_text()
	print('INSPECT vehicle=%d selected=%d text="%s"' % [id, _views.selected_id, text])
	var ok := _views.selected_id == id and text.contains(expect_substr)
	if not ok:
		_invalid("select %d: expected '%s', got '%s'" % [id, expect_substr, text])
	return ok


func _spawn_bus_waiter(idx: int) -> Passenger:
	var flight_id := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var p := PassengerArrivals.spawn(_pax, flight_id, idx % 2)
	p.cleared = false
	p.wants_bus_pickup = true
	p.at = ReferenceTerminal.ENTRANCE_CELL + _pax.site.starter_offset
	p.clear_path()
	var pt := PassengerArrivals._bus_wait_spot(_pax, p.id)
	p.apron = [pt] as Array[Vector3]
	p.apron_mm = 0
	_pax._set_stage(p, Passenger.Stage.WAIT_BUS_PICKUP)
	return p


func _dressing() -> LandsideStreetDressing:
	return _views.places().street_dressing()


func _spawn_bus_drop_walker(idx: int) -> Passenger:
	var flight_id := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var p := PassengerArrivals.spawn(_pax, flight_id, idx % 2)
	var get_out := _landside.definition.bus_stop.get_out[0]
	var pt := get_out + Vector3(-0.7 + 1.4 * float(idx), 0.0, -0.15)
	p.cleared = false
	p.at = ReferenceTerminal.ENTRANCE_CELL + _pax.site.starter_offset
	p.clear_path()
	p.apron = [pt, Vector3(pt.x, pt.y, PassengerArrivals.SIDEWALK_Z)] as Array[Vector3]
	p.apron_mm = 0
	_pax._set_stage(p, Passenger.Stage.APRON)
	return p


func _check_ground(label: String, v: LandsideVehicle, at: Vector3) -> void:
	var ok := false
	var where := "road"
	var road_lanes := [
		LandsideVehicle.Lane.ROAD_IN,
		LandsideVehicle.Lane.ROAD_OUT,
		LandsideVehicle.Lane.BERTH,
		LandsideVehicle.Lane.BUS_STOP,
	]
	if v.lane in road_lanes:
		ok = absf(at.x) <= LandsideStreetDressing.EXT_END_X and at.z >= -60.0 and at.z <= -40.0
	elif v.lane == LandsideVehicle.Lane.LOT_EXIT:
		where = "lot exit"
		ok = absf(at.x) <= LandsideStreetDressing.EXT_END_X and at.z >= -52.0 and at.z <= 20.0
	else:
		where = "lot"
		var spot := _landside.definition.lots[v.lot]
		ok = (
			absf(at.x - spot.centre.x) <= spot.footprint.x / 2.0
			and absf(at.z - spot.centre.z) <= spot.footprint.y / 2.0
		)
	print("GROUND %s vehicle=%d lane=%d at=%s on=%s ok=%s" % [label, v.id, v.lane, at, where, ok])
	if not ok:
		_invalid("%s: vehicle %d at %s is off the %s" % [label, v.id, at, where])


func _plate_05_title_screen() -> void:
	_beat("title_screen")
	var title := (load(GameBoot.TITLE_SCENE) as PackedScene).instantiate() as TitleScreen
	root.add_child(title)
	await _frames(15)
	var ok := title != null and title.main_page().visible
	if not ok:
		_invalid("title_screen: main page not visible")
	_save(await _grab(), "05_title_screen_check.png" if ok else "05_title_screen_check_INVALID.png")
	title.free()
	await _frames(2)


func _plate_01_bus_stop_drop() -> void:
	_clear_landside_and_pax()
	var flight_id := FlightTimetable.occurrence_id(FlightSim.DEFAULT_ID, 0)
	var before_ids := _pax.arrivals.booking_ids()
	_pax.arrivals.schedule(flight_id, 4)
	var booked: Array[int] = []
	for bid: int in _pax.arrivals.booking_ids():
		if not before_ids.has(bid):
			booked.append(bid)
	var bus_id := _landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.DROP, booked
	)
	var bus := _landside.get_vehicle(bus_id)
	bus.to_bus_stop = true
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = _landside.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL

	var car_id := _landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
	)
	var car := _landside.get_vehicle(car_id)
	car.lane = LandsideVehicle.Lane.BERTH
	car.stop = 0
	car.pos_mm = _landside.paths.berth_stand[0]
	car.stage = LandsideVehicle.Stage.DWELL
	_landside._rederive()

	for i in 2:
		_spawn_bus_drop_walker(i)
	_views.snap()
	_pax_views.sync()

	var places := _views.places()
	var bus_node := _views.node_for(bus_id)
	var bay_node := places.bus_stop_bay()
	var shelter_node := places.bus_stop_shelter()
	if bus_node == null or bay_node == null or shelter_node == null:
		_invalid("01_bus_stop_drop: missing bus, bay, or shelter node")
		return

	await _aim(
		"01_bus_stop_drop", Vector3(-26.5, 0.4, -57.2), 23.0, -0.52, TycoonCamera.AngleStep.MEDIUM
	)
	var ok := await _select_vehicle_for_hud(bus_id, "Dropping off at bus stop")
	ok = _prove_in_frame("01_drop/bus", _aabb_of(bus_node)) and ok
	ok = _prove_in_frame("01_drop/bay", _aabb_of(bay_node)) and ok
	ok = _prove_in_frame("01_drop/shelter", _aabb_of(shelter_node)) and ok
	ok = _prove_visible("01_drop/bus", bus_node) and ok
	ok = _prove_visible("01_drop/shelter", shelter_node) and ok
	_check_noses("01_bus_stop_drop")
	_save(await _grab(), "01_bus_stop_drop.png" if ok else "01_bus_stop_drop_INVALID.png")


func _plate_02_bus_stop_pickup() -> void:
	_clear_landside_and_pax()
	var bus_id := _landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus := _landside.get_vehicle(bus_id)
	bus.to_bus_stop = true
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = _landside.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL
	bus.pickup_boarded = 3

	var taxi_id := _landside.add_vehicle(
		LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var taxi := _landside.get_vehicle(taxi_id)
	taxi.lane = LandsideVehicle.Lane.BERTH
	taxi.stop = 0
	taxi.pos_mm = _landside.paths.berth_stand[0]
	taxi.stage = LandsideVehicle.Stage.DWELL
	_landside._rederive()

	for i in 5:
		_spawn_bus_waiter(i)
	_views.snap()
	_pax_views.sync()

	var places := _views.places()
	var bus_node := _views.node_for(bus_id)
	var bay_node := places.bus_stop_bay()
	var shelter_node := places.bus_stop_shelter()
	if bus_node == null or bay_node == null or shelter_node == null:
		_invalid("02_bus_stop_pickup: missing bus, bay, or shelter node")
		return

	await _aim(
		"02_bus_stop_pickup", Vector3(-26.8, 0.5, -57.4), 21.5, 0.48, TycoonCamera.AngleStep.MEDIUM
	)
	var ok := await _select_vehicle_for_hud(bus_id, "Picking up at bus stop")
	ok = _prove_in_frame("02_pickup/bus", _aabb_of(bus_node)) and ok
	ok = _prove_in_frame("02_pickup/bay", _aabb_of(bay_node)) and ok
	ok = _prove_in_frame("02_pickup/shelter", _aabb_of(shelter_node)) and ok
	ok = _prove_visible("02_pickup/bus", bus_node) and ok
	ok = _prove_visible("02_pickup/shelter", shelter_node) and ok
	_check_noses("02_bus_stop_pickup")
	_save(await _grab(), "02_bus_stop_pickup.png" if ok else "02_bus_stop_pickup_INVALID.png")


func _plate_03_highway_overview() -> void:
	_clear_landside_and_pax()
	var dressing := _dressing()
	if not dressing.find_children("TunnelPortal*", "", true, false).is_empty():
		_invalid("03_highway_overview: TunnelPortal nodes still mounted")
		return

	var bus_id := _landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus := _landside.get_vehicle(bus_id)
	bus.to_bus_stop = true
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = _landside.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL

	for offset_mm in [440000, 505000]:
		var vid := _landside.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, [] as Array[int]
		)
		var v := _landside.get_vehicle(vid)
		v.lane = LandsideVehicle.Lane.ROAD_IN
		v.pos_mm = offset_mm
		v.stage = LandsideVehicle.Stage.DRIVE
	for offset_mm in [60000, 140000]:
		var vid := _landside.add_vehicle(
			LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.DROP, [] as Array[int]
		)
		var v := _landside.get_vehicle(vid)
		v.lane = LandsideVehicle.Lane.ROAD_OUT
		v.pos_mm = offset_mm
		v.stage = LandsideVehicle.Stage.LEAVE
	for exit_mm in [90000, 175000]:
		var vid := _landside.add_vehicle(
			LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PARK, [] as Array[int]
		)
		var v := _landside.get_vehicle(vid)
		v.lane = LandsideVehicle.Lane.LOT_EXIT
		v.lot = 1
		v.pos_mm = exit_mm
		v.stage = LandsideVehicle.Stage.LEAVE
	_landside._rederive()
	_views.snap()

	await _aim(
		"03_highway_overview", Vector3(0.0, 0.0, -45.0), 275.0, 0.0, TycoonCamera.AngleStep.LOW
	)
	var shelter := _views.places().bus_stop_shelter()
	var gantry_w := dressing.find_child("HwyGantry_W_Near", true, false) as Node3D
	var gantry_e := dressing.find_child("HwyGantry_E_Near", true, false) as Node3D
	var multi := _views.places().lot_node(1)
	var ok := shelter != null and gantry_w != null and gantry_e != null and multi != null
	if ok:
		ok = _prove_in_frame("03_overview/shelter", _aabb_of(shelter)) and ok
		ok = _prove_in_frame("03_overview/gantry_w", _aabb_of(gantry_w)) and ok
		ok = _prove_in_frame("03_overview/gantry_e", _aabb_of(gantry_e)) and ok
		ok = _prove_in_frame("03_overview/multi", _aabb_of(multi)) and ok
		ok = _prove_visible("03_overview/gantry_w", gantry_w) and ok
		ok = _prove_visible("03_overview/gantry_e", gantry_e) and ok
	_check_noses("03_highway_overview")
	_save(
		await _grab(),
		"03_highway_overview_no_tunnels.png" if ok else "03_highway_overview_no_tunnels_INVALID.png"
	)


func _plate_04_se_toon_city() -> void:
	_clear_landside_and_pax()
	await _aim("04_se_city", Vector3(235.0, 0.0, 56.0), 215.0, -0.58, TycoonCamera.AngleStep.LOW)
	var dressing := _dressing()
	var targets := [
		"SE_Brownstone_W_N",
		"SE_Shop_CW_1",
		"SE_RowBlock_CW_2",
		"SE_Skyscraper_1",
		"SE_Skyscraper_2",
	]
	var ok := true
	for node_name: String in targets:
		var node := dressing.find_child(node_name, true, false) as Node3D
		if node == null:
			_invalid("04_se_city: missing %s" % node_name)
			ok = false
			continue
		ok = _prove_in_frame("04_se_city/%s" % node_name, _aabb_of(node)) and ok
		ok = _prove_visible("04_se_city/%s" % node_name, node) and ok
	_save(
		await _grab(),
		"04_se_toon_city_backdrop.png" if ok else "04_se_toon_city_backdrop_INVALID.png"
	)
