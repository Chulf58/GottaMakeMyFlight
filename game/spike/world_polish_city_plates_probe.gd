extends SceneTree
## Windowed Vulkan probe capturing the expanded 4x5 SE Toon City skyline,
## lively city street intersection closeup, and airport approach boulevard.
## DO NOT launch while another windowed Godot holds the slot.

const OUT_DIR := "C:/Users/chulf/Gotta-make-my-flight/tools/blender/out/world_polish_city"
const MAIN_SCENE := "res://main/main.tscn"
const MARGIN_PX := 6.0
const HANG_LIMIT_MS := 120000
const GLASS := "res://assets/materials/tp_glass.tres"

var _failed := false
var _stage := "init"
var _heartbeat_ms := 0
var _guard_mutex := Mutex.new()
var _guard_stop := false
var _guard: Thread
var _main: Node3D
var _clock: SimClock
var _landside: LandsideSim
var _views: LandsideViews
var _hud: PassengerHud
var _rig: TycoonCamera
var _cam: Camera3D


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_beat("init")
	_guard = Thread.new()
	_guard.start(_watch)
	_run.call_deferred()


func _process(_delta: float) -> bool:
	_beat(_stage)
	return false


func _beat(stage: String) -> void:
	_guard_mutex.lock()
	_stage = stage
	_heartbeat_ms = Time.get_ticks_msec()
	_guard_mutex.unlock()


func _watch() -> void:
	while true:
		OS.delay_msec(500)
		_guard_mutex.lock()
		var stop := _guard_stop
		var idle_ms := Time.get_ticks_msec() - _heartbeat_ms
		var stage := _stage
		_guard_mutex.unlock()
		if stop:
			return
		if idle_ms > HANG_LIMIT_MS:
			print("PROBE_INVALID hang stage=%s no heartbeat for %d ms" % [stage, idle_ms])
			OS.crash("world polish city plates probe hung")


func _run() -> void:
	await _boot()
	await _plate_skyline_wide()
	await _plate_street_closeup()
	await _plate_approach_boulevard()
	_guard_mutex.lock()
	_guard_stop = true
	_guard_mutex.unlock()
	_guard.wait_to_finish()
	print("PROBE done failed=%s" % _failed)
	quit(1 if _failed else 0)


func _invalid(msg: String) -> void:
	print("PROBE_INVALID ", msg)
	_failed = true


func _boot() -> void:
	_beat("boot")
	randomize()
	_main = (load(MAIN_SCENE) as PackedScene).instantiate()
	_clock = _main.get_node("SimClock")
	var sim_seed := randi()
	_clock.seed_rng(sim_seed)
	print("PROBE sim_seed=%d" % sim_seed)
	root.add_child(_main)
	_clock.set_process(false)
	_landside = _main.get_node("LandsideSim")
	_views = _main.get_node("LandsideViews")
	_hud = _main.get_node("PassengerHud")
	_rig = _main.get_node("TycoonCamera")
	_cam = _main.get_node("TycoonCamera/Camera3D")
	var mode: BuildMode = _main.get_node("BuildMode")
	(mode.get_node("Ghost") as Node3D).visible = false
	_hud.press_starter_terminal()
	_landside.build_curb(0)
	_landside.build_lot(0)
	_landside.build_lot(1)
	await _frames(10)


func _aim(
	label: String, focus: Vector3, distance: float, yaw: float, step: TycoonCamera.AngleStep
) -> void:
	_beat(label)
	_rig.stop_follow()
	_rig.set_angle_step(step)
	_rig.position = focus
	_rig.yaw = yaw
	_rig.distance = distance
	_rig.zoom(1.0)
	await create_timer(0.8).timeout
	await _frames(4)
	_views.draw()
	await _rebuild_colliders()


func _plate_skyline_wide() -> void:
	var front_b := _dressing().find_child("SE_R1_Brownstone_C1", true, false) as Node3D
	var sky_c := _dressing().find_child("SE_R5_Skyscraper_2", true, false) as Node3D
	await _aim("skyline_wide", Vector3(255.0, 2.0, 108.0), 300.0, -2.35, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("skyline_wide/front_brownstone", _aabb_of(front_b))
	ok = _prove_in_frame("skyline_wide/skyscraper", _aabb_of(sky_c)) and ok
	ok = _prove_visible("skyline_wide/front_brownstone", front_b) and ok
	ok = _prove_visible("skyline_wide/skyscraper", sky_c) and ok
	_save(
		await _grab(),
		"01_se_city_skyline_wide.png" if ok else "01_se_city_skyline_wide_INVALID.png"
	)


func _plate_street_closeup() -> void:
	var car := _dressing().find_child("SE_Car_R1_1", true, false) as Node3D
	var umbrella := _dressing().find_child("SE_Plaza_1_Umbrella0", true, false) as Node3D
	var shop := _dressing().find_child("SE_R1_Shop_C1", true, false) as Node3D
	await _aim("street_closeup", Vector3(216.0, 1.0, 44.0), 68.0, -1.30, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("street_closeup/car", _aabb_of(car))
	ok = _prove_in_frame("street_closeup/umbrella", _aabb_of(umbrella)) and ok
	ok = _prove_in_frame("street_closeup/shop", _aabb_of(shop)) and ok
	ok = _prove_visible("street_closeup/car", car) and ok
	ok = _prove_visible("street_closeup/umbrella", umbrella) and ok
	_save(
		await _grab(),
		"02_se_city_street_closeup.png" if ok else "02_se_city_street_closeup_INVALID.png"
	)


func _plate_approach_boulevard() -> void:
	var sign_w := _dressing().find_child("SpurSign_W", true, false) as Node3D
	var lamp_e := _dressing().find_child("SpurLampE_14", true, false) as Node3D
	await _aim("approach", Vector3(165.0, 1.0, -24.0), 95.0, -2.05, TycoonCamera.AngleStep.LOW)
	var ok := _prove_in_frame("approach/spur_sign", _aabb_of(sign_w))
	ok = _prove_in_frame("approach/spur_lamp", _aabb_of(lamp_e)) and ok
	ok = _prove_visible("approach/spur_sign", sign_w) and ok
	ok = _prove_visible("approach/spur_lamp", lamp_e) and ok
	_save(
		await _grab(),
		"03_airport_approach_boulevard.png" if ok else "03_airport_approach_boulevard_INVALID.png"
	)


func _dressing() -> LandsideStreetDressing:
	return _views.places().street_dressing()


func _frames(count: int) -> void:
	for i in count:
		await process_frame
	await RenderingServer.frame_post_draw


func _grab() -> Image:
	await _frames(4)
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _save(img: Image, file: String) -> void:
	var path := OUT_DIR.path_join(file)
	if img.save_png(path) != OK:
		_invalid("could not save %s" % path)
		return
	print("PLATE saved %s size=%s" % [path, img.get_size()])


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		out.append(mi)
	return out


func _aabb_of(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in _meshes(node):
		if not mi.is_visible_in_tree():
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _opaque_faces(mi: MeshInstance3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	if mi.mesh == null:
		return faces
	for i in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(i)
		if mat != null and mat.resource_path == GLASS:
			continue
		var arrays := mi.mesh.surface_get_arrays(i)
		var verts_any: Variant = arrays[Mesh.ARRAY_VERTEX]
		if verts_any == null:
			continue
		var verts: PackedVector3Array = verts_any
		var index_any: Variant = arrays[Mesh.ARRAY_INDEX]
		var index: PackedInt32Array = PackedInt32Array() if index_any == null else index_any
		if index.is_empty():
			faces.append_array(verts)
		else:
			for k in index:
				faces.append(verts[k])
	return faces


func _rebuild_colliders() -> void:
	for body in _main.find_children("ProbeBody", "StaticBody3D", true, false):
		body.free()
	for mi in _meshes(_main):
		if mi.mesh == null or mi.skin != null or not mi.is_visible_in_tree() or _dropped(mi):
			continue
		var faces := _opaque_faces(mi)
		if faces.is_empty():
			continue
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape.backface_collision = true
		var shape_node := CollisionShape3D.new()
		shape_node.shape = shape
		var body := StaticBody3D.new()
		body.name = "ProbeBody"
		body.add_child(shape_node)
		mi.add_child(body)
	await physics_frame
	await physics_frame


func _dropped(mi: MeshInstance3D) -> bool:
	for i in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(i) as ShaderMaterial
		if mat != null:
			var amount: Variant = mat.get_shader_parameter("dissolve")
			if amount != null and float(amount) >= 0.99:
				return true
	return false


func _prove_in_frame(label: String, box: AABB) -> bool:
	var rect := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(-MARGIN_PX)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in 8:
		var p := box.get_endpoint(i)
		if _cam.is_position_behind(p):
			_invalid("%s: a corner is behind the camera" % label)
			return false
		var s := _cam.unproject_position(p)
		lo = lo.min(s)
		hi = hi.max(s)
	var ok := rect.has_point(lo) and rect.has_point(hi)
	print("INFRAME %s screen=(%.0f,%.0f)-(%.0f,%.0f) ok=%s" % [label, lo.x, lo.y, hi.x, hi.y, ok])
	if not ok:
		_invalid("%s: projected bounds leave viewport" % label)
	return ok


func _prove_visible(label: String, subject: Node3D) -> bool:
	var targets: Array[Vector3] = []
	for mi in _meshes(subject):
		if not mi.is_visible_in_tree():
			continue
		var faces := _opaque_faces(mi)
		var facing: Array[Vector3] = []
		for i in range(0, faces.size() - 2, 3):
			var a: Vector3 = mi.global_transform * faces[i]
			var b: Vector3 = mi.global_transform * faces[i + 1]
			var c: Vector3 = mi.global_transform * faces[i + 2]
			var mid := (a + b + c) / 3.0
			if (b - a).cross(c - a).dot(_cam.global_position - mid) < 0.0:
				facing.append(mid)
		var step := maxi(1, floori(facing.size() / 12.0))
		for i in range(0, facing.size(), step):
			targets.append(facing[i])
	var space := _cam.get_world_3d().direct_space_state
	var hits := 0
	for t in targets:
		var from := _cam.global_position
		var q := PhysicsRayQueryParameters3D.create(from, t + (t - from).normalized() * 0.05)
		var hit := space.intersect_ray(q)
		if hit and subject.is_ancestor_of(hit.collider):
			hits += 1
	var ok := hits > 0 and hits * 2 >= targets.size()
	print("VISIBLE %s ray_hits=%d/%d ok=%s" % [label, hits, targets.size(), ok])
	if not ok:
		_invalid("%s: occluded (%d/%d rays)" % [label, hits, targets.size()])
	return ok
