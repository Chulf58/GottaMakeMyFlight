class_name GateCapacity
extends RefCounted
## Gate places held for passengers on their way through security (decision
## gate-full-design-passengers-reserve-a-gate-seat-or-standing), so a passenger
## is never cleared with nowhere to go and held passengers never stack on the
## security exit cell.
##
## - A security queue front is admitted only once it has reserved a gate seat
##   or a standing spot, chosen from its station's exit cell as a cleared
##   passenger chooses there: a free seat within GateReach.NEAR_CELLS of its
##   gate desk (any seat with no gate desk) in the exit's route region, else
##   the first spot StandingSpots.free_nearest() gives (roller spacing
##   included). A front whose boarding has opened needs none: it leaves by the
##   boarding files. With no place it waits on its lane cell, stuck GATE_FULL.
## - Fronts ready on the same tick are admitted earliest boarding tick first,
##   then by station id (admit_all()). A passenger behind a later flight's
##   front can miss; that miss is a crowding miss (miss_cause()).
## - A passenger in security whose place an edit removed reserves again from
##   its station's exit on each tick, before the fronts; SecurityRuntime clears
##   nobody without a place, so it waits inside security, shown on the HUD.
## - On clearance the reservation becomes the seat or spot claim and the
##   passenger walks there (on_cleared()). Leaving security any other way gives
##   it up (stage_set()).
##
## Seat reservations are kept here (passenger id -> seat key) and spot
## reservations in StandingSpots (reserve()); both are saved under
## "gate_places" (to_list()). SecurityForecast replays the admissions against
## a copy (copy()), every competing station at once, whenever the free room
## could run out before the passenger it forecasts is cleared (scarce()).

const DISTANT_MIN_SIT_TICKS := 40
const DISTANT_RETURN_MARGIN_TICKS := 60

## Passenger id -> the key of the gate seat reserved for it (TerminalLayout).
var seats := {}
## A copy for SecurityForecast holds its own claims and its sim.
var _copy := false
var _sim: PassengerSim
var _spots: StandingSpots
var _seat_claims := {}
## The last scarce() answer and what it was worked out from.
var _scarce_key := []
var _scarce := false


## A copy whose reservations and claims a replay can change (SecurityForecast).
func copy(sim: PassengerSim) -> GateCapacity:
	var out := GateCapacity.new()
	out._copy = true
	out._sim = sim
	out._spots = sim.standing.copied()
	out._seat_claims = sim._seat_claims.duplicate()
	out.seats = seats.duplicate()
	return out


## Whether `p` may be cleared: its boarding is open on `host`'s tick, or it
## holds a reserved seat or spot that is still there (holds_place()) and can
## be walked to from its station's exit cell, where it is cleared: both in one
## route region (StandingSpots.region_of(), the cells joined by the steps
## passengers path over).
func placed(p: Passenger, host: Object) -> bool:
	if host.tick >= p.boarding_tick:
		return true
	var target := _target(host, p)
	var spots := _spots_of(host)
	var region := spots.region_of(_exit_of(_sim_of(host), p))
	return target != Passenger.NO_CELL and region >= 0 and spots.region_of(target) == region


## Where `p` is cleared: its security station's exit cell, or where it
## stands without a station.
static func _exit_of(sim: PassengerSim, p: Passenger) -> Vector2i:
	return sim.security.exit_cell(p.station) if p.station != 0 else p.at


## Whether `p`'s boarding is open, or it holds a reserved seat or spot that is
## still there; no path is looked for.
func holds_place(p: Passenger, host: Object) -> bool:
	return host.tick >= p.boarding_tick or _target(host, p) != Passenger.NO_CELL


## The cell `p` walks to for its reserved seat (the seat's access cell) or
## spot, or NO_CELL when it holds none or an edit removed it or walled it
## tight (_reserved_seat()).
func _target(host: Object, p: Passenger) -> Vector2i:
	var spots := _spots_of(host)
	var spot := spots.reserved_of(p.id)
	if spot != StandingSpots.NO_SPOT and spots.spots.has(spot):
		return spots.cell_of(spot)
	var seat := _reserved_seat(host, p)
	return Passenger.NO_CELL if seat.is_empty() else seat["front"]


## The gate seat reserved for `p`, or empty when it holds none, an edit removed
## it, or walls built since leave no room beside its front for the guest's
## lying roller (GateRoller.walled_tight(): such a chair is never given to a
## roller guest, so the reservation is a lost place, recovered like a removed
## seat; decision a-roller-guest-is-never-given-a-gate-chair-walled-tight-on-b).
func _reserved_seat(host: Object, p: Passenger) -> Dictionary:
	var key: String = seats.get(p.id, "")
	if key == "":
		return {}
	var sim := _sim_of(host)
	for seat in sim.layout.seats:
		if seat["key"] == key:
			return {} if GateRoller.walled_tight(sim, p, seat) else seat
	return {}


## Every passenger inside the security `stations` of `host` whose boarding has
## not opened and who cannot be cleared to its place (placed()) gives that
## place up, and then each reserves again from its station's exit, earliest
## boarding tick first, then by id. Runs before the stations advance, so no one is cleared
## on a place an edit removed.
static func recover_all(
	host: Object, runtime: SecurityRuntime, stations: Array[int], places: GateCapacity
) -> void:
	if places == null:
		return
	var lost := []
	for station in stations:
		for id: int in runtime.record_of(station).get("admitted", []):
			var inside: Passenger = host.get_passenger(id)
			if not places.placed(inside, host):
				lost.append([inside.boarding_tick, id])
	lost.sort()
	# Every lost place is given up before anyone reserves, so a later
	# passenger's dead reservation never keeps a place from an earlier one.
	for entry: Array in lost:
		places.seats.erase(entry[1])
		places._spots_of(host).unreserve(entry[1])
	for entry: Array in lost:
		var inside: Passenger = host.get_passenger(entry[1])
		places.reserve(host, inside, _exit_of(places._sim_of(host), inside))


## Reserves a free gate seat, else a free standing spot, for `p` as if it
## stood on `from` (its station's exit); false when there is none.
func reserve(host: Object, p: Passenger, from: Vector2i) -> bool:
	var sim := _sim_of(host)
	var spots := _spots_of(host)
	var near := PassengerGates.gate_cells(sim, p)
	var region := spots.region_of(from)
	var taken := _seat_claims_of(host)
	var held := {}
	for key: String in seats.values():
		held[key] = true
	var free_near := []
	var free_distant := []
	for seat in sim.layout.seats:
		if taken.has(seat["key"]) or held.has(seat["key"]):
			continue
		if region < 0 or spots.region_of(seat["front"]) != region:
			continue
		# No room beside its front for this guest's lying roller.
		if GateRoller.walled_tight(sim, p, seat):
			continue
		var reach := GateReach.cells_from(seat["cell"], near)
		if near.is_empty() or reach <= GateReach.NEAR_CELLS:
			free_near.append(
				[reach, Passenger.octile_mm(from, seat["front"]), free_near.size(), seat["key"]]
			)
		elif can_borrow_distant(sim, p, from, seat, host.tick):
			free_distant.append(
				[Passenger.octile_mm(from, seat["front"]), reach, free_distant.size(), seat["key"]]
			)
	if not free_near.is_empty():
		free_near.sort()
		seats[p.id] = free_near[0][3]
		return true
	if not free_distant.is_empty():
		free_distant.sort()
		seats[p.id] = free_distant[0][3]
		return true
	var roller := ParkRecovery.has_roller(p)
	var open := spots.first_free(from, near, roller)
	if open == StandingSpots.NO_SPOT:
		return false
	spots.reserve(p.id, open, roller)
	return true


## Admits the ready queue fronts of the security `stations` of `host` (a
## PassengerSim, or a SecurityForecast replaying a copy), earliest boarding
## tick first, then by station id. `queues`, `cells` and `opens` are by
## station; `places` is the allocator, or null to admit without one.
static func admit_all(
	host: Object,
	runtime: SecurityRuntime,
	stations: Array[int],
	queues: Dictionary,
	cells: Dictionary,
	opens: Dictionary,
	places: GateCapacity
) -> void:
	var fronts := []
	for station in stations:
		if runtime.admit_return(station):
			continue
		var lane: Array = queues[station].get("lane", [])
		while opens[station] and not lane.is_empty():
			var head: Passenger = host.get_passenger(lane[0])
			if head == null or head.stage != Passenger.Stage.SECURITY_QUEUE:
				runtime.admit_front(station, queues[station])
			else:
				break
		var front := runtime.ready_front(station, queues[station], cells[station], opens[station])
		if front != null:
			fronts.append([front.boarding_tick, station, front.id])
	fronts.sort()
	for entry: Array in fronts:
		var front: Passenger = host.get_passenger(entry[2])
		var exit := runtime.exit_cell(entry[1])
		if places == null or places.placed(front, host) or places.reserve(host, front, exit):
			front.stuck = Passenger.Stuck.NONE
			runtime.admit_front(entry[1], queues[entry[1]])
		else:
			front.stuck = Passenger.Stuck.GATE_FULL


## The sim's tick of admissions: every security station of `sim`.
func admit(sim: PassengerSim) -> void:
	var stations := _stations(sim)
	var queues := {}
	var opens := {}
	for station in stations:
		queues[station] = sim._queue(station)
		opens[station] = sim._is_open(station)
	admit_all(sim, sim.security, stations, queues, sim.layout.lanes, opens, self)


## The sim's recover_all(), before its stations advance.
func recover(sim: PassengerSim) -> void:
	recover_all(sim, sim.security, _stations(sim), self)


static func _stations(sim: PassengerSim) -> Array[int]:
	var stations: Array[int] = []
	stations.assign(sim.layout.passages.keys())
	stations.sort()
	return stations


## `p` was cleared at its station's exit: once its reserved seat or spot and a
## path there are found (SecurityRuntime cleared it only with placed()), the
## reservation becomes the seat or spot claim and it walks there. With boarding
## open the reservation is given up, and the passenger heads for the exit.
func on_cleared(sim: PassengerSim, p: Passenger) -> void:
	var spot := sim.standing.reserved_of(p.id)
	if sim.tick < p.boarding_tick:
		var seat := _reserved_seat(sim, p)
		if not seat.is_empty():
			if (
				is_distant_seat(sim, p, seat["cell"])
				and not can_borrow_distant(sim, p, p.at, seat, sim.tick)
			):
				seats.erase(p.id)
				p.stage_tick = sim.tick
				to_spot(sim, p)
				return
			# Round the other chair fronts, in at its own (GateRowWalk).
			var to_seat: Array[Vector2i] = [p.at]
			if p.at != seat["front"]:
				to_seat = GateRowWalk.path(sim, p.at, seat["front"], seat["cell"])
			if not to_seat.is_empty():
				seats.erase(p.id)
				_take_seat(sim, p, seat, to_seat)
				return
		if spot != StandingSpots.NO_SPOT and sim.standing.spots.has(spot):
			var to_spot := _path(sim, p.at, sim.standing.cell_of(spot))
			if not to_spot.is_empty():
				sim.standing.claim(p.id, spot, ParkRecovery.has_roller(p))
				p.set_path(to_spot)
				if not PassengerGates.gate_cells(sim, p).is_empty() or sim.layout.seats.is_empty():
					PassengerThoughts.no_seats(p, sim.tick)
				return
	seats.erase(p.id)
	sim.standing.unreserve(p.id)


## A stage change gives up the reservation of a passenger leaving security
## other than by clearance (sent back, missed).
func stage_set(sim: PassengerSim, p: Passenger, stage: Passenger.Stage) -> void:
	if stage != Passenger.Stage.SECURITY:
		seats.erase(p.id)
		sim.standing.unreserve(p.id)


## Passengers waiting for a gate place: held on the way to the gate
## (StandingSpots.is_held()), a queue front stuck GATE_FULL, or inside
## security with no place. The HUD shows it (AlertSources.gate_full()).
func shortage(sim: PassengerSim) -> Array[int]:
	var out: Array[int] = []
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		var inside := p.stage == Passenger.Stage.SECURITY and not holds_place(p, sim)
		if (
			not p.is_done()
			and (p.stuck == Passenger.Stuck.GATE_FULL or inside or sim.standing.is_held(p))
		):
			out.append(id)
	return out


## Whether a forecast for `target` at `station` must replay the gate places:
## a dry run on a copy of the standing spots cannot reserve a spot from the
## station's exit for every passenger who may take a place before `target`
## is cleared (each with its own roller or none, rollers first, seats left
## out), and then one more a roller could take. Those passengers hold no seat,
## spot or reservation, and their boarding has not opened: at `station` the
## ones queued ahead of `target` (all of its queue and walkers when `target`
## is not queued there yet), at another station the ones in its lane, and
## every cleared one. Otherwise no admission is taken to wait for a place, and
## the replay plays the station alone.
func scarce(sim: PassengerSim, station: int, target: Passenger) -> bool:
	var queue := sim.queue_of(station) + sim.holding_of(station)
	var mine := queue.find(target.id)
	var rollers := int(ParkRecovery.has_roller(target))
	var plain := 1 - rollers
	for id in sim.passenger_ids():
		var p := sim.get_passenger(id)
		if p.is_done() or id == target.id or sim.tick >= p.boarding_tick or p.seat_object != 0:
			continue
		if sim.standing.spot_of(id) != StandingSpots.NO_SPOT or holds_place(p, sim):
			continue
		var counts := p.cleared
		if p.stage == Passenger.Stage.SECURITY:
			counts = true
		elif p.station == station:
			var at := queue.find(id)
			counts = mine < 0 or (at >= 0 and at < mine)
		elif p.station != 0:
			counts = sim.queue_of(p.station).has(id)
		if counts and ParkRecovery.has_roller(p):
			rollers += 1
		elif counts:
			plain += 1
	var key := [sim.standing.revision, sim.tick, sim.security.exit_cell(station), rollers, plain]
	if key != _scarce_key:
		_scarce_key = key
		_scarce = _dry_run(sim.standing.copied(), key[2], rollers, plain)
	return _scarce


## Whether `spots` cannot hold `rollers` + 1 roller passengers and `plain`
## plain ones reserving from `from` one after another.
static func _dry_run(spots: StandingSpots, from: Vector2i, rollers: int, plain: int) -> bool:
	for i in rollers + plain + 1:
		var roller := i < rollers or i == rollers + plain
		var spot := spots.first_free(from, [], roller)
		if spot == StandingSpots.NO_SPOT:
			return true
		spots.reserve(-1 - i, spot, roller)
	return false


## The cause recorded for `p` missing its flight: CROWDED when a full gate
## held it (stuck GATE_FULL, or queued behind such a front) or people traffic
## at boarding did (decision a-late-passenger-held-up-by-people-traffic-at-
## boarding-misse), else its stuck status.
static func miss_cause(sim: PassengerSim, p: Passenger) -> Passenger.Stuck:
	if p.stuck == Passenger.Stuck.GATE_FULL:
		return Passenger.Stuck.CROWDED
	if p.stuck != Passenger.Stuck.NONE:
		return p.stuck
	if sim.files.was_delayed(p.id):
		return Passenger.Stuck.CROWDED
	if p.stage == Passenger.Stage.SECURITY_QUEUE and p.station != 0:
		var lane := sim.queue_of(p.station)
		if not lane.is_empty() and sim.get_passenger(lane[0]).stuck == Passenger.Stuck.GATE_FULL:
			return Passenger.Stuck.CROWDED
	return Passenger.Stuck.NONE


## The reservations for a save, in passenger id order.
func to_list(sim: PassengerSim) -> Array:
	var by_passenger := sim.standing.reservations()
	for id: int in seats:
		by_passenger[id] = seats[id]
	var ids: Array = by_passenger.keys()
	ids.sort()
	var out := []
	for id: int in ids:
		var place: Variant = by_passenger[id]
		var kind := "seat" if place is String else "spot"
		out.append({"passenger": id, kind: place})
	return out


## Saved reservations checked against the loaded passengers `by_id`, `sim`'s
## layout (rebuilt from the loaded grid), the derived `spots` and the saved
## standing `claims` (passenger -> spot): {"seats": {id: key}, "spots": {id:
## spot}} or {"error": text}. Each names a passenger inside security and not
## cleared, at most once, and one seat that exists and nobody sits in or one
## spot that exists and nobody claims, each at most once. The standing claims
## and the spot reservations together keep the roller spacing
## (spacing_problem()).
static func checked(
	list: Variant, by_id: Dictionary, sim: PassengerSim, spots: StandingSpots, claims: Dictionary
) -> Dictionary:
	if typeof(list) != TYPE_ARRAY:
		return {"error": "gate_places must be a list"}
	var keys := {}
	var sat := {}
	for seat in sim.layout.seats:
		keys[seat["key"]] = true
		for p: Passenger in by_id.values():
			if p.seat_object == seat["object_id"] and p.seat_cell == seat["cell"]:
				sat[seat["key"]] = true
	var claimed := {}
	for id: int in claims:
		claimed[claims[id]] = true
	var out := {"seats": {}, "spots": {}}
	var taken := {}
	for entry: Variant in list:
		if (
			typeof(entry) != TYPE_DICTIONARY
			or (entry as Dictionary).size() != 2
			or not WholeNumber.is_whole(entry.get("passenger"))
			or not (
				typeof(entry.get("seat")) == TYPE_STRING or WholeNumber.is_whole(entry.get("spot"))
			)
		):
			return {"error": "gate place %s is malformed" % str(entry).left(80)}
		var id := int(entry["passenger"])
		var p: Passenger = by_id.get(id)
		if p == null or p.stage != Passenger.Stage.SECURITY or p.cleared:
			return {"error": "passenger %d cannot hold a gate place" % id}
		if out["seats"].has(id) or out["spots"].has(id):
			return {"error": "passenger %d holds two gate places" % id}
		if entry.has("seat"):
			var key: String = entry["seat"]
			if not keys.has(key) or sat.has(key) or taken.has(key):
				return {"error": "gate seat %s is unknown or taken" % key}
			taken[key] = true
			out["seats"][id] = key
		else:
			var spot := int(entry["spot"])
			if not spots.spots.has(spot) or claimed.has(spot) or taken.has(spot):
				return {"error": "gate spot %d is unknown or taken" % spot}
			taken[spot] = true
			out["spots"][id] = spot
	var problem := spacing_problem(spots, claims, out["spots"], by_id)
	if problem != "":
		return {"error": problem}
	return out


## Why the standing `claims` and spot `reservations` (passenger -> spot) of
## the passengers `by_id` break the roller spacing, or "": each is taken on a
## copy of `spots` in a fixed order (claims, then reservations, each by
## passenger id), and each must be free there for its holder's roller state
## (StandingSpots.is_free()), the rule every live claim and reservation passed.
static func spacing_problem(
	spots: StandingSpots, claims: Dictionary, reservations: Dictionary, by_id: Dictionary
) -> String:
	var check := spots.copied()
	check.restore({})
	for reserved in [false, true]:
		var held: Dictionary = reservations if reserved else claims
		var ids: Array = held.keys()
		ids.sort()
		for id: int in ids:
			var roller := by_id.has(id) and ParkRecovery.has_roller(by_id[id])
			if not check.is_free(held[id], roller):
				return "passenger %d stands too close to a roller at spot %d" % [id, held[id]]
			if reserved:
				check.reserve(id, held[id], roller)
			else:
				check.claim(id, held[id], roller)
	return ""


## Replaces the reservations with checked()'s, into `spots` (the loaded
## StandingSpots); `by_id` says which passengers have a roller.
func restore(state: Dictionary, spots: StandingSpots, by_id: Dictionary) -> void:
	seats = (state["seats"] as Dictionary).duplicate()
	for id: int in state["spots"]:
		spots.reserve(id, state["spots"][id], ParkRecovery.has_roller(by_id[id]))


## No seat on the way to the gate: a free seat first, else the nearest free
## standing spot (StandingSpots), walked to and then stood on. With neither the
## passenger is held where it is (StandingSpots.is_held()) and tries again on
## the tick it got here and the next (after a VisitHandBack or edit), then once
## a beat after.
static func to_spot(sim: PassengerSim, p: Passenger) -> void:
	var spot := sim.standing.spot_of(p.id)
	if spot == StandingSpots.NO_SPOT:
		if sim.tick - p.stage_tick > 1 and not sim._retry_now(p):
			return
		if claim_seat(sim, p):
			return
		spot = _claim_spot(sim, p)
		if spot == StandingSpots.NO_SPOT:
			p.clear_path()
			return
	if p.is_moving():
		return
	if p.at == sim.standing.cell_of(spot):
		# The way it came in, for its queue stand's facing (ParkSide.stand_face()).
		var walked := p.path_index > 0 and p.path_index < p.path.size()
		p.stand_from = p.path[p.path_index - 1] if walked else Passenger.NO_CELL
		p.clear_path()
		sim._set_stage(p, Passenger.Stage.STANDING)
	else:
		# Its path ended elsewhere (an edit): plan again on the next beat.
		sim.standing.release(p.id)
		p.stand_from = Passenger.NO_CELL


## A standing passenger takes a freed gate seat on its beat, which gives up
## its spot.
static func seat_from_spot(sim: PassengerSim, p: Passenger) -> void:
	if sim.standing.spot_of(p.id) == StandingSpots.NO_SPOT or not sim._retry_now(p):
		return
	if claim_seat(sim, p):
		sim.standing.release(p.id)
		p.stand_from = Passenger.NO_CELL
		sim._set_stage(p, Passenger.Stage.TO_GATE)


## The free seats nearest the passenger's gate desk first, none farther than
## GateReach.NEAR_CELLS from it, then the nearest to the passenger; with no gate
## desk (no gates, or a flight without a gate) the nearest to the passenger. A
## seat reserved for a passenger in security is not free, nor, for a guest with
## a roller, one walled tight (GateRoller.walled_tight()).
static func claim_seat(sim: PassengerSim, p: Passenger) -> bool:
	var near := PassengerGates.gate_cells(sim, p)
	var held := {}
	for key: String in sim.gates.seats.values():
		held[key] = true
	var free_near: Array = []
	var free_distant: Array = []
	for seat in sim.layout.seats:
		if sim._seat_claims.has(seat["key"]) or held.has(seat["key"]):
			continue
		if GateRoller.walled_tight(sim, p, seat):
			continue
		var reach := GateReach.cells_from(seat["cell"], near)
		if near.is_empty() or reach <= GateReach.NEAR_CELLS:
			free_near.append(
				[reach, Passenger.octile_mm(p.at, seat["front"]), free_near.size(), seat]
			)
		elif can_borrow_distant(sim, p, p.at, seat, sim.tick):
			free_distant.append(
				[Passenger.octile_mm(p.at, seat["front"]), reach, free_distant.size(), seat]
			)
	free_near.sort()
	for i in mini(free_near.size(), PassengerSim.SEAT_TRIES):
		var seat: Dictionary = free_near[i][3]
		# Round the other chair fronts, in at its own (GateRowWalk).
		var path := GateRowWalk.path(sim, p.at, seat["front"], seat["cell"])
		if path.is_empty():
			continue
		_take_seat(sim, p, seat, path)
		return true
	free_distant.sort()
	for i in mini(free_distant.size(), PassengerSim.SEAT_TRIES):
		var seat: Dictionary = free_distant[i][3]
		var path := GateRowWalk.path(sim, p.at, seat["front"], seat["cell"])
		if path.is_empty():
			continue
		_take_seat(sim, p, seat, path)
		return true
	return false


## Claims the nearest free spot that `p` has a path to (StandingSpots.TRIES
## nearest tried) and commits that path; NO_SPOT when none.
static func _claim_spot(sim: PassengerSim, p: Passenger) -> int:
	var tries := 0
	var roller := ParkRecovery.has_roller(p)
	var near := PassengerGates.gate_cells(sim, p)
	for spot in sim.standing.free_nearest(p.at, near, roller):
		var path := _path(sim, p.at, sim.standing.cell_of(spot))
		if not path.is_empty():
			sim.standing.claim(p.id, spot, roller)
			p.set_path(path)
			if not near.is_empty() or sim.layout.seats.is_empty():
				PassengerThoughts.no_seats(p, sim.tick)
			return spot
		tries += 1
		if tries >= StandingSpots.TRIES:
			break
	return StandingSpots.NO_SPOT


static func _take_seat(sim: PassengerSim, p: Passenger, seat: Dictionary, path: Array) -> void:
	sim._seat_claims[seat["key"]] = p.id
	p.seat_object = seat["object_id"]
	p.seat_cell = seat["cell"]
	p.seat_front = seat["front"]
	p.seat_piece = Relocation.placement(sim.grid, seat["object_id"])
	var cells: Array[Vector2i] = []
	cells.assign(path)
	p.set_path(cells)
	if is_distant_seat(sim, p, seat["cell"]):
		PassengerThoughts.no_seats(p, sim.tick)


static func nearby_seat_count_for_cells(sim: PassengerSim, anchors: Array[Vector2i]) -> int:
	if sim == null or sim.layout == null or anchors.is_empty():
		return 0
	var count := 0
	for seat in sim.layout.seats:
		if GateReach.cells_from(seat["cell"], anchors) <= GateReach.NEAR_CELLS:
			count += 1
	return count


static func nearby_seat_count_for_desk(sim: PassengerSim, desk_id: int) -> int:
	if sim == null or sim.grid == null:
		return 0
	return nearby_seat_count_for_cells(sim, GateDesks.desk_footprint(sim.grid, desk_id))


static func nearby_seat_count_for_gate(sim: PassengerSim, gate: String) -> int:
	if sim == null or sim.layout == null or not sim.layout.by_gate:
		return 0
	var anchors: Array[Vector2i] = []
	anchors.assign(sim.layout.gate_desks.get(gate, []))
	return nearby_seat_count_for_cells(sim, anchors)


static func free_nearby_seat_count_for_gate(sim: PassengerSim, gate: String) -> int:
	if sim == null or sim.layout == null or not sim.layout.by_gate:
		return 0
	var anchors: Array[Vector2i] = []
	anchors.assign(sim.layout.gate_desks.get(gate, []))
	if anchors.is_empty():
		return 0
	var held := {}
	for key: String in sim.gates.seats.values():
		held[key] = true
	var count := 0
	for seat in sim.layout.seats:
		if GateReach.cells_from(seat["cell"], anchors) > GateReach.NEAR_CELLS:
			continue
		if sim._seat_claims.has(seat["key"]) or held.has(seat["key"]):
			continue
		count += 1
	return count


static func seatless_gates(sim: PassengerSim) -> Array[String]:
	var out: Array[String] = []
	if sim == null or sim.layout == null or not sim.layout.by_gate:
		return out
	var gates: Array[String] = []
	for gate: String in sim.layout.gate_desks:
		gates.append(gate)
	gates.sort()
	for gate in gates:
		if nearby_seat_count_for_gate(sim, gate) == 0:
			out.append(gate)
	return out


static func is_distant_seat(sim: PassengerSim, p: Passenger, seat_cell: Vector2i) -> bool:
	if seat_cell == Passenger.NO_CELL:
		return false
	var near := PassengerGates.gate_cells(sim, p)
	return not near.is_empty() and GateReach.cells_from(seat_cell, near) > GateReach.NEAR_CELLS


static func should_leave_distant_seat(sim: PassengerSim, p: Passenger) -> bool:
	if p.seat_object == 0 or not is_distant_seat(sim, p, p.seat_cell):
		return false
	var wake_tick := p.boarding_tick - distant_return_ticks(sim, p, p.seat_front)
	return sim.tick >= wake_tick


static func can_borrow_distant(
	sim: PassengerSim, p: Passenger, from: Vector2i, seat: Dictionary, current_tick: int
) -> bool:
	var seat_front: Vector2i = seat["front"]
	var to_seat := _walk_ticks_between(sim, from, seat_front)
	var wake_tick := p.boarding_tick - distant_return_ticks(sim, p, seat_front)
	return current_tick + to_seat + PassengerSim.SIT_DOWN_TICKS + DISTANT_MIN_SIT_TICKS < wake_tick


static func distant_return_ticks(sim: PassengerSim, p: Passenger, seat_front: Vector2i) -> int:
	var target := _own_gate_cell(sim, p, seat_front)
	if target == Passenger.NO_CELL:
		return 0
	return (
		ParkRecovery.stand_up_ticks(p)
		+ _walk_ticks_between(sim, seat_front, target)
		+ DISTANT_RETURN_MARGIN_TICKS
	)


static func _own_gate_cell(sim: PassengerSim, p: Passenger, from: Vector2i) -> Vector2i:
	if not sim.layout.by_gate:
		return Passenger.NO_CELL
	var gate := sim.flights.flight_gate(p.flight_id)
	var desk := int(sim.layout.gate_desk_ids.get(gate, 0))
	var primary: Array[Vector2i] = []
	if desk != 0:
		primary = StandingSpots.desk_passenger_cells(sim.grid, desk)
	var doors: Array[Vector2i] = []
	for exit_id: int in sim.layout.exit_gates:
		if sim.layout.exit_gates[exit_id] == gate:
			var door := sim.layout.door_cell(sim.grid, exit_id)
			if (
				sim.grid.in_bounds(door)
				and sim.grid.is_passenger_cell(door)
				and not doors.has(door)
			):
				doors.append(door)
	var best := _best_routable_cell(sim, from, primary)
	if best == Passenger.NO_CELL:
		best = _best_routable_cell(sim, from, doors)
	if best != Passenger.NO_CELL:
		return best
	var fallback := primary if not primary.is_empty() else doors
	var best_mm := 1 << 60
	for cell in fallback:
		var mm := Passenger.octile_mm(from, cell)
		if mm < best_mm:
			best_mm = mm
			best = cell
	return best


static func _best_routable_cell(
	sim: PassengerSim, from: Vector2i, cells: Array[Vector2i]
) -> Vector2i:
	var best := Passenger.NO_CELL
	var best_mm := JourneyForecast.NEVER_MM
	for cell in cells:
		if sim.routes == null:
			return cell
		var mm := sim.routes.walk_mm(from, cell)
		if mm < best_mm:
			best_mm = mm
			best = cell
	return best


static func _walk_ticks_between(sim: PassengerSim, from: Vector2i, to: Vector2i) -> int:
	if from == to:
		return 0
	var mm := sim.routes.walk_mm(from, to) if sim.routes != null else JourneyForecast.NEVER_MM
	if mm >= JourneyForecast.NEVER_MM:
		mm = Passenger.octile_mm(from, to)
	return JourneyForecast.walk_ticks(mm)


## A path from `from` to `to`, [from] when they are one cell.
static func _path(sim: PassengerSim, from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [from]
	if from != to:
		path = sim.grid.find_path(from, to)
	return path


func _sim_of(host: Object) -> PassengerSim:
	return _sim if _copy else host


func _spots_of(host: Object) -> StandingSpots:
	return _spots if _copy else (host as PassengerSim).standing


func _seat_claims_of(host: Object) -> Dictionary:
	return _seat_claims if _copy else (host as PassengerSim)._seat_claims
