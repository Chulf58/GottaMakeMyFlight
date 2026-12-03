class_name TestGateCapacityAdmission
extends GdUnitTestSuite
## Security admission against the gate places (decision gate-full-design-
## passengers-reserve-a-gate-seat-or-standing, points 1, 2 and 4): a front is
## admitted only with a reserved seat or spot, waits on its lane cell stuck
## GATE_FULL otherwise, is admitted once a place frees or its boarding opens,
## and competing fronts go earliest boarding tick first. Held passengers never
## share a cell. Each case builds its own small world, as each moves
## passengers and claims.

var _gate: GateFullWorld
var _world: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	_gate = null
	_world = null


## The gate holds SPOTS passengers; the next front waits on its lane cell,
## GATE_FULL, and no one more is admitted until a stander leaves, then exactly
## one is.
func test_a_full_gate_holds_the_front_until_one_place_frees() -> void:
	_gate = GateFullWorld.make()
	var sim := _gate.world.sim
	sim.standing.rebuild(sim)
	assert_int(sim.standing.spots.size()).is_equal(GateFullWorld.SPOTS)
	_gate.send_many(GateFullWorld.SPOTS + 3)
	var full := func() -> bool:
		var front := _gate.front()
		return front != null and front.stuck == Passenger.Stuck.GATE_FULL
	assert_bool(_gate.run_until(full)).is_true()
	var front := _gate.front()
	var held_count := _gate.admitted.size()
	_gate.world.run_to(_gate.world.clock.tick + 300)
	var cells: Array = sim.layout.lanes[_gate.station]
	print(
		(
			"spots %d, standing %d, admitted %d then %d, front %d at %s (lane cell %s), stuck %d"
			% [
				sim.standing.spots.size(),
				_gate.standing_count(),
				held_count,
				_gate.admitted.size(),
				front.id,
				front.at,
				cells[0],
				front.stuck
			]
		)
	)
	assert_int(held_count).is_equal(GateFullWorld.SPOTS)
	assert_int(_gate.admitted.size()).is_equal(held_count)
	assert_that(front.at).is_equal(cells[0])
	assert_int(front.stuck).is_equal(Passenger.Stuck.GATE_FULL)
	assert_array(sim.gates.shortage(sim)).contains([front.id])
	assert_str(sim.bubble_text(front)).is_equal("The gate is full")
	# One stander leaves: exactly one more is admitted, the old front.
	for id in sim.passenger_ids():
		if _gate.world.passenger(id).stage == Passenger.Stage.STANDING:
			sim._finish(_gate.world.passenger(id), true)
			break
	_gate.world.run_to(_gate.world.clock.tick + 300)
	print("after one place freed: admitted %d" % _gate.admitted.size())
	assert_int(_gate.admitted.size()).is_equal(held_count + 1)
	assert_bool(_gate.admitted.has(front.id)).is_true()


## A front whose boarding has opened needs no gate place: it is admitted.
func test_a_front_whose_boarding_is_open_is_admitted() -> void:
	_gate = GateFullWorld.make()
	_gate.send_many(GateFullWorld.SPOTS + 2)
	var full := func() -> bool:
		var f := _gate.front()
		return f != null and f.stuck == Passenger.Stuck.GATE_FULL
	assert_bool(_gate.run_until(full)).is_true()
	var front := _gate.front()
	var before := _gate.admitted.size()
	front.boarding_tick = _gate.world.clock.tick
	_gate.world.step()
	print("boarding open: admitted %d -> %d" % [before, _gate.admitted.size()])
	assert_bool(_gate.admitted.has(front.id)).is_true()
	assert_int(front.stuck).is_equal(Passenger.Stuck.NONE)


## 30 passengers queued at the two scanners of the seatless reference terminal
## with every standing spot taken: each scanner's front is held GATE_FULL on
## its own lane cell, so at least two passengers are held, each on its own
## cell, none on a scanner exit. Passengers waiting in a queue's holding list
## are a separate cause (board c5b6664f) and are only printed.
func test_held_passengers_never_share_a_cell() -> void:
	_world = TestStandingSpotClaims.seatless_world()
	var sim := _world.sim
	var fake := 90000
	for id: int in sim.standing.spots:
		sim.standing.claim(fake, id)
		fake += 1
	var stations: Array[int] = []
	stations.assign(sim.layout.scanners)
	stations.sort()
	for i in 30:
		var station := stations[i % stations.size()]
		var cells: Array = sim.layout.lanes[station]
		var p := TestStandingSpotClaims.cleared(_world)
		p.cleared = false
		p.station = station
		p.stage = Passenger.Stage.SECURITY_QUEUE
		var q := sim._queue(station)
		var place: int = (q["lane"] as Array).size()
		if place < cells.size():
			p.at = cells[place]
			(q["lane"] as Array).append(p.id)
		else:
			p.at = cells[cells.size() - 1]
			(q["holding"] as Array).append(p.id)
	_world.run_to(_world.clock.tick + 200)
	var held := sim.gates.shortage(sim)
	var cells_held := {}
	for id in held:
		cells_held[_world.passenger(id).at] = true
	var exits := {}
	for station in stations:
		exits[sim.security.exit_cell(station)] = true
	print(
		(
			"stations %d, spots %d, claims %d, held %d on %d cells, lanes %d+%d, holding %d+%d"
			% [
				stations.size(),
				sim.standing.spots.size(),
				sim.standing.claim_count(),
				held.size(),
				cells_held.size(),
				sim.queue_of(stations[0]).size(),
				sim.queue_of(stations[1]).size(),
				sim.holding_of(stations[0]).size(),
				sim.holding_of(stations[1]).size()
			]
		)
	)
	assert_int(stations.size()).is_equal(2)
	assert_int(held.size()).is_greater_equal(2)
	assert_int(cells_held.size()).is_equal(held.size())
	for cell: Vector2i in cells_held:
		assert_bool(exits.has(cell)).is_false()


## 30 cleared passengers in the seatless reference terminal, where standing
## spots cover the whole trusted airside: nobody is held while spots remain.
func test_thirty_cleared_passengers_find_spots_in_the_airside() -> void:
	_world = TestStandingSpotClaims.seatless_world()
	var group: Array[Passenger] = []
	for i in 30:
		group.append(TestStandingSpotClaims.cleared(_world))
	var standing := func() -> bool:
		return group.all(func(p: Passenger) -> bool: return p.stage == Passenger.Stage.STANDING)
	for i in 900:
		if standing.call():
			break
		_world.step()
	var held := _world.sim.gates.shortage(_world.sim)
	var spots := _world.sim.standing
	print(
		(
			"spots %d, claims %d, held %d, all standing %s"
			% [spots.spots.size(), spots.claim_count(), held.size(), standing.call()]
		)
	)
	assert_bool(standing.call()).is_true()
	assert_int(held.size()).is_equal(0)
	assert_int(spots.spots.size()).is_greater(spots.claim_count())


## Two fronts ready on one tick, one free place: the earlier boarding tick
## takes it whatever the station order, and the other waits GATE_FULL.
func test_the_earliest_boarding_tick_wins_among_competing_fronts() -> void:
	for early_on_second in [true, false]:
		_world = TestStandingSpotClaims.seatless_world()
		var sim := _world.sim
		var stations: Array[int] = []
		stations.assign(sim.layout.scanners)
		stations.sort()
		assert_int(stations.size()).is_equal(2)
		var spots := sim.standing
		var free := spots.free_nearest(sim.security.exit_cell(stations[0]))
		var fake := 90000
		for id: int in spots.spots:
			if id != free[0]:
				spots.claim(fake, id)
				fake += 1
		var fronts: Array[Passenger] = []
		for station in stations:
			var p := TestStandingSpotClaims.cleared(_world)
			p.cleared = false
			p.station = station
			p.stage = Passenger.Stage.SECURITY_QUEUE
			p.at = sim.layout.lanes[station][0]
			(sim._queue(station)["lane"] as Array).append(p.id)
			fronts.append(p)
		var early := fronts[1] if early_on_second else fronts[0]
		var late := fronts[0] if early_on_second else fronts[1]
		early.boarding_tick = 2900
		late.boarding_tick = 3000
		_world.step()
		print(
			(
				"early %d at station %d: stage %d; late %d at station %d: stage %d, stuck %d"
				% [
					early.id,
					early.station,
					early.stage,
					late.id,
					late.station,
					late.stage,
					late.stuck
				]
			)
		)
		assert_int(early.stage).is_equal(Passenger.Stage.SECURITY)
		assert_int(spots.reserved_of(early.id)).is_equal(free[0])
		assert_int(late.stage).is_equal(Passenger.Stage.SECURITY_QUEUE)
		assert_int(late.stuck).is_equal(Passenger.Stuck.GATE_FULL)


## A miss while held for a gate place is the terminal's: the GATE_FULL front
## and the passenger queued behind it are recorded as crowding misses.
func test_a_miss_while_the_gate_is_full_is_a_crowding_miss() -> void:
	_gate = GateFullWorld.make()
	_gate.send_many(GateFullWorld.SPOTS + 2)
	var full := func() -> bool:
		var f := _gate.front()
		var lane := _gate.world.sim.queue_of(_gate.station)
		return f != null and f.stuck == Passenger.Stuck.GATE_FULL and lane.size() == 2
	assert_bool(_gate.run_until(full)).is_true()
	var sim := _gate.world.sim
	var lane := sim.queue_of(_gate.station)
	var front := _gate.world.passenger(lane[0])
	var behind := _gate.world.passenger(lane[1])
	sim._finish(behind, false)
	sim._finish(front, false)
	print("missed: front stuck %d, behind stuck %d" % [front.missed_stuck, behind.missed_stuck])
	assert_int(front.missed_stuck).is_equal(Passenger.Stuck.CROWDED)
	assert_int(behind.missed_stuck).is_equal(Passenger.Stuck.CROWDED)
	var text := FlightResult.reason_text(front.missed_stage, front.missed_stuck)
	assert_str(text).is_equal(FlightResult.CROWDED_TEXT)


## Stale leading fronts (dangling, off-cell/moving, and on-cell non-SECURITY_QUEUE)
## are drained loudly without reserving a gate spot or setting GATE_FULL, so a
## valid queued passenger behind them at cells[0] is admitted on the same tick.
func test_stale_front_is_dropped_without_reserving_a_gate_spot_or_setting_gate_full() -> void:
	_world = TestStandingSpotClaims.seatless_world()
	_world.step()
	var sim := _world.sim
	var stations: Array[int] = []
	stations.assign(sim.layout.scanners)
	stations.sort()
	assert_int(stations.size()).is_equal(2)
	var spots := sim.standing
	var free := spots.free_nearest(sim.security.exit_cell(stations[0]))
	var fake := 90000
	for id: int in spots.spots:
		if id != free[0]:
			spots.claim(fake, id)
			fake += 1
	var cells0: Array = sim.layout.lanes[stations[0]]
	var stale_moving := TestStandingSpotClaims.cleared(_world)
	stale_moving.cleared = false
	stale_moving.station = 0
	stale_moving.stage = Passenger.Stage.MADE
	stale_moving.stuck = Passenger.Stuck.NONE
	stale_moving.set_path([cells0[1], cells0[0]])
	var stale_made := TestStandingSpotClaims.cleared(_world)
	stale_made.cleared = false
	stale_made.station = 0
	stale_made.stage = Passenger.Stage.MADE
	stale_made.stuck = Passenger.Stuck.NONE
	stale_made.at = cells0[0]
	var valid := TestStandingSpotClaims.cleared(_world)
	valid.cleared = false
	valid.station = stations[0]
	valid.stage = Passenger.Stage.SECURITY_QUEUE
	valid.stuck = Passenger.Stuck.NONE
	valid.at = cells0[0]
	(sim._queue(stations[0])["lane"] as Array).assign(
		[999999, stale_moving.id, stale_made.id, valid.id]
	)
	await (
		assert_error(func() -> void: sim.gates.admit(sim))
		. is_push_error(
			(
				(
					"SecurityRuntime.admit_front: refused passenger 999999 at station %d "
					+ "(stage null, expected SECURITY_QUEUE)"
				)
				% stations[0]
			)
		)
	)
	assert_array(sim.queue_of(stations[0])).is_empty()
	assert_int(stale_moving.stage).is_equal(Passenger.Stage.MADE)
	assert_int(stale_moving.stuck).is_equal(Passenger.Stuck.NONE)
	assert_int(spots.reserved_of(stale_moving.id)).is_equal(StandingSpots.NO_SPOT)
	assert_int(stale_made.stage).is_equal(Passenger.Stage.MADE)
	assert_int(stale_made.stuck).is_equal(Passenger.Stuck.NONE)
	assert_int(spots.reserved_of(stale_made.id)).is_equal(StandingSpots.NO_SPOT)
	assert_int(valid.stage).is_equal(Passenger.Stage.SECURITY)
	assert_int(spots.reserved_of(valid.id)).is_equal(free[0])
	# Even with 0 free spots left, an off-cell stale front is dropped without GATE_FULL.
	var stale_gate := TestStandingSpotClaims.cleared(_world)
	stale_gate.cleared = false
	stale_gate.station = 99
	stale_gate.stage = Passenger.Stage.TO_GATE
	stale_gate.stuck = Passenger.Stuck.NONE
	stale_gate.at = sim.layout.lanes[stations[1]][1]
	(sim._queue(stations[1])["lane"] as Array).assign([stale_gate.id])
	await (
		assert_error(func() -> void: sim.gates.admit(sim))
		. is_push_error(
			(
				(
					"SecurityRuntime.admit_front: refused passenger %d at station %d "
					+ "(stage TO_GATE, expected SECURITY_QUEUE)"
				)
				% [stale_gate.id, stations[1]]
			)
		)
	)
	assert_array(sim.queue_of(stations[1])).is_empty()
	assert_int(stale_gate.stage).is_equal(Passenger.Stage.TO_GATE)
	assert_int(stale_gate.station).is_equal(99)
	assert_int(stale_gate.stuck).is_equal(Passenger.Stuck.NONE)
	assert_int(spots.reserved_of(stale_gate.id)).is_equal(StandingSpots.NO_SPOT)


## A passenger handed back to TO_GATE from CAFE_STANDING_UP via VisitHandBack
## plans its gate seat/spot on tick T + 1 without stalling up to BEAT_TICKS.
func test_visit_hand_back_to_gate_plans_spot_on_next_tick() -> void:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_world = world
	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.carry_on = 1
	p.hunger = 0
	p.cafe_cooldown = 1000000
	p.liquids = false
	p.alarm = false
	while p.stage != Passenger.Stage.TO_GATE and world.clock.tick < 3000:
		world.step()
	assert_bool(world.sim.cafes.try_visit(p)).is_true()
	while p.stage != Passenger.Stage.CAFE_SEATED and world.clock.tick < 3000:
		world.step()
	assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
	world.sim.cafes.visit_of(p.id).deadline = world.clock.tick + 1
	while p.stage != Passenger.Stage.CAFE_STANDING_UP and world.clock.tick < 3000:
		world.step()
	while p.stage == Passenger.Stage.CAFE_STANDING_UP and world.clock.tick < 3000:
		world.step()
	assert_int(p.stage).is_equal(Passenger.Stage.TO_GATE)
	var hand_back_tick := world.clock.tick
	assert_int(p.stage_tick).is_equal(hand_back_tick)
	assert_int(posmod(hand_back_tick + 1, PassengerSim.BEAT_TICKS)).is_not_equal(
		posmod(p.id, PassengerSim.BEAT_TICKS)
	)
	world.step()
	var claimed := p.seat_object != 0 or world.sim.standing.spot_of(p.id) != StandingSpots.NO_SPOT
	assert_bool(claimed).is_true()
	assert_bool(world.sim.standing.is_held(p)).is_false()
