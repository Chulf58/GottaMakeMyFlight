class_name TestTerminalLiveliness
extends GdUnitTestSuite
## Regression tests for decision terminal-liveliness-linger-until-boarding-at-
## bars-restaurant (4ccbe9b3):
## 1. Sit-down airside guests (cafe, bar, restaurant) linger comfortably at
##    their table past minimum dwell until boarding approaches, paying once.
## 2. Walk-on stalls and landside venues do not linger past minimum dwell.
## 3. Lingering guests still leave safely by their JourneyForecast deadline
##    and make the flight with zero misses.
## 4. Mid-linger saves load cleanly and replay tick-for-tick with one payment.
## 5. Airside spare-time browsers prefer sit-down bars/restaurants over stalls
##    and actively browse airside shops across the terminal.

const SITE := preload("res://build/terminal_site.tres")

var _worlds: Array[PassengerTestWorld] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for world in _worlds:
		world.free_all()
	_worlds.clear()


func _apply(grid: BuildGrid, edit: BuildEdit) -> BuildResult:
	var res := grid.apply(edit)
	assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()
	return res


func _world(venue: StringName, boarding := 1500, doors := 4000, seed := 1) -> PassengerTestWorld:
	var grid := BuildGrid.new()
	CafeTestLayout.build(grid, false, venue)
	var world := PassengerTestWorld.make(
		grid, PassengerTestWorld.starts_with(boarding, doors), seed
	)
	_worlds.append(world)
	return world


func _build_lively_terminal() -> Dictionary:
	var grid := SiteGrid.new(SITE)
	assert_bool(ReferenceTerminal.build(grid, SITE.starter_offset)).is_true()
	var at := SITE.starter_offset
	_apply(grid, ReferenceTerminal.gate_desk_edit(at))
	var airside_exit := BuildEdit.place_object(
		BuildCatalog.AIRSIDE_EXIT_ID, at + Vector2i(13, 8), 2
	)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, airside_exit):
		_apply(grid, edit)

	# East airside wing (x 22..37, y 2..8): stall near entry, bar, restaurant,
	# and duty_free + kiosk further east so browsers cross the airside wing.
	var edits: Array[BuildEdit] = []
	for y in range(2, 9):
		for x in range(22, 38):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y) + at, BuildGrid.FLOOR_TILE, 1))
	for y in [4, 5, 6, 7]:
		edits.append(BuildEdit.remove_wall(Vector2i(21, y) + at, BuildGrid.Side.EAST))
	for res in grid.apply_batch(edits):
		assert_bool(res.ok).override_failure_message(res.reason_text()).is_true()
	EnclosureKit.close_floor(grid)

	var stall_id := (
		_apply(grid, BuildEdit.place_object(&"grab_and_go_stall", Vector2i(22, 3) + at, 0))
		. object_id
	)

	var bar_rect := Rect2i(Vector2i(24, 2) + at, Vector2i(4, 5))
	var bar_room := _apply(grid, BuildEdit.place_room(bar_rect, &"bar")).room_id
	_apply(grid, BuildEdit.place_object(&"bar_counter", bar_rect.position + Vector2i(1, 1), 0))

	var rest_rect := Rect2i(Vector2i(28, 2) + at, Vector2i(5, 5))
	var rest_room := _apply(grid, BuildEdit.place_room(rest_rect, &"restaurant")).room_id
	_apply(grid, BuildEdit.place_object(&"cafe_counter", rest_rect.position, 0))
	_apply(
		grid, BuildEdit.place_object(&"restaurant_table", rest_rect.position + Vector2i(2, 1), 0)
	)

	var shop_rect := Rect2i(Vector2i(33, 2) + at, Vector2i(5, 5))
	var shop_room := _apply(grid, BuildEdit.place_room(shop_rect, &"duty_free")).room_id
	_apply(grid, BuildEdit.place_object(&"duty_free_till", shop_rect.position, 0))
	_apply(grid, BuildEdit.place_object(&"duty_free_shelf", shop_rect.position + Vector2i(2, 1), 0))
	_apply(grid, BuildEdit.place_object(&"duty_free_shelf", shop_rect.position + Vector2i(2, 3), 0))

	return {
		"grid": grid,
		"stall_id": stall_id,
		"bar_room": bar_room,
		"rest_room": rest_room,
		"shop_room": shop_room,
	}


func test_airside_sit_down_guests_linger_until_boarding_and_pay_once() -> void:
	for venue in [&"cafe", &"bar", &"restaurant"]:
		var world := _world(venue, 1500, 4000)
		var paid: Array[int] = []
		world.sim.cafes.paid.connect(func(_id: int, _room: int, amt: int) -> void: paid.append(amt))
		var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		p.hunger = 0
		p.cafe_cooldown = 1000000
		while p.stage != Passenger.Stage.TO_GATE and world.clock.tick < 900:
			world.step()
		assert_bool(world.sim.cafes.try_visit(p)).is_true()
		var visit := world.sim.cafes.visit_of(p.id)
		while p.stage != Passenger.Stage.CAFE_SEATED and world.clock.tick < 1200:
			world.step()
		assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
		var min_dwell_end := visit.dwell_end
		assert_int(min_dwell_end).is_less(1400)
		# Past minimum dwell, the guest lingers comfortably in CAFE_SEATED unpaid.
		world.run_to(min_dwell_end + 80)
		assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
		assert_bool(visit.settled).is_false()
		assert_int(world.sim.wallet.balance).is_equal(0)
		# Still seated just before boarding opens, then stands up at boarding.
		world.run_to(1499)
		assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
		world.step()
		assert_int(p.stage).is_equal(Passenger.Stage.CAFE_STANDING_UP)
		assert_int(visit.outcome).is_equal(CafeVisit.Outcome.COMPLETE)
		assert_bool(visit.settled).is_true()
		assert_int(paid.size()).is_equal(1)
		assert_int(world.sim.wallet.balance).is_equal(paid[0])
		world.run_to(world.flights.doors_close_tick(PassengerTestWorld.FLIGHT))
		assert_int(p.stage).is_equal(Passenger.Stage.MADE)
		assert_int(paid.size()).is_equal(1)


func test_walk_on_stall_and_landside_cafe_do_not_linger() -> void:
	# Walk-on stall settles at the counter and never enters CAFE_SEATED.
	var stall_world := _world(&"stall", 1500, 4000)
	var stall_p := stall_world.passenger(stall_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	stall_p.hunger = 0
	stall_p.cafe_cooldown = 1000000
	while stall_p.stage != Passenger.Stage.TO_GATE and stall_world.clock.tick < 900:
		stall_world.step()
	assert_bool(stall_world.sim.cafes.try_visit(stall_p)).is_true()
	while stall_world.sim.cafes.visit_of(stall_p.id) != null and stall_world.clock.tick < 1000:
		assert_int(stall_p.stage).is_not_equal(Passenger.Stage.CAFE_SEATED)
		stall_world.step()
	assert_int(stall_world.clock.tick).is_less(1000)
	assert_int(stall_world.sim.wallet.balance).is_greater(0)

	# Landside cafe guest stands up right at minimum dwell_end well before boarding.
	var land_world := _world(&"cafe", 1500, 4000)
	var land_p := land_world.passenger(land_world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	land_p.hunger = 0
	land_p.cafe_cooldown = 1000000
	while land_p.stage != Passenger.Stage.TO_SECURITY and land_world.clock.tick < 600:
		land_world.step()
	assert_bool(land_world.sim.cafes.try_visit(land_p)).is_true()
	var visit := land_world.sim.cafes.visit_of(land_p.id)
	while land_p.stage != Passenger.Stage.CAFE_SEATED and land_world.clock.tick < 900:
		land_world.step()
	var dwell_end := visit.dwell_end
	land_world.run_to(dwell_end)
	assert_int(land_p.stage).is_equal(Passenger.Stage.CAFE_STANDING_UP)
	assert_int(land_world.clock.tick).is_equal(dwell_end)
	assert_int(land_world.clock.tick).is_less(1500)


func test_lingering_guest_leaves_before_forecast_deadline_and_makes_flight() -> void:
	# Tight charter-style window where boarding opens near the walk-to-gate
	# deadline: lingering stops LINGER_SAFETY_TICKS before visit.deadline.
	var world := _world(&"bar", 1500, 2600)
	var paid: Array[int] = []
	world.sim.cafes.paid.connect(func(_id: int, _room: int, amt: int) -> void: paid.append(amt))
	var p := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.hunger = 0
	p.cafe_cooldown = 1000000
	while p.stage != Passenger.Stage.TO_GATE and world.clock.tick < 900:
		world.step()
	assert_bool(world.sim.cafes.try_visit(p)).is_true()
	var visit := world.sim.cafes.visit_of(p.id)
	while p.stage != Passenger.Stage.CAFE_SEATED and world.clock.tick < 1200:
		world.step()
	assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
	# Simulate boarding-file / forecast pressure bringing visit.deadline earlier
	# than boarding_tick while the guest is lingering past minimum dwell.
	world.run_to(visit.dwell_end + 40)
	assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
	visit.deadline = world.clock.tick + 40
	while p.stage == Passenger.Stage.CAFE_SEATED and world.clock.tick < 1500:
		# Keep the simulated tight deadline ahead of boarding_tick on beat ticks.
		visit.deadline = mini(visit.deadline, world.clock.tick + 40)
		world.step()
	assert_int(p.stage).is_equal(Passenger.Stage.CAFE_STANDING_UP)
	assert_int(visit.outcome).is_equal(CafeVisit.Outcome.COMPLETE)
	assert_int(world.clock.tick).is_less(visit.deadline)
	assert_int(world.clock.tick).is_less(1500)
	assert_int(paid.size()).is_equal(1)
	world.run_to(world.flights.doors_close_tick(PassengerTestWorld.FLIGHT))
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)


func test_save_and_load_mid_linger_replays_identically_with_one_payment() -> void:
	var a := _world(&"bar", 1500, 4000, 42)
	var p := a.passenger(a.sim.spawn_now(PassengerTestWorld.FLIGHT))
	p.hunger = 0
	p.cafe_cooldown = 1000000
	while p.stage != Passenger.Stage.TO_GATE and a.clock.tick < 900:
		a.step()
	assert_bool(a.sim.cafes.try_visit(p)).is_true()
	var visit_a := a.sim.cafes.visit_of(p.id)
	while p.stage != Passenger.Stage.CAFE_SEATED and a.clock.tick < 1200:
		a.step()
	var min_dwell_end := visit_a.dwell_end
	# Advance well past minimum dwell into the lingering window, then save.
	a.run_to(min_dwell_end + 120)
	assert_int(p.stage).is_equal(Passenger.Stage.CAFE_SEATED)
	assert_bool(visit_a.settled).is_false()
	var snap: Dictionary = (
		JSON
		. parse_string(
			(
				JSON
				. stringify(
					{
						"clock": a.clock.to_snapshot(),
						"flights": a.flights.to_snapshot(),
						"grid": a.grid.to_snapshot(),
						"passengers": a.sim.to_snapshot(),
						"wallet": a.sim.wallet.to_snapshot(),
					}
				)
			)
		)
	)
	var grid_b := BuildGrid.new()
	assert_bool(grid_b.from_snapshot(snap["grid"])).is_true()
	var b := PassengerTestWorld.make(grid_b, PassengerTestWorld.starts_with(1500, 4000), 99)
	_worlds.append(b)
	assert_bool(b.clock.from_snapshot(snap["clock"])).is_true()
	assert_bool(b.flights.from_snapshot(snap["flights"])).is_true()
	assert_bool(b.sim.from_snapshot(snap["passengers"])).is_true()
	assert_bool(b.sim.wallet.from_snapshot(snap["wallet"])).is_true()
	var paid_b: Array[int] = []
	b.sim.cafes.paid.connect(func(_id: int, _room: int, amt: int) -> void: paid_b.append(amt))
	assert_str(b.signature()).is_equal(a.signature())
	var doors := a.flights.doors_close_tick(PassengerTestWorld.FLIGHT)
	while a.clock.tick <= doors:
		a.step()
		b.step()
	assert_str(b.signature()).is_equal(a.signature())
	assert_int(b.sim.wallet.balance).is_equal(a.sim.wallet.balance)
	assert_int(b.sim.wallet.balance).is_greater(0)
	assert_int(paid_b.size()).is_equal(1)
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)


func test_airside_kill_time_prefers_sit_down_bars_and_boosts_shops_with_zero_misses() -> void:
	var built := _build_lively_terminal()
	var grid: SiteGrid = built["grid"]
	var at := SITE.starter_offset

	# Direct check: a non-hungry airside browser near the closer stall still
	# chooses the sit-down bar over the walk-on stall.
	var probe_world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(1360), 7)
	probe_world.sim.site = SITE
	_worlds.append(probe_world)
	probe_world.run_to(10)
	var browser := ShopTestLayout.airside_guest(probe_world, 0, Vector2i(18, 5) + at)
	browser.hunger = 0
	browser.cafe_cooldown = 0
	var plan := probe_world.sim.cafes.plan_visit(browser, true)
	assert_dict(plan).is_not_empty()
	assert_array(["bar", "restaurant"]).contains([String(plan["type"])])

	# Multi-seed flight: sit-down bars/restaurants stay active, shops receive
	# healthy footfall across the airside wing, and zero passengers miss.
	var totals := {"food": 0, "sit_down": 0, "shop": 0, "missed": 0, "pax": 0}
	for seed in [11, 22, 33]:
		var w := PassengerTestWorld.make(grid, FlightSim.schedule_starts(1360), seed)
		w.sim.site = SITE
		_worlds.append(w)
		var settled := 0
		w.sim.cafes.paid.connect(
			func(_id: int, room: int, _amt: int) -> void:
				totals["food"] += 1
				if room == built["bar_room"] or room == built["rest_room"]:
					totals["sit_down"] += 1
		)
		w.sim.shops.paid.connect(
			func(_id: int, room: int, _amt: int) -> void:
				if room == built["shop_room"]:
					totals["shop"] += 1
		)
		w.sim.outcome.connect(
			func(_id: int, made: bool) -> void:
				settled += 1
				if not made:
					totals["missed"] += 1
		)
		var count := 16
		totals["pax"] += count
		assert_bool(w.sim.schedule_flight(PassengerTestWorld.FLIGHT, count)).is_true()
		var doors := w.flights.doors_close_tick(PassengerTestWorld.FLIGHT)
		while settled < count and w.clock.tick <= doors:
			w.step()
	print("lively terminal 3-seed totals: %s" % [totals])
	assert_int(totals["sit_down"]).is_greater_equal(6)
	assert_int(totals["shop"]).is_greater_equal(6)
	assert_int(totals["missed"]).is_equal(0)


func test_lingering_guest_yields_seat_as_complete_when_full_cafe_has_waiting_passenger() -> void:
	var world := _world(&"cafe", 1500, 4000, 1)
	var paid: Dictionary = {}
	world.sim.cafes.paid.connect(
		func(id: int, _room: int, _amount: int) -> void: paid[id] = paid.get(id, 0) + 1
	)

	var guests: Array[Passenger] = []
	for _i in 2:
		var g := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
		g.cafe_cooldown = 1000000
		g.hunger = 0
		guests.append(g)
		world.run_to(world.clock.tick + 15)

	var started := {}
	while started.size() < 2 and world.clock.tick < 1100:
		world.step()
		for g in guests:
			if not started.has(g.id) and g.stage == Passenger.Stage.TO_GATE:
				g.cafe_cooldown = 0
				g.hunger = 55
				assert_bool(world.sim.cafes.try_visit(g)).is_true()
				started[g.id] = true
	assert_int(started.size()).is_equal(2)

	while (
		(
			guests[0].stage != Passenger.Stage.CAFE_SEATED
			or guests[1].stage != Passenger.Stage.CAFE_SEATED
		)
		and world.clock.tick < 900
	):
		world.step()
	assert_int(guests[0].stage).is_equal(Passenger.Stage.CAFE_SEATED)
	assert_int(guests[1].stage).is_equal(Passenger.Stage.CAFE_SEATED)

	# Past minimum dwell and well before boarding: both guests linger with no pressure.
	var dwell := ServiceTypes.find_def(&"cafe").dwell_ticks
	world.run_to(maxi(guests[0].stage_tick, guests[1].stage_tick) + dwell + 40)
	assert_int(guests[0].stage).is_equal(Passenger.Stage.CAFE_SEATED)
	assert_int(guests[1].stage).is_equal(Passenger.Stage.CAFE_SEATED)
	assert_int(world.clock.tick).is_less(1300)

	# A third hungry passenger clears security and wants the full 1-table cafe.
	var waiter := world.passenger(world.sim.spawn_now(PassengerTestWorld.FLIGHT))
	waiter.cafe_cooldown = 1000000
	while waiter.stage != Passenger.Stage.TO_GATE and world.clock.tick < 1200:
		world.step()
	waiter.hunger = 60
	waiter.cafe_cooldown = 0

	var yielded_tick := -1
	while waiter.stage != Passenger.Stage.CAFE_SEATED and world.clock.tick < 1450:
		world.step()
		if yielded_tick < 0 and guests[0].stage == Passenger.Stage.CAFE_STANDING_UP:
			yielded_tick = world.clock.tick
			assert_int(world.sim.cafes.visit_of(guests[0].id).outcome).is_equal(
				CafeVisit.Outcome.COMPLETE
			)

	assert_int(yielded_tick).is_greater(0)
	assert_int(yielded_tick).is_less(1450)
	assert_int(waiter.stage).is_equal(Passenger.Stage.CAFE_SEATED)
	assert_int(int(paid.get(guests[0].id, 0))).is_equal(1)
	# Only one guest yielded; the second keeps lingering comfortably.
	assert_int(guests[1].stage).is_equal(Passenger.Stage.CAFE_SEATED)

	world.run_to(world.flights.doors_close_tick(PassengerTestWorld.FLIGHT) + 1)
	for g in [guests[0], guests[1], waiter]:
		assert_int(g.stage).is_equal(Passenger.Stage.MADE)
		assert_int(int(paid.get(g.id, 0))).is_greater_equal(1)
	assert_int(int(paid.get(guests[1].id, 0))).is_equal(1)
	assert_int(int(paid.get(waiter.id, 0))).is_equal(1)


func test_full_sit_down_venues_with_45_passengers_step_under_10ms_per_tick() -> void:
	var built := _build_lively_terminal()
	var grid: SiteGrid = built["grid"]
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(1800), 17)
	world.sim.site = SITE
	world.sim.cafes.hunger_enabled = true
	_worlds.append(world)

	var at := SITE.starter_offset
	for i in 45:
		var p := PassengerLifecycle.spawn(
			world.sim, PassengerTestWorld.FLIGHT, i % 2, ArrivalTypes.Type.TYPICAL, []
		)
		p.cafe_cooldown = 1000000
		if i < 8:
			# Fill airside bar & restaurant seats to 0 free seats.
			ShopTestLayout.to_airside(world, p, 0, Vector2i(24, 5) + at)
			p.hunger = 60
			p.cafe_cooldown = 0
			world.sim.cafes.try_visit(p)
		elif i < 28:
			# Keep 20 landside departing passengers in TO_SECURITY to exercise early rejection.
			p.cleared = false
			p.at = Vector2i(8, 12) + at
			p.clear_path()
			p.stage = Passenger.Stage.TO_SECURITY
			p.stage_tick = world.clock.tick
			p.hunger = 60
			p.cafe_cooldown = 0
		else:
			# Airside passengers walking/waiting at gate.
			ShopTestLayout.to_airside(world, p, 0, Vector2i(14, 5) + at)
			p.hunger = 0
	world.sim.mark_changed()

	# Run until lingering sits at 0 free seats, then measure 100 ticks (5 full beats).
	world.run_to(world.clock.tick + 350)
	world.sim.tick_usec_max = 0
	world.sim.tick_usec_total = 0
	world.sim.ticks_measured = 0
	for _t in 100:
		world.step()

	var avg_ms := (
		float(world.sim.tick_usec_total) / float(maxi(world.sim.ticks_measured, 1)) / 1000.0
	)
	var max_ms := float(world.sim.tick_usec_max) / 1000.0
	print("full-cafe 45-pax benchmark: avg=%.3f ms/tick max=%.3f ms/tick" % [avg_ms, max_ms])
	(
		assert_bool(avg_ms < 10.0)
		. override_failure_message("avg tick too slow: %.3f ms" % avg_ms)
		. is_true()
	)
	(
		assert_bool(max_ms < 25.0)
		. override_failure_message("max tick too slow: %.3f ms" % max_ms)
		. is_true()
	)
