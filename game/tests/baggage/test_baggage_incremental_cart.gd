class_name TestBaggageIncrementalCart
extends GdUnitTestSuite
## Incremental outbound cart loading (WAIT_BAGS_OUT), PassengerSim check-in
## completion check, cutoff/hard-deadline safety, 1-cart inbound & earlier-
## flight preemption, and SaveGame/BaggageSnapshot v6 WAIT_BAGS_OUT round-trip.

const RAMP := StaffMember.Role.RAMP


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func _wire_passenger_bag_world() -> Dictionary:
	var pw := PassengerTestWorld.reference_world(7)
	BagRoomKit.connect_reference_desk2(pw.grid)
	# Remove unconnected desk 1 so every passenger checks in onto the connected belt.
	var desks: Array[int] = pw.sim.layout.desks.duplicate()
	desks.sort()
	if desks.size() > 1:
		pw.grid.apply(BuildEdit.remove_object(desks[0]))
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(pw.clock, pw.flights, pw.grid, pw.sim)
	var finances := auto_free(Finances.new()) as Finances
	finances.clock = pw.clock
	finances.start_new_game()
	var dispatch := auto_free(RampDispatch.new()) as RampDispatch
	dispatch.bind(pw.clock, pw.staff, bags, pw.flights, finances, null)
	pw.staff.hire(RAMP)
	var views := auto_free(BaggageViews.new()) as BaggageViews
	views.clock = pw.clock
	views.sim = bags
	add_child(views)
	return {"pw": pw, "bags": bags, "dispatch": dispatch, "views": views}


func _build_shared_inbound_outbound_world(
	in_starts: Array[int], out_starts: Array[int]
) -> Dictionary:
	var grid := PassengerTestWorld.floored(Vector2i(20, 14))
	for y in range(0, 4):
		for x in range(0, 20):
			grid.apply(BuildEdit.remove_floor(Vector2i(x, y)))
	for y in range(4, 14):
		grid.apply(BuildEdit.remove_floor(Vector2i(19, y)))
	(
		assert_bool(grid.apply(BuildEdit.place_room(Rect2i(13, 4, 4, 5), BeltShaper.BAG_ROOM)).ok)
		. is_true()
	)
	var bay := BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(14, 4), 0)
	for edit: BuildEdit in DoorPlacement.edits_for(grid, bay):
		assert_bool(grid.apply(edit).ok).is_true()
	var cart_id := PassengerTestWorld.place(grid, BaggageSim.CART_DEF, Vector2i(15, 5), 0)
	assert_int(cart_id).is_greater(0)
	var desk_id := PassengerTestWorld.place(grid, BeltShaper.DESK, Vector2i(2, 7), 0)
	var out_plan := BeltShaper.plan_line(grid, Vector2i(3, 6), Vector2i(13, 6), 0)
	assert_bool(out_plan.result.ok).is_true()
	for res in grid.apply_batch(out_plan.edits):
		assert_bool(res.ok).is_true()
	(
		assert_bool(
			grid.apply(BuildEdit.place_room(Rect2i(7, 8, 6, 4), BeltShaper.BAGGAGE_CLAIM)).ok
		)
		. is_true()
	)
	(
		assert_bool(
			grid.apply(BuildEdit.place_object(BeltShaper.CLAIM_CAROUSEL, Vector2i(8, 9), 0)).ok
		)
		. is_true()
	)
	assert_bool(grid.apply(BuildEdit.place_object(BeltShaper.END, Vector2i(13, 8), 1)).ok).is_true()
	var in_cells: Array[Vector2i] = [Vector2i(10, 8), Vector2i(11, 8), Vector2i(12, 8)]
	for c in in_cells:
		var plan := BeltShaper.plan_line(grid, c, c, 0)
		assert_bool(plan.result.ok).is_true()
		for res in grid.apply_batch(plan.edits):
			assert_bool(res.ok).is_true()
	in_cells.append(Vector2i(13, 8))
	for res in grid.apply_batch(BeltShaper.reshape_edits(grid, in_cells)):
		assert_bool(res.ok).is_true()

	var clock := auto_free(SimClock.new()) as SimClock
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.bind_clock(clock)
	assert_bool(flights.add_flight("GMF_IN", in_starts)).is_true()
	assert_bool(flights.add_flight("GMF_OUT", out_starts)).is_true()
	var sim := auto_free(BaggageSim.new()) as BaggageSim
	sim.bind(clock, flights, grid)
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.clock = clock
	pax.flights = flights
	pax.grid = grid
	pax.layout = TerminalLayout.new()
	pax.layout.rebuild(grid)
	var staff := auto_free(StaffSim.new()) as StaffSim
	pax.staff = staff
	staff.sim = pax
	staff.hire(RAMP)
	var fin := auto_free(Finances.new()) as Finances
	fin.clock = clock
	fin.start_new_game()
	var disp := auto_free(RampDispatch.new()) as RampDispatch
	disp.bind(clock, staff, sim, flights, fin, null)
	clock.advance(SimClock.STEP)
	assert_bool(sim.routes.has_connected_baggage_claim()).is_true()
	return {
		"grid": grid,
		"clock": clock,
		"flights": flights,
		"sim": sim,
		"staff": staff,
		"desk_id": desk_id,
		"cart_id": cart_id,
	}


func _schedule_checking_passenger(
	pw: PassengerTestWorld, at_tick: int, fid: String, variant: int
) -> void:
	while not Bag.passenger_checks_bag(pw.sim._next_id):
		pw.sim._next_id += 1
	PassengerLifecycle.add_spawn(pw.sim, at_tick, fid, variant)


func test_incremental_trickle_waits_for_all_passengers_then_delivers_once() -> void:
	var ctx := _wire_passenger_bag_world()
	var pw: PassengerTestWorld = ctx["pw"]
	var bags: BaggageSim = ctx["bags"]
	var views: BaggageViews = ctx["views"]
	var fid := PassengerTestWorld.FLIGHT
	var doors := pw.flights.doors_close_tick(fid)
	var dispatched := []
	bags.shuttle_dispatched.connect(
		func(sid: int, f: String, cid: int) -> void: dispatched.append([sid, f, cid])
	)

	# Schedule 3 checking passengers staggered across time: t=1, t=220, t=440.
	# Uses checking IDs so all 3 produce checked bags under the 60% bag share rule.
	_schedule_checking_passenger(pw, 1, fid, 0)
	_schedule_checking_passenger(pw, 220, fid, 1)
	_schedule_checking_passenger(pw, 440, fid, 0)
	assert_bool(pw.sim.has_pending_checkins(fid)).is_true()

	var shuttle: BaggageShuttle = null
	var saw_wait_with_1 := false
	var saw_wait_with_2 := false
	var saw_resume_for_2 := false
	var departed_tick := -1
	for _i in 1500:
		pw.step()
		views.draw()
		if not bags.shuttles().is_empty():
			var s := bags.shuttles()[0]
			if shuttle == null:
				shuttle = s
			else:
				assert_int(s.id).is_equal(shuttle.id)
			if s.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT:
				assert_bool(s.carrying_bags()).is_true()
				assert_vector(s.pose_at(pw.clock.tick, pw.grid).origin).is_equal_approx(
					s.origin_world, Vector3.ONE * 0.01
				)
				if s.bag_ids.size() == 1:
					saw_wait_with_1 = true
				elif s.bag_ids.size() == 2:
					saw_wait_with_2 = true
			elif (
				s.phase == BaggageShuttle.Phase.TRANSFER_OUT
				and saw_wait_with_1
				and s.bag_ids.size() == 1
			):
				saw_resume_for_2 = true
			elif s.phase == BaggageShuttle.Phase.OUTBOUND and departed_tick < 0:
				departed_tick = pw.clock.tick
				assert_int(s.bag_ids.size()).is_equal(3)
				assert_bool(pw.sim.has_pending_checkins(fid)).is_false()
		if bags.loaded_total == 3 and bags.shuttles().is_empty():
			break

	assert_bool(saw_wait_with_1).is_true()
	assert_bool(saw_resume_for_2).is_true()
	assert_bool(saw_wait_with_2).is_true()
	assert_int(departed_tick).is_greater(0)
	assert_int(departed_tick).is_less(doors - BaggageSim.LOAD_LEAD_TICKS)
	assert_int(dispatched.size()).is_equal(1)
	assert_int(bags.loaded_total).is_equal(3)
	pw.free_all()


func test_no_show_passenger_cutoff_dispatches_staged_bags_and_loads_before_doors_close() -> void:
	var ctx := _wire_passenger_bag_world()
	var pw: PassengerTestWorld = ctx["pw"]
	var bags: BaggageSim = ctx["bags"]
	var fid := PassengerTestWorld.FLIGHT
	var doors := pw.flights.doors_close_tick(fid)
	# p1 checks in immediately (checking ID); p2 is scheduled past doors_close (no-show).
	_schedule_checking_passenger(pw, 1, fid, 0)
	PassengerLifecycle.add_spawn(pw.sim, doors + 100, fid, 1)

	var cutoff := doors - BaggageSim.LOAD_LEAD_TICKS
	var saw_waiting_before_cutoff := false
	var departed_tick := -1
	while pw.clock.tick < doors:
		pw.step()
		if not bags.shuttles().is_empty():
			var s := bags.shuttles()[0]
			if pw.clock.tick < cutoff and s.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT:
				saw_waiting_before_cutoff = true
			if s.phase == BaggageShuttle.Phase.OUTBOUND and departed_tick < 0:
				departed_tick = pw.clock.tick
				assert_int(s.unload_tick).is_less(doors)

	assert_bool(saw_waiting_before_cutoff).is_true()
	assert_int(departed_tick).is_equal(cutoff)
	assert_int(bags.loaded_total).is_equal(1)
	assert_int(bags.missed_total).is_equal(0)
	pw.free_all()


func test_full_cart_dispatches_at_16_and_overflow_takes_followup_trip() -> void:
	var w := BagTestWorld.make(self, 2000)
	var desk := w.line()
	w.cart()
	var bags: Array[Bag] = []
	for i in 18:
		var b := w.sim.check_in(i + 1, BagTestWorld.FLIGHT, desk, i % 6)
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = 10 + i
		bags.append(b)
	w.step()
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var s1 := w.sim.shuttles()[0]
	var s1_id := s1.id
	while s1.phase == BaggageShuttle.Phase.TRANSFER_OUT:
		w.step()
	# Dispatched immediately upon hitting MAX_CART_BAGS (16) even well before cutoff (1800).
	assert_int(w.clock.tick).is_less(1800)
	assert_int(s1.phase).is_equal(BaggageShuttle.Phase.OUTBOUND)
	assert_int(s1.bag_ids.size()).is_equal(BaggageViews.MAX_CART_BAGS)
	w.run_to(s1.return_tick + 1)
	assert_int(w.sim.loaded_total).is_equal(16)
	# Remaining 2 overflow bags stage onto follow-up shuttle and load at cutoff.
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var s2 := w.sim.shuttles()[0]
	assert_int(s2.id).is_not_equal(s1_id)
	w.run_to(1800)
	w.run_to(s2.unload_tick)
	assert_int(w.sim.loaded_total).is_equal(18)


func test_inbound_preemption_early_dispatches_if_fits_else_returns_bags_to_room() -> void:
	# Case A: generous PUSHBACK (1260) -> early-dispatches outbound cart, then serves inbound.
	var ca := _build_shared_inbound_outbound_world(
		[0, 1, 2, 3, 150, 200, 260, 1260, 1320, 1440, 1740, 1940],
		[0, 1, 2, 3, 100, 150, 200, 2000, 2060, 2180, 2480, 2680]
	)
	var clk_a: SimClock = ca["clock"]
	var sim_a: BaggageSim = ca["sim"]
	var out_a := sim_a.check_in(1, "GMF_OUT", ca["desk_id"], 0)
	out_a.state = Bag.State.IN_ROOM
	out_a.cell = Vector2i(13, 6)
	out_a.rest_tick = clk_a.tick
	while clk_a.tick < 100:
		clk_a.advance(SimClock.STEP)
	assert_int(sim_a.shuttles().size()).is_equal(1)
	assert_int(sim_a.shuttles()[0].phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	while clk_a.tick < 150:
		clk_a.advance(SimClock.STEP)
	var in_a := Bag.new()
	in_a.id = sim_a._next_id
	sim_a._next_id += 1
	in_a.inbound = true
	in_a.flight = "GMF_IN"
	in_a.state = Bag.State.ON_PLANE
	in_a.created_tick = clk_a.tick
	in_a.wait_tick = clk_a.tick
	in_a.cutoff_tick = 1260
	sim_a._bags.append(in_a)
	sim_a._by_id[in_a.id] = in_a
	clk_a.advance(SimClock.STEP)
	assert_int(sim_a.shuttles().size()).is_equal(1)
	assert_bool(sim_a.shuttles()[0].inbound).is_false()
	assert_int(sim_a.shuttles()[0].phase).is_equal(BaggageShuttle.Phase.OUTBOUND)
	for _i in 900:
		clk_a.advance(SimClock.STEP)
		if out_a.state == Bag.State.LOADED and in_a.state == Bag.State.ON_CAROUSEL:
			break
	assert_int(out_a.state).is_equal(Bag.State.LOADED)
	assert_int(in_a.state).is_equal(Bag.State.ON_CAROUSEL)

	# Case B: tight PUSHBACK (280) -> returns bags to IN_ROOM & cancels for inbound.
	var cb := _build_shared_inbound_outbound_world(
		[0, 1, 2, 3, 150, 200, 250, 260, 280, 340, 440, 540],
		[0, 1, 2, 3, 100, 150, 200, 2000, 2060, 2180, 2480, 2680]
	)
	var clk_b: SimClock = cb["clock"]
	var sim_b: BaggageSim = cb["sim"]
	var out_b := sim_b.check_in(2, "GMF_OUT", cb["desk_id"], 1)
	out_b.state = Bag.State.IN_ROOM
	out_b.cell = Vector2i(13, 6)
	out_b.rest_tick = clk_b.tick
	while clk_b.tick < 100:
		clk_b.advance(SimClock.STEP)
	assert_int(sim_b.shuttles().size()).is_equal(1)
	assert_int(sim_b.shuttles()[0].phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	while clk_b.tick < 150:
		clk_b.advance(SimClock.STEP)
	var in_b := Bag.new()
	in_b.id = sim_b._next_id
	sim_b._next_id += 1
	in_b.inbound = true
	in_b.flight = "GMF_IN"
	in_b.state = Bag.State.ON_PLANE
	in_b.created_tick = clk_b.tick
	in_b.wait_tick = clk_b.tick
	in_b.cutoff_tick = 280
	sim_b._bags.append(in_b)
	sim_b._by_id[in_b.id] = in_b
	clk_b.advance(SimClock.STEP)
	assert_int(sim_b.shuttles().size()).is_equal(1)
	assert_bool(sim_b.shuttles()[0].inbound).is_true()
	assert_int(out_b.state).is_equal(Bag.State.IN_ROOM)
	assert_int(out_b.shuttle_id).is_equal(0)
	for _i in 600:
		clk_b.advance(SimClock.STEP)
		if in_b.state == Bag.State.ON_CAROUSEL:
			break
	assert_int(in_b.state).is_equal(Bag.State.ON_CAROUSEL)
	assert_int(sim_b.inbound_lost_total).is_equal(0)


func test_earlier_cutoff_flight_preempts_later_flight_holding_cart() -> void:
	var w := BagTestWorld.make(self, 2000)
	var desk := w.line()
	w.cart()
	(
		assert_bool(w.flights.add_flight("GMF_EARLY", PassengerTestWorld.starts_with(600, 700)))
		. is_true()
	)
	var b_late := w.sim.check_in(1, BagTestWorld.FLIGHT, desk, 0)
	b_late.state = Bag.State.IN_ROOM
	b_late.cell = BagTestWorld.END
	b_late.rest_tick = 10
	w.run_to(30)
	assert_int(w.sim.shuttles().size()).is_equal(1)
	assert_str(w.sim.shuttles()[0].flight).is_equal(BagTestWorld.FLIGHT)
	assert_int(w.sim.shuttles()[0].phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)

	# Earlier flight (doors=700, cutoff=500) gets a bag; later flight must release cart.
	var b_early := w.sim.check_in(2, "GMF_EARLY", desk, 2)
	b_early.state = Bag.State.IN_ROOM
	b_early.cell = BagTestWorld.END
	b_early.rest_tick = 31
	var preempted_early := false
	for _i in 650:
		w.step()
		if not w.sim.shuttles().is_empty() and w.sim.shuttles()[0].flight == "GMF_EARLY":
			preempted_early = true
		if b_late.state == Bag.State.LOADED and b_early.state == Bag.State.LOADED:
			break
	assert_bool(preempted_early).is_true()
	assert_int(b_early.state).is_equal(Bag.State.LOADED)
	assert_int(b_late.state).is_equal(Bag.State.LOADED)


func test_agent_constrained_preemption_evicts_latest_closing_flight() -> void:
	var w := BagTestWorld.make(self, 800)
	w.room(Rect2i(10, 6, 5, 3))
	var desk := w.desk(BagTestWorld.DESK)
	w.lay(BagTestWorld.ENTRY, BagTestWorld.END)
	w.cart(Vector2i(11, 7))
	w.cart(Vector2i(12, 7))
	w.cart(Vector2i(13, 7))
	(
		assert_bool(w.flights.add_flight("GMF_MID", PassengerTestWorld.starts_with(1000, 1200)))
		. is_true()
	)
	(
		assert_bool(w.flights.add_flight("GMF_LATE", PassengerTestWorld.starts_with(1800, 2000)))
		. is_true()
	)
	var staff := auto_free(StaffSim.new()) as StaffSim
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.clock = w.clock
	pax.flights = w.flights
	pax.grid = w.grid
	pax.layout = TerminalLayout.new()
	pax.layout.rebuild(w.grid)
	pax.staff = staff
	staff.sim = pax
	var finances := auto_free(Finances.new()) as Finances
	finances.clock = w.clock
	finances.start_new_game()
	var dispatch := auto_free(RampDispatch.new()) as RampDispatch
	dispatch.bind(w.clock, staff, w.sim, w.flights, finances, null)
	staff.hire(RAMP)
	staff.hire(RAMP)

	# Stage F1 (doors=800) and F3 (doors=2000) onto carts 1 and 2 using both Ramp Agents.
	var b1 := w.sim.check_in(1, BagTestWorld.FLIGHT, desk, 0)
	var b3 := w.sim.check_in(3, "GMF_LATE", desk, 2)
	for b in [b1, b3]:
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = 10
	w.run_to(30)
	assert_int(w.sim.shuttles().size()).is_equal(2)
	var s1_id := 0
	var s3_id := 0
	for s in w.sim.shuttles():
		assert_int(s.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
		if s.flight == BagTestWorld.FLIGHT:
			s1_id = s.id
		elif s.flight == "GMF_LATE":
			s3_id = s.id
	assert_int(s1_id).is_greater(0)
	assert_int(s3_id).is_greater(0)

	# F2 (doors=1200, cutoff=1000) arrives on 3rd cart while both agents are busy:
	# preemption must evict F3 (doors=2000), leaving F1 (doors=800) untouched in WAIT_BAGS_OUT!
	var b2 := w.sim.check_in(2, "GMF_MID", desk, 4)
	b2.state = Bag.State.IN_ROOM
	b2.cell = BagTestWorld.END
	b2.rest_tick = 31
	var preempted_late := false
	var saw_mid_shuttle := false
	for _i in 1200:
		w.step()
		if w.clock.tick < 600:
			var s1 := w.sim.get_shuttle(s1_id)
			if s1 != null:
				assert_int(s1.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
		if (
			w.sim.get_shuttle(s3_id) == null
			or w.sim.get_shuttle(s3_id).phase == BaggageShuttle.Phase.OUTBOUND
		):
			preempted_late = true
		for s in w.sim.shuttles():
			if s.flight == "GMF_MID":
				saw_mid_shuttle = true
		if b1.state == Bag.State.LOADED and b2.state == Bag.State.LOADED:
			break
	assert_bool(preempted_late).is_true()
	assert_bool(saw_mid_shuttle).is_true()
	assert_int(b1.state).is_equal(Bag.State.LOADED)
	assert_int(b2.state).is_equal(Bag.State.LOADED)


func test_wait_bags_out_snapshot_round_trip_and_validation() -> void:
	var ctrl := BagTestWorld.make(self, 800)
	var desk := ctrl.line()
	ctrl.cart()
	var b1 := ctrl.sim.check_in(1, BagTestWorld.FLIGHT, desk, 1)
	ctrl.run_to(BagTestWorld.ARRIVAL + 10)
	assert_int(ctrl.sim.shuttles().size()).is_equal(1)
	assert_int(ctrl.sim.shuttles()[0].phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	assert_array(ctrl.sim.shuttles()[0].bag_ids).is_equal([b1.id])

	var snap: Dictionary = JSON.parse_string(JSON.stringify(ctrl.sim.to_snapshot()))
	assert_int(int(snap["save_version"])).is_equal(BaggageSnapshot.SAVE_VERSION)

	# Malformed WAIT_BAGS_OUT snapshots must be refused.
	var empty_bags := snap.duplicate(true)
	empty_bags["shuttles"][0]["bag_ids"] = []
	for entry: Dictionary in empty_bags["bags"]:
		entry["shuttle_id"] = 0
	assert_bool(BaggageSnapshot.load(empty_bags).has("error")).is_true()

	var with_carried := snap.duplicate(true)
	with_carried["shuttles"][0]["carried_bag_ids"] = [b1.id]
	with_carried["shuttles"][0]["bag_ids"] = []
	assert_bool(BaggageSnapshot.load(with_carried).has("error")).is_true()

	var past_start := snap.duplicate(true)
	past_start["shuttles"][0]["start_tick"] = int(snap["tick"])
	assert_bool(BaggageSnapshot.load(past_start).has("error")).is_true()

	var twin := BagTestWorld.make(self, 800)
	twin.line()
	twin.cart()
	twin.run_to(ctrl.clock.tick)
	assert_bool(twin.sim.from_snapshot(snap)).is_true()
	assert_str(twin.signature()).is_equal(ctrl.signature())

	# Trickle a second bag in both worlds: verify mid-resumed TRANSFER_OUT snapshot round-trip.
	var b2_ctrl := ctrl.sim.check_in(2, BagTestWorld.FLIGHT, desk, 3)
	var b2_twin := twin.sim.check_in(2, BagTestWorld.FLIGHT, desk, 3)
	assert_int(b2_ctrl.id).is_equal(b2_twin.id)
	var saw_resumed_snap := false
	var twin2 := BagTestWorld.make(self, 800)
	twin2.line()
	twin2.cart()
	while ctrl.clock.tick < 800:
		ctrl.step()
		twin.step()
		if saw_resumed_snap:
			twin2.step()
			assert_str(twin2.signature()).is_equal(ctrl.signature())
		assert_str(twin.signature()).is_equal(ctrl.signature())
		if (
			not saw_resumed_snap
			and not ctrl.sim.shuttles().is_empty()
			and ctrl.sim.shuttles()[0].phase == BaggageShuttle.Phase.TRANSFER_OUT
			and ctrl.sim.shuttles()[0].bag_ids.size() == 1
		):
			var mid_snap: Dictionary = JSON.parse_string(JSON.stringify(ctrl.sim.to_snapshot()))
			twin2.run_to(ctrl.clock.tick)
			assert_bool(twin2.sim.from_snapshot(mid_snap)).is_true()
			assert_str(twin2.signature()).is_equal(ctrl.signature())
			saw_resumed_snap = true
	assert_bool(saw_resumed_snap).is_true()
	assert_int(ctrl.sim.loaded_total).is_equal(2)
	assert_int(twin.sim.loaded_total).is_equal(2)
	assert_int(twin2.sim.loaded_total).is_equal(2)


func test_has_pending_checkins_ignores_non_checking_passengers_so_cart_dispatches() -> void:
	var ctx := _wire_passenger_bag_world()
	var pw: PassengerTestWorld = ctx["pw"]
	var bags: BaggageSim = ctx["bags"]
	var fid := PassengerTestWorld.FLIGHT
	var doors := pw.flights.doors_close_tick(fid)

	# First spawn a non-checking passenger (id=1) who has not finished check-in yet,
	# plus one checking passenger (id=2).
	var non_chk_id := pw.sim.spawn_now(fid, 0)
	assert_bool(Bag.passenger_checks_bag(non_chk_id)).is_false()
	var chk_id := pw.sim.spawn_now(fid, 1)
	assert_bool(Bag.passenger_checks_bag(chk_id)).is_true()
	# Keep non-checking passenger stuck in CHECKIN_QUEUE to prove cart does not wait.
	pw.passenger(non_chk_id).stage = Passenger.Stage.CHECKIN_QUEUE
	pw.passenger(non_chk_id).clear_path()

	var departed_tick := -1
	for _i in 600:
		pw.step()
		if (
			not bags.shuttles().is_empty()
			and bags.shuttles()[0].phase == BaggageShuttle.Phase.OUTBOUND
		):
			departed_tick = pw.clock.tick
			break

	assert_bool(pw.sim.has_pending_checkins(fid)).is_false()
	assert_int(departed_tick).is_greater(0)
	assert_int(departed_tick).is_less(doors - BaggageSim.LOAD_LEAD_TICKS)
	assert_int(bags.bags().size()).is_equal(1)
	pw.free_all()


func _wire_bag_world_with_ramp(doors := 600, with_chars := false, place_cart := true) -> Dictionary:
	var w := BagTestWorld.make(self, doors)
	var desk := w.line()
	var cart_id := w.cart() if place_cart else 0
	var staff := auto_free(StaffSim.new()) as StaffSim
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.clock = w.clock
	pax.flights = w.flights
	pax.grid = w.grid
	pax.layout = TerminalLayout.new()
	pax.layout.rebuild(w.grid)
	pax.staff = staff
	staff.sim = pax
	var finances := auto_free(Finances.new()) as Finances
	finances.clock = w.clock
	finances.start_new_game()
	var dispatch := auto_free(RampDispatch.new()) as RampDispatch
	dispatch.bind(w.clock, staff, w.sim, w.flights, finances, null)
	var chars: StaffCharacters = null
	if with_chars:
		chars = auto_free(StaffCharacters.new()) as StaffCharacters
		chars.clock = w.clock
		chars.staff = staff
		chars.baggage = w.sim
		chars.flights = w.flights
		add_child(chars)
	return {
		"world": w,
		"desk": desk,
		"cart_id": cart_id,
		"staff": staff,
		"dispatch": dispatch,
		"chars": chars,
	}


func test_tight_deadline_never_teleports_uncarried_in_room_bags_onto_cart() -> void:
	# Case A: less than entry + 1 carry step left -> no shuttle starts, zero bags teleport.
	var ca := _wire_bag_world_with_ramp(600, false, false)
	var wa: BagTestWorld = ca["world"]
	(ca["staff"] as StaffSim).hire(RAMP)
	var probe_cart := wa.cart()
	var stand := wa.flights.flight_stand(BagTestWorld.FLIGHT)
	var plan := wa.sim._shuttle_plan(probe_cart, BagTestWorld.FLIGHT, stand)
	wa.grid.apply(BuildEdit.remove_object(probe_cart))
	wa.step()
	var travel := int(plan["travel"])
	var deadline := 600 - travel - BaggageShuttle.UNLOAD_TICKS - 1
	var too_late_tick := deadline - 4
	for i in 2:
		var b := wa.sim.check_in(i + 1, BagTestWorld.FLIGHT, ca["desk"], i)
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = wa.clock.tick
		b.cutoff_tick = too_late_tick
	wa.run_to(too_late_tick - 1)
	wa.cart()
	wa.run_to(too_late_tick)
	assert_array(wa.sim.shuttles()).is_empty()
	wa.run_to(600)
	assert_int(wa.sim.loaded_total).is_equal(0)
	assert_int(wa.sim.missed_total).is_equal(2)

	# Case B: time for entry + 1 carry batch (2 bags), not 2 batches (4 bags):
	# only physically carried bags load onto the cart; remaining 2 stay IN_ROOM and miss LATE.
	var cb := _wire_bag_world_with_ramp(600, false, false)
	var wb: BagTestWorld = cb["world"]
	(cb["staff"] as StaffSim).hire(RAMP)
	var one_batch_ticks := BaggageShuttle.ENTRY_TICKS + BaggageShuttle.TRANSFER_LEG_TICKS + 2
	var one_batch_tick := deadline - one_batch_ticks
	var four_bags: Array[Bag] = []
	for i in 4:
		var b := wb.sim.check_in(i + 1, BagTestWorld.FLIGHT, cb["desk"], i)
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = 10 + i
		b.cutoff_tick = one_batch_tick
		four_bags.append(b)
	wb.run_to(one_batch_tick - 1)
	wb.cart()
	wb.step()
	assert_int(wb.sim.shuttles().size()).is_equal(1)
	var shuttle := wb.sim.shuttles()[0]
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	while shuttle.phase != BaggageShuttle.Phase.OUTBOUND and wb.clock.tick < 600:
		wb.step()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.OUTBOUND)
	assert_array(shuttle.bag_ids).is_equal([four_bags[0].id, four_bags[1].id])
	assert_array(shuttle.carried_bag_ids).is_empty()
	assert_array(shuttle.pending_bag_ids).is_empty()
	assert_int(four_bags[2].state).is_equal(Bag.State.IN_ROOM)
	assert_int(four_bags[2].shuttle_id).is_equal(0)
	assert_int(four_bags[3].state).is_equal(Bag.State.IN_ROOM)
	assert_int(four_bags[3].shuttle_id).is_equal(0)
	wb.run_to(600)
	assert_int(wb.sim.loaded_total).is_equal(2)
	assert_int(wb.sim.missed_total).is_equal(2)


func test_wait_bags_out_staged_agent_resumes_hand_carry_without_apron_walk() -> void:
	var ctx := _wire_bag_world_with_ramp(2000, true)
	var w: BagTestWorld = ctx["world"]
	var staff: StaffSim = ctx["staff"]
	var chars: StaffCharacters = ctx["chars"]
	var ramp_id := staff.hire(RAMP)
	var b1 := w.sim.check_in(1, BagTestWorld.FLIGHT, ctx["desk"], 0)
	w.run_to(BagTestWorld.ARRIVAL - 1)
	chars.sync(true)
	chars.draw()
	var ramp_node := chars.node_for(ramp_id)
	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(w.grid, BagTestWorld.ROOM)
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	var far_apron := bay_out + Vector3(20.0, 0.0, 0.0)
	chars._cur[ramp_id] = far_apron
	chars._prev[ramp_id] = far_apron
	ramp_node.position = far_apron

	w.step()
	chars.draw()
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	assert_int(shuttle.transfer_start_tick - shuttle.load_start_tick).is_greater_equal(120)

	while shuttle.phase != BaggageShuttle.Phase.WAIT_BAGS_OUT and w.clock.tick < 500:
		w.step()
		chars.draw()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	(
		assert_bool(w.grid.is_indoor(w.grid.world_to_cell(chars.tick_position(ramp_id, true))))
		. is_true()
	)

	# A second bag arrives in IN_ROOM while the agent is already staged in the Bag Room:
	# loading resumes directly into TRANSFER_OUT without any apron walk delay.
	var b2 := w.sim.check_in(2, BagTestWorld.FLIGHT, ctx["desk"], 2)
	b2.state = Bag.State.IN_ROOM
	b2.cell = BagTestWorld.END
	b2.rest_tick = w.clock.tick
	w.step()
	chars.draw()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TRANSFER_OUT)
	assert_int(shuttle.load_step_ticks).is_equal(BaggageShuttle.TRANSFER_LEG_TICKS)
	var saw_carried := false
	for _i in 20:
		w.step()
		chars.draw()
		if shuttle.carried_bag_ids.has(b2.id):
			saw_carried = true
		if shuttle.phase == BaggageShuttle.Phase.WAIT_BAGS_OUT:
			break
	assert_bool(saw_carried).is_true()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	assert_array(shuttle.bag_ids).is_equal([b1.id, b2.id])


func test_next_load_tick_at_deadline_never_teleports_fresh_pending_batch() -> void:
	var ctx := _wire_bag_world_with_ramp(600, false, false)
	var w: BagTestWorld = ctx["world"]
	var staff: StaffSim = ctx["staff"]
	staff.hire(RAMP)
	var cart_id := w.cart()
	var stand := w.flights.flight_stand(BagTestWorld.FLIGHT)
	var plan := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	assert_bool(bool(plan["ok"])).is_true()
	var travel := int(plan["travel"])
	var doors_close := w.flights.doors_close_tick(BagTestWorld.FLIGHT)
	var deadline := doors_close - travel - BaggageShuttle.UNLOAD_TICKS - 1
	# Start with exact time for ENTRY + 1 batch; b2, b3 remain pending at next_load_tick.
	var exact_start := (
		deadline - (BaggageShuttle.ENTRY_TICKS + 2 * BaggageShuttle.TRANSFER_LEG_TICKS)
	)
	var bags: Array[Bag] = []
	for i in 4:
		var b := w.sim.check_in(i + 1, BagTestWorld.FLIGHT, ctx["desk"], i)
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = 10 + i
		b.cutoff_tick = exact_start
		bags.append(b)
	w.grid.apply(BuildEdit.remove_object(cart_id))
	w.run_to(exact_start - 1)
	w.cart()
	w.step()
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	w.run_to(deadline - 1)
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TRANSFER_OUT)
	assert_array(shuttle.bag_ids).is_equal([bags[0].id, bags[1].id])
	assert_array(shuttle.carried_bag_ids).is_empty()
	assert_array(shuttle.pending_bag_ids).is_equal([bags[2].id, bags[3].id])
	assert_int(shuttle.next_load_tick).is_equal(deadline)

	# On tick == next_load_tick == deadline with carried_bag_ids == [], never pick up bags[2..3].
	w.step()
	assert_int(w.clock.tick).is_equal(deadline)
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.OUTBOUND)
	assert_array(shuttle.bag_ids).is_equal([bags[0].id, bags[1].id])
	assert_array(shuttle.carried_bag_ids).is_empty()
	assert_array(shuttle.pending_bag_ids).is_empty()
	assert_int(bags[2].state).is_equal(Bag.State.IN_ROOM)
	assert_int(bags[2].shuttle_id).is_equal(0)
	assert_int(bags[3].state).is_equal(Bag.State.IN_ROOM)
	assert_int(bags[3].shuttle_id).is_equal(0)
	w.run_to(600)
	assert_int(w.sim.loaded_total).is_equal(2)
	assert_int(w.sim.missed_total).is_equal(2)


func test_distant_replacement_in_transfer_out_waits_for_apron_walk_before_carrying() -> void:
	var ctx := _wire_bag_world_with_ramp(2000, true)
	var w: BagTestWorld = ctx["world"]
	var staff: StaffSim = ctx["staff"]
	var chars: StaffCharacters = ctx["chars"]
	var near_id := staff.hire(RAMP)
	var far_id := staff.hire(RAMP)
	w.run_to(BagTestWorld.ARRIVAL - 1)
	chars.sync(true)
	chars.draw()
	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(w.grid, BagTestWorld.ROOM)
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	var room_center := w.grid.cell_to_world(BagTestWorld.END)
	var far_apron := bay_out + Vector3(24.0, 0.0, 0.0)
	chars._cur[near_id] = room_center
	chars._prev[near_id] = room_center
	chars.node_for(near_id).position = room_center
	chars._cur[far_id] = far_apron
	chars._prev[far_id] = far_apron
	chars.node_for(far_id).position = far_apron

	var b0 := w.sim.check_in(1, BagTestWorld.FLIGHT, ctx["desk"], 0)
	var b1 := w.sim.check_in(2, BagTestWorld.FLIGHT, ctx["desk"], 1)
	var b2 := w.sim.check_in(3, BagTestWorld.FLIGHT, ctx["desk"], 2)
	for b in [b0, b1, b2]:
		b.state = Bag.State.IN_ROOM
		b.cell = BagTestWorld.END
		b.rest_tick = w.clock.tick

	w.step()
	chars.draw()
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	assert_int(shuttle.driver_staff_id).is_equal(near_id)
	while shuttle.phase != BaggageShuttle.Phase.TRANSFER_OUT and w.clock.tick < 300:
		w.step()
		chars.draw()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TRANSFER_OUT)
	assert_array(shuttle.carried_bag_ids).is_equal([b0.id, b1.id])
	assert_array(shuttle.bag_ids).is_empty()

	# Near driver goes off-shift while holding carried_bag_ids; far replacement is 24m across apron.
	staff.get_member(near_id).state = StaffMember.State.OFF_SHIFT
	w.step()
	chars.draw()
	assert_int(shuttle.driver_staff_id).is_equal(far_id)
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	assert_array(shuttle.carried_bag_ids).is_empty()
	assert_array(shuttle.bag_ids).is_empty()
	assert_array(shuttle.pending_bag_ids).is_equal([b0.id, b1.id, b2.id])
	assert_int(b0.state).is_equal(Bag.State.IN_ROOM)
	assert_int(b0.shuttle_id).is_equal(0)
	assert_int(b1.state).is_equal(Bag.State.IN_ROOM)
	assert_int(b1.shuttle_id).is_equal(0)
	assert_int(shuttle.transfer_start_tick - shuttle.load_start_tick).is_greater_equal(150)

	# While far replacement walks across apron, zero bags move to cart.
	while w.clock.tick < shuttle.transfer_start_tick - 1:
		assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
		assert_array(shuttle.bag_ids).is_empty()
		assert_array(shuttle.carried_bag_ids).is_empty()
		w.step()
		chars.draw()

	w.step()
	chars.draw()
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TRANSFER_OUT)
	assert_array(shuttle.carried_bag_ids).is_equal([b0.id, b1.id])
	while shuttle.phase != BaggageShuttle.Phase.WAIT_BAGS_OUT and w.clock.tick < 600:
		w.step()
		chars.draw()
	assert_array(shuttle.bag_ids).is_equal([b0.id, b1.id, b2.id])


func test_driverless_wait_bags_out_shuttle_never_departs_outbound() -> void:
	var ctx := _wire_bag_world_with_ramp(600)
	var w: BagTestWorld = ctx["world"]
	var staff: StaffSim = ctx["staff"]
	var ramp_id := staff.hire(RAMP)
	var b0 := w.sim.check_in(1, BagTestWorld.FLIGHT, ctx["desk"], 0)
	b0.state = Bag.State.IN_ROOM
	b0.cell = BagTestWorld.END
	b0.rest_tick = 5
	for _i in 40:
		w.step()
		if (
			not w.sim.shuttles().is_empty()
			and w.sim.shuttles()[0].phase == BaggageShuttle.Phase.WAIT_BAGS_OUT
		):
			break
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)
	assert_array(shuttle.bag_ids).is_equal([b0.id])

	# Sole Ramp Agent goes off-shift while cart is in WAIT_BAGS_OUT.
	staff.get_member(ramp_id).state = StaffMember.State.OFF_SHIFT
	var stand := w.flights.flight_stand(BagTestWorld.FLIGHT)
	var plan := w.sim._shuttle_plan(ctx["cart_id"], BagTestWorld.FLIGHT, stand)
	var deadline := 600 - int(plan["travel"]) - BaggageShuttle.UNLOAD_TICKS - 1
	while w.clock.tick < deadline - 1:
		w.step()
		assert_int(shuttle.driver_staff_id).is_equal(0)
		assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.WAIT_BAGS_OUT)

	# Reaching deadline without a driver cancels cleanly instead of launching driverless OUTBOUND.
	w.step()
	assert_int(w.clock.tick).is_equal(deadline)
	assert_array(w.sim.shuttles()).is_empty()
	assert_int(b0.state).is_equal(Bag.State.IN_ROOM)
	assert_int(b0.shuttle_id).is_equal(0)
	w.run_to(600)
	assert_int(w.sim.loaded_total).is_equal(0)


func test_to_bag_room_with_distant_driver_cancels_at_deadline() -> void:
	var ctx := _wire_bag_world_with_ramp(600, true, false)
	var w: BagTestWorld = ctx["world"]
	var staff: StaffSim = ctx["staff"]
	var chars: StaffCharacters = ctx["chars"]
	var near_id := staff.hire(RAMP)
	var far_id := staff.hire(RAMP)
	var cart_id := w.cart()
	var stand := w.flights.flight_stand(BagTestWorld.FLIGHT)
	var plan := w.sim._shuttle_plan(cart_id, BagTestWorld.FLIGHT, stand)
	w.grid.apply(BuildEdit.remove_object(cart_id))
	var deadline := 600 - int(plan["travel"]) - BaggageShuttle.UNLOAD_TICKS - 1
	var dispatch_tick := deadline - 40
	w.run_to(dispatch_tick - 1)
	chars.sync(true)
	chars.draw()
	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(w.grid, BagTestWorld.ROOM)
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	var room_center := w.grid.cell_to_world(BagTestWorld.END)
	var far_apron := bay_out + Vector3(32.0, 0.0, 0.0)
	chars._cur[near_id] = room_center
	chars._prev[near_id] = room_center
	chars.node_for(near_id).position = room_center
	chars._cur[far_id] = far_apron
	chars._prev[far_id] = far_apron
	chars.node_for(far_id).position = far_apron

	var bag := w.sim.check_in(1, BagTestWorld.FLIGHT, ctx["desk"], 0)
	bag.state = Bag.State.IN_ROOM
	bag.cell = BagTestWorld.END
	bag.rest_tick = dispatch_tick
	bag.cutoff_tick = dispatch_tick
	w.cart()
	w.step()
	chars.draw()
	assert_int(w.sim.shuttles().size()).is_equal(1)
	var shuttle := w.sim.shuttles()[0]
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	assert_int(shuttle.driver_staff_id).is_equal(near_id)

	# Switch to the distant driver mid-TO_BAG_ROOM so transfer_start_tick shifts past deadline.
	staff.get_member(near_id).state = StaffMember.State.OFF_SHIFT
	w.step()
	chars.draw()
	assert_int(shuttle.driver_staff_id).is_equal(far_id)
	assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)
	assert_int(shuttle.transfer_start_tick).is_greater(deadline)

	while w.clock.tick < deadline - 1:
		w.step()
		chars.draw()
		assert_int(shuttle.phase).is_equal(BaggageShuttle.Phase.TO_BAG_ROOM)

	w.step()
	assert_int(w.clock.tick).is_equal(deadline)
	assert_array(w.sim.shuttles()).is_empty()
	assert_int(bag.state).is_equal(Bag.State.IN_ROOM)
	assert_int(bag.shuttle_id).is_equal(0)
	w.run_to(600)
	assert_int(w.sim.loaded_total).is_equal(0)
	assert_int(w.sim.missed_total).is_equal(1)


func test_charter_outbound_loads_with_concurrent_inbound_and_distant_ramp_agent() -> void:
	# Charter boarding (380 ticks): AT_STAND=100, DEBOARDING=120, BOARDING=180,
	# DOORS_CLOSED=560 (cutoff=360), PUSHBACK=620. Concurrent inbound flight has
	# AT_STAND=100, PUSHBACK=760 and ON_PLANE bags. Sole Ramp Agent is >10 m away
	# (entry_ticks >= 70 > 40 avail at cutoff), so charter MUST stage early.
	var ctx := _build_shared_inbound_outbound_world(
		[0, 1, 2, 3, 100, 120, 220, 700, 760, 880, 1180, 1380],
		[0, 1, 2, 3, 100, 120, 180, 560, 620, 740, 1040, 1240]
	)
	var grid: BuildGrid = ctx["grid"]
	var clk: SimClock = ctx["clock"]
	var flights: FlightSim = ctx["flights"]
	var sim: BaggageSim = ctx["sim"]
	var staff: StaffSim = ctx["staff"]
	var chars := auto_free(StaffCharacters.new()) as StaffCharacters
	chars.clock = clk
	chars.staff = staff
	chars.baggage = sim
	chars.flights = flights
	add_child(chars)

	var ramp_id := staff.member_ids()[0]
	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(grid, Rect2i(13, 4, 4, 5))
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	var far_apron := bay_out + Vector3(-12.0, 0.0, 0.0)

	while clk.tick < 100:
		clk.advance(SimClock.STEP)
	chars.sync(true)
	chars.draw()
	var ramp_node := chars.node_for(ramp_id)
	chars._cur[ramp_id] = far_apron
	chars._prev[ramp_id] = far_apron
	if ramp_node != null:
		ramp_node.position = far_apron

	var in_bags: Array[Bag] = []
	for i in 3:
		var in_bag := Bag.new()
		in_bag.id = sim._next_id
		sim._next_id += 1
		in_bag.inbound = true
		in_bag.flight = "GMF_IN"
		in_bag.state = Bag.State.ON_PLANE
		in_bag.created_tick = clk.tick
		in_bag.wait_tick = clk.tick
		in_bag.cutoff_tick = 760
		sim._bags.append(in_bag)
		sim._by_id[in_bag.id] = in_bag
		in_bags.append(in_bag)

	var out_bags: Array[Bag] = []
	for i in 3:
		var ob := sim.check_in(i + 1, "GMF_OUT", ctx["desk_id"], i)
		ob.state = Bag.State.IN_ROOM
		ob.cell = Vector2i(13, 6)
		ob.rest_tick = clk.tick
		out_bags.append(ob)

	# Verify inbound reservation never blocks urgent outbound charter early staging.
	assert_bool(BaggageInbound.reserves_cart_for_inbound(sim, ctx["cart_id"], 560)).is_false()

	while clk.tick < 1100:
		clk.advance(SimClock.STEP)
		chars.draw()
		var all_inbound_on_carousel := true
		for ib in in_bags:
			if ib.state != Bag.State.ON_CAROUSEL:
				all_inbound_on_carousel = false
				break
		if sim.loaded_total == 3 and all_inbound_on_carousel:
			break

	assert_int(sim.loaded_total).is_equal(3)
	assert_int(sim.missed_total).is_equal(0)
	for ob in out_bags:
		assert_int(ob.state).is_equal(Bag.State.LOADED)
	for ib in in_bags:
		assert_int(ib.state).is_equal(Bag.State.ON_CAROUSEL)


func test_charter_run2a_own_inbound_and_belt_bags_with_25m_ramp_agent_loads_all_outbound() -> void:
	# Exact Run 2A Charter failure reproduction:
	# 1-cart shared Bag Room, 380-tick Charter (AT_STAND=100, DEBOARDING=120, BOARDING=180,
	# DOORS_CLOSED=560, cutoff=360, PUSHBACK=620) with its OWN inbound ON_PLANE bags spawned
	# at AT_STAND, outbound bags checked in onto the belt, and a Ramp Agent 25 m away on apron.
	var ctx := _build_shared_inbound_outbound_world(
		[0, 1, 2, 3, 100, 120, 220, 1200, 1260, 1380, 1680, 1880],
		[0, 1, 2, 3, 100, 120, 180, 560, 620, 740, 1040, 1240]
	)
	var grid: BuildGrid = ctx["grid"]
	var clk: SimClock = ctx["clock"]
	var flights: FlightSim = ctx["flights"]
	var sim: BaggageSim = ctx["sim"]
	var staff: StaffSim = ctx["staff"]
	var chars := auto_free(StaffCharacters.new()) as StaffCharacters
	chars.clock = clk
	chars.staff = staff
	chars.baggage = sim
	chars.flights = flights
	add_child(chars)

	var ramp_id := staff.member_ids()[0]
	var bay_doors := BaggageShuttle.valid_bay_doors_in_room(grid, Rect2i(13, 4, 4, 5))
	var bay_out: Vector3 = bay_doors[0]["outside_clear"]
	var far_apron := bay_out + Vector3(-25.0, 0.0, 0.0)

	while clk.tick < 60:
		clk.advance(SimClock.STEP)
	chars.sync(true)
	chars.draw()
	var ramp_node := chars.node_for(ramp_id)
	chars._cur[ramp_id] = far_apron
	chars._prev[ramp_id] = far_apron
	if ramp_node != null:
		ramp_node.position = far_apron

	# Outbound bags checked in at desk BEFORE AT_STAND and still riding belt at AT_STAND=100.
	var out_bags: Array[Bag] = []
	for i in 4:
		var ob := sim.check_in(i + 1, "GMF_OUT", ctx["desk_id"], i)
		assert_object(ob).is_not_null()
		out_bags.append(ob)

	while clk.tick < 100:
		clk.advance(SimClock.STEP)
		chars.draw()

	# Charter's OWN inbound ON_PLANE bags spawn at AT_STAND (tick=100).
	var in_bags: Array[Bag] = []
	for i in 3:
		var ib := Bag.new()
		ib.id = sim._next_id
		sim._next_id += 1
		ib.inbound = true
		ib.flight = "GMF_OUT"
		ib.state = Bag.State.ON_PLANE
		ib.created_tick = clk.tick
		ib.wait_tick = clk.tick
		ib.cutoff_tick = 620
		sim._bags.append(ib)
		sim._by_id[ib.id] = ib
		in_bags.append(ib)

	while clk.tick < 700:
		clk.advance(SimClock.STEP)
		chars.draw()
		if sim.loaded_total == out_bags.size() and sim.shuttles().is_empty():
			break

	assert_int(sim.loaded_total).is_equal(out_bags.size())
	assert_int(sim.missed_total).is_equal(0)
	assert_int(sim.inbound_lost_total).is_equal(in_bags.size())
	for ob in out_bags:
		assert_int(ob.state).is_equal(Bag.State.LOADED)
	for ib in in_bags:
		assert_int(ib.state).is_equal(Bag.State.MISSED)
		assert_int(ib.cause).is_equal(Bag.Cause.LATE)
