class_name LandsideSnapshot
extends RefCounted
## The JSON shape of the landside save part and its checks on load: the
## arrival bookings PassengerSim keeps (ArrivalBookings), with the transport
## misses counted so far, and LandsideSim's vehicles and built lots. Berth and
## slot holders are rebuilt from the vehicles. Every booking saved is AWAITING
## (vehicle 0) or IN_VEHICLE in exactly the one vehicle that lists it.

## 3: a car in a berth or a slot has a position along that berth's or slot's
## path (LandsidePaths), pulling in, standing or pulling out.
## 4: a vehicle saves the ticks until the next of its passengers steps out
## (release_wait, LandsideSim.RELEASE_GAP_TICKS at most). Version 3 is refused,
## with no migration (decision old-saves-are-not-supported-until-after-a-release-no-save-mi).
## 5: the multi-storey's slot table was re-laid (36 slots became 31, one in
## each painted stall; decision multi-storey-car-park-slots-fit-the-painted-
## stalls), so a saved slot index names a different stall. Version 4 is
## refused, with no migration.
## 6: the multi-storey's access lane and way out gained ramp points (and its exit
## lane starts at z -38), so a saved lane and pos_mm name a different place: a
## car at 19000 mm of the access lane was at the gate and is now part way up the
## ramp. Version 5 is refused, with no migration.
## 7: both multi-storey lanes gained points where they cross the sidewalk (its
## top is 0.1 m over the road), so a saved access or exit pos_mm, and a slot
## path pos_mm past the gate, names a place up to 40 mm away. Version 6 is
## refused, with no migration.
## 8: the surface lot's lanes gained the same sidewalk points (board 297c9eb8),
## so a saved access or exit pos_mm of lot spot 0, and a slot path pos_mm past
## its gate, names a place up to 40 mm away. Version 7 is refused, with no
## migration.
## 9: road_in comes in on the through road's westbound lane and moves over into
## the drop-off forecourt, and road_out moves back out of it to the west end
## (board 0169bc4b), so a saved road_in, road_out or berth path pos_mm names a
## place up to 3 m away. Version 8 is refused, with no migration.
## 10: road_in starts and road_out ends 2.6 m inside the road's drawn ends, the
## lot exits run along the far carriageway's lane (board 5fb27ab3) and the berth
## paths taper in and out along new curves, so a saved road_in, road_out, exit
## or berth path pos_mm names a place up to 2.6 m away, and a berth path's far
## side more. Version 9 is refused, with no migration.
## 11: road_in starts at +140.4 m and road_out / lot exits end at ±140.4 m
## inside the highway tunnel portals, shifting curb.stop_mm and lot branch_mm by
## +100000 mm. Version 10 is refused, with no migration.
## 12: south street holds a full row of kind-flexible parking pads and saves
## each pad's built lot kind (`lots_kind`). Version 11 is refused, with no
## migration.
## 13: parked-car pickup (`claimants`, `pickup_ready`) and curb PICKUP taxis
## (`Intent.PICKUP`, `pickup_boarded`). Version 12 is refused, with no
## migration.
## 14: 4-way curb pickup adds family Cars and Airport Bus (`Kind.BUS`,
## reserving sibling berth pairs `[2*k, 2*k+1]` with bus bay paths). Version
## 13 is refused, with no migration.
## 15: dedicated Starter Bus Stop (`Lane.BUS_STOP`, `to_bus_stop`, `Kind.BUS`
## DROP bookings) and +/-560 m highway. Version 14 is refused, with no migration.
const SAVE_VERSION := 15
const KEYS := [
	"save_version",
	"tick",
	"next_booking_id",
	"bookings",
	"missed",
	"missed_total",
	"next_vehicle_id",
	"vehicles",
	"lots_built",
	"lots_kind",
	"lots_closed",
	"lots_paid",
	"curbs_built",
	"curbs_paid",
]
const BOOKING_INTS := [
	"id", "party", "variant", "arrival", "unload_tick", "kind", "intent", "state", "vehicle"
]
const VEHICLE_INTS := [
	"id",
	"kind",
	"intent",
	"lane",
	"pos_mm",
	"stage",
	"stop",
	"lot",
	"stage_tick",
	"leave_tick",
	"release_wait",
	"pickup_boarded",
]
## The lane each stage may stand on.
## DRIVE on a berth or slot path is pulling in, LEAVE there pulling out.
const STAGE_LANES := {
	LandsideVehicle.Stage.DRIVE:
	[
		LandsideVehicle.Lane.ROAD_IN,
		LandsideVehicle.Lane.ACCESS,
		LandsideVehicle.Lane.BERTH,
		LandsideVehicle.Lane.BUS_STOP,
		LandsideVehicle.Lane.SLOT,
	],
	LandsideVehicle.Stage.QUEUE: [LandsideVehicle.Lane.ROAD_IN, LandsideVehicle.Lane.ACCESS],
	LandsideVehicle.Stage.DWELL: [LandsideVehicle.Lane.BERTH, LandsideVehicle.Lane.BUS_STOP],
	LandsideVehicle.Stage.PARKED: [LandsideVehicle.Lane.SLOT],
	LandsideVehicle.Stage.LEAVE:
	[
		LandsideVehicle.Lane.ROAD_OUT,
		LandsideVehicle.Lane.LOT_EXIT,
		LandsideVehicle.Lane.BERTH,
		LandsideVehicle.Lane.BUS_STOP,
		LandsideVehicle.Lane.SLOT,
	],
}


static func save(
	sim: LandsideSim,
	vehicles: Array[LandsideVehicle],
	next_vehicle_id: int,
	bookings: ArrivalBookings,
	at_tick: int
) -> Dictionary:
	var booking_list := []
	for id in bookings.booking_ids():
		var b := bookings.get_booking(id)
		(
			booking_list
			. append(
				{
					"id": b.id,
					"party": b.party,
					"flight": b.flight_id,
					"variant": b.variant,
					"arrival": b.arrival,
					"unload_tick": b.unload_tick,
					"kind": b.kind,
					"intent": b.intent,
					"state": b.state,
					"vehicle": b.vehicle,
				}
			)
		)
	var missed := []
	var flights: Array = bookings.missed_by_flight.keys()
	flights.sort()
	for flight in flights:
		missed.append({"flight": flight, "count": bookings.missed_by_flight[flight]})
	var vehicle_list := []
	for v in vehicles:
		var record := {
			"bookings": v.bookings.duplicate(),
			"claimants": v.claimants.duplicate(),
			"pickup_ready": v.pickup_ready,
			"to_bus_stop": v.to_bus_stop,
		}
		for field in VEHICLE_INTS:
			record[field] = v.get(field)
		vehicle_list.append(record)
	return {
		"save_version": SAVE_VERSION,
		"tick": str(at_tick),
		"next_booking_id": bookings.next_id(),
		"bookings": booking_list,
		"missed": missed,
		"missed_total": bookings.missed_total,
		"next_vehicle_id": next_vehicle_id,
		"vehicles": vehicle_list,
		"lots_built": sim.lots_built.duplicate(),
		"lots_kind": sim.lots_kind.duplicate(),
		"lots_closed": sim.lots_closed.duplicate(),
		"lots_paid": sim.lots_paid.duplicate(),
		"curbs_built": sim.curbs_built.duplicate(),
		"curbs_paid": sim.curbs_paid.duplicate(),
	}


## The restored state, or a dictionary with "error". Checked against
## `definition` (lanes, berths, slots and lot spots).
static func load(data: Dictionary, definition: LandsideDefinition) -> Dictionary:
	var problem := _top_problem(data, definition)
	if problem != "":
		return {"error": problem}
	var out := {
		"tick": str(data["tick"]).to_int(),
		"next_booking_id": int(data["next_booking_id"]),
		"next_vehicle_id": int(data["next_vehicle_id"]),
		"missed_total": int(data["missed_total"]),
	}
	var built: Array[bool] = []
	built.assign(data["lots_built"])
	out["lots_built"] = built
	var kinds: Array[int] = []
	for kind in data["lots_kind"]:
		kinds.append(int(kind))
	out["lots_kind"] = kinds
	var closed: Array[bool] = []
	closed.assign(data["lots_closed"])
	out["lots_closed"] = closed
	var curbs: Array[bool] = []
	curbs.assign(data["curbs_built"])
	out["curbs_built"] = curbs
	for key in ["lots_paid", "curbs_paid"]:
		var prices: Array[int] = []
		for price in data[key]:
			prices.append(int(price))
		out[key] = prices
	var missed := {}
	var missed_sum := 0
	for entry in data["missed"]:
		var ok: bool = typeof(entry) == TYPE_DICTIONARY and entry.has("flight")
		ok = ok and entry.has("count") and _whole(entry["count"]) and int(entry["count"]) > 0
		ok = ok and typeof(entry["flight"]) == TYPE_STRING and not missed.has(entry["flight"])
		if not ok:
			return {"error": "a missed entry is malformed or repeated"}
		missed[entry["flight"]] = int(entry["count"])
		missed_sum += int(entry["count"])
	if missed_sum > out["missed_total"]:
		return {"error": "the missed total is below the flights' misses"}
	out["missed"] = missed
	var bookings := _bookings(data["bookings"], out["next_booking_id"])
	if bookings.has("error"):
		return bookings
	out["bookings"] = bookings["list"]
	var vehicles := _vehicles(
		data["vehicles"], out["next_vehicle_id"], definition, built, kinds, curbs
	)
	if vehicles.has("error"):
		return vehicles
	out["vehicles"] = vehicles["list"]
	problem = _aboard_problem(bookings["list"], vehicles["list"])
	if problem != "":
		return {"error": problem}
	return out


static func _top_problem(data: Dictionary, definition: LandsideDefinition) -> String:
	for key in data.keys():
		if not KEYS.has(key):
			return "unknown key '%s'" % key
	for key in KEYS:
		if not data.has(key):
			return "missing key '%s'" % key
	if not _whole(data["save_version"]) or int(data["save_version"]) != SAVE_VERSION:
		return "save_version must be %d" % SAVE_VERSION
	if not SimClock.is_int64_string(data["tick"]) or str(data["tick"]).begins_with("-"):
		return "tick must be a decimal string, 0 or more"
	for key in ["next_booking_id", "next_vehicle_id"]:
		if not _whole(data[key]) or int(data[key]) < 1:
			return "%s must be a whole number, 1 or more" % key
	if not _whole(data["missed_total"]) or int(data["missed_total"]) < 0:
		return "missed_total must be a whole number, 0 or more"
	for key in ["bookings", "missed", "vehicles"]:
		if typeof(data[key]) != TYPE_ARRAY:
			return "%s must be an array" % key
	return _build_problem(data, definition)


## The checks on what the player built: one entry per lot spot and curb spot,
## closed and paid only where something stands.
static func _build_problem(data: Dictionary, definition: LandsideDefinition) -> String:
	var sizes := {
		"lots_built": definition.lots.size(),
		"lots_kind": definition.lots.size(),
		"lots_closed": definition.lots.size(),
		"lots_paid": definition.lots.size(),
		"curbs_built": definition.curb_spots.size(),
		"curbs_paid": definition.curb_spots.size(),
	}
	for key in sizes:
		if typeof(data[key]) != TYPE_ARRAY or (data[key] as Array).size() != sizes[key]:
			return "%s must be an array with one entry per spot" % key
	for kind in data["lots_kind"]:
		var valid_kind := (
			_whole(kind)
			and int(kind) in [LandsideLotSpot.Kind.SURFACE, LandsideLotSpot.Kind.MULTI_STOREY]
		)
		if not valid_kind:
			return "lots_kind must hold valid car park kinds"
	for key in ["lots_built", "lots_closed", "curbs_built"]:
		for flag in data[key]:
			if typeof(flag) != TYPE_BOOL:
				return "%s must hold true or false" % key
	for key in ["lots_paid", "curbs_paid"]:
		for price in data[key]:
			if not _whole(price) or int(price) < 0:
				return "%s must hold whole prices, 0 or more" % key
	var pairs := [["lots_built", "lots_closed", "lots_paid"], ["curbs_built", "", "curbs_paid"]]
	for pair in pairs:
		for i in (data[pair[0]] as Array).size():
			var standing: bool = data[pair[0]][i]
			if not standing and (pair[1] != "" and data[pair[1]][i] or int(data[pair[2]][i]) > 0):
				return "a spot with nothing built is closed or has a price"
	for i in definition.lots.size():
		if not data["lots_built"][i] and int(data["lots_kind"][i]) != int(definition.lots[i].kind):
			return "an unbuilt lot spot has a non-default kind"
	return ""


## {"list": Array[ArrivalBooking]} in id order, or {"error"}.
static func _bookings(list: Array, next_id: int) -> Dictionary:
	var out: Array[ArrivalBooking] = []
	var last := 0
	for entry in list:
		var ok: bool = typeof(entry) == TYPE_DICTIONARY and entry.has("flight")
		for field in BOOKING_INTS:
			ok = ok and entry.has(field) and _whole(entry[field])
		ok = ok and typeof(entry["flight"]) == TYPE_STRING
		if not ok:
			return {"error": "a booking is malformed"}
		var b := ArrivalBooking.new()
		b.flight_id = entry["flight"]
		for field in BOOKING_INTS:
			b.set(field, int(entry[field]))
		var problem := _booking_problem(b, last, next_id)
		if problem != "":
			return {"error": "booking %d: %s" % [b.id, problem]}
		last = b.id
		out.append(b)
	return {"list": out}


static func _booking_problem(b: ArrivalBooking, last: int, next_id: int) -> String:
	if b.id <= last or b.id >= next_id or b.party < 1 or b.party > b.id:
		return "its id or party is out of order"
	if b.variant not in [0, 1] or b.arrival < 0 or b.arrival >= ArrivalTypes.Type.size():
		return "its variant or arrival type is out of range"
	if (
		b.kind
		not in [LandsideVehicle.Kind.TAXI, LandsideVehicle.Kind.CAR, LandsideVehicle.Kind.BUS]
	):
		return "its vehicle kind is out of range"
	if (
		b.intent not in [LandsideVehicle.Intent.DROP, LandsideVehicle.Intent.PARK]
		or b.unload_tick < 0
	):
		return "its intent or unload tick is out of range"
	if b.state == ArrivalBooking.State.AWAITING and b.vehicle == 0:
		return ""
	if b.state == ArrivalBooking.State.IN_VEHICLE and b.vehicle > 0:
		return ""
	return "it is neither awaiting with no vehicle nor in a vehicle"


## {"list": Array[LandsideVehicle]} in id order, or {"error"}.
static func _vehicles(
	list: Array,
	next_id: int,
	definition: LandsideDefinition,
	built: Array[bool],
	kinds: Array[int],
	curbs: Array[bool]
) -> Dictionary:
	var out: Array[LandsideVehicle] = []
	var held := {}
	var last := 0
	var paths := LandsidePaths.new(definition)
	for i in built.size():
		if built[i]:
			paths.set_lot(i, definition.lot_for_kind(i, kinds[i] as LandsideLotSpot.Kind))
	for entry in list:
		var ok: bool = (
			typeof(entry) == TYPE_DICTIONARY
			and entry.has("bookings")
			and entry.has("claimants")
			and entry.has("pickup_ready")
			and entry.has("to_bus_stop")
		)
		for field in VEHICLE_INTS:
			ok = ok and entry.has(field) and _whole(entry[field])
		ok = (
			ok
			and typeof(entry["bookings"]) == TYPE_ARRAY
			and typeof(entry["claimants"]) == TYPE_ARRAY
			and typeof(entry["pickup_ready"]) == TYPE_BOOL
			and typeof(entry["to_bus_stop"]) == TYPE_BOOL
		)
		if not ok:
			return {"error": "a vehicle is malformed"}
		var v := LandsideVehicle.new()
		for field in VEHICLE_INTS:
			v.set(field, int(entry[field]))
		v.pickup_ready = entry["pickup_ready"]
		v.to_bus_stop = entry["to_bus_stop"]
		for id in entry["bookings"]:
			if not _whole(id) or v.bookings.has(int(id)):
				return {"error": "vehicle %d lists a bad or repeated booking" % v.id}
			v.bookings.append(int(id))
		for cid in entry["claimants"]:
			if not _whole(cid) or int(cid) <= 0 or v.claimants.has(int(cid)):
				return {"error": "vehicle %d lists a bad or repeated claimant" % v.id}
			v.claimants.append(int(cid))
		var problem := _vehicle_problem(v, last, next_id, paths, built, curbs)
		var keys: Array[String] = []
		if problem == "" and v.lane == LandsideVehicle.Lane.BERTH:
			@warning_ignore("integer_division")
			var join := (
				paths.bay_join[v.stop / 2]
				if v.kind == LandsideVehicle.Kind.BUS
				else paths.berth_join[v.stop]
			)
			if v.pos_mm < join:
				keys.append("berth %d" % v.stop)
				if v.kind == LandsideVehicle.Kind.BUS:
					keys.append("berth %d" % (v.stop + 1))
		elif problem == "" and v.lane == LandsideVehicle.Lane.BUS_STOP:
			keys.append("bus_stop")
		elif problem == "" and holds_slot(v):
			keys.append("slot %d:%d" % [v.lot, v.stop])
		if problem == "":
			for key in keys:
				if held.has(key):
					problem = "its %s is taken twice" % key
					break
				held[key] = true
		if problem != "":
			return {"error": "vehicle %d: %s" % [v.id, problem]}
		last = v.id
		out.append(v)
	var lot_problem := _lot_traffic_problem(out, definition.lots.size())
	if lot_problem != "":
		return {"error": lot_problem}
	return {"list": out}


## The car park rule LandsideSim keeps (_step_lot()): in each lot at most one
## car pulls out (or turns round), and none pulls in while one does. "" when
## the vehicles keep it.
static func _lot_traffic_problem(vehicles: Array[LandsideVehicle], lots: int) -> String:
	var leaving: Array[int] = []
	var arriving: Array[int] = []
	leaving.resize(lots)
	arriving.resize(lots)
	for v in vehicles:
		if v.lane != LandsideVehicle.Lane.SLOT:
			continue
		if v.stage == LandsideVehicle.Stage.LEAVE:
			leaving[v.lot] += 1
		elif v.stage == LandsideVehicle.Stage.DRIVE:
			arriving[v.lot] += 1
	for spot in lots:
		if leaving[spot] > 1:
			return "lot spot %d has more than one car pulling out" % spot
		if leaving[spot] > 0 and arriving[spot] > 0:
			return "lot spot %d has a car pulling in while one pulls out" % spot
	return ""


static func _vehicle_problem(
	v: LandsideVehicle,
	last: int,
	next_id: int,
	paths: LandsidePaths,
	built: Array[bool],
	curbs: Array[bool]
) -> String:
	var definition := paths.definition
	if v.id <= last or v.id >= next_id:
		return "its id is out of order"
	if v.kind < 0 or v.kind >= LandsideVehicle.Kind.size():
		return "its kind is out of range"
	if v.intent < 0 or v.intent >= LandsideVehicle.Intent.size():
		return "its intent is out of range"
	if not STAGE_LANES.has(v.stage) or not (STAGE_LANES[v.stage] as Array).has(v.lane):
		return "its stage and lane do not go together"
	var lot_lane := (
		v.lane
		in [LandsideVehicle.Lane.ACCESS, LandsideVehicle.Lane.SLOT, LandsideVehicle.Lane.LOT_EXIT]
	)
	if lot_lane != (v.lot >= 0) or v.lot >= definition.lots.size():
		return "its lot spot does not fit its lane"
	if lot_lane and not built[v.lot]:
		return "it uses a lot spot with no car park"
	if v.kind == LandsideVehicle.Kind.BUS and lot_lane:
		return "a bus cannot enter a parking lot"
	if (
		v.to_bus_stop
		and (v.kind != LandsideVehicle.Kind.BUS or definition.bus_stop == null or lot_lane)
	):
		return "only a bus may use the bus stop"
	if (
		v.lane == LandsideVehicle.Lane.BUS_STOP
		and (not v.to_bus_stop or definition.bus_stop == null or paths.bus_stop_path.is_empty())
	):
		return "it uses the bus stop without a bus stop"
	if v.lane == LandsideVehicle.Lane.BERTH and v.to_bus_stop:
		return "a bus-stop bus cannot hold a curb berth"
	var stops := -1
	match v.lane:
		LandsideVehicle.Lane.BERTH:
			stops = definition.berth_count()
		LandsideVehicle.Lane.ACCESS, LandsideVehicle.Lane.SLOT:
			stops = paths.lots[v.lot].slots.size()
	# A car on a slot path with no slot is turning round at the gate.
	var turning := (
		v.lane == LandsideVehicle.Lane.SLOT
		and v.stop == -1
		and v.stage == LandsideVehicle.Stage.LEAVE
	)
	var stop_ok := v.stop == -1 if stops < 0 else (v.stop >= 0 and v.stop < stops) or turning
	if not stop_ok:
		return "its berth or slot is out of range"
	if v.lane == LandsideVehicle.Lane.BERTH and v.kind == LandsideVehicle.Kind.BUS:
		if (
			v.stop % 2 != 0
			or v.stop + 1 >= definition.berth_count()
			or definition.berth_spot(v.stop) != definition.berth_spot(v.stop + 1)
		):
			return "a bus must hold a paired curb bay"
	if v.lane == LandsideVehicle.Lane.BERTH and definition.berth_spot(v.stop) >= 0:
		if not curbs[definition.berth_spot(v.stop)]:
			return "it is at a berth of a curb spot with no curb bay"
	var length := _lane_length(v, paths)
	if v.lane != LandsideVehicle.Lane.ROAD_IN and (v.pos_mm < 0 or v.pos_mm > length):
		return "its position is off its lane"
	var max_road_in := (
		paths.bus_stop_split
		if v.to_bus_stop and definition.bus_stop != null and not paths.bus_stop_path.is_empty()
		else definition.curb.stop_mm
	)
	if v.lane == LandsideVehicle.Lane.ROAD_IN and v.pos_mm > max_road_in:
		return "it stands past the curb on road_in"
	if not _stands_right(v, paths):
		return "its stage does not fit where it is on its berth or slot path"
	if (v.stage == LandsideVehicle.Stage.PARKED) != (v.leave_tick > 0):
		return "only a parked car has a leave tick"
	if v.stage == LandsideVehicle.Stage.LEAVE and not v.bookings.is_empty():
		return "a leaving car carries passengers"
	if v.stage_tick < 0:
		return "its stage tick is negative"
	if v.release_wait < 0 or v.release_wait > LandsideSim.RELEASE_GAP_TICKS:
		return "its release wait is out of range"
	if v.release_wait > 0 and v.bookings.is_empty():
		return "it waits to let a passenger out with nobody aboard"
	var standing := (
		v.stage == LandsideVehicle.Stage.DWELL or v.stage == LandsideVehicle.Stage.PARKED
	)
	if v.release_wait > 0 and not standing:
		return "it waits to let a passenger out away from its berth or slot"
	if v.pickup_boarded < 0 or v.pickup_boarded > int(LandsideVehicle.MAX_PARTY[v.kind]):
		return "its pickup boarded count is out of range"
	if v.pickup_boarded > 0 and v.intent != LandsideVehicle.Intent.PICKUP:
		return "a non-pickup vehicle boarded pickup passengers"
	if (
		v.pickup_boarded > 0
		and (
			v.lane == LandsideVehicle.Lane.ROAD_IN
			or (
				v.lane in [LandsideVehicle.Lane.BERTH, LandsideVehicle.Lane.BUS_STOP]
				and v.stage == LandsideVehicle.Stage.DRIVE
			)
		)
	):
		return "a pickup vehicle boarded passengers before reaching a curb berth"
	if v.intent == LandsideVehicle.Intent.PICKUP and (not v.bookings.is_empty() or lot_lane):
		return "a pickup vehicle must be an empty curb vehicle"
	if (
		not v.claimants.is_empty()
		and (v.stage != LandsideVehicle.Stage.PARKED or not v.bookings.is_empty() or v.pickup_ready)
	):
		return "only an unclaimed parked car may hold claimants"
	if v.pickup_ready and (v.stage != LandsideVehicle.Stage.PARKED or not v.bookings.is_empty()):
		return "only an empty parked car may be pickup-ready"
	return ""


## On a berth or slot path: before the stand pulling in, at it standing, at it
## or past it pulling out (a car let go on this tick has not moved yet; a
## turning car has no stand).
static func _stands_right(v: LandsideVehicle, paths: LandsidePaths) -> bool:
	if not (
		v.lane
		in [LandsideVehicle.Lane.BERTH, LandsideVehicle.Lane.BUS_STOP, LandsideVehicle.Lane.SLOT]
	):
		return true
	var stand := paths.stand_of(v.lane, v.lot, v.stop, v.kind == LandsideVehicle.Kind.BUS)
	match v.stage:
		LandsideVehicle.Stage.DRIVE:
			return v.pos_mm < stand
		LandsideVehicle.Stage.LEAVE:
			return v.pos_mm >= stand
	return v.pos_mm == stand


static func _lane_length(v: LandsideVehicle, paths: LandsidePaths) -> int:
	var is_bus := v.kind == LandsideVehicle.Kind.BUS
	if (
		v.lane
		in [LandsideVehicle.Lane.BERTH, LandsideVehicle.Lane.BUS_STOP, LandsideVehicle.Lane.SLOT]
	):
		return paths.end_of(v.lane, v.lot, v.stop, is_bus)
	return LandsideDefinition.length_mm(paths.path(v.lane, v.lot, v.stop, is_bus))


## Whether `v` holds its slot: driving to it on the access lane or its path,
## or parked in it; a car pulling out has let it go.
static func holds_slot(v: LandsideVehicle) -> bool:
	if v.stop < 0:
		return false
	if v.lane == LandsideVehicle.Lane.ACCESS:
		return true
	return v.lane == LandsideVehicle.Lane.SLOT and v.stage != LandsideVehicle.Stage.LEAVE


## Every IN_VEHICLE booking is listed by its vehicle, and every booking a
## vehicle lists is IN_VEHICLE there.
static func _aboard_problem(
	bookings: Array[ArrivalBooking], vehicles: Array[LandsideVehicle]
) -> String:
	var by_id := {}
	for b in bookings:
		by_id[b.id] = b
	var listed := {}
	for v in vehicles:
		for id in v.bookings:
			var b: ArrivalBooking = by_id.get(id)
			if b == null or b.state != ArrivalBooking.State.IN_VEHICLE or b.vehicle != v.id:
				return "vehicle %d lists booking %d, which is not aboard it" % [v.id, id]
			listed[id] = true
	for b in bookings:
		if b.state == ArrivalBooking.State.IN_VEHICLE and not listed.has(b.id):
			return "booking %d is in vehicle %d, which does not list it" % [b.id, b.vehicle]
	return ""


static func _whole(value: Variant) -> bool:
	return WholeNumber.is_whole(value)
