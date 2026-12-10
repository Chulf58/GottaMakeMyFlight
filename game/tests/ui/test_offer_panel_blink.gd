class_name TestOfferPanelBlink
extends GdUnitTestSuite
## Regression and visual-cue tests for OffersButton blink/pulse on unseen daily
## offers and bonus one-time charters, steady waiting cue when offers remain
## after closing the sheet, and low-rating coral button preservation.

var _port: SubViewport
var _clock: SimClock
var _sim: FlightSim
var _rating: AirportRating
var _baggage: BaggageSim
var _desk: OfferDesk
var _panel: OfferPanel


func before_test() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1280, 720)
	add_child(_port)
	_clock = SimClock.new()
	_clock.seed_rng(77)
	_sim = FlightSim.new()
	_sim.clock = _clock
	_rating = AirportRating.new()
	_rating.clock = _clock
	_baggage = BaggageSim.new()
	_desk = OfferDesk.new()
	_desk.runway = Runway.new(PlaneClasses.LARGE)
	_desk.flights = _sim
	_desk.rating = _rating
	_desk.baggage = _baggage
	_desk.bind_clock(_clock)
	_port.add_child(_clock)
	_port.add_child(_sim)
	_port.add_child(_rating)
	_port.add_child(_baggage)
	_port.add_child(_desk)
	_panel = OfferPanel.new()
	_panel.desk = _desk
	_panel.flights = _sim
	_panel.clock = _clock
	_port.add_child(_panel)


func after_test() -> void:
	if _port != null:
		_port.free()
		_port = null
	_clock = null
	_sim = null
	_rating = null
	_baggage = null
	_desk = null
	_panel = null


func test_fresh_daily_offer_triggers_strong_attention_blink_and_badge() -> void:
	assert_bool(_panel.pulsing).is_false()
	assert_bool(_panel.pulse_overlay().visible).is_false()
	assert_bool(_panel.attention_badge().visible).is_false()
	assert_bool(_panel.waiting_glow().visible).is_false()

	_sim.open_airport()
	_panel._process(0.0)

	var btn := _panel.toggle_button()
	assert_bool(_panel.pulsing).is_true()
	assert_bool(_panel.has_unseen_offers()).is_true()
	assert_str(String(btn.theme_type_variation)).is_equal("HudButtonYellow")
	assert_bool(_panel.pulse_overlay().visible).is_true()
	assert_bool(_panel.attention_badge().visible).is_true()
	assert_bool(_panel.waiting_glow().visible).is_false()

	# Letting the real SceneTree tween run mid-half-cycle shifts button tint +
	# overlay/badge scale without mutating OffersButton's own scale.
	await get_tree().create_timer(0.22).timeout
	assert_bool(btn.modulate.is_equal_approx(Color.WHITE)).is_false()
	assert_bool(btn.scale.is_equal_approx(Vector2.ONE)).is_true()
	assert_float(_panel.pulse_overlay().scale.x).is_greater(1.01)
	assert_float(_panel.pulse_overlay().scale.y).is_greater(1.01)
	assert_float(_panel.attention_badge().scale.x).is_greater(1.01)


func test_fresh_bonus_charter_triggers_blink_and_badge() -> void:
	_sim.open_airport()
	_panel._process(0.0)
	_panel.open()
	_desk.board.pass_open_offers()
	_panel.close()
	assert_bool(_panel.pulsing).is_false()
	assert_bool(_panel.has_unseen_offers()).is_false()
	assert_str(_panel.toggle_button().text).is_equal("Offers (0)")

	var cid := _desk.board.ensure_charter_for_gap(0, 300, 0, 77, PlaneClasses.LARGE, _sim)
	assert_str(cid).is_not_empty()

	var btn := _panel.toggle_button()
	assert_str(btn.text).is_equal("Offers (1)")
	assert_str(String(btn.theme_type_variation)).is_equal("HudButtonYellow")
	assert_bool(_panel.pulsing).is_true()
	assert_bool(_panel.has_unseen_offers()).is_true()
	assert_bool(_panel.pulse_overlay().visible).is_true()
	assert_bool(_panel.attention_badge().visible).is_true()
	assert_bool(_panel.waiting_glow().visible).is_false()


func test_opening_sheet_stops_blink_and_closing_keeps_waiting_glow_until_empty() -> void:
	_sim.open_airport()
	_panel._process(0.0)
	assert_bool(_panel.pulsing).is_true()
	assert_bool(_panel.attention_badge().visible).is_true()

	# Opening the sheet clears unseen state and resets pulse visuals cleanly.
	_panel.open()
	var btn := _panel.toggle_button()
	assert_bool(_panel.pulsing).is_false()
	assert_bool(_panel.has_unseen_offers()).is_false()
	assert_bool(btn.modulate.is_equal_approx(Color.WHITE)).is_true()
	assert_bool(btn.scale.is_equal_approx(Vector2.ONE)).is_true()
	assert_bool(_panel.pulse_overlay().visible).is_false()
	assert_bool(_panel.attention_badge().visible).is_false()
	assert_bool(_panel.waiting_glow().visible).is_false()

	# Closing while offers still wait keeps a steady waiting glow without blinking.
	_panel.close()
	assert_bool(_panel.pulsing).is_false()
	assert_bool(_panel.pulse_overlay().visible).is_false()
	assert_bool(_panel.attention_badge().visible).is_false()
	assert_bool(_panel.waiting_glow().visible).is_true()
	assert_str(String(btn.theme_type_variation)).is_equal("HudButtonYellow")

	# Clearing all offers/charters (total == 0) clears waiting glow and restores teal.
	_desk.board.pass_open_offers()
	assert_str(btn.text).is_equal("Offers (0)")
	assert_bool(_panel.pulsing).is_false()
	assert_bool(_panel.waiting_glow().visible).is_false()
	assert_bool(_panel.pulse_overlay().visible).is_false()
	assert_bool(_panel.attention_badge().visible).is_false()
	assert_str(String(btn.theme_type_variation)).is_equal("HudButtonTeal")


func test_low_rating_warning_keeps_coral_button_while_blinking() -> void:
	for i in 10:
		_rating.record_passenger(10, false, 0)
	assert_bool(_rating.warning()).is_true()
	_sim.open_airport()
	_panel._process(0.0)

	var btn := _panel.toggle_button()
	assert_str(String(btn.theme_type_variation)).is_equal("HudButtonCoral")
	assert_bool(_panel.pulsing).is_true()
	assert_bool(_panel.attention_badge().visible).is_true()
