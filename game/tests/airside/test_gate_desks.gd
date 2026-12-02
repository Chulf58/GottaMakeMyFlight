class_name TestGateDesks
extends GdUnitTestSuite
## Gate desks make gates (GateDesks; decision gates-technical-design-gate-
## desks-link-to-north-exits-one-st, points 1 and 6): a desk links to the
## nearest free north exit within 4 cells and gets the first free letter; the
## link is sticky; a desk with no exit, or whose stand would overlap another
## gate's, is refused before it is built; removing a gate moves its contracts
## to the other gates first, and is refused while a flight is due there or
## while a contract fits no other gate. The links survive a save.
##
## Two starter shells stand on the site: the starter one with its exit at
## (20, 112) and a copy 44 cells east with its exit at (64, 112), 44 m apart,
## so their stands' sweeps (41.2 m wide) do not meet.

const SITE := preload("res://build/terminal_site.tres")
const EAST := Vector2i(44, 0)

var _exit_west := ReferenceTerminal.EXIT_CELL + SITE.starter_offset
var _exit_east := _exit_west + EAST
var _desk_west := ReferenceTerminal.GATE_DESK_CELL + SITE.starter_offset
var _desk_east := _desk_west + EAST
## A second north exit in the starter shell's wall, 9 m west of its exit.
var _exit_near := Vector2i(11, 2) + SITE.starter_offset
## By the entrance, far from every exit.
var _desk_nowhere := Vector2i(12, 15) + SITE.starter_offset

var _grid: SiteGrid
var _flights: FlightSim
var _gates: GateDesks


func before_test() -> void:
	_grid = SiteGrid.new(SITE)
	assert_bool(StarterShell.place(_grid, SITE.starter_offset)).is_true()
	for result in _grid.apply_batch(ReferenceTerminal.shell_edits(SITE.starter_offset + EAST)):
		assert_bool(result.ok).is_true()
	_flights = auto_free(FlightSim.new()) as FlightSim
	_flights.open_airport()
	_gates = auto_free(GateDesks.new()) as GateDesks
	_gates.bind(_grid, _flights)
	_grid.guard = _gates.edit_problem


func _desk(at: Vector2i) -> BuildResult:
	return _grid.apply(BuildEdit.place_object(GateDesks.DESK, at, 0))


func _small_terms(id: String, minute: int) -> Dictionary:
	var terms := TestFlightContracts.terms(id, minute)
	terms["plane_size"] = PlaneClasses.SMALL
	terms["booked_passengers"] = 8
	return terms


func _accept(id: String, minute: int) -> String:
	assert_bool(_flights.accept_contract(_small_terms(id, minute))).is_true()
	return _flights.contract_of(id)["gate"]


func test_a_desk_links_to_the_nearest_north_exit_and_gives_flights_a_gate() -> void:
	assert_array(_flights.gate_ids()).is_empty()
	var west := _desk(_desk_west)
	var east := _desk(_desk_east)
	print("bindings %s" % [_gates.bindings])
	assert_bool(west.ok).is_true()
	assert_bool(east.ok).is_true()
	(
		assert_array(_gates.bindings)
		. is_equal(
			[
				{"gate": "A", "desk": west.object_id, "exit": _grid.object_at(_exit_west)},
				{"gate": "B", "desk": east.object_id, "exit": _grid.object_at(_exit_east)},
			]
		)
	)
	assert_array(_flights.gate_ids()).is_equal(["A", "B"])
	assert_str(_accept("X", 620)).is_equal("A")
	assert_str(_accept("Y", 680)).is_equal("B")


func test_a_desk_with_no_free_exit_in_reach_is_refused() -> void:
	var far := _desk(_desk_nowhere)
	assert_int(far.reason).is_equal(BuildResult.Reason.GATE_NO_EXIT)
	assert_bool(_desk(_desk_west).ok).is_true()
	# The one exit in reach is taken by the first desk.
	var second := _desk(_desk_west + Vector2i(-3, -1))
	print("far: %s; second by a taken exit: %s" % [far.reason_text(), second.reason_text()])
	assert_int(second.reason).is_equal(BuildResult.Reason.GATE_NO_EXIT)
	assert_array(_gates.gate_ids()).is_equal(["A"])


func test_a_desk_whose_stand_would_overlap_another_gates_is_refused() -> void:
	assert_bool(_desk(_desk_west).ok).is_true()
	_add_exit(_exit_near)
	var near := _desk(_exit_near + Vector2i(0, 3))
	print("overlap: %s" % near.reason_text())
	assert_int(near.reason).is_equal(BuildResult.Reason.GATE_STAND_OVERLAP)
	assert_str(near.reason_text()).contains("gate A is too close")
	# The text names the spacing the sweeps need and the fix (board 99678753).
	var need := StandPlacement.EXIT_SPACING_CELLS
	assert_str(near.reason_text()).contains("%d m between exits" % need)
	assert_str(near.reason_text()).contains("Widen the terminal")
	assert_array(_gates.gate_ids()).is_equal(["A"])
	# A control: the east desk, 44 m away, is accepted.
	assert_bool(_desk(_desk_east).ok).is_true()


func test_a_link_stays_when_a_nearer_exit_is_built() -> void:
	var desk := _grid.apply(
		BuildEdit.place_object(GateDesks.DESK, Vector2i(17, 3) + SITE.starter_offset, 0)
	)
	assert_bool(desk.ok).is_true()
	var first := _grid.object_at(_exit_west)
	assert_int(_gates.bindings[0]["exit"]).is_equal(first)
	var nearer := _add_exit(Vector2i(16, 2) + SITE.starter_offset)
	print("linked exit %d, nearer exit %d" % [_gates.bindings[0]["exit"], nearer])
	assert_int(_gates.bindings[0]["exit"]).is_equal(first)
	# A control: with no link kept, the desk would take the nearer exit.
	var fresh := GateDesks.links_on(_grid, [] as Array[Dictionary])
	assert_int(fresh[0]["exit"]).is_equal(nearer)


func test_removing_a_gate_moves_its_contracts_to_another_gate_first() -> void:
	var west := _desk(_desk_west)
	assert_bool(_desk(_desk_east).ok).is_true()
	assert_str(_accept("X", 620)).is_equal("A")
	var removed := _grid.apply(BuildEdit.remove_object(west.object_id))
	print(
		(
			"removal %s, X at %s, gates %s"
			% [removed.ok, _flights.contract_of("X")["gate"], _gates.gate_ids()]
		)
	)
	assert_bool(removed.ok).is_true()
	assert_str(_flights.contract_of("X")["gate"]).is_equal("B")
	assert_array(_flights.gate_ids()).is_equal(["B"])


func test_removing_the_only_gate_with_a_contract_is_refused_naming_it() -> void:
	var west := _desk(_desk_west)
	assert_str(_accept("O0N7", 620)).is_equal("A")
	var removed := _grid.apply(BuildEdit.remove_object(west.object_id))
	var exit := _grid.apply(BuildEdit.remove_object(_grid.object_at(_exit_west)))
	print("desk removal: %s; exit removal: %s" % [removed.reason_text(), exit.reason_text()])
	assert_int(removed.reason).is_equal(BuildResult.Reason.GATE_FLIGHTS_STUCK)
	var text := removed.reason_text()
	assert_str(text).ends_with("the 10:20 Gotta Air flight to Oslo")
	assert_str(removed.detail).is_equal("the 10:20 Gotta Air flight to Oslo")
	assert_array(removed.detail_args["flights"]).is_equal(
		[{"time": "10:20", "airline": "Gotta Air", "city": "Oslo"}]
	)
	assert_object(RegEx.create_from_string("O\\d+N\\d+|-d\\d+").search(text)).is_null()
	assert_int(exit.reason).is_equal(BuildResult.Reason.GATE_FLIGHTS_STUCK)
	assert_bool(GateDesks.is_desk(_grid, west.object_id)).is_true()
	assert_str(_flights.contract_of("O0N7")["gate"]).is_equal("A")


func test_removing_a_gate_with_a_flight_due_is_refused_until_it_has_left() -> void:
	var west := _desk(_desk_west)
	assert_bool(_desk(_desk_east).ok).is_true()
	var starts := FlightSim.schedule_starts(1000)
	assert_bool(_flights.add_flight("ONE", starts, "A")).is_true()
	var removed := _grid.apply(BuildEdit.remove_object(west.object_id))
	print("with ONE due: %s" % removed.reason_text())
	assert_int(removed.reason).is_equal(BuildResult.Reason.GATE_IN_USE)
	var when := GameCalendar.clock_text(starts[FlightSim.State.PUSHBACK], 0)
	assert_str(removed.reason_text()).ends_with(": the %s flight" % when)
	assert_str(removed.reason_text()).not_contains("ONE")
	assert_str(removed.detail).is_equal("the %s flight" % when)
	assert_array(removed.detail_args["flights"]).is_equal(
		[{"time": when, "airline": "", "city": ""}]
	)
	_flights.on_tick(starts[FlightSim.State.DEPARTED])
	assert_bool(_grid.apply(BuildEdit.remove_object(west.object_id)).ok).is_true()


func test_a_flight_due_is_named_like_the_departures_board_not_by_id() -> void:
	var west := _desk(_desk_west)
	assert_bool(_desk(_desk_east).ok).is_true()
	assert_bool(_flights.accept_contract(_small_terms("X", 497))).is_true()
	assert_array(_flights.flight_ids()).is_equal(["X-d0"])
	var removed := _grid.apply(BuildEdit.remove_object(west.object_id))
	var text := removed.reason_text()
	print("flight due: %s" % text)
	assert_int(removed.reason).is_equal(BuildResult.Reason.GATE_IN_USE)
	assert_str(text).contains("the 08:17 Gotta Air flight to Oslo")
	assert_str(text).not_contains("X-d0")


## "Still due" is state < DEPARTED, the same state the departures board calls
## "Departed": a flight taxiing out still holds its gate.
func test_a_flight_taxiing_out_holds_the_gate_until_it_has_departed() -> void:
	var west := _desk(_desk_west)
	assert_bool(_desk(_desk_east).ok).is_true()
	assert_bool(_flights.accept_contract(_small_terms("X", 497))).is_true()
	_flights.on_tick(_flights.state_start("X-d0", FlightSim.State.TAXI_OUT))
	assert_int(_flights.state_of("X-d0")).is_equal(FlightSim.State.TAXI_OUT)
	var held := _grid.apply(BuildEdit.remove_object(west.object_id))
	assert_int(held.reason).is_equal(BuildResult.Reason.GATE_IN_USE)
	_flights.on_tick(_flights.state_start("X-d0", FlightSim.State.DEPARTED))
	assert_int(_flights.state_of("X-d0")).is_equal(FlightSim.State.DEPARTED)
	assert_bool(_grid.apply(BuildEdit.remove_object(west.object_id)).ok).is_true()


func test_a_batch_that_removes_two_gates_counts_both_as_gone() -> void:
	var west := _desk(_desk_west)
	var east := _desk(_desk_east)
	assert_str(_accept("X", 620)).is_equal("A")
	var edits: Array[BuildEdit] = [
		BuildEdit.remove_object(west.object_id), BuildEdit.remove_object(east.object_id)
	]
	var results := _grid.apply_batch(edits)
	print(
		(
			"batch: %s, %s; X at %s"
			% [results[0].ok, results[1].reason_text(), _flights.contract_of("X")["gate"]]
		)
	)
	assert_bool(results[0].ok).is_true()
	assert_int(results[1].reason).is_equal(BuildResult.Reason.GATE_FLIGHTS_STUCK)
	assert_str(_flights.contract_of("X")["gate"]).is_equal("B")
	assert_array(_gates.gate_ids()).is_equal(["B"])


func test_a_letter_a_running_contract_names_is_not_given_to_a_new_gate() -> void:
	var west := _desk(_desk_west)
	assert_str(_accept("X", 620)).is_equal("A")
	# The west gate is saved as B (a load), so only contract X still names A.
	var data := _gates.to_snapshot()
	data["gates"][0]["gate"] = "B"
	assert_bool(_gates.from_snapshot(data)).is_true()
	assert_bool(_desk(_desk_east).ok).is_true()
	print("gates after the load and a new desk: %s" % [_gates.gate_ids()])
	assert_array(_gates.gate_ids()).is_equal(["B", "C"])
	assert_int(_gates.bindings[0]["desk"]).is_equal(west.object_id)


func test_the_links_round_trip_a_snapshot_and_bad_ones_are_refused() -> void:
	var west := _desk(_desk_west)
	assert_bool(_desk(_desk_east).ok).is_true()
	var data: Dictionary = JSON.parse_string(JSON.stringify(_gates.to_snapshot()))
	var loaded := GateDesks.checked(data, _grid)
	assert_array(loaded["gates"]).is_equal(_gates.bindings)
	var exit_west := _grid.object_at(_exit_west)
	var bad := {
		"letter": {"gate": "a", "desk": west.object_id, "exit": exit_west},
		"desk": {"gate": "A", "desk": exit_west, "exit": exit_west},
		"exit": {"gate": "A", "desk": west.object_id, "exit": west.object_id},
		"keys": {"gate": "A", "desk": west.object_id},
	}
	for why: String in bad:
		var broken := data.duplicate(true)
		broken["gates"][0] = bad[why]
		var refused := GateDesks.checked(broken, _grid)
		print("%s: %s" % [why, refused.get("error", "accepted")])
		assert_bool(refused.has("error")).is_true()
	var twice := data.duplicate(true)
	twice["gates"][1]["exit"] = exit_west
	assert_str(GateDesks.checked(twice, _grid).get("error", "")).contains("used twice")
	var version := data.duplicate(true)
	# The version before the saved spurs (S7b) is refused: no migration.
	version["save_version"] = GateDesks.SAVE_VERSION - 1
	assert_bool(GateDesks.checked(version, _grid).has("error")).is_true()
	version["save_version"] = GateDesks.SAVE_VERSION + 1
	assert_bool(GateDesks.checked(version, _grid).has("error")).is_true()


func test_a_saved_set_the_links_would_not_make_is_refused() -> void:
	assert_bool(_desk(_desk_west).ok).is_true()
	var data := _gates.to_snapshot()
	# A desk with no saved gate that refresh() would link on load.
	var missing := data.duplicate(true)
	(missing["gates"] as Array).clear()
	# Desks built past the guard (as a hand-made save could hold them): one by
	# the entrance, out of every exit's reach, and one by a second north exit
	# whose stand overlaps gate A's.
	_grid.guard = Callable()
	var far := _desk(_desk_nowhere)
	var near_exit := _add_exit(_exit_near)
	var near := _desk(_exit_near + Vector2i(0, 3))
	_grid.guard = _gates.edit_problem
	assert_bool(far.ok and near.ok).is_true()
	var out_of_reach := data.duplicate(true)
	out_of_reach["gates"][0]["desk"] = far.object_id
	var overlapping := data.duplicate(true)
	(overlapping["gates"] as Array).append({"gate": "B", "desk": near.object_id, "exit": near_exit})
	var errors := {}
	for why: String in ["missing", "out_of_reach", "overlapping"]:
		var broken: Dictionary = {
			"missing": missing, "out_of_reach": out_of_reach, "overlapping": overlapping
		}[why]
		errors[why] = GateDesks.checked(broken, _grid).get("error", "accepted")
	print("set checks: %s" % [errors])
	assert_str(errors["missing"]).contains("no saved gate")
	assert_str(errors["out_of_reach"]).contains("out of its exit's reach")
	assert_str(errors["overlapping"]).contains("overlapping stands")
	# A control: the live set is accepted.
	assert_bool(GateDesks.checked(data, _grid).has("gates")).is_true()


func test_an_exit_built_by_a_desk_with_no_gate_never_links_an_overlapping_gate() -> void:
	var west := _desk(_desk_west)
	# Its exit goes (no flight is due), so the west desk has no gate.
	assert_bool(_grid.apply(BuildEdit.remove_object(_grid.object_at(_exit_west))).ok).is_true()
	assert_array(_gates.gate_ids()).is_empty()
	# A gate by a second north exit, 9 m west.
	_add_exit(_exit_near)
	assert_bool(_desk(_exit_near + Vector2i(0, 3)).ok).is_true()
	# The exit comes back within the west desk's reach. Its stand would overlap
	# the new gate's, so the west desk stays without a gate.
	var back := _grid.apply(BuildEdit.place_object(&"exit_door", _exit_west, 0))
	print("exit back: %s; bindings %s" % [back.ok, _gates.bindings])
	assert_bool(back.ok).is_true()
	assert_array(_gates.gate_ids()).is_equal(["A"])
	(
		assert_bool(
			_gates.bindings.any(func(b: Dictionary) -> bool: return b["desk"] == west.object_id)
		)
		. is_false()
	)
	for i in _gates.bindings.size():
		for j in range(i + 1, _gates.bindings.size()):
			var a := StandPlacement.for_exit(_grid, _gates.bindings[i]["exit"])
			var b := StandPlacement.for_exit(_grid, _gates.bindings[j]["exit"])
			assert_bool(GateDesks.stands_overlap(a, b)).is_false()


## Opens a north exit in the starter shell's wall at `cell`; its id.
func _add_exit(cell: Vector2i) -> int:
	assert_bool(_grid.apply(BuildEdit.remove_wall(cell, BuildGrid.Side.NORTH)).ok).is_true()
	var placed := _grid.apply(BuildEdit.place_object(&"exit_door", cell, 0))
	assert_bool(placed.ok).is_true()
	return placed.object_id


func test_the_refusal_spacing_is_the_least_whole_gap_that_clears_two_stands() -> void:
	var need := StandPlacement.EXIT_SPACING_CELLS
	var base := StandPlacement.make(1, 20.5, 112.0)
	var apart := StandPlacement.make(2, 20.5 + need, 112.0)
	var one_short := StandPlacement.make(3, 20.5 + need - 1, 112.0)
	print(
		(
			"spacing %d, overlap at %d: %s, at %d: %s"
			% [
				need,
				need,
				GateDesks.stands_overlap(base, apart),
				need - 1,
				GateDesks.stands_overlap(base, one_short)
			]
		)
	)
	assert_int(need).is_greater(0)
	assert_bool(GateDesks.stands_overlap(base, apart)).is_false()
	assert_bool(GateDesks.stands_overlap(base, one_short)).is_true()
