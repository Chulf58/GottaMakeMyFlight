extends SceneTree
## Windowed Vulkan GPU plate probe for Weather Slice 4:
##   01_weather_cloudy_drift.png           - CLOUDY_DRIFT + horizon clouds + cloud shadows
##   02_weather_rain_terminal_cutaway.png  - Cutaway terminal (interior dry, exterior wet)
##   03_weather_umbrellas_closeup.png      - 0-bag, CASE, SHOULDER outdoor umbrella holds
##   04_weather_rain_airfield_wet_sheen.png - Wide airfield rain + wet paving + horizon clouds
##   05_weather_title_screen_dry.png       - TitleScreen after RAIN stays 100% dry/sunny

const OUT_DIR := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/weather_slice4"
const MAIN_SCENE := "res://main/main.tscn"
const SETTINGS := "user://weather_slice4_probe_settings.cfg"
const SIZE := Vector2i(1920, 1080)
const MARGIN_PX := 20.0
const APRON_ANCHOR := Vector3(-18.0, 0.5, -135.0)
const RUNWAY_ANCHOR := Vector3(0.0, 0.5, -338.0)

var _failed := false
var _main: Node3D
var _clock: SimClock
var _cam: TycoonCamera
var _day_night: DayNightCycle
var _weather: WeatherCycle
var _visuals: WeatherVisuals
var _pax_sim: PassengerSim
var _pax_views: PassengerViews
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
		await _capture_cloudy_drift()
		await _capture_rain_cutaway()
		await _capture_umbrellas_closeup()
		await _capture_rain_airfield_wet_sheen()
	if is_instance_valid(_main):
		_main.queue_free()
		_main = null
		await _frames(6)
	if not _failed:
		await _capture_title_screen_dry()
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
	_hud = _main.get_node("PassengerHud") as PassengerHud
	_hud.alert_settings_path = SETTINGS
	_hud.departures_settings_path = SETTINGS
	(_main.get_node("MoodOverlay") as MoodOverlay).settings_path = SETTINGS
	_cam = _main.get_node("TycoonCamera") as TycoonCamera
	_cam.settings_path = SETTINGS
	_day_night = _main.get_node("DayNightCycle") as DayNightCycle
	_day_night.settings_path = SETTINGS
	_weather = _main.get_node("WeatherCycle") as WeatherCycle
	_weather.settings_path = SETTINGS
	_visuals = _main.get_node("WeatherVisuals") as WeatherVisuals
	_pax_sim = _main.get_node("PassengerSim") as PassengerSim
	_pax_views = _main.get_node("PassengerViews") as PassengerViews

	root.add_child(_main)
	_clock.set_paused(true)
	await _frames(15)
	_hud.press_starter_terminal()
	var grid := (_main.get_node("BuildMode") as BuildMode).grid
	_terminal_center = _compute_terminal_center(grid)
	(_main.get_node("BuildMode") as BuildMode).set_tool(BuildMode.Tool.NONE)
	StaffTestKit.staff_all(_main.get_node("Staff") as StaffSim)
	var gate_desks := _main.get_node("GateDesks") as GateDesks
	var gids := gate_desks.gate_ids()
	var gate := String(gids[0]) if not gids.is_empty() else "A"
	var flights := _main.get_node("FlightSim") as FlightSim
	flights.open_airport()
	if flights.flight_ids().is_empty():
		flights.add_flight("UMBR1", FlightSim.schedule_starts(_clock.tick), gate)
	_clock.set_paused(false)
	for _i in 240:
		_clock.advance(SimClock.STEP)
	_spawn_umbrella_showcase()
	for _i in 12:
		_clock.advance(SimClock.STEP)
	_clock.set_paused(true)
	await _frames(6)
	for layer in _main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	await _frames(4)


func _spawn_umbrella_showcase() -> void:
	var flights := _main.get_node("FlightSim") as FlightSim
	var fid := ""
	for candidate in flights.flight_ids():
		fid = candidate
		break
	if fid == "":
		return
	var sidewalk_y := 0.0
	var spots: Array[Dictionary] = [
		{
			"kind": -1,
			"variant": 0,
			"x": -23.5,
			"z": -64.4,
			"dx": 1.0,
			"stage": Passenger.Stage.TO_ROAD_EXIT,
		},
		{
			"kind": SecurityLooks.Kind.CASE,
			"variant": 1,
			"x": -21.8,
			"z": -64.8,
			"dx": 1.0,
			"stage": Passenger.Stage.TO_ROAD_EXIT,
		},
		{
			"kind": SecurityLooks.Kind.SHOULDER,
			"variant": 0,
			"x": -20.9,
			"z": -64.8,
			"dx": 1.0,
			"stage": Passenger.Stage.TO_ROAD_EXIT,
		},
		{
			"kind": -1,
			"variant": 1,
			"x": -18.2,
			"z": -63.4,
			"dx": 0.0,
			"stage": Passenger.Stage.WAIT_CURB_PICKUP,
		},
		{
			"kind": SecurityLooks.Kind.ROLLER,
			"variant": 0,
			"x": -15.5,
			"z": -65.0,
			"dx": -1.0,
			"stage": Passenger.Stage.TO_ROAD_EXIT,
		},
	]
	var extra_indoor := 0
	var tc := (_main.get_node("BuildMode") as BuildMode).grid.world_to_cell(_terminal_center)
	for entry in spots:
		var want_kind := int(entry["kind"])
		var p: Passenger = null
		for _try in 120:
			var pid := _pax_sim.spawn_now(fid)
			if pid <= 0:
				break
			var cand := _pax_sim.get_passenger(pid)
			_pax_sim.entrance.forget(cand.id)
			if want_kind < 0:
				cand.carry_on = 0
				p = cand
				break
			cand.carry_on = 1
			if (
				SecurityLooks.bag_kind_for(_pax_sim, cand, 0) == want_kind
				and (
					want_kind == SecurityLooks.Kind.SHOULDER
					or SecurityLooks.hand_of(_pax_sim, cand, 0) == 0
				)
			):
				p = cand
				break
			if extra_indoor < 4:
				cand.carry_on = 0
				cand.cleared = true
				cand.stage = Passenger.Stage.TO_GATE
				cand.at = tc + Vector2i(extra_indoor - 1, 0)
				cand.clear_path()
				extra_indoor += 1
			else:
				cand.stage = Passenger.Stage.MADE
				_pax_sim._by_id.erase(cand.id)
				_pax_sim._passengers.erase(cand)
		if p == null:
			continue
		p.variant = int(entry["variant"])
		p.direction = Passenger.Direction.ARRIVING
		p.stage = entry["stage"] as Passenger.Stage
		var x0 := float(entry["x"])
		var z0 := float(entry["z"])
		var dx := float(entry["dx"])
		p.apron = (
			[
				Vector3(x0, sidewalk_y, z0),
				Vector3(x0 + dx * 18.0, sidewalk_y, z0 + (0.0 if absf(dx) > 0.1 else 0.5)),
			]
			as Array[Vector3]
		)
		p.apron_mm = 0 if absf(dx) > 0.1 else p.apron_total_mm()


func _set_camera_pose(focus: Vector3, dist: float, pitch_deg: float, yaw := 0.0) -> Camera3D:
	var cam := root.get_camera_3d()
	_expect(cam != null, "missing active Camera3D")
	if cam == null:
		return null
	if pitch_deg >= TycoonCamera.MIN_PITCH_DEGREES:
		_cam.set_process(true)
		_cam.position = focus
		_cam.yaw = yaw
		_cam.distance = dist
		_cam.set_pitch_degrees(pitch_deg)
		_cam._apply()
	else:
		_cam.set_process(false)
		var rad := deg_to_rad(pitch_deg)
		var off := Vector3(0.0, sin(rad) * dist, cos(rad) * dist).rotated(Vector3.UP, yaw)
		cam.global_position = focus + off
		cam.look_at(focus, Vector3.UP)
	return cam


func _check_in_frame(
	cam: Camera3D, world_pos: Vector3, label: String, check_occ := true
) -> Vector2:
	var vp_rect: Rect2 = cam.get_viewport().get_visible_rect().grow(-MARGIN_PX)
	var px: Vector2 = cam.unproject_position(world_pos)
	var ok := not cam.is_position_behind(world_pos) and vp_rect.has_point(px)
	var occluded := false
	if ok and check_occ:
		var space := _main.get_world_3d().direct_space_state
		if space != null:
			var from := cam.global_position
			var to := from.lerp(world_pos, 0.92)
			var query := PhysicsRayQueryParameters3D.create(from, to)
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				occluded = true
				ok = false
	_expect(ok, "%s out of frame or occluded at %s (occluded=%s)" % [label, px.round(), occluded])
	return px


func _save_shot(filename: String) -> Image:
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var out_path := OUT_DIR.path_join(filename)
	var err := img.save_png(out_path)
	_expect(err == OK, "failed saving %s (err=%d)" % [out_path, err])
	return img


func _mean_diff(a: Image, b: Image) -> float:
	if a == null or b == null or a.get_size() != b.get_size():
		return 0.0
	var total := 0.0
	var count := 0
	for y in range(0, a.get_height(), 8):
		for x in range(0, a.get_width(), 8):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			count += 1
	return total / float(maxi(count * 3, 1))


func _capture_cloudy_drift() -> void:
	_day_night.set_enabled(true, false)
	_day_night.set_preview_hour(13.5)
	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.CLOUDY_DRIFT, 0.0)
	_clock.set_paused(false)
	var cam := _set_camera_pose(Vector3(-8.0, 1.0, -175.0), 195.0, 22.0)
	await _frames(10)
	_clock.set_paused(true)
	if cam == null:
		return
	var term_px := _check_in_frame(cam, _terminal_center, "cloudy_drift terminal")
	var clouds := _visuals.cloud_nodes()
	var vis_cloud_px := Vector2(-1.0, -1.0)
	var visible_clouds := 0
	var vp_rect: Rect2 = cam.get_viewport().get_visible_rect().grow(-MARGIN_PX)
	for cloud in clouds:
		if not cloud.visible:
			continue
		var cpos := cloud.global_position + Vector3(0.0, 6.0, 0.0)
		var cpx := cam.unproject_position(cpos)
		if not cam.is_position_behind(cpos) and vp_rect.has_point(cpx):
			visible_clouds += 1
			if vis_cloud_px.x < 0.0:
				vis_cloud_px = cpx
	_expect(
		_visuals.clouds_root().visible and visible_clouds > 0, "no horizon cloud in cloudy_drift"
	)
	print(
		(
			(
				"PROBE plate=01_weather_cloudy_drift.png term_px=%s cloud_px=%s vis_clouds=%d cover=%.2f"
				+ " wetness=%.2f"
			)
			% [
				term_px.round(),
				vis_cloud_px.round(),
				visible_clouds,
				_weather.cloud_cover(),
				_weather.wetness(),
			]
		)
	)
	_save_shot("01_weather_cloudy_drift.png")


func _capture_rain_cutaway() -> void:
	_day_night.set_preview_hour(13.5)
	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.RAIN, 0.90)
	_clock.set_paused(false)
	var cam := _set_camera_pose(Vector3(-20.0, 0.8, -68.0), 28.0, 44.0)
	await _frames(10)
	_clock.set_paused(true)
	if cam == null:
		return
	var term_px := _check_in_frame(cam, _terminal_center, "rain_cutaway terminal", false)
	var sidewalk_px := _check_in_frame(
		cam, Vector3(-19.5, 1.0, -64.4), "rain_cutaway sidewalk", false
	)
	var cutoff := float(_visuals.rain_material().get_shader_parameter("indoor_cutoff_y"))
	var indoor_cnt := _visuals.indoor_mask().indoor_count()
	_expect(
		_visuals.rain_mesh().visible and _weather.rain_strength() > 0.5,
		"rain not visible in cutaway"
	)
	_expect(cutoff > 20.0 and indoor_cnt > 0, "indoor cutaway mask inactive")
	print(
		(
			(
				"PROBE plate=02_weather_rain_terminal_cutaway.png term_px=%s sidewalk_px=%s"
				+ " indoor_cells=%d cutoff_y=%.1f active_umbrellas=%d"
			)
			% [
				term_px.round(),
				sidewalk_px.round(),
				indoor_cnt,
				cutoff,
				_pax_views.umbrellas.active_count(),
			]
		)
	)
	_save_shot("02_weather_rain_terminal_cutaway.png")


func _capture_umbrellas_closeup() -> void:
	_day_night.set_preview_hour(13.5)
	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.RAIN, 0.90)
	_clock.set_paused(false)
	var cam := _set_camera_pose(Vector3(-19.8, 1.25, -64.4), 6.2, 19.0, -0.28)
	await _frames(10)
	_clock.set_paused(true)
	if cam == null:
		return
	var count := _pax_views.umbrellas.active_count()
	_expect(count >= 4, "expected >=4 active outdoor umbrellas in closeup, got %d" % count)
	var checked := 0
	for id in _pax_sim.passenger_ids():
		var umb := _pax_views.umbrellas.node_for(id)
		if umb == null or not umb.visible:
			continue
		var body := _pax_views.node_for(id)
		var arm := _pax_views.umbrellas.arm_for(id)
		var grip := _pax_views.carry_on_props().grip_of(body, arm)
		_expect(umb.global_basis.y.dot(Vector3.UP) > 0.9999, "umbrella shaft tilted for id %d" % id)
		_expect(
			umb.global_position.distance_to(grip) < 0.01,
			"umbrella unattached from grip for id %d" % id
		)
		_expect(
			umb.global_position.y + 0.45 > body.global_position.y + 1.96,
			(
				"canopy too low for id %d (rim=%.2f body=%.2f)"
				% [id, umb.global_position.y + 0.45, body.global_position.y]
			)
		)
		var px := _check_in_frame(
			cam, umb.global_position + Vector3(0.0, 0.35, 0.0), "umb_%d" % id, false
		)
		print(
			(
				"PROBE closeup_umbrella id=%d arm=%d pos=%s px=%s"
				% [id, arm, umb.global_position.snapped(Vector3.ONE * 0.01), px.round()]
			)
		)
		checked += 1
	_expect(checked >= 4, "closeup checked count=%d < 4" % checked)
	print("PROBE plate=03_weather_umbrellas_closeup.png active_umbrellas=%d" % count)
	_save_shot("03_weather_umbrellas_closeup.png")


func _capture_rain_airfield_wet_sheen() -> void:
	_day_night.set_preview_hour(15.2)
	var cam := _set_camera_pose(Vector3(-12.0, 0.5, -165.0), 140.0, 21.0)
	_weather.set_visuals_enabled(false, false)
	_clock.set_paused(false)
	await _frames(8)
	var dry_img := root.get_texture().get_image()
	dry_img.convert(Image.FORMAT_RGBA8)

	_weather.set_visuals_enabled(true, false)
	_weather.set_override(WeatherCycle.State.RAIN, 0.92)
	await _frames(10)
	_clock.set_paused(true)
	if cam == null:
		return
	var apron_px := _check_in_frame(cam, APRON_ANCHOR, "wet_sheen apron", false)
	var runway_px := _check_in_frame(cam, RUNWAY_ANCHOR, "wet_sheen runway", false)
	var wet_img := root.get_texture().get_image()
	wet_img.convert(Image.FORMAT_RGBA8)
	var diff := _mean_diff(dry_img, wet_img)
	_expect(diff > 0.02, "rain/wetness visual diff too small (%.4f)" % diff)
	var ground_wet := float(_visuals.ground_material().get_shader_parameter("weather_wetness"))
	var taxi_wet := float(_visuals.taxi_material().get_shader_parameter("weather_wetness"))
	var apron_wet := float(_visuals.apron_material().get_shader_parameter("weather_wetness"))
	_expect(
		ground_wet > 0.85 and taxi_wet > 0.85 and apron_wet > 0.85, "exterior wetness not applied"
	)
	print(
		(
			(
				"PROBE plate=04_weather_rain_airfield_wet_sheen.png apron_px=%s runway_px=%s"
				+ " wetness=%.2f/%.2f/%.2f diff_vs_dry=%.4f"
			)
			% [apron_px.round(), runway_px.round(), ground_wet, taxi_wet, apron_wet, diff]
		)
	)
	_save_shot("04_weather_rain_airfield_wet_sheen.png")


func _capture_title_screen_dry() -> void:
	var title := TitleScreen.new()
	root.add_child(title)
	await _frames(10)
	var ground_shared := float(
		AirfieldBackdrop.GROUND_MATERIAL.get_shader_parameter("weather_wetness")
	)
	var taxi_shared := float(TaxiPaving.MATERIAL.get_shader_parameter("weather_wetness"))
	var apron_shared := float(
		OwnedPaving.APRON_CONCRETE_MATERIAL.get_shader_parameter("weather_wetness")
	)
	_expect(
		(
			is_zero_approx(ground_shared)
			and is_zero_approx(taxi_shared)
			and is_zero_approx(apron_shared)
		),
		"shared .tres materials mutated during rain gameplay"
	)
	var bd := title.find_child("TitleBackdrop", true, false) as TitleBackdrop
	var sub_vp := bd.subviewport() if bd != null else null
	var bd_cam := bd.camera() if bd != null else null
	_expect(bd != null and sub_vp != null and bd_cam != null, "missing TitleBackdrop camera")
	if bd_cam != null:
		var rect := sub_vp.get_visible_rect().grow(-10.0)
		var px := bd_cam.unproject_position(Vector3(0.0, 2.0, -75.0))
		_expect(
			not bd_cam.is_position_behind(Vector3(0.0, 2.0, -75.0)) and rect.has_point(px),
			"TitleBackdrop terminal out of frame at %s" % px.round()
		)
		print(
			(
				"PROBE plate=05_weather_title_screen_dry.png title_px=%s shared_wet=%.2f/%.2f/%.2f"
				% [px.round(), ground_shared, taxi_shared, apron_shared]
			)
		)
	_save_shot("05_weather_title_screen_dry.png")
	title.queue_free()
	await _frames(4)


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
