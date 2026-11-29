class_name TestOfferPanelChoice
extends GdUnitTestSuite
## The three offer cards read as a choice (decision airline-offers-stay-accept-
## many-the-three-offer-cards-read-a): each card says plainly whether it fits
## the gates now or needs another gate, and shows its daily earnings (booked
## passengers times the fee per passenger), so the three compare at a glance.
## The fit and earnings lines sit directly under the airline and destination.

const HUD_THEME := preload("res://ui/hud_theme.tres")

var _port: SubViewport
var _desk: OfferDesk
var _sim: FlightSim
var _panel: OfferPanel


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_desk = OfferDesk.new()
	_desk.runway = Runway.new(PlaneClasses.LARGE)
	_sim = FlightSim.new()
	_sim.open_airport()
	_port.add_child(_desk)
	_port.add_child(_sim)
	# 11:00, 12:00 (clashes with 11:00 at the one gate) and 21:00, each with its
	# own passengers and fee so the earnings differ from card to card.
	var offers := TestOfferBoard.day_records(0, [660, 720, 1260])
	var terms := [[6, 50], [8, 64], [8, 60]]
	for i in offers.size():
		offers[i]["booked_passengers"] = terms[i][0]
		offers[i]["fee_per_passenger"] = terms[i][1]
	assert_bool(_desk.board.from_snapshot(TestOfferBoard.save_of(offers))).is_true()
	_panel = OfferPanel.new()
	_panel.desk = _desk
	_panel.flights = _sim
	_port.add_child(_panel)
	_panel.open()


func after_test() -> void:
	_port.free()


func test_daily_earnings_are_passengers_times_the_fee() -> void:
	var offer := TestOfferBoard.record("O0N9", 0, 600)
	offer["booked_passengers"] = 8
	offer["fee_per_passenger"] = 60
	assert_int(OfferPanel.daily_earnings(offer)).is_equal(480)
	assert_str(OfferPanel.earnings_text(offer)).is_equal("$480 a day")


func test_each_card_shows_its_own_daily_earnings() -> void:
	var expected := {"O0N1": "$300 a day", "O0N2": "$512 a day", "O0N3": "$480 a day"}
	for id in _panel.card_ids():
		print("%s earnings line '%s'" % [id, _panel.earnings_text_of(id)])
		assert_str(_panel.earnings_text_of(id)).is_equal(expected[id])
		assert_str(_panel.card_text(id)).contains(expected[id])


func test_a_fitting_card_says_it_fits_now_in_the_good_look() -> void:
	assert_str(OfferPanel.FITS_TEXT).is_equal("Fits your gates now")
	for id in _panel.card_ids():
		assert_str(_panel.fit_text(id)).is_equal(OfferPanel.FITS_TEXT)
		assert_str(_panel.fit_label(id).theme_type_variation).is_equal("HudGoodText")


## An existing 11:00 contract leaves 12:00 clashing at the one gate while a
## second gate would take it; 21:00 still fits. The clashing card says it needs
## another gate in the problem look, and its earnings stay on the card.
func test_a_clashing_card_says_it_needs_another_gate() -> void:
	_panel.close()
	assert_bool(_sim.accept_contract(TestFlightContracts.terms("EXISTING", 660))).is_true()
	_panel.open()
	assert_str(OfferPanel.NEEDS_GATE_TEXT).is_equal("Needs another gate")
	assert_str(_panel.fit_text("O0N2")).is_equal(OfferPanel.NEEDS_GATE_TEXT)
	assert_str(_panel.fit_label("O0N2").theme_type_variation).is_equal("HudProblemText")
	assert_str(_panel.fit_text("O0N3")).is_equal(OfferPanel.FITS_TEXT)
	assert_str(_panel.earnings_text_of("O0N2")).is_equal("$512 a day")


## Fit and earnings are the two lines under the title, so the cards compare by
## reading down the same two rows.
func test_the_fit_and_earnings_lines_follow_the_title() -> void:
	for id in _panel.card_ids():
		var lines := _panel.card_text(id).split("\n")
		var offer := _desk.board.offer_of(id)
		assert_str(lines[0]).is_equal("%s to %s" % [offer["airline"], offer["destination"]])
		assert_str(lines[1]).is_equal(_panel.fit_text(id))
		assert_str(lines[2]).is_equal(OfferPanel.earnings_text(offer))
		var labels := OfferTraits.card_labels(offer["traits"])
		assert_str(lines[3]).is_equal(labels[0])
		var after := 4 if labels[1] == "" else 5
		assert_str(lines[after]).starts_with("Departs ")


## The fit and earnings share the Verdict container right under the title.
func test_the_fit_and_earnings_share_one_row() -> void:
	for id in _panel.card_ids():
		var fit := _panel.fit_label(id)
		var earnings := _panel.earnings_label(id)
		assert_object(fit.get_parent()).is_same(earnings.get_parent())
		assert_bool(_panel.card(id).is_ancestor_of(fit)).is_true()


func test_the_new_lines_fit_the_card_text_width() -> void:
	var label := Label.new()
	label.theme = HUD_THEME
	label.theme_type_variation = &"HudSmall"
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	assert_int(size).is_greater(0)
	var offer := TestOfferBoard.record("O0N9", 0, 600)
	offer["booked_passengers"] = 120
	offer["fee_per_passenger"] = 60
	var earnings := OfferPanel.earnings_text(offer)
	for text: String in [OfferPanel.FITS_TEXT, OfferPanel.NEEDS_GATE_TEXT, earnings]:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var room := OfferPanel.VERDICT_EARNINGS_W if text == earnings else OfferPanel.VERDICT_FIT_W
		print("%.0f px of %.0f: %s" % [width, room, text])
		assert_float(width).is_greater(50.0)
		assert_float(width).is_less_equal(room)
	label.free()


func test_accepting_a_daily_offer_closes_sheet_after_discard_and_releases_clock_hold() -> void:
	var clock := SimClock.new()
	clock.set_speed(2)
	clock.set_paused(false)
	_port.add_child(clock)
	_panel.close()
	_panel.clock = clock
	_panel.open()
	assert_bool(_panel.is_open()).is_true()
	assert_bool(clock.paused).is_true()
	assert_int(clock.holds.count()).is_equal(1)

	await get_tree().process_frame
	_panel.accept_button("O0N1").pressed.emit()
	assert_bool(_panel.is_discard_animating()).is_true()
	assert_bool(_panel.is_open()).is_true()

	var safety := 0
	while _panel.is_discard_animating() and safety < 40:
		safety += 1
		await get_tree().create_timer(0.05).timeout
	await get_tree().process_frame
	assert_bool(_panel.is_discard_animating()).is_false()
	assert_bool(_panel.is_open()).is_false()
	assert_bool(clock.paused).is_false()
	assert_int(clock.speed).is_equal(2)
	assert_int(clock.holds.count()).is_equal(0)


func test_passing_all_offers_closes_sheet_after_discard_and_releases_clock_hold() -> void:
	var clock := SimClock.new()
	clock.set_speed(3)
	clock.set_paused(false)
	_port.add_child(clock)
	_panel.close()
	_panel.clock = clock
	_panel.open()
	assert_bool(_panel.is_open()).is_true()
	assert_bool(clock.paused).is_true()
	assert_int(clock.holds.count()).is_equal(1)

	await get_tree().process_frame
	_panel.pass_button().pressed.emit()
	assert_bool(_panel.is_discard_animating()).is_true()

	var safety := 0
	while _panel.is_discard_animating() and safety < 40:
		safety += 1
		await get_tree().create_timer(0.05).timeout
	await get_tree().process_frame
	assert_bool(_panel.is_discard_animating()).is_false()
	assert_bool(_panel.is_open()).is_false()
	assert_bool(clock.paused).is_false()
	assert_int(clock.speed).is_equal(3)
	assert_int(clock.holds.count()).is_equal(0)
