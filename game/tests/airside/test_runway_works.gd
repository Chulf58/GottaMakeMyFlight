class_name TestRunwayWorks
extends GdUnitTestSuite
## Runway upgrade works (Runway R9): 1-day Medium / 2-day Large durations,
## what they cost, which build tier opens them, what the card says when it
## refuses, and how the non-blocking works state is kept and saved.

var _sim: FlightSim
var _unlocks: BuildUnlocks
var _wallet: Wallet
var _spent: Array[int] = []


func before_test() -> void:
	_spent.clear()
	_sim = auto_free(FlightSim.new()) as FlightSim
	_sim.runway.size = PlaneClasses.SMALL
	_sim.open_airport()
	_unlocks = auto_free(BuildUnlocks.new()) as BuildUnlocks
	_wallet = Wallet.new(100000)
	_wallet.transaction.connect(
		func(amount: int, _category: int, _claimed: Dictionary, _tick: int) -> void:
			_spent.append(amount)
	)


func _tier(tier: int) -> void:
	var need: int = BuildUnlocks.TIERS[tier - 1]["passengers"]
	(
		assert_bool(
			_unlocks.from_snapshot(
				{"tier": tier, "made": need, "shown": [], "seen": [], "firsts": []}
			)
		)
		. is_true()
	)


func test_prices_ticks_and_tiers_are_the_ruled_ones() -> void:
	assert_int(PriceTable.runway_price(PlaneClasses.MEDIUM)).is_equal(9000)
	assert_int(PriceTable.runway_price(PlaneClasses.LARGE)).is_equal(40000)
	assert_int(PriceTable.runway_price(PlaneClasses.SMALL)).is_equal(PriceTable.NO_PRICE)
	assert_int(RunwayWorks.ticks(PlaneClasses.MEDIUM)).is_equal(28800)
	assert_int(RunwayWorks.ticks(PlaneClasses.LARGE)).is_equal(57600)
	assert_int(BuildUnlocks.runway_tier(PlaneClasses.MEDIUM)).is_equal(2)
	assert_int(BuildUnlocks.runway_tier(PlaneClasses.LARGE)).is_equal(3)
	assert_str(RunwayWorks.next_size(PlaneClasses.SMALL)).is_equal(PlaneClasses.MEDIUM)
	assert_str(RunwayWorks.next_size(PlaneClasses.MEDIUM)).is_equal(PlaneClasses.LARGE)
	assert_str(RunwayWorks.next_size(PlaneClasses.LARGE)).is_empty()


## Below the tier the card says what the tier asks for, in the unlock text the
## build menu uses, and nothing is charged or booked.
func test_locked_below_the_tier_with_the_requirement_text() -> void:
	var problem := RunwayWorks.problem(_sim, _unlocks, _wallet)
	print("tier 1, small runway: '%s'" % problem)
	assert_str(problem).is_equal(BuildUnlocks.requirement_text(2))
	assert_str(problem).contains("40% quality").contains("20 passengers")
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_equal(problem)
	assert_int(_wallet.balance).is_equal(100000)
	assert_bool(_sim.runway.works.scheduled()).is_false()
	# The large step needs tier 3: tier 2 is not enough.
	_tier(2)
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_empty()
	_sim.runway.size = PlaneClasses.MEDIUM
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_equal(
		BuildUnlocks.requirement_text(3)
	)
	_tier(3)
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_empty()


func test_a_wallet_short_of_the_price_refuses_and_keeps_its_money() -> void:
	_tier(2)
	_wallet = Wallet.new(8999)
	var problem := RunwayWorks.problem(_sim, _unlocks, _wallet)
	print("8999 for a 9000 upgrade: '%s'" % problem)
	assert_str(problem).is_equal("Not enough money: the medium runway works cost $9000")
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_equal(problem)
	assert_int(_wallet.balance).is_equal(8999)
	assert_bool(_sim.runway.works.scheduled()).is_false()
	# Control: exactly the price is enough.
	_wallet = Wallet.new(9000)
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_empty()
	assert_int(_wallet.balance).is_equal(0)


func test_buying_charges_the_price_once_and_books_the_works() -> void:
	_tier(2)
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_empty()
	assert_int(_wallet.balance).is_equal(100000 - 9000)
	assert_array(_spent).is_equal([-9000])
	var works := _sim.runway.works
	assert_bool(works.scheduled()).is_true()
	assert_str(works.target).is_equal(PlaneClasses.MEDIUM)
	assert_int(works.start).is_equal(_sim.tick)
	assert_int(works.finish - works.start).is_equal(28800)
	assert_array(works.fixed_bookings()).is_empty()
	# Booked, not built: the runway stays small until the works end.
	assert_str(_sim.runway.size).is_equal(PlaneClasses.SMALL)
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_equal(RunwayWorks.BOOKED_TEXT)
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_equal(RunwayWorks.BOOKED_TEXT)
	assert_int(_wallet.balance).is_equal(100000 - 9000)


func test_the_largest_runway_has_no_upgrade() -> void:
	_tier(3)
	_sim.runway.size = PlaneClasses.LARGE
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_equal(RunwayWorks.LARGEST_TEXT)


func test_a_missing_unlock_gate_refuses_loudly() -> void:
	assert_str(RunwayWorks.problem(_sim, null, _wallet)).is_equal(BuildUnlocks.NOT_WIRED_TEXT)


func test_the_works_state_round_trips_and_refuses_bad_data() -> void:
	var works := RunwayWorks.new()
	assert_dict(works.to_snapshot()).is_equal({"target": "", "start": -1, "finish": -1})
	works.begin(PlaneClasses.LARGE, 5000)
	var data := JSON.parse_string(JSON.stringify(works.to_snapshot())) as Dictionary
	var again := RunwayWorks.new()
	assert_bool(again.from_snapshot(data)).is_true()
	assert_str(again.target).is_equal(PlaneClasses.LARGE)
	assert_int(again.start).is_equal(5000)
	assert_int(again.finish).is_equal(62600)
	var bad := [
		{"target": "huge", "start": 1, "finish": 2},
		{"target": "medium", "start": 5, "finish": 5},
		{"target": "medium", "start": -1, "finish": -1},
		{"target": "", "start": 3, "finish": -1},
		{"target": "", "start": 3, "finish": 10},
		{"target": "medium", "start": 1},
		{"target": "medium", "start": 1, "finish": 2, "extra": 1},
	]
	for one: Dictionary in bad:
		(
			assert_str(RunwayWorks.new().snapshot_problem(one))
			. override_failure_message(str(one))
			. is_not_empty()
		)
	var refuse := func() -> void: assert_bool(RunwayWorks.new().from_snapshot(bad[0])).is_false()
	assert_error(refuse).is_push_error(
		"RunwayWorks.from_snapshot: target must be one of %s or empty" % [RunwayWorks.TICKS.keys()]
	)


## The runway switches size and clears the works cleanly on the tick they end,
## and fixed_bookings() stays empty throughout (non-blocking works).
func test_settle_switches_the_size_and_clears_works_at_the_end() -> void:
	var runway := Runway.new(PlaneClasses.SMALL)
	var seen: Array[String] = []
	var done: Array[String] = []
	runway.size_changed.connect(func(size: String) -> void: seen.append(size))
	runway.works_done.connect(func(size: String) -> void: done.append(size))
	runway.works.begin(PlaneClasses.MEDIUM, 1000)
	var end_tick := 1000 + GameCalendar.TICKS_PER_DAY
	assert_int(runway.works.finish).is_equal(end_tick)
	assert_array(runway.works.fixed_bookings()).is_empty()
	assert_bool(runway.settle(end_tick - 1)).is_false()
	assert_str(runway.size).is_equal(PlaneClasses.SMALL)
	assert_bool(runway.settle(end_tick)).is_true()
	assert_str(runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_array(seen).is_equal([PlaneClasses.MEDIUM])
	assert_array(done).is_equal([PlaneClasses.MEDIUM])
	assert_bool(runway.works.scheduled()).is_false()
	assert_int(runway.works.start).is_equal(RunwayWorks.NO_TICK)
	assert_int(runway.works.finish).is_equal(RunwayWorks.NO_TICK)
	assert_array(runway.works.fixed_bookings()).is_empty()


## Once the works end, the next upgrade can be bought right away without waiting
## for any hold window.
func test_a_second_upgrade_can_be_bought_immediately_after_works_finish() -> void:
	_tier(3)
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_empty()
	_sim.on_tick(_sim.runway.works.finish)
	assert_str(_sim.runway.size).is_equal(PlaneClasses.MEDIUM)
	assert_int(_sim.runway.works.start).is_equal(RunwayWorks.NO_TICK)
	assert_str(RunwayWorks.problem(_sim, _unlocks, _wallet)).is_empty()
	assert_str(RunwayWorks.buy(_sim, _unlocks, _wallet)).is_empty()
	assert_str(_sim.runway.works.target).is_equal(PlaneClasses.LARGE)
	assert_int(_sim.runway.works.finish - _sim.runway.works.start).is_equal(57600)
	assert_int(_wallet.balance).is_equal(100000 - 9000 - 40000)


## After midnight on the completion day of a 1-day Medium upgrade, the start
## day is in the past (ahead < 0) so schedule_text names Day 1 instead of
## printing "started at 12:00 and end at 12:00".
func test_schedule_text_shows_start_day_after_midnight() -> void:
	var works := RunwayWorks.new()
	var noon_day1 := GameCalendar.tick_at(0, 12 * 60, 0)
	works.begin(PlaneClasses.MEDIUM, noon_day1)
	assert_str(RunwayWorks.schedule_text(works, noon_day1, 0)).is_equal(
		"Works on the medium runway start at 12:00 and end tomorrow at 12:00"
	)
	var morning_day2 := GameCalendar.tick_at(1, 8 * 60, 0)
	assert_str(RunwayWorks.schedule_text(works, morning_day2, 0)).is_equal(
		"Works on the medium runway started on Day 1 at 12:00 and end at 12:00"
	)
