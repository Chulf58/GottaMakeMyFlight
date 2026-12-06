class_name TestWeatherGameplay
extends GdUnitTestSuite
## Verifies Weather Slice 4: WeatherVisuals material duplication & isolation from
## shared .tres resources, BuildGrid indoor mask & 120x QuietNight visual clamp,
## PassengerSim 1.15x outdoor rain hurry & exclusions, CafeSim 1.25x demand boost,
## and main.tscn sibling-order & wiring.

const SITE := preload("res://build/terminal_site.tres")
const MAIN_SCENE := preload("res://main/main.tscn")
const SIDE_LAND := Vector2i(85, 0)
const EXIT_A := Vector2i(20, 112) + SIDE_LAND
const EXIT_B := Vector2i(64, 112) + SIDE_LAND
const ENTRANCE := Vector2i(24, 125) + SIDE_LAND

var _worlds: Array[PassengerTestWorld] = []
var _weather_cfgs: Array[String] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for world in _worlds:
		world.free_all()
	_worlds.clear()
	for cfg_path in _weather_cfgs:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path + ".tmp"))
	_weather_cfgs.clear()


func _make_weather(clock: SimClock, tag: String) -> WeatherCycle:
	var cfg := SaveTestKit.run_path(tag).replace(".json", ".cfg")
	_weather_cfgs.append(cfg)
	var wc := auto_free(WeatherCycle.new()) as WeatherCycle
	wc.settings_path = cfg
	wc.clock = clock
	return wc


func _make_enclosed_grid() -> BuildGrid:
	var grid := BuildGrid.new(Vector2i(16, 16))
	var edits: Array[BuildEdit] = []
	for y in range(4, 10):
		for x in range(4, 10):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(edits)
	EnclosureKit.close_floor(grid)
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(6, 9), 2)
	EnclosureKit.close_floor(grid)
	return grid


func _add_lot_paving(site: Node3D) -> MeshInstance3D:
	var lot := MeshInstance3D.new()
	lot.name = "Lot_0_0"
	lot.mesh = BoxMesh.new()
	lot.material_override = OwnedPaving.APRON_CONCRETE_MATERIAL
	site.add_child(lot)
	return lot


static func _shader_float(mat: ShaderMaterial, param: String) -> float:
	var val: Variant = mat.get_shader_parameter(param)
	return float(val) if val != null else 0.0


func test_weather_visuals_duplicates_shared_materials_without_mutating_tres() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	var weather := _make_weather(clock, "wv_mats")
	add_child(clock)
	add_child(weather)

	var ground := auto_free(MeshInstance3D.new()) as MeshInstance3D
	var g_mesh := PlaneMesh.new()
	ground.mesh = g_mesh
	ground.set_surface_override_material(0, AirfieldBackdrop.GROUND_MATERIAL)
	add_child(ground)

	var site_root := auto_free(Node3D.new()) as Node3D
	var lot := _add_lot_paving(site_root)
	add_child(site_root)
	var owned := auto_free(OwnedPaving.new()) as OwnedPaving
	owned.site = site_root

	var t_mesh := BoxMesh.new()
	t_mesh.surface_set_material(0, TaxiPaving.MATERIAL)
	var airside := auto_free(Airside.new()) as Airside
	airside.paving.mesh = t_mesh

	var backdrop := auto_free(AirfieldBackdrop.new()) as AirfieldBackdrop
	backdrop.clock = clock
	add_child(backdrop)

	var visuals := auto_free(WeatherVisuals.new()) as WeatherVisuals
	visuals.weather_cycle = weather
	visuals.clock = clock
	visuals.ground = ground
	visuals.airside = airside
	visuals.airfield_backdrop = backdrop
	visuals.owned_paving = owned
	add_child(visuals)

	weather.set_override(WeatherCycle.State.RAIN, 0.85)
	visuals._process(0.05)

	var ops_apron := backdrop.find_child("OperationsApron", true, false) as MeshInstance3D
	var ops_conn := backdrop.find_child("OperationsConnectors", true, false) as MeshInstance3D
	assert_object(ops_apron).is_not_null()
	assert_object(ops_conn).is_not_null()
	assert_object(ops_apron.get_surface_override_material(0)).is_same(visuals.taxi_material())
	assert_object(ops_conn.get_surface_override_material(0)).is_same(visuals.taxi_material())

	assert_int(visuals.duplicated_material_count()).is_equal(3)
	assert_object(visuals.ground_material()).is_not_same(AirfieldBackdrop.GROUND_MATERIAL)
	assert_object(visuals.taxi_material()).is_not_same(TaxiPaving.MATERIAL)
	assert_object(visuals.apron_material()).is_not_same(OwnedPaving.APRON_CONCRETE_MATERIAL)
	assert_object(lot.material_override).is_same(visuals.apron_material())
	assert_float(_shader_float(visuals.ground_material(), "weather_wetness")).is_equal_approx(
		0.85, 0.001
	)
	assert_float(_shader_float(visuals.taxi_material(), "weather_cloud_shadow")).is_equal_approx(
		1.0, 0.001
	)

	# Shared .tres materials remain untouched so TitleBackdrop stays sunny/dry.
	(
		assert_float(_shader_float(AirfieldBackdrop.GROUND_MATERIAL, "weather_wetness"))
		. is_equal_approx(0.0, 0.0001)
	)
	assert_float(_shader_float(TaxiPaving.MATERIAL, "weather_wetness")).is_equal_approx(0.0, 0.0001)
	(
		assert_float(_shader_float(OwnedPaving.APRON_CONCRETE_MATERIAL, "weather_wetness"))
		. is_equal_approx(0.0, 0.0001)
	)

	# Toggling Weather visuals OFF clears duplicated material uniforms and hides clouds/streaks.
	weather.set_visuals_enabled(false, false)
	visuals._process(0.05)
	assert_float(_shader_float(visuals.ground_material(), "weather_wetness")).is_equal_approx(
		0.0, 0.001
	)
	assert_bool(visuals.rain_mesh().visible).is_false()
	assert_bool(visuals.clouds_root().visible).is_false()


func test_weather_visuals_indoor_mask_horizon_clouds_and_quiet_night_clamp() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	var weather := _make_weather(clock, "wv_mask")
	add_child(clock)
	add_child(weather)

	var grid := _make_enclosed_grid()
	assert_bool(grid.is_indoor(Vector2i(6, 6))).is_true()
	assert_bool(grid.is_indoor(Vector2i(1, 1))).is_false()

	var visuals := auto_free(WeatherVisuals.new()) as WeatherVisuals
	visuals.weather_cycle = weather
	visuals.clock = clock
	visuals.grid_override = grid
	add_child(visuals)

	weather.set_override(WeatherCycle.State.RAIN, 0.9)
	visuals._process(0.05)

	assert_bool(visuals.rain_mesh().visible).is_true()
	assert_int(visuals.rain_mesh().multimesh.instance_count).is_equal(WeatherVisuals.RAIN_COUNT)
	assert_int(visuals.rain_mesh().cast_shadow).is_equal(
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	assert_int(visuals.indoor_mask().indoor_count()).is_greater(0)
	(
		assert_float(float(visuals.rain_material().get_shader_parameter("mask_enabled")))
		. is_equal_approx(1.0, 0.001)
	)

	var clouds := visuals.cloud_nodes()
	assert_bool(visuals.clouds_root().visible).is_true()
	assert_int(clouds.size()).is_equal(WeatherVisuals.CLOUD_COUNT)
	for cloud in clouds:
		var dist := (
			Vector2(
				cloud.position.x - WeatherVisuals.CLOUD_CENTER.x,
				cloud.position.z - WeatherVisuals.CLOUD_CENTER.z
			)
			. length()
		)
		assert_float(dist).is_between(390.0, 530.0)
		assert_float(cloud.position.y).is_between(68.0, 105.0)
		for mi: MeshInstance3D in cloud.find_children("*", "MeshInstance3D", true, false):
			assert_int(mi.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# QuietNight 120x speed clamps visual delta instead of strobing at 120x.
	var first_cloud_before := clouds[0].position
	clock.speed = SimClock.FAST_FORWARD_SPEED
	visuals._process(0.05)
	var step_dist := first_cloud_before.distance_to(clouds[0].position)
	var max_step := WeatherVisuals.CLOUD_DRIFT_MPS * 0.05 * WeatherVisuals.MAX_VISUAL_SPEED_SCALE
	assert_float(step_dist).is_between(0.01, max_step + 0.05)

	# Paused clock stops cloud/rain advection cleanly.
	clock.paused = true
	var paused_pos := clouds[0].position
	visuals._process(0.05)
	assert_float(paused_pos.distance_to(clouds[0].position)).is_equal_approx(0.0, 0.0001)


func test_passenger_sim_rain_hurry_outdoors_excludes_bridges_late_and_dry() -> void:
	var grid := _make_enclosed_grid()
	PassengerTestWorld.place(grid, &"exit_door", Vector2i(6, 4), 0)
	EnclosureKit.close_floor(grid)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0), 7)
	_worlds.append(world)
	var weather := _make_weather(world.clock, "pax_hurry")
	add_child(weather)
	world.sim.weather_cycle = weather

	var outside_walk: Array[Vector3] = [Vector3(0.5, 0.0, -25.0), Vector3(0.5, 0.0, 5.0)]
	var outdoor_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(outdoor_pax.id)
	outdoor_pax.direction = Passenger.Direction.ARRIVING
	outdoor_pax.stage = Passenger.Stage.TO_ROAD_EXIT
	outdoor_pax.apron = outside_walk.duplicate()
	outdoor_pax.apron_mm = 0

	var late_walk: Array[Vector3] = [Vector3(-2.5, 0.0, -25.0), Vector3(-2.5, 0.0, 5.0)]
	var late_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(late_pax.id)
	late_pax.late = true
	late_pax.direction = Passenger.Direction.ARRIVING
	late_pax.stage = Passenger.Stage.TO_ROAD_EXIT
	late_pax.apron = late_walk
	late_pax.apron_mm = 0

	var indoor_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	world.sim.entrance.forget(indoor_pax.id)
	indoor_pax.stage = Passenger.Stage.TO_SECURITY
	indoor_pax.at = Vector2i(5, 8)
	indoor_pax.set_path([Vector2i(5, 8), Vector2i(5, 7), Vector2i(5, 6), Vector2i(5, 5)])

	# Day 1 is sunny & rain-free: outdoor walker steps normal WALK_MM.
	assert_bool(world.sim.is_rain_hurrying(outdoor_pax)).is_false()
	world.step()
	assert_int(outdoor_pax.apron_mm).is_equal(PassengerSim.WALK_MM)
	assert_int(late_pax.apron_mm).is_equal(PassengerSim.RUN_MM)
	assert_int(indoor_pax.odometer_mm).is_equal(PassengerSim.WALK_MM)

	# Rain makes exposed non-late outdoor walker hurry at 1.15x even with visuals off.
	weather.set_override(WeatherCycle.State.RAIN, 0.85)
	weather.set_visuals_enabled(false, false)
	assert_bool(world.sim.is_rain_hurrying(outdoor_pax)).is_true()
	assert_bool(world.sim.is_rain_hurrying(late_pax)).is_false()
	assert_bool(world.sim.is_rain_hurrying(indoor_pax)).is_false()

	var before_out := outdoor_pax.apron_mm
	var before_late := late_pax.apron_mm
	var before_in := indoor_pax.odometer_mm
	world.step()
	assert_int(outdoor_pax.apron_mm - before_out).is_equal(
		roundi(float(PassengerSim.WALK_MM) * PassengerSim.RAIN_HURRY_MULT)
	)
	assert_int(late_pax.apron_mm - before_late).is_equal(PassengerSim.RUN_MM)
	assert_int(indoor_pax.odometer_mm - before_in).is_equal(PassengerSim.WALK_MM)

	# SPAWNED passenger waiting outdoors in EntranceLine keeps umbrella open
	# (is_exposed_outdoors == true) without hurrying (is_rain_hurrying == false),
	# both at apron_mm >= apron_total_mm() and with a 1-point overflow apron.
	var queued_pax := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	queued_pax.stage = Passenger.Stage.SPAWNED
	queued_pax.apron = outside_walk.duplicate()
	queued_pax.apron_mm = queued_pax.apron_total_mm()
	if not world.sim.entrance.waiting(queued_pax.id):
		world.sim.entrance.order.append(queued_pax.id)
	assert_bool(world.sim.entrance.waiting(queued_pax.id)).is_true()
	assert_bool(world.sim.is_exposed_outdoors(queued_pax)).is_true()
	assert_bool(world.sim.is_rain_hurrying(queued_pax)).is_false()
	queued_pax.apron = [outside_walk[0]] as Array[Vector3]
	queued_pax.apron_mm = 0
	assert_bool(world.sim.is_exposed_outdoors(queued_pax)).is_true()
	assert_bool(world.sim.is_rain_hurrying(queued_pax)).is_false()

	# weather_cycle == null keeps exact 1.0x walk speed.
	world.sim.weather_cycle = null
	assert_bool(world.sim.is_rain_hurrying(outdoor_pax)).is_false()
	var before_null := outdoor_pax.apron_mm
	world.step()
	assert_int(outdoor_pax.apron_mm - before_null).is_equal(PassengerSim.WALK_MM)


func test_docked_jet_bridge_excludes_passenger_from_outdoor_rain() -> void:
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	var floor_edits: Array[BuildEdit] = []
	for y in range(112, 126):
		for x in range(18 + SIDE_LAND.x, 67 + SIDE_LAND.x):
			floor_edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor_edits)
	PassengerTestWorld.place(grid, &"entrance_door", ENTRANCE, 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(23, 121) + SIDE_LAND, 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(24, 116) + SIDE_LAND, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_A, 0)
	EnclosureKit.close_floor(grid)

	var starts := FlightSim.schedule_starts(600 * GameCalendar.TICKS_PER_MINUTE)
	var world := PassengerTestWorld.make(grid, starts, 11)
	_worlds.append(world)
	world.sim.site = SITE
	var weather := _make_weather(world.clock, "pax_bridge")
	add_child(weather)
	world.sim.weather_cycle = weather
	weather.set_override(WeatherCycle.State.RAIN, 0.9)

	var gates := auto_free(GateDesks.new()) as GateDesks
	gates.bind(grid, world.flights)
	PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_A + Vector2i(-1, 2), 0)
	var apron := auto_free(ApronStand.new()) as ApronStand
	apron.passengers = world.sim
	apron.bind(grid, SITE, world.flights, gates)
	world.flights.open_airport()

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
	var accepted := (
		world
		. flights
		. accept_contract(
			{
				"id": "C05RAIN",
				"airline": "Nordic Wing",
				"destination": "Oslo",
				"departure_minute": med_min + 10,
				"plane_size": PlaneClasses.MEDIUM,
				"booked_passengers": 24,
				"fee_per_passenger": 25,
			}
		)
	)
	assert_bool(accepted).is_true()
	var fid_05 := ""
	for fid in world.flights.flight_ids():
		if world.flights.flight_contract_id(fid) == "C05RAIN":
			fid_05 = fid
			break
	assert_str(fid_05).is_not_empty()
	var gate := world.flights.flight_gate(fid_05)
	var exit_id := world.sim.layout.open_exits_for(grid, gate)[0]
	assert_bool(OutsideWalks.docks_at(world.sim, exit_id, "tp_plane_05a")).is_true()

	var bridge_pax := world.passenger(world.sim.spawn_now(fid_05))
	bridge_pax.stage = Passenger.Stage.APRON
	bridge_pax.exit_object = exit_id
	bridge_pax.apron = OutsideWalks.departure(world.sim, exit_id, "tp_plane_05a")
	bridge_pax.apron_mm = 2000
	assert_bool(world.sim.is_exposed_outdoors(bridge_pax)).is_false()
	assert_bool(world.sim.is_rain_hurrying(bridge_pax)).is_false()


func test_cafe_sim_rain_boosts_hunger_and_browse_by_1_25x() -> void:
	var grid_dry := BuildGrid.new()
	CafeTestLayout.build(grid_dry)
	var world_dry := PassengerTestWorld.make(grid_dry, FlightSim.schedule_starts(0), 5)
	_worlds.append(world_dry)

	var grid_rain := BuildGrid.new()
	CafeTestLayout.build(grid_rain)
	var world_rain := PassengerTestWorld.make(grid_rain, FlightSim.schedule_starts(0), 5)
	_worlds.append(world_rain)

	var weather := _make_weather(world_rain.clock, "cafe_rain")
	add_child(weather)
	world_rain.sim.weather_cycle = weather
	weather.set_override(WeatherCycle.State.RAIN, 0.85)
	# Visual toggle off must not turn off CafeSim's gameplay boost.
	weather.set_visuals_enabled(false, false)

	assert_float(world_dry.sim.cafes.demand_multiplier()).is_equal_approx(1.0, 0.001)
	assert_float(world_rain.sim.cafes.demand_multiplier()).is_equal_approx(1.25, 0.001)

	var dry_pax := world_dry.passenger(world_dry.sim.spawn_now(PassengerTestWorld.FLIGHT))
	var rain_pax := world_rain.passenger(world_rain.sim.spawn_now(PassengerTestWorld.FLIGHT))
	dry_pax.hunger = 0
	rain_pax.hunger = 0
	dry_pax.stage = Passenger.Stage.SEATED
	rain_pax.stage = Passenger.Stage.SEATED

	for beat_idx in 36:
		world_dry.clock.tick = beat_idx * PassengerSim.BEAT_TICKS
		world_rain.clock.tick = beat_idx * PassengerSim.BEAT_TICKS
		world_dry.sim.tick = world_dry.clock.tick
		world_rain.sim.tick = world_rain.clock.tick
		world_dry.sim.cafes.beat(dry_pax)
		world_rain.sim.cafes.beat(rain_pax)

	assert_int(dry_pax.hunger).is_equal(4)
	assert_int(rain_pax.hunger).is_equal(5)

	var dry_browsers := 0
	var rain_browsers := 0
	for pid in range(1, 201):
		var probe_p := Passenger.new()
		probe_p.id = pid
		if world_dry.sim.cafes._is_gate_browser(probe_p):
			dry_browsers += 1
		if world_rain.sim.cafes._is_gate_browser(probe_p):
			rain_browsers += 1
	assert_int(dry_browsers).is_between(105, 135)
	assert_int(rain_browsers).is_between(135, 165)
	assert_int(rain_browsers).is_greater(dry_browsers)


func test_main_scene_weather_wiring_and_sibling_order() -> void:
	var root := auto_free(MAIN_SCENE.instantiate()) as Node3D
	add_child(root)

	var weather_cycle := root.get_node("WeatherCycle") as WeatherCycle
	var day_night := root.get_node("DayNightCycle") as DayNightCycle
	var visuals := root.get_node("WeatherVisuals") as WeatherVisuals
	var pax_sim := root.get_node("PassengerSim") as PassengerSim
	var pax_views := root.get_node("PassengerViews") as PassengerViews

	assert_object(weather_cycle).is_not_null()
	assert_object(day_night).is_not_null()
	assert_object(visuals).is_not_null()
	assert_int(weather_cycle.get_index()).is_less(day_night.get_index())
	assert_object(visuals.weather_cycle).is_same(weather_cycle)
	assert_object(pax_sim.weather_cycle).is_same(weather_cycle)
	assert_object(pax_views.weather_cycle).is_same(weather_cycle)

	assert_int(visuals.duplicated_material_count()).is_equal(3)
	assert_object(visuals.ground_material()).is_not_same(AirfieldBackdrop.GROUND_MATERIAL)
	assert_object(visuals.taxi_material()).is_not_same(TaxiPaving.MATERIAL)
	assert_object(visuals.apron_material()).is_not_same(OwnedPaving.APRON_CONCRETE_MATERIAL)
	assert_int(visuals.cloud_nodes().size()).is_equal(WeatherVisuals.CLOUD_COUNT)

	visuals._process(0.05)
	var ops_apron := root.find_child("OperationsApron", true, false) as MeshInstance3D
	var ops_conn := root.find_child("OperationsConnectors", true, false) as MeshInstance3D
	assert_object(ops_apron).is_not_null()
	assert_object(ops_conn).is_not_null()
	assert_object(ops_apron.get_surface_override_material(0)).is_same(visuals.taxi_material())
	assert_object(ops_conn.get_surface_override_material(0)).is_same(visuals.taxi_material())
