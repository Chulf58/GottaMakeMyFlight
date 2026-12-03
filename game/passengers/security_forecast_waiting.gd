class_name SecurityForecastWaiting
extends RefCounted
## Shared ghost-placed waiting timelines (`ptl`) for SecurityForecast
## candidate queries when a waiting line exists (`mode == "waiting_timeline"`).

static var _ptls := {}


static func clear() -> void:
	for ptl: Dictionary in _ptls.values():
		if ptl.get("cursor") != null:
			(ptl["cursor"] as SecurityForecast)._runtime.bind(null)
		for cp_entry: Dictionary in ptl.get("checkpoints", []):
			if cp_entry.get("cp") != null:
				(cp_entry["cp"] as SecurityForecast)._runtime.bind(null)
	_ptls.clear()


static func candidate_clearance(
	sim: PassengerSim,
	tl: Dictionary,
	wtl: Dictionary,
	p: Passenger,
	station: int,
	join: int,
	scarce: bool,
	wk: Vector2i,
	wait_rank: int,
	pf_key: Array
) -> int:
	var base0: SecurityForecast = tl["base0"]
	var diverge := SecurityForecast._waiting_diverge_tick(wtl, sim, wk)
	var cp_use := SecurityForecast._checkpoint_before(wtl, diverge)
	var base_cp := cp_use if cp_use != null else base0
	var active_wait_id_rank := 0
	for wid: int in base_cp._waiting:
		if wid < p.id:
			active_wait_id_rank += 1
	var open_stations := 0
	for st: int in base0._stations:
		if base0._opens.get(st, false) or base0._repairs.has(st):
			open_stations += 1
	var carry_on_key := p.carry_on if open_stations > 1 else 0
	var ptl_key := [scarce, station, wait_rank, active_wait_id_rank, carry_on_key]
	var ptl := _get_or_create_ptl(ptl_key, base_cp, p, sim, station)
	var walk_ticks := join - (sim.tick + 1)
	_advance_ptl(ptl, sim, walk_ticks)
	var place_tick := int(ptl["place_tick"])
	if place_tick < 0:
		return JourneyForecast.NEVER
	var target_join := place_tick + walk_ticks
	if target_join - sim.tick >= SecurityForecast.HORIZON:
		return JourneyForecast.NEVER
	var cp_ptl := _checkpoint_for_ptl(ptl, place_tick, target_join)
	var c := cp_ptl._clone_state()
	c._rebind_ptl_candidate(p, target_join)
	var ticks := c._run_with_admit_memo(p, tl, [], pf_key)
	c._runtime.bind(null)
	return ticks


static func _get_or_create_ptl(
	ptl_key: Array, base_cp: SecurityForecast, p: Passenger, sim: PassengerSim, station: int
) -> Dictionary:
	if _ptls.has(ptl_key):
		return _ptls[ptl_key]
	var cursor := base_cp._clone_state()
	cursor._add_walker(p, sim.tick + 1 + SecurityForecast.HORIZON + 1, station)
	var ptl := {
		"cursor": cursor,
		"ghost_id": p.id,
		"place_tick": -1,
		"checkpoints": [],
		"last_cp_tick": cursor.tick,
		"last_next": -1,
		"done": false,
	}
	_ptls[ptl_key] = ptl
	return ptl


static func _advance_ptl(ptl: Dictionary, sim: PassengerSim, walk_ticks: int) -> void:
	var cursor: SecurityForecast = ptl["cursor"]
	var ghost_id := int(ptl["ghost_id"])
	while not bool(ptl["done"]):
		var place_tick := int(ptl["place_tick"])
		if place_tick < 0:
			var next_ev := cursor._next_event()
			if next_ev < 0 or next_ev - sim.tick >= SecurityForecast.HORIZON:
				ptl["done"] = true
				break
			cursor._skip(next_ev - cursor.tick - 1)
			cursor.tick = next_ev
			cursor._step()
			SecurityForecast.steps_played += 1
			if cursor._joins.has(ghost_id):
				ptl["place_tick"] = cursor.tick
				(ptl["checkpoints"] as Array).append(
					{"tick": cursor.tick, "cp": cursor._clone_state()}
				)
				ptl["last_cp_tick"] = cursor.tick
				var after_place := cursor._next_event()
				ptl["last_next"] = after_place
				if after_place < 0 or after_place - sim.tick >= SecurityForecast.HORIZON:
					ptl["done"] = true
					break
			continue
		var target_join := place_tick + walk_ticks
		if target_join - sim.tick >= SecurityForecast.HORIZON:
			break
		var next_ev := int(ptl["last_next"])
		if next_ev < 0 or next_ev >= target_join or next_ev - sim.tick >= SecurityForecast.HORIZON:
			break
		cursor._skip(next_ev - cursor.tick - 1)
		cursor.tick = next_ev
		cursor._step()
		SecurityForecast.steps_played += 1
		if cursor.tick - int(ptl["last_cp_tick"]) >= 24:
			(ptl["checkpoints"] as Array).append({"tick": cursor.tick, "cp": cursor._clone_state()})
			ptl["last_cp_tick"] = cursor.tick
		var after_next := cursor._next_event()
		ptl["last_next"] = after_next
		if after_next < 0 or after_next - sim.tick >= SecurityForecast.HORIZON:
			ptl["done"] = true


static func _checkpoint_for_ptl(
	ptl: Dictionary, place_tick: int, target_join: int
) -> SecurityForecast:
	var cps: Array = ptl["checkpoints"]
	for i in range(cps.size() - 1, -1, -1):
		var entry: Dictionary = cps[i]
		var t := int(entry["tick"])
		if t == place_tick or t < target_join:
			return entry["cp"]
	return (cps[0] as Dictionary)["cp"]
