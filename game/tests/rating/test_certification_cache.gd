class_name TestCertificationCache
extends GdUnitTestSuite
## Regression coverage for AirportCertification.evaluate_live() and
## BaggageSim.has_ready_bag_room() cache interaction on bag room completion.


func before_test() -> void:
	DemoMode.clear_override()


func after_test() -> void:
	DemoMode.clear_override()


func test_bag_room_built_unlocks_star3_immediately_and_max_star_short_circuits() -> void:
	var clock: SimClock = auto_free(SimClock.new())
	var flights: FlightSim = auto_free(FlightSim.new())
	var grid := BuildGrid.new()
	var bags: BaggageSim = auto_free(BaggageSim.new())
	bags.bind(clock, flights, grid)

	var rating: AirportRating = auto_free(AirportRating.new())
	for _i in 40:
		rating.record_passenger(0, true, PassengerSim.MOOD_MAX)
	var unlocks: BuildUnlocks = auto_free(BuildUnlocks.new())
	unlocks.manual = true
	for _i in 200:
		unlocks.note_made()
	var finances: Finances = auto_free(Finances.new())
	flights.open_airport()

	var cert: AirportCertification = auto_free(AirportCertification.new())
	cert.bind(flights, rating, null, bags, unlocks, finances, clock)
	cert.record_departure(PlaneClasses.MEDIUM)
	(
		cert
		. evaluate(
			{
				"opened": true,
				"made_total": 200,
				"rating_stars": rating.stars(),
				"made_ratio": 1.0,
				"has_security_lane": true,
				"has_bag_room": false,
			},
			false
		)
	)
	assert_int(cert.earned_star()).is_equal(2)

	# Without a ready bag room, tick evaluation does not award 3★.
	clock.ticked.emit(1)
	assert_int(cert.earned_star()).is_equal(2)

	# Build a ready bag room on the grid; cached has_ready_bag_room invalidates and 3★ unlocks.
	BagRoomKit.add(grid)
	assert_bool(bags.has_ready_bag_room()).is_true()
	clock.ticked.emit(2)
	assert_int(cert.earned_star()).is_equal(3)

	# Once 5★ is earned, evaluate_live short-circuits cleanly.
	cert.record_departure(PlaneClasses.LARGE)
	for _i in 700:
		unlocks.note_made()
	clock.ticked.emit(3)
	assert_int(cert.earned_star()).is_equal(5)
	assert_array(cert.evaluate_live()).is_empty()
