class_name TestHudFourZoneAndOffers
extends GdUnitTestSuite
## Acceptance tests for:
## - HUD 4-zone enforcement (8f51e09c parts 1-4, amended by fa6e54ab):
##   AlertStack toasts, bottom-center 128x128 PhoneRingCue + BuildMenu/StatusCard/
##   PaTicker clearance, Pause/Settings Reset hints, and bottom-right
##   PassengerInspect / BuiltItemCard docking + HoverTarget tooltips.
## - Airline Offers Day-1 auto-pop once + disabled stretch-card gating (944a44c9).

const SEED := 4_070_093
const LAYOUTS := [Vector2i(1920, 1080), Vector2i(1536, 864), Vector2i(1280, 720)]

var _port: SubViewport
var _main: Node
var _hud: PassengerHud
var _alert_path := SaveTestKit.run_path("four_zone_alerts")
var _departures_path := SaveTestKit.run_path("four_zone_departures")
var _mood_path := SaveTestKit.run_path("four_zone_mood")
var _hints_path := SaveTestKit.run_path("four_zone_hints")
var _shown_before := false


func before() -> void:
	_shown_before = IntroDialogue.shown_this_session
	IntroDialogue.shown_this_session = true
	_port = SubViewport.new()
	_port.size = LAYOUTS[0]
	add_child(_port)
	_main = load(SaveTestKit.MAIN).instantiate()
	(_main.get_node("SimClock") as SimClock).seed_rng(SEED)
	(_main.get_node("SimClock") as SimClock).set_paused(true)
	_hud = _main.get_node("PassengerHud") as PassengerHud
	_hud.alert_settings_path = _alert_path
	_hud.departures_settings_path = _departures_path
	(_main.get_node("MoodOverlay") as MoodOverlay).settings_path = _mood_path
	_port.add_child(_main)
	await _settle()


func after() -> void:
	IntroDialogue.shown_this_session = _shown_before
	if _port != null:
		_port.free()
		_port = null
	_main = null
	_hud = null
	for path in [_alert_path, _departures_path, _mood_path, _hints_path]:
		for suffix in ["", ".tmp"]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(path + suffix)


func after_test() -> void:
	if _main == null:
		return
	var menu := _main.get_node("GameMenu") as GameMenu
	menu.close()
	var offers := _main.get_node("OfferPanel") as OfferPanel
	offers.close()
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	mode.set_tool(BuildMode.Tool.NONE)
	if build_menu.is_tray_open():
		build_menu.press_category(build_menu.open_category())
	if build_menu.staff_open:
		build_menu.press_staff()
	var stack := _stack()
	if stack != null:
		stack.reset()
	var ticker := _hud.get_node_or_null("PaTicker") as PaTicker
	if ticker != null:
		ticker.clear_now()
	_hud._built.clear()
	_hud.views.select(0)
	_hud.set_debug_open(false)
	_port.size = LAYOUTS[0]
	await _settle()


func _settle(frames := 4) -> void:
	for i in frames:
		await get_tree().process_frame


func _stack() -> AlertStack:
	return _hud.find_child("AlertStack", false, false) as AlertStack


func test_toasts_route_into_top_right_alert_stack_with_auto_dismiss_and_history() -> void:
	var save := _main.get_node("SaveGame") as SaveGame
	var stack := _stack()
	assert_object(stack).is_not_null()

	var toast := AchievementToast.show_unlocked(
		"FIRST_FLIGHT", "First Departure", "Your first flight took off.", save
	)
	await _settle()
	var ach_card := stack.notice_card(AchievementToast.RAIL_KEY)
	assert_object(ach_card).is_not_null()
	assert_bool(stack.is_ancestor_of(ach_card)).is_true()
	assert_bool(ach_card.is_visible_in_tree()).is_true()
	assert_float(ach_card.get_global_rect().position.x).is_greater_equal(
		float(LAYOUTS[0].x - HudLayout.MARGIN - HudLayout.RAIL_W) - 1.0
	)
	assert_bool(stack.history_lines()[0].contains("First Departure")).is_true()

	var cert_layer := BigFirsts.show_certification(2, "Regional Terminal", 3000, 5, save)
	await _settle()
	var cert_card := stack.notice_card(BigFirsts.CERTIFICATION_RAIL_KEY)
	assert_object(cert_card).is_not_null()
	assert_bool(stack.is_ancestor_of(cert_card)).is_true()
	assert_bool(cert_card.is_visible_in_tree()).is_true()
	assert_bool(ach_card.get_global_rect().intersects(cert_card.get_global_rect())).is_false()
	assert_bool(stack.history_lines()[0].contains("Regional Terminal")).is_true()

	stack.advance(AchievementToast.TOAST_SECONDS + 0.1)
	await _settle()
	assert_object(stack.notice_card(AchievementToast.RAIL_KEY)).is_null()
	assert_object(save.get_node_or_null(NodePath(AchievementToast.LAYER_NAME))).is_null()
	assert_object(stack.notice_card(BigFirsts.CERTIFICATION_RAIL_KEY)).is_not_null()

	stack.advance(BigFirsts.CERTIFICATION_TOAST_SECONDS + 0.1)
	await _settle()
	assert_object(stack.notice_card(BigFirsts.CERTIFICATION_RAIL_KEY)).is_null()
	assert_object(cert_layer).is_null()


func test_phone_ring_cue_bottom_center_128_clears_build_menu_and_pa_ticker() -> void:
	assert_float(IntroDialogue.PhoneRingCue.CUE_SIZE).is_equal(128.0)
	assert_float(IntroDialogue.PhoneRingCue.ICON_SIZE).is_equal(88.0)
	var flights := _main.get_node("FlightSim") as FlightSim
	if flights.opened_tick < 0:
		flights.open_airport()
	var offers_btn := (_main.get_node("OfferPanel") as OfferPanel).toggle_button()
	var ticker := _hud.get_node("PaTicker") as PaTicker
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var bar := build_menu.bar()
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control

	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		var cue := IntroDialogue.PhoneRingCue.new()
		_hud.add_child(cue)
		cue.start_ring(false, false, 0.0)
		ticker.show_announcement("PA: Boarding now at Gate C.")
		await _settle()

		# Collapsed BuildMenu bar: PhoneRingCue sits bottom-center 76 px above bottom.
		var cue_rect := cue.get_global_rect()
		var bar_rect := bar.get_global_rect()
		var ticker_rect := ticker.get_global_rect()
		var offers_rect := offers_btn.get_global_rect()
		var panel_rect := flight_panel.get_global_rect()
		assert_bool(cue.is_visible_in_tree()).is_true()
		assert_float(cue.size.x).is_equal_approx(128.0, 0.5)
		assert_float(cue.size.y).is_equal_approx(128.0, 0.5)
		assert_float(absf(cue_rect.get_center().x - float(layout.x) * 0.5)).is_less_equal(1.0)
		assert_float(-cue.offset_bottom).is_equal_approx(IntroDialogue.PhoneRingCue.CUE_BOTTOM, 0.5)
		assert_bool(cue_rect.intersects(bar_rect)).is_false()
		assert_bool(cue_rect.intersects(ticker_rect)).is_false()
		assert_bool(cue_rect.intersects(offers_rect)).is_false()
		assert_bool(cue_rect.intersects(panel_rect)).is_false()

		# With StatusCard visible: PhoneRingCue lifts above StatusCard and PaTicker lifts above cue.
		build_menu._on_wages_paid(60, 0)
		build_menu.refresh_preview()
		await _settle()

		cue_rect = cue.get_global_rect()
		offers_rect = offers_btn.get_global_rect()
		panel_rect = flight_panel.get_global_rect()
		ticker_rect = ticker.get_global_rect()
		var status_rect := build_menu.status_card().get_global_rect()
		bar_rect = bar.get_global_rect()

		assert_bool(cue.is_visible_in_tree()).is_true()
		assert_float(cue.size.x).is_equal_approx(128.0, 0.5)
		assert_float(cue.size.y).is_equal_approx(128.0, 0.5)
		assert_float(absf(cue_rect.get_center().x - float(layout.x) * 0.5)).is_less_equal(1.0)
		assert_bool(cue_rect.intersects(offers_rect)).is_false()
		assert_bool(cue_rect.intersects(panel_rect)).is_false()
		assert_bool(cue_rect.intersects(ticker_rect)).is_false()
		assert_bool(cue_rect.intersects(status_rect)).is_false()
		assert_bool(cue_rect.intersects(bar_rect)).is_false()
		assert_bool(ticker_rect.intersects(status_rect)).is_false()
		assert_bool(ticker_rect.intersects(bar_rect)).is_false()
		assert_bool(status_rect.intersects(bar_rect)).is_false()
		assert_float(cue_rect.end.y).is_less_equal(status_rect.position.y + 0.5)
		assert_float(ticker_rect.end.y).is_less_equal(cue_rect.position.y + 0.5)

		build_menu.end_grant_hold()
		cue.stop_ring()
		cue.free()
		ticker.clear_now()


func test_reset_hints_lives_in_game_menu_settings_and_not_in_left_column() -> void:
	var hints := Hints.new()
	hints.forced_mode = Hints.Mode.PROFILE
	hints.settings_path = _hints_path
	hints.hud = _hud
	hints.scene_root = _main
	_hud.add_child(hints)
	await _settle()

	assert_object(_main.find_child("HintsReset", true, false)).is_null()
	hints._mark_seen(HintRules.PLACE_CHECKIN)
	hints.set_enabled(false)
	assert_bool(hints.is_seen(HintRules.PLACE_CHECKIN)).is_true()
	assert_bool(hints.is_enabled()).is_false()

	var game_menu := _main.get_node("GameMenu") as GameMenu
	game_menu.hints = hints
	assert_bool(game_menu.open()).is_true()
	game_menu.press_settings()
	await _settle()

	var reset_btn := game_menu.reset_hints_button()
	assert_object(reset_btn).is_not_null()
	assert_bool(reset_btn.is_visible_in_tree()).is_true()
	assert_str(reset_btn.text).is_equal("Reset hints")
	reset_btn.pressed.emit()
	assert_bool(hints.is_enabled()).is_true()
	assert_bool(hints.is_seen(HintRules.PLACE_CHECKIN)).is_false()

	game_menu.close()
	hints.free()


func test_inspect_and_built_item_card_dock_bottom_right_with_zero_overlaps() -> void:
	_hud.press_starter_terminal()
	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var pid := pax_sim.spawn_now("GMF101")
	_hud.views.selected_id = pid
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var bar := build_menu.bar()
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var stack := _stack()
	var notice_card := OfferPanel.coral_card(&"n_inspect", "Notice", "Details")
	stack.post_notice(&"n_inspect", notice_card, 0.0, "Notice", "Details")
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control
	var debug_corner := _hud.find_child("DebugCorner", true, false) as Control
	var debug_panel := _hud.find_child("DebugPanel", true, false) as Control

	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		_hud.views.selected_id = pid
		_hud._built.clear()
		_hud.refresh()
		await _settle()
		var ir := inspect.get_global_rect()
		var br := bar.get_global_rect()
		var sr := stack.room_rect()
		var fp := flight_panel.get_global_rect()
		var dc := debug_corner.get_global_rect()
		assert_bool(inspect.is_visible_in_tree()).is_true()
		assert_bool(inspect.is_in_group(BottomDocks.RIGHT_FLOOR_GROUP)).is_true()
		assert_float(ir.end.x).is_equal_approx(float(layout.x - HudLayout.MARGIN), 1.0)
		assert_float(ir.size.x).is_equal_approx(float(HudLayout.RAIL_W), 1.0)
		assert_float(ir.position.x).is_greater_equal(float(layout.x) * 0.5)
		assert_bool(ir.intersects(br)).is_false()
		assert_bool(ir.intersects(fp)).is_false()
		assert_bool(ir.intersects(dc)).is_false()
		assert_float(ir.end.y).is_less_equal(dc.position.y - float(HudLayout.GAP) + 1.0)
		if sr.has_area():
			assert_bool(ir.intersects(sr)).is_false()
			assert_float(sr.end.y).is_less_equal(ir.position.y - float(HudLayout.GROUP_GAP) + 1.0)

		# Switch to BuiltItemCard with BuildMenu tray + StatusCard open -> bottom-right, lifted above
		# StatusCard when narrow (1280x720: (1280 + 792) / 2 + 16 = 1052 > 1280 - 16 - 320 = 944).
		_hud.views.selected_id = 0
		build_menu.press_category(0)
		build_menu._on_wages_paid(60, 0)
		build_menu.refresh_preview()
		_hud._built.select_object(pax_sim.layout.desks[0])
		_hud.refresh()
		await _settle()
		var b_rect := inspect.get_global_rect()
		var tray_rect := build_menu.tray().get_global_rect()
		var status_rect := build_menu.status_card().get_global_rect()
		assert_bool(inspect.built_card.is_visible_in_tree()).is_true()
		assert_bool(build_menu.status_card().is_visible_in_tree()).is_true()
		assert_float(b_rect.end.x).is_equal_approx(float(layout.x - HudLayout.MARGIN), 1.0)
		assert_float(b_rect.size.x).is_equal_approx(float(HudLayout.RAIL_W), 1.0)
		assert_bool(b_rect.intersects(tray_rect)).is_false()
		assert_bool(b_rect.intersects(status_rect)).is_false()
		assert_bool(b_rect.intersects(bar.get_global_rect())).is_false()
		assert_bool(b_rect.intersects(fp)).is_false()
		assert_bool(b_rect.intersects(debug_corner.get_global_rect())).is_false()
		var lift_threshold := 2.0 * float(HudLayout.MARGIN + HudLayout.RAIL_W + HudLayout.GROUP_GAP)
		if float(layout.x) - float(HudLayout.TRAY_W) < lift_threshold:
			assert_float(b_rect.end.y).is_less_equal(
				status_rect.position.y - float(HudLayout.GAP) + 1.0
			)
		build_menu.end_grant_hold()
		build_menu.press_category(0)

		# Open DebugPanel alongside PassengerInspect -> stacks above DebugPanel with no overlap.
		_hud._built.clear()
		_hud.views.selected_id = pid
		_hud.set_debug_open(true)
		_hud.refresh()
		await _settle()
		var d_ir := inspect.get_global_rect()
		assert_bool(inspect.is_visible_in_tree()).is_true()
		assert_bool(debug_panel.is_visible_in_tree()).is_true()
		assert_float(d_ir.end.x).is_equal_approx(float(layout.x - HudLayout.MARGIN), 1.0)
		assert_bool(d_ir.intersects(debug_corner.get_global_rect())).is_false()
		assert_bool(d_ir.intersects(debug_panel.get_global_rect())).is_false()
		assert_float(d_ir.end.y).is_less_equal(
			debug_panel.get_global_rect().position.y - float(HudLayout.GAP) + 1.0
		)
		assert_bool(d_ir.intersects(bar.get_global_rect())).is_false()
		assert_bool(d_ir.intersects(fp)).is_false()
		_hud.set_debug_open(false)


func test_tall_inspect_and_right_rail_stay_clear_across_scales() -> void:
	_hud.press_starter_terminal()
	var flights := _main.get_node("FlightSim") as FlightSim
	if flights.opened_tick < 0:
		flights.open_airport()
	var window := FlightContract.window({})
	for minute in range(window[0], window[1] + 1, OfferBoard.DEPARTURE_STEP):
		var terms := TestFlightContracts.terms("BL%d" % minute, minute)
		terms["plane_size"] = PlaneClasses.SMALL
		terms["booked_passengers"] = PlaneClasses.passenger_range(PlaneClasses.SMALL)[0]
		if flights.accept_problem(terms) == "":
			assert_bool(flights.accept_contract(terms)).is_true()
			if flights.contract_ids().size() >= 2:
				break
	assert_int(flights.contract_ids().size()).is_greater_equal(1)

	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var pid := pax_sim.spawn_now("GMF101")
	var p := pax_sim.get_passenger(pid)
	for i in PassengerThoughts.CAP:
		PassengerThoughts.record(
			p, PassengerThoughts.Kind.FOOD_GIVEN_UP, 100 + i * 20, Vector2i(2, 3), 5
		)
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var bar := build_menu.bar()
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var inspect_scroll := inspect.find_child("InspectScroll", true, false) as ScrollContainer
	var scroll_root := inspect_scroll.get_child(0) as Control
	var board := _hud.find_child("DeparturesBoard", true, false) as DeparturesBoard
	var staff_panel := _main.get_node("StaffPanel") as StaffPanel
	var stack := _stack()
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control
	var alerts_header := stack.find_child("AlertsHeader", true, false) as Control
	var alerts_more := stack.find_child("AlertsMore", true, false) as Control
	var notice_card := OfferPanel.coral_card(&"n_tall", "Notice", "Alert detail text")
	stack.post_notice(&"n_tall", notice_card, 0.0, "Notice", "Alert detail text")

	board.set_shown(true)
	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		# 1. Tall 5-thought passenger inspect + BuildTray + StatusCard: clears all and clamps scroll.
		_hud._built.clear()
		_hud.views.selected_id = pid
		if not build_menu.is_tray_open():
			build_menu.press_category(0)
		build_menu._on_wages_paid(60, 0)
		build_menu.refresh_preview()
		_hud.refresh()
		await _settle()
		var ir := inspect.get_global_rect()
		var tray_r := build_menu.tray().get_global_rect()
		var status_r := build_menu.status_card().get_global_rect()
		assert_bool(inspect.is_visible_in_tree()).is_true()
		assert_bool(build_menu.status_card().is_visible_in_tree()).is_true()
		assert_float(ir.end.x).is_equal_approx(float(layout.x - HudLayout.MARGIN), 1.0)
		assert_float(ir.size.x).is_equal_approx(float(HudLayout.RAIL_W), 1.0)
		assert_bool(ir.intersects(bar.get_global_rect())).is_false()
		assert_bool(ir.intersects(tray_r)).is_false()
		assert_bool(ir.intersects(status_r)).is_false()
		assert_bool(ir.intersects(flight_panel.get_global_rect())).is_false()
		assert_bool(ir.intersects(alerts_header.get_global_rect())).is_false()
		if alerts_more.is_visible_in_tree():
			assert_bool(ir.intersects(alerts_more.get_global_rect())).is_false()
		if stack.room_rect().has_area():
			assert_bool(ir.intersects(stack.room_rect())).is_false()
		if layout == LAYOUTS[2]:
			assert_float(ir.end.y).is_less_equal(status_r.position.y - float(HudLayout.GAP) + 1.0)
			assert_float(inspect_scroll.custom_minimum_size.y).is_less(
				scroll_root.get_combined_minimum_size().y
			)
			var rail_bottom := alerts_header.get_global_rect().end.y
			if alerts_more.is_visible_in_tree():
				rail_bottom = maxf(rail_bottom, alerts_more.get_global_rect().end.y)
			assert_float(ir.position.y).is_greater_equal(
				rail_bottom + float(HudLayout.GROUP_GAP) - 0.5
			)
		build_menu.end_grant_hold()

		# 2. BuiltItemCard + DeparturesPanel (with rows) + StaffHintCard + BuildTray: zero overlaps.
		_hud.views.selected_id = 0
		_hud._built.select_object(pax_sim.layout.desks[0])
		_hud.refresh()
		await _settle()
		var br_card := inspect.get_global_rect()
		assert_bool(inspect.built_card.is_visible_in_tree()).is_true()
		assert_bool(br_card.intersects(bar.get_global_rect())).is_false()
		assert_bool(br_card.intersects(tray_r)).is_false()
		assert_bool(br_card.intersects(flight_panel.get_global_rect())).is_false()
		assert_bool(br_card.intersects(alerts_header.get_global_rect())).is_false()
		if stack.room_rect().has_area():
			assert_bool(br_card.intersects(stack.room_rect())).is_false()
		if build_menu.is_tray_open():
			build_menu.press_category(0)

	# 2b. With QuietNightChip visible at 1280x720, tall inspect clamps below chip + AlertStack.
	_port.size = LAYOUTS[2]
	_hud._built.clear()
	_hud.views.selected_id = pid
	var sim_clock := _main.get_node("SimClock") as SimClock
	var quiet_chip := _hud.find_child("QuietNightChip", false, false) as Control
	var prev_ff := sim_clock.fast_forward_source
	sim_clock.fast_forward_source = func() -> int: return 1_000_000
	sim_clock.set_paused(false)
	sim_clock.advance(1.0 / 60.0)
	_hud.refresh()
	await _settle()
	assert_bool(quiet_chip.is_visible_in_tree()).is_true()
	var q_ir := inspect.get_global_rect()
	var q_rail_bottom := alerts_header.get_global_rect().end.y
	if alerts_more.is_visible_in_tree():
		q_rail_bottom = maxf(q_rail_bottom, alerts_more.get_global_rect().end.y)
	assert_bool(q_ir.intersects(quiet_chip.get_global_rect())).is_false()
	assert_bool(q_ir.intersects(alerts_header.get_global_rect())).is_false()
	assert_float(q_ir.position.y).is_greater_equal(q_rail_bottom + float(HudLayout.GROUP_GAP) - 0.5)
	sim_clock.fast_forward_source = prev_ff
	sim_clock.advance(1.0 / 60.0)
	sim_clock.set_paused(true)
	_hud.refresh()
	await _settle()

	# 3. StaffPanel open alongside PassengerInspect at 1280x720 -> clears StaffCard and right rail.
	_port.size = LAYOUTS[2]
	_hud._built.clear()
	_hud.views.selected_id = pid
	if not build_menu.staff_open:
		build_menu.press_staff()
	_hud.refresh()
	await _settle()
	var staff_r := staff_panel.card().get_global_rect()
	var sr_ir := inspect.get_global_rect()
	assert_bool(staff_panel.card().is_visible_in_tree()).is_true()
	assert_bool(inspect.is_visible_in_tree()).is_true()
	assert_bool(sr_ir.intersects(staff_r)).is_false()
	assert_bool(sr_ir.intersects(flight_panel.get_global_rect())).is_false()
	assert_bool(sr_ir.intersects(alerts_header.get_global_rect())).is_false()
	build_menu.press_staff()

	# 4. FollowCard (bottom-left) + BuiltItemCard (bottom-right) occupy opposite corners and
	# PassengerHud.refresh() clears FollowCard when BuiltItemCard is selected.
	var follow_card := _hud.find_child("FollowCard", true, false) as Control
	var follow_label := _hud.find_child("FollowText", true, false) as Label
	_hud._built.clear()
	_hud.views.selected_id = 0
	_hud.set_process(false)
	follow_label.text = "Taxi 1   Queuing for the curb"
	follow_label.visible = true
	follow_card.visible = true
	await _settle()
	assert_bool(follow_card.is_visible_in_tree()).is_true()
	var fc_rect := follow_card.get_global_rect()
	_hud._built.select_object(pax_sim.layout.desks[0])
	inspect.built_card.refresh()
	inspect.actions.refresh()
	inspect.visible = true
	inspect.fit()
	await _settle()
	var co_rect := inspect.get_global_rect()
	assert_bool(co_rect.intersects(fc_rect)).is_false()
	_hud.set_process(true)
	_hud.refresh()
	await _settle()
	assert_bool(inspect.built_card.is_visible_in_tree()).is_true()
	assert_bool(follow_card.is_visible_in_tree()).is_false()
	stack.drop_notice(&"n_tall")
	board.set_shown(false)


func test_hover_target_docks_bottom_right_and_clears_inspect_and_staff_inspect() -> void:
	_hud.press_starter_terminal()
	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var hover := HoverTarget.find(_main.get_tree())
	assert_object(hover).is_not_null()
	var signs := FakeSignProvider.new()
	signs.add(&"toilet_sign", Rect2(380.0, 220.0, 32.0, 32.0), "Toilet room: ready")
	hover.register_provider(signs)
	hover.pointer_override = Vector2(396.0, 236.0)
	var debug_corner := _hud.find_child("DebugCorner", true, false) as Control
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var staff_inspect := _hud.find_child("StaffInspect", true, false) as StaffInspect
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control

	_port.size = LAYOUTS[1]
	hover.refresh()
	await _settle()
	var tip := hover.tooltip()
	var tip_r := tip.get_global_rect()
	assert_bool(tip.visible).is_true()
	assert_float(tip_r.end.x).is_equal_approx(float(LAYOUTS[1].x - HudLayout.MARGIN), 1.0)
	assert_bool(tip_r.intersects(debug_corner.get_global_rect())).is_false()
	assert_bool(tip_r.intersects(flight_panel.get_global_rect())).is_false()

	# With BuiltItemCard open bottom-right, tooltip stacks cleanly above it.
	_hud._built.select_object(pax_sim.layout.desks[0])
	_hud.refresh()
	hover.refresh()
	await _settle()
	var tip_over_inspect := tip.get_global_rect()
	var ir := inspect.get_global_rect()
	assert_bool(inspect.is_visible_in_tree()).is_true()
	assert_bool(tip.visible).is_true()
	assert_float(tip_over_inspect.end.x).is_equal_approx(
		float(LAYOUTS[1].x - HudLayout.MARGIN), 1.0
	)
	assert_bool(tip_over_inspect.intersects(ir)).is_false()
	assert_float(tip_over_inspect.end.y).is_less_equal(ir.position.y - float(HudLayout.GAP) + 1.0)

	# Selecting a hired staff member clears BuiltItemCard/PassengerInspect and docks StaffInspect
	# bottom-right; tooltip stacks above StaffInspect without overlap.
	var staff_sim := _main.get_node("Staff") as StaffSim
	var staff_panel := _main.get_node("StaffPanel") as StaffPanel
	var staff_id := staff_sim.hire(StaffMember.Role.CHECKIN)
	assert_int(staff_id).is_greater(0)
	staff_panel.member_selected.emit(staff_id)
	hover.refresh()
	await _settle()
	assert_bool(inspect.is_visible_in_tree()).is_false()
	assert_bool(staff_inspect.is_visible_in_tree()).is_true()
	var si_r := staff_inspect.get_global_rect()
	var tip_over_staff := tip.get_global_rect()
	assert_bool(tip.visible).is_true()
	assert_bool(tip_over_staff.intersects(si_r)).is_false()
	assert_float(tip_over_staff.end.y).is_less_equal(si_r.position.y - float(HudLayout.GAP) + 1.0)

	hover.unregister_provider(signs)
	hover.pointer_override = null
	_hud._clear_staff_selection()
	_hud.refresh()


func test_tall_inspect_with_alert_stack_sends_tooltips_left_of_right_rail() -> void:
	_hud.press_starter_terminal()
	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var pid := pax_sim.spawn_now("GMF101")
	var p := pax_sim.get_passenger(pid)
	for i in PassengerThoughts.CAP:
		PassengerThoughts.record(
			p, PassengerThoughts.Kind.FOOD_GIVEN_UP, 100 + i * 20, Vector2i(2, 3), 5
		)
	var stack := _stack()
	for i in 2:
		var notice := OfferPanel.coral_card(
			StringName("n_tip_%d" % i), "Notice %d" % i, "Detail line for notice %d" % i
		)
		stack.post_notice(StringName("n_tip_%d" % i), notice, 0.0, "Notice %d" % i, "Detail")
	var hover := HoverTarget.find(_main.get_tree())
	var signs := FakeSignProvider.new()
	signs.add(&"toilet_sign", Rect2(380.0, 220.0, 32.0, 32.0), "Toilet room: ready")
	hover.register_provider(signs)
	hover.pointer_override = Vector2(396.0, 236.0)
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control
	var alerts_header := stack.find_child("AlertsHeader", true, false) as Control

	for layout: Vector2i in [LAYOUTS[2], LAYOUTS[1]]:
		_port.size = layout
		_hud._built.clear()
		_hud.views.selected_id = pid
		if build_menu.is_tray_open():
			build_menu.press_category(build_menu.open_category())
		_hud.refresh()
		hover.refresh()
		await _settle()
		var ir := inspect.get_global_rect()
		var fp := flight_panel.get_global_rect()
		var ah := alerts_header.get_global_rect()
		var sr := stack.room_rect()
		var tip := hover.tooltip()
		var tip_r := tip.get_global_rect()
		var rail_left := float(layout.x - HudLayout.MARGIN - HudLayout.RAIL_W - HudLayout.GROUP_GAP)
		assert_bool(tip.visible).is_true()
		assert_bool(Rect2(Vector2.ZERO, Vector2(layout)).encloses(tip_r)).is_true()
		assert_bool(tip_r.intersects(ir)).is_false()
		assert_bool(tip_r.intersects(fp)).is_false()
		assert_bool(tip_r.intersects(ah)).is_false()
		if sr.has_area():
			assert_bool(tip_r.intersects(sr)).is_false()
		assert_bool(tip_r.intersects(build_menu.bar().get_global_rect())).is_false()
		assert_float(tip_r.end.x).is_less_equal(rail_left + 1.0)

		build_menu.press_category(1)
		_hud.refresh()
		await _settle()
		var item_card := build_menu.card(BuildMode.Tool.DESK) as ItemCardButton
		var card_sz := Vector2(304.0, 220.0)
		var card_pos := Vector2(item_card.card_screen_position(card_sz))
		var card_r := Rect2(card_pos, card_sz)
		ir = inspect.get_global_rect()
		sr = stack.room_rect()
		assert_bool(Rect2(Vector2.ZERO, Vector2(layout)).encloses(card_r)).is_true()
		assert_bool(card_r.intersects(ir)).is_false()
		assert_bool(card_r.intersects(fp)).is_false()
		assert_bool(card_r.intersects(ah)).is_false()
		if sr.has_area():
			assert_bool(card_r.intersects(sr)).is_false()
		assert_bool(card_r.intersects(build_menu.bar().get_global_rect())).is_false()
		assert_bool(card_r.intersects(build_menu.tray().get_global_rect())).is_false()
		assert_float(card_r.end.x).is_less_equal(rail_left + 1.0)
		build_menu.press_category(1)

	hover.unregister_provider(signs)
	hover.pointer_override = null
	for i in 2:
		stack.drop_notice(StringName("n_tip_%d" % i))


func test_open_alert_history_tray_stays_readable_and_clear_of_tall_inspect_on_toggle_frame(
) -> void:
	_hud.press_starter_terminal()
	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var pid := pax_sim.spawn_now("GMF101")
	var p := pax_sim.get_passenger(pid)
	for i in PassengerThoughts.CAP:
		PassengerThoughts.record(
			p, PassengerThoughts.Kind.FOOD_GIVEN_UP, 100 + i * 20, Vector2i(2, 3), 5
		)
	var stack := _stack()
	for i in 8:
		var notice := OfferPanel.coral_card(
			StringName("n_hist_%d" % i), "History %d" % i, "Detail line %d" % i
		)
		stack.post_notice(
			StringName("n_hist_%d" % i), notice, 0.0, "History %d" % i, "Detail line %d" % i
		)
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var tray := stack.find_child("AlertHistory", true, false) as Control
	var scroll := stack.find_child("AlertHistoryScroll", true, false) as ScrollContainer
	var alerts_header := stack.find_child("AlertsHeader", true, false) as Control

	_port.size = LAYOUTS[2]
	_hud._built.clear()
	_hud.views.selected_id = pid
	_hud.refresh()
	await _settle()

	# Toggle tray open and check on the very same frame (zero 1-frame overlap).
	stack.set_tray_open(true)
	var stack_sep := float(stack.get_theme_constant("separation"))
	var tray_top := (
		stack.global_position.y + alerts_header.get_combined_minimum_size().y + 2.0 * stack_sep
	)
	var min_tray_end := tray_top + tray.get_combined_minimum_size().y
	var toggle_ir := inspect.get_global_rect()
	assert_bool(tray.visible).is_true()
	assert_float(scroll.custom_minimum_size.y).is_greater_equal(100.0)
	assert_float(min_tray_end).is_less_equal(
		toggle_ir.position.y - float(HudLayout.GROUP_GAP) + 1.0
	)

	await _settle()
	var laid_tray := tray.get_global_rect()
	var laid_ir := inspect.get_global_rect()
	assert_bool(tray.is_visible_in_tree()).is_true()
	assert_float(scroll.size.y).is_greater_equal(100.0)
	assert_bool(laid_tray.intersects(laid_ir)).is_false()
	assert_float(laid_tray.end.y).is_less_equal(
		laid_ir.position.y - float(HudLayout.GROUP_GAP) + 1.0
	)
	stack.set_tray_open(false)
	for i in 8:
		stack.drop_notice(StringName("n_hist_%d" % i))


func test_short_viewports_with_open_build_tray_never_push_inspect_above_ceiling() -> void:
	_hud.press_starter_terminal()
	var pax_sim := _main.get_node("PassengerSim") as PassengerSim
	var pid := pax_sim.spawn_now("GMF101")
	var build_menu := _main.get_node("BuildMenu") as BuildMenu
	var inspect := _hud.find_child("PassengerInspect", true, false) as PassengerInspect
	var flight_panel := _hud.find_child("FlightPanel", true, false) as Control
	var stack := _stack()
	var alerts_header := stack.find_child("AlertsHeader", true, false) as Control

	_hud._built.clear()
	_hud.views.selected_id = pid
	build_menu.press_category(0)

	# 800x480: inspect shrinks and clamps below top-right rail without overlapping.
	_port.size = Vector2i(800, 480)
	_hud.refresh()
	await _settle()
	if inspect.is_visible_in_tree():
		var ir := inspect.get_global_rect()
		assert_bool(ir.intersects(flight_panel.get_global_rect())).is_false()
		assert_bool(ir.intersects(alerts_header.get_global_rect())).is_false()
		assert_bool(ir.intersects(build_menu.tray().get_global_rect())).is_false()
		assert_float(ir.position.y).is_greater_equal(
			alerts_header.get_global_rect().end.y + float(HudLayout.GROUP_GAP) - 1.0
		)

	# 640x360: floor_y <= ceiling so inspect hides cleanly instead of overlapping rail.
	_port.size = Vector2i(640, 360)
	_hud.refresh()
	await _settle()
	assert_bool(inspect.visible).is_false()

	# Restoring viewport size reveals inspect again cleanly.
	_port.size = LAYOUTS[1]
	_hud.refresh()
	await _settle()
	assert_bool(inspect.visible).is_true()
	build_menu.press_category(0)


func test_day1_offer_panel_auto_pops_once_and_gates_stretch_card() -> void:
	var fresh_port: SubViewport = auto_free(SubViewport.new())
	fresh_port.size = LAYOUTS[0]
	add_child(fresh_port)
	var fresh_main: Node = load(SaveTestKit.MAIN).instantiate()
	(fresh_main.get_node("SimClock") as SimClock).seed_rng(SEED)
	(fresh_main.get_node("SimClock") as SimClock).set_paused(true)
	var fresh_hud := fresh_main.get_node("PassengerHud") as PassengerHud
	var a_path := SaveTestKit.run_path("four_zone_fresh_alerts")
	var d_path := SaveTestKit.run_path("four_zone_fresh_deps")
	fresh_hud.alert_settings_path = a_path
	fresh_hud.departures_settings_path = d_path
	fresh_port.add_child(fresh_main)
	await _settle()

	var flights := fresh_main.get_node("FlightSim") as FlightSim
	var desk := fresh_main.get_node("OfferDesk") as OfferDesk
	var panel := fresh_main.get_node("OfferPanel") as OfferPanel
	var gate := fresh_main.get_node("AirportGate") as AirportGate
	var fresh_menu := fresh_main.get_node("GameMenu") as GameMenu
	var fresh_save := fresh_main.get_node("SaveGame") as SaveGame

	# Closed airport: Offers hidden and sheet closed.
	assert_bool(panel.toggle_button().visible).is_false()
	assert_bool(panel.is_open()).is_false()

	# Open airport on Day 1 while a modal (GameMenu) is open -> defers until modal closes.
	fresh_hud.press_starter_terminal()
	StaffTestKit.staff_all(fresh_main.get_node("Staff"))
	assert_bool(fresh_menu.open()).is_true()
	assert_bool(gate.open()).is_true()
	await _settle()
	assert_bool(panel.is_open()).is_false()
	assert_bool(desk.board.is_day1_intro_shown()).is_false()

	fresh_menu.close()
	await _settle()
	assert_bool(panel.is_open()).is_true()
	assert_bool(desk.board.is_day1_intro_shown()).is_true()
	var banner := panel.intro_banner()
	assert_object(banner).is_not_null()
	assert_bool(banner.is_visible_in_tree()).is_true()
	assert_str(panel.intro_banner_text()).is_equal(
		"Accept airlines that fit your gates. Each signed contract sends flights every day."
	)

	# Close and reload through SaveGame -> day1_intro_shown=true persists and never re-pops;
	# loading a Day-1 snapshot with day1_intro_shown=false also stays closed on load.
	panel.close()
	SaveTestKit.step(fresh_main)
	var saved_world: Dictionary = JSON.parse_string(JSON.stringify(fresh_save.snapshot()))
	assert_bool(saved_world.is_empty()).is_false()
	assert_bool(bool(saved_world["offers"].get("day1_intro_shown", false))).is_true()
	assert_bool(fresh_save.load_world(saved_world)).is_true()
	await _settle()
	assert_bool(desk.board.is_day1_intro_shown()).is_true()
	assert_bool(panel.is_open()).is_false()
	panel._on_airport_opened(flights.opened_tick)
	await _settle()
	assert_bool(panel.is_open()).is_false()

	var unshown_world := saved_world.duplicate(true)
	unshown_world["offers"]["day1_intro_shown"] = false
	assert_bool(fresh_save.load_world(unshown_world)).is_true()
	await _settle()
	assert_bool(desk.board.is_day1_intro_shown()).is_false()
	assert_bool(panel.is_open()).is_false()

	# Non-fitting stretch offer (runway too small) disables Accept + shows yellow chip;
	# upgrading runway re-enables Accept and removes the chip (isolated from baggage gate).
	var prev_baggage := desk.baggage
	desk.baggage = null
	var records := TestOfferBoard.day_records(0, [600, 900, 1200])
	records[1]["plane_size"] = PlaneClasses.MEDIUM
	records[1]["booked_passengers"] = 30
	records[1]["fee_per_passenger"] = 25
	assert_bool(desk.board.from_snapshot(TestOfferBoard.save_of(records))).is_true()
	panel.open()
	await _settle()
	var stretch_btn := panel.accept_button("O0N2")
	var chip := panel.requirement_chip("O0N2")
	assert_bool(stretch_btn.disabled).is_true()
	assert_object(chip).is_not_null()
	assert_bool(chip.is_visible_in_tree()).is_true()
	assert_str(panel.requirement_text("O0N2")).is_equal(FlightFit.RUNWAY_TEXT % PlaneClasses.MEDIUM)

	# Upgrade runway -> planning_changed re-enables Accept and hides the yellow chip.
	flights.runway.size = PlaneClasses.MEDIUM
	await _settle()
	assert_bool(stretch_btn.disabled).is_false()
	assert_bool(chip.visible).is_false()
	desk.baggage = prev_baggage

	# Also verify stretch card disables Accept and displays the yellow blocker chip.
	panel.accept_button("O0N1").pressed.emit()
	var gate_clash_records := TestOfferBoard.day_records(0, [600, 900, 1200])
	assert_bool(desk.board.from_snapshot(TestOfferBoard.save_of(gate_clash_records))).is_true()
	await _settle()
	assert_bool(panel.accept_button("O0N1").disabled).is_true()
	assert_bool(panel.requirement_chip("O0N1").is_visible_in_tree()).is_true()
	assert_str(panel.requirement_text("O0N1")).is_equal(OfferPanel.NEEDS_GATE_TEXT)

	fresh_port.free()
	for p in [a_path, d_path, a_path + ".tmp", d_path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func test_day2_airport_opening_does_not_auto_open_offer_panel() -> void:
	var day2_port: SubViewport = auto_free(SubViewport.new())
	day2_port.size = LAYOUTS[1]
	add_child(day2_port)
	var day2_main: Node = load(SaveTestKit.MAIN).instantiate()
	var clock := day2_main.get_node("SimClock") as SimClock
	clock.seed_rng(SEED)
	clock.set_paused(true)
	var day2_hud := day2_main.get_node("PassengerHud") as PassengerHud
	var a_path := SaveTestKit.run_path("four_zone_day2_alerts")
	var d_path := SaveTestKit.run_path("four_zone_day2_deps")
	day2_hud.alert_settings_path = a_path
	day2_hud.departures_settings_path = d_path
	day2_port.add_child(day2_main)
	await _settle()

	var flights := day2_main.get_node("FlightSim") as FlightSim
	var desk := day2_main.get_node("OfferDesk") as OfferDesk
	var panel := day2_main.get_node("OfferPanel") as OfferPanel
	var gate := day2_main.get_node("AirportGate") as AirportGate

	day2_hud.press_starter_terminal()
	StaffTestKit.staff_all(day2_main.get_node("Staff"))
	assert_bool(gate.open()).is_true()
	await _settle()
	assert_bool(panel.is_open()).is_true()
	panel.close()
	assert_bool(desk.board.is_day1_intro_shown()).is_true()

	# Roll across midnight into Day 2: new Day-2 offers arrive, sheet stays closed.
	clock.tick = GameCalendar.day_start(1, clock.epoch) - 1
	SaveTestKit.step(day2_main)
	await _settle()
	assert_int(GameCalendar.day_of(flights.tick, flights.epoch)).is_equal(1)
	assert_int(desk.board.day_offer_count(1)).is_equal(OfferBoard.OFFERS_PER_DAY)
	assert_bool(panel.is_open()).is_false()

	# Even if day1_intro_shown / has_been_opened were false on Day 2, opening never pops.
	desk.board._day1_intro_shown = false
	panel.has_been_opened = false
	panel._on_airport_opened(flights.opened_tick)
	await _settle()
	assert_bool(panel.is_open()).is_false()
	assert_bool(desk.board.is_day1_intro_shown()).is_false()

	day2_port.free()
	for p in [a_path, d_path, a_path + ".tmp", d_path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
