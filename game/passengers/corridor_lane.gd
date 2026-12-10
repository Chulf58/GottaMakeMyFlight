class_name CorridorLane
extends RefCounted
## Purely visual wall-clamped right-hand corridor lane offset for walking
## passengers (decision passenger-walking-separation-wall-clamped-right-hand-
## corrido) integrated with Layer 3 local avoidance (LocalAvoidance). Walkers
## moving along indoor corridor paths shift slightly to their right so
## opposite-direction walkers pass shoulder-to-shoulder instead of phasing
## through each other, strictly clamped against walls and obstacles and faded
## cleanly to zero at endpoints, turns, doorways, queues, stations, seats,
## scanners, and stalls. Never mutates sim state.

const LANE_OFFSET_M := 0.24
const CLEARANCE_M := 0.50
const TURN_BLEND_M := 2.4
const ENDPOINT_FADE_M := 2.4
const ACTIVITY_DELAY_M := 2.0
const DOOR_EASE_M := DoorSteer.EASE_M + ENDPOINT_FADE_M
const MAX_SLOPE := 0.11
const TAPER_STEP_M := 0.1
const TAPER_STEPS := 22
const TAPER_PROBE_FRACS: Array[float] = [-1.0, -0.7, -0.4, -0.22, 0.22, 0.4, 0.7, 1.0]
const MIN_PATH_MM := 2000
const DOOR_MIN_WEIGHT := 0.35
const CORNER_MIN_WEIGHT := 0.35
const CORNER_DIR_BLEND_M := 1.6
const LEFT_TURN_CAP_FADE_M := 2.8
const LEFT_TURN_ARC_MARGIN := 0.014
const PASS_RIGHT_OFFSET_M := 0.44
const PASS_INNER_OFFSET_M := -0.04
const PASS_OUTER_MARGIN_M := 0.14
const PASS_OUTER_SLOPE := 0.05
const PASS_BUCKET_M := 3.0
const GRID_META_OBS := &"_cl_obs_cache"
const GRID_META_DOORS := &"_cl_door_cache"
const GRID_META_WATCH := &"_cl_watched"

const WALK_STAGES: Array[Passenger.Stage] = [
	Passenger.Stage.TO_CHECKIN,
	Passenger.Stage.TO_SECURITY,
	Passenger.Stage.TO_GATE,
	Passenger.Stage.TO_EXIT,
	Passenger.Stage.MISSED,
	Passenger.Stage.TO_AIRSIDE_EXIT,
	Passenger.Stage.TO_ROAD_EXIT,
]

static var _pass_cache_sim_id := 0
static var _pass_cache_tick := -1
static var _pass_cache_rev := -1
static var _pass_cache_env_rev := -1
static var _pass_cache_count := -1
static var _pass_buckets := {}
static var _pass_by_id := {}
static var _pass_meta := {}


static func clear_cache() -> void:
	_pass_cache_sim_id = 0
	_pass_cache_tick = -1
	_pass_cache_rev = -1
	_pass_cache_env_rev = -1
	_pass_cache_count = -1
	_pass_buckets = {}
	_pass_by_id = {}
	_pass_meta = {}
	LocalAvoidance.clear_cache()


## Desired right-hand corridor or sidewalk lateral offset in world space
## (x, 0, z) for `p` in `sim`, or Vector3.ZERO when excluded, standing,
## stationary, near a door/endpoint, or boxed in.
static func target_offset(sim: PassengerSim, p: Passenger) -> Vector3:
	if sim == null or sim.grid == null or p == null:
		return Vector3.ZERO
	if LocalAvoidance.is_outdoor_walker(sim, p):
		var buckets := _ensure_pass_cache(sim, p)
		return LocalAvoidance.outdoor_offset(sim, p, buckets, _pass_by_id)
	if _excluded(sim, p):
		return Vector3.ZERO
	var buckets := _ensure_pass_cache(sim, p)
	var entry: LocalAvoidance.Entry = _pass_by_id.get(p.id)
	if entry == null or not is_same(entry.pax, p):
		entry = _build_indoor_entry(
			sim,
			p,
			Vector2(sim.grid.origin.x, sim.grid.origin.z),
			_grid_obs_cache(sim.grid),
			_door_list(sim.grid)
		)
	if not entry.eligible:
		return Vector3.ZERO
	return _lateral_offset(sim, p, entry, buckets)


static func _excluded(sim: PassengerSim, p: Passenger) -> bool:
	if sim == null or sim.grid == null or p == null:
		return true
	if p.walking_outside():
		return true
	if not WALK_STAGES.has(p.stage) or not p.is_moving() or p.path.size() < 2:
		return true
	if p.collect_tick != 0 and sim.tick < p.collect_tick:
		return true
	return sim.files.waiters.has(p.id)


static func _endpoint_weight(p: Passenger) -> float:
	var walked_mm := p.seg_mm
	for i in p.path_index:
		walked_mm += Passenger.segment_mm(p.path[i], p.path[i + 1])
	var left_mm := p.remaining_mm()
	if walked_mm + left_mm < MIN_PATH_MM:
		return 0.0
	var start_delay_m := (
		ACTIVITY_DELAY_M
		if p.shop_cooldown > 0 and p.shop_cooldown == p.stage_tick + ShopSim.BROWSE_COOLDOWN_TICKS
		else 0.0
	)
	return (
		smoothstep(start_delay_m, start_delay_m + ENDPOINT_FADE_M, walked_mm / 1000.0)
		* smoothstep(0.0, ENDPOINT_FADE_M, left_mm / 1000.0)
	)


static func _lateral_offset(
	sim: PassengerSim, p: Passenger, entry: LocalAvoidance.Entry, buckets: Dictionary
) -> Vector3:
	var grid := sim.grid
	var a := p.path[p.path_index]
	var b := p.path[p.path_index + 1]
	var seg_dir := entry.seg_dir
	var dir := entry.dir
	var turn_scale := entry.turn_scale
	var right := Vector2(-dir.y, dir.x)
	var pos_local := entry.pos_local
	var env_weight := entry.env_weight
	var base_desired := entry.base_desired
	if base_desired <= 0.001:
		return Vector3.ZERO
	var base_clamped := entry.base_lane
	var pass_turn := smoothstep(0.75, 0.99, turn_scale)
	var desired_dist := base_clamped
	var max_pos := entry.max_pos
	var avoid := LocalAvoidance.indoor_avoid_and_pass(
		sim, p, entry, buckets, p.pace_mm() > PassengerSim.WALK_MM and pass_turn > 0.001
	)
	var obs_cache: Dictionary = {}
	var outer_cap := max_pos
	var outer_clear_all := false
	if avoid.x > 0.001:
		var pass_w := avoid.x * pass_turn
		var oncoming_clear := avoid.y
		var outer_target := max_pos
		obs_cache = _grid_obs_cache(grid)
		outer_cap = _tapered_clamp(
			grid, pos_local, dir, right, outer_target, PASS_OUTER_SLOPE, obs_cache
		)
		outer_clear_all = outer_cap >= outer_target - 1e-4
		var outer_fit := smoothstep(base_desired, base_desired + PASS_OUTER_MARGIN_M, outer_cap)
		var inner_target := PASS_INNER_OFFSET_M * env_weight
		var fallback_target := lerpf(base_clamped, inner_target, oncoming_clear)
		var pass_target := lerpf(fallback_target, outer_cap, outer_fit)
		desired_dist = lerpf(base_clamped, pass_target, pass_w)
	var pos_push := avoid.z
	var neg_pull := avoid.w
	if pos_push > 1e-4 and neg_pull <= 1e-4:
		desired_dist = minf(max_pos, maxf(desired_dist, base_clamped + pos_push))
	elif neg_pull > 1e-4 and pos_push <= 1e-4:
		desired_dist = desired_dist - neg_pull
	elif pos_push > 1e-4 or neg_pull > 1e-4:
		desired_dist = clampf(
			desired_dist + pos_push - neg_pull, -PASS_RIGHT_OFFSET_M * env_weight, max_pos
		)
	var dist := base_clamped
	if (
		(desired_dist >= 0.0 and desired_dist <= base_clamped)
		or (outer_clear_all and desired_dist >= 0.0 and desired_dist <= outer_cap)
	):
		dist = desired_dist
	elif absf(desired_dist - base_clamped) > 1e-4:
		if obs_cache.is_empty():
			obs_cache = _grid_obs_cache(grid)
		dist = _signed_tapered_clamp(grid, pos_local, dir, right, desired_dist, obs_cache)
	if absf(dist) <= 0.001:
		return Vector3.ZERO
	return Vector3(right.x * dist, 0.0, right.y * dist)


static func _signed_tapered_clamp(
	grid: BuildGrid,
	pos_local: Vector2,
	walk_dir: Vector2,
	offset_dir: Vector2,
	desired: float,
	obs_cache := {}
) -> float:
	if desired >= 0.0:
		return _tapered_clamp(grid, pos_local, walk_dir, offset_dir, desired, MAX_SLOPE, obs_cache)
	return -_tapered_clamp(grid, pos_local, walk_dir, -offset_dir, -desired, MAX_SLOPE, obs_cache)


static func _ensure_pass_cache(sim: PassengerSim, p: Passenger = null) -> Dictionary:
	var sim_id := sim.get_instance_id()
	var count := sim._passengers.size()
	var same_env := _pass_cache_sim_id == sim_id and _pass_cache_env_rev == sim.env_revision
	var hit := same_env and _pass_cache_tick == sim.tick and _pass_cache_count == count
	if hit and _pass_cache_rev != sim.revision:
		hit = _pass_cache_matches(sim)
		if hit:
			_pass_cache_rev = sim.revision
	if hit and p != null:
		var cur: LocalAvoidance.Entry = _pass_by_id.get(p.id)
		if cur != null and not _entry_matches(sim, cur, _pass_meta.get(p.id), p):
			hit = false
	if hit:
		return _pass_buckets
	var prev_by_id := _pass_by_id if same_env else {}
	var prev_meta := _pass_meta if same_env else {}
	_pass_cache_sim_id = sim_id
	_pass_cache_tick = sim.tick
	_pass_cache_rev = sim.revision
	_pass_cache_env_rev = sim.env_revision
	_pass_cache_count = count
	_pass_buckets = {}
	_pass_by_id = {}
	_pass_meta = {}
	var grid := sim.grid
	var obs_cache: Dictionary
	var doors: Array
	var grid_ready := false
	var origin2 := Vector2(grid.origin.x, grid.origin.z) if grid != null else Vector2.ZERO
	for q in sim._passengers:
		if _skip_cache(q):
			continue
		var entry: LocalAvoidance.Entry = _reuse_entry(prev_by_id, prev_meta, sim, q)
		if entry == null:
			if not grid_ready:
				obs_cache = _grid_obs_cache(grid) if grid != null else {}
				doors = _door_list(grid) if grid != null else []
				grid_ready = true
			entry = _build_cache_entry(sim, q, origin2, obs_cache, doors)
		if entry == null:
			continue
		entry.seg_mm = q.seg_mm
		entry.path_index = q.path_index
		entry.apron_mm = q.apron_mm
		var key := LocalAvoidance.bucket_key(entry.pos)
		var list: Variant = _pass_buckets.get(key)
		if list == null:
			_pass_buckets[key] = [entry]
		else:
			(list as Array).append(entry)
		_pass_by_id[q.id] = entry
		_pass_meta[q.id] = _meta_of(sim, q)
	return _pass_buckets


static func _pass_cache_matches(sim: PassengerSim) -> bool:
	var active := 0
	for q in sim._passengers:
		if _skip_cache(q):
			continue
		active += 1
		var cur: LocalAvoidance.Entry = _pass_by_id.get(q.id)
		if cur == null or not _entry_matches(sim, cur, _pass_meta.get(q.id), q):
			return false
	return active == _pass_by_id.size()


static func _reuse_entry(
	prev_by_id: Dictionary, prev_meta: Dictionary, sim: PassengerSim, q: Passenger
) -> LocalAvoidance.Entry:
	if prev_by_id.is_empty() or q.collect_tick != 0 or q.shop_cooldown != 0:
		return null
	var cur: LocalAvoidance.Entry = prev_by_id.get(q.id)
	if cur == null or not cur.indoor:
		return null
	if not _entry_matches(sim, cur, prev_meta.get(q.id), q):
		return null
	return cur


static func _meta_of(sim: PassengerSim, q: Passenger) -> Array:
	return [
		q.path.size(),
		q.path,
		q.apron.size(),
		q.apron,
		int(q.stuck),
		q.collect_tick,
		q.shop_cooldown,
		sim.files.waiters.has(q.id),
		sim.entrance.waiting(q.id),
	]


static func _entry_matches(
	sim: PassengerSim, cur: LocalAvoidance.Entry, meta: Variant, q: Passenger
) -> bool:
	if (
		not is_same(cur.pax, q)
		or cur.stage != int(q.stage)
		or cur.seg_mm != q.seg_mm
		or cur.path_index != q.path_index
		or cur.apron_mm != q.apron_mm
		or cur.stage_tick != q.stage_tick
		or cur.halt_tick != q.halt_tick
		or cur.pace != q.pace_mm()
	):
		return false
	if not (meta is Array):
		return false
	var m := meta as Array
	if (
		int(m[0]) != q.path.size()
		or not is_same(m[1], q.path)
		or int(m[2]) != q.apron.size()
		or not is_same(m[3], q.apron)
		or int(m[4]) != int(q.stuck)
		or int(m[5]) != q.collect_tick
		or int(m[6]) != q.shop_cooldown
		or bool(m[7]) != sim.files.waiters.has(q.id)
		or bool(m[8]) != sim.entrance.waiting(q.id)
	):
		return false
	var is_outside := (
		(q.stage == Passenger.Stage.SPAWNED or q.walking_outside() or q.missed_walking_outside())
		and not q.apron.is_empty()
	)
	if cur.indoor != (not is_outside):
		return false
	if is_outside:
		var pos3 := q.apron_position()
		if cur.pos_local != Vector2(pos3.x, pos3.z):
			return false
		var out_moving := (
			q.apron.size() >= 2
			and q.apron_mm < q.apron_total_mm()
			and q.stuck != Passenger.Stuck.NO_ROUTE
			and q.stage != Passenger.Stage.WAIT_CURB_PICKUP
			and q.stage != Passenger.Stage.WAIT_BUS_PICKUP
		)
		return cur.moving == out_moving
	return (
		cur.pos_local == q.grid_position() and cur.moving == (q.is_moving() and q.path.size() >= 2)
	)


static func _skip_cache(q: Passenger) -> bool:
	if q == null or q.stage == Passenger.Stage.MADE:
		return true
	if q.is_arriving() and q.arrival_done:
		return true
	var loc := StageKinds.location(q.stage)
	if (
		loc == StageKinds.Location.GATE_SEAT
		or loc == StageKinds.Location.FACILITY_SEAT
		or loc == StageKinds.Location.APRON
	):
		return true
	if q.stage == Passenger.Stage.MISSED:
		return not q.is_moving() and not q.missed_walking_outside()
	return false


static func _build_cache_entry(
	sim: PassengerSim, q: Passenger, origin2: Vector2, obs_cache: Dictionary, doors: Array
) -> LocalAvoidance.Entry:
	var is_outside := (
		(q.stage == Passenger.Stage.SPAWNED or q.walking_outside() or q.missed_walking_outside())
		and not q.apron.is_empty()
	)
	if is_outside:
		if sim.site == null:
			return null
		var pos3 := q.apron_position()
		var moving := (
			q.apron.size() >= 2
			and q.apron_mm < q.apron_total_mm()
			and q.stuck != Passenger.Stuck.NO_ROUTE
			and q.stage != Passenger.Stage.WAIT_CURB_PICKUP
			and q.stage != Passenger.Stage.WAIT_BUS_PICKUP
		)
		return LocalAvoidance.build_outdoor_entry(sim, q, Vector2(pos3.x, pos3.z), pos3.y, moving)
	return _build_indoor_entry(sim, q, origin2, obs_cache, doors)


static func _build_indoor_entry(
	sim: PassengerSim, q: Passenger, origin2: Vector2, obs_cache: Dictionary, doors: Array
) -> LocalAvoidance.Entry:
	var e := LocalAvoidance.Entry.new()
	var pos_local := q.grid_position()
	e.id = q.id
	e.pax = q
	e.pos = origin2 + pos_local
	e.pos_local = pos_local
	e.pace = q.pace_mm()
	e.indoor = true
	e.stage = q.stage
	e.stage_tick = q.stage_tick
	e.halt_tick = q.halt_tick
	var moving := q.is_moving() and q.path.size() >= 2
	e.moving = moving
	if moving:
		var a := q.path[q.path_index]
		var b := q.path[q.path_index + 1]
		var seg_dir := _seg_dir(a, b)
		e.seg_dir = seg_dir
		if _excluded(sim, q):
			e.dir = _blended_dir(q, a, b, seg_dir)
		else:
			var end_w := _endpoint_weight(q)
			if end_w <= 0.001:
				e.dir = _blended_dir(q, a, b, seg_dir)
			else:
				_apply_path_shape(e, q, a, b, seg_dir)
				var dir := e.dir
				var turn_s := e.turn_scale
				var base_cap := e.base_desired
				var max_cap := e.max_pos
				var d_w := _door_weight(sim.grid, pos_local, doors)
				var env_w := minf(end_w, minf(d_w, turn_s))
				var base_d := minf(LANE_OFFSET_M * env_w, base_cap)
				var max_pos := minf(PASS_RIGHT_OFFSET_M * env_w, max_cap)
				e.env_weight = env_w
				e.base_desired = base_d
				e.max_pos = max_pos
				if base_d > 0.001:
					var right := Vector2(-dir.y, dir.x)
					e.base_lane = _tapered_clamp(
						sim.grid, pos_local, dir, right, base_d, MAX_SLOPE, obs_cache
					)
					e.eligible = true
	return e


static func _apply_path_shape(
	e: LocalAvoidance.Entry, p: Passenger, a: Vector2i, b: Vector2i, cur: Vector2
) -> void:
	var reach := CORNER_DIR_BLEND_M + LEFT_TURN_CAP_FADE_M
	var seg_len := (
		(Passenger.DIAGONAL_MM if a.x != b.x and a.y != b.y else Passenger.STRAIGHT_MM) / 1000.0
	)
	var dist_back := p.seg_mm / 1000.0
	var prev_dir := cur
	var has_prev := false
	var prev_turn_dist := reach
	var weight := 1.0
	var cap_base := LANE_OFFSET_M
	var cap_pass := PASS_RIGHT_OFFSET_M
	for i in range(p.path_index - 1, -1, -1):
		if dist_back >= reach:
			break
		var pa := p.path[i]
		var pb := p.path[i + 1]
		var cand := Vector2(pb - pa).normalized()
		if cand.dot(cur) < 0.99:
			if dist_back < CORNER_DIR_BLEND_M:
				prev_dir = cand
				has_prev = true
				prev_turn_dist = dist_back
			if dist_back < TURN_BLEND_M:
				weight = minf(weight, smoothstep(0.0, TURN_BLEND_M, dist_back))
			if cand.cross(cur) < -0.01:
				var kappa := absf(cand.angle_to(cur)) / (2.0 * CORNER_DIR_BLEND_M)
				var arc_cap := LEFT_TURN_ARC_MARGIN / maxf(kappa, 0.01)
				var blend := smoothstep(reach, CORNER_DIR_BLEND_M, dist_back)
				cap_base = minf(cap_base, lerpf(LANE_OFFSET_M, arc_cap, blend))
				cap_pass = minf(cap_pass, lerpf(PASS_RIGHT_OFFSET_M, arc_cap, blend))
			break
		dist_back += (
			(Passenger.DIAGONAL_MM if pa.x != pb.x and pa.y != pb.y else Passenger.STRAIGHT_MM)
			/ 1000.0
		)
	var dist_fwd := seg_len - p.seg_mm / 1000.0
	var next_dir := cur
	var has_next := false
	var next_turn_dist := reach
	for i in range(p.path_index + 1, p.path.size() - 1):
		if dist_fwd >= reach:
			break
		var pa := p.path[i]
		var pb := p.path[i + 1]
		var cand := Vector2(pb - pa).normalized()
		if cand.dot(cur) < 0.99:
			if dist_fwd < CORNER_DIR_BLEND_M:
				next_dir = cand
				has_next = true
				next_turn_dist = dist_fwd
			if dist_fwd < TURN_BLEND_M:
				weight = minf(weight, smoothstep(0.0, TURN_BLEND_M, dist_fwd))
			if cur.cross(cand) < -0.01:
				var kappa := absf(cur.angle_to(cand)) / (2.0 * CORNER_DIR_BLEND_M)
				var arc_cap := LEFT_TURN_ARC_MARGIN / maxf(kappa, 0.01)
				var blend := smoothstep(reach, CORNER_DIR_BLEND_M, dist_fwd)
				cap_base = minf(cap_base, lerpf(LANE_OFFSET_M, arc_cap, blend))
				cap_pass = minf(cap_pass, lerpf(PASS_RIGHT_OFFSET_M, arc_cap, blend))
			break
		dist_fwd += (
			(Passenger.DIAGONAL_MM if pa.x != pb.x and pa.y != pb.y else Passenger.STRAIGHT_MM)
			/ 1000.0
		)
	var dir := cur
	if has_prev or has_next:
		var span := (
			minf(CORNER_DIR_BLEND_M, (prev_turn_dist + next_turn_dist) * 0.5)
			if (has_prev and has_next)
			else CORNER_DIR_BLEND_M
		)
		var prev_w := (
			0.5 * (1.0 - prev_turn_dist / span) if (has_prev and prev_turn_dist < span) else 0.0
		)
		var next_w := (
			0.5 * (1.0 - next_turn_dist / span) if (has_next and next_turn_dist < span) else 0.0
		)
		if next_w <= 0.0 and prev_w > 0.0 and cur.dot(prev_dir) > -0.999:
			dir = cur.slerp(prev_dir, prev_w).normalized()
		elif prev_w <= 0.0 and next_w > 0.0 and cur.dot(next_dir) > -0.999:
			dir = cur.slerp(next_dir, next_w).normalized()
		elif prev_w > 0.0 or next_w > 0.0:
			var blended := cur * (1.0 - prev_w - next_w) + prev_dir * prev_w + next_dir * next_w
			if blended.length_squared() > 1e-6:
				dir = blended.normalized()
	e.dir = dir
	e.turn_scale = lerpf(CORNER_MIN_WEIGHT, 1.0, weight)
	e.base_desired = cap_base
	e.max_pos = cap_pass


static func _blended_dir(p: Passenger, a: Vector2i, b: Vector2i, cur: Vector2) -> Vector2:
	var seg_len := Passenger.segment_mm(a, b) / 1000.0
	var dist_back := p.seg_mm / 1000.0
	var prev_dir := cur
	var has_prev := false
	for i in range(p.path_index - 1, -1, -1):
		if dist_back >= CORNER_DIR_BLEND_M:
			break
		var cand := _seg_dir(p.path[i], p.path[i + 1])
		if cand.dot(cur) < 0.99:
			prev_dir = cand
			has_prev = true
			break
		dist_back += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	var dist_fwd := seg_len - p.seg_mm / 1000.0
	var next_dir := cur
	var has_next := false
	for i in range(p.path_index + 1, p.path.size() - 1):
		if dist_fwd >= CORNER_DIR_BLEND_M:
			break
		var cand := _seg_dir(p.path[i], p.path[i + 1])
		if cand.dot(cur) < 0.99:
			next_dir = cand
			has_next = true
			break
		dist_fwd += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	if not has_prev and not has_next:
		return cur
	var straight_len := dist_back + dist_fwd
	var span := (
		minf(CORNER_DIR_BLEND_M, straight_len * 0.5)
		if (has_prev and has_next)
		else CORNER_DIR_BLEND_M
	)
	var prev_w := 0.5 * (1.0 - dist_back / span) if (has_prev and dist_back < span) else 0.0
	var next_w := 0.5 * (1.0 - dist_fwd / span) if (has_next and dist_fwd < span) else 0.0
	if prev_w <= 0.0 and next_w <= 0.0:
		return cur
	if next_w <= 0.0 and cur.dot(prev_dir) > -0.999:
		return cur.slerp(prev_dir, prev_w).normalized()
	if prev_w <= 0.0 and cur.dot(next_dir) > -0.999:
		return cur.slerp(next_dir, next_w).normalized()
	var blended := cur * (1.0 - prev_w - next_w) + prev_dir * prev_w + next_dir * next_w
	return blended.normalized() if blended.length_squared() > 1e-6 else cur


## Clamps `desired` strictly at `pos_local` and caps spatial slope both ahead
## and behind along `walk_dir` at MAX_SLOPE so approaching or passing any
## obstacle or wall corner stays within a walking step per tick.
static func _tapered_clamp(
	grid: BuildGrid,
	pos_local: Vector2,
	walk_dir: Vector2,
	offset_dir: Vector2,
	desired: float,
	max_slope := MAX_SLOPE,
	obs_cache := {}
) -> float:
	if obs_cache.is_empty():
		obs_cache = _grid_obs_cache(grid)
	var under := Vector2i(floori(pos_local.x), floori(pos_local.y))
	var under_obs := _cached_obstacles(grid, obs_cache, under)
	var limit := _clamp_distance(pos_local, offset_dir, desired, under_obs)
	if walk_dir.length_squared() < 1e-6 or limit <= 0.001:
		return limit
	var step_m := TAPER_STEP_M if max_slope >= MAX_SLOPE else TAPER_STEP_M * (MAX_SLOPE / max_slope)
	var span_m := TAPER_STEPS * step_m
	if under_obs.is_empty():
		var any_obs := false
		var check_cell := under
		for frac: float in TAPER_PROBE_FRACS:
			var cpt := pos_local + walk_dir * (span_m * frac)
			var c_cell := Vector2i(floori(cpt.x), floori(cpt.y))
			if c_cell != check_cell:
				check_cell = c_cell
				if not _cached_obstacles(grid, obs_cache, c_cell).is_empty():
					any_obs = true
					break
		if not any_obs:
			return limit
	var last_cell := under
	var last_obs := under_obs
	for k in range(-TAPER_STEPS, TAPER_STEPS + 1):
		if k == 0:
			continue
		var s := k * step_m
		var slope_margin := absf(s) * max_slope
		if slope_margin >= limit:
			continue
		var sample := pos_local + walk_dir * s
		var s_cell := Vector2i(floori(sample.x), floori(sample.y))
		if s_cell != last_cell:
			last_cell = s_cell
			last_obs = _cached_obstacles(grid, obs_cache, s_cell)
		if last_obs.is_empty():
			continue
		var need := minf(desired, limit - slope_margin)
		if _is_clear(sample, sample + offset_dir * need, last_obs):
			continue
		var d_sample := _clamp_distance(sample, offset_dir, need, last_obs)
		limit = minf(limit, d_sample + slope_margin)
	return limit


static func _seg_dir(a: Vector2i, b: Vector2i) -> Vector2:
	return Vector2(b - a).normalized()


static func _watch_grid(grid: BuildGrid) -> void:
	if grid.has_meta(GRID_META_WATCH):
		return
	grid.set_meta(GRID_META_WATCH, true)
	var wr: WeakRef = weakref(grid)
	var invalidate := func() -> void:
		var g: BuildGrid = wr.get_ref() as BuildGrid
		if g != null:
			g.remove_meta(GRID_META_OBS)
			g.remove_meta(GRID_META_DOORS)
	grid.edit_applied.connect(func(_e: BuildEdit, _r: BuildResult) -> void: invalidate.call())
	grid.graph_changed.connect(func(_c: Array[Vector2i]) -> void: invalidate.call())


static func _grid_obs_cache(grid: BuildGrid) -> Dictionary:
	_watch_grid(grid)
	if grid.has_meta(GRID_META_OBS):
		return grid.get_meta(GRID_META_OBS) as Dictionary
	var cache := {}
	grid.set_meta(GRID_META_OBS, cache)
	return cache


static func _cached_obstacles(grid: BuildGrid, cache: Dictionary, under: Vector2i) -> Array[Rect2]:
	var hit: Variant = cache.get(under)
	if hit != null:
		return hit
	var obs := _obstacles_near(grid, under)
	cache[under] = obs
	return obs


static func _door_list(grid: BuildGrid) -> Array:
	_watch_grid(grid)
	if grid.has_meta(GRID_META_DOORS):
		return grid.get_meta(GRID_META_DOORS) as Array
	var origin := grid.origin
	var doors := []
	for id in grid.object_ids():
		var record := grid.get_object(id)
		var def_id: StringName = record["def"]
		if BuildCatalog.is_passenger_door(def_id):
			var step := DoorPlacement.back_step(record["facing"])
			var out := Vector2(step)
			var cells := BuildCatalog.get_def(def_id).footprint(record["anchor"], record["facing"])
			var centre := Vector3.ZERO
			for c: Vector2i in cells:
				centre += grid.cell_to_world(c)
			centre /= float(cells.size())
			var plane := centre + Vector3(step.x, 0.0, step.y) * 0.5
			var half_span := maxf(0.0, (float(cells.size()) - 1.0) * 0.5)
			doors.append([Vector2(plane.x - origin.x, plane.z - origin.z), out, half_span])
	for y in grid.size.y:
		for x in grid.size.x:
			var cell := Vector2i(x, y)
			if grid.wall_kind(cell, BuildGrid.Side.NORTH) == BuildGrid.WallKind.DOOR:
				doors.append([Vector2(x + 0.5, float(y)), Vector2(0.0, 1.0)])
			if grid.wall_kind(cell, BuildGrid.Side.WEST) == BuildGrid.WallKind.DOOR:
				doors.append([Vector2(float(x), y + 0.5), Vector2(1.0, 0.0)])
	grid.set_meta(GRID_META_DOORS, doors)
	return doors


## Weight in [0, 1] fading smoothly toward DOOR_MIN_WEIGHT near any entrance/exit
## door or interior door wall so DoorSteer and doorway frames are never fought.
static func _door_weight(grid: BuildGrid, pos_local: Vector2, doors := []) -> float:
	if doors.is_empty():
		doors = _door_list(grid)
	if doors.is_empty():
		return 1.0
	var weight := 1.0
	var max_reach := maxf(DOOR_EASE_M, DoorSteer.LATERAL_M + ENDPOINT_FADE_M)
	for entry: Array in doors:
		var rel := pos_local - (entry[0] as Vector2)
		var half_span: float = entry[2] if entry.size() > 2 else 0.0
		if absf(rel.x) > max_reach + half_span or absf(rel.y) > max_reach + half_span:
			continue
		var out: Vector2 = entry[1]
		weight = minf(
			weight, _edge_door_weight(rel.dot(out), rel.dot(Vector2(out.y, -out.x)), half_span)
		)
	return weight


static func _edge_door_weight(d_plane: float, d_axis: float, half_span := 0.0) -> float:
	var plane_w := smoothstep(DoorSteer.EASE_M, DOOR_EASE_M, absf(d_plane))
	var axis_w := smoothstep(
		DoorSteer.LATERAL_M + half_span,
		DoorSteer.LATERAL_M + half_span + ENDPOINT_FADE_M,
		absf(d_axis)
	)
	return lerpf(DOOR_MIN_WEIGHT, 1.0, maxf(plane_w, axis_w))


## Grid-local obstacle boxes (solid/non-passenger cells, object footprints, and
## wall edges) within the 3x3 neighbourhood around `under`.
static func _obstacles_near(grid: BuildGrid, under: Vector2i) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cell := under + Vector2i(dx, dy)
			if not grid.is_passenger_cell(cell) or grid.object_at(cell) != 0:
				out.append(Rect2(Vector2(cell), Vector2.ONE))
			if grid.wall_kind(cell, BuildGrid.Side.NORTH) != BuildGrid.WallKind.NONE:
				out.append(Rect2(Vector2(cell), Vector2(1.0, 0.0)))
			if grid.wall_kind(cell, BuildGrid.Side.WEST) != BuildGrid.WallKind.NONE:
				out.append(Rect2(Vector2(cell), Vector2(0.0, 1.0)))
			if dy == 1 and grid.wall_kind(cell, BuildGrid.Side.SOUTH) != BuildGrid.WallKind.NONE:
				out.append(Rect2(Vector2(cell.x, cell.y + 1), Vector2(1.0, 0.0)))
			if dx == 1 and grid.wall_kind(cell, BuildGrid.Side.EAST) != BuildGrid.WallKind.NONE:
				out.append(Rect2(Vector2(cell.x + 1, cell.y), Vector2(0.0, 1.0)))
	return out


static func _clamp_distance(
	pos: Vector2, right: Vector2, desired: float, obstacles: Array[Rect2]
) -> float:
	if _is_clear(pos, pos + right * desired, obstacles):
		return desired
	var lo := 0.0
	var hi := desired
	for i in 10:
		var mid := (lo + hi) * 0.5
		if _is_clear(pos, pos + right * mid, obstacles):
			lo = mid
		else:
			hi = mid
	return lo


static func _is_clear(origin: Vector2, candidate: Vector2, obstacles: Array[Rect2]) -> bool:
	for rect in obstacles:
		var rx0 := rect.position.x
		var ry0 := rect.position.y
		var rx1 := rect.end.x
		var ry1 := rect.end.y
		var odx := origin.x - clampf(origin.x, rx0, rx1)
		var ody := origin.y - clampf(origin.y, ry0, ry1)
		var limit := minf(CLEARANCE_M, sqrt(odx * odx + ody * ody))
		var cdx := candidate.x - clampf(candidate.x, rx0, rx1)
		var cdy := candidate.y - clampf(candidate.y, ry0, ry1)
		var req := maxf(0.0, limit - 1e-4)
		if cdx * cdx + cdy * cdy < req * req:
			return false
	return true


static func _dist_to_rect(pt: Vector2, rect: Rect2) -> float:
	var cx := clampf(pt.x, rect.position.x, rect.end.x)
	var cy := clampf(pt.y, rect.position.y, rect.end.y)
	return pt.distance_to(Vector2(cx, cy))
