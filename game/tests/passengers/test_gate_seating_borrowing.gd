class_name TestGateSeatingBorrowing
extends GdUnitTestSuite
## Per-gate standing spots, early distant-seat borrowing with timely pre-boarding
## return, and per-gate seating indicators (decision e7ad174a).

const SITE := preload("res://build/terminal_site.tres")
const EXIT_A := Vector2i(20, 112) + LandKit.FIRST_SITE
const EXIT_B := Vector2i(64, 112) + LandKit.FIRST_SITE
const ENTRANCE := Vector2i(24, 125) + LandKit.FIRST_SITE
const ENTRY_SIDE := Vector2i(24, 122) + LandKit.FIRST_SITE
const FLIGHT_A := "TO_A"
const FLIGHT_B := "TO_B"

var _world: PassengerTestWorld
var _gates: GateDesks
var _apron: ApronStand
var _desk_a := 0
var _desk_b := 0
var _row_a := 0


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _world != null:
		_world.free_all()
		_world = null


func _build_two_gates(boarding := 3000, doors := 3500) -> void:
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	var floor: Array[BuildEdit] = []
	for y in range(112, 126):
		for x in range(18 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
			floor.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor)
	PassengerTestWorld.place(grid, &"entrance_door", ENTRANCE, 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(23, 121) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(24, 116) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_A, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_B, 0)
	_row_a = PassengerTestWorld.place(grid, &"seat_row", EXIT_A + Vector2i(-1, 4), 0)
	EnclosureKit.close_floor(grid)
	var starts := PassengerTestWorld.starts_with(boarding, doors)
	_world = PassengerTestWorld.make(grid, starts)
	_world.sim.site = SITE
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(grid, _world.flights)
	_desk_a = PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_A + Vector2i(-1, 2), 0)
	_desk_b = PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_B + Vector2i(-1, 2), 0)
	_apron = auto_free(ApronStand.new()) as ApronStand
	_apron.passengers = _world.sim
	_apron.bind(grid, SITE, _world.flights, _gates)
	assert_bool(_world.flights.add_flight(FLIGHT_A, starts, "A")).is_true()
	assert_bool(_world.flights.add_flight(FLIGHT_B, starts, "B")).is_true()
	_world.sim.standing.rebuild(_world.sim)


func _cleared_pax(flight: String, cell := ENTRY_SIDE) -> Passenger:
	var p := _world.passenger(_world.sim.spawn_now(flight))
	ToiletTestLayout.calm(p)
	p.carry_on = 0
	p.liquids = false
	p.alarm = false
	p.cleared = true
	p.stage = Passenger.Stage.TO_GATE
	p.stage_tick = _world.clock.tick + 1
	p.at = cell
	p.clear_path()
	p.apron = []
	p.apron_mm = 0
	return p


func _step_until(cond: Callable, limit := 2000) -> bool:
	for i in limit:
		if cond.call():
			return true
		_world.step()
	return cond.call()


func test_standing_spots_are_seeded_near_seatless_gate_even_when_other_gate_has_seats() -> void:
	_build_two_gates()
	var spots := _world.sim.standing
	var b_cells: Array[Vector2i] = []
	b_cells.assign(_world.sim.layout.gate_desks["B"])
	var near_b := 0
	for id: int in spots.spots:
		var cell := spots.cell_of(id)
		if (
			spots.tier_of(id) == StandingSpots.NEAR
			and GateReach.cells_from(cell, b_cells) <= GateReach.NEAR_CELLS
		):
			near_b += 1
	print("NEAR spots around seatless Gate B: %d" % near_b)
	assert_int(near_b).is_greater(0)


func test_early_passenger_borrows_distant_seat_and_returns_before_boarding() -> void:
	_build_two_gates(1500, 2100)
	var p := _cleared_pax(FLIGHT_B)
	(
		assert_bool(_step_until(func() -> bool: return p.stage == Passenger.Stage.SEATED, 800))
		. is_true()
	)
	assert_int(p.seat_object).is_equal(_row_a)
	var thoughts := PassengerThoughts.entries(p)
	assert_int(thoughts.size()).is_greater(0)
	assert_int(int(thoughts[0]["kind"])).is_equal(PassengerThoughts.Kind.NO_SEATS)

	# Must wake up BEFORE boarding_tick (1500) to walk back across the 44m terminal.
	var woke := _step_until(
		func() -> bool: return p.stage != Passenger.Stage.SEATED or _world.clock.tick >= 1500, 1600
	)
	assert_bool(woke).is_true()
	var wake_tick := _world.clock.tick
	print("woke from distant seat at tick %d (boarding %d)" % [wake_tick, p.boarding_tick])
	assert_int(wake_tick).is_less(p.boarding_tick)

	# Returns to Gate B (standing near Gate B or boarding) and makes the flight!
	var boarded := _step_until(func() -> bool: return p.stage == Passenger.Stage.MADE, 1600)
	print("final stage %s at tick %d" % [Passenger.Stage.keys()[p.stage], _world.clock.tick])
	assert_bool(boarded).is_true()
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)


func test_late_arriving_passenger_skips_distant_seat_and_stands_at_own_gate() -> void:
	_build_two_gates(3300, 3900)
	_world.run_to(2650)
	var p := _cleared_pax(FLIGHT_B)
	_world.step()
	assert_int(p.seat_object).is_equal(0)
	var stood := _step_until(func() -> bool: return p.stage == Passenger.Stage.STANDING, 800)
	assert_bool(stood).is_true()
	assert_int(p.seat_object).is_equal(0)
	var spot := _world.sim.standing.spot_of(p.id)
	assert_int(spot).is_not_equal(StandingSpots.NO_SPOT)
	var b_cells: Array[Vector2i] = []
	b_cells.assign(_world.sim.layout.gate_desks["B"])
	assert_int(GateReach.cells_from(_world.sim.standing.cell_of(spot), b_cells)).is_less_equal(
		GateReach.NEAR_CELLS
	)


func test_per_gate_indicators_show_card_checklist_and_amber_rail_alert() -> void:
	_build_two_gates(3000, 3500)
	var mode := auto_free(BuildMode.new()) as BuildMode
	mode.grid = _world.grid
	add_child(mode)
	mode.set_process(false)
	var card := auto_free(BuiltItemCard.new()) as BuiltItemCard
	card.sim = _world.sim
	card.gates = _gates
	card.build_mode = mode
	card.selection = BuiltSelection.new()
	card.selection.kind = BuiltSelection.Kind.OBJECT
	card.selection.id = _desk_a
	add_child(card)
	card.refresh()
	assert_str(card.field_text("seats")).is_equal("Seats nearby: 3")
	var seats_lbl_a := card._labels["seats"] as Label
	assert_that(seats_lbl_a.theme_type_variation).is_equal(&"")

	card.selection.id = _desk_b
	card.refresh()
	assert_str(card.field_text("seats")).is_equal("Seats nearby: 0")
	var seats_lbl_b := card._labels["seats"] as Label
	assert_that(seats_lbl_b.theme_type_variation).is_equal(&"HudAttentionText")

	var world_dict := HintRules.read_world(_world.sim, [])
	assert_array(world_dict["seatless_gates"]).is_equal(["B"])
	var gaps := Checklist.gap_lines(world_dict, _world.sim.layout.seats.size(), {})
	var seat_gaps := gaps.filter(
		func(entry: Dictionary) -> bool: return String(entry["text"]).begins_with("Place seats")
	)
	assert_int(seat_gaps.size()).is_equal(1)
	assert_str(seat_gaps[0]["text"]).is_equal("Place seats near Gate B")
	assert_int(int(seat_gaps[0]["action"]["tool"])).is_equal(BuildMode.Tool.SEATS)

	var alert_path := SaveTestKit.run_path("gate_seating_alert")
	var cam := auto_free(TycoonCamera.new()) as TycoonCamera
	var eye := Camera3D.new()
	eye.name = "Camera3D"
	cam.add_child(eye)
	add_child(cam)
	var stack := auto_free(AlertStack.new()) as AlertStack
	stack.settings_path = alert_path
	stack.sim = _world.sim
	stack.camera = cam
	add_child(stack)
	stack.refresh()
	# No passengers standing or borrowing yet -> no alert.
	assert_bool(stack.card_keys().has(AlertSources.gate_seating_key("B"))).is_false()

	var p := _cleared_pax(FLIGHT_B)
	var seated := _step_until(func() -> bool: return p.stage == Passenger.Stage.SEATED, 800)
	assert_bool(seated).is_true()
	stack.refresh()
	var key := AlertSources.gate_seating_key("B")
	assert_bool(stack.card_keys().has(key)).is_true()
	assert_str(stack.card_text(key)).contains("Gate B needs seats")
	var title_lbl := stack.card_node(key).find_child("Title", true, false) as Label
	assert_that(title_lbl.theme_type_variation).is_equal(&"HudAttentionText")
	var jumps: Array[Vector3] = []
	stack.jumped.connect(func(target: Vector3) -> void: jumps.append(target))
	assert_bool(stack.press_card(key)).is_true()
	assert_int(jumps.size()).is_equal(1)
	var desk_pt := AlertSources.object_point(_world.grid, _desk_b)
	assert_float(jumps[0].distance_to(desk_pt)).is_less(0.01)

	# Repeated refreshes on the same tick do not re-scan.
	var scans_before := stack.scans
	stack.refresh()
	assert_int(stack.scans).is_equal(scans_before)

	# Place seats near Gate B while paused -> checklist clears and card/alert update on refresh.
	PassengerTestWorld.place(_world.grid, &"seat_row", EXIT_B + Vector2i(-1, 4), 0)
	card.refresh()
	assert_str(card.field_text("seats")).is_equal("Seats nearby: 3")
	var world_after := HintRules.read_world(_world.sim, [])
	assert_array(world_after["seatless_gates"]).is_empty()
	stack.refresh()
	assert_bool(stack.card_keys().has(key)).is_false()
	DirAccess.remove_absolute(alert_path)


func test_corridor_wall_detour_routes_via_desk_front_and_borrowing_passenger_still_boards() -> void:
	_build_two_gates(1800, 2300)
	var wall_x := 42 + LandKit.FIRST_SITE.x
	for y in range(112, 124):
		var placed := _world.grid.apply(
			BuildEdit.place_wall(Vector2i(wall_x, y), BuildGrid.Side.WEST, BuildGrid.WallKind.PLAIN)
		)
		assert_bool(placed.ok).override_failure_message(placed.reason_text()).is_true()

	var p := _cleared_pax(FLIGHT_B)
	var sat := _step_until(func() -> bool: return p.stage == Passenger.Stage.SEATED, 800)
	assert_bool(sat).is_true()
	assert_int(p.seat_object).is_equal(_row_a)

	var target := GateCapacity._own_gate_cell(_world.sim, p, p.seat_front)
	assert_bool(_world.grid.is_passenger_cell(target)).is_true()
	var corridor_mm := _world.sim.routes.walk_mm(p.seat_front, target)
	var direct_mm := Passenger.octile_mm(p.seat_front, target)
	print("corridor_mm %d vs direct_mm %d to %s" % [corridor_mm, direct_mm, target])
	assert_int(corridor_mm).is_less(JourneyForecast.NEVER_MM)
	assert_int(corridor_mm).is_greater(direct_mm + 4000)

	var finished := _step_until(func() -> bool: return p.is_done(), 2400)
	assert_bool(finished).is_true()
	assert_int(p.stage).is_equal(Passenger.Stage.MADE)


func test_seatless_bound_desk_in_internal_airside_room_gets_near_spots_while_unlinked_desk_does_not(
) -> void:
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	var floor: Array[BuildEdit] = []
	for y in range(112, 126):
		for x in range(18 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
			floor.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor)
	PassengerTestWorld.place(grid, &"entrance_door", ENTRANCE, 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(23, 121) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(24, 116) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_A, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_B, 0)
	_row_a = PassengerTestWorld.place(grid, &"seat_row", EXIT_A + Vector2i(-1, 4), 0)
	EnclosureKit.close_floor(grid)
	# Security divider along y=117 so landside (y >= 118) stays untrusted.
	for x in range(18 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
		if x == 24 + LandKit.FIRST_SITE.x:
			continue
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(x, 117), BuildGrid.Side.SOUTH, BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	# Separate exit_b (y=112..113) from Gate B's desk room (y=114..117) via a doorway.
	for y in range(112, 118):
		var kind := BuildGrid.WallKind.DOOR if y == 116 else BuildGrid.WallKind.PLAIN
		if y != 116:
			(
				assert_bool(
					(
						grid
						. apply(
							BuildEdit.place_wall(
								Vector2i(58 + LandKit.FIRST_SITE.x, y), BuildGrid.Side.WEST, kind
							)
						)
						. ok
					)
				)
				. is_true()
			)
	(
		assert_bool(
			(
				grid
				. apply(
					BuildEdit.place_wall(
						Vector2i(58 + LandKit.FIRST_SITE.x, 116),
						BuildGrid.Side.WEST,
						BuildGrid.WallKind.DOOR
					)
				)
				. ok
			)
		)
		. is_true()
	)
	for x in range(58 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
		if x == 64 + LandKit.FIRST_SITE.x:
			continue
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(x, 113), BuildGrid.Side.SOUTH, BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	(
		assert_bool(
			(
				grid
				. apply(
					BuildEdit.place_wall(
						Vector2i(64 + LandKit.FIRST_SITE.x, 113),
						BuildGrid.Side.SOUTH,
						BuildGrid.WallKind.DOOR
					)
				)
				. ok
			)
		)
		. is_true()
	)
	# Enclose an unlinked airside room at x=46..50, y=112..115 with a west door at y=114.
	for x in range(46 + LandKit.FIRST_SITE.x, 51 + LandKit.FIRST_SITE.x):
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(x, 115), BuildGrid.Side.SOUTH, BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	for y in range(112, 116):
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(50 + LandKit.FIRST_SITE.x, y),
							BuildGrid.Side.EAST,
							BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	for y in range(112, 116):
		if y == 114:
			continue
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(46 + LandKit.FIRST_SITE.x, y),
							BuildGrid.Side.WEST,
							BuildGrid.WallKind.PLAIN
						)
					)
					. ok
				)
			)
			. is_true()
		)
	(
		assert_bool(
			(
				grid
				. apply(
					BuildEdit.place_wall(
						Vector2i(46 + LandKit.FIRST_SITE.x, 114),
						BuildGrid.Side.WEST,
						BuildGrid.WallKind.DOOR
					)
				)
				. ok
			)
		)
		. is_true()
	)

	var starts := PassengerTestWorld.starts_with(3000, 3500)
	_world = PassengerTestWorld.make(grid, starts)
	_world.sim.site = SITE
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(grid, _world.flights)
	_desk_a = PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_A + Vector2i(-1, 2), 0)
	# Bound desk B at (61, 115): within LINK_CELLS (4) of EXIT_B (64, 112), > 2 cells from EXIT_B.
	_desk_b = PassengerTestWorld.place(
		grid, GateDesks.DESK, Vector2i(61, 115) + LandKit.FIRST_SITE, 0
	)
	# Unlinked desk in enclosed airside room (no exit in reach) + unlinked desk on landside.
	PassengerTestWorld.place(grid, GateDesks.DESK, Vector2i(47, 113) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, GateDesks.DESK, Vector2i(35, 121) + LandKit.FIRST_SITE, 0)
	_apron = auto_free(ApronStand.new()) as ApronStand
	_apron.passengers = _world.sim
	_apron.bind(grid, SITE, _world.flights, _gates)
	assert_bool(_world.flights.add_flight(FLIGHT_A, starts, "A")).is_true()
	assert_bool(_world.flights.add_flight(FLIGHT_B, starts, "B")).is_true()
	_world.sim.standing.rebuild(_world.sim)

	var b_front := StandingSpots.desk_passenger_cells(_world.grid, _desk_b)
	assert_array(b_front).is_not_empty()
	var spots := _world.sim.standing
	var near_b_desk := 0
	var unlinked_room_spots := 0
	var landside_spots := 0
	for id: int in spots.spots:
		var cell := spots.cell_of(id)
		if spots.tier_of(id) == StandingSpots.NEAR and GateReach.cells_from(cell, b_front) <= 2:
			near_b_desk += 1
		if (
			cell.x >= 46 + LandKit.FIRST_SITE.x
			and cell.x <= 50 + LandKit.FIRST_SITE.x
			and cell.y <= 115
		):
			unlinked_room_spots += 1
		if cell.y >= 118:
			landside_spots += 1
	print(
		(
			"near desk B spots=%d, unlinked room=%d, landside=%d"
			% [near_b_desk, unlinked_room_spots, landside_spots]
		)
	)
	assert_int(near_b_desk).is_greater(0)
	assert_int(unlinked_room_spots).is_equal(0)
	assert_int(landside_spots).is_equal(0)


func test_bound_desk_against_glass_divider_does_not_seed_across_glass() -> void:
	var grid := BuildGrid.new(SITE.grid_size, SITE.grid_origin)
	var floor: Array[BuildEdit] = []
	for y in range(112, 126):
		for x in range(18 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
			floor.append(BuildEdit.paint_floor(Vector2i(x, y), BuildGrid.FLOOR_TILE, 1))
	grid.apply_batch(floor)
	PassengerTestWorld.place(grid, &"entrance_door", ENTRANCE, 2)
	PassengerTestWorld.place(grid, &"checkin_desk", Vector2i(23, 121) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"security_scanner", Vector2i(24, 116) + LandKit.FIRST_SITE, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_A, 0)
	PassengerTestWorld.place(grid, &"exit_door", EXIT_B, 0)
	_row_a = PassengerTestWorld.place(grid, &"seat_row", Vector2i(27, 114) + LandKit.FIRST_SITE, 0)
	EnclosureKit.close_floor(grid)
	# Glass security divider along y=116 south edge; landside is y >= 117.
	for x in range(18 + LandKit.FIRST_SITE.x, 67 + LandKit.FIRST_SITE.x):
		if x == 24 + LandKit.FIRST_SITE.x:
			continue
		(
			assert_bool(
				(
					grid
					. apply(
						BuildEdit.place_wall(
							Vector2i(x, 116), BuildGrid.Side.SOUTH, BuildGrid.WallKind.GLASS
						)
					)
					. ok
				)
			)
			. is_true()
		)

	var starts := PassengerTestWorld.starts_with(3000, 3500)
	_world = PassengerTestWorld.make(grid, starts)
	_world.sim.site = SITE
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(grid, _world.flights)
	_desk_a = PassengerTestWorld.place(grid, GateDesks.DESK, EXIT_A + Vector2i(-1, 2), 0)
	# Bound desk B flush against the south glass divider so its south front sits on landside.
	_desk_b = PassengerTestWorld.place(
		grid, GateDesks.DESK, Vector2i(61, 116) + LandKit.FIRST_SITE, 0
	)
	_apron = auto_free(ApronStand.new()) as ApronStand
	_apron.passengers = _world.sim
	_apron.bind(grid, SITE, _world.flights, _gates)
	assert_bool(_world.flights.add_flight(FLIGHT_A, starts, "A")).is_true()
	assert_bool(_world.flights.add_flight(FLIGHT_B, starts, "B")).is_true()
	_world.sim.standing.rebuild(_world.sim)

	var cells := StandingSpots.desk_passenger_cells(_world.grid, _desk_b)
	assert_array(cells).is_not_empty()
	for c in cells:
		assert_int(c.y).is_less_equal(116)
	var landside_spots := 0
	for id: int in _world.sim.standing.spots:
		if _world.sim.standing.cell_of(id).y >= 117:
			landside_spots += 1
	assert_int(landside_spots).is_equal(0)
