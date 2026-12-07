class_name VisitForecast
extends RefCounted
## The forecast every facility visit is admitted and abandoned by (decision
## toilet-design-queue-free-reservable-stalls-per-stall-daily-u, point 3). A
## visit is described by how long it keeps the passenger from now
## (`duration`), the cell it sets off from afterwards (`cell`), the ticks it
## takes to set off there (`delay`, such as standing up) and the stage the
## journey resumes at (`resume`, TO_SECURITY landside, TO_GATE airside).
##
## The journey after the visit is forecast on the grid's real routes
## (JourneyForecast.arrival_from() routed): the walk to a scanner and the walk
## to the exit follow paths, not octile distance, so a wall that makes the way
## out longer than the straight line is counted and a detour cannot admit a
## visit that would make the passenger miss. A scanner or exit with no path to
## it does not count; with none left there is no way to the plane (NEVER).
##
## The deadline is the last tick the passenger can set off from `cell` and
## still arrive MARGIN_TICKS before the doors close. The doors close before
## passengers step, so it is strictly before the closing tick.
##
## Not covered: before boarding, a guest resuming TO_GATE first takes a gate
## seat and stands up from it at boarding; the forecast walks it straight from
## `cell` to the exit, as JourneyForecast does for a passenger with no seat.

## Ticks a visit must leave spare before the doors close. Its own tuning value,
## kept above JourneyForecast.RUN_ON_SLACK so a passenger who leaves on the
## deadline still walks.
const MARGIN_TICKS := 100
## How many times leave_ticks() takes the boarding file wait again.
const FILE_TRIES := 4

static var _boundary_sim: PassengerSim
static var _boundary_cache: Dictionary = {}
static var _boundary_wait_ids: Array[int] = []
static var _boundary_sec_ids: Array[int] = []
static var _boundary_plane_ids: Dictionary = {}


## Starts a tick-boundary memoization scope for leave_ticks(). Within the
## boundary nothing mutates sim/staff/flights/grid state.
static func begin_boundary(sim: PassengerSim) -> void:
	end_boundary()
	_boundary_sim = sim
	if sim == null:
		return
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			_boundary_wait_ids.append(p.id)
		var leg := StageKinds.leg(p.stage)
		if leg == StageKinds.Leg.SECURITY and p.station != 0:
			_boundary_sec_ids.append(p.id)
	_boundary_wait_ids.sort()
	_boundary_sec_ids.sort()


## Ends the boundary started by begin_boundary().
static func end_boundary() -> void:
	_boundary_sim = null
	_boundary_cache.clear()
	_boundary_wait_ids.clear()
	_boundary_sec_ids.clear()
	_boundary_plane_ids.clear()


## The tick `p` would reach the plane door, at a walk, after a visit that
## keeps it `duration` ticks from now and then sets off from `cell` after
## `delay` more, with the boarding wait counted once.
static func arrival(
	sim: PassengerSim,
	p: Passenger,
	duration: int,
	cell: Vector2i,
	delay: int,
	resume: Passenger.Stage
) -> int:
	var after := _leaving(p, cell, resume)
	var leave := sim.tick + duration + delay
	return mini(JourneyForecast.arrival_from(sim, after, leave, true), JourneyForecast.NEVER)


## Ticks from starting to set off at `cell` (the `delay` included) to the
## plane door, with no boarding wait but with the wait in the boarding files
## behind the walkers known now (BoardingFiles.queued()) when setting off as
## late as the margin allows. Setting off earlier can put more walkers ahead,
## so that latest start is moved back by the wait and the wait taken again,
## up to FILE_TRIES times.
static func leave_ticks(
	sim: PassengerSim, p: Passenger, cell: Vector2i, delay: int, resume: Passenger.Stage
) -> int:
	var cache_key: Variant = null
	if _boundary_sim == sim:
		cache_key = _boundary_key(sim, p, cell, resume)
		if _boundary_cache.has(cache_key):
			return mini(int(_boundary_cache[cache_key]) + delay, JourneyForecast.NEVER)
	var after := _leaving(p, cell, resume)
	after.boarding_tick = 0
	var own := JourneyForecast.own_times(sim, after, 0, true)
	if own.is_empty():
		if cache_key != null:
			_boundary_cache[cache_key] = JourneyForecast.NEVER
		return JourneyForecast.NEVER
	var ticks := int(own["plane_tick"])
	if ticks >= JourneyForecast.NEVER:
		if cache_key != null:
			_boundary_cache[cache_key] = JourneyForecast.NEVER
		return JourneyForecast.NEVER
	var base_enter := int(own.get("enter_tick", -1))
	var base_leave := maxi(base_enter, 0)
	var latest := sim.flights.doors_close_tick(p.flight_id) - MARGIN_TICKS - ticks
	var wait := 0
	for i in FILE_TRIES:
		var leave := latest - wait
		var shifted := own
		if leave < 0 or base_enter < 0:
			shifted = JourneyForecast.own_times(sim, after, leave, true)
		else:
			var shift := maxi(leave + base_leave, 0) - base_leave
			if shift != 0:
				shifted = own.duplicate()
				shifted["plane_tick"] = int(own["plane_tick"]) + shift
				if int(own["door_tick"]) >= 0:
					shifted["door_tick"] = int(own["door_tick"]) + shift
				shifted["enter_tick"] = base_leave + shift
		var arr := mini(sim.files.queued(sim, after, shifted), JourneyForecast.NEVER)
		var queued := arr - leave - ticks
		if queued <= wait:
			break
		wait = queued
	var core := mini(ticks + wait, JourneyForecast.NEVER)
	if cache_key != null:
		_boundary_cache[cache_key] = core
	return mini(core + delay, JourneyForecast.NEVER)


static func _has_sorted_id(ids: Array[int], target: int) -> bool:
	var idx := ids.bsearch(target)
	return idx < ids.size() and ids[idx] == target


static func _boundary_key(
	sim: PassengerSim, p: Passenger, cell: Vector2i, resume: Passenger.Stage
) -> Array:
	var known_ids: Array[int] = _boundary_plane_ids.get("all", [] as Array[int])
	if not _boundary_plane_ids.has("all"):
		known_ids = []
		for e: Dictionary in sim.files.known(sim):
			known_ids.append(int(e["id"]))
		known_ids.sort()
		_boundary_plane_ids["all"] = known_ids
	var has_roller := ParkRecovery.has_roller(p)
	var sec_end := p.service_end if resume == Passenger.Stage.TO_SECURITY else 0
	var personal: bool = (
		p.seat_object != 0
		or sim.files.holds(p.id)
		or sim.gates.seats.has(p.id)
		or sim.standing.spot_of(p.id) != StandingSpots.NO_SPOT
		or sim.standing.reserved_of(p.id) != StandingSpots.NO_SPOT
		or PassengerStations.is_seeking(sim, p, false)
		or _has_sorted_id(_boundary_wait_ids, p.id)
		or _has_sorted_id(_boundary_sec_ids, p.id)
		or _has_sorted_id(known_ids, p.id)
		or sim._by_id.get(p.id) != p
	)
	if personal:
		return [
			"id",
			p.id,
			p.flight_id,
			p.boarding_tick,
			sec_end,
			cell,
			resume,
			p.cleared,
			p.carry_on,
			has_roller,
			p.variant,
			p.liquids,
			p.alarm,
			p.body_resolved,
			p.bag_resolved,
		]
	var sec_rank := Vector2i.ZERO
	if not p.cleared and resume == Passenger.Stage.TO_SECURITY:
		sec_rank = Vector2i(_boundary_wait_ids.bsearch(p.id), _boundary_sec_ids.bsearch(p.id))
	return [
		p.flight_id,
		p.boarding_tick,
		sec_end,
		cell,
		resume,
		p.cleared,
		p.carry_on,
		has_roller,
		p.variant,
		p.liquids,
		p.alarm,
		p.body_resolved,
		p.bag_resolved,
		sec_rank,
		known_ids.bsearch(p.id),
	]


## The last tick `p` can start to set off at `cell` and arrive MARGIN_TICKS
## before its doors close.
static func deadline(
	sim: PassengerSim, p: Passenger, cell: Vector2i, delay: int, resume: Passenger.Stage
) -> int:
	if p.is_arriving():
		return JourneyForecast.NEVER
	return (
		sim.flights.doors_close_tick(p.flight_id)
		- MARGIN_TICKS
		- leave_ticks(sim, p, cell, delay, resume)
	)


## The deadline of a visit under way, forecast again with the queues and
## stations as they are now: the earlier of setting off from `cell` (after
## `delay`) and leaving at once, with no delay, from where `p` stands.
static func live_deadline(
	sim: PassengerSim, p: Passenger, cell: Vector2i, delay: int, resume: Passenger.Stage
) -> int:
	if p.is_arriving():
		return JourneyForecast.NEVER
	var from_cell := deadline(sim, p, cell, delay, resume)
	if p.at == cell:
		return from_cell
	return mini(from_cell, deadline(sim, p, p.at, 0, resume))


## Whether an arrival forecast leaves the margin before `p`'s doors close.
static func admits(sim: PassengerSim, p: Passenger, arrival_tick: int) -> bool:
	if p.is_arriving():
		return true
	return arrival_tick + MARGIN_TICKS <= sim.flights.doors_close_tick(p.flight_id)


## `p` as it will be after the visit: standing at `cell`, in `resume`, with no
## station chosen yet.
static func _leaving(p: Passenger, cell: Vector2i, resume: Passenger.Stage) -> Passenger:
	var after := Passenger.new()
	after.id = p.id
	# The body decides whether a roller fits beside a gate chair
	# (GateRoller.walled_tight()), which the security forecast asks of it.
	after.variant = p.variant
	after.flight_id = p.flight_id
	after.boarding_tick = p.boarding_tick
	after.cleared = p.cleared
	# Security forecasts this passenger as the candidate, with its carry-on.
	after.carry_on = p.carry_on
	after.liquids = p.liquids
	after.alarm = p.alarm
	after.body_resolved = p.body_resolved
	after.bag_resolved = p.bag_resolved
	after.stage = resume
	after.at = cell
	after.clear_path()
	return after
