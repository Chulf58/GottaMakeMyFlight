class_name TestChipDemoView
extends GdUnitTestSuite
## Non-duplicate chip hover cues and pause-safe animated 2D mini-demos across
## all 14 static chip topics + 2 IncidentPanel roles (decision
## dialog-help-chip-animated-mini-demos-and-non-duplicate-hover).

var _port: SubViewport
var _was_paused := false


func before() -> void:
	_port = SubViewport.new()
	_port.size = Vector2i(1920, 1080)
	add_child(_port)


func after() -> void:
	_port.free()


func before_test() -> void:
	_was_paused = get_tree().paused
	_port.size = Vector2i(1920, 1080)


func after_test() -> void:
	get_tree().paused = _was_paused
	PseudoLocale.disable()


func _chip_buttons(dialog: IntroDialogue) -> Array[Button]:
	var out: Array[Button] = []
	for child in dialog.chips_row().get_children():
		var btn := child as Button
		if btn != null:
			out.append(btn)
	return out


func test_closed_chip_hover_tooltip_is_short_cue_and_open_chip_hides_tooltip() -> void:
	var dialog: IntroDialogue = auto_free(IntroDialogue.new())
	_port.add_child(dialog)
	dialog.finish_reveal()
	await get_tree().process_frame
	await get_tree().process_frame

	var chips := _chip_buttons(dialog)
	assert_int(chips.size()).is_equal(3)
	var cue0 := chips[0].tooltip_text
	var cue1 := chips[1].tooltip_text
	assert_str(cue0).is_not_empty()
	assert_str(cue1).is_not_empty()
	assert_str(cue0).is_not_equal(
		"Place Check-in Desks from Operations and hire Check-in Agents on the Staff bar."
	)

	# Opening chip 0 clears its hover tooltip so no duplicate overlaps the callout.
	chips[0].pressed.emit()
	await get_tree().process_frame
	var tip_lbl := dialog.find_child("ChipTipLabel", true, false) as Label
	assert_str(tip_lbl.text).is_not_equal(cue0)
	assert_str(chips[0].tooltip_text).is_empty()
	assert_str(chips[1].tooltip_text).is_equal(cue1)
	assert_bool(dialog.chip_demo_view().visible).is_true()

	# Switching to chip 1 restores chip 0's hover cue and clears chip 1's.
	chips[1].pressed.emit()
	await get_tree().process_frame
	assert_str(chips[0].tooltip_text).is_equal(cue0)
	assert_str(chips[1].tooltip_text).is_empty()

	# Toggling chip 1 closed restores its hover cue and hides ChipDemoView.
	chips[1].pressed.emit()
	await get_tree().process_frame
	assert_str(chips[1].tooltip_text).is_equal(cue1)
	assert_bool(dialog.chip_tip().visible).is_false()
	assert_bool(dialog.chip_demo_view().visible).is_false()


func test_every_chip_displays_demo_underneath_help_text_across_all_viewports() -> void:
	var chips := [
		{
			"icon": load("res://assets/ui/icons/staff.svg"),
			"label": "Staff",
			"demo": "staff",
			"hover": "Custom hover cue",
			"tint": Color(0.22, 0.58, 0.36, 1.0),
			"tooltip":
			"Open Staff on the bottom bar to hire Check-in Agents, Security Officers, and Gate Staff.",
		},
	]
	for vp in [Vector2i(1920, 1080), Vector2i(1536, 864), Vector2i(1280, 720), Vector2i(1024, 576)]:
		_port.size = vp
		var dialog := (
			IntroDialogue
			. new(
				"Your first day at the airport",
				"",
				IntroDialogue.BOX_SIZE.y,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": ["Hire staff to open the terminal."],
					"chips": chips,
					"footer": "The clock starts when you close this.",
				}
			)
		)
		_port.add_child(dialog)
		dialog.finish_reveal()
		await get_tree().process_frame
		await get_tree().process_frame

		var btn := _chip_buttons(dialog)[0]
		assert_str(btn.tooltip_text).is_equal("Custom hover cue")
		btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame

		var box: Rect2 = dialog.part_rects()["box"]
		var tip := dialog.chip_tip()
		var tip_lbl := dialog.find_child("ChipTipLabel", true, false) as Label
		var demo := dialog.chip_demo_view()
		var footer := dialog.find_child("Footer", true, false) as Label
		var cont := dialog.continue_button()
		var demo_rect := demo.get_global_rect()
		var lbl_rect := tip_lbl.get_global_rect()
		assert_bool(tip.visible).is_true()
		assert_bool(demo.visible).is_true()
		assert_float(demo.size.x).is_greater(100.0)
		assert_float(demo.size.y).is_greater_equal(ChipDemoView.MIN_HEIGHT - 1.0)
		assert_float(demo_rect.size.x).is_greater(40.0)
		assert_float(demo_rect.size.y).is_greater(30.0)
		assert_float(demo_rect.position.y).is_greater_equal(lbl_rect.end.y - 1.0)
		assert_bool(box.grow(0.5).encloses(tip.get_global_rect())).is_true()
		(
			assert_bool(tip.get_global_rect().intersects(dialog.chips_row().get_global_rect()))
			. is_false()
		)
		assert_bool(tip.get_global_rect().intersects(footer.get_global_rect())).is_false()
		assert_bool(tip.get_global_rect().intersects(cont.get_global_rect())).is_false()
		dialog.free()


func test_six_chip_unlock_guide_keeps_body_visible_and_zero_overlaps_across_viewports() -> void:
	var guide: UnlockGuide = auto_free(UnlockGuide.new())
	var chips := guide._family_chips([2])
	assert_int(chips.size()).is_equal(6)
	for vp in [Vector2i(1920, 1080), Vector2i(1536, 864), Vector2i(1280, 720), Vector2i(1024, 576)]:
		_port.size = vp
		var dialog := (
			IntroDialogue
			. new(
				"Terminal expansion",
				"",
				UnlockGuide.BOX_HEIGHT,
				false,
				IntroDialogue.Speaker.TERMINAL_MANAGER,
				{
					"beats": ["New builds unlocked: Cafe, Security lane, Baggage, Seats, Runway."],
					"chips": chips,
					"footer": "The clock goes on when you close this.",
				}
			)
		)
		_port.add_child(dialog)
		dialog.finish_reveal()
		await get_tree().process_frame
		await get_tree().process_frame

		var btn := _chip_buttons(dialog)[2]
		btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame

		var box: Rect2 = dialog.part_rects()["box"]
		var body_rect: Rect2 = dialog.part_rects()["body"]
		var body_scroll := dialog.find_child("BodyScroll", true, false) as ScrollContainer
		var tip_rect := dialog.chip_tip().get_global_rect()
		var chips_rect := dialog.chips_row().get_global_rect()
		var footer_rect := (dialog.find_child("Footer", true, false) as Label).get_global_rect()
		var cont_rect := dialog.continue_button().get_global_rect()
		assert_float(body_scroll.size.y).is_greater(0.0)
		assert_float(body_rect.size.y).is_greater(10.0)
		assert_bool(dialog.chip_tip().visible).is_true()
		assert_bool(dialog.chip_demo_view().visible).is_true()
		assert_bool(box.grow(0.5).encloses(tip_rect)).is_true()
		assert_bool(box.grow(0.5).encloses(chips_rect)).is_true()
		assert_bool(tip_rect.intersects(chips_rect)).is_false()
		assert_bool(tip_rect.intersects(footer_rect)).is_false()
		assert_bool(tip_rect.intersects(cont_rect)).is_false()
		assert_bool(tip_rect.intersects(body_rect)).is_false()
		dialog.free()


func test_all_16_topic_ids_have_valid_specs_and_caller_wiring() -> void:
	var all_ids := ChipDemoView.all_topic_ids()
	assert_int(all_ids.size()).is_equal(16)
	for id in all_ids:
		var spec := ChipDemoView.topic_spec(id)
		assert_str(str(spec.get("mode", ""))).is_not_empty()
		assert_object(spec.get("icon")).is_not_null()
		assert_str(str(spec.get("item", ""))).is_not_empty()
		assert_str(str(spec.get("outcome", ""))).is_not_empty()

	# Fallback for empty / unknown topic resolves cleanly.
	var fallback := ChipDemoView.topic_spec("unknown_custom_topic")
	assert_object(fallback.get("icon")).is_not_null()
	assert_object(fallback.get("thumb")).is_not_null()

	# Caller wiring checks across IntroDialogue, BigFirsts, UnlockGuide, IncidentPanel.
	var wired := PackedStringArray()
	var intro: IntroDialogue = auto_free(IntroDialogue.new())
	for entry in intro._intro_chips():
		wired.append(str(entry.get("demo", "")))
	for entry in BigFirsts.chips_for(
		[BigFirsts.OPENING, BigFirsts.RUNWAY, BigFirsts.INCIDENT], "08:13"
	):
		wired.append(str(entry.get("demo", "")))

	var guide: UnlockGuide = auto_free(UnlockGuide.new())
	for entry in guide._family_chips([2, 3, 4]):
		wired.append(str(entry.get("demo", "")))

	var inc := (
		IncidentPanel
		. parts_for(
			{
				"title": "VIP",
				"body": "VIP arrives today.",
				"reward": "Reward: 500 money.",
				"failure": "If it fails: -1 star.",
			},
			true
		)
	)
	for entry: Dictionary in inc["chips"]:
		wired.append(str(entry.get("demo", "")))
		assert_str(str(entry.get("hover", ""))).is_not_empty()
		assert_str(str(entry.get("hover", ""))).is_not_equal(str(entry.get("tooltip", "")))

	for expected_id in all_ids:
		(
			assert_bool(wired.has(expected_id))
			. override_failure_message("Missing wired demo id: %s" % expected_id)
			. is_true()
		)


func test_demo_animates_during_pause_and_supports_deterministic_phases() -> void:
	get_tree().paused = true
	var dialog: IntroDialogue = auto_free(IntroDialogue.new())
	_port.add_child(dialog)
	dialog.finish_reveal()
	await get_tree().process_frame

	var btn := _chip_buttons(dialog)[2]
	btn.pressed.emit()
	await get_tree().process_frame
	var demo := dialog.chip_demo_view()
	assert_int(demo.process_mode).is_equal(Node.PROCESS_MODE_ALWAYS)
	assert_str(demo.topic_id()).is_equal("staff")
	var start_phase := demo.phase()
	demo._process(0.6)
	assert_float(demo.phase()).is_greater(start_phase)

	demo.set_phase(0.12)
	assert_int(demo.step_index()).is_equal(0)
	demo.set_phase(0.48)
	assert_int(demo.step_index()).is_equal(1)
	demo.set_phase(0.82)
	assert_int(demo.step_index()).is_equal(2)


func test_pseudolocale_wraps_chip_hover_and_demo_labels() -> void:
	PseudoLocale.enable(0.4)
	var dialog: IntroDialogue = auto_free(IntroDialogue.new())
	_port.add_child(dialog)
	var btn := _chip_buttons(dialog)[0]
	assert_str(btn.tooltip_text).starts_with("[")
	var spec := ChipDemoView.topic_spec("checkin")
	assert_str(str(spec.get("tab", ""))).starts_with("[")


func test_every_topic_has_three_distinct_step_captions_and_runway_unlock_teaches_upgrade() -> void:
	for id in ChipDemoView.all_topic_ids():
		var spec := ChipDemoView.topic_spec(id)
		var tab := str(spec.get("tab", ""))
		var item := str(spec.get("item", ""))
		var outcome := str(spec.get("outcome", ""))
		assert_str(tab).override_failure_message("%s tab empty" % id).is_not_empty()
		assert_str(item).override_failure_message("%s item empty" % id).is_not_empty()
		assert_str(outcome).override_failure_message("%s outcome empty" % id).is_not_empty()
		(
			assert_str(tab)
			. override_failure_message("%s duplicates tab/item: %s" % [id, tab])
			. is_not_equal(item)
		)
		(
			assert_str(item)
			. override_failure_message("%s duplicates item/outcome: %s" % [id, item])
			. is_not_equal(outcome)
		)
		(
			assert_str(tab)
			. override_failure_message("%s duplicates tab/outcome: %s" % [id, tab])
			. is_not_equal(outcome)
		)

	var runway_unlock := ChipDemoView.topic_spec("unlock_runway")
	assert_str(str(runway_unlock.get("mode", ""))).is_equal("runway_upgrade")
	assert_str(str(runway_unlock.get("tab", ""))).contains("Runway")
	assert_str(str(runway_unlock.get("item", ""))).contains("Upgrade")
	assert_str(str(runway_unlock.get("outcome", ""))).is_equal("Bigger planes")

	var runway_planes := ChipDemoView.topic_spec("runway_planes")
	assert_str(str(runway_planes.get("mode", ""))).is_equal("runway_planes")
	assert_object(runway_planes.get("thumb", null)).is_null()


func test_all_16_topics_classify_click_to_act_vs_watch_for_with_cursor_rules() -> void:
	var expected_watch := PackedStringArray(
		["runway_planes", "major_event", "incident_reward", "incident_risk"]
	)
	var click_count := 0
	var watch_count := 0
	for id in ChipDemoView.all_topic_ids():
		var mode := ChipDemoView.demo_mode(id)
		var captions := ChipDemoView.step_captions(id)
		assert_int(captions.size()).is_equal(3)
		assert_str(captions[0]).is_not_empty()
		assert_str(captions[1]).is_not_empty()
		assert_str(captions[2]).is_not_empty()
		assert_str(captions[0]).is_not_equal(captions[1])
		assert_str(captions[1]).is_not_equal(captions[2])
		assert_str(captions[0]).is_not_equal(captions[2])
		if expected_watch.has(id):
			watch_count += 1
			assert_int(mode).is_equal(ChipDemoView.Mode.WATCH_FOR)
			for s in 3:
				(
					assert_bool(ChipDemoView.step_has_cursor(id, s))
					. override_failure_message("%s step %d must have zero cursor" % [id, s])
					. is_false()
				)
		else:
			click_count += 1
			assert_int(mode).is_equal(ChipDemoView.Mode.CLICK_TO_ACT)
			assert_bool(ChipDemoView.step_has_cursor(id, 0)).is_true()
			assert_bool(ChipDemoView.step_has_cursor(id, 2)).is_false()
	assert_int(click_count).is_equal(12)
	assert_int(watch_count).is_equal(4)
	assert_bool(ChipDemoView.step_has_cursor("first_flight", 1)).is_false()
	assert_bool(ChipDemoView.step_has_cursor("unlock_baggage", 0)).is_true()
	assert_bool(ChipDemoView.step_has_cursor("unlock_baggage", 1)).is_false()
	assert_bool(ChipDemoView.step_has_cursor("unlock_runway", 1)).is_true()

	var runway_offers := ChipDemoView.topic_spec("runway_offers")
	assert_str(str(runway_offers.get("outcome", ""))).not_contains("Remote stand")
	assert_object(runway_offers.get("thumb")).is_equal(ChipDemoView.THUMB_GATE_DESK)

	var view_src := FileAccess.get_file_as_string("res://ui/chip_demo_view.gd")
	assert_str(view_src).contains("384 m -> 576 m")
	assert_str(view_src).not_contains("640 m")


func test_all_16_topics_render_cleanly_at_all_three_phases() -> void:
	var demo := ChipDemoView.new()
	demo.size = Vector2(874.0, ChipDemoView.DEFAULT_HEIGHT)
	_port.add_child(demo)
	for id in ChipDemoView.all_topic_ids():
		var spec := ChipDemoView.topic_spec(id)
		var tint: Color = spec.get("accent", ChipDemoView.TEAL)
		demo.set_topic(id, tint)
		for p in [0.12, 0.48, 0.82]:
			demo.set_phase(p, true)
			await get_tree().process_frame
			assert_str(demo.topic_id()).is_equal(id)
	demo.free()
