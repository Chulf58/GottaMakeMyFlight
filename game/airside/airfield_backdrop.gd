class_name AirfieldBackdrop
extends Node3D
## Renders the cohesive Toon airfield environment outside the playable/swept
## airside zones: concrete operations apron north of the runway, control tower,
## radar mast, hangars, parked GSE vehicles, windsock, perimeter fence,
## dynamic runway threshold/edge/aiming markings + touchdown tire wear,
## runway edge/threshold/PAPI lights, and dynamic blue taxiway edge lights.
## Purely visual: nothing in the sim reads it and nothing is saved.

const PROPS_DIR := "res://assets/airside/props/"
const LANDMARKS_DIR := "res://assets/airside/landmarks/"
const VEHICLES_DIR := "res://assets/vehicles/"
const VEHICLE_STEMS := [
	"tp_cistern_01a",
	"tp_cistern_01b",
	"tp_cistern_01c",
	"tp_pick_up_01a",
	"tp_pick_up_01b",
	"tp_bus_01a",
	"tp_bus_01b",
	"tp_loading_truck_01b",
	"tp_loading_truck_02a",
	"tp_loading_truck_02b",
	"tp_van_01b",
	"tp_van_01c",
]
const WEAR_MATERIAL := preload("res://assets/airside/materials/runway_wear.tres")
const GROUND_MATERIAL := preload("res://assets/airside/materials/airfield_ground_toon.tres")
const GLOW_MATERIAL := preload("res://assets/airside/materials/airfield_light_glow.tres")
const SITE := preload("res://build/terminal_site.tres")

## Spatial safety bounds (all permanent structures keep strictly clear).
const PLAYABLE_EXCLUDE_RECT := Rect2(-225.0, -306.0, 450.0, 246.0)
const RUNWAY_CORRIDOR_Z := Vector2(-375.0, -305.0)
const NORTH_SAFE_Z_MAX := -385.0
const NORTH_FENCE_Z := -380.0
const FLANK_FENCE_X := 235.0
const FLANK_FENCE_Z := Vector2(-295.0, -62.0)
const MAX_EDGE_LIGHT_HEIGHT_M := 0.45

const FENCE_STEP_M := 7.85
const APRON_RECT := Rect2(-142.0, -458.0, 284.0, 74.0)
const APRON_TOP_Y := 0.0
const APRON_SKIRT_Y := -0.12
const CONNECTOR_APRON_Z := APRON_RECT.end.y
const CONNECTOR_SOUTH_Z := StandPlacement.RUNWAY_Z - 18.0
const CONNECTOR_RUNWAY_Z := StandPlacement.RUNWAY_Z - 32.0
const CONNECTOR_APRON_FILLET_R := 4.0
const CONNECTOR_RUNWAY_FILLET_R := 5.5
const CONNECTOR_FILLET_SEGMENTS := 8
const CONNECTOR_HOLD_SOLID_ZS := [-378.25, -377.55]
const CONNECTOR_HOLD_DASH_ZS := [-376.85, -376.15]
const CONNECTOR_HOLD_LINE_M := 0.35
const CONNECTOR_HOLD_DASH_LEN_M := 1.5
const CONNECTOR_HOLD_DASH_GAP_M := 1.5
const CONNECTOR_HOLD_INSET_M := 1.6
const NORTH_CONNECTORS := [
	{"name": "WestServiceConnector", "x": -36.0, "half_width": 7.0, "clear_m": 15.5},
	{"name": "CenterHangarConnector", "x": 12.0, "half_width": 12.0, "clear_m": 20.5},
	{"name": "EastHangarConnector", "x": 84.0, "half_width": 12.0, "clear_m": 20.5},
]
const RUNWAY_MARKING_Y := 0.108
const RUNWAY_WEAR_Y := 0.1075
const LIGHT_GROUND_Y := -0.10
const FENCE_GROUND_Y := -0.15
const RUNWAY_EDGE_STEP_M := 24.0
const TAXI_EDGE_STEP_M := 16.0
const TAXI_LIGHT_OFFSET_M := TaxiPaving.WIDTH_M * 0.5 + 0.65
const TAXI_LIGHT_MIN_SPACING_M := 6.0
const STUB_CLEAR_M := 18.0
const STUB_XS := [-124.0, 124.0]

const CONCRETE_UV := Vector2(2.5 / 32.0, 15.3 / 16.0)
const WHITE_UV := Vector2(11.5 / 32.0, 14.2 / 16.0)
const YELLOW_UV := Vector2(0.6083, 0.0067)
const DAY_GLOW_SIZE_SCALE := 0.65
const NIGHT_GLOW_SIZE_SCALE := 1.85
const DAY_GLOW_RGB_SCALE := 0.38
const NIGHT_GLOW_RGB_SCALE := 1.18
const DAY_GLOW_ALPHA_SCALE := 0.42
const NIGHT_GLOW_ALPHA_SCALE := 1.0
const APRON_LIGHT_COLOR := Color(1.0, 0.86, 0.60)
const APRON_LIGHT_ENERGY := 0.52
const APRON_LIGHT_RANGE := 26.0

@export var flights: FlightSim
@export var airside: Airside
@export var clock: SimClock

var _landmarks_root: Node3D
var _runway_root: Node3D
var _taxi_lights_root: Node3D
var _apron_lights_root: Node3D
var _radar_node: Node3D
var _windsock_node: Node3D
var _operations_life: AirfieldOperationsLife
var _runway_glow_mesh: MultiMeshInstance3D
var _runway_glow_items: Array[Dictionary] = []
var _taxi_glow_mesh: MultiMeshInstance3D
var _taxi_glow_items: Array[Dictionary] = []
var _apron_omni_lights: Array[OmniLight3D] = []
var _night_glow := 0.0
var _last_runway_size := ""
var _last_paving_id := 0
var _scenes := {}


static func is_outside_playable_bounds(pos: Vector3) -> bool:
	return not PLAYABLE_EXCLUDE_RECT.has_point(Vector2(pos.x, pos.z))


static func clears_runway_corridor(pos: Vector3) -> bool:
	return pos.z < RUNWAY_CORRIDOR_Z.x or pos.z > RUNWAY_CORRIDOR_Z.y


## Landmark buildings, radar, windsock and parked GSE north of the runway
## (all z <= -385, strictly outside playable terminal/spur/runway zones).
static func landmark_specs() -> Array[Dictionary]:
	return [
		{
			"stem": "tp_control_tower_01a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-92.0, 0.0, -422.0),
			"yaw_deg": 0.0,
			"scale": 0.68,
		},
		{
			"stem": "tp_radar_01a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-126.0, 0.0, -415.0),
			"yaw_deg": 20.0,
		},
		{
			"stem": "tp_hangar_01a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(12.0, 0.0, -422.0),
			"yaw_deg": 0.0,
		},
		{
			"stem": "tp_hangar_02a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(96.0, 0.0, -428.0),
			"yaw_deg": 0.0,
		},
		{
			"stem": "windsock",
			"dir": PROPS_DIR,
			"pos": Vector3(-56.0, 0.0, -390.0),
			"yaw_deg": 90.0,
		},
		{
			"stem": "tp_cistern_01a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-52.0, 0.0, -412.0),
			"yaw_deg": 15.0,
		},
		{
			"stem": "tp_cistern_01b",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-44.0, 0.0, -412.0),
			"yaw_deg": 15.0,
		},
		{
			"stem": "tp_cistern_01c",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-110.0, 0.0, -430.0),
			"yaw_deg": -15.0,
		},
		{
			"stem": "tp_pick_up_01a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-65.0, 0.0, -400.0),
			"yaw_deg": -25.0,
		},
		{
			"stem": "tp_pick_up_01b",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-74.0, 0.0, -396.5),
			"yaw_deg": 25.0,
		},
		{
			"stem": "tp_bus_01b",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(-30.0, 0.0, -398.0),
			"yaw_deg": 90.0,
		},
		{
			"stem": "tp_loading_truck_02a",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(62.0, 0.0, -398.0),
			"yaw_deg": -75.0,
		},
		{
			"stem": "tp_loading_truck_02b",
			"dir": LANDMARKS_DIR,
			"pos": Vector3(82.0, 0.0, -396.0),
			"yaw_deg": 0.0,
		},
		{
			"stem": "tp_loading_truck_01b",
			"dir": VEHICLES_DIR,
			"pos": Vector3(74.0, 0.0, -397.0),
			"yaw_deg": 0.0,
		},
		{
			"stem": "tp_van_01b",
			"dir": VEHICLES_DIR,
			"pos": Vector3(-114.0, 0.0, -396.5),
			"yaw_deg": 15.0,
		},
		{
			"stem": "tp_van_01c",
			"dir": VEHICLES_DIR,
			"pos": Vector3(49.5, 0.0, -394.5),
			"yaw_deg": -15.0,
		},
		{
			"stem": "ti_container_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-64.0, 0.0, -435.5),
			"yaw_deg": 90.0,
		},
		{
			"stem": "ti_container_1b",
			"dir": PROPS_DIR,
			"pos": Vector3(-57.0, 0.0, -435.5),
			"yaw_deg": 90.0,
		},
		{
			"stem": "ti_container_1c",
			"dir": PROPS_DIR,
			"pos": Vector3(-50.0, 0.0, -435.5),
			"yaw_deg": 90.0,
		},
		{
			"stem": "ti_power_box_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-43.0, 0.0, -435.5),
			"yaw_deg": 0.0,
		},
		{
			"stem": "ti_wooden_pallet_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-64.5, 0.0, -429.5),
			"yaw_deg": 0.0,
		},
		{
			"stem": "ti_wooden_pallet_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-60.5, 0.0, -429.5),
			"yaw_deg": 90.0,
		},
		{
			"stem": "ti_pack_2a",
			"dir": PROPS_DIR,
			"pos": Vector3(-56.5, 0.0, -429.5),
			"yaw_deg": 10.0,
		},
		{
			"stem": "ti_pack_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-54.5, 0.0, -429.5),
			"yaw_deg": -15.0,
		},
		{
			"stem": "tp_box_01a",
			"dir": PROPS_DIR,
			"pos": Vector3(-52.5, 0.0, -429.5),
			"yaw_deg": 5.0,
		},
		{
			"stem": "tp_box_01b",
			"dir": PROPS_DIR,
			"pos": Vector3(-51.2, 0.0, -429.5),
			"yaw_deg": -10.0,
		},
		{
			"stem": "ti_pack_2a",
			"dir": PROPS_DIR,
			"pos": Vector3(-48.5, 0.0, -429.5),
			"yaw_deg": 90.0,
		},
		{
			"stem": "ti_forklift_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(-62.5, 0.0, -424.5),
			"yaw_deg": 165.0,
		},
		{
			"stem": "ti_forklift_1b",
			"dir": PROPS_DIR,
			"pos": Vector3(-45.5, 0.0, -425.0),
			"yaw_deg": -135.0,
		},
		{
			"stem": "ti_power_box_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(124.5, 0.0, -396.5),
			"yaw_deg": -90.0,
		},
		{
			"stem": "ti_wooden_pallet_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(120.5, 0.0, -395.5),
			"yaw_deg": 0.0,
		},
		{
			"stem": "tp_box_01a",
			"dir": PROPS_DIR,
			"pos": Vector3(118.2, 0.0, -395.5),
			"yaw_deg": 15.0,
		},
		{
			"stem": "tp_box_01b",
			"dir": PROPS_DIR,
			"pos": Vector3(118.2, 0.0, -393.6),
			"yaw_deg": -20.0,
		},
		{
			"stem": "ti_pack_1a",
			"dir": PROPS_DIR,
			"pos": Vector3(120.5, 0.0, -393.2),
			"yaw_deg": 0.0,
		},
	]


## Perimeter fence segments along north boundary (z = -380, terminating cleanly
## at +-FLANK_FENCE_X) and east/west flanks (x = +-235, z in [-295, -62]).
static func fence_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	_append_fence_line(
		specs, Vector2(-FLANK_FENCE_X, NORTH_FENCE_Z), Vector2(-145.0, NORTH_FENCE_Z)
	)
	_append_fence_line(specs, Vector2(145.0, NORTH_FENCE_Z), Vector2(FLANK_FENCE_X, NORTH_FENCE_Z))
	_append_fence_line(specs, Vector2(-145.0, NORTH_FENCE_Z), Vector2(-145.0, -462.0))
	_append_fence_line(specs, Vector2(145.0, NORTH_FENCE_Z), Vector2(145.0, -462.0))
	_append_fence_line(specs, Vector2(-145.0, -462.0), Vector2(145.0, -462.0))
	_append_fence_line(
		specs, Vector2(-FLANK_FENCE_X, FLANK_FENCE_Z.x), Vector2(-FLANK_FENCE_X, FLANK_FENCE_Z.y)
	)
	_append_fence_line(
		specs, Vector2(FLANK_FENCE_X, FLANK_FENCE_Z.x), Vector2(FLANK_FENCE_X, FLANK_FENCE_Z.y)
	)
	return specs


static func _append_fence_line(out: Array[Dictionary], from_xz: Vector2, to_xz: Vector2) -> void:
	var delta := to_xz - from_xz
	var length := delta.length()
	var count := maxi(1, int(round(length / FENCE_STEP_M)))
	var yaw := atan2(-delta.y, delta.x)
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var pt := from_xz.lerp(to_xz, t)
		(
			out
			. append(
				{
					"stem": "tp_metal_fence_01a",
					"pos": Vector3(pt.x, FENCE_GROUND_Y, pt.y),
					"yaw": yaw,
				}
			)
		)


## Runway edge lights, threshold wingbars, and PAPI light banks scaled to
## `runway_size` (small 384 m, medium 576 m, large 768 m).
static func runway_edge_light_specs(runway_size: String) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var len_m := Runway.length_m(runway_size)
	if len_m <= 0.0:
		return specs
	var half := len_m * 0.5
	var start_x := -half + 48.0
	var end_x := half - 48.0
	var caution_x := half - 144.0
	var z_north := StandPlacement.RUNWAY_Z - 32.6
	var z_south := StandPlacement.RUNWAY_Z + 32.6

	var x := start_x
	while x <= end_x + 0.1:
		var stem := "runway_edge_light_amber" if absf(x) >= caution_x else "runway_edge_light_white"
		var near_north_conn := false
		for conn: Dictionary in NORTH_CONNECTORS:
			if absf(x - float(conn["x"])) <= float(conn["clear_m"]):
				near_north_conn = true
				break
		if not near_north_conn:
			specs.append({"stem": stem, "pos": Vector3(x, LIGHT_GROUND_Y, z_north), "yaw": 0.0})
		var near_stub := false
		for sx: float in STUB_XS:
			if absf(x - sx) < STUB_CLEAR_M:
				near_stub = true
				break
		if not near_stub:
			specs.append({"stem": stem, "pos": Vector3(x, LIGHT_GROUND_Y, z_south), "yaw": 0.0})
		x += RUNWAY_EDGE_STEP_M

	for end_sign: float in [-1.0, 1.0]:
		var tx := end_sign * (half - 48.0)
		var yaw := -PI * 0.5 if end_sign < 0.0 else PI * 0.5
		for k in 3:
			var step := float(k) * 0.85
			var north_pos := Vector3(tx, LIGHT_GROUND_Y, StandPlacement.RUNWAY_Z - 33.2 - step)
			if _clears_taxi_signs(north_pos):
				specs.append({"stem": "runway_threshold_light", "pos": north_pos, "yaw": yaw})
			var south_pos := Vector3(tx, LIGHT_GROUND_Y, StandPlacement.RUNWAY_Z + 33.2 + step)
			if _clears_taxi_signs(south_pos):
				specs.append({"stem": "runway_threshold_light", "pos": south_pos, "yaw": yaw})

	var papi_z := StandPlacement.RUNWAY_Z - 35.2
	(
		specs
		. append(
			{
				"stem": "papi_light_bank",
				"pos": Vector3(-half + 84.0, LIGHT_GROUND_Y, papi_z),
				"yaw": -PI * 0.5,
			}
		)
	)
	(
		specs
		. append(
			{
				"stem": "papi_light_bank",
				"pos": Vector3(half - 84.0, LIGHT_GROUND_Y, papi_z),
				"yaw": PI * 0.5,
			}
		)
	)
	return specs


static func _clears_taxi_signs(pos: Vector3) -> bool:
	var sign_z := StandPlacement.RUNWAY_Z + 32.0 + AirsideProps.SIGN_PAST_EDGE_M
	if absf(pos.z - sign_z) > 0.70:
		return true
	var sign_x_off := TaxiPaving.WIDTH_M * 0.5 + AirsideProps.SIGN_SETBACK_M
	for sx: float in STUB_XS:
		if absf(pos.x - (sx + sign_x_off)) <= 3.6:
			return false
	return true


## Blue taxiway edge lights placed along outer taxiway pavement shoulders,
## filtered clear of intersections, stand pads, runway, and terminal site.
static func taxi_edge_light_specs(
	strips: Array[Dictionary], pads: Array[Rect2], runway_size: String
) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var site_rect: Rect2 = SITE.grid_rect().grow(1.0)
	var rwy_rect := TaxiwayWorks.runway_rect(runway_size).grow(1.5)
	var accepted: Array[Vector2] = []

	for strip in strips:
		if strip.has("quad"):
			continue
		var rect: Rect2 = strip["rect"]
		var across_x: bool = strip["across_x"]
		if across_x:
			var z := rect.position.y + 8.0
			while z <= rect.end.y - 6.0:
				for sx: float in [-1.0, 1.0]:
					var cand := Vector2(rect.get_center().x + sx * TAXI_LIGHT_OFFSET_M, z)
					_try_accept_taxi_light(cand, strips, pads, rwy_rect, site_rect, accepted, specs)
				z += TAXI_EDGE_STEP_M
		else:
			var x := rect.position.x + 8.0
			while x <= rect.end.x - 6.0:
				for sz: float in [-1.0, 1.0]:
					var cand := Vector2(x, rect.get_center().y + sz * TAXI_LIGHT_OFFSET_M)
					_try_accept_taxi_light(cand, strips, pads, rwy_rect, site_rect, accepted, specs)
				x += TAXI_EDGE_STEP_M
	_append_north_connector_lights(rwy_rect, accepted, specs)
	return specs


static func _append_north_connector_lights(
	rwy_rect: Rect2, accepted: Array[Vector2], specs: Array[Dictionary]
) -> void:
	for conn: Dictionary in NORTH_CONNECTORS:
		var cx := float(conn["x"])
		var hw := float(conn["half_width"])
		for pair: Array in [[-381.5, hw + 3.5], [-376.0, hw + 3.0]]:
			var lz := float(pair[0])
			var off_x := float(pair[1])
			for sx: float in [-1.0, 1.0]:
				var cand := Vector2(cx + sx * off_x, lz)
				if rwy_rect.has_point(cand):
					continue
				accepted.append(cand)
				specs.append(
					{"stem": "taxi_edge_light", "pos": Vector3(cand.x, LIGHT_GROUND_Y, cand.y)}
				)


static func _try_accept_taxi_light(
	cand: Vector2,
	strips: Array[Dictionary],
	pads: Array[Rect2],
	rwy_rect: Rect2,
	site_rect: Rect2,
	accepted: Array[Vector2],
	specs: Array[Dictionary]
) -> void:
	if rwy_rect.has_point(cand) or site_rect.has_point(cand):
		return
	for s in strips:
		if not s.has("quad") and (s["rect"] as Rect2).grow(0.45).has_point(cand):
			return
	for pad in pads:
		if pad.grow(0.5).has_point(cand):
			return
	for prev in accepted:
		if prev.distance_to(cand) < TAXI_LIGHT_MIN_SPACING_M:
			return
	accepted.append(cand)
	specs.append({"stem": "taxi_edge_light", "pos": Vector3(cand.x, LIGHT_GROUND_Y, cand.y)})


func _ready() -> void:
	_landmarks_root = Node3D.new()
	_landmarks_root.name = "Landmarks"
	add_child(_landmarks_root)
	_runway_root = Node3D.new()
	_runway_root.name = "RunwayDressing"
	add_child(_runway_root)
	_taxi_lights_root = Node3D.new()
	_taxi_lights_root.name = "TaxiEdgeLights"
	add_child(_taxi_lights_root)
	_apron_lights_root = Node3D.new()
	_apron_lights_root.name = "ApronLights"
	add_child(_apron_lights_root)

	_build_landmarks()
	_operations_life = AirfieldOperationsLife.new()
	_operations_life.name = "OperationsLife"
	_operations_life.clock = _resolve_clock()
	_operations_life.radar_node = _radar_node
	_operations_life.windsock_node = _windsock_node
	add_child(_operations_life)
	if flights != null:
		flights.runway.size_changed.connect(rebuild_for_runway)
		rebuild_for_runway(flights.runway.size)
	else:
		rebuild_for_runway(Runway.SMALL)
	refresh_taxi_lights()
	_apply_night_glow()


func set_night_glow(strength: float) -> void:
	_night_glow = clampf(strength, 0.0, 1.0)
	_apply_night_glow()


func night_glow() -> float:
	return _night_glow


func _exit_tree() -> void:
	GROUND_MATERIAL.set_shader_parameter("runway_half_length", Runway.length_m(Runway.SMALL) * 0.5)


func _process(_delta: float) -> void:
	if airside != null and airside.paving.mesh != null:
		var mesh_id := airside.paving.mesh.get_instance_id()
		if mesh_id != _last_paving_id:
			refresh_taxi_lights()


func rebuild_for_runway(runway_size: String) -> void:
	if runway_size == _last_runway_size and _runway_root.get_child_count() > 0:
		return
	_last_runway_size = runway_size
	var half_len := Runway.length_m(runway_size) * 0.5
	if half_len > 0.0:
		GROUND_MATERIAL.set_shader_parameter("runway_half_length", half_len)
	_clear_children(_runway_root)

	var markings := MeshInstance3D.new()
	markings.name = "RunwayMarkings"
	markings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	markings.mesh = _build_runway_markings_mesh(runway_size)
	_runway_root.add_child(markings)

	var wear := MeshInstance3D.new()
	wear.name = "RunwayWear"
	wear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wear.mesh = _build_runway_wear_mesh(runway_size)
	_runway_root.add_child(wear)

	var rwy_specs := runway_edge_light_specs(runway_size)
	var glows: Array[Dictionary] = []
	for spec in rwy_specs:
		var node := (_scene(PROPS_DIR + spec["stem"] + ".glb").instantiate()) as Node3D
		node.position = spec["pos"]
		node.rotation.y = spec["yaw"]
		_runway_root.add_child(node)
		_append_glow_for_spec(glows, spec)
	_runway_glow_items = glows
	_runway_glow_mesh = _build_glow_multimesh("RunwayLightGlows", glows)
	if _runway_glow_mesh != null:
		_runway_root.add_child(_runway_glow_mesh)
	_apply_glow_to_multimesh(_runway_glow_mesh, _runway_glow_items)


func refresh_taxi_lights() -> void:
	if airside == null:
		return
	_last_paving_id = (airside.paving.mesh.get_instance_id() if airside.paving.mesh != null else 0)
	_clear_children(_taxi_lights_root)
	var rwy_size := flights.runway.size if flights != null else Runway.SMALL
	var taxi_specs := taxi_edge_light_specs(airside.paving.shown, airside.paving.pads, rwy_size)
	var glows: Array[Dictionary] = []
	for spec in taxi_specs:
		var node := (_scene(PROPS_DIR + spec["stem"] + ".glb").instantiate()) as Node3D
		node.position = spec["pos"]
		_taxi_lights_root.add_child(node)
		_append_glow_for_spec(glows, spec)
	_taxi_glow_items = glows
	_taxi_glow_mesh = _build_glow_multimesh("TaxiLightGlows", glows)
	if _taxi_glow_mesh != null:
		_taxi_lights_root.add_child(_taxi_glow_mesh)
	_rebuild_apron_lights()
	_apply_night_glow()


func _build_landmarks() -> void:
	var apron := MeshInstance3D.new()
	apron.name = "OperationsApron"
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	apron.mesh = _build_service_apron_mesh()
	_landmarks_root.add_child(apron)

	var connectors := MeshInstance3D.new()
	connectors.name = "OperationsConnectors"
	connectors.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	connectors.mesh = _build_service_connectors_mesh()
	_landmarks_root.add_child(connectors)

	var apron_marks := MeshInstance3D.new()
	apron_marks.name = "OperationsApronMarkings"
	apron_marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	apron_marks.mesh = _build_service_apron_markings_mesh()
	_landmarks_root.add_child(apron_marks)

	for spec in landmark_specs():
		var path: String = spec["dir"] + spec["stem"] + ".glb"
		var node := (_scene(path).instantiate()) as Node3D
		if VEHICLE_STEMS.has(spec["stem"]):
			PlaneView._apply_tinted_glass(node)
		node.position = spec["pos"]
		node.rotation.y = deg_to_rad(float(spec["yaw_deg"]))
		var s := float(spec.get("scale", 1.0))
		if not is_equal_approx(s, 1.0):
			node.scale = Vector3.ONE * s
		_landmarks_root.add_child(node)
		if spec["stem"] == "tp_radar_01a":
			_radar_node = node
		elif spec["stem"] == "windsock":
			_windsock_node = node

	for fspec in fence_specs():
		var fnode := (_scene(LANDMARKS_DIR + fspec["stem"] + ".glb").instantiate()) as Node3D
		fnode.position = fspec["pos"]
		fnode.rotation.y = fspec["yaw"]
		_landmarks_root.add_child(fnode)


func _build_service_apron_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	_add_flat_quad(APRON_RECT, APRON_TOP_Y, CONCRETE_UV, verts, normals, uvs, index)

	var skirt_verts := PackedVector3Array()
	var skirt_normals := PackedVector3Array()
	var skirt_uvs := PackedVector2Array()
	var skirt_index := PackedInt32Array()
	var corners := [
		Vector3(APRON_RECT.position.x, APRON_TOP_Y, APRON_RECT.position.y),
		Vector3(APRON_RECT.end.x, APRON_TOP_Y, APRON_RECT.position.y),
		Vector3(APRON_RECT.end.x, APRON_TOP_Y, APRON_RECT.end.y),
		Vector3(APRON_RECT.position.x, APRON_TOP_Y, APRON_RECT.end.y),
	]
	var out_norms := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var base := skirt_verts.size()
		(
			skirt_verts
			. append_array(
				[
					a,
					b,
					Vector3(b.x, APRON_SKIRT_Y, b.z),
					Vector3(a.x, APRON_SKIRT_Y, a.z),
				]
			)
		)
		for _k in 4:
			skirt_normals.append(out_norms[i])
			skirt_uvs.append(CONCRETE_UV)
		skirt_index.append_array(
			PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2])
		)

	var out := ArrayMesh.new()
	_commit_surface(out, verts, normals, uvs, index, TaxiPaving.MATERIAL)
	_commit_surface(out, skirt_verts, skirt_normals, skirt_uvs, skirt_index, TaxiPaving.MATERIAL)
	return out


func _build_service_connectors_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var sw := TaxiPaving.SHOULDER_WIDTH_M
	var sh_y := APRON_TOP_Y - TaxiPaving.SHOULDER_DROP_M
	var fillet_uv := Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_FROM)
	var sh_uv := TaxiPaving.SHOULDER_UV
	var z_mid0 := CONNECTOR_APRON_Z + CONNECTOR_APRON_FILLET_R
	var z_mid1 := CONNECTOR_RUNWAY_Z - CONNECTOR_RUNWAY_FILLET_R

	for conn: Dictionary in NORTH_CONNECTORS:
		var cx := float(conn["x"])
		var hw := float(conn["half_width"])
		var x0 := cx - hw
		var x1 := cx + hw
		_add_banded_ns_quad(
			Rect2(x0, CONNECTOR_APRON_Z, 2.0 * hw, CONNECTOR_SOUTH_Z - CONNECTOR_APRON_Z),
			APRON_TOP_Y,
			verts,
			normals,
			uvs,
			index
		)
		for sx: float in [-1.0, 1.0]:
			var edge_x := x0 if sx < 0.0 else x1
			var du := Vector2(sx, 0.0)
			var outer_pts: Array[Vector2] = []

			var corner_ap := Vector2(edge_x, CONNECTOR_APRON_Z)
			var dv_ap := Vector2(0.0, 1.0)
			var r_ap := CONNECTOR_APRON_FILLET_R
			var c_ap := corner_ap + (du + dv_ap) * r_ap
			var sh_c_ap := corner_ap + du * (r_ap + sw) + dv_ap * r_ap
			for i in CONNECTOR_FILLET_SEGMENTS:
				var a0 := (
					(PI * 0.5)
					* float(CONNECTOR_FILLET_SEGMENTS - i)
					/ float(CONNECTOR_FILLET_SEGMENTS)
				)
				var a1 := (
					(PI * 0.5)
					* float(CONNECTOR_FILLET_SEGMENTS - i - 1)
					/ float(CONNECTOR_FILLET_SEGMENTS)
				)
				var n0 := du * cos(a0) + dv_ap * sin(a0)
				var n1 := du * cos(a1) + dv_ap * sin(a1)
				var p0 := c_ap - n0 * r_ap
				var p1 := c_ap - n1 * r_ap
				var s0 := sh_c_ap - n0 * r_ap
				var s1 := sh_c_ap - n1 * r_ap
				_add_flat_tri_xz(
					corner_ap, p0, p1, APRON_TOP_Y, fillet_uv, verts, normals, uvs, index
				)
				_add_flat_quad_xz(p0, p1, s1, s0, sh_y, sh_uv, verts, normals, uvs, index)
				if i == 0:
					outer_pts.append(s0)
				outer_pts.append(s1)

			var sh_rect := Rect2(edge_x - sw if sx < 0.0 else edge_x, z_mid0, sw, z_mid1 - z_mid0)
			_add_flat_quad(sh_rect, sh_y, sh_uv, verts, normals, uvs, index)

			var corner_rw := Vector2(edge_x, CONNECTOR_RUNWAY_Z)
			var dv_rw := Vector2(0.0, -1.0)
			var r_rw := CONNECTOR_RUNWAY_FILLET_R
			var c_rw := corner_rw + (du + dv_rw) * r_rw
			var sh_c_rw := corner_rw + du * (r_rw + sw) + dv_rw * r_rw
			for i in CONNECTOR_FILLET_SEGMENTS:
				var a0 := (PI * 0.5) * float(i) / float(CONNECTOR_FILLET_SEGMENTS)
				var a1 := (PI * 0.5) * float(i + 1) / float(CONNECTOR_FILLET_SEGMENTS)
				var n0 := du * cos(a0) + dv_rw * sin(a0)
				var n1 := du * cos(a1) + dv_rw * sin(a1)
				var p0 := c_rw - n0 * r_rw
				var p1 := c_rw - n1 * r_rw
				var s0 := sh_c_rw - n0 * r_rw
				var s1 := sh_c_rw - n1 * r_rw
				_add_flat_tri_xz(
					corner_rw, p0, p1, APRON_TOP_Y, fillet_uv, verts, normals, uvs, index
				)
				_add_flat_quad_xz(p0, p1, s1, s0, sh_y, sh_uv, verts, normals, uvs, index)
				if i == 0:
					outer_pts.append(s0)
				outer_pts.append(s1)

			for k in range(outer_pts.size() - 1):
				var a := outer_pts[k]
				var b := outer_pts[k + 1]
				if a.distance_squared_to(b) < 0.0001:
					continue
				var out_n := Vector3(b.y - a.y, 0.0, a.x - b.x).normalized() * sx
				_add_vertical_skirt_quad(
					a, b, sh_y, APRON_SKIRT_Y, out_n, sh_uv, verts, normals, uvs, index
				)

	var out := ArrayMesh.new()
	_commit_surface(out, verts, normals, uvs, index, TaxiPaving.MATERIAL)
	return out


func _build_service_apron_markings_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var y := APRON_TOP_Y + 0.01

	var inset := 1.4
	var w := 0.45
	var south_spans: Array[Vector2] = [
		Vector2(APRON_RECT.position.x + inset, APRON_RECT.end.x - inset)
	]
	for conn: Dictionary in NORTH_CONNECTORS:
		var cx := float(conn["x"])
		var mouth := float(conn["half_width"]) + CONNECTOR_APRON_FILLET_R
		south_spans = _subtract_span(south_spans, cx - mouth, cx + mouth)
	for span in south_spans:
		_add_flat_quad(
			Rect2(span.x, APRON_RECT.end.y - inset - w, span.y - span.x, w),
			y,
			YELLOW_UV,
			verts,
			normals,
			uvs,
			index
		)
	for sx: float in [APRON_RECT.position.x + inset, APRON_RECT.end.x - inset - w]:
		_add_flat_quad(
			Rect2(sx, APRON_RECT.position.y + inset, w, APRON_RECT.size.y - 2.0 * inset),
			y,
			YELLOW_UV,
			verts,
			normals,
			uvs,
			index
		)

	_add_connector_centerlines(y, verts, normals, uvs, index)
	_add_connector_edge_markings(y, verts, normals, uvs, index)
	_add_connector_hold_short_bars(y, verts, normals, uvs, index)

	for bx: float in [-56.0, -48.0, -40.0]:
		_add_flat_quad(Rect2(bx, -418.0, 0.25, 13.0), y, WHITE_UV, verts, normals, uvs, index)
	var out := ArrayMesh.new()
	_commit_surface(out, verts, normals, uvs, index, TaxiMarkings.material())
	return out


func _add_connector_centerlines(
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var hold_north := float(CONNECTOR_HOLD_SOLID_ZS[0]) - CONNECTOR_HOLD_LINE_M * 0.5 - 0.3
	var hold_south := float(CONNECTOR_HOLD_DASH_ZS[1]) + CONNECTOR_HOLD_LINE_M * 0.5 + 0.3
	_add_flat_quad(
		Rect2(-36.25, -392.0, 0.5, hold_north - (-392.0)), y, YELLOW_UV, verts, normals, uvs, index
	)
	_add_flat_quad(
		Rect2(-36.25, hold_south, 0.5, CONNECTOR_RUNWAY_Z - hold_south),
		y,
		YELLOW_UV,
		verts,
		normals,
		uvs,
		index
	)
	_add_flat_quad(
		Rect2(11.75, -388.2, 0.5, hold_north - (-388.2)), y, YELLOW_UV, verts, normals, uvs, index
	)
	_add_flat_quad(
		Rect2(11.75, hold_south, 0.5, CONNECTOR_RUNWAY_Z - hold_south),
		y,
		YELLOW_UV,
		verts,
		normals,
		uvs,
		index
	)

	# Hangar 2 lead-in from doorway (-411.0), MaintenancePlane stop T-bar (-393.0),
	# and smooth S-curve onto Connector 2 (x = 84.0).
	_add_flat_quad(Rect2(95.75, -411.0, 0.5, 17.8), y, YELLOW_UV, verts, normals, uvs, index)
	_add_flat_quad(Rect2(94.4, -393.2, 3.2, 0.4), y, YELLOW_UV, verts, normals, uvs, index)
	_add_flat_quad(Rect2(95.75, -392.8, 0.5, 5.8), y, YELLOW_UV, verts, normals, uvs, index)
	var curve_segs := 16
	var z_c0 := -387.0
	var z_c1 := -379.0
	for i in curve_segs:
		var t0 := float(i) / float(curve_segs)
		var t1 := float(i + 1) / float(curve_segs)
		var s0 := t0 * t0 * (3.0 - 2.0 * t0)
		var s1 := t1 * t1 * (3.0 - 2.0 * t1)
		var p0 := Vector2(lerpf(96.0, 84.0, s0), lerpf(z_c0, z_c1, t0))
		var p1 := Vector2(lerpf(96.0, 84.0, s1), lerpf(z_c0, z_c1, t1))
		var dx0 := -12.0 * 6.0 * t0 * (1.0 - t0)
		var dx1 := -12.0 * 6.0 * t1 * (1.0 - t1)
		var dz := z_c1 - z_c0
		var n0 := Vector2(-dz, dx0).normalized() * 0.25
		var n1 := Vector2(-dz, dx1).normalized() * 0.25
		_add_flat_quad_xz(
			p0 + n0, p1 + n1, p1 - n1, p0 - n0, y, YELLOW_UV, verts, normals, uvs, index
		)
	_add_flat_quad(
		Rect2(83.75, z_c1, 0.5, hold_north - z_c1), y, YELLOW_UV, verts, normals, uvs, index
	)
	_add_flat_quad(
		Rect2(83.75, hold_south, 0.5, CONNECTOR_RUNWAY_Z - hold_south),
		y,
		YELLOW_UV,
		verts,
		normals,
		uvs,
		index
	)


func _add_connector_edge_markings(
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var half_w := TaxiMarkings.EDGE_LINE_W * 0.5
	var z_mid0 := CONNECTOR_APRON_Z + CONNECTOR_APRON_FILLET_R
	var z_mid1 := CONNECTOR_RUNWAY_Z - CONNECTOR_RUNWAY_FILLET_R
	for conn: Dictionary in NORTH_CONNECTORS:
		var cx := float(conn["x"])
		var hw := float(conn["half_width"])
		for sx: float in [-1.0, 1.0]:
			var edge_x := cx + sx * hw
			var du := Vector2(sx, 0.0)
			for inset: float in [TaxiMarkings.EDGE_INSET_INNER_M, TaxiMarkings.EDGE_INSET_OUTER_M]:
				var line_x := edge_x - sx * inset
				_add_flat_quad(
					Rect2(line_x - half_w, z_mid0, TaxiMarkings.EDGE_LINE_W, z_mid1 - z_mid0),
					y,
					YELLOW_UV,
					verts,
					normals,
					uvs,
					index
				)
				_add_connector_fillet_line_arc(
					{
						"corner": Vector2(edge_x, CONNECTOR_APRON_Z),
						"du": du,
						"dv": Vector2(0.0, 1.0),
						"r": CONNECTOR_APRON_FILLET_R,
						"inset": inset,
						"half_w": half_w,
						"y": y,
					},
					verts,
					normals,
					uvs,
					index
				)
				_add_connector_fillet_line_arc(
					{
						"corner": Vector2(edge_x, CONNECTOR_RUNWAY_Z),
						"du": du,
						"dv": Vector2(0.0, -1.0),
						"r": CONNECTOR_RUNWAY_FILLET_R,
						"inset": inset,
						"half_w": half_w,
						"y": y,
					},
					verts,
					normals,
					uvs,
					index
				)


func _add_connector_fillet_line_arc(
	spec: Dictionary,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var corner: Vector2 = spec["corner"]
	var du: Vector2 = spec["du"]
	var dv: Vector2 = spec["dv"]
	var r: float = spec["r"]
	var inset: float = spec["inset"]
	var half_w: float = spec["half_w"]
	var y: float = spec["y"]
	var center := corner + (du + dv) * r
	var r_in := r + inset - half_w
	var r_out := r + inset + half_w
	for i in CONNECTOR_FILLET_SEGMENTS:
		var a0 := (PI * 0.5) * float(i) / float(CONNECTOR_FILLET_SEGMENTS)
		var a1 := (PI * 0.5) * float(i + 1) / float(CONNECTOR_FILLET_SEGMENTS)
		var n0 := du * cos(a0) + dv * sin(a0)
		var n1 := du * cos(a1) + dv * sin(a1)
		_add_flat_quad_xz(
			center - n0 * r_in,
			center - n1 * r_in,
			center - n1 * r_out,
			center - n0 * r_out,
			y,
			YELLOW_UV,
			verts,
			normals,
			uvs,
			index
		)


func _add_connector_hold_short_bars(
	y: float,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var half_l := CONNECTOR_HOLD_LINE_M * 0.5
	var step := CONNECTOR_HOLD_DASH_LEN_M + CONNECTOR_HOLD_DASH_GAP_M
	for conn: Dictionary in NORTH_CONNECTORS:
		var cx := float(conn["x"])
		var bar_hw := float(conn["half_width"]) - CONNECTOR_HOLD_INSET_M
		for sz: float in CONNECTOR_HOLD_SOLID_ZS:
			_add_flat_quad(
				Rect2(cx - bar_hw, sz - half_l, 2.0 * bar_hw, CONNECTOR_HOLD_LINE_M),
				y,
				YELLOW_UV,
				verts,
				normals,
				uvs,
				index
			)
		var dash_count := int(floor((2.0 * bar_hw + CONNECTOR_HOLD_DASH_GAP_M) / step))
		var total_w := (
			float(dash_count) * CONNECTOR_HOLD_DASH_LEN_M
			+ float(dash_count - 1) * CONNECTOR_HOLD_DASH_GAP_M
		)
		var x0 := cx - total_w * 0.5
		for dz: float in CONNECTOR_HOLD_DASH_ZS:
			for d in dash_count:
				var dx := x0 + float(d) * step
				_add_flat_quad(
					Rect2(dx, dz - half_l, CONNECTOR_HOLD_DASH_LEN_M, CONNECTOR_HOLD_LINE_M),
					y,
					YELLOW_UV,
					verts,
					normals,
					uvs,
					index
				)


func _build_runway_markings_mesh(runway_size: String) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var half := Runway.length_m(runway_size) * 0.5
	if half <= 0.0:
		return ArrayMesh.new()
	var rz := StandPlacement.RUNWAY_Z
	var y := RUNWAY_MARKING_Y

	# Continuous white side edge lines across the usable runway between thresholds.
	var usable_x0 := -half + 48.0
	var usable_w := (half - 48.0) * 2.0
	_add_flat_quad(
		Rect2(usable_x0, rz - 28.45, usable_w, 0.9), y, WHITE_UV, verts, normals, uvs, index
	)
	_add_flat_quad(
		Rect2(usable_x0, rz + 27.55, usable_w, 0.9), y, WHITE_UV, verts, normals, uvs, index
	)

	# End-only threshold bars, piano keys, TDZ bars, aiming-point bars, and blast-pad chevrons.
	for end_sign: float in [-1.0, 1.0]:
		var tx := end_sign * (half - 48.0)
		var bar_x := tx if end_sign < 0.0 else tx - 2.2
		_add_flat_quad(Rect2(bar_x, rz - 28.45, 2.2, 56.9), y, WHITE_UV, verts, normals, uvs, index)
		var key_x0 := (-half + 52.0) if end_sign < 0.0 else (half - 68.0)
		for k in 8:
			var kz := rz - 21.0 + float(k) * 6.0 - 0.9
			_add_flat_quad(Rect2(key_x0, kz, 16.0, 1.8), y, WHITE_UV, verts, normals, uvs, index)
		var tdz_x := end_sign * (half - 78.0)
		_add_flat_quad(
			Rect2(tdz_x - 5.0, rz - 7.8, 10.0, 1.6), y, WHITE_UV, verts, normals, uvs, index
		)
		_add_flat_quad(
			Rect2(tdz_x - 5.0, rz + 6.2, 10.0, 1.6), y, WHITE_UV, verts, normals, uvs, index
		)
		var aim_x := end_sign * (half - 104.0)
		_add_flat_quad(
			Rect2(aim_x - 11.0, rz - 11.3, 22.0, 3.6), y, WHITE_UV, verts, normals, uvs, index
		)
		_add_flat_quad(
			Rect2(aim_x - 11.0, rz + 7.7, 22.0, 3.6), y, WHITE_UV, verts, normals, uvs, index
		)
		for cx_off: float in [16.0, 32.0]:
			var tip_x := end_sign * (half - cx_off)
			var wing_x := tip_x - end_sign * 10.0
			for side_z: float in [-1.0, 1.0]:
				_add_angled_quad(
					[
						Vector3(tip_x, y, rz),
						Vector3(wing_x, y, rz + side_z * 16.0),
						Vector3(wing_x - end_sign * 2.4, y, rz + side_z * 16.0),
						Vector3(tip_x - end_sign * 2.4, y, rz),
					],
					YELLOW_UV,
					verts,
					normals,
					uvs,
					index
				)

	# Evenly spaced centerline dashes strictly inside the threshold piano keys.
	var x_min := -half + 74.0
	var span := (half - 74.0) * 2.0
	var dash_len := 14.0
	var count := maxi(3, roundi((span + 12.0) / 26.0))
	if count % 2 == 0:
		count += 1
	var step := (span - dash_len) / float(count - 1)
	for i in count:
		var dx := x_min + float(i) * step
		_add_flat_quad(Rect2(dx, rz - 0.55, dash_len, 1.1), y, WHITE_UV, verts, normals, uvs, index)

	var out := ArrayMesh.new()
	_commit_surface(out, verts, normals, uvs, index, TaxiMarkings.material())
	return out


func _build_runway_wear_mesh(runway_size: String) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var rz := StandPlacement.RUNWAY_Z
	var half := Runway.length_m(runway_size) * 0.5
	if half <= 0.0:
		return ArrayMesh.new()
	var zones := [
		[-half + 104.0, 0.0, 1.0],
		[half - 104.0, 1.0, 0.0],
	]
	for zone: Array in zones:
		var zx: float = zone[0]
		var u0: float = zone[1]
		var u1: float = zone[2]
		var base := verts.size()
		verts.append(Vector3(zx - 22.0, RUNWAY_WEAR_Y, rz - 9.5))
		verts.append(Vector3(zx + 22.0, RUNWAY_WEAR_Y, rz - 9.5))
		verts.append(Vector3(zx + 22.0, RUNWAY_WEAR_Y, rz + 9.5))
		verts.append(Vector3(zx - 22.0, RUNWAY_WEAR_Y, rz + 9.5))
		for _i in 4:
			normals.append(Vector3.UP)
		uvs.append_array([Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0)])
		index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var out := ArrayMesh.new()
	_commit_surface(out, verts, normals, uvs, index, WEAR_MATERIAL)
	return out


static func _append_glow_for_spec(out: Array[Dictionary], spec: Dictionary) -> void:
	var stem: String = spec["stem"]
	var pos: Vector3 = spec["pos"]
	if stem == "taxi_edge_light":
		out.append(
			{
				"pos": pos + Vector3(0.0, 0.28, 0.0),
				"size": 1.35,
				"col": Color(0.24, 0.68, 1.0, 0.92)
			}
		)
	elif stem == "runway_edge_light_white":
		out.append(
			{
				"pos": pos + Vector3(0.0, 0.30, 0.0),
				"size": 1.50,
				"col": Color(1.0, 0.96, 0.88, 0.92)
			}
		)
	elif stem == "runway_edge_light_amber":
		out.append(
			{
				"pos": pos + Vector3(0.0, 0.30, 0.0),
				"size": 1.50,
				"col": Color(1.0, 0.65, 0.14, 0.95)
			}
		)
	elif stem == "runway_threshold_light":
		out.append(
			{
				"pos": pos + Vector3(0.0, 0.22, 0.0),
				"size": 1.35,
				"col": Color(0.24, 1.0, 0.44, 0.85)
			}
		)
	elif stem == "papi_light_bank":
		var yaw := float(spec.get("yaw", 0.0))
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		var xs: Array[float] = [-2.4, -0.8, 0.8, 2.4]
		for i in 4:
			var col := Color(1.0, 0.22, 0.18, 0.95) if i < 2 else Color(1.0, 0.98, 0.90, 0.95)
			out.append(
				{"pos": pos + right * xs[i] + Vector3(0.0, 0.22, 0.0), "size": 1.35, "col": col}
			)


static func _build_glow_multimesh(
	node_name: String, items: Array[Dictionary]
) -> MultiMeshInstance3D:
	if items.is_empty():
		return null
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = items.size()
	for i in items.size():
		var item := items[i]
		var s: float = item["size"]
		var xform := Transform3D(Basis.from_scale(Vector3(s, s, 1.0)), item["pos"])
		mm.set_instance_transform(i, xform)
		mm.set_instance_color(i, item["col"])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = GLOW_MATERIAL
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


func _rebuild_apron_lights() -> void:
	if _apron_lights_root == null:
		return
	_clear_children(_apron_lights_root)
	_apron_omni_lights.clear()
	_add_apron_omni(Vector3(12.0, 7.5, -402.0))
	_add_apron_omni(Vector3(96.0, 7.5, -404.0))
	_add_apron_omni(Vector3(-82.0, 7.5, -404.0))
	if airside != null:
		for pad: Rect2 in airside.paving.pads:
			var center := pad.get_center()
			_add_apron_omni(Vector3(center.x, 6.5, center.y))


func _add_apron_omni(pos: Vector3) -> void:
	var omni := OmniLight3D.new()
	omni.position = pos
	omni.light_color = APRON_LIGHT_COLOR
	omni.omni_range = APRON_LIGHT_RANGE
	omni.omni_attenuation = 0.75
	omni.shadow_enabled = false
	_apron_lights_root.add_child(omni)
	_apron_omni_lights.append(omni)


func _apply_night_glow() -> void:
	_apply_glow_to_multimesh(_runway_glow_mesh, _runway_glow_items)
	_apply_glow_to_multimesh(_taxi_glow_mesh, _taxi_glow_items)
	var lit := _night_glow > 0.005
	for omni in _apron_omni_lights:
		if is_instance_valid(omni):
			omni.visible = lit
			omni.light_energy = APRON_LIGHT_ENERGY * _night_glow


static func glow_rgb_scale(strength: float) -> float:
	return lerpf(DAY_GLOW_RGB_SCALE, NIGHT_GLOW_RGB_SCALE, clampf(strength, 0.0, 1.0))


func _apply_glow_to_multimesh(
	mmi: MultiMeshInstance3D, items: Array[Dictionary], day_floor := DAY_GLOW_ALPHA_SCALE
) -> void:
	if mmi == null or mmi.multimesh == null or items.is_empty():
		return
	var mm := mmi.multimesh
	var size_mul := lerpf(DAY_GLOW_SIZE_SCALE, NIGHT_GLOW_SIZE_SCALE, _night_glow)
	var rgb_mul := glow_rgb_scale(_night_glow)
	var alpha_mul := lerpf(day_floor, NIGHT_GLOW_ALPHA_SCALE, _night_glow)
	mmi.visible = alpha_mul > 0.005
	for i in mini(items.size(), mm.instance_count):
		var item := items[i]
		var s := float(item["size"]) * size_mul
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, 1.0)), item["pos"]))
		var base: Color = item["col"]
		mm.set_instance_color(
			i,
			Color(
				base.r * rgb_mul,
				base.g * rgb_mul,
				base.b * rgb_mul,
				clampf(base.a * alpha_mul, 0.0, 1.0)
			)
		)


func _resolve_clock() -> SimClock:
	if clock != null:
		return clock
	if flights != null and flights.clock != null:
		return flights.clock
	if is_inside_tree():
		var root := get_tree().root
		if root != null:
			return root.find_child("SimClock", true, false) as SimClock
	return null


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path)
	return _scenes[path]


static func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.free()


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


static func _add_banded_ns_quad(
	rect: Rect2,
	y: float,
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
	(
		uvs
		. append_array(
			[
				Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_FROM),
				Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_TO),
				Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_TO),
				Vector2(TaxiPaving.ASPHALT_U, TaxiPaving.ASPHALT_V_FROM),
			]
		)
	)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


static func _add_flat_tri_xz(
	a: Vector2,
	b: Vector2,
	c: Vector2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var tri: Array[Vector2] = [a, b, c]
	var area := (
		(tri[0].x * tri[1].y - tri[1].x * tri[0].y)
		+ (tri[1].x * tri[2].y - tri[2].x * tri[1].y)
		+ (tri[2].x * tri[0].y - tri[0].x * tri[2].y)
	)
	if absf(area) < 0.0001:
		return
	if area < 0.0:
		tri = [a, c, b]
	var base := verts.size()
	for p in tri:
		verts.append(Vector3(p.x, y, p.y))
		normals.append(Vector3.UP)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2]))


static func _add_flat_quad_xz(
	a: Vector2,
	b: Vector2,
	c: Vector2,
	d: Vector2,
	y: float,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	_add_flat_tri_xz(a, b, c, y, uv, verts, normals, uvs, index)
	_add_flat_tri_xz(a, c, d, y, uv, verts, normals, uvs, index)


static func _add_vertical_skirt_quad(
	a: Vector2,
	b: Vector2,
	top_y: float,
	bot_y: float,
	out_n: Vector3,
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var quad: Array[Vector3] = [
		Vector3(a.x, top_y, a.y),
		Vector3(b.x, top_y, b.y),
		Vector3(b.x, bot_y, b.y),
		Vector3(a.x, bot_y, a.y),
	]
	if (quad[2] - quad[0]).cross(quad[1] - quad[0]).dot(out_n) < 0.0:
		quad.reverse()
	var base := verts.size()
	for pt in quad:
		verts.append(pt)
		normals.append(out_n)
		uvs.append(uv)
	index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


static func _subtract_span(intervals: Array[Vector2], cut_a: float, cut_b: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for seg in intervals:
		if cut_b <= seg.x or cut_a >= seg.y:
			out.append(seg)
			continue
		if cut_a > seg.x + 0.1:
			out.append(Vector2(seg.x, cut_a))
		if cut_b < seg.y - 0.1:
			out.append(Vector2(cut_b, seg.y))
	return out


static func _add_angled_quad(
	pts: Array[Vector3],
	uv: Vector2,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array
) -> void:
	var base := verts.size()
	verts.append_array(pts)
	for _i in 4:
		normals.append(Vector3.UP)
		uvs.append(uv)
	if (pts[1] - pts[0]).cross(pts[2] - pts[0]).y < 0.0:
		index.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	else:
		index.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))


static func _commit_surface(
	mesh: ArrayMesh,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	index: PackedInt32Array,
	mat: Material
) -> void:
	if index.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
