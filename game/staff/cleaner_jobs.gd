class_name CleanerJobs
extends RefCounted
## What a cleaner (StaffMember.Role.CLEANER) works on, and how long it takes
## (decision cleaner-staff-and-messes-visits-leave-messes-bins-fill-pooled-
## cleaners-nearest-mess). Cleaners are a pool with no station: an idle cleaner
## takes the nearest job nobody has claimed, a mess (MessSim) or a full bin, by
## the length of the staff path to the cell it works from (its spot: a mess's
## approach cell, the first walkable cell around a bin). StaffSim claims the
## job, walks the cleaner there, puts it on duty for work_ticks() and then
## cleans the mess or empties the bin.
##
## The search is bounded: the unclaimed jobs a cleaner may have a way to (the
## same staff reach region; every job when the grid has no entrance and so no
## regions) are tried nearest first in a straight line (Chebyshev, from where
## it stands or, in the pool, from the nearest entrance door) until
## SEARCH_CANDIDATES of them have a path or MAX_PATH_TRIES paths were tried,
## whichever comes first, and the shortest path found wins; ties go to a mess
## before a bin, then to the lower id. A few jobs it has no way to never hide
## a reachable one behind them; more than MAX_PATH_TRIES - 1 nearer
## unreachable jobs can, until some are cleaned (the bounded cost, paid once a
## beat while its searches fail). A job outside the bound can lose to a nearer
## one by a straight line that is longer by path. Nothing is random.

## Ticks of cleaning, by MessSim.Kind (LITTER, SPILL, TOILET). Tuning values: a
## check-in takes PassengerSim.CHECKIN_TICKS (60).
const CLEAN_TICKS: Array[int] = [30, 45, 60]
## Extra ticks for grown litter.
const GROWN_EXTRA_TICKS := 30
## Ticks to empty a bin.
const EMPTY_TICKS := 40
## Ticks to toss a tied trash bag into a bin or utility exit.
const TOSS_BAG_TICKS := 12
## Ticks to pause between idle corridor/bin patrol waypoints.
const PATROL_PAUSE_TICKS := 50
const PATROL_MIN_CELLS := 4
const PATROL_MAX_CELLS := 24
## How many jobs with a path one search compares.
const SEARCH_CANDIDATES := 6
## The most paths one search tries, found or not: a cleaner with no way to
## most jobs (no entrance, so no reach regions to filter by) stops here.
const MAX_PATH_TRIES := 12

## How many paths nearest() has tried, for tests and profiling.
static var path_calls := 0
static var _pool_wp_key: Array = []
static var _pool_wp_cache: Array[Vector2i] = []
static var _pool_wp_cached := false
static var _grid_patrol_key: Array = []
static var _grid_patrol_bins: Array[Vector2i] = []
static var _grid_patrol_cells: Array[Vector2i] = []
static var _grid_patrol_cached := false
static var _nearest_key: Array = []
static var _nearest_memo: Dictionary = {}


static func clear_patrol_cache() -> void:
	_pool_wp_key = []
	_pool_wp_cache = []
	_pool_wp_cached = false
	_grid_patrol_key = []
	_grid_patrol_bins = []
	_grid_patrol_cells = []
	_grid_patrol_cached = false
	_nearest_key = []
	_nearest_memo.clear()


## How long `m` works at its job once it arrives: by the mess's kind (more for
## grown litter), or EMPTY_TICKS for a bin. 0 with no job.
static func work_ticks(staff: StaffSim, m: StaffMember) -> int:
	if m.job == 0:
		return 0
	if m.job_bin:
		return EMPTY_TICKS
	var mess := staff.sim.messes.get_mess(m.job)
	if mess.is_empty():
		return 0
	return clean_ticks(int(mess["kind"]), mess["grown"])


## Ticks of cleaning a mess of `kind` (MessSim.Kind) takes, grown or not.
static func clean_ticks(kind: int, grown: bool) -> int:
	return CLEAN_TICKS[kind] + (GROWN_EXTRA_TICKS if grown else 0)


## Whether `m`'s job is still there: its mess, or a bin on the grid.
static func exists(staff: StaffSim, m: StaffMember) -> bool:
	if m.job_bin:
		return staff.sim.grid.get_object(m.job).get("def", &"") == MessSim.BIN_ID
	return not staff.sim.messes.get_mess(m.job).is_empty()


## The cell the job is on: the mess's cell or the bin's anchor; NO_CELL with
## no job, or one that is gone.
static func job_cell(staff: StaffSim, m: StaffMember) -> Vector2i:
	if m.job == 0 or not exists(staff, m):
		return StaffMember.NO_CELL
	if m.job_bin:
		return staff.sim.grid.get_object(m.job)["anchor"]
	return staff.sim.messes.get_mess(m.job)["cell"]


## The cell `m` works its job from (spot_of()), or NO_CELL.
static func job_spot(staff: StaffSim, m: StaffMember) -> Vector2i:
	if m.job == 0 or not exists(staff, m):
		return StaffMember.NO_CELL
	return spot_of(staff, m.job, m.job_bin)


## The cell a cleaner works job `id` from: a mess's approach cell, or the
## first walkable cell around bin `id` (MessSim.approach_for()).
static func spot_of(staff: StaffSim, id: int, bin: bool) -> Vector2i:
	if bin:
		var anchor: Vector2i = staff.sim.grid.get_object(id)["anchor"]
		return MessSim.approach_for(staff.sim.grid, anchor)
	return staff.sim.messes.get_mess(id)["approach"]


## The cleaner whose job is emptying `bin`, or 0. A bin's claim is its
## cleaner's job; nothing else holds it.
static func bin_holder(staff: StaffSim, bin: int) -> int:
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m.job_bin and m.job == bin:
			return id
	return 0


## The job idle `m` takes now: {"job", "bin", "path"} with the path from
## where it stands (from an entrance's door cell in the pool), or {} for none.
## Active messes and full bins take priority; proactive >= 50% bins run only
## when no reachable mess or full bin is waiting.
static func nearest(
	staff: StaffSim, m: StaffMember, has_sig: bool = false, given_sig: int = 0
) -> Dictionary:
	var starts := _starts(staff, m)
	if starts.is_empty():
		return {}
	var can_memo := staff != null and not staff.forecast and staff._can_hold_grid_cache()
	var memo_key: Array = []
	if can_memo:
		var grid := staff.sim.grid
		var nkey := [
			staff.get_instance_id(),
			staff.sim.tick,
			grid.route_version() if grid != null else -1,
			staff.sim.env_revision,
		]
		if _nearest_key != nkey:
			_nearest_key = nkey
			_nearest_memo.clear()
		var sig := given_sig if has_sig else unclaimed_signature(staff)
		memo_key = [m.id, m.at, sig]
		if _nearest_memo.has(memo_key):
			var cached: Dictionary = _nearest_memo[memo_key]
			if cached.is_empty():
				return {}
			return {
				"job": cached["job"],
				"bin": cached["bin"],
				"path": (cached["path"] as Array[Vector2i]).duplicate(),
			}
	var bin_claims := _bin_claims(staff)
	var urgent: Array = []
	var messes := staff.sim.messes
	for id in messes.mess_ids():
		var mess := messes.get_mess(id)
		if int(mess["claimed_by"]) == 0:
			_consider(staff, urgent, starts, id, false, mess["approach"])
	for bin in messes.full_bins():
		if not bin_claims.has(bin):
			_consider(staff, urgent, starts, bin, true, spot_of(staff, bin, true))
	var best := _pick_nearest(staff, m, urgent)
	if best.is_empty() and urgent.size() <= MAX_PATH_TRIES:
		var proactive: Array = []
		for bin in messes.proactive_bins():
			if not bin_claims.has(bin):
				_consider(staff, proactive, starts, bin, true, spot_of(staff, bin, true))
		best = _pick_nearest(staff, m, proactive)
	if can_memo:
		if best.is_empty():
			_nearest_memo[memo_key] = {}
		else:
			_nearest_memo[memo_key] = {
				"job": best["job"],
				"bin": best["bin"],
				"path": (best["path"] as Array[Vector2i]).duplicate(),
			}
	return best


static func _bin_claims(staff: StaffSim) -> Dictionary:
	var claims := {}
	for id in staff.member_ids():
		var other := staff.get_member(id)
		if other.job_bin:
			claims[other.job] = id
	return claims


static func _pick_nearest(staff: StaffSim, m: StaffMember, found: Array) -> Dictionary:
	found.sort_custom(_before)
	var best := {}
	var best_mm := 0
	var reached := 0
	for i in mini(found.size(), MAX_PATH_TRIES):
		var entry: Array = found[i]
		path_calls += 1
		var way := StaffPosts.path_in(staff, m, entry[3])
		if way.is_empty():
			continue
		var mm := Passenger.path_mm(way)
		if best.is_empty() or mm < best_mm:
			best = {"job": entry[2], "bin": entry[1], "path": way}
			best_mm = mm
		reached += 1
		if reached == SEARCH_CANDIDATES:
			break
	return best


static func bag_work_ticks() -> int:
	return TOSS_BAG_TICKS


## Cell the cleaner stands on to drop or toss its carried bag, or NO_CELL.
static func bag_spot(staff: StaffSim, m: StaffMember) -> Vector2i:
	if m.bag_carry == StaffMember.BagCarry.NONE or m.bag_target == 0:
		return StaffMember.NO_CELL
	var grid := staff.sim.grid
	if m.bag_carry == StaffMember.BagCarry.TO_BIN:
		var rec := grid.get_object(m.bag_target)
		if rec.get("def", &"") != MessSim.BIN_ID:
			return StaffMember.NO_CELL
		return MessSim.approach_for(grid, rec["anchor"])
	if not staff.sim.layout.entrances.has(m.bag_target):
		return StaffMember.NO_CELL
	var cells := staff.sim.layout.door_cells(grid, m.bag_target)
	if cells.is_empty():
		return StaffMember.NO_CELL
	if m.is_moving() and cells.has(m.path_end()):
		return m.path_end()
	if cells.has(m.at):
		return m.at
	if not m.in_pool():
		for cell in cells:
			if StaffPosts._joined(grid, m.at, cell):
				return cell
	return cells[0]


## Target object anchor/cell the cleaner faces while tossing a carried bag, or NO_CELL.
static func bag_cell(staff: StaffSim, m: StaffMember) -> Vector2i:
	if m.bag_carry == StaffMember.BagCarry.NONE or m.bag_target == 0:
		return StaffMember.NO_CELL
	var grid := staff.sim.grid
	if m.bag_carry == StaffMember.BagCarry.TO_BIN:
		var rec := grid.get_object(m.bag_target)
		if rec.get("def", &"") != MessSim.BIN_ID:
			return StaffMember.NO_CELL
		return rec["anchor"]
	if not staff.sim.layout.entrances.has(m.bag_target):
		return StaffMember.NO_CELL
	return bag_spot(staff, m)


## Whether `m`'s carried bag destination still exists and can accept the bag.
static func bag_target_valid(staff: StaffSim, m: StaffMember) -> bool:
	if m.bag_carry == StaffMember.BagCarry.NONE:
		return false
	if bag_spot(staff, m) == StaffMember.NO_CELL:
		return false
	if m.bag_carry == StaffMember.BagCarry.TO_BIN:
		return staff.sim.messes.fill_of(m.bag_target) < MessSim.BIN_CAPACITY
	return true


## Picks the nearest reachable bag disposal destination: non-full bin when
## `prefer_exit` is false, falling back to (or going directly to when true) the
## nearest reachable entrance door cell. Returns {} when nothing is reachable.
static func plan_bag_disposal(staff: StaffSim, m: StaffMember, prefer_exit: bool) -> Dictionary:
	var starts := _starts(staff, m)
	if starts.is_empty():
		return {}
	var grid := staff.sim.grid
	var messes := staff.sim.messes
	if not prefer_exit:
		var bins: Array = []
		for id in grid.object_ids():
			var rec := grid.get_object(id)
			if rec.get("def", &"") != MessSim.BIN_ID:
				continue
			if messes.fill_of(id) >= MessSim.BIN_CAPACITY:
				continue
			var spot := MessSim.approach_for(grid, rec["anchor"])
			_consider(staff, bins, starts, id, true, spot)
		var bin_pick := _pick_nearest(staff, m, bins)
		if not bin_pick.is_empty():
			return {
				"carry": StaffMember.BagCarry.TO_BIN,
				"target": int(bin_pick["job"]),
				"path": bin_pick["path"],
			}
	var exits: Array = []
	for door in staff.sim.layout.entrances:
		for spot in staff.sim.layout.door_cells(grid, door):
			_consider(staff, exits, starts, door, false, spot)
	var exit_pick := _pick_nearest(staff, m, exits)
	if not exit_pick.is_empty():
		return {
			"carry": StaffMember.BagCarry.TO_EXIT,
			"target": int(exit_pick["job"]),
			"path": exit_pick["path"],
		}
	return {}


## Where a search measures from: the member's cell, or every entrance's door
## cell for one in the pool.
static func _starts(staff: StaffSim, m: StaffMember) -> Array[Vector2i]:
	var starts: Array[Vector2i] = []
	if not m.in_pool():
		starts.append(m.at)
		return starts
	for door in staff.sim.layout.entrances:
		starts.append_array(staff.sim.layout.door_cells(staff.sim.grid, door))
	return starts


## Adds job `id` worked from `spot` to `found` as [distance, bin, id, spot],
## unless no start shares its staff reach region (no way there).
static func _consider(
	staff: StaffSim,
	found: Array,
	starts: Array[Vector2i],
	id: int,
	bin: bool,
	spot: Vector2i,
) -> void:
	if spot == StaffMember.NO_CELL:
		return
	var reach := staff.sim.grid.staff_reach()
	var distance := -1
	for start in starts:
		if not reach.is_empty() and (not reach.has(start) or reach.get(spot) != reach[start]):
			continue
		var d := maxi(absi(spot.x - start.x), absi(spot.y - start.y))
		if distance < 0 or d < distance:
			distance = d
	if distance >= 0:
		found.append([distance, bin, id, spot])


## Nearer first, then a mess before a bin, then the lower id.
static func _before(a: Array, b: Array) -> bool:
	if a[0] != b[0]:
		return a[0] < b[0]
	if a[1] != b[1]:
		return not a[1]
	return a[2] < b[2]


## Deterministic hash of currently unclaimed messes and unheld full or proactive
## bins so idle/patrolling cleaners wake up on the exact tick a new job appears.
static func unclaimed_signature(staff: StaffSim) -> int:
	if staff == null or staff.sim == null:
		return 0
	var bin_claims := _bin_claims(staff)
	var h := 17
	var any := false
	var messes := staff.sim.messes
	for id in messes.mess_ids():
		var mess := messes.get_mess(id)
		if int(mess["claimed_by"]) == 0:
			h = h * 31 + id
			any = true
	for bin in messes.full_bins():
		if not bin_claims.has(bin):
			h = h * 37 + bin
			any = true
	for bin in messes.proactive_bins():
		if not bin_claims.has(bin):
			h = h * 41 + bin
			any = true
	return h if any else 0


## Picks a deterministic indoor corridor/bin patrol path for idle cleaner `m`,
## or [] when no reachable indoor patrol point exists.
static func patrol_path(staff: StaffSim, m: StaffMember, tick: int) -> Array[Vector2i]:
	var empty: Array[Vector2i] = []
	if staff == null or staff.sim == null or staff.sim.grid == null:
		return empty
	var starts := _starts(staff, m)
	if starts.is_empty():
		return empty
	var grid := staff.sim.grid
	var reach := grid.staff_reach()
	if not m.in_pool() and not reach.is_empty() and not reach.has(m.at):
		return empty
	var waypoints: Array[Vector2i] = []
	var pool_key := []
	var cached := false
	if m.in_pool() and not staff.forecast and staff._can_hold_grid_cache():
		pool_key = [
			staff.get_instance_id(),
			grid.get_instance_id(),
			grid.route_version(),
			staff.sim.env_revision,
		]
		if _pool_wp_cached and _pool_wp_key == pool_key:
			waypoints = _pool_wp_cache
			cached = true
	if not cached:
		var pool_parts := _patrol_cell_pool(staff, grid)
		var bin_spots: Array[Vector2i] = pool_parts[0]
		var strided_cells: Array[Vector2i] = pool_parts[1]
		var seen := {}
		for spot in bin_spots:
			if _reachable_waypoint(grid, reach, starts, spot):
				if not seen.has(spot):
					seen[spot] = true
					waypoints.append(spot)
		var check_reach := not reach.is_empty()
		for cell in strided_cells:
			if seen.has(cell):
				continue
			if check_reach and not reach.has(cell):
				continue
			if _within_patrol_band(starts, cell, PATROL_MIN_CELLS, PATROL_MAX_CELLS):
				seen[cell] = true
				waypoints.append(cell)
		if not waypoints.is_empty():
			waypoints.sort_custom(
				func(a: Vector2i, b: Vector2i) -> bool:
					return a.y < b.y if a.y != b.y else a.x < b.x
			)
		if not pool_key.is_empty():
			_pool_wp_key = pool_key
			_pool_wp_cache = waypoints.duplicate()
			_pool_wp_cached = true
	if waypoints.is_empty():
		return empty
	var base_idx := posmod(tick + m.id * 37 + m.at.x * 13 + m.at.y * 29, waypoints.size())
	var tries := mini(4, waypoints.size())
	for step in tries:
		var target := waypoints[(base_idx + step) % waypoints.size()]
		if not m.in_pool() and target == m.at:
			continue
		var way := StaffPosts.path_in(staff, m, target)
		if way.size() >= 2:
			return way
	return empty


static func _reachable_waypoint(
	grid: BuildGrid, reach: Dictionary, starts: Array[Vector2i], cell: Vector2i
) -> bool:
	if not grid.is_indoor(cell) or not grid.is_walkable(cell) or grid.is_belt_cell(cell):
		return false
	if reach.is_empty():
		return true
	for start in starts:
		if reach.has(start) and reach.get(cell) == reach[start]:
			return true
	return false


static func _patrol_cell_pool(staff: StaffSim, grid: BuildGrid) -> Array:
	var can_cache := not staff.forecast and staff._can_hold_grid_cache()
	var gkey := [grid.get_instance_id(), grid.route_version(), staff.sim.env_revision]
	if can_cache and _grid_patrol_cached and _grid_patrol_key == gkey:
		return [_grid_patrol_bins, _grid_patrol_cells]
	var bins := staff.patrol_bin_spots()
	var cells: Array[Vector2i] = []
	for y in range(0, grid.size.y, 4):
		for x in range(0, grid.size.x, 4):
			var cell := Vector2i(x, y)
			if not grid.is_indoor(cell) or not grid.is_walkable(cell) or grid.is_belt_cell(cell):
				continue
			if grid.object_at(cell) != 0:
				continue
			cells.append(cell)
	if can_cache:
		_grid_patrol_key = gkey
		_grid_patrol_bins = bins
		_grid_patrol_cells = cells
		_grid_patrol_cached = true
	return [bins, cells]


static func _within_patrol_band(
	starts: Array[Vector2i], cell: Vector2i, min_d: int, max_d: int
) -> bool:
	for start in starts:
		var d := maxi(absi(cell.x - start.x), absi(cell.y - start.y))
		if d >= min_d and d <= max_d:
			return true
	return false
