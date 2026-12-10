# gdlint:disable = max-file-lines
# Wiring WeatherCycle + UmbrellaProps into the 1600-line view hub pushes past max-file-lines.
class_name PassengerViews
extends Node3D
## Draws the passengers with pooled Toon characters. Each tick it records
## every visible passenger's position for the tick before and the tick now,
## keyed by stable passenger id; each frame it draws between the two with the
## clock's alpha. A node is taken from the pool for a passenger's whole visit
## and returned when the passenger boards or a while after missing the flight.
## It reads the sim and never writes to it; animation never drives the sim.
## Each node carries its thought bubble, its need icons (NeedIcons), its
## shopping wish icon (WishIconView) and its VIP crown (VipMarker), set each
## tick and laid out each frame. Close need icons of one kind are drawn as one
## count badge instead (NeedCluster, _cluster_icons()). The default view shows
## no speech or wish bubble: the hovered, pinned or inspected passenger shows
## its own, the Mood overlay's Boredom mode every wish and its Late mode every
## late bubble (decision calm-cozy-default-view-quiet-world-detail-on-ask-soft-
## statio, part 3), chosen each frame after the hover target resolves.

## Emitted in draw() once the bodies are placed, as the bubble, icon and badge
## layout begins: anything it reads from hover_target is already this frame's.
signal layout_started

## Bodies, tints, bag colours and clip speeds: PassengerLooks.
const SIT_CLIP_SECONDS := 1.2
## On an activity visit, a sit_down or stand_up clip more than this many
## ticks, plus the ticks one frame runs at the clock's speed, away from where
## the sim is in it is sought there: frames play the clip between ticks and
## may run it a frame ahead of or behind the sim.
const SEEK_SLACK_TICKS := 1.5
## A clip change blends from the pose drawn at the change over this much sim
## time (ClipCrossfade; user ruling
## passenger-turns-on-the-spot-ease-over-a-few-frames-and-anima); a view just
## taken or snapped plays its clip with no blend.
const CROSSFADE_SECONDS := 0.18
const LOOPED := ["idle", "walk", "run", "sit_idle", "shower"]
const MISSED_LINGER_TICKS := 200
const BUBBLE_HEIGHT := 2.5
## A speech bubble draws above the need icons and the station signs and
## captions (user ruling: a kept bubble's text is never covered).
const BUBBLE_PRIORITY := MissMarkers.CAPTION_PRIORITY + 2
const PICK_RADIUS_PX := 40.0
## In the Mood overlay's Late mode each late passenger stands on a soft amber
## disc (the floor tint is per cell, and the declutter thins the late bubbles),
## this wide, this far over its feet; no red, as lateness is not an alarm.
const LATE_MARK_RADIUS_M := 0.42
const LATE_MARK_LIFT_M := 0.08
const LATE_MARK_COLOR := Color(0.96, 0.62, 0.18, 0.8)
## The drawn body pick_body() reads: a capsule this wide and this tall, in metres.
const BODY_RADIUS_M := 0.35
const BODY_HEIGHT_M := 1.7
## How far along the click ray pick_body() looks, in metres.
const BODY_PICK_RANGE_M := 1000.0
## The height and width of the head a count badge keeps clear of, metres
## from the head's top, and the most screen pixels its rect may span.
const HEAD_RECT_M := 0.35
const HEAD_RECT_MAX_PX := 96.0

@export var clock: SimClock
@export var sim: PassengerSim
## When set, a finished load snaps every view to the loaded world.
@export var save_game: SaveGame
## When set, the passenger an accepted VIP incident marked wears the VIP crown
## (VipMarker).
@export var incidents: IncidentDirector

## When set, its Hunger, Toilet and Boredom modes show that need's icons over
## the heads, and no other view shows any (decision need-icons-show-only-in-the-
## mood-overlay-need-modes-n-key-removed). With none set, no need icon shows.
@export var mood_overlay: MoodOverlay
## When set, draw() resolves this frame's hover and pin target first, so the
## layout below reads it the same frame (HoverTarget, Frame order).
@export var hover_target: HoverTarget
## Placed object view whose toilet_stall doors swing open and shut with visits
## (StallDoors); resolved from build_mode when not wired directly.
@export var build_view: BuildView
## Scene BuildMode owning the runtime BuildView child (main.tscn, as RoofView
## and HoverTarget resolve it, since BuildMode creates BuildView in _ready()).
@export var build_mode: BuildMode
## Optional scene weather controller driving outdoor umbrellas and rain-hurry gait.
@export var weather_cycle: WeatherCycle

## Moves with the selected passenger, for a camera to follow.
var follow_anchor := Node3D.new()
## False shows every speech bubble, overlapping or not (plate probes compare).
var declutter_bubbles := true
## True shows every passenger's speech and wish bubbles, as the default view
## drew them before the calm view (decision calm-cozy-default-view-quiet-world-
## detail-on-ask-soft-statio, part 3): a seam for layout tests and plate probes
## that measure bubbles over a crowd. The game leaves it false.
var all_bubbles := false
## False draws every need icon on its own, with no count badges (plate probes
## compare).
var cluster_needs := true
## The count clusters of close need icons (NeedCluster). View state with no
## tick: snap() and the icons hiding clear it, and a released id leaves it.
var need_clusters := NeedCluster.new()
## The count clusters of close wish bubbles (board c8b16621; WishBadges): the
## cluster kind is a wish icon's code, the same view state as need_clusters.
var wish_clusters := NeedCluster.new()
var selected_id := 0:
	set(value):
		selected_id = value
		_sync_follow_anchor()
## Moved pieces still in use, drawn at their old spot (RelocationGhosts).
## Holds no tick: it compares with the sim every frame.
var ghosts := RelocationGhosts.new()
## Pooled outdoor rain umbrellas attached via CarryOnProps + CarryArm.
var umbrellas := UmbrellaProps.new()

## The need whose icons the Mood overlay shows this frame (NeedIcons.Need), or
## MoodOverlay.NO_NEED; draw() sets it for the cluster and crown passes.
var _only_need: int = MoodOverlay.NO_NEED
## This frame's bubble rules, set by draw() after the hover target resolves:
## the hovered passenger (0 for none), and whether the Mood overlay shows every
## wish (Boredom mode) or every late bubble (Late mode).
var _hovered := 0
var _wishes_on := false
var _late_on := false
var _annoyed_on := false
## Passenger id -> true for the passengers whose own wish bubble a count badge
## draws this frame (wish_clusters.mask()); rebuilt by _cluster_icons().
var _wish_masked := {}
## The Late mode's discs under the late passengers (LATE_MARK_*), made and
## parented in _ready(), so a views node that never enters the tree leaves no
## orphan behind.
var _late_marks: MultiMeshInstance3D
var _annoyed_marks: MultiMeshInstance3D
var _contact_shadows: MultiMeshInstance3D
## Free nodes per body (PassengerLooks.BODIES).
var _pool: Array[Array] = []
## Passenger id -> node.
var _nodes: Dictionary = {}
var _prev: Dictionary = {}
var _cur: Dictionary = {}
## Passenger id -> its stage at the sync before this one, to tell the tick a
## cafe guest is handed back from CAFE_STANDING_UP (_up_with_roller()). Holds
## no tick; snap() and release erase it.
var _stages: Dictionary = {}
## Passenger id -> its odometer_mm at the sync before this one, to read the way
## a walker held in a boarding file walked on this tick (a drawn step across a
## corner is a chord, shorter than the way walked). Holds no tick; snap() and
## release erase it.
var _odometers: Dictionary = {}
var _ring := MeshInstance3D.new()
## Queue-full signs, drawn after the passengers.
var _markers := MissMarkers.new()
## The '+$' pops over cafe counters.
var _pops := CafePops.new()
## Carry-on bags of every passenger, and trays at security lanes.
var _props := CarryOnProps.new()
## Passenger id -> its drawn offset at security (SecurityLooks.target_offset),
## moved toward the target at walking speed once per tick.
var _offsets: Dictionary = {}
## Passenger id -> its drawn right-hand corridor lane offset (CorridorLane),
## computed deterministically from the sim state.
var _lanes: Dictionary = {}
## Previous tick's _lanes per passenger id so _turn() measures non-lane motion.
var _prev_lanes: Dictionary = {}
## Passenger id -> its drawn step onto a seat or into a shower on an activity
## visit, moved toward ActivityPoses.offset() by at most a walking step a tick,
## so a stay cut short or a removed piece eases the body back instead of
## jumping. Holds no tick; snap() restarts it from the loaded world.
var _seats: Dictionary = {}
## Passenger id -> the offset drawn on its last tick for a walker sitting down
## with a roller (SitHold.offset(), sit_offset()). Holds no anchor: the chair
## front is read from the seat on every sync. Started over on a snap or a release.
var _sit_off: Dictionary = {}
## The yaw each view is drawn with, eased per tick (PassengerTurns); snap()
## starts every record over.
var _turns := PassengerTurns.new()
## Per-passenger fidget/reaction state holding sim-tick timestamps
## (PassengerFidgetPose); cleared on snap() and erased on release().
var _fidgets: Dictionary = {}
## Passenger id -> Vector3(yaw drawn at the tick before, yaw now, yaw the turn
## started from) while a lane passenger turns to the tray table and on into the
## arch (SecurityLooks.setoff_yaw(): set from the start yaw and the sim on each
## tick, never stepped). The start is the yaw drawn when UNPACK began, or the
## way it walked in (SecurityLooks.arrival_yaw()) for a view first drawn after.
## Holds no tick; snap() and release erase it.
var _setoffs: Dictionary = {}
## Passenger ids an accepted VIP incident marked, as keys: one dictionary,
## cleared and filled again from the director on every sync
## (VipMarker.marked_ids), so a load reads the loaded ones. Holds no tick.
var _vips: Dictionary = {}
## True while snap() syncs: the step from the pre-load position is no heading.
var _snapping := false
## True while _process() runs draw(), when RelocationGhosts._process already synced.
var _in_process := false
## Working array of _declutter_bubbles, reused each frame.
var _bubble_entries: Array[Dictionary] = []
## The count badges, pooled (NeedCluster.make_badge()), under _badge_root.
var _badges: Array[Sprite3D] = []
## Made and parented in _ready(), so a views node that never enters the tree
## leaves no orphan behind.
var _badge_root: Node3D
## The badges drawn this frame: {"id", "kind", "count", "rect"} (screen
## pixels), and a wish badge's "wish" icon key.
var _badges_drawn: Array[Dictionary] = []
## Passenger id -> the screen pixels from its row anchor up to the top of a
## placed count badge its VIP crown would sit on (with the gap over), so the
## crown stands over the badge (VipMarker.layout()). Rebuilt every frame.
var _badge_lifts := {}
var _checked_bags: CheckedSuitcaseViews
var _pre_draw_shadows := false
var _saw_pre_draw := false
var _pending_flush := false
var _last_sync_tick := -1
var _pending_poses: Dictionary = {}
var _had_active_bubbles := false
var _has_search_bubble := false
var _flush_odometers: Dictionary = {}
var _flush_stages: Dictionary = {}
var _in_deferred_flush := false
var _sync_seq := 0
var _last_draw_now := -1.0
var _last_draw_paused := false
var _last_draw_sync_seq := -1
var _last_draw_rev := -1
var _last_draw_er := -1
var _any_icons_drawn := false


func _ready() -> void:
	# After the passengers' animation players (priority 0), so the icon rows
	# read the heads as posed this frame, not the frame before.
	process_priority = 1
	follow_anchor.name = "FollowAnchor"
	add_child(follow_anchor)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.45
	torus.outer_radius = 0.6
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = Color(1.0, 0.85, 0.3)
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	torus.material = ring_material
	_ring.mesh = torus
	_ring.visible = false
	add_child(_ring)
	for scene in PassengerLooks.SCENES:
		_pool.append([])
		var probe := scene.instantiate()
		var player := probe.get_node("AnimationPlayer") as AnimationPlayer
		for clip in LOOPED:
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		probe.free()
	_markers.name = "MissMarkers"
	_markers.sim = sim
	add_child(_markers)
	_pops.name = "CafePops"
	_pops.sim = sim
	add_child(_pops)
	ghosts.name = "RelocationGhosts"
	ghosts.sim = sim
	add_child(ghosts)
	_props.name = "CarryOnProps"
	_props.clock = clock
	_props.sim = sim
	_props.views = self
	add_child(_props)
	_checked_bags = CheckedSuitcaseViews.new()
	_checked_bags.name = "CheckedSuitcaseViews"
	add_child(_checked_bags)
	_props.checked_bags = _checked_bags
	umbrellas.setup(self)
	_badge_root = Node3D.new()
	_badge_root.name = NeedCluster.ROOT
	add_child(_badge_root)
	_late_marks = MoodOverlay.make_late_marks()
	add_child(_late_marks)
	_annoyed_marks = MoodOverlay.make_annoyed_marks()
	add_child(_annoyed_marks)
	_contact_shadows = ContactShadow.make_batch("ContactShadows")
	add_child(_contact_shadows)
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	if clock != null:
		clock.ticked.connect(_on_ticked)
		clock.frame_flushed.connect(_on_frame_flushed)
	if save_game != null:
		save_game.loaded.connect(_on_loaded)
	if build_view == null and build_mode != null:
		build_view = build_mode.get_node_or_null("BuildView") as BuildView


func _exit_tree() -> void:
	umbrellas.teardown()
	if RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)


func _process(_delta: float) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	_in_process = true
	draw()
	_in_process = false
	HitchLog.add_span(HitchLog.Span.PAX_VIEWS, Time.get_ticks_usec() - hitch_t0)


func node_for(id: int) -> Node3D:
	return _nodes.get(id)


func checked_bag_node_for(id: int) -> Node3D:
	return _checked_bags.node_for(id) if _checked_bags != null else null


## Selects passenger `id` (0 for none) and moves follow_anchor and the ring
## to them now, so a camera told to follow the anchor next starts from them.
func select(id: int) -> void:
	if id != 0 and (_nodes.has(id) or _is_shown_id(id)):
		selected_id = id
	else:
		selected_id = 0


func active_count() -> int:
	return _nodes.size()


func cafe_pops() -> CafePops:
	return _pops


func carry_on_props() -> CarryOnProps:
	return _props


## A passenger's recorded position for the tick before (false) or now (true).
func tick_position(id: int, current: bool) -> Vector3:
	return (_cur if current else _prev).get(id, Vector3.ZERO)


## Where a passenger is drawn on this tick: the sim's position, moved onto
## its chair's pan at a gate seat (GateChairs), clear of its chair at a cafe
## seat (CafeChairs), onto its seat or into the shower on an activity visit
## (ActivityPoses), by its drawn offset at security (SecurityLooks) and off a
## door's axis, away from the hand pulling its roller (DoorSteer).
func draw_position(p: Passenger) -> Vector3:
	return _base_position(p) + DoorSteer.offset_of(self, p, _steer_time())


## draw_position() without the door steer.
func _base_position(p: Passenger) -> Vector3:
	var loc := StageKinds.location(p.stage)
	var seat_off := Vector3.ZERO
	if loc == StageKinds.Location.GATE_SEAT and p.seat_cell != Passenger.NO_CELL:
		seat_off = GateChairs.offset(sim, p)
	elif loc == StageKinds.Location.FACILITY_SEAT:
		seat_off = CafeChairs.offset(sim, p)
	return (
		sim.world_position(p)
		+ seat_off
		+ _seats.get(p.id, Vector3.ZERO)
		+ _offsets.get(p.id, Vector3.ZERO)
		+ _lanes.get(p.id, Vector3.ZERO)
	)


## The sim time DoorSteer reads a roller's move at: a tick ahead of the clock,
## since a body is drawn between its last two tick positions while its bags
## are drawn at the clock's time, so the body crosses with the roller.
func _steer_time() -> float:
	return (float(clock.tick) if clock != null else 0.0) + 1.0


## How far passenger `id` is drawn from where the sim puts it while it stands
## at the chair front setting its roller down (SitHold.offset()).
func sit_offset(id: int) -> Vector3:
	return _sit_off.get(id, Vector3.ZERO)


## A passenger's drawn offset at security now.
func security_offset(id: int) -> Vector3:
	return _offsets.get(id, Vector3.ZERO)


## A passenger's drawn right-hand corridor lane offset now.
func corridor_offset(id: int) -> Vector3:
	return _lanes.get(id, Vector3.ZERO)


## Records positions for the tick that just ran and updates poses and bubbles.
func sync(flush_visuals: bool = true) -> void:
	var seen := {}
	# Passenger id -> the door steer in its tick position, from the carry state
	# before _props.sync(); true for a node made on this sync.
	var steers := {}
	var fresh := {}
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if not _visible(p):
			continue
		seen[id] = true
		_chase(p)
		_chase_seat(p)
		var prev_lane: Vector3 = _lanes.get(id, Vector3.ZERO)
		_chase_lane(p)
		_prev_lanes[id] = prev_lane if _nodes.has(id) else _lanes.get(id, Vector3.ZERO)
		var steer := (
			DoorSteer.offset_of(self, p, _steer_time())
			if bool(_props._held.get(id, {}).get("_has_roller", false))
			else Vector3.ZERO
		)
		var now := _base_position(p) + steer
		var node: Node3D = _nodes.get(id)
		if node == null:
			node = _take(p)
			_nodes[id] = node
			_cur[id] = now
			fresh[id] = true
		var sit := SitHold.offset(_props, sim, p, now)
		_sit_off[id] = sit
		now += sit
		_prev[id] = _cur[id]
		_cur[id] = now
		steers[id] = steer
		if flush_visuals:
			var pose_info := _compute_pose(node, p)
			_pending_poses[id] = pose_info
			_turn(node, p, float(pose_info[0]))
		else:
			if not _flush_stages.has(id):
				_flush_stages[id] = _stages.get(id, -1)
			_flush_odometers[id] = _odometers.get(id, p.odometer_mm)
			_turn_step(node, p)
		_stages[id] = p.stage
		_odometers[id] = p.odometer_mm
	for id in _nodes.keys():
		if not seen.has(id):
			_release(id)
	_props.sync()
	_sync_seq += 1
	_resteer(steers, fresh)
	if flush_visuals:
		_flush_visuals()


func _flush_visuals() -> void:
	if sim == null:
		return
	_has_search_bubble = false
	var raining := (
		weather_cycle != null and weather_cycle.rain_strength() > UmbrellaProps.RAIN_THRESHOLD
	)
	if raining or umbrellas.active_count() > 0:
		umbrellas.sync(sim, self, _props, weather_cycle)
	VipMarker.marked_ids(incidents, _vips)
	# Read once for the whole flush, not per passenger: every icon row asks it.
	var built := NeedIcons.provided(sim)
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var p := sim.get_passenger(id)
		if p == null:
			continue
		var pose_info: Array = _pending_poses.get(id, [])
		var deferred := pose_info.is_empty()
		if deferred:
			_in_deferred_flush = true
			pose_info = _compute_pose(node, p)
		_apply_pose_visuals(node, p, pose_info, built)
		_in_deferred_flush = false
		VipMarker.mark(node, _vips.has(id))
	_pending_poses.clear()
	_flush_odometers.clear()
	_flush_stages.clear()
	if _checked_bags != null:
		_checked_bags.sync(sim, _nodes, _cur)
	_markers.sync()
	if _snapping or not is_inside_tree():
		_sync_contact_shadows(false)


## Moves each tick position in `steers` (passenger id -> the door steer it was
## recorded with) onto the steer of the carry state _props.sync() has just
## made: a change of hand seen this tick, or bags made again after a load. The
## tick position and its side then come from the same state, and
## draw_position() afterwards returns the position recorded. `fresh` holds
## the nodes made this sync, whose previous position moves with it.
func _resteer(steers: Dictionary, fresh: Dictionary) -> void:
	for id: int in steers:
		var had: Vector3 = steers[id]
		if had == Vector3.ZERO and not bool(_props._held.get(id, {}).get("_has_roller", false)):
			continue
		var shift: Vector3 = DoorSteer.offset_of(self, sim.get_passenger(id), _steer_time()) - had
		if shift == Vector3.ZERO:
			continue
		_cur[id] += shift
		if fresh.has(id):
			_prev[id] += shift


## Draws every view at the sim's current state now, with no tick to run: a
## load while paused brings no tick, and a view drawn between its two pre-load
## positions would stay there. Syncs poses and the node set (passengers the
## load removed lose their view, new ones get one), then makes the previous and
## current positions the same so the frame draws the current one. With no
## interval to take a heading from, a walker faces along its current path or
## apron leg, and one standing still in a queue or at the gate faces its queue
## stand's way (ParkSide.stand_face(); drawn new it faced yaw 0, away from the
## roller stood for that way). Every turn and clip starts over, with no ease or
## blend from before the load.
func snap() -> void:
	_pending_flush = false
	_pending_poses.clear()
	_had_active_bubbles = true
	_any_icons_drawn = true
	_sync_seq += 1
	_last_draw_now = -1.0
	_last_draw_sync_seq = -1
	_last_sync_tick = clock.tick if clock != null else -1
	_turns.clear()
	_fidgets.clear()
	_prev_lanes.clear()
	need_clusters.clear()
	wish_clusters.clear()
	_setoffs.clear()
	_stages.clear()
	_odometers.clear()
	_flush_stages.clear()
	_flush_odometers.clear()
	for id in sim.passenger_ids():
		if _nodes.has(id):
			# A node kept through the load starts over dressed, with no foam
			# or recline (the sync below dresses it for the loaded tick), and
			# goes back to the pool when the loaded passenger of that id has
			# another body, so sync() takes one of the right body.
			var kept: Node3D = _nodes[id]
			kept.remove_meta(&"_act_dressed")
			ActivityPoses.dress(kept, 0.0, 0.0)
			DiningPose.apply(kept, DiningPose.Kind.NONE, 0.0, 0)
			RepackPose.apply(kept, 0.0, 0.0, 0)
			PassengerFidgetPose.reset(kept)
			var p := sim.get_passenger(id)
			if kept.get_meta(&"body") != PassengerLooks.body_of(id, p.variant):
				_release(id)
		_offsets.erase(id)
		_seats.erase(id)
		_lanes.erase(id)
		_prev_lanes.erase(id)
		_sit_off.erase(id)
		var p_snap := sim.get_passenger(id)
		var lane := CorridorLane.target_offset(sim, p_snap)
		if lane != Vector3.ZERO:
			_lanes[id] = lane
			_prev_lanes[id] = lane
		var seat := ActivityPoses.offset(sim, p_snap)
		if seat != Vector3.ZERO:
			_seats[id] = seat
		# A load starts every tray and bag over, with no transfer from before.
		_props.release(id)
		var target := SecurityLooks.target_offset(sim, p_snap)
		if target != Vector3.ZERO:
			_offsets[id] = target
		# Every clip is played again from the loaded tick: a node kept through
		# the load still plays the clip it had, from where it was before.
		if _nodes.has(id):
			var kept_node := _nodes[id] as Node3D
			kept_node.set_meta(&"clip", "")
			kept_node.remove_meta(&"_vis_key")
			kept_node.remove_meta(&"_turn_steady")
	_snapping = true
	sync()
	_snapping = false
	for id in _cur:
		_prev[id] = _cur[id]
		var node: Node3D = _nodes[id]
		var p := sim.get_passenger(id)
		var heading := walk_heading(p)
		# One standing still in a queue or at the gate faces its queue stand's way
		# (ParkSide.stand_face()), the way its stood roller is placed for.
		if heading == Vector2.ZERO and RollerPark.queue_still(sim, p):
			heading = ParkSide.stand_face(sim, p)
		if heading != Vector2.ZERO and not _turn_locked(node) and not _setoffs.has(id):
			_turns.place(id, atan2(heading.x, heading.y))
	if _checked_bags != null:
		_checked_bags.snap()
	umbrellas.snap(_props)
	draw()


## The ground direction (x, z) a walking passenger is heading in, from the
## committed path step or apron leg it is on; zero when it is not walking.
func walk_heading(p: Passenger) -> Vector2:
	var outside := (
		p.stage == Passenger.Stage.APRON
		or p.stage == Passenger.Stage.SPAWNED
		or p.missed_walking_outside()
		or p.walking_outside()
	)
	if outside and p.apron_mm < p.apron_total_mm():
		var left := p.apron_mm
		for i in range(1, p.apron.size()):
			var length := p.apron_segment_mm(i)
			if left < length:
				var leg := p.apron[i] - p.apron[i - 1]
				return Vector2(leg.x, leg.z)
			left -= length
		return Vector2.ZERO
	if p.is_moving():
		return Vector2(p.path[p.path_index + 1] - p.path[p.path_index])
	return Vector2.ZERO


## Places every node between its last two tick positions.
func draw() -> void:
	if hover_target != null:
		hover_target.resolve()
	var alpha := clock.alpha if clock != null else 1.0
	var now := _now()
	var paused := clock == null or clock.paused
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var unit := NeedIcons.unit_of(get_viewport() if is_inside_tree() else null, camera)
	# Need icons show only while the Mood overlay is in a need mode, and only
	# that need's (decision need-icons-show-only-in-the-mood-overlay-need-modes-
	# n-key-removed); wish bubbles only in Boredom mode and late bubbles only in
	# Late mode, besides the focused passenger's own (decision calm-cozy-
	# default-view-quiet-world-detail-on-ask-soft-statio, part 3).
	_only_need = mood_overlay.shown_need() if mood_overlay != null else MoodOverlay.NO_NEED
	_hovered = hover_target.hovered_passenger() if hover_target != null else 0
	_wishes_on = all_bubbles or (mood_overlay != null and mood_overlay.shows_wishes())
	_late_on = mood_overlay != null and mood_overlay.shows_late()
	_annoyed_on = mood_overlay != null and mood_overlay.shows_annoyed()
	var zoomed_in := NeedIcons.shown_at(camera)
	var icons_shown := _only_need != MoodOverlay.NO_NEED and zoomed_in
	var hidden_needs := 0
	if _only_need != MoodOverlay.NO_NEED:
		for kind: int in NeedIcons.Need.values():
			if kind != _only_need:
				hidden_needs |= 1 << kind
	var speed_mult := 0.0 if paused else clock.speed_multiplier()
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var before: Vector3 = _prev[id]
		var after: Vector3 = _cur[id]
		var pos := after if before == after else before.lerp(after, alpha)
		if node.position != pos:
			node.position = pos
		var yaw: float
		if _setoffs.has(id):
			var yaws: Vector3 = _setoffs[id]
			yaw = lerp_angle(yaws.x, yaws.y, alpha)
		elif _turns.has(id):
			yaw = _turns.drawn(id, alpha)
		else:
			yaw = node.rotation.y
		if not is_equal_approx(node.rotation.y, yaw):
			node.rotation.y = yaw
		var player := node.get_meta(&"_anim_player") as AnimationPlayer
		var base: float = node.get_meta(&"base_speed", 1.0)
		var target_speed := 0.0 if paused else base * speed_mult
		if player.speed_scale != target_speed:
			player.speed_scale = target_speed
		if node.get_meta(&"_clip_unapplied", false):
			node.remove_meta(&"_clip_unapplied")
			if paused and player.current_animation == node.get_meta(&"clip", ""):
				player.seek(0.0, true)
		var fade: ClipCrossfade = node.get_meta(&"crossfade")
		if fade.blending():
			fade.ease_to(now, CROSSFADE_SECONDS)
		if not fade.drawn:
			fade.drawn = true
		if node.has_meta(&"repack_pose"):
			RepackPose.tick_frame(node, now)
	_sync_follow_anchor()
	_draw_late_marks()
	_draw_annoyed_marks()
	layout_started.emit()
	# The icons lift over a bubble only while it shows, so they are laid out
	# after the declutter has set each bubble's visibility for this frame.
	_declutter_bubbles(camera, unit)
	# Clustered icons are masked before the crown measures the row.
	var masks := _cluster_icons(camera, unit, icons_shown)
	if (
		icons_shown
		or (zoomed_in and (_wishes_on or _hovered != 0 or selected_id != 0))
		or _any_icons_drawn
		or not _vips.is_empty()
	):
		var still_icons := false
		for id in _nodes:
			var node: Node3D = _nodes[id]
			var bubble := node.get_meta(&"_bubble") as Label3D
			var row_mask: int = masks.get(id, 0) | hidden_needs
			var show_wish := zoomed_in and (_wishes_on or focused(id)) and not _wish_masked.has(id)
			if icons_shown or show_wish:
				node.set_meta(&"_icons_drawn", true)
				still_icons = true
				NeedIcons.layout(node, bubble, camera, unit, icons_shown, row_mask, show_wish)
			elif node.get_meta(&"_icons_drawn", false):
				node.set_meta(&"_icons_drawn", false)
				NeedIcons.layout(node, bubble, camera, unit, false, row_mask, false)
			if node.get_meta(&"vip", false):
				VipMarker.layout(node, bubble, camera, unit, _badge_lifts.get(id, 0.0))
		_any_icons_drawn = still_icons
	var raining := (
		weather_cycle != null and weather_cycle.rain_strength() > UmbrellaProps.RAIN_THRESHOLD
	)
	if raining or umbrellas.active_count() > 0:
		umbrellas.draw(sim, self, _props, weather_cycle)
	_props.draw()
	var sim_rev := sim.revision if sim != null else -1
	var sim_er := sim.env_revision if sim != null else -1
	var same_paused_frame := (
		paused
		and _last_draw_paused
		and now == _last_draw_now
		and _sync_seq == _last_draw_sync_seq
		and sim_rev == _last_draw_rev
		and sim_er == _last_draw_er
	)
	if not same_paused_frame:
		_sync_fidget_frames(now)
	_markers.draw()
	_sync_stall_doors(alpha)
	_sync_security_views(alpha)
	_last_draw_now = now
	_last_draw_paused = paused
	_last_draw_sync_seq = _sync_seq
	_last_draw_rev = sim_rev
	_last_draw_er = sim_er
	if _checked_bags != null:
		_checked_bags.draw(_nodes, _turns, alpha, sim, _props, now)
	if not (_in_process and _saw_pre_draw):
		_sync_contact_shadows(true)
	_pre_draw_shadows = true


func _sync_contact_shadows(build_batch: bool) -> void:
	var grid: BuildGrid = sim.grid if sim != null else null
	ContactShadow.sync_passengers(
		grid, _nodes, _cur, _props, _checked_bags, ghosts, _contact_shadows, build_batch
	)


func _on_frame_pre_draw() -> void:
	_saw_pre_draw = true
	if _pre_draw_shadows:
		_pre_draw_shadows = false
		_sync_contact_shadows(true)


func _sync_fidget_frames(now: float) -> void:
	if sim == null or _fidgets.is_empty():
		return
	for id: int in _fidgets.keys():
		var node: Node3D = _nodes.get(id)
		if node == null:
			_fidgets.erase(id)
			continue
		var rec: Dictionary = _fidgets[id]
		if (
			not node.has_meta(&"fidget_pose")
			and rec.get("moving", false)
			and not rec.has("wait_since")
			and not rec.has("fade_since")
			and not rec.has("close_call_since")
			and not rec.has("react_since")
			and not rec.has("repack_since")
		):
			continue
		var p := sim.get_passenger(id)
		if p != null:
			PassengerFidgetPose.tick_frame(sim, _props, node, p, rec, now)
		else:
			PassengerFidgetPose.reset(node)
			_fidgets.erase(id)


func _build_view() -> BuildView:
	if build_view == null and build_mode != null:
		build_view = build_mode.get_node_or_null("BuildView") as BuildView
	return build_view


func _sync_stall_doors(alpha: float) -> void:
	if _build_view() != null:
		build_view.sync_stall_doors(sim, alpha)
	StallDoors.sync_ghosts(sim, ghosts, alpha, _in_process)


func _sync_security_views(alpha: float) -> void:
	if _build_view() != null:
		build_view.sync_security(sim, alpha)


## Puts a disc under every drawn late passenger while the Late mode is on, and
## none otherwise. The buffer only grows (growing clears it, so it grows before
## any disc is placed); the drawn count follows the frame.
func _draw_late_marks() -> void:
	_draw_mode_marks(_late_marks, _late_on, &"late")


func _draw_annoyed_marks() -> void:
	_draw_mode_marks(_annoyed_marks, _annoyed_on, &"annoyed")


func _draw_mode_marks(marks_node: MultiMeshInstance3D, enabled: bool, meta_key: StringName) -> void:
	if marks_node == null:
		return
	var multimesh := marks_node.multimesh
	if not enabled:
		if multimesh.visible_instance_count != 0:
			multimesh.visible_instance_count = 0
		return
	var marked: Array[Node3D] = []
	for id in _nodes:
		var node: Node3D = _nodes[id]
		if node.visible and node.get_meta(meta_key, false):
			marked.append(node)
	if multimesh.instance_count < marked.size():
		multimesh.instance_count = maxi(marked.size() * 2, 16)
	for i in marked.size():
		var at := marked[i].position + Vector3(0.0, LATE_MARK_LIFT_M, 0.0)
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
	multimesh.visible_instance_count = marked.size()


## Whether passenger `id` is focused this frame: hovered, or pinned or
## inspected (the selected passenger, whom a pin follows: HoverTarget).
func focused(id: int) -> bool:
	return id != 0 and (id == _hovered or id == selected_id)


## Whether `node` (passenger `id`) draws its wish bubble this frame: it has a
## wish, and Boredom mode is on or it is focused.
func _wishing(id: int, node: Node3D) -> bool:
	return node.get_meta(&"wish", "") != "" and (_wishes_on or focused(id))


## Sets each bubble's text for this frame (BubbleDeclutter.shown_text(): none
## by default, the focused passenger's own, the late ones in Late mode), then
## hides the ones that overlap a bubble kept on screen (BubbleDeclutter: the
## focused first, then late, then nearest the front of the queue). Measures
## nothing with no camera.
func _declutter_bubbles(camera: Camera3D, unit: float) -> void:
	var entries := _bubble_entries
	entries.clear()
	if (
		not all_bubbles
		and not _late_on
		and _hovered == 0
		and selected_id == 0
		and not _has_search_bubble
	):
		if _had_active_bubbles:
			for id in _nodes:
				_sync_bubble_text((_nodes[id] as Node3D).get_meta(&"_bubble") as Label3D, "")
			_had_active_bubbles = false
		return
	_had_active_bubbles = true
	var view := get_viewport() if is_inside_tree() else null
	var to_output := view.get_stretch_transform().get_scale().y if view != null else 1.0
	for id in _nodes:
		var node: Node3D = _nodes[id]
		var bubble := node.get_meta(&"_bubble") as Label3D
		var focus := focused(id)
		var speech := String(node.get_meta(&"speech", ""))
		var is_late := bool(node.get_meta(&"late", false))
		var english := BubbleDeclutter.shown_text(speech, is_late, focus, _late_on, all_bubbles)
		_sync_bubble_text(bubble, english)
		if english == "" or bubble.text == "" or camera == null or unit <= 0.0:
			continue
		var at := bubble.global_position
		var depth := (at - camera.global_position).dot(-camera.global_basis.z)
		if depth <= 0.0:
			continue
		var px_scale := bubble.pixel_size / (depth * unit)
		var screen_pt := camera.unproject_position(at) * to_output
		var rect := BubbleDeclutter.rect_of(
			screen_pt, bubble.text, bubble.font_size, bubble.outline_size, px_scale
		)
		var rank: int = node.get_meta(&"bubble_rank", BubbleDeclutter.NO_QUEUE)
		entries.append(BubbleDeclutter.entry(id, english, rank, rect, focus))
	if not declutter_bubbles:
		return
	for id in BubbleDeclutter.hidden(entries):
		((_nodes[id] as Node3D).get_meta(&"_bubble") as Label3D).visible = false


func _sync_bubble_text(bubble: Label3D, english: String) -> void:
	if english == "":
		bubble.visible = false
		if bubble.text != "":
			bubble.text = ""
			bubble.set_meta(&"_bubble_en", "")
		return
	var locale := TranslationServer.get_locale()
	if (
		String(bubble.get_meta(&"_bubble_en", "")) != english
		or String(bubble.get_meta(&"_bubble_loc", "")) != locale
	):
		bubble.set_meta(&"_bubble_en", english)
		bubble.set_meta(&"_bubble_loc", locale)
		var said := BubbleWords.say(english)
		if bubble.text != said:
			bubble.text = said
	bubble.visible = true


## The count badges drawn this frame, each {"id": cluster id, "kind":
## NeedIcons.Need, "count": int, "rect": Rect2 in screen pixels}.
func need_badges() -> Array[Dictionary]:
	return _badges_drawn


## Merges close need icons of one kind into count badges for this frame
## (NeedCluster; decision need-icon-count-clusters-technical-design-screen-
## space-clust) and returns passenger id -> the mask of kinds a badge draws, for
## NeedIcons.layout(). Each icon's screen point is its row's anchor, projected
## once per passenger, plus its place in the row as drawn with no mask. Left
## out: anchors nearer than the camera's near plane, icons off screen and
## passengers faded out near the camera. Badges are placed clear of each
## other, the kept speech bubbles, the icons still drawn and the passengers'
## heads. With the icons hidden, or cluster_needs off, it clears the clusters
## and hides every badge.
func _cluster_icons(camera: Camera3D, unit: float, icons_shown: bool) -> Dictionary:
	_badges_drawn.clear()
	_badge_lifts.clear()
	_wish_masked = {}
	if not cluster_needs or not icons_shown or camera == null or unit <= 0.0:
		need_clusters.clear()
		wish_clusters.clear()
		_hide_badges(0)
		return {}
	var view := get_viewport()
	var to_output := view.get_stretch_transform().get_scale().y
	var screen := Rect2(Vector2.ZERO, view.get_visible_rect().size * to_output)
	var half := Vector2.ONE * NeedIcons.ICON_PX / 2.0
	var points := {}
	for kind: int in NeedIcons.Need.values():
		points[kind] = {}
	# Wish code (WishBadges) -> the same, for the wish bubbles that show.
	var wish_points := {}
	# Passenger id -> [anchor in this node's space, its screen point, lift_px,
	# wishing, alpha].
	var rows := {}
	var forward := -camera.global_basis.z
	for id: int in _nodes:
		var node: Node3D = _nodes[id]
		var kinds := _shown_kinds(node)
		var wishing := _wishing(id, node)
		if kinds.is_empty() and not wishing:
			continue
		var alpha := NeedIcons.near_alpha(camera.global_position.distance_to(node.global_position))
		if alpha <= 0.0:
			continue
		var at := NeedIcons.row_anchor(node, node.get_meta(&"_bubble") as Label3D, camera, unit)
		var world: Vector3 = node.global_transform * (at[0] as Vector3)
		if (world - camera.global_position).dot(forward) <= camera.near:
			continue
		var base := camera.unproject_position(world) * to_output
		rows[id] = [node.transform * (at[0] as Vector3), base, at[1], wishing, alpha]
		for i in kinds.size():
			var centre := base + NeedIcons.icon_centre_px(i, kinds.size(), wishing, at[1])
			if screen.intersects(Rect2(centre - half, half * 2.0)):
				(points[kinds[i]] as Dictionary)[id] = centre
		# A wish bubble stands at the end of the row (the focused passenger's
		# keeps its own, so it is never a member).
		if wishing and not focused(id):
			var code: int = node.get_meta(WishIconView.KIND_META)
			if not wish_points.has(code):
				wish_points[code] = {}
			var wish_at := base + NeedIcons.wish_centre_px(kinds.size(), at[1])
			if screen.intersects(Rect2(wish_at - half, half * 2.0)):
				(wish_points[code] as Dictionary)[id] = wish_at
	need_clusters.update(points)
	wish_clusters.update(wish_points)
	var masks := need_clusters.mask()
	_wish_masked = wish_clusters.mask()
	# Need badges and wish badges: the biggest counts are placed first, so they
	# keep their anchors. A wish badge's id is its cluster id negated in the
	# shared placement, so it never meets a need badge's.
	var clusters: Array[Dictionary] = []
	for cluster in need_clusters.clusters():
		clusters.append(
			{"cluster": cluster, "points": points[cluster["kind"]], "id": cluster["id"], "wish": ""}
		)
	for cluster in wish_clusters.clusters():
		var w_kind: int = cluster["kind"]
		var w_entry := {
			"cluster": cluster,
			"points": wish_points[w_kind],
			"id": -int(cluster["id"]),
			"wish": WishBadges.key_of_code(w_kind),
		}
		clusters.append(w_entry)
	clusters.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var na: int = (a["cluster"]["members"] as Array).size()
			var nb: int = (b["cluster"]["members"] as Array).size()
			return na > nb or (na == nb and a["id"] < b["id"])
	)
	# Per cluster: the row of the member nearest its centroid, the badge's
	# centre from that row's anchor: the bottom edge of the badge with its
	# count chip, which hangs under the icon, where the row's is, so the chip
	# keeps the row's gap over the head (decision need-icons-and-wish-bubbles-
	# sit-a-fixed-screen-gap-above-the).
	var anchors: Array[Array] = []
	var wanted: Array[Rect2] = []
	var ids: Array = []
	for entry in clusters:
		var members: Array = entry["cluster"]["members"]
		var anchor_id := NeedCluster.anchor_member(members, entry["points"])
		var row: Array = rows[anchor_id]
		var under := NeedCluster.badge_rect(Vector2.ZERO, members.size()).end.y
		var centre_px := Vector2(0.0, -float(row[2]) - under)
		anchors.append([row, centre_px])
		wanted.append(NeedCluster.badge_rect((row[1] as Vector2) + centre_px, members.size()))
		ids.append(entry["id"])
	var obstacles := _badge_obstacles(rows, masks, screen)
	_add_head_rects(obstacles, camera, unit, to_output, screen)
	var placed := need_clusters.place(wanted, ids, obstacles)
	for i in clusters.size():
		var kind: int = clusters[i]["cluster"]["kind"]
		var count: int = (clusters[i]["cluster"]["members"] as Array).size()
		var row: Array = anchors[i][0]
		var centre_px: Vector2 = anchors[i][1] + placed[i].position - wanted[i].position
		var wish: String = clusters[i]["wish"]
		var icon: Texture2D = WishBadges.texture_of_code(kind) if wish != "" else null
		NeedCluster.show_badge(_badge(i), kind, count, row[0], centre_px, unit, row[4], icon)
		var drawn := {"id": ids[i], "kind": kind, "count": count, "rect": placed[i]}
		if wish != "":
			drawn["wish"] = wish
		_badges_drawn.append(drawn)
	_hide_badges(clusters.size())
	_lift_crowns(camera, unit, to_output, rows, masks, placed)
	return masks


## Records in _badge_lifts, for every VIP-marked passenger, how far over its row
## anchor its crown must stand to clear the placed badges it would sit on: a
## badge, whoever anchors it, that the crown (VipMarker.CROWN_PX square, over
## the row it stands on) overlaps. The crown then stands over the badge's top
## with the row's gap.
func _lift_crowns(
	camera: Camera3D,
	unit: float,
	to_output: float,
	rows: Dictionary,
	masks: Dictionary,
	placed: Array
) -> void:
	if placed.is_empty():
		return
	var forward := -camera.global_basis.z
	for id: int in _nodes:
		var node: Node3D = _nodes[id]
		if not node.get_meta(&"vip", false):
			continue
		var base: Vector2
		var lift: float
		if rows.has(id):
			base = rows[id][1]
			lift = rows[id][2]
		else:
			var at := NeedIcons.row_anchor(node, node.get_meta(&"_bubble") as Label3D, camera, unit)
			var world: Vector3 = node.global_transform * (at[0] as Vector3)
			if (world - camera.global_position).dot(forward) <= camera.near:
				continue
			base = camera.unproject_position(world) * to_output
			lift = at[1]
		var stands := lift + _row_height_px(id, node, masks.get(id, 0))
		var crown := Rect2(
			Vector2(base.x - VipMarker.CROWN_PX / 2.0, base.y - stands - VipMarker.CROWN_PX),
			Vector2.ONE * VipMarker.CROWN_PX
		)
		for rect: Rect2 in placed:
			if rect.intersects(crown):
				var over := base.y - rect.position.y + NeedIcons.GAP_PX
				_badge_lifts[id] = maxf(_badge_lifts.get(id, 0.0), over)


## The needs of `node` the overlay shows this frame: only its mode's need,
## none with no need mode on.
func _shown_kinds(node: Node3D) -> Array:
	var kinds: Array = node.get_meta(&"need_kinds", [])
	return kinds.filter(func(kind: int) -> bool: return kind == _only_need)


## The screen height `node`'s drawn icon row takes with the gap over it (what
## VipMarker lifts the crown by), from the needs a badge does not mask, or 0.
func _row_height_px(id: int, node: Node3D, mask: int) -> float:
	var row := 0.0
	for kind: int in _shown_kinds(node):
		if mask & (1 << kind) == 0:
			row = NeedIcons.ICON_PX
	if _wishing(id, node) and not _wish_masked.has(id):
		row = WishIconView.WISH_PX
	return row + NeedIcons.GAP_PX if row > 0.0 else 0.0


## What a badge is kept clear of: the speech bubbles kept on screen, the
## icons and wish bubbles still drawn (each row closed up past its masked
## icons, as NeedIcons.layout() draws it) and the station captions shown (as
## the last frame placed them; MissMarkers draws after this pass), in screen
## pixels.
func _badge_obstacles(rows: Dictionary, masks: Dictionary, screen: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for rect in _markers.placed_captions():
		if screen.intersects(rect):
			out.append(rect)
	for e: Dictionary in _bubble_entries:
		var rect: Rect2 = e["rect"]
		var bubble := (_nodes[e["id"]] as Node3D).get_meta(&"_bubble") as Label3D
		if bubble.visible and screen.intersects(rect):
			out.append(rect)
	var icon := Vector2.ONE * NeedIcons.ICON_PX
	var wish := Vector2.ONE * WishIconView.WISH_PX
	for id: int in rows:
		var row: Array = rows[id]
		var mask: int = masks.get(id, 0)
		var kept := 0
		for kind: int in _shown_kinds(_nodes[id] as Node3D):
			if mask & (1 << kind) == 0:
				kept += 1
		var wishing: bool = row[3] and not _wish_masked.has(id)
		for j in kept:
			var centre: Vector2 = row[1] + NeedIcons.icon_centre_px(j, kept, wishing, row[2])
			out.append(Rect2(centre - icon / 2.0, icon))
		if wishing:
			var centre: Vector2 = row[1] + NeedIcons.wish_centre_px(kept, row[2])
			out.append(Rect2(centre - wish / 2.0, wish))
	return out


## Adds to `out` the screen rect (output pixels) of every drawn passenger's
## head, from the top of the head as drawn (NeedIcons.head_centre() moved
## NeedIcons.HEAD_RADIUS_M along the camera's up, standing, seated or
## reclined, the top the icon row keeps its gap over) HEAD_RECT_M down and as
## wide, so a badge's dodge does not land on a head (board 769f210d: a badge
## shifted down onto a seated row's heads).
## Heads nearer than the camera's near plane or off screen are left out, and
## a rect is never wider than HEAD_RECT_MAX_PX, since size over depth grows
## without bound near the lens (anti-pattern a-screen-rectangle-measured-from-
## a-3d-point-as-size-depth-gr).
func _add_head_rects(
	out: Array[Rect2], camera: Camera3D, unit: float, to_output: float, screen: Rect2
) -> void:
	var forward := -camera.global_basis.z
	for id: int in _nodes:
		var node: Node3D = _nodes[id]
		if not node.visible:
			continue
		var centre: Vector3 = node.global_transform * NeedIcons.head_centre(node)
		var top := centre + camera.global_basis.y * NeedIcons.HEAD_RADIUS_M
		var depth := (top - camera.global_position).dot(forward)
		if depth <= camera.near:
			continue
		var side := minf(HEAD_RECT_M / (depth * unit), HEAD_RECT_MAX_PX)
		var at := camera.unproject_position(top) * to_output
		var rect := Rect2(at - Vector2(side / 2.0, 0.0), Vector2(side, side))
		if screen.intersects(rect):
			out.append(rect)


## Pooled badge `i`, made when the pool is short.
func _badge(i: int) -> Sprite3D:
	while _badges.size() <= i:
		var badge := NeedCluster.make_badge()
		badge.name = "NeedBadge%d" % _badges.size()
		_badge_root.add_child(badge)
		_badges.append(badge)
	return _badges[i]


## Hides the pooled badges from number `from` on.
func _hide_badges(from: int) -> void:
	for i in range(from, _badges.size()):
		_badges[i].visible = false


## The passenger drawn nearest a screen point within PICK_RADIUS_PX, or 0.
func pick(camera: Camera3D, screen: Vector2) -> int:
	var best := 0
	var best_px := PICK_RADIUS_PX
	for id in _nodes:
		var at: Vector3 = (_nodes[id] as Node3D).position + Vector3(0.0, 1.0, 0.0)
		if camera.is_position_behind(at):
			continue
		var px := camera.unproject_position(at).distance_to(screen)
		if px < best_px:
			best = id
			best_px = px
	return best


## The passenger whose drawn body the click ray at a screen point passes through,
## or 0: the nearest axis within BODY_RADIUS_M of the ray, the body being the
## capsule round the line from feet to head, in world space, so the reach is the
## same at every zoom and angle. Tighter than pick(), for a click that also
## meets a built item.
func pick_body(camera: Camera3D, screen: Vector2) -> int:
	var best := 0
	var best_m := INF
	var from := camera.project_ray_origin(screen)
	var to := from + camera.project_ray_normal(screen) * BODY_PICK_RANGE_M
	for id in _nodes:
		var feet: Vector3 = (_nodes[id] as Node3D).position
		var head := feet + Vector3(0.0, BODY_HEIGHT_M, 0.0)
		var closest := Geometry3D.get_closest_points_between_segments(from, to, feet, head)
		var gap_m := closest[0].distance_to(closest[1])
		if gap_m <= BODY_RADIUS_M and gap_m < best_m:
			best = id
			best_m = gap_m
	return best


func _on_ticked(tick: int) -> void:
	var hitch_t0 := Time.get_ticks_usec()
	if _last_sync_tick >= 0 and tick < _last_sync_tick:
		_pending_flush = false
		_pending_poses.clear()
	_last_sync_tick = tick
	var stepping := clock != null and clock.is_stepping_frame()
	sync(not stepping)
	if stepping:
		_pending_flush = true
	HitchLog.add_span(HitchLog.Span.PAX_VIEWS, Time.get_ticks_usec() - hitch_t0)


func _on_frame_flushed(_tick: int) -> void:
	if _pending_flush:
		var hitch_t0 := Time.get_ticks_usec()
		_pending_flush = false
		_flush_visuals()
		HitchLog.add_span(HitchLog.Span.PAX_VIEWS, Time.get_ticks_usec() - hitch_t0)


func _on_loaded(ok: bool) -> void:
	if ok:
		snap()


## Whether passenger `p` is drawn: false once they have boarded, and once a
## missed passenger has lingered out, when their body goes back to the pool.
func shows(p: Passenger) -> bool:
	return _visible(p)


func _visible(p: Passenger) -> bool:
	if p.stage == Passenger.Stage.MADE or p.stage == Passenger.Stage.ON_BUS:
		return false
	if p.is_arriving() and p.arrival_done:
		return false
	if p.stage == Passenger.Stage.MISSED:
		if p.missed_phase != Passenger.MissedPhase.NONE:
			return p.missed_phase != Passenger.MissedPhase.DONE
		return sim.tick - p.outcome_tick <= MISSED_LINGER_TICKS
	return true


func _is_shown_id(id: int) -> bool:
	if sim == null:
		return false
	var p := sim.get_passenger(id)
	return p != null and _visible(p)


func _sync_follow_anchor() -> void:
	if selected_id != 0 and _nodes.has(selected_id):
		var pos: Vector3
		if _prev.has(selected_id) and _cur.has(selected_id):
			var alpha := clock.alpha if clock != null else 1.0
			pos = (_prev[selected_id] as Vector3).lerp(_cur[selected_id] as Vector3, alpha)
		else:
			pos = (_nodes[selected_id] as Node3D).position
		follow_anchor.position = pos
		_ring.position = pos + Vector3(0.0, 0.05, 0.0)
		_ring.visible = true
		return
	if selected_id != 0 and sim != null:
		var p := sim.get_passenger(selected_id)
		if p != null and _visible(p):
			var pos := draw_position(p)
			follow_anchor.position = pos
			_ring.position = pos + Vector3(0.0, 0.05, 0.0)
			_ring.visible = false
			return
	_ring.visible = false


## A node of the passenger's body (PassengerLooks.body_of), from the pool when
## one is free, painted with the passenger's clothing tint.
func _take(p: Passenger) -> Node3D:
	var body := PassengerLooks.body_of(p.id, p.variant)
	var free: Array = _pool[body]
	if not free.is_empty():
		var reused: Node3D = free.pop_back()
		reused.visible = true
		PassengerLooks.paint_body(reused, body, PassengerLooks.tint_of(p.id))
		return reused
	var node := PassengerLooks.SCENES[body].instantiate() as Node3D
	node.set_meta(&"variant", p.variant)
	node.set_meta(&"body", body)
	node.set_meta(&"_anim_player", node.get_node("AnimationPlayer"))
	NeedIcons.find_head(node)
	PassengerLooks.paint_body(node, body, PassengerLooks.tint_of(p.id))
	var bubble := CaptionFont.apply(Label3D.new())
	bubble.name = "Bubble"
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.no_depth_test = true
	bubble.render_priority = BUBBLE_PRIORITY
	bubble.outline_render_priority = BUBBLE_PRIORITY - 1
	bubble.font_size = 56
	bubble.outline_size = 14
	bubble.pixel_size = 0.006
	bubble.position = Vector3(0.0, BUBBLE_HEIGHT, 0.0)
	bubble.visible = false
	node.add_child(bubble)
	node.set_meta(&"_bubble", bubble)
	for sprite_name in NeedIcons.SPRITES:
		node.add_child(NeedIcons.make_sprite(sprite_name))
	node.add_child(WishIconView.make_sprite())
	node.add_child(VipMarker.make_sprite())
	var fade := ClipCrossfade.new()
	fade.name = "ClipCrossfade"
	var skeleton := node.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	skeleton.add_child(fade)
	skeleton.move_child(fade, 0)
	node.set_meta(&"crossfade", fade)
	add_child(node)
	return node


func _release(id: int) -> void:
	var node: Node3D = _nodes[id]
	node.visible = false
	(node.get_node("AnimationPlayer") as AnimationPlayer).stop()
	var fade: ClipCrossfade = node.get_meta(&"crossfade")
	fade.stop()
	fade.drawn = false
	node.set_meta(&"clip", "")
	node.set_meta(&"icon_seated", false)
	node.set_meta(&"icon_reclined", false)
	node.set_meta(&"icon_rise", NeedIcons.Rise.NONE)
	if node.get_meta(&"_icons_drawn", false):
		NeedIcons.layout(node, node.get_meta(&"_bubble") as Label3D, null, 0.0, false, 0, false)
	node.remove_meta(&"_icons_drawn")
	_sync_bubble_text(node.get_meta(&"_bubble") as Label3D, "")
	node.set_meta(&"annoyed", false)
	VipMarker.mark(node, false)
	_pool[node.get_meta(&"body")].append(node)
	_nodes.erase(id)
	_offsets.erase(id)
	_seats.erase(id)
	_lanes.erase(id)
	_prev_lanes.erase(id)
	_sit_off.erase(id)
	ActivityPoses.dress(node, 0.0, 0.0)
	DiningPose.apply(node, DiningPose.Kind.NONE, 0.0, 0)
	RepackPose.apply(node, 0.0, 0.0, 0)
	PassengerFidgetPose.reset(node)
	_fidgets.erase(id)
	umbrellas.release(id, node, _props)
	_props.release(id)
	_turns.release(id)
	_setoffs.erase(id)
	_prev.erase(id)
	_cur.erase(id)
	_stages.erase(id)
	_odometers.erase(id)
	_flush_stages.erase(id)
	_flush_odometers.erase(id)
	_pending_poses.erase(id)
	node.remove_meta(&"_act_dressed")
	node.remove_meta(&"_vis_key")
	node.remove_meta(&"_turn_steady")
	node.remove_meta(&"_clip_unapplied")
	if _checked_bags != null:
		_checked_bags.release(id)
	need_clusters.forget(id)
	wish_clusters.forget(id)


## Computes [face, clip, base, moving, seat_pose, activity,
## at_gate, at_cafe, at_stall, washing, held, step_moved].
func _compute_pose(node: Node3D, p: Passenger) -> Array:
	var face := NAN
	var clip := "idle"
	var base := 1.0
	var outside := (
		p.stage == Passenger.Stage.APRON
		or p.stage == Passenger.Stage.SPAWNED
		or p.missed_walking_outside()
		or p.walking_outside()
	)
	var moving := (outside and p.apron_mm < p.apron_total_mm()) or p.is_moving()
	var mm := PassengerSim.RUN_MM if p.late else PassengerSim.WALK_MM
	if sim.is_rain_hurrying(p):
		mm = roundi(float(mm) * PassengerSim.RAIN_HURRY_MULT)
	var activity := ActivityPoses.kind(sim, p)
	var showering := activity == ActivityPoses.Kind.SHOWER
	var drawn_step := _at_security(p) or StallCarry.in_doorway(p) or showering
	if drawn_step or _up_with_roller(p, activity):
		mm = roundi((_cur[p.id] - _prev[p.id]).length() * 1000.0)
		moving = mm > 0
	elif sim.files.holds(p.id):
		var prev_odo: int = (
			_flush_odometers.get(p.id, p.odometer_mm)
			if _in_deferred_flush
			else _odometers.get(p.id, p.odometer_mm)
		)
		mm = maxi(p.odometer_mm - prev_odo, 0)
		moving = mm > 0
	var held := 0
	var seat_pose := StageKinds.pose(p.stage)
	if activity != ActivityPoses.Kind.NONE:
		seat_pose = ActivityPoses.pose(sim, p)
	var stop := p.stage == Passenger.Stage.CAFE_TO_SEAT and not p.is_moving()
	if p.stage == Passenger.Stage.MISSED and p.missed_phase == Passenger.MissedPhase.PAUSE:
		stop = true
	if not moving and seat_pose == StageKinds.Pose.UPRIGHT and not _snapping and not stop:
		var ld: Vector3 = _lanes.get(p.id, Vector3.ZERO) - _prev_lanes.get(p.id, Vector3.ZERO)
		var drawn_mm := roundi((_cur[p.id] - _prev[p.id] - ld).length() * 1000.0)
		if drawn_mm >= 15 and activity == ActivityPoses.Kind.NONE:
			mm = drawn_mm
			moving = true
	match seat_pose:
		StageKinds.Pose.SITTING_DOWN:
			held = SitHold.held_ticks(_props, sim, p)
			clip = "sit_down" if ActivityPoses.clip_ticks(sim, p) >= held else "idle"
			if clip == "sit_down":
				var sit_ticks := SitHold.sit_ticks(sim, p) - held
				base = SIT_CLIP_SECONDS / (sit_ticks / float(SimClock.TICK_RATE))
		StageKinds.Pose.SEATED:
			clip = "sit_idle"
		StageKinds.Pose.STANDING_UP:
			clip = "stand_up"
			base = SIT_CLIP_SECONDS / (PassengerSim.STAND_UP_TICKS / float(SimClock.TICK_RATE))
	if moving:
		var body: int = node.get_meta(&"body")
		var sim_mps := mm * SimClock.TICK_RATE / 1000.0
		var exit_scan := (
			SecurityLooks.in_basic_scan(sim, p)
			and p.security_work <= SecurityLooks.BASIC_EXIT_WALK_TICKS
		)
		var running := p.late and not SecurityLooks.putting_in(sim, p) and not exit_scan
		clip = "run" if running else "walk"
		base = (
			sim_mps
			/ (PassengerLooks.CLIP_RUN_MPS[body] if running else PassengerLooks.CLIP_WALK_MPS[body])
		)
	var washing := showering and not moving and ActivityPoses.washing(sim, p)
	if washing:
		clip = "shower"
	var where := StageKinds.location(p.stage)
	var stepping_off := seat_pose == StageKinds.Pose.STANDING_UP and moving
	var at_gate := where == StageKinds.Location.GATE_SEAT and p.seat_object != 0
	var at_cafe := (
		where == StageKinds.Location.FACILITY_SEAT
		and not stepping_off
		and sim.cafes.seat_facing(p) != Vector2i.ZERO
	)
	var at_stall := (
		where == StageKinds.Location.FACILITY_SEAT and sim.toilets.use_facing(p) != Vector2i.ZERO
	)
	var staying := activity != ActivityPoses.Kind.NONE and not stepping_off
	node.set_meta(&"seated", at_gate or at_cafe or at_stall or staying)
	var works := (
		SecurityLooks.face(sim, p)
		if p.stage == Passenger.Stage.SECURITY or p.stage == Passenger.Stage.SECURITY_QUEUE
		else Vector2.ZERO
	)
	node.set_meta(&"faces", works != Vector2.ZERO)
	face = _pose_face(p, moving, at_gate, at_cafe, at_stall, staying, works)
	var step_moved := (
		_cur.has(p.id)
		and _prev.has(p.id)
		and (_cur[p.id] as Vector3).distance_to(_prev[p.id] as Vector3) >= 0.001
	)
	var flags := int(moving) | (int(at_gate) << 1) | (int(at_cafe) << 2) | (int(at_stall) << 3)
	flags |= (int(washing) << 4) | (int(step_moved) << 5)
	return [face, clip, base, seat_pose, activity, flags, held]


func _pose_face(
	p: Passenger,
	moving: bool,
	at_gate: bool,
	at_cafe: bool,
	at_stall: bool,
	staying: bool,
	works: Vector2,
) -> float:
	var quiet_move := (
		moving and not (at_gate or at_cafe or at_stall or staying or sim.files.waiters.at_spot(p))
	)
	if quiet_move and works == Vector2.ZERO:
		return NAN
	var dir := Vector2.ZERO
	if at_gate:
		var chair := sim.grid.get_object(p.seat_object)
		var front := (
			TerminalLayout.seat_front_of(chair.get("def", &""), chair.get("facing", 0))
			if not chair.is_empty()
			else p.seat_front - p.seat_cell
		)
		dir = Vector2(front)
	elif at_cafe:
		dir = Vector2(sim.cafes.seat_facing(p))
	elif at_stall:
		dir = Vector2(sim.toilets.use_facing(p))
	elif staying:
		dir = ActivityPoses.facing(sim, p)
	elif works != Vector2.ZERO:
		dir = works
	else:
		var shop_face := sim.shops.browse_facing(p)
		if shop_face != Vector2i.ZERO:
			dir = Vector2(shop_face)
		else:
			var cafe_face := sim.cafes.counter_facing(p) if not moving else Vector2i.ZERO
			if cafe_face != Vector2i.ZERO:
				dir = Vector2(cafe_face)
			else:
				var ent_face := EntranceLooks.face(sim, p) if not moving else Vector2.ZERO
				if ent_face != Vector2.ZERO:
					dir = Vector2(ent_face)
				elif not moving and StageKinds.is_pickup_wait(p.stage):
					return 0.0
				elif not moving and p.stage == Passenger.Stage.AT_CLAIM and p.claim_carousel > 0:
					var rec := sim.grid.get_object(p.claim_carousel)
					if not rec.is_empty() and StringName(rec["def"]) == BeltShaper.CLAIM_CAROUSEL:
						var fp := BuildCatalog.get_def(BeltShaper.CLAIM_CAROUSEL).footprint(
							rec["anchor"], rec["facing"]
						)
						if not fp.is_empty():
							var sum := Vector2.ZERO
							for cell in fp:
								sum += Vector2(cell)
							var ahead := sum / float(fp.size()) - Vector2(p.at)
							if ahead.length_squared() > 0.001:
								dir = ahead
				elif not moving and p.bin_detour_bin > 0 and p.bin_detour_end > 0:
					var bin_rec := sim.grid.get_object(p.bin_detour_bin)
					if not bin_rec.is_empty() and bin_rec["anchor"] != p.at:
						dir = Vector2(bin_rec["anchor"] - p.at)
	if dir == Vector2.ZERO and sim.files.waiters.at_spot(p):
		dir = walk_heading(p)
	return atan2(dir.x, dir.y) if dir != Vector2.ZERO else NAN


## Applies heavy visual/scene updates (clip, dress, poses, bubbles, icons) once per flush.
func _apply_pose_visuals(node: Node3D, p: Passenger, info: Array, built: Dictionary) -> void:
	var clip: String = info[1]
	var base: float = info[2]
	var seat_pose: StageKinds.Pose = info[3]
	var activity: ActivityPoses.Kind = info[4]
	var flags: int = info[5]
	var tick_now := float(sim.tick) if sim != null else _now()
	var can_sit := (flags & 14) != 0 or activity == ActivityPoses.Kind.SEAT
	var seated := seat_pose == StageKinds.Pose.SEATED
	node.set_meta(&"icon_seated", seated and can_sit)
	node.set_meta(&"icon_reclined", seated and activity == ActivityPoses.Kind.RECLINE)
	var rise := NeedIcons.Rise.NONE
	var rising := seat_pose == StageKinds.Pose.STANDING_UP and clip == NeedIcons.RISE_CLIP
	var sinking := seat_pose == StageKinds.Pose.SITTING_DOWN and clip == NeedIcons.SINK_CLIP
	if rising or sinking:
		if activity == ActivityPoses.Kind.RECLINE:
			rise = NeedIcons.Rise.RECLINE
		elif can_sit:
			rise = NeedIcons.Rise.SEAT
	node.set_meta(&"icon_rise", rise)
	if activity == ActivityPoses.Kind.RECLINE or activity == ActivityPoses.Kind.SHOWER:
		node.set_meta(&"_act_dressed", true)
		var r := ActivityPoses.recline(sim, p)
		ActivityPoses.dress(node, r, ActivityPoses.foam(sim, p), ActivityPoses.bare(sim, p))
	elif node.get_meta(&"_act_dressed", false):
		node.remove_meta(&"_act_dressed")
		ActivityPoses.dress(node, 0.0, 0.0, false)
	var dining_kind := DiningPose.Kind.NONE
	var dining_amount := 0.0
	if (flags & 4) != 0 and seated:
		var visit := sim.cafes.visit_of(p.id)
		if visit != null:
			dining_kind = DiningPose.kind_for(StringName(visit.piece.get("def", &"")))
			dining_amount = DiningPose.seated_weight(sim, p, visit)
	if dining_kind != DiningPose.Kind.NONE or node.has_meta(&"dining_pose"):
		DiningPose.apply(node, dining_kind, dining_amount, p.id)
	var repack_amount := 0.0
	if p.stage == Passenger.Stage.SECURITY or node.has_meta(&"repack_pose"):
		repack_amount = RepackPose.weight_for(p)
		RepackPose.apply(node, repack_amount, tick_now, p.id)
	var had_fidget := _fidgets.has(p.id)
	var fidget_rec: Dictionary = _fidgets[p.id] if had_fidget else {}
	if not had_fidget and (p.stage == Passenger.Stage.TO_EXIT or p.stage == Passenger.Stage.APRON):
		var prev_stage: int = (
			_flush_stages.get(p.id, -1) if _in_deferred_flush else _stages.get(p.id, -1)
		)
		if prev_stage != -1:
			fidget_rec["stage"] = prev_stage
	PassengerFidgetPose.sync_passenger(
		sim,
		_props,
		node,
		p,
		fidget_rec,
		tick_now,
		(flags & 1) != 0 or ((flags & 32) != 0 and not _snapping),
		clip,
		seat_pose,
		activity,
		(flags & 4) != 0,
		(flags & 8) != 0,
		dining_amount,
		repack_amount,
		_snapping
	)
	if _keep_fidget_record(node, fidget_rec):
		_fidgets[p.id] = fidget_rec
	elif had_fidget:
		_fidgets.erase(p.id)
	node.set_meta(&"base_speed", base)
	var player := node.get_meta(&"_anim_player") as AnimationPlayer
	var was: String = node.get_meta(&"clip", "")
	var changed := was != clip
	var fade: ClipCrossfade = node.get_meta(&"crossfade")
	if fade.get_index() != 0:
		fade.get_parent().move_child(fade, 0)
	var seat_clip := seat_pose in [StageKinds.Pose.SITTING_DOWN, StageKinds.Pose.STANDING_UP]
	if changed:
		node.remove_meta(&"_clip_unapplied")
		node.set_meta(&"clip", clip)
		if was != "":
			fade.begin(tick_now)
		else:
			fade.stop()
		player.play(clip)
		if (flags & 16) != 0:
			var length := player.get_animation(clip).length
			player.seek(fposmod(ActivityPoses.wash_seconds(sim, p), length), true)
		elif not (seat_clip and (flags & 1) == 0):
			if clock != null and clock.paused:
				player.seek(0.0, true)
			else:
				node.set_meta(&"_clip_unapplied", true)
	if seat_clip and (flags & 1) == 0:
		var at := maxi(ActivityPoses.clip_ticks(sim, p) - int(info[6]), 0) * SimClock.STEP * base
		if changed:
			player.seek(at, true)
		elif player.current_animation == clip:
			var slack := (
				(SEEK_SLACK_TICKS + (clock.speed_multiplier() if clock != null else 1.0))
				* SimClock.STEP
				* base
			)
			if absf(player.current_animation_position - at) > slack:
				player.seek(at, true)
	var rv := sim.grid.route_version() if sim.grid != null else -1
	var f_rev := int(sim.flights._revision) if sim.flights != null else 0
	var wish_state := sim.shops.visit_wish_state(p.id)
	var wait_ent := sim.entrance.waiting(p.id) if p.stage == Passenger.Stage.SPAWNED else false
	var annoyed := not p.is_done() and PassengerSim.is_annoyed(p)
	var vis_key := [
		p.stage,
		p.stuck,
		p.late,
		annoyed,
		p.missed_phase,
		p.station,
		p.security_phase,
		p.security_work > 0,
		sim.tick >= p.boarding_tick,
		p.hunger >= CafeSim.HUNGRY_AT,
		p.toilet_need >= ToiletSim.NEED_AT,
		BoredomSim.is_bored(p),
		wish_state,
		wait_ent,
		sim.env_revision,
		sim._staff_duty_rev,
		rv,
		f_rev,
	]
	var speech := ""
	var late := MoodTint.is_late(p)
	if node.get_meta(&"_vis_key", []) == vis_key:
		speech = String(node.get_meta(&"speech", ""))
		if SecuritySearchReasons.is_bubble_text(speech):
			_has_search_bubble = true
	else:
		node.set_meta(&"_vis_key", vis_key)
		speech = sim.bubble_text(p)
		if SecuritySearchReasons.is_bubble_text(speech):
			_has_search_bubble = true
		node.set_meta(&"speech", speech)
		node.set_meta(&"late", late)
		node.set_meta(&"annoyed", annoyed)
		var wish := WishIconView.read(sim.shops, p)
		NeedIcons.show_needs(node, NeedIcons.shown(p, wish[1] != WishTable.State.NONE, built))
		WishIconView.show_wish(node, wish)
		if node.get_meta(&"needs", 0) > 0 or node.get_meta(&"wish", "") != "":
			node.set_meta(&"_icons_drawn", true)
			_any_icons_drawn = true
	node.set_meta(
		&"bubble_rank",
		(
			BubbleDeclutter.rank_of(sim, p)
			if (speech != "" or late) and p.station != 0
			else BubbleDeclutter.NO_QUEUE
		)
	)


## The sim time now, in ticks, as frames draw it.
func _now() -> float:
	if clock != null:
		return clock.tick + clock.alpha
	return float(sim.tick) if sim != null else 0.0


## Turns a view one tick toward what it faces now (PassengerTurns): a seated
## passenger, or one facing its work at security, faces `face`; any other
## faces the step it was drawn over this tick, or `face` when it did not move,
## or keeps the facing it had. A view just taken, or snapped, faces it at once,
## and so does one stepping into, using or leaving a toilet stall: its bags are
## kept clear of the partitions and the door for a body facing its step
## (StallCarry), and one turning over 0.3 s swept them through a partition
## (test_carry_in_stall). A lane passenger from UNPACK until it walks into the
## arch is drawn with SecurityLooks.setoff_yaw() instead, and the turn record
## is placed on it each tick, so the turn after it starts from there.
func _turn(node: Node3D, p: Passenger, face: float) -> void:
	var alpha := clock.alpha if clock != null else 1.0
	var from := NAN
	if _setoffs.has(p.id):
		from = (_setoffs[p.id] as Vector3).z
	elif _turns.has(p.id) and not _snapping:
		# The yaw it has as the set-off starts, kept as the turn's start.
		from = _turns.drawn(p.id, 1.0)
	var setoff := SecurityLooks.setoff_yaw(sim, p, from)
	if not is_nan(setoff):
		var before := setoff
		if _turns.has(p.id) and not _snapping:
			before = _turns.drawn(p.id, 1.0)
		_turns.place(p.id, setoff)
		if is_nan(from):
			from = SecurityLooks.arrival_yaw(sim, p)
		_setoffs[p.id] = Vector3(before, setoff, from)
		node.rotation.y = lerp_angle(before, setoff, alpha)
		return
	_setoffs.erase(p.id)
	var lane_delta: Vector3 = _lanes.get(p.id, Vector3.ZERO) - _prev_lanes.get(p.id, Vector3.ZERO)
	var step: Vector3 = _cur[p.id] - _prev[p.id] - lane_delta
	var heading := walk_heading(p)
	var keep := atan2(heading.x, heading.y) if heading != Vector2.ZERO else node.rotation.y
	var target := _turns.target(p.id, keep)
	if _turn_locked(node) and not is_nan(face):
		target = face
	elif step.length() > 0.001 and not _snapping:
		target = atan2(step.x, step.z)
	elif not is_nan(face):
		target = face
	if _snapping or not _turns.has(p.id) or _in_stall(p):
		_turns.place(p.id, target)
	else:
		_turns.step(p.id, target)
	node.rotation.y = _turns.drawn(p.id, alpha)


## Moves a passenger's drawn offset at security one tick's walk toward its
## target (SecurityLooks.target_offset), or sets it there while it sets off
## from the tray table into the arch (SecurityLooks.setting_off()): set from
## how far it has walked, so it is the same for a view first drawn then.
func _chase(p: Passenger) -> void:
	if (
		p.stage != Passenger.Stage.SECURITY
		and p.stage != Passenger.Stage.SECURITY_QUEUE
		and p.stage != Passenger.Stage.CHECKIN
		and not _offsets.has(p.id)
	):
		return
	var target := SecurityLooks.target_offset(sim, p)
	var now: Vector3 = _offsets.get(p.id, Vector3.ZERO)
	now = now.move_toward(target, PassengerSim.WALK_MM / 1000.0)
	if SecurityLooks.setting_off(sim, p) or SecurityLooks.in_basic_scan(sim, p):
		now = target
	if now == Vector3.ZERO:
		_offsets.erase(p.id)
	else:
		_offsets[p.id] = now


## Moves a passenger's drawn activity step toward ActivityPoses.offset() by
## at most a walking step: exactly onto it while the stay eases in and out.
func _chase_seat(p: Passenger) -> void:
	if p.stage != Passenger.Stage.SHOP_BROWSE and not _seats.has(p.id):
		return
	var target := ActivityPoses.offset(sim, p)
	var now: Vector3 = _seats.get(p.id, Vector3.ZERO)
	now = now.move_toward(target, PassengerSim.WALK_MM / 1000.0)
	if now == Vector3.ZERO:
		_seats.erase(p.id)
	else:
		_seats[p.id] = now


func _turn_step(node: Node3D, p: Passenger) -> void:
	var er := sim.env_revision if sim != null else -1
	var steady_stage := (
		p.stage == Passenger.Stage.SEATED
		or p.stage == Passenger.Stage.CAFE_SEATED
		or p.stage == Passenger.Stage.TOILET_USE
		or p.stage == Passenger.Stage.STANDING
		or p.stage == Passenger.Stage.CHECKIN_QUEUE
		or p.stage == Passenger.Stage.CAFE_QUEUE
		or p.stage == Passenger.Stage.CAFE_ORDER
	)
	var lane_delta: Vector3 = _lanes.get(p.id, Vector3.ZERO) - _prev_lanes.get(p.id, Vector3.ZERO)
	var step_sq: float = (_cur[p.id] - _prev[p.id] - lane_delta).length_squared()
	if (
		steady_stage
		and not _snapping
		and not p.is_moving()
		and p.bin_detour_bin == 0
		and step_sq <= 0.000001
		and not _setoffs.has(p.id)
		and _turns.has(p.id)
		and absf(angle_difference(_turns.drawn(p.id, 0.0), _turns.drawn(p.id, 1.0))) < 1e-6
		and absf(angle_difference(node.rotation.y, _turns.drawn(p.id, 1.0))) < 1e-6
		and node.get_meta(&"_turn_steady", []) == [p.stage, p.seat_object, p.station, p.at, er]
	):
		return
	var works := (
		SecurityLooks.face(sim, p)
		if p.stage == Passenger.Stage.SECURITY or p.stage == Passenger.Stage.SECURITY_QUEUE
		else Vector2.ZERO
	)
	node.set_meta(&"faces", works != Vector2.ZERO)
	var where := StageKinds.location(p.stage)
	var at_gate := where == StageKinds.Location.GATE_SEAT and p.seat_object != 0
	var at_cafe := false
	var at_stall := false
	var staying := false
	var outside := (
		p.stage == Passenger.Stage.APRON
		or p.stage == Passenger.Stage.SPAWNED
		or p.missed_walking_outside()
		or p.walking_outside()
	)
	var moving := (outside and p.apron_mm < p.apron_total_mm()) or p.is_moving()
	if not (outside and p.apron_mm < p.apron_total_mm()) and sim.files.holds(p.id):
		var prev_odo: int = _odometers.get(p.id, p.odometer_mm)
		moving = maxi(p.odometer_mm - prev_odo, 0) > 0
	if where == StageKinds.Location.FACILITY_SEAT or p.stage == Passenger.Stage.SHOP_BROWSE:
		var activity := ActivityPoses.kind(sim, p)
		var seat_pose := (
			ActivityPoses.pose(sim, p)
			if activity != ActivityPoses.Kind.NONE
			else StageKinds.pose(p.stage)
		)
		var stepping_off := seat_pose == StageKinds.Pose.STANDING_UP and moving
		at_cafe = (
			where == StageKinds.Location.FACILITY_SEAT
			and not stepping_off
			and sim.cafes.seat_facing(p) != Vector2i.ZERO
		)
		at_stall = (
			where == StageKinds.Location.FACILITY_SEAT
			and sim.toilets.use_facing(p) != Vector2i.ZERO
		)
		staying = activity != ActivityPoses.Kind.NONE and not stepping_off
	node.set_meta(&"seated", at_gate or at_cafe or at_stall or staying)
	_turn(node, p, _pose_face(p, moving, at_gate, at_cafe, at_stall, staying, works))
	if (
		steady_stage
		and not _snapping
		and not moving
		and p.bin_detour_bin == 0
		and step_sq <= 0.000001
		and not _setoffs.has(p.id)
	):
		node.set_meta(&"_turn_steady", [p.stage, p.seat_object, p.station, p.at, er])
	else:
		node.remove_meta(&"_turn_steady")


func _keep_fidget_record(node: Node3D, rec: Dictionary) -> bool:
	if node.has_meta(&"fidget_pose"):
		return true
	return rec.size() > 3 or not rec.get("moving", false)


func _chase_lane(p: Passenger) -> void:
	if not p.is_moving() and p.apron.is_empty():
		if _lanes.has(p.id):
			_lanes.erase(p.id)
		return
	var outdoor := LocalAvoidance.is_outdoor_walker(sim, p)
	var indoor := (
		not outdoor
		and p.is_moving()
		and CorridorLane.WALK_STAGES.has(p.stage)
		and p.path.size() >= 2
		and not p.walking_outside()
		and not (p.collect_tick != 0 and sim.tick < p.collect_tick)
		and not sim.files.waiters.has(p.id)
	)
	if not outdoor and not indoor:
		if _lanes.has(p.id):
			_lanes.erase(p.id)
		return
	var at_stall := indoor and StallCarry.at_or_entering(sim, p)
	var now := Vector3.ZERO if at_stall else CorridorLane.target_offset(sim, p)
	if now == Vector3.ZERO:
		_lanes.erase(p.id)
	else:
		_lanes[p.id] = now


func _at_security(p: Passenger) -> bool:
	return p.stage == Passenger.Stage.SECURITY or p.stage == Passenger.Stage.SECURITY_QUEUE


## Up from its seat with a roller, past its stand-up clip: a sofa or nap pod
## visitor in its up_tail() (standing at the seat for the pick-up, then
## stepping off to its slot cell), or a cafe guest in CAFE_STANDING_UP after
## STAND_UP_TICKS (the pick-up, then the shuffle out, CafeSim.up_ticks()),
## and on the tick it is handed back from that stage, when the shuffle's last
## step is drawn. Its drawn step picks the clip, so it holds still and then
## walks off. A booth guest has stepped out by then and only holds; a guest
## with no roller steps out while it rises, under the stand_up clip.
func _up_with_roller(p: Passenger, activity: ActivityPoses.Kind) -> bool:
	if not ParkRecovery.has_roller(p):
		return false
	var was: int = _flush_stages.get(p.id, -1) if _in_deferred_flush else _stages.get(p.id, -1)
	if was == Passenger.Stage.CAFE_STANDING_UP and p.stage != was:
		return true
	if p.stage == Passenger.Stage.CAFE_STANDING_UP:
		return sim.tick - p.stage_tick >= PassengerSim.STAND_UP_TICKS
	if activity != ActivityPoses.Kind.SEAT and activity != ActivityPoses.Kind.RECLINE:
		return false
	var past_door := sim.tick - p.stage_tick >= ActivityPoses.seat_door(sim, p)
	return past_door and ActivityPoses.pose(sim, p) == StageKinds.Pose.UPRIGHT


## Stepping into, sitting in, or stepping out of a toilet stall.
func _in_stall(p: Passenger) -> bool:
	return (
		StageKinds.facility(p.stage) == StageKinds.Facility.TOILET
		and StageKinds.location(p.stage) == StageKinds.Location.FACILITY_SEAT
	)


## A seated passenger, or one facing its work at security, keeps its rotation.
func _turn_locked(node: Node3D) -> bool:
	return node.get_meta(&"seated", false) or node.get_meta(&"faces", false)
