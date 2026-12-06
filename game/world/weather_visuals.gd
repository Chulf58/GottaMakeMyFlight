class_name WeatherVisuals
extends Node3D
## Drives per-scene duplicated exterior shader materials (Ground, TaxiPaving,
## RunwayView, OperationsApron, OperationsConnectors, OwnedPaving), the BuildGrid R8 indoor-clipped
## rain-streak MultiMeshInstance3D, and drifting distant horizon Toon clouds
## from WeatherCycle without ever mutating shared .tres resources.

const RAIN_SHADER := preload("res://shaders/weather_rain_streak.gdshader")
const CLOUD_SCENES: Array[PackedScene] = [
	preload("res://assets/toon_city/tc_cloud_1a.glb"),
	preload("res://assets/toon_city/tc_cloud_1b.glb"),
]
const RAIN_COUNT := 1050
const RAIN_STREAK_SIZE := Vector2(0.048, 1.25)
const RAIN_VOLUME_XZ := 72.0
const RAIN_MIN_Y := 0.4
const RAIN_MAX_Y := 24.4
const RAIN_HEIGHT_M := 24.0
const RAIN_FALL_MPS := 18.0
const RAIN_SLANT_DEG := 6.0
const RAIN_VISIBLE_THRESHOLD := 0.01
const MAX_VISUAL_SPEED_SCALE := 2.5
const FAST_FORWARD_THRESHOLD := 10
const CUTAWAY_LOW_DIST := 102.0
const CUTAWAY_HIGH_DIST := 118.0
const CUTAWAY_INDOOR_Y := 32.0
const ROOF_INDOOR_Y := 6.5

const CLOUD_COUNT := 16
const CLOUD_CENTER := Vector3(0.0, 0.0, -80.0)
const CLOUD_BASE_RADIUS_MIN := 415.0
const CLOUD_BASE_RADIUS_MAX := 495.0
const CLOUD_MIN_Y := 70.0
const CLOUD_MAX_Y := 88.0
const CLOUD_DRIFT_SPAN_M := 80.0
const CLOUD_DRIFT_MPS := 1.6
const CLOUD_VISIBLE_THRESHOLD := 0.05

@export var weather_cycle: WeatherCycle
@export var clock: SimClock
@export var ground: MeshInstance3D
@export var airfield_backdrop: AirfieldBackdrop
@export var airside: Airside
@export var runway_view: RunwayView
@export var owned_paving: OwnedPaving
@export var build_mode: BuildMode
@export var camera: TycoonCamera

var grid_override: BuildGrid

var _ground_mat: ShaderMaterial
var _taxi_mat: ShaderMaterial
var _apron_mat: ShaderMaterial
var _rain_mat: ShaderMaterial
var _rain_mesh: MultiMeshInstance3D
var _indoor_mask := WeatherIndoorMask.new()
var _mask_bound := false
var _rain_seeds: Array[Vector4] = []
var _rain_alphas: PackedFloat32Array = PackedFloat32Array()
var _rain_fall_y := 0.0
var _rain_drift_xz := Vector2.ZERO

var _clouds_root: Node3D
var _cloud_entries: Array[Dictionary] = []
var _cloud_travel := 0.0

var _last_paving_mesh_id := 0
var _last_shoulders_mesh_id := 0
var _last_runway_child_id := 0
var _operations_apron_bound := false
var _operations_connectors_bound := false
var _tracked_land: LandPlots
var _first_lot_mesh: MeshInstance3D


func _ready() -> void:
	_build_rain_system()
	_build_clouds()
	_refresh_exterior_materials()
	_apply_weather_now(0.0)


func _exit_tree() -> void:
	if is_instance_valid(_tracked_land) and _tracked_land.changed.is_connected(_on_land_changed):
		_tracked_land.changed.disconnect(_on_land_changed)
	_tracked_land = null
	_first_lot_mesh = null


func _process(delta: float) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	_refresh_exterior_materials()
	_apply_weather_now(delta)
	HitchLog.add_span(HitchLog.Span.WEATHER_VIS, Time.get_ticks_usec() - hitch_t0)


func ground_material() -> ShaderMaterial:
	return _ground_mat


func taxi_material() -> ShaderMaterial:
	return _taxi_mat


func apron_material() -> ShaderMaterial:
	return _apron_mat


func rain_mesh() -> MultiMeshInstance3D:
	return _rain_mesh


func rain_material() -> ShaderMaterial:
	return _rain_mat


func indoor_mask() -> WeatherIndoorMask:
	return _indoor_mask


func clouds_root() -> Node3D:
	return _clouds_root


func cloud_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for entry in _cloud_entries:
		var node := entry["node"] as Node3D
		if is_instance_valid(node):
			out.append(node)
	return out


func duplicated_material_count() -> int:
	return int(_ground_mat != null) + int(_taxi_mat != null) + int(_apron_mat != null)


func _apply_weather_now(real_delta: float) -> void:
	var wetness := weather_cycle.wetness() if is_instance_valid(weather_cycle) else 0.0
	var clouds := weather_cycle.cloud_cover() if is_instance_valid(weather_cycle) else 0.0
	var offset := weather_cycle.cloud_offset() if is_instance_valid(weather_cycle) else Vector2.ZERO

	for mat: ShaderMaterial in [_ground_mat, _taxi_mat, _apron_mat]:
		if mat != null:
			mat.set_shader_parameter("weather_wetness", wetness)
			mat.set_shader_parameter("weather_cloud_shadow", clouds)
			mat.set_shader_parameter("weather_cloud_offset", offset)

	if _ground_mat != null:
		var rwy_half: Variant = AirfieldBackdrop.GROUND_MATERIAL.get_shader_parameter(
			"runway_half_length"
		)
		if rwy_half != null:
			_ground_mat.set_shader_parameter("runway_half_length", float(rwy_half))

	_update_rain(real_delta)
	_update_clouds(real_delta, clouds)


func _refresh_exterior_materials() -> void:
	_ensure_ground_material()
	_ensure_taxi_materials()
	_ensure_apron_materials()


func _ensure_ground_material() -> void:
	if not is_instance_valid(ground):
		return
	if _ground_mat == null:
		var src := ground.get_surface_override_material(0) as ShaderMaterial
		if src == null and ground.mesh != null and ground.mesh.get_surface_count() > 0:
			src = ground.mesh.surface_get_material(0) as ShaderMaterial
		if src == null:
			src = AirfieldBackdrop.GROUND_MATERIAL
		_ground_mat = src.duplicate() as ShaderMaterial
	if ground.get_surface_override_material(0) != _ground_mat:
		ground.set_surface_override_material(0, _ground_mat)


func _ensure_taxi_materials() -> void:
	if _taxi_mat == null:
		_taxi_mat = TaxiPaving.MATERIAL.duplicate() as ShaderMaterial
	if is_instance_valid(airside) and is_instance_valid(airside.paving):
		var paving := airside.paving
		var p_id := paving.mesh.get_instance_id() if paving.mesh != null else 0
		if p_id != _last_paving_mesh_id:
			_last_paving_mesh_id = p_id
			_override_taxi_surfaces(paving)
		var shoulders := paving.get_node_or_null("Shoulders") as MeshInstance3D
		if shoulders != null:
			var s_id := shoulders.mesh.get_instance_id() if shoulders.mesh != null else 0
			if s_id != _last_shoulders_mesh_id:
				_last_shoulders_mesh_id = s_id
				_override_taxi_surfaces(shoulders)
	if is_instance_valid(runway_view):
		var child := runway_view.get_child(0) if runway_view.get_child_count() > 0 else null
		var c_id := child.get_instance_id() if child != null else 0
		if c_id != _last_runway_child_id:
			_last_runway_child_id = c_id
			if child is MeshInstance3D:
				_override_taxi_surfaces(child as MeshInstance3D)
	if is_instance_valid(airfield_backdrop):
		if not _operations_apron_bound:
			var ops := (
				airfield_backdrop.find_child("OperationsApron", true, false) as MeshInstance3D
			)
			if ops != null:
				_override_taxi_surfaces(ops)
				_operations_apron_bound = true
		if not _operations_connectors_bound:
			var conn := (
				airfield_backdrop.find_child("OperationsConnectors", true, false) as MeshInstance3D
			)
			if conn != null:
				_override_taxi_surfaces(conn)
				_operations_connectors_bound = true


func _override_taxi_surfaces(mi: MeshInstance3D) -> void:
	if mi == null or mi.mesh == null:
		return
	var taxi_shader := TaxiPaving.MATERIAL.shader
	for s in mi.mesh.get_surface_count():
		var surf_mat := mi.mesh.surface_get_material(s)
		if (
			surf_mat == TaxiPaving.MATERIAL
			or (surf_mat is ShaderMaterial and (surf_mat as ShaderMaterial).shader == taxi_shader)
		):
			mi.set_surface_override_material(s, _taxi_mat)


func _ensure_apron_materials() -> void:
	if not is_instance_valid(owned_paving) or not is_instance_valid(owned_paving.site):
		return
	if _apron_mat == null:
		_apron_mat = OwnedPaving.APRON_CONCRETE_MATERIAL.duplicate() as ShaderMaterial
	var cur_land := owned_paving.land
	if cur_land != _tracked_land:
		if (
			is_instance_valid(_tracked_land)
			and _tracked_land.changed.is_connected(_on_land_changed)
		):
			_tracked_land.changed.disconnect(_on_land_changed)
		_tracked_land = cur_land
		if (
			is_instance_valid(_tracked_land)
			and not _tracked_land.changed.is_connected(_on_land_changed)
		):
			_tracked_land.changed.connect(_on_land_changed)
		_bind_apron_lot_meshes()
		return
	if not is_instance_valid(_first_lot_mesh) or _first_lot_mesh.material_override != _apron_mat:
		_bind_apron_lot_meshes()


func _on_land_changed() -> void:
	_bind_apron_lot_meshes()
	_bind_apron_lot_meshes.call_deferred()


func _bind_apron_lot_meshes() -> void:
	if not is_instance_valid(owned_paving) or not is_instance_valid(owned_paving.site):
		return
	_first_lot_mesh = null
	for node in owned_paving.site.find_children(
		OwnedPaving.PREFIX + "*", "MeshInstance3D", true, false
	):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.material_override = _apron_mat
			if _first_lot_mesh == null:
				_first_lot_mesh = mi


func _build_rain_system() -> void:
	_rain_mat = ShaderMaterial.new()
	_rain_mat.shader = RAIN_SHADER
	_rain_mat.set_shader_parameter("streak_color", Color(0.86, 0.93, 1.0, 1.0))
	_rain_mat.set_shader_parameter("rain_alpha", 0.0)
	_rain_mat.set_shader_parameter("indoor_cutoff_y", CUTAWAY_INDOOR_Y)

	var quad := QuadMesh.new()
	quad.size = RAIN_STREAK_SIZE

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = RAIN_COUNT

	_rain_seeds.clear()
	_rain_alphas.resize(RAIN_COUNT)
	for i in RAIN_COUNT:
		var sx := _hash01(i * 4 + 1)
		var sy := _hash01(i * 4 + 2)
		var sz := _hash01(i * 4 + 3)
		var sc := lerpf(0.82, 1.24, _hash01(i * 4 + 4))
		var alpha := lerpf(0.62, 1.0, _hash01(i * 7 + 5))
		_rain_seeds.append(Vector4(sx, sy, sz, sc))
		_rain_alphas[i] = alpha
		mm.set_instance_color(i, Color(1.0, 1.0, 1.0, alpha))

	_rain_mesh = MultiMeshInstance3D.new()
	_rain_mesh.name = "RainStreaks"
	_rain_mesh.multimesh = mm
	_rain_mesh.material_override = _rain_mat
	_rain_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_mesh.custom_aabb = AABB(Vector3(-800.0, -10.0, -800.0), Vector3(1600.0, 60.0, 1600.0))
	_rain_mesh.visible = false
	add_child(_rain_mesh)


func _update_rain(real_delta: float) -> void:
	var grid: BuildGrid = (
		grid_override
		if grid_override != null
		else (build_mode.grid if is_instance_valid(build_mode) else null)
	)
	if _indoor_mask.refresh(grid) or not _mask_bound:
		_indoor_mask.apply_to_material(_rain_mat)
		_mask_bound = true

	var strength := weather_cycle.rain_strength() if is_instance_valid(weather_cycle) else 0.0
	if strength <= RAIN_VISIBLE_THRESHOLD:
		_rain_mesh.visible = false
		return

	_rain_mesh.visible = true
	_rain_mat.set_shader_parameter("rain_alpha", lerpf(0.20, 0.70, strength))
	_rain_mat.set_shader_parameter("indoor_cutoff_y", _indoor_cutoff_y())

	var dt := _clamped_visual_delta(real_delta)
	var wind_dir := _wind_dir()
	var slant_rad := deg_to_rad(RAIN_SLANT_DEG)
	var wind_mps := RAIN_FALL_MPS * tan(slant_rad)
	_rain_fall_y = fposmod(_rain_fall_y + RAIN_FALL_MPS * dt, RAIN_HEIGHT_M)
	_rain_drift_xz = Vector2(
		fposmod(_rain_drift_xz.x + wind_dir.x * wind_mps * dt, RAIN_VOLUME_XZ),
		fposmod(_rain_drift_xz.y + wind_dir.y * wind_mps * dt, RAIN_VOLUME_XZ)
	)

	var focus := _focus_xz()
	var half := RAIN_VOLUME_XZ * 0.5
	var cam_fwd := _camera_horizontal_forward()
	var rain_up := (
		Vector3(-wind_dir.x * tan(slant_rad), 1.0, -wind_dir.y * tan(slant_rad)).normalized()
	)
	var to_cam := -cam_fwd
	var right := rain_up.cross(to_cam)
	if right.length_squared() < 0.0001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var forward := right.cross(rain_up).normalized()
	var base_basis := Basis(right, rain_up, forward)

	var dist_w := clampf((camera.distance if is_instance_valid(camera) else 60.0) / 48.0, 1.0, 2.5)
	var mm := _rain_mesh.multimesh
	for i in RAIN_COUNT:
		var seed_v := _rain_seeds[i]
		var wx := (
			focus.x
			+ (
				fposmod(
					seed_v.x * RAIN_VOLUME_XZ + _rain_drift_xz.x - focus.x + half, RAIN_VOLUME_XZ
				)
				- half
			)
		)
		var wz := (
			focus.y
			+ (
				fposmod(
					seed_v.z * RAIN_VOLUME_XZ + _rain_drift_xz.y - focus.y + half, RAIN_VOLUME_XZ
				)
				- half
			)
		)
		var wy := RAIN_MIN_Y + fposmod(seed_v.y * RAIN_HEIGHT_M - _rain_fall_y, RAIN_HEIGHT_M)
		var xform := Transform3D(
			base_basis.scaled_local(Vector3(dist_w, seed_v.w, 1.0)), Vector3(wx, wy, wz)
		)
		mm.set_instance_transform(i, xform)


func _build_clouds() -> void:
	_clouds_root = Node3D.new()
	_clouds_root.name = "HorizonClouds"
	_clouds_root.visible = false
	add_child(_clouds_root)

	var wind_dir := _wind_dir()
	var base_yaw := atan2(wind_dir.x, wind_dir.y)
	for i in CLOUD_COUNT:
		var t := float(i) / float(CLOUD_COUNT)
		# Bias angles smoothly around the horizon with rich north/NW/NE coverage.
		var angle := (
			lerpf(-1.95, 1.95, float(i) / 9.0)
			if i < 10
			else PI + lerpf(-1.05, 1.05, float(i - 10) / 5.0)
		)
		var rad := lerpf(CLOUD_BASE_RADIUS_MIN, CLOUD_BASE_RADIUS_MAX, _hash01(i * 5 + 11))
		var y := lerpf(CLOUD_MIN_Y, CLOUD_MAX_Y, _hash01(i * 5 + 17))
		var base_pos := CLOUD_CENTER + Vector3(sin(angle) * rad, y, -cos(angle) * rad)
		var scene := CLOUD_SCENES[i % CLOUD_SCENES.size()]
		var cloud := scene.instantiate() as Node3D
		cloud.name = "HorizonCloud_%02d" % i
		_disable_shadows(cloud)
		var sx := lerpf(2.3, 3.4, _hash01(i * 5 + 23))
		var sy := lerpf(1.6, 2.2, _hash01(i * 5 + 29))
		var sz := lerpf(2.1, 3.2, _hash01(i * 5 + 31))
		var base_scale := Vector3(sx, sy, sz)
		cloud.rotation.y = base_yaw + (_hash01(i * 5 + 37) - 0.5) * 0.9
		cloud.position = base_pos
		cloud.scale = base_scale
		_clouds_root.add_child(cloud)
		(
			_cloud_entries
			. append(
				{
					"node": cloud,
					"base_pos": base_pos,
					"base_scale": base_scale,
					"phase": fposmod(t + _hash01(i * 3 + 41) * 0.35, 1.0),
				}
			)
		)


func _update_clouds(real_delta: float, cloud_cover: float) -> void:
	var show := cloud_cover > CLOUD_VISIBLE_THRESHOLD
	_clouds_root.visible = show
	if not show:
		return
	var dt := _clamped_visual_delta(real_delta)
	_cloud_travel += CLOUD_DRIFT_MPS * dt
	var wind_dir := _wind_dir()
	var wind_vec := Vector3(wind_dir.x, 0.0, wind_dir.y)
	var cover_scale := lerpf(
		0.65, 1.15, clampf((cloud_cover - CLOUD_VISIBLE_THRESHOLD) / 0.95, 0.0, 1.0)
	)
	for entry in _cloud_entries:
		var node := entry["node"] as Node3D
		if not is_instance_valid(node):
			continue
		var u := fposmod((_cloud_travel / CLOUD_DRIFT_SPAN_M) + float(entry["phase"]), 1.0)
		var along := (u - 0.5) * CLOUD_DRIFT_SPAN_M
		var fade := smoothstep(0.0, 0.14, u) * (1.0 - smoothstep(0.86, 1.0, u))
		node.position = (entry["base_pos"] as Vector3) + wind_vec * along
		node.scale = (entry["base_scale"] as Vector3) * cover_scale * maxf(fade, 0.001)
		node.visible = fade > 0.01


func _clamped_visual_delta(real_delta: float) -> float:
	var raw := clampf(real_delta, 0.0, 0.05)
	if raw <= 0.0:
		return 0.0
	if is_instance_valid(clock):
		if clock.paused:
			return 0.0
		if clock.is_fast_forwarding() or clock.speed >= FAST_FORWARD_THRESHOLD:
			return raw * MAX_VISUAL_SPEED_SCALE
		return raw * minf(clock.speed_multiplier(), MAX_VISUAL_SPEED_SCALE)
	return raw


func _indoor_cutoff_y() -> float:
	if not is_instance_valid(camera):
		return CUTAWAY_INDOOR_Y
	var roof_t := clampf(
		(camera.distance - CUTAWAY_LOW_DIST) / (CUTAWAY_HIGH_DIST - CUTAWAY_LOW_DIST), 0.0, 1.0
	)
	return lerpf(CUTAWAY_INDOOR_Y, ROOF_INDOOR_Y, roof_t)


func _focus_xz() -> Vector2:
	if is_instance_valid(camera):
		return Vector2(camera.global_position.x, camera.global_position.z)
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null:
		return Vector2(cam.global_position.x, cam.global_position.z - 25.0)
	return Vector2.ZERO


func _camera_horizontal_forward() -> Vector3:
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null:
		var fwd := -cam.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.0001:
			return fwd.normalized()
	return Vector3.FORWARD


static func _wind_dir() -> Vector2:
	return WeatherCycle.CLOUD_DRIFT_VELOCITY.normalized()


static func _disable_shadows(root_node: Node) -> void:
	for child in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _hash01(idx: int) -> float:
	var x := (idx ^ 0x27D4EB2D) & 0xFFFFFFFF
	x = ((x >> 15) ^ x) * 0x85EBCA6B & 0xFFFFFFFF
	x = ((x >> 13) ^ x) * 0xC2B2AE35 & 0xFFFFFFFF
	x = (x >> 16) ^ x
	return float(x & 0xFFFFFF) / float(0x1000000)
