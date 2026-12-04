class_name TestStaffPanelDirectionA
extends GdUnitTestSuite
## Direction A StaffPanel tests: fixed 820x360 geometry (zero resize bounce on
## hire/fire across all 6 roles and UI scales 1.0/1.25/1.5), header totals &
## Close button, overview strip stripes/coverage/active navy folder-tab border, and
## tabbed 3-column (2-column narrow) compact member cards (name, quirks, live
## activity, Tier-2 energy gating, Train vs Fixed speed, Locate camera glide,
## per-person Fire, FOCUS_NONE).

const LAYOUTS := [Vector2i(1920, 1080), Vector2i(1536, 864), Vector2i(1280, 720)]

var _port: SubViewport
var _main: Node
var _cam_path := SaveTestKit.run_path("staff_dir_a_cam")


func before() -> void:
	_port = SubViewport.new()
	_port.size = LAYOUTS[1]
	add_child(_port)
	_main = load(SaveTestKit.MAIN).instantiate()
	(_main.get_node("SimClock") as SimClock).seed_rng(4_070_093)
	(_main.get_node("SimClock") as SimClock).set_paused(true)
	(_main.get_node("TycoonCamera") as TycoonCamera).settings_path = _cam_path
	(_main.get_node("PassengerHud") as PassengerHud).alert_settings_path = SaveTestKit.run_path(
		"staff_dir_a_alerts"
	)
	(_main.get_node("PassengerHud") as PassengerHud).departures_settings_path = (
		SaveTestKit.run_path("staff_dir_a_departures")
	)
	_port.add_child(_main)
	await _settle()


func after() -> void:
	if _port != null:
		_port.free()
		_port = null
	_main = null
	for suffix in ["staff_dir_a_cam", "staff_dir_a_alerts", "staff_dir_a_departures"]:
		var path := SaveTestKit.run_path(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".tmp"):
			DirAccess.remove_absolute(path + ".tmp")


func after_test() -> void:
	var staff := _main.get_node("Staff") as StaffSim
	for id in staff.member_ids():
		var m := staff.get_member(id)
		if m != null:
			m.leaving = false
			m.ramp_job = StaffMember.RampJob.NONE
			m.state = StaffMember.State.IDLE
			m.at = StaffMember.NO_CELL
			staff.fire_member(id)
	var mode := _main.get_node("BuildMode") as BuildMode
	mode.require_unlocks = true
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	unlocks.from_snapshot({"tier": 1, "made": 0, "shown": [], "seen": [], "firsts": []})
	var menu := _main.get_node("BuildMenu") as BuildMenu
	if menu.staff_open:
		menu.press_staff()
	var sp := _main.get_node("StaffPanel") as StaffPanel
	sp.select_role(StaffMember.Role.CHECKIN)
	_port.size = LAYOUTS[1]
	await _settle()


func _settle(frames := 3) -> void:
	for i in frames:
		await get_tree().process_frame


func test_fixed_size_across_hires_fires_roles_and_ui_scales_with_zero_overlaps() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	mode.require_unlocks = false
	menu.press_staff()
	await _settle()

	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		await _settle()
		var card := sp.card()
		var expected := card.size
		assert_float(expected.y).is_equal_approx(StaffPanelRoster.CARD_H, 0.5)
		if layout.x >= 1536:
			assert_float(expected.x).is_equal_approx(StaffPanelRoster.CARD_W, 0.5)
		else:
			assert_float(expected.x).is_greater_equal(574.0 - 0.5)
			assert_float(expected.x).is_less_equal(StaffPanelRoster.CARD_W + 0.5)

		# Hire 1 -> 5 -> 10 across roles, switch tabs, and fire: zero width/height bounce!
		var ids: Array[int] = []
		ids.append(staff.hire(StaffMember.Role.CHECKIN))
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for i in 4:
			ids.append(staff.hire(StaffMember.Role.CHECKIN))
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for r_idx in range(5):
			var role: StaffMember.Role = StaffPanel.ROLES[(r_idx + 1) % StaffPanel.ROLES.size()]
			ids.append(staff.hire(role))
			sp.select_role(role)
			await _settle(2)
			assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		for id in ids:
			staff.fire_member(id)
		sp.select_role(StaffMember.Role.CHECKIN)
		await _settle(2)
		assert_vector(card.size).is_equal_approx(expected, Vector2(0.5, 0.5))

		# Zero overlap against CategoryBar, TopRow, LeftColumn toggles, and StaffHintCard.
		var card_rect := card.get_global_rect()
		assert_bool(Rect2(Vector2.ZERO, Vector2(layout)).encloses(card_rect)).is_true()
		assert_float(card_rect.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)
		var blockers := [
			"CategoryBar",
			"BuildModeSign",
			"RunwayButton",
			"OffersButton",
			"MoodToggle",
			"DeparturesToggle",
			"PlannerToggle",
			"StaffHintCard",
		]
		for bname: String in blockers:
			var ctrl := _main.find_child(bname, true, false) as Control
			if ctrl == null or not ctrl.is_visible_in_tree():
				continue
			(
				assert_bool(card_rect.intersects(ctrl.get_global_rect()))
				. override_failure_message(
					(
						"At %s StaffCard %s intersects %s %s"
						% [layout, card_rect, bname, ctrl.get_global_rect()]
					)
				)
				. is_false()
			)

	# Clamping on a smaller viewport keeps StaffCard inside viewport margins and above CategoryBar.
	_port.size = Vector2i(760, 480)
	await _settle()
	var small_rect := sp.card().get_global_rect()
	assert_bool(Rect2(Vector2.ZERO, Vector2(760, 480)).encloses(small_rect)).is_true()
	assert_float(small_rect.size.x).is_less_equal(760.0 - 2.0 * float(HudLayout.MARGIN) + 0.5)
	assert_float(small_rect.position.y).is_greater_equal(TopRow.SHEET_TOP - 0.5)


func test_header_payroll_close_button_and_role_tabs_with_uniform_stripes() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	mode.require_unlocks = false
	menu.press_staff()
	await _settle()

	assert_str(sp.header_summary_text()).is_equal("0 staff · Payroll: $0/day")
	var expected_payroll := 0
	for role in StaffPanel.ROLES:
		sp.hire_button(role).pressed.emit()
		expected_payroll += PriceTable.wage_of(role)
	await _settle()
	assert_str(sp.header_summary_text()).is_equal(
		"%d staff · Payroll: $%d/day" % [StaffPanel.ROLES.size(), expected_payroll]
	)

	# Switch through all 6 role tabs: active navy folder-tab border moves, matching grid shows.
	for role in StaffPanel.ROLES:
		var tab_btn := sp.role_tab_button(role)
		assert_object(tab_btn).is_not_null()
		assert_int(tab_btn.focus_mode).is_equal(Control.FOCUS_NONE)
		tab_btn.pressed.emit()
		await _settle(1)
		assert_int(sp.selected_role()).is_equal(role)
		var card := sp.role_column(role) as PanelContainer
		var sb := card.get_theme_stylebox(&"panel") as StyleBoxFlat
		assert_bool(sb.border_color.is_equal_approx(StaffPanelRoster.ACTIVE_BORDER_COLOR)).is_true()
		var stripe := (
			card.find_child("%sStripe" % StaffPanel.ROLE_KEYS[role], true, false) as ColorRect
		)
		assert_object(stripe).is_not_null()
		assert_bool(stripe.color.is_equal_approx(StaffPanelRoster.UNIFORM_COLORS[role])).is_true()
		for other in StaffPanel.ROLES:
			var grid := (
				sp.card().find_child("%sRosterGrid" % StaffPanel.ROLE_KEYS[other], true, false)
				as GridContainer
			)
			assert_bool(grid.visible).is_equal(other == role)

	# Empty-role prompt shows after firing all members without collapsing card height.
	var height_before := sp.card().size.y
	sp.select_role(StaffMember.Role.CLEANER)
	assert_str(sp.role_coverage_text(StaffMember.Role.CLEANER)).is_equal("1 · 0 active")
	assert_str(sp.role_coverage_text(StaffMember.Role.RAMP)).is_equal("1 · 0 active")
	assert_str(sp.role_coverage_text(StaffMember.Role.CHECKIN)).ends_with(" stations")
	sp.fire_button(StaffMember.Role.CLEANER).pressed.emit()
	await _settle(2)
	assert_str(sp.role_coverage_text(StaffMember.Role.CLEANER)).is_equal("0 · 0 active")
	var empty_box := sp.card().find_child("EmptyRosterState", true, false) as Control
	assert_bool(empty_box.visible).is_true()
	assert_float(sp.card().size.y).is_equal_approx(height_before, 0.5)

	# Close button closes the panel cleanly and is FOCUS_NONE.
	var close_btn := sp.close_button()
	assert_object(close_btn).is_not_null()
	assert_int(close_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	close_btn.pressed.emit()
	await _settle(1)
	assert_bool(menu.staff_open).is_false()
	assert_bool(sp.card().visible).is_false()


func test_member_cards_show_details_locate_glides_camera_and_per_person_fire_works() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	var cam := _main.get_node("TycoonCamera") as TycoonCamera
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	mode.require_unlocks = true
	menu.press_staff()
	await _settle()

	var ci1 := staff.hire(StaffMember.Role.CHECKIN)
	var ci2 := staff.hire(StaffMember.Role.CHECKIN)
	var gate_id := staff.hire(StaffMember.Role.GATE)
	await _settle()

	# Tier 1: energy bar hidden, quirks & activity shown, Train shown on CHECKIN, Fixed speed on GATE.
	var m1 := staff.get_member(ci1)
	assert_object(sp.card().find_child("EnergyBar%d" % ci1, true, false)).is_null()
	var quirk_lbl := sp.card().find_child("Quirks%d" % ci1, true, false) as Label
	assert_str(quirk_lbl.text).contains(StaffNames.translate_quirk(m1.quirks[0]))
	var act_lbl := sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).is_equal("Waiting for assignment")
	assert_object(sp.train_button(ci1)).is_not_null()
	assert_object(sp.card().find_child("FixedSpeed%d" % gate_id, true, false)).is_not_null()

	# Tier 2 unlock reveals Energy bar and label cleanly.
	unlocks.from_snapshot({"tier": 2, "made": 20, "shown": [], "seen": [], "firsts": []})
	unlocks.tier_changed.emit(2)
	await _settle()
	assert_object(sp.card().find_child("EnergyBar%d" % ci1, true, false)).is_not_null()
	assert_object(sp.card().find_child("EnergyLabel%d" % ci1, true, false)).is_not_null()

	# Leaving / Off shift activity readouts.
	m1.leaving = true
	sp.refresh()
	await _settle(1)
	act_lbl = sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).starts_with("Leaving · ")
	assert_bool(sp.member_fire_button(ci1).disabled).is_true()
	m1.leaving = false
	m1.state = StaffMember.State.OFF_SHIFT
	sp.refresh()
	await _settle(1)
	act_lbl = sp.card().find_child("Activity%d" % ci1, true, false) as Label
	assert_str(act_lbl.text).is_equal("Off shift")
	m1.state = StaffMember.State.IDLE
	sp.refresh()
	await _settle(1)

	# Locate button glides camera and emits locate_requested + member_selected, and is FOCUS_NONE.
	var locate_btn := sp.member_locate_button(ci1)
	assert_object(locate_btn).is_not_null()
	assert_int(locate_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	var located: Array[int] = []
	var selected: Array[int] = []
	sp.locate_requested.connect(func(id: int) -> void: located.append(id))
	sp.member_selected.connect(func(id: int) -> void: selected.append(id))
	cam.glide_to(Vector3(100.0, 0.0, 100.0), 80.0)
	locate_btn.pressed.emit()
	assert_array(located).is_equal([ci1])
	assert_array(selected).is_equal([ci1])
	assert_bool(cam.is_gliding()).is_true()

	# Per-person Fire button removes the exact targeted member (`ci1`) while leaving `ci2` hired.
	var fire_btn := sp.member_fire_button(ci1)
	assert_object(fire_btn).is_not_null()
	assert_int(fire_btn.focus_mode).is_equal(Control.FOCUS_NONE)
	fire_btn.pressed.emit()
	await _settle(1)
	assert_object(staff.get_member(ci1)).is_null()
	assert_object(staff.get_member(ci2)).is_not_null()
	assert_int(staff.count(StaffMember.Role.CHECKIN)).is_equal(1)

	# Every button currently inside StaffPanel has FOCUS_NONE.
	for node in sp.find_children("*", "BaseButton", true, false):
		assert_int((node as BaseButton).focus_mode).is_equal(Control.FOCUS_NONE)


func test_three_column_compact_cards_zero_overlap_and_job_coverage_fit() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	var staff := _main.get_node("Staff") as StaffSim
	var unlocks := _main.get_node("BuildUnlocks") as BuildUnlocks
	mode.require_unlocks = true
	unlocks.from_snapshot({"tier": 2, "made": 20, "shown": [], "seen": [], "firsts": []})
	unlocks.tier_changed.emit(2)
	menu.press_staff()
	await _settle()

	# 4 Cleaners & 4 Ramp agents with 0 active jobs never show "4/0", and fit 1 line across layouts.
	for _i in 4:
		staff.hire(StaffMember.Role.CLEANER)
		staff.hire(StaffMember.Role.RAMP)
	assert_str(sp.role_coverage_text(StaffMember.Role.CLEANER)).is_equal("4 · 0 active")
	assert_str(sp.role_coverage_text(StaffMember.Role.RAMP)).is_equal("4 · 0 active")
	var one_cleaner := staff.get_member(staff.hire(StaffMember.Role.CLEANER))
	one_cleaner.state = StaffMember.State.ON_DUTY
	var one_ramp := staff.get_member(staff.hire(StaffMember.Role.RAMP))
	one_ramp.state = StaffMember.State.ON_DUTY
	staff.rederive()
	sp.refresh()
	await _settle()
	assert_str(sp.role_coverage_text(StaffMember.Role.CLEANER)).is_equal("5 · 1 active")
	assert_str(sp.role_coverage_text(StaffMember.Role.RAMP)).is_equal("5 · 1 active")

	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		await _settle()
		for role in [StaffMember.Role.CLEANER, StaffMember.Role.RAMP]:
			var lbl := (
				sp.card().find_child("%sCounts" % StaffPanel.ROLE_KEYS[role], true, false) as Label
			)
			assert_int(lbl.get_line_count()).is_equal(1)
			var f := lbl.get_theme_font("font")
			var fs := lbl.get_theme_font_size("font_size")
			var text_w := f.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			assert_float(text_w).is_less_equal(lbl.size.x + 0.5)

	# 1 hired Check-in agent stays compact (~1/3 width) at 1536x864, not stretched full width.
	_port.size = LAYOUTS[1]
	sp.select_role(StaffMember.Role.CHECKIN)
	var first_ci := staff.hire(StaffMember.Role.CHECKIN)
	await _settle()
	var checkin_grid := sp.card().find_child("CheckinRosterGrid", true, false) as GridContainer
	assert_int(checkin_grid.columns).is_equal(3)
	assert_int(sp.roster_columns()).is_equal(3)
	var single_card := sp.card().find_child("MemberCard%d" % first_ci, true, false) as Control
	assert_float(single_card.size.x).is_less_equal(_max_card_width(checkin_grid, 3))

	# 6 Check-in agents fit in 2 rows of 3 inside RosterScroll with zero clipping or button overlap.
	var ci_ids: Array[int] = [first_ci]
	for _i in 5:
		ci_ids.append(staff.hire(StaffMember.Role.CHECKIN))
	var gate_id := staff.hire(StaffMember.Role.GATE)
	var gate_grid := sp.card().find_child("GateRosterGrid", true, false) as GridContainer
	await _settle()
	var scroll := sp.card().find_child("RosterScroll", true, false) as ScrollContainer
	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		await _settle()
		sp.select_role(StaffMember.Role.CHECKIN)
		await _settle(1)
		var scroll_rect := scroll.get_global_rect()
		var expected_cols := 3 if layout.x >= 1536 else 2
		assert_int(checkin_grid.columns).is_equal(expected_cols)
		assert_int(sp.roster_columns()).is_equal(expected_cols)
		var max_card_w := _max_card_width(checkin_grid, expected_cols)
		for idx in ci_ids.size():
			var mid := ci_ids[idx]
			var mcard := sp.card().find_child("MemberCard%d" % mid, true, false) as Control
			var mrect := mcard.get_global_rect()
			(
				assert_float(mrect.size.x)
				. override_failure_message(
					(
						"layout=%s card=%s grid=%s mrect=%s"
						% [layout, sp.card().size, checkin_grid.size, mrect]
					)
				)
				. is_less_equal(max_card_w)
			)
			assert_float(mrect.position.x).is_greater_equal(scroll_rect.position.x - 0.5)
			assert_float(mrect.end.x).is_less_equal(scroll_rect.end.x + 0.5)
			if expected_cols == 3:
				assert_float(mrect.end.y).is_less_equal(scroll_rect.end.y + 0.5)
			_assert_card_children_clear(mcard, mrect, mid, true)

		# Fixed-speed role card (Gate) also keeps Energy + FixedSpeed non-overlapping in compact width.
		sp.select_role(StaffMember.Role.GATE)
		await _settle(1)
		var gate_scroll_rect := scroll.get_global_rect()
		var gcard := sp.card().find_child("MemberCard%d" % gate_id, true, false) as Control
		var grect := gcard.get_global_rect()
		assert_float(grect.size.x).is_less_equal(_max_card_width(gate_grid, expected_cols))
		assert_float(grect.position.x).is_greater_equal(gate_scroll_rect.position.x - 0.5)
		assert_float(grect.end.x).is_less_equal(gate_scroll_rect.end.x + 0.5)
		_assert_card_children_clear(gcard, grect, gate_id, false)

	# 7th Check-in agent (scrollbar active, ON_BREAK + Lv. 2 Train $800) stays inside RosterScroll.
	sp.select_role(StaffMember.Role.CHECKIN)
	var seventh_ci := staff.hire(StaffMember.Role.CHECKIN)
	ci_ids.append(seventh_ci)
	var m7 := staff.get_member(seventh_ci)
	m7.state = StaffMember.State.ON_BREAK
	m7.energy = 100
	m7.level = 2
	staff.rederive()
	sp.refresh()
	for layout: Vector2i in LAYOUTS:
		_port.size = layout
		await _settle()
		var scroll_rect := scroll.get_global_rect()
		var expected_cols := 3 if layout.x >= 1536 else 2
		var max_card_w := _max_card_width(checkin_grid, expected_cols)
		assert_float(checkin_grid.size.x).is_less_equal(scroll_rect.size.x + 0.5)
		for mid in ci_ids:
			var mcard := sp.card().find_child("MemberCard%d" % mid, true, false) as Control
			var mrect := mcard.get_global_rect()
			assert_float(mrect.size.x).is_less_equal(max_card_w)
			assert_float(mrect.position.x).is_greater_equal(scroll_rect.position.x - 0.5)
			assert_float(mrect.end.x).is_less_equal(scroll_rect.end.x + 0.5)
			_assert_card_children_clear(mcard, mrect, mid, true)


func _max_card_width(grid: GridContainer, cols: int) -> float:
	if cols == 3:
		return (grid.size.x - float(StaffPanelRoster.ROSTER_H_SEP * 2)) / 3.0 + 1.0
	return (grid.size.x - float(StaffPanelRoster.ROSTER_H_SEP)) * 0.5 + 1.0


func _assert_card_children_clear(
	card: Control, card_rect: Rect2, member_id: int, trainable: bool
) -> void:
	var prefixes := [
		"Member",
		"Locate",
		"FireMember",
		"Quirks",
		"Activity",
		"EnergyLabel",
		"EnergyBar",
	]
	if trainable:
		prefixes.append_array(["Level", "Train"])
	else:
		prefixes.append("FixedSpeed")
	var controls: Array[Control] = []
	for prefix: String in prefixes:
		var c := card.find_child("%s%d" % [prefix, member_id], true, false) as Control
		assert_object(c).is_not_null()
		var crect := c.get_global_rect()
		assert_bool(crect.has_area()).is_true()
		assert_bool(card_rect.encloses(crect)).is_true()
		for prev in controls:
			assert_bool(prev.get_global_rect().intersects(crect)).is_false()
		controls.append(c)


func test_role_tab_folder_affordance_roster_frame_and_tooltips() -> void:
	var menu := _main.get_node("BuildMenu") as BuildMenu
	var mode := _main.get_node("BuildMode") as BuildMode
	var sp := _main.get_node("StaffPanel") as StaffPanel
	mode.require_unlocks = false
	menu.press_staff()
	await _settle()

	var strip := sp.card().find_child("StaffOverviewStrip", true, false) as Control
	var frame := sp.card().find_child("RosterFrame", true, false) as PanelContainer
	var chip := sp.card().find_child("RosterRoleChip", true, false) as ColorRect
	var summary := sp.card().find_child("RosterRoleSummary", true, false) as Control
	var scroll := sp.card().find_child("RosterScroll", true, false) as Control
	assert_object(strip).is_not_null()
	assert_object(frame).is_not_null()
	assert_bool(frame.visible).is_true()
	assert_object(chip).is_not_null()
	assert_bool(frame.is_ancestor_of(summary)).is_true()
	assert_bool(frame.is_ancestor_of(scroll)).is_true()
	(
		assert_float(absf(frame.get_global_rect().position.y - strip.get_global_rect().end.y))
		. is_less_equal(0.5)
	)

	var frame_sb := frame.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_object(frame_sb).is_not_null()
	assert_bool(frame_sb.bg_color.is_equal_approx(StaffPanelRoster.ACTIVE_BG_COLOR)).is_true()
	(
		assert_bool(frame_sb.border_color.is_equal_approx(StaffPanelRoster.ACTIVE_BORDER_COLOR))
		. is_true()
	)
	(
		assert_bool(
			StaffPanelRoster.ACTIVE_BG_COLOR.is_equal_approx(StaffPanelRoster.INACTIVE_BG_COLOR)
		)
		. is_false()
	)

	# Check-in starts active; Security starts recessed inactive.
	var ci_card := sp.role_column(StaffMember.Role.CHECKIN) as PanelContainer
	var sec_card := sp.role_column(StaffMember.Role.SECURITY) as PanelContainer
	var ci_sb := ci_card.get_theme_stylebox(&"panel") as StyleBoxFlat
	var sec_sb := sec_card.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_bool(ci_sb.bg_color.is_equal_approx(StaffPanelRoster.ACTIVE_BG_COLOR)).is_true()
	assert_bool(sec_sb.bg_color.is_equal_approx(StaffPanelRoster.INACTIVE_BG_COLOR)).is_true()
	assert_int(ci_sb.border_width_bottom).is_equal(0)
	assert_int(ci_sb.corner_radius_bottom_left).is_equal(0)
	assert_int(ci_sb.corner_radius_bottom_right).is_equal(0)
	assert_int(sec_sb.border_width_bottom).is_greater(0)

	var ci_stripe := ci_card.find_child("CheckinStripe", true, false) as ColorRect
	var sec_stripe := sec_card.find_child("SecurityStripe", true, false) as ColorRect
	assert_float(ci_stripe.custom_minimum_size.y).is_equal_approx(
		StaffPanelRoster.ACTIVE_STRIPE_H, 0.1
	)
	assert_float(sec_stripe.custom_minimum_size.y).is_equal_approx(StaffPanelRoster.STRIPE_H, 0.1)
	assert_float(sec_stripe.color.a).is_equal_approx(0.55, 0.02)
	(
		assert_bool(
			chip.color.is_equal_approx(StaffPanelRoster.UNIFORM_COLORS[StaffMember.Role.CHECKIN])
		)
		. is_true()
	)

	# Hovering inactive Security card lifts its fill and border, then exiting restores inactive.
	sec_card.mouse_entered.emit()
	await _settle(1)
	var sec_hover_sb := sec_card.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_bool(sec_hover_sb.bg_color.is_equal_approx(StaffPanelRoster.HOVER_BG_COLOR)).is_true()
	(
		assert_bool(sec_hover_sb.border_color.is_equal_approx(StaffPanelRoster.HOVER_BORDER_COLOR))
		. is_true()
	)
	sec_card.mouse_exited.emit()
	await _settle(1)
	var sec_rest_sb := sec_card.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_bool(sec_rest_sb.bg_color.is_equal_approx(StaffPanelRoster.INACTIVE_BG_COLOR)).is_true()

	# Clicking Security switches elevated folder tab and RosterRoleChip color.
	sp.role_tab_button(StaffMember.Role.SECURITY).pressed.emit()
	await _settle(1)
	assert_int(sp.selected_role()).is_equal(StaffMember.Role.SECURITY)
	(
		assert_bool(
			chip.color.is_equal_approx(StaffPanelRoster.UNIFORM_COLORS[StaffMember.Role.SECURITY])
		)
		. is_true()
	)
	(
		assert_bool(
			(ci_card.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color.is_equal_approx(
				StaffPanelRoster.INACTIVE_BG_COLOR
			)
		)
		. is_true()
	)

	# Clickable cursor, pill tab style (not StyleBoxEmpty), and concise tooltips across all 6 roles.
	for role in StaffPanel.ROLES:
		var card := sp.role_column(role)
		var tab := sp.role_tab_button(role)
		var hire_btn := sp.hire_button(role)
		assert_int(card.mouse_default_cursor_shape).is_equal(Control.CURSOR_POINTING_HAND)
		assert_int(tab.mouse_default_cursor_shape).is_equal(Control.CURSOR_POINTING_HAND)
		assert_int(tab.focus_mode).is_equal(Control.FOCUS_NONE)
		assert_bool(tab.get_theme_stylebox(&"normal") is StyleBoxFlat).is_true()
		assert_str(card.tooltip_text).contains(sp.role_tooltip(role))
		assert_str(card.tooltip_text).contains("Click to view roster.")
		assert_str(tab.tooltip_text).contains("Click to view roster.")
		assert_str(hire_btn.tooltip_text).starts_with("Hire 1 ")
		assert_str(hire_btn.tooltip_text).contains("$%d/day" % PriceTable.wage_of(role))
		assert_int(hire_btn.tooltip_text.length()).is_less(45)
