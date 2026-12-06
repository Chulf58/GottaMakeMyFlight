class_name TestDayNightCycle
extends GdUnitTestSuite
## Verifies the 24-hour DayNightCycle lighting/sky curve, SimClock mapping,
## visual-only Settings toggle persistence, AirfieldBackdrop/BuildView night glow,
## and BuildView interior wall shadow removal (2c15ba9e & bf2532b4).

var _paths: Array[String] = []


func after_test() -> void:
	PseudoLocale.disable()
	for path in _paths:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(path + ".tmp")
	_paths.clear()


func _temp_cfg(tag: String) -> String:
	var path := SaveTestKit.run_path(tag).replace(".json", ".cfg")
	_paths.append(path)
	return path


func test_24_hour_curve_smooth_and_readable_across_all_hours() -> void:
	var prev := DayNightCycle.sample(0.0)
	for step in 48:
		var hour := float(step) * 0.5
		var s := DayNightCycle.sample(hour)
		assert_float(float(s["sun_pitch_deg"])).is_greater_equal(DayNightCycle.MIN_SHADOW_PITCH_DEG)
		assert_float(float(s["ambient_energy"])).is_greater_equal(DayNightCycle.NIGHT_AMBIENT_FLOOR)
		assert_float(float(s["sun_energy"])).is_greater(0.3)
		assert_float(float(s["shadow_opacity"])).is_between(0.0, 1.0)
		assert_float(float(s["night_glow"])).is_between(0.0, 1.0)
		if step > 0:
			assert_float(absf(float(s["sun_energy"]) - float(prev["sun_energy"]))).is_less(0.30)
			assert_float(absf(float(s["ambient_energy"]) - float(prev["ambient_energy"]))).is_less(
				0.20
			)
		prev = s
	# Wrap continuity from 23:45 -> 00:00.
	var late := DayNightCycle.sample(23.75)
	var midnight := DayNightCycle.sample(0.0)
	assert_float(absf(float(late["sun_energy"]) - float(midnight["sun_energy"]))).is_less(0.05)
	assert_float(absf(float(late["night_glow"]) - float(midnight["night_glow"]))).is_less(0.05)


func test_time_of_day_phases_match_noon_dawn_dusk_and_readable_night() -> void:
	var noon := DayNightCycle.sample(12.0)
	assert_float(float(noon["night_glow"])).is_equal_approx(0.0, 0.001)
	assert_float(float(noon["shadow_opacity"])).is_equal_approx(1.0, 0.001)
	assert_float(float(noon["sun_pitch_deg"])).is_equal_approx(45.0, 0.001)
	assert_float(float(noon["sun_yaw_deg"])).is_equal_approx(30.0, 0.001)
	assert_float(float(noon["sun_energy"])).is_equal_approx(1.0, 0.001)
	assert_float(float(noon["ambient_energy"])).is_equal_approx(1.0, 0.001)
	assert_bool((noon["sun_color"] as Color).is_equal_approx(Color.WHITE)).is_true()

	var dawn := DayNightCycle.sample(6.5)
	var dawn_sun := dawn["sun_color"] as Color
	var dawn_hor := dawn["sky_horizon"] as Color
	assert_float(dawn_sun.r).is_greater(dawn_sun.b)
	assert_float(dawn_hor.r).is_greater(dawn_hor.b)

	var dusk := DayNightCycle.sample(18.75)
	var dusk_sun := dusk["sun_color"] as Color
	var dusk_hor := dusk["sky_horizon"] as Color
	assert_float(dusk_sun.r).is_greater(dusk_sun.b)
	assert_float(dusk_hor.r).is_greater(dusk_hor.b)
	assert_float(float(dusk["night_glow"])).is_between(0.1, 0.9)

	for night_hour in [23.0, 0.0, 3.0]:
		var night := DayNightCycle.sample(night_hour)
		var night_sun := night["sun_color"] as Color
		var night_top := night["sky_top"] as Color
		var night_hor := night["sky_horizon"] as Color
		assert_float(float(night["night_glow"])).is_equal_approx(1.0, 0.001)
		assert_float(float(night["shadow_opacity"])).is_equal_approx(0.0, 0.001)
		assert_float(float(night["ambient_energy"])).is_greater_equal(
			DayNightCycle.NIGHT_AMBIENT_FLOOR
		)
		assert_float(night_sun.b).is_greater(night_sun.r)
		assert_float(night_top.b).is_greater(night_top.r)
		assert_float(night_hor.b).is_greater(night_hor.r)


func test_clock_mapping_and_always_day_toggle_never_touch_sim_clock() -> void:
	var path := _temp_cfg("day_night_settings")
	assert_bool(UserSettings.day_night_enabled(path)).is_true()

	var root_node := auto_free(Node3D.new()) as Node3D
	add_child(root_node)

	var clock := SimClock.new()
	clock.set_paused(true)
	clock.tick = 0
	var sky_mat := ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true

	var cycle := DayNightCycle.new()
	cycle.settings_path = path
	cycle.clock = clock
	cycle.world_environment = we
	cycle.sun = sun

	root_node.add_child(clock)
	root_node.add_child(we)
	root_node.add_child(sun)
	root_node.add_child(cycle)

	# Epoch 0, tick 0 = 06:00.
	assert_float(cycle.effective_hour()).is_equal_approx(6.0, 0.001)
	# +6 hours -> 12:00 noon.
	clock.tick = 6 * 60 * GameCalendar.TICKS_PER_MINUTE
	cycle.apply_now()
	assert_float(cycle.effective_hour()).is_equal_approx(12.0, 0.001)
	assert_float(sun.light_energy).is_equal_approx(1.0, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(1.0, 0.001)

	# +17 hours from 06:00 -> 23:00 night.
	var night_tick := 17 * 60 * GameCalendar.TICKS_PER_MINUTE
	clock.tick = night_tick
	cycle.apply_now()
	assert_float(cycle.effective_hour()).is_equal_approx(23.0, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(0.0, 0.001)
	assert_float(float(cycle.last_sample()["night_glow"])).is_equal_approx(1.0, 0.001)

	# Disabling forces midday visually without touching SimClock.
	cycle.set_enabled(false)
	assert_bool(UserSettings.day_night_enabled(path)).is_false()
	assert_float(cycle.effective_hour()).is_equal_approx(12.0, 0.001)
	assert_float(sun.light_energy).is_equal_approx(1.0, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(1.0, 0.001)
	assert_int(clock.tick).is_equal(night_tick)
	assert_bool(clock.paused).is_true()

	# Preview override restores cleanly with -1.
	cycle.set_enabled(true)
	cycle.set_preview_hour(18.75)
	assert_float(cycle.effective_hour()).is_equal_approx(18.75, 0.001)
	cycle.set_preview_hour(-1.0)
	assert_float(cycle.effective_hour()).is_equal_approx(23.0, 0.001)


func test_game_menu_day_night_toggle_persists_and_translates() -> void:
	var path := _temp_cfg("game_menu_day_night")
	var kit := IncidentPanelKit.new()
	kit.build(self)

	var sun := DirectionalLight3D.new()
	var cycle := DayNightCycle.new()
	cycle.settings_path = path
	cycle.clock = kit.clock
	cycle.sun = sun
	kit.port.add_child(sun)
	kit.port.add_child(cycle)

	var menu := GameMenu.new()
	menu.director = kit.director
	menu.clock = kit.clock
	menu.save_game = kit.save
	menu.day_night_cycle = cycle
	menu.day_night_settings_path = path
	kit.port.add_child(menu)

	menu.open()
	menu.press_settings()
	assert_object(menu.day_night_switch).is_not_null()
	assert_bool(menu.day_night_switch.visible).is_true()
	assert_bool(menu.day_night_switch.button_pressed).is_true()
	assert_str(menu.day_night_switch.text).is_equal("Day/Night cycle")

	menu.day_night_switch.button_pressed = false
	assert_bool(cycle.is_enabled()).is_false()
	assert_bool(UserSettings.day_night_enabled(path)).is_false()

	menu.day_night_switch.button_pressed = true
	assert_bool(cycle.is_enabled()).is_true()
	assert_bool(UserSettings.day_night_enabled(path)).is_true()

	PseudoLocale.enable(0.4)
	menu._retranslate()
	assert_str(menu.day_night_switch.text).starts_with("[")
	assert_str(menu.day_night_switch.text).contains("Day/Night cycle")
	kit.port.free()


func test_terminal_walls_and_doors_disable_shadows_while_furniture_and_roof_keep_them() -> void:
	var grid := BuildGrid.new(Vector2i(14, 10))
	for y in range(2, 7):
		for x in range(2, 8):
			grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	EnclosureKit.close_floor(grid)
	# Outdoor unenclosed paving strip holding outdoor furniture that keeps Sun shadows.
	for x in range(9, 13):
		grid.apply(BuildEdit.paint_floor(Vector2i(x, 4), BuildGrid.FLOOR_TILE, 1))
	var glass_edge := Vector3i(3, 2, BuildGrid.Side.NORTH)
	var entrance_id := (
		grid.apply(BuildEdit.place_object(&"entrance_door", Vector2i(4, 6), 2)).object_id
	)
	var airside_id := (
		grid
		. apply(BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(5, 2), 0))
		. object_id
	)
	var bay_id := (
		grid.apply(BuildEdit.place_object(&"baggage_bay_door", Vector2i(6, 2), 0)).object_id
	)
	var desk_id := grid.apply(BuildEdit.place_object(&"checkin_desk", Vector2i(3, 4), 0)).object_id
	var seat_id := grid.apply(BuildEdit.place_object(&"seat_row", Vector2i(5, 4), 0)).object_id
	var outdoor_seat_id := (
		grid.apply(BuildEdit.place_object(&"seat_row", Vector2i(9, 4), 0)).object_id
	)

	var view := auto_free(BuildView.new()) as BuildView
	view.wall_kind_source = func(cell: Vector2i, side: int) -> int:
		if Vector3i(cell.x, cell.y, side) == glass_edge:
			return InteriorKit.WallKind.GLASS
		return view.grid_wall_kind(cell, side)
	add_child(view)
	view.refresh(grid)

	var batches := view.wall_batch_instances()
	assert_int(batches.size()).is_greater(0)
	for mmi in batches:
		(
			assert_int(mmi.cast_shadow)
			. override_failure_message("%s should not cast inward shadows" % mmi.name)
			. is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		)

	for door_id: int in [entrance_id, airside_id, bay_id]:
		var door_node := view.object_node(door_id)
		assert_object(door_node).is_not_null()
		for mi in door_node.find_children("*", "MeshInstance3D", true, false):
			assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)

	# Indoor furniture disables angled Sun shadow casting and receives contact-shadow blobs.
	for furn_id: int in [desk_id, seat_id]:
		var furn_node := view.object_node(furn_id)
		assert_object(furn_node).is_not_null()
		var meshes := furn_node.find_children("*", "MeshInstance3D", true, false)
		assert_int(meshes.size()).is_greater(0)
		for mi in meshes:
			assert_int((mi as MeshInstance3D).cast_shadow).is_equal(
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)
	assert_int(ContactShadow.batch_count(view)).is_equal(2)

	# Outdoor furniture keeps full angled Sun shadow casting and gets no contact blob.
	var outdoor_node := view.object_node(outdoor_seat_id)
	assert_object(outdoor_node).is_not_null()
	var outdoor_shadow := false
	for mi in outdoor_node.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			outdoor_shadow = true
	assert_bool(outdoor_shadow).is_true()

	var roof := auto_free(RoofView.new()) as RoofView
	add_child(roof)
	roof.bind(grid)
	roof.draw_level(0.0)
	assert_int(roof.roof_node().cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	roof.draw_level(0.5)
	assert_int(roof.roof_node().cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Warm interior night glow lights up enclosed rooms and turns off at noon.
	view.set_night_glow(1.0)
	var lights := view.get_node("InteriorLights")
	assert_int(lights.get_child_count()).is_greater(0)
	var omni := lights.get_child(0) as OmniLight3D
	assert_bool(omni.visible).is_true()
	assert_float(omni.light_energy).is_greater(0.2)
	view.set_night_glow(0.0)
	assert_bool(omni.visible).is_false()
	assert_float(omni.light_energy).is_equal_approx(0.0, 0.001)


func test_airfield_backdrop_scales_night_glow_cleanly() -> void:
	var clock := auto_free(SimClock.new()) as SimClock
	clock.paused = true
	var airside := auto_free(TestStandLaneClearance.scene_airside()) as Airside
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.clock = clock
	flights.runway.size = Runway.SMALL
	var backdrop := auto_free(AirfieldBackdrop.new()) as AirfieldBackdrop
	backdrop.clock = clock
	backdrop.airside = airside
	backdrop.flights = flights
	add_child(clock)
	add_child(flights)
	add_child(airside)
	add_child(backdrop)

	backdrop.set_night_glow(0.0)
	var rwy_glow := backdrop.get_node("RunwayDressing/RunwayLightGlows") as MultiMeshInstance3D
	assert_object(rwy_glow).is_not_null()
	assert_int(rwy_glow.multimesh.instance_count).is_greater(10)
	var taxi_glow := backdrop.get_node("TaxiEdgeLights/TaxiLightGlows") as MultiMeshInstance3D
	assert_object(taxi_glow).is_not_null()
	assert_int(taxi_glow.multimesh.instance_count).is_greater(10)
	var apron_lights := backdrop.get_node("ApronLights")
	assert_int(apron_lights.get_child_count()).is_greater(1)
	var apron_omni := apron_lights.get_child(0) as OmniLight3D
	assert_bool(apron_omni.visible).is_false()
	assert_float(backdrop.night_glow()).is_equal_approx(0.0, 0.001)

	backdrop.set_night_glow(1.0)
	assert_float(backdrop.night_glow()).is_equal_approx(1.0, 0.001)
	assert_float(AirfieldBackdrop.glow_rgb_scale(1.0)).is_greater(
		AirfieldBackdrop.glow_rgb_scale(0.0)
	)
	assert_bool(rwy_glow.visible).is_true()
	assert_bool(taxi_glow.visible).is_true()
	assert_bool(apron_omni.visible).is_true()
	assert_float(apron_omni.light_energy).is_greater(0.1)


func test_late_attached_build_view_receives_night_glow_while_clock_paused() -> void:
	var path := _temp_cfg("late_build_view_night")
	var root_node := auto_free(Node3D.new()) as Node3D
	add_child(root_node)

	var clock := SimClock.new()
	clock.set_paused(true)
	clock.tick = 0
	var mode := BuildMode.new()
	mode.grid_size = Vector2i(8, 8)
	mode.starter_shell = false

	# Add DayNightCycle BEFORE BuildMode enters the tree (mirrors main.tscn order).
	var cycle := DayNightCycle.new()
	cycle.settings_path = path
	cycle.clock = clock
	cycle.build_mode = mode
	root_node.add_child(clock)
	root_node.add_child(cycle)

	var expected_glow := float(DayNightCycle.sample(6.0)["night_glow"])
	assert_float(expected_glow).is_greater(0.3)

	root_node.add_child(mode)
	var view := mode.get_node("BuildView") as BuildView
	assert_object(view).is_not_null()
	assert_float(view.night_glow()).is_equal_approx(0.0, 0.001)

	for y in range(2, 5):
		for x in range(2, 5):
			mode.grid.apply(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	EnclosureKit.close_floor(mode.grid)
	view.refresh(mode.grid)

	cycle._process(0.016)
	assert_float(view.night_glow()).is_equal_approx(expected_glow, 0.001)
	var lights := view.get_node("InteriorLights")
	assert_int(lights.get_child_count()).is_greater(0)
	assert_bool((lights.get_child(0) as OmniLight3D).visible).is_true()


func test_daytime_shadow_ambient_fill_keeps_road_markings_readable() -> void:
	for hour in [6.5, 8.5, 12.0, 16.5]:
		var s := DayNightCycle.sample(hour)
		var sky_c := float(s["ambient_sky_contribution"])
		var amb := s["ambient_color"] as Color
		assert_float(sky_c).is_less_equal(0.60)
		assert_float(amb.get_luminance()).is_greater_equal(0.75)


func test_weather_modulation_softens_noon_and_enforces_night_floor_pitch_and_zero_fog() -> void:
	var path := _temp_cfg("weather_day_night")
	var root_node := auto_free(Node3D.new()) as Node3D
	add_child(root_node)

	var clock := SimClock.new()
	clock.paused = true
	clock.tick = 6 * 60 * GameCalendar.TICKS_PER_MINUTE
	var sky_mat := ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	var sun := DirectionalLight3D.new()
	var weather := WeatherCycle.new()
	weather.settings_path = path
	weather.clock = clock
	var cycle := DayNightCycle.new()
	cycle.settings_path = path
	cycle.clock = clock
	cycle.world_environment = we
	cycle.sun = sun
	cycle.weather_cycle = weather

	root_node.add_child(clock)
	root_node.add_child(we)
	root_node.add_child(sun)
	root_node.add_child(weather)
	root_node.add_child(cycle)

	# Sunny noon baseline.
	weather.set_override(WeatherCycle.State.SUNNY)
	cycle.apply_now()
	assert_float(sun.light_energy).is_equal_approx(1.0, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(1.0, 0.001)
	var sunny_sky := sky_mat.sky_top_color

	# Rain at 12:00 softens sun energy by 30%, softens shadow opacity, cools sky, zero fog.
	weather.set_override(WeatherCycle.State.RAIN)
	cycle.apply_now()
	assert_float(sun.light_energy).is_equal_approx(0.70, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(0.45, 0.001)
	assert_bool(sky_mat.sky_top_color.is_equal_approx(sunny_sky)).is_false()
	assert_float(env.ambient_light_energy).is_greater_equal(0.56)
	assert_float(-sun.rotation_degrees.x).is_greater_equal(28.0)
	assert_bool(env.fog_enabled).is_false()

	# Rain at 00:00 strictly preserves 0.56 ambient floor, >= 28 deg pitch, and zero fog.
	clock.tick = 18 * 60 * GameCalendar.TICKS_PER_MINUTE
	cycle.apply_now()
	assert_float(env.ambient_light_energy).is_greater_equal(0.56)
	assert_float(-sun.rotation_degrees.x).is_greater_equal(28.0)
	assert_bool(env.fog_enabled).is_false()

	# Disabling weather visuals restores clear sky & full sun energy.
	weather.set_visuals_enabled(false)
	clock.tick = 6 * 60 * GameCalendar.TICKS_PER_MINUTE
	cycle.apply_now()
	assert_float(sun.light_energy).is_equal_approx(1.0, 0.001)
	assert_float(sun.shadow_opacity).is_equal_approx(1.0, 0.001)


func test_game_menu_weather_toggle_persists_syncs_and_translates() -> void:
	var path := _temp_cfg("game_menu_weather")
	var kit := IncidentPanelKit.new()
	kit.build(self)

	var weather := WeatherCycle.new()
	weather.settings_path = path
	weather.clock = kit.clock
	kit.port.add_child(weather)

	var menu := GameMenu.new()
	menu.director = kit.director
	menu.clock = kit.clock
	menu.save_game = kit.save
	menu.weather_cycle = weather
	menu.weather_settings_path = path
	kit.port.add_child(menu)

	menu.open()
	menu.press_settings()
	assert_object(menu.weather_switch).is_not_null()
	assert_bool(menu.weather_switch.visible).is_true()
	assert_bool(menu.weather_switch.button_pressed).is_true()
	assert_str(menu.weather_switch.text).is_equal("Weather")

	menu.weather_switch.button_pressed = false
	assert_bool(weather.is_visuals_enabled()).is_false()
	assert_bool(UserSettings.weather_enabled(path)).is_false()

	menu.weather_switch.button_pressed = true
	assert_bool(weather.is_visuals_enabled()).is_true()
	assert_bool(UserSettings.weather_enabled(path)).is_true()

	PseudoLocale.enable(0.4)
	menu._retranslate()
	assert_str(menu.weather_switch.text).starts_with("[")
	assert_str(menu.weather_switch.text).contains("Weather")
	kit.port.free()
