class_name TerminalLayout
extends RefCounted
## What passengers use in a BuildGrid, derived from it after every edit:
## check-in desks and scanners with their queue lanes, scanner passages, gate
## seats and doors. Lanes are fixed and bounded: from a station's interaction
## cell (slot 0, where service happens) straight out along its front, up to
## LANE_SLOTS cells, stopping at a closed step, a cell another lane already
## took, another object's interaction cell or a staff spot (StaffSpots), which
## passengers may cross but never queue on. Stations claim cells in id order.
##
## Behind each lane a hold line runs on from the lane's last cell (decision
## full-queue-design-a-derived-hold-line-behind-each-lane-gives): each step
## straight on, else to the left, else to the right, onto a routable passenger
## cell that no lane or earlier hold line took, that is not reserved like a
## lane cell, not a door cell, a scanner passage or a seat front, not a gap
## one cell wide, and that crosses no door wall, up to HOLD_SLOTS cells. A step that would put the
## line beside its own earlier cells is refused, so a line ends where it would
## turn back along itself. A step onto a cell a walker could reach from the
## spawn entrance only over the line's own cells is refused too, so the
## line never walls off its own tail. Hold lines are found after every lane, stations in
## id order. A station's line (line_of()) is its lane then its hold line:
## queue member i (lane, then holding list) stands on line_of()[i].
##
## Every cell a passenger uses here passes the one eligibility rule,
## BuildGrid.is_passenger_cell(): walkable floor that walls close in. A lane
## head, a seat front, a passage cell or an exit door cell on floor that is
## not walled in is not in service.
##
## A security lane (SecurityLanes) is one station keyed by its arch: a whole
## lane's arch is listed in scanners with its passage, and the cells it keeps
## clear (SecurityLanes.kept_clear_cells()) stop other queues like a staff
## spot. An arch without a whole lane is in neither list, so is_usable() is
## false for it.
##
## On the airport site (`site`) an entrance or exit is in service only
## while it has a walk outside (SiteRoutes): an entrance to the road, an exit
## to the plane door at the live stand (`stand`, ApronStand). A door with none
## is listed in out_of_service, not refused, because building passes through
## such states (decision player-built-terminal-
## technical-design-site-plot-indoor-mask-passenger-eligibility, point 6).
##
## With gate desks (`by_gate`; decision gates-technical-design-gate-desks-
## link-to-north-exits-one-st, point 7) each gate's exit walks to its own
## gate's stand (exit_stands) and passengers leave only through the exit of
## their flight's gate (open_exits_for()); an exit no gate holds is out of
## service.

const LANE_SLOTS := 6
## At most this many hold cells behind a lane.
const HOLD_SLOTS := 12
## The longest walk off the line onto a cell already known to reach the
## ingress before a hold cell's reach check takes a grid search (_reached()).
const REACH_STEPS := 3
const NO_LINE: Array[Vector2i] = []

## The airport site whose open ground passengers walk outside, or null (in a
## Toon shell or a test grid), when no door needs a walk outside.
var site: SiteDefinition
## The live plane stand on a site (StandPlacement), set by ApronStand; empty
## means the starter stand (StandPlacement.starter_stand()).
var stand: Dictionary = {}
## Set by PassengerSim.set_gate_stands(): exits go by gate.
var by_gate := false
## With by_gate: exit door id -> the live stand of its gate, and exit door id
## -> that gate's letter.
var exit_stands: Dictionary = {}
var exit_gates: Dictionary = {}
## With by_gate: exit door id -> gate letter for Bus Gate exits (those that
## load a shuttle bus curb-side instead of walking onto a gate stand).
var bus_exits: Dictionary = {}
## With by_gate: gate letter -> its gate desk's object id (GateDesks.bindings,
## the saved links), set by PassengerSim.set_gate_stands().
var gate_desk_ids: Dictionary = {}
## With by_gate: gate letter -> the cells of its gate desk (GateReach), found on
## each rebuild; a gate whose desk is gone is absent.
var gate_desks: Dictionary = {}
var desks: Array[int] = []
var scanners: Array[int] = []
## Every entrance door, in id order. Staff come in through any of them: staff
## access is physical.
var entrances: Array[int] = []
## The entrances passengers may come in through, in id order: those whose cell
## is a passenger cell (walled in) and, on a site, that have a walk in from the
## road. Passengers spawn and arrive only here.
var passenger_entrances: Array[int] = []
var exits: Array[int] = []
## Placed airside_exit_door object ids (airside -> landside one-way doors).
var airside_exits: Array[int] = []
## On a site, door id -> its walk outside (SiteRoutes.door_cells()) for each
## entrance and exit that has one.
var outside_routes: Dictionary = {}
## On a site, the entrances and exits with no walk outside, in id order.
var out_of_service: Array[int] = []
## Station id -> lane cells, slot 0 first.
var lanes: Dictionary = {}
## Station id -> hold cells, the one nearest the lane first.
var holds: Dictionary = {}
## Scanner id -> BuildGrid.passage_cells(), empty when the passage is closed.
var passages: Dictionary = {}
## One entry per seat: {key, object_id, cell, front, facing}, in id order.
var seats: Array[Dictionary] = []
## The security lanes, recognised anew on every rebuild, so a caller holding
## the previous instance can compare the two (SecurityLanes.broken()).
var security_lanes := SecurityLanes.new()
## Station id -> lane cells then hold cells (line_of()).
var _lines: Dictionary = {}
## Where walkers come in for the hold lines' reach check (_reached()): the
## cell of the entrance passengers spawn at (passenger_entrances[0],
## PassengerLifecycle), found anew on every rebuild so the lines depend on the
## grid alone. NO_CELL (no check) with no entrance in service: passengers
## already inside may then find a tail they reach only over the line (the
## stated residual, board 6cfc0e16).
var _ingress := BuildObjectDef.NO_CELL


static func front_of(facing: int) -> Vector2i:
	return BuildObjectDef.rotate_offset(Vector2i(0, 1), facing)


## Outward seat-front step for `def_id` at `facing`: `seat_row` opens toward
## +Z at facing 0, while `bench_1a` (1x3) has its backrest on +X and opens -X.
static func seat_front_of(def_id: StringName, facing: int) -> Vector2i:
	if def_id == &"bench_1a":
		return BuildObjectDef.rotate_offset(Vector2i(-1, 0), facing)
	return front_of(facing)


func rebuild(grid: BuildGrid) -> void:
	desks.clear()
	scanners.clear()
	entrances.clear()
	passenger_entrances.clear()
	exits.clear()
	airside_exits.clear()
	outside_routes.clear()
	out_of_service.clear()
	lanes.clear()
	holds.clear()
	_lines.clear()
	passages.clear()
	seats.clear()
	gate_desks = GateReach.cells_of(grid, gate_desk_ids) if by_gate else {}
	security_lanes = SecurityLanes.new()
	security_lanes.rebuild(grid)
	var ids := grid.object_ids()
	ids.sort()
	_route_doors(grid, ids)
	var reserved := {}
	for id in ids:
		for spot in grid.interaction_cells(id):
			reserved[spot] = id
	for id in ids:
		var staff_spot := StaffSpots.spot_of(grid, id)
		if staff_spot != BuildObjectDef.NO_CELL and not reserved.has(staff_spot):
			reserved[staff_spot] = id
	for arch in security_lanes.complete_arches():
		for cell in SecurityLanes.kept_clear_cells(security_lanes.lane(arch)):
			if not reserved.has(cell):
				reserved[cell] = arch
	for id in ids:
		match StringName(grid.get_object(id)["def"]):
			&"checkin_desk":
				desks.append(id)
			&"security_scanner":
				scanners.append(id)
				passages[id] = _eligible_passage(grid, grid.passage_cells(id))
			&"security_arch":
				if security_lanes.is_complete(id):
					scanners.append(id)
					passages[id] = _eligible_passage(grid, security_lanes.lane(id)["passage"])
			&"entrance_door", BuildCatalog.DOUBLE_ENTRANCE_ID:
				entrances.append(id)
				var any_pass := false
				for dc in door_cells(grid, id):
					if grid.is_passenger_cell(dc):
						any_pass = true
						break
				if any_pass and _has_way_out(id):
					passenger_entrances.append(id)
			&"exit_door":
				exits.append(id)
			BuildCatalog.AIRSIDE_EXIT_ID:
				airside_exits.append(id)
			&"seat_row", &"bench_1a":
				_add_seats(grid, id)
	var taken := {}
	for id in ids:
		if desks.has(id) or scanners.has(id):
			lanes[id] = _lane(grid, id, reserved, taken)
	_ingress = BuildObjectDef.NO_CELL
	if not passenger_entrances.is_empty():
		_ingress = entry_cell(grid, passenger_entrances[0])
	_add_holds(grid, ids, reserved, taken)


## A station's line: its lane cells, then its hold cells. Empty for a station
## with no lane. Read only: the same array is handed to every caller.
func line_of(station: int) -> Array[Vector2i]:
	return _lines.get(station, NO_LINE)


## Whether passengers can be served at a station: it has a lane and, for a
## scanner, an open passage.
func is_usable(station: int) -> bool:
	if not lanes.has(station) or (lanes[station] as Array).is_empty():
		return false
	return not passages.has(station) or not (passages[station] as Array).is_empty()


func door_cell(grid: BuildGrid, door: int) -> Vector2i:
	var record := grid.get_object(door)
	return record["anchor"] if not record.is_empty() else BuildObjectDef.NO_CELL


func door_cells(grid: BuildGrid, door: int) -> Array[Vector2i]:
	var record := grid.get_object(door)
	if record.is_empty():
		return []
	var def := BuildCatalog.get_def(record["def"])
	if def == null:
		return [record["anchor"]]
	return def.footprint(record["anchor"], record["facing"])


## First passenger-routable cell of `door` that reaches an interior desk or
## interior floor; falls back to the first passenger cell or anchor.
func entry_cell(grid: BuildGrid, door: int) -> Vector2i:
	var cells := door_cells(grid, door)
	if cells.size() <= 1:
		return door_cell(grid, door)
	for dc in cells:
		if not grid.is_passenger_cell(dc):
			continue
		for desk in desks:
			var spot := grid.interaction_cell(desk)
			if (
				spot != BuildObjectDef.NO_CELL
				and (dc == spot or not grid.find_path(dc, spot).is_empty())
			):
				return dc
	var out := door_outward(grid, door)
	for dc in cells:
		if not grid.is_passenger_cell(dc):
			continue
		var front := dc - out
		if (
			grid.in_bounds(front)
			and grid.is_passenger_cell(front)
			and grid.can_passenger_route(dc, front)
		):
			return dc
	for dc in cells:
		if not grid.is_passenger_cell(dc):
			continue
		for side in 4:
			var nb := dc + BuildGrid.SIDE_STEP[side]
			if (
				not cells.has(nb)
				and grid.in_bounds(nb)
				and grid.is_passenger_cell(nb)
				and grid.can_passenger_route(dc, nb)
			):
				return dc
	for dc in cells:
		if grid.is_passenger_cell(dc):
			return dc
	return door_cell(grid, door)


func door_center(grid: BuildGrid, door: int) -> Vector3:
	var cells := door_cells(grid, door)
	if cells.is_empty():
		return Vector3.ZERO
	var total := Vector3.ZERO
	for c in cells:
		total += grid.cell_to_world(c)
	return total / float(cells.size())


## The grid step out of the terminal through a door: its back side.
func door_outward(grid: BuildGrid, door: int) -> Vector2i:
	return -front_of(grid.get_object(door)["facing"])


## Whether exit `door` stands on a walled-in passenger cell with an open outward
## boundary, regardless of whether a gate desk links it on a site.
func is_exit_physically_open(grid: BuildGrid, door: int) -> bool:
	var cell := door_cell(grid, door)
	if cell == BuildObjectDef.NO_CELL or not grid.is_passenger_cell(cell):
		return false
	var out := door_outward(grid, door)
	if grid.has_wall(cell, BuildGrid.SIDE_STEP.find(out)):
		return false
	var beyond := cell + out
	return not grid.in_bounds(beyond) or grid.floor_at(beyond) == BuildGrid.FLOOR_NONE


func physical_exits(grid: BuildGrid) -> Array[int]:
	var open: Array[int] = []
	for door in exits:
		if is_exit_physically_open(grid, door):
			open.append(door)
	return open


## An exit is open when its cell is a passenger cell (walled in) and nothing
## closes its outward edge: no wall on it, and no floor beyond it (the door
## must stand on the terminal's boundary). On a site it also needs its walk
## out to the plane.
func is_exit_open(grid: BuildGrid, door: int) -> bool:
	return _has_way_out(door) and is_exit_physically_open(grid, door)


func open_exits(grid: BuildGrid) -> Array[int]:
	var open: Array[int] = []
	for door in exits:
		if is_exit_open(grid, door):
			open.append(door)
	return open


## Whether airside_exit_door `door` is indoor on both sides and unobstructed.
func is_airside_exit_open(grid: BuildGrid, door: int) -> bool:
	var cell := door_cell(grid, door)
	if cell == BuildObjectDef.NO_CELL or not grid.is_passenger_cell(cell):
		return false
	var out := door_outward(grid, door)
	if grid.has_wall(cell, BuildGrid.SIDE_STEP.find(out)):
		return false
	var beyond := cell + out
	return grid.in_bounds(beyond) and grid.is_passenger_cell(beyond)


## The open exits a passenger of a flight at gate `gate` may leave by: with
## by_gate the open exit of that gate, if any; otherwise every open exit.
func open_exits_for(grid: BuildGrid, gate: String) -> Array[int]:
	var open := open_exits(grid)
	if not by_gate:
		return open
	return open.filter(func(door: int) -> bool: return exit_gates.get(door, "") == gate)


## The stand exits walk to on a site: `stand`, or the starter stand.
func live_stand(grid: BuildGrid) -> Dictionary:
	return stand if not stand.is_empty() else StandPlacement.starter_stand(grid, site)


## The stand exit `door` walks to: with by_gate its gate's ({} for an exit no
## gate holds), otherwise live_stand().
func stand_of(grid: BuildGrid, door: int) -> Dictionary:
	if by_gate:
		return exit_stands.get(door, {})
	return live_stand(grid)


## Whether door `door` has the walk outside a site asks for.
func _has_way_out(door: int) -> bool:
	return site == null or outside_routes.has(door)


## Finds each entrance's walk in from the road and each exit's walk out to the
## plane over the site's open ground; a door with none is out of service.
func _route_doors(grid: BuildGrid, ids: Array[int]) -> void:
	if site == null:
		return
	var fields := {}
	for id in ids:
		var record := grid.get_object(id)
		var def := StringName(record["def"])
		var is_entrance := BuildCatalog.is_entrance_door(def)
		if not is_entrance and def != &"exit_door":
			continue
		var edge := SiteDefinition.ROAD_STEP
		var key: Variant = edge
		if not is_entrance and bus_exits.has(id):
			var out_step := DoorPlacement.back_step(record["facing"])
			var step_cell: Vector2i = record["anchor"] + out_step
			if not grid.in_bounds(step_cell) or grid.floor_at(step_cell) == BuildGrid.FLOOR_NONE:
				outside_routes[id] = [step_cell if grid.in_bounds(step_cell) else record["anchor"]]
			else:
				out_of_service.append(id)
			continue
		if is_entrance:
			if not fields.has(key):
				var road := SiteRoutes.edge_cells(grid, site, edge)
				fields[key] = SiteRoutes.distances(grid, site, road)
		else:
			var to_stand := stand_of(grid, id)
			if to_stand.is_empty():
				out_of_service.append(id)
				continue
			# A door on the grid's edge walks out over the edge its stand faces.
			edge = StandPlacement.out_step(to_stand)
			key = StandPlacement.door_point(to_stand)
			if not fields.has(key):
				fields[key] = StandPlacement.to_door(grid, site, to_stand)
		var out := DoorPlacement.back_step(record["facing"])
		var cells: Array[Vector2i] = []
		for dc in door_cells(grid, id):
			cells = SiteRoutes.door_cells(grid, site, dc, out, edge, fields[key])
			if not cells.is_empty():
				break
		if cells.is_empty():
			out_of_service.append(id)
		else:
			outside_routes[id] = cells


func seat_index(key: String) -> int:
	for i in seats.size():
		if seats[i]["key"] == key:
			return i
	return -1


func _lane(
	grid: BuildGrid, station: int, reserved: Dictionary, taken: Dictionary
) -> Array[Vector2i]:
	var lane: Array[Vector2i] = []
	var cell := grid.interaction_cell(station)
	if cell == BuildObjectDef.NO_CELL or taken.has(cell) or not grid.is_passenger_cell(cell):
		return lane
	var front := front_of(grid.get_object(station)["facing"])
	lane.append(cell)
	taken[cell] = true
	while lane.size() < LANE_SLOTS:
		var next := cell + front
		if not grid.in_bounds(next) or taken.has(next) or reserved.has(next):
			break
		if not grid.can_passenger_route(cell, next):
			break
		lane.append(next)
		taken[next] = true
		cell = next
	return lane


## Finds every station's hold line, in id order, after the lanes: off the
## `reserved` cells, the door cells, the scanner passages and the seat
## fronts, and off every cell `taken` (lanes, earlier hold lines).
func _add_holds(grid: BuildGrid, ids: Array[int], reserved: Dictionary, taken: Dictionary) -> void:
	var blocked := reserved.duplicate()
	for door in entrances + exits:
		for c in door_cells(grid, door):
			blocked[c] = true
	for cells: Array in passages.values():
		for cell: Vector2i in cells:
			blocked[cell] = true
	for seat in seats:
		blocked[seat["front"]] = true
	for id in ids:
		if not lanes.has(id):
			continue
		var hold := _hold(grid, id, blocked, taken)
		holds[id] = hold
		var line: Array[Vector2i] = []
		line.assign(lanes[id])
		line.append_array(hold)
		_lines[id] = line


## The hold line behind `station`'s lane: from its last cell, each step
## straight on, else to the left, else to the right, onto a cell _may_hold()
## and _reached() accept, until none does or it holds HOLD_SLOTS cells.
func _hold(
	grid: BuildGrid, station: int, blocked: Dictionary, taken: Dictionary
) -> Array[Vector2i]:
	var hold: Array[Vector2i] = []
	var lane: Array = lanes[station]
	if lane.is_empty():
		return hold
	var own := {}
	for cell: Vector2i in lane:
		own[cell] = true
	var heading := front_of(grid.get_object(station)["facing"])
	var cell: Vector2i = lane.back()
	var reach := {}
	while hold.size() < HOLD_SLOTS:
		var turned := false
		for way: Vector2i in [
			heading, Vector2i(heading.y, -heading.x), Vector2i(-heading.y, heading.x)
		]:
			var next := cell + way
			if not _may_hold(grid, cell, next, blocked.has(next) or taken.has(next), own):
				continue
			var known := reach.has(next)
			if _reached(grid, next, own, reach):
				_cut(reach, next, known)
				hold.append(next)
				taken[next] = true
				own[next] = true
				cell = next
				heading = way
				turned = true
				break
		if not turned:
			break
	return hold


## Whether a hold line on `from` may step on to `to`: free (not `in_use`), a
## passenger cell, a routable step through no door wall, and beside none of
## the line's own cells (`own`) but `from`, so it never runs back along
## itself across the floor around it.
static func _may_hold(
	grid: BuildGrid, from: Vector2i, to: Vector2i, in_use: bool, own: Dictionary
) -> bool:
	if in_use or not grid.in_bounds(to) or not grid.is_passenger_cell(to):
		return false
	if not grid.can_passenger_route(from, to):
		return false
	if grid.wall_kind(from, BuildGrid.SIDE_STEP.find(to - from)) == BuildGrid.WallKind.DOOR:
		return false
	# A gap one cell wide (closed on both flanks of the step) is a way through:
	# queuing in it would close it, and a walker there carries its bags in
	# front (SecurityLooks.carry_front()).
	var side := Vector2i(to.y - from.y, from.x - to.x)
	if not grid.can_passenger_route(to, to + side) and not grid.can_passenger_route(to, to - side):
		return false
	for step in BuildGrid.SIDE_STEP:
		if to + step != from and own.has(to + step):
			return false
	return true


## Whether a walker can come in to `cell` from `_ingress` without stepping on
## the line's own cells (`own`); true when there is no ingress. A hold cell
## reached only over the line sits in a pocket the line walls off: a walker
## heading for it as the tail would have to walk through the members ahead of
## it (board 6cfc0e16). Each hold cell passing this keeps every tail reachable
## past the members' block, line[0..free-1] (StationQueue.set_off()).
## `reach` is one line's tree of cells known to reach the ingress off the
## line: cell -> the next cell of its walk there, the ingress -> itself. A
## walk of up to REACH_STEPS steps onto a cell of it answers most asks; the
## rest take one grid search from `cell`, which ends early inside a pocket,
## and its path joins the tree.
func _reached(grid: BuildGrid, cell: Vector2i, own: Dictionary, reach: Dictionary) -> bool:
	if _ingress == BuildObjectDef.NO_CELL or reach.has(cell):
		return true
	var back := {cell: cell}
	var ring: Array[Vector2i] = [cell]
	for _depth in REACH_STEPS:
		var outer: Array[Vector2i] = []
		for at in ring:
			for step in BuildGrid.SIDE_STEP:
				var to := at + step
				if back.has(to) or own.has(to) or not grid.can_passenger_route(at, to):
					continue
				if reach.has(to):
					var hop := at
					var onto := to
					while hop != cell:
						reach[hop] = onto
						onto = hop
						hop = back[hop]
					reach[cell] = onto
					return true
				back[to] = at
				outer.append(to)
		ring = outer
	var path := grid.find_path_around(cell, _ingress, own.keys())
	if path.is_empty():
		return false
	for i in range(path.size() - 1):
		reach[path[i]] = path[i + 1]
	reach[_ingress] = _ingress
	return true


## Takes `cell`, now a cell of the line, out of `reach` (_reached()) with
## every cell whose walk passed over it. A cell that was not in the tree
## before it was asked for (`known` false) is a leaf: nothing walks over it.
static func _cut(reach: Dictionary, cell: Vector2i, known: bool) -> void:
	reach.erase(cell)
	if not known:
		return
	var fine := {}
	for key: Vector2i in reach.keys():
		var walk: Array[Vector2i] = []
		var at := key
		var ok := true
		while true:
			if fine.has(at):
				ok = fine[at]
				break
			if not reach.has(at):
				ok = false
				break
			walk.append(at)
			if reach[at] == at:
				break
			at = reach[at]
		for c in walk:
			fine[c] = ok
	for c: Vector2i in fine:
		if not fine[c]:
			reach.erase(c)


## `cells`, or empty (a closed passage) when any of them is not a passenger
## cell.
static func _eligible_passage(grid: BuildGrid, cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for cell: Vector2i in cells:
		if not grid.is_passenger_cell(cell):
			out.clear()
			return out
		out.append(cell)
	return out


func _add_seats(grid: BuildGrid, id: int) -> void:
	var record := grid.get_object(id)
	var def_id := StringName(record["def"])
	var def := BuildCatalog.get_def(def_id)
	var facing: int = record["facing"]
	var cells := def.footprint(record["anchor"], facing)
	var front_step := seat_front_of(def_id, facing)
	for i in cells.size():
		if not GateChairs.has_chair(def_id, i):
			continue
		var front := cells[i] + front_step
		if grid.is_passenger_cell(front):
			seats.append(
				{
					"key": "%d:%d" % [id, i],
					"object_id": id,
					"cell": cells[i],
					"front": front,
					"facing": facing
				}
			)
