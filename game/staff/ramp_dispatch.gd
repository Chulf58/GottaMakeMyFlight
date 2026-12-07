class_name RampDispatch
extends Node

signal emergency_pushback(flight_id: String, fee: int)

const EMERGENCY_RATING_HALF_STARS := -1
const EMERGENCY_ALERT_TICKS := 200
const EMERGENCY_PREFIX := "ramp_pushback:"

@export var clock: SimClock
@export var staff: StaffSim
@export var baggage: BaggageSim
@export var flights: FlightSim
@export var finances: Finances
@export var rating: AirportRating

var driver_position_source := Callable()

var _entered_pushback := {}
var _emergencies: Array[Dictionary] = []
var _bound := false
var _route_cache_grid: BuildGrid
var _apron_dist_cache := {}
var _entry_dist_cache := {}


func _ready() -> void:
	if clock != null and staff != null and flights != null:
		bind(clock, staff, baggage, flights, finances, rating)


func _exit_tree() -> void:
	_clear_route_cache_grid()


func bind(
	with_clock: SimClock,
	with_staff: StaffSim,
	with_baggage: BaggageSim = null,
	with_flights: FlightSim = null,
	with_finances: Finances = null,
	with_rating: AirportRating = null,
) -> void:
	_unbind()
	clock = with_clock
	staff = with_staff
	baggage = with_baggage
	flights = with_flights
	finances = with_finances
	rating = with_rating
	if staff != null:
		staff.ramp_dispatch = self
	if clock != null:
		clock.ticked.connect(on_tick)
	if baggage != null:
		baggage.shuttle_can_dispatch = Callable(self, &"_can_dispatch_shuttle")
		baggage.shuttle_driver_valid = Callable(self, &"_is_shuttle_driver_active")
		baggage.shuttle_entry_ticks = Callable(self, &"_entry_ticks_for_plan")
		baggage.shuttle_dispatched.connect(_on_shuttle_dispatched)
		baggage.shuttle_returned.connect(_on_shuttle_ended)
		baggage.shuttle_cancelled.connect(_on_shuttle_ended)
	if flights != null:
		flights.state_changed.connect(_on_flight_state)
		flights.snapshot_loaded.connect(_on_snapshot_loaded)
	_bound = true


func on_tick(new_tick: int) -> void:
	_prune_emergencies(new_tick)
	_reconcile_claims()
	if flights != null:
		_step_pushbacks(new_tick)
		_step_marshals()


func block_state() -> String:
	if baggage == null:
		return "none"
	return baggage.waiting_for_ramp_reason(staff)


func recent_emergencies() -> Array[Dictionary]:
	if rating == null:
		return _emergencies.duplicate(true)
	var out: Array[Dictionary] = []
	var has_clock := clock != null
	for adj: Dictionary in rating.active_adjustments():
		var parsed := parse_emergency_id(String(adj.get("id", "")))
		if parsed.is_empty():
			continue
		var fid: String = parsed["flight"]
		var tick := int(adj.get("outcome_tick", parsed["tick"]))
		if has_clock and (clock.tick < tick or clock.tick - tick >= EMERGENCY_ALERT_TICKS):
			continue
		var stand := flights.flight_stand(fid) if flights != null else {}
		out.append({"flight": fid, "stand": stand, "tick": tick})
	return out


static func parse_emergency_id(adj_id: String) -> Dictionary:
	if not adj_id.begins_with(EMERGENCY_PREFIX):
		return {}
	var rest := adj_id.substr(EMERGENCY_PREFIX.length())
	var sep := rest.rfind(":")
	if sep <= 0 or sep >= rest.length() - 1:
		return {}
	var fid := rest.substr(0, sep)
	var tick_text := rest.substr(sep + 1)
	if not tick_text.is_valid_int():
		return {}
	return {"flight": fid, "tick": tick_text.to_int()}


func _unbind() -> void:
	_clear_route_cache_grid()
	if not _bound:
		return
	if is_instance_valid(clock) and clock.ticked.is_connected(on_tick):
		clock.ticked.disconnect(on_tick)
	if is_instance_valid(baggage):
		if baggage.shuttle_dispatched.is_connected(_on_shuttle_dispatched):
			baggage.shuttle_dispatched.disconnect(_on_shuttle_dispatched)
		if baggage.shuttle_returned.is_connected(_on_shuttle_ended):
			baggage.shuttle_returned.disconnect(_on_shuttle_ended)
		if baggage.shuttle_cancelled.is_connected(_on_shuttle_ended):
			baggage.shuttle_cancelled.disconnect(_on_shuttle_ended)
		if baggage.shuttle_can_dispatch == Callable(self, &"_can_dispatch_shuttle"):
			baggage.shuttle_can_dispatch = Callable()
		if baggage.shuttle_driver_valid == Callable(self, &"_is_shuttle_driver_active"):
			baggage.shuttle_driver_valid = Callable()
		if baggage.shuttle_entry_ticks == Callable(self, &"_entry_ticks_for_plan"):
			baggage.shuttle_entry_ticks = Callable()
	if is_instance_valid(flights):
		if flights.state_changed.is_connected(_on_flight_state):
			flights.state_changed.disconnect(_on_flight_state)
		if flights.snapshot_loaded.is_connected(_on_snapshot_loaded):
			flights.snapshot_loaded.disconnect(_on_snapshot_loaded)
	_bound = false


func _can_dispatch_shuttle(_cart_id: int, _flight_id: String) -> bool:
	return _find_mandatory_worker() != null


func _is_shuttle_driver_active(shuttle: BaggageShuttle) -> bool:
	if shuttle == null or shuttle.driver_staff_id <= 0 or staff == null:
		return false
	var m := staff.get_member(shuttle.driver_staff_id)
	return (
		m != null
		and m.role == StaffMember.Role.RAMP
		and m.state == StaffMember.State.ON_DUTY
		and m.ramp_job == StaffMember.RampJob.SHUTTLE
		and m.ramp_shuttle_id == shuttle.id
		and _is_worker_on_shift(m)
	)


func _entry_info_for_worker(
	worker: StaffMember,
	bay_door_id: int,
	bay_outside: Vector3,
	origin_world: Vector3,
	origin_yaw: float,
	pickup_world: Vector3,
	inbound: bool,
) -> Dictionary:
	if (
		worker == null
		or not driver_position_source.is_valid()
		or baggage == null
		or baggage.grid == null
	):
		return {"same_room": false, "ticks": BaggageShuttle.ENTRY_TICKS}
	var agent_pos: Vector3 = driver_position_source.call(worker.id)
	if agent_pos == Vector3.INF:
		return {"same_room": false, "ticks": BaggageShuttle.ENTRY_TICKS}
	_ensure_route_cache_grid(baggage.grid)
	var dest := BaggageShuttle.entry_stand_pos(origin_world, origin_yaw, pickup_world, inbound)
	var info := (
		BaggageShuttle
		. approach_distance_cached(
			baggage.grid,
			agent_pos,
			bay_door_id,
			bay_outside,
			dest,
			_apron_dist_cache,
			_entry_dist_cache,
		)
	)
	if bool(info["same_room"]):
		return {
			"same_room": true,
			"ticks": maxi(1, BaggageShuttle.walk_ticks_for_distance(float(info["total_m"]))),
		}
	return {
		"same_room": false,
		"ticks":
		BaggageShuttle.walk_ticks_for_distance(float(info["apron_m"])) + BaggageShuttle.ENTRY_TICKS,
	}


func _entry_ticks_for_plan(plan: Dictionary, pickup_world: Vector3, inbound: bool) -> int:
	var worker := _find_mandatory_worker()
	return int(
		_entry_info_for_worker(
			worker,
			int(plan.get("bay_door_id", 0)),
			plan.get("bay_outside", Vector3.ZERO),
			plan.get("origin", Vector3.ZERO),
			float(plan.get("origin_yaw", 0.0)),
			pickup_world,
			inbound,
		)["ticks"]
	)


func _on_shuttle_dispatched(shuttle_id: int, _flight_id: String, _cart_id: int) -> void:
	var worker := _find_mandatory_worker()
	if worker == null:
		push_error("RampDispatch: shuttle %d dispatched with no available ramp agent" % shuttle_id)
		return
	var shuttle := baggage.get_shuttle(shuttle_id) if baggage != null else null
	var entry_ticks := -1
	var same_room := true
	if shuttle != null and shuttle.inbound and shuttle.phase == BaggageShuttle.Phase.TO_BAG_ROOM:
		var info := _entry_info_for_worker(
			worker,
			shuttle.bay_door_id,
			shuttle.bay_outside_world,
			shuttle.origin_world,
			shuttle.origin_yaw,
			shuttle.pickup_world,
			true,
		)
		entry_ticks = int(info["ticks"])
		same_room = bool(info["same_room"])
	staff._set_ramp_job(worker, StaffMember.RampJob.SHUTTLE, shuttle_id)
	baggage.assign_shuttle_driver(shuttle_id, worker.id, entry_ticks, same_room)


func _on_shuttle_ended(shuttle_id: int, _cart_id: int) -> void:
	if staff == null:
		return
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if (
			m.role == StaffMember.Role.RAMP
			and m.ramp_job == StaffMember.RampJob.SHUTTLE
			and m.ramp_shuttle_id == shuttle_id
		):
			staff._set_ramp_job(m, StaffMember.RampJob.NONE)
			return


func _on_flight_state(flight_id: String, new_state: int) -> void:
	if new_state == FlightSim.State.AT_STAND or new_state == FlightSim.State.BOARDING:
		_release_flight_job(flight_id, StaffMember.RampJob.MARSHAL)
	elif new_state == FlightSim.State.PUSHBACK:
		_entered_pushback[flight_id] = true
	elif new_state >= FlightSim.State.TAXI_OUT:
		_release_flight_job(flight_id, StaffMember.RampJob.PUSHBACK)
		_release_flight_job(flight_id, StaffMember.RampJob.MARSHAL)


func _on_snapshot_loaded() -> void:
	_entered_pushback.clear()
	_emergencies.clear()
	_apron_dist_cache.clear()
	_entry_dist_cache.clear()


func _ensure_route_cache_grid(grid: BuildGrid) -> void:
	if _route_cache_grid == grid:
		return
	_clear_route_cache_grid()
	_route_cache_grid = grid
	if _route_cache_grid != null:
		if not _route_cache_grid.edit_applied.is_connected(_on_route_grid_edit):
			_route_cache_grid.edit_applied.connect(_on_route_grid_edit)
		if not _route_cache_grid.graph_changed.is_connected(_on_route_grid_changed):
			_route_cache_grid.graph_changed.connect(_on_route_grid_changed)


func _clear_route_cache_grid() -> void:
	if is_instance_valid(_route_cache_grid):
		if _route_cache_grid.edit_applied.is_connected(_on_route_grid_edit):
			_route_cache_grid.edit_applied.disconnect(_on_route_grid_edit)
		if _route_cache_grid.graph_changed.is_connected(_on_route_grid_changed):
			_route_cache_grid.graph_changed.disconnect(_on_route_grid_changed)
	_route_cache_grid = null
	_apron_dist_cache.clear()
	_entry_dist_cache.clear()


func _on_route_grid_edit(_edit: BuildEdit, _result: BuildResult) -> void:
	_apron_dist_cache.clear()
	_entry_dist_cache.clear()


func _on_route_grid_changed(_cells: Array[Vector2i]) -> void:
	_apron_dist_cache.clear()
	_entry_dist_cache.clear()


func _release_flight_job(flight_id: String, job: StaffMember.RampJob) -> void:
	if staff == null:
		return
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m.role == StaffMember.Role.RAMP and m.ramp_job == job and m.ramp_flight_id == flight_id:
			staff._set_ramp_job(m, StaffMember.RampJob.NONE)
			return


func _reconcile_claims() -> void:
	if staff == null:
		return
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m.role != StaffMember.Role.RAMP or m.ramp_job == StaffMember.RampJob.NONE:
			continue
		if not _is_worker_on_shift(m):
			if m.ramp_job == StaffMember.RampJob.SHUTTLE and baggage != null:
				var s := baggage.get_shuttle(m.ramp_shuttle_id)
				if s != null and s.driver_staff_id == m.id:
					s.driver_staff_id = 0
			m.ramp_job = StaffMember.RampJob.NONE
			m.ramp_shuttle_id = 0
			m.ramp_flight_id = ""
			if m.state == StaffMember.State.OFF_SHIFT:
				m.energy_ticks = 0
			staff.staff_changed.emit()
			continue
		if m.state != StaffMember.State.ON_DUTY:
			if m.ramp_job == StaffMember.RampJob.SHUTTLE and baggage != null:
				var s := baggage.get_shuttle(m.ramp_shuttle_id)
				if s != null and s.driver_staff_id == m.id:
					s.driver_staff_id = 0
			staff._set_ramp_job(m, StaffMember.RampJob.NONE)
			continue
		if m.ramp_job == StaffMember.RampJob.SHUTTLE:
			if baggage == null or baggage.get_shuttle(m.ramp_shuttle_id) == null:
				staff._set_ramp_job(m, StaffMember.RampJob.NONE)
		elif flights == null or not flights.flight_ids().has(m.ramp_flight_id):
			staff._set_ramp_job(m, StaffMember.RampJob.NONE)
		else:
			var state: int = flights.state_of(m.ramp_flight_id)
			if m.ramp_job == StaffMember.RampJob.PUSHBACK:
				if state != FlightSim.State.DOORS_CLOSED and state != FlightSim.State.PUSHBACK:
					staff._set_ramp_job(m, StaffMember.RampJob.NONE)
			elif m.ramp_job == StaffMember.RampJob.MARSHAL and state != FlightSim.State.TAXI_IN:
				staff._set_ramp_job(m, StaffMember.RampJob.NONE)
	if baggage != null:
		for shuttle in baggage.shuttles():
			if not _is_shuttle_driver_active(shuttle):
				shuttle.driver_staff_id = 0
				var replacement := _find_mandatory_worker()
				if replacement != null:
					var info := _entry_info_for_worker(
						replacement,
						shuttle.bay_door_id,
						shuttle.bay_outside_world,
						shuttle.origin_world,
						shuttle.origin_yaw,
						shuttle.pickup_world,
						shuttle.inbound,
					)
					staff._set_ramp_job(replacement, StaffMember.RampJob.SHUTTLE, shuttle.id)
					baggage.assign_shuttle_driver(
						shuttle.id, replacement.id, int(info["ticks"]), bool(info["same_room"])
					)


func _step_pushbacks(at_tick: int) -> void:
	var ids := flights.flight_ids()
	ids.sort()
	for fid: String in ids:
		if _is_self_taxi(fid):
			continue
		var state: int = flights.state_of(fid)
		if state == FlightSim.State.DOORS_CLOSED:
			if _worker_for_flight(fid, StaffMember.RampJob.PUSHBACK) == null:
				var worker := _find_mandatory_worker()
				if worker != null:
					staff._set_ramp_job(worker, StaffMember.RampJob.PUSHBACK, 0, fid)
		elif state == FlightSim.State.PUSHBACK and _entered_pushback.has(fid):
			_entered_pushback.erase(fid)
			if _worker_for_flight(fid, StaffMember.RampJob.PUSHBACK) == null:
				if _has_emergency_adjustment(fid):
					continue
				var worker := _find_mandatory_worker()
				if worker != null:
					staff._set_ramp_job(worker, StaffMember.RampJob.PUSHBACK, 0, fid)
				else:
					_trigger_emergency_pushback(fid, at_tick)
	_entered_pushback.clear()


func _step_marshals() -> void:
	var ids := flights.flight_ids()
	ids.sort()
	for fid: String in ids:
		if _is_self_taxi(fid):
			continue
		if flights.state_of(fid) != FlightSim.State.TAXI_IN:
			continue
		if _worker_for_flight(fid, StaffMember.RampJob.MARSHAL) != null:
			continue
		var worker := _lowest_idle_worker()
		if worker != null:
			staff._set_ramp_job(worker, StaffMember.RampJob.MARSHAL, 0, fid)


func _has_emergency_adjustment(fid: String) -> bool:
	if rating != null:
		for adj: Dictionary in rating.active_adjustments():
			var parsed := parse_emergency_id(String(adj.get("id", "")))
			if parsed.get("flight", "") == fid:
				return true
		return false
	for entry in _emergencies:
		if entry.get("flight", "") == fid:
			return true
	return false


func _trigger_emergency_pushback(fid: String, at_tick: int) -> void:
	if _has_emergency_adjustment(fid):
		return
	var fee := PriceTable.EMERGENCY_PUSHBACK_FEE
	if finances != null and finances.wallet != null:
		finances.wallet.charge(fee, Wallet.Category.FINES)
	if rating != null:
		var adj_id := "%s%s:%d" % [EMERGENCY_PREFIX, fid, at_tick]
		var epoch := SimClock.epoch_of(clock)
		rating.add_adjustment(
			adj_id,
			at_tick,
			RatingAdjustments.expiry_for(at_tick, epoch),
			EMERGENCY_RATING_HALF_STARS
		)
	var stand := flights.flight_stand(fid)
	_emergencies.append({"flight": fid, "stand": stand, "tick": at_tick})
	emergency_pushback.emit(fid, fee)


func _prune_emergencies(at_tick: int) -> void:
	var kept: Array[Dictionary] = []
	for entry in _emergencies:
		if at_tick - int(entry["tick"]) < EMERGENCY_ALERT_TICKS:
			kept.append(entry)
	_emergencies = kept


func _is_self_taxi(flight_id: String) -> bool:
	var model := PlaneClasses.flight_model(flights, flight_id)
	return model == "" or PlaneClasses.self_taxis(model)


func _worker_for_flight(flight_id: String, job: StaffMember.RampJob) -> StaffMember:
	if staff == null:
		return null
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m.role == StaffMember.Role.RAMP and m.ramp_job == job and m.ramp_flight_id == flight_id:
			return m
	return null


static func _is_worker_on_shift(m: StaffMember) -> bool:
	return (
		m != null
		and m.state != StaffMember.State.OFF_SHIFT
		and m.state != StaffMember.State.LEAVING_SHIFT
		and m.state != StaffMember.State.WALKING_OUT
	)


func _lowest_idle_worker() -> StaffMember:
	if staff == null:
		return null
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if (
			m.role == StaffMember.Role.RAMP
			and not m.leaving
			and m.ramp_job == StaffMember.RampJob.NONE
			and _is_worker_on_shift(m)
		):
			return m
	return null


func _find_mandatory_worker() -> StaffMember:
	var idle := _lowest_idle_worker()
	if idle != null:
		return idle
	if staff == null:
		return null
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if (
			m.role == StaffMember.Role.RAMP
			and not m.leaving
			and m.ramp_job == StaffMember.RampJob.MARSHAL
			and _is_worker_on_shift(m)
		):
			return m
	return null
