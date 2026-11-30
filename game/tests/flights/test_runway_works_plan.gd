class_name TestRunwayWorksPlan
extends GdUnitTestSuite
## Where runway works go in the timetable and what they do to it (Runway R9;
## ruling runway-upgrade-works-wait-for-a-timetable-gap-passengers-per-plane-
## class, design section 7): the first gap long enough is verified against the
## day's bookings, then protected as a fixed booking, so an offer that would
## use the runway during the works is refused and no plane already planned
## changes. While the airport is closed nothing flies, so the works apply at
## once.

## Departs 08:30 on day 0: its arrival uses the runway at about 06:20.
const EARLY_MINUTE := 8 * 60 + 30

var _sim: FlightSim


func before_test() -> void:
	_sim = _open_sim()


## A small-runway sim with two gates, so two flights arriving close together
## do not clash at the gate: any refusal in these cases is the runway's.
func _open_sim() -> FlightSim:
	var sim := auto_free(FlightSim.new()) as FlightSim
	sim.runway.size = PlaneClasses.SMALL
	sim.gate_source = func() -> Array[String]: return ["C", "D"]
	sim.open_airport()
	return sim


func _terms(id: String, minute: int) -> Dictionary:
	var terms := TestFlightContracts.terms(id, minute)
	terms["plane_size"] = PlaneClasses.SMALL
	terms["booked_passengers"] = PlaneClasses.passenger_range(PlaneClasses.SMALL)[0]
	return terms


## The runway-block bookings of day `day`'s plan, from the sim's own planner.
func _runway_bookings(day: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var block := GroundPlanner.runway_rect(PlaneClasses.LARGE)
	var plans: Dictionary = _sim._day_plan(day)
	for id: String in plans:
		for booking: Dictionary in plans[id]["bookings"]:
			if (booking["rect"] as Rect2).intersects(block):
				out.append(booking)
	return out


func test_with_nothing_booked_the_works_start_at_once() -> void:
	assert_int(_sim.works_start(PlaneClasses.MEDIUM)).is_equal(_sim.tick)


## Works start at the current tick even when daily flights already occupy the
## runway, and take 1 day (Medium) or 2 days (Large) without booking it.
func test_works_start_immediately_even_when_daily_flights_are_booked() -> void:
	assert_bool(_sim.accept_contract(_terms("A", EARLY_MINUTE))).is_true()
	var busy := _runway_bookings(0)
	assert_array(busy).is_not_empty()
	assert_int(_sim.works_start(PlaneClasses.MEDIUM)).is_equal(_sim.tick)
	assert_int(_sim.works_start(PlaneClasses.LARGE)).is_equal(_sim.tick)
	assert_bool(_sim.start_works(PlaneClasses.MEDIUM)).is_true()
	assert_int(_sim.runway.works.start).is_equal(_sim.tick)
	assert_int(_sim.runway.works.finish).is_equal(_sim.tick + GameCalendar.TICKS_PER_DAY)
	assert_array(_sim.runway.works.fixed_bookings()).is_empty()


## Non-blocking works do not close the runway: offers during construction are
## still accepted and daily flights land and depart normally over the 1-day
## (Medium) and 2-day (Large) windows.
func test_offers_and_flights_keep_operating_during_works() -> void:
	assert_bool(_sim.accept_contract(_terms("A", EARLY_MINUTE))).is_true()
	assert_bool(_sim.start_works(PlaneClasses.MEDIUM)).is_true()
	var offer_b := _terms("B", EARLY_MINUTE + 120)
	assert_str(_sim.accept_problem(offer_b)).is_empty()
	assert_bool(_sim.accept_contract(offer_b)).is_true()
	assert_array(_sim.contract_ids()).is_equal(["A", "B"])
	var finish_med := _sim.runway.works.finish
	var prune_a := FlightTimetable.prune_tick(
		FlightTimetable.starts_for(_sim.contract_of("A"), 0, 0)
	)
	var prune_b := FlightTimetable.prune_tick(
		FlightTimetable.starts_for(_sim.contract_of("B"), 0, 0)
	)
	assert_int(prune_b).is_less(finish_med)
	_sim.on_tick(FlightTimetable.issue_tick(_sim.contract_of("A"), 0, 0))
	_sim.on_tick(FlightTimetable.issue_tick(_sim.contract_of("B"), 0, 0))
	assert_array(_sim.flight_ids()).is_equal(["A-d0", "B-d0"])
	_sim.on_tick(prune_a)
	_sim.on_tick(prune_b)
	assert_int(_sim.to_snapshot()["landed"].size()).is_equal(2)
	assert_bool(_sim.runway.works.scheduled()).is_true()
	assert_str(_sim.runway.size).is_equal(PlaneClasses.SMALL)
	_sim.on_tick(finish_med)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_bool(_sim.start_works(PlaneClasses.LARGE)).is_true()
	var finish_large := _sim.runway.works.finish
	assert_int(finish_large - finish_med).is_equal(GameCalendar.TICKS_PER_DAY * 2)
	_sim.on_tick(FlightTimetable.issue_tick(_sim.contract_of("A"), 1, 0))
	assert_bool(_sim.flight_ids().has("A-d1")).is_true()
	_sim.on_tick(finish_large)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.LARGE)


func test_booking_the_works_changes_no_plane_already_planned() -> void:
	assert_bool(_sim.accept_contract(_terms("A", EARLY_MINUTE))).is_true()
	assert_bool(_sim.accept_contract(_terms("C", EARLY_MINUTE + 240))).is_true()
	var before := {}
	for id in _sim.flight_ids():
		before[id] = _sim.taxi_plan(id)
	assert_bool(_sim.start_works(PlaneClasses.MEDIUM)).is_true()
	assert_array(before.keys()).is_not_empty()
	for id: String in before:
		assert_dict(_sim.taxi_plan(id)).is_equal(before[id])


func test_the_size_switches_when_the_works_end_and_not_before() -> void:
	assert_bool(_sim.start_works(PlaneClasses.MEDIUM)).is_true()
	var finish := _sim.runway.works.finish
	var medium := _terms("M", 12 * 60)
	medium["plane_size"] = PlaneClasses.MEDIUM
	medium["booked_passengers"] = PlaneClasses.passenger_range(PlaneClasses.MEDIUM)[0]
	_sim.on_tick(finish - 1)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.SMALL)
	assert_str(_sim.accept_problem(medium)).is_equal("the runway is too short for a medium plane")
	_sim.on_tick(finish)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_str(_sim.accept_problem(medium)).is_empty()
	assert_bool(_sim.runway.works.scheduled()).is_false()


## Nothing flies while the airport is closed, so the works apply at once: the
## size changes on the spot and no works are booked.
func test_the_works_apply_at_once_while_the_airport_is_closed() -> void:
	var closed := auto_free(FlightSim.new()) as FlightSim
	closed.runway.size = PlaneClasses.SMALL
	assert_int(closed.opened_tick).is_equal(-1)
	assert_int(closed.works_start(PlaneClasses.MEDIUM)).is_equal(closed.tick)
	assert_bool(closed.start_works(PlaneClasses.MEDIUM)).is_true()
	assert_str(closed.runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_bool(closed.runway.works.scheduled()).is_false()
	assert_int(closed.runway.works.fixed_bookings().size()).is_equal(0)


func test_works_that_do_not_grow_the_runway_are_refused() -> void:
	var refuse := func() -> void: assert_bool(_sim.start_works(PlaneClasses.SMALL)).is_false()
	assert_error(refuse).is_push_error(
		"FlightSim.start_works: the runway is small and the works build small"
	)
	assert_bool(_sim.runway.works.scheduled()).is_false()


## Bookings that end at 100.2 and start at 1300.25 leave 1200.05 ticks, enough for
## 1200 ticks from 100.2 but not from the whole tick 101 the works must start on:
## the start is rounded up before the stretch is verified, so the works move past
## the second booking instead of overlapping it.
func test_a_fractional_gap_too_short_once_rounded_up_is_not_used() -> void:
	var plans := FlightPlans.new()
	var world := {
		"epoch": 0,
		"contracts": [],
		"start_day": 0,
		"next_day": {},
		"ended": {},
		"reserving": {},
		"flights": [],
		"landed": [],
		"grounds": {},
		"works":
		[
			GroundPlanner.works_booking(0.2, 100.0),
			GroundPlanner.works_booking(1300.25, 100.0),
		],
	}
	var start := plans.works_start(world, 0, 1200)
	print("works start %d" % start)
	assert_int(start).is_equal(1401)
	var works := GroundPlanner.works_booking(float(start), 1200.0)
	for booking: Dictionary in world["works"]:
		assert_bool(GroundPlanner.clash(booking, works)).is_false()


## Once the works end they clear immediately, so the next upgrade can start
## right away on that tick.
func test_a_second_upgrade_starts_right_after_the_first_finishes() -> void:
	assert_bool(_sim.start_works(PlaneClasses.MEDIUM)).is_true()
	var finish := _sim.runway.works.finish
	_sim.on_tick(finish)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_bool(_sim.runway.works.scheduled()).is_false()
	assert_int(_sim.runway.works.start).is_equal(RunwayWorks.NO_TICK)
	assert_bool(_sim.start_works(PlaneClasses.LARGE)).is_true()
	assert_int(_sim.runway.works.start).is_equal(finish)
	assert_int(_sim.runway.works.finish).is_equal(finish + GameCalendar.TICKS_PER_DAY * 2)
