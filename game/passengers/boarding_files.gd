class_name BoardingFiles
extends RefCounted
## The ordered boarding files (decision passenger-spacing-fixed-per-cause-
## standing-spots-staggered-unloading-ordered-files, part 3). Indoors each exit
## door has a file of the passengers walking to it (TO_EXIT), ordered by the
## walk left to the door cell. Outside, each plane door has a file of the
## passengers on the apron (APRON), ordered by the walk left to the plane, so
## walkers from different exit doors are spaced where their routes share a
## tail. A walker's step is capped so that it stays GAP_MM of walk behind the
## walker ahead of it in each file it is in. A walker that steps out onto the
## apron stays last in its door file, walk left -apron_mm, until it is GAP_MM
## out, so the next one indoors cannot catch it at the door.
##
## Admission: a walker joins a file, in order of walk left, as soon as the
## walker that would be ahead of it is at least GAP_MM ahead. Until then it is
## pending and stands where it is: a walker that has chosen its exit waits for
## its door file, and the head of a door file waits at the door for the apron
## file. While it waits in the line (not on a wait spot) it already holds the
## filed walkers it would come in ahead of GAP_MM back, and once it joins the
## one behind it is capped by it, so a waiting walker is never walked through
## (board 54c9e0ce). Pending walkers are
## admitted at the start of each tick (PassengerSim), file by file in (walk
## left, id) order. Nothing is released on a timer: the head of a file always
## walks on or leaves it, so every wait ends.
##
## Not guaranteed: right after a walker joins, the one behind it can be closer
## than GAP_MM for a few ticks; it is capped at once, so it never moves closer
## and the gap only grows. Walkers in different files are not spaced from each
## other,
## so an indoor corridor shared by two doors' routes and the apron before the
## routes join stay unspaced, and walkers not heading out (seated, standing,
## queuing) are not spaced from walkers in a file. A pending walker that
## chose its exit within GAP_MM of one already waiting walks to a wait spot
## and joins from there (`waiters`, FileWaiters); its walk back to its point
## counts as walk left for the walkers it is spaced from (_left()): it joins once
## the walker ahead is GAP_MM from its point. With no free spot it waits pending
## on its own point, keeping its exit, until one frees.

## The least walk between two walkers in one file, in mm (ROLLER_GAP_MM behind a pulled roller).
const GAP_MM := 700
const ROLLER_GAP_MM := 1400
## Tighter single-body gap for bus riders rushing up airstairs during DOORS_CLOSED grace.
const BUS_GRACE_GAP_MM := 450
## A save with no walker in any file.
const EMPTY := {"doors": [], "planes": [], "pending": [], "delayed": [], "waiters": []}

## The pending walkers' wait spots (saved under "waiters").
var waiters := FileWaiters.new()

## Exit door id -> passenger ids, the one nearest the door first.
var _doors: Dictionary = {}
## Plane key (plane_key()) -> passenger ids, the one nearest the plane first.
var _planes: Dictionary = {}
var _door_of: Dictionary = {}
var _plane_of: Dictionary = {}
## Passenger id -> true, while it waits for admission to its next file.
var _pending: Dictionary = {}
## Passenger id -> true once the files held it back while it was late (a
## runner caught behind a slower walker, or waiting to join), until it leaves
## the walk out (forget()): a miss then counts as the terminal's crowding.
var _delayed: Dictionary = {}
## Derived: "door|model" -> {"points", "mm", "plane"}, the walk from an exit
## door to the door of a plane drawn with that model (apron_of()).
var _aprons: Dictionary = {}
var _aprons_site: SiteDefinition
## Derived: the forecast's known walkers (own_times() entries) on _known_tick.
var _known: Array = []
var _known_sim_id := 0
var _known_tick := -1
var _known_rev := -1
var _known_env_rev := -1
var _known_route_ver := -1
var _known_sig := 0
var _known_gate_sig := 0
var _known_has_dynamic := false
var _known_next_boarding_tick := JourneyForecast.NEVER
var _seated_own := {}
var _seated_own_key := {}
var _plane_schedules := {}


## The key of the plane door a walk outside ends at.
static func plane_key(point: Vector3) -> Vector3i:
	return Vector3i(roundi(point.x * 1000.0), roundi(point.y * 1000.0), roundi(point.z * 1000.0))


## The walk left in the door file: to the door cell indoors, and minus the
## distance out on the apron.
static func door_left(p: Passenger) -> int:
	if p.stage == Passenger.Stage.APRON:
		return -p.apron_mm
	return p.remaining_mm()


static func plane_left(p: Passenger) -> int:
	return p.apron_total_mm() - p.apron_mm


## Minimum walk gap behind `ahead` in mm: clears a pulled roller when `ahead` pulls one.
static func gap_mm_behind(ahead: Passenger) -> int:
	if ahead != null and QueueRipple.pulls_roller(ahead):
		return ROLLER_GAP_MM
	return GAP_MM


## Ticks one walker adds behind another in a file, at a walk: the gap, plus
## one tick because a follower stepped before its predecessor in a tick sees
## where the predecessor was on the tick before.
static func step_ticks() -> int:
	return JourneyForecast.walk_ticks(GAP_MM) + 1


static func step_ticks_for(ahead: Passenger) -> int:
	return JourneyForecast.walk_ticks(gap_mm_behind(ahead)) + 1


## Clears what is derived from the layout and the passengers.
func clear_derived() -> void:
	_aprons.clear()
	_known.clear()
	_known_sim_id = 0
	_known_tick = -1
	_known_rev = -1
	_known_env_rev = -1
	_known_route_ver = -1
	_known_sig = 0
	_known_gate_sig = 0
	_known_has_dynamic = false
	_known_next_boarding_tick = JourneyForecast.NEVER
	_seated_own.clear()
	_seated_own_key.clear()
	_plane_schedules.clear()


## The walk outside from exit door `door`: {"points", "mm", "plane"}, with
## "plane" null when the door has no walk. For passenger `p` it ends at the
## door of the plane its flight is drawn with (PlaneClasses.flight_model());
## with none, at the stand's door.
func apron_of(sim: PassengerSim, door: int, p: Passenger = null) -> Dictionary:
	if _aprons_site != sim.site:
		_aprons.clear()
		_aprons_site = sim.site
	var model := PlaneClasses.flight_model(sim.flights, p.flight_id) if p != null else ""
	var key := "%d|%s" % [door, model]
	if not _aprons.has(key):
		var walk := Passenger.new()
		walk.apron = OutsideWalks.departure(sim, door, model)
		var plane: Variant = null
		if not walk.apron.is_empty():
			plane = plane_key(walk.apron.back())
		_aprons[key] = {"points": walk.apron, "mm": walk.apron_total_mm(), "plane": plane}
	return _aprons[key]


## Whether passenger `id` is in a file or waiting to join one.
func holds(id: int) -> bool:
	return _door_of.has(id) or _plane_of.has(id) or _pending.has(id)


func is_pending(id: int) -> bool:
	return _pending.has(id)


## The exit door whose file holds `id`, or 0.
func door_of(id: int) -> int:
	return _door_of.get(id, 0)


## The ids in exit door `door`'s file, the one nearest the door first.
func door_file(door: int) -> Array[int]:
	var out: Array[int] = []
	out.assign(_doors.get(door, []))
	return out


## The ids in the apron file that holds `id`, the one nearest the plane first;
## empty when `id` is in none.
func plane_file_of(id: int) -> Array[int]:
	var out: Array[int] = []
	if _plane_of.has(id):
		out.assign(_planes[_plane_of[id]])
	return out


## `p`, which has just chosen its exit, joins that door's file, or is pending
## with its exit, the waiters placed again (FileWaiters.place(): a wait spot
## where it is crowded, or its own point until one frees). A walker on a wait
## spot also waits while its walk back would bring it within the gap of another
## waiter (FileWaiters.may_return()). Returns whether it joined.
func join_door(sim: PassengerSim, p: Passenger) -> bool:
	var door := p.exit_object
	if sim.layout.bus_exits.has(door):
		_hold(p.id, false)
		return true
	var ids: Array = _doors.get(door, [])
	var at := _slot(sim, ids, _left(p), p.id, true, door_left(p))
	if at < 0 or not waiters.may_return(sim, self, p):
		_hold(p.id, true)
		waiters.place(sim, self)
		return false
	ids.insert(at, p.id)
	_doors[door] = ids
	_door_of[p.id] = door
	_hold(p.id, false)
	return true


## `p`, the head of its door file standing at the door, joins the apron file
## of its door's walk, or waits at the door. Returns whether it joined (a door
## with no walk outside has no apron file to join).
func join_plane(sim: PassengerSim, p: Passenger) -> bool:
	if sim.layout.bus_exits.has(p.exit_object):
		if p.apron.is_empty():
			_hold(p.id, false)
			return true
		var bus_key := plane_key(p.apron.back())
		var lane_ids: Array = _planes.get(bus_key, [])
		var left := plane_left(p)
		var pos := lane_ids.size()
		for k in lane_ids.size():
			var other := sim.get_passenger(lane_ids[k])
			var theirs := plane_left(other)
			if left < theirs or (left == theirs and p.id < other.id):
				pos = k
				break
		lane_ids.insert(pos, p.id)
		_planes[bus_key] = lane_ids
		_plane_of[p.id] = bus_key
		_hold(p.id, false)
		return true
	var apron := apron_of(sim, p.exit_object, p)
	if apron["plane"] == null:
		_hold(p.id, false)
		return true
	var ids: Array = _planes.get(apron["plane"], [])
	var at := _slot(sim, ids, apron["mm"], p.id, false)
	if at < 0:
		_hold(p.id, true)
		return false
	ids.insert(at, p.id)
	_planes[apron["plane"]] = ids
	_plane_of[p.id] = apron["plane"]
	_hold(p.id, false)
	return true


## `p`'s route changed: it leaves its door file and joins again by its new
## walk left, or waits. Out on the apron (a new walk to the same plane door,
## OutsideWalks) it takes its place in its apron file again by its new walk
## left at once, and stays in its door file: its walk so far is kept.
func reroute(sim: PassengerSim, p: Passenger) -> void:
	if sim.layout.bus_exits.has(p.exit_object):
		return
	if p.stage == Passenger.Stage.APRON:
		_resort_plane(sim, p)
		return
	leave(p.id)
	join_door(sim, p)


## Puts apron walker `p` in its place in its apron file by walk left. The
## walker now behind it is capped from its next step on.
func _resort_plane(sim: PassengerSim, p: Passenger) -> void:
	if not _plane_of.has(p.id):
		return
	var ids: Array = _planes[_plane_of[p.id]]
	ids.erase(p.id)
	var at := ids.size()
	for k in ids.size():
		var other := sim.get_passenger(ids[k])
		if (
			plane_left(p) < plane_left(other)
			or (plane_left(p) == plane_left(other) and p.id < other.id)
		):
			at = k
			break
	ids.insert(at, p.id)


## Takes `id` out of every file and the pending set; a wait spot it kept is
## dropped, and it walks back from it (FileWaiters.drop()).
func leave(id: int) -> void:
	_hold(id, false)
	waiters.drop(id)
	_take(_doors, _door_of, id)
	_take(_planes, _plane_of, id)


## Marks `id` pending (`on`) or not.
func _hold(id: int, on: bool) -> void:
	if on:
		_pending[id] = true
	else:
		_pending.erase(id)


## After `p` stepped: once its clearance gap out on the apron it leaves its door file.
func moved(p: Passenger) -> void:
	if p.stage == Passenger.Stage.APRON and _door_of.has(p.id) and p.apron_mm >= gap_mm_behind(p):
		_take(_doors, _door_of, p.id)


## How far `p` may walk this tick, at most `speed`: nothing while pending, and
## never closer than GAP_MM behind the walker ahead in each of its files, or
## behind a walker waiting to join its door file in the line (_room_behind_waiting()).
func allowed(sim: PassengerSim, p: Passenger, speed: int) -> int:
	if _pending.has(p.id):
		return 0
	var step := speed
	if _door_of.has(p.id):
		step = mini(step, _room(sim, _doors[_door_of[p.id]], p, true))
		step = mini(step, _room_behind_waiting(sim, _door_of[p.id], p))
	if _plane_of.has(p.id):
		step = mini(step, _room(sim, _planes[_plane_of[p.id]], p, false))
	return step


## The step `p`, at `speed`, takes along its path this tick (allowed()),
## noting when the files held it back while it was late. A walker with a wait
## spot walks to it while pending, and back to its point first once filed
## (FileWaiters.step()).
func step_of(sim: PassengerSim, p: Passenger, speed: int) -> int:
	var step := allowed(sim, p, speed)
	if p.late and step < speed:
		_delayed[p.id] = true
	return waiters.step(sim, p, _pending.has(p.id), step, speed)


## Whether the files held `p` back while it was late, on its way out.
func was_delayed(id: int) -> bool:
	return _delayed.has(id)


## `id` has left the walk out (made, missed or turned away): its delay is
## forgotten, and its wait spot given up.
func forget(id: int) -> void:
	_delayed.erase(id)
	waiters.forget(id)


## The pending walkers in admission order: those waiting at a door for the
## apron (in their door file, at the door), by plane, walk left and id, then
## those waiting for a door file, by door, walk left and id.
func pending_order(sim: PassengerSim) -> Array[Passenger]:
	var keyed := []
	for id: int in _pending:
		var p := sim.get_passenger(id)
		if _door_of.has(id):
			var apron := apron_of(sim, p.exit_object, p)
			var plane: Vector3i = apron["plane"] if apron["plane"] != null else Vector3i.ZERO
			keyed.append([0, plane.x, plane.y, plane.z, apron["mm"], id])
		else:
			keyed.append([1, p.exit_object, 0, 0, door_left(p) + waiters.owed_mm(id), id])
	keyed.sort()
	var out: Array[Passenger] = []
	for entry: Array in keyed:
		out.append(sim.get_passenger(entry[5]))
	return out


## The files for a save: door files by door id, apron files by plane, pending
## ids in id order.
func to_dict() -> Dictionary:
	var doors := []
	var door_ids: Array = _doors.keys()
	door_ids.sort()
	for door: int in door_ids:
		doors.append({"door": door, "passengers": (_doors[door] as Array).duplicate()})
	var planes := []
	var keys: Array = _planes.keys()
	keys.sort()
	for key: Vector3i in keys:
		planes.append({"passengers": (_planes[key] as Array).duplicate()})
	var pending: Array = _pending.keys()
	pending.sort()
	var delayed: Array = _delayed.keys()
	delayed.sort()
	return {
		"doors": doors,
		"planes": planes,
		"pending": pending,
		"delayed": delayed,
		"waiters": waiters.to_list(),
	}


## A saved to_dict() checked against the loaded passengers by id (with the
## sim's layout rebuilt from the loaded grid): {"files": BoardingFiles} or
## {"error": text}. Every walker heading out with an exit chosen must be in its
## door file or pending, every apron walker in the apron file of its walk's
## plane and, while under GAP_MM out, in its door file; walk left never goes
## down along a file (the gap a walker had to the one ahead when it joined is
## not checked again, since the one behind a newcomer may stand closer for a
## few ticks); every walker heading for an exit, filed or pending, heads for
## an open exit of the loaded layout along a path that ends at its cell; a
## pending walker in a door file stands at the door, with only apron walkers
## ahead of it; a delayed walker is on its way out.
static func checked(
	data: Variant, by_id: Dictionary, sim: PassengerSim, standing := {}
) -> Dictionary:
	if (
		typeof(data) != TYPE_DICTIONARY
		or (data as Dictionary).size() != 5
		or typeof(data.get("doors")) != TYPE_ARRAY
		or typeof(data.get("planes")) != TYPE_ARRAY
		or typeof(data.get("pending")) != TYPE_ARRAY
		or typeof(data.get("delayed")) != TYPE_ARRAY
	):
		return {"error": "boarding must hold the lists doors, planes, pending, delayed, waiters"}
	var files := BoardingFiles.new()
	# Wait spots first: a door file is in order of walk left, walk back included.
	var spots := files.waiters.load_list(data["waiters"], by_id, sim, files, standing)
	if spots != "":
		return {"error": spots}
	for entry: Variant in data["doors"]:
		var problem := files._load_door(entry, by_id, sim)
		if problem != "":
			return {"error": problem}
	for entry: Variant in data["planes"]:
		var problem := files._load_plane(entry, by_id, sim)
		if problem != "":
			return {"error": problem}
	for value: Variant in data["pending"]:
		var problem := files._load_pending(value, by_id, sim)
		if problem != "":
			return {"error": problem}
	for value: Variant in data["delayed"]:
		var id := int(value) if WholeNumber.is_whole(value) else 0
		var p: Passenger = by_id.get(id)
		var out := p != null and p.stage in [Passenger.Stage.TO_EXIT, Passenger.Stage.APRON]
		if not out or files._delayed.has(id):
			return {"error": "delayed walker %s is unknown, repeated or not on its way out" % value}
		files._delayed[id] = true
	var kept := files.waiters.held_problem(files)
	if kept != "":
		return {"error": kept}
	var missing := files._unfiled(by_id, sim)
	if missing != "":
		return {"error": missing}
	return {"files": files}


## The tick `p` reaches the plane door, from its own times (`own`,
## JourneyForecast.own_times()) and the walkers known on this tick that reach
## the same plane door ahead of it. The model has two places walkers pass one
## at a time: each exit door and the plane door. They pass a door in the order
## of their own times, ties to the lower id, each at least step_ticks() after
## the one before, and a walker held for the apron waits at its door, which
## holds back the next one indoors. Walkers yet to come that the sim does not
## have now are not predicted.
func queued(sim: PassengerSim, p: Passenger, own: Dictionary) -> int:
	if own["plane"] == null:
		return own["plane_tick"]
	var sched := _plane_schedule(sim, own["plane"])
	var plane_entries: Array = sched["entries"]
	if plane_entries.is_empty():
		return own["plane_tick"]
	var by_id: Dictionary = sched["by_id"]
	if by_id.has(p.id):
		var ke: Dictionary = by_id[p.id]
		if (
			ke["door"] == own["door"]
			and ke["door_tick"] == own["door_tick"]
			and ke["plane_tick"] == own["plane_tick"]
			and ke["trail"] == own["trail"]
			and int(ke.get("enter_tick", -1)) == int(own.get("enter_tick", -1))
			and sim.get_passenger(p.id) == p
			and (own["door_tick"] >= 0 or own["trail"] >= gap_mm_behind(p))
		):
			return int(sched["arrive"].get(p.id, own["plane_tick"]))
	elif own["door_tick"] >= 0:
		var door: int = own["door"]
		if (
			own["door_tick"] > int(sched["door_free_end"].get(door, -JourneyForecast.NEVER))
			and own["door_tick"] > int(sched["corridor_free_end"].get(door, -JourneyForecast.NEVER))
			and own["door_tick"] > int(sched["max_door_tick"].get(door, -JourneyForecast.NEVER))
			and own["plane_tick"] > int(sched["plane_free_end"])
		):
			return own["plane_tick"]
	var mine := own.duplicate()
	mine["id"] = p.id
	var entries := [mine]
	for e: Dictionary in plane_entries:
		if e["id"] != p.id:
			entries.append(e)
	if entries.size() == 1:
		return own["plane_tick"]
	return _simulate_plane(sim, p, entries, p.id)


func _plane_schedule(sim: PassengerSim, plane: Variant) -> Dictionary:
	known(sim)
	if _plane_schedules.has(plane):
		return _plane_schedules[plane]
	var entries := []
	var by_id := {}
	var max_door_tick := {}
	for e: Dictionary in _known:
		if e["plane"] == plane:
			entries.append(e)
			by_id[e["id"]] = e
			if e["door_tick"] >= 0:
				var door: int = e["door"]
				max_door_tick[door] = maxi(
					int(max_door_tick.get(door, -JourneyForecast.NEVER)), int(e["door_tick"])
				)
	var state := {}
	if not entries.is_empty():
		_simulate_plane(sim, null, entries, 0, state)
	var sched := {
		"entries": entries,
		"by_id": by_id,
		"arrive": state.get("arrive", {}),
		"plane_free_end": state.get("plane_free_end", -JourneyForecast.NEVER),
		"door_free_end": state.get("door_free_end", {}),
		"corridor_free_end": state.get("corridor_free_end", {}),
		"max_door_tick": max_door_tick,
	}
	_plane_schedules[plane] = sched
	return sched


func _simulate_plane(
	sim: PassengerSim, p: Passenger, entries: Array, stop_id := 0, out_state: Dictionary = {}
) -> int:
	var outside := []
	var inside := {}
	var door_free := {}
	var corridor_free := {}
	var outside_free := {}
	var popped := {}
	var overtaken := {}
	var self_id := p.id if p != null else -1
	for e: Dictionary in entries:
		if e["door_tick"] < 0:
			outside.append([e["plane_tick"], e["id"], e])
			# Still in its door file: the next walker indoors waits for it.
			var ep := p if (p != null and e["id"] == self_id) else sim.get_passenger(e["id"])
			var out_gap := gap_mm_behind(ep)
			if e["trail"] < out_gap and e["id"] != stop_id:
				var free: int = sim.tick + JourneyForecast.walk_ticks(out_gap - e["trail"]) + 1
				door_free[e["door"]] = maxi(door_free.get(e["door"], free), free)
				corridor_free[e["door"]] = maxi(corridor_free.get(e["door"], free), free)
				outside_free[e["door"]] = maxi(outside_free.get(e["door"], free), free)
		else:
			var list: Array = inside.get(e["door"], [])
			list.append([e["door_tick"], e["id"], e])
			inside[e["door"]] = list
	outside.sort()
	var doors: Array = inside.keys()
	doors.sort()
	for door: int in doors:
		(inside[door] as Array).sort()
	var o := 0
	var plane_free := -JourneyForecast.NEVER
	var arrive_map := {}
	while true:
		# The next walker to the plane door: the first outside, or the first
		# indoors at each door, whichever is due soonest. A later-entering
		# walker whose own door_tick precedes a delayed head's corridor_free
		# joins ahead of it in walk-left.
		var best: Array = []
		if o < outside.size():
			best = [outside[o][0], outside[o][1], 0, 0, -1]
		for door: int in doors:
			var list: Array = inside[door]
			if list.is_empty():
				continue
			var delays: Array = overtaken.get(door, [])
			var pick := _next_door_pick(
				sim,
				p,
				sim.tick,
				list,
				corridor_free.get(door, -JourneyForecast.NEVER),
				outside_free.get(door, -JourneyForecast.NEVER),
				popped.get(door, []),
				delays
			)
			var e: Dictionary = list[pick][2]
			var at_door := maxi(e["door_tick"], door_free.get(door, e["door_tick"]))
			var due: int = e["plane_tick"] + at_door - e["door_tick"]
			if best.is_empty() or due < best[0] or (due == best[0] and e["id"] < best[1]):
				best = [due, e["id"], door, at_door, pick]
		if best.is_empty():
			break
		var arrive := maxi(best[0], plane_free)
		var best_p := p if (p != null and best[1] == self_id) else sim.get_passenger(best[1])
		var best_gap_mm := gap_mm_behind(best_p)
		var best_step_ticks := step_ticks_for(best_p)
		plane_free = arrive + best_step_ticks
		if best[2] == 0:
			o += 1
		else:
			var door: int = best[2]
			var picked: Dictionary = (inside[door] as Array).pop_at(best[4])[2]
			# It leaves the door when the apron has room, and the next one
			# indoors reaches the door a gap after that. A pending walker on a
			# wait spot is off the line and does not delay corridor_free behind
			# it until admitted.
			door_free[door] = best[3] + arrive - best[0] + best_step_ticks
			var walk_gap := JourneyForecast.walk_ticks(best_gap_mm)
			if not (_pending.has(picked["id"]) and waiters.owed_mm(picked["id"]) > 0):
				corridor_free[door] = (
					maxi(corridor_free.get(door, picked["door_tick"]), picked["door_tick"])
					+ walk_gap
				)
				var door_popped: Array = popped.get(door, [])
				door_popped.append(picked)
				popped[door] = door_popped
			if best[4] > 0:
				var delays: Array = overtaken.get(door, [])
				delays.append([int(picked.get("enter_tick", sim.tick)), walk_gap])
				overtaken[door] = delays
		if stop_id != 0 and best[1] == stop_id:
			return arrive
		arrive_map[best[1]] = arrive
	out_state["arrive"] = arrive_map
	out_state["plane_free_end"] = plane_free
	out_state["door_free_end"] = door_free
	out_state["corridor_free_end"] = corridor_free
	return entries[0]["plane_tick"] if stop_id != 0 else 0


func _next_door_pick(
	sim: PassengerSim,
	p: Passenger,
	now: int,
	list: Array,
	free_at: int,
	out_free: int,
	popped: Array,
	delays: Array
) -> int:
	var head: Dictionary = list[0][2]
	var base := maxi(head["door_tick"], free_at)
	if base > head["door_tick"]:
		for idx in range(1, list.size()):
			var cand: Dictionary = list[idx][2]
			if cand["door_tick"] >= base:
				break
			var enter := int(cand.get("enter_tick", now))
			if enter <= now:
				continue
			var delay_ticks := 0
			for d: Array in delays:
				if int(d[0]) >= enter:
					delay_ticks += int(d[1])
			if cand["door_tick"] >= base - delay_ticks:
				continue
			if _clears_corridor(sim, p, now, enter, cand["door_tick"], out_free, popped, list, idx):
				return idx
	return 0


func _clears_corridor(
	sim: PassengerSim,
	p: Passenger,
	now: int,
	enter: int,
	cand_door: int,
	out_free: int,
	popped: Array,
	list: Array,
	until_idx: int
) -> bool:
	var cand_rem := cand_door - enter
	var has_prev := false
	var prev_rem := 0
	var prev_walk_gap := 0
	for u: Dictionary in popped:
		var start := maxi(now, int(u.get("enter_tick", now)))
		if start >= enter:
			continue
		prev_rem = _next_corridor_rem(u, start, enter, out_free, prev_walk_gap, has_prev, prev_rem)
		var u_p := p if (p != null and u["id"] == p.id) else sim.get_passenger(u["id"])
		prev_walk_gap = JourneyForecast.walk_ticks(gap_mm_behind(u_p))
		has_prev = true
	for j in range(until_idx):
		var w: Dictionary = list[j][2]
		if _pending.has(w["id"]) and waiters.owed_mm(w["id"]) > 0:
			continue
		var start := maxi(now, int(w.get("enter_tick", now)))
		if start >= enter:
			return false
		prev_rem = _next_corridor_rem(w, start, enter, out_free, prev_walk_gap, has_prev, prev_rem)
		var w_p := p if (p != null and w["id"] == p.id) else sim.get_passenger(w["id"])
		prev_walk_gap = JourneyForecast.walk_ticks(gap_mm_behind(w_p))
		has_prev = true
		if cand_rem >= prev_rem:
			return false
	return true


static func _next_corridor_rem(
	u: Dictionary,
	start: int,
	enter: int,
	out_free: int,
	walk_gap: int,
	has_prev: bool,
	prev_rem: int
) -> int:
	if not has_prev:
		var floor_rem: int = u["door_tick"] - enter
		if out_free > -JourneyForecast.NEVER:
			floor_rem = maxi(floor_rem, mini(0, out_free - enter))
		return floor_rem
	return mini(u["door_tick"] - start, maxi(u["door_tick"] - enter, prev_rem + walk_gap))


## The walkers the forecast knows of, each with its own times
## (JourneyForecast.own_times() at a walk, routed once airside and unrouted
## while still in security, plus "id"), worked out once per tick: every
## passenger out to the plane, airside and not on a facility visit, or
## committed to a security station (walking to or queuing at it once boarding
## opens, or inside it). One coming out of security can enter a file's way
## ahead of a delayed walker and hold it back (board 54c9e0ce), so it is
## known from its security forecast, one replay per station for all it holds
## (_cleared_at()).
func known(sim: PassengerSim) -> Array:
	var sim_id := sim.get_instance_id()
	var route_ver := sim.grid.route_version() if sim.grid != null else -1
	var gate_sig := _gate_open_sig(sim)
	if (
		_known_sim_id == sim_id
		and _known_tick == sim.tick
		and _known_rev == sim.revision
		and _known_env_rev == sim.env_revision
		and _known_route_ver == route_ver
		and _known_gate_sig == gate_sig
	):
		return _known
	var same_env := (
		_known_sim_id == sim_id
		and _known_env_rev == sim.env_revision
		and _known_route_ver == route_ver
	)
	if not same_env:
		_seated_own.clear()
		_seated_own_key.clear()
	var scan := _scan_known_state(sim, gate_sig)
	var sig := int(scan[0])
	var has_dynamic := bool(scan[1])
	var next_boarding := int(scan[2])
	if (
		same_env
		and _known_tick >= 0
		and not has_dynamic
		and not _known_has_dynamic
		and sig == _known_sig
		and sim.tick < _known_next_boarding_tick
	):
		_known_tick = sim.tick
		_known_rev = sim.revision
		_known_gate_sig = gate_sig
		return _known
	_known_sim_id = sim_id
	_known_tick = sim.tick
	_known_rev = sim.revision
	_known_env_rev = sim.env_revision
	_known_route_ver = route_ver
	_known_sig = sig
	_known_gate_sig = gate_sig
	_known_has_dynamic = has_dynamic
	_known_next_boarding_tick = next_boarding
	_known = []
	_plane_schedules.clear()
	var screened := {}
	for q in sim._passengers:
		var sec := StageKinds.leg(q.stage) == StageKinds.Leg.SECURITY and q.station != 0
		if sec and (q.stage == Passenger.Stage.SECURITY or sim.tick >= q.boarding_tick):
			var ids: Array = screened.get(q.station, [])
			ids.append(q.id)
			screened[q.station] = ids
	var cleared := {}
	for station: int in screened:
		cleared.merge(_cleared_at(sim, station, screened[station]))
	for q in sim._passengers:
		var leg := StageKinds.leg(q.stage)
		var out := leg == StageKinds.Leg.AIRSIDE or leg == StageKinds.Leg.APRON
		var sec := (
			leg == StageKinds.Leg.SECURITY
			and q.station != 0
			and (q.stage == Passenger.Stage.SECURITY or sim.tick >= q.boarding_tick)
		)
		if q.is_done() or q.is_arriving() or not (out or sec):
			continue
		var own: Dictionary
		var can_cache_seated := (
			(q.stage == Passenger.Stage.SITTING_DOWN or q.stage == Passenger.Stage.SEATED)
			and sim.tick < q.boarding_tick
		)
		if can_cache_seated:
			var f_gate := sim.flights.flight_gate(q.flight_id) if sim.flights != null else ""
			var f_stand := sim.flights.flight_stand_id(q.flight_id) if sim.flights != null else ""
			var skey := [
				int(q.stage),
				q.seat_front,
				q.boarding_tick,
				q.flight_id,
				q.carry_on,
				f_gate,
				f_stand,
				PassengerGates.gate_open(sim, q),
				JourneyForecast.bus_cycle_margin(sim, q.flight_id),
			]
			if _seated_own.has(q.id) and _seated_own_key.get(q.id) == skey:
				own = (_seated_own[q.id] as Dictionary).duplicate()
			else:
				own = JourneyForecast.own_times(sim, q, sim.tick, true, -1)
				if not own.is_empty():
					own["id"] = q.id
					_seated_own[q.id] = own.duplicate()
					_seated_own_key[q.id] = skey
		else:
			own = JourneyForecast.own_times(
				sim, q, sim.tick, leg != StageKinds.Leg.SECURITY, cleared.get(q.id, -1)
			)
		if not own.is_empty():
			own["id"] = q.id
			_known.append(own)
	return _known


func _gate_open_sig(sim: PassengerSim) -> int:
	var sig := 17
	if sim.layout != null and sim.layout.by_gate:
		for gate: String in sim.layout.gate_desk_ids:
			var desk := int(sim.layout.gate_desk_ids[gate])
			sig = sig * 31 + gate.hash()
			sig = sig * 31 + desk
			sig = sig * 31 + int(sim._is_open(desk))
	return sig


func _scan_known_state(sim: PassengerSim, gate_sig: int) -> Array:
	var sig := gate_sig
	var has_dynamic := false
	var next_boarding := JourneyForecast.NEVER
	for q in sim._passengers:
		if q.is_done() or q.is_arriving():
			continue
		var leg := StageKinds.leg(q.stage)
		if leg == StageKinds.Leg.SECURITY:
			if q.station != 0:
				if q.stage == Passenger.Stage.SECURITY or sim.tick >= q.boarding_tick:
					has_dynamic = true
				elif q.boarding_tick < next_boarding:
					next_boarding = q.boarding_tick
			continue
		if leg != StageKinds.Leg.AIRSIDE and leg != StageKinds.Leg.APRON:
			continue
		var settled_wait := (
			q.stage == Passenger.Stage.SITTING_DOWN
			or q.stage == Passenger.Stage.SEATED
			or q.stage == Passenger.Stage.STANDING
		)
		if settled_wait and sim.tick < q.boarding_tick:
			if q.boarding_tick < next_boarding:
				next_boarding = q.boarding_tick
		else:
			has_dynamic = true
		var f_gate := sim.flights.flight_gate(q.flight_id) if sim.flights != null else ""
		var f_stand := sim.flights.flight_stand_id(q.flight_id) if sim.flights != null else ""
		sig = sig * 31 + q.id
		sig = sig * 31 + int(q.stage)
		sig = sig * 31 + q.at.x * 131 + q.at.y
		sig = sig * 31 + q.seat_front.x * 131 + q.seat_front.y
		sig = sig * 31 + q.boarding_tick
		sig = sig * 31 + q.carry_on
		sig = sig * 31 + q.exit_object
		sig = sig * 31 + q.flight_id.hash()
		sig = sig * 31 + f_gate.hash()
		sig = sig * 31 + f_stand.hash()
		sig = sig * 31 + int(PassengerGates.gate_open(sim, q))
		sig = sig * 31 + JourneyForecast.bus_cycle_margin(sim, q.flight_id)
	return [sig, has_dynamic, next_boarding]


## SecurityForecast.eta() of each of `ids`, all admitted to `station`
## (SecurityForecast.clearances()): id -> ticks until cleared, ids left out
## when the station cannot be used (eta() then answers alone).
static func _cleared_at(sim: PassengerSim, station: int, ids: Array) -> Dictionary:
	return SecurityForecast.clearances(sim, station, ids)


## `p`'s walk left in its door file (door_left()), with its walk back from a
## wait spot.
func _left(p: Passenger) -> int:
	return door_left(p) + waiters.back_mm(p.id)


## The step `p` may take behind the walker ahead of it in `ids`.
func _room(sim: PassengerSim, ids: Array, p: Passenger, in_door: bool) -> int:
	var k := ids.find(p.id)
	if k <= 0:
		return JourneyForecast.NEVER_MM
	var ahead := sim.get_passenger(ids[k - 1])
	var mine := _left(p) if in_door else plane_left(p)
	var theirs := _left(ahead) if in_door else plane_left(ahead)
	var gap := gap_mm_behind(ahead)
	if (
		not in_door
		and sim.layout.bus_exits.has(p.exit_object)
		and sim.flights != null
		and sim.flights.is_doors_closed(p.flight_id)
	):
		gap = BUS_GRACE_GAP_MM
	return maxi(0, mine - theirs - gap)


## The step filed walker `p` may take behind the walkers waiting to join door
## `door`'s file that it would come in behind (walk left, _left(), below its
## own): each holds it gap_mm_behind(q) back, as it will once it joins, so a walker that
## turns pending in the line ahead is never walked into (board 54c9e0ce). One
## standing on its wait spot is off the line and holds no one: the line walks
## past it. Pending walkers wait only on walkers ahead of them, so no wait
## loops back.
func _room_behind_waiting(sim: PassengerSim, door: int, p: Passenger) -> int:
	var room := JourneyForecast.NEVER_MM
	var mine := _left(p)
	for id: int in _pending:
		var q := sim.get_passenger(id)
		if _door_of.has(id) or q.exit_object != door or waiters.at_spot(q):
			continue
		var theirs := _left(q)
		if theirs < mine or (theirs == mine and id < p.id):
			room = mini(room, maxi(0, mine - theirs - gap_mm_behind(q)))
	return room


## Where a walker with walk left `left` and id `id` goes in `ids`, or -1 when
## it would be closer than gap_mm_behind(ahead) to the walker ahead. The walker behind it
## may be closer: it is capped by the newcomer from the next step on. In a
## door file the walk left counts a walk back from a wait spot (_left()), and
## the gap is taken from the newcomer's own point (`from`, its door_left()), so
## one on a wait spot joins once the walker ahead is gap_mm_behind(ahead) from its point.
func _slot(sim: PassengerSim, ids: Array, left: int, id: int, in_door: bool, from := -1) -> int:
	var at := ids.size()
	for k in ids.size():
		var other := sim.get_passenger(ids[k])
		var theirs := _left(other) if in_door else plane_left(other)
		if left < theirs or (left == theirs and id < other.id):
			at = k
			break
	if at > 0:
		var ahead := sim.get_passenger(ids[at - 1])
		var gap_from := from if from >= 0 else left
		if gap_from - (_left(ahead) if in_door else plane_left(ahead)) < gap_mm_behind(ahead):
			return -1
	return at


static func _take(files: Dictionary, index: Dictionary, id: int) -> void:
	if not index.has(id):
		return
	var key: Variant = index[id]
	index.erase(id)
	var ids: Array = files[key]
	ids.erase(id)
	if ids.is_empty():
		files.erase(key)


## The ids of a saved file, or a problem.
func _ids(list: Variant, by_id: Dictionary, label: String) -> Variant:
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty():
		return "%s must be a list of passengers" % label
	var ids: Array[int] = []
	for value: Variant in list:
		if not WholeNumber.is_whole(value):
			return "%s holds %s, not a passenger id" % [label, str(value).left(40)]
		var id := int(value)
		var p: Passenger = by_id.get(id)
		if p == null or p.is_done() or ids.has(id):
			return "%s names passenger %d, unknown, settled or repeated" % [label, id]
		ids.append(id)
	return ids


func _load_door(entry: Variant, by_id: Dictionary, sim: PassengerSim) -> String:
	if (
		typeof(entry) != TYPE_DICTIONARY
		or (entry as Dictionary).size() != 2
		or not WholeNumber.is_whole(entry.get("door"))
	):
		return "boarding door file %s is malformed" % str(entry).left(80)
	var door := int(entry["door"])
	var ids: Variant = _ids(entry.get("passengers"), by_id, "door file %d" % door)
	if typeof(ids) == TYPE_STRING:
		return ids
	if door == 0 or _doors.has(door):
		return "door file %d is repeated or names no door" % door
	var last: Passenger = null
	for id: int in ids:
		var p: Passenger = by_id[id]
		var problem := _member_problem(sim, p, door, last)
		if problem != "":
			return problem
		_door_of[id] = door
		last = p
	_doors[door] = ids
	return ""


## Why `p` cannot follow `last` (null for the first) in door `door`'s file,
## or "".
func _member_problem(sim: PassengerSim, p: Passenger, door: int, last: Passenger) -> String:
	var heading := p.stage == Passenger.Stage.TO_EXIT
	var out := p.stage == Passenger.Stage.APRON and p.apron_mm < gap_mm_behind(p)
	if p.exit_object != door or not (heading or out) or _door_of.has(p.id):
		return "passenger %d cannot be in door file %d" % [p.id, door]
	if heading and not _heads_for(sim, p):
		return "passenger %d in door file %d is not walking to that open exit" % [p.id, door]
	if last != null and _left(p) < _left(last):
		return "passengers %d and %d in door file %d are out of order" % [last.id, p.id, door]
	return ""


func _load_plane(entry: Variant, by_id: Dictionary, sim: PassengerSim) -> String:
	if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).size() != 1:
		return "boarding apron file %s is malformed" % str(entry).left(80)
	var ids: Variant = _ids(entry.get("passengers"), by_id, "apron file")
	if typeof(ids) == TYPE_STRING:
		return ids
	var key: Variant = null
	var last: Passenger = null
	for id: int in ids:
		var p: Passenger = by_id[id]
		var problem := _apron_member_problem(sim, p)
		if problem != "":
			return problem
		var mine := plane_key(p.apron.back())
		if key == null:
			key = mine
		if mine != key or _planes.has(key):
			return "passenger %d's walk ends at another plane than its apron file" % id
		if last != null and plane_left(p) < plane_left(last):
			return "passengers %d and %d in an apron file are out of order" % [last.id, id]
		last = p
	for id: int in ids:
		_plane_of[id] = key
	_planes[key] = ids
	return ""


## Why `p` cannot be in an apron file at all, or "": it is not on the apron,
## is already in one, or came out of another gate's exit.
func _apron_member_problem(sim: PassengerSim, p: Passenger) -> String:
	if p.stage != Passenger.Stage.APRON or p.apron.is_empty() or _plane_of.has(p.id):
		return "passenger %d cannot be in an apron file" % p.id
	if not _left_by_its_gate(sim, p):
		return "apron passenger %d left by exit %d, not its flight's gate" % [p.id, p.exit_object]
	return ""


func _load_pending(value: Variant, by_id: Dictionary, sim: PassengerSim) -> String:
	if not WholeNumber.is_whole(value):
		return "boarding pending holds %s, not a passenger id" % str(value).left(40)
	var id := int(value)
	var p: Passenger = by_id.get(id)
	if p == null or _pending.has(id):
		return "pending passenger %d is unknown or repeated" % id
	if p.stage != Passenger.Stage.TO_EXIT or p.exit_object == 0 or not _heads_for(sim, p):
		return "pending passenger %d is not heading for an open exit" % id
	# In its door file it is the walker standing at the door: only walkers
	# already out on the apron are ahead of it.
	if _door_of.has(id):
		var at_door := p.at == sim.layout.door_cell(sim.grid, p.exit_object)
		var ahead: Array = _doors[_door_of[id]].slice(0, _doors[_door_of[id]].find(id))
		var out := ahead.all(
			func(other: int) -> bool: return by_id[other].stage == Passenger.Stage.APRON
		)
		if p.is_moving() or not at_door or not out:
			return "pending passenger %d is in a door file but not waiting at its door" % id
	_pending[id] = true
	return ""


## Whether `p`'s exit is an open exit in the sim's layout and its committed
## path ends at that exit's cell.
static func _heads_for(sim: PassengerSim, p: Passenger) -> bool:
	if not sim.exits_for(p).has(p.exit_object):
		return false
	return p.path_end() == sim.layout.door_cell(sim.grid, p.exit_object)


## Whether apron walker `p` came out of an exit it may leave by: with gate
## desks, the exit of its flight's gate; with none, any. The exit need not be
## open or even stand now: a walker already outside walks on when its exit
## closes or goes behind it (OutsideWalks), and a save of that must load.
static func _left_by_its_gate(sim: PassengerSim, p: Passenger) -> bool:
	if not sim.layout.by_gate:
		return true
	var gate: String = sim.layout.exit_gates.get(p.exit_object, "")
	return gate != "" and gate == sim.flights.flight_gate(p.flight_id)


## A walker that should be in a file and is not, or "".
func _unfiled(by_id: Dictionary, sim: PassengerSim = null) -> String:
	for id: int in by_id:
		var p: Passenger = by_id[id]
		if sim != null and sim.layout.bus_exits.has(p.exit_object):
			if (
				p.stage == Passenger.Stage.APRON
				and not p.apron.is_empty()
				and not _plane_of.has(id)
			):
				return "apron passenger %d is not in a boarding file" % id
			continue
		if p.stage == Passenger.Stage.TO_EXIT and p.exit_object != 0:
			if not _door_of.has(id) and not _pending.has(id):
				return "passenger %d heading for exit %d is in no file" % [id, p.exit_object]
		elif p.stage == Passenger.Stage.APRON:
			if not _plane_of.has(id) or (p.apron_mm < gap_mm_behind(p)) != _door_of.has(id):
				return "apron passenger %d is not in the files its walk puts it in" % id
	return ""
