class_name TestFlightOccurrences
extends GdUnitTestSuite
## Daily occurrences: issued two hours ahead of their first state, named
## <contract>-d<day> after their departure day, pruned an hour after they
## depart, and still answered for after pruning.

var _sim: FlightSim
var _added: Array[Vector2i] = []
var _added_ids: Array[String] = []
var _most_live := 0


func before_test() -> void:
	_added.clear()
	_added_ids.clear()
	_most_live = 0
	_sim = auto_free(FlightSim.new()) as FlightSim
	_sim.occurrence_added.connect(_on_added)
	# A FlightSim starts closed; these cases are about an open airport.
	_sim.open_airport()


func _on_added(id: String) -> void:
	_added.append(Vector2i(_sim.tick, _added_ids.size()))
	_added_ids.append(id)


## Feeds the sim every tick up to `target`, as the clock would.
func _run_to(target: int) -> void:
	for t in range(_sim.tick + 1, target + 1):
		_sim.on_tick(t)
		_most_live = maxi(_most_live, _sim.flight_ids().size())


## 21:00 on day 0, the last departure the quiet night allows, is tick 18000.
## Its medium occurrence starts at 15120, is issued at 12860, and departs at 18000
## (DEPARTED at 19240), all on its departure day.
func test_the_last_departure_of_the_day_runs_under_its_departure_day() -> void:
	var first := (
		18000
		- FlightTimetable.departure_offset(TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS)
	)
	var issued := 18000 - FlightTimetable.issue_lead(TestFlightContracts.terms("LAST", 1260))
	var ended := (
		first
		+ FlightTimetable.reserved_ticks(
			TaxiTimes.BASE, PlaneClasses.MEDIUM, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
		)
	)
	assert_bool(_sim.accept_contract(TestFlightContracts.terms("LAST", 1260))).is_true()
	_run_to(issued - 1)
	assert_array(_added_ids).is_empty()
	_run_to(issued)
	assert_array(_added_ids).is_equal(["LAST-d0"])
	assert_int(_added[0].x).is_equal(issued)
	assert_int(_sim.state_start("LAST-d0", FlightSim.State.SCHEDULED)).is_equal(first)
	var pushback := _sim.state_start("LAST-d0", FlightSim.State.PUSHBACK)
	assert_int(pushback).is_equal(18000)
	assert_int(GameCalendar.day_of(pushback, 0)).is_equal(0)
	assert_int(GameCalendar.day_of(ended, 0)).is_equal(0)
	assert_str(GameCalendar.clock_text(pushback, 0)).is_equal("21:00")
	var starts := FlightSim.schedule_starts(
		first, TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
	)
	_run_to((starts[FlightSim.State.BOARDING] + starts[FlightSim.State.DOORS_CLOSED]) / 2)
	assert_int(_sim.state_of("LAST-d0")).is_equal(FlightSim.State.BOARDING)
	_run_to(ended)
	assert_int(_sim.state_of("LAST-d0")).is_equal(FlightSim.State.DEPARTED)
	assert_array(_added_ids).is_equal(["LAST-d0"])


func test_a_departed_occurrence_is_pruned_an_hour_later_and_still_answers() -> void:
	_sim.accept_contract(TestFlightContracts.terms("LAST", 1260))
	# Departed at 19240, so dropped at 20440.
	var pruned := (
		18000
		- FlightTimetable.departure_offset(TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS)
		+ FlightTimetable.reserved_ticks(
			TaxiTimes.BASE, PlaneClasses.MEDIUM, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
		)
		+ FlightTimetable.PRUNE_AFTER_TICKS
	)
	_run_to(pruned - 1)
	assert_array(_sim.flight_ids()).is_equal(["LAST-d0"])
	var window := _sim.boarding_window("LAST-d0")
	_run_to(pruned)
	assert_array(_sim.flight_ids()).is_empty()
	assert_int(_sim.state_of("LAST-d0")).is_equal(FlightSim.State.DEPARTED)
	assert_bool(_sim.is_doors_closed("LAST-d0")).is_true()
	assert_that(_sim.boarding_window("LAST-d0")).is_equal(window)
	assert_int(_sim.doors_close_tick("LAST-d0")).is_equal(window.y)
	assert_float(_sim.phase_progress("LAST-d0", float(pruned))).is_equal(1.0)
	assert_str(_sim.flight_contract_id("LAST-d0")).is_equal("LAST")


func test_only_issued_canonical_ids_are_answered() -> void:
	_sim.accept_contract(TestFlightContracts.terms("LAST", 1260))
	_run_to(24440)
	for id in ["LAST-d1", "LAST-d2", "LAST-d00", "LAST-d", "OTHER-d0", "LAST-d0x"]:
		assert_int(_sim.state_of(id)).override_failure_message(id).is_equal(-1)
		assert_bool(_sim.is_doors_closed(id)).is_false()
		assert_str(_sim.flight_contract_id(id)).is_equal("")


## Two contracts over four days: one live occurrence each at most, issued in
## time order, and the save does not grow.
func test_several_days_run_without_growing_state() -> void:
	_sim.accept_contract(TestFlightContracts.terms("AM", 515))
	_sim.accept_contract(TestFlightContracts.terms("PM", 915))
	_run_to(GameCalendar.TICKS_PER_DAY)
	var day_one_size := JSON.stringify(_sim.to_snapshot()).length()
	_run_to(4 * GameCalendar.TICKS_PER_DAY)
	assert_array(_added_ids).is_equal(
		["AM-d0", "PM-d0", "AM-d1", "PM-d1", "AM-d2", "PM-d2", "AM-d3", "PM-d3", "AM-d4"]
	)
	for i in range(1, _added.size()):
		assert_int(_added[i].x).is_greater(_added[i - 1].x)
	assert_int(_most_live).is_equal(1)
	assert_array(_sim.flight_ids()).is_equal(["AM-d4"])
	var snapshot := _sim.to_snapshot()
	assert_int(snapshot["flights"].size()).is_equal(1)
	assert_int(snapshot["next_day"].size()).is_equal(2)
	assert_int(snapshot["landed"].size()).is_equal(2)
	# Only the digit counts grow: the tick and the twelve start ticks of the live
	# flight and of each of yesterday's two landed ones (kept since flight save
	# version 9) gain one digit each at most.
	assert_int(JSON.stringify(snapshot).length()).is_less_equal(day_one_size + 1 + 3 * 12)


## flight_at_gate holds each day's occurrence from SCHEDULED until it departs
## (PlaneView also draws the sky lead-in before and the climb-out after).
func test_flight_at_gate_follows_each_days_occurrence() -> void:
	_sim.accept_contract(TestFlightContracts.terms("AM", 515))
	assert_array(_sim.flight_ids()).is_equal(["AM-d0"])
	assert_str(_sim.flight_at_gate("C")).is_equal("")
	var first := (
		GameCalendar.tick_at(0, 515, 0)
		- FlightTimetable.departure_offset(TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS)
	)
	var ended := (
		first
		+ FlightTimetable.reserved_ticks(
			TaxiTimes.BASE, PlaneClasses.MEDIUM, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
		)
	)
	_run_to(first)
	assert_str(_sim.flight_at_gate("C")).is_equal("AM-d0")
	_run_to(ended - 1)
	assert_str(_sim.flight_at_gate("C")).is_equal("AM-d0")
	_run_to(ended)
	assert_str(_sim.flight_at_gate("C")).is_equal("")
	_run_to(first + GameCalendar.TICKS_PER_DAY)
	assert_str(_sim.flight_at_gate("C")).is_equal("AM-d1")
	assert_str(_sim.flight_at_gate("A")).is_equal("")


func test_the_bootstrap_flight_holds_gate_c() -> void:
	_sim.add_default_flight()
	assert_str(_sim.flight_at_gate(FlightSim.DEFAULT_GATE)).is_equal(FlightSim.DEFAULT_ID)
	_run_to(FlightTimetable.reserved_ticks())
	assert_str(_sim.flight_at_gate(FlightSim.DEFAULT_GATE)).is_equal("")
	assert_array(_sim.flight_ids()).is_equal([FlightSim.DEFAULT_ID])


## A tick that jumps past several issue ticks issues them oldest first.
func test_a_jump_issues_overdue_occurrences_in_time_order() -> void:
	_sim.accept_contract(TestFlightContracts.terms("PM", 860))
	_sim.accept_contract(TestFlightContracts.terms("AM", 515))
	assert_array(_added_ids).is_equal(["AM-d0"])
	_sim.on_tick(2 * GameCalendar.TICKS_PER_DAY)
	assert_array(_added_ids).is_equal(["AM-d0", "PM-d0", "AM-d1", "PM-d1", "AM-d2"])
	assert_array(_sim.flight_ids()).is_equal(["AM-d2"])
	assert_int(_sim.state_of("PM-d1")).is_equal(FlightSim.State.DEPARTED)


## flight_ids() is in timetable order whatever order flights were added in.
func test_flights_are_listed_by_first_start_then_id() -> void:
	var after := (
		GameCalendar.tick_at(0, 515, 0)
		- FlightTimetable.departure_offset(TaxiTimes.BASE, -1, FlightSim.MEDIUM_DEBOARDING_TICKS)
		+ FlightTimetable.reserved_ticks(
			TaxiTimes.BASE, PlaneClasses.MEDIUM, -1, FlightSim.MEDIUM_DEBOARDING_TICKS
		)
	)
	assert_bool(_sim.add_flight("LATER", FlightSim.schedule_starts(after + 900))).is_true()
	assert_bool(_sim.add_flight("SOONER", FlightSim.schedule_starts(after))).is_true()
	assert_bool(_sim.add_flight("ALSO", FlightSim.schedule_starts(after))).is_true()
	assert_bool(_sim.accept_contract(TestFlightContracts.terms("AM", 515))).is_true()
	assert_array(_sim.flight_ids()).is_equal(["AM-d0", "ALSO", "SOONER", "LATER"])
