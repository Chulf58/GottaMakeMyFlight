class_name TestLandsideCongestion
extends GdUnitTestSuite
## A jammed curb or a full car park delays passengers (decision
## landside-congestion-a-jammed-curb-or-full-car-park-delays-pa). Each case
## measures release ticks against an uncongested control: cars that find
## every berth taken wait in the queue, and a car that means to park but
## finds the lot full drives on to the curb.

const STARTER := preload("res://landside/starter_landside.tres")
## Ticks between two cars that entered the road on the same tick (a gap).
const SPACING := LandsideSim.GAP_MM / LandsideSim.SPEED_MM
const CARS := 5

var _land: LandsideTestWorld
var _rng := RandomNumberGenerator.new()


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	_rng.seed = 11


func after_test() -> void:
	if _land != null:
		_land.free_all()
	_land = null


func _bare_sim(definition: LandsideDefinition = STARTER) -> LandsideSim:
	var sim: LandsideSim = auto_free(LandsideSim.new())
	assert_bool(sim.use_definition(definition)).is_true()
	sim.wallet = Wallet.new()
	return sim


## Vehicle id -> release tick, stepping from `from` to `to`.
func _run(sim: LandsideSim, from: int, to: int, out: Dictionary) -> void:
	for t in range(from, to):
		for event in sim.step(t, true, _rng):
			out[event["vehicle"]] = t


## Per car, release tick less the tick it would get out on a free road
## behind the cars that entered with it (the lead plus a gap per car ahead).
func _delays(released: Dictionary, entered: Dictionary, lead: int) -> Array[int]:
	var out: Array[int] = []
	var ids: Array = released.keys()
	ids.sort()
	for id in ids:
		out.append(released[id] - entered[id][0] - lead - entered[id][1] * SPACING)
	return out


func _three_berths() -> LandsideDefinition:
	var definition: LandsideDefinition = STARTER.duplicate(true)
	var berths := definition.curb.berths.duplicate()
	berths.append(Vector3(-24.75, 0.1, -57.2))
	definition.curb.berths = berths
	var get_out := definition.curb.get_out.duplicate()
	get_out.append(Vector3(-24.75, 0.2, -59.4))
	definition.curb.get_out = get_out
	return definition


func test_a_jammed_curb_delays_release_by_measured_ticks_against_a_control() -> void:
	# Three berths, as the curb was before it became two berths.
	var three := _three_berths()
	var control := _bare_sim(three)
	var jammed := _bare_sim(three)
	var lead := control.lead_ticks(LandsideVehicle.Intent.DROP)
	var entered_control := {}
	var entered_jammed := {}
	var released_control := {}
	var released_jammed := {}
	for i in CARS:
		var booking: Array[int] = [i + 1]
		# Jammed: all five on tick 0, one behind the other.
		var id := jammed.add_vehicle(
			LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.DROP, booking
		)
		entered_jammed[id] = [0, i]
	for t in range(0, 2000):
		_run(control, t, t + 1, released_control)
		# Control: one car every 100 ticks, so each finds a free berth.
		if t % 100 == 0 and t < CARS * 100:
			var booking: Array[int] = [t / 100 + 1]
			var id := control.add_vehicle(
				LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.DROP, booking
			)
			entered_control[id] = [t, 0]
	var took := {}
	for t in range(1, 2000):
		for event in jammed.step(t, true, _rng):
			released_jammed[event["vehicle"]] = t
		for id in jammed.vehicle_ids():
			var v := jammed.get_vehicle(id)
			if v.lane == LandsideVehicle.Lane.BERTH:
				took[id] = v.stop
	var control_delays := _delays(released_control, entered_control, lead)
	var jammed_delays := _delays(released_jammed, entered_jammed, lead)
	print("control %s jammed %s took %s" % [control_delays, jammed_delays, took])
	assert_array(control_delays).is_equal([0, 0, 0, 0, 0])
	assert_int(three.curb.berths.size()).is_equal(3)
	# The first three find a free berth and pull in from the stop, so a berth
	# further on lets its car out later by the extra drive along the authored
	# berth paths (the lead counts the nearest berth): 6.5 m and 16 m further.
	var paths := LandsidePaths.new(three)
	var stop := three.curb.stop_mm
	var extra: Array[int] = []
	for berth in 3:
		extra.append(_ticks(paths.berth_stand[berth] - stop) - _ticks(paths.berth_stand[0] - stop))
	assert_array(extra).is_equal([0, 13, 32])
	# The fourth and fifth wait at the stop for the first and second car's
	# berths: that car's dwell, its way out until it is back on the road line,
	# the curb clear for it to pull out, then the waiting car's own pull-in.
	# With outer-highway 2.5x speed and curved berth 0 transition onto z = -52.2,
	# the 5th queued car enters berth 1 after berth 0 clears (+3 ticks: 70 vs 67).
	assert_array(jammed_delays).is_equal([0, 13, 32, 41, 70])
	assert_array([took[1], took[2], took[3], took[4], took[5]]).is_equal([0, 1, 2, 0, 1])


static func _ticks(mm: int) -> int:
	return ceili(float(mm) / LandsideSim.SPEED_MM)


func test_a_jammed_curb_delays_passengers_against_an_uncongested_control() -> void:
	var control := LandsideTestWorld.make(null, [], 5)
	var jammed := LandsideTestWorld.make(LandsideTestWorld.with_berths(1), [], 5)
	for world in [control, jammed]:
		(
			assert_bool(
				(
					world
					. world
					. grid
					. apply(
						BuildEdit.place_object(
							&"checkin_desk", Vector2i(8, 11) + LandKit.FIRST_SITE, 0
						)
					)
					. ok
				)
			)
			. is_true()
		)
		world.schedule(64)
		var doors: int = world.world.flights.doors_close_tick(PassengerTestWorld.FLIGHT)
		while world.released.size() < 64 and world.sim.tick < doors:
			world.step()
	# The same seed books the same parties at the same ticks in both.
	assert_dict(jammed.unload).is_equal(control.unload)
	var control_total := 0
	var jammed_total := 0
	for delay in control.delays():
		control_total += delay
	for delay in jammed.delays():
		jammed_total += delay
	print(
		(
			"bookings %d control released %d delay %d max %d; one berth released %d delay %d max %d"
			% [
				control.unload.size(),
				control.released.size(),
				control_total,
				control.delays().max(),
				jammed.released.size(),
				jammed_total,
				jammed.delays().max()
			]
		)
	)
	assert_int(control.released.size()).is_equal(64)
	assert_int(jammed.released.size()).is_equal(64)
	assert_int(jammed_total).is_greater(control_total)
	assert_int(jammed.delays().max()).is_greater(control.delays().max())
	control.free_all()
	jammed.free_all()


func test_a_full_lot_diverts_the_car_to_the_curb() -> void:
	var sim := _bare_sim()
	assert_bool(sim.build_lot(0)).is_true()
	var slots := STARTER.lots[0].slots.size()
	var parked := []
	var diverted := []
	sim.parked.connect(func(id: int, _lot: int) -> void: parked.append(id))
	sim.diverted.connect(func(id: int) -> void: diverted.append(id))
	for i in slots:
		var booking: Array[int] = [i + 1]
		sim.add_vehicle(LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PARK, booking)
	_run(sim, 1, 1000, {})
	assert_int(parked.size()).is_equal(slots)
	assert_int(sim.free_slots(0)).is_equal(0)
	assert_array(diverted).is_empty()
	var last: Array[int] = [slots + 1]
	# The curb lead depends on the berth a car would take, so it is read while
	# the curb is free, before this car takes berth 0.
	var curb_lead := sim.lead_ticks(LandsideVehicle.Intent.DROP)
	var id := sim.add_vehicle(LandsideVehicle.Kind.CAR, LandsideVehicle.Intent.PARK, last)
	var events := {}
	var walks := {}
	for t in range(1000, 2000):
		for event in sim.step(t, true, _rng):
			events[event["vehicle"]] = t
			walks[event["vehicle"]] = event["walk"]
		if events.has(id):
			break
	var v := sim.get_vehicle(id)
	print(
		(
			"parked %d diverted %s released at %d (park lead %d, curb lead %d) walk %s"
			% [
				parked.size(),
				diverted,
				events.get(id, -1) - 999,
				sim.lead_ticks(LandsideVehicle.Intent.PARK),
				curb_lead,
				walks.get(id)
			]
		)
	)
	assert_array(diverted).is_equal([id])
	assert_int(parked.size()).is_equal(slots)
	assert_int(v.intent).is_equal(LandsideVehicle.Intent.DROP)
	assert_int(v.lot).is_equal(-1)
	assert_int(v.lane).is_equal(LandsideVehicle.Lane.BERTH)
	assert_array(walks[id]).is_equal([STARTER.curb.get_out[v.stop]])
	# It gets out at the curb, the drive past the lot's turn later than a
	# free slot would have let it out.
	assert_int(events[id] - 999).is_equal(curb_lead)
	assert_int(sim.wallet.balance).is_equal(slots * LandsideSim.SURFACE_LOT_FEE)


func test_two_berth_starter_curb_queues_wave_and_extra_bay_relieves_it() -> void:
	assert_int(STARTER.curb.berths.size()).is_equal(2)
	var starter_sim := _bare_sim()
	var expanded_sim := _bare_sim()
	assert_bool(expanded_sim.build_curb(0)).is_true()
	var lead_starter := starter_sim.lead_ticks(LandsideVehicle.Intent.DROP)
	var lead_expanded := expanded_sim.lead_ticks(LandsideVehicle.Intent.DROP)
	var rel_starter := {}
	var rel_expanded := {}
	for i in 4:
		var b1: Array[int] = [i + 1]
		var b2: Array[int] = [i + 1]
		starter_sim.add_vehicle(LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.DROP, b1)
		expanded_sim.add_vehicle(LandsideVehicle.Kind.TAXI, LandsideVehicle.Intent.DROP, b2)
	_run(starter_sim, 1, 1000, rel_starter)
	_run(expanded_sim, 1, 1000, rel_expanded)
	# With 2 starter berths, the 3rd and 4th cars queue for a berth to clear;
	# adding Curb Bay 0 (4 berths total) lets all 4 cars pull straight into berths.
	var starter_last: int = rel_starter.values().max() - lead_starter - 3 * SPACING
	var expanded_last: int = rel_expanded.values().max() - lead_expanded - 3 * SPACING
	assert_int(starter_last).is_greater(expanded_last)
