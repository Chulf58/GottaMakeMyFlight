class_name CorridorLane
extends RefCounted
## Purely visual wall-clamped right-hand corridor lane offset for walking
## passengers (decision passenger-walking-separation-wall-clamped-right-hand-
## corrido). Walkers moving along indoor corridor paths shift slightly to
## their right so opposite-direction walkers pass shoulder-to-shoulder instead
## of phasing through each other, strictly clamped against walls and obstacles
## and faded cleanly to zero at endpoints, turns, doorways, queues, stations,
## seats, scanners, and stalls. Never mutates sim state.

const LANE_OFFSET_M := 0.24
const CLEARANCE_M := 0.50
const TURN_BLEND_M := 2.4
const ENDPOINT_FADE_M := 2.4
const ACTIVITY_DELAY_M := 2.0
const DOOR_EASE_M := DoorSteer.EASE_M + ENDPOINT_FADE_M
const MAX_SLOPE := 0.11
const TAPER_STEP_M := 0.1
const TAPER_STEPS := 22
const MIN_PATH_MM := 2000
const DOOR_MIN_WEIGHT := 0.35
const CORNER_MIN_WEIGHT := 0.35
const CORNER_DIR_BLEND_M := 1.6
const LEFT_TURN_CAP_FADE_M := 2.8
const LEFT_TURN_ARC_MARGIN := 0.014
const PASS_LOOKAHEAD_M := 2.4
const PASS_BEHIND_M := 0.9
const PASS_RIGHT_OFFSET_M := 0.44
const PASS_INNER_OFFSET_M := -0.04
const PASS_LATERAL_M := 0.45
const PASS_DIR_DOT := 0.85
const PASS_OUTER_MARGIN_M := 0.14
const PASS_OUTER_SLOPE := 0.05
const ONCOMING_LAT_M := 0.9
const ONCOMING_FADE_M := 1.0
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
static var _pass_cache_count := -1
static var _pass_buckets := {}


static func clear_cache() -> void:
	_pass_cache_sim_id = 0
	_pass_cache_tick = -1
	_pass_cache_rev = -1
	_pass_cache_count = -1
	_pass_buckets = {}


## Desired right-hand corridor lateral offset in world space (x, 0, z) for
## `p` in `sim`, or Vector3.ZERO when standing, stationary, near a door/endpoint,
## or boxed in on the right.
static func target_offset(sim: PassengerSim, p: Passenger) -> Vector3:
	if _excluded(sim, p):
		return Vector3.ZERO
	var end_weight := _endpoint_weight(p)
	if end_weight <= 0.001:
		return Vector3.ZERO
	return _lateral_offset(sim, p, end_weight)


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
	sim: PassengerSim, p: Passenger, end_weight: float, door_weight := -1.0
) -> Vector3:
	var grid := sim.grid
	var a := p.path[p.path_index]
	var b := p.path[p.path_index + 1]
	var seg_dir := _seg_dir(a, b)
	var dir := _blended_dir(p, a, b, seg_dir)
	var turn_scale := _corner_weight(p, a, b, seg_dir)
	var right := Vector2(-dir.y, dir.x)
	var pos_local := p.grid_position()
	var d_weight := _door_weight(grid, pos_local) if door_weight < 0.0 else door_weight
	var env_weight := minf(end_weight, minf(d_weight, turn_scale))
	var base_desired := minf(LANE_OFFSET_M * env_weight, _left_turn_cap(p, a, b, seg_dir))
	if base_desired <= 0.001:
		return Vector3.ZERO
	var base_clamped := _tapered_clamp(grid, pos_local, dir, right, base_desired)
	var pass_turn := smoothstep(0.75, 0.99, turn_scale)
	var dist := base_clamped
	if p.pace_mm() > PassengerSim.WALK_MM and pass_turn > 0.001:
		var pass_info := _pass_info(sim, p, pos_local, dir)
		var pass_w := pass_info.x * pass_turn
		if pass_w > 0.001:
			var oncoming_clear := pass_info.y
			var outer_target := minf(
				PASS_RIGHT_OFFSET_M * env_weight,
				_left_turn_cap(p, a, b, seg_dir, PASS_RIGHT_OFFSET_M)
			)
			var outer_cap := _tapered_clamp(
				grid, pos_local, dir, right, outer_target, PASS_OUTER_SLOPE
			)
			var outer_fit := smoothstep(base_desired, base_desired + PASS_OUTER_MARGIN_M, outer_cap)
			var inner_target := PASS_INNER_OFFSET_M * env_weight
			var fallback_target := lerpf(base_clamped, inner_target, oncoming_clear)
			var pass_target := lerpf(fallback_target, outer_cap, outer_fit)
			var desired_dist := lerpf(base_clamped, pass_target, pass_w)
			dist = _signed_tapered_clamp(grid, pos_local, dir, right, desired_dist)
	if absf(dist) <= 0.001:
		return Vector3.ZERO
	return Vector3(right.x * dist, 0.0, right.y * dist)


static func _signed_tapered_clamp(
	grid: BuildGrid, pos_local: Vector2, walk_dir: Vector2, offset_dir: Vector2, desired: float
) -> float:
	if desired >= 0.0:
		return _tapered_clamp(grid, pos_local, walk_dir, offset_dir, desired)
	return -_tapered_clamp(grid, pos_local, walk_dir, -offset_dir, -desired)


static func _pass_info(
	sim: PassengerSim, p: Passenger, pos_local: Vector2, dir: Vector2
) -> Vector2:
	if sim._passengers.size() <= 1:
		return Vector2(0.0, 1.0)
	var buckets := _ensure_pass_cache(sim)
	var center := _pass_bucket(pos_local)
	var my_pace := p.pace_mm()
	var pass_w := 0.0
	var oncoming_clear := 1.0
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var list: Array = buckets.get(Vector2i(center.x + dx, center.y + dy), [])
			for entry: Dictionary in list:
				if int(entry["id"]) == p.id:
					continue
				var q_dir: Vector2 = entry["dir"]
				var dot := q_dir.dot(dir)
				var delta: Vector2 = (entry["pos"] as Vector2) - pos_local
				var long_m := delta.dot(dir)
				var lat_m := absf(delta.x * dir.y - delta.y * dir.x)
				if dot >= PASS_DIR_DOT and my_pace > int(entry["pace"]):
					if (
						lat_m <= PASS_LATERAL_M + 0.15
						and long_m >= -PASS_BEHIND_M
						and long_m <= PASS_LOOKAHEAD_M
					):
						var lat_w := smoothstep(PASS_LATERAL_M + 0.15, PASS_LATERAL_M * 0.6, lat_m)
						var enter_w := smoothstep(PASS_LOOKAHEAD_M, 0.4, long_m)
						var exit_w := smoothstep(-PASS_BEHIND_M, 0.0, long_m)
						pass_w = maxf(pass_w, minf(enter_w, exit_w) * lat_w)
				elif dot <= -PASS_DIR_DOT:
					var lat_clear := smoothstep(ONCOMING_LAT_M - 0.35, ONCOMING_LAT_M + 0.25, lat_m)
					var fwd_clear := smoothstep(
						PASS_LOOKAHEAD_M, PASS_LOOKAHEAD_M + ONCOMING_FADE_M, long_m
					)
					var back_clear := smoothstep(
						-PASS_BEHIND_M, -PASS_BEHIND_M - ONCOMING_FADE_M, long_m
					)
					oncoming_clear = minf(
						oncoming_clear, maxf(lat_clear, maxf(fwd_clear, back_clear))
					)
	return Vector2(pass_w, oncoming_clear)


static func _ensure_pass_cache(sim: PassengerSim) -> Dictionary:
	var sim_id := sim.get_instance_id()
	var count := sim._passengers.size()
	if (
		_pass_cache_sim_id == sim_id
		and _pass_cache_tick == sim.tick
		and _pass_cache_rev == sim.revision
		and _pass_cache_count == count
	):
		return _pass_buckets
	_pass_cache_sim_id = sim_id
	_pass_cache_tick = sim.tick
	_pass_cache_rev = sim.revision
	_pass_cache_count = count
	_pass_buckets = {}
	for q in sim._passengers:
		if _excluded(sim, q):
			continue
		var pos := q.grid_position()
		var bucket := _pass_bucket(pos)
		var list: Array = _pass_buckets.get(bucket, [])
		(
			list
			. append(
				{
					"id": q.id,
					"pos": pos,
					"dir": _seg_dir(q.path[q.path_index], q.path[q.path_index + 1]),
					"pace": q.pace_mm(),
				}
			)
		)
		_pass_buckets[bucket] = list
	return _pass_buckets


static func _pass_bucket(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / PASS_BUCKET_M), floori(pos.y / PASS_BUCKET_M))


static func _left_turn_cap(
	p: Passenger, a: Vector2i, b: Vector2i, cur: Vector2, max_offset := LANE_OFFSET_M
) -> float:
	var cap := max_offset
	var reach := CORNER_DIR_BLEND_M + LEFT_TURN_CAP_FADE_M
	var seg_len := Passenger.segment_mm(a, b) / 1000.0
	var dist_back := p.seg_mm / 1000.0
	for i in range(p.path_index - 1, -1, -1):
		if dist_back >= reach:
			break
		var cand := _seg_dir(p.path[i], p.path[i + 1])
		if cand.dot(cur) < 0.99:
			if cand.cross(cur) < -0.01:
				var kappa := absf(cand.angle_to(cur)) / (2.0 * CORNER_DIR_BLEND_M)
				var arc_cap := LEFT_TURN_ARC_MARGIN / maxf(kappa, 0.01)
				var blend := smoothstep(reach, CORNER_DIR_BLEND_M, dist_back)
				cap = minf(cap, lerpf(max_offset, arc_cap, blend))
			break
		dist_back += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	var dist_fwd := seg_len - p.seg_mm / 1000.0
	for i in range(p.path_index + 1, p.path.size() - 1):
		if dist_fwd >= reach:
			break
		var cand := _seg_dir(p.path[i], p.path[i + 1])
		if cand.dot(cur) < 0.99:
			if cur.cross(cand) < -0.01:
				var kappa := absf(cur.angle_to(cand)) / (2.0 * CORNER_DIR_BLEND_M)
				var arc_cap := LEFT_TURN_ARC_MARGIN / maxf(kappa, 0.01)
				var blend := smoothstep(reach, CORNER_DIR_BLEND_M, dist_fwd)
				cap = minf(cap, lerpf(max_offset, arc_cap, blend))
			break
		dist_fwd += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	return cap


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


static func _corner_weight(p: Passenger, a: Vector2i, b: Vector2i, cur: Vector2) -> float:
	var weight := 1.0
	var seg_len := Passenger.segment_mm(a, b) / 1000.0
	var dist_back := p.seg_mm / 1000.0
	for i in range(p.path_index - 1, -1, -1):
		if dist_back >= TURN_BLEND_M:
			break
		if _seg_dir(p.path[i], p.path[i + 1]).dot(cur) < 0.99:
			weight = minf(weight, smoothstep(0.0, TURN_BLEND_M, dist_back))
			break
		dist_back += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	var dist_fwd := seg_len - p.seg_mm / 1000.0
	for i in range(p.path_index + 1, p.path.size() - 1):
		if dist_fwd >= TURN_BLEND_M:
			break
		if _seg_dir(p.path[i], p.path[i + 1]).dot(cur) < 0.99:
			weight = minf(weight, smoothstep(0.0, TURN_BLEND_M, dist_fwd))
			break
		dist_fwd += Passenger.segment_mm(p.path[i], p.path[i + 1]) / 1000.0
	return lerpf(CORNER_MIN_WEIGHT, 1.0, weight)


## Clamps `desired` strictly at `pos_local` and caps spatial slope both ahead
## and behind along `walk_dir` at MAX_SLOPE so approaching or passing any
## obstacle or wall corner stays within a walking step per tick.
static func _tapered_clamp(
	grid: BuildGrid,
	pos_local: Vector2,
	walk_dir: Vector2,
	offset_dir: Vector2,
	desired: float,
	max_slope := MAX_SLOPE
) -> float:
	var obs_cache := _grid_obs_cache(grid)
	var under := Vector2i(floori(pos_local.x), floori(pos_local.y))
	var under_obs := _cached_obstacles(grid, obs_cache, under)
	var limit := _clamp_distance(pos_local, offset_dir, desired, under_obs)
	if walk_dir.length_squared() < 1e-6 or limit <= 0.001:
		return limit
	var step_m := TAPER_STEP_M if max_slope >= MAX_SLOPE else TAPER_STEP_M * (MAX_SLOPE / max_slope)
	var last_cell := under
	var last_obs := under_obs
	for k in range(-TAPER_STEPS, TAPER_STEPS + 1):
		if k == 0:
			continue
		var s := k * step_m
		if absf(s) * max_slope >= limit:
			continue
		var sample := pos_local + walk_dir * s
		var s_cell := Vector2i(floori(sample.x), floori(sample.y))
		if s_cell != last_cell:
			last_cell = s_cell
			last_obs = _cached_obstacles(grid, obs_cache, s_cell)
		if last_obs.is_empty():
			continue
		var d_sample := _clamp_distance(sample, offset_dir, desired, last_obs)
		limit = minf(limit, d_sample + absf(s) * max_slope)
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
	if cache.has(under):
		return cache[under]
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
		if BuildCatalog.is_passenger_door(record["def"]):
			var step := DoorPlacement.back_step(record["facing"])
			var out := Vector2(step)
			var plane := grid.cell_to_world(record["anchor"]) + Vector3(step.x, 0.0, step.y) * 0.5
			doors.append([Vector2(plane.x - origin.x, plane.z - origin.z), out])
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
static func _door_weight(grid: BuildGrid, pos_local: Vector2) -> float:
	var doors := _door_list(grid)
	if doors.is_empty():
		return 1.0
	var weight := 1.0
	var max_reach := maxf(DOOR_EASE_M, DoorSteer.LATERAL_M + ENDPOINT_FADE_M)
	for entry: Array in doors:
		var rel := pos_local - (entry[0] as Vector2)
		if absf(rel.x) > max_reach or absf(rel.y) > max_reach:
			continue
		var out: Vector2 = entry[1]
		weight = minf(weight, _edge_door_weight(rel.dot(out), rel.dot(Vector2(out.y, -out.x))))
	return weight


static func _edge_door_weight(d_plane: float, d_axis: float) -> float:
	var plane_w := smoothstep(DoorSteer.EASE_M, DOOR_EASE_M, absf(d_plane))
	var axis_w := smoothstep(
		DoorSteer.LATERAL_M, DoorSteer.LATERAL_M + ENDPOINT_FADE_M, absf(d_axis)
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
		var limit := minf(CLEARANCE_M, _dist_to_rect(origin, rect))
		if _dist_to_rect(candidate, rect) < limit - 1e-4:
			return false
	return true


static func _dist_to_rect(pt: Vector2, rect: Rect2) -> float:
	var cx := clampf(pt.x, rect.position.x, rect.end.x)
	var cy := clampf(pt.y, rect.position.y, rect.end.y)
	return pt.distance_to(Vector2(cx, cy))
