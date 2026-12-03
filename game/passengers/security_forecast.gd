# gdlint:disable = max-file-lines
class_name SecurityForecast
extends RefCounted
## The security forecast (decision security-lane-technical-design-one-
## station-per-lane-with-int, point 3): the ticks until a passenger is cleared
## at a station's security exit, found by replaying the station on a copy of
## its state with the same SecurityRuntime and the same queue rules as
## PassengerSim: the passengers walking to it (each on its own path, as far
## along as it is), its lane and holding list, and its admitted passengers
## with their phases, remaining work, berth and returns. Nothing in the sim
## changes.
##
## The replay steps tick by tick as PassengerSim does (station first: phases,
## holding to lane, admission; then the line rules of StationQueue.arrive():
## walkers entering the line join its queue and the rest head for its tail;
## then each passenger in id order: a member moving up the line, every walker
## walking at the pace the sim gives it, Passenger.pace_mm(): a run while late,
## board b13ac401), but skips the ticks on which nothing can change: no work
## runs out, nobody joins, and nobody reaches a cell that the next tick reads
## (_reach_counts(): a queue member walking on counts only when it moves its
## line's free cell, an admitted passenger walking on only on or off its
## station's line or on its way back from the berth). A walker with no way to the
## line chooses again in the sim; it leaves the replay, and one forecast for it
## is NEVER. Read between
## ticks it is exact while no one turns late or stops being late (lateness is
## taken as it is now). Whether the station is open is taken as it
## is now: a closed station admits nobody new. A station that admits nobody
## sends its queue and the walkers committed to it to choose again on the
## next tick, as PassengerSim does (PassengerStations.reconcile() and seek()):
## the replay starts them as waiting passengers (_add_waiting()). One stopped
## only by a scanner fault (StationFaults) admits again from its repair tick,
## which the replay plays first on that tick, as StaffSim.step() clears the
## fault before the station steps (_reopen()); that tick is an event the
## replay does not skip past. A repair due on the next tick or behind the clock (a
## load accepts one) is already done at the replay's start: the station is open,
## its queue stays (_repaired_next_tick()). Staff are not stepped: a lane's
## helper speeds the replayed repacks from the tick StaffPosts.helper_from()
## gives (now when on duty, its arrival when walking there, read after the
## next staff step when that step will plan its path again or move it to
## another post), and that tick is an event the replay does not skip past.
##
## Waiting passengers (PassengerStations.seekers_before(): done at a desk while
## every line is full, or walking to security with no station) are replayed as
## the sim plays them. They wait where they are until a place is free for them:
## the free places of the open lines (PassengerStations._room()) go to them by
## how long they have waited, the oldest first, and each then chooses its line
## by the sim's own estimate (PassengerStations.estimate(), in id order as the
## sim steps them) and walks there from where it waits. While any wait,
## every security station is played, so the places freed anywhere are seen.
## The candidate (clearance()) takes its place among them by its own wait, on
## its station only, and enters the line there by the line rules.
##
## Gate places (decision gate-full-design-passengers-reserve-a-gate-seat-or-
## standing, point 5): while GateCapacity.scarce() says the free room could
## run out first, the replay plays every security station at once, against a
## copy of the sim's gate places (GateCapacity.copy()), with the same
## admission order as the sim (GateCapacity.admit_all(): earliest boarding
## tick first). A front with no place then waits as in the sim, and a place
## freed later (a passenger boarding or visiting a facility) is not foreseen.
## The front's own boarding opening is: it then needs no place
## (GateCapacity.placed()) and is admitted on that tick. Otherwise only the station itself
## is played, and no admission waits for a place.

## Far enough that a replay this long has gone wrong.
const HORIZON := 200000

## Ticks played by every replay so far: the work the forecast costs, which
## TestHoldLineForecast bounds per forecast.
static var steps_played := 0
## The last waiting passenger's own clearance (clearance()): [key, ticks].
static var _waiting_memo := []
## While a tick's boundary is forecast (begin_boundary()): its sim, whether a
## passenger waits for a place there, and its population replays by
## [station (-1: every station, while one waits), scarce].
static var _boundary_sim: PassengerSim = null
static var _boundary_waiting := false
static var _boundary := {}
static var _boundary_bases := {}
static var _boundary_scarce_bases := {}
static var _boundary_known := {}
static var _boundary_solo := {}
static var _boundary_admitted := {}
static var _boundary_admitted_solo := {}
static var _boundary_join_admit := {}
static var _boundary_scarce := {}
static var _boundary_canon := {}
static var _boundary_wait_tl := {}
static var _boundary_pre_front := {}
static var _boundary_seq := 0
## The candidates' clearances forecast at the boundary, by [candidate id and
## traits, station, join tick, scarce] (clearance()).
static var _candidates := {}
## Replays set up so far, for tests that count the work.
static var replays_played := 0
## Set by TestForecastSkipExact: every replay plays every tick until its
## passenger is cleared or HORIZON, never asking _next_event() whether
## anything can happen, the reference the skipped ticks are checked against.
static var every_tick := false

## What SecurityRuntime reads from its host (see its header).
var tick := 0
var layout: TerminalLayout
var staff: StaffSim

var _sim: PassengerSim
var _runtime := SecurityRuntime.new()
## The stations played, ascending: the forecast's own, or every security
## station while gate places are scarce.
var _stations: Array[int] = []
## By station: whether it is open, the first tick a helper is on duty there
## (-1: never), its lane cells, its line (TerminalLayout.line_of()) and its
## {"lane", "holding"} queue.
var _opens := {}
## By station closed now only by a scanner fault: its repair tick.
var _repairs := {}
var _helper_from := {}
var _cells := {}
var _lines := {}
var _pickups := {}
var _primary_speed := {}
var _helper_speed := {}
var _queues := {}
## By station, for the tick being played: its queue's members (StationQueue.members()) with
## id -> index, built when first asked for and dropped when a queue changes
## (_drop_members()).
var _members := {}
var _member_at := {}
## The copied claims on the lines' tails (PassengerSim._claims).
var _claims := {}
## What StationQueue.arrive() keeps from one tick to the next: the grid and
## the lines do not change in a replay.
var _known := {}
## By station: its line's index (StationQueue.line_index()), for _frees().
var _indexes := {}
## The copied gate places, or null when no admission waits for one.
var _places: GateCapacity
## Passenger id -> its copy.
var _units := {}
## The ids the replay steps: all but the waiting copies standing
## where they wait, which nothing moves until they have a place, and the
## copies cleared or gone from the replay (_cleared, _left).
var _active: Array[int] = []
## Passenger id -> the tick the candidate (clearance()), on its way with a
## place, reaches it; it is not walked.
var _joins := {}
## Ids of walkers that left the replay: no free cell was left for them.
var _left := {}
## The ids of the copies waiting for a place (the waiting passengers and the
## candidate, _add_waiting()), by how long they have waited
## (PassengerStations.wait_key()), the oldest first.
var _waiting: Array[int] = []
## Copy id -> its wait key, for the waiting copies.
var _keys := {}
var _last_placed_max := Vector2i(-1, -1)
## The candidate's id (clearance()), or 0 when there is none; the station it
## is forecast at, and the ticks it walks from where it waits to that line.
var _candidate := 0
var _candidate_station := 0
var _candidate_walk := 0
var _wtl_scarce := -1
## Passenger id -> the tick it was cleared.
var _cleared := {}
## Whether a walker reached a new cell that counts (_reach_counts()), a queue
## member moved its line's free cell (_free_moved()) or someone joined the
## queue on the tick just played: the next tick can then change something.
## True at the start, as
## the sim's state may be waiting on its next tick (a passenger who joined
## the queue on the first lane cell is admitted on it).
var _changed := true


## Ticks from now until `p` is cleared at `station`'s exit, or
## JourneyForecast.NEVER. A passenger not yet committed to `station` is the
## candidate: it joins the back of the queue on `join_tick`, on the line cell
## a newcomer walks to.
static func clearance(sim: PassengerSim, station: int, p: Passenger, join_tick: int) -> int:
	if not sim.layout.is_usable(station):
		return JourneyForecast.NEVER
	if sim == _boundary_sim and sim._by_id.get(p.id) == p:
		var mine := p.station == station or PassengerStations.is_seeking(sim, p, false)
		if mine:
			return _from_population(sim, station, p)
	if sim._by_id.get(p.id) == p and PassengerStations.is_seeking(sim, p, false):
		return _waiting_clearance(sim, station, p)
	var scarce := (
		_boundary_scarce_for(sim, station, p)
		if sim == _boundary_sim
		else sim.gates.scarce(sim, station, p)
	)
	var key := []
	if sim == _boundary_sim and p.station != station:
		# At the boundary one state answers every ask: the same candidate on
		# the same terms has the same clearance (VisitForecast asks again).
		key = [p.id, _traits_key(p), station, join_tick, scarce]
		if _candidates.has(key):
			return _candidates[key]
		if not every_tick and not _in_security_stage(sim, p):
			var fast_ticks := _candidate_clearance(sim, station, p, join_tick, scarce)
			_candidates[key] = fast_ticks
			return fast_ticks
	var replay := SecurityForecast.new()
	replays_played += 1
	if sim == _boundary_sim:
		replay._known = _boundary_known
	# One committed to `station` is replayed where it is; any other is the
	# candidate.
	replay._setup(sim, station, scarce, 0 if p.station == station else p.id)
	var ticks := JourneyForecast.NEVER
	if replay._units.has(p.id) or replay._opens[station]:
		if not replay._units.has(p.id):
			replay._add_walker(p, maxi(join_tick, sim.tick + 1), station)
		ticks = replay._run(p.id)
	# The runtime holds the replay as its host: let go, or neither is freed.
	replay._runtime.bind(null)
	if not key.is_empty():
		_candidates[key] = ticks
	return ticks


## Starts forecasting `sim` at one boundary of its tick: until end_boundary(),
## the clearance of a passenger of the sim committed to its station or waiting
## for a place comes from one population replay per [station, scarce], run on
## for each passenger asked about, with no candidate (_from_population()).
static func begin_boundary(sim: PassengerSim) -> void:
	end_boundary()
	_boundary_seq += 1
	_boundary_sim = sim
	_boundary_waiting = false
	for p in sim._passengers:
		if PassengerStations.is_seeking(sim, p, false):
			_boundary_waiting = true
			break


## Ends the boundary begin_boundary() started and lets go of its replays.
static func end_boundary() -> void:
	for replay: SecurityForecast in _boundary.values():
		# The runtime holds the replay as its host: let go, or neither is freed.
		replay._runtime.bind(null)
	for base0: SecurityForecast in _boundary_scarce_bases.values():
		base0._runtime.bind(null)
	for tl: Dictionary in _boundary_bases.values():
		for key_name: String in ["base0", "cursor", "idle_cp"]:
			if tl.get(key_name) != null:
				(tl[key_name] as SecurityForecast)._runtime.bind(null)
		for cp_entry: Dictionary in tl.get("checkpoints", []):
			if cp_entry.get("cp") != null:
				(cp_entry["cp"] as SecurityForecast)._runtime.bind(null)
	for wtl: Dictionary in _boundary_wait_tl.values():
		for key_name: String in ["base0", "cursor"]:
			if wtl.get(key_name) != null:
				(wtl[key_name] as SecurityForecast)._runtime.bind(null)
		for cp_entry: Dictionary in wtl.get("checkpoints", []):
			if cp_entry.get("cp") != null:
				(cp_entry["cp"] as SecurityForecast)._runtime.bind(null)
	for cp: SecurityForecast in _boundary_pre_front.values():
		cp._runtime.bind(null)
	SecurityForecastWaiting.clear()
	for d: Dictionary in [
		_boundary,
		_boundary_bases,
		_boundary_scarce_bases,
		_boundary_known,
		_boundary_solo,
		_candidates,
		_boundary_wait_tl,
		_boundary_pre_front,
	]:
		d.clear()
	for d: Dictionary in [
		_boundary_admitted,
		_boundary_admitted_solo,
		_boundary_join_admit,
		_boundary_scarce,
		_boundary_canon
	]:
		d.clear()
	_boundary_sim = null


static func _boundary_scarce_for(sim: PassengerSim, station: int, p: Passenger) -> bool:
	var in_sim: bool = sim._by_id.get(p.id) == p
	if (
		in_sim
		and (
			p.is_done()
			or sim.tick >= p.boarding_tick
			or p.seat_object != 0
			or sim.standing.spot_of(p.id) != StandingSpots.NO_SPOT
			or sim.gates.seats.has(p.id)
			or sim.standing.reserved_of(p.id) != StandingSpots.NO_SPOT
			or p.cleared
			or p.stage == Passenger.Stage.SECURITY
			or p.station == station
		)
	):
		return sim.gates.scarce(sim, station, p)
	var self_counted: bool = in_sim and p.station != 0 and sim.queue_of(p.station).has(p.id)
	var skey := [station, ParkRecovery.has_roller(p), self_counted]
	if not _boundary_scarce.has(skey):
		_boundary_scarce[skey] = sim.gates.scarce(sim, station, p)
	return _boundary_scarce[skey]


static func _in_security_stage(sim: PassengerSim, p: Passenger) -> bool:
	if sim._by_id.get(p.id) != p:
		return false
	var st := p.stage
	return (
		st == Passenger.Stage.TO_SECURITY
		or st == Passenger.Stage.SECURITY_QUEUE
		or st == Passenger.Stage.SECURITY
	)


static func _traits_key(p: Passenger) -> Array:
	return [
		p.carry_on,
		p.liquids,
		p.alarm,
		p.body_resolved,
		p.bag_resolved,
		p.late,
		p.vip,
		QueueRipple.pulls_roller(p)
	]


static func _solo_key(station: int, tag: Variant, hf: int, t: int, non_100: bool) -> Array:
	var helper_rel := -1 if hf < 0 else (0 if hf <= t else hf - t)
	return [station, tag, helper_rel, 0 if not non_100 else posmod(t, 100)]


static func _solo_hit(cache: Dictionary, key: Array, start_t: int, base_t: int) -> int:
	if not cache.has(key):
		return -1
	var dur: int = cache[key]
	if dur >= JourneyForecast.NEVER:
		return dur
	return mini((start_t - base_t) + dur, JourneyForecast.NEVER)


static func _candidate_clearance(
	sim: PassengerSim, station: int, p: Passenger, join_tick: int, scarce: bool
) -> int:
	var tl := _get_boundary_timeline(sim, station, scarce)
	if not tl["open"]:
		return JourneyForecast.NEVER
	var base0: SecurityForecast = tl["base0"]
	var join := maxi(join_tick, sim.tick + 1)
	if join - sim.tick >= HORIZON:
		return JourneyForecast.NEVER
	if tl["mode"] == "waiting_timeline":
		var own_p: Passenger = sim._by_id.get(p.id, p)
		var wk := PassengerStations.wait_key(own_p, false)
		var use_canon := not base0._waiting.has(p.id) and not base0._active.has(p.id)
		var wait_rank := 0
		var wait_id_rank := 0
		if use_canon:
			for wid: int in base0._waiting:
				if (base0._keys[wid] as Vector2i) < wk:
					wait_rank += 1
				if wid < p.id:
					wait_id_rank += 1
		var active_rank: int = base0._active.bsearch(p.id)
		var traits := _traits_key(p)
		var wkey := (
			["wait", scarce, wait_rank, wait_id_rank, active_rank, traits, station, join]
			if use_canon
			else ["wait_id", scarce, p.id, traits, station, join]
		)
		if scarce:
			wkey.append(p.boarding_tick)
			wkey.append(p.flight_id)
		if _boundary_canon.has(wkey):
			return _boundary_canon[wkey]
		var bag_pend: bool = base0._runtime.is_lane(station) and SecurityRuntime.bag_pending(p)
		var pf_key := (
			[
				"wtl",
				scarce,
				wait_rank,
				wait_id_rank,
				active_rank,
				station,
				join,
				p.late,
				ParkRecovery.has_roller(p),
				p.carry_on,
				bag_pend,
			]
			if use_canon
			else []
		)
		if scarce and not pf_key.is_empty():
			pf_key.append(p.boarding_tick)
			pf_key.append(p.flight_id)
		var pf_cp: SecurityForecast = null if pf_key.is_empty() else _boundary_pre_front.get(pf_key)
		if pf_cp != null:
			var c_pf := pf_cp._clone_state()
			c_pf._rebind_candidate(p)
			var pf_ticks := c_pf._run_with_admit_memo(p, tl)
			c_pf._runtime.bind(null)
			_boundary_canon[wkey] = pf_ticks
			return pf_ticks
		var wtl := _get_waiting_timeline(tl, scarce)
		_advance_waiting_timeline(wtl, sim, wk)
		var ticks := 0
		if use_canon:
			ticks = SecurityForecastWaiting.candidate_clearance(
				sim, tl, wtl, p, station, join, scarce, wk, wait_rank, pf_key
			)
		else:
			var diverge := _waiting_diverge_tick(wtl, sim, wk)
			var cp_use := _checkpoint_before(wtl, diverge)
			var c := (cp_use if cp_use != null else base0)._clone_state()
			c._add_walker(p, join, station)
			ticks = c._run_with_admit_memo(p, tl, [], pf_key)
			c._runtime.bind(null)
		_boundary_canon[wkey] = ticks
		return ticks
	if tl["mode"] == "t0_clone":
		var c := base0._clone_state()
		c._add_walker(p, join, station)
		var ticks := c._run(p.id)
		c._runtime.bind(null)
		return ticks
	var enter_tick := maxi(join, sim.tick + 2)
	var active_rank: int = base0._active.bsearch(p.id)
	var traits := _traits_key(p)
	var ckey := [active_rank, traits, station, join]
	if scarce:
		ckey.append(p.boarding_tick)
		ckey.append(p.flight_id)
	if _boundary_canon.has(ckey):
		return _boundary_canon[ckey]
	var out := -1
	var jkey := []
	if not scarce:
		var bag_pend: bool = (
			base0._sim.layout.security_lanes.is_complete(station) and SecurityRuntime.bag_pending(p)
		)
		jkey = [station, join, active_rank, p.late, traits[7], bag_pend]
		var pre_hit: Variant = _boundary_join_admit.get(jkey)
		if pre_hit == null:
			_advance_timeline(tl, sim, enter_tick)
			pre_hit = _boundary_join_admit.get(jkey)
		if pre_hit != null:
			out = _finish_from_pre_admit(pre_hit as Dictionary, p, tl)
	else:
		_advance_timeline(tl, sim, enter_tick)
	if out < 0:
		if tl["idle_tick"] >= 0 and enter_tick > int(tl["idle_tick"]):
			if scarce:
				var c := (tl["idle_cp"] as SecurityForecast)._clone_state()
				c._inject_candidate(p, join, station, int(tl["slot_T1"]))
				out = c._run(p.id)
				c._runtime.bind(null)
			else:
				out = _run_solo_from_idle(tl, sim, p, join, enter_tick, station, traits)
		else:
			var bag_pend: bool = base0._runtime.is_lane(station) and SecurityRuntime.bag_pending(p)
			var pf_key := (
				[
					"tl",
					scarce,
					active_rank,
					station,
					join,
					p.late,
					ParkRecovery.has_roller(p),
					bag_pend
				]
				if not base0._active.has(p.id)
				else []
			)
			if scarce and not pf_key.is_empty():
				pf_key.append(p.boarding_tick)
				pf_key.append(p.flight_id)
			var pf_cp: SecurityForecast = (
				null if pf_key.is_empty() else _boundary_pre_front.get(pf_key)
			)
			if pf_cp != null:
				var c_pf := pf_cp._clone_state()
				c_pf._rebind_candidate(p)
				out = c_pf._run_with_admit_memo(p, tl, jkey)
				c_pf._runtime.bind(null)
			else:
				var cp_use := _checkpoint_before(tl, enter_tick)
				var c := (cp_use if cp_use != null else base0)._clone_state()
				if cp_use == null:
					c._add_walker(p, join, station)
					out = c._run(p.id)
				else:
					c._inject_candidate(p, join, station, int(tl["slot_T1"]))
					out = c._run_with_admit_memo(p, tl, jkey, pf_key)
				c._runtime.bind(null)
	_boundary_canon[ckey] = out
	return out


static func _checkpoint_before(tl: Dictionary, enter_tick: int) -> SecurityForecast:
	var cps: Array = tl["checkpoints"]
	for i in range(cps.size() - 1, -1, -1):
		var entry: Dictionary = cps[i]
		if int(entry["tick"]) < enter_tick:
			return entry["cp"]
	return null


static func _solo_store(
	cache: Dictionary, key: Array, ticks: int, start_t: int, base_t: int
) -> void:
	cache[key] = (
		JourneyForecast.NEVER if ticks >= JourneyForecast.NEVER else ticks - (start_t - base_t)
	)


static func _run_solo_from_idle(
	tl: Dictionary,
	sim: PassengerSim,
	p: Passenger,
	join: int,
	enter_tick: int,
	station: int,
	traits: Array
) -> int:
	var slot_t1: int = tl["slot_T1"]
	var solo_key := _solo_key(
		station, [slot_t1, traits], tl["helper_from"], enter_tick, tl["has_non_100_speed"]
	)
	var cached := _solo_hit(_boundary_solo, solo_key, enter_tick, sim.tick)
	if cached >= 0:
		return cached
	var c := (tl["idle_cp"] as SecurityForecast)._clone_state()
	c._inject_candidate(p, join, station, slot_t1)
	var ticks := c._run(p.id)
	c._runtime.bind(null)
	_solo_store(_boundary_solo, solo_key, ticks, enter_tick, sim.tick)
	return ticks


static func _finish_from_pre_admit(entry: Dictionary, p: Passenger, tl: Dictionary) -> int:
	var t_adm: int = entry["t_admit"]
	var st: int = entry["station"]
	var hf: int = entry["hf"]
	var base_t: int = entry["sim_tick"]
	var ask := _solo_key(st, _traits_key(p), hf, t_adm, tl.get("has_non_100_speed", true))
	return _solo_hit(_boundary_admitted_solo, ask, t_adm, base_t)


static func _get_boundary_timeline(sim: PassengerSim, station: int, scarce: bool) -> Dictionary:
	var bkey := [station, scarce]
	if _boundary_bases.has(bkey):
		return _boundary_bases[bkey]
	var base0: SecurityForecast
	if _boundary_waiting:
		base0 = _ensure_waiting_timeline(sim, station, scarce)["base0"]
	elif scarce:
		if not _boundary_scarce_bases.has(true):
			var made := SecurityForecast.new()
			replays_played += 1
			made._known = _boundary_known
			made._setup(sim, station, true, 0)
			_boundary_scarce_bases[true] = made
		base0 = _boundary_scarce_bases[true]
	else:
		base0 = SecurityForecast.new()
		replays_played += 1
		base0._known = _boundary_known
		base0._setup(sim, station, scarce, 0)
	var non_100 := (
		_station_speed(sim.staff, station, StaffMember.Slot.PRIMARY) != 100
		or _station_speed(sim.staff, station, StaffMember.Slot.HELPER) != 100
	)
	var tl := {
		"base0": base0,
		"open": base0._opens[station],
		"mode": "t0_clone",
		"checkpoints": [],
		"cursor": null,
		"last_next": -1,
		"idle_tick": -1,
		"idle_cp": null,
		"slot_T1": 0,
		"helper_from": base0._helper_from[station],
		"has_non_100_speed": non_100
	}
	_boundary_bases[bkey] = tl
	if not base0._opens[station]:
		tl["mode"] = "closed"
		return tl
	if not base0._waiting.is_empty():
		tl["mode"] = "waiting_timeline"
		return tl
	var cursor := base0._clone_state()
	cursor.tick = sim.tick + 1
	cursor._step()
	steps_played += 1
	var count_t1 := 0
	for id: int in cursor._active:
		var u: Passenger = cursor._units[id]
		if (
			u.stage == Passenger.Stage.TO_SECURITY
			and u.station == station
			and not cursor._left.has(id)
		):
			count_t1 += 1
	var slot_t1 := StationQueue.size_of(cursor._queues[station]) + count_t1
	if slot_t1 >= (cursor._lines[station] as Array).size():
		cursor._runtime.bind(null)
		return tl
	tl["mode"] = "timeline"
	tl["slot_T1"] = slot_t1
	tl["cursor"] = cursor
	cursor._changed = true
	_record_checkpoint(tl, cursor)
	return tl


static func _record_checkpoint(tl: Dictionary, cursor: SecurityForecast) -> void:
	var cps: Array = tl["checkpoints"]
	var need_cp := cps.is_empty() or cursor.tick - int((cps.back() as Dictionary)["tick"]) >= 8
	var cp: SecurityForecast = cursor._clone_state() if need_cp else null
	var next_ev := cursor._next_event()
	tl["last_next"] = next_ev
	if cp != null:
		cps.append({"tick": cursor.tick, "cp": cp})
	var empty_q := true
	for st in cursor._stations:
		var st_q: Dictionary = cursor._queues[st]
		if not (st_q["lane"] as Array).is_empty() or not (st_q["holding"] as Array).is_empty():
			empty_q = false
			break
	if (
		next_ev < 0
		and cursor._active.is_empty()
		and cursor._claims.is_empty()
		and cursor._repairs.is_empty()
		and cursor._waiting.is_empty()
		and cursor._runtime.records.is_empty()
		and empty_q
	):
		tl["idle_tick"] = cursor.tick
		tl["idle_cp"] = cp if cp != null else cursor._clone_state()


static func _advance_timeline(tl: Dictionary, sim: PassengerSim, enter_tick: int) -> void:
	while int(tl["idle_tick"]) < 0:
		var next_ev: int = tl["last_next"]
		if next_ev < 0 or next_ev >= enter_tick or next_ev - sim.tick >= HORIZON:
			break
		var cursor: SecurityForecast = tl["cursor"]
		cursor._skip(next_ev - cursor.tick - 1)
		cursor.tick = next_ev
		cursor._step()
		steps_played += 1
		_record_checkpoint(tl, cursor)


static func _ensure_waiting_timeline(sim: PassengerSim, station: int, scarce: bool) -> Dictionary:
	if _boundary_wait_tl.has(scarce):
		return _boundary_wait_tl[scarce]
	var base0 := SecurityForecast.new()
	replays_played += 1
	base0._known = _boundary_known
	base0._setup(sim, station, scarce, 0)
	var cursor := base0._clone_state()
	cursor._wtl_scarce = 1 if scarce else 0
	var wtl := {
		"base0": base0,
		"cursor": cursor,
		"checkpoints": [{"tick": base0.tick, "cp": base0}],
		"places": [],
		"empty_tick": -1 if not base0._waiting.is_empty() else base0.tick,
		"last_cp_tick": base0.tick,
	}
	_boundary_wait_tl[scarce] = wtl
	return wtl


static func _get_waiting_timeline(tl: Dictionary, scarce: bool) -> Dictionary:
	if _boundary_wait_tl.has(scarce):
		return _boundary_wait_tl[scarce]
	var base0: SecurityForecast = tl["base0"]
	var cursor := base0._clone_state()
	cursor._wtl_scarce = 1 if scarce else 0
	var wtl := {
		"base0": base0,
		"cursor": cursor,
		"checkpoints": [{"tick": base0.tick, "cp": base0}],
		"places": [],
		"empty_tick": -1 if not base0._waiting.is_empty() else base0.tick,
		"last_cp_tick": base0.tick,
	}
	_boundary_wait_tl[scarce] = wtl
	return wtl


static func _advance_waiting_timeline(wtl: Dictionary, sim: PassengerSim, wk: Vector2i) -> void:
	var cursor: SecurityForecast = wtl["cursor"]
	while int(wtl["empty_tick"]) < 0:
		var places: Array = wtl["places"]
		if not places.is_empty() and wk < (places.back() as Dictionary)["max_key"]:
			break
		if not cursor._step_wtl_next(wtl, sim):
			break


static func _waiting_diverge_tick(wtl: Dictionary, sim: PassengerSim, wk: Vector2i) -> int:
	for entry: Dictionary in wtl["places"]:
		if wk < (entry["max_key"] as Vector2i):
			return int(entry["tick"])
	var empty_tick := int(wtl["empty_tick"])
	return empty_tick if empty_tick >= 0 else sim.tick + HORIZON


static func _boundary_replay(sim: PassengerSim, station: int, scarce: bool) -> SecurityForecast:
	if _boundary_waiting:
		return _ensure_waiting_timeline(sim, station, scarce)["cursor"]
	var key := [-1 if scarce else station, scarce]
	if not _boundary.has(key):
		var made := SecurityForecast.new()
		replays_played += 1
		made._known = _boundary_known
		made._setup(sim, station, scarce)
		_boundary[key] = made
	return _boundary[key]


## clearance() of `p` from the boundary's population replay.
static func _from_population(sim: PassengerSim, station: int, p: Passenger) -> int:
	var replay := _boundary_replay(sim, station, sim.gates.scarce(sim, station, p))
	return replay._run(p.id) if replay._units.has(p.id) else JourneyForecast.NEVER


## clearance() of passenger `p` of the sim, waiting for a place: it takes the
## line the sim's own rule (PassengerStations.estimate()) gives it, whichever
## station is asked about, so one replay answers for every station. The
## answer is kept for the next ask about it on the same tick with the queues
## as they were (JourneyForecast asks once per scanner in a row).
static func _waiting_clearance(sim: PassengerSim, station: int, p: Passenger) -> int:
	var scarce := sim.gates.scarce(sim, station, p)
	var pop_key := [sim.get_instance_id(), sim.tick, scarce, sim._incoming.duplicate()]
	for at: int in sim.layout.scanners:
		if sim._queues.has(at):
			pop_key.append(StationQueue.members(sim._queues[at]))
		# A fault, closure, or fast-track toggle on the same tick changes routing.
		var rep := sim.staff.faults.repair_tick(at) if sim.staff != null else -1
		pop_key.append([sim._is_open(at), rep, sim.layout.security_lanes.is_fast_track(at)])
	if not _waiting_memo.is_empty() and _waiting_memo[0] == pop_key:
		var cached: Dictionary = _waiting_memo[1]
		if cached.has(p.id):
			return cached[p.id]
		if _waiting_memo[2]:
			return JourneyForecast.NEVER
		var full_replay := SecurityForecast.new()
		replays_played += 1
		full_replay._setup(sim, station, scarce)
		var all_results := full_replay._run_all(sim.tick)
		full_replay._runtime.bind(null)
		_waiting_memo = [pop_key, all_results, true]
		return all_results.get(p.id, JourneyForecast.NEVER)
	var replay := SecurityForecast.new()
	replays_played += 1
	replay._setup(sim, station, scarce)
	var ticks := replay._run(p.id) if replay._units.has(p.id) else JourneyForecast.NEVER
	var partial := {p.id: ticks}
	for cid: int in replay._cleared:
		partial[cid] = mini(int(replay._cleared[cid]) - sim.tick, JourneyForecast.NEVER)
	for lid: int in replay._left:
		partial[lid] = JourneyForecast.NEVER
	# The runtime holds the replay as its host: let go, or neither is freed.
	replay._runtime.bind(null)
	_waiting_memo = [pop_key, partial, false]
	return ticks


## eta() of each of `ids` (passengers committed to `station`: walking to,
## queuing at or inside it) from as few replays as eta() would play: id ->
## ticks until cleared (JourneyForecast.NEVER for one it never clears). The
## replay does not depend on which passenger it is run for, only on whether
## the gate places are replayed (GateCapacity.scarce(), asked for each id as
## eta() asks it), so one replay per answer to that is run on until each of
## its ids is cleared. Ids not in the replay are left out; none when the
## station cannot be used. It sets up, plays and lets go of the replays.
static func clearances(sim: PassengerSim, station: int, ids: Array) -> Dictionary:
	var out := {}
	if not sim.layout.passages.has(station) or not sim.layout.is_usable(station):
		return out
	if sim == _boundary_sim and not every_tick:
		for id: int in ids:
			var replay := _boundary_replay(
				sim, station, sim.gates.scarce(sim, station, sim.get_passenger(id))
			)
			if replay._units.has(id):
				out[id] = replay._run(id)
		return out
	var replays := {}
	for id: int in ids:
		var scarce := sim.gates.scarce(sim, station, sim.get_passenger(id))
		if not replays.has(scarce):
			var made := SecurityForecast.new()
			replays_played += 1
			if sim == _boundary_sim:
				made._known = _boundary_known
			made._setup(sim, station, scarce)
			replays[scarce] = made
		var replay: SecurityForecast = replays[scarce]
		if replay._units.has(id):
			out[id] = replay._run(id)
	for replay: SecurityForecast in replays.values():
		# The runtime holds the replay as its host: let go, or neither is freed.
		replay._runtime.bind(null)
	return out


## Ticks until `p`, walking to, queuing at or inside its security station, is
## cleared at that station's exit; JourneyForecast.NEVER when it has no
## security station or never will be.
static func eta(sim: PassengerSim, p: Passenger) -> int:
	if p.station == 0 or not sim.layout.passages.has(p.station):
		return JourneyForecast.NEVER
	return clearance(sim, p.station, p, sim.tick + 1)


func get_passenger(id: int) -> Passenger:
	return _units[id]


func _on_admitted(p: Passenger) -> void:
	p.stage = Passenger.Stage.SECURITY


func _on_cleared(p: Passenger) -> void:
	p.stage = Passenger.Stage.TO_GATE
	_cleared[p.id] = tick
	# Nothing is played for it from now on.
	_active.erase(p.id)


## Copies `station`'s state, and every security station's when gate places
## are `scarce` (GateCapacity.scarce(), the places are copied too) or when a
## passenger waits for a place. `candidate` (0: none) is left out: clearance()
## adds it.
static func _station_speed(staff_sim: StaffSim, station: int, slot: int) -> int:
	if staff_sim == null:
		return 100
	var sid := staff_sim.staff_at(station, slot)
	if sid == 0:
		return 100
	var m := staff_sim.get_member(sid)
	return m.work_speed_percent() if m != null else 100


func _setup(sim: PassengerSim, station: int, scarce: bool, candidate := 0) -> void:
	_sim = sim
	tick = sim.tick
	layout = sim.layout
	staff = sim.staff
	_candidate = candidate
	var waiting: Array[Passenger] = []
	var dispersed: Array[Passenger] = []
	var to_sec: Array[Passenger] = []
	for p in sim._passengers:
		if p.id == candidate:
			continue
		if PassengerStations.is_seeking(sim, p, false):
			waiting.append(p)
		elif _leaves_station(sim, p):
			dispersed.append(p)
		elif p.stage == Passenger.Stage.TO_SECURITY:
			to_sec.append(p)
	_stations = [station]
	if scarce:
		_places = sim.gates.copy(sim)
	if scarce or not waiting.is_empty() or not dispersed.is_empty():
		_stations.clear()
		for other: int in sim.layout.passages:
			if sim.layout.is_usable(other):
				_stations.append(other)
		_stations.sort()
	_runtime.bind(self, _on_admitted, _on_cleared, _placed)
	var records := {}
	var lanes := sim.layout.security_lanes
	for at in _stations:
		_opens[at] = sim.staff != null and sim.staff.is_open(at)
		if not _opens[at] and sim.staff != null and sim.staff.faults.open_but_for_fault(at):
			_repairs[at] = sim.staff.faults.repair_tick(at)
			if _repairs[at] <= sim.tick + 1:
				_opens[at] = true
				_repairs.erase(at)
		_helper_from[at] = StaffPosts.helper_from(sim.staff, at) if sim.staff != null else -1
		_cells[at] = sim.layout.lanes[at]
		_lines[at] = sim.layout.line_of(at)
		_pickups[at] = (
			lanes.lane(at).get("pickup", Passenger.NO_CELL)
			if lanes.is_complete(at)
			else Passenger.NO_CELL
		)
		_primary_speed[at] = _station_speed(sim.staff, at, StaffMember.Slot.PRIMARY)
		_helper_speed[at] = _station_speed(sim.staff, at, StaffMember.Slot.HELPER)
		var record := sim.security.record_of(at)
		if not record.is_empty():
			records[at] = record
		if _opens[at]:
			_queues[at] = {"lane": sim.queue_of(at), "holding": sim.holding_of(at)}
		else:
			# Its queue is sent to choose again (dispersed).
			_queues[at] = {"lane": [] as Array[int], "holding": [] as Array[int]}
	_runtime.helper_from = _helper_from
	_claims = sim._claims.duplicate()
	_runtime.restore(records)
	for at in _stations:
		for id: int in records.get(at, {}).get("admitted", []):
			_add(sim.get_passenger(id))
		for id: int in _queues[at]["lane"] + _queues[at]["holding"]:
			_add(sim.get_passenger(id))
	for walker in to_sec:
		if _opens.get(walker.station, false):
			_add(walker)
	for p in waiting:
		_add_waiting(p)
	for p in dispersed:
		var copy := _add_waiting(p)
		# Sent back (PassengerSim._send_back()): it chooses on the next tick.
		copy.stuck = Passenger.Stuck.NONE
		if p.stage == Passenger.Stage.SECURITY_QUEUE:
			# PassengerStations.close_queue() stops a queue member where it is.
			copy.clear_path()
			_active.erase(copy.id)
		else:
			# A walker given no place stops after its step (_wait_full()); one
			# given a place sets off afresh from where it is.
			PassengerStations.stop_after_step(copy)


## Whether `p` is sent to choose again on the next tick because its security
## station, usable, admits nobody: a member of its queue or holding list,
## or a walker committed to it (PassengerStations.reconcile() and seek()).
static func _leaves_station(sim: PassengerSim, p: Passenger) -> bool:
	if p.station == 0 or not sim.layout.passages.has(p.station):
		return false
	if p.stage != Passenger.Stage.TO_SECURITY and p.stage != Passenger.Stage.SECURITY_QUEUE:
		return false
	return (
		sim.layout.is_usable(p.station)
		and not sim._is_open(p.station)
		and not _repaired_next_tick(sim, p.station)
	)


## Whether `station`, stopped only by a scanner fault, is repaired on the next tick
## (or is overdue: a load accepts a repair tick at the clock). StaffSim.step()
## clears it before the station steps, so it admits then and sends nobody away.
static func _repaired_next_tick(sim: PassengerSim, station: int) -> bool:
	return (
		sim.staff != null
		and sim.staff.faults.is_faulted(station)
		and sim.staff.faults.open_but_for_fault(station)
		and sim.staff.faults.repair_tick(station) <= sim.tick + 1
	)


## A copy of waiting passenger `p` (PassengerStations.is_seeking()): it stands
## where it is, finishing the step it is on, with no station until a place is
## free for it (_place_waiting()).
func _add_waiting(p: Passenger) -> Passenger:
	var copy := _add(p)
	copy.stage = Passenger.Stage.TO_SECURITY
	copy.station = 0
	copy.security_phase = SecurityRuntime.Phase.NONE
	copy.security_work = 0
	_wait(copy.id, PassengerStations.wait_key(p, false))
	if not copy.is_moving():
		_active.erase(copy.id)
	return copy


## Steps copy `id` from now on (_active).
func _activate(id: int) -> void:
	var at := _active.bsearch(id)
	if at >= _active.size() or _active[at] != id:
		_active.insert(at, id)


## Puts `id` among the waiting copies by its wait `key`.
func _wait(id: int, key: Vector2i) -> void:
	_keys[id] = key
	var at := 0
	while at < _waiting.size() and _keys[_waiting[at]] < key:
		at += 1
	_waiting.insert(at, id)


## Whether a copy may be cleared: it holds a copied gate place, or none is
## replayed.
func _placed(p: Passenger) -> bool:
	return _places == null or _places.placed(p, self)


## Gives the free places of the played lines to the waiting copies, the oldest
## first, as PassengerStations._room_now() and choose() do: those with a place
## choose in id order, each the line PassengerStations.estimate() finishes it
## soonest at among those with a free cell (ties to the lower station id), and
## set off for it from where they are; the candidate takes a free cell of its
## own station only, reached when its walk is over (_joins). One with no place
## yet waits, and so does every one who has waited less. `counts` holds, by
## station, the walkers on their way to it.
func _place_waiting(counts: Dictionary) -> void:
	var slots := {}
	var room := 0
	for at in _stations:
		if _opens[at]:
			slots[at] = StationQueue.size_of(_queues[at]) + int(counts.get(at, 0))
			room += maxi((_lines[at] as Array).size() - int(slots[at]), 0)
	var placed: Array[int] = []
	var at := 0
	while room > 0 and at < _waiting.size():
		var id: int = _waiting[at]
		if id == _candidate:
			var own := _candidate_station
			if not slots.has(own) or slots[own] >= (_lines[own] as Array).size():
				break
		placed.append(id)
		room -= 1
		at += 1
	if placed.is_empty():
		return
	for pid in placed:
		var pk: Vector2i = _keys[pid]
		if _last_placed_max.x < 0 or _last_placed_max < pk:
			_last_placed_max = pk
	_waiting = _waiting.slice(placed.size())
	placed.sort()
	for id in placed:
		_activate(id)
		var u: Passenger = _units[id]
		if id == _candidate:
			var own := _candidate_station
			if slots[own] >= (_lines[own] as Array).size():
				# Taken by one who chose before it on this tick: it waits on.
				_wait(id, _keys[id])
				continue
			u.station = own
			u.at = _lines[own][slots[own]]
			_joins[id] = tick + _candidate_walk
			# Its walk ends on the tick before it gets there (QueueRipple.walk()).
			u.halt_tick = _joins[id] - 1
			slots[own] += 1
			continue
		var best := -1
		var best_eta := 0
		var best_ft := false
		var want_ft := SecurityLanes.is_priority(u)
		var best_path: Array[Vector2i] = []
		for station: int in _stations:
			var line: Array = _lines[station]
			if not slots.has(station) or slots[station] >= line.size():
				continue
			var path := StationQueue.set_off(
				_sim.grid, _queues[station], line, _units, u.at, slots[station], _known, station
			)
			if path.is_empty():
				continue
			var walk := u.pace_ticks(Passenger.path_mm(path))
			var eta := PassengerStations.estimate(
				_runtime, self, station, _members_of(station), _walkers_of(station), walk, u
			)
			var cand_ft := _sim.layout.security_lanes.is_fast_track(station)
			if PassengerStations.picks_better_security(
				want_ft, cand_ft, eta, best, best_ft, best_eta
			):
				best = station
				best_eta = eta
				best_ft = cand_ft
				best_path = path
		if best < 0:
			# Every free cell was taken by one who chose before it on this
			# tick, or none can be walked to: it waits on.
			_wait(id, _keys[id])
			continue
		u.station = best
		u.clear_path()
		if best_path.size() >= 2:
			u.set_path(best_path)
		slots[best] += 1
	_changed = true


## The copies walking to `station`.
func _walkers_of(station: int) -> Array[Passenger]:
	var out: Array[Passenger] = []
	for id: int in _active:
		var u: Passenger = _units[id]
		if u.stage == Passenger.Stage.TO_SECURITY and u.station == station and not _left.has(id):
			out.append(u)
	return out


static func _copy_passenger(src: Passenger) -> Passenger:
	var copy := Passenger.new()
	copy.id = src.id
	# The body decides whether a roller fits beside a gate chair
	# (GateRoller.walled_tight()), so a reserved place stays valid as live.
	copy.variant = src.variant
	copy.stage = src.stage
	copy.stage_tick = src.stage_tick
	copy.station = src.station
	copy.at = src.at
	if not src.path.is_empty():
		copy.path = src.path.duplicate()
	copy.path_index = src.path_index
	copy.seg_mm = src.seg_mm
	copy.flight_id = src.flight_id
	copy.boarding_tick = src.boarding_tick
	copy.stuck = src.stuck
	copy.carry_on = src.carry_on
	copy.late = src.late
	copy.vip = src.vip
	copy.halt_tick = src.halt_tick
	copy.liquids = src.liquids
	copy.alarm = src.alarm
	copy.body_resolved = src.body_resolved
	copy.bag_resolved = src.bag_resolved
	copy.security_phase = src.security_phase
	copy.security_work = src.security_work
	return copy


func _add(p: Passenger) -> Passenger:
	var copy := _copy_passenger(p)
	_units[copy.id] = copy
	_activate(copy.id)
	return copy


func _clone_state() -> SecurityForecast:
	var c := SecurityForecast.new()
	c.tick = tick
	c.layout = layout
	c.staff = staff
	c._sim = _sim
	c._stations = _stations
	c._opens = _opens.duplicate()
	c._repairs = _repairs.duplicate()
	c._helper_from = _helper_from
	c._cells = _cells
	c._lines = _lines
	c._pickups = _pickups
	c._primary_speed = _primary_speed
	c._helper_speed = _helper_speed
	for at: int in _queues:
		var q: Dictionary = _queues[at]
		c._queues[at] = {
			"lane": (q["lane"] as Array[int]).duplicate(),
			"holding": (q["holding"] as Array[int]).duplicate(),
		}
	c._claims = _claims.duplicate()
	c._known = _known
	c._indexes = _indexes
	if _places != null:
		var places := GateCapacity.new()
		places._copy = true
		places._sim = _places._sim
		places._spots = _places._spots.copied()
		places._seat_claims = _places._seat_claims.duplicate()
		places.seats = _places.seats.duplicate()
		c._places = places
	else:
		c._places = null
	c._runtime.helper_from = _helper_from
	c._runtime.bind(c, c._on_admitted, c._on_cleared, c._placed)
	c._runtime.restore(_runtime.records)
	for id: int in _units:
		if not _cleared.has(id) and not _left.has(id):
			c._units[id] = _copy_passenger(_units[id])
	c._active = _active.duplicate()
	c._joins = _joins.duplicate()
	c._waiting = _waiting.duplicate()
	c._keys = _keys.duplicate()
	c._candidate = _candidate
	c._candidate_station = _candidate_station
	c._candidate_walk = _candidate_walk
	c._changed = _changed
	return c


func _inject_candidate(p: Passenger, join: int, station: int, slot_t1: int) -> void:
	var u := _add(p)
	u.stage = Passenger.Stage.TO_SECURITY
	u.station = station
	u.at = _lines[station][slot_t1]
	u.security_phase = SecurityRuntime.Phase.NONE
	u.security_work = 0
	u.clear_path()
	u.halt_tick = join - 1
	_candidate = u.id
	_candidate_station = station
	_joins[u.id] = join


## The candidate: it waits for a place on `station`'s line among the waiting
## copies (_place_waiting()); with one, it takes as long to reach it as from
## now to `join`, and is not walked.
func _add_walker(p: Passenger, join: int, station: int) -> void:
	var copy := _add(p)
	copy.stage = Passenger.Stage.TO_SECURITY
	copy.station = 0
	copy.security_phase = SecurityRuntime.Phase.NONE
	copy.security_work = 0
	copy.clear_path()
	_candidate = copy.id
	_candidate_station = station
	_candidate_walk = join - (_sim.tick + 1)
	# It waits as long as the passenger it stands for, when that one is in the
	# sim (a forecast's copy of it may not carry its check-in end).
	var own: Passenger = _sim._by_id.get(p.id, p)
	_wait(copy.id, PassengerStations.wait_key(own, false))


func _count_other_walkers(target: int) -> int:
	var n := 0
	for id in _active:
		if id != target and not _cleared.has(id) and not _left.has(id):
			if (_units[id] as Passenger).stage == Passenger.Stage.TO_SECURITY:
				n += 1
	return n


func _prune_behind(target: int, station: int) -> bool:
	var q: Dictionary = _queues[station]
	var keep := {}
	for aid: int in _runtime.record_of(station).get("admitted", []):
		keep[aid] = true
	var found := false
	var new_lane: Array[int] = []
	for id: int in q["lane"]:
		new_lane.append(id)
		keep[id] = true
		if id == target:
			found = true
			break
	var new_holding: Array[int] = []
	if not found:
		for id: int in q["holding"]:
			new_holding.append(id)
			keep[id] = true
			if id == target:
				found = true
				break
	if not found:
		return false
	q["lane"] = new_lane
	q["holding"] = new_holding
	if _stations.size() > 1:
		for other in _stations:
			if other != station:
				_queues.erase(other)
				_runtime.records.erase(other)
		_stations = [station]
	_claims.clear()
	_drop_members()
	var new_active: Array[int] = []
	for id: int in _active:
		if keep.has(id):
			new_active.append(id)
		else:
			_units.erase(id)
	for wid: int in _waiting:
		if not keep.has(wid):
			_units.erase(wid)
	_waiting.clear()
	_keys.clear()
	_active = new_active
	return true


func _admitted_sig(station: int, exclude_id: int) -> Array:
	var sig := []
	for aid: int in _runtime.record_of(station).get("admitted", []):
		var a: Passenger = _units.get(aid) if aid != exclude_id else null
		if a != null:
			var tr := _traits_key(a)
			sig.append(
				[a.security_phase, a.security_work, a.at, a.path_index, a.seg_mm, a.path, tr]
			)
	return sig


func _rebind_candidate(p: Passenger) -> void:
	var old_id := _candidate
	var u: Passenger = _units[old_id]
	_units.erase(old_id)
	u.id = p.id
	u.variant = p.variant
	u.boarding_tick = p.boarding_tick
	u.flight_id = p.flight_id
	u.late = p.late
	u.vip = p.vip
	u.carry_on = p.carry_on
	u.liquids = p.liquids
	u.alarm = p.alarm
	u.body_resolved = p.body_resolved
	u.bag_resolved = p.bag_resolved
	_units[p.id] = u
	var idx := _active.find(old_id)
	if idx >= 0:
		_active[idx] = p.id
	var lane: Array = _queues[u.station]["lane"]
	if not lane.is_empty() and int(lane[0]) == old_id:
		lane[0] = p.id
	_candidate = p.id


func _rebind_ptl_candidate(p: Passenger, target_join: int) -> void:
	var old_id := _candidate
	var u: Passenger = _units[old_id]
	_units.erase(old_id)
	u.id = p.id
	u.variant = p.variant
	u.late = p.late
	u.vip = p.vip
	u.boarding_tick = p.boarding_tick
	u.flight_id = p.flight_id
	u.carry_on = p.carry_on
	u.liquids = p.liquids
	u.alarm = p.alarm
	u.body_resolved = p.body_resolved
	u.bag_resolved = p.bag_resolved
	u.halt_tick = target_join - 1
	_units[p.id] = u
	_active.erase(old_id)
	_activate(p.id)
	_joins.erase(old_id)
	_joins[p.id] = target_join
	_keys.erase(old_id)
	_candidate = p.id


func _run_with_admit_memo(
	p: Passenger, tl: Dictionary = {}, jkey: Array = [], pf_key: Array = []
) -> int:
	var target := p.id
	var can_prune := _places == null and _repairs.is_empty()
	var pruned := false
	var pf_saved := false
	var admit_key := []
	var admit_solo_key := []
	var admit_tick := -1
	var checked_admit := false
	var traits := _traits_key(p)
	var hit := -1
	while not _cleared.has(target):
		if _left.has(target):
			hit = JourneyForecast.NEVER
			break
		var next := _next_event()
		if next < 0 or next - _sim.tick >= HORIZON:
			hit = JourneyForecast.NEVER
			break
		_skip(next - tick - 1)
		tick = next
		_step()
		steps_played += 1
		if _cleared.has(target) or _left.has(target):
			continue
		var u: Passenger = _units.get(target)
		if u == null:
			continue
		if not can_prune:
			can_prune = _places == null and _repairs.is_empty()
		if can_prune and not pruned and u.stage == Passenger.Stage.SECURITY_QUEUE:
			if not _runtime.is_lane(u.station) or not SecurityRuntime.bag_pending(u):
				pruned = _prune_behind(target, u.station)
		if (
			not pf_saved
			and not pf_key.is_empty()
			and not _boundary_pre_front.has(pf_key)
			and u.stage == Passenger.Stage.SECURITY_QUEUE
			and not u.is_moving()
			and u.at == (_cells[u.station] as Array)[0]
			and not (_queues[u.station]["lane"] as Array).is_empty()
			and int((_queues[u.station]["lane"] as Array)[0]) == target
		):
			pf_saved = true
			_boundary_pre_front[pf_key] = _clone_state()
		if not checked_admit and u.stage == Passenger.Stage.SECURITY:
			checked_admit = true
			var bag_p := _runtime.is_lane(u.station) and SecurityRuntime.bag_pending(u)
			if can_prune and not pruned and not bag_p:
				pruned = _prune_behind(target, u.station)
			if _places == null:
				var others := _admitted_sig(u.station, target)
				var q_u: Dictionary = _queues[u.station]
				var q_empty := (
					(q_u["lane"] as Array).is_empty() and (q_u["holding"] as Array).is_empty()
				)
				var no_waiting := _waiting.is_empty()
				var clear_behind := (
					no_waiting
					and q_empty
					and _count_other_walkers(target) == 0
					and _claims.is_empty()
				)
				if others.is_empty() and (not bag_p or clear_behind) and not jkey.is_empty():
					_boundary_join_admit[jkey] = {
						"t_admit": tick,
						"station": u.station,
						"hf": _helper_from.get(u.station, -1),
						"sim_tick": _sim.tick
					}
				if not bag_p or (no_waiting and q_empty and _count_other_walkers(target) == 0):
					if others.is_empty():
						admit_tick = tick
						var hf: int = _helper_from.get(u.station, -1)
						var n100: bool = tl.get("has_non_100_speed", true)
						admit_solo_key = _solo_key(u.station, traits, hf, tick, n100)
						var cached_s := _solo_hit(
							_boundary_admitted_solo, admit_solo_key, tick, _sim.tick
						)
						if cached_s >= 0:
							hit = cached_s
							break
					admit_key = [u.station, tick, others, traits]
					if _boundary_admitted.has(admit_key):
						hit = _boundary_admitted[admit_key]
						break
	if hit >= 0:
		return hit
	var out := mini(int(_cleared[target]) - _sim.tick, JourneyForecast.NEVER)
	if not admit_solo_key.is_empty() and admit_tick >= 0:
		_solo_store(_boundary_admitted_solo, admit_solo_key, out, admit_tick - _sim.tick, 0)
	if not admit_key.is_empty():
		_boundary_admitted[admit_key] = out
	return out


func _step_wtl_next(wtl: Dictionary, sim: PassengerSim) -> bool:
	var track := not wtl.is_empty() and int(wtl["empty_tick"]) < 0
	var cp: SecurityForecast = null
	if track and tick - int(wtl["last_cp_tick"]) >= 24:
		cp = _clone_state()
	var next_ev := _next_event()
	if next_ev < 0 or next_ev - sim.tick >= HORIZON:
		if cp != null:
			cp._runtime.bind(null)
		if track:
			wtl["empty_tick"] = sim.tick + HORIZON
		return false
	if cp != null:
		(wtl["checkpoints"] as Array).append({"tick": tick, "cp": cp})
		wtl["last_cp_tick"] = tick
	_skip(next_ev - tick - 1)
	tick = next_ev
	var had_waiting := track and not _waiting.is_empty()
	_step()
	steps_played += 1
	if track:
		if _last_placed_max.x >= 0:
			(wtl["places"] as Array).append({"tick": tick, "max_key": _last_placed_max})
		if had_waiting and _waiting.is_empty():
			wtl["empty_tick"] = tick
	return true


func _run(target: int) -> int:
	var wtl: Dictionary = _boundary_wait_tl.get(_wtl_scarce == 1, {}) if _wtl_scarce >= 0 else {}
	while not _cleared.has(target):
		if _left.has(target):
			return JourneyForecast.NEVER
		if not _step_wtl_next(wtl, _sim):
			return JourneyForecast.NEVER
	return mini(int(_cleared[target]) - _sim.tick, JourneyForecast.NEVER)


func _run_all(base_tick: int) -> Dictionary:
	while not _active.is_empty() or not _waiting.is_empty():
		var next := _next_event()
		if next < 0 or next - _sim.tick >= HORIZON:
			break
		_skip(next - tick - 1)
		tick = next
		_step()
		steps_played += 1
	var out := {}
	for id: int in _units:
		if _cleared.has(id):
			out[id] = mini(int(_cleared[id]) - base_tick, JourneyForecast.NEVER)
		else:
			out[id] = JourneyForecast.NEVER
	return out


## One tick as PassengerSim plays it for this station and its passengers.
func _step() -> void:
	_last_placed_max = Vector2i(-1, -1)
	_reopen()
	GateCapacity.recover_all(self, _runtime, _stations, _places)
	# Promotion keeps the members' order; only an admission changes them.
	var queued := 0
	for at in _stations:
		_runtime.advance(at)
		StationQueue.promote(_queues[at], _cells[at])
		queued += StationQueue.size_of(_queues[at])
	GateCapacity.admit_all(self, _runtime, _stations, _queues, _cells, _opens, _places)
	for at in _stations:
		queued -= StationQueue.size_of(_queues[at])
	if queued != 0:
		_drop_members()
	if _joins.has(_candidate) and _joins[_candidate] <= tick:
		# The candidate has reached its place: a walker standing there.
		_joins.erase(_candidate)
		_changed = true
	var walkers: Array[Passenger] = []
	var before_at: Array[Vector2i] = []
	var before_end: Array[Vector2i] = []
	for id in _active:
		var u: Passenger = _units[id]
		var walker := u.stage == Passenger.Stage.TO_SECURITY and u.station != 0
		if walker and not _joins.has(id) and not _left.has(id):
			walkers.append(u)
			before_at.append(u.at)
			before_end.append(u.path_end())
	if not walkers.is_empty() or not _claims.is_empty():
		var claims_before := _claims.duplicate()
		var stranded: Array = []
		var joined := StationQueue.arrive(
			_sim.grid,
			_queues,
			_cells,
			_lines,
			walkers,
			_units,
			tick,
			stranded,
			_claims,
			_known,
			_admitted_cells()
		)
		if _claims != claims_before:
			_changed = true
		for u in joined:
			u.stage = Passenger.Stage.SECURITY_QUEUE
			_changed = true
			_drop_members()
		for u: Passenger in stranded:
			# A committed walker with no way to the line chooses again in the sim.
			_left[u.id] = true
			_active.erase(u.id)
			_changed = true
		# A walker the pass sent on, turned round or set off changes the next
		# tick's order and cells, so that tick is played.
		for i in walkers.size():
			if _changed:
				break
			var u := walkers[i]
			_changed = u.at != before_at[i] or u.path_end() != before_end[i]
	if not _waiting.is_empty():
		# The walkers each line has now, the candidate on its way among them.
		var counts := {}
		for u in walkers:
			if u.stage == Passenger.Stage.TO_SECURITY and not _left.has(u.id):
				counts[u.station] = counts.get(u.station, 0) + 1
		if _joins.has(_candidate):
			var own: int = _units[_candidate].station
			counts[own] = counts.get(own, 0) + 1
		_place_waiting(counts)
	# Queue member id -> what it held of its line before it set off or reached
	# a cell on this tick (_holds()).
	var held := {}
	# _active holds no copy cleared or gone from the replay.
	for id in _active:
		var u: Passenger = _units[id]
		if u.stage == Passenger.Stage.SECURITY_QUEUE and _move_up(u) and not _changed:
			held[id] = _holds(u.station, u.at, u.at)
		if u.is_moving():
			var from := u.at
			var step := u.path_index
			QueueRipple.walk(u, u.pace_mm(), tick)
			if u.at != from and not _changed:
				_changed = _reach_counts(u, from)
				if not _changed and u.stage == Passenger.Stage.SECURITY_QUEUE and not held.has(id):
					held[id] = _holds(u.station, from, u.path[step + 1])
	if not _changed and not held.is_empty():
		_changed = _free_moved(held)


## The stations whose scanner fault is repaired on this tick admit again
## from now on, before anything else of the tick, as StaffSim.step() clears
## the fault first.
func _admitted_cells() -> Dictionary:
	var out := {}
	for st: int in _runtime.records:
		var cells: Array = []
		for aid: int in (_runtime.records[st] as Dictionary).get("admitted", []):
			var a: Passenger = _units.get(aid)
			if a != null and a.stage == Passenger.Stage.SECURITY:
				cells.append(a.at)
		if not cells.is_empty():
			out[st] = cells
	return out


func _reopen() -> void:
	for at: int in _repairs.keys():
		if _repairs[at] <= tick:
			_repairs.erase(at)
			_opens[at] = true
			_changed = true


## The members of `station`'s queue and their indexes (StationQueue.members()),
## for the tick being played.
func _members_of(station: int) -> Array:
	if not _members.has(station):
		var members := StationQueue.members(_queues[station])
		var index := {}
		for i in members.size():
			index[members[i]] = i
		_members[station] = members
		_member_at[station] = index
	return _members[station]


## Drops the members cached by _members_of(): a queue has changed.
func _drop_members() -> void:
	_members.clear()
	_member_at.clear()


## PassengerStations.queue_move() on the copy, along the line as there
## (StationQueue.path_to()): true when it sets off.
func _move_up(u: Passenger) -> bool:
	if not _misplaced(u):
		return false
	var members := _members_of(u.station)
	var line: Array = _lines[u.station]
	if not QueueRipple.may_step(self, u, members, line, tick, false):
		return false
	var index: int = _member_at[u.station][u.id]
	var target := QueueRipple.target_index(self, members, line, index)
	var path := StationQueue.path_to(_sim.grid, line, u.at, target)
	if path.size() < 2:
		return false
	# The cell it steps onto is taken from now; when that moves the line's free
	# cell, the next tick is played (_step()).
	u.set_path(path)
	return true


## A queue member standing still away from its place on the line: it moves
## up on the next tick.
func _misplaced(u: Passenger) -> bool:
	if u.stage != Passenger.Stage.SECURITY_QUEUE or u.is_moving():
		return false
	_members_of(u.station)
	var index: int = _member_at[u.station].get(u.id, -1)
	var line: Array = _lines[u.station]
	return index >= 0 and index < line.size() and u.at != line[index]


## What a queue member of `station` standing on `at` and stepping onto `onto`
## (`at` when standing still) holds of its line's free cell
## (StationQueue.free_index()): one past the line index of each, 0 off the
## line.
func _holds(station: int, at: Vector2i, onto: Vector2i) -> int:
	if not _indexes.has(station):
		_indexes[station] = StationQueue.line_index(_lines[station])
	var index: Dictionary = _indexes[station]
	return maxi(int(index.get(at, -1)), int(index.get(onto, -1))) + 1


## Whether a line's free cell (StationQueue.free_index()) moved on this tick,
## when the queue members of `held` set off or reached a cell (id -> what each
## held before, _holds()) and nobody joined or left the queue: the line rules
## of the next tick then read another tail.
func _free_moved(held: Dictionary) -> bool:
	var stations := {}
	for id: int in held:
		stations[(_units[id] as Passenger).station] = true
	for station: int in stations:
		var queue: Dictionary = _queues[station]
		var rest := StationQueue.size_of(queue)
		var before := 0
		var after := 0
		for id: int in StationQueue.members(queue):
			var p: Passenger = _units[id]
			var now := _holds(station, p.at, p.path[p.path_index + 1] if p.is_moving() else p.at)
			if held.has(id):
				before = maxi(before, held[id])
				after = maxi(after, now)
			else:
				rest = maxi(rest, now)
		if maxi(rest, before) != maxi(rest, after):
			return true
	return false


## Whether walker `u`, which stepped from `was` onto a new cell on this tick,
## can change the next tick by it. One that stopped there can, and so can a
## walker to the queue (the line rules read its next step). A queue member
## walking on changes the next tick only through its line's free cell, which
## _step() compares. An admitted passenger walking on can only through
## _cell_counts().
func _reach_counts(u: Passenger, was: Vector2i) -> bool:
	if not u.is_moving() or u.stage == Passenger.Stage.TO_SECURITY:
		return true
	if u.stage == Passenger.Stage.SECURITY_QUEUE:
		return false
	return _cell_counts(u, was, u.at)


## Whether admitted passenger `u`, walking on past `to` after a step from
## `from`, changes what the next tick reads: the line rules read the line
## cells admitted passengers stand on (StationQueue.tail()), and a returning
## passenger gives up the berth once it has stepped off it
## (SecurityRuntime._advance_one()). Nothing else reads where an admitted
## passenger is while it walks on.
func _cell_counts(u: Passenger, from: Vector2i, to: Vector2i) -> bool:
	if u.security_phase == SecurityRuntime.Phase.LEAVE and u.path.size() >= 3:
		return true
	var line: Array = _lines[u.station]
	return line.has(from) or line.has(to)


## The walk, in mm, that moving admitted passenger `u` makes past the cell it
## steps onto before it reaches a cell that counts (_cell_counts(), or the end
## of its path): the ticks it walks through the cells between are not played.
func _walk_on_mm(u: Passenger) -> int:
	var mm := 0
	var i := u.path_index + 1
	while i + 1 < u.path.size() and not _cell_counts(u, u.path[i - 1], u.path[i]):
		mm += Passenger.segment_mm(u.path[i], u.path[i + 1])
		i += 1
	return mm


## The next tick on which something can change, or -1 when nothing will:
## work running out, a walker reaching a cell (it counts from the tick after,
## so a cell reached on this tick makes the next one count; a walker to the
## queue from the tick it reaches it; an admitted passenger walking on from
## the tick after the first cell that counts, _walk_on_mm()), a walker
## joining the queue, or the boarding of a front held for a gate place
## opening.
func _next_event() -> int:
	if _changed:
		_changed = false
		return tick + 1
	var best := -1
	for at in _stations:
		# The repack rate changes on the tick the helper arrives.
		if _helper_from[at] > tick and (best < 0 or _helper_from[at] < best):
			best = _helper_from[at]
		# The station admits again on the tick its fault is repaired.
		if _repairs.has(at) and (best < 0 or _repairs[at] < best):
			best = _repairs[at]
	for station: int in _claims:
		# The claim on a tail passes to a walker PASS_TICKS sooner there
		# (StationQueue._pass_claim()). While both walk, each one's ticks to
		# the tail fall by one a tick until it reaches a cell, an event of its
		# own, so the claim cannot pass between; a claimant standing still
		# can be passed by any tick, so every tick is played.
		var holder: Passenger = _units.get(_claims[station])
		var walking := holder != null and holder.stage == Passenger.Stage.TO_SECURITY
		if walking and not holder.is_moving() and not _left.has(holder.id):
			return tick + 1
	for id in _active:
		if _cleared.has(id) or _left.has(id):
			continue
		var u: Passenger = _units[id]
		var at := -1
		if _joins.has(id):
			at = maxi(_joins[id], tick + 1)
		elif u.stage == Passenger.Stage.TO_SECURITY and not u.is_moving():
			# Waiting for a place or for the line to move: the line's pass sets
			# it off on the tick after another's event changes either.
			pass
		elif u.is_moving():
			var left := Passenger.segment_mm(u.path[u.path_index], u.path[u.path_index + 1])
			var to_cell := left - u.seg_mm
			if u.stage == Passenger.Stage.SECURITY:
				to_cell += _walk_on_mm(u)
			at = tick + u.pace_ticks(to_cell) + 1
			# A walker to the queue may join on the tick it reaches the line
			# (StationQueue.arrive()), so that tick is played, not skipped. So
			# is the tick a queue member reaches a cell: one behind it, stepped
			# after it, sees it there on that tick (QueueRipple.may_step()),
			# and its halt_tick is set when its walk ends there.
			if u.stage in [Passenger.Stage.TO_SECURITY, Passenger.Stage.SECURITY_QUEUE]:
				at -= 1
			# Stepping off the pickup cell, it frees it half way
			# (SecurityRuntime._pickup_free()).
			var off: bool = (
				u.security_phase == SecurityRuntime.Phase.TO_BERTH
				or (
					u.security_phase == SecurityRuntime.Phase.LEAVE
					and u.at == (_pickups.get(u.station, Passenger.NO_CELL) as Vector2i)
				)
			)
			if off and u.seg_mm * 2 < left:
				@warning_ignore("integer_division")
				at = mini(at, tick + u.pace_ticks((left + 1) / 2 - u.seg_mm) + 1)
		elif u.stage == Passenger.Stage.SECURITY_QUEUE and _misplaced(u):
			at = tick + 1 if every_tick else _move_up_at(u)
		elif u.stuck == Passenger.Stuck.GATE_FULL and u.boarding_tick > tick:
			# A front held for a gate place needs none once its boarding opens
			# (GateCapacity.placed()), and is admitted on that tick.
			at = u.boarding_tick
		elif u.stage == Passenger.Stage.SECURITY and not (_works(u) and u.security_work > 0):
			# Standing inside with no work left: it waits for a cell or a place
			# that frees on a tick of its own, which is played.
			at = tick + 1
		# Work that has run out waits on something else, which is its own event.
		if u.stage == Passenger.Stage.SECURITY and _works(u) and u.security_work > 0:
			var rate := _runtime.rate_for(u.station, u)
			if rate > 0:
				var speed := _cached_speed(u.station, u.security_phase)
				var ends := SecurityRuntime.work_finish_tick(tick, u.security_work, rate, speed)
				at = ends if at < 0 else mini(at, ends)
		if at >= 0 and (best < 0 or at < best):
			best = at
	return tick + 1 if every_tick else best


## The next tick misplaced queue member `u` may step up on
## (QueueRipple.may_step()), or -1 when it waits on the one ahead walking or
## setting off, which happens on a tick the replay plays (its cell reached,
## its own move-up). Behind a roller that one has not stood STAND_TICKS yet,
## it is the tick it has.
func _move_up_at(u: Passenger) -> int:
	var members := _members_of(u.station)
	var line: Array = _lines[u.station]
	if QueueRipple.may_step(self, u, members, line, tick + 1, false):
		return tick + 1
	var index: int = _member_at[u.station][u.id]
	var ahead: Passenger = _units[members[index - 1]]
	if ahead.is_moving() or ahead.at != line[index - 1]:
		return -1
	return ahead.halt_tick + QueueRipple.STAND_TICKS


## Plays `ticks` ticks on which nothing changes: work runs down and walkers
## move, none of them reaching a new cell.
func _skip(ticks: int) -> void:
	if ticks <= 0:
		return
	for id in _active:
		if _cleared.has(id) or _left.has(id):
			continue
		var u: Passenger = _units[id]
		if u.stage == Passenger.Stage.SECURITY and _works(u) and u.security_work > 0:
			var rate := _runtime.rate_for(u.station, u)
			if rate > 0:
				var speed := _cached_speed(u.station, u.security_phase)
				var steps := SecurityRuntime.work_steps_in_range(tick, ticks, speed)
				u.security_work -= steps * rate
		if u.is_moving():
			u.walk(ticks * u.pace_mm())


func _cached_speed(station: int, phase: int) -> int:
	if staff == null:
		return 100
	var hf: int = _helper_from.get(station, -1)
	var helped := (
		hf >= 0
		and tick >= hf
		and (
			phase == SecurityRuntime.Phase.REPACK
			or (phase == SecurityRuntime.Phase.BODY_CHECK and not _runtime._has_repack(station))
		)
	)
	return int(_helper_speed[station]) if helped else int(_primary_speed[station])


static func _works(u: Passenger) -> bool:
	return SecurityRuntime.WORK_PHASES.has(u.security_phase as SecurityRuntime.Phase)
