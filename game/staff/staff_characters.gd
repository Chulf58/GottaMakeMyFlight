# gdlint:disable = max-file-lines
class_name StaffCharacters
extends Node3D
## Draws hired staff with pooled Toon characters, one model per role, so staff
## never look like passengers: a check-in agent in a navy skirt suit, a security
## officer in a white shirt and tie, a shop server in a warm burgundy suit, a
## gate agent in azure-teal, a ramp agent in hi-vis safety orange, and a
## cleaner in a blue shirt, grey trousers and red apron (CLEANER_BODY) who, at
## work, plays the clean clip forward and back: no pack has a mop or sweep clip,
## and the closest, a bend to the floor and a pull (tools/blender/anim/toon_clips.py,
## CLEAN_SOURCE), reads as picking litter up and wiping. At a bin it stands
## side-on to the can (bin_yaw()), so the clip's forward bend goes along the
## can's side and never into it; at a mess beside its cell it faces the mess,
## and on a mess's own cell it keeps the way it walked in.
## The cleaner view also owns the mess view (MessViews), which draws the
## messes and full bins the cleaners work on. A member is drawn while it is on
## the floor (not in the pool). Each tick it records the position for the tick
## before and the tick now, keyed by member id, and each frame it draws
## between the two with the clock's alpha, as PassengerViews does.
##
## StaffSim walks a member onto its station's staff spot (StaffSpots: behind
## a desk's counter, at a scanner's secured exit) and puts it on duty
## there, so a member is always drawn where it stands: walking onto the spot
## and off it again is an ordinary walk, with no jump. On duty it faces its
## station's front, the passenger side; a security lane's officer faces its
## work instead (post_yaw()). A fired member walking out to the
## entrance is drawn walking until it is gone.
##
## Walking through a security lane's arch, a member tucks its arms in toward
## the body, eased in and out, so its hands stay clear of the narrow posts
## (StaffArchTuck): the passage state is taken each tick, the weight drawn
## each frame. A snapped sync starts each member's tuck over, settled.
##
## Edits, hires, fires and loads between ticks resync at once (snapped) on the
## next frame, so a paused game shows them. It reads the sim and never writes
## to it.

const AGENT_SUIT := preload("res://assets/people/tcp_female_character_07.glb")
const OFFICER := preload("res://assets/people/tcp_male_character_07.glb")
const CLEANER_BODY := preload("res://assets/people/tcp_female_character_10.glb")
## By StaffMember.Role: CHECKIN, SECURITY, SHOP, CLEANER, GATE, RAMP.
const CHARACTERS: Array[PackedScene] = [
	AGENT_SUIT, OFFICER, AGENT_SUIT, CLEANER_BODY, AGENT_SUIT, OFFICER
]
## Walk clip speeds measured by the Toon pipeline (SPEED lines), by role.
const CLIP_WALK_MPS: Array[float] = [1.922, 1.952, 1.922, 1.922, 1.922, 1.952]
const LOOPED := ["idle", "walk", "sit_idle"]
const BREAK_SHUFFLE_TICKS := 12
const BREAK_SIT_DOWN_CLIP := "sit_down"
const BREAK_SIT_IDLE_CLIP := "sit_idle"
## The cleaner's work clip, played forward and back (it does not loop closed).
const CLEAN_CLIP := "clean"
## Cozy warm burgundy jacket/skirt tint for Shop Servers on AGENT_SUIT:
## keeps the white blouse (-1) and contrasts clearly against navy CHECKIN,
## azure-teal GATE, blue SECURITY, and hi-vis orange RAMP.
const SHOP_SUIT_HUE := 0.96
const SHOP_SUIT_SAT := 0.62
const SHOP_SUIT_VALUE_MIN := 0.34
## Crisp airline azure-teal jacket/skirt tint for Gate Agents on AGENT_SUIT:
## keeps the white blouse (-1) and shifts the dark suit to bright sky-teal.
const GATE_SUIT_HUE := 0.54
const GATE_SUIT_SAT := 0.68
const GATE_SUIT_VALUE_MIN := 0.44
## High-visibility safety orange shirt tint for Ramp Agents on OFFICER.
const RAMP_VEST_HUE := 0.06
const RAMP_VEST_SAT := 0.94
const RAMP_VEST_VALUE_MIN := 0.80
## Role -> [hue, sat, value_min, tint_dark_cells].
const UNIFORM_TINTS := {
	StaffMember.Role.SHOP: [SHOP_SUIT_HUE, SHOP_SUIT_SAT, SHOP_SUIT_VALUE_MIN, true],
	StaffMember.Role.GATE: [GATE_SUIT_HUE, GATE_SUIT_SAT, GATE_SUIT_VALUE_MIN, true],
	StaffMember.Role.RAMP: [RAMP_VEST_HUE, RAMP_VEST_SAT, RAMP_VEST_VALUE_MIN, false],
}
const CROSSFADE_SECONDS := PassengerViews.CROSSFADE_SECONDS
const SHUTTLE_OFFSET := BaggageShuttle.SHUTTLE_OFFSET
const PUSHBACK_TUG_OFFSET := Vector3(-2.60, 0.0, 2.6)
const MARSHAL_SIDE_M := 1.8
const MARSHAL_WALL_GAP_M := 1.2
const BELT_LIFT_M := BaggageViews.BELT_TOP
const PICK_RADIUS_PX := 40.0
const BODY_RADIUS_M := 0.35
const BODY_HEIGHT_M := 1.7
const BODY_PICK_RANGE_M := 1000.0
const SCANNER_IDLE_OPEN_M := 0.48
const SCANNER_IDLE_TIGHT_M := 0.0
const SCANNER_SIDESTEP_OPEN_M := 0.80
const SCANNER_SIDESTEP_TIGHT_M := 0.15
const SCANNER_EXIT_BACK_M := 0.18
const SCANNER_SIDESTEP_OUT_MPS := 1.4
const SCANNER_SIDESTEP_IN_MPS := 1.0
const SCANNER_TURN_DEG_PER_TICK := 24.0
const SCANNER_PASS_CLEAR_M := 0.95
const RAMP_LOOP_CACHE_MAX := 24

## Cached tinted meshes/materials by StaffMember.Role without altering .glb rigs.
static var _uniform_meshes: Dictionary = {}
static var _uniform_mats: Dictionary = {}
static var ramp_plan_calls := 0

@export var clock: SimClock
@export var staff: StaffSim
@export var baggage: BaggageSim
@export var flights: FlightSim
@export var plane_fleet: PlaneFleet

var selected_id := 0:
	set(value):
		selected_id = value
		_sync_follow_anchor()
var follow_anchor := Node3D.new()

var _ring := MeshInstance3D.new()
var _contact_shadows: MultiMeshInstance3D
var _messes: MessViews
var _pool: Array[Array] = [[], [], [], [], [], []]
## Member id -> node.
var _nodes: Dictionary = {}
var _prev: Dictionary = {}
var _cur: Dictionary = {}
var _prev_lift: Dictionary = {}
var _cur_lift: Dictionary = {}
var _prev_yaw: Dictionary = {}
var _cur_yaw: Dictionary = {}
## Member id -> its arch tuck record (StaffArchTuck).
var _tucks: Dictionary = {}
## Member id -> its station interaction pose record (StaffStationPose).
var _poses: Dictionary = {}
## Idle Role.RAMP member id -> stable airside staging slot index.
var _ramp_idle_slots: Dictionary = {}
## Role.RAMP member id -> {"was_busy", "returning", "tick"} for smooth job transitions.
var _ramp_state: Dictionary = {}
var _ramp_approach: Dictionary = {}
var _ramp_loop: Dictionary = {}
var _ramp_loop_key := ""
var _ramp_loop_fast_key: Array = []
var _ramp_loop_frame := -1
var _ramp_loop_cache: Dictionary = {}
var _ramp_loop_cache_order: Array = []
var _ramp_loop_cache_grid_sig: Array = []
var _break_views: Dictionary = {}
var _chat_state: Dictionary = {}
var _cheer_until: Dictionary = {}
var _rush_state: Dictionary = {}
var _served_once: Dictionary = {}
var _last_pose_key: Dictionary = {}
## Member id -> {"station", "offset", "yaw", "side_sign"} for basic scanner step-aside.
var _scanner_sidestep: Dictionary = {}
var _last_sync_tick := -1.0
var _suppress_next_dirty := false
## Something changed between ticks: the next sync snaps instead of interpolating.
var _dirty := false
var _pending_flush := false
var _pending_snap := false
var _pending_clips: Dictionary = {}
var _pending_fresh: Dictionary = {}
var _pending_ramp_fidget: Dictionary = {}
var _pending_scanner_flags: Dictionary = {}
var _cs_dirty := true
var _cs_last_rv := -1
var _cs_last_nodes: Dictionary = {}
var _cs_last_messes: Array = []


func _ready() -> void:
	process_priority = 1
	follow_anchor.name = "StaffFollowAnchor"
	add_child(follow_anchor)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.45
	torus.outer_radius = 0.6
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = Color(0.25, 0.78, 0.86)
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	torus.material = ring_material
	_ring.mesh = torus
	_ring.visible = false
	add_child(_ring)
	_contact_shadows = ContactShadow.make_batch("ContactShadows")
	add_child(_contact_shadows)
	for scene in CHARACTERS:
		var probe := scene.instantiate()
		var player := probe.get_node("AnimationPlayer") as AnimationPlayer
		for clip in LOOPED:
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if player.has_animation(BREAK_SIT_DOWN_CLIP):
			player.get_animation(BREAK_SIT_DOWN_CLIP).loop_mode = Animation.LOOP_NONE
		if player.has_animation(CLEAN_CLIP):
			player.get_animation(CLEAN_CLIP).loop_mode = Animation.LOOP_PINGPONG
		probe.free()
	if clock != null:
		clock.ticked.connect(_on_ticked)
		clock.frame_flushed.connect(_on_frame_flushed)
	if staff != null:
		staff.staff_changed.connect(_mark_dirty)
		staff.member_trained.connect(_on_member_trained)
		_register_driver_position_source()
		if staff.sim != null:
			staff.sim.grid.graph_changed.connect(_on_graph_changed)
			_messes = MessViews.new()
			_messes.name = "MessViews"
			_messes.sim = staff.sim
			add_child(_messes)
		sync(true)


func _exit_tree() -> void:
	_unregister_driver_position_source()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_unregister_driver_position_source()
		if is_instance_valid(follow_anchor) and not follow_anchor.is_inside_tree():
			follow_anchor.free()
		if is_instance_valid(_ring) and not _ring.is_inside_tree():
			_ring.free()


func _process(_delta: float) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	if _dirty:
		_dirty = false
		_pending_flush = false
		sync(true, false, true)
	draw()
	HitchLog.add_span(HitchLog.Span.STAFF_VIEWS, Time.get_ticks_usec() - hitch_t0)


func select(id: int) -> void:
	if id != 0 and _nodes.has(id):
		selected_id = id
	else:
		selected_id = 0


func pick(camera: Camera3D, screen: Vector2) -> int:
	var best := 0
	var best_px := PICK_RADIUS_PX
	for id in _nodes:
		var node := _nodes[id] as Node3D
		if not node.visible:
			continue
		var at := node.position + Vector3(0.0, 1.0, 0.0)
		if camera.is_position_behind(at):
			continue
		var px := camera.unproject_position(at).distance_to(screen)
		if px < best_px:
			best = id
			best_px = px
	return best


func pick_body(camera: Camera3D, screen: Vector2, max_range_m := BODY_PICK_RANGE_M) -> int:
	var best := 0
	var best_m := INF
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	for id in _nodes:
		var node := _nodes[id] as Node3D
		if not node.visible:
			continue
		var feet := node.position
		var limit := BODY_PICK_RANGE_M
		if dir.y < -0.0001 and from.y > feet.y:
			limit = minf(limit, (feet.y - from.y) / dir.y)
		if limit <= 0.0:
			continue
		var to := from + dir * limit
		var head := feet + Vector3(0.0, BODY_HEIGHT_M, 0.0)
		var closest := Geometry3D.get_closest_points_between_segments(from, to, feet, head)
		if from.distance_to(closest[0]) > max_range_m:
			continue
		var gap_m := closest[0].distance_to(closest[1])
		if gap_m <= BODY_RADIUS_M and gap_m < best_m:
			best = id
			best_m = gap_m
	return best


func node_for(id: int) -> Node3D:
	return _nodes.get(id)


func active_count() -> int:
	return _nodes.size()


## A member's recorded position for the tick before (false) or now (true).
func tick_position(id: int, current: bool) -> Vector3:
	return (_cur if current else _prev).get(id, Vector3.ZERO)


## How far member `id` has tucked its arms in for an arch now: 0 swinging, 1
## tucked (StaffArchTuck.weight()).
func tuck_of(id: int) -> float:
	return StaffArchTuck.weight(_tucks.get(id, {}), _now())


## How far member `id`'s station interaction pose is blended in now (0 idle, 1 active).
func station_pose_weight(id: int) -> float:
	var rec: Dictionary = _poses.get(id, {})
	var m := StaffStationPose.mode_of(rec)
	if m == StaffStationPose.Mode.NONE or m == StaffStationPose.Mode.IDLE_FIDGET:
		return 0.0
	var now := _now()
	return StaffStationPose.weight_of(rec, now) * StaffStationPose.crossfade_in(rec, now)


## How far member `id`'s idle fidget beat is blended in now (0 rest, 1 active).
func idle_fidget_weight(id: int) -> float:
	var rec: Dictionary = _poses.get(id, {})
	if StaffStationPose.mode_of(rec) != StaffStationPose.Mode.IDLE_FIDGET:
		return 0.0
	var now := _now()
	return StaffStationPose.weight_of(rec, now) * StaffStationPose.crossfade_in(rec, now)


## Current StaffStationPose.Mode for member `id`.
func station_pose_mode(id: int) -> StaffStationPose.Mode:
	var rec: Dictionary = _poses.get(id, {})
	if not rec.get("active", false) and StaffStationPose.weight_of(rec, _now()) <= 0.0:
		return StaffStationPose.Mode.NONE
	return StaffStationPose.mode_of(rec)


## Current StaffStationPose.SubMode for member `id`.
func station_pose_sub_mode(id: int) -> StaffStationPose.SubMode:
	var rec: Dictionary = _poses.get(id, {})
	if not rec.get("active", false) and StaffStationPose.weight_of(rec, _now()) <= 0.0:
		return StaffStationPose.SubMode.NONE
	return StaffStationPose.sub_mode_of(rec)


## Currently visible hand prop kind on member `id`, or StaffHandProps.PropKind.NONE.
func hand_prop_of(id: int) -> StaffHandProps.PropKind:
	return StaffHandProps.active_prop(node_for(id))


## Vertical step-up height above floor for `m` crossing a baggage belt cell.
static func belt_lift_for(grid: BuildGrid, m: StaffMember) -> float:
	if grid == null or m == null or m.in_pool():
		return 0.0
	if not m.is_moving() or m.seg_mm == 0:
		return BELT_LIFT_M if grid.is_belt_cell(m.at) else 0.0
	var next := m.path[m.path_index + 1]
	var from_belt := grid.is_belt_cell(m.at)
	var to_belt := grid.is_belt_cell(next)
	if from_belt == to_belt:
		return BELT_LIFT_M if from_belt else 0.0
	var t := clampf(float(m.seg_mm) / float(Passenger.segment_mm(m.at, next)), 0.0, 1.0)
	if to_belt:
		return smoothstep(0.1, 0.65, t) * BELT_LIFT_M
	return (1.0 - smoothstep(0.35, 0.9, t)) * BELT_LIFT_M


## Where the member on duty at `station` is drawn, in world space: the
## centre of its staff spot.
func post_position(station: int) -> Vector3:
	return staff.sim.grid.cell_to_world(staff.spot_of(station))


## The yaw a member on duty at `station` in `slot` is drawn with: at a whole
## security lane, looking at its work (the primary officer at the X-ray belt,
## the helper at the repack berth, each beside it); elsewhere facing the
## station's front.
func post_yaw(station: int, slot: StaffMember.Slot = StaffMember.Slot.PRIMARY) -> float:
	var lane := staff.sim.layout.security_lanes.lane(station)
	if not lane.is_empty():
		var work: Vector2i = lane["berth" if slot == StaffMember.Slot.HELPER else "xray_belt"]
		var ahead := work - staff.spot_of(station, slot)
		return atan2(ahead.x, ahead.y)
	var obj := staff.sim.grid.get_object(station)
	if StringName(obj.get("def", &"")) == &"security_scanner":
		var ahead := staff.sim.grid.interaction_cell(station) - staff.spot_of(station, slot)
		return atan2(ahead.x, ahead.y)
	var front := TerminalLayout.front_of(obj["facing"])
	return atan2(front.x, front.y)


func _is_basic_scanner_duty(m: StaffMember) -> bool:
	if m.state != StaffMember.State.ON_DUTY or m.role != StaffMember.Role.SECURITY:
		return false
	if m.station == 0 or staff == null or staff.sim == null:
		return false
	if not staff.sim.layout.security_lanes.lane(m.station).is_empty():
		return false
	var obj := staff.sim.grid.get_object(m.station)
	return StringName(obj.get("def", &"")) == &"security_scanner"


func _step_basic_scanner_post(m: StaffMember, snap: bool, fresh: bool) -> Dictionary:
	var grid := staff.sim.grid
	var obj := grid.get_object(m.station)
	var facing: int = obj["facing"]
	var spot := staff.spot_of(m.station, m.slot)
	var beside := StaffSpots.beside_of(&"security_scanner", obj["anchor"], facing)
	var base_pos := grid.cell_to_world(spot)
	var idle_yaw := post_yaw(m.station, m.slot)
	var prev_st: Dictionary = _scanner_sidestep.get(m.id, {})
	var settled := (
		snap or fresh or prev_st.is_empty() or int(prev_st.get("station", 0)) != m.station
	)

	var rec := staff.sim.security.record_of(m.station)
	var admitted: Array = rec.get("admitted", [])
	var check_pax: Passenger = null
	var scan_exit_pax: Passenger = null
	for pid in admitted:
		var q := staff.sim.get_passenger(int(pid))
		if q == null:
			continue
		if (
			q.security_phase == SecurityRuntime.Phase.BODY_CHECK
			or q.security_phase == SecurityRuntime.Phase.REPACK
		):
			check_pax = q
			break
		if (
			q.security_phase == SecurityRuntime.Phase.SCAN
			and not SecurityRuntime.incident_open(q)
			and q.security_work <= SecurityLooks.BASIC_EXIT_WALK_TICKS
		):
			scan_exit_pax = q

	var exit_dir := (base_pos - grid.cell_to_world(beside)).normalized()
	var back_off := exit_dir * SCANNER_EXIT_BACK_M
	var target_off := back_off
	var target_yaw := idle_yaw
	var chosen_sign := 0
	var watch_pax: Passenger = null
	var prev_sign := int(prev_st.get("side_sign", 0))
	if check_pax != null:
		watch_pax = check_pax
	else:
		var passing := _passing_scanner_passenger(grid, spot, beside, scan_exit_pax, base_pos)
		var exit_step := Vector2i.ZERO
		if passing != null:
			watch_pax = passing
			exit_step = _scanner_passing_step(passing, spot)
		var side_info := _choose_scanner_sidestep(grid, m, spot, facing, prev_sign, exit_step)
		var side_step: Vector2i = side_info["step"]
		var side_dist := (
			float(side_info["dist"])
			if passing != null
			else (SCANNER_IDLE_OPEN_M if int(side_info["tier"]) >= 2 else SCANNER_IDLE_TIGHT_M)
		)
		target_off = back_off + Vector3(side_step.x, 0.0, side_step.y) * side_dist
		chosen_sign = int(side_info["sign"])
		if watch_pax == null:
			var aim := grid.cell_to_world(beside) - (base_pos + target_off)
			if aim.x * aim.x + aim.z * aim.z > 0.0001:
				target_yaw = atan2(aim.x, aim.z)

	var prev_off := back_off if settled else (prev_st.get("offset", back_off) as Vector3)
	var step_mps := (
		SCANNER_SIDESTEP_OUT_MPS
		if check_pax != null or target_off.length_squared() > prev_off.length_squared()
		else SCANNER_SIDESTEP_IN_MPS
	)
	var cur_off := (
		target_off
		if settled
		else prev_off.move_toward(target_off, step_mps / float(SimClock.TICK_RATE))
	)
	var cur_pos := base_pos + cur_off
	if watch_pax != null:
		var pax_pos := (
			staff.sim.world_position(watch_pax) + SecurityLooks.target_offset(staff.sim, watch_pax)
		)
		var dx := pax_pos.x - cur_pos.x
		var dz := pax_pos.z - cur_pos.z
		if dx * dx + dz * dz > 0.0001:
			target_yaw = atan2(dx, dz)

	var cur_yaw := target_yaw
	if not settled:
		var prev_yaw := float(prev_st.get("yaw", idle_yaw))
		var max_turn := deg_to_rad(SCANNER_TURN_DEG_PER_TICK)
		var diff := angle_difference(prev_yaw, target_yaw)
		cur_yaw = wrapf(prev_yaw + clampf(diff, -max_turn, max_turn), -PI, PI)

	var step_len := 0.0 if settled else cur_off.distance_to(prev_off)
	_scanner_sidestep[m.id] = {
		"station": m.station,
		"offset": cur_off,
		"yaw": cur_yaw,
		"side_sign": chosen_sign,
	}
	return {
		"pos": cur_pos,
		"yaw": cur_yaw,
		"offset": cur_off,
		"sidestepped": watch_pax != null and check_pax == null,
		"moving": step_len > 0.002,
		"step_len": step_len,
	}


func _passing_scanner_passenger(
	grid: BuildGrid,
	spot: Vector2i,
	beside: Vector2i,
	scan_exit_pax: Passenger,
	base_pos: Vector3,
) -> Passenger:
	if scan_exit_pax != null:
		var scan_pos := (
			staff.sim.world_position(scan_exit_pax)
			+ SecurityLooks.target_offset(staff.sim, scan_exit_pax)
		)
		var scan_cell := grid.world_to_cell(scan_pos)
		if scan_cell == beside or scan_cell == spot or scan_exit_pax.security_work <= 12:
			return scan_exit_pax
	var hold_vec := grid.cell_to_world(beside) - base_pos
	hold_vec.y = 0.0
	var hold_dist := hold_vec.length()
	var hold_dir := hold_vec / hold_dist if hold_dist > 0.001 else Vector3.ZERO
	for pid in staff.sim.passenger_ids():
		var p := staff.sim.get_passenger(pid)
		if p == null or not p.cleared or p.is_done():
			continue
		var p_world := staff.sim.world_position(p)
		var p_cell := grid.world_to_cell(p_world)
		if p.at == spot or p.at == beside or p_cell == spot or p_cell == beside:
			return p
		if not p.path.is_empty() and p.path[0] == spot:
			var drawn_world := p_world
			if hold_dir != Vector3.ZERO and (p.body_resolved or p.bag_resolved):
				var elapsed := maxi(staff.sim.tick - p.stage_tick, 0)
				var lag_m := maxf(0.0, hold_dist - float(elapsed) * (PassengerSim.WALK_MM / 1000.0))
				if lag_m > 0.0:
					drawn_world += hold_dir * lag_m
					var drawn_cell := grid.world_to_cell(drawn_world)
					if (
						drawn_cell == beside
						or drawn_cell == spot
						or (drawn_world - base_pos).dot(hold_dir) > 0.0
					):
						return p
			var rel := drawn_world - base_pos
			rel.y = 0.0
			if rel.length() < SCANNER_PASS_CLEAR_M:
				return p
	return null


static func _scanner_passing_step(passing: Passenger, spot: Vector2i) -> Vector2i:
	if passing == null or passing.path.size() < 2:
		return Vector2i.ZERO
	if passing.path[0] == spot:
		return passing.path[1] - spot
	var idx := passing.path.find(spot)
	if idx >= 0 and idx + 1 < passing.path.size():
		return passing.path[idx + 1] - spot
	return Vector2i.ZERO


func _choose_scanner_sidestep(
	grid: BuildGrid,
	m: StaffMember,
	spot: Vector2i,
	facing: int,
	prev_sign: int,
	exit_step := Vector2i.ZERO,
) -> Dictionary:
	var best := {}
	var order := [1, -1] if prev_sign != -1 else [-1, 1]
	if exit_step != Vector2i.ZERO:
		var pos_step := BuildObjectDef.rotate_offset(Vector2i(1, 0), facing)
		var lateral := pos_step.x * exit_step.x + pos_step.y * exit_step.y
		if lateral > 0:
			order = [-1, 1]
		elif lateral < 0:
			order = [1, -1]
	for sign_val in order:
		var step := BuildObjectDef.rotate_offset(Vector2i(sign_val, 0), facing)
		var edge := BuildGrid.SIDE_STEP.find(step)
		var wall_blocked := edge >= 0 and grid.wall_kind(spot, edge) != BuildGrid.WallKind.NONE
		var side_cell := spot + step
		var floor_ok := (
			grid.in_bounds(side_cell) and grid.floor_at(side_cell) != BuildGrid.FLOOR_NONE
		)
		var obj_blocked := not floor_ok or grid.object_at(side_cell) != 0
		var tier := 0
		var dist := SCANNER_SIDESTEP_TIGHT_M
		if not wall_blocked and not obj_blocked:
			if not _cell_has_other_staff_post(grid, m.station, side_cell):
				tier = 3
				dist = SCANNER_SIDESTEP_OPEN_M
			elif not _has_active_staff_near(side_cell, m.id):
				tier = 2
				dist = SCANNER_SIDESTEP_OPEN_M
			else:
				tier = 1
		elif not wall_blocked:
			tier = 1
		var cand := {"sign": sign_val, "step": step, "dist": dist, "tier": tier}
		if best.is_empty() or tier > int(best["tier"]):
			best = cand
	return best


func _cell_has_other_staff_post(grid: BuildGrid, station: int, cell: Vector2i) -> bool:
	for other_id in grid.object_ids():
		if other_id != station and StaffSpots.spot_of(grid, other_id) == cell:
			return true
	var lanes := staff.sim.layout.security_lanes
	for arch in lanes.complete_arches():
		var lane := lanes.lane(arch)
		if lane["primary_spot"] == cell or lane["helper_spot"] == cell:
			return true
	for other_id in staff.member_ids():
		var om := staff.get_member(other_id)
		if om == null or om.station == station or om.in_pool():
			continue
		if om.state == StaffMember.State.ON_DUTY and staff.spot_of(om.station, om.slot) == cell:
			return true
	return false


func _has_active_staff_near(cell: Vector2i, own_id: int) -> bool:
	for other_id in staff.member_ids():
		if other_id == own_id:
			continue
		var om := staff.get_member(other_id)
		if om != null and not om.in_pool() and om.state == StaffMember.State.ON_DUTY:
			if staff.spot_of(om.station, om.slot) == cell:
				return true
	return false


## The yaw a cleaner emptying the bin on `bin` from `spot` is drawn with:
## side-on to the can, a quarter turn from facing it, toward the side whose
## next cell is walkable (the clip bends forward over about 0.65 m), the
## clockwise side when both or neither are.
func bin_yaw(spot: Vector2i, bin: Vector2i) -> float:
	var ahead := bin - spot
	var side := Vector2i(-ahead.y, ahead.x)
	if not staff.sim.grid.is_walkable(spot + side) and staff.sim.grid.is_walkable(spot - side):
		side = -side
	return atan2(side.x, side.y)


## Records positions for the members on the floor and updates their poses. With
## `snap` both recorded positions are set to now, so nothing glides.
func sync(snap: bool = false, snap_ramp: bool = true, flush_visuals: bool = true) -> void:
	_register_driver_position_source()
	_cs_dirty = true
	var seen := {}
	var tick_now := _tick()
	var back_in_time := _last_sync_tick >= 0.0 and tick_now < _last_sync_tick
	var ramp_snap := (snap and snap_ramp) or back_in_time
	_last_sync_tick = tick_now
	if snap or back_in_time:
		for nid in _nodes:
			var n: Node3D = _nodes[nid]
			n.set_meta(&"clip", "")
			var fade := n.get_meta(&"crossfade", null) as ClipCrossfade
			if fade != null:
				fade.stop()
		_break_views.clear()
		_chat_state.clear()
		_cheer_until.clear()
		_rush_state.clear()
		_served_once.clear()
		_last_pose_key.clear()
		_scanner_sidestep.clear()
		_pending_clips.clear()
		_pending_fresh.clear()
		_pending_ramp_fidget.clear()
		_pending_scanner_flags.clear()
	if snap:
		_pending_snap = true
	if ramp_snap:
		_ramp_idle_slots.clear()
		_ramp_state.clear()
		_ramp_approach.clear()
		_ramp_loop_fast_key = []
		_ramp_loop_frame = -1
	if snap:
		_prev_yaw.clear()
		_cur_yaw.clear()
	var ramp_loop_loaded := false
	var ramp_loop: Dictionary = {}
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m.role == StaffMember.Role.RAMP and not (m.is_on_break() and not m.in_pool()):
			_break_views.erase(id)
			if m.state == StaffMember.State.OFF_SHIFT:
				continue
			var ramp_pose := {}
			var job_started := false
			if m.ramp_job == StaffMember.RampJob.NONE:
				_ramp_approach.erase(id)
				var slot_idx := _assign_ramp_idle_slot(id)
				if not ramp_loop_loaded:
					ramp_loop = _cached_ramp_loop()
					ramp_loop_loaded = true
				ramp_pose = _idle_ramp_patrol_pose(id, slot_idx, ramp_loop, tick_now, ramp_snap)
			else:
				_ramp_idle_slots.erase(id)
				var prev_rs: Dictionary = _ramp_state.get(id, {})
				job_started = not bool(prev_rs.get("was_busy", false))
				var same_tick_busy := (
					not ramp_snap
					and not job_started
					and _cur.has(id)
					and int(prev_rs.get("tick", -1)) == int(tick_now)
					and int(prev_rs.get("job", -1)) == m.ramp_job
					and int(prev_rs.get("shuttle_id", 0)) == m.ramp_shuttle_id
				)
				if same_tick_busy:
					var same_clip := (
						str(_nodes[id].get_meta(&"clip", "idle")) if _nodes.has(id) else "idle"
					)
					if _pending_clips.has(id):
						same_clip = String(_pending_clips[id]["clip"])
					ramp_pose = {
						"pos": _cur[id],
						"yaw": float(_cur_yaw.get(id, 0.0)),
						"clip": same_clip,
						"speed": 1.0,
					}
				else:
					ramp_pose = _ramp_pose(m, ramp_snap)
				_ramp_state[id] = {
					"was_busy": true,
					"returning": false,
					"tick": int(tick_now),
					"job": m.ramp_job,
					"shuttle_id": m.ramp_shuttle_id,
				}
			if ramp_pose.is_empty():
				continue
			seen[id] = true
			var node: Node3D = _nodes.get(id)
			if node != null and node.get_meta(&"role") != m.role:
				_release(id)
				node = null
			var fresh := node == null
			if fresh:
				node = _take(m.role)
				_nodes[id] = node
			var ramp_now: Vector3 = ramp_pose["pos"]
			var ramp_yaw := float(ramp_pose["yaw"])
			if ramp_snap or fresh:
				_prev[id] = ramp_now
				_prev_yaw[id] = ramp_yaw
				node.position = ramp_now
			else:
				_prev[id] = _cur[id]
				_prev_yaw[id] = _cur_yaw.get(id, ramp_yaw)
			_cur[id] = ramp_now
			_cur_yaw[id] = ramp_yaw
			node.rotation.y = ramp_yaw
			if flush_visuals:
				_play_clip(node, String(ramp_pose["clip"]), float(ramp_pose["speed"]))
			else:
				_pending_clips[id] = {
					"kind": "clip",
					"clip": String(ramp_pose["clip"]),
					"base": float(ramp_pose["speed"]),
				}
			if job_started or snap:
				_poses.erase(id)
			if snap:
				_tucks.erase(id)
				StaffHandProps.hide_all(node)
			if fresh:
				_pending_fresh[id] = true
			_pending_ramp_fidget[id] = bool(ramp_pose.get("can_fidget", false))
			continue
		if m.in_pool():
			_break_views.erase(id)
			continue
		seen[id] = true
		var node: Node3D = _nodes.get(id)
		if node != null and node.get_meta(&"role") != m.role:
			_release(id)
			node = null
		var fresh := node == null
		if fresh:
			node = _take(m.role)
			_nodes[id] = node
		var on_break := m.state == StaffMember.State.ON_BREAK
		var bv: Dictionary = _step_break_view(id, m, tick_now, snap) if on_break else {}
		if not on_break:
			_break_views.erase(id)
		var scanner_pose := {}
		if not on_break and _is_basic_scanner_duty(m):
			scanner_pose = _step_basic_scanner_post(m, snap, fresh)
		else:
			_scanner_sidestep.erase(id)
		var now := (
			(bv["pos"] as Vector3)
			if on_break and bv.has("pos")
			else (
				(scanner_pose["pos"] as Vector3)
				if not scanner_pose.is_empty()
				else staff.world_position(m)
			)
		)
		var lift := 0.0 if on_break else belt_lift_for(_grid(), m)
		if snap or fresh:
			_prev[id] = now
			_prev_lift[id] = lift
		else:
			_prev[id] = _cur[id]
			_prev_lift[id] = _cur_lift.get(id, lift)
		_cur[id] = now
		_cur_lift[id] = lift
		if on_break:
			var break_yaw := float(bv.get("yaw", node.rotation.y))
			if snap or fresh or not _cur_yaw.has(id):
				_prev_yaw[id] = break_yaw
				node.rotation.y = break_yaw
			else:
				_prev_yaw[id] = _cur_yaw[id]
			_cur_yaw[id] = break_yaw
			if flush_visuals:
				_play_break_clip(node, bv, snap)
			else:
				var keep_snap: bool = bool(_pending_clips.get(id, {}).get("snap", false)) or snap
				_pending_clips[id] = {"kind": "break", "bv": bv, "snap": keep_snap}
		elif not scanner_pose.is_empty():
			var sec_yaw := float(scanner_pose["yaw"])
			if snap or fresh or not _cur_yaw.has(id):
				_prev_yaw[id] = sec_yaw
				node.rotation.y = sec_yaw
			else:
				_prev_yaw[id] = _cur_yaw[id]
			_cur_yaw[id] = sec_yaw
			var sec_clip := "walk" if bool(scanner_pose["moving"]) else "idle"
			var sec_base := (
				clampf(
					(float(scanner_pose["step_len"]) * SimClock.TICK_RATE) / CLIP_WALK_MPS[m.role],
					0.5,
					1.5,
				)
				if bool(scanner_pose["moving"])
				else 1.0
			)
			if flush_visuals:
				_play_clip(node, sec_clip, sec_base)
			else:
				_pending_clips[id] = {"kind": "clip", "clip": sec_clip, "base": sec_base}
		else:
			_prev_yaw.erase(id)
			_cur_yaw.erase(id)
			_pose(node, m, (_cur[id] as Vector3) - (_prev[id] as Vector3), flush_visuals)
		if snap:
			_tucks.erase(id)
			_poses.erase(id)
			StaffHandProps.hide_all(node)
			StaffChatBubbles.hide(node)
		if fresh:
			_pending_fresh[id] = true
		var scanner_moving := bool(scanner_pose.get("moving", false))
		if scanner_moving:
			_poses.erase(id)
		_pending_scanner_flags[id] = [scanner_moving, bool(scanner_pose.get("sidestepped", false))]
	for id in _nodes.keys():
		if not seen.has(id):
			_release(id)
	if flush_visuals:
		_flush_visuals()


func _flush_visuals() -> void:
	_cs_dirty = true
	var snap := _pending_snap
	_pending_snap = false
	for id: int in _pending_clips:
		if not _nodes.has(id):
			continue
		var node: Node3D = _nodes[id]
		var entry: Dictionary = _pending_clips[id]
		if entry.get("kind") == "break":
			_play_break_clip(node, entry["bv"], bool(entry["snap"]))
		else:
			_play_clip(node, String(entry["clip"]), float(entry["base"]))
	_pending_clips.clear()
	if staff != null and not _nodes.is_empty():
		var tick_now := _tick()
		var pose_ctx := StaffStationPose.build_context(staff, _flights(), plane_fleet, _baggage())
		var resting_pos := {}
		for bid: int in _break_views:
			resting_pos[bid] = _break_views[bid]["pos"]
		_chat_state = StaffChatBubbles.pairs_for(staff, resting_pos, tick_now)
		for id: int in _nodes:
			var m := staff.get_member(id)
			if m == null:
				continue
			var node: Node3D = _nodes[id]
			var fresh := bool(_pending_fresh.get(id, false))
			if m.role == StaffMember.Role.RAMP and not (m.is_on_break() and not m.in_pool()):
				var ramp_now: Vector3 = _cur.get(id, node.position)
				var ramp_eval := StaffStationPose.evaluate(
					m, staff, ramp_now, pose_ctx, node.rotation.y
				)
				var ramp_look := StaffStationPose.compute_look_deg(
					ramp_now, node.rotation.y, ramp_eval[1], ramp_eval[2]
				)
				(
					StaffStationPose
					. update(
						_poses.get_or_add(id, {}),
						ramp_eval[0],
						ramp_look,
						tick_now,
						ramp_eval[3],
						bool(_pending_ramp_fidget.get(id, false)),
						id,
					)
				)
				continue
			var on_break := m.state == StaffMember.State.ON_BREAK
			var bv: Dictionary = _break_views.get(id, {}) if on_break else {}
			var now: Vector3 = _cur.get(id, node.position)
			var sflags: Array = _pending_scanner_flags.get(id, [false, false])
			var scanner_moving := bool(sflags[0])
			var scanner_sidestepped := bool(sflags[1])
			var inside := StaffArchTuck.in_arch_passage(staff.sim.grid, m)
			StaffArchTuck.update(_tucks.get_or_add(id, {}), inside, tick_now)
			var look_yaw := float(_cur_yaw.get(id, node.rotation.y))
			var eval := (
				[StaffStationPose.Mode.NONE, Vector3.ZERO, false, StaffStationPose.SubMode.NONE]
				if scanner_moving or scanner_sidestepped
				else StaffStationPose.evaluate(m, staff, now, pose_ctx, look_yaw)
			)
			_update_rush_state(id, m, eval, pose_ctx, tick_now, snap)
			var cleaner_busy := (
				m.role == StaffMember.Role.CLEANER
				and (
					m.state == StaffMember.State.ON_DUTY or m.bag_carry != StaffMember.BagCarry.NONE
				)
			)
			var can_fidget := (
				not m.in_pool()
				and not m.is_walking_to_exit()
				and not m.is_moving()
				and not cleaner_busy
				and not inside
				and not scanner_moving
			)
			var extra := {
				"tick_now": tick_now,
				"seated": bool(bv.get("seated", false)),
				"standing_rest": bool(bv.get("standing_rest", false)),
				"chat_info": _chat_state.get(id, {}),
				"cheer_until": float(_cheer_until.get(id, -1.0)),
				"can_fidget": can_fidget,
				"has_served": bool(_served_once.get(id, false)),
			}
			var reacted := (
				[
					StaffStationPose.Mode.NONE,
					Vector3.ZERO,
					false,
					StaffStationPose.SubMode.NONE,
					false,
					StaffStationPose.Mode.IDLE_FIDGET,
					StaffStationPose.SubMode.NONE,
				]
				if scanner_moving
				else StaffReactionPoses.evaluate_member(m, now, pose_ctx, eval, extra)
			)
			var look := StaffStationPose.compute_look_deg(now, look_yaw, reacted[1], reacted[2])
			var pose_rec: Dictionary = _poses.get_or_add(id, {})
			(
				StaffStationPose
				. update(
					pose_rec,
					reacted[0],
					look,
					tick_now,
					reacted[3],
					bool(reacted[4]),
					id,
					reacted[5],
					reacted[6],
				)
			)
			_emit_reaction_audio(id, pose_rec, snap or fresh)
	else:
		_chat_state.clear()
	_pending_fresh.clear()
	_pending_ramp_fidget.clear()
	_pending_scanner_flags.clear()
	_sync_follow_anchor()
	_sync_contact_shadows(false)


## Places every node between its last two tick positions.
func draw() -> void:
	var alpha := clock.alpha if clock != null else 1.0
	var paused := clock == null or clock.paused
	var now := _now()
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	var unit := NeedIcons.unit_of(vp, cam)
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var m := staff.get_member(id) if staff != null else null
		if (
			m != null
			and m.role == StaffMember.Role.RAMP
			and m.ramp_job == StaffMember.RampJob.PUSHBACK
		):
			var tug_xform := _live_tug_transform(m.ramp_flight_id)
			if tug_xform != Transform3D.IDENTITY:
				var pos := tug_xform * PUSHBACK_TUG_OFFSET
				pos.y = BaggageShuttle.ground_y(_grid(), pos)
				node.position = pos
				var fwd := tug_xform.basis.z.slide(Vector3.UP)
				if fwd.length() > 0.001:
					node.rotation.y = atan2(fwd.x, fwd.z)
			else:
				node.position = (_prev[id] as Vector3).lerp(_cur[id], alpha)
				if _prev_yaw.has(id) and _cur_yaw.has(id):
					node.rotation.y = lerp_angle(float(_prev_yaw[id]), float(_cur_yaw[id]), alpha)
		else:
			var pos := (_prev[id] as Vector3).lerp(_cur[id], alpha)
			pos.y += lerpf(float(_prev_lift.get(id, 0.0)), float(_cur_lift.get(id, 0.0)), alpha)
			node.position = pos
			if _prev_yaw.has(id) and _cur_yaw.has(id):
				node.rotation.y = lerp_angle(float(_prev_yaw[id]), float(_cur_yaw[id]), alpha)
		var pose_rec: Dictionary = _poses.get(id, {})
		var draw_mode := StaffStationPose.mode_of(pose_rec)
		var draw_sub := StaffStationPose.sub_mode_of(pose_rec)
		var draw_w := StaffStationPose.weight_of(pose_rec, now)
		var xfade_in := StaffStationPose.crossfade_in(pose_rec, now)
		var xfade_out := StaffStationPose.crossfade_out(pose_rec, now)
		var xfade_m := StaffStationPose.xfade_mode_of(pose_rec)
		var xfade_s := StaffStationPose.xfade_sub_mode_of(pose_rec)
		var draw_look := StaffStationPose.look_of(pose_rec, now)
		var idle_since := StaffStationPose.idle_since_of(pose_rec, now)
		var tuck_w := StaffArchTuck.weight(_tucks.get(id, {}), now)
		var walking := m != null and (m.is_moving() or String(node.get_meta(&"clip", "")) == "walk")
		var is_cleaner := m != null and m.role == StaffMember.Role.CLEANER
		var active_sweep_sub := (
			draw_sub == StaffStationPose.SubMode.CLEANER_SWEEP
			or draw_sub == StaffStationPose.SubMode.CLEANER_MOP
		)
		var sweeping_now := (
			is_cleaner
			and m.state == StaffMember.State.ON_DUTY
			and not walking
			and not m.job_bin
			and m.bag_carry == StaffMember.BagCarry.NONE
			and draw_mode == StaffStationPose.Mode.CLEANER
			and active_sweep_sub
			and (draw_w * xfade_in) > StaffHandProps.WEIGHT_MIN
		)
		var bin_or_toss_working := (
			is_cleaner
			and m.state == StaffMember.State.ON_DUTY
			and not walking
			and (m.job_bin or m.bag_carry != StaffMember.BagCarry.NONE)
		)
		var cleaner_working := sweeping_now or bin_or_toss_working
		var cleaner_bag := (
			is_cleaner
			and m.bag_carry != StaffMember.BagCarry.NONE
			and (m.state == StaffMember.State.TO_STATION or m.state == StaffMember.State.ON_DUTY)
		)
		var cleaner_walking_to_mess := (
			is_cleaner
			and m.is_moving()
			and m.state == StaffMember.State.TO_STATION
			and m.job != 0
			and not m.job_bin
			and m.bag_carry == StaffMember.BagCarry.NONE
		)
		var cleaner_patrolling := (
			is_cleaner
			and not cleaner_bag
			and not m.job_bin
			and (
				(m.is_moving() and (m.state == StaffMember.State.IDLE or cleaner_walking_to_mess))
				or (m.state == StaffMember.State.ON_DUTY and not cleaner_working)
			)
		)
		var ramp_colors := _ramp_bag_colors(m)
		var pose_mode := draw_mode
		var pose_sub := draw_sub
		var pose_w := draw_w * xfade_in
		var pose_xf_m := xfade_m
		var pose_xf_s := xfade_s
		var pose_xf_w := xfade_out
		var break_prop_sub := (
			draw_sub == StaffStationPose.SubMode.BREAK_COFFEE
			or draw_sub == StaffStationPose.SubMode.BREAK_PHONE
			or draw_sub == StaffStationPose.SubMode.BREAK_MAGAZINE
		)
		if walking or tuck_w > 0.0:
			if (
				pose_mode == StaffStationPose.Mode.BREAK_SEATED
				or pose_mode == StaffStationPose.Mode.BREAK_CHAT
			):
				pose_mode = StaffStationPose.Mode.NONE
				pose_sub = StaffStationPose.SubMode.NONE
				pose_w = 0.0
			if (
				pose_xf_m == StaffStationPose.Mode.BREAK_SEATED
				or pose_xf_m == StaffStationPose.Mode.BREAK_CHAT
			):
				pose_xf_m = StaffStationPose.Mode.NONE
				pose_xf_s = StaffStationPose.SubMode.NONE
				pose_xf_w = 0.0
		elif (
			(
				pose_mode == StaffStationPose.Mode.BREAK_SEATED
				or pose_mode == StaffStationPose.Mode.BREAK_CHAT
			)
			and break_prop_sub
			and pose_w <= StaffHandProps.WEIGHT_MIN
		):
			pose_mode = StaffStationPose.Mode.NONE
			pose_sub = StaffStationPose.SubMode.NONE
			pose_w = 0.0
		if (
			(
				pose_xf_m == StaffStationPose.Mode.BREAK_SEATED
				or pose_xf_m == StaffStationPose.Mode.BREAK_CHAT
			)
			and (
				pose_mode != StaffStationPose.Mode.BREAK_SEATED
				and pose_mode != StaffStationPose.Mode.BREAK_CHAT
			)
		):
			pose_xf_m = StaffStationPose.Mode.NONE
			pose_xf_s = StaffStationPose.SubMode.NONE
			pose_xf_w = 0.0
		(
			StaffStationPose
			. pose(
				node,
				pose_mode,
				pose_w,
				now,
				draw_look,
				id,
				pose_sub,
				idle_since,
				pose_xf_m,
				pose_xf_s,
				pose_xf_w,
				m.role if m != null else -1,
			)
		)
		StaffArchTuck.pose(node, tuck_w)
		var fade := node.get_meta(&"crossfade", null) as ClipCrossfade
		if fade != null:
			if fade.get_index() != 0:
				fade.get_parent().move_child(fade, 0)
			fade.ease_to(now, CROSSFADE_SECONDS)
			fade.drawn = true
		(
			StaffHandProps
			. update(
				node,
				draw_mode,
				draw_sub,
				draw_w * xfade_in,
				now,
				id,
				walking,
				tuck_w > 0.0,
				m.role if m != null else -1,
				m.job_bin if m != null else false,
				cleaner_working,
				cleaner_patrolling,
				cleaner_bag,
				ramp_colors,
			)
		)
		var player := node.get_node("AnimationPlayer") as AnimationPlayer
		var clip_now := String(node.get_meta(&"clip", ""))
		if clip_now == BREAK_SIT_DOWN_CLIP:
			var break_bv: Dictionary = _break_views.get(id, {})
			var sit_down_len := (
				player.get_animation(BREAK_SIT_DOWN_CLIP).length
				if player.has_animation(BREAK_SIT_DOWN_CLIP)
				else 0.0
			)
			var seat_tick := float(break_bv.get("start_tick", now)) + float(BREAK_SHUFFLE_TICKS)
			var sit_at := maxf((now - seat_tick) * SimClock.STEP, 0.0)
			if sit_down_len <= 0.0 or sit_at >= sit_down_len or not player.is_playing():
				_play_clip(node, BREAK_SIT_IDLE_CLIP, 1.0, now)
				if paused and fade != null:
					fade.stop()
			elif paused:
				if fade != null and fade.blending():
					fade.stop()
				if String(player.current_animation) != BREAK_SIT_DOWN_CLIP:
					player.play(BREAK_SIT_DOWN_CLIP)
					player.seek(sit_at, true)
				elif absf(player.current_animation_position - sit_at) > 0.01:
					player.seek(sit_at, true)
		elif clip_now == BREAK_SIT_IDLE_CLIP and paused:
			if fade != null and fade.blending():
				fade.stop()
			if String(player.current_animation) != BREAK_SIT_IDLE_CLIP:
				player.play(BREAK_SIT_IDLE_CLIP)
				player.seek(0.0, true)
		var base: float = node.get_meta(&"base_speed", 1.0)
		player.speed_scale = 0.0 if paused else base * clock.speed_multiplier()
		_layout_chat_bubble(node, id, m, cam, unit)
	_sync_follow_anchor()
	_sync_contact_shadows(true)


func _sync_contact_shadows(build_batch: bool) -> void:
	var grid := _grid()
	var rv := grid.route_version() if grid != null else -1
	if build_batch and not _cs_dirty and _cs_same_shadow_state(rv):
		return
	var floor_y := grid.origin.y if grid != null else 0.0
	var entries: Array[Dictionary] = []
	var next_nodes := {}
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var pos := node.position
		if build_batch:
			next_nodes[id] = [pos, node.visible, node.has_meta(StaffHandProps.PROP_META)]
		if not build_batch and _cur.has(id):
			pos = (_cur[id] as Vector3) + Vector3(0.0, float(_cur_lift.get(id, 0.0)), 0.0)
		var indoor := grid != null and grid.is_indoor(grid.world_to_cell(pos))
		var refresh_props := (
			node.has_meta(StaffHandProps.PROP_META)
			and not bool(node.get_meta(&"_cs_props_cached", false))
		)
		if refresh_props:
			node.set_meta(&"_cs_props_cached", true)
		ContactShadow.set_indoor_shadow(node, indoor, refresh_props)
		if not build_batch or not indoor or not node.visible:
			continue
		var m := staff.get_member(id) if staff != null else null
		var bv: Dictionary = _break_views.get(id, {})
		var seated := (
			m != null and m.state == StaffMember.State.ON_BREAK and bool(bv.get("seated", false))
		)
		var elevated := pos.y > floor_y + ContactShadow.ELEVATED_CUTOFF_M
		if not seated and not elevated:
			entries.append(
				ContactShadow.circle_entry(
					Vector3(pos.x, floor_y + ContactShadow.CONTACT_Y, pos.z),
					ContactShadow.CHAR_DIAMETER
				)
			)
	var next_messes := []
	if _messes != null:
		for child in _messes.get_children():
			if child is Node3D:
				var mnode := child as Node3D
				if build_batch:
					next_messes.append([mnode.get_instance_id(), mnode.position, mnode.visible])
				var m_in := grid != null and grid.is_indoor(grid.world_to_cell(mnode.position))
				ContactShadow.set_indoor_shadow(mnode, m_in)
	if build_batch:
		ContactShadow.apply_batch(_contact_shadows, entries)
		_cs_last_rv = rv
		_cs_last_nodes = next_nodes
		_cs_last_messes = next_messes
		_cs_dirty = false


func _cs_same_shadow_state(rv: int) -> bool:
	if rv != _cs_last_rv or _nodes.size() != _cs_last_nodes.size():
		return false
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var prev: Variant = _cs_last_nodes.get(id)
		if prev == null:
			return false
		var arr := prev as Array
		if (
			arr[0] != node.position
			or bool(arr[1]) != node.visible
			or bool(arr[2]) != node.has_meta(StaffHandProps.PROP_META)
		):
			return false
	var idx := 0
	if _messes != null:
		for child in _messes.get_children():
			if child is Node3D:
				if idx >= _cs_last_messes.size():
					return false
				var mnode := child as Node3D
				var ma: Array = _cs_last_messes[idx]
				if (
					int(ma[0]) != mnode.get_instance_id()
					or ma[1] != mnode.position
					or bool(ma[2]) != mnode.visible
				):
					return false
				idx += 1
	return idx == _cs_last_messes.size()


func _sync_follow_anchor() -> void:
	if selected_id != 0 and _nodes.has(selected_id):
		var node := _nodes[selected_id] as Node3D
		if node.visible:
			var pos := node.position
			if _prev.has(selected_id) and _cur.has(selected_id):
				var alpha := clock.alpha if clock != null else 1.0
				pos = (_prev[selected_id] as Vector3).lerp(_cur[selected_id] as Vector3, alpha)
				pos.y += lerpf(
					float(_prev_lift.get(selected_id, 0.0)),
					float(_cur_lift.get(selected_id, 0.0)),
					alpha,
				)
			follow_anchor.position = pos
			_ring.position = pos + Vector3(0.0, 0.05, 0.0)
			_ring.visible = true
			return
	_ring.visible = false


func _on_ticked(_tick: int) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	var snap := _dirty
	_dirty = false
	var stepping := clock != null and clock.is_stepping_frame()
	if snap:
		_pending_flush = false
	sync(snap, false, not stepping)
	if stepping:
		_pending_flush = true
	HitchLog.add_span(HitchLog.Span.STAFF_VIEWS, Time.get_ticks_usec() - hitch_t0)


func _on_frame_flushed(_tick: int) -> void:
	if _pending_flush:
		var hitch_t0 := Time.get_ticks_usec()
		_pending_flush = false
		_flush_visuals()
		HitchLog.add_span(HitchLog.Span.STAFF_VIEWS, Time.get_ticks_usec() - hitch_t0)


## Inside a tick the tick's own sync shows the change; between ticks the next
## frame resyncs.
func _mark_dirty() -> void:
	if _suppress_next_dirty:
		_suppress_next_dirty = false
		return
	if clock == null or not clock.is_in_tick():
		_dirty = true


func _on_graph_changed(_cells: Array[Vector2i]) -> void:
	_ramp_loop.clear()
	_ramp_loop_key = ""
	_ramp_loop_fast_key = []
	_ramp_loop_frame = -1
	_ramp_loop_cache.clear()
	_ramp_loop_cache_order.clear()
	_ramp_loop_cache_grid_sig = []
	_cs_dirty = true
	for rid: int in _ramp_state.keys():
		if _ramp_state[rid] is Dictionary:
			(_ramp_state[rid] as Dictionary)["path"] = []
			(_ramp_state[rid] as Dictionary).erase("fail_rv")
	for rid: int in _ramp_approach.keys():
		if _ramp_approach[rid] is Dictionary:
			(_ramp_approach[rid] as Dictionary)["path"] = []
			(_ramp_approach[rid] as Dictionary).erase("fail_key")
	_mark_dirty()


func _take(role: StaffMember.Role) -> Node3D:
	var free: Array = _pool[role]
	var node: Node3D
	if not free.is_empty():
		node = free.pop_back()
		node.visible = true
		StaffHandProps.hide_all(node)
		StaffChatBubbles.hide(node)
	else:
		node = CHARACTERS[role].instantiate() as Node3D
		if UNIFORM_TINTS.has(role):
			_apply_role_uniform(node, role)
		node.set_meta(&"role", role)
		NeedIcons.find_head(node)
		var fade := ClipCrossfade.new()
		fade.name = "ClipCrossfade"
		var skeletons := node.find_children("*", "Skeleton3D", true, false)
		if not skeletons.is_empty():
			var skeleton := skeletons[0] as Skeleton3D
			skeleton.add_child(fade)
			skeleton.move_child(fade, 0)
			node.set_meta(&"crossfade", fade)
		else:
			fade.free()
		add_child(node)
	node.rotation.y = 0.0
	return node


## Splits the character's clothes surface and applies the role's UNIFORM_TINTS
## colour on a cached ArrayMesh without altering .glb rigs or adding per-instance
## surface overrides (Dummy renderer logs null material errors on override free).
static func _apply_role_uniform(node: Node3D, role: StaffMember.Role) -> void:
	var mi := PassengerLooks.body_mesh(node)
	if mi == null:
		return
	if not _uniform_meshes.has(role):
		_uniform_meshes[role] = _build_tinted_mesh(mi.mesh, role)
	mi.mesh = _uniform_meshes[role]


static func _build_tinted_mesh(plain: Mesh, role: StaffMember.Role) -> Mesh:
	var arrays := plain.surface_get_arrays(0)
	var parts := PassengerLooks.cloth_split(arrays[Mesh.ARRAY_INDEX], arrays[Mesh.ARRAY_COLOR])
	if parts[1].is_empty():
		return plain
	return _split_cloth_mesh(plain, arrays, parts, _tinted_material(plain, parts[1], role))


static func _split_cloth_mesh(
	plain: Mesh, arrays: Array, parts: Array, cloth_mat: ShaderMaterial
) -> Mesh:
	var flags: int = (plain as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var mesh := ArrayMesh.new()
	for i in 2:
		arrays[Mesh.ARRAY_INDEX] = parts[i]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	mesh.surface_set_material(0, plain.surface_get_material(0))
	mesh.surface_set_material(1, cloth_mat)
	return mesh


static func _tinted_material(
	plain: Mesh, cloth_index: PackedInt32Array, role: StaffMember.Role
) -> ShaderMaterial:
	if _uniform_mats.has(role):
		return _uniform_mats[role]
	var spec: Array = UNIFORM_TINTS[role]
	var hue := float(spec[0])
	var sat := float(spec[1])
	var value_min := float(spec[2])
	var tint_dark := bool(spec[3])
	var base := plain.surface_get_material(0) as ShaderMaterial
	var made := base.duplicate() as ShaderMaterial
	var atlas := (base.get_shader_parameter("albedo_texture") as Texture2D).get_image()
	if atlas != null:
		atlas = atlas.duplicate() as Image
		if atlas.is_compressed():
			atlas.decompress()
		if atlas.has_mipmaps():
			atlas.clear_mipmaps()
		var width := atlas.get_width()
		var height := atlas.get_height()
		var uvs: PackedVector2Array = plain.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var texels := _cloth_texels(uvs, cloth_index, width, height)
		var dark := PassengerLooks.dark_cells(atlas, texels)
		var cols := width / PassengerLooks.SWATCH_PX.x
		for t in texels:
			var x := t % width
			var y := t / width
			var is_dark: bool = dark.get(
				(y / PassengerLooks.SWATCH_PX.y) * cols + x / PassengerLooks.SWATCH_PX.x, false
			)
			if is_dark == tint_dark:
				var c := atlas.get_pixel(x, y)
				var v := value_min + (1.0 - value_min) * c.v
				atlas.set_pixel(x, y, Color.from_hsv(hue, sat, v, c.a))
		atlas.generate_mipmaps()
		made.set_shader_parameter("albedo_texture", ImageTexture.create_from_image(atlas))
	_uniform_mats[role] = made
	return made


static func _cloth_texels(
	uvs: PackedVector2Array, index: PackedInt32Array, width: int, height: int
) -> PackedInt32Array:
	var mark := {}
	var margin := PassengerLooks.TEXEL_MARGIN
	for t in range(0, index.size(), 3):
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for k in 3:
			var at := uvs[index[t + k]] * Vector2(width, height)
			lo = lo.min(at)
			hi = hi.max(at)
		var x1 := mini(int(hi.x) + margin, width - 1)
		var y1 := mini(int(hi.y) + margin, height - 1)
		for y in range(maxi(int(lo.y) - margin, 0), y1 + 1):
			for x in range(maxi(int(lo.x) - margin, 0), x1 + 1):
				mark[y * width + x] = true
	var out := PackedInt32Array(mark.keys())
	out.sort()
	return out


func _release(id: int) -> void:
	var node: Node3D = _nodes[id]
	node.visible = false
	(node.get_node("AnimationPlayer") as AnimationPlayer).stop()
	var fade := node.get_meta(&"crossfade", null) as ClipCrossfade
	if fade != null:
		fade.stop()
		fade.drawn = false
	node.set_meta(&"clip", "")
	StaffStationPose.pose(node, StaffStationPose.Mode.NONE, 0.0, 0.0, Vector2.ZERO, 0)
	StaffArchTuck.pose(node, 0.0)
	StaffHandProps.hide_all(node)
	StaffChatBubbles.hide(node)
	_pool[node.get_meta(&"role")].append(node)
	_nodes.erase(id)
	_prev.erase(id)
	_cur.erase(id)
	_prev_lift.erase(id)
	_cur_lift.erase(id)
	_prev_yaw.erase(id)
	_cur_yaw.erase(id)
	_tucks.erase(id)
	_poses.erase(id)
	_ramp_idle_slots.erase(id)
	_ramp_state.erase(id)
	_ramp_approach.erase(id)
	_break_views.erase(id)
	_chat_state.erase(id)
	_cheer_until.erase(id)
	_rush_state.erase(id)
	_served_once.erase(id)
	_last_pose_key.erase(id)
	_scanner_sidestep.erase(id)
	_pending_clips.erase(id)
	_pending_fresh.erase(id)
	_pending_ramp_fidget.erase(id)
	_pending_scanner_flags.erase(id)
	_cs_dirty = true
	if selected_id == id:
		selected_id = 0


func _assign_ramp_idle_slot(id: int) -> int:
	if _ramp_idle_slots.has(id):
		return int(_ramp_idle_slots[id])
	var used := {}
	for existing_slot: int in _ramp_idle_slots.values():
		used[existing_slot] = true
	var slot := 0
	while used.has(slot):
		slot += 1
	_ramp_idle_slots[id] = slot
	return slot


func _peek_ramp_idle_slot(id: int) -> int:
	if _ramp_idle_slots.has(id):
		return int(_ramp_idle_slots[id])
	if staff == null:
		return 0
	var used := {}
	for existing_slot: int in _ramp_idle_slots.values():
		used[existing_slot] = true
	var slot := 0
	for mid in staff.member_ids():
		var m := staff.get_member(mid)
		if m == null or m.role != StaffMember.Role.RAMP or m.ramp_job != StaffMember.RampJob.NONE:
			continue
		if m.state == StaffMember.State.OFF_SHIFT or _ramp_idle_slots.has(mid):
			continue
		while used.has(slot):
			slot += 1
		if mid == id:
			return slot
		used[slot] = true
	return 0


func driver_world_position(staff_id: int) -> Vector3:
	if _cur.has(staff_id):
		return _cur[staff_id] as Vector3
	if staff == null:
		return Vector3.INF
	var m := staff.get_member(staff_id)
	if (
		m == null
		or m.role != StaffMember.Role.RAMP
		or m.state == StaffMember.State.OFF_SHIFT
		or m.state == StaffMember.State.LEAVING_SHIFT
		or m.state == StaffMember.State.WALKING_OUT
	):
		return Vector3.INF
	if m.ramp_job == StaffMember.RampJob.NONE:
		var grid := _grid()
		var fl := _flights()
		if not (grid is SiteGrid) and (fl == null or not fl.stand_source.is_valid()):
			return Vector3.INF
		var loop := _cached_ramp_loop()
		var slot_idx := _peek_ramp_idle_slot(staff_id)
		var pose := RampPatrol.sample(loop, _tick(), slot_idx, grid)
		return pose.get("pos", Vector3.INF) as Vector3
	return Vector3.INF


func _register_driver_position_source() -> void:
	if staff == null or staff.ramp_dispatch == null:
		return
	if not staff.ramp_dispatch.driver_position_source.is_valid():
		staff.ramp_dispatch.driver_position_source = Callable(self, &"driver_world_position")


func _unregister_driver_position_source() -> void:
	if staff == null or not is_instance_valid(staff.ramp_dispatch):
		return
	if staff.ramp_dispatch.driver_position_source == Callable(self, &"driver_world_position"):
		staff.ramp_dispatch.driver_position_source = Callable()


## Sim time now, between ticks: the tick and the clock's alpha.
func _now() -> float:
	return clock.tick + clock.alpha if clock != null else 0.0


func _tick() -> float:
	return float(clock.tick) if clock != null else 0.0


## `moved` is the step drawn between the two recorded positions; a walker faces
## it, or its next path cell when it was just placed (no step to draw yet).
func _pose(node: Node3D, m: StaffMember, moved: Vector3, flush_visuals: bool = true) -> void:
	var clip := "idle"
	var base := 1.0
	if m.state == StaffMember.State.ON_DUTY and m.role == StaffMember.Role.CLEANER:
		clip = "idle"
		var target := (
			CleanerJobs.bag_cell(staff, m)
			if m.bag_carry != StaffMember.BagCarry.NONE
			else CleanerJobs.job_cell(staff, m)
		)
		var ahead := target - m.at
		if ahead != Vector2i.ZERO and target != StaffMember.NO_CELL:
			node.rotation.y = atan2(ahead.x, ahead.y)
		elif moved.length() > 0.001:
			node.rotation.y = atan2(moved.x, moved.z)
	elif m.state == StaffMember.State.ON_DUTY:
		node.rotation.y = post_yaw(m.station, m.slot)
	elif m.is_moving():
		clip = "walk"
		base = (PassengerSim.WALK_MM * SimClock.TICK_RATE / 1000.0) / CLIP_WALK_MPS[m.role]
		if moved.length() > 0.001:
			node.rotation.y = atan2(moved.x, moved.z)
		else:
			var ahead := m.path[m.path_index + 1] - m.at
			node.rotation.y = atan2(ahead.x, ahead.y)
	if flush_visuals:
		_play_clip(node, clip, base)
	else:
		_pending_clips[m.id] = {"kind": "clip", "clip": clip, "base": base}


func _play_clip(node: Node3D, clip: String, base: float, begin_at := NAN) -> void:
	node.set_meta(&"base_speed", base)
	var was := String(node.get_meta(&"clip", ""))
	if was != clip:
		var fade := node.get_meta(&"crossfade", null) as ClipCrossfade
		if fade != null:
			if fade.get_index() != 0:
				fade.get_parent().move_child(fade, 0)
			if was != "":
				fade.begin(_tick() if is_nan(begin_at) else begin_at)
			else:
				fade.stop()
		node.set_meta(&"clip", clip)
		var player := node.get_node("AnimationPlayer") as AnimationPlayer
		player.play(clip)
		player.seek(0.0, true)


func _baggage() -> BaggageSim:
	if baggage != null:
		return baggage
	if staff != null and staff.ramp_dispatch != null:
		return staff.ramp_dispatch.baggage
	return null


func _flights() -> FlightSim:
	if flights != null:
		return flights
	if staff != null and staff.ramp_dispatch != null:
		return staff.ramp_dispatch.flights
	return null


func _grid() -> BuildGrid:
	return staff.sim.grid if staff != null and staff.sim != null else null


func _live_tug_transform(flight_id: String) -> Transform3D:
	if plane_fleet == null or flight_id == "":
		return Transform3D.IDENTITY
	for view in plane_fleet.views:
		if view.flight_id == flight_id and view.tug_visible():
			return view.tug_global_transform()
	return Transform3D.IDENTITY


func carried_bag_colors_of(id: int) -> Array[int]:
	var m := staff.get_member(id) if staff != null else null
	return _ramp_bag_colors(m)


func _ramp_bag_colors(m: StaffMember) -> Array[int]:
	var out: Array[int] = []
	if m == null or m.role != StaffMember.Role.RAMP or m.ramp_job != StaffMember.RampJob.SHUTTLE:
		return out
	var bag_sim := _baggage()
	var shuttle := bag_sim.get_shuttle(m.ramp_shuttle_id) if bag_sim != null else null
	if shuttle == null:
		return out
	if (
		shuttle.phase != BaggageShuttle.Phase.TRANSFER_OUT
		and shuttle.phase != BaggageShuttle.Phase.TRANSFER_IN
	):
		return out
	for bid in shuttle.carried_bag_ids:
		var bag := bag_sim.get_bag(bid)
		out.append(bag.color if bag != null else 0)
	return out


func _ramp_pose(m: StaffMember, snap := false) -> Dictionary:
	if m.ramp_job == StaffMember.RampJob.SHUTTLE:
		return _shuttle_pose(m, snap)
	_ramp_approach.erase(m.id)
	if m.ramp_job == StaffMember.RampJob.PUSHBACK:
		return _pushback_pose(m)
	if m.ramp_job == StaffMember.RampJob.MARSHAL:
		return _marshal_pose(m)
	return {}


func _idle_ramp_patrol_pose(
	id: int, slot_idx: int, ramp_loop: Dictionary, tick_now: float, snap: bool
) -> Dictionary:
	var grid := _grid()
	var patrol := RampPatrol.sample(ramp_loop, tick_now, slot_idx, grid)
	var prev_st: Dictionary = _ramp_state.get(id, {})
	var rolled_back := prev_st.is_empty() or int(prev_st.get("tick", int(tick_now))) > int(tick_now)
	var returning_from_job := (
		not snap
		and not rolled_back
		and (bool(prev_st.get("was_busy", false)) or bool(prev_st.get("returning", false)))
		and _cur.has(id)
	)
	if returning_from_job:
		var from_pos := _cur[id] as Vector3
		var step_m := RampPatrol.PATROL_WALK_MPS / float(SimClock.TICK_RATE)
		var path: Array = prev_st.get("path", [])
		var idx := int(prev_st.get("idx", 1))
		if (
			bool(prev_st.get("was_busy", false))
			or (bool(prev_st.get("returning", false)) and path.is_empty())
		):
			var cell := grid.world_to_cell(from_pos) if grid != null else Vector2i.ZERO
			var patrol_cell := grid.world_to_cell(patrol["pos"]) if grid != null else Vector2i.ZERO
			var rv := grid.route_version() if grid != null else -1
			var cached_fail := (
				not bool(prev_st.get("was_busy", false))
				and int(prev_st.get("fail_rv", -999)) == rv
				and Vector2i(prev_st.get("fail_cell", StaffMember.NO_CELL)) == cell
				and Vector2i(prev_st.get("fail_target", StaffMember.NO_CELL)) == patrol_cell
				and String(prev_st.get("fail_loop", "")) == _ramp_loop_key
			)
			if cached_fail:
				_ramp_state[id] = {
					"was_busy": false,
					"returning": true,
					"path": [],
					"idx": 1,
					"tick": int(tick_now),
					"fail_rv": rv,
					"fail_cell": cell,
					"fail_target": patrol_cell,
					"fail_loop": _ramp_loop_key,
				}
				return _idle_hold_pose(id, from_pos, patrol["yaw"])
			var plan := _plan_ramp_return(from_pos, patrol["pos"], ramp_loop, tick_now, slot_idx)
			if not bool(plan["ok"]):
				var is_indoor := grid != null and (grid.is_indoor(cell) or grid.room_at(cell) != 0)
				var blocked := (
					is_indoor
					or BaggageShuttle.segment_hits_wall(grid, from_pos, patrol["pos"], false)
				)
				if blocked:
					_ramp_state[id] = {
						"was_busy": false,
						"returning": true,
						"path": [],
						"idx": 1,
						"tick": int(tick_now),
						"fail_rv": rv,
						"fail_cell": cell,
						"fail_target": patrol_cell,
						"fail_loop": _ramp_loop_key,
					}
					return _idle_hold_pose(id, from_pos, patrol["yaw"])
				_ramp_state[id] = {"was_busy": false, "returning": false, "tick": int(tick_now)}
				return patrol
			path = plan["points"]
			idx = 1
		var step := _step_return_path(from_pos, path, idx, step_m, grid)
		if not step.is_empty():
			if BaggageShuttle.segment_hits_wall(grid, from_pos, step["pose"]["pos"], false):
				var fail_cell := grid.world_to_cell(from_pos) if grid != null else Vector2i.ZERO
				var fail_target := (
					grid.world_to_cell(patrol["pos"]) if grid != null else Vector2i.ZERO
				)
				var fail_rv := grid.route_version() if grid != null else -1
				_ramp_state[id] = {
					"was_busy": false,
					"returning": true,
					"path": [],
					"idx": 1,
					"tick": int(tick_now),
					"fail_rv": fail_rv,
					"fail_cell": fail_cell,
					"fail_target": fail_target,
					"fail_loop": _ramp_loop_key,
				}
				return _idle_hold_pose(id, from_pos, patrol["yaw"])
			_ramp_state[id] = {
				"was_busy": false,
				"returning": true,
				"path": path,
				"idx": int(step["idx"]),
				"tick": int(tick_now),
			}
			return step["pose"]
	_ramp_state[id] = {"was_busy": false, "returning": false, "tick": int(tick_now)}
	return patrol


func _plan_ramp_return(
	from_pos: Vector3,
	patrol_pos: Vector3,
	ramp_loop: Dictionary,
	tick_now: float,
	slot_idx: int,
) -> Dictionary:
	ramp_plan_calls += 1
	var grid := _grid()
	var fl := _flights()
	var prefix: Array[Vector3] = []
	var apron_start := from_pos
	if (
		grid != null
		and (
			grid.is_indoor(grid.world_to_cell(from_pos))
			or grid.room_at(grid.world_to_cell(from_pos)) != 0
		)
	):
		prefix = BaggageShuttle.exit_path_to_apron(grid, from_pos)
		if prefix.is_empty():
			return {"ok": false, "points": [] as Array[Vector3]}
		apron_start = prefix[prefix.size() - 1]
	var plan0 := RampPatrol.plan_return_path(apron_start, patrol_pos, fl, grid)
	if not bool(plan0["ok"]):
		var apron_route := BaggageShuttle.plan_route(grid, apron_start, patrol_pos)
		if apron_route.size() >= 2:
			return {"ok": true, "points": _combine_paths(prefix, apron_route)}
		return plan0
	var pts: Array[Vector3] = _combine_paths(prefix, plan0["points"])
	var dist_m := BaggageShuttle.route_length(pts)
	var step_m := RampPatrol.PATROL_WALK_MPS / float(SimClock.TICK_RATE)
	var est_ticks := roundi(dist_m / step_m)
	if est_ticks > 1:
		var arr_pose := RampPatrol.sample(ramp_loop, tick_now + float(est_ticks), slot_idx, grid)
		if grid == null or grid.world_to_cell(arr_pose["pos"]) != grid.world_to_cell(patrol_pos):
			var plan_arr := RampPatrol.plan_return_path(apron_start, arr_pose["pos"], fl, grid)
			if bool(plan_arr["ok"]):
				pts = _combine_paths(prefix, plan_arr["points"])
	return {"ok": true, "points": pts}


static func _combine_paths(prefix: Array[Vector3], tail: Array) -> Array[Vector3]:
	if prefix.is_empty():
		var out: Array[Vector3] = []
		for p: Vector3 in tail:
			out.append(p)
		return out
	var out: Array[Vector3] = prefix.duplicate()
	for i in range(1, tail.size()):
		out.append(tail[i] as Vector3)
	return out


func _step_return_path(
	from_pos: Vector3, path: Array, idx: int, step_m: float, grid: BuildGrid
) -> Dictionary:
	var flat_from := Vector2(from_pos.x, from_pos.z)
	var cur_idx := idx
	while cur_idx < path.size():
		var wp := path[cur_idx] as Vector3
		var wp2 := Vector2(wp.x, wp.z)
		var dist := flat_from.distance_to(wp2)
		if dist <= 1e-4:
			cur_idx += 1
			continue
		var dir := wp2 - flat_from
		var next_2d := wp2 if dist <= step_m else flat_from.move_toward(wp2, step_m)
		var next_idx := cur_idx + 1 if dist <= step_m else cur_idx
		var next_pos := Vector3(
			next_2d.x,
			BaggageShuttle.ground_y(grid, Vector3(next_2d.x, 0.0, next_2d.y)),
			next_2d.y,
		)
		return {
			"idx": next_idx,
			"pose":
			{
				"pos": next_pos,
				"yaw": atan2(dir.x, dir.y),
				"clip": "walk",
				"speed": RampPatrol.PATROL_WALK_MPS / CLIP_WALK_MPS[StaffMember.Role.RAMP],
				"can_fidget": false,
			},
		}
	return {}


func _cached_ramp_loop() -> Dictionary:
	var fl := _flights()
	var grid := _grid()
	var frame := Engine.get_process_frames()
	var rv := grid.route_version() if grid != null else -1
	var grid_sig := [
		grid.get_instance_id() if grid != null else 0,
		rv,
		grid.enclosure_version() if grid != null else -1,
		staff.sim.layout.exits.duplicate() if staff != null and staff.sim != null else [],
	]
	if grid_sig != _ramp_loop_cache_grid_sig:
		_ramp_loop_cache.clear()
		_ramp_loop_cache_order.clear()
		_ramp_loop_cache_grid_sig = grid_sig
	var fast_key := [
		fl.get_instance_id() if fl != null else 0,
		int(fl._revision) if fl != null else 0,
		rv,
		staff.sim.env_revision if staff != null and staff.sim != null else -1,
	]
	if not _ramp_loop.is_empty() and frame == _ramp_loop_frame and fast_key == _ramp_loop_fast_key:
		return _ramp_loop
	var use_fl: FlightSim = fl
	var key := ""
	if fl != null:
		if fl.stand_source.is_valid() or fl.remote_ground_source.is_valid():
			key = str(fl.stand_grounds())
		elif grid != null and not (grid is SiteGrid):
			use_fl = null
			key = "fallback:%s" % str(grid.flood_area())
		else:
			var fids := fl.flight_ids()
			if not fids.is_empty():
				key = str(fl.flight_stand(fids[0]))
	if _ramp_loop.is_empty() or key != _ramp_loop_key:
		_ramp_loop_key = key
		if _ramp_loop_cache.has(key) and not (_ramp_loop_cache[key] as Dictionary).is_empty():
			_ramp_loop_cache_order.erase(key)
			_ramp_loop_cache_order.append(key)
			_ramp_loop = (_ramp_loop_cache[key] as Dictionary).duplicate()
		else:
			var built := RampPatrol.build_loop(use_fl, grid, staff)
			if _ramp_loop_cache_order.size() >= RAMP_LOOP_CACHE_MAX:
				var oldest: Variant = _ramp_loop_cache_order.pop_front()
				_ramp_loop_cache.erase(oldest)
			_ramp_loop_cache[key] = built
			_ramp_loop_cache_order.append(key)
			_ramp_loop = built.duplicate()
	_ramp_loop_fast_key = fast_key
	_ramp_loop_frame = frame
	return _ramp_loop


func _idle_hold_pose(id: int, pos: Vector3, fallback_yaw: float) -> Dictionary:
	return {
		"pos": pos,
		"yaw": float(_cur_yaw.get(id, fallback_yaw)),
		"clip": "idle",
		"speed": 1.0,
		"can_fidget": true,
	}


func _set_ramp_tracking(id: int, shuttle: BaggageShuttle) -> void:
	_ramp_approach[id] = {"shuttle_id": shuttle.id, "phase": shuttle.phase, "active": false}


func _push_attach_pose(
	id: int,
	cur_pos: Vector3,
	target_pose: Dictionary,
	shuttle: BaggageShuttle,
	grid: BuildGrid,
	max_catchup_m: float
) -> Dictionary:
	var target_pos: Vector3 = target_pose["pos"]
	if cur_pos.distance_to(target_pos) <= max_catchup_m:
		_set_ramp_tracking(id, shuttle)
		return target_pose
	_ramp_approach[id] = {
		"shuttle_id": shuttle.id,
		"phase": shuttle.phase,
		"path": [],
		"idx": 1,
		"active": true,
	}
	var next_pos := cur_pos.move_toward(target_pos, max_catchup_m)
	var bag_sim := _baggage()
	var cur_tick := bag_sim.tick if bag_sim != null else int(_tick())
	var cart_xf := shuttle.pose_at(cur_tick, grid)
	var cleared := _clamp_clear_of_cart(next_pos, cart_xf, 0.38)
	if cleared != next_pos and not BaggageShuttle.segment_hits_wall(grid, cur_pos, cleared, false):
		if cleared.distance_to(cur_pos) <= 0.95:
			next_pos = cleared
		else:
			var step_cleared := _clamp_clear_of_cart(
				cur_pos.move_toward(cleared, max_catchup_m), cart_xf, 0.38
			)
			if not BaggageShuttle.segment_hits_wall(grid, cur_pos, step_cleared, false):
				next_pos = step_cleared
	next_pos.y = BaggageShuttle.ground_y(grid, next_pos)
	var dir := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z)
	var yaw := atan2(dir.x, dir.y) if dir.length_squared() > 1e-5 else float(target_pose["yaw"])
	return {
		"pos": next_pos,
		"yaw": yaw,
		"clip": "walk",
		"speed":
		clampf(
			(dir.length() * SimClock.TICK_RATE) / CLIP_WALK_MPS[StaffMember.Role.RAMP], 0.8, 2.5
		),
	}


static func _clamp_clear_of_cart(
	pos: Vector3, cart_xf: Transform3D, clearance_m := 0.38
) -> Vector3:
	var lc := cart_xf.affine_inverse() * pos
	var ex := BaggageShuttle.CART_HALF_WIDTH_M + clearance_m
	var ez := BaggageShuttle.CART_HALF_LENGTH_M + clearance_m
	if absf(lc.x) >= ex - 0.01 or absf(lc.z) >= ez - 0.01:
		return pos
	var push_x := ex - absf(lc.x)
	var push_z := ez - absf(lc.z)
	if push_x <= push_z:
		lc.x = ex if lc.x >= 0.0 else -ex
	else:
		lc.z = ez if lc.z >= 0.0 else -ez
	return cart_xf * Vector3(lc.x, 0.0, lc.z)


func _shuttle_pose(m: StaffMember, snap := false) -> Dictionary:
	var bag_sim := _baggage()
	var shuttle := bag_sim.get_shuttle(m.ramp_shuttle_id) if bag_sim != null else null
	if shuttle == null:
		_ramp_approach.erase(m.id)
		return {}
	var is_entry := shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM
	var is_wait_approach := (
		shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
		and bag_sim.tick < shuttle.next_load_tick
	)
	var pose_tick := shuttle.transfer_start_tick if is_entry and not snap else bag_sim.tick
	var target_pose := shuttle.agent_pose_at(pose_tick, bag_sim.grid, bag_sim)
	if snap or not _cur.has(m.id) or bag_sim.grid == null:
		_set_ramp_tracking(m.id, shuttle)
		return target_pose
	var cur_pos: Vector3 = _cur[m.id]
	var target_pos: Vector3 = target_pose["pos"]
	if (is_entry or is_wait_approach) and cur_pos.distance_to(target_pos) <= 0.05:
		target_pose["clip"] = "idle"
		target_pose["speed"] = 1.0
	var step_m := BaggageShuttle.RAMP_WALK_MPS / float(SimClock.TICK_RATE)
	var cur_indoor := bag_sim.grid.is_indoor(bag_sim.grid.world_to_cell(cur_pos))
	var target_indoor := bag_sim.grid.is_indoor(bag_sim.grid.world_to_cell(target_pos))
	var hits_wall := BaggageShuttle.segment_hits_wall(bag_sim.grid, cur_pos, target_pos, false)
	var app: Dictionary = _ramp_approach.get(m.id, {})
	var same_shuttle := int(app.get("shuttle_id", 0)) == shuttle.id
	var tracking := same_shuttle and not bool(app.get("active", false))
	var push_phase := (
		shuttle.phase == BaggageShuttle.Phase.OUTBOUND
		or shuttle.phase == BaggageShuttle.Phase.UNLOADING
		or shuttle.phase == BaggageShuttle.Phase.RETURNING
	)
	var prev_phase := int(app.get("phase", -1))
	var same_phase := prev_phase == shuttle.phase
	var unloading_to_returning := (
		prev_phase == BaggageShuttle.Phase.UNLOADING
		and shuttle.phase == BaggageShuttle.Phase.RETURNING
	)
	var max_track := 3.5 if shuttle.phase == BaggageShuttle.Phase.OUTBOUND else 0.95
	if (
		push_phase
		and not hits_wall
		and tracking
		and (same_phase or unloading_to_returning)
		and cur_pos.distance_to(target_pos) <= max_track
	):
		_set_ramp_tracking(m.id, shuttle)
		return target_pose
	var ready_to_push := (
		push_phase
		and not hits_wall
		and cur_pos.distance_to(target_pos) <= 3.5
		and (cur_indoor or (same_shuttle and push_phase))
	)
	if ready_to_push:
		var catchup_m := (
			0.95 if same_phase and shuttle.phase == BaggageShuttle.Phase.RETURNING else 0.65
		)
		return _push_attach_pose(m.id, cur_pos, target_pose, shuttle, bag_sim.grid, catchup_m)
	var in_room_transfer := (
		(
			shuttle.phase == BaggageShuttle.Phase.TRANSFER_OUT
			or shuttle.phase == BaggageShuttle.Phase.TRANSFER_IN
		)
		and cur_indoor
		and target_indoor
		and not hits_wall
	)
	var start_approach := (
		bool(app.get("active", false))
		or cur_indoor != target_indoor
		or hits_wall
		or (
			not tracking and not in_room_transfer and cur_pos.distance_to(target_pos) > step_m * 2.0
		)
	)
	if not start_approach:
		_set_ramp_tracking(m.id, shuttle)
		return target_pose
	var res := _advance_shuttle_approach(
		m.id,
		cur_pos,
		target_pos,
		target_pose,
		cur_indoor,
		target_indoor,
		hits_wall,
		step_m,
		shuttle,
		bag_sim.grid
	)
	if shuttle.phase != BaggageShuttle.Phase.TO_BAG_ROOM and not res.is_empty():
		var cart_xf := shuttle.pose_at(bag_sim.tick, bag_sim.grid)
		var res_pos: Vector3 = res["pos"]
		var cleared := _clamp_clear_of_cart(res_pos, cart_xf, 0.38)
		if (
			cleared != res_pos
			and cleared.distance_to(cur_pos) <= 0.95
			and not BaggageShuttle.segment_hits_wall(bag_sim.grid, cur_pos, cleared, false)
		):
			cleared.y = BaggageShuttle.ground_y(bag_sim.grid, cleared)
			res["pos"] = cleared
	return res


static func _remaining_path_length(cur_pos: Vector3, path: Array, idx: int) -> float:
	if path.is_empty() or idx >= path.size():
		return 0.0
	var p_idx := path[idx] as Vector3
	var total := Vector2(p_idx.x - cur_pos.x, p_idx.z - cur_pos.z).length()
	for i in range(idx + 1, path.size()):
		var a := path[i - 1] as Vector3
		var b := path[i] as Vector3
		total += Vector2(b.x - a.x, b.z - a.z).length()
	return total


func _advance_shuttle_approach(
	id: int,
	cur_pos: Vector3,
	target_pos: Vector3,
	target_pose: Dictionary,
	cur_indoor: bool,
	target_indoor: bool,
	hits_wall: bool,
	step_m: float,
	shuttle: BaggageShuttle,
	grid: BuildGrid,
) -> Dictionary:
	var bag_sim := _baggage()
	var cur_tick := bag_sim.tick if bag_sim != null else int(_tick())
	var app: Dictionary = _ramp_approach.get(id, {})
	var prev_path: Array = app.get("path", [])
	var drift := (
		(prev_path[prev_path.size() - 1] as Vector3).distance_to(target_pos)
		if not prev_path.is_empty()
		else 0.0
	)
	var dist_thresh := 1.0 if cur_pos.distance_to(target_pos) <= 4.0 else 3.0
	var target_moved := not target_indoor and not prev_path.is_empty() and drift > dist_thresh
	var need_replan := (
		not bool(app.get("active", false))
		or int(app.get("shuttle_id", 0)) != shuttle.id
		or int(app.get("phase", -1)) != shuttle.phase
		or prev_path.is_empty()
		or target_moved
	)
	var replanned := false
	if need_replan:
		if (
			cur_indoor == target_indoor
			and not hits_wall
			and cur_pos.distance_to(target_pos) <= step_m * 2.0
		):
			_set_ramp_tracking(id, shuttle)
			return target_pose
		var rv := grid.route_version() if grid != null else -1
		var from_cell := grid.world_to_cell(cur_pos) if grid != null else Vector2i.ZERO
		var target_cell := grid.world_to_cell(target_pos) if grid != null else Vector2i.ZERO
		var fail_key := [
			rv,
			from_cell,
			target_cell,
			hits_wall,
			shuttle.id,
			shuttle.phase,
			shuttle.bay_door_id,
		]
		var path: Array[Vector3] = []
		if app.get("fail_key", []) != fail_key:
			path = _build_shuttle_approach(cur_pos, shuttle, target_pos, grid)
			replanned = true
		if path.size() < 2:
			return _hold_or_target(
				id,
				cur_pos,
				target_pose,
				cur_indoor != target_indoor or hits_wall,
				shuttle,
				fail_key,
			)
		app = {
			"shuttle_id": shuttle.id,
			"phase": shuttle.phase,
			"path": path,
			"idx": 1,
			"active": true,
		}
	var move_step := step_m
	var entry_due := (
		shuttle.transfer_start_tick
		if shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM
		else (shuttle.next_load_tick if shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT else -1)
	)
	if entry_due > cur_tick:
		var rem_dist := _remaining_path_length(cur_pos, app["path"], int(app["idx"]))
		var rem_ticks := maxi(1, entry_due - cur_tick)
		move_step = maxf(step_m, rem_dist / float(rem_ticks))
	var step := _step_return_path(cur_pos, app["path"], int(app["idx"]), move_step, grid)
	if step.is_empty():
		var snap_m := minf(maxf(move_step, 0.25), 0.85)
		if cur_indoor == target_indoor and not hits_wall:
			var dist := cur_pos.distance_to(target_pos)
			if dist <= snap_m:
				_set_ramp_tracking(id, shuttle)
				return target_pose
			if dist <= maxf(move_step * 2.5, 0.5):
				var next_pos := cur_pos.move_toward(target_pos, snap_m)
				next_pos.y = BaggageShuttle.ground_y(grid, next_pos)
				var dir := Vector2(next_pos.x - cur_pos.x, next_pos.z - cur_pos.z)
				var yaw := (
					atan2(dir.x, dir.y)
					if dir.length_squared() > 1e-5
					else float(target_pose["yaw"])
				)
				return {
					"pos": next_pos,
					"yaw": yaw,
					"clip": "walk",
					"speed":
					clampf(
						(dir.length() * SimClock.TICK_RATE) / CLIP_WALK_MPS[StaffMember.Role.RAMP],
						0.8,
						2.5
					),
				}
		var next_path: Array[Vector3] = (
			[] as Array[Vector3]
			if replanned
			else _build_shuttle_approach(cur_pos, shuttle, target_pos, grid)
		)
		if entry_due > cur_tick and next_path.size() >= 2:
			var next_rem := _remaining_path_length(cur_pos, next_path, 1)
			var next_ticks := maxi(1, entry_due - cur_tick)
			move_step = maxf(step_m, next_rem / float(next_ticks))
		step = (
			_step_return_path(cur_pos, next_path, 1, move_step, grid)
			if next_path.size() >= 2
			else {}
		)
		if step.is_empty():
			var rv := grid.route_version() if grid != null else -1
			var from_cell := grid.world_to_cell(cur_pos) if grid != null else Vector2i.ZERO
			var target_cell := grid.world_to_cell(target_pos) if grid != null else Vector2i.ZERO
			var fail_key := [
				rv,
				from_cell,
				target_cell,
				hits_wall,
				shuttle.id,
				shuttle.phase,
				shuttle.bay_door_id,
			]
			return _hold_or_target(
				id,
				cur_pos,
				target_pose,
				cur_indoor != target_indoor or hits_wall,
				shuttle,
				fail_key,
			)
		app = {
			"shuttle_id": shuttle.id,
			"phase": shuttle.phase,
			"path": next_path,
			"idx": 1,
			"active": true,
		}
	app["idx"] = int(step["idx"])
	_ramp_approach[id] = app
	var pose: Dictionary = step["pose"]
	pose["speed"] = clampf(
		(move_step * SimClock.TICK_RATE) / CLIP_WALK_MPS[StaffMember.Role.RAMP], 0.8, 2.5
	)
	return pose


func _hold_or_target(
	id: int,
	cur_pos: Vector3,
	target_pose: Dictionary,
	blocked: bool,
	shuttle: BaggageShuttle,
	fail_key: Array = [],
) -> Dictionary:
	if blocked:
		_ramp_approach[id] = {
			"shuttle_id": shuttle.id,
			"phase": shuttle.phase,
			"path": [],
			"idx": 1,
			"active": true,
			"fail_key": fail_key,
		}
		return _idle_hold_pose(id, cur_pos, float(target_pose.get("yaw", 0.0)))
	_set_ramp_tracking(id, shuttle)
	return target_pose


func _apron_approach_path(from_pos: Vector3, dest_pos: Vector3, grid: BuildGrid) -> Array[Vector3]:
	var apron_plan := RampPatrol.plan_return_path(from_pos, dest_pos, _flights(), grid)
	if bool(apron_plan["ok"]):
		return _combine_paths([], apron_plan["points"])
	var wall_clear := BaggageShuttle.plan_route(grid, from_pos, dest_pos)
	if wall_clear.size() >= 2:
		return wall_clear
	if not BaggageShuttle.segment_hits_wall(grid, from_pos, dest_pos, false):
		return [from_pos, dest_pos]
	return []


func _build_shuttle_approach(
	from_pos: Vector3, shuttle: BaggageShuttle, target_pos: Vector3, grid: BuildGrid
) -> Array[Vector3]:
	ramp_plan_calls += 1
	var from_indoor := grid.is_indoor(grid.world_to_cell(from_pos))
	var target_indoor := grid.is_indoor(grid.world_to_cell(target_pos))
	var out: Array[Vector3] = []
	if from_indoor and not target_indoor:
		var exit_pts := BaggageShuttle.exit_path_to_apron(grid, from_pos)
		if not exit_pts.is_empty():
			var tail := _apron_approach_path(exit_pts[exit_pts.size() - 1], target_pos, grid)
			if tail.size() >= 2:
				out = _combine_paths(exit_pts, tail)
	elif not from_indoor and target_indoor:
		var entry := (
			BaggageShuttle.entry_path_from_apron(grid, shuttle.bay_door_id, target_pos)
			if shuttle.bay_door_id > 0
			else ([] as Array[Vector3])
		)
		if not entry.is_empty():
			var apron := _apron_approach_path(from_pos, entry[0], grid)
			if apron.size() >= 2 or from_pos.distance_to(entry[0]) <= 0.25:
				out = _combine_paths(apron, entry)
		elif shuttle.bay_outside_world != Vector3.ZERO:
			var apron_fb := _apron_approach_path(from_pos, shuttle.bay_outside_world, grid)
			if apron_fb.size() >= 2 or from_pos.distance_to(shuttle.bay_outside_world) <= 0.25:
				for pt in [shuttle.bay_door_world, shuttle.bay_inside_world]:
					if pt != Vector3.ZERO:
						apron_fb.append(pt)
				apron_fb.append(target_pos)
				out = apron_fb
	elif not from_indoor and not target_indoor:
		out = _apron_approach_path(from_pos, target_pos, grid)
	elif not BaggageShuttle.segment_hits_wall(grid, from_pos, target_pos, false):
		out = [from_pos, target_pos]
	else:
		out = BaggageShuttle.plan_route(grid, from_pos, target_pos)
	return out


func _pushback_pose(m: StaffMember) -> Dictionary:
	var flight_sim := _flights()
	var state := flight_sim.state_of(m.ramp_flight_id) if flight_sim != null else -1
	var clip := "idle" if state == FlightSim.State.DOORS_CLOSED else "walk"
	var tug_xform := _live_tug_transform(m.ramp_flight_id)
	if tug_xform != Transform3D.IDENTITY:
		var live_pos := tug_xform * PUSHBACK_TUG_OFFSET
		live_pos.y = BaggageShuttle.ground_y(_grid(), live_pos)
		var fwd := tug_xform.basis.z.slide(Vector3.UP)
		var live_yaw := atan2(fwd.x, fwd.z) if fwd.length() > 0.001 else 0.0
		return {"pos": live_pos, "yaw": live_yaw, "clip": clip, "speed": 1.0}
	if flight_sim == null:
		return {}
	var stand := flight_sim.flight_stand(m.ramp_flight_id)
	if stand.is_empty():
		return {}
	var model := PlaneClasses.flight_model(flight_sim, m.ramp_flight_id)
	var twin := StandPlacement.north_twin(stand)
	var stand_pt := StandPlacement.stand_point(twin)
	var nose_z := (
		stand_pt.z + float(PlaneModels.PLANES.get(model, {}).get("nose", StandPlacement.NOSE_M))
	)
	var pos := StandPlacement.to_world(
		stand, Vector3(stand_pt.x, 0.0, nose_z) + PUSHBACK_TUG_OFFSET
	)
	pos.y = BaggageShuttle.ground_y(_grid(), pos)
	return {
		"pos": pos,
		"yaw": StandPlacement.SIDE_YAW[StandPlacement.side_of(stand)],
		"clip": clip,
		"speed": 1.0,
	}


func _marshal_pose(m: StaffMember) -> Dictionary:
	var flight_sim := _flights()
	if flight_sim == null:
		return {}
	var stand := flight_sim.flight_stand(m.ramp_flight_id)
	if stand.is_empty():
		return {}
	var twin := StandPlacement.north_twin(stand)
	var stand_pt := StandPlacement.stand_point(twin)
	var local_pos := Vector3(
		stand_pt.x - MARSHAL_SIDE_M, 0.0, float(twin["wall_z"]) - MARSHAL_WALL_GAP_M
	)
	var pos := StandPlacement.to_world(stand, local_pos)
	pos.y = BaggageShuttle.ground_y(_grid(), pos)
	return {
		"pos": pos,
		"yaw": StandPlacement.SIDE_YAW[StandPlacement.side_of(stand)] + PI,
		"clip": "idle",
		"speed": 1.0,
	}


func _on_member_trained(id: int, _level: int) -> void:
	var m := staff.get_member(id) if staff != null else null
	if m == null or m.in_pool() or m.state == StaffMember.State.ON_BREAK:
		return
	_cheer_until[id] = _tick() + StaffReactionPoses.CHEER_DURATION_TICKS
	_suppress_next_dirty = true


func _prepare_break_views(tick_now: float, snap: bool) -> Dictionary:
	var resting := {}
	if staff == null:
		return resting
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m != null and m.state == StaffMember.State.ON_BREAK and not m.in_pool():
			var bv := _step_break_view(id, m, tick_now, snap)
			resting[id] = bv["pos"]
		else:
			_break_views.erase(id)
	return resting


func _step_break_view(id: int, m: StaffMember, tick_now: float, snap: bool) -> Dictionary:
	var grid := _grid()
	var seat := StaffBreakRooms.seat_for(grid, m.break_room, m.break_spot, m.role)
	if seat.is_empty():
		var standing_yaw := 0.0
		if grid != null and m.break_room > 0:
			var room := grid.get_room(m.break_room)
			if not room.is_empty():
				var area: Rect2i = room["rect"]
				var center := (
					(
						grid.cell_to_world(area.position)
						+ grid.cell_to_world(area.end - Vector2i.ONE)
					)
					* 0.5
				)
				var delta := center - staff.world_position(m)
				if delta.length() > 0.1:
					standing_yaw = atan2(delta.x, delta.z)
		var stand_bv := {
			"room": m.break_room,
			"spot": m.break_spot,
			"pos": staff.world_position(m),
			"yaw": standing_yaw,
			"seated": false,
			"standing_rest": true,
			"start_tick": tick_now,
		}
		_break_views[id] = stand_bv
		return stand_bv
	var prev: Dictionary = _break_views.get(id, {})
	var seat_pos: Vector3 = seat["seat_pos"]
	var same_seat := (
		not prev.is_empty()
		and not snap
		and not bool(prev.get("standing_rest", false))
		and int(prev.get("room", 0)) == m.break_room
		and Vector2i(prev.get("spot", StaffMember.NO_CELL)) == m.break_spot
		and (prev.get("seat_pos", Vector3.ZERO) as Vector3).distance_squared_to(seat_pos) < 0.0001
		and tick_now >= float(prev.get("start_tick", 0.0))
	)
	var start_tick := (
		float(prev["start_tick"])
		if same_seat
		else (tick_now - float(BREAK_SHUFFLE_TICKS) if snap else tick_now)
	)
	var elapsed := maxf(tick_now - start_tick, 0.0)
	var step_t := clampf((elapsed / float(BREAK_SHUFFLE_TICKS) - 0.25) / 0.75, 0.0, 1.0)
	var approach_pos := grid.cell_to_world(m.break_spot)
	var bv := {
		"room": m.break_room,
		"spot": m.break_spot,
		"approach": approach_pos,
		"seat_pos": seat_pos,
		"pos": approach_pos.lerp(seat_pos, step_t),
		"yaw": float(seat["yaw"]),
		"start_tick": start_tick,
		"seated": elapsed >= float(BREAK_SHUFFLE_TICKS),
		"standing_rest": false,
	}
	_break_views[id] = bv
	return bv


func _play_break_clip(node: Node3D, bv: Dictionary, snap: bool) -> void:
	if not bool(bv.get("seated", false)):
		_play_clip(node, "idle", 1.0)
		return
	if snap:
		_play_clip(node, BREAK_SIT_IDLE_CLIP, 1.0)
		var snap_fade := node.get_meta(&"crossfade", null) as ClipCrossfade
		if snap_fade != null:
			snap_fade.stop()
		return
	var player := node.get_node("AnimationPlayer") as AnimationPlayer
	var sit_down_len := (
		player.get_animation(BREAK_SIT_DOWN_CLIP).length
		if player.has_animation(BREAK_SIT_DOWN_CLIP)
		else 0.0
	)
	var seat_tick := float(bv.get("start_tick", _tick())) + float(BREAK_SHUFFLE_TICKS)
	var sit_at := maxf((_tick() - seat_tick) * SimClock.STEP, 0.0)
	var paused_now := clock == null or clock.paused
	if sit_down_len <= 0.0 or sit_at >= sit_down_len:
		var was := String(node.get_meta(&"clip", ""))
		_play_clip(node, BREAK_SIT_IDLE_CLIP, 1.0)
		if paused_now and (was != BREAK_SIT_DOWN_CLIP or sit_at >= sit_down_len):
			var fade := node.get_meta(&"crossfade", null) as ClipCrossfade
			if fade != null:
				fade.stop()
		return
	var current := String(node.get_meta(&"clip", ""))
	if current != BREAK_SIT_DOWN_CLIP and current != BREAK_SIT_IDLE_CLIP:
		_play_clip(node, BREAK_SIT_DOWN_CLIP, 1.0)
		if paused_now:
			var down_fade := node.get_meta(&"crossfade", null) as ClipCrossfade
			if down_fade != null:
				down_fade.stop()
	if (
		String(node.get_meta(&"clip", "")) == BREAK_SIT_DOWN_CLIP
		and player.current_animation == BREAK_SIT_DOWN_CLIP
	):
		var slack := (
			(PassengerViews.SEEK_SLACK_TICKS + (clock.speed_multiplier() if clock != null else 1.0))
			* SimClock.STEP
		)
		if paused_now or absf(player.current_animation_position - sit_at) > slack:
			if absf(player.current_animation_position - sit_at) > 0.001:
				player.seek(sit_at, true)


func _layout_chat_bubble(node: Node3D, id: int, m: StaffMember, cam: Camera3D, unit: float) -> void:
	var chat: Dictionary = _chat_state.get(id, {})
	var bv: Dictionary = _break_views.get(id, {})
	var settled := (
		m != null
		and m.state == StaffMember.State.ON_BREAK
		and (bool(bv.get("seated", false)) or bool(bv.get("standing_rest", false)))
	)
	var show := settled and bool(chat.get("show_icon", false))
	var icon := int(chat.get("icon_kind", StaffChatBubbles.IconKind.COFFEE))
	StaffChatBubbles.layout(node, show, icon as StaffChatBubbles.IconKind, cam, unit)


func _update_rush_state(
	id: int,
	m: StaffMember,
	eval: Array,
	pose_ctx: Dictionary,
	tick_now: float,
	snap: bool,
) -> void:
	if snap or m.state != StaffMember.State.ON_DUTY or m.station == 0:
		_rush_state.erase(id)
		return
	var is_active := int(eval[0]) != StaffStationPose.Mode.NONE
	var queued := int(pose_ctx.get("station_active_pax", {}).get(m.station, 0))
	var load_count := maxi(queued, 1 if is_active else 0)
	if load_count > 0:
		_served_once[id] = true
	var rush: Dictionary = _rush_state.get(id, {})
	if int(rush.get("station", 0)) != m.station:
		rush = {"station": m.station, "peak": 0, "waves": 0, "last_tick": tick_now, "last_load": 0}
	if load_count > 0:
		if int(rush.get("last_load", 0)) == 0:
			rush["waves"] = int(rush.get("waves", 0)) + 1
		rush["peak"] = maxi(int(rush.get("peak", 0)), load_count)
		rush["last_tick"] = tick_now
		rush["last_load"] = load_count
		_rush_state[id] = rush
		return
	if int(rush.get("last_load", 0)) > 0:
		rush["last_load"] = 0
		var peak := int(rush.get("peak", 0))
		var waves := int(rush.get("waves", 0))
		if peak >= StaffReactionPoses.RUSH_PEAK_MIN or waves >= StaffReactionPoses.RUSH_PEAK_MIN:
			_cheer_until[id] = tick_now + StaffReactionPoses.CHEER_DURATION_TICKS
			_rush_state.erase(id)
			return
	elif tick_now - float(rush.get("last_tick", tick_now)) > StaffReactionPoses.BUSY_GAP_MAX_TICKS:
		_rush_state.erase(id)
		return
	_rush_state[id] = rush


func _emit_reaction_audio(id: int, pose_rec: Dictionary, skip: bool) -> void:
	var cur_mode := StaffStationPose.mode_of(pose_rec)
	var cur_sub := StaffStationPose.sub_mode_of(pose_rec)
	if skip or not _last_pose_key.has(id):
		_last_pose_key[id] = [cur_mode, cur_sub]
		return
	var prev: Array = _last_pose_key[id]
	_last_pose_key[id] = [cur_mode, cur_sub]
	var sfx := StaffReactionPoses.reaction_sound_for(prev[0], prev[1], cur_mode, cur_sub)
	if sfx == &"":
		return
	var audio := _game_audio()
	if audio != null and audio.has_method("play_staff_reaction"):
		audio.play_staff_reaction(sfx)


func _game_audio() -> Node:
	var tree := get_tree()
	return tree.root.get_node_or_null("GameAudio") if tree != null else null
