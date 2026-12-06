class_name TitleBackdrop
extends Control
## Lightweight animated 3D Toon airport diorama rendered inside an isolated
## SubViewport behind TitleScreen. Reuses Toon Series airport, runway, airside,
## landside, vehicle, and aircraft assets with calm looping animations framed
## around the centered menu card.

const GROUND_MATERIAL := preload("res://assets/airside/materials/airfield_ground_toon.tres")
const PAVING_MATERIAL := preload("res://assets/airside/materials/taxi_paving_toon.tres")
const TOON_SHADER := preload("res://shaders/toon.gdshader")
const TOON_RAMP := preload("res://assets/textures/tp_toon_ramp_1d_d.png")

const TERMINAL_SCENE := preload("res://assets/buildings/tp_airport_01a.glb")
const TOWER_SCENE := preload("res://assets/airside/landmarks/tp_control_tower_01a.glb")
const HANGAR_W_SCENE := preload("res://assets/airside/landmarks/tp_hangar_01a.glb")
const HANGAR_E_SCENE := preload("res://assets/airside/landmarks/tp_hangar_02a.glb")
const RADAR_SCENE := preload("res://assets/airside/landmarks/tp_radar_01a.glb")
const WINDSOCK_SCENE := preload("res://assets/airside/props/windsock.glb")
const FENCE_SCENE := preload("res://assets/airside/landmarks/tp_metal_fence_01a.glb")
const RWY_LIGHT_W_SCENE := preload("res://assets/airside/props/runway_edge_light_white.glb")
const RWY_LIGHT_A_SCENE := preload("res://assets/airside/props/runway_edge_light_amber.glb")
const TAXI_LIGHT_SCENE := preload("res://assets/airside/props/taxi_edge_light.glb")

const PLANE_03_SCENE := preload("res://assets/planes/tp_plane_03a.glb")
const PLANE_04_SCENE := preload("res://assets/planes/tp_plane_04a.glb")
const PLANE_05_SCENE := preload("res://assets/planes/tp_plane_05a.glb")
const PLANE_06_SCENE := preload("res://assets/planes/tp_plane_06a.glb")

const AIRSTAIRS_SCENE := preload("res://assets/airside/props/airstairs.glb")
const TUG_SCENE := preload("res://assets/airside/props/pushback_tug.glb")
const CART_SCENE := preload("res://assets/interior/baggage_cart.glb")
const CISTERN_SCENE := preload("res://assets/airside/landmarks/tp_cistern_01a.glb")
const PICKUP_SCENE := preload("res://assets/airside/landmarks/tp_pick_up_01a.glb")
const TRUCK_SCENE := preload("res://assets/airside/landmarks/tp_loading_truck_02a.glb")
const BUS_SCENE := preload("res://assets/airside/landmarks/tp_bus_01a.glb")

const ROAD_EXT_SCENE := preload("res://assets/landside/landside_road_ext.glb")
const CURB_BAY_SCENE := preload("res://assets/landside/tp_curb_bay_01a.glb")
const CROSSWALK_SCENE := preload("res://assets/landside/landside_crosswalk.glb")
const LAMP_PED_SCENE := preload("res://assets/landside/tc_streetlight_1a.glb")
const LAMP_HWY_SCENE := preload("res://assets/landside/tc_streetlight_2a.glb")
const SIGNPOST_SCENE := preload("res://assets/landside/tp_signpost_01a.glb")
const TREE_LEAF_SCENE := preload("res://assets/landside/tc_tree_2d.glb")
const PINE_TREE_SCENE := preload("res://assets/landside/tp_pine_tree_02a.glb")
const BUSH_SCENE := preload("res://assets/decor/tc_bush_1a.glb")

const TAXI_SCENES := [
	preload("res://assets/vehicles/tp_taxi_01a.glb"),
	preload("res://assets/vehicles/tp_taxi_01b.glb"),
	preload("res://assets/vehicles/tp_taxi_01c.glb"),
]
const SUV_SCENES := [
	preload("res://assets/vehicles/tp_suv_01a.glb"),
	preload("res://assets/vehicles/tp_suv_01b.glb"),
	preload("res://assets/vehicles/tp_suv_01c.glb"),
]

const CAM_BASE_POS := Vector3(0.0, 31.0, 6.0)
const CAM_TARGET := Vector3(0.0, 6.5, -94.0)
const CAM_FOV := 44.0

const ROAD_Z := -52.0
const ROAD_Y := 0.10
const SIDEWALK_Y := 0.20
const GROUND_Y := -0.10
const TERMINAL_Z := -76.0
const RUNWAY_Z := -150.0
const RUNWAY_MARKING_Y := 0.108
const APRON_Y := 0.0
const APRON_MARKING_Y := 0.014

const CONCRETE_UV := Vector2(2.5 / 32.0, 15.3 / 16.0)
const WHITE_UV := Vector2(11.5 / 32.0, 14.2 / 16.0)
const YELLOW_UV := Vector2(0.6083, 0.0067)

const HERO_CYCLE_S := 26.0
const HERO_START_OFFSET_S := 9.2
const SKY_CYCLE_S := 24.0
const ROAD_WRAP_HALF_X := 92.0

var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _world_root: Node3D
var _camera: Camera3D
var _elapsed := 0.0

var _hero_plane: Node3D
var _sky_plane: Node3D
var _radar_pivot: Node3D
var _windsock_node: Node3D
var _windsock_base_yaw := 0.0

var _rotor_entries: Array[Dictionary] = []
var _road_cars: Array[Dictionary] = []
var _apron_loops: Array[Dictionary] = []
var _clouds: Array[Dictionary] = []
var _cloud_material: ShaderMaterial
var _paving_material: ShaderMaterial


func _ready() -> void:
	name = "TitleBackdrop"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_apply_animation(0.0)


func _process(delta: float) -> void:
	advance(delta)


## Advances the diorama animation by `delta` seconds.
func advance(delta: float) -> void:
	_elapsed += maxf(delta, 0.0)
	_apply_animation(_elapsed)


func elapsed_time() -> float:
	return _elapsed


func camera() -> Camera3D:
	return _camera


func subviewport() -> SubViewport:
	return _viewport


func diorama_root() -> Node3D:
	return _world_root


func _build() -> void:
	_viewport_container = SubViewportContainer.new()
	_viewport_container.name = "ViewportContainer"
	_viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.name = "DioramaViewport"
	_viewport.own_world_3d = true
	_viewport.size = Vector2i(1280, 720)
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.audio_listener_enable_2d = false
	_viewport.audio_listener_enable_3d = false
	_viewport_container.add_child(_viewport)

	_world_root = Node3D.new()
	_world_root.name = "DioramaWorld"
	_viewport.add_child(_world_root)

	_build_lighting_and_sky()
	_build_ground_and_paving()
	_build_runway_and_lights()
	_build_terminal_and_landmarks()
	_build_landside_boulevard()
	_build_animated_actors()
	_build_clouds()
	_build_scrim_overlay()

	_camera = Camera3D.new()
	_camera.name = "DioramaCamera"
	_camera.fov = CAM_FOV
	_camera.near = 0.5
	_camera.far = 900.0
	_camera.current = true
	_world_root.add_child(_camera)


func _build_lighting_and_sky() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.62, 0.90)
	sky_mat.sky_horizon_color = Color(0.76, 0.89, 0.98)
	sky_mat.ground_bottom_color = Color(0.30, 0.46, 0.24)
	sky_mat.ground_horizon_color = Color(0.66, 0.79, 0.72)
	sky_mat.sun_curve = 0.12

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(1.0, 0.99, 0.97)
	env.ambient_light_sky_contribution = 0.92
	env.ambient_light_energy = 1.02
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	_world_root.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	sun.light_color = Color(1.0, 0.97, 0.91)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_bias = 0.055
	sun.shadow_normal_bias = 0.22
	sun.shadow_blur = 0.5
	sun.directional_shadow_max_distance = 320.0
	_world_root.add_child(sun)


func _build_ground_and_paving() -> void:
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(1600.0, 1600.0)
	var ground_mat := GROUND_MATERIAL.duplicate() as ShaderMaterial
	ground_mat.set_shader_parameter("runway_half_length", 192.0)
	ground_mat.set_shader_parameter("show_landside_surround", 0.0)
	ground_mat.set_shader_parameter("weather_wetness", 0.0)
	ground_mat.set_shader_parameter("weather_cloud_shadow", 0.0)
	ground_mat.set_shader_parameter("weather_cloud_offset", Vector2.ZERO)
	ground_mesh.material = ground_mat

	_paving_material = PAVING_MATERIAL.duplicate() as ShaderMaterial
	_paving_material.set_shader_parameter("weather_wetness", 0.0)
	_paving_material.set_shader_parameter("weather_cloud_shadow", 0.0)
	_paving_material.set_shader_parameter("weather_cloud_offset", Vector2.ZERO)

	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.position = Vector3(0.0, GROUND_Y, -90.0)
	ground.mesh = ground_mesh
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root.add_child(ground)

	var paving := MeshInstance3D.new()
	paving.name = "ApronsAndTaxiways"
	paving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paving.mesh = _build_apron_paving_mesh()
	_world_root.add_child(paving)

	var marks := MeshInstance3D.new()
	marks.name = "ApronMarkings"
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marks.mesh = _build_apron_markings_mesh()
	_world_root.add_child(marks)


func _build_apron_paving_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var rects: Array[Rect2] = [
		Rect2(-34.0, -96.0, 68.0, 38.0),
		Rect2(-74.0, -112.0, 40.0, 48.0),
		Rect2(34.0, -112.0, 40.0, 48.0),
		Rect2(-64.0, -126.0, 20.0, 14.0),
		Rect2(44.0, -126.0, 20.0, 14.0),
	]
	for rect in rects:
		_add_flat_quad(rect, APRON_Y, CONCRETE_UV, verts, normals, uvs, index)
	var mesh := ArrayMesh.new()
	_commit_surface(mesh, verts, normals, uvs, index, _paving_material)
	return mesh


func _build_apron_markings_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var y := APRON_MARKING_Y
	for side_x: float in [-54.0, 54.0]:
		var line := Rect2(side_x - 0.25, -124.0, 0.5, 42.0)
		_add_flat_quad(line, y, YELLOW_UV, verts, normals, uvs, index)
		var bar_n := Rect2(side_x - 16.0, -108.0, 32.0, 0.35)
		_add_flat_quad(bar_n, y, YELLOW_UV, verts, normals, uvs, index)
		var bar_s := Rect2(side_x - 16.0, -72.0, 32.0, 0.35)
		_add_flat_quad(bar_s, y, YELLOW_UV, verts, normals, uvs, index)
		var stop_bar := Rect2(side_x - 2.6, -84.0, 5.2, 0.45)
		_add_flat_quad(stop_bar, y, YELLOW_UV, verts, normals, uvs, index)
	var mesh := ArrayMesh.new()
	_commit_surface(mesh, verts, normals, uvs, index, TaxiMarkings.material())
	return mesh


func _build_runway_and_lights() -> void:
	var runway := Runway.build(Runway.MEDIUM)
	runway.position = Vector3(0.0, 0.0, RUNWAY_Z)
	if (
		runway is MeshInstance3D
		and (runway as MeshInstance3D).mesh != null
		and _paving_material != null
	):
		var rwy_mesh := (runway as MeshInstance3D).mesh
		for s in rwy_mesh.get_surface_count():
			rwy_mesh.surface_set_material(s, _paving_material)
	_world_root.add_child(runway)

	var marks := MeshInstance3D.new()
	marks.name = "RunwayMarkings"
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marks.mesh = _build_runway_markings_mesh()
	_world_root.add_child(marks)

	var lights_root := Node3D.new()
	lights_root.name = "RunwayLights"
	_world_root.add_child(lights_root)
	var half := Runway.length_m(Runway.MEDIUM) * 0.5
	var x := -half + 48.0
	var caution_x := half - 144.0
	while x <= half - 47.9:
		var is_amber := absf(x) >= caution_x
		var scene := RWY_LIGHT_A_SCENE if is_amber else RWY_LIGHT_W_SCENE
		for side_z: float in [RUNWAY_Z - 32.6, RUNWAY_Z + 32.6]:
			var lamp := scene.instantiate() as Node3D
			lamp.position = Vector3(x, GROUND_Y, side_z)
			lights_root.add_child(lamp)
		x += 28.0
	for tx: float in [-65.0, -43.0, 43.0, 65.0]:
		for tz: float in [-124.0, -114.0]:
			var tl := TAXI_LIGHT_SCENE.instantiate() as Node3D
			tl.position = Vector3(tx, GROUND_Y, tz)
			lights_root.add_child(tl)


func _build_runway_markings_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var half := Runway.length_m(Runway.MEDIUM) * 0.5
	var y := RUNWAY_MARKING_Y
	var usable_x0 := -half + 48.0
	var usable_w := (half - 48.0) * 2.0
	var edge_n := Rect2(usable_x0, RUNWAY_Z - 28.4, usable_w, 0.9)
	var edge_s := Rect2(usable_x0, RUNWAY_Z + 27.5, usable_w, 0.9)
	_add_flat_quad(edge_n, y, WHITE_UV, verts, normals, uvs, index)
	_add_flat_quad(edge_s, y, WHITE_UV, verts, normals, uvs, index)
	for end_sign: float in [-1.0, 1.0]:
		var bar_x := (-half + 48.0) if end_sign < 0.0 else (half - 50.2)
		var thresh := Rect2(bar_x, RUNWAY_Z - 28.4, 2.2, 56.8)
		_add_flat_quad(thresh, y, WHITE_UV, verts, normals, uvs, index)
		var key_x0 := (-half + 53.0) if end_sign < 0.0 else (half - 69.0)
		for k in 8:
			var kz := RUNWAY_Z - 21.0 + float(k) * 6.0 - 0.9
			var key_r := Rect2(key_x0, kz, 16.0, 1.8)
			_add_flat_quad(key_r, y, WHITE_UV, verts, normals, uvs, index)
	var dx := -half + 78.0
	while dx <= half - 92.0:
		var dash := Rect2(dx, RUNWAY_Z - 0.55, 14.0, 1.1)
		_add_flat_quad(dash, y, WHITE_UV, verts, normals, uvs, index)
		dx += 26.0
	var mesh := ArrayMesh.new()
	_commit_surface(mesh, verts, normals, uvs, index, TaxiMarkings.material())
	return mesh


func _build_terminal_and_landmarks() -> void:
	var landmarks := Node3D.new()
	landmarks.name = "AirportLandmarks"
	_world_root.add_child(landmarks)

	var terminal := TERMINAL_SCENE.instantiate() as Node3D
	terminal.name = "TerminalBuilding"
	terminal.position = Vector3(0.0, 0.0, TERMINAL_Z)
	terminal.rotation.y = PI
	terminal.scale = Vector3.ONE * 0.78
	landmarks.add_child(terminal)

	var tower := TOWER_SCENE.instantiate() as Node3D
	tower.name = "ControlTower"
	tower.position = Vector3(-52.5, 0.0, -108.3)
	tower.rotation.y = 0.0
	tower.scale = Vector3.ONE * 0.28
	landmarks.add_child(tower)

	var radar := RADAR_SCENE.instantiate() as Node3D
	radar.name = "RadarMast"
	radar.position = Vector3(-66.0, 0.0, -106.0)
	radar.scale = Vector3.ONE * 0.72
	landmarks.add_child(radar)
	_radar_pivot = _bind_radar_pivot(radar)

	_windsock_node = WINDSOCK_SCENE.instantiate() as Node3D
	_windsock_node.name = "Windsock"
	_windsock_node.position = Vector3(-32.0, GROUND_Y, -116.0)
	_windsock_base_yaw = deg_to_rad(75.0)
	_windsock_node.rotation.y = _windsock_base_yaw
	landmarks.add_child(_windsock_node)

	var hangar_w := HANGAR_W_SCENE.instantiate() as Node3D
	hangar_w.name = "WestHangar"
	hangar_w.position = Vector3(-81.0, 0.0, -90.0)
	hangar_w.rotation.y = deg_to_rad(90.0)
	hangar_w.scale = Vector3.ONE * 0.45
	landmarks.add_child(hangar_w)

	var hangar_e := HANGAR_E_SCENE.instantiate() as Node3D
	hangar_e.name = "EastHangar"
	hangar_e.position = Vector3(76.0, 0.0, -96.0)
	hangar_e.rotation.y = deg_to_rad(-90.0)
	hangar_e.scale = Vector3.ONE * 0.45
	landmarks.add_child(hangar_e)

	_spawn_parked_stand_west(landmarks)
	_spawn_parked_stand_east(landmarks)
	_spawn_perimeter_fences(landmarks)


func _spawn_parked_stand_west(parent: Node3D) -> void:
	var plane := PLANE_04_SCENE.instantiate() as Node3D
	plane.name = "WestParkedPlane"
	plane.position = Vector3(-50.0, APRON_Y, -88.0)
	plane.rotation.y = deg_to_rad(-28.0)
	PlaneView._apply_tinted_glass(plane)
	parent.add_child(plane)
	_register_rotors(plane, 3.2)

	var tug := TUG_SCENE.instantiate() as Node3D
	tug.name = "WestPushbackTug"
	tug.position = Vector3(0.0, 0.0, 12.2)
	tug.rotation.y = PI
	PlaneView._apply_tinted_glass(tug)
	plane.add_child(tug)

	var cart := CART_SCENE.instantiate() as Node3D
	cart.name = "WestBaggageCart"
	cart.position = Vector3(-3.8, 0.0, 2.2)
	cart.rotation.y = deg_to_rad(15.0)
	plane.add_child(cart)


func _spawn_parked_stand_east(parent: Node3D) -> void:
	var plane := PLANE_05_SCENE.instantiate() as Node3D
	plane.name = "EastParkedPlane"
	plane.position = Vector3(50.0, APRON_Y, -92.0)
	plane.rotation.y = deg_to_rad(26.0)
	PlaneView._apply_tinted_glass(plane)
	parent.add_child(plane)

	var stairs := AIRSTAIRS_SCENE.instantiate() as Node3D
	stairs.name = "EastAirstairs"
	stairs.position = Vector3(3.29, 0.0, 8.62)
	stairs.rotation.y = -PI * 0.5
	plane.add_child(stairs)

	var cistern := CISTERN_SCENE.instantiate() as Node3D
	cistern.name = "EastFuelTruck"
	cistern.position = Vector3(6.8, 0.0, 15.2)
	cistern.rotation.y = deg_to_rad(-38.0)
	PlaneView._apply_tinted_glass(cistern)
	plane.add_child(cistern)

	var cart := CART_SCENE.instantiate() as Node3D
	cart.name = "EastBaggageCart"
	cart.position = Vector3(-3.8, 0.0, 4.0)
	cart.rotation.y = deg_to_rad(10.0)
	plane.add_child(cart)


func _spawn_perimeter_fences(parent: Node3D) -> void:
	for sx: float in [-1.0, 1.0]:
		var fx := -98.0 if sx < 0.0 else 86.0
		var fz := -112.0
		while fz <= -64.0:
			var fence := FENCE_SCENE.instantiate() as Node3D
			fence.position = Vector3(fx, GROUND_Y, fz)
			fence.rotation.y = PI * 0.5
			parent.add_child(fence)
			fz += 7.85


func _build_landside_boulevard() -> void:
	var landside := Node3D.new()
	landside.name = "LandsideBoulevard"
	_world_root.add_child(landside)

	var road_e := ROAD_EXT_SCENE.instantiate() as Node3D
	road_e.name = "BoulevardEast"
	road_e.position = Vector3(0.0, 0.0, ROAD_Z)
	landside.add_child(road_e)

	var road_w := ROAD_EXT_SCENE.instantiate() as Node3D
	road_w.name = "BoulevardWest"
	road_w.position = Vector3(0.0, 0.0, ROAD_Z)
	road_w.rotation.y = PI
	landside.add_child(road_w)

	for bx: float in [-16.0, 16.0]:
		var bay := CURB_BAY_SCENE.instantiate() as Node3D
		bay.position = Vector3(bx, ROAD_Y, ROAD_Z - 7.5)
		bay.rotation.y = PI
		landside.add_child(bay)

	for cx: float in [-28.0, 28.0]:
		var cw := CROSSWALK_SCENE.instantiate() as Node3D
		cw.position = Vector3(cx, ROAD_Y, ROAD_Z)
		landside.add_child(cw)

	for lx: float in [-60.0, -40.0, -20.0, 0.0, 20.0, 40.0, 60.0]:
		var lamp_n := LAMP_PED_SCENE.instantiate() as Node3D
		lamp_n.position = Vector3(lx, SIDEWALK_Y, ROAD_Z - 5.2)
		landside.add_child(lamp_n)

	for hx: float in [-50.0, -24.0, 24.0, 50.0]:
		var lamp_s := LAMP_HWY_SCENE.instantiate() as Node3D
		lamp_s.position = Vector3(hx, SIDEWALK_Y, ROAD_Z + 5.2)
		lamp_s.rotation.y = -PI * 0.5
		landside.add_child(lamp_s)

	for sx: float in [-34.0, 34.0]:
		var sign_node := SIGNPOST_SCENE.instantiate() as Node3D
		sign_node.position = Vector3(sx, SIDEWALK_Y, ROAD_Z + 5.2)
		sign_node.rotation.y = PI
		landside.add_child(sign_node)

	_spawn_boulevard_flora(landside)


func _spawn_boulevard_flora(parent: Node3D) -> void:
	var flora_specs := [
		[-76.0, -59.0, "pine", 0.3],
		[-64.0, -59.5, "leaf", 0.9],
		[-52.0, -59.0, "bush", 1.2],
		[-38.0, -60.0, "leaf", 0.4],
		[-74.0, -43.5, "pine", 1.8],
		[-58.0, -43.0, "leaf", 2.1],
		[-44.0, -43.2, "bush", 0.7],
		[-30.0, -43.5, "pine", 1.1],
		[-12.0, -43.2, "bush", 0.2],
		[12.0, -43.2, "bush", 2.4],
		[30.0, -43.5, "pine", 0.5],
		[44.0, -43.2, "bush", 1.9],
		[58.0, -43.0, "leaf", 1.4],
		[74.0, -43.5, "pine", 2.7],
		[38.0, -60.0, "leaf", 1.7],
		[52.0, -59.0, "bush", 0.8],
		[64.0, -59.5, "leaf", 2.6],
		[76.0, -59.0, "pine", 0.1],
		[-78.0, -118.0, "pine", 0.5],
		[-70.0, -119.0, "leaf", 1.3],
		[70.0, -119.0, "leaf", 2.2],
		[78.0, -118.0, "pine", 1.6],
	]
	for item: Array in flora_specs:
		var kind := String(item[2])
		var scene: PackedScene = BUSH_SCENE
		if kind == "pine":
			scene = PINE_TREE_SCENE
		elif kind == "leaf":
			scene = TREE_LEAF_SCENE
		var prop := scene.instantiate() as Node3D
		prop.position = Vector3(float(item[0]), GROUND_Y, float(item[1]))
		prop.rotation.y = float(item[3])
		parent.add_child(prop)


func _build_animated_actors() -> void:
	var actors := Node3D.new()
	actors.name = "AnimatedActors"
	_world_root.add_child(actors)

	_hero_plane = PLANE_06_SCENE.instantiate() as Node3D
	_hero_plane.name = "HeroRunwayPlane"
	PlaneView._apply_tinted_glass(_hero_plane)
	actors.add_child(_hero_plane)
	_register_rotors(_hero_plane, 16.0)

	_sky_plane = PLANE_03_SCENE.instantiate() as Node3D
	_sky_plane.name = "SkyPropPlane"
	PlaneView._apply_tinted_glass(_sky_plane)
	actors.add_child(_sky_plane)
	_register_rotors(_sky_plane, 22.0)

	var west_pickup := PICKUP_SCENE.instantiate() as Node3D
	west_pickup.name = "WestApronPickup"
	PlaneView._apply_tinted_glass(west_pickup)
	actors.add_child(west_pickup)
	var west_loop := {
		"node": west_pickup,
		"center": Vector2(-49.0, -69.0),
		"radius": Vector2(9.5, 2.2),
		"speed": 0.42,
		"phase": 0.3,
	}
	_apron_loops.append(west_loop)

	var east_truck := TRUCK_SCENE.instantiate() as Node3D
	east_truck.name = "EastServiceTruck"
	PlaneView._apply_tinted_glass(east_truck)
	actors.add_child(east_truck)
	var east_loop := {
		"node": east_truck,
		"center": Vector2(53.0, -71.3),
		"radius": Vector2(7.5, 0.6),
		"speed": -0.36,
		"phase": 1.8,
	}
	_apron_loops.append(east_loop)

	var car_specs := [
		{"scene": TAXI_SCENES[0], "dir": -1.0, "z": ROAD_Z - 2.0, "x0": -34.0, "speed": 10.5},
		{"scene": SUV_SCENES[0], "dir": -1.0, "z": ROAD_Z - 2.0, "x0": 42.0, "speed": 10.5},
		{"scene": BUS_SCENE, "dir": 1.0, "z": ROAD_Z + 2.0, "x0": -48.0, "speed": 9.0},
		{"scene": TAXI_SCENES[1], "dir": 1.0, "z": ROAD_Z + 2.0, "x0": 20.0, "speed": 9.0},
		{"scene": SUV_SCENES[2], "dir": -1.0, "z": ROAD_Z - 2.0, "x0": 8.0, "speed": 10.5},
	]
	for i in car_specs.size():
		var spec: Dictionary = car_specs[i]
		var packed := spec["scene"] as PackedScene
		var car := packed.instantiate() as Node3D
		car.name = "RoadVehicle_%d" % i
		PlaneView._apply_tinted_glass(car)
		actors.add_child(car)
		var entry := {
			"node": car,
			"dir": float(spec["dir"]),
			"z": float(spec["z"]),
			"x0": float(spec["x0"]),
			"speed": float(spec["speed"]),
		}
		_road_cars.append(entry)


func _build_clouds() -> void:
	var cloud_root := Node3D.new()
	cloud_root.name = "SkyClouds"
	_world_root.add_child(cloud_root)

	_cloud_material = ShaderMaterial.new()
	_cloud_material.shader = TOON_SHADER
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_cloud_material.set_shader_parameter("albedo_texture", tex)
	_cloud_material.set_shader_parameter("albedo_tint", Color(0.98, 0.99, 1.0, 1.0))
	_cloud_material.set_shader_parameter("ramp_texture", TOON_RAMP)
	_cloud_material.set_shader_parameter("light_gain", 1.0)

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 1.0
	puff_mesh.height = 1.4
	puff_mesh.radial_segments = 10
	puff_mesh.rings = 6

	var cloud_specs := [
		[-215.0, 32.0, -235.0, 1.1, 2.2],
		[-130.0, 38.0, -255.0, 1.4, 1.7],
		[-45.0, 35.0, -245.0, 1.2, 2.0],
		[40.0, 40.0, -260.0, 1.5, 1.6],
		[125.0, 33.0, -238.0, 1.2, 2.4],
		[210.0, 36.0, -250.0, 1.3, 1.9],
	]
	var puff_offsets := [
		[Vector3.ZERO, Vector3(6.2, 3.6, 4.4)],
		[Vector3(-4.8, -0.5, 0.3), Vector3(4.5, 2.8, 3.5)],
		[Vector3(5.0, -0.4, -0.2), Vector3(4.8, 3.0, 3.6)],
	]
	for i in cloud_specs.size():
		var spec: Array = cloud_specs[i]
		var cluster := Node3D.new()
		cluster.name = "Cloud_%d" % i
		var scale_k := float(spec[3])
		for puff_pair: Array in puff_offsets:
			var mi := MeshInstance3D.new()
			mi.mesh = puff_mesh
			mi.material_override = _cloud_material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = (puff_pair[0] as Vector3) * scale_k
			mi.scale = (puff_pair[1] as Vector3) * scale_k
			cluster.add_child(mi)
		cloud_root.add_child(cluster)
		var entry := {
			"node": cluster,
			"x0": float(spec[0]),
			"y": float(spec[1]),
			"z": float(spec[2]),
			"speed": float(spec[4]),
		}
		_clouds.append(entry)


func _build_scrim_overlay() -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.42, 0.78, 1.0])
	grad.colors = PackedColorArray(
		[
			Color(0.88, 0.94, 0.99, 0.24),
			Color(0.88, 0.94, 0.99, 0.14),
			Color(0.88, 0.94, 0.99, 0.03),
			Color(0.88, 0.94, 0.99, 0.0),
		]
	)
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.48)
	tex.fill_to = Vector2(0.95, 0.5)
	tex.width = 256
	tex.height = 256

	var scrim := TextureRect.new()
	scrim.name = "CenterScrim"
	scrim.texture = tex
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)


func _apply_animation(t: float) -> void:
	if is_instance_valid(_camera):
		var cam_off := Vector3(4.5 * sin(t * 0.14), 1.2 * sin(t * 0.21), 2.0 * cos(t * 0.11))
		_camera.position = CAM_BASE_POS + cam_off
		_camera.look_at(CAM_TARGET, Vector3.UP)

	if is_instance_valid(_radar_pivot):
		_radar_pivot.rotation.y = wrapf(t * 0.9, 0.0, TAU)
	if is_instance_valid(_windsock_node):
		_windsock_node.rotation.y = _windsock_base_yaw + 0.18 * sin(t * 1.3)

	_update_hero_plane(t)
	_update_sky_plane(t)
	_update_rotors(t)
	_update_apron_loops(t)
	_update_road_cars(t)
	_update_clouds(t)


func _update_hero_plane(t: float) -> void:
	if not is_instance_valid(_hero_plane):
		return
	var cycle_t := fposmod(t + HERO_START_OFFSET_S, HERO_CYCLE_S)
	var pos := Vector3(0.0, 0.2, RUNWAY_Z)
	var yaw := PI * 0.5
	var pitch := 0.0
	var roll := 0.0
	if cycle_t < 6.5:
		var u := cycle_t / 6.5
		var ease_u := 1.0 - pow(1.0 - u, 1.7)
		pos = Vector3(lerpf(-230.0, -56.0, u), lerpf(32.0, 0.2, ease_u), RUNWAY_Z)
		pitch = deg_to_rad(-6.5 * (1.0 - u) - 3.0 * sin(u * PI))
	elif cycle_t < 11.5:
		var u := (cycle_t - 6.5) / 5.0
		var smooth_u := u * u * (3.0 - 2.0 * u)
		pos = Vector3(lerpf(-56.0, 48.0, smooth_u), 0.2, RUNWAY_Z)
		if u > 0.72:
			var rot_u := (u - 0.72) / 0.28
			pitch = deg_to_rad(-11.0 * rot_u)
	elif cycle_t < 18.0:
		var u := (cycle_t - 11.5) / 6.5
		var climb := pow(u, 1.25)
		pos = Vector3(lerpf(48.0, 230.0, u), lerpf(0.2, 42.0, climb), RUNWAY_Z)
		pitch = lerpf(deg_to_rad(-11.0), deg_to_rad(-13.0), smoothstep(0.0, 0.35, u))
	else:
		var u := (cycle_t - 18.0) / (HERO_CYCLE_S - 18.0)
		var arc := u * PI
		var pz := RUNWAY_Z - 95.0 * sin(arc)
		pos = Vector3(lerpf(230.0, -230.0, u), 42.0 - 10.0 * u, pz)
		if u < 0.20:
			yaw = lerpf(PI * 0.5, 1.5 * PI, smoothstep(0.0, 0.20, u))
		elif u < 0.75:
			yaw = -PI * 0.5
		else:
			yaw = lerpf(-PI * 0.5, PI * 0.5, smoothstep(0.75, 1.0, u))
		if u < 0.25:
			pitch = lerpf(deg_to_rad(-13.0), 0.0, smoothstep(0.0, 0.25, u))
		elif u > 0.75:
			pitch = lerpf(0.0, deg_to_rad(-6.5), smoothstep(0.75, 1.0, u))
		roll = deg_to_rad(-14.0 * sin(arc))

	_hero_plane.position = pos
	_hero_plane.rotation = Vector3(pitch, yaw, roll)


func _update_sky_plane(t: float) -> void:
	if not is_instance_valid(_sky_plane):
		return
	var u := fposmod(t / SKY_CYCLE_S + 0.14, 1.0) * TAU
	var prev := _sky_plane_pos(u - 0.03)
	var pos := _sky_plane_pos(u)
	var ahead := _sky_plane_pos(u + 0.03)
	var d_prev := pos - prev
	var dir := ahead - pos
	var yaw_prev := atan2(d_prev.x, d_prev.z)
	var yaw := atan2(dir.x, dir.z)
	var horiz := Vector2(dir.x, dir.z).length()
	var pitch := -atan2(dir.y, maxf(horiz, 0.01))
	var turn_rate := angle_difference(yaw_prev, yaw) / 0.03
	var bank := clampf(-turn_rate * 0.14, -0.32, 0.32)
	_sky_plane.position = pos
	_sky_plane.rotation = Vector3(pitch, yaw, bank)


func _sky_plane_pos(u: float) -> Vector3:
	return Vector3(96.0 * sin(u), 27.5 + 3.5 * sin(u * 2.0), -190.0 + 28.0 * sin(u * 2.0))


func _update_rotors(t: float) -> void:
	for entry in _rotor_entries:
		var node := entry["node"] as Node3D
		if is_instance_valid(node):
			var rest := entry["rest"] as Basis
			var axis := entry["axis"] as Vector3
			var rps := float(entry["rps"])
			node.basis = rest * Basis(axis, wrapf(t * rps * TAU, 0.0, TAU))


func _update_apron_loops(t: float) -> void:
	for item in _apron_loops:
		var node := item["node"] as Node3D
		if not is_instance_valid(node):
			continue
		var spd := float(item["speed"])
		var theta := t * spd + float(item["phase"])
		var ctr: Vector2 = item["center"]
		var rad: Vector2 = item["radius"]
		var pos := _ellipse_point(ctr, rad, theta)
		var ahead := _ellipse_point(ctr, rad, theta + signf(spd) * 0.04)
		var dir := ahead - pos
		node.position = Vector3(pos.x, APRON_Y, pos.y)
		node.rotation.y = atan2(dir.x, dir.y)


func _update_road_cars(t: float) -> void:
	var span := ROAD_WRAP_HALF_X * 2.0
	for item in _road_cars:
		var node := item["node"] as Node3D
		if not is_instance_valid(node):
			continue
		var dir := float(item["dir"])
		var raw_x := float(item["x0"]) + dir * float(item["speed"]) * t
		var x := fposmod(raw_x + ROAD_WRAP_HALF_X, span) - ROAD_WRAP_HALF_X
		node.position = Vector3(x, ROAD_Y, float(item["z"]))
		node.rotation.y = PI * 0.5 if dir > 0.0 else -PI * 0.5


func _update_clouds(t: float) -> void:
	var wrap_half := 255.0
	var span := wrap_half * 2.0
	for item in _clouds:
		var node := item["node"] as Node3D
		if not is_instance_valid(node):
			continue
		var raw := float(item["x0"]) + float(item["speed"]) * t + wrap_half
		var x := fposmod(raw, span) - wrap_half
		node.position = Vector3(x, float(item["y"]), float(item["z"]))


func _register_rotors(root: Node3D, rps: float) -> void:
	var rx := RegEx.create_from_string(PlaneView.ROTOR_PATTERN)
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Node3D and rx.search(cur.name) != null:
			var n3 := cur as Node3D
			var axis := Vector3.BACK if n3.name.contains("_Rotor") else Vector3.UP
			_rotor_entries.append({"node": n3, "rest": n3.basis, "axis": axis, "rps": rps})
		for child in cur.get_children():
			stack.append(child)


static func _ellipse_point(center: Vector2, radius: Vector2, theta: float) -> Vector2:
	return center + Vector2(cos(theta) * radius.x, sin(theta) * radius.y)


static func _bind_radar_pivot(radar_node: Node3D) -> Node3D:
	var dish := radar_node.find_child("TP_Radar_01A_Dish", true, false) as MeshInstance3D
	if dish == null or dish.mesh == null:
		return radar_node
	var hub := dish.transform * dish.mesh.get_aabb().get_center()
	var pivot := Node3D.new()
	pivot.name = "RadarDishPivot"
	pivot.position = hub
	dish.get_parent().add_child(pivot)
	dish.get_parent().remove_child(dish)
	pivot.add_child(dish)
	dish.transform = Transform3D(dish.transform.basis, dish.transform.origin - hub)
	return pivot


static func _add_flat_quad(
	rect: Rect2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var base := verts.size()
	verts.append(Vector3(rect.position.x, y, rect.position.y))
	verts.append(Vector3(rect.end.x, y, rect.position.y))
	verts.append(Vector3(rect.end.x, y, rect.end.y))
	verts.append(Vector3(rect.position.x, y, rect.end.y))
	for _i in 4:
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


static func _commit_surface(
	mesh: ArrayMesh,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array,
	mat: Material
) -> void:
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
