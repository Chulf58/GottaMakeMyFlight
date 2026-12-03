class_name StationQueue
extends RefCounted
## The external queue rules of a desk or security station, on PassengerSim's
## {"lane", "holding"} record: shared with SecurityForecast's replay, so the
## forecast moves a queue as the sim does.
##
## A station's line is its lane cells then its hold cells
## (TerminalLayout.line_of()); member i of its queue (the lane, then the
## holding list) has line[i] as its place (decision full-queue-design-a-derived-
## hold-line-behind-each-lane-gives). The line's order is the order people
## stand in (decision hold-line-rebuild-the-security-line-follows-where-people-
## sta): one walker at a time holds the claim on the tail, the one that would
## reach it soonest when the claim is free, latched until it enters there as
## the queue's last member; every other walker keeps its reservation and waits
## short of the line. All of it is settled once a tick, before anyone steps
## (arrive()), by PassengerSim and SecurityForecast alike.

## Moves passengers from the holding list into free places at the back of
## the lane, first come first; returns them. Each keeps its index in the
## queue, so its place on the line.
## How much sooner another walker must be able to reach the tail than the one
## holding the claim for the claim to pass to it (_pass_claim()): two cells at
## a walk. Once passed, the new claimant heads straight for the tail and the
## old one stops at least a step short of it, so the old one can never come
## back that far ahead and the claim does not flip back.
const PASS_TICKS := 20
const DIAGONAL_STEPS: Array[Vector2i] = [
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)
]


static func promote(queue: Dictionary, cells: Array) -> Array[int]:
	var moved: Array[int] = []
	var lane: Array = queue["lane"]
	var holding: Array = queue["holding"]
	while not holding.is_empty() and lane.size() < cells.size():
		var id: int = holding.pop_front()
		lane.append(id)
		moved.append(id)
	return moved


## Puts passenger `id` at the back of the lane, or in the holding list when
## the lane is full or holders still wait for a lane place (an admission frees
## one before promote() runs again): a newcomer steps onto the line behind the
## holders, so it is never ordered ahead of them (decision hold-line-as-built-
## physical-line-order-one-latched-tail-clai, rule 1). Returns whether it got
## a lane place.
static func join(queue: Dictionary, cells: Array, id: int) -> bool:
	if (queue["lane"] as Array).size() < cells.size() and (queue["holding"] as Array).is_empty():
		(queue["lane"] as Array).append(id)
		return true
	(queue["holding"] as Array).append(id)
	return false


## The passengers in `queue`: its lane, then its holding list.
static func members(queue: Dictionary) -> Array:
	return (queue["lane"] as Array) + (queue["holding"] as Array)


static func size_of(queue: Dictionary) -> int:
	return (queue["lane"] as Array).size() + (queue["holding"] as Array).size()


## The path from `from` to `line[index]`: along the line when `from` is on it
## at or behind `index` without an occupied intermediate cell, otherwise routed
## around `occupied` (defaulting to the line's cells ahead of `index`) when a
## walkable detour exists, falling back cleanly to the direct route when none
## exists.
static func path_to(
	grid: BuildGrid, line: Array, from: Vector2i, index: int, occupied: Array = []
) -> Array[Vector2i]:
	var at := line.find(from)
	var shut: Array = occupied if not occupied.is_empty() else line.slice(0, index)
	if at < 0:
		var around := grid.find_path_around(from, line[index], shut)
		return around if not around.is_empty() else grid.find_path(from, line[index])
	if at < index:
		var around := grid.find_path_around(from, line[index], shut)
		if not around.is_empty():
			return around
	elif not occupied.is_empty() and _line_blocked(line, index, at, occupied):
		var around := grid.find_path_around(from, line[index], occupied)
		if not around.is_empty():
			return around
	var path: Array[Vector2i] = []
	var step := -1 if index < at else 1
	for i in range(at, index + step, step):
		path.append(line[i])
	return path


static func _line_blocked(line: Array, index: int, at: int, occupied: Array) -> bool:
	for i in range(index + 1, at):
		if occupied.has(line[i]):
			return true
	return false


## The index of the next free cell of `line` for a walker to join on: past
## the queue's size and past every line cell a member stands on or is
## stepping onto, so a newcomer never joins on a cell a member has not left
## yet. It then joins as the queue's last member behind its place and moves
## up with the ripple (QueueRipple). `by_id` maps ids to passengers; `index`,
## when given, maps each cell of `line` to its index (line_index()).
static func free_index(queue: Dictionary, line: Array, by_id: Dictionary, index := {}) -> int:
	if index.is_empty():
		index = line_index(line)
	var free := size_of(queue)
	for at: int in 2:
		for id: int in queue["holding" if at == 1 else "lane"]:
			var p: Passenger = by_id[id]
			free = maxi(free, int(index.get(p.at, -1)) + 1)
			if p.is_moving():
				free = maxi(free, int(index.get(p.path[p.path_index + 1], -1)) + 1)
	return free


## The way a walker reserving place `slot` of `queue` sets off on from `from`,
## the station choice of the sim and of SecurityForecast: to its slot, or to
## the free index when members stand further back (free_index()), never past
## the line's last cell; it keeps off the members' block, line[0..free-1],
## but may cross the empty cells past it, which are kept for walkers still on
## their way (approach(), `shut`).
static func set_off(
	grid: BuildGrid,
	queue: Dictionary,
	line: Array,
	by_id: Dictionary,
	from: Vector2i,
	slot: int,
	known: Dictionary = {},
	station: int = -1
) -> Array[Vector2i]:
	if station < 0:
		var free := free_index(queue, line, by_id)
		return approach(grid, line, from, mini(maxi(slot, free), line.size() - 1), free)
	var mine_known: Array = known.get(station, [])
	var rver := grid.route_version()
	if mine_known.size() < 7 or not is_same(mine_known[0], line) or int(mine_known[5]) != rver:
		mine_known = [line, line_index(line), {}, {}, {}, rver, {}]
		known[station] = mine_known
	var index: Dictionary = mine_known[1]
	var set_off_paths: Dictionary = mine_known[6]
	var free := free_index(queue, line, by_id, index)
	var target := mini(maxi(slot, free), line.size() - 1)
	var key := [from, target, mini(free, target)]
	var cached: Array[Vector2i]
	if set_off_paths.has(key):
		cached = set_off_paths[key]
	else:
		cached = approach(grid, line, from, target, free)
		set_off_paths[key] = cached
	return cached.duplicate()


## Cell -> its index on `line`, the first when a cell repeats.
static func line_index(line: Array) -> Dictionary:
	var index := {}
	for i in line.size():
		if not index.has(line[i]):
			index[line[i]] = i
	return index


## The path from `from` to `line[index]` for a walker joining there: one that
## steps onto it facing the front of the line or across it (_faces_front()).
## When the plain way would come at it from the front side it comes round by
## line[index + 1], or, for the line's last cell, by a neighbour beside or
## behind it off the line. A walker stopping with its back to the front would
## leave its pulled roller trailing into the passenger ahead.
## No way here walks over the line's cells ahead of the one it heads for
## (_walk_to(); decision queue-walkers-route-around-their-own-line-a-walker-
## heading-t): the queue stands there. `shut`, when given and below `index`,
## keeps it off line[0..shut-1] only.
static func approach(
	grid: BuildGrid, line: Array, from: Vector2i, index: int, shut := -1
) -> Array[Vector2i]:
	var ahead := index if shut < 0 else mini(shut, index)
	var path := _walk_to(grid, line, from, index, ahead)
	if path.size() < 2 or _faces_front(line, index, path[path.size() - 2]):
		return path
	var cell: Vector2i = line[index]
	var rounds: Array[Vector2i] = []
	if index + 1 < line.size():
		rounds.append(line[index + 1])
	else:
		for step: Vector2i in BuildGrid.SIDE_STEP:
			var near := cell + step
			if not line.has(near) and _faces_front(line, index, near):
				rounds.append(near)
	for near in rounds:
		if near != from and not grid.can_passenger_route(near, cell):
			continue
		# The way round keeps off line[index] too: it steps onto it last.
		var round := _walk_to(
			grid, line, from, line.find(near), index + 1 if ahead == index else ahead, near
		)
		if not round.is_empty():
			round.append(cell)
			return round
	return path


## The path from `from` to line[`index`] (or to `to`, a cell off the line,
## when `index` is -1) that never steps onto line[0..shut-1], the cells ahead:
## along the line from a cell of it at or behind line[index] (path_to()),
## otherwise the grid's path round them, which takes a walker standing on one
## off it on its first step. With no way round it is the plain way, as before
## the shut, which walks over them (the probe counts these).
static func _walk_to(
	grid: BuildGrid, line: Array, from: Vector2i, index: int, shut: int, to := Vector2i.ZERO
) -> Array[Vector2i]:
	var at := line.find(from)
	if index >= 0 and at >= index:
		return path_to(grid, line, from, index)
	var cell: Vector2i = line[index] if index >= 0 else to
	var path := grid.find_path_around(from, cell, line.slice(0, shut))
	if path.is_empty():
		return path_to(grid, line, from, index) if index >= 0 else grid.find_path(from, cell)
	return path


## Whether a step from `from` onto line[index] faces the front of the line, or
## across it: never away from line[index - 1].
static func _faces_front(line: Array, index: int, from: Vector2i) -> bool:
	if index == 0:
		return true
	var step: Vector2i = line[index] - from
	var front: Vector2i = line[index - 1] - line[index]
	return step.x * front.x + step.y * front.y >= 0


## The tail cell's index, where the claimant enters the queue: past the
## queue's members (free_index()) and past `admitted`, the last line cell an
## admitted passenger still stands on (-1: none, _inside()).
static func tail(free: int, admitted: int) -> int:
	return maxi(free, admitted + 1)


## One tick's line rules, before anyone steps, with one entrant at a time
## (decision hold-line-rebuild-the-security-line-follows-where-people-sta,
## the latched claim). `walkers` (in id order) are committed to a station of
## `queues`, whose lane cells are `lanes` and whose line is `lines`, by
## station; `by_id` maps ids to passengers; `claims` maps a station to the
## walker that holds its claim on the tail (it is changed here).
## - The claimant enters the queue, as its last member, when it stands on the
##   tail cell (tail()) or reaches it at its pace on this tick, and stops
##   there; behind an admitted passenger still unpacking on the lane's first
##   cell it enters one cell back and moves up while that one unpacks
##   (decision hold-line-rebuild-the-security-line-follows-where-people-sta:
##   the line, not the lane, gives back the time the hold line costs). Then
##   the next claimant is chosen, and it too enters on this tick when it can.
## - With no claimant, the walker that would reach the tail soonest (the walk
##   still to go, then id) is latched as it: it heads for the tail and keeps
##   heading for it as the tail moves up, on from the cell it steps to, never
##   back, until it enters, leaves the station, or has no way there
##   (`stranded`).
## - Every other walker keeps its reservation (PassengerStations.slot()) but
##   no cell: it follows on toward the tail and stops a step short of it
##   (_stop_short()). No one enters by passing over a line cell.
## Returns the walkers that entered, a moving one with halt_tick `now`.
## `known` keeps, by station, its line's index (line_index()) and the routes
## approach() found on it, for the next call with the same line and a grid
## that has not changed since (SecurityForecast keeps one per replay); it is
## filled here, and a station whose line is another array starts over.
static func arrive(
	grid: BuildGrid,
	queues: Dictionary,
	lanes: Dictionary,
	lines: Dictionary,
	walkers: Array,
	by_id: Dictionary,
	now: int,
	stranded: Array = [],
	claims: Dictionary = {},
	known: Dictionary = {},
	inside_override: Variant = null
) -> Array[Passenger]:
	var by_station := {}
	var held := {}
	for w: Passenger in walkers:
		if lines.has(w.station) and queues.has(w.station):
			if not by_station.has(w.station):
				by_station[w.station] = []
			(by_station[w.station] as Array).append(w)
			if claims.get(w.station, 0) == w.id:
				held[w.station] = true
	for station: int in claims.keys():
		if not held.has(station):
			claims.erase(station)
	var inside: Dictionary = inside_override if inside_override != null else _inside(by_id)
	var joined: Array[Passenger] = []
	for station: int in by_station:
		var line: Array = lines[station]
		var queue: Dictionary = queues[station]
		var mine_known: Array = known.get(station, [])
		var rver := grid.route_version()
		if mine_known.size() < 7 or not is_same(mine_known[0], line) or int(mine_known[5]) != rver:
			mine_known = [line, line_index(line), {}, {}, {}, rver, {}]
			known[station] = mine_known
		var index: Dictionary = mine_known[1]
		var paths: Dictionary = mine_known[2]
		var hold_bfs: Dictionary = mine_known[3]
		var hold_paths: Dictionary = mine_known[4]
		var admitted := -1
		for cell: Vector2i in inside.get(station, []):
			admitted = maxi(admitted, line.find(cell))
		var mine: Array = by_station[station]
		var free := free_index(queue, line, by_id, index)
		var to := tail(free, admitted)
		while true:
			if not claims.has(station):
				var best := _soonest(grid, mine, line, to, paths)
				if best == null:
					break
				claims[station] = best.id
			var claimant: Passenger = by_id[claims[station]]
			if not _enter(queue, lanes[station], line, index, admitted, claimant, by_id, now):
				break
			joined.append(claimant)
			mine.erase(claimant)
			claims.erase(station)
			free = free_index(queue, line, by_id, index)
			to = tail(free, admitted)
		if claims.has(station):
			_pass_claim(grid, claims, station, by_id, mine, line, to, paths)
		var taken := {}
		for cell: Vector2i in inside.get(station, []):
			taken[cell] = true
		var others: Array[Passenger] = []
		for w: Passenger in mine:
			if claims.get(station, 0) == w.id:
				var onto: int = index.get(w.path[w.path_index + 1], -1) if w.is_moving() else -1
				if onto >= 0 and onto < free and w.path_index + 2 == w.path.size():
					# Stepping onto the cell it headed for, now a member's: back
					# first. One passing over a member's cell walks on.
					turn_back(w)
				_head_for_tail(grid, w, line, to, stranded, paths)
				if not w.is_moving() and not _short_of(index, w.at, to, free):
					taken[w.at] = true
			else:
				others.append(w)
		if not others.is_empty():
			_place_waiting(grid, others, line, index, to, free, taken, paths, hold_bfs, hold_paths)
	_pass_centres(queues, walkers, {}, by_id)
	return joined


## The cells passengers admitted to each station (Stage.SECURITY) stand on, by
## station, among `by_id`'s passengers: a walker enters a line only behind
## the last of them on it (tail()), such as a security lane's first cell,
## where the admitted passenger unpacks.
static func _inside(by_id: Dictionary) -> Dictionary:
	var out := {}
	for p: Passenger in by_id.values():
		if p.stage == Passenger.Stage.SECURITY:
			if not out.has(p.station):
				out[p.station] = []
			(out[p.station] as Array).append(p.at)
	return out


## approach() from `from` to line[`index`], found once per `paths` (routes
## kept for one line on an unchanged grid, arrive()): the same array for
## every ask, so one that commits it to a walker gives the walker a copy.
static func _route(
	grid: BuildGrid, line: Array, from: Vector2i, index: int, paths: Dictionary
) -> Array[Vector2i]:
	var key := Vector3i(from.x, from.y, index)
	if not paths.has(key):
		paths[key] = approach(grid, line, from, index)
	return paths[key]


## Claimant `w` enters `queue` when it stands on the tail cell or reaches it on
## this tick: true when it joined.
static func _enter(
	queue: Dictionary,
	cells: Array,
	line: Array,
	index: Dictionary,
	admitted: int,
	w: Passenger,
	by_id: Dictionary,
	now: int
) -> bool:
	var to := tail(free_index(queue, line, by_id, index), admitted)
	if to >= line.size():
		return false
	var cell: Vector2i = line[to]
	var need := 0
	if w.is_moving():
		if w.path[w.path_index + 1] != cell:
			return false
		need = Passenger.segment_mm(w.at, cell) - w.seg_mm
		if need > w.pace_mm():
			return false
	elif w.at != cell:
		return false
	if w.is_moving():
		w.walk(need)
		_stop_here(w)
		w.halt_tick = now
	join(queue, cells, w.id)
	return true


## The claim on `station`'s tail passes to another walker of `walkers` that
## would reach line[`to`] at least PASS_TICKS sooner than its claimant, by the
## routed walk _soonest() uses (_ticks_to()), the soonest such one (ties to
## the lower id), and stays latched on it; one with no way there never takes
## it, and the old claimant waits on as the others do. A straight-line bound
## (_ticks_at_least()) skips the walkers that cannot be that much sooner
## without finding their route.
static func _pass_claim(
	grid: BuildGrid,
	claims: Dictionary,
	station: int,
	by_id: Dictionary,
	walkers: Array,
	line: Array,
	to: int,
	paths: Dictionary
) -> void:
	if to >= line.size():
		return
	var holder: Passenger = by_id[claims[station]]
	# The claimant heading for the tail walks its route there already.
	var mine := (
		holder.pace_ticks(_rest_mm(holder))
		if holder.is_moving() and holder.path_end() == line[to]
		else _ticks_to(grid, holder, line, to, paths)
	)
	if mine < 0:
		return
	var beat := mine - PASS_TICKS
	var best: Passenger = null
	var best_ticks := 0
	for w: Passenger in walkers:
		if w == holder or _ticks_at_least(w, line[to]) > beat:
			continue
		var ticks := _ticks_to(grid, w, line, to, paths)
		if ticks >= 0 and ticks <= beat and (best == null or ticks < best_ticks):
			best = w
			best_ticks = ticks
	if best != null:
		claims[station] = best.id


## The walk left on moving walker `w`'s path, in mm.
static func _rest_mm(w: Passenger) -> int:
	var mm := Passenger.segment_mm(w.at, w.path[w.path_index + 1]) - w.seg_mm
	for i in range(w.path_index + 1, w.path.size() - 1):
		mm += Passenger.segment_mm(w.path[i], w.path[i + 1])
	return mm


## A bound below the ticks walker `w` takes to reach `cell` by any route
## (_ticks_to()): the rest of its step, then a straight walk (octile) from the
## cell it steps to, at its pace.
static func _ticks_at_least(w: Passenger, cell: Vector2i) -> int:
	var mm := 0
	var from := w.at
	if w.is_moving():
		from = w.path[w.path_index + 1]
		mm = Passenger.segment_mm(w.at, from) - w.seg_mm
	var dx := absi(from.x - cell.x)
	var dy := absi(from.y - cell.y)
	mm += mini(dx, dy) * Passenger.DIAGONAL_MM + absi(dx - dy) * Passenger.STRAIGHT_MM
	return w.pace_ticks(mm)


## Of `walkers`, the one that would reach line[`to`] soonest (ties to the
## lower id, as they come in id order), or null when none can.
static func _soonest(
	grid: BuildGrid, walkers: Array, line: Array, to: int, paths: Dictionary
) -> Passenger:
	if to >= line.size():
		return null
	var best: Passenger = null
	var best_ticks := 0
	for w: Passenger in walkers:
		var ticks := _ticks_to(grid, w, line, to, paths)
		if ticks >= 0 and (best == null or ticks < best_ticks):
			best = w
			best_ticks = ticks
	return best


## The ticks walker `w` would take to reach line[`to`] from where it is, or -1
## with no way there.
static func _ticks_to(
	grid: BuildGrid, w: Passenger, line: Array, to: int, paths: Dictionary
) -> int:
	if not w.is_moving():
		if w.at == line[to]:
			return 0
		var path := _route(grid, line, w.at, to, paths)
		return -1 if path.is_empty() else w.pace_ticks(Passenger.path_mm(path))
	var next := w.path[w.path_index + 1]
	var step := Passenger.segment_mm(w.at, next) - w.seg_mm
	var on := _approach_or_here(grid, line, next, to, paths)
	return -1 if on.is_empty() else w.pace_ticks(step + Passenger.path_mm(on))


## The claimant heads for line[`to`]: on from the cell it steps to when it is
## moving, never back; one with no way there is put in `stranded`.
static func _head_for_tail(
	grid: BuildGrid, w: Passenger, line: Array, to: int, stranded: Array, paths: Dictionary
) -> void:
	if to >= line.size() or w.path_end() == line[to]:
		return
	if not w.is_moving():
		var path := _route(grid, line, w.at, to, paths)
		if path.is_empty():
			stranded.append(w)
		elif path.size() >= 2:
			w.set_path(path.duplicate())
		return
	var on := _approach_or_here(grid, line, w.path[w.path_index + 1], to, paths)
	if on.is_empty():
		stranded.append(w)
		return
	var path: Array[Vector2i] = []
	path.assign(w.path.slice(0, w.path_index + 1))
	path.append_array(on)
	_keep_step(w, path)


## A walker with a reservation but no claim follows on toward the tail and
## stops a step short of it without stacking on another waiting walker:
## settled holders keep their cell, moving walkers stop or divert to the
## nearest free cell around line[`to`], and anyone standing on a held cell
## steps off.
static func _place_waiting(
	grid: BuildGrid,
	others: Array[Passenger],
	line: Array,
	index: Dictionary,
	to: int,
	free: int,
	taken: Dictionary,
	paths: Dictionary,
	hold_bfs: Dictionary = {},
	hold_paths: Dictionary = {}
) -> void:
	var limit := mini(to, line.size() - 1)
	var tail_cell: Vector2i = line[limit]
	var held_spots := _hold_spots(grid, index, to, free, tail_cell, taken, others.size(), hold_bfs)
	var spots: Array[Vector2i] = held_spots[0]
	var rings: Dictionary = held_spots[1]
	var done := {}
	for w: Passenger in others:
		if not w.is_moving() and not _short_of(index, w.at, to, free) and not taken.has(w.at):
			var near := maxi(absi(w.at.x - tail_cell.x), absi(w.at.y - tail_cell.y)) <= 1
			if near or rings.has(w.at):
				taken[w.at] = true
				done[w.id] = true
	for w: Passenger in others:
		if not done.has(w.id) and w.is_moving():
			_keep_moving_short(w, index, to, free, tail_cell, taken, done)
	var shut := _shut_cells(line, to, free)
	for w: Passenger in others:
		if done.has(w.id):
			continue
		if not w.is_moving() and _short_of(index, w.at, to, free):
			step_off(grid, w, line, taken)
			if w.is_moving():
				taken[w.path_end()] = true
			continue
		if (
			not w.is_moving()
			and not taken.has(w.at)
			and not rings.has(w.at)
			and maxi(absi(w.at.x - tail_cell.x), absi(w.at.y - tail_cell.y)) > 1
		):
			# Approach along a line-ended path so PassengerStations.fit_line()
			# does not chop it mid-walk; divert by 1-step hops once near.
			var path := _route(grid, line, w.at, limit, paths)
			if path.size() >= 3 and not _short_of(index, path[1], to, free):
				w.set_path(path.duplicate())
				continue
		_assign_hold_spot(grid, w, index, to, free, spots, rings, taken, shut, hold_paths)


static func _keep_moving_short(
	w: Passenger,
	index: Dictionary,
	to: int,
	free: int,
	_tail_cell: Vector2i,
	taken: Dictionary,
	done: Dictionary
) -> void:
	var next_cell := w.path[w.path_index + 1]
	if int(index.get(next_cell, -1)) in range(0, free):
		turn_back(w)
		if not w.is_moving() and not _short_of(index, w.at, to, free) and not taken.has(w.at):
			taken[w.at] = true
		done[w.id] = true
		return
	var after := w.path_index + 2
	if after < w.path.size() and _short_of(index, w.path[after], to, free):
		_stop_after_step(w)
		if not taken.has(next_cell):
			taken[next_cell] = true
		done[w.id] = true
		return
	if after == w.path.size():
		if not _short_of(index, next_cell, to, free) and not taken.has(next_cell):
			taken[next_cell] = true
		done[w.id] = true
		return
	done[w.id] = true


static func _hold_spots(
	grid: BuildGrid,
	index: Dictionary,
	to: int,
	free: int,
	tail_cell: Vector2i,
	taken: Dictionary,
	need: int,
	hold_bfs: Dictionary = {}
) -> Array:
	var key := [to, free, tail_cell]
	var bfs: Dictionary = hold_bfs.get(key, {})
	if bfs.is_empty():
		var init_frontier: Array[Vector2i] = [tail_cell]
		bfs = {"visited": {tail_cell: true}, "frontier": init_frontier, "rings": []}
		hold_bfs[key] = bfs
	var spots: Array[Vector2i] = []
	var rings := {}
	var max_cells := maxi(need * 8, 48)
	var bfs_rings: Array = bfs["rings"]
	var ring_idx := 0
	var prev_visited := 1
	var dirs: Array[Vector2i] = []
	while spots.size() < need and prev_visited < max_cells:
		if ring_idx >= bfs_rings.size():
			var frontier: Array[Vector2i] = bfs["frontier"]
			if frontier.is_empty():
				break
			if dirs.is_empty():
				dirs = BuildGrid.SIDE_STEP + DIAGONAL_STEPS
			var visited: Dictionary = bfs["visited"]
			var next_ring: Array[Vector2i] = []
			for cur in frontier:
				for step: Vector2i in dirs:
					var near := cur + step
					if visited.has(near) or not grid.can_passenger_route(cur, near):
						continue
					visited[near] = true
					if _short_of(index, near, to, free):
						continue
					next_ring.append(near)
			bfs["frontier"] = next_ring
			bfs_rings.append({"cells": next_ring, "visited_after": visited.size()})
		var entry: Dictionary = bfs_rings[ring_idx]
		var ring_num := ring_idx + 1
		for near: Vector2i in entry["cells"]:
			if not taken.has(near):
				spots.append(near)
				rings[near] = ring_num
		prev_visited = int(entry["visited_after"])
		ring_idx += 1
	return [spots, rings]


static func _shut_cells(line: Array, to: int, free: int) -> Array[Vector2i]:
	var shut: Array[Vector2i] = []
	var seen := {}
	for i in mini(free, line.size()):
		var cell: Vector2i = line[i]
		if not seen.has(cell):
			seen[cell] = true
			shut.append(cell)
	if to >= 0 and to < line.size():
		var tail_cell: Vector2i = line[to]
		if not seen.has(tail_cell):
			shut.append(tail_cell)
	return shut


static func _assign_hold_spot(
	grid: BuildGrid,
	w: Passenger,
	index: Dictionary,
	to: int,
	free: int,
	spots: Array[Vector2i],
	rings: Dictionary,
	taken: Dictionary,
	shut: Array[Vector2i],
	hold_paths: Dictionary = {}
) -> void:
	var from := w.path[w.path_index + 1] if w.is_moving() else w.at
	var best_spot := Vector2i.ZERO
	var best_ring := 0
	var best_dist := 0
	var found := false
	for spot in spots:
		if taken.has(spot):
			continue
		var ring: int = rings[spot]
		if found and ring > best_ring:
			break
		var dist := (spot - from).length_squared()
		if not found or ring < best_ring or (ring == best_ring and dist < best_dist):
			found = true
			best_spot = spot
			best_ring = ring
			best_dist = dist
	if not found:
		if w.is_moving():
			var after := w.path_index + 2
			if after < w.path.size() and _short_of(index, w.path[after], to, free):
				_stop_after_step(w)
		return
	if from == best_spot:
		if w.is_moving():
			_stop_after_step(w)
		taken[best_spot] = true
		return
	if w.is_moving():
		return
	if (
		maxi(absi(best_spot.x - from.x), absi(best_spot.y - from.y)) == 1
		and grid.can_passenger_route(from, best_spot)
		and not _short_of(index, best_spot, to, free)
	):
		var direct: Array[Vector2i] = [from, best_spot]
		w.set_path(direct)
		taken[best_spot] = true
		return
	var hp_key := [from, best_spot, to, free]
	var on: Array[Vector2i]
	if hold_paths.has(hp_key):
		on = hold_paths[hp_key]
	else:
		on = grid.find_path_around(from, best_spot, shut)
		if on.is_empty():
			on = grid.find_path(from, best_spot)
		hold_paths[hp_key] = on
	if on.size() < 2 or _short_of(index, on[1], to, free):
		return
	var hop: Array[Vector2i] = [on[0], on[1]]
	w.set_path(hop)
	taken[best_spot] = true


## Whether `cell` is the tail cell or one a member holds (index below `free`).
static func _short_of(index: Dictionary, cell: Vector2i, to: int, free: int) -> bool:
	var at: int = index.get(cell, -1)
	return at >= 0 and (at < free or at == to)


## Turns walker `w` back on the step it is on, where it is: the same point,
## now walked from the cell ahead back to the one it came from, where it
## stops. A walker still on its cell just stays there.
static func turn_back(w: Passenger) -> void:
	if w.seg_mm == 0:
		w.clear_path()
		return
	var next := w.path[w.path_index + 1]
	var walked := Passenger.segment_mm(w.at, next) - w.seg_mm
	var turned: Array[Vector2i] = [next, w.at]
	w.at = next
	w.set_path(turned)
	w.seg_mm = walked


## Cuts walker `w`'s path at the end of the step it is on.
static func _stop_after_step(w: Passenger) -> void:
	var stop: Array[Vector2i] = []
	stop.assign(w.path.slice(0, w.path_index + 2))
	_keep_step(w, stop)


## Stops walker `w` on the cell it has just reached, keeping the cells it
## walked.
static func _stop_here(w: Passenger) -> void:
	var walked: Array[Vector2i] = []
	walked.assign(w.path.slice(0, w.path_index + 1))
	w.path = walked


## A walker that would end this tick exactly on the centre of a cell a queue
## member stands on, and walk on from it, is taken 1 mm further now, so it is
## never left standing on that centre between two ticks.
static func _pass_centres(
	queues: Dictionary, walkers: Array, lost: Dictionary, by_id: Dictionary
) -> void:
	var held := {}
	var found := false
	for w: Passenger in walkers:
		if lost.has(w.id) or not w.is_moving() or w.path_index + 2 >= w.path.size():
			continue
		var next := w.path[w.path_index + 1]
		if Passenger.segment_mm(w.at, next) - w.seg_mm != w.pace_mm():
			continue
		if not found:
			# The members' cells, found once a walker could end on one.
			found = true
			for queue: Dictionary in queues.values():
				for id: int in members(queue):
					if by_id.has(id):
						held[(by_id[id] as Passenger).at] = true
		if held.has(next):
			w.walk(1)


## Sends standing walker `w` off its cell of `line`: back to the cell it came
## from when that is off the line, else to the first neighbour off the line it
## may step to, straight ones first. It stays when there is none.
static func step_off(grid: BuildGrid, w: Passenger, line: Array, taken := {}) -> void:
	var cells: Array[Vector2i] = []
	if w.path_index >= 1:
		cells.append(w.path[w.path_index - 1])
	for step: Vector2i in BuildGrid.SIDE_STEP + DIAGONAL_STEPS:
		cells.append(w.at + step)
	var fallback := Vector2i(-1, -1)
	var has_fallback := false
	for cell in cells:
		if not line.has(cell) and grid.can_passenger_route(w.at, cell):
			if not taken.has(cell):
				var off: Array[Vector2i] = [w.at, cell]
				w.set_path(off)
				return
			if not has_fallback:
				fallback = cell
				has_fallback = true
	if has_fallback:
		var off: Array[Vector2i] = [w.at, fallback]
		w.set_path(off)


## Gives walker `w` the new `path`, which starts with the cells it walked, and
## keeps it where it is along its step.
static func _keep_step(w: Passenger, path: Array[Vector2i]) -> void:
	var index := w.path_index
	var walked := w.seg_mm
	w.path = path
	w.path_index = index
	w.seg_mm = walked


## approach() (_route()), or just [from] when it stands on line[index]
## already.
static func _approach_or_here(
	grid: BuildGrid, line: Array, from: Vector2i, index: int, paths: Dictionary
) -> Array[Vector2i]:
	if from == line[index]:
		var here: Array[Vector2i] = [from]
		return here
	return _route(grid, line, from, index, paths)
