extends SceneTree
## Windowed Vulkan verification plates for Toon Series Batch 1B exterior assets.
##
## Run from repo root (under atomic .windowed.lock):
##   tools/godot.sh --display-driver windows --rendering-driver vulkan \
##     --audio-driver Dummy --path game -s res://spike/toon_batch1b_plates_probe.gd

const MAIN_SCENE := "res://main/main.tscn"
const OUT_REL := "res://../tools/blender/out/toon_batch1b"
const MARGIN_PX := 8.0

var _out_dir := ""
var _failed := false
var _main: Node3D
var _cam: Camera3D


func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path(OUT_REL).simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	_run.call_deferred()


func _run() -> void:
	randomize()
	var world_seed := randi()
	print("PROBE world_seed=%d" % world_seed)
	_main = (load(MAIN_SCENE) as PackedScene).instantiate() as Node3D
	var clock: SimClock = _main.get_node("SimClock")
	clock.seed_rng(world_seed)
	root.add_child(_main)
	await _frames(6)

	clock.set_paused(true)
	clock.set_process(false)
	for layer in _main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var mode := _main.get_node("BuildMode") as BuildMode
	(mode.get_node("Ghost") as Node3D).visible = false

	var landside: LandsideSim = _main.get_node("LandsideSim")
	var views: LandsideViews = _main.get_node("LandsideViews")
	landside.build_curb(0)
	_spawn_demo_vehicles(landside, views)

	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.far = 1600.0
	_main.add_child(_cam)
	_cam.make_current()
	_add_colliders(_main)
	await _frames(4)

	await _plate_01_landside_and_forecourt(views)
	await _plate_02_airside_cargo_yard()
	await _plate_03_airside_apron_wide()
	print("PROBE done failed=%s" % _failed)
	quit(1 if _failed else 0)


func _spawn_demo_vehicles(landside: LandsideSim, views: LandsideViews) -> void:
	var bus_id := landside.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], true
	)
	var bus := landside.get_vehicle(bus_id)
	bus.lane = LandsideVehicle.Lane.BUS_STOP
	bus.pos_mm = landside.paths.bus_stop_stand
	bus.stage = LandsideVehicle.Stage.DWELL

	var spots := [
		[LandsideVehicle.Kind.CAR, 3, LandsideVehicle.Lane.BERTH, 0],
		[LandsideVehicle.Kind.CAR, 4, LandsideVehicle.Lane.BERTH, 1],
		[LandsideVehicle.Kind.CAR, 5, LandsideVehicle.Lane.BERTH, 2],
		[LandsideVehicle.Kind.TAXI, 1, LandsideVehicle.Lane.BERTH, 3],
	]
	for item in spots:
		var vid := landside.add_vehicle(item[0], LandsideVehicle.Intent.DROP, [] as Array[int])
		var v := landside.get_vehicle(vid)
		# Set id offset so LandsideViews picks distinct Toon City cars and taxis.
		v.lane = item[2]
		v.stop = item[3]
		v.pos_mm = landside.paths.berth_stand[item[3]]
		v.stage = LandsideVehicle.Stage.DWELL
	var road_car_id := landside.add_vehicle(
		LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var road_car := landside.get_vehicle(road_car_id)
	road_car.lane = LandsideVehicle.Lane.ROAD_IN
	road_car.pos_mm = LandsideDefinition.mm_along(
		landside.definition.road_in, Vector3(32.0, 0.1, -55.0)
	)
	road_car.stage = LandsideVehicle.Stage.DRIVE
	landside._rederive()
	views.snap()


func _plate_01_landside_and_forecourt(views: LandsideViews) -> void:
	var dressing := views.places().street_dressing()
	var bike := dressing.find_child("ForecourtBikeStand_West", true, false) as Node3D
	var umbrella_mid := dressing.find_child("ForecourtUmbrella_Mid", true, false) as Node3D
	var umbrella_east := dressing.find_child("ForecourtPatioUmbrella_East", true, false) as Node3D
	var hydrant_w := dressing.find_child("ForecourtHydrant_West", true, false) as Node3D
	var hydrant_e := dressing.find_child("ForecourtHydrant_East", true, false) as Node3D
	await _shoot(
		"01_landside_vehicles_and_forecourt.png",
		Vector3(0.0, 22.0, -11.0),
		Vector3(0.0, 0.8, -56.5),
		[
			bike.global_position + Vector3(0.0, 0.4, 0.0),
			umbrella_mid.global_position + Vector3(0.0, 1.2, 0.0),
			umbrella_east.global_position + Vector3(0.0, 1.2, 0.0),
			hydrant_w.global_position + Vector3(0.0, 0.45, 0.0),
			hydrant_e.global_position + Vector3(0.0, 0.45, 0.0),
			Vector3(-27.0, 1.5, -55.6),
			Vector3(16.75, 1.0, -57.2),
		]
	)


func _plate_02_airside_cargo_yard() -> void:
	await _shoot(
		"02_airside_cargo_yard_closeup.png",
		Vector3(-54.0, 15.0, -404.0),
		Vector3(-54.5, 1.0, -429.5),
		[
			Vector3(-64.0, 1.2, -435.5),
			Vector3(-57.0, 1.2, -435.5),
			Vector3(-50.0, 1.2, -435.5),
			Vector3(-43.0, 0.6, -435.5),
			Vector3(-62.5, 1.2, -424.5),
			Vector3(-45.5, 1.2, -425.0),
			Vector3(-52.0, 0.5, -429.5),
		]
	)


func _plate_03_airside_apron_wide() -> void:
	await _shoot(
		"03_airside_apron_wide.png",
		Vector3(0.0, 92.0, -238.0),
		Vector3(0.0, 4.0, -418.0),
		[
			Vector3(-126.0, 12.0, -415.0),
			Vector3(-114.0, 1.0, -396.5),
			Vector3(-92.0, 20.0, -422.0),
			Vector3(-57.0, 1.2, -435.5),
			Vector3(12.0, 16.0, -390.0),
			Vector3(74.0, 2.0, -397.0),
			Vector3(96.0, 2.0, -397.5),
			Vector3(120.5, 0.5, -395.5),
		]
	)


func _shoot(filename: String, eye: Vector3, target: Vector3, pts: Array) -> void:
	_cam.look_at_from_position(eye, target, Vector3.UP)
	await _frames(4)
	var rect := get_root().get_visible_rect()
	var space := _cam.get_world_3d().direct_space_state
	var ok := true
	for pt: Vector3 in pts:
		if _cam.is_position_behind(pt):
			_invalid("%s subject %s behind camera" % [filename, pt])
			ok = false
			continue
		var uv := _cam.unproject_position(pt)
		var in_bounds := (
			uv.x >= MARGIN_PX
			and uv.y >= MARGIN_PX
			and uv.x <= rect.size.x - MARGIN_PX
			and uv.y <= rect.size.y - MARGIN_PX
		)
		print("IN_FRAME %s pt=%s uv=(%.1f,%.1f) ok=%s" % [filename, pt, uv.x, uv.y, in_bounds])
		if not in_bounds:
			_invalid("%s subject %s outside viewport margin" % [filename, pt])
			ok = false
		var q := PhysicsRayQueryParameters3D.create(eye, pt + (eye - pt).normalized() * 0.5)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			if hit_pos.distance_to(pt) > 2.5:
				_invalid("%s occluded at %s near %s" % [filename, hit_pos, pt])
				ok = false
	if not ok:
		return
	var img := get_root().get_texture().get_image()
	var path := _out_dir.path_join(filename)
	var err := img.save_png(path)
	if err != OK:
		_invalid("save failed %s err=%d" % [path, err])
	else:
		print("PLATE saved %s" % path)


func _invalid(msg: String) -> void:
	print("PROBE_INVALID ", msg)
	_failed = true


func _frames(count: int) -> void:
	for _i in count:
		await process_frame
	await RenderingServer.frame_post_draw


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
