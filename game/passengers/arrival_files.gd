class_name ArrivalFiles
extends RefCounted
## Pure derived-only 1D ordered follower-gap metering for arriving passengers
## (DEPLANING on jet bridges/aprons with door-handoff continuity into
## TO_AIRSIDE_EXIT, indoor TO_AIRSIDE_EXIT streams keyed by exit target with
## door-handoff continuity into landside, and indoor TO_ROAD_EXIT streams keyed
## by entrance target with door-handoff continuity into outdoor walks).
## Rebuilt from Passenger's saved fields whenever sim.tick or sim.revision
## changes; adds zero save state (SAVE_VERSION stays 45) and zero timers.

const GAP_MM := BoardingFiles.GAP_MM
const CORRIDOR_NEAR_M := 2.5

var _cache_sim_id := 0
var _cache_tick := -1
var _cache_rev := -1
var _deplane_files: Dictionary = {}
var _airside_files: Dictionary = {}
var _road_files: Dictionary = {}


static func indoor_walked_mm(p: Passenger) -> int:
	if p == null or p.path.size() < 2:
		return 0
	var walked := p.seg_mm
	for i in p.path_index:
		walked += Passenger.segment_mm(p.path[i], p.path[i + 1])
	return maxi(0, walked)


static func deplane_left(p: Passenger) -> int:
	if p.stage != Passenger.Stage.DEPLANING:
		return -p.apron_mm if p.walking_outside() else -indoor_walked_mm(p)
	return maxi(0, p.apron_total_mm() - p.apron_mm)


static func airside_left(p: Passenger) -> int:
	if p.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
		return p.remaining_mm()
	if p.walking_outside():
		return -p.apron_mm
	return -indoor_walked_mm(p)


static func road_left(p: Passenger) -> int:
	if p.walking_outside():
		return -p.apron_mm
	return p.remaining_mm()


func clear_derived() -> void:
	_cache_sim_id = 0
	_cache_tick = -1
	_cache_rev = -1
	_deplane_files.clear()
	_airside_files.clear()
	_road_files.clear()


func step_of(sim: PassengerSim, p: Passenger, speed: int) -> int:
	if speed <= 0 or sim == null or p == null or p.is_done() or p.stuck == Passenger.Stuck.NO_ROUTE:
		return speed
	var allowed := speed
	match p.stage:
		Passenger.Stage.DEPLANING:
			if p.exit_object != 0 and p.apron.size() >= 2 and not _is_remote_deplane(sim, p):
				_ensure(sim)
				allowed = _room_in_deplane(p, _deplane_files.get(p.exit_object, []), speed)
		Passenger.Stage.TO_AIRSIDE_EXIT:
			if p.path.size() >= 2 and p.is_moving():
				_ensure(sim)
				allowed = _room_in_path_file(
					sim, p, _airside_files.get(p.path.back(), []), speed, true
				)
		Passenger.Stage.TO_ROAD_EXIT:
			if not p.walking_outside() and p.path.size() >= 2 and p.is_moving():
				_ensure(sim)
				allowed = _room_in_path_file(
					sim, p, _road_files.get(p.path.back(), []), speed, false
				)
	return allowed


func _room_in_deplane(p: Passenger, ids: Array, speed: int) -> int:
	var k := ids.find(p)
	if k <= 0:
		return speed
	var ahead := _prev_valid_deplane(ids, k - 1)
	if ahead == null:
		return speed
	return mini(speed, maxi(0, deplane_left(p) - deplane_left(ahead) - GAP_MM))


func _room_in_path_file(
	sim: PassengerSim, p: Passenger, ids: Array, speed: int, is_airside: bool
) -> int:
	var k := ids.find(p)
	if k <= 0:
		return speed
	var p_rem := p.remaining_mm()
	var p_pos := p.grid_position()
	var near_sq := CORRIDOR_NEAR_M * CORRIDOR_NEAR_M
	var step := speed
	for i in range(k - 1, -1, -1):
		var q: Passenger = ids[i]
		if not _valid_path_member(q, is_airside):
			continue
		var q_rem := airside_left(q) if is_airside else road_left(q)
		if p_rem - q_rem - GAP_MM >= step + PassengerSim.RUN_MM:
			break
		if p_pos.distance_squared_to(_grid_pos(sim, q)) > near_sq:
			continue
		if not _shares_upcoming_corridor(p, q):
			continue
		step = mini(step, maxi(0, p_rem - q_rem - GAP_MM))
	return step


static func _valid_path_member(q: Passenger, is_airside: bool) -> bool:
	if q == null or q.is_done() or q.stuck == Passenger.Stuck.NO_ROUTE:
		return false
	if is_airside and q.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
		return _at_or_moving(q)
	if q.stage == Passenger.Stage.TO_ROAD_EXIT and not q.walking_outside():
		return _at_or_moving(q) and (not is_airside or indoor_walked_mm(q) < GAP_MM)
	if is_airside and q.stage == Passenger.Stage.TO_CLAIM and not q.walking_outside():
		return _at_or_moving(q) and indoor_walked_mm(q) < GAP_MM
	if (
		(
			q.stage
			in [
				Passenger.Stage.TO_ROAD_EXIT,
				Passenger.Stage.TO_PARKED_CAR,
				Passenger.Stage.TO_CURB_PICKUP,
				Passenger.Stage.TO_BUS_PICKUP,
			]
		)
		and q.walking_outside()
	):
		return q.apron.size() >= 2 and q.apron_mm < GAP_MM
	return false


static func _at_or_moving(p: Passenger) -> bool:
	return p.path.size() >= 2 and (p.is_moving() or p.at == p.path.back())


static func _grid_pos(sim: PassengerSim, q: Passenger) -> Vector2:
	if q.walking_outside() and sim.grid != null:
		var wp := q.apron_position()
		return Vector2(wp.x - sim.grid.origin.x, wp.z - sim.grid.origin.z)
	return q.grid_position()


static func _shares_upcoming_corridor(p: Passenger, q: Passenger) -> bool:
	var q_end := mini(q.path.size(), q.path_index + 3)
	for qi in range(q.path_index, q_end):
		var qc := q.path[qi]
		for pi in range(p.path_index, p.path.size()):
			if p.path[pi] == qc:
				return true
	var p_end := mini(p.path.size(), p.path_index + 3)
	for pi in range(p.path_index, p_end):
		var pc := p.path[pi]
		for qi in range(q.path_index, q.path.size()):
			if q.path[qi] == pc:
				return true
	return false


func _prev_valid_deplane(ids: Array, idx: int) -> Passenger:
	for i in range(idx, -1, -1):
		var q: Passenger = ids[i]
		if q == null or q.is_done() or q.stuck == Passenger.Stuck.NO_ROUTE:
			continue
		if q.stage == Passenger.Stage.DEPLANING and q.apron.size() >= 2:
			return q
		if q.stage == Passenger.Stage.TO_AIRSIDE_EXIT and _at_or_moving(q):
			return q
		if (
			(q.stage == Passenger.Stage.TO_ROAD_EXIT or q.stage == Passenger.Stage.TO_CLAIM)
			and not q.walking_outside()
			and _at_or_moving(q)
			and indoor_walked_mm(q) < GAP_MM
		):
			return q
	return null


func _ensure(sim: PassengerSim) -> void:
	var sim_id := sim.get_instance_id()
	if _cache_sim_id == sim_id and _cache_tick == sim.tick and _cache_rev == sim.revision:
		return
	_cache_sim_id = sim_id
	_cache_tick = sim.tick
	_cache_rev = sim.revision
	_deplane_files.clear()
	_airside_files.clear()
	_road_files.clear()
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p == null or p.is_done() or p.stuck == Passenger.Stuck.NO_ROUTE:
			continue
		if p.stage == Passenger.Stage.DEPLANING:
			if p.exit_object == 0 or p.apron.size() < 2 or _is_remote_deplane(sim, p):
				continue
			_append_file(_deplane_files, p.exit_object, p)
		elif p.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
			if not _at_or_moving(p):
				continue
			_append_file(_airside_files, p.path.back(), p)
			if p.exit_object != 0 and indoor_walked_mm(p) < GAP_MM:
				_append_file(_deplane_files, p.exit_object, p)
		elif p.stage == Passenger.Stage.TO_ROAD_EXIT and not p.walking_outside():
			if not _at_or_moving(p):
				continue
			_append_file(_road_files, p.path.back(), p)
			if indoor_walked_mm(p) < GAP_MM:
				_append_file(_airside_files, p.path[0], p)
				_maybe_append_deplane_handoff(sim, p)
		elif p.stage == Passenger.Stage.TO_CLAIM and not p.walking_outside():
			if _at_or_moving(p) and indoor_walked_mm(p) < GAP_MM:
				_append_file(_airside_files, p.path[0], p)
				_maybe_append_deplane_handoff(sim, p)
		elif (
			(
				p.stage
				in [
					Passenger.Stage.TO_ROAD_EXIT,
					Passenger.Stage.TO_PARKED_CAR,
					Passenger.Stage.TO_CURB_PICKUP,
					Passenger.Stage.TO_BUS_PICKUP,
				]
			)
			and p.walking_outside()
		):
			if (
				p.apron.size() >= 2
				and p.apron_mm < GAP_MM
				and sim.grid != null
				and p.at != Passenger.NO_CELL
				and sim.grid.world_to_cell(p.apron[0]) == p.at
			):
				_append_file(_road_files, p.at, p)
				_append_file(_airside_files, p.at, p)
	for door: int in _deplane_files:
		(_deplane_files[door] as Array).sort_custom(_sort_deplane)
	for target: Vector2i in _airside_files:
		(_airside_files[target] as Array).sort_custom(_sort_airside)
	for target: Vector2i in _road_files:
		(_road_files[target] as Array).sort_custom(_sort_road)


func _maybe_append_deplane_handoff(sim: PassengerSim, p: Passenger) -> void:
	if (
		p.exit_object != 0
		and sim.grid != null
		and p.path[0] == sim.layout.door_cell(sim.grid, p.exit_object)
	):
		_append_file(_deplane_files, p.exit_object, p)


static func _append_file(files: Dictionary, key: Variant, p: Passenger) -> void:
	var list: Array = files.get(key, [])
	list.append(p)
	files[key] = list


static func _sort_deplane(a: Passenger, b: Passenger) -> bool:
	var da := deplane_left(a)
	var db := deplane_left(b)
	if da != db:
		return da < db
	return a.id < b.id


static func _sort_airside(a: Passenger, b: Passenger) -> bool:
	var ra := airside_left(a)
	var rb := airside_left(b)
	if ra != rb:
		return ra < rb
	return a.id < b.id


static func _sort_road(a: Passenger, b: Passenger) -> bool:
	var ra := road_left(a)
	var rb := road_left(b)
	if ra != rb:
		return ra < rb
	return a.id < b.id


static func _is_remote_deplane(sim: PassengerSim, p: Passenger) -> bool:
	return (
		sim.flights != null
		and p.flight_id != ""
		and BusGatePairing.is_remote_stand_id(sim.flights.flight_stand_id(p.flight_id))
	)
