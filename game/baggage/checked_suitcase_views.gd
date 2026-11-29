class_name CheckedSuitcaseViews
extends Node3D
## Renders each pre-checkin passenger's color-matched checked suitcase beside
## them until check-in handoff (or missed-passenger retirement). Reads the sim
## and grid only; pooled independently from character skeletons.

const SCENE := preload("res://assets/interior/baggage_bag.glb")
const ROLLER_SCENE := preload("res://assets/interior/carry_roller.glb")
const OFFSET := Vector3(-0.34, 0.275, -0.35)
const SCALE := 0.85
const ROLLER_SCALE := 1.0
const BAG_GRIP_LOCAL := Vector3(0.0, 0.215, 0.240)
const BAG_SIZE := Vector3(0.392, 0.256, 0.550)
const HANDOFF_DELAY_TICKS := 6.0
const HANDOFF_TICKS := 16.0
const RETRACT_T := 0.38
const HOLD_END_U := 0.60
const PLACE_END_U := 0.65

var _nodes := {}
var _pool: Array[Node3D] = []
var _roller_pool: Array[Node3D] = []
var _prev := {}
var _cur := {}


func node_for(id: int) -> Node3D:
	return _nodes.get(id)


func active_count() -> int:
	return _nodes.size()


func sync(sim: PassengerSim, bodies: Dictionary, positions: Dictionary) -> void:
	for id: int in bodies:
		var p := sim.get_passenger(id)
		if not wants_suitcase(sim, p):
			release(id)
			continue
		var want_roller := not p.is_arriving()
		var bag_node: Node3D = _nodes.get(id)
		if bag_node != null and bool(bag_node.get_meta(&"is_roller", false)) != want_roller:
			release(id)
			bag_node = null
		if bag_node == null:
			bag_node = _take(p.checked_bag_color, want_roller)
			_nodes[id] = bag_node
			_prev[id] = positions[id]
		else:
			_prev[id] = _cur.get(id, positions[id])
			if (
				not bag_node.has_meta(&"bag_color")
				or int(bag_node.get_meta(&"bag_color")) != p.checked_bag_color
			):
				_paint_node(bag_node, p.checked_bag_color, want_roller)
				bag_node.set_meta(&"bag_color", p.checked_bag_color)
		_cur[id] = positions[id]
	for id: int in _nodes.keys():
		if not bodies.has(id):
			release(id)


func snap() -> void:
	for id in _cur:
		_prev[id] = _cur[id]


func draw(
	bodies: Dictionary,
	turns: PassengerTurns,
	alpha: float,
	sim: PassengerSim = null,
	props: CarryOnProps = null,
	now := 0.0
) -> void:
	var upright := Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP).scaled(Vector3.ONE * SCALE)
	for id: int in _nodes:
		var bag_node: Node3D = _nodes[id]
		var body: Node3D = bodies.get(id)
		if sim != null and props != null and body != null:
			var held: Dictionary = props._held.get(id, {})
			if int(held.get("checked_hand", -1)) >= 0:
				place_for_passenger(sim, id, body, props, held, now)
				continue
		var yaw: float = body.rotation.y if body != null else turns.drawn(id, alpha)
		var before: Vector3 = _prev.get(id, _cur[id])
		var after: Vector3 = _cur[id]
		var rot := Basis(Vector3.UP, yaw)
		bag_node.transform = Transform3D(rot * upright, before.lerp(after, alpha) + rot * OFFSET)


func place_for_passenger(
	sim: PassengerSim, id: int, body: Node3D, props: CarryOnProps, held: Dictionary, now: float
) -> void:
	var bag_node: Node3D = _nodes.get(id)
	if bag_node == null or body == null or sim == null:
		return
	var p := sim.get_passenger(id)
	var hand := int(held.get("checked_hand", -1))
	if p == null or hand < 0:
		return
	if not p.is_arriving():
		_place_roller(sim, p, bag_node, body, props, held, hand, now)
		return
	var pose := handoff_pose(sim, p, now)
	var u: float = pose["u"]
	if u >= PLACE_END_U and pose.has("desk_xf"):
		bag_node.global_transform = pose["desk_xf"]
		return
	var grip := props.grip_of(body, hand)
	var carry_xf := held_transform(
		grip, body.global_position, body.rotation.y, SCALE, float(held.get("bag_weight", 0.0))
	)
	if u <= 0.0 or not pose.has("desk_xf"):
		bag_node.global_transform = carry_xf
		return
	var t := u / PLACE_END_U
	var s := t * t * (3.0 - 2.0 * t)
	var desk_xf: Transform3D = pose["desk_xf"]
	var rot := carry_xf.basis.orthonormalized().slerp(desk_xf.basis.orthonormalized(), s).scaled(
		Vector3.ONE * lerpf(SCALE, 1.0, s)
	)
	var at := carry_xf.origin.lerp(desk_xf.origin, s) + Vector3.UP * (0.10 * sin(PI * t))
	bag_node.global_transform = Transform3D(rot, at)


func _place_roller(
	sim: PassengerSim,
	p: Passenger,
	bag_node: Node3D,
	body: Node3D,
	props: CarryOnProps,
	held: Dictionary,
	hand: int,
	now: float
) -> void:
	var pose := handoff_pose(sim, p, now)
	var u: float = pose["u"]
	var desk_roller_xf: Transform3D = pose.get("desk_roller_xf", Transform3D.IDENTITY)
	if u >= PLACE_END_U and pose.has("desk_roller_xf"):
		props._set_reach(bag_node, SecurityLooks.Kind.ROLLER, CarryOnProps.REACH_BUILT_M)
		bag_node.global_transform = desk_roller_xf
		return
	var grip := props.grip_of(body, hand)
	var rec: Dictionary = held.get("checked_bag", {})
	var body_frame := Transform3D(Basis(Vector3.UP, body.rotation.y), body.global_position)
	var out := -1.0 if hand == 0 else 1.0
	var fallback_axle := (
		body_frame
		* Vector3(out * RollerPull.TRAIL_SIDE_M, CarryOnProps.ROLLER_AXLE.y, -RollerPull.TRAIL_M)
	)
	var rods_base := props._reach_base(props._part(bag_node, "Pull_Reach"))
	if u <= 0.0 or not pose.has("desk_roller_xf"):
		var axle: Vector3 = rec.get("axle_now", fallback_axle)
		if not axle.is_finite():
			axle = fallback_axle
		var length := RollerPull.pull_length(grip, axle, ROLLER_SCALE, rods_base.z)
		props._set_reach(bag_node, SecurityLooks.Kind.ROLLER, length)
		bag_node.global_transform = RollerPull.pulled(grip, axle, ROLLER_SCALE)
		return
	var axle_start: Vector3 = rec.get("handoff_axle", fallback_axle)
	var axle_stand := body_frame * Vector3(out * 0.34, 0.32, 0.24)
	var grip_stand := body_frame * Vector3(out * 0.32, 0.77, 0.26)
	var outward := body_frame.basis * Vector3(out, 0.0, 0.0)
	var stand_basis := RollerPull.pulled(grip_stand, axle_stand, ROLLER_SCALE, outward).basis
	var t := clampf(u / PLACE_END_U, 0.0, 1.0)
	if t <= RETRACT_T:
		var r := smoothstep(0.0, RETRACT_T, t)
		var axle_t := CarryLead.swap_axle(
			body_frame, axle_stand, axle_start, 1.0 - r, hand, RollerPull.SWING_RADIUS_M
		)
		var ref_t := Vector3.UP.lerp(outward, r).normalized()
		var length := RollerPull.pull_length(grip, axle_t, ROLLER_SCALE, rods_base.z)
		props._set_reach(bag_node, SecurityLooks.Kind.ROLLER, length)
		var xf := RollerPull.pulled(grip, axle_t, ROLLER_SCALE, ref_t)
		var basis := (
			xf
			. basis
			. orthonormalized()
			. slerp(stand_basis.orthonormalized(), pow(r, 3.0))
			. scaled(Vector3.ONE * ROLLER_SCALE)
		)
		var bar_local := Vector3(
			0.0, CarryOnProps.ROLLER_AXLE.y, CarryHand.bar_z(props, bag_node, length)
		)
		bag_node.global_transform = Transform3D(basis, grip - basis * bar_local)
		return
	var b := smoothstep(RETRACT_T, 1.0, t)
	props._set_reach(bag_node, SecurityLooks.Kind.ROLLER, CarryOnProps.REACH_BUILT_M)
	var bar_local := Vector3(
		0.0,
		CarryOnProps.ROLLER_AXLE.y,
		CarryHand.bar_z(props, bag_node, CarryOnProps.REACH_BUILT_M),
	)
	var basis_b := (
		stand_basis
		. orthonormalized()
		. slerp(desk_roller_xf.basis.orthonormalized(), b)
		. scaled(Vector3.ONE * ROLLER_SCALE)
	)
	var at_grip := grip - basis_b * bar_local
	if u < HOLD_END_U:
		bag_node.global_transform = Transform3D(basis_b, at_grip)
		return
	var settle := smoothstep(HOLD_END_U, PLACE_END_U, u)
	var final_basis := (
		basis_b
		. orthonormalized()
		. slerp(desk_roller_xf.basis.orthonormalized(), settle)
		. scaled(Vector3.ONE * ROLLER_SCALE)
	)
	bag_node.global_transform = Transform3D(
		final_basis, at_grip.lerp(desk_roller_xf.origin, settle)
	)


static func held_transform(
	grip: Vector3, centre: Vector3, yaw: float, scale_by: float, bag_weight := 0.0
) -> Transform3D:
	var turn := Basis(Vector3.UP, yaw)
	var lateral := turn * Vector3.RIGHT
	var out := lateral if (grip - centre).dot(lateral) >= 0.0 else -lateral
	var inward := -out
	var hang := Basis(inward.cross(Vector3.UP), inward, Vector3.UP).scaled(Vector3.ONE * scale_by)
	var side_xf := Transform3D(hang, grip - hang * BAG_GRIP_LOCAL)
	if bag_weight <= 0.0:
		return side_xf
	var forward := turn * Vector3.BACK
	var flat := Basis(forward, Vector3.UP, forward.cross(Vector3.UP)).scaled(Vector3.ONE * scale_by)
	var front_xf := Transform3D(
		flat, grip - Vector3.UP * (BAG_SIZE.y * scale_by + CarryOnProps.FRONT_PALM_M)
	)
	var basis := (
		side_xf
		. basis
		. orthonormalized()
		. slerp(front_xf.basis.orthonormalized(), bag_weight)
		. scaled(Vector3.ONE * scale_by)
	)
	return Transform3D(basis, side_xf.origin.lerp(front_xf.origin, bag_weight))


static func handoff_progress(sim: PassengerSim, p: Passenger, now: float) -> float:
	if sim == null or p == null or p.is_arriving() or p.stage != Passenger.Stage.CHECKIN:
		return 0.0
	if p.is_moving() or p.station <= 0:
		return 0.0
	if BaggageViews.desk_transform(sim.grid, p.station, 0) == null:
		return 0.0
	var total := maxf(1.0, float(p.service_end - p.stage_tick))
	var dur := minf(HANDOFF_TICKS, maxf(1.0, total - 4.0))
	var delay := minf(HANDOFF_DELAY_TICKS, maxf(0.0, total - dur - 2.0))
	return clampf((now - (float(p.stage_tick) + delay)) / dur, 0.0, 1.0)


static func handoff_pose(sim: PassengerSim, p: Passenger, now: float) -> Dictionary:
	var u := handoff_progress(sim, p, now)
	if u <= 0.0:
		return {"u": 0.0, "holds": true, "curl": 0.0, "reach": 0.0, "target": Vector3.ZERO}
	var desk_v: Variant = BaggageViews.desk_transform(sim.grid, p.station, 0)
	if desk_v == null:
		return {"u": 0.0, "holds": true, "curl": 0.0, "reach": 0.0, "target": Vector3.ZERO}
	var desk_xf: Transform3D = desk_v
	var desk_roller_xf := Transform3D(desk_xf.basis * Basis(Vector3.UP, PI), desk_xf.origin)
	var t := clampf(u / PLACE_END_U, 0.0, 1.0)
	var reach := (
		smoothstep(0.0, RETRACT_T * 0.75, t)
		if u <= PLACE_END_U
		else 1.0 - smoothstep(PLACE_END_U, 0.95, u)
	)
	return {
		"u": u,
		"holds": u < HOLD_END_U,
		"curl": clampf((0.68 - u) / 0.18, 0.0, 1.0),
		"reach": reach,
		"target": desk_xf.origin + Vector3(0.0, 0.16, 0.0),
		"desk_xf": desk_xf,
		"desk_roller_xf": desk_roller_xf,
	}


static func handoff_target(body: Node3D, hand: int, pose: Dictionary) -> Vector3:
	var u := float(pose.get("u", 0.0))
	if body == null or u <= 0.0 or not pose.has("desk_roller_xf"):
		return pose.get("target", Vector3.ZERO)
	var desk_roller_xf: Transform3D = pose["desk_roller_xf"]
	var desk_bar := desk_roller_xf * Vector3(0.0, CarryOnProps.ROLLER_AXLE.y, 0.255)
	var body_frame := Transform3D(Basis(Vector3.UP, body.rotation.y), body.global_position)
	var out := -1.0 if hand == 0 else 1.0
	var grip_pull := body_frame * Vector3(out * 0.34, 0.74, -0.10)
	var grip_stand := body_frame * Vector3(out * 0.32, 0.77, 0.26)
	var t := clampf(u / PLACE_END_U, 0.0, 1.0)
	if t <= RETRACT_T:
		return grip_pull.lerp(grip_stand, smoothstep(0.0, RETRACT_T, t))
	var b := smoothstep(RETRACT_T, 1.0, t)
	return grip_stand.lerp(desk_bar, b) + Vector3.UP * (0.14 * sin(PI * b))


func release(id: int) -> void:
	var bag_node: Node3D = _nodes.get(id)
	if bag_node == null:
		return
	bag_node.visible = false
	if bool(bag_node.get_meta(&"is_roller", false)):
		_reset_roller_reach(bag_node)
		_roller_pool.append(bag_node)
	else:
		_pool.append(bag_node)
	_nodes.erase(id)
	_prev.erase(id)
	_cur.erase(id)


static func has_connected_bag_room(sim: PassengerSim) -> bool:
	if sim == null or sim.grid == null:
		return false
	var grid := sim.grid
	if not grid.has_meta(&"_bag_room_state"):
		var state := {"dirty": true, "connected": false, "route_version": -1}
		grid.set_meta(&"_bag_room_state", state)
		grid.edit_applied.connect(
			func(_a: Variant = null, _b: Variant = null) -> void: state["dirty"] = true
		)
		grid.graph_changed.connect(
			func(_a: Variant = null, _b: Variant = null) -> void: state["dirty"] = true
		)
	var state: Dictionary = grid.get_meta(&"_bag_room_state")
	var rv := grid.route_version()
	if state["dirty"] or int(state.get("route_version", -1)) != rv:
		state["connected"] = BagRoutes.build(grid).connected_desk_count() > 0
		state["dirty"] = false
		state["route_version"] = rv
	return state["connected"]


static func wants_suitcase(sim: PassengerSim, p: Passenger) -> bool:
	if p == null:
		return false
	if p.is_arriving():
		return p.has_claimed_bag and not p.arrival_done
	if not has_connected_bag_room(sim):
		return false
	if not Bag.passenger_checks_bag(p.id):
		return false
	if PassengerBags.BEFORE_DROP.has(p.stage):
		return true
	return p.stage == Passenger.Stage.MISSED and PassengerBags.BEFORE_DROP.has(p.missed_stage)


func _take(color_index: int, roller := true) -> Node3D:
	var pool: Array[Node3D] = _roller_pool if roller else _pool
	var scene: PackedScene = ROLLER_SCENE if roller else SCENE
	var bag_node: Node3D = pool.pop_back() if not pool.is_empty() else scene.instantiate()
	if bag_node.get_parent() == null:
		add_child(bag_node)
	bag_node.set_meta(&"is_roller", roller)
	_paint_node(bag_node, color_index, roller)
	bag_node.set_meta(&"bag_color", color_index)
	bag_node.visible = true
	return bag_node


func _paint_node(bag_node: Node3D, color_index: int, roller: bool) -> void:
	if roller:
		Bag.paint_roller_suitcase(bag_node, color_index)
	else:
		Bag.paint_suitcase(bag_node, color_index)


static func _reset_roller_reach(bag_node: Node3D) -> void:
	var reach := bag_node.find_child("Pull_Reach", true, false) as Node3D
	var top := bag_node.find_child("Pull_Top", true, false) as Node3D
	if reach != null:
		reach.scale = Vector3.ONE
	if top != null and top.has_meta(&"base"):
		top.position = top.get_meta(&"base")
