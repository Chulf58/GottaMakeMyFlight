class_name ArrivalFiles
extends RefCounted
## Pure derived-only 1D ordered follower-gap metering for arriving passengers
## (DEPLANING on jet bridges/aprons with door-handoff continuity into
## TO_AIRSIDE_EXIT, plus indoor TO_AIRSIDE_EXIT streams keyed by exit target).
## Rebuilt from Passenger's saved fields whenever sim.tick or sim.revision
## changes; adds zero save state (SAVE_VERSION stays 45) and zero timers.

const GAP_MM := BoardingFiles.GAP_MM
const CORRIDOR_NEAR_M := 2.5

var _cache_sim_id := 0
var _cache_tick := -1
var _cache_rev := -1
var _deplane_files: Dictionary = {}
var _airside_files: Dictionary = {}


static func indoor_walked_mm(p: Passenger) -> int:
	if p == null or p.path.size() < 2:
		return 0
	var walked := p.seg_mm
	for i in p.path_index:
		walked += Passenger.segment_mm(p.path[i], p.path[i + 1])
	return maxi(0, walked)


static func deplane_left(p: Passenger) -> int:
	if p.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
		return -indoor_walked_mm(p)
	return maxi(0, p.apron_total_mm() - p.apron_mm)


func clear_derived() -> void:
	_cache_sim_id = 0
	_cache_tick = -1
	_cache_rev = -1
	_deplane_files.clear()
	_airside_files.clear()


func step_of(sim: PassengerSim, p: Passenger, speed: int) -> int:
	if speed <= 0 or sim == null or p == null or p.is_done() or p.stuck == Passenger.Stuck.NO_ROUTE:
		return speed
	if p.stage == Passenger.Stage.DEPLANING:
		if p.exit_object == 0 or p.apron.size() < 2 or _is_remote_deplane(sim, p):
			return speed
		_ensure(sim)
		return _room_in_deplane(p, _deplane_files.get(p.exit_object, []), speed)
	if p.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
		if p.path.size() < 2 or not p.is_moving():
			return speed
		_ensure(sim)
		return _room_in_airside(p, _airside_files.get(p.path.back(), []), speed)
	return speed


func _room_in_deplane(p: Passenger, ids: Array, speed: int) -> int:
	var k := ids.find(p)
	if k <= 0:
		return speed
	var ahead := _prev_valid_deplane(ids, k - 1)
	if ahead == null:
		return speed
	return mini(speed, maxi(0, deplane_left(p) - deplane_left(ahead) - GAP_MM))


func _room_in_airside(p: Passenger, ids: Array, speed: int) -> int:
	var k := ids.find(p)
	if k <= 0:
		return speed
	var p_rem := p.remaining_mm()
	var p_pos := p.grid_position()
	var near_sq := CORRIDOR_NEAR_M * CORRIDOR_NEAR_M
	var step := speed
	for i in range(k - 1, -1, -1):
		var q: Passenger = ids[i]
		if q == null or q.is_done() or q.stuck == Passenger.Stuck.NO_ROUTE:
			continue
		if q.stage != Passenger.Stage.TO_AIRSIDE_EXIT or q.path.size() < 2 or not q.is_moving():
			continue
		var q_rem := q.remaining_mm()
		if p_rem - q_rem - GAP_MM >= step:
			break
		if p_pos.distance_squared_to(q.grid_position()) > near_sq:
			continue
		if not _shares_upcoming_corridor(p, q):
			continue
		step = mini(step, maxi(0, p_rem - q_rem - GAP_MM))
	return step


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
		if q.stage == Passenger.Stage.TO_AIRSIDE_EXIT and q.path.size() >= 2 and q.is_moving():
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
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p == null or p.is_done() or p.stuck == Passenger.Stuck.NO_ROUTE:
			continue
		if p.stage == Passenger.Stage.DEPLANING:
			if p.exit_object == 0 or p.apron.size() < 2 or _is_remote_deplane(sim, p):
				continue
			var d_list: Array = _deplane_files.get(p.exit_object, [])
			d_list.append(p)
			_deplane_files[p.exit_object] = d_list
		elif p.stage == Passenger.Stage.TO_AIRSIDE_EXIT:
			if p.path.size() < 2 or not p.is_moving():
				continue
			var target: Vector2i = p.path.back()
			var a_list: Array = _airside_files.get(target, [])
			a_list.append(p)
			_airside_files[target] = a_list
			if p.exit_object != 0 and indoor_walked_mm(p) < GAP_MM:
				var handoff: Array = _deplane_files.get(p.exit_object, [])
				handoff.append(p)
				_deplane_files[p.exit_object] = handoff
	for door: int in _deplane_files:
		(_deplane_files[door] as Array).sort_custom(_sort_deplane)
	for target: Vector2i in _airside_files:
		(_airside_files[target] as Array).sort_custom(_sort_airside)


static func _sort_deplane(a: Passenger, b: Passenger) -> bool:
	var da := deplane_left(a)
	var db := deplane_left(b)
	if da != db:
		return da < db
	return a.id < b.id


static func _sort_airside(a: Passenger, b: Passenger) -> bool:
	var ra := a.remaining_mm()
	var rb := b.remaining_mm()
	if ra != rb:
		return ra < rb
	return a.id < b.id


static func _is_remote_deplane(sim: PassengerSim, p: Passenger) -> bool:
	return (
		sim.flights != null
		and p.flight_id != ""
		and BusGatePairing.is_remote_stand_id(sim.flights.flight_stand_id(p.flight_id))
	)
