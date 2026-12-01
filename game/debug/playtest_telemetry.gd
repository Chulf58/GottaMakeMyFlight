class_name PlaytestTelemetry
extends RefCounted
## Dev-only telemetry for PlaytestHook: bounded frame-time stats and read-only
## per-venue visit-funnel, security, and arrivals outcome counters.

const PERF_WINDOW := 3600
const SPIKE_33_MS := 33.0
const SPIKE_50_MS := 50.0
const MAX_TRACKED_PAX := 8
const CAM_MOVE_MIN_M := 0.001
const PAX_MOVE_SPEED_MIN := 0.1
const PAX_FREEZE_PREV_MIN := 0.25
const PAX_FREEZE_CURR_MAX := 0.01
const PAX_TELEPORT_M := 3.0
const JUDDER_HIGH_RATIO := 1.8
const VENUES: Array[String] = [
	"cafe",
	"bar",
	"restaurant",
	"stall",
	"kiosk",
	"pharmacy",
	"duty_free",
	"fashion",
	"exchange",
	"atm",
	"toilet",
	"lounge",
	"shower",
	"play_area",
	"nap_pod",
	"info_desk",
]

var _perf_ms := PackedFloat32Array()
var _cam_speeds := PackedFloat32Array()
var _cam_adj_ratios := PackedFloat32Array()
var _has_cam_pos := false
var _last_cam_pos := Vector3.ZERO
var _cam_prev_speed := 0.0
var _cam_has_prev_speed := false
var _cam_prev_moving := false
var _cam_pending_zero_drop := false
var _cam_frame_seq := 0
var _cam_zero_drop_frames: Array[int] = []
var _pax_ratios := PackedFloat32Array()
var _pax_track: Dictionary = {}
var _pax_frame_seq := 0
var _pax_freeze_frames: Array[int] = []
var _venues: Dictionary = {}
var _security: Dictionary = {}
var _arrivals: Dictionary = {}

var _active_cafe: Dictionary = {}
var _active_shop: Dictionary = {}
var _active_toilet: Dictionary = {}
var _active_info: Dictionary = {}
var _security_counted: Dictionary = {}
var _arrival_claims: Dictionary = {}
var _arrival_parked: Dictionary = {}
var _arrival_parked_claimed: Dictionary = {}
var _arrival_road_walk: Dictionary = {}
var _ended_toilet_tick: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	reset_perf()
	_venues.clear()
	for venue in VENUES:
		_venues[venue] = {"started": 0, "completed": 0, "abandoned": 0, "refused": 0}
	_security = {"alarm": 0, "liquids": 0, "clean": 0, "total": 0}
	_arrivals = {
		"claim": {"started": 0, "claimed": 0, "abandoned": 0},
		"pickup":
		{
			"vehicle": 0,
			"bus": 0,
			"taxi": 0,
			"car": 0,
			"parked": 0,
			"walk": 0,
			"vanish": 0,
			"timeout": 0,
		},
	}
	_active_cafe.clear()
	_active_shop.clear()
	_active_toilet.clear()
	_active_info.clear()
	_security_counted.clear()
	_arrival_claims.clear()
	_arrival_parked.clear()
	_arrival_parked_claimed.clear()
	_arrival_road_walk.clear()
	_ended_toilet_tick.clear()


func reset_perf() -> void:
	_perf_ms.clear()
	_cam_speeds.clear()
	_cam_adj_ratios.clear()
	_has_cam_pos = false
	_last_cam_pos = Vector3.ZERO
	_cam_prev_speed = 0.0
	_cam_has_prev_speed = false
	_cam_prev_moving = false
	_cam_pending_zero_drop = false
	_cam_frame_seq = 0
	_cam_zero_drop_frames.clear()
	_pax_ratios.clear()
	_pax_track.clear()
	_pax_frame_seq = 0
	_pax_freeze_frames.clear()


func record_frame_ms(ms: float) -> void:
	_perf_ms.append(ms)
	if _perf_ms.size() > PERF_WINDOW:
		_perf_ms.remove_at(0)


func record_camera_pos(pos: Vector3, dt_s: float) -> void:
	if not (dt_s > 0.0) or not is_finite(dt_s):
		return
	if not _has_cam_pos:
		_has_cam_pos = true
		_last_cam_pos = pos
		_cam_prev_speed = 0.0
		_cam_has_prev_speed = false
		_cam_prev_moving = false
		_cam_pending_zero_drop = false
		return
	_cam_frame_seq += 1
	var dist := pos.distance_to(_last_cam_pos)
	_last_cam_pos = pos
	var moving := dist > CAM_MOVE_MIN_M
	if moving:
		if _cam_pending_zero_drop:
			_cam_zero_drop_frames.append(_cam_frame_seq)
			_cam_pending_zero_drop = false
		var speed := dist / dt_s
		_cam_speeds.append(speed)
		if _cam_speeds.size() > PERF_WINDOW:
			_cam_speeds.remove_at(0)
		if _cam_has_prev_speed and _cam_prev_speed > 0.0:
			var ratio := maxf(speed / _cam_prev_speed, _cam_prev_speed / speed)
			_cam_adj_ratios.append(ratio)
			if _cam_adj_ratios.size() > PERF_WINDOW:
				_cam_adj_ratios.remove_at(0)
		_cam_prev_speed = speed
		_cam_has_prev_speed = true
		_cam_prev_moving = true
	else:
		if _cam_prev_moving:
			_cam_pending_zero_drop = true
		else:
			_cam_pending_zero_drop = false
			_cam_has_prev_speed = false
		_cam_prev_moving = false
	while (
		not _cam_zero_drop_frames.is_empty()
		and _cam_zero_drop_frames[0] <= _cam_frame_seq - PERF_WINDOW
	):
		_cam_zero_drop_frames.remove_at(0)


func record_passenger_positions(positions: Dictionary, dt_s: float) -> void:
	if not (dt_s > 0.0) or not is_finite(dt_s):
		return
	_pax_frame_seq += 1
	for existing_id in _pax_track.keys():
		if not positions.has(existing_id):
			_pax_track.erase(existing_id)
	for id in positions:
		var pos_val: Variant = positions[id]
		if not (pos_val is Vector3):
			continue
		var pos := pos_val as Vector3
		if not _pax_track.has(id):
			if _pax_track.size() >= MAX_TRACKED_PAX:
				continue
			_pax_track[id] = {"pos": pos, "speed": 0.0, "had_speed": false, "pending_freeze": false}
			continue
		var prev: Dictionary = _pax_track[id]
		var dist := pos.distance_to(prev["pos"] as Vector3)
		prev["pos"] = pos
		if dist > PAX_TELEPORT_M:
			prev["speed"] = 0.0
			prev["had_speed"] = false
			prev["pending_freeze"] = false
			continue
		var curr_speed := dist / dt_s
		if bool(prev["pending_freeze"]):
			if curr_speed > PAX_FREEZE_PREV_MIN:
				_pax_freeze_frames.append(_pax_frame_seq)
			prev["pending_freeze"] = false
		if bool(prev["had_speed"]) and curr_speed > PAX_MOVE_SPEED_MIN:
			var prev_speed := float(prev["speed"])
			var ratio := maxf(curr_speed / prev_speed, prev_speed / curr_speed)
			_pax_ratios.append(ratio)
			if _pax_ratios.size() > PERF_WINDOW:
				_pax_ratios.remove_at(0)
		if curr_speed > PAX_MOVE_SPEED_MIN:
			prev["speed"] = curr_speed
			prev["had_speed"] = true
			prev["pending_freeze"] = false
		else:
			prev["pending_freeze"] = (
				bool(prev["had_speed"])
				and float(prev["speed"]) > PAX_FREEZE_PREV_MIN
				and curr_speed <= PAX_FREEZE_CURR_MAX
			)
			prev["speed"] = curr_speed
			prev["had_speed"] = false
	while (
		not _pax_freeze_frames.is_empty() and _pax_freeze_frames[0] <= _pax_frame_seq - PERF_WINDOW
	):
		_pax_freeze_frames.remove_at(0)


func motion_summary() -> Dictionary:
	return {
		"camera": _camera_motion_summary(),
		"passengers": _passenger_motion_summary(),
	}


func perf_summary() -> Dictionary:
	var n := _perf_ms.size()
	if n == 0:
		return {
			"fps": 0.0,
			"avg_ms": 0.0,
			"p95_ms": 0.0,
			"max_ms": 0.0,
			"spikes_33ms": 0,
			"spikes_50ms": 0,
			"samples": 0,
			"motion": motion_summary(),
		}
	var sorted := Array(_perf_ms)
	sorted.sort()
	var total := 0.0
	var spikes_33 := 0
	var spikes_50 := 0
	for raw in _perf_ms:
		var ms := float(raw)
		total += ms
		if ms > SPIKE_33_MS:
			spikes_33 += 1
		if ms > SPIKE_50_MS:
			spikes_50 += 1
	var avg := total / float(n)
	var fps := 1000.0 / avg if avg > 0.0 else 0.0
	var p95_idx := clampi(ceili(0.95 * float(n)) - 1, 0, n - 1)
	var p95 := float(sorted[p95_idx])
	var max_ms := float(sorted[n - 1])
	return {
		"fps": snappedf(fps, 0.1),
		"avg_ms": snappedf(avg, 0.01),
		"p95_ms": snappedf(p95, 0.01),
		"max_ms": snappedf(max_ms, 0.01),
		"spikes_33ms": spikes_33,
		"spikes_50ms": spikes_50,
		"samples": n,
		"motion": motion_summary(),
	}


func _camera_motion_summary() -> Dictionary:
	var n := _cam_speeds.size()
	var zero_drops := _cam_zero_drop_frames.size()
	if n == 0:
		return {
			"samples": 0,
			"avg_speed": 0.0,
			"cv": 0.0,
			"max_ratio": 1.0,
			"judder_frames": zero_drops,
		}
	var total := 0.0
	for raw in _cam_speeds:
		total += float(raw)
	var mean := total / float(n)
	if n < 2 or mean <= 0.0:
		return {
			"samples": n,
			"avg_speed": snappedf(mean, 0.01),
			"cv": 0.0,
			"max_ratio": 1.0,
			"judder_frames": zero_drops,
		}
	var sq_sum := 0.0
	for raw in _cam_speeds:
		var s := float(raw)
		var diff := s - mean
		sq_sum += diff * diff
	var cv := sqrt(sq_sum / float(n)) / mean
	var max_ratio := 1.0
	var judder := zero_drops
	for raw_ratio in _cam_adj_ratios:
		var ratio := float(raw_ratio)
		if ratio > max_ratio:
			max_ratio = ratio
		if ratio > JUDDER_HIGH_RATIO:
			judder += 1
	return {
		"samples": n,
		"avg_speed": snappedf(mean, 0.01),
		"cv": snappedf(cv, 0.001),
		"max_ratio": snappedf(max_ratio, 0.01),
		"judder_frames": judder,
	}


func _passenger_motion_summary() -> Dictionary:
	var n := _pax_ratios.size()
	var freezes := _pax_freeze_frames.size()
	if n == 0:
		return {
			"samples": 0,
			"p95_ratio": 1.0,
			"max_ratio": 1.0,
			"judder_frames": freezes,
		}
	var sorted := Array(_pax_ratios)
	sorted.sort()
	var judder := freezes
	for raw in _pax_ratios:
		if float(raw) > JUDDER_HIGH_RATIO:
			judder += 1
	var p95_idx := clampi(ceili(0.95 * float(n)) - 1, 0, n - 1)
	return {
		"samples": n,
		"p95_ratio": snappedf(float(sorted[p95_idx]), 0.01),
		"max_ratio": snappedf(float(sorted[n - 1]), 0.01),
		"judder_frames": judder,
	}


func visit_funnel() -> Dictionary:
	return {
		"venues": _venues.duplicate(true),
		"security": _security.duplicate(true),
		"arrivals": _arrivals.duplicate(true),
	}


## Returns {"service_id": ..., "room_type": ..., "room_id": ...} when `p` is on a
## venue visit, or {} otherwise.
func visit_context(passengers: PassengerSim, p: Passenger) -> Dictionary:
	if passengers == null or p == null:
		return {}
	var cafe_visit := passengers.cafes.visit_of(p.id)
	if cafe_visit != null:
		var venue := String(cafe_visit.venue)
		var out := {"service_id": venue}
		if cafe_visit.room > 0:
			out["room_type"] = venue
			out["room_id"] = cafe_visit.room
		return out
	var shop_visit := passengers.shops.visit_of(p.id)
	if shop_visit != null:
		var def := passengers.shops.visit_type(p.id)
		if def != null:
			var out := {"service_id": String(def.id)}
			if shop_visit.room > 0:
				out["room_type"] = String(def.id)
				out["room_id"] = shop_visit.room
			return out
	var toilet_visit := passengers.toilets.visit_of(p.id)
	if toilet_visit != null:
		return {"service_id": "toilet", "room_type": "toilet", "room_id": toilet_visit.room}
	return {}


func on_cafe_paid(passengers: PassengerSim, passenger_id: int) -> void:
	_ensure_cafe_started(passengers, passenger_id)
	if not _active_cafe.has(passenger_id):
		return
	var entry: Dictionary = _active_cafe[passenger_id]
	if not bool(entry["paid"]):
		entry["paid"] = true
		_bump_venue(String(entry["venue"]), "completed")


func on_shop_paid(passengers: PassengerSim, passenger_id: int) -> void:
	_ensure_shop_started(passengers, passenger_id)
	if not _active_shop.has(passenger_id):
		return
	var entry: Dictionary = _active_shop[passenger_id]
	if not bool(entry["paid"]):
		entry["paid"] = true
		_bump_venue(String(entry["venue"]), "completed")


func on_info_helped(passenger_id: int) -> void:
	if not _active_info.has(passenger_id):
		_active_info[passenger_id] = {"completed": false}
		_bump_venue("info_desk", "started")
	var entry: Dictionary = _active_info[passenger_id]
	if not bool(entry["completed"]):
		entry["completed"] = true
		_bump_venue("info_desk", "completed")


func on_inbound_bag_claimed(passenger_id: int) -> void:
	if not _arrival_claims.has(passenger_id):
		_arrival_claims[passenger_id] = {"claimed": false, "ended": false}
		_arrivals["claim"]["started"] += 1
	var entry: Dictionary = _arrival_claims[passenger_id]
	if not bool(entry["claimed"]):
		entry["claimed"] = true
		_arrivals["claim"]["claimed"] += 1


func on_inbound_bag_lost(passenger_id: int) -> void:
	if not _arrival_claims.has(passenger_id):
		return
	var entry: Dictionary = _arrival_claims[passenger_id]
	if not bool(entry["claimed"]) and not bool(entry["ended"]):
		entry["ended"] = true
		_arrivals["claim"]["abandoned"] += 1


func on_arrival_spawned(p: Passenger) -> void:
	if p == null:
		return
	if p.claim_bag_id > 0 and not _arrival_claims.has(p.id):
		_arrival_claims[p.id] = {"claimed": false, "ended": false}
		_arrivals["claim"]["started"] += 1


func on_stage_changed(passengers: PassengerSim, p: Passenger, tick: int) -> void:
	if passengers == null or p == null:
		return
	_ensure_cafe_started(passengers, p.id)
	_settle_released_shop_visit(passengers, p, tick)
	_sync_shop_visit(passengers, p.id)
	_ensure_toilet_started(passengers, p.id, tick)
	_record_security_if_cleared(p)
	_track_arrival_state(passengers, p)


func on_arrival_finished(passengers: PassengerSim, p: Passenger, tick: int) -> void:
	if p == null:
		return
	if _arrival_claims.has(p.id):
		var claim: Dictionary = _arrival_claims[p.id]
		if not bool(claim["claimed"]) and not bool(claim["ended"]):
			claim["ended"] = true
			if p.has_claimed_bag:
				claim["claimed"] = true
				_arrivals["claim"]["claimed"] += 1
			else:
				_arrivals["claim"]["abandoned"] += 1
	_record_arrival_pickup(passengers, p, tick)
	_arrival_claims.erase(p.id)
	_arrival_parked.erase(p.id)
	_arrival_parked_claimed.erase(p.id)
	_arrival_road_walk.erase(p.id)


func on_tick(passengers: PassengerSim, tick: int) -> void:
	if passengers == null:
		return
	_ended_toilet_tick.clear()
	_sync_cafes(passengers)
	_sync_shops(passengers, tick)
	_sync_toilets(passengers, tick)
	_sync_info_desks(passengers)
	for id in passengers.passenger_ids():
		var p := passengers.get_passenger(id)
		if p == null:
			continue
		_record_security_if_cleared(p)
		_track_arrival_state(passengers, p)
		if not p.is_done():
			_check_refusals(passengers, p, tick)
	_prune_security_counted(passengers)


func _ensure_cafe_started(passengers: PassengerSim, passenger_id: int) -> void:
	var visit := passengers.cafes.visit_of(passenger_id)
	if visit == null or _active_cafe.has(passenger_id):
		return
	var venue := String(visit.venue)
	_active_cafe[passenger_id] = {"venue": venue, "paid": false}
	_bump_venue(venue, "started")


func _ensure_shop_started(passengers: PassengerSim, passenger_id: int) -> void:
	_sync_shop_visit(passengers, passenger_id)


func _sync_shop_visit(passengers: PassengerSim, passenger_id: int) -> void:
	var visit := passengers.shops.visit_of(passenger_id)
	if visit == null:
		return
	var def := passengers.shops.visit_type(passenger_id)
	if def == null:
		return
	var venue := String(def.id)
	if not _active_shop.has(passenger_id):
		_active_shop[passenger_id] = {
			"venue": venue,
			"paid": false,
			"free": def.base_spend == 0,
			"stage": Passenger.Stage.SPAWNED,
			"stage_tick": 0,
			"stay": 0,
			"deadline": visit.deadline,
			"resume_stage": visit.resume_stage,
			"relocating": false,
		}
		_bump_venue(venue, "started")
	var entry: Dictionary = _active_shop[passenger_id]
	var p := passengers.get_passenger(passenger_id)
	if p != null:
		entry["stage"] = p.stage
		entry["stage_tick"] = p.stage_tick
	entry["stay"] = passengers.shops.stay_ticks(visit, def)
	entry["deadline"] = visit.deadline
	entry["resume_stage"] = visit.resume_stage
	entry["relocating"] = (
		visit.relocation != null and visit.relocation.exiting and visit.relocation.returns()
	)


func _ensure_toilet_started(passengers: PassengerSim, passenger_id: int, tick: int) -> void:
	var visit := passengers.toilets.visit_of(passenger_id)
	if visit == null or _active_toilet.has(passenger_id):
		return
	_active_toilet[passenger_id] = {"start_tick": tick}
	_bump_venue("toilet", "started")


func _sync_cafes(passengers: PassengerSim) -> void:
	for id in passengers.cafes.visit_ids():
		_ensure_cafe_started(passengers, id)
	for id in _active_cafe.keys():
		if passengers.cafes.visit_of(id) != null:
			continue
		var entry: Dictionary = _active_cafe[id]
		if not bool(entry["paid"]):
			_bump_venue(String(entry["venue"]), "abandoned")
		_active_cafe.erase(id)


func _settle_released_shop_visit(passengers: PassengerSim, p: Passenger, tick: int) -> void:
	if not _active_shop.has(p.id) or passengers.shops.visit_of(p.id) != null:
		return
	_finish_shop_entry(passengers, p.id, tick)


func _sync_shops(passengers: PassengerSim, tick: int) -> void:
	for id in passengers.shops.visit_ids():
		_sync_shop_visit(passengers, id)
	for id in _active_shop.keys():
		if passengers.shops.visit_of(id) != null:
			continue
		_finish_shop_entry(passengers, id, tick)


func _finish_shop_entry(passengers: PassengerSim, passenger_id: int, tick: int) -> void:
	var entry: Dictionary = _active_shop[passenger_id]
	if not bool(entry["paid"]):
		var completed := false
		if bool(entry["free"]):
			var p := passengers.get_passenger(passenger_id)
			var stage_ok := p != null and p.stage == int(entry["resume_stage"])
			var browsed := tick - int(entry["stage_tick"]) >= int(entry["stay"])
			completed = (
				int(entry["stage"]) == Passenger.Stage.SHOP_BROWSE
				and not bool(entry["relocating"])
				and stage_ok
				and browsed
				and tick <= int(entry["deadline"])
			)
		_bump_venue(String(entry["venue"]), "completed" if completed else "abandoned")
	_active_shop.erase(passenger_id)


func _sync_toilets(passengers: PassengerSim, tick: int) -> void:
	for id in passengers.toilets.visit_ids():
		_ensure_toilet_started(passengers, id, tick)
	for id in _active_toilet.keys():
		if passengers.toilets.visit_of(id) != null:
			continue
		var start_tick := int(_active_toilet[id]["start_tick"])
		var p := passengers.get_passenger(id)
		var relieved_tick := (
			PassengerThoughts.mark_of(p, PassengerThoughts.Kind.TOILET_RELIEF)
			if p != null
			else PassengerThoughts.NO_MARK
		)
		_bump_venue("toilet", "completed" if relieved_tick >= start_tick else "abandoned")
		_ended_toilet_tick[id] = true
		_active_toilet.erase(id)


func _sync_info_desks(passengers: PassengerSim) -> void:
	for id in passengers.passenger_ids():
		var p := passengers.get_passenger(id)
		if p != null and passengers.info_desks.holds(p) and not _active_info.has(id):
			_active_info[id] = {"completed": false}
			_bump_venue("info_desk", "started")
	for id in _active_info.keys():
		var p := passengers.get_passenger(id)
		if p != null and passengers.info_desks.holds(p):
			continue
		if not bool(_active_info[id]["completed"]):
			_bump_venue("info_desk", "abandoned")
		_active_info.erase(id)


func _check_refusals(passengers: PassengerSim, p: Passenger, tick: int) -> void:
	if p.toilet_cooldown == tick + ToiletSim.RETRY_TICKS and not _ended_toilet_tick.has(p.id):
		_bump_venue("toilet", "refused")
	if (
		p.cafe_cooldown == tick + CafeSim.HUNGER_RETRY_TICKS
		or p.cafe_cooldown == tick + CafeSim.BROWSE_RETRY_TICKS
	):
		_bump_venue(_food_refusal_venue(passengers, p), "refused")
	if p.shop_cooldown == tick + ShopSim.RETRY_TICKS:
		var wish := String(passengers.shops.wish_of(p))
		var venue := wish if _venues.has(wish) else _shop_refusal_venue(passengers, p)
		_bump_venue(venue, "refused")
	elif p.shop_cooldown == tick + ShopSim.BROWSE_RETRY_TICKS:
		_bump_venue(_shop_refusal_venue(passengers, p), "refused")


func _food_refusal_venue(passengers: PassengerSim, p: Passenger) -> String:
	var best := ""
	var best_dist := 2147483647
	var fallback := ""
	for entry in passengers.cafes.layout.cafes:
		var v := String(entry.get("type", ""))
		if not _venues.has(v):
			continue
		if fallback == "":
			fallback = v
		var counters: Array = entry.get("counters", [])
		if counters.is_empty():
			continue
		var lane: Array = counters[0].get("lane", [])
		if lane.is_empty():
			continue
		var cell: Vector2i = lane[0]
		if _matches_passenger_side(passengers, p, cell):
			var dist := Passenger.octile_mm(p.at, cell) if p.at != Passenger.NO_CELL else 0
			if best == "" or dist < best_dist:
				best = v
				best_dist = dist
	if best != "":
		return best
	return fallback if fallback != "" else "cafe"


func _shop_refusal_venue(passengers: PassengerSim, p: Passenger) -> String:
	var best := ""
	var best_dist := 2147483647
	var fallback := ""
	for shop in passengers.shops.layout.shops:
		var v := String(shop.get("type", ""))
		if not _venues.has(v):
			continue
		if fallback == "":
			fallback = v
		var slots: Array = shop.get("slots", [])
		if slots.is_empty():
			continue
		var cell: Vector2i = slots[0].get("approach", Passenger.NO_CELL)
		if _matches_passenger_side(passengers, p, cell):
			var dist := Passenger.octile_mm(p.at, cell) if p.at != Passenger.NO_CELL else 0
			if best == "" or dist < best_dist:
				best = v
				best_dist = dist
	if best != "":
		return best
	return fallback if fallback != "" else "kiosk"


func _matches_passenger_side(passengers: PassengerSim, p: Passenger, target: Vector2i) -> bool:
	if passengers.grid == null or target == Passenger.NO_CELL:
		return false
	if (
		p.at != Passenger.NO_CELL
		and passengers.grid.in_bounds(p.at)
		and (p.at == target or not passengers.grid.find_path(p.at, target).is_empty())
	):
		return true
	var doors := passengers.layout.exits if p.cleared else passengers.layout.entrances
	for door_id in doors:
		var door_cell := passengers.layout.door_cell(passengers.grid, door_id)
		if door_cell == Passenger.NO_CELL:
			continue
		if door_cell == target or not passengers.grid.find_path(door_cell, target).is_empty():
			return true
	return false


func _record_security_if_cleared(p: Passenger) -> void:
	if p.is_done() or not p.is_departing() or not p.cleared or _security_counted.has(p.id):
		return
	_security_counted[p.id] = true
	_security["total"] += 1
	var has_alarm := p.body_resolved or p.alarm
	var has_liquids := p.bag_resolved or p.liquids
	if has_alarm:
		_security["alarm"] += 1
	if has_liquids:
		_security["liquids"] += 1
	if not has_alarm and not has_liquids:
		_security["clean"] += 1


func _prune_security_counted(passengers: PassengerSim) -> void:
	for id in _security_counted.keys():
		var p := passengers.get_passenger(id)
		if p == null or p.is_done():
			_security_counted.erase(id)


func _track_arrival_state(passengers: PassengerSim, p: Passenger) -> void:
	if not p.is_arriving():
		return
	if p.claim_bag_id > 0 and not _arrival_claims.has(p.id):
		_arrival_claims[p.id] = {"claimed": false, "ended": false}
		_arrivals["claim"]["started"] += 1
	if p.stage == Passenger.Stage.TO_PARKED_CAR and p.pickup_vehicle > 0:
		_arrival_parked[p.id] = p.pickup_vehicle
		if passengers.landside != null:
			var pv := passengers.landside.get_vehicle(p.pickup_vehicle)
			if pv != null and pv.claimants.has(p.id):
				_arrival_parked_claimed[p.id] = true
	if p.stage == Passenger.Stage.TO_ROAD_EXIT and p.apron.size() >= 2:
		_arrival_road_walk[p.id] = true


func _record_arrival_pickup(passengers: PassengerSim, p: Passenger, tick: int) -> void:
	var pickup: Dictionary = _arrivals["pickup"]
	var curb_vid := _curb_pickup_vehicle(passengers, p.id)
	if curb_vid > 0:
		var v := passengers.landside.get_vehicle(curb_vid)
		var kind_key := _curb_vehicle_kind(v)
		pickup[kind_key] = int(pickup.get(kind_key, 0)) + 1
		pickup["vehicle"] += 1
		return
	var timed_out := (
		tick - p.spawn_tick >= PassengerArrivals.ARRIVAL_MAX_LIFETIME_TICKS
		or tick - p.stage_tick >= PassengerArrivals.ARRIVAL_NO_ROUTE_TIMEOUT_TICKS
	)
	if timed_out:
		pickup["vanish"] += 1
		pickup["timeout"] += 1
		return
	if p.stage == Passenger.Stage.TO_PARKED_CAR:
		var pid_vid := int(_arrival_parked.get(p.id, 0))
		var pv := (
			passengers.landside.get_vehicle(pid_vid)
			if passengers != null and passengers.landside != null and pid_vid > 0
			else null
		)
		var boarded_parked := (
			pv != null
			and pv.stage == LandsideVehicle.Stage.PARKED
			and bool(_arrival_parked_claimed.get(p.id, false))
			and not pv.claimants.has(p.id)
			and p.stuck == Passenger.Stuck.NONE
		)
		if boarded_parked:
			pickup["parked"] += 1
			pickup["vehicle"] += 1
			return
	if (
		p.stage == Passenger.Stage.TO_ROAD_EXIT
		and (
			_arrival_road_walk.get(p.id, false) or (passengers != null and passengers.site == null)
		)
	):
		pickup["walk"] += 1
		return
	pickup["vanish"] += 1


func _curb_vehicle_kind(v: LandsideVehicle) -> String:
	if v == null:
		return "car"
	var kind_name := str(v.get("kind_name")).to_lower()
	if kind_name in ["bus", "taxi", "car"]:
		return kind_name
	var enum_key := PlaytestState.enum_name(LandsideVehicle.Kind.keys(), v.kind).to_lower()
	if enum_key in ["bus", "taxi", "car"]:
		return enum_key
	return "car"


func _curb_pickup_vehicle(passengers: PassengerSim, passenger_id: int) -> int:
	if passengers == null or passengers.landside == null:
		return 0
	for entry in passengers.landside.picked_up:
		if (entry["passengers"] as Array).has(passenger_id):
			return int(entry["vehicle"])
	return 0


func _bump_venue(venue: String, key: String) -> void:
	if not _venues.has(venue):
		return
	_venues[venue][key] = int(_venues[venue][key]) + 1
