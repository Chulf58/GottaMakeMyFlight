class_name PlaneView
extends Node3D
## Draws one Toon plane for the flights of one gate (FlightSim.flight_gate(),
## so an occurrence issued before its contract moved is drawn at its own
## gate), on that gate's stand paths (PlaneFleet sets the gate): from a sky
## lead-in before
## APPROACH, through landing, the stand and takeoff, to a climb-out after
## DEPARTED. Every frame it lists the gate's flights that are in the sky window
## at the clock's interpolated time, oldest first, and draws the one at index
## `slot`, so a second PlaneView (slot 1) draws the arriving plane while the one
## before it is still climbing out. Everything comes from the sim's tick, each
## flight's start ticks and the clock's alpha; it keeps nothing between frames
## and never writes back. A flight that may have been listed after its full
## lead-in began (a contract's first day, a one-off) flies a short straight-in
## from SCHEDULED instead, entering where no camera can see it. A one-off added
## after its own SCHEDULED tick (FlightSim.add_flight allows past starts; tests
## and debug only) still appears partway along the straight-in. Past the sun's
## shadow distance it draws the plane's
## sun silhouette on the ground, so a far plane in the air still reads as
## airborne.
##
## On the ground (taxi in, at the stand, pushback, taxi out) the plane rides on
## the surface under it: the paving height (ground_height, y 0.2) on the site,
## the taxiway (y 0) off it, with a PAVING_RAMP_M ramp just outside the site's
## edge (ground_height_at()). On the site that is the site's own paving where
## the player owns the land (OwnedPaving) and the taxi paving, laid just under
## this height (TaxiPavingSite.on_site()), where not. Only the height changes; the
## Airside paths, and so the taxi lengths and timings, stay as they are.
##
## A taxi phase plays the pause the sim planned for it (FlightSim.taxi_plan(),
## decision runway-and-taxi-technical-design-movement-plan-analytic-bookings-
## planned-pauses, section 4): the plane stops at the hold line for the pause's
## ticks inside the phase's own budget, then goes on.

## The plane models by PlaneModels.PLANES name. The model drawn for a flight
## comes from its airline and plane class (PlaneClasses.model_for) and is never
## saved; a one-off flight, which has no contract, is drawn as the starter's.
const PLANE_SCENES := {
	"tp_plane_03a": preload("res://assets/planes/tp_plane_03a.glb"),
	"tp_plane_04a": preload("res://assets/planes/tp_plane_04a.glb"),
	"tp_plane_05a": preload("res://assets/planes/tp_plane_05a.glb"),
	"tp_plane_06a": preload("res://assets/planes/tp_plane_06a.glb"),
	"tp_plane_07a": preload("res://assets/planes/tp_plane_07a.glb"),
}
const GLASS_MATERIAL_NAME := "TP_Glass_1A_D"
const GLASS_MATERIAL_PATH := "res://assets/materials/tp_glass.tres"
const TINTED_GLASS_MATERIAL: Material = preload("res://assets/materials/tp_plane_glass_tinted.tres")
## The terminal site. Its owned plots are paved flat at its ground_height
## (tools/blender/terminal_site/build_terminal_site.py, OwnedPaving; user ruling
## site-paving-covers-only-the-owned-land-plots-and-grows-as-ea), and the taxi
## paving under the planes lies just under it on the rest (TaxiPavingSite.on_site()).
const SITE := preload("res://build/terminal_site.tres")
## How far outside the site's edge the ground rises from y 0 to the paving.
const PAVING_RAMP_M := 4.0
## The moving states whose poses roll on the ground.
const ON_GROUND: Array[int] = [
	FlightSim.State.TAXI_IN, FlightSim.State.PUSHBACK, FlightSim.State.TAXI_OUT
]
## pose_at phases beside the FlightSim states it passes through.
const PHASE_LEAD_IN := -1
const PHASE_CLIMB_OUT := FlightSim.State.DEPARTED
## Cache key of the straight-in track (drawn as PHASE_LEAD_IN).
const PHASE_STRAIGHT_IN := -2
## The previous moving state, whose path ends where this one begins.
const PREVIOUS_MOVE := {
	FlightSim.State.LANDING: FlightSim.State.APPROACH,
	FlightSim.State.TAXI_IN: FlightSim.State.LANDING,
	FlightSim.State.PUSHBACK: FlightSim.State.TAXI_IN,
	FlightSim.State.TAXI_OUT: FlightSim.State.PUSHBACK,
	FlightSim.State.TAKEOFF: FlightSim.State.TAXI_OUT,
}
## The moving state a standing state rests at the end of.
const REST_AFTER := {
	FlightSim.State.AT_STAND: FlightSim.State.TAXI_IN,
	FlightSim.State.DEBOARDING: FlightSim.State.TAXI_IN,
	FlightSim.State.BOARDING: FlightSim.State.TAXI_IN,
	FlightSim.State.DOORS_CLOSED: FlightSim.State.TAXI_IN,
}
## Darkness of the far ground silhouette once the real shadow has faded out.
const FAR_SHADOW_ALPHA := 0.4
## Stencil value the silhouette marks its pixels with.
const FAR_SHADOW_STENCIL := 7
## Lift of the silhouette off the ground, against z-fighting with 0.20 m paving/runways.
const FAR_SHADOW_LIFT := 0.22
## Thickness the projection keeps per metre of height, so the basis inverts.
const FAR_SHADOW_FLATTEN := 0.002
## Node name of the nose propeller in prop models (tp_plane_03a.glb).
const PROPELLER_NODE := "TP_Plane_03A_Propeller"
## Pattern matching all spin-capable propeller, rotor and turbofan meshes across 03a-07a.
const ROTOR_PATTERN := "^TP_Plane_\\d+A_(?:Propeller|Rotor|Fan)(?:[._][LRM])?$"
## Propeller spin rate per sim tick (20 ticks/s; avoids 3-blade 120 deg aliasing).
const PROPELLER_REV_PER_TICK := 0.27
## Ticks over which rotors/props coast to a stop after entering AT_STAND.
const PROPELLER_COAST_TICKS := 40.0
## Standing phases at the gate where passengers/crew are near and props stay off.
const PROPELLER_STOPPED_PHASES: Array[int] = [
	FlightSim.State.AT_STAND,
	FlightSim.State.DEBOARDING,
	FlightSim.State.BOARDING,
	FlightSim.State.DOORS_CLOSED,
]

@export var clock: SimClock
@export var sim: FlightSim
@export var airside: Airside
## Casts the shadow the far silhouette stands in for; none draws no silhouette.
@export var sun: DirectionalLight3D
@export var gate := FlightSim.DEFAULT_GATE
## Which of the gate's sighted flights this view draws, oldest first.
@export var slot := 0
@export var model_yaw_degrees := 0.0

## The flight drawn on the last update_pose(), or "".
var flight_id := ""
## The PlaneModels name of the model on show.
var model_name := ""
## Its pose_at phase on the last update_pose().
var phase := PHASE_LEAD_IN
## Normalized 0..1 progress within `phase` on the last update_pose().
var _phase_progress := 0.5

## Phase and sky paths read from the airside, kept while its stands stay
## where they were and the gate is the one they were read for (_paths_stand,
## Airside.stand_moves, _paths_gate).
var _paths: Dictionary = {}
var _paths_stand := 0
var _paths_gate := ""
var _pivot: Node3D
## The model on show and its far silhouette, each placed by model_position_at().
var _model: Node3D
var _silhouette: Node3D
var _rotors: Array[Dictionary] = []
var _bogies: Array[Dictionary] = []
var _far_shadow: Node3D
var _far_material: StandardMaterial3D
## The tug and the bridge reports that go with the plane (board 4c08b8e5).
var _props: PlaneProps


func _ready() -> void:
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	_far_material = StandardMaterial3D.new()
	_far_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_far_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_far_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Each pixel is darkened once, where the flattened wing, body and tail overlap.
	_far_material.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	_far_material.stencil_flags = (
		BaseMaterial3D.STENCIL_FLAG_READ | BaseMaterial3D.STENCIL_FLAG_WRITE
	)
	_far_material.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_NOT_EQUAL
	_far_material.stencil_reference = FAR_SHADOW_STENCIL
	_far_material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	_far_shadow = Node3D.new()
	_far_shadow.name = "FarShadow"
	_far_shadow.top_level = true
	add_child(_far_shadow)
	_props = PlaneProps.new()
	_props.name = "Props"
	add_child(_props)
	show_model(starter_model())
	visible = false


func _process(_delta: float) -> void:
	update_pose()


## Places the plane for the sim's tick and the clock's alpha.
func update_pose() -> void:
	var time := maxf(float(sim.tick) - 1.0, 0.0) + clock.alpha
	var shown := sightings(time)
	flight_id = shown[slot]["id"] if slot < shown.size() else ""
	visible = flight_id != ""
	if not visible:
		_follow_props()
		return
	show_model(model_of(flight_id))
	phase = shown[slot]["phase"]
	_phase_progress = float(shown[slot].get("phase_progress", 0.5))
	transform = shown[slot]["transform"]
	_set_model_position(model_position_at(phase, transform, class_of(flight_id)))
	_apply_bogie_tilt(float(shown[slot].get("bogie_tilt", 0.0)))
	_spin_propeller(time)
	_place_far_shadow()
	_follow_props()


## The gate's flights in their sky window at sim time `time` (a tick plus the
## clock's alpha), oldest first: {id, phase, transform} each. A departed
## occurrence stays listed by the sim until it is pruned, which is how its
## climb-out is found after flight_at_gate lets it go.
func sightings(time: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in sim.flight_ids():
		if sim.flight_stand_id(id) != gate:
			continue
		var at := pose_at(
			starts_of(id),
			time,
			has_full_lead_in(id),
			class_of(id),
			sim.taxi_plan(id),
			PlaneClasses.self_taxis(model_of(id)),
			model_of(id)
		)
		if not at.is_empty():
			at["id"] = id
			out.append(at)
	return out


## The flight's eleven start ticks.
func starts_of(id: String) -> Array[int]:
	var starts: Array[int] = []
	for state in FlightSim.STATE_COUNT:
		starts.append(sim.state_start(id, state))
	return starts


## True when the flight was surely listed before its full lead-in starts, so
## the whole lead-in can be drawn. FlightSim keeps no record of when a flight
## was added, so this asks what the timetable guarantees: a contract's later
## days are issued ISSUE_LEAD_TICKS before SCHEDULED. Its first day may be
## accepted as late as its SCHEDULED tick, the starter's included (AirportGate
## searches ahead for a free slot but accepts at the current tick, so a gate
## filled by contracts accepted while closed can push the starter's first day
## to start at the opening). A one-off may be added at any time.
func has_full_lead_in(id: String) -> bool:
	var occurrence := FlightTimetable.parse_occurrence(id)
	if occurrence.is_empty():
		return false
	var first: int = sim.start_days.get(occurrence["contract"], occurrence["day"])
	return occurrence["day"] > first


## Where a flight with `starts` is at sim time `time`: {phase, transform}, or
## {} outside its sky window (before its lead-in, after its climb-out). With
## `full_lead_in` false the arrival is the straight-in, drawn from SCHEDULED.
## `plane_class` picks the class's approach, touchdown and liftoff points.
## `pauses` (FlightSim.State -> MovementPlan pause, FlightSim.taxi_plan()) are
## the taxi pauses, each played inside its phase's budget from `starts`.
func pose_at(
	starts: Array[int],
	time: float,
	full_lead_in := true,
	plane_class := PlaneClasses.MEDIUM,
	pauses := {},
	self_taxi := false,
	model := ""
) -> Dictionary:
	var approach := starts[FlightSim.State.APPROACH]
	var departed := starts[FlightSim.State.DEPARTED]
	if time < approach:
		var track := lead_in_track(plane_class) if full_lead_in else straight_in_track(plane_class)
		var speed := lead_in_speed(starts, plane_class)
		var to_go := speed * (approach - time)
		if not full_lead_in:
			to_go = straight_in_to_go(starts, time, plane_class)
		var distance := FlightPose.path_length(track) - to_go
		if speed <= 0.0 or distance < 0.0 or to_go < 0.0:
			return {}
		return {"phase": PHASE_LEAD_IN, "transform": FlightPose.lead_in_pose(track, distance)}
	if time >= departed:
		var track := climb_out_track()
		var distance := climb_out_speed(starts, plane_class) * (time - departed)
		if distance > FlightPose.path_length(track):
			return {}
		return {"phase": PHASE_CLIMB_OUT, "transform": FlightPose.climb_out_pose(track, distance)}
	var state := FlightSim.State.APPROACH
	while state < FlightSim.State.TAKEOFF and time >= starts[state + 1]:
		state += 1
	var moving: int = REST_AFTER.get(state, state)
	var progress := 1.0
	if not REST_AFTER.has(state) and starts[state + 1] > starts[state]:
		progress = (time - starts[state]) / float(starts[state + 1] - starts[state])
	var pause: Dictionary = pauses.get(moving, {})
	var budget := float(starts[moving + 1] - starts[moving])
	var pose := FlightPose.pose(
		moving,
		progress,
		_path(moving, plane_class),
		_entry_dir(moving, plane_class),
		pause,
		budget,
		self_taxi
	)
	var m_name := model if model != "" else _default_model_for_class(plane_class)
	var grounded := _apply_surface_grounding(pose, moving, progress, m_name, plane_class)
	pose = grounded["transform"]
	var state_progress := 1.0
	if starts[state + 1] > starts[state]:
		state_progress = clampf(
			(time - starts[state]) / float(starts[state + 1] - starts[state]), 0.0, 1.0
		)
	return {
		"phase": state,
		"transform": pose,
		"phase_progress": state_progress,
		"bogie_tilt": grounded["bogie_tilt"],
	}


func _default_model_for_class(plane_class: String) -> String:
	var models: Array = PlaneClasses.CLASSES.get(plane_class, {}).get("models", [])
	return String(models[0]) if not models.is_empty() else starter_model()


func _apply_surface_grounding(
	pose: Transform3D, moving: int, progress: float, model: String, plane_class := ""
) -> Dictionary:
	var row: Dictionary = PlaneModels.PLANES.get(model, PlaneModels.PLANES[starter_model()])
	var wheel_lift := float(row["wheel_y_offset"])
	var z_f := float(row["nose_wheel_z"])
	var z_r := float(row["main_wheel_z"])
	var z_r_rear := float(row.get("main_wheel_rear_z", z_r))
	if ON_GROUND.has(moving):
		var delta_local := _stand_shift_local(pose, model, row, plane_class)
		var z_f_eff := z_f + delta_local.z
		var z_r_eff := z_r + delta_local.z
		var y_f := _wheel_surface_y(pose, delta_local, z_f)
		var y_r := _wheel_surface_y(pose, delta_local, z_r)
		var bogie_tilt := 0.0
		var wb := z_f_eff - z_r_eff
		var slope := 0.0
		if row.has("main_wheel_rear_z"):
			var z_r_front := float(row["main_wheel_front_z"])
			var y_rf := _wheel_surface_y(pose, delta_local, z_r_front)
			var y_rr := _wheel_surface_y(pose, delta_local, z_r_rear)
			var trunnion_t := (z_r - z_r_rear) / (z_r_front - z_r_rear)
			y_r = lerpf(y_rr, y_rf, trunnion_t)
			slope = atan2(y_f - y_r, wb) if wb > 0.01 else 0.0
			bogie_tilt = atan2(y_rf - y_rr, z_r_front - z_r_rear) - slope
		else:
			slope = atan2(y_f - y_r, wb) if wb > 0.01 else 0.0
		var ground_y := y_r + (y_f - y_r) * (-z_r_eff) / wb if wb > 0.01 else y_r
		pose.origin.y += ground_y + wheel_lift
		if absf(slope) > 1e-5:
			pose.basis = pose.basis * Basis(Vector3.RIGHT, -slope)
		return {"transform": pose, "bogie_tilt": bogie_tilt}
	var pitch := asin(clampf(pose.basis.z.y, -1.0, 1.0))
	var lift := Runway.TOP_Y + wheel_lift + _pitch_gear_lift(pitch, z_f, z_r_rear)
	if moving == FlightSim.State.APPROACH:
		pose.origin.y += lift * smoothstep(0.5, 1.0, clampf(progress, 0.0, 1.0))
	elif moving == FlightSim.State.LANDING:
		pose.origin.y += lift
	elif moving == FlightSim.State.TAKEOFF:
		pose.origin.y += lift * clampf(1.0 - pose.origin.y / 5.0, 0.0, 1.0)
	return {"transform": pose, "bogie_tilt": 0.0}


func _stand_shift_local(
	pose: Transform3D, model: String, row: Dictionary, plane_class: String
) -> Vector3:
	if airside == null or plane_class == "":
		return Vector3.ZERO
	var push_path := _path(FlightSim.State.PUSHBACK, plane_class)
	if push_path.is_empty():
		return Vector3.ZERO
	var stand := push_path[0]
	var facing := _entry_dir(FlightSim.State.PUSHBACK, plane_class)
	return FlightPose.model_position(model, pose, stand, facing) - Vector3(row["model_offset"])


func _wheel_surface_y(pose: Transform3D, delta_local: Vector3, z_local: float) -> float:
	var at := pose.origin + pose.basis * Vector3(delta_local.x, 0.0, z_local + delta_local.z)
	return _surface_height_at(at)


static func _pitch_gear_lift(pitch: float, z_f: float, z_r: float) -> float:
	if pitch >= 0.0:
		return -z_r * sin(pitch)
	return -z_f * sin(pitch)


func _surface_height_at(point: Vector3) -> float:
	return maxf(ground_height_at(point), _runway_height_at(point))


func _runway_height_at(point: Vector3) -> float:
	var r_size := sim.runway.size if sim != null else Runway.LARGE
	var half_x := Runway.length_m(r_size) * 0.5
	var south := Airside.runway_south()
	var north := south - Runway.WIDTH_M
	var flat := Vector2(point.x, point.z)
	var outside := flat.distance_to(flat.clamp(Vector2(-half_x, north), Vector2(half_x, south)))
	return Runway.TOP_Y * clampf(1.0 - outside / PAVING_RAMP_M, 0.0, 1.0)


## The ground's height under `point`: the site's paving height on the whole
## site grid (SiteDefinition.grid_rect(), side land included, since side land
## is bought and built on), 0 from PAVING_RAMP_M outside its edge, and a
## straight ramp between.
static func ground_height_at(point: Vector3) -> float:
	var site: Rect2 = SITE.grid_rect()
	var low := site.position
	var high := site.end
	var at := Vector2(point.x, point.z)
	var outside := at.distance_to(at.clamp(low, high))
	return SITE.ground_height * clampf(1.0 - outside / PAVING_RAMP_M, 0.0, 1.0)


## PAVING_RAMP_M, for a script that cannot read PlaneView's constants while
## PlaneView is still loading the scripts it depends on (TaxiPavingSite.on_site()).
static func paving_ramp_m() -> float:
	return PAVING_RAMP_M


## Flat metres per tick of the lead-in: the approach's own flat speed, so the
## plane does not speed up or slow down where the two meet.
func lead_in_speed(starts: Array[int], plane_class := PlaneClasses.MEDIUM) -> float:
	var ticks := starts[FlightSim.State.LANDING] - starts[FlightSim.State.APPROACH]
	var path := _path(FlightSim.State.APPROACH, plane_class)
	return FlightPose.flat_speed(FlightSim.State.APPROACH, 0.0, path, ticks)


## Metres the straight-in still has to fly at `time`, or -1 before SCHEDULED.
## It covers its whole track between SCHEDULED and APPROACH, slowing evenly so
## it meets the approach at the approach's own speed.
func straight_in_to_go(
	starts: Array[int], time: float, plane_class := PlaneClasses.MEDIUM
) -> float:
	var span := float(starts[FlightSim.State.APPROACH] - starts[FlightSim.State.SCHEDULED])
	var left := float(starts[FlightSim.State.APPROACH]) - time
	if span <= 0.0 or left > span:
		return -1.0
	var speed := lead_in_speed(starts, plane_class)
	var length := FlightPose.path_length(straight_in_track(plane_class))
	var slowing := (length - speed * span) / (span * span)
	return speed * left + slowing * left * left


## Flat metres per tick of the climb-out: the flat speed the takeoff ends at.
func climb_out_speed(starts: Array[int], plane_class := PlaneClasses.MEDIUM) -> float:
	var ticks := starts[FlightSim.State.DEPARTED] - starts[FlightSim.State.TAKEOFF]
	var path := _path(FlightSim.State.TAKEOFF, plane_class)
	return FlightPose.flat_speed(FlightSim.State.TAKEOFF, 1.0, path, ticks)


func lead_in_track(plane_class := PlaneClasses.MEDIUM) -> PackedVector3Array:
	var key := _key(PHASE_LEAD_IN, plane_class)
	if not _paths.has(key):
		_paths[key] = airside.lead_in_track(plane_class)
	return _paths[key]


func straight_in_track(plane_class := PlaneClasses.MEDIUM) -> PackedVector3Array:
	var key := _key(PHASE_STRAIGHT_IN, plane_class)
	if not _paths.has(key):
		_paths[key] = airside.straight_in_track(plane_class)
	return _paths[key]


func climb_out_track() -> PackedVector3Array:
	if not _paths.has(PHASE_CLIMB_OUT):
		_paths[PHASE_CLIMB_OUT] = airside.climb_out_track()
	return _paths[PHASE_CLIMB_OUT]


## The _paths key of a phase or sky track that depends on the plane class.
static func _key(phase_or_track: int, plane_class: String) -> String:
	return "%d:%s" % [phase_or_track, plane_class]


## Where the sun drops the plane's origin onto the ground (y 0), or the point
## below it when there is no sun to cast it.
func shadow_ground_point() -> Vector3:
	return ground_point_of(global_position)


## Where the sun drops `point` onto the ground (y 0).
func ground_point_of(point: Vector3) -> Vector3:
	if sun == null:
		return Vector3(point.x, 0.0, point.z)
	var on_ground := _ground_projection() * point
	return Vector3(on_ground.x, 0.0, on_ground.z)


## The far silhouette's darkness on the last update_pose(): 0 while the real
## shadow is drawn, rising to FAR_SHADOW_ALPHA past the sun's shadow distance.
func far_shadow_alpha() -> float:
	return _far_material.albedo_color.a if _far_material != null else 0.0


func tug_visible() -> bool:
	return _props != null and _props.tug != null and _props.tug.visible


func tug_global_transform() -> Transform3D:
	if _props != null and _props.tug != null:
		return _props.tug.global_transform
	return Transform3D.IDENTITY


## The model a flight is drawn with: its contract's airline and plane class, or
## the starter's for a one-off flight.
func model_of(id: String) -> String:
	return PlaneClasses.flight_model(sim, id)


## The plane class a flight flies: its contract's, or the starter's for a
## one-off flight, the class model_of() draws it with.
func class_of(id: String) -> String:
	var contract := sim.contract_of(sim.flight_contract_id(id))
	if contract.is_empty():
		return FlightSim.STARTER_TERMS["plane_size"]
	return contract["plane_size"]


## The model of the starter contract, which a one-off flight is drawn with.
static func starter_model() -> String:
	var terms := FlightSim.STARTER_TERMS
	return PlaneClasses.model_for(terms["airline"], terms["plane_size"])


## Puts `model` on show, with its silhouette; nothing changes if it already is.
func show_model(model: String) -> void:
	if model == model_name or not PLANE_SCENES.has(model):
		return
	model_name = model
	for child in _pivot.get_children():
		_pivot.remove_child(child)
		child.queue_free()
	for child in _far_shadow.get_children():
		_far_shadow.remove_child(child)
		child.queue_free()
	_model = _new_model()
	_pivot.add_child(_model)
	_silhouette = _new_model()
	_far_shadow.add_child(_silhouette)
	_rotors = _collect_rotors(_model, _silhouette)
	_bogies = _collect_bogies(_model, _silhouette, model)
	for mesh in _silhouette.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _far_material
		mesh.material_overlay = null
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _collect_rotors(model_node: Node3D, silhouette_node: Node3D) -> Array[Dictionary]:
	var pattern := RegEx.create_from_string(ROTOR_PATTERN)
	var out: Array[Dictionary] = []
	for child in model_node.find_children("*", "Node3D", true, false):
		if pattern.search(String(child.name)) == null:
			continue
		var rotor := child as Node3D
		var sil := silhouette_node.find_child(String(rotor.name), true, false) as Node3D
		var axis := Vector3.BACK if String(rotor.name).contains("_Rotor") else Vector3.UP
		out.append({"node": rotor, "rest": rotor.basis, "silhouette": sil, "axis": axis})
	return out


static func _collect_bogies(
	model_node: Node3D, silhouette_node: Node3D, model: String
) -> Array[Dictionary]:
	if not PlaneModels.PLANES.get(model, {}).has("main_wheel_rear_z"):
		return []
	var pattern := RegEx.create_from_string("^TP_Plane_\\d+A_Wheels_R([._][LR])?$")
	var out: Array[Dictionary] = []
	for child in model_node.find_children("*", "MeshInstance3D", true, false):
		if pattern.search(String(child.name)) == null:
			continue
		var bogie := child as Node3D
		var sil := silhouette_node.find_child(String(bogie.name), true, false) as Node3D
		out.append({"node": bogie, "rest": bogie.basis, "silhouette": sil})
	return out


func _apply_bogie_tilt(tilt: float) -> void:
	if _bogies.is_empty():
		return
	var tilt_basis := Basis(Vector3.RIGHT, -tilt)
	for bogie in _bogies:
		var tilted: Basis = (bogie["rest"] as Basis) * tilt_basis
		(bogie["node"] as Node3D).basis = tilted
		var sil: Node3D = bogie["silhouette"]
		if sil != null:
			sil.basis = tilted


## Where the model on show sits under a pose of `at_phase` (a pose_at phase)
## for a `plane_class` flight: FlightPose.model_position() on the ground and at
## the stand, so a parked plane has its door at the stand's door; its box
## centred on the pose point (PlaneModels "model_offset") in the sky and on the
## runway.
func model_position_at(at_phase: int, pose: Transform3D, plane_class: String) -> Vector3:
	var centred: Vector3 = PlaneModels.PLANES[model_name]["model_offset"]
	if not ON_GROUND.has(REST_AFTER.get(at_phase, at_phase)):
		return centred
	var stand := _path(FlightSim.State.PUSHBACK, plane_class)[0]
	var facing := _entry_dir(FlightSim.State.PUSHBACK, plane_class)
	return FlightPose.model_position(model_name, pose, stand, facing)


func _follow_props() -> void:
	_props.follow(
		visible,
		_model,
		model_name,
		phase,
		gate,
		airside,
		get_instance_id(),
		_phase_progress,
		_uncouple_model_xform()
	)


func _uncouple_model_xform() -> Transform3D:
	if phase != FlightSim.State.TAXI_OUT or flight_id == "" or _model == null:
		return Transform3D.IDENTITY
	if PlaneClasses.self_taxis(model_name):
		return Transform3D.IDENTITY
	var p_class := class_of(flight_id)
	var pose := FlightPose.pose(
		FlightSim.State.PUSHBACK,
		1.0,
		_path(FlightSim.State.PUSHBACK, p_class),
		_entry_dir(FlightSim.State.PUSHBACK, p_class),
		{},
		0.0,
		false
	)
	var grounded := _apply_surface_grounding(
		pose, FlightSim.State.PUSHBACK, 1.0, model_name, p_class
	)
	pose = grounded["transform"]
	var model_pos := model_position_at(FlightSim.State.PUSHBACK, pose, p_class)
	var local_model := Transform3D(Basis(Vector3.UP, deg_to_rad(model_yaw_degrees)), model_pos)
	var parent_xform := (
		(get_parent() as Node3D).global_transform
		if get_parent() is Node3D
		else Transform3D.IDENTITY
	)
	return parent_xform * pose * local_model


func _set_model_position(at: Vector3) -> void:
	_model.position = at
	_silhouette.position = at


## Spins every propeller, rotor or turbofan around its local hub axis (Vector3.BACK
## for tp_plane_04a _Rotor nodes under +90 deg X Engine parents, Vector3.UP for
## 03a/05a-07a _Propeller/_Fan nodes), and coasts down smoothly when entering stand.
func _spin_propeller(time: float) -> void:
	if _rotors.is_empty():
		return
	var angle := _propeller_angle(time)
	for rotor in _rotors:
		var spin := Basis(rotor["axis"] as Vector3, angle)
		var spun: Basis = (rotor["rest"] as Basis) * spin
		(rotor["node"] as Node3D).basis = spun
		var sil: Node3D = rotor["silhouette"]
		if sil != null:
			sil.basis = spun


func _propeller_angle(time: float) -> float:
	if not is_finite(time):
		return 0.0
	if _propeller_spinning(phase, model_name):
		return TAU * PROPELLER_REV_PER_TICK * time
	var stop_tick := (
		sim.state_start(flight_id, FlightSim.State.AT_STAND)
		if sim != null and flight_id != ""
		else -1
	)
	if stop_tick < 0:
		return 0.0
	var dt := clampf(time - float(stop_tick), 0.0, PROPELLER_COAST_TICKS)
	var u := dt / PROPELLER_COAST_TICKS
	var coast_revs := (
		PROPELLER_REV_PER_TICK * (PROPELLER_COAST_TICKS / 3.0) * (1.0 - pow(1.0 - u, 3.0))
	)
	return TAU * (PROPELLER_REV_PER_TICK * float(stop_tick) + coast_revs)


static func _propeller_spinning(at_phase: int, model: String) -> bool:
	if PROPELLER_STOPPED_PHASES.has(at_phase):
		return false
	if at_phase == FlightSim.State.PUSHBACK:
		return PlaneClasses.self_taxis(model)
	return true


## One instance of the model on show, parked: its passenger door where the
## stand's is (PlaneClasses.stand_offset). update_pose() moves it from there.
## Overrides TP_Glass_1A_D surfaces on the plane instance only so empty cockpits
## and cabins stay hidden without touching shared tp_glass.tres (decision c46a5df8).
func _new_model() -> Node3D:
	var packed: PackedScene = PLANE_SCENES[model_name]
	var model: Node3D = packed.instantiate()
	model.position = PlaneClasses.stand_offset(model_name)
	model.rotation_degrees.y = model_yaw_degrees
	_apply_tinted_glass(model)
	return model


static func _apply_tinted_glass(model: Node3D) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(surface)
			if mat == null:
				continue
			if mat.resource_name == GLASS_MATERIAL_NAME or mat.resource_path == GLASS_MATERIAL_PATH:
				mi.set_surface_override_material(surface, TINTED_GLASS_MATERIAL)


## Projects along the sun's light onto the ground, keeping a sliver of height.
func _ground_projection() -> Transform3D:
	var light := -sun.global_basis.z
	var height_axis := Vector3(-light.x / light.y, FAR_SHADOW_FLATTEN, -light.z / light.y)
	return Transform3D(
		Basis(Vector3.RIGHT, height_axis, Vector3.BACK), Vector3.UP * FAR_SHADOW_LIFT
	)


func _place_far_shadow() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if sun == null or camera == null or -sun.global_basis.z.y > -0.05:
		_far_shadow.visible = false
		return
	_far_shadow.global_transform = _ground_projection() * global_transform
	var ground := shadow_ground_point()
	var depth := -(camera.global_transform.affine_inverse() * ground).z
	var far := sun.directional_shadow_max_distance
	var fade := smoothstep(far * sun.directional_shadow_fade_start, far, depth)
	_far_material.albedo_color.a = FAR_SHADOW_ALPHA * fade
	_far_shadow.visible = fade > 0.001


func _path(state: int, plane_class := PlaneClasses.MEDIUM) -> PackedVector3Array:
	if _paths_stand != airside.stand_moves or _paths_gate != gate:
		_paths.clear()
		_paths_stand = airside.stand_moves
		_paths_gate = gate
	var key := _key(state, plane_class)
	if not _paths.has(key):
		_paths[key] = airside.phase_path(state, gate, plane_class)
	return _paths[key]


func _entry_dir(state: int, plane_class := PlaneClasses.MEDIUM) -> Vector3:
	if PREVIOUS_MOVE.has(state):
		return FlightPose.exit_dir(_path(PREVIOUS_MOVE[state], plane_class))
	var path := _path(state, plane_class)
	return (path[1] - path[0]).slide(Vector3.UP).normalized()
