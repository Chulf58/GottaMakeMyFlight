class_name LocalAvoidance
extends RefCounted
## Stateless per-tick Layer 3 local avoidance for indoor concourses and outdoor
## curb/sidewalk walks (decision layer-3-local-avoidance-technical-design-
## sparred-stateless-c). Shares one O(N) 3.0 m spatial bucket cache with
## CorridorLane and never mutates sim state.

const BUCKET_M := 3.0
const MAX_OFFSET_M := 0.44
const HEADON_GAP_M := 0.44
const HEADON_DOT := -0.5
const HEADON_LOOKAHEAD_M := 2.9
const HEADON_BEHIND_M := 2.6
const CROSS_DOT_MIN := -0.5
const CROSS_DOT_MAX := 0.55
const CROSS_TCA_MAX_TICKS := 30.0
const CROSS_CPA_MAX_M := 0.55
const CROSS_DIST_MAX_M := 2.95
const CROSS_DIST_FULL_M := 0.55
const STAT_LOOKAHEAD_M := 2.99
const STAT_BEHIND_M := 2.99
const STAT_RAMP_M := 2.96
const STAT_CLEAR_M := 0.44
const STAT_MAX_PULL_M := 0.595
const STAT_FADE_TICKS := 5.0
const OUTDOOR_LANE_M := 0.21
const OUTDOOR_MAX_OFFSET_M := 0.42
const OUTDOOR_CURB_WAIT_DODGE_M := 0.15
const OUTDOOR_ENDPOINT_FADE_M := 2.0
const OUTDOOR_MIN_WALK_M := 1.5
const OUTDOOR_CORNER_BLEND_M := 1.6
const OUTDOOR_TURN_BLEND_M := 2.0
const OUTDOOR_CORNER_MIN_W := 0.35
const OUTDOOR_CURB_CEILING_Z := -59.65
const OUTDOOR_CLEARANCE_M := 0.50
const OUTDOOR_PROP_CLEARANCE_M := 0.35
const OUTDOOR_TAPER_STEP_M := 0.35
const OUTDOOR_TAPER_STEPS := 6
const OUTDOOR_MAX_SLOPE := 0.11
const PROP_BUCKET_M := 3.0
const SIGNPOST_CELL := Vector2i(142, 149)
const SIGNPOST_RECT := Rect2(13.3, -60.5, 1.5, 0.7)
const GRID_META_OUTDOOR_OBS := &"_la_outdoor_obs"
const GRID_META_OUTDOOR_WATCH := &"_la_outdoor_watch"

const OUTDOOR_STAGES: Array[Passenger.Stage] = [
	Passenger.Stage.SPAWNED,
	Passenger.Stage.TO_ROAD_EXIT,
	Passenger.Stage.TO_CURB_PICKUP,
	Passenger.Stage.TO_BUS_PICKUP,
	Passenger.Stage.TO_PARKED_CAR,
]

static var _prop_buckets := {}
static var _prop_buckets_built := false


class Entry:
	extends RefCounted
	var id: int = 0
	var pax: Passenger
	var pos: Vector2 = Vector2.ZERO
	var pos_local: Vector2 = Vector2.ZERO
	var dir: Vector2 = Vector2.ZERO
	var seg_dir: Vector2 = Vector2.ZERO
	var pace: int = 0
	var moving: bool = false
	var indoor: bool = true
	var stage: int = 0
	var stage_tick: int = 0
	var halt_tick: int = 0
	var base_lane: float = 0.0
	var base_desired: float = 0.0
	var max_pos: float = 0.0
	var env_weight: float = 0.0
	var turn_scale: float = 1.0
	var eligible: bool = false
	var seg_mm: int = 0
	var path_index: int = 0
	var apron_mm: int = 0


## Clears any cached static obstacle state.
static func clear_cache() -> void:
	_prop_buckets = {}
	_prop_buckets_built = false


## Returns whether `p` is an eligible outdoor curb/sidewalk walker (excludes
## DEPLANING, APRON, WAIT_CURB_PICKUP, EntranceLine waiters, and test grids
## without a SiteDefinition).
static func is_outdoor_walker(sim: PassengerSim, p: Passenger) -> bool:
	if (
		sim == null
		or sim.grid == null
		or sim.site == null
		or p == null
		or p.stage == Passenger.Stage.MADE
		or (p.is_arriving() and p.arrival_done)
		or not OUTDOOR_STAGES.has(p.stage)
	):
		return false
	if p.stage == Passenger.Stage.TO_ROAD_EXIT and not p.walking_outside():
		return false
	if sim.entrance.waiting(p.id) or p.stuck == Passenger.Stuck.NO_ROUTE:
		return false
	return p.apron.size() >= 2 and p.apron_mm > 0 and p.apron_mm < p.apron_total_mm()


## Builds an outdoor spatial cache entry for `q` (moving walker or stationary
## obstacle such as WAIT_CURB_PICKUP or EntranceLine.waiting()).
static func build_outdoor_entry(
	sim: PassengerSim, q: Passenger, pos2: Vector2, pos_y: float, moving: bool
) -> Entry:
	var e := Entry.new()
	e.id = q.id
	e.pax = q
	e.pos = pos2
	e.pos_local = pos2
	e.pace = q.pace_mm()
	e.moving = moving
	e.indoor = false
	e.stage = q.stage
	e.stage_tick = q.stage_tick
	e.halt_tick = q.halt_tick
	if moving and is_outdoor_walker(sim, q):
		var pose := _outdoor_pose(sim, q, pos_y)
		if not pose.is_empty():
			var dir2: Vector2 = pose["dir"]
			var env_w := float(pose["env_weight"])
			var turn_s := float(pose["turn_scale"])
			var right2 := Vector2(-dir2.y, dir2.x)
			var base_d := OUTDOOR_LANE_M * env_w
			e.dir = dir2
			e.env_weight = env_w
			e.turn_scale = turn_s
			e.base_desired = base_d
			e.base_lane = _outdoor_tapered_clamp(sim, pos2, dir2, right2, base_d)
			e.eligible = true
	elif moving and q.apron.size() >= 2:
		e.dir = _apron_blended_dir(q, q.apron_mm)
	return e


## Single-pass 3x3 bucket scan returning Vector4(pass_w, oncoming_clear, pos_push, neg_pull)
## for indoor walkers so passing-lane queries and Layer 3 local avoidance share one scan.
static func indoor_avoid_and_pass(
	sim: PassengerSim, p: Passenger, entry: Entry, buckets: Dictionary, check_pass: bool
) -> Vector4:
	if sim._passengers.size() <= 1:
		return Vector4(0.0, 1.0, 0.0, 0.0)
	var pos2 := entry.pos
	var dir := entry.dir
	var right := Vector2(-dir.y, dir.x)
	var base_lane := entry.base_lane
	var max_pos := entry.max_pos
	var env_weight := entry.env_weight
	var turn_w := smoothstep(0.55, 0.96, entry.turn_scale)
	var check_avoid := turn_w > 0.001 and env_weight > 0.001
	var my_pace := p.pace_mm()
	var pass_w := 0.0
	var oncoming_clear := 1.0
	var pos_push := 0.0
	var neg_pull := 0.0
	var bx := floori(pos2.x / BUCKET_M)
	var by := floori(pos2.y / BUCKET_M)
	for o_by in range(by - 1, by + 2):
		for o_bx in range(bx - 1, bx + 2):
			var list: Variant = buckets.get(((o_bx + 2048) << 12) + (o_by + 2048))
			if list == null:
				continue
			for other: Entry in list:
				if other.id == p.id or not other.indoor:
					continue
				var dx_m := other.pos.x - pos2.x
				var dy_m := other.pos.y - pos2.y
				if absf(dx_m) > BUCKET_M or absf(dy_m) > BUCKET_M:
					continue
				if not other.moving:
					if check_avoid:
						var stop_tick := _stop_tick(other)
						var stat_res := _stationary_dodge(
							sim.tick,
							p.id,
							other.id,
							stop_tick,
							Vector2(dx_m, dy_m),
							dir,
							right,
							base_lane,
							env_weight
						)
						pos_push = maxf(pos_push, stat_res.x * turn_w)
						neg_pull = maxf(neg_pull, stat_res.y * turn_w)
					continue
				var q_dir := other.dir
				var dot := q_dir.x * dir.x + q_dir.y * dir.y
				if check_pass and other.eligible:
					var s_dir := other.seg_dir
					var s_dot := s_dir.x * dir.x + s_dir.y * dir.y
					if s_dot >= 0.85 and my_pace > other.pace:
						var long_p := dx_m * dir.x + dy_m * dir.y
						if long_p >= -0.9 and long_p <= 2.4:
							var lat_p := absf(dx_m * dir.y - dy_m * dir.x)
							if lat_p <= 0.60:
								var lat_w := smoothstep(0.60, 0.27, lat_p)
								var enter_w := smoothstep(2.4, 0.4, long_p)
								var exit_w := smoothstep(-0.9, 0.0, long_p)
								pass_w = maxf(pass_w, minf(enter_w, exit_w) * lat_w)
					elif s_dot <= -0.85:
						var long_o := dx_m * dir.x + dy_m * dir.y
						var lat_o := absf(dx_m * dir.y - dy_m * dir.x)
						var lat_c_o := smoothstep(0.55, 1.15, lat_o)
						var fwd_c := smoothstep(2.4, 3.4, long_o)
						var back_c := smoothstep(-0.9, -1.9, long_o)
						oncoming_clear = minf(oncoming_clear, maxf(lat_c_o, maxf(fwd_c, back_c)))
				if not check_avoid or dot >= 0.70 or (q_dir.x == 0.0 and q_dir.y == 0.0):
					continue
				var avoid_push := _moving_avoid_push(
					dx_m, dy_m, dir, right, my_pace, base_lane, max_pos, other, q_dir, dot
				)
				if avoid_push > 0.0:
					pos_push = maxf(pos_push, avoid_push * turn_w)
	return Vector4(pass_w, oncoming_clear, pos_push, neg_pull)


## Returns the visual world-space offset Vector3(x, 0, z) for an eligible
## outdoor walker using the shared spatial bucket cache and outdoor clamps.
static func outdoor_offset(
	sim: PassengerSim, p: Passenger, buckets: Dictionary, by_id: Dictionary
) -> Vector3:
	if not is_outdoor_walker(sim, p):
		return Vector3.ZERO
	var entry: Entry = by_id.get(p.id)
	if entry == null or not is_same(entry.pax, p):
		var pos3 := p.apron_position()
		entry = build_outdoor_entry(sim, p, Vector2(pos3.x, pos3.z), pos3.y, true)
	if not entry.eligible:
		return Vector3.ZERO
	var pos2 := entry.pos
	var dir := entry.dir
	if dir.length_squared() < 1e-6:
		return Vector3.ZERO
	var right := Vector2(-dir.y, dir.x)
	var base_lane := entry.base_lane
	var env_weight := entry.env_weight
	var turn_w := smoothstep(0.55, 0.96, entry.turn_scale)
	var max_pos := OUTDOOR_MAX_OFFSET_M * env_weight
	var pos_push := 0.0
	var neg_pull := 0.0
	if turn_w > 0.001 and env_weight > 0.001 and sim._passengers.size() > 1:
		var my_pace := p.pace_mm()
		var bx := floori(pos2.x / BUCKET_M)
		var by := floori(pos2.y / BUCKET_M)
		for o_by in range(by - 1, by + 2):
			for o_bx in range(bx - 1, bx + 2):
				var list: Variant = buckets.get(((o_bx + 2048) << 12) + (o_by + 2048))
				if list == null:
					continue
				for other: Entry in list:
					if other.id == p.id or other.indoor:
						continue
					var dx_m := other.pos.x - pos2.x
					var dy_m := other.pos.y - pos2.y
					if absf(dx_m) > BUCKET_M or absf(dy_m) > BUCKET_M:
						continue
					if not other.moving:
						var cap_m := (
							OUTDOOR_CURB_WAIT_DODGE_M
							if (
								other.stage == Passenger.Stage.WAIT_CURB_PICKUP
								or other.stage == Passenger.Stage.WAIT_BUS_PICKUP
							)
							else 0.25
						)
						var stop_tick := _stop_tick(other)
						var stat_res := _stationary_dodge(
							sim.tick,
							p.id,
							other.id,
							stop_tick,
							Vector2(dx_m, dy_m),
							dir,
							right,
							base_lane,
							env_weight,
							cap_m
						)
						pos_push = maxf(pos_push, minf(stat_res.x, cap_m) * turn_w)
						neg_pull = maxf(neg_pull, minf(stat_res.y, cap_m) * turn_w)
						continue
					var q_dir := other.dir
					if q_dir.x == 0.0 and q_dir.y == 0.0:
						continue
					var dot := q_dir.x * dir.x + q_dir.y * dir.y
					if dot >= 0.70:
						continue
					var avoid_push := _moving_avoid_push(
						dx_m, dy_m, dir, right, my_pace, base_lane, max_pos, other, q_dir, dot
					)
					if avoid_push > 0.0:
						pos_push = maxf(pos_push, avoid_push * turn_w)
	var desired := base_lane
	if pos_push > 1e-4 and neg_pull <= 1e-4:
		desired = minf(max_pos, maxf(desired, base_lane + pos_push))
	elif neg_pull > 1e-4 and pos_push <= 1e-4:
		desired = desired - neg_pull
	elif pos_push > 1e-4 or neg_pull > 1e-4:
		desired = clampf(desired + pos_push - neg_pull, -max_pos, max_pos)
	var dist := base_lane
	if desired >= 0.0 and desired <= base_lane:
		dist = desired
	elif absf(desired - base_lane) > 1e-4:
		dist = _signed_outdoor_clamp(sim, pos2, dir, right, desired)
	if absf(dist) <= 0.001:
		return Vector3.ZERO
	return Vector3(right.x * dist, 0.0, right.y * dist)


static func _moving_avoid_push(
	dx_m: float,
	dy_m: float,
	dir: Vector2,
	right: Vector2,
	my_pace: int,
	base_lane: float,
	max_pos: float,
	other: Entry,
	q_dir: Vector2,
	dot: float
) -> float:
	var headon_w := smoothstep(-0.35, -0.65, dot)
	var cross_w := smoothstep(0.70, 0.45, dot) * smoothstep(-0.65, -0.35, dot)
	var push := 0.0
	if headon_w > 0.001:
		var long_m := dx_m * dir.x + dy_m * dir.y
		if long_m >= -HEADON_BEHIND_M and long_m <= HEADON_LOOKAHEAD_M:
			var lat_c := dx_m * right.x + dy_m * right.y
			if absf(lat_c) <= 0.85:
				push = maxf(
					push,
					(
						_headon_push(
							long_m, lat_c, right, q_dir, base_lane, other.base_lane, max_pos
						)
						* headon_w
					)
				)
	if cross_w > 0.001:
		var dist_sq := dx_m * dx_m + dy_m * dy_m
		if dist_sq < CROSS_DIST_MAX_M * CROSS_DIST_MAX_M:
			push = maxf(
				push,
				(
					_crossing_push(
						Vector2(dx_m, dy_m),
						sqrt(dist_sq),
						dir,
						my_pace,
						q_dir,
						other.pace,
						base_lane,
						max_pos
					)
					* cross_w
				)
			)
	return push


## Returns the packed integer 3.0 m spatial bucket key for world XZ position `pos2`.
static func bucket_key(pos2: Vector2) -> int:
	return bucket_key_xy(floori(pos2.x / BUCKET_M), floori(pos2.y / BUCKET_M))


static func bucket_key_xy(bx: int, by: int) -> int:
	return ((bx + 2048) << 12) + (by + 2048)


static func _soft_ramp(t: float) -> float:
	var c := clampf(t, 0.0, 1.0)
	return lerpf(c, c * c * (3.0 - 2.0 * c), 0.35)


static func _headon_push(
	long_m: float,
	lat_c: float,
	right: Vector2,
	q_dir: Vector2,
	p_base: float,
	q_base: float,
	max_pos: float
) -> float:
	if max_pos <= p_base + 1e-4:
		return 0.0
	var q_lat := lat_c + (-q_dir.y * right.x + q_dir.x * right.y) * q_base
	var side_w := smoothstep(p_base + 0.15, p_base - 0.05, q_lat)
	if side_w <= 0.001:
		return 0.0
	var gap := p_base - q_lat
	if gap >= HEADON_GAP_M:
		return 0.0
	var fwd_w := _soft_ramp((HEADON_LOOKAHEAD_M - long_m) / 2.6)
	var back_w := _soft_ramp((long_m + HEADON_BEHIND_M) / HEADON_BEHIND_M)
	var gap_w := smoothstep(HEADON_GAP_M, 0.24, gap)
	var needed := clampf(q_lat + HEADON_GAP_M, p_base, max_pos)
	return maxf(0.0, needed - p_base) * minf(fwd_w, back_w) * gap_w * side_w


static func _crossing_push(
	delta: Vector2,
	dist: float,
	dir: Vector2,
	my_pace: int,
	q_dir: Vector2,
	q_pace: int,
	p_base: float,
	max_pos: float
) -> float:
	if max_pos <= p_base + 1e-4 or dist >= CROSS_DIST_MAX_M:
		return 0.0
	var v_p := dir * (my_pace / 1000.0)
	var v_q := q_dir * (q_pace / 1000.0)
	var v_rel := v_q - v_p
	var v_rel_sq := v_rel.length_squared()
	if v_rel_sq < 1e-6:
		return 0.0
	var tca := -delta.dot(v_rel) / v_rel_sq
	if tca <= -18.0 or tca > CROSS_TCA_MAX_TICKS:
		return 0.0
	var cpa := (delta + v_rel * tca).length()
	if cpa >= CROSS_CPA_MAX_M:
		return 0.0
	var tca_enter := _soft_ramp((CROSS_TCA_MAX_TICKS - tca) / 10.0)
	var tca_exit := _soft_ramp((tca + 18.0) / 16.0)
	var cpa_w := smoothstep(CROSS_CPA_MAX_M, 0.20, cpa)
	var dist_w := _soft_ramp((CROSS_DIST_MAX_M - dist) / (CROSS_DIST_MAX_M - CROSS_DIST_FULL_M))
	var w := minf(tca_enter, tca_exit) * cpa_w * dist_w
	return maxf(0.0, max_pos - p_base) * w


static func _stop_tick(other: Entry) -> int:
	if not other.indoor or other.halt_tick <= 0:
		return other.stage_tick
	if other.stage == Passenger.Stage.CHECKIN or other.stage == Passenger.Stage.SECURITY:
		return other.halt_tick
	return maxi(other.stage_tick, other.halt_tick)


static func _stationary_dodge(
	tick: int,
	p_id: int,
	other_id: int,
	other_stop_tick: int,
	delta: Vector2,
	dir: Vector2,
	right: Vector2,
	p_base: float,
	env_weight: float,
	max_mag := STAT_CLEAR_M
) -> Vector2:
	var long_m := delta.dot(dir)
	if long_m < -STAT_BEHIND_M or long_m > STAT_LOOKAHEAD_M:
		return Vector2.ZERO
	var lat_signed := delta.dot(right)
	var lat_rel := lat_signed - p_base
	if absf(lat_rel) >= STAT_CLEAR_M:
		return Vector2.ZERO
	var age := float(maxi(tick - other_stop_tick, 0))
	var fade := smoothstep(0.0, STAT_FADE_TICKS, age)
	if fade <= 0.001:
		return Vector2.ZERO
	var lat_w := smoothstep(STAT_CLEAR_M, STAT_CLEAR_M - 0.10, absf(lat_rel))
	var fwd_w := clampf((STAT_LOOKAHEAD_M - long_m) / STAT_RAMP_M, 0.0, 1.0)
	var back_w := clampf((long_m + STAT_BEHIND_M) / STAT_RAMP_M, 0.0, 1.0)
	var long_w := minf(fwd_w, back_w) * fade * lat_w
	var side := 1.0 if ((p_id ^ other_id) & 1) == 0 else -1.0
	if side > 0.0:
		var max_lat := minf(MAX_OFFSET_M, p_base + max_mag) * env_weight
		var target := minf(max_lat, lat_signed + STAT_CLEAR_M * env_weight)
		return Vector2(maxf(0.0, target - p_base) * long_w, 0.0)
	var pull_limit := max_mag if max_mag < STAT_CLEAR_M else STAT_MAX_PULL_M
	var target_left := maxf(-MAX_OFFSET_M * env_weight, lat_signed - STAT_CLEAR_M * env_weight)
	var pull := clampf(p_base - target_left, 0.0, pull_limit * env_weight)
	return Vector2(0.0, pull * long_w)


static func _outdoor_pose(sim: PassengerSim, p: Passenger, pos_y: float) -> Dictionary:
	if pos_y > sim.site.ground_height + 0.15:
		return {}
	var total_mm := p.apron_total_mm()
	if total_mm < roundi(OUTDOOR_MIN_WALK_M * 1000.0):
		return {}
	var walked_m := p.apron_mm / 1000.0
	var left_m := (total_mm - p.apron_mm) / 1000.0
	var end_w := (
		smoothstep(0.0, OUTDOOR_ENDPOINT_FADE_M, walked_m)
		* smoothstep(0.0, OUTDOOR_ENDPOINT_FADE_M, left_m)
	)
	if end_w <= 0.001:
		return {}
	var pose := _apron_pose_details(p, p.apron_mm)
	var dir: Vector2 = pose.get("dir", Vector2.ZERO)
	if dir.length_squared() < 1e-6:
		return {}
	var corner_w: float = pose["turn_scale"]
	return {
		"dir": dir,
		"env_weight": minf(end_w, corner_w),
		"turn_scale": corner_w,
	}


static func _apron_blended_dir(p: Passenger, at_mm: int) -> Vector2:
	var pose := _apron_pose_details(p, at_mm)
	return pose.get("dir", Vector2.ZERO)


static func _apron_pose_details(p: Passenger, at_mm: int) -> Dictionary:
	var pts := p.apron
	if pts.size() < 2:
		return {}
	var left := at_mm
	var seg_idx := pts.size() - 1
	var seg_len_mm := 0
	for i in range(1, pts.size()):
		seg_len_mm = p.apron_segment_mm(i)
		if left < seg_len_mm or i == pts.size() - 1:
			seg_idx = i
			break
		left -= seg_len_mm
	var cur := _flat_dir(pts[seg_idx - 1], pts[seg_idx])
	if cur == Vector2.ZERO:
		return {}
	var dist_back := left / 1000.0
	var prev_dir := cur
	var has_prev := false
	var turn_back := INF
	for i in range(seg_idx - 1, 0, -1):
		if dist_back >= OUTDOOR_TURN_BLEND_M:
			break
		var cand := _flat_dir(pts[i - 1], pts[i])
		if cand != Vector2.ZERO and cand.dot(cur) < 0.99:
			if not has_prev and dist_back < OUTDOOR_CORNER_BLEND_M:
				prev_dir = cand
				has_prev = true
			turn_back = dist_back
			break
		dist_back += p.apron_segment_mm(i) / 1000.0
	var dist_fwd := maxf(0.0, (seg_len_mm - left) / 1000.0)
	var next_dir := cur
	var has_next := false
	var turn_fwd := INF
	for i in range(seg_idx + 1, pts.size()):
		if dist_fwd >= OUTDOOR_TURN_BLEND_M:
			break
		var cand := _flat_dir(pts[i - 1], pts[i])
		if cand != Vector2.ZERO and cand.dot(cur) < 0.99:
			if not has_next and dist_fwd < OUTDOOR_CORNER_BLEND_M:
				next_dir = cand
				has_next = true
			turn_fwd = dist_fwd
			break
		dist_fwd += p.apron_segment_mm(i) / 1000.0
	var turn_w := 1.0
	if turn_back < OUTDOOR_TURN_BLEND_M:
		turn_w = minf(turn_w, smoothstep(0.0, OUTDOOR_TURN_BLEND_M, turn_back))
	if turn_fwd < OUTDOOR_TURN_BLEND_M:
		turn_w = minf(turn_w, smoothstep(0.0, OUTDOOR_TURN_BLEND_M, turn_fwd))
	var turn_scale := lerpf(OUTDOOR_CORNER_MIN_W, 1.0, turn_w)
	var dir := _blend_dirs(cur, prev_dir, has_prev, dist_back, next_dir, has_next, dist_fwd)
	return {"dir": dir, "turn_scale": turn_scale}


static func _blend_dirs(
	cur: Vector2,
	prev_dir: Vector2,
	has_prev: bool,
	dist_back: float,
	next_dir: Vector2,
	has_next: bool,
	dist_fwd: float
) -> Vector2:
	if not has_prev and not has_next:
		return cur
	var span := (
		minf(OUTDOOR_CORNER_BLEND_M, (dist_back + dist_fwd) * 0.5)
		if (has_prev and has_next)
		else OUTDOOR_CORNER_BLEND_M
	)
	if span <= 0.001:
		return cur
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


static func _flat_dir(a: Vector3, b: Vector3) -> Vector2:
	var d := Vector2(b.x - a.x, b.z - a.z)
	return d.normalized() if d.length_squared() > 1e-6 else Vector2.ZERO


static func _signed_outdoor_clamp(
	sim: PassengerSim, pos_world: Vector2, walk_dir: Vector2, offset_dir: Vector2, desired: float
) -> float:
	if desired >= 0.0:
		return _outdoor_tapered_clamp(sim, pos_world, walk_dir, offset_dir, desired)
	return -_outdoor_tapered_clamp(sim, pos_world, walk_dir, -offset_dir, -desired)


static func _outdoor_tapered_clamp(
	sim: PassengerSim, pos_world: Vector2, walk_dir: Vector2, offset_dir: Vector2, desired: float
) -> float:
	if desired <= 0.001:
		return 0.0
	var grid := sim.grid
	var ent_rects := _entrance_rects(sim, pos_world)
	var g_cache := _outdoor_grid_cache(grid)
	var prop_rects := _nearby_prop_rects(sim, pos_world)
	var limit := _outdoor_clamp_at(
		grid, sim.site, g_cache, ent_rects, prop_rects, pos_world, offset_dir, desired
	)
	if walk_dir.length_squared() < 1e-6 or limit <= 0.001:
		return limit
	var gx := pos_world.x - grid.origin.x
	var gy := pos_world.y - grid.origin.z
	var near_grid := (
		gy >= -3.5 and gy <= grid.size.y + 3.5 and gx >= -3.5 and gx <= grid.size.x + 3.5
	)
	if prop_rects.is_empty() and ent_rects.is_empty() and not near_grid:
		return limit
	if prop_rects.is_empty() and ent_rects.is_empty() and near_grid:
		var any_obs := false
		var check_cell := Vector2i(-999999, -999999)
		for cs: float in [-2.0, -1.0, 0.0, 1.0, 2.0]:
			var cpt := pos_world + walk_dir * cs
			var c_cell := Vector2i(floori(cpt.x - grid.origin.x), floori(cpt.y - grid.origin.z))
			if c_cell != check_cell:
				check_cell = c_cell
				var cobs: Array[Rect2]
				if g_cache.has(c_cell):
					cobs = g_cache[c_cell]
				else:
					cobs = _outdoor_grid_obstacles_near(grid, sim.site, c_cell)
					g_cache[c_cell] = cobs
				if not cobs.is_empty():
					any_obs = true
					break
		if not any_obs:
			return limit
	var last_cell := Vector2i(-999999, -999999)
	var last_obs: Array[Rect2] = []
	for k in range(-OUTDOOR_TAPER_STEPS, OUTDOOR_TAPER_STEPS + 1):
		if k == 0:
			continue
		var s := k * OUTDOOR_TAPER_STEP_M
		var slope_margin := absf(s) * OUTDOOR_MAX_SLOPE
		if slope_margin >= limit:
			continue
		var sample := pos_world + walk_dir * s
		var need := minf(desired, limit - slope_margin)
		var s_cell := Vector2i(floori(sample.x - grid.origin.x), floori(sample.y - grid.origin.z))
		if s_cell != last_cell:
			last_cell = s_cell
			if (
				near_grid
				and s_cell.x >= -1
				and s_cell.x <= grid.size.x
				and s_cell.y >= -1
				and s_cell.y <= grid.size.y
			):
				if g_cache.has(s_cell):
					last_obs = g_cache[s_cell]
				else:
					last_obs = _outdoor_grid_obstacles_near(grid, sim.site, s_cell)
					g_cache[s_cell] = last_obs
			else:
				last_obs = []
		if _outdoor_point_clear_obs(
			sample, sample + offset_dir * need, ent_rects, prop_rects, last_obs
		):
			continue
		var d_sample := _outdoor_clamp_at_obs(
			sample, offset_dir, need, ent_rects, prop_rects, last_obs
		)
		limit = minf(limit, d_sample + slope_margin)
	return limit


static func _nearby_prop_rects(sim: PassengerSim, pos_world: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if sim.landside != null:
		if not _prop_buckets_built:
			_build_prop_buckets()
		var bx := floori(pos_world.x / PROP_BUCKET_M)
		var bz := floori(pos_world.y / PROP_BUCKET_M)
		for oz in range(bz - 1, bz + 2):
			for ox in range(bx - 1, bx + 2):
				var plist: Variant = _prop_buckets.get(bucket_key_xy(ox, oz))
				if plist == null:
					continue
				for rect: Rect2 in plist:
					if (
						rect.end.x >= pos_world.x - 3.0
						and rect.position.x <= pos_world.x + 3.0
						and rect.end.y >= pos_world.y - 3.0
						and rect.position.y <= pos_world.y + 3.0
						and not out.has(rect)
					):
						out.append(rect)
	if sim.site != null and not sim.site.obstacles.is_empty():
		var grid := sim.grid
		for cell: Vector2i in sim.site.obstacles:
			var rect := (
				SIGNPOST_RECT
				if cell == SIGNPOST_CELL
				else Rect2(grid.origin.x + cell.x, grid.origin.z + cell.y, 1.0, 1.0)
			)
			if (
				rect.end.x >= pos_world.x - 3.0
				and rect.position.x <= pos_world.x + 3.0
				and rect.end.y >= pos_world.y - 3.0
				and rect.position.y <= pos_world.y + 3.0
			):
				out.append(rect)
	return out


static func _entrance_rects(sim: PassengerSim, pos_world: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if sim.entrance.places.is_empty():
		return out
	var head := sim.entrance.places[0]
	if absf(pos_world.x - head.x) > 5.0 or absf(pos_world.y - head.z) > 19.0:
		return out
	for pt: Vector3 in sim.entrance.places:
		out.append(Rect2(pt.x - 0.35, pt.z - 0.35, 0.70, 0.70))
	return out


static func _outdoor_clamp_at_obs(
	origin: Vector2,
	offset_dir: Vector2,
	desired: float,
	ent_rects: Array[Rect2],
	prop_rects: Array[Rect2],
	obs: Array[Rect2]
) -> float:
	var cap := desired
	if origin.y <= OUTDOOR_CURB_CEILING_Z and offset_dir.y > 1e-5:
		cap = minf(cap, maxf(0.0, (OUTDOOR_CURB_CEILING_Z - origin.y) / offset_dir.y))
	if (
		cap <= 0.001
		or _outdoor_point_clear_obs(origin, origin + offset_dir * cap, ent_rects, prop_rects, obs)
	):
		return cap
	var lo := 0.0
	var hi := cap
	for _i in 10:
		var mid := (lo + hi) * 0.5
		if _outdoor_point_clear_obs(origin, origin + offset_dir * mid, ent_rects, prop_rects, obs):
			lo = mid
		else:
			hi = mid
	return lo


static func _outdoor_point_clear_obs(
	origin: Vector2,
	candidate: Vector2,
	ent_rects: Array[Rect2],
	prop_rects: Array[Rect2],
	obs: Array[Rect2]
) -> bool:
	if origin.y <= OUTDOOR_CURB_CEILING_Z and candidate.y > OUTDOOR_CURB_CEILING_Z:
		return false
	for rect: Rect2 in prop_rects:
		var rx0 := rect.position.x
		var ry0 := rect.position.y
		var rx1 := rect.end.x
		var ry1 := rect.end.y
		var odx := origin.x - clampf(origin.x, rx0, rx1)
		var ody := origin.y - clampf(origin.y, ry0, ry1)
		var limit := minf(OUTDOOR_PROP_CLEARANCE_M, sqrt(odx * odx + ody * ody))
		var cdx := candidate.x - clampf(candidate.x, rx0, rx1)
		var cdy := candidate.y - clampf(candidate.y, ry0, ry1)
		if cdx * cdx + cdy * cdy < (limit - 1e-4) * maxf(0.0, limit - 1e-4):
			return false
	for rect: Rect2 in ent_rects:
		var rx0 := rect.position.x
		var ry0 := rect.position.y
		var rx1 := rect.end.x
		var ry1 := rect.end.y
		var odx := origin.x - clampf(origin.x, rx0, rx1)
		var ody := origin.y - clampf(origin.y, ry0, ry1)
		var limit := minf(OUTDOOR_CLEARANCE_M, sqrt(odx * odx + ody * ody))
		var cdx := candidate.x - clampf(candidate.x, rx0, rx1)
		var cdy := candidate.y - clampf(candidate.y, ry0, ry1)
		if cdx * cdx + cdy * cdy < (limit - 1e-4) * maxf(0.0, limit - 1e-4):
			return false
	for rect: Rect2 in obs:
		var rx0 := rect.position.x
		var ry0 := rect.position.y
		var rx1 := rect.end.x
		var ry1 := rect.end.y
		var odx := origin.x - clampf(origin.x, rx0, rx1)
		var ody := origin.y - clampf(origin.y, ry0, ry1)
		var limit := minf(OUTDOOR_CLEARANCE_M, sqrt(odx * odx + ody * ody))
		var cdx := candidate.x - clampf(candidate.x, rx0, rx1)
		var cdy := candidate.y - clampf(candidate.y, ry0, ry1)
		if cdx * cdx + cdy * cdy < (limit - 1e-4) * maxf(0.0, limit - 1e-4):
			return false
	return true


static func _outdoor_clamp_at(
	grid: BuildGrid,
	site: SiteDefinition,
	g_cache: Dictionary,
	ent_rects: Array[Rect2],
	prop_rects: Array[Rect2],
	origin: Vector2,
	offset_dir: Vector2,
	desired: float
) -> float:
	var cap := desired
	if origin.y <= OUTDOOR_CURB_CEILING_Z and offset_dir.y > 1e-5:
		cap = minf(cap, maxf(0.0, (OUTDOOR_CURB_CEILING_Z - origin.y) / offset_dir.y))
	if (
		cap <= 0.001
		or _outdoor_point_clear(
			grid, site, g_cache, ent_rects, prop_rects, origin, origin + offset_dir * cap
		)
	):
		return cap
	var lo := 0.0
	var hi := cap
	for _i in 10:
		var mid := (lo + hi) * 0.5
		if _outdoor_point_clear(
			grid, site, g_cache, ent_rects, prop_rects, origin, origin + offset_dir * mid
		):
			lo = mid
		else:
			hi = mid
	return lo


static func _outdoor_point_clear(
	grid: BuildGrid,
	site: SiteDefinition,
	g_cache: Dictionary,
	ent_rects: Array[Rect2],
	prop_rects: Array[Rect2],
	origin: Vector2,
	candidate: Vector2
) -> bool:
	if origin.y <= OUTDOOR_CURB_CEILING_Z and candidate.y > OUTDOOR_CURB_CEILING_Z:
		return false
	for rect: Rect2 in prop_rects:
		var limit := minf(OUTDOOR_PROP_CLEARANCE_M, _dist_to_rect(origin, rect))
		if _dist_to_rect(candidate, rect) < limit - 1e-4:
			return false
	for rect: Rect2 in ent_rects:
		var limit := minf(OUTDOOR_CLEARANCE_M, _dist_to_rect(origin, rect))
		if _dist_to_rect(candidate, rect) < limit - 1e-4:
			return false
	var gx := origin.x - grid.origin.x
	var gy := origin.y - grid.origin.z
	if gx >= -1.5 and gx <= grid.size.x + 1.5 and gy >= -1.5 and gy <= grid.size.y + 1.5:
		var under := Vector2i(floori(gx), floori(gy))
		var obs: Array[Rect2]
		if g_cache.has(under):
			obs = g_cache[under]
		else:
			obs = _outdoor_grid_obstacles_near(grid, site, under)
			g_cache[under] = obs
		for rect: Rect2 in obs:
			var limit := minf(OUTDOOR_CLEARANCE_M, _dist_to_rect(origin, rect))
			if _dist_to_rect(candidate, rect) < limit - 1e-4:
				return false
	return true


static func _build_prop_buckets() -> void:
	_prop_buckets = {}
	_prop_buckets_built = true
	for spec: Dictionary in LandsideStreetDressing.prop_specs():
		var pos: Vector3 = spec["pos"]
		var half: Vector2 = spec["half"]
		var rect := Rect2(Vector2(pos.x - half.x, pos.z - half.y), half * 2.0)
		var bx0 := floori(rect.position.x / PROP_BUCKET_M)
		var bx1 := floori(rect.end.x / PROP_BUCKET_M)
		var bz0 := floori(rect.position.y / PROP_BUCKET_M)
		var bz1 := floori(rect.end.y / PROP_BUCKET_M)
		for bz in range(bz0, bz1 + 1):
			for bx in range(bx0, bx1 + 1):
				var key := bucket_key_xy(bx, bz)
				var list: Array = _prop_buckets.get(key, [])
				list.append(rect)
				_prop_buckets[key] = list


static func _outdoor_grid_cache(grid: BuildGrid) -> Dictionary:
	if not grid.has_meta(GRID_META_OUTDOOR_WATCH):
		grid.set_meta(GRID_META_OUTDOOR_WATCH, true)
		var wr: WeakRef = weakref(grid)
		var invalidate := func() -> void:
			var g: BuildGrid = wr.get_ref() as BuildGrid
			if g != null:
				g.remove_meta(GRID_META_OUTDOOR_OBS)
		grid.edit_applied.connect(func(_e: BuildEdit, _r: BuildResult) -> void: invalidate.call())
		grid.graph_changed.connect(func(_c: Array[Vector2i]) -> void: invalidate.call())
	if grid.has_meta(GRID_META_OUTDOOR_OBS):
		return grid.get_meta(GRID_META_OUTDOOR_OBS) as Dictionary
	var cache := {}
	grid.set_meta(GRID_META_OUTDOOR_OBS, cache)
	return cache


static func _outdoor_grid_obstacles_near(
	grid: BuildGrid, site: SiteDefinition, under: Vector2i
) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var origin := Vector2(grid.origin.x, grid.origin.z)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cell := under + Vector2i(dx, dy)
			if not grid.in_bounds(cell):
				continue
			var world_cell := origin + Vector2(cell)
			if not SiteRoutes.is_open_ground(grid, site, cell):
				out.append(Rect2(world_cell, Vector2.ONE))
			if grid.wall_kind(cell, BuildGrid.Side.NORTH) != BuildGrid.WallKind.NONE:
				out.append(Rect2(world_cell, Vector2(1.0, 0.0)))
			if grid.wall_kind(cell, BuildGrid.Side.WEST) != BuildGrid.WallKind.NONE:
				out.append(Rect2(world_cell, Vector2(0.0, 1.0)))
			if dy == 1 and grid.wall_kind(cell, BuildGrid.Side.SOUTH) != BuildGrid.WallKind.NONE:
				out.append(Rect2(world_cell + Vector2(0.0, 1.0), Vector2(1.0, 0.0)))
			if dx == 1 and grid.wall_kind(cell, BuildGrid.Side.EAST) != BuildGrid.WallKind.NONE:
				out.append(Rect2(world_cell + Vector2(1.0, 0.0), Vector2(0.0, 1.0)))
	return out


static func _dist_to_rect(pt: Vector2, rect: Rect2) -> float:
	var cx := clampf(pt.x, rect.position.x, rect.end.x)
	var cy := clampf(pt.y, rect.position.y, rect.end.y)
	return pt.distance_to(Vector2(cx, cy))
