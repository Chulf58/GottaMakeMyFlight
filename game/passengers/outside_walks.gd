class_name OutsideWalks
extends RefCounted
## PassengerSim's walks outside the terminal: in from the road to an entrance
## (stage SPAWNED) and out from an exit to the plane (APRON). On the airport
## site (PassengerSim.site) they are SiteRoutes' walks over open ground, kept
## valid as the player builds (decision player-built-terminal-
## technical-design-site-plot-indoor-mask-passenger-eligibility, point 6).
##
## After every graph change (revalidate()) each walker outside, except one
## boarding through the docked jet bridge (docks_at()), checks the
## walk it has left: every grid cell on it must still be open ground, with no
## wall across it, and a road walker's entrance must still be one passengers
## may use. A walker whose walk fails takes a new one from where it stands: a
## road walker to the entrance passengers may use with the shortest walk
## (ties to the lower id), an apron walker to the plane. With none it stops
## where it stands, stuck with NO_ROUTE ("I can't get there"), its walk kept,
## until a later change gives it a walk again. A new walk keeps the walk so
## far, so how far the walker has gone (apron_mm), and with it its place in
## the boarding files, carries on.
##
## Not guaranteed: a walker stopped on the apron holds up the walkers behind
## it in its apron file (BoardingFiles), and a new walk is only looked for
## when the grid changes, never because a shorter one opened up.

## Spacing of the points a walk left is checked at, in metres.
const CHECK_STEP_M := 0.25
## How near the door cell's outer edge must lie to the stand's exit sill for
## the stand's jet bridge to stand on that exit, in metres.
const SAME_POINT_M := 0.01
## Longitudinal same-direction following spacing for free-walking passengers
## outside BoardingFiles / EntranceLine / station queues, in millimetres.
const FOLLOW_GAP_MM := 900
const FOLLOW_ROLLER_GAP_MM := 1400
const DEPLANE_FOLLOW_GAP_MM := 600
const FOLLOW_LATERAL_M := 0.55
const FOLLOW_DIR_DOT := 0.55

## How many distance fields revalidate() has searched since the game started
## (one per entrance, and one to the plane, per call at most). A count only
## the tests read, to show a field is shared by every walker in a call.
static var fields_searched := 0

static var _follow_cache_sim_id := 0
static var _follow_cache_tick := -1
static var _follow_cache_count := -1
static var _follow_cache_head := 0
static var _follow_buckets := {}


## The walk in from the road to entrance `entrance`, or empty when there is
## none.
static func arrival(sim: PassengerSim, entrance: int) -> Array[Vector3]:
	if sim.site == null or not sim.layout.outside_routes.has(entrance):
		return [] as Array[Vector3]
	var walk := SiteRoutes.arrival(sim.grid, sim.site, sim.layout.outside_routes[entrance])
	if walk.size() >= 2 and sim.layout.door_cells(sim.grid, entrance).size() > 1:
		var centre := sim.layout.door_center(sim.grid, entrance)
		var out := sim.layout.door_outward(sim.grid, entrance)
		walk[walk.size() - 2] = centre + Vector3(out.x, 0.0, out.y) * 0.5
		walk[walk.size() - 1] = centre
	return walk


## The reversed walk out from entrance `entrance` to the road, or empty when
## there is none.
static func departure_to_road(sim: PassengerSim, entrance: int) -> Array[Vector3]:
	var walk := arrival(sim, entrance)
	if walk.is_empty():
		return walk
	walk.reverse()
	return walk


## The walk from an outdoor or door world position `here` back out to the road
## edge on the site, or empty when there is no route or no site.
static func to_road_from(sim: PassengerSim, here: Vector3) -> Array[Vector3]:
	if sim.site == null:
		return [] as Array[Vector3]
	var grid := sim.grid
	var site := sim.site
	var start := grid.world_to_cell(here)
	if not grid.in_bounds(start) and here.z >= site.grid_origin.z + grid.size.y - 0.5:
		var road_pt := Vector3(here.x, site.road_height, site.road_z)
		if here.distance_to(road_pt) < 0.05:
			return [here] as Array[Vector3]
		return [here, road_pt] as Array[Vector3]
	var door := _entrance_at(sim, start)
	if door != 0 and sim.layout.outside_routes.has(door):
		var walk := departure_to_road(sim, door)
		if not walk.is_empty():
			walk[0] = here
		return walk
	var seeds := SiteRoutes.edge_cells(grid, site, SiteDefinition.ROAD_STEP)
	if seeds.is_empty():
		return [] as Array[Vector3]
	var dist := SiteRoutes.distances(grid, site, seeds)
	var cells := _cells_from(sim, here, dist)
	if cells.is_empty():
		return [] as Array[Vector3]
	var walk: Array[Vector3] = [here]
	for cell in SiteRoutes.corners(cells):
		walk.append(SiteRoutes.ground(grid, site, cell))
	var at_edge := SiteRoutes.ground(grid, site, cells[cells.size() - 1])
	walk.append(Vector3(at_edge.x, site.road_height, site.road_z))
	return walk


## The walk from an outdoor or door world position `here` along the terminal
## sidewalk (PassengerArrivals.SIDEWALK_Z, ground_height) to the nearest map
## edge (x = +-128 m), never stepping south into the street (road_z).
static func to_sidewalk_edge(sim: PassengerSim, here: Vector3) -> Array[Vector3]:
	if sim.site == null:
		return [] as Array[Vector3]
	var grid := sim.grid
	var site := sim.site
	var sw_y := site.ground_height
	var sw_z := PassengerArrivals.SIDEWALK_Z
	var min_x := site.grid_origin.x
	var max_x := site.grid_origin.x + float(site.grid_size.x)
	var edge_x := min_x if absf(here.x - min_x) <= absf(max_x - here.x) else max_x
	var start := grid.world_to_cell(here)
	if not grid.in_bounds(start) and here.z >= site.grid_origin.z + grid.size.y - 0.5:
		var walk: Array[Vector3] = [here]
		_append_sidewalk_run(walk, here.x, edge_x, sw_y, sw_z)
		return walk
	var walk: Array[Vector3] = []
	var door := _entrance_at(sim, start)
	if door != 0 and sim.layout.outside_routes.has(door):
		walk = departure_to_road(sim, door)
		if not walk.is_empty():
			walk[0] = here
	else:
		var seeds := SiteRoutes.edge_cells(grid, site, SiteDefinition.ROAD_STEP)
		if seeds.is_empty():
			return [] as Array[Vector3]
		var dist := SiteRoutes.distances(grid, site, seeds)
		var cells := _cells_from(sim, here, dist)
		if cells.is_empty():
			return [] as Array[Vector3]
		walk = [here]
		for cell in SiteRoutes.corners(cells):
			walk.append(SiteRoutes.ground(grid, site, cell))
	if walk.is_empty():
		return walk
	if walk.size() >= 2 and absf(walk[walk.size() - 1].z - site.road_z) < 0.05:
		walk.pop_back()
	var tail := walk[walk.size() - 1]
	var exit_x := min_x if absf(tail.x - min_x) <= absf(max_x - tail.x) else max_x
	_append_sidewalk_run(walk, tail.x, exit_x, sw_y, sw_z)
	return walk


static func _append_sidewalk_run(
	walk: Array[Vector3], from_x: float, exit_x: float, sw_y: float, sw_z: float
) -> void:
	const SIGNPOST_WEST_X := 13.3
	const SIGNPOST_EAST_X := 14.8
	const SIGNPOST_DETOUR_Z := -59.35
	var sw_join := Vector3(from_x, sw_y, sw_z)
	if walk[walk.size() - 1].distance_to(sw_join) >= 0.05:
		walk.append(sw_join)
	var lo_x := minf(from_x, exit_x)
	var hi_x := maxf(from_x, exit_x)
	if lo_x < SIGNPOST_EAST_X and hi_x > SIGNPOST_WEST_X:
		var enter_x := clampf(SIGNPOST_WEST_X if from_x < exit_x else SIGNPOST_EAST_X, lo_x, hi_x)
		var leave_x := clampf(SIGNPOST_EAST_X if from_x < exit_x else SIGNPOST_WEST_X, lo_x, hi_x)
		for pt: Vector3 in [
			Vector3(enter_x, sw_y, sw_z),
			Vector3(enter_x, sw_y, SIGNPOST_DETOUR_Z),
			Vector3(leave_x, sw_y, SIGNPOST_DETOUR_Z),
			Vector3(leave_x, sw_y, sw_z),
		]:
			if walk[walk.size() - 1].distance_to(pt) >= 0.05:
				walk.append(pt)
	var sw_edge := Vector3(exit_x, sw_y, sw_z)
	if walk[walk.size() - 1].distance_to(sw_edge) >= 0.05:
		walk.append(sw_edge)


## The walk from exit `exit_door`'s cell to the door of a plane drawn with
## `model` ("" for the stand's door), or empty when there is none. On a site
## it is chosen whole here (decision bridge-boarding-sim-route-chosen-at-
## departure-from-the-fligh): through the jet bridge when the stand's bridge
## stands on this exit and `model` docks and is in reach (the door cell's
## centre, then JetBridgePose's walk from the exit sill up the stair and
## through the cab to the plane door); out of the bridge's apron door for a
## model that does not dock (planes 03 and 04) while that walk crosses only open
## ground; otherwise over the open cells to the stand (SiteRoutes). With no
## site (a test grid): the cell's centre, its outer edge, a metre beyond, then
## PassengerSim.apron_waypoints, whatever the model.
static func departure(sim: PassengerSim, exit_door: int, model := "") -> Array[Vector3]:
	if sim.site == null:
		return _default_departure(sim, exit_door)
	if not sim.layout.outside_routes.has(exit_door) or sim.layout.bus_exits.has(exit_door):
		return [] as Array[Vector3]
	var bridge := _bridge_walk(sim, exit_door, model)
	if not bridge.is_empty():
		return bridge
	return SiteRoutes.departure(
		sim.grid,
		sim.site,
		sim.layout.outside_routes[exit_door],
		sim.layout.stand_of(sim.grid, exit_door),
		model
	)


## Whether a walker of a plane drawn with `model` leaving by exit `exit_door`
## boards through the docked jet bridge: on a site, the stand's bridge stands
## on this exit and reaches the model's door (JetBridgePose.reaches()). It
## depends only on the model and the stand, which moves only between
## turnarounds, so it cannot change while the walker is out, and nothing about
## it is saved.
static func docks_at(sim: PassengerSim, exit_door: int, model: String) -> bool:
	var stand := _bridge_stand(sim, exit_door)
	if stand.is_empty():
		return false
	return JetBridgePose.reaches(stand, model, JetBridgePose.ground_y(stand))


## Whether a road walker at the end of its walk may come in through the
## entrance on its cell (p.at): the cell is a passenger cell and, on a site,
## the entrance is one passengers may use.
static func may_enter(sim: PassengerSim, p: Passenger) -> bool:
	if sim.site == null:
		return sim.grid.is_passenger_cell(p.at)
	return sim.layout.passenger_entrances.has(_entrance_at(sim, p.at))


## Checks every walker outside after a graph change (see the class notes).
## Does nothing without a site. Each distance field it searches (to the plane,
## to each entrance) is worked out once per call, however many walkers use it.
static func revalidate(sim: PassengerSim) -> void:
	if sim.site == null:
		return
	# Plane door point -> its distance field; one per stand with gate desks.
	var to_planes := {}
	var to_doors := {}
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p.stage == Passenger.Stage.SPAWNED:
			_check_arrival(sim, p, to_doors)
		elif p.stage == Passenger.Stage.MISSED:
			_check_missed_outside(sim, p)
		elif p.stage == Passenger.Stage.TO_ROAD_EXIT and p.walking_outside():
			if p.apron.size() > 1 and not _clear_ahead(sim, p, p.at):
				var walk := to_sidewalk_edge(sim, p.apron_position())
				if walk.size() > 1:
					p.apron = walk
					p.apron_mm = 0
				else:
					PassengerArrivals.finish(sim, p)
		elif (
			(
				p.stage
				in [
					Passenger.Stage.TO_PARKED_CAR,
					Passenger.Stage.TO_CURB_PICKUP,
					Passenger.Stage.TO_BUS_PICKUP,
				]
			)
			and p.walking_outside()
		):
			if p.apron.size() > 1 and not _clear_ahead(sim, p, p.at):
				var walk := to_sidewalk_edge(sim, p.apron_position())
				if walk.size() > 1:
					PassengerArrivals.release_pickup_and_exit_to_road(sim, p, walk)
				else:
					PassengerArrivals.finish(sim, p)
		elif p.stage == Passenger.Stage.APRON:
			var model := PlaneClasses.flight_model(sim.flights, p.flight_id)
			# A walker boarding through the docked jet bridge is off the open
			# ground: its walk, chosen at departure, is never rerouted.
			if sim.layout.bus_exits.has(p.exit_object) or docks_at(sim, p.exit_object, model):
				continue
			var door := sim.layout.door_cell(sim.grid, p.exit_object)
			if _clear_ahead(sim, p, door):
				_walk_on(p)
				continue
			var stand := sim.layout.stand_of(sim.grid, p.exit_object)
			if stand.is_empty():
				p.stuck = Passenger.Stuck.NO_ROUTE
				continue
			var key := StandPlacement.door_point(stand)
			if not to_planes.has(key):
				to_planes[key] = StandPlacement.to_door(sim.grid, sim.site, stand)
				fields_searched += 1
			var cells := _cells_from(sim, p.apron_position(), to_planes[key])
			if cells.is_empty():
				p.stuck = Passenger.Stuck.NO_ROUTE
				continue
			var walk: Array[Vector3] = [p.apron_position()]
			var tail := SiteRoutes.to_plane(sim.grid, sim.site, cells, stand, model)
			# It walks on to where its walk ended, its apron file's plane door:
			# beside the plane, or out on the ground by plane 03 or 04's door.
			tail[tail.size() - 1] = p.apron.back()
			walk.append_array(tail)
			_take(p, walk)
			sim.files.reroute(sim, p)


## A road walker keeps its walk while its entrance is in use and the walk is
## clear, and otherwise takes the shortest walk to an entrance in use.
## `to_doors` keeps each entrance's distance field (entrance id -> field).
static func _check_missed_outside(sim: PassengerSim, p: Passenger) -> void:
	if p.missed_phase == Passenger.MissedPhase.TO_ROAD:
		if p.apron.size() <= 1 or _clear_ahead(sim, p, p.at):
			return
		var walk := to_road_from(sim, p.apron_position())
		if walk.size() > 1:
			p.apron = walk
			p.apron_mm = 0
		elif walk.size() == 1:
			p.apron = []
			p.apron_mm = 0
			p.missed_phase = Passenger.MissedPhase.DONE
		else:
			p.apron = [p.apron_position()] as Array[Vector3]
			p.apron_mm = 0
			p.missed_phase = Passenger.MissedPhase.STUCK_WAIT
			p.stage_tick = sim.tick
	elif p.missed_phase == Passenger.MissedPhase.APRON_RETURN:
		var model := PlaneClasses.flight_model(sim.flights, p.flight_id)
		if sim.layout.bus_exits.has(p.exit_object) or docks_at(sim, p.exit_object, model):
			return
		if not _clear_ahead(sim, p, p.at):
			p.apron = [p.apron_position()] as Array[Vector3]
			p.apron_mm = 0
			p.missed_phase = Passenger.MissedPhase.STUCK_WAIT
			p.stage_tick = sim.tick


static func _check_arrival(sim: PassengerSim, p: Passenger, to_doors: Dictionary) -> void:
	var entrance := _entrance_at(sim, p.at)
	if sim.layout.passenger_entrances.has(entrance) and _clear_ahead(sim, p, p.at):
		_walk_on(p)
		return
	var best: Array[Vector3] = []
	var best_mm := 0
	var best_door := 0
	for door in sim.layout.passenger_entrances:
		var walk := _walk_to(sim, p, door, to_doors)
		if walk.is_empty():
			continue
		var mm := _length_mm(walk)
		if best.is_empty() or mm < best_mm:
			best = walk
			best_mm = mm
			best_door = door
	if best.is_empty():
		p.stuck = Passenger.Stuck.NO_ROUTE
		return
	_take(p, best)
	p.at = sim.layout.entry_cell(sim.grid, best_door)


## The walk from where `p` stands to entrance `door`, or empty. Off the grid
## (on the road) it walks back to the road point and in along the entrance's
## walk; on the grid over open ground to the cell beyond the door, down the
## door's field in `to_doors`, searched on first use.
static func _walk_to(
	sim: PassengerSim, p: Passenger, door: int, to_doors: Dictionary
) -> Array[Vector3]:
	var grid := sim.grid
	var here := p.apron_position()
	var route: Array[Vector2i] = sim.layout.outside_routes[door]
	var walk: Array[Vector3] = [here]
	if not grid.in_bounds(grid.world_to_cell(here)):
		walk.append_array(SiteRoutes.arrival(grid, sim.site, route))
		return walk
	if not to_doors.has(door):
		var seeds: Array[Vector2i] = []
		if route.size() > 1:
			seeds.append(route[1])
		else:
			# The door stands on the road edge: out to the road first.
			seeds = SiteRoutes.edge_cells(grid, sim.site, SiteDefinition.ROAD_STEP)
		to_doors[door] = SiteRoutes.distances(grid, sim.site, seeds)
		fields_searched += 1
	var cells := _cells_from(sim, here, to_doors[door])
	if cells.is_empty():
		return [] as Array[Vector3]
	for cell in SiteRoutes.corners(cells):
		walk.append(SiteRoutes.ground(grid, sim.site, cell))
	if route.size() == 1:
		# Along the road edge, off the grid, to the door.
		var step := SiteDefinition.ROAD_STEP
		walk.append(walk.back() + Vector3(step.x, 0.0, step.y) * 0.5)
	var centre := sim.layout.door_center(grid, door)
	var out := DoorPlacement.back_step(grid.get_object(door)["facing"])
	walk.append(centre + Vector3(out.x, 0.0, out.y) * 0.5)
	walk.append(centre)
	return walk


## The open cells from the cell under `here` down `dist` to a seed, without
## that cell when the walk goes on from it (the walker is in it already, so
## it does not step back to its centre); from a neighbour when that cell is
## not open ground (new floor under the walker, or the door cell it stands
## in). Empty when there is no way.
static func _cells_from(
	sim: PassengerSim, here: Vector3, dist: PackedInt32Array
) -> Array[Vector2i]:
	var grid := sim.grid
	var start := grid.world_to_cell(here)
	var cells := SiteRoutes.descend(grid, dist, start)
	if cells.size() > 1:
		return cells.slice(1)
	if not cells.is_empty() or not grid.in_bounds(start):
		return cells
	var best: Array[Vector2i] = []
	for side in 4:
		var next := start + BuildGrid.SIDE_STEP[side]
		if not grid.in_bounds(next) or grid.has_wall(start, side):
			continue
		var tail := SiteRoutes.descend(grid, dist, next, BuildGrid.SIDE_STEP[side])
		if not tail.is_empty() and (best.is_empty() or tail.size() < best.size()):
			best = tail
	return best


## Whether every grid cell on the walk `p` has left, apart from `door`, is
## open ground, with no wall across a step between two of them.
static func _clear_ahead(sim: PassengerSim, p: Passenger, door: Vector2i) -> bool:
	var grid := sim.grid
	var left := p.apron_mm
	var last := Passenger.NO_CELL
	for i in range(1, p.apron.size()):
		var length := p.apron_segment_mm(i)
		if left >= length and i < p.apron.size() - 1:
			left -= length
			continue
		var from := p.apron[i - 1]
		var to := p.apron[i]
		var count := maxi(1, ceili((length - left) / (CHECK_STEP_M * 1000.0)))
		for k in count + 1:
			var mm := left + (length - left) * k / float(count)
			var cell := grid.world_to_cell(from.lerp(to, mm / float(maxi(length, 1))))
			if not _may_cross(sim, last, cell, door):
				return false
			last = cell
		left = 0
	return true


## Whether a walk may go from cell `from` on to `to`.
static func _may_cross(sim: PassengerSim, from: Vector2i, to: Vector2i, door: Vector2i) -> bool:
	var grid := sim.grid
	if from == to or not grid.in_bounds(to):
		return true
	if to != door and not _is_door_twin(sim, door, to):
		if not SiteRoutes.is_open_ground(grid, sim.site, to):
			return false
	var step := from - to
	if absi(step.x) + absi(step.y) == 1:
		return not grid.has_wall(to, BuildGrid.SIDE_STEP.find(step))
	return true


## Replaces the walk `p` has left with `walk`, which starts where it stands:
## its walk so far is kept, so apron_mm carries on.
static func _take(p: Passenger, walk: Array[Vector3]) -> void:
	var kept: Array[Vector3] = []
	var left := p.apron_mm
	if not p.apron.is_empty():
		kept.append(p.apron[0])
	for i in range(1, p.apron.size()):
		var length := p.apron_segment_mm(i)
		if left <= length:
			break
		kept.append(p.apron[i])
		left -= length
	kept.append_array(walk)
	p.apron = kept
	p.apron_mm = _length_mm(kept.slice(0, kept.size() - walk.size() + 1))
	_walk_on(p)


## A walker with a walk again is no longer stuck.
static func _walk_on(p: Passenger) -> void:
	if p.stuck == Passenger.Stuck.NO_ROUTE:
		p.stuck = Passenger.Stuck.NONE


static func _length_mm(points: Array) -> int:
	var walk := Passenger.new()
	walk.apron.assign(points)
	return walk.apron_total_mm()


static func _is_door_twin(sim: PassengerSim, door_cell: Vector2i, cell: Vector2i) -> bool:
	var id := _entrance_at(sim, door_cell)
	if id == 0:
		return false
	return sim.layout.door_cells(sim.grid, id).has(cell)


## The entrance door standing on `cell`, or 0.
static func _entrance_at(sim: PassengerSim, cell: Vector2i) -> int:
	for door in sim.layout.entrances:
		if sim.layout.door_cells(sim.grid, door).has(cell):
			return door
	return 0


## The stand of exit `exit_door` when its jet bridge stands on that exit (the
## bridge's root, the exit sill, on the door cell's outer edge), else {}.
static func _bridge_stand(sim: PassengerSim, exit_door: int) -> Dictionary:
	if sim.site == null:
		return {}
	var stand := sim.layout.stand_of(sim.grid, exit_door)
	var cell := sim.layout.door_cell(sim.grid, exit_door)
	if stand.is_empty() or cell == BuildObjectDef.NO_CELL:
		return {}
	var step := sim.layout.door_outward(sim.grid, exit_door)
	var edge := sim.grid.cell_to_world(cell) + Vector3(step.x, 0.0, step.y) * 0.5
	var sill := Vector2(float(stand["x"]), float(stand["wall_z"]))
	if Vector2(edge.x, edge.z).distance_to(sill) > SAME_POINT_M:
		return {}
	return stand


## departure()'s walk through the jet bridge, or out of its apron door, from
## the door cell's centre; empty when neither applies.
static func _bridge_walk(sim: PassengerSim, exit_door: int, model: String) -> Array[Vector3]:
	var walk: Array[Vector3] = []
	var stand := _bridge_stand(sim, exit_door)
	if stand.is_empty() or not PlaneModels.PLANES.has(model):
		return walk
	var ground := JetBridgePose.ground_y(stand)
	var docked := JetBridgePose.reaches(stand, model, ground)
	if JetBridgePose.docks(model) and not docked:
		return walk
	var pose := JetBridgePose.pose_for(stand, model, docked, ground)
	var cell := sim.layout.door_cell(sim.grid, exit_door)
	# The exit sill, the bridge walk's first point, is the cell's outer edge.
	walk.append(sim.grid.cell_to_world(cell))
	walk.append_array(Array(pose["walk"] if docked else pose["apron_walk"]))
	if not docked:
		var on_foot := Passenger.new()
		on_foot.apron = walk
		if not _clear_ahead(sim, on_foot, cell):
			return [] as Array[Vector3]
	return walk


## departure() with no site: out through the cell's outer edge, a metre on,
## then the default apron walk. Empty for an unknown door.
static func _default_departure(sim: PassengerSim, exit_door: int) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var cell := sim.layout.door_cell(sim.grid, exit_door)
	if cell == BuildObjectDef.NO_CELL:
		return points
	var centre := sim.grid.cell_to_world(cell)
	var step := sim.layout.door_outward(sim.grid, exit_door)
	var out := Vector3(step.x, 0.0, step.y)
	points.append(centre)
	points.append(centre + out * 0.5)
	points.append(centre + out * 1.5)
	points.append_array(Array(sim.apron_waypoints))
	return points


## Caps `p`'s step this tick (at most `speed`) so it stays behind any actively
## walking leader heading in the same direction (clearing a leader's pulled
## roller by FOLLOW_ROLLER_GAP_MM, DEPLANE_FOLLOW_GAP_MM for non-roller
## deplaners, or FOLLOW_GAP_MM otherwise).
static func follow_step(sim: PassengerSim, p: Passenger, speed: int) -> int:
	if speed <= 0 or sim == null or p == null:
		return speed
	if (
		p.stage == Passenger.Stage.DEPLANING
		and sim.flights != null
		and BusGatePairing.is_remote_stand_id(sim.flights.flight_stand_id(p.flight_id))
	):
		return speed
	var my_out := _is_outside_walk(p)
	var mine := _walk_pose_for(sim, p, my_out)
	if mine.is_empty():
		return speed
	var my_pos: Vector2 = mine["pos"]
	var my_dir: Vector2 = mine["dir"]
	var buckets := _ensure_follow_cache(sim)
	var center := _follow_bucket(my_pos)
	var step := speed
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var list: Array = buckets.get(Vector2i(center.x + dx, center.y + dy), [])
			for entry: Dictionary in list:
				step = _step_against_entry(p, my_pos, my_dir, my_out, entry, step)
	return step


static func _step_against_entry(
	p: Passenger, my_pos: Vector2, my_dir: Vector2, my_out: bool, entry: Dictionary, step: int
) -> int:
	var other_id := int(entry["id"])
	if other_id == p.id:
		return step
	var other_out := bool(entry["out"])
	var gap_mm := int(entry["gap_mm"])
	var other_pax: Passenger = entry.get("pax")
	if my_out and other_out and _same_apron_entry(p, entry):
		if (
			other_pax == null
			or other_pax.is_done()
			or not _is_outside_walk(other_pax)
			or not _same_apron_entry(other_pax, entry)
		):
			return step
		var other_mm := other_pax.apron_mm
		if other_mm > p.apron_mm or (other_mm == p.apron_mm and other_id < p.id):
			return mini(step, maxi(0, other_mm - p.apron_mm - gap_mm))
		return step
	if other_pax != null and other_pax.is_done():
		return step
	if not my_out and not other_out and not bool(entry["is_apron"]):
		var cell: Vector2i = entry["cell"]
		if absi(cell.x - p.at.x) > 2 or absi(cell.y - p.at.y) > 2:
			return step
	if p.stage == Passenger.Stage.DEPLANING and not other_out:
		return step
	var their_dir: Vector2 = entry["dir"]
	if my_dir.dot(their_dir) <= FOLLOW_DIR_DOT:
		return step
	var mid := (my_dir + their_dir).normalized()
	var their_pos: Vector2 = entry["pos"]
	var delta: Vector2 = their_pos - my_pos
	var forward := delta.dot(mid)
	var lateral := absf(delta.x * mid.y - delta.y * mid.x)
	if lateral > FOLLOW_LATERAL_M or forward < -1e-4:
		return step
	if absf(forward) <= 1e-4 and p.id < other_id:
		return step
	var forward_mm := roundi(maxf(0.0, forward) * 1000.0)
	return mini(step, maxi(0, forward_mm - gap_mm))


static func _ensure_follow_cache(sim: PassengerSim) -> Dictionary:
	var sim_id := sim.get_instance_id()
	var pax_count := sim._passengers.size()
	var head := sim._passengers[0].get_instance_id() if pax_count > 0 else 0
	if (
		_follow_cache_sim_id == sim_id
		and _follow_cache_tick == sim.tick
		and _follow_cache_count == pax_count
		and _follow_cache_head == head
	):
		return _follow_buckets
	_follow_cache_sim_id = sim_id
	_follow_cache_tick = sim.tick
	_follow_cache_count = pax_count
	_follow_cache_head = head
	_follow_buckets = {}
	for other in sim._passengers:
		if not _is_active_leader(sim, other):
			continue
		var other_out := _is_outside_walk(other)
		var pose := _walk_pose_for(sim, other, other_out)
		if pose.is_empty():
			continue
		var pos: Vector2 = pose["pos"]
		var bucket := _follow_bucket(pos)
		if not _follow_buckets.has(bucket):
			_follow_buckets[bucket] = []
		var apron_size := other.apron.size()
		(
			(_follow_buckets[bucket] as Array)
			. append(
				{
					"id": other.id,
					"pax": other,
					"out": other_out,
					"is_apron": other.stage == Passenger.Stage.APRON,
					"cell": other.at,
					"pos": pos,
					"dir": pose["dir"],
					"gap_mm": _follow_gap(other),
					"apron_size": apron_size,
					"apron_first": other.apron[0] if apron_size > 0 else Vector3.ZERO,
					"apron_last": other.apron[apron_size - 1] if apron_size > 0 else Vector3.ZERO,
				}
			)
		)
	return _follow_buckets


static func _follow_bucket(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x * 0.5), floori(pos.y * 0.5))


static func _follow_gap(leader: Passenger) -> int:
	# Uniform 700 mm across DEPLANING/TO_AIRSIDE_EXIT/TO_ROAD_EXIT prevents
	# entrance-door backpressure from exceeding DEBOARD_HOLD_CAP_TICKS = 240 on
	# 108-pax Large turnarounds (decision 9400d694).
	if leader.stage == Passenger.Stage.TO_ROAD_EXIT:
		return ArrivalFiles.GAP_MM
	if QueueRipple.pulls_roller(leader):
		return FOLLOW_ROLLER_GAP_MM
	if leader.stage == Passenger.Stage.DEPLANING:
		return DEPLANE_FOLLOW_GAP_MM
	return FOLLOW_GAP_MM


static func _is_outside_walk(p: Passenger) -> bool:
	var outside := (
		p.stage == Passenger.Stage.DEPLANING
		or p.walking_outside()
		or p.stage == Passenger.Stage.SPAWNED
	)
	return outside and p.apron.size() >= 2 and p.apron_mm < p.apron_total_mm()


static func _is_active_leader(sim: PassengerSim, p: Passenger) -> bool:
	if p == null or p.is_done() or p.stuck != Passenger.Stuck.NONE:
		return false
	if sim.files.is_pending(p.id) or sim.entrance.waiting(p.id):
		return false
	if p.stage in PassengerSim.QUEUE_STAGES or p.stage == Passenger.Stage.CAFE_QUEUE:
		return false
	if p.stage == Passenger.Stage.APRON or _is_outside_walk(p):
		return p.apron.size() >= 2 and p.apron_mm < p.apron_total_mm()
	return p.is_moving()


static func _same_apron_entry(p: Passenger, entry: Dictionary) -> bool:
	var apron_size := p.apron.size()
	if apron_size != int(entry["apron_size"]) or apron_size < 2:
		return false
	return (
		p.apron[0].is_equal_approx(entry["apron_first"])
		and p.apron[apron_size - 1].is_equal_approx(entry["apron_last"])
	)


static func _walk_pose_for(sim: PassengerSim, p: Passenger, is_out: bool) -> Dictionary:
	if p.stage == Passenger.Stage.APRON or is_out:
		if p.apron.size() < 2 or p.apron_mm >= p.apron_total_mm():
			return {}
		var pos3 := p.apron_position()
		var dir2 := _apron_dir(p)
		if dir2 == Vector2.ZERO:
			return {}
		return {"pos": Vector2(pos3.x, pos3.z), "dir": dir2}
	if not p.is_moving() or sim.grid == null:
		return {}
	var gp := p.grid_position()
	var origin := sim.grid.origin
	var next := p.path[p.path_index + 1]
	var step := Vector2(next.x - p.at.x, next.y - p.at.y)
	if step == Vector2.ZERO:
		return {}
	return {
		"pos": Vector2(origin.x + gp.x, origin.z + gp.y),
		"dir": step.normalized(),
	}


static func _apron_dir(p: Passenger) -> Vector2:
	var left := p.apron_mm
	for i in range(1, p.apron.size()):
		var seg_len := p.apron_segment_mm(i)
		if left < seg_len or i == p.apron.size() - 1:
			var delta := p.apron[i] - p.apron[i - 1]
			var flat := Vector2(delta.x, delta.z)
			return flat.normalized() if flat.length_squared() > 1e-6 else Vector2.ZERO
		left -= seg_len
	return Vector2.ZERO
