class_name TestBaggageContractGate
extends GdUnitTestSuite
## Medium and Large airline contracts require full working baggage service
## (connected outbound Bag Room + Bay Door + Cart, connected inbound Baggage
## Claim carousel, and >= 1 hired Ramp Agent), while Small contracts stay
## carry-on-only (decision baggage-required-for-medium-and-large-airline-contracts).

var _port: SubViewport


func after_test() -> void:
	if _port != null:
		_port.free()
		_port = null


func _make_world() -> Dictionary:
	var clock := auto_free(SimClock.new()) as SimClock
	clock.seed_rng(42)
	var flights := auto_free(FlightSim.new()) as FlightSim
	flights.bind_clock(clock)
	flights.open_airport()
	flights.runway.size = PlaneClasses.LARGE
	var grid := PassengerTestWorld.floored(Vector2i(20, 18))
	for x in 20:
		grid.apply(BuildEdit.remove_floor(Vector2i(x, 0)))
		grid.apply(BuildEdit.remove_floor(Vector2i(x, 17)))
	for y in 18:
		grid.apply(BuildEdit.remove_floor(Vector2i(0, y)))
		grid.apply(BuildEdit.remove_floor(Vector2i(19, y)))
	var pax := auto_free(PassengerSim.new()) as PassengerSim
	pax.bind(clock, flights, grid)
	var staff := auto_free(StaffSim.new()) as StaffSim
	staff.bind(pax)
	pax.staff = staff
	var bags := auto_free(BaggageSim.new()) as BaggageSim
	bags.bind(clock, flights, grid, pax)
	var desk := auto_free(OfferDesk.new()) as OfferDesk
	desk.clock = clock
	desk.flights = flights
	desk.baggage = bags
	desk.staff = staff
	desk.runway = flights.runway
	return {
		"clock": clock,
		"flights": flights,
		"grid": grid,
		"pax": pax,
		"staff": staff,
		"bags": bags,
		"desk": desk,
	}


func _build_outbound_bag_room(
	grid: BuildGrid, with_bay_door := true, with_cart := true, with_belt := true
) -> Dictionary:
	var room_rect := Rect2i(11, 2, 4, 4)
	# Clear northern apron outside y=2 so bay door apron is open.
	for y in range(0, 2):
		for x in range(11, 15):
			if grid.floor_at(Vector2i(x, y)) != BuildGrid.FLOOR_NONE:
				grid.apply(BuildEdit.remove_floor(Vector2i(x, y)))
	var room_res := grid.apply(BuildEdit.place_room(room_rect, BeltShaper.BAG_ROOM))
	assert_bool(room_res.ok).is_true()
	var bay_id := 0
	if with_bay_door:
		var bay_edit := BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(13, 2), 0)
		for edit: BuildEdit in DoorPlacement.edits_for(grid, bay_edit):
			var r := grid.apply(edit)
			assert_bool(r.ok).is_true()
			if r.object_id > 0:
				bay_id = r.object_id
	var end_id := PassengerTestWorld.place(grid, BeltShaper.END, Vector2i(11, 3), 0)
	assert_int(end_id).is_greater(0)
	var cart_id := 0
	if with_cart:
		cart_id = PassengerTestWorld.place(grid, BaggageSim.CART_DEF, Vector2i(12, 4), 0)
		assert_int(cart_id).is_greater(0)
	var desk_id := PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(2, 4), 0)
	assert_int(desk_id).is_greater(0)
	var cells: Array[Vector2i] = []
	for port in BuildCatalog.belt_ports(&"checkin_desk", Vector2i(2, 4), 0):
		cells.append(port["cell"] + port["side"])
	grid.apply_batch(BeltShaper.reshape_edits(grid, cells))
	if with_belt:
		var plan := BeltShaper.plan_line(grid, Vector2i(3, 3), Vector2i(11, 3), 0)
		assert_bool(plan.result.ok).is_true()
		for r in grid.apply_batch(plan.edits):
			assert_bool(r.ok).is_true()
	return {
		"room_id": room_res.room_id,
		"bay_id": bay_id,
		"end_id": end_id,
		"cart_id": cart_id,
		"desk_id": desk_id,
	}


func _build_inbound_claim(grid: BuildGrid) -> Dictionary:
	var bag_rect := Rect2i(11, 8, 5, 4)
	var bag_res := grid.apply(BuildEdit.place_room(bag_rect, BeltShaper.BAG_ROOM))
	assert_bool(bag_res.ok).is_true()
	# Place east bay door on x=15 with open apron to the east.
	for y in range(8, 12):
		for x in range(16, 20):
			if grid.floor_at(Vector2i(x, y)) != BuildGrid.FLOOR_NONE:
				grid.apply(BuildEdit.remove_floor(Vector2i(x, y)))
	for edit: BuildEdit in DoorPlacement.edits_for(
		grid, BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(15, 9), 1)
	):
		assert_bool(grid.apply(edit).ok).is_true()
	var end_id := PassengerTestWorld.place(grid, BeltShaper.END, Vector2i(11, 8), 1)
	assert_int(end_id).is_greater(0)

	var claim_rect := Rect2i(2, 8, 6, 4)
	var claim_res := grid.apply(BuildEdit.place_room(claim_rect, BeltShaper.BAGGAGE_CLAIM))
	assert_bool(claim_res.ok).is_true()
	var carousel_res := grid.apply(
		BuildEdit.place_object(BeltShaper.CLAIM_CAROUSEL, Vector2i(3, 9), 0)
	)
	assert_bool(carousel_res.ok).is_true()
	# Belt from carousel inlet (5, 8) across to bag room end (11, 8).
	var plan := BeltShaper.plan_line(grid, Vector2i(5, 8), Vector2i(11, 8), 0)
	assert_bool(plan.result.ok).is_true()
	for r in grid.apply_batch(plan.edits):
		assert_bool(r.ok).is_true()
	var reshape := BeltShaper.reshape_edits(grid, [Vector2i(5, 8), Vector2i(11, 8)])
	for r in grid.apply_batch(reshape):
		assert_bool(r.ok).is_true()
	assert_bool(RoomRules.status(grid, bag_res.room_id).ok).is_true()
	assert_bool(RoomRules.status(grid, claim_res.room_id).ok).is_true()
	return {"bag_room_id": bag_res.room_id, "claim_room_id": claim_res.room_id}


func _offer_records() -> Array[Dictionary]:
	var small := TestOfferBoard.record("O0N1", 0, 720)
	var medium := TestOfferBoard.record("O0N2", 0, 900)
	medium["plane_size"] = PlaneClasses.MEDIUM
	medium["booked_passengers"] = 24
	medium["fee_per_passenger"] = 25
	var large := TestOfferBoard.record("O0N3", 0, 1200)
	large["airline"] = OfferBoard.TIER_AIRLINES[1][0]
	large["plane_size"] = PlaneClasses.LARGE
	large["booked_passengers"] = 48
	large["fee_per_passenger"] = 30
	return [small, medium, large]


func _load_offers(desk: OfferDesk) -> void:
	assert_bool(desk.board.from_snapshot(TestOfferBoard.save_of(_offer_records()))).is_true()


func test_small_offer_accepted_with_zero_baggage_infrastructure() -> void:
	var w := _make_world()
	var desk: OfferDesk = w["desk"]
	var flights: FlightSim = w["flights"]
	_load_offers(desk)
	assert_str(desk.board.baggage_problem(desk.board.offer_of("O0N1"))).is_empty()
	assert_bool(desk.board.accept("O0N1", flights)).is_true()
	assert_array(flights.contract_ids()).is_equal(["O0N1"])


func test_medium_and_large_refused_with_specific_missing_reasons() -> void:
	# (a) Missing connected Bag Room (bay door / cart / belt) while Claim & Ramp exist.
	var w_no_bag := _make_world()
	var desk_a: OfferDesk = w_no_bag["desk"]
	var flights_a: FlightSim = w_no_bag["flights"]
	var grid_a: BuildGrid = w_no_bag["grid"]
	_build_inbound_claim(grid_a)
	assert_int((w_no_bag["staff"] as StaffSim).hire(StaffMember.Role.RAMP)).is_greater(0)
	_load_offers(desk_a)
	for id in ["O0N2", "O0N3"]:
		assert_str(desk_a.board.baggage_problem(desk_a.board.offer_of(id))).is_equal(
			OfferBoard.NEEDS_BAG_ROOM_TEXT
		)
		assert_bool(desk_a.board.accept(id, flights_a)).is_false()
		assert_str(desk_a.board.offer_of(id)["status"]).is_equal(OfferBoard.OPEN)

	# Adding Bag Room without a Baggage Cart still triggers NEEDS_BAG_ROOM_TEXT.
	var built := _build_outbound_bag_room(grid_a, true, false, true)
	assert_str(desk_a.board.baggage_problem(desk_a.board.offer_of("O0N2"))).is_equal(
		OfferBoard.NEEDS_BAG_ROOM_TEXT
	)
	assert_bool(desk_a.board.accept("O0N2", flights_a)).is_false()
	assert_int(built["cart_id"]).is_equal(0)

	# (b) Missing connected Baggage Claim carousel while Bag Room & Ramp exist.
	var w_no_claim := _make_world()
	var desk_b: OfferDesk = w_no_claim["desk"]
	var flights_b: FlightSim = w_no_claim["flights"]
	_build_outbound_bag_room(w_no_claim["grid"])
	assert_int((w_no_claim["staff"] as StaffSim).hire(StaffMember.Role.RAMP)).is_greater(0)
	_load_offers(desk_b)
	for id in ["O0N2", "O0N3"]:
		assert_str(desk_b.board.baggage_problem(desk_b.board.offer_of(id))).is_equal(
			OfferBoard.NEEDS_BAGGAGE_CLAIM_TEXT
		)
		assert_bool(desk_b.board.accept(id, flights_b)).is_false()

	# (c) Missing hired Ramp Agent while Bag Room & Claim exist.
	var w_no_ramp := _make_world()
	var desk_c: OfferDesk = w_no_ramp["desk"]
	var flights_c: FlightSim = w_no_ramp["flights"]
	_build_outbound_bag_room(w_no_ramp["grid"])
	_build_inbound_claim(w_no_ramp["grid"])
	_load_offers(desk_c)
	for id in ["O0N2", "O0N3"]:
		assert_str(desk_c.board.baggage_problem(desk_c.board.offer_of(id))).is_equal(
			OfferBoard.NEEDS_RAMP_AGENT_TEXT
		)
		assert_bool(desk_c.board.accept(id, flights_c)).is_false()


func test_medium_and_large_accepted_cleanly_once_all_three_pieces_ready() -> void:
	for id in ["O0N2", "O0N3"]:
		var w := _make_world()
		var desk: OfferDesk = w["desk"]
		var flights: FlightSim = w["flights"]
		_build_outbound_bag_room(w["grid"])
		_build_inbound_claim(w["grid"])
		assert_int((w["staff"] as StaffSim).hire(StaffMember.Role.RAMP)).is_greater(0)
		_load_offers(desk)
		assert_str(desk.board.baggage_problem(desk.board.offer_of(id))).is_empty()
		assert_bool(desk.board.accept(id, flights)).is_true()
		assert_array(flights.contract_ids()).is_equal([id])


func test_offer_panel_shows_missing_baggage_tags_and_gates_accept_until_ready() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	var w := _make_world()
	var desk: OfferDesk = w["desk"]
	var flights: FlightSim = w["flights"]
	var grid: BuildGrid = w["grid"]
	var staff: StaffSim = w["staff"]
	_load_offers(desk)

	var panel := OfferPanel.new()
	panel.desk = desk
	panel.flights = flights
	_port.add_child(panel)
	panel.open()

	# Small is immediately acceptable; Medium and Large show all 3 missing tags & disabled Accept.
	assert_bool(panel.accept_button("O0N1").disabled).is_false()
	assert_bool(panel.requirement_chip("O0N1").visible).is_false()
	for id in ["O0N2", "O0N3"]:
		assert_bool(panel.accept_button(id).disabled).is_true()
		assert_bool(panel.requirement_chip(id).visible).is_true()
		var req := panel.requirement_text(id)
		assert_str(req).contains(OfferBoard.NEEDS_BAG_ROOM_TEXT)
		assert_str(req).contains(OfferBoard.NEEDS_BAGGAGE_CLAIM_TEXT)
		assert_str(req).contains(OfferBoard.NEEDS_RAMP_AGENT_TEXT)

	# Emitting pressed directly while disabled refuses cleanly and leaves offer open.
	panel.accept_button("O0N2").pressed.emit()
	assert_str(desk.board.offer_of("O0N2")["status"]).is_equal(OfferBoard.OPEN)
	assert_str(panel.refusal_text("O0N2")).contains(OfferBoard.NEEDS_BAG_ROOM_TEXT)

	# Build outbound Bag Room -> missing tag drops Bag Room & belt automatically.
	_build_outbound_bag_room(grid)
	assert_bool(panel.accept_button("O0N2").disabled).is_true()
	assert_str(panel.requirement_text("O0N2")).not_contains(OfferBoard.NEEDS_BAG_ROOM_TEXT)
	assert_str(panel.requirement_text("O0N2")).contains(OfferBoard.NEEDS_BAGGAGE_CLAIM_TEXT)
	assert_str(panel.requirement_text("O0N2")).contains(OfferBoard.NEEDS_RAMP_AGENT_TEXT)

	# Build inbound Baggage Claim -> only Needs Ramp Agent remains.
	_build_inbound_claim(grid)
	assert_bool(panel.accept_button("O0N2").disabled).is_true()
	assert_str(panel.requirement_text("O0N2")).is_equal(OfferBoard.NEEDS_RAMP_AGENT_TEXT)
	assert_str(panel.requirement_text("O0N3")).is_equal(OfferBoard.NEEDS_RAMP_AGENT_TEXT)

	# Hire Ramp Agent -> Accept enables and chip hides on both Medium and Large!
	assert_int(staff.hire(StaffMember.Role.RAMP)).is_greater(0)
	for id in ["O0N2", "O0N3"]:
		assert_bool(panel.accept_button(id).disabled).is_false()
		assert_bool(panel.requirement_chip(id).visible).is_false()

	panel.accept_button("O0N3").pressed.emit()
	assert_str(desk.board.offer_of("O0N3")["status"]).is_equal(OfferBoard.ACCEPTED)
	assert_array(flights.contract_ids()).is_equal(["O0N3"])


func test_room_panel_bag_room_surfaces_all_four_readiness_pieces() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	var mode := BuildMode.new()
	mode.grid_size = Vector2i(20, 14)
	_port.add_child(mode)
	mode.set_process(false)
	var menu := BuildMenu.new()
	menu.build_mode = mode
	_port.add_child(menu)
	var staff := auto_free(StaffSim.new()) as StaffSim
	menu.room_panel().staff = staff
	var edits: Array[BuildEdit] = []
	for y in range(2, 12):
		for x in range(2, 16):
			edits.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	mode.grid.apply_batch(edits)

	var room_id := mode.grid.apply(BuildEdit.place_room(Rect2i(10, 2, 4, 4), &"bag_room")).room_id
	mode.set_tool(BuildMode.Tool.NONE)
	mode.update_room_focus(mode.grid.cell_to_world(Vector2i(11, 3)))

	var texts := func() -> Array:
		var out := []
		for lbl in menu.room_panel().find_children("*", "Label", true, false):
			if (lbl as Label).is_visible_in_tree():
				out.append((lbl as Label).text)
		return out

	(
		assert_array(texts.call())
		. contains(
			[
				"Needs a belt dragged inside",
				"Needs a Roll-Up Bay Door on an apron-facing wall",
				"Needs a baggage cart",
				"Needs a Ramp Agent (Staff)",
			]
		)
	)

	# Add bay door, belt end, and connected check-in desk, leaving cart and Ramp Agent missing.
	for edit: BuildEdit in DoorPlacement.edits_for(
		mode.grid, BuildEdit.place_object(BuildCatalog.BAY_DOOR_ID, Vector2i(11, 2), 0)
	):
		assert_bool(mode.grid.apply(edit).ok).is_true()
	PassengerTestWorld.place(mode.grid, BeltShaper.END, Vector2i(10, 3), 0)
	PassengerTestWorld.place(mode.grid, &"checkin_desk", Vector2i(2, 4), 0)
	var plan := BeltShaper.plan_line(mode.grid, Vector2i(3, 3), Vector2i(10, 3), 0)
	assert_bool(plan.result.ok).is_true()
	mode.grid.apply_batch(plan.edits)
	menu.room_panel().show_room(room_id)
	assert_array(texts.call()).contains(
		["Ready", "Needs a baggage cart", "Needs a Ramp Agent (Staff)"]
	)

	# Add cart and hire Ramp Agent -> all attention lines clear.
	PassengerTestWorld.place(mode.grid, BaggageSim.CART_DEF, Vector2i(12, 4), 0)
	assert_int(staff.hire(StaffMember.Role.RAMP)).is_greater(0)
	menu.room_panel().show_room(room_id)
	var final_texts: Array = texts.call()
	assert_array(final_texts).contains(["Ready", "Bag carts 1"])
	(
		assert_array(final_texts)
		. not_contains(
			[
				"Needs a Roll-Up Bay Door on an apron-facing wall",
				"Needs a baggage cart",
				"Needs a Ramp Agent (Staff)",
			]
		)
	)
