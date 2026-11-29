extends SceneTree
## Windowed Vulkan GPU plate probe for terminal wall shadows (2c15ba9e) and
## the 24-hour DayNightCycle across midday, dawn, dusk, and readable night
## twilight (bf2532b4).

const OUT_DIR := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/day_night"
const MAIN_SCENE := "res://main/main.tscn"
const SETTINGS := "user://day_night_plates_settings.cfg"
const SIZE := Vector2i(1920, 1080)
const MARGIN_PX := 20.0
const CLOSE_DIST := 26.0
const WIDE_DIST := 98.0
const APRON_ANCHOR := Vector3(-18.0, 0.5, -135.0)
const RUNWAY_ANCHOR := Vector3(0.0, 0.5, -338.0)

var _failed := false
var _main: Node
var _clock: SimClock
var _cam: TycoonCamera
var _cycle: DayNightCycle
var _hud: PassengerHud
var _terminal_center := Vector3(-24.0, 1.2, -82.0)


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
	await _frames(6)
	await _boot()
	if not _failed:
		await _capture_plate(
			"noon_wall_shadows.png", 12.0, _terminal_center, CLOSE_DIST, 46.0, false
		)
		await _capture_plate("dawn.png", 6.5, Vector3(0.0, 1.0, -112.0), WIDE_DIST, 23.0, true)
		await _capture_plate("dusk.png", 18.75, Vector3(0.0, 1.0, -112.0), WIDE_DIST, 23.0, true)
		await _capture_plate("night.png", 23.0, Vector3(0.0, 1.0, -112.0), WIDE_DIST, 23.0, true)
	if is_instance_valid(_main):
		_main.queue_free()
		await _frames(3)
	DirAccess.remove_absolute(SETTINGS)
	print("PROBE done failed=", _failed)
	quit(1 if _failed else 0)


func _boot() -> void:
	DirAccess.remove_absolute(SETTINGS)
	_main = load(MAIN_SCENE).instantiate()
	_clock = _main.get_node("SimClock") as SimClock
	var sim_seed := randi()
	_clock.seed_rng(sim_seed)
	print("PROBE sim_seed=", sim_seed)
	_hud = _main.get_node("PassengerHud") as PassengerHud
	_hud.alert_settings_path = SETTINGS
	_hud.departures_settings_path = SETTINGS
	(_main.get_node("MoodOverlay") as MoodOverlay).settings_path = SETTINGS
	_cam = _main.get_node("TycoonCamera") as TycoonCamera
	_cam.settings_path = SETTINGS
	_cycle = _main.get_node("DayNightCycle") as DayNightCycle
	_cycle.settings_path = SETTINGS
	root.add_child(_main)
	_clock.set_paused(true)
	await _frames(15)
	_hud.press_starter_terminal()
	var grid: BuildGrid = (_main.get_node("BuildMode") as BuildMode).grid
	_terminal_center = _compute_terminal_center(grid)
	(_main.get_node("BuildMode") as BuildMode).set_tool(BuildMode.Tool.NONE)
	var staff := _main.get_node("Staff") as StaffSim
	StaffTestKit.staff_all(staff)
	(_main.get_node("FlightSim") as FlightSim).open_airport()
	_clock.set_paused(false)
	for _i in 600:
		_clock.advance(SimClock.STEP)
	_clock.set_paused(true)
	await _frames(8)
	for layer in _main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	await _frames(4)


func _capture_plate(
	filename: String,
	hour: float,
	focus: Vector3,
	dist: float,
	pitch_deg: float,
	check_airfield: bool
) -> void:
	_cycle.set_enabled(true, false)
	_cycle.set_preview_hour(hour)
	var cam := root.get_camera_3d()
	_expect(cam != null, "missing active Camera3D")
	if cam == null:
		return
	if pitch_deg >= TycoonCamera.MIN_PITCH_DEGREES:
		_cam.set_process(true)
		_cam.position = focus
		_cam.yaw = 0.0
		_cam.distance = dist
		_cam.set_pitch_degrees(pitch_deg)
		_cam._apply()
	else:
		_cam.set_process(false)
		var rad := deg_to_rad(pitch_deg)
		cam.global_position = focus + Vector3(0.0, sin(rad) * dist, cos(rad) * dist)
		cam.look_at(focus, Vector3.UP)
	await _frames(8)

	var vp_rect: Rect2 = cam.get_viewport().get_visible_rect().grow(-MARGIN_PX)
	var term_px: Vector2 = cam.unproject_position(_terminal_center)
	var term_in: bool = not cam.is_position_behind(_terminal_center) and vp_rect.has_point(term_px)
	print(
		(
			"PROBE plate=%s hour=%.2f term_px=%s term_in=%s sun_energy=%.2f ambient=%.2f glow=%.2f"
			% [
				filename,
				hour,
				term_px.round(),
				term_in,
				float(_cycle.last_sample()["sun_energy"]),
				float(_cycle.last_sample()["ambient_energy"]),
				float(_cycle.last_sample()["night_glow"]),
			]
		)
	)
	_expect(term_in, "terminal out of frame in %s at %s" % [filename, term_px])
	if check_airfield:
		var apron_px := cam.unproject_position(APRON_ANCHOR)
		var apron_in := not cam.is_position_behind(APRON_ANCHOR) and vp_rect.has_point(apron_px)
		print("PROBE plate=%s apron_px=%s apron_in=%s" % [filename, apron_px.round(), apron_in])
		_expect(apron_in, "apron out of frame in %s at %s" % [filename, apron_px])

	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var out_path := OUT_DIR.path_join(filename)
	var err := img.save_png(out_path)
	_expect(err == OK, "failed saving %s (err=%d)" % [out_path, err])


static func _compute_terminal_center(grid: BuildGrid) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for y in grid.size.y:
		for x in grid.size.x:
			var cell := Vector2i(x, y)
			if grid.floor_at(cell) != BuildGrid.FLOOR_NONE:
				sum += grid.cell_to_world(cell)
				count += 1
	if count == 0:
		return Vector3(-24.0, 1.2, -82.0)
	var center := sum / float(count)
	return Vector3(center.x, 1.2, center.z)
