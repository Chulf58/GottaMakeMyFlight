class_name LateCount
extends RefCounted
## How many passengers of each flight are running late, for the departures
## board's "N running late" pill and self-clearing alert card (decisions
## calm-cozy-default-view-quiet-world-detail-on-ask-soft-statio part 4,
## days-3-5-close-call-drama-ccbc48f5-last-second-save-counter, and
## departures-live-ops-drawer-and-actionable-on-time-hud-stat). A passenger
## counts while Passenger.late holds and its journey is not over, the same test
## the passenger card's "Running late" line makes (PassengerInspect.now_line).

const ALERT_KEY := &"late_runners"

static var _translator := RefCounted.new()
static var _tightest_key := []
static var _tightest_val := {}


## Total running-late passengers across all flights in `counts` (by_flight()).
static func total_late(counts: Dictionary) -> int:
	var total := 0
	for count: int in counts.values():
		total += count
	return total


## {flight id: passengers running late}, flights with nobody late left out.
static func by_flight(sim: PassengerSim) -> Dictionary:
	var counts := {}
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p.late and not p.is_done() and not p.is_arriving():
			counts[p.flight_id] = int(counts.get(p.flight_id, 0)) + 1
	return counts


## "3 running late", or "" for none.
static func text_for(count: int) -> String:
	if count <= 0:
		return ""
	return (
		TranslationServer
		. translate_plural("{count} running late", "{count} running late", count)
		. format({"count": count})
	)


## Tightest active running-late passenger across all flights, or {} when none:
## {"id", "flight", "total"}.
static func tightest_overall(sim: PassengerSim) -> Dictionary:
	return _tightest_overall_impl(sim, false)


## Beat-coherent cached variant for PassengerSim._refresh_late_cache_in_boundary():
## reuses each passenger's transient slack stored within BEAT_TICKS while env/staff/
## flight revisions and stage/station/flight/late/traits match.
static func tightest_overall_cached(sim: PassengerSim) -> Dictionary:
	if SecurityForecast.every_tick:
		return _tightest_overall_impl(sim, false)
	return _tightest_overall_impl(sim, true)


static func _tightest_overall_impl(sim: PassengerSim, use_beat_cache: bool) -> Dictionary:
	if sim == null:
		return {}
	var boundary_active := SecurityForecast._boundary_sim == sim
	var bkey := []
	if boundary_active and not use_beat_cache:
		bkey = [
			SecurityForecast._boundary_seq,
			sim.get_instance_id(),
			sim.tick,
			sim.revision,
			sim.env_revision,
			SecurityForecast.every_tick,
		]
		if bkey == _tightest_key:
			return _tightest_val
	var own_boundary := SecurityForecast._boundary_sim == null
	if own_boundary:
		SecurityForecast.begin_boundary(sim)
	var total := 0
	var best_id := 0
	var best_flight := ""
	var best_slack := 0
	var flights_rev := int(sim.flights._revision) if sim.flights != null else 0
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p == null or p.is_done() or p.is_arriving() or not p.late:
			continue
		total += 1
		var slack := 0
		if use_beat_cache and _has_fresh_slack(sim, p, flights_rev):
			slack = p._late_slack_val
		else:
			var doors_close := (
				sim.flights.doors_close_tick(p.flight_id) if sim.flights != null else -1
			)
			slack = _slack_of(sim, p, doors_close)
			if use_beat_cache:
				store_slack(sim, p, slack)
		if best_id == 0 or slack < best_slack or (slack == best_slack and p.id < best_id):
			best_id = p.id
			best_flight = p.flight_id
			best_slack = slack
	if own_boundary:
		SecurityForecast.end_boundary()
	var out := {} if total == 0 else {"id": best_id, "flight": best_flight, "total": total}
	if boundary_active and not use_beat_cache:
		_tightest_key = bkey
		_tightest_val = out
	return out


static func _traits_sig(p: Passenger) -> int:
	return (p.carry_on << 3) | (int(p.liquids) << 2) | (int(p.alarm) << 1) | int(p.vip)


static func _has_fresh_slack(sim: PassengerSim, p: Passenger, flights_rev: int) -> bool:
	if p._late_slack_tick < 0 or sim.tick < p._late_slack_tick:
		return false
	if sim.tick - p._late_slack_tick >= PassengerSim.BEAT_TICKS:
		return false
	return (
		p._late_slack_env_rev == sim.env_revision
		and p._late_slack_duty_rev == sim._staff_duty_rev
		and p._late_slack_flights_rev == flights_rev
		and p._late_slack_stage == p.stage
		and p._late_slack_station == p.station
		and p._late_slack_flight == p.flight_id
		and p._late_slack_late == p.late
		and p._late_slack_traits == _traits_sig(p)
		and p._late_slack_boarding == (sim.tick >= p.boarding_tick)
	)


static func store_slack(sim: PassengerSim, p: Passenger, slack: int) -> void:
	p._late_slack_tick = sim.tick
	p._late_slack_val = slack
	p._late_slack_env_rev = sim.env_revision
	p._late_slack_duty_rev = sim._staff_duty_rev
	p._late_slack_flights_rev = int(sim.flights._revision) if sim.flights != null else 0
	p._late_slack_stage = p.stage
	p._late_slack_station = p.station
	p._late_slack_flight = p.flight_id
	p._late_slack_late = p.late
	p._late_slack_traits = _traits_sig(p)
	p._late_slack_boarding = sim.tick >= p.boarding_tick


## Self-clearing AlertBoard cause for running-late passengers when the
## Departures drawer is hidden; empty when nobody is late.
static func alert_cause(sim: PassengerSim, flights: FlightSim) -> Array[Dictionary]:
	var info := tightest_overall(sim)
	if info.is_empty():
		return []
	var pid: int = info["id"]
	var flight_id: String = info["flight"]
	var total: int = info["total"]
	var p := sim.get_passenger(pid)
	var targets: Array[Vector3] = []
	if p != null and sim.grid != null:
		var at := sim.world_position(p)
		targets.append(Vector3(at.x, 0.0, at.z))
	return [
		{
			"key": ALERT_KEY,
			"title": text_for(total),
			"detail": _late_detail(flights, flight_id),
			"targets": targets,
			"flight": flight_id,
			"show_after": 0,
			"clear_after": 0,
		}
	]


static func _late_detail(flights: FlightSim, flight_id: String) -> String:
	if flights != null:
		var parts := FlightLabel.parts(flights, true, flight_id)
		if not parts.is_empty():
			if parts[1] != "":
				return _translator.tr("{time} {destination} · Click to follow").format(
					{"time": parts[0], "destination": parts[1]}
				)
			return _translator.tr("{time} {flight} · Click to follow").format(
				{"time": parts[0], "flight": FlightResultPanel.flight_title(flight_id)}
			)
	return _translator.tr("{flight} · Click to follow").format(
		{"flight": FlightResultPanel.flight_title(flight_id)}
	)


## Id of the tightest active running-late passenger on `flight_id`, or 0 for
## none: lowest remaining forecast slack (doors_close - arrival), ties broken by
## lowest passenger id.
static func tightest_passenger(sim: PassengerSim, flight_id: String) -> int:
	if sim == null or flight_id == "":
		return 0
	var own_boundary := SecurityForecast._boundary_sim == null
	if own_boundary:
		SecurityForecast.begin_boundary(sim)
	var doors_close := sim.flights.doors_close_tick(flight_id) if sim.flights != null else -1
	var best_id := 0
	var best_slack := 0
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if (
			p == null
			or p.is_done()
			or p.is_arriving()
			or not p.late
			or p.flight_id != flight_id
			or p.stage == Passenger.Stage.ON_BUS
		):
			continue
		var slack := _slack_of(sim, p, doors_close)
		if best_id == 0 or slack < best_slack or (slack == best_slack and p.id < best_id):
			best_id = p.id
			best_slack = slack
	if own_boundary:
		SecurityForecast.end_boundary()
	return best_id


static func _slack_of(sim: PassengerSim, p: Passenger, doors_close: int) -> int:
	if doors_close < 0 or StageKinds.leg(p.stage) == StageKinds.Leg.VISIT:
		return -JourneyForecast.NEVER
	var arrival := JourneyForecast.arrival_tick(sim, p)
	if arrival >= JourneyForecast.NEVER:
		return -JourneyForecast.NEVER
	return doors_close - arrival
