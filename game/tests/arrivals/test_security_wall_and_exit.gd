class_name TestSecurityWallAndExit
extends GdUnitTestSuite
## Regression tests for decision 466d4185:
## 1. Opening requires a security wall separating airside from landside and a
##    One-Way Exit / divider door for deboarding passengers.
## 2. Checklist surfaces both blockers pre-open and as clickable "Your airport
##    needs" gaps post-open.
## 3. Post-open removal fires coral alerts in AlertSources / AlertStack that
##    auto-clear on restore.
## 4. Deboarding passengers never walk backwards through a security scanner;
##    without an exit door behind a separating wall they hold in NO_ROUTE and
##    resume exiting immediately once a One-Way Exit door is placed.

const BLOCKER := AirportGate.Blocker

var _port: SubViewport
var _w: PassengerTestWorld
var _gate: AirportGate
var _mode: BuildMode
var _menu: BuildMenu
var _panel: StaffPanel
var _stack: AlertStack
var _alert_path := ""


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	if _stack != null:
		_stack.free()
		_stack = null
	if _port != null:
		_port.free()
		_port = null
	if _w != null:
		_w.free_all()
		_w = null
	if _alert_path != "":
		DirAccess.remove_absolute(_alert_path)
		DirAccess.remove_absolute(_alert_path + ".tmp")
		_alert_path = ""


func _build_terminal(with_wall := true, with_airside_exit := true) -> BuildGrid:
	var grid := BuildGrid.new()
	ReferenceTerminal.build(grid)
	if not with_airside_exit:
		var exit_id: int = ReferenceTerminal.object_ids(grid)["airside_exits"][0]
		assert_bool(grid.apply(BuildEdit.remove_object(exit_id)).ok).is_true()
		var cell := Vector2i(ReferenceTerminal.AIRSIDE_EXIT_CELL.x, ReferenceTerminal.DIVIDER_Y)
		assert_bool(grid.apply(BuildEdit.place_wall(cell, BuildGrid.Side.NORTH)).ok).is_true()
	if not with_wall:
		for x in range(ReferenceTerminal.FLOOR_MIN.x, ReferenceTerminal.FLOOR_MAX.x + 1):
			var cell := Vector2i(x, ReferenceTerminal.DIVIDER_Y)
			if grid.has_wall(cell, BuildGrid.Side.NORTH):
				(
					assert_bool(grid.apply(BuildEdit.remove_wall(cell, BuildGrid.Side.NORTH)).ok)
					. is_true()
				)
	return grid


func _setup(with_wall := true, with_airside_exit := true) -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_w = PassengerTestWorld.make(
		_build_terminal(with_wall, with_airside_exit), FlightSim.schedule_starts(0), 31
	)
	_w.auto_staff = false
	_gate = AirportGate.new()
	_gate.flights = _w.flights
	_gate.staff = _w.staff
	_port.add_child(_gate)
	_mode = BuildMode.new()
	_mode.grid_size = _w.grid.size
	_mode.require_unlocks = false
	_port.add_child(_mode)
	_menu = BuildMenu.new()
	_menu.build_mode = _mode
	_port.add_child(_menu)
	_panel = StaffPanel.new()
	_panel.staff = _w.staff
	_panel.gate = _gate
	_panel.menu = _menu
	_port.add_child(_panel)
	_alert_path = SaveTestKit.run_path("sec_wall_exit_alerts")
	_stack = AlertStack.new()
	_stack.settings_path = _alert_path
	_stack.flights = _w.flights
	_stack.sim = _w.sim
	_port.add_child(_stack)


func _place_airside_exit() -> void:
	var place := BuildEdit.place_object(
		BuildCatalog.AIRSIDE_EXIT_ID, ReferenceTerminal.AIRSIDE_EXIT_CELL, 2
	)
	for edit: BuildEdit in DoorPlacement.edits_for(_w.grid, place):
		assert_bool(_w.grid.apply(edit).ok).is_true()


func _place_divider_wall() -> void:
	for x in range(ReferenceTerminal.FLOOR_MIN.x, ReferenceTerminal.FLOOR_MAX.x + 1):
		if ReferenceTerminal.SCANNER_XS.has(x):
			continue
		var cell := Vector2i(x, ReferenceTerminal.DIVIDER_Y)
		if not _w.grid.has_wall(cell, BuildGrid.Side.NORTH):
			(
				assert_bool(_w.grid.apply(BuildEdit.place_wall(cell, BuildGrid.Side.NORTH)).ok)
				. is_true()
			)


func test_no_separating_wall_blocks_opening_and_shows_clickable_wall_line() -> void:
	_setup(false, false)
	StaffTestKit.staff_all(_w.staff)
	await await_idle_frame()
	var unmet := _gate.unmet()
	assert_array(unmet).contains_exactly([BLOCKER.NO_SECURITY_WALL, BLOCKER.NO_AIRSIDE_EXIT])
	assert_bool(_gate.try_open()).is_false()
	assert_bool(_gate.is_open()).is_false()

	var rows := Array(_panel.checklist().row_texts())
	assert_array(rows).contains([Checklist.SECURITY_WALL])
	var wall_idx := rows.find(Checklist.SECURITY_WALL)
	assert_bool(_panel.checklist().press_row(wall_idx)).is_true()
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.WALL)


func test_wall_without_airside_exit_blocks_opening_and_shows_clickable_exit_line() -> void:
	_setup(true, false)
	StaffTestKit.staff_all(_w.staff)
	await await_idle_frame()
	assert_array(_gate.unmet()).contains_exactly([BLOCKER.NO_AIRSIDE_EXIT])
	assert_bool(_gate.try_open()).is_false()
	assert_bool(_gate.is_open()).is_false()

	var rows := Array(_panel.checklist().row_texts())
	assert_array(rows).contains([Checklist.AIRSIDE_EXIT])
	var exit_idx := rows.find(Checklist.AIRSIDE_EXIT)
	assert_bool(_panel.checklist().press_row(exit_idx)).is_true()
	assert_int(_menu.pulsed_tool()).is_equal(BuildMode.Tool.AIRSIDE_EXIT)


func test_adding_wall_and_one_way_exit_clears_blockers_and_opens_airport() -> void:
	_setup(false, false)
	StaffTestKit.staff_all(_w.staff)
	assert_bool(_gate.ready_to_open()).is_false()
	_place_divider_wall()
	assert_array(_gate.unmet()).contains_exactly([BLOCKER.NO_AIRSIDE_EXIT])
	_place_airside_exit()
	assert_array(_gate.unmet()).is_empty()
	assert_bool(_gate.ready_to_open()).is_true()
	assert_bool(_gate.try_open()).is_true()
	assert_bool(_gate.is_open()).is_true()


func test_post_open_breach_fires_coral_alerts_and_arrivals_never_reverse_scanner() -> void:
	_setup(true, true)
	StaffTestKit.staff_all(_w.staff)
	assert_bool(_gate.try_open()).is_true()
	_panel.refresh()
	_stack.refresh()
	assert_array(_stack.card_keys()).not_contains([AlertSources.SECURITY_WALL_GAP])
	assert_array(_stack.card_keys()).not_contains([AlertSources.NO_AIRSIDE_EXIT])

	# 1. Remove one separating wall segment -> coral alert + "Your airport needs" gap.
	var breach := Vector2i(10, ReferenceTerminal.DIVIDER_Y)
	assert_bool(_w.grid.apply(BuildEdit.remove_wall(breach, BuildGrid.Side.NORTH)).ok).is_true()
	_panel.poll_gaps()
	_stack.refresh()
	assert_str(_panel.hint_label().text).contains(Checklist.TITLE_OPEN)
	assert_array(Array(_panel.checklist().row_texts())).contains([Checklist.SECURITY_WALL])
	assert_array(_stack.card_keys()).contains([AlertSources.SECURITY_WALL_GAP])
	var wall_alert := _stack.board().alert(AlertSources.SECURITY_WALL_GAP)
	assert_str(wall_alert["title"]).is_equal("Security wall gap")
	assert_bool(bool(wall_alert.get("coral", false))).is_true()
	assert_str(_stack.card_node(AlertSources.SECURITY_WALL_GAP).theme_type_variation).is_equal(
		&"HudCardCoral"
	)

	# Restore wall -> alert and gap clear automatically.
	assert_bool(_w.grid.apply(BuildEdit.place_wall(breach, BuildGrid.Side.NORTH)).ok).is_true()
	_panel.poll_gaps()
	_stack.refresh()
	assert_array(_stack.card_keys()).not_contains([AlertSources.SECURITY_WALL_GAP])
	assert_array(Array(_panel.checklist().row_texts())).not_contains([Checklist.SECURITY_WALL])

	# 2. Delete the One-Way Exit door after opening -> coral alert + gap + arrivals
	#    never walk backwards through a security scanner; they hold in NO_ROUTE.
	var exit_id: int = ReferenceTerminal.object_ids(_w.grid)["airside_exits"][0]
	assert_bool(_w.grid.apply(BuildEdit.remove_object(exit_id)).ok).is_true()
	var gap_cell := Vector2i(ReferenceTerminal.AIRSIDE_EXIT_CELL.x, ReferenceTerminal.DIVIDER_Y)
	assert_bool(_w.grid.apply(BuildEdit.place_wall(gap_cell, BuildGrid.Side.NORTH)).ok).is_true()
	_panel.poll_gaps()
	_stack.refresh()
	assert_array(Array(_panel.checklist().row_texts())).contains([Checklist.AIRSIDE_EXIT])
	assert_array(_stack.card_keys()).contains([AlertSources.NO_AIRSIDE_EXIT])
	var exit_alert := _stack.board().alert(AlertSources.NO_AIRSIDE_EXIT)
	assert_str(exit_alert["title"]).is_equal("No airside exit door")
	assert_bool(bool(exit_alert.get("coral", false))).is_true()

	var p := PassengerArrivals.spawn(_w.sim, PassengerTestWorld.FLIGHT, 0)
	assert_object(p).is_not_null()
	p.apron.clear()
	p.apron_mm = 0
	p.clear_path()
	p.at = Vector2i(ReferenceTerminal.SCANNER_XS[0], 6)
	_w.sim._set_stage(p, Passenger.Stage.TO_AIRSIDE_EXIT)

	for _i in 60:
		_w.step()
		assert_int(p.at.y).is_less_equal(ReferenceTerminal.AIRSIDE_MAX_Y)
		assert_int(p.stage).is_equal(Passenger.Stage.TO_AIRSIDE_EXIT)

	assert_int(p.stuck).is_equal(Passenger.Stuck.NO_ROUTE)
	assert_bool(p.arrival_done).is_false()

	# 3. Restore One-Way Exit door -> alert & gap clear, held arrival exits cleanly.
	_place_airside_exit()
	_panel.poll_gaps()
	_stack.refresh()
	assert_array(_stack.card_keys()).not_contains([AlertSources.NO_AIRSIDE_EXIT])
	assert_array(Array(_panel.checklist().row_texts())).not_contains([Checklist.AIRSIDE_EXIT])

	for _i in 600:
		_w.step()
		if _w.sim.get_passenger(p.id) == null:
			break
	assert_bool(p.arrival_done).is_true()
	assert_object(_w.sim.get_passenger(p.id)).is_null()


func test_multi_wing_sealed_airside_requires_exit_door_for_each_active_exit() -> void:
	_setup(true, true)
	StaffTestKit.staff_all(_w.staff)
	assert_bool(_gate.ready_to_open()).is_true()

	# Split airside into two sealed wings with a wall along x=18 east (y=2..8):
	# west wing (x<=18) keeps airside_exit_door (13, 8), while east wing (x>=19)
	# has exit_door (20, 2) and scanner (19, 8) with no airside exit door.
	for y in range(ReferenceTerminal.FLOOR_MIN.y, ReferenceTerminal.AIRSIDE_MAX_Y + 1):
		var wall := BuildEdit.place_wall(Vector2i(18, y), BuildGrid.Side.EAST)
		assert_bool(_w.grid.apply(wall).ok).is_true()

	var sec := AirportGate.security_status(_w.grid, _w.sim.layout)
	assert_bool(bool(sec["wall_ok"])).is_true()
	assert_bool(bool(sec["exit_ok"])).is_false()
	assert_array(_gate.unmet()).contains_exactly([BLOCKER.NO_AIRSIDE_EXIT])

	var east_exit := BuildEdit.place_object(BuildCatalog.AIRSIDE_EXIT_ID, Vector2i(21, 8), 2)
	for edit: BuildEdit in DoorPlacement.edits_for(_w.grid, east_exit):
		assert_bool(_w.grid.apply(edit).ok).is_true()

	sec = AirportGate.security_status(_w.grid, _w.sim.layout)
	assert_bool(bool(sec["wall_ok"])).is_true()
	assert_bool(bool(sec["exit_ok"])).is_true()
	assert_array(_gate.unmet()).is_empty()
