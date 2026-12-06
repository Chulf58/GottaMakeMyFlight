extends SceneTree
## Windowed Vulkan GPU plate probe for the north operations apron connectors:
##   01_hangar_apron_wide_small.png  - Wide Small runway view, all 3 connectors & PAPI clearance
##   02_hangar_connectors_closeup.png - Close-up of Hangar 1 & 2 connectors, hold-short, lead-in
##   03_hangar_apron_medium_wet.png  - Medium runway tier + rain sheen on apron & connectors

const OUT_DIR := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/world_polish_hangar"
const MAIN_SCENE := "res://main/main.tscn"
const SETTINGS := "user://world_polish_hangar_plates_settings.cfg"
const SIZE := Vector2i(1920, 1080)
const MARGIN_PX := 16.0

var _failed := false
var _main: Node3D
var _clock: SimClock
var _tycoon_cam: TycoonCamera
var _shot_cam: Camera3D
var _day_night: DayNightCycle
var _weather: WeatherCycle
var _visuals: WeatherVisuals
var _flights: FlightSim


func _initialize() -> void:
	var probe_seed := randi()
	seed(probe_seed)
	print("PROBE probe_seed=", probe_seed)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_run.call_deferred()


func _invalid(msg: String) -> void:
	print("PROBE_INVALID ", msg)
	_failed = true


func _expect(ok: bool, msg: String) -> void:
	if not ok:
		_invalid(msg)


func _frames(count: int) -> void:
	for _i in count:
		await process_frame
	await RenderingServer.frame_post_draw


func _run() -> void:
	DisplayServer.window_set_size(SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	await _boot()
	if not _failed:
		await _capture_wide_small()
		await _capture_connectors_closeup()
		await _capture_medium_wet()
	if is_instance_valid(_main):
		_main.queue_free()
		_main = null
		await _frames(4)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS + ".tmp"))
	print("PROBE done failed=", _failed)
	quit(1 if _failed else 0)


func _boot() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	_main = load(MAIN_SCENE).instantiate() as Node3D
	_clock = _main.get_node("SimClock") as SimClock
	var sim_seed := randi()
	_clock.seed_rng(sim_seed)
	print("PROBE sim_seed=", sim_seed)
	var hud := _main.get_node("PassengerHud") as PassengerHud
	hud.alert_settings_path = SETTINGS
	hud.departures_settings_path = SETTINGS
	(_main.get_node("MoodOverlay") as MoodOverlay).settings_path = SETTINGS
	_tycoon_cam = _main.get_node("TycoonCamera") as TycoonCamera
	_tycoon_cam.settings_path = SETTINGS
	_day_night = _main.get_node("DayNightCycle") as DayNightCycle
	_day_night.settings_path = SETTINGS
	_weather = _main.get_node("WeatherCycle") as WeatherCycle
	_weather.settings_path = SETTINGS
	_visuals = _main.get_node("WeatherVisuals") as WeatherVisuals
	_flights = _main.get_node("FlightSim") as FlightSim

	root.add_child(_main)
	_clock.set_paused(true)
	await _frames(10)
	for layer in _main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false

	_tycoon_cam.set_process(false)
	_shot_cam = Camera3D.new()
	_shot_cam.fov = 48.0
	_shot_cam.far = 1600.0
	_main.add_child(_shot_cam)
	_shot_cam.make_current()
	_add_colliders(_main)
	await _frames(4)


func _capture_wide_small() -> void:
	_flights.runway.size = Runway.SMALL
	_day_night.set_enabled(true, false)
	_day_night.set_preview_hour(14.0)
	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.SUNNY, 0.0)
	_shot_cam.fov = 48.0
	_shot_cam.look_at_from_position(
		Vector3(0.0, 125.0, -190.0), Vector3(0.0, 0.0, -390.0), Vector3.UP
	)
	await _frames(8)

	var subjects: Array[Dictionary] = [
		{"label": "tower", "pos": Vector3(-92.0, 10.0, -422.0)},
		{"label": "west_papi", "pos": Vector3(-108.0, 0.4, -373.2)},
		{"label": "conn0_west", "pos": Vector3(-36.0, 0.4, -377.0)},
		{"label": "conn1_center", "pos": Vector3(12.0, 0.4, -377.0)},
		{"label": "conn2_east", "pos": Vector3(84.0, 0.4, -377.0)},
		{"label": "east_papi", "pos": Vector3(108.0, 0.4, -373.2)},
		{"label": "hangar1", "pos": Vector3(12.0, 18.45, -391.5)},
		{"label": "hangar2", "pos": Vector3(96.0, 18.0, -412.0)},
	]
	_verify_subjects("01_hangar_apron_wide_small.png", subjects)
	_save_shot("01_hangar_apron_wide_small.png")


func _capture_connectors_closeup() -> void:
	_flights.runway.size = Runway.SMALL
	_day_night.set_preview_hour(14.0)
	_weather.set_override(WeatherCycle.State.SUNNY, 0.0)
	_shot_cam.fov = 46.0
	_shot_cam.look_at_from_position(
		Vector3(48.0, 56.0, -312.0), Vector3(52.0, 0.0, -386.0), Vector3.UP
	)
	await _frames(8)

	var subjects: Array[Dictionary] = [
		{"label": "conn1_hold", "pos": Vector3(12.0, 0.4, -377.0)},
		{"label": "conn1_door", "pos": Vector3(12.0, 0.4, -388.2)},
		{"label": "conn2_hold", "pos": Vector3(84.0, 0.4, -377.0)},
		{"label": "conn2_curve", "pos": Vector3(90.0, 0.4, -383.0)},
		{"label": "maint_tbar", "pos": Vector3(96.0, 0.4, -393.0)},
		{"label": "maint_plane", "pos": Vector3(96.0, 1.5, -397.5)},
		{"label": "east_papi", "pos": Vector3(108.0, 0.4, -373.2)},
	]
	_verify_subjects("02_hangar_connectors_closeup.png", subjects)
	_save_shot("02_hangar_connectors_closeup.png")


func _capture_medium_wet() -> void:
	_flights.runway.size = Runway.MEDIUM
	_day_night.set_preview_hour(15.2)
	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.RAIN, 0.92)
	_tycoon_cam.global_position = Vector3(12.0, 0.0, -382.0)
	_shot_cam.fov = 48.0
	_shot_cam.look_at_from_position(
		Vector3(-115.0, 48.0, -305.0), Vector3(25.0, 0.0, -388.0), Vector3.UP
	)
	_clock.set_paused(false)
	await _frames(10)
	_clock.set_paused(true)

	var ops_apron := _main.find_child("OperationsApron", true, false) as MeshInstance3D
	var ops_conn := _main.find_child("OperationsConnectors", true, false) as MeshInstance3D
	_expect(
		ops_apron != null and ops_conn != null, "missing OperationsApron or OperationsConnectors"
	)
	if ops_apron != null and ops_conn != null:
		_expect(
			ops_apron.get_surface_override_material(0) == _visuals.taxi_material(),
			"OperationsApron not bound to WeatherVisuals taxi_material"
		)
		_expect(
			ops_conn.get_surface_override_material(0) == _visuals.taxi_material(),
			"OperationsConnectors not bound to WeatherVisuals taxi_material"
		)
	var wet_taxi := float(_visuals.taxi_material().get_shader_parameter("weather_wetness"))
	var wet_shared := float(TaxiPaving.MATERIAL.get_shader_parameter("weather_wetness"))
	_expect(wet_taxi > 0.85, "taxi_material wetness=%.2f <= 0.85" % wet_taxi)
	_expect(
		is_zero_approx(wet_shared), "shared TaxiPaving.MATERIAL mutated wetness=%.2f" % wet_shared
	)

	var subjects: Array[Dictionary] = [
		{"label": "conn0_west", "pos": Vector3(-36.0, 0.4, -377.0)},
		{"label": "conn1_center", "pos": Vector3(12.0, 0.4, -377.0)},
		{"label": "conn2_east", "pos": Vector3(84.0, 0.4, -377.0)},
		{"label": "apron_slab", "pos": Vector3(20.0, 0.4, -402.0)},
		{"label": "runway_med", "pos": Vector3(60.0, 0.4, -355.0)},
	]
	_verify_subjects("03_hangar_apron_medium_wet.png", subjects)
	print(
		(
			"PROBE plate=03_hangar_apron_medium_wet.png wetness=%.2f shared=%.2f"
			% [wet_taxi, wet_shared]
		)
	)
	_save_shot("03_hangar_apron_medium_wet.png")


func _verify_subjects(filename: String, subjects: Array[Dictionary]) -> void:
	var rect := root.get_visible_rect().grow(-MARGIN_PX)
	var space := _main.get_world_3d().direct_space_state
	for item in subjects:
		var label: String = item["label"]
		var pt: Vector3 = item["pos"]
		var behind := _shot_cam.is_position_behind(pt)
		var px := _shot_cam.unproject_position(pt)
		var in_rect := not behind and rect.has_point(px)
		var occluded := false
		if in_rect and space != null:
			var from := _shot_cam.global_position
			var to := pt + (from - pt).normalized() * 0.6
			var q := PhysicsRayQueryParameters3D.create(from, to)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hit_pos: Vector3 = hit["position"]
				if hit_pos.distance_to(pt) > 2.5:
					occluded = true
		print(
			(
				"PROBE IN_FRAME %s %s pt=%s px=%s in_rect=%s occluded=%s"
				% [filename, label, pt, px.round(), in_rect, occluded]
			)
		)
		_expect(in_rect and not occluded, "%s %s failed framing/occlusion" % [filename, label])


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var out_path := OUT_DIR.path_join(filename)
	var err := img.save_png(out_path)
	_expect(err == OK, "failed saving %s err=%d" % [out_path, err])
	if err == OK:
		print("PROBE saved ", out_path)


func _add_colliders(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null:
			var mi := child as MeshInstance3D
			var body := StaticBody3D.new()
			var shape := CollisionShape3D.new()
			shape.shape = mi.mesh.create_trimesh_shape()
			body.add_child(shape)
			mi.add_child(body)
		_add_colliders(child)
