class_name TestRunwayCard
extends GdUnitTestSuite
## The runway upgrade card (Runway R9): the size and the next step, what stops
## the upgrade, the Upgrade button and the works' start and end once bought.

var _sim: FlightSim
var _unlocks: BuildUnlocks
var _finances: Finances
var _card: RunwayCard


func before_test() -> void:
	_sim = auto_free(FlightSim.new()) as FlightSim
	_sim.runway.size = PlaneClasses.SMALL
	_sim.open_airport()
	_unlocks = auto_free(BuildUnlocks.new()) as BuildUnlocks
	_finances = auto_free(Finances.new()) as Finances
	_finances.wallet.credit(30000, Wallet.Category.OPENING)
	_card = auto_free(RunwayCard.new()) as RunwayCard
	_card.flights = _sim
	_card.unlocks = _unlocks
	_card.finances = _finances
	add_child(_card)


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


func test_locked_the_card_says_what_the_tier_asks_for_and_the_button_is_off() -> void:
	_card.open()
	print(_card.card_text())
	assert_str(_card.card_text()).contains("Small runway, 384 m")
	assert_str(_card.card_text()).contains("Next: Medium runway, 576 m, $9000, works take 1 day")
	assert_str(_card.problem_text()).is_equal(BuildUnlocks.requirement_text(2))
	assert_bool(_card.upgrade_button().disabled).is_true()
	assert_str(_card.schedule_text()).is_empty()


func test_unlocked_and_funded_the_button_buys_and_the_card_shows_the_works() -> void:
	_tier(2)
	_card.open()
	assert_str(_card.problem_text()).is_empty()
	assert_bool(_card.upgrade_button().disabled).is_false()
	_card.upgrade_button().pressed.emit()
	print(_card.card_text())
	assert_int(_finances.wallet.balance).is_equal(30000 - 9000)
	assert_bool(_sim.runway.works.scheduled()).is_true()
	var works := _sim.runway.works
	(
		assert_str(_card.schedule_text())
		. is_equal(
			(
				"Works on the medium runway start %s and end %s"
				% [
					"at " + GameCalendar.clock_text(works.start, 0),
					"tomorrow at " + GameCalendar.clock_text(works.finish, 0),
				]
			)
		)
	)
	# One upgrade at a time: the button and the next-step line are gone.
	assert_bool(_card.upgrade_button().visible).is_false()
	assert_str(_card.card_text()).not_contains("Next:")


func test_a_short_wallet_shows_the_price_and_keeps_the_button_off() -> void:
	_tier(2)
	_finances.wallet.spend(30000 - 8999, Wallet.Category.BUILD)
	_card.open()
	assert_str(_card.problem_text()).is_equal(RunwayWorks.short_text(PlaneClasses.MEDIUM))
	assert_bool(_card.upgrade_button().disabled).is_true()


func test_the_card_follows_the_size_when_the_works_end() -> void:
	_tier(2)
	_card.open()
	_card.upgrade_button().pressed.emit()
	_sim.on_tick(_sim.runway.works.finish)
	assert_str(_card.card_text()).contains("Medium runway, 576 m")
	assert_str(_card.schedule_text()).is_empty()
	assert_str(_card.card_text()).contains("Next: Large runway, 768 m, $40000, works take 2 days")


func test_next_line_and_large_schedule_format_days_cleanly() -> void:
	assert_str(RunwayCard.next_line(PlaneClasses.MEDIUM)).is_equal(
		"Next: Medium runway, 576 m, $9000, works take 1 day"
	)
	assert_str(RunwayCard.next_line(PlaneClasses.LARGE)).is_equal(
		"Next: Large runway, 768 m, $40000, works take 2 days"
	)
	_tier(3)
	_finances.wallet.credit(30000, Wallet.Category.OPENING)
	_sim.runway.size = PlaneClasses.MEDIUM
	_card.open()
	_card.upgrade_button().pressed.emit()
	var works := _sim.runway.works
	assert_str(_card.schedule_text()).is_equal(
		(
			"Works on the large runway start at %s and end on Day 3 at %s"
			% [GameCalendar.clock_text(works.start, 0), GameCalendar.clock_text(works.finish, 0)]
		)
	)
	# Post-midnight on Day 2 of a 1-day Medium upgrade, start names Day 1.
	var med := _sim.runway.works
	med.clear()
	_sim.runway.size = PlaneClasses.SMALL
	_sim.on_tick(GameCalendar.tick_at(0, 12 * 60, 0))
	med.begin(PlaneClasses.MEDIUM, _sim.tick)
	_sim.on_tick(GameCalendar.tick_at(1, 8 * 60, 0))
	_card.open()
	assert_str(_card.schedule_text()).is_equal(
		"Works on the medium runway started on Day 1 at 12:00 and end at 12:00"
	)
