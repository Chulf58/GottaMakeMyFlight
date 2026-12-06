class_name UmbrellaProps
extends RefCounted
## Pooled open Toon umbrellas (tcp_umbrella_open_01a-c) attached to free hands
## of passengers outdoors in rain while WeatherCycle visuals are enabled.

const UMBRELLA_PATHS: Array[String] = [
	"res://assets/people/tcp_umbrella_open_01a.glb",
	"res://assets/people/tcp_umbrella_open_01b.glb",
	"res://assets/people/tcp_umbrella_open_01c.glb",
]
const RAIN_THRESHOLD := 0.15
const LIFT_MIN_M := 0.015
const LIFT_SPAN_M := 0.035
const META_UMBRELLA_ARM := &"umbrella_arm"
const META_UMBRELLA_LIFT := &"umbrella_lift"
const META_PAX_ID := &"umbrella_pax_id"
const META_HOOKED := &"umbrella_pose_hooked"

var _root: Node3D
var _scenes: Array[PackedScene] = []
var _pools: Array[Array] = [[], [], []]
var _active := {}
var _views: PassengerViews
var _props: CarryOnProps
var _pre_draw_bound := false
var _last_sync_frame := -1


## Creates the umbrella container under `views` and connects pre-draw fallback.
func setup(views: PassengerViews) -> void:
	_views = views
	if _root == null and views != null:
		_root = Node3D.new()
		_root.name = "UmbrellaProps"
		views.add_child(_root)
	if not _pre_draw_bound:
		RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
		_pre_draw_bound = true


## Disconnects frame hooks and clears tracked active/pooled umbrellas on exit.
func teardown() -> void:
	if _pre_draw_bound and RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)
	_pre_draw_bound = false
	_active.clear()
	_pools = [[], [], []]
	_root = null
	_views = null
	_props = null


## Deterministic per-passenger vertical lift jitter within [-0.05, +0.05] m
## with alternating sign by parity so nearby queue neighbors avoid z-fighting.
static func lift_jitter_m(id: int) -> float:
	var frac := float(WishTable._mix(id ^ 0x554D4252) % 101) / 100.0
	var sign := -1.0 if posmod(id, 2) == 0 else 1.0
	return sign * (LIFT_MIN_M + LIFT_SPAN_M * frac)


## Clears all active umbrellas immediately (called on save/load snap).
func snap(props: CarryOnProps = null) -> void:
	for id: int in _active.keys():
		var rec: Dictionary = _active[id]
		release(id, rec.get("body") as Node3D, props)
	_active.clear()


## Synchronizes active umbrellas from sim, views, carry-on props, and weather.
func sync(
	sim: PassengerSim, views: PassengerViews, props: CarryOnProps, weather: WeatherCycle
) -> void:
	_views = views
	_props = props
	if sim == null or views == null or props == null:
		snap(props)
		return
	var raining := weather != null and weather.rain_strength() > RAIN_THRESHOLD
	var frame := Engine.get_process_frames()
	_last_sync_frame = frame
	var keep := {}
	if raining:
		for id in sim.passenger_ids():
			var p := sim.get_passenger(id)
			var body := views.node_for(id)
			if p == null or body == null or not sim.is_exposed_outdoors(p):
				continue
			var arm := props.free_arm_for_umbrella(id, p, views)
			if arm < 0:
				continue
			keep[id] = true
			_ensure_active(id, body, arm, props, frame)
	for id: int in _active.keys():
		if not keep.has(id):
			var rec: Dictionary = _active[id]
			release(id, rec.get("body") as Node3D, props)


## Refreshes umbrella eligibility, CarryArm poses, and initial transforms each draw.
func draw(
	sim: PassengerSim, views: PassengerViews, props: CarryOnProps, weather: WeatherCycle
) -> void:
	sync(sim, views, props, weather)
	var frame := Engine.get_process_frames()
	for id: int in _active:
		var rec: Dictionary = _active[id]
		var body: Node3D = rec["body"]
		if not is_instance_valid(body):
			continue
		rec["left_to_pose"] = frame
		if props != null and not props._held.has(id):
			_pose_bare_body_arms(body, int(rec["arm"]), float(rec["lift"]), props)
		_place_entry(rec, props)


## Detaches any active umbrella for `id` and returns it to its colorway pool.
func release(id: int, body: Node3D = null, props: CarryOnProps = null) -> void:
	var rec: Dictionary = _active.get(id, {})
	var target_body := body if is_instance_valid(body) else rec.get("body") as Node3D
	if is_instance_valid(target_body):
		target_body.remove_meta(META_UMBRELLA_ARM)
		target_body.remove_meta(META_UMBRELLA_LIFT)
		target_body.remove_meta(META_PAX_ID)
		var p_ref := props if props != null else _props
		if p_ref != null and not p_ref._held.has(id) and target_body.has_meta(&"carry_rig"):
			_clear_bare_body_arms(target_body, p_ref)
	if not rec.is_empty():
		var node: Node3D = rec.get("node") as Node3D
		var variant := int(rec.get("variant", 0))
		if is_instance_valid(node):
			node.visible = false
			_pools[variant].append(node)
		_active.erase(id)


func active_count() -> int:
	return _active.size()


func node_for(id: int) -> Node3D:
	var rec: Dictionary = _active.get(id, {})
	return rec.get("node") as Node3D


func arm_for(id: int) -> int:
	var rec: Dictionary = _active.get(id, {})
	return int(rec.get("arm", -1))


func free_pool_count() -> int:
	var total := 0
	for pool: Array in _pools:
		total += pool.size()
	return total


func _ensure_active(id: int, body: Node3D, arm: int, props: CarryOnProps, frame: int) -> void:
	var lift := lift_jitter_m(id)
	var variant := posmod(id, UMBRELLA_PATHS.size())
	var rec: Dictionary = _active.get(id, {})
	if not rec.is_empty():
		var old_body := rec.get("body") as Node3D
		if old_body != body or int(rec.get("variant", -1)) != variant:
			release(id, old_body, props)
			rec = {}
	if rec.is_empty():
		var node := _take_node(variant)
		rec = {
			"node": node,
			"variant": variant,
			"arm": arm,
			"lift": lift,
			"body": body,
			"left_to_pose": frame,
			"posed_frame": -1,
		}
		_active[id] = rec
	else:
		rec["arm"] = arm
		rec["lift"] = lift
		rec["body"] = body
	body.set_meta(META_UMBRELLA_ARM, arm)
	body.set_meta(META_UMBRELLA_LIFT, lift)
	body.set_meta(META_PAX_ID, id)
	_ensure_skeleton_hook(body, props)


func _ensure_skeleton_hook(body: Node3D, props: CarryOnProps) -> void:
	if props == null or body.has_meta(META_HOOKED):
		return
	props._rig(body)
	var skels := body.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skeleton := skels[0] as Skeleton3D
	if skeleton != null:
		skeleton.skeleton_updated.connect(_on_skeleton_pose.bind(body))
		body.set_meta(META_HOOKED, true)


func _on_skeleton_pose(body: Node3D) -> void:
	if not is_instance_valid(body):
		return
	var id := int(body.get_meta(META_PAX_ID, 0))
	if id <= 0 or not _active.has(id):
		return
	var rec: Dictionary = _active[id]
	if rec.get("body") != body:
		return
	var frame := Engine.get_process_frames()
	if int(rec.get("left_to_pose", -1)) != frame:
		return
	rec["posed_frame"] = frame
	_place_entry(rec, _props)


func _on_frame_pre_draw() -> void:
	if _props == null:
		return
	var frame := Engine.get_process_frames()
	for id: int in _active:
		var rec: Dictionary = _active[id]
		if int(rec.get("left_to_pose", -1)) != frame:
			continue
		if int(rec.get("posed_frame", -1)) == frame:
			continue
		rec["posed_frame"] = frame
		_place_entry(rec, _props)


func _place_entry(rec: Dictionary, props: CarryOnProps) -> void:
	var node: Node3D = rec.get("node") as Node3D
	var body: Node3D = rec.get("body") as Node3D
	if not is_instance_valid(node) or not is_instance_valid(body) or props == null:
		return
	var grip_pos := props.grip_of(body, int(rec["arm"]))
	var yaw := body.global_rotation.y
	node.global_transform = Transform3D(Basis(Vector3.UP, yaw), grip_pos)
	node.visible = true


func _pose_bare_body_arms(body: Node3D, arm_idx: int, lift: float, props: CarryOnProps) -> void:
	var rig := props._rig(body)
	var arms: Array = rig.get("arms", [])
	for s in arms.size():
		var arm := arms[s] as CarryArm
		if arm == null:
			continue
		if s == arm_idx:
			arm.umbrella = true
			arm.umbrella_lift_m = lift
			arm.holds = true
			arm.grip_curl = 1.0
			arm.front_weight = 0.0
			arm.reach_weight = 0.0
			arm.rest_twist_weight = 0.0
			arm.active = true
		else:
			arm.umbrella = false
			arm.umbrella_lift_m = 0.0
			if not (arm.holds or arm.front_weight > 0.01 or arm.reach_weight > 0.01):
				arm.active = false
				arm.grip_curl = 0.0


func _clear_bare_body_arms(body: Node3D, props: CarryOnProps) -> void:
	var rig := props._rig(body)
	var arms: Array = rig.get("arms", [])
	for arm: CarryArm in arms:
		if arm == null:
			continue
		arm.umbrella = false
		arm.umbrella_lift_m = 0.0
		if arm.front_weight <= 0.01 and arm.reach_weight <= 0.01:
			arm.holds = false
			arm.grip_curl = 0.0
			arm.active = false


func _take_node(variant: int) -> Node3D:
	if not _pools[variant].is_empty():
		var reused: Node3D = _pools[variant].pop_back()
		reused.visible = true
		return reused
	if _scenes.is_empty():
		for path: String in UMBRELLA_PATHS:
			_scenes.append(load(path) as PackedScene)
	var node := _scenes[variant].instantiate() as Node3D
	node.visible = true
	if _root != null:
		_root.add_child(node)
	elif _views != null:
		_views.add_child(node)
	return node
