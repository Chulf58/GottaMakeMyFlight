class_name JourneyForecast
extends RefCounted
## Whether a passenger will make its flight at a walk. The forecast covers the
## whole remaining journey: the committed path, the queue wait and service at
## the stations still ahead (after the road walk to the entrance, on the
## airport site), security up to its exit (SecurityForecast, which walks the
## passage itself, so it is not added again here), waiting at the gate until
## boarding opens, standing up, the walk to the nearest open exit and the
## apron walk to the plane door, with the wait behind the walkers known now
## in the boarding files (BoardingFiles.queued()). Legs not yet planned use octile distance,
## which a wall can make far shorter than the real walk; a routed forecast
## (VisitForecast's) walks them along the grid's path instead, and a scanner
## or exit it cannot reach does not count. Everything is at walking pace, so
## running raises the slack, and a gap between RUN_ON_SLACK and RUN_OFF_SLACK
## keeps the late flag from flickering.

## Start running when the forecast leaves less than this many ticks spare.
const RUN_ON_SLACK := 40
## Stop running only once this many ticks are spare again.
const RUN_OFF_SLACK := 240
## Extra margin for remote-stand bus dwell + shuttle staging before doors close.
const BUS_WAIT_MARGIN_TICKS := 60
## Matches BusShuttleSim.FINAL_CALL_LEAD_TICKS.
const BUS_FINAL_CALL_LEAD_TICKS := 20
## The forecast when no way to the plane exists.
const NEVER := 1000000
## A walk that never ends, in millimetres.
const NEVER_MM := NEVER * PassengerSim.WALK_MM

static var _scanner_bseq := -1
static var _scanner_sim_sig: Array = []
static var _scanner_walk_cache: Dictionary = {}
static var _scanner_eta_cache: Dictionary = {}
static var _scanner_tl_cache: Dictionary = {}


static func next_late(was_late: bool, slack: int) -> bool:
	if was_late:
		return slack < RUN_OFF_SLACK
	return slack < RUN_ON_SLACK


static func walk_ticks(mm: int) -> int:
	@warning_ignore("integer_division")
	return (maxi(mm, 0) + PassengerSim.WALK_MM - 1) / PassengerSim.WALK_MM


## The tick the passenger would reach the plane door at a walk.
static func arrival_tick(sim: PassengerSim, p: Passenger) -> int:
	return arrival_from(sim, p, sim.tick)


## arrival_tick() for a passenger whose state holds from tick `now` on (a
## facility visit forecasts the journey after the visit this way). Queues and
## stations are read as they are on the sim's current tick. With `routed`, the
## walks not yet planned follow the grid's paths. With `in_files`, the wait in
## the boarding files behind the walkers known now is counted
## (BoardingFiles.queued()); without, the walk is the passenger's own.
## A passenger on a facility visit is its facility's to forecast (VisitForecast
## with the visit's own legs): asked here, it is an error and NEVER.
static func arrival_from(
	sim: PassengerSim, p: Passenger, now: int, routed := false, in_files := true
) -> int:
	if p.is_arriving():
		return NEVER
	if p.is_done():
		return p.outcome_tick
	if StageKinds.leg(p.stage) == StageKinds.Leg.VISIT:
		push_error(
			(
				"JourneyForecast: passenger %d is on a facility visit (%s); its facility forecasts it"
				% [p.id, Passenger.Stage.keys()[p.stage]]
			)
		)
		return NEVER
	var own := own_times(sim, p, now, routed)
	if own.is_empty():
		return NEVER
	if not in_files:
		return own["plane_tick"]
	return mini(sim.files.queued(sim, p, own), NEVER)


static func bus_cycle_margin(sim: PassengerSim, flight_id: String) -> int:
	if (
		sim.flights == null
		or not BusGatePairing.is_remote_stand_id(sim.flights.flight_stand_id(flight_id))
	):
		return 0
	var one_way := 0
	if sim.bus_shuttle != null:
		one_way = int(sim.bus_shuttle.one_way_ticks_for(flight_id))
	if one_way <= 0:
		one_way = BusGatePairing.BUS_RETURN_MARGIN_TICKS
	return one_way + BUS_FINAL_CALL_LEAD_TICKS + BUS_WAIT_MARGIN_TICKS


## The passenger's own way out with no wait in the boarding files: {"door":
## the exit door, "door_tick": the tick it reaches the door's cell (-1 once on
## the apron), "plane_tick": the tick it reaches the plane door, "plane": the
## plane's key (BoardingFiles.plane_key(), null with no walk outside), "trail":
## the distance out on the apron}; empty when it has no way to the plane.
## `cleared`, when 0 or more, is its SecurityForecast.eta() already worked out
## (BoardingFiles.known() replays each station once for all it holds).
static func own_times(
	sim: PassengerSim, p: Passenger, now: int, routed: bool, cleared := -1
) -> Dictionary:
	if p.is_arriving():
		return {}
	if p.stage == Passenger.Stage.ON_BUS:
		return _on_bus_times(sim, p, now)
	if p.stage == Passenger.Stage.APRON:
		var plane: Variant = null if p.apron.is_empty() else BoardingFiles.plane_key(p.apron.back())
		return {
			"door": p.exit_object,
			"door_tick": -1,
			"plane_tick": now + walk_ticks(p.apron_total_mm() - p.apron_mm),
			"plane": plane,
			"trail": p.apron_mm,
		}
	if p.stage == Passenger.Stage.TO_EXIT and p.exit_object != 0:
		return _chosen_exit_times(sim, p, now)
	var leg := _to_gate(sim, p, routed, cleared)
	if leg.x >= NEVER:
		return {}
	var leave := maxi(now + leg.x, p.boarding_tick)
	if p.stage == Passenger.Stage.TO_EXIT:
		leave = now
	match p.stage:
		Passenger.Stage.SITTING_DOWN, Passenger.Stage.SEATED:
			leave += ParkRecovery.stand_up_ticks(p)
		Passenger.Stage.STANDING_UP:
			leave += maxi(0, ParkRecovery.stand_up_ticks(p) - (now - p.stage_tick))
	var exit := _exit_of(sim, Vector2i(leg.y, leg.z), routed, p)
	if exit.x == 0:
		return {}
	return _planned_exit_times(sim, p, leave, exit)


static func _on_bus_times(sim: PassengerSim, p: Passenger, now: int) -> Dictionary:
	var rem := (
		int(sim.bus_shuttle.remaining_ticks_for_passenger(p, now))
		if sim.bus_shuttle != null
		else BUS_WAIT_MARGIN_TICKS
	)
	return {
		"door": p.exit_object,
		"door_tick": -1,
		"plane_tick": now + rem,
		"plane": null,
		"trail": 0,
	}


static func _chosen_exit_times(sim: PassengerSim, p: Passenger, now: int) -> Dictionary:
	if not PassengerGates.gate_open(sim, p):
		return {}
	var door_tick := now + walk_ticks(p.remaining_mm() + sim.files.waiters.owed_mm(p.id))
	if sim.layout.bus_exits.has(p.exit_object):
		return _times(
			p.exit_object, door_tick, door_tick + bus_cycle_margin(sim, p.flight_id), null, now
		)
	var apron := sim.files.apron_of(sim, p.exit_object, p)
	return _times(
		p.exit_object,
		door_tick,
		now + walk_ticks(p.remaining_mm() + sim.files.waiters.owed_mm(p.id) + apron["mm"]),
		apron["plane"],
		now
	)


static func _planned_exit_times(
	sim: PassengerSim, p: Passenger, leave: int, exit: Vector3i
) -> Dictionary:
	var door_eta := leave + walk_ticks(exit.y)
	if sim.layout.bus_exits.has(exit.x):
		return _times(exit.x, door_eta, door_eta + bus_cycle_margin(sim, p.flight_id), null, leave)
	var plane_tick := leave + walk_ticks(exit.y + exit.z)
	if plane_tick >= NEVER:
		return {}
	var plane: Variant = sim.files.apron_of(sim, exit.x, p)["plane"]
	return _times(exit.x, door_eta, plane_tick, plane, leave)


static func _times(
	door: int, door_tick: int, plane_tick: int, plane: Variant, enter_tick := -1
) -> Dictionary:
	return {
		"door": door,
		"door_tick": door_tick,
		"plane_tick": plane_tick,
		"plane": plane,
		"trail": 0,
		"enter_tick": enter_tick,
	}


## Ticks until the passenger stands at the gate (x), and the gate cell (y, z).
## `cleared` as own_times() takes it.
static func _to_gate(sim: PassengerSim, p: Passenger, routed: bool, cleared := -1) -> Vector3i:
	var pos := p.path_end()
	var mm := p.remaining_mm()
	var wait := 0
	var road_ticks := 0
	if p.stage == Passenger.Stage.SPAWNED:
		# The road walk to the entrance, on the site, is a leg of
		# its own: the walk drops leftover distance where it meets the grid.
		road_ticks = walk_ticks(p.apron_total_mm() - p.apron_mm)
		# Waiting in the line outside: its walk ends at its place, so the walk
		# on to the door and the wait for check-in are the line's, once.
		road_ticks += sim.entrance.forecast_ticks(sim, p)
	var leg := StageKinds.leg(p.stage)
	var choosing := p.stage == Passenger.Stage.TO_SECURITY and p.station == 0
	if leg == StageKinds.Leg.CHECKIN or choosing:
		# The scanner is chosen as station choice will: soonest clearance.
		var scanner := _soonest_scanner(sim, pos, p, routed)
		if scanner.y == 0:
			return Vector3i(NEVER, pos.x, pos.y)
		if not choosing:
			wait += sim.wait_ticks(p)
		wait += scanner.x
		pos = sim.security.exit_cell(scanner.y)
	elif leg == StageKinds.Leg.SECURITY:
		# Walking to, queuing at or inside its station: the replay walks it
		# all, up to the security exit.
		var clear := cleared if cleared >= 0 else SecurityForecast.eta(sim, p)
		if clear >= NEVER:
			return Vector3i(NEVER, pos.x, pos.y)
		wait += clear
		mm = 0
		pos = sim.security.exit_cell(p.station)
	elif StageKinds.location(p.stage) == StageKinds.Location.GATE_SEAT:
		pos = p.seat_front
		mm = 0
	return Vector3i(road_ticks + walk_ticks(mm) + wait, pos.x, pos.y)


## The scanner where `p`, standing at `from`, is cleared soonest (the walk is
## octile, as no path is committed yet, or the grid's path when `routed`),
## with that clearance in ticks (x) and its id (y); id 0 when none is usable
## (or, routed, none can be walked to). Ties go to the lower id.
static func _soonest_scanner(
	sim: PassengerSim, from: Vector2i, p: Passenger, routed: bool
) -> Vector2i:
	var use_cache: bool = (
		SecurityForecast._boundary_sim == sim
		and not SecurityForecast.every_tick
		and p != null
		and sim._by_id.get(p.id) == p
		and p.stage != Passenger.Stage.TO_SECURITY
		and not PassengerStations.is_seeking(sim, p, false)
	)
	if use_cache:
		_sync_scanner_cache(sim)
	var best := Vector2i.ZERO
	var best_ft := false
	var want_ft := SecurityLanes.is_priority(p)
	for id in sim.layout.scanners:
		if not sim.layout.is_usable(id):
			continue
		var walk_mm := 0
		if use_cache:
			var wkey := [from, id, routed]
			if _scanner_walk_cache.has(wkey):
				walk_mm = int(_scanner_walk_cache[wkey])
			else:
				walk_mm = _walk_mm(sim, from, sim.layout.passages[id][0], routed)
				_scanner_walk_cache[wkey] = walk_mm
		else:
			walk_mm = _walk_mm(sim, from, sim.layout.passages[id][0], routed)
		if walk_mm >= NEVER_MM:
			continue
		var eta := (
			_cached_scanner_eta(sim, id, walk_mm, p)
			if use_cache
			else sim.station_eta(id, walk_mm, p)
		)
		var cand_ft := sim.layout.security_lanes.is_fast_track(id)
		var take := false
		if best.y == 0:
			take = true
		elif (eta < NEVER) != (best.x < NEVER):
			take = eta < NEVER
		else:
			take = PassengerStations.picks_better_security(
				want_ft, cand_ft, eta, best.y, best_ft, best.x
			)
		if take:
			best = Vector2i(eta, id)
			best_ft = cand_ft
	return best


static func _sync_scanner_cache(sim: PassengerSim) -> void:
	var sig := [
		sim.get_instance_id(),
		sim.tick,
		sim.revision,
		sim.env_revision,
		sim._staff_duty_rev,
	]
	if SecurityForecast._boundary_seq != _scanner_bseq or sig != _scanner_sim_sig:
		_scanner_bseq = SecurityForecast._boundary_seq
		_scanner_sim_sig = sig
		_scanner_walk_cache.clear()
		_scanner_eta_cache.clear()
		_scanner_tl_cache.clear()


static func _cached_scanner_eta(sim: PassengerSim, station: int, walk_mm: int, p: Passenger) -> int:
	if not sim._is_open(station):
		return NEVER
	var join := sim.tick + p.pace_ticks(walk_mm) + 1
	var roller := QueueRipple.pulls_roller(p)
	var self_counted: bool = p.station != 0 and sim.queue_of(p.station).has(p.id)
	var tkey := [station, roller, self_counted, sim.tick >= p.boarding_tick]
	var tl_info: Array
	if _scanner_tl_cache.has(tkey):
		tl_info = _scanner_tl_cache[tkey]
	else:
		var scarce_v := SecurityForecast._boundary_scarce_for(sim, station, p)
		var tl_v := SecurityForecast._get_boundary_timeline(sim, station, scarce_v)
		tl_info = [scarce_v, tl_v]
		_scanner_tl_cache[tkey] = tl_info
	var scarce: bool = tl_info[0]
	var tl: Dictionary = tl_info[1]
	if tl["mode"] == "closed":
		return NEVER
	var base0: SecurityForecast = tl["base0"]
	var active_rank := base0._active.bsearch(p.id)
	var wait_rank := 0
	var wait_id_rank := 0
	if tl["mode"] == "waiting_timeline":
		var wk := PassengerStations.wait_key(p, false)
		for wid: int in base0._waiting:
			if (base0._keys[wid] as Vector2i) < wk:
				wait_rank += 1
			if wid < p.id:
				wait_id_rank += 1
	var ekey := [
		station,
		join,
		scarce,
		active_rank,
		wait_rank,
		wait_id_rank,
		p.carry_on,
		p.liquids,
		p.alarm,
		p.body_resolved,
		p.bag_resolved,
		p.late,
		p.vip,
		roller,
		p.boarding_tick if scarce else 0,
		p.flight_id if scarce else "",
	]
	if _scanner_eta_cache.has(ekey):
		return int(_scanner_eta_cache[ekey])
	var eta := sim.station_eta(station, walk_mm, p)
	_scanner_eta_cache[ekey] = eta
	return eta


## The open exit a passenger at `from` heads for, chosen as
## PassengerGates.choose_exit() chooses it: the shortest walk inside along the
## grid's path, ties to the earlier door in TerminalLayout.open_exits(). Its id
## (x) and that walk in mm (y); x is 0 when no open exit can be walked to.
## With passenger `p`, only the exits it may leave by (PassengerSim.exits_for(),
## its gate's exit with gate desks).
static func nearest_exit(sim: PassengerSim, from: Vector2i, p: Passenger = null) -> Vector2i:
	var best := Vector2i.ZERO
	for door in _exits(sim, p):
		var mm := sim.routes.walk_mm(from, sim.layout.door_cell(sim.grid, door))
		if mm < NEVER_MM and (best.x == 0 or mm < best.y):
			best = Vector2i(door, mm)
	return best


## The exit a passenger at `from` walks out of: its id (x, 0 when there is no
## way), the walk to its cell (y) and its apron walk to the plane (z).
## Unrouted: octile distance to each open exit, the least walk plus apron, ties
## to the earlier door in TerminalLayout.open_exits(). Routed: the exit
## nearest_exit() picks, as the passenger will, and that exit's apron.
static func _exit_of(
	sim: PassengerSim, from: Vector2i, routed: bool, p: Passenger = null
) -> Vector3i:
	if routed:
		var door := nearest_exit(sim, from, p)
		if door.x == 0:
			return Vector3i.ZERO
		return Vector3i(door.x, door.y, sim.files.apron_of(sim, door.x, p)["mm"])
	var best := Vector3i.ZERO
	for door in _exits(sim, p):
		var mm := Passenger.octile_mm(from, sim.layout.door_cell(sim.grid, door))
		var apron: int = sim.files.apron_of(sim, door, p)["mm"]
		if best.x == 0 or mm + apron < best.y + best.z:
			best = Vector3i(door, mm, apron)
	return best


## The open exits `p` may leave by, or every open exit with no passenger.
static func _exits(sim: PassengerSim, p: Passenger) -> Array[int]:
	return sim.exits_for(p) if p != null else sim.layout.open_exits(sim.grid)


## Millimetres from `from` to `to`: octile, or with `routed` the length of
## the grid's path (PassengerSim.routes), NEVER_MM when there is none.
static func _walk_mm(sim: PassengerSim, from: Vector2i, to: Vector2i, routed: bool) -> int:
	if not routed:
		return Passenger.octile_mm(from, to)
	return sim.routes.walk_mm(from, to)
