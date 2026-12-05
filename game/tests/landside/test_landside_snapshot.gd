class_name TestLandsideSnapshot
extends GdUnitTestSuite
## The landside save part is checked whole before anything changes: a
## malformed part, a booking that is aboard a vehicle not listing it, two
## cars in one berth or slot, a stage on the wrong lane and a lot that does
## not fit the definition are each refused, and the sim and bookings keep
## what they had. Across parts, a booking must be for a flight the
## passengers part has scheduled (SaveLinks).

const BAD_CASES := [
	"unknown key",
	"old version",
	"lots size",
	"no lot built",
	"aboard unlisted",
	"listed not aboard",
	"stage off its lane",
	"berth twice",
	"released state saved",
	"missed above total",
]

var _land: LandsideTestWorld
## A JSON round trip of a part taken with cars on the road, in a berth (one
## still holding it, not already pulling out) and in the lot, and bookings both
## waiting and aboard.
var _data: Dictionary


func before() -> void:
	PassengerTestWorld.tracker = self
	_land = LandsideTestWorld.make(LandsideTestWorld.with_berths(1), [], 8)
	assert_bool(_land.landside.build_lot(0)).is_true()
	_land.schedule(40)
	while _land.sim.tick < 9000 and not _varied():
		_land.step()
	_data = JSON.parse_string(JSON.stringify(_part()))


func after() -> void:
	_land.free_all()
	PassengerTestWorld.tracker = null


func _part() -> Dictionary:
	return _land.landside.to_snapshot(_land.sim.arrivals, _land.sim.tick)


func _varied() -> bool:
	var lanes := {}
	for id in _land.landside.vehicle_ids():
		lanes[_land.landside.get_vehicle(id).lane] = true
	var lane := LandsideVehicle.Lane
	return lanes.has(lane.ROAD_IN) and _holder_of_a_berth() != 0 and lanes.has(lane.SLOT)


## The id of a car in a berth that still holds it (pulling in or standing; a
## car pulling out has given the berth up and may share it with the next), or 0.
func _holder_of_a_berth() -> int:
	for id in _land.landside.vehicle_ids():
		var v := _land.landside.get_vehicle(id)
		if v.lane == LandsideVehicle.Lane.BERTH and v.stage != LandsideVehicle.Stage.LEAVE:
			return id
	return 0


func _first(key: String, field: String, value: Variant) -> Dictionary:
	for entry in _data[key]:
		if entry[field] == value:
			return entry
	return {}


func test_the_part_loads_back_as_it_was() -> void:
	var states := {}
	for entry in _data["bookings"]:
		states[int(entry["state"])] = true
	print(
		(
			"tick %s vehicles %d bookings %d states %s"
			% [_data["tick"], _data["vehicles"].size(), _data["bookings"].size(), states.keys()]
		)
	)
	assert_bool(_varied()).is_true()
	assert_bool(states.has(ArrivalBooking.State.AWAITING)).is_true()
	assert_bool(states.has(ArrivalBooking.State.IN_VEHICLE)).is_true()
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(LandsideTestWorld.with_berths(1))).is_true()
	var bookings := ArrivalBookings.new()
	assert_bool(sim.from_snapshot(_data, bookings)).is_true()
	assert_str(JSON.stringify(sim.to_snapshot(bookings, _land.sim.tick))).is_equal(
		JSON.stringify(_part())
	)


## Breaks `d` (a copy of the saved part) the way `case_name` says.
func _break(d: Dictionary, case_name: String) -> void:
	match case_name:
		"unknown key":
			d["extra"] = 1
		"old version":
			d["save_version"] = 1
		"lots size":
			d["lots_built"] = [true, true, true]
		"no lot built":
			d["lots_built"] = [false, false]
		"aboard unlisted":
			for v in d["vehicles"]:
				(v["bookings"] as Array).clear()
		"listed not aboard":
			var b: Dictionary = _first("bookings", "state", ArrivalBooking.State.AWAITING)
			var entry: Dictionary = d["bookings"][(_data["bookings"] as Array).find(b)]
			(d["vehicles"][0]["bookings"] as Array).append(entry["id"])
		"stage off its lane":
			var driving: Dictionary = _first("vehicles", "lane", LandsideVehicle.Lane.ROAD_IN)
			d["vehicles"][(_data["vehicles"] as Array).find(driving)]["stage"] = (
				LandsideVehicle.Stage.DWELL
			)
		"berth twice":
			var holder := _holder_of_a_berth()
			var copy: Dictionary = _first("vehicles", "id", holder)
			copy = copy.duplicate(true)
			copy["id"] = d["next_vehicle_id"]
			copy["bookings"] = []
			d["next_vehicle_id"] += 1
			d["vehicles"].append(copy)
		"released state saved":
			d["bookings"][0]["state"] = ArrivalBooking.State.RELEASED
		"missed above total":
			var count: int = d["missed_total"] + 1
			d["missed"] = [{"flight": PassengerTestWorld.FLIGHT, "count": count}]


func test_bad_parts_are_refused_whole() -> void:
	for case_name in BAD_CASES:
		var bad: Dictionary = _data.duplicate(true)
		_break(bad, case_name)
		var loaded := LandsideSnapshot.load(bad, LandsideTestWorld.with_berths(1))
		print("%s: %s" % [case_name, loaded.get("error", "LOADED")])
		assert_bool(loaded.has("error")).override_failure_message(case_name).is_true()
	var sim := _land.landside
	var before := JSON.stringify(_part())
	var bad: Dictionary = _data.duplicate(true)
	bad["lots_built"] = []
	assert_bool(sim.from_snapshot(bad, _land.sim.arrivals)).is_false()
	assert_str(JSON.stringify(_part())).is_equal(before)


func test_the_previous_part_version_is_refused_naming_the_version_it_needs() -> void:
	var old: Dictionary = _data.duplicate(true)
	# Version 10: the lanes start and end 2.6 m inside the road's drawn ends, the
	# lot exits run in the far carriageway's lane and the berth tapers are new
	# curves (board 5fb27ab3), so a version-9 lane position names a different
	# place.
	old["save_version"] = 9
	var loaded := LandsideSnapshot.load(old, LandsideTestWorld.with_berths(1))
	assert_int(LandsideSnapshot.SAVE_VERSION).is_greater(9)
	assert_str(str(loaded.get("error", ""))).is_equal(
		"save_version must be %d" % LandsideSnapshot.SAVE_VERSION
	)


func test_a_booking_for_a_flight_not_scheduled_breaks_the_link() -> void:
	var loaded := LandsideSnapshot.load(_data, LandsideTestWorld.with_berths(1))
	var flights := {"flights": [{"id": PassengerTestWorld.FLIGHT}], "start_day": {}, "next_day": {}}
	var scheduled := {"scheduled": {PassengerTestWorld.FLIGHT: true}}
	assert_str(SaveLinks._landside_problem(loaded, scheduled, flights)).is_equal("")
	var problem := SaveLinks._landside_problem(loaded, {"scheduled": {}}, flights)
	print(problem)
	assert_str(problem).contains("which is not scheduled")
	loaded["bookings"] = []
	loaded["missed"] = {"GONE": 2}
	problem = SaveLinks._landside_problem(loaded, {"scheduled": {}}, flights)
	print(problem)
	assert_str(problem).contains("neither live nor issued")


func test_pickup_in_lot_and_early_boarding_are_refused() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(LandsideTestWorld.with_berths(1))).is_true()
	assert_bool(sim.build_lot(0, 0, LandsideLotSpot.Kind.SURFACE)).is_true()
	sim.add_vehicle(LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.PICKUP, [] as Array[int])
	var bookings := ArrivalBookings.new()
	var snap: Dictionary = JSON.parse_string(JSON.stringify(sim.to_snapshot(bookings, 0)))

	# Early pickup_boarded > 0 while still on ROAD_IN must be refused.
	var early: Dictionary = snap.duplicate(true)
	early["vehicles"][0]["pickup_boarded"] = 1
	var early_res := LandsideSnapshot.load(early, LandsideTestWorld.with_berths(1))
	assert_str(str(early_res.get("error", ""))).contains("before reaching a curb berth")

	# Early pickup_boarded > 0 while BERTH + Stage.DRIVE must be refused.
	var driving_berth: Dictionary = snap.duplicate(true)
	driving_berth["vehicles"][0]["lane"] = LandsideVehicle.Lane.BERTH
	driving_berth["vehicles"][0]["stop"] = 0
	driving_berth["vehicles"][0]["pos_mm"] = sim.paths.berth_stand[0] - 500
	driving_berth["vehicles"][0]["pickup_boarded"] = 1
	var berth_res := LandsideSnapshot.load(driving_berth, LandsideTestWorld.with_berths(1))
	assert_str(str(berth_res.get("error", ""))).contains("before reaching a curb berth")

	# Intent.PICKUP inside a parking lot lane must be refused.
	var lot_pickup: Dictionary = snap.duplicate(true)
	lot_pickup["vehicles"][0]["lane"] = LandsideVehicle.Lane.SLOT
	lot_pickup["vehicles"][0]["lot"] = 0
	lot_pickup["vehicles"][0]["stop"] = 0
	lot_pickup["vehicles"][0]["pos_mm"] = sim.paths.slot_stand[0][0]
	lot_pickup["vehicles"][0]["stage"] = LandsideVehicle.Stage.PARKED
	lot_pickup["vehicles"][0]["leave_tick"] = 100
	var lot_res := LandsideSnapshot.load(lot_pickup, LandsideTestWorld.with_berths(1))
	assert_str(str(lot_res.get("error", ""))).contains("empty curb vehicle")

	# Kind.CAR and Kind.BUS Intent.PICKUP at a valid curb bay load cleanly;
	# overlapping a car onto a bus's sibling berth [2*k, 2*k+1] is refused.
	var bus_sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(bus_sim.use_definition(LandsideTestWorld.STARTER)).is_true()
	var bus_id := bus_sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int]
	)
	var bus_v := bus_sim.get_vehicle(bus_id)
	bus_v.lane = LandsideVehicle.Lane.BERTH
	bus_v.stop = 0
	bus_v.pos_mm = bus_sim.paths.bay_stand[0]
	bus_v.stage = LandsideVehicle.Stage.DWELL
	bus_v.pickup_boarded = 8
	bus_sim._rederive()
	var bus_snap: Dictionary = JSON.parse_string(JSON.stringify(bus_sim.to_snapshot(bookings, 0)))
	var bus_loaded := LandsideSnapshot.load(bus_snap, LandsideTestWorld.STARTER)
	assert_bool(bus_loaded.has("error")).is_false()

	var sibling_clash: Dictionary = bus_snap.duplicate(true)
	sibling_clash["next_vehicle_id"] = bus_id + 2
	(
		sibling_clash["vehicles"]
		. append(
			{
				"id": bus_id + 1,
				"kind": LandsideVehicle.Kind.CAR,
				"intent": LandsideVehicle.Intent.PICKUP,
				"lane": LandsideVehicle.Lane.BERTH,
				"pos_mm": bus_sim.paths.berth_stand[1],
				"stage": LandsideVehicle.Stage.DWELL,
				"stop": 1,
				"lot": -1,
				"stage_tick": 0,
				"leave_tick": 0,
				"release_wait": 0,
				"pickup_boarded": 1,
				"bookings": [],
				"claimants": [],
				"pickup_ready": false,
				"to_bus_stop": false,
			}
		)
	)
	var clash_res := LandsideSnapshot.load(sibling_clash, LandsideTestWorld.STARTER)
	assert_str(str(clash_res.get("error", ""))).contains("taken twice")


func test_bus_stop_snapshot_round_trip_and_validation() -> void:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(LandsideTestWorld.STARTER)).is_true()
	var bookings := ArrivalBookings.new()
	var drop_b := ArrivalBooking.new()
	drop_b.id = 1
	drop_b.party = 1
	drop_b.flight_id = PassengerTestWorld.FLIGHT
	drop_b.unload_tick = 700
	drop_b.kind = LandsideVehicle.Kind.BUS
	drop_b.intent = LandsideVehicle.Intent.DROP
	drop_b.state = ArrivalBooking.State.IN_VEHICLE
	bookings._bookings.append(drop_b)
	bookings._by_id[1] = drop_b
	bookings._next_id = 2

	var bus_id := sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.DROP, [1] as Array[int]
	)
	drop_b.vehicle = bus_id
	var v := sim.get_vehicle(bus_id)
	v.lane = LandsideVehicle.Lane.BUS_STOP
	v.pos_mm = sim.paths.bus_stop_stand
	v.stage = LandsideVehicle.Stage.DWELL
	sim._rederive()
	assert_int(sim._bus_stop_holder).is_equal(bus_id)

	var snap: Dictionary = JSON.parse_string(JSON.stringify(sim.to_snapshot(bookings, 700)))
	var restored: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(restored.use_definition(LandsideTestWorld.STARTER)).is_true()
	var r_bookings := ArrivalBookings.new()
	assert_bool(restored.from_snapshot(snap, r_bookings)).is_true()
	assert_int(restored._bus_stop_holder).is_equal(bus_id)
	assert_bool(restored.get_vehicle(bus_id).to_bus_stop).is_true()

	# Duplicate bus_stop holder must be refused.
	var dup_snap: Dictionary = snap.duplicate(true)
	dup_snap["next_vehicle_id"] = bus_id + 2
	(
		dup_snap["vehicles"]
		. append(
			{
				"id": bus_id + 1,
				"kind": LandsideVehicle.Kind.BUS,
				"intent": LandsideVehicle.Intent.PICKUP,
				"lane": LandsideVehicle.Lane.BUS_STOP,
				"pos_mm": sim.paths.bus_stop_stand - 1000,
				"stage": LandsideVehicle.Stage.DRIVE,
				"stop": -1,
				"lot": -1,
				"stage_tick": 700,
				"leave_tick": 0,
				"release_wait": 0,
				"pickup_boarded": 0,
				"bookings": [],
				"claimants": [],
				"pickup_ready": false,
				"to_bus_stop": true,
			}
		)
	)
	var dup_res := LandsideSnapshot.load(dup_snap, LandsideTestWorld.STARTER)
	assert_str(str(dup_res.get("error", ""))).contains("bus_stop")

	# Car claiming to_bus_stop must be refused.
	var car_bus: Dictionary = snap.duplicate(true)
	car_bus["vehicles"][0]["kind"] = LandsideVehicle.Kind.CAR
	var car_res := LandsideSnapshot.load(car_bus, LandsideTestWorld.STARTER)
	assert_str(str(car_res.get("error", ""))).contains("only a bus")

	# Leaving bus waiting at pos_mm == bus_stop_end still holds bus_stop across save/load.
	var end_sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(end_sim.use_definition(LandsideTestWorld.STARTER)).is_true()
	var end_bus_id := end_sim.add_vehicle(
		LandsideVehicle.Kind.BUS, LandsideVehicle.Intent.PICKUP, [] as Array[int], true
	)
	var end_bus := end_sim.get_vehicle(end_bus_id)
	end_bus.lane = LandsideVehicle.Lane.BUS_STOP
	end_bus.pos_mm = end_sim.paths.bus_stop_end
	end_bus.stage = LandsideVehicle.Stage.LEAVE
	end_sim._rederive()
	assert_int(end_sim._bus_stop_holder).is_equal(end_bus_id)
	var end_snap: Dictionary = JSON.parse_string(
		JSON.stringify(end_sim.to_snapshot(ArrivalBookings.new(), 700))
	)
	var end_restored: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(end_restored.use_definition(LandsideTestWorld.STARTER)).is_true()
	assert_bool(end_restored.from_snapshot(end_snap, ArrivalBookings.new())).is_true()
	assert_int(end_restored._bus_stop_holder).is_equal(end_bus_id)
	var end_dup: Dictionary = end_snap.duplicate(true)
	end_dup["next_vehicle_id"] = end_bus_id + 2
	var dup_entry: Dictionary = end_snap["vehicles"][0].duplicate(true)
	dup_entry["id"] = end_bus_id + 1
	dup_entry["pos_mm"] = end_sim.paths.bus_stop_stand
	dup_entry["stage"] = LandsideVehicle.Stage.DWELL
	end_dup["vehicles"].append(dup_entry)
	var end_dup_res := LandsideSnapshot.load(end_dup, LandsideTestWorld.STARTER)
	assert_str(str(end_dup_res.get("error", ""))).contains("bus_stop")
